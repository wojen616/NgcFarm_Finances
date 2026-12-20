"""NgcFinances inside the real NgcFarm window: NgcFarm's own test harness (tools/test_main_window.lua,
mocked WoW API, Lua 5.1) loads NgcFarm's UI, Modules and Prices, then NgcFinances registers, its page is
built with the real NgcFarm look (NgcFarmAPI.UI) and sorts by NgcFarm's own prices.
NgcFarm checkout: $NGCFARM or ../NgcFarm. Skipped when it is not there.
Run: python3 -m unittest tools/test_with_ngcfarm.py"""
import os
import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
NGCFARM = pathlib.Path(os.environ.get('NGCFARM', ROOT.parent / 'NgcFarm'))
HARNESS = NGCFARM / 'tools' / 'test_main_window.lua'
RUNNER = 'local failed = 0\nfor _, name in ipairs(order) do'

TEST = r'''
test('NgcFinances: page in the NgcFarm window', function()
    for _, name in ipairs({'MapOverlay.lua', 'Modules.lua', 'UI.lua'}) do
        assert(loadchunk(read(name), '@' .. name))('NgcFarm', ns)
    end
    local M = getmetatable(UIParent)
    for _, k in ipairs({'EnableKeyboard', 'SetPropagateKeyboardInput', 'EnableMouseWheel', 'SetTexCoord', 'SetWordWrap',
        'SetDisabledTexture', 'SetAlpha', 'SetDrawLayer', 'SetMovable', 'RegisterForDrag', 'SetClampedToScreen',
        'SetThickness', 'SetStartPoint', 'SetEndPoint', 'SetTextInsets', 'LockHighlight'}) do M[k] = M[k] or function() end end
    function M:GetHighlightTexture() return CreateFrame() end
    function M:IsVisible() return self.shown ~= false end
    function M:CreateLine() return CreateFrame() end
    UnitGUID = function() return 'Player-1-0A' end
    UnitName = function(u) if u == 'player' then return 'Ada', 'Stone' end end
    UnitFullName = function() return 'Ada', 'Stone' end
    GetRealmName = function() return '' end
    UnitClass = function() return 'Warrior', 'WARRIOR' end
    UnitFactionGroup = function() return 'Horde' end
    GetMoney = function() return 1234567 end
    GetServerTime = GetServerTime or function() return 1796370000 end
    local fns = {}
    for _, name in ipairs({'Core.lua', 'Attribution.lua', 'Mail.lua', 'Migration.lua', 'Report.lua', 'UI.lua', 'Overview.lua',
        'Characters.lua', 'History.lua', 'Settings.lua'}) do
        local f = assert(io.open(NGCF_ROOT .. '/' .. name, 'rb')); local text = f:read('*a'); f:close()
        fns[#fns + 1] = assert(loadchunk(text, '@' .. name))
    end
    local fns_ns = {}
    for _, fn in ipairs(fns) do fn('NgcFarm_Finances', fns_ns) end
    local C = fns_ns.C
    local errors = {}
    C.Say = function(m) errors[#errors + 1] = m end
    C.Login()
    assert(C.Me() and C.Me().balance == 1234567, 'logged in')
    ns.UI:Toggle()
    local panel = ns.UI.panel
    local button
    for _, b in ipairs(panel.moduleButtons) do if b.moduleID == 'finances' then button = b end end
    assert(button and button:GetText():find('Finances', 1, true) and button:GetText():find('NgcFarm_Finances\\Media\\finances', 1, true), 'Modules -> Finances with its icon')
    button.scripts.OnClick(button)
    local page = panel.modulePages.finances
    assert(panel.tab == 'module:finances' and page and not page.error, page and page.error and page.error:GetText())
    assert(page.logo and page.panel, 'page built with the logo in its header')
    local UI = fns_ns.UI
    for _, tab in ipairs(UI.TAB_ORDER) do UI.SelectTab(page.panel, tab) end
    -- NgcFarm 3.4: the session window icon "Finances — Open account finances" opens the window (/ngcfin).
    local sc = ns.Modules.Shortcut and ns.Modules.Shortcut('finances')
    if sc then
        assert(sc.label == 'Finances' and sc.action == 'Open account finances' and sc.state == 'ready', 'shortcut')
        assert(ns.Modules.OpenShortcut('finances') == true and UI.frame and UI.frame:IsShown(), 'opens the finances window')
    end
    local toc = assert(io.open(NGCF_ROOT .. '/NgcFarm_Finances.toc', 'rb')):read('*a')
    assert(toc:find('## X-NgcFarm-Module: finances', 1, true) and toc:find('## X-NgcFarm-Action: Open account finances', 1, true), 'TOC fields')
    assert(#errors == 0, table.concat(errors, ' | '))
end)
'''


@unittest.skipUnless(HARNESS.exists(), 'NgcFarm checkout not found')
class WithNgcFarmTest(unittest.TestCase):
    def test_page_in_ngcfarm(self):
        from lupa.lua51 import LuaRuntime
        text = HARNESS.read_text(encoding='utf-8')
        self.assertIn(RUNNER, text)
        text = text.replace(RUNNER, TEST + "\norder = {'NgcFinances: page in the NgcFarm window'}\n" + RUNNER)
        lua = LuaRuntime(unpack_returned_tuples=True)
        lua.globals().ROOT = str(NGCFARM).replace('\\', '/')
        lua.globals().NGCF_ROOT = str(ROOT).replace('\\', '/')
        lua.globals().NO_EXIT = True
        lua.execute(text)
        self.assertEqual(lua.globals().TEST_FAILURES, 0)


if __name__ == '__main__':
    unittest.main()
