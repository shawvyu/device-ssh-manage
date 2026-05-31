param(
    [Parameter(Position = 0)]
    [string]$Command,
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$Args
)

# Platform entrypoint contract: keep behavior synchronized with ssh_device.sh,
# ssh_device.bash, and ssh_device.zsh whenever commands, flags, outputs, or
# safety checks change.
$ErrorActionPreference = "Stop"

function Read-Option {
    param([string[]]$Items, [string]$Name, [string]$Default = "")
    for ($i = 0; $i -lt $Items.Count; $i++) {
        if ($Items[$i] -eq $Name -and ($i + 1) -lt $Items.Count) {
            return $Items[$i + 1]
        }
    }
    return $Default
}

function Has-Flag {
    param([string[]]$Items, [string]$Name)
    return ($Items -contains $Name)
}

function Remaining-Name {
    param([string[]]$Items)
    for ($i = 0; $i -lt $Items.Count; $i++) {
        if ($Items[$i].StartsWith("-")) {
            if (($i + 1) -lt $Items.Count -and -not $Items[$i + 1].StartsWith("-")) { $i++ }
            continue
        }
        return $Items[$i]
    }
    return ""
}

if ([string]::IsNullOrWhiteSpace($Command)) {
    throw "Pass a command: init, save, resolve, list, test, connect, import, export."
}

switch ($Command) {
    "init" {
        $type = Read-Option $Args "--type" "json"
        $path = Read-Option $Args "--path" ""
        if ($type -eq "ssh-config") { $psType = "SshConfig" } else { $psType = "Json" }
        if ($path) {
            & "$PSScriptRoot\initialize-ssh-device-config.ps1" -Type $psType -Path $path
        } else {
            & "$PSScriptRoot\initialize-ssh-device-config.ps1" -Type $psType
        }
    }
    "save" {
        $type = Read-Option $Args "--type" "json"
        $path = Read-Option $Args "--path" ""
        $psType = if ($type -eq "ssh-config") { "SshConfig" } else { "Json" }
        $params = @{
            Type = $psType
            Name = Read-Option $Args "--name"
            HostName = Read-Option $Args "--host"
            User = Read-Option $Args "--user"
            Port = [int](Read-Option $Args "--port" "22")
            IdentityFile = Read-Option $Args "--identity-file"
            JumpHost = Read-Option $Args "--jump-host"
            Alias = Read-Option $Args "--alias"
            Description = Read-Option $Args "--description"
        }
        if ($path) { $params.Path = $path }
        $tags = @()
        for ($i = 0; $i -lt $Args.Count; $i++) {
            if ($Args[$i] -eq "--tags") {
                for ($j = $i + 1; $j -lt $Args.Count -and -not $Args[$j].StartsWith("-"); $j++) { $tags += $Args[$j] }
            }
        }
        if ($tags.Count -gt 0) { $params.Tags = $tags }
        & "$PSScriptRoot\save-ssh-device.ps1" @params
    }
    "resolve" {
        $json = Read-Option $Args "--json" "$env:USERPROFILE\.codex\ssh-devices.json"
        $sshConfig = Read-Option $Args "--ssh-config" "$env:USERPROFILE\.ssh\config"
        $name = Remaining-Name $Args
        if (Has-Flag $Args "--list") {
            & "$PSScriptRoot\resolve-ssh-device.ps1" -List -JsonPath $json -SshConfigPath $sshConfig
        } else {
            & "$PSScriptRoot\resolve-ssh-device.ps1" -Name $name -JsonPath $json -SshConfigPath $sshConfig
        }
    }
    "list" {
        $params = @{
            JsonPath = Read-Option $Args "--json" "$env:USERPROFILE\.codex\ssh-devices.json"
            SshConfigPath = Read-Option $Args "--ssh-config" "$env:USERPROFILE\.ssh\config"
            HistoryPath = Read-Option $Args "--history" "$env:USERPROFILE\.codex\ssh-device-history.json"
            Query = Read-Option $Args "--query"
            Tag = Read-Option $Args "--tag"
        }
        if (Has-Flag $Args "--recent") { $params.Recent = $true }
        & "$PSScriptRoot\list-ssh-devices.ps1" @params
    }
    "test" {
        $name = Remaining-Name $Args
        & "$PSScriptRoot\test-ssh-device.ps1" -Name $name -JsonPath (Read-Option $Args "--json" "$env:USERPROFILE\.codex\ssh-devices.json") -SshConfigPath (Read-Option $Args "--ssh-config" "$env:USERPROFILE\.ssh\config")
    }
    "connect" {
        $name = Remaining-Name $Args
        $params = @{
            Name = $name
            JsonPath = Read-Option $Args "--json" "$env:USERPROFILE\.codex\ssh-devices.json"
            SshConfigPath = Read-Option $Args "--ssh-config" "$env:USERPROFILE\.ssh\config"
            HistoryPath = Read-Option $Args "--history" "$env:USERPROFILE\.codex\ssh-device-history.json"
            RemoteCommand = Read-Option $Args "--remote-command"
        }
        if (Has-Flag $Args "--force") { $params.Force = $true }
        & "$PSScriptRoot\connect-ssh-device.ps1" @params
    }
    "import" {
        & "$PSScriptRoot\import-ssh-config-hosts.ps1" -SshConfigPath (Read-Option $Args "--ssh-config" "$env:USERPROFILE\.ssh\config") -JsonPath (Read-Option $Args "--json" "$env:USERPROFILE\.codex\ssh-devices.json")
    }
    "export" {
        & "$PSScriptRoot\export-ssh-devices.ps1" -JsonPath (Read-Option $Args "--json" "$env:USERPROFILE\.codex\ssh-devices.json") -OutputPath (Read-Option $Args "--output" "$env:USERPROFILE\.ssh\codex-devices.config")
    }
    default {
        throw "Unknown command '$Command'."
    }
}
