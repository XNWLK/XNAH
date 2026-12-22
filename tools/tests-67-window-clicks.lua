-- XNAH test scenes, part 67: the window frame, the click search with a bag over the list, and Settings (after v0.23.2):
--   * the secure click button takes the mouse only near the point where the game said the row is on top: slid along the
--     row onto a bag that lies over XNAH's window, the bag gets the click; a bag opened by its key under a resting
--     mouse gets it too; clicks, double-clicks and holding stay as they were along the free part of the row;
--   * a press on a list row brings XNAH's window to the front (not in combat);
--   * dragging the docked window undocks it, setting dockAH, no room beside the auction house: undocked, on the screen;
--   * the header's time comes from the last SAVED full scan and goes on by itself; "Ready in" also after closing;
--   * hovers on switched-off buttons, the menu kept on the screen, no "Never suggest buying this", the two delete
--     buttons, the tick boxes dockAH and buyJump, nothing on the Settings page overlaps.
-- Every scene title starts with "67" (node tools/test.js 67).

-- (kept by the stand-in from here on: which part of a frame takes the mouse; protected frames refuse it in combat)
function W.Frame.SetHitRectInsets(self, l, r, t, b)
	if self.protected and W.combat and (W.gameCode or 0) == 0 then W.blocked[#W.blocked + 1] = "SetHitRectInsets" return end
	self.insets = {l, r, t, b}
end
function W.Frame.SetClampedToScreen(self, on) self.clamped = on and true or false end

local function has(text, part) return tostring(text or ""):find(part, 1, true) ~= nil end
local function label(b) return W.plain(W.buttonText(b)) end
local function tip() return W.tipText() end
local function history(X, key, usual, minNow, name)
	local now = X.Now()
	for d = 20, 1, -1 do X.Record(key, now - d * 86400, usual, usual, 100, 10, name, 1) end
	X.Record(key, now, minNow, usual, 100, 10, name, 1)
end

-- [[ a small screen with real places ]] the tracked list's rows, the secure button (with the part of it that takes the
-- mouse) and bags have places on the screen; S.at(x, y) puts the mouse there, S.frames(n) lets n frames pass: in each
-- the game first finds the frame under the mouse, then runs OnUpdate
local function screen()
	local X = W.start()
	history(X, "2589", 50, 40, "Linen Cloth")
	history(X, "4306", 1000, 900, "Silk Cloth")
	for _, key in ipairs({"2589", "4306"}) do X.SetWatched(key, true) end
	W.list(2589, 40, 20, 3)
	W.list(4306, 900, 20, 2)
	W.ahWindow()
	W.openAH()
	W.advance(0.5)
	X.UI.Open("items")
	W.advance(0.3)
	local S = {X = X, tbl = X.UI.tabs.items.panel.tbl, bags = {}}
	local function rectOf(f)
		if f.place then return f.place end
		local p = f.points[1]
		if p and f == X.UI.SearchClickButton() then return {p[4], p[5], f.w, f.h} end
	end
	local function inRect(f, insets)
		local r = rectOf(f)
		if not r then return false end
		local i = insets and f.insets or {0, 0, 0, 0}
		local x, y = W.cursor[1], W.cursor[2]
		return x >= r[1] + i[1] and x <= r[1] + r[3] - i[2] and y >= r[2] + i[4] and y <= r[2] + r[4] - i[3]
	end
	for i, row in ipairs(S.tbl.rows) do
		row.place = {100, 600 - i * 18, 220, 17}
		-- (the places are screen units; a frame answers in its own, the window may be drawn smaller)
		local function own(v) return function() return v / row:GetEffectiveScale() end end
		row.GetLeft, row.GetBottom, row.GetWidth, row.GetHeight = own(100), own(600 - i * 18), own(220), own(17)
		row.IsMouseOver = function() return inRect(row) end
	end
	-- (a bag: on the window's own layer, clicked last, so in front of it; behind = true: XNAH's window clicked last)
	function S.bag(place, parent, behind)
		local b = W.newFrame("Button", nil, parent or W.env.UIParent)
		b.place, b.clicks = place, 0
		b:SetFrameStrata("MEDIUM")
		b:SetToplevel(true)
		b:SetFrameLevel(behind and 0 or 200)
		b:SetScript("OnClick", function() b.clicks = b.clicks + 1 end)
		b.IsMouseOver = function() return b:IsVisible() and inRect(b) end
		S.bags[#S.bags + 1] = b
		return b
	end
	function S.frames(n)
		for _ = 1, n or 1 do
			local list = {}
			for _, row in ipairs(S.tbl.rows) do if row:IsVisible() and inRect(row) then list[#list + 1] = row end end
			for _, b in ipairs(S.bags) do if b:IsVisible() and inRect(b) then list[#list + 1] = b end end
			local c = X.UI.SearchClickButton()
			if c then
				c.IsMouseOver = function() return inRect(c) end
				if c:IsShown() and inRect(c, true) then list[#list + 1] = c end
			end
			-- (while a mouse button is held the game keeps the frame that was pressed)
			if not next(W.held or {}) then W.pointAt(list) end
			W.advance(0.05)
		end
		return W.mouseFocus
	end
	function S.at(x, y, n) W.cursor = {x, y} return S.frames(n or 1) end
	function S.click()
		W.mouseDown(W.mouseFocus)
		S.frames(1)
		W.mouseUp()
	end
	-- letting go: a click only when the pressed frame still takes the mouse there
	function S.release()
		local c = X.UI.SearchClickButton()
		if c and W.pressed == c and c:IsShown() and inRect(c, true) then W.mouseFocus = c end
		W.mouseUp()
	end
	S.y = 600 - 18 + 8
	return S
end

T.scene("67 click search: slid along the row onto a bag over the window, the bag gets the click", function()
	local S = screen()
	local X = S.X
	S.at(120, S.y, 3)
	local c = X.UI.SearchClickButton()
	T.ok("on the free part of the row: the secure button on top", c and W.mouseFocus == c)
	if not c then return end
	local bag = S.bag({220, 300, 200, 400}) -- (covers the right half of the row)
	S.frames(20)
	T.ok("a bag beside the mouse: the button stays", W.mouseFocus == c)
	-- slid slowly to the right, onto the bag
	local first
	for x = 120, 260, 2 do
		S.at(x, S.y)
		if not first and x >= 220 and W.mouseFocus == bag then first = x end
	end
	T.ok("the bag is on top as soon as the mouse is a little way into it", first ~= nil and first <= 220 + 14, first)
	T.ok("the button went away", not c:IsShown())
	local n = #W.browseQueries
	S.click()
	T.check("a click there: the bag's", bag.clicks, 1)
	T.check("a click there: no search", #W.browseQueries, n)
	S.frames(20)
	T.ok("the mouse resting on the bag: the button does not come back", W.mouseFocus == bag and not c:IsShown())
	-- in one go from the free part onto the bag
	S.at(120, S.y, 3)
	T.ok("back on the free part: the button again", W.mouseFocus == c)
	S.at(300, S.y, 2)
	T.ok("in one go onto the bag: the bag on top", W.mouseFocus == bag)
	S.click()
	T.check("a click there: the bag's again", bag.clicks, 2)
	-- the free part still works: a click searches through the game's own code
	S.at(150, S.y, 3)
	S.click()
	T.check("a click on the free part: searched by the game", (W.browseQueries[n + 1] or {}).byGame, true)
	T.check("the item is shown", X.UI.itemKey, "2589")
	T.check("nothing refused by the game", table.concat(W.blocked, ", "), "")
	T.check("no errors", #W.errors, 0)
end)

T.scene("67 click search: along the free row clicks, double-clicks and holding are as before", function()
	local S = screen()
	local X = S.X
	local c
	W.browseLag = 0.05
	-- slid along the whole row: the button is back under the mouse after at most two frames, with the row's hover
	local missed = 0
	for x = 105, 315, 5 do
		S.at(x, S.y, 3)
		c = X.UI.SearchClickButton()
		if W.mouseFocus ~= c then missed = missed + 1 end
	end
	T.check("slid along the row: the button always comes along", missed, 0)
	T.ok("the row's tooltip is up", has(tip(), "Linen Cloth"), tip())
	T.ok("the button still covers the whole row", math.abs(c.w - 220) < 0.01 and math.abs(c.points[1][4] - 100) < 0.01, c.w)
	-- pressed at the edge of the part that takes the mouse, the hand slips a little past it, let go: a click, as before
	S.at(200, S.y, 3)
	S.at(211, S.y, 3)
	W.mouseDown(W.mouseFocus)
	S.at(214, S.y)
	T.check("held: the whole row takes the mouse", table.concat(c.insets or {}, ","), "0,0,0,0")
	W.mouseFocus = nil -- (the game asks again which frame the mouse is on when it lets go)
	S.release()
	T.check("let go on the same row: a click, searched", (W.browseQueries[1] or {}).searchString, "Linen Cloth")
	S.frames(3)
	T.ok("let go: only the part around the mouse again", (c.insets or {})[1] > 0, table.concat(c.insets or {}, ","))
	T.ok("let go: the button under the mouse again", W.mouseFocus == c)
	-- a double-click opens the item's page (its answer is in)
	S.frames(30)
	S.click()
	S.frames(2)
	S.click()
	T.check("double-click: the page opened by the game", W.ahRowClicks, 1)
	-- resting on the row: nothing flickers
	S.frames(5)
	local hides, hide = 0, c.Hide
	c.Hide = function(...) hides = hides + 1 return hide(...) end
	S.frames(60)
	T.check("the mouse resting on the row for 3 s: the button never goes away", hides, 0)
	c.Hide = hide
	-- another row
	S.at(260, S.y - 18, 3)
	S.click()
	T.check("the next row: its item", X.UI.itemKey, "4306")
	T.check("nothing refused by the game", table.concat(W.blocked, ", "), "")
	T.check("no errors", #W.errors, 0)
end)

T.scene("67 click search: a bag opened by its key under a resting mouse gets the click", function()
	local S = screen()
	local X = S.X
	local bag = S.bag({150, 300, 300, 400})
	bag:Hide()
	S.at(200, S.y, 20)
	local c = X.UI.SearchClickButton()
	T.ok("the button under the resting mouse", W.mouseFocus == c)
	bag:Show()
	S.frames(12)
	T.ok("the bag opened: it is on top now", W.mouseFocus == bag)
	T.ok("the button went away", not c:IsShown())
	S.click()
	T.check("a click: the bag's", bag.clicks, 1)
	T.check("no search", #W.browseQueries, 0)
	bag:Hide()
	S.frames(6)
	T.ok("the bag closed: the button again", W.mouseFocus == c)
	-- the game's separate bags are children of a see-through frame as big as the screen
	local holder = W.newFrame("Frame", nil, W.env.UIParent)
	holder:EnableMouse(false)
	holder.IsMouseOver = function() return true end
	local bag2 = S.bag({150, 300, 300, 400}, holder)
	bag2:Hide()
	S.frames(20)
	bag2:Show()
	S.frames(12)
	T.ok("one of the game's separate bags: on top", W.mouseFocus == bag2)
	bag2:Hide()
	S.frames(6)
	-- a window that opens BEHIND XNAH's: the game is asked once, then the button is back and stays
	local behind = S.bag({150, 300, 300, 400}, nil, true)
	behind:Hide()
	S.frames(20)
	T.ok("the button is there", W.mouseFocus == c)
	local hides, hide = 0, c.Hide
	c.Hide = function(...) hides = hides + 1 return hide(...) end
	behind:Show()
	S.frames(60)
	T.check("a window behind: asked once", hides, 1)
	T.ok("a window behind: the button is back", W.mouseFocus == c)
	-- something behind that comes and goes all the time (an effect that follows the mouse): given up after three times
	hides = 0
	for _ = 1, 8 do
		behind:Hide()
		S.frames(10)
		behind:Show()
		S.frames(20)
	end
	T.check("a window behind that comes and goes: asked twice more, then left alone", hides, 2)
	T.ok("the button is there", W.mouseFocus == c)
	c.Hide = hide
	-- /xnah dc tells how it stands
	local n = #W.chat
	W.env.SlashCmdList.XNAH("dc")
	local text = ""
	for i = n + 1, #W.chat do text = text .. W.plain(W.chat[i]) .. "\n" end
	T.ok("/xnah dc: the part that takes the mouse", has(text, "it takes the mouse: within 12 of the point"), text)
	T.ok("/xnah dc: how often it stepped aside", has(text, "a window that appeared under the mouse: 5 times"), text)
	T.check("no line that could not be read", has(text, "could not read"), false)
	T.check("nothing refused by the game", table.concat(W.blocked, ", "), "")
	T.check("no errors", #W.errors, 0)
end)

T.scene("67 click search: a press on a row brings XNAH's window to the front, never in combat", function()
	local S = screen()
	local X = S.X
	local win = X.UI.Frame()
	local raised = 0
	win.Raise = function() raised = raised + 1 end
	S.at(200, S.y, 3)
	local c = X.UI.SearchClickButton()
	T.ok("the button on top", W.mouseFocus == c)
	T.check("the mouse only over it: not raised", raised, 0)
	S.click()
	T.check("a click: raised", raised, 1)
	S.frames(20)
	-- combat that starts before XNAH hears of it: nothing is changed
	W.enterCombat(true)
	W.mouseDown(c)
	W.advance(0.05)
	W.mouseUp()
	T.check("in combat: not raised", raised, 1)
	T.check("in combat: nothing refused by the game", table.concat(W.blocked, ", "), "")
	W.leaveCombat()
	S.frames(6)
	T.ok("after combat: the button again", W.mouseFocus == c)
	T.check("no errors", #W.errors, 0)
end)

-- [[ docking ]]
local function ahWindow()
	local f = W.ahWindow()
	f.GetTop = function() return 1060 end
	return f
end
T.scene("67 window: dragging the docked window undocks it, the tick box docks it again", function()
	local X = W.start()
	ahWindow()
	W.openAH()
	W.advance(0.5)
	local f = X.UI.Frame()
	T.ok("docked, on by default", X.UI.Docked() and X.S().dockAH == true)
	T.ok("beside the auction house", f.points[1][1] == "TOPLEFT" and f.points[1][2] == W.ahFrame)
	local moving = 0
	f.StartMoving = function() moving = moving + 1 end
	f.GetLeft, f.GetTop = function() return 802 end, function() return 1060 end
	W.step(f.scripts.OnDragStart, f)
	T.check("dragging: it moves", moving, 1)
	T.ok("dragging: undocked", not X.UI.Docked() and X.S().dockAH == false)
	T.check("dragging: said once in chat", #W.said("Dock beside the auction house"), 1)
	f.points = {{"TOPLEFT", W.env.UIParent, "BOTTOMLEFT", 300, 900}} -- (where the game puts it)
	W.step(f.scripts.OnDragStop, f)
	T.check("the spot is remembered", X.S().window and X.S().window[3], 300)
	W.closeAH()
	T.ok("still closes with the auction house that opened it", not f:IsShown())
	W.openAH()
	W.advance(0.5)
	T.ok("next time: opens on that spot, not docked", f:IsShown() and not X.UI.Docked() and f.points[1][2] == W.env.UIParent and f.points[1][4] == 300,
		T.show(f.points[1]))
	-- the tick box in Settings
	X.UI.Open("scan")
	local p = X.UI.tabs.scan.panel
	local box = W.findButton("Dock beside the auction house", p)
	T.ok("a tick box, not ticked", box ~= nil and not box:GetChecked())
	if not box then return end
	box:Click()
	T.ok("ticked: docked again at once", X.UI.Docked() and X.S().dockAH == true and f.points[1][2] == W.ahFrame)
	box:Click()
	T.ok("unticked: stays where it is, on its own spot", not X.UI.Docked() and f.points[1][2] == W.env.UIParent and f.points[1][4] == 802, T.show(f.points[1]))
	T.check("no errors", #W.errors, 0)
end)

T.scene("67 window: no room beside the auction house: undocked, on the screen, movable", function()
	local X = W.start()
	ahWindow()
	W.env.UIParent.w = 1365 -- (UI scale 1.0 on a wide screen; the auction house window ends at 800: 561 left, 660 needed)
	W.openAH()
	W.advance(0.5)
	local f = X.UI.Frame()
	T.ok("opened", f and f:IsShown())
	T.ok("not docked", not X.UI.Docked())
	T.ok("at the right edge of the screen", f.points[1][1] == "RIGHT" and f.points[1][2] == W.env.UIParent, T.show(f.points[1]))
	T.near("small", f:GetScale(), 0.6, 0.001)
	T.check("the setting stays on (another UI scale may have room)", X.S().dockAH, true)
	-- dragged: its spot, and the size it is drawn at
	f.GetLeft, f.GetTop = function() return 500 / 0.6 end, function() return 700 / 0.6 end
	W.step(f.scripts.OnDragStart, f)
	W.step(f.scripts.OnDragStop, f)
	T.check("dragged: the size stays", X.S().uiScale, 0.6)
	T.near("dragged: the spot", X.S().window and X.S().window[3], 500 / 0.6, 0.01)
	W.closeAH()
	W.openAH()
	W.advance(0.3)
	T.ok("next time: that spot and size", f.points[1][1] == "TOPLEFT" and math.abs(f.points[1][4] - 500 / 0.6) < 0.01 and math.abs(f:GetScale() - 0.6) < 0.001,
		T.show(f.points[1]))
	W.closeAH()
	-- room again: docked, as always
	W.env.UIParent.w = 3000
	W.openAH()
	W.advance(0.3)
	T.ok("room again: docked", X.UI.Docked())
	T.check("no errors", #W.errors, 0)
end)

-- [[ the header ]]
T.scene("67 header: the last saved full scan, going on by itself; the countdown also after closing", function()
	local X = W.start()
	local r = X.Realm()
	r.scans[#r.scans + 1] = {t = X.Now() - 6 * 3600, kind = "full", auctions = 5000, items = 300}
	r.scans[#r.scans + 1] = {t = X.Now() - 60, kind = "tracked items", items = 3}
	r.lastFull = X.Now() - 600 -- (an older XNAH after a scan the server refused)
	X.UI.Open()
	local f = X.UI.Frame()
	T.ok("a refused scan does not count", has(W.plain(f.status.text), "Full scan 6h ago, 5,000 auctions, 300 items"), f.status.text)
	X.UI.Open("scan")
	T.ok("Settings: the same", has(W.plain(X.UI.tabs.scan.panel.scanBox.last.text), "Last full scan: 6h ago"), X.UI.tabs.scan.panel.scanBox.last.text)
	X.UI.Open("items")
	r.scans[1].t = X.Now() - 5 * 60
	W.advance(31)
	T.ok("5 minutes", has(W.plain(f.status.text), "Full scan 5m ago"), f.status.text)
	W.advance(600)
	T.ok("ten minutes later, nothing else happened: 15 minutes", has(W.plain(f.status.text), "Full scan 15m ago"), f.status.text)
	-- the countdown after the auction house closed
	local ready = X.Now() + 60
	X.FullScanLeft = function() return math.max(0, ready - X.Now()) end
	W.openAH()
	W.advance(1)
	W.closeAH()
	X.UI.Open()
	W.advance(1)
	local before = label(f.full)
	T.ok("closed: Ready in ...", has(before, "Ready in"), before)
	W.advance(5)
	T.ok("closed: it goes on", has(label(f.full), "Ready in") and label(f.full) ~= before, label(f.full))
	W.advance(60)
	T.check("closed: over", label(f.full), "Full scan")
	-- closed window: no more header work
	f:Hide()
	W.advance(120)
	local text = f.status.text
	r.scans[1].t = X.Now() - 9 * 3600
	W.advance(120)
	T.check("window closed: left alone", f.status.text, text)
	T.check("no errors", #W.errors, 0)
end)

T.scene("67 hovers: switched-off buttons show theirs, the scan buttons say why", function()
	local X = W.start()
	X.UI.Open()
	local f = X.UI.Frame()
	T.ok("off while the auction house is closed", f.full.disabled and f.tracked.disabled)
	for name, b in pairs({["Full scan"] = f.full, ["Scan tracked"] = f.tracked}) do
		W.env.GameTooltip.lines = {}
		W.hover(b)
		T.ok(name .. ": the hover shows and says it", has(tip(), "Open the auction house first."), tip())
		W.unhover(b)
	end
	-- the stand-in does as the game: a switched-off button without that setting gives no hover
	local plain, got = W.newFrame("Button", nil, W.env.UIParent), 0
	plain:SetScript("OnEnter", function() got = got + 1 end)
	plain:Disable()
	W.hover(plain)
	T.check("the stand-in: no hover on other switched-off buttons", got, 0)
	plain:Enable()
	W.hover(plain)
	T.check("the stand-in: switched on: a hover", got, 1)
	W.unhover(plain)
	-- open: what the button does, without the hint
	ahWindow()
	W.openAH()
	W.advance(0.5)
	W.env.GameTooltip.lines = {}
	W.hover(f.full)
	T.ok("open: no hint", has(tip(), "Reads every auction at once") and not has(tip(), "Open the auction house first"), tip())
	T.check("no errors", #W.errors, 0)
end)

T.scene("67 menu: kept on the screen; no Never suggest buying this any more", function()
	local X = W.start()
	history(X, "2589", 50, 40, "Linen Cloth")
	X.db.ignore = {["2589"] = true} -- (saved by an older XNAH)
	X.UI.Open("items")
	X.UI.ItemMenu(X.UI.Frame(), "2589")
	local menu
	for _, m in ipairs(W.frames) do if m.strata == "FULLSCREEN_DIALOG" and m:IsVisible() then menu = m end end
	T.ok("the item menu", menu ~= nil)
	if not menu then return end
	T.ok("kept on the screen", menu.clamped == true)
	local text = W.screen(menu)
	T.ok("with its entries", has(text, "Show it") and has(text, "Track this item"), text)
	T.ok("no suggestions", not has(text, "uggest"), text)
	X.K.CloseMenu()
	X.UI.Open("scan")
	T.ok("Settings: none either", not has(W.screen(X.UI.tabs.scan.panel), "uggested"))
	T.check("no errors", #W.errors, 0)
end)

-- [[ Settings ]]
T.scene("67 settings: delete price data / everything, the new tick boxes, nothing overlaps", function()
	local X = W.start()
	history(X, "2589", 50, 40, "Linen Cloth")
	X.UI.Open("scan")
	local p = X.UI.tabs.scan.panel
	local calls = {}
	X.ForgetPrices = function(rk) calls[#calls + 1] = "prices " .. tostring(rk) return true end
	X.ForgetRealm = function(rk) calls[#calls + 1] = "all " .. tostring(rk) return true end
	local rk = X.realmKey or X.RealmKey()
	T.ok("the old button is gone", W.findButton("Delete this realm's data", p) == nil)
	W.click("Delete price data", p)
	T.check("asks first", #calls, 0)
	T.ok("the question: sales stay", has(W.env.XNAHConfirm.text.text, "sales, purchases, gold history and notes stay"), W.env.XNAHConfirm.text.text)
	W.env.XNAHConfirm.no:Click()
	T.check("No: nothing", #calls, 0)
	W.click("Delete price data", p)
	W.env.XNAHConfirm.yes:Click()
	T.check("Yes: only the prices", table.concat(calls, ","), "prices " .. rk)
	W.click("Delete everything", p)
	local q = W.env.XNAHConfirm.text.text
	for _, part in ipairs({"sales", "purchases", "gold history", "notes"}) do T.ok("the question names: " .. part, has(q, part), q) end
	W.env.XNAHConfirm.text.GetStringHeight = function() return 84 end
	W.click("Delete everything", p)
	T.ok("a long question: the box grows", W.env.XNAHConfirm.h >= 84 + 14 + 34, W.env.XNAHConfirm.h)
	W.env.XNAHConfirm.yes:Click()
	T.check("Yes: everything", calls[2], "all " .. rk)
	-- the price jump question of Buy cheapest now
	local jump = W.findButton("ask again when the price jumps", p)
	T.ok("a tick box, on by default", jump ~= nil and jump:GetChecked())
	if jump then
		jump:Click()
		T.check("off", X.S().buyJump, false)
		jump:Click()
		T.check("on", X.S().buyJump, true)
	end
	-- the places: every button and tick box (with its text, 6 a letter) inside its box and over no other
	local function boxes(parent, w, h)
		local list, bad = {}, {}
		for _, c in ipairs(parent.children) do
			local pt = c.points[1]
			if (c.kind == "Button" or c.kind == "CheckButton") and c.shown and pt and pt[1] == "TOPLEFT" and type(pt[2]) == "number" then
				local cw = c.kind == "CheckButton" and 24 + c.label:GetStringWidth() or c.w
				list[#list + 1] = {name = c.label and c.label.text or W.buttonText(c), x = pt[2], y = -pt[3], w = cw, h = c.h}
			end
		end
		for i, a in ipairs(list) do
			if a.x + a.w > w or a.y + a.h > h then bad[#bad + 1] = a.name .. " outside" end
			for j = i + 1, #list do
				local b = list[j]
				if a.x < b.x + b.w and b.x < a.x + a.w and a.y < b.y + b.h - 1 and b.y < a.y + a.h - 1 then bad[#bad + 1] = a.name .. " / " .. b.name end
			end
		end
		return #list, table.concat(bad, "; ")
	end
	local right = W.findButton("Dock beside the auction house", p).parent
	local n, bad = boxes(right, 570, 600)
	T.ok("the settings box: many controls", n >= 20, n)
	T.check("the settings box: nothing overlaps or sticks out", bad, "")
	n, bad = boxes(p, 1080, 600)
	T.ok("the left side: the three data buttons", n >= 3, n)
	T.check("the left side: nothing overlaps", bad, "")
	T.check("no errors", #W.errors, 0)
end)
