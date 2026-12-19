-- Theme adapters: the panel asks for a "window", "button", "check", ... and
-- this file paints it in the chosen theme. Two themes:
--
--   arl        ARL's own look (the default): Forever Leveling BiS's Modern
--              theme. UI look and widgets after Forever Leveling BiS by
--              Thunder, used with the author's permission as reported by
--              the user, 2026-12-19 (its palette, widget sizes and
--              behaviour from its Theme.lua / Widgets.lua, and its art in
--              Media/: Close, Caret, Search). Cool near-black surfaces,
--              each step a little lighter than the one under it; only what
--              floats (windows, popups) has a 1px edge, controls and panes
--              are flat fills; on/off switches with a knob on a sunk track;
--              a slim scroll thumb; a gold (or class colour) accent;
--              softened gold titles; the UI addon's font, one point smaller
--              than the game's.
--   blizzard   the game's stock templates, no repaint.
--
-- Settings and /arl theme pick one; it applies after a reload. A saved
-- theme that's no longer offered (FF VII, EllesmereUI, ElvUI, Automatic,
-- dropped on 2026-12-19) becomes arl once, in InitDB (Core/DB.lua). Every
-- repaint is protected: a template changing shape degrades to the stock
-- look instead of breaking the panel.
local _, ns = ...
local ARLE = ns.ARLE

local Skin = {}
ARLE.Skin = Skin

local WHITE = "Interface\\Buttons\\WHITE8X8"
Skin.MEDIA = "Interface\\AddOns\\ARLExtensions\\Media\\"

-- ARL's palette: Forever Leveling BiS's Modern theme (its Theme.lua). An entry is
-- { r, g, b, a } plus an optional `edge` = { r, g, b, a }: its 1px border
-- (else `border`). Controls and panes take their own colour as the edge, so
-- it doesn't show until a state recolours it (a focused text box, a switch).
local function Same(c)
  return { c[1], c[2], c[3], c[4], edge = { c[1], c[2], c[3], 1 } }
end
local SURFACE = { 0.125, 0.141, 0.173, 1 }
local ARL = {
  window = { 0.059, 0.067, 0.082, 0.95 }, -- windows, popups (with the border)
  box = Same({ 0.082, 0.094, 0.118, 1 }), -- panes inside a window
  surface = Same(SURFACE),                -- buttons
  field = Same(SURFACE),                  -- text boxes (dropdowns add the border: Skin:Dropdown)
  border = { 0.2, 0.22, 0.26, 1 },        -- the edge of what floats
  dim = { 0.6, 0.63, 0.68 },              -- labels that aren't selected
  gold = { 1, 0.82, 0 },
  title = { 0.91, 0.77, 0.35 },           -- title bars: the game's gold, softened
  text = { 0.92, 0.93, 0.95 },
  deep = { 0.035, 0.039, 0.05 },          -- sunk under the window: switch tracks
  raised = { 0.165, 0.184, 0.224 },       -- a switch track's edge, the picked choice
  thumb = { 0.23, 0.25, 0.3 },            -- scroll thumbs
  knob = { 0.35, 0.38, 0.43 },            -- a switch's knob while off
  popup = { 0.05, 0.05, 0.05, 0.97 },     -- dropdown lists (with the border)
}
Skin.ARL = ARL
Skin.TITLE_H = 30 -- the ARL window's title band
Skin.EDGE = 1     -- the border of every ARL frame: content inside a frame keeps this far in
Skin.HOVER = 0.08 -- the white over a control or row under the mouse

local LABELS = { arl = "ARL", blizzard = "Blizzard" }

-- The theme in use this session, latched on first ask (a repaint can't be
-- undone without a reload anyway).
function Skin:Theme()
  if self.theme then
    return self.theme
  end
  local want = ARLE.db and ARLE.db.theme
  self.requested = want or "arl"
  self.theme = want == "blizzard" and "blizzard" or "arl"
  return self.theme
end

function Skin:ThemeLabel()
  return LABELS[self:Theme()]
