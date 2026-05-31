param(
    [Parameter(Mandatory = $true)]
    [string]$Name,
    [Parameter(Mandatory = $true)]
    [string]$HostName,
    [string]$User,
    [int]$Port = 22,
    [string]$IdentityFile,
    [string]$JumpHost,
    [string]$Alias,
    [string]$Description,
    [string[]]$Tags,
    [ValidateSet("Json", "SshConfig")]
    [string]$Type = "Json",
    [string]$Path
)

$ErrorActionPreference = "Stop"

if ([string]::IsNullOrWhiteSpace($Alias)) {
    $Alias = $Name
}
if ([string]::IsNullOrWhiteSpace($Path)) {
    if ($Type -eq "Json") {
        $Path = "$env:USERPROFILE\.codex\ssh-devices.json"
    } else {
        $Path = "$env:USERPROFILE\.ssh\config"
    }
}

& "$PSScriptRoot\initialize-ssh-device-config.ps1" -Type $Type -Path $Path | Out-Null

if ($Type -eq "SshConfig") {
    $existing = Get-Content -LiteralPath $Path -Raw
    if ($existing -match "(?m)^\s*Host\s+.*\b$([regex]::Escape($Alias))\b") {
        throw "Host alias '$Alias' already exists in $Path. Edit it manually or choose another alias."
    }
    $lines = @(
        "",
        "Host $Alias",
        "  HostName $HostName"
    )
    if (-not [string]::IsNullOrWhiteSpace($User)) { $lines += "  User $User" }
    if ($Port -and $Port -ne 22) { $lines += "  Port $Port" }
    if (-not [string]::IsNullOrWhiteSpace($IdentityFile)) { $lines += "  IdentityFile $IdentityFile" }
    if (-not [string]::IsNullOrWhiteSpace($JumpHost)) { $lines += "  ProxyJump $JumpHost" }
    Add-Content -LiteralPath $Path -Value ($lines -join [Environment]::NewLine) -Encoding utf8
} else {
    $json = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json
    if (-not ($json.PSObject.Properties.Name -contains "devices")) {
        $json = [pscustomobject]@{ devices = @() }
    }
    foreach ($item in @($json.devices)) {
        if ($item.name -eq $Name -or $item.alias -eq $Alias) {
            throw "Device name '$Name' or alias '$Alias' already exists in $Path. Edit it manually or choose another name."
        }
    }
    $device = [ordered]@{
        name = $Name
        alias = $Alias
        host = $HostName
    }
    if (-not [string]::IsNullOrWhiteSpace($User)) { $device.user = $User }
    if ($Port -and $Port -ne 22) { $device.port = $Port }
    if (-not [string]::IsNullOrWhiteSpace($IdentityFile)) { $device.identityFile = $IdentityFile }
    if (-not [string]::IsNullOrWhiteSpace($JumpHost)) { $device.jumpHost = $JumpHost }
    if (-not [string]::IsNullOrWhiteSpace($Description)) { $device.description = $Description }
    if ($Tags -and $Tags.Count -gt 0) { $device.tags = @($Tags) }
    $json.devices = @($json.devices) + ([pscustomobject]$device)
    $json | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $Path -Encoding utf8
}

[ordered]@{
    name = $Name
    alias = $Alias
    host = $HostName
    type = $Type
    path = $Path
} | ConvertTo-Json -Depth 3
