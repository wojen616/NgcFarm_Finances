local _, ns = ...
-- NgcFinances: schema versions and the import of the old finances of NgcFarm Mailer (0.8-0.9:
-- NgcFarmDB.modules.mailer.finance, account-wide, one record per character key).
--
-- What the old data is: money this character took from mail (AH sales with item, price, cut and
-- deposit; player mail; COD; returned mail) plus auctions that came back (no money). It has no
-- balances and no expenses. So:
--   * every old money take becomes a "historical" transaction (k = 'hist'): its category from the
--     old kind (AH sale / refund -> Auction House, transfer -> Own transfer, player / COD / returned /
--     unknown -> Mail, system -> Other, your own marks kept); no balance, never an initial state;
--   * old daily totals for days without details (older than 90 days) become historical day totals;
--   * expired / cancelled auctions (no money) are not imported (counted in the report);
--   * a record whose key names one character ("First-Surname", with its full name saved) goes to that
--     character as soon as it is known here; a key with only a first name ("Ngc-", from before Mailer
--     0.9 on WoW Forever: several characters may share it) stays "unassigned" until you assign it
--     (Settings -> Imported data). Nothing is split or guessed;
--   * the old period becomes the default here (the old character scope does not: All stays); the old weekly / monthly AH goal
--     is not a savings goal and is not carried over (reported);
--   * each old entry is imported once (key + id remembered); only entries from before the first run
--     are imported, so an old Mailer still running later can never add a second copy;
--   * when every entry is imported, the old table is removed from NgcFarmDB (one owner of history).
-- Run at every login; safe to run again (it only adds what was not imported yet).
local C = ns.C
local Mig = {MAILER = 1}
ns.Migrate = Mig

local num, str = C.num, C.str

local KIND_CAT = {ah_sale = 'ah', ah_refund = 'ah', transfer = 'transfer', cod = 'mail', returned = 'mail',
    player = 'mail', unknown = 'mail', system = 'other'}
local KIND_DESC = {ah_refund = 'Outbid: bid returned', cod = 'COD payment', returned = 'Returned mail',
    system = 'System mail', unknown = 'Mail (source not recognised)'}

local function oldTable()
    local db = type(NgcFarmDB) == 'table' and NgcFarmDB
    local m = db and type(db.modules) == 'table' and db.modules.mailer
    local f = type(m) == 'table' and m.finance
    if type(f) ~= 'table' or type(f.chars) ~= 'table' then return nil, m end
    return f, m
end

-- The legacy id of an old key ("legacy:Ngc-") and its record (label, full name when known).
local function legacyOf(key, c)
    local db = C.DB()
    local id = 'legacy:' .. key
    local l = db.legacy[id]
    if not l then
        local first = key:match('^([^%-]*)%-') or key
        local rest = key:match('^[^%-]*%-(.*)$') or ''
        local full = str(c.name)
        if not full and rest ~= '' and C.RealmName() == '' then full = first .. ' ' .. rest end   -- "First-Surname"
        l = {id = id, key = key, first = first, full = full, faction = str(c.faction), realm = str(c.realm) or '',
            label = (full or first) .. (full and '' or ' (old Mailer key)'), n = 0}
        db.legacy[id] = l
    end
    return id, l
end

