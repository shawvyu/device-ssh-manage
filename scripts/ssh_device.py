#!/usr/bin/env python3
import argparse
import json
import os
import re
import shlex
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path


def default_json_path():
    return Path.home() / ".codex" / "ssh-devices.json"


def default_ssh_config_path():
    return Path.home() / ".ssh" / "config"


def default_history_path():
    return Path.home() / ".codex" / "ssh-device-history.json"


def emit(value):
    print(json.dumps(value, indent=2, ensure_ascii=False))


def read_json(path, default):
    path = Path(path).expanduser()
    if not path.exists():
        return default
    text = path.read_text(encoding="utf-8").strip()
    if not text:
        return default
    return json.loads(text)


def write_json(path, value):
    path = Path(path).expanduser()
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def string_list(value):
    if value is None:
        return []
    if isinstance(value, list):
        return [str(item) for item in value]
    return [str(value)]


def quote_cmd(parts):
    return " ".join(shlex.quote(str(part)) for part in parts)


def normalize_device(name, alias, source, description="", raw=None):
    if not name or not alias:
        return None
    raw = raw or {}
    host = raw.get("host") or raw.get("hostname") or ""
    user = str(raw.get("user") or "")
    port = str(raw.get("port") or "")
    identity_file = str(raw.get("identityFile") or "")
    jump_host = str(raw.get("jumpHost") or "")
    tags = string_list(raw.get("tags"))

    if host:
        target = f"{user}@{host}" if user else str(host)
        ssh_args = []
        if port:
            ssh_args.extend(["-p", port])
        if identity_file:
            ssh_args.extend(["-i", identity_file])
        if jump_host:
            ssh_args.extend(["-J", jump_host])
        ssh_args.append(target)
        alias = target
    else:
        ssh_args = [str(alias)]

    source_text = str(source)
    return {
        "name": str(name),
        "alias": str(alias),
        "source": source_text,
        "description": str(description or raw.get("description") or ""),
        "sourceType": "json" if source_text.endswith(".json") else "ssh-config",
        "host": str(host),
        "user": user,
        "port": port,
        "identityFile": identity_file,
        "jumpHost": jump_host,
        "tags": tags,
        "sshArgs": ssh_args,
        "command": quote_cmd(["ssh"] + ssh_args),
    }


def read_json_devices(path):
    path = Path(path).expanduser()
    if not path.exists():
        return {}
    data = read_json(path, {})
    devices = {}
    if isinstance(data, dict) and isinstance(data.get("devices"), list):
        for item in data["devices"]:
            if not isinstance(item, dict):
                continue
            name = item.get("name")
            alias = item.get("alias") or item.get("host") or item.get("hostname") or name
            device = normalize_device(name, alias, path, item.get("description", ""), item)
            if device:
                devices[device["name"].lower()] = device
        return devices

    if isinstance(data, dict):
        for name, value in data.items():
            if isinstance(value, str):
                device = normalize_device(name, value, path)
            elif isinstance(value, dict):
                alias = value.get("alias") or value.get("host") or value.get("hostname") or name
                device = normalize_device(name, alias, path, value.get("description", ""), value)
            else:
                device = None
            if device:
                devices[device["name"].lower()] = device
    return devices


def read_ssh_config_hosts(path):
    path = Path(path).expanduser()
    devices = {}
    if not path.exists():
        return devices
    for line in path.read_text(encoding="utf-8-sig", errors="replace").splitlines():
        match = re.match(r"^\s*Host\s+(.+)$", line, re.IGNORECASE)
        if not match:
            continue
        for host in match.group(1).split():
            if host and "*" not in host and "?" not in host:
                device = normalize_device(host, host, path)
                devices[host.lower()] = device
    return devices


def all_devices(args):
    devices = {}
    for source in (read_ssh_config_hosts(args.ssh_config), read_json_devices(args.json)):
        devices.update(source)
    return devices


def cmd_init(args):
    path = Path(args.path).expanduser() if args.path else (default_json_path() if args.type == "json" else default_ssh_config_path())
    path.parent.mkdir(parents=True, exist_ok=True)
    if not path.exists():
        if args.type == "json":
            write_json(path, {"devices": []})
        else:
            path.write_text("", encoding="utf-8")
    emit({"type": args.type, "path": str(path), "exists": path.exists()})


