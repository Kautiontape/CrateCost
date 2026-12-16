-- Stubbed WoW API tests for CrateCost.lua under lua5.1, run from the repo root:
--   lua5.1 tests/harness.lua [<AddOns folder holding Polestar and Polestar_Codex>]
-- The prices here are invented. This checks the addon's parsing, arithmetic
-- and the lines it adds, not that the game's API behaves as stubbed. With the
-- AddOns folder given, the item names from a real crate are also looked up
-- through Polestar's own Codex.lua and item files.

local failures, checks = 0, 0
local function check(name, got, want)
    checks = checks + 1
    if got ~= want then
        failures = failures + 1
        print(("FAIL %s: got %s, want %s"):format(name, tostring(got), tostring(want)))
    end
end

-------------------------------------------------------------------------------
--  The stubbed game
-------------------------------------------------------------------------------
ITEM_SPELL_TRIGGER_ONUSE = "Use:"

local now = 100
function GetTime() return now end

local errors = {}
function geterrorhandler() return function(err) errors[#errors + 1] = err end end

local function newTooltip(name)
    local tip = { name = name, rows = {}, texts = {} }
    function tip:GetName() return self.name end
    function tip:IsForbidden() return false end
    function tip:NumLines() return #self.texts end
    function tip:AddDoubleLine(left, right, lr, lg, lb, rr, rg, rb)
        self.rows[#self.rows + 1] = { left = left, right = right, lr = lr, lg = lg, lb = lb, rr = rr, rg = rg, rb = rb }
    end
    return tip
end
GameTooltip = newTooltip("GameTooltip")
ItemRefTooltip = newTooltip("ItemRefTooltip")

-- The font strings of GameTooltip, for the path that has no tooltip data.
setmetatable(_G, { __index = function(_, key)
    local i = type(key) == "string" and key:match("^GameTooltipTextLeft(%d+)$")
    local text = i and GameTooltip.texts[tonumber(i)]
    if text then return { GetText = function() return text end } end
end })

local postCall
Enum = { TooltipDataType = { Item = 0 } }
TooltipDataProcessor = { AddTooltipPostCall = function(kind, fn)
    assert(kind == 0)
    postCall = fn
end }

-- name -> id the client knows by name (items you carry), id -> count owned.
local carried, owned = {}, {}
local countArgs = {}
C_Item = {
    GetItemInfoInstant = function(item) return carried[item] end,
    GetItemCount = function(id, bank) countArgs[id] = bank; return owned[id] or 0 end,
}
C_CurrencyInfo = { GetCoinTextureString = function(copper) return copper .. "c" end }

local atr, tsm = {}, {}
local atrCaller
Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(caller, id)
    atrCaller = caller
    assert(type(id) == "number")
    return atr[id]
end } } }
TSM_API = { GetCustomPriceValue = function(source, item)
    assert(source == "dbminbuyout")
    return tsm[item]
end }

-- Polestar's item list: { id, name, status }.
local codexItems, codexReads = {}, 0
Polestar = { Codex = { Each = function(kind, fn)
    assert(kind == "item")
    codexReads = codexReads + 1
    for _, item in ipairs(codexItems) do fn(item[1], item[2], 1, item[3]) end
end } }

local function load()
    postCall = nil
    assert(loadfile("CrateCost.lua"))("CrateCost")
    assert(postCall, "no tooltip post-call registered")
end

