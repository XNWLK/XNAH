-- Save data / Load data: the parts of XNAH's data you pick, as one file to back up or carry to another computer.
-- An addon cannot write or read files. The game writes an addon's saved table to WTF\Account\<account>\SavedVariables\
-- only at a /reload or logout, and only for addons that are loaded. XNAH's own data is XNAHDB (XNAH.lua), always whole.
-- So Save data uses a second, tiny addon shipped in the same zip, XNAH_Backup (LoadOnDemand, its saved table is
-- XNAHBackupDB, its file XNAH_Backup.lua). The game loads it only when XNAH asks:
--   Save data = load the companion (C_AddOns.LoadAddOn), put the ticked parts into XNAHBackupDB BY REFERENCE (the same
--     tables as in XNAHDB: nothing is copied, XNAHDB is never changed) with a stamp, then a reload: the game writes
--     XNAH_Backup.lua with only those parts. In later sessions the companion is not loaded, so its file stays as it is.
--   Load data = the steps (put a received XNAH_Backup.lua in place with the game closed), then "Open the file": load the
--     companion (the game reads the file), show what it holds, a tick box per part. Each ticked part REPLACES that part
--     of XNAHDB (realm parts: only the realms in the file; your other realms stay), then a reload: the game writes
--     XNAH.lua, and XNAH's login steps (InitDB's cleanups, the realm joins) run on the loaded data as at every login.
--     The file is left as it was (only a note "loaded on ..." is added to its stamp), so it can be loaded again.
-- XNAHBackupDB = {stamp = {t, char, ver, parts = {key, ...}, sizes = {[key] = bytes}, realms = {key, ...}, used, usedBy},
--   realms = {[realm key] = {fields of the ticked realm parts}}, account = {XNAHDB fields of the ticked parts},
--   settings = {every setting but compareLists}, compareLists = the Compare lists (part "tracked")}
-- XNAHDB.backup = {t, char, ver, pending, parts} the last Save data (pending = true until the first login after it)
-- XNAHDB.backupLoad = {t, parts, from = {t, char, ver}, realms, pending} the last Load data
-- A whole XNAH.lua (Save data of XNAH 0.15 / 0.16, or copied by hand) still loads by hand with the game closed; the
-- first login with one copied right after such a save shows "Data loaded from a saved file" (isInitialLogin).
-- Only XNAH's own plain frames; LoadAddOn and ReloadUI only from clicks (UIData.lua, the window below).
local ADDON, X = ...
local K, UI = X.K, X.UI

-- the file, as the player finds it (the account folder's name is not known to the game's addon functions)
local ACCOUNT = "<your account name>"
local FOLDER = "World of Warcraft\\_forever_\\WTF\\Account\\" .. ACCOUNT .. "\\SavedVariables\\"
X.BACKUP_FOLDER = FOLDER
X.BACKUP_ADDON = "XNAH_Backup"
X.BACKUP_NAME = "XNAH_Backup.lua"
X.BACKUP_FILE = FOLDER .. X.BACKUP_NAME
X.BACKUP_WHOLE = FOLDER .. "XNAH.lua"

local W_WIDTH = 660
local TEXT_W = W_WIDTH - 40
local ORANGE = "|cffffa040"
local GREY = "|cff999999"
local GOLD = "|cffe6b422"
local GREEN = "|cff4ade80"
local function grey(t) return GREY .. t .. "|r" end

-- [[ the parts ]] (order = the order of the tick boxes)
X.BACKUP_PARTS = {
	{key = "prices", name = "Prices and price history", realm = true, tip = "The prices now and the price history of " ..
		"every item, with the weekday patterns and seller history, the list of scans, sales speed and market shape."},
	{key = "tracked", name = "Tracked items and lists", tip = "Your tracked items and their order, your Compare lists " ..
		"and the items you hid."},
	{key = "ledger", name = "Your sales and buys", realm = true, tip = "Sales, buys, expired and cancelled auctions, " ..
		"your postings and their deposits, and your time at the auction house."},
	{key = "chars", name = "Characters and gold", realm = true, tip = "Every character's gold, gold history, bags, bank, " ..
		"mail and auctions, the account bank and net worth over time."},
	{key = "recipes", name = "Recipes and vendor prices", tip = "Recipes learned from profession windows, who knows " ..
		"them, and vendor prices."},
	{key = "notes", name = "Notes on graphs", realm = true, tip = "Your notes on the graphs."},
	{key = "settings", name = "Settings", tip = "Every setting, the window's place and size and the minimap button."},
}
local PART = {}
for _, p in ipairs(X.BACKUP_PARTS) do PART[p.key] = p end
-- fields of a realm's table that belong to another part than "prices" (every other field of a realm is "prices")
local REALM_FIELDS = {ledger = "ledger", ahTime = "ledger", ahTimeFirst = "ledger", goldHist = "chars", homeGold = "chars",
	notes = "notes"}
