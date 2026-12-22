-- Start-up, slash commands, the key binding.
local ADDON, X = ...

X.On("ADDON_LOADED", function(name)
	if name ~= ADDON then return end
	X.InitDB()
	X.Fire("XNAH_READY")
end)
-- the realm: asked at login and again a little later (right at login the game may not know it yet)
function X.CheckRealm()
	if not X.db then return end
	local key, sure = X.RealmKey()
	if key ~= X.realmKey then
		X.realmKey = key
		X.Debug("realm: " .. key .. (sure and "" or " (the game does not say yet)"))
	end
	-- remembered once the game says it (with one realm: the first one stays)
	if sure and not (X.S().oneRealm and type(X.db.lastRealm) == "string" and X.db.lastRealm:find("^Realm %d")) then
		X.db.lastRealm = key
	end
	if X.MigrateRealms(key) > 0 then
		X.statsCache = setmetatable({}, {__mode = "k"})
		X.Fire("XNAH_PRICES")
	end
	return sure
end
X.On("PLAYER_LOGIN", function()
	if not X.db then X.InitDB() end
	X.CheckRealm()
	X.Realm()
	X.Fire("XNAH_LOGIN")
	local tries = 0
	local function again()
		tries = tries + 1
		if not X.CheckRealm() and tries < 12 then X.After(5, again) end
	end
	X.After(2, again)
end)
X.On("PLAYER_ENTERING_WORLD", function() if X.db then X.CheckRealm() end end)

-- [[ blocked by the game ]] when the game says "XNAH has been blocked from an action only available to the Blizzard
-- UI", a red line in chat says which action it was, so it can be reported (once per action per session; the game's own
-- message does not say which). XNAH never does protected actions itself, so this means some XNAH code ran inside the
-- game's own code and the game then refused its own action (in v0.9.0: the bank opened empty after the auction house).
X.ISSUES = "https://github.com/XNWLK/XNAH/issues"
local blockedSeen = {}
local function blocked(kind, addon, what)
	if addon ~= ADDON then return end
	what = tostring(X.Plain(what) or "an unknown action")
	if blockedSeen[what] then return end
	blockedSeen[what] = true
	X.Print("|cffff4040the game " .. kind .. " this action and blamed XNAH: " .. what .. " (XNAH " .. tostring(X.VERSION) ..
		"). Please report it, with a screenshot, at " .. X.ISSUES .. "|r")
end
X.On("ADDON_ACTION_FORBIDDEN", function(addon, what) blocked("refused", addon, what) end)
X.On("ADDON_ACTION_BLOCKED", function(addon, what) blocked("blocked", addon, what) end)

