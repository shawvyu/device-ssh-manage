param(
    [string]$Query,
    [string]$Tag,
    [switch]$Recent,
    [string]$JsonPath = "$env:USERPROFILE\.codex\ssh-devices.json",
    [string]$SshConfigPath = "$env:USERPROFILE\.ssh\config",
    [string]$HistoryPath = "$env:USERPROFILE\.codex\ssh-device-history.json"
)

$ErrorActionPreference = "Stop"

$devices = @(& "$PSScriptRoot\resolve-ssh-device.ps1" -List -JsonPath $JsonPath -SshConfigPath $SshConfigPath | ConvertFrom-Json)
$historyItems = @()
if (Test-Path -LiteralPath $HistoryPath) {
    $history = Get-Content -LiteralPath $HistoryPath -Raw | ConvertFrom-Json
    if ($history.PSObject.Properties.Name -contains "items") {
        $historyItems = @($history.items)
    }
}

$lastByName = @{}
foreach ($item in $historyItems) {
    if (-not $lastByName.ContainsKey($item.name)) {
        $lastByName[$item.name] = $item.lastConnectedAt
    }
}

$result = foreach ($device in $devices) {
    $lastConnectedAt = if ($lastByName.ContainsKey($device.name)) { $lastByName[$device.name] } else { $null }
    $device | Add-Member -NotePropertyName lastConnectedAt -NotePropertyValue $lastConnectedAt -Force -PassThru
}

if (-not [string]::IsNullOrWhiteSpace($Query)) {
    $q = $Query.ToLowerInvariant()
    $result = @($result | Where-Object {
        $_.name.ToLowerInvariant().Contains($q) -or
        $_.alias.ToLowerInvariant().Contains($q) -or
        ($_.description -and $_.description.ToLowerInvariant().Contains($q))
    })
}

if (-not [string]::IsNullOrWhiteSpace($Tag)) {
    $tagValue = $Tag.ToLowerInvariant()
    $result = @($result | Where-Object {
        @($_.tags | ForEach-Object { "$_".ToLowerInvariant() }) -contains $tagValue
    })
}

if ($Recent) {
    $result = @($result | Sort-Object @{ Expression = { if ($_.lastConnectedAt) { $_.lastConnectedAt } else { "" } }; Descending = $true }, name)
} else {
    $result = @($result | Sort-Object name)
}

$result | ConvertTo-Json -Depth 6
