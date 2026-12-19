-- Gear: the Upgrades view's engine (the CheapUpgrades replacement, 0.32.0).
-- Which auction house gear is an upgrade for you or one of your characters,
-- how big an upgrade, and what it costs.
--
-- Every number comes from Forever Leveling BiS (FLB; all rights reserved, so
-- only its public API, ForeverLevelingBiS_API): the guild uses its weights to
-- judge gear already, so the Upgrades view shows the same numbers (the user's
-- choice, 2026-12-19). Weights are changed in FLB (/bis settings), never here.
--   * You, with FLB's spec lines (API v4+): GetGain(link, line, { later })
--     per auction, ScoreItem for what you wear (the base of the percent).
--   * One of your other characters, or a spec you have no line for: FLB's
--     weights for that class, spec, level and weapon setup (GetWeights) scored
--     here against the gear the character last wore (its snapshot).
-- Without FLB nothing is scored: the view asks for it.
--
-- Characters: every character with the feature on saves a snapshot (class,
-- level, FLB's spec and setup, worn gear links, whether it can dual wield) in
-- the shared data (gearChars), so its upgrades can be shopped for from any
-- character of the same side.
--
-- Rules for what may be suggested (FLB's GetGain applies its own for you;
-- the snapshot path applies these): the class's weapon and armor types (game
-- facts), the best armor type only (strictArmor), never a fishing pole, the
-- weapon setup's hands, unique items not twice, required level up to the
-- character's level plus "levels ahead".
local _, ns = ...
local U, Lib = ns.U, ns.Lib

local G = {}
ns.Gear = G

local GetItemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
local GetItemInfoInstant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
local GetItemStats = C_Item and C_Item.GetItemStats or GetItemStats

local SLICE = 120 -- offers judged per tick while evaluating
local KEEP_DAYS = 120 -- a character not seen for this long is forgotten

-------------------------------------------------------------------------------
-- Slots
-------------------------------------------------------------------------------

G.GROUPS = {
  { key = "head", label = "Head", slots = { 1 } },
  { key = "neck", label = "Neck", slots = { 2 } },
  { key = "shoulder", label = "Shoulder", slots = { 3 } },
  { key = "back", label = "Back", slots = { 15 } },
  { key = "chest", label = "Chest", slots = { 5 } },
  { key = "wrist", label = "Wrist", slots = { 9 } },
  { key = "hands", label = "Hands", slots = { 10 } },
  { key = "waist", label = "Waist", slots = { 6 } },
  { key = "legs", label = "Legs", slots = { 7 } },
  { key = "feet", label = "Feet", slots = { 8 } },
  { key = "finger", label = "Rings", slots = { 11, 12 } },
  { key = "trinket", label = "Trinkets", slots = { 13, 14 } },
  { key = "mainhand", label = "Main Hand", slots = { 16 } },
  { key = "offhand", label = "Off Hand", slots = { 17 } },
  { key = "ranged", label = "Ranged", slots = { 18 } },
}
local GROUP = {}
for _, g in ipairs(G.GROUPS) do
  GROUP[g.key] = g
end
G.GROUP = GROUP

-- The empty slot's picture (the character sheet's).
G.EMPTY_ICON = {
  head = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Head", neck = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Neck",
  shoulder = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Shoulder", back = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Chest",
  chest = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Chest", wrist = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Wrists",
  hands = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Hands", waist = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Waist",
  legs = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Legs", feet = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Feet",
  finger = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Finger", trinket = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Trinket",
  mainhand = "Interface\\PaperDoll\\UI-PaperDoll-Slot-MainHand",
  offhand = "Interface\\PaperDoll\\UI-PaperDoll-Slot-SecondaryHand",
  ranged = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Ranged",
}

-- equipLoc -> group ("WEAPON" one-handers fit either hand)
local LOC = {
  INVTYPE_HEAD = "head", INVTYPE_NECK = "neck", INVTYPE_SHOULDER = "shoulder", INVTYPE_CLOAK = "back",
  INVTYPE_CHEST = "chest", INVTYPE_ROBE = "chest", INVTYPE_WRIST = "wrist", INVTYPE_HAND = "hands",
  INVTYPE_WAIST = "waist", INVTYPE_LEGS = "legs", INVTYPE_FEET = "feet", INVTYPE_FINGER = "finger",
  INVTYPE_TRINKET = "trinket", INVTYPE_2HWEAPON = "mainhand", INVTYPE_WEAPONMAINHAND = "mainhand",
  INVTYPE_WEAPON = "mainhand", INVTYPE_WEAPONOFFHAND = "offhand", INVTYPE_SHIELD = "offhand",
  INVTYPE_HOLDABLE = "offhand", INVTYPE_RANGED = "ranged", INVTYPE_RANGEDRIGHT = "ranged",
  INVTYPE_THROWN = "ranged", INVTYPE_RELIC = "ranged",
}
G.LOC = LOC

