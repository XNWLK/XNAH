-- The XNAH window: one big window with views (Items, Market, Your gold, Trends; Settings from the gear), chosen
-- with the buttons in its header. It docks beside the game's auction house window when that opens (setting dockAH;
-- dragging it away undocks it), and /xnah, the minimap button or the key binding open it anywhere. Also here: shared pieces for the views (a sortable table, item
-- cells, the right-click item menu, a yes / no question, pages inside a view picked with a row of small buttons).
-- Each view lives in its own file and registers itself with UI.AddTab; this file is loaded before them.
local ADDON, X = ...
local K = X.K
local UI = {tabs = {}, order = {}}
X.UI = UI

-- the content area of every view (views use these fixed sizes; the window only changes size through its scale)
UI.W, UI.H = 1080, 600
local HEAD = 40                       -- the header row
local FW, FH = UI.W + 20, UI.H + HEAD + 10 -- the whole window (1100 x 650)
UI.FW, UI.FH = FW, FH

-- window size: the whole window (text included) is drawn bigger or smaller; drag the corner, or /xnah size 120
X.Default("uiScale", 1)
X.Default("sorts", {}) -- each table's sort column, per view ("market:1" = {column, descending})
X.Default("openWithAH", true) -- the window opens by itself beside the auction house
X.Default("dockAH", true) -- while the auction house is open the window sticks to its right side (off: its own spot)
local MIN_SCALE, MAX_SCALE = 0.6, 1.6
local DOCK_MIN = 0.6 -- docked beside the auction house: never drawn smaller than this

