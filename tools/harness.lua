-- Mocked WoW client for NgcFinances tests (Lua 5.1 through lupa). Loaded by test_*.lua with ROOT set.
-- session(char) = a login (a /reload or another character): the addon files run again with a new
-- addon table; NgcFinancesDB (and NgcFarmDB) stay, like SavedVariables.
local H = {}
local noop = function() end
local frames = {}
H.frames = frames
local F = {}
local FM = {__index = function(_, k) return F[k] or (type(k) == 'string' and k:match('^%u') and noop) or nil end}
function F:SetScript(k, v) self.scripts[k] = v end
function F:GetScript(k) return self.scripts[k] end
function F:HookScript(k, v) local old = self.scripts[k]; self.scripts[k] = function(...) if old then old(...) end; v(...) end end
function F:RegisterEvent(e) self.events[e] = true end
function F:SetSize(w, h) self.w, self.h = w, h end
function F:SetWidth(w) self.w = w end
function F:SetHeight(h) self.h = h end
function F:GetWidth() return self.w or 0 end
function F:GetHeight() return self.h or 0 end
function F:SetPoint(...) self.points = self.points or {}; self.points[#self.points + 1] = {...} end
function F:ClearAllPoints() self.points = {} end
function F:Show() local was = self.shown; self.shown = true; if not was and self.scripts.OnShow then self.scripts.OnShow(self) end end
function F:Hide() local was = self.shown; self.shown = false; if was and self.scripts.OnHide then self.scripts.OnHide(self) end end
function F:IsShown() return self.shown end
function F:IsVisible() local f = self; while f do if not f.shown then return false end; f = f.parent end; return true end
function F:SetText(t) self.text = t end
function F:GetText() return self.text end
function F:SetChecked(v) self.checked = v end
function F:GetChecked() return self.checked end
function F:CreateTexture() return CreateFrame('Texture', nil, self) end
function F:CreateFontString() return CreateFrame('FontString', nil, self) end
function F:CreateLine() return CreateFrame('Line', nil, self) end
function F:GetEffectiveScale() return 1 end
function F:GetFrameLevel() return 1 end
function F:HasFocus() return false end
function F:GetParent() return self.parent end
function F:SetParent(p) self.parent = p end
function F:GetFontString() return self.fs end
function F:SetFontString(fs) self.fs = fs end
function F:GetHighlightTexture() return CreateFrame('Texture', nil, self) end
function F:GetFont() return 'font', 12 end
function F:GetStringHeight() return 12 end
function CreateFrame(kind, name, parent)
    local f = setmetatable({kind = kind, parent = parent, scripts = {}, events = {}, shown = true}, FM)
    if name then _G[name] = f end
    frames[#frames + 1] = f
    return f
end
function H.fire(event, ...)
    for _, f in ipairs(frames) do
        if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
    end
end
GameTooltip = CreateFrame('GameTooltip')
function GameTooltip:SetText(t) self.title = t; self.lines = {} end
function GameTooltip:SetOwner() self.title = nil; self.lines = {} end
function GameTooltip:AddLine(t) self.lines = self.lines or {}; self.lines[#self.lines + 1] = t end
function GameTooltip:AddDoubleLine(a, b) self.lines = self.lines or {}; self.lines[#self.lines + 1] = a .. ' = ' .. tostring(b) end
UIParent = CreateFrame('Frame', 'UIParent'); UIParent.w, UIParent.h = 1920, 1080
UISpecialFrames = {}
STANDARD_TEXT_FONT = 'font'
CLASS_ICON_TCOORDS = {WARRIOR = {0, .25, 0, .25}, MAGE = {.25, .5, 0, .25}}
RAID_CLASS_COLORS = {WARRIOR = {r = .78, g = .61, b = .43}, MAGE = {r = .25, g = .78, b = .92}}
YOU_LOOT_MONEY = 'You loot %s'
LOOT_MONEY_SPLIT = 'Your share of the loot is %s.'
GOLD_AMOUNT, SILVER_AMOUNT, COPPER_AMOUNT = '%d Gold', '%d Silver', '%d Copper'
AUCTION_SOLD_MAIL_SUBJECT = 'Auction successful: %s'
AUCTION_EXPIRED_MAIL_SUBJECT = 'Auction expired: %s'
AUCTION_REMOVED_MAIL_SUBJECT = 'Auction cancelled: %s'
AUCTION_OUTBID_MAIL_SUBJECT = 'Outbid on %s'
AUCTION_WON_MAIL_SUBJECT = 'Auction won: %s'
AUCTION_INVOICE_MAIL_SUBJECT = 'Sale Pending: %s'
COD_PAYMENT = 'COD Payment: %s'
SlashCmdList = {}

-- clocks: server (UTC) and GetTime
H.now = 20791 * 86400 + 10 * 3600          -- 04.12.2026 10:00 UTC
H.clock = 1000
H.realmOffset = 3600
function GetServerTime() return H.now end
function time() return H.now end
function date(fmt, t) return os.date(fmt, t or H.now) end
function GetGameTime() local s = H.now + H.realmOffset; return math.floor(s % 86400 / 3600), math.floor(s % 3600 / 60) end
function GetTime() return H.clock end
local timers = {}
C_Timer = {After = function(s, fn) timers[#timers + 1] = {at = H.clock + s, fn = fn} end}
function H.advance(sec)
    local target = H.clock + (sec or 0)
    while true do
        table.sort(timers, function(a, b) return a.at < b.at end)
        local t = timers[1]
        if not t or t.at > target then break end
        table.remove(timers, 1)
        H.clock = math.max(H.clock, t.at)
        t.fn()
    end
    H.clock = target
end
function H.wait(sec) H.now = H.now + sec; H.advance(sec) end

-- the logged-in character
H.char = nil
function UnitGUID(u) return u == 'player' and H.char and H.char.guid or nil end
function UnitName(u)
    if u == 'player' and H.char then return H.char.name, H.char.surname end
    if u == 'NPC' then return H.tradeWith end
end
function GetUnitName(u) if u == 'NPC' then return H.tradeWith end; return UnitName(u) end
function UnitFullName(u) if u == 'player' and H.char then return H.char.name, H.char.surname end end
function GetRealmName() return H.char and H.char.realm or '' end
function UnitFactionGroup() return H.char and H.char.faction or 'Horde' end
function UnitClass() return 'Warrior', H.char and H.char.class or 'WARRIOR' end
function GetMoney() return H.char and H.char.money or 0 end
function GetLocale() return 'enUS' end
function H.setMoney(m) H.char.money = m; H.fire('PLAYER_MONEY') end
function H.addMoney(d) H.setMoney(H.char.money + d) end

-- mail
H.inbox = {}
function GetInboxNumItems() return #H.inbox end
function GetInboxHeaderInfo(i)
    local m = H.inbox[i]
    if not m then return nil end
    local canReply = m.canReply
    if canReply == nil then canReply = not m.system end
    return nil, nil, m.sender, m.subject, m.money or 0, m.cod or 0, 29, m.count or 0, false, m.returned or false, false, canReply, false
end
function GetInboxInvoiceInfo(i)
    local v = H.inbox[i] and H.inbox[i].invoice
    if not v then return nil end
    return v.type, v.item, v.buyer, v.bid, v.buyout, v.deposit, v.cut, 0, 0, 0, v.count
end
function TakeInboxMoney(i)
    local m = H.inbox[i]
    if m and (m.money or 0) > 0 then H.owed = (H.owed or 0) + m.money; m.money = 0; if (m.count or 0) == 0 then table.remove(H.inbox, i) end end
end
function TakeInboxItem(i) end
function AutoLootMailItem(i) TakeInboxMoney(i) end
-- the server pays what the takes owe (one PLAYER_MONEY)
function H.pay() local o = H.owed or 0; H.owed = 0; if o > 0 then H.addMoney(o) end; H.fire('MAIL_INBOX_UPDATE') end
H.send = {money = 0, postage = 30, cod = 0}
function GetSendMailMoney() return H.send.money end
function GetSendMailPrice() return H.send.postage end
function GetSendMailCOD() return H.send.cod end
function SendMail() end
function GetRepairAllCost() return H.repairCost or 0, (H.repairCost or 0) > 0 end
function RepairAllItems() end
function InRepairMode() return H.repairMode or false end
function GetPlayerTradeMoney() return H.tradeGive or 0 end
function GetTargetTradeMoney() return H.tradeGet or 0 end
function TaxiNodeCost() return 500 end
function TakeTaxiNode() end
function GetTrainerServiceCost() return 1000 end
function BuyTrainerService() end

local originals = {}
function hooksecurefunc(a, b, c)
    local tbl, name, fn = _G, a, b
    if type(a) == 'table' then tbl, name, fn = a, b, c end
    local orig = tbl[name]
    if type(orig) ~= 'function' then return end
    originals[name] = originals[name] or orig
    tbl[name] = function(...) local r = {orig(...)}; fn(...); return unpack(r) end
end

local FILES = {'Core.lua', 'Attribution.lua', 'Mail.lua', 'Migration.lua', 'Report.lua', 'UI.lua', 'Overview.lua',
    'Characters.lua', 'History.lua', 'Settings.lua'}
H.FILES = FILES
function H.read(path)
    local f = assert(io.open(path, 'rb')); local t = f:read('*a'); f:close(); return t
end
-- A new session (login) of character c = {guid, name, surname, realm, money, class, faction}.
function H.session(c)
    for name, f in pairs(originals) do _G[name] = f end
    for i = #frames, 1, -1 do frames[i].events = {} end      -- the old session's frames are gone
    timers = {}
    H.char = c
    H.inbox = {}
    H.owed = 0
    local ns = {}
    for _, name in ipairs(FILES) do
        local chunk = assert(loadstring(H.read(ROOT .. '/' .. name), '@' .. name))
        chunk('NgcFarm_Finances', ns)
    end
    H.ns = ns
    H.fire('ADDON_LOADED', 'NgcFarm_Finances')
    H.fire('PLAYER_LOGIN')
    H.fire('PLAYER_ENTERING_WORLD', true, false)
    return ns
end

-- tests
local tests, order = {}, {}
function H.test(name, fn) tests[name] = fn; order[#order + 1] = name end
function H.run()
    local passed, failed = 0, {}
    for _, name in ipairs(order) do
        NgcFinancesDB, NgcFarmDB, NgcFarmAPI, NgcFinancesAPI, NgcFinances = nil, nil, nil, nil, nil
        H.now, H.clock = 20791 * 86400 + 10 * 3600, 1000
        local ok, err = pcall(tests[name])
        if ok then passed = passed + 1 else failed[#failed + 1] = name .. ': ' .. tostring(err) end
    end
    return passed, #order, table.concat(failed, '\n')
end
return H
