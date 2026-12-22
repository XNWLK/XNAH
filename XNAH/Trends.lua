-- Trends: the numbers behind the Trends view - a market index (is the whole auction house getting cheaper or
-- pricier?), the same per item group, the sums of each group (items, units and gold listed, supply), how full the
-- auction house is over time (from the full scans), and what changed in a period (risers, fallers, sold out). The
-- pages are in UITrendsIndex.lua, UITrendsGroups.lua, UITrendsSize.lua and UITrendsChanges.lua; the item picker bar
-- above them in UITrends.lua.
--
-- [[ the market index ]] like a stock index, 100 at the start of the period:
--   The basket = every item with a price near the start of the period and at least `minSamples` days of prices in
--   it. Each item's price on a day is compared with its own price at the start (a ratio: 1.1 = 10% dearer). The index
--   of a day is the typical ratio of the basket: the 10% highest and the 10% lowest ratios are left out (so a few odd
--   items cannot swing it) and the rest averaged the way growth is averaged (a geometric mean: +100% and -50% cancel
--   out), times 100. 103 = the typical item costs 3% more than at the start.
--   Prices are the day's market value (else the lowest price) from the day history; a day with no price keeps the
--   price before it. Before an item's first price in the period its ratio counts as 1 (no change). A day price far off
--   the item's typical price (X.CrazyPrice) is skipped; ratios are held between 0.2 and 5.
--   When the history is younger than the period, the period starts at the oldest day XNAH has.
--   Lines per item group (X.ItemGroup): the same, only for the items of that group (at least 3 items).
-- [[ the smart filter ]] (X.TrendsLeaveOut is the one rule, every page uses it) in two parts, each on by default:
--   setting trendsFilter (Settings, "Trends: leave out grey items and white gear"): grey items; white weapons and armour.
--   setting trendsTrashGreens (tick box "Filter out trash greens" in the picker row, after v0.17.0, Xn): green weapons
--   and armour except the "of ... Wrath" and "of ... Protection" ones (of Shadow Wrath, of Fire Protection ...).
--   setting trendsSlow (tick box "Filter out slow items" in the picker bar's second row, after v0.18.0, Xn): items sure
--   to trade under trendsSlowGold (default 10) gold a day - usual price x sells a day (X.TrendsTrade, "slow items" below).
--   Left out of every Trends page that works per item (Market index, Item groups, What changed). Everything else stays:
--   white and green trade goods, cloth, herbs, potions, recipes, blue and better. (The Auction house size page counts
--   whole full scans, which cannot be split per item.)
-- [[ shorter names ]] (setting trendsShortNames, tick box "Shorten names" in the picker row, after v0.17.0, Xn: "all i
--   care about is 'X of shadow wrath'"): the item rows of the Trends lists show a Wrath / Protection item by its bonus
--   alone, "... of Shadow Wrath" (X.TrendsItemName, X.BonusPart in Data.lua); the icon in front stays, the full name is
--   on the row's hover. Everything else keeps its full name. Sorting by the Item column goes by the text shown (the
--   items of one bonus together, by full name: X.TrendsItemSort).
--   An item whose quality the game has not confirmed yet goes by the quality its link showed at the scan; with no
--   quality at all it is kept (nothing is left out on a guess) and the game is asked for it. When such an item's quality
--   comes in different, the pages are worked out again once (5 seconds after the last one came in, not for each item).
-- [[ the item picker ]] (the bar above the Trends pages, UITrends.lua; settings trendsCat, trendsLvlFrom, trendsLvlTo,
--   trendsNoLevel) narrows the same pages to one kind of item and / or a level range:
--   Category: the game's item class and subclass (C_Item.GetItemInfoInstant: known at once for every item, the same as
--   the Item groups page, X.ItemGroup). Setting trendsCat = "" (all), "7" (a whole class) or "7:5" (class:subclass).
--   Level: the REQUIRED level (C_Item.GetItemInfo's 5th return, the same number the auction house's own level filter
--   uses), not the item level. 0 = that end open ("from 40" = 40 and up). Items without a required level (cloth, herbs,
--   ore, most reagents and recipes: required level 0, or 1 for anything but weapons and armour) count as "no level":
--   kept while trendsNoLevel is on (default), else left out. An item the game has not loaded yet (no level known): kept,
--   and when its level comes in (GET_ITEM_INFO_RECEIVED) outside the range the pages are worked out again once, 5 s
--   after the last one (X.Debounce "trends picker").
--   Order per item: category, then the smart filter, then the level (the level needs the item loaded). Results count
--   the items outside the picker in `outside` (left out by the smart filter: `left`, as before).
-- Group keys: "Trade Goods" = a whole group; "Trade Goods/Cloth" = a subgroup; "Armor/" = the items of a group that
-- have no subgroup (only used inside).
--
-- Functions:
--   X.TrendsGroupKeys(key) -> group key, leaf key of an item ("Trade Goods", "Trade Goods/Cloth")
--   X.TrendsGroupName(gk) -> name, parent group name (nil for a whole group); X.TrendsGroupLabel(gk) -> a short label
--   X.TrendsTypical(ratios) -> the index value (100 x the typical ratio) of a list of ratios
--   X.TrendsBuilder(opts) -> builder: B.pre(key, it), B.setup(), B.add(key, it), B.finishStep() -> true when done,
--     B.result = {index = {[days] = period result}, groups = {[gk] = sums}, today, first}
--     opts = {periods = {7, 30, ...}, groups = true, today = day number, now = seconds, minSamples}
--     period result = {P, start, days, step, all = {{t, v}}, lines = {[gk] = {{t, v}}}, n = {[gk] = items}, basket,
--       rising, falling, now (index today), last = {[gk] = value today}, items = {{key, g, leaf, r, base, now}}}
--     group sums = {items, units, gold (units x market value), now7, then7 (units now / 7 days ago of the items known then),
--       supply (% change of those units), listed (items listed now)}
--   X.TrendsRun(opts, items) -> the same result at once (small data and the tests)
--   X.TrendsData(periods) -> result, busy, progress: the index and group sums of this realm, worked out a little per
--     frame (X.Job) and kept until new prices or a new day. result may be the older one while busy; nil at first.
--   X.TrendsChangesBuilder(from, now) / X.TrendsChangesRun(from, now, items) / X.TrendsChanges(kind, from) -> lists
--     {risers, fallers, soldOut, from, first (oldest time seen), seen (items seen since from), tooYoung}
--   X.TrendsSize(scans) -> the size of the auction house over time (from full scans) and a weekday / hour pattern
--   X.TrendsLeaveOut(key, it) -> nil (kept) or why: "grey", "white gear", "green gear" (the rule, settings not looked at)
--   X.TrendsKeep(key, it) -> true when the Trends pages use the item (always with both filter settings off)
--   X.TrendsFilterOn() -> false or {basic, greens}; X.TrendsFilterChanged() (a setting changed: the pages are worked out
--   again); X.TrendsSetTrashGreens(on), X.TrendsSetShortNames(on), X.TrendsShortOn() (the picker row's tick boxes)
--   X.TrendsLeftText(left, leftBy) -> "12 grey items and white gear left out, 34 trash greens left out, 5 slow items left
--   out" or ""; X.TrendsShowing() -> picked text, {filter parts on} (the picker bar's note)
--   Slow items: X.TrendsTrade(key, it) -> nil or {gold, high, rate, usual, how, days / hours, units, own};
--   X.TrendsSlow(key, it, limit) -> true or nil; X.TrendsSlowGold(); X.TrendsSetSlow(on), X.TrendsSetSlowGold(gold)
--   X.TrendsItemName(key) -> shown, full, cut, quality; X.TrendsItemSort(key) (the Item columns of the Trends lists)
--   X.TrendsFilterNote(sep) -> sep .. the filter's (and the picker's) sentence for hovers, or "" with both off
--   results: B.result.left / C.left = items left out by the filter, .leftBy = {[why] = items}; .outside = items outside
--     the item picker
--   The picker: X.TrendsPicker() -> {on, cat, c, s, lvl, from, to, noLevel} (the settings, read once per pass);
--   X.TrendsSkip(key, it, P, filterOn) -> nil (used) or "picker" / "filter", why (filter: X.TrendsLeaveOut's word, or
--   "slow", checked last); X.TrendsPickOut(key, it) -> nil or "category" / "level" / "no level" (the picker alone);
--   X.TrendsLevelOf(id) -> required level (0 = none) or nil (not loaded yet); X.TrendsSetPicker({cat, from, to,
--   noLevel}) (changes = the pages redo); X.TrendsCatName(cat);
--   X.TrendsCategories() -> {{cat, name, n, subs = {{cat, name, n}}}} of the items known; X.TrendsPickerText() ->
--   "Armor: Cloth, level 40-60" or ""; X.TrendsOutsideText(outside) -> "showing only ... (N other items not shown)"
local ADDON, X = ...

