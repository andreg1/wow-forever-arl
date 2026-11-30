-- Ready Warnings: a warning on screen when a spell or item you pick is off
-- cooldown (a Legacy talent like Dedicated Study, Transmute: Arcanite, a
-- trinket, the Salt Shaker...).
--
-- The player builds the list in the panel (drag a spell from the spellbook or
-- an item from the bags onto the slot, type a name / ID / link, or pick from
-- "Suggest": known spells with a cooldown of 2 minutes or more, plus the
-- known profession cooldowns in PRESETS) or with /arl ready add. The list is
-- per character (Settings' "Copy to all characters" spreads it); an entry this
-- character doesn't know is listed as such and never warns.
--
-- Cooldowns come from Blizzard's API only (C_Spell.GetSpellCooldown /
-- GetSpellCooldown, C_Container.GetItemCooldown), read on cooldown events and
-- a 5 s ticker. Profession cooldowns are also read from the trade skill window
-- (GetTradeSkillCooldown) when it's open, and every cooldown seen running is
-- kept as a server-time end in char.ends, so a cooldown the spell API doesn't
-- report (or one from before a relog) still counts.
--
-- When an entry turns ready: a chat line, the Alert preset's sound / raid
-- warning / flash, and a Kit.Card listing what's ready (Dismiss until it's used
-- again, Snooze). All of it waits while in combat, dead, on a taxi, and (by
-- default) in dungeons and raids. Nothing protected is touched: the card holds
-- no secure button.
local ADDON = ...
local ARLE = _G.ARLExtensions
if not ARLE then
  return
end
local Lib = ARLE.Lib
local Items = Lib.Items
local Kit = ARLE.UI.Kit
local Call, SpellName = Lib.Call, Lib.SpellName

local GCD = 1.5               -- seconds; a cooldown this short is the global one
local SUGGEST_MIN_MS = 120000 -- spells with at least this base cooldown are suggested
local ROW_H = 24
local MAX_ENTRIES = 40
local QUESTION_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"

-- Profession cooldowns (not in the spellbook, so "Suggest" names them itself).
local PRESETS = {
  { kind = "spell", id = 17187 }, -- Transmute: Arcanite
  { kind = "spell", id = 18560 }, -- Mooncloth
  { kind = "item", id = 15846 },  -- Salt Shaker
}

local F = {
  id = "ReadyWarnings",
  addon = ADDON,
  title = "Ready Warnings",
  group = "QualityOfLife",
  command = "ready",
  commandHelp = "warnings when the spells and items you pick are off cooldown",
  description = "A warning on your screen when a spell or item you pick is ready to use again: a Legacy talent, "
    .. "a transmute, a trinket. Drag a spell from your spellbook or an item from your bags onto the slot, or type "
    .. "its name.",
  pages = {
    { key = "alert", label = "Sound and raid warning" },
  },
  options = {
    { type = "info", text = function(def) return def:GetStatus() end },
    { key = "card", type = "boolean", label = "Show a reminder on screen while something is ready", default = true },
    { key = "chat", type = "boolean", label = "Chat message when something turns ready", default = true },
    { key = "atLogin", type = "boolean", label = "Also tell me at login what's already ready", default = true,
      cmd = "login" },
    { key = "instances", type = "boolean", label = "Also in dungeons and raids", default = false },
    { key = "snooze", type = "range", label = "Snooze for (minutes)", min = 5, max = 120, step = 5, default = 30 },
    { type = "button", label = "Show a test reminder", desc = "for 20 seconds, so you can move it", nocmd = true,
      run = function(def) def:Test() end },
    ARLE.Options.Preset.ResetPosition(),
    ARLE.Options.Preset.Alert({ page = "alert", header = "When something turns ready" }),
  },
}

local card, placeCard
local paneFrame
local wasReady = {}   -- key -> true once announced this session (false = seen on cooldown)
local dismissed = {}  -- key -> true until it goes on cooldown again
local snoozeUntil, testUntil
local lastShown = {}  -- for /arl report

-------------------------------------------------------------------------------
-- The list
-------------------------------------------------------------------------------

