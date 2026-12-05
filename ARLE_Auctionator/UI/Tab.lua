-- The ARL tab on the auction house, and the frame that holds the views.
--
-- The tab: through LibAHTab-1-0 when a loaded addon has it (Auctionator
-- ships it for other addons' tabs: one row of tabs, no overlaps). LibAHTab
-- lays tabs out in the order they're made, so ARL waits (up to 5 s) until
-- Auctionator's own are made and comes after them. Without it, ARL makes a
-- tab of its own after the game's tabs: its frame covers the auction house's
-- content while picked and steps aside when one of the game's tabs is
-- clicked. Either way nothing is written on Blizzard's or Auctionator's frames.
--
-- Nothing is built until the auction house first opens. Views are built the
-- first time they're shown, and repaint only while visible (debounced).
local _, ns = ...
local T, U, W, P = ns.Theme, ns.U, ns.W, ns.Prices

local Tab = {}
ns.Tab = Tab

local TAB_ID = "ARLExtensions"
local TOP_H, FOOT_H = 30, 30

Tab.views = {} -- key -> { key, title, build(parent) -> frame (with frame.Refresh, frame.Ids) }
local host, content, tabs, current, ownButton
local made, waiting = false, false

function Tab.Register(view)
  Tab.views[#Tab.views + 1] = view
  -- (alphabetical by title, the user's choice)
  table.sort(Tab.views, function(a, b)
    return a.title < b.title
  end)
end

local function View(key)
  for _, v in ipairs(Tab.views) do
    if v.key == key then
      return v
    end
  end
end

function Tab.Shown()
  return host and host:IsVisible() and current and View(current)
end

-------------------------------------------------------------------------------
-- Repaints: only the view on screen, at most a few times a second
-------------------------------------------------------------------------------

function Tab.Refresh()
  local v = Tab.Shown()
  if v and v.frame and v.frame.Refresh then
    ns.Call(v.frame.Refresh)
  end
  if host and host:IsVisible() then
    Tab.Status()
  end
end

local function Soon()
  if host and host:IsVisible() then
    ns.Debounce("tab", 0.15, Tab.Refresh)
  end
end
for _, msg in ipairs({ "PRICES", "BAGS", "CURRENCY", "FACTION", "ITEMS", "LEARNED", "RECIPES", "SETTING", "HISTORY" }) do
  ns.Listen(msg, Soon)
end

-------------------------------------------------------------------------------
-- The status line and the scan buttons
-------------------------------------------------------------------------------

local status, refreshBtn, stopBtn

function Tab.Status()
  if not status then
    return
  end
  local busy = P.Busy()
  if busy then
    local pr = P.progress
    status:SetText(("%s%s|r %d / %d"):format(T.AccentHex(), busy, pr.done, math.max(pr.total, pr.done)))
    refreshBtn:Hide()
    stopBtn:Show()
  else
    local at = P.Store().at
    local text = at > 0 and ("Prices: ARL %s ago"):format(U.Ago(time() - at)) or "Prices: no ARL scan yet"
    if ns.Bridges.Auctionator.Present() then
      text = text .. " · Auctionator"
    end
    status:SetText("|cff9aa0aa" .. text .. "|r")
    refreshBtn:Show()
    stopBtn:Hide()
  end
end

ns.Listen("SCAN", function()
  Tab.Status()
end)

-- Refresh: price what the shown view needs.
local function RefreshPrices()
  local v = Tab.Shown()
  local ids = v and v.frame and v.frame.Ids and v.frame.Ids()
  if ids and P.Refresh(ids, "Refresh") > 0 then
    Tab.Status()
  end
end
Tab.RefreshPrices = RefreshPrices

-------------------------------------------------------------------------------
-- Showing a view
-------------------------------------------------------------------------------

local function Show(key)
  local v = View(key) or Tab.views[1]
  current = v.key
  ns.char.view = v.key
  for _, other in ipairs(Tab.views) do
    if other.frame then
      other.frame:SetShown(other == v)
    end
    if other.tab then
      W.SelectTab(other.tab, other == v)
    end
  end
  if not v.frame then
    v.frame = v.build(content)
    v.frame:SetAllPoints(content)
  end
  v.frame:Show()
  Tab.Refresh()
end
Tab.Show = Show

-------------------------------------------------------------------------------
-- The frame
-------------------------------------------------------------------------------

local function Build()
  T.Fonts()
  local f = CreateFrame("Frame", "ARLEAuctionTab", AuctionHouseFrame)
  f:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPLEFT", 4, -62)
  f:SetPoint("BOTTOMRIGHT", AuctionHouseFrame, "BOTTOMRIGHT", -4, 27)
  f:EnableMouse(true)
  f:Hide()
  local bg = W.Fill(f, T.WINDOW)
  T.Track(function()
    bg:SetVertexColor(T.WINDOW[1], T.WINDOW[2], T.WINDOW[3], 0.97)
  end)

  -- top: the views' tabs on the left, the status and scan buttons on the right
  local top = CreateFrame("Frame", nil, f)
  top:SetPoint("TOPLEFT", 8, -2)
  top:SetPoint("TOPRIGHT", -8, -2)
  top:SetHeight(TOP_H)
  local x = 0
  for _, v in ipairs(Tab.views) do
    local tab = W.Tab(top, v.title, function()
      Show(v.key)
    end)
    tab:SetPoint("BOTTOMLEFT", x, 0)
    v.tab = tab
    x = x + tab:GetWidth() + 2
  end
  local rule = W.Rule(f, 0.08)
  rule:SetPoint("TOPLEFT", top, "BOTTOMLEFT", -8, 0)
  rule:SetPoint("TOPRIGHT", top, "BOTTOMRIGHT", 8, 0)

  local gear = W.IconButton(top, "Interface\\Buttons\\UI-OptionsButton", 20, function()
    ns.ARLE:Open(ns.F.id)
  end)
  gear:SetPoint("RIGHT", 0, 0)
  W.Tip(gear, "Settings", "Opens the Auction House entry in /arl: how prices are counted, the buy list, deals.")

  refreshBtn = W.Button(top, "Refresh prices", 100, 20, RefreshPrices)
  refreshBtn:SetPoint("RIGHT", gear, "LEFT", -6, 0)
  W.Fit(refreshBtn, 90)
  W.Primary(refreshBtn)
  W.Tip(refreshBtn, "Refresh prices", "Searches the auction house for what this view needs (a few seconds), by item "
    .. "key in batches. Anything you or another addon search while the auction house is open is read too.")
  stopBtn = W.Button(top, "Stop", 60, 20, function()
    P.Stop()
  end)
  stopBtn:SetPoint("RIGHT", gear, "LEFT", -6, 0)
  stopBtn:Hide()
  status = W.Text(top, "ARLEAHFontHighlightSmall", "RIGHT")
  status:SetPoint("RIGHT", refreshBtn, "LEFT", -10, 0)

  -- bottom: the shopping list
  local foot = CreateFrame("Frame", nil, f)
  foot:SetPoint("BOTTOMLEFT", 8, 4)
  foot:SetPoint("BOTTOMRIGHT", -8, 4)
  foot:SetHeight(FOOT_H - 6)
  ns.BuyBar.Build(foot)
  local frule = W.Rule(f, 0.08)
  frule:SetPoint("BOTTOMLEFT", foot, "TOPLEFT", -8, 3)
  frule:SetPoint("BOTTOMRIGHT", foot, "TOPRIGHT", 8, 3)

  content = CreateFrame("Frame", nil, f)
  content:SetPoint("TOPLEFT", top, "BOTTOMLEFT", 0, -6)
  content:SetPoint("BOTTOMRIGHT", foot, "TOPRIGHT", 0, 8)

  ns.Script(f, "OnShow", function()
    T.Repaint() -- (ARL's accent may have changed in /arl Settings)
    ns.Call(Show, current or ns.char.view)
  end)
  ns.Script(f, "OnHide", function()
    W.ClosePopup()
  end)
  host = f
  return f
end

-------------------------------------------------------------------------------
-- The tab button
-------------------------------------------------------------------------------

local function LibTab()
  return LibStub and LibStub("LibAHTab-1-0", true)
end

-- ARL's own tab, after the game's tabs, when no LibAHTab is loaded.
local function OwnTab(f)
  local blizz = AuctionHouseFrame.Tabs or {}
  local last = blizz[#blizz]
  local ok, b = pcall(CreateFrame, "Button", "ARLEAuctionHouseTab", AuctionHouseFrame, "PanelTabButtonTemplate")
  if not ok then
    b = W.Button(AuctionHouseFrame, "ARL", 70, 24, nil, "ARLEAuctionHouseTab")
  end
  ownButton = b
  b:SetText("ARL")
  if PanelTemplates_TabResize then
    pcall(PanelTemplates_TabResize, b, 0)
  end
  if last then
    b:SetPoint("LEFT", last, "RIGHT", 3, 0)
  else
    b:SetPoint("TOPLEFT", AuctionHouseFrame, "BOTTOMLEFT", 20, 2)
  end
  local function Pick(on)
    f:SetShown(on)
    if on then
      f:SetFrameLevel(AuctionHouseFrame:GetFrameLevel() + 30)
      for _, t in ipairs(blizz) do
        if PanelTemplates_DeselectTab then
          pcall(PanelTemplates_DeselectTab, t)
        end
      end
      if PanelTemplates_SelectTab then
        pcall(PanelTemplates_SelectTab, b)
      end
    elseif PanelTemplates_DeselectTab then
      pcall(PanelTemplates_DeselectTab, b)
    end
  end
  ns.Script(b, "OnClick", function()
    PlaySound(SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_TAB or 841)
    Pick(true)
  end)
  for _, t in ipairs(blizz) do
    ns.HookScript(t, "OnClick", function()
      Pick(false)
    end)
  end
  ns.HookScript(AuctionHouseFrame, "OnHide", function()
    Pick(false)
  end)
  Pick(false)
end

local function AuctionatorTabsMade()
  local c = rawget(_G, "AuctionatorAHTabsContainer")
  return type(c) == "table" and type(c.Tabs) == "table" and #c.Tabs > 0
end

local function Make(tries)
  waiting = false
  if made or not AuctionHouseFrame then
    return
  end
  local lib = LibTab()
  if lib and ns.Bridges.Auctionator.Present() and not AuctionatorTabsMade() and tries < 50
    and AuctionHouseFrame:IsShown() then
    waiting = true
    ns.After(0.1, function()
      Make(tries + 1)
    end)
    return
  end
  made = true
  local f = Build()
  if lib and pcall(lib.CreateTab, lib, TAB_ID, f, "ARL", "ARL Extensions") then
    Tab.mode = "LibAHTab"
  else
    OwnTab(f)
    Tab.mode = "own"
  end
end

ns.On("AUCTION_HOUSE_SHOW", function()
  if not made and not waiting then
    Make(0)
  end
end)

-- The feature went on or off. A tab can't be taken out of the auction house again, so off hides its button and
-- frame, and on shows them (or makes them, if the auction house is open now).
function Tab.SetActive(on)
  local lib = LibTab()
  local b = ownButton
  if lib and lib.DoesIDExist and lib:DoesIDExist(TAB_ID) then
    b = lib:GetButton(TAB_ID)
  end
  if b then
    b:SetShown(on)
  end
  if not on then
    if host then
      host:Hide()
    end
    waiting = false
  elseif not made and not waiting and AuctionHouseFrame and AuctionHouseFrame:IsShown() then
    Make(0)
  end
end

-- /arp: opens the tab if the auction house is open.
ns.Command("status", "what ARL reads from where, and its scans", function()
  ns.Print("v%s · %s · tab: %s", ns.version, ns.Bridges.Status(), Tab.mode or "not made yet (open the auction house)")
  local s = P.Store()
  local n = 0
  for _ in pairs(s.t) do
    n = n + 1
  end
  ns.Print("%d prices for %s, last ARL search %s ago.", n, s.key, U.Ago(s.at > 0 and time() - s.at or nil))
end)
