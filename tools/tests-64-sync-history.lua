-- XNAH test scenes, part 64: Sync accounts (tools/sync-accounts.lua) joins the PRICE HISTORY of all accounts instead of
-- taking one account's record whole; the same sync again changes nothing; kept backups give their price history back
-- once; nothing any account had is gone afterwards. (What sync-accounts.js does with the files: tools/check-sync.js.)
local DAY = 86400

local function readFile(text)
	local env = {}
	assert(load(text, "=saved file", "t", env))()
	return env.XNAHDB
end
local function tool(name)
	local F = {}
	assert(load(TOOL_SOURCES[name], "@" .. name))("XNAH", F)
	return F
end
local function copy(t)
	if type(t) ~= "table" then return t end
	local o = {}
	for k, v in pairs(t) do o[k] = copy(v) end
	return o
end
local function text(v) -- a value as text, keys in order (to compare whole tables)
	if type(v) ~= "table" then return type(v) == "string" and string.format("%q", v) or tostring(v) end
	local keys, parts = {}, {}
	for k in pairs(v) do keys[#keys + 1] = k end
	table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
	for i, k in ipairs(keys) do parts[i] = tostring(k) .. "=" .. text(v[k]) end
	return "{" .. table.concat(parts, ",") .. "}"
end
-- runs the tool on accounts {label = db, ...} (a list of {label, db}) -> SYNC, the new tables (records)
local function sync(accts, now, keep)
	local list = {}
	for i, a in ipairs(accts) do list[i] = {label = a[1], db = a[2] and copy(a[2]) or nil} end
	local env = setmetatable({ACCTS = list, NOW = now, SAVEFMT = tool("SaveFormat.lua"), RULES = tool("WorthRules.lua"), KEEP = keep},
		{__index = _G})
	assert(load(TOOL_SOURCES["sync-accounts.lua"], "@sync-accounts.lua", "t", env))()
	local out = {}
	for i, a in ipairs(accts) do
		out[i] = {a[1], env.SYNC.same and copy(a[2]) or readFile(env.SYNC.out[i])}
		if env.SYNC.check and not env.SYNC.same then T.ok("the text holds the same data (" .. a[1] .. ")", env.SYNC.check(i, copy(out[i][2]))) end
		tool("SaveFormat.lua").SaveUnpackDB(out[i][2])
	end
	return env.SYNC, out
end
local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"
local function b36(n)
	if n == nil then return "" end
	local s = ""
	repeat s = DIGITS:sub(n % 36 + 1, n % 36 + 1) .. s n = n // 36 until n == 0
	return s
end
local function pts(list)
	local out = {}
	for i, p in ipairs(list) do
		local f = {}
		for k = 1, 5 do f[k] = type(p[k]) == "string" and p[k] or b36(p[k]) end
		out[i] = table.concat(f, ",")
	end
	return table.concat(out, ";")
end
local function sellers(list) -- {day, sellers, top, undercuts, name}
	return (pts(list):gsub(",(;)", "%1"):gsub(",$", ""))
end
local function db(items, more)
	local d = {v = 2, settings = {keepDays = 365, keepScanDays = 7}, chars = {}, realms = {R = {items = items, scans = {}, ledger = {}}}}
	for k, v in pairs(more or {}) do d[k] = v end
	return d
end
local D0 = 20800 -- a day (2026-12-13)
local function item(day, d, more)
	local it = {id = 2589, n = "Linen Cloth", q = 1, cur = {t = day * DAY + 3600, min = 100, mkt = 110, qty = 5, auc = 1}, d = pts(d), cd = day}
	for k, v in pairs(more or {}) do it[k] = v end
	return it
end

T.scene("64 sync: the price histories of the accounts are joined, a shared day is never added up", function()
	-- account one saw the days 1, 2, 3, 5; account two 3, 4, 5, 6 (the newer price); day 3: more scans on one; day 5: a tie
	local one = item(D0 + 5, {{D0 + 1, 10, 11, 5, 1}, {D0 + 2, 20, 21, 5, 2}, {D0 + 3, 30, 31, 5, 4}, {D0 + 5, 50, 51, 5, 2}})
	local two = item(D0 + 6, {{D0 + 3, 33, 34, 6, 3}, {D0 + 4, 40, 41, 6, 1}, {D0 + 5, 55, 56, 6, 2}, {D0 + 6, 60, 61, 6, 1}})
	local want = pts({{D0 + 1, 10, 11, 5, 1}, {D0 + 2, 20, 21, 5, 2}, {D0 + 3, 30, 31, 5, 4}, {D0 + 4, 40, 41, 6, 1},
		{D0 + 5, 55, 56, 6, 2}, {D0 + 6, 60, 61, 6, 1}})
	local S, out = sync({{"one", db({["2589"] = one})}, {"two", db({["2589"] = two})}}, (D0 + 7) * DAY)
	T.check("account one: every day once", out[1][2].realms.R.items["2589"].d, want)
	T.check("account two: the same", out[2][2].realms.R.items["2589"].d, want)
	T.check("the newest price on both", out[1][2].realms.R.items["2589"].cur.t, (D0 + 6) * DAY + 3600)
	T.ok("the report counts them", S.report[1]:find("2 day prices added", 1, true) ~= nil and
		S.report[2]:find("2 day prices added", 1, true) ~= nil, S.report)
	-- again, an hour and 90 days later, without a new scan
	for _, later in ipairs({3600, 90 * DAY}) do
		local S2, out2 = sync(out, (D0 + 7) * DAY + later)
		T.ok("the same sync again: nothing to write", S2.same == true and #S2.out == 0, S2.report)
		T.check("and it says so", S2.report[#S2.report]:sub(1, 11), "Nothing new")
		T.check("the history did not move", out2[1][2].realms.R.items["2589"].d, want)
	end
	-- a new scan on account one only: day 6 there now counts 2 scans, account two's copy 1
	out[1][2].realms.R.items["2589"].d = want:gsub(";[^;]*$", "") .. ";" .. pts({{D0 + 6, 58, 59, 7, 2}})
	out[1][2].realms.R.items["2589"].cur.t = (D0 + 6) * DAY + 7200
	local S3, out3 = sync(out, (D0 + 7) * DAY)
	T.ok("a new scan: something to write", not S3.same)
	T.check("its day is taken, not added to the old copy", out3[2][2].realms.R.items["2589"].d,
		want:gsub(";[^;]*$", "") .. ";" .. pts({{D0 + 6, 58, 59, 7, 2}}))
end)

T.scene("64 sync: scan points, sellers and the Patterns grid are joined too", function()
	local M = (D0 + 10) * 1440
	local cells = {}
	for i = 1, 42 do cells[i] = "" end
	local function grid(e, t, v, set)
		local c = copy(cells)
		for i, s in pairs(set) do c[i] = s end
		return b36(e) .. "," .. b36(t) .. ",a," .. b36(v) .. ";" .. table.concat(c, ";")
	end
	local one = item(D0 + 9, {{D0 + 1, 10, 11, 5, 1}, {D0 + 9, 10, 11, 5, 1}}, {
		h = pts({{M - 9 * 1440, 1, 1, 1, 1}, {M - 1440, 2, 2, 2, 2}, {M - 700, 3, 3, 3, 3}}),
		sh = sellers({{D0 + 8, 3, 50, 1, "Ann"}, {D0 + 9, 4, 40, 7, "Bob"}}),
		pw = grid(D0, M - 700, D0 + 9, {[1] = b36(200) .. ",rs,5", [2] = b36(100) .. ",rs,5", [3] = b36(300) .. ",rs,5"})})
	local two = item(D0 + 10, {{D0 + 9, 12, 13, 6, 3}, {D0 + 10, 10, 11, 5, 1}}, {
		h = pts({{M - 800, 8, 8, 8, 8}, {M - 700, 9, 9, 9, 9}, {M, 4, 4, 4, 4}}),
		sh = sellers({{D0 + 9, nil, nil, 2, nil}, {D0 + 10, 5, 60, 0, "Bob"}}),
		pw = grid(D0 + 21, M, D0 + 2, {[2] = b36(100) .. ",rt,6", [4] = b36(70) .. ",rt,6"})})
	local _, out = sync({{"one", db({["2589"] = one})}, {"two", db({["2589"] = two})}}, (D0 + 11) * DAY)
	local a, b = out[1][2].realms.R.items["2589"], out[2][2].realms.R.items["2589"]
	T.check("scan points: all of the last 7 days, the newer record's at the same minute", a.h,
		pts({{M - 1440, 2, 2, 2, 2}, {M - 800, 8, 8, 8, 8}, {M - 700, 9, 9, 9, 9}, {M, 4, 4, 4, 4}}))
	T.ok("the day of the scan point left out is still there", a.d:find(b36(D0 + 1) .. ",", 1, true) == 1, a.d)
	T.check("sellers: every day, the known sellers, the most undercuts", a.sh,
		pts({{D0 + 8, 3, 50, 1, "Ann"}, {D0 + 9, 4, 40, 7, "Bob"}, {D0 + 10, 5, 60, 0, "^"}}))
	local g = {}
	for c in (a.pw .. ";"):gmatch("([^;]*);") do g[#g + 1] = c end
	T.check("grid: the newer one's day and time, the later look", g[1], b36(D0 + 21) .. "," .. b36(M) .. ",a," .. b36(D0 + 9))
	T.check("a cell only the older grid has (its weight on the newer one's day)", g[2], b36(100) .. ",rs,5")
	T.check("a cell both have: the one that saw more, not the sum", g[3], b36(100) .. ",rt,6")
	T.check("the other cells", g[4] .. " " .. g[5], b36(150) .. ",rs,5 " .. b36(70) .. ",rt,6")
	T.check("both accounts the same", text(a), text(b))
	T.ok("again: nothing to write", sync(out, (D0 + 12) * DAY).same)
end)

T.scene("64 sync: weeks already made of old days are not counted twice and stay thinned", function()
	-- 20 weeks: account one scans every day (its XNAH thins its old days), account two is only synced (once a week)
	local X = W.start()
	local start = 20802 -- a Tuesday
	local key, scans, most = "2589", 0, 0
	X.Items()[key] = nil
	local a, b = {["2589"] = nil}, {}
	local S
	local env = setmetatable({ACCTS = {}, NOW = 0, SAVEFMT = tool("SaveFormat.lua"), RULES = tool("WorthRules.lua")}, {__index = _G})
	assert(load(TOOL_SOURCES["sync-accounts.lua"], "@sync-accounts.lua", "t", env))()
	S = env.SYNC
	local keep = {scan = 7, days = 365}
	local function count(d) local n, k = 0, 0 for _, p in ipairs(X.UnpackPoints(d)) do n = n + (p[5] or 1) k = k + 1 end return n, k end
	local bad
	for day = 0, 139 do
		local t = (start + day) * DAY + 50000
		X.Record(key, t, 100 + day, 110 + day, 5, 1, "Linen Cloth", 1)
		X.CountUndercut(X.Items()[key], t)
		scans = scans + 1
		if day % 7 == 6 then
			local mine = X.Items()[key]
			local j = copy(mine)
			if b.d then
				S.joinItem(j, b, keep)
				local n = count(j.d)
				if n ~= scans then bad = bad or ("day " .. day .. ": " .. n .. " scans counted, " .. scans .. " made") end
			end
			b = copy(j)
			X.Items()[key] = j
			-- once more the same
			local k = copy(j)
			S.joinItem(k, copy(j), keep)
			if text(k) ~= text(j) then bad = bad or ("day " .. day .. ": joined again it changed") end
			local _, points = count(j.d)
			most = math.max(most, points)
		end
	end
	T.ok("every scan counted exactly once, always", not bad, bad)
	-- 60 days one by one, and one point per week before (11 to 12 weeks), some days of the weeks in between
	T.ok("the history stays thinned", most <= 60 + 12 + 14, most)
	local sh = X.UnpackSellers(X.Items()[key].sh)
	T.ok("the seller days too", #sh <= 60 + 12 + 14, #sh)
	-- a week that is one point on one account (7 scans) and still 3 days on the other: the one with more scans, whole
	local wk = math.floor(start / 7) * 7
	local week = {d = pts({{wk + 3, 10, 12, 5, 7}}), cd = wk + 100, cur = {t = 2}}
	local days = {d = pts({{wk + 1, 20, 22, 5, 1}, {wk + 3, 30, 32, 5, 1}, {wk + 90, 1, 1, 1, 1}}), cd = wk + 90, cur = {t = 1}}
	S.joinItem(week, days, keep)
	T.check("the week from one of them", week.d, pts({{wk + 3, 10, 12, 5, 7}, {wk + 90, 1, 1, 1, 1}}))
	-- the other way round: a kept backup still has the days, the live record lost most of them
	local thin = {d = pts({{wk + 3, 10, 12, 5, 1}}), cd = wk + 100, cur = {t = 2}}
	S.joinItem(thin, {d = pts({{wk + 1, 20, 22, 5, 1}, {wk + 3, 30, 32, 5, 2}}), cd = wk + 10}, keep)
	T.check("the days that say more", thin.d, pts({{wk + 1, 20, 22, 5, 1}, {wk + 3, 30, 32, 5, 2}}))
end)

T.scene("64 sync: a browse row's old market value does not hide another account's newer one", function()
	local one = item(D0 + 5, {{D0 + 5, 10, 11, 5, 1}}, {cur = {t = 5000, min = 90, mkt = 200, mktT = 1000, qty = 5}})
	local two = item(D0 + 5, {{D0 + 5, 10, 11, 5, 1}}, {cur = {t = 4000, min = 95, mkt = 120, qty = 7, auc = 2}})
	local _, out = sync({{"one", db({["2589"] = one})}, {"two", db({["2589"] = two})}}, (D0 + 7) * DAY)
	T.check("the newest lowest price, the newest market value", text(out[2][2].realms.R.items["2589"].cur),
		text({t = 5000, min = 90, mkt = 120, mktT = 4000, qty = 5}))
	T.ok("again: nothing to write", sync(out, (D0 + 7) * DAY).same)
end)

T.scene("64 sync: kept backups give their price history back, once, and nothing else", function()
	local live = item(D0 + 9, {{D0 + 1, 10, 11, 5, 1}, {D0 + 9, 90, 91, 5, 1}}, {n = "Linen Cloth"})
	local old = item(D0 + 5, {{D0 + 1, 10, 11, 5, 1}, {D0 + 4, 40, 41, 5, 2}, {D0 + 5, 50, 51, 5, 1}}, {n = "Old name", pw = "x", ox = 2})
	local older = item(D0 + 3, {{D0 + 3, 30, 31, 5, 1}, {D0 + 4, 44, 45, 5, 1}})
	local gone = item(D0 + 5, {{D0 + 5, 1, 1, 1, 1}})
	local loads = 0
	local function backup(it, extra)
		return function()
			loads = loads + 1
			local d = db({["2589"] = copy(it), ["777"] = copy(gone)}, {chars = {["Old Char"] = {realm = "R", money = 5, at = 1}},
				worth = {["Old Char"] = "1,2"}, settings = {tooltip = false}, watch = {["777"] = true}})
			d.realms.R.ledger = {sales = {{t = 1, name = "Linen Cloth", money = 5, count = 1, char = "Old Char"}}}
			d.realms.R.lastFull = 9e9
			d.realms.R.goldHist = {["Old Char"] = "1,2"}
			d.realms.Other = {items = {["1"] = copy(gone)}}
			if extra then tool("SaveFormat.lua").SavePackDB(d) end -- (a backup in the packed form)
			return d
		end
	end
	local keep = {{name = "sync-b", files = 1, load = backup(old, true)}, {name = "sync-a", files = 1, load = backup(older)}}
	local before = {{"one", db({["2589"] = live})}, {"two", db({})}}
	local S, out = sync(before, (D0 + 10) * DAY, keep)
	local want = pts({{D0 + 1, 10, 11, 5, 1}, {D0 + 3, 30, 31, 5, 1}, {D0 + 4, 40, 41, 5, 2}, {D0 + 5, 50, 51, 5, 1}, {D0 + 9, 90, 91, 5, 1}})
	local got = out[1][2].realms.R.items["2589"]
	T.check("the days are back", got.d, want)
	T.check("on the other account too", out[2][2].realms.R.items["2589"].d, want)
	T.ok("said in plain words", S.report[1]:find("Brought back from the kept backup sync-b: 2 day prices (2026-12-17 to 2026-12-18)", 1, true) ~= nil
		and S.report[2]:find("sync-a: 1 day prices", 1, true) ~= nil, S.report)
	-- without the prices: exactly what a sync without kept backups writes
	local _, plain = sync(before, (D0 + 10) * DAY)
	local function rest(d)
		d = copy(d)
		d.sync.restored = nil
		d.realms.R.items["2589"].d = nil
		return text(d)
	end
	for i = 1, 2 do T.check("nothing else came from it (" .. i .. ")", rest(out[i][2]), rest(plain[i][2])) end
	T.ok("an item no account knows any more stays away", not out[1][2].realms.R.items["777"] and not out[1][2].realms.Other)
	T.ok("the name, grid and count of the live record stay", got.n == "Linen Cloth" and got.pw == nil and got.ox == nil)
	T.ok("marked in every account's data", out[1][2].sync.restored["sync-a"] and out[2][2].sync.restored["sync-b"])
	loads = 0
	local S2 = sync(out, (D0 + 11) * DAY, keep)
	T.ok("the next sync does not read them again and changes nothing", loads == 0 and S2.same, S2.report)
	-- one account's mark is enough (the others' files were replaced meanwhile); a new backup is read
	out[1][2].sync = nil
	keep[3] = {name = "sync-c", files = 1, load = backup(item(D0 + 7, {{D0 + 7, 70, 71, 5, 1}}))}
	local _, out3 = sync(out, (D0 + 11) * DAY, keep)
	T.ok("only the new one read", loads == 1 and out3[1][2].sync.restored["sync-a"] ~= nil, loads)
	T.ok("its day too", out3[1][2].realms.R.items["2589"].d:find(b36(D0 + 7) .. ",", 1, true) ~= nil)
end)

T.scene("64 sync: sales of the same second, settings and unknown fields stay as they are", function()
	local function sale(n, char) return {t = 5000, key = "2589", name = "Linen Cloth", count = n, money = 10 * n, char = char, who = "B" .. n} end
	local a = db({}, {chars = {["A"] = {realm = "R", money = 5, at = 9}}, watch = {["2589"] = true}, watchOrder = {"2589"}, newThing = {1, 2, {x = 0.5}}})
	a.settings.text = 'quotes " and \\ and\nlines \195\169 \255'
	a.realms.R.ledger = {sales = {sale(1, "A"), sale(2, "A"), sale(3, "A"), sale(3, "A")}, buys = {sale(9)}, seen = {["x|y"] = 5000.25}}
	local long = {} -- (longer than any list this version reads)
	for i = 1, 20 do long[i] = i end
	a.realms.R.unreadItems = {["5"] = long}
	local b = db({["5"] = item(D0, {{D0, 1, 1, 1, 1}}, {newField = {1}, h = false or nil})}, {chars = {["B"] = {realm = "R", money = 7, at = 9}}})
	b.realms.R.ledger = {sales = {sale(4, "B"), sale(5, "B")}}
	local S, out = sync({{"one", a}, {"two", b}}, (D0 + 10) * DAY)
	local L = out[1][2].realms.R.ledger
	local order = {}
	for i, e in ipairs(L.sales) do order[i] = e.who end
	T.check("all six sales, in order", table.concat(order, " "), "B1 B2 B3 B3 B4 B5")
	T.check("the purchase without a character", #L.buys, 1)
	T.check("settings", text(out[1][2].settings), text(a.settings))
	T.check("a field the tool does not know", text(out[1][2].newThing), text(a.newThing))
	T.check("lists of a newer XNAH", text(out[1][2].realms.R.unreadItems), text(a.realms.R.unreadItems))
	T.check("an unknown field of an item, on both", text(out[1][2].realms.R.items["5"].newField), "{1=1}")
	T.ok("again: nothing to write", sync(out, (D0 + 11) * DAY).same)
end)

T.scene("64 sync: an account whose file was lost gets its characters and sales back; a forgotten one goes", function()
	local a = db({}, {chars = {["A"] = {realm = "R", money = 5, at = 9}}})
	local b = db({}, {chars = {["B"] = {realm = "R", money = 7, at = 9}, ["B2"] = {realm = "R", money = 8, at = 9}},
		worth = {["B"] = "a,5;b,6"}})
	b.realms.R.ledger = {sales = {{t = 50, name = "Linen Cloth", money = 5, count = 1, char = "B"}, {t = 60, name = "Linen Cloth", money = 5, count = 1, char = "B"}}}
	b.realms.R.goldHist = {["B"] = "a,5"}
	local _, out = sync({{"one", a}, {"two", b}}, (D0 + 10) * DAY)
	T.ok("one holds copies", out[1][2].chars["B"].acct == "two" and #out[1][2].realms.R.ledger.sales == 2)
	-- the file of "two" is gone / it is new with one of the characters and one new sale
	local fresh = db({}, {chars = {["B"] = {realm = "R", money = 99, at = 99}}, worth = {["B"] = "b,7;c,8"}})
	fresh.realms.R.ledger = {sales = {{t = 60, name = "Linen Cloth", money = 5, count = 1, char = "B"}, {t = 70, name = "Linen Cloth", money = 6, count = 1, char = "B"}}}
	for i, two in ipairs({false, fresh}) do
		local S, back = sync({out[1], {"two", two or nil}}, (D0 + 11) * DAY)
		local d = back[2][2]
		T.ok(i .. ": its characters are its own again", d.chars["B"] and d.chars["B2"] and not d.chars["B"].acct and d.chars["A"].acct == "one", S.report)
		T.check(i .. ": its sales, none twice", #d.realms.R.ledger.sales, i == 1 and 2 or 3)
		T.check(i .. ": also on the other account", #back[1][2].realms.R.ledger.sales, i == 1 and 2 or 3)
		T.check(i .. ": its net worth", d.worth["B"], i == 1 and "a,5;b,6" or "a,5;b,7;c,8")
		T.check(i .. ": its gold history", d.realms.R.goldHist["B"], "a,5")
		T.check(i .. ": the newest gold", back[1][2].chars["B"].money, i == 1 and 7 or 99)
	end
	-- forgotten on its own account (that file was synced before): it goes everywhere
	out[2][2].chars["B2"] = nil
	local _, later = sync(out, (D0 + 11) * DAY)
	T.ok("a character forgotten on its account goes", later[1][2].chars["B2"] == nil and later[1][2].chars["B"] ~= nil)
	-- its account is not on this PC any more: the copy stays
	local _, alone = sync({out[1], {"three", db({})}}, (D0 + 11) * DAY)
	T.ok("a character of an account that is not here stays", alone[1][2].chars["B"] ~= nil and #alone[1][2].realms.R.ledger.sales == 2)
end)
