-- A small chart of an item's price history: the daily lowest price as a line
-- (dots on each day seen), the quantity listed as faint bars under it, and
-- reference lines (the usual price, the vendor price, a deal's buy limit).
-- Hovering shows the day under the cursor.
--
-- Drawn with a handful of pooled textures, only when its item changes or it
-- resizes; the only OnUpdate runs while the mouse is over it.
local _, ns = ...
local T, U, W = ns.Theme, ns.U, ns.W

local Chart = {}
ns.Chart = Chart

local PAD_L, PAD_R, PAD_T, PAD_B = 46, 8, 10, 16

local function Pool(make)
  local items, used = {}, 0
  return {
    Get = function()
      used = used + 1
      local x = items[used]
      if not x then
        x = make()
        items[used] = x
      end
      x:Show()
      return x
    end,
    Done = function()
      for i = used + 1, #items do
        items[i]:Hide()
      end
      used = 0
    end,
  }
end

function Chart.New(parent)
  local f = CreateFrame("Frame", nil, parent)
  W.Fill(f, T.TRACK)
  local plot = CreateFrame("Frame", nil, f)
  plot:SetPoint("TOPLEFT", PAD_L, -PAD_T)
  plot:SetPoint("BOTTOMRIGHT", -PAD_R, PAD_B)
  local floorRule = plot:CreateTexture(nil, "BORDER")
  floorRule:SetTexture(T.WHITE)
  floorRule:SetVertexColor(1, 1, 1, 0.06)
  floorRule:SetPoint("BOTTOMLEFT")
  floorRule:SetPoint("BOTTOMRIGHT")
  floorRule:SetHeight(1)

  local hasLines = plot.CreateLine ~= nil
  local lines = Pool(function()
    local l = plot:CreateLine(nil, "ARTWORK")
    l:SetThickness(1.5)
    return l
  end)
  local dots = Pool(function()
    local t = plot:CreateTexture(nil, "OVERLAY")
    t:SetTexture(T.WHITE)
    t:SetSize(3, 3)
    return t
  end)
  local bars = Pool(function()
    local t = plot:CreateTexture(nil, "BACKGROUND", nil, 1)
    t:SetTexture(T.WHITE)
    return t
  end)
  local refs = Pool(function()
    local t = plot:CreateTexture(nil, "BORDER")
    t:SetTexture(T.WHITE)
    t:SetHeight(1)
    t.label = W.Text(plot, "ARLEAHFontTiny", "RIGHT")
    return t
  end)
  local top = W.Text(f, "ARLEAHFontTiny", "RIGHT")
  top:SetPoint("TOPRIGHT", plot, "TOPLEFT", -4, 2)
  local bottom = W.Text(f, "ARLEAHFontTiny", "RIGHT")
  bottom:SetPoint("BOTTOMRIGHT", plot, "BOTTOMLEFT", -4, -2)
  local first = W.Text(f, "ARLEAHFontTiny")
  first:SetPoint("TOPLEFT", plot, "BOTTOMLEFT", 0, -3)
  local last = W.Text(f, "ARLEAHFontTiny", "RIGHT")
  last:SetPoint("TOPRIGHT", plot, "BOTTOMRIGHT", 0, -3)
  local empty = W.Text(f, "ARLEAHFontDisableSmall", "CENTER")
  empty:SetPoint("CENTER")
  empty:SetWidth(220)
  empty:SetWordWrap(true)
  local cursor = plot:CreateTexture(nil, "OVERLAY")
  cursor:SetTexture(T.WHITE)
  cursor:SetVertexColor(1, 1, 1, 0.25)
  cursor:SetWidth(1)
  cursor:Hide()

  local data -- { d, p, q, refs, xs }

  local function Draw()
    lines.Done()
    dots.Done()
    bars.Done()
    refs.Done()
    local w, h = plot:GetWidth(), plot:GetHeight()
    if not data or #data.p == 0 or w <= 0 or h <= 0 then
      empty:SetShown(true)
      top:SetText("")
      bottom:SetText("")
      first:SetText("")
      last:SetText("")
      return
    end
    empty:SetShown(false)
    local d, p, q = data.d, data.p, data.q
    local n = #p
    local lo, hi = math.huge, 0
    for i = 1, n do
      lo, hi = math.min(lo, p[i]), math.max(hi, p[i])
    end
    -- reference lines widen the range only when they're near it (a vendor price 50x lower would flatten it)
    for _, r in ipairs(data.refs) do
      if r[1] and r[1] >= lo / 3 and r[1] <= hi * 3 then
        lo, hi = math.min(lo, r[1]), math.max(hi, r[1])
      end
    end
    local span = hi - lo
    if span <= 0 then
      span = math.max(1, hi * 0.2)
      lo = math.max(0, lo - span / 2)
    end
    lo, span = math.max(0, lo - span * 0.08), span * 1.16
    local d0, d1 = d[1], d[n]
    local function X(day)
      return d1 > d0 and (day - d0) / (d1 - d0) * w or w / 2
    end
    local function Y(v)
      return (v - lo) / span * h
    end
    -- quantity bars
    local qmax = 0
    for i = 1, n do
      qmax = math.max(qmax, q[i] or 0)
    end
    local bw = math.max(2, math.min(10, w / math.max(n, 1) * 0.5))
    if qmax > 0 then
      for i = 1, n do
        if q[i] and q[i] > 0 then
          local b = bars.Get()
          b:SetVertexColor(T.BLUE[1], T.BLUE[2], T.BLUE[3], 0.16)
          b:ClearAllPoints()
          b:SetPoint("BOTTOM", plot, "BOTTOMLEFT", X(d[i]), 0)
          b:SetSize(bw, math.max(1, q[i] / qmax * h * 0.3))
        end
      end
    end
    -- reference lines
    for _, r in ipairs(data.refs) do
      local v = r[1]
      if v and v >= lo and v <= lo + span then
        local t = refs.Get()
        local c = r[2]
        t:SetVertexColor(c[1], c[2], c[3], 0.55)
        t:ClearAllPoints()
        t:SetPoint("LEFT", plot, "BOTTOMLEFT", 0, Y(v))
        t:SetPoint("RIGHT", plot, "BOTTOMRIGHT", 0, Y(v))
        t.label:SetText(r[3] or "")
        t.label:SetTextColor(c[1], c[2], c[3], 0.9)
        t.label:ClearAllPoints()
        t.label:SetPoint("BOTTOMRIGHT", t, "TOPRIGHT", 0, 1)
        t.label:Show()
      end
    end
    -- the price line and its dots
    local r, g, b = T.Accent()
    data.xs = {}
    for i = 1, n do
      local x, y = X(d[i]), Y(p[i])
      data.xs[i] = x
      local dot = dots.Get()
      dot:SetVertexColor(r, g, b, 1)
      dot:ClearAllPoints()
      dot:SetPoint("CENTER", plot, "BOTTOMLEFT", x, y)
      if hasLines and i > 1 then
        local l = lines.Get()
        l:SetColorTexture(r, g, b, 0.9)
        l:SetStartPoint("BOTTOMLEFT", plot, X(d[i - 1]), Y(p[i - 1]))
        l:SetEndPoint("BOTTOMLEFT", plot, x, y)
      end
    end
    top:SetText(U.Money(lo + span))
    bottom:SetText(U.Money(lo))
    first:SetText(date("%b %d", d0 * 86400))
    last:SetText(n > 1 and date("%b %d", d1 * 86400) or "")
    -- (the reference labels sit on the plot's right: keep them from piling on the top label)
    top:SetShown(true)
  end

  -- days, lows, quantities (History.Series), refs = { { copper, colour, label } }
  function f.Set(d, p, q, refList, emptyText)
    data = d and { d = d, p = p, q = q or {}, refs = refList or {} } or nil
    empty:SetText(emptyText or "No history yet: prices are kept from each scan.")
    Draw()
  end

  ns.Script(f, "OnSizeChanged", function()
    ns.Call(Draw)
  end)

  -- hover: the day under the cursor
  f:EnableMouse(true)
  local function Track()
    if not (data and data.xs and GetCursorPosition) then
      return
    end
    local cx = GetCursorPosition() / (plot:GetEffectiveScale() or 1) - (plot:GetLeft() or 0)
    local best, bd = nil, math.huge
    for i, x in ipairs(data.xs) do
      if math.abs(x - cx) < bd then
        best, bd = i, math.abs(x - cx)
      end
    end
    if not best or best == f.hover then
      return
    end
    f.hover = best
    cursor:ClearAllPoints()
    cursor:SetPoint("TOP", plot, "TOPLEFT", data.xs[best], 0)
    cursor:SetPoint("BOTTOM", plot, "BOTTOMLEFT", data.xs[best], 0)
    cursor:Show()
    GameTooltip:SetOwner(f, "ANCHOR_TOP")
    GameTooltip:AddLine(date("%A %b %d", data.d[best] * 86400), 1, 1, 1)
    GameTooltip:AddDoubleLine("Lowest", U.Money(data.p[best]), 0.6, 0.6, 0.6, 1, 1, 1)
    if data.q[best] then
      GameTooltip:AddDoubleLine("Listed", BreakUpLargeNumbers(data.q[best]), 0.6, 0.6, 0.6, 1, 1, 1)
    end
    GameTooltip:Show()
  end
  ns.Script(f, "OnEnter", function()
    f.hover = nil
    -- (a plain SetScript: this runs every frame while hovered, too hot for the feature's wrapper; Track's own
    -- errors still go through ns.Call)
    f:SetScript("OnUpdate", function()
      ns.Call(Track)
    end)
  end)
  ns.Script(f, "OnLeave", function()
    f:SetScript("OnUpdate", nil)
    cursor:Hide()
    f.hover = nil
    GameTooltip_Hide()
  end)
  return f
end
