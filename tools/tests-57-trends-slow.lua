-- XNAH test scenes, part 57: "Filter out slow items" on the Trends pages (after v0.18.0, Xn: "a smart filter built in to
-- get rid of stuff like forest mushroom cap or grim guzzler boar ... maybe based on actual items sold"; he picked "Gold
-- traded a day").
-- Gold traded a day = usual price x sells a day (X.TrendsTrade, Trends.lua): the sales speed when it watched the item
-- 12 hours or more, else the units that went away between the full scans of the last 7 days; your own sales when more.
-- An item is left out only when it is sure: even one more unit sold keeps it under the limit (settings trendsSlow,
-- default on, and trendsSlowGold, default 10). Not enough data: kept. The index, the groups and What changed follow;
-- the left-out texts say "N slow items left out"; the second row of the picker bar has the tick box, the limit box and
-- the note of what the pages show (also when only a tick box filters); remembered; the tracked items table is never
-- filtered; worked out once per item and kept until the day, the item's price or the full scans change.
-- Every scene title starts with "trends slow 57" (node tools/test.js 57, or ... trends).

local DAY = 86400
local HALF = DAY / 2
local function has(text, part) return type(text) == "string" and text:find(part, 1, true) ~= nil end

-- id = {name, quality, usual price (copper), units listed at each full scan (a function of the scan number 1..16, or a
-- number), first scan it is in}
local ITEMS = {
	[98001] = {"Junk Mushroom", 1, 3, function(i) return i % 2 == 0 and 175 or 200 end, 1},        -- cheap, few sales: out
	[98002] = {"Pricey Lexicon", 1, 500000, 2, 1},                                                 -- 50g, nobody buys: out
	[98003] = {"Bulk Cloth", 1, 500, function(i) return i % 2 == 0 and 600 or 1000 end, 1},        -- sells in bulk: kept
	[98004] = {"New Trinket", 1, 1, 5, 15},                                                        -- two scans: not known, kept
	[98005] = {"Rare Relic", 1, 3000000, 1, 14},                                                   -- 300g, a day seen: kept
	[98006] = {"Speed Gadget", 1, 10000, function(i) return i % 2 == 0 and 100 or 500 end, 1},     -- sales speed says slow
	[98007] = {"Own Brew", 1, 200, 50, 1},                                                         -- your own sales keep it
}
local NSLOW = 3 -- mushroom, lexicon, gadget
local SCANS = 16 -- full scans, 12 hours apart, the last a minute ago

local function qtyOf(e, i) return type(e[4]) == "function" and e[4](i) or e[4] end
local function setup(X)
	for id, e in pairs(ITEMS) do
		W.items[id] = {name = e[1], quality = e[2], sell = 1, stack = 20, class = 7, subClass = 5, subType = "Cloth"}
	end
	local r = X.Realm()
	r.scans = r.scans or {}
	for i = 1, SCANS do
		local t = X.Now() - (SCANS - i) * HALF - 60
		r.scans[#r.scans + 1] = {t = t, kind = "full", items = 7, auctions = 100}
		for id, e in pairs(ITEMS) do
			if i >= e[5] then
				-- the mushroom and the cloth 20% dearer at the last scan (risers on What changed)
				local p = e[3]
				if i == SCANS and (id == 98001 or id == 98003) then p = math.floor(p * 1.2 + 0.5) end
				X.Record(tostring(id), t, p, p, qtyOf(e, i), 3, e[1], e[2])
			end
		end
	end
	-- the gadget's sales speed: 2 units bought in 24 hours watched (two full scans of one session, Speed.lua)
	r.speed = r.speed or {}
	r.speed["98006"] = X.b36(X.Day()) .. "," .. X.b36(2) .. "," .. X.b36(1440)
	-- your own sales of the brew: 1,000 a day (the ledger)
	local old = X.LedgerItem
	X.LedgerItem = function(key)
		if key == "98007" then return {soldPerDay = 1000, sold = 30000} end
		return old(key)
	end
	X.TrendsSlowForget()
end
local function trendsDone(X)
	local ok = W.waitFor(function() local _, busy = X.TrendsData() return not busy end, 60)
	return ok, (X.TrendsData())
end
local function countBuilds(X)
	local c = {n = 0}
	local old = X.TrendsBuilder
	X.TrendsBuilder = function(...) c.n = c.n + 1 return old(...) end
	return c
end
local function tipOf(f) W.hover(f) local t = W.tipText() W.unhover(f) return t end
local function basket(res)
	local set = {}
	for _, e in ipairs(res and res.index[7] and res.index[7].items or {}) do set[e.key] = true end
	return set
end
local function keysOf(tbl)
	local out = {}
	for i, r in ipairs(tbl.items) do out[i] = r.key end
	table.sort(out)
	return table.concat(out, ",")
end

T.scene("trends slow 57: the rule - gold traded a day, sure or not, the sources", function()
	local X = W.start()
	setup(X)
	local S = X.S()
	T.check("on by default", S.trendsSlow, true)
	T.check("the limit: 10 gold", X.TrendsSlowGold(), 10)
	local on = X.TrendsFilterOn()
	T.check("the filter's slow part: 10 gold in copper", on and on.slow, 100000)
	-- cheap junk with few sales
	local m = X.TrendsTrade("98001")
	T.ok("mushroom: worked out from the full scans", m and m.how == "scans", m and m.how)
	T.ok("mushroom: 7 days compared (the scan points kept 7 days)", m and m.days > 6.9 and m.days < 7.1, m and m.days)
	T.check("mushroom: units gone (25 every other scan)", m and m.units, 175)
	T.ok("mushroom: under a gold a day", m and m.gold < 10000 and m.high < 10000, m and m.gold)
	T.check("mushroom: slow", X.TrendsSlow("98001", nil, 100000), true)
	T.check("mushroom: left out as slow", select(2, X.TrendsSkip("98001", nil, X.TrendsPicker(), X.TrendsFilterOn())), "slow")
	-- a pricey item nobody buys: none gone in 7 days; even one more sale = 50g / 7 days = under 10g
	local l = X.TrendsTrade("98002")
	T.check("lexicon: nothing gone", l and l.units, 0)
	T.ok("lexicon: one more sale still under 10g", l and l.high < 100000 and l.high > 50000, l and l.high)
	T.check("lexicon: slow", X.TrendsSlow("98002", nil, 100000), true)
	-- cheap, but sells in bulk: 400 units every other scan, 5s each
	local c = X.TrendsTrade("98003")
	T.ok("cloth: about 400 a day", c and c.rate > 390 and c.rate < 440, c and c.rate)
	T.ok("cloth: about 20g a day", c and c.gold > 190000 and c.gold < 230000, c and c.gold)
	T.check("cloth: kept", X.TrendsSlow("98003", nil, 100000), nil)
	T.check("cloth: kept by the skip", X.TrendsSkip("98003", nil, X.TrendsPicker(), X.TrendsFilterOn()), nil)
	-- not enough data: two full scans (12 hours) = not known, kept
	T.check("new trinket: not known", X.TrendsTrade("98004"), nil)
	T.check("new trinket: kept", X.TrendsSkip("98004", nil, X.TrendsPicker(), X.TrendsFilterOn()), nil)
	-- a day of scans of a 300g item with none gone: one more sale would be 300g a day - not sure, kept
	local rr = X.TrendsTrade("98005")
	T.ok("relic: known (a day of scans)", rr ~= nil and rr.units == 0)
	T.ok("relic: one more sale = 300g a day", rr and rr.high >= 3000000, rr and rr.high)
	T.check("relic: kept", X.TrendsSlow("98005", nil, 100000), nil)
	-- the sales speed, when it watched long enough, goes before the full scans (it sees what was bought)
	local g = X.TrendsTrade("98006")
	T.check("gadget: from the sales speed", g and g.how, "speed")
	T.ok("gadget: 2 a day", g and math.abs(g.rate - 2) < 0.01, g and g.rate)
	T.check("gadget: slow (2g, one more = 3g a day)", X.TrendsSlow("98006", nil, 100000), true)
	-- your own sales count when more
	local b = X.TrendsTrade("98007")
	T.ok("brew: your 1,000 a day count", b and b.own == 1000 and b.rate == 1000, b and b.rate)
	T.check("brew: kept", X.TrendsSlow("98007", nil, 100000), nil)
	-- no usual price: not known
	X.Record("98099", X.Now() - 30, nil, nil, 0, 0, "Nothing Yet", 1)
	T.check("no usual price: not known", X.TrendsTrade("98099"), nil)
	-- worked out once, kept (the same table) until the item's price or the full scans change
	T.ok("kept for the day", X.TrendsTrade("98001") == m)
	W.advance(600)
	local t = X.Now()
	table.insert(X.Realm().scans, {t = t, kind = "full", items = 7, auctions = 100})
	X.Record("98001", t, 4, 4, 100, 3, "Junk Mushroom", 1)
	local m2 = X.TrendsTrade("98001")
	T.ok("a new full scan: worked out again", m2 ~= m and m2.units > m.units, m2 and m2.units)
	-- a higher limit leaves out the cloth too; the limit is applied each time (nothing worked out again)
	T.check("cloth at 30g: slow", X.TrendsSlow("98003", nil, 300000), true)
	-- off: nothing slow left out
	S.trendsSlow = false
	S.trendsFilter, S.trendsTrashGreens = false, false
	T.check("all off: no filter", X.TrendsFilterOn(), false)
	T.check("off: the mushroom kept", X.TrendsSkip("98001", nil, X.TrendsPicker(), X.TrendsFilterOn()), nil)
	T.ok("off: the hover note has no slow sentence", not has(X.TrendsFilterNote(), "Slow items"), X.TrendsFilterNote())
end)

T.scene("trends slow 57: the index, the groups and What changed leave slow items out; the texts", function()
	local X = W.start()
	setup(X)
	local res = X.TrendsRun({periods = {7}, groups = true})
	local set = basket(res)
	T.check("index: slow items left out", res.leftBy.slow, NSLOW)
	T.ok("index: no mushroom, lexicon or gadget in the basket", not set["98001"] and not set["98002"] and not set["98006"])
	T.ok("index: cloth and brew in", set["98003"] and set["98007"])
	T.check("index: the relic not left out (too young for the basket)", X.TrendsSkip("98005", nil, X.TrendsPicker(), X.TrendsFilterOn()), nil)
	T.check("the left-out text", X.TrendsLeftText(res.left, res.leftBy), "3 slow items left out")
	T.check("the left-out text with other parts", X.TrendsLeftText(6, {grey = 1, ["green gear"] = 2, slow = 3}),
		"1 grey items and white gear left out, 2 trash greens left out, 3 slow items left out")
	T.check("groups: the items counted", res.groups.all.items, 7 - NSLOW)
	local C = X.TrendsChangesRun(X.Now() - 2 * DAY)
	local risers = {}
	for _, r in ipairs(C.risers) do risers[r.key] = true end
	T.ok("what changed: the cloth rose, the mushroom (also 20% up) left out", risers["98003"] and not risers["98001"])
	T.check("what changed: left out", C.leftBy.slow, NSLOW)
	local note = X.TrendsFilterNote()
	T.ok("the hover note says it", has(note, "Slow items are left out: under 10g traded a day"), note)
	-- the limit raised: the cloth (about 20g a day) and the brew (your 1,000 a day x 2s = 20g) too
	X.TrendsSetSlowGold(30)
	res = X.TrendsRun({periods = {7}, groups = true})
	T.check("30g: two more left out", res.leftBy.slow, NSLOW + 2)
	T.ok("30g: the hover note", has(X.TrendsFilterNote(), "under 30g traded a day"))
	-- the item picker keeps its own count: an item outside the picker is not counted as slow
	X.TrendsSetPicker({cat = "4", label = "Armor"})
	res = X.TrendsRun({periods = {7}, groups = true})
	T.check("picker + slow: the picker first", res.leftBy.slow or 0, 0)
	T.ok("picker + slow: all outside", res.outside == 7, res.outside)
end)

T.scene("trends slow 57: the second row - tick box, limit, note, redo, remembered, tracked table untouched", function()
	local X = W.start()
	setup(X)
	X.SetWatched("98001", true) -- the junk mushroom tracked: the tracked table always shows it
	local builds = countBuilds(X)
	X.UI.Toggle()
	X.UI.Open("trends")
	W.advance(0.3)
	local ok, res = trendsDone(X)
	W.advance(0.3)
	local p = X.UI.tabs.trends.panel
	local bar = p.picker
	local ip = p.pages.index
	T.ok("worked out", ok and res ~= nil)
	T.ok("the tick box is there, ticked", bar.slow and bar.slow:IsVisible() and bar.slow:GetChecked())
	T.ok("its words", has(W.plain(bar.slow.label.text), "Filter out slow items: under"), bar.slow.label.text)
	T.check("the limit box", bar.slowGold.text, "10")
	T.ok("after the box", has(W.plain(bar.slowAfter.text), "gold traded a day"))
	local tip = tipOf(bar.slow)
	T.ok("its hover: the rule", has(tip, "usual price x how many sell a day") and has(tip, "only when XNAH is sure") and
		has(tip, "stay in") and has(tip, "tracked items"), tip)
	T.ok("the limit box's hover", has(tipOf(bar.slowGold), "Gold traded a day"))
	T.ok("second row: under the first", select(5, bar.slow:GetPoint(1)) < select(5, bar.greens:GetPoint(1)))
	T.check("pages start under it: 528 high", select(2, ip:GetSize()), 528)
	T.ok("the index foot", has(W.plain(ip.foot.text), "3 slow items left out"), ip.foot.text)
	local note = W.plain(bar.note.text)
	T.ok("the note: what is left out", has(note, "Left out: grey items and white gear, trash greens, items under 10g traded a day"),
		note)
	local ntip = tipOf(bar.noteHot)
	T.ok("the note's hover says it all", has(ntip, "Slow items are left out") and has(ntip, "Grey items"), ntip)
	-- a new limit: typed, Enter -> the pages redo
	local n0 = builds.n
	W.type(bar.slowGold, "30")
	W.advance(2)
	T.check("the limit: 30", X.S().trendsSlowGold, 30)
	ok, res = trendsDone(X)
	W.advance(0.3)
	T.ok("worked out again", builds.n > n0)
	T.ok("the foot: two more", has(W.plain(ip.foot.text), "5 slow items left out"), ip.foot.text)
	T.ok("the note: the new limit", has(W.plain(bar.note.text), "items under 30g traded a day"), bar.note.text)
	-- nonsense typed: the limit stays
	W.type(bar.slowGold, "0")
	W.advance(2)
	T.check("0 refused: still 30", X.S().trendsSlowGold, 30)
	T.check("the box shows 30 again", bar.slowGold.text, "30")
	-- What changed: the lists leave slow items out, the tracked table does not
	W.click("What changed", p)
	W.advance(0.3)
	W.waitFor(function() local _, b = X.TrendsChanges("visit", X.Now() - DAY) return not b end, 30)
	X.UI.Refresh(true)
	W.advance(0.5)
	local pg = p.pages.changes
	T.ok("what changed: the line", has(W.plain(pg.since.text), "5 slow items left out"), pg.since.text)
	T.check("the tracked table: the mushroom is there", keysOf(pg.tracked), "98001")
	-- untick: every slow item back
	n0 = builds.n
	bar.slow:Click("LeftButton")
	T.check("unticked", X.S().trendsSlow, false)
	W.click("Market index", p)
	ok, res = trendsDone(X)
	W.advance(0.3)
	T.ok("worked out again", builds.n > n0)
	T.ok("the foot: no slow items", not has(W.plain(ip.foot.text), "slow"), ip.foot.text)
	T.ok("the note without it", not has(W.plain(bar.note.text), "traded a day"), bar.note.text)
	-- the note when only a tick box filters (the leftover from v0.17.0: it said "Showing every item")
	X.S().trendsFilter = false
	X.UI.Refresh(true)
	W.advance(0.3)
	T.check("only trash greens on: the note", W.plain(bar.note.text), "Left out: trash greens")
	X.TrendsSetTrashGreens(false)
	X.UI.Refresh(true)
	W.advance(0.3)
	T.check("nothing on: every item", W.plain(bar.note.text), "Showing every item")
	X.TrendsSetSlow(true)
	X.UI.Refresh(true)
	W.advance(0.3)
	T.check("only slow on: the note", W.plain(bar.note.text), "Left out: items under 30g traded a day")
	X.TrendsSetPicker({cat = "7", label = "Trade Goods"})
	X.UI.Refresh(true)
	W.advance(0.3)
	T.check("picker + slow: the note", W.plain(bar.note.text),
		"Showing only: Trade Goods  -  left out: items under 30g traded a day")
	-- the size page hides the row
	W.click("Auction house size", p)
	W.advance(0.3)
	T.ok("size: the second row hides", not bar.slow:IsVisible() and not bar.slowGold:IsVisible() and not bar.note:IsVisible())
	W.click("Market index", p)
	W.advance(0.3)
	-- remembered
	X.TrendsSetSlow(false)
	X = W.reload()
	W.advance(1)
	T.check("remembered: off", X.S().trendsSlow, false)
	T.check("remembered: 30 gold", X.S().trendsSlowGold, 30)
end)