end

-- ARL's own theme: drawn by this file's renderer (else the stock look).
function Skin:IsOwn()
  return self:Theme() == "arl"
end

local function Try(fn, ...)
  local ok, err = pcall(fn, ...)
  if not ok and ARLE.debug then
    ARLE:Print("skin: " .. tostring(err))
  end
  return ok
end

-- The accent: gold, or the player's class colour (Settings: Accent colour);
-- "flb" (the default) follows Forever Leveling BiS's own accent setting (its
-- saved display.accent, read only), gold without it.
local function AccentChoice()
  local want = ARLE.db and ARLE.db.accent or "flb"
  if want == "flb" then
    local db = rawget(_G, "ForeverLevelingBiSDB")
    local display = type(db) == "table" and type(db.display) == "table" and db.display
    return display and display.accent == "class" and "class" or "gold"
  end
  return want
end

local function ArlAccent()
  if AccentChoice() == "class" then
    local _, class = UnitClass("player")
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if c then
      return c.r, c.g, c.b
    end
  end
  return ARL.gold[1], ARL.gold[2], ARL.gold[3]
end

-- A 1-unit line or edge drawn on whole pixels: at a UI scale that isn't 1,
-- a line sitting between two pixels was smeared over both (the /arl title
-- band's rule showed 2 px while the widgets' showed 1, 0.35.1).
local function Pixel(tex)
  if tex.SetSnapToPixelGrid then
    tex:SetSnapToPixelGrid(true)
    tex:SetTexelSnappingBias(0)
  end
  return tex
end
Skin.Pixel = Pixel

local function Fill(tex, color)
  tex:SetColorTexture(color[1], color[2], color[3], color[4] or 1)
end

-- A frame's fill with its 1px border, drawn on the frame itself (no template
-- needed), from a palette entry. Returns the fill; frame.arlEdges holds the
-- four edges a state recolours (frame.arlRest: their colour at rest).
local function Flat(frame, color, layer)
  layer = layer or "BACKGROUND"
  local bg = frame:CreateTexture(nil, layer, nil, -8)
  bg:SetAllPoints()
  Fill(bg, color)
  local rgba = color.edge or ARL.border
  local edges = {}
  local function Edge(p1, p2, w, h)
    local t = frame:CreateTexture(nil, layer, nil, -6)
    t:SetPoint(p1)
    t:SetPoint(p2)
    if w then
      t:SetWidth(w)
    else
      t:SetHeight(h)
    end
    t:SetColorTexture(rgba[1], rgba[2], rgba[3], rgba[4] or 1)
    Pixel(t)
    edges[#edges + 1] = t
  end
  Edge("TOPLEFT", "TOPRIGHT", nil, 1)
  Edge("BOTTOMLEFT", "BOTTOMRIGHT", nil, 1)
  Edge("TOPLEFT", "BOTTOMLEFT", 1, nil)
  Edge("TOPRIGHT", "BOTTOMRIGHT", 1, nil)
  frame.arlBg, frame.arlEdges, frame.arlRest = bg, edges, rgba
  return bg
end
Skin.Flat = Flat

local function SetEdges(frame, r, g, b, a)
  for _, t in ipairs(frame.arlEdges or {}) do
    t:SetColorTexture(r, g, b, a or 1)
  end
end

-- The edges back to their colour at rest.
local function RestEdges(frame)
  local c = frame.arlRest or ARL.border
  SetEdges(frame, c[1], c[2], c[3], c[4] or 1)
end

-- Hides a template's own art (Blizzard buttons, input boxes, dropdowns):
-- alpha only, nothing is reparented.
local TEMPLATE_PARTS = { "Left", "Middle", "Right", "Mid", "LeftDisabled", "MiddleDisabled", "RightDisabled" }
local STATE_TEXTURES = { "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture", "GetCheckedTexture",
  "GetDisabledCheckedTexture", "GetDisabledTexture" }
local function StripArt(frame, keep)
  for _, region in ipairs({ frame:GetRegions() }) do
    if region.GetObjectType and region:GetObjectType() == "Texture" and region ~= keep
        and region ~= frame.arlBg then
      region:SetAlpha(0)
    end
  end
  for _, key in ipairs(TEMPLATE_PARTS) do
    local t = frame[key]
    if t and t.SetAlpha then
      t:SetAlpha(0)
    end
  end
  for _, getter in ipairs(STATE_TEXTURES) do
    local t = frame[getter] and frame[getter](frame)
    if t then
      t:SetAlpha(0)
    end
  end
end

local function Hover(frame)
  local hl = frame:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 1, 1, Skin.HOVER)
  return hl
