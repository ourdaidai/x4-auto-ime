#define WIN32_LEAN_AND_MEAN
#include <windows.h>
static HWND simulated;
#define GetForegroundWindow() simulated
#define GetKeyboardLayout(thread) ((HKL)(ULONG_PTR)0x0804)
#include "../native/ime.c"
#include <assert.h>
static HANDLE ready, stop, tasks[4];
static int count;
static DWORD WINAPI worker(void *arg) {
    update(arg != NULL);
    SetEvent(ready);
    WaitForSingleObject(stop,5000);
    return 0;
}
static void request(BOOL on) {
    HANDLE task = CreateThread(NULL, 0, worker, (void *)(ULONG_PTR)on, 0, NULL);
    assert(task);
    assert(WaitForSingleObject(ready, 2000) == WAIT_OBJECT_0);
    tasks[count++] = task;
}
static void pump(void) {
    MSG msg;
    ULONGLONG end = GetTickCount64() + 1500;
    do {
        while (PeekMessageW(&msg, NULL, 0, 0, PM_REMOVE)) DispatchMessageW(&msg);
        if (!pending) break;
        Sleep(1);
    } while (GetTickCount64() < end);
    SetEvent(stop);
    assert(WaitForMultipleObjects(count, tasks, TRUE, 2000) == WAIT_OBJECT_0);
    while(count) CloseHandle(tasks[--count]);
    ResetEvent(stop);
    assert(!pending);
}
int main(void) {
    HWND w = CreateWindowW(L"EDIT", L"", 0, 0, 0, 100, 30, NULL, NULL, NULL, NULL);
    assert(w);
    HIMC original = ImmGetContext(w);
    assert(original);
    ImmReleaseContext(w, original);
    assert(local_mode(w, FALSE, TRUE));
    assert(!ImmGetContext(w));
    assert(local_mode(w, FALSE, TRUE));
    local_mode(w, TRUE, TRUE);
    assert(ImmGetContext(w) == original);
    ImmReleaseContext(w, original);
    assert(!GetPropW(w, prop));
    assert(local_mode(w, FALSE, TRUE));
    assert(local_mode(w, FALSE, FALSE));
    assert(ImmGetContext(w) == original);
    ImmReleaseContext(w, original);
    ready = CreateEvent(NULL, FALSE, FALSE, NULL);
    stop = CreateEvent(NULL, TRUE, FALSE, NULL);
    simulated = w;
    request(FALSE);
    pump();
    assert(completed == 1 && !ImmGetContext(w));
    request(TRUE);
    pump();
    assert(ImmGetContext(w) == original);
    ImmReleaseContext(w, original);
    request(FALSE);
    request(TRUE);
    pump();
    assert(ImmGetContext(w) == original);
    ImmReleaseContext(w, original);
    request(FALSE);
    simulated = NULL;
    pump();
    assert(ImmGetContext(w) == original);
    ImmReleaseContext(w, original);
    puts("PASS: two real threads, stale request cancelled, foreground loss");
    CloseHandle(ready); CloseHandle(stop);
    DestroyWindow(w);
    puts("PASS: native HWND detach, edit restore, layout restore");
    return 0;
}
