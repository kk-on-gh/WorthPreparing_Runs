local _, L = ...

-- Every read of ForeverDungeonJournal lives here: its reference data only (bosses, encounter IDs, boss loot),
-- read live and guarded, since its namespace isn't a public API and can change in any update.
local J = {}
L.Journal = J

local function fdj()
	local t = _G.ForeverDungeonJournal_NS
	return type(t) == "table" and type(t.DB) == "table" and t or nil
end

function J.Available()
	return fdj() ~= nil
end

-- the Scarlet Monastery wing DJ is sure you're in (map, room or the entrance used); nil when it's guessing
function J.ScarletWing()
	local t = fdj()
	if not (t and type(t.InScarletMonastery) == "function" and type(t.ResolveScarletWing) == "function") then
		return nil
	end
	local ok, inside = pcall(t.InScarletMonastery)
	if not ok or not inside then
		return nil
	end
	local ok2, wing, _, sure = pcall(t.ResolveScarletWing)
	return ok2 and sure and type(wing) == "string" and wing or nil
end

-- the game's encounter ID: dungeon, boss name
function J.Encounter(id)
	local t = fdj()
	local map = t and type(t.RUNLOG_ENCOUNTERS) == "table" and t.RUNLOG_ENCOUNTERS
	local hit = map and map[tonumber(id) or 0]
	if type(hit) == "table" then
		return hit[1], hit[2]
	end
end

local cache = {}

-- bosses and rares of a dungeon, in DJ's order: { name, rare, dungeon, needed (counts toward finishing), group (a fight
-- several bosses share), names = { [lowercase name or alias] = true }, items = { [id] = true } }
function J.Bosses(dungeon)
	if cache[dungeon] then
		return cache[dungeon]
	end
	local t = fdj()
	local page = t and t.DB[dungeon]
	local list = {}
	if type(page) == "table" then
		for _, boss in ipairs(type(page.bosses) == "table" and page.bosses or {}) do
			if type(boss) == "table" and type(boss.name) == "string" and not boss.trash and not boss.recipeTab
				and not boss.fdjDungeon and not boss.listHidden then
				local faction = UnitFactionGroup("player")
				local needed = not boss.rare and not boss.spawnQuest and not boss.summonItem and not boss.optional
					and not boss.childOf and not boss.children
					and not (type(boss.factionOnly) == "string" and boss.factionOnly ~= faction)
				local entry = {
					name = boss.name, rare = boss.rare and true or false, dungeon = dungeon, names = {}, items = {},
					needed = needed and true or false,
					group = type(boss.fightGroup) == "string" and boss.fightGroup or boss.name,
				}
				entry.names[boss.name:lower()] = true
				for _, alias in ipairs(type(boss.aliases) == "table" and boss.aliases or {}) do
					if type(alias) == "string" then
						entry.names[alias:lower()] = true
					end
				end
				for _, raw in ipairs(type(boss.loot) == "table" and boss.loot or {}) do
					local id = type(raw) == "table" and tonumber(raw[1] or raw.id)
					if id then
						entry.items[id] = true
					end
				end
				list[#list + 1] = entry
			end
		end
	end
	cache[dungeon] = list
	return list
end

-- a boss or rare by name, in any of the dungeons (wings) you're in
function J.FindBoss(dungeons, name)
	if type(name) ~= "string" then
		return nil
	end
	local lname = name:lower()
	for _, dungeon in ipairs(dungeons or {}) do
		for _, boss in ipairs(J.Bosses(dungeon)) do
			if boss.names[lname] then
				return boss
			end
		end
	end
end

-- the fights a dungeon needs for "done" (DJ's rule), and the last of them in DJ's order
function J.Needed(dungeon)
	local needed, last = {}, nil
	for _, boss in ipairs(J.Bosses(dungeon)) do
		if boss.needed then
			needed[boss.group] = true
			last = boss.group
		end
	end
	return needed, last
end

-- DJ's own "Never track dungeons" setting (its Options, Dungeon Tracker): Runs shows and flips the same
-- switch, so there's one setting, kept by DJ. nil when this DJ doesn't have it.
function J.TrackerHidden()
	local t = fdj()
	if not (t and type(t.TrackerOption) == "function" and type(t.SetTrackerOption) == "function") then
		return nil
	end
	local ok, on = pcall(t.TrackerOption, "never")
	if not ok then
		return nil
	end
	return on == true
end

function J.SetTrackerHidden(on)
	local t = fdj()
	if t and type(t.SetTrackerOption) == "function" then
		pcall(t.SetTrackerOption, "never", on and true or false)
	end
end
