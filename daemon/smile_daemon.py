#!/usr/bin/env python3
"""SmileOS single-instance telemetry & diagnostics daemon (V1)."""

from __future__ import annotations

import argparse
import collections
import fcntl
import json
import os
import signal
import sys
import threading
import time
from typing import Any

# Allow running directly as a script from any working directory.
SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
if SCRIPT_DIR not in sys.path:
    sys.path.insert(0, SCRIPT_DIR)

from smileos import BRAND, CODENAME, VERSION  # noqa: E402
from smileos.actions import (  # noqa: E402
    execute_damage_action,
    launch_desktop_app,
    launch_target,
    set_power_mode,
    set_right_panel_width,
    toggle_right_panel,
    vpn_toggle,
)
from smileos.auto_power import AutoPowerEngine, SYS_TO_PROFILE  # noqa: E402
from smileos.collectors import (  # noqa: E402
    SystemCollector,
    read_kernel_log,
    read_unit_log,
    scan_desktop_apps,
    set_system_power_profile,
)
from smileos.config import (  # noqa: E402
    DEFAULT_HTTP_PORT,
    SmilePaths,
    atomic_write_json,
    cleanup_stale_tmp_files,
    ensure_dir,
    get_paths,
    load_state,
    save_state,
)
from smileos.diagnostics import DamageAnalyzer  # noqa: E402
from smileos.http_api import ReadOnlyHTTPServer  # noqa: E402
from smileos.integrity import compute_system_integrity  # noqa: E402
from smileos.ipc import IPCServer  # noqa: E402
from smileos.ring_buffer import MetricHistory  # noqa: E402