-- a view: build(panel) once, refresh(panel) whenever something changed while it is shown. hidden = true: no button in
-- the header (Settings opens from the gear button)
function UI.AddTab(key, title, build, refresh, order, hidden)
	UI.tabs[key] = {key = key, title = title, build = build, refresh = refresh, n = order or (#UI.order + 1), hidden = hidden}
	UI.order[#UI.order + 1] = key
	table.sort(UI.order, function(a, b) return UI.tabs[a].n < UI.tabs[b].n end)
end

-- [[ memory ]] (after v0.19.0) The big lists worked out for the views - the Market rows, the numbers of every item
-- (X.statsCache), the Trends slow-items numbers, the item groups - are let go FREE_AFTER seconds after the window
-- closed; never while it is shown, the auction house is open, a scan or any sliced job (X.Job) runs: then again
-- FREE_RETRY seconds later. Opening the window again works them out again with the same sliced jobs as the first time.
-- UI.OnFree(fn): fn runs at that moment (each file adds its own). UI.FreeNow() = the same at once (tests).
UI.FREE_AFTER, UI.FREE_RETRY = 240, 30
UI.freed = 0 -- how many times it was done (tests)
local freeers = {}
function UI.OnFree(fn) freeers[#freeers + 1] = fn end
function UI.FreeNow()
	for _, fn in ipairs(freeers) do
		local ok, err = pcall(fn)
		if not ok then X.OnError(err) end
	end
	UI.freed = UI.freed + 1
	pcall(collectgarbage, "step", 1000)
end
local freeToken
local function freeLater(wait)
	local token = {}
	freeToken = token
	X.After(wait, function()
		if freeToken ~= token then return end -- (opened again, or a newer wait)
		local f = UI.Frame and UI.Frame()
		if f and f:IsShown() then freeToken = nil return end
		if X.ahOpen or (X.scan and X.scan.state ~= "idle") or X.JobList() ~= "nothing" then
			freeLater(UI.FREE_RETRY)
			return
		end
		freeToken = nil
		UI.FreeNow()
	end)
end
UI.OnFree(function()
	X.statsCache = setmetatable({}, {__mode = "k"}) -- (weak keys, but the item records live on: it never emptied itself)
	if X.ItemGroupForget then X.ItemGroupForget() end
end)

-- views that were joined into others or renamed: old names still open the right one
-- (the Opportunities view "opps" was taken out after v0.9.0: a saved "opps" opens the first view, Items)
UI.ALIASES = {item = "items", ledger = "gold", wealth = "gold", settings = "scan"}
-- and the part of the new view they open (a setting the view reads when it is shown)
UI.ALIAS_VIEWS = {ledger = {"goldView", "items"}, wealth = {"goldView", "chars"}}

-- the view an old or current name opens
function UI.TabKey(key)
	if key and not UI.tabs[key] and UI.ALIASES[key] then return UI.ALIASES[key] end
	return key
end

local frame
local docked, byAH, ahWasOpen = false, false, false
local function selectTab(key)
	if not UI.tabs[key] and UI.ALIASES[key] then
		local v = UI.ALIAS_VIEWS[key]
		if v then X.S()[v[1]] = v[2] end
		key = UI.ALIASES[key]
	end
	if not UI.tabs[key] then key = UI.order[1] end
	UI.current = key
	for _, k in ipairs(UI.order) do
		local tab = UI.tabs[k]
		local on = k == key
		if tab.button then tab.button:SetSelected(on) end
		if on and not tab.panel then
			tab.panel = CreateFrame("Frame", nil, frame.content)
			tab.panel:SetAllPoints(frame.content)
			UI.building, UI.tableCount = k, 0 -- tables made while building remember their sorting under this view
			local ok, err = pcall(tab.build, tab.panel)
			UI.building = nil
			if not ok then X.OnError(err) end
		end
		if tab.panel then tab.panel:SetShown(on) end
	end
	if frame.gear then frame.gear:SetAlpha(key == "scan" and 1 or 0.75) end
	X.S().tab = key
	UI.Refresh(true)
end
UI.Select = selectTab

-- [[ the header: scan status and the two scan buttons ]]
local function fullScanText()
	local left = X.FullScanLeft()
	if left > 0 then return "Ready in " .. X.Clock(left) end
	return "Full scan"
end
UI.FullScanText = fullScanText
local function itemCount()
	local n = 0
	for _ in pairs(X.Items()) do n = n + 1 end
	return n
end
-- the last full scan that was saved: when (nil: none) and its entry in the list of scans (nil: not noted). A scan the
-- server refused or that was stopped has no entry, so it never counts as one.
function UI.LastFullScan()
	local r = X.Realm()
	for i = #(r.scans or {}), 1, -1 do
		local sc = r.scans[i]
		if sc.kind == "full" then return sc.t or r.lastFull, sc end
	end
	return r.lastFull, nil
end
-- "Full scan 12m ago, 12,345 items" or what the scan is doing now
function UI.ScanStatus()
	local s = X.scan
	if s.state ~= "idle" then
		local text = s.text or "Scanning ..."
		if (s.total or 0) > 0 then text = text .. "  (" .. math.floor(math.min(s.done or 0, s.total) / s.total * 100 + 0.5) .. "%)" end
		return "|cffffd100" .. text .. "|r"
	end
	-- the last full scan's own numbers when it noted them ("213k auctions, 18,550 items": a full scan reads every
	-- auction, many of the same item), else the items XNAH knows
	local when, last = UI.LastFullScan()
	if last and last.auctions and last.items then
		local a = last.auctions
		local at = a >= 100000 and (math.floor(a / 1000 + 0.5) .. "k") or X.Num(a)
		return "|cff999999Full scan " .. X.Ago(when) .. ", " .. at .. " auctions, " .. X.Num(last.items) .. " items|r"
	end
	return "|cff999999Full scan " .. X.Ago(when) .. ", " .. X.Num(itemCount()) .. " items|r"
end
local function updateScanButtons()
	frame.full:SetText(fullScanText())
	frame.full:SetEnabled(X.ahOpen == true and X.FullScanReady())
	frame.tracked:SetEnabled(X.ahOpen == true and X.scan.state == "idle")
	-- the countdown on the Full scan button moves every second (only while there is one to show; also after the
	-- auction house closed)
	frame.ticker:SetShown(X.FullScanLeft() > 0)
end
local function updateHeader()
	if not frame or not frame:IsShown() then return end
	frame.status:SetText(UI.ScanStatus())
	updateScanButtons()
end
UI.UpdateHeader = updateHeader
-- the scan line ("Full scan 12m ago") goes on while the window is shown and nothing else happens
UI.HEADER_EVERY = 30
local headerToken
local function headerLater()
	local token = {}
	headerToken = token
	X.After(UI.HEADER_EVERY, function()
		if headerToken ~= token then return end -- (opened again: a newer wait)
		headerToken = nil
		if not frame or not frame:IsShown() then return end
		updateHeader()
		headerLater()
	end)
end
-- the hovers of the two scan buttons: why they are off now, then what they do
local function scanTip(text, full)
	return function()
		if not X.ahOpen then return "Open the auction house first.\n" .. text end
		if X.scan.state ~= "idle" then return "A scan is running.\n" .. text end
		if full and X.FullScanLeft() > 0 then return "The next one is possible in " .. X.Clock(X.FullScanLeft()) .. ".\n" .. text end
		return text
	end
end

function UI.Refresh(now)
	if not frame or not frame:IsShown() then return end
	local function run()
		updateHeader()
		local tab = UI.tabs[UI.current]
		if tab and tab.panel and tab.refresh then
			local ok, err = pcall(tab.refresh, tab.panel)
			if not ok then X.OnError(err) end
		end
	end
	if now then run() else X.Debounce("ui", 0.2, run) end
end
for _, e in ipairs({"XNAH_PRICES", "XNAH_SCAN", "XNAH_RECIPES", "XNAH_WATCH", "XNAH_AH", "XNAH_ANALYSIS", "XNAH_LEDGER",
	"XNAH_INVENTORY"}) do
	X.On(e, function() UI.Refresh() end)
end
-- the scan status follows every step of a scan (the views wait until the scan is quiet)
X.On("XNAH_SCAN", function() updateHeader() end)

-- [[ docking beside the auction house window ]]
-- the game's auction house window while it is shown
local function ahWindow()
	local f = AuctionHouseFrame
	if type(f) == "table" and f.IsShown and X.Try(f.IsShown, f) then return f end
	return nil
end
-- the scale at which the window fills the room right of the auction house window (nil: not known)
local function roomScale(ah)
	local ui = UIParent
	local ues = X.Try(ui.GetEffectiveScale, ui) or 1
	local aes = X.Try(ah.GetEffectiveScale, ah) or ues
	local screenR, ahR = X.Try(ui.GetRight, ui), X.Try(ah.GetRight, ah)
	if type(screenR) == "number" and type(ahR) == "number" and ues > 0 then
		return (screenR * ues - ahR * aes - 4 * aes) / (FW * ues)
	end
	return nil
end
-- there is room for it beside the auction house, at its smallest (a large UI scale leaves too little)
function UI.DockFits(ah)
	local fitW = roomScale(ah)
	return fitW == nil or fitW >= DOCK_MIN
end
-- the scale at which the window fits right of the auction house window (and below its top): the size you picked, made
-- smaller when there is not room enough, never under DOCK_MIN
function UI.DockScale(ah)
	local want = UI.ClampScale(X.S().uiScale)
	local ui = UIParent
	local ues = X.Try(ui.GetEffectiveScale, ui) or 1
	local aes = X.Try(ah.GetEffectiveScale, ah) or ues
	local screenB, ahT = X.Try(ui.GetBottom, ui) or 0, X.Try(ah.GetTop, ah)
	local fitW = roomScale(ah)
	if fitW and fitW > 0 then want = math.min(want, fitW) end
	if type(ahT) == "number" and ues > 0 then
		local fitH = (ahT * aes - screenB * ues) / (FH * ues)
		if fitH > 0 then want = math.min(want, fitH) end
	end
	return math.max(DOCK_MIN, want)
end
-- beside the auction house window when it is open (setting dockAH, and there is room), else on its own saved spot. No
-- room there and no spot of its own yet: small, at the right edge of the screen, until you move or resize it
function UI.Place()
	if not frame then return end
	local ah = X.S().dockAH ~= false and X.ahOpen and ahWindow() or nil
	local fits = ah and UI.DockFits(ah)
	frame:ClearAllPoints()
	if ah and not fits and not (X.S().window and X.S().window[1]) then
		docked = false
		frame:SetScale(DOCK_MIN)
		frame:SetPoint("RIGHT", UIParent, "RIGHT", -4, 0)
	elseif ah and fits then
		docked = true
		frame:SetScale(UI.DockScale(ah))
		frame:SetPoint("TOPLEFT", ah, "TOPRIGHT", 2, 0)
	else
		docked = false
		frame:SetScale(UI.ClampScale(X.S().uiScale))
		local pos = X.S().window
		if pos and pos[1] then frame:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else frame:SetPoint("CENTER") end
	end
end
function UI.Docked() return docked end
-- the setting dockAH (the tick box in Settings; dragging the docked window switches it off). Off while docked: the window
-- stays where it is, at the size it has there, and that becomes its own spot
function UI.SetDock(on)
	X.S().dockAH = on and true or false
	if not frame then return end
	if on then
		if frame:IsShown() then UI.Place() end
	elseif docked then
		docked = false
		UI.SetScale(frame:GetScale())
	end
end
function UI.OpenedByAH() return byAH end

local build
-- the auction house window came or went (AHPanel.lua and the XNAH_AH message call this): opens the window beside it
-- (setting "Open with the auction house"); a window the auction house opened closes with it, one you opened stays
-- and goes back to its own spot
function UI.AuctionWindow()
	local open = X.ahOpen == true and ahWindow() ~= nil
	local was = ahWasOpen
	ahWasOpen = open
	if open and not was then
		if not frame then build() end
		if X.S().openWithAH and not frame:IsShown() then
			frame:Show()
			byAH = true
			selectTab(UI.current or X.S().tab or "items")
		end
	elseif not open and was and frame and byAH then
		byAH = false
		frame:Hide()
	end
	if frame and frame:IsShown() then UI.Place() end
end
X.On("XNAH_AH", function() UI.AuctionWindow() end)

-- [[ the window ]]
-- a small square button with an icon (the gear)
local function iconButton(parent, icon, size)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(size, size)
	b:SetNormalTexture(icon)
	b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square")
	return b
end

local function buildHeader()
	frame.title = K.Label(frame, "|cffe6b422XNAH|r", "GameFontNormalLarge")
	frame.title:SetPoint("TOPLEFT", 12, -12)
	-- the view buttons
	local x, last = 62, nil
	for _, key in ipairs(UI.order) do
		local tab = UI.tabs[key]
		if not tab.hidden then
			local w = math.max(60, #tab.title * 7 + 20)
			local b = K.Flat(frame, w, 24)
			b:SetPoint("TOPLEFT", x, -9)
			b:SetLabel(tab.title)
			b.label:SetJustifyH("CENTER")
			b:SetScript("OnClick", function() selectTab(key) end)
			tab.button = b
			x = x + w + 3
			last = b
		end
	end
	-- right side: close, gear (Settings), Find, Scan tracked, Full scan
	local close = K.Button(frame, "X", 24, 22, function() frame:Hide() end)
	close:SetPoint("TOPRIGHT", -8, -9)
	K.Tooltip(close, "Close", "Escape closes it too.")
	local gear = iconButton(frame, "Interface\\Icons\\INV_Misc_Gear_01", 22)
	gear:SetPoint("RIGHT", close, "LEFT", -6, 0)
	gear:SetScript("OnClick", function() selectTab("scan") end)
	K.Tooltip(gear, "Settings", "Scans, prices, tooltips and the other settings.")
	frame.gear = gear
	local anchor = gear
	if UI.QuickSearchBox then
		local box = UI.QuickSearchBox(frame)
		box:SetPoint("RIGHT", gear, "LEFT", -10, 0)
		local findLabel = K.Label(frame, "Find", "GameFontNormalSmall", "RIGHT")
		findLabel:SetPoint("RIGHT", box, "LEFT", -8, 0)
		anchor = findLabel
	end
	frame.tracked = K.Button(frame, "Scan tracked", 96, 22, function() X.ScanItems() updateHeader() end)
	frame.tracked:SetPoint("RIGHT", anchor, "LEFT", -10, 0)
	K.Tooltip(frame.tracked, "Scan tracked items", scanTip("Searches every item on your tracked list one by one, any time the " ..
		"auction house is open."))
	frame.full = K.Button(frame, "Full scan", 100, 22, function() X.FullScan() updateHeader() end)
	frame.full:SetPoint("RIGHT", frame.tracked, "LEFT", -4, 0)
	K.Tooltip(frame.full, "Full scan", scanTip("Reads every auction at once (the auction house must be open). The server allows " ..
		"one about every 15 minutes.", true))
	-- the scan line between the view buttons and the scan buttons
	frame.status = K.Label(frame, "", "GameFontHighlightSmall")
	frame.status:SetPoint("LEFT", last or frame.title, "RIGHT", 12, 0)
	frame.status:SetPoint("RIGHT", frame.full, "LEFT", -8, 0)
	frame.status:SetWordWrap(false)
	-- the Full scan countdown, once a second while it runs
	local ticker = CreateFrame("Frame", nil, frame)
	local acc = 0
	ticker:SetScript("OnUpdate", function(_, elapsed)
		acc = acc + elapsed
		if acc >= 1 then
			acc = 0
			updateScanButtons()
		end
	end)
	ticker:Hide()
	frame.ticker = ticker
end

-- the size grip in the bottom right corner: drag = bigger / smaller, right-click = normal size
local function buildGrip()
	local grip = CreateFrame("Button", nil, frame)
	grip:SetSize(16, 16)
	grip:SetPoint("BOTTOMRIGHT", -2, 2)
	grip:SetFrameLevel((frame:GetFrameLevel() or 1) + 20)
	grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
	grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
	grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
	grip:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	grip:SetScript("OnMouseDown", function(self, button)
		if button ~= "LeftButton" then return end
		local s = frame:GetScale()
		local left, top = frame:GetLeft() * s, frame:GetTop() * s
		local cx = GetCursorPosition() / UIParent:GetEffectiveScale()
		local width = frame:GetWidth() * s
		self:SetScript("OnUpdate", function()
			local x = GetCursorPosition() / UIParent:GetEffectiveScale()
			UI.SetScale((width + x - cx) / frame:GetWidth(), left, top)
		end)
	end)
	grip:SetScript("OnMouseUp", function(self) self:SetScript("OnUpdate", nil) end)
	grip:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil) end)
	grip:SetScript("OnClick", function(_, button) if button == "RightButton" then UI.SetScale(1) end end)
	K.Tooltip(grip, "Window size", "Drag to make the window (and its text) bigger or smaller. Right-click: normal size. " ..
		"Also: /xnah size 120. Beside the auction house it is made smaller when the screen has not room enough.")
	frame.grip = grip
end

build = function()
	frame = CreateFrame("Frame", "XNAHFrame", UIParent, "BackdropTemplate")
	frame:SetSize(FW, FH)
	frame:SetPoint("CENTER")
	frame:SetFrameStrata("MEDIUM") -- the layer of the game's own windows (bags, the AH): whichever was clicked last is in front
	frame:SetToplevel(true)
	K.Backdrop(frame, K.colors.bg)
	frame:EnableMouse(true)
	frame:SetMovable(true)
	frame:SetClampedToScreen(true)
	frame:RegisterForDrag("LeftButton")
	-- moved by dragging; docked beside the auction house, dragging it away undocks it (for good: the setting dockAH)
	frame:SetScript("OnDragStart", function(self)
		if docked then
			UI.SetDock(false)
			X.Print("the window stays where you put it now, also at the auction house. To dock it again: Settings, " ..
				"\"Dock beside the auction house\".")
			UI.Refresh()
		end
		self:StartMoving()
	end)
	frame:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		if docked then return end
		-- (drawn smaller than the size picked, as there was no room beside the auction house: that is its size now)
		if math.abs(self:GetScale() - UI.ClampScale(X.S().uiScale)) > 0.005 then UI.SetScale(self:GetScale()) return end
		local p, _, rp, x, y = self:GetPoint()
		X.S().window = {p, rp, x, y}
	end)
	frame:SetScale(UI.ClampScale(X.S().uiScale))
	local pos = X.S().window
	if pos and pos[1] then frame:ClearAllPoints() frame:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) end
	tinsert(UISpecialFrames, "XNAHFrame")
	frame:SetScript("OnHide", function()
		K.CloseMenu()
		byAH, docked = false, false
		freeLater(UI.FREE_AFTER)
	end)
	frame:SetScript("OnShow", function()
		freeToken = nil
		UI.Place()
		UI.Refresh(true)
		headerLater()
	end)
	buildHeader()
	buildGrip()
	frame.content = CreateFrame("Frame", nil, frame)
	frame.content:SetPoint("TOPLEFT", 10, -HEAD)
	frame.content:SetSize(UI.W, UI.H)
	frame:Hide()
