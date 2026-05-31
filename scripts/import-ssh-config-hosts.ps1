param(
    [string]$SshConfigPath = "$env:USERPROFILE\.ssh\config",
    [string]$JsonPath = "$env:USERPROFILE\.codex\ssh-devices.json",
    [switch]$IncludeWildcardHosts
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path -LiteralPath $SshConfigPath)) {
    throw "SSH config not found: $SshConfigPath"
}

& "$PSScriptRoot\initialize-ssh-device-config.ps1" -Type Json -Path $JsonPath | Out-Null
$json = Get-Content -LiteralPath $JsonPath -Raw | ConvertFrom-Json
if (-not ($json.PSObject.Properties.Name -contains "devices")) {
    $json = [pscustomobject]@{ devices = @() }
}

$blocks = @()
$current = $null
foreach ($line in Get-Content -LiteralPath $SshConfigPath) {
    $trimmed = $line.Trim()
    if ($trimmed -match '^(?i)Host\s+(.+)$') {
        if ($null -ne $current) { $blocks += $current }
        $current = [ordered]@{ aliases = @($Matches[1] -split '\s+'); values = @{} }
        continue
    }
    if ($null -ne $current -and $trimmed -match '^(\S+)\s+(.+)$') {
        $current.values[$Matches[1].ToLowerInvariant()] = $Matches[2]
    }
}
if ($null -ne $current) { $blocks += $current }

$existing = @{}
foreach ($device in @($json.devices)) {
    if ($device.name) { $existing["$($device.name)".ToLowerInvariant()] = $true }
    if ($device.alias) { $existing["$($device.alias)".ToLowerInvariant()] = $true }
}

$imported = 0
foreach ($block in $blocks) {
    foreach ($alias in @($block.aliases)) {
        if ([string]::IsNullOrWhiteSpace($alias)) { continue }
        if ((-not $IncludeWildcardHosts) -and $alias -match '[*?]') { continue }
        if ($existing.ContainsKey($alias.ToLowerInvariant())) { continue }

        $device = [ordered]@{
            name = $alias
            alias = $alias
        }
        if ($block.values.ContainsKey("hostname")) { $device.host = $block.values["hostname"] }
        if ($block.values.ContainsKey("user")) { $device.user = $block.values["user"] }
        if ($block.values.ContainsKey("port")) { $device.port = [int]$block.values["port"] }
        if ($block.values.ContainsKey("identityfile")) { $device.identityFile = $block.values["identityfile"] }
        if ($block.values.ContainsKey("proxyjump")) { $device.jumpHost = $block.values["proxyjump"] }
        $device.description = "Imported from $SshConfigPath"

        $json.devices = @($json.devices) + ([pscustomobject]$device)
        $existing[$alias.ToLowerInvariant()] = $true
        $imported += 1
    }
}

$json | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $JsonPath -Encoding utf8

[ordered]@{
    input = $SshConfigPath
    output = $JsonPath
    imported = $imported
} | ConvertTo-Json -Depth 3
