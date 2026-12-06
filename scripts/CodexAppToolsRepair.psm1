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
    param([string] $Path)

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
        if (!$entry) { return $false }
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
    param([string] $Path, [string] $RenameTo, [string] $ExpectedIdentity, [switch] $ChangeTime)

    if (!('CodexAppToolsRepair.FileIdentity' -as [type])) {
        Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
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

        [StructLayout(LayoutKind.Sequential)]
        private struct BasicInfo {
            public long Creation, Access, Write, Change;
            public uint Attributes;
        }

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern SafeFileHandle CreateFile(
            string path, uint access, uint share, IntPtr security, uint disposition,
            uint flags, IntPtr template);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool GetFileInformationByHandle(SafeFileHandle handle, out FileInfo info);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool GetFileInformationByHandleEx(
            SafeFileHandle handle, int informationClass, out BasicInfo info, uint size);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool SetFileInformationByHandle(
            SafeFileHandle handle, int informationClass, IntPtr info, uint size);

        public static DateTime ReadChangeTime(string path) {
            using (SafeFileHandle handle = CreateFile(path, 0x80, 7, IntPtr.Zero, 3,
                    0x02200000, IntPtr.Zero)) {
                if (handle.IsInvalid)
                    throw new Win32Exception(Marshal.GetLastWin32Error());
                BasicInfo info;
                if (!GetFileInformationByHandleEx(handle, 0, out info, (uint)Marshal.SizeOf(typeof(BasicInfo))))
                    throw new Win32Exception(Marshal.GetLastWin32Error());
                return DateTime.FromFileTimeUtc(info.Change);
            }
        }

        public static string Read(string path, string renameTo, string expectedIdentity) {
            const uint openReparsePoint = 0x00200000;
            const uint backupSemantics = 0x02000000;
            bool rename = !String.IsNullOrEmpty(renameTo);
            using (SafeFileHandle handle = CreateFile(path, rename ? 0x10000u : 0u,
                    rename ? 1u : 7u, IntPtr.Zero, 3,
                    openReparsePoint | backupSemantics, IntPtr.Zero)) {
                if (handle.IsInvalid)
                    throw new Win32Exception(Marshal.GetLastWin32Error());
                FileInfo info;
                if (!GetFileInformationByHandle(handle, out info))
                    throw new Win32Exception(Marshal.GetLastWin32Error());
                string identity = String.Format("{0:X8}:{1:X8}{2:X8}:{3:X8}{4:X8}",
                    info.Volume, info.IndexHigh, info.IndexLow, info.Creation.High, info.Creation.Low);
                if (rename) {
                    const uint reparseDirectory = 0x410;
                    if (identity != expectedIdentity || (info.Attributes & reparseDirectory) != reparseDirectory)
                        throw new InvalidOperationException("The junction changed before the rename.");
                    Rename(handle, renameTo);
                }
                return identity;
            }
        }

        private static void Rename(SafeFileHandle handle, string destination) {
            // FILE_RENAME_INFO with ReplaceIfExists and RootDirectory set to zero.
            byte[] name = Encoding.Unicode.GetBytes(destination);
            int lengthOffset = IntPtr.Size * 2;
            int nameOffset = lengthOffset + sizeof(int);
            byte[] info = new byte[nameOffset + name.Length + sizeof(char)];
            BitConverter.GetBytes(name.Length).CopyTo(info, lengthOffset);
            name.CopyTo(info, nameOffset);
            List<SafeFileHandle> parents = new List<SafeFileHandle>();
            GCHandle buffer = GCHandle.Alloc(info, GCHandleType.Pinned);
            try {
                // Pin the checked destination parents against replacement until the rename finishes.
                Stack<string> chain = new Stack<string>();
                for (string parent = Path.GetDirectoryName(destination); parent != null;
                        parent = Path.GetDirectoryName(parent))
                    chain.Push(parent);
                foreach (string parent in chain) {
                    SafeFileHandle directory = CreateFile(parent, 0x80, 3, IntPtr.Zero, 3,
                        0x02200000, IntPtr.Zero);
                    parents.Add(directory);
                    if (directory.IsInvalid)
                        throw new Win32Exception(Marshal.GetLastWin32Error());
                    FileInfo parentInfo;
                    if (!GetFileInformationByHandle(directory, out parentInfo))
                        throw new Win32Exception(Marshal.GetLastWin32Error());
                    if ((parentInfo.Attributes & 0x410) != 0x10)
                        throw new InvalidOperationException("A destination parent changed before the rename.");
                }
                if (!SetFileInformationByHandle(handle, 3, buffer.AddrOfPinnedObject(), (uint)info.Length))
                    throw new Win32Exception(Marshal.GetLastWin32Error());
            } finally {
                buffer.Free();
                foreach (SafeFileHandle directory in parents)
                    directory.Dispose();
            }
        }
    }
}
'@
    }
    if ($ChangeTime) { return [CodexAppToolsRepair.FileIdentity]::ReadChangeTime($Path) }
    [CodexAppToolsRepair.FileIdentity]::Read($Path, $RenameTo, $ExpectedIdentity)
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

