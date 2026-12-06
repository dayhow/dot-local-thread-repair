[CmdletBinding()]
param([string] $FixtureParent)

$ErrorActionPreference = 'Stop'
if (!$FixtureParent) { $FixtureParent = Split-Path -Parent $PSScriptRoot }
$modulePath = Join-Path (Split-Path -Parent $PSScriptRoot) 'scripts\CodexAppToolsRepair.psm1'
$module = Import-Module $modulePath -Force -PassThru

function Assert-Status {
    param([string] $Mode, [string] $Expected)

    $actual = try {
        & $module { Invoke-JunctionRepair $args[0] $args[1] $args[2] } $Mode $local $roaming
    } catch {
        if ($Expected -ne 'Blocked') { throw }
        [pscustomobject] @{ Status = 'Blocked' }
    }
    if ($actual.Status -ne $Expected) {
        throw "Expected $Expected from $Mode, got $($actual.Status)."
    }
    if ($Expected -eq 'Ready' -and ($actual.LinkPath -ne $nominal -or $actual.TargetPath -ne $physical)) {
        throw 'Check did not report the expected link and target for review.'
    }
    if ($Expected -eq 'Renamed') { $actual }
}

function New-OwnedJunction {
    [void] [IO.Directory]::CreateDirectory($aliasParent)
    New-Item -ItemType Junction -Path $nominal -Target $physical | Out-Null
    $identity = & $module { Get-JunctionIdentity $args[0] } $nominal
    @{ version = 1; path = $nominal; target = $physical; identity = $identity } |
        ConvertTo-Json -Compress | Set-Content -LiteralPath $receipt -Encoding UTF8
}

function Write-Config {
    param([string] $Cwd, [string] $Command = 'cmd.exe')

    $data = @{ mcpServers = @{ codex_app = @{
        cwd = $Cwd
        command = $Command
        args = @('/d', '/s', '/c', 'call', './scripts/launch_codex_app_tools_mcp.cmd', './server.mjs')
    } } }
    $data | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $config -Encoding UTF8
}

