-- A list with columns: a header row (click a column to sort by it, again to
-- reverse; remembered per list), rows drawn from a small pool (only the rows
-- in view exist), a slim scroll bar, the mouse wheel.
--
-- columns = { { key, label, width (nil: takes the rest), justify, sort =
-- function(row) -> value (nil sorts last), text = function(row) -> string,
-- tip (header tooltip) } }. The first column may be kind "item": an icon, the
-- name (row.id's, in its quality colour, or row.name) and a grey second line
-- (row.sub). A row with row.plan shows the plan's marker (an accent edge) and
-- row.dim greys it out.
local _, ns = ...
local T, U, W = ns.Theme, ns.U, ns.W

local List = {}
ns.List = List

local ROW_H, HEAD_H, ICON = 30, 20, 22

local SCROLL_W = 10 -- the scroll bar's lane on the right
local MIN_FLEX = 140 -- the stretching column (the item's name) never gets narrower than this

local function Width(col, total, fixed)
  return col.width or math.max(MIN_FLEX, total - fixed)
end

function List.New(parent, id, columns, opts)
  opts = opts or {}
  local l = CreateFrame("Frame", nil, parent)
  l.id, l.columns, l.opts, l.rows, l.offset, l.pool = id, columns, opts, {}, 0, {}
  l.rowH = opts.rowHeight or ROW_H

  -- header
  local head = CreateFrame("Frame", nil, l)
  head:SetPoint("TOPLEFT")
  head:SetPoint("TOPRIGHT", -10, 0)
  head:SetHeight(HEAD_H)
  l.head = head
  local rule = W.Rule(l, 0.08)
  rule:SetPoint("TOPLEFT", head, "BOTTOMLEFT")
  rule:SetPoint("TOPRIGHT", head, "BOTTOMRIGHT")
  head.cells = {}
  for i, col in ipairs(columns) do
    local b = CreateFrame("Button", nil, head)
    b.text = W.Text(b, "ARLEAHFontDisableSmall", col.justify or "LEFT")
    b.text:SetPoint("LEFT", 4, 0)
    b.text:SetPoint("RIGHT", -4, 0)
    b.text:SetText(col.label or "")
    W.Highlight(b)
    b.col = col
    if col.sort then
      ns.Script(b, "OnClick", function()
        local s = ns.char.sort[id] or {}
        if s.key == col.key then
          s.desc = not s.desc
        else
          s.key, s.desc = col.key, col.desc or false
        end
        ns.char.sort[id] = s
        l.Sort()
        l.Paint()
      end)
    end
    if col.tip then
      W.Tip(b, col.label, col.tip)
    end
    head.cells[i] = b
  end

  -- body
  local body = CreateFrame("Frame", nil, l)
  body:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -2)
  body:SetPoint("BOTTOMRIGHT", -10, 0)
  body:SetClipsChildren(true)
  l.body = body

  local bar = CreateFrame("Slider", nil, l)
  bar:SetOrientation("VERTICAL")
  bar:SetWidth(6)
  bar:SetPoint("TOPRIGHT", 0, -HEAD_H - 2)
  bar:SetPoint("BOTTOMRIGHT")
  W.Fill(bar, { 1, 1, 1 }, 0.03)
  bar:SetThumbTexture(T.WHITE)
  local thumb = bar:GetThumbTexture()
  thumb:SetSize(6, 30)
  thumb:SetVertexColor(T.THUMB[1], T.THUMB[2], T.THUMB[3], 1)
  bar:SetValueStep(1)
  bar:SetObeyStepOnDrag(true)
  ns.Script(bar, "OnValueChanged", function(_, v)
    v = math.floor(v + 0.5)
    if v ~= l.offset then
      l.offset = v
      l.Paint()
    end
  end)
  l.bar = bar

  l:EnableMouseWheel(true)
  ns.Script(l, "OnMouseWheel", function(_, delta)
    bar:SetValue(math.max(0, math.min(l.MaxOffset(), l.offset - delta * 3)))
  end)

  local empty = W.Text(body, "ARLEAHFontDisableSmall", "CENTER")
  empty:SetPoint("TOP", 0, -40)
  empty:SetWidth(420)
  empty:SetWordWrap(true)
  l.empty = empty

  function l.Visible()
    return math.max(1, math.floor((body:GetHeight() or 0) / l.rowH))
  end

  function l.MaxOffset()
    return math.max(0, #l.rows - l.Visible())
  end

  -- lays the columns out across the width. It reads the list's own width: a child's (the header's) can still
  -- be unresolved on the first frames after the list is anchored, and read as 0, which squeezed the name column
  -- to its minimum with the rest of the row left empty. Paint lays out again whenever the width changed.
  function l.Layout()
    local w = l:GetWidth() or 0
    if w <= SCROLL_W then
      return
    end
    l.laidW = w
    local total = w - SCROLL_W
    local fixed = 0
    for _, col in ipairs(columns) do
      fixed = fixed + (col.width or 0)
    end
    local x = 0
    for i, col in ipairs(columns) do
      local w = Width(col, total, fixed)
      local b = head.cells[i]
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", x, 0)
      b:SetSize(w, HEAD_H)
      col.x, col.w = x, w
      x = x + w
    end
    for _, row in ipairs(l.pool) do
      row.Layout()
    end
  end

  local function MakeRow(i)
    local r = CreateFrame("Button", nil, body)
    r:SetHeight(l.rowH)
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    W.Highlight(r)
    r.zebra = W.Fill(r, { 1, 1, 1 }, 0.018)
    r.mark = W.Fill(r, { 1, 1, 1 }, 0.1, "BACKGROUND", nil)
    r.markBar = r:CreateTexture(nil, "BORDER")
    r.markBar:SetTexture(T.WHITE)
    r.markBar:SetPoint("TOPLEFT")
    r.markBar:SetPoint("BOTTOMLEFT")
    r.markBar:SetWidth(2)
    T.Track(function()
      r.mark:SetVertexColor(T.Accent(0.08))
      r.markBar:SetVertexColor(T.Accent())
    end)
    r.cells = {}
    for c, col in ipairs(columns) do
      if col.kind == "item" then
        local icon = W.Icon(r, ICON)
        local name = W.Text(r, "ARLEAHFontHighlightSmall")
        local sub = W.Text(r, "ARLEAHFontTiny")
        r.icon, r.name, r.sub = icon, name, sub
        r.cells[c] = name
      else
        local fs = W.Text(r, "ARLEAHFontHighlightSmall", col.justify or "RIGHT")
        r.cells[c] = fs
        if col.chip then
          local chip = r:CreateTexture(nil, "BACKGROUND", nil, 3)
          chip:SetTexture(T.WHITE)
          chip:SetVertexColor(T.GAIN[1], T.GAIN[2], T.GAIN[3], 0.12)
          chip:SetHeight(16)
          fs.chip = chip
        end
      end
    end
    function r.Layout()
      for c, col in ipairs(columns) do
        local x, w = col.x or 0, col.w or 60
        if col.kind == "item" then
          r.icon.Place("LEFT", r, "LEFT", x + 6, 0)
          r.name:ClearAllPoints()
          r.name:SetPoint("TOPLEFT", r, "TOPLEFT", x + ICON + 14, -3)
          r.name:SetWidth(w - ICON - 18)
          r.sub:ClearAllPoints()
          r.sub:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", x + ICON + 14, 4)
          r.sub:SetWidth(w - ICON - 18)
        else
          local fs = r.cells[c]
          fs:ClearAllPoints()
          fs:SetPoint("LEFT", r, "LEFT", x + 4, 0)
          fs:SetWidth(w - 8)
        end
      end
    end
    ns.Script(r, "OnEnter", function(self)
      if self.data and opts.tooltip then
        GameTooltip:SetOwner(self, "ANCHOR_NONE")
        GameTooltip:SetPoint("TOPLEFT", self, "TOPRIGHT", 8, 0)
        ns.Call(opts.tooltip, GameTooltip, self.data)
        GameTooltip:Show()
      end
    end)
    ns.Script(r, "OnLeave", GameTooltip_Hide)
    ns.Script(r, "OnClick", function(self, button)
      if not self.data then
        return
      end
      if IsModifiedClick("CHATLINK") and self.data.id then
        local i = U.Item(self.data.id)
        if i.link then
          ChatEdit_InsertLink(i.link)
          return
        end
      end
      if opts.onClick then
        ns.Call(opts.onClick, self.data, button)
      end
    end)
    r.index = i
    r.Layout()
    return r
  end

  function l.Paint()
    local w = l:GetWidth() or 0
    if w > SCROLL_W and w ~= l.laidW then
      l.Layout()
    end
    local n = l.Visible()
    for i = 1, n do
      local r = l.pool[i]
      if not r then
        r = MakeRow(i)
        l.pool[i] = r
      end
      r:ClearAllPoints()
      r:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -(i - 1) * l.rowH)
      r:SetPoint("TOPRIGHT", body, "TOPRIGHT", 0, -(i - 1) * l.rowH)
      local data = l.rows[i + l.offset]
      r.data = data
      if data then
        r.zebra:SetShown((i + l.offset) % 2 == 0)
        r.mark:SetShown(data.plan ~= nil)
        r.markBar:SetShown(data.plan ~= nil)
        for c, col in ipairs(columns) do
          if col.kind == "item" then
            local item = data.id and U.Item(data.id)
            if data.id then
              r.icon.SetItem(data.id)
            else
              r.icon:SetTexture(data.icon or 134400)
              r.icon.SetQuality(nil)
            end
            local name = data.name or (item and item.name) or "..."
            local q = item and item.quality
            local c2 = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
            if c2 then
              r.name:SetTextColor(c2.r, c2.g, c2.b)
            else
              r.name:SetTextColor(1, 1, 1)
            end
            r.name:SetText(name)
            r.sub:SetText(col.sub and col.sub(data) or data.sub or "")
          else
            local fs = r.cells[c]
            local text = col.text and col.text(data) or ""
            fs:SetText(text)
            if fs.chip then
              local gain = col.gain and col.gain(data)
              fs.chip:SetShown(gain and true or false)
              if gain then
                local w = math.min(fs:GetWidth(), math.ceil(fs:GetStringWidth()) + 10)
                fs.chip:ClearAllPoints()
                fs.chip:SetWidth(w)
                if (col.justify or "RIGHT") == "RIGHT" then
                  fs.chip:SetPoint("RIGHT", fs, "RIGHT", 5, 0)
                else
                  fs.chip:SetPoint("LEFT", fs, "LEFT", -5, 0)
                end
              end
            end
          end
        end
        r:SetAlpha(data.dim and 0.45 or 1)
        r:Show()
      else
        r:Hide()
      end
    end
    for i = n + 1, #l.pool do
      l.pool[i]:Hide()
      l.pool[i].data = nil
    end
    local max = l.MaxOffset()
    bar:SetMinMaxValues(0, max)
    bar:SetShown(max > 0)
    if max > 0 then
      local h = bar:GetHeight()
      thumb:SetHeight(math.max(20, h * n / #l.rows))
    end
    empty:SetShown(#l.rows == 0)
    -- the header shows the sort
    local s = ns.char.sort[id] or {}
    for _, b in ipairs(head.cells) do
      local on = b.col.key == (s.key or opts.defaultSort)
      local desc = s.key and s.desc or (not s.key and opts.defaultDesc)
      local arrow = on and (desc and W.ARROW_DOWN or W.ARROW_UP) or ""
      b.text:SetText((b.col.label or "") .. arrow)
      if on then
        b.text:SetTextColor(T.Accent())
      else
        b.text:SetTextColor(T.DIM[1], T.DIM[2], T.DIM[3])
      end
    end
  end

  -- sorts l.rows by the saved column (else the rows keep the order they came in)
  function l.Sort()
    local s = ns.char.sort[id]
    local key = s and s.key
    if not key then
      return
    end
    local col
    for _, c in ipairs(columns) do
      if c.key == key then
        col = c
      end
    end
    if not (col and col.sort) then
      return
    end
    local desc = s.desc
    local vals = {}
    for i, r in ipairs(l.rows) do
      vals[r] = col.sort(r)
      r._i = i
    end
    table.sort(l.rows, function(a, b)
      local va, vb = vals[a], vals[b]
      if va == nil or vb == nil then
        if va == vb then
          return a._i < b._i
        end
        return va ~= nil
      end
      if va == vb then
        return a._i < b._i
      end
      if desc then
        return va > vb
      end
      return va < vb
    end)
  end

  function l.SetRows(rows, emptyText)
    l.rows = rows
    empty:SetText(emptyText or "Nothing to show.")
    l.Sort()
    l.offset = math.min(l.offset, l.MaxOffset())
    bar:SetValue(l.offset)
    l.Paint()
  end

  ns.Script(l, "OnSizeChanged", function()
    l.Layout()
    l.Paint()
  end)
  return l
end
