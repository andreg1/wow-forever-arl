-- The widgets of the ARL tab, in the Modern look (Theme.lua). Textures, not
-- backdrops: one colour texture per surface is the cheapest thing to draw.
local _, ns = ...
local T, U = ns.Theme, ns.U

local W = {}
ns.W = W

local WHITE = T.WHITE

-- A colour texture filling `f` (or inset by `inset`) on `layer`.
function W.Fill(f, c, alpha, layer, inset)
  local t = f:CreateTexture(nil, layer or "BACKGROUND")
  t:SetTexture(WHITE)
  t:SetVertexColor(c[1], c[2], c[3], alpha or c[4] or 1)
  if inset then
    t:SetPoint("TOPLEFT", inset, -inset)
    t:SetPoint("BOTTOMRIGHT", -inset, inset)
  else
    t:SetAllPoints()
  end
  return t
end

-- A 1px edge round `f` (for what floats: popups, the settings panel).
function W.Edge(f, c)
  c = c or T.BORDER
  local parts = {}
  for i = 1, 4 do
    local t = f:CreateTexture(nil, "BORDER")
    t:SetTexture(WHITE)
    t:SetVertexColor(c[1], c[2], c[3], 1)
    parts[i] = t
  end
  parts[1]:SetPoint("TOPLEFT")
  parts[1]:SetPoint("TOPRIGHT")
  parts[1]:SetHeight(1)
  parts[2]:SetPoint("BOTTOMLEFT")
  parts[2]:SetPoint("BOTTOMRIGHT")
  parts[2]:SetHeight(1)
  parts[3]:SetPoint("TOPLEFT")
  parts[3]:SetPoint("BOTTOMLEFT")
  parts[3]:SetWidth(1)
  parts[4]:SetPoint("TOPRIGHT")
  parts[4]:SetPoint("BOTTOMRIGHT")
  parts[4]:SetWidth(1)
  return parts
end

function W.Highlight(f)
  local hl = f:CreateTexture(nil, "HIGHLIGHT")
  hl:SetTexture(WHITE)
  hl:SetVertexColor(1, 1, 1, 0.08)
  hl:SetAllPoints()
  return hl
end

function W.Text(parent, font, justify, layer)
  local fs = parent:CreateFontString(nil, layer or "OVERLAY", font or "ARLEAHFontHighlightSmall")
  fs:SetJustifyH(justify or "LEFT")
  fs:SetWordWrap(false)
  return fs
end

function W.Rule(parent, alpha)
  local t = parent:CreateTexture(nil, "ARTWORK")
  t:SetTexture(WHITE)
  t:SetVertexColor(1, 1, 1, alpha or 0.06)
  t:SetHeight(1)
  return t
end

-------------------------------------------------------------------------------
-- Tooltips
-------------------------------------------------------------------------------

-- Shows `fill(GameTooltip, frame)` (or a title and a text) on hover.
function W.Tip(f, title, text, anchor)
  ns.HookScript(f, "OnEnter", function(self)
    GameTooltip:SetOwner(self, anchor or "ANCHOR_TOP")
    if type(title) == "function" then
      title(GameTooltip, self)
    else
      GameTooltip:AddLine(title, 1, 1, 1)
      if text then
        GameTooltip:AddLine(type(text) == "function" and text() or text, T.DIM[1], T.DIM[2], T.DIM[3], true)
      end
    end
    GameTooltip:Show()
  end)
  ns.HookScript(f, "OnLeave", GameTooltip_Hide)
end

-------------------------------------------------------------------------------
-- Buttons
-------------------------------------------------------------------------------

-- A flat button: a surface a step lighter than its card, lit on hover.
function W.Button(parent, text, width, height, onClick, name)
  local b = CreateFrame("Button", name, parent)
  b:SetSize(width or 80, height or 20)
  b.bg = W.Fill(b, T.SURFACE)
  W.Highlight(b)
  b.text = W.Text(b, "ARLEAHFontHighlightSmall", "CENTER")
  b.text:SetPoint("LEFT", 6, 0)
  b.text:SetPoint("RIGHT", -6, 0)
  b.text:SetText(text or "")
  b:SetFontString(b.text)
  if onClick then
    ns.Script(b, "OnClick", function(self, button)
      ns.Call(onClick, self, button)
    end)
  end
  b:SetMotionScriptsWhileDisabled(true)
  return b
end

-- Sizes a button to its text.
function W.Fit(b, min)
  b:SetWidth(math.max(min or 40, math.ceil(b.text:GetStringWidth()) + 18))
  return b
end

