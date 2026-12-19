-- What the Reps and Coins views share: the goal panel (a header with where you
-- stand, a goal and a budget; the list of ways, cheapest per gain first, the
-- plan's rows marked with their count and hand-in order; a footer with the
-- plan and its buttons), and row tooltips. Buy plan fills the shopping list,
-- shown in the buy plan window (PlanWindow.lua). A plan whose prices are older
-- than an hour (Prices.FRESH) asks for an Auctionator search of them first.
local _, ns = ...
local T, U, W, P, C = ns.Theme, ns.U, ns.W, ns.Prices, ns.Costs

-------------------------------------------------------------------------------
-- Row tooltips
-------------------------------------------------------------------------------

local Common = {}
ns.Common = Common

-- The item's own tooltip, then ARL's lines: `lines(tt)`.
function Common.ItemTip(tt, id, lines)
  if id then
    tt:SetItemByID(id)
  end
  tt:AddLine(" ")
  ns.Call(lines, tt)
end

-- "auction 12g (ARL 5 min ago, 30 listed)" for an item.
function Common.PriceLine(tt, id, label)
  local p = P.Price(id)
  tt:AddDoubleLine(label or "Auction", (p and U.Money(p) or "—") .. " |cff808080" .. P.SourceText(id) .. "|r", 0.8,
    0.8, 0.8, 1, 1, 1)
end

