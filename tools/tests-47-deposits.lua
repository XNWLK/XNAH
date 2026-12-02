-- XNAH test scenes, part 47: deposits (Ledger.lua). The deposit of each auction you put up is learned from the gold
-- drop that comes with AUCTION_HOUSE_AUCTION_CREATED (either order, one per auction, nothing else in between); an
-- expired or cancelled mail loses deposit x units / units posted; every profit number takes lost deposits off.
-- Run alone: node tools/test.js 47

local DAY, H = 86400, 3600
local function has(text, part) return type(text) == "string" and text:find(part, 1, true) ~= nil end
local function L(X) return X.Ledger() end
local SILK, RUNE, COPPER, SWORD = 4306, 14047, 2770, 15210
-- the stand-in's deposits (tools/world-auction.lua): vendor price x units x 5% / 20% / 60% (2 / 8 / 24 hours), at least 1s
local function dep(sell, qty, pct) return math.max(100, math.floor(sell * qty * pct)) end

-- the auction house open, some things in the bags
local function setup()
	local X = W.start()
	W.advance(5)
	W.putBag(0, 1, SILK, 20)
	W.putBag(0, 2, RUNE, 10)
	W.putBag(0, 3, SWORD, 1)
	W.putBag(0, 4, SWORD, 1)
	W.putBag(0, 5, SWORD, 1)
	W.putBag(0, 6, COPPER, 20)
	W.putBag(0, 7, COPPER, 20)
	W.putBag(0, 8, COPPER, 20)
	W.openAH()
	W.advance(1)
	return X
end
-- posts and waits until XNAH has the deposit and has seen the auction in your auctions list
local function post(bag, slot, qty, unit, duration)
	W.post(bag, slot, qty, unit, duration)
	W.advance(10)
