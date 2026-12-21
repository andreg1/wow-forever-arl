-- Pet Helper: the window (ARLE.UI.Window, in the theme).
--
--   [My pet] [Abilities] [Families]
--   My pet:    Wolf · level 34 · 12 TP left
--              [icon] Bite 5            has it
--              [icon] Furious Howl 2    tame to learn  > (click: the nearest teachers, map pins)
--   Abilities: every ability > its ranks > the beasts that teach each rank
--   Families:  each family > what it learns, its diet, Forever's notes
--   Data: Petopia (wow-petopia.com/forever)
--
-- One list of rows (heads, rows, notes) rebuilt on every paint from a flat
-- model; a click on a row with children folds it open (state per session).
local _, ns = ...
local ARLE = _G.ARLExtensions
if not ARLE then
  return
end
local Kit, Skin = ARLE.UI.Kit, ARLE.Skin

local WIDTH = 330
local ROW_H = 18
local INDENT = 14
local BAR_H = 22
local SCROLLBAR = 16
local MAX_LISTED = 8 -- teachers shown under a rank before "+N more"
local PIN = "Interface\\Icons\\INV_Misc_Map_01"
local GREEN, GOLD, GREY, BLUE, RED = { 0.4, 1, 0.45 }, { 1, 0.82, 0 }, { 0.6, 0.6, 0.6 }, { 0.45, 0.75, 1 },
  { 1, 0.4, 0.3 }

local UI = {}
ns.PetHelperUI = UI

local frame, ui
local open = {}       -- row key -> true (unfolded)
local tab = "pet"

local function P()
  return ns.PetHelper
end

local function F()
  return ns.PetHelper.F
end

-------------------------------------------------------------------------------
-- Rows
-------------------------------------------------------------------------------

local function RowTooltip(r)
  local m = r.model
  if m and m.tip then
    GameTooltip:SetOwner(r, Kit.TooltipSide(r))
    m.tip(GameTooltip)
    GameTooltip:Show()
  end
end

local function RowClick(r, button)
  local m = r.model
  if not m then
    return
  end
  if m.teacher and (button == "RightButton" or not m.key) then
    P().Pin(m.teacher)
    return
  end
  if m.key then
    open[m.key] = not open[m.key] or nil
    UI.Paint()
  elseif m.click then
    m.click(button)
  end
end

local function MakeRow(parent)
  local r = CreateFrame("Button", nil, parent)
  r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  r.bg = r:CreateTexture(nil, "BACKGROUND")
  r.bg:SetAllPoints()
  r.bar = r:CreateTexture(nil, "ARTWORK")
  r.bar:SetWidth(2)
  r.bar:SetPoint("TOPLEFT")
  r.bar:SetPoint("BOTTOMLEFT")
  r.icon = r:CreateTexture(nil, "ARTWORK")
  r.icon:SetSize(14, 14)
  r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  r.text = Kit.Text(r, "GameFontHighlightSmall")
  r.text:SetWordWrap(false)
  r.text:SetJustifyH("LEFT")
  r.right = Kit.Text(r, "GameFontHighlightSmall")
  r.right:SetJustifyH("RIGHT")
  r.right:SetWordWrap(false)
  r.note = Kit.Text(r, "GameFontDisableSmall")
  r.note:SetWordWrap(true)
  r.note:SetJustifyH("LEFT")
  r.pin = CreateFrame("Button", nil, r)
  r.pin:SetSize(13, 13)
  r.pin:SetPoint("RIGHT", -3, 0)
  r.pin.tex = r.pin:CreateTexture(nil, "ARTWORK")
  r.pin.tex:SetAllPoints()
  r.pin.tex:SetTexture(PIN)
  r.pin.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  r.pin:SetHighlightTexture(PIN)
  r.hl = r:CreateTexture(nil, "HIGHLIGHT")
  r.hl:SetAllPoints()
  r.hl:SetColorTexture(1, 1, 1, 0.06)
  local f = F()
  f:Script(r, "OnClick", RowClick)
  f:Script(r, "OnEnter", RowTooltip)
  f:Script(r, "OnLeave", GameTooltip_Hide)
  f:Script(r.pin, "OnClick", function(self)
    local m = self:GetParent().model
    if m and m.teacher then
      P().Pin(m.teacher)
    end
  end)
  f:Script(r.pin, "OnEnter", function(self)
    local m = self:GetParent().model
    local s = m and m.teacher and m.teacher.spawn
    Kit.SimpleTooltip(self, "Map pin", s and ("%s (%.0f, %.0f)"):format(m.teacher.beast.zone or "", s.x, s.y))
  end)
  f:Script(r.pin, "OnLeave", GameTooltip_Hide)
  return r
