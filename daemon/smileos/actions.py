"""Safe system control actions for SmileOS (no shell=True, strict allowlists)."""

from __future__ import annotations

import os
import re
import shutil
import subprocess
import time
from typing import Any

from .auto_power import PROFILE_TO_SYS, VALID_USER_MODES
from .collectors import mihomo_request, read_str, set_system_power_profile
from .config import SmilePaths, get_paths, load_state, save_state

UNIT_NAME_RE = re.compile(r"^[A-Za-z0-9@._:-]+$")

LAUNCH_TARGETS: dict[str, list[str]] = {
    "dolphin": ["dolphin"],
    "konsole": ["konsole", "--profile", "SmileOS"],
    "firefox": ["firefox"],
    "vscode": [os.path.expanduser("~/.local/bin/code")],
    "kwrite": ["kwrite"],
    "sysmon": ["plasma-systemmonitor"],
    "settings": ["systemsettings"],
    "kcm-appearance": ["systemsettings", "kcm_lookandfeel"],
    "kcm-network": ["systemsettings", "kcm_networkmanagement"],
    "kcm-power": ["systemsettings", "kcm_powerdevilprofilesconfig"],
    "kcm-audio": ["systemsettings", "kcm_pulseaudio"],
    "lock": ["loginctl", "lock-session"],
    "suspend": ["systemctl", "suspend"],
}


def _launch_detached(cmd: list[str]) -> dict[str, Any]:
    if not cmd:
        return {"ok": False, "error": "Empty command"}
    exe = cmd[0]
    if not os.path.isabs(exe) and shutil.which(exe) is None:
        return {"ok": False, "error": f"Executable not found: {exe}"}
    if os.path.isabs(exe) and not os.path.isfile(exe):
        return {"ok": False, "error": f"Executable not found: {exe}"}

    spawn_cmd = cmd
    user_bus = os.path.join(os.environ.get("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}"), "bus")
    if shutil.which("systemd-run") and (os.environ.get("DBUS_SESSION_BUS_ADDRESS") or os.path.exists(user_bus)):
        spawn_cmd = ["systemd-run", "--user", "--scope", "--collect", "--quiet", "--", *cmd]

    try:
        subprocess.Popen(
            spawn_cmd,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )
        return {"ok": True}
    except Exception as exc:
        return {"ok": False, "error": str(exc)}


def launch_target(target: str) -> dict[str, Any]:
    cmd = LAUNCH_TARGETS.get(target)
    if not cmd:
        return {"ok": False, "error": f"Unknown launch target: {target}"}
    return _launch_detached(cmd)


def launch_desktop_app(desktop_id: str) -> dict[str, Any]:
    if (
        not desktop_id
        or "/" in desktop_id
        or "\\" in desktop_id
        or ".." in desktop_id
        or not desktop_id.endswith(".desktop")
    ):
        return {"ok": False, "error": "Invalid desktop id"}
    if shutil.which("gtk-launch"):
        res = _launch_detached(["gtk-launch", desktop_id])
        if res.get("ok"):
            return res
    app_dirs = (
        os.path.expanduser("~/.local/share/applications"),
        os.path.expanduser("~/.local/share/flatpak/exports/share/applications"),
        "/usr/local/share/applications",
        "/var/lib/flatpak/exports/share/applications",
        "/usr/share/applications",
    )
    for d in app_dirs:
        path = os.path.join(d, desktop_id)
        if not os.path.isfile(path):
            continue
        if shutil.which("kioclient"):
            return _launch_detached(["kioclient", "exec", path])
        if shutil.which("gio"):
            return _launch_detached(["gio", "launch", path])
    return {"ok": False, "error": "No desktop launcher found"}


def set_power_mode(mode: str, paths: SmilePaths | None = None) -> dict[str, Any]:
    m = str(mode or "").strip().lower()
    if m not in VALID_USER_MODES:
        return {"ok": False, "error": f"Invalid power mode: {mode}"}
    p = paths or get_paths()
    state = load_state(p)
    state["power_mode"] = m
    save_state(state, p)
    if m == "auto":
        return {"ok": True, "mode": "auto", "error": ""}
    sys_prof = PROFILE_TO_SYS[m]
    ok, err = set_system_power_profile(sys_prof)
    return {"ok": ok, "mode": m, "sys_profile": sys_prof, "error": err}


def _current_tun_enabled() -> tuple[bool, bool, str]:
    cfg, err = mihomo_request("GET", "/configs")
    if cfg is None:
        return False, False, err
    tun = cfg.get("tun") or {}
    return True, bool(tun.get("enable", False)), ""


def vpn_set_enabled(target_enabled: bool, paths: SmilePaths | None = None) -> dict[str, Any]:
    p = paths or get_paths()
    state = load_state(p)
    state["vpn_desired_state"] = bool(target_enabled)
    save_state(state, p)

    reachable, _, err = _current_tun_enabled()
    if not reachable:
        if target_enabled and shutil.which("gtk-launch"):
            _launch_detached(["gtk-launch", "koala-clash"])
            return {"ok": True, "desired": True, "state": "connecting", "error": ""}
        return {"ok": not target_enabled, "desired": bool(target_enabled), "state": "disconnected", "error": err}

    _, patch_err = mihomo_request("PATCH", "/configs", {"tun": {"enable": bool(target_enabled)}})
    if patch_err:
        return {"ok": False, "desired": bool(target_enabled), "error": patch_err}
    time.sleep(0.3)
    meta_oper = read_str("/sys/class/net/Meta/operstate")
    return {
        "ok": True,
        "desired": bool(target_enabled),
        "meta_oper": meta_oper or "unknown",
        "error": "",
    }


