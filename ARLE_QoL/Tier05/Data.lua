-- Tier 0.5 Guide: the chain's data (our own words and tables).
--
-- Written 2026-12-03 from Forever's QuestieDB data (quest IDs, givers, what
-- each quest asks for, who drops what), the Forever guides (Conquest Capped,
-- Method, Warcraft Tavern's Forever guide: Executor Asharell, spec choices,
-- off-spec pieces at Deliana / Mokvar, class-based relics) and the Classic
-- ones (warcraft.wiki.gg). Facts only; no other guide's text is copied.
--
--   T.NPC / T.PLACE   key -> { name, map (uiMapID), x, y, zone, note }
--   T.D1[class]       slot -> { itemID, where it drops }   (Tier 0 = Dungeon Set 1)
--   T.SETS[class]     { name, icon (item), specs }
--   T.STEPS           in chain order; each:
--     name, stage (0 = getting ready), icon (item ID or T.ICON key),
--     q     quest IDs: a list, or { A = ..., H = ... }, or per class
--           ({ A = { DRUID = { classic, forever } } }); every copy counts
--     from / to  NPC keys (or { A = key, H = key })
--     cost  copper paid along the step; group  "solo" / 3 / 5 / 10
--     sum   one line: what this step is
--     tips  { text, more (tooltip), icon, item / count, piece (a Tier 0
--           slot), gold, rep = { factionID, standing }, level, at (NPC /
--           place key), classes / side (only for those) }
--     variants (Bodley's four-way steps) { { q, classes (Forever's usual
--           pick), name, tips }, ... }
local _, ns = ...

local T = {}
ns.Tier05 = T

local function G(n)
  return n * 10000
end

local function Set(...)
  local s = {}
  for _, c in ipairs({ ... }) do
    s[c] = true
  end
  return s
end

T.ICON = {
  skull = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull",
  dungeon = "Interface\\Minimap\\Dungeon",
  map = "Interface\\Icons\\INV_Misc_Map_01",
  coin = "Interface\\Icons\\INV_Misc_Coin_02",
  group = "Interface\\Icons\\Achievement_GuildPerk_EverybodysFriend",
  warn = "Interface\\DialogFrame\\UI-Dialog-Icon-AlertNew",
  clock = "Interface\\Icons\\INV_Misc_PocketWatch_01",
  rep = "Interface\\Icons\\INV_Jewelry_Talisman_07",
  craft = "Interface\\Icons\\Trade_BlackSmithing",
  ah = "Interface\\Icons\\INV_Misc_Coin_17",
  level = "Interface\\Icons\\Spell_Holy_SealOfWisdom",
  spec = "Interface\\Icons\\INV_Misc_Bag_10",
  available = "Interface\\GossipFrame\\AvailableQuestIcon",
  active = "Interface\\GossipFrame\\ActiveQuestIcon",
  ghost = "Interface\\Icons\\Spell_Shadow_Haunting",
  tip = "Interface\\Icons\\INV_Misc_Note_01",
}

