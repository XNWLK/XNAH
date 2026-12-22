-- XNAH test scenes, part 65: scans and prices put right (after v0.23.2). Every scene title starts with "scans 65"
-- (node tools/test.js "scans 65"):
--   - realm.lastFull = the last full scan FINISHED AND SAVED, realm.scanNext = when the next may be tried: a refused scan
--     or one closed halfway never reads as a full scan;
--   - no realm number from the game: one realm, whatever name it gives;
--   - "Gold listed" = market value x units (one absurd listing does not count);
--   - the stack / unit switch needs 3 items that agree;
--   - a price that really moved over 4 times is taken after 3 days that agree, with enough listed;
--   - the game's list: all bonuses of one record together, once, also when the list comes in parts;
--   - a full scan answer with no auctions or far too few changes nothing;
--   - auctions without an item link are counted.

local G = 10000
local DAY = 86400

local function cloth(n)
	W.list(2589, 50, 20, n or 3, "Ann")
	W.list(2592, 80, 10, 2, "Bea")
	W.list(2770, 12, 20, 4, "Fay")
end
local function idle(X, secs) return W.waitFor(function() return X.scan.state == "idle" end, secs or 120) end
local function said(text)
	local n = 0
	for _, l in ipairs(W.chat) do if W.plain(l):find(text, 1, true) then n = n + 1 end end
	return n
end

