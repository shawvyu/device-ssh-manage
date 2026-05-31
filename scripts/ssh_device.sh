#!/bin/sh
# Platform entrypoint contract: keep behavior synchronized with ssh_device.ps1,
# ssh_device.bash, and ssh_device.zsh whenever commands, flags, outputs, or
# safety checks change.
set -eu

json_path="$HOME/.codex/ssh-devices.json"
ssh_config_path="$HOME/.ssh/config"
history_path="$HOME/.codex/ssh-device-history.json"

die() { printf '%s\n' "$*" >&2; exit 1; }
json_escape() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }
ensure_parent() { dir=$(dirname "$1"); [ -d "$dir" ] || mkdir -p "$dir"; }

get_opt() {
  name="$1"; default="$2"; shift 2
  while [ "$#" -gt 0 ]; do
    case "$1" in
      "$name") [ "$#" -gt 1 ] && { printf '%s' "$2"; return; } ;;
    esac
    shift
  done
  printf '%s' "$default"
}

has_flag() {
  name="$1"; shift
  while [ "$#" -gt 0 ]; do [ "$1" = "$name" ] && return 0; shift; done
  return 1
}

first_arg() {
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --*) shift; [ "$#" -gt 0 ] && shift || true ;;
      *) printf '%s' "$1"; return ;;
    esac
  done
}

read_json_devices() {
  file="$1"
  [ -f "$file" ] || return 0
  awk -v src="$file" '
    function trim(s){gsub(/^[ |\r\n]+|[ |\r\n]+$/,"",s); return s}
    function val(line){sub(/^[^:]*:[ |]*/,"",line); sub(/,?[ |]*$/,"",line); gsub(/^"|"$/,"",line); return line}
    function emit(){
      if(name=="") return
      if(alias=="") alias=name
      target=alias; cmd="ssh " alias
      if(host!=""){
        target=(user!="" ? user "@" host : host)
        cmd="ssh"
        if(port!="") cmd=cmd " -p " port
        if(identity!="") cmd=cmd " -i " identity
        if(jump!="") cmd=cmd " -J " jump
        cmd=cmd " " target
      }
      printf "%s|%s|%s|%s|%s|%s|%s|%s|%s|%s\n", name,target,src,desc,host,user,port,identity,jump,cmd
    }
    /\{/ {inobj=1; name=alias=host=user=port=identity=jump=desc=""}
    inobj && /"name"[ |]*:/ {name=val($0)}
    inobj && /"alias"[ |]*:/ {alias=val($0)}
    inobj && /"host"[ |]*:/ {host=val($0)}
    inobj && /"hostname"[ |]*:/ {host=val($0)}
    inobj && /"user"[ |]*:/ {user=val($0)}
    inobj && /"port"[ |]*:/ {port=val($0)}
    inobj && /"identityFile"[ |]*:/ {identity=val($0)}
    inobj && /"jumpHost"[ |]*:/ {jump=val($0)}
    inobj && /"description"[ |]*:/ {desc=val($0)}
    inobj && /\}/ {emit(); inobj=0}
  ' "$file"
}

read_ssh_config_devices() {
  file="$1"
  [ -f "$file" ] || return 0
  awk -v src="$file" 'BEGIN{IGNORECASE=1} /^[ |]*Host[ |]+/ {
    for(i=2;i<=NF;i++) if($i !~ /[*?]/) printf "%s|%s|%s|||||||ssh %s\n",$i,$i,src,$i
  }' "$file"
}

all_devices() {
  read_ssh_config_devices "$ssh_config_path"
  read_json_devices "$json_path"
}

print_device_json() {
  IFS='|' read -r name alias source desc host user port identity jump cmd
  printf '{\n'
  printf '  "name": "%s",\n' "$(json_escape "$name")"
  printf '  "alias": "%s",\n' "$(json_escape "$alias")"
  printf '  "source": "%s",\n' "$(json_escape "$source")"
  printf '  "description": "%s",\n' "$(json_escape "$desc")"
  printf '  "sourceType": "%s",\n' "$(case "$source" in *.json) printf json;; *) printf ssh-config;; esac)"
  printf '  "host": "%s",\n' "$(json_escape "$host")"
  printf '  "user": "%s",\n' "$(json_escape "$user")"
  printf '  "port": "%s",\n' "$(json_escape "$port")"
  printf '  "identityFile": "%s",\n' "$(json_escape "$identity")"
  printf '  "jumpHost": "%s",\n' "$(json_escape "$jump")"
  printf '  "tags": [],\n'
  printf '  "sshArgs": [],\n'
  printf '  "command": "%s"\n' "$(json_escape "$cmd")"
  printf '}\n'
}

resolve_device_line() {
  wanted="$1"
  all_devices | awk -F '|' -v wanted="$wanted" 'tolower($1)==tolower(wanted) || tolower($2)==tolower(wanted){print; found=1; exit} END{if(!found) exit 1}'
}

