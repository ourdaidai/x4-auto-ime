# X4 Auto IME

简体中文 · [English](README.en.md)

在《X4：基石》中使用微软拼音时，驾驶和操作地图可以直接按快捷键，点击搜索框或开始重命名时自动恢复中文输入。无需按 Shift 或 Win+Space，也无需启动后台程序。

**版本 1.03** · 作者 Daidai · [MIT 许可证](LICENSE)

## 给 Egosoft 的建议

我们希望 Egosoft 将输入法焦点管理直接加入《X4：基石》本体。玩家应该能一直选用自己习惯的输入法，按 M 打开地图时直接操作，点进搜索框后就能打字选词。回车选词时应保留编辑焦点，确认或取消编辑后再恢复游戏快捷键。切出游戏也不应影响其他应用。

如果游戏能在文本框开始和结束编辑时通知操作系统，使用拼音等输入法的玩家就无需为了这项基本操作安装额外的 DLL 或关闭 Protected UI。

## CAT/DAT 打包实测

**v1.03 需要将 `ui/autoime64.dll` 作为独立文件安装。** 我们用 XRCatTool 1.11 将 `ui.xml`、`ui/ime.lua` 和 DLL 打入 `ext_01.cat` / `ext_01.dat`，核对解包后的文件与原件一致，再移除散装文件并重新启动 X4 9.00。

游戏执行了归档中的 Lua 脚本，但 `package.loadlib` 未能加载归档中的 DLL。即使关闭了 Protected UI，游戏仍限制 LuaJIT FFI 备用路径调用 `GetCurrentProcessId`。主菜单按键依然会弹出拼音候选框。独立加载测试中，将同一 DLL 放回磁盘上的预期路径后，四个入口均可加载。

这个结果针对本扩展当前的加载方式。测试在本地完成，没有上传至 Steam 创意工坊。

## 安装

1. 完全退出游戏。将安装包解压到 X4 安装目录下的 `extensions` 文件夹。保留 `x4_auto_ime` 目录名，确认以下文件存在。

   ```text
   extensions/x4_auto_ime/
   ├── content.xml
   ├── ui.xml
   └── ui/
       ├── ime.lua
       └── autoime64.dll
   ```

2. 在 Windows 中选用中文（简体）微软拼音。启动游戏，在扩展列表中确认 **X4 Auto IME** 已启用。
3. 实测使用的原生模块需要关闭 Protected UI。关闭保护会影响所有 UI 扩展，请先确认已安装的扩展均可信。修改设置后完全退出并重启游戏。Mod 不会自行修改保护设置。

从 GitHub 下载的源码不含 DLL，请先按文末说明构建。启用扩展可能使存档带上 Modified 标记。

## 已验证的行为

在 Windows 11、微软拼音和 X4 9.00 下完成了以下游戏内测试。

| 场景 | 结果 |
| --- | --- |
| 主菜单、WASD 驾驶、打开和操作地图 | 不弹出拼音候选框 |
| 点击地图搜索框、重命名舰船或空间站 | 自动启用中文，可以正常选词 |
| 回车确认、Esc 取消、点击输入框外部 | 恢复快捷键操作 |
| Alt+Tab 切换应用、退出游戏 | 其他应用的输入法使用正常 |

扩展只处理语言标识为 `0x0804` 的布局，不会把英文键盘切换成微软拼音。其他简体中文输入法尚未验证。页码框会被排除，其他自定义数字框或绕过公共 UI 回调的控件可能无法正确识别。

## 日志和排查

日志默认关闭。排查时将 `ui/ime.lua` 顶部的 `debugEnabled` 改为 `true` 并重启游戏。无需修改 Steam 启动参数。在资源管理器地址栏输入 `%LOCALAPPDATA%\x4-auto-ime.log` 查看日志。测试结束后改回 `false` 并重启。

日志最多 64 KiB，超过上限前会清空重写。记录时间、状态变化和接口结果，不记录按键、输入内容或其他应用名称。

| 日志内容 | 含义 |
| --- | --- |
| `native loaded` | 原生模块已加载 |
| `direct` / `queued` | 直接处理或交给游戏窗口线程处理 |
| `idle detached` | 游戏窗口已解除输入法上下文关联 |
| `editing OK` | 编辑时的输入法控制调用成功 |
| `layout skipped` | 当前布局不匹配，请确认已选用微软拼音 |
| `failed` / `timeout` | 操作失败或超时，请查看相邻记录 |

没有新日志时，先检查安装路径、DLL、扩展启用状态和 Protected UI。正常退出游戏后，可在文档目录 `Egosoft/X4` 对应用户文件夹的 `uidata.xml` 中搜索 `[AutoIME]` 或 `x4_auto_ime`，注意区分历史错误。反馈问题时只需提供相关行、游戏版本和复现步骤。

## 工作原理

[Lua 脚本](x4_auto_ime/ui/ime.lua) 包装 `Helper.setEditBoxScript` 的激活和失活回调，根据真实编辑焦点切换输入法。它不拦截键盘，也不根据回车键判断选词是否结束。约每 350 毫秒检查前台窗口和控件有效性，处理切窗或控件销毁。切回游戏时可能有短暂延迟。

[原生模块](native/ime.c) 只操作当前进程的前台窗口。它通过 `ImmAssociateContext` 解除或恢复输入法上下文关联。跨线程时使用一次性 `WH_CALLWNDPROC` 回调和带序号的 `WM_NULL` 消息，在游戏窗口线程执行并丢弃过期请求。原生模块加载失败时，脚本会尝试 LuaJIT FFI 备用路径。该路径在上述 X4 9.00 测试中无法完成初始化。

## 构建与测试

安装 Visual Studio Build Tools，包含 MSVC x64 和 Windows SDK。在仓库根目录使用 PowerShell 运行以下命令，编译 DLL、测试隐藏窗口并生成 `dist/x4-auto-ime.zip`。

```powershell
./build.ps1
```

安装 64 位 Python 3 后，可指定 X4 安装目录，追加 Lua 回调、日志和打包后 DLL 加载测试。

```powershell
$gameDir = Read-Host '请输入 X4 安装目录'
./build.ps1 -GameDir $gameDir
```

测试使用游戏自带的 `lua51_64.dll`，不会启动游戏。若自行解包了游戏 UI，可将 `addon.xsd` 放在 `.local/ui/core/`，构建时会额外校验 UI 清单。仓库不包含游戏源码或资源。

## 更新与卸载

请完全退出游戏后再替换或删除 `extensions/x4_auto_ime`。跨线程使用过的 DLL 会保留到进程退出。如曾为此扩展更改 Protected UI，可在卸载后恢复原设置。
