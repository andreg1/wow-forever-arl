-- Theme adapters: the panel asks for a "window", "button", "check", ... and
-- this file paints it in the chosen theme.
--
--   arl        ARL's own flat look (the default): near-black panels with 1px
--              borders, flat buttons, on/off switches, a gold (or class
--              colour) accent and the UI addon's font. Modelled on the look
--              of Forever Leveling BiS's Modern theme; our own code, drawn
--              with the game's plain white texture only.
--   ff7        "FF VII": our take on Final Fantasy VII's menus, from the
--              original game and materia-ui.com (a React library whose CSS
--              gave the colours; none of its code or art is used). Blue
--              windows lit from the top left in the game's own default
--              window colours (blue 176 / 128 / 80 / 32 at the corners, the
--              Config menu's values), a silver bevel with rounded corners,
--              set on black like the game's menu screens: the /arl window is
--              a black backdrop, its title, list and details each their own
--              blue window. The pointing glove marks the chosen row and the
--              button under the mouse; text boxes are underlined in dashes
--              like the name entry; cyan labels, white text with a hard
--              shadow in Reactor7 (FF VII's menu font). Your class colour
--              is in the materia: the switches' orbs, the orb in the title.
--              Menu sounds (a toggle in Settings and on the /arl window):
--              a cursor tick when the mouse reaches another control,
--              confirm on a click, back on closing or switching off, a
--              buzz on a refused click. The sounds are the "FFVII Menu
--              Sounds" pack by cdills, recreated by a friend of the guild
--              and included with permission (Media/Sounds/CREDITS.txt);
--              a player's own files of the same names in
--              Interface\AddOns\ARL_Sounds play instead.
--   ellesmere  EllesmereUI's public Skinning API (EllesmereUI.RegisterSkin)
--   elvui      ElvUI's Skins module (S:HandleButton, frame:SetTemplate, ...)
--   blizzard   stock templates, no repaint
--
-- arl and ff7 are "our own" themes (Skin:IsOwn()): one renderer, the
-- palette decides (PALETTES below; Skin.ARL is the one in use, its fields
-- swapped in place once the theme is known, so readers keep their table).
-- The FF VII art is ours too: Media/Materia.tga (materia, glove) and
-- Media/Dash.tga, drawn by tools/materia_tga.py.
--
-- "auto" picks ElvUI, then EllesmereUI, then Blizzard. Settings and
-- /arl theme pick one. Every adapter call is protected: a theme API changing
-- shape degrades to the stock look instead of breaking the panel.
local _, ns = ...
local ARLE = ns.ARLE

local Skin = {}
ARLE.Skin = Skin

local euiS -- EllesmereUI skin primitives, handed to us at PLAYER_LOGIN

if EllesmereUI and EllesmereUI.RegisterSkin then
  EllesmereUI.RegisterSkin(ARLE.name, function(S)
    euiS = S
  end)
end

local function ElvUISkins()
  local engine = _G.ElvUI
  if type(engine) ~= "table" then
    return nil
  end
  local E = engine[1]
  local ok, S = pcall(E.GetModule, E, "Skins")
  if ok and S then
    return E, S
  end
end

-------------------------------------------------------------------------------
-- ARL palette
-------------------------------------------------------------------------------

local WHITE = "Interface\\Buttons\\WHITE8X8"
local MATERIA = "Interface\\AddOns\\ARLExtensions\\Media\\Materia"
local DASH = "Interface\\AddOns\\ARLExtensions\\Media\\Dash"
-- Reactor7 by Caveras / Cliff Modes (FF VII's menu font), CC BY-NC-SA 3.0:
-- not ARL's MIT, see Media/Fonts/Reactor7-LICENSE.txt. Its capitals are half
-- an em tall, so it's set larger than the game font it replaces.
local REACTOR7 = "Interface\\AddOns\\ARLExtensions\\Media\\Fonts\\Reactor7.ttf"
local REACTOR7_SCALE = 1.3

-- A palette entry: { r, g, b, a } plus optional
--   corners = { tl, tr, bl, br } a four-corner gradient instead of the flat
--                                colour (tl - tr must equal bl - br: it's
--                                drawn as a vertical gradient plus an added
--                                horizontal one, which is then exact)
--   edge = { r, g, b, a }        its 1px border (else palette.border)
--   bevel = { { rgba, main = true }, ... }  1px rings from the outside in
--                                (main: the ring a focus or state recolours)
--   round = true                 rounded corners (3 px)
--   underline = { r, g, b }      no border, a dashed line along the bottom
local PALETTES = {
  arl = {
    window = { 0.06, 0.06, 0.08, 0.95 }, -- windows
    box = { 0.09, 0.09, 0.11, 1 },       -- panes inside a window
    surface = { 0.14, 0.14, 0.17, 1 },   -- buttons, switch tracks
    field = { 0.12, 0.12, 0.14, 1 },     -- text boxes, dropdowns
    border = { 0.25, 0.25, 0.25, 1 },
    dim = { 0.6, 0.6, 0.6 },
    gold = { 1, 0.82, 0 },
    -- the Auction House tab's extra steps
    deep = { 0.035, 0.035, 0.045 },
    raised = { 0.18, 0.18, 0.21 },
    thumb = { 0.26, 0.26, 0.29 },
    text = { 0.92, 0.93, 0.95 },
  },
}

do
  -- FF VII's windows: the game's default window colours (Config > Window
  -- Color: blue 176 top left, 128 top right, 80 bottom left, 32 bottom
  -- right, also materia-ui's #0000b0 / navy / #000050 / #000020), and its
  -- frame, outside in: #101016 / #eceef2 / #989aa8 / #44466c.
  local function rgb(hex)
    return { tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255 }
  end
  local DARK, LIGHT, MID, INNER = rgb("101016"), rgb("eceef2"), rgb("989aa8"), rgb("44466c")
  local function ring(c, main)
    return { c[1], c[2], c[3], 1, main = main }
  end
  local CORNERS = { tl = rgb("0000b0"), tr = rgb("000080"), bl = rgb("000050"), br = rgb("000020") }
  local window = { 0, 0, 0.41, 0.97, corners = CORNERS, round = true,
    bevel = { ring(DARK), ring(LIGHT, true), ring(MID), ring(INNER) } }
  PALETTES.ff7 = {
    window = window,
    box = window,                           -- panes are windows of their own
    ground = { 0, 0, 0, 0.92, edge = { 0.16, 0.16, 0.22, 1 } }, -- the menu screen's black
    surface = { 0, 0, 0.41, 1, corners = CORNERS, round = true,
      bevel = { ring(DARK), ring(LIGHT, true) } },
    field = { 0, 0, 0.06, 0.35, underline = rgb("6462c4") }, -- the name entry's dashes
    groove = { 0.008, 0.008, 0.1, 0.9, edge = ring(INNER) },
    border = { MID[1], MID[2], MID[3], 1 },
    dim = { 0.62, 0.64, 0.75 },
    gold = { 1, 0.82, 0 },
    accent = rgb("38c8e8"),                 -- the labels' cyan (LV, HP, MP)
    focus = rgb("9e9cf8"),
    title = rgb("f0f0f4"),
    hover = 0.1,
    inset = 4,
    shadow = 1.5,
    materia = true,
    pointer = true,
    sounds = true,
    rule = "ff7",
    font = REACTOR7,
    fontScale = REACTOR7_SCALE,
    deep = { 0, 0, 0.09 },
    raised = { 0, 0, 0.5 },
    thumb = rgb("c6c8d4"),
    track = rgb("24244e"),
    text = rgb("f0f0f4"),
  }
end

local ARL = {}
for k, v in pairs(PALETTES.arl) do
  ARL[k] = v
end
Skin.ARL = ARL
Skin.TITLE_H = 30 -- the ARL window's title band

local OWN = { arl = true, ff7 = true }
local LABELS = { arl = "ARL", ff7 = "FF VII", ellesmere = "EllesmereUI", elvui = "ElvUI", blizzard = "Blizzard" }

-- The saved theme; a build tried before 0.28.0 had "ff7b" (FF VII (2)).
local function Wanted()
  local want = ARLE.db and ARLE.db.theme
  if want == "ff7b" then
    ARLE.db.theme = "ff7"
    want = "ff7"
  end
  return want
end

-- Puts the chosen own theme's palette into Skin.ARL, once. Needs only the
-- saved setting, so a pack may call it at load (the Auction House tab reads
-- the palette then).
function Skin:UsePalette()
  if self.palette then
    return self.palette
  end
  if not ARLE.db then
    return "arl"
  end
  local want = Wanted()
  local name = (want and PALETTES[want]) and want or "arl"
  self.palette = name
  if name ~= "arl" then
    for k in pairs(ARL) do
      ARL[k] = nil
    end
    for k, v in pairs(PALETTES[name]) do
      ARL[k] = v
    end
  end
  return name
end

-- The theme in use this session, latched on first ask (skins cannot be undone
-- without a reload anyway).
function Skin:Theme()
  if self.theme then
    return self.theme
  end
  local want = Wanted() or "arl"
  self.requested = want
  local theme = "blizzard"
  if OWN[want] then
    theme = want
    self:UsePalette()
  elseif want == "elvui" or (want == "auto" and ElvUISkins()) then
    theme = ElvUISkins() and "elvui" or "blizzard"
  end
  if theme == "blizzard" and (want == "ellesmere" or want == "auto") and euiS and type(euiS.IsEnabled) == "function" and euiS.IsEnabled() then
    theme = "ellesmere"
  end
  self.theme = theme
  return theme
end

function Skin:ThemeLabel()
  return LABELS[self:Theme()]
end

-- One of ARL's own themes (arl, ff7): drawn by this file's renderer.
function Skin:IsOwn()
  return OWN[self:Theme()] or false
end

-- How far inside a window's edge its frame ends (the FF VII bevel is wider).
function Skin:Inset()
  return self:IsOwn() and ARL.inset or 1
end

local function Try(fn, ...)
  local ok, err = pcall(fn, ...)
  if not ok and ARLE.debug then
    ARLE:Print("skin: " .. tostring(err))
  end
  return ok
end

-- The player's class colour (the FF VII themes' materia), else gold.
local function ClassColor()
  local _, class = UnitClass("player")
  local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
  if c then
    return c.r, c.g, c.b
  end
  return ARL.gold[1], ARL.gold[2], ARL.gold[3]
end
Skin.ClassColor = ClassColor

-- The accent: the palette's own (FF VII's cyan), else gold or the player's
-- class colour (Settings: Accent colour).
local function ArlAccent()
  if ARL.accent then
    return ARL.accent[1], ARL.accent[2], ARL.accent[3]
  end
  if ARLE.db and ARLE.db.accent == "class" then
    return ClassColor()
  end
  return ARL.gold[1], ARL.gold[2], ARL.gold[3]
end

-- Paints a texture with a palette entry: its gradient (top / bottom) or its
-- flat colour. SetGradient takes colour objects on this client; older ones
-- had SetGradientAlpha; else the flat colour.
local function Gradient(tex, orient, from, to)
  tex:SetColorTexture(1, 1, 1, 1)
  if CreateColor and tex.SetGradient and pcall(tex.SetGradient, tex, orient,
      CreateColor(from[1], from[2], from[3], from[4] or 1), CreateColor(to[1], to[2], to[3], to[4] or 1)) then
    return
  end
  if tex.SetGradientAlpha and pcall(tex.SetGradientAlpha, tex, orient, from[1], from[2], from[3], from[4] or 1,
      to[1], to[2], to[3], to[4] or 1) then
    return
  end
  tex:SetColorTexture((from[1] + to[1]) / 2, (from[2] + to[2]) / 2, (from[3] + to[3]) / 2,
    ((from[4] or 1) + (to[4] or 1)) / 2)
end

local function Fill(tex, color)
  local a = color[4] or 1
  local c = color.corners
  if c then
    -- the right-hand column; Flat adds the left's extra light on top
    Gradient(tex, "VERTICAL", { c.br[1], c.br[2], c.br[3], a }, { c.tr[1], c.tr[2], c.tr[3], a })
  else
    tex:SetColorTexture(color[1], color[2], color[3], a)
  end
end
Skin.Fill = Fill

-- Rounded corners: how far each ring (outside in) stops short of the
-- corner, and the single pixels that bend it round ({ ring, x, y } from the
-- corner).
local ROUND_CUT = { 3, 2, 1, 0 }
local ROUND_DOTS = { { 1, 1, 1 }, { 1, 2, 1 }, { 1, 1, 2 }, { 2, 2, 2 } }
local CORNER_SIGNS = { TOPLEFT = { 1, -1 }, TOPRIGHT = { -1, -1 }, BOTTOMLEFT = { 1, 1 }, BOTTOMRIGHT = { -1, 1 } }

-- A frame's fill with its border, drawn on the frame itself (no template
-- needed), from a palette entry (see PALETTES). Returns the fill;
-- frame.arlEdges holds the edges a state recolours (frame.arlRest: their
-- colour at rest).
local function Flat(frame, color, layer)
  layer = layer or "BACKGROUND"
  local round = color.round
  local bg = frame:CreateTexture(nil, layer, nil, -8)
  bg:SetPoint("TOPLEFT", round and 1 or 0, round and -1 or 0)
  bg:SetPoint("BOTTOMRIGHT", round and -1 or 0, round and 1 or 0)
  Fill(bg, color)
  local c = color.corners
  if c then
    -- The left column is lighter by the same amount top and bottom (the
    -- game's 176 - 128 = 80 - 32): added on, it gives the exact blend.
    local add = frame:CreateTexture(nil, layer, nil, -7)
    add:SetAllPoints(bg)
    Gradient(add, "HORIZONTAL", { c.tl[1] - c.tr[1], c.tl[2] - c.tr[2], c.tl[3] - c.tr[3], color[4] or 1 },
      { 0, 0, 0, color[4] or 1 })
    add:SetBlendMode("ADD")
  end

  if color.underline then
    -- The name entry's dashes along the bottom; no other border.
    local u = color.underline
    local t = frame:CreateTexture(nil, layer, nil, -6)
    t:SetPoint("BOTTOMLEFT")
    t:SetPoint("BOTTOMRIGHT")
    t:SetHeight(2)
    if pcall(t.SetTexture, t, DASH, "REPEAT", "REPEAT") then
      t:SetHorizTile(true)
    else
      t:SetTexture(WHITE)
    end
    t:SetVertexColor(u[1], u[2], u[3], 1)
    t.arlTex = true
    frame.arlBg, frame.arlEdges, frame.arlRest = bg, { t }, { u[1], u[2], u[3], 1 }
    return bg
  end

  local rings = color.bevel or { color.edge or ARL.border }
  local main
  for i, rgba in ipairs(rings) do
    local inset = i - 1
    local cut = round and ROUND_CUT[i] or 0
    local ring = {}
    local function Edge(p1, x1, y1, p2, x2, y2, w, h)
      local t = frame:CreateTexture(nil, layer, nil, math.min(7, -7 + i))
      t:SetPoint(p1, x1, y1)
      t:SetPoint(p2, x2, y2)
      if w then
        t:SetWidth(w)
      else
        t:SetHeight(h)
      end
      t:SetColorTexture(rgba[1], rgba[2], rgba[3], rgba[4] or 1)
      ring[#ring + 1] = t
    end
    local a, e = inset, inset + cut
    Edge("TOPLEFT", e, -a, "TOPRIGHT", -e, -a, nil, 1)
    Edge("BOTTOMLEFT", e, a, "BOTTOMRIGHT", -e, a, nil, 1)
    Edge("TOPLEFT", a, -e, "BOTTOMLEFT", a, e, 1, nil)
    Edge("TOPRIGHT", -a, -e, "BOTTOMRIGHT", -a, e, 1, nil)
    if round then
      for _, dot in ipairs(ROUND_DOTS) do
        if dot[1] == i then
          for point, sign in pairs(CORNER_SIGNS) do
            local d = frame:CreateTexture(nil, layer, nil, math.min(7, -7 + i))
            d:SetSize(1, 1)
            d:SetPoint(point, sign[1] * dot[2], sign[2] * dot[3])
            d:SetColorTexture(rgba[1], rgba[2], rgba[3], rgba[4] or 1)
            ring[#ring + 1] = d
          end
        end
      end
    end
    if rgba.main or #rings == 1 then
      main = { ring = ring, rgba = rgba }
    end
  end
  main = main or {}
  frame.arlBg, frame.arlEdges, frame.arlRest = bg, main.ring or {}, main.rgba
  return bg
end
Skin.Flat = Flat

local function SetEdges(frame, r, g, b, a)
  for _, t in ipairs(frame.arlEdges or {}) do
    if t.arlTex then
      t:SetVertexColor(r, g, b, a or 1)
    else
      t:SetColorTexture(r, g, b, a or 1)
    end
  end
end

-- The edges back to their colour at rest.
local function RestEdges(frame)
  local c = frame.arlRest or ARL.border
  SetEdges(frame, c[1], c[2], c[3], c[4] or 1)
end

-- Hides a template's own art (Blizzard buttons, input boxes, dropdowns):
-- alpha only, nothing is reparented.
local function StripArt(frame, keep)
  for _, region in ipairs({ frame:GetRegions() }) do
    if region.GetObjectType and region:GetObjectType() == "Texture" and region ~= keep
        and not (frame.arlBg == region) then
      region:SetAlpha(0)
    end
  end
  for _, key in ipairs({ "Left", "Middle", "Right", "Mid", "LeftDisabled", "MiddleDisabled", "RightDisabled" }) do
    local t = frame[key]
    if t and t.SetAlpha then
      t:SetAlpha(0)
    end
  end
end

local function Hover(frame)
  local hl = frame:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 1, 1, ARL.hover or 0.08)
  return hl
end

-- A materia in its slot (Media/Materia.tga, our own art): orb:SetLit(true)
-- shows the orb in your class colour, false the empty slot. Mouse-transparent.
function Skin:Materia(parent, size)
  local m = CreateFrame("Frame", nil, parent)
  m:SetSize(size, size)
  m:EnableMouse(false)
  local function Cell(i, layer, sub, scale)
    local t = m:CreateTexture(nil, layer, nil, sub)
    t:SetTexture(MATERIA)
    t:SetTexCoord(i / 8, (i + 1) / 8, 0, 1)
    t:SetSize(size * (scale or 1), size * (scale or 1))
    t:SetPoint("CENTER")
    return t
  end
  m.glow = Cell(3, "BACKGROUND", 0, 1.6)
  m.slot = Cell(2, "ARTWORK", 0)
  m.orb = Cell(0, "ARTWORK", 1)
  m.shine = Cell(1, "ARTWORK", 2)
  function m:SetLit(on)
    local r, g, b = ClassColor()
    self.orb:SetVertexColor(r, g, b)
    self.glow:SetVertexColor(r, g, b, 0.35)
    self.orb:SetShown(on)
    self.shine:SetShown(on)
    self.glow:SetShown(on)
  end
  m:SetLit(false)
  return m
end

-- FF VII's pointing glove (Media/Materia.tga cell 4, our own pixels), 24 x 14,
-- pointing right: anchor its RIGHT where it points. Nil outside FF VII.
function Skin:Pointer(parent, layer)
  if not (self:IsOwn() and ARL.pointer) then
    return nil
  end
  local t = parent:CreateTexture(nil, layer or "OVERLAY", nil, 7)
  t:SetTexture(MATERIA)
  t:SetTexCoord(4 / 8, 4 / 8 + 24 / 256, 0, 14 / 32)
  t:SetSize(24, 14)
  return t
end

-- A divider under a title: FF VII's (dark, silver, navy; 3 px) or a faint
-- 1px line. Anchor it with SetPoint like a texture.
function Skin:Divider(parent, alpha)
  local f = CreateFrame("Frame", nil, parent)
  f:SetHeight(1)
  f:EnableMouse(false)
  if self:IsOwn() and ARL.rule == "ff7" then
    f:SetHeight(3)
    for i, c in ipairs({ { 0.094, 0.094, 0.157 }, { 0.91, 0.91, 0.933 }, { 0.212, 0.22, 0.384 } }) do
      local t = f:CreateTexture(nil, "ARTWORK")
      t:SetPoint("TOPLEFT", 0, -(i - 1))
      t:SetPoint("TOPRIGHT", 0, -(i - 1))
      t:SetHeight(1)
      t:SetColorTexture(c[1], c[2], c[3], 1)
    end
  else
    local t = f:CreateTexture(nil, "ARTWORK")
    t:SetAllPoints()
    t:SetColorTexture(1, 1, 1, alpha or 0.08)
  end
  return f
end

-------------------------------------------------------------------------------
-- FF VII menu sounds
-------------------------------------------------------------------------------

local SOUNDS = "Interface\\AddOns\\ARLExtensions\\Media\\Sounds\\"
-- The player's own files, if they put some there: Cursor / Select / Back /
-- Error .ogg or .mp3. Outside ARL's folders, so updates leave them alone.
local PLAYER_SOUNDS = "Interface\\AddOns\\ARL_Sounds\\"
local SOUND_GAP = { Cursor = 0.05, Select = 0.05, Back = 0.05, Error = 0.2 } -- s between two of a kind
local lastPlay, lastLoud, playerFile = {}, nil, {}
local hoverTargets = setmetatable({}, { __mode = "k" }) -- frame -> true: a tick when the mouse gets there
local clickSounds = setmetatable({}, { __mode = "k" })  -- button -> name or fn(button) -> name
local clickHooked = setmetatable({}, { __mode = "k" })
local poll, lastFocus

-- On while the theme has sounds and the player hasn't turned them off.
function Skin:SoundsOn()
  return (self:IsOwn() and ARL.sounds and not (ARLE.db and ARLE.db.ff7Sounds == false)) and true or false
end

-- The theme has menu sounds at all (FF VII): for the toggles.
function Skin:HasSounds()
  return (self:IsOwn() and ARL.sounds) and true or false
end

function Skin:SetSoundsOn(on)
  if ARLE.db then
    ARLE.db.ff7Sounds = on and true or false
  end
end

-- name: "Cursor", "Select", "Back" or "Error". Game sound effects channel,
-- so the game's effects volume (and mute) applies.
function Skin:Sound(name)
  if not (PlaySoundFile and self:SoundsOn()) then
    return
  end
  local now = GetTime()
  if lastPlay[name] and now - lastPlay[name] < (SOUND_GAP[name] or 0.05) then
    return
  end
  if name == "Cursor" and lastLoud and now - lastLoud < 0.12 then
    return -- (a tick would cover the confirm it follows)
  end
  lastPlay[name] = now
  if name ~= "Cursor" then
    lastLoud = now
  end
  if playerFile[name] == nil then
    -- Once a session: does the player have their own? (a missing file
    -- just doesn't play)
    playerFile[name] = false
    for _, ext in ipairs({ ".ogg", ".mp3" }) do
      local ok, willPlay = pcall(PlaySoundFile, PLAYER_SOUNDS .. name .. ext, "SFX")
      if ok and willPlay then
        playerFile[name] = PLAYER_SOUNDS .. name .. ext
        return
      end
    end
  end
  pcall(PlaySoundFile, playerFile[name] or (SOUNDS .. name .. ".ogg"), "SFX")
end

local function MouseFocus()
  if GetMouseFoci then
    local foci = GetMouseFoci()
    return foci and foci[1]
  end
  return GetMouseFocus and GetMouseFocus()
end

-- The cursor tick: a control the mouse reaching plays it. One poll for
-- all of them, since a widget's OnEnter is often set after it's skinned
-- (and SetScript drops hooks).
function Skin:SoundTarget(frame)
  if not (frame and self:HasSounds()) then
    return
  end
  hoverTargets[frame] = true
  if poll then
    return
  end
  poll = CreateFrame("Frame")
  local wait = 0
  -- A plain OnUpdate: the host's own frame, every 0.05 s, too hot for a
  -- wrapper; it only reads the mouse focus.
  poll:SetScript("OnUpdate", function(_, elapsed)
    wait = wait - elapsed
    if wait > 0 then
      return
    end
    wait = 0.05
    if not Skin:SoundsOn() then
      lastFocus = nil
      return
    end
    local ok, focus = pcall(MouseFocus)
    focus = ok and focus or nil
    if focus ~= lastFocus then
      lastFocus = focus
      if focus and hoverTargets[focus] and focus:IsVisible() and not (focus.IsEnabled and not focus:IsEnabled()) then
        Skin:Sound("Cursor")
      end
    end
  end)
end

-- The sound a click on this button makes: a name, or fn(button) -> name.
-- PostClick, which ARL's own buttons don't set, so the hook stays.
function Skin:SoundOnClick(button, sound)
  if not (button and self:HasSounds()) then
    return
  end
  clickSounds[button] = sound
  if clickHooked[button] then
    return
  end
  clickHooked[button] = true
  button:HookScript("PostClick", function(b)
    local name = clickSounds[b]
    if type(name) == "function" then
      name = name(b)
    end
    if name then
      Skin:Sound(name)
    end
  end)
end

-- A small speaker button that turns the menu sounds on and off (FF VII).
function Skin:SoundToggle(parent)
  if not self:HasSounds() then
    return nil
  end
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(20, 20)
  Flat(b, ARL.surface)
  Hover(b)
  local icon = b:CreateTexture(nil, "OVERLAY")
  icon:SetTexture(MATERIA)
  icon:SetSize(16, 14)
  icon:SetPoint("CENTER", 1, 0)
  local function Paint()
    local cell = self:SoundsOn() and 5 or 6
    icon:SetTexCoord(cell / 8, cell / 8 + 16 / 256, 0, 14 / 32)
  end
  b.Paint = Paint
  b:SetScript("OnClick", function(btn)
    Skin:SetSoundsOn(not Skin:SoundsOn())
    Skin:Sound("Select")
    Paint()
    if ARLE.RefreshUI then
      ARLE:RefreshUI()
    end
    if GameTooltip:IsOwned(btn) then
      btn:GetScript("OnEnter")(btn)
    end
  end)
  b:SetScript("OnEnter", function(btn)
    GameTooltip:SetOwner(btn, "ANCHOR_BOTTOM")
    GameTooltip:SetText("Menu sounds: " .. (Skin:SoundsOn() and "on" or "off"))
    GameTooltip:AddLine("Click to turn them " .. (Skin:SoundsOn() and "off" or "on") .. ".", 1, 1, 1)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", GameTooltip_Hide)
  self:SoundTarget(b)
  Paint()
  return b
end

-------------------------------------------------------------------------------
-- Windows and panes
-------------------------------------------------------------------------------

-- The Blizzard window template, or a plain backdrop frame for themes that
-- repaint it anyway.
function Skin:CreateWindow(name, parent)
  local theme = self:Theme()
  local frame
  if theme == "blizzard" then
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

  if OWN[theme] and ARL.ground then
    -- FF VII: a black menu screen; the title gets a blue window of its own
    -- (frame.titleBox: put the title's text in it and size it to fit), the
    -- panes are windows too (Skin:Panel).
    Flat(frame, ARL.ground)
    local tb = CreateFrame("Frame", nil, frame)
    tb:SetPoint("TOPLEFT", 6, -5)
    tb:SetHeight(self.TITLE_H - 6)
    tb:SetWidth(240)
    Flat(tb, ARL.window)
    local orb = self:Materia(tb, 16)
    orb:SetPoint("CENTER", tb, "LEFT", 14, 0)
    orb:SetLit(true) -- your class colour
    frame.titleBox = tb
    frame.titleX = 6 + 26
    -- the menu sounds' speaker, left of the close button
    frame.soundToggle = self:SoundToggle(frame)
    if frame.soundToggle then
      frame.soundToggle:SetPoint("TOPRIGHT", -29, -5)
    end
    frame.arl = true
  elseif OWN[theme] then
    Flat(frame, ARL.window)
    -- Title band: a darker strip with a faint rule under it.
    local band = frame:CreateTexture(nil, "BORDER")
    band:SetPoint("TOPLEFT", 1, -1)
    band:SetPoint("TOPRIGHT", -1, -1)
    band:SetHeight(self.TITLE_H)
    band:SetColorTexture(0, 0, 0, 0.35)
    local rule = frame:CreateTexture(nil, "BORDER", nil, 1)
    rule:SetPoint("TOPLEFT", band, "BOTTOMLEFT")
    rule:SetPoint("TOPRIGHT", band, "BOTTOMRIGHT")
    rule:SetHeight(1)
    rule:SetColorTexture(1, 1, 1, 0.08)
    frame.arl = true
  elseif theme == "ellesmere" then
    Try(euiS.Shell, frame)
  elseif theme == "elvui" then
    Try(function()
      frame:SetTemplate("Transparent")
    end)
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

-- A floating, tooltip-like window (module overlays such as the BiS helper):
-- the theme's panel look, or the stock tooltip backdrop.
function Skin:CreateTooltipWindow(name, parent)
  local ok, frame = pcall(CreateFrame, "Frame", name, parent, "BackdropTemplate")
  if not ok then
    frame = CreateFrame("Frame", name, parent)
  end
  local theme = self:Theme()
  if OWN[theme] then
    Flat(frame, ARL.window)
  elseif theme == "ellesmere" then
    Try(euiS.Panel, frame)
  elseif theme == "elvui" then
    Try(function()
      frame:SetTemplate("Transparent")
    end)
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

-- A sub-panel (list pane, details pane).
function Skin:Panel(frame)
  local theme = self:Theme()
  if OWN[theme] then
    Flat(frame, ARL.box)
  elseif theme == "ellesmere" then
    Try(euiS.Panel, frame, { inset = true })
  elseif theme == "elvui" then
    Try(function()
      frame:SetTemplate("Default")
    end)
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
  local theme = self:Theme()
  if OWN[theme] then
    Try(function()
      StripArt(button)
      for _, getter in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture", "GetDisabledTexture" }) do
        local t = button[getter] and button[getter](button)
        if t then
          t:SetAlpha(0)
        end
      end
      Flat(button, ARL.surface, "BACKGROUND")
      Hover(button)
      -- FF VII: the glove points at the button under the mouse, with the
      -- cursor's tick; a click confirms.
      local hand = self:Pointer(button, "HIGHLIGHT")
      if hand then
        hand:SetPoint("RIGHT", button, "LEFT", 7, -1) -- over its own edge, less over a neighbour
      end
      self:SoundTarget(button)
      self:SoundOnClick(button, "Select")
      local fs = button:GetFontString()
      if fs and GameFontHighlightSmall then
        fs:SetFontObject(GameFontHighlightSmall)
        self:Font(fs)
      end
      -- Disabled: faded, like the rest of the look.
      local function State()
        button:SetAlpha(button:IsEnabled() and 1 or 0.45)
      end
      hooksecurefunc(button, "SetEnabled", State)
      hooksecurefunc(button, "Enable", State)
      hooksecurefunc(button, "Disable", State)
    end)
  elseif theme == "ellesmere" then
    Try(euiS.Button, button)
    Try(euiS.StateButtonLabel, button)
  elseif theme == "elvui" then
    local _, S = ElvUISkins()
    Try(S.HandleButton, S, button)
  end
end

-- ARL: the check box becomes an on/off switch: a small flat track, a square
-- knob left (off) or right in the accent (on). The FF VII themes slide a
-- materia instead.
local function Switch(check)
  StripArt(check)
  for _, getter in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture",
    "GetCheckedTexture", "GetDisabledCheckedTexture", "GetDisabledTexture" }) do
    local t = check[getter] and check[getter](check)
    if t then
      t:SetAlpha(0)
    end
  end
  if ARL.materia then
    -- FF VII: a groove with a materia slot that slides right and fills
    -- with an orb in your class colour.
    check:SetSize(34, 18)
    local track = CreateFrame("Frame", nil, check)
    track:SetSize(28, 8)
    track:SetPoint("CENTER")
    track:EnableMouse(false)
    local fill = Flat(track, ARL.groove, "ARTWORK")
    local orb = Skin:Materia(track, 16)
    local function Update()
      local on = check:GetChecked() and true or false
      orb:ClearAllPoints()
      orb:SetLit(on)
      if on then
        local r, g, b = ClassColor()
        local c = ARL.groove
        fill:SetColorTexture(c[1] + (r - c[1]) * 0.22, c[2] + (g - c[2]) * 0.22, c[3] + (b - c[3]) * 0.22, 1)
        SetEdges(track, r, g, b, 0.6)
        orb:SetPoint("CENTER", track, "RIGHT", -3, 0)
      else
        Fill(fill, ARL.groove)
        RestEdges(track)
        orb:SetPoint("CENTER", track, "LEFT", 3, 0)
      end
      track:SetAlpha(check:IsEnabled() and 1 or 0.45)
    end
    hooksecurefunc(check, "SetChecked", Update)
    hooksecurefunc(check, "SetEnabled", Update)
    check:HookScript("OnClick", Update)
    check.arlSwitch = Update
    Update()
    return
  end
  check:SetSize(30, 16)
  local track = CreateFrame("Frame", nil, check)
  track:SetSize(26, 12)
  track:SetPoint("CENTER")
  track:EnableMouse(false)
  local fill = Flat(track, ARL.surface, "ARTWORK")
  local knob = track:CreateTexture(nil, "OVERLAY")
  knob:SetSize(8, 8)
  local function Update()
    local on = check:GetChecked() and true or false
    knob:ClearAllPoints()
    if on then
      local r, g, b = ArlAccent()
      fill:SetColorTexture(r * 0.35, g * 0.35, b * 0.35, 1)
      SetEdges(track, r, g, b, 0.9)
      knob:SetPoint("RIGHT", track, "RIGHT", -2, 0)
      knob:SetColorTexture(r, g, b, 1)
    else
      fill:SetColorTexture(ARL.surface[1], ARL.surface[2], ARL.surface[3], 1)
      SetEdges(track, ARL.border[1], ARL.border[2], ARL.border[3], 1)
      knob:SetPoint("LEFT", track, "LEFT", 2, 0)
      knob:SetColorTexture(0.45, 0.45, 0.48, 1)
    end
    track:SetAlpha(check:IsEnabled() and 1 or 0.45)
  end
  hooksecurefunc(check, "SetChecked", Update)
  hooksecurefunc(check, "SetEnabled", Update)
  check:HookScript("OnClick", Update)
  check.arlSwitch = Update
  Update()
end

-- FF VII's sound for a switch: confirm when it goes on, back when off.
local function SwitchSound(check)
  return check:GetChecked() and "Select" or "Back"
end

function Skin:Check(check)
  local theme = self:Theme()
  if OWN[theme] then
    Try(Switch, check)
    self:SoundTarget(check)
    self:SoundOnClick(check, SwitchSound)
  elseif theme == "ellesmere" then
    Try(euiS.Checkbox, check)
  elseif theme == "elvui" then
    local _, S = ElvUISkins()
    Try(S.HandleCheckBox, S, check)
  end
end

-- A close button for a window: ARL's flat square with a grey cross that takes
-- the accent on hover; otherwise the stock one, themed.
function Skin:CloseButton(parent, onClick)
  if not self:IsOwn() then
    local b = CreateFrame("Button", nil, parent, "UIPanelCloseButton")
    b:SetPoint("TOPRIGHT", -4, -4)
    self:Close(b)
    if onClick then
      b:SetScript("OnClick", onClick)
    end
    return b
  end
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(20, 20)
  b:SetPoint("TOPRIGHT", -5, -5)
  Flat(b, ARL.surface)
  Hover(b)
  local lines = {}
  for i, angle in ipairs({ 45, -45 }) do
    local t = b:CreateTexture(nil, "OVERLAY")
    t:SetTexture(WHITE)
    t:SetSize(11, 1.5)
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
    if ARL.materia then
      Tint(ClassColor())
    else
      Tint(ArlAccent())
    end
  end)
  b:SetScript("OnLeave", function()
    Tint(0.75, 0.75, 0.75)
  end)
  b:SetScript("OnClick", function(...)
    Skin:Sound("Back")
    if onClick then
      onClick(...)
    else
      parent:Hide()
    end
  end)
  self:SoundTarget(b)
  return b
end

function Skin:Close(button)
  local theme = self:Theme()
  if theme == "ellesmere" then
    Try(euiS.CloseButton, button)
  elseif theme == "elvui" then
    local _, S = ElvUISkins()
    Try(S.HandleCloseButton, S, button)
  end
end

function Skin:EditBox(box)
  local theme = self:Theme()
  if OWN[theme] then
    Try(function()
      StripArt(box)
      Flat(box, ARL.field)
      if box.SetTextInsets then
        box:SetTextInsets(6, 6, 0, 0)
      end
      -- Its border takes the accent while typing.
      box:HookScript("OnEditFocusGained", function(self)
        if ARL.focus then
          SetEdges(self, ARL.focus[1], ARL.focus[2], ARL.focus[3], 1)
        else
          local r, g, b = ArlAccent()
          SetEdges(self, r, g, b, 0.9)
        end
      end)
      box:HookScript("OnEditFocusLost", RestEdges)
      if GameFontHighlightSmall then
        box:SetFontObject(GameFontHighlightSmall)
      end
    end)
  elseif theme == "ellesmere" then
    Try(euiS.EditBox, box)
  elseif theme == "elvui" then
    local _, S = ElvUISkins()
    Try(S.HandleEditBox, S, box)
  end
end

-- ARL: a slim scroll bar: no arrows or track art, a thin grey thumb.
local function SlimBar(bar)
  local thumb = bar.GetThumbTexture and bar:GetThumbTexture()
  StripArt(bar, thumb)
  for _, key in ipairs({ "ScrollUpButton", "ScrollDownButton" }) do
    local name = bar.GetName and bar:GetName()
    local b = bar[key] or (name and _G[name .. key])
    if b then
      b:SetAlpha(0)
      b:EnableMouse(false)
    end
  end
  if thumb then
    thumb:SetTexture(WHITE)
    if ARL.track then
      -- FF VII: a silver thumb, lit from the left, in a navy track
      Gradient(thumb, "HORIZONTAL", { 0.886, 0.894, 0.925, 1 }, { 0.549, 0.557, 0.62, 1 })
      thumb:SetWidth(6)
      local track = bar:CreateTexture(nil, "BACKGROUND")
      track:SetPoint("TOP", 0, 0)
      track:SetPoint("BOTTOM", 0, 0)
      track:SetWidth(8)
      track:SetColorTexture(ARL.track[1], ARL.track[2], ARL.track[3], 0.85)
    else
      thumb:SetVertexColor(1, 1, 1, 0.25)
      thumb:SetWidth(4)
    end
  end
end

function Skin:ScrollBar(scrollFrame)
  local bar = scrollFrame.ScrollBar or (scrollFrame.GetName and scrollFrame:GetName() and _G[scrollFrame:GetName() .. "ScrollBar"])
  if not bar then
    return
  end
  local theme = self:Theme()
  if OWN[theme] then
    Try(SlimBar, bar)
  elseif theme == "ellesmere" then
    Try(euiS.ScrollBar, bar)
  elseif theme == "elvui" then
    local _, S = ElvUISkins()
    Try(S.HandleScrollBar, S, bar)
  end
end

function Skin:Dropdown(dropdown)
  local theme = self:Theme()
  if OWN[theme] then
    -- ARL dropdowns are flat buttons (UI.lua); their face is a field
    -- (FF VII keeps the button's window: its fields are only underlined).
    if dropdown.arlBg and not ARL.field.underline then
      Fill(dropdown.arlBg, ARL.field)
    end
  elseif theme == "ellesmere" then
    Try(euiS.Dropdown, dropdown)
  elseif theme == "elvui" then
    local _, S = ElvUISkins()
    Try(S.HandleDropDownBox, S, dropdown)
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
  local E = ElvUISkins()
  return E and E.media and E.media.normFont
end

-- The palette's own font (FF VII's Reactor7) on a FontString or Font object
-- in place of a game font of `size`. False when there is none or the client
-- can't read the file (a new file needs a client restart), so the caller
-- keeps its own.
function Skin:SetPaletteFont(fs, size, flags)
  if not (ARL.font and size) then
    return false
  end
  local ok, set = pcall(fs.SetFont, fs, ARL.font, math.floor(size * (ARL.fontScale or 1) + 0.5), flags or "")
  if not ok or set == false then
    return false
  end
  local file = fs:GetFont()
  return type(file) == "string" and file:lower():find("reactor7", 1, true) ~= nil
end

-- Re-fonts a FontString to the theme's UI font. ARL: the UI addon's font if
-- one is loaded, one point smaller than the game's (the rows are compact).
function Skin:Font(fs)
  local theme = self:Theme()
  if OWN[theme] then
    Try(function()
      if fs.arlFont then
        return
      end
      fs.arlFont = true
      local path, size, flags = fs:GetFont()
      if size then
        if not (ARL.font and Skin:SetPaletteFont(fs, size, flags)) then
          fs:SetFont(UIFontPath() or path, size - 1, flags or "")
        end
      end
      if ARL.shadow then
        -- FF VII's hard black drop shadow
        fs:SetShadowColor(0, 0, 0, 1)
        fs:SetShadowOffset(ARL.shadow, -ARL.shadow)
      end
    end)
  elseif theme == "ellesmere" then
    Try(euiS.Font, fs)
  elseif theme == "elvui" then
    local E = ElvUISkins()
    Try(function()
      local _, size = fs:GetFont()
      fs:SetFont(E.media.normFont, size, "")
    end)
  end
end

-- Accent color for group headers and the selected row.
function Skin:Accent()
  local theme = self:Theme()
  if OWN[theme] then
    return ArlAccent()
  elseif theme == "ellesmere" then
    local ok, r, g, b = pcall(euiS.GetAccentColor)
    if ok and r then
      return r, g, b
    end
  elseif theme == "elvui" then
    local E = ElvUISkins()
    local c = E and E.media and E.media.rgbvaluecolor
    if c then
      return c.r or c[1], c.g or c[2], c.b or c[3]
    end
  end
  return 1, 0.82, 0
end

-- The main window's title colour, or nil for the font's own (gold).
function Skin:TitleColor()
  if self:IsOwn() and ARL.title then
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
