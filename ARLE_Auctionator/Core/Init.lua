-- Auction House: the ARL tab on the auction house. Reputations (the Darkmoon
-- Faire, your supply camp), currencies (Prize Tickets, Merchant's Favor),
-- professions (craft profits, recipes worth buying, gathering), deals
-- (auctions under the vendor price, or well under their usual price) and a
-- price history with charts; one shopping list bought with Buy next.
--
-- Ported in 0.27.0 from aredpanda's standalone auction house addon (MIT, the
-- same authors), the user's request: it replaces the pack's old Darkmoon,
-- Logistics, Snipes and buy list features. The standalone's code runs here
-- almost unchanged, through this file: its helpers (ns.On, ns.After,
-- ns.Debounce, ns.Pump, ns.Call, ns.Command, ns.Get / ns.Set, ns.db, ns.char)
-- are thin layers over ARL's feature API, so everything goes through the
-- feature (events while it's on, timers dropped when it goes off, errors
-- recorded under it, settings in /arl, data in self.db / self.char /
-- self.shared). The feature itself (OnBind, OnEnable, OnDisable, status) is
-- AuctionHouse.lua, the pack's last file.
--
-- Auctionator is a hard dependency (the user's choice 2026-12-19): every scan
-- is Auctionator's (Core/Scan.lua presses its Full Scan button; ARL reads what
-- comes back), its prices fill in what ARL hasn't read, and its LibAHTab holds
-- the ARL tab. ARL's own searches are only the live ones before buying (Buy
-- next) and Deals' Check.
--
-- Public surfaces only: Blizzard's C_AuctionHouse API and events; Auctionator
-- (all rights reserved) through ARLE.Bridge.Auctionator (API v1, its Full Scan
-- button, its scan-mode setting read only) and the LibAHTab library it ships
-- for other addons' tabs; ItemTree (all rights reserved) and QuestieDB read at
-- run time through their public functions.
local ADDON, ns = ...
local ARLE = _G.ARLExtensions
if not ARLE then
  return
end
local Lib = ARLE.Lib