-------------------------------------------------------------------------------
-- Class rules (game facts: what each class can learn to use)
-------------------------------------------------------------------------------

-- weapon subclasses: 0 1H axe, 1 2H axe, 2 bow, 3 gun, 4 1H mace, 5 2H mace, 6 polearm, 7 1H sword, 8 2H sword,
-- 10 staff, 13 fist, 15 dagger, 16 thrown, 18 crossbow, 19 wand (20 fishing pole: never)
local WEAPONS = {
  WARRIOR = { 0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 15, 16, 18 },
  PALADIN = { 0, 1, 4, 5, 6, 7, 8 },
  HUNTER = { 0, 1, 2, 3, 6, 7, 8, 10, 13, 15, 16, 18 },
  ROGUE = { 2, 3, 4, 7, 13, 15, 16, 18 },
  PRIEST = { 4, 10, 15, 19 },
  SHAMAN = { 0, 1, 4, 5, 10, 13, 15 },
  MAGE = { 7, 10, 15, 19 },
  WARLOCK = { 7, 10, 15, 19 },
  DRUID = { 4, 5, 10, 13, 15 },
}
-- armor: best body armor (below 40, after 40), shields, relic subclass (7 libram, 8 idol, 9 totem)
local ARMOR = {
  WARRIOR = { 3, 4, shield = true }, PALADIN = { 3, 4, shield = true, relic = 7 },
  HUNTER = { 2, 3 }, SHAMAN = { 2, 3, shield = true, relic = 9 },
  ROGUE = { 2, 2 }, DRUID = { 2, 2, relic = 8 },
  PRIEST = { 1, 1 }, MAGE = { 1, 1 }, WARLOCK = { 1, 1 },
}
local CAN_WEAPON = {}
for class, list in pairs(WEAPONS) do
  CAN_WEAPON[class] = {}
  for _, s in ipairs(list) do
    CAN_WEAPON[class][s] = true
  end
end

local function BestArmor(class, level)
  local a = ARMOR[class]
  if not a then
    return 4
  end
  return (level or 60) >= 40 and a[2] or a[1]
end

-- Whether the class can use an item of this class/subclass at all (and, with strict, only its best armor type).
local function Usable(class, level, classID, subID, loc, strict)
  if classID == 2 then
    if subID == 20 then
      return false, "fishing pole"
    end
    return CAN_WEAPON[class] and CAN_WEAPON[class][subID] or false, "weapon type"
  elseif classID == 4 then
    local a = ARMOR[class] or {}
    if subID == 0 then
      return true -- (rings, necks, trinkets, held in off hand)
    elseif subID == 6 then
      return a.shield == true, "shield"
    elseif subID >= 7 and subID <= 11 then
      return a.relic == subID, "relic"
    elseif loc == "INVTYPE_CLOAK" then
      return true
    elseif subID >= 1 and subID <= 4 then
      local best = BestArmor(class, level)
      if strict then
        return subID == best, "armor type"
      end
      return subID <= best, "armor type"
    end
  end
  return false, "not gear"
end

-------------------------------------------------------------------------------
-- Links
-------------------------------------------------------------------------------

-- "item:..." from a hyperlink (kept short in the saved data; the item API takes either).
function G.ShortLink(link)
  return type(link) == "string" and (link:match("|H(item:[^|]+)|h") or link:match("^(item:[%-%d:]+)")) or nil
end

-- The variant of an item a link names: item ID, random suffix and bonus IDs (two auctions of one variant have the
-- same stats). Enchants, gems, the unique ID and the level fields are left out.
function G.VariantKey(link)
  local body = type(link) == "string" and link:match("item:([%-%d:]+)")
  if not body then
    return nil
  end
  local f, i = {}, 1
  for part in (body .. ":"):gmatch("([^:]*):") do
    f[i] = part
    i = i + 1
  end
  local key = (f[1] or "") .. ":" .. (f[7] or "")
  local n = tonumber(f[13] or "")
  if n and n > 0 then
    local b = {}
    for k = 1, n do
      b[k] = f[13 + k] or ""
    end
    key = key .. ":" .. table.concat(b, ".")
  end
  return key
end

