local _, L = ...

-- One run, ready to draw, times in seconds from the start.
-- { id, dungeon, startedAt, duration, done, live, xp, money, deaths, kills, bosses, rares, trash,
--   points = { {t, xp, kills, money} }, marks = { {t, kind, label, detail, loot} },
--   drops = { {t, id, w, r, n} }, rolls = { {t, id, who, kind, n, won} }, meter = { [key] = { {name, class, amount, me} } } }

local function sortedMeter(meter)
	local out = {}
	for key, rows in pairs(meter or {}) do
		local list = {}
		for name, row in pairs(rows) do
			-- no class: an NPC the meter credited, e.g. a mind controller
			if row.class and row.class ~= "" then
				list[#list + 1] = { name = name, class = row.class, amount = row.amount, me = row.me }
			end
		end
		table.sort(list, function(a, b) return a.amount > b.amount end)
		out[key] = list
	end
	return out
end

local function list(t)
	return type(t) == "table" and t or {}
end

-- your choice line ("You have selected Greed") and roll line (by full name) for one item: one entry
local function mergeMine(run, me)
	local rolls, keep = list(run.rolls), {}
	for _, r in ipairs(rolls) do
		local into
		if r.who == me then
			for i = #keep, 1, -1 do
				local o = keep[i]
				if r.t - o.t > 120 then
					break
				end
				if o.who == me and o.id == r.id and not (o.n and r.n) and not o.merged then
					into = o
					break
				end
			end
		end
		if into then
			into.kind, into.n, into.won, into.merged = into.kind or r.kind, into.n or r.n, into.won or r.won, true
		else
			keep[#keep + 1] = r
		end
	end
	for _, r in ipairs(keep) do
		r.merged = nil
	end
	if #keep < #rolls then
		run.rolls = keep
	end
end

-- runs recorded before names were fixed can list you twice, by first and full name: fold the full one in, once
local function foldMe(run, me)
	if (run.names or 0) >= 2 or run.sample or type(me) ~= "string" or me == L.UNKNOWN_CHARACTER then
		return
	end
	local drops = {}
	for _, d in ipairs(list(run.drops)) do
		drops[#drops + 1] = d
	end
	for _, k in ipairs(list(run.kills)) do
		for _, d in ipairs(list(type(k) == "table" and k.loot)) do
			drops[#drops + 1] = d
		end
	end
	local full
	local function check(name)
		if type(name) == "string" and name ~= me and name:match("^(%S+)%s") == me then
			full = (full == nil or full == name) and name or false
		end
	end
	for _, d in ipairs(drops) do
		check(d.w)
	end
	for _, r in ipairs(list(run.rolls)) do
		check(r.who)
	end
	if full then
		for _, d in ipairs(drops) do
			d.w = d.w == full and me or d.w
		end
		for _, r in ipairs(list(run.rolls)) do
			r.who = r.who == full and me or r.who
		end
	end
	if full ~= false then
		mergeMine(run, me)
		run.names = 2
	end
end

function L.BuildRun(run)
	local start = tonumber(run.startedAt) or tonumber(run.created) or 0
	local live = not run.closed
	-- the clock stops at the kill that finished the dungeon
	local finish = tonumber(run.completedAt) or tonumber(run.endedAt) or (live and L.Now()) or tonumber(run.lastSeen) or start
	local view = {
		id = run.id,
		dungeon = run.dungeon or run.instance or "Unknown dungeon",
		startedAt = start,
		duration = math.max(0, finish - start),
		done = run.completed and true or false,
		live = live,
		money = tonumber(run.money) or 0,
		deaths = tonumber(run.deaths) or 0,
		points = { { t = 0, xp = 0, kills = 0, money = 0 } },
		marks = {},
		drops = list(run.drops),
		rolls = nil,
		bosses = 0,
		rares = 0,
		trash = 0,
		sample = run.sample,
		me = run.me or (L.Owner[run] and L.CharacterName(L.Owner[run])),
		levelFrom = tonumber(run.level),
	}
	foldMe(run, view.me)
	view.rolls = list(run.rolls)

	-- kills, XP gains and gold, merged in time order
	local xpLog = list(run.xpLog)
	local useLog = #xpLog > 0
	local events = {}
	for _, k in ipairs(list(run.kills)) do
		if type(k) == "table" and tonumber(k.t) then
			events[#events + 1] = { t = k.t, kill = k }
		end
	end
	for _, e in ipairs(xpLog) do
		events[#events + 1] = { t = e.t, xp = e.v }
	end
	for _, e in ipairs(list(run.moneyLog)) do
		events[#events + 1] = { t = e.t, money = e.v }
	end
	table.sort(events, function(a, b) return a.t < b.t end)

	local xp, count, money = 0, 0, 0
	for _, e in ipairs(events) do
		local t = e.t - start
		local k = e.kill
		if k then
			count = count + 1
			if not useLog then
				xp = xp + (tonumber(k.x) or 0)
			end
			local detail = k.x and (L.FormatNumber(k.x) .. " XP")
			if k.b and k.r then
				view.rares = view.rares + 1
				table.insert(view.marks, { t = t, kind = "rare", label = k.b, detail = detail, loot = k.loot })
			elseif k.b then
				view.bosses = view.bosses + 1
				table.insert(view.marks, { t = t, kind = "boss", label = k.b, detail = detail, loot = k.loot, final = k.f })
			else
				view.trash = view.trash + 1
			end
		elseif e.xp then
			xp = xp + e.xp
		elseif e.money then
			money = e.money
		end
		table.insert(view.points, { t = t, xp = xp, kills = count, money = money })
	end
	local last = view.points[#view.points]
	view.span = math.max(view.duration, last.t)
	table.insert(view.points, { t = view.span, xp = xp, kills = count, money = math.max(money, view.money) })
	view.xp = useLog and (tonumber(run.xp) or xp) or xp
	view.kills = count

	for _, d in ipairs(list(run.deathTimes)) do
		if tonumber(d) then
			table.insert(view.marks, { t = d - start, kind = "death", label = "You died" })
		end
	end
	-- the level it started at (older runs: worked out from their level-ups) and ended at
	for _, lv in ipairs(list(run.levels)) do
		table.insert(view.marks, { t = lv.t - start, kind = "level", label = "Reached level " .. tostring(lv.l) })
		local l = tonumber(lv.l)
		if l then
			view.levelFrom = view.levelFrom or (l - 1)
			view.levelTo = l
		end
	end
	table.sort(view.marks, function(a, b) return a.t < b.t end)
	view.meter = sortedMeter(run.meter)
	return view
end

-- a character's fastest finished run of a dungeon (you by default), other than `skip`: seconds, run
function L.BestTime(dungeon, skip, guid)
	local best, bestRun
	for _, r in ipairs(L.RunsOf(guid or UnitGUID("player"))) do
		local start = tonumber(r.startedAt)
		if r ~= skip and r.completedAt and start and r.dungeon == dungeon then
			local t = r.completedAt - start
			if not best or t < best then
				best, bestRun = t, r
			end
		end
	end
	return best, bestRun
end

-- whose run it is, filled by L.RunList
L.Owner = setmetatable({}, { __mode = "k" })

local function charsFor(filter)
	local out = {}
	for _, c in ipairs(L.Characters()) do
		if filter == "all" or (filter == "me" and c.me) or filter == c.guid then
			out[#out + 1] = c
		end
	end
	return out
end

-- Live extras for the Mini Panel strip

-- bosses down out of the ones that count for "done" (DJ's rule), or nil without DJ's list
function L.BossProgress(run)
	local J = L.Journal
	local needed, groupOf, total = {}, {}, 0
	for _, dungeon in ipairs(run.wings or {}) do
		local n = J.Needed(dungeon)
		for g in pairs(n) do
			if not needed[g] then
				needed[g] = true
				total = total + 1
			end
		end
		for _, boss in ipairs(J.Bosses(dungeon)) do
			groupOf[boss.name] = boss.group
		end
	end
	if total == 0 then
		return nil
	end
	local down = {}
	for _, k in ipairs(list(run.kills)) do
		local g = k.b and groupOf[k.b]
		if g and needed[g] then
			down[g] = true
		end
	end
	local count = 0
	for _ in pairs(down) do
		count = count + 1
	end
	return count, total
end

-- the latest boss against the same boss in your fastest run: boss name, seconds behind (negative is ahead);
-- before the first boss, just your best time
function L.Pace(run)
	local best, bestRun = L.BestTime(run.dungeon, run)
	if not best then
		return nil
	end
	local start, bestStart = tonumber(run.startedAt), tonumber(bestRun.startedAt)
	local kills = list(run.kills)
	for i = #kills, 1, -1 do
		local k = kills[i]
		if k.b and not k.r and start and bestStart then
			for _, bk in ipairs(list(bestRun.kills)) do
				if bk.b == k.b then
					return k.b, (k.t - start) - (bk.t - bestStart), best
				end
			end
		end
	end
	return nil, nil, best
end

-- minutes to the next level at this run's XP rate, and that level; nil at max level or too early to tell
function L.LevelETA(run)
	local level = UnitLevel("player")
	local max = (GetMaxLevelForPlayerExpansion and GetMaxLevelForPlayerExpansion()) or (GetMaxPlayerLevel and GetMaxPlayerLevel())
		or MAX_PLAYER_LEVEL
	if not level or (max and level >= max) then
		return nil
	end
	local start = tonumber(run.startedAt)
	local elapsed = start and (L.Now() - start) or 0
	local gained = tonumber(run.xp) or 0
	if elapsed < 120 or gained <= 0 then
		return nil
	end
	local xp, need = L.Plain(UnitXP("player")), L.Plain(UnitXPMax("player"))
	if type(xp) ~= "number" or type(need) ~= "number" or need <= 0 then
		return nil
	end
	return (need - xp) / (gained / elapsed) / 60, level + 1
end

-- newest first, for the character and dungeon filters; the sample last
function L.RunList(charFilter, dungeonFilter)
	local out = {}
	for _, c in ipairs(charsFor(charFilter or "me")) do
		for _, run in ipairs(L.RunsOf(c.guid)) do
			if type(run) == "table" and type(run.kills) == "table" and #run.kills > 0
				and (not dungeonFilter or dungeonFilter == "all" or run.dungeon == dungeonFilter) then
				out[#out + 1] = run
				L.Owner[run] = c.guid
			end
		end
	end
	table.sort(out, function(a, b) return (a.created or 0) > (b.created or 0) end)
	if not dungeonFilter or dungeonFilter == "all" then
		out[#out + 1] = L.SampleRun()
	end
	return out
end

-- the dungeons the character filter has runs in, sorted
function L.RunDungeons(charFilter)
	local set, out = {}, {}
	for _, c in ipairs(charsFor(charFilter or "me")) do
		for _, run in ipairs(L.RunsOf(c.guid)) do
			if run.dungeon and not set[run.dungeon] and type(run.kills) == "table" and #run.kills > 0 then
				set[run.dungeon] = true
				out[#out + 1] = run.dungeon
			end
		end
	end
	table.sort(out)
	return out
end

function L.CharacterName(guid)
	local mine = L.db.runs[guid]
	return type(mine) == "table" and mine.name or L.UNKNOWN_CHARACTER, type(mine) == "table" and mine.class or nil
end

-- Search: each run's words in one lowercase string, rebuilt when the run grows or item names arrive
local index = setmetatable({}, { __mode = "k" })

local function itemName(id)
	local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	return get and get(id) or nil
end

local function runText(run)
	local size = #list(run.kills) + #list(run.drops) + #list(run.rolls)
	local cached = index[run]
	if cached and cached.size == size and not cached.missing then
		return cached.text
	end
	local parts, missing = {}, false
	local function add(v)
		if type(v) == "string" then
			parts[#parts + 1] = v
		end
	end
	add(run.dungeon)
	add(run.instance)
	add(L.Owner[run] and L.CharacterName(L.Owner[run]))
	local start = tonumber(run.startedAt) or tonumber(run.created)
	if start then
		add(date("%b %d %Y", start))
		add(date("%B", start))
	end
	local function item(e)
		add(e.w)
		local name = e.id and itemName(e.id)
		if name then
			add(name)
		elseif e.id then
			missing = true
		end
	end
	for _, k in ipairs(list(run.kills)) do
		add(k.b)
		add(k.m)
		for _, e in ipairs(list(k.loot)) do
			item(e)
		end
	end
	for _, e in ipairs(list(run.drops)) do
		item(e)
	end
	for _, r in ipairs(list(run.rolls)) do
		add(r.who)
	end
	local text = table.concat(parts, "\n"):lower()
	index[run] = { size = size, text = text, missing = missing }
	return text, missing
end

-- every word must be somewhere in the run; a dungeon's short name ("wc") counts for that dungeon
function L.RunMatches(run, words, aliases)
	local text = runText(run)
	for _, w in ipairs(words) do
		if not text:find(w, 1, true) and aliases[w] ~= run.dungeon then
			return false
		end
	end
	return true
end

-- the query's words, and the dungeon each one is a short name for
function L.ParseQuery(query)
	local words, aliases = {}, {}
	local api = L.API()
	for w in tostring(query or ""):lower():gmatch("%S+") do
		words[#words + 1] = w
		local name = api and api.FindDungeon and api.FindDungeon(w)
		if name and not name:lower():find(w, 1, true) then
			aliases[w] = name
		end
	end
	return words, aliases
end

L.ViewFor = L.BuildRun

-- Made-up run for the scaffold, so every part of the tab has something to show
local SAMPLE_PLAYERS = { "Malice", "Thornwick", "Vessa", "Grubnik", "Oriel" }

-- each item's rolls, one letter per player above: Need, Greed, Pass
local SAMPLE_LOOT = {
	["Rhahk'Zor"] = { { 5187, "NGPNG" }, { 872, "GGPGP" } },
	["Sneed"] = { { 5195, "GNGGP" }, { 5194, "NPNNG" } },
	["Gilnid"] = { { 5199, "PGNGG" }, { 1156, "GGGGG" } },
	["Miner Johnson"] = { { 5443, "NPGNP" }, { 5444, "GPPNG" } },
	["Mr. Smite"] = { { 5196, "NNPNN" }, { 7230, "PNPNG" } },
	["Captain Greenskin"] = { { 5200, "GPNNG" }, { 5201, "PPPPP" } },
	["Edwin VanCleef"] = { { 5191, "NGNNP" }, { 5202, "GNPNG" }, { 5193, "NPGNN" }, { 10399, "PNGNP" } },
}

-- trash drops: Runs keeps uncommon and better, so these are greens and blues (rolled on, or looted straight)
local SAMPLE_TRASH = {
	{ 400, 2140, "Grubnik" }, { 520, 1937, "GGNGP" }, { 1190, 1937, "NGGNG" }, { 1640, 2140, "Oriel" },
}

-- what the sample's "you" (Malice) had starred in Loot
local SAMPLE_WANTED = { [5191] = true, [5443] = true, [5196] = true, [5193] = true, [5199] = true }

local sample
function L.SampleRun()
	if sample then
		return sample
	end
	local start = L.Now() - 86400
	local kills, rolls, drops, t, finalT = {}, {}, {}, start, nil
	local seed = 7
	local function rand(n)
		seed = (seed * 1103515245 + 12345) % 2147483648
		return seed % n
	end
	local KIND = { N = "need", G = "greed", P = "pass" }

	-- everyone rolls; the highest need wins, else the highest greed. Grubnik rolls low all night
	local function rollOn(id, when, pattern)
		local entries, best = {}, nil
		for i, who in ipairs(SAMPLE_PLAYERS) do
			local kind = KIND[pattern:sub(i, i)]
			local n
			if kind ~= "pass" then
				n = who == "Grubnik" and (1 + rand(35)) or (1 + rand(100))
			end
			local r = { t = when, id = id, who = who, kind = kind, n = n }
			entries[#entries + 1] = r
			rolls[#rolls + 1] = r
			if n and (not best or (kind == "need" and best.kind ~= "need") or (kind == best.kind and n > best.n)) then
				best = r
			end
		end
		if best then
			best.won = true
			return { t = when, id = id, w = best.who, r = best.kind, n = best.n, wanted = SAMPLE_WANTED[id] }
		end
		return { t = when, id = id }
	end

	local trash = { "Defias Pirate", "Defias Squallshaper", "Goblin Engineer", "Defias Miner", "Defias Overseer" }
	local bosses = { [9] = "Rhahk'Zor", [18] = "Sneed", [27] = "Gilnid", [31] = "Miner Johnson", [38] = "Mr. Smite",
		[46] = "Captain Greenskin", [55] = "Edwin VanCleef" }
	for i = 1, 58 do
		t = t + 15 + rand(40)
		local boss = bosses[i]
		if boss then
			t = t + 30
			local k = { t = t, b = boss, x = 400 + rand(200), r = boss == "Miner Johnson" and 1 or nil, f = i == 55 and 1 or nil, loot = {} }
			for j, spec in ipairs(SAMPLE_LOOT[boss]) do
				k.loot[#k.loot + 1] = rollOn(spec[1], t + 15 + j * 6, spec[2])
			end
			kills[#kills + 1] = k
			finalT = k.f and t or finalT
		else
			kills[#kills + 1] = { t = t, m = trash[rand(#trash) + 1], x = 90 + rand(60) }
		end
	end
	-- a critical success on Cruel Barb and a 1 from Grubnik, so those facts show
	for _, k in ipairs(kills) do
		for _, e in ipairs(k.loot or {}) do
			if e.id == 5191 and e.w then
				e.n = 100
				for _, r in ipairs(rolls) do
					if r.id == 5191 and r.who == e.w then
						r.n = 100
					end
				end
			end
		end
	end
	for _, r in ipairs(rolls) do
		if r.who == "Grubnik" and r.n and not r.won then
			r.n = 1
			break
		end
	end
	for _, spec in ipairs(SAMPLE_TRASH) do
		local when = start + spec[1]
		if spec[3]:match("^[NGP]+$") then
			drops[#drops + 1] = rollOn(spec[2], when, spec[3])
		else
			drops[#drops + 1] = { t = when, id = spec[2], w = spec[3] }
		end
	end

	local moneyLog, m = {}, 0
	for i = 1, 20 do
		m = m + 500 + rand(3000)
		moneyLog[i] = { t = start + i * 110, v = m }
	end
	local function party(scale)
		return {
			Malice = { class = "PALADIN", amount = 412000 * scale, me = true },
			Thornwick = { class = "WARRIOR", amount = 388000 * scale },
			Vessa = { class = "MAGE", amount = 455000 * scale },
			Grubnik = { class = "HUNTER", amount = 301000 * scale },
			Oriel = { class = "PRIEST", amount = 52000 * scale },
		}
	end
	sample = {
		id = "sample",
		sample = true,
		me = "Malice",
		dungeon = "The Deadmines (sample)",
		startedAt = start,
		endedAt = t + 20,
		completedAt = finalT,
		closed = true,
		completed = true,
		kills = kills,
		drops = drops,
		rolls = rolls,
		money = m,
		moneyLog = moneyLog,
		deaths = 1,
		deathTimes = { start + 1450 },
		levels = { { t = start + 1260, l = 21 } },
		meter = {
			damage = party(1),
			healing = { Oriel = { class = "PRIEST", amount = 298000 }, Malice = { class = "PALADIN", amount = 41000, me = true } },
			interrupts = { Thornwick = { class = "WARRIOR", amount = 9 }, Vessa = { class = "MAGE", amount = 4 } },
		},
	}
	return sample
end
