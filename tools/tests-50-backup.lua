-- XNAH test scenes, part 50: Save data / Load data (Backup.lua, the Back up part of the Your data window in
-- UIData.lua, /xnah save and /xnah load). Save data asks inside the window, loads the companion XNAH_Backup, puts the
-- ticked parts into XNAHBackupDB, notes a stamp in XNAHDB.backup and asks the game for a reload (only from the click);
-- the first login after it shows where the file is (a reload). A whole XNAH.lua copied right after a Save (a fresh
-- start with a stamp still pending) still says that a saved file was loaded. The parts themselves: tests-53.
-- Run alone: node tools/test.js backup

local DAY = 86400
local function has(text, part) return type(text) == "string" and text:find(part, 1, true) ~= nil end
local function openData(X)
	W.env.SlashCmdList.XNAH("data")
	W.advance(1)
	return X.UI.DataFrame()
end
local function backupShown(X)
	local f = X.UI.BackupFrame and X.UI.BackupFrame()
	return f and f:IsShown() and f or nil
end
-- a little of everything: prices, a tracked item, a note on the graphs, a setting
local function someData(X)
	for k = 4, 0, -1 do X.Record("2589", X.Now() - k * DAY - 60, 1000 + k, 1100 + k, 50, 5, "Linen Cloth", 1) end
	X.SetWatched("2589", true)
	X.NoteSet(X.Day(), "big sale")
	X.S().cut = 7
end
local FOLDER = "World of Warcraft\\_forever_\\WTF\\Account\\<your account name>\\SavedVariables\\"

