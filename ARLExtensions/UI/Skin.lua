-- Theme adapters: the panel asks for a "window", "button", "check", ... and
-- this file paints it in the chosen theme. Two themes:
--
--   arl        ARL's own flat look (the default), after Forever Leveling
--              BiS's Modern theme (measured from its look; our own code,
--              drawn with the game's plain white texture only): cool
--              near-black surfaces, each step a little lighter than the one
--              under it; only what floats (windows, popups) has a 1px edge,
--              controls and panes are flat fills; on/off switches with a
--              knob on a sunk track; a slim scroll thumb; a gold (or class
--              colour) accent; softened gold titles; the UI addon's font,
--              one point smaller than the game's.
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

-- ARL's palette, after Forever Leveling BiS's Modern theme. An entry is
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

-- The accent: gold, or the player's class colour (Settings: Accent colour).
local function ArlAccent()
  if ARLE.db and ARLE.db.accent == "class" then
    local _, class = UnitClass("player")
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if c then
      return c.r, c.g, c.b
    end
  end
  return ARL.gold[1], ARL.gold[2], ARL.gold[3]
end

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
-- Widgets
-------------------------------------------------------------------------------

function Skin:Button(button)
  if not self:IsOwn() then
    return
  end
  Try(function()
    StripArt(button)
    Flat(button, ARL.surface)
    Hover(button)
    local fs = button:GetFontString()
    if fs and GameFontHighlightSmall then
      fs:SetFontObject(GameFontHighlightSmall)
      self:Font(fs)
    end
    FadeWhenDisabled(button)
  end)
end

-- The check box becomes an on/off switch, as Leveling BiS's: a sunk track
-- with a raised edge, a square knob left in grey (off) or right in the
-- accent (on).
local SWITCH_W, SWITCH_H, KNOB, KNOB_IN = 28, 14, 8, 3
local function Switch(check)
  StripArt(check)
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
  check:HookScript("OnClick", Update)
  check.arlSwitch = Update
  Update()
end

function Skin:Check(check)
  if self:IsOwn() then
    Try(Switch, check)
  end
end

-- A close button for a window: ARL's flat square with a grey cross that
-- takes the accent on hover, in the title band's top right; else the stock
-- one.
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
  local inset = (self.TITLE_H - size) / 2 -- (centred in the title band)
  b:SetPoint("TOPRIGHT", -inset, -inset)
  -- (Leveling BiS's, as seen in game: a pane-dark square in a button-grey
  -- 1px frame)
  Flat(b, { ARL.box[1], ARL.box[2], ARL.box[3], 1, edge = ARL.surface })
  Hover(b)
  local lines = {}
  for i, angle in ipairs({ 45, -45 }) do
    local t = b:CreateTexture(nil, "OVERLAY")
    t:SetTexture(WHITE)
    t:SetSize(13, 1.5) -- (about 9 px across at 45 degrees, as Leveling BiS's 10 px cross)
    t:SetPoint("CENTER")
    t:SetRotation(math.rad(angle))
    t:SetVertexColor(0.75, 0.75, 0.75)
    lines[i] = t
  end
  local function Tint(r, g, bl)
    for _, t in ipairs(lines) do
      t:SetVertexColor(r, g, bl)
    end
  end
  b:SetScript("OnEnter", function()
    Tint(ArlAccent())
  end)
  b:SetScript("OnLeave", function()
    Tint(0.75, 0.75, 0.75)
  end)
  b:SetScript("OnClick", onClick or function()
    parent:Hide()
  end)
  return b
end

function Skin:EditBox(box)
  if not self:IsOwn() then
    return
  end
  Try(function()
    StripArt(box)
    Flat(box, ARL.field)
    if box.SetTextInsets then
      box:SetTextInsets(6, 6, 0, 0)
    end
    -- Its border takes the accent while typing.
    box:HookScript("OnEditFocusGained", function(self)
      local r, g, b = ArlAccent()
      SetEdges(self, r, g, b, 1)
    end)
    box:HookScript("OnEditFocusLost", RestEdges)
    if GameFontHighlightSmall then
      box:SetFontObject(GameFontHighlightSmall)
    end
  end)
end

-- A slim scroll bar: no arrows or track art, a 6 px thumb on a faint track.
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

-- ARL dropdowns are flat buttons (Panel.lua); their face is a field in the
-- 1px border, as Leveling BiS's selectors.
function Skin:Dropdown(dropdown)
  if self:IsOwn() and dropdown.arlBg then
    Fill(dropdown.arlBg, ARL.field)
    dropdown.arlRest = ARL.border
    RestEdges(dropdown)
  end
end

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

-- Re-fonts a FontString to the theme's font: the UI addon's if one is
-- loaded, one point smaller than the game's (the rows are compact), as
-- Leveling BiS's default text size.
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

-- Accent colour for group headers and the selected row.
function Skin:Accent()
  if self:IsOwn() then
    return ArlAccent()
  end
  return 1, 0.82, 0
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
