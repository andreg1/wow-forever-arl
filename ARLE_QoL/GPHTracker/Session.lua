-- GPH Tracker: how much gold a farming session or a dungeon run brings in,
-- and how much it cost, per hour.
--
-- Design (our own; ForeverSessionGold (no license) and the usual loot
-- appraisers were looked at for ideas only, none of their code is used):
--   * Income is counted where it happens, from the game's own lines, so an
--     item sold later isn't counted twice: coin from CHAT_MSG_MONEY (parsed
--     with the client's own YOU_LOOT_MONEY / LOOT_MONEY_SPLIT and GOLD_AMOUNT
--     / SILVER_AMOUNT / COPPER_AMOUNT strings, so any locale), items from
--     CHAT_MSG_LOOT's "You receive loot" lines (LOOT_ITEM_SELF /
--     LOOT_ITEM_SELF_MULTIPLE), quest gold from QUEST_TURNED_IN.
--   * An item is worth the higher of Auctionator's last price
--     (ARLE.Bridge.Auctionator; all rights reserved: only its API.v1) and the
--     vendor price, or as the player picks; bind-on-pickup and quest items
--     only at the vendor. The price is taken when it drops (fixed for the
--     session), or as soon as the client has the item's data.
--   * Consumables used (Consumable / Reagent / Projectile items) are seen as
--     their bag count going down while no vendor, bank, mail, trade, auction,
--     quest or profession window is open (and for 1.5 s after one closes), so
--     selling, mailing or banking them isn't "using". They cost the higher of
--     the auction price and what a vendor sells them for (as Auctionator
--     recorded at merchants: ARLE.Bridge.Auctionator.VendorPrice), else their
--     vendor price. Auctionator is required (the user's choice 2026-12-19).
--   * Repairs: the drop in GetRepairAllCost while a merchant is open, no more
--     than the money that went.
--   * Sessions are per character (char.session, char.history). Time runs on
--     the server clock, so a /reload keeps it; a client gone longer than
--     STALE pauses the session where its last heartbeat was. Optional: a new
--     session on entering a dungeon (or raid), stopped and saved after
--     LEAVE_GRACE outside it (a run back as a ghost or a reset doesn't end it),
--     and a pause while AFK.
-- Nothing is hooked; the widget (GPHTracker/UI.lua) is our own Kit.Card.
local ADDON, ns = ...
local ARLE = _G.ARLExtensions
if not ARLE then
  return
end
local Lib = ARLE.Lib
local Items = Lib.Items
local AH = ARLE.Bridge.Auctionator

local STALE = 120         -- s without a heartbeat: the client was closed, the session pauses there
local BEAT = 5            -- s between heartbeats
local LEAVE_GRACE = 300   -- s outside an auto-started session's instance before it's stopped
local EXCHANGE_GRACE = 1.5 -- s after a vendor / bank / mail window closes that bag drops still aren't "used"
local LOG_MAX = 300       -- lines in the current session's log
local HISTORY_MAX = 50    -- saved sessions per character
local KEEP_ITEMS = 40     -- items per list kept in a saved session (the most valuable)
local MIN_SAVE = 60       -- s: a shorter session with nothing in it isn't saved
local MIN_GPH = 60        -- s before a per-hour figure is shown
local AH_MAX = 100000 * 10000 -- copper: an auction price above 100,000g is a joke listing, not a price

-- Item classes counted as consumables: Consumable, Reagent, Projectile (ammo).
local CONSUMABLE_CLASS = { [0] = true, [5] = true, [6] = true }

local autoValues = {
  { value = "off", label = "No" },
  { value = "dungeons", label = "In dungeons" },
  { value = "instances", label = "In dungeons and raids" },
}
local whenValues = {
  { value = "action", label = "At the first kill or loot" },
  { value = "enter", label = "As soon as I enter" },
}
local groupValues = {
  { value = "full", label = "In a full group" },
  { value = "group", label = "In any group" },
  { value = "any", label = "Solo or in a group" },
}
local FULL_GROUP = 5 -- members a full party has (a raid counts from there too)

local function AutoOff(def)
  return (def.db.autoStart or "off") == "off"
end

local valueValues = {
  { value = "best", label = "The higher of auction and vendor" },
  { value = "auction", label = "Auction price, else vendor" },
  { value = "vendor", label = "Vendor price only" },
}

local F = {
  id = "GPHTracker",
  addon = ADDON,
  title = "GPH Tracker",
  group = "QualityOfLife",
  command = "gph",
  commandHelp = "a small widget with your gold per hour, session time and profit",
  mainHelp = "shows or hides the widget",
  description = "Counts what a session brings in, the coin you loot and every item at the higher of its auction "
    .. "and vendor price, minus the potions, food and ammo you use, and shows the profit and gold per hour on a "
    .. "small widget. Expand it for everything looted and used; past sessions are kept.",
  pages = {
    { key = "counting", label = "What counts" },
  },
  options = {
    { type = "info", text = function(def) return def:GetStatus() end },
    { type = "header", label = "Sessions" },
    { key = "autoStart", type = "select", label = "Start a session by itself", values = autoValues,
      default = "dungeons", cmd = "auto" },
    { key = "autoWhen", type = "select", label = "When it starts", values = whenValues, default = "action",
      cmd = "autowhen", disabled = AutoOff,
      tooltip = "At the first kill or loot: walking in to look around, or to reset the dungeon, starts nothing. "
        .. "As soon as I enter: the clock starts at the door." },
    { key = "autoGroup", type = "select", label = "Only when I'm", values = groupValues, default = "full",
      cmd = "autogroup", disabled = AutoOff,
      tooltip = "In a full group: five players (or a raid). Until the group fills, the next kill or loot checks "
        .. "again." },
    { key = "autoStop", type = "boolean", label = "Stop and save it once I've left (after 5 minutes outside)",
      default = true, cmd = "autostop", disabled = function(def) return (def.db.autoStart or "off") == "off" end,
      tooltip = "A run back as a ghost, or leaving to reset the dungeon, doesn't end it. Back inside the same "
        .. "dungeon within 5 minutes, it goes on." },
    { key = "pauseAfk", type = "boolean", label = "Pause while I'm away (AFK)", default = true, cmd = "afk" },
    { type = "header", label = "Widget" },
    { key = "fade", type = "boolean", label = "Fade its buttons until the mouse is over it", default = true },
    { key = "hideInCombat", type = "boolean", label = "Hide it in combat (back after)", default = false,
      cmd = "combat" },
    { key = "locked", type = "boolean", label = "Lock its position", default = false },
    { key = "scale", type = "range", label = "Size (%)", min = 70, max = 150, step = 5, default = 100 },
    { type = "button", label = "Show or hide the widget", nocmd = true, run = function(def) def:Toggle() end },
    ARLE.Options.Preset.ResetPosition(),
    { key = "valueBy", type = "select", label = "An item is worth", values = valueValues, default = "best",
      page = "counting", cmd = "value" },
    { key = "consumables", type = "boolean", label = "Count the consumables I use as spending", default = true,
      page = "counting", cmd = "used",
      tooltip = "Potions, food, elixirs, scrolls, ammo and reagents, when they leave your bags while no vendor, "
        .. "bank, mail, trade or auction window is open." },
    { key = "repairs", type = "boolean", label = "Count repairs as spending", default = true, page = "counting" },
    { key = "quest", type = "boolean", label = "Count gold from quest rewards", default = true, page = "counting" },
    { key = "bigLoot", type = "range", label = "Tell me in chat about loot worth at least (gold, 0 = never)",
      min = 0, max = 500, step = 5, default = 0, page = "counting", cmd = "big" },
  },
}

local G = {}
ns.GPH = G
G.F = F
G.MIN_GPH = MIN_GPH
G.LEAVE_GRACE = LEAVE_GRACE

local function Now()
  return Lib.Now()
end
G.Now = Now

-------------------------------------------------------------------------------
-- Money text
-------------------------------------------------------------------------------

-- "12g 03s", signed: "-4g 10s" red, "+12g" green with sign = true.
function G.Money(copper, sign)
  copper = math.floor((copper or 0) + 0.5)
  local text = Lib.FormatMoney(math.abs(copper))
  if copper < 0 then
    return "|cffff6060-|r" .. text
  elseif sign and copper > 0 then
    return "|cff60ff60+|r" .. text
  end
  return text
end

-- Short: "152g", "48s", "7c" (for the per-hour figure and tight rows).
function G.Short(copper)
  copper = math.floor((copper or 0) + 0.5)
  local a = math.abs(copper)
  local text
  if a >= 10000 then
    text = string.format("|cffffd100%dg|r", math.floor(a / 10000))
  elseif a >= 100 then
    text = math.floor(a / 100) .. "s"
  else
    text = a .. "c"
  end
  return copper < 0 and ("|cffff6060-|r" .. text) or text
end

function G.ProfitColor(copper)
  if (copper or 0) > 0 then
    return 0.45, 1, 0.45
  elseif (copper or 0) < 0 then
    return 1, 0.4, 0.4
  end
  return 0.8, 0.8, 0.8
end

-------------------------------------------------------------------------------
-- Prices
-------------------------------------------------------------------------------

local classCache = {}
local function ClassOf(id)
  local c = classCache[id]
  if c == nil then
    c = Items.GetInfoInstant and Lib.Plain(select(6, Items.GetInfoInstant(id))) or false
    classCache[id] = c
  end
  return c or nil
end

-- One item's worth in copper, by the "valueBy" setting: each, source
-- ("auction" / "vendor" / "buy"), or nil when the client hasn't the item's
-- data yet (it's asked for; GET_ITEM_INFO_RECEIVED tries again).
-- used = true: a consumable spent, which costs what a vendor sells it for.
function G.Price(id, link, used)
  if not (id and Items.GetInfo) then
    return nil
  end
  local name, _, _, _, _, _, _, _, _, _, sell, _, _, bindType = Items.GetInfo(link or id)
  if not Lib.Plain(name) then
    Items.Name(id) -- (asks the server)
    return nil
  end
  sell = Lib.Plain(sell) or 0
  bindType = Lib.Plain(bindType)
  local by = F.db.valueBy or "best"
  local vendor, vsrc = sell, "vendor"
  if used then
    local buy = AH.VendorPrice(id)
    if buy and buy > vendor then
      vendor, vsrc = buy, "buy"
    end
  end
  local ah
  if by ~= "vendor" and bindType ~= 1 and bindType ~= 4 then
    ah = AH.Price(id, link)
    ah = type(ah) == "number" and ah > 0 and ah or nil
    if ah and ah > AH_MAX then
      F:Debug("item %d: auction price %s ignored (a joke listing), vendor price used", id, G.Money(ah))
      ah = nil
    end
  end
  if by == "auction" and ah then
    return ah, "auction"
  elseif by == "best" and ah and ah > vendor then
    return ah, "auction"
  end
  return vendor, vsrc
end

-------------------------------------------------------------------------------
-- The session
-------------------------------------------------------------------------------

function G.Session()
  return F.char.session
end

function G.History()
  if type(F.char.history) ~= "table" then
    F.char.history = {}
  end
  return F.char.history
end

function G.Running()
  local s = F.char.session
  return s and s.state == "running" and s or nil
end

function G.Elapsed(s, now)
  if not s then
    return 0
  end
  local e = s.elapsed or 0
  if s.state == "running" and s.since then
    e = e + math.max(0, (now or Now()) - s.since)
  end
  return e
end

-- Where the player is, for a session's name.
local function Place()
  local inInstance = IsInInstance()
  if inInstance then
    local name = Lib.Str((GetInstanceInfo()))
    if name then
      return name
    end
  end
  return Lib.Str(Lib.Call(GetRealZoneText)) or Lib.Str(Lib.Call(GetZoneText)) or "Somewhere"
end

-- Totals: { loot, used, coin, quest, repairs, profit, elapsed, gph, pending }.
-- A saved session keeps its own (frozen when it was stopped).
function G.Totals(s, now)
  if not s then
    return nil
  end
  if s.totals then
    return s.totals
  end
  local t = { loot = 0, used = 0, coin = s.coin or 0, quest = s.quest or 0, repairs = s.repairs or 0, pending = 0 }
  for _, list in ipairs({ "loot", "used" }) do
    for _, e in pairs(s[list] or {}) do
      if not e.each then
        local each, src = G.Price(e.id, e.link, list == "used")
        if each then
          e.each, e.src = each, src
        end
      end
      if e.each then
        t[list] = t[list] + e.each * e.n
      else
        t.pending = t.pending + 1
      end
    end
  end
  t.profit = t.loot + t.coin + t.quest - t.used - t.repairs
  t.elapsed = G.Elapsed(s, now)
  t.gph = t.elapsed >= MIN_GPH and t.profit * 3600 / t.elapsed or nil
  return t
end

-- The UI repaints after a change (folded into one per frame).
function G.Changed()
  F:Debounce("changed", 0.1, function()
    if G.UI then
      G.UI.Refresh()
    end
  end)
end

local counts -- itemID -> count of consumables and usable items in the bags (see Bags)
local ReadCounts, Watched, Stamp

local function Fresh(spec)
  local now = Now()
  return {
    state = "running", started = now, since = now, elapsed = 0, beat = now,
    zone = spec and spec.zone or Place(), instance = spec and spec.instance or nil, auto = spec and spec.auto or nil,
    coin = 0, quest = 0, repairs = 0, loot = {}, used = {}, log = {},
    money0 = (Lib.Call(GetMoney)) or 0,
  }
end

local warnedManual
function G.New(spec)
  warnedManual = nil
  F.char.session = Fresh(spec)
  counts = ReadCounts()
  F:Debug("new session (%s%s)", F.char.session.zone, spec and spec.auto and ", automatic" or "")
  G.Changed()
  return F.char.session
end

function G.Pause(why)
  local s = G.Running()
  if not s then
    return
  end
  s.elapsed = G.Elapsed(s)
  s.since, s.state = nil, "paused"
  s.why = why
  F:Debug("paused (%s)", why or "by you")
  G.Changed()
end

function G.Resume()
  local s = F.char.session
  if not s or s.state ~= "paused" then
    return
  end
  local now = Now()
  s.since, s.state, s.beat, s.why = now, "running", now, nil
  counts = ReadCounts() -- (bags may have changed while paused: those aren't "used")
  F:Debug("resumed")
  G.Changed()
end

-- Start (a new session when there's none), Pause or Resume: the play button.
function G.Toggle()
  local s = F.char.session
  if not s then
    G.New()
  elseif s.state == "running" then
    G.Pause()
  else
    G.Resume()
  end
end

-- Keeps the n most valuable entries of a list (a saved session's).
local function Trim(list, n)
  local all = {}
  for _, e in pairs(list or {}) do
    all[#all + 1] = e
  end
  if #all <= n then
    return list
  end
  table.sort(all, function(a, b)
    return (a.each or 0) * a.n > (b.each or 0) * b.n
  end)
  local out = {}
  for i = 1, n do
    out[i] = all[i]
  end
  return out
end

-- Ends the session and saves it in the history (unless it's empty).
-- endAt: when it really ended (left the dungeon), else now. Returns the saved entry.
function G.Stop(why, endAt)
  local s = F.char.session
  if not s then
    return nil
  end
  local now = endAt or Now()
  s.elapsed = G.Elapsed(s, math.max(now, s.since or now))
  s.since, s.state, s.ended, s.why, s.left = nil, "done", now, nil, nil
  local t = G.Totals(s, now)
  t.pending = nil
  s.totals = t
  s.money1 = (Lib.Call(GetMoney)) or 0
  s.log = nil
  s.loot, s.used = Trim(s.loot, KEEP_ITEMS), Trim(s.used, KEEP_ITEMS)
  F.char.session = nil
  local saved
  if t.elapsed >= MIN_SAVE or t.loot + t.coin + t.quest + t.used + t.repairs > 0 then
    local h = G.History()
    table.insert(h, 1, s)
    for i = #h, HISTORY_MAX + 1, -1 do
      h[i] = nil
    end
    saved = s
    F:Print(("session saved: %s, %s, profit %s%s."):format(s.zone or "?", Lib.FormatDuration(t.elapsed),
      G.Money(t.profit), t.gph and (" (" .. G.Short(t.gph) .. " an hour)") or ""))
  else
    F:Debug("stopped (%s): too short and empty, not saved", why or "by you")
  end
  G.Changed()
  return saved
end

-- Clears what this session counted and starts its clock again (state kept).
function G.Reset()
  local s = F.char.session
  if not s then
    return
  end
  local fresh = Fresh({ zone = s.zone, instance = s.instance, auto = s.auto })
  if s.state == "paused" then
    fresh.state, fresh.since = "paused", nil
  end
  F.char.session = fresh
  counts = ReadCounts()
  F:Debug("session reset")
  G.Changed()
end

function G.Delete(entry)
  local h = G.History()
  for i, e in ipairs(h) do
    if e == entry then
      table.remove(h, i)
      G.Changed()
      return true
    end
  end
end

function G.ClearHistory()
  F.char.history = {}
  G.Changed()
end

-------------------------------------------------------------------------------
-- Counting
-------------------------------------------------------------------------------

local function Log(s, e)
  s.log = s.log or {}
  e.at = Now()
  s.log[#s.log + 1] = e
  if #s.log > LOG_MAX then
    table.remove(s.log, 1)
  end
end

-- A grouped line's times: first and last seen, how many times (the Log's order and its tooltips).
Stamp = function(e)
  local now = Now()
  e.first = e.first or now
  e.last = now
  e.times = (e.times or 0) + 1
end

-- The item's ID and random suffix: items "of the Monkey" and "of the Eagle"
-- are told apart, the link's level fields aren't.
local function ItemKey(link, id)
  local suffix = link:match("item:%d+:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:([^:|]*)")
  if suffix and suffix ~= "" and suffix ~= "0" then
    return id .. ":" .. suffix
  end
  return tostring(id)
end

function G.AddLoot(link, n)
  local s = G.Running()
  local id = Items.IDFromLink(link)
  if not (s and id) then
    return
  end
  n = math.max(1, n or 1)
  local each, src = G.Price(id, link)
  local key = ItemKey(link, id)
  local e = s.loot[key]
  if not e then
    e = { id = id, link = link, n = 0 }
    s.loot[key] = e
  end
  e.n = e.n + n
  Stamp(e)
  if each then
    e.each, e.src = each, src
  end
  Log(s, { k = "loot", key = key, id = id, link = link, n = n })
  F:Debug("loot %s x%d: %s each (%s)", link, n, each and G.Money(each) or "price pending", src or "-")
  local big = (F.db.bigLoot or 0) * 10000
  if big > 0 and each and each * n >= big then
    F:Print(("%s%s, worth %s."):format(link, n > 1 and (" x" .. n) or "", G.Money(each * n)))
  end
  G.Changed()
end

-- byCast: the player cast this item's own spell (eaten, drunk, read): it's
-- listed even when it's worth nothing, so the log shows what was used.
function G.AddUsed(id, n, byCast)
  local s = G.Running()
  if not (s and id) or F.db.consumables == false then
    return
  end
  local link = Lib.Str(Lib.Plain(select(2, Items.GetInfo(id)))) -- (nil until the client has it: shown later)
  local each, src = G.Price(id, link, true)
  if each == 0 and not byCast then
    F:Debug("used %s x%d: worth nothing (no vendor or auction price), not listed", link or id, n)
    return
  end
  local key = tostring(id)
  local e = s.used[key]
  if not e then
    e = { id = id, link = link, n = 0 }
    s.used[key] = e
  end
  e.n = e.n + n
  Stamp(e)
  if each then
    e.each, e.src = each, src
  end
  Log(s, { k = "used", key = key, id = id, link = link, n = n })
  F:Debug("used %s x%d: %s each (%s)", link or id, n, each and G.Money(each) or "price pending", src or "-")
  G.Changed()
end

-- kind: "coin" (looted), "quest" (reward), "repairs" (spent).
function G.AddMoney(kind, copper)
  local s = G.Running()
  if not s or not copper or copper <= 0 then
    return
  end
  s[kind] = (s[kind] or 0) + copper
  s.money = s.money or {}
  s.money[kind] = s.money[kind] or {}
  Stamp(s.money[kind])
  Log(s, { k = kind, v = copper })
  F:Debug("%s: %s", kind, G.Money(copper))
  G.Changed()
end

-------------------------------------------------------------------------------
-- Reading the chat lines
-------------------------------------------------------------------------------

-- A Lua pattern from one of the client's format strings: %s -> (.+), %d -> (%d+).
local function Pattern(fmt, anchored)
  if type(fmt) ~= "string" or fmt == "" then
    return nil
  end
  local p = fmt:gsub("%%%d?%$?s", "\001"):gsub("%%%d?%$?d", "\002")
  p = p:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
  p = p:gsub("\001", "(.+)"):gsub("\002", "(%%d+)")
  return anchored and ("^" .. p .. "$") or p
end

local patterns
local function Patterns()
  if patterns then
    return patterns
  end
  patterns = {
    lootMulti = Pattern(_G.LOOT_ITEM_SELF_MULTIPLE, true),
    loot = Pattern(_G.LOOT_ITEM_SELF, true),
    money = { Pattern(_G.YOU_LOOT_MONEY, true), Pattern(_G.LOOT_MONEY_SPLIT, true),
      Pattern(_G.YOU_LOOT_MONEY_GUILD, true) },
    -- coin words, tried as sets: the words, the coin textures, the symbols
    coins = {},
  }
  for _, suffix in ipairs({ "", "_TEXTURE", "_SYMBOL" }) do
    local set = { Pattern(_G["GOLD_AMOUNT" .. suffix]), Pattern(_G["SILVER_AMOUNT" .. suffix]),
      Pattern(_G["COPPER_AMOUNT" .. suffix]) }
    if set[1] and set[2] and set[3] then
      patterns.coins[#patterns.coins + 1] = set
    end
  end
  return patterns
end

-- "1 Gold, 2 Silver, 3 Copper" -> 10203, or nil.
function G.ParseMoney(text)
  text = text:gsub("|4([^:;]+):[^;]*;", "%1") -- (the client's singular / plural forms)
  for _, set in ipairs(Patterns().coins) do
    local total, found = 0, false
    for i, mult in ipairs({ 10000, 100, 1 }) do
      local n = tonumber(text:match(set[i]))
      if n then
        total, found = total + n * mult, true
      end
    end
    if found then
      return total
    end
  end
end

function G.OnMoneyLine(text)
  text = Lib.Str(Lib.Plain(text))
  if not text or not G.Running() then
    return
  end
  local part = text
  for _, p in ipairs(Patterns().money) do
    local m = p and text:match(p)
    if m then
      part = m
      break
    end
  end
  local copper = G.ParseMoney(part)
  if copper then
    G.AddMoney("coin", copper)
  else
    F:Debug("couldn't read the money in \"%s\"", text)
  end
end

-- Whether a loot line is the player's own ("You receive loot: ...").
function G.IsOwnLoot(text)
  text = Lib.Str(Lib.Plain(text))
  if not text then
    return false
  end
  local p = Patterns()
  return (p.lootMulti and text:match(p.lootMulti) or p.loot and text:match(p.loot)) and true or false
end

function G.OnLootLine(text)
  text = Lib.Str(Lib.Plain(text))
  if not text or not G.Running() then
    return
  end
  local p = Patterns()
  local link, n = nil, nil
  if p.lootMulti then
    link, n = text:match(p.lootMulti)
  end
  if not link and p.loot then
    link = text:match(p.loot)
  end
  if link and link:find("|Hitem:") then
    G.AddLoot(link, tonumber(n) or 1)
  end
end

-------------------------------------------------------------------------------
-- Consumables: the bag count going down while nothing else could take them
-------------------------------------------------------------------------------

local exchange = {}       -- open windows that move items out of the bags: key -> true
local exchangeUntil = 0   -- GetTime() until which a just-closed one still counts

function G.SetExchange(key, open)
  if open then
    if not exchange[key] then
      F:Debug("%s opened: items leaving the bags now aren't used (unless eaten, drunk or read)", key)
    end
    exchange[key] = true
  elseif exchange[key] then
    F:Debug("%s closed", key)
    exchange[key] = nil
    exchangeUntil = GetTime() + EXCHANGE_GRACE
  end
end

function G.ClearExchange()
  wipe(exchange)
end

function G.Exchanging()
  return next(exchange) ~= nil or GetTime() < exchangeUntil
end

function G.ExchangeList()
  local out = {}
  for k in pairs(exchange) do
    out[#out + 1] = tostring(k)
  end
  return out
end

-- The item's own "Use:" spell: spellID, name (nil for items without one).
local function ItemSpell(id)
  local fn = (C_Item and C_Item.GetItemSpell) or GetItemSpell
  if not fn then
    return nil
  end
  local name, spellID = Lib.Call(fn, id)
  return Lib.Plain(spellID), Lib.Str(Lib.Plain(name))
end

-- Watched in the bags: consumable classes, and any other item that can be
-- used (edible raw fish and meat are Trade Goods on this client), but not
-- quest items. Cached once the client has the item's data.
local watched = {}
Watched = function(id)
  local w = watched[id]
  if w ~= nil then
    return w
  end
  local class = ClassOf(id)
  if CONSUMABLE_CLASS[class or -1] then
    w = true
  elseif class == 12 then
    w = false
  else
    local spellID, name = ItemSpell(id)
    w = (spellID or name) and true or false
    if not w and not Lib.Plain((Items.GetInfo(id))) then
      return false -- (data not loaded: asked again next time)
    end
  end
  watched[id] = w
  return w
end

-- The player's recent casts (spell ID and name -> GetTime()), to tell an item
-- that was used from one that left the bags another way.
local CAST_WINDOW = 3 -- s
local casts = {}

function G.OnCast(spellID)
  spellID = Lib.Plain(spellID)
  if not spellID then
    return
  end
  local now = GetTime()
  casts[spellID] = now
  local name = Lib.SpellName(spellID)
  if name then
    casts[name] = now
  end
end

-- Did the player just cast this item's own spell?
local function UsedByCast(id)
  local spellID, name = ItemSpell(id)
  local at = (spellID and casts[spellID]) or (name and casts[name])
  return at and GetTime() - at <= CAST_WINDOW or false
end

ReadCounts = function()
  local out = {}
  if not (C_Container and C_Container.GetContainerNumSlots and C_Container.GetContainerItemInfo) then
    return out
  end
  for bag = 0, Items.LastBag() do
    for slot = 1, (Lib.Call(C_Container.GetContainerNumSlots, bag)) or 0 do
      local info = Lib.Call(C_Container.GetContainerItemInfo, bag, slot)
      if Lib.Readable(info) then
        local id = Lib.Plain(info.itemID)
        if id and Watched(id) then
          out[id] = (out[id] or 0) + (Lib.Plain(info.stackCount) or 1)
        end
      end
    end
  end
  return out
end

-- After a bag change: what went down is used (when nothing else took it).
function G.Bags()
  local now = ReadCounts()
  if counts and G.Running() and F.db.consumables ~= false then
    local exchanging = G.Exchanging()
    for id, old in pairs(counts) do
      local d = old - (now[id] or 0)
      if d > 0 then
        if UsedByCast(id) then
          -- (its own spell was cast: used, whatever its class and whatever window is open)
          G.AddUsed(id, d, true)
        elseif not CONSUMABLE_CLASS[ClassOf(id) or -1] then
          F:Debug("%s x%d left the bags without being used (not eaten, drunk or read): not counted", Items.Link(id), d)
        elseif exchanging then
          local open = table.concat(G.ExchangeList(), ", ")
          F:Debug("%s x%d left the bags with %s: not counted as used", Items.Link(id), d,
            open ~= "" and (open .. " open") or "a window just closed")
        else
          G.AddUsed(id, d)
        end
      end
    end
  end
  counts = now
end

function G.ResetCounts()
  counts = ReadCounts()
end

-------------------------------------------------------------------------------
-- Repairs
-------------------------------------------------------------------------------

local repairCost, repairMoney -- at the open merchant: last repair cost and money

local function RepairCost()
  local cost = Lib.Plain((Lib.Call(GetRepairAllCost)))
  return type(cost) == "number" and cost or 0
end

function G.MerchantOpened()
  repairCost, repairMoney = RepairCost(), (Lib.Call(GetMoney)) or 0
end

function G.MerchantClosed()
  repairCost, repairMoney = nil, nil
end

-- A repair: the cost went down and money went too (no more than that).
function G.CheckRepair()
  if not repairCost then
    return
  end
  local cost, money = RepairCost(), (Lib.Call(GetMoney)) or 0
  local fixed, paid = repairCost - cost, (repairMoney or money) - money
  if fixed > 0 and paid > 0 and F.db.repairs ~= false then
    G.AddMoney("repairs", math.min(fixed, paid))
  end
  repairCost, repairMoney = cost, money
end

-------------------------------------------------------------------------------
-- Heartbeat, AFK and dungeons
-------------------------------------------------------------------------------

-- At load: a running session whose heartbeat is old was left when the client
-- closed: it's paused where it was last seen.
function G.Wake()
  local s = F.char.session
  if s and s.state == "running" then
    local now = Now()
    if s.beat and now - s.beat > STALE then
      s.elapsed = (s.elapsed or 0) + math.max(0, s.beat - (s.since or s.beat))
      s.since, s.state, s.why = nil, "paused", "offline"
      local back = s.auto and s.instance and IsInInstance() and Lib.Plain(select(8, GetInstanceInfo())) == s.instance
      if not back then -- (back in its dungeon, CheckZone resumes it and says so)
        F:Print("your session was paused while you were offline. Press play on the widget to go on.")
      end
    end
  elseif s and s.state == "paused" and s.why == "off" then
    G.Resume() -- (the feature was turned off and on again: it goes on)
  end
  counts = ReadCounts()
end

function G.Beat()
  local s = G.Running()
  if s then
    s.beat = Now()
  end
end
G.BEAT = BEAT

function G.OnAfk(afk)
  local s = F.char.session
  if not s then
    return
  end
  if afk and s.state == "running" and F.db.pauseAfk ~= false then
    G.Pause("afk")
  elseif not afk and s.state == "paused" and s.why == "afk" then
    G.Resume()
  end
end

-- On every zone change: starts a session in a dungeon (when set), notes when
-- the player left an automatic session's dungeon.
function G.CheckZone()
  local inInstance, kind = IsInInstance()
  local name, _, _, _, _, _, _, mapID = GetInstanceInfo()
  mapID = Lib.Plain(mapID)
  local s = F.char.session
  local inside = s and s.instance and inInstance and mapID == s.instance
  if s and s.auto and s.instance then
    if inside then
      if s.left then
        F:Debug("back in %s: the session goes on", s.zone or "?")
      end
      s.left = nil
      if s.state == "paused" and s.why == "offline" then
        G.Resume() -- (a disconnect in the dungeon: back in it, the run goes on)
        F:Print("back in " .. (s.zone or "the dungeon") .. ": your session goes on.")
      end
    elseif not s.left then
      s.left = Now()
      F:Debug("left %s: stopped in %ds unless back", s.zone or "?", LEAVE_GRACE)
    end
  end
  local want = F.db.autoStart or "off"
  local fits = inInstance and (kind == "party" or (kind == "raid" and want == "instances"))
  if want == "off" or not fits or inside then
    G.pending = nil
    return
  end
  -- (0.35.1: by default it waits for the first kill or loot, and for the
  -- group the settings ask for: G.Trigger)
  G.pending = { instance = mapID, zone = Lib.Str(name) or Place() }
  if F.db.autoWhen ~= "enter" or not G.GroupFits() then
    F:Debug("in %s: a session starts at the first kill or loot%s", G.pending.zone,
      G.GroupFits() and "" or " once the group fits the setting")
    return
  end
  G.StartPending("entered")
end

-- The group the settings ask for (autoGroup): full (5 or a raid), any, or solo too.
function G.GroupFits()
  local want = F.db.autoGroup or "full"
  if want == "any" then
    return true
  end
  if not IsInGroup() then
    return false
  end
  return want == "group" or IsInRaid() or (tonumber((Lib.Call(GetNumGroupMembers))) or 0) >= FULL_GROUP
end

-- A kill or loot in the dungeon (or entering it, autoWhen "enter"): the
-- waiting session starts, when the group fits.
function G.Trigger(why)
  if not G.pending then
    return
  end
  if not G.GroupFits() then
    F:Debug("%s in %s, but the group doesn't fit (%s): no session yet", why, G.pending.zone,
      F.db.autoGroup or "full")
    return
  end
  G.StartPending(why)
end

function G.StartPending(why)
  local p = G.pending
  if not p then
    return
  end
  local s = F.char.session
  if s and not s.auto then
    if not warnedManual then
      warnedManual = true
      F:Print("your own session is still running, so no new one was started for this dungeon. Stop it to "
        .. "start one here.")
    end
    return
  end
  G.pending = nil
  if s then
    G.Stop("another dungeon", s.left)
  end
  F:Debug("session started in %s (%s)", p.zone or "?", why)
  G.New({ auto = true, instance = p.instance, zone = p.zone })
  if G.UI then
    G.UI.Show(true)
  end
end

-- Every few seconds: an automatic session left long enough is stopped
-- (not while the player is dead or a ghost, running back).
function G.CheckLeft()
  local s = F.char.session
  if not (s and s.auto and s.left) or F.db.autoStop == false then
    return
  end
  if UnitIsDeadOrGhost("player") then
    s.left = Now()
    return
  end
  if Now() - s.left >= LEAVE_GRACE then
    G.Stop("left the dungeon", s.left)
  end
end
