local _, ns = ...
-- NgcFinances: Overview tab. Top: characters (All / Current / Selected), realm, period (Today /
-- 7 days / 30 days / Range) and one line naming the scope. Tiles: Account gold (now), Income,
-- Expenses, Net change (the period). Left: the chart (Balance / Income & expenses). Right: income and
-- expenses by category, characters with the most gold, the daily average and the savings goal.
local C, R, UI = ns.C, ns.R, ns.UI
local O = {}
UI.tabs.overview = O
UI.Overview = O

local floor = math.floor
local try, place, label = UI.try, UI.place, UI.label
local GOLD_HEX, DIM_HEX, GREEN_HEX, RED_HEX, BLUE_HEX = UI.GOLD_HEX, UI.DIM_HEX, UI.GREEN_HEX, UI.RED_HEX, UI.BLUE_HEX
local function money(c, signed) return C.Money(c, signed) end
local function short(c, signed) return C.Money(c, signed, true) end
local function plural(n, word) return ('%d %s%s'):format(n, word, n == 1 and '' or 's') end

---------------------------------------------------------------------------------------------
-- Scope and period bar (Overview and History share the filter state)
---------------------------------------------------------------------------------------------
local CHARS = {{'all', 'All', 44}, {'current', 'Current', 66}, {'selected', 'Selected', 86}}
local PERIODS = {{'today', 'Today', 56}, {'7d', '7 days', 58}, {'30d', '30 days', 62}, {'range', 'Range', 58}}

function UI.SelectedMenu()
    local items = {}
    local rows = R.Characters('name')
    local sel = C.DB().selected
    for _, r in ipairs(rows) do
        items[#items + 1] = {value = r.id, text = r.name .. (r.realm ~= '' and (' - ' .. r.realm) or '') .. (r.excluded and ' (excluded)' or ''),
            checked = sel[r.id] == true, keepOpen = true}
    end
    if #items == 0 then items[1] = {value = false, text = 'No characters yet'} end
    return items
