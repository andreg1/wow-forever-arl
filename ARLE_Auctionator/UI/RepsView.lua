-- Reps: the cheapest way to a reputation, one goal panel per faction (a
-- switch at the top picks it). New reputations add a spec to REPS.
local _, ns = ...
local T, U, W, P, C = ns.Theme, ns.U, ns.W, ns.Prices, ns.Costs
local D, L, Goal, Common = ns.Darkmoon, ns.Logistics, ns.Goal, ns.Common

local function Gold(v)
  return v and U.Money(v) or "|cff808080—|r"
end

local function Orange(text)
  return "|cffff9a40" .. text .. "|r"
end

-- Opens Auctionator on what a row buys: the item, or a craft's bought materials.
local function SearchRow(id, node)
  local names = {}
  if node and node.src == "craft" then
    for _, part in ipairs(node.parts) do
      if part.node.src == "buy" then
        names[#names + 1] = U.ItemName(part.id)
      end
    end
  end
  if #names == 0 then
    names[1] = U.ItemName(id)
  end
  ns.Bridges.Auctionator.Search(names)
end

-------------------------------------------------------------------------------
-- Darkmoon Faire (shared with the Coins view's Prize Tickets)
-------------------------------------------------------------------------------

local DMF = {}
ns.DarkmoonSpec = DMF

function DMF.Sub(r)
  if r.blocked then
    return Orange(r.blocked)
  end
  if r.kind == "deck" then
    return r.via == "cards" and "card deck · cheaper as its 8 cards" or "card deck · Professor Thaddeus Paleo"
  elseif r.kind == "fortune" then
    return "fortune · travel to " .. (r.place or "?")
  end
  return ("Tier %d · %dx · %s · %s"):format(r.tier, r.qty, r.by, C.How(r.node))
end

function DMF.Tooltip(tt, r)
  Common.ItemTip(tt, r.id, function()
    tt:AddLine("ARL", T.TITLE[1], T.TITLE[2], T.TITLE[3])
    if r.kind == "turnin" then
      tt:AddDoubleLine("Hand in", ("%dx for %d ticket%s, %d reputation"):format(r.qty, r.tickets,
        r.tickets == 1 and "" or "s", r.rep), 0.8, 0.8, 0.8, 1, 1, 1)
      tt:AddDoubleLine("Offered", ("until %s %d · level %d+"):format(U.ReactionName(r.cap >= 3000 and 5 or 4),
        r.cap >= 3000 and r.cap - 3000 or r.cap, r.level), 0.8, 0.8, 0.8, 1, 1, 1)
      if r.learned then
        tt:AddLine("Count and tickets read in game.", 0.4, 1, 0.4)
      end
      tt:AddLine(" ")
      C.Explain(tt, r.node, r.qty)
    elseif r.kind == "deck" then
      tt:AddDoubleLine("Hand in", ("the deck: %d reputation, no cap"):format(r.rep), 0.8, 0.8, 0.8, 1, 1, 1)
      Common.PriceLine(tt, r.id, "The deck")
      tt:AddDoubleLine("Its 8 cards", Gold(r.cardsCost), 0.8, 0.8, 0.8, 1, 1, 1)
    else
      tt:AddDoubleLine("Hand in", ("travel to %s: %d reputation"):format(r.place or "?", r.rep), 0.8, 0.8, 0.8, 1,
        1, 1)
    end
    tt:AddLine(" ")
    Common.PriceLine(tt, r.id)
    if (r.have or 0) > 0 then
      tt:AddDoubleLine("You have", r.have, 0.8, 0.8, 0.8, 1, 1, 1)
    end
    if r.plan then
      tt:AddLine(("The plan hands this in %d time%s (#%d in order)."):format(r.plan, r.plan == 1 and "" or "s",
        r.planOrder or 0), T.Accent())
    end
    tt:AddLine("Click: search it in Auctionator. Shift-click: link.", 0.5, 0.5, 0.5)
  end)
end

-- The columns, for gains of `unit` ("Rep" / "Tickets"); frame() gives the panel (its thirds colour the cost).
function DMF.Columns(unit, perLabel, frame)
  return {
    { key = "name", label = "Turn-in", kind = "item", sub = DMF.Sub,
      sort = function(r) return U.ItemName(r.id) end },
    { key = "each", label = "Each", width = 74,
      sort = function(r) return r.node and r.node.cost end,
      text = function(r) return Gold(r.node and r.node.cost) end },
    { key = "use", label = "Per hand-in", width = 84, sort = function(r) return r.perUse end,
      text = function(r) return Gold(r.perUse) end },
    { key = "gain", label = unit, width = 52, sort = function(r) return r.gain end,
      text = function(r) return tostring(r.gain) end },
    { key = "per", label = perLabel, width = 84, sort = function(r) return r.perGain end,
      text = function(r)
        local f = frame()
        return f and f.thirds and f.thirds(r.perGain) or Gold(r.perGain)
      end,
      tip = "Gold per " .. unit:lower() .. ": green the cheapest third, then yellow, then orange." },
    { key = "have", label = "Have", width = 44,
      sort = function(r) return r.have end,
      text = function(r)
        if (r.have or 0) == 0 then
          return "|cff6060600|r"
        end
        return r.have >= (r.qty or 1) and ("|cff40ff40%d|r"):format(r.have) or tostring(r.have)
      end },
    Goal.PlanColumn(),
  }
end

local function BuildDarkmoon(parent)
  local spec = { id = "dmf-rep", unit = "reputation", useWord = "hand-in" }
  local f
  spec.ids = D.Ids
  spec.evaluate = function()
    return D.Rows("rep")
  end
  spec.plan = function(rows, need, budget)
    return D.Plan(rows, "rep", need, budget)
  end
  spec.goals = function(st)
    return Goal.RepGoals(st)
  end
  spec.head = function(st, res)
    local h = Goal.RepHead(st, res, "Darkmoon Faire")
    h.info = D.FaireText()
    -- ticks: where tiers stop, on this standing's bar
    if st then
      h.ticks = {}
      for _, cap in ipairs({ 500, 1100, 1700, 2500, 5500 }) do
        if cap > st.low and cap < st.high then
          h.ticks[#h.ticks + 1] = (cap - st.low) / st.size
        end
      end
    end
    return h
  end
  spec.tooltip = DMF.Tooltip
  spec.action = function(r)
    SearchRow(r.id, r.node)
  end
  spec.extraHead = function(head)
    local pin = W.Button(head, "Map pin", 64, 18, function()
      D.Pin()
    end)
    pin:SetPoint("TOPLEFT", 380, -24)
    W.Tip(pin, "Map pin", "Puts a pin on the Faire's site on your map.")
  end
  spec.empty = function()
    return "No turn-ins priced yet: press Refresh prices."
  end
  spec.columns = DMF.Columns("Rep", "Per rep", function()
    return f
  end)
  f = Goal.New(parent, spec)
  return f
end

-------------------------------------------------------------------------------
-- The supply camp
-------------------------------------------------------------------------------

local function CampSub(r)
  if r.blocked then
    return Orange(r.blocked)
  end
  if r.kind == "writ" then
    local guess = r.countGuess and "?" or ""
    return ("%s · %d%sx %s · %s"):format(L.RowWords(r), r.qty, guess, U.ItemName(r.item), C.How(r.node))
  elseif r.kind == "receipt" then
    return ("15 Favor (%s each) + an empty crate%s"):format(Gold(r.perFavor),
      (r.cratesHeld or 0) > 0 and (" (you have %d)"):format(r.cratesHeld) or "")
  end
  return "Shipping Label: its quest pays " .. BreakUpLargeNumbers(r.rep) .. " reputation"
end

local function CampTooltip(tt, r)
  Common.ItemTip(tt, r.id, function()
    tt:AddLine("ARL", T.TITLE[1], T.TITLE[2], T.TITLE[3])
    tt:AddDoubleLine("Reputation", r.rep .. (r.repGuess and " (predicted)" or ""), 0.8, 0.8, 0.8, 1, 1, 1)
    if r.kind == "writ" then
      Common.PriceLine(tt, r.id, "The writ")
      tt:AddLine(" ")
      tt:AddLine(("Asks %d%s:"):format(r.qty, r.countGuess and " (count not confirmed yet)" or ""), 0.8, 0.8, 0.8)
      C.Explain(tt, r.node, r.qty)
      if r.done then
        tt:AddLine("Done today.", 1, 0.6, 0.25)
      end
    elseif r.kind == "receipt" then
      tt:AddLine("A Forged Delivery Receipt (15 Merchant's Favor) turns an empty Waylaid Crate into 50 reputation, "
        .. "Friendly to Exalted.", 0.8, 0.8, 0.8, true)
      tt:AddDoubleLine("Favor at", Gold(r.perFavor) .. " each (the cheapest crate's)", 0.8, 0.8, 0.8, 1, 1, 1)
      tt:AddDoubleLine("Empty crate", Gold(r.crateCost), 0.8, 0.8, 0.8, 1, 1, 1)
    else
      Common.PriceLine(tt, r.id)
      tt:AddLine("Deliver it at the trade hub: QuestieDB says the quest pays this much reputation (ItemTree only "
        .. "counts its Favor).", 0.8, 0.8, 0.8, true)
    end
    if r.plan then
      tt:AddLine(("In the plan: %dx."):format(r.plan), T.Accent())
    end
    tt:AddLine("Click: search it in Auctionator. Shift-click: link.", 0.5, 0.5, 0.5)
  end)
end

local function BuildCamp(parent)
  local f
  local spec = { id = "camp-rep", unit = "reputation", useWord = "turn-in" }
  spec.ids = L.Ids
  spec.evaluate = L.RepRows
  spec.plan = L.PlanRep
  spec.goals = Goal.RepGoals
  spec.head = function(st, res)
    local h = Goal.RepHead(st, res, L.CampName())
    h.info = ("Data: %s · writs %s"):format(L.Load().source or "|cffff9a40none (needs ItemTree or QuestieDB)|r",
      "once a day each")
    return h
  end
  spec.tooltip = CampTooltip
  spec.action = function(r)
    SearchRow(r.kind == "writ" and r.item or r.id, r.node)
  end
  spec.empty = function()
    if not L.Load().source then
      return "The supply camp's data comes from ItemTree (or QuestieDB): neither is loaded."
    end
    return "No writs priced yet: press Refresh prices."
  end
  spec.columns = {
    { key = "name", label = "Writ", kind = "item", sub = CampSub, sort = function(r) return U.ItemName(r.id) end },
    { key = "paper", label = "Paper", width = 74, sort = function(r) return r.paperPrice end,
      text = function(r)
        if (r.have or 0) > 0 and ns.Get("useBags") then
          return "|cff40ff40have|r"
        end
        return Gold(r.paperPrice)
      end },
    { key = "use", label = "Total", width = 84, sort = function(r) return r.perUse end,
      text = function(r) return Gold(r.perUse) end },
    { key = "gain", label = "Rep", width = 52, sort = function(r) return r.gain end,
      text = function(r) return tostring(r.gain) .. (r.repGuess and "|cff808080?|r" or "") end },
    { key = "per", label = "Per rep", width = 84, sort = function(r) return r.perGain end,
      text = function(r) return f.thirds and f.thirds(r.perGain) or Gold(r.perGain) end },
    Goal.PlanColumn(),
  }
  f = Goal.New(parent, spec)
  return f
end

-------------------------------------------------------------------------------
-- The view
-------------------------------------------------------------------------------

local REPS = {
  { key = "dmf", text = "Darkmoon Faire", build = BuildDarkmoon },
  { key = "camp", text = function() return L.CampName() end, build = BuildCamp },
}

local function Build(parent)
  local v = CreateFrame("Frame", nil, parent)
  local panels = {}
  local opts = {}
  for _, r in ipairs(REPS) do
    opts[#opts + 1] = { r.key, type(r.text) == "function" and r.text() or r.text }
  end
  local switch
  local holder = CreateFrame("Frame", nil, v)
  holder:SetPoint("TOPLEFT", 0, -28)
  holder:SetPoint("BOTTOMRIGHT")
  local function Pick(key)
    ns.char.sub.reps = key
    for _, r in ipairs(REPS) do
      if r.key == key and not panels[key] then
        panels[key] = r.build(holder)
        panels[key]:SetAllPoints(holder)
      end
      if panels[r.key] then
        panels[r.key]:SetShown(r.key == key)
      end
    end
    switch.Set(key)
  end
  switch = W.Segmented(v, opts, Pick)
  switch:SetPoint("TOPLEFT", 0, 0)
  function v.Refresh()
    local p = panels[ns.char.sub.reps or "dmf"]
    if p and p:IsShown() then
      p.Refresh()
    end
  end
  function v.Ids()
    local p = panels[ns.char.sub.reps or "dmf"]
    return p and p.Ids and p.Ids() or {}
  end
  Pick(ns.char.sub.reps or "dmf")
  return v
end

ns.Tab.Register({ key = "reps", title = "Reputations", build = Build })
