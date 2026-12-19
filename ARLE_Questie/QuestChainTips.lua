-- Quest Chain Tooltips: hovering a quest giver says, for each quest it gives
-- you (and each one you turn in there), whether it's part of a chain and
-- which step, what it still needs first, and what it unlocks.
--
-- Data: QuestieDB's NpcDB questStarts / questEnds and QuestDB's
-- preQuestGroup / preQuestSingle / nextQuestInChain, through the shared
-- ARLE.Lib.QuestChains index (also Dungeon Lead-ins'); done / in log from
-- Blizzard's quest API. The line goes in through TooltipDataProcessor's Unit
-- post-call, registered once a session (there's no unregister: while the
-- feature is off it returns at once). A hidden tooltip table or GUID (combat,
-- instances) is never read. Nothing of Questie's is used, so it works with
-- QuestieDB alone and next to Questie's own tooltip lines.
local ADDON = ...
local ARLE = _G.ARLExtensions
if not ARLE then
  return
end
local Lib = ARLE.Lib
local QDB = ARLE.Bridge.QuestieDB
local Quests = Lib.Quests
local Chains = Lib.QuestChains

local MAX_NAMES = 3 -- quests named per "needs" / "unlocks" line
local ICON_OFFER = "|TInterface\\GossipFrame\\AvailableQuestIcon:0|t "
local ICON_LOCKED = "|TInterface\\GossipFrame\\AvailableQuestIcon:0:0:0:0:16:16:0:16:0:16:120:120:120|t "
local ICON_TURNIN = "|TInterface\\GossipFrame\\ActiveQuestIcon:0|t "

local F = {
  id = "QuestChainTips",
  addon = ADDON,
  title = "Quest Chain Tooltips",
  group = "Questie",
  extends = "QuestieDB",
  command = "chain",
  commandHelp = "chain steps, requirements and follow-ups on quest givers' tooltips",
  description = "Hover a quest giver to see, for each of its quests, whether it's part of a chain (and which step), what it needs first and what it unlocks.",
  options = {
    { type = "info", text = function(def) return def:GetStatus() end },
    { key = "offers", type = "boolean", label = "Quests this NPC gives", default = true, cmd = "offers" },
    { key = "turnIns", type = "boolean", label = "Quests you turn in here", default = true, cmd = "turnins" },
    { key = "lockedToo", type = "boolean", label = "Also quests you can't take yet", default = true, cmd = "locked",
      desc = "with what they still need, or the level they need" },
    { key = "needs", type = "boolean", label = "Show what a quest needs first", default = true, cmd = "needs" },
    { key = "unlocks", type = "boolean", label = "Show what a quest unlocks", default = true, cmd = "unlocks" },
    { key = "maxQuests", type = "range", label = "Quests per tooltip", min = 1, max = 10, step = 1, default = 5,
      cmd = "max" },
  },
}

local startAt = 0
local shown = 0 -- tooltips with lines this session

-------------------------------------------------------------------------------
-- Quests
-------------------------------------------------------------------------------

local function Name(id)
  return Lib.Str(QDB.Quest(id, "name")) or ("Quest " .. id)
end

local function HasBit(mask, bitIndex)
  return math.floor(mask / 2 ^ (bitIndex - 1)) % 2 == 1
end

-- For the player's faction and class.
local function ForMe(id)
  if not Quests.ForMySide(id) then
    return false
  end
  local classes = tonumber(QDB.Quest(id, "requiredClasses")) or 0
  local myClass = Lib.Plain(select(3, UnitClass("player")))
  return classes <= 0 or type(myClass) ~= "number" or HasBit(classes, myClass)
end

local function AnyDone(list)
  for _, id in ipairs(list) do
    if Quests.IsDone(id) then
      return true
    end
  end
  return false
end

-- What the quest still needs: { names... } of missing earlier quests
-- (all of the group's, or "one of" the single list), or nil.
local function Missing(id)
  local needs = Chains.Needs(id)
  local out = {}
  for _, p in ipairs(needs.group) do
    if not Quests.IsDone(p) and ForMe(p) then
      out[#out + 1] = Name(p)
    end
  end
  local single = {}
  for _, p in ipairs(needs.single) do
    if ForMe(p) then
      single[#single + 1] = p
    end
  end
  if #single > 0 and not AnyDone(single) then
    if #single == 1 then
      out[#out + 1] = Name(single[1])
    else
      local names = {}
      for i = 1, math.min(#single, MAX_NAMES) do
        names[i] = Name(single[i])
      end
      out[#out + 1] = "one of " .. table.concat(names, " / ")
    end
  end
  return #out > 0 and out or nil
end

local function Unlocks(id)
  local out = {}
  for _, n in ipairs(Chains.Next(id)) do
    if ForMe(n) and not Quests.IsDone(n) then
      out[#out + 1] = Name(n)
    end
  end
  return #out > 0 and out or nil
end

local function Names(list)
  if #list <= MAX_NAMES then
    return table.concat(list, ", ")
  end
  local head = {}
  for i = 1, MAX_NAMES do
    head[i] = list[i]
  end
  return table.concat(head, ", ") .. " +" .. (#list - MAX_NAMES)
end

local function ChainText(id)
  local list, pos = Chains.Chain(id, ForMe)
  if #list <= 1 then
    return "|cff9d9d9dsingle quest|r", list, pos
  end
  return ("|cff66bbffchain %d/%d|r"):format(pos, #list), list, pos
end

-- The quests this NPC shows: { id, kind = "offer"|"locked"|"turnin", level }.
local function NpcQuests(npcId)
  local out, seen = {}, {}
  local level = Lib.Plain(UnitLevel("player")) or 1
  if F.db.turnIns then
    local ends = QDB.Npc(npcId, "questEnds")
    for _, id in ipairs(type(ends) == "table" and ends or {}) do
      if type(id) == "number" and not seen[id] and Quests.InLog(id) then
        seen[id] = true
        out[#out + 1] = { id = id, kind = "turnin" }
      end
    end
  end
  if F.db.offers then
    local starts = QDB.Npc(npcId, "questStarts")
    for _, id in ipairs(type(starts) == "table" and starts or {}) do
      if type(id) == "number" and not seen[id] and ForMe(id) and not Quests.IsDone(id) and not Quests.InLog(id) then
        local exclusive = QDB.Quest(id, "exclusiveTo")
        if not (type(exclusive) == "table" and AnyDone(exclusive)) then
          seen[id] = true
          local need = QDB.Quest(id, "requiredLevel")
          local tooLow = type(need) == "number" and need > level
          local locked = tooLow or Missing(id) ~= nil
          if not locked or F.db.lockedToo then
            out[#out + 1] = { id = id, kind = locked and "locked" or "offer", level = tooLow and need or nil }
          end
        end
      end
    end
  end
  -- Turn-ins, then what you can take, then the locked ones.
  local order = { turnin = 1, offer = 2, locked = 3 }
  table.sort(out, function(a, b)
    if order[a.kind] ~= order[b.kind] then
      return order[a.kind] < order[b.kind]
    end
    return a.id < b.id
  end)
  return out
end

-------------------------------------------------------------------------------
-- The tooltip
-------------------------------------------------------------------------------

local function AddLines(tt, npcId)
  local list = NpcQuests(npcId)
  if #list == 0 then
    return
  end
  tt:AddLine(" ")
  local max = F.db.maxQuests or 5
  for i, q in ipairs(list) do
    if i > max then
      tt:AddLine(("   +%d more"):format(#list - max), 0.6, 0.6, 0.6)
      break
    end
    local chain = ChainText(q.id)
    local icon = q.kind == "turnin" and ICON_TURNIN or (q.kind == "locked" and ICON_LOCKED or ICON_OFFER)
    local r, g, b = 1, 0.82, 0
    if q.kind == "locked" then
      r, g, b = 0.6, 0.6, 0.6
    elseif q.kind == "turnin" then
      r, g, b = 0.4, 1, 0.4
    end
    tt:AddDoubleLine(icon .. Name(q.id) .. (q.level and (" |cffff6060(level " .. q.level .. ")|r") or ""), chain,
      r, g, b, 1, 1, 1)
    if F.db.needs and q.kind ~= "turnin" then
      local missing = Missing(q.id)
      if missing then
        tt:AddLine("   Needs first: " .. Names(missing), 1, 0.45, 0.45, true)
      end
    end
    if F.db.unlocks then
      local nexts = Unlocks(q.id)
      if nexts then
        tt:AddLine("   Unlocks: " .. Names(nexts), 0.55, 0.8, 1, true)
      end
    end
  end
  shown = shown + 1
  tt:Show()
end

local function NpcIdFromGuid(guid)
  if type(guid) ~= "string" or Lib.IsSecret(guid) then
    return nil
  end
  local kind, _, _, _, _, id = strsplit("-", guid)
  if kind == "Creature" then
    return tonumber(id)
  end
end

local installed = false
local function Install()
  if installed then
    return
  end
  installed = true
  if not (TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType) then
    F:Debug("no TooltipDataProcessor: no lines on quest givers")
    return
  end
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tt, data)
    if not F._active or tt ~= GameTooltip or GetTime() < startAt or not Chains.Ensure(F) then
      return
    end
    if type(data) ~= "table" or Lib.IsSecret(data) then
      return
    end
    local npcId = NpcIdFromGuid(data.guid)
    if npcId then
      ARLE.Debug.Call(F, AddLines, tt, npcId)
    end
  end)
end

-------------------------------------------------------------------------------
-- Lifecycle
-------------------------------------------------------------------------------

function F:OnEnable()
  startAt = GetTime() + 1 -- (out of the login rush)
  self:After(1, function()
    Chains.Ensure(self)
  end)
  Install()
end

function F:GetStatus()
  local state = Chains.State()
  if state == "failed" then
    return "Active · QuestieDB's quest data wasn't found"
  end
  if state ~= "ready" then
    return ("Active · reading quest chains (%d quests so far)"):format(Chains.Count())
  end
  return ("Active · adds chain lines to quest givers' tooltips (%d shown this session)"):format(shown)
end

F.commands = {
  { name = "check", args = "<questID>", help = "a quest's chain, what it needs and what it unlocks", run = function(self, rest)
    local id = tonumber(rest)
    if not id then
      self:Print("usage: /arl chain check <questID>")
      return
    end
    if not Chains.Ensure(self) then
      self:Print("still reading QuestieDB's quest chains, try again in a moment.")
      return
    end
    local _, list, pos = ChainText(id)
    if #list <= 1 then
      self:Print(("%s (%d) isn't part of a chain."):format(Name(id), id))
    else
      self:Print(("%s (%d) is step %d of %d:"):format(Name(id), id, pos, #list))
      for i, step in ipairs(list) do
        print(("   %d. %s (%d)%s%s"):format(i, Name(step), step, step == id and " <" or "",
          Quests.IsDone(step) and " · done" or (Quests.InLog(step) and " · in your log" or "")))
      end
    end
    local missing = Missing(id)
    print("   Needs first: " .. (missing and table.concat(missing, ", ") or "nothing left"))
    local nexts = Unlocks(id)
    print("   Unlocks: " .. (nexts and table.concat(nexts, ", ") or "nothing"))
  end },
}

ARLE:RegisterModule(F)
