#!/usr/bin/env python3
"""SmileOS CLI controller (V1)."""

from __future__ import annotations

import json
import os
import sys
from typing import Any

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
if SCRIPT_DIR not in sys.path:
    sys.path.insert(0, SCRIPT_DIR)

from smile_daemon import SmileDaemon  # noqa: E402
from smileos.actions import (  # noqa: E402
    execute_damage_action,
    launch_desktop_app,
    launch_target,
    set_power_mode,
    set_right_panel_width,
    toggle_right_panel,
    vpn_toggle,
)
from smileos.auto_power import AutoPowerEngine  # noqa: E402
from smileos.collectors import scan_desktop_apps  # noqa: E402
from smileos.config import get_paths, load_json  # noqa: E402
from smileos.ipc import send_ipc_command  # noqa: E402


def _get_snapshot(*, force_once: bool = False) -> dict[str, Any]:
    paths = get_paths()
    if not force_once:
        resp = send_ipc_command({"cmd": "snapshot"}, paths=paths)
        if resp and resp.get("ok") and isinstance(resp.get("snapshot"), dict):
            return resp["snapshot"]
        cached = load_json(paths.telemetry_file, None)
        if isinstance(cached, dict) and cached:
            return cached
    daemon = SmileDaemon(paths=paths)
    return daemon.step(force=True, apply_auto=False)


def _print_status(snap: dict[str, Any]) -> None:
    meta = snap.get("meta") or {}
    integ = snap.get("integrity") or {}
    dmg = snap.get("damage_report") or {}
    fuel = snap.get("fuel") or {}
    sysm = snap.get("system") or {}
    net = snap.get("net") or {}
    vpn = snap.get("vpn") or {}
    pwr = snap.get("power") or {}
    clk = snap.get("clock") or {}
    temps = sysm.get("temps") or {}

    print(f"{meta.get('brand', 'SmileOS')} // {meta.get('codename', 'V1')} ({meta.get('version', '')})")
    print(f"INTEGRITY : {integ.get('rank', '?')} | {integ.get('label', '?')} (score {integ.get('score', '?')})")
    print(f"DAMAGE    : [{int(dmg.get('count', 0)):02d}] {dmg.get('max_severity_name', 'OPERATIONAL')}")
    for inc in dmg.get("incidents") or []:
        print(f"  - [{inc['severity_name']}] {inc['category']}: {inc['title']} ({inc['detected_at_str']})")
    if fuel.get("available"):
        pwr_w = f"{fuel['power_draw_w']} W" if fuel.get("power_draw_w") is not None else "N/A"
        hlth = f"{fuel['battery_health_pct']}%" if fuel.get("battery_health_pct") is not None else "N/A"
        print(
            f"FUEL RANK : {fuel.get('rank')} ({fuel.get('percent')}%, {fuel.get('status')}) | "
            f"{pwr_w} | ETA {fuel.get('time_remaining_text')} | HEALTH {hlth}"
        )
    else:
        print(f"FUEL RANK : {fuel.get('rank', 'AC DIRECT')}")
    print(
        f"SYSTEM    : CPU {sysm.get('cpu_percent', 0)}% | RAM {(sysm.get('ram') or {}).get('percent', 0)}% | "
        f"GPU {sysm.get('gpu_percent', 'N/A')}% | TEMP CPU={temps.get('cpu', 'N/A')}C "
        f"GPU={temps.get('gpu', 'N/A')}C NVMe={temps.get('nvme', 'N/A')}C"
    )
    print(f"NETWORK   : ↓ {net.get('rx_text', '0 B/s')} | ↑ {net.get('tx_text', '0 B/s')} | {vpn.get('label', 'VPN OFF')}")
    print(f"POWER     : mode={pwr.get('mode')} | active={pwr.get('active_sys_profile')}")
    print(f"UPTIME    : {clk.get('uptime_text', '00:00:00')} | SESSION: {clk.get('session_text', '00:00:00')}")


