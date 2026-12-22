# X4 Auto IME

[简体中文](README.md) · English

Keep Microsoft Pinyin selected while playing **X4: Foundations**. Fly with WASD and open the map with M without bringing up a candidate window. Click the search field or rename a ship to type in Chinese. No manual Shift or Win+Space switching is needed.

**Version 1.03** · Daidai · [MIT license](LICENSE)

## A request to Egosoft

**We hope Egosoft will add native input method editor (IME) support to the base game.**

For a player using Pinyin, the difference between opening the map and clicking its search field matters. Opening the map should leave shortcuts available. Clicking the search field should let the player start composing text immediately. Pressing Enter to choose a candidate should keep the field open. Once the player confirms or cancels the edit, clicks away, or closes the menu, shortcuts should work again.

The game knows when text editing begins and ends. If X4 used those events to manage the IME for its own window, players could keep their preferred input method selected without installing a native DLL or disabling Protected UI. Switching away from X4 should leave other applications' input settings alone.

## What happened when we tried CAT/DAT packaging

**The archive-only build failed in X4 9.00. For v1.03, keep `ui/autoime64.dll` as a separate file on disk.**

We used XRCatTool 1.11 to pack `ui.xml`, `ui/ime.lua`, and `ui/autoime64.dll` into `ext_01.cat` and `ext_01.dat`. We extracted the files to verify that they matched the originals byte for byte. We then removed the loose copies from the game installation and restarted X4 with Protected UI disabled.

| Test | Result |
| --- | --- |
| In-game UI loading | X4 ran the Lua script from the catalog. |
| Native module | `package.loadlib` failed to load the archived DLL. The native error text was unreadable. |
| LuaJIT FFI fallback | X4 reported `Access to FFI function 'GetCurrentProcessId' is restricted!` |
| Main menu | Pressing letter keys still opened the Pinyin candidate window. |

In a separate test with X4's LuaJIT runtime, all four DLL entry points failed to load with only the catalog present. All four loaded when we placed the same DLL at the expected filesystem path.

These results apply to this mod's current loader. We tested locally and did not upload the build to Steam Workshop.

## Installation

1. Exit X4 completely. If you downloaded the GitHub source archive, [build the DLL first](#build-and-test).
2. Extract the mod package into the game's `extensions` directory. Keep the directory name and file layout exactly as shown.

   ```text
   extensions/x4_auto_ime/
   ├── content.xml
   ├── ui.xml
   └── ui/
       ├── ime.lua
       └── autoime64.dll
   ```

3. Select Microsoft Pinyin (Simplified Chinese) in Windows. Check that **X4 Auto IME** is enabled in the game's Extensions menu.
4. The tested native module requires **Protected UI Mode** to be off. This affects all UI extensions, so review your installed mods before changing it. Restart X4 after changing the setting. The mod does not change it for you.

Using this extension may mark saves as Modified. No separate background application is required.

## In-game results

The following checks passed on Windows 11 with Microsoft Pinyin and X4 9.00 using the loose-file installation.

| Action | Observed behavior |
| --- | --- |
| Use the main menu, fly with WASD, or operate the map | No Pinyin candidate window appeared. |
| Search the map or rename a ship or station | Chinese composition and candidate selection worked. |
| Confirm an edit, press Esc, or click outside the field | Game shortcuts worked again. |
| Alt+Tab or exit X4 | Input in other applications continued to work normally. |

The mod handles layouts with language ID `0x0804`. It leaves an English keyboard layout selected if you are using one. Other Simplified Chinese IMEs remain untested. Page number fields are excluded. Other numeric fields and custom UI controls may behave differently.

## Troubleshooting

Set `debugEnabled` to `true` near the top of `ui/ime.lua` and restart X4. Open `%LOCALAPPDATA%\x4-auto-ime.log` in File Explorer. No Steam launch options are needed. Set the flag back to `false` and restart after testing.

The log is capped at 64 KiB. It records timing, state changes, and API results. It does not record keystrokes, typed text, or other application names.

| Log entry | Meaning |
| --- | --- |
| `native loaded` | The DLL loaded. |
| `direct` / `queued` | The request ran directly or was queued for the game window's thread. |
| `idle detached` | The game window has no associated input context. |
| `editing OK` | The IME calls succeeded when editing began. |
| `layout skipped` | Check that Microsoft Pinyin is selected. |
| `failed` / `timeout` | Check adjacent entries for the failed operation. |

If the log is missing, check the installation path, DLL, extension status, and Protected UI setting. After exiting X4 normally, search the profile's `uidata.xml` under `Documents/Egosoft/X4` for `[AutoIME]` or `x4_auto_ime`. Check timestamps because older errors may still appear. Share only relevant lines when reporting a problem.

## How it works

The [Lua script](x4_auto_ime/ui/ime.lua) wraps the activation and deactivation callbacks registered by `Helper.setEditBoxScript`. It follows editing focus without intercepting keystrokes. A check about every 350 ms handles window changes and destroyed controls, so returning to X4 can involve a short delay.

The [native module](native/ime.c) uses `ImmAssociateContext` to detach or restore the input context for the game's foreground window. When the window belongs to another thread in the same process, a one-time `WH_CALLWNDPROC` callback handles a numbered `WM_NULL` message on that thread. Stale requests are discarded.

## Build and test

Install Visual Studio Build Tools with MSVC x64 and the Windows SDK. From the repository root, run the following in PowerShell to compile the DLL, test with a hidden window, and create `dist/x4-auto-ime.zip`.

```powershell
./build.ps1
```

With 64-bit Python 3 installed, specify the X4 directory to run additional Lua callback, logging, and packaged DLL tests.

```powershell
$gameDir = Read-Host 'X4 installation directory'
./build.ps1 -GameDir $gameDir
```

The tests use the game's `lua51_64.dll` without starting X4. If you have extracted `addon.xsd` into `.local/ui/core/`, the build also validates the UI manifest against that schema. The repository contains no original game assets or source files.

## Updating or uninstalling

Exit X4 completely before replacing or removing `extensions/x4_auto_ime`. The DLL can stay loaded until the process exits. If you changed Protected UI Mode for this extension, you can restore your previous setting after uninstalling.
