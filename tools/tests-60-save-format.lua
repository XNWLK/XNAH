-- XNAH test scenes, part 60: the saved file's form (XNAH/SaveFormat.lua). At the logout (also a /reload) item records
-- and market shape entries go into the file as short lists of their values (no field names, one table instead of two
-- or three); at the login (X.InitDB) they become records again before anything reads them. A record that does not fit
-- stays a record; an error leaves that realm as it was. XNAHDB.v = 2 says the file may hold lists. Old files (records
-- only) load as before and are packed at their first logout; Save data's file stays in the old form (any XNAH with
-- Save data loads it); Load data takes either form; the PC sync tool (tools/sync-accounts.lua) reads both and writes
-- each account's file in the form it had.
-- Stand-in (world.lua): W.reload() / W.logout() fire PLAYER_LOGOUT first, as the game does (unless the scene did);
-- W.saveText writes a list part as values only, as the game does.
-- Run alone: node tools/test.js "save format"

local DAY = 86400
local function has(text, part) return type(text) == "string" and text:find(part, 1, true) ~= nil end
local function count(t) local n = 0 for _ in pairs(t or {}) do n = n + 1 end return n end
local function copy(v)
	if type(v) ~= "table" then return v end
	local o = {}
	for k, x in pairs(v) do o[k] = copy(x) end
	return o
