-- The /arl window: an extension manager. Left, every feature grouped by
-- the addon it extends (a search box filters them); right, the selected
-- feature's status, notes and settings. Option types are listed in
-- Core/Options.lua; every widget comes from ARLE.UI.Kit, so the panel follows
-- the theme.
local _, ns = ...
local ARLE = ns.ARLE
local Skin = ARLE.Skin
local Kit = ARLE.UI.Kit
local L = ARLE.Lib

local WIDTH, HEIGHT = 680, 470
local PAD = 14                         -- the panes' distance from the window's sides
local GAP = 10                         -- between the list and the details
local FOOT = 42                        -- under the panes: the hint and Reload UI
local LIST_W = 240
local DETAILS_W = WIDTH - LIST_W - 60 -- scroll child width until laid out
local PANE_H = 260                     -- custom panes (Officer Tools)
local GROUP_H, ROW_H, CHILD_H = 24, 25, 22 -- (rows as Leveling BiS's slot rows)

local STATE_COLOR = {
  active = { 0.45, 0.9, 0.5 },
  off = { 0.6, 0.6, 0.6 },
  missing = { 1, 0.45, 0.45 },
  waiting = { 1, 0.75, 0.3 },
  conflict = { 1, 0.6, 0.2 },
  error = { 1, 0.3, 0.3 },
  pending = { 1, 0.75, 0.3 },
  locked = { 0.85, 0.3, 0.3 },
}
local FIELD_H, ITEM_H = 30, 18 -- (ARL: 22, CreatePanel: Leveling BiS's 20 px rows and a gap)
-- Settings sections, as Leveling BiS's Settings boxes (Section): the header
-- row, the padding inside, the gap between boxes.
local HEAD_H, BOX_PAD, BOX_GAP = 32, 8, 10
local FOOT_BTN = 22 -- the details' foot: Reset to defaults

local main, list, listChild, details, emptyText, lock
local groupHeaders, moduleRows, fields = {}, {}, {}
local selected
local selectedPage -- a settings page of the selected module (child row), or nil
local childRows = {}
local panes = {} -- module def -> its custom pane frame
local Dropdown -- defined with the details pane
local search -- the list's search box
local capture -- key capture frame for keybind options

-- States the list marks with a warning sign (ARL theme).
local PROBLEM = { error = true, waiting = true, conflict = true, pending = true, locked = true }

local function StateColor(state)
  local c = STATE_COLOR[state] or STATE_COLOR.off
  return c[1], c[2], c[3]
end

local Text, Check, Button = Kit.Text, Kit.Check, Kit.Button

local WARN_ICON = "Interface\\DialogFrame\\UI-Dialog-Icon-AlertNew"
local WARN_AMBER = { 1, 0.69, 0.2 } -- Leveling BiS's warning sign's colour
local NOTICE_H = 44

-- A small warning icon with a tooltip (a setting, row or page that needs an
-- outside addon). icon:Set(title, text) shows it; icon:Set() hides it.
local function WarnIcon(parent, size)
  local w = CreateFrame("Frame", nil, parent)
  w:SetSize(size or 14, size or 14)
  w.tex = w:CreateTexture(nil, "OVERLAY")
  w.tex:SetAllPoints()
  if Skin:IsOwn() then
    -- (Leveling BiS's warning sign, Media/Warn, in its amber or a state's colour)
    w.tex:SetTexture(Skin.MEDIA .. "Warn")
    w.tex:SetVertexColor(WARN_AMBER[1], WARN_AMBER[2], WARN_AMBER[3])
  else
    w.tex:SetTexture(WARN_ICON)
  end
  function w:Tint(r, g, b)
    if Skin:IsOwn() then
      if r then
        self.tex:SetVertexColor(r, g, b)
      else
        self.tex:SetVertexColor(WARN_AMBER[1], WARN_AMBER[2], WARN_AMBER[3])
      end
    end
  end
  w:EnableMouse(true)
  w:SetScript("OnEnter", function(self)
    if self.tipTitle then
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(self.tipTitle, 1, 0.82, 0)
      if self.tipText then
        GameTooltip:AddLine(self.tipText, 1, 1, 1, true)
      end
      GameTooltip:Show()
    end
  end)
  w:SetScript("OnLeave", GameTooltip_Hide)
  function w:Set(title, text)
    self.tipTitle, self.tipText = title, text
    self:SetShown(title ~= nil)
  end
  w:Hide()
  return w
end

local function NeedsText(title, why)
  return "Needs " .. title, title .. " is " .. why .. "."
end

-------------------------------------------------------------------------------
-- List pane
-------------------------------------------------------------------------------

local function GroupHeader(index)
  local h = groupHeaders[index]
  if h then
    return h
  end
  h = CreateFrame("Frame", nil, listChild)
  h:SetHeight(GROUP_H)
  h.label = Text(h, "GameFontNormal")
  if Skin:IsOwn() then
    -- As Leveling BiS's list sections ("Equipped"): a 3 x 14 light grey
    -- marker, the name in white 7 px after it, no rule.
    h.marker = h:CreateTexture(nil, "ARTWORK")
    h.marker:SetSize(3, 14)
    h.marker:SetPoint("BOTTOMLEFT", 6, 4)
    h.label:SetPoint("LEFT", h.marker, "RIGHT", 7, 0)
  else
    h.label:SetPoint("BOTTOMLEFT", 6, 4)
  end
  h.note = Text(h, "GameFontDisableSmall")
  h.note:SetPoint("LEFT", h.label, "RIGHT", 6, 0)
  h.line = h:CreateTexture(nil, "ARTWORK")
  h.line:SetHeight(1)
  h.line:SetPoint("BOTTOMLEFT", 4, 0)
  h.line:SetPoint("BOTTOMRIGHT", -4, 0)
  groupHeaders[index] = h
  return h
end

-- A list row's marks: a faint white while the mouse is on it; selected, a
-- faint accent fill and (ARL) a 2px accent bar on its left, as Leveling
-- BiS's lists.
local function RowMarks(row)
  row.hl = row:CreateTexture(nil, "BACKGROUND")
  row.hl:SetAllPoints()
  row.hl:SetColorTexture(1, 1, 1, Skin.HOVER)
  row.hl:Hide()
  row.selBar = row:CreateTexture(nil, "BACKGROUND", nil, 2)
  row.selBar:SetPoint("TOPLEFT")
  row.selBar:SetPoint("BOTTOMLEFT")
  row.selBar:SetWidth(2)
  row.selBar:Hide()
  row.sel = row:CreateTexture(nil, "BACKGROUND", nil, 1)
  row.sel:SetAllPoints()
  row.sel:Hide()
  row:SetScript("OnEnter", function(self)
    self.hl:Show()
  end)
  row:SetScript("OnLeave", function(self)
    self.hl:Hide()
  end)
end

local function MarkSelected(row, on, ar, ag, ab)
  local arl = Skin:IsOwn()
  row.sel:SetColorTexture(ar, ag, ab, arl and 0.1 or 0.18)
  row.sel:SetShown(on)
  row.selBar:SetColorTexture(ar, ag, ab, 1)
  row.selBar:SetShown(on and arl)
end

local function ModuleRow(index)
  local row = moduleRows[index]
  if row then
    return row
  end
  row = CreateFrame("Button", nil, listChild)
  row:SetHeight(ROW_H)
  RowMarks(row)

  row.check = Check(row, "ARLEListCheck" .. index)
  row.check:SetScript("OnClick", function(self)
    ARLE:SetModuleEnabled(self:GetParent().moduleId, self:GetChecked() and true or false)
  end)
  row.warn = WarnIcon(row, 14)
  row.title = Text(row, Skin:IsOwn() and "GameFontHighlightSmall" or "GameFontHighlight")
  row.title:SetWordWrap(false)
  if Skin:IsOwn() then
    -- Leveling BiS's toggle row (W.ToggleRow): the name on the left, dimmed
    -- while off; the switch on the right; its warning sign (a missing addon,
    -- an error, a wait) just before the switch.
    row.check:SetPoint("RIGHT", -2, 0)
    row.warn:SetPoint("RIGHT", row.check, "LEFT", -4, 0)
    row.title:SetPoint("LEFT", 10, 0)
    row.title:SetPoint("RIGHT", row.warn, "LEFT", -4, 0)
  else
    row.check:SetPoint("LEFT", 8, 0)
    row.warn:SetPoint("RIGHT", -4, 0)
    row.title:SetPoint("LEFT", row.check, "RIGHT", 2, 0)
    row.title:SetPoint("RIGHT", row.warn, "LEFT", -6, 0)
  end
  -- (the state's colour, Blizzard theme: a dot; ARL shows it with the sign)
  row.dot = row:CreateTexture(nil, "ARTWORK")
  row.dot:SetSize(6, 6)
  row.dot:SetPoint("RIGHT", -8, 0)
  row.dot:SetColorTexture(1, 1, 1, 1)

  row:SetScript("OnClick", function(self)
    selected, selectedPage = self.moduleId, nil
    ARLE:RefreshUI()
  end)
  moduleRows[index] = row
  return row
end

-- Modules can split their settings into pages (def.pages): each page is a
-- child row under the module, shown while the module is selected.
local function ChildRow(index)
  local row = childRows[index]
  if row then
    return row
  end
  row = CreateFrame("Button", nil, listChild)
  row:SetHeight(CHILD_H)
  RowMarks(row)
  row.branch = row:CreateTexture(nil, "ARTWORK") -- the tree line
  row.branch:SetWidth(1)
  row.branch:SetPoint("TOPLEFT", 20, 0)
  row.branch:SetPoint("BOTTOMLEFT", 20, 0)
  row.tick = row:CreateTexture(nil, "ARTWORK")
  row.tick:SetSize(8, 1)
  row.tick:SetPoint("LEFT", 20, 0)
  row.title = Text(row, "GameFontHighlightSmall")
  row.title:SetPoint("LEFT", 34, 0)
  row.title:SetPoint("RIGHT", -22, 0)
  row.title:SetWordWrap(false)
  row.warn = WarnIcon(row, 12)
  row.warn:SetPoint("RIGHT", -6, 0)
  row:SetScript("OnClick", function(self)
    selected, selectedPage = self.owner, self.page
    ARLE:RefreshUI()
  end)
  childRows[index] = row
  return row
end

-- Does a feature match the search text: title, notes, command word, the
-- labels of its settings and of its pages.
local function Matches(info, q)
  if q == "" then
    return true
  end
  local function has(text)
    return text and L.Key(text):find(q, 1, true) ~= nil
  end
  if has(info.title) or has(info.notes) or has(info.command) or has(info.groupLabel) then
    return true
  end
  local def = ARLE.modules[info.id]
  for _, opt in ipairs(def and def.options or {}) do
    if has(opt.label) or has(opt.key) then
      return true
    end
  end
  for _, page in ipairs(def and def.pages or {}) do
    if has(page.label) then
      return true
    end
  end
  return false
end

local function RefreshList(groups)
  local q = L.Key(search and search:GetText() or "")
  if q ~= "" then
    local filtered = {}
    for _, group in ipairs(groups) do
      local mods = {}
      for _, info in ipairs(group.modules) do
        if Matches(info, q) then
          mods[#mods + 1] = info
        end
      end
      if #mods > 0 then
        local copy = {}
        for k, v in pairs(group) do
          copy[k] = v
        end
        copy.modules = mods
        filtered[#filtered + 1] = copy
      end
    end
    groups = filtered
  end
  local ar, ag, ab = Skin:Accent()
  local y, nh, nr, nc = 0, 0, 0, 0
  local arl = Skin:IsOwn()
  for _, group in ipairs(groups) do
    nh = nh + 1
    local h = GroupHeader(nh)
    h:ClearAllPoints()
    h:SetPoint("TOPLEFT", 0, -y)
    h:SetPoint("RIGHT")
    h.label:SetText(group.label)
    if h.marker then
      h.marker:SetColorTexture(0.85, 0.85, 0.85, 1)
      h.label:SetTextColor(1, 1, 1)
      h.line:Hide()
    else
      h.label:SetTextColor(ar, ag, ab)
      h.line:SetColorTexture(ar, ag, ab, 0.35)
    end
    if not group.installed then
      h.note:SetText("not installed")
    elseif not group.loaded then
      h.note:SetText("not loaded")
    else
      h.note:SetText("")
    end
    h:Show()
    y = y + GROUP_H + 2

    for _, info in ipairs(group.modules) do
      nr = nr + 1
      local row = ModuleRow(nr)
      row.moduleId = info.id
      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", 0, -y)
      row:SetPoint("RIGHT")
      row.check:SetShown(not info.builtin) -- Settings is always on
      row.title:SetText(info.title)
      -- A feature whose outside addon is missing can't be turned on: its
      -- switch is off and greyed, and a warning icon says why.
      local blocked = info.missing ~= nil
      row.check:SetChecked(info.enabled and not blocked)
      row.check:SetEnabled(not blocked)
      row.blocked = blocked
      local trouble = PROBLEM[info.state] and info.enabled
      if blocked then
        row.warn:Set(NeedsText(info.missing, info.missingWhy))
        row.warn:Tint()
      elseif arl and trouble then
        row.warn:Set(info.title, info.status)
        row.warn:Tint(StateColor(info.state))
      else
        row.warn:Set()
      end
      row.dot:SetShown(not blocked and not arl)
      row.title:SetAlpha(1)
      if info.enabled and not blocked then
        row.title:SetTextColor(1, 1, 1)
      elseif arl then
        row.title:SetTextColor(1, 1, 1)
        row.title:SetAlpha(0.55) -- (Leveling BiS's toggle row: the label dims while off)
      else
        row.title:SetTextColor(0.55, 0.55, 0.55)
      end
      row.dot:SetVertexColor(StateColor(info.state))
      local isSel = info.id == selected and not selectedPage
      MarkSelected(row, isSel, ar, ag, ab)
      if arl and info.id == selected and info.enabled then
        row.title:SetTextColor(ar, ag, ab) -- (ARL: the selected title in the accent)
      end
      row:Show()
      y = y + ROW_H

      local def = ARLE.modules[info.id]
      local pages = info.id == selected and def and def.pages or {}
      for i, page in ipairs(pages) do
        nc = nc + 1
        local child = ChildRow(nc)
        child.owner, child.page = info.id, page.key
        child:ClearAllPoints()
        child:SetPoint("TOPLEFT", 0, -y)
        child:SetPoint("RIGHT")
        child.title:SetText(page.label)
        local needs, why = ARLE:RequirementProblem(page.requires)
        if needs then
          child.warn:Set(NeedsText(needs, why))
        else
          child.warn:Set()
        end
        local on = selectedPage == page.key
        if not info.enabled then
          child.title:SetTextColor(0.55, 0.55, 0.55)
        elseif on and arl then
          child.title:SetTextColor(ar, ag, ab)
        else
          child.title:SetTextColor(0.85, 0.85, 0.85)
        end
        child.branch:SetColorTexture(1, 1, 1, 0.18)
        child.branch:ClearAllPoints()
        child.branch:SetPoint("TOPLEFT", 20, 0)
        child.branch:SetPoint(i == #pages and "LEFT" or "BOTTOMLEFT", 20, 0) -- the last one ends in an L
        child.tick:SetColorTexture(1, 1, 1, 0.18)
        MarkSelected(child, on, ar, ag, ab)
        child:Show()
        y = y + CHILD_H
      end
    end
    y = y + 6
  end
  for i = nh + 1, #groupHeaders do
    groupHeaders[i]:Hide()
  end
  for i = nr + 1, #moduleRows do
    moduleRows[i]:Hide()
  end
  for i = nc + 1, #childRows do
    childRows[i]:Hide()
  end
  listChild:SetWidth(math.max(list:GetWidth(), 10))
  listChild:SetHeight(math.max(y, 1))
  emptyText:SetText(q ~= "" and "Nothing matches the search." or "No features installed. Put the ARLE_* folders into AddOns (make publish-local), then restart the game.")
  emptyText:SetShown(nr == 0)
end

-------------------------------------------------------------------------------
-- Details pane
-------------------------------------------------------------------------------

local function Field(index)
  local f = fields[index]
  if f then
    return f
  end
  f = CreateFrame("Button", nil, details.body)
  f:SetHeight(FIELD_H)
  f:RegisterForClicks("LeftButtonUp")
  -- Leveling BiS's toggle rows light up under the mouse and take a click
  -- anywhere on them (boolean options; Field's OnEnter shows it).
  f.hl = f:CreateTexture(nil, "BACKGROUND")
  f.hl:SetAllPoints()
  f.hl:SetColorTexture(1, 1, 1, Skin.HOVER)
  f.hl:Hide()
  f:SetScript("OnClick", function(self)
    local opt = self.opt
    if opt and opt.type == "boolean" and not self.locked and self.check:IsEnabled() and ARLE:Allowed() then
      ARLE:SetOption(selected, self.key, not self.check:GetChecked())
    end
  end)

  f.check = Check(f, "ARLEFieldCheck" .. index)
  f.check:SetPoint("LEFT", -2, 0)
  f.check:SetScript("OnClick", function(self)
    ARLE:SetOption(selected, f.key, self:GetChecked() and true or false)
  end)

  f.label = Text(f, Skin:IsOwn() and "GameFontHighlightSmall" or "GameFontHighlight")

  f.edit = Kit.EditBox(f, 160, "ARLEFieldEdit" .. index)
  f.edit:SetPoint("RIGHT", -6, 0)
  f.edit:SetScript("OnEnterPressed", f.edit.ClearFocus)
  f.edit:SetScript("OnEscapePressed", function(self)
    self.cancel = true
    self:ClearFocus()
  end)
  f.edit:SetScript("OnEditFocusLost", function(self)
    if self.cancel then
      self.cancel = nil
      ARLE:RefreshUI()
      return
    end
    local opt = f.opt
    local value = self:GetText() or ""
    if opt.type == "list" then
      value = L.Trim(value)
      self:SetText("")
      if value ~= "" then
        f.AddItem(value)
      end
      return
    end
    if opt.type == "number" or opt.type == "range" then
      value = tonumber(value)
      if not value then
        ARLE:RefreshUI()
        return
      end
      if opt.min then
        value = math.max(opt.min, value)
      end
      if opt.max then
        value = math.min(opt.max, value)
      end
    end
    ARLE:SetOption(selected, f.key, value)
  end)

  -- range: [-] [value] [+]
  local function Step(dir)
    local opt = f.opt
    local cur = tonumber(ARLE:GetOption(selected, opt)) or opt.min or 0
    local v = cur + dir * (opt.step or 1)
    if opt.min then
      v = math.max(opt.min, v)
    end
    if opt.max then
      v = math.min(opt.max, v)
    end
    ARLE:SetOption(selected, f.key, v)
  end
  -- ARL: Leveling BiS's slider, its value in a small box to type in
  if Skin:IsOwn() then
    f.slider = Skin:Slider(f, 150, 0, 100, 1, function(v)
      f.edit:SetText(tostring(v))
    end, function(v)
      if ARLE:Allowed() then
        ARLE:SetOption(selected, f.key, v)
      end
    end)
  end
  f.plus = Kit.SmallButton(f, "+", 20)
  f.plus:SetPoint("RIGHT", -6, 0)
  f.plus:SetScript("OnClick", function()
    Step(1)
  end)
  f.minus = Kit.SmallButton(f, "-", 20)
  f.minus:SetScript("OnClick", function()
    Step(-1)
  end)

  -- button / keybind / list "Add"
  f.action = Button(f, "", 150)
  f.action:SetScript("OnClick", function(self)
    local opt, def = f.opt, ARLE.modules[selected]
    if not opt or not def then
      return
    end
    if opt.type == "keybind" then
      f.StartCapture()
    elseif opt.type == "list" then
      local value = L.Trim(f.edit:GetText() or "")
      f.edit:SetText("")
      f.edit:ClearFocus()
      if value ~= "" then
        f.AddItem(value)
      end
    elseif opt.type == "button" then
      if not ARLE:Allowed() then
        return
      end
      -- A confirm button needs a second click within 3 seconds.
      if opt.confirm and not self.armed then
        self.armed = true
        self:SetText(opt.confirm)
        C_Timer.After(3, function()
          if self.armed then
            self.armed = nil
            ARLE:RefreshUI()
          end
        end)
        return
      end
      self.armed = nil
      local ok, err = pcall(opt.run, def)
      if not ok then
        ARLE.Debug:Record(def, err)
      end
      ARLE:RefreshUI()
    end
  end)
  f.action2 = Button(f, "Clear", 60)
  f.action2:SetScript("OnClick", function()
    local opt = f.opt
    if opt and opt.type == "keybind" and ARLE:Allowed() then
      if InCombatLockdown() then
        ARLE:Print("Key bindings can't change in combat.")
        return
      end
      local keys = { GetBindingKey(opt.binding) }
      for _, key in ipairs(keys) do
        SetBinding(key, nil)
      end
      if SaveBindings and GetCurrentBindingSet then
        SaveBindings(GetCurrentBindingSet())
      end
      ARLE:RefreshUI()
    end
  end)
  f.value = Text(f, "GameFontHighlightSmall")
  f.value:SetJustifyH("RIGHT")
  f.warn = WarnIcon(f, 14)
  f.items = {}

  function f.AddItem(value)
    local list = {}
    for _, v in ipairs(ARLE:GetOption(selected, f.opt) or {}) do
      if L.Key(v) == L.Key(value) then
        return
      end
      list[#list + 1] = v
    end
    list[#list + 1] = value
    ARLE:SetOption(selected, f.key, list)
  end
  function f.RemoveItem(index)
    local list = {}
    for i, v in ipairs(ARLE:GetOption(selected, f.opt) or {}) do
      if i ~= index then
        list[#list + 1] = v
      end
    end
    ARLE:SetOption(selected, f.key, list)
  end
  function f.Item(i)
    local row = f.items[i]
    if row then
      return row
    end
    row = CreateFrame("Frame", nil, f)
    row:SetHeight(ITEM_H)
    row.text = Text(row, "GameFontHighlightSmall")
    row.text:SetPoint("LEFT", 8, 0)
    if Skin:IsOwn() then
      row.remove = Skin:BareSign(row, "Close", 9) -- (Leveling BiS's cross, bare)
    else
      row.remove = Kit.SmallButton(row, "x", 18)
    end
    row.remove:SetPoint("RIGHT", -6, 0)
    row.remove:SetScript("OnClick", function(self)
      if ARLE:Allowed() then
        f.RemoveItem(self.index)
      end
    end)
    row.text:SetPoint("RIGHT", row.remove, "LEFT", -6, 0)
    f.items[i] = row
    return row
  end
  function f.StartCapture()
    if not ARLE:Allowed() then
      return
    end
    if InCombatLockdown() then
      ARLE:Print("Key bindings can't change in combat.")
      return
    end
    capture.field, capture.opt = f, f.opt
    capture:EnableKeyboard(true)
    if capture.SetPropagateKeyboardInput then
      capture:SetPropagateKeyboardInput(false)
    end
    capture:Show()
    f.action:SetText("Press a key (Esc cancels)")
  end

  f:SetScript("OnEnter", function(self)
    if self.opt and self.opt.type == "boolean" and Skin:IsOwn() and not self.locked then
      self.hl:Show()
    end
    if self.opt and self.opt.tooltip then
      GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
      GameTooltip:SetText(self.opt.label or self.key, 1, 1, 1)
      GameTooltip:AddLine(self.opt.tooltip, nil, nil, nil, true)
      GameTooltip:Show()
    end
  end)
  f:SetScript("OnLeave", function(self)
    self.hl:Hide()
    GameTooltip_Hide()
  end)
  fields[index] = f
  return f
end

-- Key capture for keybind options: one hidden frame that takes the next key
-- press while a "Press a key" button is armed, and nothing at any other time.
local MODIFIER_KEYS = { LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true, LALT = true, RALT = true,
  LMETA = true, RMETA = true }
local function CreateCapture()
  capture = CreateFrame("Frame", nil, UIParent)
  capture:Hide()
  local function Stop(self)
    self.field, self.opt = nil, nil
    self:EnableKeyboard(false)
    self:Hide()
  end
  -- Disarmed as soon as its button is gone: the panel closed, another feature
  -- picked (the field now shows another option), or combat.
  capture:SetScript("OnUpdate", function(self)
    local f = self.field
    if not (f and f:IsVisible() and f.opt == self.opt) or InCombatLockdown() then
      Stop(self)
      ARLE:RefreshUI()
    end
  end)
  capture:SetScript("OnKeyDown", function(self, key)
    local f, opt = self.field, self.opt
    if MODIFIER_KEYS[key] then
      return
    end
    Stop(self)
    local live = f and f:IsVisible() and f.opt == opt and opt and type(opt.binding) == "string"
    if key ~= "ESCAPE" and live and not InCombatLockdown() then
      local combo = key
      if IsShiftKeyDown() then
        combo = "SHIFT-" .. combo
      end
      if IsControlKeyDown() then
        combo = "CTRL-" .. combo
      end
      if IsAltKeyDown() then
        combo = "ALT-" .. combo
      end
      SetBinding(combo, opt.binding)
      if SaveBindings and GetCurrentBindingSet then
        SaveBindings(GetCurrentBindingSet())
      end
    end
    ARLE:RefreshUI()
  end)
end

-- Hides every widget of a field before it's drawn as one option type.
local function ResetField(f)
  f.check:Hide()
  f.edit:Hide()
  if f.slider then
    f.slider:Hide()
    f.slider:SetEnabled(true)
  end
  f.plus:Hide()
  f.minus:Hide()
  f.action:Hide()
  f.action2:Hide()
  f.value:SetText("")
  f.value:Hide()
  if f.dropdown then
    f.dropdown:Hide()
  end
  for _, row in ipairs(f.items) do
    row:Hide()
  end
  f.label:ClearAllPoints()
  f.label:SetTextColor(1, 1, 1)
  f.label:SetAlpha(1)
  f.label:SetWordWrap(false)
  f.warn:Set()
  f.check:SetEnabled(true)
  f.plus:SetEnabled(true)
  f.minus:SetEnabled(true)
  f.edit:EnableMouse(true)
  if f.dropdown then
    f.dropdown:SetEnabled(true)
  end
  f.edit:ClearAllPoints()
  f.edit:SetSize(160, 22)
  f.edit:SetPoint("RIGHT", -6, 0)
  f.action:ClearAllPoints()
  f.action:SetWidth(150)
end

local function Call(fn, def)
  if type(fn) ~= "function" then
    return fn
  end
  local ok, v = pcall(fn, def)
  if ok then
    return v
  end
end

-- Draws one option into a field; returns the field's height.
local function DrawField(f, opt, info, def)
  ResetField(f)
  f.key, f.opt = opt.key, opt
  local t = opt.type
  local value = opt.key and ARLE:GetOption(info.id, opt)
  local needs, why
  if def then
    needs, why = ARLE:OptionProblem(def, opt)
  end
  local enabled = not Call(opt.disabled, def) and not needs
  local height = FIELD_H
  f.label:SetText(opt.label or opt.key or "")
  if t == "header" then
    f.label:SetPoint("BOTTOMLEFT", 0, 4)
    f.label:SetTextColor(Skin:Accent())
  elseif t == "select" then
    local dd = Dropdown(f)
    dd:Show()
    dd:Refresh(opt.values, value, function(v)
      ARLE:SetOption(selected, opt.key, v)
    end)
    if Skin:IsOwn() then
      f.label:SetTextColor(Skin:Dim()) -- (as Leveling BiS's select rows: a grey label)
    end
    f.label:SetPoint("LEFT", 2, 0)
    f.label:SetPoint("RIGHT", dd, "LEFT", -8, 0)
  elseif t == "boolean" then
    f.check:Show()
    f.check:SetChecked(value and true or false)
    if Skin:IsOwn() then
      -- ARL: label left, switch right; the label dims while it's off.
      f.check:ClearAllPoints()
      f.check:SetPoint("RIGHT", -2, 0)
      f.label:SetPoint("LEFT", 4, 0)
      f.label:SetPoint("RIGHT", f.check, "LEFT", -8, 0)
      f.label:SetAlpha(value and 1 or 0.55)
    else
      f.check:ClearAllPoints()
      f.check:SetPoint("LEFT", -2, 0)
      f.label:SetPoint("LEFT", f.check, "RIGHT", 2, 0)
    end
  elseif t == "range" and f.slider then
    -- Leveling BiS's slider and the value to type in
    f.edit:Show()
    f.edit:SetSize(44, 20)
    f.edit:ClearAllPoints()
    f.edit:SetPoint("RIGHT", -2, 0)
    f.slider:ClearAllPoints()
    f.slider:SetPoint("RIGHT", f.edit, "LEFT", -8, 0)
    f.slider:SetWidth(140)
    f.slider.SetRange(opt.min or 0, opt.max or 100, opt.step or 1)
    if not f.slider.Dragging() then
      f.slider.Set(tonumber(value) or opt.min or 0)
    end
    f.slider:Show()
    if not f.edit:HasFocus() then
      f.edit:SetText(tostring(value == nil and "" or value))
      f.edit:SetCursorPosition(0)
    end
    f.label:SetPoint("LEFT", 4, 0)
    f.label:SetPoint("RIGHT", f.slider, "LEFT", -10, 0)
  elseif t == "range" then
    f.plus:Show()
    f.minus:Show()
    f.edit:Show()
    f.edit:SetSize(56, 22)
    f.edit:ClearAllPoints()
    f.edit:SetPoint("RIGHT", f.plus, "LEFT", -4, 0)
    f.minus:ClearAllPoints()
    f.minus:SetPoint("RIGHT", f.edit, "LEFT", -4, 0)
    if not f.edit:HasFocus() then
      f.edit:SetText(tostring(value == nil and "" or value))
      f.edit:SetCursorPosition(0)
    end
    f.label:SetPoint("LEFT", 2, 0)
    f.label:SetPoint("RIGHT", f.minus, "LEFT", -8, 0)
  elseif t == "button" then
    f.action:Show()
    if not f.action.armed then
      f.action:SetText(opt.label or "")
    end
    f.action:SetWidth(math.max(150, (f.action:GetFontString() and f.action:GetFontString():GetStringWidth() or 0) + 24))
    f.action:SetPoint("LEFT", 2, 0)
    f.label:SetText(Call(opt.desc, def) or "")
    f.label:SetTextColor(Skin:Dim())
    f.label:SetPoint("LEFT", f.action, "RIGHT", 8, 0)
    f.label:SetPoint("RIGHT", -6, 0)
    height = FIELD_H + 4 -- (a little air between two buttons)
  elseif t == "keybind" then
    f.action:Show()
    f.action2:Show()
    f.action2:SetPoint("RIGHT", -6, 0)
    f.action:SetPoint("RIGHT", f.action2, "LEFT", -4, 0)
    f.action:SetWidth(170)
    local key = GetBindingKey and GetBindingKey(opt.binding)
    if capture and capture.field == f then
      f.action:SetText("Press a key (Esc cancels)")
    else
      f.action:SetText(key and ("Key: " .. (GetBindingText and GetBindingText(key) or key)) or "Set a key")
    end
    f.action2:SetEnabled(key ~= nil)
    f.label:SetPoint("LEFT", 2, 0)
    f.label:SetPoint("RIGHT", f.action, "LEFT", -8, 0)
  elseif t == "list" then
    f.label:SetPoint("TOPLEFT", 2, -8)
    f.edit:Show()
    f.action:Show()
    f.action:SetText(opt.add or "Add")
    f.action:SetWidth(60)
    f.action:SetPoint("TOPRIGHT", -6, -4)
    f.edit:ClearAllPoints()
    f.edit:SetPoint("RIGHT", f.action, "LEFT", -4, 0)
    f.edit:SetSize(140, 22)
    if not f.edit:HasFocus() then
      f.edit:SetText("")
    end
    f.label:SetPoint("RIGHT", f.edit, "LEFT", -8, 0)
    local items = type(value) == "table" and value or {}
    for i, v in ipairs(items) do
      local row = f.Item(i)
      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", 0, -(FIELD_H + (i - 1) * ITEM_H))
      row:SetPoint("RIGHT")
      row.text:SetText(opt.format and Call(function() return opt.format(v, def) end) or tostring(v))
      row.remove.index = i
      row:Show()
    end
    if #items == 0 then
      local row = f.Item(1)
      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", 0, -FIELD_H)
      row:SetPoint("RIGHT")
      row.text:SetText("|cff888888" .. (opt.empty or "(none)") .. "|r")
      row.remove:Hide()
      row:Show()
      height = FIELD_H + ITEM_H
    else
      if f.items[1] then
        f.items[1].remove:Show()
      end
      height = FIELD_H + #items * ITEM_H
    end
    for i = #items + 1, #f.items do
      if not (#items == 0 and i == 1) then
        f.items[i]:Hide()
      end
    end
  elseif t == "info" then
    f.label:SetWordWrap(true)
    f.label:SetText(Call(opt.text, def) or opt.label or "")
    f.label:SetTextColor(Skin:Dim())
    f.label:SetPoint("TOPLEFT", 4, -4)
    f.label:SetPoint("RIGHT", -6, 0)
    height = math.max(FIELD_H - 4, f.label:GetStringHeight() + 8)
  else -- number, string
    f.edit:Show()
    f.edit:SetNumeric(false)
    if not f.edit:HasFocus() then
      f.edit:SetText(tostring(value == nil and "" or value))
      f.edit:SetCursorPosition(0)
    end
    f.label:SetPoint("LEFT", 2, 0)
    f.label:SetPoint("RIGHT", f.edit, "LEFT", -8, 0)
  end
  f.locked = not enabled
  if not enabled then
    f.check:SetEnabled(false)
    if f.slider then
      f.slider:SetEnabled(false)
    end
    f.action:SetEnabled(false)
    f.plus:SetEnabled(false)
    f.minus:SetEnabled(false)
    f.edit:EnableMouse(false)
    if f.dropdown then
      f.dropdown:SetEnabled(false)
    end
  else
    f.action:SetEnabled(true)
  end
  -- Needs an outside addon: a warning icon after the label says which.
  if needs and t ~= "header" and t ~= "info" then
    f.warn:Set(NeedsText(needs, why))
    f.warn:ClearAllPoints()
    local w = math.min(f.label:GetStringWidth() or 0, 220)
    f.warn:SetPoint("LEFT", f.label, "LEFT", w + 4, 0)
  end
  f:SetHeight(height)
  f:SetAlpha((info.enabled and enabled) and 1 or 0.5)
  f:Show()
  return height
end

-- A dropdown for "select" options (Kit.Dropdown: ARL, Leveling BiS's
-- selector and list; Blizzard, the game's dropdown).
Dropdown = function(f)
  if f.dropdown then
    return f.dropdown
  end
  local dd = Kit.Dropdown(f, 190)
  dd:SetPoint("RIGHT", -6, 0)
  f.dropdown = dd
  return dd
end

-- A settings section: Leveling BiS's Settings box (W.Box + Section): the
-- box colour a step lighter than the window, no edge; its header row on a
-- band of 5 % white, the title in small white text; a click on the header
-- folds it (no +/- sign: Leveling BiS's chevron shows while hovered; the fold
-- is kept for all characters in ARLE.db.panelFolds). Blizzard: a dark wash
-- and the gold header text.
local boxes = {}

local function FoldKey(box)
  return box.foldKey
end

local function Folded(box)
  local folds = ARLE.db and ARLE.db.panelFolds
  return type(folds) == "table" and folds[FoldKey(box)] == true
end

local function Box(index)
  local box = boxes[index]
  if box then
    return box
  end
  box = CreateFrame("Frame", nil, details.body)
  Skin:Panel(box)
  local own = Skin:IsOwn()
  if own then
    box.band = box:CreateTexture(nil, "ARTWORK", nil, -8)
    box.band:SetPoint("TOPLEFT")
    box.band:SetPoint("TOPRIGHT")
    box.band:SetHeight(HEAD_H)
    box.band:SetColorTexture(1, 1, 1, 0.05)
  end
  box.head = CreateFrame("Button", nil, box)
  box.head:SetPoint("TOPLEFT", 1, -1)
  box.head:SetPoint("TOPRIGHT", -1, -1)
  box.head:SetHeight(HEAD_H - 2)
  box.head:RegisterForClicks("LeftButtonUp")
  local hl = box.head:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 1, 1, Skin.HOVER)
  box.title = Text(box.head, own and "GameFontHighlightSmall" or "GameFontNormal")
  box.title:SetPoint("LEFT", BOX_PAD - 1, 0)
  box.caret = box.head:CreateTexture(nil, "OVERLAY")
  box.caret:SetSize(10, 10)
  box.caret:SetPoint("RIGHT", -(BOX_PAD + 5), 0)
  box.caret:SetTexture(Skin.MEDIA .. "Caret")
  box.caret:SetAlpha(0)
  box.head:SetScript("OnEnter", function()
    local folded = Folded(box)
    box.caret:SetTexCoord(0, 1, folded and 0 or 1, folded and 1 or 0)
    box.caret:SetVertexColor(Skin:Accent())
    box.caret:SetAlpha(1)
  end)
  box.head:SetScript("OnLeave", function()
    box.caret:SetAlpha(0)
  end)
  box.head:SetScript("OnClick", function()
    ARLE.db.panelFolds = type(ARLE.db.panelFolds) == "table" and ARLE.db.panelFolds or {}
    ARLE.db.panelFolds[FoldKey(box)] = not Folded(box) or nil
    Kit.HideMenu()
    ARLE:RefreshUI()
  end)
  boxes[index] = box
  return box
end

-- The options of a page split into sections at their "header" entries
-- (options before the first header: a first section titled "Settings"); the
-- status line a feature puts first (its GetStatus as an info row) is left
-- out, since the details' header shows it already.
local function Sections(options, info, def)
  local out, cur = {}, nil
  for i, opt in ipairs(options) do
    if opt.type == "header" then
      cur = { label = opt.label or "", opts = {} }
      out[#out + 1] = cur
    else
      local dup = i == 1 and opt.type == "info" and Call(opt.text, def) == info.status
      if not dup then
        if not cur then
          cur = { label = "Settings", opts = {} }
          out[#out + 1] = cur
        end
        cur.opts[#cur.opts + 1] = opt
      end
    end
  end
  -- (a header with nothing under it: dropped)
  local kept = {}
  for _, sec in ipairs(out) do
    if #sec.opts > 0 then
      kept[#kept + 1] = sec
    end
  end
  return kept
end

local shownId -- entry the details pane last showed (scroll resets on change)

local function RefreshDetails(info)
  local content = details.content
  local width = details.scroll:GetWidth()
  content:SetWidth((width and width > 50) and width or DETAILS_W)
  local showing = info and (info.id .. "/" .. (selectedPage or ""))
  if showing ~= shownId then
    shownId = showing
    details.scroll:SetVerticalScroll(0)
  end
  if not info then
    details.title:SetText("Nothing selected")
    details.status:SetText("")
    details.notes:SetText("Pick a feature on the left.")
    details.notice:Hide()
    details.reset:Hide()
    details.toggle:Hide()
    for _, pane in pairs(panes) do
      pane:Hide()
    end
    for _, f in ipairs(fields) do
      f:Hide()
    end
    return
  end

  -- A child row shows one settings page; the module row shows the rest.
  local def = ARLE.modules[info.id]
  local allOptions = def and def.options or {}
  local page
  for _, p in ipairs(def and def.pages or {}) do
    if p.key == selectedPage then
      page = p
    end
  end
  if not page then
    selectedPage = nil
  end

  details.title:SetText(page and (info.title .. "  |cff888888›|r  " .. page.label) or info.title)
  details.status:SetText(info.status)
  details.status:SetTextColor(StateColor(info.state))
  details.notes:SetText(page and (page.notes or "") or info.notes)
  details.toggle:SetShown(not info.builtin)
  details.toggle:SetChecked(info.enabled and not info.missing and true or false)
  details.toggle:SetEnabled(not info.missing)
  details.toggle.blocked = info.missing ~= nil
  details.toggleLabel:SetShown(not info.builtin)
  details.toggleLabel:SetText(info.enabled and not info.missing and "On" or "Off")

  -- A whole feature (or page) that can't run without an outside addon: a
  -- notice saying why, in place of its settings.
  local needs, why = info.missing, info.missingWhy
  local pageNeeds, pageWhy
  if not needs and page then
    pageNeeds, pageWhy = ARLE:RequirementProblem(page.requires)
  end
  local notice = details.notice
  if needs or pageNeeds then
    local what = needs and info.title or page.label
    notice.title:SetText(what .. " needs " .. (needs or pageNeeds))
    notice.text:SetText((needs or pageNeeds) .. " is " .. (why or pageWhy) .. ". "
      .. (needs and "It can't be turned on until it is." or "These settings do nothing until it is."))
    notice:Show()
  else
    notice:Hide()
  end

  local options = {}
  if not needs then
    for _, opt in ipairs(allOptions) do
      if opt.page == selectedPage and not Call(opt.hidden, def) then
        options[#options + 1] = opt
      end
    end
  end
  details.reset:SetShown(#allOptions > 0 and not needs)

  -- Entries with their own pane (Officer Tools) draw it below the notes.
  for owner, pane in pairs(panes) do
    if owner ~= def then
      pane:Hide()
    end
  end
  -- A pane tied to a page (def.panePage) sits under that page's options;
  -- any other pane sits between the module's notes and its settings.
  local shownPane, pagePane
  if def and def.CreatePane and info.active and def.panePage == selectedPage then
    local pane = panes[def]
    if not pane then
      pane = CreateFrame("Frame", nil, content)
      pane:SetHeight(PANE_H)
      def:CreatePane(pane)
      panes[def] = pane
    end
    pane:ClearAllPoints()
    if def.panePage then
      pagePane = pane
    else
      pane:SetPoint("TOPLEFT", notice:IsShown() and notice or details.notes, "BOTTOMLEFT", 0, -12)
      pane:SetPoint("RIGHT", content, "RIGHT", -10, 0)
      shownPane = pane
    end
    pane:Show()
    if def.RefreshPane then
      def:RefreshPane(pane)
    end
  elseif def and panes[def] then
    panes[def]:Hide()
  end
  if #allOptions == 0 and not def and not needs then
    details.notes:SetText(info.notes .. "\n\n|cff999999Its settings show once it's turned on.|r")
  end

  -- The sections, each a box (folded: its header row alone), the fields
  -- inside it.
  local y, nf = 0, 0
  local sections = Sections(options, info, def)
  for bi, sec in ipairs(sections) do
    local box = Box(bi)
    box.foldKey = info.id .. "/" .. (selectedPage or "") .. "/" .. sec.label
    box.title:SetText(sec.label)
    box:ClearAllPoints()
    box:SetPoint("TOPLEFT", 0, -y)
    box:SetPoint("RIGHT")
    local folded = Folded(box)
    local by = HEAD_H + (folded and 0 or 4)
    for _, opt in ipairs(sec.opts) do
      nf = nf + 1
      local f = Field(nf)
      if folded then
        f:Hide()
      else
        f:SetParent(box)
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", BOX_PAD - 4, -by)
        f:SetPoint("RIGHT", box, "RIGHT", -(BOX_PAD - 4), 0)
        f:SetFrameLevel(box:GetFrameLevel() + 2)
        by = by + DrawField(f, opt, info, def)
      end
    end
    if not folded then
      by = by + BOX_PAD - 2
    end
    box:SetHeight(by)
    box:Show()
    y = y + by + BOX_GAP
  end
  if #sections > 0 then
    y = y - BOX_GAP
  end
  for i = #sections + 1, #boxes do
    boxes[i]:Hide()
  end
  for i = nf + 1, #fields do
    fields[i]:Hide()
  end
  if pagePane then
    if #options > 0 then
      pagePane:SetPoint("TOPLEFT", details.body, "TOPLEFT", 0, -(y + 8))
      y = y + 8 + PANE_H
    else
      pagePane:SetPoint("TOPLEFT", notice:IsShown() and notice or details.notes, "BOTTOMLEFT", 0, -12)
      shownPane = pagePane
    end
    pagePane:SetPoint("RIGHT", content, "RIGHT", -10, 0)
  end

  -- Settings go under the pane, the notice or the notes, in that order; then
  -- the scroll child is sized to everything in it.
  local above = shownPane or (notice:IsShown() and notice) or details.notes
  details.body:ClearAllPoints()
  details.body:SetPoint("TOPLEFT", above, "BOTTOMLEFT", Skin:IsOwn() and -2 or 0, -12)
  details.body:SetPoint("RIGHT", content, "RIGHT", Skin:IsOwn() and -2 or -10, 0)
  details.body:SetHeight(math.max(y, 1))
  local h = 10 + details.title:GetStringHeight() + 4 + details.status:GetStringHeight() + 8
    + details.notes:GetStringHeight()
  if notice:IsShown() then
    h = h + 10 + NOTICE_H
  end
  if shownPane then
    h = h + 12 + PANE_H
  end
  if #options > 0 then
    h = h + 12 + y
  end
  content:SetHeight(h + 16)
end

-------------------------------------------------------------------------------
-- Window
-------------------------------------------------------------------------------

function ARLE:RefreshUI()
  if not main or not main:IsShown() then
    return
  end
  -- The installed packs rarely change mid-session; rescanning every addon's
  -- metadata on each state change (every version reply) is wasted work.
  local now = GetTime()
  if not self._scannedAt or now - self._scannedAt > 10 then
    self._scannedAt = now
    self:Scan()
  end
  local groups = self:GetGroups()
  local current
  for _, group in ipairs(groups) do
    for _, info in ipairs(group.modules) do
      if not selected then
        selected = info.id
      end
      if info.id == selected then
        current = info
      end
    end
  end
  -- The selected entry may have gone (Officer Tools after losing the rank).
  if not current and groups[1] and groups[1].modules[1] then
    current = groups[1].modules[1]
    selected, selectedPage = current.id, nil
  end
  RefreshList(groups)
  RefreshDetails(current)
  self:RefreshLock()
end

function ARLE:RefreshLock()
  local state = self:GuildState()
  local locked = state ~= "member"
  if locked then
    lock.title:SetText(state == "checking" and "Checking your guild..." or "Guild members only")
    if state == "checking" then
      lock.text:SetText("Waiting for the server to confirm your guild. This only takes a moment.")
    else
      lock.text:SetText(self.title .. " can only be used by members of |cffffd100"
        .. self.guildName .. "|r.\n\nJoin us on Discord to get an invite.")
    end
  end
  lock:SetShown(locked)
  -- Belt and braces under the overlay: nothing on the panes reacts either.
  local enabled = not locked
  details.toggle:SetEnabled(enabled and not details.toggle.blocked)
  details.reset:SetEnabled(enabled)
  for _, row in ipairs(moduleRows) do
    row:SetEnabled(enabled)
    row.check:SetEnabled(enabled and not row.blocked)
  end
  for _, row in ipairs(childRows) do
    row:SetEnabled(enabled)
  end
  search:EnableMouse(enabled)
  for _, f in ipairs(fields) do
    local on = enabled and not f.locked
    f.check:SetEnabled(on)
    if f.slider then
      f.slider:SetEnabled(on)
    end
    f.plus:SetEnabled(on)
    f.minus:SetEnabled(on)
    f.action:SetEnabled(enabled and f.action:IsEnabled())
    f.action2:SetEnabled(enabled and f.action2:IsEnabled())
    for _, row in ipairs(f.items) do
      row.remove:SetEnabled(enabled)
    end
    f.edit:EnableMouse(on)
    if f.dropdown then
      f.dropdown:SetEnabled(on)
    end
    if not enabled then
      f.edit:ClearFocus()
    end
  end
end

ARLE:OnChange(function()
  ARLE:RefreshUI()
end)

function ARLE:CreatePanel()
  if Skin:IsOwn() then
    FIELD_H = 22 -- (Leveling BiS's 20 px toggle rows, 2 apart; its 22 px selectors)
  end
  main = Skin:CreateWindow("ARLExtensionsFrame", UIParent)
  main:SetSize(WIDTH, HEIGHT)
  main:SetPoint("CENTER")
  main:SetFrameStrata("DIALOG")
  main:SetToplevel(true)
  main:SetMovable(true)
  main:EnableMouse(true)
  main:RegisterForDrag("LeftButton")
  main:SetScript("OnDragStart", main.StartMoving)
  main:SetScript("OnDragStop", main.StopMovingOrSizing)
  main:SetClampedToScreen(true)
  main:SetScript("OnShow", function()
    ARLE:RefreshUI()
  end)

  local title = Text(main, "GameFontNormalLarge")
  if main.arl then
    -- In the title band, as Leveling BiS's: the addon's icon 10 px in, the
    -- title 7 px after it, in the softened gold.
    local mid = -(Skin.EDGE + Skin.TITLE_H / 2)
    -- (the addon's icon, as Leveling BiS's main window has its emblem there:
    -- the guild's Discord server icon, Media/Icon, made by make icon)
    local icon = main:CreateTexture(nil, "OVERLAY")
    icon:SetSize(20, 20)
    icon:SetPoint("LEFT", main, "TOPLEFT", Skin.EDGE + 10, mid)
    icon:SetTexture(Skin.MEDIA .. "Icon")
    title:SetPoint("LEFT", icon, "RIGHT", 7, 0)
    title:SetTextColor(Skin:TitleColor())
  else
    local icon = main:CreateTexture(nil, "OVERLAY")
    icon:SetSize(16, 16)
    icon:SetPoint("TOPLEFT", 10, main.stock and -4 or -12)
    icon:SetTexture(Skin.MEDIA .. "Icon")
    title:SetPoint("LEFT", icon, "RIGHT", 5, 0)
  end
  title:SetText(self.title .. (self.version and ("  |cff888888v" .. self.version .. "|r") or ""))
  if main.stock and main.TitleText then
    main.TitleText:SetText("")
  end

  if not main.CloseButton then
    Skin:CloseButton(main)
  end

  local top = main.stock and -32 or (main.arl and -(Skin.TITLE_H + 8)) or -42
  local listPane = CreateFrame("Frame", nil, main)
  listPane:SetPoint("TOPLEFT", PAD, top)
  listPane:SetPoint("BOTTOMLEFT", PAD, FOOT)
  listPane:SetWidth(LIST_W)
  Skin:Panel(listPane)

  -- Search: filters the list by title, notes, setting names and commands.
  search = Kit.SearchBox(listPane, LIST_W - 12, "Search features and settings", "ARLExtensionsSearch")
  search:SetPoint("TOPLEFT", 6, -5)
  search:SetPoint("TOPRIGHT", -6, -5)
  search:SetScript("OnTextChanged", function(self)
    self:PaintSearch()
    ARLE:RefreshUI()
  end)
  search:SetScript("OnEnterPressed", search.ClearFocus)
  search:SetScript("OnEscapePressed", function(self)
    self:SetText("")
    self:ClearFocus()
  end)
  main.search = search

  list = CreateFrame("ScrollFrame", "ARLExtensionsList", listPane, "UIPanelScrollFrameTemplate")
  list:SetPoint("TOPLEFT", 4, -32)
  list:SetPoint("BOTTOMRIGHT", -26, 4)
  Skin:ScrollBar(list)
  listChild = CreateFrame("Frame", nil, list)
  listChild:SetSize(LIST_W - 30, 1)
  list:SetScrollChild(listChild)

  emptyText = Text(listChild, "GameFontDisable")
  emptyText:SetPoint("TOPLEFT", 8, -8)
  emptyText:SetWidth(LIST_W - 46)
  emptyText:SetText("No features installed. Put the ARLE_* folders into AddOns (make publish-local), then restart the game.")
  CreateCapture()

  details = CreateFrame("Frame", nil, main)
  main.details = details
  details:SetPoint("TOPLEFT", listPane, "TOPRIGHT", GAP, 0)
  details:SetPoint("BOTTOMRIGHT", -PAD, FOOT)
  -- ARL: on the window itself, the sections as boxes on it (Leveling BiS's
  -- Settings panel); Blizzard: the dark pane as before.
  if not Skin:IsOwn() then
    Skin:Panel(details)
  end

  -- The feature's own switch, top right (Leveling BiS's toggle row: "On" /
  -- "Off" before it); built-ins have none.
  details.toggle = Check(details, "ARLEDetailsSwitch")
  details.toggle:SetPoint("TOPRIGHT", -4, -8)
  details.toggle:SetScript("OnClick", function(self)
    local info = selected and ARLE:GetInfo(selected)
    if info then
      ARLE:SetModuleEnabled(info.id, not info.enabled)
    end
    self:SetChecked(info and info.enabled and true or false)
  end)
  details.toggleLabel = Text(details, "GameFontHighlightSmall")
  details.toggleLabel:SetPoint("RIGHT", details.toggle, "LEFT", -4, 0)
  details.toggleLabel:SetJustifyH("RIGHT")

  -- Everything but the foot scrolls: the header, the notes and the sections.
  details.scroll = CreateFrame("ScrollFrame", "ARLEDetailsScroll", details, "UIPanelScrollFrameTemplate")
  details.scroll:SetPoint("TOPLEFT", 0, -2)
  details.scroll:SetPoint("BOTTOMRIGHT", -20, FOOT_BTN + 12)
  Skin:ScrollBar(details.scroll)
  local content = CreateFrame("Frame", nil, details.scroll)
  content:SetSize(DETAILS_W, 1)
  details.scroll:SetScrollChild(content)
  details.content = content

  details.title = Text(content, "GameFontNormalLarge")
  details.title:SetPoint("TOPLEFT", Skin:IsOwn() and 2 or 14, -8)
  details.title:SetPoint("RIGHT", content, "RIGHT", -70, 0)
  if Skin:IsOwn() then
    details.title:SetTextColor(Skin:TitleColor())
  end
  details.status = Text(content, "GameFontHighlightSmall")
  details.status:SetPoint("TOPLEFT", details.title, "BOTTOMLEFT", 0, -4)
  details.status:SetPoint("RIGHT", content, "RIGHT", Skin:IsOwn() and -2 or -14, 0)
  details.notes = Text(content, "GameFontHighlightSmall")
  details.notes:SetPoint("TOPLEFT", details.status, "BOTTOMLEFT", 0, -8)
  details.notes:SetPoint("RIGHT", content, "RIGHT", Skin:IsOwn() and -2 or -14, 0)
  details.notes:SetTextColor(Skin:Dim())
  details.notes:SetSpacing(2)

  -- "Needs <addon>": shown instead of the settings of a feature (or page)
  -- whose outside addon is missing.
  local notice = CreateFrame("Frame", nil, content)
  notice:SetPoint("TOPLEFT", details.notes, "BOTTOMLEFT", 0, -10)
  notice:SetPoint("RIGHT", content, "RIGHT", Skin:IsOwn() and -2 or -14, 0)
  notice:SetHeight(NOTICE_H)
  Skin:Panel(notice)
  notice.icon = notice:CreateTexture(nil, "ARTWORK")
  notice.icon:SetSize(24, 24)
  notice.icon:SetPoint("LEFT", 10, 0)
  if Skin:IsOwn() then
    notice.icon:SetTexture(Skin.MEDIA .. "Warn")
    notice.icon:SetVertexColor(WARN_AMBER[1], WARN_AMBER[2], WARN_AMBER[3])
  else
    notice.icon:SetTexture(WARN_ICON)
  end
  notice.title = Text(notice, "GameFontNormal")
  notice.title:SetPoint("TOPLEFT", notice.icon, "TOPRIGHT", 8, 2)
  notice.title:SetPoint("RIGHT", -8, 0)
  notice.text = Text(notice, "GameFontHighlightSmall")
  notice.text:SetPoint("TOPLEFT", notice.title, "BOTTOMLEFT", 0, -3)
  notice.text:SetPoint("RIGHT", -8, 0)
  notice:Hide()
  details.notice = notice

  details.body = CreateFrame("Frame", nil, content)
  details.body:SetPoint("TOPLEFT", details.notes, "BOTTOMLEFT", 0, -12)
  details.body:SetPoint("RIGHT", content, "RIGHT", -2, 0)
  details.body:SetHeight(1)

  -- The foot, as Leveling BiS's Settings panel's: Reset to defaults.
  details.reset = Button(details, "Reset to defaults", 130, FOOT_BTN)
  details.reset:SetPoint("BOTTOMRIGHT", -2, 4)
  details.reset:SetScript("OnClick", function()
    if selected then
      ARLE:ResetOptions(selected)
    end
  end)

  -- Guild lock: covers both panes and swallows every click on them.
  lock = CreateFrame("Frame", nil, main)
  lock:SetPoint("TOPLEFT", listPane, "TOPLEFT", 0, 0)
  lock:SetPoint("BOTTOMRIGHT", details, "BOTTOMRIGHT", 0, 0)
  lock:SetFrameLevel(details:GetFrameLevel() + 50)
  lock:EnableMouse(true)
  lock:EnableMouseWheel(true)
  lock:SetScript("OnMouseWheel", function() end)
  local shade = lock:CreateTexture(nil, "BACKGROUND")
  shade:SetAllPoints()
  shade:SetColorTexture(0, 0, 0, 0.82)
  lock.icon = lock:CreateTexture(nil, "ARTWORK")
  lock.icon:SetSize(48, 48)
  lock.icon:SetPoint("CENTER", 0, 50)
  lock.icon:SetTexture("Interface\\DialogFrame\\UI-Dialog-Icon-AlertNew")
  lock.title = Text(lock, "GameFontNormalLarge")
  lock.title:SetPoint("TOP", lock.icon, "BOTTOM", 0, -10)
  lock.title:SetJustifyH("CENTER")
  lock.text = Text(lock, "GameFontHighlight")
  lock.text:SetPoint("TOP", lock.title, "BOTTOM", 0, -8)
  lock.text:SetWidth(WIDTH - 140)
  lock.text:SetJustifyH("CENTER")
  lock.text:SetSpacing(2)
  lock:Hide()
  main.lock = lock

  local reload = Button(main, "Reload UI", 100)
  reload:SetPoint("BOTTOMRIGHT", -PAD, (FOOT - 22) / 2) -- (centred under the panes)
  reload:SetScript("OnClick", ReloadUI)

  local hint = Text(main, "GameFontDisableSmall")
  hint:SetPoint("LEFT", main, "BOTTOMLEFT", PAD + 4, FOOT / 2)
  hint:SetPoint("RIGHT", reload, "LEFT", -8, 0)
  hint:SetText("Theme: " .. Skin:ThemeLabel() .. "  ·  /arl help")

  tinsert(UISpecialFrames, "ARLExtensionsFrame")
  main:Hide()
end

function ARLE:Toggle()
  if not self.ready then
    self:Print("Still loading.")
    return
  end
  if InCombatLockdown() then
    self:Print("Not in combat.")
    return
  end
  if not main then
    self:CreatePanel()
  end
  main:SetShown(not main:IsShown())
end

-- A hidden feature (hidden=1) whose switch and settings are a page of another entry: /arl open <it> opens that
-- page (the Auction House entry's parts).
function ARLE:ShowInside(id, hostId, page)
  self.shownInside = self.shownInside or {}
  self.shownInside[id] = { id = hostId, page = page }
end

-- Opens the panel on one module (used by the EllesmereUI options page).
function ARLE:Open(id, page)
  local inside = id and self.shownInside and self.shownInside[id]
  if inside then
    id, page = inside.id, page or inside.page
  end
  if id then
    selected, selectedPage = id, page
  end
  if not main then
    self:CreatePanel()
  end
  main:Show()
  self:RefreshUI()
end