cmd_init() {
  type=$(get_opt --type json "$@"); path=$(get_opt --path "" "$@")
  [ -n "$path" ] || { [ "$type" = "ssh-config" ] && path="$ssh_config_path" || path="$json_path"; }
  ensure_parent "$path"
  if [ ! -f "$path" ]; then
    [ "$type" = "ssh-config" ] && : > "$path" || printf '{\n  "devices": []\n}\n' > "$path"
  fi
  printf '{"type":"%s","path":"%s","exists":true}\n' "$(json_escape "$type")" "$(json_escape "$path")"
}

cmd_save() {
  type=$(get_opt --type json "$@"); path=$(get_opt --path "" "$@")
  name=$(get_opt --name "" "$@"); host=$(get_opt --host "" "$@"); user=$(get_opt --user "" "$@")
  port=$(get_opt --port 22 "$@"); alias=$(get_opt --alias "$name" "$@")
  identity=$(get_opt --identity-file "" "$@"); jump=$(get_opt --jump-host "" "$@"); desc=$(get_opt --description "" "$@")
  [ -n "$name" ] || die "Missing --name"; [ -n "$host" ] || die "Missing --host"
  [ -n "$path" ] || { [ "$type" = "ssh-config" ] && path="$ssh_config_path" || path="$json_path"; }
  ensure_parent "$path"
  if [ "$type" = "ssh-config" ]; then
    touch "$path"
    grep -Eq "^[[:space:]]*Host[[:space:]].*(^|[[:space:]])$alias($|[[:space:]])" "$path" && die "Host alias already exists: $alias"
    {
      printf '\nHost %s\n  HostName %s\n' "$alias" "$host"
      [ -n "$user" ] && printf '  User %s\n' "$user"
      [ "$port" != "22" ] && printf '  Port %s\n' "$port"
      [ -n "$identity" ] && printf '  IdentityFile %s\n' "$identity"
      [ -n "$jump" ] && printf '  ProxyJump %s\n' "$jump"
    } >> "$path"
  else
    [ -f "$path" ] || printf '{\n  "devices": []\n}\n' > "$path"
    tmp="${path}.tmp.$$"
    existing="${path}.existing.$$"
    read_json_devices "$path" > "$existing" || true
    awk -F '|' -v name="$name" 'tolower($1)==tolower(name){found=1} END{exit found ? 2 : 0}' "$existing" || { rm -f "$tmp" "$existing"; die "Device already exists: $name"; }
    {
      printf '{\n  "devices": [\n'
      first=1
      while IFS='|' read -r old_name old_alias _ old_desc old_host old_user old_port old_identity old_jump _; do
        [ -n "$old_name" ] || continue
        [ "$first" = 1 ] || printf ',\n'
        first=0
        printf '    {\n'
        printf '      "name": "%s",\n' "$(json_escape "$old_name")"
        printf '      "alias": "%s"' "$(json_escape "$old_alias")"
        [ -n "$old_host" ] && printf ',\n      "host": "%s"' "$(json_escape "$old_host")"
        [ -n "$old_user" ] && printf ',\n      "user": "%s"' "$(json_escape "$old_user")"
        [ -n "$old_port" ] && printf ',\n      "port": %s' "$old_port"
        [ -n "$old_identity" ] && printf ',\n      "identityFile": "%s"' "$(json_escape "$old_identity")"
        [ -n "$old_jump" ] && printf ',\n      "jumpHost": "%s"' "$(json_escape "$old_jump")"
        [ -n "$old_desc" ] && printf ',\n      "description": "%s"' "$(json_escape "$old_desc")"
        printf '\n    }'
      done < "$existing"
      [ "$first" = 1 ] || printf ',\n'
      printf '    {\n'
      printf '      "name": "%s",\n' "$(json_escape "$name")"
      printf '      "alias": "%s",\n' "$(json_escape "$alias")"
      printf '      "host": "%s"' "$(json_escape "$host")"
      [ -n "$user" ] && printf ',\n      "user": "%s"' "$(json_escape "$user")"
      [ "$port" != "22" ] && printf ',\n      "port": %s' "$port"
      [ -n "$identity" ] && printf ',\n      "identityFile": "%s"' "$(json_escape "$identity")"
      [ -n "$jump" ] && printf ',\n      "jumpHost": "%s"' "$(json_escape "$jump")"
      [ -n "$desc" ] && printf ',\n      "description": "%s"' "$(json_escape "$desc")"
      printf '\n    }\n'
      printf '  ]\n}\n'
    } > "$tmp"
    rm -f "$existing"
    mv "$tmp" "$path"
  fi
  printf '{"name":"%s","alias":"%s","host":"%s","type":"%s","path":"%s"}\n' "$(json_escape "$name")" "$(json_escape "$alias")" "$(json_escape "$host")" "$(json_escape "$type")" "$(json_escape "$path")"
}

