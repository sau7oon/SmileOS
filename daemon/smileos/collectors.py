"""Direct /proc, /sys, D-Bus, Mihomo, systemd, and journal collectors for SmileOS."""

from __future__ import annotations

import glob
import json
import os
import re
import shutil
import socket
import subprocess
import threading
import time
from typing import Any

from .config import MIHOMO_SOCK, SmilePaths, get_paths, load_json
from .fuel_rank import compute_fuel_rank


def read_str(path: str) -> str | None:
    try:
        with open(path, "r", encoding="utf-8") as fh:
            return fh.read().strip()
    except OSError:
        return None


def read_int(path: str) -> int | None:
    raw = read_str(path)
    if raw is None:
        return None
    try:
        return int(raw)
    except ValueError:
        return None


def run_cmd(args: list[str], timeout: float = 2.5) -> tuple[int, str]:
    try:
        res = subprocess.run(
            args,
            capture_output=True,
            text=True,
            timeout=timeout,
            check=False,
        )
        return res.returncode, (res.stdout or "").strip()
    except Exception:
        return 1, ""


def format_rate(bps: float) -> str:
    val = max(0.0, float(bps))
    if val >= 1_000_000.0:
        return f"{val / 1_000_000.0:.1f} MB/s"
    if val >= 1_000.0:
        return f"{val / 1_000.0:.0f} KB/s"
    return f"{val:.0f} B/s"


def format_uptime(seconds: int | None) -> str:
    s = max(0, int(seconds or 0))
    days, rem = divmod(s, 86400)
    hours, rem = divmod(rem, 3600)
    minutes, secs = divmod(rem, 60)
    if days > 0:
        return f"{days}d {hours:02d}:{minutes:02d}:{secs:02d}"
    return f"{hours:02d}:{minutes:02d}:{secs:02d}"


def mihomo_request(method: str, path: str, payload: dict[str, Any] | None = None, timeout: float = 1.5) -> tuple[dict[str, Any] | None, str]:
    if not os.path.exists(MIHOMO_SOCK):
        return None, "Control socket not found (Koala Clash not running)"
    sock: socket.socket | None = None
    try:
        sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        sock.settimeout(timeout)
        sock.connect(MIHOMO_SOCK)
        body = json.dumps(payload).encode("utf-8") if payload is not None else b""
        headers = [
            f"{method} {path} HTTP/1.1",
            "Host: localhost",
            "Connection: close",
        ]
        if payload is not None:
            headers.append("Content-Type: application/json")
            headers.append(f"Content-Length: {len(body)}")
        req = ("\r\n".join(headers) + "\r\n\r\n").encode("utf-8") + body
        sock.sendall(req)
        chunks: list[bytes] = []
        while True:
            chunk = sock.recv(4096)
            if not chunk:
                break
            chunks.append(chunk)
        raw = b"".join(chunks).decode("utf-8", "replace")
        head, _, resp_body = raw.partition("\r\n\r\n")
        status_line = head.splitlines()[0] if head else ""
        parts = status_line.split()
        code = int(parts[1]) if len(parts) >= 2 and parts[1].isdigit() else 0
        if code == 0 or code >= 400:
            return None, f"API HTTP {code}"
        return (json.loads(resp_body) if resp_body.strip() else {}), ""
    except Exception as exc:
        return None, str(exc)
    finally:
        if sock is not None:
            try:
                sock.close()
            except OSError:
                pass


def is_system_battery_dir(path: str) -> bool:
    name = os.path.basename(path.rstrip("/"))
    if name.startswith("hidpp_"):
        return False
    ps_type = read_str(os.path.join(path, "type"))
    if ps_type != "Battery":
        return False
    scope = read_str(os.path.join(path, "scope"))
    if scope and scope.lower() == "device":
        return False
    return True


def read_power_supply(base_dir: str = "/sys/class/power_supply") -> dict[str, Any]:
    ac_online: bool | None = None
    bat_data: dict[str, Any] = {
        "name": None,
        "capacity": None,
        "status": None,
        "power_now_uw": None,
        "energy_now_uwh": None,
        "energy_full_uwh": None,
        "energy_full_design_uwh": None,
        "cycle_count": None,
        "ac_online": None,
    }

    if not os.path.isdir(base_dir):
        return bat_data

    for entry in sorted(os.listdir(base_dir)):
        path = os.path.join(base_dir, entry)
        if not os.path.isdir(path):
            continue
        ps_type = read_str(os.path.join(path, "type"))
        if ps_type == "Mains":
            online = read_int(os.path.join(path, "online"))
            if online in (0, 1):
                ac_online = True if online == 1 else (False if ac_online is None else ac_online)
        elif bat_data["name"] is None and is_system_battery_dir(path):
            cap = read_int(os.path.join(path, "capacity"))
            st = read_str(os.path.join(path, "status")) or "Unknown"
            voltage_uv = read_int(os.path.join(path, "voltage_now"))
            power_uw = read_int(os.path.join(path, "power_now"))
            if power_uw is None:
                current_ua = read_int(os.path.join(path, "current_now"))
                if current_ua is not None and voltage_uv is not None:
                    power_uw = (abs(current_ua) * abs(voltage_uv)) // 1_000_000

            energy_now = read_int(os.path.join(path, "energy_now"))
            energy_full = read_int(os.path.join(path, "energy_full"))
            energy_design = read_int(os.path.join(path, "energy_full_design"))
            if energy_now is None and voltage_uv is not None:
                charge_now = read_int(os.path.join(path, "charge_now"))
                if charge_now is not None:
                    energy_now = (charge_now * voltage_uv) // 1_000_000
            if energy_full is None and voltage_uv is not None:
                charge_full = read_int(os.path.join(path, "charge_full"))
                if charge_full is not None:
                    energy_full = (charge_full * voltage_uv) // 1_000_000
            if energy_design is None and voltage_uv is not None:
                charge_design = read_int(os.path.join(path, "charge_full_design"))
                if charge_design is not None:
                    energy_design = (charge_design * voltage_uv) // 1_000_000

            bat_data.update({
                "name": entry,
                "capacity": cap,
                "status": st,
                "power_now_uw": abs(power_uw) if power_uw is not None else None,
                "energy_now_uwh": energy_now,
                "energy_full_uwh": energy_full,
                "energy_full_design_uwh": energy_design,
                "cycle_count": read_int(os.path.join(path, "cycle_count")),
            })

    if ac_online is None and bat_data["status"] is not None:
        ac_online = bat_data["status"] != "Discharging"
    bat_data["ac_online"] = ac_online
    return bat_data


