-- Net worth and sales rules that the addon AND the PC sync tool (tools/sync-accounts.lua) use: pure Lua, nothing from
-- the rest of XNAH or the game (like SaveFormat.lua), so both apply exactly the same rules.
--
-- [[ your auctions in net worth ]] (after v0.21.0, Xn: "my net worth keeps going up even though i spend money")
--   XNAHDB.chars[character].aucLots = {{k = item key, q = units still up, q0 = units when the list was read, e = when it
--     runs out (the seconds left, else the longest its time band can mean), id = auction ID, s = units of that auction
--     already sold / ended BEFORE the list was read whose mail was not read yet (a mail takes from these first)}}
--   c.auctions = {[key] = units} = the sum of the lots (kept for older versions and the "you own" counts).
--   Only the game's list of your auctions (Inventory.lua) writes the lots. A sale, expired or cancelled mail takes its
--   units off them (Ledger.lua, where the mails are matched with ledger.posts): the lots of the auctions it was matched
--   with by auction ID first, the rest by item key (oldest end first), only when the mail came after the list was read.
--   Net worth counts a lot only until its end: after that it has sold (the gold is in the mail) or come back (the item
--   is in the mail) - either way it is no longer "on the auction house".
--   Data of older versions (c.auctions only, no end per auction): every auction ends at the latest end the list had
--   (c.aucEnds), else when the list was read + 48 h.
--
-- [[ doubled sales ]] a mail read once before the game knew the buyer's name (who = "") and again with it was stored
-- twice (the fingerprint had the name in it). X.LedgerDupes takes the second one out - only sure ones: the same
-- character, item, count and price, mail times at most DUP_SECS apart, one entry without a buyer and the other with
-- one (each entry used once, closest times first). Entries with the same buyer (or both without) are kept: one mail
-- read twice always had the same fingerprint, so those are separate sales (several auctions bought one after another).
-- Also kept: entries marked own = true (Ledger.lua, markOwn: surely two mails).
--
-- [[ net worth history ]] XNAHDB.worth[character] = "day,copper;..." (Inventory.lua). Points written before this
-- version counted auctions that had already sold or run out. X.WorthFixChar lowers them, once per character
-- (XNAHDB.worthFix[character] = {d = day it was checked, cut = "day,copper;..." taken off}), only points before
-- XNAHDB.worthNew[character] (the first day this version wrote a point for it). See X.WorthFixChar for what can be known.
-- XNAHDB.worthTotal[realm] = the sum of the characters' own points (each character's last point on or before the day)
-- plus this account's bank (XNAHDB.worthBank[realm]); rebuilt from them, so every account shows the same line.
local ADDON, X = ...
X = X or {}

local DAY = 86400
local LONGEST = 48 * 3600 -- the longest an auction can run (time band "very long")
local DUP_SECS = 5        -- one mail read twice: the times differ by a second or two
local CARRY = 7           -- a day without a price takes the last one up to this many days before it
local KEEP_DAYS = 365
local SLACK = 600         -- a mail may look up to 10 minutes older than its posting (Ledger.lua)
X.WORTH_CLEAN_V = 1
X.AUC_LONGEST = LONGEST

local function idOf(key)
	return tonumber(key) or tonumber((tostring(key):match("^(%-?%d+)")))
end

