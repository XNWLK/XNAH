-- The stand-in's item tooltips as the game builds them (tests-54: XNAH's lines only while Alt is held). As the game
-- (Forever, Blizzard_SharedXMLGame/Tooltip/TooltipDataHandler.lua) does it: a tooltip keeps the record of what it shows
-- (GetPrimaryTooltipInfo: getterName + getterArgs, tooltip.infoList); its Set... functions build it again from that
-- (SetBagItem = GetBagItem, SetHyperlink = GetHyperlink, SetItemByID = GetItemByID); a frame of the game that shows
-- the game tooltip can have UpdateTooltip, which the game tooltip runs about every 0.2 s (GameTooltip_OnUpdate).
--   W.modifier(key, down)          a modifier key ("LALT", "RALT", "LSHIFT" ...) goes down / up: W.alt / W.shift / W.ctrl
--                                  follow, MODIFIER_STATE_CHANGED (key, 1 / 0) is sent
--   W.tipUpdate()                  what the game tooltip's own update does (owner:UpdateTooltip() when there is one)
--   W.gameBagButton(id, bag, slot, count)   a bag slot button of the game's (OnEnter, UpdateTooltip, OnLeave)
--   W.tipSets                      {["SetBagItem"] = n, ...}: the Set... calls, from anywhere
--   W.mouseButton                  what GetMouseButtonClicked() gives (nil = not inside a click)
W.onReset[#W.onReset + 1] = function()
	W.alt, W.shift, W.ctrl = nil, nil, nil
	W.mouseButton = nil
	W.tipSets = {}
end

-- every item tooltip shown keeps its record (the game keeps it until the tooltip shows something else)
local show = W.showItemTooltip
function W.showItemTooltip(tip, id, suffix, info)
	if info and info.getterArgs and not info.getterArgs.n then info.getterArgs.n = #info.getterArgs end
	tip.primary = info
	tip.infoList = {info}
	return show(tip, id, suffix, info)
end
local function counted(tip, name, fn)
	local orig = tip[name]
	tip[name] = function(self, ...)
		W.tipSets[name] = (W.tipSets[name] or 0) + 1
		if fn then return fn(self, ...) end
		return orig(self, ...)
	end
end

W.onEnv[#W.onEnv + 1] = function(env)
	-- a stand-in frame answers any unknown name starting with a capital with a do-nothing function; UpdateTooltip
	-- must be missing unless a frame sets it (the game tooltip runs it when the frame that owns it has one)
	local m = getmetatable(env.GameTooltip)
	if m and not m.noUpdateTooltip then
		local index = m.__index
		m.__index = function(t, k)
			if k == "UpdateTooltip" then return nil end
			return index(t, k)
		end
		m.noUpdateTooltip = true
	end
	for _, tip in ipairs({env.GameTooltip, env.ItemRefTooltip}) do
		tip.shown = false
		function tip:GetOwner() return self.owner end
		function tip:GetPrimaryTooltipInfo() return self.primary end
		local setOwner = tip.SetOwner
		function tip:SetOwner(owner, anchor) self.primary, self.infoList = nil, nil return setOwner(self, owner, anchor) end
		function tip:Hide() self.shown = false self.primary, self.infoList = nil, nil end
		counted(tip, "SetHyperlink")
		counted(tip, "SetItemByID")
		counted(tip, "SetBagItem", function(self, bag, slot)
			local b = (W.bags[bag] or {})[slot]
			if not b then self.lines = {} return end
			W.showItemTooltip(self, b.id, b.suffix, {getterName = "GetBagItem", getterArgs = {bag, slot, n = 2}})
		end)
	end
	env.GetMouseButtonClicked = function() return W.mouseButton end
end

function W.modifier(key, down)
	local on = down and true or nil
	if key:find("ALT$") then W.alt = on
	elseif key:find("SHIFT$") then W.shift = on
	elseif key:find("CTRL$") then W.ctrl = on end
	W.fire("MODIFIER_STATE_CHANGED", key, down and 1 or 0)
end

-- the game tooltip's own update (GameTooltip_OnUpdate, every TOOLTIP_UPDATE_TIME)
function W.tipUpdate()
	local tip = W.env.GameTooltip
	if not tip.shown then return end
	local owner = tip.owner
	if type(owner) == "table" and owner.UpdateTooltip then W.step(owner.UpdateTooltip, owner)
	elseif tip.UpdateTooltip then W.step(tip.UpdateTooltip, tip) end
end

-- a bag slot of the game's bags window (ContainerFrameItemButtonMixin: OnEnter = OnUpdate = SetOwner + SetBagItem;
-- UpdateTooltip = OnUpdate, so the game tooltip sets it again by itself)
function W.gameBagButton(id, bag, slot, count, suffix)
	W.bags[bag] = W.bags[bag] or {}
	W.bags[bag][slot] = {id = id, count = count or 1, suffix = suffix}
	local b = W.newFrame("Button", nil, W.env.UIParent)
	local function update(self)
		local tip = W.env.GameTooltip
		tip:SetOwner(self, "ANCHOR_NONE")
		tip:SetBagItem(bag, slot)
	end
	b.UpdateTooltip = update
	b:SetScript("OnEnter", update)
	b:SetScript("OnLeave", function() W.env.GameTooltip:Hide() end)
	return b
end