end

-- Faded while disabled, like the rest of the look.
local function FadeWhenDisabled(frame)
  local function State()
    frame:SetAlpha(frame:IsEnabled() and 1 or 0.45)
  end
  hooksecurefunc(frame, "SetEnabled", State)
  hooksecurefunc(frame, "Enable", State)
  hooksecurefunc(frame, "Disable", State)
  return State
end

-------------------------------------------------------------------------------
-- Windows and panes
-------------------------------------------------------------------------------

-- The Blizzard window template, or a plain backdrop frame ARL paints.
function Skin:CreateWindow(name, parent)
  local own = self:IsOwn()
  local frame
  if not own then
    local ok, made = pcall(CreateFrame, "Frame", name, parent, "BasicFrameTemplateWithInset")
    if ok then
      frame = made
      frame.stock = true
    end
  end
  if not frame then
    local ok, made = pcall(CreateFrame, "Frame", name, parent, "BackdropTemplate")
    frame = ok and made or CreateFrame("Frame", name, parent)
  end

  if own then
    Flat(frame, ARL.window)
    -- Title band: a darker strip with a faint rule under it.
    local band = frame:CreateTexture(nil, "BORDER")
    band:SetPoint("TOPLEFT", self.EDGE, -self.EDGE)
    band:SetPoint("TOPRIGHT", -self.EDGE, -self.EDGE)
    band:SetHeight(self.TITLE_H)
    band:SetColorTexture(0, 0, 0, 0.35)
    local rule = frame:CreateTexture(nil, "BORDER", nil, 1)
    rule:SetPoint("TOPLEFT", band, "BOTTOMLEFT")
    rule:SetPoint("TOPRIGHT", band, "BOTTOMRIGHT")
    rule:SetHeight(1)
    rule:SetColorTexture(1, 1, 1, 0.08)
    Pixel(rule)
    Pixel(band)
    frame.arl = true
  elseif not frame.stock and frame.SetBackdrop then
    frame:SetBackdrop({
      bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
      edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
      tile = true,
      tileSize = 32,
      edgeSize = 32,
      insets = { left = 11, right = 12, top = 12, bottom = 11 },
    })
  end
  return frame
end

-- A floating, tooltip-like window (Kit.Card, ARLE.UI.Window): ARL's window
-- look, or the stock tooltip backdrop.
function Skin:CreateTooltipWindow(name, parent)
  local ok, frame = pcall(CreateFrame, "Frame", name, parent, "BackdropTemplate")
  if not ok then
    frame = CreateFrame("Frame", name, parent)
  end
  if self:IsOwn() then
    Flat(frame, ARL.window)
  elseif frame.SetBackdrop then
    frame:SetBackdrop({
      bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true,
      tileSize = 16,
      edgeSize = 16,
      insets = { left = 4, right = 4, top = 4, bottom = 4 },
    })
    frame:SetBackdropColor(0.06, 0.06, 0.08, 0.94)
    frame:SetBackdropBorderColor(0.6, 0.6, 0.65, 1)
  end
  return frame
end

-- A sub-panel (list pane, details pane): a flat box a step lighter than the
-- window, or a dark wash.
function Skin:Panel(frame)
  if self:IsOwn() then
    Flat(frame, ARL.box)
  else
    local bg = frame:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, 0.35)
  end
end

