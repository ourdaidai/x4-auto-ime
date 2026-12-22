#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <imm.h>
#include <stdio.h>
#include <wchar.h>

static HWND last;
static HKL layout;
static BOOL editing, debug;
static ULONGLONG retry;
static int failures;
static const WCHAR prop[] = L"X4.AutoIME.DetachedContext";

static void trace(const char *message) {
    if (!debug) return;
    WCHAR path[32768];
    DWORD n = GetEnvironmentVariableW(L"LOCALAPPDATA", path, 32740);
    if (!n || n >= 32740 || wcscat_s(path, 32768, L"\\x4-auto-ime.log")) return;
    HANDLE f = CreateFileW(path, GENERIC_WRITE, FILE_SHARE_READ, NULL, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
    if (f == INVALID_HANDLE_VALUE) return;
    char line[128];
    int len = sprintf_s(line, sizeof line, "%llu native %s\r\n", GetTickCount64(), message);
    LARGE_INTEGER size;
    DWORD written;
    if (len > 0 && GetFileSizeEx(f, &size) &&
        (size.QuadPart + len > 65536 ? SetEndOfFile(f) :
         SetFilePointer(f, 0, NULL, FILE_END) != INVALID_SET_FILE_POINTER))
        WriteFile(f, line, (DWORD)len, &written, NULL);
    CloseHandle(f);
}

static BOOL failed(const char *reason) {
    trace(reason);
    return FALSE;
}

static BOOL local_mode(HWND w, BOOL on, BOOL chinese) {
    if (GetWindowThreadProcessId(w, NULL) != GetCurrentThreadId())
        return failed("wrong window thread");
    HIMC saved = (HIMC)GetPropW(w, prop);
    if (saved && (on || !chinese)) ImmAssociateContext(w, saved);
    HIMC c = ImmGetContext(w);
    if (!c) {
        if (!on && chinese) return TRUE;
        return failed("ImmGetContext unavailable");
    }
    if (saved && (on || !chinese)) RemovePropW(w, prop);
    if (!chinese) { ImmReleaseContext(w, c); return TRUE; }
    if (!on) {
        ImmReleaseContext(w, c);
        if (!SetPropW(w, prop, (HANDLE)c)) return failed("SetPropW failed");
        ImmAssociateContext(w, NULL);
        HIMC check = ImmGetContext(w);
        if (!check) return TRUE;
        ImmReleaseContext(w, check);
        RemovePropW(w, prop);
        return failed("detach readback still associated");
    }
    BOOL ok = ImmGetOpenStatus(c) || ImmSetOpenStatus(c, TRUE);
    if (!ok) trace("ImmSetOpenStatus failed");
    DWORD mode, sentence;
    if (ImmGetConversionStatus(c, &mode, &sentence) && !(mode & IME_CMODE_NATIVE)) {
        if (!ImmSetConversionStatus(c, mode | IME_CMODE_NATIVE, sentence)) {
            trace("ImmSetConversionStatus failed");
            ok = FALSE;
        }
    }
    ImmReleaseContext(w, c);
    return ok;
}

// Schedule one WM_NULL on the game's own window thread without blocking Lua.
// A sequence number discards stale work after a new request or Alt+Tab.
static HHOOK pending;
static ULONG_PTR sequence;
static LONG completed;
static SRWLOCK guard = SRWLOCK_INIT;
static const WPARAM marker = 0x5834494D;
static void cancel_locked(void) {
    ++sequence;
    if (pending) UnhookWindowsHookEx(pending);
    pending = NULL;
}

static BOOL apply(HWND w, BOOL on, BOOL chinese) {
    if (GetForegroundWindow() != w) return failed("foreground changed");
    BOOL ok = local_mode(w, on, chinese);
    if (!chinese) trace(ok ? "context restored" : "restore failed");
    else trace(on ? (ok ? "editing OK" : "editing failed") : (ok ? "idle detached" : "idle failed"));
    return ok;
}

static LRESULT CALLBACK dispatch(int code, WPARAM wp, LPARAM lp) {
    if (code == HC_ACTION) {
        const CWPSTRUCT *msg = (const CWPSTRUCT *)lp;
        if (msg->message == WM_NULL && msg->wParam == marker) {
            AcquireSRWLockExclusive(&guard);
            ULONG_PTR ticket = (ULONG_PTR)msg->lParam;
            if (pending && ticket == sequence && msg->hwnd == last) {
                BOOL on = editing, chinese = LOWORD((ULONG_PTR)layout) == 0x0804;
                UnhookWindowsHookEx(pending);
                pending = NULL;
                ReleaseSRWLockExclusive(&guard);
                BOOL ok = apply(msg->hwnd, on, chinese);
                AcquireSRWLockExclusive(&guard);
                if (ticket == sequence) completed = ok ? 1 : -1;
            }
            ReleaseSRWLockExclusive(&guard);
        }
    }
    return CallNextHookEx(NULL, code, wp, lp);
}

static int update(BOOL on) {
    HWND w = GetForegroundWindow();
    DWORD pid = 0;
    DWORD thread = w ? GetWindowThreadProcessId(w, &pid) : 0;
    AcquireSRWLockExclusive(&guard);
    if (!thread || pid != GetCurrentProcessId()) {
        if (last) trace("background");
        cancel_locked();
        last = NULL;
        ReleaseSRWLockExclusive(&guard);
        return 0;
    }
    HKL lang = GetKeyboardLayout(thread);
    if (last == w && layout == lang && editing == on) {
        if (completed == 1 || GetTickCount64() < retry) {
            ReleaseSRWLockExclusive(&guard);
            return 0;
        }
        if (!completed) trace("window dispatch timeout");
        if (failures >= 3) {
            cancel_locked();
            completed = 1; // stop retrying until the target changes
            ReleaseSRWLockExclusive(&guard);
            return 0;
        }
    } else failures = 0;
    cancel_locked();
    last = w;
    layout = lang;
    editing = on;
    BOOL chinese = LOWORD((ULONG_PTR)lang) == 0x0804;
    if (!chinese && !GetPropW(w, prop)) {
        completed = 1;
        trace("layout skipped");
        ReleaseSRWLockExclusive(&guard);
        return 0;
    }
    failures++;
    retry = GetTickCount64() + 600;
    completed = 0;
    ULONG_PTR ticket = sequence;
    if (thread == GetCurrentThreadId()) {
        ReleaseSRWLockExclusive(&guard);
        trace(on ? "direct edit" : "direct idle");
        BOOL ok = apply(w, on, chinese);
        AcquireSRWLockExclusive(&guard);
        if (ticket == sequence) completed = ok ? 1 : -1;
    } else {
        // A callback can still be in flight when the Lua UI reloads.
        HMODULE module;
        if (GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_PIN,
                              (LPCWSTR)dispatch, &module))
            pending = SetWindowsHookExW(WH_CALLWNDPROC, dispatch, NULL, thread);
        if (!pending) {
            completed = -1;
            trace("window dispatch registration failed");
        } else {
            ReleaseSRWLockExclusive(&guard);
            trace(on ? "queued edit" : "queued idle");
            if (SendNotifyMessageW(w, WM_NULL, marker, (LPARAM)ticket)) return 0;
            AcquireSRWLockExclusive(&guard);
            if (ticket == sequence) {
                cancel_locked();
                completed = -1;
                trace("window dispatch send failed");
            }
        }
    }
    ReleaseSRWLockExclusive(&guard);
    return 0;
}

static int reset(BOOL enabled) {
    AcquireSRWLockExclusive(&guard);
    cancel_locked();
    last = NULL;
    debug = enabled;
    trace("loaded 1.03");
    ReleaseSRWLockExclusive(&guard);
    return 0;
}

// Lua C functions with zero results. No access to the Lua stack or user input.
#define ENTRY(name) __declspec(dllexport) int name(void *state)
ENTRY(autoime_debug) { return reset(TRUE); }
ENTRY(autoime_quiet) { return reset(FALSE); }
ENTRY(autoime_idle) { return update(FALSE); }
ENTRY(autoime_edit) { return update(TRUE); }
