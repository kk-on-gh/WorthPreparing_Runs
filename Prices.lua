local _, L = ...

-- What an item is worth: its vendor price, or Auctionator's last-seen auction price when it's installed.
-- Every Auctionator read lives here.
local P = {}
L.Prices = P

local CALLER = "Worth Preparing: Runs"

local function auctionator()
	local a = _G.Auctionator
	local v1 = type(a) == "table" and type(a.API) == "table" and a.API.v1
	return type(v1) == "table" and type(v1.GetAuctionPriceByItemID) == "function" and v1 or nil
end

function P.HasAuctions()
	return auctionator() ~= nil
end

local function vendorPrice(id)
	local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	return get and select(11, get(id)) or 0
end

local function auctionPrice(id)
	local api = auctionator()
	if not api then
		return nil
	end
	local ok, price = pcall(api.GetAuctionPriceByItemID, CALLER, id)
	price = ok and tonumber(price) or nil
	return price and price > 0 and price or nil
end

-- copper, by the player's choice (valueBy: vendor, auction, highest); auction falls back to vendor when there's no price
function P.Value(id)
	local vendor = vendorPrice(id)
	local mode = L.db.valueBy
	if mode == "vendor" then
		return vendor
	end
	local auction = auctionPrice(id)
	if mode == "auction" then
		return auction or vendor
	end
	return math.max(vendor, auction or 0)
end

-- how to say it: vendor prices are "at a vendor", anything with auction prices in it is just "worth"
function P.Phrase()
	if L.db.valueBy == "vendor" or not P.HasAuctions() then
		return "at a vendor"
	end
	return "worth"
end
