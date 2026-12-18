-- XNAH test scenes, part 63: crafted items in the profit per item (after v0.22.0, Xn: "count crafted items at their
-- crafting cost in Profit"). CraftHistory.lua X.CraftedCost / X.KnownMakers / X.CraftProfitText, Ledger.lua's finish
-- (out.craft), the setting craftProfit, the Your gold Best sellers / Your items columns and hovers, the item page,
-- What changed's "Your profit"; the totals stay income - spent - lost. Every scene title starts with "63"
-- (node tools/test.js 63).

local DAY = 86400
local function has(text, part) return type(text) == "string" and text:lower():find(part:lower(), 1, true) ~= nil end
local function tipOf(f) W.hover(f) local t = W.tipText() W.unhover(f) return t end
-- made-up items (IDs no built-in recipe uses): one price on a day (the middle of it)
local function price(X, id, day, v, name)
	X.Record(tostring(id), day * DAY + 3600, v, v, 20, 3, name, 1)
end
local function recipe(X, rid, out, name, reagents, n)
	X.db.recipes[rid] = {name = name, out = out, n = n or 1, r = reagents, prof = "Alchemy"}
end
local function know(X, char, rid)
	X.db.known = X.db.known or {}
	X.db.known[char] = X.db.known[char] or {}
	X.db.known[char][rid] = true
	X.CraftProfitForget()
end
local function sale(X, day, key, count, money, cut)
	local L = X.Ledger()
	L.sales[#L.sales + 1] = {t = day * DAY + 7200, key = tostring(key), name = X.ItemName(tostring(key)), count = count,
		money = money, cut = cut or 0, char = "Tester"}
end
local function buy(X, day, key, count, money)
	local L = X.Ledger()
	L.buys[#L.buys + 1] = {t = day * DAY + 3000, key = tostring(key), name = X.ItemName(tostring(key)), count = count,
		money = money, char = "Tester"}
end
local function totals(X)
	local t = X.LedgerTotals()
	local wk, dy = 0, 0
	for _, w in ipairs(X.LedgerWeeks(12)) do wk = wk + w.profit end
	for _, d in ipairs(X.LedgerDays(30)) do dy = dy + d.profit end
	return table.concat({t.income, t.spent, t.lost, t.profit, wk, dy, X.GoldPerHour(30).profit}, ",")
end
-- the scene's items: A crafted (2 x R1 + 1 x R2), its reagents priced on two days
local function setup(X)
	local today = X.Day()
	local D1, D2 = today - 5, today - 2
	price(X, 963101, D1, 100, "Test Herb")
	price(X, 963102, D1, 300, "Test Vial")
	price(X, 963101, D2, 150)
	price(X, 963100, D1, 2000, "Test Flask")
	recipe(X, 963900, 963100, "Test Flask", {{963101, 2}, {963102, 1}})
	know(X, "Some Alt", 963900)
	X.Fire("XNAH_PRICES")
	return D1, D2
end

T.scene("63 craft profit: an item crafted and sold, no buys - each sale at the crafting cost of its day", function()
	local X = W.start()
	T.check("the setting is on by default", X.S().craftProfit, true)
	local D1, D2 = setup(X)
	T.check("crafting cost day 1: 2 x 100 + 300", X.CraftCostOn(963900, D1), 500)
	T.check("crafting cost day 2: 2 x 150 + 300", X.CraftCostOn(963900, D2), 600)
	T.check("the known recipe that makes it", table.concat(X.KnownMakers(963100), ","), "963900")
	sale(X, D1, 963100, 3, 6000, 300)
	sale(X, D2, 963100, 2, 4000, 200)
	X.LedgerForget()
	local li = X.LedgerItem("963100")
	T.check("income after the cut", li.soldValue, 9500)
	T.ok("crafted units counted", li.craft and li.craft.units == 5 and li.craft.priced == 5, li.craft and li.craft.priced)
	T.check("their cost: 3 x 500 + 2 x 600", li.craft and li.craft.cost, 2700)
	T.check("each, on average", li.craft and li.craft.each, 540)
	T.check("all at the day prices", li.craft and li.craft.onDay, 5)
	T.check("profit: income minus the crafting cost", li.profit, 9500 - 2700)
	T.check("profit each", li.profitEach, (9500 - 2700) / 5)
	local text = X.CraftProfitText(li.craft)
	T.ok("hover line", has(text, "includes crafting cost: 5 crafted x 5s 40c each"), text)
	-- Best sellers uses the same rows
	local row
	for _, r in ipairs(X.LedgerByItem()) do if r.key == "963100" then row = r end end
	T.check("Best sellers row: the same profit", row and row.profit, 6800)
	-- a sale today, when the reagents have no price kept for today: the last price before it (up to 7 days)
	sale(X, X.Day(), 963100, 1, 2000, 100)
	X.LedgerForget()
	li = X.LedgerItem("963100")
	T.check("today: carried from day 2 (600)", li.craft and li.craft.cost, 2700 + 600)
end)

T.scene("63 craft profit: partly bought, partly crafted - only the units beyond your buys", function()
	local X = W.start()
	local D1, D2 = setup(X)
	buy(X, D1 - 1, 963100, 2, 2000)          -- 2 bought at 1000 each
	sale(X, D1, 963100, 5, 10000)            -- 5 sold at 2000 each
	X.LedgerForget()
	local li = X.LedgerItem("963100")
	T.check("crafted = sold - bought", li.craft and li.craft.units, 3)
	T.check("their cost: 3 x 500", li.craft and li.craft.cost, 1500)
	T.check("profit: 10000 - 2 x 1000 - 3 x 500", li.profit, 6500)
	-- the crafted share spread over the sale days: 4 more sold on day 2, now 9 sold, 2 bought -> 7/9 of each day
	sale(X, D2, 963100, 4, 8000)
	X.LedgerForget()
	li = X.LedgerItem("963100")
	T.check("crafted units", li.craft and li.craft.units, 7)
	T.ok("cost: 5 x 7/9 x 500 + 4 x 7/9 x 600", li.craft and math.abs(li.craft.cost - (5 * 7 / 9 * 500 + 4 * 7 / 9 * 600)) < 0.01,
		li.craft and li.craft.cost)
	-- as many bought as sold: nothing crafted
	buy(X, D1 - 1, 963100, 7, 7000)
	X.LedgerForget()
	li = X.LedgerItem("963100")
	T.check("bought as many as sold: no crafting cost", li.craft, nil)
	T.check("bought as many as sold: the old profit", li.profit, 18000 - 9 * 1000)
end)

T.scene("63 craft profit: a recipe nobody knows, an item no recipe makes - the item stays free", function()
	local X = W.start()
	local D1 = setup(X)
	-- a recipe in XNAH's list that none of your characters knows (a looted item that has a recipe)
	price(X, 963200, D1, 5000, "Test Loot")
	recipe(X, 963901, 963200, "Test Loot", {{963101, 1}})
	sale(X, D1, 963200, 2, 10000)
	-- a built-in recipe (Smelt Bronze, 2659) nobody knows: Bronze Bar stays free too
	price(X, 2841, D1, 500, "Bronze Bar")
	price(X, 2840, D1, 100, "Copper Bar")
	price(X, 3576, D1, 100, "Tin Bar")
	sale(X, D1, 2841, 4, 2000)
	X.LedgerForget()
	T.check("not known: no recipe of yours", #X.KnownMakers(963200), 0)
	local li = X.LedgerItem("963200")
	T.check("not known: no crafting cost", li.craft, nil)
	T.check("not known: profit = income", li.profit, 10000)
	li = X.LedgerItem("2841")
	T.ok("built-in recipe exists", #X.RecipesFor(2841) > 0)
	T.check("built-in recipe only: no crafting cost", li.craft, nil)
	T.check("built-in recipe only: profit = income", li.profit, 2000)
	-- once a character knows it, it counts
	know(X, "Some Alt", 963901)
	X.LedgerForget()
	li = X.LedgerItem("963200")
	T.check("known now: 2 x 100", li.craft and li.craft.cost, 200)
end)

T.scene("63 craft profit: an incomplete crafting cost - today's cost, else free and marked", function()
	local X = W.start()
	local D1 = setup(X)
	-- a reagent with no price anywhere: no crafting cost on the day nor now
	price(X, 963300, D1, 4000, "Test Elixir")
	recipe(X, 963902, 963300, "Test Elixir", {{963101, 1}, {963399, 1}})
	know(X, "Some Alt", 963902)
	sale(X, D1, 963300, 3, 12000)
	-- reagents priced only today, the sale 20 days ago (no day price that far back): today's cost
	local old = X.Day() - 20
	price(X, 963400, old, 4000, "Test Tonic")
	price(X, 963401, X.Day(), 250, "Test Root")
	recipe(X, 963903, 963400, "Test Tonic", {{963401, 2}})
	know(X, "Some Alt", 963903)
	sale(X, old, 963400, 2, 8000)
	X.Fire("XNAH_PRICES")
	X.LedgerForget()
	local li = X.LedgerItem("963300")
	T.ok("incomplete: marked", li.craft ~= nil)
	T.check("incomplete: units left free", li.craft and li.craft.free, 3)
	T.check("incomplete: nothing priced", li.craft and li.craft.priced, 0)
	T.check("incomplete: profit = income", li.profit, 12000)
	T.check("incomplete: no cost each", li.craft and li.craft.each, nil)
	local text = X.CraftProfitText(li.craft)
	T.ok("incomplete: the hover says so", has(text, "3 crafted counted at no cost: a material has no price"), text)
	li = X.LedgerItem("963400")
	T.check("no day price: today's cost 2 x 250", li.craft and li.craft.cost, 1000)
	T.check("no day price: counted as today's", li.craft and li.craft.now, 2)
	text = X.CraftProfitText(li.craft)
	T.ok("today's prices: the hover says so", has(text, "2 at today's prices"), text)
	-- a sale on a day with a price for one reagent but not the other, and the other priced now: today's full cost
	price(X, 963399, X.Day(), 1000, "Test Salt")
	X.Fire("XNAH_PRICES")
	X.LedgerForget()
	li = X.LedgerItem("963300")
	T.check("priced now: 3 x (100 + 1000)... the herb now 150", li.craft and li.craft.cost, 3 * (150 + 1000))
	T.check("priced now: none free", li.craft and li.craft.free, 0)
end)

T.scene("63 craft profit: the setting off = the old numbers; the totals never change", function()
	local X = W.start()
	local D1, D2 = setup(X)
	buy(X, D1 - 1, 963101, 10, 900)           -- materials bought on the auction house: spent
	sale(X, D1, 963100, 3, 6000, 300)
	sale(X, D2, 963100, 2, 4000, 200)
	X.LedgerForget()
	local on = X.LedgerItem("963100")
	local tOn = totals(X)
	T.check("on: profit counts the crafting cost", on.profit, 9500 - 2700)
	X.SetCraftProfit(false)
	local off = X.LedgerItem("963100")
	T.check("off: the setting", X.S().craftProfit, false)
	T.check("off: no crafting cost", off.craft, nil)
	T.check("off: the old profit", off.profit, 9500)
	T.check("off: X.CraftedCost gives nothing", X.CraftedCost("963100", {[D1] = 3}, 3, 0), nil)
	T.check("totals: the same either way", totals(X), tOn)
	local t = X.LedgerTotals()
	T.check("totals: income - spent - lost", t.profit, 9500 - 900)
	X.SetCraftProfit(true)
	T.check("on again", X.LedgerItem("963100").profit, 6800)
	T.check("totals: still the same", totals(X), tOn)
	-- flips are purchase + sale pairs: not touched
	T.check("no flips of the flask", #X.LedgerFlips(), 0)
	-- the tick box in Settings
	if not X.UI.Frame() or not X.UI.Frame():IsShown() then X.UI.Toggle() end
	X.UI.Open("scan")
	W.advance(1)
	local p = X.UI.tabs.scan.panel
	local box = W.findButton("Profit per item: count crafted items at their crafting cost", p)
	T.ok("the tick box, ticked", box and box:GetChecked())
	local tip = box and tipOf(box) or ""
	T.ok("its hover: totals never take crafting costs off", has(tip, "never take crafting costs off"), tip)
	if box then box:Click() end
	W.advance(0.5)
	T.check("unticked: the setting off", X.S().craftProfit, false)
	T.check("unticked: the old numbers", X.LedgerItem("963100").profit, 9500)
	if box then box:Click() end
	W.advance(0.5)
	T.check("ticked again", X.LedgerItem("963100").profit, 6800)
end)

T.scene("63 craft profit: the hover texts - Best sellers, Your items, Overview, item page, What changed", function()
	local X = W.start()
	local D1, D2 = setup(X)
	sale(X, D1, 963100, 3, 6000, 300)
	sale(X, D2, 963100, 2, 4000, 200)
	price(X, 963200, D1, 5000, "Test Loot")
	sale(X, D1, 963200, 2, 10000)
	X.SetWatched("963100", true)
	X.LedgerForget()
	X.Fire("XNAH_LEDGER")
	if not X.UI.Frame() or not X.UI.Frame():IsShown() then X.UI.Toggle() end
	X.UI.Open("gold")
	W.advance(2)
	local p = X.UI.tabs.gold.panel
	W.click("Best sellers", p)
	W.advance(0.5)
	local tbl = p.views.items.tbl
	local col
	for i, c in ipairs(tbl.columns) do if c[1] == "Profit" then col = i end end
	local tip = col and tipOf(tbl.headerButtons[col]) or ""
	T.ok("Profit column hover", has(tip, "crafted items you sell are counted at their crafting cost (from material prices) for the units you did not buy"), tip)
	T.ok("Profit column hover: the totals differ", has(tip, "Overview totals do not take crafting costs off"), tip)
	local cc
	for i, c in ipairs(tbl.columns) do if c[1] == "Craft cost" then cc = i end end
	T.ok("Craft cost column", cc ~= nil)
	local rowF, loot
	for i, r in ipairs(tbl.items) do
		if r.key == "963100" then rowF = tbl.rows[i - (tbl.offset or 0)] end
		if r.key == "963200" then loot = tbl.rows[i - (tbl.offset or 0)] end
	end
	T.ok("the crafted row: profit marked", rowF and has(rowF.cols[col].text, "+68s") and rowF.cols[col].text:find("*", 1, true), rowF and rowF.cols[col].text)
	T.ok("the crafted row: the crafting cost each", rowF and has(W.plain(rowF.cols[cc].text), "5s 40c"), rowF and rowF.cols[cc].text)
	T.ok("the looted row: no mark", loot and not loot.cols[col].text:find("*", 1, true), loot and loot.cols[col].text)
	local rt = rowF and tipOf(rowF) or ""
	T.ok("the crafted row's hover", has(rt, "includes crafting cost: 5 crafted x 5s 40c each"), rt)
	rt = loot and tipOf(loot) or ""
	T.ok("the looted row's hover: nothing about crafting", not has(rt, "crafting cost"), rt)
	-- Your items
	W.click("Your items", p)
	W.advance(0.5)
	local yi = p.views.results.tbl
	local pc
	for i, c in ipairs(yi.columns) do if c[1] == "Total profit" then pc = i end end
	tip = tipOf(yi.headerButtons[pc])
	T.ok("Your items: Total profit hover", has(tip, "crafted items you sell are counted at their crafting cost"), tip)
	local yr
	for i, r in ipairs(yi.items) do if r.key == "963100" then yr = yi.rows[i - (yi.offset or 0)] end end
	T.ok("Your items: marked", yr and yr.cols[pc].text:find("*", 1, true), yr and yr.cols[pc].text)
	T.ok("Your items: row hover", yr and has(tipOf(yr), "5 crafted x 5s 40c each"))
	-- Overview: the Profit line says the totals do not take crafting costs off
	W.click("Overview", p)
	W.advance(0.5)
	local found
	W.walk(p, function(f)
		if not found and f.scripts and f.scripts.OnEnter and f:IsVisible() then
			local t = tipOf(f)
			if has(t, "Income minus spent") then found = t end
		end
	end)
	T.ok("Overview Profit line: not the same as per item", has(found, "Crafting costs are not taken off here"), found)
	T.ok("tile Profit this week: says so too", has(tipOf(p.tiles[3]), "Crafting costs are not taken off here"))
	-- the setting off: the hover says the old way
	X.SetCraftProfit(false)
	W.advance(0.5)
	W.click("Best sellers", p)
	W.advance(0.5)
	tip = tipOf(tbl.headerButtons[col])
	T.ok("off: the column hover", has(tip, "farmed or crafted cost nothing here"), tip)
	for i, r in ipairs(tbl.items) do
		if r.key == "963100" then rowF = tbl.rows[i - (tbl.offset or 0)] end
	end
	T.ok("off: no mark, the old profit", rowF and has(rowF.cols[col].text, "+95s") and not rowF.cols[col].text:find("*", 1, true),
		rowF and rowF.cols[col].text)
	X.SetCraftProfit(true)
	-- What changed: Your profit of a tracked item
	local r = X.TrendsTrackedRow("963100", 1, X.Items(), X.Now() - 7 * DAY)
	T.check("What changed: the same profit", r.profit, 6800)
	T.ok("What changed: the crafted cost kept for the hover", r.craft and r.craft.priced == 5)
	-- the item page: the mark on Your profit and the box hover
	X.UI.ShowItem("963100")
	W.advance(1)
	local box = X.UI.tabs.items.panel.craftBox
	local shown = box and W.screen(box) or ""
	T.ok("item page: Your profit marked", has(shown, "+68s") and shown:find("+68s*", 1, true), shown)
	T.ok("item page: box hover", box and has(tipOf(box), "includes crafting cost: 5 crafted"))
end)

T.scene("63 craft profit: quick on many sales - cached until new prices", function()
	local X = W.start()
	local today = X.Day()
	-- 40 crafted items, 300 sales over 30 days, reagents priced every day
	for d = 30, 0, -1 do
		price(X, 963101, today - d, 100 + d)
		price(X, 963102, today - d, 300)
	end
	for i = 0, 39 do
		recipe(X, 964000 + i, 965000 + i, "Test Thing " .. i, {{963101, 1 + i % 3}, {963102, 1}})
		price(X, 965000 + i, today - 1, 5000, "Test Thing " .. i)
	end
	for i = 0, 39 do know(X, "Some Alt", 964000 + i) end
	for s = 1, 300 do sale(X, today - s % 30, 965000 + s % 40, 1 + s % 5, 4000) end
	X.Fire("XNAH_PRICES")
	X.LedgerForget()
	local t0 = os.clock()
	local rows = X.LedgerByItem()
	local first = os.clock() - t0
	t0 = os.clock()
	X.LedgerByItem()
	local again = os.clock() - t0
	local n = 0
	for _, r in ipairs(rows) do if r.craft and r.craft.priced > 0 then n = n + 1 end end
	T.check("every crafted item counted", n, 40)
	T.note(string.format("craft profit: 300 sales of 40 crafted items: first %.0f ms, again %.0f ms (stand-in)", first * 1000, again * 1000))
	T.ok("cached: the second look is quicker", again <= first)
end)
