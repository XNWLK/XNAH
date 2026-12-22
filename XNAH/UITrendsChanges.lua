-- Trends view, What changed page (UI.AddTrendsPage, order 4): a short report of what moved on the auction house in a
-- period - since your last visit to this page, the last day or the last 7 days. Three lists across the top: biggest
-- risers, biggest fallers and sold out (listed at the start, none now); under them one wide table, "Your tracked items":
-- every item you track with its price now, its usual price, how far it is from it, its price change in the period
-- picked and over 7 / 30 days, a 7-day line, how many are listed against how many usually are, how many sell a day and
-- your own profit on it. Click a row to see the item (and, while the auction house is open, search it there:
-- SearchClick.lua); right-click for the item menu.
-- The three lists come from X.TrendsChanges (Trends.lua), worked out a little per frame while the page is shown, and
-- follow the item picker above the page and the smart filter. The tracked items are your own choice: always all of
-- them, in your own order (X.WatchOrder) until you sort by a column ("Your order" goes back).
-- "Your last visit" = the last time this page was shown in an earlier session (setting trendsLastVisit); on the very
-- first visit the last day is used.
local ADDON, X = ...
local K, UI = X.K, X.UI

local GREY = "|cff999999"
local GOLD = "|cffffd100"
local NONE = "|cff666666-|r"
local DAY = 86400

X.Default("trendsChangesRange", 1) -- 1 = since your last visit, 2 = 1 day, 3 = 7 days
X.Default("trendsLastVisit", 0)    -- when this page was last shown (server seconds)

local RANGES = {
	{"Since your last visit", 130, "Since your last visit", "What changed since you last looked at this page (in an " ..
		"earlier session). The first time: the last 24 hours."},
	{"1 day", 56, "1 day", "What changed in the last 24 hours."},
	{"7 days", 56, "7 days", "What changed in the last 7 days."},
}
local KINDS = {"visit", "day", "week"}
-- the title of the tracked table's period column for each range
local PERIOD_TITLES = {"Since visit", "Last day", "Last 7 days"}

-- when this page was shown before this session (false: never)
local visitFrom

local function money(v) return UI.MoneyCell(v) end
local function units(v) return v and X.Num(v) or NONE end
-- (with "Shorten names" on, a Wrath / Protection item shows "... of Shadow Wrath": UITrends.lua)
local function itemCol(w) return UI.TrendsItemColumn(w) end
local SHORT_NOTE = " With \"Shorten names\" ticked above, an \"of ... Wrath\" / \"of ... Protection\" item shows only " ..
	"its bonus: hover the row for the full name."
local ITEM_TIP = "The item. Click to see it on the Items view; right-click for its menu." .. SHORT_NOTE

-- the three lists: field of the result, title, help, columns, column tips, first sort {column, descending}, empty text
local LISTS = {
	{"risers", "Rising most", "Items whose price went up at least 10% since the start of the period (market value then and now).",
		{itemCol(161),
		{"Before", 62, "RIGHT", text = function(r) return money(r.price0) end, sort = function(r) return r.price0 end},
		{"Now", 62, "RIGHT", text = function(r) return money(r.price) end, sort = function(r) return r.price end},
		{"Change", 48, "RIGHT", text = function(r) return UI.TrendsPct(r.change, 0) end, sort = function(r) return r.change end}},
		{ITEM_TIP, "Its market value at the start of the period.", "Its market value now.", "How much its price went up."},
		{4, true}, "No price went up 10% or more."},
	{"fallers", "Falling most", "Items whose price went down at least 10% since the start of the period.",
		{itemCol(161),
		{"Before", 62, "RIGHT", text = function(r) return money(r.price0) end, sort = function(r) return r.price0 end},
		{"Now", 62, "RIGHT", text = function(r) return money(r.price) end, sort = function(r) return r.price end},
		{"Change", 48, "RIGHT", text = function(r) return UI.TrendsPct(r.change, 0) end, sort = function(r) return r.change end}},
		{ITEM_TIP, "Its market value at the start of the period.", "Its market value now.", "How much its price went down."},
		{4, false}, "No price went down 10% or more."},
	{"soldOut", "Sold out", "Items that were listed at the start of the period and have none listed now: a chance to " ..
		"sell at your own price.",
		{itemCol(197),
		{"Had", 56, "RIGHT", text = function(r) return units(r.qty0) end, sort = function(r) return r.qty0 end},
		{"Price then", 80, "RIGHT", text = function(r) return money(r.price0) end, sort = function(r) return r.price0 end}},
		{ITEM_TIP, "How many were listed at the start of the period.", "Its market value at the start of the period."},
		{3, true}, "Nothing sold out."},
}

