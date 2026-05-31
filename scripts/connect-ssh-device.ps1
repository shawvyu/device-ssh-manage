param(
    [Parameter(Mandatory = $true)]
    [string]$Name,
    [string]$RemoteCommand,
    [switch]$Force,
    [string]$JsonPath = "$env:USERPROFILE\.codex\ssh-devices.json",
    [string]$SshConfigPath = "$env:USERPROFILE\.ssh\config",
    [string]$HistoryPath = "$env:USERPROFILE\.codex\ssh-device-history.json"
)

$ErrorActionPreference = "Stop"

function Test-DangerousCommand {
    param([string]$Command)
    if ([string]::IsNullOrWhiteSpace($Command)) { return $false }
    return $Command -match '(?i)(\brm\s+-r|\brm\s+-f|\bmkfs\b|\bdd\s+if=|\bshutdown\b|\breboot\b|\bpoweroff\b|\binit\s+0\b|\bsystemctl\s+(reboot|poweroff|halt)|\biptables\b|\bufw\b|\bfirewall-cmd\b|\bchmod\s+-R\b|\bchown\s+-R\b)'
}

$device = & "$PSScriptRoot\resolve-ssh-device.ps1" -Name $Name -JsonPath $JsonPath -SshConfigPath $SshConfigPath | ConvertFrom-Json

if ((Test-DangerousCommand -Command $RemoteCommand) -and -not $Force) {
    throw "Remote command looks destructive. Ask the user for explicit confirmation, then rerun with -Force."
}

$sshArgs = @($device.sshArgs)
if (-not [string]::IsNullOrWhiteSpace($RemoteCommand)) {
    & ssh @sshArgs $RemoteCommand
} else {
    & ssh @sshArgs
}
$exitCode = $LASTEXITCODE

& "$PSScriptRoot\record-ssh-device-usage.ps1" -Name $device.name -Alias $device.alias -Source $device.source -Command $device.command -HistoryPath $HistoryPath | Out-Null

[ordered]@{
    name = $device.name
    alias = $device.alias
    source = $device.source
    exitCode = $exitCode
    recorded = $true
} | ConvertTo-Json -Depth 4
