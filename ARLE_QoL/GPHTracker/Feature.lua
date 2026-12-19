-- GPH Tracker: turning it on and off, the events it listens to, its
-- commands, status line and report. The counting is in Session.lua, the
-- widget in UI.lua (see Session.lua's header for the design).
local _, ns = ...
local G = ns.GPH
if not G then
  return
end
local ARLE = _G.ARLExtensions
local F = G.F
local Lib = ARLE.Lib
local AH = ARLE.Bridge.Auctionator

local BAGS = 0.2 -- s: one look at the bags for a burst of bag events

-- Windows that take items out of the bags without them being "used":
-- the interaction manager's (any kind) and the older events, open / close.
local WINDOWS = {
  { "MERCHANT_SHOW", "MERCHANT_CLOSED", "merchant" },
  { "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "bank" },
  { "MAIL_SHOW", "MAIL_CLOSED", "mail" },
  { "TRADE_SHOW", "TRADE_CLOSED", "trade" },
  { "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "auction" },
  { "GUILDBANKFRAME_OPENED", "GUILDBANKFRAME_CLOSED", "guild bank" },
  { "TRADE_SKILL_SHOW", "TRADE_SKILL_CLOSE", "profession" },
  { "CRAFT_SHOW", "CRAFT_CLOSE", "craft" },
  { "QUEST_PROGRESS", "QUEST_FINISHED", "quest" },
  { "QUEST_COMPLETE", "QUEST_FINISHED", "quest" },
}

function F:Toggle()
  if G.UI then
    G.UI.Toggle()
  end
end

function F:main()
  self:Toggle()
end

function F:OnResetPosition()
  if G.UI then
    G.UI.ResetPosition()
  end
end

local function Bags()
  F:Debounce("bags", BAGS, G.Bags)
end

local function Merchant(open)
  if open then
    G.MerchantOpened()
  else
    G.CheckRepair()
    G.MerchantClosed()
  end
end

function F:OnEnable()
  self.shared.buyPrices = nil -- (0.29-0.33's own merchant prices: Auctionator's are used now)
  G.Wake()
  G.ClearExchange()

  -- 0.35.1: auto-start in dungeons is on for everyone once (it was off by
  -- default; it now waits for the first kill or loot, in a full group).
  if not self.db.autoStartSeen then
    self.db.autoStartSeen = true
    if (self.db.autoStart or "off") == "off" then
      self.db.autoStart = "dungeons"
    end
  end
  G.pending = nil
  -- (a kill or loot in the dungeon starts a waiting session first, so that
  -- loot counts: G.Trigger)
  self:On("CHAT_MSG_LOOT", function(_, _, text)
    if G.pending and G.IsOwnLoot and G.IsOwnLoot(text) then
      G.Trigger("loot")
    end
    G.OnLootLine(text)
  end)
  self:On("CHAT_MSG_MONEY", function(_, _, text)
    G.Trigger("coin")
    G.OnMoneyLine(text)
  end)
  self:On("LOOT_OPENED", function()
    G.Trigger("loot")
  end)
  for _, event in ipairs({ "PARTY_KILL", "BOSS_KILL", "ENCOUNTER_END" }) do
    self:On(event, function()
      G.Trigger("kill")
    end)
  end
  self:On("QUEST_TURNED_IN", function(_, _, _, _, money)
    money = Lib.Plain(money)
    if type(money) == "number" and money > 0 and F.db.quest ~= false then
      G.AddMoney("quest", money)
    end
  end)
  self:On("BAG_UPDATE_DELAYED", Bags)
  -- (an item's own spell cast just before it leaves the bags: it was used)
  self:OnUnit("UNIT_SPELLCAST_SUCCEEDED", "player", function(_, _, _, _, spellID)
    G.OnCast(spellID)
  end)
  self:OnUnit("UNIT_SPELLCAST_CHANNEL_START", "player", function(_, _, _, _, spellID)
    G.OnCast(spellID)
  end)
  self:On("GET_ITEM_INFO_RECEIVED", function()
    if G.Session() then
      F:Debounce("prices", 0.5, G.Changed)
    end
  end)

  -- windows that move items out of the bags
  for _, w in ipairs(WINDOWS) do
    local key = w[3]
    self:On(w[1], function()
      G.SetExchange(key, true)
      if key == "merchant" then
        Merchant(true)
      end
    end)
    -- (QUEST_FINISHED closes both quest windows: one handler per event, so it clears the key once)
    if not (w[2] == "QUEST_FINISHED" and key == "quest" and w[1] == "QUEST_COMPLETE") then
      self:On(w[2], function()
        G.SetExchange(key, false)
        if key == "merchant" then
          Merchant(false)
        end
      end)
    end
  end
  self:On("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(_, _, kind)
    kind = Lib.Plain(kind)
    G.SetExchange("window " .. tostring(kind), true)
    local T = Enum and Enum.PlayerInteractionType
    if T and kind == T.Merchant then
      Merchant(true)
    end
  end)
  self:On("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", function(_, _, kind)
    kind = Lib.Plain(kind)
    G.SetExchange("window " .. tostring(kind), false)
    local T = Enum and Enum.PlayerInteractionType
    if T and kind == T.Merchant then
      Merchant(false)
    end
  end)
  local function Repair()
    F:Debounce("repair", 0.3, G.CheckRepair)
  end
  self:On("PLAYER_MONEY", Repair)
  self:On("UPDATE_INVENTORY_DURABILITY", Repair)

  self:On("PLAYER_FLAGS_CHANGED", function(_, _, unit)
    if unit == "player" then
      G.OnAfk(Lib.Plain(UnitIsAFK("player")) and true or false)
    end
  end)
  local function Zone()
    F:Debounce("zone", 1, function()
      G.ClearExchange() -- (a loading screen closes every window)
      G.ResetCounts()
      G.CheckZone()
    end)
  end
  self:On("PLAYER_ENTERING_WORLD", Zone)
  self:On("ZONE_CHANGED_NEW_AREA", Zone)
  self:On("PLAYER_REGEN_DISABLED", function()
    if G.UI then
      G.UI.Combat(true)
    end
  end)
  self:On("PLAYER_REGEN_ENABLED", function()
    if G.UI then
      G.UI.Combat(false)
    end
  end)

  self:Ticker(1, function()
    if G.UI then
      G.UI.Tick()
    end
  end)
  self:Ticker(0.2, function()
    if G.UI then
      G.UI.Hover()
    end
  end)
  self:Ticker(G.BEAT, function()
    G.Beat()
    G.CheckLeft()
  end)
  -- (Auctionator's callback is once a session and has no unregister: it does nothing while this is off)
  if not F.ahHooked then
    F.ahHooked = AH.OnDBUpdate(function()
      if F._active and G.Session() then
        G.Changed()
      end
    end)
  end
  if G.UI then
    G.UI.Init()
  end
  Zone()
end

function F:OnDisable()
  -- Nothing is counted while it's off, so the clock stops too.
  G.Pause("off")
  if G.UI then
    G.UI.Off()
  end
end

function F:OnOptionChanged()
  if G.UI then
    G.UI.Options()
  end
  G.Changed()
end

function F:GetStatus()
  local s = G.Session()
  local widget = G.UI and G.UI.Shown() and "widget shown" or "widget hidden (/arl gph)"
  local auto = F.db.autoStart or "off"
  local autoText = auto == "off" and "no auto-start"
    or ((auto == "dungeons" and "starts in dungeons" or "starts in dungeons and raids")
      .. (F.db.autoWhen ~= "enter" and " at the first kill or loot" or "")
      .. (({ full = ", full group", group = ", in a group", any = "" })[F.db.autoGroup or "full"] or ""))
  if G.pending then
    autoText = autoText .. " (waiting in " .. (G.pending.zone or "the dungeon") .. ")"
  end
  local prices = "Auctionator prices"
  if not s then
    local n = #G.History()
    return ("Active · no session running · %s · %s · %s · %s saved"):format(widget, autoText, prices,
      Lib.Plural(n, "session"))
  end
  local t = G.Totals(s)
  local state = s.state == "running" and "running" or ("paused" .. (s.why == "afk" and " (away)"
    or (s.why == "offline" and " (was offline)" or "")))
  local left = s.left and (" · left " .. (s.zone or "the dungeon") .. ", stops in "
    .. Lib.FormatDuration(math.max(0, G.LEAVE_GRACE - (G.Now() - s.left)))) or ""
  return ("Active · %s %s in %s · profit %s%s%s · %s · %s"):format(state, Lib.FormatTime(t.elapsed),
    s.zone or "?", G.Money(t.profit), t.gph and (" (" .. G.Short(t.gph) .. "/h)") or "", left, widget, autoText)
end

function F:ReportDetails()
  local out = {}
  local s = G.Session()
  if s then
    local t = G.Totals(s)
    out[#out + 1] = ("session: %s, %s, %s, auto %s, left %s"):format(s.state, s.zone or "?",
      Lib.FormatTime(t.elapsed), tostring(s.auto), tostring(s.left))
    -- (%.0f: format("%d") throws past 2^31 copper)
    out[#out + 1] = ("loot %.0f, coin %.0f, quest %.0f, used %.0f, repairs %.0f, profit %.0f copper; %d items without a price"):format(
      t.loot, t.coin, t.quest, t.used, t.repairs, t.profit, t.pending)
    out[#out + 1] = ("log lines: %d"):format(#(s.log or {}))
  else
    out[#out + 1] = "no session"
  end
  local open = G.ExchangeList()
  out[#out + 1] = "windows open: " .. (#open > 0 and table.concat(open, ", ") or "none")
  out[#out + 1] = "saved sessions: " .. #G.History()
  out[#out + 1] = "loot line pattern: " .. tostring(_G.LOOT_ITEM_SELF_MULTIPLE) .. " / money: "
    .. tostring(_G.YOU_LOOT_MONEY)
  return out
end

local function PrintHistory(self)
  local h = G.History()
  if #h == 0 then
    self:Print("no saved sessions yet.")
    return
  end
  self:Print("your last sessions:")
  for i = 1, math.min(10, #h) do
    local s = h[i]
    local t = G.Totals(s)
    print(("   %d. %s, %s, %s: profit %s%s"):format(i, s.zone or "?", date("%d %b %H:%M", s.started or 0),
      Lib.FormatDuration(t.elapsed), G.Money(t.profit), t.gph and (" (" .. G.Short(t.gph) .. "/h)") or ""))
  end
end

-- The session in one line, put in the chat box for the player to send.
local function Share(self)
  local s = G.Session() or G.History()[1]
  if not s then
    self:Print("nothing to share yet.")
    return
  end
  local t = G.Totals(s)
  local plain = function(c)
    return (G.Money(c):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
  end
  local text = ("[ARL] GPH: %s, %s, profit %s%s"):format(s.zone or "?", Lib.FormatDuration(t.elapsed),
    plain(t.profit), t.gph and (" (" .. plain(t.gph) .. " an hour)") or "")
  local open = ChatFrame_OpenChat or (ChatFrameUtil and ChatFrameUtil.OpenChat)
  if not (open and pcall(open, text, DEFAULT_CHAT_FRAME)) then
    self:Print(text)
  end
end

F.commands = {
  { name = "start", help = "starts a new session (or resumes a paused one)", run = function()
    local s = G.Session()
    if s and s.state == "paused" then
      G.Resume()
    elseif not s then
      G.New()
    end
    G.UI.Show()
  end },
  { name = "pause", help = "pauses the session", run = function() G.Pause() end },
  { name = "stop", help = "ends the session and saves it", run = function() G.Stop() end },
  { name = "reset", help = "clears the session's count and clock, without saving it", run = function() G.Reset() end },
  { name = "history", help = "your last saved sessions", run = PrintHistory },
  { name = "share", help = "puts the session's profit in the chat box, for you to send", run = Share },
}

ARLE:RegisterModule(F)
