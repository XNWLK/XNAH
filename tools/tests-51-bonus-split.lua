-- XNAH test scenes, part 51: the random-bonus split (Xn, 2026-12-03: "Split only Wrath + Protection").
-- Gear with an "of ... Wrath" or "of ... Protection" random bonus gets a record of its own, "id:family" (the family
-- number = the itemSuffix of the game's item key, 14320-14324 Protection, 14335-14340 Wrath), from EVERY path: the full
-- scan, the game's browse lists and item searches, mails / the ledger, bags, tooltips, Alt-click. Every other bonus
-- (of the Bear, of the Bandit ...) goes into the plain record, which carries the item's base name. Forever's item links
-- do not carry the family number (W.bonusLinks = true: a bonus ID further on), so from a link the bonus is known by the
-- end of the name - only when the link carries a bonus and the item is a weapon / armour piece. Also: the one-time
-- cleanup of the saved data (X.CleanBonuses / X.BonusNamesPass, Data.lua) and the Trends filter on the new keys.

local G = 10000
local BRACERS, BLADE, ELIXIR, GLOVES, SCROLL, CLOAK = 96101, 96102, 96103, 96104, 96105, 96106

local function items()
	W.items[BRACERS] = {name = "Tearfall Bracers", quality = 2, sell = 100, stack = 1, class = 4, subType = "Cloth"}
	W.items[BLADE] = {name = "Raider Blade", quality = 2, sell = 100, stack = 1, class = 2, subType = "Swords"}
	W.items[ELIXIR] = {name = "Elixir of the Owl", quality = 1, sell = 10, stack = 5, class = 0, subType = "Elixir"}
	W.items[GLOVES] = {name = "Gloves of Shadow Wrath", quality = 2, sell = 100, stack = 1, class = 4, subType = "Cloth"} -- fixed name
	W.items[SCROLL] = {name = "Scroll", quality = 2, sell = 10, stack = 1, class = 0, subType = "Scroll"}
	W.items[CLOAK] = {name = "Mistwalker Cloak", quality = 2, sell = 100, stack = 1, class = 4, subType = "Cloth"}
	W.SUFFIXES[14340], W.SUFFIXES[14322], W.SUFFIXES[14302], W.SUFFIXES[14330] =
		"of Shadow Wrath", "of Frost Protection", "of the Bear", "of the Bandit"
end
local function setup()
	local X = W.start()
	W.bonusLinks = true
	items()
	return X
end
local function auctions()
	W.list(BRACERS, 50 * G, 1, 2, "Wren", 14340) -- 2 of Shadow Wrath at 50g
	W.list(BRACERS, 5 * G, 1, 3, "Bram", 14302)  -- 3 of the Bear at 5g
	W.list(BLADE, 30 * G, 1, 1, "Wren", 14322)   -- 1 of Frost Protection at 30g
	W.list(ELIXIR, 2 * G, 5, 2, "Bram")          -- elixirs, no bonus
	W.list(GLOVES, 9 * G, 1, 1, "Wren")          -- the fixed-name gloves
end
local function fullScan(X)
	T.check("full scan starts", X.FullScan(true), true)
	T.ok("full scan done", W.waitFor(function() return X.scan.state == "idle" end, 60), X.scan.state)
end
local function search(id, suffix)
	W.env.C_AuctionHouse.SendSearchQuery(W.env.C_AuctionHouse.MakeItemKey(id, 0, suffix or 0), {}, false)
	W.advance(1)
end
local function cur(X, key) local it = X.Items()[key] return it and it.cur or {} end

T.scene("bonus split 51: how the key is decided", function()
	local X = setup()
	T.check("Wrath / Protection numbers", X.SplitBonus(14340) and X.SplitBonus("14320") and not X.SplitBonus(14302) and not X.SplitBonus(nil), true)
	-- the game's item key: the family number
	T.check("item key: of Shadow Wrath", X.KeyOfItemKey({itemID = BRACERS, itemSuffix = 14340}), "96101:14340")
	T.check("item key: of Frost Protection", X.KeyOfItemKey({itemID = BLADE, itemSuffix = 14322}), "96102:14322")
	T.check("item key: of the Bear = plain", X.KeyOfItemKey({itemID = BRACERS, itemSuffix = 14302}), "96101")
	T.check("item key: no bonus", X.KeyOfItemKey({itemID = BRACERS, itemSuffix = 0}), "96101")
	-- a Forever link: the name's ending, only with a bonus in the link and for weapons / armour
	local key, bonus = X.KeyFromLink(W.link(BRACERS, 14340))
	T.check("link: of Shadow Wrath", key, "96101:14340")
	T.check("link: says it has a bonus", bonus, true)
	key, bonus = X.KeyFromLink(W.link(BRACERS, 14302))
	T.check("link: of the Bear = plain", key, "96101")
	T.check("link: of the Bear has a bonus too (the plain record then gets the base name)", bonus, true)
	T.check("link: a weapon of Frost Protection", X.KeyFromLink(W.link(BLADE, 14322)), "96102:14322")
	key, bonus = X.KeyFromLink(W.link(ELIXIR))
	T.check("link: Elixir of the Owl = plain", key, "96103")
	T.check("link: Elixir: no bonus", bonus, false)
	T.check("link: fixed-name Gloves of Shadow Wrath (no bonus in the link) = plain", X.KeyFromLink(W.link(GLOVES)), "96104")
	-- even with a bonus ID in its link: its own loaded name is the whole name -> plain
	local odd = "|cff1eff00|Hitem:96104::::::::60:1490::1:1:13999:1:28:5251:::::|h[Gloves of Shadow Wrath]|h|r"
	T.check("link: fixed-name piece with a bonus ID = plain", X.KeyFromLink(odd), "96104")
	-- not gear: a bonus ID and a Wrath name are not enough
	local scroll = "|cff1eff00|Hitem:96105::::::::60:1490::1:1:13340:1:28:5251:::::|h[Scroll of Shadow Wrath]|h|r"
	T.check("link: not a weapon / armour = plain", X.KeyFromLink(scroll), "96105")
	-- an item the game has not loaded: the link's own name is enough
	W.items[CLOAK].uncached = true
	T.check("link: an item not loaded yet", X.KeyFromLink(W.link(CLOAK, 14322)), "96106:14322")
	W.items[CLOAK].uncached = nil
	T.check("name ending -> family", X.BonusOfName("Tearfall Bracers of Nature's Wrath"), 14339)
	T.check("name ending: of the Bear -> none", X.BonusOfName("Tearfall Bracers of the Bear"), nil)
	T.check("a listing: by its item key first", X.KeyOfListing(nil, {itemID = BRACERS, itemSuffix = 14340}), "96101:14340")
	-- a name put together for a record without one
	X.Record("96106:14322", X.Now(), 20 * G, 20 * G, 1, 1)
	T.check("a nameless Protection record shows base name + bonus", (X.ItemName("96106:14322")), "Mistwalker Cloak of Frost Protection")
	T.check("no errors", #W.errors, 0)
end)

T.scene("bonus split 51: full scan and browse rows - Wrath / Protection own records, the rest plain", function()
	local X = setup()
	auctions()
	W.openAH()
	fullScan(X)
	T.check("full scan: Shadow Wrath record", cur(X, "96101:14340").qty, 2)
	T.check("full scan: Shadow Wrath lowest", cur(X, "96101:14340").min, 50 * G)
	T.check("full scan: Shadow Wrath name", X.Items()["96101:14340"].n, "Tearfall Bracers of Shadow Wrath")
	T.check("full scan: the Bear in the plain record", cur(X, "96101").qty, 3)
	T.check("full scan: the plain record's lowest", cur(X, "96101").min, 5 * G)
	T.check("full scan: the plain record has the base name", X.Items()["96101"].n, "Tearfall Bracers")
	T.check("full scan: no Bear record", X.Items()["96101:14302"], nil)
	T.check("full scan: the blade of Frost Protection", cur(X, "96102:14322").qty, 1)
	T.check("full scan: no plain blade record", X.Items()["96102"], nil)
	T.check("full scan: elixirs plain", cur(X, "96103").qty, 10)
	T.check("full scan: fixed-name gloves plain", cur(X, "96104").qty, 1)
	T.check("full scan: gloves keep their name", X.Items()["96104"].n, "Gloves of Shadow Wrath")
	-- browse rows (by the game's item key)
	W.advance(61)
	W.browseLag = 0.2
	W.env.C_AuctionHouse.SendBrowseQuery({searchString = "tearfall", sorts = {}})
	W.advance(1)
	T.ok("browse: the Shadow Wrath record has a new price", X.Items()["96101:14340"].cur.t > X.Now() - 10)
	T.ok("browse: the plain record has a new price (the Bear row)", X.Items()["96101"].cur.t > X.Now() - 10)
	T.check("browse: no Bear record", X.Items()["96101:14302"], nil)
	T.check("browse: the plain record keeps the base name", X.Items()["96101"].n, "Tearfall Bracers")
	-- the Trends filter on the new keys: green gear only as a Wrath / Protection record
	T.check("Trends: Shadow Wrath record kept", X.TrendsLeaveOut("96101:14340"), nil)
	T.check("Trends: Frost Protection blade kept", X.TrendsLeaveOut("96102:14322"), nil)
	T.check("Trends: the plain green bracers left out", X.TrendsLeaveOut("96101"), "green gear")
	T.check("Trends: fixed-name green gloves left out", X.TrendsLeaveOut("96104"), "green gear")
	T.check("Trends: the elixir kept (not gear)", X.TrendsLeaveOut("96103"), nil)
	T.check("no errors", #W.errors, 0)
end)

T.scene("bonus split 51: a search of a Wrath record - its own item key, live prices, Buy cheapest now", function()
	local X = setup()
	auctions()
	W.openAH()
	fullScan(X)
	W.advance(61)
	X.ScanItems({"96101:14340"})
	W.waitFor(function() return X.scan.state == "idle" end, 20)
	local last = W.searches[#W.searches]
	T.check("searched with the Shadow Wrath item key", last and last.key, "96101:14340")
	T.check("its record: lowest", cur(X, "96101:14340").min, 50 * G)
	T.check("its record: 2 listed", cur(X, "96101:14340").qty, 2)
	T.check("the plain record untouched: 3 listed", cur(X, "96101").qty, 3)
	-- Buy cheapest now of the Wrath record: its own search, the price of a Shadow Wrath pair, not of the Bear ones
	X.BuyStart("96101:14340", 1, 60 * G, "test", "wrath", true)
	W.waitFor(function() return X.buy.state ~= "searching" and X.buy.state ~= "idle" end, 10)
	T.check("buy: ready", X.buy.state, "ready")
	T.check("buy: searched the Shadow Wrath key", W.searches[#W.searches].key, "96101:14340")
	T.check("buy: the price on the button", (X.BuyButton()), "Buy 1 for " .. X.MoneyPlain(50 * G))
	T.check("live lowest of the Wrath record", (X.LiveLowest("96101:14340")), 50 * G)
	-- a search of the plain item: the Wrath rows go to their own record, the Bear rows to the plain record
	W.advance(61)
	search(BRACERS, 0)
	T.check("plain search: plain record = the Bear ones", cur(X, "96101").qty, 3)
	T.check("plain search: plain record's name = base name", X.Items()["96101"].n, "Tearfall Bracers")
	T.check("plain search: Wrath record = its 2", cur(X, "96101:14340").qty, 2)
	-- the game's own search of a Bear bonus (Xn opens it in the game's list): under the plain item
	W.advance(61)
	search(BRACERS, 14302)
	T.check("Bear search: no Bear record", X.Items()["96101:14302"], nil)
	T.check("Bear search: plain record", cur(X, "96101").qty, 3)
	T.check("Bear search: the plain record keeps the base name", X.Items()["96101"].n, "Tearfall Bracers")
	T.check("no errors", #W.errors, 0)
end)

T.scene("bonus split 51: mails, the ledger, bags, tooltips and Alt-click", function()
	local X = setup()
	auctions()
	W.openAH()
	fullScan(X)
	W.closeAH()
	W.advance(5)
	-- mails: a sale (only the name), a purchase and an expired auction (attached items, Forever links)
	W.addMail(W.mailSold(BRACERS, 50 * G, 1, "Ann Lee", 2500, nil, 14340))
	W.addMail(W.mailSold(BRACERS, 5 * G, 1, "Bob Stone", 250, nil, 14302))
	W.addMail(W.mailWon(BRACERS, 50 * G, 1, "Cid Moss", 14340))
	W.addMail(W.mailExpired(BRACERS, 1, 14302))
	W.addMail(W.mailExpired(BLADE, 1, 14322))
	W.openMail()
	local l = X.Ledger()
	local function keyOf(list, name)
		for _, e in ipairs(list) do if e.name == name then return e.key end end
	end
	T.check("sale of Shadow Wrath: its record", keyOf(l.sales, "Tearfall Bracers of Shadow Wrath"), "96101:14340")
	T.check("sale of the Bear: the plain item", keyOf(l.sales, "Tearfall Bracers of the Bear"), "96101")
	T.check("bought Shadow Wrath: its record", l.buys[1] and l.buys[1].key, "96101:14340")
	local expired = {}
	for _, e in ipairs(l.expired) do expired[e.key] = true end
	T.ok("expired Bear bracers: the plain item", expired["96101"])
	T.ok("expired blade of Frost Protection: its record", expired["96102:14322"])
	W.closeMail()
	-- bags
	W.bags = {}
	W.putBag(0, 1, BRACERS, 1, 14340)
	W.putBag(0, 2, BRACERS, 1, 14302)
	W.putBag(0, 3, ELIXIR, 3)
	X.InventoryScan.bags()
	W.advance(1)
	local c = X.db.chars[X.CharKey()]
	T.check("bags: Shadow Wrath", c.bags["96101:14340"], 1)
	T.check("bags: the Bear under the plain item", c.bags["96101"], 1)
	T.check("bags: no Bear key", c.bags["96101:14302"], nil)
	T.check("bags: the elixirs", c.bags["96103"], 3)
	-- tooltips: each with its own price (XNAH's lines show while Alt is held, tests-54)
	W.alt = true
	local text = W.tipText(W.hoverItem(BRACERS, 0, 1, 1, 14340))
	T.ok("tooltip of Shadow Wrath: 50g", text:find("50g", 1, true) ~= nil, text)
	text = W.tipText(W.hoverItem(BRACERS, 0, 2, 1, 14302))
	T.ok("tooltip of the Bear: the plain record's 5g", text:find("5g", 1, true) ~= nil and text:find("50g", 1, true) == nil, text)
	W.alt = false
	-- Alt-click
	W.alt = true
	W.env.HandleModifiedItemClick(W.link(BRACERS, 14340))
	W.alt = false
	T.check("Alt-click of Shadow Wrath: its record", X.UI.itemKey, "96101:14340")
	W.alt = true
	W.env.HandleModifiedItemClick(W.link(BRACERS, 14302))
	W.alt = false
	T.check("Alt-click of the Bear: the plain item", X.UI.itemKey, "96101")
	-- /xnah with a link
	W.env.SlashCmdList.XNAH(W.link(BLADE, 14322))
	T.check("/xnah <link>: the blade of Frost Protection", X.UI.itemKey, "96102:14322")
	T.check("no errors", #W.errors, 0)
end)

-- saved data as v0.14.0 left it: records of every bonus, and things pointing at them
local function oldData(X)
	local db = X.db
	local rk = X.realmKey
	local now = X.Now()
	local function rec(key, name, min)
		X.Record(key, now - 86400, min, min, 1, 1, name, 2)
		return X.Items()[key]
	end
	rec("96101", "Tearfall Bracers of Shadow Wrath", 5 * G)   -- the plain record under a Wrath name
	rec("96101:14302", "Tearfall Bracers of the Bear", 5 * G) -- a Bear record
	rec("96101:14340", nil, 50 * G)                            -- a nameless Wrath record
	X.Items()["96101:14340"].n = nil
	rec("96102:14330", "Raider Blade of the Bandit", 7 * G)    -- a Bandit record, no plain record of the blade
	rec("96106", "Mistwalker Cloak of the Bear", 4 * G)        -- the plain record under another bonus's name
	rec("96106:14322", "Mistwalker Cloak", 20 * G)             -- a Protection record with only the base name
	rec("96103", "Elixir of the Owl", 2 * G)                   -- not gear: untouched
	rec("96104", "Gloves of Shadow Wrath", 9 * G)              -- fixed name: untouched
	-- what pointed at the Bear record
	db.watch = {["96101:14302"] = true, ["96101"] = true, ["96102:14330"] = {max = 8 * G}}
	db.watchOrder = {"96101:14302", "96101", "96102:14330"}
	db.ignore = {["96101:14302"] = true}
	db.settings.compareLists = {["96101:14302"] = {t = now, k = {"96101", "96103"}}, ["96103"] = {t = now, k = {"96101:14302", "96101"}}}
	local r = X.Realm()
	r.ledger = r.ledger or {}
	r.ledger.sales = {{t = now - 3600, key = "96101:14302", name = "Tearfall Bracers of the Bear", count = 1, money = 5 * G, char = X.CharKey()},
		{t = now - 3000, key = "96101", name = "Tearfall Bracers of Shadow Wrath", count = 1, money = 50 * G, char = X.CharKey()},
		{t = now - 2000, key = "96104", name = "Gloves of Shadow Wrath", count = 1, money = 9 * G, char = X.CharKey()}}
	r.ledger.posts = {{t = now - 7200, k = "96101:14302", q = 1, n = 1, c = X.CharKey(), id = 555, p = 5 * G}}
	db.chars = db.chars or {}
	db.chars[X.CharKey()] = {realm = rk, bags = {["96101:14302"] = 2, ["96101"] = 1}, bank = {}, mail = {}, auctions = {},
		bound = {["96101:14302"] = true}}
	-- another realm
	db.settings.oneRealm = false -- (two realms by name, no numbers: with one realm they would be one, tests-65)
	db.realms["Elsewhere"] = {items = {["96101:14330"] = {id = 96101, n = "Tearfall Bracers of the Bandit"},
		["96101"] = {id = 96101, n = "Tearfall Bracers of the Bandit"}, ["96101:14340"] = {id = 96101, n = "Tearfall Bracers of Shadow Wrath"}}, scans = {}}
	-- as saved by v0.14.0: no split done yet
	db.bonusSplit, db.bonusSplitReport, db.bonusLedger = nil, nil, nil
	for _, realm in pairs(db.realms) do realm.bonusNames = nil end
end

T.scene("bonus split 51: the cleanup of the saved data, once", function()
	local X = setup()
	oldData(X)
	W.items[CLOAK].uncached = true -- the game has not loaded the cloak at the first login
	X = W.reload()
	-- (a) right at login
	local it = X.Items()
	T.check("the Bear record dropped", it["96101:14302"], nil)
	T.ok("the plain bracers kept", it["96101"] ~= nil)
	T.ok("the Wrath record kept", it["96101:14340"] ~= nil)
	T.check("the Bandit blade became the plain blade (none existed)", it["96102:14330"], nil)
	T.check("the plain blade: its price", it["96102"] and it["96102"].cur.min, 7 * G)
	T.check("other realm: the Bandit record dropped", X.db.realms["Elsewhere"].items["96101:14330"], nil)
	T.ok("other realm: the Wrath record kept", X.db.realms["Elsewhere"].items["96101:14340"] ~= nil)
	-- references re-pointed to the plain item
	local db = X.db
	T.check("tracked: the Bear key gone", db.watch["96101:14302"], nil)
	T.check("tracked: the plain bracers", db.watch["96101"], true)
	T.check("tracked: the blade with its highest price", type(db.watch["96102"]) == "table" and db.watch["96102"].max, 8 * G)
	T.check("your order: plain keys, each once", table.concat(db.watchOrder, ","), "96101,96102")
	T.check("never suggest: the plain bracers", db.ignore["96101"], true)
	T.check("never suggest: no Bear key", db.ignore["96101:14302"], nil)
	local lists = db.settings.compareLists
	T.check("Compare: the Bear list moved to the plain bracers", lists["96101"] and table.concat(lists["96101"].k, ","), "96103")
	T.check("Compare: the Bear list's own key gone", lists["96101:14302"], nil)
	T.check("Compare: entries re-pointed and not twice", table.concat(lists["96103"].k, ","), "96101")
	local r = X.Realm()
	T.check("ledger: the Bear sale on the plain bracers", r.ledger.sales[1].key, "96101")
	T.check("ledger: the posting on the plain bracers", r.ledger.posts[1].k, "96101")
	local c = db.chars[X.CharKey()]
	T.check("bags: the Bear count added to the plain bracers", c.bags["96101"], 3)
	T.check("bags: no Bear key", c.bags["96101:14302"], nil)
	T.check("bound flag moved", c.bound["96101"], true)
	-- (b), (c) and the ledger a few seconds after login (the game's names)
	W.advance(10)
	T.check("(b) plain bracers renamed to the base name", it["96101"].n, "Tearfall Bracers")
	T.check("(c) the nameless Wrath record named", it["96101:14340"].n, "Tearfall Bracers of Shadow Wrath")
	T.check("the blade (made plain) gets its base name", it["96102"].n, "Raider Blade")
	T.check("not gear: the elixir's name untouched", it["96103"].n, "Elixir of the Owl")
	T.check("fixed name: the gloves untouched", it["96104"].n, "Gloves of Shadow Wrath")
	T.check("the cloak not loaded yet: its plain name waits", it["96106"].n, "Mistwalker Cloak of the Bear")
	T.check("the cloak not loaded yet: its Protection name waits", it["96106:14322"].n, "Mistwalker Cloak")
	T.check("ledger: the Wrath sale moved to the Wrath record", r.ledger.sales[2].key, "96101:14340")
	T.check("ledger: the fixed-name gloves sale stays", r.ledger.sales[3].key, "96104")
	T.check("other realm: the plain record renamed too", X.db.realms["Elsewhere"].items["96101"].n, "Tearfall Bracers")
	T.check("prices untouched: the plain bracers", it["96101"].cur.min, 5 * G)
	local rep = db.bonusSplitReport
	T.check("report: dropped", rep.dropped, 2)
	T.check("report: became the plain record", rep.moved, 1)
	T.check("report: ledger entries moved", rep.ledger, 1)
	T.check("report: 2 names waiting", rep.left, 2)
	-- the cloak comes in: the next try (20 s later) names it
	W.items[CLOAK].uncached = nil
	W.advance(25)
	T.check("later: the cloak's plain record renamed", it["96106"].n, "Mistwalker Cloak")
	T.check("later: the Protection record named", it["96106:14322"].n, "Mistwalker Cloak of Frost Protection")
	T.check("report: nothing waiting", db.bonusSplitReport.left, 0)
	T.check("report: renamed (1 had a Wrath name)", (rep.renamedWP or 0) .. "/" .. ((rep.renamedWP or 0) + (rep.renamedOther or 0)), "1/3")
	T.check("report: named", rep.named, 2)
	local text = X.BonusSplitText()
	T.ok("report line", text and text:find("2 records of other bonuses dropped", 1, true) ~= nil, text)
	W.chat = {}
	X.S().debug = false
	W.env.SlashCmdList.XNAH("debug")
	T.ok("/xnah debug prints it", table.concat(W.chat, "\n"):find("records of other bonuses dropped", 1, true) ~= nil, table.concat(W.chat, "\n"))
	-- once: a second login changes nothing
	local function part(db)
		local items = {}
		for rk, realm in pairs(db.realms) do
			items[rk] = {}
			for k, v in pairs(realm.items or {}) do items[rk][k] = v.n or "-" end
			items[rk .. " ledger"] = realm.ledger
		end
		return W.saveText({items = items, watch = db.watch, order = db.watchOrder, ignore = db.ignore, report = db.bonusSplitReport,
			lists = db.settings.compareLists, chars = db.chars[X.CharKey()].bags})
	end
	local before = part(X.db)
	X = W.reload()
	W.advance(30)
	local after = part(X.db)
	T.check("second login: records, names, references and the report as before", after == before, true)
	-- a Bear record that comes back (Sync accounts with an old account; the sync writes XNAHDB.sync): dropped at the next
	-- login (tests-58: the cleanup runs only when something can have changed)
	X.Items()["96101:14302"] = {id = 96101, n = "Tearfall Bracers of the Bear"}
	X.db.sync = {at = X.Now(), label = "wow1", accounts = {"wow1", "wow2"}}
	X = W.reload()
	T.check("a Bear record that came back: dropped", X.Items()["96101:14302"], nil)
	T.check("report: dropped counts it", X.db.bonusSplitReport.dropped, 3)
	T.check("no errors", #W.errors, 0)
end)
