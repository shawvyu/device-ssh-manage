param(
    [string]$Name,
    [switch]$List,
    [string]$JsonPath = "$env:USERPROFILE\.codex\ssh-devices.json",
    [string]$SshConfigPath = "$env:USERPROFILE\.ssh\config"
)

$ErrorActionPreference = "Stop"

function ConvertTo-PlainObject {
    param([object]$Value)
    if ($null -eq $Value) { return @{} }
    $map = @{}
    foreach ($property in $Value.PSObject.Properties) {
        $map[$property.Name] = $property.Value
    }
    return $map
}

function ConvertTo-StringArray {
    param([object]$Value)
    if ($null -eq $Value) { return @() }
    if ($Value -is [array]) { return @($Value | ForEach-Object { "$_" }) }
    return @("$Value")
}

function Join-CommandLine {
    param([string[]]$Parts)
    $quoted = foreach ($part in $Parts) {
        if ($part -match '[\s"]') {
            '"' + ($part -replace '"', '\"') + '"'
        } else {
            $part
        }
    }
    return ($quoted -join " ")
}

function Add-Device {
    param(
        [hashtable]$Devices,
        [string]$Name,
        [string]$Alias,
        [string]$Source,
        [string]$Description = "",
        [object]$Raw = $null
    )
    if ([string]::IsNullOrWhiteSpace($Name) -or [string]::IsNullOrWhiteSpace($Alias)) {
        return
    }
    $sshArgs = @($Alias)
    $tags = @()
    $hostValue = ""
    $userValue = ""
    $portValue = ""
    $identityFileValue = ""
    $jumpHostValue = ""
    $command = Join-CommandLine (@("ssh") + $sshArgs)
    if ($null -ne $Raw) {
        $object = ConvertTo-PlainObject $Raw
        if ($object.ContainsKey("tags")) {
            $tags = ConvertTo-StringArray $object["tags"]
        }
        if ($object.ContainsKey("host") -or $object.ContainsKey("hostname")) {
            $hostValue = if ($object.ContainsKey("host")) { $object["host"] } else { $object["hostname"] }
            $userValue = if ($object.ContainsKey("user")) { "$($object['user'])" } else { "" }
            $target = if (-not [string]::IsNullOrWhiteSpace($userValue)) {
                "$userValue@$hostValue"
            } else {
                "$hostValue"
            }
            $sshArgs = @()
            $portValue = if ($object.ContainsKey("port")) { "$($object['port'])" } else { "" }
            if (-not [string]::IsNullOrWhiteSpace($portValue)) {
                $sshArgs += @("-p", $portValue)
            }
            $identityFileValue = if ($object.ContainsKey("identityFile")) { "$($object['identityFile'])" } else { "" }
            if (-not [string]::IsNullOrWhiteSpace($identityFileValue)) {
                $sshArgs += @("-i", $identityFileValue)
            }
            $jumpHostValue = if ($object.ContainsKey("jumpHost")) { "$($object['jumpHost'])" } else { "" }
            if (-not [string]::IsNullOrWhiteSpace($jumpHostValue)) {
                $sshArgs += @("-J", $jumpHostValue)
            }
            $sshArgs += $target
            $command = Join-CommandLine (@("ssh") + $sshArgs)
            $Alias = $target
        }
    }
    $key = $Name.ToLowerInvariant()
    if (-not $Devices.ContainsKey($key)) {
        $Devices[$key] = [ordered]@{
            name = $Name
            alias = $Alias
            source = $Source
            description = $Description
            sourceType = if ($Source -like "*.json") { "json" } else { "ssh-config" }
            host = $hostValue
            user = $userValue
            port = $portValue
            identityFile = $identityFileValue
            jumpHost = $jumpHostValue
            tags = $tags
            sshArgs = $sshArgs
            command = $command
        }
    }
}

function Read-JsonDevices {
    param([string]$Path)
    $devices = @{}
    if (-not (Test-Path -LiteralPath $Path)) { return $devices }

    $json = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json
    if ($json.PSObject.Properties.Name -contains "devices") {
        foreach ($item in @($json.devices)) {
            $alias = if ($item.alias) { $item.alias } elseif ($item.host) { $item.host } elseif ($item.hostname) { $item.hostname } else { $item.name }
            Add-Device -Devices $devices -Name $item.name -Alias $alias -Source $Path -Description $item.description -Raw $item
        }
        return $devices
    }

    foreach ($property in $json.PSObject.Properties) {
        $value = $property.Value
        if ($value -is [string]) {
            Add-Device -Devices $devices -Name $property.Name -Alias $value -Source $Path
        } else {
            $object = ConvertTo-PlainObject $value
            $alias = if ($object.ContainsKey("alias")) { $object["alias"] } elseif ($object.ContainsKey("host")) { $object["host"] } elseif ($object.ContainsKey("hostname")) { $object["hostname"] } else { $property.Name }
            $description = if ($object.ContainsKey("description")) { $object["description"] } else { "" }
            Add-Device -Devices $devices -Name $property.Name -Alias $alias -Source $Path -Description $description -Raw $value
        }
    }
    return $devices
}

function Read-SshConfigHosts {
    param([string]$Path)
    $devices = @{}
    if (-not (Test-Path -LiteralPath $Path)) { return $devices }

    foreach ($line in Get-Content -LiteralPath $Path) {
        $trimmed = $line.Trim()
        if ($trimmed -match '^(?i)Host\s+(.+)$') {
            foreach ($hostName in ($Matches[1] -split '\s+')) {
                if ($hostName -and $hostName -notmatch '[*?]') {
                    Add-Device -Devices $devices -Name $hostName -Alias $hostName -Source $Path
                }
            }
        }
    }
    return $devices
}

$all = @{}
foreach ($deviceSet in @((Read-SshConfigHosts -Path $SshConfigPath), (Read-JsonDevices -Path $JsonPath))) {
    foreach ($key in $deviceSet.Keys) {
        $all[$key] = $deviceSet[$key]
    }
}

if ($List) {
    $all.Values | Sort-Object name | ConvertTo-Json -Depth 4
    exit 0
}

if ([string]::IsNullOrWhiteSpace($Name)) {
    throw "Pass -Name <device-name> or -List."
}

$lookup = $Name.ToLowerInvariant()
if ($all.ContainsKey($lookup)) {
    $all[$lookup] | ConvertTo-Json -Depth 4
    exit 0
}

$known = ($all.Values | Sort-Object name | ForEach-Object { $_.name }) -join ", "
if ([string]::IsNullOrWhiteSpace($known)) {
    throw "No SSH devices found. Add aliases to $SshConfigPath or $JsonPath."
}

throw "Unknown SSH device '$Name'. Known devices: $known"