-------------------------------------------------------------------------------
-- Forever Leveling BiS
-------------------------------------------------------------------------------

function G.FLB()
  local api = ns.ARLE.Bridge.FLB and ns.ARLE.Bridge.FLB()
  if api and (api.version or 1) >= 4 and api.GetWeights and api.ScoreItem then
    return api
  end
end

-- FLB's own settings, where weights are changed (its public /bis settings command).
function G.OpenFLB()
  local run = SlashCmdList and SlashCmdList.FOREVERLEVELINGBIS
  if type(run) == "function" then
    ns.Call(run, "settings")
    return true
  end
end

local function FLBCall(name, ...)
  local api = G.FLB()
  if api and type(api[name]) == "function" then
    return Lib.Call(api[name], ...)
  end
end

-- FLB's spec keys for a class (GetSpecs), or nil.
function G.Specs(class)
  local s = FLBCall("GetSpecs", class)
  return type(s) == "table" and s or nil
end

function G.SpecLabel(spec)
  if not spec then
    return "?"
  end
  local nice = { beastmastery = "Beast Mastery", survivalweave = "Melee Weave", survivalmelee = "Survival (melee)",
    combatvenom = "Combat Venom", hemosealfate = "Hemo Seal Fate", arcanefire = "Arcane Fire", frostfire = "Frostfire",
    firebrand = "Fire Brand", feral = "Feral (cat)" }
  return nice[spec] or (spec:sub(1, 1):upper() .. spec:sub(2))
end

local SETUP_LABEL = { twohand = "Two-hander", dualwield = "Dual wield", shield = "Shield", held = "Off-hand item",
  onehand = "One hand" }
function G.SetupLabel(s)
  return SETUP_LABEL[s] or tostring(s or "?")
end
-- FLB's setups per spec (its API.md), the default first.
local SETUPS = {
  WARRIOR = { arms = { "twohand", "dualwield" }, fury = { "dualwield", "twohand" }, protection = { "shield" } },
  PALADIN = { holy = { "held", "twohand" }, protection = { "shield" } },
  HUNTER = { survivalweave = { "twohand" } },
  SHAMAN = { elemental = { "held", "twohand" }, restoration = { "held", "twohand" },
    enhancement = { "twohand", "shield" } },
}
local CLASS_SETUPS = { WARRIOR = { "twohand" }, PALADIN = { "twohand" }, HUNTER = { "twohand", "dualwield" },
  ROGUE = { "dualwield" } }
function G.Setups(class, spec)
  local by = SETUPS[class]
  return (by and by[spec]) or CLASS_SETUPS[class] or { "twohand", "held" }
end

-------------------------------------------------------------------------------
-- Characters
-------------------------------------------------------------------------------

local function Store()
  return ns.db.gearChars
end

-- (the snapshot path's dual wield guess when the character never said)
local function GuessDW(c)
  if c.class == "ROGUE" then
    return true
  end
  return (c.class == "WARRIOR" or c.class == "HUNTER") and (c.level or 0) >= 20
end

local function MySnapshot()
  local name = ns.ARLE:MyName()
  if not name then
    return
  end
  local _, class = UnitClass("player")
  local c = { class = class, level = UnitLevel("player"), side = U.Side(), at = time(), gear = {} }
  for _, g in ipairs(G.GROUPS) do
    for _, slot in ipairs(g.slots) do
      c.gear[slot] = G.ShortLink(GetInventoryItemLink("player", slot))
    end
  end
  local dw = Lib.Plain(Lib.Call(CanDualWield))
  if dw ~= nil then
    c.dw = dw and true or false
  end
  local spec, setup = FLBCall("GetSpec")
  if type(spec) == "string" then
    c.spec, c.setup = spec, type(setup) == "string" and setup or nil
  end
  local old = Store()[name]
  c.pick = type(old) == "table" and old.pick or nil -- (the spec and setup picked in the view stay)
  return name, c
end

-- Saves this character's snapshot (worn gear, level, FLB's spec).
function G.SaveMe()
  local name, c = MySnapshot()
  if name then
    Store()[name] = c
    ns.Fire("GEAR")
  end
end

function G.Me()
  return ns.ARLE:MyName()
end

