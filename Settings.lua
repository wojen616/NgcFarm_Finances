local _, ns = ...
-- NgcFinances: Settings tab (account-wide, NgcFinancesDB.settings): tracking on/off, the default
-- characters, realm and period, how long details are kept, the savings goal, imported old Mailer
-- data (assign an old key to a character) and a short data summary.
local C, R, UI, Mig = ns.C, ns.R, ns.UI, ns.Migrate
local S = {}
UI.tabs.settings = S

local floor = math.floor
local try, place, label = UI.try, UI.place, UI.label

local function heading(parent, text) local l = label(parent, text, 0, 0, 400, 12); UI.goldText(l); return l end
local function name(parent, text) return label(parent, text, 0, 0, 220, 12) end
local function note(parent) local l = label(parent, '', 0, 0, 500, 11); UI.dim(l); return l end

function S.Build(P, v)
    local s = {}
    P.st = s
    s.card = UI.card(v, '')
    local c = s.card
    s.hTrack = heading(c, 'TRACKING')
    s.enabled = UI.toggle(c, 0, 0, function(on) C.SetSetting('enabled', on) end)
    s.enabledName = name(c, 'Track gold of this account')
    s.enabledNote = note(c)
    UI.hover(s.enabled, function() return 'Tracking', {'Off: gold changes are not recorded.', {'Back on: the difference is one "Not tracked" entry (not income).', .6, .6, .62}} end)

    s.hDefaults = heading(c, 'DEFAULTS')
    s.dCharsName = name(c, 'Characters')
    s.dChars = {UI.chip(c, 'All', 60, function() C.SetSetting('chars', 'all') end), UI.chip(c, 'Current', 70, function() C.SetSetting('chars', 'current') end)}
    s.dRealmName = name(c, 'Realm')
    s.dRealm = {UI.chip(c, 'Current realm', 110, function() C.SetSetting('realm', 'current') end), UI.chip(c, 'All realms', 90, function() C.SetSetting('realm', 'all') end)}
    s.dPeriodName = name(c, 'Period')
    s.dPeriod = {UI.chip(c, 'Today', 60, function() C.SetSetting('period', 'today') end), UI.chip(c, '7 days', 60, function() C.SetSetting('period', '7d') end),
        UI.chip(c, '30 days', 64, function() C.SetSetting('period', '30d') end)}
    s.defaultsNote = note(c)
    s.apply = UI.chip(c, 'Use now', 76, function() R.ResetFilter(); R.Invalidate(); UI.Touch(P) end)
    UI.hover(s.apply, function() return 'Use now', {'Set the filters of this window to the defaults.'} end)

    s.hData = heading(c, 'HISTORY')
    s.keepName = name(c, 'Keep details')
    s.keep = {}
    for _, r in ipairs(C.RETENTIONS) do
        local b = UI.chip(c, r == 0 and 'All' or (r .. ' days'), r == 0 and 50 or 72, function() C.SetSetting('retention', r) end)
        b.value = r
        s.keep[#s.keep + 1] = b
    end
    s.keepNote = note(c)
    s.excludedName = name(c, 'Excluded characters')
    s.excludedNote = note(c)
    s.excludedBtn = UI.chip(c, 'Characters', 90, function() UI.SelectTab(P, 'characters') end)

    s.hGoal = heading(c, 'SAVINGS GOAL')
    s.goalNameLabel = name(c, 'Name')
    s.goalName = UI.edit(c, 0, 0, 160); try(s.goalName, 'SetMaxLetters', 40); try(s.goalName, 'SetJustifyH', 'LEFT')
    s.goalAmountLabel = name(c, 'Gold')
    s.goalAmount = UI.edit(c, 0, 0, 110); try(s.goalAmount, 'SetMaxLetters', 9); try(s.goalAmount, 'SetJustifyH', 'LEFT')
    local function setGoal()
        local gold = tonumber(((s.goalAmount:GetText() or ''):gsub('[%sg]', '')))
        try(s.goalName, 'ClearFocus'); try(s.goalAmount, 'ClearFocus')
        if gold and gold > 0 and gold == floor(gold) then C.SetGoal(s.goalName:GetText(), gold * 10000); s.goalErr = nil
        else s.goalErr = 'Whole gold, e.g. 5000' end
        UI.Touch(P)
    end
    s.goalName:SetScript('OnEnterPressed', setGoal); s.goalAmount:SetScript('OnEnterPressed', setGoal)
    s.goalSet = UI.chip(c, 'Set', 50, setGoal)
    s.goalClear = UI.chip(c, 'Clear', 56, function() C.SetGoal(nil, nil); s.goalName:SetText(''); s.goalAmount:SetText(''); UI.Touch(P) end)
    s.goalNote = note(c)

    s.hImport = heading(c, 'IMPORTED DATA')
    s.importNote = note(c)
    s.legacyRows = {}
    s.info = note(c)
end

local function legacyRow(P, parent)
    local r = CreateFrame('Frame', nil, parent)
    r:SetHeight(24)
    r.text = label(r, '', 0, -5, 300, 11)
    r.dd = UI.dropdown(r, 190, function()
        local l = C.DB().legacy[r.lid]
        return l and l.assigned and C.CharName(l.assigned) or 'Not assigned'
    end, function()
        local l = C.DB().legacy[r.lid]
        local items = {{value = false, text = 'Not assigned', checked = not (l and l.assigned)}}
        local sugg = {}
        for _, id in ipairs(Mig.Suggestions(r.lid)) do sugg[id] = true; items[#items + 1] = {value = id, text = C.CharName(id) .. '  (same first name)', checked = l and l.assigned == id} end
        for _, row in ipairs(R.Characters('name')) do
            if not sugg[row.id] then items[#items + 1] = {value = row.id, text = row.name, checked = l and l.assigned == row.id} end
        end
        return items
    end, function(id) Mig.Assign(r.lid, id or nil); UI.Touch(P) end, 'Assign to a character')
    return r
end

function S.Paint(P, v, w, h)
    local s = P.st
    local set = C.Settings()
    s.card:SetSize(w, h); place(s.card, 'TOPLEFT', v, 'TOPLEFT', 0, 0)
    local c = s.card
    local X, NX, CX = 16, 16, w < 720 and 160 or 220
    local y = -14
    local function row(nameFs, controls, noteFs, noteText)
        place(nameFs, 'TOPLEFT', c, 'TOPLEFT', NX, y - 4)
        local x = CX
        for _, b in ipairs(controls) do place(b, 'TOPLEFT', c, 'TOPLEFT', x, y); x = x + (b:GetWidth() or 60) + 6 end
        if noteFs then
            noteFs:SetText(noteText or '')
            if x + 300 < w then place(noteFs, 'TOPLEFT', c, 'TOPLEFT', x + 10, y - 5); try(noteFs, 'SetWidth', w - x - 26); y = y - 30
            else place(noteFs, 'TOPLEFT', c, 'TOPLEFT', CX, y - 26); try(noteFs, 'SetWidth', w - CX - 16); y = y - 46 end
        else y = y - 30 end
    end
    place(s.hTrack, 'TOPLEFT', c, 'TOPLEFT', X, y); y = y - 22
    s.enabled:SetChecked(set.enabled ~= false)
    row(s.enabledName, {s.enabled}, s.enabledNote, C.waiting and '|cffff7070Old NgcFinances data not moved yet: read only.|r' or C.newer and '|cffff7070Saved by a newer NgcFarm Finances: read only.|r' or 'Account-wide, every character.')
    y = y - 6
    place(s.hDefaults, 'TOPLEFT', c, 'TOPLEFT', X, y); y = y - 22
    s.dChars[1]:SetActive(set.chars == 'all'); s.dChars[2]:SetActive(set.chars == 'current')
    row(s.dCharsName, s.dChars)
    s.dRealm[1]:SetActive(set.realm == 'current'); s.dRealm[2]:SetActive(set.realm == 'all')
    row(s.dRealmName, s.dRealm)
    for i, p in ipairs({'today', '7d', '30d'}) do s.dPeriod[i]:SetActive(set.period == p) end
    local controls = {s.dPeriod[1], s.dPeriod[2], s.dPeriod[3], s.apply}
    row(s.dPeriodName, controls, s.defaultsNote, 'Used when the game starts; "Use now" applies them here.')
    y = y - 6
    place(s.hData, 'TOPLEFT', c, 'TOPLEFT', X, y); y = y - 22
    for _, b in ipairs(s.keep) do b:SetActive(set.retention == b.value) end
    row(s.keepName, s.keep, s.keepNote, 'Older entries become daily totals: charts and balances stay right; transfers in transit are kept.')
    local ex = {}
    for id in pairs(C.DB().excluded) do ex[#ex + 1] = C.CharName(id) end
    table.sort(ex)
    row(s.excludedName, {s.excludedBtn}, s.excludedNote, #ex > 0 and table.concat(ex, ', ') or 'None. Turn "In totals" off on Characters.')
    y = y - 6
    place(s.hGoal, 'TOPLEFT', c, 'TOPLEFT', X, y); y = y - 22
    local g = set.goal
    if g and not try(s.goalName, 'HasFocus') and not try(s.goalAmount, 'HasFocus') then
        s.goalName:SetText(g.name or ''); s.goalAmount:SetText(tostring(floor(g.amount / 10000)))
    end
    place(s.goalNameLabel, 'TOPLEFT', c, 'TOPLEFT', NX, y - 4)
    place(s.goalName, 'TOPLEFT', c, 'TOPLEFT', CX, y)
    place(s.goalAmountLabel, 'TOPLEFT', c, 'TOPLEFT', CX + 172, y - 4); try(s.goalAmountLabel, 'SetWidth', 40)
    place(s.goalAmount, 'TOPLEFT', c, 'TOPLEFT', CX + 214, y)
    place(s.goalSet, 'TOPLEFT', c, 'TOPLEFT', CX + 332, y)
    place(s.goalClear, 'TOPLEFT', c, 'TOPLEFT', CX + 388, y)
    if g then s.goalClear:Show() else s.goalClear:Hide() end
    y = y - 28
    s.goalNote:SetText(s.goalErr and ('|cffff7070' .. s.goalErr .. '|r') or 'Progress = account gold of the characters in the Overview scope; the forecast uses the daily average.')
    place(s.goalNote, 'TOPLEFT', c, 'TOPLEFT', CX, y); try(s.goalNote, 'SetWidth', w - CX - 16)
    y = y - 26
    place(s.hImport, 'TOPLEFT', c, 'TOPLEFT', X, y); y = y - 20
    local db = C.DB()
    local mig = db.migrations.mailer
    local imp
    if mig then
        imp = ('Old Mailer Finances: %d entries imported%s%s.'):format(mig.count or 0,
            (mig.skipped or 0) > 0 and (', %d without money skipped'):format(mig.skipped) or '',
            mig.goalNotCarried and ', the AH goal was not carried over' or '')
    else imp = 'Nothing imported (no old Mailer Finances found).' end
    s.importNote:SetText(imp); place(s.importNote, 'TOPLEFT', c, 'TOPLEFT', NX, y); try(s.importNote, 'SetWidth', w - 32)
    y = y - 20
    local list = {}
    for lid, l in pairs(db.legacy) do list[#list + 1] = {lid = lid, l = l} end
    table.sort(list, function(a, b) return a.l.key < b.l.key end)
    local maxRows = math.max(0, floor((h + y - 40) / 26))
    for i = 1, math.max(#list, #s.legacyRows) do
        local r = s.legacyRows[i]
        local e = list[i]
        if e and i <= maxRows then
            if not r then r = legacyRow(P, c); s.legacyRows[i] = r end
            r.lid = e.lid
            r:SetWidth(w - 32); place(r, 'TOPLEFT', c, 'TOPLEFT', NX, y)
            r.text:SetText(('"%s": %d entries%s'):format(e.l.key, e.l.n or 0, e.l.auto and ' (assigned by its full name)' or ''))
            try(r.text, 'SetWidth', CX - NX - 8 + 80)
            place(r.dd, 'TOPLEFT', r, 'TOPLEFT', CX - NX + 90, 0); r.dd:Refresh()
            UI.hover(r.dd, function() return 'Assign', {'Old Mailer entries know only a first name: pick the character.', {'Unassigned entries count only with "All characters".', .6, .6, .62}} end)
            r:Show()
            y = y - 26
        elseif r then r:Hide() end
    end
    local n, transit = #db.tx, 0
    for _, tr in pairs(db.transfers) do if tr.state == 'transit' then transit = transit + 1 end end
    local chars = 0
    for _ in pairs(db.chars) do chars = chars + 1 end
    s.info:SetText(('Data: schema %d · %d characters · %d entries · %d transfers in transit · NgcFarm Finances %s'):format(db.schema or 0, chars, n, transit, C.VERSION))
    place(s.info, 'BOTTOMLEFT', c, 'BOTTOMLEFT', NX, 10); try(s.info, 'SetWidth', w - 32)
end

function S.Leave(P)
    if P.st then try(P.st.goalName, 'ClearFocus'); try(P.st.goalAmount, 'ClearFocus') end
end
