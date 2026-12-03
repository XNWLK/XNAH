-- XNAH test scenes, part 49: items with a random bonus ("of Shadow Wrath") with item links as on Forever.
-- Forever's links do not carry the bonus in the old suffix field (the 7th after "item:"): it is a bonus ID further on
-- (a different number for each strength of the bonus), while the game's item key has itemSuffix = the bonus (14340).
-- So the link alone gives the plain item ID. What this means (W.bonusLinks = true in these scenes):
--   - the full scan files every bonus of an item under the plain item ID (unchanged here; Xn decides about that);
--   - an item search of ONE bonus (the game's own, when such an item is opened in its list, or XNAH's) goes under
--     that bonus's key ("id:14340"), not the plain record (X.KeyOfSearchRow, Scan.lua; also Buy.lua, Sellers.lua,
--     Shape.lua) - before, the plain record got the prices of one bonus and the bonus's own record none;
--   - a browse row of a bonus the game has not loaded yet gets its name once the game sends
--     ITEM_KEY_ITEM_INFO_RECEIVED (before: no name for good).

local G = 10000
local BRACERS, CLOAK = 96001, 96002

local function setup()
	local X = W.start()
	W.bonusLinks = true
	W.items[BRACERS] = {name = "Tearfall Bracers", quality = 2, sell = 100, stack = 1, class = 4, subType = "Cloth"}
	W.items[CLOAK] = {name = "Mistwalker Cloak", quality = 2, sell = 100, stack = 1, class = 4, subType = "Cloth"}
	W.SUFFIXES[14340], W.SUFFIXES[14330], W.SUFFIXES[14322] = "of Shadow Wrath", "of the Bandit", "of Frost Protection"
	W.list(BRACERS, 50 * G, 1, 2, "Wren", 14340) -- 2 of Shadow Wrath at 50g
	W.list(BRACERS, 5 * G, 1, 3, "Bram", 14330)  -- 3 of the Bandit at 5g
	return X
end
local function fullScan(X)
	T.check("full scan starts", X.FullScan(true), true)
	T.ok("full scan done", W.waitFor(function() return X.scan.state == "idle" end, 60), X.scan.state)
end
local function search(id, suffix)
	W.env.C_AuctionHouse.SendSearchQuery(W.env.C_AuctionHouse.MakeItemKey(id, 0, suffix or 0), {}, false)
	W.advance(1)
end

T.scene("random bonus 49: Forever links - the link gives the plain item, the item key the bonus", function()
	local X = setup()
	local link = W.link(BRACERS, 14340)
	T.ok("the stand-in link has a bonus ID and an empty 7th field", link:find("item:96001::::::::60:1490::1:1:13340:", 1, true) ~= nil, link)
	T.check("X.KeyFromLink: the plain item", X.KeyFromLink(link), "96001")
	local row = {itemLink = link, itemKey = {itemID = BRACERS, itemSuffix = 14340}}
	T.check("a row of a search of one bonus: that bonus's key", X.KeyOfSearchRow(row, {itemID = BRACERS, itemLevel = 0, itemSuffix = 14340}), "96001:14340")
	T.check("a row of a search of the plain item: as its link says", X.KeyOfSearchRow(row, {itemID = BRACERS, itemLevel = 0, itemSuffix = 0}), "96001")
	T.check("no search key: as its link says", X.KeyOfSearchRow(row, nil), "96001")
	-- the old link format (the bonus in the 7th field) is read as before
	W.bonusLinks = nil
	T.check("old format link: its bonus", X.KeyOfSearchRow({itemLink = W.link(BRACERS, 14330)}, {itemID = BRACERS, itemSuffix = 0}), "96001:14330")
end)

