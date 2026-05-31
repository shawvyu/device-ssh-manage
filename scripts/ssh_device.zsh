#!/usr/bin/env zsh
# Platform entrypoint contract: keep behavior synchronized with ssh_device.ps1,
# ssh_device.bash, and ssh_device.sh whenever commands, flags, outputs, or
# safety checks change.
SCRIPT_DIR="${0:A:h}"
exec sh "$SCRIPT_DIR/ssh_device.sh" "$@"
