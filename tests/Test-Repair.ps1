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
    Assert-Status Apply Repaired
    Assert-Status Check ExistingJunction
    Assert-Status Apply ExistingJunction
    if (!(Test-Path -LiteralPath (Join-Path $nominal 'server.mjs'))) { throw 'The junction does not expose the server.' }
    Write-Config '.'
    Assert-Status Check RelativeConfig
    Assert-Status Undo Undone
    Assert-Status Undo NothingToUndo
    Assert-Status Apply RelativeConfig
    if (Test-Path -LiteralPath $nominal) { throw 'Relative config created a junction.' }

    Write-Config $physical
    Assert-Status Check Aligned
    Write-Config $other
    Assert-Status Apply Blocked
    Write-Config $nominal 'unexpected.exe'
    Assert-Status Apply Blocked
    Write-Config $nominal
    [IO.File]::Delete($launcher)
    Assert-Status Apply Blocked
    Set-Content -LiteralPath $launcher -Value '@exit /b 0'

    [void] [IO.Directory]::CreateDirectory($nominal)
    Assert-Status Apply Blocked
    [IO.Directory]::Delete($nominal)
    New-Item -ItemType Junction -Path $nominal -Target $other | Out-Null
    Assert-Status Apply Blocked
    [IO.Directory]::Delete($other)
    Assert-Status Apply Blocked
    [IO.Directory]::Delete($nominal)
    New-Item -ItemType Junction -Path $nominal -Target $physical | Out-Null
    Assert-Status Apply ExistingJunction
    Assert-Status Undo NothingToUndo
    [IO.Directory]::Delete($nominal)

    Assert-Status Apply Repaired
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
    Assert-Status Apply Blocked
    Assert-Status Undo Blocked
    [IO.Directory]::Delete($redirectedParent)

    $physicalParent = Split-Path -Parent $physical
    $savedPhysicalParent = $physicalParent + '-fixture'
    [IO.Directory]::Move($physicalParent, $savedPhysicalParent)
    New-Item -ItemType Junction -Path $physicalParent -Target $savedPhysicalParent | Out-Null
    try {
        Assert-Status Apply Blocked
    } finally {
        [IO.Directory]::Delete($physicalParent)
        [IO.Directory]::Move($savedPhysicalParent, $physicalParent)
    }
    if (!(Test-Path -LiteralPath $serverPath)) { throw 'A test modified the packaged server.' }
    'All Windows junction repair tests passed.'
} finally {
    # Remove links non-recursively before removing the generated fixture tree.
    if ((Get-Item -LiteralPath $redirectedParent -Force -ErrorAction SilentlyContinue).LinkType -eq 'Junction') {
        [IO.Directory]::Delete($redirectedParent)
    }
    if ((Get-Item -LiteralPath $nominal -Force -ErrorAction SilentlyContinue).LinkType -eq 'Junction') {
        [IO.Directory]::Delete($nominal)
    }
    $resolvedBase = Resolve-Path -LiteralPath $base -ErrorAction SilentlyContinue
    $resolvedParent = (Resolve-Path -LiteralPath $FixtureParent).ProviderPath.TrimEnd('\') + '\'
    if ($resolvedBase -and $resolvedBase.ProviderPath.StartsWith($resolvedParent, [StringComparison]::OrdinalIgnoreCase) -and
        (Split-Path -Leaf $resolvedBase.ProviderPath) -match '^repair-fixture-[0-9a-f-]{36}$') {
        Remove-Item -LiteralPath $resolvedBase.ProviderPath -Recurse -Force
    }
}