-------------------------------------------------------------------------------
-- Fonts
-------------------------------------------------------------------------------

-- The UI addon's font file (EllesmereUI's, else ElvUI's), or nil.
local function UIFontPath()
  if EllesmereUI and EllesmereUI.GetFontPath then
    local ok, path = pcall(EllesmereUI.GetFontPath)
    if ok and path then
      return path
    end
  end
  local engine = _G.ElvUI
  local E = type(engine) == "table" and engine[1]
  return type(E) == "table" and E.media and E.media.normFont or nil
end

-- ARL's copy of a game font object (GameFontHighlightSmall, ...), as
-- Leveling BiS makes its own: the UI addon's font, one point smaller (the
-- game's are cramped in the rows), the game font's colour and outline.
-- Blizzard: the game's own object. Made on first use, after the UI addon
-- has set its fonts.
local fontCopies = {}
function Skin:FontObject(base)
  local src = _G[base]
  if not self:IsOwn() or not src then
    return src
  end
  local f = fontCopies[base]
  if f then
    return f
  end
  f = CreateFont("ARLEFont" .. base:gsub("^GameFont", ""))
  f:CopyFontObject(src)
  local path, size, flags = src:GetFont()
  if size then
    if f:SetFont(UIFontPath() or path, size - 1, flags or "") == false then
      f:SetFont(path, size - 1, flags or "")
    end
  end
  fontCopies[base] = f
  return f
end

-- Re-fonts a FontString made from a game font to the theme's font (the UI
-- addon's if one is loaded, one point smaller than the game's).
function Skin:Font(fs)
  if not self:IsOwn() then
    return
  end
  Try(function()
    if fs.arlFont then
      return
    end
    fs.arlFont = true
    local path, size, flags = fs:GetFont()
    if size then
      fs:SetFont(UIFontPath() or path, size - 1, flags or "")
    end
  end)
end

-------------------------------------------------------------------------------
-- Widgets (ARL theme). Leveling BiS's Modern widgets (Widgets.lua: FlatButton,
-- ToggleRow, EditBox, Selector, CloseButton, ScrollBar), ported with its
-- author's permission: sizes, colours, art and behaviour as there. Kit
-- (Kit.lua) builds these in the ARL theme and the game's templates in the
-- Blizzard one.
-------------------------------------------------------------------------------

local GREY = 0.75   -- a cross or sign at rest (takes the accent on hover)
local CARET_GREY = 0.5

-- A flat button: the surface colour, no outline, 8 % white on hover, small
-- white text. Faded while disabled.
function Skin:FlatButton(parent, text, width, height, name)
  local b = CreateFrame("Button", name, parent)
  b:SetSize(width or 100, height or 20)
  Flat(b, ARL.surface)
  Hover(b)
  -- (its own FontString, as the game's template has, so GetFontString works
  -- before any text is set)
  local fs = b:CreateFontString(nil, "OVERLAY")
  fs:SetFontObject(self:FontObject("GameFontHighlightSmall"))
  fs:SetPoint("CENTER")
  b:SetFontString(fs)
  b:SetNormalFontObject(self:FontObject("GameFontHighlightSmall"))
  b:SetDisabledFontObject(self:FontObject("GameFontDisableSmall"))
  b:SetText(text or "")
  FadeWhenDisabled(b)
  return b
end

