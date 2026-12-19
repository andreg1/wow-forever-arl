-- Small helpers: money text, item info (cached, loaded on demand), what you
-- hold, currencies, reputation standings and the player's side and realm.
local _, ns = ...

local U = {}
ns.U = U

local floor, abs, format = math.floor, math.abs, string.format

-- Values a client may hide (Midnight-style "secret" values) are never read: ARL's helper.
U.Plain = ns.Lib.Plain

-------------------------------------------------------------------------------
-- Money
-------------------------------------------------------------------------------

local GOLD, SILVER, COPPER = "|cffffd100g|r", "|cffc7c7cfs|r", "|cffeda55fc|r"

-- "12g 34s" style text, short: copper dropped above 10 gold, silver above 1000.
function U.Money(copper, full)
  if not copper then
    return "|cff808080—|r"
  end
  local neg = copper < 0
  copper = floor(abs(copper) + 0.5)
  local g, s, c = floor(copper / 10000), floor(copper / 100) % 100, copper % 100
  local out
  if g > 0 then
    if not full and g >= 1000 then
      out = format("%s%s", BreakUpLargeNumbers and BreakUpLargeNumbers(g) or g, GOLD)
    elseif not full and g >= 10 then
      out = format("%d%s %d%s", g, GOLD, s, SILVER)
    else
      out = format("%d%s %d%s %d%s", g, GOLD, s, SILVER, c, COPPER)
    end
  elseif s > 0 then
    out = format("%d%s %d%s", s, SILVER, c, COPPER)
  else
    out = format("%d%s", c, COPPER)
  end
  return neg and ("-" .. out) or out
end

-- Copper from a typed amount: "12", "12g", "12g 30s", "1.5" (gold).
function U.ParseGold(text)
  text = (text or ""):lower():gsub(",", ".")
  if text:match("^%s*$") then
    return 0
  end
  local total, any = 0, false
  for n, unit in text:gmatch("([%d%.]+)%s*([gsc]?)") do
    local v = tonumber(n)
    if v then
      any = true
      total = total + v * (unit == "s" and 100 or unit == "c" and 1 or 10000)
    end
  end
  return any and floor(total + 0.5) or nil
end

-------------------------------------------------------------------------------
-- Items
-------------------------------------------------------------------------------

local GetItemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
local GetItemIcon = C_Item and C_Item.GetItemIconByID or GetItemIcon
local RequestLoad = C_Item and C_Item.RequestLoadItemDataByID
local info = {} -- id -> { name, link, quality, icon, vendor, stack, classID, bind }
local asked = {}
local stubs = {} -- id -> { icon, pending } while the client doesn't have the item (one table per item, not per call)

-- { name, link, quality, icon, vendor (sells to a vendor for), stack, classID, subclassID, bind } once the
-- client has the item; asks the server and returns a stub (icon only) until then.
function U.Item(id)
  local i = info[id]
  if i then
    return i
  end
  local name, link, quality, _, _, _, _, stack, _, icon, vendor, classID, subclassID, bind = GetItemInfo(id)
  if name then
    i = { name = name, link = link, quality = quality, icon = icon, vendor = vendor, stack = stack,
      classID = classID, subclassID = subclassID, bind = bind }
    info[id] = i
    stubs[id] = nil
    return i
  end
  if RequestLoad and not asked[id] then
    asked[id] = true
    RequestLoad(id)
  end
  local stub = stubs[id]
  if not stub then
    stub = { icon = GetItemIcon and GetItemIcon(id) or 134400, pending = true }
    stubs[id] = stub
  end
  return stub
end

