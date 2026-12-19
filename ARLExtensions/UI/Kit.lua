-- ARLE.UI.Kit (also ARLE.UIKit): themed widgets for the panel and for every
-- feature window, so everything follows the theme picked in Settings (ARL or
-- Blizzard). Features build their frames from these and from ARLE.UI.Window
-- instead of raw templates.
local _, ns = ...
local ARLE = ns.ARLE
local Skin = ARLE.Skin

local Kit = {}
ARLE.UI.Kit = Kit
ARLE.UIKit = Kit

function Kit.Text(parent, template, layer)
  local fs = parent:CreateFontString(nil, layer or "OVERLAY", template or "GameFontHighlight")
  fs:SetJustifyH("LEFT")
  Skin:Font(fs)
  return fs
end

-- An on/off switch (ARL: Leveling BiS's; Blizzard: the game's check box).
function Kit.Check(parent, name)
  if Skin:IsOwn() then
    return Skin:Switch(parent, name)
  end
  local check = CreateFrame("CheckButton", name, parent, "UICheckButtonTemplate")
  check:SetSize(24, 24)
  return check
end

-- A button 22 tall (ARL: Leveling BiS's flat button, small white text;
-- Blizzard: the game's red panel button).
function Kit.Button(parent, label, width, height)
  if Skin:IsOwn() then
    return Skin:FlatButton(parent, label, width or 100, height or 22)
  end
  local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  button:SetSize(width or 100, height or 22)
  button:SetText(label)
  return button
end

-- A button Kit.CARD.button tall (Blizzard: the template's gold, made small).
function Kit.SmallButton(parent, label, width)
  local b = Kit.Button(parent, label, width, Kit.CARD.button)
  local fs = b:GetFontString()
  if fs and GameFontNormalSmall and not Skin:IsOwn() then
    fs:SetFontObject(GameFontNormalSmall)
  end
  return b
end

-- A text box 22 tall (ARL: Leveling BiS's flat field, the accent edge while
-- typing; Blizzard: the game's input box). Escape lets go of it.
function Kit.EditBox(parent, width, name)
  local box
  if Skin:IsOwn() then
    box = Skin:FlatEditBox(parent, width or 160, 22, name)
  else
    box = CreateFrame("EditBox", name, parent, "InputBoxTemplate")
    box:SetSize(width or 160, 22)
    box:SetAutoFocus(false)
  end
  box:SetScript("OnEscapePressed", box.ClearFocus)
  return box
end

-- A search box: Kit.EditBox with a grey hint while empty; ARL adds Leveling
-- BiS's magnifier (Media/Search, accent while typing or holding text) and
-- a small cross that empties it. box.hint is the hint's FontString; the
-- caller's OnTextChanged should call box:PaintSearch().
function Kit.SearchBox(parent, width, hint, name)
  local box = Kit.EditBox(parent, width, name)
  local own = Skin:IsOwn()
  box.hint = Kit.Text(box, "GameFontDisableSmall")
  box.hint:SetPoint("LEFT", own and 22 or 8, 0)
  box.hint:SetPoint("RIGHT", own and -18 or -8, 0)
  box.hint:SetWordWrap(false)
  box.hint:SetText(hint or "")
  local glass, clear
  if own then
    box:SetTextInsets(22, 18, 0, 0)
    glass = box:CreateTexture(nil, "OVERLAY")
    glass:SetSize(12, 12)
    glass:SetPoint("LEFT", 6, 0)
    glass:SetTexture(Skin.MEDIA .. "Search")
    clear = CreateFrame("Button", nil, box)
    clear:SetSize(16, 16)
    clear:SetPoint("RIGHT", -2, 0)
    local cross = clear:CreateTexture(nil, "OVERLAY")
    cross:SetSize(8, 8)
    cross:SetPoint("CENTER")
    cross:SetTexture(Skin.MEDIA .. "Close")
    cross:SetVertexColor(0.75, 0.75, 0.75)
    clear:SetScript("OnEnter", function()
      cross:SetVertexColor(Skin:Accent())
    end)
    clear:SetScript("OnLeave", function()
      cross:SetVertexColor(0.75, 0.75, 0.75)
    end)
    clear:SetScript("OnClick", function()
      box:SetText("")
      box:ClearFocus()
    end)
  end
  function box:PaintSearch()
    local empty = (self:GetText() or "") == ""
    self.hint:SetShown(empty and not self:HasFocus())
    if clear then
      clear:SetShown(not empty)
    end
    if glass then
      if self:HasFocus() or not empty then
        glass:SetVertexColor(Skin:Accent())
      else
        glass:SetVertexColor(0.62, 0.65, 0.7)
      end
    end
  end
  box:HookScript("OnEditFocusGained", box.PaintSearch)
  box:HookScript("OnEditFocusLost", box.PaintSearch)
  box:PaintSearch()
  return box
end

-------------------------------------------------------------------------------
-- Kit.Menu: a list of choices under a button. ARL: Leveling BiS's dropdown
-- list (W.ShowPopup): a near-black box with the border, 18 px rows of small
-- white text, the picked one marked with an accent ">", 8 % white under the
-- mouse; closes on a pick, a click elsewhere or Escape; the mouse wheel
-- scrolls a long one. Blizzard: the game's context menu (MenuUtil).
--   Kit.Menu(anchor, { { text, value, selected }, ... }, onPick(value))
-------------------------------------------------------------------------------

local MENU_ROW, MENU_INSET, MENU_LEAD, MENU_MIN_W, MENU_ROWS = 18, 4, 18, 150, 16
local menu

local function MenuFrame()
  if menu then
    return menu
  end
  menu = CreateFrame("Frame", "ARLEMenuList", UIParent)
  Skin.Flat(menu, Skin.ARL.popup)
  menu:SetFrameStrata("FULLSCREEN_DIALOG")
  menu:SetClampedToScreen(true)
  menu:EnableMouse(true)
  menu:EnableMouseWheel(true)
  menu.rows = {}
  menu:Hide()
  tinsert(UISpecialFrames, "ARLEMenuList") -- (Escape closes it)
  -- A click anywhere else closes it (the host's own frame).
  local watcher = CreateFrame("Frame")
  pcall(watcher.RegisterEvent, watcher, "GLOBAL_MOUSE_DOWN")
  watcher:SetScript("OnEvent", function()
    if not menu:IsShown() then
      return
    end
    local foci = GetMouseFoci and GetMouseFoci() or { GetMouseFocus and GetMouseFocus() }
    for _, w in ipairs(foci) do
      while w do
        if w == menu or w == menu.anchor then
          return
        end
        w = w.GetParent and w:GetParent()
      end
    end
    menu:Hide()
  end)
  menu:SetScript("OnMouseWheel", function(self, delta)
    if self.Scroll then
      self.Scroll(-delta)
    end
  end)
  return menu
end

local function MenuRow(i)
  local b = menu.rows[i]
  if b then
    return b
  end
  b = CreateFrame("Button", nil, menu)
  b:SetHeight(MENU_ROW)
  b.mark = b:CreateFontString(nil, "OVERLAY")
  b.mark:SetFontObject(Skin:FontObject("GameFontHighlightSmall"))
  b.mark:SetPoint("LEFT", 6, 0)
  b.text = b:CreateFontString(nil, "OVERLAY")
  b.text:SetFontObject(Skin:FontObject("GameFontHighlightSmall"))
  b.text:SetPoint("LEFT", MENU_LEAD, 0)
  b.text:SetPoint("RIGHT", -4, 0)
  b.text:SetJustifyH("LEFT")
  b.text:SetWordWrap(false)
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 1, 1, Skin.HOVER)
  menu.rows[i] = b
  return b
end

function Kit.HideMenu()
  if menu then
    menu:Hide()
  end
end

function Kit.Menu(anchor, options, onPick)
  if not Skin:IsOwn() then
    if MenuUtil and MenuUtil.CreateContextMenu then
      MenuUtil.CreateContextMenu(anchor, function(_, root)
        for _, o in ipairs(options) do
          root:CreateRadio(o.text, function()
            return o.selected
          end, function()
            onPick(o.value)
          end)
        end
      end)
    end
    return
  end
  MenuFrame()
  if menu:IsShown() and menu.anchor == anchor then
    menu:Hide() -- (a second click on its button closes it)
    return
  end
  local first = 1
  for i, o in ipairs(options) do
    if o.selected then
      first = math.max(1, math.min(i - math.floor(MENU_ROWS / 2), #options - MENU_ROWS + 1))
    end
  end
  local function Fill()
    local width = math.max(anchor:GetWidth(), MENU_MIN_W)
    local shown = math.min(#options, MENU_ROWS)
    local hex = Skin:AccentHex()
    for i = 1, shown do
      local o = options[first + i - 1]
      local b = MenuRow(i)
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", MENU_INSET, -(MENU_INSET + (i - 1) * MENU_ROW))
      b:SetPoint("RIGHT", -MENU_INSET, 0)
      b.text:SetText(o.text)
      b.mark:SetText(o.selected and (hex .. ">|r") or "")
      b:SetScript("OnClick", function()
        menu:Hide()
        onPick(o.value)
      end)
      b:Show()
      local tw = b.text.GetUnboundedStringWidth and b.text:GetUnboundedStringWidth() or b.text:GetStringWidth()
      width = math.max(width, (tw or 0) + MENU_LEAD + 2 * MENU_INSET + 10)
    end
    for i = shown + 1, #menu.rows do
      menu.rows[i]:Hide()
    end
    menu:SetSize(math.ceil(width), shown * MENU_ROW + 2 * MENU_INSET)
  end
  menu.Scroll = #options > MENU_ROWS and function(by)
    local to = math.max(1, math.min(#options - MENU_ROWS + 1, first + by))
    if to ~= first then
      first = to
      Fill()
    end
  end or nil
  Fill()
  menu:SetScale(anchor:GetEffectiveScale() / UIParent:GetEffectiveScale())
  menu:ClearAllPoints()
  menu:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
  menu.anchor = anchor
  menu:Show()
end

-- A dropdown for a list of choices: ARL, Leveling BiS's selector box (the
-- value in white, a grey chevron) opening Kit.Menu; Blizzard, the game's
-- dropdown where it has one, else a button opening its menu.
--   local dd = Kit.Dropdown(parent, width)
--   dd:Refresh(values, current, onPick)   values = { { value, label }, ... }
function Kit.Dropdown(parent, width)
  local dd
  if not Skin:IsOwn() then
    local ok, made = pcall(CreateFrame, "DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
    if ok and made and made.SetupMenu then
      dd = made
      dd:SetWidth(width or 190)
      function dd:Refresh(values, current, onPick)
        self:SetupMenu(function(_, root)
          for _, v in ipairs(values) do
            root:CreateRadio(v.label, function()
              return v.value == self.current
            end, function()
              onPick(v.value)
            end)
          end
        end)
        self.current = current
      end
      return dd
    end
    dd = Kit.Button(parent, "", width or 190)
    local arrow = dd:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    arrow:SetPoint("RIGHT", -6, 0)
    arrow:SetText("v")
    function dd:SetValue(text)
      self:SetText(text or "")
    end
  else
    dd = Skin:Selector(parent, width or 190, 22)
  end
  function dd:Refresh(values, current, onPick)
    self.values, self.current, self.onPick = values, current, onPick
    local label = current ~= nil and tostring(current) or ""
    for _, v in ipairs(values) do
      if v.value == current then
        label = v.label
      end
    end
    self:SetValue(label)
  end
  dd:SetScript("OnClick", function(self)
    local options = {}
    for _, v in ipairs(self.values or {}) do
      options[#options + 1] = { text = v.label, value = v.value, selected = v.value == self.current }
    end
    Kit.Menu(self, options, function(value)
      if self.onPick then
        self.onPick(value)
      end
    end)
  end)
  return dd
end

-- A scroll area: returns the scroll frame and its child (sized to width).
function Kit.Scroll(parent, name)
  local scroll = CreateFrame("ScrollFrame", name, parent, "UIPanelScrollFrameTemplate")
  Skin:ScrollBar(scroll)
  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(1, 1)
  scroll:SetScrollChild(child)
  return scroll, child
end

-- An item/spell icon button with a tooltip hook and an optional count.
function Kit.Icon(parent, size)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(size or 20, size or 20)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetAllPoints()
  b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 1, 1, 0.15)
  return b
end

-- Tooltips ----------------------------------------------------------------------

function Kit.TooltipSide(owner)
  local x = owner:GetCenter()
  if x and x * owner:GetEffectiveScale() > UIParent:GetWidth() * UIParent:GetEffectiveScale() / 2 then
    return "ANCHOR_LEFT"
  end
  return "ANCHOR_RIGHT"
end

function Kit.SimpleTooltip(owner, title, text)
  GameTooltip:SetOwner(owner, Kit.TooltipSide(owner))
  GameTooltip:SetText(title, 1, 1, 1)
  if text then
    GameTooltip:AddLine(text, 0.8, 0.8, 0.8, true)
  end
  GameTooltip:Show()
end

-- Shows a simple tooltip on hover.
function Kit.Tip(frame, title, text)
  frame:SetScript("OnEnter", function(self)
    Kit.SimpleTooltip(self, type(title) == "function" and title() or title, type(text) == "function" and text() or text)
  end)
  frame:SetScript("OnLeave", GameTooltip_Hide)
end

-- A row of filter buttons; the selected one is drawn in the accent colour.
-- list = { {key, label, width, tip}, ... }; set(key) runs on click.
function Kit.FilterButtons(bar, list, get, set)
  local buttons, prev = {}, nil
  for _, f in ipairs(list) do
    local b = Kit.SmallButton(bar, f.label, f.width or 44)
    b.key = f.key
    if prev then
      b:SetPoint("LEFT", prev, "RIGHT", 2, 0)
    else
      b:SetPoint("LEFT", 0, 0)
    end
    b:SetScript("OnClick", function(self)
      set(self.key)
      buttons.Paint()
    end)
    b:SetScript("OnEnter", function(self)
      Kit.SimpleTooltip(self, f.label, f.tip)
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    buttons[#buttons + 1] = b
    prev = b
  end
  function buttons.Paint()
    local ar, ag, ab = Skin:Accent()
    local dr, dg, db = 0.75, 0.75, 0.75
    if Skin:IsOwn() then
      dr, dg, db = Skin:Dim()
    end
    local current = get()
    for _, b in ipairs(buttons) do
      local fs = b:GetFontString()
      if fs then
        if b.key == current then
          fs:SetTextColor(ar, ag, ab)
        else
          fs:SetTextColor(dr, dg, db)
        end
      end
    end
  end
  buttons.last = prev
  return buttons
end

-- A thin rule (separator line).
function Kit.Rule(parent, alpha)
  local t = parent:CreateTexture(nil, "ARTWORK")
  t:SetHeight(1)
  t:SetColorTexture(1, 1, 1, alpha or 0.1)
  return Skin.Pixel(t)
end

-- A feature's movable box, kept where the player drags it: the centre's
-- offset from UIParent's centre, in UIParent units, in def.char[spec.key or
-- "position"] (what the "Reset position" preset clears). Returns place(),
-- which puts the frame back there (call it after a reset or a SetScale).
--   spec.x, spec.y   default offset
--   spec.secure      the frame holds a secure button (it's protected): no
--                    drag in combat, and moves wait for combat to end
--   spec.onMoved     fn() after a drag (e.g. to move a sibling box along)
--   spec.dock        { id, width, fixed, onWidth } for ARLE.UI.Dock (default:
--                    the feature's id, its width now), false to stay out of it.
--                    While docked, the column places it, and a drag takes it
--                    out (Shift+drag moves the column); dropped near the
--                    column (or another loose widget) it joins.
function Kit.Movable(f, def, spec)
  spec = spec or {}
  local key = spec.key or "position"
  local Secure = ARLE.Secure
  local Dock = ARLE.UI.Dock
  local dockId
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  local function Go()
    if dockId and Dock:IsDocked(dockId) then
      Dock:Changed()
      return
    end
    f:ClearAllPoints()
    local pos = def.char and def.char[key]
    local s = f:GetScale() -- offsets are in the frame's own (scaled) units
    f:SetPoint("CENTER", UIParent, "CENTER", (pos and pos[1] or spec.x or 0) / s, (pos and pos[2] or spec.y or 0) / s)
  end
  local function Place()
    if spec.secure then
      Secure:Run(Go, f)
    else
      Go()
    end
  end
  local moving, column
  local stopKey = {}
  -- Its current place becomes its own (leaving the dock, or after a drag).
  local function Save()
    local x, y = f:GetCenter()
    local cx, cy = UIParent:GetCenter()
    local s = f:GetScale()
    if x and cx then
      def.char[key] = { x * s - cx, y * s - cy }
    end
  end
  def:Script(f, "OnDragStart", function(self)
    if spec.secure and Secure:InCombat() then
      return
    end
    if dockId and Dock:DragStart(dockId) then
      column = true
      return
    end
    moving = true
    self:StartMoving()
  end)
  def:Script(f, "OnDragStop", function(self)
    if column then
      column = nil
      Dock:DragStop()
      if spec.onMoved then
        spec.onMoved()
      end
      return
    end
    if not moving then
      return
    end
    moving = nil
    local function Stop()
      self:StopMovingOrSizing()
      Save()
      Go()
      if dockId and Dock:TryJoin(dockId) and def.Debug then
        def:Debug("docked %s", dockId)
      end
      if spec.onMoved then
        spec.onMoved()
      end
    end
    if spec.secure then
      Secure:Run(Stop, stopKey) -- its own key: a Place queued after it must not replace it
    else
      Stop()
    end
  end)
  if Dock and spec.dock ~= false and def.id then
    local d = type(spec.dock) == "table" and spec.dock or {}
    dockId = Dock:Register({ id = d.id or (def.id .. (key ~= "position" and (":" .. key) or "")), width = d.width,
      fixed = d.fixed, onWidth = d.onWidth, secure = spec.secure }, f, Save, Place)
  end
  Place()
  return Place
end

-------------------------------------------------------------------------------
-- Kit.Card: the one look of every feature popup (reminders, alerts, status
-- boxes): a themed box with a thin accent edge on the left, an optional icon
-- top-left, up to three lines (text, sub, note) and a row of small buttons at
-- the bottom right, as tall as its text needs. Every popup is built from it,
-- so they share size, spacing, fonts and behaviour.
--
--   local card = Kit.Card(def, { icon = true, width = 280, strata = "MEDIUM",
--     move = { y = 120, secure = true, key = "position", onMoved = fn } })
--   card:SetLines(text, sub, note)     -- any may be nil (hidden)
--   card:AddButton("Dismiss", 52, fn)  -- right to left, in the order added
--   card:SetAccent(r, g, b)            -- the edge (and title) colour; default the theme's
--   card:Fit()                         -- height from the lines (SetLines calls it)
--   card.place()                       -- re-place it (Kit.Movable's), when move was given
-- A card holding a host secure button is protected: size and place it out of
-- combat (move.secure = true defers its moves; call Fit through Secure:Run).
-------------------------------------------------------------------------------

-- width, padding, icon, accent edge and button height; the gaps under the
-- text (before the sub line), under the sub line (before the note), between
-- the lines and the buttons, and between two buttons.
Kit.CARD = { width = 280, pad = 8, icon = 32, edge = 3, button = 16, subGap = 3, noteGap = 2, buttonsGap = 6,
  buttonGap = 4 }

function Kit.Card(def, spec)
  spec = spec or {}
  local C = Kit.CARD
  local f = Skin:CreateTooltipWindow(nil, UIParent)
  f:SetFrameStrata(spec.strata or "MEDIUM")
  f:SetWidth(spec.width or C.width)
  f:SetHeight(C.icon + 2 * C.pad)

  local inset = Skin.EDGE -- (inside the frame's border)
  f.edge = f:CreateTexture(nil, "OVERLAY")
  f.edge:SetPoint("TOPLEFT", inset, -inset)
  f.edge:SetPoint("BOTTOMLEFT", inset, inset)
  f.edge:SetWidth(C.edge)

  local left = C.pad + C.edge
  if spec.icon then
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(C.icon, C.icon)
    f.icon:SetPoint("TOPLEFT", left, -C.pad)
    f.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  end

  f.text = Kit.Text(f, spec.titleFont or "GameFontHighlight")
  if f.icon then
    f.text:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", C.pad, 0)
  else
    f.text:SetPoint("TOPLEFT", left, -C.pad)
  end
  f.text:SetPoint("RIGHT", -C.pad, 0)
  f.text:SetWordWrap(true)

  f.sub = Kit.Text(f, "GameFontNormalSmall")
  f.sub:SetPoint("TOPLEFT", f.text, "BOTTOMLEFT", 0, -C.subGap)
  f.sub:SetPoint("RIGHT", -C.pad, 0)
  f.sub:SetWordWrap(true)

  f.note = Kit.Text(f, "GameFontDisableSmall")
  f.note:SetPoint("TOPLEFT", f.sub, "BOTTOMLEFT", 0, -C.noteGap)
  f.note:SetPoint("RIGHT", -C.pad, 0)
  f.note:SetWordWrap(true)

  f.buttons = {}
  -- extra: px a feature's own content needs below the lines (a bar)
  f.extra = 0

  function f:SetAccent(r, g, b)
    if not r then
      r, g, b = Skin:Accent()
    end
    self.edge:SetColorTexture(r, g, b, 0.9)
  end

  function f:AddButton(label, width, fn)
    local b = Kit.SmallButton(self, label, width)
    local prev = self.buttons[#self.buttons]
    if prev then
      b:SetPoint("RIGHT", prev, "LEFT", -C.buttonGap, 0)
    else
      b:SetPoint("BOTTOMRIGHT", -C.pad, C.pad)
    end
    if fn then
      def:Script(b, "OnClick", fn)
    end
    self.buttons[#self.buttons + 1] = b
    return b
  end

  local function H(fs)
    return fs:IsShown() and (fs:GetText() or "") ~= "" and fs:GetStringHeight() or 0
  end

  function f:Fit()
    local h = C.pad + H(self.text)
    local sub, note = H(self.sub), H(self.note)
    if sub > 0 then
      h = h + C.subGap + sub
    end
    if note > 0 then
      h = h + C.noteGap + note
    end
    h = h + self.extra
    local anyButton = false
    for _, b in ipairs(self.buttons) do
      anyButton = anyButton or b:IsShown()
    end
    if anyButton then
      h = h + C.buttonsGap + C.button
    end
    h = h + C.pad
    if self.icon and self.icon:IsShown() then
      h = math.max(h, C.icon + 2 * C.pad)
    end
    self:SetHeight(math.ceil(h))
  end

  function f:SetLines(text, sub, note)
    self.text:SetText(text or "")
    self.sub:SetText(sub or "")
    self.note:SetText(note or "")
    self.sub:SetShown(sub ~= nil and sub ~= "")
    self.note:SetShown(note ~= nil and note ~= "")
    self:Fit()
  end

  f:SetAccent()
  if spec.move then
    f.place = Kit.Movable(f, def, spec.move)
  end
  f:Hide()
  return f
end

-------------------------------------------------------------------------------
-- Kit.Panel: a feature's floating widget (Layer Bridge, GPH Tracker, ...) as
-- Leveling BiS's side panel (its wish list panel, W.Window + W.TitleBand +
-- W.PanelIcon; ARL theme, used with its author's permission): the window's
-- fill and 1px edge, a 30 px title band (darker, a faint rule under it) with
-- the feature's drawn sign 18 across in the accent, the title in softened
-- gold, an optional small status text after it, bare signs and the close
-- cross on the band's right. A click on the title band folds the panel, a
-- drag moves it (no +/- buttons, the user's call 2026-12-19); while the
-- mouse is on the band, Leveling BiS's chevron shows which way it folds.
-- Blizzard theme: the tooltip box, a 24 px band, the game's gold title.
--
--   local p = Kit.Panel(def, {
--     width = 252, icon = "SignLayers", title = "Layer A",
--     top = 20,                      -- px always shown under the band (else 0)
--     folded = fn() -> bool,         -- foldable when given; onFold(bool) sets it
--     onFold = fn(folded),
--     close = fn,                    -- the close cross (else none)
--     move = { x, y, key, onMoved }, -- Kit.Movable on the panel
--   })
--   p.top, p.body                    frames to fill (body hides when folded)
--   p:SetTitle(text) p:SetStatus(text, r, g, b) p:SetIconColor(r, g, b)
--   p:AddSign(file, tip, onClick)    bare signs on the band, right to left
--   p:SetBodyHeight(h) p:Fit()       height from top + body (+ fold)
--   p:SetLocked(bool)                no dragging
-------------------------------------------------------------------------------

Kit.PANEL = { band = 30, bandBlizzard = 24, pad = 8, icon = 18, gap = 6 }

function Kit.Panel(def, spec)
  spec = spec or {}
  local P = Kit.PANEL
  local own = Skin:IsOwn()
  local E = Skin.EDGE
  local band = own and P.band or P.bandBlizzard
  local f = Skin:CreateTooltipWindow(spec.name, spec.parent or UIParent)
  f:SetFrameStrata(spec.strata or "MEDIUM")
  f:SetWidth(spec.width or 252)
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  f.bandH = band
  f.topH, f.bodyH = spec.top or 0, 0

  if own then
    local tex = f:CreateTexture(nil, "BORDER")
    tex:SetPoint("TOPLEFT", E, -E)
    tex:SetPoint("TOPRIGHT", -E, -E)
    tex:SetHeight(band)
    tex:SetColorTexture(0, 0, 0, 0.35)
    Skin.Pixel(tex)
    f.rule = Kit.Rule(f, 0.08)
    f.rule:SetPoint("TOPLEFT", tex, "BOTTOMLEFT")
    f.rule:SetPoint("TOPRIGHT", tex, "BOTTOMRIGHT")
  end

  local head = CreateFrame("Button", nil, f)
  head:SetPoint("TOPLEFT", E, -E)
  head:SetPoint("TOPRIGHT", -E, -E)
  head:SetHeight(band)
  head:RegisterForClicks("LeftButtonUp")
  f.head = head

  f.icon = head:CreateTexture(nil, "OVERLAY")
  f.icon:SetSize(P.icon, P.icon)
  f.icon:SetPoint("LEFT", own and 10 or 6, 0)
  f.title = head:CreateFontString(nil, "OVERLAY")
  f.title:SetFontObject(Skin:FontObject(own and "GameFontNormal" or "GameFontNormalSmall"))
  f.title:SetJustifyH("LEFT")
  f.title:SetWordWrap(false)
  if own then
    f.title:SetTextColor(Skin:TitleColor())
  end

  local function SetIcon(file)
    file = Skin:SignFile(file)
    f.icon:SetTexture(file)
    f.icon.sign = not (type(file) == "string" and file:find("Icons"))
    if f.icon.sign then
      f.icon:SetTexCoord(0, 1, 0, 1)
    else
      f.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
    f.icon:SetShown(file ~= nil)
    f.title:ClearAllPoints()
    if file then
      f.title:SetPoint("LEFT", f.icon, "RIGHT", 7, 0)
    else
      f.title:SetPoint("LEFT", own and 12 or 6, 0)
    end
  end
  function f:SetIcon(file)
    SetIcon(file)
    self:SetIconColor(self.iconColor and unpack(self.iconColor))
  end
  -- The sign's colour: the accent (nil), or a state's.
  function f:SetIconColor(r, g, b)
    self.iconColor = r and { r, g, b } or nil
    if not self.icon.sign then
      self.icon:SetVertexColor(1, 1, 1)
    elseif r then
      self.icon:SetVertexColor(r, g, b)
    else
      self.icon:SetVertexColor(Skin:Accent())
    end
  end

  -- The right end of the band: the close cross, then the signs leftwards.
  local rightmost
  if spec.close then
    if own then
      f.close = Skin:CloseButton(f, spec.close)
    else
      f.close = Kit.SmallButton(f, "x", 18)
      f.close:SetPoint("TOPRIGHT", -(E + 3), -(E + (band - Kit.CARD.button) / 2))
      def:Script(f.close, "OnClick", spec.close)
    end
    f.close:SetFrameLevel(head:GetFrameLevel() + 2)
    rightmost = f.close
  end
  f.signs = {}
  function f:AddSign(file, tip, onClick)
    local b = Skin:BareSign(self, file)
    b:SetFrameLevel(head:GetFrameLevel() + 2)
    local prev = self.signs[#self.signs] or rightmost
    if prev then
      b:SetPoint("RIGHT", prev, "LEFT", prev == rightmost and -4 or -2, 0)
    else
      b:SetPoint("TOPRIGHT", -(E + 6), -(E + (band - 18) / 2))
    end
    if onClick then
      def:Script(b, "OnClick", onClick)
    end
    if tip then
      b.onEnter = function(self)
        local t, text = tip, nil
        if type(tip) == "function" then
          t, text = tip()
        elseif type(tip) == "table" then
          t, text = tip[1], tip[2]
        end
        if t then
          Kit.SimpleTooltip(self, t, type(text) == "function" and text() or text)
        end
      end
    end
    self.signs[#self.signs + 1] = b
    self:Lay()
    return b
  end

  -- Leveling BiS's chevron, while the mouse is on a foldable band: down to
  -- unfold, up to fold.
  f.caret = head:CreateTexture(nil, "OVERLAY")
  f.caret:SetSize(10, 10)
  f.caret:SetTexture(Skin.MEDIA .. "Caret")
  f.caret:SetVertexColor(0.5, 0.5, 0.5)
  f.caret:SetAlpha(0)

  f.status = head:CreateFontString(nil, "OVERLAY")
  f.status:SetFontObject(Skin:FontObject("GameFontHighlightSmall"))
  f.status:SetJustifyH("LEFT")
  f.status:SetWordWrap(false)

  -- Lays out the band's middle: the chevron left of the signs, the status
  -- between the title and it.
  function f:Lay()
    local leftOf = self.signs[#self.signs] or rightmost
    self.caret:ClearAllPoints()
    if leftOf then
      self.caret:SetPoint("RIGHT", leftOf, "LEFT", -4, 0)
    else
      self.caret:SetPoint("RIGHT", head, "RIGHT", -10, 0)
    end
    self.status:ClearAllPoints()
    self.status:SetPoint("LEFT", self.title, "RIGHT", 6, 0)
    self.status:SetPoint("RIGHT", self.caret, "LEFT", -4, 0)
  end

  function f:SetTitle(text)
    self.title:SetText(text or "")
  end
  function f:SetStatus(text, r, g, b)
    self.status:SetText(text or "")
    if r then
      self.status:SetTextColor(r, g, b)
    else
      self.status:SetTextColor(Skin:Dim())
    end
  end

  f.top = CreateFrame("Frame", nil, f)
  f.top:SetPoint("TOPLEFT", E + P.pad, -(E + band + P.pad))
  f.top:SetPoint("TOPRIGHT", -(E + P.pad), -(E + band + P.pad))
  f.top:SetHeight(math.max(1, f.topH))
  f.body = CreateFrame("Frame", nil, f)
  f.body:SetPoint("LEFT", E + P.pad, 0)
  f.body:SetPoint("RIGHT", -(E + P.pad), 0)
  f.body:SetHeight(1)

  local function Folded()
    return spec.folded and spec.folded() and true or false
  end
  f.IsFolded = Folded
  f.foldable = spec.folded ~= nil

  function f:SetBodyHeight(h)
    self.bodyH = math.max(0, h or 0)
    self:Fit()
  end
  function f:SetTopHeight(h)
    self.topH = math.max(0, h or 0)
    self.top:SetHeight(math.max(1, self.topH))
    self:Fit()
  end
  function f:Fit()
    local folded = Folded()
    local h = 2 * E + band
    local y = E + band
    self.top:SetShown(self.topH > 0)
    if self.topH > 0 then
      y = y + P.pad + self.topH
    end
    local showBody = not folded and self.bodyH > 0
    self.body:SetShown(showBody)
    if showBody then
      local gap = self.topH > 0 and P.gap or P.pad
      self.body:ClearAllPoints()
      self.body:SetPoint("TOPLEFT", E + P.pad, -(y + gap))
      self.body:SetPoint("TOPRIGHT", -(E + P.pad), -(y + gap))
      self.body:SetHeight(self.bodyH)
      y = y + gap + self.bodyH
    end
    if y > E + band then
      h = y + P.pad + E
    end
    self:SetHeight(math.ceil(h))
    if self.rule then
      self.rule:SetShown(y > E + band)
    end
    -- (the chevron points the way a click goes: down to unfold)
    if folded then
      self.caret:SetTexCoord(0, 1, 0, 1)
    else
      self.caret:SetTexCoord(0, 1, 1, 0)
    end
  end

  def:Script(head, "OnEnter", function()
    if f.foldable then
      f.caret:SetAlpha(1)
      f.caret:SetVertexColor(Skin:Accent())
    end
    if spec.onEnter then
      spec.onEnter(head)
    end
  end)
  def:Script(head, "OnLeave", function()
    f.caret:SetAlpha(0)
    f.caret:SetVertexColor(0.5, 0.5, 0.5)
    if spec.onLeave then
      spec.onLeave(head)
    end
  end)
  def:Script(head, "OnClick", function(_, button)
    if spec.onClick and spec.onClick(button) then
      return
    end
    if f.foldable and spec.onFold then
      spec.onFold(not Folded())
    end
  end)

  if spec.move then
    f.place = Kit.Movable(f, def, spec.move)
    head:RegisterForDrag("LeftButton")
    def:Script(head, "OnDragStart", function()
      local fn = f:GetScript("OnDragStart")
      if fn then
        fn(f)
      end
    end)
    def:Script(head, "OnDragStop", function()
      local fn = f:GetScript("OnDragStop")
      if fn then
        fn(f)
      end
    end)
  end
  function f:SetLocked(locked)
    if locked then
      self:RegisterForDrag()
      head:RegisterForDrag()
    elseif spec.move then
      self:RegisterForDrag("LeftButton")
      head:RegisterForDrag("LeftButton")
    end
  end

  SetIcon(spec.icon)
  f:SetIconColor()
  f:SetTitle(spec.title)
  f:SetStatus(nil)
  f:Lay()
  f:Fit()
  f:Hide()
  return f
end
