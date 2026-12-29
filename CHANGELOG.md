# Changelog

## v0.25.0

The price graphs have a 1 day view: every scan of the last 24 hours.

- New button "1 day" next to 7 days, 30 days, 90 days and 1 year, on an item's Overview and on the Compare page.
- Each scan is a dot, with the times along the bottom. The line comes in from the last price before those 24 hours, so
  one scan is enough to see where the price is heading.
- A /reload is enough.

## v0.24.0

A big round of fixes: failed scans no longer look finished, usual prices follow real price moves, and syncing accounts keeps the whole price history.

**Scans and prices**

- A full scan that was refused or interrupted no longer shows as done. The chat says what happened and when to try
  again. An empty or far too small answer from the server no longer marks everything as sold out.
- When a price really moves more than four times, the usual price and the graphs follow after about three days
  (before, the new price was taken for a mistake for weeks).
- "Gold listed" in Trends shows what the auction house is really worth; a few absurd listings no longer count. The
  line starts fresh with your next full scan.
- Browsing gear with random bonuses saves the lowest price and the full number listed.
- If the game gives no realm number, your prices, sales and characters stay together under one realm.
- The automatic check of stack prices needs three items that agree before it changes anything.

**Buying and the window**

- Buy cheapest now: when the price jumps, the button turns red and needs one extra press. Tick box in Settings.
- Drag the window away from the auction house and it stays where you put it ("Dock beside the auction house" in Settings
  puts it back). With a large UI scale it opens fully on the screen.
- A bag lying over XNAH's lists gets its clicks again.
- Greyed-out buttons say why they are off, right-click menus stay on the screen, and new users see the first steps.
- "Never suggest buying this" is gone: it no longer did anything.

**Your gold and crafting**

- Equal sales or purchases that arrive close together each count, once XNAH has checked that the game's mail times are
  reliable. When it is not sure, a mail counts once, never twice.
- Crafting costs no longer treat a vendor's few pieces as endless: the auction house price is used when it is known.

**Deleting data**

- `/xnah forget` and "Delete price data" delete only prices and price history. `/xnah forget all` and "Delete everything"
  delete all data of the realm. Both ask first and say what goes.

**XNAH-Sync (the separate PC program)**

- It joins the price history of all your accounts. Before, it kept the history of only one account per item, and days
  could get lost. READ ME.txt says how to bring them back from old backups.
- If it is stopped or fails, nothing is lost. With nothing new it changes nothing, and it is much faster.
- If you use it, download the new version.

A /reload is enough.

## v0.23.2

XNAH's window now sits on the same layer as the game's own windows, so your bags and other windows can come in front of it.

- Whichever window you clicked last is in front, as with the game's own windows (before, XNAH always stayed on top of
  your bags). XNAH's questions, menus and the click search still show above it.
- A /reload is enough.

## v0.23.1

The line at the top now shows how many auctions the last full scan read, next to its items.

- "Full scan 6h ago, 213k auctions, 18,550 items": a full scan reads every auction (often 200,000 or more), and many
  of them are the same item, so the items number is much smaller. Both numbers are the last full scan's own.
- A /reload is enough.

## v0.23.0

Profit per item now counts the things you craft at what it costs to make them, instead of as free.

- Your gold (Best sellers, Your items), What changed's "Your profit" and the item page: when you sell more of an item
  than you bought on the auction house, and one of your characters knows a recipe for it, those units cost their
  crafting cost on the day of each sale (materials at their prices, the cheapest way as on the Crafting page).
- Such profits have a small "*"; the row's hover shows the cost used ("799 crafted x 78s 26c each"). Best sellers
  has a new "Craft cost" column.
- Farmed or looted items still count as free; an item with a recipe nobody of yours knows too.
- The totals (Profit this week, the Overview, gold per AH hour) are unchanged: materials you bought are already counted
  there as spent. Their hovers say so.
- New tick box in Settings to switch it off ("Profit per item: count crafted items at their crafting cost").
- A /reload is enough (no new file).

## v0.22.0

Net worth is right again: auctions that sold or ended no longer count, sales are no longer saved twice, and the Sync accounts program is now its own download.

- Net worth: an auction that sold, ran out or was cancelled no longer counts (before, a sold auction counted twice:
  the gold plus the item still "listed"). Each auction keeps its end time; the sale, expired and cancelled mails take
  it off.
- A sale or purchase read once before the buyer's name loaded and once after is now saved once.
- The all-characters net worth line is worked out from each character's own points, so every account shows the same.
- A one-time cleanup at the first login (and after Sync accounts or Load data): sales and purchases saved twice are
  removed (only sure doubles), net worth points that counted ended auctions are lowered, and the all-characters line
  is rebuilt. A chat line says what changed.
- Sync accounts: new download `XNAH-Sync-x.y.z.zip` with every release, everything inside; only Node.js is needed.
  It asks once for the game's folder when it is not in the usual place.
- **Restart the game fully** (a new file).

## v0.21.0

New "Track ingredients" button: put every ingredient of a recipe on your tracked list in one click.

- On an item's Crafting page, beside the recipe picker, and in the item's right-click menu (only for items a recipe
  makes). It works on the recipe shown.
