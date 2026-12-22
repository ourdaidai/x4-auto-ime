-- Exercise the cross-thread branch without sending messages to another application.
local ffi = require("ffi")
local realLoad = ffi.load
local w = ffi.cast("void*", 1)
local pid, opened, mode, calls = 10, 1, 8, 0
local user = {
    GetForegroundWindow = function() return w end,
    GetWindowThreadProcessId = function(_, p) p[0]=pid return 3 end,
    GetKeyboardLayout = function() return 2052 end,
    SendMessageTimeoutW = function(_, msg, cmd, value, _, timeout, out)
        assert(msg==0x283 and timeout==40)
        calls=calls+1
        if cmd==6 then opened=value elseif cmd==2 then mode=value end
        out[0]=cmd==5 and opened or mode
        return 1
    end
}
local libs = {
    user32=user,
    kernel32={GetCurrentProcessId=function() return 10 end, GetCurrentThreadId=function() return 2 end},
    imm32={ImmGetDefaultIMEWnd=function() return w end}
}
ffi.load=function(name) return libs[name] or realLoad(name) end
local tick
function getElapsedTime() return 0 end
function ReadText() return "page" end
function DebugError(msg) error(msg) end
function IsValidWidgetElement() return true end
Helper={
    addDelayedOneTimeCallbackOnUpdate=function(cb) tick=cb end,
    setEditBoxScript=function(m,id,t,r,c,done,changed,start) return start,done end
}
dofile("x4_auto_ime/ui/ime.lua")
assert(opened==0)
local function noop() end
local start,done=Helper.setEditBoxScript({editBoxActivated=noop,editboxUpdateText=noop})
start(3)
assert(opened==1 and mode==9)
local n=calls
tick()
pid=11
done(3)
assert(calls==n)
pid=10
tick()
assert(opened==0)
print("PASS: simulated cross-thread messages, conversion flags, PID guard, deduplication")

-- Simulate a menu state that exposes ffi.C but no ffi.load.
local other = ffi.cast("void*", 2)
user.GetCurrentProcessId = libs.kernel32.GetCurrentProcessId
user.FindWindowExA = function(_, prev, cls)
    assert(cls=="IME")
    if prev==nil then return other end
    assert(prev==other)
    return w
end
user.GetWindowThreadProcessId = function(hwnd, p)
    p[0]=pid
    return hwnd==other and 4 or 3
end
local send = user.SendMessageTimeoutW
user.SendMessageTimeoutW = function(hwnd,...)
    assert(hwnd==w)
    return send(hwnd,...)
end
ffi.load=nil
ffi.C=user
Helper.autoImeInstalled=nil
Helper.setEditBoxScript=function(m,id,t,r,c,done,changed,start) return start,done end
opened=1
dofile("x4_auto_ime/ui/ime.lua")
assert(opened==0)
start,done=Helper.setEditBoxScript({editBoxActivated=noop,editboxUpdateText=noop})
start(4)
assert(opened==1)
done(4)
assert(opened==0)
print("PASS: no ffi.load, skip same-process IME on wrong thread")
