-- Deals: auctions worth buying (under the vendor price, or well under the
-- usual price), and Trends: every item ARL has prices for, with its chart.
--
-- One list on the left, one item on the right: its price history chart, the
-- numbers that matter, and its buttons. Click a row to show it there.
local _, ns = ...
local T, U, W, P, H = ns.Theme, ns.U, ns.W, ns.Prices, ns.History
local D, Common = ns.Deals, ns.Common

local PANE_W = 272

local function Gold(v)
  return v and U.Money(v) or "|cff808080—|r"
end

local function Pct(v)
  if not v then
    return "|cff808080—|r"
  end
  local hex = v < 0 and T.Hex(T.GAIN) or v > 0 and T.Hex(T.LOSS) or "|cff9aa0aa"
  return ("%s%+d%%|r"):format(hex, math.floor(v * 100 + (v < 0 and -0.5 or 0.5)))
end

local function Checked(row)
  if row.checked then
    return ("checked %s ago"):format(U.Ago(row.checked))
  end
  return "|cffffa840not checked|r"
end

-------------------------------------------------------------------------------
-- Columns
-------------------------------------------------------------------------------

local DEAL_COLS = {
  { key = "name", label = "Item", kind = "item",
    sub = function(r)
      local kind = r.kind == "vendor" and "|cff66bbffVendor|r" or "|cffe8c55aResale|r"
      return ("%s · %s listed · %s"):format(kind, r.listed and BreakUpLargeNumbers(r.listed) or "?", Checked(r))
    end,
    sort = function(r) return U.ItemName(r.id) end },
  { key = "price", label = "Each", width = 74, sort = function(r) return r.price end,
    text = function(r) return Gold(r.price) end, tip = "The cheapest one now (from the scan, or the live check)." },
  { key = "ref", label = "Worth", width = 74, sort = function(r) return r.ref end,
    text = function(r) return Gold(r.ref) end,
    tip = "Vendor: what a vendor pays. Resale: its usual lowest price over the last two weeks." },
  { key = "pct", label = "Under", width = 48, desc = true, sort = function(r) return r.pct end,
    text = function(r) return ("%d%%"):format(math.floor(r.pct * 100 + 0.5)) end },
  { key = "qty", label = "Buy", width = 40, sort = function(r) return r.checked and r.qty or nil end,
    text = function(r) return r.checked and tostring(r.qty) or "|cff808080?|r" end,
    tip = "How many are worth buying, after a live check." },
  { key = "profit", label = "Profit", width = 82, chip = true, desc = true,
    sort = function(r) return r.checked and r.profit or r.upto end,
    text = function(r)
      if r.checked then
        return W.Signed(r.profit)
      end
      return "|cff9aa0aaup to|r " .. U.Money(r.upto)
    end,
    gain = function(r) return r.checked and r.profit > 0 end,
    tip = "Checked: what buying them earns (vendor: sold to a vendor; resale: sold again after the cut). Not "
      .. "checked: as if all listed were at the cheapest price." },
}

local TREND_COLS = {
  { key = "name", label = "Item", kind = "item",
    sub = function(r)
      return ("%d day%s in two weeks · %s listed"):format(r.days, r.days == 1 and "" or "s",
        r.listed and BreakUpLargeNumbers(r.listed) or "?")
    end,
    sort = function(r) return U.ItemName(r.id) end },
  { key = "now", label = "Now", width = 74, sort = function(r) return r.now end,
    text = function(r) return Gold(r.now) end, tip = "Today's lowest price (or the last one seen)." },
  { key = "usual", label = "Usual", width = 74, sort = function(r) return r.usual end,
    text = function(r) return Gold(r.usual) end, tip = "The median of the daily lowest prices, last two weeks." },
  { key = "change", label = "Change", width = 60, sort = function(r) return r.change end,
    text = function(r) return Pct(r.change) end, tip = "Now against usual." },
}

