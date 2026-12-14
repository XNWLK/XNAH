-- XNAH test scenes, part 62 (after v0.21.0, Xn: "my net worth keeps going up even though i spend money"): your auctions
-- in net worth (sold / expired / cancelled mails take them off, ended ones are not counted, old saved lists), the mail
-- fingerprint when the buyer's name comes in late, the cleanup of sales saved twice and of old net worth points, the
-- total of every account, and the sync tool applying the same rules (XNAH/WorthRules.lua).

local DAY = 86400
local ME = "Xn Ascalon"

-- a small market: Linen 1s (95c after the cut), Wool 30c, Runecloth 10s
local function market(X)
	W.list(2589, 100, 20, 5)
	W.list(2592, 30, 20, 5)
	W.list(14047, 1000, 20, 5)
	W.openAH()
	T.ok("full scan", T.fullScan(X))
	W.closeAH()
end
local function me(X) return X.db.chars[ME] end
local function aucValue(X)
	for _, c in ipairs(X.Chars()) do if c.key == ME then return c.auctions, c end end
	return nil
end
local function readFile(text)
	local env = {}
	assert(load(text, "=XNAHDB", "t", env))()
	return env.XNAHDB
end
local function rules()
	local R = {}
	assert(load(TOOL_SOURCES["WorthRules.lua"], "@WorthRules.lua"))("XNAH", R)
	return R
end
local function codec()
	local F = {}
	assert(load(TOOL_SOURCES["SaveFormat.lua"], "@SaveFormat.lua"))("XNAH", F)
	return F
end
local function count(list, field, value)
	local n = 0
	for _, e in ipairs(list or {}) do if e[field] == value then n = n + 1 end end
	return n
end