-- What a vendor pays for one: copper (0: it can't be sold), and whether ARL saw a vendor pay something else
-- (Learn.lua reads the buyback list); nil while the client doesn't have the item. Never asks for a repaint.
local sellMemo = {}
function U.Vendor(id)
  local learned = ns.db and ns.db.vendor[id]
  if learned then
    return learned, true
  end
  local v = sellMemo[id]
  if v == nil then
    local i = info[id]
    if i then
      v = i.vendor or 0
    else
      local name, _, _, _, _, _, _, _, _, _, sell = GetItemInfo(id)
      if not name then
        return nil
      end
      v = sell or 0
    end
    sellMemo[id] = v
  end
  return v, false
end

function U.ItemName(id, fallback)
  return U.Item(id).name or fallback or ("item " .. tostring(id))
end

-- Asks the server for many items at once (a view's list before it paints).
function U.Warm(ids)
  for _, id in ipairs(ids) do
    U.Item(id)
  end
end

-- An item's id from a link.
function U.LinkID(link)
  return link and tonumber(link:match("item:(%d+)"))
end

-- GET_ITEM_INFO_RECEIVED arrives once per item: views listen to "ITEMS" (debounced) to repaint names.
ns.On("GET_ITEM_INFO_RECEIVED", function(_, id, ok)
  if ok and asked[id] then
    asked[id] = nil
    ns.Debounce("items", 0.3, function()
      ns.Fire("ITEMS")
    end)
  end
end)

-------------------------------------------------------------------------------
-- What you hold
-------------------------------------------------------------------------------

local GetItemCount = C_Item and C_Item.GetItemCount or GetItemCount
local held = {}

-- Count in bags (and the bank, per the setting); cached until the bags change.
function U.Count(id)
  local c = held[id]
  if c == nil then
    c = GetItemCount(id, ns.Get("includeBank")) or 0
    held[id] = c
  end
  return c
end

local function BagsChanged()
  wipe(held)
  ns.Debounce("bags", 0.5, function()
    ns.Fire("BAGS")
  end)
end
ns.On("BAG_UPDATE_DELAYED", BagsChanged)
ns.On("BANKFRAME_OPENED", BagsChanged)
ns.Listen("SETTING", function(_, key)
  if key == "includeBank" then
    wipe(held)
  end
end)

-------------------------------------------------------------------------------
-- Currencies
-------------------------------------------------------------------------------

-- quantity, name, icon of a currency, or nil.
function U.Currency(id)
  local get = C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo
  local ok, c = pcall(get, id)
  if ok and type(c) == "table" then
    return U.Plain(c.quantity) or 0, c.name, c.iconFileID
  end
end

ns.On("CURRENCY_DISPLAY_UPDATE", function()
  ns.Debounce("currency", 0.5, function()
    ns.Fire("CURRENCY")
  end)
end)

-------------------------------------------------------------------------------
-- Reputation
-------------------------------------------------------------------------------

-- Standing thresholds by reaction (absolute values, Neutral = 0), as the game counts them.
U.REACTION_MIN = { [1] = -42000, [2] = -6000, [3] = -3000, [4] = 0, [5] = 3000, [6] = 9000, [7] = 21000, [8] = 42000 }
U.REACTION_MAX = 42999

function U.ReactionName(r)
  return _G["FACTION_STANDING_LABEL" .. tostring(r)] or ("Rank " .. tostring(r))
end

-- { id, name, reaction, value (absolute, Neutral = 0), low, high, into, size, label } or nil.
function U.Standing(factionID)
  local s = { id = factionID }
  local get = C_Reputation and C_Reputation.GetFactionDataByID
  local ok, d = false, nil
  if get then
    ok, d = pcall(get, factionID)
  end
  if ok and type(d) == "table" and d.reaction then
    s.name, s.reaction, s.value = d.name, d.reaction, U.Plain(d.currentStanding)
    s.low, s.high = U.Plain(d.currentReactionThreshold), U.Plain(d.nextReactionThreshold)
  elseif GetFactionInfoByID then
    local name, _, reaction, low, high, value = GetFactionInfoByID(factionID)
    if not reaction then
      return nil
    end
    s.name, s.reaction, s.value, s.low, s.high = name, reaction, value, low, high
  else
    return nil
  end
  s.value = s.value or U.REACTION_MIN[s.reaction] or 0
  s.low = s.low or U.REACTION_MIN[s.reaction] or 0
  s.high = s.high or U.REACTION_MIN[s.reaction + 1] or U.REACTION_MAX
  s.into, s.size = s.value - s.low, math.max(1, s.high - s.low)
  s.label = U.ReactionName(s.reaction)
  return s
end

ns.On("UPDATE_FACTION", function()
  ns.Debounce("faction", 0.5, function()
    ns.Fire("FACTION")
  end)
end)

-------------------------------------------------------------------------------
-- Player
-------------------------------------------------------------------------------

function U.Side()
  local f = UnitFactionGroup("player")
  return f == "Alliance" and 1 or f == "Horde" and 2 or nil, f
end

-- Prices are kept per realm and side (each side has its own auction house).
function U.RealmKey()
  local _, f = U.Side()
  return (GetRealmName() or "?") .. "-" .. (f or "?")
end

function U.Level()
  return UnitLevel("player") or 1
end

-------------------------------------------------------------------------------
-- Text
-------------------------------------------------------------------------------

function U.Color(text, r, g, b)
  return format("|cff%02x%02x%02x%s|r", floor(r * 255), floor(g * 255), floor(b * 255), text)
end

-- "3 days" / "5 hours" / "12 min" for seconds.
function U.Ago(seconds)
  if not seconds then
    return "never"
  end
  if seconds < 90 then
    return "just now"
  elseif seconds < 5400 then
    return format("%d min", floor(seconds / 60 + 0.5))
  elseif seconds < 129600 then
    return format("%d h", floor(seconds / 3600 + 0.5))
  end
  return format("%d days", floor(seconds / 86400 + 0.5))
end

function U.Plural(n, one, many)
  return format("%s %s", BreakUpLargeNumbers and BreakUpLargeNumbers(n) or n, n == 1 and one or (many or one .. "s"))
end
