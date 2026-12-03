-- Save data / Load data: a copy of everything XNAH keeps, as one file to back up or carry to another computer.
-- An addon cannot write or read files. All of XNAH's data is the one saved table XNAHDB, and the game writes it to
--   World of Warcraft\_forever_\WTF\Account\<account>\SavedVariables\XNAH.lua
-- only at a /reload or logout (and reads it at login). So:
--   Save data = a stamp in XNAHDB.backup, then a reload (the game writes the file). After the reload a window says where
--     the file is and what to copy.
--   Load data = a window with the steps to put a received file in place by hand, with the game closed.
-- XNAHDB.backup = {t = when saved, char = who saved it, ver = XNAH version, pending = true until the first login after}
-- The first login after a Save (PLAYER_ENTERING_WORLD) tells the two cases apart with the game's own flags:
--   a reload (isReloadingUi)      -> the Save data just happened here: "Your data is saved" (where the file is)
--   a fresh start (isInitialLogin) -> the file was copied while the stamp was still pending (copied right after a Save,
--                                     the way the window says) and is now loaded: "Data loaded from a saved file"
-- A file copied after the game was closed has the stamp no longer pending: it loads just the same, without the window.
-- Only XNAH's own plain frames; ReloadUI only from the click on "Yes, save now" (UIData.lua).
local ADDON, X = ...
local K, UI = X.K, X.UI

-- the file, as the player finds it (the account folder's name is not known to the game's addon functions)
local ACCOUNT = "<your account name>"
local FOLDER = "World of Warcraft\\_forever_\\WTF\\Account\\" .. ACCOUNT .. "\\SavedVariables\\"
X.BACKUP_FOLDER = FOLDER
X.BACKUP_FILE = FOLDER .. "XNAH.lua"

local W_WIDTH = 640
local TEXT_W = W_WIDTH - 40
local ORANGE = "|cffffa040"
local GREY = "|cff999999"
local GOLD = "|cffe6b422"

-- [[ the stamp ]]
function X.Backup()
	return X.db and type(X.db.backup) == "table" and X.db.backup or nil
end
-- "2026-12-03 14:05 by Xn Ascalon"
function X.BackupWhen(b)
	b = b or X.Backup()
	if not b or not b.t then return nil end
	return X.Date(b.t) .. (b.char and (" by " .. tostring(b.char)) or "")
end
-- why Save data cannot run now (nil: it can)
function X.BackupBlocked()
	if X.scan and X.scan.state and X.scan.state ~= "idle" then return "A scan is running: save when it is done." end
	return nil
end
-- the stamp, written right before the reload
function X.BackupStamp()
	local b = {t = X.Now(), char = X.CharKey(), ver = tostring(X.VERSION), pending = true}
	X.db.backup = b
	return b
end
-- Save data, the last step: only ever called from the click on "Yes, save now". The game writes the file on reload.
function X.BackupSaveNow()
	if X.BackupBlocked() then return false end
	X.BackupStamp()
	ReloadUI()
	return true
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

-- [[ the window ]] one window, three uses: "saved" (after Save data), "loaded" (a saved file just came in), "load"
-- (the steps of Load data)
local frame
local B = {lines = {}}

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
	B.ok = K.Button(frame, "Close", 100, 22, function() frame:Hide() end)
	B.other = K.Button(frame, "", 150, 22)
	frame:SetScript("OnShow", function() frame:SetScale(UI.ClampScale(X.S().uiScale)) end)
	frame:SetScript("OnHide", function() B.path:ClearFocus() end)
	frame:Hide()
end

-- lays the lines out top to bottom; an entry "@path" is the copy line, "" a small gap
local function layout(title, entries, other, otherFn)
	if not frame then build() end
	B.title:SetText(GOLD .. "XNAH|r  " .. title)
	for _, l in ipairs(B.lines) do l:Hide() end
	B.path:Hide()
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
	B.ok:ClearAllPoints()
	B.ok:SetPoint("BOTTOMRIGHT", -16, 14)
	B.other:SetShown(other ~= nil)
	if other then
		B.other:SetText(other)
		B.other:SetScript("OnClick", otherFn)
		B.other:ClearAllPoints()
		B.other:SetPoint("RIGHT", B.ok, "LEFT", -8, 0)
	end
	frame:SetHeight(-y + 50)
	frame:Show()
	frame:Raise()
	return frame
