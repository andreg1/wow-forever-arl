-- Professions: Crafts (what your recipes earn), Recipes (what to learn from
-- the auction house), Gathering (what your gathering is worth). A filter at
-- the top picks one of your professions or all of them.
local _, ns = ...
local T, U, W, P, C = ns.Theme, ns.U, ns.W, ns.Prices, ns.Costs
local PR, Common = ns.Professions, ns.Common

local function Gold(v)
  return v and U.Money(v) or "|cff808080—|r"
end

local function LineName(line)
  local mine = PR.Mine()[line]
  return mine and mine.name or (PR.LINES[line] and PR.LINES[line][1]) or "?"
end

local function Pct(v)
  if not v then
    return "|cff808080—|r"
  end
  local hex = v > 0 and T.Hex(T.GAIN) or T.Hex(T.LOSS)
  return ("%s%+d%%|r"):format(hex, math.floor(v * 100 + 0.5))
end

local function MaterialsTip(tt, r)
  local yield = r.yield or 1
  tt:AddLine(yield > 1 and ("One craft makes %g:"):format(yield) or "One craft:", 0.8, 0.8, 0.8)
  for _, re in ipairs(r.re or {}) do
    C.Explain(tt, C.Node(re[1]), re[2] or 1, "  ")
  end
end

-------------------------------------------------------------------------------
-- The lists' columns
-------------------------------------------------------------------------------

local CRAFT_COLS = {
  { key = "name", label = "Craft", kind = "item",
    sub = function(r)
      local diff = r.difficulty and PR.DIFF_COLORS[r.difficulty]
      local dot = diff and (W.Dot(diff) .. " ") or ""
      return ("%s%s%s · %s listed"):format(dot, LineName(r.line), r.yield > 1 and (" · makes " .. r.yield) or "",
        r.listed and BreakUpLargeNumbers(r.listed) or "?")
    end,
    sort = function(r) return U.ItemName(r.id) end },
  { key = "cost", label = "Cost", width = 80, sort = function(r) return r.cost end,
    text = function(r) return Gold(r.cost) end, tip = "The materials of one, each its cheapest way." },
  { key = "value", label = "Sells for", width = 80, sort = function(r) return r.value end,
    text = function(r) return Gold(r.value) end, tip = "The lowest price listed, after the auction house's cut." },
  { key = "profit", label = "Profit", width = 88, chip = true, desc = true,
    sort = function(r) return r.profit end, text = function(r) return ns.W.Signed(r.profit) end,
    gain = function(r) return r.profit and r.profit > 0 end },
  { key = "margin", label = "Margin", width = 56, desc = true, sort = function(r) return r.margin end,
    text = function(r) return Pct(r.margin) end },
}

local RECIPE_COLS = {
  { key = "name", label = "Recipe", kind = "item",
    sub = function(r)
      local need = r.need and ("needs %d"):format(r.need) or "skill ?"
      local tone = r.learnable and "|cff40ff40" or "|cffff9a40"
      return ("%s · %s%s|r (you %d) · teaches %s"):format(LineName(r.line), tone, need, r.rank or 0,
        U.ItemName(r.r.out))
    end,
    sort = function(r) return U.ItemName(r.id) end },
  { key = "price", label = "Price", width = 80, sort = function(r) return r.price end,
    text = function(r) return Gold(r.price) end },
  { key = "profit", label = "Per craft", width = 88, chip = true, desc = true,
    sort = function(r) return r.profit end, text = function(r) return ns.W.Signed(r.profit) end,
    gain = function(r) return r.profit and r.profit > 0 end,
    tip = "What one craft of what it teaches earns at today's prices." },
  { key = "payback", label = "Pays back", width = 74, sort = function(r) return r.payback end,
    text = function(r)
      return r.payback and ("%d craft%s"):format(r.payback, r.payback == 1 and "" or "s") or "|cff808080—|r"
    end, tip = "Crafts of it, at today's profit, that earn the recipe's price back." },
}

