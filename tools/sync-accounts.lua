-- Merges the XNAH saved data of several WoW accounts (run by tools/sync-accounts.js through fengari; never part of the
-- addon). Each account keeps its own characters, mailbox ledger, settings and tracked list (XNAHDB.watch and the order
-- you dragged it into, watchOrder - left as they are); it gets a copy of:
--   - the characters of the other accounts (XNAHDB.chars[name] with acct = that account's label) and their net worth
--     history, so the Wealth page shows every character;
--   - the ledger entries (sales, purchases, expired, cancelled) of those characters, whole (every field, also the
--     deposit lost on an expired or cancelled one, e.lost), and their gold history (realm goldHist; your own postings,
--     ledger.posts with their deposits, and ledger.dep / depSince stay with each account: only its own mails are matched
--     with them);
--   - prices: per item the newest observation of any account (a scan on one account helps all) and the price history of
--     ALL accounts joined (see "one item of two records" below), vendor prices, recipes and which characters know them;
--   - your notes on the graphs (realm notes): per day the one written (or removed) last on any account.
-- Then the same net worth and sales rules as the addon (XNAH/WorthRules.lua, RULES): sales / purchases saved twice
-- taken out, net worth points that counted auctions already gone lowered (once per character: worthFix, which travels
-- with the character's history, as do worthNew), old auction lists made lots, and worthTotal rebuilt from the
-- characters' own histories (each character counted once, from its own account: nothing is ever added twice).
-- An account whose saved file was lost (none, or a new one that was never synced) gets its characters, their sales and
-- their histories back from the copies the other accounts hold.
--
-- Kept backups (KEEP): the price HISTORY of old backups is joined in once per backup - only prices, only of items some
-- account still knows; never the ledger, gold, characters or settings. XNAHDB.sync.restored = {[backup] = when} says
-- which ones were done.
--
-- Doing it again without anything new changes nothing (then SYNC.same = true and there is no text to write).
-- In:  ACCTS = {{label = "wow1", db = XNAHDB table or nil}, ...}, NOW = seconds
--   SAVEFMT = the functions of the addon's XNAH/SaveFormat.lua (sync-accounts.js loads it): files written by XNAH after
--   v0.19.0 keep item records and market shape entries as lists. Every file is read in either form; each account's
--   new file is written in the form its file had (an old one stays old: the game packs it at its next logout).
--   RULES = the functions of the addon's XNAH/WorthRules.lua (sync-accounts.js loads it).
--   KEEP = nil or {{name = "sync-2026-12-12-03-25", files = number of files, load = function(n) return XNAHDB of file n
--   end}, ...} (read one after the other, so only one is in memory)
-- Out: SYNC.out[i] = text of the new XNAH.lua of ACCTS[i]; SYNC.db[i] = the same as a table; SYNC.report = lines;
--   SYNC.same = true: nothing new, nothing to write; SYNC.check(i, db) = is db (the text read back) the same data?
SYNC = {out = {}, report = {}, db = {}}
local function say(s) SYNC.report[#SYNC.report + 1] = s end
assert(type(SAVEFMT) == "table" and SAVEFMT.SaveUnpackDB, "SAVEFMT (XNAH/SaveFormat.lua) is not loaded")
assert(type(RULES) == "table" and RULES.WorthSalesClean, "RULES (XNAH/WorthRules.lua) is not loaded")
for _, a in ipairs(ACCTS) do
	a.packed = SAVEFMT.SaveIsPacked(a.db)
	SAVEFMT.SaveUnpackDB(a.db)
end

local function copy(t)
	if type(t) ~= "table" then return t end
	local o = {}
	for k, v in pairs(t) do o[k] = copy(v) end
	return o
end
-- the same data? skip = keys of this table left out; near = numbers may differ in the 13th digit (written as text)
local function same(a, b, skip, near)
	if a == b then return true end
	if type(a) ~= "table" or type(b) ~= "table" then
		return near and type(a) == "number" and type(b) == "number" and math.abs(a - b) <= math.abs(a) * 1e-12
	end
	-- (most values are the same text or number: no call for those - this looks at everything saved)
	for k, v in pairs(a) do
		local w = b[k]
		if v ~= w and not (skip and skip[k]) and not same(v, w, nil, near) then return false end
	end
	for k in pairs(b) do if a[k] == nil and not (skip and skip[k]) then return false end end
	return true
end

-- [[ one item of two records: joining the price history ]] texts of points, oldest first, "stamp,...;stamp,...", numbers
-- in base 36 (Data.lua): h = one point per scan (stamp = minute), d = one per day ("day,min,mkt,qty,scans"), sh = one
-- per day ("day,sellers,top,undercuts,name"). Every point either record has is kept; one that both have is taken from
-- ONE of them, never averaged or added up: the accounts hold copies of the same scans after every sync, so adding would
-- count them again each time. a is always the record with the newer price.
--   h: a minute both have: a's. Then as the addon does at every scan: only the last keepScanDays days before the newest
--      point (the days before are in d).
--   d: a day both have: the one with more scans (a's on a tie).
--   sh: a day both have: a's sellers when it has them (else b's), the higher number of undercuts.
-- The addon makes days older than 60 days one point per week (X.Thin, when it records the item: it.cd = the day it did),
-- in the week's 4th day. The accounts do that at different times, so a week can be one point (counting all its scans)
-- here and still seven days there: those weeks are taken whole from ONE record, the one with more scans (on a tie the
-- one with fewer points, so the thinning stays done and the files do not grow).
local n36 = function(s) return s and s ~= "" and tonumber(s, 36) or nil end
local find, sub, match, gmatch, concat = string.find, string.sub, string.match, string.gmatch, table.concat
local function firstStamp(s) return s and n36(match(s, "^([^,;]*)")) end
local function lastStamp(s) -- (looked for near the end only: these texts are long)
	if not s then return nil end
	local n = 64
	while true do
		local tail = n < #s and sub(s, -n) or s
		local p = match(tail, "^.*;([^;]*)$") or tail == s and s
		if p then return n36(match(p, "^([^,]*)")) end
		n = n * 4
	end
end
-- the points of a text -> {point text ...}, {stamp ...}
local function points(s)
	local list, at, n = {}, {}, 0
	for p, t in gmatch(s or "", "(([^,;]*)[^;]*)") do
		local v = p ~= "" and n36(t)
		if v then n = n + 1 list[n], at[n] = p, v end
	end
	return list, at, n
end
local function scansOf(p) return n36(match(p, "^[^,]*,[^,]*,[^,]*,[^,]*,([^,]*)$")) or 1 end
-- points before `limit` off the front (Data.lua's prune)
local function prune(s, limit)
	while s and s ~= "" do
		local t = firstStamp(s)
		if not t or t >= limit then break end
		local cut = find(s, ";", 1, true)
		if not cut then return "" end
		s = sub(s, cut + 1)
	end
	return s
end
-- two sorted lists (from ia / ib on) into out by stamp; pick(pa, pb) = the point to take when both have the stamp and
-- they differ -> points of b used, stamps only b had (how many, the first, the last)
local function merge(out, la, ta, na, ia, lb, tb, nb, ib, pick)
	local used, new, n, lo, hi = 0, 0, #out, nil, nil
	while ia <= na or ib <= nb do
		local x, y = ta[ia], tb[ib]
		n = n + 1
		if y == nil or (x ~= nil and x < y) then
			out[n] = la[ia]
			ia = ia + 1
		elseif x == nil or y < x then
			out[n] = lb[ib]
			ib, used, new, lo, hi = ib + 1, used + 1, new + 1, lo or y, y
		else
			local p, q = la[ia], lb[ib]
			if p ~= q then
				local r = pick and pick(p, q) or p
				if r ~= p then used, p = used + 1, r end
			end
			out[n] = p
			ia, ib = ia + 1, ib + 1
		end
	end
	return used, new, lo, hi
end
-- -> the joined text (a itself when b adds nothing), how many stamps only b had
local function joinScans(a, b, keepDays)
	if not b or b == "" or a == b then return a, 0 end
	if not a or a == "" then return b, 0 end
	local limit = math.max(lastStamp(a) or 0, lastStamp(b) or 0) - keepDays * 1440
	if (lastStamp(b) or 0) < limit then return a, 0 end
	b = prune(b, limit)
	local la, ta, na = points(a)
	local lb, tb, nb = points(b)
	local out = {}
	local used, new = merge(out, la, ta, na, 1, lb, tb, nb, 1)
	if used == 0 then return a, 0 end
	return prune(concat(out, ";"), limit), new
end
-- (a on a tie)
local function moreScans(p, q) return scansOf(q) > scansOf(p) and q or p end
-- the first day no record can have made weeks of yet (it is a Thursday 0:00: days / 7 as the addon counts weeks)
local THIN_AFTER = 60
local function dailyFrom(acd, bcd) return math.ceil((math.max(acd or 0, bcd or 0) - THIN_AFTER) / 7) * 7 end
-- the points before day z, by week -> weeks[week] = {a's points, b's points, a's days, b's days} (order = the week
-- numbers), the index of the first point from z on
local function weeksOf(list, at, n, z, weeks, order, side)
	local i = 1
	while i <= n and at[i] < z do
		local wk = math.floor(at[i] / 7)
		local w = weeks[wk]
		if not w then w = {{}, {}, {}, {}} weeks[wk] = w order[#order + 1] = wk end
		local l = w[side]
		l[#l + 1] = list[i]
		w[side + 2][#l] = at[i]
		i = i + 1
	end
	return i
end
-- how many scans a week's points count, and whether it has one on the day a week's point gets
local function weekStats(l, at, wk)
	local n, mid = 0, false
	for i, p in ipairs(l) do
		n = n + scansOf(p)
		if at[i] == wk * 7 + 3 then mid = true end
	end
	return n, mid
end
-- -> joined text, days only b had, the first and the last of them, choice = {[week] = "a" / "b" (it has more scans) / "both" (still days in both); nil:
-- the same scans} for the sellers of the weeks before z
local function joinDays(a, acd, b, bcd, keepDays)
	if not b or b == "" or a == b then return a, 0 end
	local lb, tb, nb = points(b)
	if not a or a == "" then return b, nb, tb[1], tb[nb] end
	local la, ta, na = points(a)
	local out, used, new, ia, ib, choice, lo, hi = {}, 0, 0, 1, 1, nil, nil, nil
	local z = dailyFrom(acd, bcd)
	if (ta[1] and ta[1] < z) or (tb[1] and tb[1] < z) then
		local weeks, order = {}, {}
		choice = {}
		ia = weeksOf(la, ta, na, z, weeks, order, 1)
		ib = weeksOf(lb, tb, nb, z, weeks, order, 2)
		table.sort(order)
		for _, wk in ipairs(order) do
			local w = weeks[wk]
			local pa, pb = w[1], w[2]
			local xa, ma = weekStats(pa, w[3], wk)
			local xb, mb = weekStats(pb, w[4], wk)
			local from
			if #pa == 0 then from = pb
			elseif #pb == 0 then from = pa
			elseif not ma and not mb then choice[wk] = "both"
			elseif xa ~= xb then
				choice[wk] = xa > xb and "a" or "b"
				from = xa > xb and pa or pb
			else from = #pb < #pa and pb or pa end
			if from then
				for _, p in ipairs(from) do out[#out + 1] = p end
				if from == pb then
					used = used + 1
					if #pb > #pa then new, lo, hi = new + #pb - #pa, lo or w[4][1], w[4][#pb] end
				end
			else
				local u, k, x, y = merge(out, pa, w[3], #pa, 1, pb, w[4], #pb, 1, moreScans)
				used, new, lo, hi = used + u, new + k, lo or x, y or hi
			end
		end
	end
	local u, k, x, y = merge(out, la, ta, na, ia, lb, tb, nb, ib, moreScans)
	used, new, lo, hi = used + u, new + k, lo or x, y or hi
	if used == 0 then return a, 0, nil, nil, choice end
	local s = concat(out, ";")
	s = prune(s, (lastStamp(s) or 0) - keepDays)
	if s == a then return a, 0, nil, nil, choice end
	return s, new, lo, hi, choice
end
-- seller points -> {{day text, sellers, top, undercuts, name}, ...} ("^" = the name of the point before), days, how many
local function sellerPoints(s)
	local list, at, n = points(s)
	local out, prev = {}, nil
	for i = 1, n do
		local d, x, y, z, e = match(list[i], "^([^,]*),([^,]*),([^,]*),([^,]*),?(.*)$")
		if not d then return nil end -- (a form this tool does not know)
		if e == "^" then e = prev or "" end
		prev = e
		out[i] = {d, x, y, z, e}
	end
	return out, at, n
end
local function pickSeller(p, q)
	local r = p
	if p[2] == "" and q[2] ~= "" then r = {p[1], q[2], q[3], p[4], q[5]} end
	if (n36(q[4]) or 0) > (n36(p[4]) or 0) then r = {r[1], r[2], r[3], q[4], r[5]} end
	return r
end
local function joinSellers(a, acd, b, bcd, keepDays, choice)
	if not b or b == "" or a == b then return a end
	if not a or a == "" then return b end
	local la, ta, na = sellerPoints(a)
	local lb, tb, nb = sellerPoints(b)
	if not la or not lb then return a end
	local out, used, ia, ib = {}, 0, 1, 1
	local z = dailyFrom(acd, bcd)
	if (ta[1] and ta[1] < z) or (tb[1] and tb[1] < z) then
		local weeks, order = {}, {}
		ia = weeksOf(la, ta, na, z, weeks, order, 1)
		ib = weeksOf(lb, tb, nb, z, weeks, order, 2)
		table.sort(order)
		for _, wk in ipairs(order) do
			-- (these points do not say how many scans they stand for: the week from the record whose prices were taken; the
			-- same scans in both: from the one whose weeks were made later)
			local w, c = weeks[wk], choice and choice[wk]
			if not c then c = (acd or 0) > (bcd or 0) and "a" or (acd or 0) < (bcd or 0) and "b" or "both" end
			if #w[1] == 0 then c = "b" elseif #w[2] == 0 then c = "a" end
			if c == "both" then
				used = used + merge(out, w[1], w[3], #w[1], 1, w[2], w[4], #w[2], 1, pickSeller)
			else
				for _, p in ipairs(c == "a" and w[1] or w[2]) do out[#out + 1] = p end
				if c == "b" then used = used + 1 end
			end
		end
	end
	used = used + merge(out, la, ta, na, ia, lb, tb, nb, ib, pickSeller)
	if used == 0 then return a end
	local parts, prev = {}, nil
	for i, p in ipairs(out) do
		local e = p[5]
		parts[i] = p[1] .. "," .. p[2] .. "," .. p[3] .. "," .. p[4] ..
			(e == "" and "" or e == prev and ",^" or ("," .. e))
		prev = e
	end
	local s = concat(parts, ";")
	return prune(s, (lastStamp(s) or 0) - keepDays)
end
-- the Patterns grid (Patterns.lua): "e,t,b,v;cell;..." - 42 cells "weight,price,listed[,weight of the prices]", weights
-- counted from day e (they grow 2x every 21 days). The grid with the newest observation, but each cell from the grid that
-- saw more then (weights of b brought to a's day e) - one or the other, never added up.
local GRID_CELLS, GRID_HALF = 42, 21
local function gridTime(pw) return type(pw) == "string" and n36(match(pw, "^[^,;]*,([^,;]*),")) or 0 end
local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"
local function b36(n)
	n = math.floor(n + 0.5)
	if n <= 0 then return "0" end
	local out = ""
	while n > 0 do
		local r = math.floor(n % 36)
		out = sub(DIGITS, r + 1, r + 1) .. out
		n = math.floor((n - r) / 36)
	end
	return out
end
local function gridParts(pw)
	local out = {}
	for p in gmatch(pw .. ";", "([^;]*);") do out[#out + 1] = p end
	if #out ~= GRID_CELLS + 1 then return nil end
	local e, t, b, v = match(out[1], "^([^,]*),([^,]*),([^,]*),([^,]*)$")
	if not n36(e) then return nil end
	return out, n36(e), t, b, v
end
local function joinGrid(a, b)
	if not b or b == "" or a == b then return a end
	if not a or a == "" then return b end
	if gridTime(b) > gridTime(a) then a, b = b, a end
	local pa, ea, t, base, va = gridParts(a)
	local pb, eb, _, _, vb = gridParts(b)
	if not pa then return pb and b or a end
	if not pb then return a end
	local f = 2 ^ ((eb - ea) / GRID_HALF)
	local used = false
	for i = 2, GRID_CELLS + 1 do
		if pa[i] ~= pb[i] and pb[i] ~= "" then
			local w, rest = match(pb[i], "^([^,]*)(.*)$")
			local wb = (n36(w) or 0) * f
			-- (more than one hundredth of an observation: rounding does not count)
			if wb > (n36(match(pa[i], "^([^,]*)")) or 0) + 1 then
				if f == 1 then pa[i] = pb[i] else
					local r, q, p = match(rest, "^,([^,]*),([^,]*),?([^,]*)$")
					if r then pa[i] = b36(wb) .. "," .. r .. "," .. q .. (p ~= "" and ("," .. b36(n36(p) * f)) or "") end
				end
				used = true
			end
		end
	end
	-- (looked at last: the later day of both; it only says how long the grid is kept)
	if (n36(vb) or 0) > (n36(va) or 0) then va, used = vb, true end
	if not used then return a end
	pa[1] = match(pa[1], "^([^,]*)") .. "," .. t .. "," .. base .. "," .. va
	return concat(pa, ";")
end

local function curT(it) return it and type(it.cur) == "table" and it.cur.t or 0 end
-- when a current market value was seen (a browse row brings only a lowest price and keeps the older market value: mktT)
local function mktT(c) return c and c.mkt and (c.mktT or c.t) or 0 end
local JOINED = {h = true, d = true, sh = true, pw = true, cur = true, cd = true, ox = true}
-- b joined into a (a = the newer price; it is changed, b is not) -> days only b had: how many, the first, the last
local function joinItem(a, b, keep)
	for k, v in pairs(b) do
		if not JOINED[k] and (a[k] == nil or a[k] == "") then a[k] = v end
	end
	if a.cur == nil then a.cur = b.cur
	elseif type(b.cur) == "table" and a.cur.min and (a.cur.mktT or not a.cur.mkt) and mktT(b.cur) > mktT(a.cur) then
		a.cur = copy(a.cur)
		a.cur.mkt, a.cur.mktT = b.cur.mkt, mktT(b.cur)
	end
	a.h = joinScans(a.h, b.h, keep.scan)
	local new, lo, hi, choice
	a.d, new, lo, hi, choice = joinDays(a.d, a.cd, b.d, b.cd, keep.days)
	a.sh = joinSellers(a.sh, a.cd, b.sh, b.cd, keep.days, choice)
	a.pw = joinGrid(a.pw, b.pw)
	if (b.cd or 0) > (a.cd or 0) then a.cd = b.cd end
	return new, lo, hi
end
SYNC.joinItem, SYNC.joinScans, SYNC.joinDays, SYNC.joinSellers, SYNC.joinGrid = joinItem, joinScans, joinDays, joinSellers, joinGrid

-- [[ an account whose saved file was lost ]] (no file, or a new one: never synced) while others still hold copies of its
-- characters: those come back as its own, with their sales, net worth and gold history. (A character that is missing
-- from a file that WAS synced was forgotten there on purpose: it goes everywhere.)
local KINDS = {"sales", "buys", "expired", "cancelled"}
local function sameEntry(x, y)
	return x.t == y.t and x.name == y.name and x.key == y.key and x.money == y.money and x.count == y.count and x.char == y.char
end
local function joinDaily(a, b) -- "day,copper;..." of two copies: every day, a's where both have it
	if type(b) ~= "string" or b == "" or a == b then return a end
	if type(a) ~= "string" or a == "" then return b end
	local la, ta, na = points(a)
	local lb, tb, nb = points(b)
	local out = {}
	merge(out, la, ta, na, 1, lb, tb, nb, 1)
	return concat(out, ";")
end
for _, a in ipairs(ACCTS) do
	if not (a.db and type(a.db.sync) == "table") then
		local from = {} -- [char] = the account with the newest copy
		for _, b in ipairs(ACCTS) do
			if b ~= a and b.db and b.db.chars then
				for name, c in pairs(b.db.chars) do
					local have = from[name]
					if c.acct == a.label and (not have or (c.at or 0) > (have.db.chars[name].at or 0)) then from[name] = b end
				end
			end
		end
		local names = {}
		for name in pairs(from) do names[#names + 1] = name end
		table.sort(names)
		if #names > 0 then
			if not a.db then a.db, a.packed = {v = 1}, false end
			local db = a.db
			for _, f in ipairs({"chars", "worth", "worthNew", "worthFix", "realms"}) do db[f] = db[f] or {} end
			for _, name in ipairs(names) do
				local b = from[name].db
				if not db.chars[name] then
					local c = copy(b.chars[name])
					c.acct = nil
					db.chars[name] = c
				end
				db.worth[name] = joinDaily(db.worth[name], b.worth and b.worth[name])
				for _, f in ipairs({"worthNew", "worthFix"}) do
					if db[f][name] == nil then db[f][name] = copy(b[f] and b[f][name]) end
				end
				for rk, br in pairs(b.realms or {}) do
					local r = db.realms[rk] or {items = {}, scans = {}}
					db.realms[rk] = r
					r.ledger = r.ledger or {}
					for _, kind in ipairs(KINDS) do
						local list, had = r.ledger[kind] or {}, {}
						r.ledger[kind] = list
						for i, e in ipairs(list) do had[i] = e end
						for _, e in ipairs(br.ledger and br.ledger[kind] or {}) do
							if e.char == name then
								local at
								for i, x in pairs(had) do if sameEntry(x, e) then at = i break end end
								if at then had[at] = nil else list[#list + 1] = copy(e) end
							end
						end
					end
					if type(br.goldHist) == "table" and br.goldHist[name] and not (r.goldHist and r.goldHist[name]) then
						r.goldHist = r.goldHist or {}
						r.goldHist[name] = copy(br.goldHist[name])
					end
				end
			end
			say(a.label .. ": its XNAH data is new or was lost: " .. #names ..
				" characters with their sales and history brought back from the other accounts")
		end
	end
end

-- [[ who owns which character ]] a character without acct (or acct = this label) was written by this account
local owner = {} -- [char] = {label, rec, worth, worthNew, worthFix}
local present = {} -- [label] = true: an account whose own data is here
for _, a in ipairs(ACCTS) do
	local db = a.db
	if db then present[a.label] = true end
	if db and db.chars then
		for name, c in pairs(db.chars) do
			if not c.acct or c.acct == a.label then
				local prev = owner[name]
				if not prev or (c.at or 0) > (prev.rec.at or 0) then
					owner[name] = {label = a.label, rec = c, worth = db.worth and db.worth[name],
						worthNew = db.worthNew and db.worthNew[name], worthFix = db.worthFix and db.worthFix[name]}
				end
			end
		end
	end
end

-- [[ prices: per item one record for all accounts, per realm ]]
local realms = {} -- [rk] = {items = {[key] = the joined record}, lastFull}
local vsell, vbuy, recipes, known = {}, {}, {}, {}
-- your notes on the graphs (realm notes = {[day] = {t = written, x = text}}; a removed note is {t} without text): per
-- day the one written last on any account, so a note added on one account shows on all, and one removed stays removed
local notes = {} -- [rk] = {[day] = note}
local keep = {scan = 7, days = 365} -- Data.lua's keepScanDays / keepDays (the longest of any account)
for _, a in ipairs(ACCTS) do
	local s = a.db and type(a.db.settings) == "table" and a.db.settings or {}
	keep.scan = math.max(keep.scan, tonumber(s.keepScanDays) or 0)
	keep.days = math.max(keep.days, tonumber(s.keepDays) or 0)
end
for _, a in ipairs(ACCTS) do
	for rk, r in pairs(a.db and a.db.realms or {}) do
		if type(r.notes) == "table" then
			notes[rk] = notes[rk] or {}
			for day, e in pairs(r.notes) do
				local have = notes[rk][day]
				if type(e) == "table" and (not have or (e.t or 0) > (have.t or 0)) then notes[rk][day] = e end
			end
		end
	end
end
-- the records of one item (of the accounts, in their order) -> the joined one (the same table when all are the same)
local function joinAll(list)
	local first = list[1]
	local all = true
	for i = 2, #list do if not same(first, list[i]) then all = false break end end
	if all then return first end
	-- the newest price first (the accounts' order where they are as old)
	local order = {}
	for i, it in ipairs(list) do order[i] = {it = it, i = i} end
	table.sort(order, function(x, y)
		if curT(x.it) ~= curT(y.it) then return curT(x.it) > curT(y.it) end
		return x.i < y.i
	end)
	local j = {}
	for k, v in pairs(order[1].it) do j[k] = v end
	for i = 2, #order do joinItem(j, order[i].it, keep) end
	return j
end
for n, a in ipairs(ACCTS) do
	local db = a.db
	a.newer, a.itemsChanged = 0, false
	if db then
		for rk, r in pairs(db.realms or {}) do
			local m = realms[rk] or {items = {}}
			realms[rk] = m
			for key in pairs(r.items or {}) do
				if m.items[key] == nil then
					-- (the accounts before this one do not have it)
					local list = {}
					for i = n, #ACCTS do
						local o = ACCTS[i].db
						o = o and o.realms and o.realms[rk]
						o = o and o.items and o.items[key]
						if o then list[#list + 1] = o end
					end
					m.items[key] = joinAll(list)
				end
			end
			if r.lastFull and (not m.lastFull or r.lastFull > m.lastFull) then m.lastFull = r.lastFull end
		end
		for id, v in pairs(db.vsell or {}) do vsell[id] = v end
		for id, v in pairs(db.vbuy or {}) do
			if not vbuy[id] or (v.at or 0) > (vbuy[id].at or 0) then vbuy[id] = v end
		end
		for rid, rec in pairs(db.recipes or {}) do
			if not recipes[rid] or (rec.at or 0) > (recipes[rid].at or 0) then recipes[rid] = rec end
		end
		for char, list in pairs(db.known or {}) do
			known[char] = known[char] or {}
			for rid, v in pairs(list) do known[char][rid] = v end
		end
	end
end

-- [[ kept backups: their price history, once ]]
local restored = {} -- [backup] = when it was joined in (of any account: it wrote the prices to all)
for _, a in ipairs(ACCTS) do
	local done = a.db and type(a.db.sync) == "table" and a.db.sync.restored
	for name, t in pairs(type(done) == "table" and done or {}) do restored[name] = math.min(t, restored[name] or t) end
end
-- (noon: the same date in every time zone)
local function dayText(d) return os.date("%Y-%m-%d", d * 86400 + 43200) end
SYNC.restored = 0
do
	local mine = {} -- [joined record] = true: made here (the others belong to an account's data: copied before a change)
	for _, k in ipairs(KEEP or {}) do
		if not restored[k.name] then
			local days, from, to = 0, nil, nil
			local last = {} -- [realm : item] = {h, d, sh} of the file before (a backup's files are mostly copies of each other)
			for n = 1, k.files do
				local db = k.load(n)
				SAVEFMT.SaveUnpackDB(db)
				for rk, r in pairs(type(db) == "table" and db.realms or {}) do
					local m = realms[rk]
					for key, old in pairs(m and r.items or {}) do
						local it = m.items[key]
						-- (only what the history needs; an item no account knows any more was removed on purpose)
						local id = rk .. ":" .. key
						local l = last[id]
						if type(old) == "table" and not (l and l[1] == old.h and l[2] == old.d and l[3] == old.sh and l[4] == old.pw) then
							last[id] = {old.h, old.d, old.sh, old.pw}
						else it = nil end
						if it and old[1] == nil then
							local j = it
							if not mine[it] then
								j = {}
								for f, v in pairs(it) do j[f] = v end
							end
							local new, lo, hi = joinItem(j, {h = old.h, d = old.d, sh = old.sh, pw = j.pw and old.pw, cd = old.cd}, keep)
							if new > 0 then
								days, from, to = days + new, math.min(from or lo, lo), math.max(to or hi, hi)
							end
							if j ~= it and not same(j, it) then m.items[key], mine[j] = j, true end
						end
					end
				end
				db = nil
			end
			restored[k.name] = NOW
			SYNC.restored = SYNC.restored + 1
			if days > 0 then
				say("Brought back from the kept backup " .. k.name .. ": " .. days .. " day prices (" ..
					dayText(from) .. " to " .. dayText(to) .. ")")
			else
				say("Kept backup " .. k.name .. ": all its day prices are here already")
			end
		end
	end
end

-- [[ what is new for each account ]]
local function countPoints(s) return s and s ~= "" and select(2, s:gsub(";", "")) + 1 or 0 end
for _, a in ipairs(ACCTS) do
	a.days = 0
	for rk, m in pairs(realms) do
		local r = a.db and a.db.realms and a.db.realms[rk]
		local items = r and r.items or {}
		for key, j in pairs(m.items) do
			local it = items[key]
			if it ~= j and not (it and same(it, j)) then
				a.itemsChanged = true
				if curT(j) > curT(it) then a.newer = a.newer + 1 end
				if not it or it.d ~= j.d then a.days = a.days + math.max(0, countPoints(j.d) - countPoints(it and it.d)) end
			end
		end
	end
end

-- [[ ledger entries of each account's own characters ]]
local function ownedBy(char, label)
	local o = char and owner[char]
	return o and o.label == label
end
-- by time, entries of the same second in the order they came (table.sort alone would shuffle them at every sync)
local function byTime(list)
	local at = {}
	for i, e in ipairs(list) do at[e] = i end
	table.sort(list, function(x, y)
		if (x.t or 0) ~= (y.t or 0) then return (x.t or 0) < (y.t or 0) end
		return at[x] < at[y]
	end)
	return list
end
-- a copy of an account's data without its items (they are one table for all accounts, never changed here)
local function copyData(src)
	local db = {}
	for k, v in pairs(src) do
		if k == "realms" then
			db.realms = {}
			for rk, r in pairs(v) do
				local c = {}
				for f, x in pairs(r) do if f ~= "items" then c[f] = copy(x) end end
				db.realms[rk] = c
			end
		else db[k] = copy(v) end
	end
	return db
end

-- [[ build each account's new data ]]
local labels = {}
for _, a in ipairs(ACCTS) do labels[#labels + 1] = a.label end
local anyNew = SYNC.restored > 0
local lines = {}
for i, a in ipairs(ACCTS) do
	local db = a.db and copyData(a.db) or {v = 1}
	db.chars = db.chars or {}
	db.worth, db.worthNew, db.worthFix = db.worth or {}, db.worthNew or {}, db.worthFix or {}
	-- characters: own ones stay, the others' come in fresh (and ones no longer owned anywhere are dropped - only when
	-- their account's data is here to say so: else this copy may be the last one)
	local imported = 0
	for name, c in pairs(db.chars) do
		if c.acct and c.acct ~= a.label and (owner[name] or present[c.acct]) then
			db.chars[name], db.worth[name], db.worthNew[name], db.worthFix[name] = nil, nil, nil, nil
		end
	end
	for name, o in pairs(owner) do
		if o.label ~= a.label then
			local c = copy(o.rec)
			c.acct = o.label
			db.chars[name] = c
			db.worth[name] = o.worth
			-- (its marks travel with its history: WorthRules.lua)
			db.worthNew[name], db.worthFix[name] = o.worthNew, copy(o.worthFix)
			imported = imported + 1
		end
	end
	-- prices
	db.realms = db.realms or {}
	for rk, m in pairs(realms) do
		local r = db.realms[rk] or {scans = {}}
		db.realms[rk] = r
		r.items = m.items
		if m.lastFull and (not r.lastFull or m.lastFull > r.lastFull) then r.lastFull = m.lastFull end
	end
	local noteCount = 0
	for rk, list in pairs(notes) do
		local r = db.realms[rk]
		local mine = type(r.notes) == "table" and r.notes or {}
		for day, e in pairs(list) do
			local have = mine[day]
			if not have or (e.t or 0) > (have.t or 0) then
				if e.x and not (have and have.x == e.x) then noteCount = noteCount + 1 end
				mine[day] = copy(e)
			end
		end
		r.notes = mine
	end
	db.vsell, db.vbuy, db.recipes, db.known = copy(vsell), copy(vbuy), copy(recipes), copy(known)
	-- ledger: this account's own entries + the other accounts' own entries
	local moved = 0
	for rk, r in pairs(db.realms) do
		r.ledger = r.ledger or {}
		for _, kind in ipairs(KINDS) do
			local list = {}
			for _, e in ipairs(r.ledger[kind] or {}) do
				if not e.char or ownedBy(e.char, a.label) or not owner[e.char] then list[#list + 1] = e end
			end
			for _, b in ipairs(ACCTS) do
				if b ~= a and b.db and b.db.realms and b.db.realms[rk] and b.db.realms[rk].ledger then
					for _, e in ipairs(b.db.realms[rk].ledger[kind] or {}) do
						if e.char and ownedBy(e.char, b.label) then list[#list + 1] = copy(e) moved = moved + 1 end
					end
				end
			end
			r.ledger[kind] = byTime(list)
		end
	end
	-- gold history of the other accounts' characters: theirs (this account only saw their gold at each sync)
	for rk, r in pairs(db.realms) do
		for name, o in pairs(owner) do
			if o.label ~= a.label then
				for _, b in ipairs(ACCTS) do
					local br = b.label == o.label and b.db and b.db.realms and b.db.realms[rk]
					if br and type(br.goldHist) == "table" and br.goldHist[name] then
						r.goldHist = r.goldHist or {}
						r.goldHist[name] = copy(br.goldHist[name])
					end
				end
			end
		end
	end
	db.sync = {at = NOW, label = a.label, accounts = labels, restored = next(restored) and copy(restored) or nil}
	-- the addon's net worth and sales rules (its login does the same; with this stamp it has nothing left to do)
	local rep = RULES.WorthSalesClean(db, NOW, true) or {}
	-- anything new? (the time of the sync alone is not)
	if not anyNew then
		local old = a.db
		anyNew = not old or a.itemsChanged or not same(old, db, {sync = true, worthClean = true, realms = true}) or
			not same(old.sync, db.sync, {at = true}) or old.realms == nil
		for rk, r in pairs(db.realms) do
			if not anyNew and not (old.realms[rk] and same(old.realms[rk], r, {items = true})) then anyNew = true end
		end
	end
	local fixed = ""
	if (rep.sales or 0) + (rep.buys or 0) + (rep.points or 0) > 0 then
		fixed = ", " .. (rep.sales or 0) .. " doubled sales and " .. (rep.buys or 0) .. " doubled purchases out, " ..
			(rep.points or 0) .. " net worth points lowered by " .. math.floor((rep.pointsMoney or 0) / 10000) .. "g"
	end
	lines[i] = a.label .. ": " .. imported .. " characters from other accounts, " .. a.newer .. " newer prices, " .. a.days ..
		" day prices added to the price history, " .. moved .. " ledger entries of other accounts" ..
		(noteCount > 0 and (", " .. noteCount .. " notes") or "") .. fixed
	SYNC.db[i] = db
end
SYNC.same = not anyNew
if SYNC.same then
	say("Nothing new since the last sync: every account has the same prices, characters and sales already.")
	return
end
for _, l in ipairs(lines) do say(l) end

-- [[ writing ]] the same form the game writes
-- the items: one table of records or of lists for all accounts, its text made once
local shared, texts = {}, {} -- [table] = true / its text
local packedItems = {} -- [rk] = {[key] = list (or the record when it does not fit)}
for i, a in ipairs(ACCTS) do
	local db = SYNC.db[i]
	for rk, m in pairs(realms) do
		local items = m.items
		if a.packed then
			if not packedItems[rk] then
				packedItems[rk] = {}
				for key, it in pairs(items) do packedItems[rk][key] = SAVEFMT.SavePackItem(key, it) or it end
			end
			items = packedItems[rk]
		end
		shared[items] = true
		db.realms[rk].items = nil
	end
	if a.packed then SAVEFMT.SavePackDB(db) end
	for rk, m in pairs(realms) do db.realms[rk].items = a.packed and packedItems[rk] or m.items end
end
local function quoted(s)
	if not find(s, '[%c"\\]') then return '"' .. s .. '"' end
	return (string.format("%q", s):gsub("\\\n", "\\n"))
end
local keyTexts = {}
local function key(k)
	if type(k) == "number" then return "[" .. string.format("%.14g", k) .. "] = " end
	local t = keyTexts[k]
	if not t then t = "[" .. quoted(k) .. "] = " keyTexts[k] = t end
	return t
end
local value
local function body(v, out)
	-- a list part (1, 2, 3 ...) as values only, as the game writes it; the other keys after it, numbers first
	local n = 0 -- (#v may stop at any border of a table with gaps: count from 1 instead)
	while v[n + 1] ~= nil do n = n + 1 end
	local keys, nums, nk, nn = {}, {}, 0, 0
	for k in pairs(v) do
		if type(k) ~= "number" then nk = nk + 1 keys[nk] = k
		elseif not (k >= 1 and k <= n and k == math.floor(k)) then nn = nn + 1 nums[nn] = k end
	end
	if nk > 1 then table.sort(keys) end
	if nn > 1 then table.sort(nums) end
	out[#out + 1] = "{\n"
	for i = 1, n do
		value(v[i], out)
		out[#out + 1] = ",\n"
	end
	for i = 1, nn + nk do
		local k = i <= nn and nums[i] or keys[i - nn]
		out[#out + 1] = key(k)
		value(v[k], out)
		out[#out + 1] = ",\n"
	end
	out[#out + 1] = "}"
end
function value(v, out)
	local t = type(v)
	if t == "table" then
		if shared[v] then
			if not texts[v] then
				local part = {}
				body(v, part)
				texts[v] = concat(part)
			end
			out[#out + 1] = texts[v]
		else body(v, out) end
	elseif t == "string" then out[#out + 1] = quoted(v)
	elseif t == "number" then
		if v ~= v then out[#out + 1] = "0" -- not a number: written as 0
		elseif v == math.huge then out[#out + 1] = "1e309"
		elseif v == -math.huge then out[#out + 1] = "-1e309"
		elseif v == math.floor(v) and math.abs(v) < 1e15 then out[#out + 1] = string.format("%.0f", v)
		else out[#out + 1] = string.format("%.14g", v) end
	elseif t == "boolean" then out[#out + 1] = tostring(v)
	else error("a value that cannot be saved: " .. t) end
end
for i, db in ipairs(SYNC.db) do
	local out = {"\nXNAHDB = "}
	value(db, out)
	out[#out + 1] = "\n"
	SYNC.out[i] = concat(out)
end
-- is `db`, read back from the text, the data that was to be written? (sync-accounts.js asks before it touches any file)
function SYNC.check(i, db) return same(SYNC.db[i], db, nil, true) end
