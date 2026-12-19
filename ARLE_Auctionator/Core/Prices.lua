-- Prices: one store for every view, per realm and side.
--
-- ARL sends no scan of its own (the user's choice 2026-12-19): Auctionator
-- scans, ARL reads. Where prices come from, best first:
--   1. What ARL read while the auction house was open (fresh: younger than
--      the "staleHours" setting): Auctionator's Full Scan (its default scan's
--      browse pages, or its fast scan's replica, read by Scan.lua), and any
--      other browse or item search the game answers (Auctionator's shopping
--      searches, Blizzard's own, Buy next's): lowest price and how many are
--      listed, per item.
--   2. Auctionator's last known price (API v1), when ARL's is stale or missing.
--   3. ARL's older price.
-- An item a complete Full Scan didn't see is "not listed".
--
-- Depth: a scan only says the cheapest price and how many are listed in all.
-- Buying 36 x 4 Green Fireworks costs more than 144 x the cheapest, so an
-- item's real listings (a commodity or item search: Buy next's own, Deals'
-- Check, anyone's) are kept for a while (DEPTH_FRESH) and P.Cost prices a
-- quantity along them. P.Verify asks for them, one item at a time, waiting
-- for the throttle (IsThrottledMessageSystemReady); a ticker runs only while
-- one is queued.
--
-- Saved: p[id] lowest unit price, q[id] quantity listed, t[id] when (time()),
-- miss[id] when a search found none, full = when a complete Full Scan ended,
-- at = when ARL last read prices. Entries not seen for KEEP_DAYS are dropped
-- at login, so the saved file doesn't grow for ever.
local _, ns = ...
local U, Lib = ns.U, ns.Lib

local P = {}
ns.Prices = P

local TIMEOUT = 10 -- seconds without an answer: try once more, then give up
local DEPTH_FRESH = 1200 -- seconds listings stay good
local KEEP_DAYS = 30 -- days a price not seen again is kept
local PUMP = 0.25
local PAGE = 500 -- rows in a browse answer's first page

local AH = C_AuctionHouse
local GetItemInfoInstant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant

-------------------------------------------------------------------------------
-- The store
-------------------------------------------------------------------------------

local store

function P.Store()
  local key = U.RealmKey()
  if store and store.key == key then
    return store
  end
  local all = ns.db.realms
  local s = all[key]
  if type(s) ~= "table" then
    s = {}
    all[key] = s
  end
  ns.Merge(s, { p = {}, q = {}, t = {}, miss = {}, full = 0, at = 0 })
  s.key = key
  store = s
  return s
end

local function Stale()
  return (ns.Get("staleHours") or 12) * 3600
end

-- Lowest unit price on the auction house: copper, quantity listed (nil when unknown), source ("scan", "none",
-- "auctionator", "old"), age in seconds (nil when unknown).
function P.Get(id)
  local s = P.Store()
  local now, stale = time(), Stale()
  local t = s.t[id]
  if t and now - t < stale then
    return s.p[id], s.q[id], "scan", now - t
  end
  local miss = s.miss[id]
  if (miss and now - miss < stale and (not t or miss > t)) or (s.full > 0 and now - s.full < stale and not t) then
    return nil, 0, "none", now - math.max(miss or 0, s.full)
  end
  local a = ns.Bridges.Auctionator.Price(id)
  if a then
    local days = ns.Bridges.Auctionator.Age(id)
    return a, nil, "auctionator", days and days * 86400
  end
  if t then
    return s.p[id], s.q[id], "old", now - t
  end
end

-- Just the price.
function P.Price(id)
  return (P.Get(id))
end

-------------------------------------------------------------------------------
-- Freshness: what needs today's prices (a plan, deals, crafts) asks for a scan
-- when what it reads is older than FRESH (the user's rule, 2026-12-19).
-------------------------------------------------------------------------------

P.FRESH = 3600

local asked = {} -- id -> time() an Auctionator search was asked for it (this session)

-- Seconds since the last complete Full Scan (nil: never).
function P.FullAge()
  local full = P.Store().full
  return full > 0 and time() - full or nil
end

-- Whether ARL knows this item's price (or that it isn't listed) from the last FRESH seconds: read from a scan or
-- a search, a complete Full Scan since, or an Auctionator search asked for it.
function P.IsFresh(id)
  local s, now = P.Store(), time()
  local t = math.max(s.t[id] or 0, s.miss[id] or 0, s.full, asked[id] or 0)
  return now - t < P.FRESH
end

-- The items of `ids` that aren't fresh.
function P.Stale(ids)
  local out = {}
  for _, id in ipairs(ids) do
    if not P.IsFresh(id) then
      out[#out + 1] = id
    end
  end
  return out
end

-- Asks Auctionator's search for these items (its Shopping tab: ARL reads the answers). False without it.
function P.Search(ids)
  local names, now = {}, time()
  for _, id in ipairs(ids) do
    local name = U.Item(id).name
    if name then
      names[#names + 1] = name
      asked[id] = now -- (one it doesn't find isn't listed: Buy next still searches live before it buys)
    end
  end
  if #names == 0 or not ns.Bridges.Auctionator.Search(names) then
    return false
  end
  ns.Fire("PRICES") -- (the plan's button turns back into Buy plan)
  return true
end

local function Record(s, id, price, qty, now)
  s.p[id], s.q[id], s.t[id] = price, qty, now
  ns.History.Note(id, price, qty)
end

local function Changed()
  ns.Debounce("prices", 0.4, function()
    ns.Fire("PRICES")
  end)
end

-- A whole scan read at once (Scan.lua, from a fast scan's replica): lowest[id] = copper, listed[id] = quantity.
-- `complete`: it saw every auction, so items it didn't see aren't listed.
function P.TakeScan(lowest, listed, complete)
  local s, now = P.Store(), time()
  for id, price in pairs(lowest) do
    Record(s, id, price, listed[id], now)
  end
  s.at = now
  if complete then
    s.full = now
    ns.Fire("FULLSCAN")
  end
  Changed()
end

-- A Full Scan read page by page (Auctionator's default scan) ended: what it didn't see isn't listed.
function P.ScanEnded()
  local s = P.Store()
  s.full, s.at = time(), time()
  ns.Fire("FULLSCAN")
  Changed()
end

-- Clears this realm's prices (Settings' Forget prices).
function P.Forget()
  ns.db.realms[U.RealmKey()] = nil
  store = nil
  P.ForgetSession()
end

-- Entries not seen for KEEP_DAYS go (at login: the loading screen hides it).
local function Prune()
  local s, old = P.Store(), time() - KEEP_DAYS * 86400
  for id, t in pairs(s.t) do
    if t < old then
      s.p[id], s.q[id], s.t[id] = nil, nil, nil
    end
  end
  for id, t in pairs(s.miss) do
    if t < old then
      s.miss[id] = nil
    end
  end
  -- (prices kept without a time: from before times were kept, or half-written)
  for id in pairs(s.p) do
    if not s.t[id] then
      s.p[id], s.q[id] = nil, nil
    end
  end
end
ns.Listen("LOGIN", function()
  ns.Call(Prune)
end)

-------------------------------------------------------------------------------
-- Gear's item keys: this session's, from browse results. A piece of gear's key
-- has its item level and random suffix in it, so a search by a bare item ID
-- (C_AuctionHouse.MakeItemKey) can miss it. Only gear is kept: anything else
-- is found by its bare key.
-------------------------------------------------------------------------------

local GEAR_CLASS = { [2] = true, [4] = true }
local keys = {} -- itemID -> { [serial] = itemKey }
local variants = {} -- itemID -> true: seen with a random suffix ("of the Bear")

local function Serial(k)
  return ("%d:%d:%d:%d"):format(k.itemID or 0, k.itemLevel or 0, k.itemSuffix or 0, k.battlePetSpeciesID or 0)
end

local function IsGear(id)
  local _, _, _, loc, _, classID = GetItemInfoInstant(id)
  return GEAR_CLASS[classID] and loc and loc ~= "" and loc ~= "INVTYPE_NON_EQUIP_IGNORE" or false
end
P.IsGear = IsGear

local function KeepKey(id, key)
  local list = keys[id]
  if not list then
    if not IsGear(id) then
      return
    end
    list = {}
    keys[id] = list
  end
  list[Serial(key)] = key
end

-- The key a search for an item uses: a gear key browse results showed, else its bare key.
function P.Key(id)
  local list = keys[id]
  if list then
    local _, k = next(list)
    if k then
      return k
    end
  end
  return AH.MakeItemKey(id)
end

-- The next item key of a shopping list line's item it hasn't searched yet (line.tried keeps them), or nil.
function P.NextKey(line)
  line.tried = line.tried or {}
  for serial, k in pairs(keys[line.id] or {}) do
    if not line.tried[serial] then
      line.tried[serial] = true
      return k
    end
  end
end

-- Whether a line's item has a key it hasn't searched yet.
function P.HasKeys(line)
  for serial in pairs(keys[line.id] or {}) do
    if not (line.tried and line.tried[serial]) then
      return true
    end
  end
  return false
end

-- Items seen in this session's browses in more than one version with a suffix: their lowest price is whichever
-- version is cheapest, so Deals doesn't compare it with a usual price.
function P.Variant(id)
  return variants[id] == true
end

-------------------------------------------------------------------------------
-- Depth: the real listings of an item, cheapest first.
-------------------------------------------------------------------------------

local ladders = {} -- id -> { at = GetTime(), n = total listed (not ours), [i] = { unit, qty } }

function P.Ladder(id)
  local l = ladders[id]
  if l and GetTime() - l.at < DEPTH_FRESH then
    return l
  end
end

-- What `n` of an item costs on the auction house: total copper, whether the listings cover all n, the dearest
-- unit price paid. With listings read the quantity is priced along them; past what is listed the rest is priced
-- at the dearest listing. Without, n x the lowest price. nil when no price is known.
function P.Cost(id, n)
  if n <= 0 then
    return 0, true, 0
  end
  local l = P.Ladder(id)
  if l and #l > 0 then
    local left, total, top = n, 0, 0
    for i = 1, #l do
      local step = l[i]
      local take = math.min(left, step[2])
      total, left, top = total + take * step[1], left - take, step[1]
      if left <= 0 then
        return total, true, top
      end
    end
    return total + left * top, false, top
  end
  local p, q = P.Get(id)
  if not p then
    return nil
  end
  return p * n, q == nil or q >= n, p
end

-- This session's keys and listings (the auction house closed for good: Forget, or the feature went off).
function P.ForgetSession()
  wipe(ladders)
  wipe(keys)
  wipe(variants)
end

-- Listings past their freshness are dropped when the auction house closes.
local function SweepLadders()
  local now = GetTime()
  for id, l in pairs(ladders) do
    if now - l.at >= DEPTH_FRESH then
      ladders[id] = nil
    end
  end
end

-------------------------------------------------------------------------------
-- Verify: an item's listings asked for, one search at a time
-------------------------------------------------------------------------------

local queue, cur = {}, nil -- ids; cur = { id, tries, sentAt }
local retry = {} -- id -> tries so far, for one queued again
local pump

local function Open()
  return AuctionHouseFrame and AuctionHouseFrame:IsShown() and AH ~= nil
end

local function Ready()
  local ok, ready = pcall(AH.IsThrottledMessageSystemReady)
  return not ok or ready ~= false
end

local SORTS
local function PriceSorts()
  if not SORTS then
    local e = Enum and Enum.AuctionHouseSortOrder
    SORTS = e and { { sortOrder = e.Price, reverseSort = false } } or {}
  end
  return SORTS
end
P.PriceSorts = PriceSorts

local function Status()
  ns.Fire("SCAN")
end

-- How many items are waiting for their listings (0: none).
function P.Busy()
  return (cur and 1 or 0) + #queue
end

local function Done(id, failed)
  if not cur or cur.id ~= id then
    return
  end
  if failed and cur.tries < 2 then
    retry[id] = cur.tries
    queue[#queue + 1] = id -- (once more, at the back)
  end
  cur = nil
  Changed()
  Status()
end

local function Step()
  if not Open() then
    -- (the auction house closed: what's queued waits for the next visit)
    if cur then
      table.insert(queue, 1, cur.id)
      cur = nil
    end
    Status()
    return false
  end
  if cur then
    if GetTime() - cur.sentAt > TIMEOUT then
      Done(cur.id, true)
    end
    return true
  end
  if #queue == 0 then
    return false
  end
  if Ready() then
    local id = table.remove(queue, 1)
    local tries = (retry[id] or 0) + 1
    retry[id] = nil
    if pcall(AH.SendSearchQuery, P.Key(id), PriceSorts(), true) then
      cur = { id = id, tries = tries, sentAt = GetTime() }
    end
  end
  return true
end
pump = ns.Pump(PUMP, Step)

-- Reads the listings of these items (one search each, skipping those read lately). Returns how many were queued.
function P.Verify(ids, force)
  if not Open() then
    return 0
  end
  local n, queued = 0, {}
  for _, id in ipairs(queue) do
    queued[id] = true
  end
  for _, id in ipairs(ids) do
    if id and not queued[id] and (force or not P.Ladder(id)) and not (cur and cur.id == id) then
      if force then
        ladders[id] = nil
      end
      queue[#queue + 1] = id
      queued[id] = true
      n = n + 1
    end
  end
  if n > 0 then
    pump.Start()
    Status()
  end
  return n
end

function P.Stop()
  wipe(queue)
  wipe(retry)
  cur = nil
  pump.Stop()
  Status()
end

-------------------------------------------------------------------------------
-- Answers (anyone's)
-------------------------------------------------------------------------------

-- One browse answer: each row's lowest price and quantity, its key when it's gear. One item can come in several
-- rows (item level, suffix), on any of its pages: the cheapest of the answer counts.
local seenNow = {} -- id -> true: already recorded from this answer (its pages included)
local function TakeBrowse(results)
  if type(results) ~= "table" or #results == 0 then
    return
  end
  local s, now = P.Store(), time()
  for _, r in ipairs(results) do
    local key = type(r) == "table" and r.itemKey
    local id = type(key) == "table" and Lib.Plain(key.itemID)
    local price = id and Lib.Plain(r.minPrice)
    if price and price > 0 then
      KeepKey(id, key)
      if (Lib.Plain(key.itemSuffix) or 0) ~= 0 then
        variants[id] = true
      end
      if not (seenNow[id] and s.p[id] and s.p[id] <= price) then
        Record(s, id, price, Lib.Plain(r.totalQuantity), now)
      end
      seenNow[id] = true
    end
  end
  s.at = now
  Changed()
end

-- (UPDATED is a new answer: its first page; ADDED is the next page of it: the new rows only. UPDATED also fires
-- when an item search refreshes one row of a long answer already read, with every row of it again: an answer
-- longer than a page isn't read twice, as Auctionator judges it too.)
ns.On("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", function()
  local ok, results = pcall(AH.GetBrowseResults)
  if ok and type(results) == "table" and #results <= PAGE then
    wipe(seenNow)
    TakeBrowse(results)
  end
end)
ns.On("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", function(_, added)
  TakeBrowse(added)
end)

-- A search result that's yours or your account's (another character of yours), as the game's own buy frames
-- judge it: one seller, and it's you or your account; or two, you and your account. Buying from your alt pays
-- the cut for nothing, so ARL never counts or buys these.
function P.Owned(r)
  local owners = Lib.Plain(r.totalNumberOfOwners) or (type(r.owners) == "table" and #r.owners) or 1
  local own, account = Lib.Plain(r.containsOwnerItem) == true, Lib.Plain(r.containsAccountItem) == true
  if owners <= 1 then
    return own or account
  end
  return owners == 2 and own and account
end

local function ByUnit(a, b)
  return a[1] < b[1]
end

-- An item's listings, from a commodity or an item search.
local function SetLadder(id, ladder)
  table.sort(ladder, ByUnit)
  local total = 0
  for i = 1, #ladder do
    total = total + ladder[i][2]
  end
  ladder.at, ladder.n = GetTime(), total
  ladders[id] = ladder
  local s = P.Store()
  if ladder[1] then
    Record(s, id, ladder[1][1], total, time())
  else
    -- (none left, or only yours: not listed, even if a browse a minute ago said otherwise)
    s.miss[id], s.t[id] = time(), nil
  end
  Done(id)
  Changed()
end

ns.On("COMMODITY_SEARCH_RESULTS_UPDATED", function(_, id)
  id = Lib.Plain(id)
  if not id then
    return
  end
  local ladder = {}
  local ok, n = pcall(AH.GetNumCommoditySearchResults, id)
  for i = 1, (ok and Lib.Plain(n) or 0) do
    local okR, r = pcall(AH.GetCommoditySearchResultInfo, id, i)
    if okR and type(r) == "table" and not P.Owned(r) then
      local qty = (Lib.Plain(r.quantity) or 0) - (Lib.Plain(r.numOwnerItems) or 0)
      local unit = Lib.Plain(r.unitPrice)
      if qty > 0 and unit then
        ladder[#ladder + 1] = { unit, qty }
      end
    end
  end
  SetLadder(id, ladder)
end)

ns.On("ITEM_SEARCH_RESULTS_UPDATED", function(_, itemKey)
  local id = type(itemKey) == "table" and Lib.Plain(itemKey.itemID)
  if not id then
    return
  end
  local ladder = {}
  local ok, n = pcall(AH.GetNumItemSearchResults, itemKey)
  for i = 1, (ok and Lib.Plain(n) or 0) do
    local okR, r = pcall(AH.GetItemSearchResultInfo, itemKey, i)
    if okR and type(r) == "table" and not P.Owned(r) then
      local qty, buyout = Lib.Plain(r.quantity) or 1, Lib.Plain(r.buyoutAmount)
      if buyout and qty > 0 then
        ladder[#ladder + 1] = { buyout / qty, qty }
      end
    end
  end
  SetLadder(id, ladder)
end)

ns.On("AUCTION_HOUSE_CLOSED", function()
  SweepLadders()
  if cur or #queue > 0 then
    Step()
  end
end)

ns.On("AUCTION_HOUSE_SHOW", function()
  if #queue > 0 or cur then
    pump.Start()
  end
end)

-- Auctionator's prices changed (its own scan): views repaint.
ns.Listen("LOGIN", function()
  ns.Bridges.Auctionator.OnUpdate(function()
    Changed()
  end)
end)

-------------------------------------------------------------------------------
-- How a price reads in a tooltip
-------------------------------------------------------------------------------

function P.SourceText(id)
  local _, q, src, age = P.Get(id)
  if src == "scan" then
    return ("ARL %s ago%s"):format(U.Ago(age), q and (", " .. q .. " listed") or "")
  elseif src == "none" then
    return ("not listed (seen %s ago)"):format(U.Ago(age))
  elseif src == "auctionator" then
    return ("Auctionator%s"):format(age and (", " .. U.Ago(age) .. " ago") or "")
  elseif src == "old" then
    return ("ARL, old (%s ago)"):format(U.Ago(age))
  end
  return "no price"
end
