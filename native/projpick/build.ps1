# Builds bin\project-picker.exe. Requires Zig on PATH (winget install zig.zig).
$ErrorActionPreference = 'Stop'
Push-Location $PSScriptRoot
try {
    [void][IO.Directory]::CreateDirectory("$PSScriptRoot\..\..\bin")
    zig test src/fuzzy.zig --cache-dir .zig-cache
    if ($LASTEXITCODE) { throw "project-picker tests failed (exit $LASTEXITCODE)" }
    zig build-exe src/main.zig src/project-picker.rc -target x86_64-windows-gnu -O ReleaseFast --subsystem windows -fstrip --name project-picker "-femit-bin=..\..\bin\project-picker.exe" --cache-dir .zig-cache
    if ($LASTEXITCODE) { throw "project-picker build failed (exit $LASTEXITCODE)" }
    Remove-Item ..\..\bin\project-picker.pdb, ..\..\bin\project-picker.lib -ErrorAction SilentlyContinue
    Get-Item ..\..\bin\project-picker.exe
} finally { Pop-Location }
