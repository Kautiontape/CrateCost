-- Crate Cost: what it costs to fill a Waylaid Crate, on the crate's tooltip.
--
-- A crate's tooltip lists the bundles that fill it, one a line:
--
--   Use: Fill the crate with any bundle from the following list:
--   - 20 Strange Dust
--   - 4 Greater Magic Essence
--
-- Any one bundle fills the crate, so this prices each bundle and marks the
-- cheapest. Prices are Auctionator's lowest listing, then TradeSkillMaster's
-- minimum buyout for anything Auctionator has not seen. It only reads and
-- adds tooltip lines: it never buys, fills or posts anything.

local ADDON = ...

local CrateCost = {}
_G.CrateCost = CrateCost    -- for the tests; nothing else reads it

local USE = ITEM_SPELL_TRIGGER_ONUSE or "Use:"

local function Secret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end

-------------------------------------------------------------------------------
--  Reading the bundles off the tooltip
-------------------------------------------------------------------------------

-- The text of each left-hand tooltip line, from the tooltip data when the
-- client hands it over and from the tooltip's font strings otherwise.
local function LeftTexts(tooltip, data)
    local texts = {}
    if type(data) == "table" and type(data.lines) == "table" then
        for _, line in ipairs(data.lines) do
            local text = type(line) == "table" and line.leftText
            if type(text) == "string" and not Secret(text) then texts[#texts + 1] = text end
        end
        return texts
    end
    local name = tooltip.GetName and tooltip:GetName()
    if not name then return texts end
    for i = 1, tooltip:NumLines() do
        local fontString = _G[name .. "TextLeft" .. i]
        local text = fontString and fontString:GetText()
        if type(text) == "string" and not Secret(text) then texts[#texts + 1] = text end
    end
    return texts
end

-- Whether any line could hold a bundle: a hyphen, then a number. Most items
-- fail this (a weapon's "12 - 18 Damage" passes), so the real parse below
-- seldom runs.
local function MayHoldBundles(texts)
    for _, text in ipairs(texts) do
        if text:find("%-%s*%d") then return true end
    end
    return false
end

-- The bundles listed under a "Use:" line, in tooltip order:
-- { { qty = 20, name = "Strange Dust" }, ... }. The list may be one tooltip
-- line with line breaks in it or a tooltip line per bundle; both are read.
-- Only a hyphen list after a "Use:" line counts, and it ends at the first
-- line after it that is not a bundle.
function CrateCost.Parse(texts)
    local bundles, inUse = {}, false
    for _, text in ipairs(texts) do
        text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("\r", "")
        text = text:gsub("|T.-|t", ""):gsub("|A.-|a", "")       -- inline icons
        for segment in (text .. "\n"):gmatch("(.-)\n") do
            segment = segment:match("^%s*(.-)%s*$")
            local qty, name = segment:match("^%-%s*(%d+)%s+(.+)$")
            qty = tonumber(qty)
            if qty and qty > 0 then
                if inUse then bundles[#bundles + 1] = { qty = qty, name = name } end
            elseif segment ~= "" then
                if #bundles > 0 then return bundles end
                if segment:sub(1, #USE) == USE then inUse = true end
            end
        end
    end
    return bundles
end

-------------------------------------------------------------------------------
--  Item names to item ids
-------------------------------------------------------------------------------

-- The tooltip names the items; prices are kept by id. The client only turns a
-- name into an id for items it has seen this session (in practice, ones you
-- carry), so the rest are looked up in Polestar's item list when Polestar is
-- installed. A name can belong to several items, so every match is kept and
-- the first one with a price is used.
local ids = {}              -- name -> { id, ... }, or false when Polestar's list lacks it
local SCAN_RETRY = 10       -- seconds before asking Polestar again after it had nothing to read
local nextScan = 0

local function Clock()
    return GetTime and GetTime() or 0
end

-- names (a set) -> { name = { id, ... } }, and whether Polestar's list was read at all.
local function ScanPolestar(names)
    local found, read = {}, false
    local codex = type(Polestar) == "table" and Polestar.Codex
    if type(codex) ~= "table" or type(codex.Each) ~= "function" then return found, read end
    local ok = pcall(codex.Each, "item", function(id, name, _, status)
        read = true
        if names[name] and type(id) == "number" and status ~= "retired" then
            local list = found[name] or {}
            found[name] = list
            list[#list + 1] = id
        end
    end)
    return found, ok and read
end

local function ClientID(name)
    local get = C_Item and C_Item.GetItemInfoInstant
    if not get then return nil end
    local ok, id = pcall(get, name)
    return ok and type(id) == "number" and id or nil
end

-- Fills `ids` for every bundle's item it can.
local function Resolve(bundles)
    local missing
    for _, bundle in ipairs(bundles) do
        local name = bundle.name
        if not ids[name] then
            local id = ClientID(name)
            if id then
                ids[name] = { id }
            elseif ids[name] == nil then
                missing = missing or {}
                missing[name] = true
            end
        end
    end
    if not missing or Clock() < nextScan then return end
    local found, read = ScanPolestar(missing)
    if not read then
        -- Polestar is absent or its data is not loaded yet: ask again later
        -- rather than on every tooltip refresh.
        nextScan = Clock() + SCAN_RETRY
        return
    end
    for name in pairs(missing) do ids[name] = found[name] or false end
end

-------------------------------------------------------------------------------
--  Prices
-------------------------------------------------------------------------------

-- The lowest listed price of one item in copper and where it came from; nil
-- without a price.
local function PriceOf(itemID)
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if api and api.GetAuctionPriceByItemID then
        local ok, price = pcall(api.GetAuctionPriceByItemID, ADDON, itemID)
        if ok and type(price) == "number" and price > 0 then return price, "Auctionator" end
    end
    if TSM_API and TSM_API.GetCustomPriceValue then
        local ok, price = pcall(TSM_API.GetCustomPriceValue, "dbminbuyout", "i:" .. itemID)
        if ok and type(price) == "number" and price > 0 then return price, "TSM" end
    end
end

local function Owned(itemID)
    local count = C_Item and C_Item.GetItemCount
    if not count then return 0 end
    local ok, have = pcall(count, itemID, true)     -- true: the bank counts too
    return ok and type(have) == "number" and not Secret(have) and have or 0
end

-- Prices every bundle in place: adds `known` (the item was identified),
-- `cost` (copper for the whole bundle, nil without a price), `source` and
-- `have` (how many you own). Returns the index of the cheapest priced bundle,
-- or nil when none has a price.
function CrateCost.Cost(bundles)
    Resolve(bundles)
    local cheapest
    for i, bundle in ipairs(bundles) do
        local candidates = ids[bundle.name]
        bundle.known = candidates and true or false
        bundle.cost, bundle.source, bundle.have = nil, nil, 0
        for _, itemID in ipairs(candidates or {}) do
            local price, source = PriceOf(itemID)
            if price then
                bundle.cost, bundle.source, bundle.have = price * bundle.qty, source, Owned(itemID)
                break
            end
        end
        if bundle.known and not bundle.cost then bundle.have = Owned(candidates[1]) end
        if bundle.cost and (not cheapest or bundle.cost < bundles[cheapest].cost) then cheapest = i end
    end
    return cheapest
end

-------------------------------------------------------------------------------
--  The tooltip
-------------------------------------------------------------------------------

local function Money(copper)
    copper = math.floor(copper + 0.5)
    local coins = (C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString) or GetCoinTextureString
    if coins then return coins(copper) end
    return ("%dg %ds %dc"):format(math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100)
end

local GOLD, WHITE, GREEN, GREY = { 1, 0.82, 0 }, { 1, 1, 1 }, { 0.25, 1, 0.25 }, { 0.5, 0.5, 0.5 }

local function Row(tooltip, left, right, leftColor, rightColor)
    tooltip:AddDoubleLine(left, right, leftColor[1], leftColor[2], leftColor[3],
        rightColor[1], rightColor[2], rightColor[3])
end

local function Decorate(tooltip, data)
    if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
    if tooltip.IsForbidden and tooltip:IsForbidden() then return end
    local texts = LeftTexts(tooltip, data)
    if not MayHoldBundles(texts) then return end
    local bundles = CrateCost.Parse(texts)
    if #bundles == 0 then return end

    local cheapest = CrateCost.Cost(bundles)
    if cheapest then
        Row(tooltip, "Fill cost", Money(bundles[cheapest].cost), GOLD, WHITE)
    else
        Row(tooltip, "Fill cost", "no prices", GOLD, GREY)
    end
    for i, bundle in ipairs(bundles) do
        local left = ("  %d %s"):format(bundle.qty, bundle.name)
        if bundle.have > 0 then left = left .. (" |cff808080(have %d)|r"):format(bundle.have) end
        local right
        if bundle.cost then
            right = Money(bundle.cost)
            if bundle.source == "TSM" then right = right .. " |cff808080TSM|r" end
        else
            right = bundle.known and "no price" or "unknown item"
        end
        local color = (i == cheapest and GREEN) or (bundle.cost and WHITE) or GREY
        Row(tooltip, left, right, color, color)
    end
end

-- An error inside a tooltip callback can stop the other addons' tooltip lines
-- from being added, so a failure here is reported and swallowed.
local function OnItemTooltip(tooltip, data)
    local ok, err = pcall(Decorate, tooltip, data)
    if not ok and geterrorhandler then geterrorhandler()(err) end
end

local itemType = Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item
if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and itemType then
    TooltipDataProcessor.AddTooltipPostCall(itemType, OnItemTooltip)
end
