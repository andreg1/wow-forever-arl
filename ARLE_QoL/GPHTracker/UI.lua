-- GPH Tracker: the widget and its history drawer.
--
-- The widget is a Kit.Panel, Leveling BiS's side panel in the ARL theme
-- (0.34.0), 232 px wide:
--   title band  the coins sign (the accent while running, amber paused, grey
--               idle), the session clock, gold per hour on the right (accent),
--               the history (clock) and settings (cog) signs, the close cross
--   under it    the profit, then play / pause, stop, reset (two clicks)
-- A click on the title band unfolds the breakdown (items, coin, quest gold,
-- used, repairs, the real change in your gold) and a list with three views:
-- Log (newest first), Loot and Used (by value); another folds it (no +/-
-- buttons, the user's call 2026-12-19). The clock sign opens the drawer of
-- saved sessions below (or above) the widget: click one to see it in the
-- widget, x twice deletes it. Buttons fade until the mouse is over it (fade).
-- The play / stop / reset glyphs are our own art (Media/GPHGlyphs.tga,
-- tools/gph_tga.py), tinted.
-- No secure button anywhere, so it can be shown, moved and hidden in combat.
local _, ns = ...
local G = ns.GPH
if not G then
  return
end
local ARLE = _G.ARLExtensions
local F = G.F
local Lib = ARLE.Lib
local Items = Lib.Items
local Kit = ARLE.UI.Kit
local Skin = ARLE.Skin

local W = 232           -- widget width
local W_FOLDED = 200    -- folded (no breakdown): narrower, 0.34.1
local TOP_H = 18        -- the row under the title band
local BTN = 18          -- button height
local ROW_H = 16        -- a list row
local ROWS = 8          -- list rows shown (the rest scroll)
local HIST_W = 280
local HIST_ROW = 28
local SIGN_HISTORY, SIGN_OPTIONS, SIGN_COIN = "SignAnyTime", "PanelSettings", "SignCoin"
local HIST_ROWS = 7
local ARM = 3           -- s a two-click button stays armed
local FADED = 0.3       -- button alpha while the mouse is elsewhere
local DEFAULT_X, DEFAULT_Y = 420, 200

local GLYPHS = "Interface\\AddOns\\ARLE_QoL\\Media\\GPHGlyphs"
local GLYPH = { play = 0, pause = 1, stop = 2, reset = 3 }
local ICON = {
  coin = "Interface\\Icons\\INV_Misc_Coin_01",
  quest = "Interface\\Icons\\INV_Misc_Note_01",
  repairs = "Interface\\Icons\\Trade_BlackSmithing",
}
local TONE = {
  running = { 0.37, 0.85, 0.54 }, paused = { 0.94, 0.65, 0.29 }, idle = { 0.55, 0.55, 0.57 },
  armed = { 1, 0.35, 0.3 },
}
local KIND = {
  coin = { label = "Coin", icon = ICON.coin, verb = "Looted" },
  quest = { label = "Quest reward", icon = ICON.quest, verb = "Turned in" },
  repairs = { label = "Repairs", icon = ICON.repairs, verb = "Paid" },
  loot = { verb = "Looted" },
  used = { verb = "Used" },
}
local SOURCE = { auction = "auction house", vendor = "vendor", buy = "what a vendor sells it for" }

local UI = {}
G.UI = UI

local card, hist
local viewing -- a saved session shown in the widget instead of the current one
local faders = {}
local armedUntil = setmetatable({}, { __mode = "k" }) -- button -> GetTime() it disarms
local hovered

local function Scale()
  return math.max(0.5, (tonumber(F.db.scale) or 100) / 100)
end

local function Tip(frame, title, text)
  F:Script(frame, "OnEnter", function(self)
    Kit.SimpleTooltip(self, type(title) == "function" and title() or title,
      type(text) == "function" and text() or text)
  end)
  F:Script(frame, "OnLeave", GameTooltip_Hide)
end

local function Color(fs, c)
  fs:SetTextColor(c[1], c[2], c[3])
end

-------------------------------------------------------------------------------
-- Buttons
-------------------------------------------------------------------------------

local function SetGlyph(b, name)
  local i = GLYPH[name]
  b.glyph:SetTexCoord(i / 4, (i + 1) / 4, 0, 1)
end

-- Leveling BiS's sign button (a flat 24 x 18 button) with one of our glyphs.
local function GlyphButton(parent, name)
  local b = Skin:SignButton(parent, GLYPHS, BTN + 6, BTN, 12)
  b.glyph = b.sign
  SetGlyph(b, name)
  return b
end

local function IsArmed(b)
  return armedUntil[b] and GetTime() < armedUntil[b]
end

-- Paints a button armed (red) or not: its glyph, else its label.
local function PaintArmed(b)
  local on = IsArmed(b)
  if b.glyph then
    if on then
      b.glyph:SetVertexColor(TONE.armed[1], TONE.armed[2], TONE.armed[3])
    else
      b.glyph:SetVertexColor(0.79, 0.8, 0.83)
    end
  else
    local fs = b:GetFontString()
    if fs then
      if on then
        Color(fs, TONE.armed)
      else
        fs:SetTextColor(0.75, 0.75, 0.75)
      end
    end
  end
end

-- The first click arms the button for ARM s (red); a second one runs fn.
local function TwoClicks(b, fn)
  F:Script(b, "OnClick", function(self)
    if IsArmed(self) then
      armedUntil[self] = nil
      PaintArmed(self)
      fn(self)
      return
    end
    armedUntil[self] = GetTime() + ARM
    PaintArmed(self)
    if GameTooltip:GetOwner() == self and self:GetScript("OnEnter") then
      self:GetScript("OnEnter")(self) -- (the tooltip says "click again")
    end
    F:After(ARM + 0.05, function()
      PaintArmed(self)
    end)
  end)
end

-------------------------------------------------------------------------------
-- The data shown
-------------------------------------------------------------------------------

local function Shown()
  return viewing or G.Session()
end

local function StateOf(s)
  if not s then
    return "idle"
  end
  return s.state == "running" and "running" or (s.state == "paused" and "paused" or "idle")
end

local function When(at)
  return at and date("%d %b %H:%M", at) or "?"
end

-- The Log: one line per item looted or used, and one each for coin, quest
-- gold and repairs, with their totals; the latest activity first.
local function GroupedLog(s)
  local out = {}
  -- (sessions from before 0.29.2 have no times on their lines: read them from the log)
  local lastAt = {}
  for _, line in ipairs(s.log or {}) do
    local key = line.k .. ":" .. (line.key or "")
    lastAt[key] = line.at
  end
  for _, k in ipairs({ "loot", "used" }) do
    for key, e in pairs(s[k] or {}) do
      out[#out + 1] = { k = k, id = e.id, link = e.link, n = e.n, each = e.each, src = e.src,
        value = e.each and (k == "used" and -e.each * e.n or e.each * e.n),
        at = e.last or lastAt[k .. ":" .. key], first = e.first, times = e.times }
    end
  end
  local t = G.Totals(s)
  for _, k in ipairs({ "coin", "quest", "repairs" }) do
    local v = t and t[k] or 0
    if v > 0 then
      local m = s.money and s.money[k] or {}
      out[#out + 1] = { k = k, icon = KIND[k].icon, name = KIND[k].label, value = k == "repairs" and -v or v,
        at = m.last or lastAt[k .. ":"], first = m.first, times = m.times }
    end
  end
  table.sort(out, function(a, b)
    if (a.at or 0) ~= (b.at or 0) then
      return (a.at or 0) > (b.at or 0)
    end
    return math.abs(a.value or 0) > math.abs(b.value or 0)
  end)
  return out
end

-- The list's lines for a view: { icon, link, name, n, value, each, src, at, k, id }.
local function Lines(s, which)
  local out = {}
  if not s then
    return out
  end
  if which == "log" then
    return GroupedLog(s)
  end
  local t = G.Totals(s)
  local list = which == "used" and s.used or s.loot
  for _, e in pairs(list or {}) do
    out[#out + 1] = { k = which, id = e.id, link = e.link, n = e.n, each = e.each, src = e.src,
      value = e.each and (which == "used" and -e.each * e.n or e.each * e.n) }
  end
  table.sort(out, function(a, b)
    return math.abs(a.value or 0) > math.abs(b.value or 0)
  end)
  -- money first: coin and quest gold with the loot, repairs with what was used
  local money = which == "used" and { "repairs" } or { "quest", "coin" }
  for _, k in ipairs(money) do
    local v = t and t[k] or 0
    if v > 0 then
      table.insert(out, 1, { k = k, icon = KIND[k].icon, name = KIND[k].label, value = k == "repairs" and -v or v })
    end
  end
  return out
end

UI.Lines = Lines -- (what a view lists, for the report and the tests)

-------------------------------------------------------------------------------
-- List rows
-------------------------------------------------------------------------------

local function RowTooltip(row)
  local d = row.data
  if not d then
    return
  end
  GameTooltip:SetOwner(row, Kit.TooltipSide(row))
  if d.link or d.id then
    if d.link then
      GameTooltip:SetHyperlink((d.link:match("|H(item:[^|]+)|h")) or ("item:" .. d.id))
    else
      GameTooltip:SetItemByID(d.id)
    end
    GameTooltip:AddLine(" ")
    if d.each then
      GameTooltip:AddDoubleLine("Worth each", G.Money(d.each) .. "  |cff999999" .. (SOURCE[d.src] or "?") .. "|r",
        0.8, 0.8, 0.8, 1, 1, 1)
      if (d.n or 1) > 1 then
        GameTooltip:AddDoubleLine("x" .. d.n, G.Money(d.each * d.n), 0.8, 0.8, 0.8, 1, 1, 1)
      end
    else
      GameTooltip:AddLine("No price yet: the game is still loading this item.", 0.6, 0.6, 0.6, true)
    end
  else
    GameTooltip:SetText(d.name or "?", 1, 1, 1)
    GameTooltip:AddDoubleLine(d.k == "repairs" and "Spent" or "Got", G.Money(math.abs(d.value or 0)),
      0.8, 0.8, 0.8, 1, 1, 1)
  end
  if d.at then
    local verb = KIND[d.k] and KIND[d.k].verb or "At"
    local times = d.times and d.times > 1 and (" " .. d.times .. " times, first " .. date("%H:%M", d.first or d.at)
      .. ", last ") or " "
    GameTooltip:AddLine(verb .. times .. date("%H:%M", d.at), 0.6, 0.6, 0.6)
  end
  GameTooltip:Show()
end

local function ListRow(i)
  local rows = card.rows
  local row = rows[i]
  if row then
    return row
  end
  row = CreateFrame("Button", nil, card.child)
  row:SetHeight(ROW_H)
  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(ROW_H - 2, ROW_H - 2)
  row.icon:SetPoint("LEFT", 1, 0)
  row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  row.value = Kit.Text(row, "GameFontHighlightSmall")
  row.value:SetPoint("RIGHT", -2, 0)
  row.value:SetJustifyH("RIGHT")
  row.value:SetWordWrap(false)
  row.name = Kit.Text(row, "GameFontHighlightSmall")
  row.name:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)
  row.name:SetPoint("RIGHT", row.value, "LEFT", -4, 0)
  row.name:SetWordWrap(false)
  local hl = row:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 1, 1, 0.06)
  F:Script(row, "OnEnter", RowTooltip)
  F:Script(row, "OnLeave", GameTooltip_Hide)
  F:Script(row, "OnClick", function(self)
    local d = self.data
    if d and d.link and IsModifiedClick and IsModifiedClick("CHATLINK") and ChatEdit_InsertLink then
      ChatEdit_InsertLink(d.link)
    end
  end)
  rows[i] = row
  return row