end

local function Pool(make)
  local pool = { used = 0, list = {} }
  function pool:Get()
    self.used = self.used + 1
    local w = self.list[self.used]
    if not w then
      w = make()
      self.list[self.used] = w
    end
    return w
  end
  function pool:Done()
    for i = self.used + 1, #self.list do
      self.list[i]:Hide()
      self.list[i].model = nil
    end
    self.used = 0
  end
  return pool
end

-- Lays one model row at y; returns its height.
local function PaintRow(m, y)
  local r = ui.rows:Get()
  r.model = m
  r:ClearAllPoints()
  r:SetPoint("TOPLEFT", 0, -y)
  r:SetPoint("RIGHT", ui.child, "RIGHT", 0, 0)
  local x = 4 + (m.depth or 0) * INDENT
  local ar, ag, ab = Skin:Accent()
  r.bar:SetShown(m.mark == true)
  r.bar:SetColorTexture(ar, ag, ab, 1)
  if m.kind == "head" then
    r.bg:SetColorTexture(1, 1, 1, 0.05)
  else
    r.bg:SetColorTexture(0, 0, 0, 0)
  end
  r.pin:SetShown(m.teacher ~= nil and m.teacher.spawn ~= nil)
  local h = ROW_H
  if m.kind == "note" then
    r.icon:Hide()
    r.text:Hide()
    r.right:Hide()
    r.note:Show()
    r.note:ClearAllPoints()
    r.note:SetPoint("TOPLEFT", x, -3)
    r.note:SetWidth(ui.bodyW - x - 4)
    r.note:SetText(m.text or "")
    local c = m.color
    if c then
      r.note:SetTextColor(c[1], c[2], c[3])
    else
      r.note:SetTextColor(0.6, 0.6, 0.6)
    end
    h = math.ceil((r.note:GetStringHeight() or 12) + 6)
  else
    r.note:Hide()
    r.text:Show()
    r.right:Show()
    if m.icon then
      r.icon:SetTexture(m.icon)
      r.icon:ClearAllPoints()
      r.icon:SetPoint("LEFT", x, 0)
      r.icon:Show()
      x = x + 18
    else
      r.icon:Hide()
    end
    local sign = m.key and (open[m.key] and "- " or "+ ") or ""
    r.text:ClearAllPoints()
    r.text:SetPoint("LEFT", x, 0)
    r.text:SetText(sign .. (m.text or ""))
    if m.kind == "head" then
      r.text:SetTextColor(Skin:TitleColor())
    elseif m.dim then
      r.text:SetTextColor(0.6, 0.6, 0.6)
    else
      r.text:SetTextColor(1, 1, 1)
    end
    r.right:ClearAllPoints()
    r.right:SetPoint("RIGHT", r.pin:IsShown() and -20 or -4, 0)
    r.right:SetText(m.right or "")
    local c = m.color or GREY
    r.right:SetTextColor(c[1], c[2], c[3])
    local rw = math.min(r.right:GetStringWidth() or 0, ui.bodyW * 0.55)
    r.right:SetWidth(rw + 2)
    r.text:SetPoint("RIGHT", r.right, "LEFT", -6, 0)
  end
  r:SetHeight(h)
  r:Show()
  return h
end

-------------------------------------------------------------------------------
-- Models
-------------------------------------------------------------------------------