-------------------------------------------------------------------------------
-- The item pane: chart, lines, buttons
-------------------------------------------------------------------------------

local function Pane(parent)
  local p = CreateFrame("Frame", nil, parent)
  W.Fill(p, T.CARD)
  p.icon = W.Icon(p, 26)
  p.icon.Place("TOPLEFT", p, "TOPLEFT", 8, -8)
  p.name = W.Text(p, "ARLEAHFontHighlight")
  p.name:SetPoint("TOPLEFT", 44, -9)
  p.name:SetPoint("RIGHT", -8, 0)
  p.name:SetWordWrap(false)
  p.sub = W.Text(p, "ARLEAHFontTiny")
  p.sub:SetPoint("TOPLEFT", p.name, "BOTTOMLEFT", 0, -3)
  p.sub:SetPoint("RIGHT", -8, 0)
  p.chart = ns.Chart.New(p)
  p.chart:SetPoint("TOPLEFT", 6, -42)
  p.chart:SetPoint("TOPRIGHT", -6, -42)
  p.chart:SetHeight(140)

  -- text lines, written like a tooltip (AddLine / AddDoubleLine), so the models' explanations fit here too
  local pool, used = {}, 0
  local y0 = -190
  local function Line()
    used = used + 1
    local l = pool[used]
    if not l then
      l = { left = W.Text(p, "ARLEAHFontHighlightSmall"), right = W.Text(p, "ARLEAHFontHighlightSmall", "RIGHT") }
      pool[used] = l
    end
    return l
  end
  local y
  function p:Clear()
    for i = 1, #pool do
      pool[i].left:Hide()
      pool[i].right:Hide()
    end
    used, y = 0, y0
  end
  function p:AddDoubleLine(a, b, lr, lg, lb, rr, rg, rb)
    local l = Line()
    l.left:ClearAllPoints()
    l.left:SetPoint("TOPLEFT", 10, y)
    l.left:SetWidth(PANE_W - 20)
    l.left:SetWordWrap(false)
    l.left:SetText(a or "")
    l.left:SetTextColor(lr or 0.6, lg or 0.6, lb or 0.6)
    l.left:Show()
    l.right:ClearAllPoints()
    l.right:SetPoint("TOPRIGHT", -10, y)
    l.right:SetText(b or "")
    l.right:SetTextColor(rr or 1, rg or 1, rb or 1)
    l.right:Show()
    y = y - 14
  end
  function p:AddLine(text, r, g, b, wrap)
    local l = Line()
    l.left:ClearAllPoints()
    l.left:SetPoint("TOPLEFT", 10, y)
    l.left:SetWidth(PANE_W - 20)
    l.left:SetWordWrap(wrap and true or false)
    l.left:SetText(text or "")
    l.left:SetTextColor(r or 1, g or 1, b or 1)
    l.left:Show()
    l.right:Hide()
    local hgt = wrap and (l.left:GetStringHeight() or 12) or 12
    y = y - math.max(12, hgt) - 2
  end
  p:Clear()

  p.b1 = W.Button(p, "", 80, 20)
  p.b1:SetPoint("BOTTOMLEFT", 8, 8)
  p.b2 = W.Button(p, "", 80, 20)
  p.b2:SetPoint("LEFT", p.b1, "RIGHT", 4, 0)
  p.b3 = W.Button(p, "", 70, 20)
  p.b3:SetPoint("BOTTOMRIGHT", -8, 8)
  W.Tip(p.b3, "Hide", "Never list this item as a deal (/arl ah unhide brings them all back).")
  return p
end

