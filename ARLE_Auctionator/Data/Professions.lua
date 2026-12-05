-- Professions: what your professions can do on the auction house.
--
--   Crafts     every recipe you know that makes an item: what its materials
--              cost (bought, from a vendor or crafted, Costs.lua), what the
--              item sells for after the auction house's cut, the profit and
--              margin, how many are listed (competition), and whether it
--              still gives skill (its colour).
--   Recipes    recipe items for sale that teach your professions something
--              you don't know: their price, the skill they need, and what a
--              craft of it would earn: how many crafts pay the recipe back.
--   Gathering  for Herbalism, Mining and Skinning: what each material you can
--              gather sells for, and for ore whether smelting pays.
--
-- Recipes come from ItemTree (known ones are the spells you have), plus the
-- ones ARL reads from your trade skill windows (the character data (recipes), kept per
-- character), so crafts price without ItemTree too, Forever's own included.
local _, ns = ...
local U, P, C, IT = ns.U, ns.Prices, ns.Costs, ns.Bridges.ItemTree
local Whole = ns.Bridges.Whole

local PR = {}
ns.Professions = PR

-- skill line id -> English name, kind
PR.LINES = {
  [171] = { "Alchemy", "craft" }, [164] = { "Blacksmithing", "craft" }, [333] = { "Enchanting", "craft" },
  [202] = { "Engineering", "craft" }, [165] = { "Leatherworking", "craft" }, [197] = { "Tailoring", "craft" },
  [185] = { "Cooking", "craft" }, [129] = { "First Aid", "craft" }, [186] = { "Mining", "gather" },
  [182] = { "Herbalism", "gather" }, [393] = { "Skinning", "gather" }, [356] = { "Fishing", "gather" },
}
local BY_NAME = {}
for id, l in pairs(PR.LINES) do
  BY_NAME[l[1]:lower()] = id
end

-------------------------------------------------------------------------------
-- Your professions
-------------------------------------------------------------------------------

