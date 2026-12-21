local addonName, ns = ...
-- NgcFarm Finances (folder NgcFarm_Finances, before 1.3.0 NgcFinances): the finances of the whole WoW account, a module of the NgcFarm ecosystem
-- (NgcFarm -> Modules -> Finances, its own window, /ngcfin).
--
-- Truth: the balance of each character. Every change of GetMoney() becomes a transaction of its own
-- (signed copper); events (loot, merchant, mail, Auction House, trade, quests ...) only describe and
-- attribute that change (Attribution.lua, Mail.lua). One writer: only Core.RecordChange writes a
-- money transaction, so no change of gold can be recorded twice.
--   * the first balance seen of a character is its starting state ("Tracking started"), never income;
--   * a balance that differs at login from the last one recorded (played elsewhere, tracking off) is a
--     "Not tracked" adjustment, never income or an expense;
--   * own transfers (gold mailed between your characters) are neither income nor expenses: the money
--     is "In transit" until the recipient takes it.
--
-- Saved (account-wide, NgcFarm_Finances.toc SavedVariables): NgcFinancesDB = {
--   schema, settings = {enabled, chars, realm, period, retention, goal = {name, amount}},
--   excluded = {[charId] = true}, selected = {[charId] = true},
--   chars = {[charId] = {id, name, full, realm, faction, class, balance, updated, since}},
--   tx = {{id, t, d, h, c, a, cat, desc, src, k, b, tr, p, to, from, m}...}, nextTx,
--   days = {[charId] = {[day] = {i = {[cat] = copper}, e = {[cat] = copper}, t, x, b, n, hi, ht}}},
--        (hi / ht: imported old daily totals without details: income by category, transfers)
--   transfers = {[id] = {id, from, to, toName, fromName, a, sent, sd, subj, state, outTx, inTx, settled}}, nextTransfer,
--   legacy = {[legacyId] = {...}}, migrations = {...} }
-- charId = the character's GUID (stable; never the name). Amounts: whole copper.
local C = {VERSION = '1.3.1', SCHEMA = 1}
ns.C = C
_G.NgcFinances = C

local floor = math.floor
C.CATS = {'loot', 'vendor', 'purchase', 'repair', 'ah', 'mail', 'trade', 'transfer', 'other'}
C.CAT_NAMES = {loot = 'Loot gold', vendor = 'Vendor sales', purchase = 'Purchases', repair = 'Repairs',
    ah = 'Auction House', mail = 'Mail', trade = 'Trade', transfer = 'Own transfer', other = 'Other'}
C.RETENTIONS = {90, 180, 365, 0}            -- days of detailed history (0: keep all)
C.PERIODS = {'today', '7d', '30d', 'range'}
C.PERIOD_NAMES = {today = 'Today', ['7d'] = '7 days', ['30d'] = '30 days', range = 'Range'}
C.version = 0                                -- bumps on every data change (UI caches by it)

local function readable(v) return not (type(issecretvalue) == 'function' and issecretvalue(v)) end
local function num(v)
    if not readable(v) then return nil end
    return type(v) == 'number' and v or tonumber(v)
end
local function str(v)
    if not readable(v) then return nil end
    return type(v) == 'string' and v or nil
end
local function trim(s) return type(s) == 'string' and (s:gsub('^%s+', ''):gsub('%s+$', '')) or '' end
C.num, C.str, C.trim, C.readable = num, str, trim, readable
function C.Now() return num(GetServerTime and GetServerTime()) or num(time and time()) or 0 end
function C.Clock() return num(GetTime and GetTime()) or C.Now() end
local function say(msg) if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage('|cffd9a06bNgcFarm Finances|r: ' .. msg) end end
C.Say = say

