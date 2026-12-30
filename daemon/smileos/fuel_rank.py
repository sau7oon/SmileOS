"""ULTRAKILL-inspired FUEL RANK calculation for battery telemetry."""

from __future__ import annotations

from typing import Any

# Ordered descending by minimum battery percentage (canonical ULTRAKILL style colors).
FUEL_RANKS: tuple[tuple[int, str, str], ...] = (
    (100, "ULTRAKILL", "#FFD700"),     # Gold
    (90, "SSSHitstorm", "#FF9E00"),    # Amber-Gold
    (80, "SSadistic", "#FF3B00"),      # Vermilion / Scarlet
    (65, "Supreme", "#FF001E"),        # ULTRAKILL Crimson Red
    (50, "Anarchic", "#FF6B00"),       # Vivid Orange
    (35, "Brutal", "#FFE600"),         # Canonical ULTRAKILL Yellow
    (20, "Chaotic", "#39E600"),        # Canonical ULTRAKILL Green
    (0, "Destructive", "#00A2FF"),     # Canonical ULTRAKILL Blue
)


def rank_for_percent(percent: int) -> tuple[str, str]:
    pct = max(0, min(100, int(percent)))
    for threshold, name, color in FUEL_RANKS:
        if pct >= threshold:
            return name, color
    return "Destructive", "#00A2FF"


def format_duration_hm(seconds: int | None) -> str:
    if seconds is None or seconds < 0:
        return "N/A"
    total_minutes = seconds // 60
    hours = total_minutes // 60
    minutes = total_minutes % 60
    return f"{hours:02d}:{minutes:02d}"


def compute_fuel_rank(
    capacity: int | None,
    status: str | None,
    *,
    power_now_uw: int | None = None,
    energy_now_uwh: int | None = None,
    energy_full_uwh: int | None = None,
    energy_full_design_uwh: int | None = None,
    cycle_count: int | None = None,
    ac_online: bool | None = None,
    smoothed_power_w: float | None = None,
) -> dict[str, Any]:
    """Compute FUEL RANK metrics from battery readings."""
    if capacity is None:
        return {
            "available": False,
            "percent": None,
            "rank": "AC DIRECT",
            "color": "#FFFFFF",
            "status": status or "External Power",
            "ac_online": True if ac_online is None else bool(ac_online),
            "on_battery": False,
            "power_draw_w": None,
            "smoothed_power_w": None,
            "time_remaining_sec": None,
            "time_remaining_text": "AC",
            "battery_health_pct": None,
            "cycle_count": None,
        }

    pct = max(0, min(100, int(capacity)))
    rank, color = rank_for_percent(pct)
    st = (status or "Unknown").strip() or "Unknown"
    if ac_online is None:
        ac_state = st != "Discharging"
    else:
        ac_state = bool(ac_online)
    on_battery = st == "Discharging" or not ac_state

    raw_power_w: float | None = None
    if power_now_uw is not None and power_now_uw >= 0:
        raw_power_w = power_now_uw / 1_000_000.0

    # EMA smoothing avoids jumpy ETA estimates while keeping power readout responsive.
    if raw_power_w is not None and raw_power_w > 0.05:
        if smoothed_power_w is not None and smoothed_power_w > 0.05:
            ema_w = (smoothed_power_w * 0.7) + (raw_power_w * 0.3)
        else:
            ema_w = raw_power_w
    elif smoothed_power_w is not None and smoothed_power_w > 0.05:
        ema_w = smoothed_power_w
    else:
        ema_w = raw_power_w

    power_draw_w = round(raw_power_w, 1) if raw_power_w is not None else None
    smoothed_out = round(ema_w, 2) if ema_w is not None else None

    health_pct: int | None = None
    if (
        energy_full_uwh is not None
        and energy_full_design_uwh is not None
        and energy_full_design_uwh > 0
        and energy_full_uwh >= 0
    ):
        health_pct = min(100, int(round((energy_full_uwh / energy_full_design_uwh) * 100.0)))

    eta_sec: int | None = None
    eta_text = "N/A"
    if st == "Full" or (pct >= 100 and ac_state and st != "Discharging"):
        eta_text = "FULL"
    elif st == "Discharging":
        if energy_now_uwh is not None and ema_w is not None and ema_w > 0.1:
            hours = (energy_now_uwh / 1_000_000.0) / ema_w
            eta_sec = max(0, int(hours * 3600))
            eta_text = format_duration_hm(eta_sec)
        else:
            eta_text = "CALC"
    elif st == "Charging":
        if (
            energy_now_uwh is not None
            and energy_full_uwh is not None
            and energy_full_uwh > energy_now_uwh
            and ema_w is not None
            and ema_w > 0.1
        ):
            missing_wh = (energy_full_uwh - energy_now_uwh) / 1_000_000.0
            eta_sec = max(0, int((missing_wh / ema_w) * 3600))
            eta_text = f"{format_duration_hm(eta_sec)} to full"
        else:
            eta_text = "CHARGING"
    elif st == "Not charging" and ac_state:
        eta_text = "AC HOLD"

    return {
        "available": True,
        "percent": pct,
        "rank": rank,
        "color": color,
        "status": st,
        "ac_online": ac_state,
        "on_battery": on_battery,
        "power_draw_w": power_draw_w,
        "smoothed_power_w": smoothed_out,
        "time_remaining_sec": eta_sec,
        "time_remaining_text": eta_text,
        "battery_health_pct": health_pct,
        "cycle_count": cycle_count if (cycle_count is not None and cycle_count >= 0) else None,
    }
