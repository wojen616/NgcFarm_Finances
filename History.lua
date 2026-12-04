local _, ns = ...
-- NgcFinances: History tab. Every transaction, newest first: date and time, character, category,
-- description, amount (always signed: + income, - expense; green / red / neutral for own transfers,
-- starting balances and not tracked changes). Filters: period (shared with Overview), character,
-- realm, category, Income / Expenses / Transfers, text. Pages of rows (mouse wheel, arrows).
-- A selected row shows its details; own transfers show both ends and their state, and an entry can
-- be marked or linked as an own transfer by hand (only its category changes, never a balance).
local C, R, UI, A = ns.C, ns.R, ns.UI, ns.A
local H = {}
UI.tabs.history = H

local floor = math.floor
local try, place, label = UI.try, UI.place, UI.label
local ROW, DETAIL_H = 20, 74
local TYPES = {{'all', 'All', 40}, {'income', 'Income', 62}, {'expense', 'Expenses', 72}, {'transfer', 'Transfers', 74}}
local KIND_HEX = {income = UI.GREEN_HEX, expense = UI.RED_HEX, transfer = UI.BLUE_HEX, neutral = 'c8c8c8'}

local function hf(P)
    P.hf = P.hf or {char = nil, realm = 'all', cat = nil, type = 'all', text = ''}
    return P.hf
end
function H.SetFilter(P, f)
    local h = hf(P)
    h.char, h.cat, h.type, h.text, h.realm = f.char, f.cat, f.type or 'all', '', 'all'
    P.hist = P.hist or {}
    P.hist.offset, P.hist.selected = 0, nil
    if P.hs and P.hs.search then P.hs.search:SetText('') end
end

