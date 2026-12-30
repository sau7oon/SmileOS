#!/usr/bin/env python3
"""Generate Fedora KDE Plasma 6 layout configs for SmileOS V1."""

from __future__ import annotations

import argparse
import os
import re
from pathlib import Path

FALLBACK_ACTIVITY_ID = "00000000-0000-0000-0000-000000000000"


def discover_activity_id(source_config_dir: Path) -> str:
    appletsrc = source_config_dir / "plasma-org.kde.plasma.desktop-appletsrc"
    if appletsrc.is_file():
        text = appletsrc.read_text(encoding="utf-8", errors="replace")
        for match in re.finditer(r"^activityId=([^\s]+)\s*$", text, flags=re.MULTILINE):
            candidate = match.group(1).strip()
            if candidate and candidate != FALLBACK_ACTIVITY_ID:
                return candidate

    kamrc = source_config_dir / "kactivitymanagerdrc"
    if kamrc.is_file():
        in_main = False
        for raw_line in kamrc.read_text(encoding="utf-8", errors="replace").splitlines():
            line = raw_line.strip()
            if line.startswith("[") and line.endswith("]"):
                in_main = line == "[main]"
                continue
            if in_main and line.startswith("currentActivity="):
                candidate = line.split("=", 1)[1].strip()
                if candidate:
                    return candidate

    return FALLBACK_ACTIVITY_ID


def read_updates_performed(source_config_dir: Path) -> str:
    plasmashellrc = source_config_dir / "plasmashellrc"
    if not plasmashellrc.is_file():
        return ""
    in_updates = False
    for raw_line in plasmashellrc.read_text(encoding="utf-8", errors="replace").splitlines():
        line = raw_line.strip()
        if line.startswith("[") and line.endswith("]"):
            in_updates = line == "[Updates]"
            continue
        if in_updates and line.startswith("performed="):
            return line.split("=", 1)[1].strip()
    return ""


def build_appletsrc(activity_id: str, wallpaper_path: str, api_base: str, ctl_bin: str) -> str:
    wp_uri = wallpaper_path if wallpaper_path.startswith("file://") else f"file://{wallpaper_path}"
    return f"""[ActionPlugins][0]
RightButton;NoModifier=org.kde.contextmenu

[ActionPlugins][1]
RightButton;NoModifier=org.kde.contextmenu

[Containments][1]
ItemGeometries-1920x1200=Applet-12:0,0,264,1126,0;
ItemGeometriesHorizontal=Applet-12:0,0,264,1126,0;
activityId={activity_id}
formfactor=0
immutability=1
lastScreen=0
location=0
plugin=org.kde.plasma.folder
wallpaperplugin=org.kde.image

[Containments][1][Applets][12]
immutability=1
plugin=org.smileos.integrity

[Containments][1][Applets][12][Configuration][General]
apiBase={api_base}

[Containments][1][Wallpaper][org.kde.image][General]
Image={wp_uri}

[Containments][10]
activityId=
formfactor=2
immutability=1
lastScreen=0
location=3
plugin=org.kde.panel
wallpaperplugin=org.kde.image

[Containments][10][Applets][101]
immutability=1
plugin=org.smileos.topbar

[Containments][10][Applets][101][Configuration][General]
apiBase={api_base}

[Containments][10][Applets][102]
activityId=
formfactor=0
immutability=1
lastScreen=0
location=0
plugin=org.kde.plasma.systemtray
popupHeight=432
popupWidth=432
wallpaperplugin=org.kde.image

[Containments][10][Applets][103]
immutability=1
plugin=org.kde.plasma.digitalclock

[Containments][10][Applets][103][Configuration][Appearance]
showDate=false
use24hFormat=2

[Containments][10][General]
AppletOrder=101;102;103

[Containments][20]
activityId=
formfactor=3
immutability=1
lastScreen=0
location=6
plugin=org.kde.panel
wallpaperplugin=org.kde.image

[Containments][20][Applets][201]
immutability=1
plugin=org.smileos.rightpanel

[Containments][20][Applets][201][Configuration][General]
apiBase={api_base}
ctlBin={ctl_bin}

[Containments][20][General]
AppletOrder=201

[Containments][30]
activityId=
formfactor=2
immutability=1
lastScreen=0
location=4
plugin=org.kde.panel
wallpaperplugin=org.kde.image

[Containments][30][Applets][301]
immutability=1
plugin=org.smileos.bottombar

[Containments][30][Applets][301][Configuration][General]
apiBase={api_base}
ctlBin={ctl_bin}

[Containments][30][General]
AppletOrder=301

[ScreenMapping]
itemsOnDisabledScreens=
screenMapping=
"""


def build_plasmashellrc(performed: str) -> str:
    content = """[PlasmaViews][Panel 10]
floating=0
panelVisibility=0
shell=org.kde.plasma.desktop

[PlasmaViews][Panel 10][Defaults]
thickness=34

[PlasmaViews][Panel 20]
floating=0
panelVisibility=0
shell=org.kde.plasma.desktop

[PlasmaViews][Panel 20][Defaults]
thickness=272

[PlasmaViews][Panel 30]
floating=0
panelVisibility=0
shell=org.kde.plasma.desktop

[PlasmaViews][Panel 30][Defaults]
thickness=40
"""
    if performed:
        content += f"\n[Updates]\nperformed={performed}\n"
    return content


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    default_home = os.environ.get("HOME", str(Path.home()))
    parser = argparse.ArgumentParser(description="Generate SmileOS Plasma 6 layout files")
    parser.add_argument("--home", default=default_home, help="Target home directory")
    parser.add_argument("--source-config-dir", default=None, help="Directory to read existing activityId/[Updates]")
    parser.add_argument("--out-dir", default=None, help="Output config directory")
    parser.add_argument("--wallpaper", default=None, help="Wallpaper file path")
    parser.add_argument("--ctl-bin", default=None, help="Path to installed smile_ctl.py")
    parser.add_argument("--api-base", default="http://127.0.0.1:17421", help="SmileOS loopback HTTP API base URL")
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    home = Path(args.home).expanduser()
    src_cfg = Path(args.source_config_dir).expanduser() if args.source_config_dir else home / ".config"
    out_dir = Path(args.out_dir).expanduser() if args.out_dir else home / ".config"
    wallpaper = args.wallpaper or str(home / ".local/share/wallpapers/SmileOS/v1_abyss_3840x2160.jpg")
    ctl_bin = args.ctl_bin or str(home / ".local/share/smileos/daemon/smile_ctl.py")

    activity_id = discover_activity_id(src_cfg)
    performed = read_updates_performed(src_cfg)

    out_dir.mkdir(parents=True, exist_ok=True)
    (out_dir / "plasma-org.kde.plasma.desktop-appletsrc").write_text(
        build_appletsrc(activity_id, wallpaper, args.api_base, ctl_bin),
        encoding="utf-8",
    )
    (out_dir / "plasmashellrc").write_text(
        build_plasmashellrc(performed),
        encoding="utf-8",
    )
    print(f"Generated SmileOS Plasma layout in {out_dir} (activityId={activity_id})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
