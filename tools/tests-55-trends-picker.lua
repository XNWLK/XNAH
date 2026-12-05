-- XNAH test scenes, part 55: the item picker of the Trends view (after v0.16.0, Xn: "add a level range and item
-- category picker for the trends. remove flooded, new on the auction house and back on the auction house but add a
-- wide window that gives me data about my tracked items").
-- The picker (Trends.lua X.TrendsPicker / X.TrendsSkip, the bar in UITrends.lua; settings trendsCat, trendsLvlFrom,
-- trendsLvlTo, trendsNoLevel): a category (item class, or class and type) and a required level range with a tick box
-- for items without a level; the index, the item groups and What changed follow it, together with the smart filter;
-- the bar's menu, boxes and tick box; a change works the pages out again; it is remembered; an item whose level is not
-- loaded yet is kept and the pages redo once when it comes in outside the range. What changed: Flooded, New and Back
-- are gone; the "Your tracked items" table (rows in your order, values, sorting, "Your order", column hovers, not
-- filtered, the click search).
-- Every scene title starts with "trends picker 55" (node tools/test.js 55, or ... trends).

local DAY = 86400
local function has(text, part) return type(text) == "string" and text:find(part, 1, true) ~= nil end

-- id = {name, quality, class, subclass, type name, required level}
local ITEMS = {
	[96001] = {"Test Linen", 1, 7, 5, "Cloth", 0},
	[96002] = {"Test Wool", 1, 7, 5, "Cloth", 0},
	[96003] = {"Test Herb", 1, 7, 9, "Herb", 0},
	[96004] = {"Low Cloth Robe", 3, 4, 1, "Cloth", 20},
	[96005] = {"Mid Cloth Gloves", 3, 4, 1, "Cloth", 45},
	[96006] = {"High Cloth Hood", 3, 4, 1, "Cloth", 58},
	[96007] = {"High Plate Helm", 3, 4, 4, "Plate", 55},
	[96008] = {"Grey Cloth Rag", 0, 4, 1, "Cloth", 50},  -- grey: the smart filter leaves it out
	[96009] = {"Healing Draught", 1, 0, 1, "Potion", 35},
	[96010] = {"Starter Dagger", 3, 2, 15, "Daggers", 1}, -- level 1 on a weapon: a real level
	[96011] = {"Recipe: Test Thing", 2, 9, 0, "Book", 1}, -- level 1 on a recipe: no level
}
local ALL = 11

local function setup(X)
	for id, e in pairs(ITEMS) do
		W.items[id] = {name = e[1], quality = e[2], sell = 10, stack = e[3] == 7 and 20 or 1, class = e[3], subClass = e[4],
			subType = e[5], minLevel = e[6]}
	end
	-- 8 days of prices, each 10% dearer today: every item in the basket of the 7-day index and a riser
	for id, e in pairs(ITEMS) do
		for k = 7, 0, -1 do
			local p = k == 0 and 1100 or 1000
			X.Record(tostring(id), X.Now() - k * DAY - 60, p, p, 20, 2, e[1], e[2])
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
local function changesDone(X)
	return W.waitFor(function() local _, b = X.TrendsChanges("visit", X.Now() - DAY) return not b end, 30)
end
-- K.Menu watched: the entries of the last menu and the menu frame
local function spyMenu(X)
	local got = {}
	local old = X.K.Menu
	X.K.Menu = function(anchor, items)
		got.items, got.n = items, (got.n or 0) + 1
		got.menu = old(anchor, items)
		return got.menu
	end
	return got, function() X.K.Menu = old end
end
local function entryIndex(got, pattern)
	for i, e in ipairs(got.items or {}) do if W.plain(e.text or ""):find(pattern) then return i end end
end
local function menuClick(got, pattern)
	local i = entryIndex(got, pattern)
	if not i then return false end
	got.menu.buttons[i]:Click("LeftButton")
	return true
end
local function tipOf(f) W.hover(f) local t = W.tipText() W.unhover(f) return t end

T.scene("trends picker 55: the rule - category, level range, items with no level", function()
	local X = W.start()
	setup(X)
	local P = X.TrendsPicker()
	T.ok("off by default", not P.on and not P.lvl and P.cat == nil)
	T.check("default: items with no level kept", X.S().trendsNoLevel, true)
	T.check("off: no text", X.TrendsPickerText(), "")
	for id in pairs(ITEMS) do T.check("off: " .. id .. " in", X.TrendsPickOut(tostring(id)), nil) end
	-- required levels
	T.check("level: cloth has none", X.TrendsLevelOf(96001), 0)
	T.check("level: gloves 45", X.TrendsLevelOf(96005), 45)
	T.check("level: a level-1 weapon is level 1", X.TrendsLevelOf(96010), 1)
	T.check("level: a level-1 recipe has none", X.TrendsLevelOf(96011), 0)
	-- a category: cloth armour
	X.TrendsSetPicker({cat = "4:1", label = "Armor: Cloth"})
	local want = {[96004] = true, [96005] = true, [96006] = true, [96008] = true}
	for id in pairs(ITEMS) do
		T.check("Armor: Cloth - " .. ITEMS[id][1], X.TrendsPickOut(tostring(id)), (not want[id]) and "category" or nil)
	end
	T.check("text", X.TrendsPickerText(), "Armor: Cloth")
	-- a whole class
	X.TrendsSetPicker({cat = "4", label = "Armor"})
	T.check("Armor: the plate helm in", X.TrendsPickOut("96007"), nil)
	T.check("Armor: linen out", X.TrendsPickOut("96001"), "category")
	T.check("whole class name", X.TrendsCatName("4"), "Armor")
	-- trade goods cloth: not the armour
	X.TrendsSetPicker({cat = "7:5", label = "Trade Goods: Cloth"})
	T.check("trade cloth: linen in", X.TrendsPickOut("96001"), nil)
	T.check("trade cloth: herb out", X.TrendsPickOut("96003"), "category")
	T.check("trade cloth: cloth armour out", X.TrendsPickOut("96005"), "category")
	-- a level range, every category, no-level items kept
	X.TrendsSetPicker({cat = "", from = 40, to = 60})
	local inRange = {[96001] = true, [96002] = true, [96003] = true, [96005] = true, [96006] = true, [96007] = true,
		[96008] = true, [96011] = true}
	for id in pairs(ITEMS) do
		T.check("level 40-60 - " .. ITEMS[id][1], X.TrendsPickOut(tostring(id)), (not inRange[id]) and "level" or nil)
	end
	T.check("text with the level", X.TrendsPickerText(), "level 40-60 (and items with no level)")
	-- no-level items left out
	X.TrendsSetPicker({noLevel = false})
	T.check("no level: linen out", X.TrendsPickOut("96001"), "no level")
	T.check("no level: the recipe out", X.TrendsPickOut("96011"), "no level")
	T.check("no level: the gloves still in", X.TrendsPickOut("96005"), nil)
	T.check("text", X.TrendsPickerText(), "level 40-60 (no items without a level)")
	-- one open end; the ends the wrong way round
	X.TrendsSetPicker({from = 50, to = 0, noLevel = true})
	T.check("50 and up: the gloves (45) out", X.TrendsPickOut("96005"), "level")
	T.check("50 and up: the hood (58) in", X.TrendsPickOut("96006"), nil)
	T.check("text: open end", X.TrendsPickerText(), "level 50 and up (and items with no level)")
	X.TrendsSetPicker({from = 60, to = 40})
	T.check("60 to 40 = 40 to 60: the gloves in", X.TrendsPickOut("96005"), nil)
	T.check("60 to 40: the draught (35) out", X.TrendsPickOut("96009"), "level")
	T.check("text: in order", X.TrendsPickerText(), "level 40-60 (and items with no level)")
	X.TrendsSetPicker({from = 0, to = 10})
	T.check("up to 10: the dagger (1) in", X.TrendsPickOut("96010"), nil)
	T.check("text: up to", X.TrendsPickerText(), "level up to 10 (and items with no level)")
	-- both
	X.TrendsSetPicker({cat = "4:1", label = "Armor: Cloth", from = 40, to = 60})
	T.check("both: text", X.TrendsPickerText(), "Armor: Cloth, level 40-60 (and items with no level)")
	T.check("both: the robe (20) out by level", X.TrendsPickOut("96004"), "level")
	T.check("both: the helm out by category", X.TrendsPickOut("96007"), "category")
	T.ok("the hover note says it", has(X.TrendsFilterNote(), "The item picker above the page counts only: Armor: Cloth, level 40-60"),
		X.TrendsFilterNote())
	T.check("the foot text", X.TrendsOutsideText(5), "showing only Armor: Cloth, level 40-60 (and items with no level) (5 other items not shown)")
	-- the same picker again: nothing changed
	T.check("set to the same: no change", X.TrendsSetPicker({cat = "4:1", from = 40, to = 60}), false)
	-- the categories of the items known
	local cats = X.TrendsCategories()
	local byName = {}
	for _, e in ipairs(cats) do byName[e.name] = e end
	T.ok("categories: Armor, Trade Goods, Consumables, Weapons, Recipes", byName.Armor and byName["Trade Goods"] and
		byName.Consumables and byName.Weapons and byName.Recipes)
	T.check("categories: Armor has 5 items", byName.Armor and byName.Armor.n, 5)
	local subs = {}
	for _, s in ipairs(byName.Armor and byName.Armor.subs or {}) do subs[#subs + 1] = s.name .. "=" .. s.n .. "=" .. s.cat end
	T.check("categories: Armor's types (the game's names, by name)", table.concat(subs, ","), "Cloth=4=4:1,Plate=1=4:4")
	T.check("categories: trade goods cloth", X.TrendsCatName("7:5"), "Trade Goods: Cloth")
	T.check("all categories", X.TrendsCatName(""), "All categories")
end)

T.scene("trends picker 55: the index, the groups and what changed follow the picker and the smart filter", function()
	local X = W.start()
	setup(X)
	local function run() return X.TrendsRun({periods = {7}, groups = true}) end
	local res = run()
	T.check("nothing picked: every item but the grey rag", res.index[7].basket, ALL - 1)
	T.check("nothing picked: none outside", res.outside, 0)
	-- cloth armour: the robe, gloves and hood (the grey rag: the smart filter)
	X.TrendsSetPicker({cat = "4:1", label = "Armor: Cloth"})
	res = run()
	local b = basketKeys(res.index[7])
	T.check("cloth armour: basket", res.index[7].basket, 3)
	T.ok("cloth armour: robe, gloves, hood", b["96004"] and b["96005"] and b["96006"])
	T.check("cloth armour: outside the picker", res.outside, 7)
	T.check("cloth armour: left out by the smart filter", res.left, 1)
	T.check("groups: all items = the picked ones", res.groups.all.items, 3)
	T.check("groups: Armor: Cloth", res.groups["Armor/Cloth"] and res.groups["Armor/Cloth"].items, 3)
	T.check("groups: no Trade Goods", res.groups["Trade Goods"], nil)
	local C = X.TrendsChangesRun(X.Now() - 2 * DAY)
	T.check("what changed: items seen", C.seen, 3)
	T.check("what changed: risers", #C.risers, 3)
	T.check("what changed: outside", C.outside, 7)
	T.check("what changed: left out", C.left, 1)
	-- a level range over every category, items with no level kept
	X.TrendsSetPicker({cat = "", from = 40, to = 60})
	res = run()
	b = basketKeys(res.index[7])
	T.check("40-60: basket (3 trade goods, recipe, gloves, hood, helm)", res.index[7].basket, 7)
	T.ok("40-60: linen kept (no level)", b["96001"] == true)
	T.ok("40-60: the robe, draught and dagger out", not b["96004"] and not b["96009"] and not b["96010"])
	T.check("40-60: outside", res.outside, 3)
	T.check("40-60: the grey rag (50) left out by the smart filter", res.left, 1)
	-- without the no-level items
	X.TrendsSetPicker({noLevel = false})
	res = run()
	T.check("40-60, no level out: basket", res.index[7].basket, 3)
	T.check("40-60, no level out: outside", res.outside, 7)
	T.ok("40-60, no level out: no linen", not basketKeys(res.index[7])["96001"])
	C = X.TrendsChangesRun(X.Now() - 2 * DAY)
	T.check("what changed (no level out): seen", C.seen, 3)
	-- both, with the smart filter off: the grey rag (50) counts
	X.TrendsSetPicker({cat = "4:1", noLevel = true})
	X.S().trendsFilter = false
	res = run()
	b = basketKeys(res.index[7])
	T.check("cloth armour 40-60, filter off: basket", res.index[7].basket, 3)
	T.ok("cloth armour 40-60, filter off: gloves, hood and the rag", b["96005"] and b["96006"] and b["96008"])
	T.check("cloth armour 40-60, filter off: outside (7 other kinds + the robe)", res.outside, 8)
	T.check("filter off: nothing left out", res.left, 0)
	-- X.TrendsKeep says the same
	T.ok("keep: the rag (filter off)", X.TrendsKeep("96008"))
	T.ok("keep: not the robe", not X.TrendsKeep("96004"))
	X.S().trendsFilter = true
	T.ok("keep: not the rag (filter on)", not X.TrendsKeep("96008"))
end)

T.scene("trends picker 55: the bar - menu, level boxes, tick box, redo, remembered", function()
	local X = W.start()
	setup(X)
	local builds = countBuilds(X)
	X.UI.Toggle()
	X.UI.Open("trends")
	W.advance(0.3)
	trendsDone(X)
	W.advance(0.3)
	local p = X.UI.tabs.trends.panel
	local bar = p.picker
	local ip = p.pages.index
	T.ok("the bar is there", bar and bar.cat:IsVisible() and bar.from:IsVisible() and bar.noLevel:IsVisible())
	T.check("pages under it: 528 high", select(2, ip:GetSize()), 528)
	T.ok("the category button: All categories", has(W.plain(bar.cat.label.text), "All categories"), bar.cat.label.text)
	T.ok("no level range: the tick box is off", not bar.noLevel:IsEnabled())
	T.ok("the note: nothing picked, the filters that are on", has(W.plain(bar.note.text),
		"Left out: grey items and white gear, trash greens, items under 10g traded a day") and
		not has(W.plain(bar.note.text), "Showing"), bar.note.text)
	T.ok("the category's hover", has(tipOf(bar.cat), "an item class of the game"), tipOf(bar.cat))
	T.ok("the level box's hover", has(tipOf(bar.from), "required level"), tipOf(bar.from))
	T.ok("the tick box's hover", has(tipOf(bar.noLevel), "cloth, herbs, ore"), tipOf(bar.noLevel))
	local n0 = builds.n
	-- the menu: All categories, the classes
	local got, undo = spyMenu(X)
	bar.cat:Click("LeftButton")
	T.ok("the menu opened", got.items ~= nil and X.K.MenuShown())
	T.ok("menu: All categories first (picked)", got.items and W.plain(got.items[1].text) == "All categories" and got.items[1].checked)
	T.ok("menu: Armor with its count", entryIndex(got, "^Armor  %(5%)") ~= nil, got.items and got.items[2] and got.items[2].text)
	T.ok("menu: no types shown yet", entryIndex(got, "^%s+Cloth") == nil)
	-- Armor: picked, the menu opens again with its types
	menuClick(got, "^Armor")
	T.check("Armor picked", X.S().trendsCat, "4")
	T.check("the menu opened again", got.n, 2)
	T.ok("its types under it", entryIndex(got, "^%s+Cloth  %(4%)") ~= nil and entryIndex(got, "^%s+Plate  %(1%)") ~= nil)
	menuClick(got, "^%s+Cloth")
	undo()
	T.check("Armor: Cloth picked", X.S().trendsCat, "4:1")
	T.check("its name kept", X.S().trendsCatLabel, "Armor: Cloth")
	T.ok("the button says it", has(W.plain(bar.cat.label.text), "Armor: Cloth"), bar.cat.label.text)
	local ok, res = trendsDone(X)
	W.advance(0.3)
	T.ok("worked out again", ok and builds.n > n0, builds.n)
	T.check("the basket: cloth armour", res and res.index[7].basket, 3)
	T.ok("the index foot says it", has(W.plain(ip.foot.text), "Showing only Armor: Cloth (7 other items not shown)"), ip.foot.text)
	T.ok("the bar's note says it", has(W.plain(bar.note.text), "Showing only: Armor: Cloth"), bar.note.text)
	T.ok("the index tile's hover says it", has(tipOf(ip.tiles[1]), "counts only: Armor: Cloth"), tipOf(ip.tiles[1]))
	-- the level boxes
	n0 = builds.n
	W.type(bar.from, "40")
	W.type(bar.to, "60")
	W.advance(2)
	T.check("from 40", X.S().trendsLvlFrom, 40)
	T.check("to 60", X.S().trendsLvlTo, 60)
	T.ok("the tick box now works", bar.noLevel:IsEnabled() and bar.noLevel:GetChecked())
	ok, res = trendsDone(X)
	W.advance(0.3)
	T.ok("worked out again", builds.n > n0)
	T.check("40-60: gloves and hood", res and res.index[7].basket, 2)
	T.ok("the foot", has(W.plain(ip.foot.text), "Showing only Armor: Cloth, level 40-60 (and items with no level)"), ip.foot.text)
	-- the tick box
	X.S().trendsCat, X.S().trendsCatLabel = "", ""
	X.TrendsFilterChanged()
	trendsDone(X)
	bar.noLevel:Click("LeftButton")
	T.check("tick box: no-level items out", X.S().trendsNoLevel, false)
	ok, res = trendsDone(X)
	W.advance(0.3)
	T.check("40-60 without no-level items: gloves, hood, helm", res and res.index[7].basket, 3)
	T.ok("the foot", has(W.plain(ip.foot.text), "level 40-60 (no items without a level)"), ip.foot.text)
	-- the other pages say it too
	W.click("Item groups", p)
	ok = trendsDone(X)
	W.advance(0.5)
	T.ok("groups: the foot", has(W.plain(p.pages.groups.foot.text), "Showing only level 40-60"), p.pages.groups.foot.text)
	W.click("What changed", p)
	changesDone(X)
	W.advance(0.5)
	X.UI.Refresh(true)
	T.ok("what changed: the line under the buttons", has(W.plain(p.pages.changes.since.text), "showing only level 40-60"),
		p.pages.changes.since.text)
	T.ok("the bar is on What changed", bar.cat:IsVisible())
	-- the Auction house size page: the bar says it does not apply
	W.click("Auction house size", p)
	W.advance(0.3)
	T.ok("size: no picker", not bar.cat:IsVisible() and not bar.from:IsVisible() and not bar.noLevel:IsVisible())
	T.ok("size: says why", bar.off:IsVisible() and has(W.plain(bar.off.text), "the item picker does not apply here"), bar.off.text)
	W.click("Market index", p)
	W.advance(0.3)
	T.ok("index again: the picker back", bar.cat:IsVisible() and not bar.off:IsVisible())
	-- remembered after a reload
	X.TrendsSetPicker({cat = "4:1", label = "Armor: Cloth"})
	X = W.reload()
	W.advance(1)
	local S = X.S()
	T.check("remembered: category", S.trendsCat, "4:1")
	T.check("remembered: from", S.trendsLvlFrom, 40)
	T.check("remembered: to", S.trendsLvlTo, 60)
	T.check("remembered: no-level items out", S.trendsNoLevel, false)
	T.check("remembered: its name (before the items are walked)", X.TrendsCatName("4:1"), "Armor: Cloth")
	X.UI.Toggle()
	X.UI.Open("trends")
	W.advance(0.3)
	p = X.UI.tabs.trends.panel
	bar = p.picker
	T.ok("after the reload: the button", has(W.plain(bar.cat.label.text), "Armor: Cloth"), bar.cat.label.text)
	T.check("after the reload: the boxes", bar.from.text .. "-" .. bar.to.text, "40-60")
	-- Clear
	builds = countBuilds(X)
	W.click("Clear", p)
	T.ok("cleared", not X.TrendsPicker().on and X.S().trendsNoLevel == true)
	T.check("cleared: the boxes empty", (bar.from.text or "") .. (bar.to.text or ""), "")
	ok, res = trendsDone(X)
	T.ok("cleared: worked out again", builds.n >= 1)
	T.check("cleared: every item but the grey rag", res and res.index[7].basket, ALL - 1)
	T.ok("cleared: no Clear button", not bar.clear:IsVisible())
end)

T.scene("trends picker 55: an item whose level is not loaded yet", function()
	local X = W.start()
	W.advance(8) -- (the login's look-up of item names is over)
	setup(X)
	-- two cloth armour pieces the game has not loaded: level 50 (in the range) and level 10 (outside)
	W.items[96021] = {name = "Unseen Mantle", quality = 3, sell = 10, stack = 1, class = 4, subClass = 1, subType = "Cloth",
		minLevel = 50, uncached = true, never = true}
	W.items[96020] = {name = "Unseen Gauntlets", quality = 3, sell = 10, stack = 1, class = 4, subClass = 1, subType = "Cloth",
		minLevel = 10, uncached = true, never = true}
	for k = 7, 0, -1 do
		local pr = k == 0 and 1100 or 1000
		X.Record("96021", X.Now() - k * DAY - 60, pr, pr, 20, 2, "Unseen Mantle", 3)
	end
	X.TrendsSetPicker({cat = "4:1", label = "Armor: Cloth", from = 40, to = 60})
	T.check("not loaded: no level", X.TrendsLevelOf(96021), nil)
	T.check("not loaded: kept", X.TrendsPickOut("96021"), nil)
	local builds = countBuilds(X)
	X.UI.Toggle()
	X.UI.Open("trends")
	local ok, res = trendsDone(X)
	T.ok("worked out", ok)
	T.ok("the unloaded mantle is in the basket", basketKeys(res and res.index[7])["96021"] == true)
	T.check("basket: gloves, hood, mantle", res and res.index[7].basket, 3)
	T.check("one build", builds.n, 1)
	-- the mantle loads: level 50, in the range - nothing to redo
	W.items[96021].never = nil
	W.env.C_Item.RequestLoadItemDataByID(96021)
	W.advance(12)
	trendsDone(X)
	T.check("loaded: level 50", X.TrendsLevelOf(96021), 50)
	T.check("in the range: not worked out again", builds.n, 1)
	-- the gauntlets: new prices (the pages redo for those), then they load at level 10: worked out again once
	for k = 7, 0, -1 do
		local pr = k == 0 and 1100 or 1000
		X.Record("96020", X.Now() - k * DAY - 60, pr, pr, 20, 2, "Unseen Gauntlets", 3)
	end
	X.Fire("XNAH_PRICES")
	ok, res = trendsDone(X)
	T.check("new prices: worked out again", builds.n, 2)
	T.ok("the unloaded gauntlets are kept", basketKeys(res and res.index[7])["96020"] == true)
	W.items[96020].never = nil
	W.env.C_Item.RequestLoadItemDataByID(96020)
	W.advance(3)
	T.check("(not at once: it waits a moment)", builds.n, 2)
	W.advance(10)
	ok, res = trendsDone(X)
	T.check("loaded at level 10: worked out again once", builds.n, 3)
	T.ok("the gauntlets are out now", res and not basketKeys(res.index[7])["96020"])
	T.check("basket: gloves, hood, mantle", res and res.index[7].basket, 3)
	-- other items loading: nothing
	W.fire("GET_ITEM_INFO_RECEIVED", 2589, true)
	W.advance(10)
	trendsDone(X)
	T.check("another item loads: not worked out again", builds.n, 3)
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
	changesDone(X)
	W.waitFor(function() local _, b = X.TrendsChanges("week", X.Now() - 7 * DAY) return not b end, 30)
	X.UI.Refresh(true)
	W.advance(0.5)
	return p.pages.changes, p
end
local function keysOf(tbl)
	local out = {}
	for i, r in ipairs(tbl.items) do out[i] = r.key end
	return table.concat(out, ",")
end

T.scene("trends picker 55: What changed - three lists and your tracked items", function()
	local X = W.start()
	setup(X)
	-- tracked: the hood, linen and the herb, in that order; the picker on cloth armour (the tracked table ignores it)
	for _, key in ipairs({"96006", "96001", "96003"}) do X.SetWatched(key, true) end
	X.TrendsSetPicker({cat = "4:1", label = "Armor: Cloth"})
	local oldLedger = X.LedgerItem
	X.LedgerItem = function(key)
		if key == "96006" then return {sold = 4, profit = 123456, lost = 0} end
		return oldLedger(key)
	end
	local pg = changesPage(X)
	local tbl = pg.tracked
	T.check("three lists", #pg.lists, 3)
	T.ok("no Flooded / New / Back", not has(W.screen(pg), "Flooded") and not has(W.screen(pg), "New on the") and
		not has(W.screen(pg), "Back on the"), W.screen(pg))
	T.ok("the tracked table's title", has(W.screen(pg), "Your tracked items"))
	T.check("rows: every tracked item, in your order (not filtered by the picker)", keysOf(tbl), "96006,96001,96003")
	T.ok("the count", has(W.plain(pg.trackedCount.text), "3 items"), pg.trackedCount.text)
	T.ok("the note says the picker does not apply", has(W.plain(pg.trackedNote.text), "do not apply here"))
	T.ok("the risers follow the picker (cloth armour only)", #pg.lists[1].tbl.items == 3, #pg.lists[1].tbl.items)
	-- the numbers of a row
	local r = tbl.items[1]
	T.check("hood: price now", r.price, 1100)
	T.check("hood: listed", r.listed, 20)
	local usual = X.Usual("96006")
	T.check("hood: usual", r.usual, usual)
	T.near("hood: vs usual", r.vs, (1100 / usual - 1) * 100, 1e-6)
	T.near("hood: 7 days (the period picked)", r.period, 10, 1e-6)
	T.near("hood: 7 days", r.c7, 10, 1e-6)
	T.check("hood: your profit", r.profit, 123456)
	T.check("linen: no profit", tbl.items[2].profit, nil)
	T.check("the period column's title", tbl.columns[5][1], "Last 7 days")
	local line = W.plain(table.concat({tbl.rows[1].cols and tbl.rows[1].cols[2] and tbl.rows[1].cols[2].text or ""}, ""))
	T.ok("the price cell", has(line, "11s"), line)
	T.ok("the 7-day line drawn", tbl.rows[1].xnahSpark and tbl.rows[1].xnahSpark:IsShown())
	-- 1 day: the period column follows
	W.click("1 day", pg)
	W.advance(2)
	X.UI.Refresh(true)
	T.check("1 day: the title", tbl.columns[5][1], "Last day")
	T.near("1 day: +10% since yesterday", tbl.items[1].period, 10, 1e-6)
	-- sorting and your order
	X.Record("96003", X.Now() - 30, 2000, 2000, 5, 1, "Test Herb", 1) -- (the herb jumps: far over its usual price)
	X.UI.Refresh(true)
	W.advance(0.5)
	tbl.headerButtons[4]:Click("LeftButton")
	W.advance(0.2)
	T.check("sorted by vs usual: the herb first", tbl.items[1].key, "96003")
	T.ok("Your order: not lit", not has(pg.order.label.text, "ffd100"))
	W.click("Your order", pg)
	W.advance(0.2)
	T.check("your order again", keysOf(tbl), "96006,96001,96003")
	T.ok("Your order: lit", has(pg.order.label.text, "ffd100"))
	-- a new tracked item goes at the end
	X.SetWatched("96007", true)
	X.UI.Refresh(true)
	W.advance(0.3)
	T.check("a new tracked item at the end", keysOf(tbl), "96006,96001,96003,96007")
	-- column hovers
	local missing = 0
	for i = 1, #tbl.headers do
		local t = tipOf(tbl.headerButtons[i])
		if #t < 20 then missing = missing + 1 end
	end
	T.check("every column has a hover line", missing, 0)
	T.ok("the period column's hover names the period", has(tipOf(tbl.headerButtons[5]), "1 day"), tipOf(tbl.headerButtons[5]))
	-- a click shows the item; right-click its menu
	local shown
	local oldShow = X.UI.ShowItem
	X.UI.ShowItem = function(key) shown = key end
	tbl.rows[2]:Click("LeftButton")
	X.UI.ShowItem = oldShow
	T.check("a click shows the item", shown, "96001")
	X.LedgerItem = oldLedger
end)

T.scene("trends picker 55: the tracked table searches a clicked item in the auction house", function()
	local X = W.start()
	setup(X)
	X.SetWatched("96006", true)
	W.list(96006, 1100, 3, 1)
	W.ahWindow()
	W.openAH()
	W.advance(0.5)
	local pg = changesPage(X)
	local tbl = pg.tracked
	T.ok("handed to the click search", tbl.xnahSearchClick == true and tbl.doubleClickTip ~= nil)
	local row = tbl.rows[1]
	W.hover(row)
	local c = X.UI.SearchClickButton()
	T.ok("the row's hover says what a click does", has(W.tipText(), "Click: show it in XNAH and search it in the auction house"),
		W.tipText())
	T.ok("the secure button lies over the row", c ~= nil and c:IsShown())
	if not (c and c:IsShown()) then return end
	W.hover(c)
	local f = W.ahFrame
	W.mouseDown(c, 30, 10) W.mouseUp()
	T.check("click: shown in XNAH", X.UI.itemKey, "96006")
	T.check("click: the name in the game's search box", f.SearchBar.SearchBox.text, "High Cloth Hood")
	T.check("click: one search of the game's list", #W.browseQueries, 1)
	T.check("click: sent by the game's own code", (W.browseQueries[1] or {}).byGame, true)
	-- /xnah dc names the table
	local n = #W.chat
	W.env.SlashCmdList.XNAH("dc")
	local out = {}
	for i = n + 1, #W.chat do out[#out + 1] = W.plain(W.chat[i]) end
	T.ok("/xnah dc names it", has(table.concat(out, "\n"), "What changed: your tracked items"), table.concat(out, "\n"))
	T.check("nothing refused by the game", table.concat(W.blocked, ", "), "")
end)
