-- Your side's supply camp: Durotar Supply and Logistics (Horde, faction 2587)
-- or the Azeroth Commerce Authority (Alliance, 2586), and its coin, Merchant's
-- Favor (currency 3402).
--
-- Reputation (Reps view):
--   * Craftsman's Writs: a bind-on-equip paper (sold on the auction house)
--     starts a daily quest asking for a crafted item; Journeyman 75,
--     Expert 125, Artisan 200 reputation.
--   * Forged Delivery Receipt: 15 Favor turns an empty Waylaid Crate into
--     50 reputation ("Crate Return"), Friendly up to Exalted.
--   * Shipping Label: its quest pays 2000 reputation (QuestieDB Forever,
--     quests 98247 / 98248). The guild addon counted it only as 50 Favor.
-- Merchant's Favor (Coins view):
--   * Waylaid Crates (mob drops, traded): filled with ONE of their bundles
--     into a Sealed Crate whose quest pays Favor by tier and quality;
--     sealed crates and Shipping Labels can be bought as they are.
--   * Spent at the camp's vendors (recipes, plans, the tabard, the Pack Kodo):
--     their auction price says what a Favor is worth in gold.
--
-- Data, read at run time, best first: learned in game (Learn.lua: counts and
-- Favor paid), QuestieDB (the reputation each quest gives: it confirms the
-- ranks ItemTree only predicts), ItemTree's "Supplies" table (writs, ranks,
-- crates and bundles, Favor, labels, the shop). Without ItemTree, writs come
-- from QuestieDB alone (counts unknown until learned); crates need ItemTree.
local _, ns = ...
local U, P, C, IT, Q, Learn = ns.U, ns.Prices, ns.Costs, ns.Bridges.ItemTree, ns.Bridges.Questie, ns.Learn
local Whole = ns.Bridges.Whole

local L = {}
ns.Logistics = L

local CAMPS = { [1] = 2586, [2] = 2587 }
local CAMP_NAMES = { [2586] = "Azeroth Commerce Authority", [2587] = "Durotar Supply and Logistics" }
L.RANK_NAMES = { [2] = "Journeyman", [3] = "Expert", [4] = "Artisan" }
local RANK_REP = { [2] = 75, [3] = 125, [4] = 200 }
L.FAVOR = 3402
local RECEIPT = 262902 -- Forged Delivery Receipt
local RECEIPT_FAVOR, RECEIPT_REP, RECEIPT_QUEST = 15, 50, 93862
local RECEIPT_FROM, RECEIPT_UNTIL = 5, 8 -- Friendly up to (not at) Exalted
local LABELS = { [1] = { id = 280179, quest = 98247 }, [2] = { id = 280180, quest = 98248 } }
local LABEL_REP, LABEL_FAVOR = 2000, 50
local TIER_NAMES = { "Apprentice", "Journeyman", "Expert", "Artisan", "Master" }
local QUALITY_NAMES = { "", "Crafted ", "Rare " }

-------------------------------------------------------------------------------
-- Data
-------------------------------------------------------------------------------

local data -- built once: { writs, crates, sealed, label, generic, shop, offers, camp, source }

local function FromQuestie(camp)
  -- (no ItemTree: the writs from QuestieDB's quests that pay this camp's reputation and ask for a writ and an item)
  local ids = Q.AllIds()
  local writs = {}
  if not ids then
    return writs
  end
  for _, quest in ipairs(ids) do
    local rep = Q.Rep(quest, camp)
    if rep and rep >= 75 and rep <= 200 then
      local obj = Q.Field(quest, "objectives")
      local items = type(obj) == "table" and obj[3]
      if type(items) == "table" and #items == 2 then
        local paper, item = Whole(items[1][1]), Whole(items[2][1])
        if paper and item then
          local rank = rep == 75 and 2 or rep == 125 and 3 or 4
          writs[#writs + 1] = { id = paper, quest = quest, item = item, count = 1, countGuess = true, rank = rank,
            rep = rep }
        end
      end
    end
  end
  return writs