-- [[ deleting a realm's data ]] (/xnah forget, /xnah forget all, the buttons in Settings: UIScan.lua; they ask first)
--   X.ForgetPrices(realmKey) only what Save data calls "Prices and price history" (X.BackupPartOf, Backup.lua): sales,
--     buys, gold history, time at the auction house and notes stay
--   X.ForgetRealm(realmKey) everything XNAH keeps for that realm
-- realmKey nil = this realm. Both say in chat what was done and return true; while a scan or Slim down runs, or in
-- combat, they do nothing, say why and return false, why. When the next full scan may be tried (scanNext) stays: that
-- is the auction house's own waiting time, not data. Tracked items, characters, recipes, vendor prices and settings
-- belong to no realm and stay.
local function forget(key, what, all)
	key = key or X.realmKey or X.RealmKey()
	local r = X.db.realms[key]
	if not r then
		X.Print("there is no data of " .. key .. " to delete")
		return false, "no data"
	end
	local why = X.BackupBlocked and X.BackupBlocked()
	if why then
		X.Print("nothing was deleted. " .. why)
		return false, why
	end
	for field in pairs(r) do
		if field ~= "scanNext" and (all or X.BackupPartOf(field, true) == "prices") then r[field] = nil end
	end
	r.items, r.scans = {}, {}
	-- what was worked out from the old data goes too
	X.statsCache = setmetatable({}, {__mode = "k"})
	X.suffixIndex = nil
	if X.TrendsForget then X.TrendsForget() end
	if X.LedgerForget then X.LedgerForget() end
	if X.DataHealthForget then X.DataHealthForget() end
	X.Fire("XNAH_PRICES")
	if all then X.Fire("XNAH_LEDGER") end
	X.Print(what .. " of " .. key .. " deleted")
	return true
end
function X.ForgetPrices(key) return forget(key, "prices and price history", false) end
function X.ForgetRealm(key) return forget(key, "all data", true) end
-- the questions asked before (the same words everywhere; "Sync accounts" joins the prices of all accounts, so it would
-- bring them back)
local function syncNote()
	return type(X.db.sync) == "table" and " Sync accounts brings the prices back from your other accounts." or ""
end
function X.ForgetPricesText(key)
	return "Delete all prices and the price history of " .. (key or X.realmKey or X.RealmKey()) ..
		"? This cannot be undone. Your sales, purchases, gold history and notes stay." .. syncNote()
end
function X.ForgetRealmText(key)
	return "Delete EVERYTHING of " .. (key or X.realmKey or X.RealmKey()) .. ": prices and price history, your sales, " ..
		"purchases, expired and cancelled auctions, your gold history, your time at the auction house and your notes on " ..
		"graphs? This cannot be undone." .. syncNote()
end

local HELP = {
	"/xnah - open or close the window (it also opens by itself beside the auction house)",
	"/xnah scan - full scan (auction house open; about every 15 minutes)",
	"/xnah tracked - search your tracked items (auction house open)",
	"/xnah <item name or link> - show that item",
	"/xnah settings - the settings",
	"/xnah data - your data: how big it is, slim it down, copy it into a spreadsheet",
	"/xnah save - save the parts of XNAH's data ticked in Your data to their own file, XNAH_Backup.lua (asks first, then reloads), to back them up or copy them",
	"/xnah load - load the parts of a saved XNAH_Backup.lua (a backup, or from another computer): the steps, then what the file holds",
	"/xnah raw [n] - print the first n auctions of the last full scan as the game gives them (to check prices)",
	"/xnah perf - what XNAH is doing and how much memory it uses",
	"/xnah size 120 - window size in % (60 to 160; 100 = normal)",
	"/xnah debug - more messages",
	"/xnah dc - check the click search on items in XNAH and the Search AH button (/xnah dc on: a line for each click and double-click, /xnah dc off)",
	"/xnah forget - delete this realm's prices and price history (asks first); your sales, purchases, gold history and notes stay",
	"/xnah forget all - delete everything of this realm, also your sales, purchases, gold history and notes (asks first)",
}
SLASH_XNAH1 = "/xnah"
SlashCmdList.XNAH = function(msg)
	msg = X.Trim(msg or "")
	local cmd, rest = msg:match("^(%S*)%s*(.-)$")
	cmd = (cmd or ""):lower()
	if cmd == "" then
		if X.Toggle then X.Toggle() end
	elseif cmd == "scan" then
		X.FullScan(rest == "force")
	elseif cmd == "tracked" or cmd == "watch" then
		X.ScanItems()
	elseif cmd == "settings" or cmd == "options" then
		X.UI.Open("scan")
	elseif cmd == "data" then
		if X.UI.OpenData then X.UI.OpenData() end
	elseif cmd == "save" or cmd == "load" then
		local fn = cmd == "save" and X.UI.DataAskSave or X.UI.ShowBackupLoad
		if fn and X.BackupSaveNow then fn()
		else X.Print("Backup.lua is not loaded: quit the game fully and start it again (a /reload does not load new files)") end
	elseif cmd == "raw" then
		X.RawDump(tonumber(rest) or 5)
	elseif cmd == "size" then
		local n = tonumber(rest)
		if not n then X.Print("window size: " .. math.floor(X.S().uiScale * 100 + 0.5) .. "% (type /xnah size 120 to change it)") return end
		X.UI.SetScale(n / 100)
		X.Print("window size: " .. math.floor(X.S().uiScale * 100 + 0.5) .. "%")
	elseif cmd == "perf" then
		X.Perf()
	elseif cmd == "dc" then
		if X.SearchClickReport then
			local ok, err = pcall(X.SearchClickReport, rest)
			if not ok then X.Print("the click check could not run: " .. tostring(err)) end
		else
			X.Print("SearchClick.lua is not loaded: quit the game fully and start it again (a /reload does not load new files)")
		end
	elseif cmd == "debug" then
		X.S().debug = not X.S().debug
		X.Print("debug " .. (X.S().debug and "on" or "off"))
		local split = X.S().debug and X.BonusSplitText and X.BonusSplitText()
		if split then X.Print("|cff999999" .. split .. "|r") end
		if X.S().debug and X.LedgerMailTimes then X.Print("|cff999999" .. X.LedgerMailTimes() .. "|r") end
	elseif cmd == "forget" then
		local realm, what = X.realmKey or X.RealmKey(), rest:lower()
		if what == "" then
			X.Confirm(X.ForgetPricesText(realm), function() X.ForgetPrices(realm) end)
		elseif what == "all" then
			X.Confirm(X.ForgetRealmText(realm), function() X.ForgetRealm(realm) end)
		else
			X.Print("/xnah forget deletes this realm's prices, /xnah forget all deletes everything of it (both ask first)")
		end
	elseif cmd == "help" or cmd == "?" then
		for _, l in ipairs(HELP) do X.Print(l) end
	else
		-- an item: a link, or a name
		local key = X.KeyFromLink(msg)
		if not key then
			local found = X.Find(msg, 1)
			key = found[1]
		end
		if key and X.ShowItem then X.ShowItem(key)
		else X.Print("no item found for \"" .. msg .. "\" (/xnah help)") end
	end
end

-- key binding (Bindings.xml)
BINDING_HEADER_XNAH = "XNAH"
BINDING_NAME_XNAH_TOGGLE = "Open / close XNAH"
function XNAH_Toggle()
	if X.Toggle then X.Toggle() end
end
