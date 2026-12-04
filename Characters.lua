local _, ns = ...
-- NgcFinances: Characters tab. Every character you have: class icon, name, realm, gold, share of the
-- known wealth (excluded characters have none), last update. Sort by gold, name or last update
-- (click a header again to reverse). "In totals" excludes a character from every summary without
-- touching its history. A click on a row opens its History.
local C, R, UI = ns.C, ns.R, ns.UI
local T = {}
UI.tabs.characters = T

local floor = math.floor
local try, place, label = UI.try, UI.place, UI.label
local ROW = 24

function T.Build(P, v)
    local t = {sort = 'gold', desc = true, offset = 0, rows = {}, heads = {}}
    P.ch = t
    t.card = UI.card(v, '')
    local function head(key, text, sortable)
        local b = CreateFrame('Button', nil, t.card)
        b.text = label(b, text, 0, -3, 120, 10); UI.goldText(b.text)
        b.key = key
        if sortable then
            b:SetScript('OnClick', function(self)
                if t.sort == self.key then t.desc = not t.desc else t.sort = self.key; t.desc = self.key ~= 'name' end
                UI.Touch(P)
            end)
            UI.hover(b, function() return 'Sort', {'Click to sort; again to reverse.'} end)
        end
        t.heads[key] = b
        return b
    end
    head('totals', 'IN TOTALS', false); head('name', 'NAME', true); head('realm', 'REALM', false)
    head('gold', 'GOLD', true); head('share', 'SHARE', false); head('updated', 'UPDATED', true)
    UI.hover(t.heads.totals, function() return 'In totals', {'Off: the character stays out of Account gold, income, expenses and the charts. Its history is kept and still listed in History.'} end)
    UI.hover(t.heads.share, function() return 'Share', {'Part of the known wealth: the sum of the last known balances of the characters in totals.'} end)
    try(t.card, 'EnableMouseWheel', true)
    t.card:SetScript('OnMouseWheel', function(_, delta) t.offset = math.max(0, t.offset - (delta or 0) * 3); UI.Touch(P) end)
    t.foot = label(t.card, '', 10, 0, 600, 11); UI.dim(t.foot)
    t.empty = label(t.card, '', 10, -60, 600, 12); UI.dim(t.empty)
end

-- column x (left edges) for width w
local function cols(w)
    local c = {totals = 10, icon = 64, name = 88}
    c.updated = w - 100
    c.share = c.updated - 116
    c.gold = c.share - 136
    c.realm = c.gold - 150
    if c.realm - c.name < 150 then c.realm = nil end         -- narrow: no realm column (realm in the tooltip)
    c.nameW = math.max(80, (c.realm or c.gold) - c.name - 8)
    return c
end

