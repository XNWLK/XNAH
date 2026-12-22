-- XNAH test scenes, part 53: Save data / Load data by parts (Backup.lua, the tick boxes in the Your data window's Back
-- up part, UIData.lua). Save data loads the companion addon XNAH_Backup (load on demand) and puts the ticked parts into
-- its saved table XNAHBackupDB by reference; the game writes XNAH_Backup.lua at the reload. Load data loads the
-- companion (the game reads the file), shows what it holds with a tick box per part, and each ticked part replaces
-- that part of XNAHDB (realm parts: only the realms in the file), then a reload.
-- Stand-in (world.lua): W.companion = {installed, disabled, saved (the file's text), loaded, loads, writes}; W.logout()
-- writes both files as the game does when it closes; the companion's file is written only when it was loaded.
-- Run alone: node tools/test.js backup

local DAY = 86400
local function has(text, part) return type(text) == "string" and text:find(part, 1, true) ~= nil end
local function openData(X)
	W.env.SlashCmdList.XNAH("data")
	W.advance(1)
	-- the data health count (the sizes of the parts) a little per frame
	W.waitFor(function() return not X.DataHealthBusy() end, 30)
	W.advance(1)
	return X.UI.DataFrame()
end
local function backupShown(X)
	local f = X.UI.BackupFrame and X.UI.BackupFrame()
	return f and f:IsShown() and f or nil
end
-- the companion's file on disk, read back into a table
local function fileTable(text)
	if not text or text == "" then return nil end
	local env = {}
	local fn = assert(load(text, "=XNAH_Backup.lua", "t", env))
	fn()
	return env.XNAHBackupDB
end
local function text(v) return W.saveText(v, "x") end
local function count(t) local n = 0 for _ in pairs(t or {}) do n = n + 1 end return n end
-- a shown tick box under a window (by the start of its text, a part's name)
local function findTick(f, name)
	for _, c in ipairs(W.frames) do
		if c.kind == "CheckButton" and c:IsVisible() then
			local p, inside = c, false
			while p do if p == f then inside = true break end p = p.parent end
			if inside and W.plain(W.buttonText(c)):sub(1, #name) == name then return c end
		end
	end
end
local function tick(f, name)
	local c = findTick(f, name)
	if not c then error("no tick box " .. name) end
	return c
end
local PART_NAMES = {"Prices and price history", "Tracked items and lists", "Your sales and buys", "Characters and gold",
	"Recipes and vendor prices", "Notes on graphs", "Settings"}

-- a little of every part
local function someData(X, id, name, note, cut)
	local key = tostring(id)
	for k = 4, 0, -1 do X.Record(key, X.Now() - k * DAY - 60, 1000 + k, 1100 + k, 50, 5, name, 1) end
	X.SetWatched(key, true)
	X.NoteSet(X.Day(), note)
	X.S().cut = cut
	X.S().compareLists = {[key] = {k = {"2592"}}}
	local L = X.Ledger()
	L.sales = L.sales or {}
	L.sales[#L.sales + 1] = {t = X.Now() - DAY, key = key, count = 2, money = 2200, cut = 110, char = "Xn Ascalon"}
	X.db.chars = X.db.chars or {}
	X.db.chars[name .. " Seller"] = {money = 5000 + id, realm = X.realmKey, at = X.Now()}
	X.db.recipes[900000 + id] = {name = "Make " .. name, out = id, n = 1, r = {{2589, 2}}}
	X.db.vsell[id] = 10 + id
	return key
end
local function save(X, f, untick)
	for _, name in ipairs(untick or {}) do tick(f, name):Click() end
	W.click("Save data", f)
	W.click("Yes, save now", f)
end

T.scene("53 backup parts: only prices ticked -> the file holds only prices, XNAHDB unchanged; ticks remembered", function()
	local X = W.start()
	W.advance(5)
	local key = someData(X, 2589, "Linen Cloth", "big sale", 7)
	local f = openData(X)
	local scr = W.screen(f)
	for _, name in ipairs(PART_NAMES) do T.ok("tick box: " .. name, findTick(f, name) ~= nil, scr) end
	T.ok("every box ticked at first", tick(f, "Prices and price history"):GetChecked() and tick(f, "Settings"):GetChecked())
	T.ok("sizes shown", has(scr, "Prices and price history  ") and (has(scr, " KB") or has(scr, " bytes")), scr)
	local sizes = X.BackupSizes()
	T.ok("a size per part", sizes and sizes.prices and sizes.prices > 0 and sizes.settings and sizes.settings > 0 and
		sizes.notes and sizes.ledger and sizes.chars and sizes.recipes and sizes.tracked, sizes)
	-- the parts add up to about the whole file (only XNAH's bookkeeping is in no part)
	local res = X.DataHealth()
	local sum = 0
	for _, n in pairs(sizes) do sum = sum + n end
	T.ok("the parts are most of the file", sum <= res.total and sum > res.total * 0.6, {sum = sum, total = res.total})
	-- untick everything but the prices
	local untick = {}
	for i = 2, #PART_NAMES do untick[#untick + 1] = PART_NAMES[i] end
	for _, name in ipairs(untick) do tick(f, name):Click() end
	T.check("unticked: remembered in the settings", X.S().backupParts.tracked, false)
	T.ok("prices still ticked", X.BackupIsTicked("prices"))
	local before = text(W.env.XNAHDB)
	W.click("Save data", f)
	scr = W.screen(f)
	T.ok("the question names the size", has(scr, "Save now? 1 ticked part (about ") and has(scr, "into XNAH_Backup.lua"), scr)
	W.click("Yes, save now", f)
	T.check("reload asked from the click", W.reloadInClick, true)
	local B = W.env.XNAHBackupDB
	T.ok("the companion's table", type(B) == "table" and type(B.stamp) == "table")
	T.check("stamp: parts", B and table.concat(B.stamp.parts, ","), "prices")
	T.check("stamp: who", B and B.stamp.char, "Xn Ascalon")
	T.ok("stamp: the size", B and B.stamp.sizes.prices == sizes.prices)
	local rk = X.realmKey
	T.ok("by reference: the very same items table", B and B.realms[rk] and B.realms[rk].items == X.db.realms[rk].items)
	T.ok("no notes, no ledger in the realm", B and B.realms[rk].notes == nil and B.realms[rk].ledger == nil)
	T.check("no account parts", B and count(B.account), 0)
	T.ok("no settings", B and B.settings == nil and B.compareLists == nil)
	-- XNAHDB unchanged (but for the stamp of the last save)
	local now = W.env.XNAHDB
	local stamp = now.backup
	now.backup = nil
	T.check("XNAHDB itself unchanged", text(now), before)
	now.backup = stamp
	-- the game reloads: the file has the prices only
	X = W.reload()
	W.advance(3)
	local file = fileTable(W.companion.saved)
	T.ok("the file on disk", type(file) == "table")
	T.ok("file: the item", file and file.realms[rk].items[key] and file.realms[rk].items[key].n == "Linen Cloth")
	T.ok("file: no note, no setting, no tracked list", file and file.realms[rk].notes == nil and file.settings == nil and
		file.account.watch == nil)
	T.ok("file: a little bigger than the prices", #W.companion.saved > 0 and not has(W.companion.saved, "big sale"))
	scr = backupShown(X) and W.screen(backupShown(X)) or ""
	T.ok("the window lists the parts", has(scr, "In it: Prices and price history."), scr)
	-- the ticks stay after the reload
	T.ok("ticks remembered", X.BackupIsTicked("prices") and not X.BackupIsTicked("settings") and not X.BackupIsTicked("notes"))
	f = openData(X)
	T.ok("the boxes show it", tick(f, "Prices and price history"):GetChecked() and not tick(f, "Settings"):GetChecked())
	-- no box ticked: Save data says so
	tick(f, "Prices and price history"):Click()
	local asked = W.reloadAsked
	W.click("Save data", f)
	T.ok("nothing ticked: refused", has(W.screen(f), "Tick at least one part to save."), W.screen(f))
	T.ok("nothing ticked: no question", W.findButton("Yes, save now", f) == nil)
	T.check("nothing ticked: no reload", W.reloadAsked, asked)
	-- data unchanged after the reload
	T.ok("tracked", X.Watched(key))
	T.check("note", X.NoteGet(X.Day()), "big sale")
	T.check("setting", X.S().cut, 7)
end)

-- computer A: every part saved; -> the companion's file, XNAH.lua (after the reload)
local function computerA()
	W.reset()
	local X = W.login()
	W.advance(5)
	local key = someData(X, 2589, "Linen Cloth", "A note", 7)
	-- a record of another random bonus (only Wrath / Protection have their own): the login steps drop it
	X.db.realms[X.realmKey].items["13409:14299"] = {id = 13409, n = "Tearfall Bracers of the Owl", q = 2,
		cur = {t = X.Now(), min = 500, mkt = 500, qty = 1}}
	X.db.bonusClean = nil -- data from before the clean-up stamp: the login steps clean it
	local f = openData(X)
	save(X, f)
	X = W.reload()
	W.advance(3)
	-- XNAH.lua as A has it after its login steps (the game closes)
	return W.companion.saved, W.logout(), key
end

T.scene("53 backup parts: load replaces only the ticked parts; realms not in the file kept; cancel; loaded again", function()
	local fileA = computerA()
	T.ok("A's file", has(fileA, "Linen Cloth") and has(fileA, "A note"))
	-- computer B: data of its own and a second realm
	W.reset()
	local X = W.login()
	W.advance(5)
	X.S().oneRealm = false
	local keyB = someData(X, 2592, "Wool Cloth", "B note", 3)
	X.db.realms["Moonglade"] = {items = {["4306"] = {id = 4306, n = "Silk Cloth", cur = {t = X.Now(), min = 300, mkt = 300, qty = 5}}},
		scans = {}, notes = {[X.Day()] = {t = X.Now(), x = "Moon note"}}}
	local textB = W.logout()
	-- the received file goes into the folder with the game closed, then the game starts
	W.reset()
	W.companion.saved = fileA
	X = W.login(textB)
	W.advance(5)
	local rk = X.realmKey
	T.ok("the companion not loaded at login", W.companion.loaded == false and W.env.XNAHBackupDB == nil)
	local d = openData(X)
	W.click("Load data", d)
	local f = backupShown(X)
	T.ok("the steps", f and has(W.screen(f), "1.  Quit the game fully"))
	T.ok("the steps alone do not load it", W.companion.loaded == false)
	W.click("Open the file", f)
	T.ok("Open the file loads the companion in the click", W.companion.loaded == true and W.companion.loadInClick == true)
	local scr = W.screen(f)
	T.ok("who and when", has(scr, "The file XNAH_Backup.lua holds data saved") and has(scr, "by Xn Ascalon (XNAH 0.1.0)."), scr)
	T.ok("replace explained", has(scr, "Each ticked part replaces that part of your data; what you leave unticked stays as it is."), scr)
	for _, name in ipairs(PART_NAMES) do
		local c = findTick(f, name)
		T.ok("in the file, ticked: " .. name, c and c:GetChecked())
	end
	T.ok("sizes from the file", has(scr, "Prices and price history  (") and has(scr, "KB)") or has(scr, "bytes)"), scr)
	T.ok("the realms", has(scr, "only the realms in the file are replaced") and has(scr, "In the file: Stormreach."), scr)
	T.ok("no warnings", not has(scr, "newer than yours") and not has(scr, "loaded here before"), scr)
	-- keep only prices and notes
	for _, name in ipairs({"Tracked items and lists", "Your sales and buys", "Characters and gold", "Recipes and vendor prices",
		"Settings"}) do tick(f, name):Click() end
	W.click("Load the ticked parts", f)
	scr = W.screen(f)
	T.ok("the question", has(scr, "This replaces Prices and price history, Notes on graphs with the file's. Your other " ..
		"data stays. Your interface reloads to finish."), scr)
	-- Cancel: back to the file, nothing changed
	local beforeCancel = text(W.env.XNAHDB)
	W.click("Cancel", f)
	T.ok("cancel: back to the file", has(W.screen(f), "Tick what to load."))
	T.ok("cancel: ticks kept", not tick(f, "Settings"):GetChecked() and tick(f, "Notes on graphs"):GetChecked())
	T.check("cancel: no reload", W.reloadAsked, nil)
	T.check("cancel: nothing changed", text(W.env.XNAHDB), beforeCancel)
	-- Yes
	W.click("Load the ticked parts", f)
	W.click("Yes, load them", f)
	T.check("reload asked once", W.reloadAsked, 1)
	T.ok("from the click", W.reloadInClick == true)
	local db = W.env.XNAHDB
	T.ok("prices: the file's", db.realms[rk].items["2589"] ~= nil and db.realms[rk].items[keyB] == nil)
	T.ok("the other realm kept", db.realms["Moonglade"].items["4306"] ~= nil)
	T.ok("its note kept", db.realms["Moonglade"].notes[X.Day()] and db.realms["Moonglade"].notes[X.Day()].x == "Moon note")
	T.check("notes: the file's", db.realms[rk].notes[X.Day()] and db.realms[rk].notes[X.Day()].x, "A note")
	T.check("settings: yours", db.settings.cut, 3)
	T.ok("tracked: yours", db.watch[keyB] and not db.watch["2589"])
	T.ok("compare lists: yours", db.settings.compareLists[keyB] ~= nil and db.settings.compareLists["2589"] == nil)
	T.ok("ledger: yours", db.realms[rk].ledger.sales[1].key == keyB and #db.realms[rk].ledger.sales == 1)
	T.ok("characters: yours", db.chars["Wool Cloth Seller"] ~= nil and db.chars["Linen Cloth Seller"] == nil)
	T.ok("recipes: yours", db.recipes[902592] ~= nil and db.recipes[902589] == nil)
	T.ok("the other bonus record came with the prices", db.realms[rk].items["13409:14299"] ~= nil)
	T.ok("the file's stamp: loaded", W.env.XNAHBackupDB.stamp.used ~= nil)
	-- the reload: the game writes both files; XNAH's login steps run on the loaded data
	X = W.reload()
	W.advance(4)
	rk = X.realmKey
	T.ok("after the reload: prices", X.Items()["2589"] and X.Items()["2589"].cur.mkt == 1100 and not X.Items()[keyB])
	T.ok("login steps ran on them: the other bonus record dropped", X.Items()["13409:14299"] == nil)
	T.ok("the other realm still there", X.db.realms["Moonglade"].items["4306"] ~= nil)
	T.check("settings still yours", X.S().cut, 3)
	T.check("note", X.NoteGet(X.Day()), "A note")
	f = backupShown(X)
	scr = f and W.screen(f) or ""
	T.ok("the window", has(scr, "Data loaded") and has(scr, "Loaded from XNAH_Backup.lua: Prices and price history, Notes on graphs."), scr)
	T.ok("who and when", has(scr, "by Xn Ascalon (XNAH 0.1.0). Those parts are now exactly as in the file"), scr)
	T.ok("realms", has(scr, "replaced on Stormreach only."), scr)
	T.ok("the file stays", has(scr, "The file stays in your SavedVariables folder as it was"), scr)
	T.ok("chat line", #W.said("loaded from XNAH_Backup.lua: Prices and price history, Notes on graphs.") == 1, W.chat)
	local file = fileTable(W.companion.saved)
	T.ok("the file still holds everything", file and file.settings and file.settings.cut == 7 and file.account.watch["2589"])
	T.ok("its stamp says loaded", file and file.stamp.used ~= nil and file.stamp.usedBy == "Xn Ascalon")
	T.ok("the companion not loaded after the reload", W.companion.loaded == false)
	-- the next reload: no window, the file not written
	f:Hide()
	local writes = W.companion.writes
	X = W.reload()
	W.advance(4)
	T.ok("no window at the next reload", backupShown(X) == nil)
	T.check("the file not written again", W.companion.writes, writes)
	-- Open the file again: it says it was loaded before
	d = openData(X)
	W.click("Load data", d)
	W.click("Open the file", backupShown(X))
	T.ok("loaded before", has(W.screen(backupShown(X)), "It was loaded here before, on"), W.screen(backupShown(X)))
	T.check("nothing refused or blocked", table.concat(W.blocked or {}, ", "), "")
	T.ok("no restricted calls", #(W.restrictedCalls or {}) == 0, W.restrictedCalls)
end)

T.scene("53 backup parts: every part saved and loaded on another computer: identical", function()
	local fileA, xnahA = computerA()
	local A = fileTable(xnahA:gsub("^XNAHDB", "XNAHBackupDB"))
	W.X.SaveUnpackDB(A) -- (XNAH.lua keeps item records as lists, XNAH/SaveFormat.lua; records again as at a login)
	-- computer B: different data, the file put in place
	W.reset()
	local X = W.login()
	W.advance(5)
	someData(X, 2592, "Wool Cloth", "B note", 3)
	X.db.warbank = {items = {["2592"] = 3}, at = X.Now()}
	local textB = W.logout()
	W.reset()
	W.companion.saved = fileA
	X = W.login(textB)
	W.advance(5)
	local d = openData(X)
	W.click("Load data", d)
	W.click("Open the file", backupShown(X))
	W.click("Load the ticked parts", backupShown(X))
	T.ok("the question names every part", has(W.screen(backupShown(X)), "This replaces Prices and price history, Tracked " ..
		"items and lists, Your sales and buys, Characters and gold, Recipes and vendor prices, Notes on graphs, Settings " ..
		"with the file's."), W.screen(backupShown(X)))
	W.click("Yes, load them", backupShown(X))
	X = W.reload()
	W.advance(4)
	local Bd = W.env.XNAHDB
	local rk = X.realmKey
	local ta, tb = text(A.realms[rk].items), text(Bd.realms[rk].items)
	if ta ~= tb then local i = 1 while ta:sub(i, i) == tb:sub(i, i) do i = i + 1 end T.note("DIFF A: " .. ta:sub(i - 200, i + 200) .. " /// DIFF B: " .. tb:sub(i - 200, i + 200)) end
	T.check("prices identical", tb, ta)
	T.check("scans identical", text(Bd.realms[rk].scans), text(A.realms[rk].scans))
	T.check("ledger identical", text(Bd.realms[rk].ledger), text(A.realms[rk].ledger))
	T.check("notes identical", text(Bd.realms[rk].notes), text(A.realms[rk].notes))
	for _, field in ipairs({"watch", "watchOrder", "recipes", "known", "vsell", "vbuy"}) do
		T.check(field .. " identical", text(Bd[field] or {}), text(A[field] or {}))
	end
	T.check("compare lists identical", text(Bd.settings.compareLists), text(A.settings.compareLists))
	for _, s in ipairs({"cut", "oneRealm", "keepDays", "listSpark"}) do T.check("setting " .. s, Bd.settings[s], A.settings[s]) end
	T.ok("A's characters", Bd.chars["Linen Cloth Seller"] and Bd.chars["Linen Cloth Seller"].money == 5000 + 2589)
	T.ok("B's characters on that realm replaced", Bd.chars["Wool Cloth Seller"] == nil)
	T.ok("the account bank replaced (A had none)", Bd.warbank == nil or Bd.warbank.items["2592"] == nil)
	T.ok("tracked: A's", X.Watched("2589") and not X.Watched("2592"))
	T.check("note", X.NoteGet(X.Day()), "A note")
	T.check("setting", X.S().cut, 7)
end)

T.scene("53 backup parts: \"one realm\": the file's realm goes to yours; characters of other realms kept", function()
	local fileA = computerA() -- realm Stormreach
	W.reset()
	W.realm = "Moonglade"
	local X = W.login()
	W.advance(5)
	someData(X, 2592, "Wool Cloth", "B note", 3)
	X.db.chars["Far Away"] = {money = 77, realm = "Realm 77", at = X.Now()} -- (a name would be this realm: tests-65)
	local textB = W.logout()
	W.reset()
	W.realm = "Moonglade"
	W.companion.saved = fileA
	X = W.login(textB)
	W.advance(5)
	T.check("my realm", X.realmKey, "Moonglade")
	local d = openData(X)
	W.click("Load data", d)
	local f = backupShown(X)
	W.click("Open the file", f)
	local scr = W.screen(f)
	T.ok("the realm line", has(scr, "The file's Stormreach goes to your Moonglade (setting \"All my characters are on one realm\")."), scr)
	for _, name in ipairs({"Tracked items and lists", "Your sales and buys", "Recipes and vendor prices", "Notes on graphs",
		"Settings"}) do tick(f, name):Click() end
	W.click("Load the ticked parts", f)
	W.click("Yes, load them", f)
	X = W.reload()
	W.advance(4)
	T.ok("prices on my realm", X.Items()["2589"] ~= nil and X.Items()["2592"] == nil)
	T.ok("no realm of the file's name", X.db.realms["Stormreach"] == nil)
	T.ok("the file's characters, on my realm", X.db.chars["Linen Cloth Seller"] and X.db.chars["Linen Cloth Seller"].realm == "Moonglade")
	T.ok("my characters on my realm replaced", X.db.chars["Wool Cloth Seller"] == nil)
	T.ok("a character of another realm kept", X.db.chars["Far Away"] and X.db.chars["Far Away"].money == 77)
	T.ok("the window", has(W.screen(backupShown(X)), "replaced on Moonglade only."), W.screen(backupShown(X)))
end)

T.scene("53 backup parts: no file, an empty file, a newer version, the companion missing or switched off", function()
	-- no file
	local X = W.start()
	W.advance(5)
	local d = openData(X)
	W.click("Load data", d)
	W.click("Open the file", backupShown(X))
	local scr = W.screen(backupShown(X))
	T.ok("no file: said", has(scr, "No saved file found: there is no XNAH_Backup.lua in your SavedVariables folder, or it is empty."), scr)
	T.ok("no file: what to do", has(scr, "Put the file there with the game closed"), scr)
	T.ok("no file: no load button", W.findButton("Load the ticked parts", backupShown(X)) == nil)
	W.click("Back to the steps", backupShown(X))
	T.ok("back to the steps", has(W.screen(backupShown(X)), "1.  Quit the game fully"))
	T.check("no file: no reload", W.reloadAsked, nil)
	-- an empty file (a stamp without parts)
	W.reset()
	W.companion.saved = "XNAHBackupDB = {[\"stamp\"] = {[\"t\"] = 1, [\"parts\"] = {}}}\n"
	X = W.login()
	W.advance(5)
	d = openData(X)
	W.click("Load data", d)
	W.click("Open the file", backupShown(X))
	T.ok("empty file: said", has(W.screen(backupShown(X)), "The file XNAH_Backup.lua holds no data."), W.screen(backupShown(X)))
	-- a file of a newer XNAH: a warning, loading still possible
	local fileA = computerA()
	W.reset()
	W.companion.saved = fileA:gsub("%[\"ver\"%] = \"0.1.0\"", "[\"ver\"] = \"9.0.0\"")
	T.ok("version replaced in the test file", W.companion.saved ~= fileA)
	X = W.login()
	W.advance(5)
	d = openData(X)
	W.click("Load data", d)
	W.click("Open the file", backupShown(X))
	scr = W.screen(backupShown(X))
	T.ok("newer: warning", has(scr, "It was saved with XNAH 9.0.0, newer than yours (0.1.0): update XNAH first"), scr)
	T.ok("newer: still loadable", W.findButton("Load the ticked parts", backupShown(X)) ~= nil)
	-- the companion's folder missing: Save data and Load data say so, nothing happens
	W.reset()
	W.companion.installed = false
	X = W.login()
	W.advance(5)
	d = openData(X)
	W.click("Save data", d)
	W.click("Yes, save now", d)
	T.check("missing: no reload", W.reloadAsked, nil)
	T.ok("missing: no stamp", X.db.backup == nil)
	T.ok("missing: the line", has(W.screen(d), "Not saved: XNAH Backup could not be loaded (the window says why)."), W.screen(d))
	scr = backupShown(X) and W.screen(backupShown(X)) or ""
	T.ok("missing: the window says why", has(scr, "The XNAH_Backup folder is missing. It comes in the same zip as XNAH: " ..
		"put both folders, XNAH and XNAH_Backup, into Interface\\AddOns, then quit the game fully and start it again."), scr)
	W.click("Load data", d)
	W.click("Open the file", backupShown(X))
	T.ok("missing: Load data says so too", has(W.screen(backupShown(X)), "The XNAH_Backup folder is missing."), W.screen(backupShown(X)))
	-- switched off in the game's AddOns list
	W.reset()
	W.companion.disabled = true
	X = W.login()
	W.advance(5)
	d = openData(X)
	W.click("Load data", d)
	W.click("Open the file", backupShown(X))
	T.ok("switched off: said", has(W.screen(backupShown(X)), "XNAH Backup is switched off in the game's AddOns list."), W.screen(backupShown(X)))
	T.check("nothing refused or blocked", table.concat(W.blocked or {}, ", "), "")
	T.ok("no restricted calls", #(W.restrictedCalls or {}) == 0, W.restrictedCalls)
end)

T.scene("53 backup parts: refused while a scan runs or in combat; nothing of the game's touched", function()
	local fileA = computerA()
	W.reset()
	W.companion.saved = fileA
	local X = W.login()
	W.advance(5)
	local d = openData(X)
	W.click("Load data", d)
	local f = backupShown(X)
	W.click("Open the file", f)
	W.click("Load the ticked parts", f)
	X.scan.state = "reading"
	W.click("Yes, load them", f)
	T.check("scan: no reload", W.reloadAsked, nil)
	T.ok("scan: said", has(W.screen(f), "A scan is running: wait until it is done."), W.screen(f))
	T.ok("scan: nothing loaded", X.Items()["2589"] == nil)
	X.scan.state = "idle"
	W.enterCombat()
	W.click("Load the ticked parts", f)
	W.click("Yes, load them", f)
	T.check("combat: no reload", W.reloadAsked, nil)
	T.ok("combat: said", has(W.screen(f), "You are in combat: wait until it is over."), W.screen(f))
	W.leaveCombat()
	T.check("nothing refused or blocked", table.concat(W.blocked or {}, ", "), "")
	T.ok("no restricted calls", #(W.restrictedCalls or {}) == 0, W.restrictedCalls)
	T.ok("Escape closes the window", X.Contains(W.env.UISpecialFrames, "XNAHBackupFrame") ~= nil)
end)
