param(
    [Parameter(Mandatory = $true)]
    [string]$Name,
    [int]$TimeoutSeconds = 8,
    [string]$JsonPath = "$env:USERPROFILE\.codex\ssh-devices.json",
    [string]$SshConfigPath = "$env:USERPROFILE\.ssh\config"
)

$ErrorActionPreference = "Stop"

$device = & "$PSScriptRoot\resolve-ssh-device.ps1" -Name $Name -JsonPath $JsonPath -SshConfigPath $SshConfigPath | ConvertFrom-Json
$args = @("-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=accept-new", "-o", "ConnectTimeout=$TimeoutSeconds") + @($device.sshArgs) + @("exit")

& ssh @args
$exitCode = $LASTEXITCODE

[ordered]@{
    name = $device.name
    alias = $device.alias
    source = $device.source
    ok = ($exitCode -eq 0)
    exitCode = $exitCode
} | ConvertTo-Json -Depth 4