local function Add(list, m)
  list[#list + 1] = m
  return m
end

local function RankTip(ability, r)
  return function(tt)
    local p = P()
    local a = p.D.ABILITIES[ability]
    tt:SetText(p.RankName(ability, r.rank), 1, 1, 1)
    if r.effect then
      tt:AddLine(r.effect, 1, 0.82, 0, true)
    end
    if a.cost then
      tt:AddLine(a.cost, 0.8, 0.8, 0.8)
    end
    tt:AddLine(("Usable at pet level %s · %s TP"):format(r.petLevel or "?", r.tp or "?"), 0.8, 0.8, 0.8)
    local src = p.Source(r)
    if src == "trainer" then
      tt:AddLine("Learned at a pet trainer.", 0.45, 0.75, 1, true)
    elseif src == "tame" then
      tt:AddLine(("Learned by taming one of %d beasts (Petopia)."):format(#r.teachers), 0.45, 0.75, 1, true)
    else
      tt:AddLine("No known source yet (Petopia).", 0.6, 0.6, 0.6, true)
    end
    tt:AddLine(p.KnownRank(ability) >= r.rank and "You know this rank." or "You don't know this rank yet.",
      0.6, 0.6, 0.6)
  end
end

local function TeacherTip(t)
  return function(tt)
    local p = P()
    local b = t.beast
    local lvl, tags, zone = p.BeastLine(b)
    tt:SetText(b.name, 1, 1, 1)
    tt:AddLine(("%s · level %s%s"):format(p.FamilyName(b.family), lvl, tags ~= "" and (" " .. tags) or ""),
      0.8, 0.8, 0.8)
    tt:AddLine(zone .. (t.yards and (" · " .. p.Distance(t.yards)) or ""), 0.8, 0.8, 0.8)
    if not t.tameable then
      tt:AddLine(("Too high to tame yet: you need level %d."):format(b.min or 0), 1, 0.4, 0.3)
    end
    local list = p.Teaches(t.id) or {}
    local names = {}
    for _, x in ipairs(list) do
      names[#names + 1] = p.RankName(x.ability, x.rank)
    end
    tt:AddLine("Teaches " .. table.concat(names, ", "), 1, 0.82, 0, true)
    if t.spawn then
      tt:AddLine("Click or the map icon: map pin at the nearest spawn", 0.5, 0.5, 0.5, true)
    else
      tt:AddLine("No map position known (QuestieDB doesn't list its spawns)", 0.5, 0.5, 0.5, true)
    end
  end
end

local function AddTeachers(list, ability, r, depth, here)
  local p = P()
  local teachers = p.Teachers(r, here)
  for i = 1, math.min(#teachers, MAX_LISTED) do
    local t = teachers[i]
    local lvl, tags, zone = p.BeastLine(t.beast)
    local right = t.yards and p.Distance(t.yards) or zone
    Add(list, { depth = depth, text = ("%s (%s%s)"):format(t.beast.name, lvl, tags ~= "" and (", " .. tags) or ""),
      right = right, color = t.tameable and BLUE or RED, dim = not t.tameable, teacher = t, tip = TeacherTip(t) })
  end
  local more = #teachers - MAX_LISTED
  local hidden = p.HiddenTeachers(r)
  if more > 0 or hidden > 0 then
    local parts = {}
    if more > 0 then
      parts[#parts + 1] = ("+%d more (/arl pet where %s %d)"):format(more, ability, r.rank)
    end
    if hidden > 0 then
      parts[#parts + 1] = ("%d above your level"):format(hidden)
    end
    Add(list, { kind = "note", depth = depth, text = table.concat(parts, " · ") })
  elseif #teachers == 0 then
    Add(list, { kind = "note", depth = depth, text = hidden > 0
      and ("All %d teachers are above your level."):format(hidden) or "No teacher listed." })
  end
end

local STATE = {
  ok = { "has it", GREEN },
  train = { "teach it", GOLD },
  trainer = { "pet trainer", GOLD },
  tame = { "tame to learn", BLUE },
  unknown = { "no known source", GREY },
  none = { "not yet", GREY },
}

local function PetModel(list)
  local p = P()
  if not p.IsHunter() then
    Add(list, { kind = "note", text = "The Pet Helper is for hunters. The Abilities and Families tabs still show "
      .. "what every pet can learn." })
    return
  end
  local pet = p.Pet() or p.ReadPet()
  if not pet then
    Add(list, { kind = "note", text = "Call your pet to see what it can learn. The Abilities tab lists every rank "
      .. "and where to tame it." })
    return
  end
  if not pet.family then
    Add(list, { kind = "note", text = ("%s's family (%s) isn't one Petopia lists."):format(pet.name,
      pet.familyName or "?") })
    return
  end
  Add(list, { kind = "head", icon = "Interface\\Icons\\" .. (p.D.FAMILIES[pet.family].icon or "INV_Misc_QuestionMark"),
    text = ("%s · %s level %d"):format(pet.name, p.FamilyName(pet.family), pet.level),
    right = pet.tp and ("%d TP left"):format(pet.tp) or nil, color = GOLD })
  if not p.HasSeenTrainer() then
    Add(list, { kind = "note", color = GOLD, text = "Talk to a pet trainer once (the Beast Training list) so ARL "
      .. "knows which ranks you've learned. Until then every rank counts as new." })
  end
  local here = p.Here()
  for _, row in ipairs(p.Plan(pet)) do
    local a = p.D.ABILITIES[row.ability]
    local st = STATE[row.state] or STATE.none
    local best = row.best
    local right = st[1]
    if row.state == "train" and best and best.tp then
      right = ("teach it · %d TP"):format(best.tp)
    elseif row.state == "none" and row.next then
      right = ("from pet level %d"):format(row.next.petLevel or 0)
    end
    local key = row.state == "tame" and ("pet:" .. row.ability) or nil
    Add(list, { icon = p.Icon(row.ability), text = best and p.RankName(row.ability, best.rank) or a.name,
      right = right, color = st[2], key = key, mark = row.state == "train",
      tip = function(tt)
        if best then
          RankTip(row.ability, best)(tt)
        else
          tt:SetText(a.name, 1, 1, 1)
        end
        tt:AddLine(("%s has rank %d; you know rank %d."):format(pet.name, row.petRank, row.known), 0.8, 0.8, 0.8)
        if row.next then
          tt:AddLine(("Next: rank %d at pet level %d."):format(row.next.rank, row.next.petLevel or 0), 0.6, 0.6, 0.6)
        end
        if key then
          tt:AddLine("Click: the nearest beasts that teach it", 0.5, 0.5, 0.5)
        end
      end })
    if key and open[key] and best then
      AddTeachers(list, row.ability, best, 1, here)
    end
  end
end

local function AbilitiesModel(list)
  local p = P()
  local D = p.D
  local here
  for _, ability in ipairs(D.ORDER) do
    local a = D.ABILITIES[ability]
    local known = p.KnownRank(ability)
    local key = "ab:" .. ability
    Add(list, { icon = p.Icon(ability), text = a.name, key = key,
      right = ("%d / %d"):format(known, #a.ranks), color = known >= #a.ranks and GREEN or GREY,
      tip = function(tt)
        tt:SetText(a.name, 1, 1, 1)
        if a.desc then
          tt:AddLine(a.desc, 1, 0.82, 0, true)
        end
        if a.cost then
          tt:AddLine(a.cost, 0.8, 0.8, 0.8)
        end
        local fams = {}
        for _, fam in ipairs(a.families or {}) do
          fams[#fams + 1] = p.FamilyName(fam, true)
        end
        tt:AddLine(#fams > 0 and ("Learned by " .. table.concat(fams, ", ")) or "Every family learns it", 0.8, 0.8,
          0.8, true)
        tt:AddLine(("You know rank %d of %d."):format(known, #a.ranks), 0.6, 0.6, 0.6)
      end })
    if open[key] then
      for _, r in ipairs(a.ranks) do
        local have = known >= r.rank
        if not (have and F().db.onlyMissing) then
          local src = p.Source(r)
          local rkey = src == "tame" and ("rk:" .. ability .. r.rank) or nil
          local right
          if have then
            right = "known"
          elseif src == "trainer" then
            right = "pet trainer"
          elseif src == "tame" then
            right = ("%d beasts"):format(#r.teachers)
          else
            right = "no known source"
          end
          Add(list, { depth = 1, text = ("Rank %d · pet %s · %s TP"):format(r.rank, r.petLevel or "?", r.tp or "?"),
            right = right, color = have and GREEN or (src == "tame" and BLUE or GREY), key = rkey,
            tip = RankTip(ability, r) })
          if rkey and open[rkey] then
            here = here or p.Here()
            AddTeachers(list, ability, r, 2, here)
          end
        end
      end
    end
  end
end

local FOREVER = {
  fox = "New in Forever.",
  corehound = "In the game's data, but nobody has found a tameable one yet (what it learns comes from the "
    .. "ability lists).",
  birdofprey = "Owls belong here in Forever.",
}

local function FamiliesModel(list)
  local p = P()
  local D = p.D
  Add(list, { kind = "note", text = "Forever: you keep three pets (two in the stable), a tamed pet stays at its "
    .. "level, there are no exotic families. To learn a rank from a beast, tame it, then let it fight until "
    .. "the game says you learned it." })
  local mine = p.Pet() and p.Pet().family
  for _, fam in ipairs({ "bat", "bear", "birdofprey", "boar", "carrionbird", "cat", "corehound", "crab", "crocolisk",
    "fox", "gorilla", "hyena", "raptor", "scorpid", "spider", "tallstrider", "turtle", "windserpent", "wolf" }) do
    local f = D.FAMILIES[fam]
    if f then
      local key = "fam:" .. fam
      Add(list, { icon = f.icon and ("Interface\\Icons\\" .. f.icon), text = f.name, key = key, mark = fam == mine,
        right = f.role, color = f.role == "Offense" and RED or (f.role == "Defense" and BLUE or GOLD),
        tip = function(tt)
          tt:SetText(f.name, 1, 1, 1)
          if f.role then
            tt:AddLine(("Best at: %s"):format(f.role == "General" and "a bit of everything" or f.role:lower()),
              0.8, 0.8, 0.8)
          end
          if f.diet then
            tt:AddLine("Eats " .. table.concat(f.diet, ", "), 0.8, 0.8, 0.8, true)
          end
          tt:AddLine("Click: what it learns", 0.5, 0.5, 0.5)
        end })
      if open[key] then
        local function Names(keys)
          local out = {}
          for _, k in ipairs(keys or {}) do
            out[#out + 1] = D.ABILITIES[k] and D.ABILITIES[k].name or k
          end
          return table.concat(out, ", ")
        end
        local text = "Active: " .. Names(f.active) .. "\nPassive: " .. Names(f.passive)
        if f.diet then
          text = text .. "\nEats: " .. table.concat(f.diet, ", ")
        end
        if FOREVER[fam] then
          text = text .. "\n" .. FOREVER[fam]
        end
        Add(list, { kind = "note", depth = 1, text = text, color = { 0.85, 0.85, 0.85 } })
      end
    end
  end
end

-------------------------------------------------------------------------------
-- Building
-------------------------------------------------------------------------------

local TABS = {
  { key = "pet", label = "My pet", width = 60, tip = "Your pet's abilities: what to teach it and what to learn" },
  { key = "abilities", label = "Abilities", width = 64, tip = "Every ability, its ranks and the beasts that teach them" },
  { key = "families", label = "Families", width = 62, tip = "What each family is good at, learns and eats" },
}

local function Build()
  local f = F()
  frame = ARLE.UI.Window:New({
    name = "ARLEPetHelperFrame", title = "Pet Helper", width = WIDTH, height = 360, icon = "SignSpec",
    dock = { id = "PetHelper", fixed = true },
    folded = function()
      return F().char.folded and true or false
    end,
    onFold = function(folded)
      F().char.folded = folded or nil
      UI.Paint()
    end,
    store = f.char, key = "position", point = { "CENTER", UIParent, "CENTER", -360, 60 }, escClose = true,
  })
  ui = {}
  local c = frame.content
  frame:AddSign("PanelSettings", { "Settings", "The Pet Helper's settings in /arl" }, function()
    ARLE:Open(f.id)
  end)
  local bar = CreateFrame("Frame", nil, c)
  bar:SetPoint("TOPLEFT", 0, 0)
  bar:SetPoint("RIGHT")
  bar:SetHeight(BAR_H - 2)
  ui.tabs = Kit.FilterButtons(bar, TABS, function()
    return tab
  end, function(key)
    tab = key
    ui.scroll:SetVerticalScroll(0)
    UI.Paint()
  end)
  local scroll, child = Kit.Scroll(c)
  scroll:SetPoint("TOPLEFT", 0, -BAR_H)
  scroll:SetPoint("BOTTOMRIGHT", -SCROLLBAR, 0)
  ui.scroll, ui.child = scroll, child
  ui.bodyW = WIDTH - 12 - SCROLLBAR
  child:SetWidth(ui.bodyW)
  ui.rows = Pool(function()
    return MakeRow(child)
  end)
end

-------------------------------------------------------------------------------
-- Painting
-------------------------------------------------------------------------------

function UI.Paint()
  if not (frame and frame:IsShown()) then
    return
  end
  local f = F()
  frame:SetScale(math.max(0.5, (tonumber(f.db.scale) or 100) / 100))
  local folded = f.char.folded and true or false
  frame.content:SetShown(not folded)
  if folded then
    frame:SetHeight(frame:FoldedHeight())
    return
  end
  ui.tabs.Paint()
  local list = {}
  if tab == "abilities" then
    AbilitiesModel(list)
  elseif tab == "families" then
    FamiliesModel(list)
  else
    PetModel(list)
  end
  Add(list, { kind = "note", text = "Data: " .. P().D.SOURCE, color = { 0.45, 0.45, 0.45 } })
  local y = 0
  for _, m in ipairs(list) do
    y = y + PaintRow(m, y) + 1
  end
  ui.rows:Done()
  ui.child:SetHeight(math.max(y, 1))
  local maxH = tonumber(f.db.maxHeight) or 460
  local chrome = ARLE.UI.Window.HEADER_H + 4 + BAR_H + 10
  frame:SetHeight(math.floor(math.min(chrome + y, math.max(maxH, chrome + 60))))
end

function UI.Show()
  if not frame then
    Build()
  end
  frame:Show()
  UI.Paint()
end

function UI.Hide()
  if frame then
    frame:Hide()
  end
end

function UI.IsShown()
  return frame ~= nil and frame:IsShown()
end

function UI.Place()
  if frame then
    frame:RestorePosition()
  end
end