end

local function PaintRow(row, d)
  row.data = d
  local icon = d.icon or (d.id and Items.GetIcon and Items.GetIcon(d.id)) or "Interface\\Icons\\INV_Misc_QuestionMark"
  row.icon:SetTexture(icon)
  local name = d.link or (d.id and Items.Link(d.id)) or d.name or "?"
  if d.n and d.n > 1 then
    name = name .. " |cff999999x" .. d.n .. "|r"
  end
  row.name:SetText(name)
  if d.value then
    row.value:SetText(G.Money(d.value))
    if d.value < 0 then
      row.value:SetTextColor(1, 0.55, 0.55)
    else
      row.value:SetTextColor(1, 1, 1)
    end
  else
    row.value:SetText("|cff888888...|r")
  end
end

-------------------------------------------------------------------------------
-- The history drawer
-------------------------------------------------------------------------------

local function PlaceHistory()
  if not (hist and hist:IsShown() and card) then
    return
  end
  hist:SetScale(card:GetScale())
  -- docked: beside the column, away from the screen's edge (ARLE.UI.Dock)
  if ARLE.UI.Dock and ARLE.UI.Dock:PlaceExtra(F.id, hist) then
    return
  end
  hist:ClearAllPoints()
  local bottom = card:GetBottom() or 0
  if bottom * card:GetEffectiveScale() - hist:GetHeight() * hist:GetEffectiveScale() > 0 then
    hist:SetPoint("TOPLEFT", card, "BOTTOMLEFT", 0, -2)
  else
    hist:SetPoint("BOTTOMLEFT", card, "TOPLEFT", 0, 2)
  end
