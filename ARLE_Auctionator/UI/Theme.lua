-- The look: ARL's own flat theme (ARLExtensions/UI/Skin.lua, modelled on
-- Forever Leveling BiS's Modern theme), so the ARL tab matches the /arl
-- window: ARL's near-black surfaces, each a step lighter than the one under
-- it; no outlines on controls (only what floats has an edge); ARL's accent
-- (gold, your class colour, or the UI addon's) marks what is selected;
-- softened gold for titles; grey for labels; green chips behind gains.
local _, ns = ...

local T = {}
ns.Theme = T
local ARL = ns.ARLE.Skin.ARL
ns.ARLE.Skin:UsePalette() -- the theme's palette (ARL or FF VII) before it's read

T.GOLD = { 1, 0.82, 0 }
T.TITLE = { 0.91, 0.77, 0.35 }
T.WINDOW = { ARL.window[1], ARL.window[2], ARL.window[3] }
T.CARD = { 1, 1, 1, 0.035 }
T.BOX = { ARL.box[1], ARL.box[2], ARL.box[3] }
T.SURFACE = { ARL.surface[1], ARL.surface[2], ARL.surface[3] }
T.FIELD = { ARL.field[1], ARL.field[2], ARL.field[3] }
T.TRACK = { ARL.deep[1], ARL.deep[2], ARL.deep[3] }
T.RAISED = { ARL.raised[1], ARL.raised[2], ARL.raised[3] }
T.BORDER = { ARL.border[1], ARL.border[2], ARL.border[3] }
T.THUMB = { ARL.thumb[1], ARL.thumb[2], ARL.thumb[3] }
T.DIM = { ARL.dim[1], ARL.dim[2], ARL.dim[3] }
T.TEXT = { ARL.text[1], ARL.text[2], ARL.text[3] }
T.GAIN = { 0.2, 1, 0.6 }
T.LOSS = { 1, 0.42, 0.42 }
T.WARN = { 1, 0.66, 0.25 }
T.BLUE = { 0.4, 0.73, 1 }

T.WHITE = "Interface\\Buttons\\WHITE8X8"

-- r, g, b, a of the accent: ARL's (Settings > Accent colour: gold or your class colour; or the UI addon's).
function T.Accent(alpha)
  local r, g, b = ns.ARLE.Skin:Accent()
  return r, g, b, alpha or 1
end

function T.AccentHex()
  local r, g, b = T.Accent()
  return ("|cff%02x%02x%02x"):format(r * 255, g * 255, b * 255)
end

function T.Hex(c)
  return ("|cff%02x%02x%02x"):format(c[1] * 255, c[2] * 255, c[3] * 255)
end

-- Colours set once when a widget is made: `paint` runs now and on every look change (accent, opacity).
local painters = {}
function T.Track(paint)
  painters[#painters + 1] = paint
  paint()
end

function T.Repaint()
  for _, p in ipairs(painters) do
    ns.Call(p)
  end
end

-- (ARL's accent is changed in /arl Settings: the tab repaints each time it's shown)

-------------------------------------------------------------------------------
-- Fonts: ARL's own copies of the game's, one point smaller (the game's are
-- cramped in list rows), made when the tab is first built, so a UI addon's
-- font (EllesmereUI's "all game text", ElvUI) is already on them.
-------------------------------------------------------------------------------

local FONTS = {
  Normal = "GameFontNormal", Highlight = "GameFontHighlight", Large = "GameFontNormalLarge",
  Small = "GameFontNormalSmall", HighlightSmall = "GameFontHighlightSmall", DisableSmall = "GameFontDisableSmall",
  Tiny = "GameFontHighlightSmall",
}
local made = false

function T.Fonts()
  if made then
    return
  end
  made = true
  for key, base in pairs(FONTS) do
    local f = CreateFont("ARLEAHFont" .. key)
    local src = _G[base]
    if src then
      f:CopyFontObject(src)
      local file, size, flags = src:GetFont()
      local shift = key == "Large" and 0 or key == "Tiny" and -2 or -1
      if file and size then
        -- (FF VII themes: their Reactor7 font, with its hard shadow)
        local sz = math.max(8, size + shift)
        if ns.ARLE.Skin:SetPaletteFont(f, sz, flags) then
          f:SetShadowColor(0, 0, 0, 1)
          f:SetShadowOffset(ARL.shadow or 1, -(ARL.shadow or 1))
        else
          f:SetFont(file, sz, flags)
        end
      end
    end
  end
  ARLEAHFontDisableSmall:SetTextColor(T.DIM[1], T.DIM[2], T.DIM[3])
  ARLEAHFontTiny:SetTextColor(T.DIM[1], T.DIM[2], T.DIM[3])
end