T.scene("50 backup: Save data asks, stamps, reloads from the click; after the reload a window says where the file is", function()
	local X = W.start()
	W.advance(5)
	someData(X)
	local f = openData(X)
	T.ok("the window is open", f and f:IsShown())
	local scr = W.screen(f)
	T.ok("the Back up part", has(scr, "Back up"), scr)
	T.ok("not saved yet", has(scr, "Not saved with Save data yet."), scr)
	T.ok("Load data button", W.findButton("Load data", f) ~= nil)
	W.click("Save data", f)
	scr = W.screen(f)
	T.ok("asks first", has(scr, "Save now? Every part") and has(scr, "into XNAH_Backup.lua; your interface reloads."), scr)
	T.ok("no reload yet", W.reloadAsked == nil)
	T.ok("not loaded yet", W.companion.loaded == false)
	T.ok("Save / Load buttons hidden while asking", W.findButton("Save data", f) == nil and W.findButton("Load data", f) == nil)
	-- Cancel: nothing happens
	W.click("Cancel", f)
	T.ok("cancel: no reload", W.reloadAsked == nil)
	T.ok("cancel: no stamp", X.db.backup == nil)
	T.ok("cancel: the companion not loaded", W.companion.loaded == false)
	T.ok("cancel: the buttons are back", W.findButton("Save data", f) ~= nil)
	-- Yes
	W.click("Save data", f)
	W.click("Yes, save now", f)
	T.check("the reload asked for once", W.reloadAsked, 1)
	T.ok("the reload came from the click", W.reloadInClick == true)
	T.ok("the companion was loaded in the click", W.companion.loadInClick == true and W.companion.loads == 1)
	local b = W.env.XNAHDB.backup
	T.ok("stamp written", type(b) == "table")
	T.check("stamp: pending", b and b.pending, true)
	T.check("stamp: who", b and b.char, "Xn Ascalon")
	T.check("stamp: version", b and b.ver, "0.1.0")
	T.near("stamp: when", b and b.t or 0, X.Now(), 2)
	local savedAt = b.t
	-- the game reloads: both files are written (W.reload writes XNAHDB and XNAHBackupDB as text and reads XNAHDB back)
	X = W.reload()
	T.ok("the file holds the stamp, still pending", has(W.saved, "[\"pending\"] = true"))
	T.ok("the companion's file was written at the reload", has(W.companion.saved, "XNAHBackupDB = {"))
	T.ok("the companion is not loaded after the reload", W.companion.loaded == false and W.env.XNAHBackupDB == nil)
	W.advance(3)
	f = backupShown(X)
	T.ok("the window after the reload", f ~= nil)
	scr = f and W.screen(f) or ""
	T.ok("title", has(scr, "Your data is saved"), scr)
	T.ok("when and who", has(scr, "Saved " .. X.Date(savedAt) .. " by Xn Ascalon (XNAH 0.1.0)"), scr)
	local path = FOLDER .. "XNAH_Backup.lua"
	T.ok("the path in a copy line", has(scr, path), scr)
	T.check("the copy line's text", X.UI.BackupParts.path:GetText(), path)
	T.ok("the account folder explained", has(scr, "is the name of the folder under WTF\\Account that is not called SavedVariables"), scr)
	T.ok("XNAH_Backup.lua, not the .bak", has(scr, "Copy XNAH_Backup.lua, not XNAH_Backup.lua.bak"), scr)
	T.ok("it stays as it is", has(scr, "It stays as it is now: the game writes it again only when you press Save data again."), scr)
	T.ok("what is in it", has(scr, "In it: Prices and price history, Tracked items and lists, Your sales and buys, " ..
		"Characters and gold, Recipes and vendor prices, Notes on graphs, Settings."), scr)
	T.ok("what is not in it", has(scr, "key binding"), scr)
	T.check("stamp no longer pending", X.db.backup.pending, false)
	T.ok("a chat line too", #W.said("your data is saved to XNAH_Backup.lua") == 1, W.chat)
	T.ok("no 'loaded' line after a reload", #W.said("is loaded") == 0)
	-- the copy line: typing in it changes nothing
	local box = X.UI.BackupParts.path
	W.type(box, "something else", false)
	T.check("the copy line stays", box:GetText(), path)
	-- How to load it -> the steps
	W.click("How to load it", f)
	scr = W.screen(f)
	T.ok("the steps", has(scr, "Load data") and has(scr, "1.  Quit the game fully"), scr)
	-- the Your data window: when it was last saved
	local d = openData(X)
	scr = W.screen(d)
	T.ok("last saved shown", has(scr, "Last saved with Save data: " .. X.Date(savedAt) .. " by Xn Ascalon"), scr)
	-- the next reload: no window, the companion's file left as it is
	f:Hide()
	local saidBefore = #W.said("saved to XNAH_Backup.lua")
	X = W.reload()
	W.advance(3)
	T.ok("no window at the next reload", backupShown(X) == nil)
	T.ok("no chat line at the next reload", #W.said("saved to XNAH_Backup.lua") == saidBefore)
	T.check("the companion's file is not written again", W.companion.writes, 1)
	T.ok("the stamp stays (last saved)", X.db.backup and X.db.backup.t == savedAt)
	-- the data came through the reload unchanged
	T.ok("tracked", X.Watched("2589"))
	T.check("setting", X.S().cut, 7)
	T.check("note", X.NoteGet(X.Day()), "big sale")
end)

T.scene("50 backup: a whole XNAH.lua copied right after Save data, loaded on another computer: identical data and a window", function()
	local X = W.start()
	W.advance(5)
	someData(X)
	X.db.chars = X.db.chars or {}
	X.db.chars["Someone Else"] = {money = 123456, at = X.Now()}
	local f = openData(X)
	W.click("Save data", f)
	W.click("Yes, save now", f)
	X = W.reload()
	W.advance(3)
	-- the file as it is on disk right after the reload: the stamp still says pending (cleared only in the game's memory)
	local file = W.saved
	T.ok("the copied file: stamp pending", has(file, "[\"pending\"] = true"))
	local before = {}
	for _, part in ipairs({"watch", "watchOrder", "recipes", "vsell"}) do
		before[part] = W.saveText(W.env.XNAHDB[part] or {})
	end
	local itemsBefore = W.saveText(W.env.XNAHDB.realms)
	-- another computer: nothing there, then the received file goes in and the game starts (a fresh start)
	W.reset()
	W.START = W.START + 2 * DAY
	X = W.login(file)
	W.advance(4)
	f = backupShown(X)
	T.ok("the window at the first login", f ~= nil)
	local scr = f and W.screen(f) or ""
	T.ok("title", has(scr, "Data loaded from a saved file"), scr)
	T.ok("who and when", has(scr, "saved with Save data on") and has(scr, "by Xn Ascalon (XNAH 0.1.0)"), scr)
	T.ok("per realm", has(scr, "Prices are kept per realm"), scr)
	T.ok("no version warning (same version)", not has(scr, "newer than yours"), scr)
	T.ok("chat line", #W.said("data from the backup saved on") == 1 and #W.said("by Xn Ascalon is loaded.") == 1, W.chat)
	T.check("stamp cleared", X.db.backup.pending, false)
	-- identical: the parts that do not change at login
	for part, text in pairs(before) do T.check("same " .. part, W.saveText(W.env.XNAHDB[part] or {}), text) end
	T.ok("tracked", X.Watched("2589"))
	T.check("setting", X.S().cut, 7)
	T.ok("prices", X.Items()["2589"] and X.Items()["2589"].cur and X.Items()["2589"].cur.mkt == 1100)
	T.check("note", X.NoteGet(X.Day() - 2), "big sale")
	T.ok("other characters come along", X.db.chars["Someone Else"] and X.db.chars["Someone Else"].money == 123456)
	T.ok("same history", has(W.saveText(W.env.XNAHDB.realms), "Linen Cloth") and #itemsBefore > 0)
	-- the next start: nothing more
	f:Hide()
	X = W.reload()
	W.advance(4)
	T.ok("no window at the next login", backupShown(X) == nil)
	-- a file saved by a newer XNAH: a warning
	W.reset()
	local newer = file:gsub("%[\"ver\"%] = \"0.1.0\"", "[\"ver\"] = \"9.0.0\"")
	T.ok("version replaced in the test file", newer ~= file)
	X = W.login(newer)
	W.advance(4)
	scr = backupShown(X) and W.screen(backupShown(X)) or ""
	T.ok("newer version: warning", has(scr, "It was saved with XNAH 9.0.0, newer than yours (0.1.0)"), scr)
	T.ok("version compare", X.BackupNewer("0.14.1", "0.14.0") and not X.BackupNewer("0.14.0", "0.14.0") and
		not X.BackupNewer("0.9.0", "0.14.0") and X.BackupNewer("1.0", "0.99.9"))
end)

T.scene("50 backup: a whole XNAH.lua copied after the game closed loads without a window; refused while a scan runs", function()
	local X = W.start()
	W.advance(5)
	someData(X)
	local f = openData(X)
	W.click("Save data", f)
	W.click("Yes, save now", f)
	X = W.reload()
	W.advance(3)
	-- the game closes: the file is written again, the stamp no longer pending
	local file = W.saveText(W.env.XNAHDB)
	T.ok("closed: stamp not pending", has(file, "[\"pending\"] = false"))
	W.reset()
	X = W.login(file)
	W.advance(4)
	T.ok("no window", backupShown(X) == nil)
	T.ok("no chat line", #W.said("is loaded") == 0)
	T.ok("the data is there all the same", X.Watched("2589") and X.S().cut == 7)
	-- a scan running: Save data says so and does not ask
	X.scan.state = "reading"
	f = openData(X)
	W.click("Save data", f)
	local scr = W.screen(f)
	T.ok("scan: refused", has(scr, "A scan is running: wait until it is done."), scr)
	T.ok("scan: no Yes button", W.findButton("Yes, save now", f) == nil)
	T.ok("scan: no reload", W.reloadAsked == nil)
	T.ok("scan: the companion not loaded", W.companion.loaded == false)
	X.scan.state = "idle"
end)

T.scene("50 backup: /xnah save and /xnah load; Escape closes the window; nothing of the game's touched", function()
	local X = W.start()
	W.advance(5)
	W.env.SlashCmdList.XNAH("save")
	W.advance(1)
	local d = X.UI.DataFrame()
	T.ok("/xnah save opens Your data", d and d:IsShown())
	local scr = W.screen(d)
	T.ok("/xnah save asks there", has(scr, "Save now?"), scr)
	T.ok("/xnah save: no reload without the click", W.reloadAsked == nil)
	W.click("Cancel", d)
	d:Hide()
	W.env.SlashCmdList.XNAH("load")
	W.advance(1)
	local f = backupShown(X)
	T.ok("/xnah load opens the steps", f ~= nil)
	scr = f and W.screen(f) or ""
	for _, part in ipairs({"1.  Quit the game fully (a file put there while the game runs may not be seen).",
		"2.  Put the XNAH_Backup.lua you received into this folder. It must be called exactly XNAH_Backup.lua.",
		FOLDER,
		"rename it first, for example to \"XNAH_Backup my old.lua\"",
		"3.  Start the game, open Your data (/xnah data), press Load data and then Open the file.",
		"Press Open the file now.",
		"A whole XNAH.lua (from Save data of XNAH 0.15 or 0.16, or copied by hand) holds all of XNAH's data"}) do
		T.ok("load step: " .. part:sub(1, 30), has(scr, part), scr)
	end
	T.check("the copy line holds the folder", X.UI.BackupParts.path:GetText(), FOLDER)
	T.ok("the steps do not load the companion", W.companion.loaded == false)
	T.ok("Escape closes it", X.Contains(W.env.UISpecialFrames, "XNAHBackupFrame") ~= nil)
	T.check("above the Your data window", f and f:GetFrameStrata(), "FULLSCREEN_DIALOG")
	T.ok("help lines", #W.said("/xnah save") == 0)
	W.env.SlashCmdList.XNAH("help")
	T.ok("help: save", #W.said("/xnah save - save the parts of XNAH's data ticked in Your data to their own file, XNAH_Backup.lua") == 1)
	T.ok("help: load", #W.said("/xnah load - load the parts of a saved XNAH_Backup.lua") == 1)
	T.check("nothing refused or blocked", table.concat(W.blocked or {}, ", "), "")
	T.ok("no restricted calls", #(W.restrictedCalls or {}) == 0, W.restrictedCalls)
end)