end

local function SessionTooltip(owner, s)
  local t = G.Totals(s)
  GameTooltip:SetOwner(owner, Kit.TooltipSide(owner))
  GameTooltip:SetText(s.zone or "Session", 1, 1, 1)
  GameTooltip:AddLine(When(s.started) .. "  ·  " .. Lib.FormatDuration(t.elapsed)
    .. (s.auto and "  ·  started on entering" or ""), 0.6, 0.6, 0.6)
  GameTooltip:AddLine(" ")
  local function Line(label, v, neg)
    if v and v ~= 0 then
      GameTooltip:AddDoubleLine(label, G.Money(neg and -v or v), 0.8, 0.8, 0.8, 1, 1, 1)
    end
  end
  Line("Items looted", t.loot)
  Line("Coin", t.coin)
  Line("Quest rewards", t.quest)
  Line("Consumables used", t.used, true)
  Line("Repairs", t.repairs, true)
  local r, g, b = G.ProfitColor(t.profit)
  GameTooltip:AddDoubleLine("Profit", G.Money(t.profit), 1, 0.82, 0, r, g, b)
  if t.gph then
    GameTooltip:AddDoubleLine("Per hour", G.Money(t.gph), 1, 0.82, 0, r, g, b)
  end
  local top = Lines(s, "loot")
  local shown = 0
  for _, d in ipairs(top) do
    if d.link and shown < 6 then
      if shown == 0 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Best loot", 1, 0.82, 0)
      end
      shown = shown + 1
      GameTooltip:AddDoubleLine(d.link .. (d.n > 1 and (" x" .. d.n) or ""), G.Money(d.value or 0), 1, 1, 1, 1, 1, 1)
    end
  end
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine("Click to see it in the widget. x twice deletes it.", 0.6, 0.6, 0.6, true)
  GameTooltip:Show()
