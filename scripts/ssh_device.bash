#!/usr/bin/env bash
# Platform entrypoint contract: keep behavior synchronized with ssh_device.ps1,
# ssh_device.sh, and ssh_device.zsh whenever commands, flags, outputs, or
# safety checks change.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
exec sh "$SCRIPT_DIR/ssh_device.sh" "$@"
