-- The Darkmoon Faire on Forever: turn-ins, card decks and fortunes priced for
-- reputation (Reps view) and Prize Tickets (Coins view), the ticket prizes,
-- and where and when the Faire is.
--
-- What every number comes from, best first:
--   1. learned in game (Learn.lua): the count a quest asks, the tickets it pays;
--   2. QuestieDB's Forever records, read at run time: the reputation each quest
--      gives, the standing it stops being offered at (requiredMaxRep) and the
--      level it needs (requiredLevel);
--   3. the built-in table below (counts and tickets from the community guides
--      the guild's addon used, wowforever.be / wofwforever.com, 2026-11-28;
--      quest ids, caps and levels from QuestieDB Forever 1.1.10, 2026-12-05).
-- Fixes over the guild addon's table: the last tier stops at 5500 (2500 into
-- Friendly), not 8999; tiers need levels 1/10/20/30/40; fortune quests (50
-- reputation) count; the plan orders turn-ins so low tiers go first.
local _, ns = ...
local U, P, C, Q, Learn = ns.U, ns.Prices, ns.Costs, ns.Bridges.Questie, ns.Learn

local D = {}
ns.Darkmoon = D

D.FACTION = 909
D.TICKETS = 515 -- Darkmoon Prize Ticket (a currency on Forever)
D.STEP = 100 -- reputation per turn-in
local TICKET_ICON = 134481

-- tier -> { cap (absolute standing it stops at), level }
local TIER = { { 500, 1 }, { 1100, 10 }, { 1700, 20 }, { 2500, 30 }, { 5500, 40 } }

-- { quest, item, qty, tickets, tier, by }
local TURNINS = {
  { 7889, 3240, 10, 1, 1, "Blacksmithing" }, -- Coarse Weightstone
  { 7890, 3486, 7, 4, 2, "Blacksmithing" }, -- Heavy Grinding Stone
  { 7891, 3835, 3, 8, 3, "Blacksmithing" }, -- Green Iron Bracers
  { 7892, 7945, 1, 12, 4, "Blacksmithing" }, -- Big Black Mace
  { 7893, 12644, 8, 20, 5, "Blacksmithing" }, -- Dense Grinding Stone (Rituals of Strength)
  { 7894, 4363, 5, 1, 1, "Engineering" }, -- Copper Modulator
  { 7895, 4375, 7, 4, 2, "Engineering" }, -- Whirring Bronze Gizmo
  { 7896, 9313, 36, 8, 3, "Engineering" }, -- Green Firework
  { 7897, 11590, 6, 12, 4, "Engineering" }, -- Mechanical Repair Kit
  { 7898, 15994, 6, 20, 5, "Engineering" }, -- Thorium Widget
  { 7881, 2309, 3, 1, 1, "Leatherworking" }, -- Embossed Leather Boots (Carnival Boots)
  { 7882, 2314, 3, 4, 2, "Leatherworking" }, -- Toughened Leather Armor (Carnival Jerkins)
  { 7883, 5739, 3, 8, 3, "Leatherworking" }, -- Barbaric Harness
  { 7884, 8185, 1, 12, 4, "Leatherworking" }, -- Turtle Scale Leggings
  { 7885, 15564, 8, 20, 5, "Leatherworking" }, -- Rugged Armor Kit
  { 7899, 5134, 5, 1, 1, "Drop" }, -- Small Furry Paw
  { 7900, 11407, 5, 4, 2, "Drop" }, -- Torn Bear Pelt
  { 7901, 4582, 5, 8, 3, "Drop" }, -- Soft Bushy Tail
  { 7902, 5117, 5, 12, 4, "Drop" }, -- Vibrant Plume
  { 7903, 11404, 10, 20, 5, "Drop" }, -- Evil Bat Eye
  { 8222, 19933, 10, 20, 5, "Drop" }, -- Glowing Scorpid Blood
}

-- Card decks to Professor Thaddeus Paleo: 150 reputation, no cap. Cards Ace to Eight.
local DECKS = {
  { quest = 7907, id = 19228, cards = { 19227, 19230, 19231, 19232, 19233, 19234, 19235, 19236 } }, -- Beasts
  { quest = 7929, id = 19267, cards = { 19268, 19269, 19270, 19271, 19272, 19273, 19274, 19275 } }, -- Elementals
  { quest = 7927, id = 19277, cards = { 19276, 19278, 19279, 19280, 19281, 19282, 19283, 19284 } }, -- Portals
  { quest = 7928, id = 19257, cards = { 19258, 19259, 19260, 19261, 19262, 19263, 19264, 19265 } }, -- Warlords
}
local DECK_REP = 150

