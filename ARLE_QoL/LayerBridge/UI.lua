-- Layer Bridge: the box (layer, status, Host, Swap) and its three drawers
-- (Networks, History, Options). Built from Kit.Panel, Leveling BiS's side
-- panel in the ARL theme (0.34.0): the layers sign and "Layer B" on the title
-- band, the drawers' signs (nodes, clock, cog) on its right; a click on the
-- title folds the box to that band alone, with the status and a small Swap
-- button on it (Layer Anarchy's slim bar), and a drag moves it. The sign
-- takes the state's colour: green while swapping, amber on trouble, gold
-- while hosting. The box holds no secure button (the Swap key binding is the
-- host's own button), so it can be moved, shown and hidden in combat.
local _, ns = ...
local LB = ns.LayerBridge
if not LB then
  return
end
local ARLE = _G.ARLExtensions
local F = LB.F
local Kit = ARLE.UI.Kit
local Skin = ARLE.Skin

local W, W_FOLDED, BTN_H, HOST_W, MINI_W = 252, 200, 22, 84, 46 -- (folded: narrower, 0.34.1)
local ROW_H, COL_W, PILL_W = 15, 40, 34
local DEFAULT_Y = -200
local SIGN = { layer = "SignLayers", network = "SignSpec", history = "SignAnyTime", options = "PanelSettings" }
-- status text colours, and the sign's colour per state
local TONE = {
  idle = { 0.73, 0.73, 0.71 }, swap = { 0.37, 0.85, 0.54 }, fail = { 0.94, 0.65, 0.29 },
  host = { 0.91, 0.80, 0.42 }, off = { 0.46, 0.47, 0.49 }, warn = { 0.94, 0.65, 0.29 },
}
local EDGE = { swap = { 0.37, 0.85, 0.54 }, fail = { 0.94, 0.65, 0.29 }, host = { 0.91, 0.80, 0.42 } }

local UI = {}
LB.UI = UI

local box, open
local drawers = {}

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

-------------------------------------------------------------------------------
-- Drawers
-------------------------------------------------------------------------------

local function PlaceDrawer(d)
  d:SetScale(Scale())
  -- docked: beside the column, away from the screen's edge (ARLE.UI.Dock)
  if ARLE.UI.Dock and ARLE.UI.Dock:PlaceExtra(F.id, d) then
    return
  end
  d:ClearAllPoints()
  local bottom = box:GetBottom() or 0
  if bottom * box:GetEffectiveScale() - d:GetHeight() * d:GetEffectiveScale() > 0 then
    d:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 0, -2)
  else
    d:SetPoint("BOTTOMLEFT", box, "TOPLEFT", 0, 2)
  end
end

local function PaintSigns()
  if not box then
    return
  end
  for key, b in pairs(box.drawerSigns or {}) do
    b:SetLit(open ~= nil and open == drawers[key])
  end
end

local function CloseDrawer()
  if open then
    open:Hide()
    open = nil
  end
  PaintSigns()
end

local function ToggleDrawer(key)
  local d = drawers[key]
  if open == d then
    return CloseDrawer()
  end
  CloseDrawer()
  if box and F.db.minimized then
    ARLE:SetOption(F.id, "minimized", false)
  end
  open = d
  d.sync()
  d:Show()
  PlaceDrawer(d)
  PaintSigns()
end
UI.ToggleDrawer = ToggleDrawer

-- A Kit.Panel with the drawer's sign and title on its band, its close cross,
-- and a body frame under the band.
local function Drawer(key, title)
  local d = Kit.Panel(F, { width = W, icon = SIGN[key], title = title, close = CloseDrawer })
  d:SetFrameStrata("MEDIUM")
  function d.SetBody(h)
    d:SetBodyHeight(math.max(1, h))
  end
  -- A control on the band, left of the close cross (right to left).
  function d.OnBand(frame, gap)
    frame:SetParent(d)
    frame:SetFrameLevel(d.head:GetFrameLevel() + 2)
    frame:ClearAllPoints()
    frame:SetPoint("RIGHT", d.bandLeft or d.close, "LEFT", -(gap or 6), 0)
    d.bandLeft = frame
    d.status:SetPoint("RIGHT", frame, "LEFT", -4, 0)
  end
  drawers[key] = d
  return d
end

local function Cell(parent, template, justify)
  local fs = Kit.Text(parent, template or "GameFontHighlightSmall")
  fs:SetJustifyH(justify or "RIGHT")
  fs:SetWordWrap(false)
  return fs
end

local function DrawCell(fs, n, text, color)
  fs:SetText(n and (text or tostring(n)) or "-")
  if not n or n == 0 then
    fs:SetTextColor(0.45, 0.45, 0.47)
  elseif color then
    fs:SetTextColor(color[1], color[2], color[3])
  else
    fs:SetTextColor(0.9, 0.9, 0.9)
  end
end

-- A row of right-aligned columns; returns the cells (first = leftmost).
local function Columns(row, n, template, rightInset)
  local cells = {}
  for j = 1, n do
    local fs = Cell(row, template)
    fs:SetWidth(COL_W)
    fs:SetPoint("RIGHT", -(rightInset or 0) - (n - j) * COL_W, 0)
    cells[j] = fs
  end
  return cells
end

local function Row(body, y)
  local r = CreateFrame("Frame", nil, body)
  r:SetHeight(ROW_H)
  r:SetPoint("TOPLEFT", 0, -y)
  r:SetPoint("TOPRIGHT", 0, -y)
  return r
end

local function Left(r, text, template)
  local fs = Cell(r, template or "GameFontNormalSmall", "LEFT")
  fs:SetPoint("LEFT", 0, 0)
  fs:SetText(text)
  return fs
end

local function Header(body, y, names, title, inset)
  local r = Row(body, y)
  if title then
    Left(r, title, "GameFontDisableSmall")
  end
  for j, fs in ipairs(Columns(r, #names, "GameFontDisableSmall", inset)) do
    fs:SetText(names[j])
  end
  return y + ROW_H
end

local function Section(body, y, title)
  local r = Row(body, y + 4)
  local fs = Left(r, title, "GameFontNormalSmall")
  local ar, ag, ab = Skin:Accent()
  fs:SetTextColor(ar, ag, ab)
  return y + ROW_H + 4
end

local netRows, grid = {}, {}

local function BuildNetwork()
  local d = Drawer("network", "Networks")
  local seg = CreateFrame("Frame", nil, d)
  seg:SetSize(88, 16)
  d.OnBand(seg) -- (on the band before its buttons are made, so they sit over it)
  d.seg = Kit.FilterButtons(seg, {
    { key = "hour", label = "1h", width = 30, tip = "The last hour" },
    { key = "session", label = "Session", width = 56, tip = "Since you logged in" },
  }, function()
    return F.char.statsWindow == "session" and "session" or "hour"
  end, function(key)
    F.char.statsWindow = key
    d.sync()
  end)
  local body = d.body
  local y = Header(body, 0, { "Seen", "Talking", "Hosts" }, "Network", PILL_W + 4)
  for _, net in ipairs(LB.nets) do
    local r = Row(body, y)
    r:SetHeight(ROW_H + 2)
    r.net = net
    r.name = Left(r, net.name, "GameFontHighlightSmall")
    r.pill = Kit.SmallButton(r, "On", PILL_W)
    r.pill:SetHeight(ROW_H)
    r.pill:SetPoint("RIGHT", 0, 0)
    F:Script(r.pill, "OnClick", function()
      ARLE:SetOption(F.id, net.key, F.db[net.key] == false)
      d.sync()
    end)
    Tip(r.pill, net.name, function()
      local native = LB.Native(net)
      if native then
        return (net.desc or "") .. "\n\n" .. native .. " is loaded: its users are answered by it, not by ARL."
      end
      return (net.desc or "") .. "\n\nClick to turn it " .. (F.db[net.key] == false and "on." or "off.")
    end)
    r.cells = Columns(r, 3, "GameFontHighlightSmall", PILL_W + 4)
    netRows[#netRows + 1] = r
    y = y + ROW_H + 2
  end
  y = Section(body, y, "Your swaps")
  y = Header(body, y, { "Count", "Avg", "Best", "Hour" })
  local r = Row(body, y)
  Left(r, "Swaps", "GameFontHighlightSmall")
  grid.swaps = Columns(r, 4)
  y = y + ROW_H
  y = Header(body, y, { "Taken", "Same", "Late" }, nil, COL_W)
  r = Row(body, y)
  Left(r, "Invites", "GameFontHighlightSmall")
  Tip(r, "Invites", "Taken: invites accepted. Same: declined, the host was on your layer. Late: declined, they "
    .. "came after the swap ended.")
  r:EnableMouse(true)
  grid.invites = Columns(r, 3, nil, COL_W)
  y = y + ROW_H
  y = Section(body, y, "Hosting")
  y = Header(body, y, { "Asked", "Invited", "Moved", "Failed" })
  r = Row(body, y)
  Left(r, "Ground", "GameFontHighlightSmall")
  grid.ground = Columns(r, 4)
  y = y + ROW_H
  r = Row(body, y)
  Left(r, "Flying", "GameFontHighlightSmall")
  grid.flying = Columns(r, 4)
  y = y + ROW_H
  d.SetBody(y)
  d.sync = function()
    d.seg.Paint()
    for _, row in ipairs(netRows) do
      local net = row.net
      local native = LB.Native(net)
      local on = F.db[net.key] ~= false and not native
      local seen, talking, hosts = LB.Stats.Net(net)
      DrawCell(row.cells[1], seen)
      DrawCell(row.cells[2], talking)
      DrawCell(row.cells[3], hosts, nil, TONE.host)
      row.pill:SetText(native and "Own" or (on and "On" or "Off"))
      row.pill:SetEnabled(not native)
      if on then
        row.name:SetTextColor(0.9, 0.9, 0.9)
      else
        row.name:SetTextColor(0.5, 0.5, 0.52)
      end
    end
    local v = LB.Stats.View()
    DrawCell(grid.swaps[1], v.swaps)
    DrawCell(grid.swaps[2], v.avg, v.avg and string.format("%.1fs", v.avg))
    DrawCell(grid.swaps[3], v.best, v.best and string.format("%.1fs", v.best), TONE.host)
    DrawCell(grid.swaps[4], v.thisHour, v.thisHour .. "/" .. v.limit)
    DrawCell(grid.invites[1], v.taken)
    DrawCell(grid.invites[2], v.same)
    DrawCell(grid.invites[3], v.late)
    for _, k in ipairs({ "ground", "flying" }) do
      local h, cells = v[k], grid[k]
      DrawCell(cells[1], h.asked)
      DrawCell(cells[2], h.invited)
      DrawCell(cells[3], h.moved, nil, TONE.swap)
      DrawCell(cells[4], h.failed)
    end
  end
end

local histRows = {}

local function BuildHistory()
  local d = Drawer("history", "Layers you've been on")
  d.clear = Kit.SmallButton(d, "Clear", 48)
  d.OnBand(d.clear)
  F:Script(d.clear, "OnClick", function(self)
    if self.armedAt and GetTime() - self.armedAt < 4 then
      self.armedAt = nil
      LB.History.Clear()
      d.sync()
      return
    end
    self.armedAt = GetTime()
    self:SetText("Sure?")
    F:After(4, function()
      if not self.armedAt or GetTime() - self.armedAt >= 4 then
        self.armedAt = nil
        self:SetText("Clear")
      end
    end)
  end)
  Tip(d.clear, "Clear", "Forget these layers (click twice).")
  d.empty = Kit.Text(d.body, "GameFontDisableSmall")
  d.empty:SetPoint("TOPLEFT", 0, 0)
  d.empty:SetPoint("RIGHT", 0, 0)
  d.empty:SetWordWrap(true)
  d.sync = function()
    local list = LB.History.List()
    local epoch = LB.Epoch()
    local y = 0
    for i, e in ipairs(list) do
      local r = histRows[i]
      if not r then
        r = Kit.SmallButton(d.body, "", W - 2 * (Kit.PANEL.pad + Skin.EDGE))
        r:SetHeight(18)
        local fs = r:GetFontString()
        if fs then
          fs:SetJustifyH("LEFT")
          fs:ClearAllPoints()
          fs:SetPoint("LEFT", 6, 0)
          fs:SetPoint("RIGHT", -6, 0)
        end
        F:Script(r, "OnClick", function(self)
          local entry = self.entry
          if entry and entry.id and entry.epoch ~= LB.Epoch() then
            LB.Swap.Click("history", { id = entry.id, host = entry.host })
            CloseDrawer()
          end
        end)
        Tip(r, function()
          local entry = r.entry
          return entry and LB.Label(entry.epoch) or ""
        end, function()
          local entry = r.entry
          if not entry then
            return nil
          end
          if entry.epoch == LB.Epoch() then
            return "You're on this layer."
          end
          if not entry.id then
            return "ARL never learned this layer's id (you weren't moved here by a LayerSwap host), so it can't be "
              .. "asked for."
          end
          return "Click to ask LayerSwap hosts on this layer (id " .. entry.id .. ")"
            .. (entry.host and (", " .. entry.host .. " first") or "") .. "."
        end)
        histRows[i] = r
      end
      r.entry = e
      local here = e.epoch == epoch
      r:SetText(string.format("%s%s · %s%s · %s", here and "|cff5fd88a" or "", LB.Label(e.epoch),
        LB.ZoneName(e.zone) or "?", e.host and (" · " .. e.host) or "", here and "here|r" or LB.Ago(e.at)))
      r:SetEnabled(here or e.id ~= nil)
      r:ClearAllPoints()
      r:SetPoint("TOPLEFT", 0, -y)
      r:Show()
      y = y + 20
    end
    for i = #list + 1, #histRows do
      histRows[i]:Hide()
    end
    if #list == 0 then
      d.empty:SetText("Nothing yet: layers show up here as you move between them.")
      d.empty:Show()
      y = d.empty:GetStringHeight()
    else
      d.empty:Hide()
    end
    d.SetBody(y)
    if open == d then
      PlaceDrawer(d)
    end
  end
end

local checks = {}
local OPTIONS = {
  { "host", "Host for others" },
  { "hostWhileFlying", "Host while flying" },
  { "hostWhileQueued", "Host while queued" },
  { "auto", "Accept invites automatically" },
  { "autoLeave", "Leave the host's group automatically" },
  { "swapWhileDead", "Swap while dead" },
  { "safeMode", "Safe mode: no LayerSwap if dead / in combat" },
  { "askAutoLayer", "Ask AutoLayer hosts too" },
  { "avoidVisited", "Don't go back to visited layers" },
  { "sound", "Sound when moved" },
  { "forceTriple", "Triple-click: swap anyway on cooldown" },
  { "locked", "Lock position" },
}

local function Option(key)
  for _, o in ipairs(F.options) do
    if type(o) == "table" and o.key == key then
      return o
    end
  end
end

local function Stepper(body, y, key, label, fmt)
  local o = Option(key) or {}
  local r = Row(body, y)
  r:SetHeight(20)
  Left(r, label, "GameFontHighlightSmall")
  local plus = Kit.SmallButton(r, "+", 20)
  plus:SetPoint("RIGHT", 0, 0)
  local value = Cell(r, "GameFontHighlightSmall", "CENTER")
  value:SetWidth(56)
  value:SetPoint("RIGHT", plus, "LEFT", -2, 0)
  local minus = Kit.SmallButton(r, "-", 20)
  minus:SetPoint("RIGHT", value, "LEFT", -2, 0)
  local function Step(dir)
    local v = (tonumber(F.db[key]) or o.default or 0) + dir * (o.step or 1)
    v = math.max(o.min or v, math.min(o.max or v, v))
    ARLE:SetOption(F.id, key, v)
  end
  F:Script(plus, "OnClick", function()
    Step(1)
  end)
  F:Script(minus, "OnClick", function()
    Step(-1)
  end)
  if o.desc then
    r:EnableMouse(true)
    Tip(r, label, o.desc)
  end
  checks[#checks + 1] = { sync = function()
    value:SetText(fmt(tonumber(F.db[key]) or o.default or 0))
  end }
  return y + 22
end

local function BuildOptions()
  local d = Drawer("options", "Options")
  local body, y = d.body, 0
  for _, o in ipairs(OPTIONS) do
    local key, label = o[1], o[2]
    local r = CreateFrame("Button", nil, body)
    r:SetHeight(20)
    r:SetPoint("TOPLEFT", 0, -y)
    r:SetPoint("TOPRIGHT", 0, -y)
    -- (Leveling BiS's toggle row: the label on the left, the switch on the right)
    local c = Kit.Check(r)
    c:SetPoint("RIGHT", 2, 0)
    local fs = Kit.Text(r, "GameFontHighlightSmall")
    fs:SetPoint("LEFT", 0, 0)
    fs:SetPoint("RIGHT", c, "LEFT", -4, 0)
    fs:SetWordWrap(false)
    fs:SetText(label)
    local function Flip()
      ARLE:SetOption(F.id, key, not F.db[key])
    end
    F:Script(c, "OnClick", Flip)
    F:Script(r, "OnClick", Flip)
    local desc = (Option(key) or {}).desc
    if desc then
      Tip(r, label, desc)
    end
    checks[#checks + 1] = { sync = function()
      c:SetChecked(F.db[key] and true or false)
    end }
    y = y + 21
  end
  y = Stepper(body, y + 2, "invitesPerHour", "Invites per hour", function(v)
    return v == 0 and "No limit" or tostring(v)
  end)
  y = Stepper(body, y, "scale", "Size", function(v)
    return v .. "%"
  end)
  local all = Kit.SmallButton(body, "All settings", 96)
  all:SetPoint("TOPLEFT", 0, -(y + 4))
  F:Script(all, "OnClick", function()
    CloseDrawer()
    ARLE:Open(F.id)
  end)
  d.SetBody(y + 24)
  d.sync = function()
    for _, c in ipairs(checks) do
      c.sync()
    end
  end
end

-------------------------------------------------------------------------------
-- The box (folded: its title band, with the status and a small Swap)
-------------------------------------------------------------------------------

local function PlaceAll()
  if open then
    PlaceDrawer(open)
  end
end

-- Quick clicks in a row on Swap (or the folded bar's): the third one while the swap
-- limit's wait runs asks anyway (forceTriple). Returns true when it forced.
local TRIPLE_GAP = 0.5 -- s between two clicks of one triple-click
local clicks = { n = 0, at = 0 }

local function SwapClick()
  local now = GetTime()
  clicks.n = (now - clicks.at <= TRIPLE_GAP) and clicks.n + 1 or 1
  clicks.at = now
  if clicks.n >= 3 and F.db.forceTriple ~= false and LB.Limit.Left() and not LB.Swap.Busy() then
    clicks.n = 0
    LB.Swap.Click("button", nil, true)
    return
  end
  LB.Swap.Click("button")
end

local function SwapTip()
  local lines = {}
  local key = ARLE.Secure:BoundKey("LayerSwap")
  lines[#lines + 1] = "Asks every network that's on at once; the first host on another layer to invite moves you."
  lines[#lines + 1] = "While asking, click again to ask more players (when there are more) or to stop."
  lines[#lines + 1] = "\nNetworks: " .. LB.Swap.NetList()
  local n, limit = LB.Limit.ThisHour()
  lines[#lines + 1] = string.format("Swaps this hour: %d of %d", n, limit)
  if LB.Limit.Left() and F.db.forceTriple ~= false then
    lines[#lines + 1] = "On cooldown: triple-click to try anyway."
  end
  lines[#lines + 1] = key and ("Key: " .. key) or "Bind a key: Key Bindings > ARL Extensions > Layer Bridge: swap layer"
  return table.concat(lines, "\n")
end

local function Folded()
  return F.db.minimized and true or false
end

-- Folded, the band carries the status and the small Swap button (the signs
-- make room); unfolded, the signs and nothing after the title.
local function LayBand()
  local folded = Folded()
  for _, b in ipairs(box.signs) do
    b:SetShown(not folded)
  end
  box.mini:SetShown(folded)
  if folded then
    box.caret:ClearAllPoints()
    box.caret:SetPoint("RIGHT", box.mini, "LEFT", -4, 0)
    box.status:ClearAllPoints()
    box.status:SetPoint("LEFT", box.title, "RIGHT", 6, 0)
    box.status:SetPoint("RIGHT", box.caret, "LEFT", -4, 0)
  else
    box:Lay()
  end
end

local function BuildBox()
  local P = Kit.PANEL
  box = Kit.Panel(F, { width = W, icon = SIGN.layer, title = LB.Label(),
    folded = Folded,
    onFold = function(folded)
      if folded then
        CloseDrawer()
      end
      ARLE:SetOption(F.id, "minimized", folded)
    end,
    move = { y = DEFAULT_Y, onMoved = PlaceAll, dock = { id = F.id, width = function()
      return F.db.minimized and W_FOLDED or W
    end } },
    onEnter = function(head)
      Kit.SimpleTooltip(head, "Layer Bridge", (Folded() and "Click to show the whole box." or "Click to fold it to "
        .. "this bar.") .. " Drag to move it.")
    end,
    onLeave = GameTooltip_Hide,
  })
  box.drawerSigns = {}
  local list = {
    { "options", "Options", nil },
    { "history", "History", "The layers you've been on in the last 6 hours; click one to go back." },
    { "network", "Networks", "Who's on each network, your swaps and your hosting." },
  }
  for _, g in ipairs(list) do
    local key = g[1]
    box.drawerSigns[key] = box:AddSign(SIGN[key], { g[2], g[3] }, function()
      ToggleDrawer(key)
    end)
  end

  -- the folded bar's Swap
  box.mini = Kit.SmallButton(box, "Swap", MINI_W)
  box.mini:SetFrameLevel(box.head:GetFrameLevel() + 2)
  box.mini:SetPoint("TOPRIGHT", -(Skin.EDGE + 6), -(Skin.EDGE + (box.bandH - Kit.CARD.button) / 2))
  F:Script(box.mini, "OnClick", SwapClick)
  Tip(box.mini, "Swap layer", SwapTip)

  local body = box.body
  box.line = Kit.Text(body, "GameFontNormalSmall")
  box.line:SetPoint("TOPLEFT", 0, 0)
  box.line:SetPoint("TOPRIGHT", 0, 0)
  box.line:SetWordWrap(false)
  box.note = Kit.Text(body, "GameFontDisableSmall")
  box.note:SetPoint("TOPLEFT", box.line, "BOTTOMLEFT", 0, -3)
  box.note:SetPoint("RIGHT", 0, 0)
  box.note:SetWordWrap(true)

  box.hostBtn = Kit.Button(body, "Host: Off", HOST_W)
  box.hostBtn:SetHeight(BTN_H)
  box.hostBtn:SetPoint("BOTTOMLEFT", 0, 0)
  F:Script(box.hostBtn, "OnClick", function()
    ARLE:SetOption(F.id, "host", not F.db.host)
  end)
  Tip(box.hostBtn, "Host for others", function()
    local why = LB.Host.Blocked()
    return "Invite players of every network who ask for another layer. Only while you're solo or leading a group "
      .. "of your guests; you leave it 30 s after they've all moved."
      .. (F.db.host and why and why ~= "off" and ("\n\nPaused now: " .. why) or "")
  end)

  box.swapBtn = Kit.Button(body, "Swap", 100)
  box.swapBtn:SetHeight(BTN_H)
  box.swapBtn:SetPoint("BOTTOMLEFT", box.hostBtn, "BOTTOMRIGHT", 4, 0)
  box.swapBtn:SetPoint("RIGHT", 0, 0)
  F:Script(box.swapBtn, "OnClick", SwapClick)
  Tip(box.swapBtn, "Swap layer", SwapTip)

  box.noticeBtn = Kit.Button(body, "", 100)
  box.noticeBtn:SetHeight(BTN_H)
  box.noticeBtn:SetPoint("BOTTOMLEFT", box.hostBtn, "TOPLEFT", 0, 4)
  box.noticeBtn:SetPoint("RIGHT", 0, 0)
  box.noticeBtn:Hide()
  F:Script(box.noticeBtn, "OnClick", function(self)
    if self.onClick then
      self.onClick()
    end
  end)
  box.place()
end

local function TextH(fs)
  return fs:IsShown() and (fs:GetText() or "") ~= "" and fs:GetStringHeight() or 0
end

local function DrawBox(v)
  local edge = EDGE[v.border]
  if edge then
    box:SetIconColor(edge[1], edge[2], edge[3])
  else
    box:SetIconColor()
  end
  box.icon:SetDesaturated(v.tone == "off")
  local tone = TONE[v.tone] or TONE.idle
  box:SetTitle(v.label)
  local folded = Folded()
  LayBand()
  box:SetStatus(folded and v.status or "", tone[1], tone[2], tone[3])
  box.mini:SetText(v.swapText or "Swap")
  box.mini:SetEnabled(v.swapEnabled ~= false)

  box.line:SetText(v.status or "")
  box.line:SetTextColor(tone[1], tone[2], tone[3])
  local note = v.notice and v.notice.text ~= "" and v.notice.text or nil
  box.note:SetText(note or "")
  box.note:SetShown(note ~= nil)
  local btn = v.notice and v.notice.button
  box.noticeBtn.onClick = btn and btn.onClick or nil
  box.noticeBtn:SetText(btn and btn.text or "")
  box.noticeBtn:SetShown(btn ~= nil)
  box.hostBtn:SetText(v.host and "Host: On" or "Host: Off")
  local hfs = box.hostBtn:GetFontString()
  if hfs then
    if v.host then
      hfs:SetTextColor(TONE.host[1], TONE.host[2], TONE.host[3])
    else
      hfs:SetTextColor(0.8, 0.8, 0.8)
    end
  end
  box.swapBtn:SetText(v.swapText or "Swap")
  box.swapBtn:SetEnabled(v.swapEnabled ~= false)
  local h = TextH(box.line) + (note and (3 + TextH(box.note)) or 0) + 8 + BTN_H + (btn and BTN_H + 4 or 0)
  box:SetBodyHeight(math.ceil(h))
end

function UI.Refresh()
  if not box then
    return
  end
  local s = Scale()
  if box:GetScale() ~= s then
    box:SetScale(s)
    box.place()
  end
  box:SetLocked(F.db.locked)
  if not F._active or F.db.button == false or LB.InInstance() then
    box:Hide()
    CloseDrawer()
    return
  end
  DrawBox(LB.View())
  box:Show()
  if open then
    open.sync()
    PlaceDrawer(open)
  end
end

-- (0.34.0: the signs no longer fade, as on Leveling BiS's panels.)
function UI.Hover()
end

function UI.Init()
  if not box then
    BuildBox()
    BuildNetwork()
    BuildHistory()
    BuildOptions()
  end
  box.place()
  UI.Refresh()
end

function UI.Placed()
  if box then
    box.place()
    PlaceAll()
  end
end

function UI.Hide()
  if box then
    box:Hide()
  end
  CloseDrawer()
end

function UI.Shown()
  return box ~= nil and box:IsShown(), box
end
