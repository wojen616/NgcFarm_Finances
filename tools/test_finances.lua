-- NgcFinances tests: balances, attribution, transfers, migration, reports. Run: python3 -m unittest tools/test_finances.py
local H = dofile(ROOT .. '/tools/harness.lua')
local test = H.test

local function A() return {guid = 'Player-1-0A', name = 'Ada', surname = 'Stone', realm = '', money = 1000000, class = 'WARRIOR'} end
local function B() return {guid = 'Player-1-0B', name = 'Ada', surname = 'Bank', realm = '', money = 50000, class = 'MAGE'} end
local function txs(ns) return ns.C.DB().tx end
local function last(ns) local t = txs(ns); return t[#t] end
local function count(ns, pred) local n = 0; for _, tx in ipairs(txs(ns)) do if pred(tx) then n = n + 1 end end; return n end
local function money(ns) return ns.C.DB().chars end
local function overview(ns, f)
    ns.R.ResetFilter(); ns.R.Invalidate()
    local filter = ns.R.Filter()
    for k, v in pairs(f or {}) do filter[k] = v end
    filter.chars = (f and f.chars) or 'all'
    filter.realm = (f and f.realm) or 'current'
    return ns.R.Overview(filter)
end

test('first login is a starting state, not income', function()
    local a = A()
    local ns = H.session(a)
    local C = ns.C
    assert(#txs(ns) == 1 and last(ns).k == 'init' and last(ns).a == 1000000)
    local r = overview(ns, {period = 'today'})
    assert(r.income == 0 and r.expense == 0 and r.net == 0, 'no income from the first balance')
    assert(r.gold.on == 1000000 and r.gold.total == 1000000)
    -- relog with the same money: nothing new
    H.wait(60); ns = H.session(a)
    assert(#txs(ns) == 1, 'no second start')
    -- money changed while not tracked: an adjustment, not income
    H.wait(60); a.money = 1200000; ns = H.session(a)
    assert(last(ns).k == 'adj' and last(ns).a == 200000)
    r = overview(ns, {period = 'today'})
    assert(r.income == 0 and r.adjust == 200000 and r.gold.on == 1200000)
end)

test('expense on A is visible on B after relog', function()
    local a, b = A(), B()
    local ns = H.session(a)
    H.fire('MERCHANT_SHOW')
    H.addMoney(-1000000 + 900000)          -- spend 10g at a vendor
    assert(last(ns).cat == 'purchase' and last(ns).a == -100000)
    H.fire('MERCHANT_CLOSED')
    H.wait(30)
    ns = H.session(b)
    local r = overview(ns, {period = 'today'})
    assert(r.gold.on == 900000 + 50000, 'account balance = sum of last known balances: ' .. r.gold.on)
    assert(r.expense == -100000 and r.income == 0, 'A spending shown on B')
    local rows = r.gold.rows
    assert(#rows == 2)
    local live = 0
    for _, row in ipairs(rows) do if row.live then live = live + 1; assert(row.id == b.guid) end end
    assert(live == 1, 'only B is live')
    -- History of A from B
    local list = ns.R.History({char = a.guid})
    assert(#list == 2 and list[1].a == -100000)
end)

test('same name on different realms stays two characters', function()
    local x = {guid = 'Player-1-01', name = 'Bob', realm = 'Alpha', money = 100}
    local y = {guid = 'Player-2-02', name = 'Bob', realm = 'Beta', money = 200}
    local ns = H.session(x)
    ns = H.session(y)
    local chars = ns.C.DB().chars
    assert(chars[x.guid] and chars[y.guid] and chars[x.guid].realm == 'Alpha' and chars[y.guid].realm == 'Beta')
    -- default scope: current realm only
    local r = overview(ns, {period = 'today', realm = 'current'})
    assert(r.gold.on == 200, 'current realm: ' .. r.gold.on)
    r = overview(ns, {period = 'today', realm = 'all'})
    assert(r.gold.on == 300)
    assert(ns.C.ResolveCharacter('Bob') == y.guid, 'name without realm = this realm')
    assert(ns.C.ResolveCharacter('Bob-Alpha') == x.guid)
end)

test('mail take recorded once (balance + mailbox)', function()
    local a = A()
    local ns = H.session(a)
    H.fire('MAIL_SHOW')
    H.inbox = {{sender = 'Horde Auction House', subject = 'Auction successful: Silk Cloth', money = 19046, system = true,
        invoice = {type = 'seller', item = 'Silk Cloth', count = 5}},
        {sender = 'Someone', subject = 'hi', money = 5000}}
    H.fire('MAIL_INBOX_UPDATE')
    TakeInboxMoney(1)
    H.pay()
    H.advance(1)
    assert(count(ns, function(tx) return tx.a == 19046 end) == 1, 'one transaction')
    local tx = last(ns)
    assert(tx.cat == 'ah' and tx.desc:find('Silk Cloth', 1, true) and not tx.p, tx.cat .. ' ' .. tostring(tx.desc))
    -- a second click on the same (gone) mail never gets money of its own
    TakeInboxMoney(1)           -- now the player mail
    H.pay(); H.advance(1)
    tx = last(ns)
    assert(tx.a == 5000 and tx.cat == 'mail' and tx.desc == 'Mail from Someone', tx.desc)
    assert(#txs(ns) == 3)
    local r = overview(ns, {period = 'today'})
    assert(r.income == 24046 and r.cats.inc.ah == 19046 and r.cats.inc.mail == 5000)
    -- two takes paid in one money change: split into both descriptions
    H.inbox = {{sender = 'Horde Auction House', subject = 'Outbid on Wool', money = 700, system = true},
        {sender = 'Other', subject = 'x', money = 300}}
    H.fire('MAIL_INBOX_UPDATE')
    TakeInboxMoney(1); TakeInboxMoney(1)
    H.pay(); H.advance(2)
    assert(count(ns, function(tx) return tx.a == 700 and tx.cat == 'ah' end) == 1, 'outbid refund')
    assert(count(ns, function(tx) return tx.a == 300 and tx.cat == 'mail' end) == 1, 'player mail split off')
    assert(money(ns)[a.guid].balance == 1000000 + 24046 + 1000)
end)

test('transfer between own characters: in transit, settled, no income, postage stays', function()
    local a, b = A(), B()
    local ns = H.session(b)                 -- B known
    ns = H.session(a)
    H.fire('MAIL_SHOW')
    H.send = {money = 1000000 - 100000, postage = 30, cod = 0}
    H.send.money = 100000                    -- 10g
    SendMail('Ada Bank', 'gold', '')
    H.addMoney(-100030)
    local db = ns.C.DB()
    local out
    for _, tx in ipairs(db.tx) do if tx.tr then out = tx end end
    assert(out and out.a == -100000 and out.cat == 'transfer', 'outgoing transfer')
    assert(count(ns, function(tx) return tx.a == -30 and tx.cat == 'mail' and tx.desc == 'Postage' end) == 1, 'postage is an expense')
    local r = overview(ns, {period = 'today'})
    assert(r.gold.transit == 100000 and r.gold.total == 900000 - 30 + 50000 + 100000, 'in transit counted once')
    assert(r.expense == -30 and r.income == 0, 'transfer is not an expense')
    H.fire('MAIL_CLOSED')
    H.wait(3600)
    ns = H.session(b)
    H.fire('MAIL_SHOW')
    H.inbox = {{sender = 'Ada Stone', subject = 'gold', money = 100000}}
    H.fire('MAIL_INBOX_UPDATE')
    TakeInboxMoney(1); H.pay(); H.advance(1)
    local inTx = last(ns)
    assert(inTx.cat == 'transfer' and inTx.tr == out.tr, 'receipt linked: ' .. tostring(inTx.desc))
    local tr = ns.C.DB().transfers[out.tr]
    assert(tr.state == 'settled' and tr.inTx == inTx.id)
    r = overview(ns, {period = 'today'})
    assert(r.gold.transit == 0, 'no longer in transit')
    assert(r.gold.total == 900000 - 30 + 150000, 'gold counted once: ' .. r.gold.total)
    assert(r.income == 0 and r.expense == -30, 'account did not earn the transfer')
end)

test('transfer matching needs sender, recipient and amount; returned mail settles', function()
    local a, b = A(), B()
    local ns = H.session(b); ns = H.session(a)
    H.fire('MAIL_SHOW')
    H.send = {money = 5000, postage = 30, cod = 0}
    SendMail('Ada Bank', 's1', '')
    H.addMoney(-5030)
    local trId
    for id in pairs(ns.C.DB().transfers) do trId = id end
    -- B gets 5000 from a stranger: not the transfer
    ns = H.session(b)
    H.fire('MAIL_SHOW')
    H.inbox = {{sender = 'Stranger', subject = 's1', money = 5000}}
    H.fire('MAIL_INBOX_UPDATE')
    TakeInboxMoney(1); H.pay(); H.advance(1)
    assert(last(ns).cat == 'mail' and ns.C.DB().transfers[trId].state == 'transit', 'amount alone does not match')
    -- the mail comes back to A (returned)
    ns = H.session(a)
    H.fire('MAIL_SHOW')
    H.inbox = {{sender = 'Ada Bank', subject = 's1', money = 5000, returned = true}}
    H.fire('MAIL_INBOX_UPDATE')
    TakeInboxMoney(1); H.pay(); H.advance(1)
    assert(last(ns).cat == 'transfer' and ns.C.DB().transfers[trId].state == 'returned')
    local r = overview(ns, {period = 'today'})
    assert(r.gold.transit == 0 and r.expense == -30 and r.income == 5000, 'returned transfer: only the postage and the stranger mail')
end)

test('unsettled transfer stays; manual resolve and link', function()
    local a, b = A(), B()
    local ns = H.session(b); ns = H.session(a)
    H.fire('MAIL_SHOW')
    H.send = {money = 20000, postage = 30, cod = 0}
    SendMail('Ada Bank', 'x', '')
    H.addMoney(-20030)
    H.wait(86400 * 40)
    ns = H.session(a)
    local trId
    for id, tr in pairs(ns.C.DB().transfers) do trId = id end
    assert(ns.C.DB().transfers[trId].state == 'transit', 'no time limit')
    ns.C.SetSetting('retention', 90)
    H.wait(86400 * 100); ns = H.session(a)
    assert(ns.C.DB().transfers[trId] and ns.C.Tx(ns.C.DB().transfers[trId].outTx), 'pruning keeps transfers in transit')
    -- B took it while not tracked: received by hand
    assert(ns.A.ResolveTransfer(trId, 'received'))
    assert(ns.C.DB().transfers[trId].state == 'manual')
    -- manual link: unknown mail out on A, mail in on B
    H.fire('MAIL_SHOW')
    H.send = {money = 7000, postage = 30, cod = 0}
    SendMail('Alt Elsewhere', 'y', '')
    H.addMoney(-7030)
    local outTx
    for _, tx in ipairs(ns.C.DB().tx) do if tx.a == -7000 then outTx = tx end end
    assert(outTx.cat == 'mail', 'unknown recipient = Mail')
    assert(ns.A.MarkTransfer(outTx) and outTx.cat == 'transfer' and outTx.tr)
    ns = H.session(b)
    H.fire('MAIL_SHOW')
    H.inbox = {{sender = 'Someone Else', subject = 'y', money = 7000}}
    H.fire('MAIL_INBOX_UPDATE')
    TakeInboxMoney(1); H.pay(); H.advance(1)
    local inTx = last(ns)
    assert(inTx.cat == 'mail')
    local cands = ns.A.LinkCandidates(inTx)
    assert(#cands == 1 and cands[1].id == outTx.tr)
    local before = ns.C.DB().chars[b.guid].balance
    assert(ns.A.MarkTransfer(inTx, cands[1].id))
    assert(inTx.cat == 'transfer' and ns.C.DB().transfers[outTx.tr].state == 'manual')
    assert(ns.C.DB().chars[b.guid].balance == before, 'balances never change by marking')
    assert(ns.A.Unmark(inTx) and inTx.cat == 'mail' and ns.C.DB().transfers[outTx.tr].state == 'transit')
end)

test('loot, vendor, repair, AH, trade, quest, unknown', function()
    local a = A()
    local ns = H.session(a)
    H.fire('CHAT_MSG_MONEY', 'You loot 1 Gold, 2 Silver')
    H.addMoney(10200)
    assert(last(ns).cat == 'loot' and last(ns).a == 10200)
    -- loot message after the change
    H.addMoney(55)
    assert(last(ns).cat == 'other' and last(ns).p)
    H.fire('CHAT_MSG_MONEY', 'You loot 55 Copper')
    assert(last(ns).cat == 'loot' and not last(ns).p, 'described after the change')
    -- someone else's loot message is ignored
    H.fire('CHAT_MSG_MONEY', 'Bob loots 1 Gold')
    H.addMoney(10000)
    assert(last(ns).cat == 'other', 'unknown income stays Other')
    H.fire('MERCHANT_SHOW')
    H.repairCost = 2500
    H.fire('UPDATE_INVENTORY_DURABILITY')
    RepairAllItems()
    H.addMoney(-2500)
    assert(last(ns).cat == 'repair')
    H.addMoney(800)
    assert(last(ns).cat == 'vendor')
    H.repairMode = true; H.addMoney(-100); H.repairMode = false
    assert(last(ns).cat == 'repair')
    H.addMoney(-400)
    assert(last(ns).cat == 'purchase')
    H.fire('MERCHANT_CLOSED'); H.advance(5)
    H.fire('AUCTION_HOUSE_SHOW'); H.addMoney(-3000); H.fire('AUCTION_HOUSE_CLOSED'); H.advance(5)
    assert(last(ns).cat == 'ah' and last(ns).a == -3000)
    H.tradeWith = 'Friend'; H.fire('TRADE_SHOW'); H.tradeGive, H.tradeGet = 0, 9000
    H.fire('TRADE_ACCEPT_UPDATE', 1, 1); H.fire('TRADE_CLOSED'); H.addMoney(9000); H.advance(5)
    assert(last(ns).cat == 'trade' and last(ns).desc == 'Trade with Friend')
    H.fire('QUEST_TURNED_IN', 1, 100, 1500); H.addMoney(1500)
    assert(last(ns).cat == 'other' and last(ns).desc == 'Quest reward')
    H.advance(20)
    H.addMoney(-77)
    assert(last(ns).cat == 'other' and last(ns).desc == 'Unknown source', 'a negative change is not called a purchase without a merchant')
    local r = overview(ns, {period = 'today'})
    assert(r.cats.inc.loot == 10255 and r.cats.exp.repair == -2600 and r.cats.inc.vendor == 800)
end)

test('loot value is never money; exclusion changes summaries only', function()
    local a, b = A(), B()
    local ns = H.session(b); ns = H.session(a)
    -- NgcFarm loot value (an estimate) has no path into NgcFinances: only balance changes count
    NgcFarmAPI = {ItemValue = function() return 999999 end}
    local r = overview(ns, {period = 'today'})
    assert(r.gold.on == 1050000 and r.income == 0)
    H.fire('MERCHANT_SHOW'); H.addMoney(-10000); H.fire('MERCHANT_CLOSED')
    ns.C.SetExcluded(a.guid, true)
    r = overview(ns, {period = 'today'})
    assert(r.gold.on == 50000 and r.expense == 0, 'excluded A out of the summary')
    assert(#ns.R.History({}) == 3, 'history unchanged')
    r = overview(ns, {period = 'today', chars = 'current'})
    assert(r.gold.on == 990000, 'Current still shows the logged-in character')
    ns.C.SetExcluded(a.guid, false)
    r = overview(ns, {period = 'today'})
    assert(r.gold.on == 1040000 and r.expense == -10000)
end)

test('new character turns earlier mail into an own transfer', function()
    local a, b = A(), B()
    local ns = H.session(a)
    H.fire('MAIL_SHOW')
    H.send = {money = 3000, postage = 30, cod = 0}
    SendMail('Ada Bank', 'z', '')
    H.addMoney(-3030)
    assert(count(ns, function(tx) return tx.a == -3000 and tx.cat == 'mail' end) == 1)
    ns = H.session(b)
    local tx
    for _, x in ipairs(ns.C.DB().tx) do if x.a == -3000 then tx = x end end
    assert(tx.cat == 'transfer' and tx.tr and ns.C.DB().transfers[tx.tr].to == b.guid, 'now in transit to B')
    H.fire('MAIL_SHOW')
    H.inbox = {{sender = 'Ada Stone', subject = 'z', money = 3000}}
    H.fire('MAIL_INBOX_UPDATE')
    TakeInboxMoney(1); H.pay(); H.advance(1)
    assert(last(ns).cat == 'transfer' and ns.C.DB().transfers[tx.tr].state == 'settled')
end)

test('goal and forecast', function()
    local a = A()
    local ns = H.session(a)
    ns.C.SetGoal('Mount', 2000000)
    local r = overview(ns, {period = '7d'})
    assert(r.goal and r.goal.name == 'Mount' and not r.goal.day and r.goal.reason:find('full days'), 'too short history: ' .. tostring(r.goal and r.goal.reason))
    for d = 1, 9 do
        H.wait(86400)
        ns = H.session(a)
        H.fire('CHAT_MSG_MONEY', 'You loot 10 Gold'); H.addMoney(100000)
        H.fire('MERCHANT_SHOW'); H.addMoney(-20000); H.fire('MERCHANT_CLOSED'); H.advance(5)
    end
    r = overview(ns, {period = '30d'})
    assert(r.goal.day and r.goal.basis.avg == 80000, 'forecast from the daily average: ' .. tostring(r.goal.reason) .. ' ' .. tostring(r.goal.basis and r.goal.basis.avg))
    assert(r.avg.n >= 7 and r.avg.value == 80000)
    -- a big own transfer out does not change the forecast
    ns.C.SetGoal('Mount', 100)
    r = overview(ns, {period = '30d'})
    assert(r.goal.reached)
    -- negative balance: no forecast
    ns.C.SetGoal('Mount', 99999999)
    H.fire('MERCHANT_SHOW')
    for d = 1, 8 do H.wait(86400); H.addMoney(-200000) end
    H.fire('MERCHANT_CLOSED')
    ns = H.session(a)
    r = overview(ns, {period = '30d'})
    assert(not r.goal.day and r.goal.reason == 'Daily balance is not positive', tostring(r.goal.reason))
end)

test('buckets and markers: a new character is a scope change, not income', function()
    local a, b = A(), B()
    local ns = H.session(a)
    H.wait(86400 * 2)
    ns = H.session(b)
    local r = overview(ns, {period = '7d'})
    assert(r.income == 0, 'adding B is not income')
    local marked = 0
    for _, bk in ipairs(r.buckets) do marked = marked + #bk.markers end
    assert(marked == 2, 'scope change marked: ' .. marked)
    local first = r.buckets[1]
    assert(first.balance == nil, 'no balance before tracking (no invented history)')
    local lastB = r.buckets[#r.buckets]
    assert(lastB.balance == 1050000)
    r = overview(ns, {period = 'today'})
    assert(#r.buckets == 24 and r.unit == 'hour')
end)

local function realSV()
    return {modules = {mailer = {finance = {schema = 1, ui = {period = 'today', scope = 'char'}, ahSenders = {['Horde Auction House'] = true},
        chars = {
            ['Nix-'] = {since = 1795970952, realm = '', faction = 'Horde', seq = 4, goal = {period = 'week', amount = 1000000},
                tx = {{id = 1, t = 1795971226, d = 20786, h = 17, k = 'ah_sale', src = 'invoice', a = 2293, name = 'Mageweave Cloth', qty = 5},
                    {id = 2, t = 1795971300, d = 20786, h = 17, k = 'player', src = 'sender', a = 50000, from = 'Nix Farmer'},
                    {id = 3, t = 1795971400, d = 20786, h = 17, k = 'expired', a = 0, name = 'Wool Cloth'},
                    {id = 4, t = 1795971500, d = 20786, h = 17, k = 'unknown', a = 700, cls = 'transfer'}},
                days = {[20786] = {ah = 2293, tr = 0, ot = 0, un = 50700}, [20500] = {ah = 9999, tr = 0, ot = 0, un = 0}}},
            ['Crumb-'] = {since = 1796058327, realm = '', tx = {{id = 1, t = 1796058400, d = 20787, k = 'player', a = 1234, from = 'X'}}, days = {}},
            ['Ada-Stone'] = {since = 1796361601, realm = '', id = 'adastone@', name = 'Ada Stone', tx = {{id = 1, t = 1796361700, d = 20791, k = 'ah_sale', a = 400}}, days = {}},
        }}, chars = {}, recipients = {}}}}
end

test('migration of the old Mailer finances: once, no guesses, safe to run again', function()
    NgcFarmDB = realSV()
    local a = A()
    local ns = H.session(a)
    local db = ns.C.DB()
    local hist = count(ns, function(tx) return tx.k == 'hist' end)
    assert(hist == 5, 'imported money entries: ' .. hist)
    assert(db.migrations.mailer.skipped == 1, 'expired auction (no money) skipped')
    assert(NgcFarmDB.modules.mailer.finance == nil and NgcFarmDB.modules.mailer.financeMoved, 'old table removed after a full import')
    assert(db.settings.period == 'today' and db.settings.chars == 'all', 'old period carried over, account-wide scope kept')
    assert(db.migrations.mailer.goalNotCarried, 'AH goal reported, not carried')
    -- keys: "Nix-" unassigned (two characters share the first name), "Ada-Stone" assigned by full name
    assert(db.legacy['legacy:Nix-'] and not db.legacy['legacy:Nix-'].assigned)
    assert(db.legacy['legacy:Ada-Stone'].assigned == a.guid, 'full-name key goes to that character')
    local transfer = count(ns, function(tx) return tx.k == 'hist' and tx.cat == 'transfer' end)
    assert(transfer == 1, 'your own mark kept')
    assert(count(ns, function(tx) return tx.k == 'hist' and tx.cat == 'ah' end) == 2)
    -- trimmed old day imported as totals
    assert(db.days['legacy:Nix-'][20500].hi.ah == 9999)
    -- run again (and again with the old table restored from a backup): no duplicates
    ns = H.session(a)
    NgcFarmDB = realSV()
    ns = H.session(a)
    assert(count(ns, function(tx) return tx.k == 'hist' end) == 5, 'no duplicates after re-runs')
    -- an old Mailer still writing after the import: never imported
    NgcFarmDB = realSV()
    table.insert(NgcFarmDB.modules.mailer.finance.chars['Nix-'].tx, {id = 5, t = H.now + 10, d = 20791, k = 'player', a = 99, from = 'Z'})
    H.wait(60)
    ns = H.session(a)
    assert(count(ns, function(tx) return tx.k == 'hist' end) == 5, 'late old entries not imported')
    -- history is income only: in Overview with All characters
    local r = overview(ns, {period = 'range', from = 20480, to = 20791, realm = 'all'})
    assert(r.income >= 2293 + 50000 + 1234 + 400 + 9999, 'imported income counted: ' .. r.income)
    -- assign "Nix-" by hand, then back
    local b = B()
    ns = H.session(b)
    assert(ns.Migrate.Assign('legacy:Nix-', b.guid))
    assert(count(ns, function(tx) return tx.k == 'hist' and tx.c == b.guid end) == 3)
    assert(ns.C.DB().days[b.guid][20500].hi.ah == 9999)
    assert(ns.Migrate.Assign('legacy:Nix-', nil))
    assert(count(ns, function(tx) return tx.k == 'hist' and tx.c == 'legacy:Nix-' end) == 3)
end)

test('COD payment and postage are expenses; tracking off records nothing', function()
    local a = A()
    local ns = H.session(a)
    H.fire('MAIL_SHOW')
    H.inbox = {{sender = 'Seller', subject = 'stuff', cod = 4000, count = 1}}
    H.fire('MAIL_INBOX_UPDATE')
    TakeInboxItem(1, 1)
    H.addMoney(-4000)
    assert(last(ns).cat == 'mail' and last(ns).desc == 'COD paid to Seller')
    H.fire('MAIL_CLOSED'); H.advance(5)
    ns.C.SetSetting('enabled', false)
    local n = #txs(ns)
    H.addMoney(12345)
    assert(#txs(ns) == n, 'off: nothing recorded')
    ns.C.SetSetting('enabled', true)
    ns = H.session(a)
    assert(last(ns).k == 'adj' and last(ns).a == 12345, 'turned on again: one Not tracked entry')
end)

test('module API: Describe, FindCharacter, AccountGold', function()
    local a, b = A(), B()
    local ns = H.session(b); ns = H.session(a)
    assert(NgcFinancesAPI.Available())
    assert(NgcFinancesAPI.Describe({amount = -1500, category = 'purchase', description = 'Bought bags', source = 'test'}))
    H.addMoney(-1500)
    assert(last(ns).cat == 'purchase' and last(ns).desc == 'Bought bags')
    local c = NgcFinancesAPI.FindCharacter('Ada Bank')
    assert(c and c.full == 'Ada Bank')
    assert(NgcFinancesAPI.FindCharacter('Ada') == nil, 'first name only is ambiguous')
    local on, transit = NgcFinancesAPI.AccountGold()
    assert(on == 1000000 - 1500 + 50000 and transit == 0)
end)

test('UI: every tab at several sizes, empty and with data', function()
    local function paintAll(ns)
        local UI = ns.UI
        UI.Open('overview')
        local P = UI.frame.panel
        for _, size in ipairs({{1032, 654}, {980, 600}, {700, 480}, {612, 414}}) do
            for _, tab in ipairs(UI.TAB_ORDER) do
                UI.SetSize(P, size[1], size[2])
                UI.SelectTab(P, tab)
                assert(P.w == size[1] and P.h == size[2], 'tab switch does not resize the panel')
                assert(not P.views[tab].error, P.views[tab].error and P.views[tab].error.text)
            end
        end
        for _, mode in ipairs({'balance', 'ie'}) do
            ns.C.DB().ui.chart = mode
            UI.SelectTab(P, 'overview')
            for _, f in ipairs({{period = 'today'}, {period = '7d'}, {period = '30d'}, {period = 'range', from = ns.C.Today() - 120, to = ns.C.Today()},
                {chars = 'current'}, {chars = 'selected'}, {realm = 'all'}}) do
                local filter = ns.R.Filter()
                for k, v in pairs(f) do filter[k] = v end
                ns.R.Invalidate(); UI.Touch(P)
            end
        end
        return P
    end
    -- empty: a character with no history beyond the start
    local ns = H.session(A())
    local said = {}
    ns.C.Say = function(m) said[#said + 1] = m end
    paintAll(ns)
    assert(#said == 0, 'no errors: ' .. table.concat(said, ' | '))
    -- with data
    NgcFarmDB = realSV()
    local b = B()
    ns = H.session(b)
    ns.C.Say = function(m) said[#said + 1] = m end
    H.fire('MAIL_SHOW')
    H.send = {money = 1000, postage = 30, cod = 0}
    SendMail('Ada Stone', 'x', ''); H.addMoney(-1030)
    H.fire('MERCHANT_SHOW'); H.addMoney(500); H.fire('MERCHANT_CLOSED')
    ns.C.SetGoal('Mount', 50000000)
    local P = paintAll(ns)
    assert(#said == 0, 'no errors: ' .. table.concat(said, ' | '))
    -- history: select a transfer row, details with actions
    ns.UI.SelectTab(P, 'history')
    local row = P.hs.rows[1]
    assert(row and row.id, 'history rows')
    row.scripts.OnClick(row)
    assert(P.hist.selected == row.id and P.hs.detail.shown)
    -- character row click -> history filtered
    ns.UI.SelectTab(P, 'characters')
    local crow = P.ch.rows[1]
    crow.scripts.OnClick(crow)
    assert(P.tab == 'history' and P.hf.char == crow.id)
    -- tooltips
    for _, t in ipairs(P.ov.tiles) do t.scripts.OnEnter(t) end
    assert(GameTooltip.title, 'tile tooltip')
    ns.UI.SelectTab(P, 'overview')
    ns.C.DB().ui.chart = 'balance'; ns.UI.Touch(P)
    local hit = P.ov.chart.hits[1]
    if hit then hit.scripts.OnEnter(hit); assert(GameTooltip.title) end
    assert(#said == 0, 'no errors: ' .. table.concat(said, ' | '))
end)

test('1.3.0 rename: old NgcFinances folder still installed and its data not moved -> read only, nothing saved', function()
    local said = {}
    C_AddOns = {GetAddOnInfo = function(name)
        if name == 'NgcFinances' then return 'NgcFinances', 'NgcFinances', '', true, 'INSECURE' end
        return nil, nil, nil, false, 'MISSING'
    end}
    local ns = H.session(A())
    C_AddOns = nil
    local C = ns.C
    assert(C.waiting == true and C.newer == true and not C.Enabled(), 'waits for the old data')
    assert(#txs(ns) == 0, 'nothing recorded')
    H.addMoney(500)
    assert(#txs(ns) == 0, 'still nothing recorded')
    H.fire('PLAYER_LOGOUT')
    assert(NgcFinancesDB == nil, 'nothing written to the new saved variables file')
end)

test('1.3.0 rename: data moved (or old folder gone) -> works as before', function()
    NgcFinancesDB = {schema = 1, tx = {}, chars = {}}
    C_AddOns = {GetAddOnInfo = function(name) return 'NgcFinances', 'NgcFinances', '', true, 'INSECURE' end}
    local ns = H.session(A())
    C_AddOns = nil
    assert(not ns.C.waiting and ns.C.Enabled(), 'saved data present: no waiting')
    NgcFinancesDB = nil
    ns = H.session(A())
    assert(not ns.C.waiting and ns.C.Enabled() and #txs(ns) == 1, 'no old folder: fresh start')
end)

return H.run()
