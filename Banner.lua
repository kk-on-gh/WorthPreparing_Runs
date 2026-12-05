local _, L = ...

-- "Dungeon complete" across the top of the screen for a few seconds. Built on first use.
local API = L.API()
local UI = API and API.UI
local banner
local BANNER_W = 460

local function half(parent, side)
	local tex = parent:CreateTexture(nil, "BACKGROUND")
	tex:SetColorTexture(1, 1, 1, 1)
	tex:SetPoint("TOP")
	tex:SetPoint("BOTTOM")
	tex:SetPoint(side == "LEFT" and "LEFT" or "RIGHT")
	tex:SetPoint(side == "LEFT" and "RIGHT" or "LEFT", parent, "CENTER")
	local clear, dark = CreateColor(0, 0, 0, 0), CreateColor(0, 0, 0, 0.8)
	if side == "LEFT" then
		tex:SetGradient("HORIZONTAL", clear, dark)
	else
		tex:SetGradient("HORIZONTAL", dark, clear)
	end
end

local function line(parent, point)
	local tex = parent:CreateTexture(nil, "ARTWORK")
	tex:SetHeight(1)
	tex:SetPoint(point .. "LEFT", 60, 0)
	tex:SetPoint(point .. "RIGHT", -60, 0)
	return tex
end

local function build()
	banner = CreateFrame("Button", nil, UIParent)
	banner:SetSize(BANNER_W, 66)
	banner:SetFrameStrata("HIGH")
	banner:Hide()
	half(banner, "LEFT")
	half(banner, "RIGHT")
	banner.top, banner.bottom = line(banner, "TOP"), line(banner, "BOTTOM")
	banner.title = banner:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
	banner.title:SetPoint("TOP", 0, -10)
	banner.title:SetText("Dungeon complete")
	banner.sub = banner:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	banner.sub:SetPoint("TOP", banner.title, "BOTTOM", 0, -6)
	banner.sub:SetJustifyH("CENTER")
	banner.sub:SetWordWrap(true)

	local anim = banner:CreateAnimationGroup()
	local fadeIn = anim:CreateAnimation("Alpha")
	fadeIn:SetFromAlpha(0)
	fadeIn:SetToAlpha(1)
	fadeIn:SetDuration(0.3)
	fadeIn:SetOrder(1)
	local fadeOut = anim:CreateAnimation("Alpha")
	fadeOut:SetFromAlpha(1)
	fadeOut:SetToAlpha(0)
	fadeOut:SetStartDelay(5)
	fadeOut:SetDuration(1)
	fadeOut:SetOrder(2)
	anim:SetScript("OnFinished", function() banner:Hide() end)
	banner.anim = anim

	banner:SetScript("OnClick", function(self)
		self.anim:Stop()
		self:Hide()
		if API and API.ShowTab then
			API.ShowTab("runs")
		end
	end)
	banner:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:AddLine("Click to see this run in Worth Preparing.", 1, 1, 1)
		GameTooltip:Show()
	end)
	banner:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

function L.PlaceBanner()
	if not banner then
		return
	end
	local scale = L.db.bannerScale
	banner:SetScale(scale)
	banner:ClearAllPoints()
	banner:SetPoint("TOP", UIParent, "TOP", 0, -(UIParent:GetHeight() * L.db.bannerY / 100) / scale)
end

-- best: the record before this run, if there was one; first: this character had never finished it
function L.ShowBanner(dungeon, seconds, best, first)
	if not banner then
		build()
	end
	L.PlaceBanner()
	local r, g, b = 1, 0.82, 0
	if UI and UI.Skin and UI.Skin.AccentColor then
		r, g, b = UI.Skin.AccentColor()
	end
	banner.top:SetColorTexture(r, g, b, 0.9)
	banner.bottom:SetColorTexture(r, g, b, 0.9)
	local text = tostring(dungeon) .. (seconds and (" in " .. L.FormatTime(seconds)) or "")
	if seconds and best and seconds < best then
		text = text .. "   |cff59e673New best, " .. L.FormatTime(best - seconds) .. " faster|r"
	elseif first then
		text = text .. "   |cff59e673First time finished|r"
	end
	banner.sub:SetText(text)
	-- no wider than the screen at this size; the line under the title wraps and the banner grows to hold it
	local width = math.min(BANNER_W, (UIParent:GetWidth() - 40) / L.db.bannerScale)
	banner:SetWidth(width)
	banner.title:SetWidth(width - 20)
	banner.sub:SetWidth(width - 60)
	banner:SetHeight(math.max(66, 10 + banner.title:GetStringHeight() + 6 + banner.sub:GetStringHeight() + 14))
	banner.anim:Stop()
	banner:SetAlpha(1)
	banner:Show()
	banner.anim:Play()
end

-- a run finished mid-fight shows once combat ends
local waiting
local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(self)
	self:UnregisterEvent("PLAYER_REGEN_ENABLED")
	if waiting then
		L.ShowBanner(waiting.dungeon, waiting.seconds, waiting.best, waiting.first)
		waiting = nil
	end
end)

function L.RunFinished(run)
	if not L.db.banner then
		return
	end
	local start = tonumber(run.startedAt) or tonumber(run.created)
	local seconds = start and run.completedAt and (run.completedAt - start)
	local best = L.db.bannerBest and L.BestTime(run.dungeon, run) or nil
	local first = L.db.bannerBest and best == nil
	if InCombatLockdown() then
		waiting = { dungeon = run.dungeon, seconds = seconds, best = best, first = first }
		events:RegisterEvent("PLAYER_REGEN_ENABLED")
	else
		L.ShowBanner(run.dungeon, seconds, best, first)
	end
end