end
local function postsOf(X, key)
	local out = {}
	for _, p in ipairs(L(X).posts or {}) do if p.k == key then out[#out + 1] = p end end
	return out
end
local function entry(list, key)
	for _, e in ipairs(list) do if e.key == key then return e end end
end
local function openGold(X, page)
	if not X.UI.Frame() or not X.UI.Frame():IsShown() then X.UI.Toggle() end
	X.UI.Open("gold")
	W.advance(1)
	local p = X.UI.tabs.gold.panel
	if page then
		W.click(page, p)
		W.advance(0.5)
	end
	return p
end

T.scene("47 deposits: noted from the gold drop that comes with the new auction", function()
	local X = setup()
	local money = W.money
	-- the game tells the auction first, the gold drop comes a moment later
	post(0, 1, 20, 300, 3)
	local silk = postsOf(X, tostring(SILK))
	T.check("silk: one posting", #silk, 1)
	T.check("silk: deposit for all 20", silk[1] and silk[1].d, dep(150, 20, 0.6))
	T.check("the gold really went", money - W.money, dep(150, 20, 0.6))
	T.ok("counting started", L(X).depSince ~= nil)
	T.check("nothing waiting for a posting", L(X).dep, nil)
	-- the gold drop first, then the auction (the other order), an 8 hour auction
	W.depositOrder = "money"
	post(0, 2, 10, 900, 2)
	local rune = postsOf(X, tostring(RUNE))
	T.check("runecloth: deposit (gold first, 8 hours)", rune[1] and rune[1].d, dep(400, 10, 0.2))
	-- three swords put up at once: three auctions, a deposit each, paired in order
	W.depositOrder = "event"
	post(0, 3, 3, 50000, 3)
	local swords = postsOf(X, tostring(SWORD))
	T.check("swords: three postings", #swords, 3)
	for i, p in ipairs(swords) do T.check("sword " .. i .. ": its own deposit", p.d, dep(1540, 1, 0.6)) end
	-- the list came before the gold (slow gold): the deposit waits in ledger.dep, then goes to the posting
	W.moneyLag = 2.5
	post(0, 6, 20, 40, 1)
	local copper = postsOf(X, tostring(COPPER))
	T.check("copper: deposit after a slow gold drop", copper[1] and copper[1].d, dep(5, 20, 0.05))
	W.moneyLag = 0.1
	-- a gold drop while the auction house is open and nothing was put up: nothing noted anywhere
	W.setMoney(W.money - 5000)
	W.advance(5)
	T.check("a gold drop alone: no deposit anywhere", L(X).dep, nil)
	T.check("no errors", #W.errors, 0)
end)

T.scene("47 deposits: unknown when anything else happens, never guessed", function()
	local X = setup()
	-- a purchase at the same moment: not known
	W.post(0, 1, 20, 300, 3)
	W.fire("COMMODITY_PURCHASE_SUCCEEDED")
	W.advance(10)
	local silk = postsOf(X, tostring(SILK))
	T.check("silk posted", #silk, 1)
	T.check("silk: with a purchase in between, no deposit", silk[1] and silk[1].d, nil)
	-- a second gold drop (something else) at the same moment: more drops than auctions, not known
	W.post(0, 2, 10, 900, 3)
	W.after(0.2, function() W.setMoney(W.money - 777) end)
	W.advance(10)
	local rune = postsOf(X, tostring(RUNE))
	T.check("runecloth: two gold drops for one auction, no deposit", rune[1] and rune[1].d, nil)
	-- the gold drop never came within 3 seconds: not known, and the late drop alone is not given to anything
	W.moneyLag = 6
	W.post(0, 6, 20, 40, 3)
	W.advance(15)
	local copper = postsOf(X, tostring(COPPER))
	T.check("copper: gold drop too late, no deposit", copper[1] and copper[1].d, nil)
	T.check("nothing kept waiting", L(X).dep, nil)
	-- unknown deposits lose nothing when they come back
	W.closeAH()
	W.advance(25 * H)
	W.addMail(W.mailExpired(SILK, 20))
	W.addMail(W.mailCancelled(RUNE, 10))
	W.openMail()
	W.advance(2)
	local e = entry(L(X).expired, tostring(SILK))
	T.ok("silk expired read", e ~= nil)
	T.check("silk: unknown deposit, nothing lost", e and e.lost, nil)
	T.check("runecloth: unknown deposit, nothing lost", (entry(L(X).cancelled, tostring(RUNE)) or {}).lost, nil)
	T.check("totals: nothing lost", X.LedgerTotals().lost, 0)
	T.check("no errors", #W.errors, 0)
end)

T.scene("47 deposits: expired, cancelled and partly sold lose the deposit, a sale does not", function()
	local X = setup()
	post(0, 1, 20, 300, 3)       -- silk: 5 sell, 15 expire
	post(0, 2, 10, 900, 3)       -- runecloth: cancelled
	post(0, 3, 3, 50000, 3)      -- swords: one sells, one expires, one cancelled
	local dSilk, dRune, dSword = dep(150, 20, 0.6), dep(400, 10, 0.6), dep(1540, 1, 0.6)
	W.closeAH()
	-- you bought 5 silk earlier (for a flip)
	local Lg = L(X)
	table.insert(Lg.buys, {t = X.Now() - 2 * H, key = tostring(SILK), name = "Silk Cloth", count = 5, money = 1000, char = "Xn Ascalon"})
	X.LedgerForget()
	W.advance(25 * H)
	W.addMail(W.mailSold(SILK, 1500, 5, "Ann Lee", 75, dep(150, 5, 0.6)))
	W.addMail(W.mailExpired(SILK, 15))
	W.addMail(W.mailCancelled(RUNE, 10))
	W.addMail(W.mailSold(SWORD, 50000, 1, "Bob Stone", 2500, dSword))
	W.addMail(W.mailExpired(SWORD, 1))
	W.addMail(W.mailCancelled(SWORD, 1))
	W.openMail()
	W.advance(2)
	local sale = entry(Lg.sales, tostring(SILK))
	T.check("a sale loses nothing", sale and sale.lost, nil)
	local e = entry(Lg.expired, tostring(SILK))
	T.check("silk: the 15 that came back lose 15/20 of the deposit", e and e.lost, X.Round(dSilk * 15 / 20))
	T.check("runecloth cancelled: the whole deposit", (entry(Lg.cancelled, tostring(RUNE)) or {}).lost, dRune)
	T.check("sword expired: its deposit", (entry(Lg.expired, tostring(SWORD)) or {}).lost, dSword)
	T.check("sword cancelled: its deposit", (entry(Lg.cancelled, tostring(SWORD)) or {}).lost, dSword)
	local lostAll = X.Round(dSilk * 15 / 20) + dRune + 2 * dSword
	-- per item
	local li = X.LedgerItem(tostring(SILK))
	T.check("silk: lost", li and li.lost, X.Round(dSilk * 15 / 20))
	T.check("silk: profit = sales after the cut - bought - lost", li and li.profit, (1500 - 75) - 1000 - X.Round(dSilk * 15 / 20))
	T.near("silk: profit each", li and li.profitEach, ((1500 - 75) - 1000 - X.Round(dSilk * 15 / 20)) / 5, 0.01)
	li = X.LedgerItem(tostring(RUNE))
	T.check("runecloth: never sold, profit = minus the deposit", li and li.profit, -dRune)
	li = X.LedgerItem(tostring(SWORD))
	T.check("swords: profit after two lost deposits", li and li.profit, (50000 - 2500) - 2 * dSword)
	-- totals, days, weeks, gold per hour, this week
	local tot = X.LedgerTotals()
	T.check("totals: lost", tot.lost, lostAll)
	T.check("totals: profit", tot.profit, tot.income - tot.spent - lostAll)
	local today = X.LedgerDays(1)[1]
	T.check("today: lost", today.lost, lostAll)
	T.check("today: profit", today.profit, today.income - today.spent - lostAll)
	local wk = X.LedgerWeeks(2)
	local wsum = wk[1].lost + wk[2].lost
	T.check("weeks: lost", wsum, lostAll)
	T.check("weeks: profit of this week", wk[2].profit, wk[2].income - wk[2].spent - wk[2].lost)
	local gph = X.GoldPerHour(nil)
	T.check("gold per AH hour: profit with deposits lost", gph.profit, X.LedgerTotals(gph.since).profit)
	T.ok("gold per AH hour: lower than without them", gph.profit < X.LedgerTotals(gph.since).income - X.LedgerTotals(gph.since).spent)
	X.GoldNumbersForget()
	local n = X.GoldNumbers()
	T.check("this week: lost", n.week.lost, lostAll)
	T.check("profit this week", n.profitWeek, n.week.income - n.week.spent - lostAll)
	-- flips stay a purchase and a sale
	local flip
	for _, f in ipairs(X.LedgerFlips()) do if f.key == tostring(SILK) then flip = f end end
	T.check("flip: units", flip and flip.units, 5)
	T.check("flip: profit without deposits", flip and flip.profit, (1500 - 75) - 1000)
	-- the pages
	local p = openGold(X, "Overview")
	local v = p.views.overview
	T.ok("overview: a Deposits lost line", has(W.screen(v), "Deposits lost"), W.screen(v))
	T.ok("overview: the amount (all)", has(W.screen(v), "-" .. W.plain(X.Money(lostAll, true))), W.screen(v))
	T.ok("tile profit this week: with deposits lost", has(W.plain(p.tiles[3].value:GetText()), W.plain(X.Money(math.abs(n.profitWeek), true))),
		p.tiles[3].value:GetText())
	p = openGold(X, "Your items")
	local g = p.views.results
	local col
	for i, c in ipairs(g.tbl.columns) do if c[1] == "Deposits lost" then col = i end end
	T.ok("your items: a Deposits lost column", col ~= nil)
	local silkRow
	for _, r in ipairs(g.tbl.items) do if r.key == tostring(SILK) then silkRow = r end end
	T.ok("your items: silk's deposits lost", col and silkRow and has(W.plain(g.tbl.columns[col].text(silkRow)),
		W.plain(X.Money(X.Round(dSilk * 15 / 20), true))))
	local tip = col and g.tbl.columns[col].tip
	if type(tip) == "function" then tip = tip() end
	T.ok("your items: the column says since when", has(tip, "since"), tip)
	T.ok("your items: the profit tip says deposits lost", has(g.tbl.columns[6].tip(), "deposits lost"))
	T.ok("your items: the line on top", has(W.screen(g), "deposits lost"), W.screen(g))
	p = openGold(X, "Recent")
	local rec = p.views.recent
	local recRow
	for _, r in ipairs(rec.tbl.items) do if r.what == "cancelled" and r.key == tostring(RUNE) then recRow = r end end
	T.ok("recent: the cancelled row shows the deposit lost", recRow and has(W.plain(rec.tbl.columns[5].text(recRow)),
		W.plain(X.Money(dRune, true))))
	X.UI.ShowItem(tostring(RUNE))
	W.advance(0.5)
	local panel = X.UI.tabs.items.panel
	T.ok("item page: Deposits lost", has(W.screen(panel), "Deposits lost"), W.screen(panel))
	T.ok("item page: Your profit", has(W.screen(panel), "Your profit"))
	-- the export
	local res = X.ExportRun("ledger", {days = 0})
	T.ok("export: a deposit lost row (expired)", has(res.text, "\tDeposit lost (expired)\tSilk Cloth\t15\t\t\t\t" ..
		X.ExportGold(-X.Round(dSilk * 15 / 20)) .. "\tXn Ascalon"), res.text)
	T.ok("export: a deposit lost row (cancelled)", has(res.text, "\tDeposit lost (cancelled)\tRunecloth\t10\t\t\t\t" ..
		X.ExportGold(-dRune) .. "\tXn Ascalon"), res.text)
	T.check("export: rows (2 sales, 1 buy, 4 lost deposits)", res.rows, 7)
	-- a reload keeps it all
	X = W.reload()
	W.advance(5)
	T.check("after a reload: lost on the entry", (entry(L(X).expired, tostring(SILK)) or {}).lost, X.Round(dSilk * 15 / 20))
	T.check("after a reload: totals", X.LedgerTotals().lost, lostAll)
	W.openMail()
	W.advance(2)
	T.check("read again: no double", X.LedgerTotals().lost, lostAll)
	T.check("no errors", #W.errors, 0)
end)

T.scene("47 deposits: units coming back in several stacks", function()
	local X = setup()
	post(0, 6, 60, 40, 3) -- 60 Copper Ore (stacks of 20) from three bag slots
	local d = dep(5, 60, 0.6)
	T.check("copper: deposit for 60", (postsOf(X, tostring(COPPER))[1] or {}).d, d)
	W.closeAH()
	W.advance(25 * H)
	W.addMail(W.mailBackInStacks(COPPER, 60, 20))
	W.openMail()
	W.advance(2)
	local e = entry(L(X).expired, tostring(COPPER))
	T.check("all 60 counted", e and e.count, 60)
	T.check("the whole deposit lost", e and e.lost, d)
	T.check("the posting used up", (postsOf(X, tostring(COPPER))[1] or {}).n, 0)
	X = W.reload()
	W.advance(5)
	W.openMail()
	W.advance(2)
	T.check("read again after a reload: once", #L(X).expired, 1)
end)

T.scene("47 deposits: old saved data and the deposits waiting for a posting", function()
	local X = W.start()
	W.advance(5)
	-- data from before this version: entries without lost, postings without a deposit
	local Lg = L(X)
	local now = X.Now()
	table.insert(Lg.sales, {t = now - 3 * DAY, key = "2589", name = "Linen Cloth", count = 10, money = 1000, cut = 50, char = "Xn Ascalon"})
	table.insert(Lg.expired, {t = now - 2 * DAY, key = "2589", name = "Linen Cloth", count = 10, char = "Xn Ascalon"})
	table.insert(Lg.cancelled, {t = now - DAY, key = "2589", name = "Linen Cloth", count = 5, char = "Xn Ascalon"})
	Lg.posts = {{t = now - DAY, k = "2589", q = 5, n = 5, c = "Xn Ascalon", id = 777, p = 100}}
	X.LedgerForget()
	X = W.reload()
	W.advance(5)
	local li = X.LedgerItem("2589")
	T.check("old data: nothing lost", li and li.lost, 0)
	T.check("old data: profit as before", li and li.profit, 950)
	T.check("old data: totals", X.LedgerTotals().profit, 950)
	local e = {t = now, key = "2589", count = 5, char = "Xn Ascalon"}
	X.LedgerMatchPosts("cancelled", e)
	T.check("a posting without a deposit: nothing lost", e.lost, nil)
	T.check("but its units are taken", L(X).posts[1].n, 0)
	local pg = openGold(X, "Your items")
	T.ok("your items with old data", pg.views.results:IsVisible())
	openGold(X, "Overview")
	-- a deposit learned before the posting is seen is saved, and goes when its auction is forgotten (2 days)
	L(X).created = L(X).created or {}
	L(X).created[4242] = X.Now()
	T.ok("noted", X.LedgerNoteDeposit(4242, 555))
	X = W.reload()
	W.advance(5)
	T.check("after a reload: waiting deposit kept", L(X).dep and L(X).dep["4242"], 555)
	X.LedgerSawAuctions({{id = 4242, key = "2589", qty = 5, secs = 86400, price = 100, active = true}})
	local p2
	for _, p in ipairs(L(X).posts) do if p.id == 4242 then p2 = p end end
	T.check("the posting gets it", p2 and p2.d, 555)
	T.check("and it no longer waits", L(X).dep and L(X).dep["4242"], nil)
	L(X).created[4343] = X.Now()
	X.LedgerNoteDeposit(4343, 66)
	W.advance(3 * DAY)
	X = W.reload()
	W.advance(5)
	T.check("forgotten with its auction", L(X).dep, nil)
	T.check("no errors", #W.errors, 0)
end)