function Mig.ImportMailer()
    local f, m = oldTable()
    if not f then return nil end
    local db = C.DB()
    local mig = db.migrations.mailer
    if type(mig) ~= 'table' then
        mig = {version = Mig.MAILER, cutoff = C.Now(), imported = {}, days = {}, skipped = 0, count = 0}
        db.migrations.mailer = mig
    end
    mig.imported = type(mig.imported) == 'table' and mig.imported or {}
    mig.days = type(mig.days) == 'table' and mig.days or {}
    local added, total = 0, 0
    local touched = {}
    local keys = {}
    for key in pairs(f.chars) do if type(key) == 'string' then keys[#keys + 1] = key end end
    table.sort(keys)
    for _, key in ipairs(keys) do
        local c = f.chars[key]
        if type(c) == 'table' then
            local covered = {}
            for _, tx in ipairs(type(c.tx) == 'table' and c.tx or {}) do
                local a, id, t = num(tx.a), num(tx.id), num(tx.t)
                if a and id and t then
                    covered[num(tx.d) or -1] = true
                    local mark = key .. '#' .. id
                    if a <= 0 then
                        if not mig.imported[mark] then mig.imported[mark] = 0; mig.skipped = (mig.skipped or 0) + 1 end
                    elseif t >= mig.cutoff then
                        -- written after NgcFinances took over (an old Mailer still running): not imported
                        if not mig.imported[mark] then mig.imported[mark] = -1; mig.late = (mig.late or 0) + 1 end
                    else
                        total = total + 1
                        if not mig.imported[mark] then
                            local lid, l = legacyOf(key, c)
                            local kind = (tx.cls == 'transfer' and 'transfer') or (tx.cls == 'other' and 'system') or str(tx.k) or 'unknown'
                            local cat = tx.cls == 'other' and 'other' or (KIND_CAT[kind] or 'mail')
                            local desc
                            if kind == 'ah_sale' then
                                desc = tx.name and ('AH sale: ' .. tx.name .. (tx.qty and (' ×' .. tx.qty) or '')) or 'AH sale'
                            elseif tx.from and (kind == 'player' or kind == 'transfer' or kind == 'cod' or kind == 'returned') then
                                desc = (KIND_DESC[kind] or 'Mail') .. ' from ' .. tostring(tx.from)
                            else
                                desc = KIND_DESC[kind] or 'Mail'
                            end
                            if tx.cls then desc = desc .. ' (marked by you)' end
                            local new = C.Append({c = lid, t = t, d = num(tx.d), h = num(tx.h), a = a, cat = cat, k = 'hist',
                                src = 'mailer', desc = desc .. ' [imported]', from = str(tx.from), old = mark})
                            mig.imported[mark] = new.id
                            l.n = l.n + 1
                            added = added + 1
                            touched[lid] = true
                        end
                    end
                end
            end
            -- days whose details the old Mailer had already trimmed (older than 90 days)
            for day, d in pairs(type(c.days) == 'table' and c.days or {}) do
                day = num(day)
                local mark = key .. '@' .. tostring(day)
                if day and not covered[day] and type(d) == 'table' and not mig.days[mark] and C.DayStart(day) < mig.cutoff then
                    local ah, tr, ot, un = num(d.ah) or 0, num(d.tr) or 0, num(d.ot) or 0, num(d.un) or 0
                    if ah + tr + ot + un > 0 then
                        local lid, l = legacyOf(key, c)
                        local rec = C.DayRecord(lid, day, true)
                        rec.hi = rec.hi or {}
                        if ah > 0 then rec.hi.ah = (rec.hi.ah or 0) + ah end
                        if ot > 0 then rec.hi.other = (rec.hi.other or 0) + ot end
                        if un > 0 then rec.hi.mail = (rec.hi.mail or 0) + un end
                        rec.ht = (rec.ht or 0) + tr
                        l.days = (l.days or 0) + 1
                        touched[lid] = true
                    end
                    mig.days[mark] = true
                end
            end
        end
    end
    -- settings, once
    if not mig.settings then
        local ui = type(f.ui) == 'table' and f.ui or {}
        local s = C.Settings()
        if ui.period == 'today' or ui.period == '7d' or ui.period == '30d' then s.period = ui.period end
        -- the old scope ("This character" / realm) meant the banker's AH view: the account-wide default
        -- (All characters, current realm) stays
        local goal = false
        for _, c in pairs(f.chars) do if type(c) == 'table' and type(c.goal) == 'table' then goal = true end end
        mig.goalNotCarried = goal or nil
        if type(f.ahSenders) == 'table' then
            db.ahSenders = type(db.ahSenders) == 'table' and db.ahSenders or {}
            for k, v in pairs(f.ahSenders) do if type(k) == 'string' and v == true then db.ahSenders[k] = true end end
        end
        mig.settings = true
    end
    mig.count = (mig.count or 0) + added
    mig.at = C.Now()
    -- every entry imported: the old table goes (the history has one owner now)
    local all = true
    for _, key in ipairs(keys) do
        local c = f.chars[key]
        for _, tx in ipairs(type(c) == 'table' and type(c.tx) == 'table' and c.tx or {}) do
            local id = num(tx.id)
            if id and mig.imported[key .. '#' .. id] == nil then all = false end
        end
    end
    if all and m then
        m.finance = nil
        m.financeMoved = {to = 'NgcFinances', at = C.Now(), entries = mig.count}
        mig.removed = true
    end
    if added > 0 then
        for lid in pairs(touched) do Mig.AutoAssign(lid) end
        C.Changed()
    end
    return added, total
end

-- A legacy record with a full name goes to that character once it is known.
function Mig.AutoAssign(lid)
    local l = C.DB().legacy[lid]
    if not l or l.assigned or not l.full then return false end
    local list, exact = C.FindCharacters(l.full, l.realm)
    if exact and #list == 1 then return Mig.Assign(lid, list[1], true) end
    return false
end
function Mig.OnNewCharacter()
    for lid in pairs(C.DB().legacy) do Mig.AutoAssign(lid) end
end

-- Characters an unassigned old key could belong to (same first name), for Settings.
function Mig.Suggestions(lid)
    local l = C.DB().legacy[lid]
    local out = {}
    if not l then return out end
    for id, c in pairs(C.DB().chars) do
        if C.Norm(c.name or '') == C.Norm(l.first or '') then out[#out + 1] = id end
    end
    table.sort(out, function(a, b) return C.CharName(a) < C.CharName(b) end)
    return out
end
-- Assign (or with charId nil: unassign) the imported entries of an old key.
function Mig.Assign(lid, charId, auto)
    local db = C.DB()
    local l = db.legacy[lid]
    if not l then return false end
    local from = l.assigned or lid
    local to = charId or lid
    if from == to then return true end
    local days = {}
    for _, tx in ipairs(db.tx) do
        if tx.c == from and tx.k == 'hist' and tx.old and tx.old:find('^' .. l.key:gsub('%p', '%%%0') .. '#') then
            tx.c = to
            days[tx.d] = true
        end
    end
    -- trimmed days (totals only) move with it
    local src = db.days[from]
    if src then
        for day, rec in pairs(src) do
            if rec.hi or rec.ht then
                local dst = C.DayRecord(to, day, true)
                dst.hi = dst.hi or {}
                for cat, v in pairs(rec.hi or {}) do dst.hi[cat] = (dst.hi[cat] or 0) + v end
                dst.ht = (dst.ht or 0) + (rec.ht or 0)
                rec.hi, rec.ht = nil, nil
            end
        end
    end
    for day in pairs(days) do C.RollDay(from, day); C.RollDay(to, day) end
    l.assigned = charId
    l.auto = auto or nil
    C.Changed('now')
    return true
end

-- Schema steps (NgcFinancesDB.schema): 1 is the first one.
function Mig.Schema()
    local db = C.DB()
    db.schema = math.max(num(db.schema) or 0, 1)
end

function Mig.Run()
    if C.newer then return end
    Mig.Schema()
    local ok, a, b = pcall(Mig.ImportMailer)
    if not ok then C.Say('import of the old Mailer finances failed: ' .. tostring(a)); return end
    if a and a > 0 then C.Say(('imported %d entries from the old Mailer Finances.'):format(a)) end
    return a, b
end
