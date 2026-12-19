-- Upgrades: the cheapest gear upgrades on the auction house, for you or any
-- of your characters (the CheapUpgrades replacement, the user's request
-- 2026-12-19; its features in ARL's own code and look, CheapUpgrades being
-- all rights reserved).
--
-- Top: whose upgrades (a character of yours), their spec and weapon setup (as
-- Forever Leveling BiS names them), gear for levels ahead, Scan. The gear and
-- its prices come from Auctionator's fast scan (Scan.lua: only that one has
-- item links); buying asks for a scan when the last is over an hour old.
-- Then the standouts (the biggest upgrade, the best value), the max price,
-- the smallest upgrade and how picks are ranked. Left: every slot with its
-- pick (a +% badge, NEW for an empty slot). Right: the chosen slot's options,
-- Buy (the shopping list: Buy next), and the budget plan: the most upgrade
-- for one total budget, one pick per slot, bought with Buy next.
--
-- Shown in the ARL tab and, with /arl upgrades, in a window of its own away
-- from the auction house (from the last scan; buying needs the auction house).
local _, ns = ...
local T, U, W, G, S, P = ns.Theme, ns.U, ns.W, ns.Gear, ns.Scan, ns.Prices

local FAST_HINT = "Auctionator > Options > Advanced, tick \"Use alternate slower scan mode by default\" (that's its "
  .. "fast scan, despite the name)"

-- Seconds since the last fast scan, and whether it's too old to buy from.
local function GearAge()
  local at = S.At()
  local age = at > 0 and time() - at or nil
  return age, not age or age >= P.FRESH
end

local LEFT_W = 468
local TOP_H = 22
local CARD_H = 24
local GRID_TOP = TOP_H + 4 + CARD_H + 6
local MAX_AHEAD = 5

local function ClassHex(class)
  local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
  if c then
    return ("|cff%02x%02x%02x"):format(c.r * 255, c.g * 255, c.b * 255)
  end
  return "|cffffffff"
end

local function ClassName(class)
  return (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class]) or class or "?"
end

local function Pct(o)
  if not o then
    return ""
  end
  if o.empty or not o.pct then
    return "NEW"
  end
  local p = o.pct * 100
  return p >= 10 and ("+%d%%"):format(math.floor(p + 0.5)) or ("+%.1f%%"):format(p)
end

local function Colored(o)
  local c = o.quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[o.quality]
  return c and (c.hex or ("|cff%02x%02x%02x"):format(c.r * 255, c.g * 255, c.b * 255)) or "|cffffffff"
end

local function InAH()
  return AuctionHouseFrame and AuctionHouseFrame:IsShown()
end