def main(argv: list[str] | None = None) -> int:
    args = list(argv if argv is not None else sys.argv[1:])
    if not args:
        _print_status(_get_snapshot())
        return 0

    cmd = args[0]
    paths = get_paths()

    if cmd == "snapshot":
        print(json.dumps(_get_snapshot(), ensure_ascii=False, indent=2))
        return 0
    if cmd == "once":
        print(json.dumps(_get_snapshot(force_once=True), ensure_ascii=False, indent=2))
        return 0
    if cmd == "status":
        _print_status(_get_snapshot())
        return 0
    if cmd == "damage":
        print(json.dumps(_get_snapshot().get("damage_report", {}), ensure_ascii=False, indent=2))
        return 0
    if cmd == "integrity":
        print(json.dumps(_get_snapshot().get("integrity", {}), ensure_ascii=False, indent=2))
        return 0
    if cmd == "fuel":
        print(json.dumps(_get_snapshot().get("fuel", {}), ensure_ascii=False, indent=2))
        return 0
    if cmd == "power-set" and len(args) >= 2:
        mode = args[1]
        resp = send_ipc_command({"cmd": "power_set", "mode": mode}, paths=paths)
        out = resp if resp is not None else set_power_mode(mode, paths=paths)
        print(json.dumps(out, ensure_ascii=False, indent=2))
        return 0 if out.get("ok") else 1
    if cmd == "rules-list":
        resp = send_ipc_command({"cmd": "rules_list"}, paths=paths)
        if resp is None:
            eng = AutoPowerEngine.from_config(paths)
            resp = {"ok": True, "cooldown_sec": eng.cooldown_sec, "rules": eng.rules}
        print(json.dumps(resp, ensure_ascii=False, indent=2))
        return 0
    if cmd == "vpn-toggle":
        resp = send_ipc_command({"cmd": "vpn_toggle"}, paths=paths)
        out = resp if resp is not None else vpn_toggle(paths=paths)
        print(json.dumps(out, ensure_ascii=False, indent=2))
        return 0 if out.get("ok") else 1
    if cmd == "action" and len(args) >= 2:
        act = args[1]
        if act in ("open_kernel_log", "open_sysmon", "open_files", "open_kcm_network") or act.startswith("open_unit_log:"):
            out = execute_damage_action(act, paths=paths)
        else:
            resp = send_ipc_command({"cmd": "action", "action": act}, paths=paths)
            out = resp if resp is not None else execute_damage_action(act, paths=paths)
        print(json.dumps(out, ensure_ascii=False, indent=2))
        return 0 if out.get("ok") else 1
    if cmd == "list-apps":
        resp = send_ipc_command({"cmd": "list_apps"}, paths=paths)
        out = resp if resp is not None else {"ok": True, "items": scan_desktop_apps()}
        print(json.dumps(out, ensure_ascii=False, indent=2))
        return 0
    if cmd == "launch" and len(args) >= 2:
        target = args[1]
        # Run GUI launches directly inside Plasma's Wayland session context (not systemd daemon).
        out = launch_target(target)
        print(json.dumps(out, ensure_ascii=False, indent=2))
        return 0 if out.get("ok") else 1
    if cmd == "launch-desktop" and len(args) >= 2:
        desk_id = args[1]
        out = launch_desktop_app(desk_id)
        print(json.dumps(out, ensure_ascii=False, indent=2))
        return 0 if out.get("ok") else 1
    if cmd == "panel-toggle" and len(args) >= 2 and args[1] == "right":
        resp = send_ipc_command({"cmd": "panel_toggle"}, paths=paths, timeout=6.0)
        out = resp if resp is not None else toggle_right_panel()
        print(json.dumps(out, ensure_ascii=False, indent=2))
        return 0 if out.get("ok") else 1
    if cmd == "panel-width" and len(args) >= 3 and args[1] == "right":
        try:
            width_val = int(args[2])
        except ValueError:
            print(json.dumps({"ok": False, "error": f"Invalid width: {args[2]}"}, ensure_ascii=False))
            return 1
        resp = send_ipc_command({"cmd": "panel_width", "width": width_val}, paths=paths, timeout=6.0)
        out = resp if resp is not None else set_right_panel_width(width_val)
        print(json.dumps(out, ensure_ascii=False, indent=2))
        return 0 if out.get("ok") else 1

    print(json.dumps({"ok": False, "error": f"Unknown or incomplete command: {' '.join(args)}"}, ensure_ascii=False))
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
