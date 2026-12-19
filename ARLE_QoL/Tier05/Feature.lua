-- Tier 0.5 Guide: a small step-by-step guide through the Tier 0.5 (Dungeon
-- Set 2) quest chain on Forever, from "you're not 58 yet" to Saving the Best
-- for Last.
--
-- Design: the chain and every tip are our own data (Tier05/Data.lua, written
-- from Forever's QuestieDB data plus the Forever and Classic guides; no other
-- addon's text or code). Progress comes from Blizzard's quest API only
-- (C_QuestLog.IsQuestFlaggedCompleted / GetLogIndexForQuestID / IsComplete /
-- GetQuestObjectives), items from ARLE.Lib.Items, gold from GetMoney, standing
-- from C_Reputation; the NPCs' places from QuestieDB (required, the user's
-- choice 2026-12-19: ARLE.Bridge.QuestieDB.NpcPlace). A step counts as done when one of
-- its quest IDs for this class and side is flagged done (Forever keeps its
-- own copies of some quests, all listed), or a later step is done or in the
-- log (a quest whose flag the server doesn't keep). The window opens on the
-- chain quest in the log, else the next one to pick up, else "Getting ready"
-- while the character is below the chain's level.
--
-- The window (Tier05/UI.lua) is an ARLE.UI.Window in the theme, 320 px wide
-- and only as tall as the step needs (maxHeight). Nothing is hooked, nothing
-- protected is touched; map pins are C_Map.SetUserWaypoint + C_SuperTrack.
local ADDON, ns = ...
local ARLE = _G.ARLExtensions
if not ARLE then
  return
end
local Lib = ARLE.Lib
local Items = Lib.Items
local T = ns.Tier05

local START_LEVEL = 58 -- An Earnest Proposition's required level
local PREP_LEVEL = 55  -- the "start getting ready" notice
local REFRESH = 0.5    -- seconds; quest / bag events are folded into one repaint

local F = {
  id = "Tier05Guide",
  addon = ADDON,
  title = "Tier 0.5 Guide",
  group = "QualityOfLife",
  command = "t05",
  commandAliases = { "tier05", "d2" },
  commandHelp = "a step-by-step guide through the Tier 0.5 (Dungeon Set 2) quest chain",
  mainHelp = "opens or closes the guide on the step you're on",
  commands = {
    { name = "next", help = "shows the next step", run = function(self) self:Go(1) end },
    { name = "prev", help = "shows the step before", run = function(self) self:Go(-1) end },
    { name = "now", help = "back to the step you're on", run = function(self) self:Open(true) end },
    { name = "where", help = "says in chat which step you're on and why", always = true,
      run = function(self) self:Where() end },
  },
  description = "A small window that walks you through the Tier 0.5 quest chain step by step: what to bring, "
    .. "where to go, which dungeons and bosses, and what to buy or craft. It opens on the quest you have, or "
    .. "the next one to pick up, and tells you when you're close to the level to start.",
  options = {
    { type = "info", text = function(def) return def:GetStatus() end },
    { key = "levelNotice", type = "boolean", label = "Tell me when I'm close to the level to start (55 and 58)",
      default = true, cmd = "notice" },
    { key = "openOnAccept", type = "boolean", label = "Open the guide when I pick up a quest of the chain",
      default = false, cmd = "auto" },
    { key = "hideInCombat", type = "boolean", label = "Hide it in combat (back after)", default = true,
      cmd = "combat" },
    { key = "showDone", type = "boolean", label = "Keep tips I've already done in the list", default = true },
    { key = "scale", type = "range", label = "Size (%)", min = 70, max = 150, step = 5, default = 100 },
    { key = "maxHeight", type = "range", label = "Tallest it gets (px)", min = 240, max = 700, step = 20,
      default = 420 },
    { type = "button", label = "Open the guide", nocmd = true, run = function(def) def:Open(true) end },
    ARLE.Options.Preset.ResetPosition(),
  },
}

local G = {}  -- the logic the window reads (ns.Tier05Guide)
ns.Tier05Guide = G
G.F = F
G.START_LEVEL = START_LEVEL

local cache = {} -- per refresh: step key -> state

-------------------------------------------------------------------------------
-- Who's playing
-------------------------------------------------------------------------------

function G.Class()
  local _, class = UnitClass("player")
  return class or "WARRIOR"
end

function G.Side()
  local f = UnitFactionGroup("player")
  return f == "Horde" and "H" or "A"
end

function G.Level()
  return UnitLevel("player") or 1
end

-------------------------------------------------------------------------------
-- Quest IDs and state
-------------------------------------------------------------------------------

-- The quest IDs of a step for this character. step.q is either a list (every
-- class and side), or { A = <list or per class>, H = ... }, or per class
-- ({ DRUID = id or list, ... }); step.alt adds Forever's copies.
local function AddIds(out, v)
  if type(v) == "number" then
    out[#out + 1] = v
  elseif type(v) == "table" then
    for _, id in ipairs(v) do
      out[#out + 1] = id
    end
  end
end

function G.Ids(step)
  local out, q = {}, step.q
  local class, side = G.Class(), G.Side()
  if type(q) ~= "table" then
    q = {} -- Bodley's four-way steps: the variants' IDs below
  end
  if q[1] then
    AddIds(out, q)
  else
    local s = q[side] or q
    if type(s) == "table" and (s[class] or s.all) then
      AddIds(out, s[class])
      AddIds(out, s.all)
    elseif type(s) == "table" and s[1] then
      AddIds(out, s)
    end
  end
  for _, v in ipairs(step.variants or {}) do
    AddIds(out, v.q)
  end
  AddIds(out, step.alt)
  return out
end

-- A step's name for this side (Return to Deliana / Mokvar).
function G.StepName(step)
  return G.Side() == "H" and step.nameH or step.name
end

-- An icon spec: an item ID, "piece:<slot>" (this class's Tier 0 piece), a
-- T.ICON key or a texture path. Returns texture, itemID.
function G.Icon(spec)
  if type(spec) == "string" then
    local slot = spec:match("^piece:(%a+)$")
    if slot then
      local d = T.D1[G.Class()] and T.D1[G.Class()][slot]
      spec = d and d[1]
    else
      return T.ICON[spec] or spec
    end
  end
  if type(spec) == "number" then
    local icon = (C_Item and C_Item.GetItemIconByID and Lib.Call(C_Item.GetItemIconByID, spec))
      or (GetItemIcon and Lib.Call(GetItemIcon, spec))
    return icon or 134400, spec
  end
  return T.ICON.tip
end

local function Done(id)
  return C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted and Lib.Call(C_QuestLog.IsQuestFlaggedCompleted, id)
    or (IsQuestFlaggedCompleted and Lib.Call(IsQuestFlaggedCompleted, id)) or false
end

local function InLog(id)
  if C_QuestLog and C_QuestLog.GetLogIndexForQuestID then
    local i = Lib.Call(C_QuestLog.GetLogIndexForQuestID, id)
    return i ~= nil and i ~= 0
  end
  return false
end

local function Complete(id)
  if C_QuestLog and C_QuestLog.IsComplete then
    return Lib.Call(C_QuestLog.IsComplete, id) and true or false
  end
  return IsQuestComplete and Lib.Call(IsQuestComplete, id) and true or false
end

-- { done, inLog, ready, id (the one in the log / done / first), assumed }
local function RawState(step)
  local st = { ids = G.Ids(step) }
  for _, id in ipairs(st.ids) do
    if InLog(id) then
      st.inLog, st.id = true, id
      st.ready = Complete(id)
      break
    end
  end
  if not st.inLog then
    for _, id in ipairs(st.ids) do
      if Done(id) then
        st.done, st.id = true, id
        break
      end
    end
  end
  st.id = st.id or st.ids[1]
  return st
end

-- Every step's state, the later steps settling the earlier ones: a step
-- before one that's done or in the log counts as done.
function G.States()
  if cache.list then
    return cache.list
  end
  local list = {}
  local later = false
  for i = #T.STEPS, 1, -1 do
    local step = T.STEPS[i]
    local st
    if step.prep then
      st = { ids = {} }
    else
      st = RawState(step)
    end
    if later and not st.done and not st.inLog and not step.prep then
      st.done, st.assumed = true, true
    end
    if st.done or st.inLog then
      later = true
    end
    list[i] = st
  end
  -- Getting ready: done once the first quest is picked up or done.
  for i, step in ipairs(T.STEPS) do
    if step.prep then
      list[i].done = later
    end
  end
  cache.list = list
  return list
end

function G.State(i)
  return G.States()[i] or {}
end

function G.Invalidate()
  cache.list = nil
end

-- The step to open on: the first in the log, else the first not done (the
-- prep step while below the chain's level and nothing started).
function G.CurrentIndex()
  local states = G.States()
  for i, st in ipairs(states) do
    if st.inLog then
      return i, "in your quest log"
    end
  end
  for i, st in ipairs(states) do
    if not st.done then
      if T.STEPS[i].prep then
        if G.Level() < START_LEVEL then
          return i, "below level " .. START_LEVEL
        end
      else
        return i, "the next one to pick up"
      end
    end
  end
  return #T.STEPS, "the chain is done"
end

-- How many steps are done (prep left out) and how many there are.
function G.Progress()
  local done, total = 0, 0
  for i, st in ipairs(G.States()) do
    if not T.STEPS[i].prep then
      total = total + 1
      if st.done then
        done = done + 1
      end
    end
  end
  return done, total
end

-- The quest's live objectives while it's in the log: { {text, done}, ... }.
function G.Objectives(st)
  if not (st and st.inLog and st.id and C_QuestLog and C_QuestLog.GetQuestObjectives) then
    return nil
  end
  local list = Lib.Call(C_QuestLog.GetQuestObjectives, st.id)
  if not Lib.Readable(list) then
    return nil
  end
  local out = {}
  for _, o in ipairs(list) do
    if Lib.Readable(o) and Lib.Str(o.text) then
      out[#out + 1] = { text = o.text, done = o.finished and true or false }
    end
  end
  return out
end

-------------------------------------------------------------------------------
-- Tips
-------------------------------------------------------------------------------

-- Is a tip for this character? (tip.classes / tip.side / tip.notClasses)
function G.TipApplies(tip)
  if tip.side and tip.side ~= G.Side() then
    return false
  end
  local class = G.Class()
  if tip.classes and not tip.classes[class] then
    return false
  end
  if tip.notClasses and tip.notClasses[class] then
    return false
  end
  return true
end

local function Standing(factionID)
  if C_Reputation and C_Reputation.GetFactionDataByID then
    local d = Lib.Call(C_Reputation.GetFactionDataByID, factionID)
    if Lib.Readable(d) and type(d.reaction) == "number" then
      return d.reaction
    end
  end
  if GetFactionInfoByID then
    local _, _, standing = Lib.Call(GetFactionInfoByID, factionID)
    return standing
  end
end

-- An item a tip names for this class: tip.item, or tip.classItem[class].
function G.TipItem(tip)
  if tip.classItem then
    return tip.classItem[G.Class()]
  end
  return tip.item
end

-- true (done), false (not yet) or nil (nothing to check).
function G.TipDone(tip, st)
  if st and st.done then
    return true
  end
  local item = G.TipItem(tip)
  if item and tip.count ~= false then
    local have = Items.Count(item, true) or 0
    return have >= (tip.count or 1), have
  end
  if tip.gold then
    return (GetMoney() or 0) >= tip.gold
  end
  if tip.rep then
    local s = Standing(tip.rep[1])
    return s ~= nil and s >= tip.rep[2]
  end
  if tip.level then
    return G.Level() >= tip.level
  end
  if tip.quest then
    return Done(tip.quest) or InLog(tip.quest)
  end
end

-- Bodley's four-way steps: the variant this character has (in the log, or
-- done), else the one Forever usually gives this class. Returns variant, known.
function G.Variant(step, st)
  if not step.variants then
    return nil
  end
  if st and st.id and (st.inLog or (st.done and not st.assumed)) then
    for _, v in ipairs(step.variants) do
      if v.q == st.id then
        return v, true
      end
    end
  end
  local class = G.Class()
  for _, v in ipairs(step.variants) do
    if v.classes and v.classes[class] then
      return v, false
    end
  end
  return step.variants[1], false
end

-- A Tier 0 piece tip ({ piece = slot }) for this class.
local pieceTips = {}
local function PieceTip(slot)
  local class = G.Class()
  local key = class .. slot
  local d = T.D1[class] and T.D1[class][slot]
  if not d then
    return nil
  end
  local name = Items.Name(d[1])
  if name and name:find("^item %d+$") then
    name = nil -- not loaded yet (GET_ITEM_INFO_RECEIVED repaints)
  end
  local tip = pieceTips[key]
  if not tip or (name and tip.named ~= name) then
    tip = { icon = d[1], item = d[1], named = name,
      text = "Tier 0 " .. T.SLOTS[slot]:lower() .. (name and (": " .. name) or ""),
      more = d[2] .. ". Only your own class's set counts, and the turn-in takes the piece." }
    pieceTips[key] = tip
  end
  return tip
end

-- The tips shown for a step: its own, for this class and side, with the
-- pick-up and turn-in added from step.from / step.to.
function G.Tips(step, st)
  local out = {}
  local function npc(key, verb)
    if type(key) == "table" then
      key = key[G.Side()]
    end
    local n = key and T.NPC[key]
    if n then
      out[#out + 1] = { kind = verb, icon = verb == "from" and "available" or "active",
        text = (verb == "from" and "Pick up from " or "Turn in to ") .. n.name .. " · " .. (n.zone or ""),
        more = n.note, at = key }
    end
  end
  npc(step.from, "from")
  local v, known = G.Variant(step, st)
  if v then
    for _, tip in ipairs(v.tips or {}) do
      out[#out + 1] = tip
    end
    if not known then
      local others = {}
      for _, o in ipairs(step.variants) do
        if o ~= v then
          others[#others + 1] = o.name
        end
      end
      out[#out + 1] = { icon = "tip", text = "Bodley may give another one",
        more = "On Forever this part goes by class, and yours is usually " .. v.name .. ". If Bodley offers "
          .. "another (" .. table.concat(others, ", ") .. "), its tips show here once you pick it up." }
    end
  end
  for _, tip in ipairs(step.tips or {}) do
    if tip.piece then
      local p = PieceTip(tip.piece)
      if p then
        out[#out + 1] = p
      end
    elseif G.TipApplies(tip) then
      out[#out + 1] = tip
    end
  end
  if step.to ~= step.from or not step.from then
    npc(step.to, "to")
  end
  return out
end

-- Where a tip points: { map, x, y, label } from tip.at (an NPC key: QuestieDB's spawn; or a place).
function G.Place(tip)
  local at = tip.at
  if type(at) == "string" then
    local n = T.PLACE[at]
    local where = n
    if not n then
      n = T.NPC[at]
      where = n and ARLE.Bridge.QuestieDB.NpcPlace(n.name)
    end
    if where and where.map then
      return { map = where.map, x = where.x, y = where.y, label = n.name .. (n.zone and (", " .. n.zone) or "") }
    end
  elseif type(at) == "table" and at.map then
    return at
  end
end

function G.Pin(tip)
  local p = G.Place(tip)
  if not p then
    return
  end
  if not (C_Map and C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates) then
    F:Print(("%s (%.1f, %.1f)."):format(p.label or "there", p.x, p.y))
    return
  end
  local point = Lib.Call(UiMapPoint.CreateFromCoordinates, p.map, p.x / 100, p.y / 100)
  if point and Lib.Call(C_Map.SetUserWaypoint, point) ~= false then
    if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
      Lib.Call(C_SuperTrack.SetSuperTrackedUserWaypoint, true)
    end
    F:Print(("map pin set: %s (%.0f, %.0f)."):format(p.label or "there", p.x, p.y))
  else
    F:Print(("%s (%.1f, %.1f)."):format(p.label or "there", p.x, p.y))
  end
end

-- The set this class gets (T.SETS[class]).
function G.Set()
  return T.SETS[G.Class()] or T.SETS.WARRIOR
end

-------------------------------------------------------------------------------
-- The window
-------------------------------------------------------------------------------

local shown = nil -- index of the step on show (nil = follow the current one)
local hiddenForCombat = false

function G.Shown()
  local cur = G.CurrentIndex()
  return shown or cur
end

function G.Show(i)
  shown = math.max(1, math.min(#T.STEPS, i))
  ns.Tier05UI.Paint()
end

function G.Follow()
  shown = nil
  ns.Tier05UI.Paint()
end

local function Refresh()
  G.Invalidate()
  if ns.Tier05UI.IsShown() then
    ns.Tier05UI.Paint()
  end
end

function F:Open(force)
  local ui = ns.Tier05UI
  if ui.IsShown() and not force then
    ui.Hide()
    return
  end
  shown = nil
  G.Invalidate()
  ui.Show()
end

function F:Go(delta)
  local ui = ns.Tier05UI
  if not ui.IsShown() then
    G.Invalidate()
    ui.Show()
  end
  G.Show(G.Shown() + delta)
end

function F:Where()
  G.Invalidate()
  local i, why = G.CurrentIndex()
  local step = T.STEPS[i]
  local done, total = G.Progress()
  self:Print(("step %d of %d: %s (%s). %d of %d quests done."):format(i - 1, #T.STEPS - 1, G.StepName(step), why,
    done, total))
  local st = G.State(i)
  if #st.ids > 0 then
    print("   quest IDs checked: " .. table.concat(st.ids, ", ") .. (st.assumed and " (counted done: a later step is)" or ""))
  end
end

function F:OnResetPosition()
  ns.Tier05UI.Place()
end

-------------------------------------------------------------------------------
-- Level notices
-------------------------------------------------------------------------------

local function LevelNotice(level)
  if not F.db.levelNotice then
    return
  end
  local states = G.States()
  for i, st in ipairs(states) do
    if not T.STEPS[i].prep and (st.done or st.inLog) then
      return -- already on the chain
    end
  end
  local set = G.Set()
  if level == PREP_LEVEL then
    F:Print(("Tier 0.5 (%s) starts at level %d. Time to get ready: your Tier 0 pieces, Argent Dawn reputation, "
      .. "the dungeon keys and about 250 gold. /arl t05 shows what to collect."):format(set.name, START_LEVEL))
  elseif level == START_LEVEL then
    F:Print(("you can start the Tier 0.5 chain now (%s). /arl t05 opens the guide."):format(set.name))
    F:Alert({ text = "Tier 0.5 can start now", sub = "/arl t05 opens the guide", icon = set.icon, duration = 8 })
  end
end

-------------------------------------------------------------------------------
-- Enable / disable
-------------------------------------------------------------------------------

local function IsChainQuest(id)
  for _, step in ipairs(T.STEPS) do
    for _, q in ipairs(G.Ids(step)) do
      if q == id then
        return true
      end
    end
  end
  return false
end

function F:OnEnable()
  shown, hiddenForCombat = nil, false
  G.Invalidate()
  local function Later()
    self:Debounce("refresh", REFRESH, Refresh)
  end
  self:On("QUEST_LOG_UPDATE", Later)
  self:On("QUEST_TURNED_IN", Later)
  self:On("QUEST_REMOVED", Later)
  self:On("BAG_UPDATE_DELAYED", Later)
  self:On("PLAYER_MONEY", Later)
  self:On("UPDATE_FACTION", Later)
  self:On("GET_ITEM_INFO_RECEIVED", function()
    if ns.Tier05UI.IsShown() then
      self:Debounce("items", 0.3, function()
        ns.Tier05UI.Paint()
      end)
    end
  end)
  self:On("QUEST_ACCEPTED", function(_, _, a, b)
    Later()
    local id = tonumber(b) or tonumber(a) -- (questID) on modern clients, (logIndex, questID) on older ones
    if id and self.db.openOnAccept and IsChainQuest(id) and not ns.Tier05UI.IsShown() then
      self:After(REFRESH + 0.1, function()
        G.Invalidate()
        shown = nil
        ns.Tier05UI.Show()
      end)
    end
  end)
  self:On("PLAYER_LEVEL_UP", function(_, _, level)
    Later()
    self:After(1, function()
      G.Invalidate()
      LevelNotice(tonumber(level) or G.Level())
    end)
  end)
  self:On("PLAYER_REGEN_DISABLED", function()
    if self.db.hideInCombat and ns.Tier05UI.IsShown() then
      hiddenForCombat = true
      ns.Tier05UI.Hide()
    end
  end)
  self:On("PLAYER_REGEN_ENABLED", function()
    if hiddenForCombat then
      hiddenForCombat = false
      G.Invalidate()
      ns.Tier05UI.Show()
    end
  end)
end

function F:OnDisable()
  ns.Tier05UI.Hide()
end

function F:OnOptionChanged()
  if ns.Tier05UI.IsShown() then
    ns.Tier05UI.Paint()
  end
end

function F:GetStatus()
  if not T or not T.STEPS then
    return "Active · the guide's data didn't load"
  end
  G.Invalidate()
  local i, why = G.CurrentIndex()
  local done, total = G.Progress()
  local level = G.Level()
  if level < START_LEVEL and done == 0 then
    return ("Active · level %d: the chain starts at %d (%s)"):format(level, START_LEVEL, G.Set().name)
  end
  return ("Active · %d of %d quests done; now: %s (%s)"):format(done, total, G.StepName(T.STEPS[i]), why)
end

function F:ReportDetails()
  G.Invalidate()
  local i, why = G.CurrentIndex()
  local lines = { ("Class %s, side %s, level %d; on step %d (%s), %s"):format(G.Class(), G.Side(), G.Level(), i - 1,
    G.StepName(T.STEPS[i]), why) }
  for k, st in ipairs(G.States()) do
    local step = T.STEPS[k]
    if not step.prep then
      lines[#lines + 1] = ("  %2d %-34s %s%s [%s]"):format(k - 1, G.StepName(step),
        st.inLog and (st.ready and "ready" or "in log") or (st.done and "done" or "-"),
        st.assumed and " (assumed)" or "", table.concat(st.ids, ","))
    end
  end
  return lines
end

ARLE:RegisterModule(F)
