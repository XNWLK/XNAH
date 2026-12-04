-- XNAH test scenes, part 54: XNAH's lines on item tooltips only while Alt is held (after v0.16.0, Xn: "make it so the
-- item tooltip is hidden by default, basically everything under XNAH (including xnah) but make it so when you hold
-- alt and then hover over an item it shows all these things").
-- Checked: no XNAH line at all without Alt (bags, a chat link's tooltip, XNAH's own lists); every line with Alt;
-- Alt pressed / let go while a tooltip is up: a bag slot of the game's follows at the game's own tooltip update
-- (XNAH calls nothing), other tooltips get the lines added at once and, on letting go, are set again through their
-- own Set... function (SetBagItem / SetHyperlink), XNAH's own rows run their hover again (their extra line stays);
-- another tooltip shown since, Shift, and the settings Always / Never change nothing; the setting in Settings (the
-- old "off" stays Never); Alt + left-click shows the item in XNAH, Alt + right-click is left to the game; nothing is
-- written on the game's tooltips.
-- The stand-in: tools/world-tooltip.lua (W.modifier, W.tipUpdate, W.gameBagButton, W.tipSets, W.mouseButton).
-- Every scene title starts with "54 tooltip" (node tools/test.js 54, or node tools/test.js tooltip).

local function has(text, part) return type(text) == "string" and text:find(part, 1, true) ~= nil end
local function history(X, key, usual, minNow, name)
	local now = X.Now()
	for d = 20, 1, -1 do X.Record(key, now - d * 86400, usual, usual, 100, 10, name, 1) end
	X.Record(key, now, minNow, usual, 100, 10, name, 1)
end
local function setup()
	local X = W.start()
	history(X, "2589", 50, 40, "Linen Cloth")
	return X
end
local function text(tip) return W.tipText((tip or W.env.GameTooltip).lines) end
local function xnahLines(tip)
	local n = 0
	for _, l in ipairs((tip or W.env.GameTooltip).lines) do
		local t = W.plain(table.concat(l, " "))
		if t:find("XNAH", 1, true) or t:find("^%s") then n = n + 1 end
	end
	return n
