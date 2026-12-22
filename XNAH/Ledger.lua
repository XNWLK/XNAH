-- Sales and purchase ledger: learned from the auction house mails when you open your mailbox.
--   X.Realm().ledger = {sales = {...}, buys = {...}, expired = {...}, cancelled = {...}, seen = {[fingerprint] = t}}
--   an entry = {t (when it happened), key (item key, nil when the item is not known yet), name, count, money (the whole
--     sale or purchase price), cut (what the auction house kept), deposit, who (buyer or seller), char (your character),
--     pending = true (sold, the money is not in the mailbox yet), lost (expired / cancelled only: the deposit you lost on
--     those units, copper; only when XNAH noted the deposit of the posting they came from), own = true (sales and buys:
--     surely a mail of its own, though an equal one came within 5 seconds: markOwn)}
-- Sold auctions bring an invoice ("seller"); a sale whose money is still on its way first brings a "sale pending" one
-- ("seller_temp_invoice") - recorded once, and the real one an hour later only finishes it. Won auctions bring a
-- "buyer" invoice. Expired and cancelled auctions bring no invoice: their subject tells.
-- A mail is never counted twice: each one gets a fingerprint (kind, item, player, money, count, arrival time to 10
-- minutes; the arrival is worked out from the days the mail has left, 30 for auction mails) kept 35 days. The player's
-- name may come in a moment after the mail: a fingerprint without a name and one with it match each other (matchSeen).
-- Equal mails are told apart by their time only while XNAH has proof that the game's mail times are steady (matchSeen).
-- Only the headers and invoices are read (and the name / link / count of the first item of an expired or cancelled
-- mail, which does not open it): XNAH never takes, returns, deletes or opens a mail.
--
-- Your postings (for "time to sell"): every auction of yours XNAH sees in your auctions list (Inventory.lua reads it
-- when the game sends it) is noted once, by its auction ID:
--   ledger.posts = {{t (when it was put up, best guess), k (item key), q (how many), n (how many are not yet matched
--     with a sale / expired / cancelled mail), c (character), id (auction ID), p (its buyout as the game gives it),
--     late = true (XNAH saw it only later: t is the LATEST it can have been put up), d (the deposit paid for the whole
--     posting, copper; nil = not known)}}
--   ledger.created = {[auction ID] = t} auctions the game told were just put up (kept 2 days)
--   ledger.dep = {["auction ID"] = copper} deposits learned before the posting was seen in your auctions list (kept as
--     long as ledger.created keeps the auction); ledger.depSince = when XNAH first noted a deposit
--   ledger.postsSince = when XNAH first noted a posting (time to sell counts from then)
-- A sale, expired or cancelled mail takes its units from the postings of the same character and item, oldest first
-- (for a sale: those with the same price first). A sale then keeps tts (seconds from posting to the sale, on average
-- over its units), ttsN (units matched) and ttsLate = true when a posting time was only a "latest" guess. Postings fully
-- matched go after 2 days, the rest after 35 days (at most 1500 kept).
--
-- Deposits: the game takes the deposit from your gold when an auction is put up and gives it back with the money of a
-- sale; on an auction that expires or that you cancel it is lost. XNAH learns it read-only, from two game events: the
-- auction was created (AUCTION_HOUSE_AUCTION_CREATED, its auction ID) and your gold went down (PLAYER_MONEY, the drop
-- from the gold seen before). They come within moments of each other, in either order; they are gathered until 3
-- seconds pass with neither, then paired one to one in order (a post of several auctions: one of each per auction).
-- Anything else in that time makes the deposit unknown (never guessed): a purchase, a cancel, more or fewer gold drops
-- than auctions. An expired or cancelled mail's units then lose deposit x units / units posted (a stack that partly
-- sold loses only the rest: the sold part's deposit came back with the sale). Lost deposits are a cost in every profit
-- number (on the day of the mail); flips stay pairs of a purchase and a sale.
local ADDON, X = ...

local DAY = 86400
local KEEP_DAYS = 365      -- entries are kept this long
local SEEN_DAYS = 35       -- fingerprints are kept this long (auction mails last 30 days)
local MAIL_DAYS = 30       -- an auction house mail has this many days left when it arrives
local BUCKET = 600         -- arrival times are rounded to 10 minutes
local LISTS = {"sales", "buys", "expired", "cancelled"}
local POST_KEEP = 35 * DAY      -- postings not matched with a mail are kept this long
local POST_DONE_KEEP = 2 * DAY  -- postings fully matched are kept this long (to know their auction IDs)
local POSTS_MAX = 1500
local DURATIONS = {7200, 28800, 86400} -- the auction lengths the game offers (2, 8 and 24 hours)
local SLACK = 600               -- a mail may look up to 10 minutes older than its posting (arrival times are guesses)

local function ledger()
	local r = X.Realm()
	local L = r.ledger
	if not L then
		L = {}
		r.ledger = L
	end
	for _, name in ipairs(LISTS) do L[name] = L[name] or {} end
	L.seen = L.seen or {}
	return L
end
X.Ledger = ledger
-- the deposit lost on an expired or cancelled entry (0 when not known: older entries, deposits XNAH did not see)
local function lostOf(e) return type(e.lost) == "number" and e.lost or 0 end
X.LedgerLostOf = lostOf

-- [[ subjects of mails without an invoice ]] the game's text with %s turned into a capture
local function subjectPattern(fmt)
	if type(fmt) ~= "string" or fmt == "" then return nil end
	local p = fmt:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
	p = p:gsub("%%%%s", "(.+)")
	return "^" .. p .. "$"