-- Enabled look: dimmed text when off.
function W.Enable(b, on)
  b:SetEnabled(on)
  b.text:SetAlpha(on and 1 or 0.4)
end

-- A button in the accent: the one thing a panel wants pressed next.
function W.Primary(b)
  T.Track(function()
    local r, g, bl = T.Accent()
    b.bg:SetVertexColor(r * 0.32, g * 0.32, bl * 0.32, 1)
    b.text:SetTextColor(r, g, bl)
  end)
  return b
end

-- A square button with an icon.
function W.IconButton(parent, icon, size, onClick)
  local b = W.Button(parent, "", size, size, onClick)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetPoint("TOPLEFT", 3, -3)
  b.icon:SetPoint("BOTTOMRIGHT", -3, 3)
  b.icon:SetTexture(icon)
  return b
end

-------------------------------------------------------------------------------
-- Tabs and choices
-------------------------------------------------------------------------------

-- A top tab: its text, the selected one in the accent with a 2px underline.
function W.Tab(parent, text, onClick)
  local tab = CreateFrame("Button", nil, parent)
  tab.text = W.Text(tab, "ARLEAHFontNormal", "CENTER")
  tab.text:SetPoint("CENTER", 0, 1)
  tab.text:SetText(text)
  tab.line = tab:CreateTexture(nil, "ARTWORK")
  tab.line:SetTexture(WHITE)
  tab.line:SetPoint("BOTTOMLEFT")
  tab.line:SetPoint("BOTTOMRIGHT")
  tab.line:SetHeight(2)
  W.Highlight(tab)
  tab:SetHeight(26)
  tab:SetWidth(math.ceil(tab.text:GetStringWidth()) + 28)
  ns.Script(tab, "OnClick", function()
    ns.Call(onClick, tab)
  end)
  T.Track(function()
    tab.line:SetVertexColor(T.Accent())
    if tab.selected then
      tab.text:SetTextColor(T.Accent())
    end
  end)
  W.SelectTab(tab, false)
  return tab
end

function W.SelectTab(tab, on)
  tab.selected = on
  if on then
    tab.text:SetTextColor(T.Accent())
    tab.line:Show()
  else
    tab.text:SetTextColor(T.DIM[1], T.DIM[2], T.DIM[3])
    tab.line:Hide()
  end
end

-- A row of choices on a sunk track, the selected one raised with its text in the accent.
-- options = { { key, text, tip } }; returns the row with row.Set(key) and row.Rebuild(options).
function W.Segmented(parent, options, onPick, height)
  local row = CreateFrame("Frame", nil, parent)
  row:SetHeight(height or 22)
  W.Fill(row, T.TRACK)
  row.buttons = {}
  function row.Set(key)
    row.key = key
    for _, b in ipairs(row.buttons) do
      local on = b.key == key and b:IsShown()
      b.raised:SetShown(on)
      if on then
        b.text:SetTextColor(T.Accent())
      else
        b.text:SetTextColor(T.DIM[1], T.DIM[2], T.DIM[3])
      end
    end
  end
  function row.Rebuild(opts)
    local x = 2
    for i, o in ipairs(opts) do
      local b = row.buttons[i]
      if not b then
        b = CreateFrame("Button", nil, row)
        b.raised = W.Fill(b, T.RAISED, 1, "ARTWORK")
        b.text = W.Text(b, "ARLEAHFontHighlightSmall", "CENTER")
        b.text:SetPoint("CENTER")
        W.Highlight(b)
        ns.Script(b, "OnClick", function(self)
          row.Set(self.key)
          ns.Call(onPick, self.key)
        end)
        ns.Script(b, "OnEnter", function(self)
          if self.tip then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(self.label, 1, 1, 1)
            GameTooltip:AddLine(self.tip, T.DIM[1], T.DIM[2], T.DIM[3], true)
            GameTooltip:Show()
          end
        end)
        ns.Script(b, "OnLeave", GameTooltip_Hide)
        row.buttons[i] = b
      end
      b.key, b.tip, b.label = o[1], o[3], o[2]
      b.text:SetText(o[2])
      local w = math.ceil(b.text:GetStringWidth()) + 22
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", x, -2)
      b:SetSize(w, row:GetHeight() - 4)
      b:Show()
      x = x + w
    end
    for i = #opts + 1, #row.buttons do
      row.buttons[i]:Hide()
    end
    row:SetWidth(x + 2)
    row.Set(row.key)
  end
  row.Rebuild(options)
  T.Track(function()
    row.Set(row.key)
  end)
  return row
end

