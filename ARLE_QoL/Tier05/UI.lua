-- Tier 0.5 Guide: the window (ARLE.UI.Window, in the theme).
--
--   [stage tiles: ready, bracers, belt+gloves, boots+legs+shoulders, helm+chest]  12/29 ▬▬▬
--   [icon] Step name
--          [state] [cost] [group]
--   [<] [>] [Steps] [Now]                                           step 7 of 29
--   one line: what this step is
--   Quest log: the live objectives (while it's in the log)
--   tips: icon, short line, have / need or a check; a click unfolds the details,
--         the map icon puts a map pin there; the next thing to do has the accent bar
--
-- Pictures and numbers in the rows, explanations in the tooltips and the
-- unfolded details (the Dungeon Helper's look). The widgets mirror the Dungeon
-- Helper's (ARLE_DungeonJournal/Shared.lua) because that pack may not be
-- loaded. The body scrolls past the "Tallest it gets" setting.
local _, ns = ...
local ARLE = _G.ARLExtensions
if not ARLE then
  return
end
local Kit, Skin, Lib = ARLE.UI.Kit, ARLE.Skin, ARLE.Lib
local Items = Lib.Items
local T = ns.Tier05

local WIDTH = 320
local STAGE_PIC = 26
local HEAD_PIC = 36
local ROW_H = 20
local TOP_H = 104       -- stage strip + header + nav, above the scrolling body
local SCROLLBAR = 16
local READY = "Interface\\RaidFrame\\ReadyCheck-Ready"
local NOT_READY = "Interface\\RaidFrame\\ReadyCheck-NotReady"
local PIN = "Interface\\Icons\\INV_Misc_Map_01"
local GREEN, GOLD, GREY, RED, BLUE = { 0.4, 1, 0.45 }, { 1, 0.82, 0 }, { 0.6, 0.6, 0.6 }, { 1, 0.35, 0.3 },
  { 0.45, 0.75, 1 }

local UI = {}
ns.Tier05UI = UI

local frame, ui
local expanded = {} -- "<step key>:<tip index>" -> true

local function G()
  return ns.Tier05Guide
end

local function F()
  return ns.Tier05Guide.F
end

-------------------------------------------------------------------------------
-- Widgets (the Dungeon Helper's look)
-------------------------------------------------------------------------------

local EDGES = {
  { "TOPLEFT", "TOPRIGHT", false }, { "BOTTOMLEFT", "BOTTOMRIGHT", false },
  { "TOPLEFT", "BOTTOMLEFT", true }, { "TOPRIGHT", "BOTTOMRIGHT", true },
}

local function SetEdge(f, r, g, b, a)
  for _, t in ipairs(f.edge) do
    t:SetColorTexture(r, g, b, a or 1)
  end
end

local function Edge(f)
  f.edge = {}
  for i, e in ipairs(EDGES) do
    local t = f:CreateTexture(nil, "OVERLAY")
    t:SetPoint(e[1])
    t:SetPoint(e[2])
    if e[3] then
      t:SetWidth(1)
    else
      t:SetHeight(1)
    end
    f.edge[i] = t
  end
  SetEdge(f, 0, 0, 0, 1)
end

-- A framed picture with a corner mark.
local function Pic(parent, size, button)
  local p = CreateFrame(button and "Button" or "Frame", nil, parent)
  p:SetSize(size, size)
  p.back = p:CreateTexture(nil, "BACKGROUND")
  p.back:SetAllPoints()
  p.back:SetColorTexture(0, 0, 0, 0.6)
  p.tex = p:CreateTexture(nil, "ARTWORK")
  p.tex:SetPoint("TOPLEFT", 1, -1)
  p.tex:SetPoint("BOTTOMRIGHT", -1, 1)
  Edge(p)
  p.corner = p:CreateTexture(nil, "OVERLAY", nil, 2)
  local c = math.max(math.floor(size * 0.5), 10)
  p.corner:SetSize(c, c)
  p.corner:SetPoint("BOTTOMRIGHT", 3, -3)
  p.corner:Hide()
  return p
end

local function SetPic(p, spec)
  local tex, item = G().Icon(spec)
  p.tex:SetTexture(tex)
  local trim = item or (type(tex) == "string" and tex:find("Icons\\")) or type(tex) == "number"
  if trim then
    p.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  else
    p.tex:SetTexCoord(0, 1, 0, 1)
  end
  return item
end

local function Badge(parent)
  local b = CreateFrame("Frame", nil, parent)
  b:SetHeight(15)
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints()
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetSize(11, 11)
  b.icon:SetPoint("LEFT", 3, 0)
  b.text = Kit.Text(b, "GameFontHighlightSmall")
  b.text:SetWordWrap(false)
  b:EnableMouse(true)
  F():Script(b, "OnEnter", function(self)
    if self.tip then
      Kit.SimpleTooltip(self, self.tip[1], self.tip[2])
    end
  end)
  F():Script(b, "OnLeave", GameTooltip_Hide)
  return b
end

-- spec = { text, color, icon, tip = { title, text } }; returns its width.
local function PaintBadge(b, spec)
  local c = spec.color or GREY
  b.bg:SetColorTexture(c[1], c[2], c[3], 0.16)
  b.text:SetTextColor(c[1], c[2], c[3])
  b.text:SetText(spec.text or "")
  b.text:ClearAllPoints()
  if spec.icon then
    b.icon:SetTexture(spec.icon)
    b.icon:Show()
    b.text:SetPoint("LEFT", b.icon, "RIGHT", 2, 0)
  else
    b.icon:Hide()
    b.text:SetPoint("LEFT", 5, 0)
  end
  local w = math.ceil((b.text:GetStringWidth() or 20) + (spec.icon and 20 or 10))
  b:SetWidth(w)
  b.tip = spec.tip
  b:Show()
  return w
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
    end
    self.used = 0
  end
  return pool
end

local function Bar(parent)
  local b = CreateFrame("Frame", nil, parent)
  b:SetHeight(4)
  b.back = b:CreateTexture(nil, "BACKGROUND")
  b.back:SetAllPoints()
  b.back:SetColorTexture(1, 1, 1, 0.1)
  b.fill = b:CreateTexture(nil, "ARTWORK")
  b.fill:SetPoint("TOPLEFT")
  b.fill:SetPoint("BOTTOMLEFT")
  return b
end

local function SetBar(b, value, max, width)
  local frac = (max and max > 0) and math.min(math.max(value / max, 0), 1) or 0
  local r, g, bl = Skin:Accent()
  b.fill:SetColorTexture(r, g, bl, 0.9)
  b.fill:SetWidth(math.max(width * frac, 0.01))
  b.fill:SetShown(frac > 0)
end

-------------------------------------------------------------------------------
-- Tooltips and clicks
-------------------------------------------------------------------------------

local function TipTooltip(row)
  local tip = row.tip
  if not tip then
    return
  end
  local g = G()
  GameTooltip:SetOwner(row, Kit.TooltipSide(row))
  local item = g.TipItem(tip)
  if item then
    GameTooltip:SetItemByID(item)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(tip.text, 1, 0.82, 0, true)
  else
    GameTooltip:SetText(tip.text or "", 1, 1, 1, 1, true)
  end
  local more = tip.more
  if more then
    GameTooltip:AddLine(more, 0.85, 0.85, 0.85, true)
  end
  local place = g.Place(tip)
  if place then
    GameTooltip:AddLine(("%s (%.0f, %.0f)"):format(place.label or "", place.x, place.y), 0.6, 0.8, 1, true)
  end
  local hint = "Click: details"
  if place then
    hint = hint .. " · Map icon or right-click: map pin"
  end
  if item then
    hint = hint .. " · Shift-click: link"
  end
  GameTooltip:AddLine(hint, 0.5, 0.5, 0.5, true)
  GameTooltip:Show()
end

local function TipClick(row, button)
  local tip, g = row.tip, G()
  if not tip then
    return
  end
  local item = g.TipItem(tip)
  if IsShiftKeyDown() and item then
    local link = Items.Link(item)
    if not (ChatEdit_InsertLink and ChatEdit_InsertLink(link)) and ChatFrame_OpenChat then
      ChatFrame_OpenChat(link)
    end
    return
  end
  if button == "RightButton" then
    g.Pin(tip)
    return
  end
  expanded[row.key] = not expanded[row.key] or nil
  UI.Paint()
end

local function StepMenu(owner)
  local g = G()
  if not (MenuUtil and MenuUtil.CreateContextMenu) then
    g.Show(g.Shown() + 1) -- no menu on this client: step on
    return
  end
  local states = g.States()
  local shownIndex = g.Shown()
  MenuUtil.CreateContextMenu(owner, function(_, root)
    local stage = -1
    for i, step in ipairs(T.STEPS) do
      if step.stage ~= stage then
        stage = step.stage
        root:CreateTitle(T.STAGES[stage].name)
      end
      local st = states[i]
      local mark = st.done and ("|T" .. READY .. ":12|t ") or (st.inLog and "|cffffd100> |r" or "    ")
      root:CreateRadio(mark .. g.StepName(step), function()
        return i == shownIndex
      end, function()
        ARLE.Debug.Call(F(), g.Show, i)
      end)
    end
  end)
end

-------------------------------------------------------------------------------
-- Building
-------------------------------------------------------------------------------

local function MakeRow(parent)
  local r = CreateFrame("Button", nil, parent)
  r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  r.bg = r:CreateTexture(nil, "BACKGROUND")
  r.bg:SetAllPoints()
  r.bar = r:CreateTexture(nil, "ARTWORK")
  r.bar:SetWidth(2)
  r.bar:SetPoint("TOPLEFT")
  r.bar:SetPoint("BOTTOMLEFT")
  r.icon = Pic(r, 16)
  r.icon:SetPoint("TOPLEFT", 5, -2)
  r.text = Kit.Text(r, "GameFontHighlightSmall")
  r.text:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 6, -2)
  r.text:SetWordWrap(true)
  r.state = Kit.Text(r, "GameFontHighlightSmall")
  r.state:SetJustifyH("RIGHT")
  r.state:SetPoint("TOPRIGHT", -22, -5)
  r.check = r:CreateTexture(nil, "OVERLAY")
  r.check:SetSize(14, 14)
  r.check:SetPoint("TOPRIGHT", -22, -3)
  r.pin = CreateFrame("Button", nil, r)
  r.pin:SetSize(14, 14)
  r.pin:SetPoint("TOPRIGHT", -4, -3)
  r.pin.tex = r.pin:CreateTexture(nil, "ARTWORK")
  r.pin.tex:SetAllPoints()
  r.pin.tex:SetTexture(PIN)
  r.pin.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  r.pin:SetHighlightTexture(PIN)
  r.more = Kit.Text(r, "GameFontDisableSmall")
  r.more:SetWordWrap(true)
  r.more:SetPoint("TOPLEFT", r.text, "BOTTOMLEFT", 0, -3)
  r.hl = r:CreateTexture(nil, "HIGHLIGHT")
  r.hl:SetAllPoints()
  r.hl:SetColorTexture(1, 1, 1, 0.06)
  local f = F()
  f:Script(r, "OnClick", TipClick)
  f:Script(r, "OnEnter", TipTooltip)
  f:Script(r, "OnLeave", GameTooltip_Hide)
  f:Script(r.pin, "OnClick", function(self)
    G().Pin(self:GetParent().tip)
  end)
  f:Script(r.pin, "OnEnter", function(self)
    local p = G().Place(self:GetParent().tip)
    Kit.SimpleTooltip(self, "Map pin", p and ("%s (%.0f, %.0f)"):format(p.label or "", p.x, p.y))
  end)
  f:Script(r.pin, "OnLeave", GameTooltip_Hide)
  return r
end

local function Build()
  local f = F()
  frame = ARLE.UI.Window:New({
    name = "ARLETier05GuideFrame", title = "Tier 0.5", width = WIDTH, height = 320, icon = "PanelQuest",
    dock = { id = "Tier05Guide", fixed = true },
    folded = function()
      return F().char.folded and true or false
    end,
    onFold = function(folded)
      F().char.folded = folded or nil
      UI.Paint()
    end,
    store = f.char, key = "position", point = { "CENTER", UIParent, "CENTER", 360, 60 }, escClose = true,
  })
  ui = {}
  local c = frame.content
  local innerW = WIDTH - 12

  -- Settings: Leveling BiS's cog sign left of the close cross.
  frame:AddSign("PanelSettings", { "Settings", "The guide's settings in /arl" }, function()
    ARLE:Open(f.id)
  end)

  -- Stage tiles.
  ui.stages = {}
  for s = 0, 4 do
    local p = Pic(c, STAGE_PIC, true)
    p:SetPoint("TOPLEFT", s * (STAGE_PIC + 5), 0)
    p.stage = s
    p.hl = p:CreateTexture(nil, "HIGHLIGHT")
    p.hl:SetAllPoints()
    p.hl:SetColorTexture(1, 1, 1, 0.12)
    f:Script(p, "OnClick", function(self)
      UI.GoStage(self.stage)
    end)
    f:Script(p, "OnEnter", function(self)
      UI.StageTooltip(self)
    end)
    f:Script(p, "OnLeave", GameTooltip_Hide)
    ui.stages[s] = p
  end
  local barLeft = 5 * (STAGE_PIC + 5) + 6
  ui.progress = Kit.Text(c, "GameFontHighlightSmall")
  ui.progress:SetPoint("TOPLEFT", barLeft, -3)
  ui.progress:SetPoint("RIGHT", 0, 0)
  ui.progress:SetWordWrap(false)
  ui.bar = Bar(c)
  ui.bar:SetPoint("TOPLEFT", barLeft, -18)
  ui.bar:SetPoint("RIGHT", -2, 0)
  ui.barWidth = innerW - barLeft - 2

  -- Header: picture, name, badges (the mouse wheel steps through).
  local head = CreateFrame("Frame", nil, c)
  head:SetPoint("TOPLEFT", 0, -(STAGE_PIC + 6))
  head:SetPoint("RIGHT")
  head:SetHeight(HEAD_PIC + 4)
  head.bg = head:CreateTexture(nil, "BACKGROUND")
  head.bg:SetAllPoints()
  head:EnableMouseWheel(true)
  f:Script(head, "OnMouseWheel", function(_, delta)
    G().Show(G().Shown() - delta)
  end)
  ui.head = head
  ui.pic = Pic(head, HEAD_PIC)
  ui.pic:SetPoint("LEFT", 2, 0)
  ui.pic:EnableMouse(true)
  f:Script(ui.pic, "OnEnter", function(self)
    if self.item then
      GameTooltip:SetOwner(self, Kit.TooltipSide(self))
      GameTooltip:SetItemByID(self.item)
      GameTooltip:Show()
    end
  end)
  f:Script(ui.pic, "OnLeave", GameTooltip_Hide)
  ui.name = Kit.Text(head, "GameFontNormal")
  ui.name:SetPoint("TOPLEFT", ui.pic, "TOPRIGHT", 8, -2)
  ui.name:SetPoint("RIGHT", -4, 0)
  ui.name:SetWordWrap(false)
  ui.badges = Pool(function()
    return Badge(head)
  end)

  -- Navigation.
  local navY = -(STAGE_PIC + 6 + HEAD_PIC + 4 + 5)
  ui.prev = Kit.SmallButton(c, "<", 22)
  ui.prev:SetPoint("TOPLEFT", 0, navY)
  f:Script(ui.prev, "OnClick", function()
    G().Show(G().Shown() - 1)
  end)
  Kit.Tip(ui.prev, "Previous step")
  ui.next = Kit.SmallButton(c, ">", 22)
  ui.next:SetPoint("LEFT", ui.prev, "RIGHT", 2, 0)
  f:Script(ui.next, "OnClick", function()
    G().Show(G().Shown() + 1)
  end)
  Kit.Tip(ui.next, "Next step")
  ui.list = Kit.SmallButton(c, "Steps", 50)
  ui.list:SetPoint("LEFT", ui.next, "RIGHT", 4, 0)
  f:Script(ui.list, "OnClick", function(self)
    StepMenu(self)
  end)
  Kit.Tip(ui.list, "All steps", "Jump to any step of the chain.")
  ui.now = Kit.SmallButton(c, "Now", 40)
  ui.now:SetPoint("LEFT", ui.list, "RIGHT", 2, 0)
  f:Script(ui.now, "OnClick", function()
    G().Follow()
  end)
  Kit.Tip(ui.now, "Back to where you are", "The quest in your log, or the next one to pick up.")
  ui.count = Kit.Text(c, "GameFontDisableSmall")
  ui.count:SetPoint("RIGHT", c, "TOPRIGHT", -2, navY - 8)
  ui.count:SetJustifyH("RIGHT")

  -- Body.
  local scroll, child = Kit.Scroll(c)
  scroll:SetPoint("TOPLEFT", 0, -TOP_H)
  scroll:SetPoint("BOTTOMRIGHT", -SCROLLBAR, 0)
  ui.scroll, ui.child = scroll, child
  ui.bodyW = innerW - SCROLLBAR
  child:SetWidth(ui.bodyW)
  ui.sum = Kit.Text(child, "GameFontHighlightSmall")
  ui.sum:SetWordWrap(true)
  ui.objHead = Kit.Text(child, "GameFontNormalSmall")
  ui.objLines = Pool(function()
    local fs = Kit.Text(child, "GameFontHighlightSmall")
    fs:SetWordWrap(true)
    return fs
  end)
  ui.rows = Pool(function()
    return MakeRow(child)
  end)
end

-------------------------------------------------------------------------------
-- Painting
-------------------------------------------------------------------------------

local function StageSteps(stage)
  local out = {}
  for i, step in ipairs(T.STEPS) do
    if step.stage == stage then
      out[#out + 1] = i
    end
  end
  return out
end

function UI.GoStage(stage)
  local g = G()
  local states = g.States()
  local list = StageSteps(stage)
  for _, i in ipairs(list) do
    if not states[i].done then
      g.Show(i)
      return
    end
  end
  g.Show(list[1] or 1)
end

local function StageIcon(stage)
  if stage == 0 then
    return "level"
  end
  return "piece:" .. T.STAGES[stage].slots[1]
end

function UI.StageTooltip(p)
  local g = G()
  local stage = T.STAGES[p.stage]
  local states = g.States()
  local done, total = 0, 0
  for _, i in ipairs(StageSteps(p.stage)) do
    total = total + 1
    done = done + (states[i].done and 1 or 0)
  end
  GameTooltip:SetOwner(p, "ANCHOR_BOTTOM")
  GameTooltip:SetText(stage.name, 1, 1, 1)
  if p.stage == 0 then
    GameTooltip:AddLine("Level, Tier 0 pieces, keys, reputation and gold before you start.", 0.85, 0.85, 0.85, true)
  else
    local pieces = {}
    for _, slot in ipairs(stage.slots) do
      pieces[#pieces + 1] = T.SLOTS[slot]:lower()
    end
    GameTooltip:AddLine(("Turns your Tier 0 %s into Tier 0.5."):format(table.concat(pieces, ", ")), 0.85, 0.85,
      0.85, true)
    GameTooltip:AddLine(("%d of %d quests done"):format(done, total), 0.6, 0.8, 1)
  end
  GameTooltip:Show()
end

-- The header's badges for step i.
local function StateBadges(i, step, st)
  local g = G()
  local list = {}
  local level = g.Level()
  if step.prep then
    if level < g.START_LEVEL then
      list[#list + 1] = { text = ("Level %d / %d"):format(level, g.START_LEVEL), color = RED,
        tip = { "Not yet", ("The chain starts at level %d."):format(g.START_LEVEL) } }
    else
      list[#list + 1] = { text = st.done and "Started" or "You can start", color = GREEN }
    end
  elseif st.inLog and st.ready then
    list[#list + 1] = { text = "Ready to turn in", color = GREEN, icon = T.ICON.active }
  elseif st.inLog then
    list[#list + 1] = { text = "In your log", color = GOLD, icon = T.ICON.active }
  elseif st.done then
    list[#list + 1] = { text = "Done", color = GREY, icon = READY,
      tip = st.assumed and { "Done", "Counted done because a later step is done or in your log." } or nil }
  elseif level < g.START_LEVEL then
    list[#list + 1] = { text = ("Level %d"):format(g.START_LEVEL), color = RED, icon = NOT_READY }
  else
    local prev = g.States()[i - 1]
    if not prev or prev.done or T.STEPS[i - 1].prep then
      list[#list + 1] = { text = "Pick it up next", color = BLUE, icon = T.ICON.available }
    else
      list[#list + 1] = { text = "Later", color = GREY }
    end
  end
  if step.cost then
    list[#list + 1] = { text = Lib.FormatMoney and Lib.FormatMoney(step.cost) or (step.cost / 10000 .. "g"),
      color = GOLD, tip = { "Gold", "Paid to an NPC during this step." } }
  end
  if step.group then
    local solo = step.group == "solo"
    list[#list + 1] = { text = solo and "Solo" or (step.group .. " players"), color = solo and GREY or BLUE,
      icon = T.ICON.group,
      tip = { "Group", solo and "You can do this alone." or ("Bring about %d players."):format(step.group) } }
  end
  return list
end

local function PaintTop(i, step, st)
  local g = G()
  local states = g.States()
  local ar, ag, ab = Skin:Accent()
  local curStage = step.stage
  for s = 0, 4 do
    local p = ui.stages[s]
    SetPic(p, StageIcon(s))
    local list, all, any = StageSteps(s), true, false
    for _, k in ipairs(list) do
      all = all and states[k].done
      any = any or states[k].done or states[k].inLog
    end
    if all then
      p.corner:SetTexture(READY)
      p.corner:Show()
    else
      p.corner:Hide()
    end
    p.tex:SetDesaturated(not (all or any or s == curStage))
    if s == curStage then
      SetEdge(p, ar, ag, ab, 1)
    else
      SetEdge(p, 0, 0, 0, 1)
    end
  end
  local done, total = g.Progress()
  ui.progress:SetText(("%s  |cffffffff%d/%d|r"):format(g.Set().name, done, total))
  SetBar(ui.bar, done, total, ui.barWidth)

  ui.head.bg:SetColorTexture(ar, ag, ab, 0.07)
  ui.pic.item = SetPic(ui.pic, step.icon)
  local v, known = g.Variant(step, st)
  local name = g.StepName(step)
  if v then
    name = name .. ": " .. v.name .. (known and "" or "?")
  end
  ui.name:SetText(name)
  ui.name:SetTextColor(ar, ag, ab)
  if st.done then
    ui.pic.corner:SetTexture(READY)
    ui.pic.corner:Show()
  elseif st.inLog then
    ui.pic.corner:SetTexture(st.ready and T.ICON.active or T.ICON.available)
    ui.pic.corner:Show()
  else
    ui.pic.corner:Hide()
  end
  local prev
  for _, spec in ipairs(StateBadges(i, step, st)) do
    local b = ui.badges:Get()
    PaintBadge(b, spec)
    b:ClearAllPoints()
    if prev then
      b:SetPoint("LEFT", prev, "RIGHT", 4, 0)
    else
      b:SetPoint("BOTTOMLEFT", ui.pic, "BOTTOMRIGHT", 8, 1)
    end
    prev = b
  end
  ui.badges:Done()

  local cur = g.CurrentIndex()
  ui.prev:SetEnabled(i > 1)
  ui.next:SetEnabled(i < #T.STEPS)
  local nowFs = ui.now:GetFontString()
  if nowFs then
    if i ~= cur then
      nowFs:SetTextColor(ar, ag, ab)
    else
      nowFs:SetTextColor(0.6, 0.6, 0.6)
    end
  end
  ui.count:SetText(step.prep and "before the chain" or ("step %d of %d"):format(i - 1, #T.STEPS - 1))
end

local function PaintBody(i, step, st)
  local g = G()
  local w = ui.bodyW
  local y = 2
  ui.sum:ClearAllPoints()
  ui.sum:SetPoint("TOPLEFT", 4, -y)
  ui.sum:SetWidth(w - 8)
  ui.sum:SetText(step.sum or "")
  y = y + math.max(ui.sum:GetStringHeight() or 12, 12) + 6

  -- The quest's live objectives.
  local objs = g.Objectives(st)
  if objs and #objs > 0 then
    ui.objHead:ClearAllPoints()
    ui.objHead:SetPoint("TOPLEFT", 4, -y)
    ui.objHead:SetText("Quest log")
    local ar, ag, ab = Skin:Accent()
    ui.objHead:SetTextColor(ar, ag, ab)
    ui.objHead:Show()
    y = y + 14
    for _, o in ipairs(objs) do
      local fs = ui.objLines:Get()
      fs:ClearAllPoints()
      fs:SetPoint("TOPLEFT", 10, -y)
      fs:SetWidth(w - 16)
      fs:SetText((o.done and ("|T" .. READY .. ":12|t ") or "|cff999999- |r") .. o.text)
      if o.done then
        fs:SetTextColor(0.55, 0.9, 0.55)
      else
        fs:SetTextColor(1, 1, 1)
      end
      fs:Show()
      y = y + math.max(fs:GetStringHeight() or 12, 12) + 2
    end
    y = y + 4
  else
    ui.objHead:Hide()
  end
  ui.objLines:Done()

  -- Tips.
  local ar, ag, ab = Skin:Accent()
  local showDone = F().db.showDone ~= false
  local nextMarked = st.done
  for k, tip in ipairs(g.Tips(step, st)) do
    local done, have = g.TipDone(tip, st)
    if showDone or done ~= true or tip.kind then
      local r = ui.rows:Get()
      r.tip, r.key = tip, step.key .. ":" .. k
      local item = g.TipItem(tip)
      SetPic(r.icon, item or tip.icon or "tip")
      if item and Lib.QualityColor and C_Item and C_Item.GetItemQualityByID then
        local q = Lib.Call(C_Item.GetItemQualityByID, item)
        local qr, qg, qb = Lib.QualityColor(q or 1)
        SetEdge(r.icon, qr, qg, qb, 0.9)
      else
        SetEdge(r.icon, 0, 0, 0, 1)
      end
      local place = g.Place(tip)
      r.pin:SetShown(place ~= nil)
      -- right side: a check, or have / need
      local right = place and 22 or 4
      r.check:ClearAllPoints()
      r.check:SetPoint("TOPRIGHT", -right, -3)
      r.state:ClearAllPoints()
      r.state:SetPoint("TOPRIGHT", -right, -5)
      local stateW = 0
      if done == true then
        r.check:SetTexture(READY)
        r.check:Show()
        r.state:SetText("")
        stateW = 16
      elseif have ~= nil and tip.count and tip.count > 1 then
        r.check:Hide()
        r.state:SetText(("%d/%d"):format(have, tip.count))
        r.state:SetTextColor(have > 0 and 1 or 0.7, have > 0 and 0.82 or 0.7, have > 0 and 0 or 0.7)
        stateW = (r.state:GetStringWidth() or 20) + 4
      else
        r.check:Hide()
        r.state:SetText("")
      end
      local textW = w - 5 - 16 - 6 - right - stateW - 4
      r.text:SetWidth(textW)
      r.text:SetText(tip.text or "")
      if done == true then
        r.text:SetTextColor(0.6, 0.6, 0.6)
      else
        r.text:SetTextColor(1, 1, 1)
      end
      local h = math.max(r.text:GetStringHeight() or 12, 12) + 8
      local more = tip.more
      if expanded[r.key] and more then
        r.more:SetWidth(w - 5 - 16 - 6 - 6)
        r.more:SetText(more)
        r.more:Show()
        h = h + (r.more:GetStringHeight() or 12) + 3
      else
        r.more:Hide()
      end
      h = math.max(h, ROW_H)
      -- the first thing left to do gets the accent bar
      local isNext = not nextMarked and done ~= true and not tip.kind
      if isNext then
        nextMarked = true
      end
      r.bar:SetColorTexture(ar, ag, ab, 1)
      r.bar:SetShown(isNext)
      if isNext then
        r.bg:SetColorTexture(ar, ag, ab, 0.1)
      elseif tip.kind then
        r.bg:SetColorTexture(1, 1, 1, 0.03)
      else
        r.bg:SetColorTexture(0, 0, 0, 0)
      end
      r:ClearAllPoints()
      r:SetPoint("TOPLEFT", 0, -y)
      r:SetWidth(w)
      r:SetHeight(h)
      r:Show()
      y = y + h + 1
    end
  end
  ui.rows:Done()
  return y + 4
end

function UI.Paint()
  if not (frame and frame:IsShown()) then
    return
  end
  local g, f = G(), F()
  local i = g.Shown()
  local step = T.STEPS[i]
  local st = g.State(i)
  frame:SetScale(math.max(0.5, (tonumber(f.db.scale) or 100) / 100))
  frame:SetTitle("Tier 0.5 Guide")
  -- folded (a click on the title): the title band alone
  local folded = f.char.folded and true or false
  frame.content:SetShown(not folded)
  if folded then
    frame:SetHeight(frame:FoldedHeight())
    return
  end
  PaintTop(i, step, st)
  local bodyH = PaintBody(i, step, st)
  ui.child:SetHeight(bodyH)
  local maxH = tonumber(f.db.maxHeight) or 420
  local chrome = ARLE.UI.Window.HEADER_H + 4 + TOP_H + 6
  local h = math.min(chrome + bodyH, math.max(maxH, chrome + 60))
  frame:SetHeight(math.floor(h))
  if ui.lastStep ~= step.key then
    ui.lastStep = step.key
    ui.scroll:SetVerticalScroll(0)
  end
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