end
local patterns
local function subjectKind(subject)
	if not patterns then
		patterns = {}
		local function add(kind, fmt)
			local p = subjectPattern(fmt)
			if p then patterns[#patterns + 1] = {kind, p} end
		end
		add("expired", AUCTION_EXPIRED_MAIL_SUBJECT)
		add("expired", "Auction expired: %s")
		add("cancelled", AUCTION_REMOVED_MAIL_SUBJECT)
		add("cancelled", "Auction canceled: %s")
		add("cancelled", "Auction cancelled: %s")
	end
	if type(subject) ~= "string" then return nil end
	for _, p in ipairs(patterns) do
		local name = subject:match(p[2])
		if name then return p[1], (name:gsub("%s*%(%d+%)$", "")) end
	end
	return nil
end
X.LedgerSubject = subjectKind

-- [[ item keys from names ]] a link when there is one; else a known item with exactly that name; else the game's cache
local nameCache = {}
local byName -- [lower case name] = key of the known items; made once per mailbox read when needed
local function keyFor(link, name)
	local key = link and X.KeyFromLink(link)
	if key then return key end
	if not name or name == "" then return nil end
	if nameCache[name] then return nameCache[name] end
	if not byName then
		byName = {}
		for k, it in pairs(X.Items()) do
			if it.n and it.n ~= "" then
				local ln = it.n:lower()
				if not byName[ln] or #k < #byName[ln] then byName[ln] = k end
			end
		end
	end
	key = byName[name:lower()]
	-- gear with a random bonus (a sale mail gives only the name): an "of ... Wrath" / "of ... Protection" bonus has its
	-- own record ("id:family"), every other bonus goes to the plain item, whose record has the base name
	local family = X.BonusOfName(name)
	local base = name:match("^(.+) of ")
	if not key and base then
		local k = byName[base:lower()]
		if k and X.IsGear(X.KeyID(k)) then key = tostring(X.KeyID(k)) end
	end
	if not key and C_Item and C_Item.GetItemInfo then
		local _, glink = X.Try(C_Item.GetItemInfo, name)
		key = glink and X.KeyFromLink(glink) or nil
	end
	if key and family then
		local id = X.KeyID(key)
		if X.IsGear(id) and X.BaseName(id) ~= name then key = id .. ":" .. family end
	end
	if key then nameCache[name] = key end
	return key
end
X.LedgerKeyFor = function(link, name) byName = nil local k = keyFor(link, name) byName = nil return k end

-- [[ the summary per item ]] worked out again only when the ledger changed
local index, indexDay, covered
local SPEED_DAYS = 30 -- soldPerDay looks at this many days
-- crafted items' cost per item (X.CraftedCost, CraftHistory.lua), kept per "key|sold|bought" until the ledger, the
-- recipes or the prices change (not for the prices of a few items: a browse, an item search), or 2 minutes pass
local crafted, craftedAt = {}, 0
local function invalidate() index = nil crafted = {} end
X.On("XNAH_RECIPES", function() crafted = {} end)
X.On("XNAH_PRICES", function(kind) if kind ~= "names" and kind ~= "few" then crafted = {} end end)
X.LedgerForget = invalidate -- work the per-item numbers out again on the next call (after entries were added by hand)
local function buildIndex()
	index = {}
	local L = ledger()
	local now = X.Now()
	indexDay = X.Day(now)
	local since = now - SPEED_DAYS * DAY
	-- the days the ledger covers out of the last 30 (from its oldest entry of any kind; at least one day)
	local first = now
	for _, name in ipairs(LISTS) do
		for _, e in ipairs(L[name]) do if e.t and e.t < first then first = e.t end end
	end
	covered = math.max(1, math.min(SPEED_DAYS, (now - first) / DAY))
	local function slot(e)
		local id = e.key or ("n:" .. (e.name or "?"):lower())
		local s = index[id]
		if not s then
			s = {key = e.key, name = e.name, sold = 0, soldValue = 0, bought = 0, boughtValue = 0, expired = 0, cancelled = 0,
				nSold = 0, nBought = 0, last = 0, sold30 = 0, ttsSum = 0, ttsN = 0, lateSum = 0, lateN = 0, lost = 0, days = {}}
			index[id] = s
		end
		if e.t and e.t > s.last then s.last = e.t end
		return s
	end
	for _, e in ipairs(L.sales) do
		local s = slot(e)
		s.sold = s.sold + (e.count or 1)
		local d = X.Day(e.t or 0) -- (units sold per day: the crafting cost of crafted items goes by the day of the sale)
		s.days[d] = (s.days[d] or 0) + (e.count or 1)
		s.soldValue = s.soldValue + (e.money or 0) - (e.cut or 0)
		s.nSold = s.nSold + 1
		if (e.t or 0) >= since then s.sold30 = s.sold30 + (e.count or 1) end
		-- time to sell: exact posting times and "at least" ones (posting seen only later) are kept apart
		if e.tts and (e.ttsN or 0) > 0 then
			if e.ttsLate then
				s.lateSum, s.lateN = s.lateSum + e.tts * e.ttsN, s.lateN + e.ttsN
			else
				s.ttsSum, s.ttsN = s.ttsSum + e.tts * e.ttsN, s.ttsN + e.ttsN
			end
		end
	end
	for _, e in ipairs(L.buys) do
		local s = slot(e)
		s.bought = s.bought + (e.count or 1)
		s.boughtValue = s.boughtValue + (e.money or 0)
		s.nBought = s.nBought + 1
	end
	for _, e in ipairs(L.expired) do local s = slot(e) s.expired, s.lost = s.expired + (e.count or 1), s.lost + lostOf(e) end
	for _, e in ipairs(L.cancelled) do local s = slot(e) s.cancelled, s.lost = s.cancelled + (e.count or 1), s.lost + lostOf(e) end
	crafted = {}
	return index
end

-- the crafting cost of the units sold that your own auction house buys do not cover (X.CraftedCost: only items a
-- recipe your characters know makes; setting craftProfit), cached
local function craftedOf(s)
	if not (s.key and s.sold > s.bought and X.CraftedCost and X.CraftProfitOn and X.CraftProfitOn()) then return nil end
	local now = GetTime()
	if now - craftedAt > 120 then crafted, craftedAt = {}, now end
	local ck = s.key .. "|" .. s.sold .. "|" .. s.bought
	local hit = crafted[ck]
	if hit == nil then
		hit = X.CraftedCost(s.key, s.days, s.sold, s.bought) or false
		crafted[ck] = hit
	end
	return hit or nil
end

-- the numbers worked out from the sums: averages, sell-through and profit
-- profit = what the sales brought (after the cut) minus what the sold units cost you, at your average buying price,
-- minus the deposits lost on expired or cancelled auctions of it. Units sold beyond those you bought: an item one of
-- your characters crafts (a recipe it knows makes it) costs its crafting cost (setting craftProfit, on by default;
-- out.craft = X.CraftedCost's answer); anything else (farmed, looted) costs nothing here. Per item only: the totals
-- (X.LedgerTotals, days, weeks, gold per hour) already count the materials you bought as spent.
local function finish(s)
	local out = {sold = s.sold, soldValue = s.soldValue, bought = s.bought, boughtValue = s.boughtValue,
		expired = s.expired, cancelled = s.cancelled, key = s.key, name = s.name, last = s.last, lost = s.lost or 0}
	local posted = s.sold + s.expired + s.cancelled
	out.sellThrough = posted > 0 and s.sold / posted or nil
	out.avgSell = s.sold > 0 and s.soldValue / s.sold or nil
	out.avgBuy = s.bought > 0 and s.boughtValue / s.bought or nil
	out.profit = s.soldValue - (out.avgBuy or 0) * math.min(s.sold, s.bought) - out.lost
	local craft = craftedOf(s)
	if craft and (craft.priced > 0 or craft.free > 0) then
		out.craft = craft
		out.profit = out.profit - craft.cost
	end
	-- units you sold a day over the last 30 days (or over the days since the ledger's first entry, when fewer)
	out.soldPerDay = (s.sold30 or 0) / (covered or SPEED_DAYS)
	out.posted = posted
	out.profitEach = s.sold > 0 and out.profit / s.sold or nil
	-- average time to sell: from exact posting times when there are any, else from the "at least" ones
	local tN, lN = s.ttsN or 0, s.lateN or 0
	if tN > 0 then
		out.timeToSell, out.ttsUnits = s.ttsSum / tN, tN
	elseif lN > 0 then
		out.timeToSell, out.ttsUnits, out.ttsAtLeast = s.lateSum / lN, lN, true
	end
	return out
end
local SUMS = {"sold", "soldValue", "bought", "boughtValue", "expired", "cancelled", "sold30", "ttsSum", "ttsN", "lateSum", "lateN",
	"lost"}

-- X.LedgerItem(key) -> {sold (units), soldValue (copper after the cut), bought, boughtValue, expired, cancelled,
-- sellThrough (0..1 or nil), avgSell, avgBuy, profit (deposits lost taken off), lost (deposits lost on expired /
-- cancelled auctions), craft (crafted units counted at their crafting cost: X.CraftedCost's answer, or nil),
-- soldPerDay (units you sold a day over the last 30 days, or over the days since the ledger's first
-- entry when it is younger; 0 when none sold lately), posted (sold + expired +
-- cancelled units), profitEach (profit / units sold), timeToSell (seconds from putting it up to the sale, average over
-- the units matched with a posting XNAH saw; nil when none), ttsUnits (those units), ttsAtLeast = true (every posting
-- was seen only later: the real time was at least this)} or nil when never traded
function X.LedgerItem(key)
	if not key then return nil end
	key = tostring(key)
	local idx = (index and indexDay == X.Day()) and index or buildIndex()
	local a = idx[key]
	-- entries saved by name only (the item was not known then)
	local name = X.ItemName(key)
	local b = name and idx["n:" .. name:lower()]
	if not a and not b then return nil end
	local s = {key = key, name = name, sold = 0, soldValue = 0, bought = 0, boughtValue = 0, expired = 0, cancelled = 0, last = 0, sold30 = 0,
		ttsSum = 0, ttsN = 0, lateSum = 0, lateN = 0, lost = 0, days = {}}
	for _, part in ipairs({a or false, b or false}) do
		if part then
			for _, f in ipairs(SUMS) do s[f] = s[f] + part[f] end
			for d, n in pairs(part.days or {}) do s.days[d] = (s.days[d] or 0) + n end
			if part.last > s.last then s.last = part.last end
		end
	end
	return finish(s)
end

-- every item traded: rows {key or nil, name, sold, soldValue, bought, boughtValue, expired, cancelled, sellThrough,
-- avgSell, avgBuy, profit, lost, soldPerDay, last, posted, profitEach, timeToSell, ttsUnits, ttsAtLeast} (see X.LedgerItem)
function X.LedgerByItem()
	local idx = (index and indexDay == X.Day()) and index or buildIndex()
	local out = {}
	for _, s in pairs(idx) do out[#out + 1] = finish(s) end
	table.sort(out, function(a, b) return a.last > b.last end)
	return out
end

-- the latest entries, newest first: rows {t, what ("sold" / "bought" / "expired" / "cancelled"), key, name, count,
-- money (after the cut for a sale), char, pending, lost (expired / cancelled: the deposit lost, when known)}
function X.LedgerRecent(limit)
	local L = ledger()
	local out = {}
	local function add(list, what)
		for _, e in ipairs(list) do
			local money = e.money
			if what == "sold" and money then money = money - (e.cut or 0) end
			out[#out + 1] = {t = e.t, what = what, key = e.key, name = e.name, count = e.count, money = money,
				who = e.who, char = e.char, pending = e.pending, lost = e.lost}
		end
	end
	add(L.sales, "sold")
	add(L.buys, "bought")
	add(L.expired, "expired")
	add(L.cancelled, "cancelled")
	table.sort(out, function(a, b) return (a.t or 0) > (b.t or 0) end)
	if limit then for i = #out, limit + 1, -1 do out[i] = nil end end
	return out
end

-- X.LedgerTotals(fromTime) -> {income (sales after the cut), spent, cut, lost (deposits lost on expired / cancelled
-- auctions), profit (income - spent - lost), sales, buys (numbers of mails)}; fromTime nil = everything kept
function X.LedgerTotals(from)
	local L = ledger()
	from = from or 0
	local r = {income = 0, spent = 0, cut = 0, lost = 0, profit = 0, sales = 0, buys = 0}
	for _, e in ipairs(L.sales) do
		if (e.t or 0) >= from then
			r.income = r.income + (e.money or 0) - (e.cut or 0)
			r.cut = r.cut + (e.cut or 0)
			r.sales = r.sales + 1
		end
	end
	for _, e in ipairs(L.buys) do
		if (e.t or 0) >= from then
			r.spent = r.spent + (e.money or 0)
			r.buys = r.buys + 1
		end
	end
	for _, kind in ipairs({"expired", "cancelled"}) do
		for _, e in ipairs(L[kind]) do
			if (e.t or 0) >= from then r.lost = r.lost + lostOf(e) end
		end
	end
	r.profit = r.income - r.spent - r.lost
	return r
end

-- X.LedgerDays(days) -> {{day, income, spent, lost (deposits lost), profit (income - spent - lost)}, ...} one per day,
-- oldest first, the last `days` days (today included)
function X.LedgerDays(days)
	days = days or 30
	local today = X.Day()
	local first = today - days + 1
	local out, byDay = {}, {}
	for d = first, today do
		local row = {day = d, income = 0, spent = 0, lost = 0, profit = 0}
		out[#out + 1] = row
		byDay[d] = row
	end
	local L = ledger()
	for _, e in ipairs(L.sales) do
		local row = byDay[X.Day(e.t or 0)]
		if row then row.income = row.income + (e.money or 0) - (e.cut or 0) end
	end
	for _, e in ipairs(L.buys) do
		local row = byDay[X.Day(e.t or 0)]
		if row then row.spent = row.spent + (e.money or 0) end
	end
	for _, kind in ipairs({"expired", "cancelled"}) do
		for _, e in ipairs(L[kind]) do
			local row = byDay[X.Day(e.t or 0)]
			if row then row.lost = row.lost + lostOf(e) end
		end
	end
	for _, row in ipairs(out) do row.profit = row.income - row.spent - row.lost end
	return out
end

-- [[ time at the auction house ]] X.Realm().ahTime = {[day number] = seconds the auction house window was open that
-- day}, X.Realm().ahTimeFirst = the first day counted. Counted from AUCTION_HOUSE_SHOW to AUCTION_HOUSE_CLOSED (or
-- logging out / reloading); one visit counts at most 6 hours (a window left open while away from the keyboard).
local AH_MAX = 6 * 3600
local ahSince -- when the auction house window opened (nil while it is closed)
local function ahAdd(from, to)
	if not from or not to or to <= from then return end
	if to - from > AH_MAX then from = to - AH_MAX end
	local r = X.Realm()
	r.ahTime = r.ahTime or {}
	local first = X.Day(from)
	if not r.ahTimeFirst or first < r.ahTimeFirst then r.ahTimeFirst = first end
	local t = from
	while t < to do
		local d = X.Day(t)
		local stop = math.min(to, (d + 1) * DAY)
		r.ahTime[d] = (r.ahTime[d] or 0) + (stop - t)
		t = stop
	end
end
local function ahClose()
	if ahSince then
		ahAdd(ahSince, X.Now())
		ahSince = nil
		X.Debounce("xnah-ahtime", 0.5, function() X.Fire("XNAH_LEDGER") end)
	end
end
X.On("AUCTION_HOUSE_SHOW", function()
	if not ahSince then ahSince = X.Now() end
end)
X.On("AUCTION_HOUSE_CLOSED", ahClose)
X.On("PLAYER_LOGOUT", ahClose)

-- seconds the auction house window was open from the day of `from` on (nil = every day counted), this visit included
function X.AHSeconds(from)
	local r = X.Realm()
	local fromDay = from and X.Day(from) or nil
	local s = 0
	for d, secs in pairs(r.ahTime or {}) do
		if not fromDay or d >= fromDay then s = s + secs end
	end
	if ahSince then s = s + math.min(AH_MAX, math.max(0, X.Now() - ahSince)) end
	return s
end

-- X.GoldPerHour(days) -> {perHour (copper an hour, nil under one minute counted), profit (sales after the cut minus
-- purchases and deposits lost), seconds (auction house time), since (time the numbers start)} over the last `days`
-- days (today included; nil = since XNAH started counting the time). Days before the counting started are left out of
-- both.
function X.GoldPerHour(days)
	local r = X.Realm()
	local today = X.Day()
	local first = r.ahTimeFirst or (ahSince and X.Day(ahSince)) or today
	local startDay = first
	if days then startDay = math.max(first, today - days + 1) end
	local since = startDay * DAY
	local seconds = X.AHSeconds(since)
	local profit = X.LedgerTotals(since).profit
	return {perHour = seconds >= 60 and profit / (seconds / 3600) or nil, profit = profit, seconds = seconds, since = since}
end

-- [[ profit per week ]] weeks start on Monday (server days)
local function weekOf(day) return math.floor((day + 3) / 7) end
X.LedgerWeekOf = weekOf
-- X.LedgerWeeks(n) -> {{start (day number of its Monday), income (sales after the cut), spent, lost (deposits lost),
-- profit (income - spent - lost), sales, buys, seconds (auction house time)}, ...} the last n weeks (this one included),
-- oldest first
function X.LedgerWeeks(n)
	n = n or 12
	local this = weekOf(X.Day())
	local out, byWeek = {}, {}
	for w = this - n + 1, this do
		local row = {week = w, start = w * 7 - 3, income = 0, spent = 0, lost = 0, profit = 0, sales = 0, buys = 0, seconds = 0}
		out[#out + 1] = row
		byWeek[w] = row
	end
	local L = ledger()
	for _, e in ipairs(L.sales) do
		local row = byWeek[weekOf(X.Day(e.t or 0))]
		if row then
			row.income = row.income + (e.money or 0) - (e.cut or 0)
			row.sales = row.sales + 1
		end
	end
	for _, e in ipairs(L.buys) do
		local row = byWeek[weekOf(X.Day(e.t or 0))]
		if row then
			row.spent = row.spent + (e.money or 0)
			row.buys = row.buys + 1
		end
	end
	for _, kind in ipairs({"expired", "cancelled"}) do
		for _, e in ipairs(L[kind]) do
			local row = byWeek[weekOf(X.Day(e.t or 0))]
			if row then row.lost = row.lost + lostOf(e) end
		end
	end
	for d, secs in pairs(X.Realm().ahTime or {}) do
		local row = byWeek[weekOf(d)]
		if row then row.seconds = row.seconds + secs end
	end
	if ahSince then
		local row = byWeek[this]
		row.seconds = row.seconds + math.min(AH_MAX, math.max(0, X.Now() - ahSince))
	end
	for _, row in ipairs(out) do row.profit = row.income - row.spent - row.lost end
	return out
end

-- [[ flips ]] items you bought and later sold. Per item the units sold are matched with the units bought before them,
-- oldest first; units sold that were never bought (farmed, crafted) are left out. Deposits lost are not taken off here
-- (a flip is a purchase and a sale; the sale gave its deposit back): they count in the other profit numbers.
-- X.LedgerFlips(from) -> rows {key, name, units, cost (paid for them), income (their sales after the cut), profit,
-- each (profit of one), buyEach, sellEach, pct (profit / cost), last (latest sale)}, the best profit of one first, the
-- worst last. from = only sales from then on count (nil = all kept)
function X.LedgerFlips(from)
	local L = ledger()
	local per = {}
	local function slot(e)
		local id = e.key or ("n:" .. (e.name or "?"):lower())
		local s = per[id]
		if not s then
			s = {key = e.key, name = e.name, list = {}}
			per[id] = s
		end
		return s
	end
	for _, e in ipairs(L.buys) do
		local c = e.count or 1
		if (e.money or 0) > 0 and c > 0 then table.insert(slot(e).list, {t = e.t or 0, buy = true, n = c, each = e.money / c}) end
	end
	for _, e in ipairs(L.sales) do
		local c = e.count or 1
		if e.money and c > 0 then
			table.insert(slot(e).list, {t = e.t or 0, buy = false, n = c, each = (e.money - (e.cut or 0)) / c})
		end
	end
	local out = {}
	for _, s in pairs(per) do
		local list = s.list
		table.sort(list, function(a, b)
			if a.t ~= b.t then return a.t < b.t end
			return a.buy and not b.buy
		end)
		local lots, head = {}, 1 -- units bought and not yet sold: {n, each}
		local units, cost, income, last = 0, 0, 0, nil
		for _, x in ipairs(list) do
			if x.buy then
				lots[#lots + 1] = {n = x.n, each = x.each}
			else
				local want = x.n
				while want > 0 and lots[head] do
					local lot = lots[head]
					local take = math.min(want, lot.n)
					if not from or x.t >= from then
						units = units + take
						cost = cost + take * lot.each
						income = income + take * x.each
						if not last or x.t > last then last = x.t end
					end
					lot.n = lot.n - take
					want = want - take
					if lot.n <= 0 then head = head + 1 end
				end
			end
		end
		if units > 0 then
			local profit = income - cost
			out[#out + 1] = {key = s.key, name = s.name, units = units, cost = cost, income = income, profit = profit,
				each = profit / units, buyEach = cost / units, sellEach = income / units, pct = cost > 0 and profit / cost or nil, last = last}
		end
	end
	table.sort(out, function(a, b)
		if a.each ~= b.each then return a.each > b.each end
		return (a.last or 0) > (b.last or 0)
	end)
	return out
end

-- is there anything in the ledger at all?
function X.LedgerEmpty()
	local L = ledger()
	return #L.sales == 0 and #L.buys == 0 and #L.expired == 0 and #L.cancelled == 0
end

-- [[ keeping it small ]] entries older than a year and fingerprints older than 35 days go
local function prune(now)
	local L = ledger()
	local limit = now - KEEP_DAYS * DAY
	for _, name in ipairs(LISTS) do
		local list, keep = L[name], {}
		for _, e in ipairs(list) do if (e.t or 0) >= limit then keep[#keep + 1] = e end end
		if #keep ~= #list then L[name] = keep end
	end
	local seenLimit = now - SEEN_DAYS * DAY
	for fp, t in pairs(L.seen) do if t < seenLimit then L.seen[fp] = nil end end
	-- postings: matched ones after 2 days (they can no longer be listed), the rest after 35 days, at most POSTS_MAX
	if L.posts then
		local keep = {}
		for _, p in ipairs(L.posts) do
			local t = p.t or 0
			if t >= now - POST_KEEP and ((p.n or 0) > 0 or t >= now - POST_DONE_KEEP) then keep[#keep + 1] = p end
		end
		while #keep > POSTS_MAX do table.remove(keep, 1) end
		if #keep ~= #L.posts then L.posts = keep end
	end
	if L.created then
		for id, t in pairs(L.created) do if t < now - POST_DONE_KEEP then L.created[id] = nil end end
	end
	-- deposits not yet given to a posting: kept as long as the auction is in ledger.created
	if L.dep then
		local any = false
		for id in pairs(L.dep) do
			if not (L.created and L.created[tonumber(id)]) then L.dep[id] = nil else any = true end
		end
		if not any then L.dep = nil end
	end
	-- auction house time: a year
	local r = X.Realm()
	if r.ahTime then
		local oldest = X.Day(limit)
		for d in pairs(r.ahTime) do if d < oldest then r.ahTime[d] = nil end end
		if r.ahTimeFirst and r.ahTimeFirst < oldest then r.ahTimeFirst = oldest end
	end
end

-- entries saved by name only get their item key once the item is known (a few per mailbox visit)
local function resolveNames()
	local L = ledger()
	local tries = 0
	for _, name in ipairs(LISTS) do
		for _, e in ipairs(L[name]) do
			if not e.key and e.name and tries < 20 then
				tries = tries + 1
				e.key = keyFor(nil, e.name)
			end
		end
	end
end

-- [[ your postings ]] (see the top of this file)
-- when an auction of `secs` seconds left was put up, seen now: t, late. Only a 24 hour auction can have more than 8
-- hours left, so that one is exact; with less left the shortest length that fits gives the LATEST time it can have been
-- put up (late = true). No seconds at all: now (late).
local function postTime(now, secs)
	if type(secs) ~= "number" then return now, true end
	secs = math.floor(secs)
	if secs > DURATIONS[2] and secs <= DURATIONS[3] then return now - (DURATIONS[3] - secs), nil end
	for _, d in ipairs(DURATIONS) do
		if secs <= d then return now - (d - secs), true end
	end
	return now, true
end
X.LedgerPostTime = postTime

-- your auctions as the game lists them (Inventory.lua): {{id, key, qty, secs, price, active}, ...}. Each auction ID
-- is noted once (sold ones are left out: their sale mail is on the way already and they may be older than XNAH).
function X.LedgerSawAuctions(list, now)
	if type(list) ~= "table" then return 0 end
	local L = ledger()
	now = now or X.Now()
	L.posts = L.posts or {}
	L.created = L.created or {}
	local have = {}
	for _, p in ipairs(L.posts) do if p.id then have[p.id] = true end end
	local char = X.CharKey and X.CharKey() or "?"
	local added = 0
	for _, a in ipairs(list) do
		if a.id and a.key and a.active and not have[a.id] then
			have[a.id] = true
			local t, late = postTime(now, a.secs)
			local made = L.created[a.id]
			if made and made <= now then t, late = made, nil end
			local q = (a.qty and a.qty > 0) and a.qty or 1
			-- its deposit, when XNAH learned it before the list came
			local d = L.dep and L.dep[tostring(a.id)]
			if d then L.dep[tostring(a.id)] = nil end
			L.posts[#L.posts + 1] = {t = t, k = a.key, q = q, n = q, c = char, id = a.id, p = a.price, late = late, d = d}
			added = added + 1
		end
	end
	if added > 0 and not L.postsSince then L.postsSince = now end
	return added
end

-- [[ deposits ]] (see the top of this file) read-only: two game events and GetMoney, nothing of the game's auction
-- house window is read or touched, nothing runs inside the game's own posting
local DEP_WAIT = 3 -- seconds without a new auction or gold drop that end a group
local lastMoney    -- your gold at the last PLAYER_MONEY (or login / opening the auction house)
local group = {ids = {}, drops = {}}
local function moneyNow()
	local m = GetMoney and X.Plain(X.Try(GetMoney))
	return type(m) == "number" and m or nil
end
-- the deposit of auction `id` (copper for the whole auction): on its posting, or kept until the posting is seen
function X.LedgerNoteDeposit(id, copper)
	if type(id) ~= "number" or type(copper) ~= "number" or copper < 0 then return false end
	local L = ledger()
	L.depSince = L.depSince or X.Now()
	for i = #(L.posts or {}), 1, -1 do
		if L.posts[i].id == id then L.posts[i].d = copper return true end
	end
	L.dep = L.dep or {}
	L.dep[tostring(id)] = copper
	return true
end
-- the group is over: one gold drop per new auction, in order, and nothing else in between -> those are their deposits
local function settleDeposits()
	local g = group
	group = {ids = {}, drops = {}}
	if #g.ids == 0 then return end
	if g.spoiled or #g.drops ~= #g.ids then
		X.Debug("deposit not known for " .. #g.ids .. " new auction" .. (#g.ids == 1 and "" or "s") .. " (" .. #g.drops ..
			" gold drops" .. (g.spoiled and (", " .. g.spoiled) or "") .. ")")
		return
	end
	for i, id in ipairs(g.ids) do X.LedgerNoteDeposit(id, g.drops[i]) end
	X.Debug("deposit noted: " .. table.concat(g.drops, ", ") .. " copper")
end
X.LedgerSettleDeposits = settleDeposits
local function depositWait() X.Debounce("xnah-deposit", DEP_WAIT, settleDeposits) end
X.On("PLAYER_MONEY", function()
	local m = moneyNow()
	if not m then return end
	if lastMoney and m < lastMoney and (X.ahOpen or #group.ids > 0) then
		group.drops[#group.drops + 1] = lastMoney - m
		depositWait()
	end
	lastMoney = m
end)
X.On("XNAH_LOGIN", function() lastMoney = moneyNow() end)
X.On("AUCTION_HOUSE_SHOW", function() lastMoney = moneyNow() or lastMoney end)
-- gold that goes for something else at the auction house: the deposits of that moment are not known
for _, ev in ipairs({"AUCTION_HOUSE_PURCHASE_COMPLETED", "ITEM_PURCHASED", "COMMODITY_PURCHASE_SUCCEEDED", "COMMODITY_PURCHASED",
	"BID_ADDED", "AUCTION_CANCELED"}) do
	X.On(ev, function()
		group.spoiled = ev
		depositWait()
	end)
end

-- the game says an auction was just put up: note when, and ask for your auctions a moment later (only while the
-- auction house is open and nothing else is being asked), so its posting time is exact; its deposit is the gold drop
-- that comes with it (above)
X.On("AUCTION_HOUSE_AUCTION_CREATED", function(id)
	id = X.Plain(id)
	if type(id) ~= "number" or not X.db then return end
	local L = ledger()
	L.created = L.created or {}
	if not L.created[id] then L.created[id] = X.Now() end
	group.ids[#group.ids + 1] = id
	depositWait()
	X.Debounce("xnah-ledger-owned", 2, function()
		if not (X.ahOpen and C_AuctionHouse and C_AuctionHouse.QueryOwnedAuctions) then return end
		if X.scan and X.scan.state ~= "idle" then return end
		if C_AuctionHouse.IsThrottledMessageSystemReady and not X.Try(C_AuctionHouse.IsThrottledMessageSystemReady) then return end
		X.Try(C_AuctionHouse.QueryOwnedAuctions, {})
	end)
end)

-- is `unit` (copper for one) the price of posting p? (the game's buyout may be for one or for the whole auction)
local function samePrice(p, unit)
	if not (unit and p.p and p.p > 0) then return false end
	local one, all = p.p, p.p / math.max(1, p.q or 1)
	return math.abs(unit - one) <= one * 0.01 + 1 or math.abs(unit - all) <= all * 0.01 + 1
end
-- a mail's units taken from the postings: same character and item, put up before the mail came; for a sale, postings of
-- the same price first; then the oldest first. A sale gets tts / ttsN / ttsLate. An expired or cancelled mail gets lost =
-- the deposit of its units (deposit x units / units posted, from postings whose deposit is known).
local function matchPosts(L, kind, e)
	if not (L.posts and e.key) then return nil end
	local want = e.count or 1
	local unit = (kind == "sale" and e.money and want > 0) and e.money / want or nil
	local cands = {}
	local id = X.KeyID(e.key)
	for _, p in ipairs(L.posts) do
		if (p.n or 0) > 0 and p.c == e.char and (p.t or 0) <= (e.t or 0) + SLACK and (p.k == e.key or X.KeyID(p.k) == id) then
			cands[#cands + 1] = {p = p, exact = p.k == e.key, price = samePrice(p, unit)}
		end
	end
	if #cands == 0 then return nil end
	table.sort(cands, function(a, b)
		if a.exact ~= b.exact then return a.exact end
		if a.price ~= b.price then return a.price end
		return (a.p.t or 0) < (b.p.t or 0)
	end)
	local units, secs, late, lost = 0, 0, false, 0
	local byPost = {} -- {{id, n}}: the auctions the units came from (their lots in your auctions list lose them)
	for _, c in ipairs(cands) do
		if want <= 0 then break end
		local p = c.p
		local take = math.min(want, p.n)
		if p.id and take > 0 then byPost[#byPost + 1] = {id = p.id, n = take} end
		if kind ~= "sale" and type(p.d) == "number" and p.d > 0 then lost = lost + p.d * take / math.max(1, p.q or 1) end
		p.n = p.n - take
		want = want - take
		units = units + take
		secs = secs + take * math.max(0, (e.t or 0) - (p.t or 0))
		if p.late then late = true end
	end
	if kind == "sale" and units > 0 then
		e.tts, e.ttsN, e.ttsLate = X.Round(secs / units), units, late or nil
	elseif kind ~= "sale" and lost > 0 then
		e.lost = X.Round(lost)
	end
	return byPost
end
X.LedgerMatchPosts = function(kind, e) return matchPosts(ledger(), kind, e) end
-- {[auction ID] = units of that posting not yet matched with a mail} (Inventory.lua: units gone before a list was read)
function X.LedgerPostsLeft()
	local out = {}
	for _, p in ipairs(ledger().posts or {}) do if p.id then out[p.id] = p.n or 0 end end
	return out
end

-- [[ reading the mailbox ]]
-- a buyer / seller name the game had not loaded yet ("") or no name at all
local function noName(w) return w == nil or w == "" end
-- a pending sale that this real invoice finishes: same item, count, price and buyer (a missing name matches any), from
-- up to 3 hours before
local function findSale(L, name, count, money, who, from, to, pending)
	for i = #L.sales, 1, -1 do
		local e = L.sales[i]
		if (e.pending == true) == pending and e.name == name and e.count == count and e.money == money
			and (e.who == who or noName(e.who) or noName(who)) and (e.t or 0) >= from and (e.t or 0) <= to then
			return e
		end
	end
	return nil
end

-- [[ fingerprints ]] L.seen["kind|item|player|money|count|bucket#n"] = arrival (n = the n-th mail exactly like it in
-- the mailbox: two equal sales at the same moment are two sales). A mail of this read is one seen before when a stored
-- fingerprint of the same kind, item, money, count and bucket (+- 1) is free for it: each fingerprint belongs to one
-- mail per read. The game may give a mail's player name only a moment after the mail (before v0.22.0 an invoice read
-- with "" and again with the name was stored twice), so a blank name fits every name, either way; the same name and
-- the nearest time are taken first. As many mails as possible get a fingerprint (a mail gives its own up when it can
-- take another one and that lets one more mail in): only a mail with none left for it is new. A fingerprint without a
-- name read now WITH one gets the name, and so does its entry.
-- Three things tell that a stored fingerprint is NOT this mail, though it looks the same (equal purchases, each
-- collected before the next came, were counted once before). Each is used only when it is certain; else the mail
-- counts as seen before (a mail too few is better than money counted twice):
--   1. its time: the mail came more than NEAR seconds after the fingerprint's mail, and it came since XNAH last looked
--      into this mailbox (or it would have been there then). Only while the times are known to be steady (below).
--   2. the fingerprint belongs to a mail of another of your characters (the entry says whose; both known by their ID).
--   3. a mailbox shows at most 50 mails: a mail that was hidden all along is not one of those shown before (deep, below)
--
-- [[ are the mail times steady? ]] A mail's arrival is worked out from the days it has left. Nobody says the game
-- counts those down exactly, so XNAH measures it (X.db.mailRead, this account): whenever a mail that waits in the mailbox is
-- read again - only one of its kind there, so it is surely the same one - its arrival must be the same within STEADY
-- seconds. near = visits where it was, GAP_NEAR seconds or more later; far = visits where it was, GAP_FAR seconds or more
-- after the visit before. The times count as steady after NEED_NEAR and NEED_FAR such visits. One clear drift (a mail that
-- never left the mailbox, or several mails at once and more of them than steady ones) starts the count over, needs
-- more visits from then on, and until then the wide rule looks one bucket further. (A single mail that is off after a
-- while may simply be another, equal mail: it proves nothing either way.)
--   X.db.mailRead = {near, far, bad (visits with a drift), max (the largest drift seen, seconds), at (last read),
--     chars = {[character ID] = {name, was = {[older name] = true}, at, ref (the read before, at least 5 s older),
--       u, k, ut, tk (only while mails are hidden, below)}}}
local NEAR = 30
local STEADY = 10
local GAP_NEAR, GAP_FAR = 45, 900
local NEED_NEAR, NEED_FAR = 3, 4
local REF_SLACK = 75 -- (the game asks its server for the mails at most once a minute: a read may show an older list)
local FINGERPRINT = "^([^|]+)|(.*)|([^|]*)|([^|]*)|([^|]*)|(%-?%d+)#(%d+)$"
local function seenIndex(L)
	local idx = {}
	for fp, t in pairs(L.seen) do
		local kind, name, who, money, count, b = fp:match(FINGERPRINT)
		if kind then
			local g = kind .. "|" .. name .. "|" .. money .. "|" .. count .. "|" .. b
			local list = idx[g]
			if not list then
				list = {}
				idx[g] = list
			end
			list[#list + 1] = {fp = fp, who = who, t = t, b = b}
		end
	end
	return idx
end
-- the stored fingerprints that look like mail m, at most `span` buckets away (1)
local function alike(idx, m, span)
	local out = {}
	span = span or 1
	for d = -span, span do
		for _, s in ipairs(idx[m.g .. "|" .. (m.b + d)] or {}) do
			if s.who == m.whoS or s.who == "" or m.whoS == "" then out[#out + 1] = s end
		end
	end
	return out
end
-- a fingerprint for mail m that no other mail has (bucket: another one than the mail's own)
local function freeFingerprint(L, m, bucket)
	local head, j = m.base .. "|" .. (bucket or m.b) .. "#", m.nth
	while L.seen[head .. j] do j = j + 1 end
	return head .. j
end
local KIND_LIST = {sale = "sales", pend = "sales", buy = "buys", expired = "expired", cancelled = "cancelled"}
-- The cleanup of doubled entries (X.LedgerDupes, WorthRules.lua) takes two equal entries, one with the player's name and
-- one without, at most 5 seconds apart, for one mail that an old version stored twice. Two real mails can look like that
-- too (one was taken before its name came): such an entry gets own = true, "a mail of its own".
local TWIN_SECS = 5
local function markOwn(list, e)
	for i = #list, 1, -1 do
		local o = list[i]
		if o ~= e and o.name == e.name and o.char == e.char and o.count == e.count and o.money == e.money
			and noName(o.who) ~= noName(e.who) and math.abs((o.t or 0) - (e.t or 0)) <= TWIN_SECS then
			e.own = true
			return
		end
	end
end
-- the entry of a mail read without its player's name gets the name too
local function nameEntry(L, m, t)
	local list = L[KIND_LIST[m.kind] or ""] or {}
	for i = #list, 1, -1 do
		local e = list[i]
		if e.t == t and e.name == m.name and e.money == m.money and noName(e.who) then
			e.who = m.who
			markOwn(list, e)
			return
		end
	end
end
-- opt (all optional) = {idx, span (buckets), steady, ref (rule 1), known = {[fp] = true} (rule 3, for mails with m.deep),
--   notMine(m, s) (rule 2)}
-- marks the mails seen before (m.seen, m.fp); returns nothing
local function matchSeen(L, mails, opt)
	if #mails == 0 then return end
	opt = opt or {}
	local idx = opt.idx or seenIndex(L)
	local order, owner = {}, {}
	for i, m in ipairs(mails) do
		local cand = {}
		for _, s in ipairs(alike(idx, m, opt.span)) do
			local another = (opt.steady and opt.ref and m.arrival - s.t > NEAR and m.arrival >= opt.ref - REF_SLACK)
				or (m.deep and opt.known and opt.known[s.fp]) or (opt.notMine and opt.notMine(m, s))
			if not another then cand[#cand + 1] = s end
		end
		table.sort(cand, function(a, b)
			if (a.who == m.whoS) ~= (b.who == m.whoS) then return a.who == m.whoS end
			local da, db = math.abs(m.arrival - a.t), math.abs(m.arrival - b.t)
			if da ~= db then return da < db end
			return a.fp < b.fp
		end)
		m.cand, m.same = cand, (cand[1] and cand[1].who == m.whoS) or false
		m.off = math.huge -- (how far the nearest one is)
		for _, s in ipairs(cand) do m.off = math.min(m.off, math.abs(m.arrival - s.t)) end
		order[i] = m
	end
	-- a mail once placed stays placed, so when one is left over it is the one that fits worst, and the new fingerprint and
	-- entry are the new mail's: first the mails with a fingerprint of the same name (a new mail without a name must not
	-- take the one of an older mail that has one), then the nearest in time; the mails that were hidden come last
	table.sort(order, function(a, b)
		if (a.deep or false) ~= (b.deep or false) then return not a.deep end
		if a.same ~= b.same then return a.same end
		if a.off ~= b.off then return a.off < b.off end
		return a.pos < b.pos
	end)
	-- a fingerprint for m: a free one, or one whose mail can take another
	local function place(m, tried)
		for _, s in ipairs(m.cand) do
			if not owner[s] then owner[s], m.got = m, s return true end
		end
		for _, s in ipairs(m.cand) do
			if not tried[s] then
				tried[s] = true
				if place(owner[s], tried) then owner[s], m.got = m, s return true end
			end
		end
		return false
	end
	for _, m in ipairs(order) do m.seen = place(m, {}) or nil end
	for _, m in ipairs(order) do
		local s = m.seen and m.got
		if s then
			m.fp = s.fp
			if s.who == "" and m.whoS ~= "" then
				L.seen[s.fp] = nil
				-- (it keeps its bucket: an equal mail may have named it, and its own mail must still find it)
				m.fp = freeFingerprint(L, m, s.b)
				L.seen[m.fp] = s.t
				nameEntry(L, m, s.t)
			end
		end
		m.cand, m.got, m.off, m.same = nil, nil, nil, nil
	end
end
X.LedgerMatchSeen = matchSeen -- (tests)

-- this mailbox visit: last = when a mailbox was read before it, first = {[group] = {a = arrival, t = read at}} (the
-- mails that are the only one of their kind), near / far / drift = already noted, deep = {t, n} (below)
local visit = {first = {}}
local function mailState()
	local R = X.db.mailRead
	if type(R) ~= "table" then
		R = {}
		X.db.mailRead = R
	end
	R.near, R.far, R.bad, R.chars = R.near or 0, R.far or 0, R.bad or 0, R.chars or {}
	return R
end
-- this character's part of it; known by the character's ID (a renamed character keeps it)
local function charState(R, char)
	local guid = UnitGUID and X.Plain(X.Try(UnitGUID, "player"))
	if type(guid) ~= "string" or guid == "" then guid = nil end
	local id = guid or ("name:" .. char)
	local C = R.chars[id]
	if not C then
		C = {name = char}
		R.chars[id] = C
	elseif C.name ~= char then
		C.was = C.was or {}
		if C.name then C.was[C.name] = true end
		C.name = char
	end
	return C, guid ~= nil
end
local function steady(R)
	local f = 1 + math.min(R.bad, 9)
	return not visit.drift and R.near >= NEED_NEAR * f and R.far >= NEED_FAR * f
end
-- rule 2: a function (mail, fingerprint) -> true when the fingerprint's mail went to another character
local function othersMail(L, R, C, sureID)
	if not sureID then return nil end
	local others, any = {}, false
	for id, c in pairs(R.chars) do
		if c ~= C and c.name and not id:find("^name:") then others[c.name] = true any = true end
	end
	others[C.name or "?"], others["?"] = nil, nil
	for old in pairs(C.was or {}) do others[old] = nil end
	if not (any and next(others)) then return nil end
	local byTime
	return function(m, s)
		if not byTime then
			byTime = {}
			for _, list in ipairs(LISTS) do
				for _, e in ipairs(L[list]) do
					local k = list .. "|" .. tostring(e.t) .. "|" .. tostring(e.name) .. "|" .. tostring(e.money or 0)
					if byTime[k] == nil then byTime[k] = true end
					if not others[e.char or "?"] then byTime[k] = false end -- (this character's, or not known whose)
				end
			end
		end
		return byTime[KIND_LIST[m.kind] .. "|" .. tostring(s.t) .. "|" .. m.name .. "|" .. tostring(m.money or 0)] == true
	end
end
-- are the times steady? (the top of this part) looks at the mails that are the only one of their kind
local function measure(R, idx, mails, now, notMine)
	local count, only = {}, {}
	for _, m in ipairs(mails) do
		count[m.g] = (count[m.g] or 0) + 1
		only[m.g] = m
	end
	for g in pairs(visit.first) do if count[g] ~= 1 then visit.first[g] = nil end end
	local good, off, sure, near, far, most = 0, 0, false, false, false, 0
	local function look(shift, gap, need, certain)
		if shift <= STEADY then
			good = good + 1
			if shift > (R.max or 0) then R.max = shift end
			return gap >= need
		end
		off = off + 1
		most = math.max(most, shift)
		if certain then sure = true end
		return false
	end
	for g, m in pairs(only) do
		if count[g] == 1 then
			local f = visit.first[g]
			if f then -- it never left the mailbox since
				if look(math.abs(m.arrival - f.a), now - f.t, GAP_NEAR, true) then near = true end
			else
				visit.first[g] = {a = m.arrival, t = now}
				local list = alike(idx, m)
				if #list == 1 and visit.last and not (notMine and notMine(m, list[1])) then
					if look(math.abs(m.arrival - list[1].t), now - visit.last, GAP_FAR, false) then far = true end
				end
			end
		end
	end
	if sure or (off >= 2 and off > good) then
		if not visit.drift then
			R.near, R.far, R.bad = 0, 0, R.bad + 1
			visit.drift = true
		end
		R.max = math.max(R.max or 0, most)
		X.Debug("ledger: mail times moved by " .. most .. " seconds: equal mails close together count once")
	elseif good >= off and not visit.drift then
		if near and not visit.near then R.near, visit.near = R.near + 1, true end
		if far and not visit.far then R.far, visit.far = R.far + 1, true end
	end
end
-- one line for /xnah debug
function X.LedgerMailTimes()
	local R = mailState()
	return "mail times: " .. (steady(R) and "steady, equal mails are told apart by their time" or
		"not proven steady yet, equal mails within about 20 minutes may count once") .. " (" .. R.near .. " visits near, " ..
		R.far .. " far, " .. R.bad .. " with a drift, at most " .. (R.max or 0) .. " s)"
end

-- [[ hidden mails ]] A mailbox shows at most 50 mails, the newest; the rest (hidden = all - shown) come up at the end of
-- the list as mails are taken. 60 equal sales with 50 shown: the 10 that come up look exactly like the ones taken. So,
-- only while mails are hidden, this character's state keeps u = how many of the hidden ones were never shown, k = the
-- fingerprints of all mails shown since, and tk = how often the game said that something was taken from a mail
-- (MAIL_SUCCESS). When fewer than u are hidden, (u - hidden) mails, but no more than tk, came up at the end of the list
-- and were never shown before: they cannot be one of k (m.deep, rule 3). Careful, a wrong guess would count money twice:
--   - they wait until nothing was taken and nothing changed for 2 seconds (the game's two numbers might not change in
--     the same moment), and a waiting one that is taken itself is let go;
--   - it starts over when a new mail came since the last read (new mails push shown ones out of sight, while the game
--     itself takes a "sale pending" mail away when the money comes: the numbers alone would not tell) and after a day.
local DEEP_WAIT, DEEP_KEEP = 2, DAY
local readMail
-- two mails that are the same to XNAH (either may stand for the other without a wrong count)
local function twins(a, b) return a and b and a.g == b.g and math.abs(a.arrival - b.arrival) <= STEADY end
-- are the last 2 x k mails of the list all alike (or the whole list)?
local function allAlike(byPos, n, k)
	local m = byPos[n]
	for i = n, math.max(1, n - 2 * k + 1), -1 do if not twins(m, byPos[i]) then return false end end
	return true
end
-- -> are mails waiting for the second check? (they are read as always; k stays as it is)
local function markDeep(C, mails, n, hidden, now, newest)
	if C.u and (now - (C.ut or 0) > DEEP_KEEP or newest > (C.ut or 0) - REF_SLACK) then
		C.u, C.k, C.ut, C.tk = nil, nil, nil, nil
	end
	if not C.u or n == 0 then visit.deep = nil return false end
	local tk = C.tk or 0
	-- (one that went out of sight without anything taken - it ran out, the game took it back - never comes up)
	C.u = math.min(C.u, hidden + tk)
	local up = math.min(n, C.u - hidden)
	if up <= 0 then visit.deep = nil return false end
	local w = visit.deep
	if not w or up < w.n then w = {t = now, n = 0, tk = 0, wait = {}} end
	local fresh, takes = up - w.n, tk - w.tk
	local byPos, ordered, before = {}, true, nil
	for _, m in ipairs(mails) do
		byPos[m.pos] = m
		if before and m.arrival > before.arrival + STEADY then ordered = false end
		before = m
	end
	-- the ones that waited already sit right before the ones that came up now; one that is not there was taken
	local wait, i = {}, n - fresh
	for j = #w.wait, 1, -1 do
		while i > 0 and not byPos[i] do i = i - 1 end
		if twins(w.wait[j], byPos[i]) then
			table.insert(wait, 1, byPos[i])
			i = i - 1
		end
	end
	-- the ones that came up now are the last of the list; after several takes one of them may be gone again, and the
	-- count would reach a mail that was shown before: then only when the end of the list is all alike
	if fresh > 0 and (takes <= 1 or allAlike(byPos, n, fresh)) then
		for p = n - fresh + 1, n do wait[#wait + 1] = byPos[p] end -- (nil: not an auction mail)
	end
	if fresh > 0 or takes > 0 then w.t = now end
	if now - w.t < DEEP_WAIT then
		w.n, w.tk, w.wait = up, tk, wait
		visit.deep = w
		X.Debounce("xnah-ledger-deep", DEEP_WAIT + 0.5, function() readMail() end)
		return true
	end
	visit.deep = nil
	-- (a list that is not newest first is not what XNAH thinks it is: then nothing is known)
	if ordered then for _, m in ipairs(wait) do m.deep = true end end
	C.u, C.tk = C.u - up, 0
	return false
end

-- [[ "Since you were last here" ]] what the mailbox brought that XNAH had not seen before: added up while the mails are
-- read, then told in one chat line a moment later (nothing when nothing is new). This session only: a mail is new
-- once (its fingerprint), so the line never repeats what an earlier line told. Setting awayLine (also the line at login).
X.Default("awayLine", true)
local news = {sold = 0, soldMoney = 0, expired = 0, bought = 0}
local function plural(n, one, many) return X.Num(n) .. " " .. (n == 1 and one or many) end
-- the line for a tally {sold, soldMoney, expired, bought}, or nil when there is nothing in it
function X.AwayMailText(t)
	local parts = {}
	if t.sold > 0 then parts[#parts + 1] = "sold " .. plural(t.sold, "item", "items") .. " for " .. X.Money(t.soldMoney, true) end
	if t.expired > 0 then parts[#parts + 1] = X.Num(t.expired) .. " came back unsold" end
	if t.bought > 0 then parts[#parts + 1] = "bought " .. X.Num(t.bought) end
	if #parts == 0 then return nil end
	return "Since you were last here: " .. table.concat(parts, ", ")
end
local function tellNews()
	local text = X.AwayMailText(news)
	news = {sold = 0, soldMoney = 0, expired = 0, bought = 0}
	if not text or not X.S().awayLine then return end
	X.Print(text)
	local c = X.db.chars and X.CharKey and X.db.chars[X.CharKey()]
	if c then c.awayTold = X.Now() end
end
local function addNews(kind, e)
	local n = e.count or 1
	if kind == "sale" then
		news.sold, news.soldMoney = news.sold + n, news.soldMoney + (e.money or 0) - (e.cut or 0)
	elseif kind == "expired" then
		news.expired = news.expired + n
	elseif kind == "buy" then
		news.bought = news.bought + n
	else
		return
	end
	X.Debounce("xnah-away-mail", 1.5, tellNews)
end

function readMail()
	if not (GetInboxNumItems and GetInboxHeaderInfo) then return end
	local n, all = X.Try(GetInboxNumItems)
	n = X.Plain(n) or 0
	local L = ledger()
	local now = X.Now()
	local char = X.CharKey and X.CharKey() or "?"
	local occurrences, added, fresh, mails = {}, 0, {}, {}
	local newest = 0 -- (when the newest mail of any kind came)
	byName = nil
	for i = 1, n do
		local _, _, _, subject, _, _, daysLeft = X.Try(GetInboxHeaderInfo, i)
		newest = math.max(newest, now - (MAIL_DAYS - (tonumber(X.Plain(daysLeft)) or MAIL_DAYS)) * DAY)
		local kind, name, who, money, count, cut, deposit, link, units
		local itype, iname, iplayer, bid, _, ideposit, consignment, _, _, _, icount
		if GetInboxInvoiceInfo then
			itype, iname, iplayer, bid, _, ideposit, consignment, _, _, _, icount = X.Try(GetInboxInvoiceInfo, i)
		end
		if itype == "seller" or itype == "seller_temp_invoice" then
			kind = itype == "seller" and "sale" or "pend"
			name, who, money, count, cut, deposit = iname, iplayer, bid, icount, consignment, ideposit
		elseif itype == "buyer" then
			kind = "buy"
			name, who, money, count = iname, iplayer, bid, icount
			link = GetInboxItemLink and X.Try(GetInboxItemLink, i, 1)
		else
			local sk, sname = subjectKind(X.Plain(subject))
			if sk then
				kind, name = sk, sname
				link = GetInboxItemLink and X.Try(GetInboxItemLink, i, 1)
				if GetInboxItem then
					local iname2, _, _, c = X.Try(GetInboxItem, i, 1)
					if iname2 and iname2 ~= "" then name = iname2 end
					count = c
					-- the units may come back in several stacks: all of them count (the fingerprint below keeps the first
					-- stack's count, as before, so a mail read by an older version is not counted again)
					local total = tonumber(c) or 0
					for a = 2, 16 do -- a mail holds at most 16 items
						local n2, _, _, c2 = X.Try(GetInboxItem, i, a)
						if n2 and n2 == iname2 and tonumber(c2) then total = total + c2 end
					end
					if total > (tonumber(c) or 0) then units = total end
				end
			end
		end
		if kind and name and name ~= "" then
			count = (count and count > 0) and count or 1
			-- whole seconds (daysLeft has a fraction of a day): a time with a fraction breaks date() of newer Lua
			local arrival = math.floor(now - (MAIL_DAYS - (tonumber(daysLeft) or MAIL_DAYS)) * DAY)
			if arrival > now then arrival = now end
			local b = math.floor(arrival / BUCKET + 0.5)
			local whoS = tostring(who or "")
			local base = kind .. "|" .. name .. "|" .. whoS .. "|" .. tostring(money or 0) .. "|" .. count
			-- the n-th mail exactly like this one in this mailbox (two equal sales at the same moment are two sales)
			local nth = (occurrences[base .. "|" .. b] or 0) + 1
			occurrences[base .. "|" .. b] = nth
			mails[#mails + 1] = {kind = kind, name = name, who = who, whoS = whoS, money = money, count = count, units = units,
				cut = cut, deposit = deposit, link = link, arrival = arrival, b = b, base = base, nth = nth,
				g = kind .. "|" .. name .. "|" .. tostring(money or 0) .. "|" .. count, pos = i}
		end
	end
	-- which of them were read before (the fingerprints, above)
	local R = mailState()
	local C, sureID = charState(R, char)
	-- (nothing at all in a mailbox that is not open: the game may just have let go of its list)
	local valid = n > 0 or visit.open
	local hidden = math.max(0, (tonumber(X.Plain(all)) or n) - n)
	local waiting = false
	if valid then
		-- when it was read before: at least 5 seconds ago (the first read of a visit may still show an old list)
		if not C.at or now - C.at >= 5 then C.ref, C.at = C.at, now end
		waiting = markDeep(C, mails, n, hidden, now, newest)
		visit.C = C
	end
	if #mails > 0 then
		local idx, notMine = seenIndex(L), othersMail(L, R, C, sureID)
		measure(R, idx, mails, now, notMine)
		-- (times that were seen to move: one bucket more, so that no mail loses its fingerprint)
		matchSeen(L, mails, {idx = idx, span = (R.bad > 0 and not steady(R)) and 2 or 1, steady = steady(R),
			ref = C.ref, known = C.k, notMine = notMine})
	end
	for _, m in ipairs(mails) do
		if not m.seen then
			local kind, name, who, money, count, units, cut, deposit, arrival = m.kind, m.name, m.who, m.money, m.count, m.units,
				m.cut, m.deposit, m.arrival
			do
				m.fp = freeFingerprint(L, m)
				L.seen[m.fp] = arrival
				local key = keyFor(m.link, name)
				local e = {t = arrival, key = key, name = name, count = units or count, money = money, who = who, char = char}
				if kind == "sale" then
					-- the real invoice of a sale recorded while its money was on the way: that one is finished
					local p = findSale(L, name, count, money, who, arrival - 3 * 3600, arrival + BUCKET * 2, true)
					if p then
						p.pending, p.cut, p.deposit = nil, cut, deposit
						if noName(p.who) and not noName(who) then
							p.who = who
							markOwn(L.sales, p)
						end
					else
						e.cut, e.deposit = cut, deposit
						markOwn(L.sales, e)
						table.insert(L.sales, e)
						fresh[#fresh + 1] = {"sale", e}
						addNews("sale", e)
					end
					added = added + 1
				elseif kind == "pend" then
					-- the real invoice was read first (both in the mailbox): nothing new
					if not findSale(L, name, count, money, who, arrival - BUCKET * 2, arrival + 3 * 3600, false) then
						e.cut, e.deposit, e.pending = cut, deposit, true
						markOwn(L.sales, e)
						table.insert(L.sales, e)
						fresh[#fresh + 1] = {"sale", e}
						addNews("sale", e)
						added = added + 1
					end
				elseif kind == "buy" then
					markOwn(L.buys, e)
					table.insert(L.buys, e)
					addNews("buy", e)
					added = added + 1
				elseif kind == "expired" or kind == "cancelled" then
					e.money = nil
					table.insert(L[kind], e)
					fresh[#fresh + 1] = {kind, e}
					addNews(kind, e)
					added = added + 1
				end
			end
		end
	end
	if valid then
		R.at = now
		if not C.u and hidden > 0 then C.u, C.k, C.tk = hidden, {}, 0 end
		if C.u then
			-- (not while mails wait for the second check: equal mails may have swapped fingerprints with them)
			if not waiting then for _, m in ipairs(mails) do if m.fp then C.k[m.fp] = true end end end
			C.ut = now
			if C.u <= 0 then C.u, C.k, C.ut, C.tk = nil, nil, nil, nil end
		end
	end
	-- the new sales, expired and cancelled mails take their units from your postings and from your auctions list (net
	-- worth: Inventory.lua / WorthRules.lua), in the order they happened
	if #fresh > 0 then
		table.sort(fresh, function(a, b) return (a[2].t or 0) < (b[2].t or 0) end)
		local c = X.db.chars and X.db.chars[char]
		local took = 0
		for _, f in ipairs(fresh) do
			local byPost = (L.posts and #L.posts > 0) and matchPosts(L, f[1], f[2]) or nil
			if c and f[2].key then took = took + X.AucTake(c, f[2].t, f[2].key, f[2].count or 1, byPost) end
		end
		if took > 0 and X.InventoryChanged then X.InventoryChanged() end
	end
	prune(now)
	resolveNames()
	byName = nil
	invalidate()
	if added > 0 then
		X.Debug("ledger: " .. added .. " new auction house mail" .. (added == 1 and "" or "s"))
		X.Fire("XNAH_LEDGER")
	end
end
X.LedgerReadMail = readMail

X.On("MAIL_SHOW", function()
	local R = X.db and mailState()
	local v = {first = {}, open = true, last = R and R.at}
	visit = v
	X.Debounce("xnah-ledger-mail", 0.5, readMail)
	-- once more after a while when the mailbox is still open: are the mail times steady? (the top of the fingerprints)
	X.After(GAP_NEAR + 5, function()
		if visit == v and v.open and not (MailFrame and MailFrame.IsShown and not MailFrame:IsShown()) then readMail() end
	end)
end)
-- something was taken from a mail (or a mail deleted / sent back)
X.On("MAIL_SUCCESS", function()
	local C = visit.C
	if C and C.u then C.tk = (C.tk or 0) + 1 end
end)
X.On("MAIL_CLOSED", function() visit.open = nil end)
X.On("MAIL_INBOX_UPDATE", function() X.Debounce("xnah-ledger-mail", 0.5, readMail) end)
X.On("XNAH_LOGIN", function()
	invalidate()
	nameCache = {}
	prune(X.Now())
end)

-- [[ your gold in numbers ]] (was the Home page's; feeds the "Your gold" view)
--   X.GoldNumbers() -> {gold (all characters of this realm), goldToday, goldWeek (changes; nil before XNAH has seen
--     the gold), goldDays (days the 7-day change covers), chars, today = {income (sales after the cut), units, sales
--     (mails), spent, bought, expired, cancelled, lost (deposits lost)}, week = the same for the last 7 days (today
--     included), profitWeek (income - spent - lost), top = {{key, name, income, units}, ...} (best sellers of the last 7 days, at most 5), best =
--     top[1], worth, worthWeek (net worth and its change over 7 days), lastFull, scanAge (seconds), scanLeft (seconds
--     until the server allows the next full scan), scanReady, scanning, ahOpen}
-- Gold of the day: XNAH notes each character's gold the first time it sees it on a day:
--   X.Realm().homeGold = {[day] = {[character] = copper}}  (15 days kept; day = your local calendar day)
-- "Today" = gold now minus that; "7 days" = gold now minus the oldest note of the last 7 days.
-- Kept cheap: the numbers are worked out again only after something changed (or a minute passed).
do
	local GOLD_KEEP_DAYS = 15
	local MAX_AGE = 60 -- seconds: the numbers are worked out again at least this often
	local TOP = 5

	-- the start of your local day (midnight where you are), and a number for it
	local function dayStart(t)
		t = t or X.Now()
		local tt = date("*t", math.floor(t))
		if type(tt) ~= "table" or not tt.hour then return t - t % DAY end
		return t - (tt.hour * 3600 + tt.min * 60 + tt.sec)
	end
	X.GoldDayStart = dayStart
	local function dayOf(t) return math.floor((dayStart(t) + DAY / 2) / DAY) end

	-- your characters of this realm (both factions): {[name] = record}
	local function realmChars()
		local rk = X.realmKey or X.RealmKey()
		local out = {}
		for k, c in pairs((X.db and X.db.chars) or {}) do
			if c.realm == rk then out[k] = c end
		end
		return out
	end
	local function goldBook()
		local r = X.Realm()
		r.homeGold = r.homeGold or {}
		return r.homeGold
	end
	-- notes each character's gold once a day (the first time it is seen that day)
	function X.RecordGold()
		if not X.db then return end
		local book = goldBook()
		local today = dayOf()
		local g = book[today]
		if not g then
			g = {}
			book[today] = g
		end
		for k, c in pairs(realmChars()) do
			if c.money and g[k] == nil then g[k] = c.money end
		end
		for d in pairs(book) do
			if d <= today - GOLD_KEEP_DAYS then book[d] = nil end
		end
	end

	local function newSums() return {income = 0, units = 0, sales = 0, spent = 0, bought = 0, expired = 0, cancelled = 0, lost = 0} end

	local function goldNumbers(n)
		local book = goldBook()
		local today = dayOf()
		if not book[today] then -- a new day while playing: it starts with the gold now
			X.RecordGold()
			book = goldBook()
		end
		local total, chars, dToday, dWeek, any, oldest = 0, 0, 0, 0, false, today
		for k, c in pairs(realmChars()) do
			if c.money then
				total = total + c.money
				chars = chars + 1
				local base = book[today] and book[today][k]
				if base then
					dToday = dToday + c.money - base
					any = true
				end
				for d = today - 6, today do
					local v = book[d] and book[d][k]
					if v then
						dWeek = dWeek + c.money - v
						if d < oldest then oldest = d end
						break
					end
				end
			end
		end
		n.gold, n.chars = total, chars
		n.goldToday = any and dToday or nil
		n.goldWeek = any and dWeek or nil
		n.goldDays = today - oldest + 1
	end

	local function ledgerNumbers(n, now)
		local today, week = newSums(), newSums()
		n.today, n.week = today, week
		n.top = {}
		local L = X.Ledger and X.Ledger()
		if not L then return end
		local t0 = dayStart(now)
		local w0 = t0 - 6 * DAY
		local by = {}
		for _, e in ipairs(L.sales or {}) do
			local t = e.t or 0
			if t >= w0 then
				local inc, units = (e.money or 0) - (e.cut or 0), e.count or 1
				week.income, week.units, week.sales = week.income + inc, week.units + units, week.sales + 1
				if t >= t0 then today.income, today.units, today.sales = today.income + inc, today.units + units, today.sales + 1 end
				local id = e.key or ("n:" .. tostring(e.name))
				local b = by[id]
				if not b then
					b = {key = e.key, name = e.name, income = 0, units = 0}
					by[id] = b
				end
				b.income, b.units = b.income + inc, b.units + units
			end
		end
		for _, e in ipairs(L.buys or {}) do
			local t = e.t or 0
			if t >= w0 then
				week.spent, week.bought = week.spent + (e.money or 0), week.bought + (e.count or 1)
				if t >= t0 then today.spent, today.bought = today.spent + (e.money or 0), today.bought + (e.count or 1) end
			end
		end
		for _, what in ipairs({"expired", "cancelled"}) do
			for _, e in ipairs(L[what] or {}) do
				local t = e.t or 0
				if t >= w0 then
					local lost = lostOf(e)
					week[what], week.lost = week[what] + (e.count or 1), week.lost + lost
					if t >= t0 then today[what], today.lost = today[what] + (e.count or 1), today.lost + lost end
				end
			end
		end
		local list = {}
		for _, b in pairs(by) do list[#list + 1] = b end
		table.sort(list, function(a, b)
			if a.income ~= b.income then return a.income > b.income end
			return tostring(a.key or a.name) < tostring(b.key or b.name)
		end)
		for i = 1, math.min(TOP, #list) do n.top[i] = list[i] end
		n.best = n.top[1]
	end

	local function worthNumbers(n, now)
		if not X.WorthHistory then return end
		local points = X.WorthHistory(nil, now - 8 * DAY)
		local last = points[#points]
		if not last then return end
		n.worth = last[2]
		for _, p in ipairs(points) do
			if p[1] >= now - 7.5 * DAY and p ~= last then
				n.worthWeek = last[2] - p[2]
				break
			end
		end
	end

	local numbers, numbersAt, numbersDirty = nil, 0, true
	function X.GoldNumbers()
		local now = X.Now()
		if not numbers or numbersDirty or now - numbersAt >= MAX_AGE then
			local n = {}
			goldNumbers(n)
			ledgerNumbers(n, now)
			worthNumbers(n, now)
			n.profitWeek = n.week.income - n.week.spent - n.week.lost
			numbers, numbersAt, numbersDirty = n, now, false
		end
		-- these change by the second: always now
		local n = numbers
		n.lastFull = X.Realm().lastFull
		n.scanAge = n.lastFull and math.max(0, now - n.lastFull) or nil
		n.scanLeft = X.FullScanLeft()
		n.scanReady = X.FullScanReady()
		n.scanning = X.scan.state ~= "idle"
		n.ahOpen = X.ahOpen == true
		return n
	end
	-- work the numbers out again on the next call (also for the tests)
	function X.GoldNumbersForget()
		numbersDirty = true
	end

	for _, e in ipairs({"XNAH_LEDGER", "XNAH_INVENTORY", "XNAH_PRICES"}) do
		X.On(e, X.GoldNumbersForget)
	end
	X.On("XNAH_INVENTORY", function() X.Debounce("xnah-gold-day", 2, X.RecordGold) end)
	-- before this session changes any gold: the notes of the day start from what was saved last time
	X.On("XNAH_LOGIN", function()
		X.RecordGold()
		numbersDirty = true
	end)
end