function Write-ExecutorLog {
    param([datetime] $Time, [string] $Message, [int] $Rotation = 0, [string] $Session = '00000000-0000-0000-0000-000000000001')

    $day = Join-Path $local ('Packages\OpenAI.Codex_2p2nqsd0c76g0\LocalCache\Local\Codex\Logs\' + $Time.ToString('yyyy\\MM\\dd'))
    [void] [IO.Directory]::CreateDirectory($day)
    $path = Join-Path $day "codex-desktop-${Session}-12345-t0-i1-000000-$Rotation.log"
    Add-Content -LiteralPath $path -Value ($Time.ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'") + ' ' + $Message) -Encoding UTF8
}

$base = [IO.Path]::GetFullPath((Join-Path $FixtureParent ('repair-fixture-' + [guid]::NewGuid())))
$local = Join-Path $base 'Local'
$roaming = Join-Path $base 'Roaming'
$plugin = 'Codex\web\Codex\executor-plugins\codex-app-tools'
$physical = Join-Path $local ('Packages\OpenAI.Codex_2p2nqsd0c76g0\LocalCache\Roaming\' + $plugin)
$nominal = Join-Path $roaming $plugin
$aliasParent = Split-Path -Parent $nominal
$receipt = $nominal + '.dot-local-thread-repair.json'
$config = Join-Path $physical '.mcp.json'
$serverPath = Join-Path $physical 'server.mjs'
$launcher = Join-Path $physical 'scripts\launch_codex_app_tools_mcp.cmd'
$other = Join-Path $base 'Other'
$redirectedParent = Join-Path $roaming 'Codex'

try {
    [void] [IO.Directory]::CreateDirectory((Split-Path -Parent $launcher))
    [void] [IO.Directory]::CreateDirectory($other)
    Set-Content -LiteralPath $launcher -Value '@exit /b 0'
    Set-Content -LiteralPath $serverPath -Value 'throw new Error("This fixture must never execute.");'
    Write-Config $nominal
    Assert-Status Undo NothingToUndo
    Assert-Status Check Ready
    if (Test-Path -LiteralPath $roaming) { throw 'Check created the roaming directory.' }
    $entryPoint = Join-Path (Split-Path -Parent $PSScriptRoot) 'scripts\Repair-CodexAppTools.ps1'
    $shell = (Get-Process -Id $PID).Path
    $applyFixture = Join-Path $base 'Test-Apply.ps1'
    @"
param([string] `$EntryPoint, [string] `$LocalPath, [string] `$RoamingPath)
function global:Get-ItemProperty {
    [CmdletBinding()]
    param([string] `$LiteralPath)

    @{ 'Local AppData' = `$LocalPath; AppData = `$RoamingPath }
}
& `$EntryPoint -Mode Apply
exit `$LASTEXITCODE
"@ | Set-Content -LiteralPath $applyFixture -Encoding UTF8
    $output = & $shell -NoProfile -File $applyFixture -EntryPoint $entryPoint -LocalPath $local -RoamingPath $roaming
    $applyResult = $output | ConvertFrom-Json
    if ($LASTEXITCODE -ne 1 -or $applyResult.Status -ne 'Blocked') {
        throw 'The public script did not reject Apply with a blocked result and nonzero exit code.'
    }
    if (Test-Path -LiteralPath $roaming) { throw 'Apply created the roaming directory.' }
    New-OwnedJunction
    Assert-Status Check ExistingJunction
    if (!(Test-Path -LiteralPath (Join-Path $nominal 'server.mjs'))) { throw 'The junction does not expose the server.' }
    Write-Config '.'
    Assert-Status Check RelativeConfig
    Assert-Status Undo Undone
    Assert-Status Undo NothingToUndo
    if ((Test-Path -LiteralPath $nominal) -or (Test-Path -LiteralPath $receipt)) {
        throw 'Undo left a junction or receipt behind.'
    }

    Write-Config $physical
    Assert-Status Check Aligned
    Write-Config $other
    Assert-Status Check Blocked
    Write-Config $nominal 'unexpected.exe'
    Assert-Status Check Blocked
    Write-Config $nominal
    [IO.File]::Delete($launcher)
    Assert-Status Check Blocked
    Set-Content -LiteralPath $launcher -Value '@exit /b 0'

    [void] [IO.Directory]::CreateDirectory($nominal)
    Assert-Status Check Blocked
    [IO.Directory]::Delete($nominal)
    New-Item -ItemType Junction -Path $nominal -Target $other | Out-Null
    Assert-Status Check Blocked
    [IO.Directory]::Delete($other)
    Assert-Status Check Blocked
    [IO.Directory]::Delete($nominal)
    New-Item -ItemType Junction -Path $nominal -Target $physical | Out-Null
    Assert-Status Check ExistingJunction
    Assert-Status Undo NothingToUndo
    [IO.Directory]::Delete($nominal)

    New-OwnedJunction
    [IO.Directory]::Delete($nominal)
    New-Item -ItemType Junction -Path $nominal -Target $physical | Out-Null
    Assert-Status Undo Blocked
    if (!(Test-Path -LiteralPath $nominal) -or !(Test-Path -LiteralPath $receipt)) {
        throw 'Undo modified a replaced junction or its receipt.'
    }
    [IO.Directory]::Delete($nominal)
    [IO.File]::Delete($receipt)

    [IO.Directory]::Delete($aliasParent)
    [IO.Directory]::Delete((Split-Path -Parent $aliasParent))
    [IO.Directory]::Delete((Split-Path -Parent (Split-Path -Parent $aliasParent)))
    [IO.Directory]::Delete($redirectedParent)
    New-Item -ItemType Junction -Path $redirectedParent -Target $physical | Out-Null
    Assert-Status Check Blocked
    Assert-Status Undo Blocked
    [IO.Directory]::Delete($redirectedParent)

    $physicalParent = Split-Path -Parent $physical
    $savedPhysicalParent = $physicalParent + '-fixture'
    [IO.Directory]::Move($physicalParent, $savedPhysicalParent)
    New-Item -ItemType Junction -Path $physicalParent -Target $savedPhysicalParent | Out-Null
    try {
        Assert-Status Check Blocked
    } finally {
        [IO.Directory]::Delete($physicalParent)
        [IO.Directory]::Move($savedPhysicalParent, $physicalParent)
    }
    if (!(Test-Path -LiteralPath $serverPath)) { throw 'A test modified the packaged server.' }

    $now = [datetime]::UtcNow
    $launch = 'info Launching app agentRunId=null buildFlavor=prod nodeEnv=production packaged=true platform=win32'
    $recovered = 'info [tpp-local-executor] Local Work executor connected to rendezvous attempt=1 connectionAttempt=1 requestId=fixture'
    $unrelatedFailure = 'warning [tpp-local-executor] Local Work executor startup failed attempt=2 errorCode=EACCES errorMessage="Access denied" errorName=Error'
    $mkdir = "EEXIST: file already exists, mkdir '" + (Join-Path $nominal 'skills') + "'"
    $encodedMkdir = ConvertTo-Json -InputObject $mkdir -Compress
    $collision = 'warning [tpp-local-executor] Local Work executor startup failed attempt=2 errorCode=EEXIST errorMessage=' + $encodedMkdir + ' errorName=Error errorStack="fixture"'
    New-Item -ItemType Junction -Path $nominal -Target $physical | Out-Null
    Write-Config $physical
    Assert-Status Check Aligned
    Assert-Status Apply Blocked
    Write-ExecutorLog ($now.AddMinutes(-12)) $launch
    Write-ExecutorLog ($now.AddMinutes(-11)) $collision
    Assert-Status Apply Blocked
    Write-ExecutorLog ($now.AddMinutes(-9)) ('info [other] ' + $collision)
    Write-ExecutorLog ($now.AddMinutes(-8)) ($collision.Replace('codex-app-tools', 'another-plugin'))
    Write-ExecutorLog ($now.AddMinutes(-7)) ($collision.Replace('mkdir', 'open'))
    Assert-Status Apply Blocked
    Write-ExecutorLog ($now.AddMinutes(-6)) $collision 5
    Write-ExecutorLog ($now.AddMinutes(-5)) $recovered 1
    Assert-Status Apply Blocked
    Write-ExecutorLog ($now.AddMinutes(-4)) $collision 5
    Write-ExecutorLog ($now.AddMinutes(-3)) $unrelatedFailure 2
    Assert-Status Apply Blocked
    Write-ExecutorLog ($now.AddMinutes(-2)) $collision 5
    Write-ExecutorLog ($now.AddSeconds(-55)) $collision 4 '00000000-0000-0000-0000-000000000003'
    Assert-Status Apply Blocked
    $newSession = '00000000-0000-0000-0000-000000000002'
    Write-ExecutorLog ($now.AddSeconds(-50)) $launch 0 $newSession
    Assert-Status Apply Blocked
    Write-ExecutorLog ($now.AddSeconds(-42)) $collision 7
    Assert-Status Apply Blocked
    Write-ExecutorLog ($now.AddSeconds(-40)) $collision 1 $newSession
    $heldPath = $nominal + '.dot-local-thread-repair.backup-held-fixture'
    [void] [IO.Directory]::CreateDirectory($heldPath)
    Assert-Status Apply Blocked
    [IO.Directory]::Delete($heldPath)
    Assert-Status Verify Blocked
    Assert-Status Check Repairable
    $oldIdentity = & $module { Get-JunctionIdentity $args[0] } $nominal
    $result = Assert-Status Apply Renamed
    $backup = $result.BackupPath
    $backupIdentity = & $module { Get-JunctionIdentity $args[0] } $backup
    if ($oldIdentity -ne $backupIdentity -or (Test-Path -LiteralPath $nominal) -or !(Test-Path -LiteralPath $serverPath)) {
        throw 'Apply did not preserve the original junction identity and the physical target.'
    }
    Assert-Status Apply BackupPresent
    Assert-Status Check BackupPresent
    Assert-Status Verify PendingVerification
    Assert-Status Undo NothingToUndo
    Start-Sleep -Milliseconds 20
    Write-ExecutorLog ([datetime]::UtcNow) $recovered 3 $newSession
    Assert-Status Verify ExecutorRecovered
    Start-Sleep -Milliseconds 20
    Write-ExecutorLog ([datetime]::UtcNow) 'info [tpp-local-executor] Local Work executor connection observation event=lifecycle_stop observationSequence=4 reason=app_quitting' 2 $newSession
    Assert-Status Verify PendingVerification
    'All Windows diagnosis, repair, verification, and rollback tests passed.'
} finally {
    # Remove links non-recursively before removing the generated fixture tree.
    if ((Get-Item -LiteralPath $redirectedParent -Force -ErrorAction SilentlyContinue).LinkType -eq 'Junction') {
        [IO.Directory]::Delete($redirectedParent)
    }
    if ((Get-Item -LiteralPath $nominal -Force -ErrorAction SilentlyContinue).LinkType -eq 'Junction') {
        [IO.Directory]::Delete($nominal)
    }
    foreach ($entry in Get-ChildItem -LiteralPath $aliasParent -Filter 'codex-app-tools.dot-local-thread-repair.backup-*' -Force -ErrorAction SilentlyContinue) {
        if ($entry.LinkType -eq 'Junction') { [IO.Directory]::Delete($entry.FullName) }
    }
    $resolvedBase = Resolve-Path -LiteralPath $base -ErrorAction SilentlyContinue
    $resolvedParent = (Resolve-Path -LiteralPath $FixtureParent).ProviderPath.TrimEnd('\') + '\'
    if ($resolvedBase -and $resolvedBase.ProviderPath.StartsWith($resolvedParent, [StringComparison]::OrdinalIgnoreCase) -and
        (Split-Path -Leaf $resolvedBase.ProviderPath) -match '^repair-fixture-[0-9a-f-]{36}$') {
        Remove-Item -LiteralPath $resolvedBase.ProviderPath -Recurse -Force
    }
}