-- [[ base 36 points ]] "day,value;..." (the same as Data.lua's X.b36 / X.n36)
local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"
local function b36(n)
	n = math.floor(n + 0.5)
	if n == 0 then return "0" end
	local neg = n < 0
	if neg then n = -n end
	local out = ""
	while n > 0 do
		local r = n % 36
		out = DIGITS:sub(r + 1, r + 1) .. out
		n = (n - r) / 36
	end
	return (neg and "-" or "") .. out
end
local function parse(s)
	local out = {}
	if type(s) ~= "string" then return out end
	for p in s:gmatch("[^;]+") do
		local a, b = p:match("^([^,]*),(.*)$")
		a, b = tonumber(a, 36), tonumber(b, 36)
		if a and b then out[#out + 1] = {a, b} end
	end
	return out
end
local function join(list)
	local parts = {}
	for i, p in ipairs(list) do parts[i] = b36(p[1]) .. "," .. b36(p[2]) end
	return table.concat(parts, ";")
end
X.WorthParse, X.WorthJoin = parse, join

-- [[ your auctions ]] (see the top of this file)
-- the latest end of an old list (no end per auction): its last end, else when it was read + 48 h
function X.AucLatestEnd(c)
	local e = 0
	for _, t in ipairs(type(c.aucEnds) == "table" and c.aucEnds or {}) do
		if type(t) == "number" and t > e then e = t end
	end
	if e > 0 then return e end
	return (c.aucAt or c.at or 0) + LONGEST
end
-- an old list (c.auctions only) as lots
local function oldLots(c)
	local lots, keys = {}, {}
	for k, n in pairs(type(c.auctions) == "table" and c.auctions or {}) do
		if type(n) == "number" and n > 0 then keys[#keys + 1] = k end
	end
	table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
	local e = X.AucLatestEnd(c)
	for _, k in ipairs(keys) do lots[#lots + 1] = {k = k, q = c.auctions[k], q0 = c.auctions[k], e = e} end
	return lots
end
-- the character's lots (an old list read as lots, not stored: the cleanup stores it with its mails taken off)
function X.AucLots(c)
	if type(c) ~= "table" then return {} end
	if type(c.aucLots) == "table" then return c.aucLots end
	return oldLots(c)
end
-- c.auctions again from the lots (lots with nothing left go)
local function sumLots(c)
	local keep, out = {}, {}
	for _, l in ipairs(c.aucLots or {}) do
		if (l.q or 0) > 0 or (l.s or 0) > 0 then keep[#keep + 1] = l end
		if l.k and (l.q or 0) > 0 then out[l.k] = (out[l.k] or 0) + l.q end
	end
	c.aucLots, c.auctions = keep, out
	return out
end
X.AucSum = sumLots
-- {[key] = units} still on the auction house at `now` (ended lots left out)
function X.AucLive(c, now)
	local out = {}
	for _, l in ipairs(X.AucLots(c)) do
		if l.k and (l.q or 0) > 0 and not (l.e and now and l.e <= now) then out[l.k] = (out[l.k] or 0) + l.q end
	end
	return out
end
-- a sale / expired / cancelled mail (time t) of `units` of `key` takes its units off c's lots. byPost = {{id, n}}: the
-- postings (ledger.posts) the mail's units were matched with - those auctions' lots first (their s first: units gone
-- before the list was read; a posting whose auction is not in the list was gone before it was read: nothing to take);
-- the rest by item key (same key first, then the same item; oldest end first), only when the mail came after the list
-- was read. -> units taken off
function X.AucTake(c, t, key, units, byPost)
	if type(c) ~= "table" or type(c.aucLots) ~= "table" or not key or (units or 0) <= 0 then return 0 end
	local lots = c.aucLots
	local taken, handled = 0, 0
	for _, bp in ipairs(byPost or {}) do
		local n = math.min(bp.n or 0, units - handled)
		if n > 0 then
			handled = handled + n
			for _, l in ipairs(lots) do
				if l.id and l.id == bp.id then
					local s = math.min(l.s or 0, n)
					l.s = (l.s or 0) - s
					local q = math.min(l.q or 0, n - s)
					l.q = (l.q or 0) - q
					taken = taken + q
					break
				end
			end
		end
	end
	local rest = units - handled
	if rest > 0 and (t or 0) > (c.aucAt or 0) then
		local id, cands = idOf(key), {}
		for i, l in ipairs(lots) do
			if (l.q or 0) > 0 and (l.k == key or idOf(l.k) == id) then cands[#cands + 1] = {l = l, exact = l.k == key, i = i} end
		end
		table.sort(cands, function(a, b)
			if a.exact ~= b.exact then return a.exact end
			if (a.l.e or 0) ~= (b.l.e or 0) then return (a.l.e or 0) < (b.l.e or 0) end
			return a.i < b.i
		end)
		for _, x in ipairs(cands) do
			if rest <= 0 then break end
			local q = math.min(x.l.q, rest)
			x.l.q, rest, taken = x.l.q - q, rest - q, taken + q
		end
	end
	if taken > 0 or handled > 0 then sumLots(c) end
	return taken
end

-- the ledger entries of character `char` that take auction units: {{t, key, count}, ...} after `after`, oldest first
local function auctionMails(L, char, after)
	local out = {}
	if type(L) ~= "table" then return out end
	for _, kind in ipairs({"sales", "expired", "cancelled"}) do
		for _, e in ipairs(type(L[kind]) == "table" and L[kind] or {}) do
			if type(e) == "table" and e.char == char and e.key and (e.t or 0) > after then
				out[#out + 1] = {t = e.t, key = e.key, count = e.count or 1}
			end
		end
	end
	table.sort(out, function(a, b) return a.t < b.t end)
	return out
end
-- an old list becomes lots, with the mails that came after it was read taken off (once, by the cleanup)
local function convertOld(c, k, L, rep)
	c.aucLots = oldLots(c)
	if #c.aucLots == 0 then
		c.aucLots = {}
		return
	end
	local before = 0
	for _, l in ipairs(c.aucLots) do before = before + l.q end
	for _, m in ipairs(auctionMails(L, k, c.aucAt or 0)) do X.AucTake(c, m.t, m.key, m.count) end
	local after = 0
	for _, l in ipairs(c.aucLots) do after = after + (l.q or 0) end
	sumLots(c)
	if rep then rep.lotUnits = (rep.lotUnits or 0) + before - after end
end

-- [[ prices on a day ]] (for the old net worth points) the day's market value (else lowest price) of the item's day
-- points, up to CARRY days back; else its price now; after the auction house cut. No price: what a vendor pays; else 0.
local dayMaps = setmetatable({}, {__mode = "k"})
local function dayMap(it)
	local m = dayMaps[it]
	if m and m.d == it.d then return m.map end
	local map = {}
	for p in (type(it.d) == "string" and it.d or ""):gmatch("[^;]+") do
		local a, mn, mk = p:match("^([^,]*),([^,]*),([^,]*)")
		local day, v = tonumber(a or "", 36), tonumber(mk or "", 36) or tonumber(mn or "", 36)
		if day and v and v > 0 then map[day] = v end
	end
	dayMaps[it] = {d = it.d, map = map}
	return map
end
function X.WorthUnitOn(db, rk, key, day)
	local r = db.realms and db.realms[rk]
	local it = r and r.items and r.items[tostring(key)]
	local cut = 1 - ((db.settings and tonumber(db.settings.cut)) or 5) / 100
	if type(it) == "table" then
		local map = dayMap(it)
		for k = 0, CARRY do
			local v = map[day - k]
			if v then return v * cut end
		end
		local cur = type(it.cur) == "table" and it.cur
		local v = cur and (cur.mkt or cur.min)
		if v and v > 0 then return v * cut end
	end
	local vs = db.vsell and db.vsell[idOf(key)]
	return (type(vs) == "number" and vs > 0) and vs or 0
end

-- [[ old net worth points ]] once per character (XNAHDB.worthFix[k] nil), only points before XNAHDB.worthNew[k] (the
-- first day this version wrote one; none yet = every point up to today).
-- What can be known: a character's point is only written while it is logged in, and the saved data keeps ONE list of
-- its auctions: the last one read (c.aucAt), unchanged since (older versions never took anything off it). So every
-- point from the day of that read on counted that whole list. Its units that were no longer on the auction house when
-- the point was written were counted twice (sold: the gold too; expired / cancelled: the item back in the mail or
-- bags). The time a point was written is not kept, so the EARLIEST it can have been is used (an auction is only taken
-- out when it is sure it was gone): the day the list was read: the read itself; a later day: the start of the day; the
-- character's last day: its last change (c.at, its points come after every change). Gone by then = its end was
-- reached, or (last day only: every mail it ever read was read by then) a sale / expired / cancelled mail of it came
-- after the list was read and before that time (same matching as the mails do now). Those units are taken off at the
-- item's price of that day (X.WorthUnitOn). Points before the day of the read counted older lists that are not kept:
-- left as they are. -> copper taken off
function X.WorthFixChar(db, k, now, rep)
	db.worthFix = db.worthFix or {}
	if db.worthFix[k] ~= nil then return 0 end
	local today = math.floor(now / DAY)
	local c = db.chars and db.chars[k]
	local s = db.worth and db.worth[k]
	local cuts, total = {}, 0
	if type(c) == "table" and type(s) == "string" and s ~= "" and type(c.aucAt) == "number" then
		local lots = {}
		for _, l in ipairs(X.AucLots(c)) do
			local q0 = l.q0 or l.q or 0
			if l.k and q0 > 0 then lots[#lots + 1] = {k = l.k, q0 = q0, e = l.e or (c.aucAt + LONGEST)} end
		end
		local readDay = math.floor(c.aucAt / DAY)
		local newFrom = (db.worthNew and db.worthNew[k]) or (today + 1)
		local pts = parse(s)
		local lastDay = pts[#pts] and pts[#pts][1]
		local r = db.realms and db.realms[c.realm]
		local mails = auctionMails(r and r.ledger, k, c.aucAt)
		if #lots > 0 then
			for _, p in ipairs(pts) do
				local day = p[1]
				if day >= readDay and day < newFrom and day <= today then
					local T = day == readDay and c.aucAt or day * DAY
					local withMails = false
					if day == lastDay and type(c.at) == "number" and math.floor(c.at / DAY) == day and c.at >= T then
						T, withMails = c.at, true
					end
					local left = {}
					for i, l in ipairs(lots) do left[i] = (l.e <= T) and 0 or l.q0 end
					if withMails then
						for _, m in ipairs(mails) do
							if m.t <= T then
								local want, id = m.count, idOf(m.key)
								for pass = 1, 2 do
									local order = {}
									for i, l in ipairs(lots) do
										if left[i] > 0 and ((pass == 1 and l.k == m.key) or (pass == 2 and l.k ~= m.key and idOf(l.k) == id)) then
											order[#order + 1] = i
										end
									end
									table.sort(order, function(a, b) if lots[a].e ~= lots[b].e then return lots[a].e < lots[b].e end return a < b end)
									for _, i in ipairs(order) do
										if want <= 0 then break end
										local q = math.min(left[i], want)
										left[i], want = left[i] - q, want - q
									end
								end
							end
						end
					end
					local value = 0
					for i, l in ipairs(lots) do
						local gone = l.q0 - left[i]
						if gone > 0 then value = value + gone * X.WorthUnitOn(db, c.realm, l.k, day) end
					end
					value = math.floor(math.min(value, p[2]) + 0.5)
					if value >= 1 then
						p[2] = p[2] - value
						cuts[#cuts + 1] = {day, value}
						total = total + value
						if rep then
							rep.points = (rep.points or 0) + 1
							rep.pointsMoney = (rep.pointsMoney or 0) + value
							rep.changed = rep.changed or {}
							rep.changed[#rep.changed + 1] = {char = k, day = day, before = p[2] + value, after = p[2]}
						end
					end
				end
			end
			if total > 0 then db.worth[k] = join(pts) end
		end
	end
	db.worthFix[k] = {d = today, cut = #cuts > 0 and join(cuts) or nil}
	return total
end

-- [[ total net worth ]] on `day`: every character of realm rk with a net worth history (its last point on or before
-- the day; none yet: not counted) plus this account's bank (XNAHDB.worthBank[rk], the same way). extra = {[character]
-- = copper} points of today not written yet (RecordWorth).
local function series(db, rk)
	local out = {}
	for k, s in pairs(db.worth or {}) do
		local c = db.chars and db.chars[k]
		if type(c) == "table" and c.realm == rk and type(s) == "string" then
			local pts = parse(s)
			if #pts > 0 then out[#out + 1] = pts end
		end
	end
	local bank = db.worthBank and db.worthBank[rk]
	if type(bank) == "string" then
		local pts = parse(bank)
		if #pts > 0 then out[#out + 1] = pts end
	end
	return out
end
local function valueOn(pts, day)
	local v
	for _, p in ipairs(pts) do
		if p[1] <= day then v = p[2] else break end
	end
	return v
end
function X.WorthTotalOn(db, rk, day)
	local sum, any = 0, false
	for _, pts in ipairs(series(db, rk)) do
		local v = valueOn(pts, day)
		if v then sum, any = sum + v, true end
	end
	return any and sum or nil
end
-- worthTotal of every realm with characters, again from the characters' points (a point on every day any of them has one)
function X.WorthTotalRebuild(db, today)
	db.worthTotal = db.worthTotal or {}
	local realms = {}
	for k in pairs(db.worth or {}) do
		local c = db.chars and db.chars[k]
		if type(c) == "table" and c.realm then realms[c.realm] = true end
	end
	for rk in pairs(realms) do
		local all = series(db, rk)
		local daySet, days = {}, {}
		for _, pts in ipairs(all) do
			for _, p in ipairs(pts) do
				if not daySet[p[1]] and p[1] <= today and p[1] > today - KEEP_DAYS then daySet[p[1]] = true days[#days + 1] = p[1] end
			end
		end
		table.sort(days)
		local out = {}
		for _, day in ipairs(days) do
			local sum = 0
			for _, pts in ipairs(all) do sum = sum + (valueOn(pts, day) or 0) end
			out[#out + 1] = {day, sum}
		end
		db.worthTotal[rk] = join(out)
	end
end

-- [[ doubled sales and purchases ]] (see the top of this file) -> entries taken out of L.sales / L.buys
local function blank(w) return w == nil or w == "" end
-- the units a removed sale took from the postings go back - only when no later mail of that character and item came
-- (it could have been matched with those units instead)
local function giveBack(L, e, units, rep)
	if not (type(L.posts) == "table" and e.key and units and units > 0) then return end
	for _, kind in ipairs({"sales", "expired", "cancelled"}) do
		for _, f in ipairs(type(L[kind]) == "table" and L[kind] or {}) do
			if f ~= e and f.char == e.char and (f.t or 0) > (e.t or 0) + DUP_SECS and (f.key == e.key or idOf(f.key) == idOf(e.key)) then
				return
			end
		end
	end
	local cands = {}
	for i, p in ipairs(L.posts) do
		if type(p) == "table" and p.c == e.char and (p.n or 0) < (p.q or 0) and (p.t or 0) <= (e.t or 0) + SLACK
			and (p.k == e.key or idOf(p.k) == idOf(e.key)) then cands[#cands + 1] = {p = p, i = i} end
	end
	-- the reverse of the matching order (Ledger.lua: same key, then oldest first): the units taken last go back first
	table.sort(cands, function(a, b)
		local ea, eb = a.p.k == e.key, b.p.k == e.key
		if ea ~= eb then return not ea end
		if (a.p.t or 0) ~= (b.p.t or 0) then return (a.p.t or 0) > (b.p.t or 0) end
		return a.i > b.i
	end)
	for _, x in ipairs(cands) do
		if units <= 0 then break end
		local back = math.min(units, x.p.q - x.p.n)
		x.p.n, units = x.p.n + back, units - back
		if rep then rep.postUnits = (rep.postUnits or 0) + back end
	end
end
-- the fingerprint (Ledger.lua L.seen) of the read without the buyer goes too: the mail is now known by its buyer
local function dropSeen(L, kinds, e)
	if type(L.seen) ~= "table" then return end
	local mid = "|" .. tostring(e.name) .. "||" .. tostring(e.money or 0) .. "|"
	for fp, t in pairs(L.seen) do
		if type(t) == "number" and math.abs(t - (e.t or 0)) < 1 then
			for _, kind in ipairs(kinds) do
				local head = kind .. mid
				if fp:sub(1, #head) == head then L.seen[fp] = nil break end
			end
		end
	end
end
local function merge(L, kind, keep, drop, rep)
	if keep.key == nil then keep.key = drop.key end
	if kind == "sales" then
		-- time to sell: the first read (the one without the buyer: the name comes later) took the units of the postings,
		-- a second one took others again
		if drop.tts and (drop.ttsN or 0) > 0 then
			if keep.tts and (keep.ttsN or 0) > 0 then giveBack(L, keep, keep.ttsN, rep) end
			keep.tts, keep.ttsN, keep.ttsLate = drop.tts, drop.ttsN, drop.ttsLate
		end
		if keep.pending and not drop.pending then keep.pending, keep.cut, keep.deposit = nil, drop.cut, drop.deposit end
		if keep.cut == nil then keep.cut = drop.cut end
		if keep.deposit == nil then keep.deposit = drop.deposit end
		dropSeen(L, {"sale", "pend"}, drop)
	else
		dropSeen(L, {"buy"}, drop)
	end
end
function X.LedgerDupes(L, rep)
	rep = rep or {}
	local removed = 0
	if type(L) ~= "table" then return 0, rep end
	for _, kind in ipairs({"sales", "buys"}) do
		local list = type(L[kind]) == "table" and L[kind] or {}
		local groups = {}
		for i, e in ipairs(list) do
			if type(e) == "table" and e.name and e.t then
				local g = tostring(e.char) .. "|" .. e.name .. "|" .. tostring(e.count or 1) .. "|" .. tostring(e.money or 0)
				groups[g] = groups[g] or {}
				table.insert(groups[g], i)
			end
		end
		local gone = {}
		local names = {}
		for g in pairs(groups) do names[#names + 1] = g end
		table.sort(names)
		for _, g in ipairs(names) do
			local idx = groups[g]
			if #idx > 1 then
				local pairsList = {}
				for _, a in ipairs(idx) do
					for _, b in ipairs(idx) do
						local ea, eb = list[a], list[b]
						if blank(ea.who) and not blank(eb.who) and not (ea.own or eb.own) then
							local dt = math.abs(ea.t - eb.t)
							if dt <= DUP_SECS then pairsList[#pairsList + 1] = {a = a, b = b, dt = dt} end
						end
					end
				end
				table.sort(pairsList, function(x, y)
					if x.dt ~= y.dt then return x.dt < y.dt end
					if x.a ~= y.a then return x.a < y.a end
					return x.b < y.b
				end)
				local used = {}
				for _, pr in ipairs(pairsList) do
					if not used[pr.a] and not used[pr.b] then
						used[pr.a], used[pr.b] = true, true
						local drop, keep = list[pr.a], list[pr.b]
						merge(L, kind, keep, drop, rep)
						gone[pr.a] = true
						removed = removed + 1
						local field = kind == "sales" and "sales" or "buys"
						rep[field] = (rep[field] or 0) + 1
						rep[field .. "Money"] = (rep[field .. "Money"] or 0) + (drop.money or 0) - (kind == "sales" and (drop.cut or 0) or 0)
						rep.examples = rep.examples or {}
						if #rep.examples < 40 then
							rep.examples[#rep.examples + 1] = {kind = kind, t = keep.t, char = keep.char, name = keep.name, count = keep.count,
								money = keep.money, who = keep.who}
						end
					end
				end
			end
		end
		if next(gone) then
			local keep = {}
			for i, e in ipairs(list) do if not gone[i] then keep[#keep + 1] = e end end
			L[kind] = keep
		end
	end
	return removed, rep
end

-- [[ the cleanup ]] at a login (X.InitDB) when its stamp changed (the first time, after Sync accounts, after Load data)
-- and in the sync tool: doubled mails out, old net worth points lowered, old auction lists made lots (their later mails
-- taken off), the totals rebuilt. Running it again changes nothing (each part is done once or is the same again).
function X.WorthCleanStamp(db)
	local sync = type(db.sync) == "table" and db.sync.at or 0
	local load = type(db.backupLoad) == "table" and db.backupLoad.t or 0
	return X.WORTH_CLEAN_V .. ":" .. tostring(sync) .. ":" .. tostring(load)
end
function X.WorthSalesClean(db, now, force)
	local stamp = X.WorthCleanStamp(db)
	if not force and db.worthClean == stamp then return nil, false end
	local rep = {}
	for _, r in pairs(db.realms or {}) do
		if type(r) == "table" and type(r.ledger) == "table" then X.LedgerDupes(r.ledger, rep) end
	end
	local keys = {}
	for k in pairs(db.worth or {}) do keys[#keys + 1] = k end
	table.sort(keys)
	for _, k in ipairs(keys) do X.WorthFixChar(db, k, now, rep) end
	for k, c in pairs(db.chars or {}) do
		if type(c) == "table" and type(c.aucLots) ~= "table" then
			local r = db.realms and db.realms[c.realm]
			convertOld(c, k, r and r.ledger, rep)
		end
	end
	X.WorthTotalRebuild(db, math.floor(now / DAY))
	db.worthClean = stamp
	return rep, true
end
