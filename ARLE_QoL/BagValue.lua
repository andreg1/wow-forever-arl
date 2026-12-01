-- Bag Value: what your bags and bank are worth, at a vendor and at the auction
-- house's last known prices, on a thin strip under the bag and bank windows.
--
-- Works with any bag window. The items are read here (C_Container), so no
-- bag addon's code is used; only the window's place on screen is followed,
-- found by its global name:
--   EllesmereUI Bags  EUI_MainBagFrame / EUI_BankFrame (all rights reserved:
--                     only the frames' names and places are read)
--   ElvUI             ElvUI_ContainerFrame / ElvUI_BankContainerFrame
--   Blizzard          ContainerFrameCombinedBags, else the backpack
--                     (ContainerFrame1) / BankFrame
-- The first shown one in that order wins. The strip is a part of the bag
-- window's look, not a popup (so no Kit.Card): our own frame under
-- UIParent, laid by screen coordinates on a ticker while a window shows, at
-- the window's scale and strata: never anchored to the bag frames, which hold
-- the game's item buttons. Below the window when there's room, else above it.
--
-- Vendor: GetItemInfo's sell price x the stack, nothing for hasNoValue.
-- Auction: Auctionator's last price (ARLE.Bridge.Auctionator, by link then
-- itemID; Auctionator is all rights reserved: only its API.v1), never for a
-- bound item; items without one count as nothing there (the tooltip says how
-- many). "Best" = per stack the higher of the two: what selling it the better
-- way would bring.
--
-- The bank can only be read while it's open, so its contents are kept: this
-- character's in char.bank, the warband bank's for every character in
-- shared.warband. They're priced again with today's prices whenever shown, and
-- the tooltip says when they were last seen.
local ADDON = ...
local ARLE = _G.ARLExtensions
if not ARLE then
  return
end
local Lib = ARLE.Lib
local Items = Lib.Items
local AH = ARLE.Bridge.Auctionator
local Kit = ARLE.UI.Kit
local Skin = ARLE.Skin

