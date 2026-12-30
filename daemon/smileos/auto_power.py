"""POWER PROFILE: AUTO rule engine with hysteresis and cooldown."""

from __future__ import annotations

import copy
import time
from typing import Any

from .config import SmilePaths, atomic_write_json, get_paths, load_json

PROFILE_TO_SYS: dict[str, str] = {
    "survival": "power-saver",
    "standard": "balanced",
    "overdrive": "performance",
}

SYS_TO_PROFILE: dict[str, str] = {v: k for k, v in PROFILE_TO_SYS.items()}

VALID_USER_MODES: tuple[str, ...] = ("survival", "standard", "overdrive", "auto")

DEFAULT_RULES: list[dict[str, Any]] = [
    {
        "id": "thermal_guard",
        "name": "Thermal Guard",
        "enabled": True,
        "profile": "survival",
        "emergency": True,
        "conditions": {
            "cpu_temp_gte": 90.0,
        },
        "release": {
            "cpu_temp_lte": 80.0,
        },
    },
    {
        "id": "low_battery",
        "name": "Low Battery Save",
        "enabled": True,
        "profile": "survival",
        "conditions": {
            "on_battery": True,
            "battery_lte": 25,
        },
    },
    {
        "id": "gaming_ac",
        "name": "Heavy / Game on AC",
        "enabled": True,
        "profile": "overdrive",
        "conditions": {
            "ac_online": True,
            "process_any": [
                "ultrakill",
                "wine64-preloader",
                "gamescope",
                "blender",
                "ffmpeg",
                "cargo",
            ],
        },
    },
    {
        "id": "battery_default",
        "name": "Battery Default",
        "enabled": True,
        "profile": "survival",
        "conditions": {
            "on_battery": True,
        },
    },
    {
        "id": "ac_default",
        "name": "AC Default",
        "enabled": True,
        "profile": "standard",
        "conditions": {
            "ac_online": True,
        },
    },
]


def _validate_rules(rules: Any) -> list[dict[str, Any]]:
    if not isinstance(rules, list):
        return copy.deepcopy(DEFAULT_RULES)
    valid: list[dict[str, Any]] = []
    for idx, rule in enumerate(rules):
        if not isinstance(rule, dict):
            continue
        prof = str(rule.get("profile", "")).lower()
        if prof not in PROFILE_TO_SYS:
            continue
        conds = rule.get("conditions")
        if not isinstance(conds, dict):
            continue
        item: dict[str, Any] = {
            "id": str(rule.get("id") or f"rule_{idx}"),
            "name": str(rule.get("name") or f"Rule {idx + 1}"),
            "enabled": bool(rule.get("enabled", True)),
            "profile": prof,
            "conditions": dict(conds),
        }
        if rule.get("emergency"):
            item["emergency"] = True
        if isinstance(rule.get("release"), dict):
            item["release"] = dict(rule["release"])
        valid.append(item)
    return valid or copy.deepcopy(DEFAULT_RULES)


def _match_conditions(conds: dict[str, Any], metrics: dict[str, Any]) -> bool:
    fuel = metrics.get("fuel") or {}
    temps = metrics.get("temps") or {}
    procs = [str(p).lower() for p in (metrics.get("process_names") or [])]

    on_battery = bool(fuel.get("on_battery", False))
    ac_online = bool(fuel.get("ac_online", not on_battery))
    bat_pct = fuel.get("percent")
    cpu_temp = temps.get("cpu")

    if "on_battery" in conds and bool(conds["on_battery"]) != on_battery:
        return False
    if "ac_online" in conds and bool(conds["ac_online"]) != ac_online:
        return False
    if "battery_lte" in conds:
        if bat_pct is None or bat_pct > int(conds["battery_lte"]):
            return False
    if "battery_gte" in conds:
        if bat_pct is None or bat_pct < int(conds["battery_gte"]):
            return False
    if "cpu_temp_gte" in conds:
        if cpu_temp is None or cpu_temp < float(conds["cpu_temp_gte"]):
            return False
    if "process_any" in conds:
        needles = [str(x).lower().strip() for x in (conds["process_any"] or []) if str(x).strip()]
        if not needles:
            return False
        if not any(any(n in pname for n in needles) for pname in procs):
            return False
    return True