def _read_power_profile_dbus() -> str | None:
    try:
        import dbus  # type: ignore

        bus = dbus.SystemBus()
        obj = bus.get_object(
            "org.freedesktop.UPower.PowerProfiles",
            "/org/freedesktop/UPower/PowerProfiles",
        )
        props = dbus.Interface(obj, "org.freedesktop.DBus.Properties")
        val = props.Get("org.freedesktop.UPower.PowerProfiles", "ActiveProfile")
        return str(val).strip() if val is not None else None
    except Exception:
        return None


def read_active_power_profile() -> str:
    prof = _read_power_profile_dbus()
    if prof:
        return prof
    if shutil.which("qdbus-qt6"):
        rc, out = run_cmd([
            "qdbus-qt6", "--system",
            "org.freedesktop.UPower.PowerProfiles",
            "/org/freedesktop/UPower/PowerProfiles",
            "org.freedesktop.DBus.Properties.Get",
            "org.freedesktop.UPower.PowerProfiles",
            "ActiveProfile",
        ], timeout=1.5)
        if rc == 0 and out:
            return out.strip()
    return "N/A"


def set_system_power_profile(sys_profile: str) -> tuple[bool, str]:
    if sys_profile not in ("power-saver", "balanced", "performance"):
        return False, f"Invalid system profile: {sys_profile}"
    try:
        import dbus  # type: ignore

        bus = dbus.SystemBus()
        obj = bus.get_object(
            "org.freedesktop.UPower.PowerProfiles",
            "/org/freedesktop/UPower/PowerProfiles",
        )
        props = dbus.Interface(obj, "org.freedesktop.DBus.Properties")
        props.Set("org.freedesktop.UPower.PowerProfiles", "ActiveProfile", sys_profile)
        return True, ""
    except Exception as exc:
        last_err = str(exc)

    if shutil.which("qdbus-qt6"):
        rc, out = run_cmd([
            "qdbus-qt6", "--system",
            "org.freedesktop.UPower.PowerProfiles",
            "/org/freedesktop/UPower/PowerProfiles",
            "org.freedesktop.DBus.Properties.Set",
            "org.freedesktop.UPower.PowerProfiles",
            "ActiveProfile",
            sys_profile,
        ], timeout=2.0)
        if rc == 0:
            return True, ""
        last_err = out or last_err
    return False, last_err


def scan_desktop_apps(cache: dict[str, Any] | None = None) -> list[dict[str, str]]:
    app_dirs = [
        "/usr/share/applications",
        "/usr/local/share/applications",
        "/var/lib/flatpak/exports/share/applications",
        os.path.expanduser("~/.local/share/flatpak/exports/share/applications"),
        os.path.expanduser("~/.local/share/applications"),
    ]
    sig: list[tuple[str, float]] = []
    for d in app_dirs:
        if os.path.isdir(d):
            try:
                sig.append((d, os.path.getmtime(d)))
            except OSError:
                continue

    if cache is not None and cache.get("sig") == sig and isinstance(cache.get("items"), list):
        return cache["items"]

    apps_by_id: dict[str, dict[str, str]] = {}
    for d, _ in sig:
        try:
            entries = os.listdir(d)
        except OSError:
            continue
        for fname in entries:
            if not fname.endswith(".desktop"):
                continue
            fpath = os.path.join(d, fname)
            if not os.path.isfile(fpath):
                continue
            try:
                in_entry = False
                name = ""
                cats = ""
                icon = ""
                no_display = False
                hidden = False
                has_exec = False
                with open(fpath, "r", encoding="utf-8", errors="replace") as fh:
                    for raw in fh:
                        ln = raw.strip()
                        if not ln or ln.startswith("#"):
                            continue
                        if ln.startswith("["):
                            in_entry = (ln == "[Desktop Entry]")
                            continue
                        if not in_entry or "=" not in ln:
                            continue
                        k, v = ln.split("=", 1)
                        k = k.strip()
                        v = v.strip()
                        if k == "Name" and not name:
                            name = v
                        elif k == "Categories" and not cats:
                            cats = v
                        elif k == "Icon" and not icon:
                            icon = v
                        elif k == "NoDisplay" and v.lower() == "true":
                            no_display = True
                        elif k == "Hidden" and v.lower() == "true":
                            hidden = True
                        elif k == "Exec" and v:
                            has_exec = True
                if no_display or hidden or not name or not has_exec:
                    if fname in apps_by_id and (no_display or hidden):
                        del apps_by_id[fname]
                    continue
                cat_list = [
                    c for c in cats.split(";")
                    if c and c not in ("Qt", "KDE", "GTK", "GNOME", "Application")
                ]
                apps_by_id[fname] = {
                    "id": fname,
                    "name": name,
                    "cat": cat_list[0] if cat_list else "App",
                    "icon": icon,
                }
            except OSError:
                continue

    items = sorted(apps_by_id.values(), key=lambda x: x["name"].lower())
    if cache is not None:
        cache["sig"] = sig
        cache["items"] = items
    return items


