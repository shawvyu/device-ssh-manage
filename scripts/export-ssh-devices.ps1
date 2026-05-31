param(
    [string]$JsonPath = "$env:USERPROFILE\.codex\ssh-devices.json",
    [string]$OutputPath = "$env:USERPROFILE\.ssh\codex-devices.config"
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path -LiteralPath $JsonPath)) {
    throw "JSON device config not found: $JsonPath"
}

$json = Get-Content -LiteralPath $JsonPath -Raw | ConvertFrom-Json
if (-not ($json.PSObject.Properties.Name -contains "devices")) {
    throw "JSON config must contain a devices array."
}

$parent = Split-Path -Parent $OutputPath
if (-not [string]::IsNullOrWhiteSpace($parent) -and -not (Test-Path -LiteralPath $parent)) {
    New-Item -ItemType Directory -Path $parent -Force | Out-Null
}

$lines = @("# Generated from $JsonPath")
foreach ($device in @($json.devices)) {
    $alias = if ($device.alias) { $device.alias } else { $device.name }
    $hostName = if ($device.host) { $device.host } elseif ($device.hostname) { $device.hostname } else { $null }
    if ([string]::IsNullOrWhiteSpace($alias) -or [string]::IsNullOrWhiteSpace($hostName)) {
        continue
    }
    $lines += ""
    $lines += "Host $alias"
    $lines += "  HostName $hostName"
    if ($device.user) { $lines += "  User $($device.user)" }
    if ($device.port) { $lines += "  Port $($device.port)" }
    if ($device.identityFile) { $lines += "  IdentityFile $($device.identityFile)" }
    if ($device.jumpHost) { $lines += "  ProxyJump $($device.jumpHost)" }
}

$lines | Set-Content -LiteralPath $OutputPath -Encoding utf8

[ordered]@{
    input = $JsonPath
    output = $OutputPath
    exported = (@($json.devices).Count)
} | ConvertTo-Json -Depth 3