local STRIP_H = 20 -- px (in the window's scale)
local GAP = 2 -- px between the window and the strip
local FOLLOW = 0.2 -- s between place checks while a window shows
local REPRICE = 0.5 -- s: one pricing for a burst of bag or item-data events
local TOP_N = 8 -- items in the tooltip's "most valuable" list
local BANK_TABS = 9 -- CharacterBankTab_1.._9 / AccountBankTab_1.._9 looked for

local HOSTS = {
  bags = {
    { name = "EUI_MainBagFrame", ui = "EllesmereUI" },
    { name = "ElvUI_ContainerFrame", ui = "ElvUI" },
    { name = "ContainerFrameCombinedBags", ui = "Blizzard" },
    { name = "ContainerFrame1", ui = "Blizzard" },
  },
  bank = {
    { name = "EUI_BankFrame", ui = "EllesmereUI" },
    { name = "ElvUI_BankContainerFrame", ui = "ElvUI" },
    { name = "BankFrame", ui = "Blizzard" },
  },
}

local showValues = {
  { value = "both", label = "Vendor and auction" },
  { value = "vendor", label = "Vendor only" },
  { value = "auction", label = "Auction only" },
  { value = "best", label = "Best of the two" },
}

local F = {
  id = "BagValue",
  addon = ADDON,
  title = "Bag Value",
  group = "QualityOfLife",
  command = "worth",
  commandHelp = "what your bags and bank are worth, at a vendor and at the auction house",
  description = "A line under your bags and your bank with what they hold is worth: sold to a vendor, and at the "
    .. "auction house's last known prices (from Auctionator). Works with EllesmereUI's, ElvUI's and the game's own "
    .. "bags. Hover it for the bank, the warband bank and the most valuable items.",
  options = {
    { type = "info", text = function(def) return def:GetStatus() end },
    { key = "bags", type = "boolean", label = "Show it under the bags", default = true, cmd = "bags" },
    { key = "bank", type = "boolean", label = "Show it under the bank", default = true, cmd = "bank" },
    { key = "show", type = "select", label = "Which values", values = showValues, default = "both", cmd = "show" },
    { key = "bankInBags", type = "boolean", label = "The bags' line adds your bank (as last seen)", default = false,
      cmd = "total" },
  },
}

local strips = {} -- which ("bags" / "bank") -> our strip frame
local values = {} -- which -> the last pricing (Value())
local bankOpen = false
local warnedNoAH = false

-------------------------------------------------------------------------------
-- Reading the containers
-------------------------------------------------------------------------------

local function TabIDs(prefix)
  local ids = {}
  local E = Enum and Enum.BagIndex
  for i = 1, BANK_TABS do
    local id = E and E[prefix .. i]
    if id then
      ids[#ids + 1] = id
    end
  end
  return ids
end

-- The bag IDs of "bags", "bank" or "warband".
local function BagIDs(which)
  if which == "bags" then
    local ids = {}
    for bag = 0, Items.LastBag() do
      ids[#ids + 1] = bag
    end
    return ids
  elseif which == "warband" then
    return TabIDs("AccountBankTab_")
  end
  local ids = TabIDs("CharacterBankTab_")
  if #ids == 0 then
    -- (an older client: the bank's own slots, then its bags after the carried ones)
    local E = Enum and Enum.BagIndex
    ids[1] = (E and E.Bank) or _G.BANK_CONTAINER or -1
    local first = (_G.NUM_BAG_SLOTS or 4) + 1
    for bag = first, first + (_G.NUM_BANKBAGSLOTS or 7) - 1 do
      ids[#ids + 1] = bag
    end
  end
  return ids
end

-- Every stack, merged by link: { { id, n, link, bound, novalue } }.
local function Read(which)
  local out, byKey = {}, {}
  if not (C_Container and C_Container.GetContainerNumSlots and C_Container.GetContainerItemInfo) then
    return out
  end
  for _, bag in ipairs(BagIDs(which)) do
    local slots = (Lib.Call(C_Container.GetContainerNumSlots, bag)) or 0
    for slot = 1, slots do
      local info = Lib.Call(C_Container.GetContainerItemInfo, bag, slot)
      if Lib.Readable(info) then
        local id = Lib.Plain(info.itemID)
        if id then
          local link = Lib.Str(Lib.Plain(info.hyperlink))
          local bound = Lib.Plain(info.isBound) == true
          local key = (link or id) .. (bound and "#b" or "")
          local s = byKey[key]
          if not s then
            s = { id = id, n = 0, link = link, bound = bound, novalue = Lib.Plain(info.hasNoValue) == true }
            byKey[key] = s
            out[#out + 1] = s
          end
          s.n = s.n + (Lib.Plain(info.stackCount) or 1)
        end
      end
    end
  end
  return out
end

-------------------------------------------------------------------------------
-- Pricing
-------------------------------------------------------------------------------

-- { vendor, auction, best, stacks, noPrice (sellable without an auction price), pending (item data not loaded),
--   top = { { s, vendor, auction, best } } }
local function Value(stacks)
  local v = { vendor = 0, auction = 0, best = 0, stacks = #stacks, noPrice = 0, pending = 0, top = {} }
  local all = {}
  for _, s in ipairs(stacks) do
    local sell = select(11, Items.GetInfo(s.link or s.id))
    sell = Lib.Plain(sell)
    if sell == nil then
      v.pending = v.pending + 1
      Items.Name(s.id) -- (asks the server; GET_ITEM_INFO_RECEIVED prices it again)
    end
    local vendor = (not s.novalue and sell or 0) * s.n
    local auction = 0
    if not s.bound then
      local each = AH.Price(s.id, s.link)
      if each then
        auction = each * s.n
      else
        v.noPrice = v.noPrice + 1
      end
    end
    local best = math.max(vendor, auction)
    v.vendor, v.auction, v.best = v.vendor + vendor, v.auction + auction, v.best + best
    if best > 0 then
      all[#all + 1] = { s = s, vendor = vendor, auction = auction, best = best }
    end
  end
  table.sort(all, function(a, b)
    return a.best > b.best
  end)
  for i = 1, math.min(TOP_N, #all) do
    v.top[i] = all[i]
  end
  return v
end

local function Add(a, b)
  if not (a and b) then
    return a or b
  end
  return { vendor = a.vendor + b.vendor, auction = a.auction + b.auction, best = a.best + b.best,
    stacks = a.stacks + b.stacks, noPrice = a.noPrice + b.noPrice, pending = a.pending + b.pending, top = a.top }
end

-- The bank's stacks: read while it's open (and kept), else as last seen.
local function BankStacks()
  local kept = F.char.bank
  return kept and kept.stacks or nil, kept and kept.at
end

local function WarbandStacks()
  local kept = F.shared.warband
  return kept and kept.stacks or nil, kept and kept.at
end

local function Keep()
  if not bankOpen then
    return
  end
  F.char.bank = { at = time(), stacks = Read("bank") }
  local warband = Read("warband")
  if #warband > 0 then
    F.shared.warband = { at = time(), stacks = warband, by = ARLE:MyName() }
  end
  F:Debug("bank kept: %d stacks, warband %d", #F.char.bank.stacks, #warband)
end

-------------------------------------------------------------------------------
-- The strip
-------------------------------------------------------------------------------

local function Money(c)
  return Lib.FormatMoney(c or 0)
end

local function Line(v)
  if not v then
    return "|cff999999not seen yet: open your bank once|r"
  end
  local show = F.db.show or "both"
  local vendor = "|cffccccccVendor|r " .. Money(v.vendor)
  local auction = "|cffccccccAH|r " .. Money(v.auction)
  if show == "vendor" then
    return vendor
  elseif show == "auction" then
    return auction
  elseif show == "best" then
    return "|cffccccccWorth|r " .. Money(v.best)
  end
  return vendor .. "   " .. auction
end

local function Age(at)
  return at and Lib.FormatDuration(time() - at) .. " ago" or "never"
end

local function TipBlock(title, v, at)
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine(title .. (at and ("  |cff999999(seen " .. Age(at) .. ")|r") or ""), 1, 0.82, 0)
  if not v then
    GameTooltip:AddLine("Not seen yet: open it once.", 0.6, 0.6, 0.6)
    return
  end
  GameTooltip:AddDoubleLine("Vendor", Money(v.vendor), 0.8, 0.8, 0.8, 1, 1, 1)
  GameTooltip:AddDoubleLine("Auction house", Money(v.auction), 0.8, 0.8, 0.8, 1, 1, 1)
  GameTooltip:AddDoubleLine("Best of the two", Money(v.best), 0.8, 0.8, 0.8, 1, 1, 1)
end

local function Tooltip(owner, which)
  local bags = Value(Read("bags"))
  local bankStacks, bankAt = BankStacks()
  local bank = bankOpen and Value(Read("bank")) or (bankStacks and Value(bankStacks))
  local warStacks, warAt = WarbandStacks()
  local warband = warStacks and Value(warStacks)
  GameTooltip:SetOwner(owner, "ANCHOR_NONE")
  GameTooltip:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -2)
  GameTooltip:SetText("What your items are worth", 1, 1, 1)
  TipBlock("Bags", bags)
  TipBlock("Bank", bank, not bankOpen and bankAt or nil)
  if warband then
    TipBlock("Warband bank", warband, not bankOpen and warAt or nil)
  end
  local all = Add(Add(bags, bank), warband)
  GameTooltip:AddLine(" ")
  GameTooltip:AddDoubleLine("All of it, best of the two", Money(all.best), 1, 0.82, 0, 1, 1, 1)
  local v = which == "bank" and bank or bags
  if v and #v.top > 0 then
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Most valuable here", 1, 0.82, 0)
    for _, t in ipairs(v.top) do
      local how = t.auction >= t.vendor and t.auction > 0 and "AH" or "vendor"
      GameTooltip:AddDoubleLine(("%s x%d"):format(t.s.link or Items.Link(t.s.id), t.s.n),
        Money(t.best) .. " |cff999999" .. how .. "|r", 1, 1, 1, 1, 1, 1)
    end
  end
  if v and v.noPrice > 0 then
    GameTooltip:AddLine(" ")
    local one = v.noPrice == 1
    GameTooltip:AddLine(("%s here %s no auction price: scan with Auctionator to count %s."):format(
      Lib.Plural(v.noPrice, "sellable item"), one and "has" or "have", one and "it" or "them"), 0.6, 0.6, 0.6, true)
  end
  if not AH.API() then
    GameTooltip:AddLine("Auctionator isn't loaded: no auction prices.", 1, 0.4, 0.4, true)
  end
  GameTooltip:AddLine("Bound items count at vendor price only.", 0.6, 0.6, 0.6, true)
  GameTooltip:Show()
end

local function MakeStrip(which)
  local f = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
  f:SetHeight(STRIP_H)
  f:EnableMouse(true)
  f:Hide()
  Skin:Panel(f)
  f.icon = f:CreateTexture(nil, "ARTWORK")
  f.icon:SetSize(14, 14)
  f.icon:SetPoint("LEFT", 6, 0)
  f.icon:SetTexture("Interface\\MoneyFrame\\UI-GoldIcon")
  f.text = Kit.Text(f, "GameFontHighlightSmall")
  f.text:SetPoint("LEFT", f.icon, "RIGHT", 4, 0)
  f.text:SetPoint("RIGHT", -6, 0)
  f.text:SetWordWrap(false)
  F:Script(f, "OnEnter", function(self)
    Tooltip(self, which)
  end)
  F:Script(f, "OnLeave", GameTooltip_Hide)
  strips[which] = f
  return f
end

-- The shown window for "bags" / "bank", or nil.
local function Host(which)
  for _, h in ipairs(HOSTS[which]) do
    local frame = rawget(_G, h.name)
    if type(frame) == "table" and frame.IsVisible and frame:IsVisible() and frame:GetLeft() then
      return frame, h.ui
    end
  end
end

-- Lays the strip under (or over) the window by screen coordinates, at its scale.
local function Place(f, host)
  local hs, us = host:GetEffectiveScale(), UIParent:GetEffectiveScale()
  local scale = hs / us
  local left, bottom, top = host:GetLeft(), host:GetBottom(), host:GetTop()
  if not (left and bottom and top) then
    return false
  end
  f:SetScale(scale)
  f:SetFrameStrata(host:GetFrameStrata())
  f:SetFrameLevel(math.min(host:GetFrameLevel() + 10, 9000))
  f:SetWidth(host:GetWidth())
  f:ClearAllPoints()
  -- (the host's coordinates are in its own scale; ours too, since we share it)
  local screenH = UIParent:GetHeight() / scale
  if bottom - GAP - STRIP_H >= 0 then
    f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, bottom - GAP)
  elseif top + GAP + STRIP_H <= screenH then
    f:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", left, top + GAP)
  else
    f:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", left, bottom + GAP) -- (inside its foot, no room around)
  end
  return true
end

local function Paint(which)
  local f = strips[which]
  if not (f and f:IsShown()) then
    return
  end
  local v
  if which == "bags" then
    v = Value(Read("bags"))
    if F.db.bankInBags then
      local stacks = BankStacks()
      v = Add(v, bankOpen and Value(Read("bank")) or (stacks and Value(stacks)))
    end
  else
    local stacks = BankStacks()
    v = bankOpen and Value(Read("bank")) or (stacks and Value(stacks))
  end
  values[which] = v
  f.text:SetText(Line(v))
  if v and v.pending > 0 then
    F:Debug("%s: %d items still loading", which, v.pending)
  end
end

local function Reprice()
  F:Debounce("price", REPRICE, function()
    Keep()
    Paint("bags")
    Paint("bank")
  end)
end

-- Every FOLLOW s: shows, places or hides each strip after its window.
local function Follow()
  for which in pairs(HOSTS) do
    local host, ui = nil, nil
    if F.db[which] ~= false then
      host, ui = Host(which)
    end
    local f = strips[which]
    if host then
      f = f or MakeStrip(which)
      if Place(f, host) then
        if not f:IsShown() then
          f:Show()
          F:Debug("%s line on %s's window (%s)", which, ui, host:GetName() or "?")
          Paint(which)
        end
      end
    elseif f and f:IsShown() then
      f:Hide()
      if GameTooltip:GetOwner() == f then
        GameTooltip:Hide()
      end
    end
  end
end

-------------------------------------------------------------------------------
-- The feature
-------------------------------------------------------------------------------

function F:OnEnable()
  bankOpen = false
  wipe(values)
  self:On("BAG_UPDATE_DELAYED", Reprice)
  self:On("GET_ITEM_INFO_RECEIVED", Reprice)
  self:On("PLAYERBANKSLOTS_CHANGED", Reprice)
  self:On("PLAYER_ACCOUNT_BANK_TAB_SLOTS_CHANGED", Reprice)
  self:On("BANKFRAME_OPENED", function()
    bankOpen = true
    Reprice()
  end)
  self:On("BANKFRAME_CLOSED", function()
    Keep()
    bankOpen = false
    Reprice()
  end)
  -- (the game's bank on modern clients opens through the player interaction manager)
  self:On("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(_, _, kind)
    local T = Enum and Enum.PlayerInteractionType
    if T and (kind == T.Banker or kind == T.AccountBanker) then
      bankOpen = true
      Reprice()
    end
  end)
  self:On("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", function(_, _, kind)
    local T = Enum and Enum.PlayerInteractionType
    if T and (kind == T.Banker or kind == T.AccountBanker) then
      Keep()
      bankOpen = false
      Reprice()
    end
  end)
  -- (Auctionator's done callback is once a session and has no unregister: it does nothing while this is off)
  if not F.ahHooked then
    F.ahHooked = AH.OnDBUpdate(function()
      if F._active then
        Reprice()
      end
    end)
  end
  if not AH.API() and not warnedNoAH then
    warnedNoAH = true
    self:Debug("Auctionator isn't loaded: vendor prices only")
  end
  self:Ticker(FOLLOW, Follow)
end

function F:OnDisable()
  for _, f in pairs(strips) do
    f:Hide()
  end
  bankOpen = false
end

function F:OnOptionChanged()
  Reprice()
end

function F:main()
  local bags = Value(Read("bags"))
  local bankStacks, bankAt = BankStacks()
  local bank = bankOpen and Value(Read("bank")) or (bankStacks and Value(bankStacks))
  local warStacks, warAt = WarbandStacks()
  local warband = warStacks and Value(warStacks)
  self:Print("what your items are worth (vendor / auction house / best of the two):")
  local function Say(label, v, at)
    if not v then
      print(("   %s: not seen yet, open it once"):format(label))
      return
    end
    print(("   %s: %s / %s / %s%s"):format(label, Money(v.vendor), Money(v.auction), Money(v.best),
      at and (" (seen " .. Age(at) .. ")") or ""))
  end
  Say("Bags", bags)
  Say("Bank", bank, not bankOpen and bankAt or nil)
  if warband then
    Say("Warband bank", warband, not bankOpen and warAt or nil)
  end
  local all = Add(Add(bags, bank), warband)
  print(("   All: %s best of the two"):format(Money(all.best)))
  if not AH.API() then
    print("   Auctionator isn't loaded: no auction prices.")
  end
end

function F:GetStatus()
  local where = {}
  for which in pairs(HOSTS) do
    local host, ui = Host(which)
    if host and F.db[which] ~= false then
      where[#where + 1] = which .. " on " .. ui .. "'s window"
    end
  end
  local kept = self.char.bank
  local bank = kept and ("bank seen " .. Age(kept.at)) or "bank not seen yet"
  local ah = AH.API() and "auction prices from Auctionator" or "no Auctionator: vendor prices only"
  return "Active · " .. (#where > 0 and table.concat(where, ", ") or "waiting for a bag window") .. " · " .. bank
    .. " · " .. ah
end

function F:ReportDetails()
  local out = {}
  for which, list in pairs(HOSTS) do
    local names = {}
    for _, h in ipairs(list) do
      local frame = rawget(_G, h.name)
      names[#names + 1] = h.name .. (type(frame) == "table" and (frame.IsVisible and frame:IsVisible() and " (shown)"
        or " (hidden)") or " (none)")
    end
    out[#out + 1] = which .. ": " .. table.concat(names, ", ")
  end
  local v = values.bags
  if v then
    out[#out + 1] = ("bags: %d stacks, vendor %s, auction %s, %d without an auction price, %d loading"):format(
      v.stacks, Money(v.vendor), Money(v.auction), v.noPrice, v.pending)
  end
  out[#out + 1] = ("bank tabs: %d, warband tabs: %d"):format(#BagIDs("bank"), #BagIDs("warband"))
  return out
end

ARLE:RegisterModule(F)
