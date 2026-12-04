local _, ns = ...
-- NgcFinances: what the window shows, computed from the saved data (Core) on demand and cached by
-- the data version (never per frame).
--   scope   which characters: 'all' / 'current' / 'selected' (Characters), and which realm:
--           'current' / 'all' / a realm name. Excluded characters stay out of every summary (their
--           history stays); only "Current" shows the logged-in character even when excluded.
--   period  'today' / '7d' / '30d' / 'range' (from, to: day numbers, realm time).
-- Account gold = the last known balance of each character in the scope + gold in transit (own
-- transfers sent and not taken yet). Income / Expenses / Net change = external money only: no own
-- transfers, no starting balances, no "Not tracked" adjustments. Item values (NgcFarm loot value,
-- AH prices) never enter any of these numbers.
local C = ns.C
local R = {FORECAST_MIN = 7, FORECAST_BASE = 28}
ns.R = R

local floor = math.floor
local function realmKey(r) return C.Norm(r or '') end

-- Filter state of the window (this session), starting from the defaults in Settings.
function R.Filter()
    if not R.filter then
        local s = C.Settings()
        R.filter = {chars = s.chars, realm = s.realm, period = s.period}
    end
    return R.filter
end
function R.ResetFilter() R.filter = nil end

function R.CurrentRealm()
    local me = C.Me()
    return me and me.realm or C.RealmName()