-- Colours a gold-per-gain value by where it falls among the shown values: green the cheapest third, yellow, orange.
function Common.Thirds(rows, key)
  local vals = {}
  for _, r in ipairs(rows) do
    if r[key] and not r.blocked then
      vals[#vals + 1] = r[key]
    end
  end
  table.sort(vals)
  local a, b = vals[math.max(1, math.floor(#vals / 3))], vals[math.max(1, math.floor(#vals * 2 / 3))]
  return function(v)
    if not v then
      return "|cff808080—|r"
    end
    local hex = (a and v <= a) and "|cff40e080" or (b and v <= b) and "|cffffe040" or "|cffff9a40"
    return hex .. U.Money(v):gsub("|r", "|r" .. hex) .. "|r"
  end
end

-------------------------------------------------------------------------------
-- The goal panel
-------------------------------------------------------------------------------

local Goal = {}
ns.Goal = Goal

local HEAD_H = 58

-- spec = {
--   id, unit ("reputation" / "tickets" / "Favor"), columns,
--   evaluate() -> rows, ctx; plan(rows, need, budget) -> result (with .buy, .real),
--   head(ctx) -> { title, value text, share (0..1), planned (share the plan adds), color, info, ticks },
--   goals(ctx) -> { { key, text, need, icon } } (the first is the default), tooltip(tt, row), action(row) }
function Goal.New(parent, spec)
  local f = CreateFrame("Frame", nil, parent)
  f.spec = spec

  -- header: where you stand (left), the goal and the budget (right)
  local head = CreateFrame("Frame", nil, f)
  head:SetPoint("TOPLEFT")
  head:SetPoint("TOPRIGHT")
  head:SetHeight(HEAD_H)
  W.Fill(head, T.CARD)
  local title = W.Text(head, "ARLEAHFontNormal")
  title:SetPoint("TOPLEFT", 10, -8)
  T.Track(function()
    title:SetTextColor(T.TITLE[1], T.TITLE[2], T.TITLE[3])
  end)
  local value = W.Text(head, "ARLEAHFontHighlightSmall")
  value:SetPoint("LEFT", title, "RIGHT", 10, 0)
  local meter = W.Meter(head, 6)
  meter:SetPoint("TOPLEFT", 10, -28)
  meter:SetWidth(360)
  local info = W.Text(head, "ARLEAHFontHighlightSmall")
  info:SetPoint("TOPLEFT", 10, -40)
  info:SetPoint("RIGHT", head, "RIGHT", -280, 0)

  local budget = W.GoldBox(head, 80, function()
    return ns.char.budgets[spec.id]
  end, function(c)
    ns.char.budgets[spec.id] = c > 0 and c or nil
    f.Refresh()
  end, "no limit")
  budget:SetPoint("TOPRIGHT", -10, -32)
  local budgetLabel = W.Text(head, "ARLEAHFontDisableSmall", "RIGHT")
  budgetLabel:SetPoint("RIGHT", budget, "LEFT", -6, 0)
  budgetLabel:SetText("Spend up to (gold)")
  local goalBtn = W.Button(head, "Goal", 200, 20)
  goalBtn:SetPoint("TOPRIGHT", -10, -8)
  goalBtn.text:SetJustifyH("LEFT")
  local goalLabel = W.Text(head, "ARLEAHFontDisableSmall", "RIGHT")
  goalLabel:SetPoint("RIGHT", goalBtn, "LEFT", -6, 0)
  goalLabel:SetText("Goal")
  W.Tip(goalBtn, "Goal", "What the plan aims for. The plan takes the cheapest ways first, as many as each allows, "
    .. "until the goal (or the budget) is reached.")
  if spec.extraHead then
    spec.extraHead(head, f)
  end

  -- the list
  local list = ns.List.New(f, spec.id, spec.columns, { tooltip = spec.tooltip, onClick = spec.action,
    defaultSort = spec.defaultSort })
  list:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -6)
  list:SetPoint("BOTTOMRIGHT", spec.right and -(spec.right + 8) or 0, 30)
  f.list = list

  -- footer: the plan and its buttons
  local foot = CreateFrame("Frame", nil, f)
  foot:SetPoint("BOTTOMLEFT", 0, 0)
  foot:SetPoint("BOTTOMRIGHT", spec.right and -(spec.right + 8) or 0, 0)
  foot:SetHeight(24)
  W.Fill(foot, T.CARD)
  local search = W.Button(foot, "Search", 60, 20)
  search:SetPoint("RIGHT", -2, 0)
  local buy = W.Button(foot, "Buy plan", 84, 20)
  buy:SetPoint("RIGHT", search, "LEFT", -4, 0)
  W.Primary(buy)
  local summary = W.Text(foot, "ARLEAHFontHighlightSmall")
  summary:SetPoint("LEFT", 8, 0)
  summary:SetPoint("RIGHT", buy, "LEFT", -8, 0)
  W.Tip(search, "Search", "Opens Auctionator's Shopping tab on what the plan buys. ARL reads what it finds.")

  local res, stale = nil, {}

  local function Wants()
    local ids = {}
    for id in pairs(res and res.buy or {}) do
      ids[#ids + 1] = id
    end
    return ids
  end

  W.Tip(buy, function(tt)
    if #stale > 0 then
      tt:AddLine("Search first", 1, 1, 1)
      tt:AddLine(("%s of this plan %s prices older than an hour. Searches %s with Auctionator (its Shopping tab), "
        .. "then come back here and Buy plan."):format(U.Plural(#stale, "item"), #stale == 1 and "has" or "have",
        #stale == 1 and "it" or "them"), T.DIM[1], T.DIM[2], T.DIM[3], true)
    else
      tt:AddLine("Buy plan", 1, 1, 1)
      tt:AddLine("Opens the buy plan window on what the plan buys, each at most the plan's price plus the margin "
        .. "from Settings. Then press Buy next: each one is searched live before it's bought.", T.DIM[1], T.DIM[2],
        T.DIM[3], true)
    end
  end)
  ns.Script(buy, "OnClick", function()
    if #stale > 0 then
      if not P.Search(stale) then
        ns.Print("Auctionator couldn't search: open the auction house.")
      end
    elseif res and res.buy and next(res.buy) then
      if not ns.Buyer.Load(spec.id, res.buy) then
        ns.Print("a purchase is still being answered: try again in a moment.")
      end
    end
  end)
  ns.Script(search, "OnClick", function()
    if not P.Search(Wants()) then
      ns.Print("Auctionator couldn't search: open the auction house.")
    end
  end)

  -- the goal's options and the one picked
  local goals, ctx
  ns.Script(goalBtn, "OnClick", function(self)
    local opts = {}
    for _, g in ipairs(goals or {}) do
      opts[#opts + 1] = { g.key, g.text, g.icon, g.disabled }
    end
    W.Popup(self, opts, function(key)
      ns.char.goals[spec.id] = key
      f.Refresh()
    end, ns.char.goals[spec.id])
  end)

  local function PickedGoal()
    local key = ns.char.goals[spec.id]
    for _, g in ipairs(goals) do
      if g.key == key and not g.disabled then
        return g
      end
    end
    return goals[1]
  end

  function f.Refresh()
    local rows
    rows, ctx = spec.evaluate()
    goals = spec.goals(ctx) or {}
    local g = PickedGoal()
    goalBtn:SetText(g and g.text or "None")
    local need = g and g.need
    local limit = ns.char.budgets[spec.id]
    res = spec.plan(rows, need and need > 0 and need or nil, limit)
    local order = {}
    for i, o in ipairs(res.order) do
      order[o.key] = order[o.key] or i
    end
    for _, r in ipairs(rows) do
      r.plan, r.planOrder = res.uses[r.key], order[r.key]
      r.dim = r.blocked ~= nil
    end
    f.thirds = Common.Thirds(rows, "perGain")
    list.SetRows(rows, spec.empty and spec.empty(ctx) or "Nothing priced yet: press Scan (top right).")
    budget.Refresh()

    -- header
    local h = spec.head(ctx, res)
    title:SetText(h.title or "")
    value:SetText(h.value or "")
    meter.Set(h.share or 0, h.color and h.color[1] or T.GOLD[1], h.color and h.color[2] or T.GOLD[2],
      h.color and h.color[3] or T.GOLD[3], h.planned, h.ticks)
    info:SetText(h.info or "")

    -- footer
    local uses = 0
    for _, o in ipairs(res.order) do
      uses = uses + o.n
    end
    local text
    if uses == 0 then
      text = need and need > 0 and "|cff9aa0aaNo plan: nothing priced reaches the goal. Scan (top right).|r"
        or "|cff9aa0aaPick a goal or a budget for a plan.|r"
      stale = {}
      buy:SetText("Buy plan")
      W.Enable(buy, false)
      W.Enable(search, false)
    else
      stale = P.Stale(Wants())
      buy:SetText(#stale > 0 and "Search first" or "Buy plan")
      local cost = res.real or res.cost
      text = ("Plan: %s for %s %s · %s"):format(U.Plural(uses, spec.useWord or "use"),
        T.Hex(T.GAIN) .. "+" .. BreakUpLargeNumbers(math.floor(res.gain)) .. "|r", spec.unit, U.Money(cost))
      if #stale > 0 then
        text = text .. (" %s(%d over 1 h old)|r"):format(T.Hex(T.WARN), #stale)
      end
      if res.short then
        text = text .. " |cffff9a40(short of the goal)|r"
      elseif res.capped then
        text = text .. " |cffffe040(budget reached)|r"
      end
      local anyBuy = next(res.buy or {}) ~= nil
      W.Enable(buy, anyBuy)
      W.Enable(search, anyBuy)
    end
    summary:SetText(text)
    if spec.after then
      spec.after(f, rows, ctx, res)
    end
  end

  ns.Script(f, "OnShow", function()
    ns.Call(f.Refresh)
  end)
  return f
end

-- Standard columns: the plan's count and order.
function Goal.PlanColumn()
  return { key = "plan", label = "Plan", width = 46, justify = "CENTER",
    sort = function(r)
      return r.planOrder
    end,
    text = function(r)
      if not r.plan then
        return ""
      end
      return ("%s%dx|r |cff808080#%d|r"):format(T.AccentHex(), r.plan, r.planOrder or 0)
    end,
    tip = "How many of this the plan uses (x) and in what order to hand them in (#): the lowest tiers first." }
end

-- Goals for a reputation: the next standing, each one up to Exalted, or none (the budget alone).
function Goal.RepGoals(st)
  local out = {}
  if not st then
    return { { key = "none", text = "No goal" } }
  end
  local r = st.reaction
  if r < 8 then
    out[#out + 1] = { key = "next", text = ("Next: %s (+%s)"):format(U.ReactionName(r + 1),
      BreakUpLargeNumbers(st.high - st.value)), need = st.high - st.value }
  end
  for to = r + 2, 8 do
    local need = U.REACTION_MIN[to] - st.value
    out[#out + 1] = { key = "r" .. to, text = ("%s (+%s)"):format(U.ReactionName(to), BreakUpLargeNumbers(need)),
      need = need }
  end
  out[#out + 1] = { key = "none", text = "No goal (budget only)" }
  return out
end

-- The header for a reputation: standing, bar, the plan's share of the bar.
function Goal.RepHead(st, res, name)
  if not st then
    return { title = name, value = "|cff9aa0aanot met yet|r" }
  end
  local planned = res and res.gain or 0
  local c = FACTION_BAR_COLORS and FACTION_BAR_COLORS[st.reaction] or { r = 0, g = 0.6, b = 0.1 }
  return { title = st.name or name,
    value = ("%s %s / %s"):format(st.label, BreakUpLargeNumbers(st.into), BreakUpLargeNumbers(st.size)),
    share = st.into / st.size, planned = planned / st.size, color = { c.r, c.g, c.b } }
end