-- [[ your tracked items ]] one row per tracked item, its numbers worked out once per refresh (sorting reads them)
local SPARK_COL = 8
local SPARK_W, SPARK_H = 40, 12
local function sparkOf(key) return X.Spark(key, true) end
local function pctCell(v) return UI.TrendsPct(v, 0) end
local function rateText(v)
	if not v then return NONE end
	if v < 10 then return string.format("%.1f", v) end
	return X.Num(X.Round(v))
end
local TRACKED = {
	UI.TrendsItemColumn(296),
	{"Price now", 84, "RIGHT", text = function(r)
		if r.listed == 0 then return GREY .. "none listed|r" end
		return UI.MoneyCell(r.price, r.stale)
	end, sort = function(r) return r.price end},
	{"Usual", 84, "RIGHT", text = function(r) return money(r.usual) end, sort = function(r) return r.usual end},
	-- (r.vs: how far from the usual price in %, 0 = as usual; shown as everywhere in XNAH: 100% = as usual)
	{"% usual", 60, "RIGHT", text = function(r) return UI.UsualPct(r.vs and r.vs + 100) end, sort = function(r) return r.vs end},
	{"Since visit", 66, "RIGHT", text = function(r) return pctCell(r.period) end, sort = function(r) return r.period end},
	{"7 days", 56, "RIGHT", text = function(r) return pctCell(r.c7) end, sort = function(r) return r.c7 end},
	{"30 days", 56, "RIGHT", text = function(r) return pctCell(r.c30) end, sort = function(r) return r.c30 end},
	-- the line itself is drawn over this cell (drawSpark); "-" when there is no line (fewer than 2 days with a price)
	{"7-day line", 64, "LEFT", text = function(r) return sparkOf(r.key) == false and (GREY .. "   -|r") or "" end,
		sort = function(r) local c = sparkOf(r.key) return c and c.change or nil end},
	{"Listed", 56, "RIGHT", text = function(r)
		if not r.listed then return NONE end
		return r.listed == 0 and (GREY .. "0|r") or X.Num(r.listed)
	end, sort = function(r) return r.listed end},
	{"Usually", 64, "RIGHT", text = function(r) return r.qty7 and X.Num(X.Round(r.qty7)) or NONE end,
		sort = function(r) return r.qty7 end},
	{"Sells a day", 66, "RIGHT", text = function(r) return rateText(r.rate) end, sort = function(r) return r.rate end},
	{"Your profit", 92, "RIGHT", text = function(r) return r.profit and (X.Money(r.profit, true) .. UI.CraftMark(r)) or NONE end,
		sort = function(r) return r.profit end},
}
local TRACKED_TIPS = {
	"The items you track (Items view), in your own order until you sort by a column (\"Your order\" goes back). Click " ..
		"one to see it on the Items view; right-click for its menu." .. SHORT_NOTE,
	"Its market value at the last scan or search (the typical price of the cheapest listings). Grey: the price is old. " ..
		"\"none listed\": none were up for sale then.",
	"Its usual price: the average of the last 30 days (else 7 or 3 days).",
	"The price now against the usual price. " .. UI.USUAL_TIP,
	function()
		return "How much its price moved in the period picked above (" .. (RANGES[X.S().trendsChangesRange] or RANGES[1])[1]:lower() ..
			"): the price now against its price at the start of the period. A dash: no price then."
	end,
	"How much its price moved in the last 7 days (market value now against the day price 7 days ago).",
	"How much its price moved in the last 30 days.",
	"The price over the last 7 days as a small line, one point a day. Green: up 3% or more from the first day to the " ..
		"last. Red: down 3% or more. Grey: about the same. Sorting by it: the biggest move up first.",
	"How many are listed now (at the last scan or search).",
	"How many are usually listed: the average of the last 7 days. Far more listed now than usually = prices may drop; " ..
		"far fewer = a chance to sell.",
	"About how many sell a day (from comparing full scans, or your own sales when they are more). A rough guess.",
	function()
		return "Your profit on this item from your sales and buys (Your gold view): what you sold it for after the cut, " ..
			"minus what you paid and the deposits you lost" .. (X.CraftProfitOn() and ("; crafted items you sell are " ..
			"counted at their crafting cost (from material prices) for the units you did not buy (marked " .. UI.CRAFT_MARK ..
			": hover the row)") or "") .. ". A dash: you never sold it."
	end,
}

