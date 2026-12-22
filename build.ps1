param([string]$GameDir)
$ErrorActionPreference = 'Stop'
Push-Location $PSScriptRoot
try {
    $mod = 'x4_auto_ime'
    & ./native/build.ps1
    $files = 'content.xml','ui.xml','ui/ime.lua','ui/autoime64.dll'
    [xml]$content = Get-Content "$mod/content.xml" -Raw
    [xml]$ui = Get-Content "$mod/ui.xml" -Raw
    $entry = $ui.addon.environment.file.name
    if ($entry -cnotmatch '^.+/.+\.lua$' -or $entry -cnotin $files -or
        !(Test-Path -LiteralPath "$mod/$entry" -PathType Leaf)) {
        throw "X4 requires a packaged Lua file in a subdirectory: $entry"
    }
    $schema = Join-Path $PSScriptRoot '.local/ui/core/addon.xsd'
    if (Test-Path -LiteralPath $schema) {
        $null = $ui.Schemas.Add($null, $schema)
        $ui.Validate($null)
    }
    if ($GameDir) {
        python tests/logging_test.py $GameDir
        if ($LASTEXITCODE) { throw "Log test failed" }
        python tests/run.py $GameDir tests/messages.lua
        if ($LASTEXITCODE) { throw "Message test failed" }
        python tests/run.py $GameDir tests/window.lua
        if ($LASTEXITCODE) { throw 'Window test failed' }
    }
    New-Item -ItemType Directory -Force dist | Out-Null
    $zip = Join-Path $PWD 'dist/x4-auto-ime.zip'
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    if (Test-Path -LiteralPath $zip) { Remove-Item -LiteralPath $zip }
    $archive = [IO.Compression.ZipFile]::Open($zip, 'Create') # fresh output
    try {
        foreach ($file in $files) {
            [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, "$PWD/$mod/$file", "$mod/$file") | Out-Null
        }
    } finally { $archive.Dispose() }
    if ($GameDir) {
        python tests/module.py $GameDir
        if ($LASTEXITCODE) { throw "Module test failed" }
    }
    Get-FileHash $zip
} finally { Pop-Location }