local DAY = 86400
local LOG_MIN, LOG_MAX = math.log(0.2), math.log(5)
local TRIM = 0.1        -- this share of the ratios is left out at each end
local MIN_GROUP = 3     -- a group line needs this many items
local LIST_CAP = 200    -- the longest list of What changed
local CHANGE_MIN = 0.10 -- a riser / faller moved at least 10%

X.TRENDS_PERIODS = {7, 30, 90, 365}
-- the line hovers add while the smart filter is on (sep goes before it: "\n" or " "), and the item picker's while it
-- picks something
local FILTER_NOTE = "Grey items and white weapons and armour are left out (setting in Settings)."
local GREENS_NOTE = "Green weapons and armour are left out except \"of ... Wrath\" and \"of ... Protection\" items " ..
	"(tick box \"Filter out trash greens\" above the page)."
function X.TrendsFilterNote(sep)
	local out = ""
	local S = X.S()
	if S.trendsFilter ~= false then out = (sep or "\n") .. FILTER_NOTE end
	if S.trendsTrashGreens ~= false then out = out .. (sep or "\n") .. GREENS_NOTE end
	if S.trendsSlow ~= false then
		out = out .. (sep or "\n") .. "Slow items are left out: under " .. X.Num(X.TrendsSlowGold()) .. "g traded a day " ..
			"(usual price x sells a day; tick box \"Filter out slow items\" above the page)."
	end
	local picked = X.TrendsPickerText and X.TrendsPickerText() or ""
	if picked ~= "" then
		out = out .. (sep or "\n") .. "The item picker above the page counts only: " .. picked .. "."
	end
	return out
end

-- [[ groups ]]
function X.TrendsGroupKeys(key)
	local _, _, g, s = X.ItemGroup(key)
	g = g or "Other"
	return g, g .. "/" .. (s or "")
end
-- "Trade Goods" -> "Trade Goods", nil; "Trade Goods/Cloth" -> "Cloth", "Trade Goods"
function X.TrendsGroupName(gk)
	local g, s = tostring(gk):match("^(.-)/(.*)$")
	if not g then return gk, nil end
	if s == "" then return g, nil end
	return s, g
end
-- a short label for a legend: the group, a trade goods subgroup by its own name ("Cloth"), else "Armor: Cloth"
function X.TrendsGroupLabel(gk)
	if gk == "all" then return "All items" end
	local name, parent = X.TrendsGroupName(gk)
	if not parent or parent == "Trade Goods" then return name end
	return parent .. ": " .. name
end

-- [[ the typical ratio ]] list = log ratios (sorted here, in place); the middle 80% averaged
local function trimmed(list)
	local n = #list
	if n == 0 then return nil end
	table.sort(list)
	local cut = math.floor(n * TRIM)
	local sum, c = 0, 0
	for i = cut + 1, n - cut do sum, c = sum + list[i], c + 1 end
	return 100 * math.exp(sum / c)
end
function X.TrendsTypical(ratios)
	local logs = {}
	for i, r in ipairs(ratios) do logs[i] = math.max(LOG_MIN, math.min(LOG_MAX, math.log(r))) end
	return trimmed(logs)
end

-- the first number of a packed history (its oldest day, or minute for scan points)
local function firstStamp(s)
	local a = s and s:match("^([^,;]*)")
	return X.n36(a)
end

