$ErrorActionPreference = 'Stop'
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$vs = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (!$vs) { throw 'MSVC x64 Build Tools required' }
& "$vs\Common7\Tools\Launch-VsDevShell.ps1" -Arch amd64 -HostArch amd64 -SkipAutomaticLocation
New-Item -Type Directory -Force .local | Out-Null
cl.exe /nologo /LD /O2 /MT /W3 /Fo.local/ime.obj native/ime.c /link /OUT:x4_auto_ime/ui/autoime64.dll /IMPLIB:.local/ime.lib user32.lib imm32.lib
if ($LASTEXITCODE) { throw 'Native build failed' }
cl.exe /nologo /MT /Fo.local/test.obj tests/native.c /link /OUT:.local/test.exe user32.lib imm32.lib
if ($LASTEXITCODE) { throw 'Native test build failed' }
& ./.local/test.exe
if ($LASTEXITCODE) { throw 'Native test failed' }
