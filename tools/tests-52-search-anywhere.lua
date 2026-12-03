-- XNAH test scenes, part 52: clicking an item ANYWHERE in XNAH searches it in the game's auction house (after v0.15.0,
-- Xn: "when i ... go through the analytics tool and find an item of fire protection i can see it in the tool ... but
-- i'd like it to search for it in the ah tool as well"). The same secure button as the tracked list's
-- (SearchClick.lua, XNAHSearchClick) lies over the rows of every list of items that hands its table over (Market,
-- Trends, the Items pages' lists, the Your gold lists), and over the "Search AH" button of the Items view's header.
-- Checked: a Market row click shows the item in XNAH AND presses the game's own Search (also from the game's item
-- page: back to its list); the second press of a double-click there is not passed to the tracked list that is now
-- under the mouse; a list that stays on screen keeps its click (a double-click = two clicks, one search); the Search
-- AH button from the list and from the item's page, pressed twice, on the Sell tab, the auction house closed, in
-- combat; a Wrath / Protection record searched by its full name and its own bonus row opened, and, with a server
-- that does not match whole names, the base name searched after the empty answer; a plain record's row only when it is
-- the one row; the setting off = the old behaviour; /xnah dc names the lists; nothing XNAH writes reaches the game's
-- tables and no restricted call is made.
-- The stand-in: tools/world-secure.lua (the secure template, combat), world-mouse.lua (mouse, hit test),
-- world-ahpanel.lua (the game's window, its Search button and rows run as the game's code); W.browseBaseOnly (world.lua)
-- = a server that matches the search text against the item's own name only.
-- Every scene title starts with "52" (node tools/test.js 52).

local function has(text, part) return type(text) == "string" and text:find(part, 1, true) ~= nil end
local function history(X, key, usual, minNow, name)
	local now = X.Now()
	for d = 20, 1, -1 do X.Record(key, now - d * 86400, usual, usual, 100, 10, name, 1) end
	X.Record(key, now, minNow, usual, 100, 10, name, 1)
end
local function clear(t) for i = #t, 1, -1 do t[i] = nil end end
local function idle(X)
	return W.waitFor(function()
		return not (X.JobRunning("market rows") or X.JobRunning("market sort") or X.JobRunning("market filter") or
			X.JobRunning("market recipes"))
	end, 120)
end
-- old = true: the setting "Clicking an item in XNAH searches it in the auction house" off
local function setup(old)
	local X = W.start()
	if old then X.S().listClickSearch = false end
	history(X, "2589", 50, 40, "Linen Cloth")
	history(X, "15210:14340", 50000, 60000, "Raider Shortsword of Shadow Wrath")
	history(X, "4306", 1000, 900, "Silk Cloth")
	for _, key in ipairs({"2589", "15210:14340", "4306"}) do X.SetWatched(key, true) end
	W.list(2589, 40, 20, 3)
	W.list(4306, 900, 20, 2)
	W.list(15210, 60000, 1, 1, nil, 14340)
	W.ahWindow()
	W.openAH()
	W.advance(0.5)
	X.UI.Open("items")
	W.advance(0.3)
	return X, X.UI.tabs.items.panel, W.ahFrame
end
local function rowIn(tbl, key)
	for i, r in ipairs(tbl.items) do
		if r.key == key then
			local rf = tbl.rows[i - tbl.offset]
			if rf then return rf end
			tbl.offset = i - 1
			tbl:Refresh()
			return tbl.rows[1]
		end
	end
end
local function trackedRow(panel, key) return rowIn(panel.tbl, key) end
local function market(X)
	X.UI.Open("market")
	idle(X)
	X.UI.Refresh(true)
	idle(X)
	W.advance(0.2)
	return X.UI.tabs.market.panel.tbl
end
-- the mouse onto a row (or button): its hover lays the secure button over it; the mouse is then on that button
local function onRow(X, row)
	W.hover(row)
	local c = X.UI.SearchClickButton()
	if c and c:IsShown() then W.hover(c) end
	return c
end
local function shownOver(X) local c = X.UI.SearchClickButton() return c ~= nil and c:IsShown() end
local function click(c, button) W.mouseDown(c, 30, 10, button) W.mouseUp(button) end
local function mode(f) return f.displayMode and f.displayMode.name end
local function slash(text) W.env.SlashCmdList.XNAH(text) end
local function chatSince(n)
	local out = {}
	for i = n + 1, #W.chat do out[#out + 1] = W.plain(W.chat[i]) end
	return table.concat(out, "\n")
