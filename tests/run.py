"""Run Lua tests using the local X4 Lua runtime, without distributing it."""
import ctypes as c
from pathlib import Path
import sys

lua = c.CDLL(str(Path(sys.argv[1]).resolve() / "lua51_64.dll"))
lua.luaL_newstate.restype = c.c_void_p
L = c.c_void_p(lua.luaL_newstate())
lua.luaL_openlibs(L)
lua.lua_tolstring.restype = c.c_char_p
try:
    for file in sys.argv[2:]:
        if lua.luaL_loadstring(L, Path(file).read_bytes()) or lua.lua_pcall(L, 0, 0, 0):
            raise RuntimeError(lua.lua_tolstring(L, -1, None).decode(errors="replace"))
finally:
    lua.lua_close(L)