def _release_satisfied(release: dict[str, Any], metrics: dict[str, Any]) -> bool:
    temps = metrics.get("temps") or {}
    cpu_temp = temps.get("cpu")
    if "cpu_temp_lte" in release:
        if cpu_temp is None:
            return True
        return cpu_temp <= float(release["cpu_temp_lte"])
    return True


class AutoPowerEngine:
    """Evaluates ordered power rules with thermal hysteresis and cooldown."""

    def __init__(
        self,
        rules: list[dict[str, Any]] | None = None,
        *,
        cooldown_sec: float = 15.0,
    ) -> None:
        self.rules: list[dict[str, Any]] = _validate_rules(rules) if rules is not None else copy.deepcopy(DEFAULT_RULES)
        self.cooldown_sec = max(0.0, float(cooldown_sec))
        self.current_profile: str | None = None
        self.last_switch_ts: float = 0.0
        self.active_latch_rule: str | None = None
        self.last_matched_rule: str = ""

    @classmethod
    def from_config(cls, paths: SmilePaths | None = None, *, cooldown_sec: float = 15.0) -> "AutoPowerEngine":
        p = paths or get_paths()
        data = load_json(p.auto_rules_file, None)
        if isinstance(data, dict) and isinstance(data.get("rules"), list):
            cd = float(data.get("cooldown_sec", cooldown_sec))
            return cls(data["rules"], cooldown_sec=cd)
        if isinstance(data, list):
            return cls(data, cooldown_sec=cooldown_sec)
        return cls(None, cooldown_sec=cooldown_sec)

    def save_config(self, paths: SmilePaths | None = None) -> None:
        p = paths or get_paths()
        atomic_write_json(
            p.auto_rules_file,
            {"cooldown_sec": self.cooldown_sec, "rules": self.rules},
            indent=2,
            mode=0o600,
        )

    def set_rules(self, rules: list[dict[str, Any]]) -> list[dict[str, Any]]:
        self.rules = _validate_rules(rules)
        return copy.deepcopy(self.rules)

    def evaluate(
        self,
        metrics: dict[str, Any],
        now: float | None = None,
        *,
        current_sys_profile: str | None = None,
    ) -> dict[str, Any]:
        ts = float(now if now is not None else time.time())
        if current_sys_profile and current_sys_profile in SYS_TO_PROFILE and self.current_profile is None:
            self.current_profile = SYS_TO_PROFILE[current_sys_profile]

        # Check active emergency/hysteresis latch first.
        if self.active_latch_rule:
            latched = next((r for r in self.rules if r["id"] == self.active_latch_rule and r.get("enabled", True)), None)
            if latched and latched.get("release"):
                if not _release_satisfied(latched["release"], metrics):
                    target = latched["profile"]
                    return {
                        "profile": target,
                        "sys_profile": PROFILE_TO_SYS[target],
                        "matched_rule": latched["id"],
                        "matched_rule_name": latched["name"],
                        "should_switch": target != self.current_profile,
                        "latched": True,
                    }
            self.active_latch_rule = None

        matched: dict[str, Any] | None = None
        for rule in self.rules:
            if not rule.get("enabled", True):
                continue
            if _match_conditions(rule["conditions"], metrics):
                matched = rule
                break

        if matched is None:
            fallback = "standard"
            return {
                "profile": fallback,
                "sys_profile": PROFILE_TO_SYS[fallback],
                "matched_rule": "",
                "matched_rule_name": "Default",
                "should_switch": False,
                "latched": False,
            }

        target = matched["profile"]
        is_emergency = bool(matched.get("emergency", False))
        if is_emergency and matched.get("release"):
            self.active_latch_rule = matched["id"]

        in_cooldown = (
            self.current_profile is not None
            and target != self.current_profile
            and not is_emergency
            and (ts - self.last_switch_ts) < self.cooldown_sec
        )

        should_switch = (target != self.current_profile) and not in_cooldown
        if should_switch:
            self.current_profile = target
            self.last_switch_ts = ts
            self.last_matched_rule = matched["id"]

        return {
            "profile": target,
            "sys_profile": PROFILE_TO_SYS[target],
            "matched_rule": matched["id"],
            "matched_rule_name": matched["name"],
            "should_switch": should_switch,
            "in_cooldown": in_cooldown,
            "latched": is_emergency,
        }