end
UI.Frame = function() return frame end

function UI.ClampScale(s)
	s = tonumber(s) or 1
	return math.max(MIN_SCALE, math.min(MAX_SCALE, s))
end
-- sets the window size (1 = normal); the top left corner stays where it is (left / top in the screen's units). Docked
-- beside the auction house, the size is kept for later and the window is fitted again.
function UI.SetScale(s, left, top)
	s = UI.ClampScale(s)
	X.S().uiScale = math.floor(s * 100 + 0.5) / 100
	if not frame then return end
	if docked then UI.Place() return end
	local old = frame:GetScale()
	left = left or (frame:GetLeft() and frame:GetLeft() * old)
	top = top or (frame:GetTop() and frame:GetTop() * old)
	frame:SetScale(X.S().uiScale)
	if left and top then
		frame:ClearAllPoints()
		frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left / X.S().uiScale, top / X.S().uiScale)
		X.S().window = {"TOPLEFT", "BOTTOMLEFT", left / X.S().uiScale, top / X.S().uiScale}
	end
end

-- opening it yourself (not by the auction house): it stays when the auction house closes
local function show()
	if not frame then build() end
	if not frame:IsShown() then
		frame:Show()
		byAH = false
	end
end
function UI.Toggle(tab)
	if frame and frame:IsShown() and (not tab or UI.TabKey(tab) == UI.current) then frame:Hide() return end
	show()
	selectTab(tab or UI.current or X.S().tab or "items")
