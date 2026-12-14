-- XNAH test scenes, part 61: Track ingredients (Craft.lua X.IngredientsPlan / X.TrackIngredients, the button on the
-- Crafting page, the item menu entry) - every reagent of a recipe onto the one tracked list; a crafted reagent brings
-- the materials of the recipe the crafting cost picks, 3 levels deep with the cycle guard; vendor items left out;
-- items already tracked skipped; new items at the end in recipe order; the chat line. Every scene title starts with
-- "61" (node tools/test.js 61).

local function has(text, part) return type(text) == "string" and text:find(part, 1, true) ~= nil end
-- made-up items (IDs no built-in recipe uses) with a name and an auction house price
local function item(X, id, name, price)
	X.Record(tostring(id), X.Now(), price or 100, price or 100, 20, 3, name, 1)
end
-- (every recipe of a scene is made before the first look-up: the "made by" index is built once, Craft.lua)
local function recipe(X, rid, out, name, reagents, n)
	X.db.recipes[rid] = {name = name, out = out, n = n or 1, r = reagents, prof = "Blacksmithing"}
end
local function order(X) return table.concat(X.WatchOrder(), ",") end
local function keys(list) return table.concat(list or {}, ",") end
local function items(X) return X.UI.tabs.items.panel end
local function openMenu()
	for _, f in ipairs(W.frames) do
		if f.strata == "FULLSCREEN_DIALOG" and f:IsVisible() then return f end
	end
end