local GOLD_VALUES = { -- (the deals' smallest profit is a box in the tab; these are for /arl ah)
  { value = 1000, label = "10 silver" },
  { value = 5000, label = "50 silver" },
  { value = 10000, label = "1 gold" },
  { value = 50000, label = "5 gold" },
  { value = 200000, label = "20 gold" },
}

local function Values(list, fmt)
  local out = {}
  for _, v in ipairs(list) do
    out[#out + 1] = { value = v, label = fmt:format(v) }
  end
  return out
end

local F = {
  id = "AuctionHouse", -- (the old entry's id: its switch and buy margin carry over)
  addon = ADDON,
  title = "Auction House",
  group = "Auctionator",
  extends = "Auctionator",
  command = "ah",
  commandHelp = "the ARL tab on the auction house: reputations, currencies, professions, deals, upgrades",
  mainHelp = "status and settings",
  commands = {},
  description = "The ARL tab on the auction house. Currencies: Prize Tickets and Merchant's Favor, both ways. "
    .. "Deals: auctions under the vendor price, or well under their usual price, checked live before you buy, and "
    .. "every scanned item's price history. Scans are Auctionator's: ARL reads them. Professions: what your crafts earn, recipes worth buying, gathering. "
    .. "Reputations: the cheapest Darkmoon Faire and supply camp reputation, with a plan and its hand-in order. "
    .. "Upgrades: the cheapest gear upgrades for you or any of your characters, scored by Forever Leveling BiS, "
    .. "with a budget plan bought with Buy next.",
  pages = {
    { key = "costs", label = "Costs", notes = "What a plan counts as free, and which crafts it prices." },
    { key = "prices", label = "Prices", notes = "Where prices come from, the auction house's cut, the buy list." },
    { key = "deals", label = "Deals", notes = "When an auction well under its usual price counts as a resale deal." },
    { key = "upgrades", label = "Upgrades", notes = "Gear upgrades: what's suggested and how it's ranked. The stat "
      .. "weights are Forever Leveling BiS's: change them there." },
  },
  options = {
    { type = "info", text = function(def) return def:GetStatus() end },
    { key = "useBags", type = "boolean", page = "costs", label = "Count what I hold as free", default = true,
      tooltip = "Items, writs and crates in your bags cover a plan first, each copy once." },
    { key = "includeBank", type = "boolean", page = "costs", label = "... my bank too", default = true },
    { key = "craftKnown", type = "boolean", page = "costs", label = "Price crafts I know", default = true,
      tooltip = "An item you can craft costs its materials when that is cheaper than buying it." },
    { key = "craftAny", type = "boolean", page = "costs", label = "Price crafts I don't know", default = false,
      tooltip = "As if someone crafted it for you from materials you buy." },
    { key = "craftDepth", type = "select", page = "costs", label = "Craft steps looked into", default = 3,
      values = Values({ 1, 2, 3 }, "%d") },
    { key = "hideUnlisted", type = "boolean", page = "costs", label = "Hide what nobody sells", default = true },
    { key = "ignoreLevel", type = "boolean", page = "costs", label = "Plan Faire turn-ins above my level",
      default = false, tooltip = "Tiers need levels 1, 10, 20, 30, 40." },
    { key = "staleHours", type = "select", page = "prices", label = "An ARL price is used before Auctionator's for",
      default = 12, values = Values({ 1, 6, 12, 24 }, "%d hours"), tooltip = "After that, Auctionator's last price "
      .. "is used. Buying always asks for prices from the last hour." },
    { key = "ahCut", type = "select", page = "prices", label = "The auction house's cut", default = 5,
      values = Values({ 5, 15 }, "%d%%") },
    { key = "buyMargin", type = "select", page = "prices", cmd = "margin",
      label = "Buy next pays at most this much over the plan's price", default = 10, values = {
        { value = 0, label = "Not a copper more than planned" },
        { value = 5, label = "Up to 5% more" },
        { value = 10, label = "Up to 10% more" },
        { value = 25, label = "Up to 25% more" },
        { value = 50, label = "Up to 50% more" },
      } },
    { key = "tooltip", type = "boolean", page = "prices", label = "Value lines on item tooltips", default = true,
      tooltip = "The usual price and today's against it; Faire turn-ins: gold per ticket." },
    { type = "button", page = "prices", label = "Forget prices and price history", confirm = "Click again to forget",
      nocmd = true, desc = "this realm and side's (Auctionator's stay)", run = function()
        ns.Prices.Forget()
        ns.History.Forget()
        ns.Fire("PRICES")
      end },
    { key = "dealMinProfit", type = "select", page = "deals", label = "A deal earns at least", default = 5000,
      values = GOLD_VALUES, tooltip = "Also the box in the Deals view." },
    { key = "dealDiscount", type = "select", page = "deals", label = "Resale: under its usual price by",
      default = 30, values = Values({ 20, 30, 40, 50 }, "%d%%") },
    { key = "dealSafety", type = "select", page = "deals", label = "Resale: still earns, after the cut",
      default = 15, values = Values({ 10, 15, 25, 40 }, "%d%%") },
    { type = "info", page = "upgrades", text = function()
      if not (ns.Gear and ns.Gear.FLB()) then
        return "|cffff8080Upgrades need Forever Leveling BiS (version with spec lines): it decides how big an "
          .. "upgrade is.|r"
      end
      return "Upgrades are scored with Forever Leveling BiS's stat weights for your spec lines, the same numbers as "
        .. "its tooltips. To fine-tune them, change the weights in Forever Leveling BiS."
    end },
    { type = "button", page = "upgrades", label = "Open Forever Leveling BiS's settings", nocmd = true,
      desc = "where its stat weights and spec lines are changed", run = function()
        if not ns.Gear.OpenFLB() then
          ns.Print("Forever Leveling BiS isn't loaded.")
        end
      end },
    { key = "upMinGain", type = "select", page = "upgrades", label = "Smallest upgrade to show", default = 2,
      values = Values({ 0, 1, 2, 5, 10 }, "%d%%"), tooltip = "Also the box in the Upgrades view. An empty slot "
      .. "always shows." },
    { key = "upRich", type = "boolean", page = "upgrades", label = "Rank by the biggest upgrade",
      default = false, tooltip = "Off: the most upgrade per gold first. Your max price is a ceiling either way." },
    { key = "upVendorBack", type = "boolean", page = "upgrades", label = "Count what a vendor pays back",
      default = false, tooltip = "Per gold, an item costs its price minus what a vendor pays for it later." },
    { key = "upStrictArmor", type = "boolean", page = "upgrades", label = "Only my class's best armor type",
      default = true, tooltip = "Plate for a level 40+ warrior or paladin, mail for a level 40+ hunter or shaman. "
      .. "Cloaks, rings, necks and trinkets are always shown." },
  },
}
ns.F, ns.ARLE, ns.Lib = F, ARLE, Lib
ns.name = ADDON
ns.title = "ARL"
ns.version = ARLE.version or "?"

-------------------------------------------------------------------------------
-- Settings: this character's (self.db), defaults from the options above
-------------------------------------------------------------------------------

ns.DEFAULTS = { upMaxPrice = 0 } -- (set in the Upgrades view only)
for _, opt in ipairs(F.options) do
  if opt.key then
    ns.DEFAULTS[opt.key] = opt.default
  end
end

function ns.Get(key)
  local v = F.db and F.db[key]
  if v == nil then
    return ns.DEFAULTS[key]
  end
  return v
end

-- Saves a setting changed in the tab (the Deals view's smallest profit, a goal) and tells whoever listens.
function ns.Set(key, value)
  if F.db then
    F.db[key] = value
  end
  ns.Fire("SETTING", key)
end

-- Fills missing keys of `t` from `defaults` (one level; tables are copied).
local function Merge(t, defaults)
  for k, v in pairs(defaults) do
    if t[k] == nil then
      if type(v) == "table" then
        local c = {}
        Merge(c, v)
        t[k] = c
      else
        t[k] = v
      end
    end
  end
  return t
end
ns.Merge = Merge

-------------------------------------------------------------------------------
-- Errors: recorded under the feature (/arl errors, /arl report)
-------------------------------------------------------------------------------

local Call = ARLE.Debug.Call

local function Results(ok, ...)
  if ok then
    return ...
  end
end

-- Runs fn(...), returns its results; an error is recorded and gives nil.
function ns.Call(fn, ...)
  return Results(Call(F, fn, ...))
end

-------------------------------------------------------------------------------
-- Events: the files register at load (ns.On); the feature listens while on.
-------------------------------------------------------------------------------

local handlers = {} -- event -> { fn, ... } (copied on change: a handler may add or drop one mid-dispatch)

local function Dispatch(_, event, ...)
  local list = handlers[event]
  if not list then
    return
  end
  for i = 1, #list do
    ns.Call(list[i], event, ...)
  end
end

function ns.On(event, fn)
  local list = handlers[event] or {}
  for i = 1, #list do
    if list[i] == fn then
      return true
    end
  end
  local copy = { unpack(list) }
  copy[#copy + 1] = fn
  handlers[event] = copy
  if F._active then
    F:On(event, Dispatch)
  end
  return true
end

function ns.Off(event, fn)
  local old = handlers[event]
  if not old then
    return
  end
  local list = {}
  for i = 1, #old do
    if old[i] ~= fn then
      list[#list + 1] = old[i]
    end
  end
  handlers[event] = #list > 0 and list or nil
  if not handlers[event] and F._active then
    F:Off(event)
  end
end

-- (from OnEnable: every event a file listens to)
function ns.ListenAll()
  for event in pairs(handlers) do
    F:On(event, Dispatch)
  end
end

-------------------------------------------------------------------------------
-- Messages between the files (no game events)
-------------------------------------------------------------------------------

local listeners = {}

function ns.Listen(msg, fn)
  local list = listeners[msg] or {}
  listeners[msg] = list
  list[#list + 1] = fn
end

function ns.Fire(msg, ...)
  local list = listeners[msg]
  if list then
    for i = 1, #list do
      ns.Call(list[i], msg, ...)
    end
  end
end

-------------------------------------------------------------------------------
-- Timers: the feature's (dropped when it goes off)
-------------------------------------------------------------------------------

function ns.After(seconds, fn)
  F:After(seconds, function()
    fn()
  end)
end

-- fn once, `seconds` after the last call with this key. One timer per key at a time: a call while it waits only
-- moves its deadline (a scan's pages and item loads call these hundreds of times).
local pending = {} -- key -> { due = GetTime(), fn }
local function Due(key)
  local p = pending[key]
  if not p then
    return
  end
  local left = p.due - GetTime()
  if left > 0.01 then
    F:After(left, function()
      Due(key)
    end)
    return
  end
  pending[key] = nil
  p.fn()
end
function ns.Debounce(key, seconds, fn)
  local p = pending[key]
  if p then
    p.due, p.fn = GetTime() + seconds, fn
    return
  end
  pending[key] = { due = GetTime() + seconds, fn = fn }
  F:After(seconds, function()
    Due(key)
  end)
end

-- A ticker that runs `step` every `interval` seconds until it returns false (or Stop).
local pumps = {}
function ns.Pump(interval, step)
  local ticker
  local p = {}
  function p.Start()
    if ticker or not F._active then
      return
    end
    ticker = F:Ticker(interval, function()
      if ns.Call(step) == false then
        p.Stop()
      end
    end)
  end
  function p.Stop()
    if ticker then
      ticker.Cancel()
      ticker = nil
    end
  end
  function p.Running()
    return ticker ~= nil
  end
  function p.Reset() -- (the feature went off: its timers are gone)
    ticker = nil
  end
  pumps[#pumps + 1] = p
  return p
end

-- (from OnEnable / OnDisable)
function ns.ResetTimers()
  wipe(pending)
  for _, p in ipairs(pumps) do
    p.Reset()
  end
end

-------------------------------------------------------------------------------
-- Frames, chat, commands
-------------------------------------------------------------------------------

-- SetScript on our own frames, errors recorded under the feature.
function ns.Script(frame, script, fn)
  F:Script(frame, script, fn)
end

-- A script hook on someone else's frame (the game's tabs): runs only while the feature is on.
function ns.HookScript(frame, script, fn)
  F:HookScript(frame, script, fn)
end

function ns.Print(fmt, ...)
  local text = select("#", ...) > 0 and fmt:format(...) or fmt
  F:Print(text)
end

-- /arl ah <name> [args]
function ns.Command(name, help, run, args)
  F.commands[#F.commands + 1] = { name = name, args = args, help = help, run = function(_, rest)
    run(rest or "")
  end }
end

function ns.Trace(fmt, ...)
  F:Debug(fmt, ...)
end
