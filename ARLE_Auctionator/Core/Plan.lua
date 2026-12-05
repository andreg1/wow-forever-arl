-- Plans: the cheapest set of "uses" (a writ handed in, a Faire turn-in, a
-- crate filled) that reaches a goal, within a budget.
--
-- An entry: { key, cost (copper per use), gain (per use), uses (most uses, nil
-- = no limit), cap (Slots only: absolute reputation the use needs to stay
-- under), row (whatever the view shows) }. One row may give several entries
-- (the copies you hold, then the ones you buy), all with the same key.
--
-- Plan.Greedy: the cheapest gain first, each entry up to its uses. Right when
-- uses don't move each other's limits (writs, crates).
--
-- Plan.Slots: Faire turn-ins. Every turn-in adds the same reputation (`step`)
-- and a tier is only offered below its cap, so the k-th turn-in happens at
-- start + k * step and can only be one whose cap is above that. Each "slot"
-- takes the turn-in that is cheapest for it (cost - lambda * gain, lambda found
-- by bisection so the gains reach the goal); entries without a cap (card
-- decks) never use a slot (they are handed in last) and fill what's left. Then
-- uses are taken out again, dearest gain first, while the goal still holds.
-- The order to hand them in is the lowest cap first. This beats the plain
-- cheapest-first order, which can spend the reputation a cheap low tier
-- needed on a dear high one.
local _, ns = ...

local Plan = {}
ns.Plan = Plan

local function Ratio(e)
  return e.gain > 0 and e.cost / e.gain or math.huge
end

local function NewResult(need, budget)
  return { uses = {}, cost = 0, gain = 0, need = need, budget = budget, short = false, capped = false, order = {} }
end

