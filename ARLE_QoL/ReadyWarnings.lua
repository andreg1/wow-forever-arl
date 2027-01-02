-- Ready Warnings: a warning on screen when a spell or item you pick is off
-- cooldown (a Legacy talent like Dedicated Study, Transmute: Arcanite, a
-- trinket, the Salt Shaker...).
--
-- The player builds the list in the panel (drag a spell from the spellbook or
-- an item from the bags onto the slot, type a name / ID / link, or pick from
-- "Suggest": known spells with a cooldown of 2 minutes or more, plus the
-- known profession cooldowns in PRESETS) or with /arl ready add. The list is
-- account-wide (shared.readyWarnings.list, in SHARED_ONLY; 0.24.0's
-- per-character db.list is merged in once).
--
-- Across characters: each character writes the cooldowns of the entries it
-- knows to shared.readyWarnings.chars[<First Surname>] = { class, at, cds =
-- { [kind:id] = { ends = server time (0 = ready) } or { pending = true } } }
-- (forgotten after FORGET_DAYS unseen). Every other character reads them, so
-- "Transmute: Arcanite is ready on <alt>" comes up wherever you're logged in
-- (option others). SavedVariables are written on logout, which is the only
-- way to switch characters, and the ends are absolute, so no messages are
-- needed.
--
-- Cooldowns come from Blizzard's API only (C_Spell.GetSpellCooldown /
-- GetSpellCooldown, C_Container.GetItemCooldown), read on cooldown events and
-- a 5 s ticker. Profession cooldowns are also read from the trade skill window
-- (GetTradeSkillCooldown) when it's open, and every cooldown seen running is
-- kept as a server-time end in char.ends, so a cooldown the spell API doesn't
-- report (or one from before a relog) still counts.
--
-- When an entry turns ready: a chat line, the Alert preset's sound / raid
-- warning / flash, and a Kit.Card listing what's ready (Dismiss until it's used
-- again, Snooze). Materials (0.37.0): an entry that is a craft has materials: ItemTree's
-- recipe (ARLE.Bridge.ItemTree, kept in store.mats so its data is only loaded
-- once per ItemTree version), or PRESETS' own (the Salt Shaker). Every
-- character writes what it holds of them (bags and bank) to
-- store.stock[<First Surname>] = { have, incoming, side, at }; incoming is
-- what was bought or mailed to it and hasn't arrived: it goes down as `have`
-- goes up, so nothing is bought or mailed twice. While the auction house is
-- open the card says what the ready crafts are missing and buys it through
-- the Auction House feature's buy plan window; Auto Mail sends each character
-- its share (F:Needs, F:Keep, F:NoteIncoming).
--
-- Warnings wait while in combat, dead, on a taxi, and (by
-- default) in dungeons and raids. Nothing protected is touched: the card holds
-- no secure button.
local ADDON = ...
local ARLE = _G.ARLExtensions
if not ARLE then
  return
end
local Lib = ARLE.Lib
local Items = Lib.Items
local Kit = ARLE.UI.Kit
local Call, SpellName = Lib.Call, Lib.SpellName

local GCD = 1.5               -- seconds; a cooldown this short is the global one
local SUGGEST_MIN_MS = 120000 -- spells with at least this base cooldown are suggested
local ROW_H = 24
local MAX_ENTRIES = 40
local FORGET_DAYS = 120       -- a character unseen this long drops off
local INCOMING_DAYS = 30      -- a mail not taken by then has gone back
local STOCK_DELAY = 5         -- seconds after a loading screen before the bags' counts are trusted
-- The client's cooldown clock is the computer's uptime in ms, 32 bits: a
-- cooldown started before the computer last rebooted reads its start this far
-- in the future (seconds). No real cooldown is longer than half of it.
local WRAP = 2 ^ 32 / 1000
local STORE_KEY = "readyWarnings" -- self.shared key (in SHARED_ONLY)
local QUESTION_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"

-- Profession cooldowns (not in the spellbook, so "Suggest" names them itself).
local PRESETS = {
  { kind = "spell", id = 17187 }, -- Transmute: Arcanite
  { kind = "spell", id = 18560 }, -- Mooncloth
  { kind = "item", id = 15846, mats = { { 8150, 1 } } }, -- Salt Shaker: Deeprock Salt
}

local F = {
  id = "ReadyWarnings",
  addon = ADDON,
  title = "Ready Warnings",
  group = "QualityOfLife",
  command = "ready",
  commandHelp = "warnings when the spells and items you pick are off cooldown",
  description = "A warning on your screen when a spell or item you pick is ready to use again: a Legacy talent, "
    .. "a transmute, a trinket. Drag a spell from your spellbook or an item from your bags onto the slot, or type "
    .. "its name. The list is the same on all your characters, and you're told when one is ready on another "
    .. "character too. For crafts, the reminder buys the missing materials while the auction house is open, and "
    .. "Auto Mail sends each character its share.",
  pages = {
    { key = "alert", label = "Sound and raid warning" },
  },
  options = {
    { type = "info", text = function(def) return def:GetStatus() end },
    { key = "card", type = "boolean", label = "Show a reminder on screen while something is ready", default = true },
    { key = "others", type = "boolean", label = "Also warn about my other characters", default = true },
    { key = "chat", type = "boolean", label = "Chat message when something turns ready", default = true },
    { key = "atLogin", type = "boolean", label = "Also tell me at login what's already ready", default = true,
      cmd = "login" },
    { key = "instances", type = "boolean", label = "Also in dungeons and raids", default = false },
    { key = "snooze", type = "range", label = "Snooze for (minutes)", min = 5, max = 120, step = 5, default = 30 },
    { type = "button", label = "Show a test reminder", desc = "for 20 seconds, so you can move it", nocmd = true,
      run = function(def) def:Test() end },
    ARLE.Options.Preset.ResetPosition(),
    ARLE.Options.Preset.Alert({ page = "alert", header = "When something turns ready" }),
  },
}

local card, placeCard
local paneFrame
local wasReady = {}   -- key -> true once announced this session (false = seen on cooldown)
local dismissed = {}  -- key -> true until it goes on cooldown again
local snoozeUntil, testUntil
local lastShown = {}  -- for /arl report
local ahOpen, ahHidden = false, false -- the auction house is open; the reminder was closed during this visit
local stockFrom = 0   -- GetTime() from which this character's counts are trusted

-------------------------------------------------------------------------------
-- The list
-------------------------------------------------------------------------------

-- The account-wide table: { list, chars }.
local function Store()
  local shared = F.shared
  if type(shared) ~= "table" then
    return {}
  end
  if type(shared[STORE_KEY]) ~= "table" then
    shared[STORE_KEY] = {}
  end
  return shared[STORE_KEY]
