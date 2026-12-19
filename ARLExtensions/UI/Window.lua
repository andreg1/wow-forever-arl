-- ARLE.UI.Window: floating windows for features: the theme's panel, a title
-- band with a close button (ARL: Leveling BiS's side panel band, 30 px, the
-- title in softened gold; Blizzard: a slim bar), dragging, and a remembered
-- position.
--
--   local w = ARLE.UI.Window:New({
--     name = "ARLEQuestSearchFrame", title = "Quest Search", width = 420, height = 380,
--     store = def.char, key = "pos",                 -- where the position is kept
--     point = { "CENTER", UIParent, "CENTER", 0, 60 },
--     escClose = true,                                -- Escape closes it
--   })
--     icon = "PanelQuest",                            -- a sign before the title (ARL: in the accent)
--     dock = { id = "Tier05Guide" },                  -- may join ARLE.UI.Dock's column (as Kit.Movable's)
--     folded = fn() -> bool, onFold = fn(bool),       -- a click on the title band folds it (Kit.Panel's
--                                                      -- way, no +/- button); the caller hides its
--                                                      -- content and sets w:FoldedHeight()
--   w.content   frame under the title bar (fill it)
--   w:SetTitle(text), w.titleBar (add buttons there), w.close
--   w:AddSign(file, { title, text }, onClick)          -- a bare sign on the band, left of the close
--                                                      -- (Leveling BiS's look; right to left)
local _, ns = ...
local ARLE = ns.ARLE
local Skin = ARLE.Skin
local Kit = ARLE.UI.Kit

local Window = {}
ARLE.UI.Window = Window
Window.HEADER_H = 22

function Window:New(spec)
  local f = Skin:CreateTooltipWindow(spec.name, spec.parent or UIParent)
  f:SetSize(spec.width or 300, spec.height or 300)
  f:SetFrameStrata(spec.strata or "MEDIUM")
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  local store, key = spec.store, spec.key or "pos"
  local Dock = spec.dock and ARLE.UI.Dock
  local dockId, column
  local function Save()
    if store then
      local point, _, rel, x, y = f:GetPoint()
      store[key] = { point, rel, x, y }
    end
  end
  f:SetScript("OnDragStart", function(self)
    if dockId and Dock:DragStart(dockId) then
      column = true
      return
    end
    self:StartMoving()
  end)
  f:SetScript("OnDragStop", function(self)
    if column then
      column = nil
      Dock:DragStop()
      return
    end
    self:StopMovingOrSizing()
    Save()
    if dockId then
      Dock:TryJoin(dockId)
    end
  end)
  function f:RestorePosition()
    if dockId and Dock:IsDocked(dockId) then
      Dock:Changed()
      return
    end
    self:ClearAllPoints()
    local pos = store and store[key]
    if type(pos) == "table" and pos[1] then
      self:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    else
      local p = spec.point or { "CENTER", UIParent, "CENTER", 0, 0 }
      self:SetPoint(p[1], p[2] or UIParent, p[3] or p[1], p[4] or 0, p[5] or 0)
    end
  end
  if Dock then
    -- (Save reads the current point; the dock re-anchors to UIParent's
    -- top corner, so a saved place stays a plain offset)
    dockId = Dock:Register({ id = spec.dock.id or spec.name, width = spec.dock.width, fixed = spec.dock.fixed },
      f, function()
        local l, t = f:GetLeft(), f:GetTop()
        if store and l and t then
          store[key] = { "TOPLEFT", "BOTTOMLEFT", l, t }
        end
      end, function()
        f:RestorePosition()
      end)
  end
  f:RestorePosition()

  local inset = Skin.EDGE -- (inside the frame's border)
  local own = Skin:IsOwn()
  -- ARL: Leveling BiS's side panel band (W.TitleBand): 30 px, darker, a
  -- faint rule under it, the title 12 px in, its close button in the band.
  -- Blizzard: a slim 22 px bar. (Read by callers after New, e.g. Tier 0.5.)
  self.HEADER_H = own and Skin.TITLE_H or 22
  local header = self.HEADER_H
  f.titleBar = CreateFrame("Frame", nil, f)
  if own then
    local band = f:CreateTexture(nil, "BORDER")
    band:SetPoint("TOPLEFT", inset, -inset)
    band:SetPoint("TOPRIGHT", -inset, -inset)
    band:SetHeight(header)
    band:SetColorTexture(0, 0, 0, 0.35)
    Skin.Pixel(band)
    f.titleBar:SetAllPoints(band)
    f.close = Skin:CloseButton(f, function()
      f:Hide()
    end)
    f.title = Kit.Text(f.titleBar, "GameFontNormal")
    f.title:SetPoint("LEFT", 12, 0)
    f.title:SetTextColor(Skin:TitleColor())
  else
    f.titleBar:SetPoint("TOPLEFT", inset + 3, -(inset + 1))
    f.titleBar:SetPoint("TOPRIGHT", -(inset + 3), -(inset + 1))
    f.titleBar:SetHeight(header - inset - 1)
    f.close = Kit.SmallButton(f.titleBar, "x", 18)
    f.close:SetPoint("RIGHT", 0, 0)
    f.close:SetScript("OnClick", function()
      f:Hide()
    end)
    f.title = Kit.Text(f.titleBar, "GameFontNormalSmall")
    f.title:SetPoint("LEFT", 4, 0)
  end
  f.title:SetPoint("RIGHT", f.close, "LEFT", -4, 0)
  f.title:SetWordWrap(false)
  f.title:SetText(spec.title or "")
  -- Leveling BiS's panel icon (W.PanelIcon): its drawn sign 18 across, in the
  -- accent, before the title.
  if spec.icon then
    f.icon = f.titleBar:CreateTexture(nil, "OVERLAY")
    f.icon:SetSize(own and 18 or 14, own and 18 or 14)
    f.icon:SetPoint("LEFT", own and 10 or 2, 0)
    f.icon:SetTexture(Skin:SignFile(spec.icon))
    f.icon:SetVertexColor(Skin:Accent())
    f.title:SetPoint("LEFT", f.icon, "RIGHT", own and 7 or 4, 0)
  end
  f.signs = {}
  function f:AddSign(file, tip, onClick)
    local b = Skin:BareSign(self, file)
    b:SetFrameLevel((self.head or self.titleBar):GetFrameLevel() + 2)
    local prev = self.signs[#self.signs] or self.close
    b:SetPoint("RIGHT", prev, "LEFT", prev == self.close and -4 or -2, 0)
    if onClick then
      b:SetScript("OnClick", onClick)
    end
    if tip then
      b.onEnter = function(btn)
        Kit.SimpleTooltip(btn, tip[1], tip[2])
      end
    end
    self.signs[#self.signs + 1] = b
    self.title:SetPoint("RIGHT", b, "LEFT", -4, 0)
    if self.caret then
      self.caret:ClearAllPoints()
      self.caret:SetPoint("RIGHT", b, "LEFT", -4, 0)
    end
    return b
  end
  function f:SetTitle(text)
    self.title:SetText(text or "")
  end
  -- Folding: the title band as a button (under the close and the signs), a
  -- click folds, a drag moves; Leveling BiS's chevron while hovered.
  if spec.onFold then
    local head = CreateFrame("Button", nil, f)
    head:SetAllPoints(f.titleBar)
    head:SetFrameLevel(f.titleBar:GetFrameLevel())
    head:RegisterForClicks("LeftButtonUp")
    head:RegisterForDrag("LeftButton")
    f.head = head
    f.caret = head:CreateTexture(nil, "OVERLAY")
    f.caret:SetSize(10, 10)
    f.caret:SetTexture(Skin.MEDIA .. "Caret")
    f.caret:SetPoint("RIGHT", f.close, "LEFT", -4, 0)
    f.caret:SetAlpha(0)
    head:SetScript("OnClick", function()
      spec.onFold(not (spec.folded and spec.folded()))
    end)
    head:SetScript("OnDragStart", function()
      f:GetScript("OnDragStart")(f)
    end)
    head:SetScript("OnDragStop", function()
      f:GetScript("OnDragStop")(f)
    end)
    head:SetScript("OnEnter", function()
      local folded = spec.folded and spec.folded()
      f.caret:SetTexCoord(0, 1, folded and 0 or 1, folded and 1 or 0)
      f.caret:SetVertexColor(Skin:Accent())
      f.caret:SetAlpha(1)
    end)
    head:SetScript("OnLeave", function()
      f.caret:SetAlpha(0)
    end)
    if f.close.GetFrameLevel then
      f.close:SetFrameLevel(head:GetFrameLevel() + 2)
    end
  end

  local rule = Kit.Rule(f, 0.08)
  local ruleY = own and (inset + header) or header
  rule:SetPoint("TOPLEFT", inset, -ruleY)
  rule:SetPoint("TOPRIGHT", -inset, -ruleY)
  header = ruleY

  local foldedH = own and (header + inset) or (header + 4)
  function f:FoldedHeight()
    return foldedH
  end
  f.rule = rule

  f.content = CreateFrame("Frame", nil, f)
  f.content:SetPoint("TOPLEFT", 6, -(header + 4))
  f.content:SetPoint("BOTTOMRIGHT", -6, 6)

  if spec.escClose and spec.name then
    tinsert(UISpecialFrames, spec.name)
  end
  f:Hide()
  return f
end