class SystemCollector:
    """Low-overhead telemetry collector using /proc and /sys wherever possible."""

    def __init__(self, paths: SmilePaths | None = None) -> None:
        self.paths = paths or get_paths()
        self.prev_cpu: tuple[int, int] | None = None
        self.prev_net: tuple[float, int, int] | None = None
        self.smoothed_power_w: float | None = None
        self.last_run: dict[str, float] = {}
        self.lock = threading.Lock()
        self.layout_seq = 0
        self.layouts_list: list[tuple[str, str]] = [("US", "English (US)"), ("RU", "Russian")]
        self.layout_state: dict[str, Any] = {"code": "US", "name": "English (US)", "seq": 0}
        self.screen_locked: bool = False
        self.session_start_ts: float = time.time()
        self.apps_cache: dict[str, Any] = {}

        # Cached slow-changing readings
        self.cpu_percent: float = 0.0
        self.ram: dict[str, Any] = {"total_gib": 0.0, "used_gib": 0.0, "available_gib": 0.0, "percent": 0.0}
        self.swap_percent: float | None = None
        self.load_1m: float = 0.0
        self.gpu_percent: int | None = None
        self.temps: dict[str, float | None] = {"cpu": None, "gpu": None, "nvme": None}
        self.cpu_freq: dict[str, Any] = {"cur_mhz": None, "max_mhz": None, "ratio": None}
        self.thermal_throttle_count: int | None = None
        self.disks: list[dict[str, Any]] = []
        self.net: dict[str, Any] = {
            "wifi_ssid": "",
            "rx_bps": 0.0,
            "tx_bps": 0.0,
            "rx_text": "0 B/s",
            "tx_text": "0 B/s",
            "internet_ok": False,
            "connectivity": "unknown",
        }
        self.air: dict[str, Any] = {"wifi_enabled": None, "wifi_ssid": "", "bt_enabled": None}
        self.vpn: dict[str, Any] = {
            "state": "disconnected",
            "label": "VPN OFF",
            "device": "Meta",
            "tun_enable": False,
            "meta_up": False,
            "mode": "unknown",
            "error": "",
        }
        self.power_profile: str = "N/A"
        self.fuel: dict[str, Any] = compute_fuel_rank(None, None)
        self.audio: dict[str, Any] = {"volume": None, "muted": False}
        self.failed_units: list[dict[str, str]] = []
        self.kernel_errors: list[str] = []
        self.service_errors: list[dict[str, str]] = []
        self.smart: dict[str, Any] | None = None
        self.process_names: list[str] = []
        self.v1_log: list[dict[str, Any]] = []

    def _due(self, key: str, interval: float, now: float, force: bool) -> bool:
        if force or key not in self.last_run:
            return True
        return (now - self.last_run[key]) >= interval

    def _mark(self, key: str, now: float) -> None:
        self.last_run[key] = now

    def update_cpu_mem(self) -> None:
        st = read_str("/proc/stat")
        if st:
            parts = [int(x) for x in st.splitlines()[0].split()[1:8]]
            idle = parts[3] + parts[4]
            total = sum(parts)
            if self.prev_cpu is not None:
                dt = total - self.prev_cpu[1]
                di = idle - self.prev_cpu[0]
                if dt > 0:
                    self.cpu_percent = round(100.0 * (dt - di) / dt, 1)
            self.prev_cpu = (idle, total)

        mem = read_str("/proc/meminfo")
        if mem:
            vals: dict[str, int] = {}
            for line in mem.splitlines():
                if ":" in line:
                    k, v = line.split(":", 1)
                    toks = v.strip().split()
                    if toks and toks[0].isdigit():
                        vals[k] = int(toks[0])
            tot = vals.get("MemTotal", 0)
            avail = vals.get("MemAvailable", 0)
            used = max(0, tot - avail)
            self.ram = {
                "total_gib": round(tot / 1_048_576, 1),
                "used_gib": round(used / 1_048_576, 1),
                "available_gib": round(avail / 1_048_576, 1),
                "percent": round(100.0 * used / tot, 1) if tot else 0.0,
            }
            sw_tot = vals.get("SwapTotal", 0)
            sw_free = vals.get("SwapFree", 0)
            self.swap_percent = round(100.0 * max(0, sw_tot - sw_free) / sw_tot, 1) if sw_tot else None

        la = read_str("/proc/loadavg")
        if la:
            try:
                self.load_1m = round(float(la.split()[0]), 2)
            except ValueError:
                pass

    def update_net_throughput(self, now: float) -> None:
        txt = read_str("/proc/net/dev")
        if not txt:
            return
        rx_tot = 0
        tx_tot = 0
        for line in txt.splitlines()[2:]:
            if ":" not in line:
                continue
            iface, stats = line.split(":", 1)
            iface = iface.strip()
            if iface in ("lo", "Meta"):
                continue
            cols = stats.split()
            if len(cols) >= 9:
                rx_tot += int(cols[0])
                tx_tot += int(cols[8])
        if self.prev_net is not None and now > self.prev_net[0]:
            dt = now - self.prev_net[0]
            rx_bps = max(0.0, rx_tot - self.prev_net[1]) / dt
            tx_bps = max(0.0, tx_tot - self.prev_net[2]) / dt
            self.net["rx_bps"] = round(rx_bps, 1)
            self.net["tx_bps"] = round(tx_bps, 1)
            self.net["rx_text"] = format_rate(rx_bps)
            self.net["tx_text"] = format_rate(tx_bps)
        self.prev_net = (now, rx_tot, tx_tot)

    def update_gpu_thermals(self) -> None:
        gpu_val: int | None = None
        for p in sorted(glob.glob("/sys/class/drm/card*/device/gpu_busy_percent")):
            v = read_int(p)
            if v is not None:
                gpu_val = v
                break
        self.gpu_percent = gpu_val

        temps: dict[str, float | None] = {"cpu": None, "gpu": None, "nvme": None}
        for hw in sorted(glob.glob("/sys/class/hwmon/hwmon*")):
            name = read_str(os.path.join(hw, "name"))
            t_raw = read_int(os.path.join(hw, "temp1_input"))
            if not name or t_raw is None:
                continue
            val = round(t_raw / 1000.0, 1)
            if name in ("k10temp", "coretemp") and temps["cpu"] is None:
                temps["cpu"] = val
            elif name == "amdgpu" and temps["gpu"] is None:
                temps["gpu"] = val
            elif name == "nvme" and temps["nvme"] is None:
                temps["nvme"] = val
        if temps["cpu"] is None:
            for hw in sorted(glob.glob("/sys/class/hwmon/hwmon*")):
                if read_str(os.path.join(hw, "name")) == "acpitz":
                    t_raw = read_int(os.path.join(hw, "temp1_input"))
                    if t_raw is not None:
                        temps["cpu"] = round(t_raw / 1000.0, 1)
                        break
        self.temps = temps

        cur_khz = read_int("/sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq")
        max_khz = read_int("/sys/devices/system/cpu/cpu0/cpufreq/cpuinfo_max_freq")
        ratio = round(cur_khz / max_khz, 3) if (cur_khz and max_khz and max_khz > 0) else None
        self.cpu_freq = {
            "cur_mhz": round(cur_khz / 1000.0) if cur_khz else None,
            "max_mhz": round(max_khz / 1000.0) if max_khz else None,
            "ratio": ratio,
        }

        throttle_paths = glob.glob("/sys/devices/system/cpu/cpu*/thermal_throttle/package_throttle_count")
        if throttle_paths:
            total_thr = 0
            for tp in throttle_paths:
                val = read_int(tp)
                if val is not None:
                    total_thr += val
            self.thermal_throttle_count = total_thr
        else:
            self.thermal_throttle_count = None

    def update_battery(self) -> None:
        ps = read_power_supply()
        fuel = compute_fuel_rank(
            ps["capacity"],
            ps["status"],
            power_now_uw=ps["power_now_uw"],
            energy_now_uwh=ps["energy_now_uwh"],
            energy_full_uwh=ps["energy_full_uwh"],
            energy_full_design_uwh=ps["energy_full_design_uwh"],
            cycle_count=ps["cycle_count"],
            ac_online=ps["ac_online"],
            smoothed_power_w=self.smoothed_power_w,
        )
        if fuel.get("smoothed_power_w") is not None:
            self.smoothed_power_w = float(fuel["smoothed_power_w"])
        self.fuel = fuel

    def update_power_profile(self) -> None:
        self.power_profile = read_active_power_profile()

    def update_disks(self) -> None:
        mounts = ["/"]
        home_stat = os.stat("/home") if os.path.isdir("/home") else None
        root_stat = os.stat("/")
        if home_stat and home_stat.st_dev != root_stat.st_dev:
            mounts.append("/home")
        out: list[dict[str, Any]] = []
        for m in mounts:
            try:
                u = shutil.disk_usage(m)
                pct = round(100.0 * u.used / u.total, 1) if u.total else 0.0
                out.append({
                    "mount": m,
                    "used_gib": round(u.used / 1_073_741_824, 1),
                    "free_gib": round(u.free / 1_073_741_824, 1),
                    "total_gib": round(u.total / 1_073_741_824, 1),
                    "percent": pct,
                })
            except OSError:
                continue
        self.disks = out

    def update_processes(self) -> None:
        names: set[str] = set()
        try:
            for entry in os.listdir("/proc"):
                if not entry.isdigit():
                    continue
                comm = read_str(f"/proc/{entry}/comm")
                if comm:
                    names.add(comm.lower())
        except OSError:
            pass
        self.process_names = sorted(names)

    def update_vpn(self) -> None:
        meta_oper = read_str("/sys/class/net/Meta/operstate")
        meta_flags = read_str("/sys/class/net/Meta/flags")
        if meta_oper is not None:
            meta_up = meta_oper.lower() in ("up", "unknown")
            if not meta_up and meta_flags and meta_flags.startswith("0x"):
                try:
                    meta_up = bool(int(meta_flags, 16) & 0x1)
                except ValueError:
                    pass
        else:
            rc, out = run_cmd(["ip", "-br", "link", "show", "Meta"], timeout=1.5)
            meta_up = (rc == 0 and "UP" in out)

        cfg, err = mihomo_request("GET", "/configs")
        if cfg is not None:
            tun = cfg.get("tun") or {}
            tun_en = bool(tun.get("enable", False))
            mode = str(cfg.get("mode", "unknown"))
            dev = str(tun.get("device", "Meta"))
            if tun_en and meta_up:
                self.vpn = {
                    "state": "connected",
                    "label": f"VPN ON ({mode})",
                    "device": dev,
                    "tun_enable": True,
                    "meta_up": True,
                    "mode": mode,
                    "error": "",
                }
            elif tun_en:
                self.vpn = {
                    "state": "connecting",
                    "label": "VPN INIT",
                    "device": dev,
                    "tun_enable": True,
                    "meta_up": False,
                    "mode": mode,
                    "error": "TUN enabled, waiting for Meta interface",
                }
            else:
                self.vpn = {
                    "state": "disconnected",
                    "label": "VPN OFF",
                    "device": dev,
                    "tun_enable": False,
                    "meta_up": meta_up,
                    "mode": mode,
                    "error": "",
                }
        else:
            # Check if Koala Clash process exists without subprocess
            app_running = any("koala-clash" in p for p in self.process_names)
            if app_running:
                self.vpn = {
                    "state": "connecting",
                    "label": "VPN STARTING",
                    "device": "Meta",
                    "tun_enable": False,
                    "meta_up": meta_up,
                    "mode": "unknown",
                    "error": err or "Waiting for Mihomo socket",
                }
            else:
                self.vpn = {
                    "state": "disconnected",
                    "label": "VPN OFF",
                    "device": "Meta",
                    "tun_enable": False,
                    "meta_up": meta_up,
                    "mode": "unknown",
                    "error": err or "Koala Clash is not running",
                }

    def update_air_and_net_status(self) -> None:
        if not shutil.which("nmcli"):
            return
        rc_c, conn_out = run_cmd(["nmcli", "networking", "connectivity"], timeout=1.5)
        if rc_c == 0 and conn_out:
            conn = conn_out.strip().lower()
            self.net["connectivity"] = conn
            self.net["internet_ok"] = (conn == "full")

        rc_w, wifi_out = run_cmd(["nmcli", "radio", "wifi"], timeout=1.5)
        wifi_en: bool | None = None
        if rc_w == 0 and wifi_out:
            wifi_en = wifi_out.strip().lower() == "enabled"

        ssid = ""
        rc_s, act_out = run_cmd(["nmcli", "-t", "-f", "NAME,TYPE", "connection", "show", "--active"], timeout=1.5)
        if rc_s == 0 and act_out:
            for line in act_out.splitlines():
                parts = line.split(":")
                if len(parts) >= 2 and parts[1] == "802-11-wireless":
                    ssid = parts[0]
                    break

        bt_en: bool | None = None
        if shutil.which("rfkill"):
            rc_b, bt_out = run_cmd(["rfkill", "list", "bluetooth"], timeout=1.5)
            if rc_b == 0 and bt_out:
                bt_en = "Soft blocked: no" in bt_out

        self.net["wifi_ssid"] = ssid
        self.air = {
            "wifi_enabled": wifi_en,
            "wifi_ssid": ssid,
            "bt_enabled": bt_en,
        }

    def update_audio(self) -> None:
        if not shutil.which("wpctl"):
            return
        rc, out = run_cmd(["wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@"], timeout=1.5)
        if rc == 0 and out.startswith("Volume:"):
            parts = out.split()
            try:
                vol = int(round(float(parts[1]) * 100))
                self.audio = {"volume": vol, "muted": "[MUTED]" in out}
            except (IndexError, ValueError):
                pass

    def update_diagnostics_sources(self) -> None:
        failed: list[dict[str, str]] = []
        if shutil.which("systemctl"):
            for scope_args, scope_lbl in (([], "system"), (["--user"], "user")):
                rc, out = run_cmd(
                    ["systemctl", *scope_args, "--failed", "--no-legend", "--plain", "--no-pager"],
                    timeout=2.0,
                )
                if rc != 0 or not out:
                    continue
                for ln in out.splitlines():
                    ln = ln.strip()
                    if not ln or ln.startswith("Failed to connect") or ln.startswith("System has not"):
                        continue
                    parts = ln.split(None, 4)
                    if len(parts) < 4:
                        continue
                    failed.append({
                        "unit": parts[0],
                        "scope": scope_lbl,
                        "state": parts[3],
                        "raw": ln,
                    })
        self.failed_units = failed[:10]

        k_errors: list[str] = []
        s_errors: list[dict[str, str]] = []
        if shutil.which("journalctl"):
            rc_k, out_k = run_cmd(
                ["journalctl", "-b", "-k", "-p", "3", "-n", "25", "--no-pager", "--output=short"],
                timeout=2.5,
            )
            if rc_k == 0 and out_k:
                seen_k: set[str] = set()
                for ln in out_k.splitlines():
                    ln = ln.strip()
                    if not ln or ln.startswith("--"):
                        continue
                    if ln not in seen_k:
                        seen_k.add(ln)
                        k_errors.append(ln)

            rc_s, out_s = run_cmd(
                ["journalctl", "-p", "3", "--since", "15 minutes ago", "-n", "10", "--no-pager", "--output=short"],
                timeout=2.5,
            )
            if rc_s == 0 and out_s:
                seen_s: set[str] = set()
                for ln in out_s.splitlines():
                    ln = ln.strip()
                    if not ln or ln.startswith("--"):
                        continue
                    parts = ln.split(None, 4)
                    if len(parts) >= 5:
                        ts_str = f"{parts[0]} {parts[1]} {parts[2]}"
                        unit_part, _, msg_part = parts[4].partition(": ")
                        key = f"{unit_part.split('[')[0]}:{msg_part[:60]}"
                        if key not in seen_s:
                            seen_s.add(key)
                            s_errors.append({"ts": ts_str, "unit": unit_part, "msg": msg_part or parts[4]})

        self.kernel_errors = k_errors[:20]
        self.service_errors = s_errors[:8]

        smart_data = load_json(self.paths.smart_cache_file, None)
        self.smart = smart_data if isinstance(smart_data, dict) else None

    def update_v1_log(self) -> None:
        if not shutil.which("journalctl"):
            return
        rc, out = run_cmd(
            [
                "journalctl",
                "-b",
                "-n",
                "48",
                "--no-pager",
                "--output=json",
                "--output-fields=PRIORITY,SYSLOG_IDENTIFIER,_COMM,_SYSTEMD_UNIT,_SYSTEMD_USER_UNIT,MESSAGE,__REALTIME_TIMESTAMP",
            ],
            timeout=2.0,
        )
        if rc != 0 or not out:
            return
        entries: list[dict[str, Any]] = []
        for line in out.splitlines():
            line = line.strip()
            if not line:
                continue
            try:
                raw_obj = json.loads(line)
            except ValueError:
                continue
            if not isinstance(raw_obj, dict):
                continue
            entry = format_v1_log_entry(raw_obj)
            if entry is None:
                continue
            if entries and entries[-1]["tag"] == entry["tag"] and entries[-1]["msg"] == entry["msg"]:
                continue
            entries.append(entry)
        self.v1_log = entries[-14:]

    def read_idle_state(self) -> dict[str, Any]:
        idle = load_json(self.paths.idle_state_file, None)
        if isinstance(idle, dict):
            return {"idle": bool(idle.get("idle", False)), "since": float(idle.get("since", 0.0))}
        return {"idle": False, "since": 0.0}

    def read_clock(self, now: float) -> dict[str, Any]:
        up_raw = read_str("/proc/uptime")
        up_sec = 0
        if up_raw:
            try:
                up_sec = int(float(up_raw.split()[0]))
            except ValueError:
                up_sec = 0
        sess_sec = max(0, int(now - self.session_start_ts))
        return {
            "uptime_sec": up_sec,
            "uptime_text": format_uptime(up_sec),
            "session_sec": sess_sec,
            "session_text": format_uptime(sess_sec),
        }

    def collect(self, now: float | None = None, *, force: bool = False) -> dict[str, Any]:
        ts = float(now if now is not None else time.time())
        idle_info = self.read_idle_state()
        is_sleeping = idle_info["idle"] or self.screen_locked
        mult = 5.0 if is_sleeping else (2.0 if self.fuel.get("on_battery") else 1.0)

        if self._due("cpu_mem", 1.0 * mult, ts, force):
            self.update_cpu_mem()
            self._mark("cpu_mem", ts)
        if self._due("net_rate", 1.0 * mult, ts, force):
            self.update_net_throughput(ts)
            self._mark("net_rate", ts)
        if self._due("gpu_temp", 2.0 * mult, ts, force):
            self.update_gpu_thermals()
            self._mark("gpu_temp", ts)
        if self._due("battery", 3.0 * mult, ts, force):
            self.update_battery()
            self._mark("battery", ts)
        if self._due("procs", 4.0 * mult, ts, force):
            self.update_processes()
            self._mark("procs", ts)
        if self._due("vpn", 3.0 * mult, ts, force):
            self.update_vpn()
            self._mark("vpn", ts)
        if self._due("power_profile", 5.0 * mult, ts, force):
            self.update_power_profile()
            self._mark("power_profile", ts)
        if self._due("air", 8.0 * mult, ts, force):
            self.update_air_and_net_status()
            self._mark("air", ts)
        if self._due("audio", 5.0 * mult, ts, force):
            self.update_audio()
            self._mark("audio", ts)
        if self._due("disks", 15.0 * mult, ts, force):
            self.update_disks()
            self._mark("disks", ts)
        if self._due("diag", 12.0 * mult, ts, force):
            self.update_diagnostics_sources()
            self._mark("diag", ts)
        if self._due("v1_log", 4.0 * mult, ts, force):
            self.update_v1_log()
            self._mark("v1_log", ts)

        with self.lock:
            layout_copy = dict(self.layout_state)
            locked = self.screen_locked

        return {
            "cpu_percent": self.cpu_percent,
            "ram": dict(self.ram),
            "swap_percent": self.swap_percent,
            "load_1m": self.load_1m,
            "gpu_percent": self.gpu_percent,
            "temps": dict(self.temps),
            "cpu_freq": dict(self.cpu_freq),
            "thermal_throttle_count": self.thermal_throttle_count,
            "disks": [dict(d) for d in self.disks],
            "disk": dict(self.disks[0]) if self.disks else {},
            "net": dict(self.net),
            "air": dict(self.air),
            "vpn": dict(self.vpn),
            "power_profile": self.power_profile,
            "fuel": dict(self.fuel),
            "audio": dict(self.audio),
            "failed_units": [dict(u) for u in self.failed_units],
            "kernel_errors": list(self.kernel_errors),
            "service_errors": [dict(e) for e in self.service_errors],
            "smart": dict(self.smart) if self.smart else None,
            "process_names": list(self.process_names),
            "v1_log": [dict(e) for e in self.v1_log],
            "idle": {**idle_info, "screen_locked": locked},
            "layout": layout_copy,
            "clock": self.read_clock(ts),
        }

    def start_dbus_listeners(self) -> None:
        """Listen to KDE keyboard layout & ScreenSaver lock signals when available."""
        def _worker() -> None:
            try:
                import dbus  # type: ignore
                from dbus.mainloop.glib import DBusGMainLoop  # type: ignore
                from gi.repository import GLib  # type: ignore

                DBusGMainLoop(set_as_default=True)
                bus = dbus.SessionBus()

                # Keyboard layout changes
                try:
                    kb_obj = bus.get_object("org.kde.keyboard", "/Layouts")
                    kb_iface = dbus.Interface(kb_obj, "org.kde.KeyboardLayouts")

                    def refresh_layouts() -> None:
                        try:
                            lst = kb_iface.getLayoutsList()
                            self.layouts_list = [(str(x[0]).upper(), str(x[2])) for x in lst]
                        except Exception:
                            pass

                    refresh_layouts()
                    idx = int(kb_iface.getLayout())
                    code, name = self.layouts_list[idx] if 0 <= idx < len(self.layouts_list) else ("??", "Unknown")
                    with self.lock:
                        self.layout_state = {"code": code, "name": name, "seq": self.layout_seq}

                    def on_layout_changed(new_idx: int) -> None:
                        ni = int(new_idx)
                        if ni >= len(self.layouts_list):
                            refresh_layouts()
                        c, n = self.layouts_list[ni] if 0 <= ni < len(self.layouts_list) else ("??", "Unknown")
                        self.layout_seq += 1
                        with self.lock:
                            self.layout_state = {"code": c, "name": n, "seq": self.layout_seq}

                    bus.add_signal_receiver(
                        on_layout_changed,
                        signal_name="layoutChanged",
                        dbus_interface="org.kde.KeyboardLayouts",
                        path="/Layouts",
                    )
                except Exception:
                    pass

                # Screen lock changes
                def on_lock_changed(active: bool) -> None:
                    with self.lock:
                        self.screen_locked = bool(active)

                bus.add_signal_receiver(
                    on_lock_changed,
                    signal_name="ActiveChanged",
                    dbus_interface="org.freedesktop.ScreenSaver",
                )
                GLib.MainLoop().run()
            except Exception:
                return

        t = threading.Thread(target=_worker, daemon=True)
        t.start()