end

local function List()
  local store = Store()
  if type(store.list) ~= "table" then
    store.list = {}
  end
  return store.list
end

local function Chars()
  local store = Store()
  if type(store.chars) ~= "table" then
    store.chars = {}
  end
  return store.chars
end

local function Me()
  return ARLE:MyName()
end

-- 2d 5h, 3h 05m, 12m.
local function Left(secs)
  if secs >= 86400 then
    return string.format("%dd %dh", math.floor(secs / 86400), math.floor(secs / 3600) % 24)
  end
  return Lib.FormatDuration(secs)
end

local function Who(name, class)
  return Lib.ColorName({ name = name, class = class })
end

local function Key(e)
  return e.kind .. ":" .. e.id
end

local function Find(kind, id)
  for i, e in ipairs(List()) do
    if e.kind == kind and e.id == id then
      return i
    end
  end
end

local function SpellIcon(id)
  local icon = C_Spell and C_Spell.GetSpellTexture and Call(C_Spell.GetSpellTexture, id)
  return icon or Call(_G.GetSpellTexture, id)
end

local function NameOf(e)
  if e.kind == "item" then
    local name = Items.GetInfo and Call(Items.GetInfo, e.id)
    return Lib.Str(name) or e.name or Items.Name(e.id)
  end
  return SpellName(e.id) or e.name or ("spell " .. e.id)
end

local function IconOf(e)
  if e.kind == "item" then
    return (Items.GetIcon and Call(Items.GetIcon, e.id)) or QUESTION_ICON
  end
  return SpellIcon(e.id) or QUESTION_ICON
end

-------------------------------------------------------------------------------
-- Reading a cooldown
-------------------------------------------------------------------------------

local function Num(v)
  v = Lib.Plain(v)
  return type(v) == "number" and v or nil
end

local function SpellKnown(id)
  if Call(_G.IsPlayerSpell, id) then
    return true
  end
  if C_SpellBook and C_SpellBook.IsSpellKnown and Call(C_SpellBook.IsSpellKnown, id) then
    return true
  end
  return Call(_G.IsSpellKnown, id) and true or false
end

-- Seconds left from start / duration / enabled; 0 = ready, math.huge =
-- pending (in use: the cooldown starts when its effect ends), nil = unreadable.
local function Remaining(start, duration, enabled)
  if enabled == 0 or enabled == false then
    return math.huge
  end
  start, duration = Num(start), Num(duration)
  if not start or not duration then
    return nil
  end
  if start <= 0 or duration <= GCD then
    return 0
  end
  local t = GetTime()
  if start > t then
    start = start - WRAP -- started before the computer's last reboot
  end
  return math.max(0, start + duration - t)
end

-- An absolute end saved from a wrapped read (before 0.28.3), brought back.
local function Unwrap(ends, from)
  if ends and from and ends - from > WRAP / 2 then
    return ends - WRAP
  end
  return ends
end

local function SpellRemaining(id)
  if C_Spell and C_Spell.GetSpellCooldown then
    local info = Call(C_Spell.GetSpellCooldown, id)
    if Lib.Readable(info) then
      return Remaining(info.startTime, info.duration, Lib.Plain(info.isEnabled))
    end
  end
  if _G.GetSpellCooldown then
    return Remaining(Call(_G.GetSpellCooldown, id))
  end
end

local function ItemRemaining(id)
  local fn = (C_Container and C_Container.GetItemCooldown) or _G.GetItemCooldown
  if fn then
    return Remaining(Call(fn, id))
  end
end

-- The state of an entry: { known, remaining (0 = ready, math.huge = in use),
-- why (when not known / not owned) }.
local function Read(e)
  local key = Key(e)
  local ends = F.char.ends or {}
  local seen = F.char.seen or {}
  local s = {}
  if e.kind == "item" then
    if Items.Count(e.id) <= 0 then
      s.why = "not in your bags"
      return s
    end
    s.known = true
    s.remaining = ItemRemaining(e.id)
  else
    s.known = SpellKnown(e.id) or seen[key] == true
    if not s.known then
      s.why = "not known on this character"
      return s
    end
    s.remaining = SpellRemaining(e.id)
  end
  local now = Lib.Now()
  if ends[key] then
    ends[key] = Unwrap(ends[key], now)
  end
  if s.remaining and s.remaining > 0 and s.remaining ~= math.huge then
    -- Kept as server time, so a relog or an API that forgets it still knows.
    F.char.ends = F.char.ends or {}
    F.char.ends[key] = now + s.remaining
  elseif ends[key] and ends[key] > now and s.remaining ~= math.huge then
    -- (the spell API says ready, the trade skill window or an earlier read said not)
    s.remaining = ends[key] - now
  elseif ends[key] and ends[key] <= now then
    F.char.ends[key] = nil
  end
  s.remaining = s.remaining or 0
  return s
end

local function StateText(e, s)
  if e.off then
    return "|cff888888off|r"
  elseif not s.known then
    return "|cff888888" .. (s.why or "?") .. "|r"
  elseif s.remaining == math.huge then
    return "|cffffd100in use|r"
  elseif s.remaining <= 0 then
    return "|cff40ff60Ready|r"
  end
  return "|cffcccccc" .. Left(s.remaining) .. "|r"
end