local function Add(res, e, n)
  if n <= 0 then
    return
  end
  res.uses[e.key] = (res.uses[e.key] or 0) + n
  res.cost = res.cost + e.cost * n
  res.gain = res.gain + e.gain * n
  local last = res.order[#res.order]
  if last and last.key == e.key then
    last.n = last.n + n
  else
    res.order[#res.order + 1] = { key = e.key, n = n, entry = e }
  end
end

-------------------------------------------------------------------------------
-- Greedy
-------------------------------------------------------------------------------

-- opts = { need (gain wanted; nil = as much as the budget buys), budget (copper; nil = none), max (uses at most
-- when neither is given) }.
function Plan.Greedy(entries, opts)
  local need, budget = opts.need, opts.budget
  local res = NewResult(need, budget)
  local list = {}
  for _, e in ipairs(entries) do
    if e.cost and e.gain and e.gain > 0 and (e.uses == nil or e.uses > 0) then
      list[#list + 1] = e
    end
  end
  table.sort(list, function(a, b)
    local ra, rb = Ratio(a), Ratio(b)
    if ra ~= rb then
      return ra < rb
    end
    return a.cost < b.cost
  end)
  local maxUses = (not need and not budget) and (opts.max or 10) or math.huge
  local count = 0
  for _, e in ipairs(list) do
    if need and res.gain >= need then
      break
    end
    local n = e.uses or math.huge
    if need then
      n = math.min(n, math.ceil((need - res.gain) / e.gain))
    end
    if budget and e.cost > 0 then
      local fit = math.floor((budget - res.cost) / e.cost)
      if fit < n then
        res.capped = true
        n = fit
      end
    end
    n = math.min(n, maxUses - count, 1e6)
    if n == math.huge then
      n = 0 -- (no goal, no budget, no limit: nothing to plan)
    end
    if n > 0 then
      Add(res, e, n)
      count = count + n
    end
  end
  res.short = need ~= nil and res.gain < need
  return res
end

-------------------------------------------------------------------------------
-- Slots
-------------------------------------------------------------------------------

-- The choice per slot for one lambda: slots[s] = entry (or false), and the gain and cost. `capped` entries are
-- sorted by cap; supply is spent from the most restricted slot down.
local function Choose(capped, nSlots, start, step, lambda)
  local left = {}
  for i, e in ipairs(capped) do
    left[i] = e.uses or math.huge
  end
  local slots, gain, cost = {}, 0, 0
  for s = nSlots - 1, 0, -1 do
    local rep = start + s * step
    local best, bestI, bestV = nil, nil, 0
    for i, e in ipairs(capped) do
      if rep < e.cap and left[i] > 0 then
        local v = e.cost - lambda * e.gain
        if v < bestV or (v == bestV and best and e.cost < best.cost) then
          best, bestI, bestV = e, i, v
        end
      end
    end
    if best then
      left[bestI] = left[bestI] - 1
      slots[s] = best
      gain, cost = gain + best.gain, cost + best.cost
    else
      slots[s] = false
    end
  end
  return slots, gain, cost
end

-- Takes out uses, dearest first, while the goal still holds: picked = list of entries (one per use).
local function Trim(picked, need)
  local total = 0
  for _, e in ipairs(picked) do
    total = total + e.gain
  end
  if total <= need then
    return picked
  end
  local idx = {}
  for i = 1, #picked do
    idx[i] = i
  end
  table.sort(idx, function(a, b)
    return picked[a].cost > picked[b].cost
  end)
  local drop = {}
  for _, i in ipairs(idx) do
    if total - picked[i].gain >= need then
      drop[i] = true
      total = total - picked[i].gain
    end
  end
  local kept = {}
  for i, e in ipairs(picked) do
    if not drop[i] then
      kept[#kept + 1] = e
    end
  end
  return kept
end

-- From a choice short of the goal, the cheapest steps up (cost per gain added) until it's reached: fill an
-- empty slot, swap a slot's turn-in for one that gains more, or add an uncapped use. Returns the uses (capped
-- ones and uncapped ones), or nil when nothing more can be added.
local function Repair(slots, capped, free, nSlots, start, step, need)
  local left, freeLeft = {}, {}
  for i, e in ipairs(capped) do
    left[e] = e.uses or math.huge
  end
  for _, e in ipairs(free) do
    freeLeft[e] = e.uses or math.huge
  end
  local gain = 0
  for s = 0, nSlots - 1 do
    local e = slots[s]
    if e then
      left[e] = left[e] - 1
      gain = gain + e.gain
    end
  end
  local extra = {}
  while gain < need do
    local bestRatio, bestDo
    for s = 0, nSlots - 1 do
      local rep, cur = start + s * step, slots[s]
      for _, e in ipairs(capped) do
        if e ~= cur and rep < e.cap and left[e] > 0 then
          local dGain = e.gain - (cur and cur.gain or 0)
          if dGain > 0 then
            -- (a gain past the goal is worth nothing: count it only up to what's still missing)
            local ratio = (e.cost - (cur and cur.cost or 0)) / math.min(dGain, need - gain)
            if not bestRatio or ratio < bestRatio then
              bestRatio, bestDo = ratio, { s = s, e = e, cur = cur }
            end
          end
        end
      end
    end
    for _, e in ipairs(free) do
      if freeLeft[e] > 0 then
        local ratio = e.cost / math.min(e.gain, need - gain)
        if not bestRatio or ratio < bestRatio then
          bestRatio, bestDo = ratio, { free = e }
        end
      end
    end
    if not bestDo then
      return nil
    end
    if bestDo.free then
      extra[#extra + 1] = bestDo.free
      freeLeft[bestDo.free] = freeLeft[bestDo.free] - 1
      gain = gain + bestDo.free.gain
    else
      if bestDo.cur then
        left[bestDo.cur] = left[bestDo.cur] + 1
        gain = gain - bestDo.cur.gain
      end
      slots[bestDo.s] = bestDo.e
      left[bestDo.e] = left[bestDo.e] - 1
      gain = gain + bestDo.e.gain
    end
  end
  return slots, extra
end

-- A slot choice (plus uncapped uses) as a result: trimmed, capped uses lowest cap first, uncapped last.
local function Result(slots, extra, nSlots, need)
  local picked = {}
  for s = 0, nSlots - 1 do
    if slots[s] then
      picked[#picked + 1] = slots[s]
    end
  end
  for _, e in ipairs(extra or {}) do
    picked[#picked + 1] = e
  end
  picked = Trim(picked, need)
  table.sort(picked, function(a, b)
    local ca, cb = a.cap or math.huge, b.cap or math.huge
    if ca ~= cb then
      return ca < cb
    end
    return a.cost < b.cost
  end)
  local res = NewResult(need)
  for _, e in ipairs(picked) do
    Add(res, e, 1)
  end
  res.short = res.gain < need
  return res
end

-- One solve for a fixed goal, no budget: the cheaper of (a) the lambda choice that reaches the goal, trimmed,
-- and (b) the one just short of it, repaired up to the goal and trimmed. (a) alone can be far off when the
-- turn-ins' gains differ (it jumps from too little to all dear ones); (b) mends that.
local function SolveFor(capped, free, need, start, step, nSlots, quick)
  -- a slot never takes a turn-in dearer per gain than the cheapest uncapped use (a deck): lambda stops there
  local hi = 0
  for _, e in ipairs(capped) do
    hi = math.max(hi, Ratio(e))
  end
  hi = hi * 1.0001 + 1
  for _, e in ipairs(free) do
    hi = math.min(hi, Ratio(e))
  end
  local lo, top = 0, hi
  local _, gHi = Choose(capped, nSlots, start, step, hi)
  local candidates = {}
  if gHi >= need then
    for _ = 1, 30 do
      local mid = (lo + hi) / 2
      local _, g = Choose(capped, nSlots, start, step, mid)
      if g >= need then
        hi = mid
      else
        lo = mid
      end
    end
    candidates[#candidates + 1] = Result((Choose(capped, nSlots, start, step, hi)), nil, nSlots, need)
  else
    lo = hi
  end
  -- repaired from just short of the goal, from nothing, and from the most lambda allows
  for _, l in ipairs(quick and { lo } or { lo, 0, top }) do
    local slots, extra = Repair(Choose(capped, nSlots, start, step, l), capped, free, nSlots, start, step, need)
    if slots then
      candidates[#candidates + 1] = Result(slots, extra, nSlots, need)
    end
  end
  local best
  for _, r in ipairs(candidates) do
    if not r.short and (not best or r.cost < best.cost) then
      best = r
    end
  end
  if best then
    return best
  end
  -- (the goal can't be reached: the most the slots and the uncapped uses give)
  local most = Result((Choose(capped, nSlots, start, step, hi)), nil, nSlots, math.huge)
  if #free > 0 then
    local rest = Plan.Greedy(free, { need = need - most.gain })
    for _, o in ipairs(rest.order) do
      Add(most, o.entry, o.n)
    end
  end
  most.need, most.short = need, most.gain < need
  return most
end

-- opts = { need, budget, start (reputation now, absolute), step (reputation per capped use) }.
function Plan.Slots(entries, opts)
  local need, budget, start, step = opts.need or 0, opts.budget, opts.start or 0, opts.step or 100
  local capped, free = {}, {}
  local nSlots = 0
  for _, e in ipairs(entries) do
    if e.cost and e.gain and e.gain > 0 and (e.uses == nil or e.uses > 0) then
      if e.cap then
        if e.cap > start then
          capped[#capped + 1] = e
          nSlots = math.max(nSlots, math.ceil((e.cap - start) / step))
        end
      else
        free[#free + 1] = e
      end
    end
  end
  nSlots = math.min(nSlots, 1000)
  if need <= 0 and not budget then
    return NewResult(need, budget)
  end
  if need <= 0 then
    -- (no goal: as much as the budget buys; the most the turn-ins and a deep stack of decks could give)
    need = 0
    for _, e in ipairs(capped) do
      need = math.max(need, e.gain)
    end
    need = need * nSlots + 100000
  end
  local res = SolveFor(capped, free, need, start, step, nSlots)
  if budget and res.cost > budget then
    -- the most gain the budget reaches: bisect on the goal
    local lo, hi, best = 0, res.gain, NewResult(need, budget)
    for _ = 1, 12 do
      local mid = math.floor((lo + hi) / 2)
      if mid <= lo then
        break
      end
      local r = SolveFor(capped, free, mid, start, step, nSlots, true)
      if r.cost <= budget then
        lo, best = mid, r
      else
        hi = mid
      end
    end
    best.need, best.budget, best.capped = opts.need, budget, true
    best.short = (opts.need or 0) > 0 and best.gain < opts.need
    return best
  end
  res.budget = budget
  res.need = opts.need
  res.short = (opts.need or 0) > 0 and res.gain < opts.need
  return res
end

-------------------------------------------------------------------------------
-- Rows of a result
-------------------------------------------------------------------------------

-- How many uses a row (key) got, and its place in the hand-in order (1-based), or nil.
function Plan.Of(res, key)
  if not res then
    return nil
  end
  local n = res.uses[key]
  if not n then
    return nil
  end
  for i, o in ipairs(res.order) do
    if o.key == key then
      return n, i
    end
  end
  return n
end
