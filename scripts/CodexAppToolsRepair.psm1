Set-StrictMode -Version Latest

function Get-Entry {
    param([string] $Path)

    try {
        Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    } catch [System.Management.Automation.ItemNotFoundException] {
        # Enumerate the parent as well. Some providers report a broken link as missing.
        $parent = Split-Path -Parent $Path
        if ($parent -and [IO.Directory]::Exists($parent)) {
            Get-ChildItem -LiteralPath $parent -Force -ErrorAction Stop |
                Where-Object Name -EQ (Split-Path -Leaf $Path)
        }
    }
}

function Get-LocalPath {
    param([string] $Path)

    if ($Path -notmatch '^[A-Za-z]:[\\/]' -or
        $Path.Substring(2) -match '[<>:"|?*\x00-\x1f]') {
        throw 'Expected an absolute local Windows drive path.'
    }
    $parts = ($Path.Substring(3) -split '[\\/]') | Where-Object { $_ -ne '' }
    foreach ($part in $parts) {
        if ($part -match '[ .]$' -or
            $part -match '^(CON|PRN|AUX|NUL|COM[1-9\u00B9\u00B2\u00B3]|LPT[1-9\u00B9\u00B2\u00B3])(\.|$)') {
            throw 'Path contains an ambiguous Windows path component.'
        }
    }
    [IO.Path]::GetFullPath($Path).TrimEnd('\')
}

function Assert-OrdinaryDirectory {
    param($Entry)

    if (!$Entry.PSIsContainer -or ($Entry.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw ('Expected an ordinary directory at ' + $Entry.FullName)
    }
}

function Test-ParentChain {
    param([string] $Path, [switch] $Create)

    $root = [IO.Path]::GetPathRoot($Path)
    $drive = [IO.DriveInfo]::new($root)
    if ($drive.DriveType -ne [IO.DriveType]::Fixed) {
        throw ('Expected a fixed local drive at ' + $root)
    }
    Assert-OrdinaryDirectory (Get-Item -LiteralPath $root -Force -ErrorAction Stop)
    $cursor = $root
    $parent = Split-Path -Parent $Path
    foreach ($part in ($parent.Substring($root.Length) -split '\\' | Where-Object { $_ })) {
        $cursor = Join-Path $cursor $part
        $entry = Get-Entry $cursor
        if (!$entry) {
            if (!$Create) { return $false }
            [void] [IO.Directory]::CreateDirectory($cursor)
            $entry = Get-Item -LiteralPath $cursor -Force -ErrorAction Stop
        }
        Assert-OrdinaryDirectory $entry
    }
    return $true
}

function Assert-OrdinaryFile {
    param([string] $Path)

    $entry = Get-Entry $Path
    if (!$entry -or $entry.PSIsContainer -or ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw ('Expected a regular file at ' + $Path)
    }
}

function Test-MatchingJunction {
    param($Entry, [string] $Target)

    if (!$Entry -or $Entry.LinkType -ne 'Junction') { return $false }
    $targets = @($Entry.Target)
    if ($targets.Count -ne 1 -or !$targets[0]) { return $false }
    $linkTarget = $targets[0] -replace '^\\\?\?\\', '' -replace '^\\\\\?\\', ''
    return ((Get-LocalPath $linkTarget) -eq $Target)
}

function Get-JunctionIdentity {
    param([string] $Path)

    if (!('CodexAppToolsRepair.FileIdentity' -as [type])) {
        Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

namespace CodexAppToolsRepair {
    public static class FileIdentity {
        [StructLayout(LayoutKind.Sequential)]
        private struct FileTime {
            public uint Low, High;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct FileInfo {
            public uint Attributes;
            public FileTime Creation, Access, Write;
            public uint Volume, SizeHigh, SizeLow, Links, IndexHigh, IndexLow;
        }

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern SafeFileHandle CreateFile(
            string path, uint access, uint share, IntPtr security, uint disposition,
            uint flags, IntPtr template);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool GetFileInformationByHandle(SafeFileHandle handle, out FileInfo info);

        public static string Read(string path) {
            const uint openReparsePoint = 0x00200000;
            const uint backupSemantics = 0x02000000;
            using (SafeFileHandle handle = CreateFile(path, 0, 7, IntPtr.Zero, 3,
                    openReparsePoint | backupSemantics, IntPtr.Zero)) {
                if (handle.IsInvalid)
                    throw new Win32Exception(Marshal.GetLastWin32Error());
                FileInfo info;
                if (!GetFileInformationByHandle(handle, out info))
                    throw new Win32Exception(Marshal.GetLastWin32Error());
                return String.Format("{0:X8}:{1:X8}{2:X8}:{3:X8}{4:X8}",
                    info.Volume, info.IndexHigh, info.IndexLow, info.Creation.High, info.Creation.Low);
            }
        }
    }
}
'@
    }
    [CodexAppToolsRepair.FileIdentity]::Read($Path)
}

function New-Result {
    param([string] $Status, [string] $Detail, [string] $LinkPath, [string] $TargetPath)

    $result = [ordered] @{ Status = $Status; Detail = $Detail }
    if ($LinkPath) {
        $result.LinkPath = $LinkPath
        $result.TargetPath = $TargetPath
    }
    [pscustomobject] $result
}

function Invoke-JunctionRepair {
    param([string] $Mode, [string] $LocalAppData, [string] $RoamingAppData)

    $plugin = 'Codex\web\Codex\executor-plugins\codex-app-tools'
    $package = 'Packages\OpenAI.Codex_2p2nqsd0c76g0\LocalCache\Roaming'
    $physical = Get-LocalPath ([IO.Path]::Combine($LocalAppData, $package, $plugin))
    $nominal = Get-LocalPath ([IO.Path]::Combine($RoamingAppData, $plugin))
    $receiptPath = $nominal + '.dot-local-thread-repair.json'
    $nominalParentExists = Test-ParentChain $nominal
    $nominalEntry = if ($nominalParentExists) { Get-Entry $nominal }
    $receipt = if ($nominalParentExists) { Get-Entry $receiptPath }

    if ($Mode -eq 'Undo') {
        if (!$receipt) { return New-Result 'NothingToUndo' 'No ownership receipt is present.' }
        Assert-OrdinaryFile $receiptPath
        $record = Get-Content -LiteralPath $receiptPath -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json
        if ($record.version -ne 1 -or $record.path -ne $nominal -or $record.target -ne $physical -or
            !(Test-MatchingJunction $nominalEntry $physical) -or
            $record.identity -ne (Get-JunctionIdentity $nominal)) {
            throw 'The current entry and ownership receipt do not identify the junction created by this helper.'
        }
        [IO.Directory]::Delete($nominal, $false)
        [IO.File]::Delete($receiptPath)
        return New-Result 'Undone' 'Removed the junction created by this helper.' $nominal $physical
    }

    if (!(Test-ParentChain $physical)) { throw 'The packaged plugin parent does not exist.' }
    $physicalEntry = Get-Entry $physical
    if (!$physicalEntry) { throw 'The packaged plugin directory does not exist.' }
    Assert-OrdinaryDirectory $physicalEntry

    $config = Join-Path $physical '.mcp.json'
    $serverPath = Join-Path $physical 'server.mjs'
    $launcherPath = Join-Path $physical 'scripts\launch_codex_app_tools_mcp.cmd'
    Assert-OrdinaryFile $config
    Assert-OrdinaryFile $serverPath
    if (!(Test-ParentChain $launcherPath)) { throw 'The packaged launcher directory does not exist.' }
    Assert-OrdinaryFile $launcherPath
    $server = (Get-Content -LiteralPath $config -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json).mcpServers.codex_app

    $expectedArgs = @('/d', '/s', '/c', 'call', './scripts/launch_codex_app_tools_mcp.cmd', './server.mjs')
    if ($server.command -ne 'cmd.exe' -or $server.args -isnot [array] -or
        ($server.args -join [char]0) -cne ($expectedArgs -join [char]0) -or
        $server.cwd -isnot [string]) {
        throw 'The generated codex_app configuration has an unexpected launcher or cwd.'
    }
    if ($server.cwd -eq '.') {
        return New-Result 'RelativeConfig' 'The generated codex_app cwd is relative. This repair requires an absolute mismatch.'
    }
    $configured = Get-LocalPath $server.cwd
    if ($configured -eq $physical) {
        return New-Result 'Aligned' 'The generated codex_app cwd already identifies the packaged plugin.'
    }
    if ($configured -ne $nominal) { throw 'The generated codex_app cwd does not identify the expected nominal plugin path.' }
    if ($nominalEntry) {
        if (Test-MatchingJunction $nominalEntry $physical) {
            return New-Result 'ExistingJunction' 'The nominal plugin path already points to the packaged plugin.' $nominal $physical
        }
        throw 'The nominal plugin path already contains an entry.'
    }
    if ($receipt) { throw 'An ownership receipt exists without a matching junction.' }
    if ($Mode -eq 'Check') {
        return New-Result 'Ready' 'The generated absolute cwd is missing and the packaged plugin and launcher are present.' $nominal $physical
    }

    [void] (Test-ParentChain $nominal -Create)
    if (Get-Entry $nominal) { throw 'An entry appeared at the nominal plugin path.' }
    $receiptStream = [IO.File]::Open($receiptPath, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
    $identity = $null
    $created = $false
    try {
        # Resolve Add-Type before mutation so compiler failures cannot leave an unowned junction.
        [void] (Get-JunctionIdentity $physical)
        New-Item -ItemType Junction -Path $nominal -Target $physical -ErrorAction Stop | Out-Null
        $created = $true
        if (!(Test-MatchingJunction (Get-Entry $nominal) $physical)) {
            throw 'The created junction could not be verified.'
        }
        $identity = Get-JunctionIdentity $nominal
        $record = @{ version = 1; path = $nominal; target = $physical; identity = $identity }
        $bytes = [Text.Encoding]::UTF8.GetBytes(($record | ConvertTo-Json -Compress))
        $receiptStream.Write($bytes, 0, $bytes.Length)
        $receiptStream.Flush($true)
    } catch {
        $receiptStream.Dispose()
        if (!$created) {
            [IO.File]::Delete($receiptPath)
        } elseif ($identity -and (Test-ParentChain $nominal) -and
            (Test-MatchingJunction (Get-Entry $nominal) $physical) -and
            (Get-JunctionIdentity $nominal) -eq $identity) {
            [IO.Directory]::Delete($nominal, $false)
            [IO.File]::Delete($receiptPath)
        }
        throw
    } finally {
        $receiptStream.Dispose()
    }
    return New-Result 'Repaired' 'Created and verified a junction at the nominal plugin path.' $nominal $physical
}

function Invoke-CodexAppToolsRepair {
    [CmdletBinding()]
    param([ValidateSet('Check', 'Apply', 'Undo')] [string] $Mode = 'Check')

    if ($env:OS -ne 'Windows_NT') { throw 'This repair is for Windows.' }
    # Resolve the real user shell folders even when launched from an app container.
    $folderKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders'
    $folders = Get-ItemProperty -LiteralPath $folderKey -ErrorAction Stop
    $local = Get-LocalPath ([Environment]::ExpandEnvironmentVariables($folders.'Local AppData'))
    $roaming = Get-LocalPath ([Environment]::ExpandEnvironmentVariables($folders.AppData))
    Invoke-JunctionRepair -Mode $Mode -LocalAppData $local -RoamingAppData $roaming
}

Export-ModuleMember -Function Invoke-CodexAppToolsRepair
