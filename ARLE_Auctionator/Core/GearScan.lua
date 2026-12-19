-- GearScan: the gear on the auction house, for the Upgrades view.
--
-- A gear scan is the game's full replica of the auction house
-- (C_AuctionHouse.ReplicateItems: every auction with its item link, once per
-- 15 minutes for everyone). The replica of a scan another addon starts
-- (Auctionator's Full Scan uses the same call) is read too, while the
-- "upOtherScans" setting is on. Rows are read a slice at a time; a row whose
-- item the client doesn't have yet is read again after a moment.
--
-- Kept: for each variant of a piece of gear (Gear.VariantKey: item, random
-- suffix, bonus IDs) its cheapest buyout and how many are listed, never your
-- own auctions or your other characters'. Saved per realm and side in the
-- shared data (gearOffers), so the Upgrades view works away from the auction
-- house too, from the last scan.
--
-- For Buy next it also remembers the item keys browse results showed for gear
-- (a search by a bare item ID can miss gear: its key has an item level, and a
-- random suffix), and can browse for an item by name to find them.
local _, ns = ...
local U, Lib = ns.U, ns.Lib

local S = {}
ns.GearScan = S

local AH = C_AuctionHouse
local GetItemInfoInstant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant

local COOLDOWN = 15 * 60 -- seconds between full replicas (the game's limit)
local ROWS_PER_TICK = 400
local RETRY_AFTER = 3 -- seconds before rows still loading are read again
local MAX_PASSES = 4
local WAIT_DATA = 90 -- seconds a started scan waits for the replica

local scan -- { started (GetTime), ours, n, i, pass, missing, offers, count }
local lastAt = 0 -- GetTime() of the last replica we asked for (this session)

local function Store()
  local key = U.RealmKey()
  local all = ns.db.gearOffers
  local s = all[key]
  if type(s) ~= "table" or type(s.list) ~= "table" then
    s = { at = 0, list = {} }
    all[key] = s
  end
  return s
end

-- The offers of the last scan: { [variantKey] = { l = "item:...", p = copper, n = listed } }.
function S.Offers()
  return Store().list
end

-- When the last scan ended (time()), 0 for never.
function S.At()
  return Store().at or 0
end

-- Changes whenever the offers do (the evaluations' signature).
local stamp = 0
function S.Stamp()
  return stamp
end

function S.Count()
  local n = 0
  for _ in pairs(Store().list) do
    n = n + 1
  end
  return n
end

function S.Busy()
  return scan ~= nil
end

function S.Progress()
  if not scan then
    return nil
  end
  if not scan.n then
    return "waiting for the auction house", 0, 0
  end
  return scan.pass > 1 and "reading items" or "reading", scan.i, scan.n
end

-- Seconds until a scan may start (0: now).
function S.Wait()
  local left = COOLDOWN - (GetTime() - lastAt)
  local shared = ns.db.gearMeta.scanAt or 0
  left = math.max(left, COOLDOWN - (time() - shared))
  return math.max(0, math.floor(left))
end

local function Changed()
  stamp = stamp + 1
  ns.Fire("GEAR_OFFERS")
end

-------------------------------------------------------------------------------
-- Reading the replica
-------------------------------------------------------------------------------

-- Names that are you or your characters (their auctions are never offered).
local function OwnNames()
  local own = {}
  for name in pairs(ns.db.gearChars) do
    own[name] = true
    own[(name:match("^(%S+)")) or name] = true
  end
  local me = ns.ARLE:MyName()
  if me then
    own[me] = true
    own[(me:match("^(%S+)")) or me] = true
  end
  return own
end

local GEAR_CLASS = { [2] = true, [4] = true }

-- One row: kept when it's gear with a buyout, not ours. false = not loaded yet (read again later).
local function ReadRow(i, own)
  local okI, _, _, count, _, _, _, _, _, _, buyout, _, _, _, owner, ownerFull, _, itemID, hasAll =
    pcall(AH.GetReplicateItemInfo, i)
  if not okI then
    return true
  end
  itemID, buyout, count = Lib.Plain(itemID), Lib.Plain(buyout), Lib.Plain(count) or 1
  if not (itemID and buyout and buyout > 0) then
    return true
  end
  local _, _, _, loc, _, classID = GetItemInfoInstant(itemID)
  if not (GEAR_CLASS[classID] and loc and ns.Gear.LOC[loc]) then
    return true
  end
  owner, ownerFull = Lib.Str(owner), Lib.Str(ownerFull)
  if (owner and own[owner]) or (ownerFull and own[ownerFull]) then
    return true
  end
  local okL, link = pcall(AH.GetReplicateItemLink, i)
  link = okL and ns.Gear.ShortLink(Lib.Plain(link))
  if not link then
    return hasAll ~= false and true or false
  end
  local key = ns.Gear.VariantKey(link)
  if not key then
    return true
  end
  local unit = math.floor(buyout / math.max(1, count))
  local o = scan.offers[key]
  if not o then
    scan.offers[key] = { l = link, p = unit, n = 1 }
  else
    o.n = o.n + 1
    if unit < o.p then
      o.p, o.l = unit, link
    end
  end
  return true
end

local function Finish()
  local s = Store()
  s.list, s.at = scan.offers, time()
  local n = 0
  for _ in pairs(s.list) do
    n = n + 1
  end
  ns.Trace("gear scan: %d variants from %d rows (%s)", n, scan.n or 0, scan.ours and "ours" or "another addon's")
  if scan.ours then
    ns.Print("Gear scan done: %d pieces of gear on the auction house.", n)
  end
  scan = nil
  Changed()
end

local reader = ns.Pump(0.02, function()
  if not scan then
    return false
  end
  if not scan.n then
    if GetTime() - scan.started > WAIT_DATA then
      ns.Trace("gear scan: no replica after %ds", WAIT_DATA)
      if scan.ours then
        ns.Print("The gear scan got no answer from the auction house. Try again in a while.")
      end
      scan = nil
      Changed()
      return false
    end
    return true
  end
  if scan.resumeAt and GetTime() < scan.resumeAt then
    return true
  end
  scan.resumeAt = nil
  local own = scan.own
  local list = scan.pass == 1 and nil or scan.retry
  local stop = math.min(scan.i + ROWS_PER_TICK, list and #list or scan.n)
  while scan.i < stop do
    local row = list and list[scan.i + 1] or scan.i
    if ReadRow(row, own) == false then
      scan.missing[#scan.missing + 1] = row
    end
    scan.i = scan.i + 1
  end
  local total = list and #list or scan.n
  if scan.i >= total then
    if #scan.missing > 0 and scan.pass < MAX_PASSES then
      scan.retry, scan.missing, scan.i = scan.missing, {}, 0
      scan.pass = scan.pass + 1
      scan.resumeAt = GetTime() + RETRY_AFTER
      return true
    end
    Finish()
    return false
  end
  ns.Fire("GEAR_SCAN")
  return true
end)

local function Begin(ours)
  scan = { started = GetTime(), ours = ours, i = 0, pass = 1, missing = {}, offers = {}, own = OwnNames() }
  reader.Start()
  Changed()
end

-- The replica is there: ours (asked for), or another addon's. The game also says so again whenever the data of
-- an item in it loads (reading the rows asks for thousands), so a replica nobody asked for is only read when a new
-- one could exist at all: 15 minutes after the last one read (0.32.1: re-reading it on every item load kept the
-- scan busy for good, and Buy next waited on it).
ns.On("REPLICATE_ITEM_LIST_UPDATE", function()
  if not scan then
    if not (ns.F._active and ns.Get("upOtherScans")) or S.Wait() > 0 then
      return
    end
    Begin(false)
    ns.db.gearMeta.scanAt = time()
    lastAt = GetTime()
  end
  if scan.n then
    return -- (the game says so more than once while the list grows; read once it's done)
  end
  local ok, n = pcall(AH.GetNumReplicateItems)
  n = ok and Lib.Plain(n) or 0
  if n > 0 then
    scan.n = n
    ns.Trace("gear scan: replica of %d auctions", n)
  end
end)

-- Starts a gear scan; returns false and the reason when it can't.
function S.Start()
  if scan then
    return false, "a scan is running"
  end
  if not (AuctionHouseFrame and AuctionHouseFrame:IsShown()) then
    return false, "open the auction house first"
  end
  local wait = S.Wait()
  if wait > 0 then
    return false, ("the game allows one every 15 minutes: %s left"):format(SecondsToTime and SecondsToTime(wait) or
      (wait .. "s"))
  end
  if not pcall(AH.ReplicateItems) then
    return false, "the auction house refused"
  end
  lastAt = GetTime()
  ns.db.gearMeta.scanAt = time()
  Begin(true)
  return true
end

function S.Stop()
  scan = nil
  reader.Stop()
end

ns.On("AUCTION_HOUSE_CLOSED", function()
  if scan and not scan.n then
    scan = nil
    Changed()
  end
end)

-------------------------------------------------------------------------------
-- Item keys for Buy next
-------------------------------------------------------------------------------

local keys = {} -- itemID -> { [serial] = itemKey } (this session's browse results)

local function Serial(k)
  return ("%d:%d:%d:%d"):format(k.itemID or 0, k.itemLevel or 0, k.itemSuffix or 0, k.battlePetSpeciesID or 0)
end

local function TakeBrowse(results)
  if type(results) ~= "table" then
    return
  end
  for _, r in ipairs(results) do
    local k = type(r) == "table" and r.itemKey
    local id = type(k) == "table" and Lib.Plain(k.itemID)
    if id then
      local _, _, _, loc, _, classID = GetItemInfoInstant(id)
      if GEAR_CLASS[classID] and loc and ns.Gear.LOC[loc] then
        keys[id] = keys[id] or {}
        keys[id][Serial(k)] = k
      end
    end
  end
end

ns.On("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", function()
  local ok, results = pcall(AH.GetBrowseResults)
  if ok then
    TakeBrowse(results)
  end
end)
ns.On("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", function(_, added)
  TakeBrowse(added)
end)

-- The next item key of a shopping list line's item it hasn't searched yet (line.tried keeps them), or nil.
function S.NextKey(line)
  line.tried = line.tried or {}
  for serial, k in pairs(keys[line.id] or {}) do
    if not line.tried[serial] then
      line.tried[serial] = true
      return k
    end
  end
end

-- Whether a line's item has a key it hasn't searched yet.
function S.HasKeys(line)
  for serial in pairs(keys[line.id] or {}) do
    if not (line.tried and line.tried[serial]) then
      return true
    end
  end
  return false
end

-- Browses for an item by its name (its keys come back with the results). False when its name isn't known yet.
function S.Browse(id)
  local name = U.Item(id).name
  if not name then
    return false
  end
  local sorts = Enum and Enum.AuctionHouseSortOrder and { { sortOrder = Enum.AuctionHouseSortOrder.Price,
    reverseSort = false } } or {}
  return pcall(AH.SendBrowseQuery, { searchString = name, sorts = sorts, filters = {}, itemClassFilters = {} })
end

-- A live search said this variant is gone, or cheaper/dearer than the scan: the offer follows it.
function S.Seen(key, price)
  local o = Store().list[key]
  if not o then
    return
  end
  if price then
    o.p = price
  else
    Store().list[key] = nil
  end
  Changed()
end
