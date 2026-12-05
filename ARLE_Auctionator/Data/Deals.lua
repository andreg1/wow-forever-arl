-- Deals: auctions worth buying, of two kinds.
--
--   * Vendor: selling for less than a vendor pays. Buying and vendoring them
--     is a sure profit (no cut, no deposit), as long as the vendor price is
--     right: ARL corrects it from what vendors really paid you (Learn.lua).
--     On Forever most items' floor sits a copper or two under the vendor
--     price (sellers undercutting each other), so only those at least
--     MIN_EDGE under it count, and only a profit over the "smallest deal"
--     setting is listed.
--   * Resale: well under the item's usual lowest price (History: the median
--     of the daily lows of the last two weeks, at least MIN_DAYS of them).
--     Not a sure thing: usual prices are asking prices, not sales, and the
--     item has to sell again. So the price it's counted to resell at is the
--     lower of its usual price and the next listing above what you'd buy
--     (the price you'd be competing with), after the cut, and a resale deal
--     must still earn the "safety" setting over its cost at that price. It
--     buys no more than half of what is usually listed. The deposit is shown:
--     it comes back when the item sells, and is lost if it doesn't.
--     Items sold in versions with suffixes ("of the Bear") are left out:
--     their lowest price is whichever version is cheapest.
--
-- A scan only says each item's lowest price and how many are listed in all,
-- and it's minutes old by the time it ends: someone may have bought it. So a
-- candidate is only "up to" until it is checked: Check reads its live
-- listings (one search each), and the profit is then worked out auction by
-- auction, yours and your other characters' left out. Buy searches again
-- right before each purchase with a hard cap per item, and every quote must
-- still earn on what the item is worth (Buyer.lua).
local _, ns = ...
local U, P, H = ns.U, ns.Prices, ns.History

local D = {}
ns.Deals = D

local MIN_DAYS = 5 -- days of history before an item has a usual price
local MIN_EDGE = 0.02 -- a vendor deal is at least this far under the vendor price
local CHECK_TOP = 15 -- candidates checked after a full scan from the Deals view
local DEPOSIT_RATE = 0.15 -- an item's 12 h deposit, as a share of its vendor price (an estimate)

local floor, ceil, min, max = math.floor, math.ceil, math.min, math.max

local function Cut()
  return (ns.Get("ahCut") or 5) / 100
end

local function Safety()
  return 1 + (ns.Get("dealSafety") or 15) / 100
end

-- The highest unit price worth paying to vendor it.
local function VendorLimit(v)
  return min(v - 1, floor(v * (1 - MIN_EDGE)))
end

-- The highest unit price worth paying to resell at `r` (before the cut).
local function ResaleLimit(r)
  return floor(r * (1 - Cut()) / Safety())
end

-- How many a resale deal may buy: half of what is usually listed (at least one).
local function ResaleCap(uq, listed)
  return max(1, floor((uq or listed or 2) / 2))
end

-- The deposit a 12 h auction of `qty` costs (back when it sells), or an estimate.
local function Deposit(id, qty, vendor)
  local ok, d = pcall(C_AuctionHouse.CalculateCommodityDeposit, id, 1, qty)
  d = ok and U.Plain(d)
  if type(d) == "number" and d > 0 then
    return d, true
  end
  return ceil((vendor or 0) * DEPOSIT_RATE) * qty, false
end

-------------------------------------------------------------------------------
-- One item, from its live listings (checked) or from the scan (up to)
-------------------------------------------------------------------------------

-- A vendor deal along the listings: the units under the limit.
local function VendorExact(row, ladder, v)
  local limit = VendorLimit(v)
  local qty, cost, top = 0, 0, 0
  for i = 1, #ladder do
    local unit, n = ladder[i][1], ladder[i][2]
    if unit > limit then
      break
    end
    qty, cost, top = qty + n, cost + unit * n, unit
  end
  row.qty, row.cost, row.maxUnit = qty, cost, top
  row.profit = qty > 0 and v * qty - cost or 0
end

-- A resale deal along the listings: units under the limit at the resale price, which is the usual price or
-- the next listing above them, whichever is lower; at most `cap` units.
local function ResaleExact(row, ladder, u, cap)
  local resale = u
  local qty, cost, top, nextUnit
  for _ = 1, 3 do -- (the next listing depends on what's bought, which depends on the price: settles in two)
    local limit = ResaleLimit(resale)
    qty, cost, top, nextUnit = 0, 0, 0, nil
    for i = 1, #ladder do
      local unit, n = ladder[i][1], ladder[i][2]
      if unit > limit or qty >= cap then
        nextUnit = unit
        break
      end
      local take = min(n, cap - qty)
      qty, cost, top = qty + take, cost + unit * take, unit
      if take < n then
        nextUnit = unit
        break
      end
    end
    local r = nextUnit and min(u, nextUnit - 1) or u
    if r == resale then
      break
    end
    resale = r
  end
  local each = resale * (1 - Cut())
  row.qty, row.cost, row.maxUnit, row.resale, row.next = qty, cost, top, resale, nextUnit
  row.value = each
  row.profit = qty > 0 and floor(each * qty - cost) or 0
end

-- A row for an item priced at `p` (its lowest), `q` listed, or nil when it's no deal.
local function Evaluate(id, p, q, minProfit, hs, today)
  local v = U.Vendor(id)
  local ladder = P.Ladder(id)
  local row
  if v and v > 1 and p <= VendorLimit(v) then
    row = { id = id, kind = "vendor", ref = v, value = v, price = p, listed = q }
    if ladder then
      VendorExact(row, ladder, v)
      row.checked = GetTime() - ladder.at
    else
      row.upto = (v - p) * (q or 1)
    end
  else
    local u, days, uq = H.Usual(id, hs, today)
    if not (u and days >= MIN_DAYS) or P.Variant(id) or p > u * (1 - (ns.Get("dealDiscount") or 30) / 100)
      or p > ResaleLimit(u) then
      return nil
    end
    row = { id = id, kind = "resale", ref = u, price = p, listed = q, days = days, usualQty = uq, resale = u,
      value = u * (1 - Cut()) }
    local cap = ResaleCap(uq, q)
    if ladder then
      ResaleExact(row, ladder, u, cap)
      row.checked = GetTime() - ladder.at
      if row.qty > 0 then
        row.deposit, row.depositExact = Deposit(id, row.qty, v)
      end
    else
      row.upto = floor(u * (1 - Cut()) - p) * min(q or 1, cap)
    end
  end
  row.pct = 1 - p / row.ref
  local profit = row.checked and row.profit or row.upto
  if profit < minProfit then
    return nil
  end
  return row
end
D.Evaluate = Evaluate

-------------------------------------------------------------------------------
-- The list: every fresh price in the store, worked out again only when prices,
-- history or settings changed (and not while a full scan is still reading).
-------------------------------------------------------------------------------

local cache, dirty = {}, true
for _, msg in ipairs({ "PRICES", "HISTORY", "SETTING", "ITEMS" }) do
  ns.Listen(msg, function()
    dirty = true
  end)
end

function D.Rows()
  if not dirty or P.Busy() == "Full scan" then
    return cache
  end
  dirty = false
  local s, now = P.Store(), time()
  local stale = (ns.Get("staleHours") or 12) * 3600
  local minProfit = ns.Get("dealMinProfit") or 5000
  local hidden = ns.db.hidden
  local hs, today = H.Store(), H.Today()
  local rows = {}
  for id, t in pairs(s.t) do
    if now - t < stale and not hidden[id] then
      local row = Evaluate(id, s.p[id], s.q[id], minProfit, hs, today)
      if row then
        rows[#rows + 1] = row
      end
    end
  end
  -- checked first (most profit first), then the candidates by what they could be
  table.sort(rows, function(a, b)
    if (a.checked ~= nil) ~= (b.checked ~= nil) then
      return a.checked ~= nil
    end
    local pa, pb = a.checked and a.profit or a.upto, b.checked and b.profit or b.upto
    if pa ~= pb then
      return pa > pb
    end
    return a.id < b.id
  end)
  cache = rows
  return rows
end

function D.Dirty()
  dirty = true
end

-- Checks (reads the live listings of) the top `n` candidates not checked yet. Returns how many.
function D.Check(n, kind)
  local ids = {}
  for _, row in ipairs(D.Rows()) do
    if not row.checked and (not kind or row.kind == kind) then
      ids[#ids + 1] = row.id
      if #ids >= (n or CHECK_TOP) then
        break
      end
    end
  end
  return P.Verify(ids)
end

-- A full scan, then the top candidates checked.
local checkAfterScan = false
function D.Scan()
  if P.FullScan() then
    checkAfterScan = true
    return true
  end
  return false
end

ns.Listen("FULLSCAN", function()
  if checkAfterScan then
    checkAfterScan = false
    dirty = true
    D.Check(CHECK_TOP)
  end
end)

-- The shopping list for these rows (checked ones with something to buy): a hard cap of the dearest unit the
-- deal counted, and what each is worth.
function D.Wants(rows)
  local wants, n, total, profit = {}, 0, 0, 0
  for _, row in ipairs(rows) do
    if row.checked and row.qty and row.qty > 0 then
      wants[row.id] = { qty = row.qty, unit = row.maxUnit, hard = true, value = row.value }
      n, total, profit = n + 1, total + row.cost, profit + row.profit
    end
  end
  return wants, n, total, profit
end

-- Tooltip lines for a row.
function D.Explain(tt, row)
  local dim = 0.6
  if row.kind == "vendor" then
    local v, learned = U.Vendor(row.id)
    tt:AddDoubleLine("A vendor pays", U.Money(v) .. " each" .. (learned and " (as seen)" or ""), dim, dim, dim, 1, 1,
      1)
  else
    tt:AddDoubleLine(("Usual lowest (%d days)"):format(row.days or 0), U.Money(row.ref), dim, dim, dim, 1, 1, 1)
    if row.next then
      tt:AddDoubleLine("Next listing above it", U.Money(row.next), dim, dim, dim, 1, 1, 1)
    end
    tt:AddDoubleLine("Counted to resell at", U.Money(row.resale), dim, dim, dim, 1, 1, 1)
    tt:AddDoubleLine(("After the %d%% cut"):format(ns.Get("ahCut") or 5), U.Money(row.value) .. " each", dim, dim,
      dim, 1, 1, 1)
  end
  tt:AddDoubleLine("Cheapest now", U.Money(row.price) .. " each", dim, dim, dim, 1, 1, 1)
  if row.checked then
    if row.qty > 0 then
      tt:AddDoubleLine(("Buy %d (up to %s each)"):format(row.qty, U.Money(row.maxUnit)), U.Money(row.cost), dim, dim,
        dim, 1, 1, 1)
      tt:AddDoubleLine("Profit", U.Money(row.profit), dim, dim, dim, 0.25, 1, 0.5)
      if row.deposit then
        tt:AddDoubleLine("Deposit to list them (12 h)", (row.depositExact and "" or "about ") .. U.Money(row.deposit),
          dim, dim, dim, 1, 0.66, 0.25)
        tt:AddLine("The deposit comes back when they sell, and is lost if they don't.", 0.5, 0.5, 0.5, true)
      end
    end
    tt:AddLine(("Live listings read %s ago, yours and your characters' left out."):format(U.Ago(row.checked)), 0.5,
      0.5, 0.5, true)
  else
    tt:AddLine(("Up to %s, if all %d listed were at the cheapest price. A scan only gives the cheapest price and "
      .. "the total listed: Check reads each auction."):format(U.Money(row.upto), row.listed or 0), 1, 0.66, 0.25,
      true)
  end
  if row.kind == "resale" then
    tt:AddLine("Not a sure profit: usual prices are what sellers ask, and it has to sell again.", 1, 0.42, 0.42, true)
  end
end

D.MIN_DAYS, D.MIN_EDGE, D.CHECK_TOP = MIN_DAYS, MIN_EDGE, CHECK_TOP
