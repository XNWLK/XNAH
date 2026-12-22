-- Reading the auction house.
--   Full scan: C_AuctionHouse.ReplicateItems() hands over every auction at once (the server allows it about every
--     15 minutes). Read in slices so the game never stalls, then one market value per item, and every known item
--     that was not seen counts as sold out.
--   While you use the auction house normally, every list it shows is recorded too: browse results (lowest price and
--     quantity), and the full list of one item when you open it (lowest price and market value).
--   Watch list scan: searches each watched item (and crafting reagents) one by one - not limited to every 15 minutes.
local ADDON, X = ...

X.FULL_COOLDOWN = 15 * 60
X.scan = {state = "idle"} -- idle / waiting / reading / loading / saving / items
-- rows a frame: the stand-in (no millisecond clock) exactly READ_SLICE / SAVE_SLICE; the game by the clock (X.InFrame,
-- about X.FRAME_MS a frame): {piece, at least, at most}
local READ_SLICE, SAVE_SLICE = 800, 400
local READ_CLOCK = {100, 200, 6000}  -- auctions read
local SAVE_CLOCK = {25, 50, 2000}    -- items saved (a market value, the history points)
local GONE_CLOCK = {50, 100, 4000}   -- items marked sold out
local PACK_CLOCK = {50, 100, 5000}   -- items packed

-- price of one when a buyout is for the whole auction (all `count` of it).
-- NOT for the game's item search results (one row per auction, ITEM_SEARCH_RESULTS_UPDATED): their buyoutAmount is
-- already the price of ONE, even for a stack of 40 (the game's own list shows it as it is, and its Buyout button
-- sends it unchanged). Dividing those by the quantity makes a 40-stack look 40 times too cheap.
function X.UnitPrice(buyout, count)
	if not buyout or buyout <= 0 then return nil end
	return buyout / math.max(1, count or 1)
end
-- the full scan: whether its buyout is for the whole stack ("stack", the default) or for one ("unit") is not in
-- Blizzard's documents. XNAH finds out by itself: a search of a stackable item gives a sure price of one
-- (X.CheckUnits below), compared with the last full scan read both ways; several items must agree.
function X.FullUnitPrice(buyout, count)
	if not buyout or buyout <= 0 then return nil end
	if X.Realm().unitMode == "unit" then return buyout end
	return buyout / math.max(1, count or 1)
