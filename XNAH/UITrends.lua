-- Trends (a view of the XNAH window): pages about the whole auction house over time, picked with a row of small buttons
-- at the top (the same buttons as the pages of Your gold). This file is only the frame around them: the pages come
-- from other files, each adding itself when it loads with
--   UI.AddTrendsPage(key, title, build(page, w, h), refresh(page), order, help)
-- page = a frame of the area under the buttons, w x h = 1080 x 528 (UI.W x UI.H - 72). build(page, w, h) runs once when
-- the view is first opened; refresh(page) runs whenever the view refreshes while the page is shown (picked, new prices,
-- a scan ...) and may return a short text for the top right ("1,234 items"). Lowest order first. help = the grey line
-- next to the buttons. With no page added the view says "Nothing here yet".
-- Under the page buttons: the item picker, one bar for every page that works per item (Market index, Item groups,
-- What changed): a category of the game (item class, or class and type) and a required level range, with a tick box
-- for items that have no level. Its rule is in Trends.lua (X.TrendsPicker / X.TrendsSkip); a change throws away what
-- the pages worked out (X.TrendsSetPicker). In the same row two tick boxes (after v0.17.0, Xn): "Filter out trash
-- greens" (green gear but Wrath / Protection left out, setting trendsTrashGreens: the pages redo) and "Shorten names"
-- (Wrath / Protection items shown as "... of Shadow Wrath" in the lists, setting trendsShortNames; UI.TrendsItemColumn /
-- UI.TrendsItemCell / UI.TrendsNamedTable below). A second row (after v0.18.0, Xn): "Filter out slow items: under [10]
-- gold traded a day" (settings trendsSlow / trendsSlowGold, rule X.TrendsTrade / X.TrendsSlow in Trends.lua: the pages
-- redo) and the note of what the pages show (UI.TrendsNoteText: the picker and every filter part that is on; its hover
-- says it all). The Auction house size page counts whole full scans: there the bar only says that the picker does not
-- apply.
-- Read-only, like every view (no buttons that buy, post or cancel).
local ADDON, X = ...
local K, UI = X.K, X.UI

local GREY = "|cff999999"
local GOLD = "|cffffd100"
local TOP = 72       -- the pages start here (under the page buttons and the two rows of the item picker)
local BAR_Y = -25    -- the item picker's row
local ROW2_Y = -48   -- its second row: "Filter out slow items" and the note of what the pages show
local MENU_ROWS = 26 -- rows K.Menu shows at once (more: the mouse wheel)
-- pages the item picker does not apply to: the words shown in its place
local NOT_PICKED = {size = "This page counts whole full scans (they are not split per item): the item picker does not " ..
	"apply here."}

local PAGES = UI.PageSet()
function UI.AddTrendsPage(key, title, build, refresh, order, help)
	UI.AddPageTo(PAGES, key, title, build, refresh, order, help)
end
UI.TRENDS_PAGES = PAGES

-- the page shown last is kept in the setting trendsPage (its key; none at first)

-- [[ item rows of the Trends lists ]] (What changed's lists and tracked items, the Item groups movers) - with "Shorten
-- names" on, a Wrath / Protection item shows only its bonus ("... of Shadow Wrath", X.TrendsItemName); the full name is
-- on the row's hover (UI.TrendsFullNameTip, set as the table's rowTip) and in "Copy this list as text".
function UI.TrendsItemCell(key)
	local shown, _, _, q = X.TrendsItemName(key)
	local star = X.Watched(key) and (GOLD .. "*|r ") or ""
	return star .. X.ItemIcon(X.KeyID(key), 14) .. " |cff" .. (X.QUALITY_HEX[q or 1] or "ffffff") .. shown .. "|r"
end
function UI.TrendsItemColumn(w)
	return {"Item", w, "LEFT", text = function(r) return UI.TrendsItemCell(r.key) end,
		sort = function(r) return X.TrendsItemSort(r.key) end, desc = false,
		copy = function(r) return (X.ItemName(r.key)) end}
