-- Coins: Prize Tickets and Merchant's Favor. For each, the cheapest ways to
-- earn it (a goal panel, as the Reps view) and, on the right, what it buys and
-- what that sells for on the auction house: the gold a ticket or a Favor is
-- worth spent. The header compares the two: when the cheapest way in costs
-- less than the best way out, earning it to sell is a profit.
local _, ns = ...
local T, U, W, P, C = ns.Theme, ns.U, ns.W, ns.Prices, ns.Costs
local D, L, Goal, Common = ns.Darkmoon, ns.Logistics, ns.Goal, ns.Common

local SPEND_W = 268

local function Gold(v)
  return v and U.Money(v) or "|cff808080—|r"
end

-- The best buy-in (cheapest gold per unit among the earn rows not blocked) and cash-out (spend rows).
local function BuyIn(rows)
  local best
  for _, r in ipairs(rows) do
    if r.perGain and not r.blocked and r.perUse and r.perUse > 0 and (not best or r.perGain < best.perGain) then
      best = r
    end
  end
  return best
end

local function Exchange(rows, spend, unit)
  local inRow, out = BuyIn(rows), spend[1]
  local parts = {}
  if inRow then
    parts[#parts + 1] = ("Cheapest in: %s per %s"):format(U.Money(inRow.perGain), unit)
  end
  if out and out.perUnit then
    parts[#parts + 1] = ("best out: %s per %s (%s)"):format(U.Money(out.perUnit), unit, U.ItemName(out.id))
    if inRow and out.perUnit > inRow.perGain then
      parts[#parts + 1] = T.Hex(T.GAIN) .. "earn to sell: a profit|r"
    end
  end
  return table.concat(parts, " · ")
end

-- The spend list on the right of a panel.
local function SpendList(f, id, costWord, rowsFn)
  local holder = CreateFrame("Frame", nil, f)
  holder:SetPoint("TOPRIGHT", 0, -64)
  holder:SetPoint("BOTTOMRIGHT")
  holder:SetWidth(SPEND_W)
  W.Fill(holder, T.CARD)
  local title = W.Text(holder, "ARLEAHFontNormal")
  title:SetPoint("TOPLEFT", 8, -6)
  title:SetText("Worth spending on")
  T.Track(function()
    title:SetTextColor(T.TITLE[1], T.TITLE[2], T.TITLE[3])
  end)
  local list = ns.List.New(holder, id, {
    { key = "name", label = "Item", kind = "item",
      sub = function(r)
        local s = ("%d %s"):format(r.cost, costWord)
        if r.standing then
          s = s .. " · " .. U.ReactionName(r.standing)
        end
        return s
      end,
      sort = function(r) return U.ItemName(r.id) end },
    { key = "per", label = "Per " .. costWord:sub(1, -2), width = 74, sort = function(r) return r.perUnit end,
      desc = true, text = function(r) return Gold(r.perUnit) end,
      tip = "What one is worth spent on this: its auction price after the cut, divided by its cost." },
  }, {
    tooltip = function(tt, r)
      Common.ItemTip(tt, r.id, function()
        tt:AddLine("ARL", T.TITLE[1], T.TITLE[2], T.TITLE[3])
        tt:AddDoubleLine("Costs", ("%d %s"):format(r.cost, costWord), 0.8, 0.8, 0.8, 1, 1, 1)
        Common.PriceLine(tt, r.id)
        tt:AddDoubleLine("After the cut", Gold(r.value), 0.8, 0.8, 0.8, 1, 1, 1)
        tt:AddLine("Only items that can be sold have a value; bound ones show none.", 0.5, 0.5, 0.5, true)
      end)
    end,
    onClick = function(r)
      ns.Bridges.Auctionator.Search({ U.ItemName(r.id) })
    end,
  })
  list:SetPoint("TOPLEFT", 4, -24)
  list:SetPoint("BOTTOMRIGHT", -4, 4)
  function holder.Refresh()
    local rows = rowsFn()
    list.SetRows(rows, "Nothing priced: press Refresh prices.")
    return rows
  end
  return holder
end

-------------------------------------------------------------------------------
-- Prize Tickets
-------------------------------------------------------------------------------

local function BuildTickets(parent)
  local f, spend
  local spec = { id = "dmf-tickets", unit = "tickets", useWord = "hand-in", right = SPEND_W }
  spec.ids = D.Ids
  spec.evaluate = function()
    local rows = D.Rows("tickets")
    return rows, { held = D.Tickets() }
  end
  spec.plan = function(rows, need, budget)
    return D.Plan(rows, "tickets", need, budget)
  end
  spec.goals = function(ctx)
    local held = ctx.held or 0
    local out, first = {}, nil
    for _, p in ipairs(D.PRIZES) do
      local need = p.tickets - held
      local g = { key = "p" .. p.id, text = ("%s (%d)"):format(U.ItemName(p.id), p.tickets), need = need,
        icon = U.Item(p.id).icon, disabled = need <= 0 }
      out[#out + 1] = g
      if not first and need > 0 then
        first = g
      end
    end
    for _, n in ipairs({ 10, 50, 100 }) do
      out[#out + 1] = { key = "n" .. n, text = ("%d more tickets"):format(n), need = n }
    end
    out[#out + 1] = { key = "none", text = "No goal (budget only)" }
    if first then
      table.insert(out, 1, { key = "auto", text = "Next prize: " .. first.text, need = first.need, icon = first.icon })
    end
    return out
  end
  spec.head = function(ctx, res)
    local held = ctx.held or 0
    local goal = 0
    for _, p in ipairs(D.PRIZES) do
      if p.tickets > held then
        goal = p.tickets
        break
      end
    end
    goal = math.max(goal, held + (res and res.gain or 0), 1)
    return { title = "Darkmoon Prize Tickets", value = ("%d held"):format(held), share = held / goal,
      planned = (res and res.gain or 0) / goal, color = { 0.82, 0.42, 1 },
      info = Exchange(f and f.list.rows or {}, D.Prizes(), "ticket") }
  end
  spec.tooltip = ns.DarkmoonSpec.Tooltip
  spec.action = function(r)
    ns.Bridges.Auctionator.Search({ U.ItemName(r.id) })
  end
  spec.columns = ns.DarkmoonSpec.Columns("Tickets", "Per ticket", function()
    return f
  end)
  spec.after = function()
    spend.Refresh()
  end
  spec.empty = function()
    return "No turn-ins priced yet: press Refresh prices. Turn-ins stop once your Faire reputation passes their tier."
  end
  f = Goal.New(parent, spec)
  spend = SpendList(f, "dmf-prizes", "tickets", D.Prizes)
  return f
end

-------------------------------------------------------------------------------
-- Merchant's Favor
-------------------------------------------------------------------------------

local function FavorSub(r)
  if r.kind == "crate" then
    local b = r.bundle
    local fill = b and ("%dx %s (%s)"):format(b.count, U.ItemName(b.item), C.How(C.Node(b.item))) or "no bundle priced"
    return ("%s · lvl %s · %s"):format(L.RowWords(r), r.level or "?", fill)
  elseif r.kind == "label" then
    return ("Shipping Label · also %s reputation"):format(BreakUpLargeNumbers(r.rep or 0))
  end
  return L.RowWords(r) .. " · hand in as it is"
end

local function FavorTooltip(tt, r)
  Common.ItemTip(tt, r.id, function()
    tt:AddLine("ARL", T.TITLE[1], T.TITLE[2], T.TITLE[3])
    tt:AddDoubleLine("Merchant's Favor", r.favor .. (r.favorGuess and " (predicted)" or ""), 0.8, 0.8, 0.8, 1, 1, 1)
    Common.PriceLine(tt, r.id, "This")
    if r.kind == "crate" then
      tt:AddLine(" ")
      tt:AddLine("Fill it with ONE of:", 0.8, 0.8, 0.8)
      for _, b in ipairs(r.bundles or {}) do
        local cost = C.Total(b.item, b.count)
        local mark = (r.bundle and r.bundle.item == b.item) and T.AccentHex() .. " <|r" or ""
        tt:AddDoubleLine(("   %dx %s"):format(b.count, U.ItemName(b.item)), Gold(cost) .. mark, 0.9, 0.9, 0.9, 1, 1,
          1)
      end
    end
    if r.plan then
      tt:AddLine(("In the plan: %dx."):format(r.plan), T.Accent())
    end
    tt:AddLine("Click: search it in Auctionator. Shift-click: link.", 0.5, 0.5, 0.5)
  end)
end

local function BuildFavor(parent)
  local f, spend
  local spec = { id = "favor", unit = "Favor", useWord = "crate", right = SPEND_W }
  spec.ids = L.Ids
  spec.evaluate = function()
    C.Reset()
    local held, icon = L.Favor()
    return L.FavorRows(), { held = held, icon = icon, st = L.Standing() }
  end
  spec.plan = L.PlanFavor
  spec.goals = function(ctx)
    local held = ctx.held or 0
    local out, first = {}, nil
    for _, o in ipairs(L.Shop()) do
      local need = o.cost - held
      local g = { key = "s" .. o.id, text = ("%s (%d)"):format(U.ItemName(o.id), o.cost), need = need,
        icon = U.Item(o.id).icon, disabled = need <= 0 }
      out[#out + 1] = g
    end
    table.sort(out, function(a, b)
      return a.need < b.need
    end)
    for _, g in ipairs(out) do
      if not first and g.need > 0 then
        first = g
      end
    end
    for _, n in ipairs({ 50, 100, 500 }) do
      out[#out + 1] = { key = "n" .. n, text = ("%d more Favor"):format(n), need = n }
    end
    out[#out + 1] = { key = "none", text = "No goal (budget only)" }
    if first then
      table.insert(out, 1, { key = "auto", text = "Next item: " .. first.text, need = first.need, icon = first.icon })
    end
    return out
  end
  spec.head = function(ctx, res)
    local held = ctx.held or 0
    local goal = math.max(held + (res and res.gain or 0), 100)
    return { title = "Merchant's Favor", value = ("%s held · %s"):format(BreakUpLargeNumbers(held), L.CampName()),
      share = held / goal, planned = (res and res.gain or 0) / goal, color = { 0.95, 0.75, 0.3 },
      info = Exchange(f and f.list.rows or {}, L.Shop(), "Favor") }
  end
  spec.tooltip = FavorTooltip
  spec.action = function(r)
    local names = { U.ItemName(r.id) }
    if r.bundle then
      names[2] = U.ItemName(r.bundle.item)
    end
    ns.Bridges.Auctionator.Search(names)
  end
  spec.after = function()
    spend.Refresh()
  end
  spec.empty = function()
    if not ns.Bridges.ItemTree.Present() then
      return "Waylaid Crates and their bundles come from ItemTree, which isn't loaded."
    end
    return "No crates priced yet: press Refresh prices."
  end
  spec.columns = {
    { key = "name", label = "Crate", kind = "item", sub = FavorSub, sort = function(r) return U.ItemName(r.id) end },
    { key = "paper", label = "Price", width = 74, sort = function(r) return r.paperPrice end,
      text = function(r)
        if (r.have or 0) > 0 and ns.Get("useBags") then
          return "|cff40ff40have|r"
        end
        return Gold(r.paperPrice)
      end },
    { key = "use", label = "Total", width = 84, sort = function(r) return r.perUse end,
      text = function(r) return Gold(r.perUse) end },
    { key = "gain", label = "Favor", width = 48, sort = function(r) return r.gain end,
      text = function(r) return tostring(r.gain) .. (r.favorGuess and "|cff808080?|r" or "") end,
      tip = "A ? marks Favor ItemTree only predicts; ARL corrects it the first time you hand one in." },
    { key = "per", label = "Per Favor", width = 84, sort = function(r) return r.perGain end,
      text = function(r) return f.thirds and f.thirds(r.perGain) or Gold(r.perGain) end },
    Goal.PlanColumn(),
  }
  f = Goal.New(parent, spec)
  spend = SpendList(f, "favor-shop", "Favor", L.Shop)
  return f
end

-------------------------------------------------------------------------------
-- The view
-------------------------------------------------------------------------------

local COINS = {
  { key = "tickets", text = "Prize Tickets", build = BuildTickets },
  { key = "favor", text = "Merchant's Favor", build = BuildFavor },
}

local function Build(parent)
  local v = CreateFrame("Frame", nil, parent)
  local panels = {}
  local opts = {}
  for _, c in ipairs(COINS) do
    opts[#opts + 1] = { c.key, c.text }
  end
  local holder = CreateFrame("Frame", nil, v)
  holder:SetPoint("TOPLEFT", 0, -28)
  holder:SetPoint("BOTTOMRIGHT")
  local switch
  local function Pick(key)
    ns.char.sub.coins = key
    for _, c in ipairs(COINS) do
      if c.key == key and not panels[key] then
        panels[key] = c.build(holder)
        panels[key]:SetAllPoints(holder)
      end
      if panels[c.key] then
        panels[c.key]:SetShown(c.key == key)
      end
    end
    switch.Set(key)
  end
  switch = W.Segmented(v, opts, Pick)
  switch:SetPoint("TOPLEFT")
  function v.Refresh()
    local p = panels[ns.char.sub.coins or "tickets"]
    if p and p:IsShown() then
      p.Refresh()
    end
  end
  function v.Ids()
    local p = panels[ns.char.sub.coins or "tickets"]
    return p and p.Ids and p.Ids() or {}
  end
  Pick(ns.char.sub.coins or "tickets")
  return v
end

ns.Tab.Register({ key = "coins", title = "Currencies", build = Build })