-- Sayge's fortunes that start "Your Fortune Awaits You..." (repeatable, 50 reputation): { quest, item, place }.
local FORTUNES = {
  { 7937, 19423, "Eastvale Logging Camp, Elwynn Forest" },
  { 7938, 19424, "the Deadmines, Westfall" },
  { 7944, 19443, "the Wailing Caverns, the Barrens" },
  { 7945, 19452, "Palemane Rock, Mulgore" },
}
local FORTUNE_REP = 50

-- What tickets buy at Gelvas Grimegate.
D.PRIZES = {
  { id = 19295, tickets = 5 }, -- Darkmoon Flower
  { id = 19298, tickets = 5 }, -- Minor Darkmoon Prize
  { id = 19292, tickets = 10 }, -- Last Month's Mutton
  { id = 19297, tickets = 12 }, -- Lesser Darkmoon Prize
  { id = 19296, tickets = 40 }, -- Greater Darkmoon Prize
  { id = 19291, tickets = 50 }, -- Darkmoon Storage Box
  { id = 19293, tickets = 50 }, -- Last Year's Mutton
  { id = 19491, tickets = 1200 }, -- Amulet of the Darkmoon
  { id = 19426, tickets = 1200 }, -- Orb of the Darkmoon
}

for _, t in ipairs(TURNINS) do
  Learn.Watch(t[1])
end

-------------------------------------------------------------------------------
-- The facts, best source first
-------------------------------------------------------------------------------

-- qty, tickets, rep, cap, level of a turn-in; `learned` when the count or tickets were read in game.
local function Facts(t)
  local quest, item = t[1], t[2]
  local qty = Learn.Count(quest, item)
  local tickets = Learn.Currency(quest, D.TICKETS)
  local learned = qty ~= nil or tickets ~= nil
  local tier = TIER[t[5]]
  return qty or t[3], tickets or t[4], Q.Rep(quest, D.FACTION) or D.STEP, Q.MaxRep(quest, D.FACTION) or tier[1],
    Q.Level(quest) or tier[2], learned
end

function D.Standing()
  return U.Standing(D.FACTION)
end

function D.Tickets()
  local n, _, icon = U.Currency(D.TICKETS)
  return n or 0, icon or TICKET_ICON
end