-- the priced day points of an item: {{day, price}, ...} oldest first, prices far off the typical one skipped (not those of
-- a price that really moved: X.RealPrices, Data.lua)
local function pricedDays(pts, from)
	local out, vals, qtys = {}, {}, {}
	for _, p in ipairs(pts) do
		local v = p[3] or p[2]
		if v and v > 0 and p[1] >= from then out[#out + 1] = {p[1], v} vals[#vals + 1] = v qtys[#vals] = p[4] or 0 end
	end
	if #vals >= 3 then
		local m = X.Median(vals)
		local kept, real = {}, nil
		for i, p in ipairs(out) do
			local far = X.CrazyPrice(p[2], m)
			if far then
				real = real or X.RealPrices(vals, qtys, m)
				far = not real[i] or X.CrazyPrice(p[2], real[i])
			end
			if not far then kept[#kept + 1] = p end
		end
		out = kept
	end
	return out
end

-- [[ the builder ]] one pass over the items for all periods and the group sums
function X.TrendsBuilder(opts)
	opts = opts or {}
	local today = opts.today or X.Day()
	local now = opts.now or X.Now()
	local minS = opts.minSamples or (X.S().minSamples or 3)
	local filterOn = X.TrendsFilterOn()
	local pick = X.TrendsPicker()
	local skip = X.TrendsSkip
	local B = {today = today, periods = {}, sums = opts.groups and {} or nil, left = 0, leftBy = {}, outside = 0}
	local longest = 0
	for _, P in ipairs(opts.periods or {}) do
		B.periods[#B.periods + 1] = {P = P, step = P <= 30 and 1 or (P <= 90 and 2 or 7)}
		if P > longest then longest = P end
	end
	-- phase 1: the oldest day of history (when the history is younger than a period, the period starts there)
	function B.pre(_, it)
		local d = it and firstStamp(it.d)
		if d and (not B.first or d < B.first) then B.first = d end
	end
	function B.setup()
		for _, pr in ipairs(B.periods) do
			pr.start = math.max(today - pr.P, math.min(B.first or today, today))
			pr.win = math.max(1, math.floor((today - pr.start) / 4))
			pr.days = {}
			for d = pr.start, today, pr.step do pr.days[#pr.days + 1] = d end
			if pr.days[#pr.days] ~= today then pr.days[#pr.days + 1] = today end
			pr.lists = {}
			for i = 1, #pr.days do pr.lists[i] = {} end
			pr.leafGroup, pr.n, pr.items = {}, {}, {}
			pr.basket, pr.rising, pr.falling = 0, 0, 0
		end
		B.di, B.pi = 1, 1
	end

	local function addSums(gk, it, thenQty)
		local s = B.sums[gk]
		if not s then
			s = {items = 0, units = 0, gold = 0, now7 = 0, then7 = 0, listed = 0, seen7 = 0}
			B.sums[gk] = s
		end
		local cur = it.cur or {}
		local qty = cur.qty or 0
		s.items = s.items + 1
		s.units = s.units + qty
		if qty > 0 then
			s.listed = s.listed + 1
			s.gold = s.gold + qty * (cur.mkt or cur.min or 0)
		end
		if thenQty then
			s.now7, s.then7, s.seen7 = s.now7 + qty, s.then7 + thenQty, s.seen7 + 1
		end
	end

	local function addPeriod(pr, key, g, leaf, priced)
		local n = #priced
		if n == 0 then return end
		local s = pr.start
		-- the price at the start: the last one on or before the start day (up to 7 days before), else the first one
		-- in the first quarter of the period
		local bi, bday
		for i = n, 1, -1 do
			local d = priced[i][1]
			if d <= s then
				if d >= s - 7 then bi, bday = i, s end
				break
			end
		end
		if not bi then
			for i = 1, n do
				local d = priced[i][1]
				if d > s then
					if d <= s + pr.win then bi, bday = i, d end
					break
				end
			end
		end
		if not bi or n - bi + 1 < minS then return end
		local base = priced[bi][2]
		local j, lr = bi, 0
		local days, lists = pr.days, pr.lists
		for di = 1, #days do
			local d = days[di]
			if d >= bday then
				while j < n and priced[j + 1][1] <= d do j = j + 1 end
				lr = math.max(LOG_MIN, math.min(LOG_MAX, math.log(priced[j][2] / base)))
			else
				lr = 0
			end
			local L = lists[di]
			local l = L[leaf]
			if not l then l = {} L[leaf] = l end
			l[#l + 1] = lr
		end
		pr.leafGroup[leaf] = g
		pr.n[leaf] = (pr.n[leaf] or 0) + 1
		if leaf ~= g .. "/" then pr.n[g] = (pr.n[g] or 0) + 1 end
		pr.basket = pr.basket + 1
		local r = math.exp(lr)
		if r > 1.01 then pr.rising = pr.rising + 1 elseif r < 0.99 then pr.falling = pr.falling + 1 end
		pr.items[#pr.items + 1] = {key = key, g = g, leaf = leaf, r = r, base = base, now = priced[j][2]}
	end

	-- phase 2: one item
	function B.add(key, it)
		if not it then return end
		if filterOn or pick.on then
			local kind, why = skip(key, it, pick, filterOn)
			if kind == "filter" then
				B.left, B.leftBy[why] = B.left + 1, (B.leftBy[why] or 0) + 1
				return
			elseif kind then
				B.outside = B.outside + 1
				return
			end
		end
		local g, leaf = X.TrendsGroupKeys(key)
		local pts
		if B.sums then
			pts = X.UnpackPoints(it.d)
			-- units listed 7 days ago (the last day point 7 to 10 days back)
			local thenQty
			for i = #pts, 1, -1 do
				local d = pts[i][1]
				if d <= today - 7 then
					if d >= today - 10 then thenQty = pts[i][4] or 0 end
					break
				end
			end
			addSums("all", it, thenQty)
			addSums(g, it, thenQty)
			if leaf ~= g .. "/" then addSums(leaf, it, thenQty) end
		end
		if #B.periods == 0 or not it.d then return end
		pts = pts or X.UnpackPoints(it.d)
		local priced = pricedDays(pts, today - longest - 7)
		for _, pr in ipairs(B.periods) do addPeriod(pr, key, g, leaf, priced) end
	end

	-- phase 3: the index of one day of one period per call; true when all are done
	local function point(pr, gk, t, v)
		if not v then return end
		pr.lines[gk] = pr.lines[gk] or {}
		local l = pr.lines[gk]
		l[#l + 1] = {t, v}
		pr.last[gk] = v
	end
	function B.finishStep()
		local pr = B.periods[B.pi]
		if not pr then
			B.finish()
			return true
		end
		if B.di == 1 then pr.all, pr.lines, pr.last = {}, {}, {} end
		local di = B.di
		local L = pr.lists[di]
		local d = pr.days[di]
		local t = math.min(d * DAY + 43200, now)
		if pr.basket > 0 then
			-- the lists of each group's subgroups: byG[g] = {{leaf, list}, ...}, count[g] = items in them
			local all, byG, count = {}, {}, {}
			for leaf, l in pairs(L) do
				local g = pr.leafGroup[leaf]
				byG[g] = byG[g] or {}
				table.insert(byG[g], {leaf, l})
				count[g] = (count[g] or 0) + #l
				for i = 1, #l do all[#all + 1] = l[i] end
			end
			local v = trimmed(all)
			for g, leaves in pairs(byG) do
				-- a group with every item of the basket has the basket's value, a group of one subgroup that
				-- subgroup's value: sorted only once
				local gv
				if count[g] == #all then
					gv = v
				elseif count[g] >= MIN_GROUP then
					if #leaves == 1 then
						gv = trimmed(leaves[1][2])
					else
						local gl = {}
						for _, e in ipairs(leaves) do for i = 1, #e[2] do gl[#gl + 1] = e[2][i] end end
						gv = trimmed(gl)
					end
				end
				point(pr, g, t, gv)
				for _, e in ipairs(leaves) do
					local leaf, l = e[1], e[2]
					if #l >= MIN_GROUP and leaf ~= g .. "/" then point(pr, leaf, t, #l == count[g] and gv or trimmed(l)) end
				end
			end
			if v then pr.all[#pr.all + 1] = {t, v} pr.now = v end
		end
		pr.lists[di] = nil
		B.di = di + 1
		if B.di > #pr.days then B.pi, B.di = B.pi + 1, 1 end
		return false
	end
	function B.finish()
		local index = {}
		for _, pr in ipairs(B.periods) do
			pr.lists = nil
			pr.lines.all = pr.all
			pr.last.all = pr.now
			pr.n.all = pr.basket
			index[pr.P] = pr
		end
		if B.sums then
			for _, s in pairs(B.sums) do
				if s.seen7 > 0 and s.then7 > 0 then s.supply = (s.now7 / s.then7 - 1) * 100 end
			end
		end
		B.result = {index = index, groups = B.sums, today = today, first = B.first, left = B.left, leftBy = B.leftBy,
			outside = B.outside}
	end
	return B
end

-- all at once
function X.TrendsRun(opts, items)
	items = items or X.Items()
	local B = X.TrendsBuilder(opts)
	for key, it in pairs(items) do B.pre(key, it) end
	B.setup()
	for key, it in pairs(items) do B.add(key, it) end
	while not B.finishStep() do end
	return B.result
end

-- [[ worked out a little per frame, kept until new prices or a new day ]]
local version = 0
-- (item names coming in from the game change no number here: kind "names"; nor do new prices of a few items - a browse,
-- an item search, a vendor: kind "few" - the pages are worked out again after a full scan or on a new day; a setting,
-- the picker and the filters redo them through X.TrendsFilterChanged)
X.On("XNAH_PRICES", function(kind) if kind ~= "names" and kind ~= "few" then version = version + 1 end end)

-- [[ the smart filter ]] (see the top of this file)
X.Default("trendsFilter", true)      -- grey items and white gear left out (Settings)
X.Default("trendsTrashGreens", true) -- green gear left out but Wrath / Protection (tick box "Filter out trash greens")
X.Default("trendsShortNames", true)  -- Wrath / Protection items shown by their bonus alone (tick box "Shorten names")
local GEAR = {[2] = true, [4] = true} -- the game's item classes Weapon (Enum.ItemClass.Weapon) and Armor
local REDO_WAIT = 5 -- seconds after the last quality came in before the pages are worked out again
local unsure = {}   -- [key] = the quality the filter went by (false = none) while the game had not confirmed it
local asked = {}    -- [item ID] = the game was asked to load it (once a session)
-- which parts of the smart filter are on: false = none; else {basic = grey items and white gear, greens = trash greens}
-- (X.TrendsSkip also takes true = both)
function X.TrendsFilterOn()
	local S = X.S()
	local basic, greens = S.trendsFilter ~= false, S.trendsTrashGreens ~= false
	local slow = S.trendsSlow ~= false and X.TrendsSlowGold() * 10000 or false
	if not basic and not greens and not slow then return false end
	return {basic = basic, greens = greens, slow = slow}
end
-- does the filter part that is on leave out an item X.TrendsLeaveOut gave this why for?
local function filterWants(filterOn, why)
	if filterOn == true then return true end
	if why == "green gear" then return filterOn.greens end
	return filterOn.basic
end

-- [[ slow items ]] (after v0.18.0, Xn: "a smart filter built in to get rid of stuff like forest mushroom cap or grim
-- guzzler boar ... maybe based on actual items sold"; he picked "Gold traded a day"). Settings trendsSlow (tick box
-- "Filter out slow items" in the second row of the picker bar, on by default) and trendsSlowGold (the limit in gold,
-- default 10). Gold traded a day = the item's usual price (X.Usual: 30-day average, else 7-day, else 3-day) x how many
-- sell a day. How many sell a day, the best number XNAH has:
--   1. the sales speed (Speed.lua: two full scans of one session under 4 hours apart; auctions with a long time left
--      that are gone were bought) once it watched the item for at least SLOW_WATCH minutes in all;
--   2. else the full scans of the last 7 days (the scan points kept in the item's history): the units listed that went
--      away from one full scan to the next (pairs of scans at most SLOW_PAIR apart), per day of those pairs. That counts
--      auctions that ran out or were taken down too - on the high side; needs at least SLOW_COVER of such pairs.
--   Your own sales (the ledger's units a day) count when they are more.
-- An item is left out only when XNAH is SURE it is slow: even one more unit sold than it saw keeps it under the limit
-- (so a pricey item seen for a short time stays in). Not enough data (a new item, too few full scans, no usual price):
-- kept. Worked out inside the sliced Trends jobs (X.TrendsSkip, last of the checks) and kept per item record until the
-- next day, a new price of the item or a new full scan; the limit is applied each time (a new limit only redoes the
-- pages). Your tracked items on What changed are never filtered.
X.Default("trendsSlow", true)    -- items trading under the limit left out (tick box "Filter out slow items")
X.Default("trendsSlowGold", 10)  -- the limit: gold traded a day
local SLOW_WATCH = 12 * 60       -- minutes of sales-speed watching before its number is used
local SLOW_PAIR = 48 * 3600      -- two full scans further apart are not compared
local SLOW_COVER = 86400         -- seconds of compared full scans needed (one day)
local SLOW_MAX = 9999            -- the biggest limit the box takes
function X.TrendsSlowGold()
	local v = tonumber(X.S().trendsSlowGold)
	if not v or v < 1 then return 10 end
	return math.min(SLOW_MAX, math.floor(v))
end
X.TrendsSlowMax = SLOW_MAX
-- the minutes of the full scans of this realm (a set), kept until a full scan is added
local fullSet = {stamp = nil, set = {}}
local function fullScans()
	local all = X.Realm().scans or {}
	local last = all[#all]
	local stamp = tostring(all) .. ":" .. #all .. ":" .. tostring(last and last.t)
	if fullSet.stamp ~= stamp then
		local set = {}
		for _, sc in ipairs(all) do
			if sc.kind == "full" and sc.t then set[math.floor(sc.t / 60)] = true end
		end
		fullSet.stamp, fullSet.set = stamp, set
	end
	return fullSet.set, fullSet.stamp
end
-- units that went away between consecutive full scans: rate a day, the rate with one more unit, days compared, units
local function scanDrops(it, set)
	local pts = X.UnpackPoints(it.h)
	local prevT, prevQ
	local drops, cover = 0, 0
	for _, p in ipairs(pts) do
		if set[p[1]] then
			local t, q = p[1] * 60, p[4] or 0
			if prevT then
				local gap = t - prevT
				if gap > 0 and gap <= SLOW_PAIR then
					cover = cover + gap
					if prevQ > q then drops = drops + (prevQ - q) end
				end
			end
			prevT, prevQ = t, q
		end
	end
	if cover < SLOW_COVER then return nil end
	local days = cover / DAY
	return drops / days, (drops + 1) / days, days, drops
end
local slowCache = setmetatable({}, {__mode = "k"}) -- [item record] = {stamp, info}
-- X.TrendsTrade(key, it) -> nil (not enough data to tell) or {gold = usual x sells a day (copper), high = the same with one
-- more unit sold (what the filter goes by), rate (units a day), usual, how = "speed" / "scans", days or hours, units,
-- own (your sales a day, when more)}
function X.TrendsTrade(key, it)
	it = it or X.Items()[key]
	if not it then return nil end
	local set, fstamp = fullScans()
	local stamp = X.Day() .. ":" .. tostring(it.cur and it.cur.t) .. ":" .. fstamp
	local c = slowCache[it]
	if c and c.stamp == stamp then return c.info or nil end
	local info
	local units, minutes = nil, nil
	if X.SpeedTotals then units, minutes = X.SpeedTotals(key) end
	local rate, high
	if units and minutes and minutes >= SLOW_WATCH then
		rate, high = units / minutes * 1440, (units + 1) / minutes * 1440
		info = {how = "speed", hours = minutes / 60, units = units}
	elseif it.h and it.h ~= "" then
		local r, h, days, drops = scanDrops(it, set)
		if r then
			rate, high = r, h
			info = {how = "scans", days = days, units = drops}
		end
	end
	if info then
		local st = X.Stats(it)
		local usual = st and (st.avg30 or st.avg7 or st.avg3)
		if not usual or usual <= 0 then
			info = nil
		else
			local li = X.LedgerItem and X.Try(X.LedgerItem, key)
			local own = type(li) == "table" and li.soldPerDay or nil
			if own and own > rate then info.own = own rate = own end
			if own and own > high then high = own end
			info.rate, info.usual, info.gold, info.high = rate, usual, rate * usual, high * usual
		end
	end
	slowCache[it] = {stamp = stamp, info = info or false}
	return info
end
-- is the item slow: sure to trade under `limit` copper a day? (nil = not slow, or not enough data to tell)
function X.TrendsSlow(key, it, limit)
	local info = X.TrendsTrade(key, it)
	if not info then return nil end
	return info.high < limit or nil
end
-- (a new table: emptying the old one would keep its size)
function X.TrendsSlowForget() slowCache = setmetatable({}, {__mode = "k"}) fullSet.stamp = nil end
-- let go a while after the window closed (UI.lua): about 6 MB on a big auction house; worked out again in the jobs
if X.UI and X.UI.OnFree then X.UI.OnFree(X.TrendsSlowForget) end
-- a green "of ... Wrath" / "of ... Protection" item: since those bonuses have a record of their own ("id:family", and
-- every other bonus is in the plain record: X.KeyFromLink, Data.lua), by the key's family number alone (X.SplitBonus)
local function wrathOrProtection(key, it)
	return X.SplitBonus(tostring(key):match(":(%-?%d+)$"))
end
X.TrendsWrathOrProtection = wrathOrProtection -- (tests)
function X.TrendsLeaveOut(key, it)
	it = it or X.Items()[key]
	if not it then return nil end
	local id = it.id or X.KeyID(key)
	local q = it.q
	if id and not (it.qk or X.qualityOK[id]) then
		X.CheckQuality(it) -- the game knows it at once when it has the item loaded
		q = it.q
		if not (it.qk or X.qualityOK[id]) then
			unsure[key] = q or false
			if q == nil and not asked[id] and C_Item.RequestLoadItemDataByID then
				asked[id] = true
				X.Try(C_Item.RequestLoadItemDataByID, id)
			end
		end
	end
	if type(q) ~= "number" then return nil end -- no quality known: kept (nothing is left out on a guess)
	if q == 0 then return "grey" end
	if q ~= 1 and q ~= 2 then return nil end -- blue and better
	if not GEAR[X.ItemGroup(key) or -1] then return nil end
	if q == 1 then return "white gear" end
	if wrathOrProtection(key, it) then return nil end
	return "green gear"
end
function X.TrendsKeep(key, it)
	return X.TrendsSkip(key, it, X.TrendsPicker(), X.TrendsFilterOn()) == nil
end
local unsureLvl = {} -- [item ID] = true: kept by the level range while the game had not loaded the item (no level known)
-- the setting changed (or qualities came in): everything worked out so far is thrown away, the page shown redoes it
function X.TrendsFilterChanged()
	version = version + 1
	for k in pairs(unsure) do unsure[k] = nil end
	for k in pairs(unsureLvl) do unsureLvl[k] = nil end
	if X.UI and X.UI.current == "trends" and X.UI.Refresh then X.UI.Refresh(true) end
end

-- [[ the item picker ]] (see the top of this file)
X.Default("trendsCat", "")       -- "" = all categories, "7" = a whole item class, "7:5" = class:subclass
X.Default("trendsCatLabel", "")  -- the name of the category picked (shown before the items are walked)
X.Default("trendsLvlFrom", 0)    -- required level from (0 = open)
X.Default("trendsLvlTo", 0)      -- required level to (0 = open)
X.Default("trendsNoLevel", true) -- with a level range: items without a required level are kept
local MAX_LEVEL = 99
local function num(v)
	v = tonumber(v)
	if not v or v < 1 then return 0 end
	return math.min(MAX_LEVEL, math.floor(v))
end
-- the picker's settings, read once per pass
function X.TrendsPicker()
	local S = X.S()
	local P = {cat = (type(S.trendsCat) == "string" and S.trendsCat ~= "") and S.trendsCat or nil,
		from = num(S.trendsLvlFrom), to = num(S.trendsLvlTo), noLevel = S.trendsNoLevel ~= false}
	if P.from > 0 and P.to > 0 and P.from > P.to then P.from, P.to = P.to, P.from end
	if P.cat then
		local c, s = P.cat:match("^(%-?%d+):(%-?%d+)$")
		if c then P.c, P.s = tonumber(c), tonumber(s) else P.c = tonumber(P.cat) end
		if not P.c then P.cat = nil end
	end
	P.lvl = P.from > 0 or P.to > 0
	P.on = P.cat ~= nil or P.lvl
	return P
end
function X.TrendsPickerOn() return X.TrendsPicker().on end

-- the required level of an item: 0 = none (anyone can use it), nil = the game has not loaded the item yet (asking
-- C_Item.GetItemInfo also makes the game load it). Kept for the session.
local lvlCache = {}
function X.TrendsLevelOf(id)
	id = tonumber(id)
	if not id then return nil end
	local v = lvlCache[id]
	if v then return v end
	local name, _, _, _, minLevel = X.Try(C_Item.GetItemInfo, id)
	if type(name) ~= "string" or name == "" then return nil end
	v = tonumber(X.Plain(minLevel)) or 0
	-- "required level 1" on a trade good, herb or recipe means no level; on a weapon or armour it is a real level
	if v <= 1 and not (v == 1 and GEAR[X.ItemGroup(id) or -1]) then v = 0 end
	lvlCache[id] = v
	return v
end
local function lvlWhy(lv, P)
	if lv == 0 then return (not P.noLevel) and "no level" or nil end
	if (P.from > 0 and lv < P.from) or (P.to > 0 and lv > P.to) then return "level" end
	return nil
end
local function catOut(key, P)
	local c, s = X.ItemGroup(key)
	if c ~= P.c then return true end
	return P.s ~= nil and s ~= P.s
end
local function lvlOut(key, it, P)
	local id = (it and it.id) or X.KeyID(key)
	if not id then return nil end
	local lv = X.TrendsLevelOf(id)
	if lv == nil then
		unsureLvl[id] = true -- kept for now; looked at again when the game has it (below)
		return nil
	end
	return lvlWhy(lv, P)
end
-- the one check of an item for the Trends pages that work per item: nil = used; "picker", why = outside the item picker;
-- "filter", why = left out by the smart filter (why = X.TrendsLeaveOut's word, or "slow": the slow items, checked last)
function X.TrendsSkip(key, it, P, filterOn)
	if P.cat and catOut(key, P) then return "picker", "category" end
	if filterOn then
		local why = X.TrendsLeaveOut(key, it)
		if why and filterWants(filterOn, why) then return "filter", why end
	end
	if P.lvl then
		local why = lvlOut(key, it, P)
		if why then return "picker", why end
	end
	-- (last: the costliest check, cached per item for the day)
	if type(filterOn) == "table" and filterOn.slow and X.TrendsSlow(key, it or X.Items()[key], filterOn.slow) then
		return "filter", "slow"
	end
	return nil
end
function X.TrendsPickOut(key, it)
	local P = X.TrendsPicker()
	if P.cat and catOut(key, P) then return "category" end
	if P.lvl then return lvlOut(key, it or X.Items()[key], P) end
	return nil
end
-- the game loaded an item the level range kept without knowing its level: worked out again (once, REDO_WAIT seconds
-- after the last one) only when its level puts it outside the range
local function levelCame(id)
	id = tonumber(id)
	if not id or not unsureLvl[id] then return end
	unsureLvl[id] = nil
	local P = X.TrendsPicker()
	if not P.lvl then return end
	local lv = X.TrendsLevelOf(id)
	if lv == nil then unsureLvl[id] = true return end
	if lvlWhy(lv, P) then X.Debounce("trends picker", REDO_WAIT, X.TrendsFilterChanged) end
end
X.On("GET_ITEM_INFO_RECEIVED", function(id, ok) if ok ~= false then levelCame(id) end end)
X.On("ITEM_DATA_LOAD_RESULT", function(id, ok) if ok ~= false then levelCame(id) end end)

-- changes the picker: t = {cat, label, from, to, noLevel} (fields left out stay); true when something changed (then
-- every Trends page is worked out again)
function X.TrendsSetPicker(t)
	local S = X.S()
	local before = S.trendsCat .. "|" .. num(S.trendsLvlFrom) .. "|" .. num(S.trendsLvlTo) .. "|" .. tostring(S.trendsNoLevel ~= false)
	if t.cat ~= nil then
		S.trendsCat = tostring(t.cat)
		S.trendsCatLabel = t.label or ""
	end
	if t.from ~= nil then S.trendsLvlFrom = num(t.from) end
	if t.to ~= nil then S.trendsLvlTo = num(t.to) end
	if t.noLevel ~= nil then S.trendsNoLevel = t.noLevel and true or false end
	local after = S.trendsCat .. "|" .. num(S.trendsLvlFrom) .. "|" .. num(S.trendsLvlTo) .. "|" .. tostring(S.trendsNoLevel ~= false)
	if before == after then return false end
	X.TrendsFilterChanged()
	return true
end

-- [[ the categories ]] names: the class as on the Item groups page (X.ItemGroup), the subclass the game's own
local subNames = {} -- ["7:5"] = "Cloth" (from the items walked)
local function className(c)
	local name = X.ITEM_GROUPS[c]
	if not name and C_Item.GetItemClassInfo then name = X.Plain(X.Try(C_Item.GetItemClassInfo, c)) end
	return (type(name) == "string" and name ~= "") and name or ("Group " .. tostring(c))
end
function X.TrendsCatName(cat)
	if not cat or cat == "" then return "All categories" end
	local c, s = tostring(cat):match("^(%-?%d+):(%-?%d+)$")
	if not c then return className(tonumber(cat)) end
	c, s = tonumber(c), tonumber(s)
	local sub = subNames[cat]
	if not sub then
		local S = X.S()
		if S.trendsCat == cat and S.trendsCatLabel and S.trendsCatLabel ~= "" then return S.trendsCatLabel end
		if C_Item.GetItemSubClassInfo then sub = X.Plain(X.Try(C_Item.GetItemSubClassInfo, c, s)) end
		if type(sub) ~= "string" or sub == "" then sub = "type " .. tostring(s) end
	end
	return className(c) .. ": " .. sub
end
-- every class and subclass among the items known, with how many items each (kept until the items change)
local catCache = {}
function X.TrendsCategories()
	local items = X.Items()
	local n = 0
	for _ in pairs(items) do n = n + 1 end
	if catCache.items == items and catCache.n == n and catCache.ver == version then return catCache.list end
	local byClass = {}
	for key in pairs(items) do
		local c, s, _, sname = X.ItemGroup(key)
		if c then
			local e = byClass[c]
			if not e then e = {cat = tostring(c), c = c, name = className(c), n = 0, subs = {}, bySub = {}} byClass[c] = e end
			e.n = e.n + 1
			if s then
				local sk = c .. ":" .. s
				local se = e.bySub[s]
				if not se then
					if sname and not subNames[sk] then subNames[sk] = sname end
					se = {cat = sk, name = subNames[sk] or ("type " .. s), n = 0}
					e.bySub[s] = se
					e.subs[#e.subs + 1] = se
				end
				se.n = se.n + 1
			end
		end
	end
	local list = {}
	for _, e in pairs(byClass) do
		e.bySub = nil
		table.sort(e.subs, function(a, b) return a.name:lower() < b.name:lower() end)
		list[#list + 1] = e
	end
	table.sort(list, function(a, b) return a.name:lower() < b.name:lower() end)
	catCache.items, catCache.n, catCache.ver, catCache.list = items, n, version, list
	return list
end

-- "Armor: Cloth, level 40-60 (and items with no level)" or "" (nothing picked)
function X.TrendsPickerText()
	local P = X.TrendsPicker()
	if not P.on then return "" end
	local parts = {}
	if P.cat then parts[1] = X.TrendsCatName(P.cat) end
	if P.lvl then
		local r
		if P.from > 0 and P.to > 0 then
			r = P.from == P.to and ("level " .. P.from) or ("level " .. P.from .. "-" .. P.to)
		elseif P.from > 0 then r = "level " .. P.from .. " and up"
		else r = "level up to " .. P.to end
		parts[#parts + 1] = r .. (P.noLevel and " (and items with no level)" or " (no items without a level)")
	end
	return table.concat(parts, ", ")
end
-- the foot lines: "showing only Armor: Cloth, level 40-60 (12,345 other items not shown)" or ""
function X.TrendsOutsideText(outside)
	local picked = X.TrendsPickerText()
	if picked == "" then return "" end
	return "showing only " .. picked .. ((outside and outside > 0) and (" (" .. X.Num(outside) .. " other items not shown)") or "")
end
-- the game confirmed the quality of items the filter was not sure of: worked out again only when one of them came in
-- different from what the filter went by, once REDO_WAIT seconds after the last one
X.On("XNAH_PRICES", function(kind)
	if kind ~= "names" or next(unsure) == nil then return end
	local items, redo = X.Items(), false
	for key, q0 in pairs(unsure) do
		local it = items[key]
		if not it then
			unsure[key] = nil
		elseif it.qk or (it.id and X.qualityOK[it.id]) then
			unsure[key] = nil
			if (it.q or false) ~= q0 then redo = true end
		end
	end
	if redo and X.TrendsFilterOn() then X.Debounce("trends filter", REDO_WAIT, X.TrendsFilterChanged) end
end)
-- left = items left out by the filter, leftBy = {[why] = items} (the result's): "12 grey items and white gear left out,
-- 34 trash greens left out" (a part only when it left something out); "" when nothing was
function X.TrendsLeftText(left, leftBy)
	if not left or left <= 0 or not X.TrendsFilterOn() then return "" end
	if type(leftBy) ~= "table" then return X.Num(left) .. " items left out by the filters" end
	local greens = leftBy["green gear"] or 0
	local slow = leftBy.slow or 0
	local basic = left - greens - slow
	local parts = {}
	if basic > 0 then parts[#parts + 1] = X.Num(basic) .. " grey items and white gear left out" end
	if greens > 0 then parts[#parts + 1] = X.Num(greens) .. " trash greens left out" end
	if slow > 0 then parts[#parts + 1] = X.Num(slow) .. " slow items left out" end
	return table.concat(parts, ", ")
end
-- the note at the right of the picker bar: what is shown -> picked ("Armor: Cloth, level 40-60" or ""), left
-- ({"grey items and white gear", "trash greens", "items under 10g traded a day"}: the filter parts that are on)
function X.TrendsShowing()
	local S = X.S()
	local left = {}
	if S.trendsFilter ~= false then left[#left + 1] = "grey items and white gear" end
	if S.trendsTrashGreens ~= false then left[#left + 1] = "trash greens" end
	if S.trendsSlow ~= false then left[#left + 1] = "items under " .. X.Num(X.TrendsSlowGold()) .. "g traded a day" end
	return X.TrendsPickerText(), left
end
-- "Filter out slow items" and its limit (the picker bar's second row): the pages are worked out again; true = changed
function X.TrendsSetSlow(on)
	on = on and true or false
	if (X.S().trendsSlow ~= false) == on then return false end
	X.S().trendsSlow = on
	X.TrendsFilterChanged()
	return true
end
function X.TrendsSetSlowGold(v)
	v = math.floor(tonumber(v) or 0)
	if v < 1 then return false end
	v = math.min(SLOW_MAX, v)
	if X.TrendsSlowGold() == v and X.S().trendsSlowGold == v then return false end
	X.S().trendsSlowGold = v
	if X.S().trendsSlow ~= false then X.TrendsFilterChanged() end
	return true
end
-- [[ the two tick boxes of the picker row ]] (UITrends.lua) "Filter out trash greens": the pages are worked out again;
-- "Shorten names": only the lists are drawn again. Both -> true when the setting changed.
function X.TrendsSetTrashGreens(on)
	on = on and true or false
	if (X.S().trendsTrashGreens ~= false) == on then return false end
	X.S().trendsTrashGreens = on
	X.TrendsFilterChanged()
	return true
end
function X.TrendsShortOn() return X.S().trendsShortNames ~= false end
function X.TrendsSetShortNames(on)
	on = on and true or false
	if X.TrendsShortOn() == on then return false end
	X.S().trendsShortNames = on
	if X.UI and X.UI.current == "trends" and X.UI.Refresh then X.UI.Refresh(true) end
	return true
end
-- the name an item row of a Trends list shows: shown, full name, cut (true when only the bonus is shown). With
-- "Shorten names" on, a Wrath / Protection item shows "... of Shadow Wrath" (X.BonusPart); everything else its full name.
local CUT = "... "
function X.TrendsItemName(key)
	local full, q = X.ItemName(key)
	if X.TrendsShortOn() then
		local part = X.BonusPart(key, full)
		if part then return CUT .. part, full, true, q end
	end
	return full, full, false, q
end
-- what the Item column sorts by: the text shown without the dots (so the items of one bonus stand together, by their
-- full names), lower case
function X.TrendsItemSort(key)
	local shown, full, cut = X.TrendsItemName(key)
	if cut then return (shown:sub(#CUT + 1) .. " | " .. full):lower() end
	return (full or tostring(key)):lower()
end
-- items per frame: at most PRE_SLICE in the first quick pass, at most `slice` (ADD_SLICE unless the job says) in the
-- main one, and the main one also stops for the frame once BUDGET_MS milliseconds went by (a big auction house on a
-- slower PC: the game keeps running smoothly, the work just takes a few more frames)
local PRE_SLICE, ADD_SLICE, BUDGET_MS = 2000, 80, 12
local clock = debugprofilestop or function() return 0 end
-- a cached job: state = {res, ver, day, items, key, running, progress}
local function cachedJob(state, name, makeKeys, builder, label, valid, done, slice)
	slice = slice or ADD_SLICE
	local items = X.Items()
	local day = X.Day()
	if state.res and state.items == items and state.ver == version and state.day == day and valid(state) then
		return state.res, false, nil
	end
	if state.running then return state.items == items and state.res or nil, true, state.progress end
	state.running = true
	local ver = version
	local keys = makeKeys(items)
	local B = builder()
	local phase, i = 1, 0
	state.progress = label .. ": 0 / " .. X.Num(#keys)
	X.Job(name, function()
		if X.Items() ~= items then return true end -- the realm changed: stop
		if phase == 1 then
			if not B.pre then phase = 2 else
				local stop = math.min(#keys, i + PRE_SLICE)
				while i < stop do i = i + 1 B.pre(keys[i], items[keys[i]]) end
				if i >= #keys then phase, i = 2, 0 if B.setup then B.setup() end end
				return false
			end
		end
		if phase == 2 then
			local stop = math.min(#keys, i + slice)
			local t0 = clock()
			while i < stop do
				i = i + 1
				B.add(keys[i], items[keys[i]])
				if clock() - t0 > BUDGET_MS then break end
			end
			state.progress = label .. ": " .. X.Num(i) .. " / " .. X.Num(#keys)
			if i >= #keys then phase = 3 end
			return false
		end
		-- one day of the index per frame (each sorts the basket's price changes)
		return B.finishStep()
	end, function()
		state.running = false
		if B.result then
			state.res, state.ver, state.day, state.items = B.result, ver, day, items
			if done then done(state) end
		end
		if X.UI and X.UI.current == "trends" and X.UI.Refresh then X.UI.Refresh(true) end
	end)
	return state.items == items and state.res or nil, true, state.progress
end
local function allKeys(items)
	local keys = {}
	for key in pairs(items) do keys[#keys + 1] = key end
	return keys
end

local main = {}
-- the index of the periods asked for (7 and 30 days always: the tiles and the Groups page) and the group sums
function X.TrendsData(periods)
	local want = {[7] = true, [30] = true}
	for _, P in ipairs(periods or {}) do want[P] = true end
	local list = {}
	for _, P in ipairs(X.TRENDS_PERIODS) do if want[P] then list[#list + 1] = P end end
	local function valid(st)
		for _, P in ipairs(list) do if not st.res.index[P] then return false end end
		return true
	end
	return cachedJob(main, "trends index", allKeys, function()
		return X.TrendsBuilder({periods = list, groups = true})
	end, "Working out the index", valid)
end
-- forget what was worked out (tests)
function X.TrendsForget()
	for k in pairs(main) do main[k] = nil end
	X.TrendsChangesForget()
	X.TrendsSlowForget()
end

-- the last history point at or before `from` and not before `oldest` (seconds): {t, min, mkt, qty} or nil - the same
-- point as the last of X.HistoryRaw(it, oldest) at or before `from`, but only the time of each point is read (an item
-- has up to a few hundred scan points; unpacking them all for every item was slow on a big auction house)
local function pointBefore(it, from, oldest)
	local hs = it.h
	local firstScan = hs and firstStamp(hs)
	firstScan = firstScan and firstScan * 60 or math.huge
	local pick, pickDay
	if hs and firstScan <= from then
		for part in hs:gmatch("[^;]+") do
			local t = X.n36(part:match("^([^,]*)"))
			if t then
				t = t * 60
				if t > from then break end
				if t >= oldest then pick = part end
			end
		end
	end
	if not pick and it.d then
		-- day points (noon of the day) from before the scan points start
		for part in it.d:gmatch("[^;]+") do
			local d = X.n36(part:match("^([^,]*)"))
			if d then
				local t = d * DAY + 43200
				if t > from or t >= firstScan - 43200 then break end
				if t >= oldest then pick, pickDay = part, t end
			end
		end
	end
	if not pick then return nil end
	local p = X.UnpackPoints(pick)[1]
	if not p then return nil end
	return {pickDay or p[1] * 60, p[2], p[3], p[4]}
end
X.TrendsPointBefore = pointBefore -- (tests)

-- [[ what changed ]] from = the start of the period (seconds)
function X.TrendsChangesBuilder(from, now)
	now = now or X.Now()
	local C = {from = from, now = now, risers = {}, fallers = {}, soldOut = {}, seen = 0, left = 0, leftBy = {}, outside = 0}
	local filterOn = X.TrendsFilterOn()
	local pick = X.TrendsPicker()
	local skip = X.TrendsSkip
	function C.add(key, it)
		local cur = it and it.cur
		if not cur or not cur.t then return end
		if filterOn or pick.on then
			local kind, why = skip(key, it, pick, filterOn)
			if kind == "filter" then
				C.left, C.leftBy[why] = C.left + 1, (C.leftBy[why] or 0) + 1
				return
			elseif kind then
				C.outside = C.outside + 1
				return
			end
		end
		-- first seen: the first scan point when it is from the item's first day, else the start of its first day
		local fd = firstStamp(it.d)
		local fsMin = firstStamp(it.h)
		local firstSeen
		if fsMin and (not fd or X.Day(fsMin * 60) <= fd) then firstSeen = fsMin * 60 elseif fd then firstSeen = fd * DAY end
		if firstSeen and (not C.first or firstSeen < C.first) then C.first = firstSeen end
		if cur.t >= from then C.seen = C.seen + 1 end
		local qty = cur.qty or 0
		local price = cur.mkt or cur.min
		if firstSeen and firstSeen > from then return end -- first seen in the period: nothing to compare with
		if cur.t < from then return end -- not seen since: nothing to tell
		-- the last point at or before the start of the period (up to 8 days before)
		local before = pointBefore(it, from, from - 8 * DAY)
		local qty0 = before and (before[4] or 0) or 0
		local price0 = before and (before[3] or before[2])
		if qty0 >= 0.5 and qty == 0 then
			C.soldOut[#C.soldOut + 1] = {key = key, qty0 = qty0, price0 = price0, t = cur.t}
			return
		end
		if qty0 < 0.5 then return end -- none listed at the start: no price to compare with
		-- (over 4 times off the price then: only when it is a real new price, not one silly listing)
		local st = price0 and price and qty > 0 and X.CrazyPrice(price, price0) and X.Stats(it)
		local silly = st and not (st.since and not X.CrazyPrice(price, st.typical))
		if price0 and price0 > 0 and price and price > 0 and qty > 0 and not silly then
			local ch = price / price0 - 1
			local row = {key = key, price0 = price0, price = price, change = ch * 100}
			if ch >= CHANGE_MIN then C.risers[#C.risers + 1] = row elseif ch <= -CHANGE_MIN then C.fallers[#C.fallers + 1] = row end
		end
	end
	-- a list sorted best first and cut to LIST_CAP rows; each row's number is worked out once (not in every comparison:
	-- a list can have thousands of rows on a real auction house)
	local function cap(list, better)
		local v = {}
		for _, r in ipairs(list) do v[r] = better(r) or 0 end
		table.sort(list, function(a, b)
			local x, y = v[a], v[b]
			if x ~= y then return x > y end
			return a.key < b.key
		end)
		for i = #list, LIST_CAP + 1, -1 do list[i] = nil end
	end
	-- one list per call (the job runs one call a frame); true when all three are done
	local CAPS = {
		{"risers", function(r) return r.change end},
		{"fallers", function(r) return -r.change end},
		{"soldOut", function(r) return (r.price0 or 0) * r.qty0 end},
	}
	local capped = 0
	function C.finishStep()
		capped = capped + 1
		local c = CAPS[capped]
		if c then
			cap(C[c[1]], c[2])
			return false
		end
		-- the history starts after the start of the period: every item looks new
		C.tooYoung = C.first == nil or C.first > from
		C.result = C
		return true
	end
	return C
end
function X.TrendsChangesRun(from, now, items)
	local C = X.TrendsChangesBuilder(from, now)
	for key, it in pairs(items or X.Items()) do C.add(key, it) end
	while not C.finishStep() do end
	return C
end
-- kind = "visit" / "day" / "week" (each kept apart); from = the start of the period. A start that moved less than
-- 10 minutes keeps the list worked out before.
local changeStates = {}
function X.TrendsChanges(kind, from)
	local st = changeStates[kind]
	if not st then st = {} changeStates[kind] = st end
	if not st.running and (not st.from or math.abs(st.from - from) >= 600) then st.from, st.res = from, nil end
	local f = st.from
	-- (each item's scan points of the last days are read: fewer items per frame than for the index)
	return cachedJob(st, "trends changes", allKeys, function() return X.TrendsChangesBuilder(f) end,
		"Looking through the items", function() return true end, nil, 40)
end
function X.TrendsChangesForget() for k in pairs(changeStates) do changeStates[k] = nil end end

-- [[ the size of the auction house ]] scans = X.Scans("full"), oldest first.
-- -> {value = {{t, v}}, auctions, items, units (each only the scans that have it), last = scan, ago = the scan nearest to
--   7 days before it (1 to 13 days before), change = {value = %, ...}, pattern = {days = {[0..6] = {n, pct}}, hours =
--   {[0..23] = {n, pct}}, scans, dayCount (different days), daysOK, hoursOK}}
-- (value = what everything listed is worth, market value x units, since after v0.23.2; the older scans' "gold" - every buyout
-- added up, hundreds of millions of gold because of a few absurd listings - is not used any more)
X.TRENDS_SIZE = {"value", "auctions", "items", "units"}
local PAT_MIN_SCANS, PAT_MIN_DAYS, PAT_MIN_WEEKDAYS, PAT_MIN_HOURS = 10, 3, 4, 6
function X.TrendsSize(scans)
	scans = scans or X.Scans("full")
	local out = {scans = #scans}
	for _, f in ipairs(X.TRENDS_SIZE) do out[f] = {} end
	for _, sc in ipairs(scans) do
		if sc.t then
			for _, f in ipairs(X.TRENDS_SIZE) do
				local v = sc[f]
				if type(v) == "number" then table.insert(out[f], {sc.t, v}) end
			end
		end
	end
	local last = scans[#scans]
	out.last, out.change = last, {}
	if last and last.t then
		local best, bestD
		for i = #scans - 1, 1, -1 do
			local sc = scans[i]
			local age = last.t - (sc.t or 0)
			if age >= DAY and age <= 13 * DAY then
				local d = math.abs(age - 7 * DAY)
				if not bestD or d < bestD then best, bestD = sc, d end
			end
		end
		out.ago = best
		if best then
			for _, f in ipairs(X.TRENDS_SIZE) do
				local a, b = last[f], best[f]
				if type(a) == "number" and type(b) == "number" and b > 0 then out.change[f] = (a / b - 1) * 100 end
			end
		end
	end
	-- how full by weekday and hour: each scan's auctions against the average of the scans within 3 days of it
	local days, hours = {}, {}
	for d = 0, 6 do days[d] = {n = 0, r = 0} end
	for h = 0, 23 do hours[h] = {n = 0, r = 0} end
	local used, dayset = 0, {}
	for i, sc in ipairs(scans) do
		if sc.t and type(sc.auctions) == "number" and sc.auctions > 0 then
			local sum, c = 0, 0
			for j = i, 1, -1 do
				local o = scans[j]
				if (sc.t - (o.t or 0)) > 3 * DAY then break end
				if type(o.auctions) == "number" and o.auctions > 0 then sum, c = sum + o.auctions, c + 1 end
			end
			for j = i + 1, #scans do
				local o = scans[j]
				if ((o.t or 0) - sc.t) > 3 * DAY then break end
				if type(o.auctions) == "number" and o.auctions > 0 then sum, c = sum + o.auctions, c + 1 end
			end
			if c >= 2 then
				local r = sc.auctions / (sum / c)
				local wd, hr = X.ServerWeekday(sc.t)
				days[wd].n, days[wd].r = days[wd].n + 1, days[wd].r + r
				hours[hr].n, hours[hr].r = hours[hr].n + 1, hours[hr].r + r
				used = used + 1
				dayset[X.Day(sc.t)] = true
			end
		end
	end
	local nDays, nWeekdays, nHours = 0, 0, 0
	for _ in pairs(dayset) do nDays = nDays + 1 end
	for d = 0, 6 do
		local s = days[d]
		if s.n > 0 then s.pct = (s.r / s.n - 1) * 100 nWeekdays = nWeekdays + 1 end
	end
	for h = 0, 23 do
		local s = hours[h]
		if s.n > 0 then s.pct = (s.r / s.n - 1) * 100 nHours = nHours + 1 end
	end
	out.pattern = {days = days, hours = hours, scans = used, dayCount = nDays,
		daysOK = used >= PAT_MIN_SCANS and nWeekdays >= PAT_MIN_WEEKDAYS,
		hoursOK = used >= PAT_MIN_SCANS and nDays >= PAT_MIN_DAYS and nHours >= PAT_MIN_HOURS}
	out.pattern.need = {scans = PAT_MIN_SCANS, days = PAT_MIN_DAYS, weekdays = PAT_MIN_WEEKDAYS, hours = PAT_MIN_HOURS}
	return out
end
