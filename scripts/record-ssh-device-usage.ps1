param(
    [Parameter(Mandatory = $true)]
    [string]$Name,
    [string]$Alias,
    [string]$Source,
    [string]$Command,
    [string]$HistoryPath = "$env:USERPROFILE\.codex\ssh-device-history.json"
)

$ErrorActionPreference = "Stop"

$parent = Split-Path -Parent $HistoryPath
if (-not [string]::IsNullOrWhiteSpace($parent) -and -not (Test-Path -LiteralPath $parent)) {
    New-Item -ItemType Directory -Path $parent -Force | Out-Null
}

if (Test-Path -LiteralPath $HistoryPath) {
    $history = Get-Content -LiteralPath $HistoryPath -Raw | ConvertFrom-Json
    if (-not ($history.PSObject.Properties.Name -contains "items")) {
        $history = [pscustomobject]@{ items = @() }
    }
} else {
    $history = [pscustomobject]@{ items = @() }
}

$now = (Get-Date).ToString("o")
$items = @($history.items | Where-Object { $_.name -ne $Name })
$items = @([pscustomobject][ordered]@{
    name = $Name
    alias = $Alias
    source = $Source
    command = $Command
    lastConnectedAt = $now
}) + $items

$history.items = @($items | Select-Object -First 100)
$history | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $HistoryPath -Encoding utf8
$history.items[0] | ConvertTo-Json -Depth 4
