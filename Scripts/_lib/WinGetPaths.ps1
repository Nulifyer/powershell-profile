# Makes winget "portable" packages usable when winget can't link them.
#
# winget extracts portable packages (fzf, rg, bat, eza, ...) under
# WinGet\Packages\<id>\ and normally exposes each command as a symbolic link in
# WinGet\Links. Where policy blocks link files, that step fails and the
# command is not on PATH. These helpers find the real folders instead:
#
#   Get-WinGetToolDirs    folders inside winget packages that contain .exe files
#   Merge-WinGetToolDirs  insert them into a PATH list where WinGet\Links sits,
#                         so a broken or blocked link never shadows the real exe
#   Test-WinGetLinksBroken  portable packages exist but WinGet\Links has no links
#
# For programs outside PowerShell (cmd, VS Code, git hooks), "Tools on user
# PATH" makes the commands available without one PATH entry per package:
#
#   Get-WinGetLinkPlan    which exes can be hard-linked into WinGet\Links and
#                         which folders must stay on PATH (exes with DLLs,
#                         scripts or a lib folder beside them)
#   Sync-WinGetLinks      create and refresh those hard links (unlike symbolic
#                         links, they need no admin rights or Developer Mode)
#   Sync-WinGetUserPath   keep only the folders that still need it on the user
#                         PATH, and drop the per-package entries winget adds
#                         itself when it can't link
#
# The user PATH must stay short: past about 2,048 characters Explorer drops
# all user environment variables when it reloads them, so every program it
# starts afterwards gets only the system PATH.

function Get-WinGetRoots {
    $roots = @(
        @{ Packages = [IO.Path]::Combine($env:LOCALAPPDATA, 'Microsoft', 'WinGet', 'Packages'); Links = [IO.Path]::Combine($env:LOCALAPPDATA, 'Microsoft', 'WinGet', 'Links') }
        @{ Packages = [IO.Path]::Combine($env:ProgramFiles, 'WinGet', 'Packages'); Links = [IO.Path]::Combine($env:ProgramFiles, 'WinGet', 'Links') }
    )
    if (${env:ProgramFiles(x86)}) {
        $roots += @{ Packages = [IO.Path]::Combine(${env:ProgramFiles(x86)}, 'WinGet', 'Packages'); Links = [IO.Path]::Combine(${env:ProgramFiles(x86)}, 'WinGet', 'Links') }
    }
    return $roots
}

function Get-WinGetToolDirs {
    <# Folders (package root and up to two levels below) that contain .exe files, one list for all packages. #>
    $dirs = [System.Collections.Generic.List[string]]::new()
    foreach ($root in Get-WinGetRoots) {
        if (-not [IO.Directory]::Exists($root.Packages)) { continue }
        foreach ($pkg in ([IO.Directory]::GetDirectories($root.Packages) | Sort-Object)) {
            $queue = [System.Collections.Generic.Queue[object]]::new()
            $queue.Enqueue(@($pkg, 0))
            while ($queue.Count -gt 0) {
                $dir, $depth = $queue.Dequeue()
                try {
                    if ([IO.Directory]::EnumerateFiles($dir, '*.exe').GetEnumerator().MoveNext()) { $dirs.Add($dir) }
                    if ($depth -lt 2) {
                        foreach ($sub in [IO.Directory]::GetDirectories($dir)) {
                            # (parentheses: a bare `$sub, $depth + 1` parses as ($sub, $depth) + 1)
                            if (([IO.File]::GetAttributes($sub) -band [IO.FileAttributes]::ReparsePoint) -eq 0) { $queue.Enqueue(@($sub, ($depth + 1))) }
                        }
                    }
                } catch {}
            }
        }
    }
    return , $dirs
}

