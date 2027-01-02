-- Auction House: the feature's life (the pack's last file). What it does and
-- how is in Core/Init.lua; this file binds its data, turns it on and off,
-- says its status, and adds the value lines to item tooltips.
--
-- Data:
--   self.db      this character's settings (the options in Core/Init.lua; the
--                old entry's buyMargin carries over under the same key);
--   self.char    this character's: the view shown, goals, budgets, sorting,
--                the recipes read from its trade skill windows;
--   self.shared  every character's: prices (per realm and side), the price
--                history, quest counts learned in game, vendor prices seen at
--                merchants, hidden deals; the Upgrades view's characters
--                (gearChars), the gear from the last fast scan (gearOffers)
--                and its time (gearMeta).
--                All in SHARED_ONLY (Core/DB.lua).
-- The old Darkmoon feature's learned ticket counts and the old Snipes' hidden
-- items are copied over once.
local _, ns = ...
local ARLE = _G.ARLExtensions
if not ARLE then
  return
end
local F = ns.F

local SHARED = { -- the shared tables, by the name the code reads them under (ns.db.<name>)
  realms = "prices", history = "priceHistory", learned = "learned", vendor = "vendorPrices", hidden = "hiddenDeals",
  gearChars = "gearChars", gearOffers = "gearOffers", gearMeta = "gearMeta",
}

-- The old features' data (ids DarkmoonTickets and Snipes, account wide), copied once.
local function ImportOld(shared)
  if shared.importedOld then
    return
  end
  shared.importedOld = true
  local modules = ARLE.db and ARLE.db.modules
  local old = type(modules) == "table" and modules.DarkmoonTickets
  local n = 0
  if type(old) == "table" and type(old.learned) == "table" then
    for item, l in pairs(old.learned) do
      local quest = type(item) == "number" and ns.Darkmoon.QuestFor(item)
      if quest and type(l) == "table" and tonumber(l.qty) and tonumber(l.tickets) and not ns.db.learned[quest] then
        ns.db.learned[quest] = { items = { [item] = tonumber(l.qty) }, currency = { [ns.Darkmoon.TICKETS] =
          tonumber(l.tickets) }, at = 0 }
        n = n + 1
      end
    end
  end
  local snipes = type(modules) == "table" and modules.Snipes
  if type(snipes) == "table" and type(snipes.snipeHidden) == "table" then
    for id, on in pairs(snipes.snipeHidden) do
      if type(id) == "number" and on then
        ns.db.hidden[id] = true
      end
    end
  end
  F:Debug("imported %d learned Darkmoon counts from the old feature", n)
end

function F:OnBind()
  local view = {}
  for name, key in pairs(SHARED) do
    self.shared[key] = type(self.shared[key]) == "table" and self.shared[key] or {}
    view[name] = self.shared[key]
  end
  ns.db = view
  ns.char = ns.Merge(self.char, { view = "coins", sub = {}, goals = {}, budgets = {}, recipes = {}, sort = {},
    upAhead = 0 })
  ImportOld(self.shared)
end

-------------------------------------------------------------------------------
-- Item tooltips: the usual price, a Faire turn-in's gold per ticket (registered once a session; quiet while
-- the feature or its setting is off)
-------------------------------------------------------------------------------

local tooltipHooked = false

local function OnItemTooltip(tt, data)
  if not (F._active and ns.Get("tooltip")) or (tt ~= GameTooltip and tt ~= ItemRefTooltip) then
    return
  end
  local id = type(data) == "table" and ns.U.Plain(data.id)
  if type(id) ~= "number" then
    return
  end
  local line = ns.Darkmoon.TooltipLine(id)
  if line then
    tt:AddLine(line, 0.82, 0.42, 1)
  end
  local trend = ns.History.TooltipLine(id)
  if trend then
    tt:AddLine(trend, 0.9, 0.77, 0.35)
  end
end

local function HookTooltips()
  if tooltipHooked then
    return
  end
  local TDP = TooltipDataProcessor
  if TDP and TDP.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    tooltipHooked = true
    TDP.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt, data)
      ns.Call(OnItemTooltip, tt, data)
    end)
  end
end

-------------------------------------------------------------------------------
-- For Ready Warnings (ARLE_QoL): the materials its ready crafts are missing,
-- bought through the buy plan window. `missing` = { [itemID] = quantity }.
-------------------------------------------------------------------------------