end
-- the lines that are not XNAH's, as one text
local function others(tip)
	local out = {}
	for _, l in ipairs((tip or W.env.GameTooltip).lines) do
		local t = W.plain(table.concat(l, " "))
		if not (t:find("XNAH", 1, true) or t:find("^%s")) then out[#out + 1] = t end
	end
	return table.concat(out, "\n")
end
local function sets(name) return W.tipSets[name] or 0 end
local ALL = {"XNAH", "listed", "Lowest price", "Market value", "7-day average", "30-day average", "Vendor pays"}
local function hasAll(t)
	for _, part in ipairs(ALL) do if not has(t, part) then return false, part end end
	return true
end
-- keys on a table (the game's tooltips: XNAH must not write any of its own there)
local function keys(t)
	local out = {}
	for k in pairs(t) do out[k] = true end
	return out
end
local function newKeys(before, t)
	local out = {}
	for k in pairs(t) do if not before[k] then out[#out + 1] = tostring(k) end end
	table.sort(out)
	return table.concat(out, ", ")
end
local function menuPick(label)
	for _, f in ipairs(W.frames) do
		if (f.kind == "Button" or f.kind == "CheckButton") and f.scripts.OnClick and f:IsVisible() then
			local t = W.plain(W.buttonText(f))
			if t == label or t == "> " .. label then f:Click() return true end
		end
	end
	return false
end

T.scene("54 tooltip alt: nothing without Alt, every line with Alt", function()
	local X = setup()
	T.check("the setting starts at Only while Alt is held", X.TooltipMode(), "alt")
	T.check("its text", X.TooltipModeText(), "Only while Alt is held")
	-- a stack in the bags
	local t = W.tipText(W.hoverItem(2589, 0, 1, 20))
	T.ok("no Alt: the item's own line is there", has(t, "Linen Cloth"), t)
	T.ok("no Alt: no XNAH header", not has(t, "XNAH"), t)
	T.check("no Alt: no XNAH line at all", xnahLines(), 0)
	T.check("no Alt: only the game's line", #W.env.GameTooltip.lines, 1)
	W.alt = true
	t = W.tipText(W.hoverItem(2589, 0, 1, 20))
	local ok, missing = hasAll(t)
	T.ok("Alt held: every line (header, listed, prices, averages, vendor)", ok, tostring(missing) .. "\n" .. t)
	T.ok("Alt held: the stack's x20", has(t, "XNAH x20"), t)
	W.alt = nil
	-- an item link in chat
	W.env.ItemRefTooltip:SetHyperlink(W.link(2589))
	T.check("chat link, no Alt: no XNAH line", xnahLines(W.env.ItemRefTooltip), 0)
	W.alt = true
	W.env.ItemRefTooltip:SetHyperlink(W.link(2589))
	T.ok("chat link, Alt held: the lines", hasAll(text(W.env.ItemRefTooltip)), text(W.env.ItemRefTooltip))
	W.alt = nil
	-- XNAH's own lists show the item tooltip too: same rule
	X.SetWatched("2589", true)
	X.UI.Open("items")
	W.advance(0.3)
	local tbl = X.UI.tabs.items.panel.tbl
	local row = tbl.rows[1]
	T.ok("the tracked list shows a row", row ~= nil and row.scripts.OnEnter ~= nil)
	if not row then return end
	W.hover(row)
	T.ok("XNAH's list, no Alt: the item tooltip without XNAH lines", has(text(), "Linen Cloth") and xnahLines() == 0, text())
	W.unhover(row)
	W.alt = true
	W.hover(row)
	T.ok("XNAH's list, Alt held: the lines", hasAll(text()), text())
	W.unhover(row)
	W.alt = nil
	-- the item page's numbers do not depend on Alt (they use the same lines)
	T.ok("X.TooltipLines still gives every line (the item page)", #X.TooltipLines("2589") >= 5)
end)

T.scene("54 tooltip alt: Alt pressed and let go while the tooltip is up", function()
	local X = setup()
	-- 1. a bag slot of the game's: the game sets its tooltip again by itself (about every 0.2 s)
	local b = W.gameBagButton(2589, 0, 1, 20)
	W.hover(b)
	T.check("game bag slot: no lines", xnahLines(), 0)
	local before = sets("SetBagItem")
	W.modifier("LALT", true)
	T.check("Alt down: XNAH sets nothing itself (the game's update will)", sets("SetBagItem"), before)
	W.tipUpdate()
	T.ok("after the game's update: every line", hasAll(text()), text())
	T.check("that was the game's one SetBagItem", sets("SetBagItem"), before + 1)
	W.modifier("LALT", false)
	T.check("Alt up: XNAH sets nothing itself", sets("SetBagItem"), before + 1)
	W.tipUpdate()
	T.check("after the game's update: no lines", xnahLines(), 0)
	T.ok("the item's own line stays", has(text(), "Linen Cloth"), text())
	W.unhover(b)

	-- 2. a tooltip nobody updates (no UpdateTooltip): the lines come at once
	W.hoverItem(2589, 0, 2, 20)
	local plain = text()
	T.check("plain tooltip: no lines", xnahLines(), 0)
	before = sets("SetBagItem")
	W.modifier("RALT", true)
	T.ok("right Alt down: every line at once", hasAll(text()), text())
	T.check("added, not set again", sets("SetBagItem"), before)
	T.ok("the game's lines first, as with the hook", W.plain(table.concat(W.env.GameTooltip.lines[1], " ")) == "Linen Cloth", text())
	local added = text()
	W.alt = true
	T.check("the same lines as when Alt was held at the hover", W.tipText(W.hoverItem(2589, 0, 2, 20)), added)
	W.alt = nil
	W.modifier("RALT", false) -- (the hover above was made with Alt held: letting go takes the lines away)
	T.check("right Alt up: no lines", xnahLines(), 0)
	T.check("set again through its own SetBagItem", sets("SetBagItem"), before + 1)
	T.check("the game's lines as before", text(), plain)
	T.ok("still shown", W.env.GameTooltip:IsShown())
	-- pressing again and again: never twice
	W.modifier("LALT", true)
	local n1 = #W.env.GameTooltip.lines
	W.modifier("LALT", true)
	T.check("Alt down twice: the lines once", #W.env.GameTooltip.lines, n1)
	W.modifier("LALT", false)
	W.modifier("LALT", false)
	T.check("Alt up twice: still the game's lines only", text(), plain)

	-- 3. a chat link's tooltip
	local ref = W.env.ItemRefTooltip
	ref:SetHyperlink(W.link(2589))
	local refPlain = text(ref)
	before = sets("SetHyperlink")
	W.modifier("LALT", true)
	T.ok("chat link, Alt down: every line at once", hasAll(text(ref)), text(ref))
	W.modifier("LALT", false)
	T.check("chat link, Alt up: no lines", xnahLines(ref), 0)
	T.check("chat link set again through its own SetHyperlink", sets("SetHyperlink"), before + 1)
	T.check("chat link: the game's lines as before", text(ref), refPlain)
	ref:Hide()

	-- 4. XNAH's own list: its hover runs again, its own extra line stays
	X.SetWatched("2589", true)
	X.UI.Open("items")
	W.advance(0.3)
	local row = X.UI.tabs.items.panel.tbl.rows[1]
	T.ok("the tracked list shows a row", row ~= nil)
	if not row then return end
	W.hover(row)
	local rowPlain = others()
	W.modifier("LALT", true)
	T.ok("XNAH's row, Alt down: every line", hasAll(text()), text())
	T.check("XNAH's row: its other lines kept", others(), rowPlain)
	W.modifier("LALT", false)
	T.check("XNAH's row, Alt up: no lines", xnahLines(), 0)
	T.check("XNAH's row: its other lines kept", others(), rowPlain)
	W.unhover(row)

	-- 5. something else shown since (not an item): Alt leaves it alone
	W.hoverItem(2589, 0, 2, 20)
	local tip = W.env.GameTooltip
	tip:SetOwner(W.env.UIParent, "ANCHOR_CURSOR")
	tip:AddLine("A button's own tooltip")
	tip:Show()
	W.modifier("LALT", true)
	T.check("another tooltip shown since: untouched", text(), "A button's own tooltip")
	W.modifier("LALT", false)
	T.check("and on Alt up", text(), "A button's own tooltip")
	-- a hidden tooltip: nothing
	W.hoverItem(2589, 0, 2, 20)
	tip:Hide()
	before = sets("SetBagItem")
	W.modifier("LALT", true)
	W.modifier("LALT", false)
	T.check("hidden: nothing set", sets("SetBagItem"), before)
	-- Shift changes nothing
	W.hoverItem(2589, 0, 2, 20)
	W.modifier("LSHIFT", true)
	T.check("Shift: no lines", xnahLines(), 0)
	W.modifier("LSHIFT", false)
end)

T.scene("54 tooltip alt: the settings Always and Never, in Settings", function()
	local X = setup()
	X.UI.Open("scan")
	W.advance(0.2)
	local mode = W.findButton("Only while Alt is held")
	T.ok("Settings: the button shows Only while Alt is held", mode ~= nil)
	if not mode then return end
	mode:Click()
	T.ok("its menu has Always", menuPick("Always"))
	T.check("Always picked", X.TooltipMode(), "always")
	T.ok("the button says Always", W.plain(W.buttonText(mode)) == "Always", W.buttonText(mode))
	-- Always: lines without Alt, and Alt changes nothing
	W.hoverItem(2589, 0, 1, 20)
	T.ok("Always, no Alt: every line", hasAll(text()), text())
	local all, before = text(), sets("SetBagItem")
	W.modifier("LALT", true)
	W.modifier("LALT", false)
	T.check("Always: Alt changes nothing", text(), all)
	T.check("Always: nothing set again", sets("SetBagItem"), before)
	-- Never
	mode:Click()
	T.ok("its menu has Never", menuPick("Never"))
	T.check("Never picked", X.TooltipMode(), "never")
	T.check("kept as the old switch (tooltip = false)", X.S().tooltip, false)
	W.alt = true
	W.hoverItem(2589, 0, 1, 20)
	T.check("Never, Alt held: no lines", xnahLines(), 0)
	W.alt = nil
	W.modifier("LALT", true)
	T.check("Never, Alt down: no lines", xnahLines(), 0)
	W.modifier("LALT", false)
	-- back to Alt
	mode:Click()
	T.ok("its menu has Only while Alt is held", menuPick("Only while Alt is held"))
	T.check("Alt again", X.TooltipMode(), "alt")
	T.check("tooltip on again", X.S().tooltip, true)
	-- the other tooltip settings still pick the lines
	X.S().tipVendor = false
	W.alt = true
	local t = W.tipText(W.hoverItem(2589, 0, 1, 20))
	T.ok("Vendor prices off: no vendor line", has(t, "Lowest price") and not has(t, "Vendor pays"), t)
	W.alt = nil
	X.S().tipVendor = true
	-- an old saved "off" (before this setting) reads as Never; the Always kept in tipAlt
	X.S().tooltip = false
	T.check("old off = Never", X.TooltipMode(), "never")
	X.S().tooltip = true
	X.S().tipAlt = false
	T.check("tipAlt false = Always", X.TooltipMode(), "always")
	X.SetTooltipMode("never")
	X.SetTooltipMode("always")
	T.check("Never then Always", X.TooltipMode(), "always")
	X.SetTooltipMode("alt")
end)

T.scene("54 tooltip alt: Alt-click, and nothing written on the game's tooltips", function()
	local X = setup()
	local link = W.link(2589)
	X.UI.Open("market")
	W.advance(0.3)
	-- Alt + right-click (use the item, sell it at a vendor) is the game's
	W.alt, W.mouseButton = true, "RightButton"
	W.env.HandleModifiedItemClick(link)
	T.check("Alt + right-click: XNAH stays where it was", X.UI.current, "market")
	W.mouseButton = "LeftButton"
	W.env.HandleModifiedItemClick(link)
	T.check("Alt + left-click: the item in XNAH", X.UI.current, "items")
	T.check("that item", X.UI.itemKey, "2589")
	X.UI.Open("market")
	W.mouseButton = nil
	W.env.HandleModifiedItemClick(link)
	T.check("no button known: as before (shows it)", X.UI.current, "items")
	W.alt = nil
	-- the game's tooltips: XNAH writes no field of its own on them
	local tip, ref = W.env.GameTooltip, W.env.ItemRefTooltip
	local b = W.gameBagButton(2589, 0, 3, 5)
	local k1, k2 = keys(tip), keys(ref)
	W.hover(b)
	W.modifier("LALT", true) W.tipUpdate() W.modifier("LALT", false) W.tipUpdate()
	W.unhover(b)
	W.hoverItem(2589, 0, 2, 20)
	W.modifier("LALT", true) W.modifier("LALT", false)
	ref:SetHyperlink(link)
	W.modifier("RALT", true) W.modifier("RALT", false)
	local stand = {lines = true, item = true, info = true, primary = true, infoList = true, shown = true, owner = true}
	local extra = {}
	for _, n in ipairs({newKeys(k1, tip), newKeys(k2, ref)}) do
		for k in n:gmatch("[^, ]+") do if not stand[k] then extra[#extra + 1] = k end end
	end
	T.check("no new field on the game tooltip or the chat link tooltip", table.concat(extra, ", "), "")
	T.ok("the game's update fields untouched", tip.UpdateTooltip == nil and tip.shouldRefreshData == nil and
		tip.updateTooltipTimer == nil and ref.shouldRefreshData == nil)
	T.check("no error", #W.errors, 0)
end)