-- The on/off switch (Leveling BiS's ToggleRow switch) as a CheckButton: a
-- 28 x 14 sunk track with a raised edge, a square 8 px knob 3 px in, grey
-- off, the accent on.
local SWITCH_W, SWITCH_H, KNOB, KNOB_IN = 28, 14, 8, 3
function Skin:Switch(parent, name)
  local check = CreateFrame("CheckButton", name, parent)
  check:SetSize(SWITCH_W + 4, SWITCH_H + 4)
  local track = CreateFrame("Frame", nil, check)
  track:SetSize(SWITCH_W, SWITCH_H)
  track:SetPoint("CENTER")
  track:EnableMouse(false)
  Flat(track, { ARL.deep[1], ARL.deep[2], ARL.deep[3], 1, edge = ARL.raised }, "ARTWORK")
  local knob = track:CreateTexture(nil, "OVERLAY")
  knob:SetSize(KNOB, KNOB)
  local function Update()
    knob:ClearAllPoints()
    if check:GetChecked() then
      knob:SetPoint("RIGHT", track, "RIGHT", -KNOB_IN, 0)
      local r, g, b = ArlAccent()
      knob:SetColorTexture(r, g, b, 1)
    else
      knob:SetPoint("LEFT", track, "LEFT", KNOB_IN, 0)
      knob:SetColorTexture(ARL.knob[1], ARL.knob[2], ARL.knob[3], 1)
    end
    track:SetAlpha(check:IsEnabled() and 1 or 0.45)
  end
  hooksecurefunc(check, "SetChecked", Update)
  hooksecurefunc(check, "SetEnabled", Update)
  hooksecurefunc(check, "Enable", Update)
  hooksecurefunc(check, "Disable", Update)
  check:HookScript("OnClick", Update)
  check.arlSwitch = Update
  Update()
  return check
end

-- A flat text box like the selectors: the field colour, no outline until it
-- has focus (then the accent), small white text 6 px in; Enter and Escape
-- let go of it.
function Skin:FlatEditBox(parent, width, height, name)
  local box = CreateFrame("EditBox", name, parent)
  box:SetSize(width or 160, height or 22)
  Flat(box, ARL.field)
  box:SetFontObject(self:FontObject("GameFontHighlightSmall"))
  box:SetTextInsets(6, 6, 0, 0)
  box:SetAutoFocus(false)
  box:HookScript("OnEditFocusGained", function(self)
    local r, g, b = ArlAccent()
    SetEdges(self, r, g, b, 1)
  end)
  box:HookScript("OnEditFocusLost", function(self)
    RestEdges(self)
    self:HighlightText(0, 0)
  end)
  box:SetScript("OnEnterPressed", box.ClearFocus)
  box:SetScript("OnEscapePressed", box.ClearFocus)
  return box
end

-- Leveling BiS's selector box: a 22 px field-coloured button, the value in
-- small white text 7 px in, a grey chevron 6 px from the right that takes
-- the accent on hover. box:SetValue(text). The caller sets OnClick.
function Skin:Selector(parent, width, height)
  local value = CreateFrame("Button", nil, parent)
  value:SetSize(width or 190, height or 22)
  Flat(value, ARL.field)
  Hover(value)
  local caret = value:CreateTexture(nil, "OVERLAY")
  caret:SetSize(10, 10)
  caret:SetPoint("RIGHT", value, "RIGHT", -6, 0)
  caret:SetTexture(self.MEDIA .. "Caret")
  caret:SetVertexColor(CARET_GREY, CARET_GREY, CARET_GREY)
  value.caret = caret
  value.text = value:CreateFontString(nil, "OVERLAY")
  value.text:SetFontObject(self:FontObject("GameFontHighlightSmall"))
  value.text:SetPoint("LEFT", value, "LEFT", 7, 0)
  value.text:SetPoint("RIGHT", caret, "LEFT", -4, 0)
  value.text:SetJustifyH("LEFT")
  value.text:SetWordWrap(false)
  value:HookScript("OnEnter", function(self)
    if self:IsEnabled() then
      caret:SetVertexColor(ArlAccent())
    end
  end)
  value:HookScript("OnLeave", function()
    caret:SetVertexColor(CARET_GREY, CARET_GREY, CARET_GREY)
  end)
  function value:SetValue(text)
    self.text:SetText(text or "")
  end
  FadeWhenDisabled(value)
  return value
end

-- A close button for a window: Leveling BiS's 20 px square in the button
-- colour (no frame) with its grey cross (Media/Close, 10 px) that takes the
-- accent on hover, in the title band's top right. Blizzard: the stock one.
function Skin:CloseButton(parent, onClick)
  if not self:IsOwn() then
    local b = CreateFrame("Button", nil, parent, "UIPanelCloseButton")
    b:SetPoint("TOPRIGHT", -4, -4)
    if onClick then
      b:SetScript("OnClick", onClick)
    end
    return b
  end
  local size = 20
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(size, size)
  local inset = self.EDGE + (self.TITLE_H - size) / 2 -- (centred in the title band)
  b:SetPoint("TOPRIGHT", -inset, -inset)
  Flat(b, ARL.surface)
  Hover(b)
  local cross = b:CreateTexture(nil, "OVERLAY")
  cross:SetSize(10, 10)
  cross:SetPoint("CENTER")
  cross:SetTexture(self.MEDIA .. "Close")
  cross:SetVertexColor(GREY, GREY, GREY)
  b.cross = cross
  b:SetScript("OnEnter", function()
    cross:SetVertexColor(ArlAccent())
  end)
  b:SetScript("OnLeave", function()
    cross:SetVertexColor(GREY, GREY, GREY)
  end)
  b:SetScript("OnClick", onClick or function()
    parent:Hide()
  end)
  return b
end

-- A sign file: a name in ARL's Media folder ("PanelSettings", Leveling BiS's
-- drawn signs and ARL's own, tools/panel_icons.py), or a full texture path.
function Skin:SignFile(file)
  if type(file) == "string" and not file:find("[\\/]") then
    return self.MEDIA .. file
  end
  return file
end

local SIGN_REST = { 0.79, 0.8, 0.83 } -- Leveling BiS's sign grey on a button
local BARE_REST = 0.6                  -- its bare icons' grey (the wish list's Sort)