-- Characters of your side, you first, then by level: { { name, class, level, me } }.
function G.Chars()
  local out, me, side, now = {}, G.Me(), U.Side(), time()
  for name, c in pairs(Store()) do
    if type(c) == "table" and c.class then
      if name ~= me and now - (c.at or 0) > KEEP_DAYS * 86400 then
        Store()[name] = nil
      elseif c.side == side or name == me then
        out[#out + 1] = { name = name, class = c.class, level = c.level or 0, me = name == me }
      end
    end
  end
  table.sort(out, function(a, b)
    if a.me ~= b.me then
      return a.me
    end
    if a.level ~= b.level then
      return a.level > b.level
    end
    return a.name < b.name
  end)
  return out
end

function G.Char(name)
  local c = Store()[name or ""]
  return type(c) == "table" and c or nil
end

function G.Forget(name)
  if name and Store()[name] and name ~= G.Me() then
    Store()[name] = nil
    ns.Fire("GEAR")
    return true
  end
end

-- The spec and setup the view scores a character for: the one picked in the view, else FLB's (yours live,
-- an alt's from its snapshot), else the class's first.
function G.SpecOf(name)
  local c = G.Char(name)
  if not c then
    return
  end
  local pick = c.pick or {}
  local spec, setup = pick.spec, pick.setup
  if not spec and name == G.Me() then
    spec, setup = FLBCall("GetSpec")
  end
  if not spec then
    spec, setup = c.spec, c.setup
  end
  if not spec then
    local specs = G.Specs(c.class)
    spec = specs and specs[1]
  end
  local setups = G.Setups(c.class, spec)
  local okSetup = false
  for _, s in ipairs(setups) do
    okSetup = okSetup or s == setup
  end
  if not okSetup then
    setup = setups[1]
  end
  if setup == "dualwield" and c.dw == false then
    setup = setups[1] ~= "dualwield" and setups[1] or "twohand"
  end
  return spec, setup
end

function G.Pick(name, spec, setup)
  local c = G.Char(name)
  if c then
    c.pick = (spec or setup) and { spec = spec, setup = setup } or nil
    ns.Fire("GEAR")
  end
end

-------------------------------------------------------------------------------
-- Item stats, scored with FLB's weights (the snapshot path)
-------------------------------------------------------------------------------

-- Forever reports a percent stat as a rating (its CombatRatings: 14 for 1% crit, 10 hit / haste / expertise,
-- 12 dodge, 15 parry, 5 block).
local PER_PCT = { CRIT = 14, HIT = 10, HASTE = 10, EXPERTISE = 10, DODGE = 12, PARRY = 15, BLOCK = 5 }
local PLAIN = {
  STRENGTH = "str", AGILITY = "agi", STAMINA = "sta", INTELLECT = "int", SPIRIT = "spi",
  ATTACK_POWER = "atkpwr", RANGED_ATTACK_POWER = "rgdatkpwr", FERAL_ATTACK_POWER = "feratkpwr",
  SPELL_POWER = "splpwr", SPELL_DAMAGE_DONE = "spldmg", SPELL_HEALING_DONE = "splheal", SPELL_PENETRATION = "splpen",
  MANA_REGENERATION = "manargn", POWER_REGEN0 = "manargn", HEALTH_REGEN = "healthrgn", DEFENSE_SKILL = "defrtng",
  BLOCK_VALUE = "block", DAMAGE_PER_SECOND = "dps", RESISTANCE0 = "armor",
}
local SCHOOL = { ARCANE = "arcsplpwr", FIRE = "firsplpwr", FROST = "frosplpwr", HOLY = "holsplpwr",
  NATURE = "natsplpwr", SHADOW = "shasplpwr" }

local statCache = {} -- link -> stats; emptied when a new fast scan replaces the offers (its links are new)
ns.Listen("GEAR_SCANNED", function()
  wipe(statCache)
end)

-- { key = value } in FLB's stat keys; percent stats as physCrit / spellCrit / physHit / spellHit / haste ... per 1%.
-- nil while the client doesn't have the item.
function G.Stats(link)
  local s = statCache[link]
  if s then
    return s
  end
  local raw = Lib.Call(GetItemStats, link)
  if type(raw) ~= "table" or not Lib.Readable(raw) then
    return nil
  end
  s = {}
  for k, v in pairs(raw) do
    v = Lib.Plain(v)
    if type(k) == "string" and type(v) == "number" then
      local n = k:gsub("^ITEM_MOD_", ""):gsub("_SHORT$", ""):gsub("_NAME$", "")
      local rating = n:gsub("_RATING$", "")
      local fam, kind = rating:match("^(%u+)_(%u+)$")
      if PLAIN[n] or PLAIN[rating] then
        local key = PLAIN[n] or PLAIN[rating]
        s[key] = (s[key] or 0) + v
      elseif PER_PCT[rating] then -- CRIT, HIT, HASTE, EXPERTISE, DODGE, PARRY, BLOCK: both kinds
        local pct = v / PER_PCT[rating]
        if rating == "CRIT" or rating == "HIT" then
          s["phys" .. rating] = math.max(s["phys" .. rating] or 0, pct)
          s["spell" .. rating] = math.max(s["spell" .. rating] or 0, pct)
        else
          s[rating] = (s[rating] or 0) + pct
        end
      elseif fam and PER_PCT[fam] and (fam == "CRIT" or fam == "HIT") then -- CRIT_MELEE, HIT_SPELL, ...
        local pct = v / PER_PCT[fam]
        local slot = kind == "SPELL" and "spell" or "phys"
        s[slot .. fam] = math.max(s[slot .. fam] or 0, pct)
      else
        for school, key in pairs(SCHOOL) do
          if n:find(school, 1, true) and (n:find("DAMAGE", 1, true) or n:find("POWER", 1, true)) then
            s[key] = (s[key] or 0) + v
          end
        end
      end
    end
  end
  statCache[link] = s
  return s
end

-- Whether a spec's weights make it a caster (spell power over attack power): its crit and hit come from spells.
local function Caster(w)
  local spell = math.max(w.splpwr or 0, w.spldmg or 0, w.splheal or 0)
  return spell > (w.atkpwr or 0) and spell > (w.str or 0) and spell > (w.agi or 0)
end

local PLAIN_KEYS = { "str", "agi", "sta", "int", "spi", "atkpwr", "rgdatkpwr", "feratkpwr", "splpen", "defrtng",
  "block", "armor", "manargn", "healthrgn" }

-- An item's score with weights `w`; hand: "mh", "oh" or "ranged" (whose DPS weight its weapon DPS takes).
function G.Score(w, s, hand)
  local v = 0
  for _, k in ipairs(PLAIN_KEYS) do
    if s[k] then
      v = v + s[k] * (w[k] or 0)
    end
  end
  if s.splpwr then
    v = v + s.splpwr * (w.splpwr or ((w.spldmg or 0) + (w.splheal or 0)))
  end
  if s.spldmg then
    v = v + s.spldmg * (w.spldmg or w.splpwr or 0)
  end
  if s.splheal then
    v = v + s.splheal * (w.splheal or w.splpwr or 0)
  end
  for _, key in pairs(SCHOOL) do
    if s[key] then
      v = v + s[key] * (w[key] or 0)
    end
  end
  local caster = Caster(w)
  local crit = caster and s.spellCRIT or s.physCRIT
  local hit = caster and s.spellHIT or s.physHIT
  v = v + (crit or 0) * (w.critPct or 0) + (hit or 0) * (w.hitPct or 0)
  v = v + (s.HASTE or 0) * (w.hastePct or 0) + (s.EXPERTISE or 0) * (w.expPct or 0)
  v = v + (s.DODGE or 0) * (w.dodgePct or 0) + (s.PARRY or 0) * (w.parryPct or 0) + (s.BLOCK or 0) * (w.blockPct or 0)
  if s.dps then
    local dw = hand == "oh" and w.ohDps or hand == "ranged" and w.rangedDps or w.dps
    v = v + s.dps * (dw or 0)
  end
  return math.max(0, v)
end

-------------------------------------------------------------------------------
-- Evaluation: one character, one spec, the current offers
-------------------------------------------------------------------------------

-- What may go in a group for a setup.
local function FitsHand(group, loc, setup, dw)
  if group == "mainhand" then
    if loc == "INVTYPE_2HWEAPON" then
      return setup == "twohand"
    end
    return (loc == "INVTYPE_WEAPON" or loc == "INVTYPE_WEAPONMAINHAND") and setup ~= "twohand"
  elseif group == "offhand" then
    if setup == "dualwield" then
      return dw and (loc == "INVTYPE_WEAPON" or loc == "INVTYPE_WEAPONOFFHAND")
    elseif setup == "shield" then
      return loc == "INVTYPE_SHIELD" or loc == "INVTYPE_HOLDABLE"
    elseif setup == "held" then
      return loc == "INVTYPE_HOLDABLE" or loc == "INVTYPE_SHIELD"
    end
    return false
  end
  return true
end

local function LineFor(spec, setup)
  local lines = FLBCall("GetSpecLines")
  if type(lines) ~= "table" then
    return nil
  end
  local first
  for i, l in ipairs(lines) do
    if type(l) == "table" and l.spec == spec then
      if l.setup == setup then
        return i
      end
      first = first or i
    end
  end
  return first
end

local job -- the evaluation running: { sig, name, ... }
local results = {} -- name -> the last finished result
local gen = 0 -- bumped when anything a result depends on changes

function G.Dirty()
  gen = gen + 1
  ns.Debounce("gearEval", 0.2, function()
    ns.Fire("GEAR_DIRTY")
  end)
end

local function Settings()
  return {
    max = ns.Get("upMaxPrice") or 0,
    min = ns.Get("upMinGain") or 0,
    rich = ns.Get("upRich"),
    vendorBack = ns.Get("upVendorBack"),
    strict = ns.Get("upStrictArmor"),
    ahead = (ns.char.upAhead or 0),
  }
end

-- A new evaluation's frame: which character, spec, setup, gear, how it's scored.
local function Begin(name)
  local c = G.Char(name)
  local api = G.FLB()
  if not (c and api) then
    return nil
  end
  local spec, setup = G.SpecOf(name)
  local me = name == G.Me()
  local r = { name = name, char = c, spec = spec, setup = setup, me = me, groups = {}, at = GetTime(),
    settings = Settings(), pending = 0, level = c.level or 1 }
  r.dw = c.dw
  if r.dw == nil then
    r.dw = GuessDW(c)
  end
  if me then
    r.level = UnitLevel("player")
    r.line = LineFor(spec, setup)
  end
  if r.line then
    r.mode = "line"
  else
    local w = FLBCall("GetWeights", c.class, spec, r.level, setup)
    if type(w) ~= "table" then
      return nil
    end
    r.mode, r.weights = "weights", w
  end
  -- what each slot holds now, and its score
  r.worn = {}
  for _, g in ipairs(G.GROUPS) do
    for _, slot in ipairs(g.slots) do
      local link = me and G.ShortLink(GetInventoryItemLink("player", slot)) or c.gear[slot]
      if link then
        local score
        if r.mode == "line" then
          score = FLBCall("ScoreItem", link, slot == 17, r.line)
        else
          local s = G.Stats(link)
          score = s and G.Score(r.weights, s, slot == 17 and "oh" or slot == 18 and "ranged" or "mh")
        end
        local _, _, _, loc = GetItemInfoInstant(link)
        r.worn[slot] = { link = link, score = type(score) == "number" and score or 0, loc = loc }
        if score == nil then
          r.pending = r.pending + 1
        end
      end
    end
  end
  for _, g in ipairs(G.GROUPS) do
    r.groups[g.key] = { key = g.key, options = {} }
  end
  return r
end

-- The score an upgrade in group `gk` is compared with, and the slot it replaces.
local function Base(r, gk, loc)
  local g = GROUP[gk]
  if #g.slots == 2 then
    local a, b = r.worn[g.slots[1]], r.worn[g.slots[2]]
    if not a then
      return 0, g.slots[1], true
    elseif not b then
      return 0, g.slots[2], true
    end
    if a.score <= b.score then
      return a.score, g.slots[1]
    end
    return b.score, g.slots[2]
  end
  local slot = g.slots[1]
  local w = r.worn[slot]
  if gk == "mainhand" and loc == "INVTYPE_2HWEAPON" then
    local oh = r.worn[17]
    local base = (w and w.score or 0) + ((w and w.loc ~= "INVTYPE_2HWEAPON" and oh) and oh.score or 0)
    return base, slot, not w
  end
  return w and w.score or 0, slot, not w
end

-- The same item already worn in the group's other slot (a unique ring or trinket can't be worn twice).
local function WornTwice(r, gk, id)
  local g = GROUP[gk]
  if #g.slots < 2 then
    return false
  end
  for _, slot in ipairs(g.slots) do
    local w = r.worn[slot]
    if w and U.LinkID(w.link) == id then
      return true
    end
  end
  return false