cmd_resolve() {
  json_path=$(get_opt --json "$json_path" "$@"); ssh_config_path=$(get_opt --ssh-config "$ssh_config_path" "$@")
  if has_flag --list "$@"; then
    printf '[\n'; first=1
    all_devices | while IFS= read -r line; do [ "$first" = 1 ] || printf ',\n'; first=0; printf '%s\n' "$line" | print_device_json; done
    printf ']\n'
    return
  fi
  name=$(first_arg "$@"); [ -n "$name" ] || die "Pass a device name or --list."
  line=$(resolve_device_line "$name") || die "Unknown SSH device: $name"
  printf '%s\n' "$line" | print_device_json
}

cmd_list() { cmd_resolve --list "$@"; }

dangerous() { printf '%s' "$1" | grep -Eiq '(^|[ ;|&])(rm[[:space:]]+-r|rm[[:space:]]+-f|mkfs|dd[[:space:]]+if=|shutdown|reboot|poweroff|iptables|ufw|firewall-cmd|chmod[[:space:]]+-R|chown[[:space:]]+-R)'; }

cmd_connect() {
  json_path=$(get_opt --json "$json_path" "$@"); ssh_config_path=$(get_opt --ssh-config "$ssh_config_path" "$@"); remote=$(get_opt --remote-command "" "$@")
  name=$(first_arg "$@"); [ -n "$name" ] || die "Pass device name."
  dangerous "$remote" && ! has_flag --force "$@" && die "Remote command looks destructive. Ask for confirmation, then rerun with --force."
  line=$(resolve_device_line "$name") || die "Unknown SSH device: $name"
  IFS='|' read -r _ alias _ _ _ _ _ _ _ cmd <<EOF
$line
EOF
  [ -n "$remote" ] && eval "$cmd \"\$remote\"" || eval "$cmd"
}

cmd_test() {
  json_path=$(get_opt --json "$json_path" "$@"); ssh_config_path=$(get_opt --ssh-config "$ssh_config_path" "$@"); name=$(first_arg "$@")
  line=$(resolve_device_line "$name") || die "Unknown SSH device: $name"
  IFS='|' read -r dev alias source _ _ _ _ _ _ cmd <<EOF
$line
EOF
  ssh_tail=${cmd#ssh }
  eval "ssh -o BatchMode=yes -o StrictHostKeyChecking=accept-new $ssh_tail exit"
  code=$?
  printf '{"name":"%s","alias":"%s","source":"%s","ok":%s,"exitCode":%s}\n' "$(json_escape "$dev")" "$(json_escape "$alias")" "$(json_escape "$source")" "$([ "$code" = 0 ] && printf true || printf false)" "$code"
}

cmd_export() {
  json_path=$(get_opt --json "$json_path" "$@"); output=$(get_opt --output "$HOME/.ssh/codex-devices.config" "$@")
  ensure_parent "$output"; : > "$output"
  printf '# Generated from %s\n' "$json_path" >> "$output"
  read_json_devices "$json_path" | while IFS='|' read -r name alias _ _ host user port identity jump _; do
    [ -n "$host" ] || continue
    printf '\nHost %s\n  HostName %s\n' "$name" "$host" >> "$output"
    [ -n "$user" ] && printf '  User %s\n' "$user" >> "$output"
    [ -n "$port" ] && printf '  Port %s\n' "$port" >> "$output"
    [ -n "$identity" ] && printf '  IdentityFile %s\n' "$identity" >> "$output"
    [ -n "$jump" ] && printf '  ProxyJump %s\n' "$jump" >> "$output"
  done
  printf '{"input":"%s","output":"%s"}\n' "$(json_escape "$json_path")" "$(json_escape "$output")"
}

cmd_import() {
  ssh_config_path=$(get_opt --ssh-config "$ssh_config_path" "$@"); json_path=$(get_opt --json "$json_path" "$@")
  [ -f "$ssh_config_path" ] || die "SSH config not found: $ssh_config_path"
  [ -f "$json_path" ] || printf '{\n  "devices": []\n}\n' > "$json_path"
  read_ssh_config_devices "$ssh_config_path" | while IFS='|' read -r name alias _ _ _ _ _ _ _ _; do
    cmd_save --type json --path "$json_path" --name "$name" --host "$alias" >/dev/null || true
  done
  printf '{"input":"%s","output":"%s"}\n' "$(json_escape "$ssh_config_path")" "$(json_escape "$json_path")"
}

cmd="${1:-}"; [ "$#" -gt 0 ] && shift || true
case "$cmd" in
  init) cmd_init "$@" ;;
  save) cmd_save "$@" ;;
  resolve) cmd_resolve "$@" ;;
  list) cmd_list "$@" ;;
  test) cmd_test "$@" ;;
  connect) cmd_connect "$@" ;;
  export) cmd_export "$@" ;;
  import) cmd_import "$@" ;;
  *) die "Pass a command: init, save, resolve, list, test, connect, import, export." ;;
esac