-- An on/off switch with a label: a sunk track with a thin edge, its knob right in the accent when on.
-- get() reads the value, set(on) saves it.
function W.Toggle(parent, label, width, get, set, tip)
  local row = CreateFrame("Button", nil, parent)
  row:SetSize(width, 20)
  W.Highlight(row)
  row.label = W.Text(row, "ARLEAHFontHighlightSmall")
  row.label:SetPoint("LEFT", 4, 0)
  row.label:SetPoint("RIGHT", -38, 0)
  row.label:SetText(label)
  local track = CreateFrame("Frame", nil, row)
  track:SetSize(28, 14)
  track:SetPoint("RIGHT", -4, 0)
  W.Fill(track, T.RAISED)
  W.Fill(track, T.TRACK, 1, "BORDER", 1)
  local knob = track:CreateTexture(nil, "OVERLAY")
  knob:SetTexture(WHITE)
  knob:SetSize(8, 8)
  function row.Update()
    local on = get() and true or false
    knob:ClearAllPoints()
    if on then
      knob:SetPoint("RIGHT", -3, 0)
      knob:SetVertexColor(T.Accent())
    else
      knob:SetPoint("LEFT", 3, 0)
      knob:SetVertexColor(0.35, 0.38, 0.43, 1)
    end
    row.label:SetAlpha(on and 1 or 0.6)
  end
  ns.Script(row, "OnClick", function()
    set(not get())
    row.Update()
  end)
  if tip then
    W.Tip(row, label, tip, "ANCHOR_RIGHT")
  end
  T.Track(row.Update)
  return row
end

-------------------------------------------------------------------------------
-- Meter: a thin bar with optional ticks (a standing, a goal)
-------------------------------------------------------------------------------

function W.Meter(parent, height)
  local m = CreateFrame("Frame", nil, parent)
  m:SetHeight(height or 6)
  W.Fill(m, { 1, 1, 1 }, 0.1)
  m.fill = m:CreateTexture(nil, "ARTWORK")
  m.fill:SetTexture(WHITE)
  m.fill:SetPoint("TOPLEFT")
  m.fill:SetPoint("BOTTOMLEFT")
  m.plan = m:CreateTexture(nil, "ARTWORK", nil, -1)
  m.plan:SetTexture(WHITE)
  m.plan:SetPoint("TOP")
  m.plan:SetPoint("BOTTOM")
  m.ticks = {}
  -- share (0..1) filled in r, g, b; planned (0..1, after share) faintly; ticks at shares
  function m.Set(share, r, g, b, planned, ticks)
    local w = m:GetWidth()
    if w <= 0 then
      w = 1
    end
    share = math.max(0, math.min(1, share or 0))
    m.fill:SetWidth(math.max(1, w * share))
    m.fill:SetShown(share > 0)
    m.fill:SetVertexColor(r or 1, g or 1, b or 1, 1)
    planned = planned and math.max(0, math.min(1 - share, planned)) or 0
    m.plan:ClearAllPoints()
    m.plan:SetPoint("TOP")
    m.plan:SetPoint("BOTTOM")
    m.plan:SetPoint("LEFT", m, "LEFT", w * share, 0)
    m.plan:SetWidth(math.max(1, w * planned))
    m.plan:SetVertexColor(r or 1, g or 1, b or 1, 0.35)
    m.plan:SetShown(planned > 0)
    for _, t in ipairs(m.ticks) do
      t:Hide()
    end
    for i, at in ipairs(ticks or {}) do
      local t = m.ticks[i]
      if not t then
        t = m:CreateTexture(nil, "OVERLAY")
        t:SetTexture(WHITE)
        t:SetVertexColor(1, 1, 1, 0.75)
        t:SetSize(2, (height or 6) + 6)
        m.ticks[i] = t
      end
      t:ClearAllPoints()
      t:SetPoint("CENTER", m, "LEFT", math.floor(w * at + 0.5), 0)
      t:Show()
    end
  end
  return m
end

-------------------------------------------------------------------------------
-- Item icons with a quality ring
-------------------------------------------------------------------------------

local RING_IDLE = { 0.2, 0.22, 0.26 }

