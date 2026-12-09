-- XNAH test scenes, part 58: speed of the full scan, the auction house lists and the login (after v0.19.0). Nothing a
-- player sees may change (apart from the browse fix), so most scenes compare the new code with the old one, kept here:
--   - X.KeyFromLink reads only the link's 1st, 7th and 13th fields (one pattern, no table): the same keys as before;
--   - X.Record's crazy-price check reads the last points with patterns (X.CrazyTail): the same answer as before;
--   - X.MarketValue sorts without a Lua call per comparison when every price differs, no table per listing: the same
--     numbers and the same order of the list as before;
--   - the full scan's jobs work by the clock in the game (X.InFrame): the same saved data whatever the slices;
--   - browsing: every row once (AUCTION_HOUSE_BROWSE_RESULTS_ADDED's own rows; a row recorded this minute at the same
--     price and quantity is not recorded again) - before, each added page recorded every earlier row again and the
--     day's averages counted them twice;
--   - the rows of one item search are read once for the four parts that look at them;
--   - X.CleanBonuses only when something can have changed (the first time, after Sync accounts, after Load data);
--   - the X.SuffixKeys index follows new records; X.NameLoaded does nothing for a named, checked item;
--   - bags: no news when nothing changed; the net worth point at most every 5 minutes, and at logout;
--   - crafting: the profession is read again only on open, data source change, a new recipe or another recipe count;
--   - X.Debounce: one timer per key.
-- Every scene title starts with "perf scan 58" (node tools/test.js 58).

local G = 10000

