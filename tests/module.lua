-- Run from an isolated GameDir-shaped directory using the real X4 Lua runtime.
local ffi = require("ffi")
ffi.load = nil
local menu = {}
local timer
function GetUISafeModeOption() return false end
function getElapsedTime() return 0 end
function ReadText() return "page" end
function DebugError(msg) error(msg) end
Helper = {
    addDelayedOneTimeCallbackOnUpdate=function(cb) timer=cb end,
    setEditBoxScript=function(m,id,t,r,c,done,changed,start) return start,done end
}
dofile("extensions/x4_auto_ime/ui/ime.lua")
assert(Helper.autoImeInstalled and timer)
local function echo(id) return id end
local a,b = Helper.setEditBoxScript({editBoxActivated=echo,editboxUpdateText=echo})
assert(a(1)==1 and b(1)==1)
timer()
print("PASS: X4 LuaJIT package.loadlib, menu callbacks without ffi.load")
