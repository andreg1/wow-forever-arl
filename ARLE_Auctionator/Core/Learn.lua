-- Learning from the quest window: when you hand a quest in, the game says what
-- it asks for (QUEST_PROGRESS) and what it pays (QUEST_COMPLETE). ARL keeps
-- that for the quests its views price (Faire turn-ins, writs, crates, labels),
-- so a count or a reward that differs on Forever from the built-in numbers or
-- the databases corrects itself the first time anyone on the account turns it
-- in. Kept account wide in the shared data (learned)[questID] = { items = { [itemID] =
-- count }, currency = { [currencyID] = amount }, at }.
local _, ns = ...

local L = {}
ns.Learn = L

local watched = {} -- questID -> true: the quests the data files care about
local askers = {} -- functions(quest) -> true for quests a data file claims (its tables load on demand)

function L.Watch(quest)
  if quest then
    watched[quest] = true
  end
end

-- fn(quest) says whether a quest is one of a data file's; asked only for quests not watched yet.
function L.Claim(fn)
  askers[#askers + 1] = fn
end

local function Watched(quest)
  if watched[quest] then
    return true
  end
  for _, fn in ipairs(askers) do
    if ns.Call(fn, quest) or watched[quest] then
      watched[quest] = true
      return true
    end
  end
  return false
end

-- What was learned about a quest, or nil.
function L.Get(quest)
  return quest and ns.db and ns.db.learned[quest]
end

-- The count a quest asks of an item (learned), or nil.
function L.Count(quest, item)
  local l = L.Get(quest)
  return l and l.items and l.items[item]
end

-- The amount of a currency a quest pays (learned), or nil.
function L.Currency(quest, currency)
  local l = L.Get(quest)
  return l and l.currency and l.currency[currency]
end

local function QuestID()
  local id = GetQuestID and GetQuestID()
  return id and id > 0 and id or nil
end

local progressQuest

ns.On("QUEST_PROGRESS", function()
  local quest = QuestID()
  progressQuest = nil
  if not (quest and Watched(quest)) then
    return
  end
  local items = {}
  for i = 1, (GetNumQuestItems and GetNumQuestItems() or 0) do
    local id = ns.U.LinkID(GetQuestItemLink("required", i))
    local _, _, count = GetQuestItemInfo("required", i)
    if id and count and count > 0 then
      items[id] = count
    end
  end
  if next(items) then
    progressQuest = quest
    local l = ns.db.learned[quest] or {}
    ns.db.learned[quest] = l
    l.items, l.at = items, time()
  end
end)

-- The currencies a quest window pays: { [id] = amount }.
local function RewardCurrencies()
  local out = {}
  local n = GetNumRewardCurrencies and GetNumRewardCurrencies() or 0
  for i = 1, n do
    local id, amount
    if C_QuestOffer and C_QuestOffer.GetQuestRewardCurrencyInfo then
      local ok, c = pcall(C_QuestOffer.GetQuestRewardCurrencyInfo, "reward", i)
      if ok and type(c) == "table" then
        id, amount = c.currencyID, c.totalRewardAmount or c.baseRewardAmount
      end
    end
    if not id and GetQuestCurrencyID then
      id = GetQuestCurrencyID("reward", i)
    end
    if not amount and GetQuestCurrencyInfo then
      local _, _, a = GetQuestCurrencyInfo("reward", i)
      amount = a
    end
    if id and amount and amount > 0 then
      out[id] = amount
    end
  end
  return out
end

ns.On("QUEST_COMPLETE", function()
  local quest = QuestID()
  if not (quest and Watched(quest)) then
    return
  end
  local currency = RewardCurrencies()
  local l = ns.db.learned[quest] or {}
  ns.db.learned[quest] = l
  if next(currency) then
    l.currency = currency
  end
  l.at = time()
  if progressQuest == quest then
    progressQuest = nil
  end
  ns.Debounce("learned", 0.5, function()
    ns.Fire("LEARNED", quest)
  end)
end)

ns.Command("learned", "lists the quest counts and rewards ARL has read in game", function()
  local n = 0
  for quest, l in pairs(ns.db.learned) do
    n = n + 1
    local parts = {}
    for id, c in pairs(l.items or {}) do
      parts[#parts + 1] = ("%dx %s"):format(c, ns.U.ItemName(id))
    end
    for id, a in pairs(l.currency or {}) do
      local _, name = ns.U.Currency(id)
      parts[#parts + 1] = ("pays %d %s"):format(a, name or ("currency " .. id))
    end
    print(("   quest %d: %s"):format(quest, table.concat(parts, ", ")))
  end
  if n == 0 then
    ns.Print("nothing learned yet: counts and rewards are read when you hand a quest in.")
  end
end)

-------------------------------------------------------------------------------
-- What a vendor really pays. Deals buys below the vendor price only when that
-- is a sure profit, so ARL checks the client's number against the game: after
-- you sell something, the merchant's buyback list says what it paid. A price
-- that differs is kept (the shared data (vendor)[itemID], account wide) and used instead.
-- Gear is left out: a worn item can sell for less than a new one.
-------------------------------------------------------------------------------

local function ReadBuyback()
  local n = GetNumBuybackItems and GetNumBuybackItems() or 0
  for i = 1, n do
    local id = C_MerchantFrame and C_MerchantFrame.GetBuybackItemID and ns.U.Plain(C_MerchantFrame.GetBuybackItemID(i))
      or ns.U.LinkID(GetBuybackItemLink and GetBuybackItemLink(i))
    local _, _, price, qty = GetBuybackItemInfo(i)
    price, qty = ns.U.Plain(price), ns.U.Plain(qty)
    local item = id and ns.U.Item(id)
    if item and item.name and price and qty and qty > 0 and item.classID ~= 2 and item.classID ~= 4 then
      local unit = math.floor(price / qty + 0.5)
      ns.db.vendor[id] = unit ~= (item.vendor or 0) and unit or nil
    end
  end
end

ns.On("MERCHANT_UPDATE", function()
  ns.Debounce("buyback", 0.3, ReadBuyback)
end)
