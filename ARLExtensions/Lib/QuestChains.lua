-- ARLE.Lib.QuestChains: which quests follow which, from QuestieDB, for every
-- feature that walks quest chains (Dungeon Lead-ins, Quest Chain Tooltips).
--
--   C.Ensure(def)     starts the index (sliced over frames with def:After)
--                     unless it's ready or being built; true once ready
--   C.State()         nil, "building", "ready" or "failed"
--   C.Count()         quests read so far
--   C.Next(id)        { questIds that follow it } (may be empty)
--   C.Prev(id)        { questIds it follows } (may be empty)
--   C.Needs(id)       { group = { all of these }, single = { one of these } }
--                     (QuestieDB's preQuestGroup / preQuestSingle, as is)
--   C.Chain(id, keep) the line it sits in: an ordered list of questIds and
--                     its position. One step back / forward at a time, only
--                     through quests keep(id) accepts (e.g. the player's
--                     faction); several choices: the one with fewest others
--
-- "Follows": nextQuestInChain (A -> its next), and every quest naming another
-- in preQuestSingle / preQuestGroup. Built once a session, whoever asks first;
-- if that feature goes off mid-way (its timers are dropped), the next Ensure
-- starts it again.
local _, ns = ...
local ARLE = ns.ARLE
local C = {}
ARLE.Lib.QuestChains = C

local DB = ARLE.Bridge.QuestieDB

local SLICE = 250 -- quests read per frame
local MAX_STEPS = 25 -- longest chain walked each way

local succ, pred = {}, {}
local state, count, builder

local function Add(from, to)
  if type(from) ~= "number" or type(to) ~= "number" or from <= 0 or to <= 0 or from == to then
    return
  end
  local s = succ[from]
  if not s then
    s = {}
    succ[from] = s
  end
  s[#s + 1] = to
  local p = pred[to]
  if not p then
    p = {}
    pred[to] = p
  end
  p[#p + 1] = from
end

local function IndexQuest(id)
  Add(id, DB.Quest(id, "nextQuestInChain"))
  for _, field in ipairs({ "preQuestSingle", "preQuestGroup" }) do
    local pre = DB.Quest(id, field)
    if type(pre) == "table" then
      for _, p in ipairs(pre) do
        Add(math.abs(tonumber(p) or 0), id)
      end
    end
  end
end

-- (The same quest can be linked twice, by nextQuestInChain and a pre field.)
local function Dedupe(t)
  for k, list in pairs(t) do
    local seen, out = {}, {}
    for _, id in ipairs(list) do
      if not seen[id] then
        seen[id] = true
        out[#out + 1] = id
      end
    end
    t[k] = out
  end
end

function C.Ensure(def)
  if state == "ready" then
    return true
  end
  if state == "building" and builder and builder._active then
    return false
  end
  if not DB.Ready() then
    state = "failed"
    return false
  end
  local ids = DB.AllQuestIds()
  succ, pred, state, count, builder = {}, {}, "building", 0, def
  local i = 0
  local function Step()
    local stop = math.min(#ids, i + SLICE)
    for j = i + 1, stop do
      pcall(IndexQuest, ids[j])
    end
    i = stop
    count = i
    if i < #ids then
      def:After(0, Step)
    else
      Dedupe(succ)
      Dedupe(pred)
      state, builder = "ready", nil
      def:Debug("quest chains: %d quests read", #ids)
    end
  end
  Step()
  return state == "ready"
end

function C.State()
  return state
end

function C.Count()
  return count or 0
end

local EMPTY = {}

function C.Next(id)
  return succ[id] or EMPTY
end

function C.Prev(id)
  return pred[id] or EMPTY
end

function C.Needs(id)
  local group, single = DB.Quest(id, "preQuestGroup"), DB.Quest(id, "preQuestSingle")
  local function list(t)
    local out = {}
    for _, v in ipairs(type(t) == "table" and t or EMPTY) do
      local n = math.abs(tonumber(v) or 0)
      if n > 0 then
        out[#out + 1] = n
      end
    end
    return out
  end
  return { group = list(group), single = list(single) }
end

-- One step from id through `links` (succ or pred): the accepted choice with
-- the fewest links of its own (the plainest continuation), not yet visited.
local function Step(id, links, keep, visited)
  local best, bestN
  for _, n in ipairs(links[id] or EMPTY) do
    if not visited[n] and (not keep or keep(n)) then
      local size = #(links[n] or EMPTY)
      if not best or size < bestN then
        best, bestN = n, size
      end
    end
  end
  return best
end

function C.Chain(id, keep)
  if state ~= "ready" or type(id) ~= "number" then
    return { id }, 1
  end
  local visited = { [id] = true }
  local back = {}
  local cur = id
  for _ = 1, MAX_STEPS do
    cur = Step(cur, pred, keep, visited)
    if not cur then
      break
    end
    visited[cur] = true
    back[#back + 1] = cur
  end
  local list = {}
  for i = #back, 1, -1 do
    list[#list + 1] = back[i]
  end
  list[#list + 1] = id
  local pos = #list
  cur = id
  for _ = 1, MAX_STEPS do
    cur = Step(cur, succ, keep, visited)
    if not cur then
      break
    end
    visited[cur] = true
    list[#list + 1] = cur
  end
  return list, pos
end