end

local function step(n, text) return GOLD .. n .. ".|r  " .. text end
local ACCOUNT_HELP = GREY .. ACCOUNT .. " is the name of the folder under WTF\\Account that is not called " ..
	"SavedVariables. With more than one WoW account there is a folder for each, each with its own XNAH.lua: take the " ..
	"one of the account you play on.|r"
local WHAT_IS_IN = "It holds everything XNAH keeps: the prices and history of every realm, every character's gold, " ..
	"sales and bags, your tracked items, your settings and your notes on graphs."
local NOT_IN = GREY .. "Not in it: your key binding for XNAH (the game keeps key bindings in its own files).|r"

-- after Save data: where the file is
function UI.ShowBackupSaved(b)
	b = b or X.Backup() or {}
	B.pathText = X.BACKUP_FILE
	return layout("Your data is saved", {
		"Saved " .. (X.BackupWhen(b) or "just now") .. " (XNAH " .. tostring(b.ver or X.VERSION) .. "). " ..
			"Everything is now in this file, in your World of Warcraft folder:",
		"@path",
		GREY .. "Click the line to select it, then press Ctrl+C to copy it.|r",
		ACCOUNT_HELP,
		"",
		"Copy " .. GOLD .. "XNAH.lua|r, not XNAH.lua.bak (that is the game's older copy from before).",
		"Copy it now or while the game is closed. It is up to date as of this save; whatever changes from now on is " ..
			"written to it only at your next /reload or logout.",
		WHAT_IS_IN,
		NOT_IN,
		"",
		"To use the file on another computer, or to go back to it later: Load data shows how.",
	}, "How to load it", function() UI.ShowBackupLoad() end)
end

-- the first login with a file that came from Save data
function UI.ShowBackupLoaded(b)
	b = b or X.Backup() or {}
	B.pathText = X.BACKUP_FILE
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
	list[#list + 1] = GREY .. "Your own data from before is in the file you renamed (for example \"XNAH my old.lua\"), if you kept it.|r"
	return layout("Data loaded from a saved file", list)
end

-- the steps of Load data
function UI.ShowBackupLoad()
	B.pathText = X.BACKUP_FOLDER
	return layout("Load data", {
		"An addon cannot read files, so this is done by hand with the game closed. Afterwards XNAH's data is exactly " ..
			"the data in the file: prices, tracked items, settings, everything.",
		"",
		step(1, "Close the game fully. The game writes its own copy over the file when it closes, so a file put in place " ..
			"while it runs is lost."),
		step(2, "Open this folder in your World of Warcraft folder:"),
		"@path",
		ACCOUNT_HELP,
		step(3, "Rename your own XNAH.lua there, for example to \"XNAH my old.lua\", to keep it as a spare. " ..
			"XNAH.lua.bak does not matter."),
		step(4, "Put the XNAH.lua you received (or your saved copy) there. It must be called exactly XNAH.lua."),
		step(5, "Start the game and log in. XNAH's data is now the same as in the file."),
		"",
		GREY .. "Prices are kept per realm, so they show when you play on the realm the file was saved on. Characters " ..
			"of the person who saved it come along too (their gold, sales and bags show in Your gold). Key bindings do " ..
			"not come along.|r",
	})
end

UI.BackupFrame = function() return frame end
UI.BackupParts = B

-- [[ the first login after a Save ]] (the game's flags: isInitialLogin = a fresh start, isReloadingUi = a reload)
local checked = false
X.On("PLAYER_ENTERING_WORLD", function(isInitialLogin, isReloadingUi)
	if checked or not X.db then return end
	checked = true
	local b = X.Backup()
	if not b or not b.pending then return end
	b.pending = false
	if isInitialLogin and not isReloadingUi then
		b.loaded = X.Now()
		X.Print("data from the backup saved on " .. (X.BackupWhen(b) or "?") .. " is loaded.")
		X.After(3, function() UI.ShowBackupLoaded(b) end)
	else
		X.Print("your data is saved to its file (the window says where).")
		X.After(2, function() UI.ShowBackupSaved(b) end)
	end
end)
