-- The stand-in's mouse buttons (tests-44: dragging rows of the tracked list). As the game does it: a press goes to the
-- frame under the mouse (OnMouseDown); letting go goes to that SAME frame wherever the mouse is now (OnMouseUp), then
-- a click (OnClick) only when the mouse is still over it. IsMouseButtonDown tells which buttons are held.
--   W.mouseDown(frame, x, y, button)   press on a frame with the mouse at x, y (screen pixels, as GetCursorPosition)
--   W.mouseMove(x, y, over)            the mouse moves (held or not); over = the frame under it now (optional)
--   W.mouseUp(button)                  let go
--   Clicks follow RegisterForClicks as the game does: a button registered for "...Down" (or "AnyDown") also gets a
--   click when pressed (OnClick with down = true); "...Up" / "AnyUp" (or nothing registered) when let go.
W.onReset[#W.onReset + 1] = function() W.held, W.pressed = {}, nil end
local function wants(f, button, dir)
	if not f.clicksFor then return dir == "Up" end
	for _, c in ipairs(f.clicksFor) do
		if c == button .. dir or c == "Any" .. dir then return true end
	end
	return false
end
W.wantsClick = wants
W.onEnv[#W.onEnv + 1] = function(env)
	env.IsMouseButtonDown = function(button)
		if button == nil then return next(W.held or {}) ~= nil end
		return (W.held or {})[button] == true
	end
end
function W.mouseDown(f, x, y, button)
	button = button or "LeftButton"
	W.held = W.held or {}
	W.held[button] = true
	W.cursor = {x or W.cursor[1], y or W.cursor[2]}
	W.mouseFocus = f
	W.pressed = f
	local s = f.scripts.OnMouseDown
	if s then W.step(s, f, button) end
	if wants(f, button, "Down") then f:Click(button, true) end
end
function W.mouseMove(x, y, over)
	W.cursor = {x, y}
	if over ~= nil then W.mouseFocus = over end
end
function W.mouseUp(button)
	button = button or "LeftButton"
	if W.held then W.held[button] = nil end
	local f = W.pressed
	W.pressed = nil
	if not f then return end
	local s = f.scripts.OnMouseUp
	if s then W.step(s, f, button) end
	if W.mouseFocus == f and wants(f, button, "Up") then f:Click(button, false) end
end

-- [[ what lies under the mouse ]] The stand-in has no real geometry, so a scene says which frames the mouse's point
-- lies inside: W.pointAt({frame, ...}) (their parents count too). Then, as the game's hit test (as far as Xn's
-- `/xnah dc` in the game showed it, v0.12.2: a button on the same layer at a higher level lost to a row of XNAH's
-- toplevel window):
--   * only frames that are shown (with all their parents), take the mouse (EnableMouse(true); a Button or CheckButton
--     does unless told not to) and are not fully see-through (their alpha times their parents' alphas above 0) can be
--     the frame under the mouse;
--   * the top one: the higher layer (strata) first; on the same layer a frame in a "toplevel" window (SetToplevel(true)
--     on it or on a parent) above one that is not; then the higher frame level; then the one made later;
--   * W.mouseFocus (so GetMouseFoci / GetMouseFocus) = that frame; IsMouseOver() is true for every frame the point lies
--     inside (also those under the top one); when the top one changes, OnLeave runs on the old one and OnEnter on the
--     new one. W.rehit() tests the same point again (a frame was shown, hidden or moved); W.hitTop(frames) only tells
--     which one would be on top. W.hover / W.unhover set the frame under the mouse directly, as before (and forget the
--     point).
local STRATA = {BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5, FULLSCREEN = 6, FULLSCREEN_DIALOG = 7, TOOLTIP = 8}
W.STRATA = STRATA
W.onReset[#W.onReset + 1] = function() W.under, W.underList = nil, nil end
local function takesMouse(f)
	if f.mouse ~= nil then return f.mouse == true end
	return f.kind == "Button" or f.kind == "CheckButton"
end
local function alphaOf(f)
	local a = 1
	while type(f) == "table" do a = a * (f.alpha or 1) f = f.parent end
	return a
end
local function inToplevel(f)
	while type(f) == "table" do
		if f.toplevel then return true end
		f = f.parent
	end
	return false
end
local function above(a, b)
	local sa, sb = STRATA[a:GetFrameStrata()] or 3, STRATA[b:GetFrameStrata()] or 3
	if sa ~= sb then return sa > sb end
	local ta, tb = inToplevel(a), inToplevel(b)
	if ta ~= tb then return ta end
	local la, lb = a:GetFrameLevel(), b:GetFrameLevel()
	if la ~= lb then return la > lb end
	return (a.id or 0) > (b.id or 0)
end
local function inside(frames)
	local set = {}
	for _, f in ipairs(frames) do
		local p = f
		while type(p) == "table" do set[p] = true p = p.parent end
	end
	return set
end
function W.hitTop(frames)
	local top
	for f in pairs(inside(frames)) do
		if not f.region and takesMouse(f) and f:IsVisible() and alphaOf(f) > 0 and (not top or above(f, top)) then top = f end
	end
	return top
end
function W.rehit()
	if not W.underList then return W.mouseFocus end
	W.under = inside(W.underList)
	local top = W.hitTop(W.underList)
	local old = W.mouseFocus
	if top ~= old then
		W.mouseFocus = top
		local s = old and old.scripts.OnLeave
		if s and W.hearsMouse(old) then W.step(s, old) end
		s = top and top.scripts.OnEnter
		if s and W.hearsMouse(top) then W.step(s, top, true) end
	end
	return top
end
function W.pointAt(frames)
	W.underList = frames
	return W.rehit()
end
local isMouseOver = W.Frame.IsMouseOver
function W.Frame.IsMouseOver(self, ...)
	if W.under and W.under[self] and self:IsVisible() then return true end
	return isMouseOver(self, ...)
end
local hover, unhover = W.hover, W.unhover
function W.hover(...) W.under, W.underList = nil, nil return hover(...) end
function W.unhover(...) W.under, W.underList = nil, nil return unhover(...) end
