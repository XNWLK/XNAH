-- XNAH test scenes, part 66: equal auction mails close together (never twice, and once each when the game's mail times
-- are proven steady), limited vendor stock in crafting costs, /xnah forget and /xnah forget all.

-- the mailbox of this file: several characters (each with its own mails and ID) and a clock for the days left
--   MAILBOX.days = function(m, days) -> days as the game would give them (nil: exact)
local BOX = {}
table.insert(W.onReset, function() BOX = {boxes = {}} end)
table.insert(W.onEnv, function(env)
	local header = env.GetInboxHeaderInfo
	env.GetInboxHeaderInfo = function(i)
		local r = {header(i)}
		if BOX.days and r[7] then r[7] = BOX.days(W.mail[i], r[7]) end
		return unpack(r, 1, 15)
	end
	env.UnitGUID = function(u) if u == "player" then return BOX.guid or ("Player-1-" .. W.player) end end
end)
local unpack = unpack or table.unpack
local DAY = 86400
local ME = "Xn Ascalon"
local function n(list, name)
	if not name then return #list end
	local c = 0
	for _, e in ipairs(list) do if e.name == name then c = c + 1 end end
	return c
end
-- the player takes a mail in the open mailbox (the game says so) and XNAH reads the rest
local function take(m, wait)
	W.fire("MAIL_SUCCESS")
	W.takeMail(m)
	W.advance(wait or 1)
end
local function visit(secs)
	W.openMail()
	if (secs or 0) > 2 then W.advance(secs - 2) end
end
-- another character of the account: its own mailbox
local function play(name)
	BOX.boxes[W.player] = W.mail
	W.player = name
	W.mail = BOX.boxes[name] or {}
	local X = W.reload()
	W.advance(8)
	return X
end
-- visits with a few mails that stay in the mailbox, until the mail times count as steady
local function proveSteady()
	W.addMail(W.mailSold(2770, 777, 7, "Ann Lee", 38))
	W.addMail(W.mailExpired(3576, 3))
	for _ = 1, 5 do
		visit(60)
		W.closeMail()
		W.advance(1800)
	end
end
local function slash(text) W.env.SlashCmdList.XNAH(text) end
local function isSteady(X) return X.LedgerMailTimes():find("^mail times: steady") ~= nil end

