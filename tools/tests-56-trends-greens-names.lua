-- XNAH test scenes, part 56: the two tick boxes in the Trends picker row (after v0.17.0, Xn: a "Filter out trash
-- greens" box, on by default, and "shorten everything in that list to 'X of shadow wrath' instead of having the full
-- name").
-- Trash greens (setting trendsTrashGreens, X.TrendsSetTrashGreens): on = green weapons and armour left out except
-- "of ... Wrath" / "of ... Protection" records; off = every green item back. Apart from the Settings tick box (grey items
-- and white gear, trendsFilter). The index, the groups and What changed follow; the left-out texts name each part; a
-- change throws away what was worked out; remembered; someone who had the whole filter off keeps the greens in.
-- Shorten names (setting trendsShortNames, X.TrendsItemName / X.BonusPart): a Wrath / Protection item shows
-- "... of Shadow Wrath" in What changed's lists, the tracked items table and the Item groups movers; the full name on the
-- row's hover and in the copied list; items without such a bonus (fixed-name gear, Elixir of the Owl, a scroll whose
-- name ends like a bonus) keep their whole name; sorting by the Item column groups the items of one bonus; off = full
-- names; no redo of the pages; remembered.
-- Every scene title starts with "trends greens 56" (node tools/test.js 56, or ... trends).

local DAY = 86400
local function has(text, part) return type(text) == "string" and text:find(part, 1, true) ~= nil end

