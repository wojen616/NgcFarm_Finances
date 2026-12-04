"""Run tools/test_finances.lua (mocked WoW client, tools/harness.lua) under Lua 5.1 through lupa:
python3 -m unittest tools/test_finances.py"""
import pathlib
import unittest

from lupa.lua51 import LuaRuntime  # WoW runs Lua 5.1

ROOT = pathlib.Path(__file__).resolve().parent.parent


class FinancesTest(unittest.TestCase):
    def test_lua_suite(self):
        lua = LuaRuntime(unpack_returned_tuples=True)
        lua.globals().ROOT = str(ROOT).replace('\\', '/')
        passed, total, failed = lua.execute((ROOT / 'tools' / 'test_finances.lua').read_text(encoding='utf-8'))
        print(f'\n{passed}/{total} Lua tests passed')
        self.assertEqual(passed, total, failed)


if __name__ == '__main__':
    unittest.main()