function Merge-WinGetToolDirs {
    <#
    Returns a new PATH list where the winget tool folders sit immediately before
    the first WinGet\Links entry (moved there if they already appear later), so
    real exes always win over links. Without a Links entry, missing folders are
    appended. Works on raw entries (%VAR% references are compared expanded).
    #>
    param([Parameter(Mandatory)][System.Collections.Generic.List[string]]$PathList, [System.Collections.Generic.List[string]]$ToolDirs)
    if ($null -eq $ToolDirs) { $ToolDirs = Get-WinGetToolDirs }
    $norm = { param($p) [Environment]::ExpandEnvironmentVariables($p).TrimEnd('\') }
    $tools = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($d in $ToolDirs) { [void]$tools.Add((& $norm $d)) }
    $links = @(Get-WinGetRoots | ForEach-Object { $_.Links.TrimEnd('\') })
    $at = -1
    for ($i = 0; $i -lt $PathList.Count; $i++) {
        if ($links -contains (& $norm $PathList[$i])) { $at = $i; break }
    }
    $out = [System.Collections.Generic.List[string]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    if ($at -lt 0) {
        foreach ($p in $PathList) { if ($seen.Add((& $norm $p))) { $out.Add($p) } }
        foreach ($d in $ToolDirs) { if ($seen.Add((& $norm $d))) { $out.Add($d) } }
        return , $out
    }
    for ($i = 0; $i -lt $PathList.Count; $i++) {
        $n = & $norm $PathList[$i]
        if ($i -eq $at) {
            foreach ($d in $ToolDirs) { if ($seen.Add((& $norm $d))) { $out.Add($d) } }
        }
        if ($tools.Contains($n) -and $i -gt $at) { continue } # already placed before Links
        if ($seen.Add($n)) { $out.Add($PathList[$i]) }
    }
    return , $out
}

function Test-WinGetLinksBroken {
    <# True when portable packages are installed but WinGet\Links holds no working link winget made. #>
    $root = (Get-WinGetRoots)[0]
    if (-not [IO.Directory]::Exists($root.Packages) -or [IO.Directory]::GetDirectories($root.Packages).Count -eq 0) { return $false }
    if (-not [IO.Directory]::Exists($root.Links)) { return $true }
    foreach ($f in [IO.DirectoryInfo]::new($root.Links).EnumerateFiles('*.exe')) {
        # (plain files are the profile's own hard links, so they don't count)
        if ($f.LinkTarget -and [IO.File]::Exists($f.LinkTarget)) { return $false }
    }
    return $true
}

function Resolve-ToolFile {
    <# A usable executable path for $Path: symbolic links resolve to their target; dangling links return $null. #>
    param([string]$Path)
    if (-not [IO.File]::Exists($Path)) { return $null }
    $fi = [IO.FileInfo]::new($Path)
    if (($fi.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0) { return $Path }
    # App execution aliases (winget.exe, wt.exe in WindowsApps) run fine, but
    # their targets live in a folder normal users can't list.
    if ($fi.DirectoryName.EndsWith('\WindowsApps', [StringComparison]::OrdinalIgnoreCase)) { return $Path }
    $target = $fi.LinkTarget
    if (-not $target) { return $Path }
    if (-not [IO.Path]::IsPathRooted($target)) { $target = [IO.Path]::GetFullPath([IO.Path]::Combine($fi.DirectoryName, $target)) }
    if ([IO.File]::Exists($target)) { return $target }
    return $null
}

function Get-WinGetLinkPlan {
    <#
    Splits the winget tool folders in two:
      Links  name.exe -> package exe, for exes that run from anywhere (no DLLs,
             scripts or lib folder beside them), hard-linked into WinGet\Links
      Dirs   folders that must stay on PATH: exes that load files from their
             own folder (PyPy, Zig, Poppler), folders that also hold .cmd or
             .bat commands (npm beside node), and machine-wide packages, whose
             WinGet\Links needs admin rights
    #>
    $user = (Get-WinGetRoots)[0]
    $links = [ordered]@{}
    $dirs = [System.Collections.Generic.List[string]]::new()
    $all = Get-WinGetToolDirs
    foreach ($d in $all) {
        $standalone = $d.StartsWith($user.Packages + '\', [StringComparison]::OrdinalIgnoreCase) -and
            -not [IO.Directory]::EnumerateFiles($d, '*.dll').GetEnumerator().MoveNext() -and
            -not [IO.Directory]::EnumerateFiles($d, '*.cmd').GetEnumerator().MoveNext() -and
            -not [IO.Directory]::EnumerateFiles($d, '*.bat').GetEnumerator().MoveNext() -and
            -not [IO.Directory]::Exists([IO.Path]::Combine($d, 'lib'))
        if (-not $standalone) { $dirs.Add($d); continue }
        foreach ($f in [IO.Directory]::GetFiles($d, '*.exe')) {
            $name = [IO.Path]::GetFileName($f)
            if (-not $links.Contains($name)) { $links[$name] = $f }
        }
    }
    return @{ LinkDir = $user.Links; Links = $links; Dirs = $dirs }
}

function Test-SameFile {
    <# True when two paths are hard links of one file (same size and write time is enough here). #>
    param([string]$A, [string]$B)
    $fa = [IO.FileInfo]::new($A)
    $fb = [IO.FileInfo]::new($B)
    return $fa.Exists -and $fb.Exists -and $fa.Length -eq $fb.Length -and $fa.LastWriteTimeUtc -eq $fb.LastWriteTimeUtc
}

function Sync-WinGetLinks {
    <#
    Hard-links the plan's exes into WinGet\Links, or with -Remove deletes them.
    $Owned (name -> package exe) records the links this function made; only
    those are ever replaced or deleted. A file it didn't make, such as a
    working winget link, is left alone and the tool keeps its PATH folder.
    A link whose exe is running can't be replaced; it is retried next time.
    Returns the new owned map.
    #>
    param([System.Collections.IDictionary]$Owned, [hashtable]$Plan, [switch]$Remove)
    if ($null -eq $Owned) { $Owned = @{} }
    $dir = (Get-WinGetRoots)[0].Links
    $want = if ($Remove -or -not $Plan) { @{} } else { $Plan.Links }
    $new = [ordered]@{}
    foreach ($name in @($Owned.Keys)) {
        if ($want.Contains($name)) { continue }
        $p = [IO.Path]::Combine($dir, $name)
        try { if ([IO.File]::Exists($p)) { [IO.File]::Delete($p) } } catch { $new[$name] = $Owned[$name] }
    }
    if ($want.Count -gt 0) { [void][IO.Directory]::CreateDirectory($dir) }
    foreach ($name in $want.Keys) {
        $src = $want[$name]
        $dst = [IO.Path]::Combine($dir, $name)
        $info = [IO.FileInfo]::new($dst)
        if ($info.Exists -or $info.LinkTarget) {
            $mine = $Owned.Contains($name)
            # current, or an identical hard link made by hand: keep (and own) it
            if (-not ($info.Attributes -band [IO.FileAttributes]::ReparsePoint) -and (Test-SameFile $dst $src)) { $new[$name] = $src; continue }
            if (-not $mine) { continue }
            # ours but stale (the package was upgraded or moved)
            try { [IO.File]::Delete($dst) } catch { $new[$name] = $Owned[$name]; continue }
        }
        try {
            $null = New-Item -ItemType HardLink -Path $dst -Target $src -ErrorAction Stop
            $new[$name] = $src
        } catch {}
    }
    return $new
}

function Sync-WinGetUserPath {
    <#
    Keeps the user PATH (HKCU\Environment) short while winget tools stay
    reachable: WinGet\Links plus only the plan's Dirs. With -Remove it takes
    out what it added. Entries recorded in $Owned (added here before) are
    removed when no longer wanted. Besides those, it drops only winget package
    folders that are gone or whose every exe is reachable through WinGet\Links:
    winget adds such a folder itself whenever it can't create a link.
    Other entries keep their text (%VAR% references stay unexpanded), order
    and the value type; exact duplicates are dropped.
    Returns the new list of owned entries.
    #>
    param([string[]]$Owned = @(), [hashtable]$Plan, [switch]$Remove)
    $user = (Get-WinGetRoots)[0]
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $true)
    try {
        $raw = [string]$key.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        $kind = if ($key.GetValueNames() -contains 'Path') { $key.GetValueKind('Path') } else { [Microsoft.Win32.RegistryValueKind]::ExpandString }
        $entries = [System.Collections.Generic.List[string]]::new()
        foreach ($e in $raw.Split(';')) { if ($e.Trim()) { $entries.Add($e.Trim()) } }
        $ownedSet = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach ($o in $Owned) { if ($o) { [void]$ownedSet.Add($o) } }
        # (an `if` that yields @() assigns $null, hence the explicit list)
        $want = [System.Collections.Generic.List[string]]::new()
        if (-not $Remove -and $Plan) {
            foreach ($d in $Plan.Dirs) { $want.Add($d) }
            $want.Add($user.Links)
        }
        $wantSet = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach ($d in $want) { [void]$wantSet.Add($d.TrimEnd('\')) }

        $prefix = $user.Packages + '\'
        $redundant = {
            param([string]$Entry)
            $x = [Environment]::ExpandEnvironmentVariables($Entry).TrimEnd('\')
            if (-not $x.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase) -or $wantSet.Contains($x)) { return $false }
            if (-not [IO.Directory]::Exists($x)) { return $true }
            $exes = [IO.Directory]::GetFiles($x, '*.exe')
            if ($exes.Count -eq 0) { return $false }
            foreach ($f in $exes) {
                if (-not (Resolve-ToolFile ([IO.Path]::Combine($user.Links, [IO.Path]::GetFileName($f))))) { return $false }
            }
            return $true
        }

        $kept = [System.Collections.Generic.List[string]]::new()
        foreach ($e in $entries) {
            if ($ownedSet.Contains($e) -and -not $wantSet.Contains($e.TrimEnd('\'))) { continue } # ours, no longer wanted
            if (-not $Remove -and (& $redundant $e)) { continue }
            $kept.Add($e)
        }
        $present = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach ($e in $kept) { [void]$present.Add([Environment]::ExpandEnvironmentVariables($e).TrimEnd('\')) }
        $newOwned = [System.Collections.Generic.List[string]]::new()
        foreach ($d in $want) {
            # ours if we added it before, or if it isn't there yet (we add it now)
            if ($ownedSet.Contains($d) -or -not $present.Contains($d.TrimEnd('\'))) { $newOwned.Add($d) }
        }
        # Same placement rule as the session PATH: before WinGet\Links.
        $kept = Merge-WinGetToolDirs -PathList $kept -ToolDirs $want
        $value = $kept -join ';'
        if ($value -ne ($entries -join ';')) {
            $key.SetValue('Path', $value, $kind)
            # Tell running apps (Explorer, terminals started later) the environment changed:
            # setting and clearing a variable through .NET broadcasts WM_SETTINGCHANGE.
            [Environment]::SetEnvironmentVariable('PWSH_PROFILE_PATH_SYNC', '1', 'User')
            [Environment]::SetEnvironmentVariable('PWSH_PROFILE_PATH_SYNC', $null, 'User')
            $expanded = [Environment]::ExpandEnvironmentVariables($value)
            if ($expanded.Length -gt 2047) {
                Write-Warning "Your user PATH is $($expanded.Length) characters. Past about 2,048, Explorer drops your user environment variables when it reloads them, so programs it starts can't find your tools. Remove entries you no longer need."
            }
        }
        return , $newOwned.ToArray()
    } finally {
        $key.Dispose()
    }
}

function Sync-WinGetTools {
    <#
    Applies "Tools on user PATH" (or with -Remove undoes it) and records what
    it owns in the profile-setup state: userPath (PATH entries) and
    wingetLinks (hard links). Links go first, so the PATH sync sees them.
    #>
    param([Parameter(Mandatory)][System.Collections.IDictionary]$State, [switch]$Remove)
    $plan = if ($Remove) { $null } else { Get-WinGetLinkPlan }
    $State['wingetLinks'] = Sync-WinGetLinks -Owned $State['wingetLinks'] -Plan $plan -Remove:$Remove
    if ($plan) {
        # a tool with no working command in WinGet\Links (the link failed, or
        # another file has its name) keeps its folder on PATH
        foreach ($name in $plan.Links.Keys) {
            if ($State['wingetLinks'].Contains($name)) { continue }
            if (Resolve-ToolFile ([IO.Path]::Combine($plan.LinkDir, $name))) { continue }
            $d = [IO.Path]::GetDirectoryName($plan.Links[$name])
            if (-not $plan.Dirs.Contains($d)) { $plan.Dirs.Add($d) }
        }
    }
    # (the pipe flattens state saved as a nested list; the result is already an
    # array, and wrapping it in @() would nest it)
    $owned = @($State['userPath'] | ForEach-Object { $_ })
    $State['userPath'] = Sync-WinGetUserPath -Owned $owned -Plan $plan -Remove:$Remove
}

function Update-WinGetUserPath {
    <#
    Applies the saved profile-setup choice ("Tools on user PATH") outside of
    setup: after `tools --install`, and when the profile cache rebuilds because
    winget packages changed. Does nothing unless the choice is on.
    #>
    $file = [IO.Path]::Combine($env:LOCALAPPDATA, 'pwsh-profile', 'setup.json')
    if (-not [IO.File]::Exists($file)) { return }
    try {
        $s = [IO.File]::ReadAllText($file) | ConvertFrom-Json -AsHashtable
        if (-not $s.decisions -or $s.decisions['component:winget-path'] -ne 'on') { return }
        $before = $s | ConvertTo-Json -Depth 5
        Sync-WinGetTools -State $s
        $after = $s | ConvertTo-Json -Depth 5
        if ($after -ne $before) { [IO.File]::WriteAllText($file, $after) }
    } catch {}
}
