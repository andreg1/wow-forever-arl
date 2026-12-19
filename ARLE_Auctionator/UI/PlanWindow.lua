-- The buy plan window: the shopping list a plan's Buy plan (or a deal's or an
-- upgrade's Buy) fills, docked against the auction house's right edge (the
-- user's choice 2026-12-19: it replaced the tab's bottom bar).
--
-- Every line of the list: icon, name, how many are bought of how many, the
-- cap, and its state (waiting, the one being bought with what Buy next is
-- doing, bought, skipped and why). The line being bought is marked and kept
-- in view, so the list moves down as Buy next is pressed. Under it: the last
-- thing that happened, what's spent and the most the rest can cost, then
-- Buy next (the host's key binding clicks it: CLICK ARLE_BuyNext), Skip and
-- Stop.
--
-- It's a child of the auction house's frame, so it hides with it; it shows
-- whenever the auction house is open and the list has lines. The window's
-- close button stops the list (what's bought stays bought).
local _, ns = ...
local T, U, W = ns.Theme, ns.U, ns.W

local PW = {}
ns.PlanWindow = PW

local WIDTH = 270
local ROW_H = 36
local ICON = 24
local FOOT_H = 92

local win, rows, body, bar, offset
local noteText, totalText, buyBtn, skipBtn, stopBtn
local stopArmed = false

local function B()
  return ns.Buyer
end

-------------------------------------------------------------------------------
-- Rows
-------------------------------------------------------------------------------

local function MakeRow(i)
  local r = CreateFrame("Button", nil, body)
  r:SetHeight(ROW_H)
  r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
  r:SetPoint("TOPRIGHT", 0, -(i - 1) * ROW_H)
  W.Highlight(r)
  r.mark = W.Fill(r, { 1, 1, 1 }, 0.1)
  r.markBar = r:CreateTexture(nil, "BORDER")
  r.markBar:SetTexture(T.WHITE)
  r.markBar:SetPoint("TOPLEFT")
  r.markBar:SetPoint("BOTTOMLEFT")
  r.markBar:SetWidth(2)
  T.Track(function()
    r.mark:SetVertexColor(T.Accent(0.1))
    r.markBar:SetVertexColor(T.Accent())
  end)
  r.icon = W.Icon(r, ICON)
  r.icon.Place("LEFT", r, "LEFT", 8, 0)
  r.name = W.Text(r, "ARLEAHFontHighlightSmall")
  r.name:SetPoint("TOPLEFT", ICON + 16, -5)
  r.name:SetPoint("RIGHT", -52, 0)
  r.count = W.Text(r, "ARLEAHFontHighlightSmall", "RIGHT")
  r.count:SetPoint("TOPRIGHT", -8, -5)
  r.state = W.Text(r, "ARLEAHFontTiny")
  r.state:SetPoint("BOTTOMLEFT", ICON + 16, 5)
  r.state:SetPoint("RIGHT", -8, 0)
  ns.Script(r, "OnEnter", function(self)
    local l = self.line
    if not l then
      return
    end
    GameTooltip:SetOwner(self, "ANCHOR_NONE")
    GameTooltip:SetPoint("TOPLEFT", self, "TOPRIGHT", 12, 0)
    if l.link then
      GameTooltip:SetHyperlink(l.link)
    else
      GameTooltip:SetItemByID(l.id)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddDoubleLine("Bought", ("%d / %d"):format(l.bought, l.need), 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:AddDoubleLine("Pays at most", U.Money(l.cap) .. " each", 0.8, 0.8, 0.8, 1, 1, 1)
    if l.value then
      GameTooltip:AddDoubleLine("Worth", U.Money(l.value) .. " each", 0.8, 0.8, 0.8, 1, 1, 1)
    end
    if l.spent > 0 then
      GameTooltip:AddDoubleLine("Spent", U.Money(l.spent), 0.8, 0.8, 0.8, 1, 1, 1)
    end
    GameTooltip:Show()
  end)
  ns.Script(r, "OnLeave", GameTooltip_Hide)
  ns.Script(r, "OnClick", function(self)
    local l = self.line
    local i = l and U.Item(l.id)
    if l and IsModifiedClick("CHATLINK") and (l.link or i.link) then
      ChatEdit_InsertLink(l.link or i.link)
    end
  end)
  return r
end

local function Visible()
  return math.max(1, math.floor((body:GetHeight() or 0) / ROW_H))
end

local function PaintRow(r, l)
  r.line = l
  r.icon.SetItem(l.id)
  local item = U.Item(l.id)
  local c = item.quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[item.quality]
  r.name:SetText(l.name or item.name or "...")
  if c then
    r.name:SetTextColor(c.r, c.g, c.b)
  else
    r.name:SetTextColor(1, 1, 1)
  end
  r.count:SetText(("%d/%d"):format(l.bought, l.need))
  local state, why = B().LineState(l)
  local now = state == "now"
  r.mark:SetShown(now)
  r.markBar:SetShown(now)
  if state == "done" then
    r.state:SetText(("|cff40e080bought|r |cff9aa0aafor %s|r"):format(U.Money(l.spent)))
    r:SetAlpha(0.6)
  elseif state == "skip" then
    r.state:SetText(T.Hex(T.LOSS) .. why .. "|r")
    r:SetAlpha(0.6)
  elseif now then
    r.state:SetText(T.AccentHex() .. why .. "|r")
    r:SetAlpha(1)
  else
    r.state:SetText(("|cff9aa0aaup to %s each|r"):format(U.Money(l.cap)))
    r:SetAlpha(1)
  end
  r:Show()
end

-------------------------------------------------------------------------------
-- Painting
-------------------------------------------------------------------------------

local function Paint()
  if not win then
    return
  end
  local buyer = B()
  local lines = buyer.Lines()
  local open = AuctionHouseFrame and AuctionHouseFrame:IsShown()
  win:SetShown(open and #lines > 0)
  if not win:IsShown() then
    stopArmed = false
    return
  end
  local from = buyer.From()
  win:SetTitle(from and ("Buy plan · " .. from) or "Buy plan")

  -- keep the line being bought in view
  local n = Visible()
  local current = buyer.Current()
  local at
  for i, l in ipairs(lines) do
    if l == current then
      at = i
    end
  end
  local maxOff = math.max(0, #lines - n)
  if at and (at <= offset or at > offset + n) then
    offset = math.max(0, math.min(maxOff, at - 2))
  end
  offset = math.min(offset, maxOff)
  for i = 1, n do
    local r = rows[i] or MakeRow(i)
    rows[i] = r
    local l = lines[i + offset]
    if l then
      PaintRow(r, l)
    else
      r.line = nil
      r:Hide()
    end
  end
  for i = n + 1, #rows do
    rows[i].line = nil
    rows[i]:Hide()
  end
  bar:SetMinMaxValues(0, maxOff)
  bar:SetValue(offset)
  bar:SetShown(maxOff > 0)

  -- footer
  local spent, left, done, total = buyer.Totals()
  noteText:SetText(buyer.Note() or (current and "Press Buy next." or "Done."))
  totalText:SetText(("%d / %d done · spent %s%s"):format(done, total, U.Money(spent),
    left > 0 and (" · at most %s more"):format(U.Money(left)) or ""))
  local label, can = buyer.State()
  buyBtn:SetText(current and label or "All done")
  W.Enable(buyBtn, can)
  W.Enable(skipBtn, current ~= nil)
  stopBtn:SetText(stopArmed and "Sure?" or (current and "Stop" or "Close"))
end

local function Soon()
  ns.Debounce("planWindow", 0.05, Paint)
end
ns.Listen("BUYER", Soon)
ns.Listen("ITEMS", Soon)
ns.On("AUCTION_HOUSE_SHOW", Soon)

-------------------------------------------------------------------------------
-- The window
-------------------------------------------------------------------------------

-- (Tab.lua, when the auction house first opens: Buy next must exist for the key binding)
function PW.Build()
  if win or not AuctionHouseFrame then
    return
  end
  win = ns.ARLE.UI.Window:New({ name = "ARLEBuyPlanFrame", title = "Buy plan", parent = AuctionHouseFrame,
    width = WIDTH, height = 400, strata = AuctionHouseFrame:GetFrameStrata() })
  win:SetMovable(false)
  win:RegisterForDrag()
  win:ClearAllPoints()
  win:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPRIGHT", 4, 0)
  win:SetPoint("BOTTOMLEFT", AuctionHouseFrame, "BOTTOMRIGHT", 4, 0)
  win:Hide()
  ns.Script(win.close, "OnClick", function()
    B().Clear() -- (the window shows while the list has lines: closing it stops the list)
  end)
  W.Tip(win.close, "Stop", "Empties the shopping list. What's bought stays bought (it comes by mail).")
  local c = win.content

  -- the list
  body = CreateFrame("Frame", nil, c)
  body:SetPoint("TOPLEFT", 6, -6)
  body:SetPoint("BOTTOMRIGHT", -14, FOOT_H)
  body:SetClipsChildren(true)
  rows, offset = {}, 0
  bar = CreateFrame("Slider", nil, c)
  bar:SetOrientation("VERTICAL")
  bar:SetWidth(6)
  bar:SetPoint("TOPRIGHT", -4, -6)
  bar:SetPoint("BOTTOMRIGHT", -4, FOOT_H)
  W.Fill(bar, { 1, 1, 1 }, 0.03)
  bar:SetThumbTexture(T.WHITE)
  local thumb = bar:GetThumbTexture()
  thumb:SetSize(6, 30)
  thumb:SetVertexColor(T.THUMB[1], T.THUMB[2], T.THUMB[3], 1)
  bar:SetValueStep(1)
  bar:SetObeyStepOnDrag(true)
  ns.Script(bar, "OnValueChanged", function(_, v)
    v = math.floor(v + 0.5)
    if v ~= offset then
      offset = v
      Paint()
    end
  end)
  c:EnableMouseWheel(true)
  ns.Script(c, "OnMouseWheel", function(_, delta)
    local lines = B().Lines()
    offset = math.max(0, math.min(#lines - Visible(), offset - delta))
    Paint()
  end)
  ns.Script(body, "OnSizeChanged", Soon)

  -- the footer
  local foot = CreateFrame("Frame", nil, c)
  foot:SetPoint("BOTTOMLEFT", 0, 0)
  foot:SetPoint("BOTTOMRIGHT", 0, 0)
  foot:SetHeight(FOOT_H)
  local rule = W.Rule(foot, 0.08)
  rule:SetPoint("TOPLEFT", 6, 0)
  rule:SetPoint("TOPRIGHT", -6, 0)
  noteText = W.Text(foot, "ARLEAHFontHighlightSmall")
  noteText:SetPoint("TOPLEFT", 10, -8)
  noteText:SetPoint("RIGHT", -10, 0)
  totalText = W.Text(foot, "ARLEAHFontDisableSmall")
  totalText:SetPoint("TOPLEFT", noteText, "BOTTOMLEFT", 0, -4)
  totalText:SetPoint("RIGHT", -10, 0)
  buyBtn = W.Button(foot, "Buy next", WIDTH - 20, 26, function()
    B().Press()
  end, "ARLE_BuyNext")
  buyBtn:SetPoint("BOTTOMLEFT", 10, 34)
  buyBtn:SetPoint("BOTTOMRIGHT", -10, 34)
  W.Primary(buyBtn)
  W.Tip(buyBtn, "Buy next", "Each press buys the next thing on the list: the game takes one purchase per press. A "
    .. "commodity takes a second press to confirm its price. Each one is searched live first and never costs more "
    .. "than its cap. Bind a key under Key Bindings > AddOns > ARL Extensions (Auction house: buy next).")
  skipBtn = W.Button(foot, "Skip", 80, 22, function()
    B().Skip()
  end)
  skipBtn:SetPoint("BOTTOMLEFT", 10, 8)
  W.Tip(skipBtn, "Skip", "Leaves the line being bought and goes on with the next one.")
  stopBtn = W.Button(foot, "Stop", 80, 22, function()
    if not B().Current() or stopArmed then
      stopArmed = false
      B().Clear()
    else
      stopArmed = true
      Paint()
      ns.After(3, function()
        if stopArmed then
          stopArmed = false
          Paint()
        end
      end)
    end
  end)
  stopBtn:SetPoint("BOTTOMRIGHT", -10, 8)
  W.Tip(stopBtn, "Stop", "Empties the list (click twice while something's left). What's bought stays bought.")
  ns.Script(win, "OnShow", function()
    T.Repaint()
  end)
  Paint()
end

-- Shows the window on the list just loaded, from its top.
function PW.Show()
  offset = 0
  Paint()
end
