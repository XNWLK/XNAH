-- XNAH test scenes, part 59: less memory and fewer full redos (after v0.19.0, Xn picked both).
-- Memory: the Market rows (small now: their numbers in the array part of each row), the numbers of every item
-- (X.statsCache), the Trends slow-items numbers and the item groups are let go UI.FREE_AFTER seconds after the window
-- closed (never while it is shown, the auction house is open or a job runs); the pages come back the same.
-- Fewer redos: XNAH_PRICES "few" + keys (a browse, an item search, a vendor) works out only those Market rows (every
-- other row the same table as before, the sort and the tiles as after a full redo); the Trends pages and Moves with wait
-- for a full scan, a new day or a filter / picker change; a vendor visit with the same prices fires nothing.
-- Every scene title starts with "perf memory 59" (node tools/test.js 59).

local DAY = 86400
local BASE = 590000
local N = 700 -- more than the 400 rows a column is sorted at once: the sorting goes over several frames
local ZEBRA = {599001, 599002, 599003} -- items with a history that a browse for "zebra" finds
local NEW_ID = 599004                  -- "Zebra Tail": listed, never seen before the browse

local function idle(X, limit)
	return W.waitFor(function() return X.JobList() == "nothing" end, limit or 300)
end

-- N items with 5 days of prices (rising, falling, flat), some sold out, some old; the zebra items the same way
local function bulk(X)
	local now = X.Now()
	local function add(id, name, i)
		W.items[id] = {name = name, quality = i % 4, sell = 1, stack = 20, class = 7, subType = "Cloth"}
		local key = tostring(id)
		local base = 100 + (i % 9) * 37
		local slope = ((i % 3) - 1) * 0.04
		local old = i % 11 == 0
		for d = 5, old and 4 or 1, -1 do
			local p = math.floor(base * (1 + slope * (6 - d)))
			X.Record(key, now - d * DAY, p, p, 10 + i % 5, 2, name, i % 4)
		end
		if not old then
			local qty = (i % 7 == 0) and 0 or 12 + i % 6
			X.Record(key, now - 120, base, base + i % 3, qty, qty > 0 and 2 or 0, name, i % 4)
		end
	end
	for i = 1, N do add(BASE + i, "Bulk Thing " .. (i % 50), i) end
	for i, id in ipairs(ZEBRA) do add(id, "Zebra Fang " .. i, i + 3) end
	W.items[NEW_ID] = {name = "Zebra Tail", quality = 1, sell = 1, stack = 20, class = 7, subType = "Cloth"}
	X.Fire("XNAH_PRICES")
end
-- the auction house for the browse: the zebra items at new prices, and the new one
local function zebraAH()
	W.ah = {}
	W.list(ZEBRA[1], 90, 5, 2)
	W.list(ZEBRA[2], 5000, 1, 1)
	W.list(ZEBRA[3], 333, 3, 1)
	W.list(NEW_ID, 777, 2, 1)
end
-- a browse search the way the game's Search button sends one; its answer, then XNAH_PRICES 0.5 s after it
local function browse(text)
	W.env.C_AuctionHouse.SendBrowseQuery({searchString = text, sorts = {}})
	W.advance(0.6)
	W.advance(0.6)
end

local function open(X, view)
	X.UI.Open(view)
	idle(X)
	X.UI.Refresh(true)
	idle(X)
	return X.UI.tabs[view].panel
end
local function sortBy(X, tbl, i, desc)
	for _ = 1, 2 do
		if tbl.sortCol == i and tbl.sortDesc == desc then break end
		tbl.headerButtons[i]:Click("LeftButton")
	end
	return idle(X)