local function List()
  local list = F.db and F.db.list
  if type(list) ~= "table" then
    list = {}
    if F.db then
      F.db.list = list
    end
  end
  return list
end

local function Key(e)
  return e.kind .. ":" .. e.id
end

local function Find(kind, id)
  for i, e in ipairs(List()) do
    if e.kind == kind and e.id == id then
      return i
    end
  end
end

local function SpellIcon(id)
  local icon = C_Spell and C_Spell.GetSpellTexture and Call(C_Spell.GetSpellTexture, id)
  return icon or Call(_G.GetSpellTexture, id)
end

local function NameOf(e)
  if e.kind == "item" then
    local name = Items.GetInfo and Call(Items.GetInfo, e.id)
    return Lib.Str(name) or e.name or Items.Name(e.id)
  end
  return SpellName(e.id) or e.name or ("spell " .. e.id)
end

local function IconOf(e)
  if e.kind == "item" then
    return (Items.GetIcon and Call(Items.GetIcon, e.id)) or QUESTION_ICON
  end
  return SpellIcon(e.id) or QUESTION_ICON
end

-------------------------------------------------------------------------------
-- Reading a cooldown
-------------------------------------------------------------------------------

local function Num(v)
  v = Lib.Plain(v)
  return type(v) == "number" and v or nil
end

local function SpellKnown(id)
  if Call(_G.IsPlayerSpell, id) then
    return true
  end
  if C_SpellBook and C_SpellBook.IsSpellKnown and Call(C_SpellBook.IsSpellKnown, id) then
    return true
  end
  return Call(_G.IsSpellKnown, id) and true or false
end

-- Seconds left from start / duration / enabled; 0 = ready, math.huge =
-- pending (in use: the cooldown starts when its effect ends), nil = unreadable.
local function Remaining(start, duration, enabled)
  if enabled == 0 or enabled == false then
    return math.huge
  end
  start, duration = Num(start), Num(duration)
  if not start or not duration then
    return nil
  end
  if start <= 0 or duration <= GCD then
    return 0
  end
  return math.max(0, start + duration - GetTime())
end

local function SpellRemaining(id)
  if C_Spell and C_Spell.GetSpellCooldown then
    local info = Call(C_Spell.GetSpellCooldown, id)
    if Lib.Readable(info) then
      return Remaining(info.startTime, info.duration, Lib.Plain(info.isEnabled))
    end
  end
  if _G.GetSpellCooldown then
    return Remaining(Call(_G.GetSpellCooldown, id))
  end
end

local function ItemRemaining(id)
  local fn = (C_Container and C_Container.GetItemCooldown) or _G.GetItemCooldown
  if fn then
    return Remaining(Call(fn, id))
  end
end

-- The state of an entry: { known, remaining (0 = ready, math.huge = in use),
-- why (when not known / not owned) }.
local function Read(e)
  local key = Key(e)
  local ends = F.char.ends or {}
  local seen = F.char.seen or {}
  local s = {}
  if e.kind == "item" then
    if Items.Count(e.id) <= 0 then
      s.why = "not in your bags"
      return s
    end
    s.known = true
    s.remaining = ItemRemaining(e.id)
  else
    s.known = SpellKnown(e.id) or seen[key] == true
    if not s.known then
      s.why = "not known on this character"
      return s
    end
    s.remaining = SpellRemaining(e.id)
  end
  local now = Lib.Now()
  if s.remaining and s.remaining > 0 and s.remaining ~= math.huge then
    -- Kept as server time, so a relog or an API that forgets it still knows.
    F.char.ends = F.char.ends or {}
    F.char.ends[key] = now + s.remaining
  elseif ends[key] and ends[key] > now and s.remaining ~= math.huge then
    -- (the spell API says ready, the trade skill window or an earlier read said not)
    s.remaining = ends[key] - now
  elseif ends[key] and ends[key] <= now then
    F.char.ends[key] = nil
  end
  s.remaining = s.remaining or 0
  return s
end

