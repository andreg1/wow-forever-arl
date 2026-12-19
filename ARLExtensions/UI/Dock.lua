-- ARLE.UI.Dock: the features' on-screen widgets (Layer Bridge's box, the GPH
-- Tracker, the Dungeon Helper) docked into one column that reads as one UI
-- (0.34.0, the user's request 2026-12-19: "all the windows should be docked
-- together and look like one nicely integrated whole UI", while each can
-- still be undocked and moved on its own).
--
--  * Every widget placed through Kit.Movable can dock (the user: "account for
--    the other ARL features' widgets"): reminders, Buff Back, Soulstone,
--    Ready Warnings, the alert bar, Tier 0.5's window ... New characters
--    start with Layer Bridge, GPH Tracker and the Dungeon Helper docked.
--  * A docked widget sits under the one above it, its top edge over that
--    one's bottom edge (the 1px borders merge into one seam), all as wide as
--    the widest (a widget with a fixed width, the Dungeon Helper's, keeps
--    its own), lined up on the column's screen side. A hidden one leaves no
--    gap; it comes back in its place.
--  * A column that would run past the screen's bottom goes on in a second
--    one beside it (towards the screen's middle), from the same top: the
--    game clamps a widget to the screen, which dropped the Dungeon Helper by
--    the chat (0.34.1).
--  * A widget's width may follow its state (Layer Bridge and the GPH Tracker
--    are narrower folded): the column is as wide as its widest widget now,
--    and a loose widget takes its own width.
--  * Each widget is placed by coordinates under UIParent, never anchored to
--    the one above: many cards hold a secure button (they're protected), and
--    a frame anchored to a protected frame becomes protected too. So a size
--    change re-lays the column (next frame), and a widget holding a secure
--    button only moves out of combat (ARLE.Secure:Run).
--  * Drag a docked widget's title band: it leaves the column and moves
--    alone. Drop a widget with its top near a docked widget's bottom (or its
--    bottom near the column's top, or near a seam) and it joins there; two
--    loose widgets dropped edge to edge start a column. Shift+drag a docked
--    widget moves the whole column.
--  * A widget's extra panels (drawers, the details box, past sessions) open
--    beside the column, on the side away from the screen's edge, top level
--    with their widget (Dock:PlaceExtra), instead of over the next widget.
--  * Settings > "Dock widgets together" (ARLE.db.dock, on by default) and
--    /arl dock, /arl undock. Per character: ARLExtensionsCharDB.dock =
--    { order = { id... }, docked = { [id] = true }, side = "RIGHT"|"LEFT",
--    x, y } (the column's top corner from UIParent's, UIParent units).
--    The column starts at the top right.
-- Features join through Kit.Movable (spec.dock = { id, width, fixed, onWidth }
-- to name or size it, false to keep a widget out). Nothing here touches protected frames (none of these widgets
-- holds a secure button), so it works in combat.
local _, ns = ...
local ARLE = ns.ARLE
local Skin = ARLE.Skin

local Dock = {}
ARLE.UI.Dock = Dock

local SNAP = 24      -- px (UIParent units): how close two edges must come to join
local SPAN = 20      -- px of horizontal overlap a join needs
local BOTTOM = 8     -- px kept free at the screen's bottom before a column wraps
local DEFAULT_X, DEFAULT_Y = -24, -210 -- the column's top right corner, under the minimap
local ORDER = { "LayerBridge", "GPHTracker", "DungeonHelper" }

local members = {} -- id -> { id, frame, width, fixed, onWidth, secure, save, place }

local function DB()
  local sv = rawget(_G, "ARLExtensionsCharDB")
  if type(sv) ~= "table" then
    return nil
  end
  local d = sv.dock
  if type(d) ~= "table" then
    d = { order = {}, docked = {}, side = "RIGHT", x = DEFAULT_X, y = DEFAULT_Y }
    for _, id in ipairs(ORDER) do
      d.order[#d.order + 1] = id
      d.docked[id] = true
    end
    sv.dock = d
  end
  if type(d.order) ~= "table" then
    d.order = {}
  end
  if type(d.docked) ~= "table" then
    d.docked = {}
  end
  d.side = d.side == "LEFT" and "LEFT" or "RIGHT"
  d.x, d.y = tonumber(d.x) or DEFAULT_X, tonumber(d.y) or DEFAULT_Y
  return d
end

function Dock:On()
  return ARLE.db ~= nil and ARLE.db.dock ~= false
end

-- How far a widget's top edge lies over the one above (their borders merge).
local function Overlap()
  return Skin:IsOwn() and Skin.EDGE or 3
end

local function Known(d, id)
  for _, v in ipairs(d.order) do
    if v == id then
      return true
    end
  end
  return false
end

function Dock:IsDocked(id)
  local d = DB()
  return self:On() and d ~= nil and d.docked[id] == true and members[id] ~= nil or false
end

-- The docked widgets that are shown, top to bottom.
local function Column()
  local out, d = {}, DB()
  if not (d and Dock:On()) then
    return out
  end
  for _, id in ipairs(d.order) do
    local m = members[id]
    if m and d.docked[id] and m.frame:IsShown() then
      out[#out + 1] = m
    end
  end
  return out
end

-- A widget's own width, in UIParent units.
local function Natural(m)
  local w = m.width
  if type(w) == "function" then
    w = w()
  end
  return (tonumber(w) or m.frame:GetWidth() or 0) * m.frame:GetScale()
end

-- Its edges in UIParent units: left, bottom, right, top.
local function Edges(f)
  local s = f:GetScale()
  local l, b, r, t = f:GetLeft(), f:GetBottom(), f:GetRight(), f:GetTop()
  if not (l and b and r and t) then
    return nil
  end
  return l * s, b * s, r * s, t * s
end

local function Restore(m)
  local w = m.width
  if type(w) == "function" then
    w = w()
  end
  w = tonumber(w)
  if not m.fixed and w then
    m.frame:SetWidth(w)
    if m.onWidth then
      m.onWidth(w)
    end
  end
end

local function InCombat()
  return ARLE.Secure and ARLE.Secure.InCombat and ARLE.Secure:InCombat() or InCombatLockdown()
end

-- Lays the column out from its corner down, wrapping into the next column
-- (towards the screen's middle) where the screen ends. skip: a widget being
-- dragged (the column follows it). Widgets holding a secure button wait for
-- combat to end (the others take their places now). Each member keeps its
-- sub-column (m.sub) for extras placed beside it.
local laying
local columns = 1
function Dock:Layout(skip)
  if laying then
    return
  end
  laying = true
  local d = DB()
  local col = Column()
  local width = 0
  for _, m in ipairs(col) do
    width = math.max(width, Natural(m))
  end
  local side = d and d.side or "RIGHT"
  local dir = side == "RIGHT" and -1 or 1 -- (next columns go towards the middle)
  local top = d and d.y or DEFAULT_Y
  local floor = -(UIParent:GetHeight() or 768) + BOTTOM -- (offsets from the screen's top)
  local y, x, sub = top, d and d.x or DEFAULT_X, 1
  local deferred = false
  for i, m in ipairs(col) do
    local f, s = m.frame, m.frame:GetScale()
    if not m.fixed and width > 0 and math.abs((f:GetWidth() or 0) * s - width) > 0.5
        and not (m.secure and InCombat()) then
      f:SetWidth(width / s)
      if m.onWidth then
        m.onWidth(width / s)
      end
    end
    local h = (f:GetHeight() or 0) * s
    if i > 1 and y - h < floor and y < top then
      sub = sub + 1
      x = x + dir * (width - Overlap())
      y = top
    end
    m.sub = sub
    if m.secure and InCombat() then
      deferred = true
    elseif m ~= skip then
      f:ClearAllPoints()
      f:SetPoint("TOP" .. side, UIParent, "TOP" .. side, x / s, y / s)
    end
    y = y - h + Overlap()
  end
  columns, Dock.width = sub, width
  laying = false
  if deferred and ARLE.Secure and ARLE.Secure.Run then
    ARLE.Secure:Run(function()
      Dock:Layout()
    end, "Dock.layout")
  end
end

-- Next frame, once: a widget shown or hidden (several may change together).
local pending
local ticker = CreateFrame("Frame")
ticker:Hide()
ticker:SetScript("OnUpdate", function(self) -- (the host's own frame; one frame's delay)
  if Dock.moving then
    -- a Shift+drag: the column follows its first widget every frame
    local f = Dock.moving
    Dock.SaveCorner(f)
    Dock:Layout(Dock.movingMember)
    return
  end
  self:Hide()
  pending = nil
  Dock:Layout()
end)
function Dock:Changed()
  if not pending then
    pending = true
    ticker:Show()
  end
end

-- Kit.Movable's: spec = { id, width, fixed, onWidth, secure }, plus save()
-- (keeps the frame's current place as its own) and place() (puts it there).
-- Returns the id used (a second widget of one feature gets ":2" ...).
function Dock:Register(spec, frame, save, place)
  local id = spec.id
  local n = 1
  while members[id] and members[id].frame ~= frame do
    n = n + 1
    id = spec.id .. ":" .. n
  end
  local m = { id = id, frame = frame, width = spec.width or frame:GetWidth(), fixed = spec.fixed,
    onWidth = spec.onWidth, secure = spec.secure, save = save, place = place }
  if not m.onWidth and type(frame.Fit) == "function" then
    m.onWidth = function()
      frame:Fit() -- (a Kit.Card: its lines wrap to the new width)
    end
  end
  members[id] = m
  local d = DB()
  if d and not Known(d, id) then
    d.order[#d.order + 1] = id
  end
  -- (our own frame: shown, hidden or resized, the column closes up or opens)
  local function Changed()
    if laying then
      return
    end
    if Dock:IsDocked(id) then
      Dock:Changed()
    elseif type(m.width) == "function" and not m.fixed then
      -- (loose: its own width for its state, folded or not)
      local w = tonumber(m.width())
      if w and math.abs((frame:GetWidth() or 0) - w) > 0.5 then
        laying = true
        frame:SetWidth(w)
        if m.onWidth then
          m.onWidth(w)
        end
        laying = false
      end
    end
  end
  frame:HookScript("OnShow", Changed)
  frame:HookScript("OnHide", Changed)
  frame:HookScript("OnSizeChanged", Changed)
  if self:IsDocked(id) then
    self:Changed()
  end
  return id
end

-- The column's top corner from its first widget, after a Shift+drag.
local function SaveCorner(f)
  -- (also the ticker's, while the column is dragged)
  local d = DB()
  local l, _, r, t = Edges(f)
  if not (d and l) then
    return
  end
  local W = UIParent:GetWidth()
  d.side = (l + r) / 2 > W / 2 and "RIGHT" or "LEFT"
  d.x = d.side == "RIGHT" and (r - UIParent:GetRight()) or (l - UIParent:GetLeft())
  d.y = t - UIParent:GetTop()
end

Dock.SaveCorner = SaveCorner

-- Drag start on a docked widget: true when the whole column moves (Shift),
-- else it leaves the column where it stands.
function Dock:DragStart(id)
  local m = members[id]
  if not (m and self:IsDocked(id)) then
    return false
  end
  local col = Column()
  if IsShiftKeyDown() and col[1] then
    if InCombat() then
      for _, c in ipairs(col) do
        if c.secure then
          return true -- (a protected widget can't follow in combat: no move)
        end
      end
    end
    self.moving, self.movingMember = col[1].frame, col[1]
    col[1].frame:StartMoving()
    ticker:Show()
    return true
  end
  m.save()
  DB().docked[id] = nil
  Restore(m)
  m.place()
  self:Layout()
  return false
end

function Dock:DragStop()
  local f = self.moving
  if not f then
    return false
  end
  self.moving, self.movingMember = nil, nil
  f:StopMovingOrSizing()
  SaveCorner(f)
  self:Layout()
  return true
end

-- Puts id at index in the column (the column's other widgets keep their
-- order; hidden docked ones go after).
local function Insert(d, id, index, col)
  local order, seen = {}, {}
  for i, m in ipairs(col) do
    if i == index then
      order[#order + 1] = id
      seen[id] = true
    end
    order[#order + 1] = m.id
    seen[m.id] = true
  end
  if not seen[id] then
    order[#order + 1] = id
    seen[id] = true
  end
  for _, v in ipairs(d.order) do
    if not seen[v] then
      order[#order + 1] = v
    end
  end
  d.order = order
  d.docked[id] = true
end

-- After a loose widget was dropped: joins a column (or starts one with
-- another loose widget) when an edge came near.
function Dock:TryJoin(id)
  local m, d = members[id], DB()
  if not (m and d and self:On()) or d.docked[id] then
    return false
  end
  local l, b, r, t = Edges(m.frame)
  if not l then
    return false
  end
  local function Across(ol, or_)
    return math.min(r, or_) - math.max(l, ol) >= SPAN
  end
  local col = Column()
  if #col > 0 then
    local cl, cb, cr, ct = Edges(col[1].frame)
    for _, c in ipairs(col) do
      local el, eb, er = Edges(c.frame)
      if el then
        cl, cr, cb = math.min(cl, el), math.max(cr, er), eb
      end
    end
    if not Across(cl, cr) then
      return false
    end
    -- a seam (between two, or the column's bottom): its top near there
    for i, c in ipairs(col) do
      local _, eb = Edges(c.frame)
      if eb and math.abs(t - eb) <= SNAP then
        Insert(d, id, i + 1, col)
        self:Layout()
        return true
      end
    end
    -- the column's top: its bottom near there; the column grows upwards
    if math.abs(b - ct) <= SNAP then
      d.y = d.y + (t - b) - Overlap()
      Insert(d, id, 1, col)
      self:Layout()
      return true
    end
    return false
  end
  -- no column: another loose, shown widget edge to edge
  for oid, o in pairs(members) do
    if oid ~= id and o.frame:IsShown() and not d.docked[oid] then
      local ol, ob, or_, ot = Edges(o.frame)
      if ol and Across(ol, or_) then
        local upper, lower
        if math.abs(t - ob) <= SNAP then
          upper, lower = o, m
        elseif math.abs(b - ot) <= SNAP then
          upper, lower = m, o
        end
        if upper then
          SaveCorner(upper.frame)
          Insert(d, upper.id, 1, {})
          Insert(d, lower.id, 2, { upper })
          self:Layout()
          return true
        end
      end
    end
  end
  return false
end

-- Where a widget's extra panel opens while it's docked: beside the column,
-- away from the screen's edge, top level with the widget. False when the
-- widget isn't docked (the feature places it itself).
function Dock:PlaceExtra(id, extra)
  if not self:IsDocked(id) then
    return false
  end
  local m = members[id]
  local owner = m.frame
  local d = DB()
  local s = extra:GetScale()
  -- (past the columns nearer the middle than its own, when the column wrapped)
  local past = math.max(0, columns - (m.sub or 1)) * ((Dock.width or 0) - Overlap()) / s
  extra:ClearAllPoints()
  if d.side == "RIGHT" then
    extra:SetPoint("TOPRIGHT", owner, "TOPLEFT", Overlap() / s - past, 0)
  else
    extra:SetPoint("TOPLEFT", owner, "TOPRIGHT", -Overlap() / s + past, 0)
  end
  return true
end

-- The column's screen side ("RIGHT" or "LEFT"), for extras a feature places.
function Dock:Side(id)
  local d = DB()
  return self:IsDocked(id) and d and d.side or nil
end

-- Every widget in the column (or out of it), from /arl dock, /arl undock and
-- the Settings switch.
function Dock:All(docked)
  local d = DB()
  if not d then
    return
  end
  for id, m in pairs(members) do
    if docked then
      if not d.docked[id] then
        d.docked[id] = true
      end
    elseif d.docked[id] then
      d.docked[id] = nil
      Restore(m)
      m.place()
    end
  end
  self:Layout()
end

function Dock:Refresh()
  if self:On() then
    self:Layout()
    return
  end
  for _, m in pairs(members) do
    Restore(m)
    m.place()
  end
end

-- Puts the column back at the top right (Settings' Reset position presets
-- leave it alone: it isn't any one feature's).
function Dock:ResetPosition()
  local d = DB()
  if d then
    d.side, d.x, d.y = "RIGHT", DEFAULT_X, DEFAULT_Y
    self:Layout()
  end
end

ARLE:RegisterCommand({ name = "dock", section = "General", builtin = true, args = "[reset]",
  help = "docks the open widgets (Layer Bridge, GPH Tracker, Dungeon Helper) into one column; reset puts it at "
    .. "the top right",
  fn = function(rest)
    if not Dock:On() then
      ARLE.db.dock = true
    end
    if rest and rest:lower():match("^%s*reset") then
      Dock:ResetPosition()
    end
    Dock:All(true)
    ARLE:Print("widgets docked. Drag a title to take one out; Shift+drag moves them all.")
  end })
ARLE:RegisterCommand({ name = "undock", section = "General", builtin = true,
  help = "takes every widget out of the column, back to its own place",
  fn = function()
    Dock:All(false)
    ARLE:Print("widgets undocked. Drop one's title near another's edge to dock them again.")
  end })
