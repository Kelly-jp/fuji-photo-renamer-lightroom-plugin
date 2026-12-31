# Build the CI interpreter only. No interpreter or native module goes into the ZIP.
param([Parameter(Mandatory = $true)][string] $Archive)
$ErrorActionPreference = 'Stop'
$env:PYTHONUTF8 = '1'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root
$zip = (Resolve-Path -LiteralPath $Archive).Path
$vswhere = Join-Path ([Environment]::GetFolderPath('ProgramFilesX86')) 'Microsoft Visual Studio\Installer\vswhere.exe'
$vs = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (-not $vs) { throw 'Visual Studio C++ tools not found' }
& "$vs\Common7\Tools\Launch-VsDevShell.ps1" -Arch amd64 -HostArch amd64 -SkipAutomaticLocation

python scripts/cache-release-sources.py
if ($LASTEXITCODE -ne 0) { throw 'Lua download or verification failed' }
python scripts/archive.py extract .cache/downloads/lua-5.1.5.tar.gz build/test-lua
if ($LASTEXITCODE -ne 0) { throw 'Lua extraction failed' }
Push-Location build/test-lua/lua-5.1.5/src
try {
    # Stock Lua 5.1 passes UTF-8 paths to the CRT. Set the test process's code page explicitly.
    @'
<assembly manifestVersion="1.0" xmlns="urn:schemas-microsoft-com:asm.v1">
  <application xmlns="urn:schemas-microsoft-com:asm.v3">
    <windowsSettings>
      <activeCodePage xmlns="http://schemas.microsoft.com/SMI/2019/WindowsSettings">UTF-8</activeCodePage>
    </windowsSettings>
  </application>
</assembly>
'@ | Set-Content -LiteralPath utf8.manifest -Encoding ascii
    $common = @(Get-ChildItem -File -Filter '*.c' | Where-Object { $_.Name -notin 'lua.c', 'luac.c', 'print.c' } | ForEach-Object { $_.Name })
    & cl.exe /nologo /O2 /MT /D_CRT_SECURE_NO_WARNINGS /Felua.exe lua.c @common /link /MACHINE:X64 /MANIFEST:EMBED /MANIFESTINPUT:utf8.manifest
    if ($LASTEXITCODE -ne 0) { throw 'Lua compilation failed' }
    & cl.exe /nologo /O2 /MT /D_CRT_SECURE_NO_WARNINGS /Feluac.exe luac.c print.c @common /link /MACHINE:X64 /MANIFEST:EMBED /MANIFESTINPUT:utf8.manifest
    if ($LASTEXITCODE -ne 0) { throw 'luac compilation failed' }
    $lua = (Resolve-Path lua.exe).Path
    $luac = (Resolve-Path luac.exe).Path
} finally {
    Pop-Location
}
python tests/performance_fixtures_test.py
if ($LASTEXITCODE -ne 0) { throw 'Performance fixture tests failed' }
foreach ($suite in 'core', 'sdk') {
    python scripts/run-tests.py --suite $suite --lua $lua --luac $luac
    if ($LASTEXITCODE -ne 0) { throw "Lua test failure: $suite" }
}
python scripts/verify-windows-release.py $zip $lua
if ($LASTEXITCODE -ne 0) { throw 'Windows ZIP smoke failed' }