local GATHER_COLS = {
  { key = "name", label = "Material", kind = "item",
    sub = function(r)
      local tone = r.can and "|cff40ff40" or "|cffff9a40"
      return ("%s · %s%d|r · %s listed"):format(LineName(r.line), tone, r.skill,
        r.listed and BreakUpLargeNumbers(r.listed) or "?")
    end,
    sort = function(r) return U.ItemName(r.id) end },
  { key = "value", label = "Sells for", width = 80, desc = true, sort = function(r) return r.value end,
    text = function(r) return Gold(r.value) end, tip = "The lowest price listed, after the auction house's cut." },
  { key = "bar", label = "Smelted", width = 80, desc = true, sort = function(r) return r.barValue end,
    text = function(r)
      if not r.bar then
        return ""
      end
      local text = Gold(r.barValue)
      return r.smelt and (W.ARROW_UP .. text) or text
    end, tip = "Ore only: what it's worth smelted into bars, per ore (after the cut). Marked when smelting pays more." },
}

-------------------------------------------------------------------------------
-- The view
-------------------------------------------------------------------------------

local SUBS = {
  { key = "crafts", text = "Crafts", tip = "What the recipes you know earn." },
  { key = "recipes", text = "Recipes", tip = "Recipes for sale that teach you something new." },
  { key = "gather", text = "Gathering", tip = "What your gathering is worth." },
}

