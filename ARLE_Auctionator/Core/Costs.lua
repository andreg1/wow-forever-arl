-- Costs: how to get an item for the least gold.
--
-- C.Node(id) is the cheapest way to get ONE: bought on the auction house, from
-- a vendor, or crafted (recipes you know, or any with the "craftAny" setting),
-- each material priced the same way, down to "craftDepth" steps. Recipes come
-- from ItemTree, plus the ones ARL read from your own trade skill windows
-- (Professions.lua: the character data (recipes)), so a craft you know prices even
-- when ItemTree doesn't list it.
--
-- C.Total(id, n, pool) is what n cost: bought along the real listings when
-- a search read them (Prices.lua), crafts in whole crafts (a recipe making 3 is
-- crafted ceil(n / 3) times), and what you hold taken from `pool` first
-- (C.NewPool): a plan's copies share your bags, so an item you hold covers one
-- copy, not every copy.
--
-- Node results are remembered until C.Reset() (each view repaint calls it).
local _, ns = ...
local U, P, IT = ns.U, ns.Prices, ns.Bridges.ItemTree

local C = {}
ns.Costs = C

local Whole = ns.Bridges.Whole
local memo, visiting = {}, {}
local knownMemo = {}

-------------------------------------------------------------------------------
-- Recipes
-------------------------------------------------------------------------------

-- Recipes read from the trade skill window, by what they make: id -> { { key, yield, re, name, skill } }.
local captured
local function Captured()
  if captured then
    return captured
  end
  captured = {}
  for key, r in pairs(ns.char and ns.char.recipes or {}) do
    if type(r) == "table" and r.out then
      local list = captured[r.out] or {}
      captured[r.out] = list
      list[#list + 1] = { key = key, yield = r.yield or 1, re = r.re or {}, name = r.name, skill = r.skill,
        captured = true }
    end
  end
  return captured
end

-- (Professions.lua read new recipes)
ns.Listen("RECIPES", function()
  captured = nil
  wipe(memo)
end)

function C.Known(spell)
  local k = knownMemo[spell]
  if k == nil then
    k = IsPlayerSpell and IsPlayerSpell(spell) or false
    if not k and C_SpellBook and C_SpellBook.IsSpellKnown then
      local ok, v = pcall(C_SpellBook.IsSpellKnown, spell)
      k = ok and v == true
    end
    knownMemo[spell] = k
  end
  return k
end