function W.Icon(parent, size)
  local ring = parent:CreateTexture(nil, "ARTWORK", nil, -2)
  ring:SetTexture(WHITE)
  ring:SetSize(size + 2, size + 2)
  local icon = parent:CreateTexture(nil, "ARTWORK")
  icon:SetSize(size, size)
  icon:SetPoint("CENTER", ring, "CENTER")
  icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  icon.ring = ring
  function icon.SetQuality(q)
    local c = q and q >= 2 and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    if c then
      ring:SetVertexColor(c.r, c.g, c.b, 0.85)
    elseif q == 1 then
      ring:SetVertexColor(0.6, 0.6, 0.6, 1)
    elseif q == 0 then
      ring:SetVertexColor(0.38, 0.38, 0.38, 1)
    else
      ring:SetVertexColor(RING_IDLE[1], RING_IDLE[2], RING_IDLE[3], 1)
    end
  end
  function icon.SetItem(id)
    local i = U.Item(id)
    icon:SetTexture(i.icon or 134400)
    icon.SetQuality(i.quality)
  end
  function icon.Place(...)
    ring:ClearAllPoints()
    ring:SetPoint(...)
  end
  function icon.Show2(on)
    icon:SetShown(on)
    ring:SetShown(on)
  end
  icon.SetQuality(nil)
  return icon
end

-------------------------------------------------------------------------------
-- Text boxes
-------------------------------------------------------------------------------

-- A gold amount box: shows `get()` as gold, saves `set(copper)` on Enter or when it loses focus.
function W.GoldBox(parent, width, get, set, placeholder)
  local box = CreateFrame("EditBox", nil, parent)
  box:SetSize(width, 20)
  box:SetAutoFocus(false)
  box:SetFontObject("ARLEAHFontHighlightSmall")
  box:SetTextInsets(6, 6, 0, 0)
  box:SetJustifyH("RIGHT")
  W.Fill(box, T.FIELD)
  local hint = W.Text(box, "ARLEAHFontDisableSmall", "RIGHT")
  hint:SetPoint("RIGHT", -6, 0)
  hint:SetText(placeholder or "")
  local function Show()
    local v = get()
    if v and v > 0 then
      box:SetText(("%g"):format(math.floor(v / 100 + 0.5) / 100))
    else
      box:SetText("")
    end
    hint:SetShown(box:GetText() == "")
  end
  ns.Script(box, "OnEditFocusGained", function()
    hint:Hide()
    box:HighlightText()
  end)
  local function Save()
    local c = U.ParseGold(box:GetText())
    if c then
      set(c)
    end
    Show()
  end
  ns.Script(box, "OnEnterPressed", function()
    box:ClearFocus()
  end)
  ns.Script(box, "OnEscapePressed", function()
    Show()
    box:ClearFocus()
  end)
  ns.Script(box, "OnEditFocusLost", function()
    ns.Call(Save)
  end)
  box.Refresh = Show
  Show()
  return box
end

-- A search box: `onChange(text)` a moment after typing stops.
function W.SearchBox(parent, width, onChange, placeholder)
  local box = CreateFrame("EditBox", nil, parent)
  box:SetSize(width, 20)
  box:SetAutoFocus(false)
  box:SetFontObject("ARLEAHFontHighlightSmall")
  box:SetTextInsets(22, 6, 0, 0)
  W.Fill(box, T.FIELD)
  -- Leveling BiS's magnifier (ARL's copy of its art), in the accent while typing or holding text.
  local glass = box:CreateTexture(nil, "OVERLAY")
  glass:SetSize(12, 12)
  glass:SetPoint("LEFT", 6, 0)
  glass:SetTexture(ns.ARLE.Skin.MEDIA .. "Search")
  local function Glass()
    if box:HasFocus() or box:GetText() ~= "" then
      glass:SetVertexColor(T.Accent())
    else
      glass:SetVertexColor(0.62, 0.65, 0.7)
    end
  end
  Glass()
  local hint = W.Text(box, "ARLEAHFontDisableSmall")
  hint:SetPoint("LEFT", 22, 0)
  hint:SetText(placeholder or "Search")
  ns.Script(box, "OnTextChanged", function(self, user)
    Glass()
    hint:SetShown(self:GetText() == "" and not self:HasFocus())
    if user then
      ns.Debounce("search" .. tostring(self), 0.25, function()
        onChange(self:GetText())
      end)
    end
  end)
  ns.Script(box, "OnEditFocusGained", function()
    hint:Hide()
    Glass()
  end)
  ns.Script(box, "OnEditFocusLost", function(self)
    hint:SetShown(self:GetText() == "")
    Glass()
  end)
  ns.Script(box, "OnEnterPressed", function(self)
    self:ClearFocus()
  end)
  ns.Script(box, "OnEscapePressed", function(self)
    self:SetText("")
    self:ClearFocus()
    onChange("")
  end)
  return box
end

-------------------------------------------------------------------------------
-- A popup list (goals, prizes): one at a time, closed by a click elsewhere.
-------------------------------------------------------------------------------

local popup

local function ClosePopup()
  if popup then
    popup:Hide()
  end
end
W.ClosePopup = ClosePopup