local function Build(parent)
  local v = CreateFrame("Frame", nil, parent)
  local sub = ns.char.sub.prof or "crafts"
  local filter = ns.char.sub.profLine or "all"

  local switch = W.Segmented(v, (function()
    local o = {}
    for _, s in ipairs(SUBS) do
      o[#o + 1] = { s.key, s.text, s.tip }
    end
    return o
  end)(), function(key)
    sub = key
    ns.char.sub.prof = key
    v.Refresh()
  end)
  switch:SetPoint("TOPLEFT")
  switch.Set(sub)

  local lineSwitch = W.Segmented(v, { { "all", "All" } }, function(key)
    filter = key
    ns.char.sub.profLine = key
    v.Refresh()
  end)
  lineSwitch:SetPoint("LEFT", switch, "RIGHT", 12, 0)

  local full = W.Button(v, "Full scan", 70, 20, function()
    if P.FullScan() then
      ns.Tab.Status()
    end
  end)
  full:SetPoint("TOPRIGHT", 0, -1)
  W.Tip(full, "Full scan", "Reads every auction (an empty search, page by page). Slower than Refresh prices, but "
    .. "prices everything at once: handy for long recipe lists.")

  local card = CreateFrame("Frame", nil, v)
  card:SetPoint("TOPLEFT", 0, -28)
  card:SetPoint("TOPRIGHT", 0, -28)
  card:SetHeight(24)
  W.Fill(card, T.CARD)
  local note = W.Text(card, "ARLEAHFontHighlightSmall")
  note:SetPoint("LEFT", 8, 0)
  note:SetPoint("RIGHT", -300, 0)
  local onlyProfit = W.Toggle(card, "Only profitable", 140, function()
    return ns.char.profOnlyProfit
  end, function(on)
    ns.char.profOnlyProfit = on
    v.Refresh()
  end)
  onlyProfit:SetPoint("RIGHT", -150, 0)
  local hideGrey = W.Toggle(card, "Hide grey", 140, function()
    return ns.char.profHideGrey
  end, function(on)
    ns.char.profHideGrey = on
    v.Refresh()
  end, "Crafts: hide recipes that no longer give skill. Recipes: hide those you can't learn yet.")
  hideGrey:SetPoint("RIGHT", -4, 0)

  local lists = {}
  local function Tooltip(tt, r)
    Common.ItemTip(tt, r.id, function()
      tt:AddLine("ARL", T.TITLE[1], T.TITLE[2], T.TITLE[3])
      Common.PriceLine(tt, r.id)
      if sub == "crafts" then
        tt:AddLine(" ")
        MaterialsTip(tt, r.r)
        if r.r.captured then
          tt:AddLine("Recipe read from your trade skill window.", 0.4, 1, 0.4)
        end
      elseif sub == "recipes" then
        tt:AddLine(" ")
        tt:AddLine("Teaches " .. (r.r.name or U.ItemName(r.r.out)) .. ":", 0.8, 0.8, 0.8)
        MaterialsTip(tt, r.r)
      elseif r.bar then
        Common.PriceLine(tt, r.bar, "Its bar")
      end
      tt:AddLine("Click: search in Auctionator. Shift-click: link.", 0.5, 0.5, 0.5)
    end)
  end
  local function Click(r)
    local names = { U.ItemName(r.id) }
    if sub == "crafts" then
      for _, re in ipairs(r.r.re or {}) do
        local n = C.Node(re[1])
        if n and n.src == "buy" then
          names[#names + 1] = U.ItemName(re[1])
        end
      end
    end
    ns.Bridges.Auctionator.Search(names)
  end
  for key, cols in pairs({ crafts = CRAFT_COLS, recipes = RECIPE_COLS, gather = GATHER_COLS }) do
    local l = ns.List.New(v, "prof-" .. key, cols, { tooltip = Tooltip, onClick = Click })
    l:SetPoint("TOPLEFT", card, "BOTTOMLEFT", 0, -6)
    l:SetPoint("BOTTOMRIGHT")
    l:Hide()
    lists[key] = l
  end

  local function Lines(mine)
    if filter == "all" or not mine[tonumber(filter) or 0] then
      return nil
    end
    return { [tonumber(filter)] = true }
  end

  function v.Refresh()
    local mine = PR.Mine()
    -- the profession filter: All + yours that fit this list
    local opts = { { "all", "All" } }
    for line, info in pairs(mine) do
      local kind = PR.LINES[line][2]
      if (sub == "gather") == (kind == "gather") and (kind ~= "gather" or PR.GATHER[line]) then
        opts[#opts + 1] = { tostring(line), info.name or PR.LINES[line][1] }
      end
    end
    table.sort(opts, function(a, b)
      if a[1] == "all" then
        return true
      elseif b[1] == "all" then
        return false
      end
      return a[2] < b[2]
    end)
    lineSwitch.Rebuild(opts)
    local found = false
    for _, o in ipairs(opts) do
      found = found or o[1] == filter
    end
    if not found then
      filter = "all"
    end
    lineSwitch.Set(filter)
    switch.Set(sub)
    for key, l in pairs(lists) do
      l:SetShown(key == sub)
    end
    onlyProfit:SetShown(sub ~= "gather")
    hideGrey:SetShown(sub ~= "gather")
    local lines = Lines(mine)
    local rows, empty
    if sub == "crafts" then
      rows = {}
      for _, r in ipairs(PR.Crafts(lines)) do
        if not (ns.char.profOnlyProfit and not (r.profit and r.profit > 0))
          and not (ns.char.profHideGrey and r.difficulty == 1) then
          rows[#rows + 1] = r
        end
      end
      empty = next(mine) and "No crafts priced yet: press Refresh prices. Open your profession window once so ARL "
        .. "reads your recipes (ItemTree adds the rest)." or "You have no crafting profession."
      note:SetText(("%d recipes · materials at their cheapest: auction, vendor or your own craft"):format(#rows))
    elseif sub == "recipes" then
      rows = {}
      for _, r in ipairs(PR.Learnable(lines)) do
        if not (ns.char.profOnlyProfit and not (r.profit and r.profit > 0))
          and not (ns.char.profHideGrey and not r.learnable) then
          rows[#rows + 1] = r
        end
      end
      empty = ns.Bridges.ItemTree.Present() and "No recipe for your professions is listed (press Refresh prices)."
        or "Which items teach which recipe comes from ItemTree, which isn't loaded."
      note:SetText(("%d recipes for sale you don't know"):format(#rows))
    else
      rows = PR.Gathering(lines)
      empty = "You have no gathering profession ARL prices (Herbalism, Mining, Skinning)."
      note:SetText("What a gathered material sells for; ore also smelted.")
    end
    for _, r in ipairs(rows) do
      r.dim = (sub == "gather" and not r.can) or (sub == "recipes" and not r.learnable) or nil
    end
    -- the default order: the most profit first
    local l = lists[sub]
    if not ns.char.sort[l.id] then
      local key = sub == "gather" and "value" or "profit"
      table.sort(rows, function(a, b)
        local va, vb = a[key], b[key]
        if (va ~= nil) ~= (vb ~= nil) then
          return va ~= nil
        end
        if va and vb and va ~= vb then
          return va > vb
        end
        return (a.id or 0) < (b.id or 0)
      end)
    end
    l.SetRows(rows, empty)
  end

  function v.Ids()
    return PR.Ids(sub)
  end
  ns.Script(v, "OnShow", function()
    ns.Call(v.Refresh)
  end)
  return v
end

ns.Tab.Register({ key = "prof", title = "Professions", build = Build })
