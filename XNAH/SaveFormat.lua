-- The saved file's form: smaller and quicker for the game to read, with exactly the same data.
-- The game reads the whole saved file (WTF\...\SavedVariables\XNAH.lua) at every login and /reload and writes it whole
-- at every logout and /reload. Most of it is item records: about 17 lines and two tables each, mostly the names of the
-- fields. So, only in the FILE, each item record and each market shape entry is one short list of its values in a
-- fixed order (no field names, one table instead of two or three); while the game runs they are the usual tables, so
-- nothing else in XNAH changes:
--   at the logout (PLAYER_LOGOUT, also at a /reload; XNAH's last handler) every realm's items and shape are copied into
--     NEW tables of lists, which take the place of the live tables only for the game to write them; the live tables
--     stay as they are (any XNAH code that still runs after that puts them back: X.Realm). A record that does not fit
--     (a field this file does not know, a value of another kind) stays as it is. Anything going wrong leaves that realm
--     as it was: never a half-done realm, never data lost.
--   at the login (X.InitDB, ADDON_LOADED) every list becomes its record again, before anything else reads them. A list
--     that cannot be read (longer than this version writes: a newer XNAH's) is moved, untouched, to realm.unreadItems /
--     unreadShape (kept in the file, tried again at every login), so no code ever meets a list where it wants a record.
-- Old files (records only, v = 1) load as they always did; a file may hold both forms (an old backup loaded, a record
-- that did not fit). XNAHDB.v = 2 is written with the lists. The same code runs in the PC tools (sync-accounts, the
-- dry run, the tests): this file needs nothing from the rest of XNAH.
--
-- Item record (key = the item key; its id is the item key's number, so it is not written; false = no value):
--   {h, d, n, t, qty, auc, q, qk, cd, min, mkt, sh, ox, pw, mktT, sellers}   (trailing "no value"s left out)
--   h / d / sh / pw / n = it.h / it.d / it.sh / it.pw / it.n (the texts as they are), q / qk / cd / ox = it.q ...,
--   t / qty / auc / min / mkt / mktT / sellers = it.cur's fields (t = false: no it.cur).
-- Market shape entry (realm.shape[key], Shape.lua): {t, wall.p, wall.u, reset.u, reset.c, reset.p, sellers, top, ts}
--   (no wall / reset table: both its numbers false).
-- A list is told from a record by its first value: a record has no [1], a list always has one (false at least).
local ADDON, X = ...
X = X or {}

local FORMAT = 2
X.SAVE_FORMAT = FORMAT
local ITEM_N, SHAPE_N = 16, 9 -- the longest list each kind may be (a longer one is a newer XNAH's)

-- the item ID of a key ("2589" -> 2589, "13409:14340" -> 13409): the same as Data.lua's X.KeyID for every key XNAH makes
local function idOf(key)
	return tonumber(key) or tonumber((tostring(key):match("^(%-?%d+)")))
end
local function num(v) return v == nil or type(v) == "number" end

-- [[ item records ]] the fields a list can hold, with the kind of value each must have
local ITEM_FIELDS = {id = "number", n = "string", q = "number", qk = "number", cur = "table", h = "string", d = "string",
	sh = "string", pw = "string", cd = "number", ox = "number"}
local CUR_FIELDS = {t = true, min = true, mkt = true, qty = true, auc = true, mktT = true, sellers = true}
-- the record as a list, or nil (it stays a record)
local function packItem(key, it)
	-- (one pass over the fields: each known, each of its kind; the cur table's fields all numbers)
	for k, v in pairs(it) do if ITEM_FIELDS[k] ~= type(v) then return nil end end
	if it.id ~= (tonumber(key) or idOf(key)) then return nil end
	local c = it.cur
	local t, qty, auc, mn, mk, mt, se
	if c ~= nil then
		for k, v in pairs(c) do if not CUR_FIELDS[k] or type(v) ~= "number" then return nil end end
		t, qty, auc, mn, mk, mt, se = c.t, c.qty, c.auc, c.min, c.mkt, c.mktT, c.sellers
		if t == nil then return nil end
	end
	local h, d, n, sh, pw, q, qk, cd, ox = it.h, it.d, it.n, it.sh, it.pw, it.q, it.qk, it.cd, it.ox
	local a = {h or false, d or false, n or false, t or false, qty or false, auc or false, q or false, qk or false,
		cd or false, mn or false, mk or false, sh or false, ox or false, pw or false, mt or false, se or false}
	for i = ITEM_N, 2, -1 do
		if a[i] ~= false then break end
		a[i] = nil
	end
	return a
end
-- the list back to the record (nil: not a list this version can read)
local function unpackItem(key, a)
	if a[ITEM_N + 1] ~= nil then return nil end
	local it = {id = idOf(key), h = a[1] or nil, d = a[2] or nil, n = a[3] or nil, q = a[7] or nil, qk = a[8] or nil,
		cd = a[9] or nil, sh = a[12] or nil, ox = a[13] or nil, pw = a[14] or nil}
	if a[4] then
		it.cur = {t = a[4], qty = a[5] or nil, auc = a[6] or nil, min = a[10] or nil, mkt = a[11] or nil,
			mktT = a[15] or nil, sellers = a[16] or nil}
	end
	return it
end
X.SavePackItem, X.SaveUnpackItem = packItem, unpackItem

-- [[ market shape entries ]]
local SHAPE_FIELDS = {t = true, wall = true, reset = true, sellers = true, top = true, ts = true}
-- a wall / reset table: nil, or a table of only these number fields with at least one set -> ok
local function part(v, a, b, c)
	if v == nil then return true end
	if type(v) ~= "table" then return false end
	local any = false
	for k, x in pairs(v) do
		if (k ~= a and k ~= b and k ~= c) or type(x) ~= "number" then return false end
		any = true
	end
	return any
end
local function packShape(key, e)
	for k in pairs(e) do if not SHAPE_FIELDS[k] then return nil end end
	local w, r = e.wall, e.reset
	if not (part(w, "p", "u") and part(r, "u", "c", "p")) then return nil end
	if not (num(e.t) and num(e.sellers) and num(e.top) and num(e.ts)) then return nil end
	w, r = w or {}, r or {}
	local a = {e.t or false, w.p or false, w.u or false, r.u or false, r.c or false, r.p or false, e.sellers or false,
		e.top or false, e.ts or false}
	for i = SHAPE_N, 2, -1 do
		if a[i] ~= false then break end
		a[i] = nil
	end
	return a
end
local function unpackShape(key, a)
	if a[SHAPE_N + 1] ~= nil then return nil end
	local e = {t = a[1] or nil, sellers = a[7] or nil, top = a[8] or nil, ts = a[9] or nil}
	if a[2] or a[3] then e.wall = {p = a[2] or nil, u = a[3] or nil} end
	if a[4] or a[5] or a[6] then e.reset = {u = a[4] or nil, c = a[5] or nil, p = a[6] or nil} end
	return e
end
X.SavePackShape, X.SaveUnpackShape = packShape, unpackShape

-- [[ sizes ]] bytes of a record as the game writes it in this form (["key"] = {\n value,\n ... },\n), or nil when it
-- stays a record (Your data window, DataTools.lua)
local function listBytes(key, a)
	local n = #tostring(key) + 12
	for i = 1, #a do
		local v = a[i]
		if v == false then n = n + 7 elseif type(v) == "string" then n = n + #v + 4 else n = n + #tostring(v) + 2 end
	end
	return n
end
function X.SaveItemBytes(key, it)
	local a = type(it) == "table" and it[1] == nil and packItem(key, it)
	return a and listBytes(key, a) or nil
end
function X.SaveShapeBytes(key, e)
	local a = type(e) == "table" and e[1] == nil and packShape(key, e)
	return a and listBytes(key, a) or nil
end
-- a text inside such a list: its bytes ("...",\n)
function X.SaveTextBytes(s) return s and (#s + 4) or 0 end

-- [[ whole realms ]]
-- every record of src made a list when it fits -> a NEW table (src untouched), lists made, records kept
local function packTable(src, packOne)
	local out, packed, kept = {}, 0, 0
	for key, v in pairs(src) do
		if type(v) == "table" and v[1] == nil then
			local a = packOne(key, v)
			if a then out[key] = a packed = packed + 1 else out[key] = v kept = kept + 1 end
		else
			out[key] = v
		end
	end
	return out, packed, kept
end
-- the lists of t back to records, in place; a list that cannot be read moves to r[unreadField] (and back from there when
-- it can be read now and t has no record of that key) -> how many were unpacked
local function unpackTable(t, unpackOne, r, unreadField)
	local n = 0
	for key, v in pairs(t) do
		if type(v) == "table" and v[1] ~= nil then
			local rec = unpackOne(key, v)
			if rec then
				t[key] = rec
				n = n + 1
			else
				if type(r[unreadField]) ~= "table" then r[unreadField] = {} end
				r[unreadField][key] = v
				t[key] = nil
			end
		end
	end
	local unread = r[unreadField]
	if type(unread) == "table" then
		for key, v in pairs(unread) do
			local rec = t[key] == nil and type(v) == "table" and v[1] ~= nil and unpackOne(key, v)
			if rec then t[key] = rec unread[key] = nil n = n + 1 end
		end
		if next(unread) == nil then r[unreadField] = nil end
	end
	return n
end
-- a realm's lists back to records, in place -> items, shape entries unpacked
function X.SaveUnpackRealm(r)
	if type(r) ~= "table" then return 0, 0 end
	local a, b = 0, 0
	if type(r.items) == "table" then a = unpackTable(r.items, unpackItem, r, "unreadItems") end
	if type(r.shape) == "table" then b = unpackTable(r.shape, unpackShape, r, "unreadShape") end
	return a, b
end
-- every realm of a saved table (XNAHDB, or a backup's XNAHBackupDB) -> how many records were unpacked
function X.SaveUnpackDB(db)
	local n = 0
	if type(db) ~= "table" or type(db.realms) ~= "table" then return 0 end
	for _, r in pairs(db.realms) do
		local a, b = X.SaveUnpackRealm(r)
		n = n + a + b
	end
	return n
end
-- packed copies of a realm's items and shape -> {items = new table or nil, shape = ...}, packed, kept
local function packRealm(r)
	local out, packed, kept = {}, 0, 0
	if type(r.items) == "table" then
		local p, k
		out.items, p, k = packTable(r.items, packItem)
		packed, kept = packed + p, kept + k
	end
	if type(r.shape) == "table" then
		local p, k
		out.shape, p, k = packTable(r.shape, packShape)
		packed, kept = packed + p, kept + k
	end
	return out, packed, kept
end
-- the PC tools: every realm of db packed in place (db.v = 2) -> records packed, records kept as they were
function X.SavePackDB(db)
	local packed, kept = 0, 0
	if type(db) ~= "table" then return 0, 0 end
	for _, r in pairs(type(db.realms) == "table" and db.realms or {}) do
		if type(r) == "table" then
			local out, p, k = packRealm(r)
			if out.items then r.items = out.items end
			if out.shape then r.shape = out.shape end
			packed, kept = packed + p, kept + k
		end
	end
	db.v = FORMAT
	return packed, kept
end
-- is a saved table in the packed form (v = 2, or it holds lists)?
function X.SaveIsPacked(db)
	if type(db) ~= "table" then return false end
	if (tonumber(db.v) or 1) >= FORMAT then return true end
	for _, r in pairs(type(db.realms) == "table" and db.realms or {}) do
		for _, v in pairs(type(r) == "table" and type(r.items) == "table" and r.items or {}) do
			if type(v) == "table" and v[1] ~= nil then return true end
		end
	end
	return false
end

-- [[ in the game ]] at the logout the packed tables take the place of the live ones until the game has written the file
local swaps = {} -- {table, field, live value}
local realRealm
local function restore()
	for i = #swaps, 1, -1 do
		local s = swaps[i]
		s[1][s[2]] = s[3]
	end
	swaps = {}
	if realRealm then X.Realm, realRealm = realRealm, nil end
end
X.SaveRestore = restore
-- -> realms packed, records packed, records left as they were, ms
function X.SavePackForLogout()
	local db = X.db
	if type(db) ~= "table" or type(db.realms) ~= "table" then return 0, 0, 0, 0 end
	if #swaps > 0 then restore() end
	local clock = debugprofilestop or function() return 0 end
	local t0 = clock()
	local realms, packed, kept = 0, 0, 0
	for _, r in pairs(db.realms) do
		if type(r) == "table" then
			local ok, out, p, k = pcall(packRealm, r)
			if ok then
				for _, field in ipairs({"items", "shape"}) do
					if out[field] then
						swaps[#swaps + 1] = {r, field, r[field]}
						r[field] = out[field]
					end
				end
				realms, packed, kept = realms + 1, packed + p, kept + k
			end
		end
	end
	-- (Save data's file, XNAH_Backup.lua, shares XNAH's live tables and keeps them as records: any XNAH with Save data
	-- can load it)
	if #swaps > 0 then
		db.v = FORMAT
		-- XNAH code that runs after this (another logout handler) gets the live tables back first
		if not realRealm and X.Realm then
			realRealm = X.Realm
			X.Realm = function(...)
				restore()
				return X.Realm(...)
			end
		end
	end
	X.saveLast = {realms = realms, packed = packed, kept = kept, ms = clock() - t0}
	return realms, packed, kept, clock() - t0
end

if X.On then
	-- registered at XNAH's ADDON_LOADED, so it runs after every PLAYER_LOGOUT handler the files registered
	local registered = false
	X.On("ADDON_LOADED", function(name)
		if name ~= ADDON or registered then return end
		registered = true
		X.On("PLAYER_LOGOUT", function()
			local ok, err = pcall(X.SavePackForLogout)
			if not ok then
				restore()
				if X.Debug then X.Debug("saved file: left unpacked (" .. tostring(err) .. ")") end
			end
		end)
	end)
end