-- options = { { key, text, icon?, disabled? } }; onPick(key). Shows up to 18 lines, scrolled by the wheel.
function W.Popup(anchor, options, onPick, selected)
  if not popup then
    popup = CreateFrame("Frame", nil, UIParent)
    popup:SetFrameStrata("FULLSCREEN_DIALOG")
    popup:SetClampedToScreen(true)
    popup:EnableMouse(true)
    W.Fill(popup, T.WINDOW, 0.98)
    W.Edge(popup)
    popup.lines = {}
    ns.Script(popup, "OnMouseWheel", function(self, delta)
      self.offset = math.max(0, math.min(#self.options - #self.lines, self.offset - delta))
      self.Paint()
    end)
    popup:EnableMouseWheel(true)
    ns.Script(popup, "OnShow", function()
      ns.On("GLOBAL_MOUSE_DOWN", popup.OnMouse)
    end)
    ns.Script(popup, "OnHide", function()
      ns.Off("GLOBAL_MOUSE_DOWN", popup.OnMouse)
    end)
    function popup.OnMouse()
      if not popup:IsMouseOver() and not (popup.anchor and popup.anchor:IsMouseOver()) then
        popup:Hide()
      end
    end
    function popup.Paint()
      for i, line in ipairs(popup.lines) do
        local o = popup.options[i + popup.offset]
        if o then
          line.key, line.disabled = o[1], o[4]
          line.text:SetText(o[2])
          line.text:SetAlpha(o[4] and 0.45 or 1)
          if o[1] == popup.selected then
            line.text:SetTextColor(T.Accent())
          else
            line.text:SetTextColor(1, 1, 1)
          end
          if o[3] then
            line.icon:SetTexture(o[3])
            line.icon:Show()
          else
            line.icon:Hide()
          end
          line:Show()
        else
          line:Hide()
        end
      end
    end
  end
  popup.options, popup.selected, popup.offset, popup.anchor = options, selected, 0, anchor
  local shown = math.min(#options, 18)
  local width = 160
  for i = 1, shown do
    local line = popup.lines[i]
    if not line then
      line = CreateFrame("Button", nil, popup)
      line:SetHeight(18)
      W.Highlight(line)
      line.icon = line:CreateTexture(nil, "ARTWORK")
      line.icon:SetSize(14, 14)
      line.icon:SetPoint("LEFT", 6, 0)
      line.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
      line.text = W.Text(line, "ARLEAHFontHighlightSmall")
      line.text:SetPoint("LEFT", 24, 0)
      line.text:SetPoint("RIGHT", -6, 0)
      ns.Script(line, "OnClick", function(self)
        if self.disabled then
          return
        end
        popup:Hide()
        ns.Call(popup.onPick, self.key)
      end)
      popup.lines[i] = line
    end
    line:ClearAllPoints()
    line:SetPoint("TOPLEFT", 1, -1 - (i - 1) * 18)
    line:SetPoint("TOPRIGHT", -1, -1 - (i - 1) * 18)
  end
  for i = shown + 1, #popup.lines do
    popup.lines[i]:Hide()
  end
  popup.onPick = onPick
  popup.Paint()
  for i = 1, shown do
    width = math.max(width, math.ceil(popup.lines[i].text:GetStringWidth()) + 36)
  end
  popup:SetSize(math.min(width, 360), shown * 18 + 2)
  popup:ClearAllPoints()
  popup:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
  popup:Show()
end

-------------------------------------------------------------------------------
-- Inline marks (textures: the game's fonts lack arrow and dot glyphs)
-------------------------------------------------------------------------------

W.ARROW_UP = " |TInterface\\Buttons\\Arrow-Up-Up:12:12:0:-2|t"
W.ARROW_DOWN = " |TInterface\\Buttons\\Arrow-Down-Up:12:12:0:2|t"

-- A small square in colour c ({ r, g, b }, 0..1).
function W.Dot(c)
  return ("|TInterface\\Buttons\\WHITE8X8:7:7:0:0:8:8:0:8:0:8:%d:%d:%d|t"):format(c[1] * 255, c[2] * 255,
    c[3] * 255)
end

-------------------------------------------------------------------------------
-- Colours for numbers
-------------------------------------------------------------------------------

-- Money in green for a gain, red for a loss.
function W.Signed(copper)
  if not copper then
    return "|cff808080—|r"
  end
  if copper > 0 then
    return T.Hex(T.GAIN) .. "+|r" .. U.Money(copper)
  elseif copper < 0 then
    return T.Hex(T.LOSS) .. "-|r" .. U.Money(-copper)
  end
  return U.Money(0)
end
