-- Buyer: the shopping list a plan fills (Buy plan), bought one press at a time.
--
-- The game takes one purchase per click or key press (PlaceBid and
-- ConfirmCommoditiesPurchase need one), so "Buy next" (the button in the ARL
-- tab, also a key binding) does one step per press:
--   * a commodity: press 1 asks the price for the quantity
--     (StartCommoditiesPurchase); COMMODITY_PRICE_UPDATED checks it is still at
--     or under the line's cap (else it is cancelled and searched again);
--     press 2 confirms it;
--   * an item: one press buys the cheapest auction that fits (PlaceBid).
-- Searching needs no press: the line's item is looked up (SendSearchQuery)
-- when it comes up and after each purchase, once ARL's own scan is idle.
-- Never over the cap (the plan's unit price + the buyMargin setting; a deal's
-- line has a hard cap with no margin), never more than the line needs (a
-- bigger stack only when it costs no more than the need at the cap), never
-- your own auctions or your other characters', never past your gold.
--
-- A piece of gear from the Upgrades view is one variant (`variant`: item,
-- random suffix, bonus IDs; Gear.VariantKey): its auction is searched by the
-- item keys browse results showed for the item (GearScan.NextKey; a browse by
-- name finds them when none were seen), and only auctions of that variant
-- count.
--
-- A deal's line also says what each one is worth (`value`: what a vendor
-- pays, or the resale after the cut): every offer and every quote must still
-- earn on it, or it's dropped. The quote is the game's price for the
-- quantity at that moment (cheaper stacks may have sold since the search);
-- the game can raise it while it waits for the confirm press, so each new
-- quote is checked again, and a quote about to run out is asked for again.
local _, ns = ...
local U, P = ns.U, ns.Prices

local B = {}
ns.Buyer = B

local SEARCH_WAIT, SEARCH_TRIES = 8, 3
local BUY_WAIT = 10
local QUOTE_WAIT = 30
local MAX_FAILS = 3

local AH = C_AuctionHouse

local lines = {} -- { id, need, cap, value, bought, spent, skip, fails, from, variant, name }
local step = "idle" -- idle / search / ready / quote / confirm / buying
local cur, offer
local sent = { at = 0, tries = 0 }
local note

local function Changed()
  ns.Fire("BUYER")
end

local function LineName(l)
  return l.name or U.ItemName(l.id)
end

local function Line()
  for _, l in ipairs(lines) do
    if not l.skip and l.bought < l.need then
      return l
    end
  end
end

function B.Lines()
  return lines
end

function B.Active()
  return Line() ~= nil
end

-- What the button says, and whether a press does something.
function B.State()
  if not Line() then
    return "Buy next", false
  elseif step == "ready" then
    return offer and offer.commodity and "Buy (quote)" or "Buy", true
  elseif step == "confirm" then
    return "Confirm", true
  elseif step == "quote" or step == "buying" then
    return "...", false
  end
  return "Searching", false
end

function B.Note()
  return note
end

-------------------------------------------------------------------------------
-- The list
-------------------------------------------------------------------------------