def cmd_resolve(args):
    devices = all_devices(args)
    if args.list:
        emit(sorted(devices.values(), key=lambda item: item["name"]))
        return
    if not args.name:
        raise SystemExit("Pass a device name or --list.")
    device = devices.get(args.name.lower())
    if device:
        emit(device)
        return
    known = ", ".join(item["name"] for item in sorted(devices.values(), key=lambda x: x["name"]))
    if known:
        raise SystemExit(f"Unknown SSH device '{args.name}'. Known devices: {known}")
    raise SystemExit(f"No SSH devices found. Add aliases to {args.ssh_config} or {args.json}.")


def cmd_save(args):
    path = Path(args.path).expanduser() if args.path else (default_json_path() if args.type == "json" else default_ssh_config_path())
    path.parent.mkdir(parents=True, exist_ok=True)
    alias = args.alias or args.name
    if args.type == "ssh-config":
        existing = path.read_text(encoding="utf-8-sig", errors="replace") if path.exists() else ""
        if re.search(rf"(?m)^\s*Host\s+.*\b{re.escape(alias)}\b", existing):
            raise SystemExit(f"Host alias '{alias}' already exists in {path}.")
        lines = ["", f"Host {alias}", f"  HostName {args.host}"]
        if args.user:
            lines.append(f"  User {args.user}")
        if args.port and args.port != 22:
            lines.append(f"  Port {args.port}")
        if args.identity_file:
            lines.append(f"  IdentityFile {args.identity_file}")
        if args.jump_host:
            lines.append(f"  ProxyJump {args.jump_host}")
        with path.open("a", encoding="utf-8") as handle:
            handle.write("\n".join(lines) + "\n")
    else:
        data = read_json(path, {"devices": []})
        if not isinstance(data, dict) or not isinstance(data.get("devices"), list):
            data = {"devices": []}
        for item in data["devices"]:
            if item.get("name") == args.name or item.get("alias") == alias:
                raise SystemExit(f"Device name '{args.name}' or alias '{alias}' already exists in {path}.")
        device = {"name": args.name, "alias": alias, "host": args.host}
        if args.user:
            device["user"] = args.user
        if args.port and args.port != 22:
            device["port"] = args.port
        if args.identity_file:
            device["identityFile"] = args.identity_file
        if args.jump_host:
            device["jumpHost"] = args.jump_host
        if args.description:
            device["description"] = args.description
        if args.tags:
            device["tags"] = args.tags
        data["devices"].append(device)
        write_json(path, data)
    emit({"name": args.name, "alias": alias, "host": args.host, "type": args.type, "path": str(path)})


def load_history(path):
    data = read_json(path, {"items": []})
    if not isinstance(data, dict) or not isinstance(data.get("items"), list):
        return {"items": []}
    return data


def cmd_record(args):
    entry = record_usage(args.history, args.name, args.alias, args.source, args.command)
    emit(entry)


def record_usage(history_path, name, alias="", source="", command=""):
    path = Path(history_path).expanduser()
    history = load_history(path)
    items = [item for item in history["items"] if item.get("name") != name]
    entry = {
        "name": name,
        "alias": alias or "",
        "source": source or "",
        "command": command or "",
        "lastConnectedAt": datetime.now(timezone.utc).astimezone().isoformat(),
    }
    history["items"] = [entry] + items[:99]
    write_json(path, history)
    return entry


def cmd_list(args):
    devices = list(all_devices(args).values())
    history = load_history(Path(args.history).expanduser())
    recent = {}
    for item in history["items"]:
        recent.setdefault(item.get("name"), item.get("lastConnectedAt"))
    for device in devices:
        device["lastConnectedAt"] = recent.get(device["name"])
    if args.query:
        query = args.query.lower()
        devices = [
            d for d in devices
            if query in d["name"].lower() or query in d["alias"].lower() or query in d["description"].lower()
        ]
    if args.tag:
        tag = args.tag.lower()
        devices = [d for d in devices if tag in [item.lower() for item in d.get("tags", [])]]
    if args.recent:
        devices.sort(key=lambda d: (d.get("lastConnectedAt") or "", d["name"]), reverse=True)
    else:
        devices.sort(key=lambda d: d["name"])
    emit(devices)