T.scene("scans 65: a refused scan or one closed halfway is not a full scan", function()
	local X = W.start()
	W.makeMarket(5, 300)
	W.openAH()
	T.ok("a full scan", T.fullScan(X))
	local r = X.Realm()
	local saved = r.lastFull
	T.near("lastFull: when it was saved", saved, X.Now(), 3)
	T.ok("the next in up to 15 minutes, counted from the server's answer", X.FullScanLeft() > 800 and X.FullScanLeft() <= 900, X.FullScanLeft())
	T.near("scanNext says when", r.scanNext, X.Now() + X.FullScanLeft(), 1)
	-- refused
	W.advance(60)
	r.scanNext = X.Now()
	T.check("asked", X.FullScan(), true)
	W.advance(95)
	T.check("stopped", X.scan.state, "idle")
	T.check("refused: lastFull not touched", r.lastFull, saved)
	T.near("refused: again in 5 minutes", X.FullScanLeft(), 295, 5)
	T.check("said in chat, in plain words", said("no answer from the server"), 1)
	T.check("and that the prices stay", said("your prices stay as they were"), 1)
	T.check("refused by XNAH itself while waiting", X.FullScan(), false)
	-- closed halfway
	W.advance(20 * 60)
	T.check("ready again", X.FullScanReady(), true)
	T.check("asked again", X.FullScan(), true)
	W.advance(2.05)
	T.check("reading", X.scan.state, "reading")
	W.closeAH()
	W.advance(5)
	T.check("closed: lastFull not touched", r.lastFull, saved)
	T.ok("closed: the server gave one, so 15 minutes", X.FullScanLeft() > 850, X.FullScanLeft())
	T.check("closed: one scan in the list", #X.Scans("full"), 1)
	T.check("closed: said", said("the auction house was closed. Nothing of it was saved"), 1)
	-- finished: both set
	W.advance(16 * 60)
	W.openAH()
	T.ok("a full scan", T.fullScan(X))
	T.ok("lastFull moved on", r.lastFull > saved)
	-- the Stop button
	W.advance(16 * 60)
	X.FullScan()
	W.advance(2.05)
	X.ScanStop("stopped")
	T.check("Stop: said in plain words", said("full scan stopped: you pressed Stop"), 1)
	-- data saved by an older version: no scanNext
	r.scanNext, r.lastFull = nil, X.Now() - 600
	T.check("old data: 15 minutes after lastFull", X.FullScanLeft(), 300)
	r.lastFull = nil
	T.check("never scanned: now", X.FullScanLeft(), 0)
end)

T.scene("scans 65: no realm number from the game - one realm whatever name it gives", function()
	local X = W.start()
	W.realmID, W.realm = nil, ""
	X.db.realms, X.db.lastRealm = {}, nil
	-- a blank name first
	X = W.reload()
	T.check("blank name: a stand-in key", X.realmKey, "Realm ?")
	X.Record("2589", X.Now() - 3 * DAY, 50, 52, 80, 4, "Linen Cloth", 1)
	X.Realm().ledger = {sales = {{t = X.Now() - 3 * DAY, key = "2589", count = 1, money = 50}}, postsSince = 500}
	X.Realm().goldHist = {["Ann Lee"] = "a,5;c,7"}
	X.db.chars["Ann Lee"] = {realm = "Realm ?", money = 5, bags = {}, bank = {}, mail = {}, auctions = {}, bound = {}}
	-- then the first name
	W.realm = "Shard One"
	X = W.reload()
	T.check("the first name", X.realmKey, "Shard One")
	T.check("what was filed under none came along", X.Items()["2589"] and X.Items()["2589"].cur.min, 50)
	X.Record("2592", X.Now() - 2 * DAY, 80, 82, 80, 4, "Wool Cloth", 1)
	-- another name each login
	W.realm = "Shard Two"
	X = W.reload()
	T.check("another name: the first stays", X.realmKey, "Shard One")
	W.realm = ""
	X = W.reload()
	T.check("blank again: the first stays", X.realmKey, "Shard One")
	-- a user who has several already (saved by v0.23.2): the one scanned last takes the others in
	X.db.lastRealm = nil
	X.db.realms["Shard Two"] = {items = {["2770"] = {id = 2770, n = "Copper Ore", cur = {t = X.Now(), min = 12, mkt = 13, qty = 9, auc = 2}}},
		scans = {}, lastFull = X.Now() - 100,
		ledger = {sales = {{t = X.Now() - DAY, key = "2770", count = 2, money = 24}}, postsSince = 900},
		goldHist = {["Ann Lee"] = "b,6;c,9", ["Bob Stone"] = "c,1"}}
	X.db.chars["Bob Stone"] = {realm = "Shard Two", money = 7, bags = {}, bank = {}, mail = {}, auctions = {}, bound = {}}
	W.realm = "Shard Three"
	X = W.reload()
	T.check("the one with the newest full scan", X.realmKey, "Shard Two")
	T.check("one realm left", T.count(X.db.realms), 1)
	local r = X.Realm()
	T.check("the items of all", T.count(r.items), 3)
	T.check("the sales of all", #r.ledger.sales, 2)
	T.check("postings since: the earlier", r.ledger.postsSince, 500)
	T.check("gold of a character known on both: every day", r.goldHist["Ann Lee"], "a,5;b,6;c,9")
	T.check("gold of the other character", r.goldHist["Bob Stone"], "c,1")
	T.check("characters follow", X.db.chars["Ann Lee"].realm, "Shard Two")
	T.check("and the other", X.db.chars["Bob Stone"].realm, "Shard Two")
	-- a real number later wins
	W.realmID = 93
	X = W.reload()
	T.check("the number wins", X.realmKey, "Realm 93")
	T.check("still one realm", T.count(X.db.realms), 1)
	T.check("with everything", T.count(X.Items()), 3)
	T.check("remembered", X.db.lastRealm, "Realm 93")
	-- several realms wanted (the tick box off), no number: apart
	W.realmID, W.realm = nil, "Alpha"
	X.db.realms, X.db.lastRealm = {}, nil
	X.S().oneRealm = false
	X = W.reload()
	X.Record("2589", X.Now(), 50, 52, 80, 4, "Linen Cloth", 1)
	W.realm = "Beta"
	X = W.reload()
	T.check("off: each name its own", X.realmKey, "Beta")
	T.check("off: nothing there yet", X.Items()["2589"], nil)
	T.ok("off: the other kept", X.db.realms.Alpha and X.db.realms.Alpha.items["2589"])
end)

T.scene("scans 65: gold listed = market value x units, a new line without the old numbers", function()
	local X = W.start()
	W.list(2589, 50, 20, 10, "Ann")
	W.list(2589, 90000 * G / 20, 20, 1, "Troll")  -- a stack at 90,000 gold
	W.list(15210, 5 * G, 1, 1, "Cid")
	X.Realm().scans = {{t = X.Now() - 7 * DAY, kind = "full", items = 2, auctions = 12, gold = 248000000 * G, units = 200}}
	W.openAH()
	T.ok("full scan", T.fullScan(X))
	local scans = X.Scans("full")
	local sc = scans[#scans]
	T.check("market value x units", sc.value, 50 * 220 + 5 * G)
	T.check("the old sum is not written any more", sc.gold, nil)
	local size = X.TrendsSize(scans)
	T.check("the line starts with this scan", #size.value, 1)
	T.check("no change against the old number", size.change.value, nil)
	T.ok("the other lines go on", #size.auctions == 2 and size.change.auctions ~= nil)
	X.UI.Open("trends")
	W.advance(0.3)
	local p = X.UI.tabs.trends.panel
	W.click("Auction house size", p)
	W.advance(0.5)
	T.check("the tile", W.plain(p.pages.size.tiles[1].value:GetText()), W.plain(X.Money(sc.value, true)))
end)

T.scene("scans 65: the stack / unit switch needs three items that agree", function()
	local X = W.start()
	cloth()
	W.openAH()
	local r = X.Realm()
	local function check(list) X.unitCheck = {t = X.Now(), keys = list} end
	-- one item whose price moved between the scan and the search says "one"
	check({["2589"] = {a = 5, b = 100}, ["2592"] = {a = 8, b = 80}, ["2770"] = {a = 12, b = 240}, ["15210"] = {a = 3, b = 60}, ["4"] = {a = 1, b = 20}})
	X.CheckUnits("2589", 100)
	T.check("one item: nothing switched", r.unitMode, nil)
	X.CheckUnits("2592", 80)
	T.check("two items: nothing switched", r.unitMode, nil)
	T.check("nothing in chat", said("price check"), 0)
	X.CheckUnits("2770", 12)
	T.check("the third says stack: stack", r.unitMode, "stack")
	X.CheckUnits("15210", 60)
	X.CheckUnits("4", 20)
	T.check("four for one, one against: still stack", r.unitMode, "stack")
	T.check("the same item twice is one vote", #r.unitVotes, 5)
	-- three that agree, nothing against
	r.unitVotes, r.unitMode = nil, nil
	check({["2589"] = {a = 5, b = 100}, ["2592"] = {a = 4, b = 80}, ["2770"] = {a = 12, b = 240}})
	X.CheckUnits("2589", 100)
	X.CheckUnits("2592", 80)
	check({["2589"] = {a = 5, b = 100}, ["2770"] = {a = 12, b = 240}})
	X.CheckUnits("2589", 100)
	T.check("the same item again does not make three", r.unitMode, nil)
	X.CheckUnits("2770", 240)
	T.check("three items: price of one", r.unitMode, "unit")
	T.check("the text for this direction", said("the full scan gives the price of ONE item, not of the whole stack"), 1)
	T.check("never a wipe", said("/xnah forget"), 0)
	-- and back
	r.unitVotes = nil
	check({["2589"] = {a = 5, b = 100}, ["2592"] = {a = 4, b = 80}, ["2770"] = {a = 12, b = 240}})
	X.CheckUnits("2589", 5)
	T.check("back: one item is not enough", r.unitMode, "unit")
	X.CheckUnits("2592", 4)
	X.CheckUnits("2770", 12)
	T.check("back: three are", r.unitMode, "stack")
	T.check("the text for the other direction", said("the full scan gives the price of the whole STACK, not of one item"), 1)
end)

-- a price history by day: list = {{price, qty}, ...}, the last one today
local function history(X, key, list, scansADay)
	local t0 = X.Now() - (#list - 1) * DAY
	for i, p in ipairs(list) do
		for s = 1, scansADay or 1 do
			X.Record(key, t0 + (i - 1) * DAY - (scansADay or 1) * 600 + s * 600, p[1], p[1], p[2], 5, "Item " .. key, 1)
		end
	end
	return X.Items()[key]
end
local function flat(n, price, qty)
	local l = {}
	for i = 1, n do l[i] = {price, qty} end
	return l
end
local function add(l, ...) for _, p in ipairs({...}) do l[#l + 1] = p end return l end

T.scene("scans 65: a real new price is taken after three days that agree", function()
	local X = W.start()
	-- 20 days at 50, then 3 days at 250-300 (3 scans a day)
	local it = history(X, "2589", add(flat(20, 50, 1000), {250, 900}, {300, 800}, {280, 850}), 3)
	local st = X.Stats("2589")
	T.near("the usual price is the new one", X.Usual("2589"), 277, 25)
	T.near("7-day average", st.avg7, 277, 25)
	T.check("since when", st.since, X.Day() - 2)
	T.check("the price before", st.before, 50)
	T.check("no day thrown out as silly", st.dropped, 0)
	T.near("the price of a day before (crafting costs then)", X.DayPrice("2589", X.Day() - 10), 50, 1)
	T.near("and of a day since", X.DayPrice("2589", X.Day() - 1), 300, 25)
	local lo, hi = 0, 0
	for _, p in ipairs(X.History("2589", 0)) do if p[3] < 100 then lo = lo + 1 else hi = hi + 1 end end
	T.ok("the graph shows the old days", lo >= 13, lo)
	T.ok("and the new ones", hi >= 3, hi)
	-- two days are not enough
	history(X, "2592", add(flat(20, 50, 1000), {250, 900}, {300, 800}), 3)
	T.near("two days: the old price", X.Usual("2592"), 50, 1)
	-- a price that fell
	history(X, "2770", add(flat(20, 1000, 300), {150, 400}, {140, 500}, {160, 450}), 3)
	T.near("a real fall too", X.Usual("2770"), 150, 12)
	-- one seller with a few listings
	history(X, "15210", add(flat(20, 50, 1000), {250, 4}, {250, 4}, {250, 4}), 3)
	T.near("only 4 listed: not believed", X.Usual("15210"), 50, 1)
	history(X, "15248", add(flat(20, 50, 1000), {250, 60}, {250, 60}, {250, 60}), 3)
	T.near("60 where 1,000 are usual: not believed", X.Usual("15248"), 50, 1)
	-- days that do not agree with each other
	history(X, "6266", add(flat(20, 50, 1000), {210, 900}, {900, 900}, {230, 900}), 3)
	T.near("all over the place: not believed", X.Usual("6266"), 50, 1)
	-- one odd day afterwards does not turn it back
	history(X, "7912", add(flat(18, 50, 1000), {250, 900}, {300, 800}, {280, 850}, {620, 900}), 3)
	T.ok("a wilder day later: still the new price", X.Usual("7912") > 200, X.Usual("7912"))
	-- and when the price goes back, so does the usual price
	history(X, "4865", add(flat(18, 50, 1000), {250, 900}, {300, 800}, {280, 850}, {50, 900}), 3)
	T.near("back to the old price", X.Usual("4865"), 50, 3)
	history(X, "2771", add(flat(20, 50, 1000), {250, 900}, {300, 800}, {280, 850}), 3)
	X.Record("2771", X.Now() + 60, 55, 55, 900, 5)
	T.near("the last scan is back at the old price: the old price", X.Usual("2771"), 50, 1)
	-- the rules by themselves
	T.check("fewer than 3 days: nothing", X.PriceLevel({500, 500}, {99, 99}, 50), nil)
	local real = X.RealPrices({50, 50, 500, 510, 490, 50, 50, 900, 50}, {99, 99, 99, 99, 99, 99, 99, 99, 99}, 50)
	T.ok("a row in the middle is real on the graph", real[3] == 500 and real[5] == 500)
	T.check("one odd day is not", real[8], nil)
end)

T.scene("scans 65: the usual range and the tracked items table follow a real new price", function()
	local X = W.start()
	history(X, "2589", add(flat(20, 50, 1000), {250, 900}, {300, 800}, {280, 850}, {270, 850}), 3)
	local band = X.UsualBand("2589")
	local b = band[#band]
	T.ok("the range is the new price's", b[2] > 200 and b[3] < 320, b[2] .. " to " .. b[3])
	T.ok("the range of the days before stays", band[1][3] <= 51, band[1][3])
	-- 4 days, but only 4 listed: one seller's silly price
	history(X, "2592", add(flat(20, 50, 1000), {250, 4}, {250, 4}, {250, 4}, {250, 4}), 3)
	band = X.UsualBand("2592")
	T.ok("too few listed: the old range", band[#band][3] <= 51, band[#band][3])
	local from = X.Now() - 7 * DAY
	local r = X.TrendsTrackedRow("2589", 1, X.Items(), from)
	T.ok("tracked items: the change over the period is shown", r.period and r.period > 300, r.period)
	X.Record("2592", X.Now() + 60, 250, 250, 4, 1)
	T.check("tracked items: a silly price is still not", X.TrendsTrackedRow("2592", 1, X.Items(), from).period, nil)
end)

T.scene("scans 65: one full scan a day - the new price comes into the history, and into Trends", function()
	local X = W.start()
	local it = history(X, "2589", add(flat(20, 50, 1000), {250, 900}, {300, 800}, {280, 850}, {260, 850}, {270, 850}), 1)
	local pts = X.UnpackPoints(it.d)
	local new = 0
	for _, p in ipairs(pts) do if p[3] > 100 then new = new + 1 end end
	T.check("two scans held back, the third and every later one in", new, 3)
	T.near("the usual price follows", X.Usual("2589"), 270, 12)
	-- one odd scan is still left out
	X.Record("2589", X.Now() + 60, 9000, 9000, 850, 5)
	T.check("an odd scan stays out", #X.UnpackPoints(it.d), #pts)
	T.near("and changes nothing", X.Usual("2589"), 270, 12)
	X.Record("2589", X.Now() + 120, 270, 270, 850, 5)
	-- What changed: over 4 times up is a riser when the new price is real, not when it is one silly listing
	history(X, "2592", add(flat(23, 50, 1000), {50, 1000}), 1)
	X.Items()["2592"].cur = {t = X.Now(), min = 900, mkt = 900, qty = 1, auc = 1}
	X.statsCache[X.Items()["2592"]] = nil
	X.S().trendsSlow, X.S().trendsFilter, X.S().trendsTrashGreens = false, false, false
	local C = X.TrendsChangesRun(X.Now() - 7 * DAY, X.Now() + 120)
	local rise = {}
	for _, r in ipairs(C.risers) do rise[r.key] = r.change end
	T.ok("the real one is a riser", (rise["2589"] or 0) > 300, rise["2589"])
	T.check("one silly listing is not", rise["2592"], nil)
end)

local BRACERS = 96551
local function browseRow(suffix, min, qty)
	return {itemKey = {itemID = BRACERS, itemLevel = 0, itemSuffix = suffix, battlePetSpeciesID = 0}, minPrice = min,
		totalQuantity = qty, containsOwnerItem = false}
end
T.scene("scans 65: browsing gear with random bonuses - the lowest price, all units, once", function()
	local X = W.start()
	W.bonusLinks = true
	W.items[BRACERS] = {name = "Tearfall Bracers", quality = 2, sell = 100, stack = 1, class = 4, subType = "Cloth"}
	W.SUFFIXES[14340], W.SUFFIXES[14330], W.SUFFIXES[14331] = "of Shadow Wrath", "of the Bandit", "of the Bear"
	local key = tostring(BRACERS)
	W.openAH()
	local function dayPoint() local p = X.UnpackPoints(X.Items()[key].d) return p[#p] end
	-- the list, cheapest first: the dearest bonus came last and won
	W.browse = {browseRow(14330, 5 * G, 3), browseRow(14340, 50 * G, 2), browseRow(14331, 9 * G, 4)}
	W.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
	W.advance(0.1)
	local it = X.Items()[key]
	T.check("the lowest of all bonuses", it.cur.min, 5 * G)
	T.check("the units of all", it.cur.qty, 7)
	T.check("Shadow Wrath has its own", X.Items()[key .. ":14340"].cur.qty, 2)
	T.check("the base name", it.n, "Tearfall Bracers")
	-- the next part of the same answer
	local more = {browseRow(14332, 20 * G, 5), browseRow(14331, 9 * G, 4)} -- (one row again: not counted twice)
	for _, r in ipairs(more) do W.browse[#W.browse + 1] = r end
	W.fire("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", more)
	W.advance(0.1)
	T.check("part 2: the lowest stays", it.cur.min, 5 * G)
	T.check("part 2: 5 more, nothing twice", it.cur.qty, 12)
	T.check("the day counts it once", dayPoint()[5], 1)
	T.check("with all units", dayPoint()[4], 12)
	-- the same list again (a refresh): a new count, not added on top
	W.advance(61)
	W.browse = {browseRow(14330, 5 * G, 3), browseRow(14331, 9 * G, 4)}
	W.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
	W.advance(0.1)
	T.check("a new answer starts from nothing", it.cur.qty, 7)
	-- opening one bonus of it shows a part only
	W.advance(61)
	W.list(BRACERS, 9 * G, 1, 4, "Bram", 14331)
	W.env.C_AuctionHouse.SendSearchQuery(W.env.C_AuctionHouse.MakeItemKey(BRACERS, 0, 14331), {}, false)
	W.advance(1)
	T.check("one bonus opened: the lowest of all stays", it.cur.min, 5 * G)
	T.check("one bonus opened: the units of all stay", it.cur.qty, 7)
	W.ah = {}
	W.list(BRACERS, 4 * G, 1, 1, "Bram", 14331)
	W.env.C_AuctionHouse.SendSearchQuery(W.env.C_AuctionHouse.MakeItemKey(BRACERS, 0, 14331), {}, false)
	W.advance(1)
	T.check("a lower one goes in", it.cur.min, 4 * G)
	T.check("the units stay", it.cur.qty, 7)
	T.check("no errors", #W.errors, 0)
end)

T.scene("scans 65: a full scan answer with no auctions or far too few changes nothing", function()
	local X = W.start()
	W.makeMarket(7, 300)
	cloth()
	W.openAH()
	T.ok("a full scan", T.fullScan(X))
	local all, n0 = W.ah, #W.ah
	T.ok("more than 1,000 auctions", n0 > 1000, n0)
	local r = X.Realm()
	local saved, stamp = r.lastFull, X.Items()["2589"].cur.t
	local function answer(list)
		W.advance(16 * 60)
		W.ah = list
		X.FullScan()
		return idle(X, 60)
	end
	T.ok("no auctions: ends by itself", answer({}))
	T.check("said", said("the server's answer had no auctions in it. Nothing of it was saved"), 1)
	T.check("nothing marked sold out", X.Items()["2589"].cur.qty, 60)
	T.check("no price touched", X.Items()["2589"].cur.t, stamp)
	T.check("not a full scan", r.lastFull, saved)
	T.check("not in the list", #X.Scans("full"), 1)
	-- far fewer
	local few = {}
	for i = 1, math.floor(n0 / 5) do few[i] = all[i] end
	T.ok("far fewer: ends by itself", answer(few))
	T.check("far fewer: said", said("the server sent only " .. X.Num(#few) .. " auctions"), 1)
	T.check("far fewer: not in the list", #X.Scans("full"), 1)
	T.ok("a second time", answer(few))
	T.check("still nothing", #X.Scans("full"), 1)
	T.ok("a third time that agrees", answer(few))
	T.check("then it is believed", #X.Scans("full"), 2)
	T.check("and forgotten", r.scanOdd, nil)
	T.ok("the next small one", answer(few))
	T.check("is taken at once", #X.Scans("full"), 3)
	-- and a full one
	W.advance(16 * 60)
	W.ah = all
	T.ok("the full one again", T.fullScan(X))
	T.check("taken at once too", #X.Scans("full"), 4)
	-- the rest comes a little later: waited for
	W.advance(16 * 60)
	W.ah = {}
	X.FullScan()
	W.advance(3)
	T.check("waiting for the rest", X.scan.state, "waiting")
	W.ah, W.replica = all, all
	W.fire("REPLICATE_ITEM_LIST_UPDATE")
	T.ok("the rest is read", idle(X))
	T.check("a full scan", #X.Scans("full"), 5)
	-- a tiny auction house without earlier scans
	X = W.start()
	W.list(2589, 50, 20, 1, "Ann")
	W.openAH()
	T.ok("tiny: works", T.fullScan(X))
	T.check("tiny: saved", X.Items()["2589"].cur.qty, 20)
	W.advance(16 * 60)
	cloth(50)
	T.ok("tiny: grown", T.fullScan(X))
	W.advance(16 * 60)
	W.ah = {}
	W.list(2770, 12, 20, 1, "Fay")
	T.ok("tiny: shrunk", T.fullScan(X))
	T.check("tiny: any number is taken", #X.Scans("full"), 3)
	T.check("tiny: what is gone is sold out", X.Items()["2589"].cur.qty, 0)
end)

T.scene("scans 65: auctions without an item link are counted", function()
	local X = W.start()
	cloth()
	W.items[2592].uncached, W.items[2592].never = true, true -- the game never loads it: no link
	W.openAH()
	T.ok("full scan", T.fullScan(X))
	local sc = X.Scans("full")[1]
	T.check("two auctions without a link", sc.noLink, 2)
	T.check("quiet without debug", said("came without an item link"), 0)
	X.S().debug = true
	W.advance(16 * 60)
	T.ok("full scan", T.fullScan(X))
	T.check("said with debug on", said("2 of 9 auctions came without an item link"), 1)
	X.S().debug = false
end)