-- The character the view shows (this character's choice), you when unknown.
local function CurrentChar()
  local name = ns.char.upChar
  if name and G.Char(name) then
    return name
  end
  return G.Me()
end

-------------------------------------------------------------------------------
-- Tooltips
-------------------------------------------------------------------------------

local PLANNED = setmetatable({}, { __mode = "k" }) -- the options in the budget plan shown (option -> true)

local function OptionTip(tt, o, r)
  tt:SetHyperlink(o.link)
  tt:AddLine(" ")
  tt:AddLine("ARL Upgrades", T.TITLE[1], T.TITLE[2], T.TITLE[3])
  local spec = r and G.SpecLabel(r.spec) or ""
  if o.empty or not o.pct then
    tt:AddDoubleLine("Fills an empty slot", spec, T.GAIN[1], T.GAIN[2], T.GAIN[3], 0.6, 0.6, 0.6)
  else
    tt:AddDoubleLine(("Upgrade %s"):format(Pct(o)), spec, T.GAIN[1], T.GAIN[2], T.GAIN[3], 0.6, 0.6, 0.6)
  end
  if o.worn then
    local name = U.Item(U.LinkID(o.worn)).name
    local wn = (C_Item and C_Item.GetItemInfo or GetItemInfo)(o.worn) or name
    tt:AddDoubleLine("Replaces", wn or "...", 0.8, 0.8, 0.8, 1, 1, 1)
  end
  tt:AddDoubleLine("Forever Leveling BiS score", ("+%.1f"):format(o.gain), 0.8, 0.8, 0.8, 1, 1, 1)
  tt:AddDoubleLine("Price", U.Money(o.price), 0.8, 0.8, 0.8, 1, 1, 1)
  if r and r.settings.vendorBack and o.net ~= o.price then
    tt:AddDoubleLine("After a vendor buys it back", U.Money(o.net), 0.8, 0.8, 0.8, 1, 1, 1)
  end
  tt:AddDoubleLine("Listed", tostring(o.n or 1), 0.8, 0.8, 0.8, 1, 1, 1)
  if o.later then
    tt:AddLine(("You can wear it at level %d."):format(o.minLevel), T.BLUE[1], T.BLUE[2], T.BLUE[3])
  end
  if PLANNED[o] then
    tt:AddLine("In your budget plan.", T.Accent())
  end
  tt:AddLine(InAH() and "Right-click: buy it (the buy plan window)." or
    "Buying needs the auction house open.", 0.5, 0.5, 0.5)
end

-------------------------------------------------------------------------------
-- A slot cell
-------------------------------------------------------------------------------

local function Cell(parent, group, onClick, onRight)
  local c = CreateFrame("Button", nil, parent)
  c:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  c.bg = W.Fill(c, T.CARD)
  c.sel = W.Fill(c, { 1, 1, 1 }, 0, "BACKGROUND")
  c.bar = c:CreateTexture(nil, "ARTWORK")
  c.bar:SetTexture(T.WHITE)
  c.bar:SetPoint("TOPLEFT")
  c.bar:SetPoint("BOTTOMLEFT")
  c.bar:SetWidth(2)
  c.plan = c:CreateTexture(nil, "ARTWORK")
  c.plan:SetTexture(T.WHITE)
  c.plan:SetPoint("TOPRIGHT")
  c.plan:SetPoint("BOTTOMRIGHT")
  c.plan:SetWidth(3)
  W.Highlight(c)
  c.icon = W.Icon(c, 28)
  c.icon.Place("LEFT", c, "LEFT", 6, 0)
  c.badgeBg = c:CreateTexture(nil, "OVERLAY", nil, 1)
  c.badgeBg:SetTexture(T.WHITE)
  c.badgeBg:SetVertexColor(0, 0, 0, 0.75)
  c.badge = c:CreateFontString(nil, "OVERLAY", "ARLEAHFontTiny")
  c.badge:SetDrawLayer("OVERLAY", 2)
  c.badge:SetPoint("BOTTOMRIGHT", c.icon, "BOTTOMRIGHT", 2, -2)
  c.badgeBg:SetPoint("TOPLEFT", c.badge, "TOPLEFT", -2, 1)
  c.badgeBg:SetPoint("BOTTOMRIGHT", c.badge, "BOTTOMRIGHT", 2, -1)
  c.name = W.Text(c, "ARLEAHFontHighlightSmall")
  c.name:SetPoint("TOPLEFT", c.icon, "TOPRIGHT", 8, -1)
  c.name:SetPoint("RIGHT", -6, 0)
  c.name:SetWordWrap(false)
  c.sub = W.Text(c, "ARLEAHFontTiny")
  c.sub:SetPoint("BOTTOMLEFT", c.icon, "BOTTOMRIGHT", 8, 1)
  c.sub:SetPoint("RIGHT", -6, 0)
  c.sub:SetWordWrap(false)
  c.group = group
  ns.Script(c, "OnClick", function(self, button)
    if button == "RightButton" then
      onRight(self)
    else
      onClick(self)
    end
  end)
  ns.Script(c, "OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if self.opt then
      OptionTip(GameTooltip, self.opt, self.result)
    else
      GameTooltip:AddLine(G.GROUP[group].label, 1, 1, 1)
      if self.why then
        GameTooltip:AddLine(self.why, T.DIM[1], T.DIM[2], T.DIM[3], true)
      end
    end
    GameTooltip:Show()
  end)
  ns.Script(c, "OnLeave", GameTooltip_Hide)
  T.Track(function()
    local r, g, b = T.Accent()
    c.bar:SetVertexColor(r, g, b, 1)
    c.plan:SetVertexColor(r, g, b, 0.9)
    c.sel:SetVertexColor(r, g, b, c.selected and 0.10 or 0)
  end)
  function c.Paint(opt, worn, why, selected, planned, result)
    c.opt, c.why, c.selected, c.result = opt, why, selected, result
    local r, g, b = T.Accent()
    c.sel:SetVertexColor(r, g, b, selected and 0.10 or 0)
    c.bar:SetShown(selected)
    c.plan:SetShown(planned)
    if opt then
      c.icon.SetItem(opt.id)
      c.icon:SetDesaturated(false)
      c.icon:SetAlpha(1)
      c.badge:SetText(Pct(opt))
      c.badge:SetTextColor(T.GAIN[1], T.GAIN[2], T.GAIN[3])
      c.badge:Show()
      c.badgeBg:Show()
      c.name:SetText(Colored(opt) .. opt.name .. "|r")
      local later = opt.later and (" · |cff66bbfflevel %d|r"):format(opt.minLevel) or ""
      c.sub:SetText(U.Money(opt.price) .. later)
    else
      c.badge:Hide()
      c.badgeBg:Hide()
      if worn then
        c.icon.SetItem(U.LinkID(worn))
        c.icon:SetDesaturated(true)
        c.icon:SetAlpha(0.6)
      else
        c.icon:SetTexture(G.EMPTY_ICON[group])
        c.icon.SetQuality(nil)
        c.icon:SetDesaturated(false)
        c.icon:SetAlpha(0.5)
      end
      c.name:SetText("|cff9aa0aa" .. G.GROUP[group].label .. "|r")
      c.sub:SetText(why and ("|cff808080" .. why .. "|r") or "")
    end
  end
  return c
end

-------------------------------------------------------------------------------
-- The view
-------------------------------------------------------------------------------

local OPT_COLS -- (made in Build: they read the result shown)

local function Build(parent, standalone)
  local v = CreateFrame("Frame", nil, parent)
  local cells, result, plan = {}, nil, nil

  -- the message shown instead of everything when nothing can be scored
  local block = CreateFrame("Frame", nil, v)
  block:SetAllPoints()
  block:Hide()
  W.Fill(block, T.CARD)
  local blockText = W.Text(block, "ARLEAHFontHighlight", "CENTER")
  blockText:SetPoint("CENTER", 0, 14)
  blockText:SetWidth(460)
  local blockBtn = W.Button(block, "", 200, 22)
  blockBtn:SetPoint("TOP", blockText, "BOTTOM", 0, -12)
  W.Primary(blockBtn)
  local body = CreateFrame("Frame", nil, v)
  body:SetAllPoints()

  ---------------------------------------------------------------------------
  -- top row: character, spec, setup, levels ahead, Forever Leveling BiS, scan
  ---------------------------------------------------------------------------
  local charBtn = W.Button(body, "", 176, TOP_H)
  charBtn:SetPoint("TOPLEFT", 0, 0)
  charBtn.text:SetJustifyH("LEFT")
  W.Tip(charBtn, "Whose upgrades", "You, or any character of yours on this side that ran ARL with the Auction House "
    .. "feature on (its gear as it last logged out). Purchases come to the character buying: mail them on.")
  local specBtn = W.Button(body, "", 120, TOP_H)
  specBtn:SetPoint("LEFT", charBtn, "RIGHT", 4, 0)
  W.Tip(specBtn, "Spec", "The spec the gear is judged for, as Forever Leveling BiS names it. Yours follows Forever "
    .. "Leveling BiS's spec lines unless you pick one here.")
  local setupBtn = W.Button(body, "", 104, TOP_H)
  setupBtn:SetPoint("LEFT", specBtn, "RIGHT", 4, 0)
  W.Tip(setupBtn, "Weapons", "How the hands are filled: a two-hander, two one-handers, a shield or an off-hand item.")
  local aheadMinus = W.Button(body, "-", 20, TOP_H)
  aheadMinus:SetPoint("LEFT", setupBtn, "RIGHT", 8, 0)
  local aheadText = W.Text(body, "ARLEAHFontHighlightSmall", "CENTER")
  aheadText:SetPoint("LEFT", aheadMinus, "RIGHT", 0, 0)
  aheadText:SetWidth(58)
  local aheadPlus = W.Button(body, "+", 20, TOP_H)
  aheadPlus:SetPoint("LEFT", aheadText, "RIGHT", 0, 0)
  local aheadTip = function(tt)
    tt:AddLine("Levels ahead", 1, 1, 1)
    tt:AddLine("Also suggest gear the character can wear only a few levels from now, to buy while it's cheap.",
      T.DIM[1], T.DIM[2], T.DIM[3], true)
  end
  W.Tip(aheadMinus, aheadTip)
  W.Tip(aheadPlus, aheadTip)
  local function Ahead(d)
    ns.char.upAhead = math.max(0, math.min(MAX_AHEAD, (ns.char.upAhead or 0) + d))
    G.Dirty()
    v.Refresh()
  end
  ns.Script(aheadMinus, "OnClick", function()
    Ahead(-1)
  end)
  ns.Script(aheadPlus, "OnClick", function()
    Ahead(1)
  end)

  local flb = W.Button(body, "FLB", 34, TOP_H, function()
    if not G.OpenFLB() then
      ns.Print("Forever Leveling BiS isn't loaded.")
    end
  end)
  flb:SetPoint("LEFT", aheadPlus, "RIGHT", 8, 0)
  W.Tip(flb, function(tt)
    tt:AddLine("Scored by Forever Leveling BiS", 1, 1, 1)
    local how
    if result and result.mode == "line" then
      how = ("Your %s spec line: the same numbers as its tooltips."):format(G.SpecLabel(result.spec))
    elseif result then
      how = ("Its %s weights at level %d, scored against the gear %s last wore."):format(G.SpecLabel(result.spec),
        result.level, result.me and "you" or result.name)
    end
    if how then
      tt:AddLine(how, T.DIM[1], T.DIM[2], T.DIM[3], true)
    end
    tt:AddLine("The guild judges gear with Forever Leveling BiS, so ARL uses its stat weights too. To fine-tune "
      .. "them, change them there.", T.DIM[1], T.DIM[2], T.DIM[3], true)
    tt:AddLine("Click: open Forever Leveling BiS's settings.", 0.5, 0.5, 0.5)
  end)

  local scanBtn = W.Button(body, "Scan", 60, TOP_H, function()
    local ok, why = S.Start()
    if not ok then
      ns.Print("Scan: %s.", why)
    end
    v.Refresh()
  end)
  scanBtn:SetPoint("TOPRIGHT", 0, 0)
  W.Primary(scanBtn)
  W.Tip(scanBtn, function(tt)
    tt:AddLine("Scan", 1, 1, 1)
    tt:AddLine("Runs Auctionator's Full Scan. Its fast scan reads every auction at once (the game allows it every "
      .. "15 minutes); ARL keeps the cheapest of each piece of gear.", T.DIM[1], T.DIM[2], T.DIM[3], true)
    if S.NeedsFast() then
      tt:AddLine("Auctionator is set to its default scan, which has no item links: " .. FAST_HINT .. ".", T.WARN[1],
        T.WARN[2], T.WARN[3], true)
    end
    local wait = S.NeedsFast() == false and S.Wait() or 0
    if wait > 0 then
      tt:AddLine(("Next scan in %s."):format(SecondsToTime and SecondsToTime(wait) or (wait .. "s")), T.WARN[1],
        T.WARN[2], T.WARN[3])
    end
  end)
  local scanText = W.Text(body, "ARLEAHFontDisableSmall", "RIGHT")
  scanText:SetPoint("RIGHT", scanBtn, "LEFT", -8, 0)
  scanText:SetPoint("LEFT", flb, "RIGHT", 8, 0)
  scanText:SetWordWrap(false)

  ---------------------------------------------------------------------------
  -- the card: standouts, max price, smallest upgrade, ranking
  ---------------------------------------------------------------------------
  local card = CreateFrame("Frame", nil, body)
  card:SetPoint("TOPLEFT", 0, -(TOP_H + 4))
  card:SetPoint("TOPRIGHT", 0, -(TOP_H + 4))
  card:SetHeight(CARD_H)
  W.Fill(card, T.CARD)
  local rank = W.Segmented(card, { { "value", "Per gold", "The most upgrade for each gold first." },
    { "rich", "Biggest", "The biggest upgrade under your max price first." } }, function(key)
    ns.Set("upRich", key == "rich")
  end, 20)
  rank:SetPoint("RIGHT", -2, 0)
  local minBtn = W.Button(card, "", 44, 20)
  minBtn:SetPoint("RIGHT", rank, "LEFT", -8, 0)
  local minLabel = W.Text(card, "ARLEAHFontDisableSmall", "RIGHT")
  minLabel:SetPoint("RIGHT", minBtn, "LEFT", -4, 0)
  minLabel:SetText("At least")
  W.Tip(minBtn, "Smallest upgrade", "Upgrades smaller than this aren't suggested (an empty slot always is).")
  ns.Script(minBtn, "OnClick", function(self)
    local opts = {}
    for _, p in ipairs({ 0, 1, 2, 5, 10, 20 }) do
      opts[#opts + 1] = { p, p .. "%" }
    end
    W.Popup(self, opts, function(p)
      ns.Set("upMinGain", p)
    end, ns.Get("upMinGain"))
  end)
  local maxBox = W.GoldBox(card, 60, function()
    return ns.Get("upMaxPrice")
  end, function(c)
    ns.Set("upMaxPrice", math.max(0, c))
  end, "any")
  maxBox:SetPoint("RIGHT", minLabel, "LEFT", -10, 0)
  local maxLabel = W.Text(card, "ARLEAHFontDisableSmall", "RIGHT")
  maxLabel:SetPoint("RIGHT", maxBox, "LEFT", -4, 0)
  maxLabel:SetText("Max each")
  W.Tip(maxBox, "Max price", "The most one item may cost, in gold (empty: no limit).")

  -- standouts: two small buttons (icon + name + badge); a click shows that slot
  local function Standout(label)
    local b = CreateFrame("Button", nil, card)
    b:SetHeight(CARD_H)
    W.Highlight(b)
    b.label = W.Text(b, "ARLEAHFontDisableSmall")
    b.label:SetPoint("LEFT", 6, 0)
    b.label:SetText(label)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(16, 16)
    b.icon:SetPoint("LEFT", b.label, "RIGHT", 4, 0)
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.text = W.Text(b, "ARLEAHFontHighlightSmall")
    b.text:SetPoint("LEFT", b.icon, "RIGHT", 4, 0)
    b.text:SetWordWrap(false)
    ns.Script(b, "OnEnter", function(self)
      if self.opt then
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        OptionTip(GameTooltip, self.opt, result)
        GameTooltip:Show()
      end
    end)
    ns.Script(b, "OnLeave", GameTooltip_Hide)
    ns.Script(b, "OnClick", function(self)
      if self.opt then
        ns.char.upGroup = self.opt.group
        v.Refresh()
      end
    end)
    function b.Set(o)
      b.opt = o
      if not o then
        b:Hide()
        return
      end
      b.icon:SetTexture(U.Item(o.id).icon or 134400)
      b.text:SetText(("%s%s|r %s%s|r %s"):format(Colored(o), o.name, T.Hex(T.GAIN), Pct(o), U.Money(o.price)))
      b.text:SetWidth(math.min(124, math.ceil(b.text:GetStringWidth()) + 2))
      b:SetWidth(b.label:GetStringWidth() + b.text:GetWidth() + 36)
      b:Show()
    end
    return b
  end
  local bigBtn = Standout("Biggest")
  bigBtn:SetPoint("LEFT", 0, 0)
  local valBtn = Standout("Best value")
  valBtn:SetPoint("LEFT", bigBtn, "RIGHT", 4, 0)
  local cardNote = W.Text(card, "ARLEAHFontDisableSmall")
  cardNote:SetPoint("LEFT", 8, 0)
  cardNote:SetPoint("RIGHT", maxLabel, "LEFT", -8, 0)
  cardNote:SetWordWrap(false)

  ---------------------------------------------------------------------------
  -- the grid of slots
  ---------------------------------------------------------------------------
  local grid = CreateFrame("Frame", nil, body)
  grid:SetPoint("TOPLEFT", 0, -GRID_TOP)
  grid:SetPoint("BOTTOMLEFT")
  grid:SetWidth(LEFT_W)

  local function BuyOptions(opts, label)
    if not InAH() then
      ns.Print("Open the auction house to buy.")
      return
    end
    local age, old = GearAge()
    if old then
      ns.Print("The gear prices are from %s: press Scan first, then buy.", age and (U.Ago(age) .. " ago") or "no scan")
      return
    end
    local wants, n = G.Wants(opts)
    if n > 0 and not ns.Buyer.Load(label, wants) then
      ns.Print("a purchase is still being answered: try again in a moment.")
    end
  end

  local function Select(c)
    ns.char.upGroup = c.group
    v.Refresh()
  end
  local function Right(c)
    if c.opt then
      BuyOptions({ c.opt }, "Upgrade")
    end
  end
  for i, g in ipairs(G.GROUPS) do
    cells[i] = Cell(grid, g.key, Select, Right)
  end
  local function LayoutGrid()
    local h = grid:GetHeight()
    if not h or h <= 0 then
      return
    end
    local rows = 8
    local cellH = math.max(28, math.floor((h + 2) / rows) - 2)
    local cellW = math.floor((LEFT_W - 4) / 2)
    for i, c in ipairs(cells) do
      local col = i <= rows and 0 or 1
      local row = (i - 1) % rows
      c:ClearAllPoints()
      c:SetPoint("TOPLEFT", col * (cellW + 4), -row * (cellH + 2))
      c:SetSize(cellW, cellH)
      local icon = math.min(32, cellH - 8)
      c.icon:SetSize(icon, icon)
      c.icon.ring:SetSize(icon + 2, icon + 2)
    end
  end
  ns.Script(grid, "OnSizeChanged", LayoutGrid)

  ---------------------------------------------------------------------------
  -- the right side: the slot's options, Buy, the budget plan
  ---------------------------------------------------------------------------
  local side = CreateFrame("Frame", nil, body)
  side:SetPoint("TOPLEFT", grid, "TOPRIGHT", 8, 0)
  side:SetPoint("BOTTOMRIGHT")
  local sideTitle = W.Text(side, "ARLEAHFontNormal")
  sideTitle:SetPoint("TOPLEFT", 2, -2)
  sideTitle:SetTextColor(T.TITLE[1], T.TITLE[2], T.TITLE[3])
  local sideSub = W.Text(side, "ARLEAHFontDisableSmall", "RIGHT")
  sideSub:SetPoint("TOPRIGHT", -2, -4)

  local planBox = CreateFrame("Frame", nil, side)
  planBox:SetPoint("BOTTOMLEFT")
  planBox:SetPoint("BOTTOMRIGHT")
  planBox:SetHeight(52)
  W.Fill(planBox, T.CARD)
  local budgetLabel = W.Text(planBox, "ARLEAHFontNormal")
  budgetLabel:SetPoint("TOPLEFT", 8, -8)
  budgetLabel:SetText("Budget plan")
  budgetLabel:SetTextColor(T.TITLE[1], T.TITLE[2], T.TITLE[3])
  local budgetBox = W.GoldBox(planBox, 64, function()
    return ns.char.upBudget
  end, function(c)
    ns.char.upBudget = c > 0 and c or nil
    v.Refresh()
  end, "gold")
  budgetBox:SetPoint("LEFT", budgetLabel, "RIGHT", 8, 0)
  W.Tip(budgetBox, "Budget", "Spend up to this much in all: the plan picks at most one upgrade per slot, for the "
    .. "biggest total upgrade (Forever Leveling BiS's score) within it.")
  local buyPlan = W.Button(planBox, "Buy plan", 80, 20)
  buyPlan:SetPoint("TOPRIGHT", -6, -6)
  W.Primary(buyPlan)
  W.Tip(buyPlan, "Buy plan", "Opens the buy plan window on the plan's upgrades: Buy next buys them one press at a "
    .. "time, each searched live first and never over its price plus the buy margin (Settings > Prices). Needs a "
    .. "scan from the last hour.")
  local planText = W.Text(planBox, "ARLEAHFontHighlightSmall")
  planText:SetPoint("BOTTOMLEFT", 8, 8)
  planText:SetPoint("RIGHT", -8, 0)
  planText:SetWordWrap(false)
  planBox:EnableMouse(true)
  W.Tip(planBox, function(tt)
    tt:AddLine("Budget plan", 1, 1, 1)
    if not plan then
      tt:AddLine("Type a budget: the plan picks at most one upgrade per slot, for the biggest total upgrade "
        .. "within it. The slots then show what the plan buys.", T.DIM[1], T.DIM[2], T.DIM[3], true)
      return
    end
    for _, o in ipairs(plan.picks) do
      tt:AddDoubleLine(("%s%s|r %s%s|r"):format(Colored(o), o.name, T.Hex(T.GAIN), Pct(o)), U.Money(o.price),
        1, 1, 1, 1, 1, 1)
    end
    tt:AddLine(" ")
    tt:AddDoubleLine("In all", U.Money(plan.cost), 0.8, 0.8, 0.8, 1, 1, 1)
    tt:AddLine("The slots show what the plan buys (a mark on their right edge), even where another pick gives "
      .. "more per gold.", T.DIM[1], T.DIM[2], T.DIM[3], true)
  end)
  ns.Script(buyPlan, "OnClick", function()
    if plan then
      BuyOptions(plan.picks, "Upgrade plan")
    end
  end)

  local buyBtn = W.Button(side, "Buy", 70, 20)
  buyBtn:SetPoint("BOTTOMRIGHT", planBox, "TOPRIGHT", 0, 6)
  W.Primary(buyBtn)
  local pickText = W.Text(side, "ARLEAHFontDisableSmall")
  pickText:SetPoint("LEFT", side, "LEFT", 2, 0)
  pickText:SetPoint("RIGHT", buyBtn, "LEFT", -8, 0)
  pickText:SetPoint("BOTTOM", buyBtn, "BOTTOM", 0, 4)
  pickText:SetWordWrap(false)
  local chosen -- the option row chosen in the list (else the slot's pick)

  OPT_COLS = {
    { key = "name", label = "Item", kind = "item", sort = function(row) return row.name end,
      sub = function(row)
        local o = row.opt
        local bits = {}
        if o.later then
          bits[#bits + 1] = ("|cff66bbfflevel %d|r"):format(o.minLevel)
        end
        bits[#bits + 1] = (o.n or 1) .. " listed"
        return table.concat(bits, " · ")
      end },
    { key = "gain", label = "Upgrade", width = 58, justify = "RIGHT", desc = true, chip = true,
      sort = function(row) return row.opt.pct or 99 end,
      text = function(row) return Pct(row.opt) end,
      gain = function() return true end,
      tip = "How much better than what's worn now (Forever Leveling BiS's score); NEW fills an empty slot." },
    { key = "price", label = "Price", width = 74, justify = "RIGHT", sort = function(row) return row.opt.price end,
      text = function(row) return U.Money(row.opt.price) end },
  }
  local list = ns.List.New(side, "upgrades", OPT_COLS, {
    tooltip = function(tt, row)
      OptionTip(tt, row.opt, result)
    end,
    onClick = function(row, button)
      if button == "RightButton" then
        BuyOptions({ row.opt }, "Upgrade")
        return
      end
      chosen = row.opt
      v.Refresh()
    end,
  })
  list:SetPoint("TOPLEFT", side, "TOPLEFT", 0, -20)
  list:SetPoint("BOTTOMRIGHT", buyBtn, "TOPRIGHT", 0, 6)
  ns.Script(buyBtn, "OnClick", function()
    local o = chosen or (result and ns.char.upGroup and result.groups[ns.char.upGroup].best)
    if o then
      BuyOptions({ o }, "Upgrade")
    end
  end)

  ---------------------------------------------------------------------------
  -- pickers
  ---------------------------------------------------------------------------
  ns.Script(charBtn, "OnClick", function(self)
    local opts = {}
    for _, c in ipairs(G.Chars()) do
      opts[#opts + 1] = { c.name, ("%s%s|r |cff9aa0aa%d %s|r"):format(ClassHex(c.class), c.name, c.level,
        ClassName(c.class)) }
    end
    W.Popup(self, opts, function(name)
      ns.char.upChar = name
      chosen = nil
      v.Refresh()
    end, CurrentChar())
  end)
  ns.Script(specBtn, "OnClick", function(self)
    local c = G.Char(CurrentChar())
    local specs = c and G.Specs(c.class)
    if not specs then
      return
    end
    local opts = { { "", "|cff9aa0aaForever Leveling BiS's choice|r" } }
    for _, s in ipairs(specs) do
      opts[#opts + 1] = { s, G.SpecLabel(s) }
    end
    local pick = c.pick and c.pick.spec or ""
    W.Popup(self, opts, function(s)
      G.Pick(CurrentChar(), s ~= "" and s or nil, nil)
      chosen = nil
      v.Refresh()
    end, pick)
  end)
  ns.Script(setupBtn, "OnClick", function(self)
    local name = CurrentChar()
    local c = G.Char(name)
    if not c then
      return
    end
    local spec, setup = G.SpecOf(name)
    local opts = {}
    for _, s in ipairs(G.Setups(c.class, spec)) do
      opts[#opts + 1] = { s, G.SetupLabel(s) }
    end
    W.Popup(self, opts, function(s)
      G.Pick(name, c.pick and c.pick.spec or nil, s)
      chosen = nil
      v.Refresh()
    end, setup)
  end)

  ---------------------------------------------------------------------------
  -- painting
  ---------------------------------------------------------------------------
  local function Block(text, button, fn)
    block:Show()
    body:Hide()
    blockText:SetText(text)
    if button then
      blockBtn:SetText(button)
      W.Fit(blockBtn, 160)
      ns.Script(blockBtn, "OnClick", fn)
      blockBtn:Show()
    else
      blockBtn:Hide()
    end
  end

  local function ScanLine()
    local busy, done, total = S.Progress()
    if busy then
      return ("%sScan: %s|r %s"):format(T.AccentHex(), busy, total > 0 and (done .. " / " .. total) or "")
    end
    local age, old = GearAge()
    if not age then
      return "No fast scan yet"
    end
    return ("%s%d pieces of gear · scanned %s ago%s|r"):format(old and T.Hex(T.WARN) or "", S.Count(), U.Ago(age),
      old and ": scan before buying" or "")
  end

  local function WhyEmpty(r, gk)
    local g = G.GROUP[gk]
    if gk == "offhand" and r.setup == "twohand" then
      return "two-hander: no off hand"
    end
    if gk == "ranged" and (r.char.class == "MAGE" or r.char.class == "PRIEST" or r.char.class == "WARLOCK") then
      return "no better wand listed"
    end
    local worn = false
    for _, s in ipairs(g.slots) do
      worn = worn or r.worn[s] ~= nil
    end
    if r.settings.max > 0 then
      return worn and "nothing better under your max price" or "nothing listed under your max price"
    end
    return worn and "nothing better listed" or "nothing listed"
  end

  function v.Refresh()
    if not v:IsVisible() then
      return
    end
    if not G.FLB() then
      Block("The Upgrades view judges gear with Forever Leveling BiS, like the rest of the guild. Install or turn "
        .. "on Forever Leveling BiS (a version with spec lines), then /reload.")
      return
    end
    local name = CurrentChar()
    if not name then
      Block("Your character isn't known yet. Wait a moment, or /reload.")
      return
    end
    local r, why = G.Result(name)
    if S.At() == 0 and not S.Busy() then
      local needsFast = S.NeedsFast()
      Block(needsFast and ("Upgrades reads the gear from Auctionator's fast scan, which has every auction's item link. "
        .. "Auctionator is set to its default scan: " .. FAST_HINT .. ", then Scan.")
        or "No fast scan yet. Run Auctionator's Full Scan (the game allows a fast one every 15 minutes).",
        InAH() and "Scan" or nil, function()
          local ok, err = S.Start()
          if not ok then
            ns.Print("Scan: %s.", err)
          end
          v.Refresh()
        end)
      return
    end
    block:Hide()
    body:Show()
    result = r

    -- top row
    local c = G.Char(name)
    charBtn:SetText(("%s%s|r |cff9aa0aa%d %s|r"):format(ClassHex(c.class), name, c.level or 0, ClassName(c.class)))
    local spec, setup = G.SpecOf(name)
    specBtn:SetText(G.SpecLabel(spec) .. ((c.pick and c.pick.spec) and "" or " |cff9aa0aa(FLB)|r"))
    setupBtn:SetText(G.SetupLabel(setup))
    local ahead = ns.char.upAhead or 0
    local lvl = (name == G.Me()) and UnitLevel("player") or (c.level or 0)
    aheadText:SetText(ahead > 0 and ("%d |cff66bbff+%d|r"):format(lvl, ahead) or ("Level %d"):format(lvl))
    W.Enable(aheadMinus, ahead > 0)
    W.Enable(aheadPlus, ahead < MAX_AHEAD and lvl + ahead < 60)
    scanText:SetText(ScanLine())
    W.Enable(scanBtn, InAH() and not S.Busy() and (S.NeedsFast() ~= false or S.Wait() == 0))

    -- card
    rank.Set(ns.Get("upRich") and "rich" or "value")
    minBtn:SetText((ns.Get("upMinGain") or 0) .. "%")
    maxBox.Refresh()
    if r and r.done then
      bigBtn.Set(r.biggest)
      valBtn.Set(r.bestValue ~= r.biggest and r.bestValue or nil)
      cardNote:SetShown(not r.biggest)
      cardNote:SetText(r.biggest and "" or "No upgrades in the last scan for this character and spec.")
    else
      bigBtn.Set(nil)
      valBtn.Set(nil)
      cardNote:Show()
      cardNote:SetText(why == "busy" and "Working out the upgrades..." or (why == "noweights" and
        "Forever Leveling BiS has no weights for this spec at this level." or ""))
    end

    -- the budget plan
    plan = r and r.done and G.Plan(r, ns.char.upBudget) or nil
    local planned = {}
    wipe(PLANNED)
    if plan then
      for _, o in ipairs(plan.picks) do
        planned[o.group] = o
        PLANNED[o] = true
      end
      planText:SetText(("%d upgrade%s for %s · score %s+%.1f|r"):format(#plan.picks, #plan.picks == 1 and "" or "s",
        U.Money(plan.cost), T.Hex(T.GAIN), plan.gain))
    elseif ns.char.upBudget then
      planText:SetText("|cff9aa0aaNothing fits that budget.|r")
    else
      planText:SetText("|cff9aa0aaType a budget: the most upgrade for that much gold in all.|r")
    end
    budgetBox.Refresh()
    W.Enable(buyPlan, plan ~= nil and InAH())

    -- the grid
    local sel = ns.char.upGroup or "head"
    for _, cell in ipairs(cells) do
      local gk = cell.group
      local g = r and r.groups[gk]
      local best = g and g.best
      local worn
      if r then
        local slots = G.GROUP[gk].slots
        local w = r.worn[slots[1]] or (slots[2] and r.worn[slots[2]])
        worn = w and w.link
      end
      local whyCell = r and not best and WhyEmpty(r, gk) or (not r and "..." or nil)
      -- (with a budget plan, a slot shows what the plan buys there, which can be a bigger upgrade than the pick
      -- that gives the most per gold)
      cell.Paint(planned[gk] or best, worn, whyCell, gk == sel, planned[gk] ~= nil, r)
    end

    -- the slot's options
    local g = r and r.groups[sel]
    local rows = {}
    if g then
      if planned[sel] then -- (the plan's pick first)
        local o = planned[sel]
        rows[1] = { id = o.id, name = o.name, opt = o, plan = true }
      end
      for _, o in ipairs(g.options) do
        if o ~= planned[sel] then
          rows[#rows + 1] = { id = o.id, name = o.name, opt = o }
        end
      end
    end
    if chosen and not (g and chosen.group == sel) then
      chosen = nil
    end
    sideTitle:SetText(G.GROUP[sel].label)
    sideSub:SetText(g and (#g.options .. " option" .. (#g.options == 1 and "" or "s")) or "")
    list.SetRows(rows, r and "Nothing here is an upgrade." or "Working...")
    local pick = chosen or planned[sel] or (g and g.best)
    if pick then
      pickText:SetText(("%s%s|r %s%s|r %s"):format(Colored(pick), pick.name, T.Hex(T.GAIN), Pct(pick),
        U.Money(pick.price)))
    else
      pickText:SetText("")
    end
    W.Enable(buyBtn, pick ~= nil and InAH())
  end

  local function Soon()
    if v:IsVisible() then
      ns.Debounce("upgrades" .. tostring(v), 0.15, v.Refresh)
    end
  end
  for _, msg in ipairs({ "GEAR", "GEAR_RESULT", "GEAR_OFFERS", "SCAN", "GEAR_DIRTY", "BUYER", "SETTING", "ITEMS" }) do
    ns.Listen(msg, Soon)
  end
  ns.Script(v, "OnShow", function()
    ns.Call(LayoutGrid)
    ns.Call(v.Refresh)
  end)
  v.standalone = standalone
  return v
end

ns.Tab.Register({ key = "upgrades", title = "Upgrades", build = Build })

-------------------------------------------------------------------------------
-- The window away from the auction house (/arl upgrades)
-------------------------------------------------------------------------------

local window

local function OpenWindow()
  if not window then
    T.Fonts()
    window = ns.ARLE.UI.Window:New({ name = "ARLEUpgradesFrame", title = "ARL Upgrades", width = 800, height = 470,
      store = ns.char, key = "upPos", escClose = true, point = { "CENTER", UIParent, "CENTER", 0, 40 } })
    local view = Build(window.content, true)
    view:SetAllPoints(window.content)
    window.view = view
  end
  window:Show()
  window.view:Show()
  ns.Call(window.view.Refresh)
end

ns.Upgrades = { Open = OpenWindow }

ns.Command("upgrades", "the Upgrades view in a window (gear upgrades for you or your characters)", function()
  OpenWindow()
end)
ns.Command("forget", "takes a character off the Upgrades view's list: forget <First Surname>", function(rest)
  local name = rest:match("^%s*(.-)%s*$")
  if name == "" then
    ns.Print("Usage: /arl ah forget <First Surname>")
  elseif G.Forget(name) then
    ns.Print("%s forgotten.", name)
  else
    ns.Print("No character %q to forget (you can't forget the one you're on).", name)
  end
end, "<name>")
ns.Command("gearstats", "an item's stats as the Upgrades view reads them, and its upgrade for you: gearstats <item link>",
  function(rest)
    local link = G.ShortLink(rest) or G.ShortLink(rest:match("(item:[%-%d:]+)") or "")
    if not link then
      ns.Print("Usage: /arl ah gearstats <shift-click an item>")
      return
    end
    local s = G.Stats(link)
    if not s then
      ns.Print("That item isn't loaded yet: try again in a moment.")
      return
    end
    local parts = {}
    for k, v in pairs(s) do
      parts[#parts + 1] = ("%s %s"):format(k, (math.floor(v * 100 + 0.5) / 100))
    end
    table.sort(parts)
    ns.Print("Stats: %s", #parts > 0 and table.concat(parts, ", ") or "none")
    local api = G.FLB()
    if api then
      local gain, loading = ns.Lib.Call(api.GetGain, link)
      ns.Print("Forever Leveling BiS: %s", gain and ("gain %+.1f for your main spec"):format(gain) or (loading and
        "still loading" or "not an upgrade you can wear now"))
    else
      ns.Print("Forever Leveling BiS isn't loaded: upgrades can't be judged.")
    end
  end, "<item>")
