local ADDON, L = ...

function L.FormatTime(sec)
	sec = math.max(0, math.floor(sec or 0))
	local h, m, s = math.floor(sec / 3600), math.floor(sec / 60) % 60, sec % 60
	if h > 0 then
		return string.format("%d:%02d:%02d", h, m, s)
	end
	return string.format("%d:%02d", m, s)
end

function L.FormatMoney(copper)
	copper = math.floor(copper or 0)
	local coins = (C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString) or _G.GetCoinTextureString
	if coins then
		return coins(copper)
	end
	return string.format("%dg %ds %dc", copper / 10000, (copper / 100) % 100, copper % 100)
end

function L.FormatNumber(n)
	n = n or 0
	if n >= 1e6 then
		return string.format("%.1fM", n / 1e6)
	elseif n >= 1e4 then
		return string.format("%.0fK", n / 1e3)
	end
	return BreakUpLargeNumbers and BreakUpLargeNumbers(math.floor(n)) or tostring(math.floor(n))
end

local API = L.API()
if not (API and API.RegisterGuidePanel and API.guideKinds and API.guideKinds.strip) then
	return
end
local UI = API.UI

-- one line; or two (time and bosses, stats) plus a line each for pace and time to level when they're on
local ONE_H, TWO_H = 18, 36
local holders = {}
local AHEAD, BEHIND = "59e673", "ff8c66"

-- an added line: the small font's size plus the gap between lines (WP's theme can change the font)
local function lineHeight()
	local holder = holders[1]
	local _, size = holder and holder.more:GetFont()
	if not size then
		local font = _G.GameFontHighlightSmall
		_, size = font and font:GetFont()
	end
	return math.ceil((size or 10) + 3)
end

local function height()
	if L.db.oneLine then
		return ONE_H
	end
	return TWO_H + ((L.db.stripPace and 1 or 0) + (L.db.stripLevel and 1 or 0)) * lineHeight()
end

local function minutes(m)
	m = math.max(1, math.floor(m + 0.5))
	if m >= 60 then
		return string.format("~%d h %d min", math.floor(m / 60), m % 60)
	end
	return "~" .. m .. " min"
end

-- the strip's words for a run: { time, done, stats, bosses, pace, paceShort, level }
local function describe(view, run)
	local info = {
		duration = view.duration,
		done = view.done,
		stats = L.FormatNumber(view.xp) .. " XP",
	}
	-- the compact line leaves out kills, gold and time to level
	local compact = L.db.oneLine
	if L.db.stripKills and not compact then
		info.stats = info.stats .. "   " .. view.kills .. " kills"
	end
	if L.db.stripGold and not compact then
		info.stats = info.stats .. "   " .. L.FormatMoney(view.money)
	end
	if L.db.stripBosses then
		local down, total
		if run.sampleStrip then
			down, total = run.sampleStrip.down, run.sampleStrip.total
		else
			down, total = L.BossProgress(run)
		end
		if total then
			info.bosses = down .. " of " .. L.Count(total, "boss", "bosses")
			info.bossesShort = down .. "/" .. total
		end
	end
	if L.db.stripPace then
		local boss, delta, best
		if run.sampleStrip then
			boss, delta, best = run.sampleStrip.boss, run.sampleStrip.delta, run.sampleStrip.best
		else
			boss, delta, best = L.Pace(run)
		end
		if boss and delta then
			local word = delta <= 0 and "ahead" or "behind"
			local color = delta <= 0 and AHEAD or BEHIND
			local gap = L.FormatTime(math.abs(delta))
			info.pace = string.format("%s: |cff%s%s %s|r of your best", boss, color, gap, word)
			info.paceShort = string.format("|cff%s%s %s|r", color, gap, word)
		elseif best then
			info.pace = "Your best here: " .. L.FormatTime(best)
			info.paceShort = "best " .. L.FormatTime(best)
		end
	end
	if L.db.stripLevel and not compact then
		local m, level
		if run.sampleStrip then
			m, level = run.sampleStrip.levelIn, run.sampleStrip.level
		else
			m, level = L.LevelETA(run)
		end
		if m then
			info.level = "Level " .. level .. " in " .. minutes(m)
		end
	end
	return info
