-- Merges the XNAH saved data of several WoW accounts (run by tools/sync-accounts.js through fengari; never part of the
-- addon). Each account keeps its own characters, mailbox ledger, settings and tracked list (XNAHDB.watch and the order
-- you dragged it into, watchOrder - left as they are); it gets a copy of:
--   - the characters of the other accounts (XNAHDB.chars[name] with acct = that account's label) and their net worth
--     history, so the Wealth page shows every character;
--   - the ledger entries (sales, purchases, expired, cancelled) of those characters, whole (every field, also the
--     deposit lost on an expired or cancelled one, e.lost), and their gold history (realm goldHist; your own postings,
--     ledger.posts with their deposits, and ledger.dep / depSince stay with each account: only its own mails are matched
--     with them);
--   - prices: per item the newest observation of any account (a scan on one account helps all; the item's Patterns
--     grid, item.pw, is the newest one of any account), vendor prices, recipes and which characters know them;
--   - your notes on the graphs (realm notes): per day the one written (or removed) last on any account.
-- Then the same net worth and sales rules as the addon (XNAH/WorthRules.lua, RULES): sales / purchases saved twice
-- taken out, net worth points that counted auctions already gone lowered (once per character: worthFix, which travels
-- with the character's history, as do worthNew), old auction lists made lots, and worthTotal rebuilt from the
-- characters' own histories (each character counted once, from its own account: nothing is ever added twice).
-- In:  ACCTS = {{label = "wow1", db = XNAHDB table or nil}, ...}, NOW = seconds
--   SAVEFMT = the functions of the addon's XNAH/SaveFormat.lua (sync-accounts.js loads it): files written by XNAH after
--   v0.19.0 keep item records and market shape entries as lists. Every file is read in either form; each account's
--   new file is written in the form its file had (an old one stays old: the game packs it at its next logout).
--   RULES = the functions of the addon's XNAH/WorthRules.lua (sync-accounts.js loads it).
-- Out: SYNC.out[i] = text of the new XNAH.lua of ACCTS[i]; SYNC.report = lines
SYNC = {out = {}, report = {}}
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

-- [[ who owns which character ]] a character without acct (or acct = this label) was written by this account
local owner = {} -- [char] = {label, rec, worth, worthNew, worthFix}
for _, a in ipairs(ACCTS) do
	local db = a.db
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

-- [[ prices: newest per item, per realm ]]
local realms = {} -- [rk] = {items = {[key] = item}, lastFull}
local vsell, vbuy, recipes, known = {}, {}, {}, {}
local function curT(it) return it and it.cur and it.cur.t or 0 end
-- when an item's Patterns grid (item.pw) last counted an observation: its second number (base 36 minutes)
local function pwT(it)
	local t = it and type(it.pw) == "string" and it.pw:match("^[^,;]*,([^,;]*),")
	return t and t ~= "" and tonumber(t, 36) or 0
end
local grids = {} -- [rk] = {[key] = pw}: the newest grid of each item, of any account
-- your notes on the graphs (realm notes = {[day] = {t = written, x = text}}; a removed note is {t} without text): per
-- day the one written last on any account, so a note added on one account shows on all, and one removed stays removed
local notes = {} -- [rk] = {[day] = note}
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
for _, a in ipairs(ACCTS) do
	local db = a.db
	if db then
		for rk, r in pairs(db.realms or {}) do
			local m = realms[rk] or {items = {}}
			realms[rk] = m
			grids[rk] = grids[rk] or {}
			for key, it in pairs(r.items or {}) do
				local have = m.items[key]
				if not have or curT(it) > curT(have) then m.items[key] = it end
				local g = grids[rk][key]
				if it.pw and (not g or pwT(it) > pwT({pw = g})) then grids[rk][key] = it.pw end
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

-- [[ ledger entries of each account's own characters ]]
local KINDS = {"sales", "buys", "expired", "cancelled"}
local function ownedBy(char, label)
	local o = char and owner[char]
	return o and o.label == label
end

-- [[ build each account's new data ]]
local labels = {}
for _, a in ipairs(ACCTS) do labels[#labels + 1] = a.label end
for i, a in ipairs(ACCTS) do
	local db = a.db and copy(a.db) or {v = 1}
	db.chars = db.chars or {}
	db.worth, db.worthNew, db.worthFix = db.worth or {}, db.worthNew or {}, db.worthFix or {}
	-- characters: own ones stay, the others' come in fresh (and ones no longer owned anywhere are dropped)
	local imported = 0
	for name, c in pairs(db.chars) do
		if c.acct and c.acct ~= a.label then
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
	local prices = 0
	for rk, m in pairs(realms) do
		local r = db.realms[rk] or {items = {}, scans = {}}
		db.realms[rk] = r
		r.items = r.items or {}
		for key, it in pairs(m.items) do
			if curT(it) > curT(r.items[key]) then r.items[key] = copy(it) prices = prices + 1 end
		end
		for key, g in pairs(grids[rk] or {}) do
			local it = r.items[key]
			if it and pwT({pw = g}) > pwT(it) then it.pw = g end
		end
		if m.lastFull and (not r.lastFull or m.lastFull > r.lastFull) then r.lastFull = m.lastFull end
	end
	local noteCount = 0
	for rk, list in pairs(notes) do
		local r = db.realms[rk] or {items = {}, scans = {}}
		db.realms[rk] = r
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
			table.sort(list, function(x, y) return (x.t or 0) < (y.t or 0) end)
			r.ledger[kind] = list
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
						r.goldHist[name] = br.goldHist[name]
					end
				end
			end
		end
	end
	db.sync = {at = NOW, label = a.label, accounts = labels}
	-- the addon's net worth and sales rules (its login does the same; with this stamp it has nothing left to do)
	local rep = RULES.WorthSalesClean(db, NOW, true) or {}
	if a.packed then SAVEFMT.SavePackDB(db) end
	local fixed = ""
	if (rep.sales or 0) + (rep.buys or 0) + (rep.points or 0) > 0 then
		fixed = ", " .. (rep.sales or 0) .. " doubled sales and " .. (rep.buys or 0) .. " doubled purchases out, " ..
			(rep.points or 0) .. " net worth points lowered by " .. math.floor((rep.pointsMoney or 0) / 10000) .. "g"
	end
	say(a.label .. ": " .. imported .. " characters from other accounts, " .. prices .. " newer prices, " .. moved ..
		" ledger entries of other accounts" .. (noteCount > 0 and (", " .. noteCount .. " notes") or "") .. fixed)
	SYNC.out[i] = db
end

-- [[ writing ]] the same form the game writes
local function key(k)
	if type(k) == "number" then return "[" .. string.format("%.14g", k) .. "]" end
	return "[" .. string.format("%q", k) .. "]"
end
local function value(v, indent, out)
	local t = type(v)
	if t == "table" then
		-- a list part (1, 2, 3 ...) as values only, as the game writes it; the other keys after it
		local n = 0 -- (#v may stop at any border of a table with gaps: count from 1 instead)
		while v[n + 1] ~= nil do n = n + 1 end
		local keys = {}
		for k in pairs(v) do
			if not (type(k) == "number" and k >= 1 and k <= n and k == math.floor(k)) then keys[#keys + 1] = k end
		end
		table.sort(keys, function(x, y)
			if type(x) ~= type(y) then return type(x) == "number" end
			return x < y
		end)
		out[#out + 1] = "{\n"
		for i = 1, n do
			out[#out + 1] = indent .. "\t"
			value(v[i], indent .. "\t", out)
			out[#out + 1] = ",\n"
		end
		for _, k in ipairs(keys) do
			out[#out + 1] = indent .. "\t" .. key(k) .. " = "
			value(v[k], indent .. "\t", out)
			out[#out + 1] = ",\n"
		end
		out[#out + 1] = indent .. "}"
	elseif t == "string" then out[#out + 1] = string.format("%q", v):gsub("\\\n", "\\n")
	elseif t == "number" then
		if v ~= v then out[#out + 1] = "0" -- not a number: written as 0
		elseif v == math.huge then out[#out + 1] = "1e309"
		elseif v == -math.huge then out[#out + 1] = "-1e309"
		elseif v == math.floor(v) and math.abs(v) < 1e15 then out[#out + 1] = string.format("%.0f", v)
		else out[#out + 1] = string.format("%.14g", v) end
	elseif t == "boolean" then out[#out + 1] = tostring(v)
	else out[#out + 1] = "nil" end
end
for i, db in ipairs(SYNC.out) do
	local out = {"\nXNAHDB = "}
	value(db, "", out)
	out[#out + 1] = "\n"
	SYNC.out[i] = table.concat(out)
end