-- Leveling BiS's sign button (W.SignButton): a flat button, 28 x 22 unless
-- asked, its drawn sign 18 across in light grey; b:SetActive(on) lights it as
-- a picked choice (the fill tinted toward the accent, the sign in it).
-- Blizzard: the game's panel button with the sign on it.
function Skin:SignButton(parent, file, width, height, signSize)
  local b
  if self:IsOwn() then
    b = self:FlatButton(parent, "", width or 28, height or 22)
  else
    b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width or 28, height or 22)
  end
  b.sign = b:CreateTexture(nil, "ARTWORK")
  local size = signSize or math.min(18, (height or 22) - 4)
  b.sign:SetSize(size, size)
  b.sign:SetPoint("CENTER")
  b.sign:SetTexture(self:SignFile(file))
  b.sign:SetVertexColor(SIGN_REST[1], SIGN_REST[2], SIGN_REST[3])
  function b:SetSign(f)
    self.sign:SetTexture(Skin:SignFile(f))
  end
  function b:SetActive(on)
    self.active = on and true or nil
    if on then
      local r, g, bl = ArlAccent()
      if self.arlBg then
        local s = SURFACE
        self.arlBg:SetColorTexture(s[1] + (r - s[1]) * 0.2, s[2] + (g - s[2]) * 0.2, s[3] + (bl - s[3]) * 0.2, 1)
      end
      self.sign:SetVertexColor(r, g, bl)
    else
      if self.arlBg then
        Fill(self.arlBg, ARL.surface)
      end
      self.sign:SetVertexColor(SIGN_REST[1], SIGN_REST[2], SIGN_REST[3])
    end
  end
  return b
end

