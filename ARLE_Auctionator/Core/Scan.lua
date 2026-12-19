-- Scan: Auctionator's Full Scan, and reading what it brings back.
--
-- ARL sends no scan of its own (the user's choice 2026-12-19; Auctionator is
-- a hard dependency of the pack). S.Start presses Auctionator's Full Scan
-- button (ARLE.Bridge.Auctionator.StartFullScan: its API v1 can't start one),
-- and a press of that button by the player counts the same (hooked).
-- Auctionator then scans in its own mode:
--   * its default scan reads the auction house in browse pages. Prices reads
--     every page as it comes (it reads any browse); once the last page is in,
--     the scan is complete;
--   * its fast scan (Auctionator's Options > Advanced, "Use alternate slower
--     scan mode by default": the game's replica, C_AuctionHouse.ReplicateItems,
--     every auction with its item link, once per 15 minutes) is read here, a
--     slice of rows a tick: each item's lowest price and quantity for Prices,
--     and for the Upgrades view each piece of gear's variant (Gear.VariantKey:
--     item, random suffix, bonus IDs) with its cheapest buyout. Never your
--     auctions or your other characters'. A gear row whose item the client
--     doesn't have yet is read again after a moment.
-- Only the fast scan has item links, so gear offers come from it alone. They
-- are saved per realm and side (gearOffers): the Upgrades view works away
-- from the auction house too, from the last fast scan.
local _, ns = ...
local U, Lib = ns.U, ns.Lib

local S = {}
ns.Scan = S

local AH = C_AuctionHouse
local GetItemInfoInstant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant

