local _, L = ...

-- Runs' own run records, from game events. One list per character (db.runs[GUID].list, oldest first).
-- run = { id, instance, dungeon, wings, created, startedAt, endedAt, left, closed, completed,
--   kills = { {t, m, b, r, f, x, loot = { {id, w} }} }, drops = { {t, id, w} } (not from a boss or rare),
--   deaths, deathTimes, xp, xpLog = { {t, v} } (gains), money, moneyLog = { {t, v} } (running total),
--   rep = { [faction] = amount }, levels = { {t, l} }, meterBase, meter }
local R = {}
L.Recorder = R
local J = L.Journal

local RESUME = 30 * 60 -- back in the same instance within this long: the same run
local BOSS_LOOT_WINDOW = 300
local MAX_LOG = 600
local MERGE = 3 -- a party kill and its XP message arrive this close together

local plain, Now = L.Plain, L.Now
local pendingXP -- an XP gain heard just before its kill
local run, inside = nil, false
local lastXP, lastMax, lastLevel, lastMoney
local atMerchant = false

local function store()
	local guid = UnitGUID("player") or "?"
	local mine = L.db.runs[guid]
	if type(mine) ~= "table" or type(mine.list) ~= "table" then
		mine = { nextID = 1, list = {} }
		L.db.runs[guid] = mine
	end
	return mine
end

function L.RunsOf(guid)
	local mine = L.db and L.db.runs[guid]
	return type(mine) == "table" and type(mine.list) == "table" and mine.list or {}
end

L.UNKNOWN_CHARACTER = "A character not seen yet"

-- a character saved before names were kept: ask the game, which knows characters it has seen
local function learnName(guid, mine)
	if mine.name or not GetPlayerInfoByGUID then
		return
	end
	local ok, _, class, _, _, _, name = pcall(GetPlayerInfoByGUID, guid)
	name, class = ok and L.Plain(name), ok and L.Plain(class)
	if type(name) == "string" and name ~= "" then
		mine.name, mine.class = name, type(class) == "string" and class or mine.class
	end
end

