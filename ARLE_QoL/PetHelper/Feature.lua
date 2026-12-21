-- Pet Helper: for hunters, which pet ability ranks your pet can have now,
-- which ones you still have to learn, and the nearest wild beasts that teach
-- them, with a map pin; a line on those beasts' tooltips; what each family
-- learns.
--
-- Design: the abilities, ranks and teaching beasts come from Petopia's Forever
-- pages (PetHelper/Data.lua, made by tools/petopia_data.py; "all rights
-- reserved", copied by the guild's choice 2026-12-21 and credited wherever it
-- shows). Where a beast stands comes from QuestieDB by its NPC ID
-- (ARLE.Bridge.QuestieDB.NpcSpawns, required); distance from C_Map's world
-- positions. What the hunter knows: Forever has no Beast Training craft list
-- any more (WhatsTraining's notes), so the pet trainer window (C_Trainer, type
-- Pet: every rank listed is one the hunter knows) and "You have learned"
-- system lines (a spell link) are read and kept per character (char.known).
-- What the pet knows: its spellbook (name + "Rank N"). Training points from
-- GetPetTrainingPoints where this client has it. Nothing is hooked; the
-- tooltip line is a TooltipDataProcessor Unit post-call (once a session,
-- quiet while off; GameTooltip only, never a secret GUID).
local ADDON, ns = ...
local ARLE = _G.ARLExtensions
if not ARLE then
  return
end
local Lib = ARLE.Lib
local D = ns.PetData

local REFRESH = 0.5         -- seconds; pet / spell events folded into one repaint
local MAX_TEACHERS = 12     -- teachers listed per rank in chat
local ALIASES = { owl = "birdofprey", owls = "birdofprey", birdsofprey = "birdofprey", wolves = "wolf",
  foxes = "fox" } -- UnitCreatureFamily name keys

local F = {
  id = "PetHelper",
  addon = ADDON,
  title = "Pet Helper",
  group = "QualityOfLife",
  command = "pet",
  commandHelp = "hunters: your pet's ability ranks, what to learn next and where to tame it",
  mainHelp = "opens or closes the Pet Helper window",
  description = "For hunters: shows which ability ranks your pet can learn at its level, which ones you still "
    .. "need to learn yourself, and the nearest wild beasts that teach them (with a map pin). Beasts that teach "
    .. "a rank get a line on their tooltip. Ability and beast data from Petopia (wow-petopia.com/forever).",
  options = {
    { type = "info", text = function(def) return def:GetStatus() end },
    { key = "tooltip", type = "boolean", label = "Say on a beast's tooltip which ranks it teaches", default = true,
      cmd = "tooltip" },
    { key = "tooltipKnown", type = "boolean", label = "Also on beasts teaching only ranks I already know",
      default = false },
    { key = "onlyMissing", type = "boolean", label = "Lists: hide ranks I already know", default = false,
      cmd = "missing" },
    { key = "levelsAhead", type = "range", label = "Also list beasts up to this many levels above me",
      min = 0, max = 10, step = 1, default = 0 },
    { key = "hideInCombat", type = "boolean", label = "Hide the window in combat (back after)", default = true },
    { key = "scale", type = "range", label = "Size (%)", min = 70, max = 150, step = 5, default = 100 },
    { key = "maxHeight", type = "range", label = "Tallest it gets (px)", min = 240, max = 800, step = 20,
      default = 460 },
    { type = "button", label = "Open Pet Helper", nocmd = true, run = function(def) def:Open(true) end },
    ARLE.Options.Preset.ResetPosition(),
  },
}

local P = {} -- the logic the window reads (ns.PetHelper)
ns.PetHelper = P
P.F = F
P.D = D

local hiddenForCombat = false
local pet = nil          -- the active pet, read on refresh
local worldMemo = {}     -- "<map>:<x>:<y>" -> { continent, x, y } | false
local tooltipLines = 0   -- shown this session (status)

-------------------------------------------------------------------------------
-- Names
-------------------------------------------------------------------------------

-- "Furious Howl" / "Mine!" -> "furioushowl" / "mine": Data.lua's keys.
local function Key(s)
  return type(s) == "string" and s:lower():gsub("[^a-z]", "") or nil
end
P.Key = Key