end
local function tipText()
	local out = {}
	for _, l in ipairs(W.env.GameTooltip.lines or {}) do out[#out + 1] = W.plain(table.concat(l, " ")) end
	return table.concat(out, "\n")
end
local function listNames()
	local out = {}
	for _, row in ipairs(W.ahLists.browse.ScrollBox.frames) do
		local d = row.rowData
		out[#out + 1] = W.itemName(d.itemKey.itemID, d.itemKey.itemSuffix) or "?"
	end
	return table.concat(out, ", ")
end
local function searchesOf(key)
	local n = 0
	for _, s in ipairs(W.searches) do if s.key == key then n = n + 1 end end
	return n
end
local CLICK_TIP = "Click: show it in XNAH and search it in the auction house"

T.scene("52 Market list: a click shows the item in XNAH and searches it through the game's own Search", function()
	local X, panel, f = setup()
	local tbl = market(X)
	local box = f.SearchBar.SearchBox
	local row = rowIn(tbl, "2589")
	T.ok("the Market list shows Linen Cloth", row ~= nil)
	if not row then return end
	local c = onRow(X, row)
	T.ok("the mouse on a Market row: the secure button lies over it", c ~= nil and c:IsShown())
	if not c then return end
	T.ok("the row's hover says what a click does", has(tipText(), CLICK_TIP), tipText())
	T.ok("the row's item tooltip is still there", has(tipText(), "Linen Cloth"), tipText())
	clear(f.calls) clear(f.gameCalls)
	local chat, before = #W.chat, searchesOf("2589")
	click(c)
	T.check("click: shown in XNAH (as before)", X.UI.itemKey, "2589")
	T.check("click: the Items view (as before)", X.UI.current, "items")
	T.check("click: the name in the game's search box", box.text, "Linen Cloth")
	T.check("click: the secure part pressed the game's button", table.concat(W.secureActions, ","), "click")
	T.check("click: the game's own StartSearch ran", f.gameCalls[1], "search")
	T.check("click: one search of the game's list", #W.browseQueries, 1)
	T.check("click: sent by the game's own code", (W.browseQueries[1] or {}).byGame, true)
	T.check("click: searched for its name", (W.browseQueries[1] or {}).searchString, "Linen Cloth")
	T.check("click: XNAH called nothing of the game's window", table.concat(f.calls, " | "), "")
	T.check("click: no chat line", #W.chat - chat, 0)
	T.check("click: the setting cleared again afterwards", c.attr.type, nil)
	T.check("click: XNAH's own search of the item (Buy cheapest now) waits", searchesOf("2589") - before, 0)
	-- the second press of a double-click: the Market row is gone, the tracked list lies there now
	W.advance(0.15)
	T.ok("the Market row went away: so did the button", not c:IsShown())
	local tracked = trackedRow(panel, "4306")
	W.hover(tracked)
	T.ok("second press: not laid over the tracked row under the mouse", not c:IsShown())
	tracked:Click("LeftButton")
	T.check("second press: the tracked item under the mouse is NOT picked", X.UI.itemKey, "2589")
	T.check("second press: no second search", #W.browseQueries, 1)
	W.advance(1.2)
	T.check("the game's list shows the answer", listNames(), "Linen Cloth")
	T.ok("after the answer: XNAH's own search of the item", searchesOf("2589") - before >= 1, searchesOf("2589") - before)
	-- later, the tracked list works as always
	W.advance(0.5)
	c = onRow(X, tracked)
	T.ok("later: the button lies over the tracked row again", c:IsShown())
	click(c)
	T.check("later: a click on the tracked item picks it", X.UI.itemKey, "4306")
	T.check("later: and searches it", (W.browseQueries[2] or {}).searchString, "Silk Cloth")
	-- from the game's item page: the click searches and the game goes back to its list
	W.advance(1.5)
	W.ahRows("browse", {W.ahBrowseResult(15210, 60000, 1, 14340)})
	W.ahClickRow(1)
	T.check("the game's window on an item's page", mode(f), "ItemBuy")
	tbl = market(X)
	clear(f.calls) clear(f.gameCalls)
	c = onRow(X, rowIn(tbl, "4306"))
	click(c)
	T.check("from an item's page: searched by the game", (W.browseQueries[3] or {}).byGame, true)
	T.check("from an item's page: Silk Cloth", (W.browseQueries[3] or {}).searchString, "Silk Cloth")
	T.check("from an item's page: back on the game's list", mode(f), "Buy")
	T.check("from an item's page: XNAH called nothing of the game's window", table.concat(f.calls, " | "), "")
	-- the game's list already shows the item: a click only shows it (no second search)
	W.advance(1.5)
	tbl = market(X)
	c = onRow(X, rowIn(tbl, "4306"))
	local actions = #W.secureActions
	click(c)
	T.check("list shows it: shown in XNAH", X.UI.itemKey, "4306")
	T.check("list shows it: no search", #W.browseQueries, 3)
	T.check("list shows it: nothing pressed", #W.secureActions - actions, 0)
	T.check("no buying, posting or cancelling", #W.restrictedCalls, 0)
	T.check("nothing refused by the game", table.concat(W.blocked, ", "), "")
	T.check("no errors", #W.errors, 0)
end)

T.scene("52 lists that stay on screen: a double-click is two clicks with one search; right-click is the menu", function()
	local X, panel, f = setup()
	X.UI.ShowItem("2589")
	X.S().itemPage = "compare"
	X.CompareAdd("2589", "4306")
	X.UI.Refresh(true)
	W.advance(0.5)
	local page
	for _, p in ipairs(panel.pages.set) do if p.key == "compare" then page = panel.pages.frames.compare end end
	T.ok("the Compare page is shown", page ~= nil and page:IsVisible())
	if not page then return end
	local row = rowIn(page.tbl, "4306")
	T.ok("its list holds Silk Cloth", row ~= nil)
	if not row then return end
	local c = onRow(X, row)
	T.ok("the button lies over the Compare row", c ~= nil and c:IsShown())
	if not c then return end
	click(c)
	W.advance(0.15)
	click(c)
	T.check("double-click: shown in XNAH (as two clicks did before)", X.UI.itemKey, "4306")
	T.check("double-click: one search", #W.browseQueries, 1)
	T.check("double-click: by the game", (W.browseQueries[1] or {}).byGame, true)
	T.check("double-click: no page opened (only the tracked list does that)", W.ahRowClicks, 0)
	-- right-click: the item menu, no search
	W.advance(1.5)
	X.UI.ShowItem("2589")
	X.UI.Refresh(true)
	W.advance(0.3)
	c = onRow(X, rowIn(page.tbl, "4306"))
	click(c, "RightButton")
	T.ok("right-click: XNAH's item menu", X.K.MenuShown())
	X.K.CloseMenu()
	T.check("right-click: no search", #W.browseQueries, 1)
	-- a list with a button at the row's end (Moves with: + Compare): the secure button covers the row up to it
	local t = X.K.Table(panel, 300, 60, {{"Item", 300, "LEFT", text = function(r) return r.key end}},
		function(r) X.UI.ShowItem(r.key) end)
	t:SetPoint("TOPLEFT", 0, -300)
	t:SetRows({{key = "2589"}})
	X.UI.SearchClickAttach(t, {name = "test list", cover = 50})
	W.advance(1.5)
	c = onRow(X, t.rows[1])
	local s = t.rows[1]:GetEffectiveScale() / W.env.UIParent:GetEffectiveScale()
	T.ok("cover: the button covers only the row's first part", c:IsShown() and math.abs(c:GetWidth() - 50 * s) < 0.5,
		tostring(c:GetWidth()) .. " of " .. tostring(t.rows[1]:GetWidth() * s))
	T.check("nothing refused by the game", table.concat(W.blocked, ", "), "")
	T.check("no errors", #W.errors, 0)
end)

T.scene("52 the Search AH button: from the list, from the item's page, twice, on the Sell tab, closed, in combat", function()
	local X, panel, f = setup()
	X.UI.ShowItem("2589")
	W.advance(0.3)
	local b = panel.search
	T.ok("the button is on the item's header", b ~= nil and b:IsVisible())
	if not b then return end
	T.check("its label", W.plain(W.buttonText(b)), "Search AH")
	T.ok("switched on while the auction house is open", b:IsEnabled())
	-- its hover: the secure button lies over it and the hover text shows
	local c = onRow(X, b)
	T.ok("the mouse on it: the secure button lies over it", c ~= nil and c:IsShown())
	if not c then return end
	T.ok("its hover text", has(tipText(), "Searches this item in the game's auction house"), tipText())
	clear(f.calls) clear(f.gameCalls)
	local chat = #W.chat
	click(c)
	T.check("press: searched by the game's own code", (W.browseQueries[1] or {}).byGame, true)
	T.check("press: its name", (W.browseQueries[1] or {}).searchString, "Linen Cloth")
	T.check("press: still the same item in XNAH", X.UI.itemKey, "2589")
	T.check("press: XNAH called nothing of the game's window", table.concat(f.calls, " | "), "")
	T.check("press: no chat line", #W.chat - chat, 0)
	-- pressed again right away: no second search while the first is on its way
	click(c)
	T.check("pressed twice: one search", #W.browseQueries, 1)
	-- the list shows it now: the button searches anyway (that is what it is for)
	W.advance(1.5)
	T.check("the list shows it", listNames(), "Linen Cloth")
	click(c)
	T.check("pressed again later: searched again", #W.browseQueries, 2)
	-- from the item's own page in the game's window: back to the list, searched
	W.advance(1.5)
	X.UI.ShowItem("15210:14340")
	W.advance(0.3)
	W.ahRows("browse", {W.ahBrowseResult(15210, 60000, 1, 14340)})
	W.ahClickRow(1)
	T.check("the game's window on the sword's page", mode(f), "ItemBuy")
	clear(f.calls)
	c = onRow(X, b)
	click(c)
	T.check("from its page: searched", (W.browseQueries[3] or {}).searchString, "Raider Shortsword of Shadow Wrath")
	T.check("from its page: by the game", (W.browseQueries[3] or {}).byGame, true)
	T.check("from its page: back on the game's list", mode(f), "Buy")
	T.check("from its page: XNAH called nothing of the game's window", table.concat(f.calls, " | "), "")
	-- the Sell tab: the game's search box is not there: the button's own click says what to do
	W.advance(1.5)
	f:SetDisplayMode(W.env.AuctionHouseFrameDisplayMode.ItemSell)
	W.advance(0.3)
	c = onRow(X, b)
	local actions = #W.secureActions
	click(c)
	T.check("Sell tab: nothing pressed", #W.secureActions, actions)
	T.check("Sell tab: the tab stays", mode(f), "ItemSell")
	T.check("Sell tab: type it in", #W.said("type Raider Shortsword of Shadow Wrath into the auction house search box"), 1)
	f:SetDisplayMode(W.env.AuctionHouseFrameDisplayMode.Buy)
	-- combat: the secure button goes away; the button's own click: XNAH's own search of the game's list
	W.advance(1.5)
	c = onRow(X, b)
	W.enterCombat()
	T.ok("combat: the secure button went away", not c:IsShown())
	W.hover(b)
	T.ok("combat: not laid over the button", not c:IsShown())
	local n = #W.browseQueries
	b:Click("LeftButton")
	W.advance(0.5)
	T.check("combat: searched", #W.browseQueries, n + 1)
	T.check("combat: XNAH's own search (the old way)", (W.browseQueries[n + 1] or {}).byGame, false)
	T.check("combat: nothing refused", table.concat(W.blocked, ", "), "")
	W.leaveCombat()
	W.advance(0.2)
	-- the auction house closed: switched off, the hover says to open it, no secure button
	W.unhover(b)
	W.closeAH()
	W.advance(0.3)
	T.ok("closed: switched off", not b:IsEnabled())
	W.hover(b)
	T.ok("closed: no secure button over it", not shownOver(X))
	T.ok("closed: the hover says so", has(tipText(), "Open the auction house first"), tipText())
	T.check("no buying, posting or cancelling", #W.restrictedCalls, 0)
	T.check("nothing refused by the game", table.concat(W.blocked, ", "), "")
	T.check("no errors", #W.errors, 0)
end)

-- Jadefire Pants with three bonuses: two of them Protection records of their own, one ("of the Monkey") plain
local function jadefire(X, baseOnly)
	W.items[10000] = {name = "Jadefire Pants", quality = 2, sell = 900, stack = 1}
	W.SUFFIXES[14321], W.SUFFIXES[14322] = "of Fire Protection", "of Frost Protection"
	W.browseBaseOnly = baseOnly
	history(X, "10000:14321", 5000, 5000, "Jadefire Pants of Fire Protection")
	history(X, "10000", 3000, 3000, "Jadefire Pants")
	X.SetWatched("10000:14321", true)
	X.SetWatched("10000", true)
	W.list(10000, 5000, 1, 1, nil, 14321)
	W.list(10000, 4000, 1, 1, nil, 14322)
	W.list(10000, 3000, 1, 1, nil, -5)
	X.Fire("XNAH_WATCH")
	X.UI.Refresh(true)
	W.advance(0.3)
end
local function noJadefire() W.SUFFIXES[14321], W.SUFFIXES[14322] = nil, nil end

T.scene("52 Wrath / Protection: the full name is searched and its own bonus row opens", function()
	local X, panel, f = setup()
	jadefire(X)
	local key = "10000:14321"
	T.check("the base name of the record", X.AHBaseName(key), "Jadefire Pants")
	T.check("no base name for a plain record", X.AHBaseName("10000"), nil)
	local c = onRow(X, trackedRow(panel, key))
	if not c then T.ok("a secure button", false) noJadefire() return end
	click(c)
	T.check("click: searched by its full name", (W.browseQueries[1] or {}).searchString, "Jadefire Pants of Fire Protection")
	T.check("click: by the game", (W.browseQueries[1] or {}).byGame, true)
	W.advance(1.2)
	T.check("the answer: only that bonus", listNames(), "Jadefire Pants of Fire Protection")
	T.check("full names work (seen this session)", X.ahFullNames, true)
	-- a double-click now: its own row (the bonus) opens
	W.advance(0.5)
	click(c)
	W.advance(0.15)
	click(c)
	T.check("double-click: the game's row click", W.ahRowClicks, 1)
	T.check("double-click: its page", mode(f), "ItemBuy")
	local ik = f.ItemBuyFrame.itemKey or {}
	T.check("double-click: the page of that bonus", tostring(ik.itemID) .. ":" .. tostring(ik.itemSuffix), "10000:14321")
	-- the Search AH button of that item: the full name too
	W.advance(1)
	X.UI.ShowItem(key)
	W.advance(0.3)
	c = onRow(X, panel.search)
	click(c)
	T.check("Search AH: the full name", (W.browseQueries[2] or {}).searchString, "Jadefire Pants of Fire Protection")
	T.ok("Search AH hover: says how a bonus is searched", has(tipText(), "searched by its full name"), tipText())
	-- the game's list with every bonus (a search of the base name): the bonus's own row is the one with its family
	W.advance(1.5)
	local rows = {W.ahBrowseResult(10000, 5000, 1, 14321), W.ahBrowseResult(10000, 4000, 1, 14322), W.ahBrowseResult(10000, 3000, 1, -5)}
	W.ahRows("browse", rows)
	f.BrowseResultsFrame.browseResults = rows
	W.advance(0.5)
	c = onRow(X, trackedRow(panel, key))
	local n = #W.browseQueries
	click(c)
	W.advance(0.15)
	click(c)
	T.check("every bonus listed: no search (the list shows it)", #W.browseQueries, n)
	ik = f.ItemBuyFrame.itemKey or {}
	T.check("every bonus listed: the Fire Protection row opened", tostring(ik.itemID) .. ":" .. tostring(ik.itemSuffix), "10000:14321")
	-- the plain record: the one row that is not Wrath / Protection opens ...
	f:SetDisplayMode(W.env.AuctionHouseFrameDisplayMode.Buy)
	W.ahRows("browse", rows)
	f.BrowseResultsFrame.browseResults = rows
	W.advance(1)
	c = onRow(X, trackedRow(panel, "10000"))
	click(c)
	W.advance(0.15)
	click(c)
	ik = f.ItemBuyFrame.itemKey or {}
	T.check("plain record, one such row: it opens", tostring(ik.itemID) .. ":" .. tostring(ik.itemSuffix), "10000:-5")
	-- ... but not when there are two (which one would it be?)
	f:SetDisplayMode(W.env.AuctionHouseFrameDisplayMode.Buy)
	rows[#rows + 1] = W.ahBrowseResult(10000, 3500, 1, -11)
	W.list(10000, 3500, 1, 1, nil, -11)
	W.ahRows("browse", rows)
	f.BrowseResultsFrame.browseResults = rows
	W.advance(1)
	local clicks = W.ahRowClicks
	c = onRow(X, trackedRow(panel, "10000"))
	slash("dc on")
	local ch = #W.chat
	click(c)
	W.advance(0.15)
	click(c)
	T.check("plain record, two such rows: no page", W.ahRowClicks, clicks)
	W.advance(1.2) -- (the double-click searched it again, as it always did; the answer shows both rows)
	T.check("plain record, two such rows: still no page", W.ahRowClicks, clicks)
	T.ok("plain record, two such rows: /xnah dc on says why", has(chatSince(ch), "in 2 rows: a click does not open a page"), chatSince(ch))
	slash("dc off")
	T.check("nothing refused by the game", table.concat(W.blocked, ", "), "")
	T.check("no errors", #W.errors, 0)
	noJadefire()
end)

T.scene("52 Wrath / Protection: a server that finds no whole name - the base name is searched after the empty answer", function()
	local X, panel, f = setup()
	jadefire(X, true)
	local key = "10000:14321"
	local c = onRow(X, trackedRow(panel, key))
	if not c then T.ok("a secure button", false) noJadefire() return end
	click(c)
	T.check("click: the full name first", (W.browseQueries[1] or {}).searchString, "Jadefire Pants of Fire Protection")
	W.advance(0.8)
	T.check("the empty answer: the base name searched", (W.browseQueries[2] or {}).searchString, "Jadefire Pants")
	T.check("the empty answer: XNAH's own search of the list (no click to press the game's button with)", (W.browseQueries[2] or {}).byGame, false)
	T.check("the empty answer: one chat line", #W.said("nothing listed as Jadefire Pants of Fire Protection - searching Jadefire Pants instead"), 1)
	T.check("the box shows the base name", f.SearchBar.SearchBox.text, "Jadefire Pants")
	W.advance(1)
	T.check("the answer: every bonus", listNames(), "Jadefire Pants of Fire Protection, Jadefire Pants of Frost Protection, Jadefire Pants of the Monkey")
	T.check("full names do not work (learned this session)", X.ahFullNames, false)
	-- a double-click now opens the bonus's own row
	W.advance(0.5)
	c = onRow(X, trackedRow(panel, key))
	local n = #W.browseQueries
	click(c)
	W.advance(0.15)
	click(c)
	T.check("double-click: no new search", #W.browseQueries, n)
	local ik = f.ItemBuyFrame.itemKey or {}
	T.check("double-click: the Fire Protection page", tostring(ik.itemID) .. ":" .. tostring(ik.itemSuffix), "10000:14321")
	-- from now on: the base name straight away (no empty search first)
	W.advance(1)
	c = onRow(X, trackedRow(panel, "2589"))
	click(c)
	W.advance(1.5)
	c = onRow(X, trackedRow(panel, key))
	n = #W.browseQueries
	click(c)
	T.check("later: the base name at once", (W.browseQueries[n + 1] or {}).searchString, "Jadefire Pants")
	T.check("later: by the game", (W.browseQueries[n + 1] or {}).byGame, true)
	W.advance(1.5)
	T.check("later: no second search", #W.browseQueries, n + 1)
	-- not listed at all (a fresh session): the full name, an empty answer, the base name, still nothing learned
	local X2, panel2 = setup()
	jadefire(X2, false)
	W.ah = {}
	W.list(2589, 40, 20, 3)
	c = onRow(X2, trackedRow(panel2, key))
	click(c)
	W.advance(2)
	T.check("not listed: the base name after the empty answer", (W.browseQueries[2] or {}).searchString, "Jadefire Pants")
	T.check("not listed: nothing learned", X2.ahFullNames, nil)
	T.check("nothing refused by the game", table.concat(W.blocked, ", "), "")
	T.check("no errors", #W.errors, 0)
	noJadefire()
end)

T.scene("52 the setting off: the old behaviour in every list; the Search AH button still works", function()
	local X, panel, f = setup(true)
	local tbl = market(X)
	local row = rowIn(tbl, "2589")
	W.hover(row)
	T.ok("off: no secure button over a Market row", not shownOver(X))
	T.check("off: no click line in the row's hover", has(tipText(), CLICK_TIP), false)
	row:Click("LeftButton")
	T.check("off: a click shows it in XNAH", X.UI.itemKey, "2589")
	W.advance(1)
	T.check("off: no search of the game's list", #W.browseQueries, 0)
	-- the tracked list: the v0.12.3 way (a double-click searches)
	local c = onRow(X, trackedRow(panel, "4306"))
	if not c then T.ok("a secure button", false) return end
	click(c)
	T.check("off, tracked list: a click does not search", #W.browseQueries, 0)
	W.advance(1)
	click(c)
	W.advance(0.15)
	click(c)
	T.check("off, tracked list: a double-click searches", (W.browseQueries[1] or {}).searchString, "Silk Cloth")
	-- the button: works either way
	W.advance(1.5)
	X.UI.ShowItem("2589")
	W.advance(0.3)
	c = onRow(X, panel.search)
	click(c)
	T.check("off: Search AH searches", (W.browseQueries[2] or {}).searchString, "Linen Cloth")
	T.check("off: by the game", (W.browseQueries[2] or {}).byGame, true)
	-- switched on from Settings: the Market rows search again
	X.S().listClickSearch = true
	W.advance(1.5)
	tbl = market(X)
	c = onRow(X, rowIn(tbl, "4306"))
	T.ok("on again: the button over a Market row", c:IsShown())
	click(c)
	T.check("on again: a Market click searches", (W.browseQueries[3] or {}).searchString, "Silk Cloth")
	T.check("nothing refused by the game", table.concat(W.blocked, ", "), "")
	T.check("no errors", #W.errors, 0)
end)

T.scene("52 lists in combat and with the auction house closed: a click only shows the item", function()
	local X, panel, f = setup()
	local tbl = market(X)
	local row = rowIn(tbl, "2589")
	local c = onRow(X, row)
	T.ok("shown before combat", c and c:IsShown())
	W.enterCombat()
	T.ok("combat: hidden", not c:IsShown())
	W.hover(row)
	T.ok("combat: not laid over a Market row", not c:IsShown())
	row:Click("LeftButton")
	T.check("combat: shown in XNAH", X.UI.itemKey, "2589")
	W.advance(1)
	T.check("combat: no search of the game's list", #W.browseQueries, 0)
	T.check("combat: nothing pressed", #W.secureActions, 0)
	T.check("combat: nothing refused", table.concat(W.blocked, ", "), "")
	W.leaveCombat()
	W.advance(0.3)
	W.closeAH()
	W.advance(0.3)
	tbl = market(X)
	row = rowIn(tbl, "4306")
	W.hover(row)
	T.ok("closed: no secure button", not c:IsShown())
	T.check("closed: no click line in the hover", has(tipText(), CLICK_TIP), false)
	row:Click("LeftButton")
	T.check("closed: shown in XNAH", X.UI.itemKey, "4306")
	T.check("closed: no search", #W.browseQueries, 0)
	T.check("nothing refused by the game", table.concat(W.blocked, ", "), "")
	T.check("no errors", #W.errors, 0)
end)

T.scene("52 /xnah dc: every list it serves, the list under the button, the Search AH button, the bonus searches", function()
	local X, panel, f = setup()
	-- every view built once (their lists hand themselves over then)
	for _, view in ipairs({"trends", "gold", "items"}) do X.UI.Open(view) W.advance(0.3) end
	local tbl = market(X)
	local n = #W.chat
	slash("dc")
	local text = chatSince(n)
	for _, part in ipairs({"tracked list (", "Market list (on screen)", "What changed list (Rising most)", "Item groups movers list",
		"Compare list", "Crafting list", "Moves with list", "flips list", "Best sellers list", "Recent list", "Your items list",
		"Your bags list", "Search AH (not shown)", "Wrath / Protection items are searched by their full name (not seen yet"}) do
		T.ok("dc: " .. part, has(text, part), text)
	end
	local c = onRow(X, rowIn(tbl, "2589"))
	n = #W.chat
	slash("dc")
	text = chatSince(n)
	T.ok("dc: the row under the button and its list", has(text, "(Linen Cloth) of the Market list"), text)
	T.ok("dc: what a click does now", has(text, "a click on Linen Cloth now: shows it in XNAH and searches it"), text)
	slash("dc on")
	n = #W.chat
	click(c)
	T.ok("dc on: the click's line names the list", has(chatSince(n), "click on Linen Cloth: secure button - pressed the game's Search button") and
		has(chatSince(n), "- in the Market list"), chatSince(n))
	W.advance(1.5)
	n = #W.chat
	slash("dc")
	text = chatSince(n)
	T.ok("dc: the last click and its list", has(text, "a click on Linen Cloth, way: secure button") and has(text, "in the Market list"), text)
	-- the Search AH button
	c = onRow(X, panel.search)
	n = #W.chat
	slash("dc")
	text = chatSince(n)
	T.ok("dc: over the Search AH button", has(text, "the Search AH button (Linen Cloth)"), text)
	T.ok("dc: what a press does now", has(text, "a press of Search AH now: searches Linen Cloth"), text)
	n = #W.chat
	click(c)
	T.ok("dc on: the press's line", has(chatSince(n), "Search AH press on Linen Cloth: secure button"), chatSince(n))
	slash("dc off")
	T.check("nothing refused by the game", table.concat(W.blocked, ", "), "")
	T.check("no errors", #W.errors, 0)
end)

T.scene("52 taint: nothing XNAH writes reaches the game's tables; no restricted call; no addon blamed", function()
	local X, panel, f = setup()
	local env = W.env
	local button = f.SearchBar.SearchButton
	local watched = {f, f.SearchBar, f.SearchBar.SearchBox, button, f.BrowseResultsFrame, f.CategoriesList,
		env.g_auctionHouseSortsBySearchContext, env.AuctionHouseSearchContext, env.AuctionCategories}
	local GAME = {displayMode = true, searched = true, text = true, frames = true, rowData = true, updates = true,
		browseResults = true, level = true, itemKey = true, HookScript = true, SetScript = true}
	local before = {}
	for i, t in ipairs(watched) do
		before[i] = {}
		for k in pairs(t) do before[i][k] = true end
	end
	local writes = {}
	local real = env.g_auctionHouseFilters
	env.g_auctionHouseFilters = setmetatable({}, {__index = real, __newindex = function(_, k, v)
		if W.gameCode == 0 then writes[#writes + 1] = tostring(k) end
		real[k] = v
	end})
	local added = {}
	for label, fr in pairs({window = f, SearchBar = f.SearchBar, SearchBox = f.SearchBar.SearchBox, SearchButton = button}) do
		local hs, ss = fr.HookScript, fr.SetScript
		fr.HookScript = function(self, k, fn) added[#added + 1] = label .. " HookScript " .. tostring(k) return hs(self, k, fn) end
		fr.SetScript = function(self, k, fn) if W.gameCode == 0 then added[#added + 1] = label .. " SetScript " .. tostring(k) end return ss(self, k, fn) end
	end
	local onClick = button.scripts.OnClick
	clear(f.calls)
	local tbl = market(X)
	local c = onRow(X, rowIn(tbl, "2589"))
	click(c)
	W.advance(1.5)
	X.UI.ShowItem("4306")
	W.advance(0.3)
	c = onRow(X, panel.search)
	click(c)
	W.advance(1.5)
	T.check("two searches by the game", #W.browseQueries, 2)
	T.ok("both sent by the game's own code", (W.browseQueries[1] or {}).byGame == true and (W.browseQueries[2] or {}).byGame == true)
	local new = {}
	for i, t in ipairs(watched) do
		for k in pairs(t) do if not before[i][k] and not GAME[k] then new[#new + 1] = tostring(k) end end
	end
	T.check("no new keys on the game's frames and tables", table.concat(new, ", "), "")
	T.check("XNAH wrote nothing into the game's saved filters", table.concat(writes, ", "), "")
	T.check("no scripts added to the game's frames", table.concat(added, ", "), "")
	T.ok("the Search button's OnClick is the game's own", button.scripts.OnClick == onClick)
	T.check("XNAH called nothing of the game's window", table.concat(f.calls, " | "), "")
	T.check("no buying, posting or cancelling", #W.restrictedCalls, 0)
	T.check("nothing refused by the game", table.concat(W.blocked, ", "), "")
	T.check("no red line about a blocked action", #W.said("blocked"), 0)
	T.ok("the secure button is a child of the whole screen", c.parent == env.UIParent and #c.points == 1 and c.points[1][2] == env.UIParent)
	T.check("no errors", #W.errors, 0)
end)