local REPLICA_EVERY = 15 * 60 -- seconds between replicas (the game's limit)
local ROWS_PER_TICK = 500
local RETRY_AFTER = 3 -- seconds before gear rows still loading are read again
local MAX_PASSES = 4
local WAIT_START = 30 -- seconds a pressed scan waits for its first page or replica
local WAIT_PAGE = 30 -- seconds without a new page: the scan stopped
local WAIT_REPLICA = 90 -- seconds a fast scan waits for the replica

-- run = { at (GetTime of the press), ours, fast, pages, rows, last (GetTime of the last page),
--         replica = { n, i, pass, missing, retry, resumeAt, lowest, listed, offers, own } }
local run
local lastReplica -- GetTime() of the last replica read (this session), nil for none

local function InAH()
  return AuctionHouseFrame and AuctionHouseFrame:IsShown()
end

-------------------------------------------------------------------------------
-- Gear offers (from the last fast scan)
-------------------------------------------------------------------------------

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

-- The offers of the last fast scan: { [variantKey] = { l = "item:...", p = copper, n = listed } }.
function S.Offers()
  return Store().list
end

-- When the last fast scan ended (time()), 0 for never.
function S.At()
  return Store().at or 0
end

-- Changes whenever the offers do (the evaluations' signature).
local stamp = 0
function S.Stamp()
  return stamp
end

local count
function S.Count()
  if not count then
    count = 0
    for _ in pairs(Store().list) do
      count = count + 1
    end
  end
  return count
end

local function OffersChanged()
  stamp, count = stamp + 1, nil
  ns.Fire("GEAR_OFFERS")
end

-- A live search said this variant is gone, or cheaper / dearer than the scan: the offer follows it.
function S.Seen(key, price)
  local list = Store().list
  if not list[key] then
    return
  end
  if price then
    list[key].p = price
  else
    list[key] = nil
  end
  OffersChanged()
end

-------------------------------------------------------------------------------
-- State
-------------------------------------------------------------------------------

function S.Busy()
  return run ~= nil
end

-- What it's doing: text, done, total (nil when idle).
function S.Progress()
  if not run then
    return nil
  end
  local r = run.replica
  if r and r.n then
    return r.pass > 1 and "reading gear" or "reading", r.i, r.n
  end
  if run.pages > 0 then
    return "reading pages", run.pages, 0
  end
  return "waiting for Auctionator", 0, 0
end

-- Seconds until Auctionator's fast scan may run again (0: now).
function S.Wait()
  local left = lastReplica and REPLICA_EVERY - (GetTime() - lastReplica) or 0
  left = math.max(left, REPLICA_EVERY - (time() - (ns.db.gearMeta.scanAt or 0)))
  return math.max(0, math.floor(left))
end

-- Whether Auctionator's Full Scan is its default one (no item links: no gear for Upgrades). nil when unknown.
function S.NeedsFast()
  return ns.Bridges.Auctionator.FastScan() == false
end

local statusAt = 0
-- The scan's progress changed: views repaint (at most four times a second while it reads).
local function Status(now)
  if now ~= true and GetTime() - statusAt < 0.25 then
    return
  end
  statusAt = GetTime()
  ns.Fire("SCAN")
end

local pump
local TakeReplica -- (below: the replica's reader)

local function Begin(ours)
  run = { at = GetTime(), ours = ours, fast = ns.Bridges.Auctionator.FastScan(), pages = 0, rows = 0 }
  ns.Trace("scan: Auctionator's Full Scan pressed (%s, %s scan)", ours and "by ARL" or "by you",
    run.fast and "fast" or run.fast == false and "default" or "unknown")
  pump.Start()
  Status(true)
end

local function Finish(complete, why)
  local r = run
  run = nil
  if not r then
    return
  end
  local rep = r.replica
  if rep and rep.n then
    TakeReplica(rep, complete)
  elseif complete then
    ns.Prices.ScanEnded()
  end
  ns.Trace("scan: ended (%s): %d pages, %d rows%s", why or "done", r.pages, r.rows,
    rep and rep.n and (", replica of " .. rep.n) or "")
  if r.ours then
    if complete then
      ns.Print("Auctionator's scan read: %s.", rep and rep.n and ("%s auctions, %s"):format(
        BreakUpLargeNumbers(rep.n), U.Plural(S.Count(), "piece of gear", "pieces of gear"))
        or U.Plural(r.rows, "item"))
    elseif why then
      ns.Print("%s", why)
    end
  end
  Status(true)
end

-------------------------------------------------------------------------------
-- The default scan: browse pages (Prices reads their prices)
-------------------------------------------------------------------------------

local function Page(rows)
  if not run or (run.replica and run.replica.n) or run.fast then
    return
  end
  run.pages, run.rows, run.last = run.pages + 1, run.rows + rows, GetTime()
  local ok, full = pcall(AH.HasFullBrowseResults)
  if ok and full == true then
    Finish(true, nil)
  else
    Status()
  end
end

ns.On("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", function()
  local ok, results = pcall(AH.GetBrowseResults)
  if ok and type(results) == "table" and #results <= 500 then -- (a long answer refreshed: not a new page)
    Page(#results)
  end
end)
ns.On("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", function(_, added)
  Page(type(added) == "table" and #added or 0)
end)

-------------------------------------------------------------------------------
-- The fast scan: the replica, read here
-------------------------------------------------------------------------------

-- Names that are you or your characters (their auctions are never counted).
local function OwnNames()
  local own = {}
  local function add(name)
    own[name] = true
    own[(name:match("^(%S+)")) or name] = true
  end
  for name in pairs(ns.db.gearChars) do
    add(name)
  end
  local me = ns.ARLE:MyName()
  if me then
    add(me)
  end
  return own
end

local GEAR_CLASS = { [2] = true, [4] = true }

-- One row. Its price counts once (pass 1); gear also needs its link. false = gear not loaded yet (read again).
local function ReadRow(rep, i, priced)
  local okI, _, _, qty, _, _, _, _, _, _, buyout, _, _, _, owner, ownerFull, _, itemID, hasAll =
    pcall(AH.GetReplicateItemInfo, i)
  if not okI then
    return true
  end
  itemID, buyout, qty = Lib.Plain(itemID), Lib.Plain(buyout), Lib.Plain(qty) or 1
  if not (itemID and buyout and buyout > 0 and qty > 0) then
    return true -- (bid only, or a glitched row)
  end
  owner, ownerFull = Lib.Str(owner), Lib.Str(ownerFull)
  if (owner and rep.own[owner]) or (ownerFull and rep.own[ownerFull]) then
    return true
  end
  local unit = math.floor(buyout / qty)
  if not priced then
    local low = rep.lowest[itemID]
    if not low or unit < low then
      rep.lowest[itemID] = unit
    end
    rep.listed[itemID] = (rep.listed[itemID] or 0) + qty
  end
  local _, _, _, loc, _, classID = GetItemInfoInstant(itemID)
  if not (GEAR_CLASS[classID] and loc and ns.Gear.LOC[loc]) then
    return true
  end
  local okL, link = pcall(AH.GetReplicateItemLink, i)
  link = okL and ns.Gear.ShortLink(Lib.Plain(link))
  if not link then
    return hasAll ~= false -- (false: its item isn't loaded yet, read it again)
  end
  local key = ns.Gear.VariantKey(link)
  if not key then
    return true
  end
  local o = rep.offers[key]
  if not o then
    rep.offers[key] = { l = link, p = unit, n = 1 }
  else
    o.n = o.n + 1
    if unit < o.p then
      o.p, o.l = unit, link
    end
  end
  return true
end

function TakeReplica(rep, complete)
  ns.Prices.TakeScan(rep.lowest, rep.listed, complete)
  if complete then
    local s = Store()
    s.list, s.at = rep.offers, time()
    ns.Fire("GEAR_SCANNED")
    OffersChanged()
  end
end

-- The replica is there. The game also says so again whenever the data of an item in it loads (reading the rows
-- asks for thousands), so one is read only when a new one can exist: REPLICA_EVERY after the last one read
-- (0.32.1: re-reading it on every item load kept the gear scan busy for good).
ns.On("REPLICATE_ITEM_LIST_UPDATE", function()
  if run and run.replica then
    return -- (being read)
  end
  if S.Wait() > 0 then
    return
  end
  local ok, n = pcall(AH.GetNumReplicateItems)
  n = ok and Lib.Plain(n) or 0
  if n <= 0 then
    return
  end
  if not run then
    Begin(false) -- (Auctionator's autoscan, or its button pressed before ARL could see it)
  end
  run.replica = { n = n, i = 0, pass = 1, missing = {}, lowest = {}, listed = {}, offers = {}, own = OwnNames() }
  lastReplica = GetTime()
  ns.db.gearMeta.scanAt = time()
  ns.Trace("scan: replica of %d auctions", n)
  pump.Start()
  Status()
end)

-- The reader and the waits: one ticker while a scan runs.
pump = ns.Pump(0.02, function()
  local r = run
  if not r then
    return false
  end
  local rep, now = r.replica, GetTime()
  if not (rep and rep.n) then
    if r.pages == 0 and now - r.at > (r.fast and WAIT_REPLICA or WAIT_START) then
      Finish(false, "Auctionator didn't start a scan (it says why in chat).")
      return false
    elseif r.pages > 0 and now - (r.last or r.at) > WAIT_PAGE then
      Finish(false, "Auctionator's scan stopped before the last page: the prices read so far are kept.")
      return false
    end
    return true
  end
  if rep.resumeAt and now < rep.resumeAt then
    return true
  end
  rep.resumeAt = nil
  local list = rep.pass > 1 and rep.retry or nil
  local total = list and #list or rep.n
  local stop = math.min(rep.i + ROWS_PER_TICK, total)
  while rep.i < stop do
    local row = list and list[rep.i + 1] or rep.i
    if ReadRow(rep, row, rep.pass > 1) == false then
      rep.missing[#rep.missing + 1] = row
    end
    rep.i = rep.i + 1
  end
  if rep.i >= total then
    if #rep.missing > 0 and rep.pass < MAX_PASSES then
      rep.retry, rep.missing, rep.i = rep.missing, {}, 0
      rep.pass = rep.pass + 1
      rep.resumeAt = now + RETRY_AFTER
      return true
    end
    Finish(true, nil)
    return false
  end
  Status()
  return true
end)

-------------------------------------------------------------------------------
-- Starting one
-------------------------------------------------------------------------------

local pressing = false -- (our own press, seen by the hook)
local hooked = false

-- Auctionator's button, pressed by anyone: a scan begins.
local function HookButton()
  if hooked then
    return
  end
  local b = ns.Bridges.Auctionator.ScanButton()
  if b then
    hooked = true
    ns.HookScript(b, "OnClick", function()
      if not run then
        Begin(pressing)
      end
    end)
  end
end

ns.On("AUCTION_HOUSE_SHOW", function()
  ns.After(1, HookButton) -- (Auctionator makes its tabs when the auction house first opens)
end)

-- Presses Auctionator's Full Scan; returns false and the reason when it can't.
function S.Start()
  if not InAH() then
    return false, "open the auction house first"
  end
  if run then
    return false, "a scan is running"
  end
  local fast = ns.Bridges.Auctionator.FastScan()
  local wait = S.Wait()
  if fast and wait > 0 then
    return false, ("Auctionator's fast scan runs once every 15 minutes: %s left"):format(
      SecondsToTime and SecondsToTime(wait) or (wait .. "s"))
  end
  HookButton()
  pressing = true
  local ok = ns.Bridges.Auctionator.StartFullScan()
  pressing = false
  if not ok then
    return false, "Auctionator's Full Scan button isn't there (update Auctionator?): press Full Scan in its tab"
  end
  if not run then
    Begin(true) -- (the hook runs out of combat only)
  else
    run.ours = true
  end
  return true
end

function S.Stop()
  run = nil
  pump.Stop()
end

ns.On("AUCTION_HOUSE_CLOSED", function()
  if run and not run.replica then
    Finish(false, nil) -- (Auctionator's scan stops with the auction house; a replica is read to its end)
  end
end)
