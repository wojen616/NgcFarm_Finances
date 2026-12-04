local _, ns = ...
-- NgcFinances: what money taken from the mailbox was (moved here from NgcFarm Mailer 0.9 Finances).
-- It never records money: the balance change is already recorded (Core); this file describes it.
--
-- Every take goes through the game's own functions (TakeInboxMoney, AutoLootMailItem, TakeInboxItem):
-- Mailer's Take All, the game's mail window and other addons alike. They are hooked (after the call):
-- the mail is read right then (or from the copy made at the last inbox update, when the game has
-- already emptied it) and kept as a pending take. A pending take describes a change only once it is
-- confirmed: the money went up by at least its amount since the take, and (while the inbox can be
-- read) one mail fewer with exactly the same sender, subject, money, COD and attachments. No
-- confirmation within 30 s drops it. A repeated click on the same mail never gets money of its own.
--
-- Kinds (the client has no "this is AH mail" flag):
--   ah_sale    an auction invoice of type "seller", or a system mail from an Auction House sender whose
--              subject matches the client's own "Auction successful" text      -> Auction House
--   ah_refund  outbid: your bid back                                             -> Auction House
--   transfer   player mail from one of your characters (certain name match)      -> Own transfer
--   cod        a COD payment for something you sent                              -> Mail
--   returned   your own mail back (a transfer in transit settles as returned)    -> Own transfer / Mail
--   player     a player you do not have                                          -> Mail
--   system     other system mail                                                 -> Other
--   unknown    anything else                                                     -> Mail
-- Paying COD (taking an item from a COD mail) is a Mail expense.
local C, A = ns.C, ns.A
local M = {DROP_AFTER = 30}
ns.Mail = M

local num, str = C.num, C.str
local clock = C.Clock

local AH_SUBJECTS = {
    {'expired', 'AUCTION_EXPIRED_MAIL_SUBJECT'}, {'cancelled', 'AUCTION_REMOVED_MAIL_SUBJECT'},
    {'sold', 'AUCTION_SOLD_MAIL_SUBJECT'}, {'won', 'AUCTION_WON_MAIL_SUBJECT'},
    {'outbid', 'AUCTION_OUTBID_MAIL_SUBJECT'}, {'pending', 'AUCTION_INVOICE_MAIL_SUBJECT'},
    {'cod', 'COD_PAYMENT'},
}
local AH_SENDERS = {['Alliance Auction House'] = true, ['Horde Auction House'] = true, ['Blackwater Auction House'] = true}
local LEARNED_MAX = 12

local patternCache = {}
local function subjectPattern(fmt)
    if type(fmt) ~= 'string' or fmt == '' then return nil end
    local p = patternCache[fmt]
    if p == nil then
        local s = fmt:gsub('%%%d%$s', '\1'):gsub('%%s', '\1')
        if s:find('%%') or not s:find('\1') then p = false
        else p = '^' .. s:gsub('[%^%$%(%)%.%[%]%*%+%-%?]', '%%%0'):gsub('\1', '(.+)') .. '$' end
        patternCache[fmt] = p
    end
    return p or nil
end
function M.SubjectKind(subject)
    if type(subject) ~= 'string' or subject == '' then return nil end
    local found, capture
    for _, t in ipairs(AH_SUBJECTS) do
        local p = subjectPattern(_G[t[2]])
        local c = p and subject:match(p)
        if c then
            if found then return nil, 'ambiguous' end
            found, capture = t[1], c
        end
    end
    return found, capture
end
local function learned() local db = C.DB(); db.ahSenders = type(db.ahSenders) == 'table' and db.ahSenders or {}; return db.ahSenders end
function M.IsAuctionSender(sender)
    if type(sender) ~= 'string' or sender == '' then return false end
    return AH_SENDERS[sender] == true or learned()[sender] == true
end
local function learnSender(sender)
    local l = learned()
    if l[sender] then return end
    local n = 0
    for _ in pairs(l) do n = n + 1 end
    if n < LEARNED_MAX then l[sender] = true end
end

-- Everything needed from mail i, read before the take can change it.
function M.ReadMail(i)
    if not GetInboxHeaderInfo then return nil end
    local r = {pcall(GetInboxHeaderInfo, i)}
    if not r[1] then return nil end
    local sender, subject = str(r[4]), str(r[5])
    if sender == nil and subject == nil and r[6] == nil then return nil end
    local canReply = r[13]
    if canReply ~= true and canReply ~= false then canReply = nil end
    local mail = {sender = sender, subject = subject, money = num(r[6]) or 0, cod = num(r[7]) or 0,
        count = num(r[9]) or 0, returned = r[11] and true or false, canReply = canReply, gm = r[14] and true or false}
    if GetInboxInvoiceInfo then
        local v = {pcall(GetInboxInvoiceInfo, i)}
        local kind = v[1] and str(v[2])
        if kind then
            local count = num(v[12])
            mail.invoice = {type = kind, item = str(v[3]), count = count and count > 0 and count or nil}
        end
    end
    mail.fp = table.concat({sender or '?', subject or '?', mail.money, mail.cod, mail.count, tostring(mail.returned)}, '\031')
    return mail