end

local function HistRow(i)
  local row = hist.rows[i]
  if row then
    return row
  end
  row = CreateFrame("Button", nil, hist.child)
  row:SetHeight(HIST_ROW)
  row.bar = row:CreateTexture(nil, "ARTWORK")
  row.bar:SetPoint("TOPLEFT", 0, -2)
  row.bar:SetPoint("BOTTOMLEFT", 0, 2)
  row.bar:SetWidth(2)
  row.del = Kit.SmallButton(row, "x", 18)
  row.del:SetHeight(14)
  row.del:SetPoint("RIGHT", -2, 0)
  TwoClicks(row.del, function(btn)
    local entry = btn:GetParent().entry
    if entry == viewing then
      viewing = nil
    end
    G.Delete(entry)
  end)
  Tip(row.del, function()
    return IsArmed(row.del) and "Click again to delete" or "Delete this session"
  end, function()
    return IsArmed(row.del) and nil or "Click twice."
  end)
  PaintArmed(row.del)
  row.name = Kit.Text(row, "GameFontHighlightSmall")
  row.name:SetPoint("TOPLEFT", 6, -2)
  row.name:SetWordWrap(false)
  row.profit = Kit.Text(row, "GameFontHighlightSmall")
  row.profit:SetPoint("TOPRIGHT", -26, -2)
  row.profit:SetJustifyH("RIGHT")
  row.name:SetPoint("TOPRIGHT", row.profit, "TOPLEFT", -4, 0)
  row.sub = Kit.Text(row, "GameFontDisableSmall")
  row.sub:SetPoint("BOTTOMLEFT", 6, 3)
  row.sub:SetWordWrap(false)
  row.gph = Kit.Text(row, "GameFontDisableSmall")
  row.gph:SetPoint("BOTTOMRIGHT", -26, 3)
  row.gph:SetJustifyH("RIGHT")
  row.sub:SetPoint("BOTTOMRIGHT", row.gph, "BOTTOMLEFT", -4, 0)
  local hl = row:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 1, 1, 0.06)
  F:Script(row, "OnClick", function(self)
    UI.View(self.entry ~= viewing and self.entry or nil)
  end)
  F:Script(row, "OnEnter", function(self)
    if self.entry then
      SessionTooltip(self, self.entry)
    end
  end)
  F:Script(row, "OnLeave", GameTooltip_Hide)
  hist.rows[i] = row
  return row
end