class SmileDaemon:
    def __init__(
        self,
        paths: SmilePaths | None = None,
        *,
        base_interval: float = 1.0,
        http_port: int | None = None,
    ) -> None:
        self.paths = paths or get_paths()
        self.base_interval = max(0.5, float(base_interval))
        if http_port is None:
            env_port = os.environ.get("SMILEOS_HTTP_PORT", "").strip()
            self.http_port = int(env_port) if env_port.isdigit() else DEFAULT_HTTP_PORT
        else:
            self.http_port = int(http_port)
        self.state = load_state(self.paths)
        self.collector = SystemCollector(self.paths)
        self.history = MetricHistory(maxlen=60)
        self.analyzer = DamageAnalyzer(self.state.get("damage_first_seen"))
        self.auto_engine = AutoPowerEngine.from_config(self.paths)
        self.latest_snapshot: dict[str, Any] = {}
        self.lock = threading.Lock()
        self.running = True
        self._ipc: IPCServer | None = None
        self._http: ReadOnlyHTTPServer | None = None
        self._v1_events: collections.deque[dict[str, Any]] = collections.deque(maxlen=8)
        self._prev_v1_state: dict[str, Any] | None = None
        now_init = time.time()
        self._v1_events.append({
            "epoch": now_init,
            "ts": time.strftime("%H:%M:%S", time.localtime(now_init)),
            "tag": "V1.OS",
            "sev": "OK",
            "color": "#FF001E",
            "msg_color": "#FFFFFF",
            "msg": "V1 INTERFACE ONLINE // TELEMETRY LINKED",
        })

    def _append_v1_event(self, now: float, tag: str, sev: str, msg: str) -> None:
        if sev == "CRIT":
            color, msg_color = "#FF001E", "#FF6B7A"
        elif sev == "WARN":
            color, msg_color = "#FFD600", "#FFE680"
        else:
            color = "#FF001E" if tag == "V1.OS" else "#38BDF8"
            msg_color = "#FFFFFF" if tag == "V1.OS" else "#C8C8C8"
        self._v1_events.append({
            "epoch": now,
            "ts": time.strftime("%H:%M:%S", time.localtime(now)),
            "tag": tag,
            "sev": sev,
            "color": color,
            "msg_color": msg_color,
            "msg": msg,
        })

    def _record_v1_transitions(
        self,
        now: float,
        raw: dict[str, Any],
        integrity: dict[str, Any],
        damage_report: dict[str, Any],
        power_mode: str,
    ) -> None:
        cur = {
            "power_mode": power_mode,
            "fuel_rank": raw["fuel"].get("rank"),
            "fuel_pct": raw["fuel"].get("percent"),
            "vpn_state": raw["vpn"].get("state"),
            "vpn_label": raw["vpn"].get("label"),
            "integrity_rank": integrity.get("rank"),
            "integrity_label": integrity.get("label"),
            "damage_count": int(damage_report.get("active_count", 0)),
        }
        prev = self._prev_v1_state
        self._prev_v1_state = cur
        if prev is None:
            return
        if cur["power_mode"] != prev["power_mode"]:
            self._append_v1_event(now, "POWER", "OK", f"PROFILE -> {cur['power_mode'].upper()}")
        if cur["fuel_rank"] != prev["fuel_rank"]:
            pct = cur["fuel_pct"]
            sev = "WARN" if (pct is not None and pct < 25) else "OK"
            self._append_v1_event(now, "POWER", sev, f"FUEL RANK -> {str(cur['fuel_rank']).upper()} ({pct}%)")
        if cur["vpn_state"] != prev["vpn_state"]:
            sev = "CRIT" if cur["vpn_state"] != "connected" and self.state.get("vpn_desired_state") is True else "OK"
            self._append_v1_event(now, "UPLINK", sev, f"UPLINK -> {cur['vpn_label']}")
        if cur["integrity_rank"] != prev["integrity_rank"]:
            r = cur["integrity_rank"]
            sev = "CRIT" if r == "D" else ("WARN" if r in ("B", "C") else "OK")
            self._append_v1_event(now, "V1.OS", sev, f"INTEGRITY -> RANK {r} ({cur['integrity_label']})")
        if cur["damage_count"] > prev["damage_count"]:
            self._append_v1_event(now, "V1.OS", "WARN", f"DAMAGE ALERT // {cur['damage_count']} ACTIVE FAULT(S)")
        elif cur["damage_count"] == 0 and prev["damage_count"] > 0:
            self._append_v1_event(now, "V1.OS", "OK", "ALL FAULTS CLEARED // NOMINAL")

    def _build_v1_log(self, raw_log: list[dict[str, Any]]) -> list[dict[str, str]]:
        combined = list(raw_log) + list(self._v1_events)
        combined.sort(key=lambda item: float(item.get("epoch", 0.0)))
        deduped: list[dict[str, str]] = []
        for item in combined:
            tag = str(item.get("tag", "SYS"))
            msg = str(item.get("msg", ""))
            if deduped and deduped[-1]["tag"] == tag and deduped[-1]["msg"] == msg:
                continue
            deduped.append({
                "ts": str(item.get("ts", "")),
                "tag": tag,
                "sev": str(item.get("sev", "OK")),
                "color": str(item.get("color", "#9A9A9A")),
                "msg_color": str(item.get("msg_color", "#B0B0B0")),
                "msg": msg,
            })
        return deduped[-16:]

    def _sync_vpn_initial_intent(self, vpn: dict[str, Any]) -> None:
        if self.state.get("vpn_desired_state") is not None:
            return
        # On cold boot keep None until VPN actually connects (avoid locking False during startup race).
        # Explicit manual disconnects go through vpn_toggle -> False.
        if vpn.get("state") == "connected" or vpn.get("tun_enable"):
            self.state["vpn_desired_state"] = True
            save_state(self.state, self.paths)

    def step(self, *, force: bool = False, apply_auto: bool = True) -> dict[str, Any]:
        now = time.time()
        raw = self.collector.collect(now=now, force=force)
        self._sync_vpn_initial_intent(raw["vpn"])

        self.history.push(
            cpu=raw["cpu_percent"],
            ram=raw["ram"]["percent"],
            gpu=raw["gpu_percent"],
            temp=raw["temps"]["cpu"],
        )

        damage_report = self.analyzer.evaluate(raw, self.state, now=now)
        if damage_report["first_seen"] != self.state.get("damage_first_seen"):
            self.state["damage_first_seen"] = damage_report["first_seen"]
            save_state(self.state, self.paths)

        integrity = compute_system_integrity(damage_report)

        power_mode = str(self.state.get("power_mode") or "standard").lower()
        auto_status: dict[str, Any] = {
            "enabled": power_mode == "auto",
            "matched_rule": self.state.get("last_auto_rule", ""),
            "matched_rule_name": "",
            "target_profile": SYS_TO_PROFILE.get(raw["power_profile"], power_mode),
        }
        if power_mode == "auto":
            decision = self.auto_engine.evaluate(
                raw,
                now=now,
                current_sys_profile=raw["power_profile"],
            )
            auto_status.update({
                "matched_rule": decision["matched_rule"],
                "matched_rule_name": decision["matched_rule_name"],
                "target_profile": decision["profile"],
                "latched": decision.get("latched", False),
            })
            if apply_auto and decision.get("should_switch") and raw["power_profile"] != "N/A":
                ok, _ = set_system_power_profile(decision["sys_profile"])
                if ok:
                    self.auto_engine.current_profile = decision["profile"]
                    raw["power_profile"] = decision["sys_profile"]
                    self.state["last_auto_rule"] = decision["matched_rule"]
                    self.state["last_auto_switch_ts"] = round(now, 2)
                    save_state(self.state, self.paths)

        # Strip transient internal fields before publishing telemetry.json.
        self._record_v1_transitions(now, raw, integrity, damage_report, power_mode)
        public_damage = {k: v for k, v in damage_report.items() if k != "first_seen"}
        snapshot: dict[str, Any] = {
            "meta": {
                "brand": BRAND,
                "codename": CODENAME,
                "version": VERSION,
                "updated_at": round(now, 2),
            },
            "system": {
                "cpu_percent": raw["cpu_percent"],
                "ram": raw["ram"],
                "swap_percent": raw["swap_percent"],
                "load_1m": raw["load_1m"],
                "gpu_percent": raw["gpu_percent"],
                "temps": raw["temps"],
                "cpu_freq": raw["cpu_freq"],
                "disks": raw["disks"],
                "disk": raw["disk"],
            },
            "history": self.history.to_dict(),
            "net": raw["net"],
            "air": raw["air"],
            "vpn": {**raw["vpn"], "desired_state": self.state.get("vpn_desired_state")},
            "fuel": raw["fuel"],
            "power": {
                "mode": power_mode,
                "active_sys_profile": raw["power_profile"],
                "display_profile": SYS_TO_PROFILE.get(raw["power_profile"], raw["power_profile"]),
                "auto": auto_status,
            },
            "integrity": integrity,
            "damage_report": public_damage,
            "audio": raw["audio"],
            "idle": raw["idle"],
            "layout": raw["layout"],
            "clock": raw["clock"],
            "v1_log": self._build_v1_log(raw.get("v1_log", [])),
        }

        with self.lock:
            self.latest_snapshot = snapshot
        atomic_write_json(self.paths.telemetry_file, snapshot, mode=0o600)
        return snapshot

    def handle_ipc(self, req: dict[str, Any]) -> dict[str, Any]:
        cmd = str(req.get("cmd") or "").strip()
        if cmd == "ping":
            return {"ok": True, "brand": BRAND, "version": VERSION}
        if cmd == "snapshot":
            with self.lock:
                snap = self.latest_snapshot
            return {"ok": True, "snapshot": snap}
        if cmd == "power_set":
            mode = str(req.get("mode") or "")
            res = set_power_mode(mode, paths=self.paths)
            if res.get("ok"):
                self.state = load_state(self.paths)
                self.step(force=False, apply_auto=False)
            return res
        if cmd == "vpn_toggle":
            res = vpn_toggle(paths=self.paths)
            self.state = load_state(self.paths)
            self.step(force=False, apply_auto=False)
            return res
        if cmd == "action":
            act = str(req.get("action") or "")
            res = execute_damage_action(act, paths=self.paths)
            self.state = load_state(self.paths)
            return res
        if cmd == "rules_list":
            return {"ok": True, "cooldown_sec": self.auto_engine.cooldown_sec, "rules": self.auto_engine.rules}
        if cmd == "rules_set":
            rules = req.get("rules")
            updated = self.auto_engine.set_rules(rules if isinstance(rules, list) else [])
            if "cooldown_sec" in req:
                try:
                    self.auto_engine.cooldown_sec = max(0.0, float(req["cooldown_sec"]))
                except (TypeError, ValueError):
                    pass
            self.auto_engine.save_config(self.paths)
            return {"ok": True, "rules": updated}
        if cmd == "list_apps":
            return {"ok": True, "items": scan_desktop_apps(self.collector.apps_cache)}
        if cmd == "launch":
            return launch_target(str(req.get("target") or ""))
        if cmd == "launch_desktop":
            return launch_desktop_app(str(req.get("id") or ""))
        if cmd == "panel_width":
            try:
                width_val = int(req.get("width", 272))
            except (TypeError, ValueError):
                return {"ok": False, "error": "Invalid width"}
            res = set_right_panel_width(width_val)
            print(f"[SmileOS] IPC panel_width={width_val} -> {res}", file=sys.stderr, flush=True)
            return res
        if cmd == "panel_toggle":
            res = toggle_right_panel()
            print(f"[SmileOS] IPC panel_toggle -> {res}", file=sys.stderr, flush=True)
            return res
        return {"ok": False, "error": f"Unknown command: {cmd}"}

    def _get_snapshot_copy(self) -> dict[str, Any]:
        with self.lock:
            return dict(self.latest_snapshot)

    def _get_rules_payload(self) -> dict[str, Any]:
        return {
            "ok": True,
            "cooldown_sec": self.auto_engine.cooldown_sec,
            "rules": self.auto_engine.rules,
        }

    def _get_apps_list(self) -> list[dict[str, str]]:
        return scan_desktop_apps(self.collector.apps_cache)

    def run_forever(self, *, enable_ipc: bool = True, enable_http: bool = True) -> int:
        ensure_dir(self.paths.runtime_dir, mode=0o700)
        cleanup_stale_tmp_files(self.paths.runtime_dir)
        cleanup_stale_tmp_files(self.paths.data_dir)
        with open(self.paths.lock_file, "w", encoding="utf-8") as lock_fd:
            try:
                fcntl.flock(lock_fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                return 0

            def _stop(*_: object) -> None:
                self.running = False

            signal.signal(signal.SIGTERM, _stop)
            signal.signal(signal.SIGINT, _stop)

            self.collector.start_dbus_listeners()
            if enable_ipc:
                self._ipc = IPCServer(self.paths.ipc_socket, self.handle_ipc)
                self._ipc.start()

            try:
                # Prime delta counters cleanly on startup.
                self.step(force=True)
                if enable_http:
                    self._http = ReadOnlyHTTPServer(
                        port=self.http_port,
                        get_snapshot=self._get_snapshot_copy,
                        get_apps=self._get_apps_list,
                        get_rules=self._get_rules_payload,
                        get_kernel_log=read_kernel_log,
                        get_unit_log=read_unit_log,
                    )
                    self._http.start()
                while self.running:
                    idle_info = self.collector.read_idle_state()
                    sleeping = idle_info["idle"] or self.collector.screen_locked
                    on_bat = bool(self.collector.fuel.get("on_battery", False))
                    sleep_sec = 10.0 if sleeping else (self.base_interval * 2.0 if on_bat else self.base_interval)
                    deadline = time.time() + sleep_sec
                    while self.running and time.time() < deadline:
                        time.sleep(min(0.25, max(0.0, deadline - time.time())))
                    if self.running:
                        self.step(force=False)
            finally:
                if self._http is not None:
                    self._http.stop()
                if self._ipc is not None:
                    self._ipc.stop()
        return 0


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="SmileOS telemetry & diagnostics daemon")
    parser.add_argument("--once", action="store_true", help="Collect one snapshot, write telemetry.json, print JSON and exit")
    parser.add_argument("--interval", type=float, default=1.0, help="Base polling interval in seconds (default: 1.0)")
    parser.add_argument("--http-port", type=int, default=None, help=f"Loopback read-only HTTP port (default: {DEFAULT_HTTP_PORT})")
    parser.add_argument("--no-ipc", action="store_true", help="Disable Unix domain socket IPC server")
    parser.add_argument("--no-http", action="store_true", help="Disable read-only loopback HTTP server")
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    daemon = SmileDaemon(base_interval=args.interval, http_port=args.http_port)
    if args.once:
        snap = daemon.step(force=True, apply_auto=False)
        print(json.dumps(snap, ensure_ascii=False, indent=2))
        return 0
    return daemon.run_forever(enable_ipc=not args.no_ipc, enable_http=not args.no_http)


if __name__ == "__main__":
    raise SystemExit(main())
