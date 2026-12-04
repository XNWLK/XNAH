-- Lines on every item tooltip: auction house price and market value, averages and trend, vendor prices, crafting cost.
-- On Forever, tooltip lines go through TooltipDataProcessor (hooking GameTooltip's Set* functions breaks bag tooltips).
-- Shown only while Alt is held (Xn 2026-12-04: "hidden by default ... when you hold alt and then hover over an item it
-- shows all these things"); the setting "Item tooltips: show XNAH's lines" also has Always and Never.
local ADDON, X = ...

local GREY = "|cff999999"

-- how many of the item the tooltip is about (a stack in the bags), or 1
local function stackOf(tooltip)
	local info = tooltip.GetProcessingTooltipInfo and X.Try(tooltip.GetProcessingTooltipInfo, tooltip)
	local getter, args = info and info.getterName, info and info.getterArgs
	if getter == "GetBagItem" and args and C_Container and C_Container.GetContainerItemInfo then
		local c = X.Try(C_Container.GetContainerItemInfo, args[1], args[2])
		if c and c.stackCount and c.stackCount > 1 then return c.stackCount end
	end
	return 1
end

-- the lines for one item: {{left, right}, ...} (also used by the item page)
function X.TooltipLines(key, count)
	local S = X.S()
	count = count or 1
	local s = X.Summary(key)
	local lines = {}
	local function add(label, value, each)
		if value == nil then return end
		local text = X.Money(value * count, true)
		if count > 1 and each ~= false then text = text .. GREY .. " (" .. X.Money(value, true) .. GREY .. " each)|r" end
		lines[#lines + 1] = {label, text}
	end
	local head = "|cffe6b422XNAH|r"
	if count > 1 and S.tipStack then head = head .. GREY .. " x" .. count .. "|r" end
	if s.cur then
		local age = s.fresh and "" or " |cffff8040(old)|r"
		if (s.cur.qty or 0) == 0 then
			lines[#lines + 1] = {head .. age, GREY .. "none listed " .. X.Ago(s.cur.t) .. "|r"}
		else
			lines[#lines + 1] = {head .. age, GREY .. X.Num(s.cur.qty) .. " listed, " .. X.Ago(s.cur.t) .. "|r"}
			add("  Lowest price", s.cur.min)
			add("  Market value", s.cur.mkt)
		end
		if S.tipHistory and s.st then
			if s.st.avg7 then
				local trend = s.st.trend and ("  " .. X.Arrow(s.st.trend) .. " " .. X.Pct(s.st.trend) .. GREY .. "/wk|r") or ""
				lines[#lines + 1] = {"  7-day average", X.Money(s.st.avg7 * count, true) .. trend}
			end
			add("  30-day average", s.st.avg30)
		end
		-- how many sell a day (an estimate from comparing full scans, or your own sales)
		if S.tipSpeed and X.SaleRate then
			local rate = X.SaleRate(key)
			if rate then lines[#lines + 1] = {"  Sells per day", GREY .. "about|r " .. X.Rate(rate)} end
		end
		-- the weekday it sells highest on (only when the history shows one clearly)
		if S.tipHistory and X.BestDay then
			local bd = X.BestDay(key)
			if bd then lines[#lines + 1] = {"  Best day to sell", bd.name .. " " .. GREY .. "(|r" .. X.Pct(bd.pct) .. GREY .. ")|r"} end
		end
	end
	if S.tipLedger and X.LedgerItem then
		local l = X.LedgerItem(key)
		if l and ((l.sold or 0) > 0 or (l.bought or 0) > 0) then
			if #lines == 0 then lines[#lines + 1] = {head, ""} end
			local parts = {}
			if (l.sold or 0) > 0 then parts[#parts + 1] = "sold " .. X.Num(l.sold) .. (l.avgSell and (" at " .. X.MoneyPlain(l.avgSell)) or "") end
			if (l.bought or 0) > 0 then parts[#parts + 1] = "bought " .. X.Num(l.bought) .. (l.avgBuy and (" at " .. X.MoneyPlain(l.avgBuy)) or "") end
			lines[#lines + 1] = {"  You", GREY .. table.concat(parts, ", ") .. "|r"}
		end
	end
	if S.tipVendor then
		if s.vsell then
			if #lines == 0 then lines[#lines + 1] = {head, ""} end
			add("  Vendor pays", s.vsell)
		end
		if s.vbuy then
			if #lines == 0 then lines[#lines + 1] = {head, ""} end
			add("  Vendor sells at", s.vbuy)
		end
	end
	if S.tipCraft and s.craft then
		if #lines == 0 then lines[#lines + 1] = {head, ""} end
		local profit = s.craftProfit and ("  " .. (s.craftProfit >= 0 and "|cff4ade80" or "|cfff87171") .. X.MoneyPlain(s.craftProfit * count) .. "|r") or ""
		lines[#lines + 1] = {"  Crafting cost", X.Money(s.craft * count, true) .. profit}
	end
	if S.tipDE and X.DEValue then
		local de = X.DEValue(key)
		if de then
			if #lines == 0 then lines[#lines + 1] = {head, ""} end
			add("  Disenchant value", de)
		end
	end
	return lines
end
X.Default("tipSpeed", true)
X.Default("tipLedger", true)
X.Default("tipDE", true)

-- "3.5", "0.4", "12" (units per day)
function X.Rate(r)
	if not r then return "-" end
	if r >= 10 then return X.Num(r) end
	if r >= 1 then return string.format("%.1f", r) end
	return string.format("%.2f", r)
end

-- [[ when the lines show ]] the setting "Item tooltips: show XNAH's lines": "alt" = only while Alt is held (the
-- default), "always", "never". Kept in two settings: tooltip (false = Never, as before) and tipAlt.
X.Default("tipAlt", true)
X.TOOLTIP_MODES = {
	{key = "alt", text = "Only while Alt is held"},
	{key = "always", text = "Always"},
	{key = "never", text = "Never"},
}
function X.TooltipMode()
	local S = X.S()
	if not S.tooltip then return "never" end
	if S.tipAlt == false then return "always" end
	return "alt"
end
function X.TooltipModeText(mode)
	mode = mode or X.TooltipMode()
	for _, m in ipairs(X.TOOLTIP_MODES) do if m.key == mode then return m.text end end
	return tostring(mode)
end
function X.SetTooltipMode(mode)
	local S = X.S()
	S.tooltip = mode ~= "never"
	if mode == "alt" then S.tipAlt = true elseif mode == "always" then S.tipAlt = false end
	if X.TooltipRefresh then X.TooltipRefresh() end
end
-- true when XNAH's lines belong on an item tooltip right now
function X.TooltipWanted()
	local mode = X.TooltipMode()
	if mode == "never" then return false end
	if mode == "always" then return true end
	return IsAltKeyDown and IsAltKeyDown() and true or false
end

-- what XNAH last did on each tooltip (weak keys, nothing is written on the game's tooltips):
-- {key, count, info = the tooltip's own record of what it shows, want = the lines were added}
local recs = setmetatable({}, {__mode = "k"})
-- frames of XNAH's own that show item tooltips (UI.ItemTooltip): their hover is run again when Alt changes
local own = setmetatable({}, {__mode = "k"})
function X.TooltipOwner(frame)
	if frame then own[frame] = true end
end

local function primaryInfo(tooltip)
	if not tooltip.GetPrimaryTooltipInfo then return nil end
	return X.Try(tooltip.GetPrimaryTooltipInfo, tooltip)
end
local function addLines(tooltip, key, count)
	local lines = X.TooltipLines(key, count)
	for _, l in ipairs(lines) do tooltip:AddDoubleLine(l[1], l[2], 1, 1, 1, 1, 1, 1) end
	return #lines
end
local function itemKeyOf(tooltip, data)
	local link
	if tooltip.GetItem then
		local _, l = X.Try(tooltip.GetItem, tooltip)
		link = l
	end
	return X.KeyFromLink(link) or (data and data.id and tostring(data.id))
end

local function onItem(tooltip, data)
	if not X.db then return end
	if tooltip ~= GameTooltip and tooltip ~= (ItemRefTooltip or false) then return end
	if not X.S().tooltip then recs[tooltip] = nil return end
	local key = itemKeyOf(tooltip, data)
	if not key then recs[tooltip] = nil return end
	local want = X.TooltipWanted()
	local count = stackOf(tooltip)
	recs[tooltip] = {key = key, count = count, info = primaryInfo(tooltip), want = want}
	if want then addLines(tooltip, key, count) end
end

-- [[ Alt pressed or let go while an item tooltip is up ]] The tooltip is never touched through the game's own fields
-- (writing them from an addon would mark the game's tooltip code as "touched by an addon" for everything it shows
-- later, which breaks on secret values in combat). Instead, by who shows the tooltip:
--   1. the game tooltip of a frame the game re-shows by itself (bags, merchant, auction house lists, character
--      slots: the frame has UpdateTooltip): nothing to do - the game sets that tooltip again about every 0.2 s and the
--      lines follow Alt then (the same way the game's own Shift comparison follows Shift);
--   2. XNAH's own lists and buttons: their hover runs again (XNAH's code);
--   3. Alt pressed anywhere else (a chat link's tooltip, other windows): the lines are added at the end, as the
--      tooltip hook does;
--   4. Alt let go there: the tooltip is set again through its own Set... function for what it shows (GetHyperlink ->
--      SetHyperlink, GetBagItem -> SetBagItem ...). On Forever these run as the game's code even when an addon calls
--      them (TooltipDataHandler.lua: "promoted to secure delegates to allow tainted code to show standard tooltips").
--      Lines another addon or window added after the item's own lines come back on the next hover.
local function refreshOne(tooltip)
	local rec = recs[tooltip]
	if not rec or not (tooltip.IsShown and tooltip:IsShown()) then return end
	local want = X.TooltipWanted()
	if want == rec.want then return end
	local info = primaryInfo(tooltip)
	if info ~= rec.info then return end -- it shows something else now
	if itemKeyOf(tooltip) ~= rec.key then return end
	local owner = tooltip.GetOwner and X.Try(tooltip.GetOwner, tooltip)
	if tooltip == GameTooltip and ((type(owner) == "table" and owner.UpdateTooltip) or tooltip.UpdateTooltip) then return end
	if owner and own[owner] then
		local enter = owner.GetScript and owner:GetScript("OnEnter")
		if enter then
			enter(owner)
			return
		end
	end
	if want then
		rec.want = true
		if addLines(tooltip, rec.key, rec.count) > 0 then tooltip:Show() end
		return
	end
	local getter = type(info) == "table" and not info.append and info.getterName
	local list = tooltip.infoList
	if type(getter) ~= "string" or not getter:find("^Get") or (type(list) == "table" and #list > 1) then return end
	local set = tooltip["Set" .. getter:sub(4)]
	if type(set) ~= "function" then return end
	local args = info.getterArgs or {}
	set(tooltip, unpack(args, 1, args.n or #args))
end
function X.TooltipRefresh()
	if not X.db then return end
	for _, tooltip in ipairs({GameTooltip, ItemRefTooltip}) do
		if type(tooltip) == "table" then
			local ok, err = pcall(refreshOne, tooltip)
			if not ok then X.OnError(err) end
		end
	end
end
X.On("MODIFIER_STATE_CHANGED", function(key)
	if type(key) == "string" and key:find("ALT$") and X.db and X.TooltipMode() == "alt" then X.TooltipRefresh() end
end)

X.On("PLAYER_LOGIN", function()
	if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
		TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
			local ok, err = pcall(onItem, tooltip, data)
			if not ok then X.OnError(err) end
		end)
	else
		X.Debug("no tooltip hook on this client")
	end
end)