end

-- Judges one offer for result r: adds its options to r.groups.
local function Judge(r, key, o)
  local link = o.l
  local id, _, _, loc, _, classID, subID = GetItemInfoInstant(link)
  local gk = loc and LOC[loc]
  if not (id and gk) then
    return
  end
  local set = r.settings
  if set.max > 0 and o.p > set.max then
    return
  end
  local ok = Usable(r.char.class, r.level, classID, subID, loc, set.strict)
  if not ok then
    return
  end
  local name, _, quality, _, minLevel = GetItemInfo(link)
  if not name then
    r.pending = r.pending + 1
    return
  end
  minLevel = minLevel or 1
  if minLevel > r.level + set.ahead then
    return
  end
  local later = minLevel > r.level
  local targets = { gk }
  if loc == "INVTYPE_WEAPON" then
    targets[2] = "offhand"
  end
  for _, tg in ipairs(targets) do
    if FitsHand(tg, loc, r.setup, r.dw) and not WornTwice(r, tg, id) then
      local base, slot, empty = Base(r, tg, loc)
      local gain
      if r.mode == "line" then
        local g, loading = FLBCall("GetGain", link, r.line, later and { later = true } or nil)
        if loading then
          r.pending = r.pending + 1
        end
        gain = type(g) == "number" and g or nil
        if gain and tg == "offhand" and loc == "INVTYPE_WEAPON" then
          -- (FLB judges a one-hander for the hand it fits best: score it in the off hand against what's there)
          local s = FLBCall("ScoreItem", link, true, r.line)
          gain = type(s) == "number" and (s - base) or nil
        end
      else
        local s = G.Stats(link)
        if not s then
          r.pending = r.pending + 1
        else
          gain = G.Score(r.weights, s, tg == "offhand" and "oh" or tg == "ranged" and "ranged" or "mh") - base
        end
      end
      if gain and gain > 0 then
        local pct = base > 0 and gain / base or nil
        if empty or not pct or pct * 100 >= set.min then
          local vendor = U.Vendor(id) or 0
          local net = set.vendorBack and math.max(1, o.p - vendor) or o.p
          local opt = { key = key, link = link, id = id, name = name, quality = quality, price = o.p, n = o.n,
            gain = gain, pct = pct, empty = empty, base = base, slot = slot, later = later, minLevel = minLevel,
            net = net, perGold = gain / math.max(net, 1) * 10000, worn = r.worn[slot] and r.worn[slot].link,
            group = tg }
          local list = r.groups[tg].options
          list[#list + 1] = opt
        end
      end
    end
  end
end

local function Rank(r)
  local rich = r.settings.rich
  for _, g in pairs(r.groups) do
    table.sort(g.options, function(a, b)
      if rich then
        if a.gain ~= b.gain then
          return a.gain > b.gain
        end
        return a.price < b.price
      end
      if a.perGold ~= b.perGold then
        return a.perGold > b.perGold
      end
      return a.gain > b.gain
    end)
    g.best = g.options[1]
  end
  -- the standouts among the slots' picks: the biggest upgrade (by percent; an empty slot counts as a big one),
  -- and the best value (upgrade per gold)
  local big, val
  for _, gr in ipairs(G.GROUPS) do
    local b = r.groups[gr.key].best
    if b then
      local size = b.pct or 10
      if not big or size > (big.pct or 10) then
        big = b
      end
      if not val or b.perGold > val.perGold then
        val = b
      end
    end
  end
  r.biggest, r.bestValue = big, val
end

-- The evaluation's ticker: a slice of the offers each tick.
local pump = ns.Pump(0.02, function()
  local j = job
  if not j then
    return false
  end
  local n = 0
  while n < SLICE do
    local key, o = next(j.offers, j.cursor)
    j.cursor = key
    if key == nil then
      break
    end
    if type(o) == "table" and o.l and o.p then
      Judge(j.result, key, o)
    end
    n = n + 1
  end
  if j.cursor == nil then
    Rank(j.result)
    j.result.done = true
    results[j.result.name] = j.result
    job = nil
    ns.Fire("GEAR_RESULT", j.result.name)
    return false
  end
  return true
end)

local function Sig(name)
  local spec, setup = G.SpecOf(name)
  local s = Settings()
  return table.concat({ name, tostring(spec), tostring(setup), gen, ns.Scan.Stamp(), s.max, s.min,
    tostring(s.rich), tostring(s.vendorBack), tostring(s.strict), s.ahead }, "|")
end

-- The latest result for a character (it may be from older inputs while a new one is worked out), and whether
-- one is being worked out. nil, reason when nothing can be scored.
function G.Result(name)
  if not G.FLB() then
    return nil, "noflb"
  end
  if not G.Char(name) then
    return nil, "nochar"
  end
  local sig = Sig(name)
  local r = results[name]
  if (not r or r.sig ~= sig) and not (job and job.sig == sig) then
    local res = Begin(name)
    if not res then
      return r, "noweights"
    end
    res.sig = sig
    job = { sig = sig, result = res, offers = ns.Scan.Offers(), cursor = nil }
    pump.Start()
  end
  return r, (job and job.sig == sig) and "busy" or nil
end

-- A result's picks were judged with items still loading: once they arrive, judge again.
ns.Listen("ITEMS", function()
  for _, r in pairs(results) do
    if r.pending > 0 then
      G.Dirty()
      return
    end
  end
end)

-------------------------------------------------------------------------------
-- The budget plan: the most upgrade for a total budget, one pick per slot
-------------------------------------------------------------------------------

local BUCKETS = 240
local PER_GROUP = 12

-- { picks = { option, ... }, cost, gain } for budget (copper), or nil.
function G.Plan(r, budget)
  if not (r and budget and budget > 0) then
    return nil
  end
  local unit = budget / BUCKETS
  local dp = {}
  for b = 0, BUCKETS do
    dp[b] = 0
  end
  local choice = {} -- [groupIndex][bucket] = option chosen when reaching it
  local groups = {}
  for _, gr in ipairs(G.GROUPS) do
    local opts = {}
    for _, o in ipairs(r.groups[gr.key].options) do
      if o.price <= budget then
        opts[#opts + 1] = o
      end
    end
    table.sort(opts, function(a, b)
      return a.gain > b.gain
    end)
    for i = #opts, PER_GROUP + 1, -1 do
      opts[i] = nil
    end
    if #opts > 0 then
      groups[#groups + 1] = opts
    end
  end
  -- (two-handers and off hands don't mix: a two-hander's gain already counts against both hands)
  for gi, opts in ipairs(groups) do
    local nd, ch = {}, {}
    for b = 0, BUCKETS do
      nd[b], ch[b] = dp[b], nil
    end
    for _, o in ipairs(opts) do
      local cost = math.ceil(o.price / unit)
      for b = BUCKETS, cost, -1 do
        local v = dp[b - cost] + o.gain
        if v > nd[b] then
          nd[b], ch[b] = v, o
        end
      end
    end
    dp, choice[gi] = nd, ch
  end
  -- walk back from the best bucket
  local best, bestB = 0, 0
  for b = 0, BUCKETS do
    if dp[b] > best then
      best, bestB = dp[b], b
    end
  end
  if best <= 0 then
    return nil
  end
  local picks, cost, b = {}, 0, bestB
  for gi = #groups, 1, -1 do
    local o = choice[gi][b]
    if o then
      picks[#picks + 1] = o
      cost = cost + o.price
      b = b - math.ceil(o.price / unit)
    end
  end
  -- a two-hander picked with an off hand: keep the better of the two-hander alone or main + off hand
  local twoH, oh
  for i, o in ipairs(picks) do
    if o.group == "mainhand" and GetItemInfoInstant and select(4, GetItemInfoInstant(o.link)) == "INVTYPE_2HWEAPON" then
      twoH = i
    elseif o.group == "offhand" then
      oh = i
    end
  end
  if twoH and oh then
    cost = cost - picks[oh].price
    table.remove(picks, oh)
  end
  local gain = 0
  for _, o in ipairs(picks) do
    gain = gain + o.gain
  end
  table.sort(picks, function(a, c)
    return a.gain > c.gain
  end)
  return { picks = picks, cost = cost, gain = gain }
end

-- Shopping list wants for Buyer.Load: one of each pick, its variant.
function G.Wants(picks)
  local wants, n = {}, 0
  for _, o in ipairs(picks) do
    wants[o.key] = { id = o.id, variant = o.key, name = o.name, link = o.link, qty = 1, unit = o.price }
    n = n + 1
  end
  return wants, n
end

-------------------------------------------------------------------------------
-- Snapshots kept up to date
-------------------------------------------------------------------------------

local function Changed()
  ns.Debounce("gearSave", 1, function()
    G.SaveMe()
    G.Dirty()
  end)
end
for _, e in ipairs({ "PLAYER_EQUIPMENT_CHANGED", "PLAYER_LEVEL_UP", "PLAYER_ENTERING_WORLD" }) do
  ns.On(e, Changed)
end
for _, e in ipairs(Lib.TALENT_EVENTS or {}) do
  ns.On(e, Changed)
end
ns.Listen("LOGIN", Changed)
ns.Listen("SETTING", function(_, key)
  if type(key) == "string" and key:find("^up") then
    G.Dirty()
  end
end)

-- FLB says its answers may have changed (gear, spec lines, weights, items loaded): judge again. Registered once a
-- session (FLB keeps its listeners); quiet while the feature is off.
local flbHooked = false
ns.Listen("LOGIN", function()
  local api = G.FLB()
  if flbHooked or not (api and type(api.OnChanged) == "function") then
    return
  end
  flbHooked = true
  pcall(api.OnChanged, function()
    if ns.F._active then
      G.Dirty()
    end
  end)
end)