end

local function layout(holder)
	local one = L.db and L.db.oneLine
	holder.stats:ClearAllPoints()
	holder.extra:ClearAllPoints()
	holder.more:ClearAllPoints()
	holder.level:ClearAllPoints()
	if one then
		holder.time:SetFontObject("GameFontNormal")
		holder.stats:SetPoint("LEFT", holder.time, "RIGHT", 10, 0)
		holder.stats:SetPoint("RIGHT", holder, "RIGHT", -4, 0)
		holder.extra:Hide()
		holder.more:Hide()
		holder.level:Hide()
	else
		holder.time:SetFontObject("GameFontNormalLarge")
		holder.extra:SetPoint("LEFT", holder.time, "RIGHT", 10, 0)
		holder.extra:SetPoint("RIGHT", holder, "RIGHT", -4, 0)
		holder.extra:Show()
		holder.stats:SetPoint("TOPLEFT", holder.time, "BOTTOMLEFT", 0, -2)
		holder.stats:SetPoint("RIGHT", holder, "RIGHT", -4, 0)
		holder.more:SetPoint("TOPLEFT", holder.stats, "BOTTOMLEFT", 0, -3)
		holder.more:SetPoint("RIGHT", holder, "RIGHT", -4, 0)
		holder.more:SetShown(L.db.stripPace)
		local above = L.db.stripPace and holder.more or holder.stats
		holder.level:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -3)
		holder.level:SetPoint("RIGHT", holder, "RIGHT", -4, 0)
		holder.level:SetShown(L.db.stripLevel)
	end
	holder.timeShape = nil
end

-- the time's box is as wide as its widest digits, so what's beside it holds still as it ticks
local function sizeTime(holder, shape)
	if holder.timeShape == shape then
		return
	end
	holder.timeShape = shape
	holder.time:SetWidth(0)
	if not shape then
		return
	end
	holder.time:SetText(shape)
	local w = holder.time.GetUnboundedStringWidth and holder.time:GetUnboundedStringWidth() or holder.time:GetStringWidth()
	holder.time:SetWidth(math.ceil(w) + 2)
end

