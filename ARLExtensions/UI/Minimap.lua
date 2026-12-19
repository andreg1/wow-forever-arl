-- The minimap button: the addon's icon on the minimap's edge (0.35.2, the user's request).
--
--   Left-click        opens / closes /arl
--   Right-click       opens the report window (/arl report)
--   Any button held   drags it round the minimap's edge (round or square, as GetMinimapShape says)
--   Shift+click       hides it until Settings' "Minimap button" (or /arl minimap) brings it back
--
-- Account-wide like the theme: ARLE.db.minimapHide, ARLE.db.minimapAngle (degrees, 0 = east,
-- counter-clockwise). Our own code (no LibDBIcon; ItemTree's and others' buttons are all rights
-- reserved). A named Button child of Minimap, so EllesmereUI's minimap collects it into its button
-- bar like any other; once something else has taken it (its parent isn't Minimap any more) we don't
-- place it, so its own layout and Shift+drag stay in charge.
local _, ns = ...
local ARLE = ns.ARLE
local Skin = ARLE.Skin

local SIZE = 31 -- the game's minimap button size, with its 53 px tracking ring
local ICON = 20
local DEFAULT_ANGLE = 210 -- lower left, clear of the clock and the zone text
local RING_PAD = 10 -- how far out of the minimap's edge the button's centre sits
local CLICK_AFTER_DRAG = 0.15 -- s: a release this soon after a drag isn't a click

-- Which quadrants of each minimap shape are round (q1 = top right, q2 top left, q3 bottom left,
-- q4 bottom right): the shape names GetMinimapShape returns.
local ROUND = {
  ROUND = { true, true, true, true },
  SQUARE = { false, false, false, false },
  ["CORNER-TOPRIGHT"] = { true, false, false, false },
  ["CORNER-TOPLEFT"] = { false, true, false, false },
  ["CORNER-BOTTOMLEFT"] = { false, false, true, false },
  ["CORNER-BOTTOMRIGHT"] = { false, false, false, true },
  ["SIDE-TOP"] = { true, true, false, false },
  ["SIDE-LEFT"] = { false, true, true, false },
  ["SIDE-BOTTOM"] = { false, false, true, true },
  ["SIDE-RIGHT"] = { true, false, false, true },
  ["TRICORNER-TOPRIGHT"] = { true, true, false, true },
  ["TRICORNER-TOPLEFT"] = { true, true, true, false },
  ["TRICORNER-BOTTOMLEFT"] = { false, true, true, true },
  ["TRICORNER-BOTTOMRIGHT"] = { true, false, true, true },
}

local button, draggedAt

local function Shape()
  local ok, shape = pcall(_G.GetMinimapShape or function()
    return "ROUND"
  end)
  return ROUND[ok and type(shape) == "string" and shape:upper() or "ROUND"] or ROUND.ROUND
end

local function Ours()
  return button and button:GetParent() == Minimap
end

-- The button's offset from the minimap's centre for an angle: on a circle in a round quadrant, on
-- the square's edge in a square one.
local function Offset(angle)
  local rad = math.rad(angle)
  local dx, dy = math.cos(rad), math.sin(rad)
  local w = (Minimap:GetWidth() or 140) / 2 + RING_PAD
  local h = (Minimap:GetHeight() or 140) / 2 + RING_PAD
  local q = (dy >= 0) and (dx >= 0 and 1 or 2) or (dx < 0 and 3 or 4)
  if Shape()[q] then
    return dx * w, dy * h
  end
  local m = math.max(math.abs(dx), math.abs(dy))
  return dx / m * w, dy / m * h
end

local function Place()
  if not Ours() then
    return
  end
  local x, y = Offset(ARLE.db.minimapAngle or DEFAULT_ANGLE)
  button:ClearAllPoints()
  button:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

local function FollowCursor()
  local mx, my = Minimap:GetCenter()
  local scale = Minimap:GetEffectiveScale()
  local cx, cy = GetCursorPosition()
  if not mx then
    return
  end
  local atan2 = math.atan2 or math.atan
  ARLE.db.minimapAngle = math.deg(atan2(cy / scale - my, cx / scale - mx)) % 360
  Place()
end

local function Tooltip(self)
  GameTooltip:SetOwner(self, "ANCHOR_LEFT")
  GameTooltip:SetText(ARLE.title or "ARL Extensions", 1, 0.82, 0)
  local dim = 0.75
  GameTooltip:AddDoubleLine("Left-click", "Open ARL", 1, 1, 1, dim, dim, dim)
  GameTooltip:AddDoubleLine("Right-click", "Report window", 1, 1, 1, dim, dim, dim)
  GameTooltip:AddDoubleLine("Hold and drag", "Move", 1, 1, 1, dim, dim, dim)
  GameTooltip:AddDoubleLine("Shift+click", "Hide (Settings brings it back)", 1, 1, 1, dim, dim, dim)
  GameTooltip:Show()
end

local function Create()
  if button or not Minimap then
    return
  end
  local b = CreateFrame("Button", "ARLExtensionsMinimapButton", Minimap)
  b:SetSize(SIZE, SIZE)
  b:SetFrameStrata("MEDIUM")
  b:SetFrameLevel((Minimap:GetFrameLevel() or 1) + 8)
  b:SetMovable(true)
  b:RegisterForClicks("AnyUp")
  b:RegisterForDrag("LeftButton", "RightButton", "MiddleButton")
  b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

  local bg = b:CreateTexture(nil, "BACKGROUND")
  bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
  bg:SetSize(ICON + 4, ICON + 4)
  bg:SetPoint("CENTER")

  -- The icon is a picture (the guild's Discord icon), so a round mask keeps it inside the ring.
  local icon = b:CreateTexture(nil, "ARTWORK")
  icon:SetTexture(Skin.MEDIA .. "Icon")
  icon:SetSize(ICON, ICON)
  icon:SetPoint("CENTER")
  local mask = b.CreateMaskTexture and b:CreateMaskTexture()
  if mask and icon.AddMaskTexture then
    mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(icon)
    icon:AddMaskTexture(mask)
  end
  b.icon = icon

  local ring = b:CreateTexture(nil, "OVERLAY")
  ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  ring:SetSize(53, 53)
  ring:SetPoint("TOPLEFT")

  b:SetScript("OnEnter", Tooltip)
  b:SetScript("OnLeave", function()
    GameTooltip:Hide()
  end)
  b:SetScript("OnMouseDown", function()
    icon:SetPoint("CENTER", 1, -1)
  end)
  b:SetScript("OnMouseUp", function()
    icon:SetPoint("CENTER")
  end)
  b:SetScript("OnDragStart", function(self)
    if not Ours() then
      return
    end
    GameTooltip:Hide()
    self:SetScript("OnUpdate", FollowCursor)
  end)
  b:SetScript("OnDragStop", function(self)
    icon:SetPoint("CENTER")
    if self:GetScript("OnUpdate") then
      self:SetScript("OnUpdate", nil)
      draggedAt = GetTime()
    end
  end)
  b:SetScript("OnClick", function(self, mouse)
    if draggedAt and GetTime() - draggedAt < CLICK_AFTER_DRAG then
      return
    end
    if IsShiftKeyDown() then
      GameTooltip:Hide()
      ARLE:SetMinimapButton(false)
      ARLE:Print("minimap button hidden. Bring it back in /arl > Settings > \"Minimap button\", or with /arl minimap.")
    elseif mouse == "RightButton" then
      ARLE:ShowReport()
    else
      ARLE:Toggle()
    end
  end)
  button = b
end

function ARLE:UpdateMinimapButton()
  if self.db.minimapHide then
    if button then
      button:Hide()
    end
    return
  end
  Create()
  if button then
    Place()
    button:Show()
  end
end

function ARLE:SetMinimapButton(shown)
  self.db.minimapHide = not shown or nil
  self:UpdateMinimapButton()
  if self.RefreshUI then
    pcall(self.RefreshUI, self)
  end
end

-- Shown from login: the saved variables are in by then (InitDB runs on ADDON_LOADED). Placed again
-- after each loading screen and a moment later, once minimap addons (EllesmereUI) have resized it.
local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:SetScript("OnEvent", function()
  ARLE:UpdateMinimapButton()
  C_Timer.After(2, Place)
end)

ARLE:RegisterCommand({ name = "minimap", section = "General", builtin = true, args = "[show|hide]",
  help = "shows or hides the minimap button (Shift+click on it hides it too)",
  fn = function(rest)
    local word = (rest or ""):lower():match("%a+")
    local shown
    if word == "show" or word == "on" then
      shown = true
    elseif word == "hide" or word == "off" then
      shown = false
    else
      shown = ARLE.db.minimapHide and true or false
    end
    ARLE:SetMinimapButton(shown)
    ARLE:Print(shown and "minimap button shown. Hold any mouse button on it to move it."
      or "minimap button hidden. /arl minimap brings it back.")
  end })
