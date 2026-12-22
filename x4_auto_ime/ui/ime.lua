-- X4 9.x menus environment. Never inspect the text arguments of callbacks.
local debugEnabled = false
-- Independent, bounded log. No game-wide debug flags or Lua io library needed.
local function makeLogger()
    local ffi = require("ffi")
    local k = ffi.C
    ffi.cdef[[
        unsigned long GetEnvironmentVariableW(const uint16_t*, uint16_t*, unsigned long);
        void *CreateFileW(const uint16_t*, unsigned long, unsigned long, void*, unsigned long, unsigned long, void*);
        int GetFileSizeEx(void*, int64_t*);
        int SetEndOfFile(void*);
        unsigned long SetFilePointer(void*, long, long*, unsigned long);
        int WriteFile(void*, const void*, unsigned long, unsigned long*, void*);
        int CloseHandle(void*);
        uint64_t GetTickCount64(void);
    ]]
    local function append(buffer, offset, ascii)
        local bytes = ffi.cast("const uint8_t*", ascii)
        for n = 0, #ascii-1 do buffer[offset+n] = bytes[n] end
    end
    local key = ffi.new("uint16_t[16]")
    append(key, 0, "LOCALAPPDATA")
    local path = ffi.new("uint16_t[32768]")
    local n = k.GetEnvironmentVariableW(key, path, 32740)
    if n == 0 or n >= 32740 then return nil end
    append(path, n, "\\x4-auto-ime.log")
    local size, written = ffi.new("int64_t[1]"), ffi.new("unsigned long[1]")
    local invalid = ffi.cast("void*", -1)
    return function(message)
        local line = tostring(tonumber(k.GetTickCount64())) .. " " .. message .. "\r\n"
        -- GENERIC_WRITE, FILE_SHARE_READ, OPEN_ALWAYS. Initial pointer is zero.
        local file = k.CreateFileW(path, 0x40000000, 1, nil, 4, 0x80, nil)
        if file == invalid then return false end
        local ok = k.GetFileSizeEx(file, size) ~= 0
        if ok and size[0] + #line > 65536 then
            ok = k.SetEndOfFile(file) ~= 0
        elseif ok then
            ok = k.SetFilePointer(file, 0, nil, 2) ~= 0xffffffff
        end
        if ok then ok = k.WriteFile(file, line, #line, written, nil) ~= 0 and written[0] == #line end
        k.CloseHandle(file)
        return ok
    end
end
local writer
if debugEnabled then
    local ok, sink = pcall(makeLogger)
    if ok then writer = sink end
end
local previous
local function log(message)
    if not writer or previous == message then return end
    previous = message
    local ok, saved = pcall(writer, message)
    if not ok or not saved then writer = nil end
end

local stage = "helper"
local function ffiBackend()
    stage = "declarations"
    local ffi = require("ffi")
    ffi.cdef[[
        void *GetForegroundWindow(void);
        void *FindWindowExA(void *, void *, const char *, const char *);
        unsigned long GetWindowThreadProcessId(void *, unsigned long *);
        unsigned long GetCurrentProcessId(void);
        unsigned long GetCurrentThreadId(void);
        void *GetKeyboardLayout(unsigned long);
        void *GetPropA(void *, const char *);
        int SetPropA(void *, const char *, void *);
        void *RemovePropA(void *, const char *);
        void *ImmGetContext(void *);
        int ImmReleaseContext(void *, void *);
        void *ImmAssociateContext(void *, void *);
        int ImmGetOpenStatus(void *);
        int ImmSetOpenStatus(void *, int);
        int ImmGetConversionStatus(void *, unsigned long *, unsigned long *);
        int ImmSetConversionStatus(void *, unsigned long, unsigned long);
        void *ImmGetDefaultIMEWnd(void *);
        intptr_t SendMessageTimeoutW(void *, unsigned int, uintptr_t, intptr_t,
                                     unsigned int, unsigned int, uintptr_t *);
        const char *GetEditBoxDescription(int);
    ]]
    stage = "Windows API"
    local function library(name)
        if ffi.load then
            local ok, lib = pcall(ffi.load, name)
            if ok then return lib end
        end
    end
    local u, i, k = library("user32") or ffi.C, library("imm32"), library("kernel32") or ffi.C
    log(i and "imm32 loaded" or "using built-in Windows bindings")
    local pid = ffi.new("unsigned long[1]")
    local process = k.GetCurrentProcessId()
    local prop = "X4.AutoIME.DetachedContext"
    local function localMode(w, editing)
        -- A window property survives a UI reload. The window owns its default HIMC.
        local saved = u.GetPropA(w, prop)
        if saved ~= nil then
            if not editing then return true end
            i.ImmAssociateContext(w, saved)
        end
        local c = i.ImmGetContext(w)
        if c == nil then return not editing end
        if saved ~= nil then u.RemovePropA(w, prop) end
        if not editing then
            i.ImmReleaseContext(w, c)
            if u.SetPropA(w, prop, c) == 0 then return false end
            if i.ImmAssociateContext(w, nil) == nil then
                u.RemovePropA(w, prop)
                return false
            end
            return true
        end
        if i.ImmGetOpenStatus(c) == 0 then i.ImmSetOpenStatus(c, 1) end
        local flags, sentence = ffi.new("unsigned long[1]"), ffi.new("unsigned long[1]")
        local ok = i.ImmGetOpenStatus(c) ~= 0
        if i.ImmGetConversionStatus(c, flags, sentence) ~= 0 and flags[0] % 2 == 0 then
            ok = i.ImmSetConversionStatus(c, flags[0] + 1, sentence[0]) ~= 0 and ok
        end
        i.ImmReleaseContext(w, c)
        return ok
    end

    -- Only send bounded WM_IME_CONTROL requests to this process's IME window.
    local function findIME(w, thread)
        if i then return i.ImmGetDefaultIMEWnd(w) end
        -- X4 can own several IME windows. Only the foreground thread matches.
        local candidate
        for n = 1, 256 do
            candidate = u.FindWindowExA(nil, candidate, "IME", nil)
            if candidate == nil then return nil end
            if u.GetWindowThreadProcessId(candidate, pid) == thread and pid[0] == process then
                return candidate
            end
        end
    end
    local function remoteMode(w, editing, thread)
        local ime = findIME(w, thread)
        if ime == nil or u.GetWindowThreadProcessId(ime, pid) ~= thread or pid[0] ~= process then return false end
        local result = ffi.new("uintptr_t[1]")
        local function control(command, value)
            if u.GetForegroundWindow() ~= w then return nil end
            if u.SendMessageTimeoutW(ime, 0x283, command, value or 0, 2, 40, result) == 0 then return nil end
            return tonumber(result[0])
        end
        local target = editing and 1 or 0
        if control(5) ~= target then
            if control(6, target) == nil or control(5) ~= target then return false end
        end
        if editing then
            local mode = control(1)
            if not mode then return false end
            if mode % 2 == 0 then
                return control(2, mode + 1) ~= nil and control(1) == mode + 1
            end
        end
        return true
    end

    local lastWindow, lastLayout, lastMode
    local function apply(editing)
        local w = u.GetForegroundWindow()
        local thread = w ~= nil and u.GetWindowThreadProcessId(w, pid) or 0
        if thread == 0 or pid[0] ~= process then
            if lastWindow then log("background") end
            lastWindow = nil
            return
        end
        local layout = u.GetKeyboardLayout(thread)
        if lastWindow == w and lastLayout == layout and lastMode == editing then return end
        lastWindow, lastLayout, lastMode = w, layout, editing
        local chinese = tonumber(ffi.cast("uintptr_t", layout)) % 65536 == 0x804
        local same = i and thread == k.GetCurrentThreadId()
        if not chinese then log("layout skipped") end
        local ok
        if same and not chinese then
            local saved = u.GetPropA(w, prop)
            if saved ~= nil then
                i.ImmAssociateContext(w, saved)
                u.RemovePropA(w, prop)
            end
            return
        elseif not chinese then return
        elseif same then ok = localMode(w, editing)
        else ok = remoteMode(w, editing, thread) end
        log((editing and "editing" or "idle") .. (same and " IMM" or " message") .. (ok and " OK" or " failed"))
    end

    return apply
end

-- Use X4's Lua module loader when the menu environment lacks Windows FFI.
local function nativeBackend()
    stage = "native module"
    local path = "./extensions/x4_auto_ime/ui/autoime64.dll"
    local init, why = package.loadlib(path, debugEnabled and "autoime_debug" or "autoime_quiet")
    if not init then return nil, why end
    local enter = package.loadlib(path, "autoime_edit")
    local leave = package.loadlib(path, "autoime_idle")
    if not enter or not leave then return nil, "missing native entry" end
    init()
    return function(editing)
        if editing then enter() else leave() end
    end
end

local function install()
    if Helper.autoImeInstalled then return end
    local apply
    local reason = "module loader unavailable"
    if package and package.loadlib and GetUISafeModeOption and not GetUISafeModeOption() then
        local ok, result, why = pcall(nativeBackend)
        if ok then apply, reason = result, why else reason = result end
    end
    if not apply then
        local ok, result = pcall(ffiBackend)
        if not ok then
            DebugError("[AutoIME] " .. stage .. ": " .. tostring(result) .. " / native: " .. tostring(reason))
            return
        end
        apply = result
    end
    stage = "menu callbacks"
    local function pageDescription() return ReadText(1001, 7739) end
    local hasPage, page = pcall(pageDescription)
    local function isText(widget)
        if not hasPage then return true end
        local ffi = require("ffi")
        ffi.cdef[[const char *GetEditBoxDescription(int);]]
        local description = ffi.C.GetEditBoxDescription(widget)
        return description == nil or ffi.string(description) ~= page
    end
    local function sync(editing)
        if not pcall(apply, editing) then log("switch error") end
    end
    local original = Helper.setEditBoxScript
    if not original then DebugError("[AutoIME] missing setEditBoxScript") return end
    local active
    Helper.setEditBoxScript = function(menu, id, tbl, row, col, done, changed, start, cursor, ...)
        local onStart, onDone = start or menu.editBoxActivated, done or menu.editboxUpdateText
        local function enter(widget, ...)
            local known, text = pcall(isText, widget)
            active = (not known or text) and widget or nil
            log(active and "focus gained" or "page field skipped")
            sync(active ~= nil)
            return onStart(widget, ...)
        end
        local function leave(widget, ...)
            if active == widget then
                active = nil
                log("focus lost")
                sync(false)
            end
            return onDone(widget, ...)
        end
        return original(menu, id, tbl, row, col, leave, changed, enter, cursor, ...)
    end
    Helper.autoImeInstalled = true
    -- Destruction of an invalid widget may skip onEditBoxDeactivated.
    local function tick()
        if active and not IsValidWidgetElement(active) then active = nil log("widget removed") end
        sync(active ~= nil)
        Helper.addDelayedOneTimeCallbackOnUpdate(tick, false, getElapsedTime() + 0.35)
    end
    stage = "timer"
    tick()
    log("installed")
end

log("UI started")
local installed, failure = pcall(install)
if not installed then
    log("initialization failed: " .. stage)
    DebugError("[AutoIME] " .. stage .. ": " .. tostring(failure))
end