-- What to buy here ({ itemID, ... }) and what a vendor sells.
local function SplitMissing(missing)
  local buy, vendor = {}, {}
  for id in pairs(missing) do
    local list = ns.Costs.Vendor(id) and vendor or buy
    list[#list + 1] = id
  end
  return buy, vendor
end

-- "search" (prices over an hour old: BuyMaterials searches them), "buy", "buying" (the buy list isn't done),
-- "vendor" (nothing to buy here), or nil (the auction house is closed, or its tab isn't made yet).
function F:MaterialsState(missing)
  if not (AuctionHouseFrame and AuctionHouseFrame:IsShown() and ns.Tab.mode) then
    return nil
  elseif ns.Buyer.Active() then
    return "buying"
  end
  local buy = SplitMissing(missing)
  if #buy == 0 then
    return "vendor"
  end
  return #ns.Prices.Stale(buy) > 0 and "search" or "buy"
end

-- One step: an Auctionator search for the ones with old prices, else the buy plan. onBought(itemID, qty) is told
-- of each purchase.
function F:BuyMaterials(missing, onBought)
  local state = self:MaterialsState(missing)
  if not state then
    self:Print("open the auction house first.")
    return
  elseif state == "buying" then
    self:Print("the buy plan window still has things to buy: finish it or press Stop, then try again.")
    return
  end
  local P = ns.Prices
  local buy, vendor = SplitMissing(missing)
  if state == "search" then
    if not P.Search(P.Stale(buy)) then
      self:Print("couldn't search for the materials yet: try again in a moment.")
    end
    return
  end
  local wants, unlisted, at = {}, {}, {}
  for _, id in ipairs(buy) do
    local _, _, unit = P.Cost(id, missing[id])
    if unit then
      wants[id] = { qty = missing[id], unit = unit, onBought = function(qty)
        onBought(id, qty)
      end }
    else
      unlisted[#unlisted + 1] = ns.U.ItemName(id)
    end
  end
  for _, id in ipairs(vendor) do
    at[#at + 1] = missing[id] .. "x " .. ns.U.ItemName(id)
  end
  if #at > 0 then
    self:Print("a vendor sells " .. table.concat(at, ", ") .. ": not bought here.")
  end
  if #unlisted > 0 then
    self:Print("nobody is selling " .. table.concat(unlisted, ", ") .. " right now.")
  end
  if next(wants) and not ns.Buyer.Load("Ready Warnings", wants) then
    self:Print("a purchase is still being answered: try again in a moment.")
  end
end

-------------------------------------------------------------------------------
-- On and off
-------------------------------------------------------------------------------

function F:OnEnable()
  ns.ResetTimers() -- (timers from the last time it was on were dropped)
  ns.ListenAll()
  HookTooltips()
  ns.Fire("LOGIN") -- (a new day folded into the price history; Auctionator's update callback, once)
  ns.Tab.SetActive(true)
  -- /arl dmf, as before the port: where and when the Faire is (also /arl ah dmf); /arl upgrades, the Upgrades
  -- view's window (also /arl ah upgrades)
  local TOP = { dmf = "where and when the Darkmoon Faire is",
    upgrades = "gear upgrades on the auction house for you or your characters (Forever Leveling BiS's numbers)" }
  for _, c in ipairs(self.commands) do
    if TOP[c.name] then
      self:Command({ name = c.name, help = TOP[c.name], fn = function(rest)
        c.run(self, rest)
      end })
    end
  end
end

function F:OnDisable()
  ns.Buyer.Clear() -- (cancels a quote waiting for its confirm; nothing bought is undone)
  ns.Prices.Stop()
  ns.Prices.ForgetSession()
  ns.Scan.Stop()
  ns.Tab.SetActive(false)
  ns.ResetTimers()
end

function F:OnOptionChanged(key)
  ns.Fire("SETTING", key)
end

function F:GetStatus()
  local what, done, total = ns.Scan.Progress()
  if what then
    return ("Active · Auctionator's scan: %s %s"):format(what, total > 0 and (done .. " / " .. total) or "")
  end
  if ns.Buyer.Active() then
    return "Active · buying: " .. (ns.Buyer.Note() or "press Buy next")
  end
  local age = ns.Prices.FullAge()
  local scan = age and ("last full scan %s ago"):format(ns.U.Ago(age)) or "no full scan yet"
  if not ns.Tab.mode then
    return ("Active · %s · the ARL tab appears when you open the auction house"):format(scan)
  end
  return "Active · " .. scan
end

function F:ReportDetails()
  local s, h = ns.Prices.Store(), ns.History.Store()
  local prices, history, learned = 0, 0, 0
  for _ in pairs(s.t) do
    prices = prices + 1
  end
  for _ in pairs(h.l) do
    history = history + 1
  end
  for _ in pairs(ns.db.learned) do
    learned = learned + 1
  end
  local lines = {
    ("Reads: %s · tab: %s"):format(ns.Bridges.Status(), ns.Tab.mode or "not made yet"),
    ("Prices: %d for %q, last full scan %s, last read %s · Auctionator's scan: %s"):format(prices, s.key or "?",
      s.full > 0 and (ns.U.Ago(time() - s.full) .. " ago") or "never",
      s.at > 0 and (ns.U.Ago(time() - s.at) .. " ago") or "never",
      ns.Scan.NeedsFast() and "default" or (ns.Bridges.Auctionator.FastScan() and "fast" or "unknown")),
    ("History: %d items · learned quests: %d · hidden deals: %d"):format(history, learned,
      (function()
        local k = 0
        for _ in pairs(ns.db.hidden) do
          k = k + 1
        end
        return k
      end)()),
  }
  local flb = ns.Gear.FLB()
  local chars = 0
  for _ in pairs(ns.db.gearChars) do
    chars = chars + 1
  end
  local at = ns.Scan.At()
  lines[#lines + 1] = ("Upgrades: Forever Leveling BiS %s · %d characters · %d pieces of gear, scanned %s"):format(
    flb and ("API v" .. tostring(flb.version)) or "missing", chars, ns.Scan.Count(),
    at > 0 and (ns.U.Ago(time() - at) .. " ago") or "never")
  local buy = ns.Buyer.Lines()
  if #buy > 0 then
    local spent, left, done = ns.Buyer.Totals()
    lines[#lines + 1] = ("Buy list (%s): %d / %d done, spent %d, at most %d left · %s"):format(
      tostring(ns.Buyer.From()), done, #buy, spent, left, tostring(ns.Buyer.Note() or "-"))
  end
  return lines
end

ARLE:RegisterModule(F)
