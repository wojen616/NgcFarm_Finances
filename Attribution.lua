local _, ns = ...
-- NgcFinances: what a money change was. The change itself always comes from the balance
-- (Core.OnMoney -> A.OnDelta); this file only gives it a category and a description.
--
-- Hints: an event that says "a change of exactly X is coming / just happened, and it is ...":
--   * loot (CHAT_MSG_MONEY: your own coins or your share), quest rewards (QUEST_TURNED_IN),
--   * mail you send (SendMail: the attached money -> Mail or Own transfer, the postage -> Mail),
--   * mail you take (Mail.lua, once the take is confirmed): AH sale / refund -> Auction House,
--     your own character -> Own transfer, a player -> Mail, COD payments -> Mail,
--   * a trade both sides accepted (Trade, the money you get minus the money you give),
--   * repairs (RepairAllItems: the cost read before the click), flights (TakeTaxiNode), training,
--   * other modules: NgcFinancesAPI.Describe.
-- A hint matches a change of exactly its amount on this character (or, for mail you send, the
-- attached money plus postage). Hints that arrive after the change (loot, mail takes) describe the
-- change already recorded, if it is still waiting for a description. No hint: the open window
-- decides when it is certain (merchant: Vendor sales / Purchases / Repairs in repair mode; Auction
-- House window: Auction House; trade window: Trade; mailbox: Mail), otherwise Other ("Unknown
-- source"). A positive change is never called an AH sale, nor a negative one a purchase, by guess.
local C = ns.C
local A = {HINT_LIFE = 8, LATE_WINDOW = 10, MAIL_WINDOW = 120, GRACE = 3}
ns.A = A

local num, str = C.num, C.str
local function clock() return C.Clock() end

---------------------------------------------------------------------------------------------
-- Open windows (context). A window counts for a few seconds after it closes (the money of a trade
-- arrives after TRADE_CLOSED).
---------------------------------------------------------------------------------------------
local ctx = {}                 -- name -> true while open, or the clock time it closed
A.ctx = ctx
local function open(name) ctx[name] = true end
local function close(name) if ctx[name] == true then ctx[name] = clock() end end
function A.InContext(name)
    local v = ctx[name]
    if v == true then return true end
    return type(v) == 'number' and clock() - v <= A.GRACE
end
A.Open, A.Close = open, close

---------------------------------------------------------------------------------------------
-- Hints
---------------------------------------------------------------------------------------------
local hints = {}               -- {a, parts, t, life, late, window, src, flex = {money, part, rest}}
A._hints = hints
local recent = {}              -- transactions still waiting for a description: {tx, at, mail}
A._recent = recent

local function expire()
    local t = clock()
    for i = #hints, 1, -1 do
        local h = hints[i]
        if t - h.t > (h.life or A.HINT_LIFE) then table.remove(hints, i) end
    end
    for i = #recent, 1, -1 do
        if t - recent[i].at > A.MAIL_WINDOW then table.remove(recent, i) end
    end
end

-- Copy of a hint's parts for a change of `a` (equal to the hint's sum).
local function partsOf(h)
    local out = {}
    for _, p in ipairs(h.parts) do
        local q = {}
        for k, v in pairs(p) do q[k] = v end
        out[#out + 1] = q
    end
    return out
end

-- A hint that arrives after its change: describe a waiting transaction of exactly that amount
-- (oldest first). Mail takes may also split a waiting mailbox change that several takes made at once.
local function describeLate(h)
    if #h.parts ~= 1 then return false end
    local p = h.parts[1]
    local t = clock()
    local window = h.window or A.LATE_WINDOW
    for i, r in ipairs(recent) do
        local tx = r.tx
        if tx.a == h.a and t - r.at <= window and tx.c == C.MyId() then
            table.remove(recent, i)
            A.Apply(tx, p)
            return true
        end
    end
    if h.src == 'mail' then
        for _, r in ipairs(recent) do
            local tx = r.tx
            if r.mail and t - r.at <= window and tx.c == C.MyId() and (tx.a > 0) == (h.a > 0) and math.abs(h.a) < math.abs(tx.a) then
                local new = C.Split(tx, h.a, {cat = p.cat, desc = p.desc, src = p.src, to = p.to, from = p.from})
                if new then
                    A.Apply(new, p, true)
                    return true
                end
            end
        end
    end
    return false
end

-- Give transaction tx what part p says (category, description, transfer).
function A.Apply(tx, p, applied)
    if not applied then
        C.Describe(tx, {cat = p.cat, desc = p.desc, src = p.src, to = p.to, from = p.from, p = false})
    end
    if p.transfer then A.StartTransfer(tx, p.transfer) end
    if p.settle then A.SettleTransfer(p.settle, tx, p.settleState) end
end

function A.AddHint(h)
    if type(h) ~= 'table' or not h.a or h.a == 0 or not h.parts then return false end
    expire()
    h.t = h.t or clock()
    if h.late and describeLate(h) then return true end
    hints[#hints + 1] = h
    return true
end

-- Hints for a change of delta: one hint of exactly that amount, or the oldest hints of that sign
-- adding up to it, or mail you sent (attached money + postage that differs from the estimate).
local function takeHints(delta)
    expire()
    for i, h in ipairs(hints) do
        if h.a == delta then table.remove(hints, i); return partsOf(h) end
    end
    local sum, used = 0, {}
    for i, h in ipairs(hints) do
        if (h.a > 0) == (delta > 0) and not h.flex then
            sum = sum + h.a
            used[#used + 1] = i
            if sum == delta then
                local parts = {}
                for j = #used, 1, -1 do
                    local hh = table.remove(hints, used[j])
                    for _, p in ipairs(partsOf(hh)) do table.insert(parts, 1, p) end
                end
                return parts
            end
            if math.abs(sum) > math.abs(delta) then break end
        end
    end
    for i, h in ipairs(hints) do
        local f = h.flex
        if f and delta < 0 and -delta >= f.money and A.InContext('mail') then
            table.remove(hints, i)
            local parts = {}
            if f.money > 0 then local q = {}; for k, v in pairs(f.part) do q[k] = v end; q.a = -f.money; parts[#parts + 1] = q end
            local rest = delta + f.money
            if rest ~= 0 then parts[#parts + 1] = {a = rest, cat = 'mail', desc = 'Postage', src = 'mail'} end
            return parts
        end
    end
    return nil
end

-- No hint: what the open window says, when that is certain.
local function fromContext(delta)
    if A.InContext('merchant') then
        if delta > 0 then return {a = delta, cat = 'vendor', desc = 'Sold to a vendor', src = 'merchant', ctx = 'merchant'} end
        if (InRepairMode and InRepairMode()) or A.repairing then
            return {a = delta, cat = 'repair', desc = 'Repair', src = 'merchant', ctx = 'merchant'}
        end
        return {a = delta, cat = 'purchase', desc = 'Bought from a vendor', src = 'merchant', ctx = 'merchant'}
    end
    if A.InContext('ah') then
        return {a = delta, cat = 'ah', desc = delta > 0 and 'Auction House' or 'Auction House: bid, buyout or deposit', src = 'ah', ctx = 'ah'}
    end
    if A.InContext('trade') then
        return {a = delta, cat = 'trade', desc = A.tradeWith and ('Trade with ' .. A.tradeWith) or 'Trade', src = 'trade', ctx = 'trade', p = true}
    end
    if A.InContext('mail') then
        return {a = delta, cat = 'mail', desc = delta > 0 and 'Mail' or 'Mail: sent or COD', src = 'mail', ctx = 'mail', p = true, mail = true}
    end
    return {a = delta, cat = 'other', desc = 'Unknown source', src = 'balance', p = true}
end

function A.OnDelta(delta)
    local parts = takeHints(delta)
    local mail = false
    if not parts then
        local p = fromContext(delta)
        mail = p.mail
        p.mail = nil
        parts = {p}
    end
    local txs = C.RecordChange(delta, parts)
    for i, tx in ipairs(txs) do
        if parts[i] and parts[i].p then recent[#recent + 1] = {tx = tx, at = clock(), mail = mail} end
    end
    return txs
end

---------------------------------------------------------------------------------------------
-- Own transfers. Sending gold by mail to a character of yours starts a transfer (In transit);
-- the recipient taking that mail settles it; the mail coming back to the sender settles it as
-- returned. A transfer waits until it is settled: no time limit. You can settle one by hand
-- ("Mark received") or turn it into an ordinary expense ("Not mine").
-- transfer = {id, from, to, fromName, toName, a, sent, sd, subj, state = 'transit' | 'settled' |
--             'returned' | 'manual' | 'writtenoff', outTx, inTx, settled}
---------------------------------------------------------------------------------------------
function A.StartTransfer(tx, info)
    local db = C.DB()
    local id = db.nextTransfer
    db.nextTransfer = id + 1
    local tr = {id = id, from = tx.c, to = info.to, fromName = C.CharName(tx.c), toName = info.toName,
        a = math.abs(tx.a), sent = tx.t, sd = tx.d, subj = info.subj, state = 'transit', outTx = tx.id}
    db.transfers[id] = tr
    tx.tr = id
    tx.cat = 'transfer'
    C.RollDay(tx.c, tx.d)
    C.Changed()
    return tr
end
function A.SettleTransfer(id, tx, state)
    local tr = C.DB().transfers[id]
    if not tr then return false end
    tr.state = state or 'settled'
    tr.settled = tx and tx.t or C.Now()
    if tx then
        tr.inTx = tx.id
        tx.tr = id
        tx.cat = 'transfer'
        C.RollDay(tx.c, tx.d)
    end
    C.Changed()
    return true
end
-- Transfers in transit to `toId` from a character matching `fromList` for exactly `amount`; with a
-- subject when both sides have one. Returns the one certain match (the oldest of identical ones from
-- the same sender), or nil and the number of candidates.
function A.FindTransit(fromList, toId, amount, subject, returned)
    local candidates, senders = {}, {}
    local from = {}
    for _, id in ipairs(fromList) do from[id] = true end
    for _, tr in pairs(C.DB().transfers) do
        local ok
        if returned then ok = tr.state == 'transit' and tr.from == toId and from[tr.to]
        else ok = tr.state == 'transit' and tr.to == toId and from[tr.from] end
        if ok and tr.a == amount and (not subject or not tr.subj or tr.subj == subject) then
            candidates[#candidates + 1] = tr
            senders[returned and tr.to or tr.from] = true
        end
    end
    local n = 0
    for _ in pairs(senders) do n = n + 1 end
    if #candidates == 0 or n > 1 then return nil, #candidates end
    table.sort(candidates, function(a, b) return a.sent < b.sent or (a.sent == b.sent and a.id < b.id) end)
    return candidates[1], #candidates
end

-- A new character: earlier mail between it and your other characters becomes an own transfer
-- (the name typed / shown in that mail is this character's).
function A.OnNewCharacter(c)
    local db = C.DB()
    local changed = false
    for _, tx in ipairs(db.tx) do
        if tx.c ~= c.id and not tx.tr and tx.k == nil and tx.cat == 'mail' then
            if tx.a < 0 and tx.to and not tx.postage then
                local id, exact = C.ResolveCharacter(tx.to)
                if id == c.id and exact then
                    A.StartTransfer(tx, {to = c.id, toName = c.full or c.name, subj = tx.subj})
                    tx.desc = 'To ' .. (c.full or c.name)
                    changed = true
                end
            elseif tx.a > 0 and tx.from then
                local id, exact = C.ResolveCharacter(tx.from)
                if id == c.id and exact then
                    tx.cat = 'transfer'
                    tx.desc = 'From ' .. (c.full or c.name) .. ' (sent before tracking)'
                    C.RollDay(tx.c, tx.d)
                    changed = true
                end
            end
        end
    end
    if changed then C.Changed() end
end

-- By hand: mark a transaction as an own transfer (no balance changes, only its category).
-- An outgoing one goes In transit (recipient unknown unless given); an incoming one may be linked
-- to an outgoing one in transit of the same amount from another character (A.LinkCandidates).
function A.MarkTransfer(tx, linkTo)
    if not tx or tx.k or tx.tr then return false end
    tx.m = true
    if linkTo then
        local tr = C.DB().transfers[linkTo]
        if not tr or tr.state ~= 'transit' or tr.a ~= math.abs(tx.a) or tr.from == tx.c or tx.a <= 0 then return false end
        A.SettleTransfer(tr.id, tx, 'manual')
        tx.desc = 'From ' .. (tr.fromName or '?') .. ' (linked by you)'
        tr.to = tr.to or tx.c
        C.RollDay(tx.c, tx.d)
        return true
    end
    if tx.a < 0 then
        local to = tx.to and C.ResolveCharacter(tx.to)
        A.StartTransfer(tx, {to = to, toName = tx.to})
        tx.desc = (tx.desc or '') .. ' (own transfer, marked by you)'
    else
        tx.cat = 'transfer'
        tx.desc = (tx.desc or '') .. ' (own transfer, marked by you)'
        C.RollDay(tx.c, tx.d)
    end
    C.Changed('now')
    return true
end
-- Outgoing transfers in transit that an incoming transaction could be.
function A.LinkCandidates(tx)
    local out = {}
    if not tx or tx.a <= 0 then return out end
    for _, tr in pairs(C.DB().transfers) do
        if tr.state == 'transit' and tr.a == tx.a and tr.from ~= tx.c and (not tr.to or tr.to == tx.c) and tr.sent <= tx.t then
            out[#out + 1] = tr
        end
    end
    table.sort(out, function(a, b) return a.sent > b.sent end)
    return out
end
-- Undo a mark (or a link made by you): back to Mail / Other, the transfer removed or reopened.
function A.Unmark(tx)
    if not tx or not tx.m then return false end
    local db = C.DB()
    local tr = tx.tr and db.transfers[tx.tr]
    if tr then
        if tr.outTx == tx.id then
            if tr.inTx then local i = C.Tx(tr.inTx); if i then i.tr = nil; i.cat = i.ctx == 'mail' and 'mail' or 'other'; C.RollDay(i.c, i.d) end end
            db.transfers[tr.id] = nil
        else
            tr.state, tr.inTx, tr.settled = 'transit', nil, nil
        end
    end
    tx.tr, tx.m = nil, nil
    tx.cat = (tx.ctx == 'mail' or tx.src == 'mail') and 'mail' or (tx.ctx == 'trade' and 'trade' or 'other')
    tx.desc = (tx.desc or ''):gsub(' %(own transfer, marked by you%)', ''):gsub(' %(linked by you%)', '')
    C.RollDay(tx.c, tx.d)
    C.Changed('now')
    return true
end
-- A transfer in transit: received by hand (gold arrived but was not seen) or not your own
-- (the outgoing transaction becomes an ordinary Mail expense).
function A.ResolveTransfer(id, how)
    local db = C.DB()
    local tr = db.transfers[id]
    if not tr or tr.state ~= 'transit' then return false end
    if how == 'received' then
        tr.state, tr.settled = 'manual', C.Now()
    elseif how == 'notmine' then
        tr.state, tr.settled = 'writtenoff', C.Now()
        local tx = tr.outTx and C.Tx(tr.outTx)
        if tx then tx.cat = 'mail'; tx.tr = nil; tx.m = true; C.RollDay(tx.c, tx.d) end
        db.transfers[id] = nil
    else
        return false
    end
    C.Changed('now')
    return true
end

---------------------------------------------------------------------------------------------
-- Sources
---------------------------------------------------------------------------------------------
-- Loot: "You loot 1 Gold, 2 Silver" / "Your share of the loot is ..." (others' loot is ignored).
local function amountOf(text, format, fallback)
    local pattern = (type(format) == 'string' and format or fallback):gsub('%%d', '(%%d+)')
    return tonumber(text:match(pattern)) or 0
end
function A.ParseCoins(text)
    if type(text) ~= 'string' or not C.readable(text) then return 0 end
    text = text:gsub('|c%x%x%x%x%x%x%x%x', ''):gsub('|r', '')
    return amountOf(text, GOLD_AMOUNT, '%d Gold') * 10000 + amountOf(text, SILVER_AMOUNT, '%d Silver') * 100
        + amountOf(text, COPPER_AMOUNT, '%d Copper')
end
local function selfPattern(format)
    if type(format) ~= 'string' then return nil end
    return '^' .. format:gsub('([%(%)%.%%%+%-%*%?%[%]%^%$])', '%%%1'):gsub('%%%%s', '(.+)') .. '$'
end
function A.LootMoney(message)
    if type(message) ~= 'string' or not C.readable(message) then return 0 end
    for _, format in ipairs({YOU_LOOT_MONEY or 'You loot %s', LOOT_MONEY_SPLIT or 'Your share of the loot is %s.',
        YOU_LOOT_MONEY_GUILD, LOOT_MONEY_SPLIT_GUILD}) do
        local p = selfPattern(format)
        local coins = p and message:match(p)
        if coins then return A.ParseCoins(coins) end
    end
    return 0
end
function A.OnLootMessage(message)
    local copper = A.LootMoney(message)
    if copper <= 0 then return end
    A.AddHint({a = copper, late = true, window = A.LATE_WINDOW, src = 'loot',
        parts = {{a = copper, cat = 'loot', desc = 'Looted coins', src = 'loot'}}})
end

-- Mail you send: money attached (to one of your characters: an own transfer) and the postage.
local lastSendMoney, lastPostage = 0, 0
function A.ReadSendMail()
    lastSendMoney = num(GetSendMailMoney and GetSendMailMoney()) or lastSendMoney
    lastPostage = num(GetSendMailPrice and GetSendMailPrice()) or lastPostage
end
function A.OnSendMail(recipient, subject)
    A.ReadSendMail()
    local money = num(GetSendMailMoney and GetSendMailMoney()) or lastSendMoney or 0
    local postage = num(GetSendMailPrice and GetSendMailPrice()) or lastPostage or 0
    local cod = num(GetSendMailCOD and GetSendMailCOD()) or 0
    if cod > 0 then money = 0 end                       -- COD mail carries no money
    recipient = C.trim(str(recipient) or '')
    subject = str(subject)
    local toId, exact = nil, false
    if recipient ~= '' then toId, exact = C.ResolveCharacter(recipient) end
    if toId == C.MyId() then toId = nil end
    local part
    if money > 0 then
        if toId and exact then
            part = {a = -money, cat = 'transfer', desc = 'To ' .. C.CharName(toId), src = 'mail', to = recipient,
                transfer = {to = toId, toName = C.CharName(toId), subj = subject}}
        else
            part = {a = -money, cat = 'mail', desc = 'Mail to ' .. (recipient ~= '' and recipient or '?'), src = 'mail', to = recipient}
        end
    end
    local parts = {}
    if part then parts[#parts + 1] = part end
    if postage > 0 then parts[#parts + 1] = {a = -postage, cat = 'mail', desc = 'Postage', src = 'mail', postage = true} end
    if #parts == 0 then return end
    A.pendingSend = {money = money, part = part or {cat = 'mail', desc = 'Mail', src = 'mail'}}
    A.AddHint({a = -(money + postage), parts = parts, src = 'send', life = 60,
        flex = {money = money, part = part or {cat = 'mail', desc = 'Mail', src = 'mail'}}})
end
function A.OnSendFailed()
    for i = #hints, 1, -1 do if hints[i].src == 'send' then table.remove(hints, i) end end
end

-- Trade: when both sides accepted, the money you get minus the money you give.
function A.OnTradeAccept(player, target)
    if player ~= 1 or target ~= 1 then return end
    local give = num(GetPlayerTradeMoney and GetPlayerTradeMoney()) or 0
    local get = num(GetTargetTradeMoney and GetTargetTradeMoney()) or 0
    local delta = get - give
    for i = #hints, 1, -1 do if hints[i].src == 'trade' then table.remove(hints, i) end end
    if delta == 0 then return end
    local who = A.tradeWith
    A.AddHint({a = delta, src = 'trade', life = 15, late = true,
        parts = {{a = delta, cat = 'trade', desc = who and ('Trade with ' .. who) or 'Trade', src = 'trade', from = delta > 0 and who or nil, to = delta < 0 and who or nil}}})
end

-- Repairs: the cost is read before the click (merchant show / durability updates).
local repairCost = 0
function A.ReadRepairCost()
    local cost = GetRepairAllCost and num((GetRepairAllCost()))
    if cost then repairCost = cost end
end
function A.OnRepairAll(guildBank)
    if guildBank then return end                         -- guild money, not yours
    if repairCost > 0 then
        A.AddHint({a = -repairCost, src = 'repair', parts = {{a = -repairCost, cat = 'repair', desc = 'Repair all', src = 'merchant'}}})
    end
end

-- Flights and training: their cost from the game at the click.
function A.OnTaxi(slot)
    local cost = TaxiNodeCost and num((TaxiNodeCost(slot)))
    if cost and cost > 0 then
        A.AddHint({a = -cost, src = 'taxi', life = 15, parts = {{a = -cost, cat = 'other', desc = 'Flight', src = 'taxi'}}})
    end
end
function A.OnTrainer(index)
    local cost = GetTrainerServiceCost and num((GetTrainerServiceCost(index)))
    if cost and cost > 0 then
        A.AddHint({a = -cost, src = 'trainer', parts = {{a = -cost, cat = 'other', desc = 'Training', src = 'trainer'}}})
    end
end
function A.OnQuestTurnedIn(_, _, money)
    money = num(money)
    if money and money > 0 then
        A.AddHint({a = money, late = true, src = 'quest', parts = {{a = money, cat = 'other', desc = 'Quest reward', src = 'quest'}}})
    end
end

---------------------------------------------------------------------------------------------
-- Hooks and events
---------------------------------------------------------------------------------------------
local function hook(name, fn)
    if type(hooksecurefunc) == 'function' and type(_G[name]) == 'function' then
        pcall(hooksecurefunc, name, function(...) local ok, err = pcall(fn, ...); if not ok and C.debug then C.Say(err) end end)
    end
end
hook('SendMail', A.OnSendMail)
hook('RepairAllItems', A.OnRepairAll)
hook('TakeTaxiNode', A.OnTaxi)
hook('BuyTrainerService', A.OnTrainer)

local events = CreateFrame('Frame')
A._events = events
local EVENTS = {'CHAT_MSG_MONEY', 'MERCHANT_SHOW', 'MERCHANT_CLOSED', 'UPDATE_INVENTORY_DURABILITY', 'MERCHANT_UPDATE',
    'AUCTION_HOUSE_SHOW', 'AUCTION_HOUSE_CLOSED', 'TRADE_SHOW', 'TRADE_CLOSED', 'TRADE_ACCEPT_UPDATE', 'MAIL_SHOW',
    'MAIL_CLOSED', 'MAIL_FAILED', 'SEND_MAIL_MONEY_CHANGED', 'SEND_MAIL_COD_CHANGED', 'MAIL_SEND_INFO_UPDATE',
    'QUEST_TURNED_IN', 'TAXIMAP_OPENED', 'TAXIMAP_CLOSED', 'TRAINER_SHOW', 'TRAINER_CLOSED'}
for _, e in ipairs(EVENTS) do pcall(events.RegisterEvent, events, e) end
events:SetScript('OnEvent', function(_, event, a1, a2, a3)
    if event == 'CHAT_MSG_MONEY' then A.OnLootMessage(a1)
    elseif event == 'MERCHANT_SHOW' then open('merchant'); A.ReadRepairCost()
    elseif event == 'MERCHANT_CLOSED' then close('merchant')
    elseif event == 'UPDATE_INVENTORY_DURABILITY' or event == 'MERCHANT_UPDATE' then if A.InContext('merchant') then A.ReadRepairCost() end
    elseif event == 'AUCTION_HOUSE_SHOW' then open('ah')
    elseif event == 'AUCTION_HOUSE_CLOSED' then close('ah')
    elseif event == 'TRADE_SHOW' then
        open('trade')
        A.tradeWith = str(GetUnitName and GetUnitName('NPC', true)) or str(UnitName and UnitName('NPC'))
    elseif event == 'TRADE_CLOSED' then close('trade')
    elseif event == 'TRADE_ACCEPT_UPDATE' then A.OnTradeAccept(a1, a2)
    elseif event == 'MAIL_SHOW' then open('mail')
    elseif event == 'MAIL_CLOSED' then close('mail')
    elseif event == 'MAIL_FAILED' then A.OnSendFailed()
    elseif event == 'SEND_MAIL_MONEY_CHANGED' or event == 'SEND_MAIL_COD_CHANGED' or event == 'MAIL_SEND_INFO_UPDATE' then A.ReadSendMail()
    elseif event == 'QUEST_TURNED_IN' then A.OnQuestTurnedIn(a1, a2, a3)
    elseif event == 'TAXIMAP_OPENED' then open('taxi')
    elseif event == 'TAXIMAP_CLOSED' then close('taxi')
    elseif event == 'TRAINER_SHOW' then open('trainer')
    elseif event == 'TRAINER_CLOSED' then close('trainer') end
end)