local function charItems(P)
    local h = hf(P)
    local items = {{value = false, text = 'All characters', checked = h.char == nil}}
    for _, r in ipairs(R.Characters('name')) do items[#items + 1] = {value = r.id, text = r.name, checked = h.char == r.id} end
    for id, l in pairs(C.DB().legacy) do
        if not l.assigned then items[#items + 1] = {value = id, text = l.label, checked = h.char == id} end
    end
    return items
end
local function catItems(P)
    local h = hf(P)
    local items = {{value = false, text = 'All categories', checked = h.cat == nil}}
    for _, cat in ipairs(C.CATS) do items[#items + 1] = {value = cat, text = C.CAT_NAMES[cat], checked = h.cat == cat} end
    return items
end

function H.Build(P, v)
    local s = {rows = {}, offset = 0}
    P.hs = s
    P.hist = P.hist or {offset = 0}
    local function changed() P.hist.offset = 0; P.hist.selected = nil; UI.Touch(P) end
    s.bar = UI.ScopeBar(v, changed, false)
    place(s.bar, 'TOPLEFT', v, 'TOPLEFT', 0, 0)
    s.char = UI.dropdown(v, 170, function() local h = hf(P); return h.char and C.CharName(h.char) or 'All characters' end,
        function() return charItems(P) end, function(val) hf(P).char = val or nil; changed() end, 'Character')
    s.realm = UI.dropdown(v, 130, function() return R.RealmLabel(hf(P).realm) end,
        function() return UI.RealmMenu(hf(P).realm) end, function(val) hf(P).realm = val; changed() end, 'Realm')
    s.types = {}
    for _, t in ipairs(TYPES) do
        local b = UI.chip(v, t[2], t[3], function() hf(P).type = t[1]; changed() end)
        b.value = t[1]
        s.types[#s.types + 1] = b
    end
    UI.hover(s.types[4], function() return 'Transfers', {'Gold moved between your own characters: neither income nor an expense.'} end)
    s.cat = UI.dropdown(v, 150, function() local h = hf(P); return h.cat and C.CAT_NAMES[h.cat] or 'All categories' end,
        function() return catItems(P) end, function(val) hf(P).cat = val or nil; changed() end, 'Category')
    s.search = UI.edit(v, 0, 0, 180)
    try(s.search, 'SetMaxLetters', 40); try(s.search, 'SetJustifyH', 'LEFT')
    s.search:SetScript('OnTextChanged', function(self, user)
        if user == false then return end
        hf(P).text = self:GetText() or ''
        P.hist.offset = 0
        UI.Touch(P)
    end)
    s.searchHint = label(v, 'Search', 0, 0, 60, 11); UI.dim(s.searchHint)
    s.clear = UI.chip(v, 'Clear', 52, function()
        P.hf = nil
        s.search:SetText('')
        local f = R.Filter(); f.period = C.Settings().period
        changed()
    end)
    UI.hover(s.clear, function() return 'Clear filters', {'Back to every entry of the default period.'} end)
    s.card = UI.card(v, '')
    s.heads = {}
    for i, t in ipairs({'DATE', 'CHARACTER', 'CATEGORY', 'DESCRIPTION', 'AMOUNT'}) do
        s.heads[i] = label(s.card, t, 0, 0, 100, 10); UI.goldText(s.heads[i])
    end
    try(s.heads[5], 'SetJustifyH', 'RIGHT')
    try(s.card, 'EnableMouseWheel', true)
    s.card:SetScript('OnMouseWheel', function(_, delta) P.hist.offset = math.max(0, P.hist.offset - (delta or 0) * 5); UI.Touch(P) end)
    s.foot = label(s.card, '', 10, 0, 600, 11); UI.dim(s.foot)
    s.prev = UI.chip(s.card, '<', 26, function() P.hist.offset = math.max(0, P.hist.offset - (P.hist.page or 20)); UI.Touch(P) end)
    s.next = UI.chip(s.card, '>', 26, function() P.hist.offset = P.hist.offset + (P.hist.page or 20); UI.Touch(P) end)
    s.empty = label(s.card, '', 10, -60, 600, 12); UI.dim(s.empty); try(s.empty, 'SetJustifyH', 'CENTER')
    -- details
    s.detail = UI.card(v, 'DETAILS')
    s.dText = label(s.detail, '', 10, -26, 600, 11)
    s.dText2 = label(s.detail, '', 10, -42, 600, 10); UI.dim(s.dText2)
    s.actions = {}
    local function act(text, w, fn, tipText)
        local b = UI.chip(s.detail, text, w, fn)
        if tipText then UI.hover(b, function() return text, {tipText} end) end
        s.actions[#s.actions + 1] = b
        return b
    end
    s.markBtn = act('Mark as own transfer', 150, function() H.Mark(P) end, 'Gold moved between your own characters: it stops counting as income or an expense. Balances do not change.')
    s.unmarkBtn = act('Undo mark', 90, function() local tx = P.hist.selected and C.Tx(P.hist.selected); if tx then A.Unmark(tx) end end)
    s.receivedBtn = act('Mark received', 110, function() H.Resolve(P, 'received') end, 'The recipient got this gold but it was not seen (taken while not tracked): no longer in transit.')
    s.notMineBtn = act('Not my character', 130, function() H.Resolve(P, 'notmine') end, 'The recipient is not yours: this becomes an ordinary Mail expense.')
    s.links = {}
    for i = 1, 3 do s.links[i] = act('', 220, function(self) H.Link(P, self.trId) end) end
end

function H.Mark(P)
    local tx = P.hist.selected and C.Tx(P.hist.selected)
    if tx then A.MarkTransfer(tx) end
end
function H.Link(P, trId)
    local tx = P.hist.selected and C.Tx(P.hist.selected)
    if tx and trId then A.MarkTransfer(tx, trId) end
end
function H.Resolve(P, how)
    local tx = P.hist.selected and C.Tx(P.hist.selected)
    if tx and tx.tr then A.ResolveTransfer(tx.tr, how) end
end

local function newRow(P, parent)
    local r = CreateFrame('Button', nil, parent)
    r:SetHeight(ROW)
    try(r, 'SetHighlightTexture', UI.WHITE)
    local hl = try(r, 'GetHighlightTexture'); if hl then try(hl, 'SetVertexColor', 1, 1, 1, .05) end
    r.sel = UI.tex(r, 'BORDER'); local g = UI.gold(); try(r.sel, 'SetColorTexture', g[1], g[2], g[3], .14); try(r.sel, 'SetAllPoints'); r.sel:Hide()
    r.date = label(r, '', 0, -4, 110, 11); UI.dim(r.date)
    r.char = label(r, '', 0, -4, 130, 11)
    r.cat = label(r, '', 0, -4, 110, 11)
    r.desc = label(r, '', 0, -4, 300, 11)
    r.amount = label(r, '', 0, -4, 120, 11); try(r.amount, 'SetJustifyH', 'RIGHT')
    r:SetScript('OnClick', function(self)
        P.hist.selected = P.hist.selected ~= self.id and self.id or nil
        UI.Touch(P)
    end)
    UI.hover(r, function(self)
        local tx = C.Tx(self.id)
        if not tx then return nil end
        return tx.desc or C.CAT_NAMES[tx.cat], H.TxLines(tx)
    end)
    return r
end

local SRC = {balance = 'your balance (no event described it)', loot = 'loot message', merchant = 'merchant window',
    ah = 'Auction House window', trade = 'trade window', mail = 'mailbox', quest = 'quest reward', taxi = 'flight master',
    trainer = 'trainer', mailer = 'old Mailer Finances (imported)', module = 'another NgcFarm module', cod = 'mailbox (COD)'}
function H.TxLines(tx)
    local lines = {}
    lines[#lines + 1] = {'Amount', right = C.Money(tx.a, true)}
    if tx.b then lines[#lines + 1] = {'Balance after', right = C.Money(tx.b)} end
    lines[#lines + 1] = {'Character', right = C.CharName(tx.c)}
    lines[#lines + 1] = {'Time', right = C.TimeLabel(tx.t, true)}
    if tx.k == 'init' then lines[#lines + 1] = {'Starting balance: not income.', 1, .82, .4}
    elseif tx.k == 'adj' then lines[#lines + 1] = {'Changed while not tracked: neither income nor an expense.', 1, .82, .4}
    elseif tx.k == 'hist' then lines[#lines + 1] = {'Imported from the old Mailer Finances (no balance).', 1, .82, .4} end
    if tx.p then lines[#lines + 1] = {'Category from the open window or unknown: no event confirmed it.', .6, .6, .62} end
    if tx.m then lines[#lines + 1] = {'Marked by you.', .6, .6, .62} end
    lines[#lines + 1] = {'Source: ' .. (SRC[tx.src or 'balance'] or tx.src or '?'), .6, .6, .62}
    local tr = tx.tr and C.DB().transfers[tx.tr]
    if tr then
        local state = ({transit = 'in transit', settled = 'received', returned = 'returned to sender', manual = 'settled by you'})[tr.state] or tr.state
        lines[#lines + 1] = {('Own transfer #%d: %s to %s, %s'):format(tr.id, tr.fromName or '?', tr.toName or '?', state), .62, .7, .8}
    end
    return lines
end

local function rowText(tx)
    local kind = R.RowKind(tx)
    local hex = KIND_HEX[kind]
    local amount = (kind == 'neutral' and tx.k == 'init') and C.Money(tx.a) or C.Money(tx.a, true)
    return UI.Colored(hex, amount), kind
end

function H.Paint(P, v, w, h)
    local s, st = P.hs, P.hist
    local f = hf(P)
    local barH = s.bar:Layout(w)
    -- second line: character, realm, type, category, search
    local y2 = -barH - 4
    place(s.char, 'TOPLEFT', v, 'TOPLEFT', 0, y2); s.char:Refresh(); s.char:SetActive(f.char ~= nil)
    place(s.realm, 'TOPLEFT', v, 'TOPLEFT', 176, y2); s.realm:Refresh(); s.realm:SetActive(f.realm ~= 'all')
    local x = 316
    for _, b in ipairs(s.types) do place(b, 'TOPLEFT', v, 'TOPLEFT', x, y2); x = x + b:GetWidth() + 4; b:SetActive(f.type == b.value) end
    -- category and search on the same line when they fit, else on a line of their own
    local top = y2 - 30
    if x + 6 + 150 + 6 + 140 + 60 > w then x, y2 = -6, y2 - 28; top = top - 28 end
    place(s.cat, 'TOPLEFT', v, 'TOPLEFT', x + 6, y2); s.cat:Refresh(); s.cat:SetActive(f.cat ~= nil)
    x = x + 162
    local sw = math.max(90, math.min(260, w - x - 60))
    s.search:SetWidth(sw); place(s.search, 'TOPLEFT', v, 'TOPLEFT', x, y2)
    if (s.search:GetText() or '') ~= (f.text or '') and not try(s.search, 'HasFocus') then s.search:SetText(f.text or '') end
    place(s.searchHint, 'LEFT', s.search, 'LEFT', 8, 0)
    if (f.text or '') == '' and not try(s.search, 'HasFocus') then s.searchHint:Show() else s.searchHint:Hide() end
    place(s.clear, 'TOPRIGHT', v, 'TOPRIGHT', 0, y2)
    local detailH = st.selected and DETAIL_H or 0
    local listH = h + top - (detailH > 0 and (detailH + 8) or 0)
    s.card:SetSize(w, listH); place(s.card, 'TOPLEFT', v, 'TOPLEFT', 0, top)
    -- columns
    local cx = {date = 10, char = 128, cat = 266, desc = 384}
    local amountW = 130
    local descW = math.max(80, w - cx.desc - amountW - 24)
    local heads = {{cx.date, 110}, {cx.char, 130}, {cx.cat, 110}, {cx.desc, descW}, {w - amountW - 14, amountW}}
    for i, hd in ipairs(heads) do place(s.heads[i], 'TOPLEFT', s.card, 'TOPLEFT', hd[1], -10); try(s.heads[i], 'SetWidth', hd[2]) end
    local d0, d1 = R.PeriodDays(R.Filter())
    local list, sums = R.History({from = d0, to = d1, char = f.char, realm = f.realm, cat = f.cat, type = f.type, text = f.text})
    local n = math.max(1, floor((listH - 56) / ROW))
    st.page = n
    st.offset = math.max(0, math.min(st.offset or 0, math.max(0, #list - n)))
    for i = 1, math.max(n, #s.rows) do
        local r = s.rows[i]
        local tx = list[st.offset + i]
        if tx and i <= n then
            if not r then r = newRow(P, s.card); s.rows[i] = r end
            r.id = tx.id
            r:SetWidth(w - 12); place(r, 'TOPLEFT', s.card, 'TOPLEFT', 6, -28 - (i - 1) * ROW)
            r.date:SetText(C.TimeLabel(tx.t, true)); place(r.date, 'TOPLEFT', r, 'TOPLEFT', cx.date - 6, -4)
            r.char:SetText(C.CharName(tx.c)); place(r.char, 'TOPLEFT', r, 'TOPLEFT', cx.char - 6, -4); try(r.char, 'SetWidth', 132)
            local amount, kind = rowText(tx)
            local catText = tx.k == 'init' and 'Start' or tx.k == 'adj' and 'Not tracked' or (C.CAT_NAMES[tx.cat] or '?')
            r.cat:SetText(UI.Colored(kind == 'transfer' and UI.BLUE_HEX or 'd0d0d0', catText)); place(r.cat, 'TOPLEFT', r, 'TOPLEFT', cx.cat - 6, -4)
            local desc = tx.desc or ''
            local tr = tx.tr and C.DB().transfers[tx.tr]
            if tr then
                local state = tr.state == 'transit' and '|cffffb35cin transit|r' or (tr.state == 'returned' and 'returned' or 'received')
                desc = ('%s  |cff8f8f94#%d %s|r'):format(desc, tr.id, state)
            end
            if tx.p then desc = desc .. ' |cff8f8f94?|r' end
            r.desc:SetText(desc); place(r.desc, 'TOPLEFT', r, 'TOPLEFT', cx.desc - 6, -4); try(r.desc, 'SetWidth', descW)
            r.amount:SetText(amount); place(r.amount, 'TOPRIGHT', r, 'TOPRIGHT', -4, -4); try(r.amount, 'SetWidth', amountW)
            if st.selected == tx.id then r.sel:Show() else r.sel:Hide() end
            r:Show()
        elseif r then r:Hide() end
    end
    local foot = #list == 0 and '' or ('%d–%d of %d  ·  income %s  ·  expenses %s'):format(st.offset + 1, math.min(#list, st.offset + n), #list,
        UI.Colored(UI.GREEN_HEX, C.Money(sums.inc, true, true)), UI.Colored(UI.RED_HEX, C.Money(sums.exp, true, true)))
    if sums.tr > 0 then foot = foot .. ('  ·  %d own transfer entries (not counted)'):format(sums.tr) end
    s.foot:SetText(foot); try(s.foot, 'SetWidth', w - 90); place(s.foot, 'BOTTOMLEFT', s.card, 'BOTTOMLEFT', 10, 9)
    place(s.next, 'BOTTOMRIGHT', s.card, 'BOTTOMRIGHT', -8, 6); place(s.prev, 'BOTTOMRIGHT', s.card, 'BOTTOMRIGHT', -38, 6)
    UI.setEnabled(s.prev, st.offset > 0); UI.setEnabled(s.next, st.offset + n < #list)
    local emptyText = ''
    if #list == 0 then
        emptyText = (#C.DB().tx == 0) and 'No transactions yet. Every change of your gold appears here.' or 'No entries match these filters.'
    end
    s.empty:SetText(emptyText); try(s.empty, 'SetWidth', w - 20); place(s.empty, 'TOP', s.card, 'TOP', 0, -listH / 2 + 10)
    H.PaintDetail(P, w, top - listH - 8, v)
end

function H.PaintDetail(P, w, y, v)
    local s, st = P.hs, P.hist
    local tx = st.selected and C.Tx(st.selected)
    if not tx then s.detail:Hide(); return end
    s.detail:SetSize(w, DETAIL_H); place(s.detail, 'TOPLEFT', v, 'TOPLEFT', 0, y); s.detail:Show()
    local tr = tx.tr and C.DB().transfers[tx.tr]
    local text = ('%s  ·  %s  ·  %s  ·  %s'):format(C.TimeLabel(tx.t, true), C.CharName(tx.c), C.CAT_NAMES[tx.cat] or '?', (rowText(tx)))
    local text2 = tx.desc or ''
    if tr then
        local state = ({transit = 'in transit (not taken yet)', settled = 'received', returned = 'returned to the sender', manual = 'settled by you'})[tr.state] or tr.state
        text2 = ('Own transfer #%d: %s to %s, %s, %s.'):format(tr.id, tr.fromName or '?', tr.toName or 'unknown recipient', C.Money(tr.a), state)
    elseif tx.k then
        text2 = text2 .. '  ·  not income or an expense'
    end
    s.dText:SetText(text); try(s.dText, 'SetWidth', w - 20)
    s.dText2:SetText(text2); try(s.dText2, 'SetWidth', w - 20)
    for _, b in ipairs(s.actions) do b:Hide() end
    local shown = {}
    local markable = not tx.k and not tx.tr and (tx.cat == 'mail' or tx.cat == 'other' or tx.cat == 'trade')
    if markable then
        shown[#shown + 1] = s.markBtn
        if tx.a > 0 then
            for i, cand in ipairs(A.LinkCandidates(tx)) do
                if i > 3 then break end
                local b = s.links[i]
                b.trId = cand.id
                b:SetLabel(('Link: %s, %s, %s'):format(cand.fromName or '?', C.TimeLabel(cand.sent, true), C.Money(cand.a, false, true)))
                UI.hover(b, function() return 'Link to this transfer', {('Gold sent by %s; this entry becomes its receipt (own transfer).'):format(cand.fromName or '?')} end)
                shown[#shown + 1] = b
            end
        end
    end
    if tx.m then shown[#shown + 1] = s.unmarkBtn end
    if tr and tr.state == 'transit' and tr.outTx == tx.id then
        shown[#shown + 1] = s.receivedBtn
        shown[#shown + 1] = s.notMineBtn
    end
    local x = 10
    for _, b in ipairs(shown) do
        place(b, 'BOTTOMLEFT', s.detail, 'BOTTOMLEFT', x, 8); b:Show()
        x = x + b:GetWidth() + 6
    end
end

function H.Leave(P)
    if P.hs then try(P.hs.search, 'ClearFocus'); P.hs.bar:Leave() end
end