T.scene("62 worth: sold, expired and cancelled auctions leave net worth (no double count with the mail)", function()
	local X = W.start()
	W.setMoney(100000)
	W.advance(10)
	market(X)
	W.openAH()
	local linen = W.mine(2589, 100, 20)
	local wool = W.mine(2592, 30, 10)
	local rune = W.mine(14047, 1000, 5)
	W.ownedChanged()
	W.closeAH()
	local c = me(X)
	T.check("three auctions as lots", #(c.aucLots or {}), 3)
	T.check("auctions = the sum of the lots", c.auctions["2589"], 20)
	T.ok("each lot has its end", c.aucLots[1].e and c.aucLots[1].e > X.Now() + 80000)
	local v, row = aucValue(X)
	T.near("on the auction house: 20 Linen, 10 Wool, 5 Runecloth", v, 20 * 95 + 10 * 28.5 + 5 * 950)
	local before = row.worth
	-- Linen sells: the mail brings 19s, the auction goes
	W.advance(600)
	W.sellMine(linen.id)
	W.addMail(W.mailSold(2589, 2000, 20, "Ann Lee", 100))
	W.openMail()
	v, row = aucValue(X)
	T.near("sold: Linen off the auctions", v, 10 * 28.5 + 5 * 950)
	T.near("sold: the gold in the mail", row.mail, 1900)
	T.near("sold: worth = before - the Linen + its money (not both)", row.worth, before - 1900 + 1900)
	T.check("owned Linen: none on the auction house", select(2, X.Owned(2589)).auctions, 0)
	-- the money taken: gold up, mail empty, still once
	W.takeMail(W.mail[1])
	W.setMoney(101900)
	W.advance(3)
	v, row = aucValue(X)
	T.near("money taken: counted once", row.worth, before)
	W.closeMail()
	-- Wool expires: it comes back in the mail (counted there), not on the auction house as well
	W.advance(600)
	for i, a in ipairs(W.owned) do if a == wool then table.remove(W.owned, i) break end end
	W.addMail(W.mailExpired(2592, 10))
	W.openMail()
	v, row = aucValue(X)
	T.near("expired: Wool off the auctions", v, 5 * 950)
	T.near("expired: Wool in the mail", row.mail, 285)
	T.check("expired: the ledger has it", #X.Ledger().expired, 1)
	-- Runecloth is cancelled
	W.closeMail()
	W.advance(600)
	for i, a in ipairs(W.owned) do if a == rune then table.remove(W.owned, i) break end end
	W.addMail(W.mailCancelled(14047, 5))
	W.openMail()
	v, row = aucValue(X)
	T.near("cancelled: nothing left on the auction house", v, 0)
	T.near("cancelled: Runecloth in the mail", row.mail, 285 + 4750)
	T.near("worth the same all along (only places changed)", row.worth, before)
	T.check("no lots left", #me(X).aucLots, 0)
	W.closeMail()
	-- without postings (pruned, or never seen): the mail takes them off by item key, only when it came after the list
	W.advance(600)
	W.openAH()
	W.mine(2589, 100, 30)
	W.ownedChanged()
	W.closeAH()
	X.Ledger().posts = {}
	W.advance(600)
	W.addMail(W.mailSold(2589, 1000, 10, "Bob Stone", 50))
	W.openMail()
	T.check("by item key: 20 of 30 left", me(X).auctions["2589"], 20)
	W.closeMail()
	-- a mail older than the list read takes nothing (the list was read after that sale)
	X.AucTake(me(X), me(X).aucAt - 60, "2589", 5)
	T.check("an older mail: nothing taken", me(X).auctions["2589"], 20)
end)

T.scene("62 worth: ended auctions not counted; units gone before the list was read", function()
	local X = W.start()
	W.setMoney(100000)
	W.advance(10)
	market(X)
	W.openAH()
	local a = W.mine(2589, 100, 20)
	a.seconds = 3600
	W.mine(2592, 30, 10)
	W.ownedChanged()
	W.closeAH()
	T.near("both running", aucValue(X), 20 * 95 + 285)
	W.advance(3601)
	T.near("the hour is over: Linen no longer counted", aucValue(X), 285)
	T.check("owned Linen: no auction", select(2, X.Owned(2589)).auctions, 0)
	T.check("the list itself still has it (until its mail)", me(X).auctions["2589"], 20)
	-- a commodity auction partly sold BEFORE the list is read again: the list says 15, the posting still waits for 20
	W.advance(10)
	W.openAH()
	local b = W.mine(14047, 1000, 20)
	W.ownedChanged()
	b.count = 15
	W.ownedChanged()
	W.closeAH()
	local lot
	for _, l in ipairs(me(X).aucLots) do if l.k == "14047" then lot = l end end
	T.check("15 still up", lot and lot.q, 15)
	T.check("5 gone before the read", lot and lot.s, 5)
	-- the mail of those 5 takes them from the 5 already gone, not from the 15 still up
	W.advance(60)
	W.addMail(W.mailSold(14047, 5000, 5, "Ann Lee", 250))
	W.openMail()
	T.check("still 15 up", me(X).auctions["14047"], 15)
	T.check("nothing gone left", lot.s, 0)
	W.advance(60)
	W.addMail(W.mailSold(14047, 15000, 15, "Ann Lee", 750))
	W.fire("MAIL_INBOX_UPDATE")
	W.advance(3)
	T.check("all sold: nothing up", me(X).auctions["14047"], nil)
	W.closeMail()
end)

T.scene("62 worth: old saved auctions without an end time", function()
	local X = W.start()
	W.setMoney(100000)
	W.advance(10)
	market(X)
	local c = me(X)
	local now = X.Now()
	-- as an older version saved it: only the counts, read 3 hours ago, no end per auction
	c.aucLots, c.aucEnds = nil, nil
	c.auctions, c.aucAt = {["2589"] = 20, ["2592"] = 10}, now - 3 * 3600
	T.near("old list: counted (read + 48 h is the latest end)", aucValue(X), 20 * 95 + 285)
	-- a sale mail after the read is in the ledger already (read by the older version)
	table.insert(X.Ledger().sales, {t = now - 3600, key = "2589", name = "Linen Cloth", count = 5, money = 500, who = "Ann Lee", char = ME})
	-- and one before the read (the list did not have it any more)
	table.insert(X.Ledger().sales, {t = now - 4 * 3600, key = "2592", name = "Wool Cloth", count = 3, money = 90, who = "Bob", char = ME})
	local rep = X.WorthSalesClean(X.db, now, true)
	T.check("made lots", #c.aucLots, 2)
	T.check("the later sale taken off", c.auctions["2589"], 15)
	T.check("the earlier one not", c.auctions["2592"], 10)
	T.check("units taken off, told", rep.lotUnits, 5)
	T.check("their end: read + 48 h", c.aucLots[1].e, now - 3 * 3600 + 48 * 3600)
	W.advance(45 * 3600 + 10)
	T.near("48 h after the read: not counted", aucValue(X), 0)
	-- with end times kept (aucEnds): the latest of them
	local R = rules()
	local o = {auctions = {["2589"] = 4}, aucAt = 1000, aucEnds = {5000, 9000}}
	T.check("old list with end times: the latest", R.AucLots(o)[1].e, 9000)
	T.check("not stored by reading", o.aucLots, nil)
	T.check("live before the end", R.AucLive(o, 8999)["2589"], 4)
	T.check("not after", R.AucLive(o, 9000)["2589"], nil)
end)

T.scene("62 ledger: the buyer's name loading late is one sale, either order", function()
	local X = W.start()
	W.advance(10)
	local L = X.Ledger()
	-- read first without the name, then with it
	local m = W.addMail(W.mailSold(3576, 1784600, 210, "", 89230))
	W.openMail()
	T.check("read without the name: one sale", #L.sales, 1)
	m.invoice.player = "Kenson Kang"
	W.fire("MAIL_INBOX_UPDATE")
	W.advance(3)
	T.check("read again with the name: still one", #L.sales, 1)
	local named, blank = 0, 0
	for fp in pairs(L.seen) do
		if fp:find("|Kenson Kang|", 1, true) then named = named + 1 end
		if fp:find("^sale|Tin Bar||") then blank = blank + 1 end
	end
	T.check("the fingerprint got the name", named, 1)
	T.check("no fingerprint without it left", blank, 0)
	-- the name gone again (another read before it loads): still one
	m.invoice.player = ""
	W.fire("MAIL_INBOX_UPDATE")
	W.advance(3)
	T.check("read without the name again: still one", #L.sales, 1)
	W.closeMail()
	-- the other order: named first, then without
	W.mail = {}
	W.advance(3600)
	local m2 = W.addMail(W.mailSold(2589, 1000, 20, "Ann Lee", 50))
	W.openMail()
	m2.invoice.player = ""
	W.fire("MAIL_INBOX_UPDATE")
	W.advance(3)
	T.check("named then without: one sale", count(L.sales, "name", "Linen Cloth"), 1)
	W.closeMail()
	-- two real look-alike sales (two auctions of 210 sold to two buyers at once), one name not loaded yet
	W.mail = {}
	W.advance(3600)
	local a = W.addMail(W.mailSold(2592, 6000, 200, "Bob Stone", 300))
	local b = W.addMail(W.mailSold(2592, 6000, 200, "", 300))
	W.openMail()
	T.check("two look-alike sales: two", count(L.sales, "name", "Wool Cloth"), 2)
	b.invoice.player = "Cid Moss"
	W.fire("MAIL_INBOX_UPDATE")
	W.advance(3)
	T.check("the second name loads: still two", count(L.sales, "name", "Wool Cloth"), 2)
	W.closeMail()
	-- read without a name, then with it; later another look-alike sale to someone else comes in the same 10 minutes
	W.mail = {}
	W.advance(3600)
	local c = W.addMail(W.mailSold(14047, 20000, 20, "", 1000))
	W.openMail()
	c.invoice.player = "Dan Ray"
	W.fire("MAIL_INBOX_UPDATE")
	W.advance(3)
	W.addMail(W.mailSold(14047, 20000, 20, "Eve Fox", 1000))
	W.advance(3)
	T.check("a new look-alike sale is new", count(L.sales, "name", "Runecloth"), 2)
	W.closeMail()
	-- a pending sale read without the name, its real invoice later with it: one sale, finished
	W.mail = {}
	W.advance(3600)
	W.addMail(W.mailPending(4306, 3000, 10, "", 150))
	W.openMail()
	W.closeMail()
	W.advance(3600)
	W.mail = {}
	W.addMail(W.mailSold(4306, 3000, 10, "Gus Hale", 150))
	W.openMail()
	T.check("pending + real invoice: one sale", count(L.sales, "name", "Silk Cloth"), 1)
	local s
	for _, e in ipairs(L.sales) do if e.name == "Silk Cloth" then s = e end end
	T.check("and it is finished", s and s.pending, nil)
	W.closeMail()
	-- a purchase too (the seller's name late)
	W.mail = {}
	W.advance(3600)
	local w = W.addMail(W.mailWon(2589, 500, 5, ""))
	W.openMail()
	w.invoice.player = "Hal Oak"
	W.fire("MAIL_INBOX_UPDATE")
	W.advance(3)
	T.check("a purchase read twice: one", #L.buys, 1)
	W.closeMail()
end)

T.scene("62 cleanup: sales saved twice go, real look-alike sales stay", function()
	local X = W.start()
	W.advance(10)
	local L = X.Ledger()
	local t0 = X.Now() - 2 * DAY
	local function sale(dt, who, extra)
		local e = {t = t0 + dt, key = "13463", name = "Dreamfoil", count = 210, money = 1784600, cut = 89230, who = who, char = ME}
		for k, v in pairs(extra or {}) do e[k] = v end
		table.insert(L.sales, e)
		return e
	end
	-- 1. read without the name (took the postings), then with it (took them again); the last mail of the item
	local blank = sale(5000, "", {tts = 3600, ttsN = 210})
	local named = sale(5001, "Kenson Kang", {tts = 7200, ttsN = 210})
	L.posts = {{t = t0 - 3600, k = "13463", q = 420, n = 0, c = ME, id = 77}}
	L.seen["sale|Dreamfoil||1784600|210|" .. math.floor(blank.t / 600 + 0.5) .. "#1"] = blank.t
	L.seen["sale|Dreamfoil|Kenson Kang|1784600|210|" .. math.floor(named.t / 600 + 0.5) .. "#1"] = named.t
	-- 2. look-alikes kept: the same buyer three times (three auctions bought one after another), two without a name,
	-- one without a name and one with it 30 s apart (two sales), another character
	sale(100, "Eve Enfield") sale(101, "Eve Enfield") sale(103, "Eve Enfield")
	sale(500, "") sale(501, "")
	sale(1000, "") sale(1030, "Mo Lee")
	local other = sale(2000, "") other.char = "Xn Banktwo"
	sale(2001, "Ann Lee")
	-- 3. three read twice, mixed in time
	sale(3000, "") sale(3001, "Mj Blight") sale(3002, "") sale(3003, "Mj Blight") sale(3005, "") sale(3006, "Mj Blight")
	-- a purchase read twice
	table.insert(L.buys, {t = t0 + 50, key = "2589", name = "Linen Cloth", count = 5, money = 500, who = "", char = ME})
	table.insert(L.buys, {t = t0 + 51, key = "2589", name = "Linen Cloth", count = 5, money = 500, who = "Hal Oak", char = ME})
	local before = #L.sales
	local rep = X.WorthSalesClean(X.db, X.Now(), true)
	T.check("sales out: 1 + 3", rep.sales, 4)
	T.check("sales left", #L.sales, before - 4)
	T.check("purchase out", rep.buys, 1)
	T.check("one purchase left, the named one", #L.buys == 1 and L.buys[1].who, "Hal Oak")
	T.near("gold of the sales out (after the cut)", rep.salesMoney, 4 * (1784600 - 89230))
	T.check("Kenson's sale kept", count(L.sales, "who", "Kenson Kang"), 1)
	T.check("it keeps the first read's time to sell", named.tts, 3600)
	T.check("the posting gets back the units the second read took", L.posts[1].n, 210)
	T.check("the fingerprint without the name went", L.seen["sale|Dreamfoil||1784600|210|" .. math.floor(blank.t / 600 + 0.5) .. "#1"], nil)
	T.ok("the named one stays", L.seen["sale|Dreamfoil|Kenson Kang|1784600|210|" .. math.floor(named.t / 600 + 0.5) .. "#1"] ~= nil)
	T.check("same buyer three times: kept", count(L.sales, "who", "Eve Enfield"), 3)
	T.check("30 s apart: kept", count(L.sales, "who", "Mo Lee"), 1)
	local blanks = 0
	for _, e in ipairs(L.sales) do if e.who == "" then blanks = blanks + 1 end end
	T.check("without a name: the two equal ones, the one 30 s off, the other character's", blanks, 4)
	T.check("three read twice: three left", count(L.sales, "who", "Mj Blight"), 3)
	-- once more: nothing
	local rep2 = X.WorthSalesClean(X.db, X.Now(), true)
	T.check("again: nothing more", rep2.sales or 0, 0)
	-- no posting back when a later mail of that item came (it could have used those units)
	local L2 = {sales = {
		{t = 100, key = "1", name = "A", count = 2, money = 10, who = "", char = ME, tts = 5, ttsN = 2},
		{t = 101, key = "1", name = "A", count = 2, money = 10, who = "Z", char = ME, tts = 9, ttsN = 2},
	}, expired = {{t = 900, key = "1", name = "A", count = 2, char = ME}}, buys = {}, cancelled = {},
		posts = {{t = 50, k = "1", q = 4, n = 0, c = ME}}, seen = {}}
	X.LedgerDupes(L2, {})
	T.check("a later mail of it: the posting stays", L2.posts[1].n, 0)
	T.check("and the doubled one is out", #L2.sales, 1)
	-- the cleanup runs by itself at a login when its stamp changed (after Sync accounts)
	table.insert(L.sales, {t = t0 + 9000, key = "2589", name = "Linen Cloth", count = 1, money = 100, who = "", char = ME})
	table.insert(L.sales, {t = t0 + 9001, key = "2589", name = "Linen Cloth", count = 1, money = 100, who = "Al", char = ME})
	X.db.sync = {at = X.Now(), label = "one", accounts = {"one", "two"}}
	X = W.reload()
	W.advance(15)
	T.check("after a sync: the cleanup ran at the login", count(X.Ledger().sales, "name", "Linen Cloth"), 1)
	T.ok("its line in chat", #W.said("Your gold numbers were fixed: took out 1 sale") == 1, W.chat)
	X = W.reload()
	W.advance(15)
	T.check("the next login: nothing to do, no line", #W.said("Your gold numbers were fixed"), 1)
end)

T.scene("62 worth history: old points that counted gone auctions are lowered once", function()
	local X = W.start()
	W.setMoney(100000)
	W.advance(10)
	market(X)
	local rk = X.realmKey
	local now = X.Now()
	local today = math.floor(now / DAY)
	local function pts(list)
		local out = {}
		for _, p in ipairs(list) do out[#out + 1] = X.b36(p[1]) .. "," .. X.b36(p[2]) end
		return table.concat(out, ";")
	end
	-- Alt One: 100 Linen listed 3 days ago at noon, ran out an hour later; played every day since
	local read = (today - 3) * DAY + 43200
	X.db.chars["Alt One"] = {realm = rk, money = 50000, at = (today - 1) * DAY + 3600, aucAt = read, aucEnds = {read + 3600},
		auctions = {["2589"] = 100}, bags = {}, bank = {}, mail = {}, bound = {}}
	X.db.worth["Alt One"] = pts({{today - 4, 50000}, {today - 3, 60000}, {today - 2, 70000}, {today - 1, 80000}})
	-- Alt Two: 40 Linen listed today 3 hours ago (24 h left); 10 sold an hour ago (mail read); last change now - 30 min
	X.db.chars["Alt Two"] = {realm = rk, money = 1000, at = now - 1800, aucAt = now - 3 * 3600, aucEnds = {now + 20 * 3600},
		auctions = {["2589"] = 40}, bags = {}, bank = {}, mail = {}, bound = {}}
	X.db.worth["Alt Two"] = pts({{today, 9000}})
	table.insert(X.Ledger().sales, {t = now - 3600, key = "2589", name = "Linen Cloth", count = 10, money = 1000, cut = 50,
		who = "Ann", char = "Alt Two"})
	-- Alt Three: its points from yesterday on were written by this version already
	X.db.chars["Alt Three"] = {realm = rk, money = 0, at = now - 60, aucAt = read, aucEnds = {read + 3600},
		auctions = {["2589"] = 10}, bags = {}, bank = {}, mail = {}, bound = {}}
	X.db.worth["Alt Three"] = pts({{today - 2, 5000}, {today - 1, 6000}})
	X.db.worthNew = X.db.worthNew or {}
	X.db.worthNew["Alt Three"] = today - 1
	local rep = X.WorthSalesClean(X.db, now, true)
	local one = X.WorthHistory("Alt One")
	T.check("before the read: as it was", one[1][2], 50000)
	T.check("the day of the read (it ran out only later): as it was", one[2][2], 60000)
	T.near("the days after its end: 100 Linen off", one[3][2], 70000 - 100 * 95, 1)
	T.near("its last day too", one[4][2], 80000 - 100 * 95, 1)
	T.near("Alt Two: the 10 sold (mail read before its last change) off", X.WorthHistory("Alt Two")[1][2], 9000 - 10 * 95, 1)
	local three = X.WorthHistory("Alt Three")
	T.near("Alt Three: the old point lowered", three[1][2], 5000 - 10 * 95, 1)
	T.check("Alt Three: the point of this version untouched", three[2][2], 6000)
	T.check("points changed", rep.points, 4)
	T.near("copper taken off", rep.pointsMoney, 2 * 100 * 95 + 10 * 95 + 10 * 95, 3)
	T.ok("what was taken off is kept", type(X.db.worthFix["Alt One"]) == "table" and X.db.worthFix["Alt One"].cut ~= nil)
	-- once only
	local rep2 = X.WorthSalesClean(X.db, now, true)
	T.check("again: nothing", rep2.points or 0, 0)
	T.near("again: the same point", X.WorthHistory("Alt One")[4][2], 80000 - 100 * 95, 1)
	-- this character's points from now on are this version's
	W.advance(400)
	X.RecordWorth()
	T.check("worthNew noted for this character", X.db.worthNew[ME], today)
	-- the old list became lots, its mails taken off; ended: not in net worth
	T.check("Alt Two's list: the 10 sold taken off", X.db.chars["Alt Two"].auctions["2589"], 30)
end)

T.scene("62 worth: the total is the characters' own points, the same on every account", function()
	local X = W.start()
	W.setMoney(100000)
	W.advance(10)
	local rk = X.realmKey
	local today = X.Day()
	local function pts(list)
		local out = {}
		for _, p in ipairs(list) do out[#out + 1] = X.b36(p[1]) .. "," .. X.b36(p[2]) end
		return table.concat(out, ";")
	end
	X.db.chars["Other"] = {realm = rk, money = 0, acct = "wow2", bags = {}, bank = {}, mail = {}, auctions = {}, bound = {}, aucLots = {}}
	X.db.worth["Other"] = pts({{today - 2, 50000}})
	X.db.worth[ME] = pts({{today - 3, 100000}, {today - 1, 300000}})
	X.db.worthTotal[rk] = pts({{today - 3, 999999}, {today - 2, 888888}})
	X.WorthTotalRebuild(X.db, today)
	local h = X.WorthHistory(nil)
	T.check("a point on each day a character has one", #h, 3)
	T.check("day 1: only me", h[1] and h[1][2], 100000)
	T.check("day 2: me + Other", h[2] and h[2][2], 150000)
	T.check("day 3: my new point + Other's last", h[3] and h[3][2], 350000)
	-- today: this character's point just written + Other's last one
	W.advance(400)
	X.RecordWorth()
	h = X.WorthHistory(nil)
	local mine = X.WorthHistory(ME)
	T.check("today's total", h[#h][2], mine[#mine][2] + 50000)
	-- another account with the same characters' histories gets the same line, whatever its old total said
	local R = rules()
	local a = {chars = {A = {realm = "R"}, B = {realm = "R"}}, worth = {A = pts({{10, 5}, {12, 7}}), B = pts({{11, 3}})},
		worthTotal = {R = pts({{10, 1000}})}}
	local b = {chars = {A = {realm = "R", acct = "one"}, B = {realm = "R"}}, worth = {A = a.worth.A, B = a.worth.B},
		worthTotal = {R = pts({{11, 77}, {12, 99}})}}
	R.WorthTotalRebuild(a, 12)
	R.WorthTotalRebuild(b, 12)
	T.check("two accounts: the same total", a.worthTotal.R, b.worthTotal.R)
	T.check("each character once", a.worthTotal.R, pts({{10, 5}, {11, 8}, {12, 10}}))
	-- the account bank is in it from its own points
	a.worthBank = {R = pts({{11, 100}})}
	R.WorthTotalRebuild(a, 12)
	T.check("with the account bank", a.worthTotal.R, pts({{10, 5}, {11, 108}, {12, 110}}))
end)

T.scene("62 sync tool: the same rules (doubled sales, old points, the total)", function()
	-- account one: "Alt Sync" with a sale saved twice, an old auction list (all sold) and an old net worth point
	local X = W.start()
	W.setMoney(100000)
	W.advance(10)
	market(X)
	local rk = X.realmKey
	local now = X.Now()
	local today = math.floor(now / DAY)
	local ALT = "Alt Sync"
	X.db.chars[ALT] = {realm = rk, money = 0, bags = {}, bank = {}, mail = {}, bound = {}, aucEnds = {now - 3600},
		auctions = {["2589"] = 20}, aucAt = now - 5 * 3600, at = now - 600}
	X.db.worth[ALT] = X.b36(today) .. "," .. X.b36(200000)
	X.db.worthNew, X.db.worthFix = nil, nil
	local L = X.Ledger()
	L.sales = {
		{t = now - 4 * 3600, key = "2589", name = "Linen Cloth", count = 20, money = 2000, cut = 100, who = "", char = ALT},
		{t = now - 4 * 3600 + 1, key = "2589", name = "Linen Cloth", count = 20, money = 2000, cut = 100, who = "Ann Lee", char = ALT},
	}
	X.db.worthClean = "old" -- as an older XNAH left it (its cleanup never ran)
	local text1 = W.saveText(W.env.XNAHDB)
	-- account two: an old total of its own, no characters of its own
	W.reset()
	X = W.login()
	W.advance(5)
	X.db.chars = {}
	X.db.worth = {}
	X.db.worthTotal = {[rk] = X.b36(today) .. "," .. X.b36(5555555)}
	local text2 = W.saveText(W.env.XNAHDB)
	local env = setmetatable({ACCTS = {{label = "one", db = readFile(text1)}, {label = "two", db = readFile(text2)}},
		NOW = now, SAVEFMT = codec(), RULES = rules()}, {__index = _G})
	assert(load(TOOL_SOURCES["sync-accounts.lua"], "@sync-accounts.lua", "t", env))()
	local f1, f2 = readFile(env.SYNC.out[1]), readFile(env.SYNC.out[2])
	T.ok("the report tells it", env.SYNC.report[1]:find("1 doubled sales", 1, true) ~= nil, env.SYNC.report)
	T.check("account one: the sale once", #f1.realms[rk].ledger.sales, 1)
	T.check("account two: the sale once", #f2.realms[rk].ledger.sales, 1)
	T.check("the named one kept", f2.realms[rk].ledger.sales[1].who, "Ann Lee")
	T.near("the old point lowered on account one", tonumber(f1.worth[ALT]:match(",([^;]*)$"), 36), 200000 - 20 * 95, 1)
	T.check("account two: the same history", f2.worth[ALT], f1.worth[ALT])
	T.ok("its check mark travels with it", type(f2.worthFix) == "table" and type(f2.worthFix[ALT]) == "table")
	T.check("both totals the same", f2.worthTotal[rk], f1.worthTotal[rk])
	T.ok("the total: the characters' own points, not account two's old one", not f2.worthTotal[rk]:find(X.b36(5555555), 1, true), f2.worthTotal[rk])
	T.check("the old list became lots (all sold)", f1.chars[ALT].auctions["2589"], nil)
	-- the game logs in with account two's file: nothing left to do (the same stamp), nothing changes
	W.reset()
	X = W.login(env.SYNC.out[2])
	W.advance(15)
	T.check("login after the sync: the sale once", #X.Ledger().sales, 1)
	T.check("login after the sync: no line", #W.said("Your gold numbers were fixed"), 0)
	T.check("login after the sync: the same history", X.db.worth[ALT], f2.worth[ALT])
end)