-- id = {name (the item's own, as the game has it), quality, class, subclass, type name}
local ITEMS = {
	[97001] = {"Tearfall Bracers", 2, 4, 1, "Cloth"},
	[97002] = {"Plain Green Boots", 2, 4, 2, "Leather"},
	[97003] = {"Gloves of Shadow Wrath", 2, 4, 1, "Cloth"},    -- fixed-name gear: its own name ends that way
	[97004] = {"Elixir of the Owl", 1, 0, 2, "Elixir"},
	[97005] = {"Scroll of Shadow Protection", 1, 0, 8, "Scroll"}, -- not gear: never cut, whatever its name
	[97006] = {"High Councillor's Robe", 2, 4, 1, "Cloth"},
	[97007] = {"Broken Fang", 0, 15, 0, "Junk"},
	[97008] = {"Plain Sword", 1, 2, 7, "Swords"},
	[97009] = {"Test Linen", 1, 7, 5, "Cloth"},
	[97010] = {"Runed Ring", 2, 4, 0, "Miscellaneous"},
	[97011] = {"Mystic Blade", 2, 2, 7, "Swords"},
}
-- key = {name as saved, quality}
local KEYS = {
	["97001:14340"] = "Tearfall Bracers of Shadow Wrath",
	["97001:14321"] = "Tearfall Bracers of Fire Protection",
	["97001"] = "Tearfall Bracers",                  -- every other bonus: the plain record (trash green)
	["97002"] = "Plain Green Boots",                 -- trash green
	["97003"] = "Gloves of Shadow Wrath",            -- trash green (no random bonus)
	["97004"] = "Elixir of the Owl",
	["97005"] = "Scroll of Shadow Protection",
	["97006:14340"] = "High Councillor's Robe of Shadow Wrath",
	["97007"] = "Broken Fang",                       -- grey
	["97008"] = "Plain Sword",                       -- white gear
	["97009"] = "Test Linen",
	["97010"] = "Runed Ring of Frozen Wrath",        -- an old plain record saved under a bonus name: trash green
	["97011"] = "Mystic Blade of Shadow Wrath",      -- the same, the game has not loaded the blade (no base name)
}
local GREENS = {["97001"] = true, ["97002"] = true, ["97003"] = true, ["97010"] = true, ["97011"] = true}
local BASIC = {["97007"] = true, ["97008"] = true}
local ALL, NGREENS, NBASIC = 13, 5, 2

local function setup(X)
	for id, e in pairs(ITEMS) do
		W.items[id] = {name = e[1], quality = e[2], sell = 10, stack = e[3] == 7 and 20 or 1, class = e[3], subClass = e[4],
			subType = e[5]}
	end
	W.items[97011].uncached = true
	W.SUFFIXES[14340], W.SUFFIXES[14321] = "of Shadow Wrath", "of Fire Protection"
	-- 8 days of prices, each 10% dearer today: every item in the 7-day basket and a riser
	for key, name in pairs(KEYS) do
		local q = ITEMS[X.KeyID(key)][2]
		for k = 7, 0, -1 do
			local p = k == 0 and 1100 or 1000
			X.Record(key, X.Now() - k * DAY - 60, p, p, 20, 2, name, q)
		end
	end
end
local function basketKeys(idx)
	local set = {}
	for _, e in ipairs(idx and idx.items or {}) do set[e.key] = true end
	return set
end
local function countBuilds(X)
	local c = {n = 0}
	local old = X.TrendsBuilder
	X.TrendsBuilder = function(...) c.n = c.n + 1 return old(...) end
	return c
end
local function trendsDone(X)
	local ok = W.waitFor(function() local _, busy = X.TrendsData() return not busy end, 60)
	return ok, (X.TrendsData())
end
local function tipOf(f) W.hover(f) local t = W.tipText() W.unhover(f) return t end
local function run(X) return X.TrendsRun({periods = {7}, groups = true}) end

T.scene("trends greens 56: trash greens - the rule, both settings, the left-out texts", function()
	local X = W.start()
	setup(X)
	local S = X.S()
	T.check("on by default", S.trendsTrashGreens, true)
	T.check("the Settings part on by default", S.trendsFilter, true)
	for key in pairs(KEYS) do
		T.check("both on: " .. key, X.TrendsKeep(key), not GREENS[key] and not BASIC[key])
	end
	local res = run(X)
	T.check("both on: basket", res.index[7].basket, ALL - NGREENS - NBASIC)
	T.check("both on: left out", res.left, NGREENS + NBASIC)
	T.check("both on: trash greens counted apart", res.leftBy["green gear"], NGREENS)
	T.check("both on: the text", X.TrendsLeftText(res.left, res.leftBy), "2 grey items and white gear left out, 5 trash greens left out")
	local note = X.TrendsFilterNote()
	T.ok("both on: the hover note names both", has(note, "Grey items and white weapons and armour") and
		has(note, "Green weapons and armour are left out except") and has(note, "Filter out trash greens"), note)
	T.check("both on: Armor = the three Wrath / Protection records", res.groups.Armor and res.groups.Armor.items, 3)
	-- trash greens off: every green item back, grey and white gear still out
	T.check("off: changed", X.TrendsSetTrashGreens(false), true)
	T.check("off: the setting", S.trendsTrashGreens, false)
	T.check("off again: nothing changed", X.TrendsSetTrashGreens(false), false)
	for key in pairs(KEYS) do
		T.check("greens off: " .. key, X.TrendsKeep(key), not BASIC[key])
	end
	res = run(X)
	local b = basketKeys(res.index[7])
	T.check("greens off: basket", res.index[7].basket, ALL - NBASIC)
	T.ok("greens off: the plain bracers, boots, fixed-name gloves are in", b["97001"] and b["97002"] and b["97003"])
	T.check("greens off: the text", X.TrendsLeftText(res.left, res.leftBy), "2 grey items and white gear left out")
	T.check("greens off: Armor = every green piece", res.groups.Armor and res.groups.Armor.items, 7)
	T.ok("greens off: the note without the greens", not has(X.TrendsFilterNote(), "Green weapons"), X.TrendsFilterNote())
	local C = X.TrendsChangesRun(X.Now() - 2 * DAY)
	T.check("greens off: what changed sees", C.seen, ALL - NBASIC)
	T.check("greens off: what changed left out", C.left, NBASIC)
	-- the Settings part off, trash greens on: grey and white in, the greens out
	X.TrendsSetTrashGreens(true)
	S.trendsFilter = false
	for key in pairs(KEYS) do
		T.check("basic off: " .. key, X.TrendsKeep(key), not GREENS[key])
	end
	res = run(X)
	T.check("basic off: basket", res.index[7].basket, ALL - NGREENS)
	T.check("basic off: the text", X.TrendsLeftText(res.left, res.leftBy), "5 trash greens left out")
	note = X.TrendsFilterNote()
	T.ok("basic off: the note names only the greens", has(note, "Green weapons") and not has(note, "Grey items"), note)
	C = X.TrendsChangesRun(X.Now() - 2 * DAY)
	T.check("basic off: what changed left out", C.left, NGREENS)
	T.check("basic off: what changed, by why", C.leftBy["green gear"], NGREENS)
	local risers = {}
	for _, r in ipairs(C.risers) do risers[r.key] = true end
	T.ok("basic off: the grey fang rose, the plain boots are in no list", risers["97007"] and not risers["97002"])
	-- both off: everything
	X.TrendsSetTrashGreens(false)
	S.trendsSlow = false -- (the slow items, after v0.18.0: tests-57)
	T.ok("both off: no filter", not X.TrendsFilterOn())
	res = run(X)
	T.check("both off: basket = every item", res.index[7].basket, ALL)
	T.check("both off: nothing left out", res.left, 0)
	T.check("both off: no text", X.TrendsLeftText(5, {grey = 5}), "")
	T.check("both off: no note", X.TrendsFilterNote(), "")
	-- X.TrendsSkip with true = both parts (callers from before the split)
	T.check("skip with true: the boots", X.TrendsSkip("97002", nil, X.TrendsPicker(), true), "filter")
	T.check("skip with {greens}: the fang kept", X.TrendsSkip("97007", nil, X.TrendsPicker(), {greens = true}), nil)
end)

T.scene("trends greens 56: the trash greens tick box - redo, texts, remembered, the Settings box apart", function()
	local X = W.start()
	setup(X)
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
	T.ok("the tick box is there, ticked", bar.greens and bar.greens:IsVisible() and bar.greens:GetChecked())
	T.ok("its label", has(W.plain(bar.greens.label.text), "Filter out trash greens"))
	local tip = tipOf(bar.greens)
	T.ok("its hover", has(tip, "\"of ... Wrath\" and \"of ... Protection\"") and has(tip, "Unticked: every green item") and
		has(tip, "Settings"), tip)
	T.ok("the foot names both parts", has(W.plain(ip.foot.text), "2 grey items and white gear left out, 5 trash greens left out"),
		ip.foot.text)
	-- untick: the pages redo
	local n0 = builds.n
	bar.greens:Click("LeftButton")
	T.check("unticked", X.S().trendsTrashGreens, false)
	T.check("the Settings part untouched", X.S().trendsFilter, true)
	local _, busy = X.TrendsData()
	T.ok("worked out again", busy == true)
	ok, res = trendsDone(X)
	W.advance(0.3)
	T.ok("done", ok and builds.n > n0)
	T.check("basket: every green item back", res and res.index[7].basket, ALL - NBASIC)
	T.ok("the foot: only grey and white", has(W.plain(ip.foot.text), "2 grey items and white gear left out") and
		not has(W.plain(ip.foot.text), "trash greens"), ip.foot.text)
	T.ok("the box shows it", not bar.greens:GetChecked())
	-- the other pages
	W.click("Item groups", p)
	trendsDone(X)
	W.advance(0.5)
	T.ok("groups: the foot", has(W.plain(p.pages.groups.foot.text), "2 grey items and white gear left out") and
		not has(W.plain(p.pages.groups.foot.text), "trash greens"), p.pages.groups.foot.text)
	W.click("What changed", p)
	W.waitFor(function() local _, b = X.TrendsChanges("visit", X.Now() - DAY) return not b end, 30)
	X.UI.Refresh(true)
	W.advance(0.3)
	T.ok("what changed: the line", has(W.plain(p.pages.changes.since.text), "(2 grey items and white gear left out)"),
		p.pages.changes.since.text)
	-- tick again
	bar.greens:Click("LeftButton")
	T.check("ticked again", X.S().trendsTrashGreens, true)
	W.waitFor(function() local _, b = X.TrendsChanges("visit", X.Now() - DAY) return not b end, 30)
	X.UI.Refresh(true)
	W.advance(0.3)
	T.ok("what changed: both parts", has(W.plain(p.pages.changes.since.text), "2 grey items and white gear left out, 5 trash greens left out"),
		p.pages.changes.since.text)
	-- the Settings tick box is only grey and white
	X.UI.Open("scan")
	W.advance(0.3)
	local box = W.findButton("Trends: leave out grey items and white gear", X.UI.tabs.scan.panel)
	T.ok("Settings: the tick box", box ~= nil)
	T.ok("Settings: no word of green gear in its text", box and not has(W.plain(W.buttonText(box)), "green"))
	if box then
		box:Click()
		T.check("Settings box off", X.S().trendsFilter, false)
		T.check("Settings box: the trash greens stay on", X.S().trendsTrashGreens, true)
	end
	-- the size page hides it
	X.UI.Open("trends")
	W.advance(0.3)
	W.click("Auction house size", p)
	W.advance(0.3)
	T.ok("size: the tick boxes hide with the picker", not bar.greens:IsVisible() and not bar.short:IsVisible())
	W.click("Market index", p)
	W.advance(0.3)
	-- remembered
	X.TrendsSetTrashGreens(false)
	X = W.reload()
	W.advance(1)
	T.check("remembered: trash greens off", X.S().trendsTrashGreens, false)
	T.check("remembered: the Settings part off", X.S().trendsFilter, false)
	-- someone who had the whole filter off before the split: the greens stay in
	X.S().trendsTrashGreens = nil
	X.S().trendsFilter = false
	X = W.reload()
	W.advance(1)
	T.check("the old filter off: trash greens off too", X.S().trendsTrashGreens, false)
	X.S().trendsTrashGreens = nil
	X.S().trendsFilter = true
	X = W.reload()
	W.advance(1)
	T.check("the old filter on: trash greens on", X.S().trendsTrashGreens, true)
end)

T.scene("trends greens 56: shorten names - which items, the text", function()
	local X = W.start()
	setup(X)
	T.check("on by default", X.S().trendsShortNames, true)
	local function name(key) local shown, full, cut = X.TrendsItemName(key) return shown .. " | " .. full .. " | " .. tostring(cut) end
	T.check("Shadow Wrath record", name("97001:14340"), "... of Shadow Wrath | Tearfall Bracers of Shadow Wrath | true")
	T.check("Fire Protection record", name("97001:14321"), "... of Fire Protection | Tearfall Bracers of Fire Protection | true")
	T.check("the robe", name("97006:14340"), "... of Shadow Wrath | High Councillor's Robe of Shadow Wrath | true")
	T.check("the plain bracers (no bonus known)", name("97001"), "Tearfall Bracers | Tearfall Bracers | false")
	T.check("fixed-name gloves (no bonus)", name("97003"), "Gloves of Shadow Wrath | Gloves of Shadow Wrath | false")
	T.check("Elixir of the Owl", name("97004"), "Elixir of the Owl | Elixir of the Owl | false")
	T.check("a scroll whose name ends like a bonus (not gear)", name("97005"), "Scroll of Shadow Protection | Scroll of Shadow Protection | false")
	T.check("linen", name("97009"), "Test Linen | Test Linen | false")
	T.check("an old plain record under a bonus name (base name loaded)", name("97010"), "... of Frozen Wrath | Runed Ring of Frozen Wrath | true")
	T.check("the same, base name not loaded: whole", name("97011"), "Mystic Blade of Shadow Wrath | Mystic Blade of Shadow Wrath | false")
	T.check("X.BonusPart: record key", X.BonusPart("97001:14340"), "of Shadow Wrath")
	T.check("X.BonusPart: a bonus not split", X.BonusPart("97001:14330"), nil)
	T.check("X.BonusPart: fixed-name gloves", X.BonusPart("97003"), nil)
	-- the sort: by what is shown, the items of one bonus together
	local keys = {"97009", "97001:14340", "97004", "97006:14340", "97001:14321"}
	table.sort(keys, function(a, b) return X.TrendsItemSort(a) < X.TrendsItemSort(b) end)
	T.check("sorted: elixir, Fire Protection, the two Shadow Wrath (by full name), linen", table.concat(keys, ","),
		"97004,97001:14321,97006:14340,97001:14340,97009")
	-- off: full names
	T.check("off: changed", X.TrendsSetShortNames(false), true)
	T.check("off", name("97001:14340"), "Tearfall Bracers of Shadow Wrath | Tearfall Bracers of Shadow Wrath | false")
	table.sort(keys, function(a, b) return X.TrendsItemSort(a) < X.TrendsItemSort(b) end)
	T.check("off: sorted by full name", table.concat(keys, ","), "97004,97006:14340,97001:14321,97001:14340,97009")
	T.check("off again: nothing changed", X.TrendsSetShortNames(false), false)
end)

-- opens What changed with the last 7 days
local function changesPage(X)
	if not X.UI.Frame() or not X.UI.Frame():IsShown() then X.UI.Toggle() end
	X.UI.Open("trends")
	W.advance(0.3)
	local p = X.UI.tabs.trends.panel
	W.click("What changed", p)
	W.advance(0.3)
	W.click("7 days", p.pages.changes)
	W.waitFor(function() local _, b = X.TrendsChanges("week", X.Now() - 7 * DAY) return not b end, 30)
	X.UI.Refresh(true)
	W.advance(0.5)
	return p.pages.changes, p
end
-- the shown row of a key in a table (scrolled to the top), its Item cell's text
local function rowOf(tbl, key)
	for i, r in ipairs(tbl.items) do
		if r.key == key then
			local rf = tbl.rows[i - (tbl.offset or 0)]
			return rf, rf and rf.cols and rf.cols[1] and W.plain(rf.cols[1].text) or nil
		end
	end
end
local function keysOf(tbl)
	local out = {}
	for i, r in ipairs(tbl.items) do out[i] = r.key end
	return table.concat(out, ",")
end

T.scene("trends greens 56: shorten names in every Trends list - cells, hover, copy, sort, the tick box, remembered", function()
	local X = W.start()
	setup(X)
	for _, key in ipairs({"97006:14340", "97004", "97001:14321", "97009", "97001:14340"}) do X.SetWatched(key, true) end
	local builds = countBuilds(X)
	local pg, p = changesPage(X)
	local bar = p.picker
	T.ok("the tick box is there, ticked", bar.short and bar.short:IsVisible() and bar.short:GetChecked())
	local tip = tipOf(bar.short)
	T.ok("its hover", has(tip, "... of Shadow Wrath") and has(tip, "Hover a row for the full name") and has(tip, "Elixir of the Owl"), tip)
	-- What changed: the risers list
	local risers = pg.lists[1].tbl
	local rf, text = rowOf(risers, "97001:14340")
	T.ok("risers: the Shadow Wrath bracers shortened", has(text, "... of Shadow Wrath") and not has(text, "Tearfall"), text)
	local _, t2 = rowOf(risers, "97004")
	T.ok("risers: the elixir whole", has(t2, "Elixir of the Owl") and not has(t2, "..."), t2)
	local _, t3 = rowOf(risers, "97005")
	T.ok("risers: the scroll whole", has(t3, "Scroll of Shadow Protection"), t3)
	-- the hover: the game's tooltip names the item in full (the stand-in's does), nothing added
	if rf then
		tip = tipOf(rf)
		T.ok("hover: the full name", has(tip, "Tearfall Bracers of Shadow Wrath"), tip)
		T.ok("hover: no extra line when the tooltip already says it", not has(tip, "Full name:"), tip)
		-- a tooltip that shows only the base name: the full name is added
		local tipFrame = W.env.GameTooltip
		local old = tipFrame.GetItem
		tipFrame.GetItem = function() return "Tearfall Bracers" end
		tip = tipOf(rf)
		tipFrame.GetItem = old
		T.ok("hover: the full name added", has(tip, "Full name: Tearfall Bracers of Shadow Wrath"), tip)
	end
	local erf = rowOf(risers, "97004")
	if erf then
		local tipFrame = W.env.GameTooltip
		local old = tipFrame.GetItem
		tipFrame.GetItem = function() return "Something else" end
		tip = tipOf(erf)
		tipFrame.GetItem = old
		T.ok("hover of a whole name: no line added", not has(tip, "Full name:"), tip)
	end
	-- the copied list has full names
	local copy = risers:AsText()
	T.ok("copy: full names", has(copy, "Tearfall Bracers of Shadow Wrath") and not has(copy, "... of"), copy)
	-- the tracked items table
	local tbl = pg.tracked
	T.check("tracked: your order", keysOf(tbl), "97006:14340,97004,97001:14321,97009,97001:14340")
	local _, rt = rowOf(tbl, "97006:14340")
	T.ok("tracked: the robe shortened", has(rt, "... of Shadow Wrath") and not has(rt, "Councillor"), rt)
	_, rt = rowOf(tbl, "97001:14321")
	T.ok("tracked: Fire Protection shortened", has(rt, "... of Fire Protection"), rt)
	_, rt = rowOf(tbl, "97009")
	T.ok("tracked: linen whole", has(rt, "Test Linen"), rt)
	local trf = rowOf(tbl, "97006:14340")
	if trf then
		local tipFrame = W.env.GameTooltip
		local old = tipFrame.GetItem
		tipFrame.GetItem = function() return "High Councillor's Robe" end
		tip = tipOf(trf)
		tipFrame.GetItem = old
		T.ok("tracked hover: the full name", has(tip, "Full name: High Councillor's Robe of Shadow Wrath"), tip)
	end
	-- sorted by the Item column: by what is shown
	tbl.headerButtons[1]:Click("LeftButton")
	W.advance(0.2)
	T.check("tracked sorted by item: the two Shadow Wrath together", keysOf(tbl), "97004,97001:14321,97006:14340,97001:14340,97009")
	T.ok("the Item column's hover tells", has(tipOf(tbl.headerButtons[1]), "Shorten names"))
	-- the Item groups movers
	X.S().trendsGroup = "Armor"
	W.click("Item groups", p)
	trendsDone(X)
	W.advance(0.5)
	X.UI.Refresh(true)
	local gp = p.pages.groups
	local mrf, mt = rowOf(gp.risers, "97006:14340")
	T.ok("groups movers: the robe shortened", has(mt, "... of Shadow Wrath") and not has(mt, "Councillor"), mt)
	if mrf then
		local tipFrame = W.env.GameTooltip
		local old = tipFrame.GetItem
		tipFrame.GetItem = function() return "High Councillor's Robe" end
		tip = tipOf(mrf)
		tipFrame.GetItem = old
		T.ok("groups movers hover: the full name", has(tip, "Full name: High Councillor's Robe of Shadow Wrath"), tip)
	end
	-- the tick box off: full names, the pages not worked out again
	local n0 = builds.n
	bar.short:Click("LeftButton")
	T.check("unticked", X.S().trendsShortNames, false)
	W.advance(0.5)
	_, mt = rowOf(gp.risers, "97006:14340")
	T.ok("groups movers: the whole name", has(mt, "High Councillor's Robe of Shadow Wrath"), mt)
	W.click("What changed", p)
	W.advance(0.5)
	_, text = rowOf(risers, "97001:14340")
	T.ok("risers: the whole name", has(text, "Tearfall Bracers of Shadow Wrath"), text)
	_, rt = rowOf(tbl, "97006:14340")
	T.ok("tracked: the whole name", has(rt, "High Councillor's Robe of Shadow Wrath"), rt)
	T.check("tracked sorted by item (whole names)", keysOf(tbl), "97004,97006:14340,97001:14321,97001:14340,97009")
	if trf then
		tip = tipOf(rowOf(tbl, "97006:14340"))
		T.ok("off: no line added", not has(tip, "Full name:"), tip)
	end
	T.check("names only: not worked out again", builds.n, n0)
	-- remembered
	X = W.reload()
	W.advance(1)
	T.check("remembered: off", X.S().trendsShortNames, false)
	X.UI.Toggle()
	X.UI.Open("trends")
	W.advance(0.3)
	T.ok("after the reload: the box unticked", not X.UI.tabs.trends.panel.picker.short:GetChecked())
end)
