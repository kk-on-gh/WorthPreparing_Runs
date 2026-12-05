local ADDON, L = ...
local API = L.API()
if not (API and API.RegisterOptions) then
	return
end
local UI = API.UI

local function sample()
	L.ShowBanner("Wailing Caverns", 1932, L.db.bannerBest and (1932 + 74) or nil)
end

local function slider(box, y, text, min, max, step, key, show, onChange)
	local label = UI.CreateLabel(box, text, "GameFontHighlightSmall")
	label:SetPoint("TOPLEFT", 14, y)
	local value = UI.CreateLabel(box, show(L.db[key]), "GameFontHighlightSmall")
	local s = UI.CreateSmallSlider(box, 180, min, max, step, function() return L.db[key] end, function(v)
		v = math.floor(v / step + 0.5) * step
		if L.db[key] ~= v then
			L.db[key] = v
			value:SetText(show(v))
			onChange()
		end
	end)
	s:SetPoint("LEFT", label, "LEFT", 130, 0)
	value:SetPoint("LEFT", s, "RIGHT", 10, 0)
end

local function build(page)
	local box = UI.CreateSectionBox(page, -2, 144, "When you finish a dungeon")
	UI.CreateOptionCheckbox(box, 10, -30, "Show a \"Dungeon complete\" banner", L.db.banner, function(checked)
		L.db.banner = checked
	end, "Across the top of the screen for a few seconds, with the dungeon and your time. Click it to see the run.")
	local test = UI.CreateButton(box, "Show me", 80, 20, sample, "Shows a sample banner.")
	test:SetPoint("TOPRIGHT", -10, -30)
	UI.CreateOptionCheckbox(box, 10, -56, "Compare with your best time", L.db.bannerBest, function(checked)
		L.db.bannerBest = checked
	end, "Adds \"New best, 1:14 faster\" when you beat your fastest run of that dungeon, or \"First time finished\" the first time you finish it.")
	slider(box, -88, "Banner size", 1, 4, 0.1, "bannerScale", function(v) return string.format("%.1fx", v) end, sample)
	slider(box, -114, "Height on screen", 0, 80, 1, "bannerY", function(v) return string.format("%d%% down", v) end, sample)

	local saved = UI.CreateSectionBox(page, -154, 84, "Saved runs")
	slider(saved, -32, "Runs to keep", 0, 50, 1, "keepRuns", function(v)
		return v == 0 and "Keep all" or (v .. " per dungeon")
	end, function() end)
	local note = UI.CreateLabel(saved, "For each character. Your best time in each dungeon is always kept. Older runs go when a run ends or you log in.",
		"GameFontDisableSmall")
	note:SetPoint("TOPLEFT", 14, -50)
	note:SetPoint("RIGHT", saved, "RIGHT", -14, 0)
	note:SetJustifyH("LEFT")

	local value = UI.CreateSectionBox(page, -244, 76, "Loot value")
	local label = UI.CreateLabel(value, "Value loot by", "GameFontHighlightSmall")
	label:SetPoint("TOPLEFT", 14, -34)
	local has = L.Prices.HasAuctions()
	local drop = UI.CreateDropdown(value, {
		{ value = "highest", text = "The higher of the two" },
		{ value = "auction", text = "Auction price" },
		{ value = "vendor", text = "Vendor price" },
	}, function(v) return L.db.valueBy == v end, function(v)
		L.db.valueBy = v
	end, 180, 22)
	drop:SetPoint("LEFT", label, "LEFT", 130, 0)
	if not has and drop.SetEnabled then
		drop:SetEnabled(false)
	end
	local hint = UI.CreateLabel(value, has and "Auction prices are Auctionator's, from your last scan. Items that can't be sold there use the vendor price."
		or "Auction prices need Auctionator. Without it, loot is valued at vendor prices.", "GameFontDisableSmall")
	hint:SetPoint("TOPLEFT", 14, -56)
	hint:SetPoint("RIGHT", value, "RIGHT", -14, 0)
	hint:SetJustifyH("LEFT")

	-- Dungeon Journal's own tracker window shows much of what Runs' Mini Panel strip does
	local dj = UI.CreateSectionBox(page, -328, 76, "Dungeon Journal")
	local hidden = L.Journal.TrackerHidden()
	local check = UI.CreateOptionCheckbox(dj, 10, -30, "Hide Dungeon Journal's tracker in dungeons", hidden == true, function(checked)
		L.Journal.SetTrackerHidden(checked)
	end, "This is Dungeon Journal's own \"Never track dungeons\" setting (its Options, Dungeon Tracker), so changing it here changes it there too. Dungeon Journal still logs your runs.")
	local why = UI.CreateLabel(dj, hidden == nil and "Needs a Dungeon Journal with its Dungeon Tracker."
		or "Its tracker shows the time, XP, gold and bosses, like Runs' Mini Panel strip.", "GameFontDisableSmall")
	why:SetPoint("TOPLEFT", 14, -56)
	why:SetPoint("RIGHT", dj, "RIGHT", -14, 0)
	why:SetJustifyH("LEFT")
	if hidden == nil and check.SetEnabled then
		check:SetEnabled(false)
		if check.label then
			check.label:SetTextColor(0.5, 0.5, 0.5)
		end
	end
	-- changed in Dungeon Journal while this page was closed? show its current value
	page:HookScript("OnShow", function()
		local now = L.Journal.TrackerHidden()
		if now ~= nil then
			check:SetChecked(now)
		end
	end)
	return 410
end

API.RegisterOptions({ id = "runs", label = "Runs", addon = ADDON, build = build })

-- patch notes on WP's About tab
if API.RegisterChangelog and L.CHANGELOG then
	API.RegisterChangelog({ id = "runs", label = "Runs", addon = ADDON, entries = L.CHANGELOG })
end
