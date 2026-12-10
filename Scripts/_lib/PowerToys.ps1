# PowerToys Keyboard Manager checks for the project picker.
#
# The picker has no global hotkey of its own (endpoint protection reads one as
# keylogging), and setup does not write other programs' settings either. You
# add the shortcut yourself in PowerToys Keyboard Manager: a "Start App"
# remap that runs bin\project-picker.exe with "If running: Show Window".
#
# Everything here only reads PowerToys' files, to tell whether that shortcut
# is in place:
#   %LOCALAPPDATA%\Microsoft\PowerToys\settings.json
#   %LOCALAPPDATA%\Microsoft\PowerToys\Keyboard Manager\<activeConfiguration>.json

$PowerToysData = [IO.Path]::Combine($env:LOCALAPPDATA, 'Microsoft', 'PowerToys')
$KbmDir = [IO.Path]::Combine($PowerToysData, 'Keyboard Manager')
$PickerKeysText = 'Ctrl+Alt+P'

function Find-PowerToys {
    # Per-user install first, then the machine-wide one.
    foreach ($base in $env:LOCALAPPDATA, $env:ProgramFiles) {
        if (-not $base) { continue }
        $exe = [IO.Path]::Combine($base, 'PowerToys', 'PowerToys.exe')
        if ([IO.File]::Exists($exe)) { return $exe }
    }
    return $null
}

function Read-PowerToysJson([string]$Path) {
    try {
        if (-not [IO.File]::Exists($Path)) { return $null }
        return [IO.File]::ReadAllText($Path) | ConvertFrom-Json -AsHashtable
    } catch { return $null }
}

function Get-PickerShortcut {
    <#
    Looks for a Keyboard Manager "Start App" remap that runs the picker.
    Returns 'set' when one runs $Exe, 'old' when one runs an older picker
    exe in the same folder (such as bin\projpick.exe), or 'missing'.
    #>
    param([Parameter(Mandatory)][string]$Exe, [string[]]$OldNames = @())
    $name = 'default'
    $kbmSettings = Read-PowerToysJson ([IO.Path]::Combine($KbmDir, 'settings.json'))
    if ($kbmSettings -and $kbmSettings.properties.activeConfiguration.value) { $name = $kbmSettings.properties.activeConfiguration.value }
    $cfg = Read-PowerToysJson ([IO.Path]::Combine($KbmDir, "$name.json"))
    if (-not $cfg -or -not $cfg.remapShortcuts) { return 'missing' }

    $dir = [IO.Path]::GetDirectoryName($Exe)
    $old = @($OldNames | ForEach-Object { [IO.Path]::Combine($dir, $_) })
    $result = 'missing'
    foreach ($e in @($cfg.remapShortcuts.global)) {
        if (-not $e -or -not $e.runProgramFilePath) { continue }
        $path = [Environment]::ExpandEnvironmentVariables($e.runProgramFilePath)
        if ([string]::Equals($path, $Exe, [StringComparison]::OrdinalIgnoreCase)) { return 'set' }
        foreach ($o in $old) {
            if ([string]::Equals($path, $o, [StringComparison]::OrdinalIgnoreCase)) { $result = 'old' }
        }
    }
    return $result
}

function Test-KeyboardManagerEnabled {
    $data = Read-PowerToysJson ([IO.Path]::Combine($PowerToysData, 'settings.json'))
    return [bool]($data -and $data.enabled -and $data.enabled['Keyboard Manager'] -eq $true)
}

function Test-PowerToysStartsAtLogon {
    $data = Read-PowerToysJson ([IO.Path]::Combine($PowerToysData, 'settings.json'))
    return [bool]($data -and $data.startup -eq $true)
}
