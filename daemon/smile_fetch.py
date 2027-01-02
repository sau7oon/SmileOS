#!/usr/bin/env python3
"""SmileOS V1 — Minimalist ULTRAKILL terminal fetch (pure Python 3 stdlib)."""

from __future__ import annotations

import argparse
import getpass
import json
import os
import random
import shutil
import textwrap
from pathlib import Path

COL_WIDTH = 34
NARROW_BREAKPOINT = 76

# 9-line winged pentagram / optical crest (fits cleanly within 34 columns)
V1_CREST = [
    r"          .----------.            ",
    r"       .-'  \  /\  /  '-.         ",
    r"     ./__    \/  \/    __\.       ",
    r"    /    '--./ () \.--'    \      ",
    r"   |    >---(  []  )---<    |     ",
    r"    \    .--'\    /'--.    /      ",
    r"     '-.     /\  /\     .-'       ",
    r"       '-.  /  \/  \  .-'         ",
    r"          '----------'            ",
]

TIPS = [
    "If you're having trouble with a specific encounter, take a moment to weigh your options. There may be some trick, tool, or alternative prioritization that will tip the scales in your favor.",
    "Blood heals you up close. Hesitation drains your armor faster than enemy fire.",
    "Toss a coin into the air and shoot it to redirect incoming threats with pinpoint precision.",
    "Parrying an attack restores your health and refills your stamina instantly. Listen for the flash.",
    "Style is efficiency. Rotate modules and keep moving to maintain peak combat rank.",
    "High load is not damage. Only thermal throttling, memory exhaustion, or link loss lowers Integrity.",
    "If your VPN drops unexpectedly, V1 flags UPLINK on the wing schematic inside DAMAGE REPORT.",
    "Press Ctrl+Shift+T for another console, or run smile_ctl.py status for live telemetry.",
]

SWATCHES = [
    (20, 20, 20),
    (90, 0, 10),
    (153, 0, 17),
    (230, 0, 25),
    (255, 51, 71),
    (255, 208, 0),
    (154, 154, 154),
    (255, 255, 255),
]


def _rgb(r: int, g: int, b: int, text: str, use_color: bool, bold: bool = False) -> str:
    if not use_color:
        return text
    prefix = "\033[1;" if bold else "\033["
    return f"{prefix}38;2;{r};{g};{b}m{text}\033[0m"


def _swatch_bar(use_color: bool) -> str:
    if not use_color:
        return "[########]"
    return "".join(f"\033[48;2;{r};{g};{b}m   \033[0m" for r, g, b in SWATCHES)


def _read_first_line(path: str) -> str | None:
    try:
        val = Path(path).read_text(encoding="utf-8", errors="ignore").strip()
        return val or None
    except OSError:
        return None


def _get_host() -> str:
    product = _read_first_line("/sys/devices/virtual/dmi/id/product_name")
    if product and product.lower() not in ("default string", "to be filled by o.e.m.", "none", "unknown"):
        return product
    return os.uname().nodename


def _get_uptime() -> str:
    raw = _read_first_line("/proc/uptime")
    if not raw:
        return "unknown"
    try:
        secs = int(float(raw.split()[0]))
    except (ValueError, IndexError):
        return "unknown"
    days, rem = divmod(secs, 86400)
    hours, rem = divmod(rem, 3600)
    mins = rem // 60
    parts: list[str] = []
    if days:
        parts.append(f"{days}d")
    if hours or days:
        parts.append(f"{hours} hour{'s' if hours != 1 else ''}")
    parts.append(f"{mins} min{'s' if mins != 1 else ''}")
    return ", ".join(parts)