-- every character with saved runs: { guid, name, class, me }, you first
function L.Characters()
	local me, out = UnitGUID("player"), {}
	for guid, mine in pairs(L.db and L.db.runs or {}) do
		if type(mine) == "table" then
			learnName(guid, mine)
			out[#out + 1] = { guid = guid, name = mine.name or L.UNKNOWN_CHARACTER, class = mine.class, me = guid == me }
		end
	end
	table.sort(out, function(a, b)
		if a.me ~= b.me then
			return a.me
		end
		return a.name < b.name
	end)
	return out
end

-- Pruning: keep the newest `keepRuns` finished runs of each dungeon per character (0 keeps all).
-- The run holding a dungeon's best time is never pruned.
function L.Prune()
	local keep = tonumber(L.db.keepRuns) or 0
	if keep <= 0 then
		return
	end
	for _, mine in pairs(L.db.runs) do
		local list = type(mine) == "table" and mine.list
		if type(list) == "table" then
			local best = {}
			for _, r in ipairs(list) do
				local start = tonumber(r.startedAt)
				if r.completedAt and start then
					local t = r.completedAt - start
					if not best[r.dungeon] or t < best[r.dungeon].t then
						best[r.dungeon] = { t = t, run = r }
					end
				end
			end
			local seen, kept = {}, {}
			for i = #list, 1, -1 do
				local r = list[i]
				local d = r.dungeon or "?"
				if r.closed then
					seen[d] = (seen[d] or 0) + 1
				end
				if not r.closed or seen[d] <= keep or (best[d] and best[d].run == r) then
					table.insert(kept, 1, r)
				end
			end
			if #kept < #list then
				mine.list = kept
			end
		end
	end
end

function L.CharRuns()
	return L.db and store().list or {}
end

function L.CurrentRun()
	local list = L.CharRuns()
	local last = list[#list]
	return last and not last.closed and last or nil
end

local function log(list, entry)
	if #list < MAX_LOG then
		list[#list + 1] = entry
	end
end

local function closeRun(r)
	if not r or r.closed then
		return
	end
	r.closed = true
	r.endedAt = r.endedAt or r.left or r.lastSeen or Now()
	if #r.kills == 0 then
		local list = store().list
		for i = #list, 1, -1 do
			if list[i] == r then
				table.remove(list, i)
				break
			end
		end
	end
	L.Prune()
end

local function newRun(instance, dungeons)
	local mine = store()
	local r = {
		id = mine.nextID,
		instance = instance,
		dungeon = #dungeons == 1 and dungeons[1] or instance,
		wings = dungeons,
		created = Now(),
		level = UnitLevel("player"),
		kills = {}, drops = {}, rolls = {}, deathTimes = {}, xpLog = {}, moneyLog = {}, levels = {}, rep = {},
		deaths = 0, xp = 0, money = 0,
		names = 2,
	}
	mine.nextID = mine.nextID + 1
	table.insert(mine.list, r)
	return r
end

local function inList(list, name)
	for _, v in ipairs(list or {}) do
		if v == name then
			return true
		end
	end
	return false
end

-- an instance with several wings (Scarlet Monastery) is one wing per visit: the one DJ or a boss kill places it in
local function settleWing(r, wing)
	if r and wing and #(r.wings or {}) > 1 and inList(r.wings, wing) then
		r.wings, r.dungeon = { wing }, wing
	end
end

local function wingOfKills(r)
	for _, k in ipairs(r.kills or {}) do
		local boss = k.b and J.FindBoss(r.wings, k.b)
		if boss and boss.dungeon then
			return boss.dungeon
		end
	end
end

-- Chat patterns from the game's own format strings
local function pattern(format)
	if type(format) ~= "string" then
		return nil
	end
	local p = format:gsub("([%(%)%.%[%]%*%+%-%?%^%$])", "%%%1")
	p = p:gsub("%%%d%$s", "(.-)"):gsub("%%s", "(.-)"):gsub("%%%d%$d", "(%%d+)"):gsub("%%d", "(%%d+)")
	return "^" .. p .. "$"
end

local P
local function patterns()
	if P then
		return P
	end
	P = { loot = {} }
	for _, spec in ipairs({
		{ _G.LOOT_ITEM_SELF_MULTIPLE, true }, { _G.LOOT_ITEM_SELF, true },
		{ _G.LOOT_ITEM_MULTIPLE, false }, { _G.LOOT_ITEM, false },
	}) do
		local p = pattern(spec[1])
		if p then
			P.loot[#P.loot + 1] = { p, spec[2] }
		end
	end
	-- "X dies, you gain N experience." plus rested and group bonus tails, so not anchored at the end
	local xp = pattern(_G.COMBATLOG_XPGAIN_FIRSTPERSON)
	P.xp = xp and xp:gsub("%%%.%$$", ""):gsub("%$$", "")
	P.reset = pattern(_G.INSTANCE_RESET_SUCCESS)
	P.rep = pattern(_G.FACTION_STANDING_INCREASED)
	-- roll lines: each roller's ("Need Roll - 87 for [item] by Name") and the compact winner line
	P.rolls = {}
	local function roll(key, kind, me)
		local format = _G[key]
		if type(format) == "string" then
			format = format:gsub("|HlootHistory:.-|h.-|h:?%s*", "")
			P.rolls[#P.rolls + 1] = { p = pattern(format), kind = kind, me = me }
		end
	end
	-- choices without a number, passes included
	roll("LOOT_ROLL_NEED", "need")
	roll("LOOT_ROLL_GREED", "greed")
	roll("LOOT_ROLL_DISENCHANT", "disenchant")
	roll("LOOT_ROLL_NEED_SELF", "need", true)
	roll("LOOT_ROLL_GREED_SELF", "greed", true)
	roll("LOOT_ROLL_DISENCHANT_SELF", "disenchant", true)
	roll("LOOT_ROLL_PASSED", "pass")
	roll("LOOT_ROLL_PASSED_AUTO", "pass")
	roll("LOOT_ROLL_PASSED_AUTO_FEMALE", "pass")
	roll("LOOT_ROLL_PASSED_SELF", "pass", true)
	roll("LOOT_ROLL_PASSED_SELF_AUTO", "pass", true)
	roll("LOOT_ROLL_ROLLED_NEED", "need")
	roll("LOOT_ROLL_ROLLED_NEED_ROLE_BONUS", "need")
	roll("LOOT_ROLL_ROLLED_GREED", "greed")
	roll("LOOT_ROLL_ROLLED_DE", "disenchant")
	for _, kind in ipairs({ "NEED", "GREED", "DE" }) do
		local word = kind == "DE" and "disenchant" or kind:lower()
		roll("LOOT_ROLL_YOU_WON_NO_SPAM_" .. kind, word, true)
		roll("LOOT_ROLL_WON_NO_SPAM_" .. kind, word)
	end
	return P
end

local function takeXP(k, now)
	if pendingXP and now - pendingXP.t <= MERGE then
		k.x, pendingXP = pendingXP.v, nil
	end
end

-- Kills. PARTY_KILL hears everyone's killing blows but the mob is hidden inside; the XP message names it
-- (only for kills you get XP for). One of each within MERGE seconds is the same kill.
local function done()
	local groupOf = {}
	local needed, final, any = {}, {}, false
	for _, dungeon in ipairs(run.wings or {}) do
		local n, last = J.Needed(dungeon)
		for g in pairs(n) do
			needed[g], any = true, true
		end
		if last then
			final[last] = true
		end
		for _, boss in ipairs(J.Bosses(dungeon)) do
			groupOf[boss.name] = boss.group
		end
	end
	if not any then
		return false
	end
	local finalDown = false
	for _, k in ipairs(run.kills) do
		local g = k.b and groupOf[k.b]
		if g then
			needed[g] = nil
			finalDown = finalDown or final[g] or false
		end
	end
	return finalDown or next(needed) == nil
end

local function recent(now, test)
	for i = #run.kills, math.max(1, #run.kills - 10), -1 do
		local k = run.kills[i]
		if now - k.t > MERGE then
			return nil
		end
		if test(k) then
			return k, i
		end
	end
end

local function finish(k)
	if k.b and not k.r and not run.completed and done() then
		run.completed, run.completedAt, k.f = true, k.t, 1
		if L.RunFinished then
			L.RunFinished(run)
		end
	end
end

local function addKill(name, boss, xp)
	if not run or type(name) ~= "string" then
		return
	end
	local now = Now()
	run.startedAt = run.startedAt or now
	-- a boss shows up in the encounter end, the XP message and a party kill
	if boss then
		for i = #run.kills, math.max(1, #run.kills - 10), -1 do
			local k = run.kills[i]
			if k.b == boss.name and now - k.t <= 15 then
				k.x = k.x or xp
				local _, n = recent(now, function(o) return o.a and not o.m end)
				if n then
					table.remove(run.kills, n)
					k.pk = 1
				end
				return
			end
		end
	end
	local k = recent(now, function(o) return o.a and not o.m end)
	if k then
		k.m = name
	else
		k = { t = now, m = name }
		run.kills[#run.kills + 1] = k
		takeXP(k, now)
	end
	k.b, k.r = boss and boss.name or nil, boss and boss.rare and 1 or nil
	settleWing(run, boss and boss.dungeon)
	finish(k)
end

local function onPartyKill()
	local now = Now()
	run.startedAt = run.startedAt or now
	local k = recent(now, function(o) return o.m and not o.pk end)
	if k then
		k.pk = 1
		return
	end
	k = { t = now, a = 1, pk = 1 }
	run.kills[#run.kills + 1] = k
	takeXP(k, now)
end

-- names a kill; hidden mid-fight, so mostly the last of a pack
local function onXPChat(text)
	text = plain(text)
	local p = patterns().xp
	if type(text) ~= "string" or not p then
		return
	end
	local name = text:match(p)
	if name then
		addKill(name, J.FindBoss(run.wings, name))
	end
end

local function onEncounterEnd(id, name, _, _, success)
	if plain(success) ~= 1 and plain(success) ~= true then
		return
	end
	local _, bossName = J.Encounter(plain(id))
	bossName = bossName or plain(name)
	local boss = J.FindBoss(run.wings, bossName) or (type(bossName) == "string" and { name = bossName })
	if boss then
		addKill(boss.name, boss)
	end
end

-- a boss this run already killed: a fresh copy nobody told us about
local function onEncounterStart(id, name)
	local _, bossName = J.Encounter(plain(id))
	bossName = bossName or plain(name)
	for _, k in ipairs(run.kills) do
		if k.b and k.b == bossName then
			closeRun(run)
			run = newRun(run.instance, run.wings)
			return
		end
	end
end

-- Loot
local function itemID(link)
	return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

-- only uncommon and better is kept; a link's color says its rarity without looking the item up
local MIN_QUALITY = 2
local qualityOfColor
local function linkQuality(link)
	if not qualityOfColor then
		qualityOfColor = {}
		for q, c in pairs(ITEM_QUALITY_COLORS or {}) do
			if type(c) == "table" and type(c.hex) == "string" then
				qualityOfColor[c.hex:lower():sub(5, 10)] = q
			end
		end
	end
	if type(link) ~= "string" then
		return nil
	end
	local token = link:match("|cnIQ(%d+):")
	if token then
		return tonumber(token)
	end
	local hex = link:match("|c%x%x(%x%x%x%x%x%x)")
	return hex and qualityOfColor[hex:lower()] or nil
end

-- unknown rarity is kept rather than lost
local function worthKeeping(link)
	local q = linkQuality(link)
	return q == nil or q >= MIN_QUALITY
end

local ROLL_WINDOW = 120

-- this player's roll on this item in the last couple of minutes
local function rollFor(id, who, now)
	local list = run.rolls or {}
	for i = #list, 1, -1 do
		local r = list[i]
		if now - r.t > ROLL_WINDOW then
			break
		end
		if r.id == id and r.who == who then
			return r
		end
	end
end

-- one entry per player per item: "has selected Need" then "Need Roll - 87" fill in the same one
local function noteRoll(id, who, kind, n, now)
	run.rolls = run.rolls or {}
	local r = rollFor(id, who, now)
	if r then
		r.kind = kind or r.kind
		r.n = n or r.n
	else
		log(run.rolls, { t = now, id = id, who = who, kind = kind, n = n })
	end
end

-- some lines name you by your full name: that's you unless someone in the group shares your first name
local function asMe(who, me)
	local mine = UnitName("player")
	if me or who == _G.YOU then
		return mine
	end
	if type(who) ~= "string" or type(mine) ~= "string" or who:match("^(%S+)%s") ~= mine then
		return who
	end
	local prefix = IsInRaid() and "raid" or "party"
	for i = 1, GetNumGroupMembers() do
		local unit = prefix .. i
		local name = plain((UnitName(unit)))
		if not UnitIsUnit(unit, "player") and type(name) == "string" and (name:match("^%S+") == mine) then
			return who
		end
	end
	return mine
end

-- a roll line's parts sorted by what they look like, so word order doesn't matter
local function onRollChat(text, now)
	for _, spec in ipairs(patterns().rolls) do
		local parts = { text:match(spec.p) }
		if #parts > 0 then
			local id, n, who
			for _, v in ipairs(parts) do
				if v:find("|Hitem:", 1, true) then
					id = id or itemID(v)
				elseif not n and v:match("^%d+$") then
					n = tonumber(v)
				elseif v ~= "" then
					who = who or v
				end
			end
			who = who and asMe(who, spec.me) or (spec.me and UnitName("player")) or nil
			if id and who then
				noteRoll(id, who, spec.kind, n, now)
			end
			return true
		end
	end
end

local function onLootChat(text)
	text = plain(text)
	if type(text) ~= "string" then
		return
	end
	text = text:gsub("|HlootHistory:.-|h.-|h:?%s*", "")
	if onRollChat(text, Now()) then
		return
	end
	for _, spec in ipairs(patterns().loot) do
		local a, b = text:match(spec[1])
		if a then
			local who, link = asMe(a), b
			if spec[2] then
				who, link = UnitName("player"), a
			end
			local id = itemID(link)
			if not id then
				return
			end
			local now = Now()
			local drop = { t = now, id = id, w = who }
			-- asked now: Loot can un-star an item once you have it
			local loot = L.LootAPI()
			if loot then
				local ok, wanted = pcall(loot.IsWanted, id, 10)
				drop.wanted = ok and wanted == true or nil
			end
			if not drop.wanted and not worthKeeping(link) then
				return
			end
			local roll = rollFor(id, who, now)
			if roll then
				drop.r, drop.n = roll.kind, roll.n
				roll.won = true
			end
			for i = #run.kills, 1, -1 do
				local k = run.kills[i]
				if now - k.t > BOSS_LOOT_WINDOW then
					break
				end
				if k.b then
					local boss = J.FindBoss(run.wings, k.b)
					if boss and boss.items[id] then
						k.loot = k.loot or {}
						k.loot[#k.loot + 1] = drop
						return
					end
				end
			end
			log(run.drops, drop)
			return
		end
	end
end

-- XP, gold, rep, deaths, levels
local function readXP()
	lastXP, lastMax, lastLevel = plain(UnitXP("player")), plain(UnitXPMax("player")), UnitLevel("player")
end

local function onXP()
	local xp, max, level = plain(UnitXP("player")), plain(UnitXPMax("player")), UnitLevel("player")
	if type(xp) ~= "number" or type(lastXP) ~= "number" then
		readXP()
		return
	end
	local gain = level > lastLevel and ((lastMax or 0) - lastXP + xp) or (xp - lastXP)
	lastXP, lastMax, lastLevel = xp, max, level
	if gain <= 0 then
		return
	end
	local now = Now()
	run.xp = run.xp + gain
	log(run.xpLog, { t = now, v = gain })
	local k = recent(now, function(o) return not o.x end)
	if k then
		k.x = k.x or gain
	else
		pendingXP = { t = now, v = gain }
	end
end

local function onMoney()
	local now = GetMoney()
	local before = lastMoney
	lastMoney = now
	if atMerchant or not before or now <= before then
		return
	end
	run.money = run.money + (now - before)
	log(run.moneyLog, { t = Now(), v = run.money })
end

local function onRep(text)
	text = plain(text)
	local p = patterns().rep
	local faction, amount = type(text) == "string" and p and text:match(p)
	if faction then
		run.rep[faction] = (run.rep[faction] or 0) + (tonumber(amount) or 0)
	end
end

-- Damage meter: secret in combat, readable out of it. Overall spans runs, so subtract the first reading
L.METER_TYPES = {
	{ key = "damage", enum = "DamageDone" },
	{ key = "healing", enum = "HealingDone" },
	{ key = "absorbs", enum = "Absorbs" },
	{ key = "taken", enum = "DamageTaken" },
	{ key = "interrupts", enum = "Interrupts" },
	{ key = "dispels", enum = "Dispels" },
}

local function meterOverall()
	local dm = C_DamageMeter
	if not (dm and dm.GetCombatSessionFromType and Enum and Enum.DamageMeterType and Enum.DamageMeterSessionType)
		or InCombatLockdown() then
		return nil
	end
	local out = {}
	for _, mt in ipairs(L.METER_TYPES) do
		local enum = Enum.DamageMeterType[mt.enum]
		local ok, session = pcall(dm.GetCombatSessionFromType, Enum.DamageMeterSessionType.Overall, enum)
		if enum and ok and type(session) == "table" and type(session.combatSources) == "table" then
			local rows = {}
			for i = 1, 40 do
				local src = session.combatSources[i]
				if not src then
					break
				end
				local name, amount, class = plain(src.name), plain(src.totalAmount), plain(src.classFilename)
				if name and type(amount) == "number" and type(class) == "string" and class ~= "" then
					rows[name] = { class = class, amount = amount, me = src.isLocalPlayer or nil }
				end
			end
			out[mt.key] = rows
		end
	end
	return out
end

-- Overall covers the whole instance but resets (zoning out, a new instance, by hand), so each stretch
-- between resets is a reading minus its base, and finished stretches are banked in meterDone
local function addRows(into, rows)
	for key, t in pairs(rows or {}) do
		into[key] = into[key] or {}
		for name, row in pairs(t) do
			local have = into[key][name]
			if have then
				have.amount = have.amount + row.amount
			else
				into[key][name] = { class = row.class, amount = row.amount, me = row.me }
			end
		end
	end
end

local function combine(r)
	local all = {}
	addRows(all, r.meterDone)
	addRows(all, r.meterLive)
	r.meter = all
end

local function bankMeter(r)
	if r and r.meterLive then
		r.meterDone = r.meterDone or {}
		addRows(r.meterDone, r.meterLive)
		r.meterLive = nil
	end
end

local function rebaseMeter(r, reading)
	r.meterBase = reading
	r.meterNeedsBase = reading == nil or nil
end

local function snapshotMeter()
	if not run then
		return
	end
	local now = meterOverall()
	if not now then
		return
	end
	if run.meterNeedsBase then
		rebaseMeter(run, now)
		return
	end
	local diff = {}
	for key, rows in pairs(now) do
		local base = (run.meterBase or {})[key] or {}
		local t = {}
		for name, row in pairs(rows) do
			local amount = row.amount - ((base[name] and base[name].amount) or 0)
			if amount > 0 then
				t[name] = { class = row.class, amount = amount, me = row.me }
			end
		end
		diff[key] = t
	end
	run.meterLive = diff
	combine(run)
end

-- Events
local INSIDE_EVENTS = {
	"CHAT_MSG_COMBAT_XP_GAIN", "PARTY_KILL", "ENCOUNTER_START", "ENCOUNTER_END", "CHAT_MSG_LOOT", "PLAYER_XP_UPDATE",
	"PLAYER_MONEY", "MERCHANT_SHOW", "MERCHANT_CLOSED", "CHAT_MSG_COMBAT_FACTION_CHANGE", "PLAYER_DEAD",
	"PLAYER_LEVEL_UP", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_LEAVING_WORLD",
	"ZONE_CHANGED", "ZONE_CHANGED_INDOORS",
}

local events = CreateFrame("Frame")

local function setInside(on)
	if on == inside then
		return
	end
	inside = on
	for _, e in ipairs(INSIDE_EVENTS) do
		if on then
			pcall(events.RegisterEvent, events, e)
		else
			pcall(events.UnregisterEvent, events, e)
		end
	end
end

-- the wing WP or DJ is sure you're in; nil when neither is
local function sureWing()
	local api = L.API()
	local wing = api and api.CurrentWing and api.CurrentWing()
	return type(wing) == "string" and wing or J.ScarletWing()
end

-- sure you're in `wing`: a run already set to another wing was the last visit there, so this visit is a new run
local function placeWing(wing)
	if not run or not wing then
		return
	end
	if #(run.wings or {}) == 1 and run.wings[1] ~= wing then
		local api = L.API()
		local list = api and api.CurrentDungeons and api.CurrentDungeons() or {}
		if not inList(list, wing) then
			return
		end
		local old = run
		local last = old.kills[#old.kills]
		old.left = math.max(old.leftAt or 0, last and last.t or 0)
		closeRun(old)
		run = newRun(old.instance, list)
		rebaseMeter(run, meterOverall())
	end
	settleWing(run, wing)
end

local settledOld = false

local function checkZone()
	if not settledOld then
		settledOld = true
		for _, mine in pairs(L.db.runs) do
			for _, r in ipairs(type(mine) == "table" and type(mine.list) == "table" and mine.list or {}) do
				settleWing(r, wingOfKills(r))
			end
		end
	end
	local api = L.API()
	local list = api and api.CurrentDungeons and api.CurrentDungeons() or {}
	local cur = L.CurrentRun()
	if #list > 0 then
		local instance = GetInstanceInfo()
		if cur and cur.instance == instance and (not cur.left or Now() - cur.left <= RESUME) then
			cur.leftAt, cur.left = cur.left, nil
			run = cur
		else
			closeRun(cur)
			run = newRun(instance, list)
		end
		if #(run.wings or {}) ~= 1 or not inList(list, run.wings[1]) then
			run.wings = list
		end
		bankMeter(run)
		rebaseMeter(run, meterOverall())
		readXP()
		lastMoney, atMerchant = GetMoney(), false
		setInside(true)
		placeWing(#list > 1 and sureWing() or nil)
	else
		if cur and inside then
			cur.left, cur.lastSeen = Now(), Now()
		end
		if cur and cur.left and Now() - cur.left > RESUME then
			closeRun(cur)
		end
		run = nil
		setInside(false)
	end
end

local function onSystem(text)
	text = plain(text)
	local p = patterns().reset
	local instance = type(text) == "string" and p and text:match(p)
	local cur = instance and L.CurrentRun()
	if cur and cur.instance == instance then
		closeRun(cur)
		if run == cur then
			run = newRun(cur.instance, cur.wings)
		end
	end
end

events:SetScript("OnEvent", function(_, event, ...)
	if event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
		checkZone()
		return
	elseif event == "DAMAGE_METER_RESET" then
		local cur = L.CurrentRun()
		if cur then
			bankMeter(cur)
			rebaseMeter(cur, {})
			combine(cur)
		end
		return
	elseif event == "CHAT_MSG_SYSTEM" then
		onSystem((...))
		return
	end
	if not run then
		return
	end
	if event == "CHAT_MSG_COMBAT_XP_GAIN" then
		onXPChat((...))
	elseif event == "PARTY_KILL" then
		onPartyKill()
	elseif event == "ENCOUNTER_END" then
		onEncounterEnd(...)
	elseif event == "ENCOUNTER_START" then
		onEncounterStart(...)
	elseif event == "CHAT_MSG_LOOT" then
		onLootChat((...))
	elseif event == "PLAYER_XP_UPDATE" then
		onXP()
	elseif event == "PLAYER_MONEY" then
		onMoney()
	elseif event == "MERCHANT_SHOW" then
		atMerchant = true
	elseif event == "MERCHANT_CLOSED" then
		atMerchant = false
		lastMoney = GetMoney()
	elseif event == "CHAT_MSG_COMBAT_FACTION_CHANGE" then
		onRep((...))
	elseif event == "PLAYER_DEAD" then
		run.deaths = run.deaths + 1
		log(run.deathTimes, Now())
	elseif event == "PLAYER_LEVEL_UP" then
		log(run.levels, { t = Now(), l = tonumber(plain((...))) })
	elseif event == "PLAYER_REGEN_DISABLED" then
		run.startedAt = run.startedAt or Now()
	elseif event == "PLAYER_LEAVING_WORLD" then
		snapshotMeter()
	elseif event == "PLAYER_REGEN_ENABLED" then
		C_Timer.After(1, snapshotMeter)
	elseif event == "ZONE_CHANGED" or event == "ZONE_CHANGED_INDOORS" then
		placeWing(sureWing())
	end
end)

function L.DeleteRun(r)
	for _, mine in pairs(L.db.runs) do
		local list = type(mine) == "table" and mine.list or {}
		for i = #list, 1, -1 do
			if list[i] == r then
				table.remove(list, i)
			end
		end
	end
	if run == r then
		run = nil
	end
end

-- WP's "Start over" (Mini Panel, /wprep startover): the dungeon was reset and nobody heard. The run so far is
-- kept, closed as not finished; inside, a fresh one opens for the same instance
function L.StartOver()
	local cur = L.CurrentRun()
	if not cur then
		return
	end
	closeRun(cur)
	if run == cur then
		run = newRun(cur.instance, cur.wings)
		bankMeter(run)
		rebaseMeter(run, meterOverall())
	end
	local api = L.API()
	if api and api.RefreshGuideWindow then
		api.RefreshGuideWindow()
	end
end

function R.Start()
	local api = L.API()
	if api and api.startOver and api.RegisterStartOver then
		api.RegisterStartOver("runs", L.StartOver)
	end
	if api and api.RegisterWingChanged then
		api.RegisterWingChanged("runs", function(wing)
			if inside then
				placeWing(wing)
			end
		end)
	end
	local mine = store()
	mine.name, mine.class = UnitName("player"), select(2, UnitClass("player"))
	L.Prune()
	events:RegisterEvent("PLAYER_ENTERING_WORLD")
	events:RegisterEvent("ZONE_CHANGED_NEW_AREA")
	events:RegisterEvent("CHAT_MSG_SYSTEM")
	pcall(events.RegisterEvent, events, "DAMAGE_METER_RESET")
end

function R.Debug()
	local cur = L.CurrentRun()
	return string.format("Runs saved: %d, open run: %s, inside: %s, DJ reference data: %s, damage meter: %s",
		#L.CharRuns(), cur and (tostring(cur.id) .. " " .. tostring(cur.dungeon) .. ", " .. #cur.kills .. " kills") or "none",
		tostring(inside), J.Available() and "yes" or "no", C_DamageMeter and "yes" or "no")
end