-- the numbers of one tracked item; from = the start of the period picked
local function trackedRow(key, i, items, from)
	local it = items[key]
	local r = {key = key, order = i}
	local cur = it and it.cur
	if cur then
		r.listed = cur.qty or 0
		if r.listed > 0 then r.price = cur.mkt or cur.min end
		r.stale = not X.Fresh(it)
	end
	local usual, st = X.Usual(key)
	r.usual = usual
	r.qty7 = st and st.qty7
	if r.price and usual and usual > 0 then r.vs = (r.price / usual - 1) * 100 end
	if r.price and it then
		local before = X.TrendsPointBefore(it, from, from - 8 * DAY)
		local p0 = before and (before[3] or before[2])
		-- (over 4 times off the price then: only when it is a real new price, not one silly listing; X.Stats)
		local real = st and st.since and not X.CrazyPrice(r.price, st.typical)
		if p0 and p0 > 0 and (real or not X.CrazyPrice(r.price, p0)) then r.period = (r.price / p0 - 1) * 100 end
	end
	if X.PriceChange then r.c7, r.c30 = X.PriceChange(key, 7), X.PriceChange(key, 30) end
	r.rate = X.SaleRate and X.SaleRate(key) or nil
	local li = X.LedgerItem and X.Try(X.LedgerItem, key)
	if type(li) == "table" and ((li.sold or 0) > 0 or (li.lost or 0) > 0) then r.profit, r.craft = li.profit, li.craft end
	return r
end
X.TrendsTrackedRow = trackedRow -- (tests)

-- the 7-day line of a row (Sparkline.lua), made once per row (rows are reused while scrolling)
local function drawSpark(rowFrame, key)
	local s = rowFrame.xnahSpark
	if not s then
		s = K.Sparkline(rowFrame, SPARK_W, SPARK_H)
		local cell = rowFrame.cols and rowFrame.cols[SPARK_COL]
		if cell then s:SetPoint("LEFT", cell, "LEFT", 4, 0) else s:SetPoint("RIGHT", rowFrame, "RIGHT", -3, 0) end
		rowFrame.xnahSpark = s
	end
	local c = key and sparkOf(key)
	s:SetData(c or nil)
	s:SetShown(c and true or false)
end

local function onRowClick(r, button, rowFrame)
	if button == "RightButton" then UI.ItemMenu(rowFrame, r.key) else UI.ShowItem(r.key) end
end

local refresh
-- the "Your order" button: lit while the table is in your own order (no column sort)
local function orderButton(page, tbl)
	local own = tbl.sortCol == nil
	page.order:SetLabel(own and (GOLD .. "Your order|r") or (GREY .. "Your order|r"))
	page.order:SetSelected(own)
end