end
-- Realms with data: {key, name}; name '' = the realm-less server (WoW Forever).
function R.Realms()
    local seen, out = {}, {}
    for _, c in pairs(C.DB().chars) do
        local k = realmKey(c.realm)
        if not seen[k] then seen[k] = true; out[#out + 1] = {key = k, name = c.realm or ''} end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end
function R.RealmLabel(r)
    if r == 'all' then return 'All realms' end
    if r == 'current' or r == nil then return 'Current realm' end
    for _, x in ipairs(R.Realms()) do if x.key == r then return x.name ~= '' and x.name or 'No realm' end end
    return tostring(r)
end
local function realmMatches(f, realm)
    if f.realm == 'all' then return true end
    local want = f.realm == 'current' and realmKey(R.CurrentRealm()) or f.realm
    return realmKey(realm) == want
end

-- Characters (and imported old Mailer keys) in the scope: ids, set, label.
function R.Scope(f)
    f = f or R.Filter()
    local db = C.DB()
    local ids, set = {}, {}
    local me = C.MyId()
    for id, c in pairs(db.chars) do
        local ok = realmMatches(f, c.realm)
        if ok then
            if f.chars == 'current' then ok = id == me
            elseif f.chars == 'selected' then ok = db.selected[id] == true and not db.excluded[id]
            else ok = not db.excluded[id] end
        end
        if ok then ids[#ids + 1] = id; set[id] = true end
    end
    -- imported entries not assigned to a character count with "All" only
    if f.chars == 'all' then
        for id, l in pairs(db.legacy) do
            if not l.assigned and realmMatches(f, l.realm) then set[id] = true end
        end
    end
    table.sort(ids, function(a, b) return C.CharName(a) < C.CharName(b) end)
    local label
    if f.chars == 'current' then label = C.CharName(me)
    elseif f.chars == 'selected' then label = ('%d selected'):format(#ids)
    else label = 'All characters' end
    return {ids = ids, set = set, label = label .. ' · ' .. R.RealmLabel(f.realm), f = f}
end

function R.PeriodDays(f, today)
    f = f or R.Filter()
    today = today or C.Today()
    if f.period == 'today' then return today, today end
    if f.period == '30d' then return today - 29, today end
    if f.period == 'range' and f.from and f.to then
        local a, b = f.from, f.to
        if a > b then a, b = b, a end
        return a, math.min(b, today)
    end
    return today - 6, today
end

---------------------------------------------------------------------------------------------
-- Balances
---------------------------------------------------------------------------------------------
-- Sorted days with a closing balance per character (cached by data version).
local closes, closesVersion = {}, -1
local function closeList(id)
    if closesVersion ~= C.version then closes, closesVersion = {}, C.version end
    local l = closes[id]
    if l then return l end
    l = {}
    for day, d in pairs(C.DB().days[id] or {}) do if type(day) == 'number' and d.b then l[#l + 1] = day end end
    table.sort(l)
    closes[id] = l
    return l
end
-- A character's balance at the end of day `day` (nil before it was tracked).
function R.BalanceAt(id, day)
    local c = C.Char(id)
    if not c or not c.since then return nil end
    if day < C.DayOf(c.since) then return nil end
    local l = closeList(id)
    local lo, hi, found = 1, #l, nil
    while lo <= hi do
        local mid = floor((lo + hi) / 2)
        if l[mid] <= day then found = l[mid]; lo = mid + 1 else hi = mid - 1 end
    end
    if not found then return nil end
    return C.DB().days[id][found].b
end
-- Gold in transit in the scope at time t (nil t: now). A transfer counts when either end is in scope.
function R.TransitAt(set, t)
    local sum, list = 0, {}
    for _, tr in pairs(C.DB().transfers) do
        if (set[tr.from] or (tr.to and set[tr.to])) and (not t or tr.sent <= t) then
            local open = tr.state == 'transit' or (t and tr.settled and tr.settled > t)
            if open then sum = sum + (tr.a or 0); list[#list + 1] = tr end
        end
    end
    table.sort(list, function(a, b) return a.sent < b.sent end)
    return sum, list
end

function R.AccountGold(scope)
    scope = scope or R.Scope()
    local rows, on = {}, 0
    for _, id in ipairs(scope.ids) do
        local c = C.Char(id)
        if c and c.balance then
            on = on + c.balance
            rows[#rows + 1] = {id = id, name = C.CharName(id), balance = c.balance, updated = c.updated, live = id == C.MyId()}
        end
    end
    table.sort(rows, function(a, b) return a.balance > b.balance end)
    local transit, list = R.TransitAt(scope.set)
    return {on = on, transit = transit, total = on + transit, rows = rows, transfers = list}
end

---------------------------------------------------------------------------------------------
-- Period sums
---------------------------------------------------------------------------------------------
local function sumDays(set, d0, d1, into)
    into = into or {inc = 0, exp = 0, i = {}, e = {}, t = 0, x = 0, hist = 0}
    local db = C.DB()
    for id in pairs(set) do
        local per = db.days[id]
        if per then
            for day = d0, d1 do
                local d = per[day]
                if d then
                    for cat, v in pairs(d.i) do into.i[cat] = (into.i[cat] or 0) + v; into.inc = into.inc + v end
                    for cat, v in pairs(d.e) do into.e[cat] = (into.e[cat] or 0) + v; into.exp = into.exp + v end
                    if d.hi then for cat, v in pairs(d.hi) do into.i[cat] = (into.i[cat] or 0) + v; into.inc = into.inc + v; into.hist = into.hist + v end end
                    into.t = into.t + (d.t or 0) + (d.ht or 0)
                    into.x = into.x + (d.x or 0)
                end
            end
        end
    end
    return into
end
R.SumDays = sumDays
-- Imported (historical, income-only) entries in the period, from details.
local function histIn(set, d0, d1)
    local n, sum = 0, 0
    for _, tx in ipairs(C.DB().tx) do
        if tx.k == 'hist' and set[tx.c] and tx.d >= d0 and tx.d <= d1 then n, sum = n + 1, sum + tx.a end
    end
    return n, sum
end

-- First day every... the earliest start of tracking among the scope's characters.
function R.TrackedFrom(scope)
    local first
    for _, id in ipairs(scope.ids) do
        local c = C.Char(id)
        if c and c.since and (not first or c.since < first) then first = c.since end
    end
    return first
end

-- Average external net per full day (after the first, partial day of tracking, before today).
function R.DailyAverage(scope, d0, d1, today)
    local since = R.TrackedFrom(scope)
    if not since then return {n = 0} end
    local first = math.max(d0, C.DayOf(since) + 1)
    local last = math.min(d1, today - 1)
    if last < first then return {n = 0, from = first, to = last} end
    local s = sumDays(scope.set, first, last)
    local n = last - first + 1
    local hist = s.hist
    return {n = n, from = first, to = last, value = floor((s.inc - hist + s.exp) / n + .5), inc = s.inc - hist, exp = s.exp}
end

---------------------------------------------------------------------------------------------
-- Chart buckets: hours (Today), days, or weeks (more than 62 days)
---------------------------------------------------------------------------------------------
local function balanceSum(ids, day)
    local sum, any = 0, false
    for _, id in ipairs(ids) do
        local b = R.BalanceAt(id, day)
        if b then sum = sum + b; any = true end
    end
    return any and sum or nil
end
local function markersIn(ids, t0, t1)
    local out = {}
    for _, id in ipairs(ids) do
        local c = C.Char(id)
        if c and c.since and c.since >= t0 and c.since < t1 then
            local init
            for _, tx in ipairs(C.DB().tx) do if tx.c == id and tx.k == 'init' then init = tx.a; break end end
            out[#out + 1] = {id = id, name = C.CharName(id), balance = init}
        end
    end
    return out
end

function R.Buckets(scope, d0, d1, today)
    local offset = C.Offset()
    local out = {}
    local tNow = C.Now()
    if d0 == d1 and d0 == today then
        -- Today by hour, from details
        local _, hourNow = C.DayOf(tNow, offset)
        local start = C.DayStart(today, offset)
        local inc, exp = {}, {}
        for h = 0, 23 do inc[h], exp[h] = 0, 0 end
        local last = {}
        for _, id in ipairs(scope.ids) do last[id] = R.BalanceAt(id, today - 1) end
        local txs = {}
        for _, tx in ipairs(C.DB().tx) do
            if tx.d == today and scope.set[tx.c] then txs[#txs + 1] = tx end
        end
        table.sort(txs, function(a, b) return a.t < b.t or (a.t == b.t and a.id < b.id) end)
        local k = 1
        for h = 0, 23 do
            local tEnd = start + (h + 1) * 3600
            while txs[k] and txs[k].t < tEnd do
                local tx = txs[k]
                if C.IsExternal(tx) then
                    if tx.a > 0 then inc[h] = inc[h] + tx.a else exp[h] = exp[h] + tx.a end
                end
                if tx.b and C.Char(tx.c) then last[tx.c] = tx.b end
                k = k + 1
            end
            local b = {label = ('%02d:00'):format(h), hour = h, day = today, t0 = start + h * 3600, t1 = tEnd,
                inc = inc[h], exp = exp[h]}
            if h > hourNow then b.future = true else
                local sum, any = 0, false
                for _, id in ipairs(scope.ids) do if last[id] then sum = sum + last[id]; any = true end end
                if any then b.balance = sum + R.TransitAt(scope.set, math.min(tEnd, tNow)) end
                if h == hourNow then b.partial = true end
            end
            b.markers = markersIn(scope.ids, b.t0, b.t1)
            out[#out + 1] = b
        end
        return out, 'hour'
    end
    local span = d1 - d0 + 1
    local week = span > 62
    local d = d0
    while d <= d1 do
        local lastDay = week and math.min(d1, d + 6) or d
        local s = sumDays(scope.set, d, lastDay)
        local tEnd = math.min(C.DayStart(lastDay + 1, offset), tNow)
        local b = {day = d, last = lastDay, inc = s.inc, exp = s.exp, hist = s.hist, t0 = C.DayStart(d, offset), t1 = tEnd,
            label = week and (C.DayLabel(d) .. '–' .. C.DayLabel(lastDay)) or C.DayLabel(d)}
        local bal = balanceSum(scope.ids, lastDay)
        if bal then b.balance = bal + R.TransitAt(scope.set, tEnd) end
        if lastDay >= today then b.partial = true end
        b.markers = markersIn(scope.ids, b.t0, C.DayStart(lastDay + 1, offset))
        out[#out + 1] = b
        d = lastDay + 1
    end
    return out, week and 'week' or 'day'
end

---------------------------------------------------------------------------------------------
-- Overview (cached)
---------------------------------------------------------------------------------------------
local cache = {}
function R.Overview(f)
    f = f or R.Filter()
    local today = C.Today()
    local key = table.concat({C.version, f.chars, f.realm, f.period, tostring(f.from), tostring(f.to), today,
        f.period == 'today' and floor(C.Now() / 300) or 0}, ':')
    if cache.key == key then return cache.value end
    local scope = R.Scope(f)
    local d0, d1 = R.PeriodDays(f, today)
    local r = {scope = scope, from = d0, to = d1, today = today, period = f.period}
    r.gold = R.AccountGold(scope)
    local s = sumDays(scope.set, d0, d1)
    r.income, r.expense, r.net = s.inc, s.exp, s.inc + s.exp
    r.cats = {inc = s.i, exp = s.e}
    r.transfers, r.adjust, r.hist = s.t, s.x, s.hist
    r.histN = histIn(scope.set, d0, d1)
    r.buckets, r.unit = R.Buckets(scope, d0, d1, today)
    r.avg = R.DailyAverage(scope, d0, d1, today)
    r.since = R.TrackedFrom(scope)
    local any = false
    for _, b in ipairs(r.buckets) do if b.balance or b.inc ~= 0 or b.exp ~= 0 then any = true end end
    r.empty = #scope.ids == 0 and r.income == 0
    r.noData = not any
    r.goal = R.Goal(scope, r.gold)
    cache.key, cache.value = key, r
    return r
end
function R.Invalidate() cache = {} end

-- Category rows (largest first): {cat, label, value}
function R.CategoryRows(map, sign)
    local out = {}
    for cat, v in pairs(map) do
        if v ~= 0 then out[#out + 1] = {cat = cat, label = C.CAT_NAMES[cat] or cat, value = v} end
    end
    table.sort(out, function(a, b) return math.abs(a.value) > math.abs(b.value) end)
    return out
end

---------------------------------------------------------------------------------------------
-- Savings goal and forecast
---------------------------------------------------------------------------------------------
function R.Goal(scope, gold)
    local g = C.Settings().goal
    if not g then return nil end
    gold = gold or R.AccountGold(scope)
    local cur = gold.total
    local out = {name = g.name, amount = g.amount, current = cur, pct = math.max(0, math.min(1, cur / g.amount)), left = math.max(0, g.amount - cur)}
    if out.left == 0 then out.reached = true; return out end
    local today = C.Today()
    local since = R.TrackedFrom(scope)
    if not since then out.reason = 'No data yet'; return out end
    local first = math.max(today - R.FORECAST_BASE, C.DayOf(since) + 1)
    local last = today - 1
    local n = last - first + 1
    out.basis = {n = math.max(0, n), from = first, to = last}
    if n < R.FORECAST_MIN then
        out.reason = ('Needs %d full days of data (%d so far)'):format(R.FORECAST_MIN, math.max(0, n))
        return out
    end
    local s = sumDays(scope.set, first, last)
    local avg = (s.inc - s.hist + s.exp) / n
    out.basis.avg = avg
    if avg <= 0 then out.reason = 'Daily balance is not positive'; return out end
    local days = math.ceil(out.left / avg)
    out.days = days
    out.day = today + days
    return out
end

---------------------------------------------------------------------------------------------
-- History
---------------------------------------------------------------------------------------------
-- filter: {from, to (days, nil = all), char (id), realm ('all' / 'current' / key), cat, type
-- ('all' / 'income' / 'expense' / 'transfer'), text}. Newest first.
local histCache = {}
function R.History(h)
    h = h or {}
    local key = table.concat({C.version, tostring(h.from), tostring(h.to), tostring(h.char), tostring(h.realm),
        tostring(h.cat), tostring(h.type), tostring(h.text)}, ':')
    if histCache.key == key then return histCache.list, histCache.sums end
    local db = C.DB()
    local text = h.text and C.trim(h.text):lower() or ''
    if text == '' then text = nil end
    local want = h.realm and h.realm ~= 'all' and (h.realm == 'current' and realmKey(R.CurrentRealm()) or h.realm) or nil
    local out, sums = {}, {inc = 0, exp = 0, tr = 0}
    for _, tx in ipairs(db.tx) do
        local ok = (not h.from or tx.d >= h.from) and (not h.to or tx.d <= h.to)
        if ok and h.char then ok = tx.c == h.char end
        if ok and want then
            local c = C.Char(tx.c)
            local r = c and c.realm or (db.legacy[tx.c] and db.legacy[tx.c].realm) or ''
            ok = realmKey(r) == want
        end
        if ok and h.cat then ok = tx.cat == h.cat and tx.k ~= 'init' and tx.k ~= 'adj' end
        if ok and h.type and h.type ~= 'all' then
            if h.type == 'transfer' then ok = tx.cat == 'transfer' and not tx.k
            elseif h.type == 'income' then ok = C.IsExternal(tx) and tx.a > 0
            elseif h.type == 'expense' then ok = C.IsExternal(tx) and tx.a < 0 end
        end
        if ok and text then
            local hay = table.concat({tx.desc or '', C.CharName(tx.c), C.CAT_NAMES[tx.cat] or '', tx.from or '', tx.to or ''}, ' '):lower()
            ok = hay:find(text, 1, true) ~= nil
        end
        if ok then
            out[#out + 1] = tx
            if C.IsExternal(tx) then
                if tx.a > 0 then sums.inc = sums.inc + tx.a else sums.exp = sums.exp + tx.a end
            elseif tx.cat == 'transfer' and not tx.k then sums.tr = sums.tr + 1 end
        end
    end
    table.sort(out, function(a, b) if a.t ~= b.t then return a.t > b.t end; return a.id > b.id end)
    histCache = {key = key, list = out, sums = sums}
    return out, sums
end

-- Kind of a row for colour and sign: 'income', 'expense', 'transfer', 'neutral' (start, not tracked).
function R.RowKind(tx)
    if tx.k == 'init' or tx.k == 'adj' then return 'neutral' end
    if tx.cat == 'transfer' then return 'transfer' end
    return tx.a >= 0 and 'income' or 'expense'
end

-- Characters table rows: {id, name, realm, class, balance, share, updated, live, excluded}
function R.Characters(sort, desc)
    local db = C.DB()
    local rows, total = {}, 0
    for id, c in pairs(db.chars) do
        if c.balance and not db.excluded[id] then total = total + c.balance end
    end
    for id, c in pairs(db.chars) do
        rows[#rows + 1] = {id = id, name = C.CharName(id), realm = c.realm or '', class = c.class, faction = c.faction,
            balance = c.balance, updated = c.updated, live = id == C.MyId(), excluded = db.excluded[id] == true,
            share = (not db.excluded[id] and total > 0 and c.balance) and c.balance / total or nil}
    end
    sort = sort or 'gold'
    table.sort(rows, function(a, b)
        local x, y
        if sort == 'name' then x, y = a.name:lower(), b.name:lower()
        elseif sort == 'updated' then x, y = a.updated or 0, b.updated or 0
        else x, y = a.balance or -1, b.balance or -1 end
        if x == y then return a.name < b.name end
        if desc then return x > y end
        return x < y
    end)
    return rows, total
end