end

-- kind, item name (AH sale), quantity
function M.Classify(mail)
    if not mail then return 'unknown' end
    local system = not mail.gm and not mail.returned and mail.canReply == false
    local inv = mail.invoice
    if inv and system and inv.type == 'seller' and type(mail.sender) == 'string' then learnSender(mail.sender) end
    local subjectKind, capture = M.SubjectKind(mail.subject)
    if mail.returned then return 'returned' end
    if mail.gm then return 'system' end
    if inv and inv.type == 'seller' and mail.canReply ~= true then return 'ah_sale', inv.item, inv.count end
    if mail.canReply == true then
        if subjectKind == 'cod' then return 'cod' end
        return 'player'
    end
    if system then
        local ah = M.IsAuctionSender(mail.sender)
        if ah and subjectKind == 'sold' then return 'ah_sale', capture end
        if ah and subjectKind == 'outbid' then return 'ah_refund' end
        if subjectKind == 'cod' then return 'cod' end
        if subjectKind then return 'unknown' end
        if not ah then return 'system' end
    end
    return 'unknown'
end

-- The description of money taken from mail: a hint part.
function M.Describe(mail)
    local kind, item, qty = M.Classify(mail)
    local amount = mail.money
    local who = mail.sender or '?'
    local p = {a = amount, src = 'mail', from = mail.sender}
    if kind == 'ah_sale' then
        p.cat = 'ah'
        p.desc = item and ('AH sale: ' .. item .. (qty and (' ×' .. qty) or '')) or 'AH sale'
        p.from = nil
    elseif kind == 'ah_refund' then
        p.cat, p.desc, p.from = 'ah', 'Outbid: bid returned', nil
    elseif kind == 'cod' then
        p.cat, p.desc = 'mail', 'COD payment from ' .. who
    elseif kind == 'system' then
        p.cat, p.desc = 'other', 'System mail (' .. who .. ')'
    elseif kind == 'returned' then
        local list = C.FindCharacters(who)
        local tr = #list > 0 and A.FindTransit(list, C.MyId(), amount, mail.subject, true)
        if tr then
            p.cat, p.desc, p.settle, p.settleState = 'transfer', 'Returned by ' .. (tr.toName or who), tr.id, 'returned'
        else
            p.cat, p.desc = 'mail', 'Returned mail (' .. who .. ')'
        end
    elseif kind == 'player' or kind == 'unknown' then
        local list, exact = C.FindCharacters(who)
        local mine = {}
        for _, id in ipairs(list) do if id ~= C.MyId() then mine[#mine + 1] = id end end
        local tr = #mine > 0 and A.FindTransit(mine, C.MyId(), amount, mail.subject)
        if tr and (exact or (tr.subj and tr.subj == mail.subject)) then
            -- sender, recipient (you), amount and, with only a first name to go by, the subject agree
            p.cat, p.desc, p.settle = 'transfer', 'From ' .. (tr.fromName or who), tr.id
        elseif exact and #mine == 1 then
            p.cat, p.desc = 'transfer', 'From ' .. C.CharName(mine[1]) .. ' (not seen sent)'
        else
            p.cat, p.desc = 'mail', 'Mail from ' .. who
            if #mine > 0 then p.desc = p.desc .. ' (maybe yours)' end
        end
    end
    p.kind = kind
    return p
end

---------------------------------------------------------------------------------------------
-- Inbox copy, pending takes, confirmation
---------------------------------------------------------------------------------------------
local copy, pending = {}, {}
local credit, lastMoney = 0, nil
local mailboxOpen = false
M._pending = pending
local function money() return num(GetMoney and GetMoney()) end

function M.CopyInbox()
    copy = {}
    if not (mailboxOpen and GetInboxNumItems) then return end
    for i = 1, num(GetInboxNumItems()) or 0 do copy[i] = M.ReadMail(i) end
end
local function fpCount(fp)
    if not (mailboxOpen and GetInboxNumItems) then return nil end
    local n = 0
    for i = 1, num(GetInboxNumItems()) or 0 do
        local m = M.ReadMail(i)
        if m and m.fp == fp then n = n + 1 end
    end
    return n
end
local function copyCount(fp)
    local n = 0
    for _, m in pairs(copy) do if m.fp == fp then n = n + 1 end end
    return n
end
local function mailAt(i, what)
    local old = copy[i]
    if old and ((what == 'money' and old.money > 0) or (what == 'cod' and old.cod > 0)) then return old, true end
    return M.ReadMail(i), false
end

local function addPending(i)
    if not mailboxOpen then return end
    local mail, fromCopy = mailAt(i, 'money')
    if not mail or mail.cod > 0 or mail.money <= 0 then return end
    local p = {mail = mail, at = clock(), amount = mail.money, n0 = fromCopy and copyCount(mail.fp) or fpCount(mail.fp) or 1}
    if #pending == 0 then credit, lastMoney = 0, money() end
    pending[#pending + 1] = p
    M.ScheduleCheck()
end
-- Taking an item from a COD mail pays the COD: a Mail expense of exactly that amount.
local function payCOD(i)
    if not mailboxOpen then return end
    local mail = mailAt(i, 'cod')
    if not mail or mail.cod <= 0 then return end
    local who = mail.sender or '?'
    A.AddHint({a = -mail.cod, src = 'cod', life = 30,
        parts = {{a = -mail.cod, cat = 'mail', desc = 'COD paid to ' .. who, src = 'mail', to = mail.sender}}})
end
function M.OnTakeMoney(i) addPending(i) end
function M.OnTakeItem(i) payCOD(i) end
function M.OnAutoLoot(i)
    local mail = mailAt(i, 'money')
    if mail and mail.cod > 0 then payCOD(i) else addPending(i) end
end

function M.OnMoney()
    local m = money()
    if not m then return end
    if lastMoney and m > lastMoney and #pending > 0 then credit = credit + (m - lastMoney) end
    lastMoney = m
    M.Check()
end

function M.Check()
    if #pending == 0 then credit = 0; return end
    local t = clock()
    local counts = {}
    local function evidence(p)
        if not mailboxOpen then return nil end
        if counts[p.mail.fp] == nil then counts[p.mail.fp] = fpCount(p.mail.fp) or false end
        local n = counts[p.mail.fp]
        if n == false then return nil end
        return n < p.n0
    end
    local i = 1
    while i <= #pending do
        local p = pending[i]
        local done = false
        if credit >= p.amount then
            local ev = evidence(p)
            if ev or ev == nil then done = true end
        end
        if done then
            table.remove(pending, i)
            credit = credit - p.amount
            for j = #pending, 1, -1 do
                local q = pending[j]
                if q.mail.fp == p.mail.fp then
                    q.n0 = q.n0 - 1
                    if q.n0 <= 0 then table.remove(pending, j); if j < i then i = i - 1 end end
                end
            end
            counts = {}
            local part = M.Describe(p.mail)
            M.last = part
            A.AddHint({a = part.a, late = true, window = A.MAIL_WINDOW, src = 'mail', parts = {part}})
        elseif t - p.at >= M.DROP_AFTER then
            table.remove(pending, i)
        else
            i = i + 1
        end
    end
    if #pending == 0 then credit = 0 end
end

local ticking = false
function M.ScheduleCheck()
    if ticking or not (C_Timer and C_Timer.After) then return end
    ticking = true
    local function tick()
        M.Check()
        if #pending > 0 then C_Timer.After(1, tick) else ticking = false end
    end
    C_Timer.After(1, tick)
end

if type(hooksecurefunc) == 'function' then
    if type(TakeInboxMoney) == 'function' then pcall(hooksecurefunc, 'TakeInboxMoney', function(i) M.OnTakeMoney(i) end) end
    if type(TakeInboxItem) == 'function' then pcall(hooksecurefunc, 'TakeInboxItem', function(i, a) M.OnTakeItem(i, a) end) end
    if type(AutoLootMailItem) == 'function' then pcall(hooksecurefunc, 'AutoLootMailItem', function(i) M.OnAutoLoot(i) end) end
end
local events = CreateFrame('Frame')
M._events = events
for _, e in ipairs({'MAIL_SHOW', 'MAIL_CLOSED', 'MAIL_INBOX_UPDATE', 'PLAYER_MONEY', 'BAG_UPDATE_DELAYED'}) do
    pcall(events.RegisterEvent, events, e)
end
events:SetScript('OnEvent', function(_, event)
    if event == 'MAIL_SHOW' then mailboxOpen = true; M.CopyInbox()
    elseif event == 'MAIL_CLOSED' then mailboxOpen = false; copy = {}; M.Check()
    elseif event == 'MAIL_INBOX_UPDATE' then M.CopyInbox(); M.Check()
    elseif event == 'PLAYER_MONEY' then M.OnMoney()
    else M.Check() end
end)