local function buildTracked(page, w, y, h)
	local title = K.Label(page, "Your tracked items", "GameFontNormalSmall")
	title:SetPoint("TOPLEFT", 0, y)
	local hot = CreateFrame("Frame", nil, page)
	hot:SetAllPoints(title)
	hot:EnableMouse(true)
	K.Tooltip(hot, "Your tracked items", "Every item you track (Items view): where its price stands now, how it moved, " ..
		"how much is listed and sells, and your own profit on it. All of them, whatever the item picker above the page " ..
		"and the filters show (they are your own choice). Track an item with the star on its page or its right-click menu.")
	page.trackedNote = K.Label(page, GREY .. "all of them: the item picker and the filters do not apply here|r",
		"GameFontHighlightSmall")
	page.trackedNote:SetPoint("TOPLEFT", 130, y)
	page.trackedNote:SetWidth(460)
	page.trackedNote:SetWordWrap(false)
	page.order = K.Flat(page, 80, 16)
	page.order:SetPoint("TOPRIGHT", page, "TOPLEFT", w - 64, y + 2)
	page.order.label:SetJustifyH("CENTER")
	page.order:SetScript("OnClick", function()
		local tbl = page.tracked
		tbl.sortCol = nil
		if tbl.saveKey then X.S().sorts[tbl.saveKey] = nil end
		refresh(page)
	end)
	K.Tooltip(page.order, "Your order", "The tracked items in your own order (the order of the Items view's list; drag " ..
		"rows there to change it). Click a column title to sort by it instead.")
	page.trackedCount = K.Label(page, "", "GameFontDisableSmall", "RIGHT")
	page.trackedCount:SetPoint("TOPRIGHT", page, "TOPLEFT", w, y)
	page.trackedCount:SetWidth(60)
	for i, c in ipairs(TRACKED) do c.tip = TRACKED_TIPS[i] end -- the hover line of each column title
	local tbl = UI.TrendsNamedTable(K.Table(page, w, h, TRACKED, onRowClick))
	-- the row's hover: the full name of a shortened item, and the crafting cost its profit counts (UILedger.lua)
	tbl.rowTip = function(row)
		local a, b = UI.TrendsFullNameTip(row), UI.CraftRowTip(row)
		if a and b then return a .. "\n" .. b end
		return a or b
	end
	tbl:SetPoint("TOPLEFT", 0, y - 34)
	for _, hdr in ipairs(tbl.headers or {}) do hdr:SetWordWrap(false) end
	-- after each redraw (sorting, scrolling): the 7-day lines; lines that had to wait for the next frame: sorted and
	-- drawn again then
	local base = tbl.Refresh
	function tbl:Refresh()
		base(self)
		for i, rowFrame in ipairs(self.rows) do
			local r = self.items[i + self.offset]
			if r and rowFrame:IsShown() then drawSpark(rowFrame, r.key)
			elseif rowFrame.xnahSpark then rowFrame.xnahSpark:Hide() end
		end
		if page.order then orderButton(page, self) end
		if X.SparkBusy() then X.SparkAgain(self, function() if self:IsVisible() then self:Sort() end end) end
	end
	-- a click also searches the item in the game's auction house (SearchClick.lua, setting listClickSearch)
	if UI.SearchClickAttach then UI.SearchClickAttach(tbl, {name = "What changed: your tracked items"}) end
	page.tracked = tbl
end

local LIST_H = 170 -- the three lists (9 rows each)
local function build(page, w, h)
	page.ranges = UI.TrendsButtons(page, 0, 0, RANGES, function(i) X.S().trendsChangesRange = i refresh(page) end)
	page.since = K.Label(page, "", "GameFontHighlightSmall")
	page.since:SetPoint("TOPLEFT", page.ranges.right + 8, -3)
	page.since:SetWidth(w - page.ranges.right - 8)
	page.since:SetWordWrap(false)
	local gap = 10
	local cw = math.floor((w - 2 * gap) / 3)
	local y = -26
	page.lists = {}
	for i, def in ipairs(LISTS) do
		local x = (i - 1) * (cw + gap)
		local title = K.Label(page, def[2], "GameFontNormalSmall")
		title:SetPoint("TOPLEFT", x, y)
		title:SetWidth(cw - 60)
		title:SetWordWrap(false)
		local hot = CreateFrame("Frame", nil, page)
		hot:SetAllPoints(title)
		hot:EnableMouse(true)
		K.Tooltip(hot, def[2], function() return def[3] .. X.TrendsFilterNote() end)
		local count = K.Label(page, "", "GameFontDisableSmall", "RIGHT")
		count:SetPoint("TOPRIGHT", page, "TOPLEFT", x + cw, y)
		count:SetWidth(60)
		for j, c in ipairs(def[4]) do c.tip = def[5][j] end -- the hover line of each column title
		local tbl = UI.TrendsNamedTable(K.Table(page, cw, LIST_H, def[4], onRowClick))
		tbl:SetPoint("TOPLEFT", x, y - 34)
		-- a click also searches the item in the game's auction house (SearchClick.lua, setting listClickSearch)
		if UI.SearchClickAttach then UI.SearchClickAttach(tbl, {name = "What changed list (" .. tostring(def[2]) .. ")"}) end
		tbl:SortBy(def[6][1], def[6][2])
		page.lists[i] = {tbl = tbl, count = count, def = def}
	end
	local ty = y - 34 - LIST_H - 14
	buildTracked(page, w, ty, h + ty - 34 - 4)