T.scene("random bonus 49: a search of one bonus goes under its own key, the plain record keeps the full scan", function()
	local X = setup()
	W.openAH()
	fullScan(X)
	local plain = X.Items()["96001"]
	-- the full scan: every bonus under the plain item ID (as on Forever)
	T.ok("full scan: the plain record", plain and plain.cur, plain)
	T.check("full scan: all 5 bracers together", plain.cur.qty, 5)
	T.check("full scan: lowest = the cheapest bonus", plain.cur.min, 5 * G)
	T.check("full scan: no bonus record", X.Items()["96001:14340"], nil)
	local t0, name0 = plain.cur.t, plain.n
	-- a browse of "Tearfall" (as the game's list shows it): one row per bonus, by the item key
	W.browseLag = 0.2
	W.env.C_AuctionHouse.SendBrowseQuery({searchString = "tearfall", sorts = {}})
	W.advance(1)
	local wrath = X.Items()["96001:14340"]
	T.ok("browse: the Shadow Wrath record", wrath and wrath.cur, wrath)
	T.check("browse: its name", wrath and wrath.n, "Tearfall Bracers of Shadow Wrath")
	-- the game opens the Shadow Wrath bracers: an item search of that bonus
	W.advance(61)
	search(BRACERS, 14340)
	wrath = X.Items()["96001:14340"]
	T.check("search: Shadow Wrath lowest", wrath.cur.min, 50 * G)
	T.check("search: Shadow Wrath market value", wrath.cur.mkt, 50 * G)
	T.check("search: Shadow Wrath listed", wrath.cur.qty, 2)
	T.ok("search: Shadow Wrath price is new", wrath.cur.t > t0)
	T.check("plain record: lowest unchanged (not the 50g of one bonus)", plain.cur.min, 5 * G)
	T.check("plain record: listed unchanged", plain.cur.qty, 5)
	T.check("plain record: no new price", plain.cur.t, t0)
	T.check("plain record: its name not changed by the search", plain.n, name0)
	-- Buy cheapest now / live prices and the sellers of the last search: under the bonus's key too
	T.check("live lowest of Shadow Wrath", (X.LiveLowest("96001:14340")), 50 * G)
	T.check("no live price filed under the plain item", X.live["96001"], nil)
	T.ok("sellers of the last search: Shadow Wrath", X.SellersNow("96001:14340") ~= nil)
	T.check("sellers of the last search: none filed under the plain item", X.SellersNow("96001"), nil)
	-- nothing listed of a bonus: that bonus is sold out, the plain record untouched
	W.advance(61)
	for i = #W.ah, 1, -1 do if W.ah[i].itemID == BRACERS and W.ah[i].suffix == 14340 then table.remove(W.ah, i) end end
	search(BRACERS, 14340)
	T.check("sold out: Shadow Wrath", X.Items()["96001:14340"].cur.qty, 0)
	T.check("sold out: plain record still has its 5", plain.cur.qty, 5)
	T.check("no errors", #W.errors, 0)
end)

T.scene("random bonus 49: a search of the plain item files under the plain item as before", function()
	local X = setup()
	W.openAH()
	search(BRACERS, 0)
	local plain = X.Items()["96001"]
	T.ok("the plain record", plain and plain.cur, plain)
	T.check("every bonus together", plain and plain.cur.qty, 5)
	T.check("lowest", plain and plain.cur.min, 5 * G)
	T.check("no bonus record from it", X.Items()["96001:14340"], nil)
end)

T.scene("random bonus 49: a bonus the game had not loaded gets its name when the game sends it", function()
	local X = setup()
	W.items[CLOAK].uncached, W.items[CLOAK].keyInfoLoads = true, true
	W.list(CLOAK, 20 * G, 1, 1, "Wren", 14322)
	W.openAH()
	W.browseLag = 0.2
	W.env.C_AuctionHouse.SendBrowseQuery({searchString = "frost protection", sorts = {}})
	W.advance(0.3)
	local it = X.Items()["96002:14322"]
	T.ok("browse: the record", it and it.cur, it)
	T.check("browse: no name yet (the game had not loaded the item)", it and it.n, nil)
	T.check("browse: its price", it and it.cur.min, 20 * G)
	W.advance(3)
	T.check("the name came in with the game's message", it.n, "Mistwalker Cloak of Frost Protection")
	T.check("no plain record made", X.Items()["96002"], nil)
	-- a stand-in plain name (X.ItemName writes the item's base name into a record that has none) is replaced as well
	it.n = "Mistwalker Cloak"
	T.ok("the full name replaces the plain one", X.KeyNameFromInfo("96002:14322", {itemName = "Mistwalker Cloak of Frost Protection"}))
	T.check("full name", it.n, "Mistwalker Cloak of Frost Protection")
	T.ok("another full name is not replaced", not X.KeyNameFromInfo("96002:14322", {itemName = "Mistwalker Cloak of the Bandit"}))
	T.check("name kept", it.n, "Mistwalker Cloak of Frost Protection")
	T.check("no errors", #W.errors, 0)
end)