-- The turn-in quest that asks for an item, or nil (for importing the old Darkmoon feature's learned counts).
function D.QuestFor(item)
  for _, t in ipairs(TURNINS) do
    if t[2] == item then
      return t[1]
    end
  end
end

-- Every item the views price (turn-ins, decks, cards, fortunes, prizes) and the turn-ins' materials.
function D.Ids()
  local ids = {}
  local function add(id)
    ids[#ids + 1] = id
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
  for _, t in ipairs(TURNINS) do
    add(t[2])
    materials(t[2], 0)
  end
  for _, d in ipairs(DECKS) do
    add(d.id)
    for _, c in ipairs(d.cards) do
      add(c)
    end
  end
  for _, f in ipairs(FORTUNES) do
    add(f[2])
  end
  for _, p in ipairs(D.PRIZES) do
    add(p.id)
  end
  return ids
end

-------------------------------------------------------------------------------
-- Rows
-------------------------------------------------------------------------------

-- Plan entries for a row: the copies you hold (free), then the ones you'd get (each `perUse`), up to what is
-- listed when the price is an ARL scan.
local function Entries(row, gain, cap)
  local out = {}
  if gain <= 0 or row.blocked then
    return out
  end
  local held = ns.Get("useBags") and math.floor((row.have or 0) / row.qty) or 0
  if held > 0 then
    out[#out + 1] = { key = row.key, cost = 0, gain = gain, uses = held, cap = cap, row = row }
  end
  if row.perUse then
    local supply
    if row.node and row.node.src == "buy" and row.node.buySrc == "scan" and row.node.listed then
      supply = math.floor(row.node.listed / row.qty)
    end
    out[#out + 1] = { key = row.key, cost = row.perUse, gain = gain, uses = supply, cap = cap, row = row }
  end
  return out
end

-- Every way, priced: rows { key, kind ("turnin" / "deck" / "fortune"), id, quest, qty, tickets, rep, cap, level,
-- tier, by, node, perUse, have, capped, blocked (why it can't be used), learned }.
function D.Evaluate()
  C.Reset()
  local st = D.Standing()
  local rep = st and st.value or 0
  local level = U.Level()
  local rows = {}
  for _, t in ipairs(TURNINS) do
    local qty, tickets, gain, cap, needLevel, learned = Facts(t)
    local row = { key = "q" .. t[1], kind = "turnin", id = t[2], quest = t[1], qty = qty, tickets = tickets,
      rep = gain, cap = cap, level = needLevel, tier = t[5], by = t[6], learned = learned }
    row.node = C.Node(t[2])
    row.perUse = C.Total(t[2], qty)
    row.have = U.Count(t[2])
    row.capped = rep >= cap
    if row.capped then
      row.blocked = "past your reputation"
    elseif needLevel > level and not ns.Get("ignoreLevel") then
      row.blocked = ("needs level %d"):format(needLevel)
    end
    rows[#rows + 1] = row
  end
  for _, d in ipairs(DECKS) do
    local row = { key = "q" .. d.quest, kind = "deck", id = d.id, quest = d.quest, qty = 1, tickets = 0,
      rep = Q.Rep(d.quest, D.FACTION) or DECK_REP, cards = d.cards }
    row.node = C.Node(d.id)
    row.have = U.Count(d.id)
    local deck = C.Total(d.id, 1)
    local sum = 0
    for _, card in ipairs(d.cards) do
      local c = C.Total(card, 1)
      sum = (sum and c) and sum + c or nil
    end
    row.cardsCost = sum
    if deck and (not sum or deck <= sum) then
      row.perUse, row.via = deck, "deck"
    elseif sum then
      row.perUse, row.via = sum, "cards"
    end
    rows[#rows + 1] = row
  end
  for _, f in ipairs(FORTUNES) do
    local row = { key = "q" .. f[1], kind = "fortune", id = f[2], quest = f[1], qty = 1, tickets = 0,
      rep = Q.Rep(f[1], D.FACTION) or FORTUNE_REP, place = f[3] }
    row.node = C.Node(f[2])
    row.perUse = C.Total(f[2], 1)
    row.have = U.Count(f[2])
    local needLevel = Q.Level(f[1]) or 10
    if needLevel > level and not ns.Get("ignoreLevel") then
      row.blocked = ("needs level %d"):format(needLevel)
    end
    rows[#rows + 1] = row
  end
  return rows, st
end

-- Rows for one goal ("rep" or "tickets"), with their gain per use and plan entries, cheapest per gain first.
function D.Rows(goal)
  local all, st = D.Evaluate()
  local rows = {}
  for _, r in ipairs(all) do
    local gain = goal == "tickets" and r.tickets or r.rep
    if gain > 0 then
      r.gain = gain
      r.perGain = r.perUse and r.perUse / gain
      local cap = r.kind == "turnin" and r.cap or nil
      if r.kind == "deck" then
        cap = nil
      end
      r.entries = Entries(r, gain, cap)
      local listed = r.perUse ~= nil or (r.have or 0) > 0
      if listed or not ns.Get("hideUnlisted") or r.kind == "turnin" then
        rows[#rows + 1] = r
      end
    end
  end
  table.sort(rows, function(a, b)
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
  return rows, st
end

-- The cheapest way to `need` (reputation or tickets) within `budget`: a Plan result, with res.buy (the shopping
-- list: id -> { qty, unit }) and res.real (the plan's cost priced along the listings, what you hold spent once).
function D.Plan(rows, goal, need, budget)
  local entries = {}
  for _, r in ipairs(rows) do
    for _, e in ipairs(r.entries or {}) do
      entries[#entries + 1] = e
    end
  end
  local st = D.Standing()
  local res = ns.Plan.Slots(entries, { need = need, budget = budget, start = st and st.value or 0, step = D.STEP })
  D.Price(res, rows)
  return res
end

-- The plan's real cost and shopping list.
function D.Price(res, rows)
  local byKey = {}
  for _, r in ipairs(rows) do
    byKey[r.key] = r
  end
  local pool, buy, real = C.NewPool(), {}, 0
  for key, n in pairs(res.uses) do
    local r = byKey[key]
    local c
    if r.kind == "deck" and r.via == "cards" then
      c = 0
      local fromDeck = pool.Take(r.id, n)
      for _, card in ipairs(r.cards) do
        local cc = C.Total(card, n - fromDeck, pool, buy)
        c = (c and cc) and c + cc or nil
      end
    else
      c = C.Total(r.id, r.qty * n, pool, buy)
    end
    real = (real and c) and real + c or nil
  end
  res.buy, res.real = buy, real
end

-------------------------------------------------------------------------------
-- Prizes (what tickets are worth when spent)
-------------------------------------------------------------------------------

-- { id, tickets, price (auction), value (after the cut), perTicket } per prize, best value per ticket first.
function D.Prizes()
  local cut = 1 - (ns.Get("ahCut") or 5) / 100
  local out = {}
  for _, p in ipairs(D.PRIZES) do
    local price = P.Price(p.id)
    local row = { id = p.id, cost = p.tickets, price = price }
    if price then
      row.value = price * cut
      row.perUnit = row.value / p.tickets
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

-------------------------------------------------------------------------------
-- Where and when
-------------------------------------------------------------------------------

-- The Faire alternates monthly between Elwynn Forest (south of Goldshire) and Mulgore (below Thunder Bluff): it
-- arrives on the month's first Friday, opens the Monday after, closes a week later. The calendar's holiday
-- events (ids 263 / 264, or their textures) are read first; the rule fills in when it says nothing.
local SITES = {
  elwynn = { map = 1429, x = 0.42, y = 0.70, zone = "Elwynn Forest", spot = "south of Goldshire" },
  mulgore = { map = 1412, x = 0.37, y = 0.38, zone = "Mulgore", spot = "below Thunder Bluff" },
}
local HOLIDAYS = { [263] = "elwynn", [264] = "mulgore" }
local TEXTURES = { [235446] = "elwynn", [235447] = "elwynn", [235448] = "elwynn", [235449] = "mulgore",
  [235450] = "mulgore", [235451] = "mulgore" }
local RULE_FROM = { year = 2026, month = 11, site = "elwynn" }

local function Day(y, m, d)
  return time({ year = y, month = m, day = d, hour = 0, min = 0, sec = 0 })
end

local function Rule(y, m)
  local friday = 1
  for d = 1, 7 do
    if date("*t", Day(y, m, d) + 43200).wday == 6 then
      friday = d
      break
    end
  end
  local months = (y * 12 + m) - (RULE_FROM.year * 12 + RULE_FROM.month)
  local site = months % 2 == 0 and RULE_FROM.site or (RULE_FROM.site == "elwynn" and "mulgore" or "elwynn")
  return { site = site, setup = Day(y, m, friday), open = Day(y, m, friday + 3), close = Day(y, m, friday + 10),
    source = "expected" }
end

local function CalTime(t)
  if type(t) == "table" and t.year and t.month and t.monthDay then
    return time({ year = t.year, month = t.month, day = t.monthDay, hour = t.hour or 0, min = t.minute or 0 })
  end
end

local calendar = { at = -1e9 }
local function ReadCalendar()
  local Cal = C_Calendar
  local nowOk, now = pcall(C_DateAndTime.GetCurrentCalendarTime)
  if not (Cal and Cal.GetMonthInfo and nowOk and type(now) == "table") then
    return nil
  end
  local okShown, shown = pcall(Cal.GetMonthInfo, 0)
  if not (okShown and type(shown) == "table" and shown.year) then
    return nil
  end
  local base = (now.year * 12 + now.month) - (shown.year * 12 + shown.month)
  local runs, any = {}, false
  for k = 0, 1 do
    local offset = base + k
    local okInfo, monthInfo = pcall(Cal.GetMonthInfo, offset)
    for day = 1, (okInfo and type(monthInfo) == "table" and monthInfo.numDays or 0) do
      local okN, n = pcall(Cal.GetNumDayEvents, offset, day)
      n = okN and n or 0
      any = any or n > 0
      for i = 1, n do
        local okE, e = pcall(Cal.GetDayEvent, offset, day, i)
        if okE and type(e) == "table" and e.calendarType == "HOLIDAY" then
          local site = HOLIDAYS[e.eventID or 0] or TEXTURES[e.iconTexture or 0]
          if site or (type(e.title) == "string" and e.title:find("Darkmoon")) then
            local open, close = CalTime(e.startTime), CalTime(e.endTime)
            if open and close then
              runs[#runs + 1] = { site = site, open = open, close = close }
            end
          end
        end
      end
    end
  end
  if not any then
    return nil
  end
  table.sort(runs, function(a, b)
    return a.open < b.open
  end)
  return runs
end

-- { state "open" / "setup" / "soon", site info, open, close, setup, source "calendar" / "expected" }
function D.Faire()
  local now = time()
  if GetTime() - calendar.at > 600 then
    calendar.at = GetTime()
    calendar.runs = ReadCalendar()
    if not calendar.runs and C_Calendar and C_Calendar.OpenCalendar then
      pcall(C_Calendar.OpenCalendar)
    end
  end
  local pick
  for _, r in ipairs(calendar.runs or {}) do
    if r.close > now then
      local rule = Rule(tonumber(date("%Y", r.open)), tonumber(date("%m", r.open)))
      pick = { site = r.site or rule.site, open = r.open, close = r.close, setup = r.open - 3 * 86400,
        source = "calendar" }
      break
    end
  end
  if not pick then
    local t = date("*t", now)
    pick = Rule(t.year, t.month)
    if pick.close <= now then
      pick = t.month == 12 and Rule(t.year + 1, 1) or Rule(t.year, t.month + 1)
    end
  end
  pick.state = now >= pick.open and "open" or now >= pick.setup and "setup" or "soon"
  pick.info = SITES[pick.site]
  return pick
end

ns.On("CALENDAR_UPDATE_EVENT_LIST", function()
  calendar.at = -1e9
end)

local function Span(seconds)
  local d = math.floor(seconds / 86400)
  if d >= 1 then
    return U.Plural(d, "day")
  end
  return U.Plural(math.max(1, math.floor(seconds / 3600)), "hour")
end

-- "Open now in Elwynn Forest (south of Goldshire) · until Sun 13 Dec (3 days left)".
function D.FaireText()
  local f = D.Faire()
  local now = time()
  local where = ("%s (%s)"):format(f.info.zone, f.info.spot)
  local last = f.close - 6 * 3600 -- (the calendar closes it on Monday morning: Sunday is its last day)
  local text
  if f.state == "open" then
    text = ("|cff40ff40Open now|r in %s · until %s (%s left)"):format(where, date("%a %d %b", last), Span(f.close - now))
  elseif f.state == "setup" then
    text = ("|cffffd100Setting up|r in %s · opens %s (in %s)"):format(where, date("%a %d %b", f.open),
      Span(f.open - now))
  else
    text = ("Next: %s · %s to %s (in %s)"):format(where, date("%a %d %b", f.open), date("%a %d %b", last),
      Span(f.open - now))
  end
  if f.source ~= "calendar" then
    text = text .. " |cff909090(expected)|r"
  end
  return text
end

-- A map pin on the Faire.
function D.Pin()
  local f = D.Faire()
  local s = f.info
  if C_Map and C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates then
    local point = UiMapPoint.CreateFromCoordinates(s.map, s.x, s.y)
    if pcall(C_Map.SetUserWaypoint, point) then
      if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
        pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true)
      end
      ns.Print("map pin set on the Darkmoon Faire: %s, %s.", s.zone, s.spot)
      return
    end
  end
  ns.Print("the Darkmoon Faire: %s, %s (%.0f, %.0f).", s.zone, s.spot, s.x * 100, s.y * 100)
end

ns.Command("dmf", "where and when the Darkmoon Faire is", function()
  ns.Print("Darkmoon Faire: %s", D.FaireText())
end)

-- Tooltip lines: for a turn-in item, what it pays and its gold per ticket and per reputation.
local byItem
function D.TooltipLine(id)
  if not byItem then
    byItem = {}
    for _, t in ipairs(TURNINS) do
      byItem[t[2]] = t
    end
  end
  local t = byItem[id]
  if not t then
    return nil
  end
  local qty, tickets = Facts(t)
  local cost = C.Cost(id)
  local text = ("Darkmoon: %d for %d ticket%s"):format(qty, tickets, tickets == 1 and "" or "s")
  if cost then
    text = text .. (" · %s per ticket"):format(U.Money(cost * qty / tickets))
  end
  return text
end