T.scene("61 track ingredients: plain reagents, the chat line, a second press adds nothing", function()
	local X = W.start()
	item(X, 960100, "Big Sword", 50000)
	item(X, 960101, "Steel Bar", 500)
	item(X, 960102, "Gem", 900)
	item(X, 960103, "Strap", 300)
	recipe(X, 961000, 960100, "Big Sword", {{960101, 4}, {960102, 1}, {960103, 2}})
	local searches = #W.searches
	local added, plan = X.TrackIngredients(961000)
	T.check("three added, recipe order", keys(added), "960101,960102,960103")
	T.check("on the tracked list in that order", order(X), "960101,960102,960103")
	T.ok("tracked", X.Watched("960101") and X.Watched("960102") and X.Watched("960103"))
	T.ok("the made item itself is not tracked", not X.Watched("960100"))
	T.check("chat line", W.lastSaid(), "XNAH Tracked 3 ingredients of Big Sword.")
	T.check("plan: the name", plan and plan.name, "Big Sword")
	T.check("no auction house search sent", #W.searches, searches)
	-- again: nothing new, nothing changed
	local before = order(X)
	added = X.TrackIngredients(961000)
	T.check("second press: nothing added", #added, 0)
	T.check("second press: order unchanged", order(X), before)
	T.check("second press: says so", W.lastSaid(), "XNAH Nothing new to track for Big Sword: all 3 ingredients are already tracked.")
	-- one ingredient
	item(X, 960110, "Small Thing", 100)
	recipe(X, 961001, 960110, "Small Thing", {{960111, 1}})
	X.TrackIngredients(961001)
	T.check("one ingredient: singular", W.lastSaid(), "XNAH Tracked 1 ingredient of Small Thing.")
	X.TrackIngredients(961001)
	T.check("one ingredient tracked already", W.lastSaid(), "XNAH Nothing new to track for Small Thing: its ingredient is already tracked.")
end)

T.scene("61 track ingredients: a crafted reagent brings its materials, right after it; the order", function()
	local X = W.start()
	item(X, 960200, "Blade", 90000)
	item(X, 960201, "Hilt", 800)
	item(X, 960202, "Flask", 5000)  -- crafted
	item(X, 960203, "Herb A", 300)
	item(X, 960204, "Herb B", 200)
	item(X, 960205, "Leather", 700)
	item(X, 960206, "Old Tracked", 10)
	item(X, 960207, "Other Tracked", 10)
	recipe(X, 962000, 960200, "Blade", {{960201, 1}, {960202, 2}, {960205, 4}})
	recipe(X, 962001, 960202, "Flask", {{960203, 3}, {960204, 1}})
	-- several recipes make a reagent: the one the crafting cost picks (cheapest)
	item(X, 960300, "Axe", 90000)
	item(X, 960301, "Head", 5000)
	item(X, 960302, "Dear Ore", 1000)
	item(X, 960303, "Cheap Ore", 10)
	recipe(X, 963000, 960300, "Axe", {{960301, 1}})
	recipe(X, 963001, 960301, "Head the dear way", {{960302, 2}})
	recipe(X, 963002, 960301, "Head the cheap way", {{960303, 2}})
	X.SetWatched("960206", true)
	X.SetWatched("960207", true)
	local added = X.TrackIngredients(962000)
	T.check("crafted reagent followed by its materials, then the rest", keys(added), "960201,960202,960203,960204,960205")
	T.check("new items at the end of your order", order(X), "960206,960207,960201,960202,960203,960204,960205")
	T.check("chat counts materials too", W.lastSaid(), "XNAH Tracked 5 ingredients of Blade.")
	local plan = X.IngredientsPlan(963000)
	T.check("cheapest recipe's materials", plan and (plan.list[1].via .. ":" .. plan.list[2].key), "963002:960303")
	T.check("only those", plan and #plan.list, 2)
	T.check("the crafting cost picks the same", select(2, X.CraftCost(960301)), 963002)
end)

T.scene("61 track ingredients: 3 levels deep, and the cycle guard", function()
	local X = W.start()
	-- Top <- L1 <- L2 <- L3 <- L4 <- L5: items at depth 0-2 are opened up (as the crafting cost goes), L4 is the last
	for i = 0, 5 do item(X, 960400 + i, "Level " .. i, 1000 - i * 100) end
	for i = 0, 4 do recipe(X, 964000 + i, 960400 + i, "Make level " .. i, {{960401 + i, 1}}) end
	-- a cycle: Ring <- Band; Band <- Wire + Ring; Wire <- Band
	item(X, 960500, "Ring", 5000)
	item(X, 960501, "Band", 500)
	item(X, 960502, "Wire", 50)
	recipe(X, 965000, 960500, "Ring", {{960501, 1}})
	recipe(X, 965001, 960501, "Band", {{960502, 2}, {960500, 1}})
	recipe(X, 965002, 960502, "Wire", {{960501, 1}})
	-- the same material in two places is added once
	item(X, 960600, "Helm", 9000)
	item(X, 960601, "Plate", 900)
	item(X, 960602, "Rivet", 9)
	recipe(X, 966000, 960600, "Helm", {{960601, 2}, {960602, 4}})
	recipe(X, 966001, 960601, "Plate", {{960602, 10}})
	local added = X.TrackIngredients(964000)
	T.check("three levels of recipes opened", keys(added), "960401,960402,960403,960404")
	T.ok("level 5 not reached", not X.Watched("960405"))
	added = X.TrackIngredients(965000)
	T.check("cycle: each item once, the made item never", keys(added), "960501,960502")
	T.ok("Ring not tracked", not X.Watched("960500"))
	added = X.TrackIngredients(966000)
	T.check("shared material once", keys(added), "960601,960602")
	-- a waiting-time craft (a transmute) that is the only recipe for a reagent: its materials come along (Xn, 2026-12-14)
	local plan = X.IngredientsPlan(27832) -- Sageblade (built-in list): Arcanite Bar is made only by a transmute
	local arcanite, after = nil, {}
	for i, e in ipairs(plan and plan.list or {}) do
		if e.id == 12360 then arcanite = i end
		if arcanite and i > arcanite and e.depth > plan.list[arcanite].depth then after[e.id] = true end
	end
	local a = arcanite and plan.list[arcanite]
	T.ok("Sageblade: Arcanite Bar listed", a ~= nil)
	T.check("Arcanite Bar: brings the transmute's materials", a and a.via, 17187)
	T.check("right after it: Thorium Bar", arcanite and plan.list[arcanite + 1] and plan.list[arcanite + 1].id, 12359)
	T.ok("and Arcane Crystal", after[12363])
	T.check("the crafting cost still leaves the transmute out", select(3, X.ReagentCost(12360)), nil)
	T.ok("Sageblade: Flask of Supreme Power brings its materials", (function()
		for i, e in ipairs(plan and plan.list or {}) do
			if e.id == 13512 then return e.via ~= nil and plan.list[i + 1] and plan.list[i + 1].depth == 1 end
		end
	end)())
end)

T.scene("61 track ingredients: a waiting-time craft brings its materials only when no other recipe makes the item", function()
	local X = W.start()
	-- Rod <- 2 Glow Bar; Glow Bar is made only by a waiting-time craft (Arcanite Bar style) from Crystal + Bar
	item(X, 964100, "Rod", 90000)
	item(X, 964101, "Glow Bar", 5000)
	item(X, 964102, "Crystal", 10)
	item(X, 964103, "Plain Bar", 10)
	recipe(X, 974100, 964100, "Rod", {{964101, 2}})
	recipe(X, 974101, 964101, "Glow Bar", {{964102, 1}, {964103, 1}})
	-- Staff <- Moon Bar; Moon Bar: a cheap waiting-time craft (from Crystal) and a dear normal one (from Dear Dust)
	item(X, 964200, "Staff", 90000)
	item(X, 964201, "Moon Bar", 5000)
	item(X, 964202, "Dear Dust", 3000)
	recipe(X, 974200, 964200, "Staff", {{964201, 1}})
	recipe(X, 974201, 964201, "Moon Bar the slow way", {{964102, 1}})
	recipe(X, 974202, 964201, "Moon Bar the normal way", {{964202, 1}})
	X.CRAFT_COOLDOWNS[974101] = 47
	X.CRAFT_COOLDOWNS[974201] = 23
	local cost, miss = X.RecipeCost(974100)
	local glow, glowHow, glowVia = X.ReagentCost(964101)
	local plan = X.IngredientsPlan(974100)
	T.check("waiting-time only: its materials come along", plan and keys((function()
		local out = {}
		for _, e in ipairs(plan.list) do out[#out + 1] = e.key .. "@" .. e.depth end
		return out
	end)()), "964101@0,964102@1,964103@1")
	T.check("via the waiting-time recipe", plan and plan.list[1].via, 974101)
	T.check("crafting cost unchanged: the auction house price, not the craft", cost, 10000)
	T.check("crafting cost: nothing missing", miss, 0)
	T.check("Glow Bar's cost: the auction house", glow .. ":" .. glowHow .. ":" .. tostring(glowVia), "5000:ah:nil")
	local added = X.TrackIngredients(974100)
	T.check("tracked with its materials", keys(added), "964101,964102,964103")
	T.check("chat", W.lastSaid(), "XNAH Tracked 3 ingredients of Rod.")
	T.check("crafting cost after tracking: the same", (X.RecipeCost(974100)), 10000)
	T.check("the crafting list's cost: the same", (function()
		for _, row in ipairs(X.CraftList()) do if row.rid == 974100 then return row.cost end end
	end)(), 10000)
	-- a normal recipe exists: it is used, even when the waiting-time one is cheaper
	plan = X.IngredientsPlan(974200)
	T.check("normal recipe kept", plan and plan.list[1].via, 974202)
	T.check("its materials only", plan and (#plan.list .. ":" .. plan.list[2].key), "2:964202")
	T.check("the cost leaves the waiting-time craft out too", (X.RecipeCost(974200)), 3000)
	X.CRAFT_COOLDOWNS[974101], X.CRAFT_COOLDOWNS[974201] = nil, nil
	T.check("errors", #W.errors, 0)
end)

T.scene("61 track ingredients: already tracked skipped, vendor items left out", function()
	local X = W.start()
	item(X, 960700, "Shield", 40000)
	item(X, 960701, "Board", 400)
	item(X, 960702, "Nails", 50)
	item(X, 960703, "Paint", 300)    -- the vendor is cheaper
	item(X, 960704, "Glue", 100)     -- the auction house is cheaper
	recipe(X, 967000, 960700, "Shield", {{960701, 2}, {960702, 5}, {960705, 1}, {960703, 1}, {960704, 1}})
	-- only vendor items
	item(X, 960800, "Torch", 100)
	recipe(X, 968000, 960800, "Torch", {{960801, 1}, {960802, 1}})
	-- a vendor-bought reagent that could be crafted: left out with its materials
	item(X, 960900, "Lamp", 900)
	item(X, 960901, "Oil", 300)
	item(X, 960902, "Seed", 10)
	recipe(X, 969000, 960900, "Lamp", {{960901, 1}})
	recipe(X, 969001, 960901, "Oil", {{960902, 3}})
	X.db.vbuy[960705] = {p = 20}     -- only a vendor sells it (no auction house price)
	X.db.vbuy[960703] = {p = 200}
	X.db.vbuy[960704] = {p = 500}
	X.SetWatched("960702", true)
	X.SetWatchMax("960702", 4000)
	local added, plan = X.TrackIngredients(967000)
	T.check("vendor-only and vendor-cheaper left out", keys(added), "960701,960704")
	T.check("vendor items named in the plan", plan and keys(plan.vendor), "960705,960703")
	T.check("already tracked stays where it was", order(X), "960702,960701,960704")
	T.check("its highest buy price kept", X.WatchMax("960702"), 4000)
	T.ok("vendor items not tracked", not X.Watched("960705") and not X.Watched("960703"))
	T.check("chat line", W.lastSaid(), "XNAH Tracked 2 ingredients of Shield (1 was already tracked, 2 vendor items left out).")
	-- "buy from a vendor first" off: the crafting cost takes the auction house price, so the item is tracked
	X.S().vendorBuyFirst = false
	added = X.TrackIngredients(967000)
	T.check("setting off: the vendor-cheaper item with an AH price is tracked", keys(added), "960703")
	T.ok("vendor-only still left out", not X.Watched("960705"))
	X.S().vendorBuyFirst = true
	-- only vendor items
	X.db.vbuy[960801] = {p = 5}
	X.db.vbuy[960802] = {p = 5}
	local before = order(X)
	added = X.TrackIngredients(968000)
	T.check("only vendor items: nothing added", #added, 0)
	T.check("only vendor items: order unchanged", order(X), before)
	T.check("only vendor items: says so", W.lastSaid(), "XNAH Nothing to track for Torch: its ingredients come from a vendor, not the auction house.")
	-- a vendor-bought reagent that could be crafted: left out with its materials
	X.db.vbuy[960901] = {p = 100}
	added = X.TrackIngredients(969000)
	T.check("vendor reagent: neither it nor its materials", #added, 0)
	T.check("vendor reagent: said", W.lastSaid(), "XNAH Nothing to track for Lamp: its ingredient comes from a vendor, not the auction house.")
end)

T.scene("61 track ingredients: no limit on the list, a long recipe tree", function()
	local X = W.start()
	-- XNAH's tracked list has no size limit (X.WatchMax is the highest price to buy at, per item): everything goes on
	item(X, 961100, "Huge Thing", 1000000)
	local reagents, id = {}, 961101
	for i = 1, 12 do
		local part = id
		item(X, part, "Part " .. i, 1000)
		reagents[#reagents + 1] = {part, 1}
		local mats = {}
		for j = 1, 3 do
			id = id + 1
			item(X, id, "Material " .. i .. "-" .. j, 10)
			mats[#mats + 1] = {id, 2}
		end
		recipe(X, 971000 + i, part, "Make part " .. i, mats)
		id = id + 1
	end
	recipe(X, 971000, 961100, "Huge Thing", reagents)
	for i = 1, 30 do item(X, 962100 + i, "Old " .. i, 5) X.SetWatched(tostring(962100 + i), true) end
	X.SetWatchMax("962101", 77)
	local added = X.TrackIngredients(971000)
	T.check("all 48 added", #added, 48)
	T.check("the list holds them all", #X.WatchOrder(), 78)
	T.check("first new item right after the old ones", X.WatchOrder()[31], "961101")
	T.check("part 1's materials right after it", X.WatchOrder()[32] .. "," .. X.WatchOrder()[35], "961102,961105")
	T.check("old buy price kept", X.WatchMax("962101"), 77)
	T.check("chat", W.lastSaid(), "XNAH Tracked 48 ingredients of Huge Thing.")
end)

T.scene("61 track ingredients: no recipe, an unknown recipe, reagents with no item data", function()
	local X = W.start()
	X.SetWatched("2589", true)
	local before = order(X)
	local added, why = X.TrackIngredients(nil)
	T.check("no recipe: nothing", added, nil)
	T.check("no recipe: why", why, "unknown")
	T.check("no recipe: said", W.lastSaid(), "XNAH XNAH does not know the ingredients of that recipe, so nothing was tracked.")
	added = X.TrackIngredients(99999999)
	T.check("unknown recipe: nothing", added, nil)
	T.check("unknown recipe: order unchanged", order(X), before)
	X.db.recipes[973000] = {name = "Empty", out = 963000, n = 1, r = {}}
	T.check("a recipe with no reagents: nothing", (X.TrackIngredients(973000)), nil)
	-- reagents with no usable item ID are skipped and named; an ID the game has no data for is still tracked
	item(X, 963100, "Odd Thing", 500)
	X.db.recipes[973001] = {name = "Odd Thing", out = 963100, n = 1, r = {{0, 1}, {nil, 2}, {963101, 1}, "junk"}}
	local plan = X.IngredientsPlan(973001)
	T.check("bad reagents counted", plan and plan.bad, 3)
	added = X.TrackIngredients(973001)
	T.check("the good one tracked (no item data needed)", keys(added), "963101")
	T.check("said", W.lastSaid(), "XNAH Tracked 1 ingredient of Odd Thing (3 reagents with no item data skipped).")
	X.db.recipes[973002] = {name = "Nothing Real", out = 963200, n = 1, r = {{0, 1}}}
	added = X.TrackIngredients(973002)
	T.check("only bad reagents: nothing", #added, 0)
	T.ok("only bad reagents: said", has(W.lastSaid(), "no item data for its reagents"), W.lastSaid())
	T.check("errors", #W.errors, 0)
end)

T.scene("61 track ingredients: the Crafting page button and the item menu", function()
	local X = W.start()
	item(X, 960200, "Blade", 90000)
	item(X, 960201, "Hilt", 800)
	item(X, 960202, "Flask", 5000)
	item(X, 960203, "Herb A", 300)
	recipe(X, 962000, 960200, "Blade", {{960201, 1}, {960202, 2}})
	recipe(X, 962001, 960202, "Flask", {{960203, 3}})
	X.UI.Toggle()
	X.UI.ShowItem("960200")
	W.advance(0.3)
	W.click("Crafting", items(X))
	W.advance(0.3)
	local page = items(X).pages.frames.craft
	local b = page.track
	T.ok("the button shows", b and b:IsVisible())
	T.check("its recipe = the one in the picker", b and b.rid, page.pick.rid)
	T.check("its label", b and W.plain(W.buttonText(b)), "Track ingredients")
	W.hover(b)
	local tip = W.plain(W.tipText(W.env.GameTooltip.lines))
	W.unhover(b)
	T.ok("hover: what it does", has(tip, "tracked list") and has(tip, "can itself be crafted comes with the materials"), tip)
	T.ok("hover: vendor items", has(tip, "vendor are left out"), tip)
	T.ok("hover: how many now", has(tip, "Adds 3 items now"), tip)
	W.click("Track ingredients", page)
	W.advance(0.3)
	T.check("clicked: tracked", order(X), "960201,960202,960203")
	T.check("clicked: chat", W.lastSaid(), "XNAH Tracked 3 ingredients of Blade.")
	W.hover(b)
	tip = W.plain(W.tipText(W.env.GameTooltip.lines))
	W.unhover(b)
	T.ok("hover after: nothing new", has(tip, "Nothing new to add"), tip)
	-- an item no recipe makes: no button
	X.UI.ShowItem("960203")
	W.advance(0.3)
	T.ok("no recipe: no button", not b:IsVisible())
	-- the item menu: the entry only for an item a recipe makes
	X.UI.ItemMenu(X.UI.Frame(), "960203")
	local menu = openMenu()
	T.ok("menu: no entry without a recipe", menu and not has(W.screen(menu), "Track ingredients"), menu and W.screen(menu))
	X.K.CloseMenu()
	X.SetWatched("960201", false)
	X.SetWatched("960203", false)
	X.UI.ItemMenu(X.UI.Frame(), "960200")
	menu = openMenu()
	T.ok("menu: the entry", menu and has(W.screen(menu), "Track ingredients"), menu and W.screen(menu))
	if menu then W.click("Track ingredients", menu) end
	W.advance(0.3)
	T.check("menu: tracked again at the end", order(X), "960202,960201,960203")
	T.check("menu: chat", W.lastSaid(), "XNAH Tracked 2 ingredients of Blade (1 was already tracked).")
	T.check("errors", #W.errors, 0)
end)