-- Replaces the list with `wants` = { [id] = { qty, unit, hard, value } } from `from` (a plan's name): `hard` =
-- the unit price is the cap itself (no margin); `value` = what one is worth (an offer must earn on it). Gear:
-- keyed by anything, with `id` (the item), `variant` and `name` (the variant's name, for the notes).
-- Refused while a purchase is being answered.
function B.Load(from, wants)
  if step == "buying" or step == "quote" then
    return false
  end
  wipe(lines)
  local margin = 1 + (ns.Get("buyMargin") or 10) / 100
  for id, w in pairs(wants) do
    if w.qty > 0 then
      local cap = w.hard and math.floor(w.unit or 0) or math.floor((w.unit or 0) * margin + 0.5)
      if w.value then
        cap = math.min(cap, math.ceil(w.value) - 1)
      end
      if cap > 0 then
        lines[#lines + 1] = { id = w.id or id, need = w.qty, cap = cap, value = w.value, bought = 0, spent = 0,
          fails = 0, from = from, variant = w.variant, name = w.name }
      end
    end
  end
  table.sort(lines, function(a, b)
    if a.id ~= b.id then
      return a.id < b.id
    end
    return tostring(a.variant) < tostring(b.variant)
  end)
  step, cur, offer, note = "idle", nil, nil, nil
  B.Pump()
  Changed()
  return true
end

function B.Clear()
  if step == "quote" or step == "confirm" then
    pcall(AH.CancelCommoditiesPurchase)
  end
  wipe(lines)
  step, cur, offer, note = "idle", nil, nil, nil
  Changed()
end

-------------------------------------------------------------------------------
-- Searching
-------------------------------------------------------------------------------

local pump
local Answered

local function Search(l)
  if P.Busy() then
    return -- (ARL's own scan answers first; the gear scan only reads what the game already sent)
  end
  local okReady, ready = pcall(AH.IsThrottledMessageSystemReady)
  if okReady and ready == false then
    return
  end
  local sorts = Enum and Enum.AuctionHouseSortOrder and { { sortOrder = Enum.AuctionHouseSortOrder.Price,
    reverseSort = false } } or {}
  local key = P.Key(l.id)
  if l.variant then
    -- gear: each item key browse results showed for it, then a browse by name for more, then it's gone
    key = ns.GearScan.NextKey(l)
    if not key then
      if not l.browsed and ns.GearScan.Browse(l.id) then
        l.browsed = true
        step, cur, offer = "browse", l, nil
        sent.at = GetTime()
        ns.Trace("buy: browsing for %s (no item key seen yet)", LineName(l))
      elseif l.browsed then
        ns.Trace("buy: %s: every item key searched", LineName(l))
        cur = l
        Answered(nil)
      else
        ns.Trace("buy: %s: waiting for the item's name", LineName(l))
      end
      return
    end
  end
  if pcall(AH.SendSearchQuery, key, sorts, true) then
    step, cur, offer = "search", l, nil
    sent.at, sent.tries = GetTime(), sent.tries + 1
    ns.Trace("buy: searching %s (try %d)", LineName(l), sent.tries)
  end
end

-- An offer for the line from a commodity answer: the quantity at or under the cap, up to the need.
local function CommodityOffer(l)
  local ok, n = pcall(AH.GetNumCommoditySearchResults, l.id)
  local qty, total, top = 0, 0, 0
  local want = l.need - l.bought
  for i = 1, (ok and n or 0) do
    local okR, r = pcall(AH.GetCommoditySearchResultInfo, l.id, i)
    if okR and type(r) == "table" and not P.Owned(r) then
      local unit = U.Plain(r.unitPrice)
      local avail = (U.Plain(r.quantity) or 0) - (U.Plain(r.numOwnerItems) or 0)
      if not unit or unit > l.cap then
        break
      end
      local take = math.min(avail, want - qty)
      if take > 0 then
        qty, total, top = qty + take, total + take * unit, unit
      end
      if qty >= want then
        break
      end
    end
  end
  if qty > 0 then
    return { commodity = true, qty = qty, total = total, unit = top }
  end
end

-- An offer from an item answer: the cheapest auction per item at or under the cap that isn't too big.
local function ItemOffer(l, key)
  local ok, n = pcall(AH.GetNumItemSearchResults, key)
  local want = l.need - l.bought
  local best
  for i = 1, (ok and n or 0) do
    local okR, r = pcall(AH.GetItemSearchResultInfo, key, i)
    -- (an auction with no buyout is bid only: a bid isn't a purchase, it's never placed)
    local buyout = okR and type(r) == "table" and U.Plain(r.buyoutAmount)
    if buyout and l.variant then
      -- another variant of the item has other stats: the same variant (item, suffix, bonuses), or the same full
      -- name ("... of the Bear") when the two links are written differently
      local link = U.Plain(r.itemLink)
      local same = ns.Gear.VariantKey(link) == l.variant
      if not same and l.name and type(link) == "string" then
        same = ((C_Item and C_Item.GetItemInfo or GetItemInfo)(link)) == l.name
      end
      if not same then
        buyout = nil
      end
    end
    if buyout and buyout > 0 and not P.Owned(r) then
      local qty = U.Plain(r.quantity) or 1
      local unit = buyout / qty
      local earns = not l.value or l.value * qty > buyout
      if earns and unit <= l.cap and (qty <= want or buyout <= want * l.cap) then
        if not best or unit < best.unit then
          best = { auctionID = U.Plain(r.auctionID), qty = math.min(qty, want), stack = qty, total = buyout,
            unit = unit }
        end
      end
    end
  end
  return best
end

function Answered(o)
  local l = cur
  sent.tries = 0
  if o then
    offer, step = o, "ready"
    note = ("%dx %s for %s"):format(o.qty, LineName(l), U.Money(o.total))
  else
    l.skip = "gone"
    note = ("%s: nothing at or under %s"):format(LineName(l), U.Money(l.cap))
    step, cur, offer = "idle", nil, nil
  end
  Changed()
end

ns.On("COMMODITY_SEARCH_RESULTS_UPDATED", function(_, id)
  if step == "search" and cur and cur.id == id then
    Answered(CommodityOffer(cur))
  end
end)

ns.On("ITEM_SEARCH_RESULTS_UPDATED", function(_, key)
  if step == "search" and cur and type(key) == "table" and key.itemID == cur.id then
    local o = ItemOffer(cur, key)
    if not o and cur.variant then
      -- (not under this key: the pump tries the item's next key, then a browse)
      step, cur, offer, sent.tries = "idle", nil, nil, 0
      return
    end
    Answered(o)
  end
end)


-------------------------------------------------------------------------------
-- Buying
-------------------------------------------------------------------------------

local function Bought(qty, total)
  local l = cur
  if l then
    l.bought, l.spent = l.bought + qty, l.spent + total
    note = ("bought %dx %s for %s"):format(qty, LineName(l), U.Money(total))
  end
  step, cur, offer = "idle", nil, nil
  Changed()
  B.Pump()
end

local function Failed(why)
  local l = cur
  if l then
    l.fails = l.fails + 1
    if l.fails >= MAX_FAILS then
      l.skip = "failed"
    end
    note = ("%s: %s"):format(LineName(l), why or "the purchase failed")
  end
  step, cur, offer = "idle", nil, nil
  Changed()
  B.Pump()
end

-- One press: the next step of buying. Called from a click or key press only.
function B.Press()
  if step == "ready" and offer and cur then
    if offer.total > GetMoney() then
      note = "not enough gold"
      Changed()
      return
    end
    if offer.commodity then
      if pcall(AH.StartCommoditiesPurchase, cur.id, offer.qty) then
        step, sent.at = "quote", GetTime()
      end
    else
      if pcall(AH.PlaceBid, offer.auctionID, offer.total) then
        step, sent.at = "buying", GetTime()
      end
    end
    Changed()
  elseif step == "confirm" and offer and cur then
    -- (a quote about to run out may be gone by the time the press reaches the server: ask again)
    local okQ, left = pcall(AH.GetQuoteDurationRemaining)
    if okQ and type(left) == "number" and left < 2 then
      pcall(AH.CancelCommoditiesPurchase)
      note = ("%s: the quote ran out, asking again"):format(LineName(cur))
      step, offer = "idle", nil
      Changed()
      B.Pump()
      return
    end
    if offer.total > GetMoney() then
      note = "not enough gold"
      Changed()
      return
    end
    if pcall(AH.ConfirmCommoditiesPurchase, cur.id, offer.qty) then
      step, sent.at = "buying", GetTime()
      Changed()
    end
  end
end

ns.On("COMMODITY_PRICE_UPDATED", function(_, unit, total)
  if step ~= "quote" and step ~= "confirm" then
    return
  end
  unit, total = U.Plain(unit), U.Plain(total)
  -- (the quote's unit price is the average over the quantity: the total is checked against the cap too, and a
  -- deal's against what the quantity is worth)
  local bad = not (cur and offer and unit and total) or unit > cur.cap or total > offer.qty * cur.cap
    or total > GetMoney() or (cur.value and cur.value * offer.qty <= total)
  if bad then
    pcall(AH.CancelCommoditiesPurchase)
    note = cur and unit and ("%s went up to %s"):format(LineName(cur), U.Money(unit)) or nil
    step, offer = "idle", nil
    Changed()
    B.Pump()
    return
  end
  offer.total, offer.unit = total, unit
  step, sent.at = "confirm", GetTime()
  note = ("confirm %dx %s for %s"):format(offer.qty, LineName(cur), U.Money(total))
  Changed()
end)

ns.On("COMMODITY_PRICE_UNAVAILABLE", function()
  if step == "quote" then
    Failed("no price")
  end
end)

ns.On("COMMODITY_PURCHASE_SUCCEEDED", function()
  if step == "buying" and offer then
    Bought(offer.qty, offer.total)
  end
end)

ns.On("COMMODITY_PURCHASE_FAILED", function()
  if step == "buying" then
    Failed()
  end
end)

ns.On("AUCTION_HOUSE_PURCHASE_COMPLETED", function(_, auctionID)
  if step == "buying" and offer and offer.auctionID == U.Plain(auctionID) then
    Bought(offer.stack or offer.qty, offer.total)
  end
end)

ns.On("AUCTION_HOUSE_SHOW_ERROR", function()
  if step == "buying" then
    Failed()
  end
end)

ns.On("AUCTION_HOUSE_CLOSED", function()
  if step ~= "idle" then
    step, cur, offer = "idle", nil, nil
    Changed()
  end
end)

-------------------------------------------------------------------------------
-- The pump: searches by itself, times out waits
-------------------------------------------------------------------------------

pump = ns.Pump(0.25, function()
  if not (AuctionHouseFrame and AuctionHouseFrame:IsShown()) then
    return false
  end
  local now = GetTime()
  if step == "idle" then
    local l = Line()
    if not l then
      return false
    end
    Search(l)
  elseif step == "browse" and (ns.GearScan.HasKeys(cur) or now - sent.at > SEARCH_WAIT) then
    -- (a browse for a gear line came back, its keys read by GearScan: search them; or it never came)
    step, cur = "idle", nil
  elseif step == "search" and now - sent.at > SEARCH_WAIT then
    if sent.tries >= SEARCH_TRIES then
      cur.skip, sent.tries = "no answer", 0
      step, cur = "idle", nil
      Changed()
    else
      step = "idle"
    end
  elseif step == "buying" and now - sent.at > BUY_WAIT then
    Failed("no answer")
  elseif (step == "confirm" or step == "quote") and now - sent.at > QUOTE_WAIT then
    pcall(AH.CancelCommoditiesPurchase)
    step, offer = "idle", nil
    Changed()
  end
  return true
end)

function B.Pump()
  if Line() then
    pump.Start()
  end
end

ns.On("AUCTION_HOUSE_SHOW", function()
  B.Pump()
end)

-- The tooltip of the bar: each line's progress.
function B.Explain(tt)
  local spent, left = 0, 0
  for _, l in ipairs(lines) do
    local name = LineName(l)
    local state = l.skip and ("|cffff8080" .. l.skip .. "|r") or (l.bought >= l.need and "|cff40ff40done|r")
      or ("up to " .. U.Money(l.cap) .. " each")
    tt:AddDoubleLine(("%d/%d %s"):format(l.bought, l.need, name), state, 1, 1, 1, 1, 1, 1)
    spent = spent + l.spent
    if not l.skip then
      left = left + math.max(0, l.need - l.bought) * l.cap
    end
  end
  tt:AddLine(" ")
  tt:AddDoubleLine("Spent", U.Money(spent), 0.8, 0.8, 0.8, 1, 1, 1)
  tt:AddDoubleLine("The rest, at most", U.Money(left), 0.8, 0.8, 0.8, 1, 1, 1)
  tt:AddLine("Purchases arrive by mail.", 0.6, 0.6, 0.6)
end

-- (the key binding, CLICK ARLE_BuyNext:LeftButton, and its label are the host's: Bindings.xml, Secure.lua)