end
-- every difference between two values (tables walked both ways) -> list of "path: a / b"
local function diff(a, b, path, out)
	out = out or {}
	if type(a) == "table" and type(b) == "table" then
		for k, v in pairs(a) do diff(v, b[k], path .. "." .. tostring(k), out) end
		for k in pairs(b) do if a[k] == nil then out[#out + 1] = path .. "." .. tostring(k) .. ": only in the second" end end
	elseif a ~= b then
		out[#out + 1] = path .. ": " .. tostring(a) .. " / " .. tostring(b)
	end
	return out
end
local function first(list) return table.concat(list, "\n  ", 1, math.min(#list, 5)) end
-- a saved file's text read back into its table (as the game reads it)
local function readFile(text, name)
	local env = {}
	assert(load(text, "=saved file", "t", env))()
	return env[name or "XNAHDB"]
end
-- the codec alone (as the PC tools load it)
local function codec()
	local F = {}
	assert(load(TOOL_SOURCES["SaveFormat.lua"], "@SaveFormat.lua"))("XNAH", F)
	return F
end
-- the net worth and sales rules (XNAH/WorthRules.lua) as the sync tool loads them
local function rules()
	local R = {}
	assert(load(TOOL_SOURCES["WorthRules.lua"], "@WorthRules.lua"))("XNAH", R)
	return R
end

-- data in every corner of an item record and a shape entry, plus the other parts
local function richData(X)
	local items = X.Items()
	for k = 6, 0, -1 do X.Record("2589", X.Now() - k * DAY - 60, 1000 + k, 1100 + k, 50, 5, "Linen Cloth", 1) end
	X.RecordSellers("2589", X.Now(), 4, 0.5, "Seller One")
	X.Record("2592", X.Now() - 120, 500, 500, 3, 3, 'Wool "Cloth" | and; more,\nnext line', 1)
	local w = items["2592"]
	w.pw, w.ox = "1,2,3,4;5,6", 2
	w.cur.mktT, w.cur.sellers, w.cur.mkt = X.Now() - 3000, 3, 523.25
	-- an empty history text, a record with no current price, one with nothing but its name
	items["13409:14340"] = {id = 13409, n = "Tearfall Bracers of Shadow Wrath", q = 2, qk = 1, h = "",
		cur = {t = X.Now(), qty = 0, auc = 0}}
	items["4306"] = {id = 4306, n = "Silk Cloth", q = 1}
	items["2999"] = {id = 2999, n = "Big numbers", cur = {t = X.Now(), min = 9999999999999, mkt = -5, qty = 1e15, auc = 0.5}}
	-- records that do not fit the lists: they stay records
	items["2996"] = {id = 2996, n = "Bolt of Linen", cur = {t = X.Now(), min = 10, qty = 1}, extra = "a field it does not know"}
	items["2997"] = {id = 99, n = "id not the key's", cur = {t = X.Now(), qty = 1}}
	items["2998"] = {id = 2998, n = "price without a time", cur = {qty = 1}}
	local r = X.Realm()
	r.shape = r.shape or {}
	r.shape["2589"] = {t = X.Now(), wall = {p = 699, u = 3}, reset = {u = 3, c = 10511, p = 5939}, sellers = 4, top = 0.333,
		ts = X.Now()}
	r.shape["2592"] = {t = X.Now(), wall = {p = 450, u = 8}}
	r.shape["4306"] = {t = X.Now(), reset = {u = 1, c = 50}}
	r.shape["2996"] = {t = X.Now(), wall = {}} -- an empty wall: stays a record
	r.shape["2997"] = {t = X.Now(), other = 1} -- a field it does not know: stays a record
	X.SetWatched("2589", true)
	X.NoteSet(X.Day(), "a note")
	X.S().cut = 6
	local L = X.Ledger()
	L.sales = L.sales or {}
	L.sales[#L.sales + 1] = {t = X.Now() - DAY, key = "2589", count = 2, money = 2200, cut = 110, char = "Xn Ascalon"}
	X.db.recipes[900001] = {name = "Make Linen", out = 2589, n = 1, r = {{2592, 2}}}
	X.db.vsell[2589] = 12
end
-- the items that stay records, and those that become lists
local KEPT = {"2996", "2997", "2998"}
local LISTED = {"2589", "2592", "13409:14340", "4306", "2999"}

T.scene("60 save format: save -> load round trip keeps every field; lists in the file; records again at the login", function()
	local X = W.start()
	W.advance(5)
	richData(X)
	local rk = X.realmKey
	-- the logout: the game writes the file right after PLAYER_LOGOUT
	W.fire("PLAYER_LOGOUT")
	local packedText = W.saveText(W.env.XNAHDB)
	local file = readFile(packedText)
	-- XNAH code running after the logout gets the live records back (X.Realm)
	T.ok("after the logout: X.Items() gives records again", X.Items()["2589"].cur ~= nil and X.Items()["2589"].cur.mkt == 1100)
	T.ok("... and the saved table holds them again", W.env.XNAHDB.realms[rk].items["2589"].cur ~= nil)
	local S = copy(W.env.XNAHDB) -- the data the file must hold
	local plainText = W.saveText(W.env.XNAHDB)
	T.check("the file says its form", file.v, 2)
	for _, key in ipairs(LISTED) do
		local it = file.realms[rk].items[key]
		T.ok("in the file a list: " .. key, type(it) == "table" and it[1] ~= nil and it.cur == nil and it.id == nil)
	end
	for _, key in ipairs(KEPT) do
		local it = file.realms[rk].items[key]
		T.ok("in the file still a record: " .. key, type(it) == "table" and it[1] == nil and it.n ~= nil)
	end
	T.ok("shape: lists", file.realms[rk].shape["2589"][1] ~= nil and file.realms[rk].shape["2592"][1] ~= nil and
		file.realms[rk].shape["4306"][1] ~= nil)
	T.ok("shape: the ones that do not fit stay records", file.realms[rk].shape["2996"].wall ~= nil and
		file.realms[rk].shape["2997"].other == 1)
	T.ok("the file is smaller", #packedText < #plainText, {packed = #packedText, plain = #plainText})
	-- read back: the lists back to records = exactly the data
	local n = codec().SaveUnpackDB(file)
	T.check("records unpacked (every item but the 3 that stay records, 3 shape entries)", n, count(X.Items()) - #KEPT + 3)
	file.v, S.v = nil, nil
	local d = diff(S, file, "XNAHDB")
	T.ok("every field identical after save -> load", #d == 0, first(d))
	T.check("the name with quotes, | ; , and a line break", file.realms[rk].items["2592"].n, 'Wool "Cloth" | and; more,\nnext line')
	T.check("an empty text stays empty", file.realms[rk].items["13409:14340"].h, "")
	T.check("a fraction", file.realms[rk].items["2592"].cur.mkt, 523.25)
	T.check("a big number", file.realms[rk].items["2999"].cur.min, 9999999999999)
	T.check("a shape fraction", file.realms[rk].shape["2589"].top, 0.333)
	-- the same data logged in from either form: the addon sees exactly the same
	W.reset()
	W.login(plainText)
	W.advance(3)
	local fromPlain = copy(W.env.XNAHDB)
	W.reset()
	X = W.login(packedText)
	W.advance(3)
	local fromPacked = copy(W.env.XNAHDB)
	fromPlain.v, fromPacked.v = nil, nil
	d = diff(fromPlain, fromPacked, "XNAHDB")
	T.ok("a login from the lists = a login from the records", #d == 0, first(d))
	T.ok("records in memory", X.Items()["2589"].cur.mkt == 1100 and X.Items()["2589"].id == 2589 and
		X.Items()["13409:14340"].id == 13409)
	T.check("the seller history", X.SellerHistory("2589")[#X.SellerHistory("2589")].topName, "Seller One")
	T.check("v stays 2 in memory", X.db.v, 2)
	-- a /reload: the same again (the addon's own path)
	local before = copy(X.db.realms[rk])
	X = W.reload()
	W.advance(3)
	d = diff(before, X.db.realms[rk], "realm")
	T.ok("a reload changes nothing", #d == 0, first(d))
	-- the Your data window sizes the lists (about the file's size)
	local F = codec()
	local est = 0
	for key, it in pairs(X.Items()) do est = est + (F.SaveItemBytes(key, it) or 0) end
	T.ok("sizes of the lists", est > 0 and est < #plainText, est)
end)

T.scene("60 save format: a pack that fails leaves its realm as records, the others packed, nothing lost", function()
	local X = W.start()
	W.advance(5)
	richData(X)
	local rk = X.realmKey
	X.S().oneRealm = false -- (two realms by name: with one realm they would be one, tests-65)
	X.db.realms["Moonglade"] = {items = {["4306"] = {id = 4306, n = "Silk Cloth", cur = {t = X.Now(), min = 300, mkt = 300,
		qty = 5}}}, scans = {}}
	-- a record whose current price cannot even be read: packing this realm errors
	X.Items()["5000"] = setmetatable({id = 5000, n = "Broken"}, {__index = function(_, k) if k == "cur" then error("boom") end end})
	W.fire("PLAYER_LOGOUT")
	local text = W.saveText(W.env.XNAHDB)
	T.check("one realm packed", X.saveLast and X.saveLast.realms, 1)
	local file = readFile(text)
	T.ok("the realm that failed: records, whole", file.realms[rk].items["2589"].cur ~= nil and file.realms[rk].items["2592"].cur ~= nil
		and file.realms[rk].items["5000"] ~= nil)
	T.ok("the other realm: a list", file.realms["Moonglade"].items["4306"][1] ~= nil)
	X.Items() -- (puts the live tables back)
	local S = copy(W.env.XNAHDB)
	codec().SaveUnpackDB(file)
	file.v, S.v = nil, nil
	local d = diff(S, file, "XNAHDB")
	T.ok("nothing lost", #d == 0, first(d))
	-- the login reads the mix
	W.reset()
	X = W.login(text)
	W.advance(3)
	T.ok("both realms after the login", X.Items()["2589"].cur.mkt == 1100 and X.db.realms["Moonglade"].items["4306"].cur.min == 300)
end)

T.scene("60 save format: an old file (records, v = 1) loads; the first logout packs it; mixed and newer lists", function()
	local X = W.start()
	W.advance(5)
	richData(X)
	local rk = X.realmKey
	-- the file as XNAH up to v0.19.0 wrote it: records only
	X.db.v = 1
	local oldText = W.saveText(W.env.XNAHDB)
	T.ok("the old file: records", has(oldText, '["cur"]') and has(oldText, '["id"] = 2589') and readFile(oldText).v == 1)
	W.reset()
	X = W.login(oldText)
	W.advance(3)
	T.check("loaded: v still 1", X.db.v, 1)
	T.ok("loaded: the records", X.Items()["2589"].cur.mkt == 1100 and X.Items()["2592"].n == 'Wool "Cloth" | and; more,\nnext line')
	local before = copy(X.db.realms[rk])
	X = W.reload()
	W.advance(3)
	local file = readFile(W.saved)
	T.check("the first logout packs it: v", file.v, 2)
	T.ok("the first logout packs it: lists", file.realms[rk].items["2589"][1] ~= nil)
	local d = diff(before, X.db.realms[rk], "realm")
	T.ok("the same data after the migration", #d == 0, first(d))
	-- a file holding both forms (an old backup loaded, records that did not fit)
	local F = codec()
	local packedText = W.saved
	local mixed = readFile(packedText)
	local items = mixed.realms[rk].items
	local turned = 0
	for key, v in pairs(items) do
		if v[1] ~= nil and turned < 2 then items[key] = F.SaveUnpackItem(key, v) turned = turned + 1 end
	end
	local before2 = copy(X.db.realms[rk])
	W.reset()
	X = W.login(W.saveText(mixed))
	W.advance(3)
	d = diff(before2, X.db.realms[rk], "realm")
	T.ok("a mixed file loads the same", turned == 2 and #d == 0, first(d))
	-- lists a newer XNAH wrote (longer than this version's): kept aside untouched, never met by the code, never lost
	local newer = readFile(packedText)
	newer.v = 3
	local long = {"h", "d", "Future Item", X.Now(), 1, 1, 1, 1, 1, 1, 1, false, false, false, false, false, "a 17th value"}
	newer.realms[rk].items["7777"] = long
	newer.realms[rk].shape = newer.realms[rk].shape or {}
	newer.realms[rk].shape["7777"] = {1, 2, 3, 4, 5, 6, 7, 8, 9, 10}
	W.reset()
	X = W.login(W.saveText(newer))
	W.advance(3)
	T.ok("not among the items", X.Items()["7777"] == nil and X.Realm().shape["7777"] == nil)
	T.ok("kept aside", X.Realm().unreadItems and X.Realm().unreadItems["7777"] and X.Realm().unreadItems["7777"][17] == "a 17th value"
		and X.Realm().unreadShape and X.Realm().unreadShape["7777"][10] == 10)
	T.ok("the rest loaded", X.Items()["2589"].cur.mkt == 1100)
	X = W.reload()
	W.advance(3)
	file = readFile(W.saved)
	T.ok("still in the file after the logout", file.realms[rk].unreadItems["7777"][17] == "a 17th value" and
		#file.realms[rk].unreadItems["7777"] == 17)
	T.ok("still not among the items", X.Items()["7777"] == nil)
end)

-- [[ Save data / Load data ]] (as tests-53)
local function openData(X)
	W.env.SlashCmdList.XNAH("data")
	W.advance(1)
	W.waitFor(function() return not X.DataHealthBusy() end, 30)
	W.advance(1)
	return X.UI.DataFrame()
end
local function backupShown(X)
	local f = X.UI.BackupFrame and X.UI.BackupFrame()
	return f and f:IsShown() and f or nil
end
-- load the companion's file in the window and take every part in it
local function loadAll(X)
	local d = openData(X)
	W.click("Load data", d)
	local f = backupShown(X)
	W.click("Open the file", f)
	W.click("Load the ticked parts", f)
	W.click("Yes, load them", f)
	X = W.reload()
	W.advance(4)
	return X
end

T.scene("60 save format: Save data keeps the old form; an old and a packed backup both load exactly", function()
	-- computer A: data, Save data (every part), the reload
	W.reset()
	local X = W.login()
	W.advance(5)
	richData(X)
	local f = openData(X)
	W.click("Save data", f)
	W.click("Yes, save now", f)
	X = W.reload()
	W.advance(3)
	local rk = X.realmKey
	local fileA = W.companion.saved
	local A = copy(X.db.realms[rk].items)
	local shapeA = copy(X.db.realms[rk].shape)
	T.ok("the backup file: records (any XNAH with Save data reads it)", has(fileA, '["cur"]') and
		readFile(fileA, "XNAHBackupDB").realms[rk].items["2589"].cur ~= nil)
	T.ok("XNAH.lua itself: lists", readFile(W.saved).realms[rk].items["2589"][1] ~= nil)
	local textA = W.logout()
	-- computer B: other data; A's (old form) backup put in place and loaded
	W.reset()
	X = W.login()
	W.advance(5)
	X.Record("2450", X.Now(), 77, 77, 1, 1, "Embossed Leather Gloves", 2)
	local textB = W.logout()
	W.reset()
	W.companion.saved = fileA
	X = W.login(textB)
	W.advance(5)
	X = loadAll(X)
	local d = diff(A, X.db.realms[X.realmKey].items, "items")
	T.ok("old-form backup: every item exactly A's", #d == 0, first(d))
	d = diff(shapeA, X.db.realms[X.realmKey].shape, "shape")
	T.ok("old-form backup: the market shape exactly A's", #d == 0, first(d))
	T.ok("B's own item replaced", X.Items()["2450"] == nil)
	T.ok("written packed at the next logout", readFile(W.logout()).realms[X.realmKey].items["2589"][1] ~= nil)
	-- a backup holding lists (as a later XNAH might write it): the same
	local packedFile = readFile(fileA, "XNAHBackupDB")
	codec().SavePackDB(packedFile)
	packedFile.v = nil
	local packedText = W.saveText(packedFile, "XNAHBackupDB")
	T.ok("that backup holds lists", readFile(packedText, "XNAHBackupDB").realms[rk].items["2589"][1] ~= nil)
	W.reset()
	W.companion.saved = packedText
	X = W.login(textB)
	W.advance(5)
	X = loadAll(X)
	d = diff(A, X.db.realms[X.realmKey].items, "items")
	T.ok("packed backup: every item exactly A's", #d == 0, first(d))
	d = diff(shapeA, X.db.realms[X.realmKey].shape, "shape")
	T.ok("packed backup: the market shape exactly A's", #d == 0, first(d))
	T.check("its settings came too", X.S().cut, 6)
	-- A's own XNAH.lua read whole by B (copied by hand) is the same data too
	W.reset()
	X = W.login(textA)
	W.advance(3)
	d = diff(A, X.db.realms[X.realmKey].items, "items")
	T.ok("a whole XNAH.lua copied by hand", #d == 0, first(d))
end)

T.scene("60 save format: the sync tool joins an old (records) and a new (lists) file; each keeps its form", function()
	-- account 1: XNAH with the lists, newer Linen price
	W.reset()
	local X = W.login()
	W.advance(5)
	richData(X)
	X.Record("2589", X.Now() + 600, 990, 995, 40, 4, "Linen Cloth", 1)
	local rk = X.realmKey
	local text1 = W.logout()
	-- account 2 (an hour earlier ...): an old file, records only, an item of its own
	W.reset()
	X = W.login()
	W.advance(5)
	X.Record("2589", X.Now() - 3600, 800, 805, 10, 1, "Linen Cloth", 1)
	X.Record("2450", X.Now() - 3600, 77, 77, 1, 1, "Embossed Leather Gloves", 2)
	X.db.v = 1
	local text2 = W.saveText(W.env.XNAHDB)
	T.ok("account 1 packed, account 2 records", readFile(text1).v == 2 and readFile(text2).v == 1 and
		readFile(text1).realms[rk].items["2589"][1] ~= nil and readFile(text2).realms[rk].items["2589"].cur ~= nil)
	-- the tool (as tools/sync-accounts.js runs it)
	local env = setmetatable({ACCTS = {{label = "one", db = readFile(text1)}, {label = "two", db = readFile(text2)}},
		NOW = 1800000000, SAVEFMT = codec(), RULES = rules()}, {__index = _G})
	assert(load(TOOL_SOURCES["sync-accounts.lua"], "@sync-accounts.lua", "t", env))()
	local out1, out2 = env.SYNC.out[1], env.SYNC.out[2]
	T.ok("two files written", type(out1) == "string" and type(out2) == "string", env.SYNC.report)
	local f1, f2 = readFile(out1), readFile(out2)
	T.ok("account 1 stays packed", f1.v == 2 and f1.realms[rk].items["2589"][1] ~= nil and f1.realms[rk].items["2450"][1] ~= nil)
	T.ok("account 2 stays records", (f2.v or 1) == 1 and f2.realms[rk].items["2589"].cur ~= nil and f2.realms[rk].items["2450"].cur ~= nil)
	local F = codec()
	F.SaveUnpackDB(f1)
	T.ok("both: the newest Linen price (account 1's)", f1.realms[rk].items["2589"].cur.mkt == 995 and
		f2.realms[rk].items["2589"].cur.mkt == 995)
	T.ok("both: account 2's own item", f1.realms[rk].items["2450"].cur.mkt == 77 and f2.realms[rk].items["2450"].cur.mkt == 77)
	-- (an item without a price time is never "newer": each account keeps its own)
	local function priced(items)
		local o = {}
		for key, it in pairs(items) do if it.cur and it.cur.t then o[key] = it end end
		return o
	end
	local d = diff(priced(f1.realms[rk].items), priced(f2.realms[rk].items), "items")
	T.ok("both hold the same priced items", #d == 0, first(d))
	-- account 1's own records came through the tool unchanged
	local mine = readFile(text1)
	F.SaveUnpackDB(mine)
	local cut = {}
	for key, it in pairs(mine.realms[rk].items) do if key ~= "2450" then cut[key] = it end end
	local got = {}
	for key, it in pairs(f1.realms[rk].items) do if key ~= "2450" then got[key] = it end end
	-- (but for Linen's price history: account 2's scan of an hour ago is joined into it, tests-64)
	local L1, L2 = cut["2589"], got["2589"]
	T.ok("account 1's Linen: account 2's scan joined into its history", #X.UnpackPoints(L2.h) == #X.UnpackPoints(L1.h) + 1 and
		L2.h:find(X.b36(math.floor((X.Now() - 3600) / 60)) .. "," .. X.b36(800) .. ",", 1, true) ~= nil, L2.h)
	L1.h, L2.h = nil, nil
	d = diff(cut, got, "items")
	T.ok("account 1's records else unchanged by the tool", #d == 0, first(d))
	-- and the game logs in with each
	W.reset()
	X = W.login(out1)
	W.advance(3)
	T.ok("login with account 1's file", X.Items()["2450"].cur.mkt == 77 and X.Items()["2589"].cur.mkt == 995)
	W.reset()
	X = W.login(out2)
	W.advance(3)
	T.ok("login with account 2's file", X.Items()["2450"].cur.mkt == 77 and X.Items()["2589"].cur.mkt == 995)
end)
