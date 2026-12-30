"""Paths, constants, and atomic JSON helpers for SmileOS."""

from __future__ import annotations

import json
import os
import tempfile
from dataclasses import dataclass
from typing import Any

BRAND = "SmileOS"
CODENAME = "V1"
VERSION = "0.1.0-alpha"

MIHOMO_SOCK = "/tmp/koala-clash-mihomo-api.sock"
SMART_CACHE_DEFAULT = "/var/cache/smileos/smart.json"
DEFAULT_HTTP_PORT = 17421


@dataclass(frozen=True)
class SmilePaths:
    config_dir: str
    data_dir: str
    runtime_dir: str

    @property
    def telemetry_file(self) -> str:
        return os.path.join(self.runtime_dir, "telemetry.json")

    @property
    def telemetry_tmp(self) -> str:
        return os.path.join(self.runtime_dir, "telemetry.json.tmp")

    @property
    def lock_file(self) -> str:
        return os.path.join(self.runtime_dir, "daemon.lock")

    @property
    def ipc_socket(self) -> str:
        return os.path.join(self.runtime_dir, "api.sock")

    @property
    def idle_state_file(self) -> str:
        return os.path.join(self.runtime_dir, "idle_state.json")

    @property
    def idle_lock_file(self) -> str:
        return os.path.join(self.runtime_dir, "idle_watch.lock")

    @property
    def state_file(self) -> str:
        return os.path.join(self.data_dir, "state.json")

    @property
    def auto_rules_file(self) -> str:
        return os.path.join(self.config_dir, "auto_rules.json")

    @property
    def smart_cache_file(self) -> str:
        return os.environ.get("SMILEOS_SMART_CACHE", SMART_CACHE_DEFAULT)


def _default_runtime_dir() -> str:
    xdg = os.environ.get("XDG_RUNTIME_DIR", "").strip()
    if xdg and os.path.isdir(xdg) and os.access(xdg, os.W_OK):
        return os.path.join(xdg, "smileos")
    uid = os.getuid() if hasattr(os, "getuid") else 0
    return f"/tmp/smileos-{uid}"


def get_paths() -> SmilePaths:
    config_dir = os.path.expanduser(
        os.environ.get("SMILEOS_CONFIG_DIR") or "~/.config/smileos"
    )
    data_dir = os.path.expanduser(
        os.environ.get("SMILEOS_DATA_DIR") or "~/.local/share/smileos"
    )
    runtime_dir = os.path.expanduser(
        os.environ.get("SMILEOS_RUNTIME_DIR") or _default_runtime_dir()
    )
    return SmilePaths(
        config_dir=config_dir,
        data_dir=data_dir,
        runtime_dir=runtime_dir,
    )


def ensure_dir(path: str, mode: int = 0o700) -> str:
    os.makedirs(path, mode=mode, exist_ok=True)
    return path


def load_json(path: str, default: Any = None) -> Any:
    try:
        with open(path, "r", encoding="utf-8") as fh:
            return json.load(fh)
    except Exception:
        return default


def atomic_write_json(path: str, payload: Any, *, indent: int | None = None, mode: int = 0o600) -> None:
    parent = os.path.dirname(path) or "."
    ensure_dir(parent)
    fd, tmp_path = tempfile.mkstemp(prefix=".tmp-", suffix=".json", dir=parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            json.dump(payload, fh, ensure_ascii=False, indent=indent)
            fh.flush()
            os.fsync(fh.fileno())
        os.chmod(tmp_path, mode)
        os.replace(tmp_path, path)
    except Exception:
        try:
            os.unlink(tmp_path)
        except OSError:
            pass
        raise


def cleanup_stale_tmp_files(directory: str) -> int:
    """Remove orphaned atomic-write temp files (.tmp-*.json) left by an abrupt power loss."""
    removed = 0
    if not directory or not os.path.isdir(directory):
        return 0
    try:
        for entry in os.scandir(directory):
            if entry.is_file(follow_symlinks=False) and entry.name.startswith(".tmp-") and entry.name.endswith(".json"):
                try:
                    os.unlink(entry.path)
                    removed += 1
                except OSError:
                    pass
    except OSError:
        return removed
    return removed


def default_state() -> dict[str, Any]:
    return {
        "vpn_desired_state": None,
        "power_mode": "standard",
        "damage_first_seen": {},
        "last_auto_rule": "",
        "last_auto_switch_ts": 0.0,
    }


def load_state(paths: SmilePaths | None = None) -> dict[str, Any]:
    p = paths or get_paths()
    base = default_state()
    loaded = load_json(p.state_file, {})
    if isinstance(loaded, dict):
        base.update(loaded)
        if not isinstance(base.get("damage_first_seen"), dict):
            base["damage_first_seen"] = {}
    return base


def save_state(state: dict[str, Any], paths: SmilePaths | None = None) -> None:
    p = paths or get_paths()
    atomic_write_json(p.state_file, state, indent=2, mode=0o600)