local function newRow(P, parent)
    local r = CreateFrame('Button', nil, parent)
    r:SetHeight(ROW)
    try(r, 'SetHighlightTexture', UI.WHITE)
    local hl = try(r, 'GetHighlightTexture'); if hl then try(hl, 'SetVertexColor', 1, 1, 1, .05) end
    r.toggle = UI.toggle(r, 0, 0, function(on) if r.id then C.SetExcluded(r.id, not on) end end)
    r.icon = r:CreateTexture(nil, 'ARTWORK'); r.icon:SetSize(18, 18)
    r.name = label(r, '', 0, -6, 160, 12)
    r.realm = label(r, '', 0, -6, 140, 11); UI.dim(r.realm)
    r.gold = label(r, '', 0, -6, 128, 12); try(r.gold, 'SetJustifyH', 'RIGHT')
    r.barBg = UI.tex(r, 'BACKGROUND'); try(r.barBg, 'SetColorTexture', 1, 1, 1, .06)
    r.bar = UI.tex(r, 'ARTWORK'); UI.color(r.bar, UI.gold(), .85)
    r.share = label(r, '', 0, -6, 44, 11); try(r.share, 'SetJustifyH', 'RIGHT')
    r.updated = label(r, '', 0, -6, 96, 11); UI.dim(r.updated)
    r:SetScript('OnClick', function(self) if self.id then UI.SelectTab(P, 'history', {char = self.id}) end end)
    UI.hover(r, function(self)
        local c = C.Char(self.id)
        if not c then return nil end
        local lines = {{'Gold', right = C.Money(c.balance or 0)},
            {'Realm', right = (c.realm and c.realm ~= '') and c.realm or 'no realm'},
            {'Updated', right = self.live and 'live (logged in)' or (c.updated and C.TimeLabel(c.updated, true) or 'never')},
            {'Tracked since', right = c.since and C.TimeLabel(c.since, true) or '?'}}
        if c.faction then lines[#lines + 1] = {'Faction', right = c.faction} end
        if C.IsExcluded(self.id) then lines[#lines + 1] = {'Excluded from summaries (history kept).', 1, .82, .4} end
        if not self.live then lines[#lines + 1] = {'Balance as of the last update, not live.', .6, .6, .62} end
        lines[#lines + 1] = {'Click: this character in History.', .6, .6, .62}
        return C.CharName(self.id), lines
    end)
    return r
end

function T.Paint(P, v, w, h)
    local t = P.ch
    t.card:SetSize(w, h); place(t.card, 'TOPLEFT', v, 'TOPLEFT', 0, 0)
    local c = cols(w)
    local function headAt(key, x, width, right)
        local b = t.heads[key]
        b:SetSize(width, 16); place(b, 'TOPLEFT', t.card, 'TOPLEFT', x, -10)
        try(b.text, 'SetWidth', width); try(b.text, 'SetJustifyH', right and 'RIGHT' or 'LEFT')
        local arrow = (t.sort == key) and (t.desc and ' |TInterface\\Buttons\\Arrow-Down-Up:10:10:0:-2|t' or ' |TInterface\\Buttons\\Arrow-Up-Up:10:10:0:2|t') or ''
        b.text:SetText(({totals = 'IN TOTALS', name = 'NAME', realm = 'REALM', gold = 'GOLD', share = 'SHARE', updated = 'UPDATED'})[key] .. arrow)
    end
    headAt('totals', c.totals, 70); headAt('name', c.name, c.nameW)
    if c.realm then headAt('realm', c.realm, 140); t.heads.realm:Show() else t.heads.realm:Hide() end
    headAt('gold', c.gold, 128, true); headAt('share', c.share, 108); headAt('updated', c.updated, 96)
    local rows, total = R.Characters(t.sort, t.desc)
    local n = math.max(1, floor((h - 60) / ROW))
    t.offset = math.max(0, math.min(t.offset, #rows - n))
    for i = 1, math.max(n, #t.rows) do
        local r = t.rows[i]
        local e = rows[t.offset + i]
        if e and i <= n then
            if not r then r = newRow(P, t.card); t.rows[i] = r end
            r.id, r.live = e.id, e.live
            r:SetWidth(w - 12); place(r, 'TOPLEFT', t.card, 'TOPLEFT', 6, -30 - (i - 1) * ROW)
            place(r.toggle, 'LEFT', r, 'LEFT', c.totals + 4, 0); r.toggle:SetChecked(not e.excluded)
            place(r.icon, 'LEFT', r, 'LEFT', c.icon - 6, 0); UI.ClassIcon(r.icon, e.class)
            r.name:SetText(UI.Colored(UI.ClassColor(e.class), e.name) .. (e.live and '  |cff7fd18f(you)|r' or ''))
            place(r.name, 'TOPLEFT', r, 'TOPLEFT', c.name - 6, -6); try(r.name, 'SetWidth', c.nameW)
            if c.realm then
                r.realm:SetText(e.realm ~= '' and e.realm or '—'); place(r.realm, 'TOPLEFT', r, 'TOPLEFT', c.realm - 6, -6); r.realm:Show()
            else r.realm:Hide() end
            r.gold:SetText(e.balance and C.Money(e.balance, false, true) or '|cff8f8f94—|r'); place(r.gold, 'TOPLEFT', r, 'TOPLEFT', c.gold - 6, -6)
            r.barBg:SetSize(56, 6); place(r.barBg, 'LEFT', r, 'LEFT', c.share - 6, 0)
            if e.share then
                r.bar:SetSize(math.max(1, 56 * e.share), 6); place(r.bar, 'LEFT', r, 'LEFT', c.share - 6, 0); r.bar:Show()
                r.share:SetText(('%d%%'):format(floor(e.share * 100 + .5)))
            else r.bar:Hide(); r.share:SetText(e.excluded and '|cff8f8f94excl.|r' or '|cff8f8f94—|r') end
            place(r.share, 'TOPLEFT', r, 'TOPLEFT', c.share + 56, -6)
            r.updated:SetText(e.live and '|cff7fd18flive|r' or C.Ago(e.updated)); place(r.updated, 'TOPLEFT', r, 'TOPLEFT', c.updated - 6, -6)
            try(r, 'SetAlpha', e.excluded and .55 or 1)
            r:Show()
        elseif r then r:Hide() end
    end
    local ex = 0
    for _, e in ipairs(rows) do if e.excluded then ex = ex + 1 end end
    local foot = ('%d characters  ·  known wealth %s'):format(#rows, C.Money(total, false, true))
    if ex > 0 then foot = foot .. ('  ·  %d excluded'):format(ex) end
    if #rows > n then foot = foot .. ('  ·  %d–%d of %d (mouse wheel)'):format(t.offset + 1, math.min(#rows, t.offset + n), #rows) end
    t.foot:SetText(foot); try(t.foot, 'SetWidth', w - 20); place(t.foot, 'BOTTOMLEFT', t.card, 'BOTTOMLEFT', 10, 8)
    t.empty:SetText(#rows == 0 and 'No characters yet: each one appears after its first login with NgcFinances.' or '')
    try(t.empty, 'SetWidth', w - 20)
end