-- Listeners (UI): fn(what) with what = 'data', 'settings'.
local listeners = {}
function C.OnChange(fn) listeners[#listeners + 1] = fn end
local soon = false
function C.Changed(what)
    C.version = C.version + 1
    if what == 'now' or not (C_Timer and C_Timer.After) then
        for _, fn in ipairs(listeners) do pcall(fn, 'data') end
        return
    end
    if soon then return end
    soon = true
    C_Timer.After(.2, function()
        soon = false
        for _, fn in ipairs(listeners) do pcall(fn, 'data') end
    end)
end

---------------------------------------------------------------------------------------------
-- Calendar (day numbers since 1970-01-01) and realm time
---------------------------------------------------------------------------------------------
local function daysFromCivil(y, m, d)
    if m <= 2 then y = y - 1 end
    local era = floor(y / 400)
    local yoe = y - era * 400
    local mp = (m + 9) % 12
    local doy = floor((153 * mp + 2) / 5) + d - 1
    local doe = yoe * 365 + floor(yoe / 4) - floor(yoe / 100) + doy
    return era * 146097 + doe - 719468
end
local function civilFromDays(z)
    z = z + 719468
    local era = floor(z / 146097)
    local doe = z - era * 146097
    local yoe = floor((doe - floor(doe / 1460) + floor(doe / 36524) - floor(doe / 146096)) / 365)
    local y = yoe + era * 400
    local doy = doe - (365 * yoe + floor(yoe / 4) - floor(yoe / 100))
    local mp = floor((5 * doy + 2) / 153)
    local d = doy - floor((153 * mp + 2) / 5) + 1
    local m = mp < 10 and mp + 3 or mp - 9
    if m <= 2 then y = y + 1 end
    return y, m, d
end
C.DaysFromCivil, C.CivilFromDays = daysFromCivil, civilFromDays
local WEEKDAYS = {'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'}
function C.DayLabel(day, withYear, withWeekday)
    local y, m, d = civilFromDays(day)
    local s = withYear and ('%02d.%02d.%04d'):format(d, m, y) or ('%02d.%02d'):format(d, m)
    if withWeekday then s = WEEKDAYS[(day + 3) % 7 + 1] .. ' ' .. s end
    return s
end
-- "29.11.2026" / "2026-11-29" / "29.11" (this year) -> day number, or nil.
function C.ParseDay(text, today)
    local s = trim(text)
    local y, m, d = s:match('^(%d%d%d%d)%-(%d%d?)%-(%d%d?)$')
    if not y then d, m, y = s:match('^(%d%d?)%.(%d%d?)%.(%d%d%d%d)$') end
    if not y then
        d, m = s:match('^(%d%d?)%.(%d%d?)%.?$')
        if d and today then y = civilFromDays(today) end
    end
    y, m, d = tonumber(y), tonumber(m), tonumber(d)
    if not (y and m and d) or m < 1 or m > 12 or d < 1 or d > 31 then return nil end
    local day = daysFromCivil(y, m, d)
    local cy, cm = civilFromDays(day)
    if cy ~= y or cm ~= m then return nil end
    return day
end
-- Seconds to add to the server clock (UTC) for realm time, and 'realm' or 'local'.
local offsetCache, offsetAt
function C.Offset()
    local t = C.Now()
    if offsetCache and offsetAt and math.abs(t - offsetAt) < 60 then return offsetCache[1], offsetCache[2] end
    local result
    if GetGameTime then
        local h, mi = GetGameTime()
        h, mi = num(h), num(mi)
        if h and mi then
            local diff = h * 60 + mi - floor(t / 60) % 1440
            while diff > 840 do diff = diff - 1440 end
            while diff <= -720 do diff = diff + 1440 end
            result = {floor(diff / 15 + .5) * 15 * 60, 'realm'}
        end
    end
    if not result then
        local fmt = date or (os and os.date)
        local l, u = fmt and fmt('*t', t), fmt and fmt('!*t', t)
        if type(l) == 'table' and type(u) == 'table' then
            local diff = (daysFromCivil(l.year, l.month, l.day) - daysFromCivil(u.year, u.month, u.day)) * 1440
                + (l.hour - u.hour) * 60 + (l.min - u.min)
            result = {floor(diff / 15 + .5) * 15 * 60, 'local'}
        else
            result = {0, 'local'}
        end
    end
    offsetCache, offsetAt = result, t
    return result[1], result[2]
end
function C.ResetOffset() offsetCache, offsetAt = nil, nil end
function C.DayOf(t, offset)
    local s = t + (offset or C.Offset())
    return floor(s / 86400), floor(s % 86400 / 3600)
end
function C.Today() return (C.DayOf(C.Now())) end
function C.DayStart(day, offset) return day * 86400 - (offset or C.Offset()) end
function C.TimeLabel(t, withDate)
    local s = t + C.Offset()
    local hm = ('%02d:%02d'):format(floor(s % 86400 / 3600), floor(s % 3600 / 60))
    return withDate and (C.DayLabel(floor(s / 86400), true) .. ' ' .. hm) or hm
end
-- "now", "5 min ago", "3 h ago", "2 d ago"
function C.Ago(t)
    if not t then return 'never' end
    local d = C.Now() - t
    if d < 90 then return 'now' end
    if d < 3600 then return ('%d min ago'):format(floor(d / 60)) end
    if d < 86400 then return ('%d h ago'):format(floor(d / 3600)) end
    return ('%d d ago'):format(floor(d / 86400))
end

---------------------------------------------------------------------------------------------
-- Money text
---------------------------------------------------------------------------------------------
-- "12g 34s 5c" with the game's coin colours; signed when asked ("+12g", "-3s 20c").
function C.Money(c, signed, short)
    if type(c) ~= 'number' then return '|cff8f8f94—|r' end
    c = floor(c + .5)
    local sign = c < 0 and '-' or (signed and c > 0 and '+' or '')
    c = math.abs(c)
    local g, s, cc = floor(c / 10000), floor(c / 100) % 100, c % 100
    local G, S, Cc = '|cffffd700g|r', '|cffc7c7cfs|r', '|cffeda55fc|r'
    local parts = {}
    if g > 0 then
        parts[#parts + 1] = (g >= 1000 and C.Thousands(g) or tostring(g)) .. G
        if not short or g < 100 then if s > 0 or (not short and cc > 0) then parts[#parts + 1] = s .. S end end
        if not short and cc > 0 then parts[#parts + 1] = cc .. Cc end
    elseif s > 0 then
        parts[#parts + 1] = s .. S
        if cc > 0 then parts[#parts + 1] = cc .. Cc end
    else
        parts[#parts + 1] = cc .. Cc
    end
    return sign .. table.concat(parts, ' ')
end
function C.Thousands(n)
    local s = tostring(floor(n))
    local out = s:reverse():gsub('(%d%d%d)', '%1 '):reverse()
    return (out:gsub('^ ', ''))
end
-- Axis label: "1.2k g", "350 g", "45 s", "0".
function C.AxisMoney(c)
    c = c or 0
    local sign = c < 0 and '-' or ''
    c = math.abs(c)
    if c == 0 then return '0' end
    local g = c / 10000
    if g >= 1000 then return sign .. (('%.1fk g'):format(g / 1000):gsub('%.0k', 'k')) end
    if g >= 1 then return sign .. ('%d g'):format(floor(g + .5)) end
    if c >= 100 then return sign .. ('%d s'):format(floor(c / 100 + .5)) end
    return sign .. ('%d c'):format(c)
end

---------------------------------------------------------------------------------------------
-- Saved data
---------------------------------------------------------------------------------------------
local function defaults(db)
    if type(db.settings) ~= 'table' then db.settings = {} end
    local s = db.settings
    if s.enabled == nil then s.enabled = true end
    if s.chars ~= 'all' and s.chars ~= 'current' then s.chars = 'all' end
    if s.realm ~= 'all' and s.realm ~= 'current' then s.realm = 'current' end
    if s.period ~= 'today' and s.period ~= '7d' and s.period ~= '30d' then s.period = '7d' end
    local okR = false
    for _, r in ipairs(C.RETENTIONS) do if s.retention == r then okR = true end end
    if not okR then s.retention = 180 end
    if s.goal ~= nil and (type(s.goal) ~= 'table' or not num(s.goal.amount) or s.goal.amount <= 0) then s.goal = nil end
    for _, k in ipairs({'excluded', 'selected', 'chars', 'days', 'transfers', 'legacy', 'migrations', 'ui'}) do
        if type(db[k]) ~= 'table' then db[k] = {} end
    end
    if type(db.tx) ~= 'table' then db.tx = {} end
    db.nextTx = num(db.nextTx) or (#db.tx + 1)
    db.nextTransfer = num(db.nextTransfer) or 1
end
-- 1.3.0 renamed the addon folder NgcFinances -> NgcFarm_Finances, so the game reads its saved
-- variables from WTF\Account\<account>\SavedVariables\NgcFarm_Finances.lua; the NGC updater copies
-- the old NgcFinances.lua there. When nothing was copied yet and the old folder is still installed,
-- nothing is collected or saved (read only, empty), so the old data can still be moved.
function C.OldAddonInstalled()
    local get = (C_AddOns and C_AddOns.GetAddOnInfo) or GetAddOnInfo
    if type(get) ~= 'function' then return false end
    local ok, name, _, _, _, reason = pcall(get, 'NgcFinances')
    return ok and name == 'NgcFinances' and reason ~= 'MISSING'
end
function C.DB()
    if type(NgcFinancesDB) ~= 'table' then
        if C.waiting == nil then C.waiting = C.OldAddonInstalled() end
        NgcFinancesDB = {}
    end
    local db = NgcFinancesDB
    if db ~= C._db then
        defaults(db)
        local schema = num(db.schema) or 0
        C.newer = schema > C.SCHEMA or C.waiting == true -- read it, write nothing
        if schema < C.SCHEMA then db.schema = C.SCHEMA end
        C._db = db
        C.Reindex()
    end
    return db
end
function C.Settings() return C.DB().settings end
function C.Enabled() return C.DB().settings.enabled ~= false and not C.newer end

-- Indexes (not saved): tx by id, tx per char (time order).
local byId = {}
function C.Reindex()
    byId = {}
    local db = C._db
    if not db then return end
    for _, tx in ipairs(db.tx) do byId[tx.id] = tx end
end
function C.Tx(id) return byId[id] end

---------------------------------------------------------------------------------------------
-- Characters. Identity: the GUID. Name, full name ("First Surname" on WoW Forever), realm,
-- faction and class are kept for display and for recognising your characters in mail.
---------------------------------------------------------------------------------------------
local function realmName()
    local r = str(GetRealmName and GetRealmName()) or ''
    return trim(r)
end
C.RealmName = realmName
-- Who is logged in: id (GUID), name, full name, realm, faction, class.
function C.Identity()
    local guid = str(UnitGUID and UnitGUID('player'))
    local name = str(UnitName and UnitName('player'))
    if not guid or guid == '' or not name or name == '' or name == UNKNOWNOBJECT then return nil end
    local first, second = name, nil
    if name:find(' ') then first, second = name:match('^(%S+)%s+(.+)$') end
    local r = realmName()
    local function take(s)
        s = str(s)
        if not second and s and trim(s) ~= '' and trim(s):gsub('%s+', ''):lower() ~= r:gsub('%s+', ''):lower() then second = trim(s) end
    end
    if UnitFullName then local _, s = UnitFullName('player'); take(s) end
    if UnitName then local _, s = UnitName('player'); take(s) end
    if GetPlayerInfoByGUID then
        local ok, _, _, _, _, _, _, s = pcall(GetPlayerInfoByGUID, guid)
        if ok then take(s) end
    end
    local _, classFile = nil, nil
    if UnitClass then _, classFile = UnitClass('player') end
    local faction = str(UnitFactionGroup and UnitFactionGroup('player'))
    if faction == 'Neutral' or faction == '' then faction = nil end
    return {id = guid, name = first, full = second and (first .. ' ' .. second) or first, realm = r,
        faction = faction, class = str(classFile)}
end
function C.Me() return C.myId and C.DB().chars[C.myId] or nil end
function C.MyId() return C.myId end
function C.Char(id) return id and C.DB().chars[id] or nil end
function C.CharName(id)
    local c = C.Char(id)
    if c then return c.full or c.name or '?' end
    local l = id and C.DB().legacy[id]
    if l then return l.label end
    return '?'
end
-- A name as one comparable string: letters without spaces and dashes, lower case.
local function norm(s) return (trim(s):gsub('[%s%-]+', ''):lower()) end
C.Norm = norm
-- Your characters matching a name from mail or a trade ("Ada Bank", "Ada-Bank", "Ada", "Ada-Realm").
-- exact: full name or "name-realm" matched; loose: only the first name matched (ambiguous on Forever).
function C.FindCharacters(text, realm)
    local s = trim(text)
    if s == '' then return {}, false end
    local here = realm or (C.Me() and C.Me().realm) or realmName()
    local n, r = s:match('^([^%-]+)%-(.+)$')
    local exact, loose = {}, {}
    for id, c in pairs(C.DB().chars) do
        local sameRealm = norm(c.realm or '') == norm(here)
        if norm(c.full or '') == norm(s) and sameRealm then exact[#exact + 1] = id
        elseif n and r then
            -- "First-Surname" (Forever) or "Name-Realm"
            if norm(c.full or '') == norm(n .. r) and sameRealm then exact[#exact + 1] = id
            elseif norm(c.name or '') == norm(n) and norm(c.realm or '') == norm(r) then exact[#exact + 1] = id end
        elseif norm(c.name or '') == norm(s) and sameRealm then
            if not c.full or norm(c.full) == norm(c.name) then exact[#exact + 1] = id else loose[#loose + 1] = id end
        end
    end
    if #exact > 0 then return exact, true end
    return loose, false
end
-- One character id for a name, only when the match is certain (one exact match, or one loose match
-- when no other character of yours shares that first name).
function C.ResolveCharacter(text, realm)
    local list, exact = C.FindCharacters(text, realm)
    if #list == 1 then return list[1], exact end
    return nil, exact
end

---------------------------------------------------------------------------------------------
-- Daily totals per character (kept when old details are trimmed)
---------------------------------------------------------------------------------------------
local function dayOf(charId, day, create)
    local db = C.DB()
    local per = db.days[charId]
    if not per then
        if not create then return nil end
        per = {}; db.days[charId] = per
    end
    local d = per[day]
    if not d and create then d = {i = {}, e = {}, t = 0, x = 0, n = 0}; per[day] = d end
    return d
end
C.DayRecord = dayOf
-- External = counts as income or an expense (not transfers, starting states or adjustments).
function C.IsExternal(tx) return tx.k ~= 'init' and tx.k ~= 'adj' and tx.cat ~= 'transfer' end
local function addTo(d, tx)
    local a = tx.a or 0
    d.n = d.n + 1
    if tx.k == 'init' then
        -- the starting balance: neither income nor an expense
    elseif tx.k == 'adj' then d.x = d.x + a
    elseif tx.cat == 'transfer' then d.t = d.t + a
    elseif a > 0 then d.i[tx.cat] = (d.i[tx.cat] or 0) + a
    elseif a < 0 then d.e[tx.cat] = (d.e[tx.cat] or 0) + a end
    if tx.b then d.b = tx.b end
end
-- A day's totals again from its details (after a change of category or a split). Days whose details
-- were trimmed keep their totals: such days cannot be reclassified (their details are gone).
function C.RollDay(charId, day)
    local d = dayOf(charId, day, true)
    local b = d.b
    local fresh = {i = {}, e = {}, t = 0, x = 0, n = 0, hi = d.hi, ht = d.ht}
    local last
    for _, tx in ipairs(C.DB().tx) do
        if tx.c == charId and tx.d == day then addTo(fresh, tx); if tx.b then last = tx.b end end
    end
    fresh.b = last or b
    C.DB().days[charId][day] = fresh
end

---------------------------------------------------------------------------------------------
-- Writing transactions
---------------------------------------------------------------------------------------------
-- tx fields: a (signed copper), cat, desc, src, k ('init' | 'adj' | 'hist' | nil), b (balance after),
-- tr (transfer id), p (attribution not confirmed by an event yet), to / from (names), c (char), t.
function C.Append(tx)
    local db = C.DB()
    tx.id = db.nextTx
    db.nextTx = db.nextTx + 1
    tx.t = tx.t or C.Now()
    if not tx.d then tx.d, tx.h = C.DayOf(tx.t) end
    tx.cat = C.CAT_NAMES[tx.cat or ''] and tx.cat or 'other'
    db.tx[#db.tx + 1] = tx
    byId[tx.id] = tx
    addTo(dayOf(tx.c, tx.d, true), tx)
    return tx
end

-- Set a character's balance as seen now (login): starting state or a "Not tracked" adjustment.
function C.Snapshot(me, money)
    if C.newer then return end
    local db = C.DB()
    local c = db.chars[me.id]
    local t = C.Now()
    local created = false
    if not c then
        c = {id = me.id, since = t}
        db.chars[me.id] = c
        created = true
    end
    c.name, c.full, c.realm = me.name, me.full, me.realm
    if me.faction then c.faction = me.faction end
    if me.class then c.class = me.class end
    C.myId = me.id
    if not C.Enabled() then return c end
    if c.balance == nil then
        c.balance, c.updated = money, t
        C.Append({c = me.id, t = t, a = money, b = money, k = 'init', cat = 'other', src = 'balance',
            desc = 'Tracking started'})
        if not c.since then c.since = t end
        if ns.A and ns.A.OnNewCharacter then ns.A.OnNewCharacter(c) end
        if ns.Migrate and ns.Migrate.OnNewCharacter then ns.Migrate.OnNewCharacter(c) end
        C.Changed()
    elseif c.balance ~= money then
        local a = money - c.balance
        c.balance, c.updated = money, t
        C.Append({c = me.id, t = t, a = a, b = money, k = 'adj', cat = 'other', src = 'balance',
            desc = 'Not tracked (changed while NgcFarm Finances was not watching)'})
        C.Changed()
    else
        c.updated = t
        local d = dayOf(me.id, C.Today(), true)
        d.b = money
    end
    if created then C.Changed() end
    return c
end

-- The one writer of money changes: delta copper on this character, split into attributed parts
-- (Attribution.lua). parts = {{a, cat, desc, src, p, to, from, transfer = {...}}...}, sum = delta.
function C.RecordChange(delta, parts)
    local me = C.Me()
    if not me or C.newer or not C.Enabled() or delta == 0 then return {} end
    local t = C.Now()
    local bal = me.balance or 0
    local out = {}
    for _, p in ipairs(parts) do
        bal = bal + p.a
        local tx = C.Append({c = me.id, t = t, a = p.a, b = bal, cat = p.cat, desc = p.desc, src = p.src, p = p.p or nil,
            to = p.to, from = p.from, ctx = p.ctx})
        if p.transfer and ns.A and ns.A.StartTransfer then ns.A.StartTransfer(tx, p.transfer) end
        if p.settle and ns.A and ns.A.SettleTransfer then ns.A.SettleTransfer(p.settle, tx, p.settleState) end
        out[#out + 1] = tx
    end
    me.balance, me.updated = bal, t
    C.Changed()
    return out
end

-- Reclassify a transaction (an event described it after the money moved, or you marked it).
function C.Describe(tx, info)
    if not tx then return false end
    for _, k in ipairs({'cat', 'desc', 'src', 'to', 'from'}) do if info[k] ~= nil then tx[k] = info[k] end end
    if info.p == false then tx.p = nil end
    if info.m then tx.m = true end
    C.RollDay(tx.c, tx.d)
    C.Changed()
    return true
end

-- Split amount a (same sign, smaller) off transaction tx into a new transaction right after it.
function C.Split(tx, a, info)
    if not tx or a == 0 or a == tx.a or (a > 0) ~= (tx.a > 0) or math.abs(a) >= math.abs(tx.a) then return nil end
    local db = C.DB()
    local before = (tx.b or 0) - tx.a
    tx.a = tx.a - a
    if tx.b then tx.b = before + tx.a end
    local new = {c = tx.c, t = tx.t, d = tx.d, h = tx.h, a = a, b = tx.b and (before + tx.a + a) or nil,
        cat = info.cat or tx.cat, desc = info.desc or tx.desc, src = info.src or tx.src, to = info.to, from = info.from,
        p = nil, ctx = tx.ctx}
    new.id = db.nextTx
    db.nextTx = db.nextTx + 1
    -- keep time order: the new part right after the old one
    local pos = #db.tx + 1
    for i, x in ipairs(db.tx) do if x == tx then pos = i + 1 end end
    table.insert(db.tx, pos, new)
    byId[new.id] = new
    C.RollDay(tx.c, tx.d)
    C.Changed()
    return new
end

---------------------------------------------------------------------------------------------
-- Retention: details older than the setting are dropped; daily totals stay (charts and balances
-- remain right). Transactions of a transfer still in transit are always kept.
---------------------------------------------------------------------------------------------
function C.Prune(today)
    local db = C.DB()
    local keep = db.settings.retention or 180
    if keep <= 0 or C.newer then return 0 end
    today = today or C.Today()
    local cut = today - keep
    local open = {}
    for _, tr in pairs(db.transfers) do
        if tr.state == 'transit' then
            if tr.outTx then open[tr.outTx] = true end
            if tr.inTx then open[tr.inTx] = true end
        end
    end
    local kept, dropped = {}, 0
    for _, tx in ipairs(db.tx) do
        if tx.d >= cut or open[tx.id] or tx.k == 'init' then kept[#kept + 1] = tx else dropped = dropped + 1 end
    end
    if dropped > 0 then
        db.tx = kept
        C.Reindex()
        C.Changed()
    end
    return dropped
end

---------------------------------------------------------------------------------------------
-- Settings changes
---------------------------------------------------------------------------------------------
function C.SetExcluded(id, on)
    C.DB().excluded[id] = on and true or nil
    C.Changed('now')
end
function C.IsExcluded(id) return C.DB().excluded[id] == true end
function C.SetGoal(name, amount)
    local s = C.Settings()
    amount = num(amount)
    if not amount or amount <= 0 then s.goal = nil
    else s.goal = {name = trim(name) ~= '' and trim(name):sub(1, 40) or 'Goal', amount = floor(amount)} end
    C.Changed('now')
    return true
end
function C.SetSetting(key, value)
    local s = C.Settings()
    s[key] = value
    defaults(C.DB())
    if key == 'retention' then C.Prune() end
    C.Changed('now')
end

---------------------------------------------------------------------------------------------
-- Public interface for the other modules (NgcFarm, Mailer, Destroyer): NgcFinancesAPI.
-- NgcFinances owns the history; a module only describes a money change it causes. Nothing breaks
-- when NgcFinances is not loaded: check `NgcFinancesAPI and NgcFinancesAPI.Available()`.
--   NgcFinancesAPI.Available()                    -> true when tracking can be used
--   NgcFinancesAPI.Open(tab, filter)              -> opens the window ('overview', 'characters', 'history', 'settings')
--   NgcFinancesAPI.Describe({amount = signed copper, category = 'mail', description = '...', source = 'mailer'})
--        a hint for the next (or a just recorded) change of exactly that amount on this character;
--        it never records money by itself
--   NgcFinancesAPI.FindCharacter(name, realm)     -> {name, full, realm, faction, class, exact} of your character,
--        or nil; exact = false when only a unique first name matched (use it for hints, not for refusals)
--   NgcFinancesAPI.AccountGold()                  -> on characters, in transit (copper; known balances)
---------------------------------------------------------------------------------------------
local API = type(_G.NgcFinancesAPI) == 'table' and _G.NgcFinancesAPI or {}
_G.NgcFinancesAPI = API
API.VERSION = 1
function API.Available() return C.Enabled() and C.myId ~= nil end
function API.Open(tab, filter) return ns.UI and ns.UI.Open and ns.UI.Open(tab, filter) or false end
function API.Describe(info)
    if type(info) ~= 'table' or not ns.A then return false end
    local a = num(info.amount)
    if not a or a == 0 then return false end
    return ns.A.AddHint({a = floor(a), late = true, window = 10, src = str(info.source) or 'module',
        parts = {{a = floor(a), cat = C.CAT_NAMES[info.category or ''] and info.category or 'other',
            desc = str(info.description), src = str(info.source) or 'module'}}})
end
function API.FindCharacter(name, realm)
    local id, exact = C.ResolveCharacter(name, realm)
    local c = id and C.Char(id)
    if not c then return nil end
    return {name = c.name, full = c.full, realm = c.realm, faction = c.faction, class = c.class, exact = exact and true or false}
end
function API.AccountGold()
    local on, transit = 0, 0
    for _, c in pairs(C.DB().chars) do on = on + (c.balance or 0) end
    for _, tr in pairs(C.DB().transfers) do if tr.state == 'transit' then transit = transit + (tr.a or 0) end end
    return on, transit
end
C.API = API

---------------------------------------------------------------------------------------------
-- Login and money events
---------------------------------------------------------------------------------------------
function C.Login()
    local me = C.Identity()
    if not me then return false end
    local money = num(GetMoney and GetMoney())
    if not money then return false end
    C.Snapshot(me, money)
    if ns.Migrate then ns.Migrate.Run() end
    C.Prune()
    C.ready = true
    return true
end

function C.OnMoney()
    if not C.ready then C.Login(); return end
    local me = C.Me()
    local money = num(GetMoney and GetMoney())
    if not (me and money) then return end
    if not C.Enabled() then return end
    if me.balance == nil then C.Snapshot(C.Identity() or me, money); return end
    local delta = money - me.balance
    if delta == 0 then return end
    if ns.A then ns.A.OnDelta(delta) else C.RecordChange(delta, {{a = delta, cat = 'other', desc = 'Unknown source', src = 'balance', p = true}}) end
end

local events = CreateFrame('Frame')
C._events = events
for _, e in ipairs({'ADDON_LOADED', 'PLAYER_LOGIN', 'PLAYER_ENTERING_WORLD', 'PLAYER_MONEY', 'PLAYER_LOGOUT'}) do
    pcall(events.RegisterEvent, events, e)
end
events:SetScript('OnEvent', function(_, event, arg1)
    if event == 'ADDON_LOADED' then
        if arg1 == addonName then
            C.DB()
            if C.waiting then say('|cffff7070the data of the old NgcFinances folder was not moved yet: nothing is recorded. Close WoW and run the NGC updater (or copy SavedVariables\\NgcFinances.lua to NgcFarm_Finances.lua).|r') end
        end
    elseif event == 'PLAYER_LOGIN' or event == 'PLAYER_ENTERING_WORLD' then
        C.ResetOffset()
        if not C.ready then C.Login() end
    elseif event == 'PLAYER_MONEY' then
        C.OnMoney()
    elseif event == 'PLAYER_LOGOUT' then
        if C.waiting then NgcFinancesDB = nil; return end   -- keep the old data movable
        local me = C.Me()
        local money = num(GetMoney and GetMoney())
        if me and money and C.Enabled() and me.balance == money then me.updated = C.Now() end
    end
end)