local function StateText(e, s)
  if e.off then
    return "|cff888888off|r"
  elseif not s.known then
    return "|cff888888" .. (s.why or "?") .. "|r"
  elseif s.remaining == math.huge then
    return "|cffffd100in use|r"
  elseif s.remaining <= 0 then
    return "|cff40ff60Ready|r"
  end
  return "|cffcccccc" .. Lib.FormatDuration(s.remaining) .. "|r"
end

-- The trade skill window knows profession cooldowns: kept for every listed spell.
function F:ReadTradeSkills()
  if not (_G.GetNumTradeSkills and _G.GetTradeSkillInfo and _G.GetTradeSkillCooldown) then
    return
  end
  local byName = {}
  for _, e in ipairs(List()) do
    if e.kind == "spell" then
      byName[NameOf(e)] = e
    end
  end
  local now = Lib.Now()
  for i = 1, (Call(_G.GetNumTradeSkills) or 0) do
    local name, kind = Call(_G.GetTradeSkillInfo, i)
    if name and kind ~= "header" then
      local link = _G.GetTradeSkillRecipeLink and Call(_G.GetTradeSkillRecipeLink, i)
      local id = link and tonumber(tostring(link):match("enchant:(%d+)") or tostring(link):match("spell:(%d+)"))
      local index = id and Find("spell", id)
      local e = index and List()[index] or byName[name]
      if e then
        local key = Key(e)
        local cd = Num(Call(_G.GetTradeSkillCooldown, i))
        self.char.ends = self.char.ends or {}
        self.char.seen = self.char.seen or {}
        self.char.seen[key] = true
        self.char.ends[key] = cd and cd > 0 and (now + cd) or nil
        self:Debug("trade skill window: %s %s", name, cd and Lib.FormatDuration(cd) or "ready")
      end
    end
  end
end

-------------------------------------------------------------------------------
-- Adding entries
-------------------------------------------------------------------------------

local function SpellByName(name)
  if C_Spell and C_Spell.GetSpellInfo then
    local info = Call(C_Spell.GetSpellInfo, name)
    if Lib.Readable(info) and Num(info.spellID) then
      return info.spellID
    end
  end
  local id = select(7, Call(_G.GetSpellInfo, name))
  return Num(id)
end

-- What a typed text names: kind, id; or nil and why not.
local function Resolve(text)
  text = Lib.Trim(text or "")
  if text == "" then
    return nil, "type a spell or item name, ID or link"
  end
  local id = text:match("|Hspell:(%d+)") or text:match("|Henchant:(%d+)") or text:match("|Htrade:[^|]-:(%d+)")
  if id then
    return "spell", tonumber(id)
  end
  id = text:match("item:(%d+)")
  if id then
    return "item", tonumber(id)
  end
  local kind, num = text:lower():match("^(%a+)%s+(%d+)$")
  if (kind == "spell" or kind == "item") then
    return kind, tonumber(num)
  end
  num = tonumber(text)
  if num then
    if SpellName(num) and SpellKnown(num) then
      return "spell", num
    elseif Items.GetInfoInstant and Call(Items.GetInfoInstant, num) then
      return "item", num
    elseif SpellName(num) then
      return "spell", num
    end
    return nil, "no spell or item " .. num
  end
  local lower = text:lower()
  for _, p in ipairs(PRESETS) do
    if p.kind == "spell" and (SpellName(p.id) or ""):lower() == lower then
      return "spell", p.id
    end
  end
  id = SpellByName(text)
  if id then
    return "spell", id
  end
  id = Items.GetInfoInstant and Num(Call(Items.GetInfoInstant, text))
  if id then
    return "item", id
  end
  return nil, "\"" .. text .. "\" isn't a spell you know or an item the game has loaded; drag it onto the slot "
    .. "or use its ID or link"
end