local function RankOf(sub)
  return type(sub) == "string" and tonumber(sub:match("(%d+)")) or nil
end

function P.IsHunter()
  return select(2, UnitClass("player")) == "HUNTER"
end

function P.Level()
  return UnitLevel("player") or 1
end

-- A family name as UnitCreatureFamily gives it -> Data.lua's family key.
function P.FamilyKey(name)
  local k = Key(Lib.Plain(name))
  if not k or k == "" then
    return nil
  end
  if D.FAMILIES[k] then
    return k
  end
  if ALIASES[k] then
    return ALIASES[k]
  end
  local single = k:gsub("s$", "")
  return D.FAMILIES[single] and single or nil
end

local SINGULAR = { ["Foxes"] = "Fox", ["Wolves"] = "Wolf", ["Birds of Prey"] = "Bird of Prey" }
function P.FamilyName(fam, plural)
  local f = D.FAMILIES[fam]
  if not f then
    return fam or "?"
  end
  if plural then
    return f.name
  end
  return SINGULAR[f.name] or (f.name:gsub("s$", ""))
end

-- Every ability a family learns (active first), as keys.
function P.FamilyAbilities(fam)
  local f = D.FAMILIES[fam]
  local out = {}
  if f then
    for _, k in ipairs(f.active or {}) do
      out[#out + 1] = k
    end
    for _, k in ipairs(f.passive or {}) do
      out[#out + 1] = k
    end
  end
  return out
end

function P.Icon(ability)
  local a = D.ABILITIES[ability]
  return a and a.icon and ("Interface\\Icons\\" .. a.icon) or "Interface\\Icons\\INV_Misc_QuestionMark"
end

function P.RankName(ability, rank)
  local a = D.ABILITIES[ability]
  return ("%s %d"):format(a and a.name or ability, rank)
end

-------------------------------------------------------------------------------
-- What the hunter knows (char.known[ability] = highest rank)
-------------------------------------------------------------------------------

local function Known()
  F.char.known = F.char.known or {}
  return F.char.known
end

function P.KnownRank(ability)
  return Known()[ability] or 0
end

function P.HasSeenTrainer()
  return F.char.knownAt ~= nil
end

local function Learn(ability, rank, why)
  if not (D.ABILITIES[ability] and rank) then
    return false
  end
  local known = Known()
  if (known[ability] or 0) < rank then
    known[ability] = rank
    F:Debug("you know %s %d (%s)", ability, rank, why)
    return true
  end
  return false
end

-- The pet trainer window: every service listed is a rank the hunter knows.
local function ReadTrainer()
  if not (C_Trainer and C_Trainer.GetTrainerType and Enum and Enum.TrainerType) then
    return
  end
  if Lib.Call(C_Trainer.GetTrainerType) ~= Enum.TrainerType.Pet then
    return
  end
  local n = Lib.Call(GetNumTrainerServices) or 0
  local read = 0
  for i = 1, n do
    local name, sub = Lib.Call(GetTrainerServiceInfo, i)
    local ability, rank = Key(name), RankOf(sub)
    if (not rank) and C_TooltipInfo and C_TooltipInfo.GetTrainerService then
      local data = Lib.Call(C_TooltipInfo.GetTrainerService, i)
      local id = Lib.Readable(data) and Lib.Plain(data.id)
      if id and C_Spell and C_Spell.GetSpellSubtext then
        rank = RankOf(Lib.Call(C_Spell.GetSpellSubtext, id))
      end
    end
    if ability and D.ABILITIES[ability] then
      Learn(ability, rank or 1, "pet trainer")
      read = read + 1
    end
  end
  F:Debug("pet trainer: %d services, %d pet ability ranks read", n, read)
  if read > 0 then
    F.char.knownAt = Lib.Now()
  end
end

-- "You have learned a new spell: [Claw (Rank 4)]" (Forever sends a link).
local learnPattern
local function OnSystem(_, _, msg)
  if type(msg) ~= "string" or Lib.IsSecret(msg) then
    return
  end
  learnPattern = learnPattern or (ERR_LEARN_SPELL_S and ERR_LEARN_SPELL_S:gsub("%%s", "(.+)"))
  local what = learnPattern and msg:match(learnPattern)
  if not what then
    return
  end
  local id = tonumber(what:match("|Hspell:(%d+)"))
  local name, sub
  if id then
    name = Lib.SpellName(id)
    sub = C_Spell and C_Spell.GetSpellSubtext and Lib.Call(C_Spell.GetSpellSubtext, id)
  end
  local text = what:match("%[(.-)%]") or what
  name = name or text:match("^(.-) %(") or text
  local rank = RankOf(sub) or RankOf(text:match("%((.-)%)"))
  local ability = Key(name)
  if ability and D.ABILITIES[ability] and Learn(ability, rank or 1, "learned") then
    F:Debounce("refresh", REFRESH, P.Refresh)
  end
end

-------------------------------------------------------------------------------
-- The active pet
-------------------------------------------------------------------------------

local function PetBook()
  local out = {}
  local count
  if C_SpellBook and C_SpellBook.HasPetSpells then
    count = Lib.Call(C_SpellBook.HasPetSpells)
  elseif HasPetSpells then
    count = Lib.Call(HasPetSpells)
  end
  count = tonumber(count) or 0
  local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Pet
  for i = 1, count do
    local name, sub
    if bank and C_SpellBook and C_SpellBook.GetSpellBookItemName then
      name, sub = Lib.Call(C_SpellBook.GetSpellBookItemName, i, bank)
    elseif GetSpellBookItemName then
      name, sub = Lib.Call(GetSpellBookItemName, i, "pet")
    end
    local ability = Key(name)
    if ability and D.ABILITIES[ability] then
      out[ability] = math.max(out[ability] or 0, RankOf(sub) or 1)
    end
  end
  return out, count
end

function P.ReadPet()
  if not UnitExists("pet") or not P.IsHunter() then
    pet = nil
    return nil
  end
  local family, familyId = Lib.Call(UnitCreatureFamily, "pet")
  local tp, spent = Lib.Call(GetPetTrainingPoints)
  local ranks, count = PetBook()
  pet = {
    name = Lib.Str(Lib.Call(UnitName, "pet")) or "your pet",
    familyName = Lib.Str(family),
    familyId = familyId,
    family = P.FamilyKey(family),
    level = Lib.Call(UnitLevel, "pet") or 1,
    tp = tonumber(tp), spent = tonumber(spent),
    ranks = ranks, bookCount = count,
  }
  return pet
end

function P.Pet()
  return pet
end

-------------------------------------------------------------------------------
-- Ranks and their sources
-------------------------------------------------------------------------------

-- The rank entry (Data.lua) of ability `ability`, number `rank`.
function P.Rank(ability, rank)
  local a = D.ABILITIES[ability]
  for _, r in ipairs(a and a.ranks or {}) do
    if r.rank == rank then
      return r
    end
  end
end

-- The highest rank a pet of `level` can use.
function P.BestRankFor(ability, level)
  local a = D.ABILITIES[ability]
  local best
  for _, r in ipairs(a and a.ranks or {}) do
    if (r.petLevel or 99) <= level and (not best or r.rank > best.rank) then
      best = r
    end
  end
  return best
end

-- The next rank above `level`'s best.
function P.NextRank(ability, level)
  local a = D.ABILITIES[ability]
  local next
  for _, r in ipairs(a and a.ranks or {}) do
    if (r.petLevel or 99) > level and (not next or r.rank < next.rank) then
      next = r
    end
  end
  return next
end

-- How a rank is learned: "trainer", "tame", "unknown".
function P.Source(r)
  if r.trainer then
    return "trainer"
  end
  if r.teachers and #r.teachers > 0 then
    return "tame"
  end
  return "unknown"
end

-- One row per ability of the pet's family:
--   { ability, best (rank entry), petRank, known, state, next }
-- state: "ok" (the pet has the best rank), "train" (you know it: teach it),
-- "trainer" (learn it at the pet trainer), "tame" (tame a teacher),
-- "unknown" (no known source), "none" (no rank at this level yet).
function P.Plan(p)
  p = p or pet
  local out = {}
  if not (p and p.family) then
    return out
  end
  for _, ability in ipairs(P.FamilyAbilities(p.family)) do
    local best = P.BestRankFor(ability, p.level)
    local row = { ability = ability, best = best, petRank = p.ranks[ability] or 0, known = P.KnownRank(ability),
      next = P.NextRank(ability, p.level) }
    if not best then
      row.state = "none"
    elseif row.petRank >= best.rank then
      row.state = "ok"
    elseif row.known >= best.rank then
      row.state = "train"
    else
      row.state = P.Source(best)
    end
    out[#out + 1] = row
  end
  return out
end

function P.Counts(plan)
  local c = { train = 0, tame = 0, trainer = 0, ok = 0 }
  for _, row in ipairs(plan or {}) do
    if c[row.state] then
      c[row.state] = c[row.state] + 1
    end
  end
  return c
end

-------------------------------------------------------------------------------
-- Where: beasts and distance
-------------------------------------------------------------------------------

local function World(map, x, y)
  local k = map .. ":" .. x .. ":" .. y
  local w = worldMemo[k]
  if w == nil then
    w = false
    if C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D then
      local cont, pos = Lib.Call(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(x / 100, y / 100))
      if cont and pos and pos.GetXY then
        local wx, wy = pos:GetXY()
        w = { cont, wx, wy }
      end
    end
    worldMemo[k] = w
  end
  return w or nil
end

-- The player's world position: { continent, x, y } or nil.
function P.Here()
  if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then
    return nil
  end
  local map = Lib.Call(C_Map.GetBestMapForUnit, "player")
  local pos = map and Lib.Call(C_Map.GetPlayerMapPosition, map, "player")
  if not (pos and pos.GetXY) then
    return nil
  end
  local x, y = pos:GetXY()
  if not (x and y) then
    return nil
  end
  local cont, wpos = Lib.Call(C_Map.GetWorldPosFromMapPos, map, pos)
  if not (cont and wpos and wpos.GetXY) then
    return nil
  end
  local wx, wy = wpos:GetXY()
  return { cont, wx, wy, map = map }
end

-- The nearest spawn of beast `id` to `here`: spawn, yards (nil when on
-- another continent or unknown).
function P.Nearest(id, here)
  local spawns = ARLE.Bridge.QuestieDB.NpcSpawns(id)
  if not spawns then
    return nil
  end
  if not here then
    return spawns[1]
  end
  local best, bestD
  for _, s in ipairs(spawns) do
    local w = World(s.map, s.x, s.y)
    if w and w[1] == here[1] then
      local d = math.sqrt((w[2] - here[2]) ^ 2 + (w[3] - here[3]) ^ 2)
      if not bestD or d < bestD then
        best, bestD = s, d
      end
    end
  end
  return best or spawns[1], bestD
end

-- Can the hunter tame it now (its lowest level up to yours)?
function P.Tameable(b)
  return (b.min or 1) <= P.Level()
end

-- Teachers of a rank, sorted: tameable first, then nearest, then level
-- closest to yours. Each: { id, beast, spawn, yards, tameable }.
function P.Teachers(r, here)
  local out = {}
  local lvl = P.Level()
  local ahead = tonumber(F.db.levelsAhead) or 0
  here = here or P.Here()
  for _, id in ipairs(r and r.teachers or {}) do
    local b = D.BEASTS[id]
    if b and (b.min or 1) <= lvl + ahead then
      local spawn, yards = P.Nearest(id, here)
      out[#out + 1] = { id = id, beast = b, spawn = spawn, yards = yards, tameable = P.Tameable(b) }
    end
  end
  table.sort(out, function(a, b)
    if a.tameable ~= b.tameable then
      return a.tameable
    end
    if (a.yards ~= nil) ~= (b.yards ~= nil) then
      return a.yards ~= nil
    end
    if a.yards and b.yards and a.yards ~= b.yards then
      return a.yards < b.yards
    end
    local da, db = math.abs((a.beast.max or 0) - lvl), math.abs((b.beast.max or 0) - lvl)
    if da ~= db then
      return da < db
    end
    return a.id < b.id
  end)
  return out
end

-- How many teachers a rank has above your level + levelsAhead (left out).
function P.HiddenTeachers(r)
  local n, lvl = 0, P.Level() + (tonumber(F.db.levelsAhead) or 0)
  for _, id in ipairs(r and r.teachers or {}) do
    local b = D.BEASTS[id]
    if b and (b.min or 1) > lvl then
      n = n + 1
    end
  end
  return n
end

function P.Distance(yards)
  if not yards then
    return nil
  end
  if yards < 100 then
    return "nearby"
  end
  if yards < 1000 then
    return ("%d yd"):format(math.floor(yards / 10 + 0.5) * 10)
  end
  return ("%.1fk yd"):format(yards / 1000)
end

function P.BeastLine(b)
  local lvl = b.min == b.max and tostring(b.min or "?") or ("%s-%s"):format(b.min or "?", b.max or "?")
  local tags = {}
  if b.rare then
    tags[#tags + 1] = "Rare"
  end
  if b.elite then
    tags[#tags + 1] = "Elite"
  end
  if b.instance then
    tags[#tags + 1] = b.instance == "raid" and "Raid" or "Dungeon"
  end
  return lvl, table.concat(tags, " "), b.zone or "?"
end

function P.Pin(t)
  local b = t.beast
  local s = t.spawn
  if not s then
    F:Print(("%s: %s (no map position known; Petopia lists it there)."):format(b.name, b.zone or "?"))
    return
  end
  local where = ("%s, %s (%.0f, %.0f)"):format(b.name, b.zone or "?", s.x, s.y)
  if Lib.MapPin(s.map, s.x, s.y) then
    F:Print("map pin set: " .. where .. ".")
  else
    F:Print(where .. ".")
  end
end

-- Ranks beast `id` teaches: { { ability, rank } }.
local teaches
function P.Teaches(id)
  if not teaches then
    teaches = {}
    for ability, a in pairs(D.ABILITIES) do
      for _, r in ipairs(a.ranks or {}) do
        for _, nid in ipairs(r.teachers or {}) do
          teaches[nid] = teaches[nid] or {}
          table.insert(teaches[nid], { ability = ability, rank = r.rank })
        end
      end
    end
    for _, list in pairs(teaches) do
      table.sort(list, function(a, b)
        if a.ability ~= b.ability then
          return a.ability < b.ability
        end
        return a.rank < b.rank
      end)
    end
  end
  return teaches[id]
end

-------------------------------------------------------------------------------
-- The tooltip line
-------------------------------------------------------------------------------

local function NpcIdFromGuid(guid)
  if type(guid) ~= "string" or Lib.IsSecret(guid) then
    return nil
  end
  local kind, _, _, _, _, id = strsplit("-", guid)
  if kind == "Creature" then
    return tonumber(id)
  end
end

local function AddLines(tt, id)
  local list = P.Teaches(id)
  if not list then
    return
  end
  local parts, anyNew = {}, false
  for _, t in ipairs(list) do
    local new = P.KnownRank(t.ability) < t.rank
    anyNew = anyNew or new
    local name = P.RankName(t.ability, t.rank)
    parts[#parts + 1] = new and ("|cff66ff66" .. name .. "|r") or ("|cff999999" .. name .. "|r")
  end
  if not anyNew and not F.db.tooltipKnown then
    return
  end
  tt:AddLine("Teaches " .. table.concat(parts, ", "), 1, 0.82, 0, true)
  local b = D.BEASTS[id]
  if anyNew then
    if b and (b.min or 1) > P.Level() then
      tt:AddLine(("Too high to tame (you need level %d)"):format(b.min), 1, 0.4, 0.3)
    elseif not P.HasSeenTrainer() then
      tt:AddLine("Green: new to you, as far as ARL knows (open your pet trainer once)", 0.6, 0.6, 0.6, true)
    else
      tt:AddLine("Green: a rank you don't know yet. Tame it and let it fight to learn it", 0.6, 0.6, 0.6, true)
    end
  end
  tt:Show()
  tooltipLines = tooltipLines + 1
end

local installed = false
local function Install()
  if installed then
    return
  end
  installed = true
  if not (TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType) then
    F:Debug("no TooltipDataProcessor: no lines on beasts")
    return
  end
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tt, data)
    if not F._active or tt ~= GameTooltip or not F.db.tooltip or not P.IsHunter() then
      return
    end
    if type(data) ~= "table" or Lib.IsSecret(data) then
      return
    end
    local id = NpcIdFromGuid(data.guid)
    if id and D.BEASTS[id] then
      ARLE.Debug.Call(F, AddLines, tt, id)
    end
  end)
end

-------------------------------------------------------------------------------
-- The window
-------------------------------------------------------------------------------

function P.Refresh()
  P.ReadPet()
  if ns.PetHelperUI and ns.PetHelperUI.IsShown() then
    ns.PetHelperUI.Paint()
  end
end

function F:Open(force)
  local ui = ns.PetHelperUI
  if ui.IsShown() and not force then
    ui.Hide()
    return
  end
  P.ReadPet()
  ui.Show()
end

function F:OnResetPosition()
  ns.PetHelperUI.Place()
end

-------------------------------------------------------------------------------
-- Chat commands
-------------------------------------------------------------------------------

local function FindAbility(text)
  local k = Key(text or "")
  if not k or k == "" then
    return nil
  end
  local rank = tonumber((text or ""):match("(%d+)%s*$"))
  k = k:gsub("rank$", "")
  if D.ABILITIES[k] then
    return k, rank
  end
  for key, a in pairs(D.ABILITIES) do
    if key:find(k, 1, true) or Key(a.name):find(k, 1, true) then
      return key, rank
    end
  end
end

local function Where(self, rest)
  local ability, rank = FindAbility(rest)
  if not ability then
    self:Print("usage: /arl pet where <ability> [rank], e.g. /arl pet where claw 4")
    return
  end
  local r
  if rank then
    r = P.Rank(ability, rank)
  else
    local known = P.KnownRank(ability)
    r = P.Rank(ability, known + 1) or P.Rank(ability, known)
  end
  if not r then
    self:Print(("%s has no rank %s."):format(D.ABILITIES[ability].name, tostring(rank)))
    return
  end
  local name = P.RankName(ability, r.rank)
  local src = P.Source(r)
  if src == "trainer" then
    self:Print(("%s is learned at a pet trainer (pet level %d, %d TP)."):format(name, r.petLevel or 0, r.tp or 0))
    return
  elseif src == "unknown" then
    self:Print(name .. ": no known source yet (Petopia).")
    return
  end
  local list = P.Teachers(r)
  self:Print(("%s (pet level %d, %d TP): %d beasts you can reach teach it%s."):format(name, r.petLevel or 0,
    r.tp or 0, #list, P.HiddenTeachers(r) > 0 and (", " .. P.HiddenTeachers(r) .. " more above your level") or ""))
  for i = 1, math.min(#list, MAX_TEACHERS) do
    local t = list[i]
    local lvl, tags, zone = P.BeastLine(t.beast)
    print(("   %s (%s%s) · %s%s"):format(t.beast.name, lvl, tags ~= "" and (" " .. tags) or "", zone,
      t.yards and (" · " .. P.Distance(t.yards)) or ""))
  end
end

local function Dump(self)
  local p = P.ReadPet()
  self:Print("what the game says:")
  print(("   class %s, level %d; pet trainer read: %s"):format(select(2, UnitClass("player")) or "?", P.Level(),
    F.char.knownAt and date("%Y-%m-%d %H:%M", F.char.knownAt) or "never"))
  if not p then
    print("   no pet out")
  else
    print(("   pet %s: family %s (id %s) -> %s, level %d, training points %s (spent %s), %d spellbook entries"):format(
      p.name, tostring(p.familyName), tostring(p.familyId), tostring(p.family), p.level, tostring(p.tp),
      tostring(p.spent), p.bookCount or 0))
    local have = {}
    for k, v in pairs(p.ranks) do
      have[#have + 1] = P.RankName(k, v)
    end
    table.sort(have)
    print("   pet knows: " .. (#have > 0 and table.concat(have, ", ") or "nothing ARL recognises"))
  end
  local known = {}
  for k, v in pairs(Known()) do
    known[#known + 1] = P.RankName(k, v)
  end
  table.sort(known)
  print("   you know: " .. (#known > 0 and table.concat(known, ", ") or "nothing recorded (open your pet trainer)"))
  print(("   APIs: GetPetTrainingPoints %s, C_Trainer %s, C_SpellBook.HasPetSpells %s, GetWorldPosFromMapPos %s"):format(
    tostring(GetPetTrainingPoints ~= nil), tostring(C_Trainer ~= nil),
    tostring(C_SpellBook ~= nil and C_SpellBook.HasPetSpells ~= nil),
    tostring(C_Map ~= nil and C_Map.GetWorldPosFromMapPos ~= nil)))
end

F.commands = {
  { name = "where", args = "<ability> [rank]", help = "the nearest beasts that teach an ability's next rank (or that rank)",
    run = Where },
  { name = "dump", help = "says what the game reports about you and your pet (for bug reports)", always = true,
    run = Dump },
  { name = "forget", help = "forgets the ranks recorded for you (read again at the pet trainer)", run = function(self)
    F.char.known, F.char.knownAt = {}, nil
    self:Print("forgot your known ranks. Open your pet trainer to read them again.")
    P.Refresh()
  end },
}

-------------------------------------------------------------------------------
-- Enable / disable
-------------------------------------------------------------------------------

function F:OnEnable()
  hiddenForCombat = false
  teaches = nil
  if not P.IsHunter() then
    return
  end
  Install()
  local function Later()
    self:Debounce("refresh", REFRESH, P.Refresh)
  end
  self:OnUnit("UNIT_PET", "player", Later)
  self:On("PET_BAR_UPDATE", Later)
  self:On("SPELLS_CHANGED", Later)
  self:On("PLAYER_LEVEL_UP", Later)
  self:On("ZONE_CHANGED_NEW_AREA", Later)
  self:On("PET_TRAINING_POINTS_UPDATE", Later) -- (skipped where this client lacks it)
  self:OnUnit("UNIT_LEVEL", "pet", Later)
  self:On("TRAINER_SHOW", function()
    ReadTrainer()
    Later()
  end)
  self:On("TRAINER_UPDATE", function()
    self:Debounce("trainer", 0.3, function()
      ReadTrainer()
      P.Refresh()
    end)
  end)
  self:On("CHAT_MSG_SYSTEM", OnSystem)
  self:On("PLAYER_REGEN_DISABLED", function()
    if self.db.hideInCombat and ns.PetHelperUI.IsShown() then
      hiddenForCombat = true
      ns.PetHelperUI.Hide()
    end
  end)
  self:On("PLAYER_REGEN_ENABLED", function()
    if hiddenForCombat then
      hiddenForCombat = false
      P.ReadPet()
      ns.PetHelperUI.Show()
    end
  end)
  Later()
end

function F:OnDisable()
  ns.PetHelperUI.Hide()
end

function F:OnOptionChanged()
  P.Refresh()
end

function F:GetStatus()
  if not D or not D.ABILITIES then
    return "Active · the pet data didn't load"
  end
  if not P.IsHunter() then
    return "Active · only for hunters"
  end
  local p = pet or P.ReadPet()
  local trainer = P.HasSeenTrainer() and "" or " · open your pet trainer once so ARL knows your ranks"
  if not p then
    return "Active · no pet out" .. trainer
  end
  if not p.family then
    return ("Active · %s (%s) isn't a family Petopia lists"):format(p.name, p.familyName or "?") .. trainer
  end
  local c = P.Counts(P.Plan(p))
  return ("Active · %s, %s level %d: %d rank%s to teach, %d to tame, %d at the pet trainer"):format(p.name,
    P.FamilyName(p.family), p.level, c.train, c.train == 1 and "" or "s", c.tame, c.trainer) .. trainer
end

function F:ReportDetails()
  local p = P.ReadPet()
  local lines = { ("Data from %s, built %s; tooltip lines this session: %d"):format(D.SOURCE, D.BUILT, tooltipLines) }
  if p then
    lines[#lines + 1] = ("Pet %s: family %s -> %s, level %d, TP %s, book %d"):format(p.name, tostring(p.familyName),
      tostring(p.family), p.level, tostring(p.tp), p.bookCount or 0)
    for _, row in ipairs(P.Plan(p)) do
      lines[#lines + 1] = ("  %-20s pet %d, you %d, best %s: %s"):format(row.ability, row.petRank, row.known,
        row.best and row.best.rank or "-", row.state)
    end
  else
    lines[#lines + 1] = "No pet out"
  end
  return lines
end

ARLE:RegisterModule(F)
