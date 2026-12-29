-- XNAH test scenes, part 69: the 1 day graphs (Overview and Compare). Titles start with "69 one day".

local HOUR, DAY = 3600, 86400
local function itemPanel(X)
	local tab = X.UI.tabs.items
	return tab and tab.panel
end
local function xlabels(panel) return W.plain(W.screen(panel)) end
-- scans of an item: {hours ago, lowest price, market value, listed}
local function scans(X, key, name, list)
	for _, s in ipairs(list) do X.Record(key, X.Now() - s[1] * HOUR, s[2], s[3], s[4], 3, name, 1) end
end

T.scene("69 one day: every scan of the last 24 hours, the line comes in from the last price before", function()
	local X = W.start()
	local now = X.Now()
	scans(X, "2589", "Linen Cloth", {{72, 90, 100, 50}, {34, 90, 100, 50}, {14, 110, 120, 60}, {6, 130, 140, 70}, {1, 120, 130, 80}})
	local pts, from = X.HistoryOfDay("2589", now)
	T.check("three scans and the start of the line", #pts, 4)
	T.ok("the start: marked, at the left edge", pts[1].edge == true and pts[1][1] == from)
	T.near("the start: half way between 100 (34 h ago) and 120 (14 h ago)", pts[1][3], 110, 1)
	T.check("the start: no number listed", pts[1][4], nil)
	T.ok("the others are the scans", not pts[2].edge and pts[2][3] == 120 and pts[4][3] == 130)
	X.UI.Toggle()
	X.UI.ShowItem("2589")
	W.advance(0.3)
	local panel = itemPanel(X)
	T.check("the range of the settings before: still 30 days", X.S().itemRange, 2)
	W.click("1 day", panel)
	T.check("1 day: kept in the settings", X.S().itemRange, 5)
	local g = panel.graph
	local info = g.GetInfo()
	T.near("the graph shows 24 hours", info.span, DAY, 60)
	T.check("the mouse stops at the three scans only", #info.marks, 3)
	T.ok("the last scan is not at the right edge (it was an hour ago)", info.marks[3].x < info.marks[1].x / (10 / 24) * 23.5 / 24)
	T.check("three bars of how many were listed (and the start without one)", #info.bars.pts, 4)
	local s = xlabels(panel)
	T.ok("the day and the time below", s:find(X.Date(math.floor(from), "%H:%M"), 1, true) ~= nil, s)
	W.click("7 days", panel)
	T.ok("7 days: as before", g.GetInfo().span > 2 * DAY, g.GetInfo().span)
	T.check("7 days: its setting", X.S().itemRange, 1)
end)

T.scene("69 one day: one scan, none, a silly price, a new item", function()
	local X = W.start()
	local now = X.Now()
	-- one scan in the 24 hours: still a line
	scans(X, "2589", "Linen Cloth", {{50, 90, 100, 50}, {30, 90, 100, 50}, {2, 110, 120, 60}})
	T.check("one scan: a line of two points", #X.HistoryOfDay("2589", now), 2)
	-- none in the 24 hours
	scans(X, "2592", "Wool Cloth", {{70, 90, 100, 50}, {30, 90, 100, 50}})
	T.check("no scan: nothing", #X.HistoryOfDay("2592", now), 0)
	-- the first scan ever
	scans(X, "2770", "Copper Ore", {{2, 20, 25, 50}})
	local p = X.HistoryOfDay("2770", now)
	T.ok("a new item: its one scan, no start made up", #p == 1 and not p[1].edge)
	-- sold out in between: the line has a gap, no start through it
	scans(X, "4306", "Silk Cloth", {{40, 90, 100, 50}, {30, nil, nil, 0}, {5, 110, 120, 60}})
	p = X.HistoryOfDay("4306", now)
	T.ok("sold out before: no price made up at the start", p[1].edge and p[1][3] == nil)
	T.check("unknown item: nothing", #X.HistoryOfDay("999999", now), 0)
	-- the page without a scan in the 24 hours says so
	X.UI.Toggle()
	X.UI.ShowItem("2592")
	W.advance(0.3)
	local panel = itemPanel(X)
	W.click("1 day", panel)
	T.ok("said on the page", W.plain(W.screen(panel)):find("No prices in the last 24 hours", 1, true) ~= nil, W.plain(W.screen(panel)))
end)

T.scene("69 one day: also on the Compare page, in copper and in percent", function()
	local X = W.start()
	scans(X, "2589", "Linen Cloth", {{34, 90, 100, 50}, {14, 110, 120, 60}, {1, 120, 130, 80}})
	X.UI.Toggle()
	X.UI.ShowItem("2589")
	W.advance(0.3)
	local panel = itemPanel(X)
	W.click("Compare", panel)
	W.click("1 day", panel)
	T.check("kept in its own setting", X.S().compareRange, 5)
	T.check("the Overview's stays", X.S().itemRange, 2)
	X.S().compareMode = "pct"
	X.UI.Refresh(true)
	W.advance(0.3)
	T.check("no errors", #(W.errors or {}), 0)
	local i = X.CompareIndex({{0, 50, edge = true}, {1, 100}})
	T.ok("percent: from the start of the line", i[1][2] == 100 and i[1].edge == true and i[2][2] == 200)
end)
