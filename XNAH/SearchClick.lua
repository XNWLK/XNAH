-- A click on a tracked item (Items view) runs the game's OWN auction house search, exactly as if you had pressed its
-- Search button yourself; a double-click opens the item's own page in the game's window, exactly as if you had clicked
-- its row there (setting listClickSearch, on by default, v0.13.0). With the setting off (the v0.12.3 way): the
-- double-click searches, and a click after that search (or a double-click while the game's list already shows the
-- item) opens its page.
-- Why this way: a search started by XNAH's own code (calling the game's search functions, or pressing its button from
-- XNAH's code) marks the game's auction house code as "touched by an addon", and the game later refuses its own
-- protected actions (v0.9.0: the bank opened empty). The game has one way for an addon to press one of its buttons
-- cleanly: a "secure" button of the game's own kind (SecureActionButtonTemplate) with type = "click" and
-- clickbutton = the button to press. When you click that secure button with the mouse, the game's own code presses
-- the other button for you - XNAH's code is not part of that press.
-- How it works here:
--   * ONE such button, made once (out of combat), lies over the tracked item under the mouse while the game's auction
--     house is open. It is a child of the whole screen (UIParent) and placed by screen position, not tied to XNAH's
--     window, so XNAH's window never becomes "protected" itself. It is laid over a row when the mouse comes onto it,
--     after each redraw of the list, and by a small watcher (10 times a second, only while the auction house is open)
--     that finds the row under the mouse when no hover told us (the mouse already on a row, the button gone away).
--   * It lies on the DIALOG layer of the screen (set once when it is made), one layer above XNAH's window (HIGH).
--     v0.12.2 put it on the window's own layer, at a higher level, and the game still gave the clicks to the row:
--     XNAH's window is a "toplevel" window (it comes to the front when clicked), and the game puts such a window, with
--     everything in it, above the other frames of its layer whatever their level. A higher layer always wins.
--   * So it does not take clicks meant for something above XNAH's window, it is only laid over a row when the game
--     says that row is the top frame under the mouse, and it goes away when anything else becomes the top frame there
--     (a menu, a dialog, a game window), or when XNAH's own menu or dialogs or one of the game's pop-up boxes is open
--     over it.
--   * Everything you do on it is passed on to the row below: the hover (tooltip), a click (shows the item), a
--     right-click (the item menu), pressing and dragging (your own order).
--   * Its "PreClick" (XNAH's code, run by the game just BEFORE the secure part of a click, on its own) decides what the
--     secure part presses, if anything. "Search" = the item's name into the game's search box and clickbutton = the
--     game's Search button: the game's own StartSearch reads the box and searches (and goes back to its list from an
--     item's page; it searches in the category picked on the left). "Its page" = clickbutton = the game's own row of
--     that item, when the game's list shows it in exactly one row: the game's own row click opens its page
--     (Blizzard_AuctionHouseItemList.lua OnClick -> SelectBrowseResult).
--     With the setting on:
--       - a click (left, not the end of a drag) picks the item in XNAH as always, and searches it - unless the game's
--         window already shows its page, its list already shows the item, or a search of it is on its way;
--       - the second click of a double-click (the same item within X.DOUBLE_CLICK seconds) opens its page when the
--         answer is in by then; when it is not, the next click on that item opens its page once the answer shows it
--         in one row (a one-time chat line says so). Nothing opens by itself: only a click can press the game's row.
--     With the setting off: on the second click of a double-click it does nothing on that item's own page, opens its
--     page when the game's list shows it, else searches; when the answer shows it in one row, the next click (within
--     ARM_TIME) opens its page.
--     "PostClick" clears type again, so any other click does nothing in the secure part.
--   * In combat the game allows no changes to secure buttons: then it hides (when combat starts) and is not shown;
--     the rows work as before (their own double-click: X.ShowOnAuctionHouse). After combat it is placed again.
--   * /xnah dc prints what it is doing (Core.lua); /xnah dc on prints a line for each click and double-click. A plain
--     click's search says nothing in chat (it would fill the chat).
-- Only XNAH's own button is changed; the game's frames are only read (plain fields and GetChildren), never written,
-- and only named in our button's "clickbutton" setting.
local ADDON, X = ...
local UI = X.UI

local ARM_TIME = 60    -- seconds: a click after the search opens the item's page within this time
local EXPECT_TIME = 6  -- seconds: the answer of the search must come within this time to arm that click
local PENDING_TIME = 3 -- seconds: a click's search counts as on its way (no second search of it) until its answer
local WATCH_EVERY = 0.1
local HINT = " once more in XNAH's list to open its page in the auction house."

local catcher    -- the one secure button
local watcher    -- XNAH's own plain frame: finds the row under the mouse while the auction house is open
local tbl, opts  -- the tracked list it serves; opts.dragged() = true for the click that ends a drag
local over       -- the row frame it lies over now
local placed     -- where it was put ("left,bottom,width,height" in screen units)
local last       -- the last left click that was a click: {row, key, t, on = "button" or "row"}
local stuck      -- it could not be hidden (combat had already started): hidden after combat
local passing    -- PreClick is passing a click on to the row (then it is not a click that reached the row itself)
local viaPre     -- PreClick is running the row's own double-click (the old way)
local armed      -- {key, t}: the next click on this item opens its page in the game's window
local expect     -- {key, t, dbl, answered}: a search of this item went out; dbl = from a double-click (or its second
                 -- click came before the answer): armed when its answer shows the item in one row. answered = how
                 -- many rows of it the answer showed (nil: not in yet)
local hinted     -- the one-time chat line about "click once more" was said (this session)
local live       -- /xnah dc on: a chat line for each click and double-click
local diag       -- the last click or double-click: {t, key, kind, path, why, outcome, under = what the game said was
                 -- under the mouse}
local away       -- why it was last kept off a row (something else on top there), until it lies over one again

local function inCombat() return InCombatLockdown and InCombatLockdown() and true or false end
local function run(fn, ...)
	if type(fn) ~= "function" then return end
	local ok, err = pcall(fn, ...)
	if not ok then X.OnError(err) end
end
local function buttonsHeld()
	return IsMouseButtonDown and (IsMouseButtonDown("LeftButton") or IsMouseButtonDown("RightButton")) and true or false
end
local function itemText(key) return key and X.ItemText and X.ItemText(key) or tostring(key) end
-- the setting: a click searches, a double-click opens the page (UIItem.lua X.ClickSearchOn; on by default)
local function clickOn() return not X.ClickSearchOn or X.ClickSearchOn() end

local function isTable(v) return type(v) == "table" end
local function frameName(fr)
	if not isTable(fr) then return tostring(fr) end
	local n = X.Try(fr.GetDebugName, fr) or X.Try(fr.GetName, fr)
	return n and tostring(n) or "a frame without a name"
end
-- [[ what the game says is under the mouse ]] GetMouseFoci: the frames under the mouse, the top one first (the one
-- that gets a click). nil when the game cannot tell.
local function foci()
	if type(GetMouseFoci) ~= "function" then return nil end
	local list = X.Try(GetMouseFoci)
	if isTable(list) and not list.GetObjectType then return list end
	if isTable(list) then return {list} end
	return nil
end
local function topFocus()
	local list = foci()
	return list and list[1] or nil
end
local function underText()
	local list = foci()
	if not list then return "(the game cannot tell)" end
	local names = {}
	for _, fr in ipairs(list) do names[#names + 1] = frameName(fr) end
	return #names > 0 and table.concat(names, ", ") or "nothing"
end
-- fr is that frame or inside it
local function within(fr, parent)
	local n = 0
	while isTable(fr) and n < 40 do
		if fr == parent then return true end
		fr = X.Try(fr.GetParent, fr)
		n = n + 1
	end
	return false
end

-- [[ what happened: /xnah dc ]]
local function note(path, why, key, kind)
	kind = kind or "double-click"
	diag = {t = GetTime(), key = key, kind = kind, path = path, why = why, under = underText()}
	if live then X.Print(kind .. " on " .. itemText(key) .. ": " .. path .. " - " .. tostring(why) .. " (under the mouse: " .. diag.under .. ")") end
end
-- (Scan.lua: what the old way did next)
function X.DcOutcome(text)
	if not diag or GetTime() - diag.t > 5 then return end
	diag.outcome = text
	if live then X.Print("  then: " .. tostring(text)) end
end

-- [[ the game's window, read only ]]
local function ahFrame()
	local f = AuctionHouseFrame
	if X.ahOpen and type(f) == "table" and f.IsShown and X.Try(f.IsShown, f) then return f end
	return nil
end
-- the game's search box and Search button, while its auction house window is open (plain fields read only)
local function searchBar()
	local f = ahFrame()
	if not f then return nil end
	local bar = f.SearchBar
	if type(bar) ~= "table" then return nil end
	local box, button = bar.SearchBox, bar.SearchButton
	if type(box) ~= "table" or type(button) ~= "table" then return nil end
	return box, button
end
local function shown(fr) return isTable(fr) and fr.IsShown and X.Try(fr.IsShown, fr) and true or false end
local function visible(fr) return isTable(fr) and fr.IsVisible and X.Try(fr.IsVisible, fr) and true or false end
-- [[ something open over the row ]] the secure button lies one layer above XNAH's window (DIALOG): XNAH's own menu and
-- dialogs and the game's pop-up boxes must keep their clicks. XNAH's menu and small dialogs: while open at all; the
-- Your data window and the game's boxes: while the mouse is on them. Only read (IsShown / IsMouseOver).
local OWN_OPEN = {"XNAHDialog", "XNAHDialog2", "XNAHConfirm"}
local OVER_IT = {"XNAHDataFrame", "XNAHBackupFrame", "StaticPopup1", "StaticPopup2", "StaticPopup3", "StaticPopup4", "GameMenuFrame"}
local function covered()
	local K = X.K
	if K and K.MenuShown and K.MenuShown() then return "XNAH's menu is open" end
	for _, name in ipairs(OWN_OPEN) do
		if visible(_G[name]) then return name .. " is open" end
	end
	for _, name in ipairs(OVER_IT) do
		local fr = _G[name]
		if visible(fr) and X.Try(fr.IsMouseOver, fr) then return "the mouse is on " .. name end
	end
	return nil
end
-- why the secure button must not lie over this row now (nil: it may). The game's top frame under the mouse must be
-- the row itself (or the secure button already over it); anything else there is above XNAH's window.
local function blockedAt(row)
	local why = covered()
	if why then return why end
	local top = topFocus()
	if top and top ~= catcher and not within(top, row) then return "the top frame under the mouse is " .. frameName(top) end
	return nil
end
-- the game's row data (a browse result: {itemKey = {itemID, itemSuffix ...}}) is of this item
local function isItem(itemKey, key)
	if not isTable(itemKey) or not X.KeyOfItemKey then return false end
	local ok, k = pcall(X.KeyOfItemKey, {itemID = X.Plain(itemKey.itemID), itemSuffix = X.Plain(itemKey.itemSuffix)})
	return ok and k ~= nil and k == key
end
-- the game's window shows this item's own page
local function onPageOf(f, key)
	local mode = X.AHModeName and X.AHModeName(f)
	local id = X.KeyID(key)
	if mode == "ItemBuy" then
		local page = f.ItemBuyFrame
		return shown(page) and isItem(page.itemKey, key)
	elseif mode == "CommoditiesBuy" then
		local page = f.CommoditiesBuyFrame
		local list = isTable(page) and page.ItemList
		return shown(page) and isTable(list) and id ~= nil and X.Plain(list.itemID) == id
	end
	return false
end
-- how many rows of the game's list (all of them, also those scrolled away) are this item
local function resultsOf(f, key)
	local brf = f.BrowseResultsFrame
	local results = isTable(brf) and brf.browseResults
	if not isTable(results) then return 0 end
	local n = 0
	for _, r in ipairs(results) do
		if isTable(r) and isItem(r.itemKey, key) then n = n + 1 end
	end
	return n
end
-- the game's own row button of this item in its list, when the list shows exactly one row of it (nil + why)
local function resultRow(key)
	local f = ahFrame()
	if not f then return nil, "the auction house is not open" end
	if not (X.AHOnItemList and X.AHOnItemList(f)) then return nil, "the game's window is not on its list" end
	local n = resultsOf(f, key)
	if n == 0 then return nil, "the game's list does not hold it" end
	if n > 1 then return nil, "the game's list holds it " .. n .. " times" end
	local list = isTable(f.BrowseResultsFrame) and f.BrowseResultsFrame.ItemList
	local sb = isTable(list) and list.ScrollBox
	local target = isTable(sb) and sb.ScrollTarget
	if not (isTable(target) and target.GetChildren) then return nil, "the game's list rows were not found" end
	-- (the rows are re-used for other items on scrolling and sorting: the one that shows this item now)
	for _, row in ipairs({X.Try(target.GetChildren, target)}) do
		if isTable(row) and visible(row) and isTable(row.rowData) and isItem(row.rowData.itemKey, key) and row.Click then
			if row.IsEnabled and X.Try(row.IsEnabled, row) == false then return nil, "its row in the game's list is switched off" end
			return row
		end
	end
	return nil, "its row is scrolled out of sight in the game's list"
end

-- the item of a row of the tracked list
local function keyOf(row)
	if not (tbl and row) then return nil end
	for i, r in ipairs(tbl.rows) do
		if r == row then
			local item = tbl.items[i + tbl.offset]
			return item and item.key
		end
	end
end
local function rowIndex(row)
	if not (tbl and row) then return nil end
	for i, r in ipairs(tbl.rows) do if r == row then return i end end
end

local function hide()
	if not catcher then return true end
	if inCombat() then
		if catcher:IsShown() then stuck = true end
		return false
	end
	if over then X.Try(over.UnlockHighlight, over) end
	over, placed, stuck = nil, nil, false
	if catcher:GetAttribute("type") ~= nil then catcher:SetAttribute("type", nil) end
	if catcher:IsShown() then catcher:Hide() end
	catcher:ClearAllPoints()
	return true
end

-- the secure part presses this button (the game's Search button, or the game's own row of an item)
local function press(self, button)
	self:SetAttribute("clickbutton", button)
	self:SetAttribute("type", "click")
end
-- the item's own page: the game's own row of it pressed by the secure part
local function openPage(self, row, key)
	if inCombat() then return false end
	press(self, row)
	armed, expect = nil, nil
	-- (XNAH's own search of the item waits: the game's page searches it first)
	if X.HoldSearches then X.HoldSearches(2) end
	return true
end
-- the search: the name into the game's box, then the secure part presses its Search button. false + why: not possible
-- now (the old way runs instead after a double-click). dbl: the answer arms the next click (a double-click's search)
local function searchSecure(self, key, dbl)
	if inCombat() then return false, "in combat" end
	local box, button = searchBar()
	if not box then return false, "the game's search bar was not found" end
	if not visible(box) then return false, "the game's search box is not shown (Sell or Auctions tab)" end
	if not visible(button) then return false, "the game's Search button is not shown" end
	if button.IsEnabled and X.Try(button.IsEnabled, button) == false then return false, "the game's Search button is switched off" end
	local name = X.AHSearchName(key)
	if not name then return true, "no name to search (said in chat)" end
	if not pcall(box.SetText, box, name) then return false, "the name could not go into the game's search box" end
	press(self, button)
	armed, expect = nil, {key = key, t = GetTime(), dbl = dbl and true or false, sent = true}
	-- XNAH's own search of the item (for Buy cheapest now) waits for the answer of the game's search
	if X.HoldSearches then X.HoldSearches(3, true) end
	-- (with the setting on, a click searches: no chat line, it would fill the chat - /xnah dc on tells)
	if not clickOn() then X.Print("searching the auction house for " .. X.ItemText(key) .. ".") end
	return true, "pressed the game's Search button"
end
-- the old way (XNAH's own search, or the name in the box for Enter): the row's own double-click
local function oldWay(row, key, why)
	note("old way", why, key)
	expect = {key = key, t = GetTime(), dbl = true}
	viaPre = true
	run(row:GetScript("OnDoubleClick"), row, "LeftButton")
	viaPre = false
end
-- the next click on this item opens its page (the game's list shows it in one row); the one-time chat line
local function arm(key)
	armed = {key = key, t = GetTime()}
	if live then X.Print("the answer shows " .. itemText(key) .. ": the next click on it opens its page") end
	if not hinted then
		hinted = true
		X.Print("click " .. X.ItemText(key) .. HINT)
	end
end
-- a search of this item sent through the secure button, its answer not in yet
local function pendingOf(key)
	local e = expect
	return e ~= nil and e.sent and e.key == key and e.answered == nil and GetTime() - e.t <= PENDING_TIME
end
-- why a click on this item does not search it now (nil: it searches)
local function noSearchWhy(key)
	if not clickOn() then return "the setting is off (a double-click searches)" end
	if inCombat() then return "in combat" end
	local f = ahFrame()
	if not f then return "the auction house is not open" end
	if onPageOf(f, key) then return "the game's window already shows its page" end
	if X.AHOnItemList and X.AHOnItemList(f) and resultsOf(f, key) > 0 then return "the game's list already shows it" end
	if pendingOf(key) then return "a search of it is on its way" end
	return nil
end
-- a click (setting on): after the row's own click picked the item, the game's own search of it. first = that click
-- (last): .searched = it sent the search, .pending = one was on its way already (a double-click then waits for it)
local function clickSearch(self, key, first)
	local why = noSearchWhy(key)
	if why then
		first.pending = pendingOf(key)
		note("no search", why, key, "click")
		return
	end
	local ok, what = searchSecure(self, key, false)
	first.searched = ok and expect ~= nil and expect.key == key
	note(ok and "secure button" or "no search", what, key, "click")
end
-- the second click of a double-click; first = the first click (last), or nil
local function doubleClick(self, row, key, first)
	if inCombat() then oldWay(row, key, "in combat (the game allows no changes to secure buttons)") return end
	local f = ahFrame()
	if f and onPageOf(f, key) then
		armed = nil
		note("secure button", "the game's window already shows its page: nothing to do", key)
		return
	end
	local gameRow, rowWhy = resultRow(key)
	if gameRow and openPage(self, gameRow, key) then
		note("secure button", "the game's list shows it: pressed its row there (its page opens)", key)
		return
	end
	-- setting on: the first click searched it (or a search of it was on its way then): no second search
	local e = expect
	if clickOn() and first and (first.searched or first.pending) and e and e.key == key and GetTime() - e.t <= EXPECT_TIME then
		if e.answered == nil then
			e.dbl = true -- (its answer arms the next click)
			note("secure button", "the answer to the click's search is not in yet: the next click on it opens its page once it is", key)
		else
			note("secure button", "the answer is in, but its page cannot open: " .. tostring(rowWhy), key)
		end
		return
	end
	local ok, why = searchSecure(self, key, true)
	if ok then note("secure button", why, key) return end
	oldWay(row, key, why)
end

local function preClick(self, button)
	if not inCombat() and self:GetAttribute("type") ~= nil then self:SetAttribute("type", nil) end
	local row = over
	if not (row and row:IsVisible()) then last = nil return end
	local key = keyOf(row)
	local dragged = opts and opts.dragged and opts.dragged() or false
	local now = GetTime()
	if button == "LeftButton" and not dragged and last and last.row == row and last.key == key and key
		and now - last.t <= X.DOUBLE_CLICK then
		local first = last
		last = nil
		doubleClick(self, row, key, first)
		return
	end
	passing = true
	run(row:GetScript("OnClick"), row, button) -- a click, as on the row itself
	passing = false
	if button == "LeftButton" and not dragged and key then
		last = {row = row, key = key, t = now, on = "button"}
		-- the click after a search that found it: its page in the game's window
		if armed and armed.key == key and now - armed.t <= ARM_TIME and not inCombat() then
			local gameRow, why = resultRow(key)
			if gameRow and openPage(self, gameRow, key) then
				note("secure button", "a click after the search: pressed its row in the game's list (its page opens)", key, "click")
				return
			end
			armed = nil
			if live then X.Print("click on " .. itemText(key) .. ": its page cannot open - " .. tostring(why)) end
		end
		-- setting on: the click searches it in the game's auction house
		if clickOn() then clickSearch(self, key, last) end
	else
		last = nil
	end
end
local function postClick(self)
	if not inCombat() and self:GetAttribute("type") ~= nil then self:SetAttribute("type", nil) end
end

local function mouseOn(self, r)
	return X.Try(self.IsMouseOver, self) or (r and X.Try(r.IsMouseOver, r)) or false
end

local function make()
	if catcher then return catcher end
	if inCombat() then return nil end
	local ok, b = pcall(CreateFrame, "Button", "XNAHSearchClick", UIParent, "SecureActionButtonTemplate")
	if not ok or not b then return nil end
	b:Hide()
	-- one layer above XNAH's window, set once here (out of combat): the game gives a click to the frame on the highest
	-- layer first, and XNAH's window, a "toplevel" window, sorts above every other frame of its own layer (HIGH)
	b:SetFrameStrata("DIALOG")
	b:SetFrameLevel(1) -- (the lowest of its layer: the game's own boxes on that layer lie above it)
	b:SetAlpha(1) -- (no textures, so nothing shows; never alpha 0: the game may skip fully see-through frames)
	b:EnableMouse(true)
	-- the mouse wheel on it scrolls the list below (the hover then shows the item now in that row)
	b:EnableMouseWheel(true)
	b:SetScript("OnMouseWheel", function(_, delta)
		if not tbl then return end
		run(tbl:GetScript("OnMouseWheel"), tbl, delta)
		local r = over
		if r and r:IsVisible() and keyOf(r) then run(r:GetScript("OnEnter"), r) end
	end)
	-- a click acts when the mouse button is let go, once: only "up" clicks reach it, and useOnKeyDown = false makes the
	-- secure part act on "up" whatever the game's setting "cast on key down" (ActionButtonUseKeyDown) is
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b:SetAttribute("useOnKeyDown", false)
	b:SetScript("PreClick", preClick)
	b:SetScript("PostClick", postClick)
	-- pressing and letting go: passed on to the row (dragging your own order)
	b:SetScript("OnMouseDown", function(_, button) local r = over if r then run(r:GetScript("OnMouseDown"), r, button) end end)
	b:SetScript("OnMouseUp", function(_, button) local r = over if r then run(r:GetScript("OnMouseUp"), r, button) end end)
	b:SetScript("OnEnter", function() local r = over if r then run(r:GetScript("OnEnter"), r) end end)
	b:SetScript("OnLeave", function(self)
		local r = over
		if r then run(r:GetScript("OnLeave"), r) end
		if not buttonsHeld() and not (r and X.Try(r.IsMouseOver, r)) then hide() end
	end)
	-- while shown: goes away when the row, the auction house or the mouse leaves; follows the row if it moved. "The
	-- mouse left" = neither on the button nor on its row (a button placed this very frame may not know its own place
	-- yet; the row does)
	b:SetScript("OnUpdate", function(self)
		if inCombat() then return end
		local r = over
		if not (r and r:IsVisible() and searchBar()) then hide() return end
		if not mouseOn(self, r) and not buttonsHeld() then
			run(r:GetScript("OnLeave"), r)
			hide()
			return
		end
		UI.SearchClickPlace(r)
	end)
	catcher = b
	return b
end

-- lays the secure button over a row of the tracked list (out of combat, while the auction house is open)
function UI.SearchClickPlace(row)
	if not (tbl and row) or inCombat() then return end
	if not row:IsVisible() or not searchBar() then hide() return end
	if row ~= over and buttonsHeld() then return end -- (not while a button is held: a drag goes on)
	if not keyOf(row) then hide() return end
	-- something else on top under the mouse, or a menu / dialog open over it: away (not during a drag: the button
	-- that was pressed gets the letting go, and passes it to the row)
	if not buttonsHeld() then
		local why = blockedAt(row)
		if why then
			away = why
			if catcher and catcher:IsShown() then run(row:GetScript("OnLeave"), row) end
			hide()
			return
		end
	end
	if not make() then return end
	local l, b, w, h = row:GetLeft(), row:GetBottom(), row:GetWidth(), row:GetHeight()
	local screen = UIParent:GetEffectiveScale()
	if not (l and b and w and h and screen and screen > 0) then return end
	local s = (row:GetEffectiveScale() or 1) / screen
	local where = string.format("%.1f,%.1f,%.1f,%.1f", l * s, b * s, w * s, h * s)
	if over ~= row then
		if over then X.Try(over.UnlockHighlight, over) end
		over = row
	end
	if where ~= placed then
		catcher:ClearAllPoints()
		catcher:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", l * s, b * s)
		catcher:SetSize(w * s, h * s)
		placed = where
	end
	away = nil
	X.Try(row.LockHighlight, row) -- (the row looks hovered: the mouse is on the button above it)
	if not catcher:IsShown() then catcher:Show() end
end

-- after the list redrew (scrolling, sorting, a drag ended), and from the watcher: the row the mouse is on now; a row
-- gone: away
function UI.SearchClickCheck()
	if not tbl or inCombat() then return end
	if over and not over:IsVisible() then hide() end
	if not searchBar() then if catcher and catcher:IsShown() then hide() end return end
	if buttonsHeld() then return end
	if catcher and catcher:IsShown() and over and X.Try(over.IsMouseOver, over) then return end
	for _, row in ipairs(tbl.rows) do
		if row ~= over and row:IsVisible() and X.Try(row.IsMouseOver, row) then UI.SearchClickPlace(row) return end
	end
end

-- a click that reached the row ITSELF (the secure button was not over it; the tracked list's OnClick calls this).
-- Returns true when it was the second click of a double-click whose first click was on the secure button (then the
-- old way ran). Also lays the secure button over that row, so a second click goes to it.
function UI.SearchClickRowClick(row, key, button)
	if passing or not tbl then return false end
	if live and catcher and catcher:IsShown() and over == row then
		X.Print("click on " .. itemText(key) .. " reached the row itself, not the secure button over it (under the mouse: " .. underText() .. ")")
	end
	if button ~= "LeftButton" or not key then last = nil return false end
	local now = GetTime()
	if last and last.on == "button" and last.row == row and last.key == key and now - last.t <= X.DOUBLE_CLICK then
		last = nil
		-- setting on: the first click searched it, or the game's list already shows it. The row itself cannot press
		-- the game's row: the next click (on the secure button) opens its page
		if clickOn() and not inCombat() and ahFrame() then
			if pendingOf(key) then
				expect.dbl = true
				note("on the row", "the second click landed on the row (the secure button moved or went away after the first): " ..
					"the next click on it opens its page once the answer is in", key)
				return true
			end
			if resultRow(key) then
				note("on the row", "the second click landed on the row (the secure button moved or went away after the first): " ..
					"the next click on it opens its page", key)
				arm(key)
				return true
			end
		end
		viaPre = true -- (the reason is said here, not by the row's double-click)
		note("old way", "the second click landed on the row (the secure button moved or went away after the first)", key)
		expect = {key = key, t = now, dbl = true}
		run(row:GetScript("OnDoubleClick"), row, "LeftButton")
		viaPre = false
		return true
	end
	last = {row = row, key = key, t = now, on = "row"}
	if not inCombat() and ahFrame() then UI.SearchClickPlace(row) end
	return false
end

-- why the row itself got a double-click (the secure button did not catch it)
local function whyRow(row)
	if inCombat() then return "in combat (the secure button stays hidden then)" end
	if not ahFrame() then return "the auction house is not open" end
	if not catcher then return "the secure button was not made yet (it is made when the mouse comes onto a tracked item with the auction house open)" end
	if not catcher:IsShown() then
		return "the secure button was hidden at that moment" .. (away and (" (" .. away .. ")") or "")
	end
	if over ~= row then return "the secure button lay over another row" end
	return string.format("the secure button lay over this row, but the row got the clicks (button %s level %s, row %s level %s)",
		tostring(X.Try(catcher.GetFrameStrata, catcher)), tostring(X.Try(catcher.GetFrameLevel, catcher)),
		tostring(X.Try(row.GetFrameStrata, row)), tostring(X.Try(row.GetFrameLevel, row)))
end

-- the tracked list (UIItem.lua) hands its table over once it is built
function UI.SearchClickAttach(t, o)
	tbl, opts = t, o or {}
	t.onRowEnter = function(row)
		if over == row and catcher and catcher:IsShown() then return end
		UI.SearchClickPlace(row)
	end
	-- the row's own double-click (the old way): when it is not run by PreClick, the row itself got the clicks
	local own = t.onDoubleClick
	if type(own) == "function" and not t.xnahDcWrapped then
		t.xnahDcWrapped = true
		t.onDoubleClick = function(r, rowFrame)
			if not viaPre then
				note("old way", whyRow(rowFrame), r and r.key)
				expect = r and r.key and {key = r.key, t = GetTime(), dbl = true} or nil
			end
			return own(r, rowFrame)
		end
	end
end
UI.SearchClickButton = function() return catcher end -- (for the test scenes)

-- the watcher: XNAH's own plain frame, shown only while the auction house is open
local function watch()
	if watcher then return end
	watcher = CreateFrame("Frame")
	watcher:Hide()
	local wait = 0
	watcher:SetScript("OnUpdate", function(_, elapsed)
		wait = wait - (elapsed or 0)
		if wait > 0 then return end
		wait = WATCH_EVERY
		if inCombat() or not tbl or not tbl:IsVisible() then return end
		UI.SearchClickCheck()
	end)
end

-- the answer to a search of the item: noted (a double-click then knows it is in); after a double-click's search (or a
-- double-click whose second click came before the answer) its row in the game's list -> the next click opens its page.
-- A plain click's search arms nothing: a later click on the item just picks it (the list shows it). Nothing is
-- opened here: only a click can press the game's row.
X.On("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", function()
	local e = expect
	if not e or e.answered ~= nil then return end
	X.After(0.15, function() -- (the game's list fills first)
		if expect ~= e or e.answered ~= nil then return end
		if GetTime() - e.t > EXPECT_TIME then expect = nil return end
		local f = ahFrame()
		if not (f and X.AHOnItemList and X.AHOnItemList(f)) then expect = nil return end
		local n = resultsOf(f, e.key)
		e.answered = n
		if not e.dbl then return end
		if n ~= 1 then
			if live then X.Print("the answer shows " .. itemText(e.key) .. " in " .. n .. " rows: a click does not open a page") end
			return
		end
		arm(e.key)
	end)
end)

-- combat: the game allows no changes to secure buttons once it has started. The game sends PLAYER_REGEN_DISABLED just
-- before, so it is hidden then; if that was too late, it is hidden after combat. Until then the rows work as before.
X.On("PLAYER_REGEN_DISABLED", function()
	last = nil
	if catcher and catcher:IsShown() then hide() end
end)
X.On("PLAYER_REGEN_ENABLED", function()
	if catcher and (catcher:IsShown() or stuck) then hide() end
	X.After(0, function() if UI.SearchClickCheck then UI.SearchClickCheck() end end) -- (the row under the mouse again)
end)
X.On("XNAH_AH", function(open)
	if open then
		watch()
		watcher:Show()
		X.After(0, function() if UI.SearchClickCheck then UI.SearchClickCheck() end end) -- (the mouse already on a row)
	else
		last, armed, expect = nil, nil, nil
		if watcher then watcher:Hide() end
		hide()
	end
end)

-- [[ /xnah dc ]] one fact per line; only reads (the game's values and XNAH's own)
local function yes(v) return v and "yes" or "no" end
local function describeClick(v)
	if v == nil then return "none" end
	local f = AuctionHouseFrame
	local search = isTable(f) and isTable(f.SearchBar) and f.SearchBar.SearchButton
	if search and rawequal(v, search) then return "the game's Search button" end
	if isTable(v) and isTable(v.rowData) and isTable(v.rowData.itemKey) and X.KeyOfItemKey then
		local ok, k = pcall(X.KeyOfItemKey, v.rowData.itemKey)
		return "a row of the game's list (" .. (ok and k and itemText(k) or "?") .. ")"
	end
	return frameName(v)
end
local function cvar(name)
	local v
	if C_CVar and C_CVar.GetCVar then v = X.Try(C_CVar.GetCVar, name) end
	if v == nil and GetCVar then v = X.Try(GetCVar, name) end
	return v
end
function X.SearchClickReport(arg)
	arg = (arg or ""):lower()
	if arg == "on" then live = true X.Print("click lines on: each click and double-click on a tracked item says which way it went and why (/xnah dc off)") return end
	if arg == "off" then live = false X.Print("click lines off") return end
	local lines = {}
	local function add(fn)
		local ok, text = pcall(fn)
		lines[#lines + 1] = ok and tostring(text) or ("(could not read: " .. tostring(text) .. ")")
	end
	add(function() return "SearchClick.lua: loaded. Secure button: " .. (catcher and ("made (" .. frameName(catcher) .. ")") or "not made yet (made when the mouse comes onto a tracked item with the auction house open)") end)
	add(function()
		return "setting \"Clicking a tracked item searches it in the auction house\": " .. (clickOn()
			and "on - a click searches it, a double-click opens its page"
			or "off - a double-click searches it, the next click opens its page")
	end)
	-- (what a click on the item under the button would do now)
	add(function()
		local key = over and keyOf(over)
		if not key then return "a click now: (the button lies over no row)" end
		local head = "a click on " .. itemText(key) .. " now: "
		if armed and armed.key == key and GetTime() - armed.t <= ARM_TIME then return head .. "opens its page (after the search)" end
		local why = noSearchWhy(key)
		if why then return head .. "only shows it in XNAH, no search (" .. why .. ")" end
		return head .. "shows it in XNAH and searches it (the game's Search button)"
	end)
	add(function()
		if not catcher then return "button shown: no" end
		local w, h = X.Try(catcher.GetWidth, catcher), X.Try(catcher.GetHeight, catcher)
		local l, b = X.Try(catcher.GetLeft, catcher), X.Try(catcher.GetBottom, catcher)
		return string.format("button shown: %s, size %s x %s, at left %s bottom %s (screen units)", yes(catcher:IsShown()),
			w and string.format("%.0f", w) or "?", h and string.format("%.0f", h) or "?",
			l and string.format("%.0f", l) or "?", b and string.format("%.0f", b) or "?")
	end)
	add(function()
		if not over then return "button lies over: no row" end
		local i = rowIndex(over)
		local l, b = X.Try(over.GetLeft, over), X.Try(over.GetBottom, over)
		local s = (X.Try(over.GetEffectiveScale, over) or 1) / (X.Try(UIParent.GetEffectiveScale, UIParent) or 1)
		return string.format("button lies over: row %s (%s), that row at left %s bottom %s (screen units)", tostring(i),
			itemText(keyOf(over)), l and string.format("%.0f", l * s) or "?", b and string.format("%.0f", b * s) or "?")
	end)
	add(function() return "mouse on the button: " .. yes(catcher and X.Try(catcher.IsMouseOver, catcher)) .. ", mouse on its row: " .. yes(over and X.Try(over.IsMouseOver, over)) .. ", mouse enabled: " .. yes(catcher and X.Try(catcher.IsMouseEnabled, catcher)) end)
	-- (the list of the frames under the mouse, the top one first: the one that gets a click)
	add(function() return "under the mouse: " .. underText() end)
	add(function()
		local fr = UI.Frame and UI.Frame()
		local top = fr and fr.IsToplevel and X.Try(fr.IsToplevel, fr)
		return string.format("strata / level: button %s / %s, XNAH's window %s / %s (comes to the front when clicked: %s), the row %s / %s",
			tostring(catcher and X.Try(catcher.GetFrameStrata, catcher) or "-"), tostring(catcher and X.Try(catcher.GetFrameLevel, catcher) or "-"),
			tostring(fr and X.Try(fr.GetFrameStrata, fr) or "-"), tostring(fr and X.Try(fr.GetFrameLevel, fr) or "-"), yes(top),
			tostring(over and X.Try(over.GetFrameStrata, over) or "-"), tostring(over and X.Try(over.GetFrameLevel, over) or "-"))
	end)
	add(function()
		local why = covered()
		return "open over the list: " .. (why or "nothing") .. "; last kept off a row because: " .. (away or "-")
	end)
	add(function() return "in combat: " .. yes(inCombat()) end)
	add(function()
		local f = AuctionHouseFrame
		return "auction house open: XNAH thinks " .. yes(X.ahOpen) .. ", the game's window shown " .. yes(isTable(f) and shown(f))
	end)
	add(function()
		local f = AuctionHouseFrame
		if not isTable(f) then return "the game's window shows: (not loaded yet)" end
		local mode = X.AHModeName and X.AHModeName(f)
		local onList = X.AHOnItemList and X.AHOnItemList(f)
		local text = mode == "Buy" and "its list" or (mode == "ItemBuy" or mode == "CommoditiesBuy") and "an item's page" or "another view"
		return "the game's window shows: " .. tostring(mode or "a view XNAH does not know") .. " (" .. text .. "); recognised as its list: " .. yes(onList)
	end)
	add(function()
		local f = AuctionHouseFrame
		local brf = isTable(f) and f.BrowseResultsFrame
		local res = isTable(brf) and brf.browseResults
		return "its list (BrowseResultsFrame) shown: " .. yes(shown(brf)) .. ", rows in it: " .. (isTable(res) and #res or "?")
	end)
	add(function()
		local f = AuctionHouseFrame
		local bar = isTable(f) and f.SearchBar
		local button = isTable(bar) and bar.SearchButton
		return "search bar shown: " .. yes(visible(bar)) .. ", Search button shown: " .. yes(visible(button)) .. ", switched on: " .. yes(isTable(button) and button.IsEnabled and X.Try(button.IsEnabled, button))
	end)
	add(function()
		local f = ahFrame()
		if not f then return "item pages: (auction house closed)" end
		local mode = X.AHModeName and X.AHModeName(f)
		if mode == "ItemBuy" and isTable(f.ItemBuyFrame) and isTable(f.ItemBuyFrame.itemKey) and X.KeyOfItemKey then
			local ok, k = pcall(X.KeyOfItemKey, f.ItemBuyFrame.itemKey)
			return "the page shown is of: " .. (ok and k and itemText(k) or "?")
		elseif mode == "CommoditiesBuy" and isTable(f.CommoditiesBuyFrame) and isTable(f.CommoditiesBuyFrame.ItemList) then
			local id = X.Plain(f.CommoditiesBuyFrame.ItemList.itemID)
			return "the page shown is of: " .. (id and itemText(tostring(id)) or "?")
		end
		return "the page shown is of: (no item page)"
	end)
	add(function() return "game setting ActionButtonUseKeyDown: " .. tostring(cvar("ActionButtonUseKeyDown")) .. "; the button's useOnKeyDown: " .. tostring(catcher and catcher:GetAttribute("useOnKeyDown")) end)
	add(function() return "the button's type: " .. tostring(catcher and catcher:GetAttribute("type")) .. ", clickbutton: " .. describeClick(catcher and catcher:GetAttribute("clickbutton")) end)
	add(function()
		if armed and GetTime() - armed.t <= ARM_TIME then
			local _, why = resultRow(armed.key)
			return string.format("next click opens the page of: %s (%d s left)%s", itemText(armed.key), math.floor(ARM_TIME - (GetTime() - armed.t)),
				why and (" - but now: " .. why) or "")
		end
		return "next click opens a page: no"
	end)
	add(function()
		if not diag then return "last click or double-click: none yet (since the last /reload)" end
		return string.format("last click or double-click: %d s ago, a %s on %s, way: %s - %s%s; under the mouse then: %s", math.floor(GetTime() - diag.t),
			diag.kind or "double-click", itemText(diag.key), diag.path, tostring(diag.why), diag.outcome and ("; then: " .. diag.outcome) or "",
			tostring(diag.under))
	end)
	add(function() return "a line for each click and double-click: " .. (live and "on (/xnah dc off)" or "off (/xnah dc on)") end)
	for _, l in ipairs(lines) do X.Print(l) end
	return lines
end
