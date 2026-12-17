-- History: each scanned item's lowest price and quantity listed, day by day,
-- per realm and side, for the trend charts and for "usual" prices (Deals).
--
-- Kept small, because a full scan sees thousands of items:
--   * one string per item, "day:low:qty,day:low:qty,...": one Lua object,
--     not a table per point, read only when a chart or a fold needs it;
--   * today's low and quantity in two flat tables (lo, q): a price capture
--     costs two table writes;
--   * a day's values are folded into the strings once, when the day changes
--     (at login, during the loading screen; or a few hundred items a tick if
--     it changes mid-session); the last DAILY days keep a point each, older
--     ones a point per week, nothing older than KEEP days;
--   * the usual price (the median of the daily lows over USUAL_DAYS, today
--     left out: today's low may be the deal itself) is worked out at the fold
--     and kept (u, n, uq), so asking for it costs a lookup.
-- Listed prices aren't sales: an item nobody buys keeps its asking price.
-- Deals counts the days seen and the quantity, and says so.
local _, ns = ...
local U = ns.U

local H = {}
ns.History = H

local DAILY = 14 -- days with a point each
local KEEP = 84 -- days kept at all
local USUAL_DAYS = 14 -- days the usual price looks back over
local SLICE = 150 -- items folded per tick mid-session (a few ms)

local floor = math.floor

local function Today()
  return floor(time() / 86400)
end
H.Today = Today

-------------------------------------------------------------------------------
-- The store: s[id] the points (string), l[id] the last day seen, u[id] / n[id] / uq[id] the usual price, how
-- many days it's from and the usual quantity; lo[id] / q[id] today's; day = today; pend = a day being folded.
-------------------------------------------------------------------------------

local store

function H.Store()
  local key = U.RealmKey()
  local all = ns.db.history
  if store and store.key == key and all[key] == store then
    return store
  end
  local s = all[key]
  if type(s) ~= "table" then
    s = {}
    all[key] = s
  end
  ns.Merge(s, { s = {}, l = {}, u = {}, n = {}, uq = {}, lo = {}, q = {}, day = Today() })
  s.key = key
  store = s
  return s
end

-------------------------------------------------------------------------------
-- Points: parsed into three scratch arrays (no table per point)
-------------------------------------------------------------------------------

local D, Pr, Q, np = {}, {}, {}, 0

local function Parse(str)
  np = 0
  if str then
    for d, p, q in str:gmatch("(%d+):(%d+):(%d*)") do
      np = np + 1
      D[np], Pr[np], Q[np] = tonumber(d), tonumber(p), tonumber(q)
    end
  end
  return np
end

local function Add(d, p, q)
  if np > 0 and D[np] == d then
    if p < Pr[np] then
      Pr[np] = p
    end
    Q[np] = q or Q[np]
    return
  end
  np = np + 1
  D[np], Pr[np], Q[np] = d, p, q
end

-- Old points: one per week past DAILY days (the week's low, its last quantity), none past KEEP.
local function Compact(today)
  local out = 0
  for i = 1, np do
    local d = D[i]
    if d >= today - KEEP then
      local week = d < today - DAILY and floor(d / 7)
      if week and out > 0 and D[out] < today - DAILY and floor(D[out] / 7) == week then
        if Pr[i] < Pr[out] then
          Pr[out] = Pr[i]
        end
        Q[out] = Q[i] or Q[out]
      else
        out = out + 1
        D[out], Pr[out], Q[out] = d, Pr[i], Q[i]
      end
    end
  end
  np = out
end

-- "%.0f", not "%d": WoW's format("%d") throws on numbers past 2^31 ("integer overflow attempting to store"),
-- and a joke listing at 9,999,999g 99s 99c is 99999999999 copper. (It broke a day's fold at every login.)
local parts = {}
local function Encode()
  for i = 1, np do
    parts[i] = ("%.0f:%.0f:%s"):format(D[i], Pr[i], Q[i] and ("%.0f"):format(Q[i]) or "")
  end
  for i = np + 1, #parts do
    parts[i] = nil
  end
  return table.concat(parts, ",")
end

local vals = {}
local function Median(arr, from, to, min)
  local n = 0
  for i = from, to do
    if D[i] >= min and arr[i] then
      n = n + 1
      vals[n] = arr[i]
    end
  end
  for i = n + 1, #vals do
    vals[i] = nil
  end
  if n == 0 then
    return nil, 0
  end
  table.sort(vals)
  local m = n % 2 == 1 and vals[(n + 1) / 2] or floor((vals[n / 2] + vals[n / 2 + 1]) / 2 + 0.5)
  return m, n
end

-- One item's day folded into its string; its usual price worked out again. `today` is the new day.
local function Fold(s, id, day, lo, q, today)
  Parse(s.s[id])
  Add(day, lo, q)
  Compact(today)
  if np == 0 then
    s.s[id], s.l[id], s.u[id], s.n[id], s.uq[id] = nil, nil, nil, nil, nil
    return
  end
  s.s[id], s.l[id] = Encode(), D[np]
  local min = today - USUAL_DAYS
  s.u[id], s.n[id] = Median(Pr, 1, np, min)
  s.uq[id] = (Median(Q, 1, np, min))
end

local pump
local function FoldStep()
  local s = H.Store()
  local pend = s.pend
  if not pend then
    return false
  end
  local today, n = Today(), 0
  for id, lo in pairs(pend.lo) do
    Fold(s, id, pend.day, lo, pend.q[id], today)
    pend.lo[id] = nil
    n = n + 1
    if n >= SLICE then
      return true
    end
  end
  s.pend = nil
  ns.Fire("HISTORY")
  return false
end
pump = ns.Pump(0.05, FoldStep)

-- Items not seen for KEEP days are forgotten.
local function Prune(s, today)
  for id, last in pairs(s.l) do
    if last < today - KEEP then
      s.s[id], s.l[id], s.u[id], s.n[id], s.uq[id] = nil, nil, nil, nil, nil
    end
  end
end

-- A new day: what was today's is folded in (now, or in slices).
local function Roll(now)
  local s = H.Store()
  if s.pend then
    while FoldStep() do -- (a day still being folded: finish it first)
    end
  end
  if s.day ~= Today() then
    if next(s.lo) then
      s.pend = { day = s.day, lo = s.lo, q = s.q }
    end
    s.lo, s.q, s.day = {}, {}, Today()
  end
  if now then
    while FoldStep() do
    end
    Prune(s, s.day)
  elseif s.pend then
    pump.Start()
  end
end

-- At login (the loading screen hides the work): yesterday's and any half-folded day.
ns.Listen("LOGIN", function()
  local s = H.Store()
  if s.day ~= Today() or s.pend then
    Roll(true)
  end
end)

-------------------------------------------------------------------------------
-- Writing and reading
-------------------------------------------------------------------------------

-- A price seen now (Prices calls it for every capture).
function H.Note(id, price, qty)
  local s = H.Store()
  if s.day ~= Today() then
    Roll(false)
  end
  local lo = s.lo[id]
  if not lo or price < lo then
    s.lo[id] = price
  end
  if qty then
    s.q[id] = qty
  end
end

-- The usual lowest price (median of the daily lows, today left out), how many days it's from, the usual
-- quantity listed. nil when there's no day in the last USUAL_DAYS. (`s`, `today`: for loops over many items)
function H.Usual(id, s, today)
  s = s or H.Store()
  local last = s.l[id]
  if not last or last < (today or Today()) - USUAL_DAYS then
    return nil, 0
  end
  return s.u[id], s.n[id] or 0, s.uq[id]
end

-- Every point of an item, oldest first, today's included: days, lows, quantities (new tables).
function H.Series(id)
  local s = H.Store()
  Parse(s.s[id])
  if s.pend and s.pend.lo[id] then
    Add(s.pend.day, s.pend.lo[id], s.pend.q[id])
  end
  if s.lo[id] then
    Add(s.day, s.lo[id], s.q[id])
  end
  local d, p, q = {}, {}, {}
  for i = 1, np do
    d[i], p[i], q[i] = D[i], Pr[i], Q[i]
  end
  return d, p, q
end

-- Items with any history, and how many.
function H.Ids()
  local s, out, seen = H.Store(), {}, {}
  for id in pairs(s.l) do
    out[#out + 1], seen[id] = id, true
  end
  for _, t in ipairs({ s.lo, s.pend and s.pend.lo or {} }) do
    for id in pairs(t) do
      if not seen[id] then
        out[#out + 1], seen[id] = id, true
      end
    end
  end
  return out
end

-- Today's low, if seen today.
function H.TodayLow(id)
  return H.Store().lo[id]
end

-- "ARL: usual 12g (9 days) · today 9g -25%" for item tooltips, or nil.
function H.TooltipLine(id)
  local u, days = H.Usual(id)
  if not u then
    return nil
  end
  local text = ("ARL: usual %s (%d day%s)"):format(U.Money(u), days, days == 1 and "" or "s")
  local now = H.Store().lo[id]
  if now then
    local pct = math.floor((now - u) / u * 100 + (now < u and -0.5 or 0.5))
    pct = math.max(-100, math.min(pct, 99999)) -- (%d overflows past 2^31: a joke listing over a copper price)
    text = text .. (" · today %s %+d%%"):format(U.Money(now), pct)
  end
  return text
end

function H.Forget()
  ns.db.history[U.RealmKey()] = nil
  store = nil
  pump.Stop()
  ns.Fire("HISTORY")
end

H.USUAL_DAYS, H.DAILY, H.KEEP = USUAL_DAYS, DAILY, KEEP
