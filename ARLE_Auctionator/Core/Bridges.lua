-- Adapters for the addons ARL reads from, all optional and all read at run
-- time through their public entry points (never copied, never patched):
--
--   ItemTree  (all rights reserved) recipes (`Data:GetRecipe`, `Data:GetUses`,
--             `Data:Get("Recipes_<skill>")`), the supply camps' tables
--             (`Data:Get("Supplies")`) and vendor prices (`ItemTreeAPI.GetItemFacts`).
--   QuestieDB (GPL-3) Forever's quest records (`QuestDB.Get(id, field)`):
--             reputation rewards, caps and level requirements.
--   Auctionator (all rights reserved, a hard dependency of the pack) through
--             ARLE.Bridge.Auctionator: its documented API v1 (last known prices
--             and their age, its exact multi-search, the update callback), its
--             Full Scan button and its scan-mode setting (read only).
--
-- Every lookup is guarded: a missing addon, or one that changed, gives nil.
local _, ns = ...

local B = {}
ns.Bridges = B

local function Whole(v)
  v = tonumber(v)
  return v and v == v and math.floor(v) or nil
end
B.Whole = Whole

-------------------------------------------------------------------------------
-- ItemTree
-------------------------------------------------------------------------------

local IT = {}
B.ItemTree = IT

local function TreeData()
  local it = rawget(_G, "ItemTree")
  local d = type(it) == "table" and it.Data
  if type(d) == "table" and type(d.Get) == "function" then
    return d
  end
end

local requested = false
-- Asks ItemTree to load its on-demand data addon (once).
local function Request()
  if requested then
    return
  end
  requested = true
  local api = rawget(_G, "ItemTreeAPI")
  if type(api) == "table" and type(api.RequestData) == "function" then
    pcall(api.RequestData)
  end
end

function IT.Present()
  return TreeData() ~= nil
end

-- One of ItemTree's data tables by module name, or nil.
function IT.Get(name)
  local d = TreeData()
  if not d then
    return nil
  end
  Request()
  local ok, t = pcall(d.Get, d, name)
  return ok and type(t) == "table" and t or nil
end

-- A recipe row { n, out = { item, min, max }, re = { {item, count} }, sl, r, tl, th, by, ... } or nil.
-- Item combines (src "item") and crate bundles (negative spells) are left out: they aren't crafts.
function IT.Recipe(spell)
  local d = TreeData()
  if not (d and type(d.GetRecipe) == "function") or type(spell) ~= "number" or spell <= 0 then
    return nil
  end
  Request()
  local ok, r = pcall(d.GetRecipe, d, spell)
  if ok and type(r) == "table" and r.src ~= "item" and type(r.re) == "table" and type(r.out) == "table" then
    return r
  end
end

-- The spells (recipes) that make an item.
local NONE = {}
function IT.Producers(id)
  local d = TreeData()
  if not (d and type(d.GetUses) == "function") then
    return NONE
  end
  Request()
  local ok, row = pcall(d.GetUses, d, id)
  return ok and type(row) == "table" and type(row.p) == "table" and row.p or NONE
end

-- Every recipe of a skill line: spell -> row.
function IT.Recipes(skillLine)
  return IT.Get("Recipes_" .. tostring(skillLine))
end

local vendorMemo = {}
-- What a vendor sells one for (copper), from ItemTree's item facts, or nil.
function IT.VendorPrice(id)
  local v = vendorMemo[id]
  if v ~= nil then
    return v or nil
  end
  local api = rawget(_G, "ItemTreeAPI")
  local price = false
  if type(api) == "table" and type(api.GetItemFacts) == "function" then
    Request()
    local ok, facts = pcall(api.GetItemFacts, id)
    local vendors = ok and type(facts) == "table" and facts.vendors
    if type(vendors) == "table" and ((tonumber(vendors.count) or 0) > 0 or vendors.everywhere) then
      local p = tonumber(vendors.buyPrice)
      price = p and p > 0 and p or false
    end
  end
  vendorMemo[id] = price
  return price or nil
end

-------------------------------------------------------------------------------
-- QuestieDB
-------------------------------------------------------------------------------

local Q = {}
B.Questie = Q

local function QuestDB()
  local q = rawget(_G, "QuestDB")
  if type(q) == "table" and type(q.Get) == "function" then
    return q
  end
end

function Q.Present()
  return QuestDB() ~= nil
end

-- A field of a quest's record ("requiredMaxRep", "reputationReward", "requiredLevel", "objectives"...).
function Q.Field(quest, field)
  local q = QuestDB()
  if not q then
    return nil
  end
  local ok, v = pcall(q.Get, quest, field)
  if ok then
    return v
  end
end

-- The reputation a quest gives a faction, or nil.
function Q.Rep(quest, faction)
  local list = Q.Field(quest, "reputationReward")
  if type(list) ~= "table" then
    return nil
  end
  for _, pair in ipairs(list) do
    if type(pair) == "table" and Whole(pair[1]) == faction then
      return Whole(pair[2])
    end
  end
end

-- The faction standing (absolute) at which a quest stops being offered, or nil.
function Q.MaxRep(quest, faction)
  local pair = Q.Field(quest, "requiredMaxRep")
  if type(pair) == "table" and Whole(pair[1]) == faction then
    return Whole(pair[2])
  end
end

function Q.Level(quest)
  return Whole(Q.Field(quest, "requiredLevel"))
end

-- Every quest id QuestieDB knows (a shared, read-only list), or nil.
function Q.AllIds()
  local q = QuestDB()
  if not (q and type(q.GetAllIds) == "function") then
    return nil
  end
  local ok, ids = pcall(q.GetAllIds)
  return ok and type(ids) == "table" and ids or nil
end

-------------------------------------------------------------------------------
-- Auctionator (API v1)
-------------------------------------------------------------------------------

local A = {}
B.Auctionator = A
local AB = ns.ARLE.Bridge.Auctionator -- (ARL's: every call guarded, one caller name)

function A.Present()
  return AB.API() ~= nil
end

-- Last known lowest price (copper), or nil.
function A.Price(id)
  local p = AB.Price(id)
  return type(p) == "number" and p > 0 and p or nil
end

-- Age of that price in days, or nil.
function A.Age(id)
  local d = AB.Age(id)
  return type(d) == "number" and d or nil
end

-- Opens Auctionator's Shopping tab on these exact names (the auction house open). False when it couldn't.
function A.Search(names)
  if #names == 0 then
    return false
  end
  return (AB.SearchExact(names))
end

A.ScanButton = AB.ScanButton
A.StartFullScan = AB.StartFullScan
A.FastScan = AB.FastScan

-- Tells fn when Auctionator has new prices (registered once a session: there is no unregister).
local dbHooked
function A.OnUpdate(fn)
  if not dbHooked then
    dbHooked = AB.OnDBUpdate(fn)
  end
end

-- A short line on what ARL reads from where, for /arl ah status.
function B.Status()
  local function yes(on)
    return on and "|cff40ff40yes|r" or "|cff909090no|r"
  end
  return ("ItemTree %s · QuestieDB %s · Auctionator %s"):format(yes(IT.Present()), yes(Q.Present()), yes(A.Present()))
end