end

function L.Load()
  if data then
    return data
  end
  local side = U.Side()
  local s = IT.Get("Supplies")
  local camp = (s and type(s.camps) == "table" and Whole(s.camps[side])) or CAMPS[side or 2]
  local d = { writs = {}, crates = {}, sealed = {}, shop = {}, camp = camp, side = side }
  if s and type(s.writs) == "table" then
    d.source = "ItemTree"
    local ranks = type(s.writRanks) == "table" and s.writRanks or {}
    for id, row in pairs(s.writs) do
      id = Whole(id)
      local item = type(row) == "table" and Whole(row.i)
      if id and item then
        local rank = Whole(row.t) or 0
        local rr = type(ranks[rank]) == "table" and ranks[rank] or {}
        d.writs[#d.writs + 1] = { id = id, quest = Whole(row.q), item = item, count = math.max(1, Whole(row.n) or 1),
          rank = rank, rep = Whole(rr.r) or RANK_REP[rank], repGuess = rr.rp == 1 or rr.r == nil,
          skills = type(row.s) == "table" and row.s or nil }
      end
    end
    local sealed = type(s.sealed) == "table" and s.sealed or {}
    for id, row in pairs(sealed) do
      id = Whole(id)
      if id and type(row) == "table" then
        d.sealed[id] = { id = id, favor = Whole(row.f), favorGuess = row.fp == 1, quest = Whole(row.qu),
          tier = Whole(row.t) or 0, quality = Whole(row.q) or 1 }
      end
    end
    for id, row in pairs(type(s.crates) == "table" and s.crates or {}) do
      id = Whole(id)
      if id and type(row) == "table" then
        local bundles = {}
        for _, b in ipairs(type(row.b) == "table" and row.b or {}) do
          local item = Whole(b[1])
          if item then
            bundles[#bundles + 1] = { item = item, count = math.max(1, Whole(b[2]) or 1) }
          end
        end
        d.crates[#d.crates + 1] = { id = id, tier = Whole(row.t) or 0, quality = Whole(row.q) or 1,
          level = Whole(row.l), sealed = Whole(row.s), bundles = bundles }
      end
    end
    local label = side and type(s.labels) == "table" and s.labels[side]
    if type(label) == "table" and Whole(label.i) then
      d.label = { id = Whole(label.i), quest = Whole(label.qu), favor = Whole(label.f), favorGuess = label.fp == 1 }
    end
    d.generic = Whole(s.generic)
    d.favorID = type(s.currency) == "table" and Whole(s.currency.id) or L.FAVOR
    local offers = type(s.offers) == "table" and s.offers or {}
    local seen = {}
    for _, key in ipairs({ side or -1, 0 }) do
      for _, vendor in ipairs(type(s.shop) == "table" and type(s.shop[key]) == "table" and s.shop[key] or {}) do
        for _, o in ipairs(type(vendor) == "table" and type(vendor.o) == "table" and vendor.o or {}) do
          local item, favor = Whole(o[1]), Whole(o[2])
          if item and favor and favor > 0 and not seen[item] then
            seen[item] = true
            local offer = offers[item]
            d.shop[#d.shop + 1] = { id = item, favor = favor, standing = type(offer) == "table" and Whole(offer.rs) }
          end
        end
      end
    end
  else
    d.source = Q.Present() and "QuestieDB" or nil
    d.writs = FromQuestie(camp)
    d.favorID = L.FAVOR
  end
  d.label = d.label or (side and { id = LABELS[side].id, quest = LABELS[side].quest, favor = LABEL_FAVOR,
    favorGuess = true })
  for _, w in ipairs(d.writs) do
    Learn.Watch(w.quest)
  end
  for _, sc in pairs(d.sealed) do
    Learn.Watch(sc.quest)
  end
  if d.label then
    Learn.Watch(d.label.quest)
  end
  table.sort(d.writs, function(a, b)
    return a.id < b.id
  end)
  table.sort(d.crates, function(a, b)
    return a.id < b.id
  end)
  data = d
  return d
end

-- A writ, sealed crate or label quest is learned from even before the views first load the camp's data.
Learn.Claim(function(quest)
  L.Load()
  return false -- (L.Load watches them; Learn checks again)
end)

function L.Camp()
  return L.Load().camp
end

function L.CampName()
  local camp = L.Camp()
  local st = camp and U.Standing(camp)
  return st and st.name or CAMP_NAMES[camp] or "Supply camp"
end

function L.Standing()
  local camp = L.Camp()
  return camp and U.Standing(camp)
end

function L.Favor()
  local n, name, icon = U.Currency(L.Load().favorID or L.FAVOR)
  return n or 0, icon or 135725, name
end

-- What the camp's writs and crates need priced: papers, items asked, bundles, and their materials.
function L.Ids()
  local d = L.Load()
  local ids = { RECEIPT }
  local function add(id)
    if id then
      ids[#ids + 1] = id
    end
  end
  local function materials(id, depth)
    if depth > 2 then
      return
    end
    for _, way in ipairs(C.Ways(id)) do
      for _, re in ipairs(way.re) do
        add(re[1])
        materials(re[1], depth + 1)
      end
    end
  end
  for _, w in ipairs(d.writs) do
    add(w.id)
    add(w.item)
    materials(w.item, 0)
  end
  for _, c in ipairs(d.crates) do
    add(c.id)
    add(c.sealed)
    for _, b in ipairs(c.bundles) do
      add(b.item)
      materials(b.item, 1)
    end
  end
  add(d.generic)
  add(d.label and d.label.id)
  for _, o in ipairs(d.shop) do
    add(o.id)
  end
  return ids
end

-------------------------------------------------------------------------------
-- The facts, best source first
-------------------------------------------------------------------------------

local function WritFacts(w, camp)
  local count = Learn.Count(w.quest, w.item)
  local rep = Q.Rep(w.quest, camp)
  return count or w.count, rep or w.rep, (count == nil and w.countGuess) or false, rep == nil and w.repGuess
end

local function SealedFavor(sc, favorID)
  if not sc then
    return nil
  end
  local learned = Learn.Currency(sc.quest, favorID)
  if learned then
    return learned, false
  end
  return sc.favor, sc.favorGuess
end

local function Done(quest)
  return quest and C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted and C_QuestLog.IsQuestFlaggedCompleted(quest)
    or false
end

-- A paper (writ, crate, label) to buy: price (0 when held and useBags), listed quantity known, held count.
local function Paper(id)
  local have = U.Count(id)
  local p, q, src = P.Get(id)
  local supply = src == "scan" and q or nil
  if have > 0 and ns.Get("useBags") then
    return 0, supply, have, p
  end
  return p, supply, have, p
end

-- A paper row's plan entries: the copies you hold (only `extra` each: a crate's bundle, a receipt's Favor), then
-- the ones you'd buy (their price + extra), as many as an ARL scan saw listed, else one. Rows set extra, held,
-- buyPrice, listedSupply, gain.
local function PaperEntries(r)
  local out = {}
  if r.extra == nil or r.blocked then
    return out
  end
  local held = ns.Get("useBags") and (r.held or 0) or 0
  if held > 0 then
    out[#out + 1] = { key = r.key, cost = r.extra, gain = r.gain, uses = held, row = r }
  end
  if r.buyPrice then
    out[#out + 1] = { key = r.key, cost = r.buyPrice + r.extra, gain = r.gain, uses = r.listedSupply or 1, row = r }
  end
  return out
end

-------------------------------------------------------------------------------
-- Merchant's Favor rows (Coins view): crates, sealed crates, labels
-------------------------------------------------------------------------------

-- rows { key, kind ("crate" / "sealed" / "label"), id, tier, quality, favor, favorGuess, bundle = { item, count },
-- perUse, gain, perGain, have, entries, paperPrice }
function L.FavorRows()
  local d = L.Load()
  local favorID = d.favorID or L.FAVOR
  local rows = {}
  for _, c in ipairs(d.crates) do
    local favor, guess = SealedFavor(d.sealed[c.sealed], favorID)
    local paper, supply, have, listPrice = Paper(c.id)
    local best, bestCost
    for _, b in ipairs(c.bundles) do
      local cost = C.Total(b.item, b.count)
      if cost and (not bestCost or cost < bestCost) then
        best, bestCost = b, cost
      end
    end
    local row = { key = "c" .. c.id, kind = "crate", id = c.id, tier = c.tier, quality = c.quality, level = c.level,
      favor = favor, favorGuess = guess, bundle = best, bundleCost = bestCost, have = have, paperPrice = listPrice,
      bundles = c.bundles, sealedID = c.sealed }
    if paper and bestCost then
      row.perUse = paper + bestCost
    end
    row.listed = listPrice ~= nil or have > 0
    row.extra, row.held, row.buyPrice, row.listedSupply = bestCost, have, listPrice, supply
    rows[#rows + 1] = row
  end
  for id, sc in pairs(d.sealed) do
    local favor, guess = SealedFavor(sc, favorID)
    local paper, supply, have, listPrice = Paper(id)
    if favor then
      rows[#rows + 1] = { key = "s" .. id, kind = "sealed", id = id, tier = sc.tier, quality = sc.quality,
        favor = favor, favorGuess = guess, perUse = paper, have = have, paperPrice = listPrice,
        listed = listPrice ~= nil or have > 0, extra = 0, held = have, buyPrice = listPrice, listedSupply = supply }
    end
  end
  if d.label then
    local learned = Learn.Currency(d.label.quest, favorID)
    local paper, supply, have, listPrice = Paper(d.label.id)
    rows[#rows + 1] = { key = "l" .. d.label.id, kind = "label", id = d.label.id, favor = learned or d.label.favor,
      favorGuess = not learned and d.label.favorGuess, rep = Q.Rep(d.label.quest, d.camp) or LABEL_REP,
      perUse = paper, have = have, paperPrice = listPrice, listed = listPrice ~= nil or have > 0,
      extra = 0, held = have, buyPrice = listPrice, listedSupply = supply }
  end
  local out = {}
  for _, r in ipairs(rows) do
    if r.favor and r.favor > 0 then
      r.gain = r.favor
      r.perGain = r.perUse and r.perUse / r.favor
      r.entries = PaperEntries(r)
      if r.listed or not ns.Get("hideUnlisted") then
        out[#out + 1] = r
      end
    end
  end
  table.sort(out, function(a, b)
    if (a.perGain ~= nil) ~= (b.perGain ~= nil) then
      return a.perGain ~= nil
    end
    if a.perGain and b.perGain and a.perGain ~= b.perGain then
      return a.perGain < b.perGain
    end
    return a.id < b.id
  end)
  return out
end

-- The cheapest gold per Favor among what's for sale, or nil.
function L.GoldPerFavor()
  local best
  for _, r in ipairs(L.FavorRows()) do
    if r.perGain and r.perUse and r.perUse > 0 and (not best or r.perGain < best.perGain) then
      best = r
    end
  end
  return best and best.perGain, best
end

-------------------------------------------------------------------------------
-- Reputation rows (Reps view): writs, the receipt, the label
-------------------------------------------------------------------------------

function L.RepRows()
  C.Reset()
  local d = L.Load()
  local camp = d.camp
  local st = camp and U.Standing(camp)
  local rows = {}
  for _, w in ipairs(d.writs) do
    local count, rep, countGuess, repGuess = WritFacts(w, camp)
    local paper, supply, have, listPrice = Paper(w.id)
    local row = { key = "w" .. w.id, kind = "writ", id = w.id, quest = w.quest, item = w.item, qty = count,
      rank = w.rank, rep = rep, countGuess = countGuess, repGuess = repGuess, have = have, paperPrice = listPrice,
      done = Done(w.quest) }
    row.node = C.Node(w.item)
    row.haveItem = U.Count(w.item)
    row.fill = C.Total(w.item, count, C.NewPool())
    if paper and row.fill then
      row.perUse = paper + row.fill
    end
    row.listed = listPrice ~= nil or have > 0
    if row.done then
      row.blocked = "done today"
    end
    row.supply = supply
    rows[#rows + 1] = row
  end
  -- the receipt: 15 Favor (at the cheapest gold per Favor) and an empty crate (held, or the cheapest listed)
  if st and st.reaction >= RECEIPT_FROM and st.reaction < RECEIPT_UNTIL then
    local perFavor = L.GoldPerFavor()
    local crate, crateCost, held = nil, nil, 0
    local ids = {}
    for _, c in ipairs(d.crates) do
      ids[#ids + 1] = c.id
    end
    ids[#ids + 1] = d.generic
    for _, id in ipairs(ids) do
      local have = U.Count(id)
      held = held + (ns.Get("useBags") and have or 0)
      local cost = (have > 0 and ns.Get("useBags")) and 0 or P.Price(id)
      if cost and (not crateCost or cost < crateCost) then
        crate, crateCost = id, cost
      end
    end
    local row = { key = "receipt", kind = "receipt", id = RECEIPT, rep = Q.Rep(RECEIPT_QUEST, camp) or RECEIPT_REP,
      qty = 1, crate = crate, crateCost = crateCost, perFavor = perFavor, have = U.Count(RECEIPT), listed = true,
      cratesHeld = held }
    if perFavor and crateCost then
      row.perUse = perFavor * RECEIPT_FAVOR + crateCost
    end
    -- (held crates first, then the cheapest listed one, again and again until Exalted)
    local toExalted = math.ceil((U.REACTION_MIN[RECEIPT_UNTIL] - st.value) / row.rep)
    local cheapest
    for _, id in ipairs(ids) do
      local p = P.Price(id)
      if p and (not cheapest or p < cheapest) then
        cheapest, row.buyCrate = p, id
      end
    end
    row.extra = perFavor and perFavor * RECEIPT_FAVOR
    row.held, row.buyPrice = math.min(held, toExalted), cheapest
    row.listedSupply = math.max(0, toExalted - row.held)
    if not perFavor then
      row.blocked = "no Favor price yet"
    end
    rows[#rows + 1] = row
  end
  -- the label
  if d.label then
    local paper, supply, have, listPrice = Paper(d.label.id)
    rows[#rows + 1] = { key = "label", kind = "label", id = d.label.id, quest = d.label.quest,
      rep = Q.Rep(d.label.quest, camp) or LABEL_REP, qty = 1, perUse = paper, have = have, paperPrice = listPrice,
      listed = listPrice ~= nil or have > 0, extra = 0, held = have, buyPrice = listPrice, listedSupply = supply }
  end
  local out = {}
  for _, r in ipairs(rows) do
    r.gain = r.rep
    r.perGain = r.perUse and r.rep and r.rep > 0 and r.perUse / r.rep or nil
    if r.kind == "writ" then
      -- (one a day: the paper you hold, else one bought)
      r.entries = {}
      if r.perUse and not r.blocked then
        r.entries[1] = { key = r.key, cost = r.perUse, gain = r.rep, uses = 1, row = r }
      end
    else
      r.entries = PaperEntries(r)
    end
    if r.listed or not ns.Get("hideUnlisted") then
      out[#out + 1] = r
    end
  end
  table.sort(out, function(a, b)
    local ba, bb = a.blocked ~= nil, b.blocked ~= nil
    if ba ~= bb then
      return not ba
    end
    if (a.perGain ~= nil) ~= (b.perGain ~= nil) then
      return a.perGain ~= nil
    end
    if a.perGain and b.perGain and a.perGain ~= b.perGain then
      return a.perGain < b.perGain
    end
    return a.id < b.id
  end)
  return out, st
end

-------------------------------------------------------------------------------
-- Plans and their shopping lists
-------------------------------------------------------------------------------

-- Prices a plan's uses with what you hold spent once, and fills its shopping list.
local function PriceRep(res, rows)
  local byKey = {}
  for _, r in ipairs(rows) do
    byKey[r.key] = r
  end
  local pool, buy, real = C.NewPool(), {}, 0
  local function add(c)
    real = (real and c) and real + c or nil
  end
  for key, n in pairs(res.uses) do
    local r = byKey[key]
    if r.kind == "writ" then
      local papers = n - pool.Take(r.id, n)
      if papers > 0 then
        add(C.Total(r.id, papers, nil, buy))
      end
      add(C.Total(r.item, r.qty * n, pool, buy))
    elseif r.kind == "receipt" then
      local crates, d = n, L.Load()
      for _, c in ipairs(d.crates) do
        crates = crates - pool.Take(c.id, crates)
      end
      if d.generic then
        crates = crates - pool.Take(d.generic, crates)
      end
      if crates > 0 then
        add(r.buyCrate and C.Total(r.buyCrate, crates, nil, buy) or nil)
      end
      add(r.perFavor and r.perFavor * RECEIPT_FAVOR * n)
    else
      add(C.Total(r.id, n, pool, buy))
    end
  end
  res.buy, res.real = buy, real
end

local function PriceFavor(res, rows)
  local byKey = {}
  for _, r in ipairs(rows) do
    byKey[r.key] = r
  end
  local pool, buy, real = C.NewPool(), {}, 0
  local function add(c)
    real = (real and c) and real + c or nil
  end
  for key, n in pairs(res.uses) do
    local r = byKey[key]
    local papers = n - pool.Take(r.id, n)
    if papers > 0 then
      add(C.Total(r.id, papers, nil, buy))
    end
    if r.kind == "crate" and r.bundle then
      add(C.Total(r.bundle.item, r.bundle.count * n, pool, buy))
    end
  end
  res.buy, res.real = buy, real
end

local function Entries(rows)
  local out = {}
  for _, r in ipairs(rows) do
    for _, e in ipairs(r.entries or {}) do
      out[#out + 1] = e
    end
  end
  return out
end

function L.PlanRep(rows, need, budget)
  local res = ns.Plan.Greedy(Entries(rows), { need = need, budget = budget, max = 10 })
  PriceRep(res, rows)
  return res
end

function L.PlanFavor(rows, need, budget)
  local res = ns.Plan.Greedy(Entries(rows), { need = need, budget = budget, max = 10 })
  PriceFavor(res, rows)
  return res
end

-------------------------------------------------------------------------------
-- The shop (what a Favor is worth spent)
-------------------------------------------------------------------------------

-- { id, cost (Favor), standing, price (auction), value (after the cut), perUnit } best value per Favor first.
function L.Shop()
  local cut = 1 - (ns.Get("ahCut") or 5) / 100
  local out = {}
  for _, o in ipairs(L.Load().shop) do
    local price = P.Price(o.id)
    local row = { id = o.id, cost = o.favor, standing = o.standing, price = price }
    if price then
      row.value = price * cut
      row.perUnit = row.value / o.favor
    end
    out[#out + 1] = row
  end
  table.sort(out, function(a, b)
    if (a.perUnit ~= nil) ~= (b.perUnit ~= nil) then
      return a.perUnit ~= nil
    end
    if a.perUnit and b.perUnit then
      return a.perUnit > b.perUnit
    end
    return a.cost < b.cost
  end)
  return out
end

-- "Expert writ" / "Artisan Herbs crate" style words.
function L.RowWords(r)
  if r.kind == "writ" then
    return (L.RANK_NAMES[r.rank] or "Writ") .. " writ"
  elseif r.kind == "receipt" then
    return "15 Favor + an empty crate"
  elseif r.kind == "label" then
    return "Shipping Label quest"
  elseif r.kind == "crate" then
    return ("%s%s crate"):format(QUALITY_NAMES[r.quality] or "", TIER_NAMES[r.tier] or "")
  elseif r.kind == "sealed" then
    return ("%s%s sealed crate"):format(QUALITY_NAMES[r.quality] or "", TIER_NAMES[r.tier] or "")
  end
  return ""
end
