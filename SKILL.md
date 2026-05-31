---
name: ssh-device-connect
description: Manage and connect to locally configured SSH devices by a short device name or alias. Use when the user asks Codex to connect to, inspect, test, list, search, save, tag, import, export, or run commands on a known SSH device, server, NAS, router, development board, VM, or other machine and expects Codex to reuse stored SSH configuration instead of asking for repeated host/user/port/key details.
---

# SSH Device Connect

Use the user's local SSH device registry and OpenSSH to manage device connections with minimal repeated prompting.

## Defaults

- Prefer the native platform entrypoint. Do not require Python.
- On Windows use `scripts/ssh_device.ps1`.
- On Linux or generic POSIX environments use `scripts/ssh_device.sh`.
- On bash-first environments use `scripts/ssh_device.bash`.
- On zsh-first environments, including macOS defaults, use `scripts/ssh_device.zsh`.
- Keep `scripts/ssh_device.py` as an optional reference implementation and fallback when Python is available.
- Resolve devices with the platform entrypoint `resolve` command.
- Connect through the platform entrypoint `connect` command when possible so usage is recorded and dangerous commands are checked.
- Look for device definitions in this order:
  1. `~/.codex/ssh-devices.json`
  2. `~/.ssh/config`
- Store recent usage in `~/.codex/ssh-device-history.json`.
- If no configuration exists, ask the user where to initialize it. Recommend `~/.codex/ssh-devices.json` by default, but offer `~/.ssh/config` when they prefer standard OpenSSH config.
- Never ask for host, username, port, identity file, jump host, or tags if a matching device is already configured.
- When the user provides connection details for a new SSH device, ask whether to save them for future use.
- Never store or request plaintext passwords, passphrases, one-time codes, or private key contents.

## Maintenance Rule

This skill intentionally maintains four native platform entrypoints:

- `scripts/ssh_device.ps1`
- `scripts/ssh_device.sh`
- `scripts/ssh_device.bash`
- `scripts/ssh_device.zsh`

Whenever changing behavior, flags, output fields, safety checks, or command names in any one of these files, inspect and update the other three platform entrypoints in the same change. Do not leave a platform silently behind. After updating platform behavior, update this `SKILL.md` and rerun validation.

## Configuration

Recommended JSON config:

```json
{
  "devices": [
    {
      "name": "home-nas",
      "alias": "nas",
      "host": "192.168.1.10",
      "user": "admin",
      "port": 22,
      "identityFile": "~/.ssh/id_ed25519",
      "jumpHost": "bastion",
      "tags": ["home", "nas"],
      "description": "Home NAS"
    }
  ]
}
```

Standard SSH config aliases also work:

```sshconfig
Host nas
  HostName 192.168.1.10
  User admin
  Port 22
  IdentityFile ~/.ssh/id_ed25519
```

## Entrypoint

Choose the command based on the current OS and shell.

Windows PowerShell:

```powershell
& "$env:USERPROFILE\.codex\skills\ssh-device-connect\scripts\ssh_device.ps1"
```

Linux POSIX shell:

```bash
sh ~/.codex/skills/ssh-device-connect/scripts/ssh_device.sh
```

bash:

```bash
bash ~/.codex/skills/ssh-device-connect/scripts/ssh_device.bash
```

zsh or macOS default shell:

```bash
zsh ~/.codex/skills/ssh-device-connect/scripts/ssh_device.zsh
```

Optional Python fallback:

```powershell
python "$env:USERPROFILE\.codex\skills\ssh-device-connect\scripts\ssh_device.py"
```

## Initialization

When no device config exists or the user asks to set up SSH device management:

```bash
sh ~/.codex/skills/ssh-device-connect/scripts/ssh_device.sh init --type json
```

Use `--type ssh-config` if the user chooses `~/.ssh/config`. Use `--path "<path>"` for a custom location.

Do not silently create config on first use. The user should choose the storage location once.

## Listing and Search

List all devices:

```powershell
& "$env:USERPROFILE\.codex\skills\ssh-device-connect\scripts\ssh_device.ps1" list
```

Search by name, alias, or description:

```bash
sh ~/.codex/skills/ssh-device-connect/scripts/ssh_device.sh list --query nas
```

Filter by tag:

```bash
sh ~/.codex/skills/ssh-device-connect/scripts/ssh_device.sh list --tag home
```

Show recently used first:

```bash
sh ~/.codex/skills/ssh-device-connect/scripts/ssh_device.sh list --recent
```

## Resolve, Test, Connect

Resolve a device:

```bash
sh ~/.codex/skills/ssh-device-connect/scripts/ssh_device.sh resolve home-nas
```

Test before saving or before a risky operation:

```bash
sh ~/.codex/skills/ssh-device-connect/scripts/ssh_device.sh test home-nas
```

Connect and record recent usage:

```bash
sh ~/.codex/skills/ssh-device-connect/scripts/ssh_device.sh connect home-nas
```

Run a remote command:

```bash
sh ~/.codex/skills/ssh-device-connect/scripts/ssh_device.sh connect home-nas --remote-command "df -h"
```

Prefer read-only inspection commands unless the user explicitly asks for a change.

## Saving New Devices

If the user gives enough information to connect to a new device, ask whether to save it. If possible, test the connection before saving.

Minimum fields:

- `name`: friendly device name, such as `nas`
- `host`: hostname or IP address

Optional fields:

- `user`
- `port`
- `identityFile`
- `jumpHost`
- `tags`
- `description`

Save to JSON:

```bash
sh ~/.codex/skills/ssh-device-connect/scripts/ssh_device.sh save --type json --name home-nas --host 192.168.1.10 --user admin --port 22 --tags home nas
```

Save to OpenSSH config:

```bash
sh ~/.codex/skills/ssh-device-connect/scripts/ssh_device.sh save --type ssh-config --name home-nas --host 192.168.1.10 --user admin --port 22
```

Never save secrets.

## Safety Rules

- Treat remote commands as operations on the user's machine or device.
- Ask for explicit confirmation before running destructive commands such as recursive delete, reboot, shutdown, disk formatting, firewall changes, or recursive ownership/permission changes.
- The platform entrypoint `connect` command blocks common destructive patterns unless `--force` is passed. Only pass `--force` after explicit user confirmation.
- For first-time host verification prompts, accept only when the requested host or alias is clear from the user's intent.
- For long-running interactive sessions, explain that targeted SSH commands are more reliable than maintaining a fully interactive shell.

## Import and Export

Import existing `~/.ssh/config` hosts into JSON:

```bash
sh ~/.codex/skills/ssh-device-connect/scripts/ssh_device.sh import
```

Export JSON devices to an OpenSSH include file:

```bash
sh ~/.codex/skills/ssh-device-connect/scripts/ssh_device.sh export
```

The default export path is `~/.ssh/codex-devices.config`. The user can include it from `~/.ssh/config` with:

```sshconfig
Include ~/.ssh/codex-devices.config
```

## Examples

User: "connect to nas"

Action:

```bash
sh ~/.codex/skills/ssh-device-connect/scripts/ssh_device.sh connect nas
```

User: "check disk usage on home-nas"

Action:

```bash
sh ~/.codex/skills/ssh-device-connect/scripts/ssh_device.sh connect home-nas --remote-command "df -h"
```

User: "connect to 192.168.1.10 as admin"

Action:

```powershell
ssh admin@192.168.1.10
```

Then ask whether to save it as a named device.
