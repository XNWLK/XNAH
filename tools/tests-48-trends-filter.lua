-- XNAH test scenes, part 48: the smart filter of the Trends pages (Trends.lua, X.TrendsLeaveOut / X.TrendsKeep, setting
-- trendsFilter, on by default): grey items always left out, white weapons and armour left out (white cloth and the
-- like kept), green weapons and armour left out except "of ... Wrath" / "of ... Protection" items (by the end of the
-- name, else - no bonus in the name - by Forever's bonus number; no bonus at all = left out), green trade goods and
-- recipes kept, blue kept;
-- the settings off (after v0.17.0 the green part is its own setting, trendsTrashGreens: tests-56); the Settings tick box
-- (grey items and white gear) throws away what was worked out; an item whose quality the game has not
-- given yet is kept, asked for, and the pages are worked out again once its quality comes in different.

local DAY = 86400
local function has(text, part) return type(text) == "string" and text:find(part, 1, true) ~= nil end

-- id = {name, quality, item class, subgroup}
local ITEMS = {
	[95001] = {"Broken Fang", 0, 15, "Junk"},
	[95002] = {"Plain Sword", 1, 2, "Swords"},
	[95003] = {"Test Linen", 1, 7, "Cloth"},
	[95010] = {"Mercurial Cloak", 2, 4, "Cloth"},
	[95011] = {"Jade Bracers", 2, 4, "Mail"},
	[95012] = {"Runed Ring", 2, 4, "Miscellaneous"},
	[95013] = {"Plain Green Boots", 2, 4, "Leather"},
	[95014] = {"Test Essence", 2, 7, "Enchanting"},
	[95015] = {"Blue Helm", 3, 4, "Plate"},
	[95016] = {"Pattern: Test Gloves", 2, 9, "Leatherworking"},
	[95019] = {"Worn Sash", 1, 4, "Cloth"},
	[95021] = {"Gloves of Shadow Wrath", 2, 4, "Cloth"},
	[95023] = {"Odd Cloak", 2, 4, "Cloth"},
}
-- key = {name as saved, what the filter does: false = kept, else why it is left out}
local KEYS = {
	["95001"] = {"Broken Fang", "grey"},
	["95002"] = {"Plain Sword", "white gear"},
	["95003"] = {"Test Linen", false},
	["95010:14340"] = {"Mercurial Cloak of Shadow Wrath", false},
	["95010:14321"] = {"Mercurial Cloak of Fire Protection", false},
	["95010:14330"] = {"Mercurial Cloak of the Bandit", "green gear"},
	["95011:14340"] = {"Jade Bracers", false},                     -- saved under the plain name: known by its bonus number
	["95012:99999"] = {"Runed Ring of Frozen Wrath", "green gear"}, -- a bonus number not Wrath / Protection: the number decides (the split)
	["95013"] = {"Plain Green Boots", "green gear"},
	["95014"] = {"Test Essence", false},
	["95015"] = {"Blue Helm", false},
	["95016"] = {"Pattern: Test Gloves", false},
	["95019:14340"] = {"Worn Sash of Shadow Wrath", "white gear"}, -- white: the Wrath exception is for green only
	["95021"] = {"Gloves of Shadow Wrath", "green gear"},          -- no random bonus at all: left out
	["95023:14340"] = {"Odd Cloak of the Bandit", false},          -- a Wrath number: kept (since the split the number decides)
}
local KEPT, LEFT = 8, 7

local function setup(X)
	for id, e in pairs(ITEMS) do
		W.items[id] = {name = e[1], quality = e[2], sell = 10, stack = e[3] == 7 and 20 or 1, class = e[3], subType = e[4]}
	end
	W.SUFFIXES[14340], W.SUFFIXES[14321], W.SUFFIXES[14330] = "of Shadow Wrath", "of Fire Protection", "of the Bandit"
	-- 8 days of prices: every item in the basket of the 7-day index; each 10% dearer today
	for key, e in pairs(KEYS) do
		local q = ITEMS[X.KeyID(key)][2]
		for k = 7, 0, -1 do
			local p = k == 0 and 1100 or 1000
			X.Record(key, X.Now() - k * DAY - 60, p, p, 20, 2, e[1], q)
		end
	end
end
local function basketKeys(idx)
	local set = {}
	for _, e in ipairs(idx and idx.items or {}) do set[e.key] = true end
	return set
end
local function count(set) local n = 0 for _ in pairs(set) do n = n + 1 end return n end
-- counts the times the index is worked out
local function countBuilds(X)
	local c = {n = 0}
	local old = X.TrendsBuilder
	X.TrendsBuilder = function(...) c.n = c.n + 1 return old(...) end
	return c
end
local function trendsDone(X, P)
	local ok = W.waitFor(function() local _, busy = X.TrendsData(P and {P} or nil) return not busy end, 60)
	return ok, (X.TrendsData(P and {P} or nil))
end

T.scene("trends filter 48: the rule, item by item", function()
	local X = W.start()
	setup(X)
	T.check("the setting is on by default", X.S().trendsFilter, true)
	T.ok("on", X.TrendsFilterOn())
	for key, e in pairs(KEYS) do
		local want = e[2] or nil
		T.check(key .. " " .. e[1] .. ": " .. tostring(want or "kept"), X.TrendsLeaveOut(key), want)
		T.check(key .. ": kept or not", X.TrendsKeep(key), not want)
	end
	T.ok("Wrath / Protection: by the bonus number", X.TrendsWrathOrProtection("95011:14340", X.Items()["95011:14340"]))
	T.ok("not: a Wrath name with another number (the number decides)", not X.TrendsWrathOrProtection("95012:99999", X.Items()["95012:99999"]))
	T.ok("not: of the Bandit", not X.TrendsWrathOrProtection("95010:14330", X.Items()["95010:14330"]))
	T.ok("not: no random bonus", not X.TrendsWrathOrProtection("95021", X.Items()["95021"]))
	T.ok("a Wrath number: kept whatever the name says", X.TrendsWrathOrProtection("95023:14340", X.Items()["95023:14340"]))
	T.ok("no name yet: by the number", X.TrendsWrathOrProtection("95011:14340", {id = 95011}))
	T.ok("an item the game does not know: kept", X.TrendsLeaveOut("123456", {id = 123456}) == nil)
	-- both settings off: everything kept (the rule itself still says why)
	X.S().trendsFilter = false
	X.S().trendsTrashGreens = false
	X.S().trendsSlow = false -- (the slow items, after v0.18.0: tests-57)
	T.ok("off", not X.TrendsFilterOn())
	T.ok("off: a grey item kept", X.TrendsKeep("95001"))
	T.ok("off: white gear kept", X.TrendsKeep("95002"))
	T.ok("off: green of the Bandit kept", X.TrendsKeep("95010:14330"))
	T.check("off: no left-out text", X.TrendsLeftText(5), "")
	T.check("off: no hover note", X.TrendsFilterNote(), "")
end)

T.scene("trends filter 48: the index, the groups and what changed", function()
	local X = W.start()
	setup(X)
	local res = X.TrendsRun({periods = {7}, groups = true})
	local idx = res.index[7]
	local inBasket = basketKeys(idx)
	T.check("basket: the kept items", idx.basket, KEPT)
	for key, e in pairs(KEYS) do T.check("basket: " .. key, inBasket[key] or false, not e[2]) end
	T.check("left out", res.left, LEFT)
	T.check("left out: grey", res.leftBy.grey, 1)
	T.check("left out: white gear", res.leftBy["white gear"], 2)
	T.check("left out: green gear", res.leftBy["green gear"], 4)
	T.check("groups: all items = the kept ones", res.groups.all.items, KEPT)
	T.check("groups: no Weapons group (the white sword was the only one)", res.groups.Weapons, nil)
	T.check("groups: Armor = the blue helm and the 4 Wrath / Protection items", res.groups.Armor.items, 5)
	T.check("groups: no Miscellaneous (the grey)", res.groups.Miscellaneous, nil)
	T.check("left-out text", X.TrendsLeftText(res.left, res.leftBy), "3 grey items and white gear left out, 4 trash greens left out")
	-- what changed: the items left out are in no list
	local C = X.TrendsChangesRun(X.Now() - 2 * DAY)
	T.check("what changed: left out", C.left, LEFT)
	T.check("what changed: items seen", C.seen, KEPT)
	-- (every item is 10% dearer than at the start: all kept items rose)
	local risers = {}
	for _, r in ipairs(C.risers) do risers[r.key] = true end
	T.check("what changed: risers = the kept items", count(risers), KEPT)
	T.ok("what changed: no grey riser", not risers["95001"])
	T.ok("what changed: no green of the Bandit riser", not risers["95010:14330"])
	T.ok("what changed: Shadow Wrath rose", risers["95010:14340"] == true)
	-- both settings off: every item
	X.S().trendsFilter = false
	X.S().trendsTrashGreens = false
	X.S().trendsSlow = false -- (the slow items, after v0.18.0: tests-57)
	res = X.TrendsRun({periods = {7}, groups = true})
	T.check("off: basket = every item", res.index[7].basket, KEPT + LEFT)
	T.check("off: nothing left out", res.left, 0)
	T.check("off: what changed sees every item", X.TrendsChangesRun(X.Now() - 2 * DAY).seen, KEPT + LEFT)
end)

T.scene("trends filter 48: the Settings tick box works the pages out again", function()
	local X = W.start()
	setup(X)
	local builds = countBuilds(X)
	X.UI.Open("trends")
	W.advance(0.3)
	local done, res = trendsDone(X)
	T.ok("worked out", done and res ~= nil)
	local panel = X.UI.tabs.trends.panel
	local ip = panel.pages.index
	T.check("index: basket", res and res.index[7].basket, KEPT)
	T.ok("index: the foot line tells what was left out", has(W.plain(ip.foot.text), "3 grey items and white gear left out, 4 trash greens left out"),
		ip.foot.text)
	W.hover(ip.tiles[5]) local tip = W.tipText() W.unhover(ip.tiles[5])
	T.ok("index: the basket tile's hover tells", has(tip, "Grey items and white weapons and armour are left out") and
		has(tip, "except \"of ... Wrath\" and \"of ... Protection\" items (tick box"), tip)
	W.hover(ip.tiles[1]) tip = W.tipText() W.unhover(ip.tiles[1])
	T.ok("index: the index tile's hover tells", has(tip, "are left out"), tip)
	local n0 = builds.n
	-- the same again: nothing redone
	X.UI.Refresh(true)
	W.advance(2)
	T.check("nothing new: not worked out again", builds.n, n0)

	-- Settings: the tick box
	X.UI.Open("scan")
	W.advance(0.3)
	local box = W.findButton("Trends: leave out grey items and white gear", X.UI.tabs.scan.panel)
	T.ok("a tick box in Settings", box ~= nil)
	if not box then return end
	T.ok("ticked (on by default)", box:GetChecked() and true or false)
	W.hover(box) tip = W.tipText() W.unhover(box)
	T.ok("its hover says what stays", has(tip, "White and green trade goods, cloth, ore, herbs") and has(tip, "Off: grey items and white gear count too") and
		has(tip, "Filter out trash greens"), tip)
	box:Click()
	W.advance(0.1)
	T.check("off", X.S().trendsFilter, false)
	local r2, busy = X.TrendsData()
	T.ok("off: worked out again (the old numbers meanwhile)", busy == true and r2 ~= nil)
	X.UI.Open("trends")
	done, res = trendsDone(X)
	T.ok("off: done", done)
	-- (the trash greens tick box stays on: the 4 green gear items are still left out, tests-56)
	T.check("off: basket = every item but the trash greens", res and res.index[7].basket, KEPT + 3)
	T.check("off: only the trash greens left out", res and res.left, 4)
	T.ok("off: the foot line names only the trash greens", has(W.plain(ip.foot.text), "4 trash greens left out") and
		not has(W.plain(ip.foot.text), "grey items"), ip.foot.text)
	W.hover(ip.tiles[5]) tip = W.tipText() W.unhover(ip.tiles[5])
	T.ok("off: the hover no longer names grey items", not has(tip, "Grey items") and has(tip, "Green weapons and armour are left out"), tip)
	-- the groups page and what changed follow too
	W.click("Item groups", panel)
	W.advance(3)
	local gp = panel.pages.groups
	T.ok("groups (off): the foot line without left-out words", not has(W.plain(gp.foot.text), "grey items") and
		has(W.plain(gp.foot.text), "4 trash greens left out"), gp.foot.text)
	W.click("What changed", panel)
	W.waitFor(function() local _, b = X.TrendsChanges("visit", X.Now() - DAY) return not b end, 30)
	local cp = panel.pages.changes
	T.ok("what changed (off): no grey items words", not has(W.plain(cp.since.text), "grey items") and
		has(W.plain(cp.since.text), "4 trash greens left out"), cp.since.text)
	-- on again
	X.UI.Open("scan")
	W.advance(0.3)
	box = W.findButton("Trends: leave out grey items", X.UI.tabs.scan.panel)
	box:Click()
	W.advance(0.1)
	T.check("on again", X.S().trendsFilter, true)
	X.UI.Open("trends")
	W.advance(0.3)
	W.waitFor(function() local _, b = X.TrendsChanges("visit", X.Now() - DAY) return not b end, 30)
	T.ok("what changed (on): the left-out count", has(W.plain(cp.since.text), "3 grey items and white gear left out, 4 trash greens left out"), cp.since.text)
	W.click("Item groups", panel)
	done, res = trendsDone(X)
	W.advance(0.5)
	T.check("on again: basket", res and res.index[7].basket, KEPT)
	T.ok("groups (on): the foot line tells", has(W.plain(gp.foot.text), "3 grey items and white gear left out, 4 trash greens left out"), gp.foot.text)
	local tips = 0
	local b = gp.tbl.headerButtons and gp.tbl.headerButtons[2]
	if b then W.hover(b) tip = W.tipText() W.unhover(b) tips = has(tip, "are left out") and 1 or 0 end
	T.check("groups: the Items column's hover tells", tips, 1)
end)

T.scene("trends filter 48: an item whose quality the game has not given yet", function()
	local X = W.start()
	W.advance(8) -- (the login's look-up of item names is over)
	setup(X)
	-- white boots the game has not loaded (no quality known), and blue gloves whose link showed blue (not confirmed)
	W.items[95030] = {name = "Mystery Boots", quality = 1, sell = 10, stack = 1, class = 4, subType = "Cloth",
		uncached = true, qualityLater = true}
	W.items[95031] = {name = "Known Gloves", quality = 3, sell = 10, stack = 1, class = 4, subType = "Cloth",
		uncached = true, qualityLater = true}
	for k = 7, 0, -1 do
		local p = k == 0 and 1100 or 1000
		X.Record("95030", X.Now() - k * DAY - 60, p, p, 20, 2, "Mystery Boots", nil)
		X.Record("95031", X.Now() - k * DAY - 60, p, p, 20, 2, "Known Gloves", 3)
	end
	T.check("no quality saved", X.Items()["95030"].q, nil)
	local asked = W.loadRequests
	T.check("no quality known: kept", X.TrendsLeaveOut("95030"), nil)
	T.check("the game was asked for it", W.loadRequests, asked + 1)
	X.TrendsLeaveOut("95030")
	T.check("asked once only", W.loadRequests, asked + 1)
	T.check("the link's quality (blue): kept, not asked", X.TrendsLeaveOut("95031"), nil)
	T.check("(still not asked for the blue one)", W.loadRequests, asked + 1)
	local builds = countBuilds(X)
	X.UI.Open("trends")
	local ok, res = trendsDone(X)
	T.ok("worked out", ok)
	T.ok("the unknown boots are in the basket", basketKeys(res and res.index[7])["95030"] == true)
	T.check("basket", res and res.index[7].basket, KEPT + 2)
	T.check("one build", builds.n, 1)
	-- the game loads the boots (1 s), the window hears of it (2 s), the filter waits 5 s, then works it out again
	W.advance(12)
	T.check("the quality came in: white", X.Items()["95030"].q, 1)
	ok, res = trendsDone(X)
	T.check("worked out again once", builds.n, 2)
	T.ok("the white boots are left out now", res and not basketKeys(res.index[7])["95030"])
	T.check("basket", res and res.index[7].basket, KEPT + 1)
	T.check("left out", res and res.left, LEFT + 1)
	-- the blue gloves load with the quality the link showed: nothing to redo
	W.env.C_Item.RequestLoadItemDataByID(95031)
	W.advance(2)
	X.Fire("XNAH_PRICES", "names")
	W.advance(10)
	ok, res = trendsDone(X)
	T.check("the gloves are confirmed blue", X.Items()["95031"].qk, 1)
	T.check("the same quality: not worked out again", builds.n, 2)
	-- names coming in for anything else: not worked out again either
	for _ = 1, 5 do X.Fire("XNAH_PRICES", "names") W.advance(1) end
	W.advance(10)
	trendsDone(X)
	T.check("item names: not worked out again", builds.n, 2)
	T.check("gloves still in", res and basketKeys(res.index[7])["95031"], true)
end)