function Get-ExecutorEvent {
    param([string] $LocalAppData, [string] $Nominal, [datetime] $Now)

    $directories = @(
        'Codex\Logs'
        'Packages\OpenAI.Codex_2p2nqsd0c76g0\LocalCache\Local\Codex\Logs'
    )
    $expected = Join-Path $Nominal 'skills'
    $events = foreach ($directory in $directories) {
        foreach ($date in @($Now.AddDays(-1), $Now, $Now.AddDays(1))) {
            $day = Join-Path (Join-Path $LocalAppData $directory) ($date.ToString('yyyy\\MM\\dd'))
            if (!(Test-ParentChain $day)) { continue }
            $dayEntry = Get-Entry $day
            if (!$dayEntry) { continue }
            Assert-OrdinaryDirectory $dayEntry
            foreach ($file in Get-ChildItem -LiteralPath $day -Filter 'codex-desktop-*.log' -Force -ErrorAction Stop) {
                if ($file.Name -notmatch '^codex-desktop-([0-9a-f-]{36})-\d+-t\d+-i\d+-\d{6}-\d+\.log$') { continue }
                Assert-OrdinaryFile $file.FullName
                $session = $Matches[1]
                $stream = [IO.File]::Open($file.FullName, 'Open', 'Read', 'ReadWrite, Delete')
                try {
                    $reader = [IO.StreamReader]::new($stream)
                    while ($null -ne ($line = $reader.ReadLine())) {
                        if ($line -cnotmatch '^(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z) ((?:info Launching app|(?:info|warning|error) \[tpp-local-executor\]) .+)$') { continue }
                        $stamp = $Matches[1]
                        $message = $Matches[2]
                        $kind = switch -CaseSensitive -Regex ($message) {
                            '^info Launching app .*\bpackaged=true platform=win32$' { 'Launch'; break }
                            '^info \[tpp-local-executor\] Starting Local Work executor attempt=\d+$' { 'Starting'; break }
                            '^(?:info|warning|error) \[tpp-local-executor\] (?:Local Work executor (?:disconnect|stopp|exit|lost|closed|connection .*?(?:failed|lost|closed))|Stopping Local Work executor)' { 'Unavailable'; break }
                            '^info \[tpp-local-executor\] Local Work executor connection observation .*\bevent=(?:lifecycle_stop|episode_finished .*\boutcome=cancelled)(?:\s|$)' { 'Unavailable'; break }
                            '^info \[tpp-local-executor\] Local Work executor connected to rendezvous attempt=\d+ connectionAttempt=\d+ requestId=\S+$' { 'Recovered'; break }
                            '^warning \[tpp-local-executor\] Local Work executor startup failed attempt=\d+ ' {
                                if ($message -cmatch '^warning \[tpp-local-executor\] Local Work executor startup failed attempt=\d+ errorCode=EEXIST errorMessage=("(?:[^"\\]|\\.)*") errorName=Error(?:\s|$)') {
                                    $decoded = ('{"value":' + $Matches[1] + '}') | ConvertFrom-Json -ErrorAction Stop
                                    if ($decoded.value -eq ("EEXIST: file already exists, mkdir '" + $expected + "'")) {
                                        'Collision'
                                        break
                                    }
                                }
                                'OtherFailure'
                                break
                            }
                        }
                        if ($kind) {
                            $time = [datetimeoffset]::ParseExact($stamp, "yyyy-MM-dd'T'HH:mm:ss.fff'Z'",
                                [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AssumeUniversal).UtcDateTime
                            [pscustomobject] @{ Time = $time; Kind = $kind; Session = $session }
                        }
                    }
                } finally {
                    $stream.Dispose()
                }
            }
        }
    }
    # Read every rotation for the recent dates. File names and last-write times do not order events.
    $latest = $events | Sort-Object -Property Time -Descending | Select-Object -First 1
    if (!$latest -or $latest.Time -gt $Now) { return }
    $latestLaunch = $events | Where-Object Kind -EQ 'Launch' | Sort-Object -Property Time -Descending | Select-Object -First 1
    $atLatestTime = @($events | Where-Object Time -EQ $latest.Time | Select-Object Kind, Session -Unique)
    if ($atLatestTime.Count -ne 1 -or !$latestLaunch -or $latest.Session -ne $latestLaunch.Session) { return }
    $latest
}

function Invoke-JunctionRepair {
    param([ValidateSet('Check', 'Apply', 'Verify', 'Undo')] [string] $Mode, [string] $LocalAppData, [string] $RoamingAppData)

    $plugin = 'Codex\web\Codex\executor-plugins\codex-app-tools'
    $package = 'Packages\OpenAI.Codex_2p2nqsd0c76g0\LocalCache\Roaming'
    $physical = Get-LocalPath ([IO.Path]::Combine($LocalAppData, $package, $plugin))
    $nominal = Get-LocalPath ([IO.Path]::Combine($RoamingAppData, $plugin))
    $receiptPath = $nominal + '.dot-local-thread-repair.json'
    $nominalParentExists = Test-ParentChain $nominal
    $nominalEntry = if ($nominalParentExists) { Get-Entry $nominal }
    $receipt = if ($nominalParentExists) { Get-Entry $receiptPath }
    $backupPrefix = $nominal + '.dot-local-thread-repair.backup-'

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

    $backups = @(if ($nominalParentExists) {
        Get-ChildItem -LiteralPath (Split-Path -Parent $nominal) -Filter ((Split-Path -Leaf $backupPrefix) + '*') -Force -ErrorAction Stop
    })
    if ($backups.Count -gt 0) {
        if ($backups.Count -ne 1 -or !(Test-MatchingJunction $backups[0] $physical) -or
            $backups[0].Name -cnotmatch '^codex-app-tools\.dot-local-thread-repair\.backup-(\d{8}T\d{13}Z)-[0-9a-f]{32}$') {
            throw 'The backup entry is unexpected. Inspect it before any further repair.'
        }
        $renamedAt = [datetimeoffset]::ParseExact($Matches[1], "yyyyMMdd'T'HHmmssfffffff'Z'",
            [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AssumeUniversal).UtcDateTime
        $result = New-Result 'BackupPresent' 'A matching backup junction is present.' $nominal $physical
        if ($Mode -eq 'Verify') {
            if ($nominalEntry) { Assert-OrdinaryDirectory $nominalEntry }
            # The backup name is assigned just before the atomic rename. The junction's
            # change time also covers recovery emitted while the rename was in progress.
            $changeTime = Get-JunctionIdentity $backups[0].FullName -ChangeTime
            if ($changeTime -gt $renamedAt) { $renamedAt = $changeTime }
            $event = Get-ExecutorEvent $LocalAppData $nominal ([datetime]::UtcNow)
            if ($event -and $event.Time -gt $renamedAt -and $event.Kind -eq 'Recovered') {
                $result.Status = 'ExecutorRecovered'
                $result.Detail = 'Codex logged a Local Work executor rendezvous connection after the rename. Verify the original chat from Dot separately.'
            } else {
                $result.Status = 'PendingVerification'
                $result.Detail = 'No current Local Work executor rendezvous recovery is confirmed after the rename.'
            }
        }
        $result | Add-Member -NotePropertyName BackupPath -NotePropertyValue $backups[0].FullName
        $result | Add-Member -NotePropertyName RenamedAtUtc -NotePropertyValue ($renamedAt.ToString('o'))
        return $result
    }
    if ($Mode -eq 'Verify') { throw 'No matching backup is present for post-rename verification.' }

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
    if ($server.cwd -ne '.') {
        $configured = Get-LocalPath $server.cwd
        if ($configured -ne $physical -and $configured -ne $nominal) {
            throw 'The generated codex_app cwd does not identify an expected plugin path.'
        }
    }

    if ($nominalEntry) {
        if (!(Test-MatchingJunction $nominalEntry $physical)) {
            throw 'The nominal plugin path already contains a different entry.'
        }
        $now = [datetime]::UtcNow
        $event = Get-ExecutorEvent $LocalAppData $nominal $now
        if ($event -and $event.Kind -eq 'Collision' -and $event.Time -ge $now.AddMinutes(-10)) {
            if ($Mode -eq 'Check') {
                return New-Result 'Repairable' 'A recent Local Work executor startup failure matches the nominal junction.' $nominal $physical
            }
            $identity = Get-JunctionIdentity $nominal
            $recheck = Invoke-JunctionRepair Check $LocalAppData $RoamingAppData
            if ($recheck.Status -ne 'Repairable' -or !(Test-MatchingJunction (Get-Entry $nominal) $physical)) {
                throw 'The repair prerequisites changed before the rename.'
            }
            $renamedAt = [datetime]::UtcNow
            $backup = $backupPrefix + $renamedAt.ToString("yyyyMMdd'T'HHmmssfffffff'Z'") + '-' + [guid]::NewGuid().ToString('N')
            [void] (Get-JunctionIdentity $nominal $backup $identity)
            $result = New-Result 'Renamed' 'Renamed the nominal junction to its sibling backup. Verify executor recovery after the next startup attempt.' $nominal $physical
            $result | Add-Member -NotePropertyName BackupPath -NotePropertyValue $backup
            $result | Add-Member -NotePropertyName RenamedAtUtc -NotePropertyValue ($renamedAt.ToString('o'))
            return $result
        }
    }

    if ($Mode -eq 'Apply') { throw 'No recent, unresolved Local Work executor startup collision matches the nominal junction.' }

    if ($server.cwd -eq '.') {
        return New-Result 'RelativeConfig' 'The generated codex_app cwd is relative. This repair requires an absolute mismatch.'
    }
    if ($configured -eq $physical) {
        return New-Result 'Aligned' 'The generated codex_app cwd already identifies the packaged plugin.'
    }
    if ($nominalEntry) {
        return New-Result 'ExistingJunction' 'The nominal plugin path points to the packaged plugin. No recent unresolved startup collision was confirmed.' $nominal $physical
    }
    if ($receipt) { throw 'An ownership receipt exists without a matching junction.' }
    return New-Result 'Ready' 'The generated absolute cwd is missing and the packaged plugin and launcher are present.' $nominal $physical
}

function Invoke-CodexAppToolsRepair {
    [CmdletBinding()]
    param([ValidateSet('Check', 'Apply', 'Verify', 'Undo')] [string] $Mode = 'Check')

    if ($env:OS -ne 'Windows_NT') { throw 'This repair is for Windows.' }
    # Resolve the real user shell folders even when launched from an app container.
    $folderKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders'
    $folders = Get-ItemProperty -LiteralPath $folderKey -ErrorAction Stop
    $local = Get-LocalPath ([Environment]::ExpandEnvironmentVariables($folders.'Local AppData'))
    $roaming = Get-LocalPath ([Environment]::ExpandEnvironmentVariables($folders.AppData))
    Invoke-JunctionRepair -Mode $Mode -LocalAppData $local -RoamingAppData $roaming
}

Export-ModuleMember -Function Invoke-CodexAppToolsRepair
