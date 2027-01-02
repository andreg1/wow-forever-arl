-- ARLE.Bridge for the other outside addons:
--   FDJ          DungeonJournal (ForeverDungeonJournal_NS: bosses, loot, quests)
--   FLB          Forever Leveling BiS (ForeverLevelingBiS_API v2+: gains, specs,
--                weights). Public API only: its license forbids copying its code.
--   Auctionator  Auctionator.API.v1 (prices, ages, DB update callback, searches),
--                its Full Scan button and its scan-mode setting (read only)
--   ItemTree     recipes (ItemTree.Data:GetRecipe; all rights reserved, read at run time only)
--   EUI          EllesmereUI's plugin surfaces (quest tracker rows, bags) and character roster
local _, ns = ...
local ARLE = ns.ARLE
local B = ARLE.Bridge

function B.FDJ()
  local fdj = _G.ForeverDungeonJournal_NS
  if type(fdj) == "table" and type(fdj.DB) == "table" then
    return fdj
  end
end

function B.FLB()
  local api = _G.ForeverLevelingBiS_API
  if type(api) == "table" and (api.version or 1) >= 2 and api.GetGain then
    return api
  end
end

-------------------------------------------------------------------------------
-- Auctionator
-------------------------------------------------------------------------------

local A = {}
B.Auctionator = A
local CALLER = "ARL Extensions"

function A.API()
  local a = _G.Auctionator
  local v1 = type(a) == "table" and type(a.API) == "table" and a.API.v1
  return type(v1) == "table" and v1 or nil
end

-- Every v1 call raises an error on bad state (e.g. a search with the AH
-- closed), so each one is pcall'd.
local function Call(name, ...)
  local api = A.API()
  if not api or type(api[name]) ~= "function" then
    return nil
  end
  local ok, a, b = pcall(api[name], CALLER, ...)
  if ok then
    return a, b
  end
end

function A.Price(itemID, link)
  local price = link and Call("GetAuctionPriceByItemLink", link)
  return price or Call("GetAuctionPriceByItemID", itemID)
end

function A.Age(itemID)
  return Call("GetAuctionAgeByItemID", itemID)
end

-- What a vendor sells one for (copper), as Auctionator recorded at merchants the player visited, or nil.
function A.VendorPrice(itemID)
  local p = Call("GetVendorPriceByItemID", itemID)
  return type(p) == "number" and p > 0 and p or nil
end

-- True once registered (RegisterForDBUpdate returns nothing, so success is
-- the pcall's, not its result). Callers register once per session.
function A.OnDBUpdate(fn)
  local api = A.API()
  if not api or type(api.RegisterForDBUpdate) ~= "function" then
    return false
  end
  return (pcall(api.RegisterForDBUpdate, CALLER, fn))
end

function A.SearchExact(names)
  local api = A.API()
  if not api or type(api.MultiSearchExact) ~= "function" then
    return false, "Auctionator can't search from addons (update Auctionator?)"
  end
  local ok, err = pcall(api.MultiSearchExact, CALLER, names)
  return ok, err
end

-- Auctionator's Full Scan button (`AuctionatorConfigFrame.ScanButton`, its
-- "Auctionator" tab's, made the first time the auction house opens), or nil.
-- API v1 can't start a scan: clicking this button is the player's own press,
-- and Auctionator picks its scan mode itself (the Auction House feature hands
-- every scan to Auctionator, the user's choice 2026-12-19).
function A.ScanButton()
  local f = rawget(_G, "AuctionatorConfigFrame")
  local b = type(f) == "table" and f.ScanButton
  if type(b) == "table" and type(b.Click) == "function" then
    return b
  end
end

-- Presses Auctionator's Full Scan. False when the button isn't there.
function A.StartFullScan()
  local b = A.ScanButton()
  return b ~= nil and (pcall(b.Click, b)) or false
end

-- Whether Auctionator's Full Scan is its fast one (the whole auction house at
-- once, C_AuctionHouse.ReplicateItems: every auction with its item link): its
-- setting, read only. nil when it can't be read.
function A.FastScan()
  local a = _G.Auctionator
  local c = type(a) == "table" and a.Config
  local opts = type(c) == "table" and c.Options
  if not (type(opts) == "table" and opts.REPLICATE_SCAN and type(c.Get) == "function") then
    return nil
  end
  local ok, v = pcall(c.Get, opts.REPLICATE_SCAN)
  if ok then
    return v == true
  end
end

-------------------------------------------------------------------------------
-- ItemTree
-------------------------------------------------------------------------------

local T = {}
B.ItemTree = T

-- Its data module (Get, GetRecipe, GetUses...), or nil.
function T.Data()
  local it = rawget(_G, "ItemTree")
  local d = type(it) == "table" and it.Data
  if type(d) == "table" and type(d.Get) == "function" then
    return d
  end
end

local requested = false
-- Asks ItemTree to load its on-demand data addon (once).
function T.Request()
  if requested then
    return
  end
  requested = true
  local api = rawget(_G, "ItemTreeAPI")
  if type(api) == "table" and type(api.RequestData) == "function" then
    pcall(api.RequestData)
  end
end

-- A recipe row { n, out = { item, min, max }, re = { {item, count} }, sl, r, tl, th, by, ... }; false when
-- ItemTree's data is there and has no such craft; nil when it can't say (not installed, still loading).
-- Item combines (src "item") and crate bundles (negative spells) are left out: they aren't crafts.
function T.Recipe(spell)
  local d = T.Data()
  if not (d and type(d.GetRecipe) == "function") or type(spell) ~= "number" or spell <= 0 then
    return nil
  end
  T.Request()
  local ok, r = pcall(d.GetRecipe, d, spell)
  if ok and type(r) == "table" and r.src ~= "item" and type(r.re) == "table" and type(r.out) == "table" then
    return r
  end
  local okIndex, index = pcall(d.Get, d, "RecipeIndex")
  if ok and okIndex and type(index) == "table" then
    return false
  end
end

-------------------------------------------------------------------------------
-- EllesmereUI
-------------------------------------------------------------------------------

local E = {}
B.EUI = E

function E.Get()
  return type(_G.EllesmereUI) == "table" and _G.EllesmereUI or nil
end

function E.Bags()
  return type(_G.EUI_Bags) == "table" and _G.EUI_Bags or nil
end

function E.CategoryManager()
  return type(_G.EUI_CategoryManager) == "table" and _G.EUI_CategoryManager or nil
end

-- The account's other characters from EllesmereUI's roster (EllesmereUI.Chars(),
-- by GUID: name ("First Surname" on Forever), class, faction, realmKey, written
-- at every login), only those on this character's realm group and faction:
-- { { name, class } }. Empty without EllesmereUI or when it can't be read.
function E.Characters()
  local eui = E.Get()
  local out = {}
  if not (eui and type(eui.Chars) == "function") then
    return out
  end
  local ok, chars = pcall(eui.Chars)
  if not ok or not ARLE.Lib.Readable(chars) then
    return out
  end
  local me = type(eui.CharGUID) == "function" and ARLE.Lib.Call(eui.CharGUID) or ARLE.Lib.Plain(UnitGUID("player"))
  local mine = me and chars[me]
  local realm = type(mine) == "table" and mine.realmKey or nil
  local faction = ARLE.Lib.Plain((UnitFactionGroup("player")))
  for guid, c in pairs(chars) do
    if guid ~= me and type(c) == "table" and type(c.name) == "string" and not c.mailAltRemoved
      and (not realm or c.realmKey == realm) and (not faction or not c.faction or c.faction == faction) then
      out[#out + 1] = { name = c.name, class = c.class }
    end
  end
  return out
end