- Every ingredient goes at the end of your tracked list. An ingredient you could craft yourself brings its own
  materials right after it (as deep as XNAH's crafting cost goes, transmutes included), so you can compare buying it
  against making it.
- Items you already track stay where they are; vendor items are left out. A chat line says what was added, e.g.
  "Tracked 9 ingredients of Sageblade (5 were already tracked, 1 vendor item left out)."
- A /reload is enough (no new file).

## v0.20.0

XNAH runs lighter: smoother full scans, less memory, a faster login and a smaller saved file, with no data lost.

- Full scan: every step of the scan now works at most a few milliseconds a frame, so the game no longer stutters
  while a scan is saved.
- Browsing the auction house: each listing is recorded once. Before, scrolling the list recorded the earlier rows
  again and counted them more than once in the day's numbers.
- After a browse, an item search or a vendor visit only the items with new prices are worked out again; the Trends
  pages wait for a full scan or a new day.
- Memory: about 4 minutes after the window closes XNAH lets go of the Market list and its caches (from about 45 MB
  down to about 7 MB in a test with a big realm); they are worked out again when you open it.
- Login: the clean-up of old random-bonus records runs only after an update, Sync accounts or Load data, not at every
  login. Bag changes, crafting windows and gold changes do less work.
- The saved file is about 20% smaller: prices are stored in a shorter form when you log out, read back exactly the
  same. A file saved by this version cannot be read by an older XNAH. Save data files keep the old form.
- **Restart the game fully** (a new file).

## v0.19.0

The Trends pages can now leave out items that hardly trade: junk nobody buys, or a pricey item that just sits there.

- New tick box "Filter out slow items: under [10] gold traded a day", in a second row under the item picker, on at
  first. Gold traded a day = the item's usual price x how many sell a day, from your full scans (and your own sales).
- An item is left out only when XNAH is sure it is slow; new items and items seen in too few full scans stay in.
- Market index, Item groups and What changed leave slow items out and say how many; Your tracked items always shows
  everything.
- The note on the right of the picker now says what is actually left out (it said "Showing every item" even while a
  tick box was filtering).
- The Trends pages are a little shorter to make room for the second row.
- A /reload is enough (no new file).

## v0.18.0

Two new tick boxes above the Trends pages: leave the trash greens out, and see Wrath and Protection items by their bonus alone.

- Trends: new tick box "Filter out trash greens" (on at first). On, green weapons and armour are left out except "of
  ... Wrath" and "of ... Protection" items. Off, every green item counts again. Green trade goods and recipes always
  stay in; Your tracked items is never filtered.
- The Settings tick box is now "Trends: leave out grey items and white gear"; the green part moved to the new box. If
  you had the old filter off, the greens stay in.
- Trends: new tick box "Shorten names" (on at first). Wrath and Protection items show as "... of Shadow Wrath" in
  What changed (its three lists and Your tracked items) and the Item groups movers. Hover a row for the full name;
  copied lists keep full names. Items without such a bonus keep their whole name.
- Sorting by item name keeps the items of one bonus together.
- The "left out" lines name each part, e.g. "2 grey items and white gear left out, 5 trash greens left out".
- A /reload is enough (no new file).

## v0.17.0

Trends can show only the items of one category and level range, What changed gets a wide table of your tracked items, XNAH's lines on item tooltips wait until you hold Alt, and Save data / Load data work by parts.

Trends:

- New row above the Trends pages to pick which items count: "Items:" with "All categories", a class (with how many
  items) or one of its types, and "Required level" from / to, like the auction house's own level filter.
- "Include items with no level" is on at first, so cloth, herbs, ore and other items without a required level stay
  in. Clear goes back to every item. A note on the right says what is shown.
- The Market index, Item groups and What changed follow the picker, together with the smart filter, and say how many
  items it left out. The Auction house size page counts whole scans, so the picker does not apply there.
- The picker is remembered.

What changed:

- The Flooded, New on the auction house and Back on the auction house lists are gone.
- New wide table "Your tracked items" under the other lists: price now, usual price, vs usual %, the change in the
  period picked and over 7 and 30 days, the 7-day line, listed now and usually listed, sells a day and your profit.
- It is in your own order until you sort by a column; the "Your order" button goes back. It always shows every
  tracked item (the picker and the smart filter don't apply). A click shows the item in XNAH and searches it in the
  auction house.

Item tooltips:

- XNAH's lines on item tooltips now show only while you hold Alt. Pressing or letting go of Alt while a tooltip is up
  updates it.
- New setting in Settings, Item tooltips: "Item tooltips: show XNAH's lines" - Only while Alt is held (at first),
  Always or Never.
- Alt-click to show an item in XNAH now takes the left button only, so Alt + right-click stays the game's.

Save data / Load data by parts:

- The Your data window's Back up part has a tick box for each part, with its size: prices and price history, tracked
  items and lists, your sales and buys, characters and gold, recipes and vendor prices, notes on graphs, settings.
  The ticks are remembered.
- Save data puts only the ticked parts into a file of its own, XNAH_Backup.lua, next to XNAH.lua. Your data is never
  changed by it.
- Load data now works in the game: put a XNAH_Backup.lua you got into your SavedVariables folder with the game
  closed, start the game, then Load data and Open the file. It shows who saved it, when, with which version and what
  it holds.
- Each part you tick replaces yours; everything else stays. Parts kept per realm are loaded only for the realms in
  the file. The file stays where it is.
- A whole XNAH.lua (from Save data of 0.15 or 0.16) can still be put in place by hand as before.

Install:

- The zip now holds two folders, XNAH and XNAH_Backup (a tiny helper that is only loaded when you use Save data or
  Load data). Install both, then restart the game fully: a /reload doesn't see a new folder.

## v0.16.0

Find an item anywhere in XNAH and the auction house finds it too: a click on an item in XNAH's lists now also searches it in the game's auction house, and every item page has a Search AH button.

- A click on an item in the Market list, the Trends lists (What changed, Item groups), the Compare, Crafting and
  Moves with lists and the Your gold lists (Best sellers, Recent, Your items, flips, your bags) shows it in XNAH and
  searches it in the auction house while it is open, like the tracked list. From one of the game's item pages it goes
  back to the list and searches. No second search when the game already shows the item. In combat a click only shows
  the item.
- New "Search AH" button on every item page, next to Buy cheapest now: it searches the item shown any time the
  auction house is open (also from the game's item page). Handy after the Find box, Alt-click or a chat link, which
  only show the item.
- "of ... Wrath" and "of ... Protection" items are searched by their full name, and a double-click in the tracked
  list opens that exact bonus's page. If the full name finds nothing, XNAH searches the item without the bonus and
  says so in chat.
- Fixed: a double-click on a Market row no longer also picks the tracked item that ends up under the mouse.
- The setting is now called "Clicking an item in XNAH searches it in the auction house" (on at first; untick it for
  the old way). /xnah dc also checks the new lists and the Search AH button.

- A /reload is enough this time (no new file).

## v0.15.0

Trends leaves out the items that only make noise, gear "of ... Wrath" and "of ... Protection" gets prices of its own, and the new Save data / Load data puts all of XNAH's data into one file you can copy.

Trends:

- The Market index, Item groups and What changed now leave out grey items, white weapons and armour, and green
  weapons and armour, except green gear "of ... Wrath" and "of ... Protection". White and green trade goods, cloth,
  ore, herbs, leather, potions, recipes and everything blue and better stay in.
- Each of those pages says how many items were left out. An item the game has not loaded yet is kept until its
  quality is known. The Auction house size page is unchanged.
- New setting "Trends: leave out grey items, white gear and green gear except Wrath and Protection", on at first.
  Untick it to see every item again.

Gear with random bonuses:

- Only "of ... Wrath" and "of ... Protection" items get prices of their own, everywhere: the full scan, the auction
  house's lists and searches, mails and sales, your bags, tooltips and Alt-click. Every other bonus (of the Bear, of
  the Bandit ...) is counted with the plain item, which now shows the item's own name instead of one bonus's name.
- Before, the full scan mixed all bonuses of an item into one price, under the name of one random bonus.
- Buy cheapest now and the live prices now work for a Wrath or Protection item. A search of one bonus now files its
  prices under that bonus.
- Items that showed up without a name get it once the game sends it.
- A one-time cleanup of your saved data at login: the short-lived records of the other bonuses are removed (anything
  that pointed at them, such as tracked items or your sales, now points at the plain item), plain items get their real
  name back, and Wrath and Protection items without a name get one. That can take a few logins while the game loads
  the names. /xnah debug shows what was done.
- Old price history of an item whose bonuses were mixed stays mixed: it can't be split afterwards.

Save data / Load data:

- New Save data and Load data buttons at the bottom of the Your data window, also /xnah save and /xnah load.
- Save data asks first, then reloads the game's interface so the game writes all of XNAH's data to its file. A window
  then shows where the file is, with a line you can copy:
  `World of Warcraft\_forever_\WTF\Account\<your account name>\SavedVariables\XNAH.lua`
- Load data shows step by step how to put a saved file in place with the game closed, so XNAH has exactly the data in
  that file: to go back to a backup, or to carry on on another computer.
- The first start with a file copied right after Save data says which data was loaded. The Your data window shows when
  you last saved.
- Not in the file: key bindings.

- The new file needs a full game restart after updating, not just /reload.

## v0.14.0

Your profit now takes off the deposits you lose when an auction of yours expires or you cancel it.

- When you put up an auction, XNAH notes its deposit from your gold going down at that moment. It only watches your
  gold and changes nothing in the game, so this counts auctions put up from this version on.
- When the deposit can't be told apart (a purchase or a cancel at the same moment, or several auctions at once that
  don't pair up with the gold going down), it is left out. XNAH never guesses it.
- When an auction comes back by mail, expired or cancelled, its deposit counts as lost on that day. A stack that
  partly sold loses only the deposit of the part that did not sell.
- Your gold, Overview: a new "Deposits lost" line in the totals, an orange third line on the daily graph when any
  were lost, and the deposits lost in the week bars' hover, Profit this week and Profit 4 weeks.
- Your items: a new "Deposits lost" column. On an item's page, the Your profit box has a "Deposits lost" row.
- Recent: expired and cancelled rows show the deposit lost as a minus amount. Gold over time: the weekly profit
  takes the deposits lost off too.
- The "Your sales and buys" export has rows "Deposit lost (expired)" and "Deposit lost (cancelled)".
- Flips are unchanged: still a purchase and its sale.
- Not counted: the extra charge for cancelling an auction that has a bid.
- Fixed: an expired or cancelled mail with several stacks of the item (for example 60 ore coming back as 3 x 20) now
  counts all of them, not only the first stack.
- /xnah debug shows a "deposit noted" line each time XNAH notes a deposit.

## v0.13.0

A click on a tracked item now searches it in the auction house, and a double-click opens its page there.

- While the auction house is open, a click on an item in XNAH's tracked list shows it in XNAH as before and also
  searches it in the auction house right away, with no chat line. On another item's page in the auction house, the
  click takes it back to its list with the new search.
- A double-click opens the item's own page in the auction house, with all its auctions and the Back button. When the
  auction house is slow to answer, nothing opens by itself: click the item once more after the answer is in (a chat
  line says so the first time).
- When the auction house already shows the item, in its list or on the item's page, a click only picks it in XNAH and
  does not search it again. The same while the search from your last click is still waiting for its answer.
- New setting "Clicking a tracked item searches it in the auction house", on at first. Off brings back the old way: a
  double-click searches the item, and the next click opens its page.
- The tracked list's column titles stay on one line: "7 days" no longer breaks onto two lines. Its column is a little
  wider, the Item column a little narrower.
- Settings: a few tick boxes moved a little to make room for the new one.
- /xnah dc also shows the new setting and what a click would do now; /xnah dc on prints a line for each click and
  double-click.

## v0.12.3

A fix for the double-click on a tracked item, which still went the old way in v0.12.2.

- Fixed: the double-click on a tracked item went the old way because XNAH's window always comes to the front of its
  screen layer, so the invisible search button lay under the row instead of over it. The button now sits one layer
  higher, so the double-click should press the auction house's own Search, and the next click should open the item's
  own page there.
- The button steps aside for XNAH's own menus and dialogs and for the game's pop-up boxes, so those keep their clicks.
  The mouse wheel over the list still scrolls it.
- /xnah dc now also tells what the game had under the mouse at each double-click, and /xnah dc on adds it to each
  double-click's line.

## v0.12.2

The double-click on a tracked item is still being worked on; this version adds a check that shows what happens.

- The double-click on a tracked item is still being worked on. In the game it still goes the old way: the auction
  house's list fills, but on an item's page the name only goes into the search box for Enter.
- New chat command /xnah dc: lists what XNAH sees of the double-click, for a screenshot when something goes wrong.
  /xnah dc on adds a chat line for each double-click (which way it went and why); /xnah dc off stops them.
- After a double-click has searched an item and the auction house's list shows it, the next click on the item in
  XNAH's list (within a minute) is meant to open the item's own page there, with all its auctions and the Back button.
  A chat line says so the first time.
- When the list already shows the item, a double-click is meant to open its page at once; when that page is already
  open, a double-click leaves it as it is.
- The invisible button that catches the double-click now stays over the row under the mouse the whole time the
  auction house is open. Even so, the row below it still gets the clicks: that is what is being worked on.
- Not handled yet: the list shows the item in several rows (for example different item levels), its row is scrolled
  out of sight in the list, or you are in combat. There a double-click searches the item, or puts its name in the
  search box, as before.

## v0.12.1

Double-clicking a tracked item now really searches it in the game's auction house.

- Fixed: double-clicking a tracked item while the auction house is open now really searches it. XNAH presses the
  auction house's own Search button for you, in the safe way the game allows: a game-approved button that lies over
  the row under the mouse. So it also works from an item's page in the auction house. The game searches inside the
  category picked on its left, as when you press Search yourself.
- Why it did not search in v0.12.0: the first click of the double-click made XNAH look the item up at once, and the
  search from the second click came right behind it. Now XNAH's own look-up waits half a second after a click, and
  after a double-click it waits for the auction house's answer.
- "Search on the auction house now" in the right-click menu also waits for that answer before XNAH's own look-up.
- In combat the game does not let this kind of button change, so there a double-click works the v0.12.0 way: XNAH
  asks the server itself on the auction house's list, and elsewhere puts the name in the search box for Enter.
- When a search cannot run, XNAH now says why in chat instead of doing nothing.
- The new file needs a full game restart after updating, not just /reload.

## v0.12.0

Double-click a tracked item to search it in the game's auction house again, and drag your tracked items into your own order.

- Items, tracked list: double-clicking an item (or "Search on the auction house now" in its right-click menu) searches
  it in the game's auction house again, when the auction house shows its list of items. XNAH asks the server itself,
  with your filters and level range, over every category, and the game's own list fills in.
- On an item's page in the auction house, the name goes into the search box and you press Enter.
- The bank stays safe: XNAH still presses none of the game's buttons and changes nothing in its window. If the server
  is busy, XNAH waits up to 3 seconds, then asks you to press Enter.
- Items: drag your tracked items up or down to put them in your own order. It is kept after /reload and on every
  character of the account. A line shows where an item will land, and the list scrolls when you drag near its top or
  bottom. New items go at the end.
- The new "Your order" button above the list goes back to your order after sorting by a column. Dragging while the
  list is sorted keeps the order you see and continues from there.

## v0.11.0

Your own notes on the graphs, a usual price range, a page of items that move together, a window for your data, and a much faster Market view.

- Items, tracked list: each row has a small line of the price over the last 7 days - green when the price went up,
  red when it went down, grey when it stayed about the same. Click the "7 days" title to sort by the biggest rise.
  Settings can hide the lines.
- Your own notes on the graphs: right-click a graph to add a note for that day ("patch", "new raid opened"). Every
  graph over time shows it as a thin line; point at the line to read it, right-click it to change or remove it. Notes
  are kept per realm (up to 200, one a day) and Sync accounts carries them between your accounts.
- Usual range, on the item's price graph and on Compare (as prices): a soft band that shows where the price usually
  sat in the 30 days up to each day (the middle half of its day prices, the same days as the usual price). A price
  well over it gets a red dot, well under it a green dot. Click "Usual range" to hide or show it.
- Items, new page Moves with: the items whose prices went up and down on the same days as the picked item (ore and
  its bars, a herb and its potion), and the ones that moved the opposite way, over the last 30 or 90 days.
- Moves with says how closely in words (Very closely, Closely, A bit, Opposite); point at a row for the number and
  the days it is based on. The ups and downs of the whole auction house are taken out first, and items with only a
  few listed are left out. Click an item to show it; "+ Compare" puts it on the Compare graph. It reminds you that
  moving together does not prove one causes the other, and warns you while there are only a few weeks of prices.
- New Your data window (Settings: "Your data ...", or /xnah data). It shows when the last full scan and the last scan
  of your tracked items ran; how many items, scans and sales are kept; how big your saved data is in all and per
  part, and which items take the most room; and how many items were not seen for 30, 60, 90 or 180 days.
- Your data, Slim down: removes items not seen for 30, 60, 90, 180 or 365 days. It first tells you how many and how
  much room that frees, and asks inside the window. It never removes tracked, compared, traded or owned items, or the
  item shown now. The saved file gets smaller at the next /reload or logout.
- Your data, Export: copies an item's daily prices, your sales and buys, your characters' gold over time or your
  tracked list, ready to paste into a spreadsheet. Columns are split by tabs, prices are in gold with a decimal point,
  and you can pick the last 30 days, 90 days or everything. A very long list keeps the newest rows and says so.
- Market: much faster on a big auction house. Sorting by a column, the filter buttons and the search no longer make
  the game hitch: the work is spread over a few frames ("Sorting..." shows meanwhile), and a column sorted once is
  kept, so going back to it or flipping its direction is instant. The small 7-day lines in the Market list are drawn
  a moment after the rows.
- Point at a column title to see what it means, now also in Market, the tracked list, the older Your gold pages
  (Overview flips, Best sellers, Recent, Characters, Your bags) and the list of scans in Settings; also on the Market
  All and Quality buttons and the search box.
- Fixed: the dates of some sales and buys read from auction mails showed as "?" on the Your gold Recent page (and
  could break the trade dots on the item's graph), because their time had a fraction of a second. New mail times are
  saved in whole seconds.
- Fixed: the Market list's empty text still pointed to a bar that is no longer there.

## v0.10.0

More numbers: a new Trends view for the whole auction house, and more pages for one item and for your own gold.

- Opportunities is gone. In its place is the new Trends view, with four pages.
- Trends, Market index: one line that shows whether prices on the whole auction house go up or down, like a stock
  index (100 = the prices at the start of the period), plus a line for each item group (cloth, herbs, armor ...)
  that you can switch on and off. Over 7 days, 30 days, 90 days or a year.
- Trends, Item groups: a table of every item group - how many items, units and gold are listed now, how its prices
  moved over 7 and 30 days and how the number listed changed in 7 days. Click a group for its line and the items in
  it that rose and fell the most.
- Trends, Auction house size: the gold listed, the number of auctions, different items and units over time, and on
  which weekdays and at which hours the auction house is fullest. It comes from your full scans.
- Trends, What changed: since your last visit to this page, the last day or the last 7 days - the biggest risers and
  fallers, what sold out, what is flooded, what is new and what is back on the market. Click a row to see the item.
- Items: the picked item now has five pages, with Buy cheapest now above every page.
- Items, Overview: as before, but the best time to sell is now a small weekday x time-of-day grid (green = cheaper,
  red = dearer). Click it for the Patterns page.
- Items, Patterns: a big grid of the 7 weekdays x 6 times of the day (server time) that shows when the item is cheap
  or dear (Price) and when it is scarce or plentiful (Supply); how jumpy its price is (the month's low and high, and
  where today sits); about how many sell a day and how much gold that is.
- Items, Compare: the item and up to 4 more on one graph (ore against bars, a herb against its potion), as prices or
  as % change from the start, with each one's price now and its change over 7 and 30 days.
- Items, Sellers: how many sellers it has over time, how much of it the biggest seller holds, how often the price
  gets cut, and who sells it right now.
- Items, Crafting: what crafting it cost on each day against what it sold for after the auction house cut, the margin
  over time, and the recipes that use it, each with its margin now.
- Your gold, two new pages. Gold over time: the gold of each character and of all of them together, your net worth
  and profit per week. Your items: per item what you sold and bought, average prices, total profit and profit of
  one, time to sell (from putting an auction up to its sale) and sell-through (how much of what you put up sold).
- In the new tables, point at a column title to see what it means.
- Fixed: the bank could open empty, with a message that XNAH was blocked from an action, after the XNAH window had
  been open at the auction house. XNAH now stays out of the auction house window's own code. Because of that,
  double-clicking a tracked item now puts its name in the auction house search box (press Enter there to search)
  instead of opening its listings.
- If the game ever blocks XNAH from something, a red line in chat says what was blocked, so it can be fixed.
- Good to know: the Patterns grid starts from the scans of the last 7 days and gets better with every day of scans.
  Seller numbers come only from searches of that one item (Scan tracked, or picking the item in the game's auction
  house): the full scan of the whole auction house gives no seller names. Time to sell fills in only for auctions you
  put up from now on - XNAH learns them from your auctions list, so open the auction house's Auctions tab now and
  then. Full scans made by older versions did not save the gold listed or the units, so those two start now.
  Your saved data grows only a little. The old Opportunities settings are cleaned up once.

## v0.9.0

XNAH is now an analytics addon: it shows the numbers, and you buy and sell with the game's own auction house.

- One big window. It opens beside the game's auction house (Settings: Open with the auction house) and makes itself
  smaller if it does not fit; /xnah, the minimap button or the key open it anywhere. Views: Items, Market, Your gold,
  Opportunities; Full scan, Scan tracked, Find and Settings in its header.
- Items: your tracked items on the left (your watch list), with an "Add an item" box. On the right everything about the
  picked item: 12 numbers (hover one for what it means), a big graph (7 days, 30 days, 90 days, 1 year, your own sales
  and buys as dots), what is listed right now by price, the best day and hour to sell, crafting cost and your own
  trades, sellers, price walls and disenchant value. Picking an item in the game's auction house shows it here.
  Double-click an item in the list to show it in the game's auction house window.
- Buy cheapest now: one press buys one of the cheapest that is not yours, with no "are you sure" box - the button
  shows the exact price. Stackable trade goods take two presses (the first asks the server for the exact price, the
  second buys), with a How many box. It searches again after each buy, so you can keep pressing.
- Market: every item seen, with filters (rising, falling, short supply, flooded, tracked, listed now, can be crafted).
- Your gold: gold and profit today, this week and over 4 weeks, gold per auction house hour, net worth, income against
  spending, profit per week, best flips, best sellers, recent trades, your characters.
- Opportunities: a read-only list of items far under their usual price, vendor flips, items under vendor or
  disenchant value, prices worth resetting and items with few sellers.
- Removed: Home, the Next step key, the Buy, Sell and Crafting tabs, buy ideas, shopping lists, the sniper, price
  alerts, posting and the cancel scan, the crafting queue, Open all auction mail, the guide, the small panel and the bar
  at the auction house window. Their saved data is cleaned up once; your prices, history, tracked items, sales and
  characters are kept. Sales are still recorded from the auction house mails when you open your mailbox.

## v0.8.1

- Fixed: items that are sold in stacks but are not trade goods (for example Lower Map Fragment) were read 40 times too
  cheap. The game's price on such an auction is the price of ONE item, also when the auction is a stack of 40; XNAH
  divided it by the stack size. Now fixed everywhere: recorded prices, "% usual" in the game's list, the sniper and
  price alerts, shopping list costs, the undercut check of your own auctions, and buying - the max price is compared
  with the real price of one, and the Buy button shows what the whole stack costs ("Buy 40 for 19g 99s 60c").
- What a purchase cost is now taken from the gold that really went.
- Prices recorded wrongly before fix themselves with the next scan or search of the item.

## v0.8.0

- Deals and Buy are one tab: 8 tabs became 7 (Home, Market, Item, Buy, Sell, Crafting, Gold). Best buys shows
  everything worth buying in one list - your shopping lists, your crafting queue's materials and watched items under
  your price first, then what the ideas found - with why, profit, sales speed, risk and a Buy button in each row.
  Sell ideas moved to the Sell tab, Make ideas to the Crafting tab, Adjust ideas to the Buy tab.
- One key for everything: the Next step key (key bindings, AddOns, XNAH) does whatever comes next where you are, one
  step per press - craft the next recipe of your queue at the profession window, take the next auction house mail at
  a mailbox, and at the auction house finish a purchase, cancel an undercut auction, post the next ticked item, then
  buy your shopping lists, queue materials and the best buys. The bar on the auction house window does the same.
  Mail is still only taken when you press.
- Home is a Today checklist: scan, take your mail, cancel undercut auctions, post, buy, craft - a green tick for each
  step done, the next one lit, and one big Next step button.
- Shopping lists: Keep in stock - keep N of an item, counting what all your characters own (and what you bought that
  is still in the mail), and only buy the rest.
- Price alerts: right-click an item (or the button on its Item page) and type the most you would pay. Any scan or
  search that finds it at or under that price gives a chat line and a sound, and puts it in the sniper's hits to buy
  with a click. Works with the sniper off; never buys by itself.
- Welcome back: at login after a while, a chat line with how many of your auctions ran out and the gold waiting in
  your mailboxes; at the mailbox, what sold, came back or was bought since you were last there. (Settings: Welcome
  back lines.)
- Best day to sell: the day of the week an item usually sells for most, from its daily prices (needs 3 weeks; a
  rising or falling price does not count as a good day). On the Item page, in tooltips and on the Sell tab.
- Crafting queue: its materials show up as buys at a price that keeps the recipe profitable, and what the queue still
  needs is not posted.

## v0.7.3

- Fixed: prices seemed wiped after an update. Right at login the game sometimes does not know the realm yet, and XNAH
  filed new scans under a blank realm name, so the history looked empty. It never uses a blank name now (the realm of
  last time, else the one with the newest scan), asks the game again a moment later, and joins the data filed under
  blank names back in at your next login.
- When two sets of prices are joined, both histories of every item are kept (before, only the copy with the newest
  price was kept).
- New setting "All my characters are on one realm" (on): one set of prices whatever realm number the game gives (it
  is not always the same); prices kept under other realm numbers are joined in.
- Installing with tools/install.ps1 first backs up XNAH's saved data of every account (private/backups, the last 15).

## v0.7.2

- One auction house for both factions: on Forever, Alliance and Horde share the auction house, so XNAH now keeps one
  set of prices per realm. At your next login it joins the data it kept per faction (prices, sales, scans, characters,
  daily gold, auction house time); the Gold page and Home count the characters of both factions.

## v0.7.1

- Fixed: the Open all auction mail bar stayed on screen after walking away from the mailbox. It now belongs to the
  game's mail window and closes with it. (Mail is still only taken when you press the button - never by itself.)

## v0.7.0

- The simple window is gone again: the full window is the one window, made simpler. 12 tabs became 8 - Home, Market,
  Item, Deals, Buy, Sell, Crafting, Gold - and Settings opens from a button in the title bar.
- Market takes in Trends: Rising / Falling filters, a small 7-day price line in each row, Sells a day.
- Deals takes in Strategies: one list of everything worth buying, best first, with the idea that found it, why, and a
  Buy button in each row; Sell ideas, Make ideas, and Adjust ideas for the numbers.
- Buying: one Buy button everywhere (check the price, buy, confirm for stackable things), Best buys on the Buy tab, and
  a Next buy key that steps through them.
- Selling: the Sell tab opens on Worth posting - undercut auctions first, then everything worth posting, ticked (untick
  to keep; remembered); Post next (or the one-key routine key) does one step per press. Your auctions are checked by
  themselves when the auction house opens. The separate sell list is gone.
- Item page: ten plain numbers instead of nineteen, with a fair price to buy and a fair price to sell (also drawn on the
  graph); Buy, Search and one Watch list menu; More numbers shows the rest.
- Gold (Ledger and Wealth joined): profit per week, your best and worst flips, gold per hour of auction house time.
- Mailbox: Open all auction mail.
- Removed: guild price sharing, the price export, the market shape rows.
- Silly prices are judged per day (a day with many scans no longer outweighs the others).

## v0.6.0

- New simple window (what /xnah opens now): your gold on top, a list on the left, the picked line on the right with
  the item's price graph, one sentence what to do, one sentence why and one big button that does it (+ Skip).
  Pages: To do (the best things to do now: buys, sells, mail, expired items, cooldown crafts, the crafting queue, a
  scan), Buy (check the price, buy, confirm), Sell (cancel undercut auctions, post, vendor, junk), Trends (prices going
  up or down) and Wealth (all your gold over time, each character, best sellers). More opens the full window, which
  has a Simple view button back; a tick box on its Scan page chooses which window /xnah opens.
- Silly prices are left out: a price more than 4 times above or below an item's typical price no longer goes into
  its history, averages and graph (three scans in a row: a real change). This also cleans prices saved before.
- Right-click any item: Never suggest buying this (the Scan page lists them to allow them again). Grey items are never
  suggested as buys to sell again.
- Item names in the simple window's lists are in their rarity colour.

## v0.5.1

- Fixed: crafts with a waiting time (transmutes, Mooncloth) counted as a way to get their materials. The elemental
  transmutes go round in a circle, so every essence looked as cheap as the cheapest one and Cooldown crafts showed
  false profits (Water to Undeath). Materials are now never counted as made by such a craft.
- Fixed: in the game's list of stackable goods, "% usual" covered the quantity; it now sits right after the price.

## v0.5.0

- New Home page (the first tab): your gold and sales today and this week, net worth, the last scan, and what to do
  today - expired and undercut auctions, deals, strategy finds, watched items under your price, the crafting queue -
  with one button per job. Opens first each session (can be turned off).
- In the game's auction house window: a panel beside it with XNAH's numbers and a 30-day graph for the item you pick
  (or pick to post), with watch list and max price buttons; extra columns "% usual" and "a day" in its lists.
- One-key routine (Sell page): each press of one key (or of Next step) does the next step - cancel an undercut
  auction, then post the items of your sell list at the suggested price. Set the key under AddOns, XNAH.
- Item graph: your own sales and buys as dots, Compare (a second item on the same graph), and Best time (price by
  weekday and hour of the day, and when your sales did best).
- Quick search: a Find box in the title bar for any item or recipe; Alt-click an item in your bags, chat or loot to
  open its page.
- Window: drag the corner (or /xnah size 120) to make it bigger or smaller; lists remember their sorting, the Market
  page its search and filters; right-click a column title to copy the list as text.
- Four new strategies: Recipes worth learning, Cooldown crafts, What to farm, Stock up at a low.

## v0.4.0

- Every crafting recipe of WoW Forever is built in (2,245 recipes, 13 professions with Rogue poisons), also ones none
  of your characters has. Crafting costs, the Crafting page, the queue and the "Can be crafted" filter use them all;
  "Only recipes my characters know" narrows the lists to yours. The posting floor still uses only recipes from your
  profession windows.
- Item page, Used in: every recipe the item goes into, in a list that scrolls. Hover one to see the whole recipe:
  profession and skill-up levels, who knows it, each reagent with its price, the cost, what it sells for and the profit.
  Click it to open what it makes.
- Item names show even for items the game has not loaded yet.

## v0.3.3

- "Search on the auction house" (item page and the right-click menu) also shows the item in the game's own auction
  house window: the Buy tab, the item's name in its search box and the item's listings, ready to buy.
- The message about joined server shards now comes a few seconds after login, so it is not lost among the others.

## v0.3.2

- Smoother game, especially with several game windows open: the listings of the last full scan (kept for sales speed
  and strategies) are packed small a few seconds after the scan, and item names and rarity are checked with the game
  once per item instead of at every login.
- New /xnah perf: how much memory XNAH uses, what it is doing, and how much time it took in the last minute.

## v0.3.1

- Fixed: on WoW Forever the game reports the server shard you landed on as the realm name, and it changes between
  logins - prices were kept apart per shard. XNAH now uses the realm number, and at your next login it joins the data
  of every shard into one realm (newest price of each item; characters, sales and scans along with them).
- Sync accounts: keeps the last 10 backups; a watcher (tools/sync-watch.js) can sync by itself after the game closes,
  for those who want that.

## v0.3.0

- New Strategies page: ready-made ways to make gold, each with its own numbers to adjust, the items it finds right now
  (what to do, target price, profit, risk and why), and buttons to search them, put them on a shopping list or snipe
  them. Items a strategy finds can be marked on their tooltips.
- A guide to every page: opens by itself the first time, and any time with the Guide button or /xnah guide.
- Fixed: rare and epic items could show with a white name (the full scan gave the wrong quality for items the game had
  not loaded yet). XNAH now asks the game for each item's quality.
- Scroll bars on every list (drag them, click above or below, or use the mouse wheel).
- All your WoW accounts in one place: "Sync accounts" (in the XNAH folder, run on your PC with the game closed) joins
  the characters, sales and newest prices of every account on the PC, so the Wealth page shows all your characters.

## v0.2.0

New pages: Sell, Buy, Ledger, Wealth. All ten tabs now fit the window.

- Fixed: item names were missing after a full scan (most items are not loaded by the game yet). Names now come from the
  item links and the rest load in the background.
- Price check: XNAH finds out by itself whether the full scan gives the price of a whole stack or of one item (from the
  first stackable item you search), switches if needed and tells you.
- Sales ledger: reads your auction house mails (sold, bought, expired, cancelled) - income, spending, the auction house
  cut, profit per item, sell-through, a graph per day.
- Net worth: gold, bags, bank, mail and auctions of every character, valued at market prices, with a graph; for your
  bags: sell it on the auction house or to a vendor.
- Sell page: suggested prices by rules (undercut, never under a floor such as the crafting cost, never over a ceiling),
  per-item rules, deposits, one post per click; a cancel scan that finds your undercut auctions.
- Buy page: shopping lists with a max price each (buys the cheapest offers up to the number you need, a click per
  purchase) and the sniper (watches the items you gave a max price, sound and flash when one is listed under it).
- Sales speed: how many of an item sell per day, estimated from two full scans in a row (and your own sales); the best
  hours to post.
- Disenchant value of green, blue and purple gear, and a Deals view of gear listed under it.
- Market shape: walls of listings, reset chances (buy the cheap ones, relist), how many sellers an item has.
- Crafting queue: keep N in stock or craft N times; materials still to buy (to a shopping list); a Craft next button.
- Guild price sharing: XNAH users in your guild share their newest scan; export of prices as text.
- Market page: sold per day column. Item page: sells per day, disenchant value, your trades, market shape, max price
  and shopping list buttons. Tooltip: sells per day, your trades, disenchant value.

## v0.1.0

First version.

- Full scan of the auction house, read in small slices so the game never stalls; items that were not seen count as
  sold out. Prices are also recorded from everything the auction house shows you, and the watch list can be scanned
  any time.
- Price history per item (every scan for 7 days, a day summary for 60 days, then one per week for a year), market value, 3 / 7 / 30-day averages,
  trend, day-to-day spread, supply against its average.
- Window with Market, Item (numbers, graph, ways to make gold with it, crafting), Deals, Crafting, Trends and
  Scan & settings pages.
- Vendor prices: what vendors pay (from the game) and what they sell (recorded when you visit them).
- Crafting costs and profits from every profession window you open.
- Tooltip lines on every item; minimap button; a small bar on the auction house window; key binding.
