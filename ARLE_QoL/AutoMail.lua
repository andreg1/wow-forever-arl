-- Auto Mail: sends chosen bag items to chosen characters at a mailbox.
--
-- Our own code, against Blizzard's mail API only (no other addon needed).
-- Settings are account-wide (shared.mailSettings, through the options'
-- get/set): every character uses the same rules. The on/off switch stays per
-- character (the host's). A rule naming the character you're on is skipped
-- on that character, so one list can say "everything goes to the bank alt"
-- and the bank alt keeps its own. A rule is "<item> = <character>" where <item>
-- is an item ID, an exact item name, or a name with * wildcards ("* Cloth").
--
-- Names: Forever's mail needs "First Surname" (EllesmereUI's mail alts note
-- this too). Every character that runs Auto Mail records its full name in
-- shared.alts; with EllesmereUI, its character roster (EllesmereUI.Chars(),
-- read through ARLE.Bridge.EUI.Characters) adds every character played since.
-- Those fill the pane's "Send to" dropdown, and let a typed rule name just the
-- first name of one of them.
--
-- The pane (panePage "rules"): pick a character, then pick up an item in the
-- bags and click (or drop it on) the slot: an "<itemID> = <name>" rule. Each
-- rule's row changes its character from a menu, or removes it. Name and
-- wildcard rules ("* Cloth") are still typed with /arl mail add.
--
-- Sending: on MAIL_SHOW (auto, Shift skips) or the window's Send button, the
-- bags are scanned; per recipient, up to ATTACHMENTS_MAX_SEND stacks go into
-- one mail (PickupContainerItem + ClickSendMailItemButton, SendMail), and the
-- next mail only after MAIL_SEND_SUCCESS. MAIL_FAILED, a mail error or a
-- timeout stops that recipient and clears what we attached. Never mailed:
-- soulbound items, items Item Lock protects (its padlocks and gear sets),
-- items the cursor holds. If the Send Mail tab already holds attachments the
-- player put there, nothing is touched. Nothing protected is called, and the
-- mail tabs are never switched (clicking a tab runs Blizzard code that its
-- send path reads later; EllesmereUI's mail alts note avoids it too).
--
-- Materials (0.37.0, setting `materials`): what Ready Warnings says the
-- player's other characters need for a craft that's off cooldown (its
-- F:Needs) goes to them first, one craft's worth each, from anything in the
-- bags; what this character's own ready crafts need (F:Keep) is held back from
-- the rules. A mail takes whole stacks, so a run first splits those amounts
-- off into free slots of normal bags, one at a time (Prepare), and plans again
-- after each; a share that can't be split off isn't sent, and its stack stays.
-- While the mailbox is open and nothing came into the bags for MATS_QUIET
-- seconds, a run with only the materials starts by itself (the player taking
-- bought materials out of the mail); the rules run on opening or with Send.
--
-- From EllesmereUI's bags (when installed): Shift+Right-click a bag item opens
-- a menu of your characters (the one it goes to ticked), "Don't mail it" and
-- the settings (bagClickWith: Shift+Right, Ctrl+Shift+Right or off; Alt+Right
-- is Item Lock's, Ctrl+Right ItemTree's, Alt+Left Auctionator's sell
-- shortcut, Shift+Left the chat link, Ctrl+Left the dressing room); an envelope marks items a rule sends; the item's tooltip says
-- to whom. Through EUI_Bags.RegisterItemOverlayIcon (its public API for other
-- addons, EllesmereUIBags/EUI_Bags_Slots.lua): the painter keeps each slot's
-- bag / slot / item in a weak table and hooks the slot's OnEnter / OnLeave
-- (F:HookScript) to know the hovered one; the click is GLOBAL_MOUSE_UP, the
-- way Item Lock reads its Alt+Right-click. Nothing is written on EUI's frames
-- (the envelope is a texture on btn._textOverlay, as EUI's note asks). The
-- tooltip line is a TooltipDataProcessor post-call (Item).
local ADDON = ...
local ARLE = _G.ARLExtensions
if not ARLE then
  return
end
local Lib = ARLE.Lib
local Items = Lib.Items
local Kit = ARLE.UI.Kit

local MAX_ATTACH = 12      -- stacks per mail when the client has no ATTACHMENTS_MAX_SEND
local SEND_GAP = 0.6       -- seconds between one mail's success and the next
local SEND_TIMEOUT = 15    -- seconds to wait for the server's answer
local AUTO_DELAY = 0.4     -- seconds after the mailbox opens before an auto run
local ALT_DAYS = 120       -- a character's name is forgotten after this many days unseen
local SUBJECT_MAX = 60
local MATS_QUIET = 1.5     -- seconds without a bag change before the materials are sent
local SPLIT_POLL = 0.2     -- seconds between looks at a stack being split off
local SPLIT_TIMEOUT = 4    -- seconds for it to settle
local MAX_SPLITS = 40      -- per run
local QUESTION_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"
local SETTINGS_KEY = "mailSettings" -- self.shared key (in SHARED_ONLY)
local DEFAULTS = { rules = {}, auto = true, chat = true, materials = true, bagClickWith = "SHIFT-RIGHT", bagIcon = true }
local BAG_CLICKS = {
  { value = "SHIFT-RIGHT", label = "Shift+Right-click" },
  { value = "CTRL-SHIFT-RIGHT", label = "Ctrl+Shift+Right-click" },
  { value = "OFF", label = "Off" },
}
local ENVELOPE = "Interface\\Minimap\\Tracking\\Mailbox"

-- The account-wide settings table.
local function Store(def)
  local shared = def and def.shared
  if type(shared) ~= "table" then
    return {}
  end
  local t = shared[SETTINGS_KEY]
  if type(t) ~= "table" then
    t = {}
    shared[SETTINGS_KEY] = t
  end
  return t
end

-- An option whose value lives in the account-wide table.
local function Account(opt)
  opt.default = DEFAULTS[opt.key]
  opt.get = function(def)
    local v = Store(def)[opt.key]
    if v == nil then
      return DEFAULTS[opt.key]
    end
    return v
  end
  opt.set = function(value, def)
    Store(def)[opt.key] = value
  end
  return opt
end

local F = {
  id = "AutoMail",
  addon = ADDON,
  title = "Auto Mail",
  group = "QualityOfLife",
  command = "mail",
  commandHelp = "mails chosen items to chosen characters at a mailbox",
  description = "Sends the items you pick to the characters you pick as soon as you open a mailbox "
    .. "(hold Shift to skip), or with Send in the window beside the mailbox. Soulbound and locked items stay. "
    .. "With Ready Warnings on, characters whose craft is ready get its materials first. "
    .. "The same on all your characters; nothing is mailed to the one you're on.",
  pages = {
    { key = "rules", label = "What goes where",
      notes = "Pick a character, then pick up an item in your bags and click the slot." },
    { key = "send", label = "Sending" },
  },
  panePage = "rules",
  options = {
    { type = "info", text = function(def) return def:GetStatus() end, page = "send" },
    Account({ key = "auto", type = "boolean", label = "Send as soon as I open a mailbox", page = "send" }),
    Account({ key = "materials", type = "boolean", page = "send",
      label = "Send materials to characters whose cooldown is ready (Ready Warnings)" }),
    Account({ key = "chat", type = "boolean", label = "Say in chat what was sent", page = "send" }),
    Account({ key = "bagClickWith", type = "select", page = "rules", values = BAG_CLICKS,
      label = "Click a bag item to pick who gets it (EllesmereUI bags)" }),
    Account({ key = "bagIcon", type = "boolean", page = "rules",
      label = "Envelope on bag items that get mailed (EllesmereUI bags)" }),
    { type = "info", text = "These settings are the same on all your characters.", page = "send" },
  },
}

local mailOpen = false
local plan = {}         -- { { to = "First Surname", stacks = { { bag, slot, itemID, count } } } }
local run = nil         -- { only = materials only, noSplit, splits = count, split = being split off, queue = plan, i = recipient index, pending = { to, slots, at }, sent = {} }
local runGen = 0        -- bumped to drop the timers of a finished or stopped run
local skipVisit = false -- no run by itself until the mailbox is opened again (Shift, Stop, a failed run)
local failedTo = {}     -- [lower name] = true: a mail to them failed during this visit
local bagsGen = 0       -- bumped on every bag change at the mailbox
local card
local lastRun = {}      -- lines for /arl report
local MAIL_ERRORS = {}

-- An account-wide setting.
local function Get(key)
  local v = Store(F)[key]
  if v == nil then
    return DEFAULTS[key]
  end
  return v
end

local function MaxAttach()
  return tonumber(_G.ATTACHMENTS_MAX_SEND) or MAX_ATTACH
end

local function Log(fmt, ...)
  local line = string.format(fmt, ...)
  lastRun[#lastRun + 1] = date("%H:%M:%S ") .. line
  if #lastRun > 40 then
    table.remove(lastRun, 1)
  end
  F:Debug("%s", line)
end

-------------------------------------------------------------------------------
-- Names
-------------------------------------------------------------------------------

local function Alts()
  local t = F.shared.alts
  if type(t) ~= "table" then
    t = {}
    F.shared.alts = t
  end
  return t
end

local function NoteMe()
  local me = ARLE:MyName()
  if type(me) == "string" and me:find(" ") then
    local _, class = UnitClass("player")
    Alts()[me] = { class = class, seen = time() }
  end
  local cutoff = time() - ALT_DAYS * 86400
  for name, info in pairs(Alts()) do
    if type(info) ~= "table" or (tonumber(info.seen) or 0) < cutoff then
      Alts()[name] = nil
    end
  end
end

-- The character you're on: by full name, or by first name when the rule
-- gave no surname.
local function IsMe(name)
  name = Lib.Trim(name):lower()
  local me = (ARLE:MyName() or ""):lower()
  if name == me then
    return true
  end
  return not name:find(" ") and name == (me:match("^(%S+)") or "")
end

-- Your characters with full names (Auto Mail's record + EllesmereUI's roster),
-- the one you're on left out: { [lower name] = { name, class } }.
local function KnownCharacters()
  local out = {}
  for name, info in pairs(Alts()) do
    if type(name) == "string" and name:find(" ") then
      out[name:lower()] = { name = name, class = type(info) == "table" and info.class or nil }
    end
  end
  for _, c in ipairs(ARLE.Bridge.EUI.Characters()) do
    if c.name:find(" ") and not out[c.name:lower()] then
      out[c.name:lower()] = { name = c.name, class = c.class }
    end
  end
  for key, c in pairs(out) do
    if IsMe(c.name) then
      out[key] = nil
    end
  end
  return out
end

-- The full name mail needs: as typed when it has a surname, else the one
-- known character whose first name it is.
local function Resolve(name)
  name = Lib.Trim(name)
  if name == "" or name:find(" ") then
    return name, true
  end
  local want, found = name:lower(), nil
  local me = ARLE:MyName()
  local all = KnownCharacters()
  if type(me) == "string" then
    all[me:lower()] = { name = me }
  end
  for _, c in pairs(all) do
    if (c.name:match("^(%S+)") or ""):lower() == want then
      if found then
        return name, false -- two characters share that first name
      end
      found = c.name
    end
  end
  if found then
    return found, true
  end
  return name, false
end

-------------------------------------------------------------------------------
-- Rules
-------------------------------------------------------------------------------

local function Pattern(text)
  local escaped = text:lower():gsub("[%^%$%(%)%%%.%[%]%+%-%?]", "%%%0")
  return "^" .. escaped:gsub("%*", ".*") .. "$"
end

-- "<item> = <character>" (also "->" or " to ") -> rule, or nil + why.
local function ParseRule(text)
  text = Lib.Trim(text)
  local item, to = text:match("^(.-)%s*=%s*(.+)$")
  if not item then
    item, to = text:match("^(.-)%s*%->%s*(.+)$")
  end
  if not item then
    item, to = text:match("^(.-)%s+[Tt][Oo]%s+(.+)$")
  end
  item, to = Lib.Trim(item), Lib.Trim(to)
  if item == "" or to == "" then
    return nil, "write it as item = character"
  end
  local rule = { text = text, typed = to, itemText = item }
  rule.to, rule.known = Resolve(to)
  local id = Items.IDFromLink(item) or tonumber(item:match("^item:(%d+)$") or item:match("^#?(%d+)$") or "")
  if id then
    rule.id = id
  elseif item:find("%*") then
    rule.pattern = Pattern(item)
    rule.label = item
  else
    rule.name = (item:match("%[(.-)%]") or item):lower()
    rule.label = item:match("%[(.-)%]") or item
  end
  return rule
end

local function Rules()
  local list = {}
  for _, text in ipairs(Get("rules") or {}) do
    local rule = ParseRule(text)
    if rule then
      list[#list + 1] = rule
    end
  end
  return list
end

local rulesGen = 0 -- bumped on every change, so the bags' cached rules follow

-- Saves the rule texts (account-wide) and redraws.
local function SetRules(list)
  Store(F).rules = list
  rulesGen = rulesGen + 1
  if F.OnOptionChanged then
    F:OnOptionChanged("rules")
  end
  ARLE:Changed()
end

-- Adds "<itemID> = <name>", replacing an earlier rule for that same item.
local function SetItemRule(itemID, name)
  local list = {}
  for _, text in ipairs(Get("rules") or {}) do
    local rule = ParseRule(text)
    if not (rule and rule.id == itemID) then
      list[#list + 1] = text
    end
  end
  list[#list + 1] = itemID .. " = " .. name
  SetRules(list)
end

local function Matches(rule, itemID, name)
  if rule.id then
    return rule.id == itemID
  end
  if not name then
    return false
  end
  name = name:lower()
  if rule.pattern then
    return name:match(rule.pattern) ~= nil
  end
  return rule.name == name
end

function F:FormatRule(text)
  local rule, why = ParseRule(text)
  if not rule then
    return "|cffff6060" .. tostring(text) .. "|r  |cff888888(" .. why .. ")|r"
  end
  local item = rule.id and Items.Link(rule.id) or ("|cffffffff" .. rule.label .. "|r")
  local to = rule.to
  if IsMe(to) then
    to = to .. " |cff888888(this character: skipped here)|r"
  elseif not rule.known then
    to = to .. " |cffffd100(add the surname: mail needs \"First Surname\")|r"
  end
  return item .. "  |cff888888->|r  " .. to
end

-------------------------------------------------------------------------------
-- Bags
-------------------------------------------------------------------------------

local function Protected(itemID)
  local lock = ARLE.modules and ARLE.modules.ItemLock
  return lock and lock.IsProtected and lock:IsProtected(itemID) or false
end

local function SlotInfo(bag, slot)
  local info = Lib.Call(C_Container.GetContainerItemInfo, bag, slot)
  if not Lib.Readable(info) then
    return nil
  end
  return info
end

-- Who gets which part of one item's stacks. Pure: no game calls.
--   stacks  { { bag, slot, count }, ... }
--   needs   { { to, n }, ... } in order: each gets its n or nothing
--   keep    how many stay here
--   ruleTo  who the rules send the rest to, or nil (the rest stays)
--   noSplit don't plan splits: a share that needs one isn't sent, and the stack it would come from stays whole
-- Returns sends { { stack, to, count, mat } } (whole stacks; mat = covers a need), and splits
-- { { stack, count, to } } to make first (to nil = the part that stays).
local function Allocate(stacks, needs, keep, ruleTo, noSplit)
  local free, avail = {}, 0
  for i, s in ipairs(stacks) do
    free[i] = { s = s, left = s.count }
    avail = avail + s.count
  end
  keep = math.min(keep or 0, avail)
  avail = avail - keep
  local pieces, sends, splits = {}, {}, {}
  if keep > 0 and ruleTo then
    pieces[1] = { n = keep }
  end
  local rest = false -- the rules' character has a need itself: the rest covers it
  for _, need in ipairs(needs) do
    if need.n <= avail then
      avail = avail - need.n
      if ruleTo and need.to:lower() == ruleTo:lower() then
        rest = true
      else
        pieces[#pieces + 1] = { n = need.n, to = need.to }
      end
    end
  end
  local function Take(f, piece)
    f.used = true
    if piece.to then
      sends[#sends + 1] = { stack = f.s, to = piece.to, count = f.s.count, mat = true }
    end
    piece.n = piece.n - f.s.count
  end
  -- Stacks of just the right size first, for every piece.
  for _, piece in ipairs(pieces) do
    for _, f in ipairs(free) do
      if not f.used and f.left == piece.n then
        Take(f, piece)
        break
      end
    end
  end
  for _, piece in ipairs(pieces) do
    while piece.n > 0 do
      local fits, bigger
      for _, f in ipairs(free) do
        if not f.used and f.left > 0 then
          if f.left == f.s.count and f.left <= piece.n and (not fits or f.left > fits.left) then
            fits = f
          elseif f.left > piece.n and (not bigger or f.left < bigger.left) then
            bigger = f
          end
        end
      end
      if fits then
        Take(fits, piece)
      elseif bigger then
        if noSplit then
          bigger.used = true
        else
          splits[#splits + 1] = { stack = bigger.s, count = piece.n, to = piece.to }
          bigger.left = bigger.left - piece.n
        end
        piece.n = 0
      else
        break -- (only parts of stacks already split from are left: planned again after those splits)
      end
    end
  end
  if ruleTo then
    for _, f in ipairs(free) do
      if not f.used and f.left > 0 then
        sends[#sends + 1] = { stack = f.s, to = ruleTo, count = f.left, mat = rest }
      end
    end
  end
  return sends, splits
end

-- Ready Warnings, while it's on and the setting is.
local function Supplies()
  local rw = ARLE.modules and ARLE.modules.ReadyWarnings
  return Get("materials") and rw and rw._active and rw.Needs and rw or nil
end

-- Builds the plan from the bags: the materials of ready crafts first, then recipients in rule order, each with its
-- stacks { bag, slot, itemID, count, mat, why }. plan.splits = what has to be split off before it can go.
-- only: just the materials.
local function BuildPlan(only, noSplit)
  plan = { splits = {} }
  if not (C_Container and C_Container.GetContainerNumSlots) then
    return plan
  end
  local rules, rw = Rules(), Supplies()
  local needs, keep = rw and rw:Needs() or {}, rw and rw:Keep() or {}
  if #rules == 0 and #needs == 0 then
    return plan
  end
  local byItem, order = {}, {}
  for bag = 0, Items.LastBag() do -- the reagent bag too
    for slot = 1, Lib.Call(C_Container.GetContainerNumSlots, bag) or 0 do
      local info = SlotInfo(bag, slot)
      local itemID = info and Lib.Plain(info.itemID)
      if itemID and not info.isBound and not info.isLocked and not Protected(itemID) then
        if not byItem[itemID] then
          byItem[itemID] = {}
          order[#order + 1] = itemID
        end
        table.insert(byItem[itemID], { bag = bag, slot = slot, itemID = itemID,
          count = Lib.Plain(info.stackCount) or 1 })
      end
    end
  end
  local byName = {}
  local function Add(to, s)
    local key = to:lower()
    local entry = byName[key]
    if not entry then
      entry = { to = to, stacks = {} }
      byName[key] = entry
      plan[#plan + 1] = entry
    end
    entry.stacks[#entry.stacks + 1] = s
  end
  local rest = {} -- the rules' part, after the materials
  for _, itemID in ipairs(order) do
    local ruleTo
    local name = Items.GetInfo(itemID)
    for _, rule in ipairs(rules) do
      if Matches(rule, itemID, name) then
        ruleTo = not IsMe(rule.to) and rule.to or nil
        break -- the first rule that matches decides
      end
    end
    local wanted, why, ruleNeeds = {}, {}, false
    for _, need in ipairs(needs) do
      if need.items[itemID] and not (only and failedTo[need.to:lower()]) then
        wanted[#wanted + 1] = { to = need.to, n = need.items[itemID] }
        why[need.to:lower()] = need.why[itemID]
        ruleNeeds = ruleNeeds or (ruleTo and need.to:lower() == ruleTo:lower())
      end
    end
    if only and not ruleNeeds then
      ruleTo = nil
    end
    if #wanted > 0 or ruleTo then
      local sends, splits = Allocate(byItem[itemID], wanted, keep[itemID], ruleTo, noSplit)
      for _, send in ipairs(sends) do
        local s = send.stack
        if send.mat or not only then
          local out = { bag = s.bag, slot = s.slot, itemID = itemID, count = send.count, mat = send.mat,
            why = send.mat and why[send.to:lower()] or nil }
          if send.mat then
            Add(send.to, out)
          else
            rest[#rest + 1] = { to = send.to, s = out }
          end
        end
      end
      for _, split in ipairs(splits) do
        -- (shown in the window as part of its character's share; the run splits it off before mailing anything)
        plan.splits[#plan.splits + 1] = { bag = split.stack.bag, slot = split.stack.slot, itemID = itemID,
          count = split.count }
        if split.to then
          Add(split.to, { bag = split.stack.bag, slot = split.stack.slot, itemID = itemID, count = split.count,
            mat = true, why = why[split.to:lower()] })
        end
      end
    end
  end
  for _, r in ipairs(rest) do
    Add(r.to, r.s)
  end
  return plan
end

local function PlanCounts(list)
  local stacks = 0
  for _, entry in ipairs(list) do
    stacks = stacks + #entry.stacks
  end
  return stacks, #list
end

-- "20x Linen Cloth, 3x Wool Cloth" for one recipient.
local function Summary(entry, limit)
  local totals, order = {}, {}
  for _, s in ipairs(entry.stacks) do
    if not totals[s.itemID] then
      order[#order + 1] = s.itemID
      totals[s.itemID] = 0
    end
    totals[s.itemID] = totals[s.itemID] + s.count
  end
  local parts = {}
  for i, id in ipairs(order) do
    if limit and i > limit then
      parts[#parts + 1] = "+" .. (#order - limit) .. " more"
      break
    end
    parts[#parts + 1] = totals[id] .. "x " .. Items.Name(id)
  end
  return table.concat(parts, ", ")
end

-------------------------------------------------------------------------------
-- The window beside the mailbox
-------------------------------------------------------------------------------
-- A Kit.Card made a child of MailFrame, so it shows and hides with the mail
-- window in the same frame (MailFrame isn't protected; nothing is written onto
-- it). As EllesmereUI's mail alts panel does, none of our frames under it
-- carries an OnShow, OnHide or OnSizeChanged script, so no code of ours runs
-- inside Blizzard's Show or Hide of the mail window. Placed against the mail
-- window's top right corner (bottom right while EllesmereUI's alts list is on).
-- It lists what goes to whom (a recipient line, then its items with totals),
-- up to MAX_LINES of them at a time (the mouse wheel or the thumb on the right
-- scrolls the rest; our own thumb, since the game's scroll template brings
-- layout scripts), Send / Stop and Settings; an item dropped on it becomes a rule for the
-- character picked in "Send to".

local WINDOW_W = 250
local LINE_H = 18
local MAX_LINES = 12       -- lines shown at once
local WHEEL_LINES = 3      -- lines per mouse wheel step
local BAR_W = 6            -- the scroll thumb
local THUMB_MIN = 20
local LIST_W = WINDOW_W - 2 * Kit.CARD.pad - Kit.CARD.edge
local WINDOW_GAP = 4

local lines = {}

local function Totals(entry)
  local totals, order, why = {}, {}, {}
  for _, s in ipairs(entry.stacks) do
    if not totals[s.itemID] then
      order[#order + 1] = s.itemID
      totals[s.itemID] = 0
    end
    totals[s.itemID] = totals[s.itemID] + s.count
    why[s.itemID] = why[s.itemID] or s.why
  end
  return order, totals, why
end

local function Line(i)
  local line = lines[i]
  if line then
    return line
  end
  line = CreateFrame("Button", nil, card.list)
  line:SetHeight(LINE_H)
  line.icon = line:CreateTexture(nil, "ARTWORK")
  line.icon:SetSize(LINE_H - 2, LINE_H - 2)
  line.icon:SetPoint("LEFT", 10, 0)
  line.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  line.count = Kit.Text(line, "GameFontHighlightSmall")
  line.count:SetPoint("RIGHT", -2, 0)
  line.text = Kit.Text(line, "GameFontHighlightSmall")
  line.text:SetJustifyH("LEFT")
  line.text:SetWordWrap(false)
  line.text:SetPoint("RIGHT", line.count, "LEFT", -6, 0)
  F:Script(line, "OnEnter", function(btn)
    if btn.itemID then
      GameTooltip:SetOwner(btn, "ANCHOR_RIGHT")
      GameTooltip:SetItemByID(btn.itemID)
      GameTooltip:AddLine(btn.total .. "x to " .. btn.to .. (btn.why and " for " .. btn.why or ""), 0.4, 0.8, 1, true)
      GameTooltip:Show()
    end
  end)
  F:Script(line, "OnLeave", function()
    GameTooltip:Hide()
  end)
  lines[i] = line
  return line
end

-- A recipient line (name, stack count) or an item line (icon, name, total).
local function SetLine(i, kind, a, b, c, why)
  local line = Line(i)
  line:ClearAllPoints()
  line:SetPoint("TOPLEFT", 0, -(i - 1) * LINE_H)
  line:SetPoint("RIGHT", card.list, "RIGHT")
  line.text:ClearAllPoints()
  line.text:SetPoint("RIGHT", line.count, "LEFT", -6, 0)
  if kind == "to" then
    local c2 = KnownCharacters()[a:lower()]
    line.icon:Hide()
    line.text:SetPoint("LEFT", 0, 0)
    line.text:SetText(c2 and Lib.ColorName(c2) or ("|cffffd100" .. a .. "|r"))
    line.count:SetText("|cff888888" .. Lib.Plural(b, "stack") .. "|r")
    line.itemID = nil
  else -- "item"
    line.icon:Show()
    line.icon:SetTexture(Items.GetIcon(a) or QUESTION_ICON)
    line.text:SetPoint("LEFT", line.icon, "RIGHT", 4, 0)
    line.text:SetText(Items.Link(a) .. (why and " |cff888888for " .. why .. "|r" or ""))
    line.count:SetText(b > 1 and ("x" .. b) or "")
    line.itemID, line.total, line.to, line.why = a, b, c, why
  end
  line:Show()
end

-- Scrolls the list to `offset` px (kept in range) and puts the thumb there.
local function ScrollTo(offset)
  local view, full = card.body:GetHeight(), card.list:GetHeight()
  local range = math.max(0, full - view)
  offset = math.min(range, math.max(0, offset))
  card.offset = offset
  card.body:SetVerticalScroll(offset)
  if range > 0 then
    local h = math.max(THUMB_MIN, view * view / full)
    card.thumb:SetHeight(h)
    card.thumb.perPx = range / (view - h) -- list px per px the thumb moves
    card.thumb:SetPoint("TOPRIGHT", card.track, "TOPRIGHT", 0, -offset / card.thumb.perPx)
  end
  card.track:SetShown(range > 0)
  card.thumb:SetShown(range > 0)
end

-- The list's size after a paint; it stays where it was scrolled to.
local function FitList(n)
  local shown = math.min(n, MAX_LINES)
  card.body:SetHeight(math.max(1, shown * LINE_H))
  card.list:SetSize(LIST_W - (n > MAX_LINES and BAR_W + 4 or 0), math.max(1, n * LINE_H))
  card.extra = n > 0 and (shown * LINE_H + 6) or 0
  ScrollTo(card.offset or 0)
end

local function Paint()
  if not card then
    return
  end
  if not F._active then
    card:Hide()
    return
  end
  local frame = _G.MailFrame
  if not frame then
    card:Hide() -- never loose on the screen: it only lives beside the mail window
    return
  end
  if card:GetParent() ~= frame then
    card:SetParent(frame)
  end
  card:ClearAllPoints()
  -- Top right (the user's choice 2026-11-27), unless EllesmereUI's mail alts
  -- list is on: it takes the top right on the Send Mail tab, so we go below.
  local euiAlts = type(_G.EllesmereUIDB) == "table" and _G.EllesmereUIDB.mailAltList == true
  if euiAlts then
    card:SetPoint("BOTTOMLEFT", frame, "BOTTOMRIGHT", WINDOW_GAP, 0)
  else
    card:SetPoint("TOPLEFT", frame, "TOPRIGHT", WINDOW_GAP, 0)
  end

  -- The lines: each recipient, then its items.
  local n = 0
  for _, entry in ipairs(plan) do
    local order, totals, why = Totals(entry)
    if #order > 0 then
      n = n + 1
      SetLine(n, "to", entry.to, #entry.stacks)
      for _, id in ipairs(order) do
        n = n + 1
        SetLine(n, "item", id, totals[id], entry.to, why[id])
      end
    end
  end
  for i = n + 1, #lines do
    lines[i]:Hide()
  end
  FitList(n)

  local stacks, people = PlanCounts(plan)
  local target = Store(F).target
  local drop = target and target ~= "" and ("Drop an item here to send it to " .. target .. ".") or nil
  if run then
    card:SetLines("Auto Mail", run.queue and string.format("Mailing... %d sent", #run.sent)
      or "Splitting stacks...", nil)
    card.send:SetText("Stop")
    card.send:Enable()
  elseif stacks > 0 then
    card:SetLines("Auto Mail", string.format("%s for %s", Lib.Plural(stacks, "stack"),
      Lib.Plural(people, "character")), Get("auto") and "Hold Shift when opening the mailbox to skip." or nil)
    card.send:SetText("Send")
    card.send:Enable()
  elseif #(Get("rules") or {}) == 0 then
    card:SetLines("Auto Mail", "No rules yet.", drop or "Open Settings to pick what goes to whom.")
    card.send:SetText("Send")
    card.send:Disable()
  else
    card:SetLines("Auto Mail", F.sentHere or "Nothing in your bags to send.", drop)
    card.send:SetText("Send")
    card.send:Disable()
  end
  card:Show()
end

-- An item put on the window becomes a rule for the "Send to" character.
local function TakeDrop()
  if GetCursorInfo() ~= "item" then
    return
  end
  local target = Store(F).target
  if not target or target == "" then
    ClearCursor()
    F:Print("pick a character in \"Send to\" first.")
    ARLE:Open(F.id, "rules")
    return
  end
  F:DropItem()
end

-- The scrolled list in the card: a clipping frame, its lines' frame, and a thumb.
local function MakeList()
  card.body = CreateFrame("ScrollFrame", nil, card)
  card.body:SetPoint("TOPLEFT", card.sub, "BOTTOMLEFT", 0, -6)
  card.body:SetSize(LIST_W, 1)
  card.list = CreateFrame("Frame", nil, card.body)
  card.list:SetSize(LIST_W, 1)
  card.body:SetScrollChild(card.list)
  card.body:EnableMouseWheel(true)
  F:Script(card.body, "OnMouseWheel", function(_, delta)
    ScrollTo((card.offset or 0) - delta * WHEEL_LINES * LINE_H)
  end)

  card.track = card:CreateTexture(nil, "ARTWORK")
  card.track:SetPoint("TOPRIGHT", card.body, "TOPRIGHT")
  card.track:SetPoint("BOTTOMRIGHT", card.body, "BOTTOMRIGHT")
  card.track:SetWidth(BAR_W)
  card.track:SetColorTexture(1, 1, 1, 0.03)
  local thumb = CreateFrame("Button", nil, card)
  thumb:SetFrameLevel(card.body:GetFrameLevel() + 5)
  thumb:SetSize(BAR_W, THUMB_MIN)
  local color = ARLE.Skin.ARL.thumb
  local fill = thumb:CreateTexture(nil, "ARTWORK")
  fill:SetAllPoints()
  fill:SetColorTexture(color[1], color[2], color[3], 1)
  local hover = thumb:CreateTexture(nil, "HIGHLIGHT")
  hover:SetAllPoints()
  hover:SetColorTexture(1, 1, 1, 0.15)
  card.thumb = thumb

  local function CursorY()
    local _, y = GetCursorPosition()
    return y / thumb:GetEffectiveScale()
  end
  local function Drag()
    if not IsMouseButtonDown("LeftButton") then
      F:Script(thumb, "OnUpdate", nil) -- let go, also when the window hid meanwhile
      return
    end
    ScrollTo(thumb.fromOffset + (thumb.fromY - CursorY()) * thumb.perPx)
  end
  F:Script(thumb, "OnMouseDown", function(_, button)
    if button == "LeftButton" then
      thumb.fromY, thumb.fromOffset = CursorY(), card.offset or 0
      F:Script(thumb, "OnUpdate", Drag)
    end
  end)
end

local function MakeCard()
  if card then
    return
  end
  card = Kit.Card(F, { width = WINDOW_W })
  card:Hide()
  MakeList()
  -- (the note goes under the item lines)
  card.note:ClearAllPoints()
  card.note:SetPoint("TOPLEFT", card.body, "BOTTOMLEFT", 0, -4)
  card.note:SetPoint("RIGHT", -Kit.CARD.pad, 0)
  card.send = card:AddButton("Send", 56, function()
    if run then
      F:Stop("stopped")
    else
      F:Start("button")
    end
  end)
  card:AddButton("Settings", 64, function()
    ARLE:Open(F.id, "rules")
  end)
  card:EnableMouse(true)
  F:Script(card, "OnReceiveDrag", TakeDrop)
  F:Script(card, "OnMouseUp", TakeDrop)
end

-------------------------------------------------------------------------------
-- Sending
-------------------------------------------------------------------------------

local function HasAttachments()
  for i = 1, MaxAttach() do
    if Lib.Call(HasSendMailItem, i) then
      return true
    end
  end
  return false
end

local function ClearAttachments()
  for i = 1, MaxAttach() do
    if Lib.Call(HasSendMailItem, i) then
      Lib.Call(ClickSendMailItemButton, i, true)
    end
  end
end

function F:Stop(why)
  if not run then
    return
  end
  runGen = runGen + 1
  if run.pending then
    ClearAttachments()
  end
  ClearCursor()
  local sent = run.sent
  run = nil
  if why ~= "done" then
    skipVisit = true -- (nothing starts by itself again before the next visit)
  end
  Log("run ended: %s (%d mail(s))", why, #sent)
  if #sent > 0 then
    -- Per recipient: its items with totals (in the order they went), its
    -- mails and stacks; postage over all.
    local per, order, postage, mails = {}, {}, 0, 0
    for _, s in ipairs(sent) do
      local p = per[s.to]
      if not p then
        p = { stacks = 0, mails = 0, totals = {}, items = {} }
        per[s.to] = p
        order[#order + 1] = s.to
      end
      p.stacks = p.stacks + s.stacks
      p.mails = p.mails + 1
      mails = mails + 1
      postage = postage + (s.price or 0)
      for _, item in ipairs(s.items or {}) do
        if not p.totals[item.itemID] then
          p.items[#p.items + 1] = item.itemID
          p.totals[item.itemID] = 0
        end
        p.totals[item.itemID] = p.totals[item.itemID] + item.count
      end
    end
    local parts = {}
    for _, to in ipairs(order) do
      parts[#parts + 1] = to .. " (" .. Lib.Plural(per[to].stacks, "stack") .. ")"
    end
    self.sentHere = "Sent to " .. table.concat(parts, ", ")
    if Get("chat") then
      self:Print(string.format("sent %s (%s postage):", Lib.Plural(mails, "mail"), Lib.FormatMoney(postage)))
      for _, to in ipairs(order) do
        local p = per[to]
        local items = {}
        for _, id in ipairs(p.items) do
          items[#items + 1] = p.totals[id] .. "x " .. Items.Link(id)
        end
        local c = KnownCharacters()[to:lower()]
        print("   -> " .. (c and Lib.ColorName(c) or to) .. ": " .. table.concat(items, ", "))
      end
    end
  end
  BuildPlan()
  Paint()
end

-- Sends the next mail of the run, or ends it.
function F:Next()
  if not run then
    return
  end
  if not mailOpen then
    self:Stop("the mailbox closed")
    return
  end
  local entry = run.queue[run.i]
  -- Stacks that are no longer where the plan saw them are left out.
  local batch = {}
  while entry do
    while #entry.stacks > 0 and #batch < MaxAttach() do
      local s = table.remove(entry.stacks, 1)
      local info = SlotInfo(s.bag, s.slot)
      if info and Lib.Plain(info.itemID) == s.itemID and not info.isLocked and not info.isBound
        and (not s.mat or Lib.Plain(info.stackCount) == s.count) then
        batch[#batch + 1] = s
      end
    end
    if #batch > 0 then
      break
    end
    run.i = run.i + 1
    entry = run.queue[run.i]
  end
  if not entry then
    self:Stop("done")
    return
  end
  if HasAttachments() then
    self:Print("the Send Mail tab already holds items: send or clear them, then press Send again.")
    self:Stop("attachments already there")
    return
  end
  ClearCursor()
  for i, s in ipairs(batch) do
    Lib.Call(C_Container.PickupContainerItem, s.bag, s.slot)
    Lib.Call(ClickSendMailItemButton, i)
    if CursorHasItem() then
      ClearCursor()
      Log("couldn't attach %s from bag %d slot %d", Items.Name(s.itemID), s.bag, s.slot)
      self:Print("couldn't attach " .. Items.Link(s.itemID) .. "; stopped.")
      ClearAttachments()
      self:Stop("attach failed")
      return
    end
  end
  local price = Lib.Call(GetSendMailPrice) or 0
  if price > (GetMoney() or 0) then
    ClearAttachments()
    self:Print("not enough money for the postage (" .. Lib.FormatMoney(price) .. ").")
    self:Stop("no money")
    return
  end
  Lib.Call(SetSendMailCOD, 0)
  Lib.Call(SetSendMailMoney, 0)
  local first = batch[1].itemID
  local one = true
  local total = 0
  for _, s in ipairs(batch) do
    one = one and s.itemID == first
    total = total + s.count
  end
  local subject = one and (Items.Name(first) .. " x" .. total) or ("Items (" .. #batch .. " stacks)")
  subject = subject:sub(1, SUBJECT_MAX)
  run.pending = { to = entry.to, stacks = #batch, subject = subject, items = batch, price = price }
  Log("sending \"%s\" to %s (%d stack(s), %s postage)", subject, entry.to, #batch, Lib.FormatMoney(price))
  local gen = runGen
  local ok = pcall(SendMail, entry.to, subject, "")
  if not ok then
    self:OnSendFailed("SendMail refused")
    return
  end
  self:After(SEND_TIMEOUT, function()
    if run and runGen == gen and run.pending then
      self:Print("no answer from the mail server; stopped.")
      self:Stop("timeout")
    end
  end)
  Paint()
end

-- An empty slot of a normal bag (bags for one kind of item, such as the reagent bag, are left out).
local function FreeSlot()
  for bag = 0, NUM_BAG_SLOTS or 4 do
    local free, family = Lib.Call(C_Container.GetContainerNumFreeSlots, bag)
    if (Lib.Plain(free) or 0) > 0 and (Lib.Plain(family) or 0) == 0 then
      for slot = 1, Lib.Call(C_Container.GetContainerNumSlots, bag) or 0 do
        if not Lib.Call(C_Container.GetContainerItemInfo, bag, slot) then
          return bag, slot
        end
      end
    end
  end
end

-- The materials that couldn't be split off stay; the rest of the run goes on.
function F:NoSplit(why, itemID)
  run.noSplit, run.split = true, nil
  Log("split failed: %s (%s)", why, Items.Name(itemID))
  self:Print("couldn't split off " .. Items.Link(itemID) .. " (" .. why .. "): materials that need a split stay here.")
  skipVisit = true
  self:Prepare()
end

-- Splits off the next share, waits for it to settle, and plans again; with nothing left to split the mails go out.
function F:Prepare()
  if not run then
    return
  elseif not mailOpen then
    self:Stop("the mailbox closed")
    return
  end
  BuildPlan(run.only, run.noSplit)
  local s = plan.splits[1]
  if not s then
    if PlanCounts(plan) == 0 then
      self:Stop("done")
      return
    end
    run.queue, run.i = plan, 1
    Log("run: %d stack(s) for %d character(s)", PlanCounts(plan))
    self:Next()
    return
  end
  run.splits = run.splits + 1
  if run.splits > MAX_SPLITS then
    self:NoSplit("too many stacks", s.itemID)
    return
  end
  local bag, slot = FreeSlot()
  if not bag then
    self:NoSplit("no free bag slot", s.itemID)
    return
  end
  ClearCursor()
  Lib.Call(C_Container.SplitContainerItem, s.bag, s.slot, s.count)
  if not CursorHasItem() then
    self:NoSplit("the game refused", s.itemID)
    return
  end
  Lib.Call(C_Container.PickupContainerItem, bag, slot)
  if CursorHasItem() then
    ClearCursor()
    self:NoSplit("the game refused", s.itemID)
    return
  end
  Log("splitting %dx %s into bag %d slot %d", s.count, Items.Name(s.itemID), bag, slot)
  runGen = runGen + 1
  local gen, deadline = runGen, GetTime() + SPLIT_TIMEOUT
  local function Look()
    if not run or runGen ~= gen then
      return
    end
    local made, from = SlotInfo(bag, slot), SlotInfo(s.bag, s.slot)
    if made and Lib.Plain(made.itemID) == s.itemID and Lib.Plain(made.stackCount) == s.count and not made.isLocked
      and not (from and from.isLocked) then
      self:Prepare()
    elseif GetTime() > deadline then
      self:NoSplit("no answer", s.itemID)
    else
      self:After(SPLIT_POLL, Look)
    end
  end
  self:After(SPLIT_POLL, Look)
  Paint()
end

-- only: just the materials of ready crafts.
function F:Start(via, only)
  if run or not mailOpen then
    return
  end
  BuildPlan(only)
  if PlanCounts(plan) == 0 and #plan.splits == 0 then
    self:Debug("%s: nothing to send", via)
    if only then
      BuildPlan() -- (the window shows what Send would mail)
    end
    Paint()
    return
  end
  if HasAttachments() then
    if only then
      self:Debug("materials wait: the Send Mail tab holds items")
      BuildPlan()
      Paint()
      return
    end
    self:Print("the Send Mail tab already holds items: send or clear them, then press Send again.")
    Paint()
    return
  end
  runGen = runGen + 1
  lastRun = {}
  self.sentHere = nil
  run = { only = only, splits = 0, sent = {} }
  Log("run started (%s)", via)
  self:Prepare()
end

function F:OnSendSuccess()
  if not (run and run.pending) then
    return
  end
  local p = run.pending
  run.pending = nil
  run.sent[#run.sent + 1] = p
  Log("sent to %s", p.to)
  local rw = ARLE.modules and ARLE.modules.ReadyWarnings
  if rw and rw._active and rw.NoteIncoming then
    for _, item in ipairs(p.items) do
      rw:NoteIncoming(p.to, item.itemID, item.count) -- (only materials are kept)
    end
  end
  runGen = runGen + 1
  local gen = runGen
  self:After(SEND_GAP, function()
    if runGen == gen then
      self:Next()
    end
  end)
  Paint()
end

-- This recipient's remaining stacks are dropped; the next one goes on.
function F:OnSendFailed(why)
  if not (run and run.pending) then
    return
  end
  local p = run.pending
  run.pending = nil
  ClearAttachments()
  Log("failed to %s: %s", p.to, tostring(why))
  local items = {}
  for _, item in ipairs(p.items or {}) do
    items[#items + 1] = item.count .. "x " .. Items.Link(item.itemID)
  end
  self:Print("couldn't mail " .. p.to .. ": " .. tostring(why) .. " (kept " .. table.concat(items, ", ")
    .. "; the rest for " .. p.to .. " stays too).")
  failedTo[p.to:lower()] = true
  run.queue[run.i].stacks = {}
  run.i = run.i + 1
  runGen = runGen + 1
  local gen = runGen
  self:After(SEND_GAP, function()
    if runGen == gen then
      self:Next()
    end
  end)
end

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------

function F:OnMailShow()
  mailOpen = true
  skipVisit, failedTo = false, {}
  self.sentHere = nil
  self:Debug("mailbox opened")
  if card then
    card.offset = 0 -- the list starts at the top
  end
  BuildPlan()
  Paint()
  self:After(0.1, Paint) -- once the game has shown the mail window
  if Get("auto") then
    if IsShiftKeyDown() then
      self:Debug("auto: skipped (Shift held)")
      skipVisit = true
      return
    end
    self:After(AUTO_DELAY, function()
      self:Start("auto")
    end)
  end
end

function F:OnMailClosed()
  self:Debug("mailbox closed")
  mailOpen = false
  self:Stop("the mailbox closed")
  Paint()
end

function F:OnBags()
  if not mailOpen then
    return
  end
  bagsGen = bagsGen + 1
  if run then
    return
  end
  BuildPlan()
  Paint()
  if not (Get("auto") and Supplies()) or skipVisit then
    return
  end
  local gen = bagsGen
  self:After(MATS_QUIET, function()
    if bagsGen == gen and not run and not skipVisit and not CursorHasItem() then
      self:Start("materials", true)
    end
  end)
end

function F:OnUIError(_, _, message)
  if run and run.pending and MAIL_ERRORS[message] then
    self:OnSendFailed(message)
  end
end

function F:OnEnable()
  mailOpen = _G.MailFrame and _G.MailFrame:IsShown() or false
  run, plan = nil, {}
  skipVisit, failedTo = false, {}
  runGen = runGen + 1
  MAIL_ERRORS = {}
  for key, text in pairs(_G) do
    if type(key) == "string" and type(text) == "string" and key:find("^ERR_MAIL_") then
      MAIL_ERRORS[text] = true
    end
  end
  for _, key in ipairs({ "ERR_NOT_ENOUGH_MONEY", "ERR_PLAYER_WRONG_FACTION" }) do
    if type(_G[key]) == "string" then
      MAIL_ERRORS[_G[key]] = true
    end
  end
  NoteMe()
  self:MoveOldRules()
  MakeCard()
  self:On("MAIL_SHOW", self.OnMailShow)
  self:On("MAIL_CLOSED", self.OnMailClosed)
  self:On("MAIL_SEND_SUCCESS", self.OnSendSuccess)
  self:On("MAIL_FAILED", function()
    self:OnSendFailed("the mail failed")
  end)
  self:On("UI_ERROR_MESSAGE", self.OnUIError)
  self:On("BAG_UPDATE_DELAYED", self.OnBags)
  refreshQueued = false
  self:On("GET_ITEM_INFO_RECEIVED", self.OnItemInfo)
  if mailOpen then
    BuildPlan()
    Paint()
  end
  self:BagsEnable()
end

-- 0.18.0 kept the rules per character: they're merged into the
-- account-wide list once, and the old copy is dropped.
function F:MoveOldRules()
  local old = self.db.rules
  if type(old) ~= "table" then
    return
  end
  local list, have = { unpack(Get("rules")) }, {}
  for _, v in ipairs(list) do
    have[Lib.Key(v)] = true
  end
  local moved = 0
  for _, v in ipairs(old) do
    if type(v) == "string" and not have[Lib.Key(v)] then
      list[#list + 1] = v
      have[Lib.Key(v)] = true
      moved = moved + 1
    end
  end
  Store(self).rules = list
  for _, key in ipairs({ "auto", "card", "chat" }) do
    if Store(self)[key] == nil and self.db[key] ~= nil then
      Store(self)[key] = self.db[key]
    end
    self.db[key] = nil
  end
  self.db.rules = nil
  if moved > 0 then
    self:Print(Lib.Plural(moved, "rule") .. " from this character now apply to all your characters.")
  end
end

function F:OnDisable()
  if run then
    self:Stop("turned off")
  end
  mailOpen = false
  if card then
    card:Hide()
  end
  self:BagsDisable()
end

-------------------------------------------------------------------------------
-- The pane: "Send to" + item slot + the rule list
-------------------------------------------------------------------------------

local ROW_H = 24
local paneFrame
local refreshQueued = false

-- Everyone the menu offers: known characters, names typed in the pane, and
-- the characters rules already name (not the one you're on), sorted.
local function MenuNames()
  local byKey = KnownCharacters()
  local function add(name)
    name = Lib.Trim(name)
    if name ~= "" and not IsMe(name) and not byKey[name:lower()] then
      byKey[name:lower()] = { name = name }
    end
  end
  for _, name in ipairs(Store(F).extra or {}) do
    add(name)
  end
  for _, rule in ipairs(Rules()) do
    add(rule.to)
  end
  local list = {}
  for _, c in pairs(byKey) do
    list[#list + 1] = c
  end
  table.sort(list, function(a, b) return a.name:lower() < b.name:lower() end)
  return list
end

local function Colored(c)
  return c.class and Lib.ColorName(c) or c.name
end

-- A menu of characters under owner; onPick(name) runs on a choice.
function F:TargetMenu(owner, current, onPick)
  local names = MenuNames()
  local function pick(name)
    ARLE.Debug.Call(F, onPick, name)
  end
  if not (MenuUtil and MenuUtil.CreateContextMenu) then
    -- No menu on this client: each click steps to the next name.
    if #names == 0 then
      return
    end
    local nextIndex = 1
    for i, c in ipairs(names) do
      if current and c.name:lower() == current:lower() then
        nextIndex = i % #names + 1
      end
    end
    pick(names[nextIndex].name)
    return
  end
  MenuUtil.CreateContextMenu(owner, function(_, root)
    if #names == 0 then
      root:CreateTitle("No characters known yet: type a name")
      return
    end
    for _, c in ipairs(names) do
      root:CreateRadio(Colored(c), function()
        return current ~= nil and c.name:lower() == current:lower()
      end, function()
        pick(c.name)
      end)
    end
  end)
end

local function ChangeTarget(index, name)
  local list = { unpack(Get("rules") or {}) }
  local rule = list[index] and ParseRule(list[index])
  if rule then
    list[index] = rule.itemText .. " = " .. name
    SetRules(list)
  end
end

local function RemoveRule(index)
  local list = {}
  for i, text in ipairs(Get("rules") or {}) do
    if i ~= index then
      list[#list + 1] = text
    end
  end
  SetRules(list)
end

-- The item on the cursor becomes a rule for the picked character.
function F:DropItem()
  local kind, itemID = GetCursorInfo()
  if kind ~= "item" or type(itemID) ~= "number" then
    self:Print("pick up an item in your bags first, then click the slot.")
    return
  end
  ClearCursor()
  local target = Store(self).target
  if not target or target == "" then
    self:Print("pick a character in \"Send to\" first.")
    return
  end
  SetItemRule(itemID, target)
  self:Print(Items.Link(itemID) .. " now goes to " .. target .. ".")
end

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
    if row.itemID then
      GameTooltip:SetOwner(btn, "ANCHOR_RIGHT")
      GameTooltip:SetItemByID(row.itemID)
      GameTooltip:Show()
    end
  end)
  F:Script(row.icon, "OnLeave", function()
    GameTooltip:Hide()
  end)
  row.remove = Kit.SmallButton(row, "x", 18)
  row.remove:SetPoint("RIGHT", -2, 0)
  F:Script(row.remove, "OnClick", function()
    if ARLE:Allowed() then
      RemoveRule(row.index)
    end
  end)
  row.to = Kit.SmallButton(row, "", 140)
  row.to:SetPoint("RIGHT", row.remove, "LEFT", -4, 0)
  F:Script(row.to, "OnClick", function(btn)
    F:TargetMenu(btn, row.toName, function(name)
      ChangeTarget(row.index, name)
    end)
  end)
  Kit.Tip(row.to, "Send to", "Click to pick another character for this item.")
  row.text = Kit.Text(row, "GameFontHighlightSmall")
  row.text:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
  row.text:SetPoint("RIGHT", row.to, "LEFT", -6, 0)
  row.text:SetJustifyH("LEFT")
  row.text:SetWordWrap(false)
  pane.rows[i] = row
  return row
end

function F:CreatePane(pane)
  paneFrame = pane
  pane.rows = {}

  local label = Kit.Text(pane, "GameFontNormal")
  label:SetPoint("TOPLEFT", 0, -8)
  label:SetText("Send to")

  -- The dropdown: a flat button showing the pick, the game's menu on click
  -- (the panel's own "select" fields look the same).
  local dd = Kit.Button(pane, "", 170)
  dd:SetPoint("TOPLEFT", 60, -2)
  local fs = dd:GetFontString()
  if fs then
    fs:ClearAllPoints()
    fs:SetPoint("LEFT", 8, 0)
    fs:SetPoint("RIGHT", -18, 0)
    fs:SetJustifyH("LEFT")
  end
  local arrow = Kit.Text(dd, "GameFontDisableSmall", "OVERLAY")
  arrow:SetPoint("RIGHT", -6, 0)
  arrow:SetText("v")
  ARLE.Skin:Dropdown(dd)
  self:Script(dd, "OnClick", function(btn)
    self:TargetMenu(btn, Store(self).target, function(name)
      Store(self).target = name
      ARLE:Changed()
    end)
  end)
  pane.dd = dd

  -- Someone the menu doesn't know: typed once, then in the menu too.
  local box = Kit.EditBox(pane, 120)
  box:SetPoint("LEFT", dd, "RIGHT", 10, 0)
  local placeholder = Kit.Text(box, "GameFontDisableSmall", "OVERLAY")
  placeholder:SetPoint("LEFT", 2, 0)
  placeholder:SetText("or type a name")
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
    local name, known = Resolve(box:GetText())
    box:SetText("")
    box:ClearFocus()
    if name == "" then
      return
    end
    if not known then
      self:Print("mail needs the full name, \"First Surname\": " .. name .. " may not arrive.")
    end
    local extra = { unpack(Store(self).extra or {}) }
    extra[#extra + 1] = name
    Store(self).extra = extra
    Store(self).target = name
    ARLE:Changed()
  end)
  Kit.Tip(box, "Another character", "Type \"First Surname\" and press Enter to send to someone not in the list.")

  -- The slot: click it (or drop on it) with an item on the cursor.
  local slot = CreateFrame("Button", nil, pane)
  slot:SetSize(37, 37)
  slot:SetPoint("TOPLEFT", 0, -34)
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
    self:DropItem()
  end)
  self:Script(slot, "OnReceiveDrag", function()
    self:DropItem()
  end)
  Kit.Tip(slot, "Add an item", "Pick up an item in your bags, then click here: it's mailed to the character "
    .. "in \"Send to\". The item goes back to your bags.")

  pane.hint = Kit.Text(pane, "GameFontHighlightSmall")
  pane.hint:SetPoint("LEFT", slot, "RIGHT", 10, 0)
  pane.hint:SetPoint("RIGHT", pane, "RIGHT", -4, 0)
  pane.hint:SetJustifyH("LEFT")
  pane.hint:SetWordWrap(true)

  local head = Kit.Text(pane, "GameFontNormalSmall")
  head:SetPoint("TOPLEFT", 0, -82)
  head:SetText("Rules · the first one that matches an item decides")

  pane.scroll, pane.child = Kit.Scroll(pane)
  pane.scroll:SetPoint("TOPLEFT", 0, -98)
  pane.scroll:SetPoint("BOTTOMRIGHT", -24, 0)
  -- Laid out after this: the rows follow the scroll area's width.
  self:Script(pane.scroll, "OnSizeChanged", function(_, width)
    if width and width > 0 then
      pane.child:SetWidth(width)
    end
  end)
end

function F:RefreshPane(pane)
  local target = Store(self).target
  if target and target ~= "" then
    local c = KnownCharacters()[target:lower()]
    pane.dd:SetText(c and Colored(c) or target)
  else
    pane.dd:SetText("|cff888888Pick a character|r")
  end
  if not target or target == "" then
    pane.hint:SetText("Pick a character in \"Send to\" first.")
  elseif IsMe(target) then
    pane.hint:SetText("Pick up an item, click the slot: it goes to " .. target
      .. ". |cff888888(That's you: skipped on this character, sent from the others.)|r")
  else
    pane.hint:SetText("Pick up an item in your bags and click the slot: it goes to " .. target .. ".")
  end

  local width = pane.scroll:GetWidth()
  pane.child:SetWidth(width and width > 0 and width or 300)
  local rules = Get("rules") or {}
  for i, text in ipairs(rules) do
    local row = Row(pane, i)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    row:SetPoint("RIGHT", pane.child, "RIGHT")
    row.index = i
    local rule, why = ParseRule(text)
    row.itemID = rule and rule.id or nil
    row.icon:Show()
    row.to:Show()
    row.remove:Show()
    if not rule then
      row.icon.icon:SetTexture(QUESTION_ICON)
      row.text:SetText("|cffff6060" .. text .. "|r |cff888888(" .. why .. ")|r")
      row.toName = nil
      row.to:SetText("?")
    else
      row.icon.icon:SetTexture(rule.id and Items.GetIcon(rule.id) or QUESTION_ICON)
      if rule.id then
        row.text:SetText(Items.Link(rule.id))
      else
        row.text:SetText("|cffffffff" .. rule.label .. "|r |cff888888(" .. (rule.pattern and "any match" or "by name")
          .. ")|r")
      end
      row.toName = rule.to
      local c = KnownCharacters()[rule.to:lower()]
      local shown = c and Colored(c) or rule.to
      if IsMe(rule.to) then
        shown = "|cff888888" .. rule.to .. " (you)|r"
      elseif not rule.known then
        shown = "|cffffd100" .. rule.to .. "?|r"
      end
      row.to:SetText(shown)
    end
    row:Show()
  end
  local count = #rules
  if count == 0 then
    local row = Row(pane, 1)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", 0, 0)
    row:SetPoint("RIGHT", pane.child, "RIGHT")
    row.itemID = nil
    row.icon:Hide()
    row.to:Hide()
    row.remove:Hide()
    row.text:SetText("|cff888888No rules yet. Wildcards by chat: /arl mail add * Cloth = Name|r")
    row:Show()
    count = 1
  end
  for i = count + 1, #pane.rows do
    pane.rows[i]:Hide()
  end
  pane.child:SetHeight(count * ROW_H)
end

-- Item names arrive after the first look: one redraw for a burst of them.
function F:OnItemInfo()
  self:Debounce("bagRepaint", 0.3, function() F:BagsRepaint() end)
  if refreshQueued or not (paneFrame and paneFrame:IsVisible()) then
    return
  end
  refreshQueued = true
  self:After(0.3, function()
    refreshQueued = false
    ARLE:Changed()
  end)
end

function F:OnOptionChanged()
  if mailOpen and not run then
    BuildPlan()
  end
  Paint()
  self:BagsRepaint()
end

function F:GetStatus()
  local n = #(Get("rules") or {})
  if n == 0 and not Supplies() then
    return "Active · no rules yet: pick a character and an item on the \"What goes where\" page"
  end
  if run then
    return "Active · mailing (" .. #run.sent .. " sent so far)"
  end
  local list = mailOpen and plan or {}
  if not mailOpen then
    local saved = plan
    list = BuildPlan()
    plan = saved
  end
  local stacks, people = PlanCounts(list)
  local mode = Get("auto") and "sends when you open a mailbox" or "press Send at a mailbox"
  if stacks == 0 then
    return "Active · " .. Lib.Plural(n, "rule") .. ", nothing in your bags to send · " .. mode
  end
  return string.format("Active · %s, %s for %s waiting · %s", Lib.Plural(n, "rule"),
    Lib.Plural(stacks, "stack"), Lib.Plural(people, "character"), mode)
end

function F:ReportDetails()
  local lines = { "Rules:" }
  for _, text in ipairs(Get("rules") or {}) do
    local rule, why = ParseRule(text)
    lines[#lines + 1] = "  " .. text .. (rule and (" -> " .. rule.to .. (rule.known and "" or " (no surname)"))
      or (" (bad: " .. why .. ")"))
  end
  lines[#lines + 1] = "Last run:"
  for _, line in ipairs(lastRun) do
    lines[#lines + 1] = "  " .. line
  end
  return lines
end

-------------------------------------------------------------------------------
-- EllesmereUI's bags: the click menu, envelopes, tooltip line
-------------------------------------------------------------------------------

local OVERLAY_NAME = "ARLE_AutoMail"
local bagSlots = setmetatable({}, { __mode = "k" }) -- slot button -> { bag, slot, itemID }
local envelopes = setmetatable({}, { __mode = "k" }) -- slot button -> our texture
local hoveredSlot
local overlayOn = false
local tooltipInstalled = false
local cachedRules, cachedGen

local function BagRules()
  if cachedGen ~= rulesGen or not cachedRules then
    cachedRules, cachedGen = Rules(), rulesGen
  end
  return cachedRules
end

-- The rule that decides this item, or nil (the first that matches).
local function RuleFor(itemID)
  local name = Items.GetInfo(itemID)
  for _, rule in ipairs(BagRules()) do
    if Matches(rule, itemID, name) then
      return rule
    end
  end
end

local function ShowEnvelope(btn, itemID)
  local rule = F._active and Get("bagIcon") and itemID and RuleFor(itemID)
  local want = rule and not IsMe(rule.to)
  local tex = envelopes[btn]
  if not want then
    if tex then
      tex:Hide()
    end
    return
  end
  local host = btn._textOverlay or btn
  if not tex then
    tex = host:CreateTexture(nil, "OVERLAY", nil, 7)
    tex:SetTexture(ENVELOPE)
    tex:SetPoint("TOPRIGHT", host, "TOPRIGHT", -1, -1)
    envelopes[btn] = tex
  end
  local width = Lib.Plain(host:GetWidth()) or 0
  local size = width > 0 and math.max(10, math.min(16, math.floor(width * 0.4 + 0.5))) or 14
  tex:SetSize(size, size)
  tex:Show()
end

function F:BagsRepaint()
  for btn, s in pairs(bagSlots) do
    ShowEnvelope(btn, s.itemID)
  end
end

local function OnSlotEnter(btn)
  if F._active then
    hoveredSlot = btn
  end
end

local function OnSlotLeave(btn)
  if hoveredSlot == btn then
    hoveredSlot = nil
  end
end

-- EUI's painter (runs inside its render through securecallfunction: errors
-- are reported by EUI and never stop its render).
local function PaintSlot(btn, data)
  local info = data and data.info
  local itemID = info and Lib.Plain(info.itemID)
  if itemID and data.bag and data.slot and data.slot > 0 then
    local s = bagSlots[btn] or {}
    s.bag, s.slot, s.itemID = data.bag, data.slot, itemID
    bagSlots[btn] = s
    -- (once per button, deferred past combat, inert while the feature is off)
    F:HookScript(btn, "OnEnter", OnSlotEnter)
    F:HookScript(btn, "OnLeave", OnSlotLeave)
  else
    bagSlots[btn] = nil
  end
  ShowEnvelope(btn, itemID)
end

local function MouseFocus()
  if GetMouseFoci then
    local foci = GetMouseFoci()
    return foci and foci[1]
  end
  return GetMouseFocus and GetMouseFocus()
end

-- Every item-ID rule for this item goes; name / wildcard rules stay.
local function RemoveItemRules(itemID)
  local list, removed = {}, 0
  for _, text in ipairs(Get("rules") or {}) do
    local rule = ParseRule(text)
    if rule and rule.id == itemID then
      removed = removed + 1
    else
      list[#list + 1] = text
    end
  end
  if removed > 0 then
    SetRules(list)
  end
  return removed
end

function F:BagMenu(bag, slot, itemID)
  local info = SlotInfo(bag, slot)
  local link = Items.Link(itemID)
  if info and info.isBound then
    self:Print(link .. " is soulbound and can't be mailed.")
    return
  end
  if not (MenuUtil and MenuUtil.CreateContextMenu) then
    self:Print("this client has no menus: use /arl mail add " .. itemID .. " = <character>.")
    return
  end
  local rule = RuleFor(itemID)
  local current = rule and rule.to
  local byRule = rule and not rule.id -- a name or wildcard rule sends it
  local names = MenuNames()
  self:Debug("bag menu: item %d, rule %s", itemID, rule and rule.text or "none")
  MenuUtil.CreateContextMenu(UIParent, function(_, root)
    root:CreateTitle("Auto Mail: " .. (Items.GetInfo(itemID) or ("item " .. itemID)))
    if byRule then
      root:CreateTitle("|cff888888by the rule '" .. rule.itemText .. " = " .. rule.to .. "'|r")
    end
    if #names == 0 then
      root:CreateTitle("|cff888888No characters known yet: log in on them once with ARL|r")
    end
    for _, c in ipairs(names) do
      root:CreateRadio(Colored(c), function()
        return current ~= nil and c.name:lower() == current:lower()
      end, function()
        ARLE.Debug.Call(F, function()
          SetItemRule(itemID, c.name)
          F:Print(link .. " now goes to " .. c.name .. ".")
        end)
      end)
    end
    if rule and rule.id then
      root:CreateButton("Don't mail it", function()
        ARLE.Debug.Call(F, function()
          RemoveItemRules(itemID)
          local still = RuleFor(itemID)
          if still then
            F:Print(link .. ": its own rule is gone, but '" .. still.itemText .. " = " .. still.to
              .. "' still sends it (/arl mail list).")
          else
            F:Print(link .. " won't be mailed any more.")
          end
        end)
      end)
    end
    root:CreateDivider()
    root:CreateButton("Auto Mail settings...", function()
      ARLE:Open(F.id, "rules")
    end)
  end)
end

-- The click picked in bagClickWith, as said to the player; nil when off.
local function ClickWord()
  for _, c in ipairs(BAG_CLICKS) do
    if c.value == Get("bagClickWith") and c.value ~= "OFF" then
      return c.label
    end
  end
end

-- This press is the picked click (modifiers exactly, so Item Lock's and
-- ItemTree's clicks never open the menu too).
local function IsBagClick(button)
  if button ~= "RightButton" or IsAltKeyDown() or not IsShiftKeyDown() then
    return false
  end
  local with = Get("bagClickWith")
  if with == "SHIFT-RIGHT" then
    return not IsControlKeyDown()
  end
  return with == "CTRL-SHIFT-RIGHT" and IsControlKeyDown()
end

local function OnBagClick()
  local btn = hoveredSlot
  local s = btn and bagSlots[btn]
  if not s or not btn:IsVisible() or not btn:IsMouseOver() then
    return
  end
  -- Another frame over the slot took the click (Item Lock's merchant blocker,
  -- EllesmereUI's Quick Actions button).
  local focus = MouseFocus()
  if focus and focus ~= btn then
    F:Debug("bag click: another frame (%s) took it", tostring(focus:GetName()))
    return
  end
  F:BagMenu(s.bag, s.slot, s.itemID)
end

local function InstallTooltip()
  if tooltipInstalled then
    return
  end
  tooltipInstalled = true
  if not (TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType) then
    F:Debug("no TooltipDataProcessor: item tooltips get no Auto Mail line")
    return
  end
  -- (registered for the session, there's no unregister: while the feature is
  -- off it returns at once; a hidden table or ID is never read; errors caught)
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt, data)
    if not F._active or tt ~= GameTooltip or type(data) ~= "table" or Lib.IsSecret(data) then
      return
    end
    local id = data.id
    if type(id) ~= "number" or Lib.IsSecret(id) then
      return
    end
    ARLE.Debug.Call(F, function()
      local rule = RuleFor(id)
      if rule and not IsMe(rule.to) then
        tt:AddLine("Auto Mail: goes to " .. rule.to
          .. ((overlayOn and ClickWord()) and (" (" .. ClickWord() .. " in your bags to change)") or ""),
          0.55, 0.8, 1, true)
      end
    end)
  end)
end

function F:BagsEnable()
  hoveredSlot = nil
  InstallTooltip()
  local bags = ARLE.Bridge.EUI.Bags()
  if bags and type(bags.RegisterItemOverlayIcon) == "function" then
    bags.RegisterItemOverlayIcon(OVERLAY_NAME, PaintSlot)
    overlayOn = true
  else
    self:Debug("EllesmereUI Bags' overlay API isn't there: no bag menu or envelopes")
  end
  if not pcall(self.On, self, "GLOBAL_MOUSE_UP", function(_, _, button)
    if IsBagClick(button) then
      OnBagClick()
    end
  end) then
    self:Debug("GLOBAL_MOUSE_UP is missing: no bag click menu")
  end
end

function F:BagsDisable()
  hoveredSlot = nil
  for _, tex in pairs(envelopes) do
    tex:Hide()
  end
  local bags = ARLE.Bridge.EUI.Bags()
  if overlayOn and bags and type(bags.UnregisterItemOverlayIcon) == "function" then
    bags.UnregisterItemOverlayIcon(OVERLAY_NAME)
  end
  overlayOn = false
  wipe(bagSlots)
end

F.commands = {
  { name = "add", args = "<item> = <character>", help = "adds a rule (Shift-click an item into chat for its link)",
    run = function(self, _, raw)
      local rule, why = ParseRule(raw)
      if not rule then
        self:Print("usage: /arl mail add <item> = <character> (" .. why .. ")")
        return
      end
      -- A link is kept as its item ID, so the rule reads the same in any locale.
      local text = raw
      if rule.id then
        text = rule.id .. " = " .. rule.typed
      end
      local list = { unpack(Get("rules") or {}) }
      list[#list + 1] = text
      SetRules(list)
      self:Print("rule added: " .. self:FormatRule(text))
    end },
  { name = "remove", args = "<number>", help = "removes rule number <n> (see /arl mail list)", run = function(self, rest)
    local n = tonumber(rest)
    local list = {}
    for i, v in ipairs(Get("rules") or {}) do
      if i ~= n then
        list[#list + 1] = v
      end
    end
    if not n or #list == #(Get("rules") or {}) then
      self:Print("usage: /arl mail remove <number> (see /arl mail list)")
      return
    end
    SetRules(list)
    self:Print("rule " .. n .. " removed.")
  end },
  { name = "list", help = "your rules, and what in your bags would go to whom", run = function(self)
    self:Print("rules (the first that matches an item decides):")
    for i, text in ipairs(Get("rules") or {}) do
      print("   " .. i .. ". " .. self:FormatRule(text))
    end
    if #(Get("rules") or {}) == 0 then
      print("   (none)")
    end
    local saved = plan
    local list = BuildPlan()
    if not mailOpen then
      plan = saved
    end
    for _, entry in ipairs(list) do
      print("   -> " .. entry.to .. ": " .. Summary(entry))
    end
  end },
  { name = "send", help = "sends now (at an open mailbox)", run = function(self)
    if not mailOpen then
      self:Print("open a mailbox first.")
      return
    end
    self:Start("command")
  end },
  { name = "alts", help = "the characters' full names ARL knows (a rule may use just the first name)",
    run = function(self)
      self:Print("characters seen with ARL:")
      for name in pairs(Alts()) do
        print("   " .. name)
      end
    end },
}

ARLE:RegisterModule(F)