local function LineFor(name)
  if type(name) ~= "string" then
    return nil
  end
  local id = BY_NAME[name:lower()]
  if id then
    return id
  end
  -- (another language: ItemTree's skill names, if it has them)
  local skills = IT.Get("Skills")
  for sid, s in pairs(skills or {}) do
    if type(s) == "table" and s.n == name and PR.LINES[sid] then
      return sid
    end
  end
end

-- { [skillLine] = { rank, max, name } } of the professions you have (read again after a skill change).
local mine
ns.On("SKILL_LINES_CHANGED", function()
  mine = nil
end)

function PR.Mine()
  if mine then
    return mine
  end
  local out = {}
  if GetProfessions and GetProfessionInfo then
    for _, index in pairs({ GetProfessions() }) do
      local ok, name, _, rank, maxRank, _, _, line = pcall(GetProfessionInfo, index)
      line = ok and (Whole(line) or LineFor(name))
      if line and PR.LINES[line] then
        out[line] = { rank = rank or 0, max = maxRank, name = name }
      end
    end
  end
  if next(out) == nil and GetNumSkillLines and GetSkillLineInfo then
    for i = 1, GetNumSkillLines() do
      local name, isHeader, _, rank, _, _, maxRank = GetSkillLineInfo(i)
      local line = not isHeader and LineFor(name)
      if line then
        out[line] = { rank = rank or 0, max = maxRank, name = name }
      end
    end
  end
  mine = out
  ns.After(5, function()
    mine = nil -- (a rank goes up without SKILL_LINES_CHANGED on some clients)
  end)
  return out
end

-------------------------------------------------------------------------------
-- Reading the trade skill window
-------------------------------------------------------------------------------

local DIFFICULTY = { optimal = 4, medium = 3, easy = 2, trivial = 1 } -- orange, yellow, green, grey

local function Save(key, r)
  ns.char.recipes[key] = r
end

-- The classic trade skill API (GetNumTradeSkills...).
local function ReadClassic()
  if not (GetNumTradeSkills and GetTradeSkillInfo and GetTradeSkillLine) then
    return 0
  end
  local lineName = GetTradeSkillLine()
  local line = LineFor(lineName)
  if not line then
    return 0
  end
  local n = 0
  for i = 1, GetNumTradeSkills() do
    local name, kind = GetTradeSkillInfo(i)
    if name and kind ~= "header" and kind ~= "subheader" then
      local out = U.LinkID(GetTradeSkillItemLink and GetTradeSkillItemLink(i))
      if out then
        local minMade, maxMade = 1, 1
        if GetTradeSkillNumMade then
          minMade, maxMade = GetTradeSkillNumMade(i)
        end
        local re = {}
        for j = 1, (GetTradeSkillNumReagents and GetTradeSkillNumReagents(i) or 0) do
          local id = U.LinkID(GetTradeSkillReagentItemLink(i, j))
          local _, _, count = GetTradeSkillReagentInfo(i, j)
          if id then
            re[#re + 1] = { id, count or 1 }
          end
        end
        local link = GetTradeSkillRecipeLink and GetTradeSkillRecipeLink(i)
        local spell = link and tonumber(link:match("enchant:(%d+)") or link:match("spell:(%d+)"))
        Save(spell and ("s" .. spell) or ("i" .. out), { name = name, out = out, spell = spell, skill = line,
          yield = math.max(1, math.floor(((minMade or 1) + (maxMade or minMade or 1)) / 2)), re = re,
          difficulty = DIFFICULTY[kind], at = time() })
        n = n + 1
      end
    end
  end
  return n
end

-- The modern one (C_TradeSkillUI), when the client has it.
local function ReadModern()
  local T = C_TradeSkillUI
  if not (T and T.GetAllRecipeIDs and T.GetRecipeSchematic) then
    return 0
  end
  local okBase, base = pcall(T.GetBaseProfessionInfo)
  local line = okBase and type(base) == "table" and (Whole(base.professionID) or LineFor(base.professionName))
  if not (line and PR.LINES[line]) then
    return 0
  end
  local okIds, ids = pcall(T.GetAllRecipeIDs)
  local n = 0
  for _, rid in ipairs(okIds and ids or {}) do
    local okInfo, info = pcall(T.GetRecipeInfo, rid)
    if okInfo and type(info) == "table" and info.learned then
      local okS, sch = pcall(T.GetRecipeSchematic, rid, false)
      local out = okS and type(sch) == "table" and Whole(sch.outputItemID)
      if out then
        local re = {}
        for _, slot in ipairs(sch.reagentSlotSchematics or {}) do
          local first = slot.reagents and slot.reagents[1]
          if first and first.itemID then
            re[#re + 1] = { first.itemID, slot.quantityRequired or 1 }
          end
        end
        local yield = math.max(1, math.floor(((sch.quantityMin or 1) + (sch.quantityMax or sch.quantityMin or 1)) / 2))
        Save("s" .. rid, { name = info.name, out = out, spell = rid, skill = line, yield = yield, re = re,
          difficulty = info.relativeDifficulty and (4 - info.relativeDifficulty) or nil, at = time() })
        n = n + 1
      end
    end
  end
  return n
end

local function ReadWindow()
  local n = ReadModern()
  if n == 0 then
    n = ReadClassic()
  end
  if n > 0 then
    ns.Fire("RECIPES")
  end
end

ns.On("TRADE_SKILL_SHOW", function()
  ns.Debounce("tradeskill", 0.5, ReadWindow)
end)
ns.On("TRADE_SKILL_LIST_UPDATE", function()
  ns.Debounce("tradeskill", 0.5, ReadWindow)
end)

-------------------------------------------------------------------------------
-- Recipes per line
-------------------------------------------------------------------------------

-- Every recipe of a skill line ARL knows of: { key, spell, name, out, yield, re, need (skill to learn), yellow,
-- grey, by (recipe items), known, difficulty }.
function PR.Recipes(line)
  local out, seen = {}, {}
  for spell, r in pairs(IT.Recipes(line) or {}) do
    local outItem = type(r.out) == "table" and Whole(r.out[1])
    if type(spell) == "number" and spell > 0 and outItem and type(r.re) == "table" and r.src ~= "item" then
      local min, max = Whole(r.out[2]) or 1, Whole(r.out[3]) or Whole(r.out[2]) or 1
      local row = { key = "s" .. spell, spell = spell, name = r.n, out = outItem, yield = math.max(1, (min + max) / 2),
        re = r.re, need = Whole(r.r), yellow = Whole(r.tl), grey = Whole(r.th),
        by = type(r.by) == "table" and r.by or nil, known = C.Known(spell) }
      out[#out + 1] = row
      seen[row.key] = row
    end
  end
  for key, r in pairs(ns.char.recipes) do
    if r.skill == line then
      local row = seen[key]
      if row then
        row.known, row.difficulty = true, r.difficulty
      else
        out[#out + 1] = { key = key, spell = r.spell, name = r.name, out = r.out, yield = r.yield, re = r.re,
          known = true, difficulty = r.difficulty, captured = true }
      end
    end
  end
  return out
end

-- 4 orange, 3 yellow, 2 green, 1 grey at `rank`, or the difficulty the window gave.
function PR.Difficulty(r, rank)
  if r.yellow and r.grey and rank then
    if rank >= r.grey then
      return 1
    end
    local green = math.floor((r.yellow + r.grey) / 2)
    return rank >= green and 2 or rank >= r.yellow and 3 or 4
  end
  return r.difficulty
end

PR.DIFF_COLORS = { [1] = { 0.5, 0.5, 0.5 }, [2] = { 0.25, 0.75, 0.25 }, [3] = { 1, 1, 0 }, [4] = { 1, 0.5, 0.25 } }

-------------------------------------------------------------------------------
-- Crafts
-------------------------------------------------------------------------------

-- What one craft's materials cost (nil when one can't be priced).
local function MaterialCost(r)
  local total = 0
  for _, re in ipairs(r.re) do
    local c = C.Total(Whole(re[1]), Whole(re[2]) or 1)
    if not c then
      return nil
    end
    total = total + c
  end
  return total
end
PR.MaterialCost = MaterialCost

local function Value(id)
  local p, q = P.Get(id)
  if not p then
    return nil, q
  end
  return p * (1 - (ns.Get("ahCut") or 5) / 100), q, p
end

-- Rows for the lines given (nil = all of yours): { key, line, name, out, yield, cost (per item), sale (price),
-- value (after the cut), profit, margin, listed, difficulty, r }.
function PR.Crafts(lines)
  C.Reset()
  local mine = PR.Mine()
  local rows = {}
  for line, info in pairs(mine) do
    if PR.LINES[line][2] == "craft" and (not lines or lines[line]) then
      for _, r in ipairs(PR.Recipes(line)) do
        if r.known then
          local mat = MaterialCost(r)
          local value, listed, price = Value(r.out)
          local row = { key = r.key, line = line, name = r.name, id = r.out, yield = r.yield, r = r, listed = listed,
            sale = price, value = value, difficulty = PR.Difficulty(r, info.rank) }
          if mat then
            row.cost = mat / r.yield
          end
          if row.cost and value then
            row.profit = value - row.cost
            row.margin = row.cost > 0 and row.profit / row.cost or nil
          end
          rows[#rows + 1] = row
        end
      end
    end
  end
  return rows
end

-------------------------------------------------------------------------------
-- Recipes to learn
-------------------------------------------------------------------------------

-- Recipe items for sale that teach you something: { key, id (recipe item), line, r, price, listed, need, rank,
-- learnable (now), profit (per craft of what it teaches), payback (crafts to repay it) }.
function PR.Learnable(lines)
  C.Reset()
  local mine = PR.Mine()
  local rows = {}
  for line, info in pairs(mine) do
    if PR.LINES[line][2] == "craft" and (not lines or lines[line]) then
      for _, r in ipairs(PR.Recipes(line)) do
        if not r.known and r.by then
          for _, item in ipairs(r.by) do
            item = Whole(item)
            local price, listed, src = P.Get(item or 0)
            if item and (price or not ns.Get("hideUnlisted")) and src ~= "none" then
              local row = { key = "r" .. item, id = item, line = line, r = r, price = price, listed = listed,
                need = r.need, rank = info.rank, learnable = (r.need or 0) <= info.rank }
              local mat = MaterialCost(r)
              local value = Value(r.out)
              if mat and value then
                row.profit = value - mat / r.yield
                if price and row.profit > 0 then
                  row.payback = math.ceil(price / (row.profit * r.yield))
                end
              end
              rows[#rows + 1] = row
            end
          end
        end
      end
    end
  end
  return rows
end

-------------------------------------------------------------------------------
-- Gathering
-------------------------------------------------------------------------------

-- { item, skill to gather } per line; ore also names its bar and how many ore one takes.
PR.GATHER = {
  [182] = { { 2447, 1 }, { 765, 1 }, { 2449, 15 }, { 785, 50 }, { 2450, 70 }, { 3820, 85 }, { 2453, 100 },
    { 3355, 115 }, { 3369, 120 }, { 3356, 125 }, { 3357, 150 }, { 3818, 160 }, { 3821, 170 }, { 3358, 185 },
    { 3819, 195 }, { 4625, 205 }, { 8831, 210 }, { 8836, 220 }, { 8838, 230 }, { 8839, 235 }, { 8845, 245 },
    { 8846, 250 }, { 13464, 260 }, { 13463, 270 }, { 13465, 280 }, { 13466, 285 }, { 13467, 290 }, { 13468, 300 } },
  [186] = { { 2770, 1, 2840, 1 }, { 2835, 1 }, { 2771, 65, 3576, 1 }, { 2836, 65 }, { 2775, 75, 2842, 1 },
    { 2772, 125, 3575, 1 }, { 2838, 125 }, { 2776, 155, 3577, 1 }, { 3858, 175, 3860, 1 }, { 7912, 175 },
    { 7911, 230, 6037, 1 }, { 11370, 230, 11371, 8 }, { 10620, 245, 12359, 1 }, { 12365, 245 } },
  [393] = { { 2934, 1 }, { 2318, 1 }, { 783, 1 }, { 2319, 100 }, { 4232, 100 }, { 4234, 150 }, { 4235, 150 },
    { 4304, 200 }, { 8169, 200 }, { 8154, 200 }, { 8167, 200 }, { 8170, 250 }, { 8171, 250 } },
}

-- Rows for your gathering lines: { key, id, line, skill, rank, can (your skill reaches it), price, listed, value,
-- bar, barValue (per ore, after the cut), smelt (smelting beats selling ore) }.
function PR.Gathering(lines)
  local mine = PR.Mine()
  local rows = {}
  for line, list in pairs(PR.GATHER) do
    local info = mine[line]
    if info and (not lines or lines[line]) then
      for _, g in ipairs(list) do
        local value, listed, price = Value(g[1])
        local row = { key = "g" .. g[1], id = g[1], line = line, skill = g[2], rank = info.rank,
          can = info.rank >= g[2], price = price, listed = listed, value = value }
        if g[3] then
          local bar = Value(g[3])
          row.bar = g[3]
          if bar then
            row.barValue = bar / g[4]
            row.smelt = value == nil or row.barValue > value
          end
        end
        rows[#rows + 1] = row
      end
    end
  end
  return rows
end

-------------------------------------------------------------------------------
-- Items each list needs priced
-------------------------------------------------------------------------------

function PR.Ids(view)
  local ids = {}
  local function add(id)
    if id then
      ids[#ids + 1] = Whole(id)
    end
  end
  local mine = PR.Mine()
  for line in pairs(mine) do
    if view == "gather" then
      for _, g in ipairs(PR.GATHER[line] or {}) do
        add(g[1])
        add(g[3])
      end
    elseif PR.LINES[line][2] == "craft" then
      for _, r in ipairs(PR.Recipes(line)) do
        if (view == "crafts" and r.known) or (view == "recipes" and not r.known and r.by) then
          add(r.out)
          for _, re in ipairs(r.re) do
            add(re[1])
          end
          for _, item in ipairs(view == "recipes" and r.by or {}) do
            add(item)
          end
        end
      end
    end
  end
  return ids
end