-- The other characters' word on an entry: { { who, class, ready, left, pending } }, ready ones first.
local function Others(e)
  local out, me, now, key = {}, Me(), Lib.Now(), Key(e)
  for name, c in pairs(Chars()) do
    local cd = name ~= me and type(c) == "table" and type(c.cds) == "table" and c.cds[key]
    if type(cd) == "table" then
      local o = { who = name, class = c.class, pending = cd.pending == true }
      if not o.pending then
        local ends = Unwrap(tonumber(cd.ends) or 0, tonumber(c.at) or now)
        o.left = math.max(0, ends - now)
        o.ready = o.left <= 0
      end
      out[#out + 1] = o
    end
  end
  table.sort(out, function(a, b)
    if a.ready ~= b.ready then
      return a.ready == true
    end
    return (a.left or math.huge) < (b.left or math.huge)
  end)
  return out
end

local function OtherText(o)
  if o.pending then
    return Who(o.who, o.class) .. ": |cffffd100in use|r"
  elseif o.ready then
    return Who(o.who, o.class) .. ": |cff40ff60Ready|r"
  end
  return Who(o.who, o.class) .. ": |cffcccccc" .. Left(o.left) .. "|r"
end

-- This character's word on every entry it knows, for the others to read.
local function Publish(states)
  local me = Me()
  if not me then
    return
  end
  local now = Lib.Now()
  local cds = {}
  for _, e in ipairs(List()) do
    local s = states[Key(e)]
    if s and s.known then
      if s.remaining == math.huge then
        cds[Key(e)] = { pending = true }
      else
        cds[Key(e)] = { ends = s.remaining > 0 and math.floor(now + s.remaining + 0.5) or 0 }
      end
    end
  end
  local chars = Chars()
  if next(cds) then
    chars[me] = { class = select(2, UnitClass("player")), at = now, cds = cds }
  else
    chars[me] = nil
  end
  for name, c in pairs(chars) do
    if type(c) ~= "table" or type(c.at) ~= "number" or now - c.at > FORGET_DAYS * 86400 then
      chars[name] = nil
    end
  end
end

-------------------------------------------------------------------------------
-- Materials: what the ready crafts need, and who has it
-------------------------------------------------------------------------------

-- An entry's materials { { itemID, count } }, or nil (not a craft, or not known yet).
local function MatsOf(e)
  for _, p in ipairs(PRESETS) do
    if p.mats and p.kind == e.kind and p.id == e.id then
      return p.mats
    end
  end
  if e.kind ~= "spell" then
    return nil
  end
  local store = Store()
  local version = C_AddOns and C_AddOns.GetAddOnMetadata and Lib.Str((Call(C_AddOns.GetAddOnMetadata, "ItemTree", "Version")))
  if type(store.mats) ~= "table" or (version and store.matsFrom ~= version) then
    store.mats, store.matsFrom = {}, version
  end
  local key = Key(e)
  local mats = store.mats[key]
  if mats == nil and not InCombatLockdown() then -- (the first look loads ItemTree's data)
    local r = ARLE.Bridge.ItemTree.Recipe(e.id)
    if r then
      mats = {}
      for _, re in ipairs(r.re) do
        local id, n = tonumber(re[1]), tonumber(re[2]) or 1
        if id and n > 0 then
          mats[#mats + 1] = { id, n }
        end
      end
    elseif r == false then
      mats = false
    end
    store.mats[key] = mats
  end
  return mats and #mats > 0 and mats or nil
end

-- A character's stock record: { have = { [itemID] = n }, incoming = { [itemID] = { n, at } }, side, at }.
local function Stock(name)
  local store = Store()
  store.stock = type(store.stock) == "table" and store.stock or {}
  local s = store.stock[name]
  if type(s) ~= "table" then
    s = {}
    store.stock[name] = s
  end
  s.have = type(s.have) == "table" and s.have or {}
  s.incoming = type(s.incoming) == "table" and s.incoming or {}
  return s
end

local function Side()
  return Lib.Plain((UnitFactionGroup("player")))
end

local function Incoming(name, id)
  local i = Stock(name).incoming[id]
  if type(i) ~= "table" or Lib.Now() - (i.at or 0) > INCOMING_DAYS * 86400 then
    return 0
  end
  return i.n or 0
end

-- This character's counts of every material on the list, for the others to read; what came in is no longer on
-- its way.
local function UpdateStock()
  local me = Me()
  if not me or GetTime() < stockFrom then
    return
  end
  local s, have = Stock(me), {}
  for _, e in ipairs(List()) do
    for _, m in ipairs(MatsOf(e) or {}) do
      have[m[1]] = Items.Count(m[1], true)
    end
  end
  for id, n in pairs(have) do
    local came, i = n - (s.have[id] or 0), s.incoming[id]
    if i and came > 0 and s.have[id] then
      i.n = i.n - came
      F:Debug("%dx %s arrived", came, Items.Name(id))
    end
    if i and Incoming(me, id) <= 0 then
      s.incoming[id] = nil
    end
  end
  s.have, s.side, s.at = have, Side(), Lib.Now()
  for name, other in pairs(Store().stock) do
    if name ~= me and type(other) == "table" and other.at and s.at - other.at > FORGET_DAYS * 86400 then
      Store().stock[name] = nil
    end
  end
end

-- n of an item were bought for, or mailed to, a character (Auto Mail, the buy plan). Only materials are kept.
function F:NoteIncoming(name, id, n)
  if not name then
    return
  end
  for _, e in ipairs(List()) do
    for _, m in ipairs(MatsOf(e) or {}) do
      if m[1] == id then
        for known in pairs(Chars()) do -- (a typed mail rule may write the name in other letters)
          if known:lower() == name:lower() then
            name = known
          end
        end
        Stock(name).incoming[id] = { n = Incoming(name, id) + n, at = Lib.Now() }
        self:Debug("%dx %s on its way to %s", n, Items.Name(id), name)
        self:Schedule()
        return
      end
    end
  end
end

-- One craft per ready entry: { [character] = { class, items = { [itemID] = n }, why = { [itemID] = text } } }.
local function ReadyCrafts()
  local out, me, side = {}, Me(), Side()
  local function add(name, class, e, mats)
    local c = out[name] or { class = class, items = {}, why = {} }
    out[name] = c
    for _, m in ipairs(mats) do
      c.items[m[1]] = (c.items[m[1]] or 0) + m[2]
      c.why[m[1]] = (c.why[m[1]] and c.why[m[1]] .. ", " or "") .. NameOf(e)
    end
  end
  for _, e in ipairs(List()) do
    local mats = not e.off and me and MatsOf(e)
    if mats then
      local s = Read(e)
      if s.known and s.remaining <= 0 then
        add(me, select(2, UnitClass("player")), e, mats)
      end
      for _, o in ipairs(F.db.others and Others(e) or {}) do
        local theirs = o.ready and Stock(o.who).side
        if o.ready and (not theirs or not side or theirs == side) then
          add(o.who, o.class, e, mats)
        end
      end
    end
  end
  return out
end

-- What the other characters still need, by name: { { to, class, items = { [itemID] = n }, why } }.
function F:Needs()
  local out, me = {}, Me()
  for name, c in pairs(ReadyCrafts()) do
    if name ~= me then
      local have, items = Stock(name).have, {}
      for id, n in pairs(c.items) do
        local left = n - (have[id] or 0) - Incoming(name, id)
        if left > 0 then
          items[id] = left
        end
      end
      if next(items) then
        out[#out + 1] = { to = name, class = c.class, items = items, why = c.why }
      end
    end
  end
  table.sort(out, function(a, b) return a.to < b.to end)
  return out
end

-- What this character's own ready crafts need from its bags (the bank's share left out): { [itemID] = n }.
function F:Keep()
  local mine, out = ReadyCrafts()[Me() or ""], {}
  for id, n in pairs(mine and mine.items or {}) do
    n = n - (Items.Count(id, true) - Items.Count(id))
    if n > 0 then
      out[id] = n
    end
  end
  return out
end

-- What nobody has yet: every need, minus what this character holds and has on its way. { [itemID] = n }.
function F:Missing()
  local me, total = Me(), {}
  if not me then
    return total
  end
  local mine = ReadyCrafts()[me]
  for id, n in pairs(mine and mine.items or {}) do
    total[id] = n
  end
  for _, need in ipairs(self:Needs()) do
    for id, n in pairs(need.items) do
      total[id] = (total[id] or 0) + n
    end
  end
  for id, n in pairs(total) do
    n = n - Items.Count(id, true) - Incoming(me, id)
    total[id] = n > 0 and n or nil
  end
  return total
end

-- "4x Thorium Bar, 2x Felcloth"
local function ItemsText(items)
  local parts = {}
  for id, n in pairs(items) do
    parts[#parts + 1] = { Items.Name(id), n }
  end
  table.sort(parts, function(a, b) return a[1] < b[1] end)
  for i, p in ipairs(parts) do
    parts[i] = p[2] .. "x " .. p[1]
  end
  return table.concat(parts, ", ")
end

-- The Auction House feature, while it's on.
local function Shop()
  local m = ARLE.modules and ARLE.modules.AuctionHouse
  return m and m._active and m.BuyMaterials and m or nil
end

function F:BuyMissing()
  local shop, missing = Shop(), self:Missing()
  if not shop then
    self:Print("turn on Auction House in /arl to buy materials from here.")
  elseif not ahOpen then
    self:Print("open the auction house first.")
  elseif not next(missing) then
    self:Print("nothing to buy: every ready craft has its materials, or they're on their way.")
  else
    local me = Me()
    shop:BuyMaterials(missing, function(id, n)
      F:NoteIncoming(me, id, n)
    end)
    self:After(1, self.Evaluate) -- (Search prices turns into Buy materials)
  end
end

-- The trade skill window knows profession cooldowns: kept for every listed spell.
function F:ReadTradeSkills()
  if not (_G.GetNumTradeSkills and _G.GetTradeSkillInfo and _G.GetTradeSkillCooldown) then
    return
  end
  local byName = {}
  for _, e in ipairs(List()) do
    if e.kind == "spell" then
      byName[NameOf(e)] = e
    end
  end
  local now = Lib.Now()
  for i = 1, (Call(_G.GetNumTradeSkills) or 0) do
    local name, kind = Call(_G.GetTradeSkillInfo, i)
    if name and kind ~= "header" then
      local link = _G.GetTradeSkillRecipeLink and Call(_G.GetTradeSkillRecipeLink, i)
      local id = link and tonumber(tostring(link):match("enchant:(%d+)") or tostring(link):match("spell:(%d+)"))
      local index = id and Find("spell", id)
      local e = index and List()[index] or byName[name]
      if e then
        local key = Key(e)
        local cd = Num(Call(_G.GetTradeSkillCooldown, i))
        self.char.ends = self.char.ends or {}
        self.char.seen = self.char.seen or {}
        self.char.seen[key] = true
        self.char.ends[key] = cd and cd > 0 and (now + cd) or nil
        self:Debug("trade skill window: %s %s", name, cd and Lib.FormatDuration(cd) or "ready")
      end
    end
  end
end

-------------------------------------------------------------------------------
-- Adding entries
-------------------------------------------------------------------------------

local function SpellByName(name)
  if C_Spell and C_Spell.GetSpellInfo then
    local info = Call(C_Spell.GetSpellInfo, name)
    if Lib.Readable(info) and Num(info.spellID) then
      return info.spellID
    end
  end
  local id = select(7, Call(_G.GetSpellInfo, name))
  return Num(id)
end

-- What a typed text names: kind, id; or nil and why not.
local function Resolve(text)
  text = Lib.Trim(text or "")
  if text == "" then
    return nil, "type a spell or item name, ID or link"
  end
  local id = text:match("|Hspell:(%d+)") or text:match("|Henchant:(%d+)") or text:match("|Htrade:[^|]-:(%d+)")
  if id then
    return "spell", tonumber(id)
  end
  id = text:match("item:(%d+)")
  if id then
    return "item", tonumber(id)
  end
  local kind, num = text:lower():match("^(%a+)%s+(%d+)$")
  if (kind == "spell" or kind == "item") then
    return kind, tonumber(num)
  end
  num = tonumber(text)
  if num then
    if SpellName(num) and SpellKnown(num) then
      return "spell", num
    elseif Items.GetInfoInstant and Call(Items.GetInfoInstant, num) then
      return "item", num
    elseif SpellName(num) then
      return "spell", num
    end
    return nil, "no spell or item " .. num
  end
  local lower = text:lower()
  for _, p in ipairs(PRESETS) do
    if p.kind == "spell" and (SpellName(p.id) or ""):lower() == lower then
      return "spell", p.id
    end
  end
  id = SpellByName(text)
  if id then
    return "spell", id
  end
  id = Items.GetInfoInstant and Num(Call(Items.GetInfoInstant, text))
  if id then
    return "item", id
  end
  return nil, "\"" .. text .. "\" isn't a spell you know or an item the game has loaded; drag it onto the slot "
    .. "or use its ID or link"
end

function F:Add(kind, id)
  if Find(kind, id) then
    self:Print(NameOf({ kind = kind, id = id }) .. " is already on the list.")
    return false
  end
  local list = List()
  if #list >= MAX_ENTRIES then
    self:Print("the list is full (" .. MAX_ENTRIES .. "): remove one first.")
    return false
  end
  local e = { kind = kind, id = id }
  e.name = NameOf(e)
  list[#list + 1] = e
  self:Print("warns when " .. e.name .. " is ready.")
  wasReady[Key(e)] = true -- (ready right now: no "turned ready" for adding it)
  ARLE:Changed()
  self:Schedule()
  return true
end

function F:AddText(text)
  local kind, id = Resolve(text)
  if not kind then
    self:Print(id)
    return
  end
  self:Add(kind, id)
end

function F:Remove(index)
  local list = List()
  local e = list[index]
  if not e then
    return
  end
  table.remove(list, index)
  wasReady[Key(e)], dismissed[Key(e)] = nil, nil
  self:Print(NameOf(e) .. " removed.")
  ARLE:Changed()
  self:Schedule()
end

-- The spell or item on the cursor.
function F:DropCursor()
  local kind, a, b, c = GetCursorInfo()
  if kind == "item" and Num(a) then
    ClearCursor()
    self:Add("item", a)
  elseif kind == "spell" then
    -- (modern clients give the spell ID 4th; older ones the book slot and bank)
    local id = Num(c)
    if not id and Num(a) then
      local info = C_SpellBook and C_SpellBook.GetSpellBookItemInfo
        and Call(C_SpellBook.GetSpellBookItemInfo, a, Enum and Enum.SpellBookSpellBank
          and Enum.SpellBookSpellBank.Player)
      id = Lib.Readable(info) and Num(info.spellID) or Num(select(2, Call(_G.GetSpellBookItemInfo, a, b)))
    end
    ClearCursor()
    if id then
      self:Add("spell", id)
    else
      self:Print("couldn't read that spell; type its name instead.")
    end
  elseif kind then
    ClearCursor()
    self:Print("only spells and items can be added.")
  else
    self:Print("pick up a spell from your spellbook or an item from your bags, then click the slot.")
  end
end

-- Known spells with a long base cooldown, plus known profession presets.
local function Suggestions()
  local out, seen = {}, {}
  local function add(kind, id)
    local key = kind .. ":" .. id
    if not seen[key] and not Find(kind, id) then
      seen[key] = true
      local e = { kind = kind, id = id }
      out[#out + 1] = { kind = kind, id = id, name = NameOf(e) }
    end
  end
  for _, p in ipairs(PRESETS) do
    if (p.kind == "spell" and SpellKnown(p.id)) or (p.kind == "item" and Items.Count(p.id) > 0) then
      add(p.kind, p.id)
    end
  end
  local SB = C_SpellBook
  local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player
  local baseCD = (C_Spell and C_Spell.GetSpellBaseCooldown) or _G.GetSpellBaseCooldown
  if SB and SB.GetNumSpellBookSkillLines and SB.GetSpellBookSkillLineInfo and SB.GetSpellBookItemInfo and baseCD then
    for line = 1, (Call(SB.GetNumSpellBookSkillLines) or 0) do
      local info = Call(SB.GetSpellBookSkillLineInfo, line)
      if Lib.Readable(info) and not info.offSpecID and info.itemIndexOffset and info.numSpellBookItems then
        for slot = info.itemIndexOffset + 1, info.itemIndexOffset + info.numSpellBookItems do
          local item = Call(SB.GetSpellBookItemInfo, slot, bank)
          local id = Lib.Readable(item) and Num(item.spellID)
          if id and not item.isPassive then
            local ms = Num(Call(baseCD, id))
            if ms and ms >= SUGGEST_MIN_MS then
              add("spell", id)
            end
          end
        end
      end
    end
  end
  table.sort(out, function(x, y)
    return x.name < y.name
  end)
  return out
end

function F:SuggestMenu(owner)
  local list = Suggestions()
  if not (MenuUtil and MenuUtil.CreateContextMenu) then
    if #list == 0 then
      self:Print("no suggestions: nothing with a long cooldown that isn't on the list already.")
    else
      self:Print("suggestions (add with /arl ready add <name>):")
      for _, s in ipairs(list) do
        print("   " .. s.name)
      end
    end
    return
  end
  MenuUtil.CreateContextMenu(owner, function(_, root)
    if #list == 0 then
      root:CreateTitle("Nothing with a long cooldown left to add")
      return
    end
    root:CreateTitle("Spells and items with a long cooldown")
    for _, s in ipairs(list) do
      root:CreateButton(s.name, function()
        ARLE.Debug.Call(F, F.Add, F, s.kind, s.id)
      end)
    end
  end)
end

-------------------------------------------------------------------------------
-- The reminder card
-------------------------------------------------------------------------------

local function HideCard()
  if card then
    card:Hide()
  end
end

local function BuildCard()
  card = Kit.Card(F, { icon = true, move = { y = 160 } })
  placeCard = card.place
  card:AddButton("Dismiss", 52, function()
    for key in pairs(card.keys or {}) do
      dismissed[key] = true
    end
    ahHidden = ahOpen
    testUntil = nil
    HideCard()
  end)
  card:AddButton("Snooze", 52, function()
    snoozeUntil = GetTime() + (F.db.snooze or 30) * 60
    ahHidden = ahOpen
    testUntil = nil
    HideCard()
  end)
  card.buy = card:AddButton("Buy materials", 88, function()
    F:BuyMissing()
  end)
  card.buy:Hide()
  Kit.Tip(card.buy, "Materials", "Buys what the ready crafts are missing, for all your characters listed here, "
    .. "through the buy plan window. Prices over an hour old are searched first. Take them out of the mail and "
    .. "Auto Mail sends each character its share.")
  Kit.Tip(card.buttons[1], "Dismiss", "Hides it until these are used and ready again.")
  F:Script(card.buttons[2], "OnEnter", function(b)
    Kit.SimpleTooltip(b, "Snooze", "Hides it for " .. (F.db.snooze or 30) .. " minutes.")
  end)
  F:Script(card.buttons[2], "OnLeave", GameTooltip_Hide)
end

local function ShowCard(ready, missing)
  if not card then
    BuildCard()
  end
  local first = ready[1]
  card.keys = {}
  local others = {}
  for i, r in ipairs(ready) do
    card.keys[r.key] = true
    if i > 1 then
      others[#others + 1] = r.label
    end
  end
  local note
  if first.who then
    note = "Log in to " .. first.who .. " to use it."
  elseif first.kind == "item" then
    note = "Use it from your bags."
  end
  local also = #others > 0 and ("Also ready: " .. table.concat(others, ", ")) or nil
  local state
  if missing then
    local shop = Shop()
    state = shop and shop:MaterialsState(missing)
    also = (also and also .. "\n" or "") .. "|cffffffffMissing: " .. ItemsText(missing) .. "|r"
    if not shop then
      note = "Turn on Auction House in /arl to buy them from here."
    elseif state == "vendor" then
      note = "A vendor sells these."
    elseif state == "buying" then
      note = "Finish the buy plan first."
    else
      note = nil
    end
  end
  card.buy:SetText(state == "search" and "Search prices" or "Buy materials")
  card.buy:SetShown(state == "search" or state == "buy")
  card:SetFrameStrata(ahOpen and "HIGH" or "MEDIUM") -- (over the auction house's window)
  card.icon:SetTexture(first.icon)
  card:SetLines(first.text or (first.label .. " is ready"), also, note)
  card:Show()
end

function F:OnResetPosition()
  if placeCard then
    placeCard()
  end
end

-------------------------------------------------------------------------------
-- Evaluation
-------------------------------------------------------------------------------

local function Blocked()
  if UnitAffectingCombat("player") or (InCombatLockdown and InCombatLockdown()) then
    return "in combat"
  elseif UnitIsDeadOrGhost("player") then
    return "dead"
  elseif UnitOnTaxi and UnitOnTaxi("player") then
    return "on a flight"
  end
  if not F.db.instances then
    local inInstance, kind = IsInInstance()
    if inInstance and (kind == "party" or kind == "raid") then
      return "in a dungeon or raid"
    end
  end
end

local firstPass = true

function F:Evaluate()
  if testUntil then
    if GetTime() < testUntil then
      return
    end
    testUntil = nil
  end
  local blocked = Blocked()
  local ready, fresh, states = {}, {}, {}
  local all = {} -- ready, dismissed ones too
  -- One check: a cooldown running (false) or over (a ready entry r).
  local function Check(key, isReady, r)
    if not isReady then
      wasReady[key] = false
      dismissed[key] = nil
      return
    end
    all[#all + 1] = r
    if not dismissed[key] then
      ready[#ready + 1] = r
    end
    -- (announced once it turns ready; while blocked, it waits)
    if not wasReady[key] and not blocked then
      if wasReady[key] == false or not firstPass or self.db.atLogin then
        fresh[#fresh + 1] = r
      end
      wasReady[key] = true
    end
  end
  for _, e in ipairs(List()) do
    local key = Key(e)
    local s = Read(e)
    states[key] = s
    local name, icon = NameOf(e), IconOf(e)
    if not e.off and s.known and s.remaining ~= math.huge then
      Check(key, s.remaining <= 0, { key = key, kind = e.kind, name = name, label = name, icon = icon })
    end
    if not e.off and self.db.others then
      for _, o in ipairs(Others(e)) do
        if not o.pending then
          Check("alt:" .. o.who .. ":" .. key, o.ready, { key = "alt:" .. o.who .. ":" .. key, kind = e.kind,
            name = name .. " (" .. o.who .. ")", label = name .. " on " .. Who(o.who, o.class), icon = icon,
            who = o.who })
        end
      end
    end
  end
  Publish(states)
  UpdateStock()
  if not blocked then
    firstPass = false
  end
  -- This character's own first.
  local function OwnFirst(a, b)
    if (a.who == nil) ~= (b.who == nil) then
      return a.who == nil
    end
    return a.name < b.name
  end
  table.sort(ready, OwnFirst)
  table.sort(all, OwnFirst)
  if #fresh > 0 then
    local names = {}
    for _, r in ipairs(fresh) do
      names[#names + 1] = r.name
    end
    local text = table.concat(names, ", ") .. (#fresh == 1 and " is" or " are") .. " ready"
    self:Debug("turned ready: %s", text)
    if self.db.chat then
      self:Print(text .. ".")
    end
    ARLE.UI.Alert:Nag(self, text:upper())
    snoozeUntil = nil
  end
  -- At the auction house with materials missing, the reminder comes back even when dismissed or snoozed (its
  -- button is the way to buy them), until it's closed there.
  local missing = ahOpen and self:Missing() or nil
  if missing and (not next(missing) or ahHidden) then
    missing = nil
  end
  if missing and #all > 0 then
    ready = all
  end
  lastShown = ready
  if blocked or #ready == 0 or not self.db.card or (not missing and snoozeUntil and GetTime() < snoozeUntil) then
    if blocked and #ready > 0 then
      self:Debug("%d ready, reminder waits: %s", #ready, blocked)
    end
    HideCard()
  else
    ShowCard(ready, missing)
  end
  if paneFrame and paneFrame:IsVisible() then
    self:RefreshPane(paneFrame)
  end
end

function F:Schedule()
  self:Debounce("eval", 0.3, self.Evaluate)
end

function F:Test()
  testUntil = GetTime() + 20
  ShowCard({ { key = "test", kind = "spell", text = "Test: drag this reminder to move it. It closes in 20 seconds.",
    icon = SpellIcon(17187) or QUESTION_ICON } })
end

-------------------------------------------------------------------------------
-- The pane in /arl: the slot, the box, Suggest, and the list
-------------------------------------------------------------------------------

local function Row(pane, i)
  local row = pane.rows[i]
  if row then
    return row
  end
  row = CreateFrame("Frame", nil, pane.child)
  row:SetHeight(ROW_H)
  row.icon = Kit.Icon(row, 20)
  row.icon:SetPoint("LEFT", 2, 0)
  F:Script(row.icon, "OnEnter", function(btn)
    local e = row.entry
    if not e then
      return
    end
    GameTooltip:SetOwner(btn, "ANCHOR_RIGHT")
    if e.kind == "item" then
      GameTooltip:SetItemByID(e.id)
    elseif GameTooltip.SetSpellByID then
      GameTooltip:SetSpellByID(e.id)
    end
    GameTooltip:AddLine(" ")
    local s = Read(e)
    GameTooltip:AddLine("You: " .. StateText({}, s), 1, 1, 1)
    for _, o in ipairs(Others(e)) do
      GameTooltip:AddLine(OtherText(o), 1, 1, 1)
    end
    GameTooltip:Show()
  end)
  F:Script(row.icon, "OnLeave", GameTooltip_Hide)
  row.remove = Kit.SmallButton(row, "x", 18)
  row.remove:SetPoint("RIGHT", -2, 0)
  F:Script(row.remove, "OnClick", function()
    if ARLE:Allowed() then
      F:Remove(row.index)
    end
  end)
  Kit.Tip(row.remove, "Remove", "Takes it off the list.")
  row.toggle = Kit.SmallButton(row, "On", 36)
  row.toggle:SetPoint("RIGHT", row.remove, "LEFT", -4, 0)
  F:Script(row.toggle, "OnClick", function()
    local e = row.entry
    if e and ARLE:Allowed() then
      e.off = not e.off or nil
      if e.off then
        wasReady[Key(e)] = nil
      else
        wasReady[Key(e)] = true -- (turning it on isn't "turned ready")
      end
      ARLE:Changed()
      F:Schedule()
    end
  end)
  Kit.Tip(row.toggle, "On / Off", "Off keeps it on the list without warning.")
  row.state = Kit.Text(row, "GameFontHighlightSmall")
  row.state:SetPoint("RIGHT", row.toggle, "LEFT", -8, 0)
  row.state:SetJustifyH("RIGHT")
  row.text = Kit.Text(row, "GameFontHighlightSmall")
  row.text:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
  row.text:SetPoint("RIGHT", row.state, "LEFT", -6, 0)
  row.text:SetWordWrap(false)
  pane.rows[i] = row
  return row
end

function F:CreatePane(pane)
  paneFrame = pane
  pane.rows = {}

  local slot = CreateFrame("Button", nil, pane)
  slot:SetSize(37, 37)
  slot:SetPoint("TOPLEFT", 0, -2)
  slot:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  local bg = slot:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetTexture("Interface\\PaperDoll\\UI-Backpack-EmptySlot")
  local plus = Kit.Text(slot, "GameFontNormalLarge", "ARTWORK")
  plus:SetPoint("CENTER")
  plus:SetText("+")
  local hl = slot:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 1, 1, 0.15)
  self:Script(slot, "OnClick", function()
    if ARLE:Allowed() then
      self:DropCursor()
    end
  end)
  self:Script(slot, "OnReceiveDrag", function()
    if ARLE:Allowed() then
      self:DropCursor()
    end
  end)
  Kit.Tip(slot, "Add a spell or item", "Pick up a spell in your spellbook (a Legacy talent too) or an item in "
    .. "your bags, then click here or drop it here.")

  local box = Kit.EditBox(pane, 200)
  box:SetPoint("TOPLEFT", slot, "TOPRIGHT", 12, -1)
  local placeholder = Kit.Text(box, "GameFontDisableSmall", "OVERLAY")
  placeholder:SetPoint("LEFT", 2, 0)
  placeholder:SetText("or type a name, ID or link")
  local function Placeholder()
    placeholder:SetShown(not box:HasFocus() and (box:GetText() or "") == "")
  end
  self:Script(box, "OnEditFocusGained", Placeholder)
  self:Script(box, "OnEditFocusLost", Placeholder)
  self:Script(box, "OnTextChanged", Placeholder)
  self:Script(box, "OnEscapePressed", function()
    box:SetText("")
    box:ClearFocus()
  end)
  self:Script(box, "OnEnterPressed", function()
    local text = box:GetText()
    box:SetText("")
    box:ClearFocus()
    if ARLE:Allowed() and Lib.Trim(text) ~= "" then
      self:AddText(text)
    end
  end)
  Kit.Tip(box, "Add by name", "A spell you know (\"Transmute: Arcanite\"), an item's name or ID, or "
    .. "\"spell 12345\" / \"item 12345\". Press Enter.")

  local suggest = Kit.Button(pane, "Suggest", 80)
  suggest:SetPoint("LEFT", box, "RIGHT", 8, 0)
  self:Script(suggest, "OnClick", function(btn)
    if ARLE:Allowed() then
      self:SuggestMenu(btn)
    end
  end)
  Kit.Tip(suggest, "Suggest", "Your spells with a cooldown of 2 minutes or more, and the profession cooldowns "
    .. "you know.")

  pane.hint = Kit.Text(pane, "GameFontDisableSmall")
  pane.hint:SetPoint("TOPLEFT", box, "BOTTOMLEFT", -4, -4)
  pane.hint:SetPoint("RIGHT", pane, "RIGHT", -4, 0)
  pane.hint:SetText("Profession cooldowns show once you've opened that profession's window.")

  local head = Kit.Text(pane, "GameFontNormalSmall")
  head:SetPoint("TOPLEFT", 0, -50)
  head:SetText("Warn me when these are ready")

  pane.scroll, pane.child = Kit.Scroll(pane)
  pane.scroll:SetPoint("TOPLEFT", 0, -66)
  pane.scroll:SetPoint("BOTTOMRIGHT", -24, 0)
  self:Script(pane.scroll, "OnSizeChanged", function(_, width)
    if width and width > 0 then
      pane.child:SetWidth(width)
    end
  end)
end

function F:RefreshPane(pane)
  local width = pane.scroll:GetWidth()
  pane.child:SetWidth(width and width > 0 and width or 300)
  local list = List()
  for i, e in ipairs(list) do
    local row = Row(pane, i)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    row:SetPoint("RIGHT", pane.child, "RIGHT")
    row.index, row.entry = i, e
    row.icon:Show()
    row.toggle:Show()
    row.remove:Show()
    row.icon.icon:SetTexture(IconOf(e))
    row.icon.icon:SetDesaturated(e.off and true or false)
    local name = NameOf(e)
    row.text:SetText(e.off and ("|cff888888" .. name .. "|r") or name)
    -- This character's state, else the other character's nearest one.
    local s, others = Read(e), Others(e)
    local state = StateText(e, s)
    if not e.off and not s.known and others[1] then
      state = OtherText(others[1])
    end
    if not e.off and #others > (s.known and 0 or 1) then
      state = state .. " |cff888888+" .. (#others - (s.known and 0 or 1)) .. "|r"
    end
    row.state:SetText(state)
    row.toggle:SetText(e.off and "Off" or "On")
    row:Show()
  end
  local count = #list
  if count == 0 then
    local row = Row(pane, 1)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", 0, 0)
    row:SetPoint("RIGHT", pane.child, "RIGHT")
    row.entry = nil
    row.icon:Hide()
    row.toggle:Hide()
    row.remove:Hide()
    row.state:SetText("")
    row.text:SetText("|cff888888Nothing yet. Drag a spell or item onto the slot, or try Suggest.|r")
    row:Show()
    count = 1
  end
  for i = count + 1, #pane.rows do
    pane.rows[i]:Hide()
  end
  pane.child:SetHeight(math.max(1, count * ROW_H))
end

-------------------------------------------------------------------------------
-- Lifecycle
-------------------------------------------------------------------------------

-- 0.24.0 kept the list per character: merged into the account-wide one once.
local function MoveOldList(self)
  local old = self.db.list
  if type(old) ~= "table" then
    return
  end
  local list = List()
  for _, e in ipairs(old) do
    if type(e) == "table" and (e.kind == "spell" or e.kind == "item") and type(e.id) == "number"
      and not Find(e.kind, e.id) and #list < MAX_ENTRIES then
      list[#list + 1] = { kind = e.kind, id = e.id, name = e.name, off = e.off }
    end
  end
  self.db.list = nil
  self:Debug("moved %d entries to the account-wide list", #old)
end

function F:OnEnable()
  wasReady, dismissed, snoozeUntil, testUntil, firstPass = {}, {}, nil, nil, true
  ahOpen = _G.AuctionHouseFrame and _G.AuctionHouseFrame:IsShown() or false
  ahHidden = false
  stockFrom = GetTime() + STOCK_DELAY
  MoveOldList(self)
  for _, e in ipairs({ "SPELL_UPDATE_COOLDOWN", "BAG_UPDATE_COOLDOWN", "BAG_UPDATE_DELAYED",
    "SPELLS_CHANGED", "PLAYER_REGEN_ENABLED", "PLAYER_ALIVE", "PLAYER_UNGHOST", "ZONE_CHANGED_NEW_AREA" }) do
    self:On(e, self.Schedule)
  end
  self:On("PLAYER_ENTERING_WORLD", function()
    stockFrom = GetTime() + STOCK_DELAY
    self:Schedule()
  end)
  self:On("AUCTION_HOUSE_SHOW", function()
    ahOpen, ahHidden = true, false
    self:Schedule()
    self:After(2, self.Evaluate) -- (the ARL tab is made a moment after the window)
  end)
  self:On("AUCTION_HOUSE_CLOSED", function()
    ahOpen = false
    self:Schedule()
  end)
  self:On("PLAYER_REGEN_DISABLED", HideCard)
  self:On("PLAYER_DEAD", HideCard)
  local function Trade()
    self:ReadTradeSkills()
    self:Schedule()
  end
  self:On("TRADE_SKILL_SHOW", Trade)
  self:On("TRADE_SKILL_UPDATE", Trade)
  self:OnUnit("UNIT_SPELLCAST_SUCCEEDED", "player", function(_, _, _, _, spellID)
    if Num(spellID) and Find("spell", spellID) then
      self.char.seen = self.char.seen or {}
      self.char.seen["spell:" .. spellID] = true
      self:After(1, self.Evaluate) -- (the cooldown starts a moment after the cast)
    end
  end)
  -- Cooldowns end without an event; taxi and dying are caught here too.
  self:Ticker(5, self.Evaluate)
  self:Schedule()
end

function F:OnDisable()
  HideCard()
  snoozeUntil, testUntil = nil, nil
end

function F:OnOptionChanged()
  self:Schedule()
end

function F:GetStatus()
  local list = List()
  if #list == 0 then
    return "Active · nothing on the list yet"
  end
  local ready, next, nextName = 0, nil, nil
  for _, e in ipairs(list) do
    if not e.off then
      local s = Read(e)
      if s.known and s.remaining <= 0 then
        ready = ready + 1
      elseif s.known and s.remaining ~= math.huge and (not next or s.remaining < next) then
        next, nextName = s.remaining, NameOf(e)
      end
    end
  end
  local text = "Active · " .. ready .. " of " .. #list .. " ready here"
  if next then
    text = text .. " · next: " .. nextName .. " in " .. Left(next)
  end
  if self.db.others then
    local alts = 0
    for _, e in ipairs(list) do
      if not e.off then
        for _, o in ipairs(Others(e)) do
          if o.ready then
            alts = alts + 1
          end
        end
      end
    end
    text = text .. " · " .. alts .. " ready on your other characters"
  end
  return text
end

function F:ReportDetails()
  local lines = {}
  for i, e in ipairs(List()) do
    local s = Read(e)
    lines[#lines + 1] = string.format("%d. %s %d %s: %s", i, e.kind, e.id, NameOf(e),
      (StateText(e, s):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")))
    for _, o in ipairs(Others(e)) do
      lines[#lines + 1] = "     " .. (OtherText(o):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
    end
  end
  for name in pairs(type(Store().stock) == "table" and Store().stock or {}) do
    local s, parts = Stock(name), {}
    for id, n in pairs(s.have) do
      parts[#parts + 1] = Items.Name(id) .. " " .. n .. (Incoming(name, id) > 0 and "+" .. Incoming(name, id) or "")
    end
    for id in pairs(s.incoming) do
      if not s.have[id] then
        parts[#parts + 1] = Items.Name(id) .. " 0+" .. Incoming(name, id)
      end
    end
    lines[#lines + 1] = "materials, " .. name .. " (held+on the way): " .. table.concat(parts, ", ")
  end
  lines[#lines + 1] = "missing: " .. ItemsText(self:Missing())
  local names = {}
  for name in pairs(Chars()) do
    names[#names + 1] = name
  end
  lines[#lines + 1] = "characters on record: " .. (#names > 0 and table.concat(names, ", ") or "none")
  lines[#lines + 1] = "blocked: " .. tostring(Blocked() or "no") .. ", on the card: " .. #lastShown
    .. (snoozeUntil and snoozeUntil > GetTime() and ", snoozed" or "")
  return lines
end

local function PrintList(self)
  local list = List()
  if #list == 0 then
    self:Print("nothing on the list. /arl ready add <spell or item>")
    return
  end
  self:Print("warnings:")
  for i, e in ipairs(list) do
    print("   " .. i .. ". " .. NameOf(e) .. "  " .. StateText(e, Read(e)))
    for _, o in ipairs(Others(e)) do
      print("      " .. OtherText(o))
    end
  end
end

local function PrintNeeds(self)
  local me, crafts = Me(), ReadyCrafts()
  if not me or not next(crafts) then
    self:Print("no craft on your list is ready, so no materials are needed.")
    return
  end
  self:Print("materials for the ready crafts:")
  local names = {}
  for name in pairs(crafts) do
    names[#names + 1] = name
  end
  table.sort(names)
  for _, name in ipairs(names) do
    local c, have = crafts[name], Stock(name).have
    print("   " .. Who(name, c.class) .. (name == me and " (you)" or ""))
    for id, n in pairs(c.items) do
      local held = name == me and Items.Count(id, true) or have[id]
      local text = "      " .. n .. "x " .. Items.Link(id) .. " for " .. c.why[id] .. ": "
        .. (held and held .. " held" or "not seen yet, log in there once")
      local coming = Incoming(name, id)
      if coming > 0 then
        text = text .. ", " .. coming .. " on the way"
      end
      local bank = name == me and Items.Count(id, true) - Items.Count(id) or 0
      if bank > 0 then
        text = text .. " (" .. bank .. " in your bank)"
      end
      print(text)
    end
  end
  local missing = ItemsText(self:Missing())
  print("   " .. (missing ~= "" and ("Still to buy: " .. missing) or "Nothing left to buy."))
end

F.commands = {
  { name = "list", help = "what's on the list and when each is ready", run = PrintList },
  { name = "add", args = "<spell or item>", help = "adds a spell you know or an item (name, ID or link)",
    run = function(self, _, raw)
      self:AddText(raw)
    end },
  { name = "remove", args = "<n>", help = "takes entry n (from list) off", run = function(self, tail)
    local n = tonumber(tail)
    if not n or not List()[n] then
      self:Print("which one? /arl ready list numbers them.")
      return
    end
    self:Remove(n)
  end },
  { name = "needs", help = "the materials your characters' ready crafts need, have and wait for", run = PrintNeeds },
  { name = "buy", help = "buys the missing materials (auction house open)", run = function(self) self:BuyMissing() end },
  { name = "forget", help = "forgets what's on its way (a mail that went back), so it's bought and mailed again",
    run = function(self)
      for name in pairs(type(Store().stock) == "table" and Store().stock or {}) do
        Stock(name).incoming = {}
      end
      self:Print("nothing counts as on its way any more.")
      self:Schedule()
    end },
  { name = "suggest", help = "your spells with long cooldowns that aren't on the list", run = function(self)
    local list = Suggestions()
    if #list == 0 then
      self:Print("nothing with a long cooldown left to add.")
      return
    end
    self:Print("suggestions (add with /arl ready add <name>):")
    for _, s in ipairs(list) do
      print("   " .. s.name)
    end
  end },
  { name = "test", help = "shows the reminder for 20 seconds so you can move it", run = function(self) self:Test() end },
}

ARLE:RegisterModule(F)