def _get_memory() -> str:
    try:
        info: dict[str, int] = {}
        for line in Path("/proc/meminfo").read_text(encoding="utf-8").splitlines():
            parts = line.split()
            if len(parts) >= 2 and parts[0].endswith(":"):
                info[parts[0][:-1]] = int(parts[1])
        total_kb = info.get("MemTotal", 0)
        avail_kb = info.get("MemAvailable", info.get("MemFree", 0))
        if total_kb <= 0:
            return "unknown"
        used_mib = max(0, (total_kb - avail_kb) // 1024)
        total_mib = total_kb // 1024
        return f"{used_mib} MiB / {total_mib} MiB"
    except (OSError, ValueError):
        return "unknown"


def _load_telemetry() -> dict:
    run_dir = os.environ.get("SMILEOS_RUNTIME_DIR")
    if not run_dir:
        xdg = os.environ.get("XDG_RUNTIME_DIR")
        run_dir = os.path.join(xdg, "smileos") if xdg else ""
    if not run_dir:
        return {}
    fp = Path(run_dir) / "telemetry.json"
    try:
        data = json.loads(fp.read_text(encoding="utf-8"))
        return data if isinstance(data, dict) else {}
    except (OSError, ValueError):
        return {}


def _format_integrity(telem: dict) -> str:
    integ = telem.get("integrity")
    if isinstance(integ, dict):
        rank = str(integ.get("rank") or "").strip()
        label = str(integ.get("label") or "").strip()
        if rank and label:
            return f"{rank} | {label}"
        if rank:
            return rank
    return "ONLINE"


def _format_fuel(telem: dict) -> str:
    fuel = telem.get("fuel")
    if isinstance(fuel, dict):
        present = fuel.get("present")
        rank = str(fuel.get("rank") or "").strip()
        pct = fuel.get("percent")
        if present is False:
            return "AC DIRECT"
        if pct is not None and rank:
            try:
                return f"{int(round(float(pct)))}% {rank}"
            except (TypeError, ValueError):
                return rank
        if rank:
            return rank
    return "AC DIRECT"


def build_lines(tip_index: int | None = None, use_color: bool = True, term_cols: int | None = None) -> list[str]:
    if term_cols is None:
        term_cols = shutil.get_terminal_size((100, 24)).columns

    if tip_index is None:
        tip = random.choice(TIPS)
    else:
        tip = TIPS[tip_index % len(TIPS)]

    user = os.environ.get("USER") or getpass.getuser() or "v1"
    telem = _load_telemetry()

    left_plain: list[str] = [line.ljust(COL_WIDTH)[:COL_WIDTH] for line in V1_CREST]
    left_plain.append(" " * COL_WIDTH)
    left_plain.append("Tip of the day:".ljust(COL_WIDTH))
    for wline in textwrap.wrap(tip, width=COL_WIDTH):
        left_plain.append(wline.ljust(COL_WIDTH))

    left_colored: list[str] = []
    for idx, pline in enumerate(left_plain):
        if idx < len(V1_CREST):
            left_colored.append(_rgb(230, 0, 25, pline, use_color, bold=True))
        elif idx == len(V1_CREST) + 1:
            left_colored.append(_rgb(255, 42, 62, pline, use_color, bold=True))
        else:
            left_colored.append(_rgb(230, 0, 25, pline, use_color))

    sep = "-" * 29
    right_rows: list[str] = [
        _rgb(230, 0, 25, f"{user}@v1", use_color, bold=True),
        _rgb(122, 0, 14, sep, use_color),
        f"{_rgb(230, 0, 25, 'OS:', use_color, bold=True)} {_rgb(255, 255, 255, 'SmileOS 0.1.0 Alpha (V1)', use_color)}",
        f"{_rgb(230, 0, 25, 'Host:', use_color, bold=True)} {_rgb(240, 240, 240, _get_host(), use_color)}",
        f"{_rgb(230, 0, 25, 'Kernel:', use_color, bold=True)} {_rgb(240, 240, 240, os.uname().release, use_color)}",
        f"{_rgb(230, 0, 25, 'Uptime:', use_color, bold=True)} {_rgb(240, 240, 240, _get_uptime(), use_color)}",
        f"{_rgb(230, 0, 25, 'Memory:', use_color, bold=True)} {_rgb(240, 240, 240, _get_memory(), use_color)}",
        f"{_rgb(230, 0, 25, 'Integrity:', use_color, bold=True)} {_rgb(255, 208, 0, _format_integrity(telem), use_color, bold=True)}",
        f"{_rgb(230, 0, 25, 'Fuel Rank:', use_color, bold=True)} {_rgb(255, 208, 0, _format_fuel(telem), use_color)}",
        f"{_rgb(230, 0, 25, 'Theme:', use_color, bold=True)} {_rgb(240, 240, 240, 'SmileOS-Retro [Black / Kvantum]', use_color)}",
        f"{_rgb(230, 0, 25, 'Icons:', use_color, bold=True)} {_rgb(240, 240, 240, 'SmileOS-Icons [Crimson]', use_color)}",
        f"{_rgb(230, 0, 25, 'Terminal:', use_color, bold=True)} {_rgb(240, 240, 240, 'Konsole', use_color)}",
        f"{_rgb(230, 0, 25, 'Font:', use_color, bold=True)} {_rgb(240, 240, 240, 'VCR OSD Mono', use_color)}",
        _rgb(255, 255, 255, sep, use_color),
        _rgb(255, 255, 255, "MANKIND IS DEAD.", use_color, bold=True),
        _rgb(255, 255, 255, "BLOOD IS FUEL.", use_color, bold=True),
        _rgb(255, 255, 255, "HELL IS FULL.", use_color, bold=True),
        "",
        _swatch_bar(use_color),
    ]

    if term_cols < NARROW_BREAKPOINT:
        return left_colored + [""] + right_rows

    out: list[str] = []
    gap = "   "
    total = max(len(left_colored), len(right_rows))
    blank_left = " " * COL_WIDTH
    for i in range(total):
        lc = left_colored[i] if i < len(left_colored) else blank_left
        rc = right_rows[i] if i < len(right_rows) else ""
        out.append(f"{lc}{gap}{rc}".rstrip())
    return out


def main() -> int:
    parser = argparse.ArgumentParser(description="SmileOS V1 ULTRAKILL terminal fetch")
    parser.add_argument("--tip-index", type=int, default=None, help="Select deterministic tip index")
    parser.add_argument("--no-color", action="store_true", help="Disable ANSI color escapes")
    args = parser.parse_args()

    use_color = not args.no_color and "NO_COLOR" not in os.environ
    for line in build_lines(tip_index=args.tip_index, use_color=use_color):
        print(line)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