end
function UI.RealmMenu(current)
    local items = {{value = 'current', text = 'Current realm', checked = current == 'current'},
        {value = 'all', text = 'All realms', checked = current == 'all'}}
    local realms = R.Realms()
    if #realms > 1 then
        for _, r in ipairs(realms) do
            items[#items + 1] = {value = r.key, text = r.name ~= '' and r.name or 'No realm', checked = current == r.key}
        end
    end
    return items
end

function UI.ScopeBar(parent, onChange, withChars)
    local bar = CreateFrame('Frame', nil, parent)
    bar.chars, bar.periods = {}, {}
    local function changed() R.Invalidate(); onChange() end
    if withChars ~= false then
        for _, c in ipairs(CHARS) do
            local b = UI.chip(bar, c[2], c[3], function(self)
                local f = R.Filter()
                f.chars = c[1]
                if c[1] == 'selected' then
                    UI.Menu(self, UI.SelectedMenu(), function(id)
                        if id then
                            local sel = C.DB().selected
                            sel[id] = not sel[id] or nil
                            R.Invalidate()
                            C.Changed('now')
                        end
                    end, 220)
                    UI.menu.refresh = UI.SelectedMenu
                end
                changed()
            end)
            b.value = c[1]
            if c[1] == 'selected' then b:SetLabel('Selected |TInterface\\Buttons\\Arrow-Down-Up:10:10:0:-2|t') end
            UI.hover(b, function(self)
                if self.value == 'all' then return 'All characters', {'Every character you have, except the ones excluded on Characters.'} end
                if self.value == 'current' then return 'Current character', {'Only the character you are logged in with.'} end
                return 'Selected characters', {'Click to pick the characters.'}
            end)
            bar.chars[#bar.chars + 1] = b
        end
        bar.realm = UI.dropdown(bar, 140, function() return R.RealmLabel(R.Filter().realm) end,
            function() return UI.RealmMenu(R.Filter().realm) end,
            function(v) R.Filter().realm = v; changed() end, 'Realm')
    end
    for _, p in ipairs(PERIODS) do
        local b = UI.chip(bar, p[2], p[3], function()
            local f = R.Filter()
            f.period = p[1]
            if p[1] == 'range' and not (f.from and f.to) then local t = C.Today(); f.from, f.to = t - 13, t end
            changed()
        end)
        b.value = p[1]
        bar.periods[#bar.periods + 1] = b
    end
    bar.fromBox = UI.edit(bar, 0, 0, 92); bar.toBox = UI.edit(bar, 0, 0, 92)
    for _, e in ipairs({bar.fromBox, bar.toBox}) do try(e, 'SetMaxLetters', 10); try(e, 'SetJustifyH', 'CENTER') end
    bar.dash = label(bar, '–', 0, 0, 10, 12); UI.dim(bar.dash)
    local function apply()
        local f, today = R.Filter(), C.Today()
        local a, b = C.ParseDay(bar.fromBox:GetText(), today), C.ParseDay(bar.toBox:GetText(), today)
        try(bar.fromBox, 'ClearFocus'); try(bar.toBox, 'ClearFocus')
        if a and b then
            if a > b then a, b = b, a end
            f.from, f.to = a, math.min(b, today)
            bar.err = nil
        else bar.err = 'Dates as dd.mm.yyyy' end
        changed()
    end
    bar.fromBox:SetScript('OnEnterPressed', apply); bar.toBox:SetScript('OnEnterPressed', apply)
    bar.apply = UI.chip(bar, 'Apply', 54, apply)
    bar.scope = label(bar, '', 0, 0, 600, 11); UI.dim(bar.scope)
    bar.scopeHit = CreateFrame('Button', nil, bar)
    UI.hover(bar.scopeHit, function()
        local f = R.Filter()
        local s = R.Scope(f)
        local d0, d1 = R.PeriodDays(f)
        local lines = {{('Period: %s – %s (realm time)'):format(C.DayLabel(d0, true), C.DayLabel(d1, true))}}
        local names = {}
        for _, id in ipairs(s.ids) do names[#names + 1] = C.CharName(id) end
        lines[#lines + 1] = #names > 0 and ('Characters: ' .. table.concat(names, ', ')) or 'No characters in this scope.'
        local ex = 0
        for _ in pairs(C.DB().excluded) do ex = ex + 1 end
        if ex > 0 then lines[#lines + 1] = {plural(ex, 'character') .. ' excluded from summaries (Characters).', .6, .6, .62} end
        return 'Scope', lines
    end)
    -- Lays the bar out at width w; returns its height.
    function bar:Layout(w)
        local f = R.Filter()
        local x = 0
        for _, b in ipairs(self.chars) do
            place(b, 'TOPLEFT', self, 'TOPLEFT', x, 0); x = x + b:GetWidth() + 4
            b:SetActive(f.chars == b.value)
        end
        if self.realm then
            x = x + 6
            place(self.realm, 'TOPLEFT', self, 'TOPLEFT', x, 0); self.realm:Refresh(); x = x + 146
            self.realm:SetActive(f.realm ~= 'current')
        end
        -- periods on the right (or a second line when narrow)
        local pw = 0
        for _, b in ipairs(self.periods) do pw = pw + b:GetWidth() + 4 end
        local px, py = w - pw + 4, 0
        local h = 22
        if px < x + 10 then px, py = 0, -28; h = 50 end
        for _, b in ipairs(self.periods) do
            place(b, 'TOPLEFT', self, 'TOPLEFT', px, py); px = px + b:GetWidth() + 4
            b:SetActive(f.period == b.value)
        end
        local range = f.period == 'range'
        for _, e in ipairs({self.fromBox, self.toBox, self.dash, self.apply}) do if range then e:Show() else e:Hide() end end
        if range then
            local ry = -h - 6
            local rx = w - (92 + 18 + 92 + 6 + 54)
            place(self.fromBox, 'TOPLEFT', self, 'TOPLEFT', rx, ry)
            place(self.dash, 'TOPLEFT', self, 'TOPLEFT', rx + 96, ry - 4)
            place(self.toBox, 'TOPLEFT', self, 'TOPLEFT', rx + 110, ry)
            place(self.apply, 'TOPLEFT', self, 'TOPLEFT', rx + 208, ry)
            if not (try(self.fromBox, 'HasFocus') or try(self.toBox, 'HasFocus')) then
                local d0, d1 = R.PeriodDays(f)
                self.fromBox:SetText(C.DayLabel(d0, true)); self.toBox:SetText(C.DayLabel(d1, true))
            end
        end
        local sy = -h - 8
        local d0, d1 = R.PeriodDays(f)
        local period = d0 == d1 and C.DayLabel(d0, true, true) or (C.DayLabel(d0, true) .. ' – ' .. C.DayLabel(d1, true))
        local text = R.Scope(f).label .. '  ·  ' .. period
        if self.err then text = text .. '  ·  |cffff7070' .. self.err .. '|r' end
        self.scope:SetText(text)
        local sw = range and (w - 340) or w
        try(self.scope, 'SetWidth', sw)
        place(self.scope, 'TOPLEFT', self, 'TOPLEFT', 0, sy)
        self.scopeHit:SetSize(sw, 14); place(self.scopeHit, 'TOPLEFT', self, 'TOPLEFT', 0, sy + 1)
        h = h + 24
        if range then h = math.max(h, 22 + 34 + (py ~= 0 and 28 or 0)) end
        self:SetSize(w, h)
        return h
    end
    function bar:Leave() try(self.fromBox, 'ClearFocus'); try(self.toBox, 'ClearFocus') end
    return bar
end

---------------------------------------------------------------------------------------------
-- Chart
---------------------------------------------------------------------------------------------
local AXIS_W, XLAB_H = 58, 16
local function niceStep(range)
    if range <= 0 then return 10000 end
    local raw = range / 4
    local p = 10 ^ floor(math.log10 and math.log10(raw) or (math.log(raw) / math.log(10)))
    for _, m in ipairs({1, 2, 2.5, 5, 10}) do if m * p >= raw then return m * p end end
    return 10 * p
end
O.NiceStep = niceStep

local function newChart(parent)
    local Ch = CreateFrame('Frame', nil, parent)
    Ch.area = CreateFrame('Frame', nil, Ch)
    Ch.pool, Ch.hits, Ch.lines, Ch.ylab, Ch.xlab, Ch.grid = {}, {}, {}, {}, {}, {}
    for i = 1, 5 do
        Ch.ylab[i] = label(Ch, '', 0, 0, AXIS_W - 6, 10); try(Ch.ylab[i], 'SetJustifyH', 'RIGHT'); UI.dim(Ch.ylab[i])
        Ch.grid[i] = UI.tex(Ch.area, 'BACKGROUND'); try(Ch.grid[i], 'SetColorTexture', 1, 1, 1, .05)
    end
    Ch.used = 0
    function Ch:Tex()
        self.used = self.used + 1
        local t = self.pool[self.used]
        if not t then t = UI.tex(self.area, 'ARTWORK'); self.pool[self.used] = t end
        t:Show()
        return t
    end
    function Ch:Line(i, x1, y1, x2, y2, c, a)
        local l = self.lines[i]
        if l == nil then
            l = try(self.area, 'CreateLine') or false
            if l then try(l, 'SetThickness', 2) end
            self.lines[i] = l
        end
        if l then
            try(l, 'SetColorTexture', c[1], c[2], c[3], a or 1)
            try(l, 'SetStartPoint', 'BOTTOMLEFT', self.area, x1, y1)
            try(l, 'SetEndPoint', 'BOTTOMLEFT', self.area, x2, y2)
            try(l, 'Show')
        end
        return l
    end
    return Ch
end

local function paintChart(Ch, r, mode, w, h)
    Ch:SetSize(w, h)
    local W, H = w - AXIS_W - 6, h - XLAB_H
    place(Ch.area, 'TOPLEFT', Ch, 'TOPLEFT', AXIS_W, 0); Ch.area:SetSize(W, H)
    for _, t in ipairs(Ch.pool) do t:Hide() end
    for _, l in pairs(Ch.lines) do if l then try(l, 'Hide') end end
    for _, l in ipairs(Ch.xlab) do l:SetText('') end
    for i = 1, 5 do Ch.ylab[i]:SetText(''); Ch.grid[i]:Hide() end
    Ch.used = 0
    local buckets, n = r.buckets, #r.buckets
    local slot = W / math.max(1, n)
    local function xc(i) return (i - 0.5) * slot end
    local lo, hi
    if mode == 'balance' then
        for _, b in ipairs(buckets) do
            if b.balance then lo = math.min(lo or b.balance, b.balance); hi = math.max(hi or b.balance, b.balance) end
        end
        lo, hi = lo or 0, hi or 0
        if hi == lo then lo, hi = math.max(0, lo - 10000), hi + 10000 end
        local step = niceStep(hi - lo)
        lo = floor(lo / step) * step
        hi = math.ceil(hi / step) * step
        if hi == lo then hi = lo + step end
    else
        local top, bot = 0, 0
        for _, b in ipairs(buckets) do top = math.max(top, b.inc or 0); bot = math.min(bot, b.exp or 0) end
        if top == 0 and bot == 0 then top = 10000 end
        local step = niceStep(top - bot)
        hi, lo = math.ceil(top / step) * step, floor(bot / step) * step
        if hi == 0 and lo == 0 then hi = step end
    end
    local function yOf(v) return math.max(0, math.min(H, (v - lo) / (hi - lo) * H)) end
    -- grid: lo, 3 between, hi
    local step = (hi - lo) / 4
    for i = 1, 5 do
        local v = lo + step * (i - 1)
        local y = yOf(v)
        Ch.ylab[i]:SetText(C.AxisMoney(v)); place(Ch.ylab[i], 'RIGHT', Ch.area, 'BOTTOMLEFT', -6, y)
        Ch.grid[i]:SetSize(W, 1); place(Ch.grid[i], 'BOTTOMLEFT', Ch.area, 'BOTTOMLEFT', 0, y); Ch.grid[i]:Show()
    end
    local gold = UI.gold()
    if mode == 'balance' then
        local prev, k = nil, 0
        for i, b in ipairs(buckets) do
            if b.balance then
                local x, y = xc(i), yOf(b.balance)
                if prev then k = k + 1; Ch:Line(k, prev[1], prev[2], x, y, gold, 1) end
                local d = Ch:Tex(); UI.color(d, gold, b.partial and .6 or 1); d:SetSize(5, 5); place(d, 'CENTER', Ch.area, 'BOTTOMLEFT', x, y)
                prev = {x, y}
            else
                prev = nil
                if not b.future then
                    local t = Ch:Tex(); try(t, 'SetColorTexture', 1, 1, 1, .03)
                    t:SetSize(math.max(2, slot - 2), H); place(t, 'BOTTOMLEFT', Ch.area, 'BOTTOMLEFT', (i - 1) * slot + 1, 0)
                end
            end
            if b.markers and #b.markers > 0 then
                local m = Ch:Tex(); try(m, 'SetColorTexture', gold[1], gold[2], gold[3], .35)
                m:SetSize(1, H); place(m, 'BOTTOMLEFT', Ch.area, 'BOTTOMLEFT', xc(i), 0)
                local tri = Ch:Tex(); UI.color(tri, gold, 1); tri:SetSize(7, 7); place(tri, 'TOP', Ch.area, 'BOTTOMLEFT', xc(i), H)
            end
        end
    else
        local zero = yOf(0)
        local z = Ch:Tex(); try(z, 'SetColorTexture', 1, 1, 1, .25); z:SetSize(W, 1); place(z, 'BOTTOMLEFT', Ch.area, 'BOTTOMLEFT', 0, zero)
        local bw = math.max(2, floor(slot * .36))
        for i, b in ipairs(buckets) do
            if not b.future then
                if (b.inc or 0) > 0 then
                    local t = Ch:Tex(); UI.color(t, UI.GREEN, b.partial and .55 or .9)
                    t:SetSize(bw, math.max(1, yOf(b.inc) - zero)); place(t, 'BOTTOMLEFT', Ch.area, 'BOTTOMLEFT', xc(i) - bw - 1, zero)
                end
                if (b.exp or 0) < 0 then
                    local t = Ch:Tex(); UI.color(t, UI.RED, b.partial and .55 or .9)
                    t:SetSize(bw, math.max(1, zero - yOf(b.exp))); place(t, 'TOPLEFT', Ch.area, 'BOTTOMLEFT', xc(i) + 1, zero)
                end
            end
        end
    end
    -- x labels: at most 8
    local stepX = math.max(1, math.ceil(n / 8))
    local k = 0
    for i = 1, n, stepX do
        k = k + 1
        local l = Ch.xlab[k]
        if not l then l = label(Ch, '', 0, 0, 60, 10); UI.dim(l); try(l, 'SetJustifyH', 'CENTER'); Ch.xlab[k] = l end
        local b = buckets[i]
        l:SetText(r.unit == 'hour' and ('%02d'):format(b.hour) or C.DayLabel(b.day))
        try(l, 'SetWidth', math.max(40, slot * stepX))
        place(l, 'TOP', Ch.area, 'BOTTOMLEFT', xc(i), -3)
    end
    -- hover columns
    for i = 1, math.max(n, #Ch.hits) do
        local hb = Ch.hits[i]
        if i <= n then
            if not hb then
                hb = CreateFrame('Button', nil, Ch.area)
                try(hb, 'SetHighlightTexture', UI.WHITE)
                local hl = try(hb, 'GetHighlightTexture'); if hl then try(hl, 'SetVertexColor', 1, 1, 1, .05) end
                UI.hover(hb, function(self) return O.BucketTip(Ch.report, self.index, Ch.mode) end)
                Ch.hits[i] = hb
            end
            hb.index = i
            hb:SetSize(math.max(2, slot), H); place(hb, 'BOTTOMLEFT', Ch.area, 'BOTTOMLEFT', (i - 1) * slot, 0)
            hb:Show()
        elseif hb then hb:Hide() end
    end
    Ch.report, Ch.mode = r, mode
end

function O.BucketTip(r, i, mode)
    local b = r and r.buckets[i]
    if not b then return nil end
    local title
    if r.unit == 'hour' then title = ('%02d:00–%02d:00, %s'):format(b.hour, b.hour + 1, C.DayLabel(b.day, true))
    elseif r.unit == 'week' then title = C.DayLabel(b.day, true) .. ' – ' .. C.DayLabel(b.last, true)
    else title = C.DayLabel(b.day, true, true) end
    local lines = {}
    if b.future then return title, {'Later today.'} end
    lines[#lines + 1] = {'Account gold', right = b.balance and money(b.balance) or '|cff8f8f94not tracked yet|r'}
    lines[#lines + 1] = {'Income', right = UI.Colored(GREEN_HEX, money(b.inc or 0, true))}
    lines[#lines + 1] = {'Expenses', right = UI.Colored(RED_HEX, money(b.exp or 0, true))}
    lines[#lines + 1] = {'Net change', right = money((b.inc or 0) + (b.exp or 0), true)}
    if (b.hist or 0) > 0 then lines[#lines + 1] = {('Includes %s imported from Mailer (income only).'):format(short(b.hist)), .6, .6, .62} end
    for _, m in ipairs(b.markers or {}) do
        lines[#lines + 1] = {('Scope change: %s tracked from here (%s). Not income.'):format(m.name, m.balance and short(m.balance) or '?'), 1, .82, .4}
    end
    if b.partial then lines[#lines + 1] = {r.unit == 'hour' and 'This hour is not over yet.' or 'Includes today, not over yet.', 1, .82, .4} end
    lines[#lines + 1] = {mode == 'balance' and 'Balance at the end of this time: known balances plus gold in transit.' or 'Own transfers and starting balances are not counted.', .6, .6, .62}
    return title, lines
end

---------------------------------------------------------------------------------------------
-- Build
---------------------------------------------------------------------------------------------
local TILES = {{'gold', 'Account gold', 'now'}, {'inc', 'Income', 'period'}, {'exp', 'Expenses', 'period'}, {'net', 'Net change', 'period'}}

function O.Build(P, v)
    local T = UI.theme()
    local o = {}
    P.ov = o
    o.bar = UI.ScopeBar(v, function() UI.Touch(P) end)
    place(o.bar, 'TOPLEFT', v, 'TOPLEFT', 0, 0)
    o.tiles = {}
    for i, t in ipairs(TILES) do
        local c = CreateFrame('Button', nil, v, 'BackdropTemplate')
        UI.skin(c, T.card, T.line)
        c.key = t[1]
        c.title = label(c, t[2], 10, -7, 160, 11); UI.dim(c.title)
        c.badge = label(c, t[3], 0, -7, 60, 10); try(c.badge, 'SetJustifyH', 'RIGHT'); UI.dim(c.badge)
        c.value = label(c, '', 10, -22, 200, 16)
        c.sub = label(c, '', 10, -42, 200, 10); UI.dim(c.sub)
        UI.hover(c, function(self) return O.TileTip(P, self.key) end)
        o.tiles[i] = c
    end
    o.chartCard = UI.card(v, 'BALANCE')
    o.modeBal = UI.chip(o.chartCard, 'Balance', 70, function() C.DB().ui.chart = 'balance'; UI.Touch(P) end)
    o.modeIE = UI.chip(o.chartCard, 'Income & expenses', 130, function() C.DB().ui.chart = 'ie'; UI.Touch(P) end)
    o.chart = newChart(o.chartCard)
    o.chartEmpty = label(o.chartCard, '', 12, -60, 400, 12); UI.dim(o.chartEmpty); try(o.chartEmpty, 'SetJustifyH', 'CENTER')

    o.catCard = UI.card(v, 'BY CATEGORY')
    o.catRows = {}
    o.topCard = UI.card(v, 'MOST GOLD')
    o.topRows = {}
    o.avgCard = UI.card(v, 'DAILY AVERAGE')
    o.avgLine = label(o.avgCard, '', 10, -26, 300, 13)
    o.avgSub = label(o.avgCard, '', 10, -44, 300, 10); UI.dim(o.avgSub)
    o.avgHit = CreateFrame('Button', nil, o.avgCard)
    UI.hover(o.avgHit, function() return O.AvgTip(P) end)
    o.goalTitle = label(o.avgCard, '', 10, -64, 300, 11); UI.goldText(o.goalTitle)
    o.goalBg = UI.tex(o.avgCard, 'BACKGROUND'); try(o.goalBg, 'SetColorTexture', 1, 1, 1, .07)
    o.goalBar = UI.tex(o.avgCard, 'ARTWORK'); UI.color(o.goalBar, UI.gold(), .9)
    o.goalLine = label(o.avgCard, '', 10, 0, 300, 10)
    o.goalSub = label(o.avgCard, '', 10, 0, 300, 10); UI.dim(o.goalSub)
    o.goalHit = CreateFrame('Button', nil, o.avgCard)
    UI.hover(o.goalHit, function() return O.GoalTip(P) end)
    o.empty = label(v, '', 0, 0, 600, 13); UI.dim(o.empty); try(o.empty, 'SetJustifyH', 'CENTER')
end

local function catRow(parent)
    local row = CreateFrame('Button', nil, parent)
    row:SetHeight(17)
    row.name = label(row, '', 0, -2, 120, 11)
    row.bg = UI.tex(row, 'BACKGROUND'); try(row.bg, 'SetColorTexture', 1, 1, 1, .05)
    row.bar = UI.tex(row, 'ARTWORK')
    row.value = label(row, '', 0, -2, 100, 11); try(row.value, 'SetJustifyH', 'RIGHT')
    return row
end

function O.Paint(P, v, w, h)
    local o = P.ov
    local r = R.Overview()
    local barH = o.bar:Layout(w)
    local y = -barH - 6
    -- tiles
    local gap = 8
    local tw = floor((w - gap * 3) / 4)
    local g = r.gold
    local vals = {
        {money(g.total), g.transit > 0 and ('On characters %s · In transit %s'):format(short(g.on), short(g.transit)) or ('%s · known balances'):format(plural(#g.rows, 'character'))},
        {UI.Colored(GREEN_HEX, money(r.income, true)), r.histN > 0 and ('incl. %d imported'):format(r.histN) or 'money received'},
        {UI.Colored(RED_HEX, money(r.expense, true)), 'money spent'},
        {money(r.net, true), r.transfers ~= 0 and 'own transfers not counted' or 'income + expenses'},
    }
    for i, c in ipairs(o.tiles) do
        c:SetSize(tw, 58); place(c, 'TOPLEFT', v, 'TOPLEFT', (i - 1) * (tw + gap), y)
        try(c.title, 'SetWidth', tw - 70); try(c.value, 'SetWidth', tw - 20); try(c.sub, 'SetWidth', tw - 20)
        place(c.badge, 'TOPRIGHT', c, 'TOPRIGHT', -10, -7)
        c.value:SetText(vals[i][1]); c.sub:SetText(vals[i][2])
        if i == 1 then UI.goldText(c.value) elseif i == 4 then UI.plain(c.value) end
    end
    y = y - 58 - 10
    local colH = h + y
    local lw = floor((w - 10) * .63)
    local rw = w - lw - 10
    local rx = lw + 10
    -- chart card
    local mode = C.DB().ui.chart == 'ie' and 'ie' or 'balance'
    local cc = o.chartCard
    cc:SetSize(lw, colH); place(cc, 'TOPLEFT', v, 'TOPLEFT', 0, y)
    cc.title:SetText(mode == 'balance' and 'ACCOUNT GOLD OVER TIME' or 'INCOME & EXPENSES')
    try(cc.title, 'SetWidth', math.max(40, lw - 236))
    o.modeBal:SetActive(mode == 'balance'); o.modeIE:SetActive(mode == 'ie')
    place(o.modeIE, 'TOPRIGHT', cc, 'TOPRIGHT', -8, -6); place(o.modeBal, 'TOPRIGHT', cc, 'TOPRIGHT', -142, -6)
    UI.hover(o.modeBal, function() return 'Balance', {'Account gold at the end of each hour or day: known balances plus gold in transit. A gold mark = a character starts being tracked (scope change, not income).'} end)
    UI.hover(o.modeIE, function() return 'Income & expenses', {'Money received (green, up) and spent (red, down) per hour or day. No own transfers.'} end)
    local emptyText
    if #r.scope.ids == 0 and r.income == 0 then emptyText = 'No characters in this scope yet.'
    elseif r.noData then emptyText = 'No data for this period. Collection starts when a character logs in with NgcFinances.' end
    if emptyText then
        o.chart:Hide()
        o.chartEmpty:SetText(emptyText); try(o.chartEmpty, 'SetWidth', lw - 24)
        place(o.chartEmpty, 'TOP', cc, 'TOP', 0, -colH / 2 + 6); o.chartEmpty:Show()
    else
        o.chartEmpty:Hide(); o.chart:Show()
        place(o.chart, 'TOPLEFT', cc, 'TOPLEFT', 8, -38)
        paintChart(o.chart, r, mode, lw - 20, colH - 50)
    end
    -- right column: category, most gold, average + goal
    -- the column never grows past its height: Most gold gives up rows first, then By category goes
    local avgH = C.Settings().goal and 128 or 70
    local avail = colH - avgH - 16
    local topN = math.max(1, math.min(5, #g.rows, floor((avail - 90 - 36) / 18)))
    local topH = 36 + topN * 18
    local catH = avail - topH
    if catH < 60 then
        o.catCard:Hide()
        topN = math.max(1, math.min(5, #g.rows, floor((colH - avgH - 8 - 36) / 18)))
        topH = colH - avgH - 8
        O.PaintTop(P, r, rx, y, rw, topH, v, topN)
        O.PaintAverage(P, r, rx, y - topH - 8, rw, avgH, v)
        return
    end
    o.catCard:Show()
    O.PaintCategories(P, r, rx, y, rw, catH, v)
    O.PaintTop(P, r, rx, y - catH - 8, rw, topH, v, topN)
    O.PaintAverage(P, r, rx, y - catH - topH - 16, rw, avgH, v)
end

function O.PaintCategories(P, r, x, y, w, h, v)
    local o = P.ov
    local card = o.catCard
    card:SetSize(w, h); place(card, 'TOPLEFT', v, 'TOPLEFT', x, y)
    local inc, exp = R.CategoryRows(r.cats.inc), R.CategoryRows(r.cats.exp)
    local maxRows = math.max(0, floor((h - 40) / 17))
    local list = {}
    if #inc > 0 then list[#list + 1] = {head = 'Income ' .. short(r.income, true), color = UI.GREEN} end
    for _, row in ipairs(inc) do list[#list + 1] = row end
    if #exp > 0 then list[#list + 1] = {head = 'Expenses ' .. short(r.expense, true), color = UI.RED} end
    for _, row in ipairs(exp) do list[#list + 1] = row end
    if #list > maxRows then
        -- keep both groups visible: trim each to its share
        local out, half = {}, math.max(1, floor(maxRows / 2))
        local nInc, nExp = 0, 0
        for _, row in ipairs(list) do
            if row.head then out[#out + 1] = row
            elseif row.value > 0 then nInc = nInc + 1; if nInc < half then out[#out + 1] = row end
            else nExp = nExp + 1; if nExp < maxRows - half then out[#out + 1] = row end end
        end
        list = out
    end
    local maxV = 1
    for _, row in ipairs(list) do if row.value then maxV = math.max(maxV, math.abs(row.value)) end end
    for i = 1, math.max(#list, #o.catRows) do
        local row = o.catRows[i]
        local e = list[i]
        if e and i <= maxRows then
            if not row then row = catRow(card); o.catRows[i] = row end
            row:SetWidth(w - 20); place(row, 'TOPLEFT', card, 'TOPLEFT', 10, -28 - (i - 1) * 17)
            if e.head then
                row.name:SetText(e.head); UI.dim(row.name); try(row.name, 'SetWidth', w - 20)
                row.value:SetText(''); row.bar:Hide(); row.bg:Hide()
                row:SetScript('OnEnter', nil)
            else
                local nameW = floor((w - 20) * .42)
                row.name:SetText(e.label); UI.plain(row.name); try(row.name, 'SetWidth', nameW)
                local barW = math.max(10, (w - 20) - nameW - 96)
                row.bg:SetSize(barW, 6); place(row.bg, 'LEFT', row, 'LEFT', nameW + 4, 0); row.bg:Show()
                row.bar:SetSize(math.max(1, barW * math.abs(e.value) / maxV), 6); place(row.bar, 'LEFT', row, 'LEFT', nameW + 4, 0)
                UI.color(row.bar, e.value > 0 and UI.GREEN or UI.RED, .85); row.bar:Show()
                row.value:SetText(short(e.value, true)); try(row.value, 'SetWidth', 90)
                place(row.value, 'TOPRIGHT', row, 'TOPRIGHT', 0, -2)
                row.cat = e.cat
                UI.hover(row, function(self) return C.CAT_NAMES[self.cat], {'Click for these entries in History.'} end)
                row:SetScript('OnClick', function(self) UI.SelectTab(P, 'history', {cat = self.cat}) end)
            end
            row:Show()
        elseif row then row:Hide() end
    end
    card.title:SetText(#list == 0 and 'BY CATEGORY' or 'BY CATEGORY')
    if not o.catEmpty then o.catEmpty = label(card, '', 10, -30, 300, 11); UI.dim(o.catEmpty) end
    o.catEmpty:SetText(#list == 0 and 'No income or expenses in this period.' or '')
    try(o.catEmpty, 'SetWidth', w - 20)
end

function O.PaintTop(P, r, x, y, w, h, v, n)
    local o = P.ov
    local card = o.topCard
    card:SetSize(w, h); place(card, 'TOPLEFT', v, 'TOPLEFT', x, y)
    local rows = r.gold.rows
    for i = 1, math.max(n, #o.topRows) do
        local row = o.topRows[i]
        local e = rows[i]
        if e and i <= n then
            if not row then
                row = CreateFrame('Button', nil, card); row:SetHeight(17)
                row.icon = row:CreateTexture(nil, 'ARTWORK'); row.icon:SetSize(14, 14); place(row.icon, 'LEFT', row, 'LEFT', 0, 0)
                row.name = label(row, '', 20, -2, 140, 11)
                row.age = label(row, '', 0, -2, 70, 10); UI.dim(row.age); try(row.age, 'SetJustifyH', 'RIGHT')
                row.value = label(row, '', 0, -2, 100, 11); try(row.value, 'SetJustifyH', 'RIGHT')
                UI.hover(row, function(self)
                    local c = C.Char(self.id)
                    return C.CharName(self.id), {{'Gold', right = money(c and c.balance or 0)},
                        {'Updated', right = self.live and 'live' or (C.Ago(c and c.updated) .. ', ' .. (c and c.updated and C.TimeLabel(c.updated, true) or '?'))},
                        {'Click for this character in History.', .6, .6, .62}}
                end)
                row:SetScript('OnClick', function(self) UI.SelectTab(P, 'history', {char = self.id}) end)
                o.topRows[i] = row
            end
            local c = C.Char(e.id)
            row.id, row.live = e.id, e.live
            row:SetWidth(w - 20); place(row, 'TOPLEFT', card, 'TOPLEFT', 10, -28 - (i - 1) * 18)
            UI.ClassIcon(row.icon, c and c.class)
            row.name:SetText(UI.Colored(UI.ClassColor(c and c.class), e.name)); try(row.name, 'SetWidth', w - 20 - 20 - 170)
            row.value:SetText(short(e.balance)); place(row.value, 'TOPRIGHT', row, 'TOPRIGHT', -64, -2)
            row.age:SetText(e.live and UI.Colored(GREEN_HEX, 'live') or C.Ago(e.updated)); place(row.age, 'TOPRIGHT', row, 'TOPRIGHT', 0, -2)
            try(row.age, 'SetWidth', 60)
            row:Show()
        elseif row then row:Hide() end
    end
    if not o.topEmpty then o.topEmpty = label(card, '', 10, -30, 300, 11); UI.dim(o.topEmpty) end
    o.topEmpty:SetText(#rows == 0 and 'No balances in this scope.' or '')
end

function O.PaintAverage(P, r, x, y, w, h, v)
    local o = P.ov
    local card = o.avgCard
    card:SetSize(w, h); place(card, 'TOPLEFT', v, 'TOPLEFT', x, y)
    local a = r.avg
    if a.n > 0 then
        o.avgLine:SetText(money(a.value, true) .. ' |cff8f8f94per day|r')
        o.avgSub:SetText(('%s, %s – %s'):format(plural(a.n, 'full day'), C.DayLabel(a.from), C.DayLabel(a.to)))
    else
        o.avgLine:SetText('|cff8f8f94—|r')
        o.avgSub:SetText(r.period == 'today' and 'Today is not a full day yet.' or 'No full day of data in this period yet.')
    end
    try(o.avgLine, 'SetWidth', w - 20); try(o.avgSub, 'SetWidth', w - 20)
    o.avgHit:SetSize(w, 56); place(o.avgHit, 'TOPLEFT', card, 'TOPLEFT', 0, 0)
    local goal = r.goal
    local show = goal ~= nil
    for _, e in ipairs({o.goalTitle, o.goalBg, o.goalBar, o.goalLine, o.goalSub, o.goalHit}) do if show then e:Show() else e:Hide() end end
    if not show then return end
    o.goalTitle:SetText(('GOAL: %s'):format(goal.name:upper())); try(o.goalTitle, 'SetWidth', w - 20)
    o.goalBg:SetSize(w - 20, 8); place(o.goalBg, 'TOPLEFT', card, 'TOPLEFT', 10, -82)
    o.goalBar:SetSize(math.max(1, (w - 20) * goal.pct), 8); place(o.goalBar, 'TOPLEFT', card, 'TOPLEFT', 10, -82)
    o.goalLine:SetText(('%s of %s  (%d%%)'):format(short(goal.current), short(goal.amount), floor(goal.pct * 100 + .5)))
    place(o.goalLine, 'TOPLEFT', card, 'TOPLEFT', 10, -96); try(o.goalLine, 'SetWidth', w - 20)
    local sub
    if goal.reached then sub = UI.Colored(GREEN_HEX, 'Goal reached.')
    elseif goal.day then sub = ('About %s (in %s)'):format(C.DayLabel(goal.day, true), plural(goal.days, 'day'))
    else sub = 'No reliable forecast: ' .. (goal.reason or '?') end
    o.goalSub:SetText(sub); place(o.goalSub, 'TOPLEFT', card, 'TOPLEFT', 10, -111); try(o.goalSub, 'SetWidth', w - 20)
    o.goalHit:SetSize(w, h - 58); place(o.goalHit, 'TOPLEFT', card, 'TOPLEFT', 0, -58)
end

---------------------------------------------------------------------------------------------
-- Tooltips
---------------------------------------------------------------------------------------------
function O.TileTip(P, key)
    local r = R.Overview()
    if key == 'gold' then
        local g = r.gold
        local lines = {{'The last known balance of each character in the scope, plus gold in transit. Not live for characters not logged in: see the times.', .8, .8, .8}}
        for i, row in ipairs(g.rows) do
            if i > 12 then lines[#lines + 1] = {('… %d more'):format(#g.rows - 12), .6, .6, .62}; break end
            lines[#lines + 1] = {row.name .. ' |cff8f8f94' .. (row.live and 'live' or C.Ago(row.updated)) .. '|r', right = short(row.balance)}
        end
        lines[#lines + 1] = {'On characters', right = money(g.on)}
        lines[#lines + 1] = {'In transit', right = money(g.transit)}
        lines[#lines + 1] = {'Account total', right = money(g.total)}
        if #g.transfers > 0 then
            lines[#lines + 1] = {('In transit: %d own transfer(s) not taken yet.'):format(#g.transfers), 1, .82, .4}
        end
        return 'Account gold (now)', lines
    end
    local lines = {{('%s – %s, external money only (no own transfers, no starting balances).'):format(C.DayLabel(r.from, true), C.DayLabel(r.to, true)), .8, .8, .8}}
    local map = key == 'inc' and r.cats.inc or key == 'exp' and r.cats.exp or nil
    if map then
        for _, row in ipairs(R.CategoryRows(map)) do lines[#lines + 1] = {row.label, right = money(row.value, true)} end
    else
        lines[#lines + 1] = {'Income', right = money(r.income, true)}
        lines[#lines + 1] = {'Expenses', right = money(r.expense, true)}
    end
    if key ~= 'exp' and r.hist > 0 then lines[#lines + 1] = {('Includes %s imported from the old Mailer Finances (income only, before tracking).'):format(short(r.hist)), .6, .6, .62} end
    if key == 'net' and r.adjust ~= 0 then lines[#lines + 1] = {('Not tracked changes (not counted): %s'):format(money(r.adjust, true)), .6, .6, .62} end
    if key == 'net' then lines[#lines + 1] = {'Item values (NgcFarm loot value, AH prices) are never counted here.', .6, .6, .62} end
    return ({inc = 'Income', exp = 'Expenses', net = 'Net change'})[key] .. ' (period)', lines
end
function O.AvgTip(P)
    local r = R.Overview()
    local a = r.avg
    local lines = {'Income plus expenses per full day of the period; own transfers, starting balances and imported entries do not count.'}
    if a.n > 0 then
        lines[#lines + 1] = {('Base: %s (%s – %s)'):format(plural(a.n, 'full day'), C.DayLabel(a.from, true), C.DayLabel(a.to, true))}
        lines[#lines + 1] = {'Income', right = money(a.inc, true)}
        lines[#lines + 1] = {'Expenses', right = money(a.exp, true)}
    end
    lines[#lines + 1] = {'The first, partial day of tracking and today do not count.', .6, .6, .62}
    return 'Daily average', lines
end
function O.GoalTip(P)
    local r = R.Overview()
    local g = r.goal
    if not g then return nil end
    local lines = {{'Progress: account gold of the characters in the scope (known balances plus gold in transit).', .8, .8, .8},
        {'Goal', right = money(g.amount)}, {'Now', right = money(g.current)}, {'Left', right = money(g.left)}}
    if g.basis then
        lines[#lines + 1] = {('Forecast base: daily average of %s (%s – %s)%s'):format(plural(g.basis.n, 'full day'),
            C.DayLabel(g.basis.from), C.DayLabel(g.basis.to), g.basis.avg and (', ' .. money(floor(g.basis.avg + .5), true) .. ' a day') or '')}
    end
    lines[#lines + 1] = {'Own transfers and starting balances are left out. A forecast, not a promise.', .6, .6, .62}
    return 'Savings goal: ' .. g.name, lines
end

function O.Leave(P) if P.ov then P.ov.bar:Leave() end end
