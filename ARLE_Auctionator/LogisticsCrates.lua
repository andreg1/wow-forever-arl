-- Logistics: the Merchant's Favor side. Every Waylaid Crate, sealed crate and
-- Shipping Label priced by gold per Favor, and the plan to a Favor goal (an
-- item the camp's vendors sell, picked on the tab).
--
-- A Waylaid Crate is filled with ONE of its bundles (N of one material), so
-- its cost is the crate's price + its cheapest bundle, each material at the
-- cheapest of buying it, a vendor or crafting it (Logistics.lua's W.Node: bars
-- smelted from ore, bolts woven from cloth...). A sealed crate or a label is
-- only its own price. With "use what I have" on, crates and materials in the
-- bags and bank count as free. The Favor each pays is ItemTree's (Supplies
-- `sealed[].f`, `labels[].f`); crates it doesn't know the Favor of (Artisan
-- and up) have no per Favor.
--
-- The plan takes the cheapest per Favor first, as many of each as are listed
-- (the scan's quantity; one where only Auctionator's price is known), at the
-- lowest price: later listings cost more, so its total is an estimate ("about").
-- Data and scan: Logistics.lua (ns.Logistics); UI: LogisticsTab.lua.
local ADDON, ns = ...
local ARLE = _G.ARLExtensions
if not ARLE then
  return
end
local Items = ARLE.Lib.Items

local PLAN_MAX = 10 -- crates in the plan when no goal is set
local PLAN_COPIES = 50 -- copies of one listing the plan counts at most

local C = {}
ns.LogisticsCrates = C

local function W()
  return ns.Logistics
end

-- Every crate priced: { c, price, src, qty, age, held, listed, crateCost, bundle, node, need, fill, bundles,
-- total, perFavor }, the cheapest per Favor first. Call W.ResetCosts() first in a new round.
function C.Evaluate()
  local L = W()
  local F = L.F
  local bags = F.db.useBags ~= false
  local out = {}
  for _, c in ipairs(L.Crates()) do
    local e = { c = c, kind = c.kind }
    e.price, e.src, e.qty, e.age = L.Price(c.id)
    e.held = Items.Count(c.id, true)
    e.listed = e.price ~= nil
    e.crateCost = (bags and e.held > 0) and 0 or e.price
    if #c.bundles == 0 then
      e.fill = 0
    else
      e.bundles = {}
      for _, b in ipairs(c.bundles) do
        local have = Items.Count(b.item, true)
        local need = bags and math.max(0, b.count - have) or b.count
        local node = L.Node(b.item, 0)
        local fill
        if need == 0 then
          fill = 0
        elseif node and node.cost then
          fill = node.cost * need
        end
        local x = { item = b.item, count = b.count, have = have, need = need, node = node, fill = fill }
        e.bundles[#e.bundles + 1] = x
        if fill and (not e.fill or fill < e.fill) then
          e.fill, e.bundle = fill, x
        end
      end
      if e.bundle then
        e.node, e.need = e.bundle.node, e.bundle.need
      end
    end
    if e.crateCost and e.fill then
      e.total = e.crateCost + e.fill
      e.perFavor = c.favor and e.total / c.favor or nil
    end
    out[#out + 1] = e
  end
  table.sort(out, function(a, b)
    if (a.perFavor ~= nil) ~= (b.perFavor ~= nil) then
      return a.perFavor ~= nil
    end
    if a.perFavor and b.perFavor and a.perFavor ~= b.perFavor then
      return a.perFavor < b.perFavor
    end
    return a.c.id < b.c.id
  end)
  return out
end

-- The cheapest Favor for sale now (an entry from C.Evaluate), or nil: what a Favor spent on a receipt costs.
-- What you hold counts at its price here, since spending it on a receipt means not turning it in.
function C.BestPerFavor()
  for _, e in ipairs(C.Evaluate()) do
    if e.perFavor and e.listed then
      return e
    end
  end
end

-- The Favor goal: { favor, item, have, need } or nil when none is set.
function C.Goal()
  local L = W()
  local db = L.F.db
  local goal = tonumber(db.favorGoal) or 0
  if goal <= 0 then
    return nil
  end
  local have = L.Favor()
  return { favor = goal, item = tonumber(db.favorGoalItem) or 0, have = have,
    need = have and math.max(0, goal - have) or goal }
end

-- One more copy of a crate from the pool (Logistics.lua's W.NewPool: what you hold counts once across the plan):
-- its cost and a function recording what it buys on the entry, or nil when it can't be priced. The cheapest
-- bundle is picked again for each copy, since the one you held enough for runs out.
local function CrateCopy(e, pool)
  local L = W()
  local paper = pool.Take(e.c.id, 1) > 0 and 0 or e.price
  if not paper then
    return nil
  end
  local best
  for _, b in ipairs(e.bundles or {}) do
    local need = math.max(0, b.count - pool.Peek(b.item))
    local fill = need == 0 and 0 or (b.node and b.node.cost and b.node.cost * need)
    if fill and (not best or fill < best.fill) then
      best = { b = b, fill = fill }
    end
  end
  if e.bundles and #e.bundles > 0 and not best then
    return nil
  end
  local fill, need, b = 0, 0, best and best.b
  if b then
    fill, need = L.PoolFill(pool, b.node, b.item, b.count)
  end
  return paper + fill, function()
    L.PlanAdd(e, paper > 0 and e.c.id or nil, e.price, b and b.item, b and b.node, need)
  end
end

-- The cheapest crates to buy now until the goal's Favor is covered (or PLAN_MAX without a goal), within the
-- budget (copper, nil = none; with a budget and no goal, until it's spent): marks e.plan and e.planCount (and
-- what to buy: e.planPaper, e.planItems); returns { count, cost, favor, need, short, budget, capped }.
function C.Plan(list, goal, budget)
  local need = goal and goal.need
  local p = { count = 0, cost = 0, favor = 0, need = need, budget = budget, capped = false }
  local pool = W().NewPool()
  for _, e in ipairs(list) do
    e.plan, e.planCount, e.planPaper, e.planItems = nil, nil, nil, nil
    if e.perFavor and (e.listed or e.crateCost == 0) then
      local enough = need and p.favor >= need or (not need and not budget and p.count >= PLAN_MAX)
      if not enough then
        -- (as many as you hold plus what's listed; one where only Auctionator's price is known)
        local avail = pool.Peek(e.c.id) + (e.qty or (e.listed and 1 or 0))
        local want = 1
        if need then
          want = math.min(math.max(1, avail), PLAN_COPIES, math.ceil((need - p.favor) / e.c.favor))
        elseif budget then
          want = math.min(math.max(1, avail), PLAN_COPIES)
        end
        local copies = 0
        while copies < want do
          local mark = pool.Mark()
          local cost, record = CrateCopy(e, pool)
          if not cost or (budget and p.cost + cost > budget) then
            pool.Undo(mark)
            p.capped = p.capped or (cost ~= nil)
            break
          end
          record()
          copies = copies + 1
          p.cost = p.cost + cost
          p.favor = p.favor + e.c.favor
        end
        if copies > 0 then
          e.plan, e.planCount = true, copies
          p.count = p.count + copies
        end
      end
    end
  end
  p.short = need and p.favor < need or false
  return p
end