-- parts may be nil anywhere, so walk by count, not ipairs
local function join(gap, ...)
	local out = {}
	for i = 1, select("#", ...) do
		local p = select(i, ...)
		if p and p ~= "" then
			out[#out + 1] = p
		end
	end
	return table.concat(out, gap)
end

local function fill(holder, info)
	local one = L.db and L.db.oneLine
	if not info then
		sizeTime(holder, nil)
		holder.time:SetText("Not started")
		holder.stats:SetText(one and "" or "The timer starts on the first pull.")
		holder.extra:SetText("")
		holder.more:SetText("")
		holder.level:SetText("")
		return
	end
	sizeTime(holder, info.duration >= 3600 and "8:88:88" or "88:88")
	holder.time:SetJustifyH("LEFT")
	holder.time:SetText(L.FormatTime(info.duration))
	local done = info.done and "|cff59e673Done|r" or nil
	if one then
		-- one row, most important first: whatever doesn't fit is cut from the end
		holder.stats:SetText(join("   ", done, info.bossesShort, info.paceShort, info.stats, info.level))
	else
		holder.extra:SetText(join("   ", done, info.bosses))
		holder.stats:SetText(info.stats)
		holder.more:SetText(info.pace or "")
		holder.level:SetText(info.level or "")
	end
end

local function current()
	local run = L.CurrentRun()
	if run and run.startedAt then
		return describe(L.BuildRun(run), run)
	end
end

local function create(holder)
	holder.time = UI.CreateLabel(holder, "", "GameFontNormalLarge")
	holder.time:SetPoint("TOPLEFT", 4, -2)
	holder.extra = UI.CreateLabel(holder, "", "GameFontHighlightSmall")
	holder.extra:SetJustifyH("LEFT")
	holder.extra:SetWordWrap(false)
	holder.stats = UI.CreateLabel(holder, "", "GameFontHighlightSmall")
	holder.stats:SetJustifyH("LEFT")
	holder.stats:SetWordWrap(false)
	holder.more = UI.CreateLabel(holder, "", "GameFontHighlightSmall")
	holder.more:SetJustifyH("LEFT")
	holder.more:SetWordWrap(false)
	holder.level = UI.CreateLabel(holder, "", "GameFontHighlightSmall")
	holder.level:SetJustifyH("LEFT")
	holder.level:SetWordWrap(false)
	holders[#holders + 1] = holder
	layout(holder)
end

local function build(holder)
	create(holder)
	local elapsed = 0
	holder:SetScript("OnUpdate", function(self, dt)
		elapsed = elapsed + dt
		if elapsed >= 1 then
			elapsed = 0
			fill(self, current())
		end
	end)
end

-- a made-up run mid-dungeon for the arranger's preview
local SAMPLE_VIEW = { duration = 1318, xp = 6420, kills = 23, money = 18734 }
local SAMPLE_RUN = { sampleStrip = { down = 4, total = 8, boss = "Mr. Smite", delta = -40, best = 1857, levelIn = 14, level = 22 } }

local function sample()
	return describe(SAMPLE_VIEW, SAMPLE_RUN)
end

local function preview(holder)
	create(holder)
	holder.sample = true
	fill(holder, sample())
end

function L.ApplyPanelHeight()
	if API.guidePanelResize then
		API.SetGuidePanelSize(L.TIMER_PIECE, { height = height() })
	end
	for _, holder in ipairs(holders) do
		layout(holder)
		fill(holder, holder.sample and sample() or current())
	end
end

local function settings(pane)
	local y, notCompact = 0, {}
	local function shade()
		local compact = L.db.oneLine
		for _, c in ipairs(notCompact) do
			if c.SetEnabled then
				c:SetEnabled(not compact)
			end
			if c.label then
				c.label:SetTextColor(compact and 0.5 or 1, compact and 0.5 or 1, compact and 0.5 or 1)
			end
		end
	end
	local function check(text, key, tip, compactHides)
		local c = UI.CreateOptionCheckbox(pane, -2, y, text, L.db[key], function(checked)
			L.db[key] = checked
			L.ApplyPanelHeight()
			shade()
		end, compactHides and (tip .. " Not shown on the compact line.") or tip)
		if compactHides then
			notCompact[#notCompact + 1] = c
		end
		y = y - 26
	end
	if API.guidePanelResize then
		check("Compact line", "oneLine", "Everything side by side in one short row, most important first. What doesn't fit is cut from the end.")
	end
	check("Bosses killed", "stripBosses", "How many of the bosses that count for finishing are down, like \"4 of 8 bosses\".")
	check("Pace against your best", "stripPace", "After each boss, how far ahead or behind your fastest run you are at that boss.")
	check("Kills", "stripKills", "How many enemies your group has killed this run.", true)
	check("Gold looted", "stripGold", "The gold you've looted this run.", true)
	check("Time to next level", "stripLevel", "How long until you level at this run's pace. Hidden at max level.", true)
	shade()
	pane:SetHeight(-y)
end

API.RegisterGuidePanel({
	id = L.TIMER_PIECE,
	label = "run stats",
	addon = ADDON,
	kind = "strip",
	height = TWO_H + 2 * 13,
	order = 300,
	wants = L.InsideDungeon,
	build = build,
	refresh = function(holder) fill(holder, current()) end,
	preview = preview,
	settings = settings,
})
L.panelPiece = true

-- the strip in the arranger's preview, wherever the player has put it
if API.RegisterTourTarget then
	API.RegisterTourTarget("runs.strip", function()
		for _, holder in ipairs(holders) do
			if holder.sample and holder:IsVisible() and holder:GetTop() then
				return holder
			end
		end
	end)
end