def vpn_toggle(paths: SmilePaths | None = None) -> dict[str, Any]:
    reachable, tun_en, _ = _current_tun_enabled()
    if not reachable:
        return vpn_set_enabled(True, paths=paths)
    return vpn_set_enabled(not tun_en, paths=paths)


def set_right_panel_width(width: int) -> dict[str, Any]:
    """Set the SmileOS right vertical panel thickness to 40px (collapsed strip) or 272px (expanded)."""
    try:
        target = 40 if int(width) <= 72 else 272
    except (TypeError, ValueError):
        return {"ok": False, "error": f"Invalid right panel width: {width}"}
    qdbus = shutil.which("qdbus-qt6") or shutil.which("qdbus6")
    if not qdbus:
        return {"ok": False, "error": "qdbus-qt6 not found"}
    state_label = "collapsed" if target <= 72 else "expanded"
    script = (
        "var ps = panels();"
        "var res = 'none';"
        "for (var i = 0; i < ps.length; i++) {"
        "  if (ps[i].location === 'right') {"
        f"    ps[i].hiding = 'none'; ps[i].height = {target}; res = '{state_label}:' + ps[i].height;"
        "  }"
        "}"
        "print(res);"
    )
    try:
        res = subprocess.run(
            [qdbus, "org.kde.plasmashell", "/PlasmaShell", "org.kde.PlasmaShell.evaluateScript", script],
            capture_output=True,
            text=True,
            timeout=6.0,
            check=False,
        )
        return {"ok": res.returncode == 0, "state": (res.stdout or "").strip(), "error": (res.stderr or "").strip()}
    except Exception as exc:
        return {"ok": False, "error": str(exc)}


def toggle_right_panel() -> dict[str, Any]:
    """Toggle the SmileOS right vertical panel thickness between 272px and 40px (always visible)."""
    qdbus = shutil.which("qdbus-qt6") or shutil.which("qdbus6")
    if not qdbus:
        return {"ok": False, "error": "qdbus-qt6 not found"}
    script = (
        "var ps = panels();"
        "var res = 'none';"
        "for (var i = 0; i < ps.length; i++) {"
        "  if (ps[i].location === 'right') {"
        "    ps[i].hiding = 'none';"
        "    if (ps[i].height > 72) { ps[i].height = 40; res = 'collapsed:40'; }"
        "    else { ps[i].height = 272; res = 'expanded:272'; }"
        "  }"
        "}"
        "print(res);"
    )
    try:
        res = subprocess.run(
            [qdbus, "org.kde.plasmashell", "/PlasmaShell", "org.kde.PlasmaShell.evaluateScript", script],
            capture_output=True,
            text=True,
            timeout=6.0,
            check=False,
        )
        return {"ok": res.returncode == 0, "state": (res.stdout or "").strip(), "error": (res.stderr or "").strip()}
    except Exception as exc:
        return {"ok": False, "error": str(exc)}


def execute_damage_action(action_id: str, paths: SmilePaths | None = None) -> dict[str, Any]:
    """Execute a safe recovery action referenced by a DAMAGE REPORT incident."""
    act = str(action_id or "").strip()
    if not act:
        return {"ok": False, "error": "Empty action id"}

    if act == "vpn_reconnect":
        return vpn_set_enabled(True, paths=paths)
    if act == "open_kcm_network":
        return launch_target("kcm-network")
    if act == "open_sysmon":
        return launch_target("sysmon")
    if act == "open_files":
        return launch_target("dolphin")
    if act == "open_kernel_log":
        return _launch_detached([
            "konsole", "--hold", "--profile", "SmileOS",
            "-e", "journalctl", "-b", "-k", "-p", "warning", "--no-pager", "-n", "120",
        ])
    if act.startswith("power_mode:"):
        mode = act.split(":", 1)[1].strip()
        return set_power_mode(mode, paths=paths)
    if act.startswith("restart_user_unit:"):
        unit = act.split(":", 1)[1].strip()
        if not UNIT_NAME_RE.match(unit):
            return {"ok": False, "error": "Invalid unit name"}
        try:
            res = subprocess.run(
                ["systemctl", "--user", "restart", unit],
                capture_output=True,
                text=True,
                timeout=6.0,
                check=False,
            )
            return {"ok": res.returncode == 0, "error": (res.stderr or "").strip()}
        except Exception as exc:
            return {"ok": False, "error": str(exc)}
    if act.startswith("open_unit_log:"):
        parts = act.split(":", 2)
        if len(parts) != 3:
            return {"ok": False, "error": "Malformed open_unit_log action"}
        scope, unit = parts[1], parts[2]
        if scope not in ("system", "user") or not UNIT_NAME_RE.match(unit):
            return {"ok": False, "error": "Invalid unit log target"}
        cmd = ["konsole", "--hold", "--profile", "SmileOS", "-e", "journalctl"]
        if scope == "user":
            cmd.append("--user")
        cmd.extend(["-u", unit, "-n", "100", "--no-pager"])
        return _launch_detached(cmd)

    return {"ok": False, "error": f"Unsupported action: {act}"}