local function PaintHistory()
  if not (hist and hist:IsShown()) then
    return
  end
  local h = G.History()
  local width = hist.scroll:GetWidth()
  hist.child:SetWidth(width and width > 0 and width or HIST_W - 40)
  local ar, ag, ab = Skin:Accent()
  for i, s in ipairs(h) do
    local row = HistRow(i)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", 0, -(i - 1) * HIST_ROW)
    row:SetPoint("RIGHT", hist.child, "RIGHT")
    row.entry = s
    local t = G.Totals(s)
    row.name:SetText(s.zone or "Session")
    row.profit:SetText(G.Money(t.profit))
    row.profit:SetTextColor(G.ProfitColor(t.profit))
    row.sub:SetText(When(s.started) .. " · " .. Lib.FormatDuration(t.elapsed))
    row.gph:SetText(t.gph and (G.Short(t.gph) .. "/h") or "")
    row.bar:SetColorTexture(ar, ag, ab, 0.9)
    row.bar:SetShown(s == viewing)
    armedUntil[row.del] = nil
    PaintArmed(row.del)
    row:Show()
  end
  for i = #h + 1, #hist.rows do
    hist.rows[i]:Hide()
  end
  hist.child:SetHeight(math.max(1, #h * HIST_ROW))
  hist.empty:SetShown(#h == 0)
  hist.clear:SetEnabled(#h > 0)
end

local function BuildHistory()
  hist = Kit.Panel(F, { width = HIST_W, icon = SIGN_HISTORY, title = "Past sessions", close = function()
    hist:Hide()
    if card then
      card.history:SetLit(false)
    end
  end })
  hist.rows = {}
  hist.clear = Kit.SmallButton(hist, "Clear all", 60)
  hist.clear:SetFrameLevel(hist.head:GetFrameLevel() + 2)
  hist.clear:SetPoint("RIGHT", hist.close, "LEFT", -6, 0)
  hist.status:SetPoint("RIGHT", hist.clear, "LEFT", -4, 0)
  TwoClicks(hist.clear, function()
    viewing = nil
    G.ClearHistory()
  end)
  Tip(hist.clear, function()
    return IsArmed(hist.clear) and "Click again to delete them all" or "Delete every saved session"
  end, function()
    return IsArmed(hist.clear) and nil or "Click twice."
  end)
  PaintArmed(hist.clear)
  hist.scroll, hist.child = Kit.Scroll(hist.body)
  hist.scroll:SetPoint("TOPLEFT", 0, 0)
  hist.scroll:SetPoint("BOTTOMRIGHT", -14, 0)
  hist.empty = Kit.Text(hist.body, "GameFontDisableSmall")
  hist.empty:SetPoint("TOPLEFT", 4, -6)
  hist.empty:SetText("No saved sessions yet. Stop a session to keep it here.")
  hist:SetBodyHeight(HIST_ROWS * HIST_ROW)
end

function UI.ToggleHistory()
  if not hist then
    BuildHistory()
  end
  if hist:IsShown() then
    hist:Hide()
    card.history:SetLit(false)
    return
  end
  hist:Show()
  card.history:SetLit(true)
  PlaceHistory()
  PaintHistory()
end

-------------------------------------------------------------------------------
-- The widget
-------------------------------------------------------------------------------

local function SetDrag()
  card:SetLocked(F.db.locked)
end

local function PlayTip()
  local s = G.Session()
  if not s then
    return "Start", "Starts a new session: from now on, loot and the consumables you use are counted."
  elseif s.state == "running" then
    return "Pause", "Stops the clock and the counting until you press it again."
  end
  local why = s.why == "afk" and "Paused while you were away." or (s.why == "offline"
    and "Paused while you were offline." or nil)
  return "Resume", why
end

local function Cell(parent)
  local c = CreateFrame("Frame", nil, parent)
  c:SetHeight(14)
  c.label = Kit.Text(c, "GameFontDisableSmall")
  c.label:SetPoint("LEFT", 0, 0)
  c.value = Kit.Text(c, "GameFontHighlightSmall")
  c.value:SetPoint("RIGHT", 0, 0)
  c.value:SetJustifyH("RIGHT")
  c:EnableMouse(true)
  return c
end

local CELLS = {
  { key = "loot", label = "Items", tip = "What the items you looted are worth (each at the price picked in the "
    .. "settings, taken when it dropped)." },
  { key = "used", label = "Used", neg = true, tip = "What the potions, food, ammo and reagents you used cost." },
  { key = "coin", label = "Coin", tip = "Gold looted from mobs and chests, your share in a group included." },
  { key = "repairs", label = "Repairs", neg = true, tip = "Paid for repairs during the session." },
  { key = "quest", label = "Quest", tip = "Gold from quest rewards." },
  { key = "gold", label = "Gold", tip = "How much the gold you carry changed: what you really earned and spent "
    .. "in coin, selling and buying included (items still in your bags aren't in it)." },
}

local function BuildBody()
  local body = card.body
  local rule = Kit.Rule(body, 0.08)
  rule:SetPoint("TOPLEFT", 0, -2)
  rule:SetPoint("TOPRIGHT", 0, -2)

  -- "Viewing a saved session" line
  body.viewBar = CreateFrame("Frame", nil, body)
  body.viewBar:SetHeight(BTN)
  body.viewBar:SetPoint("TOPLEFT", 0, -8)
  body.viewBar:SetPoint("RIGHT", 0, 0)
  body.viewNow = Kit.SmallButton(body.viewBar, "Now", 40)
  body.viewNow:SetPoint("RIGHT", 0, 0)
  F:Script(body.viewNow, "OnClick", function()
    UI.View(nil)
  end)
  Tip(body.viewNow, "Back to now", "Shows the current session again.")
  body.viewText = Kit.Text(body.viewBar, "GameFontNormalSmall")
  body.viewText:SetPoint("LEFT", 0, 0)
  body.viewText:SetPoint("RIGHT", body.viewNow, "LEFT", -4, 0)
  body.viewText:SetWordWrap(false)

  body.grid = CreateFrame("Frame", nil, body)
  body.grid:SetHeight(3 * 14)
  body.cells = {}
  local colW = (W - 2 * (Kit.PANEL.pad + Skin.EDGE) - 10) / 2
  for i, spec in ipairs(CELLS) do
    local c = Cell(body.grid)
    c:SetWidth(colW)
    local col, line = (i - 1) % 2, math.floor((i - 1) / 2)
    c:SetPoint("TOPLEFT", col * (colW + 10), -line * 14)
    c.label:SetText(spec.label)
    Tip(c, spec.label, spec.tip)
    c.spec = spec
    body.cells[#body.cells + 1] = c
  end

  body.tabs = CreateFrame("Frame", nil, body)
  body.tabs:SetHeight(BTN)
  body.tabs:SetPoint("LEFT", 0, 0)
  body.tabs:SetPoint("RIGHT", 0, 0)
  body.filters = Kit.FilterButtons(body.tabs, {
    { key = "log", label = "Log", width = 40, tip = "Everything looted and used, one line per item and one for coin, "
      .. "the latest first." },
    { key = "loot", label = "Loot", width = 44, tip = "What you looted, the most valuable first." },
    { key = "used", label = "Used", width = 44, tip = "The consumables you used, and repairs." },
  }, function()
    return F.char.view or "log"
  end, function(key)
    F.char.view = key
    UI.Refresh()
  end)

  card.scroll, card.child = Kit.Scroll(body)
  card.scroll:SetPoint("TOPLEFT", body.tabs, "BOTTOMLEFT", 0, -4)
  card.scroll:SetPoint("TOPRIGHT", body.tabs, "BOTTOMRIGHT", -18, -4)
  card.scroll:SetHeight(ROWS * ROW_H)
  card.rows = {}
  card.empty = Kit.Text(body, "GameFontDisableSmall")
  card.empty:SetPoint("TOPLEFT", card.scroll, "TOPLEFT", 2, -3)
  card.empty:SetPoint("TOPRIGHT", card.scroll, "TOPRIGHT", 16, -3)
  card.empty:SetWordWrap(true)
end

-- Lays the body out (with or without the "viewing" line); returns its height.
local function LayoutBody()
  local body = card.body
  local y = 8
  body.viewBar:SetShown(viewing ~= nil)
  if viewing then
    y = y + BTN + 4
  end
  body.grid:ClearAllPoints()
  body.grid:SetPoint("TOPLEFT", 0, -y)
  body.grid:SetPoint("RIGHT", 0, 0)
  -- (two columns across the body: wider while docked in a wider column)
  local colW = ((card:GetWidth() or W) - 2 * (Kit.PANEL.pad + Skin.EDGE) - 10) / 2
  for i, c in ipairs(body.cells) do
    local col, line = (i - 1) % 2, math.floor((i - 1) / 2)
    c:SetWidth(colW)
    c:ClearAllPoints()
    c:SetPoint("TOPLEFT", col * (colW + 10), -line * 14)
  end
  y = y + 3 * 14 + 6
  body.tabs:ClearAllPoints()
  body.tabs:SetPoint("TOPLEFT", 0, -y)
  body.tabs:SetPoint("RIGHT", 0, 0)
  y = y + BTN + 4 + ROWS * ROW_H
  return y
end

local function Build()
  card = Kit.Panel(F, { width = W, icon = SIGN_COIN, title = "--:--", top = TOP_H,
    folded = function()
      return not F.char.expanded
    end,
    onFold = function(folded)
      F.char.expanded = not folded or nil
      UI.Refresh()
    end,
    close = function()
      UI.Hide()
    end,
    move = { x = DEFAULT_X, y = DEFAULT_Y, onMoved = PlaceHistory, dock = { id = F.id, width = function()
      return F.char.expanded and W or W_FOLDED
    end,
      onWidth = function()
        UI.Refresh() -- (the breakdown's two columns follow the width)
      end } },
    onEnter = function(head)
      Kit.SimpleTooltip(head, "Gold per hour", "The profit divided by the session's time (shown after "
        .. G.MIN_GPH .. " s): the items looted, coin and quest gold, minus what you used and repairs.\n\n"
        .. (F.char.expanded and "Click to fold it." or "Click for everything you looted and used.")
        .. " Drag to move it.")
    end,
    onLeave = GameTooltip_Hide,
  })
  Tip(card.close, "Hide", "The session goes on. /arl gph brings the widget back.")
  -- gold per hour on the band's right end, in the accent
  card.gph = card.status
  card.gph:SetJustifyH("RIGHT")
  card.options = card:AddSign(SIGN_OPTIONS, { "Settings", "Auto-start in dungeons, what counts, how items are "
    .. "valued." }, function()
    ARLE:Open(F.id)
  end)
  card.history = card:AddSign(SIGN_HISTORY, { "Past sessions", "The sessions you stopped, with what each brought "
    .. "in." }, function()
    UI.ToggleHistory()
  end)

  local top = card.top
  card.reset = GlyphButton(top, "reset")
  card.reset:SetPoint("RIGHT", 0, 0)
  TwoClicks(card.reset, function()
    G.Reset()
  end)
  Tip(card.reset, function()
    return IsArmed(card.reset) and "Click again to reset" or "Reset"
  end, function()
    return IsArmed(card.reset) and "Clears this session's count and clock, without saving it."
      or "Clears this session's count and clock, without saving it. Click twice."
  end)
  card.stop = GlyphButton(top, "stop")
  card.stop:SetPoint("RIGHT", card.reset, "LEFT", -2, 0)
  F:Script(card.stop, "OnClick", function()
    G.Stop()
  end)
  Tip(card.stop, "Stop", "Ends the session and saves it with your past sessions (the clock sign).")
  card.play = GlyphButton(top, "play")
  card.play:SetPoint("RIGHT", card.stop, "LEFT", -2, 0)
  F:Script(card.play, "OnClick", function()
    G.Toggle()
  end)
  Tip(card.play, function()
    return (PlayTip())
  end, function()
    return select(2, PlayTip())
  end)
  card.profit = Kit.Text(top, "GameFontHighlightSmall")
  card.profit:SetPoint("LEFT", 0, 0)
  card.profit:SetPoint("RIGHT", card.play, "LEFT", -4, 0)
  card.profit:SetWordWrap(false)
  for _, b in ipairs({ card.play, card.stop, card.reset, card.options, card.history }) do
    faders[#faders + 1] = b
  end
  BuildBody()
  card:SetScale(Scale())
  card.place()
  SetDrag()
end

local function PaintButtons(s)
  local state = StateOf(s)
  SetGlyph(card.play, state == "running" and "pause" or "play")
  card.play.glyph:SetVertexColor(0.79, 0.8, 0.83)
  card.stop:SetEnabled(s ~= nil)
  card.reset:SetEnabled(s ~= nil)
  card.stop.glyph:SetVertexColor(0.79, 0.8, 0.83)
  PaintArmed(card.reset)
end

-- The texts that change every second.
local function Tick()
  if not (card and card:IsShown()) then
    return
  end
  local s = G.Session()
  local state = StateOf(s)
  local tone = TONE[state]
  if state == "running" then
    card:SetIconColor()
  else
    card:SetIconColor(tone[1], tone[2], tone[3])
  end
  local t = G.Totals(s)
  card:SetTitle(s and Lib.FormatTime(t.elapsed) or "--:--")
  local ar, ag, ab = Skin:Accent()
  card.gph:SetTextColor(ar, ag, ab)
  if t and t.gph then
    card.gph:SetText(G.Short(t.gph) .. "|cff999999/h|r")
  else
    card.gph:SetText("|cff888888-- /h|r")
  end
  if t then
    card.profit:SetText("|cff999999Profit|r " .. G.Money(t.profit))
  else
    card.profit:SetText("|cff888888Not running: press play|r")
  end
  if F.char.expanded then
    local v = Shown()
    local vt = G.Totals(v)
    for _, c in ipairs(card.body.cells) do
      local key = c.spec.key
      local value
      if key == "gold" then
        if v then
          local now = v.money1 or (v == G.Session() and (Lib.Call(GetMoney))) or nil
          value = now and v.money0 and (now - v.money0) or nil
        end
      else
        value = vt and vt[key]
      end
      if not value then
        c.value:SetText("|cff888888-|r")
      elseif key == "gold" then
        c.value:SetText(G.Money(value, true))
      else
        c.value:SetText(G.Money(c.spec.neg and -value or value))
      end
      c.value:SetTextColor(1, 1, 1)
    end
  end
end
UI.Tick = Tick

function UI.Refresh()
  if not (card and card:IsShown()) then
    PaintHistory()
    return
  end
  if viewing and not tContains(G.History(), viewing) then
    viewing = nil
  end
  local s = G.Session()
  PaintButtons(s)
  local expanded = F.char.expanded
  card.body:SetShown(expanded and true or false)
  local bodyH = 0
  if expanded then
    local v = Shown()
    bodyH = LayoutBody()
    if viewing then
      card.body.viewText:SetText((viewing.zone or "Session") .. " |cff999999" .. When(viewing.started) .. "|r")
    end
    local which = F.char.view or "log"
    card.body.filters.Paint()
    for _, b in ipairs(card.body.filters) do
      local fs = b:GetFontString()
      if fs and b.key == which then
        local ar, ag, ab = Skin:Accent()
        fs:SetTextColor(ar, ag, ab)
      elseif fs then
        fs:SetTextColor(0.75, 0.75, 0.75)
      end
    end
    local lines = Lines(v, which)
    local width = card.scroll:GetWidth()
    card.child:SetWidth(width and width > 0 and width or W - 40)
    for i, d in ipairs(lines) do
      local row = ListRow(i)
      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
      row:SetPoint("RIGHT", card.child, "RIGHT")
      PaintRow(row, d)
      row:Show()
    end
    for i = #lines + 1, #card.rows do
      card.rows[i]:Hide()
    end
    card.child:SetHeight(math.max(1, #lines * ROW_H))
    card.empty:SetShown(#lines == 0)
    if not v then
      card.empty:SetText("Press play to start a session. The pocket watch shows the ones you've saved.")
    elseif which == "used" then
      card.empty:SetText("Nothing used yet.")
    else
      card.empty:SetText("Nothing looted yet.")
    end
  end
  card:SetBodyHeight(bodyH)
  Tick()
  PlaceHistory()
  PaintHistory()
end

-- Shows a saved session in the widget (nil = the current one again).
function UI.View(entry)
  viewing = entry
  if entry then
    F.char.expanded = true
  end
  UI.Refresh()
end

-- Every 0.2 s while shown: the buttons fade unless the mouse is over the widget.
function UI.Hover()
  if not (card and card:IsShown()) then
    return
  end
  local over = card:IsMouseOver() or (hist and hist:IsShown() and hist:IsMouseOver())
  if over == hovered then
    return
  end
  hovered = over
  local alpha = (over or F.db.fade == false) and 1 or FADED
  for _, b in ipairs(faders) do
    b:SetAlpha(alpha)
  end
end

local function Apply()
  if not card then
    return
  end
  local s = Scale()
  if card:GetScale() ~= s then
    card:SetScale(s)
    card.place()
  end
  SetDrag()
  hovered = nil
  UI.Hover()
end

function UI.Options()
  Apply()
  UI.Refresh()
end

local hiddenByCombat
function UI.Show(auto)
  F.char.shown = true
  if not card then
    Build()
  end
  if hiddenByCombat then
    return
  end
  card:Show()
  Apply()
  UI.Refresh()
  if auto then
    F:Debug("widget shown for the new session")
  end
end

function UI.Hide()
  F.char.shown = nil
  if card then
    card:Hide()
    card.history:SetLit(false)
  end
  if hist then
    hist:Hide()
  end
end

function UI.Toggle()
  if card and card:IsShown() then
    UI.Hide()
  else
    UI.Show()
  end
end

function UI.Combat(inCombat)
  if inCombat and F.db.hideInCombat and card and card:IsShown() then
    hiddenByCombat = true
    card:Hide()
    if hist then
      hist:Hide()
    end
  elseif not inCombat and hiddenByCombat then
    hiddenByCombat = nil
    if F.char.shown then
      UI.Show()
    end
  end
end

-- At enable: back as it was.
function UI.Init()
  hiddenByCombat, viewing, hovered = nil, nil, nil
  if F.char.shown then
    UI.Show()
  end
end

function UI.Off()
  if card then
    card:Hide()
  end
  if hist then
    hist:Hide()
  end
  hiddenByCombat = nil
end

function UI.Shown()
  return card and card:IsShown() or false
end

function UI.ResetPosition()
  if card then
    card.place()
    PlaceHistory()
  end
end