end

local function fillTracked(page, ri, from)
	local items = X.Items()
	local rows = {}
	for i, key in ipairs(X.WatchOrder()) do rows[i] = trackedRow(key, i, items, from) end
	TRACKED[5][1] = PERIOD_TITLES[ri] or PERIOD_TITLES[1]
	page.tracked:SetRows(rows, "Nothing tracked yet. Track an item with the star on its page (Items view) or its " ..
		"right-click menu.")
	page.trackedCount:SetText(#rows > 0 and (X.Num(#rows) .. " items") or "")
end

refresh = function(page)
	local S = X.S()
	local now = X.Now()
	if visitFrom == nil then visitFrom = (S.trendsLastVisit or 0) > 0 and S.trendsLastVisit or false end
	S.trendsLastVisit = now
	local ri = RANGES[S.trendsChangesRange] and S.trendsChangesRange or 1
	page.ranges.Select(ri)
	local from
	if ri == 1 then from = visitFrom or (now - DAY) elseif ri == 2 then from = now - DAY else from = now - 7 * DAY end
	local res, busy, progress = X.TrendsChanges(KINDS[ri], from)
	-- the tracked items need no slow work: shown at once (from the start the lists use, once they have one)
	fillTracked(page, ri, res and res.from or from)
	local noScan = UI.NoFullScan()
	local first = "No full scan yet. Open the auction house and press Full scan at the top of this window."
	if not res then
		for _, l in ipairs(page.lists) do
			l.tbl:SetRows({}, busy and "Working it out ..." or (noScan and first or "No prices yet."))
			l.count:SetText("")
		end
		page.since:SetText(noScan and not busy and (GOLD .. "Do a full scan first. What moved shows here from the second scan on.|r") or
			(GREY .. (progress or "") .. "|r"))
		return busy and "working ..." or nil
	end
	local total = 0
	local picked = X.TrendsPickerOn()
	for _, l in ipairs(page.lists) do
		local rows = res[l.def[1]] or {}
		l.tbl:SetRows(rows, noScan and first or (picked and (l.def[7] .. " (among the items picked above)") or l.def[7]))
		l.count:SetText(#rows > 0 and X.Num(#rows) or "")
		total = total + #rows
	end
	local text = "Since " .. X.Date(res.from, "%b %d %H:%M") .. " (" .. X.Ago(res.from) .. ")"
	if noScan then text = GOLD .. "Do a full scan first. What moved shows here from the second scan on.|r   " .. text end
	if ri == 1 and not visitFrom then text = text .. GREY .. " - your first visit: the last 24 hours|r" end
	text = text .. GREY .. "   " .. X.Num(res.seen) .. " items seen since then|r"
	local shown = X.TrendsOutsideText(res.outside)
	if shown ~= "" then text = text .. "  " .. GOLD .. "(" .. shown .. ")|r" end
	local left = X.TrendsLeftText(res.left, res.leftBy)
	if left ~= "" then text = text .. GREY .. "  (" .. left .. ")|r" end
	if res.tooYoung then text = text .. GREY .. "  (XNAH's prices start later than that)|r" end
	if busy then text = text .. GREY .. "   " .. (progress or "") .. "|r" end
	page.since:SetText(text)
	return X.Num(total) .. " changes"
end

-- (tests) forget the visit time read this session
function UI.TrendsChangesReset() visitFrom = nil end

UI.AddTrendsPage("changes", "What changed", build, refresh, 4,
	"What moved since your last visit, in a day or in 7 days, and where your tracked items stand. Click an item to see it.")
