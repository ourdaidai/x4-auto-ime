-- Real IMM and hidden HWND. Stub only X4 callbacks and foreground selection.
local ffi = require("ffi")
ffi.cdef[[
void *CreateWindowExA(unsigned long, const char*, const char*, unsigned long,
 int,int,int,int,void*,void*,void*,void*);
int DestroyWindow(void*);
]]
local loadlib = ffi.load
local user = loadlib("user32")
local imm = loadlib("imm32")
local win = user.CreateWindowExA(0,"EDIT","",0,0,0,100,30,nil,nil,nil,nil)
assert(win ~= nil)
local foreground = win
local proxy = setmetatable({
    GetForegroundWindow = function() return foreground end,
    GetKeyboardLayout = function() return ffi.cast("void*",0x804) end
}, {__index=user})
ffi.load = function(name)
    if name == "user32" then return proxy end
    return loadlib(name)
end
local tick, valid = nil, true
function DebugError(msg) error(msg) end
function ReadText() return "page" end
function getElapsedTime() return 0 end
function IsValidWidgetElement() return valid end
Helper = {
    addDelayedOneTimeCallbackOnUpdate=function(cb) tick=cb end,
    setEditBoxScript=function(m,id,t,r,c,done,changed,start) return start,done end
}
local function context()
    local c=imm.ImmGetContext(win)
    if c~=nil then imm.ImmReleaseContext(win,c) end
    return c
end
dofile("x4_auto_ime/ui/ime.lua")
assert(tick and context()==nil)
local function echo(...) return ... end
local enter,leave=Helper.setEditBoxScript({},1,2,3,4,echo,nil,echo)
local id, data=enter(44,"test")
assert(id==44 and data=="test" and context()~=nil)
print("IMM open",imm.ImmGetOpenStatus(context()))
enter(45)
leave(44)
assert(context()~=nil)
foreground=nil
leave(45)
assert(context()~=nil)
foreground=win
tick()
assert(context()==nil)
enter(42)
valid=false
tick()
assert(context()==nil)
Helper.autoImeInstalled=nil
dofile("x4_auto_ime/ui/ime.lua")
enter(42)
assert(context()~=nil)
leave(42)
assert(context()==nil)
user.DestroyWindow(win)
print("PASS: IMM detach/restore, callbacks, stale close, foreground, invalidation, reload")
