-- Prices: one store for every view, per realm and side.
--
-- Where prices come from, best first:
--   1. ARL's own searches (fresh: younger than the "staleHours" setting):
--      * Refresh: only the items the open view needs, by item key in batches
--        (C_AuctionHouse.SearchForItemKeys), a few seconds for a whole view;
--      * Full scan: every auction (an empty browse, paged), for Professions;
--      * passive: any browse or item search the game answers while the
--        auction house is open (Blizzard's own searches, Auctionator's, a
--        Full Scan of Auctionator's) is read too, at no cost.
--   2. Auctionator's last known price (API v1), when ARL's is stale or missing.
--   3. ARL's older price.
-- An item a fresh Refresh (or a complete Full scan) didn't find is "not listed".
--
-- Depth: a browse only says the cheapest price and how many are listed in all.
-- Buying 36 x 4 Green Fireworks costs more than 144 x the cheapest, so the
-- views' Verify asks the real listings (SendSearchQuery, one item each) of the
-- items a plan buys and prices the quantity along them (P.Cost). Listings are
-- kept for the session (DEPTH_FRESH).
--
-- Every server request waits for the throttle (IsThrottledMessageSystemReady)
-- and goes one at a time; a ticker runs only while there is work queued.
local _, ns = ...
local U = ns.U

local P = {}
ns.Prices = P

local KEY_BATCH = 40 -- item keys per SearchForItemKeys
local TIMEOUT = 10 -- seconds without an answer: try once more, then give up
local DEPTH_FRESH = 1200 -- seconds listings read by Verify stay good
local PUMP = 0.25

local AH = C_AuctionHouse

-------------------------------------------------------------------------------
-- The store: parallel tables keep the saved file small.
--   p[id] lowest unit price, q[id] quantity listed, t[id] when (time()),
--   miss[id] when a search found none, full = when a complete Full scan ended.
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

-- When ARL last asked about this item (a search or a scan), or nil.
function P.Checked(id)
  local s = P.Store()
  local t = math.max(s.t[id] or 0, s.miss[id] or 0)
  return t > 0 and t or nil
end

-- The item key each item came with in a browse (gear has an item level in it, and a search by a bare item id
-- can miss it); the session's only.
local keys = {}
local ladders = {} -- id -> { at = GetTime(), n = total listed (not ours), [i] = { unit, qty } }
function P.Key(id)
  return keys[id] or AH.MakeItemKey(id)
end

local function Record(id, price, qty, now)
  local s = P.Store()
  s.p[id], s.q[id], s.t[id] = price, qty, now
  ns.History.Note(id, price, qty)
end

-- Clears this realm's prices (Settings' Forget prices).
function P.Forget()
  ns.db.realms[U.RealmKey()] = nil
  store = nil
  wipe(ladders)
end

-- Items seen in this session's browses in more than one version with a suffix ("of the Bear"): their lowest
-- price is whichever version is cheapest, so Deals doesn't compare it with a usual price.
local variants = {}
function P.Variant(id)
  return variants[id] == true
end

local function Changed()
  ns.Debounce("prices", 0.4, function()
    ns.Fire("PRICES")
  end)
end

-------------------------------------------------------------------------------
-- Depth: the real listings of an item, cheapest first.
-------------------------------------------------------------------------------

function P.Ladder(id)
  local l = ladders[id]
  if l and GetTime() - l.at < DEPTH_FRESH then
    return l
  end
end

-- What `n` of an item costs on the auction house: total copper, whether the listings cover all n, the dearest
-- unit price paid. With listings read (Verify) the quantity is priced along them; past what is listed the
-- rest is priced at the dearest listing. Without, n x the lowest price. nil when no price is known.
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

-------------------------------------------------------------------------------
-- The queue: { kind = "keys" | "full" | "depth", ids, want, tries, sentAt, more }
-------------------------------------------------------------------------------

local queue, cur = {}, nil
local progress = { done = 0, total = 0, label = nil } -- for the status line
P.progress = progress
local pump

local function Open()
  return AuctionHouseFrame and AuctionHouseFrame:IsShown() and AH ~= nil
end

local function Ready()
  local ok, ready = pcall(AH.IsThrottledMessageSystemReady)
  return not ok or ready ~= false
end

local function PriceSorts()
  local e = Enum and Enum.AuctionHouseSortOrder
  return e and { { sortOrder = e.Price, reverseSort = false } } or {}
end

local function Status()
  ns.Fire("SCAN", P.Busy())
end

-- Is ARL waiting on the server? (and what for: "Refresh", "Full scan", "Verify")
function P.Busy()
  if cur or #queue > 0 then
    return progress.label or "Searching"
  end
end