function F:Add(kind, id)
  if Find(kind, id) then
    self:Print(NameOf({ kind = kind, id = id }) .. " is already on the list.")
    return false
  end
  local list = List()
  if #list >= MAX_ENTRIES then
    self:Print("the list is full (" .. MAX_ENTRIES .. "): remove one first.")
    return false
  end
  local e = { kind = kind, id = id }
  e.name = NameOf(e)
  list[#list + 1] = e
  self:Print("warns when " .. e.name .. " is ready.")
  wasReady[Key(e)] = true -- (ready right now: no "turned ready" for adding it)
  ARLE:Changed()
  self:Schedule()
  return true
end

function F:AddText(text)
  local kind, id = Resolve(text)
  if not kind then
    self:Print(id)
    return
  end
  self:Add(kind, id)
end

function F:Remove(index)
  local list = List()
  local e = list[index]
  if not e then
    return
  end
  table.remove(list, index)
  wasReady[Key(e)], dismissed[Key(e)] = nil, nil
  self:Print(NameOf(e) .. " removed.")
  ARLE:Changed()
  self:Schedule()
end

-- The spell or item on the cursor.
function F:DropCursor()
  local kind, a, b, c = GetCursorInfo()
  if kind == "item" and Num(a) then
    ClearCursor()
    self:Add("item", a)
  elseif kind == "spell" then
    -- (modern clients give the spell ID 4th; older ones the book slot and bank)
    local id = Num(c)
    if not id and Num(a) then
      local info = C_SpellBook and C_SpellBook.GetSpellBookItemInfo
        and Call(C_SpellBook.GetSpellBookItemInfo, a, Enum and Enum.SpellBookSpellBank
          and Enum.SpellBookSpellBank.Player)
      id = Lib.Readable(info) and Num(info.spellID) or Num(select(2, Call(_G.GetSpellBookItemInfo, a, b)))
    end
    ClearCursor()
    if id then
      self:Add("spell", id)
    else
      self:Print("couldn't read that spell; type its name instead.")
    end
  elseif kind then
    ClearCursor()
    self:Print("only spells and items can be added.")
  else
    self:Print("pick up a spell from your spellbook or an item from your bags, then click the slot.")
  end
end

-- Known spells with a long base cooldown, plus known profession presets.
local function Suggestions()
  local out, seen = {}, {}
  local function add(kind, id)
    local key = kind .. ":" .. id
    if not seen[key] and not Find(kind, id) then
      seen[key] = true
      local e = { kind = kind, id = id }
      out[#out + 1] = { kind = kind, id = id, name = NameOf(e) }
    end
  end
  for _, p in ipairs(PRESETS) do
    if (p.kind == "spell" and SpellKnown(p.id)) or (p.kind == "item" and Items.Count(p.id) > 0) then
      add(p.kind, p.id)
    end
  end
  local SB = C_SpellBook
  local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player
  local baseCD = (C_Spell and C_Spell.GetSpellBaseCooldown) or _G.GetSpellBaseCooldown
  if SB and SB.GetNumSpellBookSkillLines and SB.GetSpellBookSkillLineInfo and SB.GetSpellBookItemInfo and baseCD then
    for line = 1, (Call(SB.GetNumSpellBookSkillLines) or 0) do
      local info = Call(SB.GetSpellBookSkillLineInfo, line)
      if Lib.Readable(info) and not info.offSpecID and info.itemIndexOffset and info.numSpellBookItems then
        for slot = info.itemIndexOffset + 1, info.itemIndexOffset + info.numSpellBookItems do
          local item = Call(SB.GetSpellBookItemInfo, slot, bank)
          local id = Lib.Readable(item) and Num(item.spellID)
          if id and not item.isPassive then
            local ms = Num(Call(baseCD, id))
            if ms and ms >= SUGGEST_MIN_MS then
              add("spell", id)
            end
          end
        end
      end
    end
  end
  table.sort(out, function(x, y)
    return x.name < y.name
  end)
  return out
end

function F:SuggestMenu(owner)
  local list = Suggestions()
  if not (MenuUtil and MenuUtil.CreateContextMenu) then
    if #list == 0 then
      self:Print("no suggestions: nothing with a long cooldown that isn't on the list already.")
    else
      self:Print("suggestions (add with /arl ready add <name>):")
      for _, s in ipairs(list) do
        print("   " .. s.name)
      end
    end
    return
  end
  MenuUtil.CreateContextMenu(owner, function(_, root)
    if #list == 0 then
      root:CreateTitle("Nothing with a long cooldown left to add")
      return
    end
    root:CreateTitle("Spells and items with a long cooldown")
    for _, s in ipairs(list) do
      root:CreateButton(s.name, function()
        ARLE.Debug.Call(F, F.Add, F, s.kind, s.id)
      end)
    end
  end)
end

-------------------------------------------------------------------------------
-- The reminder card
-------------------------------------------------------------------------------

local function HideCard()
  if card then
    card:Hide()
  end
end

local function BuildCard()
  card = Kit.Card(F, { icon = true, move = { y = 160 } })
  placeCard = card.place
  card:AddButton("Dismiss", 52, function()
    for key in pairs(card.keys or {}) do
      dismissed[key] = true
    end
    testUntil = nil
    HideCard()
  end)
  card:AddButton("Snooze", 52, function()
    snoozeUntil = GetTime() + (F.db.snooze or 30) * 60
    testUntil = nil
    HideCard()
  end)
  Kit.Tip(card.buttons[1], "Dismiss", "Hides it until these are used and ready again.")
  F:Script(card.buttons[2], "OnEnter", function(b)
    Kit.SimpleTooltip(b, "Snooze", "Hides it for " .. (F.db.snooze or 30) .. " minutes.")
  end)
  F:Script(card.buttons[2], "OnLeave", GameTooltip_Hide)
end

local function ShowCard(ready)
  if not card then
    BuildCard()
  end
  local first = ready[1]
  card.keys = {}
  local others = {}
  for i, r in ipairs(ready) do
    card.keys[r.key] = true
    if i > 1 then
      others[#others + 1] = r.name
    end
  end
  card.icon:SetTexture(first.icon)
  card:SetLines(first.text or (first.name .. " is ready"),
    #others > 0 and ("Also ready: " .. table.concat(others, ", ")) or nil,
    first.kind == "item" and "Use it from your bags." or nil)
  card:Show()
end

function F:OnResetPosition()
  if placeCard then
    placeCard()
  end
end

-------------------------------------------------------------------------------
-- Evaluation
-------------------------------------------------------------------------------

local function Blocked()
  if UnitAffectingCombat("player") or (InCombatLockdown and InCombatLockdown()) then
    return "in combat"
  elseif UnitIsDeadOrGhost("player") then
    return "dead"
  elseif UnitOnTaxi and UnitOnTaxi("player") then
    return "on a flight"
  end
  if not F.db.instances then
    local inInstance, kind = IsInInstance()
    if inInstance and (kind == "party" or kind == "raid") then
      return "in a dungeon or raid"
    end
  end
end

local firstPass = true

function F:Evaluate()
  if testUntil then
    if GetTime() < testUntil then
      return
    end
    testUntil = nil
  end
  local blocked = Blocked()
  local ready, fresh = {}, {}
  for _, e in ipairs(List()) do
    local key = Key(e)
    local s = Read(e)
    if e.off or not s.known or s.remaining > 0 then
      if s.known and s.remaining > 0 then
        wasReady[key] = false
        dismissed[key] = nil
      end
    else
      local r = { key = key, kind = e.kind, name = NameOf(e), icon = IconOf(e) }
      if not dismissed[key] then
        ready[#ready + 1] = r
      end
      -- (announced once it turns ready; while blocked, it waits)
      if not wasReady[key] and not blocked then
        if wasReady[key] == false or not firstPass or self.db.atLogin then
          fresh[#fresh + 1] = r
        end
        wasReady[key] = true
      end
    end
  end
  if not blocked then
    firstPass = false
  end
  if #fresh > 0 then
    local names = {}
    for _, r in ipairs(fresh) do
      names[#names + 1] = r.name
    end
    local text = table.concat(names, ", ") .. (#fresh == 1 and " is" or " are") .. " ready"
    self:Debug("turned ready: %s", text)
    if self.db.chat then
      self:Print(text .. ".")
    end
    ARLE.UI.Alert:Nag(self, text:upper())
    snoozeUntil = nil
  end
  lastShown = ready
  if blocked or #ready == 0 or not self.db.card or (snoozeUntil and GetTime() < snoozeUntil) then
    if blocked and #ready > 0 then
      self:Debug("%d ready, reminder waits: %s", #ready, blocked)
    end
    HideCard()
  else
    ShowCard(ready)
  end
  if paneFrame and paneFrame:IsVisible() then
    self:RefreshPane(paneFrame)
  end
end

function F:Schedule()
  self:Debounce("eval", 0.3, self.Evaluate)
end

function F:Test()
  testUntil = GetTime() + 20
  ShowCard({ { key = "test", kind = "spell", text = "Test: drag this reminder to move it. It closes in 20 seconds.",
    icon = SpellIcon(17187) or QUESTION_ICON } })
end

-------------------------------------------------------------------------------
-- The pane in /arl: the slot, the box, Suggest, and the list
-------------------------------------------------------------------------------

local function Row(pane, i)
  local row = pane.rows[i]
  if row then
    return row
  end
  row = CreateFrame("Frame", nil, pane.child)
  row:SetHeight(ROW_H)
  row.icon = Kit.Icon(row, 20)
  row.icon:SetPoint("LEFT", 2, 0)
  F:Script(row.icon, "OnEnter", function(btn)
    local e = row.entry
    if not e then
      return
    end
    GameTooltip:SetOwner(btn, "ANCHOR_RIGHT")
    if e.kind == "item" then
      GameTooltip:SetItemByID(e.id)
    elseif GameTooltip.SetSpellByID then
      GameTooltip:SetSpellByID(e.id)
    end
    GameTooltip:Show()
  end)
  F:Script(row.icon, "OnLeave", GameTooltip_Hide)
  row.remove = Kit.SmallButton(row, "x", 18)
  row.remove:SetPoint("RIGHT", -2, 0)
  F:Script(row.remove, "OnClick", function()
    if ARLE:Allowed() then
      F:Remove(row.index)
    end
  end)
  Kit.Tip(row.remove, "Remove", "Takes it off the list.")
  row.toggle = Kit.SmallButton(row, "On", 36)
  row.toggle:SetPoint("RIGHT", row.remove, "LEFT", -4, 0)
  F:Script(row.toggle, "OnClick", function()
    local e = row.entry
    if e and ARLE:Allowed() then
      e.off = not e.off or nil
      if e.off then
        wasReady[Key(e)] = nil
      else
        wasReady[Key(e)] = true -- (turning it on isn't "turned ready")
      end
      ARLE:Changed()
      F:Schedule()
    end
  end)
  Kit.Tip(row.toggle, "On / Off", "Off keeps it on the list without warning.")
  row.state = Kit.Text(row, "GameFontHighlightSmall")
  row.state:SetPoint("RIGHT", row.toggle, "LEFT", -8, 0)
  row.state:SetJustifyH("RIGHT")
  row.text = Kit.Text(row, "GameFontHighlightSmall")
  row.text:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
  row.text:SetPoint("RIGHT", row.state, "LEFT", -6, 0)
  row.text:SetWordWrap(false)
  pane.rows[i] = row
  return row
end

function F:CreatePane(pane)
  paneFrame = pane
  pane.rows = {}

  local slot = CreateFrame("Button", nil, pane)
  slot:SetSize(37, 37)
  slot:SetPoint("TOPLEFT", 0, -2)
  slot:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  local bg = slot:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetTexture("Interface\\PaperDoll\\UI-Backpack-EmptySlot")
  local plus = Kit.Text(slot, "GameFontNormalLarge", "ARTWORK")
  plus:SetPoint("CENTER")
  plus:SetText("+")
  local hl = slot:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 1, 1, 0.15)
  self:Script(slot, "OnClick", function()
    if ARLE:Allowed() then
      self:DropCursor()
    end
  end)
  self:Script(slot, "OnReceiveDrag", function()
    if ARLE:Allowed() then
      self:DropCursor()
    end
  end)
  Kit.Tip(slot, "Add a spell or item", "Pick up a spell in your spellbook (a Legacy talent too) or an item in "
    .. "your bags, then click here or drop it here.")

  local box = Kit.EditBox(pane, 200)
  box:SetPoint("TOPLEFT", slot, "TOPRIGHT", 12, -1)
  local placeholder = Kit.Text(box, "GameFontDisableSmall", "OVERLAY")
  placeholder:SetPoint("LEFT", 2, 0)
  placeholder:SetText("or type a name, ID or link")
  local function Placeholder()
    placeholder:SetShown(not box:HasFocus() and (box:GetText() or "") == "")
  end
  self:Script(box, "OnEditFocusGained", Placeholder)
  self:Script(box, "OnEditFocusLost", Placeholder)
  self:Script(box, "OnTextChanged", Placeholder)
  self:Script(box, "OnEscapePressed", function()
    box:SetText("")
    box:ClearFocus()
  end)
  self:Script(box, "OnEnterPressed", function()
    local text = box:GetText()
    box:SetText("")
    box:ClearFocus()
    if ARLE:Allowed() and Lib.Trim(text) ~= "" then
      self:AddText(text)
    end
  end)
  Kit.Tip(box, "Add by name", "A spell you know (\"Transmute: Arcanite\"), an item's name or ID, or "
    .. "\"spell 12345\" / \"item 12345\". Press Enter.")

  local suggest = Kit.Button(pane, "Suggest", 80)
  suggest:SetPoint("LEFT", box, "RIGHT", 8, 0)
  self:Script(suggest, "OnClick", function(btn)
    if ARLE:Allowed() then
      self:SuggestMenu(btn)
    end
  end)
  Kit.Tip(suggest, "Suggest", "Your spells with a cooldown of 2 minutes or more, and the profession cooldowns "
    .. "you know.")

  pane.hint = Kit.Text(pane, "GameFontDisableSmall")
  pane.hint:SetPoint("TOPLEFT", box, "BOTTOMLEFT", -4, -4)
  pane.hint:SetPoint("RIGHT", pane, "RIGHT", -4, 0)
  pane.hint:SetText("Profession cooldowns show once you've opened that profession's window.")

  local head = Kit.Text(pane, "GameFontNormalSmall")
  head:SetPoint("TOPLEFT", 0, -50)
  head:SetText("Warn me when these are ready")

  pane.scroll, pane.child = Kit.Scroll(pane)
  pane.scroll:SetPoint("TOPLEFT", 0, -66)
  pane.scroll:SetPoint("BOTTOMRIGHT", -24, 0)
  self:Script(pane.scroll, "OnSizeChanged", function(_, width)
    if width and width > 0 then
      pane.child:SetWidth(width)
    end
  end)
end

function F:RefreshPane(pane)
  local width = pane.scroll:GetWidth()
  pane.child:SetWidth(width and width > 0 and width or 300)
  local list = List()
  for i, e in ipairs(list) do
    local row = Row(pane, i)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    row:SetPoint("RIGHT", pane.child, "RIGHT")
    row.index, row.entry = i, e
    row.icon:Show()
    row.toggle:Show()
    row.remove:Show()
    row.icon.icon:SetTexture(IconOf(e))
    row.icon.icon:SetDesaturated(e.off and true or false)
    local name = NameOf(e)
    row.text:SetText(e.off and ("|cff888888" .. name .. "|r") or name)
    row.state:SetText(StateText(e, Read(e)))
    row.toggle:SetText(e.off and "Off" or "On")
    row:Show()
  end
  local count = #list
  if count == 0 then
    local row = Row(pane, 1)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", 0, 0)
    row:SetPoint("RIGHT", pane.child, "RIGHT")
    row.entry = nil
    row.icon:Hide()
    row.toggle:Hide()
    row.remove:Hide()
    row.state:SetText("")
    row.text:SetText("|cff888888Nothing yet. Drag a spell or item onto the slot, or try Suggest.|r")
    row:Show()
    count = 1
  end
  for i = count + 1, #pane.rows do
    pane.rows[i]:Hide()
  end
  pane.child:SetHeight(math.max(1, count * ROW_H))
end

-------------------------------------------------------------------------------
-- Lifecycle
-------------------------------------------------------------------------------

function F:OnEnable()
  wasReady, dismissed, snoozeUntil, testUntil, firstPass = {}, {}, nil, nil, true
  for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "SPELL_UPDATE_COOLDOWN", "BAG_UPDATE_COOLDOWN", "BAG_UPDATE_DELAYED",
    "SPELLS_CHANGED", "PLAYER_REGEN_ENABLED", "PLAYER_ALIVE", "PLAYER_UNGHOST", "ZONE_CHANGED_NEW_AREA" }) do
    self:On(e, self.Schedule)
  end
  self:On("PLAYER_REGEN_DISABLED", HideCard)
  self:On("PLAYER_DEAD", HideCard)
  local function Trade()
    self:ReadTradeSkills()
    self:Schedule()
  end
  self:On("TRADE_SKILL_SHOW", Trade)
  self:On("TRADE_SKILL_UPDATE", Trade)
  self:OnUnit("UNIT_SPELLCAST_SUCCEEDED", "player", function(_, _, _, _, spellID)
    if Num(spellID) and Find("spell", spellID) then
      self.char.seen = self.char.seen or {}
      self.char.seen["spell:" .. spellID] = true
      self:After(1, self.Evaluate) -- (the cooldown starts a moment after the cast)
    end
  end)
  -- Cooldowns end without an event; taxi and dying are caught here too.
  self:Ticker(5, self.Evaluate)
  self:Schedule()
end

function F:OnDisable()
  HideCard()
  snoozeUntil, testUntil = nil, nil
end

function F:OnOptionChanged()
  self:Schedule()
end

function F:GetStatus()
  local list = List()
  if #list == 0 then
    return "Active · nothing on the list yet"
  end
  local ready, next, nextName = 0, nil, nil
  for _, e in ipairs(list) do
    if not e.off then
      local s = Read(e)
      if s.known and s.remaining <= 0 then
        ready = ready + 1
      elseif s.known and s.remaining ~= math.huge and (not next or s.remaining < next) then
        next, nextName = s.remaining, NameOf(e)
      end
    end
  end
  local text = "Active · " .. ready .. " of " .. #list .. " ready"
  if next then
    text = text .. " · next: " .. nextName .. " in " .. Lib.FormatDuration(next)
  end
  return text
end

function F:ReportDetails()
  local lines = {}
  for i, e in ipairs(List()) do
    local s = Read(e)
    lines[#lines + 1] = string.format("%d. %s %d %s: %s", i, e.kind, e.id, NameOf(e),
      (StateText(e, s):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")))
  end
  lines[#lines + 1] = "blocked: " .. tostring(Blocked() or "no") .. ", on the card: " .. #lastShown
    .. (snoozeUntil and snoozeUntil > GetTime() and ", snoozed" or "")
  return lines
end

local function PrintList(self)
  local list = List()
  if #list == 0 then
    self:Print("nothing on the list. /arl ready add <spell or item>")
    return
  end
  self:Print("warnings:")
  for i, e in ipairs(list) do
    print("   " .. i .. ". " .. NameOf(e) .. "  " .. StateText(e, Read(e)))
  end
end

F.commands = {
  { name = "list", help = "what's on the list and when each is ready", run = PrintList },
  { name = "add", args = "<spell or item>", help = "adds a spell you know or an item (name, ID or link)",
    run = function(self, _, raw)
      self:AddText(raw)
    end },
  { name = "remove", args = "<n>", help = "takes entry n (from list) off", run = function(self, tail)
    local n = tonumber(tail)
    if not n or not List()[n] then
      self:Print("which one? /arl ready list numbers them.")
      return
    end
    self:Remove(n)
  end },
  { name = "suggest", help = "your spells with long cooldowns that aren't on the list", run = function(self)
    local list = Suggestions()
    if #list == 0 then
      self:Print("nothing with a long cooldown left to add.")
      return
    end
    self:Print("suggestions (add with /arl ready add <name>):")
    for _, s in ipairs(list) do
      print("   " .. s.name)
    end
  end },
  { name = "test", help = "shows the reminder for 20 seconds so you can move it", run = function(self) self:Test() end },
}

ARLE:RegisterModule(F)