-- The chart for an item, with reference lines.
local function ShowChart(pane, id, refs)
  local d, pr, q = H.Series(id)
  pane.chart.Set(#d > 0 and d or nil, pr, q, refs)
end

local function Header(pane, id, sub)
  local i = U.Item(id)
  pane.icon.SetItem(id)
  local c = i.quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[i.quality]
  pane.name:SetText(i.name or "...")
  if c then
    pane.name:SetTextColor(c.r, c.g, c.b)
  else
    pane.name:SetTextColor(1, 1, 1)
  end
  pane.sub:SetText(sub or "")
end

-------------------------------------------------------------------------------
-- The view
-------------------------------------------------------------------------------

local SUBS = {
  { "deals", "Deals", "Auctions worth buying: under the vendor price, or well under the usual price." },
  { "trends", "Trends", "Every item ARL has prices for, with its history." },
}
local KINDS = {
  { "all", "All" },
  { "vendor", "Vendor", "Under what a vendor pays: a sure profit." },
  { "resale", "Resale", "Well under the usual price: worth reselling, not a sure thing." },
}

local function Build(parent)
  local v = CreateFrame("Frame", nil, parent)
  local sub = ns.char.sub.deals or "deals"
  local kind = ns.char.sub.dealKind or "all"
  local search = ""
  local selected = {} -- sub -> id

  local switch = W.Segmented(v, SUBS, function(key)
    sub = key
    ns.char.sub.deals = key
    v.Refresh()
  end)
  switch:SetPoint("TOPLEFT")

  local scan = W.Button(v, "Scan", 60, 20, function()
    if D.Scan() then
      ns.Tab.Status()
    end
  end)
  scan:SetPoint("TOPRIGHT", 0, -1)
  W.Tip(scan, "Scan", "Reads every auction (a full scan, page by page), keeps today's prices for the trends, then "
    .. "checks the most promising deals' live listings.")
  local check = W.Button(v, "Check", 60, 20, function()
    if D.Check(D.CHECK_TOP, kind ~= "all" and kind or nil) > 0 then
      ns.Tab.Status()
    end
  end)
  check:SetPoint("RIGHT", scan, "LEFT", -4, 0)
  W.Tip(check, "Check", ("Reads the live listings of the next %d deals not checked yet (one search each): how many "
    .. "are really worth buying, and the profit, auction by auction."):format(D.CHECK_TOP))

  -- the card: a line of text, then the deals' filter and smallest profit, or the trends' search
  local card = CreateFrame("Frame", nil, v)
  card:SetPoint("TOPLEFT", 0, -28)
  card:SetPoint("TOPRIGHT", 0, -28)
  card:SetHeight(24)
  W.Fill(card, T.CARD)
  local note = W.Text(card, "ARLEAHFontHighlightSmall")
  note:SetPoint("LEFT", 8, 0)
  note:SetPoint("RIGHT", -330, 0)
  note:SetWordWrap(false)
  local kinds = W.Segmented(card, KINDS, function(key)
    kind = key
    ns.char.sub.dealKind = key
    v.Refresh()
  end, 20)
  local minBox = W.GoldBox(card, 56, function()
    return ns.Get("dealMinProfit")
  end, function(c)
    ns.Set("dealMinProfit", math.max(1, c))
  end, "gold")
  minBox:SetPoint("RIGHT", -2, 0)
  local minLabel = W.Text(card, "ARLEAHFontDisableSmall", "RIGHT")
  minLabel:SetPoint("RIGHT", minBox, "LEFT", -4, 0)
  minLabel:SetText("At least")
  kinds:SetPoint("RIGHT", minLabel, "LEFT", -10, 0)
  W.Tip(minBox, "Smallest deal", "A deal must earn at least this much (after a live check) to be listed.")
  local searchBox = W.SearchBox(card, 180, function(text)
    search = (text or ""):lower()
    v.Refresh()
  end, "Search by name")
  searchBox:SetPoint("RIGHT", -2, 0)

  -- the pane, the lists, the footer
  local pane = Pane(v)
  pane:SetPoint("TOPRIGHT", card, "BOTTOMRIGHT", 0, -6)
  pane:SetPoint("BOTTOMRIGHT")
  pane:SetWidth(PANE_W)

  local foot = CreateFrame("Frame", nil, v)
  foot:SetPoint("BOTTOMLEFT")
  foot:SetPoint("BOTTOMRIGHT", pane, "BOTTOMLEFT", -8, 0)
  foot:SetHeight(24)
  local footText = W.Text(foot, "ARLEAHFontHighlightSmall")
  footText:SetPoint("LEFT", 4, 0)
  footText:SetPoint("RIGHT", -150, 0)
  footText:SetWordWrap(false)
  local buyAll = W.Button(foot, "Buy vendor deals", 130, 20)
  buyAll:SetPoint("RIGHT", 0, 0)
  W.Primary(buyAll)
  W.Tip(buyAll, "Buy vendor deals", "Puts every checked vendor deal on the shopping list, each capped under its "
    .. "vendor price: Buy next buys them one press at a time, each searched live first. Resale deals go one by one, "
    .. "from the panel on the right (they're a judgement call).")

  local rowsNow = {}
  local lists = {}
  local function Tooltip(tt, r)
    Common.ItemTip(tt, r.id, function()
      tt:AddLine("ARL", T.TITLE[1], T.TITLE[2], T.TITLE[3])
      if sub == "deals" then
        D.Explain(tt, r)
      else
        Common.PriceLine(tt, r.id)
      end
      tt:AddLine("Click: show it on the right. Shift-click: link.", 0.5, 0.5, 0.5)
    end)
  end
  local function Click(r)
    selected[sub] = r.id
    v.Refresh()
  end
  lists.deals = ns.List.New(v, "deals", DEAL_COLS, { tooltip = Tooltip, onClick = Click })
  lists.trends = ns.List.New(v, "trends", TREND_COLS, { tooltip = Tooltip, onClick = Click })
  for key, l in pairs(lists) do
    l:SetPoint("TOPLEFT", card, "BOTTOMLEFT", 0, -6)
    l:SetPoint("BOTTOMRIGHT", pane, "BOTTOMLEFT", -8, key == "deals" and 28 or 0)
    l:Hide()
  end

  -- the pane for a deal / for a trend row
  local function PaneDeal(row)
    pane:Clear()
    if not row then
      pane.icon.Show2(false)
      pane.name:SetText("")
      pane.sub:SetText("")
      pane.chart.Set(nil, nil, nil, nil, "Pick a deal to see its history.")
      for _, b in ipairs({ pane.b1, pane.b2, pane.b3 }) do
        b:Hide()
      end
      return
    end
    pane.icon.Show2(true)
    Header(pane, row.id, (row.kind == "vendor" and "Vendor deal · " or "Resale deal · ") .. Checked(row))
    local refs = { { row.ref, row.kind == "vendor" and T.BLUE or T.TITLE, row.kind == "vendor" and "vendor"
      or "usual" } }
    if row.checked and row.maxUnit and row.maxUnit > 0 then
      refs[#refs + 1] = { row.maxUnit, T.GAIN, "buy up to" }
    end
    ShowChart(pane, row.id, refs)
    D.Explain(pane, row)
    pane.b1:SetText("Buy")
    pane.b1:Show()
    W.Enable(pane.b1, row.checked and row.qty > 0)
    ns.Script(pane.b1, "OnClick", function()
      local wants, n = D.Wants({ row })
      if n > 0 and ns.Buyer.Load("Deal", wants) then
        ns.Print("%s on the shopping list: press Buy next.", U.ItemName(row.id))
      end
    end)
    pane.b2:SetText(row.checked and "Check again" or "Check")
    pane.b2:Show()
    W.Fit(pane.b2, 80)
    ns.Script(pane.b2, "OnClick", function()
      local l = P.Ladder(row.id)
      if l then
        l.at = -math.huge -- (forces a new read)
      end
      P.Verify({ row.id })
      ns.Tab.Status()
    end)
    pane.b3:SetText("Hide")
    pane.b3:Show()
    ns.Script(pane.b3, "OnClick", function()
      ns.db.hidden[row.id] = true
      D.Dirty()
      v.Refresh()
    end)
  end

  local function PaneTrend(row)
    pane:Clear()
    for _, b in ipairs({ pane.b1, pane.b2, pane.b3 }) do
      b:Hide()
    end
    if not row then
      pane.icon.Show2(false)
      pane.name:SetText("")
      pane.sub:SetText("")
      pane.chart.Set(nil, nil, nil, nil, search ~= "" and "Nothing found." or "No prices kept yet: Scan once.")
      return
    end
    pane.icon.Show2(true)
    local d, pr, q = H.Series(row.id)
    Header(pane, row.id, #d > 0 and ("since %s"):format(date("%b %d", d[1] * 86400)) or "")
    local vendor = U.Vendor(row.id)
    local refs = { { row.usual, T.TITLE, "usual" } }
    if vendor and vendor > 0 then
      refs[#refs + 1] = { vendor, T.BLUE, "vendor" }
    end
    pane.chart.Set(#d > 0 and d or nil, pr, q, refs)
    local lo, hi = math.huge, 0
    for i = 1, #pr do
      lo, hi = math.min(lo, pr[i]), math.max(hi, pr[i])
    end
    local _, _, src, age = P.Get(row.id)
    pane:AddDoubleLine("Lowest now", Gold(row.now) .. (src == "scan" and age and (" |cff9aa0aa" .. U.Ago(age)
      .. "|r") or ""))
    local u, days, uq = H.Usual(row.id)
    pane:AddDoubleLine(("Usual (%d days)"):format(days or 0), Gold(u))
    if #pr > 0 then
      pane:AddDoubleLine("Lowest / highest kept", Gold(lo) .. " / " .. Gold(hi))
    end
    pane:AddDoubleLine("Listed now / usually", (row.listed and BreakUpLargeNumbers(row.listed) or "?") .. " / "
      .. (uq and BreakUpLargeNumbers(uq) or "?"))
    if vendor and vendor > 0 then
      pane:AddDoubleLine("A vendor pays", Gold(vendor))
    end
    pane:AddLine("Lowest asking prices, a point a day (older weeks: a point a week). Asking isn't selling: an "
      .. "item nobody buys keeps its price.", 0.5, 0.5, 0.5, true)
    pane.b1:SetText("Search now")
    W.Fit(pane.b1, 80)
    pane.b1:Show()
    W.Enable(pane.b1, true)
    ns.Script(pane.b1, "OnClick", function()
      local l = P.Ladder(row.id)
      if l then
        l.at = -math.huge
      end
      P.Verify({ row.id })
      ns.Tab.Status()
    end)
    W.Tip(pane.b1, "Search now", "Reads its live listings (one search): today's point and the lowest price, now.")
  end

  -- rows for Trends: every item with history (or a price), filtered by name
  local trendRows, trendDirty = nil, true
  for _, msg in ipairs({ "PRICES", "HISTORY" }) do
    ns.Listen(msg, function()
      trendDirty = true
    end)
  end
  local GetName = C_Item and C_Item.GetItemNameByID or function(id)
    return (GetItemInfo(id))
  end
  local function TrendRows()
    if trendRows and not trendDirty and trendRows.search == search then
      return trendRows
    end
    trendDirty = false
    local rows = { search = search }
    local s = H.Store()
    for _, id in ipairs(H.Ids()) do
      local name = search ~= "" and GetName(id)
      if search == "" or (name and name:lower():find(search, 1, true)) then
        local now = s.lo[id] or P.Price(id)
        local u, days = H.Usual(id)
        local _, q = P.Get(id)
        rows[#rows + 1] = { id = id, now = now, usual = u, change = now and u and (now - u) / u or nil,
          days = (days or 0) + (s.lo[id] and 1 or 0), listed = q }
      end
    end
    trendRows = rows
    return rows
  end

  local function Find(rows, id)
    for _, r in ipairs(rows) do
      if r.id == id then
        return r
      end
    end
  end

  function v.Refresh()
    switch.Set(sub)
    kinds.Set(kind)
    minBox.Refresh()
    for key, l in pairs(lists) do
      l:SetShown(key == sub)
    end
    local deals = sub == "deals"
    kinds:SetShown(deals)
    minBox:SetShown(deals)
    minLabel:SetShown(deals)
    check:SetShown(deals)
    foot:SetShown(deals)
    searchBox:SetShown(not deals)
    local busy = P.Busy()
    local rows
    if deals then
      rows = {}
      for _, r in ipairs(D.Rows()) do
        if kind == "all" or r.kind == kind then
          rows[#rows + 1] = r
        end
      end
      local _, n, total, profit = D.Wants((function()
        local out = {}
        for _, r in ipairs(rows) do
          if r.kind == "vendor" then
            out[#out + 1] = r
          end
        end
        return out
      end)())
      footText:SetText(n > 0 and ("%d checked vendor deal%s: %s for %s, %s profit"):format(n, n == 1 and "" or "s",
        "buy", U.Money(total), U.Money(profit)) or "|cff9aa0aaNo checked vendor deal yet.|r")
      W.Enable(buyAll, n > 0)
      ns.Script(buyAll, "OnClick", function()
        local out = {}
        for _, r in ipairs(rows) do
          if r.kind == "vendor" then
            out[#out + 1] = r
          end
        end
        local wants, k = D.Wants(out)
        if k > 0 and ns.Buyer.Load("Vendor deals", wants) then
          ns.Print("%d vendor deals on the shopping list: press Buy next.", k)
        end
      end)
      local checked = 0
      for _, r in ipairs(rows) do
        if r.checked then
          checked = checked + 1
        end
      end
      local fresh = P.Store().full
      note:SetText(busy == "Full scan" and "Scanning: deals are worked out when it ends."
        or ("%d deal%s, %d checked · last full scan %s"):format(#rows, #rows == 1 and "" or "s", checked,
          fresh > 0 and (U.Ago(time() - fresh) .. " ago") or "never"))
    else
      rows = TrendRows()
      note:SetText(("%d items with prices kept · two weeks a day each, then a week each"):format(#rows))
    end
    for _, r in ipairs(rows) do
      r.plan = r.id == selected[sub] and true or nil
    end
    local l = lists[sub]
    if not deals and not ns.char.sort[l.id] then
      table.sort(rows, function(a, b)
        local ca, cb = a.change, b.change
        if (ca ~= nil) ~= (cb ~= nil) then
          return ca ~= nil
        end
        if ca and cb and ca ~= cb then
          return ca < cb
        end
        return a.id < b.id
      end)
    end
    l.SetRows(rows, deals and (busy and "Searching..." or "No deal right now. Scan reads every auction, then "
      .. "checks the best candidates live.") or "No prices kept yet: Scan once (or Refresh prices on any view).")
    rowsNow = rows
    local row = selected[sub] and Find(rows, selected[sub]) or rows[1]
    if row and not selected[sub] then
      selected[sub] = row.id
      row.plan = true
      l.Paint()
    end
    if deals then
      PaneDeal(row)
    else
      PaneTrend(row)
    end
  end

  function v.Ids()
    local ids = {}
    for i, r in ipairs(rowsNow) do
      if i > 200 then
        break
      end
      ids[#ids + 1] = r.id
    end
    return ids
  end

  ns.Script(v, "OnShow", function()
    ns.Call(v.Refresh)
  end)
  return v
end

ns.Tab.Register({ key = "deals", title = "Deals", build = Build })

ns.Command("unhide", "lists hidden deals again", function()
  wipe(ns.db.hidden)
  ns.Deals.Dirty()
  ns.Print("hidden deals are listed again.")
end)