local function Finish(job, failed)
  if job ~= cur then
    return
  end
  cur = nil
  if failed and job.tries < 2 then
    queue[#queue + 1] = job -- once more, at the back
  else
    if not failed and job.kind == "keys" then
      local s, now = P.Store(), time()
      for id in pairs(job.want) do
        if not job.found[id] then
          s.miss[id] = now
        end
      end
    elseif not failed and job.kind == "full" then
      P.Store().full = time()
      ns.Fire("FULLSCAN")
    end
    progress.done = progress.done + (job.kind == "keys" and #job.ids or 1)
    if job.kind ~= "depth" then
      P.Store().at = time()
    end
  end
  if #queue == 0 then
    progress.total, progress.done, progress.label = 0, 0, nil
  end
  Changed()
  Status()
end

local function Send(job)
  job.tries = (job.tries or 0) + 1
  job.found = {}
  local ok
  if job.kind == "keys" then
    local keys = {}
    for _, id in ipairs(job.ids) do
      keys[#keys + 1] = AH.MakeItemKey(id)
    end
    ok = pcall(AH.SearchForItemKeys, keys, PriceSorts())
  elseif job.kind == "full" then
    ok = pcall(AH.SendBrowseQuery, { searchString = "", sorts = PriceSorts(), filters = {}, itemClassFilters = {} })
  else
    ok = pcall(AH.SendSearchQuery, P.Key(job.ids[1]), PriceSorts(), true)
  end
  if not ok then
    return false
  end
  job.sentAt = GetTime()
  cur = job
  return true
end

local function Step()
  if not Open() then
    -- (the auction house closed: what's queued waits for the next visit)
    if cur then
      table.insert(queue, 1, cur)
      cur.tries = (cur.tries or 1) - 1
      cur = nil
    end
    Status()
    return false
  end
  if cur then
    if cur.more and Ready() then
      cur.more = false
      cur.sentAt = GetTime()
      pcall(AH.RequestMoreBrowseResults)
    elseif GetTime() - cur.sentAt > (cur.kind == "full" and 30 or TIMEOUT) then
      Finish(cur, cur.kind ~= "full") -- (a Full scan keeps what it read)
    end
    return true
  end
  if #queue == 0 then
    return false
  end
  if Ready() then
    local job = table.remove(queue, 1)
    if not Send(job) then
      Finish(job, true)
    end
  end
  return true
end

pump = ns.Pump(PUMP, Step)

local function Enqueue(job)
  queue[#queue + 1] = job
  progress.total = progress.total + (job.kind == "keys" and #job.ids or 1)
  pump.Start()
  Status()
end

local function Dedupe(ids)
  local out, seen = {}, {}
  for _, id in ipairs(ids) do
    if id and not seen[id] then
      seen[id] = true
      out[#out + 1] = id
    end
  end
  return out
end

-- Prices these items (the open view's). Returns how many were queued.
function P.Refresh(ids, label)
  ids = Dedupe(ids)
  if #ids == 0 or not Open() then
    return 0
  end
  progress.label = label or "Refresh"
  for i = 1, #ids, KEY_BATCH do
    local batch, want = {}, {}
    for j = i, math.min(#ids, i + KEY_BATCH - 1) do
      batch[#batch + 1] = ids[j]
      want[ids[j]] = true
    end
    Enqueue({ kind = "keys", ids = batch, want = want })
  end
  return #ids
end

-- Every auction, paged.
function P.FullScan()
  if not Open() or cur and cur.kind == "full" then
    return false
  end
  progress.label = "Full scan"
  Enqueue({ kind = "full", ids = {}, want = {} })
  return true
end

-- Reads the listings of these items (one search each).
function P.Verify(ids)
  ids = Dedupe(ids)
  if not Open() then
    return 0
  end
  progress.label = "Verify"
  local n = 0
  for _, id in ipairs(ids) do
    if not P.Ladder(id) then
      Enqueue({ kind = "depth", ids = { id }, want = { [id] = true } })
      n = n + 1
    end
  end
  return n
end

function P.Stop()
  wipe(queue)
  cur = nil
  progress.total, progress.done, progress.label = 0, 0, nil
  pump.Stop()
  Status()
end

-------------------------------------------------------------------------------
-- Answers (ours and anyone's)
-------------------------------------------------------------------------------

local function TakeBrowse(results)
  if type(results) ~= "table" then
    return 0
  end
  local now, n, job = time(), 0, cur
  for _, r in ipairs(results) do
    local key = r.itemKey
    local id = key and U.Plain(key.itemID)
    local price = U.Plain(r.minPrice)
    if id and price and price > 0 then
      local s = P.Store()
      if not (keys[id] and job and job.found[id]) then
        keys[id] = key
      end
      if (U.Plain(key.itemSuffix) or 0) ~= 0 then
        variants[id] = true
      end
      -- (one item can come in several rows, by item level or suffix: keep the cheapest of this answer)
      if not (job and job.found[id] and s.p[id] and s.p[id] <= price) then
        Record(id, price, U.Plain(r.totalQuantity), now)
      end
      if job then
        job.found[id] = true
        if job.want[id] then
          n = n + 1
        end
      end
    end
  end
  return n
end

local function OnBrowse(event, added)
  local results = event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" and added or select(2, pcall(AH.GetBrowseResults))
  local wanted = TakeBrowse(results)
  Changed()
  local job = cur
  if not job or job.kind == "depth" then
    return
  end
  -- (an answer to someone else's search while ours waits: not ours, keep waiting)
  if job.kind == "keys" and wanted == 0 and type(results) == "table" and #results > 0 then
    return
  end
  local okFull, full = pcall(AH.HasFullBrowseResults)
  if okFull and full == false then
    job.more, job.sentAt = true, GetTime()
    if job.kind == "full" then
      progress.done = progress.done + 1
      progress.total = progress.total + 1
      Status()
    end
  else
    Finish(job)
  end
end

ns.On("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", function(e)
  OnBrowse(e)
end)
ns.On("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", function(e, added)
  OnBrowse(e, added)
end)
ns.On("AUCTION_HOUSE_BROWSE_FAILURE", function()
  if cur and cur.kind ~= "depth" then
    Finish(cur, true)
  end
end)

-- A search result that's yours or your account's (another character of yours), as the game's own buy frames
-- judge it: one seller, and it's you or your account; or two, you and your account. Buying from your alt pays
-- the cut for nothing, so ARL never counts or buys these.
function P.Owned(r)
  local owners = U.Plain(r.totalNumberOfOwners) or (type(r.owners) == "table" and #r.owners) or 1
  local own, account = U.Plain(r.containsOwnerItem) == true, U.Plain(r.containsAccountItem) == true
  if owners <= 1 then
    return own or account
  end
  return owners == 2 and own and account
end

-- An item's listings, from a commodity or an item search (ours or anyone's).
local function SetLadder(id, ladder)
  table.sort(ladder, function(a, b)
    return a[1] < b[1]
  end)
  local total = 0
  for i = 1, #ladder do
    total = total + ladder[i][2]
  end
  ladder.at, ladder.n = GetTime(), total
  ladders[id] = ladder
  if ladder[1] then
    Record(id, ladder[1][1], total, time())
  else
    -- (none left, or only yours: not listed, even if a browse a minute ago said otherwise)
    local st = P.Store()
    st.miss[id], st.t[id] = time(), nil
  end
  if cur and cur.kind == "depth" and cur.ids[1] == id then
    Finish(cur)
  end
  Changed()
end

ns.On("COMMODITY_SEARCH_RESULTS_UPDATED", function(_, id)
  if not id then
    return
  end
  local ladder = {}
  local ok, n = pcall(AH.GetNumCommoditySearchResults, id)
  for i = 1, (ok and n or 0) do
    local okR, r = pcall(AH.GetCommoditySearchResultInfo, id, i)
    if okR and type(r) == "table" and not P.Owned(r) then
      local qty = (U.Plain(r.quantity) or 0) - (U.Plain(r.numOwnerItems) or 0)
      local unit = U.Plain(r.unitPrice)
      if qty > 0 and unit then
        ladder[#ladder + 1] = { unit, qty }
      end
    end
  end
  SetLadder(id, ladder)
end)

ns.On("ITEM_SEARCH_RESULTS_UPDATED", function(_, itemKey)
  local id = type(itemKey) == "table" and U.Plain(itemKey.itemID)
  if not id then
    return
  end
  local ladder = {}
  local ok, n = pcall(AH.GetNumItemSearchResults, itemKey)
  for i = 1, (ok and n or 0) do
    local okR, r = pcall(AH.GetItemSearchResultInfo, itemKey, i)
    if okR and type(r) == "table" and not P.Owned(r) then
      local qty, buyout = U.Plain(r.quantity) or 1, U.Plain(r.buyoutAmount)
      if buyout and qty > 0 then
        ladder[#ladder + 1] = { buyout / qty, qty }
      end
    end
  end
  SetLadder(id, ladder)
end)

ns.On("AUCTION_HOUSE_CLOSED", function()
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
  local p, q, src, age = P.Get(id)
  if src == "scan" then
    return ("ARL %s ago%s"):format(U.Ago(age), q and (", " .. q .. " listed") or "")
  elseif src == "none" then
    return ("not listed (searched %s ago)"):format(U.Ago(age))
  elseif src == "auctionator" then
    return ("Auctionator%s"):format(age and (", " .. U.Ago(age) .. " ago") or "")
  elseif src == "old" then
    return ("ARL, old (%s ago)"):format(U.Ago(age))
  end
  return "no price"
end

ns.Command("scan", "full scan of the auction house (open it first)", function()
  if P.FullScan() then
    ns.Print("full scan started.")
  else
    ns.Print("open the auction house first.")
  end
end)