_UNIT_LOG_RE = re.compile(r"^[A-Za-z0-9@._:-]+$")
_ANSI_RE = re.compile(r"\x1b\[[0-9;]*[A-Za-z]")
_V1_LOG_NOISE_SUBSTRINGS = (
    "left-over process",
    "unclean termination",
    "remains running after unit stopped",
    "Notification to send to backend contains invalid XML",
    "Member visible of the object",
    "Member enabled of the object",
    "QFont::setPixelSize",
    "Unable to assign [undefined]",
    "IPC panel_width=",
    "IPC panel_toggle",
)
_V1_IDENT_ALIAS = {
    "NetworkManager": "nm",
    "wpa_supplicant": "wpa",
    "systemd-logind": "logind",
    "systemd-resolved": "dns",
    "systemd-udevd": "udev",
    "systemd-journald": "journal",
    "plasmashell": "plasma",
    "kwin_wayland": "kwin",
    "PackageKit": "pkgkit",
    "upowerd": "upower",
    "power-profiles-daemon": "ppd",
    "dbus-broker": "dbus",
    "wireplumber": "audio",
    "smile-daemon": "v1-core",
    "smile_daemon.py": "v1-core",
}


def classify_v1_module(unit: str, ident: str, msg: str) -> str:
    """Map Linux systemd unit/identifier strings to V1 internal subsystem tags."""
    src = f"{unit} {ident}".lower()
    if (
        "smile-daemon" in src
        or "smile_daemon" in src
        or "smile-idle" in src
        or msg.startswith("[SmileOS]")
    ):
        return "V1.OS"
    if ident.lower() == "kernel" or any(
        k in src for k in ("kernel", "udev", "acpi", "thermal", "irq", "microcode")
    ):
        return "CORE"
    if any(
        k in src
        for k in (
            "kwin",
            "plasmashell",
            "amdgpu",
            "i915",
            "nvidia",
            "drm",
            "kscreen",
            "xdg-desktop-portal",
            "wayland",
        )
    ):
        return "OPTICS"
    if any(
        k in src
        for k in (
            "networkmanager",
            "wpa_supplicant",
            "mihomo",
            "koala-clash",
            "resolved",
            "bluetooth",
            "avahi",
            "dnsmasq",
            "modemmanager",
        )
    ):
        return "UPLINK"
    if any(
        k in src
        for k in ("upower", "power-profiles", "powerdevil", "logind", "acpid", "tlp")
    ):
        return "POWER"
    if any(
        k in src
        for k in ("nvme", "udisks", "smartd", "btrfs", "ext4", "fsck", "mount", "lvm", "fstrim")
    ):
        return "STORAGE"
    if any(k in src for k in ("pipewire", "wireplumber", "pulseaudio", "alsa")):
        return "AUDIO"
    return "SYS"


