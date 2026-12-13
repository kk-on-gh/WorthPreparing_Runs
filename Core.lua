local ADDON, L = ...
L.name = ADDON

L.TIMER_PIECE = "runs.timer"

-- read through, never copied into the save, so only what the player changed is stored
local DEFAULTS = {
	yAxis = "xp",
	view = "timeline",
	oneLine = false,
	bannerBest = true,
	stripBosses = true,
	stripPace = true,
	stripKills = true,
	stripGold = true,
	stripLevel = true,
	dropQuality = 2,
	dropGroup = true,
	dropSort = "time",
	dropSortDesc = false,
	dropColBoss = true,
	dropColWho = true,
	dropColRoll = true,
	dropColValue = true,
	dropColTime = true,
	banner = true,
	bannerScale = 2.5,
	bannerY = 15, -- percent of the screen down from the top
	valueBy = "highest", -- vendor, auction (Auctionator), highest
	keepRuns = 10, -- per dungeon, per character; 0 keeps all
	charFilter = "me",
	dungeonFilter = "all",
}

function L.API()
	local wp = _G.WorthPreparing
	local api = type(wp) == "table" and wp.API
	return (type(api) == "table" and (api.version or 0) >= 1) and api or nil
end

function L.Print(msg)
	local api = L.API()
	if api and api.ChatAllowed and not api.ChatAllowed() then
		return
	end
	DEFAULT_CHAT_FRAME:AddMessage("|cffd9a54aWorth Preparing: Runs|r: " .. tostring(msg))
end

function L.Now()
	return (GetServerTime and GetServerTime()) or time()
end

function L.Count(n, one, many)
	return n .. " " .. (n == 1 and one or many or one .. "s")
end

function L.Plain(v)
	if type(issecretvalue) == "function" and issecretvalue(v) then
		return nil
	end
	return v
end

-- Worth Preparing: Loot's public API, when it's installed and new enough to have one
function L.LootAPI()
	local t = _G.WorthPreparingLoot
	local api = type(t) == "table" and t.API
	return type(api) == "table" and type(api.IsWanted) == "function" and api or nil
end

-- Names the way WP shows them: first name only unless WP's "Show full character names" is on,
-- or two people in view share a first name. WP doesn't publish that setting yet, so its default applies.
function L.ShowFullNames()
	local api = L.API()
	if api and type(api.ShowFullNames) == "function" then
		local ok, on = pcall(api.ShowFullNames)
		return ok and on == true
	end
	return false
end

function L.ShortName(full, clash)
	if type(full) ~= "string" then
		return full
	end
	local first = full:match("^(%S+)%s")
	if not first or (clash and clash[first]) or L.ShowFullNames() then
		return full
	end
	return first
end

-- first names that more than one full name uses, from a list of full names
function L.NameClashes(names)
	local seen, clash = {}, {}
	for _, n in ipairs(names) do
		local first = type(n) == "string" and n:match("^(%S+)%s")
		if first then
			if seen[first] and seen[first] ~= n then
				clash[first] = true
			end
			seen[first] = seen[first] or n
		end
	end
	return clash
end

function L.InsideDungeon()
	local api = L.API()
	local list = api and api.CurrentDungeons and api.CurrentDungeons()
	return type(list) == "table" and #list > 0
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:SetScript("OnEvent", function(self, _, name)
	if name ~= ADDON then
		return
	end
	self:UnregisterEvent("ADDON_LOADED")
	local db = type(WorthPreparingRunsDB) == "table" and WorthPreparingRunsDB or {}
	WorthPreparingRunsDB = db
	db.extras, db.mobSort, db.mobSortDesc, db.dropOrder = nil, nil, nil, nil
	-- the rarity filter starts at uncommon now: nothing lower is recorded
	if type(db.dropQuality) == "number" and db.dropQuality < 2 then
		db.dropQuality = nil
	end
	for k, v in pairs(DEFAULTS) do
		if db[k] == v then
			db[k] = nil
		end
	end
	if type(db.runs) ~= "table" then
		db.runs = {}
	end
	L.db = setmetatable(db, { __index = DEFAULTS })
	if L.ApplyPanelHeight then
		L.ApplyPanelHeight()
	end
	if L.Recorder then
		L.Recorder.Start()
	end
end)

SLASH_WPRUNS1 = "/wpruns"
SlashCmdList.WPRUNS = function(msg)
	if msg and msg:lower():match("^%s*banner") then
		L.ShowBanner("Wailing Caverns", 1932, 1932 + 74)
		return
	end
	local api = L.API()
	if api and api.ShowTab then
		api.ShowTab("runs")
	end
end