-- fields of XNAHDB itself; any other field (v, cleanup, lastRealm, backup, the random-bonus marks, sync ...) is XNAH's
-- own bookkeeping and in no part. Settings: part "settings", except compareLists (part "tracked").
local DB_FIELDS = {watch = "tracked", watchOrder = "tracked", ignore = "tracked", chars = "chars", warbank = "chars",
	worth = "chars", worthTotal = "chars", worthNew = "chars", worthFix = "chars", worthBank = "chars",
	recipes = "recipes", known = "recipes", vsell = "recipes", vbuy = "recipes"}
-- the part of a field (inRealm = a field of a realm's table); nil = in no part
function X.BackupPartOf(field, inRealm)
	if inRealm then return REALM_FIELDS[field] or "prices" end
	if field == "settings" then return "settings" end
	return DB_FIELDS[field]
end
function X.BackupPartName(key) return PART[key] and PART[key].name or tostring(key) end
-- "Prices and price history, Settings"
function X.BackupNames(list)
	local out = {}
	for _, key in ipairs(list or {}) do out[#out + 1] = X.BackupPartName(key) end
	return table.concat(out, ", ")
end

-- the tick boxes of Save data (a part not in the setting is ticked)
X.Default("backupParts", {})
local function ticks()
	local s = X.S().backupParts
	if type(s) ~= "table" then s = {} X.S().backupParts = s end
	return s
end
function X.BackupIsTicked(key) return ticks()[key] ~= false end
function X.BackupSetTick(key, on) ticks()[key] = on and true or false end
-- the ticked parts, in order
function X.BackupTickedList()
	local out = {}
	for _, p in ipairs(X.BACKUP_PARTS) do if X.BackupIsTicked(p.key) then out[#out + 1] = p.key end end
	return out
end
-- the size of each part as the game writes it (from the data health count, XNAH_DATA when done), or nil
function X.BackupSizes()
	local res = X.DataHealth and X.DataHealth()
	return res and res.saveParts or nil
end

-- [[ the stamp of the last Save data ]]
function X.Backup()
	return X.db and type(X.db.backup) == "table" and X.db.backup or nil
end
-- "2026-12-03 14:05 by Xn Ascalon"
function X.BackupWhen(b)
	b = b or X.Backup()
	if not b or not b.t then return nil end
	return X.Date(b.t) .. (b.char and (" by " .. tostring(b.char)) or "")
end
-- why Save data / Load data cannot run now (nil: it can)
function X.BackupBlocked()
	if X.scan and X.scan.state and X.scan.state ~= "idle" then return "A scan is running: wait until it is done." end
	if X.DataSlimming and X.DataSlimming() then return "Slim down is running: wait until it is done." end
	if InCombatLockdown and InCombatLockdown() then return "You are in combat: wait until it is over." end
	return nil
end

-- "0.14.0" -> 0, 14, 0; a is newer than b?
local function newer(a, b)
	local pa, pb = {}, {}
	for n in tostring(a):gmatch("%d+") do pa[#pa + 1] = tonumber(n) end
	for n in tostring(b):gmatch("%d+") do pb[#pb + 1] = tonumber(n) end
	if #pa == 0 or #pb == 0 then return false end
	for i = 1, math.max(#pa, #pb) do
		local x, y = pa[i] or 0, pb[i] or 0
		if x ~= y then return x > y end
	end
	return false
end
X.BackupNewer = newer

-- [[ the companion addon ]] loaded on demand (only from a click); true, or false and why in plain words
local COMPANION_WHY = {
	MISSING = "The XNAH_Backup folder is missing. It comes in the same zip as XNAH: put both folders, XNAH and " ..
		"XNAH_Backup, into Interface\\AddOns, then quit the game fully and start it again.",
	DISABLED = "XNAH Backup is switched off in the game's AddOns list. Tick it there (the AddOns button at the " ..
		"character screen), then log in again.",
	INTERFACE_VERSION = "The game calls XNAH Backup out of date: put the XNAH_Backup folder of the same zip as your " ..
		"XNAH into Interface\\AddOns (or tick \"Load out of date AddOns\" in the game's AddOns list).",
}
local function companionWhy(reason)
	local r = tostring(reason or "?")
	if COMPANION_WHY[r] then return COMPANION_WHY[r] end
	local text = _G["ADDON_" .. r]
	return "The game did not load XNAH Backup (" .. (type(text) == "string" and text or r) .. "). Put both folders of " ..
		"the XNAH zip, XNAH and XNAH_Backup, into Interface\\AddOns and start the game again."
end
function X.BackupCompanion()
	local A = C_AddOns
	if not (A and A.LoadAddOn) then return false, companionWhy("NOT_AVAILABLE") end
	if A.IsAddOnLoaded and A.IsAddOnLoaded(X.BACKUP_ADDON) then return true end
	local ok, loaded, reason = pcall(A.LoadAddOn, X.BACKUP_ADDON)
	if ok and loaded then return true end
	return false, companionWhy(ok and reason or "?")
end

-- [[ Save data ]] the ticked parts by reference (nothing copied but the settings' first level)
function X.BackupBuild(set)
	local db = X.db
	local out = {realms = {}, account = {}}
	local anyRealm = false
	for _, p in ipairs(X.BACKUP_PARTS) do if p.realm and set[p.key] then anyRealm = true end end
	if anyRealm then
		for rk, r in pairs(db.realms or {}) do
			if type(r) == "table" then
				local copy = {}
				for field, v in pairs(r) do
					if set[X.BackupPartOf(field, true)] then copy[field] = v end
				end
				out.realms[rk] = copy
			end
		end
	end
	for field, v in pairs(db) do
		local p = DB_FIELDS[field]
		if p and set[p] then out.account[field] = v end
	end
	if set.settings then
		local s = {}
		for k, v in pairs(db.settings or {}) do if k ~= "compareLists" then s[k] = v end end
		out.settings = s
	end
	if set.tracked then out.compareLists = db.settings and db.settings.compareLists end
	return out
end
-- the last step of Save data: only ever called from the click on "Yes, save now". -> true, or false and why
function X.BackupSaveNow(list)
	local why = X.BackupBlocked()
	if why then return false, why end
	list = list or X.BackupTickedList()
	if #list == 0 then return false, "Tick at least one part to save." end
	local ok, why2 = X.BackupCompanion()
	if not ok then return false, why2, "companion" end
	local set = {}
	for _, key in ipairs(list) do set[key] = true end
	local data = X.BackupBuild(set)
	local sizes, all = {}, X.BackupSizes()
	for _, key in ipairs(list) do sizes[key] = all and all[key] or nil end
	local realms = {}
	for rk in pairs(data.realms) do realms[#realms + 1] = rk end
	table.sort(realms)
	local stamp = {t = X.Now(), char = X.CharKey(), ver = tostring(X.VERSION), parts = list, sizes = sizes, realms = realms}
	data.stamp = stamp
	XNAHBackupDB = data
	X.db.backup = {t = stamp.t, char = stamp.char, ver = stamp.ver, pending = true, parts = list}
	ReloadUI()
	return true
end

-- [[ Load data ]] what the file holds -> info, or nil and why ("nofile" / "empty")
function X.BackupFileInfo()
	local file = XNAHBackupDB
	if type(file) ~= "table" or type(file.stamp) ~= "table" then return nil, "nofile" end
	local st = file.stamp
	local have = {}
	for _, key in ipairs(type(st.parts) == "table" and st.parts or {}) do have[key] = true end
	local parts = {}
	for _, p in ipairs(X.BACKUP_PARTS) do if have[p.key] then parts[#parts + 1] = p.key end end
	if #parts == 0 then return nil, "empty" end
	local realms = {}
	for rk in pairs(type(file.realms) == "table" and file.realms or {}) do realms[#realms + 1] = rk end
	table.sort(realms)
	return {file = file, stamp = st, parts = parts, realms = realms, sizes = type(st.sizes) == "table" and st.sizes or {},
		newer = st.ver ~= nil and newer(st.ver, X.VERSION), used = st.used}
end
-- which of the file's realms replaces which of yours: {[your realm] = the file's realm}. With "All my characters are on
-- one realm" (the setting) the file's realm goes to yours: the same realm if the file has it, else the one with the
-- newest full scan (XNAH would join any other realm number into yours at the next login anyway).
function X.BackupRealmPick(fileRealms)
	local pick = {}
	if not X.S().oneRealm then
		for rk in pairs(fileRealms or {}) do pick[rk] = rk end
		return pick
	end
	local here = X.realmKey or X.RealmKey()
	local best, bestT
	for rk, r in pairs(fileRealms or {}) do
		local t = rk == here and math.huge or (type(r) == "table" and tonumber(r.lastFull) or 0)
		if not best or t > bestT or (t == bestT and rk < best) then best, bestT = rk, t end
	end
	if best then pick[here] = best end
	return pick
end

-- each part, put in place (file = XNAHBackupDB, pick = X.BackupRealmPick)
local APPLY = {}
local function realmPart(part, file, pick)
	local realms = X.db.realms
	for mine, theirs in pairs(pick) do
		local src = file.realms[theirs] or {}
		-- a file saved by XNAH after v0.19.0 keeps item records as lists (SaveFormat.lua): records again before they go in
		if X.SaveUnpackRealm then X.SaveUnpackRealm(src) end
		local r = realms[mine]
		if type(r) ~= "table" then r = {} realms[mine] = r end
		for field in pairs(r) do if X.BackupPartOf(field, true) == part then r[field] = nil end end
		for field, v in pairs(src) do if X.BackupPartOf(field, true) == part then r[field] = v end end
		r.items = r.items or {}
		r.scans = r.scans or {}
	end
end
local function accountPart(part, file)
	local fa = file.account or {}
	for field, p in pairs(DB_FIELDS) do if p == part then X.db[field] = fa[field] end end
end
function APPLY.prices(file, pick) realmPart("prices", file, pick) end
function APPLY.ledger(file, pick) realmPart("ledger", file, pick) end
function APPLY.notes(file, pick) realmPart("notes", file, pick) end
function APPLY.recipes(file)
	accountPart("recipes", file)
	local db = X.db
	db.recipes, db.vsell, db.vbuy = db.recipes or {}, db.vsell or {}, db.vbuy or {}
end
function APPLY.tracked(file)
	accountPart("tracked", file)
	X.db.watch = X.db.watch or {}
	X.db.settings.compareLists = file.compareLists
end
function APPLY.settings(file)
	local s = {}
	for k, v in pairs(file.settings or {}) do s[k] = v end
	s.compareLists = X.db.settings.compareLists -- part "tracked"
	for k, v in pairs(X.DEFAULTS) do if s[k] == nil then s[k] = X.Copy(v) end end
	X.db.settings = s
end
-- characters: yours on the realms the file covers (its realms, and the realms of its characters) are replaced by the
-- file's; your characters on other realms stay. The account bank is replaced (it belongs to the whole account).
function APPLY.chars(file, pick)
	realmPart("chars", file, pick)
	local db, fa = X.db, file.account or {}
	local one, here = X.S().oneRealm, X.realmKey or X.RealmKey()
	local function mapped(rk) return one and here or rk end
	local covers = {}
	for mine in pairs(pick) do covers[mine] = true end
	for _, c in pairs(fa.chars or {}) do if type(c) == "table" and c.realm then covers[mapped(c.realm)] = true end end
	db.chars, db.worth, db.worthTotal = db.chars or {}, db.worth or {}, db.worthTotal or {}
	db.worthNew, db.worthFix, db.worthBank = db.worthNew or {}, db.worthFix or {}, db.worthBank or {}
	for key, c in pairs(db.chars) do
		if type(c) ~= "table" or covers[c.realm] then
			db.chars[key], db.worth[key], db.worthNew[key], db.worthFix[key] = nil, nil, nil, nil
		end
	end
	-- (a character's net worth history comes with its marks: from which day it counts only running auctions, and
	-- whether its older points were checked - WorthRules.lua)
	local fw, fn, ff = fa.worth or {}, fa.worthNew or {}, fa.worthFix or {}
	for key, c in pairs(fa.chars or {}) do
		if type(c) == "table" then
			if c.realm then c.realm = mapped(c.realm) end
			db.chars[key] = c
			db.worth[key], db.worthNew[key], db.worthFix[key] = fw[key], fn[key], ff[key]
		end
	end
	local ft, fb = fa.worthTotal or {}, fa.worthBank or {}
	for mine in pairs(covers) do
		db.worthTotal[mine] = ft[pick[mine] or mine]
		db.worthBank[mine] = fb[pick[mine] or mine]
	end
	db.warbank = fa.warbank
end
-- settings first: "tracked" puts the Compare lists into the settings
local APPLY_ORDER = {"settings", "prices", "tracked", "ledger", "chars", "recipes", "notes"}

-- the last step of Load data: only ever called from the click on "Yes, load them". want = {[key] = true}.
-- -> true, or false and why
function X.BackupLoadNow(want)
	local why = X.BackupBlocked()
	if why then return false, why end
	local info = X.BackupFileInfo()
	if not info then return false, "No saved file is loaded." end
	local list = {}
	for _, key in ipairs(info.parts) do if want[key] then list[#list + 1] = key end end
	if #list == 0 then return false, "Tick at least one part to load." end
	local file, set = info.file, {}
	for _, key in ipairs(list) do set[key] = true end
	file.realms = type(file.realms) == "table" and file.realms or {}
	local pick = X.BackupRealmPick(file.realms)
	for _, key in ipairs(APPLY_ORDER) do if set[key] then APPLY[key](file, pick) end end
	local mine = {}
	for rk in pairs(pick) do mine[#mine + 1] = rk end
	table.sort(mine)
	local st = info.stamp
	st.used, st.usedBy = X.Now(), X.CharKey()
	X.db.backupLoad = {t = X.Now(), parts = list, from = {t = st.t, char = st.char, ver = st.ver}, realms = mine,
		pending = true}
	-- what was worked out from the old data is forgotten (the reload starts everything over anyway)
	X.statsCache = setmetatable({}, {__mode = "k"})
	X.suffixIndex = nil
	if X.TrendsForget then X.TrendsForget() end
	if X.LedgerForget then X.LedgerForget() end
	if X.DataHealthForget then X.DataHealthForget() end
	ReloadUI()
	return true
end

-- [[ the window ]] one window, several uses: "saved" (after Save data), "load" (the steps of Load data), "file" (what
-- the file holds, with a tick box per part), "loaded" (after Load data), "whole" (a whole XNAH.lua just came in)
local frame
local B = {lines = {}, checks = {}, btns = {}, want = {}}

local function line(i)
	local l = B.lines[i]
	if not l then
		l = K.Label(frame, "", "GameFontHighlight")
		l:SetWidth(TEXT_W)
		l:SetWordWrap(true)
		l:SetSpacing(2)
		B.lines[i] = l
	end
	return l
end
local function check(i)
	local c = B.checks[i]
	if not c then
		c = K.Check(frame, "", function(on)
			if B.checkKey[i] then B.want[B.checkKey[i]] = on end
			if B.onTick then B.onTick() end
		end)
		B.checks[i] = c
	end
	return c
end
local function button(i)
	local b = B.btns[i]
	if not b then
		b = K.Button(frame, "", 150, 22)
		B.btns[i] = b
	end
	return b
end

local function build()
	frame = K.Panel(UIParent, W_WIDTH, 400, K.colors.bg)
	_G.XNAHBackupFrame = frame
	-- above the Your data window (DIALOG, comes to the front when clicked), so Load data opens on top of it
	frame:SetFrameStrata("FULLSCREEN_DIALOG")
	frame:SetPoint("CENTER", 0, 40)
	frame:EnableMouse(true)
	frame:SetMovable(true)
	frame:SetClampedToScreen(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
	tinsert(UISpecialFrames, "XNAHBackupFrame")
	B.title = K.Label(frame, "", "GameFontNormalLarge")
	B.title:SetPoint("TOPLEFT", 16, -14)
	local close = K.Button(frame, "X", 24, 22, function() frame:Hide() end)
	close:SetPoint("TOPRIGHT", -8, -9)
	K.Tooltip(close, "Close", "Escape closes it too.")
	-- the path: a line to select and copy (typing in it changes nothing)
	B.path = K.Edit(frame, TEXT_W - 10)
	B.path:SetScript("OnTextChanged", function(self, user)
		if user then
			self:SetText(B.pathText or "")
			self:HighlightText()
		end
	end)
	B.path:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
	B.path:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	frame:SetScript("OnShow", function() frame:SetScale(UI.ClampScale(X.S().uiScale)) end)
	frame:SetScript("OnHide", function() B.path:ClearFocus() end)
	frame:Hide()
end

-- the tick boxes of one entry "@parts" (B.rows = {{key, text, tip}})
local function placeChecks(y)
	for i, row in ipairs(B.rows or {}) do
		local c = check(i)
		B.checkKey[i] = row.key
		c:ClearAllPoints()
		c:SetPoint("TOPLEFT", 26, y)
		c.label:SetText(row.text)
		c:SetChecked(B.want[row.key] == true)
		K.Tooltip(c, X.BackupPartName(row.key), row.tip)
		c:Show()
		y = y - 24
	end
	return y - 4
end

-- lays the lines out top to bottom: a text, "" (a small gap), "@path" (the copy line), "@parts" (the tick boxes);
-- buttons = {{text, fn}, ...} placed right to left after "Close" (nil: only Close)
local function layout(title, entries, buttons)
	if not frame then build() end
	B.title:SetText(GOLD .. "XNAH|r  " .. title)
	for _, l in ipairs(B.lines) do l:Hide() end
	for _, c in ipairs(B.checks) do c:Hide() end
	for _, b in ipairs(B.btns) do b:Hide() end
	B.path:Hide()
	B.checkKey = {}
	local y, n = -48, 0
	for _, e in ipairs(entries) do
		if e == "" then
			y = y - 6
		elseif e == "@path" then
			B.path:ClearAllPoints()
			B.path:SetPoint("TOPLEFT", 26, y - 2)
			B.path:SetText(B.pathText or "")
			B.path:SetCursorPosition(0)
			B.path:Show()
			y = y - 30
		elseif e == "@parts" then
			y = placeChecks(y)
		else
			n = n + 1
			local l = line(n)
			l:ClearAllPoints()
			l:SetPoint("TOPLEFT", 20, y)
			l:SetText(e)
			l:Show()
			y = y - math.max(14, l:GetStringHeight() or 0) - 8
		end
	end
	local all = {{"Close", function() frame:Hide() end}}
	for _, b in ipairs(buttons or {}) do all[#all + 1] = b end
	local prev
	for i, spec in ipairs(all) do
		local b = button(i)
		b:SetText(spec[1])
		b:SetWidth(i == 1 and 100 or 150)
		b:SetScript("OnClick", spec[2])
		b:ClearAllPoints()
		if prev then b:SetPoint("RIGHT", prev, "LEFT", -8, 0) else b:SetPoint("BOTTOMRIGHT", -16, 14) end
		b:Show()
		prev = b
	end
	frame:SetHeight(-y + 50)
	frame:Show()
	frame:Raise()
	return frame
end

local function step(n, text) return GOLD .. n .. ".|r  " .. text end
local function sizeText(bytes) return bytes and grey("  (" .. X.SizeText(bytes) .. ")") or "" end
local ACCOUNT_HELP = grey(ACCOUNT .. " is the name of the folder under WTF\\Account that is not called " ..
	"SavedVariables. With more than one WoW account there is a folder for each: take the one of the account you play on.")
local NOT_IN = grey("Not in it: your key binding for XNAH (the game keeps key bindings in its own files).")
local REALM_NOTE = "Prices, sales and buys, gold history and notes are kept per realm: only the realms in the file are " ..
	"replaced, your other realms stay as they are."

-- after Save data: where the file is and what is in it
function UI.ShowBackupSaved(b)
	b = b or X.Backup() or {}
	B.pathText = b.parts and X.BACKUP_FILE or X.BACKUP_WHOLE
	local list = {
		"Saved " .. (X.BackupWhen(b) or "just now") .. " (XNAH " .. tostring(b.ver or X.VERSION) .. ") into a file of its " ..
			"own, in your World of Warcraft folder:",
		"@path",
		grey("Click the line to select it, then press Ctrl+C to copy it."),
		ACCOUNT_HELP,
		"",
		"In it: " .. GOLD .. (b.parts and X.BackupNames(b.parts) or "everything XNAH keeps") .. "|r.",
		(b.parts and ("Copy " .. GOLD .. X.BACKUP_NAME .. "|r, not XNAH_Backup.lua.bak (the game's older copy). It stays as it is " ..
			"now: the game writes it again only when you press Save data again.") or "Copy XNAH.lua now or with the game closed."),
		NOT_IN,
		"",
		"To use the file on another computer, or to go back to it later: Load data shows how.",
	}
	return layout("Your data is saved", list, {{"How to load it", function() UI.ShowBackupLoad() end}})
end

-- the steps of Load data
function UI.ShowBackupLoad()
	B.pathText = X.BACKUP_FOLDER
	return layout("Load data", {
		"Load data puts the parts of a saved " .. X.BACKUP_NAME .. " (from Save data, yours or someone else's) into your " ..
			"data. You pick the parts: each one you pick replaces that part of your data, everything else stays.",
		"",
		step(1, "Quit the game fully (a file put there while the game runs may not be seen)."),
		step(2, "Put the " .. X.BACKUP_NAME .. " you received into this folder. It must be called exactly " ..
			X.BACKUP_NAME .. ". To keep your own, rename it first, for example to \"XNAH_Backup my old.lua\"."),
		"@path",
		ACCOUNT_HELP,
		step(3, "Start the game, open Your data (/xnah data), press Load data and then Open the file."),
		"",
		"The file is already there (your own Save data, or put there before the game started)? Press Open the file now.",
		grey("A whole XNAH.lua (from Save data of XNAH 0.15 or 0.16, or copied by hand) holds all of XNAH's data: with " ..
			"the game closed, rename your own XNAH.lua and put that one in its place. It then replaces everything."),
	}, {{"Open the file", function() UI.ShowBackupFile() end}})
end

-- something is in the way (the companion missing, no file): what and what to do
function UI.ShowBackupTrouble(title, text)
	return layout(title, {ORANGE .. tostring(text) .. "|r"})
end
local function fileTrouble(text)
	return layout("Load data", {ORANGE .. text .. "|r", "",
		grey("Put the file there with the game closed, then start the game and press Open the file.")},
		{{"Back to the steps", function() UI.ShowBackupLoad() end}})
end

-- the realms line of the file window
local function realmsLine(info)
	if not info.realms[1] then return nil end
	local pick = X.BackupRealmPick(info.file.realms)
	local here = X.realmKey or X.RealmKey()
	local theirs = pick[here]
	if X.S().oneRealm and theirs and theirs ~= here then
		return grey(REALM_NOTE .. " The file's " .. theirs .. " goes to your " .. here .. " (setting \"All my characters " ..
			"are on one realm\").")
	end
	return grey(REALM_NOTE .. " In the file: " .. table.concat(info.realms, ", ") .. ".")
end

-- the question, in the same window
local function askLoad(info)
	local list = {}
	for _, key in ipairs(info.parts) do if B.want[key] then list[#list + 1] = key end end
	if #list == 0 then B.say = ORANGE .. "Tick at least one part to load.|r" return UI.ShowBackupFile() end
	B.say = nil
	return layout("Load data", {
		ORANGE .. "This replaces " .. X.BackupNames(list) .. " with the file's. Your other data stays. Your interface " ..
			"reloads to finish.|r",
	}, {{"Cancel", function() UI.ShowBackupFile() end}, {"Yes, load them", function()
		local ok, why = X.BackupLoadNow(B.want)
		if not ok then B.say = ORANGE .. tostring(why) .. "|r" UI.ShowBackupFile() end
	end}})
end

-- what the file holds (the companion is loaded here: the game reads the file)
function UI.ShowBackupFile()
	local ok, why = X.BackupCompanion()
	if not ok then
		return layout("Load data", {ORANGE .. why .. "|r"}, {{"Back to the steps", function() UI.ShowBackupLoad() end}})
	end
	local info, what = X.BackupFileInfo()
	if not info then
		return fileTrouble(what == "empty" and ("The file " .. X.BACKUP_NAME .. " holds no data.") or
			("No saved file found: there is no " .. X.BACKUP_NAME .. " in your SavedVariables folder, or it is empty."))
	end
	local st = info.stamp
	if B.file ~= info.file then
		B.file, B.want = info.file, {}
		for _, key in ipairs(info.parts) do B.want[key] = true end
	end
	B.rows = {}
	for _, key in ipairs(info.parts) do
		B.rows[#B.rows + 1] = {key = key, text = X.BackupPartName(key) .. sizeText(info.sizes[key]), tip = PART[key].tip}
	end
	B.onTick = nil
	local list = {"The file " .. X.BACKUP_NAME .. " holds data saved " .. (X.BackupWhen(st) or "?") .. " (XNAH " ..
		tostring(st.ver or "?") .. ")."}
	if info.newer then
		list[#list + 1] = ORANGE .. "It was saved with XNAH " .. tostring(st.ver) .. ", newer than yours (" ..
			tostring(X.VERSION) .. "): update XNAH first, so that nothing in it is missed.|r"
	end
	if info.used then list[#list + 1] = grey("It was loaded here before, on " .. X.Date(info.used) .. ".") end
	list[#list + 1] = "Tick what to load. Each ticked part " .. GOLD .. "replaces|r that part of your data; what you " ..
		"leave unticked stays as it is."
	list[#list + 1] = "@parts"
	list[#list + 1] = realmsLine(info)
	if B.say then list[#list + 1] = B.say end
	local out = {}
	for _, e in ipairs(list) do if e then out[#out + 1] = e end end
	return layout("Load data", out, {{"Load the ticked parts ...", function() askLoad(info) end}})
end

-- after Load data
function UI.ShowBackupLoadedParts(l)
	l = l or (X.db and X.db.backupLoad) or {}
	B.pathText = X.BACKUP_FILE
	local from = l.from or {}
	local list = {
		GREEN .. "Loaded from " .. X.BACKUP_NAME .. ":|r " .. X.BackupNames(l.parts) .. ".",
		"Saved " .. (X.BackupWhen(from) or "?") .. " (XNAH " .. tostring(from.ver or "?") .. "). Those parts are now " ..
			"exactly as in the file; everything else is as it was.",
	}
	if l.realms and l.realms[1] then
		list[#list + 1] = grey("Prices, sales and buys, gold history and notes were replaced on " ..
			table.concat(l.realms, ", ") .. " only.")
	end
	list[#list + 1] = grey("The file stays in your SavedVariables folder as it was, so it can be loaded again.")
	return layout("Data loaded", list)
end

-- the first login with a whole XNAH.lua that came from Save data (XNAH 0.15 / 0.16, copied right after the save)
function UI.ShowBackupLoaded(b)
	b = b or X.Backup() or {}
	B.pathText = X.BACKUP_WHOLE
	local list = {
		"XNAH started with data saved with Save data on " .. (X.BackupWhen(b) or "?") .. " (XNAH " .. tostring(b.ver or "?") .. ").",
		"Everything in it is here now: the prices and history of every realm, the characters' gold, sales and bags, " ..
			"the tracked items, the settings and the notes on graphs.",
		"Prices are kept per realm: they show when you play on the realm they were saved on. Characters in the file that " ..
			"are not yours come along too (they show in Your gold).",
	}
	if b.ver and newer(b.ver, X.VERSION) then
		list[#list + 1] = ORANGE .. "It was saved with XNAH " .. tostring(b.ver) .. ", newer than yours (" .. tostring(X.VERSION) ..
			"): update XNAH so that nothing in it is missed.|r"
	end
	list[#list + 1] = grey("Your own data from before is in the file you renamed (for example \"XNAH my old.lua\"), if you kept it.")
	return layout("Data loaded from a saved file", list)
end

UI.BackupFrame = function() return frame end
UI.BackupParts = B

-- [[ the first login after a Save data or a Load data ]] (the game's flags: isInitialLogin = a fresh start,
-- isReloadingUi = a reload)
local checked = false
X.On("PLAYER_ENTERING_WORLD", function(isInitialLogin, isReloadingUi)
	if checked or not X.db then return end
	checked = true
	local l = X.db.backupLoad
	if type(l) == "table" and l.pending then
		l.pending = false
		X.Print("loaded from " .. X.BACKUP_NAME .. ": " .. X.BackupNames(l.parts) .. ".")
		X.After(2, function() UI.ShowBackupLoadedParts(l) end)
		return
	end
	local b = X.Backup()
	if not b or not b.pending then return end
	b.pending = false
	if isInitialLogin and not isReloadingUi then
		b.loaded = X.Now()
		X.Print("data from the backup saved on " .. (X.BackupWhen(b) or "?") .. " is loaded.")
		X.After(3, function() UI.ShowBackupLoaded(b) end)
	else
		X.Print("your data is saved to " .. X.BACKUP_NAME .. " (the window says where).")
		X.After(2, function() UI.ShowBackupSaved(b) end)
	end
end)