end
-- One item proves little (its price can move between the scan and the search, and a wrong switch makes the prices of
-- stacks 20 times too high or too low): every clear answer is noted, one per item, and XNAH switches only when at least
-- UNIT_SURE different items say the same and none of the last UNIT_LAST answers (at most 7 days old) says otherwise.
-- realm.unitVotes = {{k = item key, m = "stack" / "unit", t = when}, ...}, the newest last.
local UNIT_SURE, UNIT_LAST, UNIT_DAYS = 3, 5, 7
local function unitVote(r, key, mode)
	local votes = {}
	for _, v in ipairs(type(r.unitVotes) == "table" and r.unitVotes or {}) do
		if v.k ~= key and X.Now() - (v.t or 0) <= UNIT_DAYS * 86400 then votes[#votes + 1] = v end
	end
	votes[#votes + 1] = {k = key, m = mode, t = X.Now()}
	while #votes > UNIT_LAST do table.remove(votes, 1) end
	r.unitVotes = votes
	for _, v in ipairs(votes) do if v.m ~= mode then return false end end
	return #votes >= UNIT_SURE, votes
end
function X.CheckUnits(key, sureMin)
	local c = X.unitCheck
	if not c or not sureMin or sureMin <= 0 or X.Now() - c.t > 2 * 3600 then return end
	local e = c.keys[key]
	if not e or not e.a or not e.b then return end
	local la, lb = math.abs(math.log(e.a / sureMin)), math.abs(math.log(e.b / sureMin))
	-- clear answers only: one reading within 30% of the sure price, the other off by more than half
	local mode
	if la < 0.26 and lb > 0.4 then mode = "stack" elseif lb < 0.26 and la > 0.4 then mode = "unit" end
	if not mode then return end
	local r = X.Realm()
	r.unitCheck = {t = X.Now(), key = key, sure = sureMin, stack = e.a, unit = e.b, mode = mode}
	c.keys[key] = nil
	local sure, votes = unitVote(r, key, mode)
	if mode == (r.unitMode or "stack") then
		r.unitMode = mode
		if not c.told then
			c.told = true
			X.Print("price check passed: full scan prices of stacks are right (checked with " .. X.ItemName(key) .. ")")
		end
	elseif sure then
		r.unitMode = mode
		local names = {}
		for i = math.max(1, #votes - UNIT_SURE + 1), #votes do names[#names + 1] = (X.ItemName(votes[i].k)) end
		X.Print("|cffffd100price check:|r the full scan gives the price of " ..
			(mode == "unit" and "ONE item, not of the whole stack" or "the whole STACK, not of one item") .. " (checked with " ..
			table.concat(names, ", ") .. "). XNAH reads it that way from now on - run a new full scan, it puts the prices of stacks right.")
	else
		X.Debug("price check: " .. X.ItemName(key) .. " says the full scan's price is for " ..
			(mode == "unit" and "one item" or "the whole stack") .. " - not enough items agree yet, nothing changed")
	end
	X.Fire("XNAH_SCAN")
end

-- the game's item key -> XNAH's key: "id:family" for a Wrath / Protection bonus, else "id" (X.KeyOfItemKey, Data.lua)
local function keyOf(itemKey) return X.KeyOfItemKey(itemKey) end
-- has the game's item key a random bonus (any family, also one filed under the plain record)?
local function hasBonus(itemKey)
	local s = type(itemKey) == "table" and tonumber(X.Plain(itemKey.itemSuffix))
	return s ~= nil and s ~= 0
end
-- the name in an item link ("[Tearfall Bracers of Shadow Wrath]")
local function linkName(link)
	local name = type(link) == "string" and link:match("|h%[(.-)%]|h")
	if name == "" then name = nil end
	return name
end
-- the key of one row of an item search (ITEM_SEARCH_RESULTS_UPDATED of the game's item key `itemKey`).
-- A search of ONE Wrath / Protection bonus (the item key has its family as itemSuffix, e.g. 14340 "of Shadow Wrath":
-- the game sends it when such an item is opened in its list) gets only listings of that bonus: all go under that key
-- ("13409:14340"). Else each row by its own item key / link (X.KeyOfListing: Wrath / Protection rows of a search of
-- the plain item under their own key, every other bonus under the plain item).
-- On Forever the item link does NOT carry the bonus number (see X.KeyFromLink, Data.lua).
function X.KeyOfSearchRow(r, itemKey)
	local main = keyOf(itemKey)
	if main and main:find(":", 1, true) then return main end
	return X.KeyOfListing(r and r.itemLink, r and r.itemKey) or main
end

-- [[ names of random-bonus records ]] a browse or search row of a random bonus gets its name ("Tearfall Bracers of
-- Shadow Wrath") from C_AuctionHouse.GetItemKeyInfo, which gives nothing while the game has not loaded the item; the
-- game sends ITEM_KEY_ITEM_INFO_RECEIVED (item ID) once it has, and the name is filled in then (this session only).
-- Before this, ~600 "id:suffix" records stayed without a name (Xn's data, 2026-12-03).
local keyNameWanted = {} -- [item ID] = {[key] = the game's item key (a copy), asked again with it}
local function keyName(key, info, itemKey)
	if not (type(key) == "string" and key:find(":", 1, true)) then return end -- (only records of one bonus)
	local it = X.Items()[key]
	if not it then return end
	local name = type(info) == "table" and X.Plain(info.itemName) or nil
	if type(name) ~= "string" or name == "" then
		local id = X.KeyID(key)
		if id and key:find(":", 1, true) and type(itemKey) == "table" then
			keyNameWanted[id] = keyNameWanted[id] or {}
			keyNameWanted[id][key] = {itemID = X.Plain(itemKey.itemID), itemLevel = X.Plain(itemKey.itemLevel) or 0,
				itemSuffix = X.Plain(itemKey.itemSuffix) or 0, battlePetSpeciesID = X.Plain(itemKey.battlePetSpeciesID) or 0}
		end
		return
	end
	-- a game in another language learns the ending of this bonus (the item key says which one it is)
	local family = key:match(":(%d+)$")
	if family then X.LearnBonusEnding(X.KeyID(key), family, name) end
	-- a name that only lacks the bonus (the plain item name, X.ItemName's stand-in) is replaced by the full one
	if not it.n or it.n == "" or (it.n ~= name and name:sub(1, #it.n) == it.n) then
		it.n = name
		return true
	end
end
X.KeyNameFromInfo = keyName -- (tests)
X.On("ITEM_KEY_ITEM_INFO_RECEIVED", function(id)
	local keys = id and keyNameWanted[id]
	if not keys then return end
	keyNameWanted[id] = nil
	local changed = false
	for key, itemKey in pairs(keys) do
		if keyName(key, X.Try(C_AuctionHouse.GetItemKeyInfo, itemKey), itemKey) then changed = true end
	end
	if changed then X.Debounce("names", 2, function() X.Fire("XNAH_PRICES", "names") end) end
end)

-- [[ the auction house window ]]
X.On("AUCTION_HOUSE_SHOW", function()
	X.ahOpen = true
	if X.CheckRealm then X.CheckRealm() else X.realmKey = X.RealmKey() end
	X.Fire("XNAH_AH", true)
	if X.S().scanOnOpen and X.FullScanReady() then X.After(1, function() if X.ahOpen then X.FullScan() end end) end
end)
X.On("AUCTION_HOUSE_CLOSED", function()
	X.ahOpen = false
	local st = X.scan.state
	if st == "waiting" or st == "reading" or st == "loading" or st == "items" then
		X.ScanStop("the auction house was closed")
	end
	X.Fire("XNAH_AH", false)
end)

-- how long to wait for the next full scan (seconds, 0 = now). realm.scanNext = when the next one may be tried: 15 minutes
-- after the server answered one (saved or not), 5 minutes after it said nothing. realm.lastFull = when the last full
-- scan was finished AND saved (a refused scan or one closed halfway leaves it alone). Data saved by v0.23.2 and older has
-- no scanNext: the wait comes from lastFull there.
function X.FullScanLeft()
	local r = X.Realm()
	local at = r.scanNext or (r.lastFull and r.lastFull + X.FULL_COOLDOWN)
	if not at then return 0 end
	return math.min(X.FULL_COOLDOWN, math.max(0, at - X.Now()))
end
function X.FullScanReady()
	return X.FullScanLeft() == 0 and X.scan.state == "idle"
end

local function setState(state, text)
	X.scan.state = state
	X.scan.text = text
	X.Fire("XNAH_SCAN")
end
-- a scan ends without its result: said in chat, with what became of the prices
function X.ScanStop(why)
	local s = X.scan
	local kind, state = s.kind, s.state
	s.token = {}
	s.rows = nil
	if why == "stopped" then why = "you pressed Stop" end
	setState("idle", why and ("Stopped: " .. why) or nil)
	if not why then return end
	if kind ~= "full" or state == "idle" then X.Print("scan stopped: " .. why) return end
	local left = X.FullScanLeft()
	X.Print("full scan stopped: " .. why .. ". " .. (state == "saving" and "Only a part of its prices was saved."
		or "Nothing of it was saved, your prices stay as they were.") ..
		(left > 0 and (" The next one can be tried in " .. X.Clock(left) .. ".") or ""))
end

-- [[ full scan ]]
function X.FullScan(force)
	if not X.ahOpen then X.Print("open the auction house first") return false end
	if X.scan.state ~= "idle" then X.Print("a scan is already running") return false end
	local left = X.FullScanLeft()
	if left > 0 and not force then
		X.Print("the server allows a full scan again in " .. X.Clock(left) .. " (searching your tracked items works any time)")
		return false
	end
	local token = {}
	X.scan = {state = "waiting", token = token, kind = "full", started = X.Now(), startedAt = GetTime()}
	setState("waiting", "Asking the server for every auction ...")
	C_AuctionHouse.ReplicateItems()
	-- the answer usually comes within seconds; nothing after 90 s = the server said no (too soon)
	X.After(90, function()
		if X.scan.token == token and X.scan.state == "waiting" and not X.scan.odd then
			X.Realm().scanNext = X.Now() + 5 * 60 -- try again in 5 minutes
			X.ScanStop("no answer from the server (a full scan was probably made too recently)")
		end
	end)
	return true
end

-- reads auction i of the full scan into the rows table; returns false if the item's details are not loaded yet
-- (force: take it anyway, under its plain item ID - better than counting the item as sold out)
local function readRow(i, rows, seen, force)
	local name, _, count, quality, _, _, _, _, _, buyout, _, _, _, owner, ownerFull, _, itemID, hasAll =
		C_AuctionHouse.GetReplicateItemInfo(i)
	if not itemID then return true end
	if name == "" then name = nil end
	-- the link holds the random bonus ("of the Bear") and the name; asked for even when the item is not loaded
	local link = X.Try(C_AuctionHouse.GetReplicateItemLink, i)
	if type(link) ~= "string" then link = nil end
	local bare = link == nil
	if not name and link then name = link:match("|h%[(.-)%]|h") end
	-- the link's colour is the item's real quality (the row's own quality can be wrong while the item is not loaded)
	quality = X.QualityFromLink(link) or (hasAll ~= false and quality) or nil
	if name == "" then name = nil end
	if (hasAll == false or not name) and not force and not (link and name) then return false end
	-- the key: "id:family" for a Wrath / Protection bonus, else the plain item (every other bonus goes there too, and
	-- that record keeps the item's base name, not the name of the bonus read first)
	local key, bonus = X.KeyFromLink(link)
	key = key or tostring(itemID)
	if bonus then name = X.RecordName(key, name, true) end
	if bare then X.scan.noLink = (X.scan.noLink or 0) + 1 end -- (taken without its link: a bonus cannot be told)
	local r = rows[key]
	if not r then
		r = {list = {}, name = name, q = quality, owners = {}, bidOnly = 0}
		rows[key] = r
		seen[#seen + 1] = key
	elseif name and not r.name then
		r.name, r.q = name, quality
	end
	if buyout and buyout > 0 then
		local a, b = buyout / math.max(1, count or 1), buyout -- the two readings, for the price check
		if not r.ma or a < r.ma then r.ma = a end
		if not r.mb or b < r.mb then r.mb = b end
		if (count or 1) > 1 then r.stacks = true end
	end
	local unit = X.FullUnitPrice(buyout, count)
	if unit then
		-- {price of one, count, time left band} (the band is for the sales speed estimate)
		r.list[#r.list + 1] = {unit, count or 1, X.Try(C_AuctionHouse.GetReplicateItemTimeLeft, i)}
	else
		r.bidOnly = r.bidOnly + (count or 1)
	end
	local who = ownerFull or owner
	-- units per seller (the game gives no names in the full scan on Forever; kept in case it ever does)
	if who and who ~= "" then r.owners[who] = (r.owners[who] or 0) + (count or 1) end
	return true
end

-- [[ an answer that cannot be the whole auction house ]] no auctions at all, or under a third of the middle of the last
-- full scans (the last 5, at most 14 days old, when those had 1,000 or more: a tiny auction house may change as it
-- likes). Taking it would mark nearly everything sold out. So XNAH waits 10 s for the rest, and then saves nothing and
-- says so. When three such answers in a row agree with each other, the auction house really is that small now:
-- the third is taken (realm.scanOdd = {n = auctions of the last such answer, c = how many in a row}).
local ODD_PART, ODD_FROM, ODD_WAIT, ODD_TIMES = 1 / 3, 1000, 10, 3
-- -> nil (fine), or "none" / "few", and the usual number
local function oddAnswer(n)
	if n <= 0 then return "none" end
	local r = X.Realm()
	local had = {}
	for i = #(r.scans or {}), 1, -1 do
		local sc = r.scans[i]
		if sc.kind == "full" and (sc.auctions or 0) > 0 then
			if X.Now() - (sc.t or 0) > 14 * 86400 then break end
			had[#had + 1] = sc.auctions
			if #had == 5 then break end
		end
	end
	local usual = X.Median(had)
	if not usual or usual < ODD_FROM or n >= usual * ODD_PART then return nil end
	if n >= had[1] * ODD_PART then return nil end -- (about what the newest scan had: a smaller auction house believed already)
	return "few", usual
end
local readAnswer
local function oddStop(n, why, usual)
	local r = X.Realm()
	if why == "none" then
		X.ScanStop("the server's answer had no auctions in it")
		return
	end
	local o = type(r.scanOdd) == "table" and r.scanOdd or nil
	local count = (o and o.n and n >= o.n / 2 and n <= o.n * 2) and (o.c or 0) + 1 or 1
	if count >= ODD_TIMES then readAnswer(n) return end
	r.scanOdd = {n = n, c = count}
	X.ScanStop("the server sent only " .. X.Num(n) .. " auctions (usually about " .. X.Num(usual) ..
		"), that is not the whole auction house")
end
X.On("REPLICATE_ITEM_LIST_UPDATE", function()
	local s = X.scan
	if s.state ~= "waiting" then return end
	local n = C_AuctionHouse.GetNumReplicateItems() or 0
	X.Realm().scanNext = X.Now() + X.FULL_COOLDOWN -- the server gave one: the next in 15 minutes, saved or not
	if not oddAnswer(n) then readAnswer(n) return end
	if s.odd then return end -- (waiting for the rest already)
	s.odd = true
	local token = s.token
	X.After(ODD_WAIT, function()
		if X.scan.token ~= token or X.scan.state ~= "waiting" then return end
		local now = C_AuctionHouse.GetNumReplicateItems() or 0
		local why, usual = oddAnswer(now)
		if why then oddStop(now, why, usual) else readAnswer(now) end
	end)
end)
-- the auctions of the answer, read in slices
readAnswer = function(n)
	local s = X.scan
	local token = s.token
	s.total, s.done, s.rows, s.seen, s.missing, s.asked, s.noLink = n, 0, {}, {}, {}, {}, 0
	setState("reading", "Reading " .. X.Num(n) .. " auctions ...")
	local i = 0
	-- the list is read from 0 to n: retail counts from 0, and an empty row at either end is skipped (Forever unverified)
	local function readSome(count)
		local stop = math.min(n + 1, i + count)
		while i < stop do
			if not readRow(i, s.rows, s.seen) then
				s.missing[#s.missing + 1] = i
				local _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, itemID = C_AuctionHouse.GetReplicateItemInfo(i)
				if itemID and not s.asked[itemID] and C_Item.RequestLoadItemDataByID then
					s.asked[itemID] = true
					X.Try(C_Item.RequestLoadItemDataByID, itemID)
				end
			end
			i = i + 1
		end
		return i > n
	end
	X.Job("read", function()
		if X.scan.token ~= token then return true end
		local done = X.InFrame(readSome, READ_SLICE, READ_CLOCK[1], READ_CLOCK[2], READ_CLOCK[3])
		s.done = math.min(i, n)
		X.scan.text = "Reading auctions: " .. X.Num(math.min(i, n)) .. " / " .. X.Num(n)
		X.Fire("XNAH_SCAN")
		return done
	end, function()
		if X.scan.token ~= token then return end
		X.ScanLoadMissing(token, 1)
	end)
end

-- auctions of items the game had not loaded yet: asked for, read again after a moment (up to 4 tries)
function X.ScanLoadMissing(token, try)
	local s = X.scan
	if #s.missing == 0 or try > 4 then
		if #s.missing > 0 then X.Debug(#s.missing .. " auctions read without their item details (never loaded)") end
		s.skipped = #s.missing
		local k = 0
		local function forceSome(count)
			local stop = math.min(#s.missing, k + count)
			while k < stop do k = k + 1 readRow(s.missing[k], s.rows, s.seen, true) end
			return k >= #s.missing
		end
		X.Job("forced", function()
			if X.scan.token ~= token then return true end
			return X.InFrame(forceSome, SAVE_SLICE, READ_CLOCK[1], READ_CLOCK[2], READ_CLOCK[3])
		end, function()
			if X.scan.token == token then X.ScanSave(token) end
		end)
		return
	end
	setState("loading", "Loading details of " .. X.Num(#s.missing) .. " auctions ...")
	X.After(try == 1 and 1 or 2, function()
		if X.scan.token ~= token then return end
		local still, k = {}, 0
		local function retrySome(count)
			local stop = math.min(#s.missing, k + count)
			while k < stop do
				k = k + 1
				local i = s.missing[k]
				if not readRow(i, s.rows, s.seen) then still[#still + 1] = i end
			end
			return k >= #s.missing
		end
		X.Job("retry", function()
			if X.scan.token ~= token then return true end
			return X.InFrame(retrySome, SAVE_SLICE, READ_CLOCK[1], READ_CLOCK[2], READ_CLOCK[3])
		end, function()
			if X.scan.token ~= token then return end
			s.missing = still
			X.ScanLoadMissing(token, try + 1)
		end)
	end)
end

-- one market value per item, then the sold-out ones
function X.ScanSave(token)
	local s = X.scan
	local t = s.started or X.Now()
	setState("saving", "Saving prices of " .. X.Num(#s.seen) .. " items ...")
	local k, seenSet = 0, {}
	local gone, g = nil, 0
	-- the whole auction house: what it is worth (each item's market value x how many of it have a buyout - never the
	-- buyouts themselves: a few listings at absurd prices made that hundreds of millions of gold), items listed, different
	-- sellers (names, when given)
	local value, units, everyone, nSellers = 0.0, 0, {}, 0
	local saved = false -- every item saved and every missing one marked
	local function saveSome(count)
			local stop = math.min(#s.seen, k + count)
			while k < stop do
				k = k + 1
				local key = s.seen[k]
				local r = s.rows[key]
				seenSet[key] = true
				local min, mkt, qty, auc = X.MarketValue(r.list)
				local it = X.Record(key, t, min, mkt, (qty or 0) + r.bidOnly, auc or 0, r.name, r.q)
				if mkt and qty then value = value + mkt * 1.0 * qty end
				units = units + (qty or 0) + r.bidOnly
				-- sellers (r.owners = units per seller name; on Forever the full scan gives no names, so this stays empty)
				local sellers, top, topName = 0, 0, nil
				for who, u in pairs(r.owners) do
					sellers = sellers + 1
					if u > top then top, topName = u, who end
					if not everyone[who] then everyone[who] = true nSellers = nSellers + 1 end
				end
				it.cur.sellers = sellers > 0 and sellers or nil
				local all = (qty or 0) + r.bidOnly
				if sellers > 0 and all > 0 then X.RecordSellers(key, t, sellers, top / all, topName) end
			end
			return k >= #s.seen
	end
	local function goneSome(count)
		local stop = math.min(#gone, g + count)
		while g < stop do
			g = g + 1
			X.RecordGone(gone[g], t)
		end
		return g >= #gone
	end
	X.Job("save", function()
		if X.scan.token ~= token then return true end
		if not gone then
			if X.InFrame(saveSome, SAVE_SLICE, SAVE_CLOCK[1], SAVE_CLOCK[2], SAVE_CLOCK[3]) then
				gone = {}
				for key in pairs(X.Items()) do if not seenSet[key] then gone[#gone + 1] = key end end
			end
			return false
		end
		saved = X.InFrame(goneSome, SAVE_SLICE, GONE_CLOCK[1], GONE_CLOCK[2], GONE_CLOCK[3])
		return saved
	end, function()
		if X.scan.token ~= token then return end
		if not saved then X.ScanStop("something went wrong while saving it") return end
		-- for the price check: both readings of every item sold in stacks
		local check = {t = t, keys = {}}
		for key, row in pairs(s.rows) do
			if row.stacks then check.keys[key] = {a = row.ma, b = row.mb} end
		end
		X.unitCheck = check
		-- other parts (sales speed, market shape) look at every listing of this scan:
		-- rows[key] = {list = {{price of one, count, time left band}, ...}, bidOnly, name, q}; seen = keys in order
		X.Fire("XNAH_FULLSCAN", s.rows, t, s.seen)
		X.After(5, function() X.PackScanRows(s.rows, s.seen) end)
		X.FillNames()
		local r = X.Realm()
		table.insert(r.scans, {t = t, kind = "full", items = #s.seen, auctions = s.total, secs = X.Round(GetTime() - (s.startedAt or GetTime())),
			skipped = s.skipped, noLink = s.noLink or 0, value = X.Round(value), units = units,
			sellers = nSellers > 0 and nSellers or nil})
		while #r.scans > X.MAX_SCANS do table.remove(r.scans, 1) end
		r.lastFull = X.Now()
		r.scanOdd = nil
		X.Debug("full scan: " .. X.Num(s.noLink or 0) .. " of " .. X.Num(s.total) .. " auctions came without an item link (their random bonus is not known)")
		local msg = "full scan done: " .. X.Num(s.total) .. " auctions, " .. X.Num(#s.seen) .. " items"
		X.scan = {state = "idle", text = "Last full scan: " .. X.Num(s.total) .. " auctions, " .. X.Num(#s.seen) .. " items"}
		X.Print(msg)
		X.Fire("XNAH_SCAN")
		X.Fire("XNAH_PRICES")
	end)
end

-- [[ recording what the auction house shows while you use it ]]
-- a lowest price without a full list: the market value from the last full list is kept
function X.Observe(key, t, min, qty, name, quality)
	local it = X.Items()[key]
	local prev = it and it.cur
	if prev and prev.t and prev.t > t then return end
	-- the earlier market value goes into the history point too (a later point in the same minute replaces the earlier one)
	X.Record(key, t, min, prev and prev.mkt, qty, prev and prev.auc, name, quality)
	it = X.Items()[key]
	if prev and prev.mkt then
		it.cur.mkt = prev.mkt
		it.cur.mktT = prev.mktT or prev.t
	end
	it.cur.sellers = prev and prev.sellers
end


-- [[ one answer of the game's list, put together ]] gear with a random bonus has one row per bonus (and per item level),
-- and all bonuses but Wrath / Protection share the item's plain record. So the rows of one search are added up per
-- record first: the lowest price of them all, the units of all; each row counts once, also when the game hands it over
-- again or sends the list in parts (more rows as you scroll: the record then grows with them).
-- answer = {rows = {[the row's item key as text] = units}, recs = {[record key] = {min, qty, itemKey, bonus}}}
local answer
-- one row into the answer -> its record key when that changed something (or is new)
local function browseAdd(a, r)
	local key = keyOf(r.itemKey)
	local min = X.Plain(r.minPrice)
	if not (key and type(min) == "number" and min > 0) then return nil end
	local qty = tonumber(X.Plain(r.totalQuantity)) or 0
	local k = r.itemKey
	local id = tostring(X.Plain(k.itemID)) .. ":" .. tostring(X.Plain(k.itemSuffix) or 0) .. ":" .. tostring(X.Plain(k.itemLevel) or 0)
		.. ":" .. tostring(X.Plain(k.battlePetSpeciesID) or 0)
	local rec = a.recs[key]
	if not rec then
		rec = {min = min, qty = 0, itemKey = k, bonus = hasBonus(k)}
		a.recs[key] = rec
	end
	if min < rec.min then rec.min = min end
	rec.qty = rec.qty + qty - (a.rows[id] or 0)
	a.rows[id] = qty
	return key
end
-- one record of the answer saved. Not again when the item was recorded this minute at the same lowest price and quantity:
-- the game hands the list over again (more rows added as you scroll, a refresh), and each extra record of the same
-- listing counted once more in the day's averages (the day point's n).
local function browseSave(a, key, t, few)
	local rec = a.recs[key]
	local it = X.Items()[key]
	local cur = it and it.cur
	if cur and cur.t and math.floor(cur.t / 60) == math.floor(t / 60) and cur.min == rec.min
		and cur.qty == rec.qty and it.n and it.n ~= "" then return end
	local info = X.Try(C_AuctionHouse.GetItemKeyInfo, rec.itemKey)
	local name = info and X.Plain(info.itemName)
	if name == "" then name = nil end
	-- (a bonus filed under the plain item: that record gets the base name, not this bonus's)
	name = X.RecordName(key, name, rec.bonus)
	X.Observe(key, t, rec.min, rec.qty, name, info and info.quality)
	few[key] = true -- (only these items have new prices: X.PricesFew, Market.lua)
	keyName(key, info, rec.itemKey) -- (a Wrath / Protection record: its name later when there is none yet; the ending learned)
end
local BROWSE_SLICE, BROWSE_CLOCK = 100, {20, 40, 2000} -- rows a frame (see READ_SLICE)
-- added = the rows AUCTION_HOUSE_BROWSE_RESULTS_ADDED brings (only those; GetBrowseResults gives every row so far)
local function onBrowse(added)
	if X.scan.state ~= "idle" and X.scan.state ~= "items" then answer = nil return end
	if not answer then added = nil end -- (its first part was not seen: the whole list)
	local results = type(added) == "table" and added or X.Try(C_AuctionHouse.GetBrowseResults)
	if type(results) ~= "table" then return end
	-- (the whole list again: a new answer; added rows belong to the one before)
	if type(added) ~= "table" then answer = {rows = {}, recs = {}} end
	local a = answer
	local t, i, few = X.Now(), 0, {}
	local keys, has, j = {}, {}, 0
	-- first every row is added up, then each record touched is saved once
	local function some(count)
		local stop = math.min(#results, i + count)
		while i < stop do
			i = i + 1
			local key = type(results[i]) == "table" and browseAdd(a, results[i])
			if key and not has[key] then has[key] = true keys[#keys + 1] = key end
		end
		if i < #results then return false end
		stop = math.min(#keys, j + count)
		while j < stop do
			j = j + 1
			browseSave(a, keys[j], t, few)
		end
		return j >= #keys
	end
	local function finish() X.PricesFew("browse", 0.5, few) end
	-- a long list: the rest a little per frame
	if X.InFrame(some, BROWSE_SLICE, BROWSE_CLOCK[1], BROWSE_CLOCK[2], BROWSE_CLOCK[3]) then finish() return end
	X.Job("browse", function() return X.InFrame(some, BROWSE_SLICE, BROWSE_CLOCK[1], BROWSE_CLOCK[2], BROWSE_CLOCK[3]) end, finish)
end
X.On("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", function() onBrowse(nil) end)
X.On("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", function(added) onBrowse(added) end)
X.On("AUCTION_HOUSE_CLOSED", function() answer = nil end)

-- the full list of one item: both kinds of list give the price of ONE directly (stackable "commodity" items as
-- unitPrice, other items one row per auction with buyoutAmount = the price of one of that auction)
-- the watch list scan goes on once the item it waits for has answered
local function answered(keys)
	local s = X.scan
	if s.state == "items" and s.waitFor and keys[s.waitFor] then X.ScanItemsNext() end
end
local function recordList(key, list, name, quality)
	if #list == 0 then return end
	local min, mkt, qty, auc = X.MarketValue(list)
	local it = X.Record(key, X.Now(), min, mkt, qty, auc, name, quality)
	X.PricesFew("search", 0.3, {[key] = true})
	return it
end
-- [[ the rows of one search, read once ]] four parts of XNAH look at every row of the same search answer (prices here,
-- Buy.lua, Sellers.lua, Shape.lua), and the game makes a new table for each row at each call. So the rows (and each
-- row's key, X.KeyOfSearchRow) are read once per event and handed to all: rows[i] = the row or false, keys[i] = its key
-- or false. The readers never change them. Forgotten as each new event starts (these two handlers come first).
local searchRows -- {kind, what, n, rows, keys}
X.On("ITEM_SEARCH_RESULTS_UPDATED", function() searchRows = nil end)
X.On("COMMODITY_SEARCH_RESULTS_UPDATED", function() searchRows = nil end)
function X.ItemSearchRows(itemKey, n)
	local s = searchRows
	if s and s.kind == "item" and rawequal(s.what, itemKey) and s.n == n then return s.rows, s.keys end
	local rows, keys = {}, {}
	for i = 1, n do
		local r = X.Try(C_AuctionHouse.GetItemSearchResultInfo, itemKey, i)
		rows[i] = r or false
		keys[i] = r and X.KeyOfSearchRow(r, itemKey) or false
	end
	searchRows = {kind = "item", what = itemKey, n = n, rows = rows, keys = keys}
	return rows, keys
end
function X.CommoditySearchRows(itemID, n)
	local s = searchRows
	if s and s.kind == "commodity" and s.what == itemID and s.n == n then return s.rows end
	local rows = {}
	for i = 1, n do rows[i] = X.Try(C_AuctionHouse.GetCommoditySearchResultInfo, itemID, i) or false end
	searchRows = {kind = "commodity", what = itemID, n = n, rows = rows}
	return rows
end
X.On("ITEM_SEARCH_RESULTS_UPDATED", function(itemKey)
	if type(itemKey) ~= "table" then return end
	if not X.Try(C_AuctionHouse.HasFullItemSearchResults, itemKey) then return end -- wait for the whole list
	local n = X.Try(C_AuctionHouse.GetNumItemSearchResults, itemKey) or 0
	local byKey, names, bonus = {}, {}, {}
	local rows, rowKeys = X.ItemSearchRows(itemKey, n)
	for i = 1, n do
		local r = rows[i]
		if r and r.buyoutAmount and r.buyoutAmount > 0 then
			local key = rowKeys[i] or nil
			byKey[key] = byKey[key] or {}
			-- the buyout here is the price of ONE, also when the auction is a stack (never divide it by the quantity)
			table.insert(byKey[key], {r.buyoutAmount, r.quantity or 1})
			-- the name of each key from its rows' links; a row with a random bonus (a weapon / armour piece)
			if not names[key] then names[key] = linkName(r.itemLink) end
			if not bonus[key] then bonus[key] = hasBonus(r.itemKey) or select(2, X.KeyFromLink(r.itemLink)) == true end
		end
	end
	local info = X.Try(C_AuctionHouse.GetItemKeyInfo, itemKey)
	local main = keyOf(itemKey)
	-- a search of ONE bonus that shares the plain record (of the Bear ...) shows only a part of what that record holds:
	-- a record less than an hour old with more units keeps them, only a lower price goes in
	local part = main and not main:find(":", 1, true) and hasBonus(itemKey)
	local had = part and X.Items()[main] and X.Items()[main].cur
	if part and byKey[main] and had and had.min and X.Now() - (had.t or 0) < 3600 then
		local min, _, units = X.MarketValue(byKey[main])
		if units and (had.qty or 0) > units then
			if min < had.min then
				X.Observe(main, X.Now(), min, had.qty)
				X.PricesFew("search", 0.3, {[main] = true})
			end
			byKey[main] = nil
		end
	end
	for key, list in pairs(byKey) do
		local name = names[key]
		if key == main then
			name = info and X.Plain(info.itemName)
			if name == "" then name = nil end
		end
		-- (a plain record holding bonuses gets the base name, never one bonus's name)
		name = X.RecordName(key, name, bonus[key] or (key == main and hasBonus(itemKey)))
		local it = recordList(key, list, name, info and info.quality)
		if it and key == main then keyName(key, info, itemKey) end
	end
	if n == 0 and main and not part then X.RecordGone(main, X.Now()) end
	if main then byKey[main] = byKey[main] or {} end
	answered(byKey)
end)
X.On("COMMODITY_SEARCH_RESULTS_UPDATED", function(itemID)
	if not itemID then return end
	if not X.Try(C_AuctionHouse.HasFullCommoditySearchResults, itemID) then return end
	local n = X.Try(C_AuctionHouse.GetNumCommoditySearchResults, itemID) or 0
	local list = {}
	local rows = X.CommoditySearchRows(itemID, n)
	for i = 1, n do
		local r = rows[i]
		if r and r.unitPrice and r.unitPrice > 0 then list[#list + 1] = {r.unitPrice, r.quantity or 1} end
	end
	local key = tostring(itemID)
	if #list == 0 then
		X.RecordGone(key, X.Now())
	else
		local name, q = X.ItemName(key)
		local it = recordList(key, list, name, q)
		X.CheckUnits(key, it and it.cur and it.cur.min)
	end
	answered({[key] = true})
end)

-- [[ watch list scan ]] searches the given items one at a time (default: the watch list)
function X.ScanItems(keys, label)
	if not X.ahOpen then X.Print("open the auction house first") return false end
	if X.scan.state ~= "idle" then X.Print("a scan is already running") return false end
	if not keys then
		keys = {}
		for key in pairs(X.db.watch) do keys[#keys + 1] = key end
		table.sort(keys)
	end
	if #keys == 0 then X.Print("nothing to scan: track items first (the Track button in the Items view)") return false end
	X.scan = {state = "items", token = {}, kind = label or "tracked items", queue = keys, pos = 0, total = #keys, done = 0,
		started = X.Now(), startedAt = GetTime()}
	X.ScanItemsNext()
	return true
end
function X.ScanItemsNext()
	local s = X.scan
	if s.state ~= "items" then return end
	s.pos = s.pos + 1
	s.done = s.pos - 1
	local key = s.queue[s.pos]
	if not key then
		local r = X.Realm()
		table.insert(r.scans, {t = s.started, kind = s.kind, items = s.total, secs = X.Round(GetTime() - s.startedAt)})
		while #r.scans > X.MAX_SCANS do table.remove(r.scans, 1) end
		X.scan = {state = "idle", text = "Scanned " .. s.total .. " items (" .. s.kind .. ")"}
		X.Print("scan done: " .. s.total .. " items (" .. s.kind .. ")")
		X.Fire("XNAH_SCAN")
		local few = {}
		for _, k in ipairs(s.queue) do few[k] = true end
		X.Fire("XNAH_PRICES", "few", few)
		return
	end
	s.waitFor = key
	s.text = "Searching " .. s.pos .. " / " .. s.total .. ": " .. X.ItemName(key)
	X.Fire("XNAH_SCAN")
	local token = s.token
	local function send()
		if X.scan.token ~= token or s.waitFor ~= key then return end
		if C_AuctionHouse.IsThrottledMessageSystemReady and not C_AuctionHouse.IsThrottledMessageSystemReady() then
			X.After(0.3, send)
			return
		end
		local id = X.KeyID(key)
		local suffix = tonumber((key:match(":(%-?%d+)$")))
		local itemKey = C_AuctionHouse.MakeItemKey(id, 0, suffix or 0)
		C_AuctionHouse.SendSearchQuery(itemKey, {{sortOrder = 0, reverseSort = false}}, false)
		-- no answer in 6 s: skip it
		X.After(6, function()
			if X.scan.token == token and s.waitFor == key and s.pos == X.Contains(s.queue, key) then
				X.Debug("no answer for " .. key)
				X.ScanItemsNext()
			end
		end)
	end
	send()
end

-- [[ the game's own auction house window ]] "Search on the auction house now" (the right-click menu of an item), and
-- the double-click on a tracked item when XNAH's secure button is not over it (in combat, say): XNAH searches the item
-- in the game's window. Only while that window is open. (The double-click itself normally presses the game's own
-- Search button through a secure button: SearchClick.lua.)
-- Why this way: everything XNAH runs inside the game's own window code can make the game refuse its own protected
-- actions later. In v0.9.0 the bank opened empty after a visit to the auction house: the game's window manager opens
-- and closes the auction house window, and when the window's own opening / closing code read something XNAH had
-- written, the window manager itself got XNAH's mark - and the bank opens through that same window manager
-- (Blizzard_UIParentPanelManager: SetUIPanel, "doublewide"; the bank's OnShow buys its free first tab, a protected
-- action). So XNAH never calls the game's window functions and never presses its buttons. Its Search button, its
-- search box's Enter and its StartSearch all write the level range into the game's saved filters (which its search
-- bar reads each time the window opens) and may switch the window's view (read again when it opens): done by XNAH,
-- those would carry XNAH's mark into the window manager.
-- What XNAH does instead, while the window shows its list of items (its "Buy" view): it writes the item's name into
-- the search box (a plain text box action: the game only redraws the box) and sends the server the same kind of
-- search the game's Search button sends (C_AuctionHouse.SendBrowseQuery, open to any addon), made of XNAH's own new
-- tables, with the game's level range, filters and sort order (only read, never written), in every category (so the
-- item is found even when another category is picked on the left). The answer is the game's own message
-- (AUCTION_HOUSE_BROWSE_RESULTS_UPDATED), and the game's own list fills itself from it in the game's own code.
-- On an item's page there is no list to fill, and going back to the list is a view switch only the game may make:
-- there the name goes into the box and you press Enter (your own key press, so the search is entirely the game's own).
local function gameTable(name)
	local t = _G[name]
	return type(t) == "table" and t or nil
end
local function plainNumber(v)
	v = X.Plain(v)
	return type(v) == "number" and v or nil
end
-- the search query: the shape of Blizzard_AuctionHouseFrame.lua SendBrowseQueryInternal, all new tables of XNAH's own
function X.AHBrowseQuery(text)
	local q = {searchString = text, minLevel = 0, maxLevel = 0}
	local saved = gameTable("g_auctionHouseFilters") -- the game's filter button (level range, qualities, usable only ...)
	if saved then
		q.minLevel = plainNumber(saved.minLevel) or 0
		q.maxLevel = plainNumber(saved.maxLevel) or 0
		if type(saved.filters) == "table" then
			q.filters = {}
			for filter, on in pairs(saved.filters) do
				if on == true and type(filter) == "number" then q.filters[#q.filters + 1] = filter end
			end
			table.sort(q.filters)
		end
	end
	-- the order the game's list of all categories uses (price, then name, unless you clicked another column)
	q.sorts = {}
	local sorts, contexts = gameTable("g_auctionHouseSortsBySearchContext"), gameTable("AuctionHouseSearchContext")
	local all = sorts and contexts and contexts.BrowseAll ~= nil and sorts[contexts.BrowseAll]
	if type(all) == "table" then
		for _, s in ipairs(all) do
			local order = type(s) == "table" and plainNumber(s.sortOrder)
			if order then q.sorts[#q.sorts + 1] = {sortOrder = order, reverseSort = s.reverseSort == true} end
		end
	end
	if #q.sorts == 0 then q.sorts = {{sortOrder = 0, reverseSort = false}, {sortOrder = 1, reverseSort = false}} end
	return q
end
-- the game's window shows its list of items (not an item's page, the token page or the Sell / Auctions tabs)
local function onItemList(f)
	local modes = AuctionHouseFrameDisplayMode
	local list = f.BrowseResultsFrame
	return type(modes) == "table" and modes.Buy ~= nil and rawequal(f.displayMode, modes.Buy) and type(list) == "table"
		and list.IsShown and X.Try(list.IsShown, list) and true or false
end
X.AHOnItemList = onItemList
-- the name of the view the game's window shows ("Buy" = its list, "ItemBuy" / "CommoditiesBuy" = an item's page ...),
-- read from its own table of views (plain fields only); nil when none matches
function X.AHModeName(f)
	local modes = AuctionHouseFrameDisplayMode
	if type(f) ~= "table" or type(modes) ~= "table" then return nil end
	for name, mode in pairs(modes) do
		if rawequal(f.displayMode, mode) then return tostring(name) end
	end
	return nil
end
-- the name to search for an item (nil, with a chat line saying why, when there is none yet)
function X.AHSearchName(key)
	if not key then return nil end
	if not X.KeyID(key) then
		X.Print("this item cannot be searched on the auction house (XNAH does not know its item number).")
		return nil
	end
	local name = X.ItemName(key)
	if name and name:find("^item %-?%d+$") then name = nil end -- not known yet (X.ItemName's stand-in)
	if not name or name == "" then
		X.Print("the game has not loaded this item's name yet - try again in a moment.")
		return nil
	end
	-- a Wrath / Protection item, when a search by its full name was seen to find nothing while its base name found it
	-- (this session, SearchClick.lua): its base name (the game's list then shows every bonus of it)
	if X.ahFullNames == false then
		local base = X.AHBaseName(key)
		if base then return base end
	end
	return name
end
-- X.ahFullNames: does the server's search find a Wrath / Protection item by its whole name ("Jadefire Pants of Fire
-- Protection")? nil = not seen yet this session, true = a search by a whole name found it, false = it found nothing
-- while the base name found that very bonus (SearchClick.lua learns it from the answers)
X.ahFullNames = nil
-- the base name of a Wrath / Protection record ("Jadefire Pants" of "id:family"), nil for any other key
function X.AHBaseName(key)
	local id = X.KeyID(key)
	local family = tonumber((tostring(key or ""):match("^%d+:(%d+)$")))
	if not (id and family and X.SplitBonus and X.SplitBonus(family)) then return nil end
	local full = X.ItemName(key)
	if type(full) == "string" and full:find("^item %-?%d+$") then full = nil end
	local base = X.BaseName and X.BaseName(id)
	if base and base ~= "" and base ~= full then return base end
	-- (the game has not loaded the item: the full name without its ending)
	local ending = X.BonusEnding and X.BonusEnding(family)
	if type(full) == "string" and ending and #full > #ending + 1 and full:sub(-#ending) == ending then
		return (full:sub(1, -#ending - 2))
	end
	return nil
end
-- fn() once the server answered a search of the game's list of items (AUCTION_HOUSE_BROWSE_RESULTS_UPDATED), or after
-- `limit` seconds without one (the right-click menu's own search of the item goes out after the game's list search)
local browseWaiters = {}
function X.AfterBrowseAnswer(fn, limit)
	local w = {fn = fn}
	browseWaiters[#browseWaiters + 1] = w
	local function run()
		if w.done then return end
		w.done = true
		local ok, err = pcall(w.fn)
		if not ok then X.OnError(err) end
	end
	w.run = run
	X.After(limit or 3, run)
end
X.On("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", function()
	local list = browseWaiters
	if #list == 0 then return end
	browseWaiters = {}
	X.After(0.1, function() for _, w in ipairs(list) do w.run() end end) -- (the game's list fills first)
end)
local searchTurn = 0 -- a newer double-click replaces a search still waiting for the server
-- name: search this text instead of the item's name (SearchClick.lua: a Wrath / Protection item's base name); said =
-- the chat line instead of "searching the auction house for ..."
function X.ShowOnAuctionHouse(key, name, said)
	if not key then return false end
	local f = AuctionHouseFrame
	if not (X.ahOpen and type(f) == "table" and f.IsShown and X.Try(f.IsShown, f)) then
		X.Print("open the auction house first, then try again.")
		return false
	end
	name = name or X.AHSearchName(key)
	if not name then return false end
	-- the search box sits on the window's Buy pages only (the game empties it each time it shows it again)
	local bar = f.SearchBar
	local box = type(bar) == "table" and bar.SearchBox or nil
	local shown = type(box) == "table" and box.SetText and box.IsVisible and X.Try(box.IsVisible, box)
	if not (shown and pcall(box.SetText, box, name)) then
		X.Print("type " .. name .. " into the auction house search box (on its Buy tab) and press Enter.")
		return true
	end
	-- the box holds at most 63 letters (bytes): a longer name is cut there, and the cut name is what is searched
	local inBox = X.Try(box.GetText, box)
	if type(inBox) == "string" and inBox ~= "" then name = inBox end
	searchTurn = searchTurn + 1
	local turn, tries = searchTurn, 0
	local function pressEnter(text)
		if box.SetFocus then X.Try(box.SetFocus, box) end
		X.Print(text)
	end
	local function send()
		if turn ~= searchTurn or not X.ahOpen then return end
		if not X.Try(f.IsShown, f) then return end
		if not X.Try(box.IsVisible, box) then
			X.Print("the search of " .. X.ItemText(key) .. " stopped: the auction house went to another tab meanwhile.")
			return
		end
		if X.Try(box.GetText, box) ~= name then return end -- you typed something else meanwhile
		if not onItemList(f) then
			if X.DcOutcome then X.DcOutcome("the game's window shows " .. tostring(X.AHModeName(f) or "a view XNAH does not know") .. ", not its list: the name went into its box for Enter") end
			pressEnter(X.ItemText(key) .. " is in the auction house search box - press Enter to search (XNAH searches by itself only while the auction house shows its list of items, not an item's page).")
			return
		end
		if not C_AuctionHouse.SendBrowseQuery then
			pressEnter(X.ItemText(key) .. " is in the auction house search box - press Enter to search.")
			return
		end
		-- the server takes one search at a time: wait a moment while it is busy (XNAH's own searches, say)
		if C_AuctionHouse.IsThrottledMessageSystemReady and not X.Try(C_AuctionHouse.IsThrottledMessageSystemReady) then
			tries = tries + 1
			if tries <= 12 then X.After(0.25, send) return end
			pressEnter("the auction house is busy - " .. X.ItemText(key) .. " is in its search box: press Enter to search.")
			return
		end
		if X.HoldSearches then X.HoldSearches(3, true) end -- (XNAH's own search of the item waits for this answer)
		if pcall(C_AuctionHouse.SendBrowseQuery, X.AHBrowseQuery(name)) then
			if X.DcOutcome then X.DcOutcome("XNAH's own search of the game's list went out") end
			X.Print(said or ("searching the auction house for " .. X.ItemText(key) .. "."))
		else
			pressEnter(X.ItemText(key) .. " is in the auction house search box - press Enter to search.")
		end
	end
	send()
	return true
end

-- [[ checking the raw data in the game ]] /xnah raw: the first auctions of the last full scan as the game gives them
function X.RawDump(n)
	if not X.ahOpen then X.Print("open the auction house first (after a full scan)") return end
	local total = X.Try(C_AuctionHouse.GetNumReplicateItems) or 0
	X.Print("full scan rows the game holds: " .. total)
	for i = 0, math.min(total, n or 5) - 1 do
		local name, _, count, _, _, _, _, minBid, _, buyout, bid, _, _, owner, _, _, itemID, hasAll = C_AuctionHouse.GetReplicateItemInfo(i)
		X.Print(string.format("#%d %s (id %s) count %s, buyout %s, min bid %s, bid %s, seller %s, loaded %s", i,
			tostring(name), tostring(itemID), tostring(count), tostring(buyout), tostring(minBid), tostring(bid), tostring(owner), tostring(hasAll)))
	end
end

-- [[ item names ]] most items of a full scan are not loaded by the game yet (no name): asked for in the background,
-- 40 a second, and filled in when the game has them
local nameQueue, nameBusy = {}, false
local function nameStep()
	local n = 0
	while n < 25 and #nameQueue > 0 do
		local id = table.remove(nameQueue)
		n = n + 1
		local name = X.Try(C_Item.GetItemInfo, id)
		if name then X.NameLoaded(id, true) elseif C_Item.RequestLoadItemDataByID then X.Try(C_Item.RequestLoadItemDataByID, id) end
	end
	if #nameQueue > 0 then X.After(1, nameStep) else
		nameBusy = false
		X.Debounce("names", 1, function() X.Fire("XNAH_PRICES", "names") end)
	end
end
function X.FillNames()
	local ids, set = {}, {}
	for _, it in pairs(X.Items()) do
		-- it.qk = the quality was checked with the game once (saved), so this is not done again at every login
		if (not it.n or it.n == "" or not (it.qk or X.qualityOK[it.id])) and it.id and not set[it.id] then set[it.id] = true ids[#ids + 1] = it.id end
	end
	nameQueue = ids
	if #ids > 0 and not nameBusy then nameBusy = true X.After(0.5, nameStep) end
	return #ids
end
-- the game has an item now: its name and quality go to every key of that item (random bonus items keep the base name
-- until a link with the full name is seen)
function X.NameLoaded(id, quiet)
	-- (the game sends this for every item anything loads: nothing to do when the item is named already, its quality
	-- was checked this session and nothing waits for it)
	local items = X.Items()
	local base = items[tostring(id)]
	if X.qualityOK[id] and not X.nameWanted[id] and (not base or (base.n and base.n ~= "")) then return end
	local name, link, q = X.Try(C_Item.GetItemInfo, id)
	if not name or name == "" then return end
	local changed = false
	if base and (not base.n or base.n == "") then base.n = name changed = true end
	-- the game's quality wins (also for the "id:suffix" keys of the same item)
	if q and not X.qualityOK[id] then
		X.qualityOK[id] = true
		if base then
			if base.q ~= q then base.q = q changed = true end
			base.qk = 1
		end
		-- the other keys of this item (random bonus)
		for _, key in ipairs(X.SuffixKeys(id) or {}) do
			local it = items[key]
			if it and it.q ~= q then it.q = q changed = true end
			if it then it.qk = 1 end
		end
	end
	-- the window refreshes when a name or quality was filled in, or when XNAH itself waited for this item (a list showed
	-- "item 1234"). The game also sends this for every item anything else loads (its own auction house list, tooltips,
	-- bags): those change nothing here, and refreshing for each of them would keep restarting the slow work of the
	-- Trends pages. While the background look-up runs, the window refreshes once at its end (not every 2 seconds).
	local wanted = X.nameWanted[id]
	X.nameWanted[id] = nil
	if (changed or (wanted and not quiet)) and not nameBusy then
		X.Debounce("names", 2, function() X.Fire("XNAH_PRICES", "names") end)
	end
end
X.On("ITEM_DATA_LOAD_RESULT", function(id, ok) if ok and id then X.NameLoaded(id) end end)
X.On("GET_ITEM_INFO_RECEIVED", function(id, ok) if ok and id then X.NameLoaded(id) end end)
X.On("XNAH_LOGIN", function() X.After(5, X.FillNames) end)

-- [[ keeping the last full scan small ]] sales speed and Shape.lua keep every listing of the last full scan for the
-- session (about 300,000 of them). As small tables that is tens of megabytes the game has to sweep through - a cause of
-- stutter, more so with several game windows. So a few seconds after the scan each item's listings become one string
-- "price*100,count,band;..." (base 36); row.list unpacks it again whenever something reads it (a fresh table each time).
local function packList(list)
	local parts = {}
	for i = 1, #list do
		local l = list[i]
		parts[i] = X.b36(math.floor(l[1] * 100 + 0.5)) .. "," .. X.b36(l[2] or 1) .. "," .. (l[3] and X.b36(l[3]) or "")
	end
	return table.concat(parts, ";")
end
local function unpackList(s)
	local out = {}
	for u, c, b in s:gmatch("([^,;]*),([^,;]*),([^,;]*)") do
		out[#out + 1] = {(X.n36(u) or 0) / 100, X.n36(c) or 1, X.n36(b)}
	end
	return out
end
X.UnpackScanList = unpackList
local LAZY = {__index = function(t, k)
	if k == "list" then
		local p = rawget(t, "packed")
		return p and unpackList(p) or {}
	end
end}
function X.PackScanRows(rows, seen)
	if type(rows) ~= "table" then return end
	local keys = seen
	if not keys then keys = {} for key in pairs(rows) do keys[#keys + 1] = key end end
	local i = 0
	local function packSome(count)
		local stop = math.min(#keys, i + count)
		while i < stop do
			i = i + 1
			local r = rows[keys[i]]
			if r and rawget(r, "list") then
				r.packed = packList(r.list)
				r.list, r.owners, r.ma, r.mb = nil, nil, nil, nil
				setmetatable(r, LAZY)
			end
		end
		return i >= #keys
	end
	X.Job("pack", function()
		return X.InFrame(packSome, 300, PACK_CLOCK[1], PACK_CLOCK[2], PACK_CLOCK[3])
	end, function() pcall(collectgarbage, "step", 1000) end)
end

-- [[ /xnah perf ]] what XNAH does right now and how much memory it uses
function X.Perf()
	if UpdateAddOnMemoryUsage then pcall(UpdateAddOnMemoryUsage) end
	local kb = GetAddOnMemoryUsage and X.Try(GetAddOnMemoryUsage, ADDON)
	X.Print(string.format("memory: %s (all addons' Lua: %.0f MB)", kb and string.format("%.1f MB", kb / 1024) or "?",
		(select(2, pcall(collectgarbage, "count")) or 0) / 1024))
	X.Print("busy: " .. (X.JobList and X.JobList() or "?") .. "; names to look up: " .. #nameQueue ..
		"; scan: " .. tostring(X.scan.state))
	local items, bytes = X.DataSize()
	X.Print("saved data: " .. X.Num(items) .. " items, about " .. string.format("%.1f MB", bytes / 1048576))
	X.Print("time spent in XNAH in the last 60 s: " .. string.format("%.0f ms", X.PerfTime and X.PerfTime() or 0) ..
		" (worst single step " .. string.format("%.1f ms", X.perfWorst or 0) .. ")")
end