-- uiMapIDs (Classic's numbering, which Forever uses).
local IF, ORG, TANARIS, WSPRING, SILITHUS, BSTEPPES = 1455, 1454, 1446, 1452, 1451, 1428
local EPL, WPL, HILLSBRAD, DUSTWALLOW, EK, KALIMDOR = 1423, 1422, 1424, 1445, 1415, 1414

T.NPC = {
  deliana = { name = "Deliana", map = IF, x = 43.5, y = 52.7, zone = "Ironforge",
    note = "In the throne room of Ironforge. Forever has two Deliana copies standing together; either one works." },
  mokvar = { name = "Mokvar", map = ORG, x = 35.0, y = 38.3, zone = "Orgrimmar",
    note = "In Orgrimmar. Forever has two Mokvar copies standing together; either one works." },
  mux = { name = "Mux Manascrambler", map = TANARIS, x = 52.5, y = 27.2, zone = "Gadgetzan",
    note = "A goblin in Gadgetzan, Tanaris." },
  viel = { name = "Vi'el", map = WSPRING, x = 58.9, y = 78.4, zone = "Winterspring",
    note = "An imp merchant in the first cave of Darkwhisper Gorge, south Winterspring. Level 60 demons on the way." },
  anthion = { name = "Anthion Harmon", map = EPL, x = 26.1, y = 11.3, zone = "Stratholme gate",
    note = "A ghost by Stratholme's main gate, Eastern Plaguelands. You only see him with the Extra-Dimensional "
      .. "Ghost Revealer in your bags." },
  falrin = { name = "Falrin Treeshaper", map = KALIMDOR, x = 43.4, y = 66.5, zone = "Dire Maul",
    note = "Inside Dire Maul, in the Athenaeum (the library). Most groups go in by the North door with a "
      .. "Crescent Key." },
  bodley = { name = "Bodley", map = EK, x = 48.9, y = 63.9, zone = "Blackrock Mountain",
    note = "A ghost inside Blackrock Mountain, by the Blackrock Spire door. You only see him with the "
      .. "Extra-Dimensional Ghost Revealer in your bags." },
  breechlock = { name = "Quartermaster Miranda Breechlock", map = EPL, x = 81.6, y = 60.0, zone = "Light's Hope",
    note = "Argent Dawn quartermaster at Light's Hope Chapel. Also: Argent Quartermaster Lightspark at Chillwind "
      .. "Camp, Western Plaguelands (42.8, 83.7)." },
}

T.PLACE = {
  blood = { name = "Frostsabers and Shardtooth bears", map = WSPRING, x = 50.0, y = 11.0, zone = "Winterspring" },
  venom = { name = "Scorpids and spiders", map = SILITHUS, x = 36.7, y = 62.7, zone = "Silithus" },
  ash = { name = "Volcanic Ash piles", map = BSTEPPES, x = 50.4, y = 35.2, zone = "Burning Steppes" },
  southwind = { name = "Southwind Village", map = SILITHUS, x = 62.6, y = 52.8, zone = "Silithus" },
  highborne = { name = "Lake Kel'Theril", map = WSPRING, x = 53.3, y = 43.8, zone = "Winterspring" },
  corin = { name = "Corin's Crossing", map = EPL, x = 59.6, y = 69.0, zone = "Eastern Plaguelands" },
  bokk = { name = "Magma Lord Bokk", map = BSTEPPES, x = 35.4, y = 57.7, zone = "Burning Steppes" },
  strat = { name = "Stratholme (main gate)", map = EPL, x = 26.1, y = 11.3, zone = "Eastern Plaguelands" },
  scholo = { name = "Scholomance", map = WPL, x = 69.4, y = 73.2, zone = "Caer Darrow" },
  dm = { name = "Dire Maul", map = KALIMDOR, x = 43.4, y = 66.5, zone = "Feralas" },
  brm = { name = "Blackrock Mountain", map = EK, x = 48.1, y = 62.4, zone = "Searing Gorge / Burning Steppes" },
  asharell = { name = "Executor Asharell's cave", map = BSTEPPES, x = 73.0, y = 67.5, zone = "Burning Steppes" },
  hive = { name = "Hive'Regal", map = SILITHUS, x = 57.6, y = 82.8, zone = "Silithus" },
  frostwhisper = { name = "Frostwhisper Gorge", map = WSPRING, x = 61.4, y = 68.3, zone = "Winterspring" },
  tyr = { name = "Tyr's Hand", map = EPL, x = 86.4, y = 84.9, zone = "Eastern Plaguelands" },
  purgation = { name = "Purgation Isle", map = HILLSBRAD, x = 19.7, y = 76.9, zone = "Hillsbrad Foothills" },
  alcaz = { name = "Alcaz Island", map = DUSTWALLOW, x = 75.5, y = 18.2, zone = "Dustwallow Marsh" },
}

-------------------------------------------------------------------------------
-- Tier 0 pieces (what each turn-in takes) and the sets
-------------------------------------------------------------------------------

T.SLOTS = {
  wrist = "Bracers", waist = "Belt", hands = "Gloves", feet = "Boots", legs = "Legs", shoulder = "Shoulders",
  head = "Helm", chest = "Chest",
}
T.SLOT_ORDER = { "wrist", "waist", "hands", "feet", "legs", "shoulder", "head", "chest" }

local BOE_STRAT = "Bind on Equip: Stratholme trash, or the Auction House"
local BOE_BRS = "Bind on Equip: Blackrock Spire trash, or the Auction House"
local BOE_SCHOLO = "Bind on Equip: Scholomance trash, or the Auction House"
local BARON = "Baron Rivendare, Stratholme"
local GANDLING = "Darkmaster Gandling, Scholomance"
local DRAKK = "General Drakkisath, Upper Blackrock Spire"

T.D1 = {
  DRUID = {
    wrist = { 16714, BOE_STRAT }, waist = { 16716, "Bind on Equip: Scholomance and Blackrock Spire, or the AH" },
    hands = { 16717, BOE_STRAT }, feet = { 16715, "Mother Smolderweb, Lower Blackrock Spire" },
    legs = { 16719, BARON }, shoulder = { 16718, "Gizrul the Slavener, Lower Blackrock Spire" },
    head = { 16720, GANDLING }, chest = { 16706, DRAKK } },
  HUNTER = {
    wrist = { 16681, "Bind on Equip: Stratholme and Blackrock Spire, or the AH" }, waist = { 16680, BOE_BRS },
    hands = { 16676, "War Master Voone, Lower Blackrock Spire (or the AH)" },
    feet = { 16675, "Nerub'enkan, Stratholme" }, legs = { 16678, BARON },
    shoulder = { 16679, "Overlord Wyrmthalak, Lower Blackrock Spire" },
    head = { 16677, GANDLING }, chest = { 16674, DRAKK } },
  MAGE = {
    wrist = { 16683, BOE_BRS }, waist = { 16685, "Bind on Equip: Stratholme and Blackrock Spire, or the AH" },
    hands = { 16684, BOE_SCHOLO }, feet = { 16682, "Hearthsinger Forresten (a rare), Stratholme" },
    legs = { 16687, BARON }, shoulder = { 16689, "Ras Frostwhisper, Scholomance" },
    head = { 16686, GANDLING }, chest = { 16688, DRAKK } },
  PALADIN = {
    wrist = { 16722, BOE_STRAT }, waist = { 16723, BOE_STRAT },
    hands = { 16724, "Timmy the Cruel, Stratholme (or the AH)" },
    feet = { 16725, "Balnazzar, Stratholme" }, legs = { 16728, BARON },
    shoulder = { 16729, "The Beast, Upper Blackrock Spire" },
    head = { 16727, GANDLING }, chest = { 16726, DRAKK } },
  PRIEST = {
    wrist = { 16697, BOE_STRAT }, waist = { 16696, BOE_BRS },
    hands = { 16692, "Archivist Galford, Stratholme (or the AH)" },
    feet = { 16691, "Maleki the Pallid, Stratholme" }, legs = { 16694, BARON },
    shoulder = { 16695, "Solakar Flamewreath, Upper Blackrock Spire" },
    head = { 16693, GANDLING }, chest = { 16690, DRAKK } },
  ROGUE = {
    wrist = { 16710, BOE_SCHOLO }, waist = { 16713, BOE_BRS },
    hands = { 16712, "Shadow Hunter Vosh'gajin, Lower Blackrock Spire (or the AH)" },
    feet = { 16711, "Rattlegore, Scholomance" }, legs = { 16709, BARON },
    shoulder = { 16708, "Cannon Master Willey, Stratholme" },
    head = { 16707, GANDLING }, chest = { 16721, DRAKK } },
  SHAMAN = {
    wrist = { 16671, BOE_STRAT }, waist = { 16673, BOE_BRS },
    hands = { 16672, "Pyroguard Emberseer, Upper Blackrock Spire (or the AH)" },
    feet = { 16670, "Highlord Omokk, Lower Blackrock Spire" }, legs = { 16668, BARON },
    shoulder = { 16669, "Gyth, Upper Blackrock Spire" },
    head = { 16667, GANDLING }, chest = { 16666, DRAKK } },
  WARLOCK = {
    wrist = { 16703, BOE_BRS }, waist = { 16702, BOE_STRAT }, hands = { 16705, BOE_SCHOLO },
    feet = { 16704, "Baroness Anastari, Stratholme" }, legs = { 16699, BARON },
    shoulder = { 16701, "Jandice Barov, Scholomance" },
    head = { 16698, GANDLING }, chest = { 16700, DRAKK } },
  WARRIOR = {
    wrist = { 16735, BOE_BRS }, waist = { 16736, "Bind on Equip: Blackrock Spire and Stratholme, or the AH" },
    hands = { 16737, "Ramstein the Gorger, Stratholme (or the AH)" },
    feet = { 16734, "Kirtonos the Herald, Scholomance" }, legs = { 16732, BARON },
    shoulder = { 16733, "Warchief Rend Blackhand, Upper Blackrock Spire" },
    head = { 16731, GANDLING }, chest = { 16730, DRAKK } },
}

T.SETS = {
  DRUID = { name = "Feralheart Raiment", icon = 22113, specs = "Balance, Feral, Feral tank, Restoration" },
  HUNTER = { name = "Beastmaster Armor", icon = 22060 },
  MAGE = { name = "Sorcerer's Regalia", icon = 22069 },
  PALADIN = { name = "Soulforge Armor", icon = 22089, specs = "Holy, Protection, Retribution" },
  PRIEST = { name = "Vestments of the Virtuous", icon = 22083, specs = "Holy, Shadow" },
  ROGUE = { name = "Darkmantle Armor", icon = 22009 },
  SHAMAN = { name = "The Five Thunders", icon = 22102, specs = "Elemental, Enhancement, Restoration" },
  WARLOCK = { name = "Deathmist Raiment", icon = 22075 },
  WARRIOR = { name = "Battlegear of Heroism", icon = 21997, specs = "Arms/Fury, Protection" },
}

T.STAGES = {
  [0] = { name = "Getting ready", icon = "level" },
  { name = "Bracers", slots = { "wrist" } },
  { name = "Belt and gloves", slots = { "waist", "hands" } },
  { name = "Boots, legs and shoulders", slots = { "feet", "legs", "shoulder" } },
  { name = "Helm and chest", slots = { "head", "chest" } },
}

-------------------------------------------------------------------------------
-- Quest IDs per class: { classic, Forever's copy } (Forever adds Horde
-- Paladins and Alliance Shamans, which only have Forever IDs)
-------------------------------------------------------------------------------

local PROPOSITION = {
  A = { DRUID = { 8905, 84147 }, HUNTER = { 8906, 84148 }, MAGE = { 8907, 84149 }, PALADIN = { 8908, 84150 },
    PRIEST = { 8909, 84151 }, ROGUE = { 8910, 84152 }, WARLOCK = { 8911, 84153 }, WARRIOR = { 8912, 84154 },
    SHAMAN = { 97447 } },
  H = { DRUID = { 8913, 84155 }, HUNTER = { 8914, 84156 }, MAGE = { 8915, 84157 }, PRIEST = { 8916, 84158 },
    ROGUE = { 8917, 84159 }, SHAMAN = { 8918, 84160 }, WARLOCK = { 8919, 84161 }, WARRIOR = { 8920, 84162 },
    PALADIN = { 97411 } },
}
local COMPENSATION = {
  A = { DRUID = { 8926, 84163 }, HUNTER = { 8931, 84164 }, MAGE = { 8932, 84165 }, PALADIN = { 8933, 84166 },
    PRIEST = { 8934, 84167 }, ROGUE = { 8935, 84168 }, WARLOCK = { 8936, 84169 }, WARRIOR = { 8937, 84170 },
    SHAMAN = { 97448 } },
  H = { DRUID = { 8927, 84171 }, HUNTER = { 8938, 84172 }, MAGE = { 8939, 84173 }, PRIEST = { 8940, 84174 },
    ROGUE = { 8941, 84175 }, SHAMAN = { 8942, 84176 }, WARLOCK = { 8943, 84177 }, WARRIOR = { 8944, 84178 },
    PALADIN = { 97412 } },
}
local PARTING = {
  A = { DRUID = { 8951, 84179 }, HUNTER = { 8952, 84180 }, MAGE = { 8953, 84181 }, PALADIN = { 8954, 84182 },
    PRIEST = { 8955, 84183 }, ROGUE = { 8956, 84184 }, WARLOCK = { 8958 }, WARRIOR = { 8959, 84186 },
    SHAMAN = { 97449 } },
  H = { DRUID = { 9016, 84187 }, HUNTER = { 9017, 84188 }, MAGE = { 9018, 84189 }, PRIEST = { 9019, 84190 },
    ROGUE = { 9020, 84191 }, SHAMAN = { 8957, 84192 }, WARLOCK = { 9021, 84193 }, WARRIOR = { 9022, 84194 },
    PALADIN = { 97413 } },
}
local BEST = {
  A = { DRUID = { 8999, 84195 }, HUNTER = { 9000, 84196 }, MAGE = { 9001, 84197 }, PALADIN = { 9002, 84198 },
    PRIEST = { 9003 }, ROGUE = { 9004, 84200 }, WARLOCK = { 9005 }, WARRIOR = { 9006, 84202 },
    -- not in QuestieDB yet: 97450 follows Forever's 97447-97449, and the Horde Shaman's IDs in case it's shared
    SHAMAN = { 97450, 9011, 84208 } },
  H = { DRUID = { 9007, 84203 }, HUNTER = { 9008, 84204 }, MAGE = { 9014, 84205 }, PRIEST = { 9009 },
    ROGUE = { 9010, 84207 }, SHAMAN = { 9011, 84208 }, WARLOCK = { 9012 }, WARRIOR = { 9013, 84210 },
    PALADIN = { 97414 } },
}

local CITY = { A = "deliana", H = "mokvar" }
local SPEC_TIP = { icon = "spec", text = "Pick your spec's version as the reward",
  more = "On Forever each turn-in lets you choose the version of the pieces for your spec. The other versions "
    .. "can be bought later from Deliana or Mokvar for a few gold each (Bind on Pickup)." }
local GHOST_TIP = { icon = 22115, item = 22115, text = "Ghost Revealer in your bags",
  more = "Anthion and Bodley are ghosts: you only see them with the Extra-Dimensional Ghost Revealer in your bags. "
    .. "Keep it until Return to Bodley. Lost it? Mux in Gadgetzan makes a new one." }

-------------------------------------------------------------------------------
-- The steps
-------------------------------------------------------------------------------

T.STEPS = {
  -- 0 ---------------------------------------------------------------------
  { key = "prep", prep = true, stage = 0, name = "Getting ready", icon = "level",
    sum = "The chain starts at level 58 and takes Tier 0 pieces, dungeon groups, reputation and gold. "
      .. "Collect these on the way to 60.",
    tips = {
      { icon = "level", level = 58, text = "Reach level 58",
        more = "Every quest of the chain needs level 58; its dungeons are level 60 content, so most players "
          .. "start at 60." },
      { piece = "wrist" }, { piece = "waist" }, { piece = "hands" }, { piece = "feet" },
      { piece = "legs" }, { piece = "shoulder" }, { piece = "head" }, { piece = "chest" },
      { icon = "rep", rep = { 529, 6 }, text = "Argent Dawn: Honored",
        more = "Needed for the Hallowed Brazier (120 gold) in the last part. Stratholme and Scholomance runs, "
          .. "Scourgestones and Argent Dawn Commission turn-ins all give reputation." },
      { icon = 18249, item = 18249, text = "Crescent Key (Dire Maul)", notClasses = Set("ROGUE"),
        more = "Opens Dire Maul's inner doors. From the Dire Maul East run (Pusillin, then Alzzin). Rogues can "
          .. "pick the doors instead (300 Lockpicking)." },
      { icon = 12344, item = 12344, text = "Seal of Ascension (Upper Blackrock Spire)",
        more = "Upper Blackrock Spire's key. Someone in the group needs it; the last part goes there several "
          .. "times, so it's worth having." },
      { icon = 11000, item = 11000, text = "Shadowforge Key (Blackrock Depths)",
        more = "Opens the doors to Lord Incendius in Blackrock Depths (Three Kings of Flame)." },
      { icon = "coin", gold = G(250), text = "About 250 gold, plus materials",
        more = "20 (bracers) + 40 (Distiller) + 40 (Fel Elemental Rod) + 120 (Hallowed Brazier) = 220 gold paid "
          .. "to NPCs. Crafted materials on top: guides put the whole chain at 600-700 gold." },
      { icon = 14342, text = "Buy cooldown materials early",
        more = "Mooncloth (3) and Cured Rugged Hide (4) come from crafting cooldowns, and the Delicate Arcanite "
          .. "Converter from Arcanite: they can be scarce on the Auction House. Buy them when you see them." },
    } },

  -- 1: Bracers ------------------------------------------------------------
  { key = "proposition", stage = 1, name = "An Earnest Proposition", icon = "piece:wrist", q = PROPOSITION,
    from = CITY, to = CITY, cost = G(20), group = "solo",
    sum = "Bring 15 samples, your Tier 0 bracers and 20 gold.",
    tips = {
      { side = "A", icon = 21928, item = 21928, count = 15, text = "15 Winterspring Blood Samples", at = "blood",
        more = "From frostsabers and Shardtooth bears in north Winterspring (Frostsaber Rock). They drop often." },
      { side = "H", icon = 22381, item = 22381, count = 15, text = "15 Silithus Venom Samples", at = "venom",
        more = "From scorpids and spiders all over Silithus." },
      { piece = "wrist" },
      { icon = "coin", gold = G(20), text = "20 gold for the turn-in" },
      SPEC_TIP,
    } },

  -- 2: Belt and gloves ----------------------------------------------------
  { key = "device", stage = 2, name = "A Supernatural Device", icon = 21985, q = { A = { 8922 }, H = { 8923 } },
    from = CITY, to = "mux", group = "solo",
    sum = "Take the sealed container to Mux in Gadgetzan.",
    tips = {
      { icon = "tip", text = "Buy the Distiller's materials first",
        more = "Mux's next quest asks for crafted goods (see the next step). Buying them before you fly to "
          .. "Tanaris saves a trip." },
    } },
  { key = "distiller", stage = 2, name = "The Ectoplasmic Distiller", icon = 21946, q = { 8921 },
    from = "mux", to = "mux", cost = G(40), group = "solo",
    sum = "Bring Mux the parts for the Distiller and 40 gold.",
    tips = {
      { icon = 16006, item = 16006, count = 1, text = "1 Delicate Arcanite Converter",
        more = "Engineering (needs an Arcanite Bar), or the Auction House." },
      { icon = 16203, item = 16203, count = 4, text = "4 Greater Eternal Essence",
        more = "Disenchanting level 51-60 green gear, or the Auction House." },
      { icon = 13423, item = 13423, count = 10, text = "10 Stonescale Oil",
        more = "Alchemy (from Stonescale Eels), or the Auction House." },
      { icon = 22338, item = 22338, count = 25, text = "25 Volcanic Ash", at = "ash",
        more = "Grey piles on the ground in north Burning Steppes, around the lava. Anyone can pick them up." },
      { icon = "coin", gold = G(40), text = "40 gold for the turn-in" },
    } },
  { key = "ecto", stage = 2, name = "Hunting for Ectoplasm", icon = 21935, q = { 8924 },
    from = "mux", to = "mux", group = "solo",
    sum = "Place the Distiller and kill ghosts next to it in three zones: 12 ectoplasm each.",
    tips = {
      { icon = 9061, item = 9061, count = 6, text = "Goblin Rocket Fuel (about 6)",
        more = "Each time you place the Distiller it burns one Goblin Rocket Fuel and runs for 5 minutes. "
          .. "Engineering or the Auction House; bring spares." },
      { icon = 21937, text = "12 Scorched Ectoplasm: Southwind Village", at = "southwind",
        more = "Tortured Druids and Sentinels in Southwind Village, Silithus. Kill them close to the Distiller." },
      { icon = 21936, text = "12 Frozen Ectoplasm: Lake Kel'Theril", at = "highborne",
        more = "Suffering and Anguished Highborne by Lake Kel'Theril, Winterspring. Buy the Fel Elemental Rod "
          .. "from Vi'el while you're in Winterspring (two steps on)." },
      { icon = 21935, text = "12 Stable Ectoplasm: Corin's Crossing", at = "corin",
        more = "Unseen Servants and Hate Shriekers around Corin's Crossing, Eastern Plaguelands." },
    } },
  { key = "bokk", stage = 2, name = "A Portable Power Source", icon = 21938, q = { 8925 },
    from = "mux", to = "mux", group = "solo",
    sum = "Kill Magma Lord Bokk in Burning Steppes for his Magma Core.",
    tips = {
      { icon = "skull", text = "Magma Lord Bokk", at = "bokk",
        more = "A level 58-60 fire elemental near the Pillar of Ash, Burning Steppes. Most classes can solo him "
          .. "at 60." },
    } },
  { key = "rod", stage = 2, name = "A Shifty Merchant", icon = 21939, q = { 8928 },
    from = "mux", to = "mux", cost = G(40), group = "solo",
    sum = "Buy the Fel Elemental Rod from Vi'el for 40 gold.",
    tips = {
      { icon = 21939, item = 21939, text = "Fel Elemental Rod (40 gold)", at = "viel",
        more = "Vi'el sells it in the first cave of Darkwhisper Gorge, south Winterspring. Level 60 demons "
          .. "on the way in." },
    } },
  { key = "return1", stage = 2, name = "Return to Deliana", nameH = "Return to Mokvar", icon = 22115,
    q = { A = { 8977 }, H = { 8978 } }, from = "mux", to = CITY, group = "solo",
    sum = "Back to the city: you get the Extra-Dimensional Ghost Revealer.",
    tips = {
      { icon = 22115, text = "Keep the Ghost Revealer",
        more = "It's how you see Anthion and Bodley later. Keep it until Return to Bodley." },
    } },
  { key = "compensation", stage = 2, name = "Just Compensation", icon = "piece:hands", q = COMPENSATION,
    from = CITY, to = CITY, group = "solo",
    sum = "Hand in your Tier 0 belt and gloves.",
    tips = { { piece = "waist" }, { piece = "hands" }, SPEC_TIP } },

  -- 3: Boots, legs and shoulders ------------------------------------------
  { key = "searchAnthion", stage = 3, name = "In Search of Anthion", icon = "ghost",
    q = { A = { 8929 }, H = { 8930 } }, from = CITY, to = "anthion", group = "solo",
    sum = "Find Anthion's ghost at Stratholme's gate.",
    tips = { GHOST_TIP } },
  { key = "strat45", stage = 3, name = "Dead Man's Plea", icon = "clock", q = { 8945 },
    from = "anthion", to = "anthion", group = 5,
    sum = "Kill Baron Rivendare within 45 minutes to save Ysida.",
    tips = {
      { icon = "clock", text = "45 minutes from the gauntlet gate", at = "strat",
        more = "The timer starts when you open the gate to the undead side (a debuff shows it). Kill the three "
          .. "ziggurat bosses, Ramstein and the Baron before it ends. Skip trash you don't need." },
      { icon = "group", text = "A full group of 5",
        more = "Dying doesn't fail it; only the timer does. If Ysida dies, run it again." },
      { icon = 12382, item = 12382, text = "Key to the City (optional)",
        more = "Opens the service entrance gate to the undead side." },
      { icon = "rep", text = "Gives a lot of Argent Dawn reputation",
        more = "About 1000, plus 300 more if Ysida lives. Helps toward Honored for the last part." },
    } },
  { key = "proof", stage = 3, name = "Proof of Life", icon = 22139, q = { 8946 },
    from = "anthion", to = "anthion", group = "solo",
    sum = "Bring Ysida's Locket to Anthion.",
    tips = { { icon = 22139, item = 22139, text = "Ysida's Locket",
      more = "From Ysida's Satchel after the run. Take it out to Anthion at the gate." } } },
  { key = "strange", stage = 3, name = "Anthion's Strange Request", icon = 14342, q = { 8947 },
    from = "anthion", to = "anthion", group = "solo",
    sum = "Bring crafted materials to Anthion.",
    tips = {
      { icon = 11371, item = 11371, count = 3, text = "3 Dark Iron Bar",
        more = "Smelted at the Black Forge in Blackrock Depths (Mining 230), or the Auction House." },
      { icon = 12810, item = 12810, count = 20, text = "20 Enchanted Leather",
        more = "Enchanting, or the Auction House." },
      { icon = 14342, item = 14342, count = 3, text = "3 Mooncloth",
        more = "A Tailoring cooldown: often scarce. Buy it early." },
      { icon = 15407, item = 15407, count = 4, text = "4 Cured Rugged Hide",
        more = "A Leatherworking cooldown (needs Black Lotus): often scarce. Buy it early." },
    } },
  { key = "oldFriend", stage = 3, name = "Anthion's Old Friend", icon = 21983, q = { 8948 },
    from = "anthion", to = "falrin", group = 3,
    sum = "Take the Incomplete Banner of Provocation to Falrin in Dire Maul.",
    tips = {
      { icon = "dungeon", text = "Falrin is inside Dire Maul", at = "dm",
        more = "In the Athenaeum (the library). With a Crescent Key a small group can walk in by the North door "
          .. "without a full clear." },
    } },
  { key = "warbeads", stage = 3, name = "Falrin's Vendetta", icon = 21982, q = { 8949 },
    from = "falrin", to = "falrin", group = 5,
    sum = "Collect 25 Ogre Warbeads.",
    tips = {
      { icon = 21982, item = 21982, count = 25, text = "25 Ogre Warbeads",
        more = "From ogres in Dire Maul (Gordok) or Lower Blackrock Spire (Spirestone). Reward: Beads of Ogre "
          .. "Mojo or Beads of Ogre Might." },
    } },
  { key = "instigator", stage = 3, name = "The Instigator's Enchantment", icon = 21986, q = { 8950 },
    from = "falrin", to = "falrin", group = 5,
    sum = "Bring an essence from Dire Maul West, Dark Runes and shards.",
    tips = {
      { icon = 22224, item = 22224, text = "Jeering Spectre's Essence",
        more = "From the Eldreth ghosts in Dire Maul West." },
      { icon = 20520, item = 20520, count = 4, text = "4 Dark Rune",
        more = "Drops in Scholomance, or the Auction House." },
      { icon = 14344, item = 14344, count = 8, text = "8 Large Brilliant Shard",
        more = "Disenchanting epic and rare level 56+ gear, or the Auction House. You get the Banner of "
          .. "Provocation." },
    } },
  { key = "challenge", stage = 3, name = "The Challenge", icon = 22047, q = { 9015 },
    from = "falrin", to = "anthion", group = 5,
    sum = "Plant the banner in Blackrock Depths' Ring of Law and kill Theldren.",
    tips = {
      { icon = 21986, item = 21986, text = "Banner of Provocation",
        more = "Use it in the middle of the Ring of Law while High Justice Grimstone reads your sentence, "
          .. "before the normal event starts. Too late? Reset the dungeon and try again." },
      { icon = "skull", text = "Theldren and his gladiators", at = "brm",
        more = "A group fight: kill the healers first (Va'jashni the priest, then Korv the shaman), use crowd "
          .. "control. Theldren drops the Top Piece of Lord Valthalak's Amulet. Keep it!" },
    } },
  { key = "parting", stage = 3, name = "Anthion's Parting Words", icon = "piece:legs", q = PARTING,
    from = "anthion", to = CITY, group = "solo",
    sum = "Hand in your Tier 0 boots, legs and shoulders back in the city.",
    tips = { { piece = "feet" }, { piece = "legs" }, { piece = "shoulder" }, SPEC_TIP,
      { icon = 22047, item = 22047, text = "Keep the Top Piece of the amulet",
        more = "You'll put Lord Valthalak's Amulet together from it later. Bodley can replace a lost one." } } },

  -- 4: Helm and chest -----------------------------------------------------
  { key = "bodleyFate", stage = 4, name = "Bodley's Unfortunate Fate", icon = "ghost",
    q = { A = { 8960 }, H = { 9032, 8960 } }, -- Forever's Mokvar also offers 8960
    from = CITY, to = "bodley", group = "solo",
    sum = "Find Bodley's ghost in Blackrock Mountain.",
    tips = { GHOST_TIP } },
  { key = "threeKings", stage = 4, name = "Three Kings of Flame", icon = 22014, q = { 8961 },
    from = "bodley", to = "bodley", cost = G(120), group = 5,
    sum = "Three items from three fire lords, and a Hallowed Brazier.",
    tips = {
      { icon = 21987, item = 21987, text = "Incendicite of Incendius (Blackrock Depths)", at = "brm",
        more = "Lord Incendius at the Black Anvil, Blackrock Depths. You need the Shadowforge Key to get there." },
      { icon = 21988, item = 21988, text = "Ember of Emberseer (Upper Blackrock Spire)", at = "brm",
        more = "Pyroguard Emberseer, Upper Blackrock Spire (10 players, Seal of Ascension)." },
      { icon = "skull", text = "Third king: Executor Asharell (Forever)", at = "asharell",
        more = "Forever replaced the Duke of Cynders summon with Executor Asharell, a level 62 elite in a cave "
          .. "in south-east Burning Steppes (near the Redridge path). Bring 5 players. His drop goes to every "
          .. "party member, so groups take turns at no cost." },
      { icon = 22014, item = 22014, text = "Hallowed Brazier (120 gold)", at = "breechlock",
        more = "Sold by the Argent Dawn quartermasters at Honored: Light's Hope Chapel (Eastern Plaguelands) "
          .. "or Chillwind Camp (Western Plaguelands)." },
      { icon = "rep", rep = { 529, 6 }, text = "Argent Dawn: Honored" },
    } },
  { key = "components", stage = 4, name = "Components of Importance", icon = "tip",
    from = "bodley", to = "bodley", group = 5,
    sum = "Bodley asks for one relic, guarded by elites.",
    variants = {
      { q = 8962, classes = Set("MAGE", "WARRIOR"), name = "Druidical Remains", icon = 22226,
        tips = { { icon = 22226, item = 22226, text = "Druidical Remains: Hive'Regal", at = "hive",
          more = "From the elite silithids of Hive'Regal, south-east Silithus. Low drop rate: bring a group." } } },
      { q = 8963, classes = Set("DRUID", "WARLOCK"), name = "Starbreeze Village Relic", icon = 22227,
        tips = { { icon = 22227, item = 22227, text = "Starbreeze Village Relic: Frostwhisper Gorge",
          at = "frostwhisper",
          more = "From the Frostmaul giants in Frostwhisper Gorge, south Winterspring. Low drop rate." } } },
      { q = 8964, classes = Set("HUNTER", "ROGUE"), name = "Brilliant Sword of Zealotry", icon = 22228,
        tips = { { icon = 22228, item = 22228, text = "Brilliant Sword of Zealotry: Tyr's Hand", at = "tyr",
          more = "From the Scarlet Praetorians in Tyr's Hand, south-east Eastern Plaguelands." } } },
      { q = 8965, classes = Set("PALADIN", "PRIEST", "SHAMAN"), name = "Soul Ashes of the Banished", icon = 22229,
        tips = { { icon = 22229, item = 22229, text = "Soul Ashes of the Banished: Purgation Isle",
          at = "purgation",
          more = "From the elite undead on Purgation Isle, south-west of Hillsbrad Foothills." } } },
    } },
  { key = "leftPiece", stage = 4, name = "The Left Piece of the Amulet", icon = 21984,
    from = "bodley", to = "bodley", group = 5,
    sum = "Summon a spirit in a dungeon with the Brazier of Beckoning and kill it.",
    variants = {
      { q = 8966, classes = Set("MAGE", "WARRIOR"), name = "Mor Grayhoof", icon = 22049,
        tips = { { icon = 22049, text = "Mor Grayhoof: Lower Blackrock Spire", at = "brm",
          more = "Use the Brazier in War Master Voone's room. A druid spirit that shapeshifts; tank him away "
            .. "from the group in bear form, burn him in cat form." } } },
      { q = 8967, classes = Set("DRUID", "WARLOCK"), name = "Isalien", icon = 22050,
        tips = { { icon = 22050, text = "Isalien: Dire Maul East", at = "dm",
          more = "Use the Brazier in Alzzin the Wildshaper's room. She comes with her pet Empyrean; kill the "
            .. "pet first or tank it apart." } } },
      { q = 8968, classes = Set("HUNTER", "ROGUE"), name = "Jarien and Sothos", icon = 22051,
        tips = { { icon = 22051, text = "Jarien and Sothos: Stratholme", at = "strat",
          more = "Use the Brazier in Balnazzar's room (live side). Two at once: tank them apart, kill one, then "
            .. "the other." } } },
      { q = 8969, classes = Set("PALADIN", "PRIEST", "SHAMAN"), name = "Kormok", icon = 22052,
        tips = { { icon = 22052, text = "Kormok: Scholomance", at = "scholo",
          more = "Use the Brazier in Ras Frostwhisper's room. Dispel his Bone Shield (it reflects shadow), "
            .. "kill his skeleton adds." } } },
    } },
  { key = "alcaz", stage = 4, name = "I See Alcaz Island In Your Future...", icon = 22094, q = { 8970 },
    from = "bodley", to = "bodley", group = 3,
    sum = "Collect 20 Bloodkelp from the naga on Alcaz Island.",
    tips = {
      { icon = 22094, item = 22094, count = 20, text = "20 Bloodkelp", at = "alcaz",
        more = "From the Strashaz naga (level 59-62 elites) on Alcaz Island, Dustwallow Marsh. Swim along the "
          .. "shallows to stay out of fatigue. Easier with a few friends." },
    } },
  { key = "moreComponents", stage = 4, name = "More Components of Importance", icon = "tip",
    from = "bodley", to = "bodley", group = 5,
    sum = "A second, different relic. Reward: a Bloodkelp elixir.",
    variants = {
      { q = 8985, classes = Set("ROGUE", "WARRIOR"), name = "Starbreeze Village Relic", icon = 22227,
        tips = { { icon = 22227, item = 22227, text = "Starbreeze Village Relic: Frostwhisper Gorge",
          at = "frostwhisper", more = "From the Frostmaul giants in Frostwhisper Gorge, south Winterspring." } } },
      { q = 8986, classes = Set("DRUID", "PALADIN", "SHAMAN"), name = "Druidical Remains", icon = 22226,
        tips = { { icon = 22226, item = 22226, text = "Druidical Remains: Hive'Regal", at = "hive",
          more = "From the elite silithids of Hive'Regal, south-east Silithus." } } },
      { q = 8987, classes = Set("MAGE", "PRIEST"), name = "Brilliant Sword of Zealotry", icon = 22228,
        tips = { { icon = 22228, item = 22228, text = "Brilliant Sword of Zealotry: Tyr's Hand", at = "tyr",
          more = "From the Scarlet Praetorians in Tyr's Hand, south-east Eastern Plaguelands." } } },
      { q = 8988, classes = Set("HUNTER", "WARLOCK"), name = "Soul Ashes of the Banished", icon = 22229,
        tips = { { icon = 22229, item = 22229, text = "Soul Ashes of the Banished: Purgation Isle",
          at = "purgation", more = "From the elite undead on Purgation Isle, Hillsbrad Foothills." } } },
    } },
  { key = "rightPiece", stage = 4, name = "The Right Piece of the Amulet", icon = 22046,
    from = "bodley", to = "bodley", group = 5,
    sum = "Another Brazier of Beckoning summon; then put the amulet together.",
    variants = {
      { q = 8989, classes = Set("DRUID", "PALADIN", "SHAMAN"), name = "Mor Grayhoof", icon = 22049,
        tips = { { icon = 22049, text = "Mor Grayhoof: Lower Blackrock Spire", at = "brm",
          more = "Use the Brazier in War Master Voone's room." } } },
      { q = 8990, classes = Set("ROGUE", "WARRIOR"), name = "Isalien", icon = 22050,
        tips = { { icon = 22050, text = "Isalien: Dire Maul East", at = "dm",
          more = "Use the Brazier in Alzzin the Wildshaper's room; mind her pet Empyrean." } } },
      { q = 8991, classes = Set("MAGE", "PRIEST"), name = "Jarien and Sothos", icon = 22051,
        tips = { { icon = 22051, text = "Jarien and Sothos: Stratholme", at = "strat",
          more = "Use the Brazier in Balnazzar's room; tank the two apart." } } },
      { q = 8992, classes = Set("HUNTER", "WARLOCK"), name = "Kormok", icon = 22052,
        tips = { { icon = 22052, text = "Kormok: Scholomance", at = "scholo",
          more = "Use the Brazier in Ras Frostwhisper's room; dispel his Bone Shield." } } },
    },
    tips = {
      { icon = 22048, item = 22048, text = "Combine the three pieces",
        more = "With the Top, Left and Right pieces in your bags, use one to make Lord Valthalak's Amulet." },
    } },
  { key = "final", stage = 4, name = "Final Preparations", icon = 13512, q = { 8994 },
    from = "bodley", to = "bodley", group = 5,
    sum = "40 Blackrock Bracers and a Flask of Supreme Power.",
    tips = {
      { icon = 22138, item = 22138, count = 40, text = "40 Blackrock Bracers", at = "brm",
        more = "From the orcs in Blackrock Spire (both halves) and the mountain's passages. They come quickly "
          .. "in a Lower Blackrock Spire run." },
      { icon = 13512, item = 13512, count = 1, text = "1 Flask of Supreme Power",
        more = "Alchemy (30 Dreamfoil, 10 Mountain Silversage, 1 Black Lotus, a Crystal Vial), or the Auction "
          .. "House." },
    } },
  { key = "valthalak", stage = 4, name = "Mea Culpa, Lord Valthalak", icon = 22048, q = { 8995 },
    from = "bodley", to = "bodley", group = 10,
    sum = "Summon Lord Valthalak in Upper Blackrock Spire, kill him, use the amulet on his corpse.",
    tips = {
      { icon = 22056, text = "Brazier in The Beast's room", at = "brm",
        more = "Upper Blackrock Spire (up to 10 players). Kill The Beast, then use the Brazier of Beckoning "
          .. "Bodley gave you." },
      { icon = "warn", text = "Spread out, interrupt Shadow Wrath",
        more = "Down to 40% he calls Spectral Assassins: their stun kills the target, so kill them fast (Free "
          .. "Action Potions help). Shadow Wrath jumps between players and heals him. Below 15% he volleys "
          .. "shadow bolts at everyone." },
      { icon = 22048, item = 22048, text = "Use the amulet on his corpse",
        more = "Then give it to the Spirit of Lord Valthalak. Leave without doing it and you summon him again." },
    } },
  { key = "returnBodley", stage = 4, name = "Return to Bodley", icon = 22057, q = { 8996 },
    from = "bodley", to = "bodley", group = "solo",
    sum = "Bodley thanks you with the Brazier of Invocation.",
    tips = {
      { icon = 22057, text = "Brazier of Invocation",
        more = "Lets you summon the five spirits again for their loot (a short cooldown). You can drop the "
          .. "Ghost Revealer now." },
    } },
  { key = "beginning", stage = 4, name = "Back to the Beginning", icon = "available",
    q = { A = { 8997 }, H = { 8998 } }, from = "bodley", to = CITY, group = "solo",
    sum = "Back to Deliana or Mokvar.",
    tips = {} },
  { key = "best", stage = 4, name = "Saving the Best for Last", icon = "piece:chest", q = BEST,
    from = CITY, to = CITY, group = "solo",
    sum = "Hand in your Tier 0 helm and chest: the set is done.",
    tips = { { piece = "head" }, { piece = "chest" }, SPEC_TIP,
      { icon = "level", text = "Legacy: Lord Valthalak Laid to Rest",
        more = "Finishing the chain gives Forever's Legacy challenge and its Legacy point, once per character." } } },
}