def format_v1_log_entry(raw_entry: dict[str, Any]) -> dict[str, Any] | None:
    """Format a journalctl JSON entry into a compact V1 telemetry log row."""
    raw_msg = raw_entry.get("MESSAGE")
    if isinstance(raw_msg, list):
        try:
            msg = bytes(int(b) & 0xFF for b in raw_msg).decode("utf-8", "replace")
        except (TypeError, ValueError):
            return None
    else:
        msg = str(raw_msg or "")

    msg = _ANSI_RE.sub("", msg)
    msg = " ".join(msg.split())
    if not msg:
        return None
    for noise in _V1_LOG_NOISE_SUBSTRINGS:
        if noise in msg:
            return None

    unit = str(raw_entry.get("_SYSTEMD_UNIT") or raw_entry.get("_SYSTEMD_USER_UNIT") or "")
    ident = str(raw_entry.get("SYSLOG_IDENTIFIER") or raw_entry.get("_COMM") or "").strip()
    tag = classify_v1_module(unit, ident, msg)

    raw_ts = raw_entry.get("__REALTIME_TIMESTAMP")
    try:
        epoch = int(raw_ts) / 1_000_000.0 if raw_ts is not None else time.time()
    except (TypeError, ValueError):
        epoch = time.time()
    ts = time.strftime("%H:%M:%S", time.localtime(epoch))

    raw_prio = raw_entry.get("PRIORITY")
    try:
        prio = int(raw_prio) if raw_prio is not None else 6
    except (TypeError, ValueError):
        prio = 6

    if prio <= 3:
        sev = "CRIT"
        color = "#FF001E"
        msg_color = "#FF6B7A"
    elif prio == 4:
        sev = "WARN"
        color = "#FFD600"
        msg_color = "#FFE680"
    else:
        sev = "OK"
        if tag == "V1.OS":
            color = "#FF001E"
        elif tag in ("UPLINK", "STORAGE", "AUDIO"):
            color = "#38BDF8"
        elif tag in ("CORE", "OPTICS", "POWER"):
            color = "#FFFFFF"
        else:
            color = "#9A9A9A"
        if tag == "V1.OS":
            msg_color = "#FFFFFF"
        elif tag != "SYS":
            msg_color = "#C8C8C8"
        else:
            msg_color = "#B0B0B0"

    if msg.startswith("[SmileOS] "):
        msg = msg[len("[SmileOS] "):]
    short_ident = _V1_IDENT_ALIAS.get(ident, ident[:12])
    if short_ident and not msg.lower().startswith(short_ident.lower()):
        text = f"{short_ident}: {msg}"
    else:
        text = msg
    if len(text) > 74:
        text = text[:73].rstrip() + "…"

    return {
        "epoch": epoch,
        "ts": ts,
        "tag": tag,
        "sev": sev,
        "color": color,
        "msg_color": msg_color,
        "msg": text,
    }