end
function UI.Open(tab)
	show()
	selectTab(tab or UI.current or X.S().tab or "items")
end
X.Toggle = function() UI.Toggle() end

-- [[ pages inside a view ]] Your gold, Items (the item on the right) and Trends show one of several pages, picked with
-- a row of small buttons. Other files add pages to them at load time (UI.AddGoldPage, UI.AddItemPage, UI.AddTrendsPage
-- call these):
--   set = UI.PageSet()                                       an empty list of pages
--   UI.AddPageTo(set, key, title, build, refresh, order, help) adds (or replaces) one; lowest order first, same order:
--                                                            the one added first. help = a grey line about the page.
--   bar = UI.PageBar(parent, set, opts)  the buttons and one frame per page, each page built at once (build(frame, w, h)).
--     opts = {x, y = the top left of the buttons in parent, px, py, pw, ph = the page area (frames are pw x ph at
--     px, py), name = the view's key, shared = {[pageKey] = true} pages whose tables keep the view's own numbering of
--     remembered sorting ("gold:1", ...; other pages number theirs as "view/page:1"), pick = fn(key) when a button is
--     clicked}. bar.buttons[key], bar.frames[key], bar.right = x just right of the last button.
--   page = UI.ShowPage(bar, key)  shows that page (the first one when the key is unknown) and returns it
--     ({key, title, build, refresh, n, help}); nil when there are none.
function UI.PageSet() return {} end
function UI.AddPageTo(set, key, title, build, refresh, order, help)
	for i, pg in ipairs(set) do
		if pg.key == key then table.remove(set, i) break end
	end
	set.seq = (set.seq or 0) + 1
	set[#set + 1] = {key = key, title = title, build = build, refresh = refresh, n = order or (#set + 1), seq = set.seq, help = help}
	table.sort(set, function(a, b)
		if a.n ~= b.n then return a.n < b.n end
		return a.seq < b.seq
	end)
end
function UI.PageBar(parent, set, opts)
	local bar = {set = set, buttons = {}, frames = {}, right = opts.x or 0}
	local x = opts.x or 0
	local building, count = UI.building, UI.tableCount
	for _, pg in ipairs(set) do
		local key = pg.key
		local w = math.max(92, #(pg.title or "") * 7 + 16)
		local b = K.Flat(parent, w, 20)
		b:SetPoint("TOPLEFT", x, opts.y or 0)
		b:SetLabel(pg.title)
		b.label:SetJustifyH("CENTER")
		b:SetScript("OnClick", function() if opts.pick then opts.pick(key) end end)
		if pg.help then K.Tooltip(b, pg.title, pg.help) end
		bar.buttons[key] = b
		x = x + w + 4
		local f = CreateFrame("Frame", nil, parent)
		f:SetPoint("TOPLEFT", opts.px or 0, opts.py or 0)
		f:SetSize(opts.pw, opts.ph)
		f:Hide()
		bar.frames[key] = f
		-- the tables of the page remember their sorting under their own name (except the view's older pages)
		if opts.name and not (opts.shared and opts.shared[key]) then
			UI.building, UI.tableCount = opts.name .. "/" .. key, 0
		end
		if pg.build then
			local ok, err = pcall(pg.build, f, opts.pw, opts.ph)
			if not ok then X.OnError(err) end
		end
		if opts.name and not (opts.shared and opts.shared[key]) then
			UI.building, UI.tableCount = building, count
		else
			count = UI.tableCount
		end
	end
	bar.right = x
	return bar
end
function UI.ShowPage(bar, key)
	local set = bar.set
	local page
	for _, pg in ipairs(set) do if pg.key == key then page = pg end end
	page = page or set[1]
	for k, b in pairs(bar.buttons) do b:SetSelected(page ~= nil and k == page.key) end
	for k, f in pairs(bar.frames) do f:SetShown(page ~= nil and k == page.key) end
	return page
end
-- runs a page's refresh (errors are reported, never break the view); returns what it returned
function UI.RefreshPage(bar, page, ...)
	if not (page and page.refresh and bar.frames[page.key]) then return nil end
	local ok, res = pcall(page.refresh, bar.frames[page.key], ...)
	if not ok then X.OnError(res) return nil end
	return res
end

-- [[ shared bits for the views ]]
-- shows an item ("2589" or "15210:-19") on the Items view (also an item that is not tracked)
function UI.ShowItem(key)
	if not key then return end
	UI.itemKey = key
	UI.history = UI.history or {}
	if UI.history[#UI.history] ~= key then UI.history[#UI.history + 1] = key end
	UI.Open("items")
end
X.ShowItem = UI.ShowItem
-- an item picked in the game's auction house window: shown when the window is open, else kept for when it opens
function UI.FollowItem(key)
	if not key then return end
	if frame and frame:IsShown() then
		if key ~= UI.itemKey or UI.current ~= "items" then UI.ShowItem(key) end
	else
		UI.itemKey = key
	end
end

-- "[icon] Name" in the item's quality colour; a star in front when tracked
function UI.ItemCell(key, size)
	local star = X.Watched(key) and "|cffffd100*|r " or ""
	return star .. X.ItemIcon(X.KeyID(key), size or 14) .. " " .. X.ItemText(key)
end
-- money cell; dimmed when the price is old
function UI.MoneyCell(copper, stale)
	if copper == nil then return "|cff666666-|r" end
	local text = X.Money(copper, true)
	if stale then text = "|cff777777" .. X.MoneyPlain(copper) .. "|r" end
	return text
end
-- shows the game's tooltip for an item next to a frame (with XNAH's lines)
function UI.ItemTooltip(owner, key)
	local id = X.KeyID(key)
	if not id then return end
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	if X.TooltipOwner then X.TooltipOwner(owner) end -- (Alt pressed or let go: Tooltip.lua runs its hover again)
	local suffix = tostring(key):match(":(%-?%d+)$")
	if GameTooltip.SetHyperlink then
		GameTooltip:SetHyperlink("item:" .. id .. (suffix and ("::::::" .. suffix) or ""))
	end
	GameTooltip:Show()
end
-- double-click on an item in a list when XNAH's secure button is not over it (SearchClick.lua presses the game's own
-- Search button otherwise): searches it in the game's auction house (on its list of items; on an item page the name
-- goes into its search box for Enter; X.ShowOnAuctionHouse in Scan.lua says why). Only while that window is open.
function UI.ShowInAuctionHouse(key)
	if not key then return false end
	local f = AuctionHouseFrame
	if not (X.ahOpen and type(f) == "table" and f.IsShown and X.Try(f.IsShown, f)) then
		X.Print("open the auction house first, then double-click again.")
		return false
	end
	local ok, res = pcall(X.ShowOnAuctionHouse, key)
	if not ok then X.OnError(res) return false end
	return res and true or false
end
-- right-click menu on an item row: show it, track / stop tracking, its ingredients, search on the auction house
function UI.ItemMenu(anchor, key)
	local items = {
		{text = X.ItemText(key), isTitle = true},
		{text = "Show it", func = function() UI.ShowItem(key) end},
		{text = X.Watched(key) and "Stop tracking" or "Track this item", func = function() X.SetWatched(key, not X.Watched(key)) end},
	}
	-- a recipe makes it: its ingredients (the recipe the Crafting page shows) onto the tracked list
	local rid = UI.CraftRecipeOf and UI.CraftRecipeOf(key)
	if rid then items[#items + 1] = {text = "Track ingredients", func = function() X.TrackIngredients(rid) end} end
	if X.ahOpen then
		items[#items + 1] = {text = "Search on the auction house now", func = function()
			-- XNAH's own search of the item only after the answer to the game's list search (the server takes one at a time)
			if X.ShowOnAuctionHouse(key) and X.AfterBrowseAnswer then
				X.AfterBrowseAnswer(function() if X.ahOpen then X.ScanItems({key}, "one item") end end, 3)
			else
				X.ScanItems({key}, "one item")
			end
		end}
	end
	local tbl = UI.menuTable
	if tbl and tbl.ShowAsText then
		items[#items + 1] = {text = "Copy this list as text", func = function() tbl:ShowAsText() end}
	end
	K.Menu(anchor, items)
end

-- [[ sortable table ]] K.Table(parent, w, h, columns, onClick, onDoubleClick, doubleClickTip)
-- columns = {{title, width, justify, text = function(row) -> string, sort = function(row) -> number or string,
-- tip = "what this column means" (or a function giving that text): shown when the mouse is on the column title}, ...}
-- (tbl.headerButtons[i] = the button over the title of column i)
-- tbl:SetRows(rows, emptyText); clicking a header sorts by it (again: the other way); clicking a row: onClick(row, button,
-- rowFrame). Rows with row.key get the item tooltip on hover. Optional: a left double-click on a row runs
-- onDoubleClick(row, rowFrame) (the game runs the row's click for the first press, the double-click for the second),
-- and doubleClickTip is a grey line added to the row's item tooltip. Tables without them are unchanged.
-- tbl.onRowEnter(rowFrame), when set: runs after the row's hover (the tracked list lays its secure button over it).
-- tbl.rowTip(row), when set: a line added to the row's item tooltip (text or nil). A column's `copy = function(row)`
-- gives its text for "Copy this list as text" instead of `text`.
function K.Table(parent, w, h, columns, onClick, onDoubleClick, doubleClickTip)
	local cols = {}
	for i, c in ipairs(columns) do cols[i] = {c[1], c[2], c[3]} end
	local tbl
	local list = K.List(parent, w, h, 18, function(rowFrame, row)
		local texts = {}
		for i, c in ipairs(columns) do
			local ok, t = pcall(c.text, row)
			texts[i] = ok and t or "?"
		end
		rowFrame:SetCols(unpack(texts))
		rowFrame:SetScript("OnClick", function(self, button)
			-- a right-click menu opened from here offers "copy this list"
			UI.menuTable = tbl
			if onClick then
				local ok, err = pcall(onClick, row, button, self)
				if not ok then X.OnError(err) end
			end
			UI.menuTable = nil
		end)
		if tbl.onDoubleClick then
			rowFrame:SetScript("OnDoubleClick", function(self, button)
				if button ~= "LeftButton" then return end
				local ok, err = pcall(tbl.onDoubleClick, row, self)
				if not ok then X.OnError(err) end
			end)
		end
		if row.key then
			rowFrame:SetScript("OnEnter", function(self)
				UI.ItemTooltip(self, row.key)
				if tbl.rowTip then -- (a line of the list's own about this row, e.g. the full name of a shortened one)
					local ok, t = pcall(tbl.rowTip, row)
					if ok and t and X.KeyID(row.key) then
						GameTooltip:AddLine(t, 1, 1, 1, true)
						GameTooltip:Show()
					end
				end
				local dct = tbl.doubleClickTip -- (text, or a function that gives it: it may follow a setting)
				if type(dct) == "function" then
					local ok, t = pcall(dct)
					dct = ok and t or nil
				end
				if dct and X.KeyID(row.key) then -- (the item tooltip was shown)
					GameTooltip:AddLine(dct, 0.6, 0.6, 0.6, true)
					GameTooltip:Show()
				end
				if tbl.onRowEnter then tbl.onRowEnter(self) end -- (the tracked list: SearchClick.lua)
			end)
			rowFrame:SetScript("OnLeave", function() GameTooltip:Hide() end)
		else
			rowFrame:SetScript("OnEnter", nil)
			rowFrame:SetScript("OnLeave", nil)
		end
	end, cols)
	tbl = list
	tbl.columns = columns
	tbl.onDoubleClick, tbl.doubleClickTip = onDoubleClick, doubleClickTip
	tbl.sortCol, tbl.sortDesc = nil, true
	-- the sorting you pick is remembered per view (tables made while a view is built: "market:1", "market:2", ...)
	if UI.building then
		UI.tableCount = (UI.tableCount or 0) + 1
		tbl.saveKey = UI.building .. ":" .. UI.tableCount
		local saved = X.S().sorts[tbl.saveKey]
		if saved and columns[saved[1]] and columns[saved[1]].sort then
			tbl.sortCol, tbl.sortDesc, tbl.savedSort = saved[1], saved[2] and true or false, true
		end
	end
	-- headers become buttons: click = sort, right-click = copy this list; a column with a tip shows it on hover
	tbl.headerButtons = {}
	for i, hdr in ipairs(list.headers or {}) do
		local c = columns[i]
		local b = CreateFrame("Button", nil, list)
		b:SetAllPoints(hdr)
		b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		tbl.headerButtons[i] = b
		if c.tip then
			b:SetScript("OnEnter", function(self)
				local tip = c.tip
				if type(tip) == "function" then
					local ok, t = pcall(tip)
					tip = ok and t or nil
				end
				GameTooltip:SetOwner(self, "ANCHOR_TOP")
				GameTooltip:AddLine(c[1] or "")
				if tip and tip ~= "" then GameTooltip:AddLine(tip, 1, 1, 1, true) end
				if c.sort then GameTooltip:AddLine("Click to sort by it (again: the other way).", 0.6, 0.6, 0.6, true) end
				GameTooltip:Show()
			end)
			b:SetScript("OnLeave", function() GameTooltip:Hide() end)
		end
		b:SetScript("OnClick", function(self, button)
			if button == "RightButton" then
				K.Menu(self, {{text = "This list", isTitle = true}, {text = "Copy this list as text", func = function() tbl:ShowAsText() end}})
				return
			end
			if not c.sort then return end
			if tbl.sortCol == i then tbl.sortDesc = not tbl.sortDesc else tbl.sortCol, tbl.sortDesc = i, c.desc ~= false end
			if tbl.saveKey then X.S().sorts[tbl.saveKey] = {tbl.sortCol, tbl.sortDesc} end
			tbl:Sort()
		end)
	end
	-- the list as plain text, one row a line, columns split by tabs (pastes into a spreadsheet)
	local function plain(t)
		t = tostring(t or "")
		t = t:gsub("|T.-|t", ""):gsub("|H.-|h(.-)|h", "%1"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
		return X.Trim(t)
	end
	function tbl:AsText(maxRows)
		maxRows = maxRows or 2000
		local lines, head = {}, {}
		for i, c in ipairs(self.columns) do head[i] = c[1] end
		lines[1] = table.concat(head, "\t")
		for r = 1, math.min(#self.items, maxRows) do
			local row, cells = self.items[r], {}
			for i, c in ipairs(self.columns) do
				local ok, v = pcall(c.copy or c.text, row) -- (c.copy: another text for the copy, e.g. the full name)
				cells[i] = plain(ok and v or "")
			end
			lines[#lines + 1] = table.concat(cells, "\t")
		end
		if #self.items > maxRows then lines[#lines + 1] = "(first " .. maxRows .. " of " .. #self.items .. " rows)" end
		return table.concat(lines, "\n"), math.min(#self.items, maxRows)
	end
	function tbl:ShowAsText()
		local text, n = self:AsText()
		K.ShowText("This list (" .. n .. " rows, columns split by tabs)", text)
	end
	function tbl:Sort()
		local c = self.sortCol and self.columns[self.sortCol]
		for i, hdr in ipairs(self.headers or {}) do
			local mark = (i == self.sortCol) and (self.sortDesc and " v" or " ^") or ""
			hdr:SetText("|cff999999" .. self.columns[i][1] .. mark .. "|r")
		end
		if c and c.sort then
			local desc = self.sortDesc
			local vals = {}
			for _, row in ipairs(self.items) do
				local ok, v = pcall(c.sort, row)
				vals[row] = ok and v or nil
			end
			table.sort(self.items, function(a, b)
				local va, vb = vals[a], vals[b]
				if va == nil and vb == nil then return false end
				if va == nil then return false end
				if vb == nil then return true end
				if type(va) ~= type(vb) then va, vb = tostring(va), tostring(vb) end
				if desc then return va > vb end
				return va < vb
			end)
		end
		self:Refresh()
	end
	function tbl:SetRows(rows, emptyText)
		self.items = rows or {}
		self.empty:SetText(emptyText or "")
		self:Sort()
	end
	-- sort by column i at the start
	function tbl:SortBy(i, desc)
		if self.savedSort then return end -- the sorting you picked last time wins
		self.sortCol, self.sortDesc = i, desc ~= false
	end
	return tbl
end

-- a yes / no question
local confirm
function X.Confirm(text, onYes)
	if not confirm then
		confirm = K.Panel(UIParent, 380, 96, K.colors.bg)
		confirm:SetFrameStrata("DIALOG")
		confirm:SetPoint("CENTER", 0, 140)
		confirm:EnableMouse(true)
		confirm.text = K.Label(confirm, "", "GameFontHighlight", "CENTER")
		confirm.text:SetPoint("TOP", 0, -14)
		confirm.text:SetWidth(350)
		confirm.yes = K.Button(confirm, "Yes", 90, 22)
		confirm.yes:SetPoint("BOTTOMRIGHT", confirm, "BOTTOM", -6, 12)
		confirm.no = K.Button(confirm, "No", 90, 22, function() confirm:Hide() end)
		confirm.no:SetPoint("BOTTOMLEFT", confirm, "BOTTOM", 6, 12)
		tinsert(UISpecialFrames, "XNAHConfirm")
		_G.XNAHConfirm = confirm
	end
	confirm.text:SetText(text)
	confirm:SetHeight(math.max(96, (confirm.text:GetStringHeight() or 0) + 62)) -- (a long question: a higher box)
	confirm.yes:SetScript("OnClick", function() confirm:Hide() onYes() end)
	confirm:Show()
end