-- Leveling BiS's bare icon on a title band (the wish list panel's Sort): no
-- button face, an 18 px hit box, the sign 13 across, grey, the accent on hover
-- or while lit (b:SetLit(on)).
function Skin:BareSign(parent, file, size)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(18, 18)
  b.sign = b:CreateTexture(nil, "OVERLAY")
  b.sign:SetSize(size or 13, size or 13)
  b.sign:SetPoint("CENTER")
  b.sign:SetTexture(self:SignFile(file))
  local function Look()
    if b:IsMouseOver() or b.lit then
      if Skin:IsOwn() then
        b.sign:SetVertexColor(ArlAccent())
      else
        b.sign:SetVertexColor(1, 0.82, 0)
      end
    else
      b.sign:SetVertexColor(BARE_REST, BARE_REST, BARE_REST)
    end
  end
  -- (its own scripts: b.onEnter(b) after the look, for a tooltip)
  b:SetScript("OnEnter", function(self)
    Look()
    if self.onEnter then
      self.onEnter(self)
    end
  end)
  b:SetScript("OnLeave", function()
    Look()
    if GameTooltip:GetOwner() == b then
      GameTooltip:Hide()
    end
  end)
  function b:SetLit(on)
    self.lit = on and true or nil
    Look()
  end
  function b:SetSign(f)
    self.sign:SetTexture(Skin:SignFile(f))
  end
  b.Look = Look
  Look()
  return b
end