-- [[ the old code, as it was in v0.19.0 ]]
local function oldKeyFromLink(X, link)
	if type(link) ~= "string" then return nil end
	local body = link:match("item:([%-%d:]+)")
	if not body then return nil end
	local fields = {}
	for f in (body .. ":"):gmatch("([^:]*):") do fields[#fields + 1] = f end
	local id = tonumber(fields[1])
	if not id then return nil end
	local plain = tostring(id)
	local suffix = tonumber(fields[7] or "")
	if suffix == 0 then suffix = nil end
	if suffix and X.SplitBonus(suffix) then return id .. ":" .. suffix, true end
	local bonuses = tonumber(fields[13] or "")
	if not suffix and not (bonuses and bonuses > 0) then return plain, false end
	if not X.IsGear(id) then return plain, false end
	local name = link:match("|h%[(.-)%]|h")
	local family = X.BonusOfName(name)
	if family and X.BaseName(id) ~= name then return id .. ":" .. family, true end
	return plain, true
end
local function oldCrazy(X, h, v)
	local tailText = h
	if #tailText > 400 then
		tailText = tailText:sub(-400)
		local cut = tailText:find(";", 1, true)
		tailText = cut and tailText:sub(cut + 1) or tailText
	end
	local recent = {}
	local pts = X.UnpackPoints(tailText)
	for i = #pts, math.max(1, #pts - 8), -1 do
		local pv = pts[i][3] or pts[i][2]
		if pv then recent[#recent + 1] = pv end
	end
	return #recent >= 3 and X.CrazyPrice(v, X.Median(recent)) or false
end
local function oldMarketValue(list)
	if not list or #list == 0 then return nil end
	table.sort(list, function(a, b) return a[1] < b[1] end)
	local total = 0
	for i = 1, #list do total = total + list[i][2] end
	if total <= 0 then return nil end
	local lo, hi = math.max(math.min(3, total), total * 0.15), math.max(math.min(3, total), total * 0.30)
	local taken, n, prev = {}, 0, nil
	for i = 1, #list do
		local price, count = list[i][1], list[i][2]
		if n >= lo and (n >= hi or (prev and price > prev * 1.2)) then break end
		local take = math.min(count, math.max(1, math.ceil(hi - n)))
		taken[#taken + 1] = {price, take}
		n = n + take
		prev = price
	end
	local median, c = taken[#taken][1], 0
	for _, u in ipairs(taken) do
		c = c + u[2]
		if c >= n / 2 then median = u[1] break end
	end
	local used, sum = {}, 0
	n = 0
	for _, u in ipairs(taken) do
		if u[1] >= median * 0.5 then used[#used + 1] = u n = n + u[2] sum = sum + u[1] * u[2] end
	end
	local mean = sum / n
	local var = 0
	for _, u in ipairs(used) do var = var + (u[1] - mean) ^ 2 * u[2] end
	local sd = math.sqrt(var / n)
	local s2, n2 = 0, 0
	for _, u in ipairs(used) do
		if math.abs(u[1] - mean) <= 1.5 * sd + 0.5 then s2 = s2 + u[1] * u[2] n2 = n2 + u[2] end
	end
	local mkt = n2 > 0 and s2 / n2 or mean
	return list[1][1], (math.floor(mkt + 0.5)), total, #list
end

local BRACERS, GLOVES, ELIXIR = 96501, 96502, 96503
local function bonusItems()
	W.items[BRACERS] = {name = "Tearfall Bracers", quality = 2, sell = 100, stack = 1, class = 4, subType = "Cloth"}
	W.items[GLOVES] = {name = "Gloves of Shadow Wrath", quality = 2, sell = 100, stack = 1, class = 4, subType = "Cloth"}
	W.items[ELIXIR] = {name = "Elixir of the Owl", quality = 1, sell = 10, stack = 20, class = 0}
	W.SUFFIXES[14340], W.SUFFIXES[14330], W.SUFFIXES[14322] = "of Shadow Wrath", "of the Bandit", "of Frost Protection"
end
-- the day point of an item: its n (how many observations the day's averages count)
local function dayN(X, key)
	local it = X.Items()[key]
	local pts = it and X.UnpackPoints(it.d)
	local last = pts and pts[#pts]
	return last and (last[5] or 1) or 0
end

T.scene("perf scan 58: X.KeyFromLink gives the same keys as before, on every shape of link", function()
	local X = W.start()
	bonusItems()
	local links = {}
	local function add(l) links[#links + 1] = l end
	-- the stand-in's links, both forms (the 7th field; Forever's bonus IDs)
	for _, bonusLinks in ipairs({false, true}) do
		W.bonusLinks = bonusLinks or nil
		for _, id in ipairs({2589, 2592, 15210, 15248, 6266, BRACERS, GLOVES, ELIXIR}) do
			for _, s in ipairs({0, -5, -19, 14340, 14330, 14322}) do add(W.link(id, s ~= 0 and s or nil)) end
		end
	end
	W.bonusLinks = nil
	-- by hand: short, empty, odd and broken bodies
	for _, body in ipairs({"2589", "2589:", "2589::::::", "2589::::::14340", "2589::::::-19", "2589::::::0::60",
		"15210::::::14340::60:::::::", "15210::::::14336", "15210::::::14320:::::::", "96501::::::::60:1490::1:1:13340:1:28:5251:::::",
		"96501::::::::60:1490::0:::::", "96501::::::::60:1490::2:", "1:2:3:4:5:6:7:8:9:10:11:12:13", "1:2:3:4:5:6:7:8:9:10:11:12",
		"1:2:3:4:5:6:7", "1:2:3:4:5:6", "-5::::::14340", "12-3::::::14340", ":2589", "", "::", "-", "2589::::::1-4",
		"96502::::::::60:::1:", "96503::::::::60:::1:", "96501::::::14340:::::1:5", "0", "00096501::::::::::::1"}) do
		for _, name in ipairs({"Tearfall Bracers of Shadow Wrath", "Tearfall Bracers", "Gloves of Shadow Wrath", "Elixir of the Owl", ""}) do
			add("|cff1eff00|Hitem:" .. body .. "|h[" .. name .. "]|h|r")
		end
		add("item:" .. body)
	end
	add("|cff1eff00|Hitem:96501::::::::60:::1:|h[Tearfall Bracers of Frost Protection]|h|r |Hitem:2589|h[x]|h")
	add("no link at all") add("|Hspell:1234|h[Fireball]|h")
	-- made up at random: 1-20 fields of numbers, empty or minus signs
	local rng = W.rng(58)
	local PICK = {"", "", "", "0", "1", "2", "60", "14340", "14322", "14330", "-19", "13340", "1490", "-"}
	for _ = 1, 1500 do
		local f = {tostring(({BRACERS, GLOVES, ELIXIR, 2589, 15210})[rng(1, 5)])}
		for i = 2, rng(1, 20) do f[i] = PICK[rng(1, #PICK)] end
		local names = {"Tearfall Bracers of Shadow Wrath", "Tearfall Bracers of the Bandit", "Gloves of Shadow Wrath", "Linen Cloth"}
		add("|cff1eff00|Hitem:" .. table.concat(f, ":") .. "|h[" .. names[rng(1, #names)] .. "]|h|r")
	end
	local function compare(label)
		local diff, first = 0, nil
		for _, l in ipairs(links) do
			local a1, a2 = oldKeyFromLink(X, l)
			local b1, b2 = X.KeyFromLink(l)
			if a1 ~= b1 or a2 ~= b2 then
				diff = diff + 1
				first = first or (l .. ": old " .. tostring(a1) .. "/" .. tostring(a2) .. ", new " .. tostring(b1) .. "/" .. tostring(b2))
			end
		end
		T.check("the same key and bonus flag for all " .. #links .. " links (" .. label .. ")", diff, 0)
		if first then T.note(first) end
	end
	compare("base names loaded")
	W.items[BRACERS].uncached = true -- the game has not loaded the bracers: no base name
	compare("base name not loaded")
	W.items[BRACERS].uncached = nil
	T.check("not a string: nil", X.KeyFromLink(nil), nil)
	T.check("a number: nil", X.KeyFromLink(2589), nil)
	T.check("no errors", #W.errors, 0)
end)

T.scene("perf scan 58: the crazy-price check reads the same last scans as before", function()
	local X = W.start()
	local rng = W.rng(5858)
	local b36 = X.b36
	local diff, n, first = 0, 0, nil
	local function try(h, v)
		n = n + 1
		local a, b = oldCrazy(X, h, v), X.CrazyTail(h, v)
		if a ~= b then
			diff = diff + 1
			first = first or (h .. " v=" .. tostring(v) .. ": old " .. tostring(a) .. ", new " .. tostring(b))
		end
	end
	for _ = 1, 2500 do
		local pts = {}
		local t = 29000000 + rng(0, 100000)
		local base = rng(1, 5) == 1 and rng(1, 9) or rng(50, 5000000)
		for i = 1, rng(1, 40) do
			t = t + rng(1, 600)
			local mn = rng(1, 6) == 1 and "" or b36(base * rng(1, 30) / 10)
			local mk = rng(1, 3) == 1 and "" or b36(base * rng(5, 20) / 10)
			local q = b36(rng(0, 5000))
			local p = b36(t) .. "," .. mn .. "," .. mk .. "," .. q
			local kind = rng(1, 40)
			if kind > 2 then p = p .. "," .. b36(rng(1, 300)) end
			if kind == 1 then p = p .. ",1,2" end   -- (too many fields: not a point)
			if kind == 2 then p = b36(t) .. "," .. mn end -- (too few)
			pts[#pts + 1] = p
			if rng(1, 50) == 1 then pts[#pts + 1] = "" end -- (an empty piece ";;")
		end
		local h = table.concat(pts, ";")
		local v = base * rng(1, 60) / 10
		try(h, v)
		try(h, base)
	end
	-- the 400 characters cut exactly at a point, and a point longer than 400
	local long = {}
	for i = 1, 30 do long[i] = b36(29000000 + i) .. ",zzzzzz,zzzzzz,zz,z" end
	local h = table.concat(long, ";")
	for cut = 1, 40 do try(h:sub(cut), 1) try(h:sub(cut), 2176782335) end
	try(string.rep("1", 500) .. ",2,3,4,5", 3)
	try("a,b,c,d,e;" .. string.rep("9", 395) .. ",1,1", 1)
	T.check("the same answer for " .. n .. " histories", diff, 0)
	if first then T.note(first) end
	-- and in X.Record: three crazy scans in a row are taken in the end, as before
	local key = "2589"
	local now = X.Now()
	for i = 1, 6 do X.Record(key, now - 3600 * (7 - i), 100, 100, 10, 1) end
	local before = X.Items()[key].h
	X.Record(key, now - 60, 10000, 10000, 10, 1)
	T.check("a crazy price stays out", X.Items()[key].h, before)
	X.Record(key, now - 30, 10000, 10000, 10, 1)
	T.check("twice: still out", X.Items()[key].h, before)
	X.Record(key, now, 10000, 10000, 10, 1)
	T.ok("the third time it is taken", X.Items()[key].h ~= before, X.Items()[key].h)
end)

T.scene("perf scan 58: X.MarketValue gives the same numbers and order as before", function()
	local X = W.start()
	local rng = W.rng(585858)
	local diff, n, first = 0, 0, nil
	for round = 1, 3000 do
		local list = {}
		local size = rng(1, 60) -- (up to 100: the stand-in's table.sort is the game's for those)
		local kind = round % 4
		for i = 1, size do
			local p
			if kind == 0 then p = rng(1, 100000)                          -- most prices differ
			elseif kind == 1 then p = 1000 + rng(0, 5) * 50                 -- many equal prices
			elseif kind == 2 then p = rng(1, 1000000) / rng(1, 20)          -- fractions (stacks divided)
			else p = rng(1, 3) == 1 and 1 or rng(1, 20000) end               -- silly low ones
			list[i] = {p, rng(1, 6) == 1 and rng(20, 200) or rng(1, 5), i}
		end
		local a, b = {}, {}
		for i, l in ipairs(list) do a[i] = {l[1], l[2], l[3]} b[i] = {l[1], l[2], l[3]} end
		local r1 = {oldMarketValue(a)}
		local r2 = {X.MarketValue(b)}
		n = n + 1
		local same = #r1 == #r2
		for i = 1, 4 do if r1[i] ~= r2[i] then same = false end end
		for i = 1, size do if a[i][3] ~= b[i][3] then same = false end end
		if not same then
			diff = diff + 1
			first = first or ("round " .. round .. ": old " .. table.concat(r1, "/") .. ", new " .. table.concat(r2, "/"))
		end
	end
	T.check("the same min / market value / units / auctions and list order in " .. n .. " lists", diff, 0)
	if first then T.note(first) end
	T.check("an empty list", X.MarketValue({}), nil)
	T.check("nothing", X.MarketValue(nil), nil)
	T.check("one listing", select(2, X.MarketValue({{500, 3}})), 500)
	T.check("no errors", #W.errors, 0)
end)

-- the full scan, the same input: the saved data of the stand-in (fixed slices) and with a millisecond clock (slices by
-- time, X.InFrame) - and with the old X.MarketValue / X.KeyFromLink in place
local function scanData(mode)
	local X = W.start()
	W.makeMarket(58, 300)
	W.list(2589, 50, 20, 3, "Ann")
	W.list(2589, 50, 20, 2, "Bob") -- (equal prices)
	W.list(15210, 50000, 1, 1, "Cid", 14340)
	W.list(15210, 30000, 1, 1, "Eve", -5)
	local tick = 0
	if mode == "clock" then
		-- a clock that moves on 0.3 - 2.3 ms at each look: every job's slices of varying size
		W.env.debugprofilestop = function() tick = tick + 0.3 + (tick * 7919 % 20) / 10 return tick end
	elseif mode == "old" then
		local kfl = X.KeyFromLink
		X.KeyFromLink = function(link) return oldKeyFromLink(X, link) end
		X.MarketValue = oldMarketValue
		T.ok("(the old KeyFromLink is in place)", X.KeyFromLink ~= kfl)
	end
	W.openAH()
	local t0 = W.NOW
	-- two scans a day apart (the second has history to check against); each starts at the same moment in every mode
	T.ok(mode .. ": first full scan", T.fullScan(X, true))
	W.advance(t0 + 86400 - W.NOW)
	for _, a in ipairs(W.ah) do if a.buyout and a.itemID % 3 == 0 then a.buyout = math.floor(a.buyout * 1.1) end end
	for i = #W.ah, 1, -7 do table.remove(W.ah, i) end
	T.ok(mode .. ": second full scan", T.fullScan(X, true))
	W.advance(t0 + 86400 + 600 - W.NOW)
	W.env.debugprofilestop = nil
	local r = X.Realm()
	-- (how many seconds a scan took depends on the frames: left out)
	local scans = {}
	for i, s in ipairs(r.scans) do scans[i] = {} for k, v in pairs(s) do if k ~= "secs" then scans[i][k] = v end end end
	return W.saveText({items = r.items, shape = r.shape, scans = scans, speed = r.speed}), X, tick
end
T.scene("perf scan 58: a full scan saves exactly the same data (stand-in slices, by the clock, the old code)", function()
	local plain = scanData("plain")
	local timed, _, ticks = scanData("clock")
	local old = scanData("old")
	T.ok("the clock was used", ticks > 100, ticks)
	T.ok("saved data of a full scan", #plain > 10000, #plain)
	T.check("by the clock: byte for byte the same", timed == plain, true)
	T.check("with the old KeyFromLink and MarketValue: byte for byte the same", old == plain, true)
	if timed ~= plain then
		local i = 1
		while plain:sub(i, i) == timed:sub(i, i) do i = i + 1 end
		T.note("first difference at " .. i .. ": " .. plain:sub(math.max(1, i - 80), i + 80) .. " / " .. timed:sub(math.max(1, i - 80), i + 80))
	end
	T.check("no errors", #W.errors, 0)
end)

T.scene("perf scan 58: the clock budget - a frame works pieces until X.FRAME_MS, at least / at most", function()
	local X = W.start()
	local done, calls = 0, 0
	local function work(n) calls = calls + 1 done = done + n return done >= 100000 end
	T.check("no clock (the stand-in): exactly the slice", (X.InFrame(work, 300, 10, 20, 50) and "done" or done), 300)
	local now = 0
	W.env.debugprofilestop = function() return now end
	done = 0
	local function slow(n) now = now + n * 0.5 done = done + n return false end -- 0.5 ms a row
	X.InFrame(slow, 300, 4, 8, 1000)
	T.check("by the clock: pieces of 4 until 7 ms went by", done, 16)
	done, now = 0, 0
	X.InFrame(function(n) now = now + n * 10 done = done + n return false end, 300, 4, 20, 1000)
	T.check("a slow computer: still the least", done, 20)
	done, now = 0, 0
	X.InFrame(function(n) done = done + n return false end, 300, 50, 100, 400)
	T.check("a fast computer: no more than the most", done, 400)
	done, now = 0, 0
	T.check("done in the middle: true", X.InFrame(function(n) done = done + n return done >= 30 end, 300, 10, 20, 1000), true)
	W.env.debugprofilestop = nil
end)

T.scene("perf scan 58: browsing - each row recorded once (added pages, the list again, a refresh)", function()
	local X = W.start()
	W.list(2589, 50, 20, 3, "Ann")
	W.list(2592, 70, 10, 2, "Wool")
	W.openAH()
	W.advance(2)
	local observed = 0
	local observe = X.Observe
	X.Observe = function(...) observed = observed + 1 return observe(...) end
	W.env.C_AuctionHouse.SendBrowseQuery({searchString = "cloth", sorts = {}})
	W.advance(0.6)
	T.check("first page: both rows recorded", observed, 2)
	T.check("Linen: one observation today", dayN(X, "2589"), 1)
	-- more rows come in (scrolling down): the event brings only the new ones, GetBrowseResults all of them
	W.list(4306, 150, 5, 1, "Silky")
	local silk = {itemKey = {itemID = 4306, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0}, totalQuantity = 5, minPrice = 150}
	W.browse[#W.browse + 1] = silk
	W.fire("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", {silk})
	T.check("added page: only the new row", observed, 3)
	T.check("Linen: still one observation today (it was counted again before)", dayN(X, "2589"), 1)
	T.check("Silk: recorded", X.Items()["4306"] and X.Items()["4306"].cur.min, 150)
	-- the event without its rows (a client that gives none): every row again, but those of this minute are not counted again
	W.fire("AUCTION_HOUSE_BROWSE_RESULTS_ADDED")
	T.check("without the added rows: nothing counted twice", observed, 3)
	W.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
	T.check("the same list again this minute: nothing counted twice", observed, 3)
	T.check("Linen: one observation", dayN(X, "2589"), 1)
	T.check("Silk: one observation", dayN(X, "4306"), 1)
	-- a real change in the same minute (the cheapest was bought): recorded
	W.browse[1].minPrice, W.browse[1].totalQuantity = 55, 40
	W.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
	T.check("a new price: recorded", observed, 4)
	T.check("Linen: the new lowest price", X.Items()["2589"].cur.min, 55)
	-- a minute later the same list is a new observation (as before)
	W.advance(61)
	W.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
	T.check("a minute later: every row again", observed, 7)
	-- a long list (350 rows): a little per frame, each once, then XNAH_PRICES
	local rows = {}
	for i = 1, 350 do
		local id = 70000 + i
		W.items[id] = {name = "Bulk Item " .. i, quality = 1, sell = 1, stack = 20}
		rows[i] = {itemKey = {itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0}, totalQuantity = i, minPrice = 100 + i}
	end
	local prices = 0
	X.On("XNAH_PRICES", function() prices = prices + 1 end)
	observed = 0
	W.fire("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", rows)
	T.ok("a long list: not all at once", observed < 350, observed)
	W.advance(2)
	T.check("a long list: every row, once", observed, 350)
	T.check("a long list: the last row's price", X.Items()["70350"] and X.Items()["70350"].cur.min, 450)
	T.ok("a long list: the window told", prices >= 1, prices)
	X.Observe = observe
	T.check("no errors", #W.errors, 0)
end)

T.scene("perf scan 58: the rows of one item search are read once for all four readers", function()
	local X = W.start()
	W.list(15210, 50000, 1, 4, "Cid", 14340)
	W.list(15210, 30000, 1, 3, "Eve", -5)
	W.list(2589, 50, 20, 3, "Ann")
	W.list(2589, 60, 5, 2, "Bob")
	W.openAH()
	W.advance(2)
	local A = W.env.C_AuctionHouse
	local itemCalls, comCalls = 0, 0
	local gi, gc = A.GetItemSearchResultInfo, A.GetCommoditySearchResultInfo
	A.GetItemSearchResultInfo = function(...) itemCalls = itemCalls + 1 return gi(...) end
	A.GetCommoditySearchResultInfo = function(...) comCalls = comCalls + 1 return gc(...) end
	A.SendSearchQuery(A.MakeItemKey(15210, 0, 0), {}, false)
	W.advance(1)
	T.check("gear: each of the 7 rows read once (4 readers)", itemCalls, 7)
	T.check("gear: Shadow Wrath priced", X.Items()["15210:14340"] and X.Items()["15210:14340"].cur.min, 50000)
	T.check("gear: the Monkey in the plain record", X.Items()["15210"] and X.Items()["15210"].cur.min, 30000)
	T.ok("gear: live offers (Buy.lua)", X.live and X.live["15210:14340"] ~= nil)
	T.ok("gear: sellers now (Sellers.lua)", X.SellersNow("15210") ~= nil)
	T.ok("gear: market shape sellers (Shape.lua)", X.Shape("15210:14340") ~= nil)
	A.SendSearchQuery(A.MakeItemKey(2589, 0, 0), {}, false)
	W.advance(1)
	local rowsN = #(W.commodity[2589] or {})
	T.ok("commodity: rows there", rowsN > 0, rowsN)
	T.check("commodity: each row read once (4 readers)", comCalls, rowsN)
	T.check("commodity: priced", X.Items()["2589"] and X.Items()["2589"].cur.min, 50)
	T.ok("commodity: live offers", X.live and X.live["2589"] ~= nil)
	-- a second answer for the same item: read again (never the rows of the answer before)
	W.list(2589, 40, 1, 1, "Dee")
	comCalls = 0
	A.SendSearchQuery(A.MakeItemKey(2589, 0, 0), {}, false)
	W.advance(1)
	T.ok("the next answer read again", comCalls > 0, comCalls)
	T.check("the next answer's price", X.Items()["2589"].cur.min, 40)
	A.GetItemSearchResultInfo, A.GetCommoditySearchResultInfo = gi, gc
	T.check("no errors", #W.errors, 0)
end)

T.scene("perf scan 58: X.CleanBonuses runs when something can have changed, not at every login", function()
	local X = W.start()
	bonusItems()
	local stamp = X.db.bonusClean
	T.ok("a stamp after the first login", type(stamp) == "string", stamp)
	local c, ran = X.CleanBonuses(X.db)
	T.check("nothing changed: skipped", ran, false)
	c, ran = X.CleanBonuses(X.db, true)
	T.check("forced: runs", ran, true)
	-- a record of another bonus put in by hand (XNAH never makes one): a plain login leaves it (nothing ran)
	X.Items()["96501:14330"] = {id = BRACERS, n = "Tearfall Bracers of the Bandit"}
	X = W.relog()
	T.ok("a login with nothing new: not walked", X.Items()["96501:14330"] ~= nil)
	-- Sync accounts writes XNAHDB.sync = {at, label, accounts} with the merged data: the next login cleans
	X.db.sync = {at = X.Now(), label = "wow1", accounts = {"wow1", "wow2"}}
	X.db.watch["96501:14330"] = true
	X = W.relog()
	T.check("after a sync: the other bonus dropped", X.Items()["96501:14330"], nil)
	T.check("after a sync: the plain record made from it", X.Items()["96501"] and X.Items()["96501"].id, BRACERS)
	T.check("after a sync: the tracked key re-pointed", X.db.watch["96501:14330"], nil)
	T.check("after a sync: tracked as the plain item", X.db.watch["96501"], true)
	T.ok("a new stamp", X.db.bonusClean ~= stamp, X.db.bonusClean)
	-- Load data (XNAHDB.backupLoad.t): cleans
	X.Items()["96501:14322"] = {id = BRACERS, n = "Tearfall Bracers of Frost Protection"} -- (Protection: kept)
	X.Items()["2589:-19"] = {id = 2589, n = "odd"}
	X.db.backupLoad = {t = X.Now() + 5, parts = {"prices"}}
	X = W.relog()
	T.check("after a load: the other bonus dropped", X.Items()["2589:-19"], nil)
	T.ok("after a load: Wrath / Protection kept", X.Items()["96501:14322"] ~= nil)
	-- a saved file of an older XNAH (no stamp): cleans
	X.Items()["2589:-23"] = {id = 2589, n = "odd"}
	X.db.bonusClean = nil
	X = W.relog()
	T.check("an older file: the other bonus dropped", X.Items()["2589:-23"], nil)
	T.ok("an older file: stamped now", X.db.bonusClean ~= nil)
	-- the first time ever (bonusSplit not set): runs, with the name lists
	X.db.bonusSplit = nil
	X = W.relog()
	T.check("the first time: done", X.db.bonusSplit, 1)
	T.check("no errors", #W.errors, 0)
end)

T.scene("perf scan 58: the X.SuffixKeys index follows new records", function()
	local X = W.start()
	bonusItems()
	X.Record("96501:14340", X.Now(), 50 * G, 50 * G, 1, 1, "Tearfall Bracers of Shadow Wrath", 2)
	local list = X.SuffixKeys(BRACERS)
	T.check("built: one key", list and #list, 1)
	local index = X.suffixIndex
	X.Record("96501:14322", X.Now(), 9 * G, 9 * G, 1, 1, "Tearfall Bracers of Frost Protection", 2)
	X.Record("96502:14340", X.Now(), 9 * G, 9 * G, 1, 1, nil, 2)
	X.Record("2589", X.Now(), 50, 50, 1, 1)
	T.check("not built again", X.suffixIndex == index, true)
	local function sorted(t) local c = {} for i, v in ipairs(t or {}) do c[i] = v end table.sort(c) return table.concat(c, ",") end
	T.check("the new key added", sorted(X.SuffixKeys(BRACERS)), "96501:14322,96501:14340")
	T.check("a new item's key", sorted(X.SuffixKeys(GLOVES)), "96502:14340")
	T.check("a plain record: no key", X.SuffixKeys(2589), nil)
	-- the same as built from scratch
	local kept = {[BRACERS] = sorted(X.SuffixKeys(BRACERS)), [GLOVES] = sorted(X.SuffixKeys(GLOVES))}
	X.suffixIndex = nil
	T.check("from scratch: the same (bracers)", sorted(X.SuffixKeys(BRACERS)), kept[BRACERS])
	T.check("from scratch: the same (gloves)", sorted(X.SuffixKeys(GLOVES)), kept[GLOVES])
	-- removed and made again: once
	X.Items()["96501:14322"] = nil
	X.Record("96501:14322", X.Now() + 60, 9 * G, 9 * G, 1, 1, nil, 2)
	T.check("made again: listed once", sorted(X.SuffixKeys(BRACERS)), "96501:14322,96501:14340")
	-- another realm's items: its own index
	local rk = X.realmKey
	X.realmKey = "Realm 58"
	T.check("another realm: its own keys", X.SuffixKeys(BRACERS), nil)
	X.Record("96501:14340", X.Now(), 50 * G, 50 * G, 1, 1, nil, 2)
	T.check("another realm: its new key", sorted(X.SuffixKeys(BRACERS)), "96501:14340")
	X.realmKey = rk
	T.check("back: this realm's keys", sorted(X.SuffixKeys(BRACERS)), "96501:14322,96501:14340")
	-- the game's quality reaches the new keys (X.NameLoaded)
	X.qualityOK[BRACERS] = nil
	W.items[BRACERS].quality = 3
	X.NameLoaded(BRACERS)
	T.check("quality to the new key", X.Items()["96501:14322"].q, 3)
	T.check("no errors", #W.errors, 0)
end)

T.scene("perf scan 58: X.NameLoaded does nothing for a named, checked item nobody waits for", function()
	local X = W.start()
	X.Record("2589", X.Now(), 50, 50, 1, 1, "Linen Cloth", 1)
	X.Record("2592", X.Now(), 50, 50, 1, 1)
	X.Items()["2592"].n = nil
	local C = W.env.C_Item
	local calls = 0
	local gii = C.GetItemInfo
	C.GetItemInfo = function(...) calls = calls + 1 return gii(...) end
	X.qualityOK[2589] = true
	X.nameWanted[2589] = nil
	for _ = 1, 50 do W.fire("GET_ITEM_INFO_RECEIVED", 2589, true) end
	T.check("named and checked: the game not even asked", calls, 0)
	X.nameWanted[2589] = true
	W.fire("GET_ITEM_INFO_RECEIVED", 2589, true)
	T.check("waited for: handled", calls, 1)
	T.check("waited for: no longer", X.nameWanted[2589], nil)
	X.qualityOK[2592] = true
	W.fire("GET_ITEM_INFO_RECEIVED", 2592, true)
	T.check("no name yet: filled in", X.Items()["2592"].n, "Wool Cloth")
	C.GetItemInfo = gii
end)

T.scene("perf scan 58: bags - no news when nothing changed; net worth at most every 5 minutes and at logout", function()
	local X = W.start()
	W.fill(0, {{2589, 20}, {2592, 5}})
	W.advance(20) -- (the login's own pricing: the next comes 5 minutes later at the earliest)
	local inv, worth = 0, 0
	X.On("XNAH_INVENTORY", function() inv = inv + 1 end)
	local rw = X.RecordWorth
	X.RecordWorth = function(...) worth = worth + 1 return rw(...) end
	for _ = 1, 10 do W.fire("BAG_UPDATE_DELAYED") W.advance(5) end
	T.check("bags as they were: no XNAH_INVENTORY", inv, 0)
	T.check("bags as they were: no net worth pricing", worth, 0)
	W.advance(300)
	-- a real change: told at once, priced 3 s later (the first in 5 minutes)
	W.fill(0, {{2589, 25}, {2592, 5}})
	W.fire("BAG_UPDATE_DELAYED")
	W.advance(5)
	T.check("a change: XNAH_INVENTORY", inv, 1)
	T.check("a change: priced", worth, 1)
	T.check("the bags saved", X.db.chars[X.CharKey()].bags["2589"], 25)
	-- more changes in the next minutes: told each time, priced once when the 5 minutes are up
	for i = 1, 5 do
		W.fill(0, {{2589, 25 + i}, {2592, 5}})
		W.fire("BAG_UPDATE_DELAYED")
		W.advance(30)
	end
	T.check("5 more changes: told each time", inv, 6)
	T.check("within 5 minutes: not priced again yet", worth, 1)
	W.advance(200)
	T.check("after 5 minutes: priced once", worth, 2)
	-- a change, then logout before the 5 minutes: written at logout
	W.fill(0, {{2589, 99}, {2592, 5}})
	W.fire("BAG_UPDATE_DELAYED")
	W.advance(5)
	T.check("waiting", worth, 2)
	W.fire("PLAYER_LOGOUT")
	T.check("written at logout", worth, 3)
	W.fire("PLAYER_LOGOUT")
	T.check("nothing waiting: not again", worth, 3)
	-- the point: the same value as pricing the character on its own
	local c = X.db.chars[X.CharKey()]
	local pts = X.WorthHistory(X.CharKey())
	T.check("the net worth point = this character's worth", pts[#pts] and pts[#pts][2], X.Round(X.CharWorth(c)))
	X.RecordWorth = rw
	T.check("no errors", #W.errors, 0)
end)

T.scene("perf scan 58: crafting - the profession read again only when its recipes can have changed", function()
	local X = W.start()
	W.recipes[3275] = {name = "Linen Bandage", out = 1251, qMin = 1, qMax = 1, reagents = {{2589, 1}}, learned = true, prof = "First Aid"}
	W.recipes[3276] = {name = "Heavy Linen Bandage", out = 2581, qMin = 1, qMax = 1, reagents = {{2589, 2}}, learned = true, prof = "First Aid"}
	W.items[1251] = {name = "Linen Bandage", quality = 1, sell = 1, stack = 20}
	W.items[2581] = {name = "Heavy Linen Bandage", quality = 1, sell = 1, stack = 20}
	local reads = 0
	X.On("XNAH_RECIPES", function() reads = reads + 1 end)
	W.openProfession("First Aid")
	W.advance(3)
	T.check("opened: read", reads, 1)
	for _ = 1, 5 do W.fire("TRADE_SKILL_LIST_UPDATE") W.advance(2) end
	T.check("a craft / skill-up (the same list): not read again", reads, 1)
	W.recipes[3277] = {name = "Wool Bandage", out = 3530, qMin = 1, qMax = 1, reagents = {{2592, 1}}, learned = true, prof = "First Aid"}
	W.items[3530] = {name = "Wool Bandage", quality = 1, sell = 1, stack = 20}
	W.fire("TRADE_SKILL_LIST_UPDATE")
	W.advance(2)
	T.check("one more recipe: read", reads, 2)
	T.ok("the new recipe known", X.db.recipes[3277] ~= nil)
	W.fire("NEW_RECIPE_LEARNED", 3277)
	W.advance(2)
	T.check("a recipe learned: read", reads, 3)
	W.fire("TRADE_SKILL_DATA_SOURCE_CHANGED")
	W.advance(2)
	T.check("data source changed: read", reads, 4)
	W.closeProfession()
	W.openProfession("First Aid")
	W.advance(3)
	T.check("opened again: read", reads, 5)
	T.check("no errors", #W.errors, 0)
end)

T.scene("perf scan 58: X.Debounce keeps one timer per key", function()
	local X = W.start()
	W.advance(30)
	local ran, last = 0, nil
	local after, timers = W.env.C_Timer.After, 0
	W.env.C_Timer.After = function(...) timers = timers + 1 return after(...) end
	for i = 1, 200 do
		X.Debounce("perf 58", 1, function() ran = ran + 1 last = i end)
		W.advance(0.05)
	end
	W.env.C_Timer.After = after
	T.ok("200 calls in 10 s: a timer about once a second, not 200", timers <= 30, timers)
	T.check("not run while called", ran, 0)
	W.advance(0.9)
	T.check("not before a second after the last call", ran, 0)
	W.advance(0.2)
	T.check("run once, a second after the last call", ran, 1)
	T.check("the last call's function", last, 200)
	-- a shorter wait after a longer one: runs at the shorter time
	X.Debounce("perf 58b", 10, function() ran = ran + 10 end)
	X.Debounce("perf 58b", 0.5, function() ran = ran + 100 end)
	W.advance(0.6)
	T.check("the shorter wait wins", ran, 101)
	W.advance(10)
	T.check("and nothing more", ran, 101)
	-- called again from inside its own function: a new one
	X.Debounce("perf 58c", 0.5, function() ran = ran + 1000 X.Debounce("perf 58c", 0.5, function() ran = ran + 1000 end) end)
	W.advance(1.2)
	T.check("again from inside: both", ran, 2101)
end)