-- Every way to craft an item: { { spell, yield, re = { {id, count} }, known, name } }.
function C.Ways(id)
  local out = {}
  for _, spell in ipairs(IT.Producers(id)) do
    local r = IT.Recipe(spell)
    if r and Whole(r.out[1]) == id then
      out[#out + 1] = { spell = spell, yield = math.max(1, Whole(r.out[2]) or 1), re = r.re, known = C.Known(spell),
        name = r.n, skill = r.sl }
    end
  end
  for _, r in ipairs(Captured()[id] or {}) do
    -- (a captured recipe is known; skip it when ItemTree already gave the same one as known)
    local dup = false
    for _, w in ipairs(out) do
      if w.known and w.name == r.name then
        dup = true
      end
    end
    if not dup then
      out[#out + 1] = { yield = r.yield, re = r.re, known = true, name = r.name, skill = r.skill, captured = true }
    end
  end
  return out
end

-- A vendor's price for one, or nil.
function C.Vendor(id)
  return IT.VendorPrice(id)
end

-------------------------------------------------------------------------------
-- The cheapest way to one
-------------------------------------------------------------------------------

-- { id, cost, src ("buy" / "vendor" / "craft"), buy, buySrc, listed, vendor, craft, way, parts = { { id, count,
-- node } }, known }; cost nil when nothing prices it.
function C.Node(id, depth)
  depth = depth or 0
  local key = id * 8 + depth
  local n = memo[key]
  if n then
    return n
  end
  if visiting[id] then
    return nil
  end
  visiting[id] = true
  n = { id = id }
  local p, q, src = P.Get(id)
  n.buy, n.listed, n.buySrc = p, q, src
  n.vendor = C.Vendor(id)
  local craftKnown, craftAny = ns.Get("craftKnown"), ns.Get("craftAny")
  if depth < (ns.Get("craftDepth") or 3) and not n.vendor and (craftKnown or craftAny) then
    for _, way in ipairs(C.Ways(id)) do
      if (way.known and craftKnown) or craftAny then
        local total, parts, ok = 0, {}, true
        for _, re in ipairs(way.re) do
          local rid, count = Whole(re[1]), Whole(re[2]) or 1
          local sub = rid and C.Node(rid, depth + 1)
          if not (sub and sub.cost) then
            ok = false
            break
          end
          total = total + sub.cost * count
          parts[#parts + 1] = { id = rid, count = count, node = sub }
        end
        if ok and #parts > 0 then
          local unit = total / way.yield
          -- (a recipe you know beats one you don't at the same cost)
          if not n.craft or unit < n.craft or (unit == n.craft and way.known and not n.known) then
            n.craft, n.way, n.parts, n.known = unit, way, parts, way.known
          end
        end
      end
    end
  end
  for _, s in ipairs({ "vendor", "buy", "craft" }) do
    local c = n[s]
    if c and (not n.cost or c < n.cost) then
      n.cost, n.src = c, s
    end
  end
  visiting[id] = nil
  memo[key] = n
  return n
end

function C.Cost(id)
  local n = C.Node(id)
  return n and n.cost
end

function C.Reset()
  wipe(memo)
  wipe(visiting)
  wipe(knownMemo)
end

-------------------------------------------------------------------------------
-- What you hold, spent once across a plan
-------------------------------------------------------------------------------

function C.NewPool(none)
  local bags = not none and ns.Get("useBags")
  local held, marks = {}, {}
  local pool = {}
  function pool.Peek(id)
    if not bags then
      return 0
    end
    if held[id] == nil then
      held[id] = U.Count(id)
    end
    return held[id]
  end
  function pool.Take(id, n)
    local got = math.min(pool.Peek(id), n)
    if got > 0 then
      held[id] = held[id] - got
      marks[#marks + 1] = { id, got }
    end
    return got
  end
  function pool.Mark()
    return #marks
  end
  function pool.Undo(mark)
    for i = #marks, mark + 1, -1 do
      local m = marks[i]
      held[m[1]] = held[m[1]] + m[2]
      marks[i] = nil
    end
  end
  return pool
end

-------------------------------------------------------------------------------
-- What n cost
-------------------------------------------------------------------------------

-- Adds `qty` of `id` to a shopping list: list[id] = { qty, unit } (what to buy, at what price each).
local function Want(list, id, qty, unit)
  if not list or qty <= 0 then
    return
  end
  local w = list[id]
  if not w then
    w = { qty = 0, unit = unit or 0 }
    list[id] = w
  end
  w.qty = w.qty + qty
  if unit and unit > w.unit then
    w.unit = unit
  end
end

-- Total copper for n of an item from its cheapest way, after the pool; nil when some can't be priced. `list`
-- (optional) collects what to buy: auction house purchases only (vendor items and held items aren't listed).
function C.Total(id, n, pool, list, depth)
  if n <= 0 then
    return 0
  end
  if pool then
    n = n - pool.Take(id, n)
    if n <= 0 then
      return 0
    end
  end
  local node = C.Node(id, depth or 0)
  if not (node and node.cost) then
    return nil
  end
  if node.src == "vendor" then
    return node.vendor * n
  elseif node.src == "craft" then
    local crafts = math.ceil(n / node.way.yield)
    local total = 0
    for _, part in ipairs(node.parts) do
      local c = C.Total(part.id, part.count * crafts, pool, list, (depth or 0) + 1)
      if not c then
        return nil
      end
      total = total + c
    end
    return total
  end
  local total, _, top = P.Cost(id, n)
  if not total then
    return nil
  end
  Want(list, id, n, top)
  return total
end

-- The words for how an item is got: "auction", "vendor", "craft", "you craft"...
function C.How(node)
  if not (node and node.src) then
    return "|cff808080no price|r"
  elseif node.src == "vendor" then
    return "vendor"
  elseif node.src == "craft" then
    return node.known and "|cff66bbffyou craft|r" or "|cffb0a0ffcrafted|r"
  end
  return "auction"
end

-- Adds a node's path to a tooltip: what it costs each way, and the craft's materials.
function C.Explain(tt, node, count, indent)
  if not node then
    return
  end
  indent = indent or ""
  count = count or 1
  local name = U.ItemName(node.id)
  local right = node.cost and U.Money(node.cost * count) or "?"
  tt:AddDoubleLine(("%s%s%s"):format(indent, count > 1 and (count .. "x ") or "", name), right .. "  " .. C.How(node),
    0.9, 0.9, 0.9, 1, 1, 1)
  if indent:len() > 12 then
    return
  end
  if node.src == "craft" then
    for _, part in ipairs(node.parts) do
      C.Explain(tt, part.node, part.count * count / node.way.yield, indent .. "    ")
    end
    if node.buy then
      tt:AddLine(("%s    (or auction: %s each)"):format(indent, U.Money(node.buy)), 0.6, 0.6, 0.6)
    end
  elseif node.src == "buy" and node.craft then
    tt:AddLine(("%s    (or craft: %s each)"):format(indent, U.Money(node.craft)), 0.6, 0.6, 0.6)
  end
end