def resolve_one(args):
    devices = all_devices(args)
    device = devices.get(args.name.lower())
    if not device:
        raise SystemExit(f"Unknown SSH device '{args.name}'.")
    return device


def cmd_test(args):
    device = resolve_one(args)
    proc = subprocess.run(
        ["ssh", "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=accept-new", "-o", f"ConnectTimeout={args.timeout}"] + device["sshArgs"] + ["exit"]
    )
    emit({"name": device["name"], "alias": device["alias"], "source": device["source"], "ok": proc.returncode == 0, "exitCode": proc.returncode})


DANGEROUS_RE = re.compile(
    r"(\brm\s+-r|\brm\s+-f|\bmkfs\b|\bdd\s+if=|\bshutdown\b|\breboot\b|\bpoweroff\b|\binit\s+0\b|"
    r"\bsystemctl\s+(reboot|poweroff|halt)|\biptables\b|\bufw\b|\bfirewall-cmd\b|\bchmod\s+-R\b|\bchown\s+-R\b)",
    re.IGNORECASE,
)


def cmd_connect(args):
    device = resolve_one(args)
    if args.remote_command and DANGEROUS_RE.search(args.remote_command) and not args.force:
        raise SystemExit("Remote command looks destructive. Ask the user for explicit confirmation, then rerun with --force.")
    command = ["ssh"] + device["sshArgs"]
    if args.remote_command:
        command.append(args.remote_command)
    proc = subprocess.run(command)
    record_usage(args.history, device["name"], device["alias"], device["source"], device["command"])
    emit({"name": device["name"], "alias": device["alias"], "source": device["source"], "exitCode": proc.returncode, "recorded": True})


def cmd_export(args):
    json_path = Path(args.json).expanduser()
    output_path = Path(args.output).expanduser()
    data = read_json(json_path, {"devices": []})
    if not isinstance(data, dict) or not isinstance(data.get("devices"), list):
        raise SystemExit("JSON config must contain a devices array.")
    output_path.parent.mkdir(parents=True, exist_ok=True)
    lines = [f"# Generated from {json_path}"]
    exported = 0
    for device in data["devices"]:
        alias = device.get("alias") or device.get("name")
        host = device.get("host") or device.get("hostname")
        if not alias or not host:
            continue
        lines.extend(["", f"Host {alias}", f"  HostName {host}"])
        if device.get("user"):
            lines.append(f"  User {device['user']}")
        if device.get("port"):
            lines.append(f"  Port {device['port']}")
        if device.get("identityFile"):
            lines.append(f"  IdentityFile {device['identityFile']}")
        if device.get("jumpHost"):
            lines.append(f"  ProxyJump {device['jumpHost']}")
        exported += 1
    output_path.write_text("\n".join(lines) + "\n", encoding="utf-8")
    emit({"input": str(json_path), "output": str(output_path), "exported": exported})


def parse_ssh_config_blocks(path):
    blocks = []
    current = None
    for line in Path(path).expanduser().read_text(encoding="utf-8-sig", errors="replace").splitlines():
        host_match = re.match(r"^\s*Host\s+(.+)$", line, re.IGNORECASE)
        if host_match:
            if current:
                blocks.append(current)
            current = {"aliases": host_match.group(1).split(), "values": {}}
            continue
        value_match = re.match(r"^\s*(\S+)\s+(.+)$", line)
        if current and value_match:
            current["values"][value_match.group(1).lower()] = value_match.group(2)
    if current:
        blocks.append(current)
    return blocks


