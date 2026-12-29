-- Saved data, price history and the numbers worked out from it.
--
-- XNAHDB = {
--   v = 2 (the file's form: item records and shape entries as lists, SaveFormat.lua; 1 = records only), settings = {...},
--   realms = {["Realm <id>"] = {items = {[key] = item}, scans = {scan, ...} (oldest first, the last X.MAX_SCANS),
--     lastFull = t (when the last full scan was finished and saved), scanNext = t (when the next one may be tried, Scan.lua),
--     notes = {[day] = {t, x}} (your notes on the graphs, GraphNotes.lua)}},
--     scan = {t, kind ("full" or what a search scan was for), items, auctions, secs (how long it took), skipped,
--       full scans also: value (copper: each item's market value x how many are listed; up to v0.23.2 "gold" = every
--       buyout added up, not used any more), noLink (auctions that came without an item link), units (how many items were
--       listed), sellers (different sellers, only when the game gives seller names in the full scan - on Forever it
--       does not, so it stays empty)}
--   vsell = {[itemID] = copper}      what a vendor pays for one (the game's sell price, cached for every item seen)
--   vbuy  = {[itemID] = {p = copper per one, lim = true if limited stock, at = t, from = "NPC name"}}
--   recipes = {[recipeID] = see Craft.lua}
--   watch = {[key] = true}          the watch list (starred items)
--   watchOrder = {key, ...}         your order of the tracked list (dragged in the Items view; X.WatchOrder)
--   lastRealm = key                 the realm of last time: "Realm <id>", or the first name used where the game gives no number
--   cleanup = 3                     the saved data of features taken out was deleted (X.CleanRemoved)
--   bonusSplit = 1, bonusSplitReport = {counts}, bonusLedger = true   the random-bonus split was done (X.CleanBonuses,
--     end of this file); realms[...].bonusNames = {[key] = true} records whose names still wait for the game
--   bonusEndings = {[ending] = family}  Wrath / Protection name endings learned in a game in another language
-- }
-- An item key is the item ID as text ("2589"), or "id:family" for gear with an "of ... Wrath" / "of ... Protection"
-- random bonus ("13409:14340", "of Shadow Wrath"): those sell for very different prices. Every other random bonus
-- (of the Bear ...) is kept in the plain record (X.KeyFromLink / X.KeyOfItemKey).
-- item = {id = 2589, n = "Linen Cloth", q = 1, cur = {t, min, mkt, qty, auc}, h = "scan points", d = "day points",
--   sh = "seller points", pw = "weekday x time-of-day grid"}
--   h: one point per scan, kept `keepScanDays` days:  "t,min,mkt,qty,auc;..."  (t in minutes, all numbers in base 36)
--   d: one point per day, kept `keepDays` days:       "day,min,mkt,qty,n;..." (lowest min, average mkt and qty, n scans)
--   sh: one point per day, kept `keepDays` days:      "day,sellers,top,undercuts,name;..." (X.SellerHistory, below)
--   pw: the Patterns grid (Patterns.lua): "e,t,b,v;cell;..." (42 cells: 7 weekdays x 6 times of the day), kept only for
--       items you track or looked at in the last 60 days
local ADDON, X = ...

X.DEFAULTS = {
	cut = 5,            -- % the auction house keeps of a sale
	source = "mkt",     -- price used for costs and values: min, mkt, avg7, avg30
	keepScanDays = 7,   -- every scan point is kept this long, then only the day's summary
	keepDays = 365,     -- day summaries are kept this long (after 60 days one per week)
	staleHours = 72,    -- a price older than this is shown dimmed and not used for flips
	tooltip = true, tipVendor = true, tipCraft = true, tipHistory = true, tipStack = true,
	minSamples = 3,     -- trends (rising, falling, short supply, flooded) need this many days of history
	vendorBuyFirst = true, -- crafting: buy a reagent from a vendor when that is cheaper than the auction house
	debug = false,
	minimap = {angle = 200, hide = false},
	scanOnOpen = false, -- start a full scan by itself when the auction house opens (and the server allows one)
}

-- a file of the addon adds its own settings: X.Default("key", value) at load time (before the saved data is read)
function X.Default(key, value)
	if X.DEFAULTS[key] == nil then X.DEFAULTS[key] = value end
	if X.db and X.db.settings[key] == nil then X.db.settings[key] = X.Copy(value) end
end

-- [[ saved data ]]
function X.InitDB()
	XNAHDB = XNAHDB or {}
	local db = XNAHDB
	db.v = db.v or 1
	db.settings = db.settings or {}
	-- (after v0.17.0 the green part of the Trends filter got a tick box of its own, trendsTrashGreens: whoever had the
	-- whole filter off keeps every green item in)
	if db.settings.trendsFilter == false and db.settings.trendsTrashGreens == nil then db.settings.trendsTrashGreens = false end
	for k, v in pairs(X.DEFAULTS) do
		if db.settings[k] == nil then db.settings[k] = X.Copy(v) end
	end
	db.realms = db.realms or {}
	-- the saved file keeps item records and market shape entries as short lists of their values (SaveFormat.lua):
	-- records again here, before anything reads them
	if X.SaveUnpackDB then X.SaveUnpackDB(db) end
	db.vsell = db.vsell or {}
	db.vbuy = db.vbuy or {}
	db.recipes = db.recipes or {}
	db.watch = db.watch or {}
	-- names saved empty by v0.1.0 (items the game had not loaded): asked for again
	for _, r in pairs(db.realms) do
		for _, it in pairs(r.items or {}) do if it.n == "" then it.n = nil end end
	end
	X.db = db
	X.CleanRemoved(db)
	X.CleanBonuses(db) -- only Wrath / Protection bonuses have records of their own (the end of this file)
	-- sales read twice, net worth points that counted auctions already gone, old auction lists (WorthRules.lua): the
	-- first time and after Sync accounts / Load data (its stamp); what it changed is told in chat after the login
	local rep, ran = X.WorthSalesClean(db, X.Now())
	if ran and rep then
		local keep = {t = X.Now()}
		for _, f in ipairs({"sales", "salesMoney", "buys", "buysMoney", "points", "pointsMoney", "lotUnits", "postUnits"}) do
			keep[f] = rep[f]
		end
		db.worthCleanReport = keep
		if (rep.sales or 0) + (rep.buys or 0) + (rep.points or 0) > 0 then X.worthCleanNews = keep end
	end
end

-- [[ after v0.8.1 XNAH became a price and analysis addon ]] once per CLEANUP number: the saved bits that only the removed
-- pages and helpers used go (shopping lists, crafting queue, posting rules, the sniper, strategies, the guide, the Home page,
-- Open all mail, the Next step key, the bar on the auction house window). Prices, history, the watch list (with its highest
-- prices), the ledger, your characters, recipes and the settings still used are never touched. When something more is
-- taken out, add it to the lists and raise CLEANUP by one: it then runs once more (running it again is harmless - it only
-- deletes what is no longer used).
local REMOVED_DATA = {"shop", "queue", "onWay", "strategies", "postRules", "sellTick", "sellList", "mailLast", "guideSeen"}
local REMOVED_SETTINGS = {"guideAtLogin", "homeFirst", "homeScanHours", "mailButton", "postFloor", "postCeiling",
	"postUndercut", "postDuration", "routineCancel", "snipeWait", "snipeSound", "alertSound", "buyView", "shopList",
	"dealSpeedHide", "dealSpeedMin", "craftView", "craftProf", "craftMine", "dealsHidden", "strategySel", "ahBar",
	"dealPct", "dealMinProfit", "oppsFilter"}
local REMOVED_PAGES = {home = true, buy = true, sell = true, craft = true, deals = true, strategies = true, opps = true}
-- 1: v0.8.1 to the analysis addon; 2: the auction house bar (ahBar); 3: the Opportunities view (opps, its filters and
-- the "far under usual" settings)
local CLEANUP = 3
function X.CleanRemoved(db)
	if (db.cleanup or 0) >= CLEANUP then return end
	for _, k in ipairs(REMOVED_DATA) do db[k] = nil end
	local s = db.settings
	for _, k in ipairs(REMOVED_SETTINGS) do s[k] = nil end
	if REMOVED_PAGES[s.tab] then s.tab = nil end
	-- remembered sorting of the lists on those pages ("buy:1" = page buy, first list)
	if type(s.sorts) == "table" then
		for k in pairs(s.sorts) do
			local page = type(k) == "string" and k:match("^([^:]+):")
			if page and REMOVED_PAGES[page] then s.sorts[k] = nil end
		end
	end
	db.cleanup = CLEANUP
end
function X.S()
	return X.db.settings
end
-- the auction house is per realm - one for both factions (Xn, 2026-11-21: "horde and alliance are the same auction
-- house. forever is based off of the retail client"). Up to v0.7.1 XNAH kept a set per faction ("Realm 6946-Alliance");
-- X.MigrateRealms joins those into one.
-- On Forever GetRealmName() gives the name of the server SHARD you landed on ("CAMWOW EU5 Realm 4 PvP"), which
-- changes from login to login; the realm itself is the number GetRealmID() gives. So the key is "Realm 6946" (the
-- realm name only where there is no ID).
-- Xn, 2026-11-22: "auction house data gets wiped when i update the addon". It was not wiped: right at login the game
-- sometimes does not know the realm yet (GetRealmID 0, GetRealmName ""), and XNAH filed new scans under a blank realm
-- name ("" / "-Alliance"), so the history looked empty. Now a realm the game does not give yet is never blank: the
-- realm of last time (XNAHDB.lastRealm), else the realm in the saved data with the newest scan; the game is asked again
-- a little later (Core.lua) and anything filed under a guess or a blank name is joined in (X.MigrateRealms).
local function realmID()
	local id = GetRealmID and X.Try(GetRealmID)
	if type(id) == "number" and id > 0 then return id end
	return nil
end
X.RealmID = realmID
-- the "Realm <id>" key in the saved data with the newest full scan (the most items when none has one)
function X.GuessRealmKey()
	local best, bestT, bestN
	for k, r in pairs(X.db and X.db.realms or {}) do
		local id = type(k) == "string" and k:match("^Realm (%d+)")
		if id and type(r) == "table" then
			local t = r.lastFull or 0
			local n = 0
			for _ in pairs(r.items or {}) do n = n + 1 if n > 50 then break end end
			if not best or t > bestT or (t == bestT and n > bestN) then best, bestT, bestN = "Realm " .. id, t, n end
		end
	end
	return best
end
-- "All my characters are on one realm" (on by default; Xn, 2026-11-22: one realm, and the game once gave another
-- realm number - 6940 instead of 6946 - which split the prices): the first realm XNAH was sure of stays the key
X.Default("oneRealm", true)
function X.RealmKey()
	local id = realmID()
	local one = X.db and X.db.settings and X.db.settings.oneRealm
	local last = X.db and type(X.db.lastRealm) == "string" and X.db.lastRealm ~= "" and X.db.lastRealm or nil
	local numbered = last and last:find("^Realm %d") ~= nil
	if one and numbered then return last, id ~= nil end
	if id then return "Realm " .. id, true end
	if numbered then return last, false end
	local guess = X.GuessRealmKey()
	if guess then return guess, false end
	-- the game gives no realm number at all: the name, which may be blank or another one at each login. With one realm:
	-- the first name used stays (X.MigrateRealms remembers it and joins the others in)
	if one and last then return last, false end
	local name = one and X.FirstNamedRealm() or X.Plain(GetRealmName and GetRealmName())
	if name and name ~= "" then return name, false end
	return "Realm ?", false
end
-- a realm key that is not a name: blank, "Realm ?", or only a faction
local function blankKey(k)
	return type(k) ~= "string" or k == "" or k == "-Alliance" or k == "-Horde" or k:find("^Realm %?") ~= nil
end
-- the realm in the saved data kept under a name (no number) with the newest full scan, then the most items; none: the
-- name the game gives now
function X.FirstNamedRealm()
	local best, bestT, bestN
	for k, r in pairs(X.db and X.db.realms or {}) do
		if type(r) == "table" and not blankKey(k) and not k:find("^Realm %d") then
			local t, n = r.lastFull or 0, 0
			for _ in pairs(r.items or {}) do n = n + 1 end
			if not best or t > bestT or (t == bestT and (n > bestN or (n == bestN and k < best))) then best, bestT, bestN = k, t, n end
		end
	end
	return best or X.Plain(GetRealmName and GetRealmName())
end

-- one realm's saved data into another: newest price per item, ledgers and scan lists joined, the rest filled in
local function joinRealm(to, r)
	to.items = to.items or {}
	-- both histories of an item are kept (not just the copy with the newest price: that lost history - Xn, 2026-11-22)
	for k, it in pairs(r.items or {}) do to.items[k] = X.MergeItem(to.items[k], it) end
	to.scans = to.scans or {}
	for _, sc in ipairs(r.scans or {}) do to.scans[#to.scans + 1] = sc end
	table.sort(to.scans, function(x, y) return (x.t or 0) < (y.t or 0) end)
	while #to.scans > (X.MAX_SCANS or 500) do table.remove(to.scans, 1) end
	if r.lastFull and (not to.lastFull or r.lastFull > to.lastFull) then to.lastFull = r.lastFull end
	-- (when the next full scan may be tried: the wait of the later one)
	if to.scanNext or r.scanNext then
		local function nextOf(x) return x.scanNext or 0 end
		to.scanNext = math.max(nextOf(to), nextOf(r))
	end
	if r.ledger then
		to.ledger = to.ledger or {}
		for kind, list in pairs(r.ledger) do
			if type(list) == "table" then
				to.ledger[kind] = to.ledger[kind] or {}
				for k2, e in pairs(list) do
					if type(k2) == "number" then table.insert(to.ledger[kind], e) else to.ledger[kind][k2] = e end
				end
				if #to.ledger[kind] > 0 and type(to.ledger[kind][1]) == "table" then
					table.sort(to.ledger[kind], function(x, y) return (x.t or 0) < (y.t or 0) end)
				end
			elseif (kind == "postsSince" or kind == "depSince") and type(list) == "number" then -- (noted since: the earlier one)
				to.ledger[kind] = math.min(type(to.ledger[kind]) == "number" and to.ledger[kind] or list, list)
			elseif to.ledger[kind] == nil then
				to.ledger[kind] = list
			end
		end
	end
	-- each character's gold ("day,copper;..."): the characters of both, the days of both (a day in both: to's)
	if type(r.goldHist) == "table" and type(to.goldHist) == "table" then
		for c, text in pairs(r.goldHist) do
			local have = to.goldHist[c]
			if type(have) ~= "string" or have == "" then
				to.goldHist[c] = text
			elseif type(text) == "string" and text ~= have then
				local byDay, ds = {}, {}
				for _, s in ipairs({have, text}) do
					for p in s:gmatch("[^;]+") do
						local d = X.n36(p:match("^([^,]*)"))
						if d and not byDay[d] then byDay[d] = p ds[#ds + 1] = d end
					end
				end
				table.sort(ds)
				for i, d in ipairs(ds) do ds[i] = byDay[d] end
				to.goldHist[c] = table.concat(ds, ";")
			end
		end
	end
	-- gold notes per day and character (X.GoldNumbers, Ledger.lua), time at the auction house per day (Gold)
	if type(r.homeGold) == "table" then
		to.homeGold = to.homeGold or {}
		for day, chars in pairs(r.homeGold) do
			to.homeGold[day] = to.homeGold[day] or {}
			for c, v in pairs(chars) do if to.homeGold[day][c] == nil then to.homeGold[day][c] = v end end
		end
	end
	if type(r.ahTime) == "table" then
		to.ahTime = to.ahTime or {}
		for day, secs in pairs(r.ahTime) do to.ahTime[day] = (to.ahTime[day] or 0) + secs end
		if r.ahTimeFirst and (not to.ahTimeFirst or r.ahTimeFirst < to.ahTimeFirst) then to.ahTimeFirst = r.ahTimeFirst end
	end
	if X.MergeNotes then X.MergeNotes(to, r) end -- your notes on the graphs (GraphNotes.lua)
	for field, v in pairs(r) do
		if to[field] == nil then to[field] = v end
	end
end

-- data saved under older keys moves into the realm key: server shard names (v0.3.0 and older) and the per-faction
-- keys "Realm <id>-Alliance" / "Realm <id>-Horde" (up to v0.7.1)
function X.MigrateRealms(key)
	local db = X.db
	local id = key:match("^Realm (%d+)$")
	-- no realm number from the game: with one realm, every other name (and what was filed under none) joins the first
	-- one, which is remembered; without that setting realms stay apart. A number coming later joins it all as usual.
	if not id then
		if not X.S().oneRealm or blankKey(key) then return 0 end
		db.lastRealm = key
	end
	local function old(k)
		if not k or k == key then return false end
		if not id then return blankKey(k) or not k:find("^Realm %d") end
		if k:match("^Realm " .. id .. "%-") then return true end -- this realm, one faction
		if X.S().oneRealm and k:find("^Realm %d") then return true end -- one realm: every realm number is this realm
		if k == "Realm ?" or k:find("^Realm %?") then return true end -- filed before the game knew the realm
		return not k:find("^Realm %d") -- a server shard name, or a blank one ("" / "-Alliance": the game did not know)
	end
	local moved, factions = 0, 0
	local olds = {}
	for k in pairs(db.realms) do if old(k) then olds[#olds + 1] = k end end
	table.sort(olds)
	for _, k in ipairs(olds) do
		local r = db.realms[k]
		if db.realms[key] then joinRealm(db.realms[key], r) else db.realms[key] = r end
		db.realms[k] = nil
		if db.worthTotal and db.worthTotal[k] then
			-- net worth over time: the longer history stays (both factions' characters count from now on)
			local have = db.worthTotal[key]
			if not have or #db.worthTotal[k] > #have then db.worthTotal[key] = db.worthTotal[k] end
			db.worthTotal[k] = nil
		end
		moved = moved + 1
		if k:find("^Realm %d") then factions = factions + 1 end
	end
	-- characters (also those of other accounts after Sync accounts) follow
	for _, c in pairs(db.chars or {}) do
		if old(c.realm) then c.realm = key end
	end
	-- told a little after login, so the line is not lost among the login messages
	if moved > 0 then
		local text = factions > 0 and ("Alliance and Horde share one auction house: their prices, sales and characters are " ..
			"now joined under " .. key) or ("price data saved under " .. moved .. " other realm name" .. (moved > 1 and "s" or "") ..
			" (from logins where the game did not know the realm yet) joined under " .. key)
		if C_Timer then X.After(8, function() X.Print(text) end) else X.Print(text) end
	end
	return moved
end
function X.Realm(key)
	key = key or X.realmKey or X.RealmKey()
	local r = X.db.realms[key]
	if not r then
		r = {items = {}, scans = {}}
		X.db.realms[key] = r
	end
	return r
end
function X.Items()
	return X.Realm().items
end

-- [[ item keys ]]
-- [[ random bonuses: which ones get a record of their own ]] (Xn, 2026-12-03: "Split only Wrath + Protection")
-- Gear with a random bonus ("Tearfall Bracers of Shadow Wrath") gets a record of its own only for the "of ... Wrath"
-- and "of ... Protection" bonuses: key "id:family" ("13409:14340"). Every other bonus (of the Bear, of the Bandit, of
-- Shadow Resistance ...) goes into the item's plain record ("13409"), whichever way XNAH saw it (full scan, the game's
-- lists and searches, mails, bags, tooltips, Alt-click). The plain record of such an item carries the item's base name
-- ("Tearfall Bracers"), never the name of one bonus.
-- The family number is the itemSuffix of the game's item key (the same in every language). Forever's item LINKS do not
-- carry it: their bonus is a bonus ID further on, a different number for each strength of the bonus ("item:13409:929:
-- ::::::60:1490::1:1:13062:..." = of Shadow Wrath). So from a link the bonus is known by the end of the item's name -
-- the endings below are English; a game in another language learns its own from the auction house's lists, where the
-- item key says the family (X.LearnBonusEnding, saved in XNAHDB.bonusEndings).
-- Numbers read from Xn's saved prices 2026-12-03 (every named record with one of them ended with that bonus).
X.BONUS_SPLIT = {
	[14320] = "of Arcane Protection", [14321] = "of Fire Protection", [14322] = "of Frost Protection",
	[14323] = "of Nature Protection", [14324] = "of Shadow Protection",
	[14335] = "of Arcane Wrath", [14336] = "of Fiery Wrath", [14337] = "of Frozen Wrath", [14338] = "of Holy Wrath",
	[14339] = "of Nature's Wrath", [14340] = "of Shadow Wrath",
}
local GEAR_CLASS = {[2] = true, [4] = true} -- the game's item classes Weapon and Armor
-- a Wrath / Protection family number?
function X.SplitBonus(family)
	family = tonumber(family)
	return family ~= nil and X.BONUS_SPLIT[family] ~= nil
end
-- a weapon or a piece of armour (C_Item.GetItemInfoInstant: known without the item being loaded)
function X.IsGear(id)
	return id ~= nil and GEAR_CLASS[X.ItemGroup(id) or -1] == true
end
-- the item's own name without any bonus ("Tearfall Bracers"), only when the game has it loaded
function X.BaseName(id)
	if not id then return nil end
	local name = C_Item.GetItemNameByID and X.Plain(X.Try(C_Item.GetItemNameByID, id))
	if type(name) ~= "string" or name == "" then name = X.Plain(X.Try(C_Item.GetItemInfo, id)) end
	if type(name) ~= "string" or name == "" then return nil end
	return name
end
-- the endings and their family: {{ending, family}, ...} (English built in + learned), worked out once
local endingList, nameFamily
local function endings()
	if endingList then return endingList end
	endingList, nameFamily = {}, {}
	local have = {}
	for family, ending in pairs(X.BONUS_SPLIT) do endingList[#endingList + 1] = {ending, family} have[ending] = true end
	local learned = X.db and X.db.bonusEndings
	if type(learned) == "table" then
		for ending, family in pairs(learned) do
			if type(ending) == "string" and ending ~= "" and not have[ending] and X.SplitBonus(family) then
				endingList[#endingList + 1] = {ending, tonumber(family)}
			end
		end
	end
	return endingList
end
-- the Wrath / Protection family a full item name ends with ("Tearfall Bracers of Shadow Wrath" -> 14340), else nil
function X.BonusOfName(name)
	if type(name) ~= "string" or name == "" then return nil end
	local list = endings()
	local f = nameFamily[name]
	if f == nil then
		f = false
		for i = 1, #list do
			local e = list[i][1]
			if #name > #e + 1 and name:sub(-#e) == e and name:sub(-#e - 1, -#e - 1) == " " then f = list[i][2] break end
		end
		nameFamily[name] = f
	end
	return f or nil
end
-- the ending of a family in this game's language (the learned one first), for names put together by XNAH
function X.BonusEnding(family)
	family = tonumber(family)
	local learned = X.db and X.db.bonusEndings
	if type(learned) == "table" then
		for ending, f in pairs(learned) do if tonumber(f) == family then return ending end end
	end
	local locale = GetLocale and X.Try(GetLocale)
	if type(locale) == "string" and not locale:find("^en") then return nil end -- (the English ending in another language: no)
	return X.BONUS_SPLIT[family]
end
-- a full name of a Wrath / Protection item seen with its family number (the game's item key): its ending is learned
-- when it is not one XNAH knows (a game in another language). Needs the base name (loaded).
function X.LearnBonusEnding(id, family, name)
	if not X.SplitBonus(family) or type(name) ~= "string" or X.BonusOfName(name) then return false end
	local base = X.BaseName(id)
	if not base or #name <= #base + 1 or name:sub(1, #base + 1) ~= base .. " " then return false end
	X.db.bonusEndings = X.db.bonusEndings or {}
	X.db.bonusEndings[name:sub(#base + 2)] = tonumber(family)
	endingList, nameFamily = nil, nil
	return true
end
-- the bonus part of a Wrath / Protection item's name ("of Shadow Wrath"), else nil (no such bonus: the whole name is the
-- item's own). A record key "id:family" says it at once (X.BonusEnding; in another language before its ending is learned:
-- the name minus the base name). A plain key only for a weapon or armour whose name ends with a known ending AND whose
-- base name (the game's, loaded) is shorter - so fixed-name gear like "Gloves of Shadow Wrath" (its own name ends that
-- way, no bonus), "Elixir of the Owl" or "Scroll of Stamina" never get a bonus part. name = the name shown (optional).
function X.BonusPart(key, name)
	key = tostring(key)
	local id = X.KeyID(key)
	local family = key:match(":(%-?%d+)$")
	local function minusBase()
		local base = X.BaseName(id)
		if type(name) ~= "string" or not base or #name <= #base + 1 or name:sub(1, #base + 1) ~= base .. " " then return nil end
		return name:sub(#base + 2)
	end
	if family then
		if not X.SplitBonus(family) then return nil end
		local ending = X.BonusEnding(family)
		if ending then return ending end
		name = name or X.ItemName(key)
		return minusBase()
	end
	if not X.IsGear(id) then return nil end
	name = name or X.ItemName(key)
	if not X.BonusOfName(name) then return nil end
	return minusBase()
end
-- the key of the game's item key {itemID, itemSuffix}: "id:family" for Wrath / Protection, else the plain "id"
function X.KeyOfItemKey(itemKey)
	if type(itemKey) ~= "table" then return nil end
	local id = X.Plain(itemKey.itemID)
	if type(id) ~= "number" or id <= 0 then return nil end
	local suffix = tonumber(X.Plain(itemKey.itemSuffix))
	if suffix and X.SplitBonus(suffix) then return id .. ":" .. suffix end
	return tostring(id)
end
-- key from an item link: "id", or "id:family" for a Wrath / Protection bonus.
-- second result: true when the link is of a weapon / armour piece with a random bonus (its name then holds that bonus).
-- A link carries a bonus when it has bonus IDs (Forever) or the old suffix field is set; only then the name's ending
-- counts, and only for weapons and armour: "Elixir of the Owl" or a fixed-name "... of Shadow Wrath" piece (no bonus in
-- its link; or its own loaded name is the whole name) stays plain.
-- (hot: every full-scan row, bags, tooltips) only the link's 1st, 7th and 13th fields are read, by one pattern, no table
local F13 = "^([^:]*):[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:([^:]*):[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:([^:]*)"
local F7 = "^([^:]*):[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:([^:]*)"
function X.KeyFromLink(link)
	if type(link) ~= "string" then return nil end
	local body = link:match("item:([%-%d:]+)")
	if not body then return nil end
	local f1, f7, f13 = body:match(F13)
	if not f1 then
		f1, f7 = body:match(F7)
		if not f1 then f1 = body:match("^[^:]*") end
	end
	local id = tonumber(f1)
	if not id then return nil end
	local plain = tostring(id)
	local suffix = tonumber(f7 or "")
	if suffix == 0 then suffix = nil end
	if suffix and X.SplitBonus(suffix) then return id .. ":" .. suffix, true end
	local bonuses = tonumber(f13 or "")
	if not suffix and not (bonuses and bonuses > 0) then return plain, false end
	if not X.IsGear(id) then return plain, false end
	local name = link:match("|h%[(.-)%]|h")
	local family = X.BonusOfName(name)
	if family and X.BaseName(id) ~= name then return id .. ":" .. family, true end
	return plain, true
end
-- the key of a listing (a search row, your auction): by its item key when that names a Wrath / Protection family (the
-- same in every language), else by its link, else its item key
function X.KeyOfListing(link, itemKey)
	local k = X.KeyOfItemKey(itemKey)
	if k and k:find(":", 1, true) then return k end
	return X.KeyFromLink(link) or k
end
-- the name a record gets from a listing: a Wrath / Protection record ("id:family") its full name; the plain record of
-- gear with a random bonus its base name (never one bonus's name; nil while the game has not loaded it)
function X.RecordName(key, name, bonus)
	if not bonus or tostring(key):find(":", 1, true) then return name end
	return X.BaseName(X.KeyID(key))
end
function X.KeyID(key)
	return tonumber((tostring(key):match("^(%-?%d+)")))
end
function X.Item(key, create)
	local items = X.Items()
	local it = items[key]
	if not it and create then
		it = {id = X.KeyID(key)}
		items[key] = it
		-- a new random-bonus key: added to the index of X.SuffixKeys (when there is one for these items)
		if X.suffixIndex and X.suffixIndexOf == items and it.id and tostring(key):find(":", 1, true) then
			local list = X.suffixIndex[it.id]
			if not list then list = {} X.suffixIndex[it.id] = list end
			if not X.Contains(list, key) then list[#list + 1] = key end -- (a record removed and made again)
		end
	end
	return it
end
-- quality (rarity) checked with the game this session, per item ID: the full scan gives a wrong quality for items the
-- game had not loaded yet, so the game is asked again once per session
X.qualityOK = {}
function X.CheckQuality(it)
	if not it or not it.id or it.qk or X.qualityOK[it.id] or not C_Item.GetItemQualityByID then return end
	local q = X.Try(C_Item.GetItemQualityByID, it.id)
	if q then it.q, it.qk = q, 1 X.qualityOK[it.id] = true end
end
-- the random-bonus keys of an item ("15210:-19", ...): built in one pass per session (and again for another realm's
-- items, or after X.suffixIndex = nil: a slim down, a load, the bonus cleanup), cheap afterwards. A new "id:family"
-- record is added to it by X.Item; a key whose record went away may stay listed (users look the record up).
function X.SuffixKeys(id)
	local items = X.Items()
	if not X.suffixIndex or X.suffixIndexOf ~= items then
		local index = {}
		for key, it in pairs(items) do
			if it.id and key:find(":", 1, true) then
				index[it.id] = index[it.id] or {}
				table.insert(index[it.id], key)
			end
		end
		X.suffixIndex, X.suffixIndexOf = index, items
	end
	return X.suffixIndex[id]
end
-- quality from the colour of an item link (nil if none)
function X.QualityFromLink(link)
	local hex = type(link) == "string" and link:match("|c%x%x(%x%x%x%x%x%x)")
	if not hex then return nil end
	hex = hex:lower()
	for q = 0, 7 do if X.QUALITY_HEX[q] == hex then return q end end
	return nil
end
-- the item's name and quality, from the record or the game
-- items whose name XNAH showed as "item 1234" and is waiting for (X.NameLoaded refreshes the window for those)
X.nameWanted = {}
function X.ItemName(key)
	local it = X.Items()[key]
	if it and it.n and it.n ~= "" then
		X.CheckQuality(it)
		return it.n, it.q
	end
	local id = X.KeyID(key)
	local name, _, q = X.Try(C_Item.GetItemInfo, id)
	if name and name ~= "" then
		-- a Wrath / Protection record: the base name and its bonus ("Tearfall Bracers" + " of Shadow Wrath")
		local family = tostring(key):match(":(%-?%d+)$")
		if family then
			local ending = X.BonusEnding(family)
			if not ending then return name, q end -- (no name of its own saved: the base name is only shown)
			name = name .. " " .. ending
		end
		if it then it.n, it.q = name, q end
		return name, q
	end
	if id then X.nameWanted[id] = true end -- the game loads it now: the window refreshes when it has it (Scan.lua)
	local known = X.RECIPE_ITEMS and id and X.RECIPE_ITEMS[id]
	if known then
		local lq, lname = known:match("^(%d+);(.+)$")
		if lname then return lname, tonumber(lq) or 1 end
	end
	return "item " .. tostring(id), 1
end
function X.ItemText(key)
	local name, q = X.ItemName(key)
	return "|cff" .. (X.QUALITY_HEX[q or 1] or "ffffff") .. name .. "|r"
end
-- the game's vendor sell price (cached, so it is known while the item is not loaded)
function X.VendorSell(id)
	if not id then return nil end
	local v = X.db.vsell[id]
	if v then return v > 0 and v or nil end
	local name, _, _, _, _, _, _, _, _, _, sell = X.Try(C_Item.GetItemInfo, id)
	if name then
		X.db.vsell[id] = sell or 0
		if sell and sell > 0 then return sell end
	end
	return nil
end
function X.VendorBuy(id)
	local v = id and X.db.vbuy[id]
	return v and v.p or nil, v
end

-- [[ number packing ]] base 36 keeps the saved file small
local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"
local function b36(n)
	if n == nil then return "" end
	n = math.floor(n + 0.5)
	if n == 0 then return "0" end
	local neg = n < 0
	if neg then n = -n end
	local out = ""
	while n > 0 do
		local r = n % 36
		out = DIGITS:sub(r + 1, r + 1) .. out
		n = (n - r) / 36
	end
	return (neg and "-" or "") .. out
end
local function n36(s)
	if s == nil or s == "" then return nil end
	return tonumber(s, 36)
end
X.b36, X.n36 = b36, n36

local function packPoint(a, b, c, d, e)
	return b36(a) .. "," .. b36(b) .. "," .. b36(c) .. "," .. b36(d) .. "," .. b36(e)
end
-- "a,b,c,d,e;..." -> {{a,b,c,d,e}, ...}
local function unpackPoints(s)
	local out = {}
	if not s or s == "" then return out end
	for p in s:gmatch("[^;]+") do
		local a, b, c, d, e = p:match("^([^,]*),([^,]*),([^,]*),([^,]*),?([^,]*)$")
		if a then out[#out + 1] = {n36(a), n36(b), n36(c), n36(d), n36(e)} end
	end
	return out
end
X.UnpackPoints = unpackPoints

-- first field of the first point (its time / day)
local function firstStamp(s)
	local a = s and s:match("^([^,;]*)")
	return n36(a)
end
-- drops points from the front of s while their first field is below `limit`
local function prune(s, limit)
	while s and s ~= "" do
		local t = firstStamp(s)
		if not t or t >= limit then break end
		local cut = s:find(";", 1, true)
		if not cut then return "" end
		s = s:sub(cut + 1)
	end
	return s
end

-- [[ crazy prices ]] (Xn, 2026-11-19: Solid Stone at 1s 75c had one scan at 1g, which made its usual price 11s 61c and
-- every normal listing look like a bargain.) A price more than outlierFactor (4) times above or below the item's typical
-- price - the middle value (median) of its recent prices - is left out of its history, its averages and its graph.
X.Default("outlierFactor", 4)
local function median(list)
	local n = #list
	if n == 0 then return nil end
	local c = {}
	for i = 1, n do c[i] = list[i] end
	table.sort(c)
	if n % 2 == 1 then return c[(n + 1) / 2] end
	return (c[n / 2] + c[n / 2 + 1]) / 2
end
X.Median = median
-- true when v is far off the typical price m
local function crazy(v, m)
	if not v or not m or m <= 0 or v <= 0 then return false end
	local f = X.S().outlierFactor or 4
	return v > m * f or v < m / f
end
X.CrazyPrice = crazy
-- are two prices about the same (at most twice apart)?
local NEAR = 2
local function near(a, b)
	return a and b and a > 0 and b > 0 and a <= b * NEAR and b <= a * NEAR
end
-- [[ a real new price ]] A crazy price is one odd scan or day. But a price can really move that far (Demonsage: 53s to
-- 2g 50s within two weeks), and then the old middle value called every new day crazy until half of the month had the new
-- price. So a row of days on the same side of the typical price m (over twice as high, or under half) is a real price
-- when its middle is far off m and either 3 priced days one after the other agree (at most twice apart) or it is 5 days
-- long, on days with enough listed: 10 units and a quarter of what is usually listed, so that one seller with a few
-- silly listings cannot fake it.
-- vals = the prices of the priced days, oldest first (none nil), qtys = how many were listed on each, m = the typical price
local LEVEL_DAYS, LEVEL_LONG, LEVEL_UNITS, LEVEL_PART = 3, 5, 10, 0.25
-- which side of m: 1 (over twice as high), -1 (under half), 0 (about m)
local function sideOf(v, m)
	if v > m * NEAR then return 1 end
	if v < m / NEAR then return -1 end
	return 0
end
-- the middle price of the days a..b when they are a real price, else nil
local function realRun(vals, qtys, m, a, b)
	if b - a + 1 < LEVEL_DAYS then return nil end
	local run = {}
	for i = a, b do run[#run + 1] = vals[i] end
	local mid = median(run)
	if not crazy(mid, m) then return nil end
	local all = {}
	for i = 1, #vals do all[i] = qtys[i] or 0 end
	local need = math.max(LEVEL_UNITS, median(all) * LEVEL_PART)
	local row, enough, lo, hi = 0, 0, nil, nil
	for i = a, b do
		local v = vals[i]
		if (qtys[i] or 0) >= need then
			enough = enough + 1
			row, lo, hi = 0, v, v
			-- the days up to this one that agree with each other
			for j = i, math.max(a, i - LEVEL_DAYS + 1), -1 do
				local w = vals[j]
				lo, hi = math.min(lo, w), math.max(hi, w)
				if (qtys[j] or 0) < need or not near(lo, hi) then break end
				row = row + 1
			end
			if row >= LEVEL_DAYS then return mid end
		end
	end
	if enough >= LEVEL_LONG then return mid end
	return nil
end
-- the newest days have a new price -> that price, the number of its first day in vals; nil when they have not
function X.PriceLevel(vals, qtys, m)
	local n = #vals
	if n < LEVEL_DAYS or not m or m <= 0 then return nil end
	local side = sideOf(vals[n], m)
	if side == 0 then return nil end
	local a = n
	while a > 1 and sideOf(vals[a - 1], m) == side do a = a - 1 end
	local mid = realRun(vals, qtys, m, a, n)
	if mid then return mid, a end
	return nil
end
-- every row of days with a real price of its own, for graphs (the old price stays on them, and the new one shows):
-- -> {[number of the day in vals] = the middle price of its row}
function X.RealPrices(vals, qtys, m)
	local out = {}
	if not m or m <= 0 then return out end
	local i, n = 1, #vals
	while i <= n do
		local side, b = sideOf(vals[i], m), i
		while b < n and sideOf(vals[b + 1], m) == side do b = b + 1 end
		if side ~= 0 then
			local mid = realRun(vals, qtys, m, i, b)
			if mid then for k = i, b do out[k] = mid end end
		end
		i = b + 1
	end
	return out
end
-- is v crazy against the last scans of a history text h? The middle of the values (market value, else lowest price) of
-- its last 9 points, from the points that lie whole within its last 400 characters; needs 3 such values. Read with
-- patterns where they stand (a full scan records thousands of items: no table per point; two small tables reused).
local TAIL, TAIL_POINTS = 400, 9
local POINT_BC = "^[^,;]*,([^,;]*),([^,;]*),[^,;]*,?[^,;]*" -- fields 2 and 3 of a point "a,b,c,d,e" (or "a,b,c,d")
local ringB, ringC, vals = {}, {}, {}
local function crazyTail(h, v)
	local len = #h
	local pos = 1
	if len > TAIL then
		pos = len - TAIL + 1
		local cut = h:find(";", pos, true)
		if cut then pos = cut + 1 end -- (the first point there may be cut: not used)
	end
	-- every point from pos on; the last TAIL_POINTS whole ones kept in a ring (b, c as text)
	local n = 0
	while pos <= len do
		local semi = h:find(";", pos, true)
		local stop = semi and semi - 1 or len
		if stop >= pos then
			local _, e, b, c = h:find(POINT_BC, pos)
			if e == stop then
				n = n + 1
				local slot = (n - 1) % TAIL_POINTS + 1
				ringB[slot], ringC[slot] = b, c
			end
		end
		if not semi then break end
		pos = semi + 1
	end
	local m = 0
	for i = math.max(1, n - TAIL_POINTS + 1), n do
		local slot = (i - 1) % TAIL_POINTS + 1
		local pv = n36(ringC[slot]) or n36(ringB[slot])
		if pv then
			-- (insertion sort: at most 9 values)
			local j = m
			while j > 0 and vals[j] > pv do vals[j + 1] = vals[j] j = j - 1 end
			vals[j + 1] = pv
			m = m + 1
		end
	end
	if m < 3 then return false end
	local mid
	if m % 2 == 1 then mid = vals[(m + 1) / 2] else mid = (vals[m / 2] + vals[m / 2 + 1]) / 2 end
	if not crazy(v, mid) then return false end
	-- second result: the newest of those prices
	for i = n, math.max(1, n - TAIL_POINTS + 1), -1 do
		local slot = (i - 1) % TAIL_POINTS + 1
		local pv = n36(ringC[slot]) or n36(ringB[slot])
		if pv then return true, pv end
	end
	return true
end
X.CrazyTail = crazyTail -- (tests)

-- [[ recording prices ]]
-- one observation of an item: min (lowest price of one), mkt (market value of one), qty (how many listed),
-- auc (number of auctions). full = the whole auction house was seen, so an item that is missing is sold out.
function X.Record(key, t, min, mkt, qty, auc, name, quality)
	local it = X.Item(key, true)
	if name and name ~= "" then it.n = name end
	if quality then it.q = quality end
	if it.cur and it.cur.t and it.cur.t > t then return it end -- an older observation never replaces a newer one
	local prev = it.cur
	it.cur = {t = t, min = min, mkt = mkt, qty = qty, auc = auc}
	local S = X.S()
	-- a crazy price (far off the middle of the last scans) stays out of the history - unless 3 scans in a row say so.
	-- Once the third was taken the next ones at about its price are taken too (each used to need 3 in a row again, so a
	-- real new price took more than a week to come into the history)
	local v = mkt or min
	-- (only the end of the text: the last scans - a full scan records thousands of items, no unpacking)
	if v and it.h and it.h ~= "" then
		local far, last = crazyTail(it.h, v)
		if far and not (last and near(v, last)) then
			it.ox = (it.ox or 0) + 1
			if it.ox < 3 then
				X.statsCache[it] = nil
				return it
			end
		end
	end
	it.ox = nil
	-- undercut: the lowest price went down since the last scan or search while the item stayed listed (someone listed
	-- cheaper); counted per day in the seller history
	if prev and prev.min and min and min < prev.min and (prev.qty or 0) > 0 and (qty or 0) > 0 and t > (prev.t or 0) then
		X.CountUndercut(it, t)
	end
	-- scan point
	local point = packPoint(math.floor(t / 60), min, mkt, qty, auc)
	local h = it.h
	local again -- the point of this very minute that this one replaces
	if h and h ~= "" then
		-- a second observation in the same minute replaces the first
		local tail = h:match("[^;]*$")
		if tail and n36(tail:match("^([^,]*)")) == math.floor(t / 60) then
			again = unpackPoints(tail)[1]
			h = h:sub(1, #h - #tail) .. point
		else
			h = h .. ";" .. point
		end
	else
		h = point
	end
	it.h = prune(h, math.floor((t - S.keepScanDays * 86400) / 60))
	-- day point: lowest min, running average of mkt and qty
	local day = X.Day(t)
	local d = it.d or ""
	local tail = d:match("[^;]*$") or ""
	local last = tail ~= "" and unpackPoints(tail)[1]
	local newTail
	if last and last[1] == day and again then
		-- (it takes the place of that point in the day's averages too: a list that comes in parts counts once)
		local n = last[5] or 1
		local function swap(avg, old, new)
			if not new then return avg end
			if not avg or not old or n <= 1 then return n <= 1 and new or avg or new end
			return math.max(0, avg + (new - old) / n)
		end
		local dmin = (last[2] and min) and math.min(last[2], min) or (last[2] or min)
		newTail = packPoint(day, dmin, swap(last[3], again[3], mkt), swap(last[4], again[4], qty or 0), n)
		d = d:sub(1, #d - #tail) .. newTail
	elseif last and last[1] == day then
		local n = last[5] or 1
		local dmin = (last[2] and min) and math.min(last[2], min) or (last[2] or min)
		local dmkt = (last[3] and mkt) and (last[3] * n + mkt) / (n + 1) or (last[3] or mkt)
		local dqty = (last[4] or 0) * n / (n + 1) + (qty or 0) / (n + 1)
		newTail = packPoint(day, dmin, dmkt, dqty, n + 1)
		d = d:sub(1, #d - #tail) .. newTail
	else
		newTail = packPoint(day, min, mkt, qty, 1)
		d = (d ~= "" and (d .. ";") or "") .. newTail
	end
	it.d = prune(d, day - S.keepDays)
	if (it.cd or 0) < day then X.Thin(it, day) end
	X.statsCache[it] = nil
	return it
end
-- day points older than THIN_AFTER days become one point per week (keeps a year of history small)
local THIN_AFTER = 60
local thinSellers -- below (the seller history is thinned the same way)
function X.Thin(it, today)
	it.cd = today
	if it.sh then thinSellers(it, today) end
	local d = it.d
	if not d or d == "" then return end
	local first = firstStamp(d)
	if not first or first >= today - THIN_AFTER then return end
	local pts = unpackPoints(d)
	local out, week = {}, nil
	for _, p in ipairs(pts) do
		if p[1] >= today - THIN_AFTER then
			out[#out + 1] = p
		else
			local wk = math.floor(p[1] / 7)
			local last = out[#out]
			if week == wk and last then
				local n1, n2 = last[5] or 1, p[5] or 1
				last[2] = (last[2] and p[2]) and math.min(last[2], p[2]) or (last[2] or p[2])
				last[3] = (last[3] and p[3]) and (last[3] * n1 + p[3] * n2) / (n1 + n2) or (last[3] or p[3])
				last[4] = ((last[4] or 0) * n1 + (p[4] or 0) * n2) / (n1 + n2)
				last[5] = n1 + n2
			else
				week = wk
				out[#out + 1] = {wk * 7 + 3, p[2], p[3], p[4], p[5] or 1}
			end
		end
	end
	if #out == #pts then return end
	local parts = {}
	for i, p in ipairs(out) do parts[i] = packPoint(p[1], p[2], p[3], p[4], p[5]) end
	it.d = table.concat(parts, ";")
end

-- [[ seller history ]] it.sh = "day,sellers,top,undercuts,name;..." - one point per day, oldest first, the numbers in
-- base 36: sellers = how many different sellers, top = the share of the units the biggest seller holds (0-100), name =
-- that seller (empty: not known; "^": the same name as the point before, which keeps the text small), undercuts = how
-- many times that day the lowest price went down from one scan or search to the next while the item stayed listed.
-- Sellers come from searches of one item (the game gives seller names only there; the full scan on Forever has none),
-- so items you never look at have only undercuts. Kept `keepDays` days; after 60 days one point per week (X.Thin:
-- sellers, top and undercuts are the average of the days, the name the latest). Read it with X.SellerHistory(key).
local SAME = "^"
local function packSeller(p, name)
	name = name or p[5] or ""
	-- no name: the last comma is left out too ("fr0,,,2")
	return b36(p[1]) .. "," .. b36(p[2]) .. "," .. b36(p[3]) .. "," .. b36(p[4]) .. (name ~= "" and ("," .. name) or "")
end
-- the points of the text; the "^" names are filled in from the point before (raw = true: left as they are)
local function unpackSellers(s, raw)
	local out = {}
	if not s or s == "" then return out end
	local prev
	for part in s:gmatch("[^;]+") do
		local a, b, c, d, e = part:match("^([^,]*),([^,]*),([^,]*),([^,]*),?(.*)$")
		local day = n36(a)
		if day then
			local name = (e and e ~= "") and e or nil
			if name == SAME and not raw then name = prev end
			out[#out + 1] = {day, n36(b), n36(c), n36(d), name}
			prev = name
		end
	end
	return out
end
-- points back to text, a name the same as the point before written as "^"
local function packSellers(points)
	local parts, prev = {}, nil
	for i, p in ipairs(points) do
		local name = p[5]
		parts[i] = packSeller(p, (name and name == prev) and SAME or (name or ""))
		prev = name
	end
	return table.concat(parts, ";")
end
-- a seller's name as it can be kept in the text (no commas, semicolons or "^")
local function cleanName(name)
	if type(name) ~= "string" or name == "" then return nil end
	name = name:gsub("[,;|%^]", "")
	if name == "" then return nil end
	return name
end
-- changes the point of `day` with fn(point) (made when there is none); an older day than the last one is left alone
local function sellerDay(it, day, fn)
	local s = it.sh or ""
	-- the last point: after the last ";" (found from the end, so a long text costs little)
	local cut = s:match(".*();")
	local tail = cut and s:sub(cut + 1) or s
	local last = tail ~= "" and unpackSellers(tail, true)[1]
	if last and last[1] == day then
		fn(last)
		s = s:sub(1, #s - #tail) .. packSeller(last)
	elseif last and last[1] > day then
		return
	else
		local p = {day}
		fn(p)
		s = (s ~= "" and (s .. ";") or "") .. packSeller(p)
	end
	s = prune(s, day - X.S().keepDays)
	it.sh = s ~= "" and s or nil
end
-- one more undercut today (X.Record counts them)
function X.CountUndercut(it, t)
	sellerDay(it, X.Day(t), function(p) p[4] = (p[4] or 0) + 1 end)
end
-- the sellers of an item seen at time t (a search of the item): how many, the biggest one's share of the units (0..1)
-- and name. The last one of a day is kept.
function X.RecordSellers(key, t, sellers, topShare, topName)
	if type(sellers) ~= "number" or sellers <= 0 then return end
	local it = X.Item(key, true)
	sellerDay(it, X.Day(t), function(p)
		p[2] = sellers
		p[3] = type(topShare) == "number" and math.floor(math.max(0, math.min(1, topShare)) * 100 + 0.5) or nil
		p[5] = cleanName(topName)
	end)
end
-- X.SellerHistory(key) -> {{day, sellers, topShare (0-100), topName, undercuts}, ...} oldest first; day = X.Day (days
-- since 1970); any field but day may be nil (not seen that day). Empty list when nothing is known.
function X.SellerHistory(key)
	local it = X.Items()[tostring(key)]
	local out = {}
	if not it then return out end
	for _, p in ipairs(unpackSellers(it.sh)) do
		out[#out + 1] = {day = p[1], sellers = p[2], topShare = p[3], topName = p[5], undercuts = p[4]}
	end
	return out
end
X.UnpackSellers = unpackSellers
-- once a day (X.Thin): days older than THIN_AFTER become one point per week, and repeated names become "^"
thinSellers = function(it, today)
	local pts = unpackSellers(it.sh)
	local out, week, n = {}, nil, {}
	local function avg(a, b, k)
		if a == nil then return b end
		if b == nil then return a end
		return (a * k + b) / (k + 1)
	end
	for _, p in ipairs(pts) do
		if p[1] >= today - THIN_AFTER then
			out[#out + 1] = p
		else
			local wk = math.floor(p[1] / 7)
			local last = out[#out]
			if week == wk and last then
				local k = n[last] or 1
				last[2], last[3], last[4] = avg(last[2], p[2], k), avg(last[3], p[3], k), avg(last[4], p[4], k)
				last[5] = p[5] or last[5]
				n[last] = k + 1
			else
				week = wk
				-- the week's point in its middle, but never among the days kept one by one
				out[#out + 1] = {math.min(wk * 7 + 3, today - THIN_AFTER - 1), p[2], p[3], p[4], p[5]}
				n[out[#out]] = 1
			end
		end
	end
	local s = packSellers(out)
	it.sh = s ~= "" and s or nil
end
-- when the Patterns grid text (item.pw) last counted an observation (minutes; 0 = none): its second number
function X.PatternGridTime(pw)
	local t = type(pw) == "string" and pw:match("^[^,;]*,([^,;]*),")
	return t and X.n36(t) or 0
end
-- two records of one item (two realm keys joined): the newer current price, every scan point (one per minute) and every
-- day point of both (a day in both: the two put together, weighted by how many scans each had). Returns the record.
function X.MergeItem(a, b)
	if not a then return b end
	if not b or a == b then return a end
	local newer = (b.cur and b.cur.t or 0) > (a.cur and a.cur.t or 0)
	if newer then
		a.cur = b.cur
		if b.n and b.n ~= "" then a.n = b.n end
		if b.q then a.q = b.q end
	end
	if not a.n or a.n == "" then a.n = b.n end
	a.q = a.q or b.q
	a.qk = a.qk or b.qk
	a.sfx = a.sfx or b.sfx
	-- scan points
	local byT, ts = {}, {}
	for _, p in ipairs(unpackPoints(a.h)) do if not byT[p[1]] then ts[#ts + 1] = p[1] end byT[p[1]] = p end
	for _, p in ipairs(unpackPoints(b.h)) do
		if not byT[p[1]] then ts[#ts + 1] = p[1] byT[p[1]] = p elseif newer then byT[p[1]] = p end
	end
	table.sort(ts)
	local parts = {}
	for i, t in ipairs(ts) do local p = byT[t] parts[i] = packPoint(p[1], p[2], p[3], p[4], p[5]) end
	a.h = #parts > 0 and table.concat(parts, ";") or nil
	-- day points
	local byD, ds = {}, {}
	for _, p in ipairs(unpackPoints(a.d)) do if not byD[p[1]] then ds[#ds + 1] = p[1] end byD[p[1]] = p end
	for _, p in ipairs(unpackPoints(b.d)) do
		local q = byD[p[1]]
		if not q then
			ds[#ds + 1] = p[1]
			byD[p[1]] = p
		elseif not (q[2] == p[2] and q[3] == p[3] and q[4] == p[4]) then -- the same day saved twice (synced copies) stays as it is
			local n1, n2 = q[5] or 1, p[5] or 1
			q[2] = (q[2] and p[2]) and math.min(q[2], p[2]) or (q[2] or p[2])
			q[3] = (q[3] and p[3]) and (q[3] * n1 + p[3] * n2) / (n1 + n2) or (q[3] or p[3])
			q[4] = ((q[4] or 0) * n1 + (p[4] or 0) * n2) / (n1 + n2)
			q[5] = n1 + n2
		end
	end
	table.sort(ds)
	parts = {}
	for i, d in ipairs(ds) do local p = byD[d] parts[i] = packPoint(p[1], p[2], p[3], p[4], p[5]) end
	a.d = #parts > 0 and table.concat(parts, ";") or nil
	-- seller points: every day of both (a day in both: the newer record's sellers, the most undercuts)
	if b.sh then
		local byS, ss = {}, {}
		for _, p in ipairs(unpackSellers(a.sh)) do if not byS[p[1]] then ss[#ss + 1] = p[1] end byS[p[1]] = p end
		for _, p in ipairs(unpackSellers(b.sh)) do
			local q = byS[p[1]]
			if not q then
				ss[#ss + 1] = p[1]
				byS[p[1]] = p
			else
				if (newer and p[2]) or not q[2] then q[2], q[3], q[5] = p[2], p[3], p[5] end
				if (p[4] or 0) > (q[4] or 0) then q[4] = p[4] end
			end
		end
		table.sort(ss)
		local list = {}
		for i, d in ipairs(ss) do list[i] = byS[d] end
		a.sh = #list > 0 and packSellers(list) or nil
	end
	-- the Patterns grid: the one with the newest observation counted (two grids cannot be added up cell by cell - their
	-- weights start on different days; the newer one follows the market best)
	if b.pw and (not a.pw or X.PatternGridTime(b.pw) > X.PatternGridTime(a.pw)) then a.pw = b.pw end
	a.cd, a.ox = nil, nil
	if X.statsCache then X.statsCache[a] = nil end
	return a
end

-- after a full scan: every known item that was not seen is sold out (quantity 0) - the history shows the gap
function X.RecordGone(key, t)
	local it = X.Items()[key]
	if not it or not it.cur or it.cur.t >= t then return end
	if (it.cur.qty or 0) == 0 then
		it.cur.t = t
		return
	end
	X.Record(key, t, nil, nil, 0, 0)
end

-- [[ market value ]] from the listings of one item: list = {{unit price, count}, ...} (buyouts only)
-- min = lowest price of one. Market value = the average of the cheapest part of the market: the cheapest 15% of all
-- units always count, more up to 30% while the price does not jump (over 20% above the one before); then units more
-- than 1.5 standard deviations off that average are dropped and the rest averaged again. One cheap or silly listing
-- moves it little, a wall of units at one price moves it a lot - like a buyer working through the cheapest offers.
-- (a full scan works out ~17,000 of these: no table per listing; the sort without a Lua call per comparison when it can)
local function byPrice(a, b) return a[1] < b[1] end
local sortMap, sortNums, takes = {}, {}, {}
-- list sorted by price, cheapest first, in place. All prices different (most lists): a plain sort of the numbers gives
-- the one right order. Equal prices: the sort with a comparison, exactly as before (the same order of equal listings).
local function sortByPrice(list)
	local n = #list
	if n < 2 then return end
	if n == 2 then
		if list[2][1] < list[1][1] then list[1], list[2] = list[2], list[1] end -- (what table.sort does with two)
		return
	end
	local k, distinct = 0, true
	for i = 1, n do
		local p = list[i][1]
		if type(p) ~= "number" or p ~= p or sortMap[p] ~= nil then distinct = false break end
		sortMap[p] = list[i]
		k = k + 1
		sortNums[k] = p
	end
	if distinct then
		table.sort(sortNums)
		for i = 1, n do list[i] = sortMap[sortNums[i]] end
	end
	for i = 1, k do sortMap[sortNums[i]] = nil sortNums[i] = nil end
	if not distinct then table.sort(list, byPrice) end
end
X.SortByPrice = sortByPrice -- (tests)
function X.MarketValue(list)
	if not list or #list == 0 then return nil end
	sortByPrice(list)
	local total = 0
	for i = 1, #list do total = total + list[i][2] end
	if total <= 0 then return nil end
	-- at least 3 units (when there are that many), so one odd listing alone never is the market
	local lo, hi = math.max(math.min(3, total), total * 0.15), math.max(math.min(3, total), total * 0.30)
	-- the cheapest listings: list[1 .. m], takes[i] units of each
	local m, n, prev = 0, 0, nil
	for i = 1, #list do
		local price, count = list[i][1], list[i][2]
		if n >= lo and (n >= hi or (prev and price > prev * 1.2)) then break end
		-- never more than up to the 30% mark (a huge listing counts only in part)
		local take = math.min(count, math.max(1, math.ceil(hi - n)))
		m = m + 1
		takes[m] = take
		n = n + take
		prev = price
	end
	-- units under half the middle price of those taken are dropped (a listing at a silly low price)
	local median, c = list[m][1], 0
	for i = 1, m do
		c = c + takes[i]
		if c >= n / 2 then median = list[i][1] break end
	end
	local floor = median * 0.5
	local sum = 0
	n = 0
	for i = 1, m do
		local p = list[i][1]
		if p >= floor then n = n + takes[i] sum = sum + p * takes[i] end
	end
	local mean = sum / n
	local var = 0
	for i = 1, m do
		local p = list[i][1]
		if p >= floor then var = var + (p - mean) ^ 2 * takes[i] end
	end
	local sd = math.sqrt(var / n)
	local s2, n2 = 0, 0
	for i = 1, m do
		local p = list[i][1]
		if p >= floor and math.abs(p - mean) <= 1.5 * sd + 0.5 then s2 = s2 + p * takes[i] n2 = n2 + takes[i] end
	end
	local mkt = n2 > 0 and s2 / n2 or mean
	return list[1][1], X.Round(mkt), total, #list
end

-- [[ numbers from the history ]] cached per item until its next observation
-- (typical = the middle price the silly ones are measured against; since = the first day of a real new price, before = the
-- typical price until then, only when the price really moved over 4 times, X.PriceLevel)
-- stats = {avg3, avg7, avg14, avg30, low30, high30, trend (% per week), vol (% day to day spread), qty7 (average
-- listed), supply (% now vs qty7), days (days with data), first (oldest day)}
local function regression(xs, ys)
	local n = #xs
	if n < 2 then return nil end
	local sx, sy, sxx, sxy = 0, 0, 0, 0
	for i = 1, n do sx = sx + xs[i] sy = sy + ys[i] sxx = sxx + xs[i] * xs[i] sxy = sxy + xs[i] * ys[i] end
	local den = n * sxx - sx * sx
	if den == 0 then return nil end
	return (n * sxy - sx * sy) / den, sy / n
end
-- the numbers are kept outside the saved data (weak keys) and worked out again on a new day or a new observation
X.statsCache = setmetatable({}, {__mode = "k"})
function X.Stats(key)
	local it = type(key) == "table" and key or X.Items()[key]
	if not it then return nil end
	local today = X.Day()
	local cached = X.statsCache[it]
	if cached and cached.today == today then return cached end
	local days = unpackPoints(it.d)
	-- the typical price: the middle of the last 30 days and the price now; day prices far off it are left out.
	-- When the newest days have a real new price (X.PriceLevel), that is the typical price, and the days before it
	-- (since = its first day) count no more: averages, usual price, trend are the new price's
	local vals, qtys, dayOf = {}, {}, {}
	for i = 1, #days do
		local p = days[i]
		local v = p[3] or p[2]
		if v and p[1] > today - 30 then vals[#vals + 1] = v qtys[#vals] = p[4] or 0 dayOf[#vals] = p[1] end
	end
	local priced = #vals
	if it.cur and (it.cur.mkt or it.cur.min) then vals[#vals + 1] = it.cur.mkt or it.cur.min end
	local typical = #vals >= 3 and median(vals) or nil
	local dropped, since, before = 0, nil, nil
	if typical then
		local now = vals[priced + 1]
		vals[priced + 1] = nil
		local new, at
		-- (the price now is back at the old one: nothing new)
		if not now or sideOf(now, typical) ~= 0 then new, at = X.PriceLevel(vals, qtys, typical) end
		if new then before, typical, since = typical, new, dayOf[at] end
		local kept = {}
		for _, p in ipairs(days) do
			if since and p[1] < since then -- (the price before)
			elseif crazy(p[3] or p[2], typical) then dropped = dropped + 1
			else kept[#kept + 1] = p end
		end
		days = kept
	end
	local s = {days = #days, first = days[1] and days[1][1], today = today, typical = typical, dropped = dropped,
		since = since, before = before}
	local function avg(n)
		local sum, c = 0, 0
		for i = #days, 1, -1 do
			local p = days[i]
			if p[1] <= today - n then break end
			local v = p[3] or p[2]
			if v then sum = sum + v c = c + 1 end
		end
		return c > 0 and sum / c or nil
	end
	s.avg3, s.avg7, s.avg14, s.avg30 = avg(3), avg(7), avg(14), avg(30)
	local xs, ys, qs, all = {}, {}, {}, {}
	for i = #days, 1, -1 do
		local p = days[i]
		if p[1] <= today - 30 then break end
		local v = p[3] or p[2]
		if v then
			all[#all + 1] = v
			if not s.low30 or v < s.low30 then s.low30 = v end
			if not s.high30 or v > s.high30 then s.high30 = v end
			if p[1] > today - 14 then xs[#xs + 1] = p[1] ys[#ys + 1] = v end
		end
		if p[1] > today - 7 and p[4] then qs[#qs + 1] = p[4] end
	end
	-- trend: straight line through the last 14 days, as % per week of the average
	if #xs >= 3 then
		local slope, mean = regression(xs, ys)
		if slope and mean and mean > 0 then s.trend = slope * 7 / mean * 100 end
	end
	-- spread: how much the price moves from day to day (standard deviation / average, %)
	if #ys >= 3 then
		local m = 0
		for i = 1, #ys do m = m + ys[i] end
		m = m / #ys
		local v = 0
		for i = 1, #ys do v = v + (ys[i] - m) ^ 2 end
		if m > 0 then s.vol = math.sqrt(v / #ys) / m * 100 end
	end
	if #qs > 0 then
		local q = 0
		for i = 1, #qs do q = q + qs[i] end
		s.qty7 = q / #qs
		if s.qty7 > 0 and it.cur and it.cur.qty then s.supply = (it.cur.qty / s.qty7 - 1) * 100 end
	end
	X.statsCache[it] = s
	return s
end
-- is the latest price fresh enough to act on?
function X.Fresh(it)
	return it and it.cur and it.cur.t and (X.Now() - it.cur.t) < X.S().staleHours * 3600
end

-- [[ prices ]] X.Price(key, source) - one item, copper; nil when unknown
-- sources: min, mkt, avg3, avg7, avg30, vsell (vendor pays), vbuy (vendor sells), craft (cost to make), best (mkt, else
-- avg7, else min)
X.SOURCES = {"mkt", "min", "avg3", "avg7", "avg30"}
X.SOURCE_NAMES = {min = "Lowest price", mkt = "Market value", avg3 = "3-day average", avg7 = "7-day average",
	avg30 = "30-day average", vsell = "Vendor sell", vbuy = "Vendor buy", craft = "Crafting cost"}
function X.Price(key, source)
	source = source or X.S().source
	local id = X.KeyID(key)
	if source == "vsell" then return X.VendorSell(id) end
	if source == "vbuy" then return (X.VendorBuy(id)) end
	if source == "craft" then return X.CraftCost and X.CraftCost(id) or nil end
	local it = X.Items()[tostring(key)]
	if not it then return nil end
	if source == "min" or source == "mkt" then
		local cur = it.cur
		if not cur then return nil end
		local v = cur[source]
		if v == nil and source == "mkt" then v = cur.min end
		if v == nil and cur.qty == 0 then -- sold out right now: the last known value
			local st = X.Stats(it)
			v = st.avg3 or st.avg7
		end
		return v
	end
	local st = X.Stats(it)
	if source == "best" then return (it.cur and (it.cur.mkt or it.cur.min)) or st.avg7 or st.avg30 end
	return st[source]
end
-- what selling one on the auction house brings after the cut
function X.AfterCut(copper)
	if not copper then return nil end
	return copper * (1 - X.S().cut / 100)
end

-- [[ history for graphs ]] points {t (seconds), min, mkt, qty} from `from` (seconds) on; scan points where they are
-- kept, day points (at noon) before that
function X.History(key, from, raw)
	local it = X.Items()[key]
	if not it then return {} end
	local out = X.HistoryRaw(it, from)
	if raw or #out < 3 then return out end
	-- crazy prices left out: the typical price is the middle of each day's middle price (a day with many scans counts
	-- once, like a day with one) and the price now
	-- (a price that really moved keeps both its old and its new days: X.RealPrices)
	local byDay, order, listed = {}, {}, {}
	for _, p in ipairs(out) do
		local v = p[3] or p[2]
		if v then
			local d = math.floor(p[1] / 86400)
			if not byDay[d] then byDay[d] = {} order[#order + 1] = d end
			table.insert(byDay[d], v)
			listed[d] = math.max(listed[d] or 0, p[4] or 0)
		end
	end
	local vals, qtys, priced = {}, {}, #order
	for i, d in ipairs(order) do vals[i], qtys[i] = median(byDay[d]), listed[d] end
	if it.cur and (it.cur.mkt or it.cur.min) then vals[#vals + 1] = it.cur.mkt or it.cur.min end
	local m = median(vals)
	vals[priced + 1] = nil
	local real, realOf = X.RealPrices(vals, qtys, m), {}
	for i, d in ipairs(order) do realOf[d] = real[i] end
	local kept = {}
	for _, p in ipairs(out) do
		local v = p[3] or p[2]
		local mid = realOf[math.floor(p[1] / 86400)]
		if not crazy(v, m) or (mid and not crazy(v, mid)) then kept[#kept + 1] = p end
	end
	return kept
end
-- the same for the last 24 hours before `now` (the "1 day" graphs): every scan in it, silly prices left out as in the
-- 7-day graph. The first point is where the line from the last price before those 24 hours comes in (edge = true: worked
-- out on the way between the two, not a scan); none when there is no such price in the week before. No scan in the 24
-- hours: nothing.
function X.HistoryOfDay(key, now)
	local from = now - 86400
	local out, before = {}, nil
	for _, p in ipairs(X.History(key, from - 6 * 86400)) do
		if p[1] < from then before = p elseif p[1] <= now + 60 then out[#out + 1] = p end
	end
	local first = out[1]
	if before and first and first[1] > from then
		local part = (from - before[1]) / (first[1] - before[1])
		local function on(i) return before[i] and first[i] and before[i] + (first[i] - before[i]) * part or nil end
		table.insert(out, 1, {from, on(2), on(3), nil, edge = true})
	end
	return out, from
end
function X.HistoryRaw(it, from)
	local out = {}
	local scans = unpackPoints(it.h)
	local firstScan = scans[1] and scans[1][1] * 60 or math.huge
	for _, p in ipairs(unpackPoints(it.d)) do
		local t = p[1] * 86400 + 43200
		if t >= (from or 0) and t < firstScan - 43200 then out[#out + 1] = {t, p[2], p[3], p[4]} end
	end
	for _, p in ipairs(scans) do
		local t = p[1] * 60
		if t >= (from or 0) then out[#out + 1] = {t, p[2], p[3], p[4]} end
	end
	return out
end

-- [[ items never to suggest ]] XNAHDB.ignore[key] = true (right-click an item: Never suggest buying this). Xn: grey
-- junk gets listed at silly prices and then looks like a bargain. X.BuyIdea says no for these, and for grey items too
-- (their only real value is what a vendor pays).
function X.Ignored(key)
	return X.db.ignore ~= nil and X.db.ignore[tostring(key)] == true
end
function X.SetIgnored(key, on)
	X.db.ignore = X.db.ignore or {}
	X.db.ignore[tostring(key)] = on and true or nil
	X.Fire("XNAH_IGNORE")
end
function X.IgnoredList()
	local out = {}
	for key in pairs(X.db.ignore or {}) do out[#out + 1] = key end
	table.sort(out, function(a, b) return X.ItemName(a) < X.ItemName(b) end)
	return out
end
-- may XNAH suggest buying this to sell again?
function X.BuyIdea(key, it)
	if X.Ignored(key) then return false end
	it = it or X.Items()[tostring(key)]
	if it and it.q == 0 then return false end
	return true
end

-- [[ watch list ]] XNAHDB.watch[key] = true, or {max = copper} with a highest price to buy at (the price you would pay)
function X.Watched(key)
	return X.db.watch[key] ~= nil
end
function X.SetWatched(key, on)
	if on then
		if X.db.watch[key] == nil then
			local order = X.WatchOrder() -- (made whole first: the new item goes after every item tracked so far)
			X.db.watch[key] = true
			order[#order + 1] = key
		end
	elseif X.db.watch[key] ~= nil then
		X.db.watch[key] = nil
		X.WatchOrder() -- (taken out of your order too)
	end
	X.Fire("XNAH_WATCH")
end
-- [[ your order of the tracked list ]] XNAHDB.watchOrder = {key, ...}: the order you dragged the items into (Items view,
-- the "Your order" sort). Kept for the whole account like the watch list. X.WatchOrder() gives it made whole: items no
-- longer tracked dropped, each item once, tracked items missing from it (the first time: all of them, so the list shows
-- as it did before - by name) added at the end by name. Newly tracked items go at the end (X.SetWatched).
local function nameOf(key) return ((X.ItemName(key)) or tostring(key)):lower() end
function X.WatchOrder()
	local db = X.db
	local watch, out, seen = db.watch, {}, {}
	for _, key in ipairs(type(db.watchOrder) == "table" and db.watchOrder or {}) do
		if watch[key] ~= nil and not seen[key] then seen[key] = true out[#out + 1] = key end
	end
	local missing = {}
	for key in pairs(watch) do if not seen[key] then missing[#missing + 1] = key end end
	if #missing > 0 then
		local names = {}
		for _, key in ipairs(missing) do names[key] = nameOf(key) end
		table.sort(missing, function(a, b)
			if names[a] ~= names[b] then return names[a] < names[b] end
			return tostring(a) < tostring(b)
		end)
		for _, key in ipairs(missing) do out[#out + 1] = key end
	end
	db.watchOrder = out
	return out
end
-- a whole new order (the keys in the order wanted; anything missing is added as X.WatchOrder does)
function X.SetWatchOrder(keys)
	X.db.watchOrder = {}
	for i, key in ipairs(keys or {}) do X.db.watchOrder[i] = key end
	return X.WatchOrder()
end
-- moves one tracked item to place `pos` of your order (1 = top); true when it moved
function X.MoveWatched(key, pos)
	local order = X.WatchOrder()
	local from
	for i, k in ipairs(order) do if k == key then from = i break end end
	if not from then return false end
	pos = math.max(1, math.min(#order, math.floor(tonumber(pos) or from)))
	if pos == from then return false end
	table.remove(order, from)
	table.insert(order, pos, key)
	return true
end
function X.WatchMax(key)
	local w = X.db.watch[key]
	return type(w) == "table" and w.max or nil
end
-- copper, or nil to remove the price (the item stays watched)
function X.SetWatchMax(key, copper)
	if copper and copper > 0 then X.db.watch[key] = {max = copper} else X.db.watch[key] = true end
	X.Fire("XNAH_WATCH")
end

-- [[ searching the known items ]] by name (any part, any case); returns keys
-- exact names first, then names that start with the text, then the rest (each group by name)
function X.Find(text, limit)
	text = X.Trim(text or ""):lower()
	local hits = {}
	for key, it in pairs(X.Items()) do
		local name = it.n and it.n:lower()
		if text == "" or (name and name:find(text, 1, true)) or key == text then
			local rank = (key == text or name == text) and 1 or (name and name:sub(1, #text) == text) and 2 or 3
			hits[#hits + 1] = {key, rank, name or ""}
		end
	end
	table.sort(hits, function(a, b)
		if a[2] ~= b[2] then return a[2] < b[2] end
		if a[3] ~= b[3] then return a[3] < b[3] end
		return a[1] < b[1]
	end)
	local out = {}
	for i = 1, math.min(#hits, limit or #hits) do out[i] = hits[i][1] end
	return out
end

-- [[ size of the saved data ]] rough, for the settings page
function X.DataSize()
	local items, bytes = 0, 0
	for _, r in pairs(X.db.realms) do
		for _, it in pairs(r.items) do
			items = items + 1
			bytes = bytes + #(it.h or "") + #(it.d or "") + #(it.sh or "") + #(it.pw or "") + 60
		end
	end
	return items, bytes
end

-- [[ item groups ]] X.ItemGroup(key) -> classID, subClassID, group name, subgroup name
-- The game's item class of an item (C_Item.GetItemInfoInstant: known for every item at once, nothing to load) and a
-- plain English name for it ("Trade Goods", "Armor" ...); the subgroup name is the game's own ("Cloth", "Herb" ...) or
-- nil. Nothing is saved: worked out once per item per session. An item the game does not know: nil, nil, "Other".
X.ITEM_GROUPS = {[0] = "Consumables", [1] = "Containers", [2] = "Weapons", [3] = "Gems", [4] = "Armor", [5] = "Reagents",
	[6] = "Projectiles", [7] = "Trade Goods", [8] = "Item Enhancements", [9] = "Recipes", [10] = "Money", [11] = "Quivers",
	[12] = "Quest Items", [13] = "Keys", [14] = "Permanent", [15] = "Miscellaneous", [16] = "Glyphs", [17] = "Battle Pets",
	[18] = "Tokens", [19] = "Profession Tools"}
local groupCache = {}
function X.ItemGroup(key)
	local id = X.KeyID(key)
	if not id then return nil, nil, "Other" end
	local g = groupCache[id]
	if not g then
		local _, itemType, itemSubType, _, _, classID, subClassID = X.Try(C_Item.GetItemInfoInstant, id)
		if type(classID) ~= "number" then return nil, nil, "Other" end
		local name = X.ITEM_GROUPS[classID]
		if not name and type(itemType) == "string" and itemType ~= "" then name = itemType end
		g = {classID, subClassID, name or "Other", (type(itemSubType) == "string" and itemSubType ~= "") and itemSubType or nil}
		groupCache[id] = g
	end
	return g[1], g[2], g[3], g[4]
end
function X.ItemGroupForget() groupCache = {} end -- (the window closed a while ago: UI.lua, UI.OnFree)

-- [[ the scans of this realm ]] X.Scans(kind) -> the scans saved (see the top of this file), oldest first; kind =
-- "full" for full scans only, nil for all. The list itself (do not change it).
X.MAX_SCANS = 500 -- this many scans are kept per realm (full scans and searches of tracked items together)
function X.Scans(kind)
	local all = X.Realm().scans or {}
	if not kind then return all end
	local out = {}
	for _, sc in ipairs(all) do if sc.kind == kind then out[#out + 1] = sc end end
	return out
end

-- [[ the random-bonus split: cleaning up the saved data ]] (after v0.14.0, Xn: "Split only Wrath + Protection")
-- Up to v0.14.0 the game's lists made a record "id:suffix" for EVERY random bonus (of the Bear, of the Bandit ...) -
-- 1-2 days of prices each, while the full scan, mails, bags and tooltips filed every bonus under the plain item. Now
-- only "of ... Wrath" / "of ... Protection" have records of their own. At every login (cheap; also catches records
-- that came back with Sync accounts), on every realm:
--   (a) records "id:suffix" of any other bonus are dropped (their few browse prices cannot be told apart from the
--       plain record's; when the plain record does not exist, the record becomes it). Whatever pointed at them points
--       at the plain item from then on: tracked list (and your order), never-suggest list, Compare lists, the ledger's
--       entries and postings, your characters' bags / bank / mail / auctions and the account bank.
-- Once (XNAHDB.bonusSplit = BONUS_SPLIT_V), and then while names are missing (a list per realm, r.bonusNames, tried
-- again a few times a session and at later logins):
--   (b) the plain record of a weapon / armour piece saved under the name of one bonus ("Tearfall Bracers of Shadow
--       Wrath", the bonus read first in the last full scan) gets the item's base name ("Tearfall Bracers") - only when
--       the saved name is that base name and more. Prices are not touched (the mixed history cannot be split).
--   (c) a Wrath / Protection record without a name (or with only the base name) gets base name + its bonus.
--   Once too: ledger entries of a Wrath / Protection item filed under the plain item (sale mails give only the name)
--   move to that item's Wrath / Protection record.
-- XNAHDB.bonusSplitReport = the counts (shown by /xnah debug, X.BonusSplitText).
local BONUS_SPLIT_V = 1
-- "id" of a key "id:suffix" whose bonus is not Wrath / Protection; nil for every other key
local function plainOf(key)
	if type(key) ~= "string" then return nil end
	local id, s = key:match("^(%-?%d+):(%-?%d+)$")
	if not id or X.SplitBonus(s) then return nil end
	return id
end
X.BonusPlainOf = plainOf -- (tests)
local function report(db)
	db.bonusSplitReport = db.bonusSplitReport or {}
	return db.bonusSplitReport
end
local function add(c, k, n) c[k] = (c[k] or 0) + (n or 1) end
-- {[key] = count} lists (bags ...): the counts of dropped keys added to the plain key; flags (bound ...) just moved
local function repointCounts(list, c, flags)
	if type(list) ~= "table" then return end
	local move = {}
	for key in pairs(list) do if plainOf(key) then move[#move + 1] = key end end
	table.sort(move)
	for _, key in ipairs(move) do
		local p, v = plainOf(key), list[key]
		list[key] = nil
		if not flags and type(v) == "number" then list[p] = (tonumber(list[p]) or 0) + v
		elseif list[p] == nil then list[p] = v end
		add(c, "refs")
	end
end
local function repointAll(db, c)
	-- tracked list (a highest price to buy at is kept), your order, never-suggest list
	if type(db.watch) == "table" then
		local move = {}
		for key in pairs(db.watch) do if plainOf(key) then move[#move + 1] = key end end
		table.sort(move)
		for _, key in ipairs(move) do
			local p, v = plainOf(key), db.watch[key]
			db.watch[key] = nil
			if db.watch[p] == nil or (db.watch[p] == true and type(v) == "table") then db.watch[p] = v end
			add(c, "refs")
		end
	end
	if type(db.watchOrder) == "table" then
		local out, seen = {}, {}
		for _, key in ipairs(db.watchOrder) do
			local k = plainOf(key) or key
			if k ~= key then add(c, "refs") end
			if not seen[k] then seen[k] = true out[#out + 1] = k end
		end
		db.watchOrder = out
	end
	repointCounts(db.ignore, c, true)
	-- Compare lists: [picked item] = {t, k = {other items}}
	local lists = type(db.settings) == "table" and db.settings.compareLists
	if type(lists) == "table" then
		local move = {}
		for key in pairs(lists) do if plainOf(key) then move[#move + 1] = key end end
		table.sort(move)
		for _, key in ipairs(move) do
			local p = plainOf(key)
			if lists[p] == nil then lists[p] = lists[key] end
			lists[key] = nil
			add(c, "refs")
		end
		for key, e in pairs(lists) do
			if type(e) == "table" and type(e.k) == "table" then
				local out, seen = {}, {[key] = true}
				for _, k in ipairs(e.k) do
					local k2 = plainOf(k) or k
					if k2 ~= k then add(c, "refs") end
					if not seen[k2] then seen[k2] = true out[#out + 1] = k2 end
				end
				e.k = out
			end
		end
	end
	-- your characters (every realm) and the account bank
	for _, ch in pairs(db.chars or {}) do
		if type(ch) == "table" then
			repointCounts(ch.bags, c) repointCounts(ch.bank, c) repointCounts(ch.mail, c) repointCounts(ch.auctions, c)
			repointCounts(ch.bound, c, true)
		end
	end
	if type(db.warbank) == "table" then repointCounts(db.warbank.items, c) repointCounts(db.warbank.bound, c, true) end
end
-- one realm: (a) drop the records of other bonuses, the ledger's keys follow; -> the plain keys that had such records,
-- how many were dropped
local function dropOthers(r, c)
	local items = r.items or {}
	local drop, ids = {}, {}
	for key in pairs(items) do if plainOf(key) then drop[#drop + 1] = key end end
	table.sort(drop)
	for _, key in ipairs(drop) do
		local p, it = plainOf(key), items[key]
		ids[p] = true
		if items[p] == nil and type(it) == "table" then
			-- no plain record yet: this one becomes it (its name was one bonus's: the base name comes from the game)
			it.n = nil
			items[p] = it
			add(c, "moved")
		else
			add(c, "dropped")
		end
		items[key] = nil
	end
	local L = r.ledger
	if type(L) == "table" then
		for _, kind in ipairs({"sales", "buys", "expired", "cancelled"}) do
			for _, e in ipairs(type(L[kind]) == "table" and L[kind] or {}) do
				if type(e) == "table" and plainOf(e.key) then e.key = plainOf(e.key) add(c, "refs") end
			end
		end
		for _, p in pairs(type(L.posts) == "table" and L.posts or {}) do
			if type(p) == "table" and plainOf(p.k) then p.k = plainOf(p.k) add(c, "refs") end
		end
	end
	return ids, #drop
end
-- the records whose names may need the game's base name ((b) and (c)); siblings = plain keys that had bonus records
local function nameCandidates(r, siblings)
	local list = r.bonusNames or {}
	for key, it in pairs(r.items or {}) do
		if type(it) == "table" then
			if key:find(":", 1, true) then
				if not it.n or it.n == "" or not X.BonusOfName(it.n) then list[key] = true end
			elseif type(it.n) == "string" and (siblings[key] or it.n:find(" of ", 1, true) or X.BonusOfName(it.n)) then
				list[key] = true
			end
		end
	end
	r.bonusNames = next(list) and list or nil
end
-- (a) runs at a login (X.InitDB) only when something can have brought such records or references in: the first time,
-- after Sync accounts merged other accounts' data (it writes XNAHDB.sync.at), after Load data (XNAHDB.backupLoad.t), or a
-- saved file of an older XNAH (no stamp). XNAH itself never makes other-bonus keys (X.KeyOfItemKey / X.KeyFromLink).
-- XNAHDB.bonusClean = the stamp of the last run (walking every item, the ledger and every character took ~100 ms of
-- every login). force = run anyway. The name lists the first time. -> the counts of this run, and whether it ran
local BONUS_CLEAN_V = 1
local function cleanStamp(db)
	local sync = type(db.sync) == "table" and db.sync.at or 0
	local load = type(db.backupLoad) == "table" and db.backupLoad.t or 0
	return BONUS_CLEAN_V .. ":" .. tostring(sync) .. ":" .. tostring(load)
end
X.BonusCleanStamp = cleanStamp -- (tests)
function X.CleanBonuses(db, force)
	db = db or X.db
	local stamp = cleanStamp(db)
	if not force and db.bonusClean == stamp and (db.bonusSplit or 0) >= BONUS_SPLIT_V then return {}, false end
	local c = {}
	local dropped = 0
	local firstTime = (db.bonusSplit or 0) < BONUS_SPLIT_V
	for _, r in pairs(db.realms or {}) do
		if type(r) == "table" then
			local ids, n = dropOthers(r, c)
			dropped = dropped + n
			if firstTime or n > 0 then nameCandidates(r, ids) end
		end
	end
	repointAll(db, c)
	X.suffixIndex = nil
	if firstTime then db.bonusSplit = BONUS_SPLIT_V end
	if firstTime or dropped > 0 or (c.refs or 0) > 0 then
		local rep = report(db)
		rep.t = (X.Now and X.Now()) or rep.t
		for k, v in pairs(c) do add(rep, k, v) end
		X.bonusSplitNew = true
	end
	db.bonusClean = stamp
	return c, true
end
-- (b) and (c), and the ledger once: needs the game's item classes and base names (asked for; what is not loaded yet
-- stays on the list). Sliced (X.Job); done(handled, left) at the end.
local NAME_SLICE = 150
local function ledgerToSplit(db, rep)
	for _, r in pairs(db.realms or {}) do
		local L = type(r) == "table" and r.ledger
		if type(L) == "table" then
			for _, kind in ipairs({"sales", "buys", "expired", "cancelled"}) do
				for _, e in ipairs(type(L[kind]) == "table" and L[kind] or {}) do
					local id = type(e) == "table" and type(e.key) == "string" and tonumber(e.key:match("^(%d+)$"))
					local family = id and X.BonusOfName(e.name)
					if family and X.IsGear(id) and X.BaseName(id) ~= e.name then
						e.key = id .. ":" .. family
						add(rep, "ledger")
					end
				end
			end
		end
	end
	if (rep.ledger or 0) > 0 and X.LedgerForget then X.LedgerForget() end
end
local function nameOne(r, key, rep)
	local it = r.items and r.items[key]
	local id = type(it) == "table" and (it.id or X.KeyID(key))
	if not id then return true end -- gone meanwhile
	if X.ItemGroup(id) == nil then return false end -- the game does not say what it is yet
	if not X.IsGear(id) then return true end -- not gear: its name is its own ("Elixir of the Owl")
	local base = X.BaseName(id)
	if not base then
		if C_Item.RequestLoadItemDataByID then X.Try(C_Item.RequestLoadItemDataByID, id) end
		return false
	end
	if key:find(":", 1, true) then
		-- (c) a Wrath / Protection record: base name + its bonus, when it has no full name of its own
		local ending = X.BonusEnding(key:match(":(%-?%d+)$"))
		if ending and (not it.n or it.n == "" or it.n == base) then
			it.n = base .. " " .. ending
			add(rep, "named")
			return true, true
		end
	elseif type(it.n) == "string" and #it.n > #base + 1 and it.n:sub(1, #base + 1) == base .. " " then
		-- (b) the plain record under one bonus's name: the base name
		add(rep, X.BonusOfName(it.n) and "renamedWP" or "renamedOther")
		it.n = base
		return true, true
	end
	return true
end
function X.BonusNamesPass(done)
	local db = X.db
	local rep = report(db)
	if not db.bonusLedger then
		db.bonusLedger = true
		ledgerToSplit(db, rep)
	end
	local work = {}
	for _, r in pairs(db.realms or {}) do
		if type(r) == "table" and type(r.bonusNames) == "table" then
			for key in pairs(r.bonusNames) do work[#work + 1] = {r, key} end
		end
	end
	local i, handled, changed = 0, 0, false
	X.Job("bonus names", function()
		local stop = math.min(#work, i + NAME_SLICE)
		while i < stop do
			i = i + 1
			local r, key = work[i][1], work[i][2]
			local finished, named = nameOne(r, key, rep)
			if named then changed = true end
			if finished then
				r.bonusNames[key] = nil
				handled = handled + 1
			end
		end
		return i >= #work
	end, function()
		local left = 0
		for _, r in pairs(db.realms or {}) do
			if type(r) == "table" and type(r.bonusNames) == "table" then
				for _ in pairs(r.bonusNames) do left = left + 1 end
				if not next(r.bonusNames) then r.bonusNames = nil end
			end
		end
		rep.left = left
		if changed then X.Debounce("names", 2, function() X.Fire("XNAH_PRICES", "names") end) end
		if done then done(handled, left) end
	end)
end
-- the report in one line (/xnah debug, and a debug line after the login when something was done)
function X.BonusSplitText()
	local rep = X.db and X.db.bonusSplitReport
	if type(rep) ~= "table" then return nil end
	return string.format("random bonuses (only Wrath / Protection have records of their own): %d records of other " ..
		"bonuses dropped, %d became the plain record, %d references moved to the plain item, %d ledger entries moved to " ..
		"their Wrath / Protection record, %d plain records renamed to the base name (%d had a Wrath / Protection name), " ..
		"%d Wrath / Protection records named, %d names still waiting for the game",
		rep.dropped or 0, rep.moved or 0, rep.refs or 0, rep.ledger or 0, (rep.renamedWP or 0) + (rep.renamedOther or 0),
		rep.renamedWP or 0, rep.named or 0, rep.left or 0)
end
-- after login: the names, tried up to 3 times this session (20 s apart) while some still wait for the game
X.On("XNAH_LOGIN", function()
	local tries = 0
	local function run()
		tries = tries + 1
		X.BonusNamesPass(function(handled, left)
			if X.bonusSplitNew or handled > 0 then
				X.bonusSplitNew = nil
				local text = X.BonusSplitText()
				if text then X.Debug(text) end
			end
			if left > 0 and tries < 3 then X.After(20, run) end
		end)
	end
	X.After(6, run)
end)
