local _, ns = ...
-- NgcFinances: the look (NgcFarm's own controls through NgcFarmAPI.UI, with fallbacks), the window
-- and the panel. One panel per place it shows in: the page in NgcFarm (Modules -> Finances) and the
-- own window (/ngcfin, Mailer's Finances button). Tabs: Overview, Characters, History, Settings.
-- A panel is painted when it is shown, when the data or a setting changes, never per frame; its
-- layout comes from its size alone (UI scale, window size), so switching tabs never grows it.
local C, R = ns.C, ns.R
local UI = {panels = {}, tabs = {}}
ns.UI = UI
local floor = math.floor

local MEDIA = 'Interface\\AddOns\\NgcFarm_Finances\\Media\\'
UI.ICON, UI.LOGO = MEDIA .. 'finances', MEDIA .. 'finances_logo'
local WHITE = 'Interface\\Buttons\\WHITE8X8'
UI.WHITE = WHITE
UI.GOLD_HEX, UI.DIM_HEX, UI.GREEN_HEX, UI.RED_HEX, UI.BLUE_HEX = 'd9a16b', '8f8f94', '7fd18f', 'ff7070', '9fb2cc'
UI.GREEN, UI.RED, UI.BLUE = {.5, .82, .56}, {.92, .42, .42}, {.62, .7, .8}
local DEFAULT_THEME = {bg = {.055, .055, .06, .97}, card = {.11, .11, .12, 1}, line = {.2, .2, .22, 1},
    control = {.13, .13, .14, 1}, controlEdge = {.27, .27, .29, 1}, text = {.92, .92, .92}, dim = {.58, .58, .6},
    accent = {.85, .63, .42}}

local function try(obj, method, ...)
    local fn = obj and obj[method]
    if type(fn) == 'function' then return fn(obj, ...) end
end
UI.try = try
local function kit() local api = _G.NgcFarmAPI; return api and api.UI or {} end
function UI.theme() return kit().THEME or DEFAULT_THEME end
function UI.gold() return kit().GOLD or UI.theme().accent or DEFAULT_THEME.accent end
function UI.place(w, ...) try(w, 'ClearAllPoints'); w:SetPoint(...) end
local place = UI.place
function UI.skin(f, bg, edge)
    if kit().skin then return kit().skin(f, bg, edge) end
    try(f, 'SetBackdrop', {bgFile = WHITE, edgeFile = WHITE, edgeSize = 1})
    try(f, 'SetBackdropColor', bg[1], bg[2], bg[3], bg[4] or 1)
    try(f, 'SetBackdropBorderColor', edge[1], edge[2], edge[3], edge[4] or 1)
end
local skin = UI.skin
function UI.label(parent, text, x, y, width, size)
    local f
    if kit().label then f = kit().label(parent, text or '', x or 0, y or 0, width or 100, size)
    else
        f = parent:CreateFontString(nil, 'OVERLAY', 'GameFontNormal')
        f:SetPoint('TOPLEFT', x or 0, y or 0); try(f, 'SetWidth', width or 100); try(f, 'SetJustifyH', 'LEFT')
        try(f, 'SetFont', STANDARD_TEXT_FONT or 'Fonts\\FRIZQT__.TTF', size or 14)
        local T = UI.theme(); try(f, 'SetTextColor', T.text[1], T.text[2], T.text[3])
        f:SetText(text or '')
    end
    try(f, 'SetWordWrap', false)
    return f
end
local label = UI.label
function UI.dim(fs) local T = UI.theme(); try(fs, 'SetTextColor', T.dim[1], T.dim[2], T.dim[3]); return fs end
function UI.goldText(fs) local g = UI.gold(); try(fs, 'SetTextColor', g[1], g[2], g[3]); return fs end
function UI.plain(fs) local T = UI.theme(); try(fs, 'SetTextColor', T.text[1], T.text[2], T.text[3]); return fs end
function UI.button(parent, text, x, y, w, fn)
    if kit().button then return kit().button(parent, text, x, y, w, fn) end
    local b = CreateFrame('Button', nil, parent, 'UIPanelButtonTemplate')
    b:SetPoint('TOPLEFT', x, y); b:SetSize(w, 25); b:SetText(text); b:SetScript('OnClick', fn)
    return b
end
function UI.edit(parent, x, y, w)
    local e
    if kit().edit then e = kit().edit(parent, x, y, w) else
        e = CreateFrame('EditBox', nil, parent, 'InputBoxTemplate'); e:SetSize(w, 22); e:SetPoint('TOPLEFT', x, y)
        try(e, 'SetAutoFocus', false)
        e:SetScript('OnEscapePressed', function(self) self:ClearFocus() end)
    end
    try(e, 'SetHeight', 22)
    return e
end
function UI.toggle(parent, x, y, fn)
    local t
    if kit().toggle then t = kit().toggle(parent, x, y) else
        t = CreateFrame('CheckButton', nil, parent, 'UICheckButtonTemplate'); t:SetPoint('TOPLEFT', x, y); t:SetSize(22, 22)
    end
    if fn then t:SetScript('OnClick', function(self) fn(self:GetChecked() and true or false) end) end
    return t
end
function UI.setEnabled(b, on)
    if type(b.SetEnabled) == 'function' then b:SetEnabled(on and true or false)
    elseif on then try(b, 'Enable') else try(b, 'Disable') end
    try(b, 'SetAlpha', on and 1 or .45)
end

-- Tooltip: lines = strings or {left, right = x} pairs or {text, r, g, b} (1.2: the positional
-- colour is used; before, those notes showed white). A line with more = true is a detail: shown
-- while Shift is held, otherwise one grey "Shift: details" line; Shift redraws the open tooltip.
UI.SHIFT_HINT = 'Shift: details'
local lastTip
function UI.tip(owner, title, lines)
    if not GameTooltip then return end
    GameTooltip:SetOwner(owner, 'ANCHOR_RIGHT')
    GameTooltip:SetText(title or '')
    local shift = type(IsShiftKeyDown) == 'function' and IsShiftKeyDown() and true or false
    local hidden = false
    for _, l in ipairs(lines or {}) do
        if type(l) == 'table' then
            local r, g, b = l.r or l[2] or 1, l.g or l[3] or 1, l.b or l[4] or 1
            if l.more and not shift then hidden = true
            elseif l.right ~= nil and GameTooltip.AddDoubleLine then
                GameTooltip:AddDoubleLine(l[1], l.right, r, g, b, 1, 1, 1)
            else GameTooltip:AddLine(l[1], r, g, b, true) end
        else GameTooltip:AddLine(l, 1, 1, 1, true) end
    end
    if hidden then GameTooltip:AddLine(UI.SHIFT_HINT, .6, .6, .62) end
    lastTip = hidden and {owner, title, lines} or nil
    GameTooltip:Show()
end
do
    local f = CreateFrame('Frame')
    pcall(f.RegisterEvent, f, 'MODIFIER_STATE_CHANGED')
    f:SetScript('OnEvent', function(_, _, key)
        if type(key) == 'string' and not key:find('SHIFT') then return end
        local t = lastTip
        if t and GameTooltip and type(GameTooltip.IsOwned) == 'function' and GameTooltip:IsOwned(t[1]) then UI.tip(t[1], t[2], t[3]) end
    end)
end
function UI.hideTip() if GameTooltip then GameTooltip:Hide() end end
-- Hover tooltip; fn(self) returns title, lines (evaluated when shown).
function UI.hover(f, fn)
    f:SetScript('OnEnter', function(self) local t, l = fn(self); if t then UI.tip(self, t, l) end end)
    f:SetScript('OnLeave', UI.hideTip)
end
function UI.tex(parent, layer)
    local t = parent:CreateTexture(nil, layer or 'ARTWORK')
    try(t, 'SetTexture', WHITE)
    return t
end
function UI.color(t, c, a) try(t, 'SetColorTexture', c[1], c[2], c[3], a or c[4] or 1) end

-- Flat button with a label; active = gold edge and text.
function UI.chip(parent, text, w, fn, h)
    local b = CreateFrame('Button', nil, parent, 'BackdropTemplate')
    b:SetSize(w, h or 22)
    b.text = label(b, text, 0, -5, w, 11); try(b.text, 'SetJustifyH', 'CENTER')
    try(b.text, 'ClearAllPoints'); try(b.text, 'SetPoint', 'CENTER', b, 'CENTER', 0, 0)
    b:SetScript('OnClick', fn)
    try(b, 'SetHighlightTexture', WHITE)
    local hl = try(b, 'GetHighlightTexture'); if hl then try(hl, 'SetVertexColor', 1, 1, 1, .06) end
    function b:SetActive(on)
        local T, g = UI.theme(), UI.gold()
        skin(self, on and T.card or T.control, on and {g[1], g[2], g[3], 1} or T.controlEdge)
        if on then UI.goldText(self.text) else UI.plain(self.text) end
        self.active = on
    end
    function b:SetLabel(t) self.text:SetText(t) end
    function b:Fit(width) self:SetWidth(width); try(self.text, 'SetWidth', width - 6) end
    b:SetActive(false)
    return b
end
function UI.card(parent, title)
    local T = UI.theme()
    local c = CreateFrame('Frame', nil, parent, 'BackdropTemplate')
    skin(c, T.card, T.line)
    c.title = label(c, title or '', 10, -8, 300, 11); UI.goldText(c.title)
    return c
end

-- Class icon (the game's class icon sheet); a question mark when unknown.
local CLASS_SHEET = 'Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Classes'
function UI.ClassIcon(t, class)
    local coords = class and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class]
    if coords then
        try(t, 'SetTexture', CLASS_SHEET)
        try(t, 'SetTexCoord', coords[1], coords[2], coords[3], coords[4])
    else
        try(t, 'SetTexture', 'Interface\\Icons\\INV_Misc_QuestionMark')
        try(t, 'SetTexCoord', .07, .93, .07, .93)
    end
end
function UI.ClassColor(class)
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    return c and ('%02x%02x%02x'):format(floor(c.r * 255), floor(c.g * 255), floor(c.b * 255)) or 'e8e8e8'
end
function UI.Colored(hex, text) return ('|cff%s%s|r'):format(hex, text) end

---------------------------------------------------------------------------------------------
-- Drop-down menu (one shared list): items = {{value, text, checked, keepOpen}}; fn(value).
---------------------------------------------------------------------------------------------
local MENU_ROW = 20
function UI.Menu(owner, items, fn, width)
    local m = UI.menu
    local T = UI.theme()
    if not m then
        m = CreateFrame('Frame', 'NgcFinancesMenu', UIParent, 'BackdropTemplate')
        skin(m, {.08, .08, .09, .98}, T.controlEdge)
        try(m, 'SetFrameStrata', 'FULLSCREEN_DIALOG')
        try(m, 'EnableMouse', true)
        try(m, 'SetClampedToScreen', true)
        m.rows = {}
        UI.menu = m
    end
    if m:IsShown() and m.owner == owner then m:Hide(); return end
    m.owner, m.items, m.fn = owner, items, fn
    width = width or math.max(160, (try(owner, 'GetWidth') or 160))
    m:SetSize(width, #items * MENU_ROW + 8)
    for i, it in ipairs(items) do
        local r = m.rows[i]
        if not r then
            r = CreateFrame('Button', nil, m)
            r.text = label(r, '', 22, -4, width - 28, 11)
            r.check = label(r, '', 6, -4, 14, 11); UI.goldText(r.check)
            try(r, 'SetHighlightTexture', WHITE)
            local hl = try(r, 'GetHighlightTexture'); if hl then try(hl, 'SetVertexColor', 1, 1, 1, .08) end
            r:SetScript('OnClick', function(self)
                local item = m.items[self.index]
                if not item then return end
                if not item.keepOpen then m:Hide() end
                m.fn(item.value)
                if item.keepOpen and m:IsShown() then UI.PaintMenu() end
            end)
            m.rows[i] = r
        end
        r.index = i
        r:SetSize(width - 8, MENU_ROW); place(r, 'TOPLEFT', m, 'TOPLEFT', 4, -4 - (i - 1) * MENU_ROW)
        try(r.text, 'SetWidth', width - 30)
        r:Show()
    end
    for i = #items + 1, #m.rows do m.rows[i]:Hide() end
    place(m, 'TOPLEFT', owner, 'BOTTOMLEFT', 0, -2)
    m:Show()
    UI.PaintMenu()
end
function UI.PaintMenu()
    local m = UI.menu
    if not (m and m:IsShown()) then return end
    if m.refresh then m.items = m.refresh() or m.items end
    for i, it in ipairs(m.items) do
        local r = m.rows[i]
        if r then
            r.text:SetText(it.text)
            r.check:SetText(it.checked and '|TInterface\\Buttons\\UI-CheckBox-Check:14:14|t' or '')
            if it.checked then UI.goldText(r.text) else UI.plain(r.text) end
        end
    end
end
function UI.CloseMenu() if UI.menu then UI.menu:Hide() end end
-- A drop-down button: label shows the current choice (cut to its width; the full text in the tooltip).
function UI.dropdown(parent, w, getText, getItems, onSelect, tipTitle)
    local b = UI.chip(parent, '', w, nil)
    b.arrow = label(b, '|TInterface\\Buttons\\Arrow-Down-Up:10:10:0:-2|t', 0, -5, 14, 11); UI.dim(b.arrow)
    try(b.text, 'SetJustifyH', 'LEFT')
    function b:Refresh()
        local t = getText()
        self.full = t
        self.text:SetText(t)
        try(self.text, 'ClearAllPoints'); try(self.text, 'SetPoint', 'LEFT', self, 'LEFT', 8, 0)
        try(self.text, 'SetWidth', self:GetWidth() - 24)
        place(self.arrow, 'RIGHT', self, 'RIGHT', -6, 0)
    end
    b:SetScript('OnClick', function(self)
        UI.Menu(self, getItems(), function(v) onSelect(v); self:Refresh() end, math.max(self:GetWidth(), 170))
    end)
    UI.hover(b, function(self) return tipTitle or 'Choose', {self.full or ''} end)
    b:Refresh()
    return b
end

---------------------------------------------------------------------------------------------
-- Panel
---------------------------------------------------------------------------------------------
UI.TAB_ORDER = {'overview', 'characters', 'history', 'settings'}
UI.TAB_NAMES = {overview = 'Overview', characters = 'Characters', history = 'History', settings = 'Settings'}
UI.TAB_W = {overview = 92, characters = 104, history = 84, settings = 84}

function UI.CreatePanel(parent, host)
    local P = CreateFrame('Frame', nil, parent)
    P.host = host
    P.tab = 'overview'
    P.views = {}
    P.tabButtons = {}
    local x = 0
    for _, key in ipairs(UI.TAB_ORDER) do
        local b = UI.chip(P, UI.TAB_NAMES[key], UI.TAB_W[key], function() UI.SelectTab(P, key) end, 24)
        place(b, 'TOPLEFT', P, 'TOPLEFT', x, 0)
        b.key = key
        P.tabButtons[key] = b
        x = x + UI.TAB_W[key] + 4
    end
    P.status = label(P, '', 0, -5, 400, 11); UI.dim(P.status); try(P.status, 'SetJustifyH', 'RIGHT')
    for _, key in ipairs(UI.TAB_ORDER) do
        local view = CreateFrame('Frame', nil, P)
        place(view, 'TOPLEFT', P, 'TOPLEFT', 0, -32)
        view:Hide()
        P.views[key] = view
        local tab = UI.tabs[key]
        if tab and tab.Build then
            local ok, err = pcall(tab.Build, P, view)
            if not ok then
                view.error = label(view, '|cffff7070' .. tostring(err) .. '|r', 0, 0, 900, 12)
                C.Say(tostring(err))
            end
        end
    end
    if type(P.HookScript) == 'function' then
        pcall(P.HookScript, P, 'OnShow', function() UI.Paint(P, true) end)
        pcall(P.HookScript, P, 'OnHide', function() UI.CloseMenu(); UI.Leave(P) end)
    end
    UI.panels[#UI.panels + 1] = P
    UI.SelectTab(P, 'overview')
    return P
end

function UI.SetSize(P, w, h)
    w, h = floor(w), floor(h)
    if P.w ~= w or P.h ~= h then P.paintedKey = nil end
    P.w, P.h = w, h
    P:SetSize(w, h)
    for _, v in pairs(P.views) do v:SetSize(w, h - 32) end
    place(P.status, 'TOPRIGHT', P, 'TOPRIGHT', 0, -6)
    try(P.status, 'SetWidth', math.max(100, w - 400))
end

function UI.SelectTab(P, key, filter)
    UI.CloseMenu()
    UI.hideTip()
    if P.tab ~= key then UI.Leave(P) end
    P.tab = UI.TAB_NAMES[key] and key or 'overview'
    for k, b in pairs(P.tabButtons) do b:SetActive(k == P.tab) end
    for k, v in pairs(P.views) do if k == P.tab then v:Show() else v:Hide() end end
    local tab = UI.tabs[P.tab]
    if filter and tab and tab.SetFilter then tab.SetFilter(P, filter) end
    P.paintedKey = nil
    UI.Paint(P, true)
end

-- Leaving a tab: no edit box keeps the focus.
function UI.Leave(P)
    for _, tab in pairs(UI.tabs) do if tab.Leave then pcall(tab.Leave, P) end end
end

local function visible(P)
    if not (P and P:IsShown()) then return false end
    if type(P.IsVisible) == 'function' then return P:IsVisible() ~= false end
    return true
end
UI.Visible = visible
local function paintKey(P)
    local f = R.Filter()
    return table.concat({C.version, P.tab, P.w or 0, P.h or 0, f.chars, f.realm, f.period, tostring(f.from),
        tostring(f.to), C.Today(), floor(C.Now() / 300), P.dirty or 0}, ':')
end
function UI.Paint(P, force)
    if not visible(P) then return end
    local key = paintKey(P)
    if not force and key == P.paintedKey then return end
    P.paintedKey = key
    local tab = UI.tabs[P.tab]
    if tab and tab.Paint then
        local ok, err = pcall(tab.Paint, P, P.views[P.tab], P.w or 900, (P.h or 600) - 32)
        if not ok then C.Say('|cffff7070' .. tostring(err) .. '|r') end
    end
    local me = C.Me()
    if C.waiting then P.status:SetText('|cffff7070Old NgcFinances data not moved yet: read only (run the NGC updater).|r')
    elseif C.newer then P.status:SetText('|cffff7070Saved by a newer NgcFarm Finances: read only.|r')
    elseif not C.Enabled() then P.status:SetText('|cffffb35cTracking is off (Settings).|r')
    else P.status:SetText(me and ('Tracking ' .. C.CharName(me.id)) or '') end
end
function UI.RefreshAll()
    for _, P in ipairs(UI.panels) do if visible(P) then UI.Paint(P) end end
    UI.PaintMenu()
end
function UI.Touch(P) P.dirty = (P.dirty or 0) + 1; UI.Paint(P) end
C.OnChange(function() UI.RefreshAll() end)

---------------------------------------------------------------------------------------------
-- The own window
---------------------------------------------------------------------------------------------
local WIN_W, WIN_H = 1060, 720
local function screen()
    local w = tonumber(UIParent and try(UIParent, 'GetWidth')) or 1920
    local h = tonumber(UIParent and try(UIParent, 'GetHeight')) or 1080
    if w <= 0 then w = 1920 end
    if h <= 0 then h = 1080 end
    return w, h
end
function UI.Window()
    if UI.frame then return UI.frame end
    local T, g = UI.theme(), UI.gold()
    local f = CreateFrame('Frame', 'NgcFinancesFrame', UIParent, 'BackdropTemplate')
    UI.frame = f
    skin(f, T.bg, T.line)
    try(f, 'SetFrameStrata', 'DIALOG')
    try(f, 'EnableMouse', true)
    try(f, 'SetMovable', true)
    try(f, 'SetClampedToScreen', true)
    try(f, 'RegisterForDrag', 'LeftButton')
    f:SetScript('OnDragStart', function(self) try(self, 'StartMoving') end)
    f:SetScript('OnDragStop', function(self) try(self, 'StopMovingOrSizing') end)
    f.logo = f:CreateTexture(nil, 'ARTWORK'); f.logo:SetSize(28, 28); place(f.logo, 'TOPLEFT', f, 'TOPLEFT', 12, -8)
    try(f.logo, 'SetTexture', UI.LOGO)
    f.title = label(f, 'NgcFarm Finances', 48, -14, 300, 15); UI.goldText(f.title)
    f.close = CreateFrame('Button', nil, f)
    f.close:SetSize(22, 22); place(f.close, 'TOPRIGHT', f, 'TOPRIGHT', -8, -9)
    f.close.text = label(f.close, 'x', 7, -3, 14, 15); UI.dim(f.close.text)
    try(f.close, 'SetHighlightTexture', WHITE)
    local ch = try(f.close, 'GetHighlightTexture'); if ch then try(ch, 'SetVertexColor', 1, 1, 1, .08) end
    f.close:SetScript('OnClick', function() f:Hide() end)
    f.accent = f:CreateTexture(nil, 'ARTWORK'); place(f.accent, 'TOPLEFT', f, 'TOPLEFT', 1, -44)
    try(f.accent, 'SetColorTexture', g[1], g[2], g[3], .9)
    f.panel = UI.CreatePanel(f, 'window')
    place(f.panel, 'TOPLEFT', f, 'TOPLEFT', 14, -54)
    f:SetScript('OnShow', function() UI.LayoutWindow() end)
    if UISpecialFrames then table.insert(UISpecialFrames, 'NgcFinancesFrame') end
    f:Hide()
    place(f, 'CENTER', UIParent, 'CENTER', 0, 0)
    return f
end
function UI.LayoutWindow()
    local f = UI.frame
    if not f then return end
    local sw, sh = screen()
    local w, h = math.min(WIN_W, sw - 40), math.min(WIN_H, sh - 40)
    w, h = math.max(w, 640), math.max(h, 480)
    f:SetSize(w, h)
    f.accent:SetSize(w - 2, 2)
    UI.SetSize(f.panel, w - 28, h - 66)
    UI.Paint(f.panel, true)
end
function UI.Open(tab, filter)
    local f = UI.Window()
    f:Show()
    UI.LayoutWindow()
    UI.SelectTab(f.panel, tab or f.panel.tab or 'overview', filter)
    return true
end
function UI.Toggle()
    local f = UI.Window()
    if f:IsShown() then f:Hide() else UI.Open() end
end

---------------------------------------------------------------------------------------------
-- NgcFarm module page (Modules -> Finances)
---------------------------------------------------------------------------------------------
local API = _G.NgcFarmAPI
if type(API) == 'table' and type(API.RegisterModule) == 'function' then
    pcall(API.RegisterModule, {
        id = 'finances', name = 'Finances', icon = UI.ICON,
        description = 'Account gold, income and expenses of all your characters, own transfers, history and a savings goal.',
        Build = function(page)
            local logo = page:CreateTexture(nil, 'ARTWORK'); logo:SetSize(26, 26); place(logo, 'TOPLEFT', page, 'TOPLEFT', 18, -14)
            try(logo, 'SetTexture', UI.LOGO)
            page.logo = logo
            page.title = label(page, 'NGCFINANCES', 52, -20, 300, 14); UI.goldText(page.title)
            page.open = UI.chip(page, 'Open window', 104, function() UI.Open(page.panel and page.panel.tab) end)
            place(page.open, 'TOPRIGHT', page, 'TOPRIGHT', -18, -16)
            UI.hover(page.open, function() return 'Open window', {'The same finances in their own window (/ngcfin).'} end)
            local P = UI.CreatePanel(page, 'page')
            place(P, 'TOPLEFT', page, 'TOPLEFT', 18, -52)
            local pw = tonumber(try(page, 'GetWidth')) or 1024
            local ph = tonumber(try(page, 'GetHeight')) or 662
            UI.SetSize(P, pw - 36, ph - 64)
            page.panel = P
        end,
        OnShow = function(page) if page.panel then UI.Paint(page.panel, true) end end,
        OnHide = function(page) UI.CloseMenu(); if page.panel then UI.Leave(page.panel) end end,
        -- NgcFarm 3.4: the icon in the session window opens the finances window (/ngcfin).
        shortcut = {label = 'Finances', action = 'Open account finances',
            Open = function() local FA = _G.NgcFinancesAPI; return FA and FA.Open and FA.Open() or false end},
    })
end

SLASH_NGCFINANCES1 = '/ngcfin'
SLASH_NGCFINANCES2 = '/ngcfinances'
-- Only a new key: never assign the global SlashCmdList itself (that write taints the variable and
-- Blizzard's macro code reads it for non-secure commands such as /tm -> blocked SetRaidTarget).
SlashCmdList.NGCFINANCES = function(msg)
    msg = C.trim(msg):lower()
    if msg == 'diag' then
        local me = C.Me()
        C.Say(me and ('%s (%s), realm "%s", balance %s, %d transactions.'):format(me.full or me.name, me.id, me.realm or '',
            C.Money(me.balance or 0), #C.DB().tx) or 'not ready yet')
        return
    end
    UI.Toggle()
end