end
-- the row hover's extra line: the full name of a shortened item, unless the game's tooltip already shows it whole
function UI.TrendsFullNameTip(row)
	local _, full, cut, q = X.TrendsItemName(row.key)
	if not cut then return nil end
	local inTip = GameTooltip.GetItem and X.Plain((X.Try(GameTooltip.GetItem, GameTooltip)))
	if inTip == full then return nil end
	return "Full name: |cff" .. (X.QUALITY_HEX[q or 1] or "ffffff") .. full .. "|r"
end
-- a Trends list's table: the full name on its rows' hover
function UI.TrendsNamedTable(tbl)
	tbl.rowTip = UI.TrendsFullNameTip
	return tbl
end

-- [[ the item picker ]]
local function levelText(v) v = tonumber(v) or 0 return v > 0 and tostring(v) or "" end

local pickerRefresh
-- the category menu: "All categories", every class (with how many items), the subclasses of the class picked under it.
-- Picking a class shows its subclasses at once (the menu opens again). When that is too long for one menu, only the
-- class and its subclasses are listed, with a line back to every category.
local function catMenu(p, anchor, collapsed)
	local P = X.TrendsPicker()
	local cur = P.cat or ""
	local open = (not collapsed) and P.c and tostring(P.c) or nil
	local function pick(cat, label)
		X.TrendsSetPicker({cat = cat, label = label})
		pickerRefresh(p)
	end
	local all = {text = "All categories", checked = cur == "", func = function() pick("", "") end}
	local entries = {all}
	local focus
	for _, e in ipairs(X.TrendsCategories()) do
		local expanded = open == e.cat and #e.subs > 0
		local more = (#e.subs > 0 and not expanded) and (GREY .. "  >|r") or ""
		local line = {text = e.name .. GREY .. "  (" .. X.Num(e.n) .. ")|r" .. more, checked = cur == e.cat, func = function()
			pick(e.cat, e.name)
			if #e.subs > 0 then catMenu(p, anchor) end -- (its subclasses at once)
		end}
		entries[#entries + 1] = line
		if expanded then
			focus = {line}
			for _, s in ipairs(e.subs) do
				local sub = {text = "      " .. s.name .. GREY .. "  (" .. X.Num(s.n) .. ")|r", checked = cur == s.cat,
					func = function() pick(s.cat, e.name .. ": " .. s.name) end}
				entries[#entries + 1] = sub
				focus[#focus + 1] = sub
			end
		end
	end
	if focus and #entries > MENU_ROWS then
		entries = {all, {text = GREY .. "< every category|r", func = function() catMenu(p, anchor, true) end}}
		for _, e in ipairs(focus) do entries[#entries + 1] = e end
	end
	if #entries == 1 then entries[2] = {text = "No items known yet", disabled = true} end
	K.Menu(anchor, entries)
end

local function applyLevels(p)
	local b = p.picker
	X.TrendsSetPicker({from = tonumber(b.from:GetText() or "") or 0, to = tonumber(b.to:GetText() or "") or 0})
	pickerRefresh(p)
end

local CAT_TIP = "Show only one kind of item on the Market index, Item groups and What changed pages: an item class of " ..
	"the game (Armor, Weapons, Trade Goods, Consumables, Recipes ...) or one type of it (Cloth armour, Herbs, Potions " ..
	"...). The same groups as the Item groups page; the number is how many items XNAH knows of each. Picking a class " ..
	"shows its types right away. Your tracked items on What changed are always all shown."
local LEVEL_TIP = "Show only items whose required level (the level you need to use the item - the same number the " ..
	"auction house's own level filter uses, not the item level) is in this range. Leave a box empty for an open end: " ..
	"40 and an empty second box = level 40 and up. Items without a required level (cloth, herbs, ore, most reagents " ..
	"and recipes) follow the tick box next to it. Press Enter or click elsewhere to use the numbers."
local NOLEVEL_TIP = "With a level range: keep items that need no level (cloth, herbs, ore, most reagents and recipes), " ..
	"so a range like 50-60 still shows them. Untick it to see only items you need a level for (gear, potions ...). " ..
	"Without a level range it changes nothing."
local GREENS_TIP = "Ticked (the default): green weapons and armour are left out of the Market index, Item groups and " ..
	"What changed - except green \"of ... Wrath\" and \"of ... Protection\" items (of Shadow Wrath, of Fire Protection " ..
	"...), which stay in.\nUnticked: every green item counts again (plain green gear, and gear with any other bonus " ..
	"like of the Bear).\nGreen trade goods, recipes and the like always stay in. Your tracked items on What changed are " ..
	"always all shown. Grey items and white gear: setting in Settings."
local SHORT_TIP = "Ticked (the default): in the Trends lists an \"of ... Wrath\" or \"of ... Protection\" item shows " ..
	"only its bonus - \"... of Shadow Wrath\" instead of the whole name (the icon in front shows which item it is). Hover " ..
	"a row for the full name. Items without such a bonus keep their whole name (Elixir of the Owl, gear whose own name " ..
	"ends that way). Sorting by the Item column then goes by what is shown, so the items of one bonus stand together." ..
	"\nUnticked: full names."

local SLOW_TIP = "Ticked (the default): items that hardly trade are left out of the Market index, Item groups and What " ..
	"changed - junk nobody buys, or a pricey item that sits there.\n" ..
	"Gold traded a day = the item's usual price x how many sell a day. How many sell a day comes from your full scans: " ..
	"when two full scans of one session are under 4 hours apart, XNAH sees which auctions were bought; otherwise it counts " ..
	"the units that went away from one full scan to the next over the last 7 days (sold, but also run out or taken " ..
	"down - so it counts on the high side). Your own sales count too.\n" ..
	"An item is left out only when XNAH is sure: even one more sale than it saw would keep it under the limit. Items " ..
	"without enough to go on stay in (new items, items seen in too few full scans - a day of them is needed - or with no " ..
	"usual price yet).\nType the limit in the box (whole gold) and press Enter. Your tracked items on What changed are " ..
	"always all shown."
local NOTE_X = 350 -- the note of the second row starts here (right-aligned up to the right edge)
-- the note: what the pages show ("Showing only: Armor: Cloth - left out: grey items and white gear, trash greens, items
-- under 10g traded a day"), or "Showing every item" when nothing filters
function UI.TrendsNoteText()
	local picked, left = X.TrendsShowing()
	local parts = {}
	if picked ~= "" then parts[1] = GOLD .. "Showing only:|r " .. picked end
	if #left > 0 then parts[#parts + 1] = GREY .. (picked ~= "" and "left out: " or "Left out: ") .. table.concat(left, ", ") .. "|r" end
	if #parts == 0 then return GREY .. "Showing every item|r" end
	return table.concat(parts, GREY .. "  -  |r")
end

local function buildPicker(p)
	local b = {}
	p.picker = b
	b.label = K.Label(p, "Items:", "GameFontNormalSmall")
	b.label:SetPoint("TOPLEFT", 0, BAR_Y - 4)
	b.cat = K.Flat(p, 160, 20)
	b.cat:SetPoint("TOPLEFT", 42, BAR_Y)
	b.cat:SetScript("OnClick", function(self) catMenu(p, self) end)
	K.Tooltip(b.cat, "Category", CAT_TIP)
	b.lvlLabel = K.Label(p, "Required level", "GameFontNormalSmall")
	b.lvlLabel:SetPoint("TOPLEFT", 212, BAR_Y - 4)
	local function box(x)
		local e = K.Edit(p, 30, function() applyLevels(p) end)
		e:SetPoint("TOPLEFT", x, BAR_Y)
		if e.SetNumeric then e:SetNumeric(true) end
		e:SetMaxLetters(2)
		e:SetScript("OnEditFocusLost", function() applyLevels(p) end)
		e:SetScript("OnTextChanged", function(_, user)
			if user then X.Debounce("trends picker level", 1.5, function() applyLevels(p) end) end
		end)
		K.Tooltip(e, "Required level", LEVEL_TIP)
		return e
	end
	b.from = box(300)
	b.dash = K.Label(p, "to", "GameFontHighlightSmall")
	b.dash:SetPoint("TOPLEFT", 334, BAR_Y - 4)
	b.to = box(350)
	b.noLevel = K.Check(p, "Include items with no level", function(on)
		X.TrendsSetPicker({noLevel = on})
		pickerRefresh(p)
	end)
	b.noLevel:SetPoint("TOPLEFT", 388, BAR_Y + 1)
	K.Tooltip(b.noLevel, "Include items with no level", NOLEVEL_TIP)
	-- the two tick boxes of the lists (after v0.17.0, Xn): trash greens (the pages redo) and shorter names
	b.greens = K.Check(p, "Filter out trash greens", function(on)
		X.TrendsSetTrashGreens(on)
		pickerRefresh(p)
	end)
	b.greens:SetPoint("TOPLEFT", 628, BAR_Y + 1)
	K.Tooltip(b.greens, "Filter out trash greens", GREENS_TIP)
	b.short = K.Check(p, "Shorten names", function(on)
		X.TrendsSetShortNames(on)
		pickerRefresh(p)
	end)
	b.short:SetPoint("TOPLEFT", 798, BAR_Y + 1)
	K.Tooltip(b.short, "Shorten names", SHORT_TIP)
	b.clear = K.Flat(p, 46, 20)
	b.clear:SetPoint("TOPLEFT", 574, BAR_Y)
	b.clear:SetLabel("Clear")
	b.clear.label:SetJustifyH("CENTER")
	b.clear:SetScript("OnClick", function()
		X.TrendsSetPicker({cat = "", label = "", from = 0, to = 0, noLevel = true})
		pickerRefresh(p)
	end)
	K.Tooltip(b.clear, "Clear", "Back to every item (all categories, every level).")
	-- the second row (after v0.18.0, Xn): "Filter out slow items: under [10] gold traded a day" and the note of what the
	-- pages show (the filter parts that are on and the picker)
	b.slow = K.Check(p, "Filter out slow items: under", function(on)
		X.TrendsSetSlow(on)
		pickerRefresh(p)
	end)
	b.slow:SetPoint("TOPLEFT", 0, ROW2_Y + 1)
	K.Tooltip(b.slow, "Filter out slow items", SLOW_TIP)
	local function applySlow()
		local v = tonumber(b.slowGold:GetText() or "")
		if v and v >= 1 then X.TrendsSetSlowGold(v) end
		pickerRefresh(p)
	end
	b.slowGold = K.Edit(p, 40, applySlow)
	b.slowGold:SetPoint("LEFT", b.slow.label, "RIGHT", 8, 0)
	if b.slowGold.SetNumeric then b.slowGold:SetNumeric(true) end
	b.slowGold:SetMaxLetters(#tostring(X.TrendsSlowMax))
	b.slowGold:SetScript("OnEditFocusLost", applySlow)
	b.slowGold:SetScript("OnTextChanged", function(_, user)
		if user then X.Debounce("trends slow gold", 1.5, applySlow) end
	end)
	K.Tooltip(b.slowGold, "Filter out slow items", SLOW_TIP)
	b.slowAfter = K.Label(p, "gold traded a day", "GameFontHighlightSmall")
	b.slowAfter:SetPoint("LEFT", b.slowGold, "RIGHT", 4, 0)
	b.note = K.Label(p, "", "GameFontDisableSmall", "RIGHT")
	b.note:SetPoint("TOPRIGHT", 0, ROW2_Y - 4)
	b.note:SetWidth(UI.W - NOTE_X)
	b.note:SetWordWrap(false)
	-- (the note may be cut: its hover says it all)
	b.noteHot = CreateFrame("Frame", nil, p)
	b.noteHot:SetAllPoints(b.note)
	b.noteHot:EnableMouse(true)
	K.Tooltip(b.noteHot, "What the pages show", function()
		local text = X.TrendsFilterNote("\n")
		if text == "" then return "Every item: no filter is on and the item picker picks nothing." end
		return text:sub(2) .. "\nYour tracked items on What changed are always all shown."
	end)
	b.off = K.Label(p, "", "GameFontDisableSmall")
	b.off:SetPoint("TOPLEFT", 0, BAR_Y - 4)
	b.off:SetWidth(UI.W)
	b.off:SetWordWrap(false)
	b.controls = {b.label, b.cat, b.lvlLabel, b.from, b.dash, b.to, b.noLevel, b.clear, b.greens, b.short, b.slow, b.slowGold,
		b.slowAfter, b.note, b.noteHot}
end

-- shows the picker as the settings say (pageKey: the page shown; some pages do not use the picker)
pickerRefresh = function(p, pageKey)
	local b = p.picker
	if not b then return end
	pageKey = pageKey or p.pageKey
	p.pageKey = pageKey
	local off = pageKey and NOT_PICKED[pageKey]
	for _, c in ipairs(b.controls) do c:SetShown(not off) end
	b.off:SetShown(off and true or false)
	if off then b.off:SetText(GREY .. off .. "|r") return end
	local P = X.TrendsPicker()
	b.cat:SetLabel((P.cat and GOLD or "") .. X.TrendsCatName(P.cat) .. (P.cat and "|r" or "") .. GREY .. "  v|r")
	b.cat:SetSelected(P.cat ~= nil)
	-- (not while the box is being typed in)
	if not b.from:HasFocus() then b.from:SetText(levelText(P.from)) end
	if not b.to:HasFocus() then b.to:SetText(levelText(P.to)) end
	b.noLevel:SetChecked(P.noLevel)
	b.noLevel:SetEnabled(P.lvl)
	b.noLevel.label:SetText((P.lvl and "" or GREY) .. "Include items with no level" .. (P.lvl and "" or "|r"))
	b.clear:SetShown(P.on)
	b.greens:SetChecked(X.S().trendsTrashGreens ~= false)
	b.short:SetChecked(X.TrendsShortOn())
	local slowOn = X.S().trendsSlow ~= false
	b.slow:SetChecked(slowOn)
	if not b.slowGold:HasFocus() then b.slowGold:SetText(tostring(X.TrendsSlowGold())) end
	b.slowAfter:SetText((slowOn and "" or GREY) .. "gold traded a day" .. (slowOn and "" or "|r"))
	b.note:SetText(UI.TrendsNoteText())
end
UI.TrendsPickerRefresh = pickerRefresh

local function refresh(p)
	if #PAGES == 0 then
		p.none:Show()
		p.help:SetText("")
		p.count:SetText("")
		return
	end
	p.none:Hide()
	local page = UI.ShowPage(p.bar, X.S().trendsPage)
	if page then X.S().trendsPage = page.key end
	p.help:SetText(page and page.help and (GREY .. page.help .. "|r") or "")
	pickerRefresh(p, page and page.key)
	local text = UI.RefreshPage(p.bar, page)
	p.count:SetText(type(text) == "string" and text or "")
end

local function build(p)
	local W, H = UI.W, UI.H
	p.bar = UI.PageBar(p, PAGES, {x = 0, y = 0, px = 0, py = -TOP, pw = W, ph = H - TOP, name = "trends",
		pick = function(key) X.S().trendsPage = key refresh(p) end})
	p.pages, p.pageButtons = p.bar.frames, p.bar.buttons
	local x = p.bar.right
	p.help = K.Label(p, "", "GameFontDisableSmall")
	p.help:SetPoint("TOPLEFT", x + 6, -4)
	p.help:SetWidth(math.max(40, W - x - 6 - 130))
	p.help:SetWordWrap(false)
	p.count = K.Label(p, "", "GameFontDisableSmall", "RIGHT")
	p.count:SetPoint("TOPRIGHT", 0, -4)
	p.count:SetWidth(124)
	p.count:SetWordWrap(false)
	p.none = K.Label(p, "Nothing here yet", "GameFontDisable", "CENTER")
	p.none:SetPoint("CENTER", p, "TOPLEFT", W / 2, -H / 2)
	p.none:SetWidth(W - 100)
	p.none:Hide()
	buildPicker(p)
end

UI.AddTab("trends", "Trends", build, refresh, 4)