end
local FIELDS = {"name", "id", "q", "min", "mkt", "vs", "trend", "vol", "supply", "qty7", "days", "qty", "t", "stale", "mv", "ms"}
-- every row's numbers as one text (by item key), the order of the keys, the tiles
local function snap(list)
	local lines = {}
	for i, r in ipairs(list) do
		local parts = {r.key}
		for _, f in ipairs(FIELDS) do
			local v = r[f]
			parts[#parts + 1] = type(v) == "number" and string.format("%.6g", v) or tostring(v)
		end
		lines[i] = table.concat(parts, "|")
	end
	table.sort(lines)
	return table.concat(lines, "\n")
end
local function keysOf(list)
	local k = {}
	for i, r in ipairs(list) do k[i] = r.key end
	return table.concat(k, ",")
end
local function tilesOf(p)
	local t = {}
	for _, i in ipairs({1, 2, 4, 5, 6}) do t[#t + 1] = tostring(p.tiles[i].value:GetText()) .. "/" .. tostring(p.tiles[i].sub:GetText()) end
	return table.concat(t, " ")
end
-- the plain sort the Market view must match (equal values by item key, no value last)
local function plainOrder(list, f, desc)
	local vals, out = {}, {}
	for i, r in ipairs(list) do vals[r] = f(r) out[i] = r end
	table.sort(out, function(a, b)
		local va, vb = vals[a], vals[b]
		if va == vb then return a.key < b.key end
		if va == nil then return false end
		if vb == nil then return true end
		if desc then return va > vb end
		return va < vb
	end)
	return out
end
local function setText(set)
	local k = {}
	for key in pairs(set or {}) do k[#k + 1] = key end
	table.sort(k)
	return table.concat(k, ",")
end
local function indexText(res)
	if not res or not res.index then return "none" end
	local parts = {}
	for _, P in ipairs({7, 30}) do
		local idx = res.index[P]
		parts[#parts + 1] = P .. ":" .. tostring(idx and idx.basket)
		for _, pt in ipairs(idx and idx.all or {}) do parts[#parts + 1] = string.format("%.4f", pt[2] or 0) end
	end
	return table.concat(parts, " ") .. " left " .. tostring(res.left)
end

T.scene("perf memory 59: the big lists are let go a while after the window closed; the pages are the same again", function()
	local X = W.start()
	bulk(X)
	local UI = X.UI
	local p = open(X, "market")
	T.check("every row shown", #p.tbl.items, N + 3)
	local rows1, order1, tiles1 = snap(p.tbl.items), keysOf(p.tbl.items), tilesOf(p)
	open(X, "trends")
	W.click("Market index", UI.tabs.trends.panel)
	idle(X)
	UI.Refresh(true)
	idle(X)
	local idx1 = indexText((X.TrendsData()))
	T.ok("the index was worked out", idx1 ~= "none", idx1)
	T.ok("numbers of every item kept while open", next(X.statsCache) ~= nil)
	local freed = UI.freed
	UI.Frame():Hide()
	W.advance(UI.FREE_AFTER - 10)
	T.check("not before FREE_AFTER seconds", UI.freed, freed)
	T.ok("the rows are still there", #p.tbl.items > 0)
	W.advance(20)
	T.check("let go after FREE_AFTER seconds", UI.freed, freed + 1)
	T.ok("numbers of every item: let go", next(X.statsCache) == nil)
	T.check("Market rows: let go", #p.tbl.items, 0)
	T.ok("tooltip numbers still there cold", X.Stats(tostring(BASE + 5)) ~= nil)
	-- open again: the same rows, order and tiles
	p = open(X, "market")
	T.check("again: every row", #p.tbl.items, N + 3)
	T.check("again: the same numbers in every row", snap(p.tbl.items), rows1)
	T.check("again: the same order", keysOf(p.tbl.items), order1)
	T.check("again: the same tiles", tilesOf(p), tiles1)
	-- the Trends pages: the slow-items numbers are worked out again (a redo after the filter changed back and forth)
	open(X, "trends")
	T.check("again: the index kept", indexText((X.TrendsData())), idx1)
	X.TrendsFilterChanged()
	UI.Refresh(true)
	idle(X)
	T.check("again: the index worked out from nothing is the same", indexText((X.TrendsData())), idx1)
	T.ok("the item groups again", select(3, X.ItemGroup(tostring(BASE + 1))) == "Trade Goods")

	-- opened again before the time: the wait starts again at the next close
	UI.Frame():Hide()
	W.advance(100)
	UI.Open("market")
	W.advance(50)
	UI.Frame():Hide()
	freed = UI.freed
	W.advance(UI.FREE_AFTER - 50)
	T.check("opened in between: the first wait does not count", UI.freed, freed)
	W.advance(60)
	T.check("opened in between: let go after its own wait", UI.freed, freed + 1)

	-- not while the auction house is open (the window closed by hand beside it)
	open(X, "market")
	W.openAH()
	W.advance(1)
	UI.Frame():Hide()
	freed = UI.freed
	W.advance(UI.FREE_AFTER + 120)
	T.check("auction house open: kept", UI.freed, freed)
	T.ok("auction house open: rows kept", #p.tbl.items > 0)
	W.closeAH()
	W.advance(UI.FREE_RETRY + 5)
	T.check("auction house closed: let go", UI.freed, freed + 1)

	-- not while a job runs
	open(X, "market")
	UI.Frame():Hide()
	local busy = true
	X.Job("test: busy", function() return not busy end)
	freed = UI.freed
	W.advance(UI.FREE_AFTER + 60)
	T.check("a job running: kept", UI.freed, freed)
	busy = false
	W.advance(UI.FREE_RETRY + 5)
	T.check("the job done: let go", UI.freed, freed + 1)
	p = open(X, "market")
	T.check("and again the same rows", snap(p.tbl.items), rows1)
end)

T.scene("perf memory 59: a browse works out only its items' Market rows; every other row, the sort and the tiles stay right", function()
	local X = W.start()
	bulk(X)
	zebraAH()
	W.openAH()
	W.advance(1)
	local p = open(X, "market")
	local tbl = p.tbl
	T.check("every row shown", #tbl.items, N + 3)
	T.ok("sorted by Cheapest, lowest first", sortBy(X, tbl, 2, false))
	local before = {}
	for _, r in ipairs(tbl.items) do before[r.key] = r end
	-- which items' numbers are read while the browse is worked in
	local function keyOfRecord(it)
		if type(it) ~= "table" then return tostring(it) end
		for k, v in pairs(X.Items()) do if v == it then return k end end
		return "?"
	end
	local real, read = X.Stats, {}
	X.Stats = function(k, ...)
		read[#read + 1] = k
		return real(k, ...)
	end
	local fired = {}
	X.On("XNAH_PRICES", function(kind, keys) fired[#fired + 1] = {kind = kind, keys = keys} end)
	browse("zebra")
	X.UI.Refresh(true)
	idle(X)
	X.Stats = real
	T.check("one XNAH_PRICES", #fired, 1)
	T.check("kind few", fired[1] and fired[1].kind, "few")
	T.check("its keys: the items the browse showed", setText(fired[1] and fired[1].keys), "599001,599002,599003,599004")
	local others = {}
	for _, k in ipairs(read) do
		local key = keyOfRecord(k)
		if not (fired[1] and fired[1].keys[key]) then others[#others + 1] = key end
	end
	T.check("only those items' rows worked out again", #others, 0)
	T.check("the new item is a row too", #tbl.items, N + 4)
	local same, new = 0, {}
	for _, r in ipairs(tbl.items) do
		if before[r.key] == r then same = same + 1 else new[r.key] = r end
	end
	T.check("every other row kept as it was", same, N)
	T.check("the browsed rows are new", setText(new), "599001,599002,599003,599004")
	T.check("its new cheapest price", new["599001"] and new["599001"].min, 90)
	T.check("the new item's price", new["599004"] and new["599004"].min, 777)
	local want = plainOrder(tbl.items, tbl.columns[2].sort, false)
	T.check("the sort by Cheapest is right", keysOf(tbl.items), keysOf(want))
	local rowsFew, orderFew, tilesFew = snap(tbl.items), keysOf(tbl.items), tilesOf(p)
	-- the same as working out every row again
	X.Fire("XNAH_PRICES")
	X.UI.Refresh(true)
	idle(X)
	T.check("full redo: the same numbers in every row", snap(tbl.items), rowsFew)
	T.check("full redo: the same order", keysOf(tbl.items), orderFew)
	T.check("full redo: the same tiles", tilesOf(p), tilesFew)
	-- the other columns sort right after a few rows changed
	browse("zebra fang 2")
	X.UI.Refresh(true)
	idle(X)
	for _, ci in ipairs({3, 5, 9}) do
		for _, desc in ipairs({true, false}) do
			sortBy(X, tbl, ci, desc)
			want = plainOrder(tbl.items, tbl.columns[ci].sort, desc)
			T.check("sort by " .. tbl.columns[ci][1] .. (desc and " (down)" or " (up)"), keysOf(tbl.items), keysOf(want))
		end
	end
	-- many items at once (more than a quarter of the rows): every row again, the same result
	local many = {}
	for i = 1, 300 do many[tostring(BASE + i)] = true end
	X.Fire("XNAH_PRICES", "few", many)
	X.UI.Refresh(true)
	idle(X)
	T.check("many: still every row", #tbl.items, N + 4)
	-- a Market view never built: the keys wait, nothing breaks
	X.UI.Frame():Hide()
end)

T.scene("perf memory 59: the Trends pages and Moves with are not worked out again after a browse; after a full scan, a new day or a filter change they are", function()
	local X = W.start()
	bulk(X)
	zebraAH()
	for i = 1, 40 do W.list(BASE + i, 150 + i, 2, 1) end
	local builds, related = 0, 0
	local realB, realR = X.TrendsBuilder, X.RelatedBuilder
	X.TrendsBuilder = function(...) builds = builds + 1 return realB(...) end
	X.RelatedBuilder = function(...) related = related + 1 return realR(...) end
	W.openAH()
	W.advance(1)
	open(X, "trends")
	W.click("Market index", X.UI.tabs.trends.panel)
	idle(X)
	X.UI.Refresh(true)
	idle(X)
	T.ok("the index was worked out", builds >= 1, builds)
	X.Related(tostring(BASE + 1), 30)
	idle(X)
	local _, busy = X.Related(tostring(BASE + 1), 30)
	T.check("moves with: kept", busy, false)
	local b0, r0 = builds, related
	browse("zebra")
	X.UI.Refresh(true)
	idle(X)
	T.ok("the browse was recorded", X.Items()[tostring(NEW_ID)] ~= nil)
	T.check("browse: the index not worked out again", builds, b0)
	X.Related(tostring(BASE + 1), 30)
	T.check("browse: moves with not worked out again", related, r0)
	-- an item search (the tracked items scan: one search per item)
	X.SetWatched(tostring(ZEBRA[2]), true)
	T.ok("tracked items scan", X.ScanItems())
	W.waitFor(function() return X.scan.state == "idle" end, 60)
	W.advance(1)
	X.UI.Refresh(true)
	idle(X)
	T.check("item search: the index not worked out again", builds, b0)
	-- a vendor visit
	W.openMerchant("Supplies", {{itemID = ZEBRA[3], price = 40, stackCount = 1, numAvailable = -1}})
	W.advance(1)
	W.closeMerchant()
	X.UI.Refresh(true)
	idle(X)
	T.check("vendor: the index not worked out again", builds, b0)
	-- a full scan: again
	T.ok("full scan", T.fullScan(X, true))
	X.UI.Refresh(true)
	idle(X)
	T.ok("full scan: the index worked out again", builds > b0, builds)
	X.Related(tostring(BASE + 1), 30)
	idle(X)
	T.ok("full scan: moves with worked out again", related > r0, related)
	-- a filter change, the picker, the slow items limit: again
	local b1 = builds
	X.TrendsSetTrashGreens(false)
	X.UI.Refresh(true)
	idle(X)
	T.ok("filter change: again", builds > b1, builds)
	local b2 = builds
	X.TrendsSetPicker({from = 5, to = 60})
	X.UI.Refresh(true)
	idle(X)
	T.ok("picker change: again", builds > b2, builds)
	local b3 = builds
	X.TrendsSetSlowGold(25)
	X.UI.Refresh(true)
	idle(X)
	T.ok("slow items limit: again", builds > b3, builds)
	-- a new day: again
	local b4, r4 = builds, related
	W.advance(DAY)
	X.UI.Refresh(true)
	idle(X)
	T.ok("new day: the index again", builds > b4, builds)
	X.Related(tostring(BASE + 1), 30)
	T.ok("new day: moves with again", related > r4, related)
	W.closeAH()
end)

T.scene("perf memory 59: a vendor visit with unchanged prices fires nothing; a new price fires once with that item", function()
	local X = W.start()
	local fired = {}
	X.On("XNAH_PRICES", function(kind, keys) fired[#fired + 1] = {kind = kind, keys = keys} end)
	local list = {{itemID = 3371, price = 20, stackCount = 5, numAvailable = -1},
		{itemID = 2320, price = 10, stackCount = 1, numAvailable = -1}}
	W.openMerchant("Supplies", list)
	W.advance(1)
	T.check("first visit: one XNAH_PRICES", #fired, 1)
	T.check("first visit: few", fired[1] and fired[1].kind, "few")
	T.check("first visit: both items", setText(fired[1] and fired[1].keys), "2320,3371")
	T.check("vendor price per one", X.VendorBuy(3371), 4)
	W.fire("MERCHANT_UPDATE")
	W.advance(1)
	T.check("MERCHANT_UPDATE, same prices: nothing", #fired, 1)
	W.closeMerchant()
	W.openMerchant("Supplies", list)
	W.advance(1)
	W.fire("MERCHANT_UPDATE")
	W.advance(1)
	T.check("second visit, same prices: nothing", #fired, 1)
	W.closeMerchant()
	-- another vendor at the same price: nothing either; a dearer one: nothing (the cheaper is kept)
	W.openMerchant("Other Supplies", {{itemID = 2320, price = 10, stackCount = 1, numAvailable = -1},
		{itemID = 3371, price = 30, stackCount = 5, numAvailable = -1}})
	W.advance(1)
	W.closeMerchant()
	T.check("other vendors, same or dearer: nothing", #fired, 1)
	T.check("the cheaper price kept", X.VendorBuy(3371), 4)
	-- a new price: one, with only that item
	list[2].price = 8
	W.openMerchant("Supplies", list)
	W.advance(1)
	T.check("a new price: one more", #fired, 2)
	T.check("a new price: few", fired[2] and fired[2].kind, "few")
	T.check("a new price: only that item", setText(fired[2] and fired[2].keys), "2320")
	T.check("the new price kept", X.VendorBuy(2320), 8)
	-- limited stock where it was unlimited: news too
	W.closeMerchant()
	list[1].numAvailable = 3
	W.openMerchant("Supplies", list)
	W.advance(1)
	T.check("limited stock now: one more", #fired, 3)
	T.check("limited stock: that item", setText(fired[3] and fired[3].keys), "3371")
	W.closeMerchant()
end)