-- Leveling BiS's slider (W.Slider, Modern): 20 tall, a 6 px track in the
-- field colour, the filled part in the accent (4 px), a 10 x 16 thumb in the
-- accent with a dark 1px edge; drag it, click the track, or turn the mouse
-- wheel over it (a step a notch). onChange(v) while it moves, onDone(v) once
-- it's let go (or after a wheel step). s.Set(v) shows a value. ARL theme only
-- (Kit's callers keep their stepper in the Blizzard theme).
function Skin:Slider(parent, width, minV, maxV, step, onChange, onDone)
  step = step or 1
  local s = CreateFrame("Frame", nil, parent)
  s:SetSize(width, 20)
  s:EnableMouse(true)
  s:EnableMouseWheel(true)
  s.value = minV
  local inset = 5 -- (where the thumb's middle stops, from each end)
  local track = CreateFrame("Frame", nil, s)
  track:SetPoint("LEFT")
  track:SetPoint("RIGHT")
  track:SetHeight(6)
  Flat(track, ARL.field)
  local fill = track:CreateTexture(nil, "ARTWORK")
  fill:SetHeight(4)
  local thumb = CreateFrame("Button", nil, s)
  thumb:SetSize(10, 16)
  thumb:SetFrameLevel(track:GetFrameLevel() + 2)
  Flat(thumb, { 1, 1, 1, 1, edge = { 0.04, 0.05, 0.09, 1 } }, "ARTWORK")
  local function Paint()
    local r, g, b = ArlAccent()
    fill:SetColorTexture(r, g, b, 1)
    thumb.arlBg:SetColorTexture(r, g, b, 1)
  end
  local function X(v)
    return inset + (v - minV) / math.max(step, maxV - minV) * ((s:GetWidth() or width) - 2 * inset)
  end
  local function Place()
    local x = X(s.value)
    thumb:ClearAllPoints()
    thumb:SetPoint("CENTER", s, "LEFT", x, 0)
    fill:ClearAllPoints()
    fill:SetPoint("LEFT", s, "LEFT", 0, 0)
    fill:SetWidth(math.max(1, x))
  end
  local function Snap(v)
    v = minV + math.floor((v - minV) / step + 0.5) * step
    return math.max(minV, math.min(maxV, v))
  end
  local function ValueAt()
    local cx = GetCursorPosition and GetCursorPosition()
    local left = s:GetLeft()
    if not (cx and left) then
      return nil
    end
    local f = (cx / s:GetEffectiveScale() - left - inset) / math.max(1, s:GetWidth() - 2 * inset)
    return Snap(minV + math.max(0, math.min(1, f)) * (maxV - minV))
  end
  local dragging
  local function Move(v)
    if not v or v == s.value then
      return
    end
    s.value = v
    Place()
    if onChange then
      onChange(v)
    end
  end
  local function Stop()
    if not dragging then
      return
    end
    dragging = nil
    s:SetScript("OnUpdate", nil)
    if onDone then
      onDone(s.value)
    end
  end
  local function Start()
    if s.disabled then
      return
    end
    dragging = true
    s:SetScript("OnUpdate", function() -- (only while dragging)
      if not (IsMouseButtonDown and IsMouseButtonDown("LeftButton")) then
        return Stop()
      end
      Move(ValueAt())
    end)
  end
  thumb:SetScript("OnMouseDown", Start)
  thumb:SetScript("OnMouseUp", Stop)
  s:SetScript("OnMouseDown", function()
    Start()
    Move(ValueAt())
  end)
  s:SetScript("OnMouseUp", Stop)
  s:SetScript("OnHide", Stop)
  local function Wheel(_, delta)
    if dragging or s.disabled then
      return
    end
    local v = Snap(s.value + (delta > 0 and step or -step))
    if v ~= s.value then
      Move(v)
      if onDone then
        onDone(v)
      end
    end
  end
  s:SetScript("OnMouseWheel", Wheel)
  thumb:EnableMouseWheel(true)
  thumb:SetScript("OnMouseWheel", Wheel)
  function s.Set(v)
    s.value = Snap(tonumber(v) or minV)
    Place()
  end
  function s.SetRange(lo, hi, st)
    minV, maxV, step = lo, hi, st or 1
    s.Set(s.value)
  end
  function s:SetEnabled(on)
    self.disabled = not on or nil
    self:SetAlpha(on and 1 or 0.45)
  end
  s.Dragging = function()
    return dragging ~= nil
  end
  s:SetScript("OnSizeChanged", Place)
  Paint()
  Place()
  return s
end

-- Leveling BiS's scroll bar on a template scroll frame: no arrows or track
-- art, a 6 px thumb on a faint track.
local SCROLL_W = 6
local function SlimBar(bar)
  local thumb = bar.GetThumbTexture and bar:GetThumbTexture()
  StripArt(bar, thumb)
  local name = bar.GetName and bar:GetName()
  for _, key in ipairs({ "ScrollUpButton", "ScrollDownButton" }) do
    local b = bar[key] or (name and _G[name .. key])
    if b then
      b:SetAlpha(0)
      b:EnableMouse(false)
    end
  end
  local track = bar:CreateTexture(nil, "BACKGROUND")
  track:SetPoint("TOP")
  track:SetPoint("BOTTOM")
  track:SetWidth(SCROLL_W)
  track:SetColorTexture(1, 1, 1, 0.03)
  if thumb then
    thumb:SetTexture(WHITE)
    thumb:SetVertexColor(ARL.thumb[1], ARL.thumb[2], ARL.thumb[3], 1)
    thumb:SetWidth(SCROLL_W)
  end
end

function Skin:ScrollBar(scrollFrame)
  if not self:IsOwn() then
    return
  end
  local name = scrollFrame.GetName and scrollFrame:GetName()
  local bar = scrollFrame.ScrollBar or (name and _G[name .. "ScrollBar"])
  if bar then
    Try(SlimBar, bar)
  end
end

-- A feature's own dropdown made from a Kit.Button (Auto Mail's): its face
-- becomes a field, as a selector's.
function Skin:Dropdown(dropdown)
  if self:IsOwn() and dropdown.arlBg then
    Fill(dropdown.arlBg, ARL.field)
    dropdown.arlRest = ARL.field.edge
    RestEdges(dropdown)
  end
end

-------------------------------------------------------------------------------
-- Colours
-------------------------------------------------------------------------------

-- Accent colour for group headers and the selected row.
function Skin:Accent()
  if self:IsOwn() then
    return ArlAccent()
  end
  return 1, 0.82, 0
end

function Skin:AccentHex()
  local r, g, b = self:Accent()
  return ("|cff%02x%02x%02x"):format(r * 255, g * 255, b * 255)
end

-- The main window's title colour, or nil for the font's own (gold).
function Skin:TitleColor()
  if self:IsOwn() then
    return ARL.title[1], ARL.title[2], ARL.title[3]
  end
end

-- Text colour of a label that isn't selected: ARL's grey, else white.
function Skin:Dim()
  if self:IsOwn() then
    return ARL.dim[1], ARL.dim[2], ARL.dim[3]
  end
  return 1, 1, 1
end