local function lines(...)
    local data = { id = 248685, lines = {} }
    for _, text in ipairs({ ... }) do data.lines[#data.lines + 1] = { leftText = text } end
    return data
end

local function hover(data, tip)
    tip = tip or GameTooltip
    tip.rows = {}
    postCall(tip, data)
    return tip.rows
end

local CRATE = "Use: Fill the crate with any bundle from the following list:\n- 20 Strange Dust\n"
    .. "- 4 Greater Magic Essence\n- 6 Small Glimmering Shard\n- 2 Large Glimmering Shard"

-------------------------------------------------------------------------------
--  Parsing
-------------------------------------------------------------------------------
load()
do
    local b = CrateCost.Parse({ "Waylaid Crate: Apprentice Curiosities", CRATE, "Requires Level 10" })
    check("parse: bundles", #b, 4)
    check("parse: first qty", b[1].qty, 20)
    check("parse: first name", b[1].name, "Strange Dust")
    check("parse: last qty", b[4].qty, 2)
    check("parse: last name", b[4].name, "Large Glimmering Shard")

    -- A tooltip line per bundle, with colour codes, carriage returns and padding.
    b = CrateCost.Parse({ "Use: Fill the crate:", "|cff00ff00- 5 Copper Ore|r\r", "  -  12   Tin Ore  ", "Requires Level 10",
        "- 3 Not A Bundle" })
    check("parse split: bundles", #b, 2)
    check("parse split: colour stripped", b[1].name, "Copper Ore")
    check("parse split: padding", b[2].qty, 12)
    check("parse split: padded name", b[2].name, "Tin Ore")

    check("parse: list without Use", #CrateCost.Parse({ "Notes", "- 5 Copper Ore" }), 0)
    check("parse: text between Use and the list", #CrateCost.Parse({ "Use: Fill the crate with any bundle", "from this list:", "- 5 Copper Ore" }), 1)
    b = CrateCost.Parse({ "Use: Fill:\n- 5 |T134:0|t Copper Ore\n- 2 |A:tier1:17:15|aTin Ore" })
    check("parse: texture stripped", b[1].name, "Copper Ore")
    check("parse: atlas stripped", b[2].name, "Tin Ore")
    check("parse: zero quantity", #CrateCost.Parse({ "Use: Fill:\n- 0 Copper Ore" }), 0)
    check("parse: no number", #CrateCost.Parse({ "Use: Fill:\n- Copper Ore" }), 0)
    check("parse: weapon", #CrateCost.Parse({ "Sword", "12 - 18 Damage", "Use: Shines." }), 0)
    check("parse: second Use ends the list", #CrateCost.Parse({ "Use: Fill:\n- 5 Copper Ore", "Use: Other:\n- 9 Tin Ore" }), 1)
end

-------------------------------------------------------------------------------
--  The tooltip: prices, the cheapest bundle, owned counts
-------------------------------------------------------------------------------
codexItems = {
    { 10940, "Strange Dust" }, { 10939, "Greater Magic Essence" }, { 10978, "Small Glimmering Shard" },
    { 11084, "Large Glimmering Shard" },
}
atr = { [10940] = 120, [10939] = 1150, [10978] = 800 }
tsm = { ["i:11084"] = 3000, ["i:10940"] = 1 }   -- Auctionator's price wins for Strange Dust
owned = { [10940] = 12 }
load()
do
    local rows = hover(lines("Waylaid Crate: Apprentice Curiosities", CRATE, "Requires Level 10"))
    check("tip: rows", #rows, 5)
    check("tip: header", rows[1].left, "Fill cost")
    check("tip: header is the cheapest", rows[1].right, "2400c")
    check("tip: dust row", rows[2].left, "  20 Strange Dust |cff808080(have 12)|r")
    check("tip: dust cost", rows[2].right, "2400c")
    check("tip: dust is green", rows[2].lg, 1)
    check("tip: dust green red channel", rows[2].lr, 0.25)
    check("tip: essence row", rows[3].left, "  4 Greater Magic Essence")
    check("tip: essence cost", rows[3].right, "4600c")
    check("tip: essence is white", rows[3].lr, 1)
    check("tip: small shard cost", rows[4].right, "4800c")
    check("tip: TSM price is tagged", rows[5].right, "6000c |cff808080TSM|r")
    check("tip: caller id", atrCaller, "CrateCost")
    check("tip: bank counted", countArgs[10940], true)
    check("tip: one Polestar read", codexReads, 1)

    hover(lines("Waylaid Crate: Apprentice Curiosities", CRATE))
    check("tip: names are remembered", codexReads, 1)

    -- Prices move: the cheapest follows them.
    atr[10939] = 100
    rows = hover(lines("x", CRATE))
    check("tip: cheapest moved", rows[1].right, "400c")
    check("tip: essence now green", rows[3].lr, 0.25)
    check("tip: dust now white", rows[2].lr, 1)

    -- Not a crate, and tooltips other than the two this decorates.
    check("tip: plain item", #hover(lines("Sword", "12 - 18 Damage", "Durability 20 / 20")), 0)
    check("tip: no hyphen at all", #hover(lines("Linen Cloth", "Sell Price: 13c")), 0)
    check("tip: other tooltip", #hover(lines("x", CRATE), newTooltip("ShoppingTooltip1")), 0)
    check("tip: item ref", #hover(lines("x", CRATE), ItemRefTooltip), 5)

    -- No tooltip data: the text comes from the font strings.
    GameTooltip.texts = { "Waylaid Crate: Apprentice Curiosities", CRATE }
    check("tip: font strings", #hover(nil), 5)
    GameTooltip.texts = {}
    check("tip: nothing to read", #hover(nil), 0)
    check("tip: no errors", #errors, 0)
end

-------------------------------------------------------------------------------
--  Missing prices and unknown items
-------------------------------------------------------------------------------
codexItems = { { 2770, "Copper Ore" }, { 9001, "Twin", "retired" }, { 9002, "Twin" }, { 9003, "Twin" } }
atr = { [9003] = 7 }
tsm = {}
owned = { [2770] = 3, [9003] = 4 }
carried = {}
codexReads = 0
load()
do
    local text = "Use: Fill:\n- 10 Copper Ore\n- 2 Mystery Goo\n- 5 Twin"
    local rows = hover(lines("x", text))
    check("gaps: rows", #rows, 4)
    check("gaps: header", rows[1].right, "35c")
    check("gaps: no price", rows[2].right, "no price")
    check("gaps: no price still shows owned", rows[2].left, "  10 Copper Ore |cff808080(have 3)|r")
    check("gaps: no price is grey", rows[2].lr, 0.5)
    check("gaps: unknown item", rows[3].right, "unknown item")
    check("gaps: the priced twin", rows[4].right, "35c")
    check("gaps: owned of the priced twin", rows[4].left, "  5 Twin |cff808080(have 4)|r")
    hover(lines("x", text))
    check("gaps: a miss is remembered", codexReads, 1)
    -- Picking the item up lets the client name it.
    carried["Mystery Goo"] = 9100
    atr[9100] = 1000
    rows = hover(lines("x", text))
    check("gaps: found once carried", rows[3].right, "2000c")
    carried, atr[9100] = {}, nil

    atr = {}
    rows = hover(lines("x", text))
    check("gaps: no prices header", rows[1].right, "no prices")
    check("gaps: twin falls back to a live id", rows[4].left, "  5 Twin")     -- 9002, the retired 9001 skipped
end

-- An item you carry is named by the client, with or without Polestar.
codexItems = {}
carried = { ["Copper Ore"] = 2770 }
atr = { [2770] = 50 }
owned = {}
local polestar = Polestar
Polestar = nil
load()
do
    local text = "Use: Fill:\n- 10 Copper Ore\n- 4 Tin Ore"
    local rows = hover(lines("x", text))
    check("carried: priced", rows[2].right, "500c")
    check("carried: other unknown", rows[3].right, "unknown item")

    -- Polestar turns up later: the unknown name is asked again, but not at once.
    Polestar = polestar
    codexItems = { { 2771, "Tin Ore" } }
    atr[2771] = 90
    codexReads = 0
    rows = hover(lines("x", text))
    check("retry: not before the wait", rows[3].right, "unknown item")
    check("retry: no read yet", codexReads, 0)
    now = now + 11
    rows = hover(lines("x", text))
    check("retry: found after the wait", rows[3].right, "360c")
end

-- A read of Polestar's list that fails partway is asked again, not trusted.
do
    codexItems = { { 2770, "Copper Ore" }, { 2771, "Tin Ore" } }
    carried, atr = {}, { [2770] = 50, [2771] = 90 }
    local each = Polestar.Codex.Each
    Polestar.Codex.Each = function(kind, fn) fn(2770, "Copper Ore", 1); error("bad entry") end
    load()
    local text = "Use: Fill:\n- 10 Copper Ore\n- 4 Tin Ore"
    local rows = hover(lines("x", text))
    check("partial: nothing trusted", rows[3].right, "unknown item")
    Polestar.Codex.Each = each
    now = now + 11
    rows = hover(lines("x", text))
    check("partial: read again", rows[3].right, "360c")
    check("partial: first too", rows[2].right, "500c")
end

-- Without Auctionator or TSM nothing is priced, and nothing breaks.
Auctionator, TSM_API = nil, nil
load()
do
    local rows = hover(lines("x", "Use: Fill:\n- 10 Copper Ore"))
    check("no addons: header", rows[1].right, "no prices")
    check("no addons: row", rows[2].right, "no price")
end

-- A failure inside is reported, not thrown into the tooltip code.
do
    local broken = newTooltip("GameTooltip")
    broken.AddDoubleLine = function() error("boom") end
    GameTooltip = broken
    load()
    local ok = pcall(postCall, broken, lines("x", "Use: Fill:\n- 10 Copper Ore"))
    check("errors: swallowed", ok, true)
    check("errors: reported", #errors, 1)
end

-------------------------------------------------------------------------------
--  Polestar's real item list (optional)
-------------------------------------------------------------------------------
if arg[1] then
    local dir = arg[1]:gsub("/$", "")
    local ns = { Data = {} }
    Polestar = ns
    assert(loadfile(dir .. "/Polestar/Lookup/Codex.lua"))("Polestar", ns)
    function ns.Data.Pack()
        assert(loadfile(dir .. "/Polestar_Codex/Meta.lua"))("Polestar_Codex")
        for i = 1, 6 do assert(loadfile(dir .. "/Polestar_Codex/Items" .. i .. ".lua"))("Polestar_Codex") end
        return true
    end
    GameTooltip = newTooltip("GameTooltip")
    Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(_, id) return id end } } }
    carried, owned, errors = {}, {}, {}
    load()
    local rows = hover(lines("Waylaid Crate: Apprentice Curiosities", CRATE))
    check("real: rows", #rows, 5)
    -- The stub prices an item at its id in copper, so each row shows id * qty.
    check("real: Strange Dust is 10940", rows[2].right, (10940 * 20) .. "c")
    check("real: Greater Magic Essence is 10939", rows[3].right, (10939 * 4) .. "c")
    check("real: Small Glimmering Shard is 10978", rows[4].right, (10978 * 6) .. "c")
    check("real: Large Glimmering Shard is 11084", rows[5].right, (11084 * 2) .. "c")
    check("real: no errors", #errors, 0)
end

print(("%d checks, %d failed"):format(checks, failures))
os.exit(failures == 0 and 0 or 1)