def read_kernel_log(limit: int = 100) -> list[str]:
    """Read recent boot kernel warnings & errors via journalctl (read-only)."""
    n = max(1, min(200, int(limit)))
    rc, out = run_cmd(["journalctl", "-b", "-k", "-p", "warning", "--no-pager", "-n", str(n)], timeout=2.5)
    if rc != 0:
        return [f"journalctl unavailable (exit {rc})"]
    lines = [ln.rstrip() for ln in out.splitlines() if ln.strip()]
    return lines if lines else ["No kernel warnings or errors recorded in current boot."]


def read_unit_log(scope: str, unit: str, limit: int = 80) -> list[str]:
    """Read recent systemd unit journal lines (read-only, strict allowlist)."""
    sc = str(scope or "").strip().lower()
    un = str(unit or "").strip()
    if sc not in ("system", "user") or not _UNIT_LOG_RE.match(un):
        return ["Invalid unit log request."]
    n = max(1, min(150, int(limit)))
    cmd = ["journalctl"]
    if sc == "user":
        cmd.append("--user")
    cmd.extend(["-u", un, "-n", str(n), "--no-pager"])
    rc, out = run_cmd(cmd, timeout=2.5)
    if rc != 0:
        return [f"journalctl unavailable for {un} (exit {rc})"]
    lines = [ln.rstrip() for ln in out.splitlines() if ln.strip()]
    return lines if lines else [f"No recent log entries for {un}."]
