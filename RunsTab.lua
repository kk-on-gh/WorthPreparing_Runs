local ADDON, L = ...

local API = L.API()
if not (API and API.RegisterTab) then
	return
end
local UI, Skin = API.UI, API.UI.Skin

local LIST_W, ROW_H = 210, 50
local HEADER_H = 56
local TOP = HEADER_H + 6
local SIDE_W = 300
local PAD_L, PAD_B, PAD_T, PAD_R = 46, 18, 8, 10

local Y_AXES = {
	{ value = "xp", text = "XP earned" },
	{ value = "kills", text = "Kills" },
	{ value = "money", text = "Gold looted" },
}

local MARKS = {
	boss = { icon = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8", word = "Boss" },
	rare = { icon = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_1", word = "Rare" },
	level = { icon = "Interface\\Buttons\\Arrow-Up-Up", word = "Level up" },
	death = { icon = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_7", word = "Death" },
}
local MARK_ORDER = { "boss", "rare", "level", "death" }

local METER_LABELS = {
	damage = "Damage done",
	healing = "Healing done",
	absorbs = "Absorbs",
	taken = "Damage taken",
	interrupts = "Interrupts",
	dispels = "Dispels",
}

local tab = {}

-- a name in its class color, from the color's numbers (no reliance on the color object's helpers)
local function classColored(text, class)
	local c = RAID_CLASS_COLORS and class and RAID_CLASS_COLORS[class]
	if not (c and c.r) then
		return text
	end
	return string.format("|cff%02x%02x%02x%s|r", c.r * 255, c.g * 255, c.b * 255, text)
end

-- a player's name as it shows: see L.ShortName
local function nm(full)
	return L.ShortName(full, tab.clash)
end

-- one of your characters' names, checked against your other characters like WP's character list
local function charName(guid)
	local names = {}
	for _, c in ipairs(L.Characters()) do
		names[#names + 1] = c.name
	end
	local name = L.CharacterName(guid)
	if name == L.UNKNOWN_CHARACTER then
		return name
	end
	return L.ShortName(name, L.NameClashes(names))
end

-- "on Kerulia at level 25 to 26"
local function whoLine(run, view)
	local owner = L.Owner[run]
	local who = owner and charName(owner) or view.me
	local level = view.levelFrom and (view.levelTo and view.levelTo ~= view.levelFrom
		and (" at level " .. view.levelFrom .. " to " .. view.levelTo) or (" at level " .. view.levelFrom)) or ""
	return who and ("on " .. who .. level) or (level ~= "" and level:sub(2)) or ""
end
local selected, view, meterKey = nil, nil, "damage"

local function formatY(axis, v)
	if axis == "money" then
		return L.FormatMoney(math.floor(v / 100) * 100)
	end
	return L.FormatNumber(v)
end

-- linear between points, so the crosshair and markers sit on the drawn line
local function valueAt(points, axis, t)
	local prev = points[1]
	for i = 2, #points do
		local p = points[i]
		if p.t >= t then
			local span = p.t - prev.t
			local f = span > 0 and (t - prev.t) / span or 1
			return prev[axis] + (p[axis] - prev[axis]) * f
		end
		prev = p
	end
	return prev and prev[axis] or 0
end

-- Graph
local function niceMax(v)
	if v <= 0 then
		return 1
	end
	local mag = 10 ^ math.floor(math.log10(v))
	for _, m in ipairs({ 1, 2, 2.5, 5, 10 }) do
		if m * mag >= v then
			return m * mag
		end
	end
	return v
end

local function pooled(pool, make)
	pool.used = (pool.used or 0) + 1
	local obj = pool[pool.used]
	if not obj then
		obj = make()
		pool[pool.used] = obj
	end
	obj:Show()
	return obj
end

-- every other row gets a faint band, the way Loot's lists do
local function stripe(row, on)
	if not row.stripe then
		row.stripe = row:CreateTexture(nil, "BACKGROUND", nil, -1)
		row.stripe:SetAllPoints()
		if Skin.Hover then
			Skin.Hover(row.stripe, 0.05)
		else
			row.stripe:SetColorTexture(1, 1, 1, 0.05)
		end
	end
	row.stripe:SetShown(on)
end

local function releaseAll(pool)
	for i = 1, #pool do
		pool[i]:Hide()
	end
	pool.used = 0
end

local function drawGraph()
	local plot = tab.plot
	releaseAll(tab.lines)
	releaseAll(tab.grid)
	releaseAll(tab.labels)
	releaseAll(tab.markers)
	if not view then
		tab.empty:Show()
		return
	end
	tab.empty:Hide()
	local w, h = plot:GetWidth(), plot:GetHeight()
	if w <= 0 or h <= 0 then
		return
	end
	local axis = L.db.yAxis
	local tMax = math.max(view.span or view.duration, 1)
	local top = 0
	for _, p in ipairs(view.points) do
		top = math.max(top, p[axis] or 0)
	end
	top = niceMax(top)
	tab.scale = { tMax = tMax, top = top, w = w, h = h }
	local function X(t) return math.max(0, math.min(w, t / tMax * w)) end
	local function Y(v) return v / top * h end

	for i = 0, 4 do
		local y = h * i / 4
		local g = pooled(tab.grid, function()
			local tex = plot:CreateTexture(nil, "BACKGROUND", nil, 1)
			tex:SetHeight(1)
			return tex
		end)
		g:SetColorTexture(1, 1, 1, i == 0 and 0.25 or 0.07)
		g:ClearAllPoints()
		g:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", 0, y)
		g:SetPoint("BOTTOMRIGHT", plot, "BOTTOMRIGHT", 0, y)
		local lab = pooled(tab.labels, function() return UI.CreateLabel(tab.graphBox, "", "GameFontDisableSmall") end)
		lab:ClearAllPoints()
		lab:SetPoint("RIGHT", plot, "BOTTOMLEFT", -4, y)
		lab:SetText(formatY(axis, top * i / 4))
	end
	for i = 0, 4 do
		local lab = pooled(tab.labels, function() return UI.CreateLabel(tab.graphBox, "", "GameFontDisableSmall") end)
		lab:ClearAllPoints()
		local side = i == 0 and "TOPLEFT" or i == 4 and "TOPRIGHT" or "TOP"
		lab:SetPoint(side, plot, "BOTTOMLEFT", w * i / 4, -3)
		lab:SetText(L.FormatTime(tMax * i / 4))
	end

	local r, g, b = Skin.AccentColor()
	-- one vertex per ~2px, last point always kept
	local verts, n = {}, #view.points
	for i, p in ipairs(view.points) do
		local x, y = X(p.t), Y(p[axis] or 0)
		local last = verts[#verts]
		if not last or i == n or x - last[1] >= 2 then
			verts[#verts + 1] = { x, y }
		else
			last[2] = y
		end
	end
	for i = 2, #verts do
		local line = pooled(tab.lines, function()
			local l = plot:CreateLine(nil, "ARTWORK")
			l:SetThickness(2)
			if l.SetSnapToPixelGrid then
				l:SetSnapToPixelGrid(false)
				l:SetTexelSnappingBias(0)
			end
			return l
		end)
		line:SetColorTexture(r, g, b, 1)
		line:SetStartPoint("BOTTOMLEFT", plot, verts[i - 1][1], verts[i - 1][2])
		line:SetEndPoint("BOTTOMLEFT", plot, verts[i][1], verts[i][2])
	end

	for _, m in ipairs(view.marks) do
		local spec = MARKS[m.kind]
		if spec then
			local btn = pooled(tab.markers, function()
				local b = CreateFrame("Frame", nil, plot)
				b:SetSize(14, 14)
				b:EnableMouse(true)
				b.icon = b:CreateTexture(nil, "OVERLAY")
				b.icon:SetAllPoints()
				b.stem = b:CreateTexture(nil, "BORDER")
				b.stem:SetWidth(1)
				b:SetScript("OnEnter", function(self)
					tab.onMark = true
					tab.cross:Hide()
					tab.dot:Hide()
					GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
					GameTooltip:AddLine(self.mark.label, 1, 1, 1)
					GameTooltip:AddLine(MARKS[self.mark.kind].word .. " at " .. L.FormatTime(self.mark.t), 0.8, 0.8, 0.8)
					if self.mark.detail then
						GameTooltip:AddLine(self.mark.detail, 0.8, 0.8, 0.8)
					end
					for _, e in ipairs(type(self.mark.loot) == "table" and self.mark.loot or {}) do
						local name, _, quality = (C_Item and C_Item.GetItemInfo or GetItemInfo)(e.id)
						local c = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
						local item = name and c and c.hex .. name .. "|r" or name or ("Item " .. tostring(e.id))
						local who = e.w and (nm(e.w) .. (e.r and (" (" .. e.r .. ")") or "")) or "Not looted"
						GameTooltip:AddDoubleLine(item, who, 1, 1, 1, 0.8, 0.8, 0.8)
					end
					GameTooltip:AddLine(Y_AXES[1].text .. " so far: " .. L.FormatNumber(valueAt(view.points, "xp", self.mark.t)), 0.8, 0.8, 0.8)
					GameTooltip:Show()
				end)
				b:SetScript("OnLeave", function()
					tab.onMark = false
					GameTooltip:Hide()
				end)
				return b
			end)
			btn.mark = m
			btn.icon:SetTexture(spec.icon)
			local x, y = X(m.t), Y(valueAt(view.points, axis, m.t))
			btn:ClearAllPoints()
			btn:SetPoint("BOTTOM", plot, "BOTTOMLEFT", x, math.min(y + 4, h - 14))
			btn.stem:ClearAllPoints()
			btn.stem:SetPoint("BOTTOM", plot, "BOTTOMLEFT", x, 0)
			btn.stem:SetHeight(math.max(1, y))
			btn.stem:SetColorTexture(1, 1, 1, m.kind == "boss" and 0.18 or 0.08)
		end
	end
end

local function updateCrosshair()
	local plot, s = tab.plot, tab.scale
	if tab.onMark then
		return
	end
	if not (view and s) or not plot:IsMouseOver() then
		if tab.cross:IsShown() then
			tab.cross:Hide()
			tab.dot:Hide()
			if GameTooltip:IsOwned(plot) then
				GameTooltip:Hide()
			end
		end
		return
	end
	local cx = GetCursorPosition() / plot:GetEffectiveScale() - plot:GetLeft()
	local t = math.max(0, math.min(s.tMax, cx / s.w * s.tMax))
	local axis = L.db.yAxis
	local v = valueAt(view.points, axis, t)
	local x, y = t / s.tMax * s.w, v / s.top * s.h
	tab.cross:ClearAllPoints()
	tab.cross:SetPoint("TOP", plot, "TOPLEFT", x, 0)
	tab.cross:SetPoint("BOTTOM", plot, "BOTTOMLEFT", x, 0)
	tab.cross:Show()
	tab.dot:ClearAllPoints()
	tab.dot:SetPoint("CENTER", plot, "BOTTOMLEFT", x, y)
	tab.dot:Show()
	GameTooltip:SetOwner(plot, "ANCHOR_CURSOR")
	GameTooltip:AddLine(L.FormatTime(t), 1, 1, 1)
	for _, a in ipairs(Y_AXES) do
		local hl = a.value == axis
		GameTooltip:AddDoubleLine(a.text, formatY(a.value, valueAt(view.points, a.value, t)), 0.8, 0.8, 0.8, hl and 1 or 0.8, hl and 0.82 or 0.8, hl and 0 or 0.8)
	end
	GameTooltip:Show()
end

-- Stats
local SUMMARY_ROWS = { "Time", "Best time", "XP", "Gold looted", "Kills", "Deaths" }

local function bestText()
	local best, bestRun = L.BestTime(view.dungeon, selected, L.Owner[selected])
	local mine = selected and selected.completedAt and view.duration
	if mine and (not best or mine <= best) then
		return L.FormatTime(mine) .. "  |cff59e673this run|r"
	elseif best then
		return L.FormatTime(best) .. "  |cffaaaaaa" .. date("%b %d", bestRun.startedAt) .. "|r"
	end
	return "|cffaaaaaaNo finished run yet|r"
end

local BOSS_COLUMNS = {
	{ text = "Boss" },
	{ text = "Killed at", width = 56 },
	{ text = "Split", width = 50 },
}

-- each boss and rare in kill order: when it died and how long since the one before (or the start)
local function fillBosses()
	releaseAll(tab.bossRows)
	if not view then
		tab.bossEmpty:Hide()
		return
	end
	local y, prev = 0, 0
	for _, m in ipairs(view.marks) do
		if m.kind == "boss" or m.kind == "rare" then
			local row = pooled(tab.bossRows, function()
				local r = CreateFrame("Frame", nil, tab.bossChild)
				r:SetHeight(16)
				r.cells = {}
				local right = r
				for i = #BOSS_COLUMNS, 2, -1 do
					local cell = UI.CreateLabel(r, "", "GameFontHighlightSmall")
					cell:SetWidth(BOSS_COLUMNS[i].width)
					cell:SetJustifyH("RIGHT")
					cell:SetPoint("RIGHT", right, right == r and "RIGHT" or "LEFT", right == r and -2 or -4, 0)
					r.cells[i] = cell
					right = cell
				end
				local name = UI.CreateLabel(r, "", "GameFontHighlightSmall")
				name:SetPoint("LEFT", 4, 0)
				name:SetPoint("RIGHT", right, "LEFT", -4, 0)
				name:SetJustifyH("LEFT")
				name:SetWordWrap(false)
				r.cells[1] = name
				return r
			end)
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", 0, -y)
			row:SetPoint("RIGHT", tab.bossChild, "RIGHT")
			row.cells[1]:SetText("|T" .. MARKS[m.kind].icon .. ":12|t " .. m.label)
			row.cells[2]:SetText(L.FormatTime(m.t))
			row.cells[3]:SetText("|cffaaaaaa+" .. L.FormatTime(m.t - prev) .. "|r")
			stripe(row, (y / 16) % 2 == 1)
			prev = m.t
			y = y + 16
		end
	end
	tab.bossEmpty:SetShown(y == 0)
	tab.bossChild:SetHeight(math.max(1, y))
end

local function fillStats()
	if not view then
		for _, row in ipairs(tab.summaryRows) do
			row:SetText("")
		end
		fillBosses()
		tab.party:SetText("")
		return
	end
	local perHour = view.duration > 60 and (view.xp / view.duration * 3600) or 0
	local values = {
		L.FormatTime(view.duration),
		bestText(),
		L.FormatNumber(view.xp) .. "  (" .. L.FormatNumber(perHour) .. " an hour)",
		L.FormatMoney(view.money),
		string.format("%d  (%s, %s, %s)", view.kills, L.Count(view.bosses, "boss", "bosses"),
			L.Count(view.rares, "rare"), L.Count(view.trash, "other")),
		tostring(view.deaths),
	}
	for i, row in ipairs(tab.summaryRows) do
		row:SetText(values[i])
	end
	fillBosses()

	local rows = {}

	local list = view.meter[meterKey]
	if not list or #list == 0 then
		tab.party:SetText("|cffaaaaaaNothing recorded. Runs reads the game's damage meter between fights.|r")
		return
	end
	local total = 0
	for _, row in ipairs(list) do
		total = total + row.amount
	end
	rows = {}
	for _, row in ipairs(list) do
		local name = classColored(nm(row.name), row.class)
		rows[#rows + 1] = string.format("%s%s  %s  |cffaaaaaa%d%%|r", name, row.me and " (you)" or "", L.FormatNumber(row.amount), total > 0 and row.amount / total * 100 or 0)
	end
	tab.party:SetText(table.concat(rows, "\n"))
end

-- Drops view
local function itemInfo(id)
	local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	if not get then
		return nil
	end
	local name, link, quality, level, _, _, _, _, _, icon, price = get(id)
	return name, link, quality, icon, level, price
end

local QUALITIES = {
	{ value = 2, text = "Uncommon and better" },
	{ value = 3, text = "Rare and better" },
	{ value = 4, text = "Epic and better" },
}

-- the Drops table: Item stretches, the rest keep their width (winner and boss give way first on a narrow window).
-- Boss only shows when the list isn't grouped by boss. `desc`: the first click sorts high to low.
local DROP_COLUMNS = {
	{ key = "item", text = "Item", desc = true },
	{ key = "boss", text = "Boss", width = 110, min = 56, opt = "dropColBoss" },
	{ key = "who", text = "Winner", width = 110, min = 56, opt = "dropColWho" },
	{ key = "roll", text = "Roll", width = 62, opt = "dropColRoll", desc = true },
	{ key = "value", text = "Value", width = 84, right = true, opt = "dropColValue", desc = true },
	{ key = "time", text = "Time", width = 42, right = true, opt = "dropColTime" },
}
local COL_GAP, ITEM_MIN, ICON_W = 8, 60, 24
-- still too narrow at their smallest: these go first
local DROP_LAST = { "time", "boss", "roll", "value", "who" }

local fillDrops, fillLootStats, fillWanted, rollsOn
local refillQueued
local function queueRefill()
	if refillQueued then
		return
	end
	refillQueued = true
	C_Timer.After(0.1, function()
		refillQueued = false
		if tab.dropsBox:IsShown() then
			fillDrops()
		end
	end)
end

-- an item whose quality isn't known yet shows until it loads, then the list is redrawn
local function passes(id)
	local _, _, quality = itemInfo(id)
	if quality == nil then
		if Item and Item.CreateFromItemID then
			Item:CreateFromItemID(id):ContinueOnItemLoad(queueRefill)
		end
		return true
	end
	return quality >= L.db.dropQuality
end

local function paintDrop(row)
	local id = row.itemID
	local name, _, quality, icon = itemInfo(id)
	local c = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
	row.name:SetText(name and c and (c.hex .. name .. "|r") or name or ("Item " .. id))
	row.icon:SetTexture(icon or (C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(id)) or 134400)
	row.hit:SetWidth(18 + 6 + math.min(row.name:GetStringWidth(), row.name:GetWidth()) + 2)
	if not name and Item and Item.CreateFromItemID then
		Item:CreateFromItemID(id):ContinueOnItemLoad(queueRefill)
	end
end

local function columnShown(col)
	if col.key == "item" then
		return true
	end
	if col.key == "boss" and L.db.dropGroup then
		return false
	end
	return L.db[col.opt] ~= false
end

-- widths for a row this wide: { {col, width, right} } right to left, and the room left for the item
local function columnLayout(width)
	local cols, fixed = {}, 0
	for _, col in ipairs(DROP_COLUMNS) do
		if col.width and columnShown(col) then
			cols[#cols + 1] = { col = col, width = col.width }
			fixed = fixed + col.width + COL_GAP
		end
	end
	local short = ITEM_MIN - (width - ICON_W - fixed - 4)
	for _, key in ipairs({ "who", "boss" }) do
		for _, c in ipairs(cols) do
			if short > 0 and c.col.key == key then
				local give = math.min(short, c.width - c.col.min)
				c.width, fixed, short = c.width - give, fixed - give, short - give
			end
		end
	end
	for _, key in ipairs(DROP_LAST) do
		for i = #cols, 1, -1 do
			if short > 0 and cols[i].col.key == key then
				short = short - cols[i].width - COL_GAP
				table.remove(cols, i)
			end
		end
	end
	-- a dropped column can leave room to widen the names again
	for _, c in ipairs(cols) do
		if short < 0 and c.width < c.col.width then
			local take = math.min(-short, c.col.width - c.width)
			c.width, short = c.width + take, short + take
		end
	end
	local x = 4
	for i = #cols, 1, -1 do
		cols[i].right = x
		x = x + cols[i].width + COL_GAP
	end
	return cols, x
end

local function compactMoney(copper)
	if not copper or copper <= 0 then
		return ""
	end
	if copper >= 1000000 then
		copper = math.floor(copper / 10000) * 10000
	elseif copper >= 10000 then
		copper = math.floor(copper / 100) * 100
	end
	return L.FormatMoney(copper)
end

local function rollText(e)
	if not e.r then
		return nil
	end
	return e.r:sub(1, 1):upper() .. e.r:sub(2) .. (e.n and (" " .. e.n) or "")
end

-- the tooltip and shift-click live on the icon and the name only
local function makeDropRow()
	local row = CreateFrame("Frame", nil, tab.dropsChild)
	row:SetHeight(20)
	local hit = CreateFrame("Button", nil, row)
	hit:SetPoint("LEFT")
	hit:SetHeight(20)
	row.hit = hit
	row.icon = row:CreateTexture(nil, "ARTWORK")
	row.icon:SetSize(18, 18)
	row.icon:SetPoint("LEFT", 0, 0)
	row.name = UI.CreateLabel(row, "", "GameFontHighlight")
	row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
	row.name:SetJustifyH("LEFT")
	row.name:SetWordWrap(false)
	row.cells = {}
	for _, col in ipairs(DROP_COLUMNS) do
		if col.width then
			local cell = UI.CreateLabel(row, "", "GameFontHighlightSmall")
			cell:SetJustifyH(col.right and "RIGHT" or "LEFT")
			cell:SetWordWrap(false)
			if col.key ~= "who" then
				cell:SetTextColor(0.67, 0.67, 0.67)
			end
			row.cells[col.key] = cell
		end
	end
	-- the roll shows everyone's rolls on that drop
	local rollHit = CreateFrame("Frame", nil, row)
	rollHit:SetHeight(20)
	rollHit:SetScript("OnEnter", function(self)
		local e = self:GetParent().drop
		if not (e and view) then
			return
		end
		row.cells.roll:SetTextColor(1, 1, 1)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		rollsOn(e.id, e.t, view.rolls)(GameTooltip)
		GameTooltip:Show()
	end)
	rollHit:SetScript("OnLeave", function()
		row.cells.roll:SetTextColor(0.67, 0.67, 0.67)
		GameTooltip:Hide()
	end)
	row.rollHit = rollHit
	hit:SetScript("OnEnter", function(self)
		self = self:GetParent()
		if not self.itemID then
			return
		end
		GameTooltip:SetOwner(self.hit, "ANCHOR_RIGHT")
		GameTooltip:SetItemByID(self.itemID)
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine(self.whoText, 1, 1, 1)
		GameTooltip:Show()
	end)
	hit:SetScript("OnLeave", function() GameTooltip:Hide() end)
	hit:SetScript("OnClick", function(self)
		self = self:GetParent()
		if not self.itemID then
			return
		end
		local _, link = itemInfo(self.itemID)
		if link and IsModifiedClick() and HandleModifiedItemClick then
			HandleModifiedItemClick(link)
		end
	end)
	return row
end

-- place the cells for this layout; columns not in it hide
local function layoutRow(row, cols, itemRight)
	for _, cell in pairs(row.cells) do
		cell:Hide()
	end
	row.rollHit:Hide()
	for _, c in ipairs(cols) do
		local cell = row.cells[c.col.key]
		cell:ClearAllPoints()
		cell:SetPoint("RIGHT", row, "RIGHT", -c.right, 0)
		cell:SetWidth(c.width)
		cell:Show()
		if c.col.key == "roll" then
			row.rollHit:SetPoint("LEFT", row, "RIGHT", -c.right - c.width, 0)
			row.rollHit:SetWidth(c.width)
			row.rollHit:Show()
		end
	end
	row.name:SetPoint("RIGHT", row, "RIGHT", -itemRight, 0)
end

-- one drop's cells; the tooltip spells it out
local function setWho(row, e, boss)
	local roll = rollText(e)
	local when = e.t and L.FormatTime(e.t - view.startedAt)
	row.whoText = e.w and ("Looted by " .. nm(e.w) .. (roll and (", " .. roll) or "") .. (when and (" at " .. when) or ""))
		or "Nobody looted it"
	row.cells.who:SetText(e.w and nm(e.w) or "|cffaaaaaanot looted|r")
	row.cells.roll:SetText(roll or "")
	row.drop = e
	row.rollHit:EnableMouse(roll ~= nil)
	row.cells.value:SetText(compactMoney(L.Prices.Value(e.id)))
	row.cells.time:SetText(when or "")
	row.cells.boss:SetText(boss or "Other")
end

-- Loot stats above the drops: per player, then a few facts. Follows the rarity filter.
local PEOPLE_MAX = 5

local STAT_COLUMNS = {
	{ key = "name", text = "Player" },
	{ key = "drops", text = "Drops", width = 44 },
	{ key = "need", text = "Need", width = 40 },
	{ key = "greed", text = "Greed", width = 46 },
	{ key = "pass", text = "Pass", width = 38 },
}

-- an item's name as a link, so hovering just the name shows the item and shift-click links it
local function coloredName(id)
	local name, _, quality = itemInfo(id)
	local c = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
	local text = "|Hitem:" .. id .. "|h" .. (name or "an item") .. "|h"
	return (c and (c.hex .. text .. "|r") or text), quality or -1
end

-- the crits' hovers end on a line of flavor, picked by the roll so a run always shows the same one
local CRIT_SUCCESS = {
	"%s rolled a 100 for %s. Yoink.",
	"Natural 100. Somewhere, a DM is quietly rewriting the next encounter.",
	"Natural 100. %s catches %s midair without looking.",
	"%s rolled a 100 for %s. Not just winning: the most winning there is.",
}
local CRIT_FAILURE = {
	"%s rolled a 1 for %s. Oof.",
	"Natural 1. Somewhere, a DM is trying very hard not to laugh.",
	"Natural 1. %s reaches for %s and trips over the corpse.",
	"%s rolled a 1 for %s. Not just losing: the most losing there is.",
}

local function withQuip(tipFn, quips, who, id, t)
	return function(tip)
		tipFn(tip)
		local name, _, quality = itemInfo(id)
		local c = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
		local item = c and (c.hex .. (name or "it") .. "|cff999999") or (name or "it")
		local quip = quips[(id + math.floor(t or 0)) % #quips + 1]
		tip:AddLine(" ")
		tip:AddLine(string.format(quip, nm(who), item), 0.6, 0.6, 0.6, true)
	end
end

-- a frame whose text has item links: the link's tooltip on hover, the fact's own hover elsewhere
local function linkable(frame, factTip)
	if frame.SetHyperlinksEnabled then
		frame:SetHyperlinksEnabled(true)
	end
	local function showFact(self)
		if factTip and factTip(self) then
			return
		end
		GameTooltip:Hide()
	end
	-- our own links ("wpruns:<key>") show a list from frame.linkTips; item links show the item
	frame:SetScript("OnHyperlinkEnter", function(self, link)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		local key = tostring(link):match("^wpruns:(%w+)")
		local tip = key and self.linkTips and self.linkTips[tonumber(key) or key]
		if tip then
			tip(GameTooltip)
		elseif key then
			return
		else
			GameTooltip:SetHyperlink(link)
		end
		GameTooltip:Show()
	end)
	frame:SetScript("OnHyperlinkLeave", function(self)
		-- closing it takes the "currently equipped" comparison with it
		GameTooltip:Hide()
		if self:IsMouseOver() then
			showFact(self)
		else
			GameTooltip:Hide()
		end
	end)
	frame:SetScript("OnHyperlinkClick", function(_, link)
		local id = tonumber(tostring(link):match("item:(%d+)"))
		if not id then
			return
		end
		local _, full = itemInfo(id)
		if full and IsModifiedClick() and HandleModifiedItemClick then
			HandleModifiedItemClick(full)
		end
	end)
	if factTip then
		frame:SetScript("OnEnter", showFact)
		frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
	end
end

-- the other rolls on the same item drop: same item, within the roll window of when it was won
local function rivals(e, rolls)
	local out = {}
	for _, r in ipairs(rolls) do
		if r.id == e.id and r.who ~= e.w and r.n and math.abs((r.t or 0) - (e.t or 0)) <= 120 then
			out[#out + 1] = r
		end
	end
	return out
end

-- a fact, or { head, keep, tail }: keep (coins) never splits across lines, it moves down whole
local function setFact(line, f)
	if type(f) ~= "table" then
		line:SetText(f or "")
		return
	end
	line:SetText(f[1])
	local before = line:GetNumLines()
	line:SetText(f[1] .. " " .. f[2])
	if line:GetNumLines() > before then
		line:SetText(f[1] .. "\n" .. f[2] .. (f[3] or ""))
	else
		line:SetText(f[1] .. " " .. f[2] .. (f[3] or ""))
	end
end

-- a hover list of everyone's number for a fact, highest first (lowest with `low`)
local function ranked(title, map, show, me, low)
	return function(tip)
		tip:AddLine(title, 1, 1, 1)
		local names = {}
		for name in pairs(map) do
			names[#names + 1] = name
		end
		table.sort(names, function(a, b)
			if low then
				return map[a] < map[b]
			end
			return map[a] > map[b]
		end)
		for _, name in ipairs(names) do
			local hl = name == me
			tip:AddDoubleLine(nm(name) .. (hl and " (you)" or ""), show(map[name], name), 0.85, 0.85, 0.85, hl and 1 or 0.85, hl and 0.82 or 0.85, hl and 0 or 0.85)
		end
	end
end

-- rolls keep their choice in `kind`, won drops in `r`
local function rollWord(r)
	local kind = r.kind or r.r
	return kind and (kind:sub(1, 1):upper() .. kind:sub(2)) or ""
end

-- every roll on one drop of an item, winner first
function rollsOn(id, t, rolls)
	return function(tip)
		local list = {}
		for _, r in ipairs(rolls) do
			if r.id == id and r.n and math.abs((r.t or 0) - (t or 0)) <= 120 then
				list[#list + 1] = r
			end
		end
		table.sort(list, function(a, b)
			if (a.won or false) ~= (b.won or false) then
				return a.won or false
			end
			return a.n > b.n
		end)
		tip:AddLine("Every roll on " .. coloredName(id), 1, 1, 1)
		if #list == 0 then
			tip:AddLine("No rolls were heard for it.", 0.6, 0.6, 0.6)
		end
		for _, r in ipairs(list) do
			local g = r.won and 0.82 or 0.85
			local b = r.won and 0 or 0.85
			tip:AddDoubleLine(nm(r.who) .. (r.won and " (won)" or ""), rollWord(r) .. " " .. r.n, r.won and 1 or 0.85, g, b, r.won and 1 or 0.85, g, b)
		end
	end
end

-- facts, and for each one what its hover shows: an item's tooltip (`item`) or a list (`tip`)
local function lootFacts(won, rolls, me)
	local facts, tips = {}, {}
	-- best drop: rarest, then highest item level, then worth most at a vendor
	local best, bestKey
	for _, e in ipairs(won) do
		if e.w then
			local _, _, q, _, level, price = itemInfo(e.id)
			local key = { q or -1, level or 0, price or 0 }
			local better = not bestKey
			for i = 1, 3 do
				if bestKey and key[i] ~= bestKey[i] then
					better = key[i] > bestKey[i]
					break
				end
			end
			if better then
				best, bestKey = e, key
			end
		end
	end
	if best then
		facts[#facts + 1] = "Best drop: " .. coloredName(best.id) .. ", " .. nm(best.w)
		tips[#facts] = { tip = function(tip)
			local list = {}
			for _, e in ipairs(won) do
				if e.w then
					local _, _, q, _, level, price = itemInfo(e.id)
					list[#list + 1] = { e = e, q = q or -1, level = level or 0, price = price or 0 }
				end
			end
			table.sort(list, function(a, b)
				if a.q ~= b.q then
					return a.q > b.q
				elseif a.level ~= b.level then
					return a.level > b.level
				end
				return a.price > b.price
			end)
			tip:AddLine("Best drops", 1, 1, 1)
			for i = 1, math.min(5, #list) do
				tip:AddDoubleLine(coloredName(list[i].e.id), nm(list[i].e.w), 1, 1, 1, 0.85, 0.85, 0.85)
			end
		end }
	end
	-- closest call: the smallest gap between a winner and the next roll of the same kind
	local close, closeBy, gap
	for _, e in ipairs(won) do
		if e.w and e.n then
			for _, r in ipairs(rivals(e, rolls)) do
				if r.kind == e.r and r.n <= e.n and (not gap or e.n - r.n < gap) then
					close, closeBy, gap = e, r, e.n - r.n
				end
			end
		end
	end
	if close then
		facts[#facts + 1] = "Closest call: " .. coloredName(close.id) .. ", " .. nm(close.w) .. " " .. close.n
			.. " to " .. nm(closeBy.who) .. " " .. closeBy.n
		tips[#facts] = { tip = rollsOn(close.id, close.t, rolls) }
	end
	local high
	for _, r in ipairs(rolls) do
		if r.n and (not high or r.n > high.n) then
			high = r
		end
	end
	for _, e in ipairs(won) do
		if e.n and (not high or e.n > high.n) then
			high = { n = e.n, who = e.w }
		end
	end
	if high then
		facts[#facts + 1] = "Highest roll: " .. high.n .. ", " .. nm(high.who)
		tips[#facts] = { tip = function(tip)
			local top = {}
			for _, r in ipairs(rolls) do
				if r.n then
					top[#top + 1] = r
				end
			end
			table.sort(top, function(a, b) return a.n > b.n end)
			tip:AddLine("Top rolls", 1, 1, 1)
			for i = 1, math.min(5, #top) do
				local r = top[i]
				tip:AddDoubleLine(r.n .. "  " .. nm(r.who), coloredName(r.id), 0.85, 0.85, 0.85)
			end
		end }
	end
	local bottom
	for _, r in ipairs(rolls) do
		if r.n and (not bottom or r.n < bottom.n) then
			bottom = r
		end
	end
	if bottom then
		facts[#facts + 1] = "Lowest roll: " .. bottom.n .. ", " .. nm(bottom.who)
		tips[#facts] = { tip = function(tip)
			local list = {}
			for _, r in ipairs(rolls) do
				if r.n then
					list[#list + 1] = r
				end
			end
			table.sort(list, function(a, b) return a.n < b.n end)
			tip:AddLine("Lowest rolls", 1, 1, 1)
			for i = 1, math.min(5, #list) do
				local r = list[i]
				tip:AddDoubleLine(r.n .. "  " .. nm(r.who), coloredName(r.id), 0.85, 0.85, 0.85)
			end
		end }
	end
	local lostHigh
	for _, r in ipairs(rolls) do
		if r.n and not r.won and (not lostHigh or r.n > lostHigh.n) then
			lostHigh = r
		end
	end
	if lostHigh then
		facts[#facts + 1] = "Highest roll that lost: " .. lostHigh.n .. ", " .. nm(lostHigh.who)
		tips[#facts] = { tip = function(tip)
			local list = {}
			for _, r in ipairs(rolls) do
				if r.n and not r.won then
					list[#list + 1] = r
				end
			end
			table.sort(list, function(a, b) return a.n > b.n end)
			tip:AddLine("Highest rolls that lost", 1, 1, 1)
			for i = 1, math.min(5, #list) do
				local r = list[i]
				tip:AddDoubleLine(r.n .. "  " .. nm(r.who), coloredName(r.id), 0.85, 0.85, 0.85)
			end
		end }
	end
	local low
	for _, e in ipairs(won) do
		if e.n and e.w and (not low or e.n < low.n) then
			low = e
		end
	end
	if low then
		facts[#facts + 1] = "Lowest roll that won: " .. low.n .. ", " .. nm(low.w)
		tips[#facts] = { tip = function(tip)
			local list = {}
			for _, e in ipairs(won) do
				if e.n and e.w then
					list[#list + 1] = e
				end
			end
			table.sort(list, function(a, b) return a.n < b.n end)
			tip:AddLine("Lowest rolls that won", 1, 1, 1)
			for k = 1, math.min(5, #list) do
				local e = list[k]
				tip:AddDoubleLine(e.n .. "  " .. nm(e.w), coloredName(e.id), 0.85, 0.85, 0.85)
			end
		end }
	end
	for _, e in ipairs(won) do
		if e.n == 100 and e.w then
			facts[#facts + 1] = "Critical success: " .. nm(e.w) .. " rolled 100 for " .. coloredName(e.id)
			tips[#facts] = { tip = withQuip(rollsOn(e.id, e.t, rolls), CRIT_SUCCESS, e.w, e.id, e.t) }
			break
		end
	end
	for _, r in ipairs(rolls) do
		if r.n == 1 then
			facts[#facts + 1] = "Critical failure: " .. nm(r.who) .. " rolled a 1 on " .. coloredName(r.id)
			tips[#facts] = { tip = withQuip(rollsOn(r.id, r.t, rolls), CRIT_FAILURE, r.who, r.id, r.t) }
			break
		end
	end
	local needs, mostID = {}, nil
	for _, r in ipairs(rolls) do
		if r.kind == "need" then
			needs[r.id] = (needs[r.id] or 0) + 1
			if not mostID or needs[r.id] > needs[mostID] then
				mostID = r.id
			end
		end
	end
	if mostID and needs[mostID] >= 2 then
		facts[#facts + 1] = "Most wanted: " .. coloredName(mostID) .. ", " .. needs[mostID] .. " needs"
		tips[#facts] = { tip = function(tip)
			tip:AddLine("Who needed " .. coloredName(mostID), 1, 1, 1)
			for _, r in ipairs(rolls) do
				if r.id == mostID and r.kind == "need" then
					tip:AddDoubleLine(nm(r.who) .. (r.won and " (won)" or ""), r.n and tostring(r.n) or "", r.won and 1 or 0.85,
						r.won and 0.82 or 0.85, r.won and 0 or 0.85, 0.85, 0.85, 0.85)
				end
			end
		end }
	end
	-- biggest haul: the most value won (vendor or auction, per Options)
	local haul, rich = {}, nil
	for _, e in ipairs(won) do
		local price = L.Prices.Value(e.id)
		if e.w and price and price > 0 then
			haul[e.w] = (haul[e.w] or 0) + price
			if not rich or haul[e.w] > haul[rich] then
				rich = e.w
			end
		end
	end
	if rich then
		local phrase = L.Prices.Phrase()
		local money = L.FormatMoney(haul[rich])
		facts[#facts + 1] = phrase == "worth" and { "Biggest haul: " .. nm(rich) .. ",", "worth " .. money }
			or { "Biggest haul: " .. nm(rich) .. ",", money, " at a vendor" }
		tips[#facts] = { tip = ranked("Everyone's haul", haul, function(v) return L.FormatMoney(v) end, me) }
	end
	local passes, kind = {}, nil
	for _, r in ipairs(rolls) do
		if r.kind == "pass" then
			passes[r.who] = (passes[r.who] or 0) + 1
			if not kind or passes[r.who] > passes[kind] then
				kind = r.who
			end
		end
	end
	if kind and passes[kind] >= 2 then
		facts[#facts + 1] = "Most generous: " .. nm(kind) .. ", passed on " .. passes[kind]
		tips[#facts] = { tip = ranked("Passes", passes, tostring, me) }
	end
	-- neediest and greediest: the most of each choice
	for _, spec in ipairs({ { "need", "Neediest", "needed", "Needs" }, { "greed", "Greediest", "greeded", "Greeds" } }) do
		local counts, top = {}, nil
		for _, r in ipairs(rolls) do
			if r.kind == spec[1] then
				counts[r.who] = (counts[r.who] or 0) + 1
				if not top or counts[r.who] > counts[top] then
					top = r.who
				end
			end
		end
		if top and counts[top] >= 2 then
			facts[#facts + 1] = spec[2] .. ": " .. nm(top) .. ", " .. spec[3] .. " " .. counts[top]
			tips[#facts] = { tip = ranked(spec[4], counts, tostring, me) }
		end
	end
	-- luck is the dice: everyone's average roll, once they've rolled a few times
	local sum, count, avg = {}, {}, {}
	local mine, mineN, rest, restN = 0, 0, 0, 0
	for _, r in ipairs(rolls) do
		if r.n then
			sum[r.who] = (sum[r.who] or 0) + r.n
			count[r.who] = (count[r.who] or 0) + 1
			if r.who == me then
				mine, mineN = mine + r.n, mineN + 1
			else
				rest, restN = rest + r.n, restN + 1
			end
		end
	end
	local players, low, high = 0, nil, nil
	for name, total in pairs(sum) do
		if count[name] >= 3 then
			avg[name] = total / count[name]
			players = players + 1
			if not low or avg[name] < avg[low] then
				low = name
			end
			if not high or avg[name] > avg[high] then
				high = name
			end
		end
	end
	local function showAvg(v, name)
		return string.format("%d  |cffaaaaaa(%d rolls)|r", math.floor(v + 0.5), count[name])
	end
	if players >= 2 then
		facts[#facts + 1] = "Luckiest: " .. nm(high) .. ", averaged " .. math.floor(avg[high] + 0.5)
		tips[#facts] = { tip = ranked("Average roll", avg, showAvg, me) }
		facts[#facts + 1] = "Unluckiest: " .. nm(low) .. ", averaged " .. math.floor(avg[low] + 0.5)
		tips[#facts] = { tip = ranked("Average roll", avg, showAvg, me, true) }
	end
	if mineN >= 3 and restN > 0 then
		local a, b = mine / mineN, rest / restN
		local ra, rb = math.floor(a + 0.5), math.floor(b + 0.5)
		-- a tie after rounding hides who's ahead
		if ra == rb then
			ra, rb = string.format("%.1f", a), string.format("%.1f", b)
		end
		facts[#facts + 1] = "Your luck: you averaged " .. ra .. ", everyone else " .. rb
		tips[#facts] = { tip = ranked("Average roll", avg, showAvg, me) }
	end
	return facts, tips
end

-- What you starred in Worth Preparing: Loot, from the mark each drop got when it fell. Only with Loot installed.
local WANTED_MAX = 6

function fillWanted(won, me, rolls)
	local box = tab.wantBox
	releaseAll(tab.wantLines)
	releaseAll(tab.wantHeads)
	local on = L.LootAPI() ~= nil or (view and view.sample) or false
	box:SetShown(on)
	tab.wantRule:SetShown(on)
	if not on then
		box:SetHeight(1)
		return
	end
	local got, missed = {}, {}
	for _, e in ipairs(won) do
		if e.wanted then
			if e.w == me then
				got[#got + 1] = e
			else
				missed[#missed + 1] = e
			end
		end
	end
	local y = 0
	local function line(text, head)
		local pool, font = head and tab.wantHeads or tab.wantLines, head and "GameFontNormal" or "GameFontHighlight"
		local fs = pooled(pool, function() return UI.CreateLabel(box, "", font) end)
		fs:ClearAllPoints()
		fs:SetPoint("TOPLEFT", 0, -y)
		fs:SetPoint("RIGHT", box, "RIGHT")
		fs:SetJustifyH("LEFT")
		fs:SetWordWrap(false)
		fs:SetText(text)
		y = y + (head and 22 or 19)
	end
	local function itemLine(e, suffix)
		local _, _, _, icon = itemInfo(e.id)
		line("|T" .. (icon or 134400) .. ":16|t " .. coloredName(e.id) .. (suffix or ""))
	end
	local function group(title, list, suffix, none)
		line(title, true)
		if #list == 0 then
			line("|cffaaaaaa" .. none .. "|r")
		end
		for i, e in ipairs(list) do
			if i > WANTED_MAX then
				line("|cffaaaaaaand " .. (#list - WANTED_MAX) .. " more|r")
				break
			end
			itemLine(e, suffix and suffix(e))
		end
		y = y + 8
	end
	group("Wanted and got", got, nil, "Nothing you wanted this run.")
	-- the winner's name is a link too: every roll on that item
	box.linkTips = {}
	group("Wanted, someone else got", missed, function(e)
		local key = tostring(#box.linkTips + 1)
		box.linkTips[#box.linkTips + 1] = rollsOn(e.id, e.t, rolls)
		return "  |cffaaaaaa|Hwpruns:" .. key .. "|h" .. nm(e.w) .. "|h|r"
	end, "Nothing you wanted went to anyone else.")
	box:SetHeight(math.max(1, y))
end

-- the sidebar's full height, for scrolling: players, the facts, then the wanted lists
local function sizeSide()
	local h = tab.statPeople:GetHeight() + 6 + tab.rarityLine:GetStringHeight() + 17 + tab.factsHead:GetStringHeight()
	for i, line in ipairs(tab.statFacts) do
		h = h + (i == 1 and 6 or 8) + line:GetStringHeight()
	end
	if tab.wantBox:IsShown() then
		h = h + 21 + tab.wantBox:GetHeight()
	end
	tab.side:SetHeight(h + 8)
	local most = math.max(0, h + 8 - tab.sideScroll:GetHeight())
	if tab.sideScroll:GetVerticalScroll() > most then
		tab.sideScroll:SetVerticalScroll(most)
	end
end

function fillLootStats()
	releaseAll(tab.statRows)
	local won, rolls, people, order = {}, {}, {}, {}
	local function person(name)
		if not people[name] then
			people[name] = { name = name, drops = 0, need = 0, greed = 0, pass = 0 }
			order[#order + 1] = people[name]
		end
		return people[name]
	end
	for _, m in ipairs(view and view.marks or {}) do
		for _, e in ipairs(type(m.loot) == "table" and m.loot or {}) do
			if passes(e.id) then
				won[#won + 1] = e
			end
		end
	end
	for _, e in ipairs(view and view.drops or {}) do
		if passes(e.id) then
			won[#won + 1] = e
		end
	end
	for _, e in ipairs(won) do
		if e.w then
			local p = person(e.w)
			p.drops = p.drops + 1
		end
	end
	for _, r in ipairs(view and view.rolls or {}) do
		if r.who and passes(r.id) then
			rolls[#rolls + 1] = r
			local p = person(r.who)
			if p[r.kind] then
				p[r.kind] = p[r.kind] + 1
			end
		end
	end
	table.sort(order, function(a, b)
		if a.drops ~= b.drops then
			return a.drops > b.drops
		end
		return a.name < b.name
	end)
	local me = view and view.me or UnitName("player")
	-- the top five, always with you in it; the rest behind "and N more"
	local shown, rest = {}, {}
	for i, p in ipairs(order) do
		if i <= PEOPLE_MAX then
			shown[#shown + 1] = p
		else
			rest[#rest + 1] = p
		end
	end
	if #rest > 0 then
		for i, p in ipairs(rest) do
			if p.name == me then
				table.insert(rest, 1, table.remove(shown))
				table.remove(rest, i + 1)
				shown[#shown + 1] = p
				break
			end
		end
	end
	local y = 18
	for i, p in ipairs(shown) do
		local row = pooled(tab.statRows, function()
			local r = CreateFrame("Frame", nil, tab.statPeople)
			r:SetHeight(16)
			r.cells = {}
			local right = r
			for c = #STAT_COLUMNS, 2, -1 do
				local cell = UI.CreateLabel(r, "", "GameFontHighlight")
				cell:SetWidth(STAT_COLUMNS[c].width)
				cell:SetJustifyH("RIGHT")
				cell:SetPoint("RIGHT", right, right == r and "RIGHT" or "LEFT", 0, 0)
				r.cells[c] = cell
				right = cell
			end
			local name = UI.CreateLabel(r, "", "GameFontHighlight")
			name:SetPoint("LEFT")
			name:SetPoint("RIGHT", right, "LEFT", -4, 0)
			name:SetJustifyH("LEFT")
			name:SetWordWrap(false)
			r.cells[1] = name
			return r
		end)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", 0, -y)
		row:SetPoint("RIGHT", tab.statPeople, "RIGHT")
		row.cells[1]:SetText(nm(p.name) .. (p.name == me and " |cffaaaaaa(you)|r" or ""))
		stripe(row, i % 2 == 0)
		for c = 2, #STAT_COLUMNS do
			local v = p[STAT_COLUMNS[c].key]
			row.cells[c]:SetText(v > 0 and tostring(v) or "|cff666666-|r")
		end
		y = y + 16
	end
	-- every drop by rarity, rarest first, whatever the filter shows (uncommon and better: nothing lower is recorded)
	local byQ = {}
	local function countQ(e)
		local _, _, q = itemInfo(e.id)
		if q then
			byQ[q] = (byQ[q] or 0) + 1
		end
	end
	for _, m in ipairs(view and view.marks or {}) do
		for _, e in ipairs(type(m.loot) == "table" and m.loot or {}) do
			countQ(e)
		end
	end
	for _, e in ipairs(view and view.drops or {}) do
		countQ(e)
	end
	local parts = {}
	for q = 7, 2, -1 do
		if byQ[q] then
			local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
			local word = _G["ITEM_QUALITY" .. q .. "_DESC"] or ("Quality " .. q)
			parts[#parts + 1] = (c and (c.hex .. word .. "|r") or word) .. " " .. byQ[q]
		end
	end
	tab.rarityLine:SetText(#parts > 0 and table.concat(parts, "   ") or "")

	local facts, tips = lootFacts(won, rolls, me)
	tab.statPeopleEmpty:SetShown(#order == 0)
	local more = tab.statMore
	more.rest = rest
	more:SetShown(#rest > 0)
	if #rest > 0 then
		more:ClearAllPoints()
		more:SetPoint("TOPLEFT", 0, -y)
		more:SetPoint("RIGHT", tab.statPeople, "RIGHT")
		more.text:SetText("|cffaaaaaaand " .. #rest .. " more|r")
		y = y + 16
	end
	tab.statPeople:SetHeight(math.max(18 + 16, y))
	if #facts == 0 then
		facts[1] = "|cffaaaaaaNothing to tell yet.|r"
	end
	for i, line in ipairs(tab.statFacts) do
		setFact(line, facts[i])
		line.hit.fact = tips[i]
	end
	fillWanted(won, me, rolls)
	sizeSide()
end

-- sorted by the clicked column, ties in the order they fell; looted-by-nobody and unknowns go last
local function dropSorter(source)
	local key, desc = L.db.dropSort, L.db.dropSortDesc
	local q, val = {}, {}
	return function(a, b)
		local x, y
		if key == "item" then
			q[a] = q[a] or select(3, itemInfo(a.id)) or -1
			q[b] = q[b] or select(3, itemInfo(b.id)) or -1
			x, y = q[a], q[b]
			if x == y then
				x, y = itemInfo(a.id) or "", itemInfo(b.id) or ""
				if x ~= y then
					return x < y
				end
			end
		elseif key == "who" then
			x, y = a.w and nm(a.w) or nil, b.w and nm(b.w) or nil
		elseif key == "roll" then
			x, y = a.n, b.n
		elseif key == "value" then
			val[a] = val[a] or L.Prices.Value(a.id) or 0
			val[b] = val[b] or L.Prices.Value(b.id) or 0
			x, y = val[a], val[b]
		elseif key == "boss" then
			x, y = source[a], source[b]
		end
		if x ~= y then
			if x == nil or y == nil then
				return y == nil
			end
			if desc then
				return x > y
			end
			return x < y
		end
		local ta, tb = a.t or 0, b.t or 0
		if key == "time" and desc then
			return ta > tb
		end
		return ta < tb
	end
end

local function paintHeader(cols, itemRight)
	local head = tab.dropHead
	for _, col in ipairs(DROP_COLUMNS) do
		local b = head.cells[col.key]
		b:Hide()
	end
	local item = head.cells.item
	item:ClearAllPoints()
	item:SetPoint("TOPLEFT")
	item:SetPoint("BOTTOMRIGHT", head, "BOTTOMRIGHT", -itemRight + COL_GAP, 0)
	item:Show()
	for _, c in ipairs(cols) do
		local b = head.cells[c.col.key]
		b:ClearAllPoints()
		b:SetPoint("TOPRIGHT", head, "TOPRIGHT", -c.right, 0)
		b:SetSize(c.width, 18)
		b:Show()
	end
	for _, col in ipairs(DROP_COLUMNS) do
		local b = head.cells[col.key]
		local on = L.db.dropSort == col.key
		b.arrow:SetShown(on)
		if on then
			if not (Skin.SortArrow and Skin.SortArrow(b.arrow, L.db.dropSortDesc)) then
				b.arrow:SetTexture(L.db.dropSortDesc and "Interface/Buttons/Arrow-Down-Up" or "Interface/Buttons/Arrow-Up-Up")
			end
			b.arrow:ClearAllPoints()
			local w = math.min(b.label:GetStringWidth(), b:GetWidth())
			if col.right then
				b.arrow:SetPoint("RIGHT", b, "RIGHT", -w - 2, -1)
			else
				b.arrow:SetPoint("LEFT", b, "LEFT", w + 2, -1)
			end
		end
	end
end

function fillDrops()
	releaseAll(tab.dropHeads)
	releaseAll(tab.dropRows)
	local child, y, any = tab.dropsChild, 4, false
	local n = 0
	local width = child:GetWidth() - 12
	local cols, itemRight = columnLayout(width)
	paintHeader(cols, itemRight)
	local function band(row)
		n = n + 1
		stripe(row, n % 2 == 0)
	end
	local function addRow(e, indent, boss)
		any = true
		local row = pooled(tab.dropRows, makeDropRow)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", indent, -y)
		row:SetPoint("RIGHT", child, "RIGHT", -6, 0)
		row.itemID = e.id
		row.icon:Show()
		layoutRow(row, cols, itemRight)
		setWho(row, e, boss)
		paintDrop(row)
		band(row)
		y = y + 22
	end
	local function heading(text)
		any = true
		local head = pooled(tab.dropHeads, function() return UI.CreateLabel(child, "", "GameFontNormal") end)
		head:ClearAllPoints()
		head:SetPoint("TOPLEFT", 6, -y)
		head:SetText(text)
		y = y + 22
		n = 0
	end
	local bosses, source, bossName = {}, {}, {}
	for _, m in ipairs(view and view.marks or {}) do
		if m.kind == "boss" or m.kind == "rare" then
			bosses[#bosses + 1] = m
			for _, e in ipairs(type(m.loot) == "table" and m.loot or {}) do
				source[e], bossName[e] = #bosses, m.label
			end
		end
	end
	local others = {}
	for _, e in ipairs(view and view.drops or {}) do
		if passes(e.id) then
			others[#others + 1] = e
		end
	end
	local sorter = dropSorter(source)

	if not L.db.dropGroup then
		local all = {}
		for _, m in ipairs(bosses) do
			for _, e in ipairs(type(m.loot) == "table" and m.loot or {}) do
				if passes(e.id) then
					all[#all + 1] = e
				end
			end
		end
		for _, e in ipairs(others) do
			all[#all + 1] = e
		end
		table.sort(all, sorter)
		for _, e in ipairs(all) do
			addRow(e, 6, bossName[e])
		end
	else
		for _, m in ipairs(bosses) do
			heading("|T" .. MARKS[m.kind].icon .. ":14|t " .. m.label .. "   |cffaaaaaa" .. L.FormatTime(m.t)
				.. (m.kind == "rare" and "   rare" or "") .. "|r")
			local loot, list = type(m.loot) == "table" and m.loot or {}, {}
			for _, e in ipairs(loot) do
				if passes(e.id) then
					list[#list + 1] = e
				end
			end
			table.sort(list, sorter)
			for _, e in ipairs(list) do
				addRow(e, 22, m.label)
			end
			if #list == 0 then
				local row = pooled(tab.dropRows, makeDropRow)
				row:ClearAllPoints()
				row:SetPoint("TOPLEFT", 22, -y)
				row:SetPoint("RIGHT", child, "RIGHT", -6, 0)
				row.itemID = nil
				row.drop = nil
				row.icon:Hide()
				layoutRow(row, {}, 4)
				row.name:SetText(#loot == 0 and "|cffaaaaaaNo drops recorded|r" or "|cffaaaaaaNothing at this rarity|r")
				stripe(row, false)
				y = y + 22
			end
			y = y + 8
		end
		if #others > 0 then
			heading("Other drops")
			table.sort(others, sorter)
			for _, e in ipairs(others) do
				addRow(e, 22)
			end
		end
	end
	child:SetHeight(math.max(1, y))
	tab.dropsEmpty:SetShown(not any)
	fillLootStats()
end

local refreshList, setArt, fitWho

local function setMode(mode)
	L.db.view = mode
	local drops = mode == "drops"
	for _, f in ipairs(tab.timelineParts) do
		f:SetShown(not drops)
	end
	for _, f in ipairs(tab.dropsParts) do
		f:SetShown(drops)
	end
	tab.timelineButton:SetEnabled(drops)
	tab.dropsButton:SetEnabled(not drops)
	fitWho()
	if not drops then
		drawGraph()
	end
end

-- Run list

StaticPopupDialogs.WPRUNS_DELETE = {
	text = "Delete this run of %s? This can't be undone.",
	button1 = DELETE or "Delete",
	button2 = CANCEL or "Cancel",
	OnAccept = function(_, run)
		L.DeleteRun(run)
		refreshList()
	end,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
	preferredIndex = 3,
}

local function runMenu(row)
	local run = row.run
	if not run or run.sample or not (MenuUtil and MenuUtil.CreateContextMenu) then
		return
	end
	MenuUtil.CreateContextMenu(row, function(_, root)
		root:CreateTitle(row.name:GetText())
		root:CreateButton("Delete this run", function()
			StaticPopup_Show("WPRUNS_DELETE", row.name:GetText(), nil, run)
		end)
	end)
end

-- the dungeon's art behind the header, cropped to fill it (WP's "show art" setting decides)
local function fitArt(tex, crop, aspect, w, h)
	local l, r, t, b = crop[1] or 0, crop[2] or 1, crop[3] or 0, crop[4] or 1
	if not (w and h and w > 0 and h > 0 and aspect) then
		tex:SetTexCoord(l, r, t, b)
		return
	end
	local regionAspect = ((r - l) * aspect) / (b - t)
	local target = w / h
	if regionAspect > target then
		local across = (b - t) * target / aspect
		l = l + ((r - l) - across) / 2
		r = l + across
	else
		local down = (r - l) * aspect / target
		t = t + ((b - t) - down) * 0.4
		b = t + down
	end
	tex:SetTexCoord(l, r, t, b)
end

function setArt(dungeon)
	local header = tab.header
	local art, crop, aspect
	if dungeon and API.DungeonArt then
		art, crop, aspect = API.DungeonArt(dungeon)
	end
	header.artInfo = art and { crop or {}, aspect } or nil
	if art then
		header.art:SetTexture(art)
		fitArt(header.art, crop or {}, aspect, header:GetWidth(), header:GetHeight())
	end
	header.art:SetShown(art ~= nil)
	header.shade:SetShown(art ~= nil)
end

-- the "on Kerulia at level 25" line gets what's left between the dungeon name and the controls on the right
function fitWho()
	local controls = L.db.view == "drops" and 434 or 330
	local room = tab.header:GetWidth() - controls - tab.title:GetStringWidth() - 20
	tab.titleWho:SetWidth(math.max(1, room))
end

local function selectRun(run)
	selected = run
	view = run and L.ViewFor(run) or nil
	local names = {}
	if view then
		names[#names + 1] = view.me
		for _, m in ipairs(view.marks) do
			for _, e in ipairs(type(m.loot) == "table" and m.loot or {}) do
				names[#names + 1] = e.w
			end
		end
		for _, e in ipairs(view.drops) do
			names[#names + 1] = e.w
		end
		for _, r in ipairs(view.rolls) do
			names[#names + 1] = r.who
		end
		for _, rows in pairs(view.meter) do
			for _, row in ipairs(rows) do
				names[#names + 1] = row.name
			end
		end
	end
	tab.clash = L.NameClashes(names)
	if view then
		local when = date("%b %d, %H:%M", view.startedAt)
		local state = view.live and "In progress" or view.done and "Completed" or "Not finished"
		tab.title:SetText(view.dungeon)
		tab.titleWho:SetText(whoLine(selected, view))
		fitWho()
		tab.sub:SetText(when .. "   " .. L.FormatTime(view.duration) .. "   " .. state)
	else
		tab.title:SetText("No runs yet")
		tab.titleWho:SetText("")
		tab.sub:SetText("Runs show up here after your first kill in a dungeon.")
	end
	setArt(view and view.dungeon:gsub(" %(sample%)$", ""))
	for _, row in ipairs(tab.rows) do
		row.sel:SetShown(row.run ~= nil and row.run == selected)
	end
	if L.db.view ~= "drops" then
		drawGraph()
	end
	fillStats()
	fillDrops()
end

local function filtersOn()
	return (tab.query or "") ~= "" or L.db.charFilter ~= "me" or L.db.dungeonFilter ~= "all"
end

function refreshList()
	local all = L.RunList(L.db.charFilter, L.db.dungeonFilter)
	local runs = all
	local words, aliases = L.ParseQuery(tab.query)
	if #words > 0 then
		runs = {}
		for _, run in ipairs(all) do
			if L.RunMatches(run, words, aliases) then
				runs[#runs + 1] = run
			end
		end
	end
	local total = #L.RunList("all", "all")
	tab.count:SetText(string.format("%d of %d %s", #runs, total, total == 1 and "run" or "runs"))
	tab.clear:SetShown(filtersOn())
	tab.listEmpty:SetShown(#runs == 0)
	for _, drop in ipairs({ tab.charDrop, tab.dungeonDrop }) do
		if drop.Refresh then
			drop:Refresh()
		end
	end
	for i, run in ipairs(runs) do
		local row = tab.rows[i]
		if not row then
			row = CreateFrame("Button", nil, tab.listChild)
			row:SetHeight(ROW_H)
			row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
			row:SetPoint("RIGHT", tab.listChild, "RIGHT")
			row.sel = row:CreateTexture(nil, "BACKGROUND")
			row.sel:SetAllPoints()
			row.sel:SetColorTexture(1, 1, 1, 0.1)
			row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
			row.name = UI.CreateLabel(row, "", "GameFontNormal")
			row.name:SetPoint("TOPLEFT", 6, -4)
			row.name:SetPoint("RIGHT", -4, 0)
			row.name:SetJustifyH("LEFT")
			row.info = UI.CreateLabel(row, "", "GameFontDisableSmall")
			row.info:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -2)
			row.who = UI.CreateLabel(row, "", "GameFontDisableSmall")
			row.who:SetPoint("TOPLEFT", row.info, "BOTTOMLEFT", 0, -2)
			row.who:SetPoint("RIGHT", -4, 0)
			row.who:SetJustifyH("LEFT")
			row.who:SetWordWrap(false)
			row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
			row:SetScript("OnClick", function(self, button)
				if button == "RightButton" then
					runMenu(self)
				else
					tab.touring = nil
					selectRun(self.run)
				end
			end)
			row:SetScript("OnEnter", function(self)
				if self.run and not self.run.sample then
					GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
					GameTooltip:AddLine(self.name:GetText(), 1, 1, 1)
					GameTooltip:AddLine("Right-click to delete it.", 0.8, 0.8, 0.8)
					GameTooltip:Show()
				end
			end)
			row:SetScript("OnLeave", function() GameTooltip:Hide() end)
			tab.rows[i] = row
		end
		local v = L.ViewFor(run)
		row.run = run
		row.name:SetText(v.dungeon)
		row.info:SetText(date("%b %d", v.startedAt) .. "   " .. L.FormatTime(v.duration) .. (v.live and "   now" or ""))
		row.who:SetText(whoLine(run, v))
		stripe(row, i % 2 == 0)
		row:Show()
	end
	for i = #runs + 1, #tab.rows do
		tab.rows[i]:Hide()
		tab.rows[i].run = nil
	end
	tab.listChild:SetHeight(math.max(1, #runs * ROW_H))
	-- a tour keeps showing the sample even where the filters would hide it
	local keep = tab.touring and selected and selected.sample and selected or nil
	for _, run in ipairs(runs) do
		if run == selected then
			keep = run
		end
	end
	selectRun(keep or runs[1])
end

-- Drops' View menu: group by boss, and which columns show. Always reads "View".
local function viewMenu(parent)
	local ok, menu = pcall(CreateFrame, "DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
	local function label()
		menu:SetText("View")
		if menu.SetDefaultText then
			menu:SetDefaultText("View")
		end
	end
	local function changed()
		fillDrops()
		label()
		C_Timer.After(0, label)
	end
	if ok and menu and menu.SetupMenu then
		if menu.SetSelectionText then
			menu:SetSelectionText(function() return "View" end)
		end
		menu:SetupMenu(function(_, root)
			root:CreateCheckbox("Group by boss", function() return L.db.dropGroup end, function()
				L.db.dropGroup = not L.db.dropGroup
				changed()
			end)
			root:CreateDivider()
			root:CreateTitle("Columns")
			for _, col in ipairs(DROP_COLUMNS) do
				if col.opt then
					local box = root:CreateCheckbox(col.text, function() return L.db[col.opt] ~= false end, function()
						L.db[col.opt] = L.db[col.opt] == false
						changed()
					end)
					if col.key == "boss" and L.db.dropGroup and box.SetEnabled then
						box:SetEnabled(false)
					end
				end
			end
		end)
		menu:HookScript("OnShow", function() C_Timer.After(0, label) end)
	else
		menu = UI.CreateButton(parent, "View", 90, 22, function()
			L.db.dropGroup = not L.db.dropGroup
			changed()
		end)
	end
	menu:SetSize(90, 22)
	label()
	if Skin.Dropdown and menu.SetupMenu then
		Skin.Dropdown(menu)
	end
	return menu
end

local function scrollBox(parent)
	local scroll = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 4, -4)
	scroll:SetPoint("BOTTOMRIGHT", -24, 4)
	UI.SetGentleScroll(scroll)
	local child = CreateFrame("Frame", nil, scroll)
	child:SetSize(1, 1)
	scroll:SetScrollChild(child)
	scroll:SetScript("OnSizeChanged", function(self, w) child:SetWidth(w) end)
	return scroll, child
end

local function section(parent, title)
	local box = CreateFrame("Frame", nil, parent, "BackdropTemplate")
	UI.ApplyPanelBackdrop(box, 0.4)
	local head = UI.CreateLabel(box, title, "GameFontNormal")
	head:SetPoint("TOPLEFT", 8, -6)
	box.head = head
	return box
end

local function build(outer)
	local content = CreateFrame("Frame", nil, outer)
	content:SetPoint("TOPLEFT", 12, -4)
	content:SetPoint("BOTTOMRIGHT", -12, 0)
	tab.lines, tab.grid, tab.labels, tab.markers, tab.rows = {}, {}, {}, {}, {}
	if Skin.OnChanged then
		Skin.OnChanged(function()
			local r, g, b = Skin.AccentColor()
			for _, line in ipairs(tab.lines) do
				line:SetColorTexture(r, g, b, 1)
			end
		end)
	end

	local list = CreateFrame("Frame", nil, content, "BackdropTemplate")
	UI.ApplyPanelBackdrop(list, 0.4)
	list:SetPoint("TOPLEFT", 0, 0)
	list:SetPoint("BOTTOMLEFT", 0, 0)
	list:SetWidth(LIST_W)
	tab.list, tab.listChild = scrollBox(list)
	tab.list:SetPoint("TOPLEFT", 4, -106)

	local search = UI.CreateSearchBox(list, "Search runs, bosses, items, players", function(text)
		tab.query = text
		if tab.charDrop then
			refreshList()
		end
	end)
	search:SetPoint("TOPLEFT", 6, -6)
	search:SetPoint("RIGHT", list, "RIGHT", -6, 0)
	tab.search = search
	tab.count = UI.CreateLabel(list, "", "GameFontDisableSmall")
	tab.count:SetPoint("TOPLEFT", 8, -88)
	local function clearAll()
		tab.query = ""
		search:SetText("")
		L.db.charFilter, L.db.dungeonFilter = "me", "all"
		refreshList()
	end
	tab.clear = UI.CreateButton(list, "Clear", 50, 18, clearAll, "Clear the search and show all of this character's runs.")
	tab.clear:SetPoint("TOPRIGHT", -6, -84)
	tab.listEmpty = UI.CreateLabel(list, "No runs match. Clear the search or filters to see them all.", "GameFontDisableSmall")
	tab.listEmpty:SetPoint("TOPLEFT", tab.list, "TOPLEFT", 6, -8)
	tab.listEmpty:SetPoint("RIGHT", list, "RIGHT", -10, 0)
	tab.listEmpty:SetJustifyH("LEFT")

	local function charOptions()
		local out = { { value = "me", text = "This character" } }
		for _, c in ipairs(L.Characters()) do
			if not c.me then
				local name = charName(c.guid)
				out[#out + 1] = { value = c.guid, text = classColored(name, c.class) }
			end
		end
		out[#out + 1] = { value = "all", text = "All characters" }
		return out
	end
	local function dungeonOptions()
		local out = { { value = "all", text = "All dungeons" } }
		for _, d in ipairs(L.RunDungeons(L.db.charFilter)) do
			out[#out + 1] = { value = d, text = d }
		end
		return out
	end
	local charDrop = UI.CreateDropdown(list, charOptions, function(v) return L.db.charFilter == v end, function(v)
		L.db.charFilter = v
		local still = false
		for _, d in ipairs(L.RunDungeons(v)) do
			still = still or d == L.db.dungeonFilter
		end
		if not still then
			L.db.dungeonFilter = "all"
		end
		refreshList()
	end, LIST_W - 12, 22)
	charDrop:SetPoint("TOPLEFT", 6, -32)
	tab.charDrop = charDrop
	local dungeonDrop = UI.CreateDropdown(list, dungeonOptions, function(v) return L.db.dungeonFilter == v end, function(v)
		L.db.dungeonFilter = v
		refreshList()
	end, LIST_W - 12, 22)
	dungeonDrop:SetPoint("TOPLEFT", 6, -58)
	tab.dungeonDrop = dungeonDrop

	local right = CreateFrame("Frame", nil, content)
	right:SetPoint("TOPLEFT", list, "TOPRIGHT", 8, 0)
	right:SetPoint("BOTTOMRIGHT")

	local header = CreateFrame("Frame", nil, right)
	header:SetPoint("TOPLEFT")
	header:SetPoint("TOPRIGHT")
	header:SetHeight(HEADER_H)
	header:SetFrameLevel(right:GetFrameLevel())
	header.art = header:CreateTexture(nil, "BACKGROUND")
	header.art:SetAllPoints()
	header.shade = header:CreateTexture(nil, "BORDER")
	header.shade:SetAllPoints()
	header.shade:SetColorTexture(1, 1, 1, 1)
	header.shade:SetGradient("HORIZONTAL", CreateColor(0, 0, 0, 0.85), CreateColor(0, 0, 0, 0.35))
	header:SetScript("OnSizeChanged", function(self, w, h)
		if tab.titleWho then
			fitWho()
		end
		if self.artInfo then
			fitArt(self.art, self.artInfo[1], self.artInfo[2], w, h)
		end
	end)
	tab.header = header
	tab.title = UI.CreateLabel(header, "", "GameFontNormalLarge")
	tab.title:SetPoint("TOPLEFT", 10, -10)
	-- who ran it, quieter than the dungeon; cut short before the controls on the right
	tab.titleWho = UI.CreateLabel(header, "", "GameFontHighlight")
	tab.titleWho:SetPoint("BOTTOMLEFT", tab.title, "BOTTOMRIGHT", 10, 1)
	tab.titleWho:SetJustifyH("LEFT")
	tab.titleWho:SetWordWrap(false)
	tab.titleWho:SetTextColor(0.63, 0.63, 0.63)
	tab.sub = UI.CreateLabel(header, "", "GameFontHighlightSmall")
	tab.sub:SetPoint("TOPLEFT", tab.title, "BOTTOMLEFT", 0, -4)

	local yDrop = UI.CreateDropdown(right, Y_AXES, function(v) return L.db.yAxis == v end, function(v)
		L.db.yAxis = v
		drawGraph()
	end, 130, 22)
	yDrop:SetPoint("TOPRIGHT", -152, -2)

	local graphBox = CreateFrame("Frame", nil, right, "BackdropTemplate")
	UI.ApplyPanelBackdrop(graphBox, 0.4)
	graphBox:SetPoint("TOPLEFT", 0, -TOP)
	graphBox:SetPoint("RIGHT")
	tab.graphBox = graphBox

	local plot = CreateFrame("Frame", nil, graphBox)
	plot:SetPoint("TOPLEFT", PAD_L, -PAD_T)
	plot:SetPoint("BOTTOMRIGHT", -PAD_R, PAD_B + 16)
	plot:SetScript("OnSizeChanged", drawGraph)
	local since = 0
	plot:SetScript("OnUpdate", function(_, dt)
		since = since + dt
		if since > 0.03 then
			since = 0
			updateCrosshair()
		end
	end)
	tab.plot = plot
	tab.cross = plot:CreateTexture(nil, "OVERLAY")
	tab.cross:SetWidth(1)
	tab.cross:SetColorTexture(1, 1, 1, 0.35)
	tab.dot = plot:CreateTexture(nil, "OVERLAY", nil, 2)
	tab.dot:SetSize(7, 7)
	tab.dot:SetTexture("Interface\\COMMON\\Indicator-Yellow")
	tab.empty = UI.CreateLabel(plot, "Pick a run on the left.", "GameFontDisable")
	tab.empty:SetPoint("CENTER")

	local legendX = PAD_L
	for _, kind in ipairs(MARK_ORDER) do
		local icon = graphBox:CreateTexture(nil, "ARTWORK")
		icon:SetSize(12, 12)
		icon:SetTexture(MARKS[kind].icon)
		icon:SetPoint("BOTTOMLEFT", legendX, 5)
		local word = UI.CreateLabel(graphBox, MARKS[kind].word, "GameFontDisableSmall")
		word:SetPoint("LEFT", icon, "RIGHT", 3, 0)
		legendX = legendX + 18 + word:GetStringWidth() + 14
	end

	local stats = CreateFrame("Frame", nil, right)
	stats:SetPoint("TOPLEFT", graphBox, "BOTTOMLEFT", 0, -8)
	stats:SetPoint("BOTTOMRIGHT")
	right:SetScript("OnSizeChanged", function(_, _, h)
		graphBox:SetHeight(math.max(160, (h - TOP) * 0.55))
	end)
	graphBox:SetHeight(220)

	local summary = section(stats, "Summary")
	summary:SetPoint("TOPLEFT")
	summary:SetPoint("BOTTOMLEFT")
	tab.summaryRows = {}
	for i, text in ipairs(SUMMARY_ROWS) do
		local key = UI.CreateLabel(summary, "|cffaaaaaa" .. text .. "|r", "GameFontHighlightSmall")
		key:SetPoint("TOPLEFT", summary.head, "BOTTOMLEFT", 0, -6 - (i - 1) * 17)
		local value = UI.CreateLabel(summary, "", "GameFontHighlightSmall")
		value:SetPoint("LEFT", key, "LEFT", 76, 0)
		value:SetPoint("RIGHT", summary, "RIGHT", -6, 0)
		value:SetJustifyH("LEFT")
		value:SetWordWrap(false)
		tab.summaryRows[i] = value
	end

	local mobs = section(stats, "Bosses")
	local bossScroll, bossChild = scrollBox(mobs)
	bossScroll:SetPoint("TOPLEFT", 4, -42)
	tab.bossChild, tab.bossRows = bossChild, {}
	tab.bossEmpty = UI.CreateLabel(mobs, "No bosses or rares killed in this run.", "GameFontDisableSmall")
	tab.bossEmpty:SetPoint("TOPLEFT", 12, -46)
	local prevHead
	for i = #BOSS_COLUMNS, 1, -1 do
		local col = BOSS_COLUMNS[i]
		local h = UI.CreateLabel(mobs, col.text, "GameFontNormalSmall")
		h:SetHeight(16)
		if prevHead then
			h:SetPoint("TOPRIGHT", prevHead, "TOPLEFT", -4, 0)
		else
			h:SetPoint("TOPRIGHT", mobs, "TOPRIGHT", -26, -24)
		end
		if col.width then
			h:SetWidth(col.width)
			h:SetJustifyH("RIGHT")
		else
			h:SetPoint("TOPLEFT", mobs, "TOPLEFT", 8, -24)
			h:SetJustifyH("LEFT")
		end
		prevHead = h
	end

	local party = section(stats, "Group")
	party:SetPoint("TOPRIGHT")
	party:SetPoint("BOTTOMRIGHT")
	local meterOptions = {}
	for _, mt in ipairs(L.METER_TYPES) do
		meterOptions[#meterOptions + 1] = { value = mt.key, text = METER_LABELS[mt.key] }
	end
	local meterDrop = UI.CreateDropdown(party, meterOptions, function(v) return meterKey == v end, function(v)
		meterKey = v
		fillStats()
	end, 120, 20)
	meterDrop:SetPoint("TOPRIGHT", -6, -4)
	tab.party = UI.CreateLabel(party, "", "GameFontHighlightSmall")
	tab.party:SetPoint("TOPLEFT", party.head, "BOTTOMLEFT", 0, -10)
	tab.party:SetPoint("RIGHT", -8, 0)
	tab.party:SetJustifyH("LEFT")
	tab.party:SetSpacing(3)

	stats:SetScript("OnSizeChanged", function(_, w)
		local col = (w - 16) / 3
		summary:SetWidth(col)
		mobs:ClearAllPoints()
		mobs:SetPoint("TOPLEFT", summary, "TOPRIGHT", 8, 0)
		mobs:SetPoint("BOTTOMLEFT", summary, "BOTTOMRIGHT", 8, 0)
		mobs:SetWidth(col)
		party:SetWidth(col)
	end)

	local dropsBox = CreateFrame("Frame", nil, right, "BackdropTemplate")
	UI.ApplyPanelBackdrop(dropsBox, 0.4)
	dropsBox:SetPoint("TOPLEFT", 0, -TOP)
	dropsBox:SetPoint("BOTTOMRIGHT")
	tab.dropsBox = dropsBox
	tab.dropHeads, tab.dropRows = {}, {}
	-- the drops on the left, a sidebar of players and facts on the right
	local lootStats = CreateFrame("Frame", nil, dropsBox)
	lootStats:SetPoint("TOPRIGHT", -10, -8)
	lootStats:SetPoint("BOTTOMRIGHT", -10, 8)
	lootStats:SetWidth(SIDE_W)
	local split = dropsBox:CreateTexture(nil, "ARTWORK")
	split:SetWidth(1)
	split:SetColorTexture(1, 1, 1, 0.12)
	split:SetPoint("TOPRIGHT", lootStats, "TOPLEFT", -10, 0)
	split:SetPoint("BOTTOMRIGHT", lootStats, "BOTTOMLEFT", -10, 0)
	local dropsScroll, dropsChild = scrollBox(dropsBox)
	dropsScroll:ClearAllPoints()
	dropsScroll:SetPoint("TOPLEFT", 4, -26)
	dropsScroll:SetPoint("BOTTOMRIGHT", lootStats, "BOTTOMLEFT", -36, -4)
	tab.dropsChild = dropsChild
	dropsChild:HookScript("OnSizeChanged", queueRefill)

	-- column headers: click to sort, again to flip
	local dropHead = CreateFrame("Frame", nil, dropsBox)
	dropHead:SetPoint("TOPLEFT", dropsBox, "TOPLEFT", 10, -6)
	dropHead:SetPoint("RIGHT", dropsScroll, "RIGHT", -6, 0)
	dropHead:SetHeight(18)
	dropHead.cells = {}
	for _, col in ipairs(DROP_COLUMNS) do
		local b = CreateFrame("Button", nil, dropHead)
		b:SetHeight(18)
		b.label = UI.CreateLabel(b, col.text, "GameFontNormalSmall")
		b.label:SetAllPoints()
		b.label:SetJustifyH(col.right and "RIGHT" or "LEFT")
		b.label:SetWordWrap(false)
		b.arrow = b:CreateTexture(nil, "OVERLAY")
		b.arrow:SetSize(12, 12)
		b:SetScript("OnClick", function()
			if L.db.dropSort == col.key then
				L.db.dropSortDesc = not L.db.dropSortDesc
			else
				L.db.dropSort, L.db.dropSortDesc = col.key, col.desc or false
			end
			fillDrops()
		end)
		b:SetScript("OnEnter", function(self)
			self.label:SetTextColor(1, 1, 1)
		end)
		b:SetScript("OnLeave", function(self)
			self.label:SetTextColor(1, 0.82, 0)
		end)
		dropHead.cells[col.key] = b
	end
	local headRule = dropsBox:CreateTexture(nil, "ARTWORK")
	headRule:SetHeight(1)
	headRule:SetColorTexture(1, 1, 1, 0.12)
	headRule:SetPoint("TOPLEFT", dropHead, "BOTTOMLEFT", -6, -2)
	headRule:SetPoint("RIGHT", dropHead, "RIGHT")
	tab.dropHead = dropHead

	-- the sidebar scrolls with the wheel when the window is short
	local sideScroll = CreateFrame("ScrollFrame", nil, lootStats)
	sideScroll:SetAllPoints()
	local side = CreateFrame("Frame", nil, sideScroll)
	side:SetSize(SIDE_W, 1)
	sideScroll:SetScrollChild(side)
	sideScroll:EnableMouseWheel(true)
	sideScroll:SetScript("OnMouseWheel", function(self, delta)
		local most = math.max(0, side:GetHeight() - self:GetHeight())
		self:SetVerticalScroll(math.max(0, math.min(most, self:GetVerticalScroll() - delta * 40)))
	end)
	tab.side, tab.sideScroll = side, sideScroll

	local people = CreateFrame("Frame", nil, side)
	people:SetPoint("TOPLEFT")
	people:SetPoint("TOPRIGHT")
	people:SetHeight(18 + 5 * 16)
	local more = CreateFrame("Frame", nil, people)
	more:SetHeight(16)
	more.text = UI.CreateLabel(more, "", "GameFontHighlight")
	more.text:SetPoint("LEFT")
	more:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:AddLine("Everyone else", 1, 1, 1)
		for _, p in ipairs(self.rest or {}) do
			GameTooltip:AddDoubleLine(nm(p.name), string.format("%d drops  %d need  %d greed  %d pass", p.drops, p.need, p.greed, p.pass),
				0.85, 0.85, 0.85, 0.85, 0.85, 0.85)
		end
		GameTooltip:Show()
	end)
	more:SetScript("OnLeave", function() GameTooltip:Hide() end)
	tab.statMore = more
	tab.statPeople, tab.statRows = people, {}
	local prevHead
	for c = #STAT_COLUMNS, 1, -1 do
		local col = STAT_COLUMNS[c]
		local h = UI.CreateLabel(people, col.text, "GameFontNormal")
		h:SetHeight(16)
		if prevHead then
			h:SetPoint("TOPRIGHT", prevHead, "TOPLEFT", 0, 0)
		else
			h:SetPoint("TOPRIGHT")
		end
		if col.width then
			h:SetWidth(col.width)
			h:SetJustifyH("RIGHT")
		else
			h:SetPoint("TOPLEFT")
			h:SetJustifyH("LEFT")
		end
		prevHead = h
	end
	tab.statPeopleEmpty = UI.CreateLabel(people, "Nobody yet at this rarity.", "GameFontDisable")
	tab.statPeopleEmpty:SetPoint("TOPLEFT", 0, -18)
	tab.rarityLine = UI.CreateLabel(side, "", "GameFontHighlight")
	tab.rarityLine:SetPoint("TOPLEFT", people, "BOTTOMLEFT", 0, -6)
	tab.rarityLine:SetPoint("RIGHT", side, "RIGHT")
	tab.rarityLine:SetJustifyH("LEFT")
	tab.rarityLine:SetWordWrap(true)
	local rule = side:CreateTexture(nil, "ARTWORK")
	rule:SetHeight(1)
	rule:SetColorTexture(1, 1, 1, 0.12)
	rule:SetPoint("TOPLEFT", tab.rarityLine, "BOTTOMLEFT", 0, -8)
	rule:SetPoint("RIGHT", side, "RIGHT")
	tab.factsHead = UI.CreateLabel(side, "This run", "GameFontNormal")
	tab.factsHead:SetPoint("TOPLEFT", rule, "BOTTOMLEFT", 0, -8)
	tab.statFacts = {}
	local prev = tab.factsHead
	for i = 1, 16 do
		local row = CreateFrame("Frame", nil, side)
		local line = UI.CreateLabel(row, "", "GameFontHighlight")
		line:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, i == 1 and -6 or -8)
		line:SetPoint("RIGHT", side, "RIGHT")
		line:SetJustifyH("LEFT")
		line:SetWordWrap(true)
		tab.statFacts[i] = line
		prev = line
		row:SetAllPoints(line)
		linkable(row, function(self)
			if not self.fact then
				return false
			end
			GameTooltip:SetOwner(self, "ANCHOR_LEFT")
			self.fact.tip(GameTooltip)
			GameTooltip:Show()
			return true
		end)
		line.hit = row
	end
	local wantRule = side:CreateTexture(nil, "ARTWORK")
	wantRule:SetHeight(1)
	wantRule:SetColorTexture(1, 1, 1, 0.12)
	wantRule:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -12)
	wantRule:SetPoint("RIGHT", side, "RIGHT")
	local wantBox = CreateFrame("Frame", nil, side)
	wantBox:SetPoint("TOPLEFT", wantRule, "BOTTOMLEFT", 0, -8)
	wantBox:SetPoint("RIGHT", side, "RIGHT")
	wantBox:SetHeight(1)
	linkable(wantBox)
	tab.wantBox, tab.wantRule, tab.wantLines, tab.wantHeads = wantBox, wantRule, {}, {}
	tab.dropsEmpty = UI.CreateLabel(dropsBox, "No drops recorded for this run.", "GameFontDisable")
	tab.dropsEmpty:SetPoint("CENTER", dropsScroll, "CENTER")

	tab.dropsButton = UI.CreateButton(right, "Drops", 70, 22, function() setMode("drops") end)
	tab.dropsButton:SetPoint("TOPRIGHT", 0, -2)
	tab.timelineButton = UI.CreateButton(right, "Timeline", 70, 22, function() setMode("timeline") end)
	tab.timelineButton:SetPoint("RIGHT", tab.dropsButton, "LEFT", -4, 0)
	tab.timelineParts = { graphBox, stats, yDrop }
	local qDrop = UI.CreateDropdown(right, QUALITIES, function(v) return L.db.dropQuality == v end, function(v)
		L.db.dropQuality = v
		fillDrops()
	end, 150, 22)
	qDrop:SetPoint("TOPRIGHT", -152, -2)
	local viewDrop = viewMenu(right)
	viewDrop:SetPoint("RIGHT", qDrop, "LEFT", -4, 0)
	tab.dropsParts = { dropsBox, qDrop, viewDrop }

	-- for the tours (Tour.lua): every step shows the sample run, which has something in every part;
	-- steps about the graph show Timeline, steps about drops show Drops
	local function sample(mode)
		tab.touring = true
		if not (selected and selected.sample) then
			selectRun(L.SampleRun())
		end
		if mode then
			setMode(mode)
		end
	end
	if API.RegisterTourTarget then
		API.RegisterTourTarget("runs.list", function()
			sample()
			return list
		end)
		API.RegisterTourTarget("runs.search", function()
			sample()
			return { search, tab.dungeonDrop }
		end)
		API.RegisterTourTarget("runs.graph", function()
			sample("timeline")
			return graphBox
		end)
		API.RegisterTourTarget("runs.stats", function()
			sample("timeline")
			return stats
		end)
		API.RegisterTourTarget("runs.drops", function()
			sample("drops")
			return dropsScroll
		end)
		API.RegisterTourTarget("runs.sidebar", function()
			sample("drops")
			return lootStats
		end)
	end

	refreshList()
	setMode(L.db.view == "drops" and "drops" or "timeline")
end

L.registered = API.RegisterTab({
	id = "runs",
	label = "Runs",
	addon = ADDON,
	version = C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version"),
	build = build,
	refresh = function()
		if tab.rows then
			refreshList()
		end
	end,
	debug = function()
		return L.Recorder.Debug()
	end,
})
