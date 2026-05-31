param(
    [ValidateSet("Json", "SshConfig")]
    [string]$Type = "Json",
    [string]$Path
)

$ErrorActionPreference = "Stop"

if ([string]::IsNullOrWhiteSpace($Path)) {
    if ($Type -eq "Json") {
        $Path = "$env:USERPROFILE\.codex\ssh-devices.json"
    } else {
        $Path = "$env:USERPROFILE\.ssh\config"
    }
}

$parent = Split-Path -Parent $Path
if (-not [string]::IsNullOrWhiteSpace($parent) -and -not (Test-Path -LiteralPath $parent)) {
    New-Item -ItemType Directory -Path $parent -Force | Out-Null
}

if (-not (Test-Path -LiteralPath $Path)) {
    if ($Type -eq "Json") {
        @'
{
  "devices": []
}
'@ | Set-Content -LiteralPath $Path -Encoding utf8
    } else {
        New-Item -ItemType File -Path $Path -Force | Out-Null
    }
}

[ordered]@{
    type = $Type
    path = $Path
    exists = (Test-Path -LiteralPath $Path)
} | ConvertTo-Json -Depth 3