T.scene("66 mail: equal purchases a minute apart, each collected before the next", function()
	local X = W.start()
	W.advance(10)
	local L = X.Ledger()
	local function buyThree()
		for _ = 1, 3 do
			local m = W.addMail(W.mailWon(2589, 500, 20, ""))
			W.advance(5)
			visit()
			take(m)
			W.closeMail()
			W.advance(51)
		end
	end
	T.ok("nothing proven yet", not isSteady(X), X.LedgerMailTimes())
	buyThree()
	T.check("times not proven: they may count once, never more", n(L.buys, "Linen Cloth"), 1)
	W.advance(3600)
	proveSteady()
	T.ok("a few visits later the times are proven", isSteady(X), X.LedgerMailTimes())
	buyThree()
	T.check("proven: all three count", n(L.buys, "Linen Cloth"), 4)
	-- the same with one that stays: read again and again, after a reload, after hours
	local m = W.addMail(W.mailWon(2589, 500, 20, ""))
	visit(120)
	W.closeMail()
	X = W.reload()
	W.advance(10)
	visit(60)
	W.closeMail()
	W.advance(5 * 3600)
	visit(60)
	m.invoice.player = "Hal Oak"
	W.fire("MAIL_INBOX_UPDATE")
	W.advance(3)
	L = X.Ledger()
	T.check("one more that stays: once, whatever is read when", n(L.buys, "Linen Cloth"), 5)
	T.check("its entry got the seller's name", L.buys[#L.buys].who, "Hal Oak")
	take(m)
	W.closeMail()
	T.check("the mails that stayed all along: once each", n(L.sales, "Copper Ore") + n(L.expired, "Tin Bar"), 2)
	T.ok("/xnah debug says it", (function() slash("debug") slash("debug") return #W.said("mail times: steady") == 1 end)(), W.chat)
end)

T.scene("66 mail: sales of equal price a minute apart, sale pending first", function()
	local X = W.start()
	W.advance(10)
	proveSteady()
	local L = X.Ledger()
	-- two pending, their money an hour later, each taken at once
	for i = 1, 2 do
		W.addMail(W.mailPending(4306, 3000, 10, "Gus Hale", 150))
		W.advance(10)
		visit()
		W.closeMail()
		W.advance(60)
	end
	T.check("two pending sales", n(L.sales, "Silk Cloth"), 2)
	W.advance(3400)
	for i = 1, 2 do
		for k = #W.mail, 1, -1 do
			if W.mail[k].invoice and W.mail[k].invoice.type == "seller_temp_invoice" then table.remove(W.mail, k) break end
		end
		local m = W.addMail(W.mailSold(4306, 3000, 10, i == 1 and "" or "Gus Hale", 150))
		W.advance(5)
		visit()
		take(m)
		W.closeMail()
		W.advance(60)
	end
	T.check("still two sales", n(L.sales, "Silk Cloth"), 2)
	local open = 0
	for _, e in ipairs(L.sales) do if e.pending then open = open + 1 end end
	T.check("both finished", open, 0)
end)

T.scene("66 mail: a new mail without a name does not take an older mail's fingerprint", function()
	local X = W.start()
	W.advance(10)
	local a = W.addMail(W.mailSold(2589, 1000, 5, "Ann Lee", 50))
	visit()
	W.closeMail()
	W.advance(100)
	local b = W.addMail(W.mailSold(2589, 1000, 5, "", 50))
	visit()
	T.check("both there: two sales", #X.Ledger().sales, 2)
	take(a)
	b.invoice.player = "Bob Stone"
	W.fire("MAIL_INBOX_UPDATE")
	W.advance(3)
	T.check("the first taken, the second gets its name: still two", #X.Ledger().sales, 2)
	local s = X.Ledger().sales
	T.ok("Ann's and Bob's", (s[1].who == "Ann Lee" and s[2].who == "Bob Stone") or (s[2].who == "Ann Lee" and s[1].who == "Bob Stone"),
		{s[1].who, s[2].who})
	T.ok("each with its own time", s[1].t ~= s[2].t)
end)

-- what the game might do to "days left": the ledger must never count a mail twice, and never prove such times steady
local function noise(seed) return function() seed = (seed * 1103515245 + 12345) % 2147483648 return seed / 2147483648 end end
-- the most entries too many of one kind, item and price (an entry too few elsewhere hides nothing)
local function tooMany(X, known)
	local have, worst = {}, 0
	for m in pairs(known) do
		local v = m.invoice
		local k = v and ((v.type == "buyer" and "buys" or "sales") .. v.itemName .. v.bid) or m.subject:gsub("^.-: ", "expired")
		have[k] = (have[k] or 0) + 1
	end
	for _, kind in ipairs({"sales", "buys", "expired"}) do
		local c = {}
		for _, e in ipairs(X.Ledger()[kind]) do
			local k = kind .. e.name .. (e.money or "")
			c[k] = (c[k] or 0) + 1
			worst = math.max(worst, c[k] - (have[k] or 0))
		end
	end
	return worst
end
local BUYERS = {"Ann Lee", "Bob Stone", "Ann Lee"}
local CLOCKS = {
	{"exact", function(m, d) return d end, true},
	{"up to 2 seconds off", (function() local r = noise(3) return function(m, d) return d + (r() * 4 - 2) / DAY end end)(), true},
	{"stands still while the mailbox is open", function(m, d)
		if BOX.visit ~= W.visitNo then BOX.visit, BOX.kept = W.visitNo, {} end
		BOX.kept[m] = BOX.kept[m] or d
		return BOX.kept[m]
	end, false},
	{"whole 10 minutes", function(m, d) return math.floor(d * 144) / 144 end, false},
	{"up to 5 minutes off", (function() local r = noise(5) return function(m, d) return d + (r() * 600 - 300) / DAY end end)(), false},
	{"runs slow (20 s an hour)", function(m, d) return 30 - (30 - d) * (1 - 20 / 3600) end, false},
}
for _, c in ipairs(CLOCKS) do
	T.scene("66 mail clock: " .. c[1], function()
		local X = W.start()
		W.visitNo = 0
		BOX.days = c[2]
		W.advance(10)
		local rnd = noise(#c[1] * 7919)
		local truth, known = 0, {}
		local items = {2589, 2592, 2770}
		local function count()
			local L = X.Ledger()
			return #L.sales + #L.buys + #L.expired + #L.cancelled
		end
		local worst = 0
		local function look() worst = math.max(worst, tooMany(X, known)) end
		-- an earlier mailbox that keeps some mails, then 30 visits: equal mails, names late, some taken, reloads, hours
		for v = 1, 30 do
			for _ = 1, math.floor(rnd() * 3) do
				local id = items[1 + math.floor(rnd() * 3)]
				local kind = rnd()
				local m = kind < 0.45 and W.mailSold(id, 1000, 5, rnd() < 0.5 and "" or BUYERS[1 + math.floor(rnd() * 3)], 50)
					or kind < 0.8 and W.mailWon(id, 900, 5, "") or W.mailExpired(id, 5)
				W.addMail(m)
				W.advance(1 + math.floor(rnd() * 40))
			end
			W.visitNo = W.visitNo + 1
			W.openMail()
			for _, m in ipairs(W.mail) do if not known[m] then known[m] = true truth = truth + 1 end end
			look()
			for _, m in ipairs(W.mail) do if m.invoice and m.invoice.player == "" and rnd() < 0.5 then m.invoice.player = BUYERS[1 + math.floor(rnd() * 3)] end end
			W.fire("MAIL_INBOX_UPDATE")
			W.advance(rnd() < 0.3 and 60 or 3)
			look()
			while #W.mail > 0 and rnd() < 0.55 do take(W.mail[1 + math.floor(rnd() * #W.mail)]) look() end
			W.closeMail()
			W.advance(rnd() < 0.5 and 30 + rnd() * 90 or 1000 + rnd() * 20000)
			if rnd() < 0.15 then X = W.reload() W.advance(8) end
		end
		T.check("never more than the mails there were", worst, 0)
		T.note("mail clock " .. c[1] .. ": " .. count() .. " of " .. truth .. " mails counted; " .. X.LedgerMailTimes())
		if c[3] then T.ok("proven steady", isSteady(X), X.LedgerMailTimes())
		else T.ok("not taken for steady", not isSteady(X), X.LedgerMailTimes()) end
	end)
end

T.scene("66 mail: steady for a long time, then the clock jumps", function()
	local X = W.start()
	W.advance(10)
	proveSteady()
	local L = X.Ledger()
	W.addMail(W.mailWon(2589, 500, 20, ""))
	W.advance(600)
	visit()
	W.closeMail()
	local before = #L.sales + #L.buys + #L.expired
	W.advance(1800)
	BOX.days = function(m, d) return d + 200 / DAY end -- every mail looks 200 seconds younger
	visit(60)
	W.closeMail()
	T.check("several mails moved together: nothing twice", #L.sales + #L.buys + #L.expired, before)
	T.ok("and the times are not trusted any more", not isSteady(X), X.LedgerMailTimes())
	-- a single mail in the mailbox moved: it did not come since the last look, so it is the old one
	BOX.days = nil
	X = W.start()
	W.advance(10)
	proveSteady()
	W.mail = {}
	W.addMail(W.mailWon(2589, 500, 20, ""))
	W.advance(600)
	visit()
	W.closeMail()
	W.advance(1800)
	BOX.days = function(m, d) return d + 200 / DAY end
	T.ok("(still trusted)", isSteady(X))
	visit()
	W.closeMail()
	T.check("one mail alone, moved: once", n(X.Ledger().buys, "Linen Cloth"), 1)
end)

T.scene("66 mail: several characters with equal mails", function()
	local X = W.start()
	W.advance(10)
	W.addMail(W.mailWon(2589, 500, 20, ""))
	visit()
	W.closeMail()
	X = play("Bank")
	visit() -- (an empty mailbox: the character is known from now on)
	W.closeMail()
	W.addMail(W.mailWon(2589, 500, 20, ""))
	visit()
	W.closeMail()
	local L = X.Ledger()
	T.check("the same purchase by two characters: two", n(L.buys, "Linen Cloth"), 2)
	T.ok("one of each", L.buys[1].char ~= L.buys[2].char)
	X = play("Xn")
	visit()
	W.closeMail()
	X = play("Bank")
	visit()
	W.closeMail()
	T.check("both read again: still two", n(X.Ledger().buys, "Linen Cloth"), 2)
	-- the character gets a new name: the same character (ID), its mails are not new
	BOX.guid = "Player-1-Bank"
	X = play("Vault")
	W.mail = BOX.boxes.Bank
	visit()
	W.closeMail()
	T.check("renamed: nothing twice", n(X.Ledger().buys, "Linen Cloth"), 2)
	-- without an ID nothing is taken for another character's
	BOX.guid = ""
	X = play("Nobody")
	W.mail = {W.mailWon(2589, 500, 20, "")}
	W.mail[1].arrived = BOX.boxes.Bank[1].arrived
	visit()
	W.closeMail()
	T.check("no ID: counted once at most", n(X.Ledger().buys, "Linen Cloth"), 2)
end)

T.scene("66 mail: two real sales, one taken before its buyer's name came, are marked as two", function()
	local X = W.start()
	W.advance(10)
	local a = W.addMail(W.mailSold(2589, 1000, 5, "", 50))
	W.advance(2)
	W.addMail(W.mailSold(2589, 1000, 5, "Ann Lee", 50))
	visit()
	local L = X.Ledger()
	T.check("two sales", #L.sales, 2)
	T.ok("one of them is marked as a mail of its own", (L.sales[1].own == true) ~= (L.sales[2].own == true))
	X.LedgerDupes(L, {})
	T.check("the cleanup of doubled entries keeps both", #L.sales, 2)
	take(a)
	W.closeMail()
	-- a name that comes late to one of two
	X = W.start()
	W.advance(10)
	local m = W.addMail(W.mailWon(2592, 400, 10, ""))
	W.addMail(W.mailWon(2592, 400, 10, ""))
	visit()
	L = X.Ledger()
	T.ok("two without a name: no mark needed", L.buys[1].own == nil and L.buys[2].own == nil)
	m.invoice.player = "Bob Stone"
	W.fire("MAIL_INBOX_UPDATE")
	W.advance(3)
	T.check("still two", #L.buys, 2)
	local named, own = 0, 0
	for _, e in ipairs(L.buys) do
		if e.who == "Bob Stone" then named = named + 1 end
		if e.own then own = own + 1 end
	end
	T.check("one got the name", named, 1)
	T.check("and the mark", own, 1)
	-- one mail read twice is never marked
	X = W.start()
	W.advance(10)
	m = W.addMail(W.mailSold(2589, 1000, 5, "", 50))
	visit()
	m.invoice.player = "Ann Lee"
	W.fire("MAIL_INBOX_UPDATE")
	W.advance(3)
	T.check("one mail read twice: one sale, no mark", #X.Ledger().sales == 1 and X.Ledger().sales[1].own, nil)
end)

-- 60 equal sales, 50 shown
local function sixty(ago)
	for _ = 1, 60 do
		local m = W.mailSold(2589, 1000, 5, "Ann Lee", 50)
		W.addMail(m)
	end
	W.advance(ago or 600)
end
T.scene("66 mail: 60 equal mails with 50 shown all count", function()
	local X = W.start()
	W.advance(10)
	local L = X.Ledger()
	sixty()
	W.openMail()
	T.check("50 shown: 50", #L.sales, 50)
	W.advance(60)
	T.check("read again: 50", #L.sales, 50)
	for _ = 1, 5 do take(W.mail[1]) end
	W.advance(6)
	T.check("5 taken, 5 more came up", #L.sales, 55)
	take(W.mail[20]) -- one more, and the mailbox closes at once
	W.closeMail()
	W.advance(600)
	X = W.reload()
	W.advance(8)
	L = X.Ledger()
	W.openMail()
	W.advance(6)
	T.check("closed at once, a /reload: the next came up later and counts", #L.sales, 56)
	while #W.mail > 0 do take(W.mail[1], 0.3) end
	W.advance(6)
	W.closeMail()
	T.check("(the last four taken before XNAH could check twice)", #L.sales >= 56 and #L.sales <= 60, true)
	T.check("nothing kept once no mail is hidden", (function() for _, c in pairs(X.db.mailRead.chars) do if c.k and #W.mail == 0 and c.u == 0 then return "kept" end end return "fine" end)(), "fine")
	-- slowly: all of them
	X = W.start()
	W.advance(10)
	L = X.Ledger()
	sixty()
	W.openMail()
	while #W.mail > 0 do take(W.mail[1], 4) end
	W.closeMail()
	T.check("taken one after another: all 60", #L.sales, 60)
end)

T.scene("66 mail: hidden mails, never twice", function()
	local X = W.start()
	W.advance(10)
	local L = X.Ledger()
	sixty()
	W.openMail()
	-- the game takes a hidden mail away itself (no take): nothing came up
	table.remove(W.mail)
	W.fire("MAIL_INBOX_UPDATE")
	W.advance(6)
	T.check("a hidden mail gone by itself: still 50", #L.sales, 50)
	-- its number of all mails is behind by one for a moment
	local real = W.env.GetInboxNumItems
	W.env.GetInboxNumItems = function() local a, b = real() return a, b - 1 end
	W.fire("MAIL_SUCCESS")
	W.fire("MAIL_INBOX_UPDATE")
	W.advance(1)
	W.env.GetInboxNumItems = real
	W.fire("MAIL_INBOX_UPDATE")
	W.advance(6)
	T.check("a number off for a moment: still 50", #L.sales, 50)
	-- new mails push shown ones out of sight, a hidden one goes, one is taken: the one that comes back is known
	W.advance(100)
	W.addMail(W.mailSold(2592, 2000, 5, "Bob Stone", 100))
	table.remove(W.mail)
	W.fire("MAIL_INBOX_UPDATE")
	W.advance(2)
	take(W.mail[1], 6)
	T.check("50 Linen, 1 Wool: nothing twice", #L.sales, 51)
	W.closeMail()
end)

T.scene("66 mail: 80 different mails, 50 shown, taken in any order, with new ones coming", function()
	local X = W.start()
	W.advance(10)
	local rnd = noise(11)
	local truth, known = 0, {}
	local function shown() for i = 1, math.min(50, #W.mail) do if not known[W.mail[i]] then known[W.mail[i]] = true truth = truth + 1 end end end
	for i = 1, 80 do
		W.addMail(W.mailSold(2589, 1000 + math.floor(rnd() * 6), 5, rnd() < 0.3 and "" or BUYERS[1 + math.floor(rnd() * 3)], 50))
		if i % 4 == 0 then W.advance(math.floor(rnd() * 200)) end
	end
	local worst = 0
	while #W.mail > 0 do
		W.openMail()
		shown()
		worst = math.max(worst, tooMany(X, known))
		local slow = rnd() < 0.5 and 4 or 0.3 -- (one after another, or as quick as "Open All Mail")
		for _ = 1, 14 do
			if #W.mail > 0 then take(W.mail[1 + math.floor(rnd() * math.min(50, #W.mail))], 0.2 + rnd() * slow) end
			shown() -- (before a new mail can push one out of sight again)
			if rnd() < 0.06 and truth < 95 then W.addMail(W.mailSold(2589, 1000 + math.floor(rnd() * 6), 5, "Ann Lee", 50)) W.advance(1) end
			shown()
			worst = math.max(worst, tooMany(X, known))
		end
		W.closeMail()
		W.advance(rnd() * 3000)
		if rnd() < 0.3 then X = W.reload() W.advance(8) end
	end
	T.check("never more than there were", worst <= 0, true)
	T.note("80+ mails, 6 prices, 50 shown: " .. #X.Ledger().sales .. " of " .. truth .. " counted")
end)

T.scene("66 vendor: only a few in stock is no price for crafting", function()
	local X = W.start()
	W.advance(5)
	X.RECIPE_DB, X.RECIPE_PROFS = nil, nil
	X.db.recipes[1] = {name = "Bolt of Linen Cloth", out = 2996, n = 1, r = {{2589, 1}, {2320, 2}}, prof = "Tailoring", at = 1}
	W.list(2589, 50, 20, 5)
	W.list(2320, 40, 20, 5) -- Coarse Thread 40c on the auction house
	W.merchant = {{itemID = 2320, price = 10, stackCount = 1, numAvailable = 3}, {itemID = 2678, price = 100, stackCount = 1, numAvailable = 0}}
	W.openMerchant("Few Things")
	W.advance(1)
	W.closeMerchant()
	T.check("a sold-out offer is a limited one too", select(2, X.VendorBuy(2678)).lim, true)
	W.openAH()
	T.ok("full scan", T.fullScan(X))
	local ah = X.Price("2320")
	local c, how = X.ReagentCost(2320)
	T.check("limited: the auction house price", how, "ah")
	T.check("limited: its price", c, ah)
	T.near("the recipe with it", X.RecipeCost(1), X.Price("2589") + 2 * ah, 0.01)
	local p = X.RecipeParts(1)[2]
	T.check("the part keeps the vendor's price as a hint", p.vendor, 10)
	T.check("and that it is limited", p.limited, true)
	c, how = X.ReagentCostOn(2320, X.Day())
	T.check("the cost of a day: the same", how, "ah")
	T.check("Track ingredients: not left out as a vendor item", #X.IngredientsPlan(1).vendor, 0)
	c, how = X.ReagentCost(2678)
	T.check("no auction house price: the vendor's", how, "vendor")
	T.check("a day without one: the vendor's", select(2, X.ReagentCostOn(2320, X.Day() - 5)), "vendor")
	-- endless stock somewhere else, dearer: that one is kept; the limited vendor does not take its place again
	W.merchant = {{itemID = 2320, price = 12, stackCount = 1, numAvailable = -1}}
	W.openMerchant("Endless Things")
	W.advance(1)
	W.closeMerchant()
	W.merchant = {{itemID = 2320, price = 10, stackCount = 1, numAvailable = 3}}
	W.openMerchant("Few Things")
	W.advance(1)
	W.closeMerchant()
	c, how = X.ReagentCost(2320)
	T.check("endless: from the vendor", how, "vendor")
	T.check("at that vendor's price", c, 12)
end)

T.scene("66 forget: prices only, and everything", function()
	local X = W.start()
	W.advance(5)
	W.list(2589, 100, 20, 5)
	W.openAH()
	T.ok("full scan", T.fullScan(X))
	W.closeAH()
	W.advance(5)
	W.addMail(W.mailSold(2589, 1000, 20, "Ann Lee", 50))
	W.addMail(W.mailWon(2592, 400, 10, "Bob Stone"))
	visit()
	W.closeMail()
	local rk = X.realmKey
	local r = X.db.realms[rk]
	r.notes = r.notes or {{t = 1, text = "patch day"}}
	r.ahTime = {[1] = 60}
	r.goldHist = r.goldHist or {}
	r.goldHist[ME] = "1,2"
	r.scanNext = X.Now() + 500
	X.SetWatched("2589", true)
	T.ok("(prices and sales there)", X.Price("2589") ~= nil and X.LedgerItem("2589").sold == 20)
	local function answer(yes)
		local c = W.env.XNAHConfirm
		T.ok("a question comes first", c and c:IsShown())
		local text = W.plain(c.text:GetText())
		W.click(yes and "Yes" or "No", c)
		return text
	end
	slash("forget")
	local q = answer(false)
	T.ok("it names what stays", q:find("sales, purchases, gold history and notes stay", 1, true), q)
	T.ok("No: nothing deleted", X.Price("2589") ~= nil)
	slash("forget")
	answer(true)
	r = X.db.realms[rk]
	T.check("prices gone", X.Price("2589"), nil)
	T.check("scans gone", #r.scans, 0)
	T.check("last full scan gone", r.lastFull, nil)
	for field in pairs(r) do
		T.ok("left: " .. field, X.BackupPartOf(field, true) ~= "prices" or field == "items" or field == "scans" or field == "scanNext")
	end
	T.check("sales stay", #r.ledger.sales, 1)
	T.check("purchases stay", #r.ledger.buys, 1)
	T.ok("notes, gold history, time stay", r.notes and r.goldHist[ME] and r.ahTime[1] == 60)
	T.ok("the auction house's waiting time stays", r.scanNext ~= nil)
	T.ok("tracked items stay", X.Watched("2589"))
	T.check("its line in chat", #W.said("prices and price history of " .. rk .. " deleted"), 1)
	-- the auction house works on
	W.openAH()
	W.advance(1000)
	T.ok("a new full scan", T.fullScan(X))
	T.ok("prices again", X.Price("2589") ~= nil)
	-- not while a scan runs
	W.advance(1000)
	X.FullScan()
	T.check("not while a scan runs", X.ForgetPrices(), false)
	T.ok("prices still there", X.Price("2589") ~= nil)
	T.ok("it says why", #W.said("nothing was deleted") == 1)
	W.advance(120)
	W.closeAH()
	-- everything
	slash("forget all")
	q = answer(false)
	for _, word in ipairs({"prices", "sales", "purchases", "gold history", "notes"}) do T.ok("the question names " .. word, q:find(word, 1, true), q) end
	T.check("No: sales still there", #X.Ledger().sales, 1)
	slash("forget all")
	answer(true)
	r = X.db.realms[rk]
	T.check("sales gone", #X.Ledger().sales, 0)
	T.ok("the numbers per item too", (X.LedgerItem("2589") or {sold = 0}).sold == 0)
	T.check("notes gone", r.notes, nil)
	T.check("prices gone", X.Price("2589"), nil)
	T.ok("tracked items stay", X.Watched("2589"))
	-- another realm by name; one that is not there
	X.db.realms["Old"] = {items = {}, scans = {}, lastFull = 5, ledger = {sales = {{t = 1}}}}
	T.check("another realm: prices", X.ForgetPrices("Old"), true)
	T.ok("its sales stay", #X.db.realms.Old.ledger.sales == 1 and X.db.realms.Old.lastFull == nil)
	T.check("one that is not there", X.ForgetRealm("Nowhere"), false)
	T.check("and it is not made", X.db.realms.Nowhere, nil)
	slash("forget everything")
	T.ok("another word: only a hint", #W.said("(both ask first)") == 1)
	W.fire("ADDON_ACTION_BLOCKED", W.ADDON, "Something()")
	T.ok("a blocked action: the issues page", #W.said("github.com/XNWLK/XNAH/issues") == 1, W.chat)
end)

T.scene("66 forget: with synced accounts the question says that a sync brings the prices back", function()
	local X = W.start()
	T.check("not synced: no word of it", X.ForgetPricesText():find("Sync accounts", 1, true), nil)
	X.db.sync = {}
	T.ok("synced: said", X.ForgetPricesText():find("Sync accounts brings the prices back", 1, true) ~= nil)
	T.ok("also before deleting everything", X.ForgetRealmText():find("Sync accounts brings the prices back", 1, true) ~= nil)
end)