def cmd_import(args):
    ssh_config = Path(args.ssh_config).expanduser()
    if not ssh_config.exists():
        raise SystemExit(f"SSH config not found: {ssh_config}")
    json_path = Path(args.json).expanduser()
    data = read_json(json_path, {"devices": []})
    if not isinstance(data, dict) or not isinstance(data.get("devices"), list):
        data = {"devices": []}
    existing = set()
    for device in data["devices"]:
        if device.get("name"):
            existing.add(str(device["name"]).lower())
        if device.get("alias"):
            existing.add(str(device["alias"]).lower())
    imported = 0
    for block in parse_ssh_config_blocks(ssh_config):
        for alias in block["aliases"]:
            if (not args.include_wildcards) and ("*" in alias or "?" in alias):
                continue
            if alias.lower() in existing:
                continue
            values = block["values"]
            device = {"name": alias, "alias": alias, "description": f"Imported from {ssh_config}"}
            if "hostname" in values:
                device["host"] = values["hostname"]
            if "user" in values:
                device["user"] = values["user"]
            if "port" in values:
                try:
                    device["port"] = int(values["port"])
                except ValueError:
                    device["port"] = values["port"]
            if "identityfile" in values:
                device["identityFile"] = values["identityfile"]
            if "proxyjump" in values:
                device["jumpHost"] = values["proxyjump"]
            data["devices"].append(device)
            existing.add(alias.lower())
            imported += 1
    write_json(json_path, data)
    emit({"input": str(ssh_config), "output": str(json_path), "imported": imported})


def add_common(parser):
    parser.add_argument("--json", default=str(default_json_path()))
    parser.add_argument("--ssh-config", default=str(default_ssh_config_path()))


def main():
    parser = argparse.ArgumentParser(description="Manage local SSH device definitions.")
    sub = parser.add_subparsers(dest="command", required=True)

    p = sub.add_parser("init")
    p.add_argument("--type", choices=["json", "ssh-config"], default="json")
    p.add_argument("--path")
    p.set_defaults(func=cmd_init)

    p = sub.add_parser("resolve")
    add_common(p)
    p.add_argument("name", nargs="?")
    p.add_argument("--list", action="store_true")
    p.set_defaults(func=cmd_resolve)

    p = sub.add_parser("save")
    p.add_argument("--type", choices=["json", "ssh-config"], default="json")
    p.add_argument("--path")
    p.add_argument("--name", required=True)
    p.add_argument("--host", required=True)
    p.add_argument("--user")
    p.add_argument("--port", type=int, default=22)
    p.add_argument("--identity-file")
    p.add_argument("--jump-host")
    p.add_argument("--alias")
    p.add_argument("--description")
    p.add_argument("--tags", nargs="*")
    p.set_defaults(func=cmd_save)

    p = sub.add_parser("list")
    add_common(p)
    p.add_argument("--history", default=str(default_history_path()))
    p.add_argument("--query")
    p.add_argument("--tag")
    p.add_argument("--recent", action="store_true")
    p.set_defaults(func=cmd_list)

    p = sub.add_parser("record")
    p.add_argument("--history", default=str(default_history_path()))
    p.add_argument("--name", required=True)
    p.add_argument("--alias")
    p.add_argument("--source")
    p.add_argument("--command")
    p.set_defaults(func=cmd_record)

    p = sub.add_parser("test")
    add_common(p)
    p.add_argument("name")
    p.add_argument("--timeout", type=int, default=8)
    p.set_defaults(func=cmd_test)

    p = sub.add_parser("connect")
    add_common(p)
    p.add_argument("--history", default=str(default_history_path()))
    p.add_argument("name")
    p.add_argument("--remote-command")
    p.add_argument("--force", action="store_true")
    p.set_defaults(func=cmd_connect)

    p = sub.add_parser("export")
    p.add_argument("--json", default=str(default_json_path()))
    p.add_argument("--output", default=str(Path.home() / ".ssh" / "codex-devices.config"))
    p.set_defaults(func=cmd_export)

    p = sub.add_parser("import")
    p.add_argument("--ssh-config", default=str(default_ssh_config_path()))
    p.add_argument("--json", default=str(default_json_path()))
    p.add_argument("--include-wildcards", action="store_true")
    p.set_defaults(func=cmd_import)

    args = parser.parse_args()
    args.func(args)


if __name__ == "__main__":
    main()
