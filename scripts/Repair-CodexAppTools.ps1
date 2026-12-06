[CmdletBinding()]
param(
    [ValidateSet('Check', 'Apply', 'Verify', 'Undo')]
    [string] $Mode = 'Check'
)

$ErrorActionPreference = 'Stop'

try {
    Import-Module (Join-Path $PSScriptRoot 'CodexAppToolsRepair.psm1') -ErrorAction Stop
    $result = Invoke-CodexAppToolsRepair -Mode $Mode
} catch {
    $result = [pscustomobject] @{ Status = 'Blocked'; Detail = $_.Exception.Message }
}
$result | ConvertTo-Json -Depth 4
if ($result.Status -eq 'Blocked') { exit 1 }
