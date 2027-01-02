#!/usr/bin/env bash
set -euo pipefail

# SmileOS V1 — User-Space Installer (NO sudo, NEVER touches VPN or network)

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

DRY_RUN=0
SKIP_FIREFOX=0
SKIP_RELOAD=0
TARGET_HOME="$HOME"

while [ "$#" -gt 0 ]; do
  case "$1" in
    --dry-run)
      DRY_RUN=1
      ;;
    --skip-firefox)
      SKIP_FIREFOX=1
      ;;
    --skip-reload)
      SKIP_RELOAD=1
      ;;
    --target-home)
      shift
      if [ "$#" -eq 0 ]; then
        echo "ERROR: --target-home requires a directory path" >&2
        exit 2
      fi
      TARGET_HOME="$1"
      ;;
    -h|--help)
      echo "Usage: install.sh [--dry-run] [--target-home <dir>] [--skip-firefox] [--skip-reload]"
      exit 0
      ;;
    *)
      echo "ERROR: Unknown option: $1" >&2
      exit 2
      ;;
  esac
  shift
done

if [ "$DRY_RUN" -eq 1 ] && [ "$TARGET_HOME" = "$HOME" ]; then
  TARGET_HOME="$(mktemp -d /tmp/smileos-dryrun-install-XXXXXX)"
  echo "[DRY-RUN] No --target-home given; staging into temporary directory: $TARGET_HOME"
fi

mkdir -p "$TARGET_HOME/.config" "$TARGET_HOME/.local/share"

TS="$(date +%Y%m%d-%H%M%S)"
DATA_DIR="$TARGET_HOME/.local/share/smileos"
BACKUPS_DIR="$DATA_DIR/backups"
PRE_BKP="$BACKUPS_DIR/pre-install-$TS"
PROFILES_DIR="$DATA_DIR/profiles"
CFG_DIR="$TARGET_HOME/.config"
KDE_FILES=(
  kdeglobals
  kwinrc
  kwinrulesrc
  plasmarc
  plasmashellrc
  kscreenlockerrc
  ksplashrc
  konsolerc
  plasma-org.kde.plasma.desktop-appletsrc
)
PLASMOIDS=(
  org.smileos.topbar
  org.smileos.rightpanel
  org.smileos.integrity
  org.smileos.bottombar
)

echo "=== SmileOS V1 Installer (user-space, no system changes) ==="
echo "Source repo : $REPO_DIR"
echo "Target home : $TARGET_HOME"
echo "Dry-run     : $DRY_RUN"
echo "Backup dir  : $PRE_BKP"

mkdir -p "$PRE_BKP/kde" "$PRE_BKP/gtk" "$PRE_BKP/firefox" "$PROFILES_DIR"
: > "$PRE_BKP/absent_files.txt"

# 1. Pre-install backup of existing user configs
for f in "${KDE_FILES[@]}"; do
  if [ -f "$CFG_DIR/$f" ]; then
    cp -a "$CFG_DIR/$f" "$PRE_BKP/kde/$f"
  else
    printf '%s\n' "$f" >> "$PRE_BKP/absent_files.txt"
  fi
done

for v in gtk-3.0 gtk-4.0; do
  if [ -d "$CFG_DIR/$v" ]; then
    cp -a "$CFG_DIR/$v" "$PRE_BKP/gtk/$v"
  else
    printf 'dir:%s\n' "$v" >> "$PRE_BKP/absent_files.txt"
  fi
done

# Back up leftover TomcatOS autostart entries before disabling them under SmileOS
mkdir -p "$PRE_BKP/autostart"
for desk in tomcat-hud-terminal.desktop tomcat-idle-watch.desktop; do
  if [ -f "$CFG_DIR/autostart/$desk" ]; then
    cp -a "$CFG_DIR/autostart/$desk" "$PRE_BKP/autostart/$desk"
  fi
done

if [ "$SKIP_FIREFOX" -eq 0 ]; then
  shopt -s nullglob
  FF_PROFS=("$TARGET_HOME/.mozilla/firefox/"*.default-release "$TARGET_HOME/.config/mozilla/firefox/"*.default-release)
  shopt -u nullglob
  ff_idx=0
  for prof in "${FF_PROFS[@]}"; do
    [ -d "$prof" ] || continue
    ff_idx=$((ff_idx + 1))
    bkp_slot="$PRE_BKP/firefox/prof-$ff_idx"
    mkdir -p "$bkp_slot"
    printf '%s\n' "$prof" > "$bkp_slot/profile_path.txt"
    if [ -f "$prof/user.js" ]; then
      cp -a "$prof/user.js" "$bkp_slot/user.js"
    else
      touch "$bkp_slot/absent_user_js"
    fi
    if [ -d "$prof/chrome" ]; then
      cp -a "$prof/chrome" "$bkp_slot/chrome"
    else
      touch "$bkp_slot/absent_chrome"
    fi
  done
fi

# Record currently active TomcatOS units in live mode (without touching them yet)
: > "$PRE_BKP/active_tomcat_units.txt"
if [ "$DRY_RUN" -eq 0 ] && command -v systemctl >/dev/null 2>&1; then
  for unit in tomcat-telemetryd.service tomcat-idle-watch.service tomcat-hud-terminal.service; do
    if systemctl --user is-active --quiet "$unit" 2>/dev/null; then
      printf '%s\n' "$unit" >> "$PRE_BKP/active_tomcat_units.txt"
    fi
  done
fi

ln -sfn "$PRE_BKP" "$BACKUPS_DIR/latest"

# Preserve initial baseline snapshot as pre-smileos (and tomcatos if detected)
if [ ! -d "$PROFILES_DIR/pre-smileos" ]; then
  cp -a "$PRE_BKP" "$PROFILES_DIR/pre-smileos"
fi
if [ ! -d "$PROFILES_DIR/tomcatos" ] && [ -f "$CFG_DIR/kdeglobals" ] && grep -q "Tomcat" "$CFG_DIR/kdeglobals" 2>/dev/null; then
  cp -a "$PRE_BKP" "$PROFILES_DIR/tomcatos"
fi

# 2. Install daemon, scripts, and wallpapers
mkdir -p "$DATA_DIR/daemon" "$DATA_DIR/scripts" "$TARGET_HOME/.local/share/wallpapers/SmileOS"
rm -rf "$DATA_DIR/daemon"
cp -a "$REPO_DIR/daemon" "$DATA_DIR/daemon"
find "$DATA_DIR/daemon" -name "__pycache__" -type d -exec rm -rf {} +
find "$DATA_DIR/daemon" -name "*.pyc" -type f -delete
chmod +x "$DATA_DIR/daemon/smile_daemon.py" "$DATA_DIR/daemon/smile_ctl.py" "$DATA_DIR/daemon/smile_term.py" "$DATA_DIR/daemon/smile_askpass.py" "$DATA_DIR/daemon/smile_fetch.py"

rm -rf "$DATA_DIR/scripts"
cp -a "$REPO_DIR/scripts" "$DATA_DIR/scripts"
chmod +x "$DATA_DIR/scripts/"*.sh "$DATA_DIR/scripts/"*.py

rm -rf "$TARGET_HOME/.local/share/wallpapers/SmileOS"
cp -a "$REPO_DIR/assets/wallpapers" "$TARGET_HOME/.local/share/wallpapers/SmileOS"

# 3. Stage & install the 4 Plasma 6 plasmoids with rewritten ctlBin & termBin paths
STAGE_ROOT="$(mktemp -d /tmp/smileos-plasmoids-XXXXXX)"
trap 'rm -rf "$STAGE_ROOT"' EXIT
INSTALLED_CTL="$DATA_DIR/daemon/smile_ctl.py"
INSTALLED_TERM="$DATA_DIR/daemon/smile_term.py"

for pkg in "${PLASMOIDS[@]}"; do
  SRC_PKG="$REPO_DIR/plasmoids/$pkg"
  STAGED_PKG="$STAGE_ROOT/$pkg"
  cp -a "$SRC_PKG" "$STAGED_PKG"
  python3 - "$STAGED_PKG" "$INSTALLED_CTL" "$INSTALLED_TERM" <<'PY'
import sys
from pathlib import Path

pkg_dir = Path(sys.argv[1])
ctl_path = sys.argv[2]
term_path = sys.argv[3]
replacements = {
    "__SMILEOS_CTL_BIN__": ctl_path,
    "__SMILEOS_TERM_BIN__": term_path,
}
for rel in ("contents/config/main.xml", "contents/ui/main.qml"):
    fp = pkg_dir / rel
    if fp.is_file():
        text = fp.read_text(encoding="utf-8")
        new_text = text
        for old_val, new_val in replacements.items():
            new_text = new_text.replace(old_val, new_val)
        if new_text != text:
            fp.write_text(new_text, encoding="utf-8")
PY
  if [ "$DRY_RUN" -eq 1 ]; then
    mkdir -p "$TARGET_HOME/.local/share/plasma/plasmoids"
    rm -rf "$TARGET_HOME/.local/share/plasma/plasmoids/$pkg"
    cp -a "$STAGED_PKG" "$TARGET_HOME/.local/share/plasma/plasmoids/$pkg"
  else
    if kpackagetool6 --type Plasma/Applet --show "$pkg" >/dev/null 2>&1; then
      kpackagetool6 --type Plasma/Applet --upgrade "$STAGED_PKG"
    else
      kpackagetool6 --type Plasma/Applet --install "$STAGED_PKG"
    fi
  fi
done

# 4. Install themes, icons, look-and-feel, login wallpaper, Konsole profile
mkdir -p \
  "$TARGET_HOME/.local/share/aurorae/themes" \
  "$TARGET_HOME/.local/share/kwin/decorations" \
  "$TARGET_HOME/.local/share/color-schemes" \
  "$TARGET_HOME/.local/share/plasma/desktoptheme" \
  "$TARGET_HOME/.local/share/icons" \
  "$TARGET_HOME/.local/share/plasma/look-and-feel" \
  "$TARGET_HOME/.local/share/plasma/wallpapers" \
  "$TARGET_HOME/.local/share/konsole"

rm -rf "$TARGET_HOME/.local/share/aurorae/themes/SmileOS-V1"
cp -a "$REPO_DIR/themes/kwin-decoration/SmileOS-V1" "$TARGET_HOME/.local/share/aurorae/themes/SmileOS-V1"
ln -sfn "$TARGET_HOME/.local/share/aurorae/themes/SmileOS-V1" "$TARGET_HOME/.local/share/kwin/decorations/SmileOS-V1"

cp -a "$REPO_DIR/themes/color-scheme/SmileOS.colors" "$TARGET_HOME/.local/share/color-schemes/SmileOS.colors"

rm -rf "$TARGET_HOME/.local/share/plasma/desktoptheme/SmileOS-Dark"
cp -a "$REPO_DIR/themes/plasma-theme/SmileOS-Dark" "$TARGET_HOME/.local/share/plasma/desktoptheme/SmileOS-Dark"

rm -rf "$TARGET_HOME/.local/share/icons/SmileOS-Icons"
cp -a "$REPO_DIR/themes/icons/SmileOS-Icons" "$TARGET_HOME/.local/share/icons/SmileOS-Icons"

rm -rf "$TARGET_HOME/.local/share/plasma/look-and-feel/org.smileos.desktop"
cp -a "$REPO_DIR/themes/look-and-feel/org.smileos.desktop" "$TARGET_HOME/.local/share/plasma/look-and-feel/org.smileos.desktop"

rm -rf "$TARGET_HOME/.local/share/plasma/wallpapers/com.smileos.loginwallpaper"
cp -a "$REPO_DIR/login/com.smileos.loginwallpaper" "$TARGET_HOME/.local/share/plasma/wallpapers/com.smileos.loginwallpaper"

mkdir -p "$TARGET_HOME/.local/share/kwin/effects"
rm -rf "$TARGET_HOME/.local/share/kwin/effects/login"
cp -a "$REPO_DIR/themes/kwin-effects/login" "$TARGET_HOME/.local/share/kwin/effects/login"

cp -a "$REPO_DIR/themes/konsole/." "$TARGET_HOME/.local/share/konsole/"

# Install Kvantum SmileOS-Retro theme (user-space, zero sudo)
if [ -d "$REPO_DIR/themes/kvantum/SmileOS-Retro" ]; then
  mkdir -p "$CFG_DIR/Kvantum"
  rm -rf "$CFG_DIR/Kvantum/SmileOS-Retro"
  cp -a "$REPO_DIR/themes/kvantum/SmileOS-Retro" "$CFG_DIR/Kvantum/SmileOS-Retro"
  printf '[General]\ntheme=SmileOS-Retro\n' > "$CFG_DIR/Kvantum/kvantum.kvconfig"
fi

if [ -d "$REPO_DIR/assets/fonts" ]; then
  mkdir -p "$TARGET_HOME/.local/share/fonts/SmileOS"
  cp -a "$REPO_DIR/assets/fonts/"*.ttf "$TARGET_HOME/.local/share/fonts/SmileOS/" 2>/dev/null || true
  if [ "$DRY_RUN" -eq 0 ] && command -v fc-cache >/dev/null 2>&1; then
    fc-cache -f "$TARGET_HOME/.local/share/fonts" >/dev/null 2>&1 || true
  fi
fi

# 5. Apply GTK 3/4 and Firefox styling (optional skip for Firefox)
for v in gtk-3.0 gtk-4.0; do
  mkdir -p "$CFG_DIR/$v"
  cp -a "$REPO_DIR/themes/$v/." "$CFG_DIR/$v/"
done

if [ "$SKIP_FIREFOX" -eq 0 ]; then
  shopt -s nullglob
  FF_PROFS=("$TARGET_HOME/.mozilla/firefox/"*.default-release "$TARGET_HOME/.config/mozilla/firefox/"*.default-release)
  shopt -u nullglob
  for prof in "${FF_PROFS[@]}"; do
    [ -d "$prof" ] || continue
    mkdir -p "$prof/chrome"
    cp -a "$REPO_DIR/themes/firefox/chrome/." "$prof/chrome/"
    cp -a "$REPO_DIR/themes/firefox/user.js" "$prof/user.js"
  done
fi

# 6. Stop plasmashell before mutating panel/layout configs (live mode), then update KDE configs
if [ "$DRY_RUN" -eq 0 ] && [ "$SKIP_RELOAD" -eq 0 ]; then
  systemctl --user stop plasma-plasmashell.service 2>/dev/null || true
fi

python3 - "$CFG_DIR" "$REPO_DIR/themes/color-scheme/SmileOS.colors" <<'PY'
import sys
from pathlib import Path

cfg_dir = Path(sys.argv[1])
colors_src = Path(sys.argv[2])

def parse_ini(path: Path) -> dict[str, dict[str, str]]:
    data: dict[str, dict[str, str]] = {}
    if not path.is_file():
        return data
    cur: str | None = None
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        s = line.strip()
        if not s or s.startswith("#"):
            continue
        if s.startswith("[") and s.endswith("]"):
            cur = s[1:-1]
            data.setdefault(cur, {})
            continue
        if cur is not None and "=" in line:
            k, v = line.split("=", 1)
            data[cur][k.strip()] = v.strip()
    return data

def set_ini_values(path: Path, updates: dict[str, dict[str, str]], remove_keys: dict[str, set[str]] | None = None) -> None:
    remove_keys = remove_keys or {}
    lines = path.read_text(encoding="utf-8", errors="replace").splitlines() if path.is_file() else []
    remaining = {sec: dict(kv) for sec, kv in updates.items()}
    out: list[str] = []
    cur_sec: str | None = None

    def flush_section(sec: str | None) -> None:
        if sec is not None and sec in remaining and remaining[sec]:
            for k, v in remaining[sec].items():
                out.append(f"{k}={v}")
            remaining[sec].clear()

    for line in lines:
        stripped = line.strip()
        if stripped.startswith("[") and stripped.endswith("]"):
            flush_section(cur_sec)
            cur_sec = stripped[1:-1]
            out.append(line)
            continue
        if cur_sec is not None and "=" in line and not stripped.startswith("#"):
            key = line.split("=", 1)[0].strip()
            if key in remove_keys.get(cur_sec, set()):
                continue
            if cur_sec in remaining and key in remaining[cur_sec]:
                out.append(f"{key}={remaining[cur_sec].pop(key)}")
                continue
        out.append(line)

    flush_section(cur_sec)
    for sec, kv in remaining.items():
        if kv:
            if out and out[-1].strip() != "":
                out.append("")
            out.append(f"[{sec}]")
            for k, v in kv.items():
                out.append(f"{k}={v}")

    path.write_text("\n".join(out) + "\n", encoding="utf-8")

# Merge all palette sections ([ColorEffects:*], [Colors:*], [WM]) from SmileOS.colors
# so leftover TomcatOS purple palette entries in kdeglobals are completely replaced.
widget_style = "kvantum" if Path("/usr/lib64/qt6/plugins/styles/libkvantum.so").is_file() else "Breeze"
kde_updates: dict[str, dict[str, str]] = {
    "General": {"ColorScheme": "SmileOS"},
    "Icons": {"Theme": "SmileOS-Icons"},
    "KDE": {
        "LookAndFeelPackage": "org.kde.breezedark.desktop",
        "widgetStyle": widget_style,
    },
}
for sec, kv in parse_ini(colors_src).items():
    if sec.startswith("ColorEffects:") or sec.startswith("Colors:") or sec == "WM":
        kde_updates.setdefault(sec, {}).update(kv)

set_ini_values(cfg_dir / "kdeglobals", kde_updates, remove_keys={"General": {"ColorSchemeHash"}})
set_ini_values(cfg_dir / "plasmarc", {
    "Theme": {"name": "SmileOS-Dark"},
})
set_ini_values(cfg_dir / "kwinrc", {
    "org.kde.kdecoration2": {
        "library": "org.kde.kwin.aurorae",
        "theme": "SmileOS-V1",
        "BorderSize": "None",
    },
})
set_ini_values(cfg_dir / "konsolerc", {
    "Desktop Entry": {"DefaultProfile": "SmileOS.profile"},
    "KonsoleWindow": {"ShowMenuBarByDefault": "true"},
    "MainWindow": {"MenuBar": "Enabled", "ToolBar": "Disabled"},
    "MainWindow][Toolbar mainToolBar": {"Hidden": "true"},
    "MainWindow][Toolbar sessionToolbar": {"Hidden": "true"},
})

# Strip leftover [tomcat-hud-terminal] KWin rule so Konsole opens normally under SmileOS
rules_path = cfg_dir / "kwinrulesrc"
if rules_path.is_file():
    out_lines: list[str] = []
    skip_section = False
    for line in rules_path.read_text(encoding="utf-8", errors="replace").splitlines():
        s = line.strip()
        if s.startswith("[") and s.endswith("]"):
            skip_section = (s == "[tomcat-hud-terminal]")
            if not skip_section:
                out_lines.append(line)
            continue
        if skip_section:
            continue
        if s.startswith("Order="):
            items = [x.strip() for x in s.split("=", 1)[1].split(",") if x.strip() and x.strip() != "tomcat-hud-terminal"]
            out_lines.append("Order=" + ",".join(items))
            continue
        out_lines.append(line)
    rules_path.write_text("\n".join(out_lines).rstrip("\n") + "\n", encoding="utf-8")
PY

# Remove TomcatOS autostart entries from active session (originals saved in backup & tomcatos profile)
rm -f "$CFG_DIR/autostart/tomcat-hud-terminal.desktop" "$CFG_DIR/autostart/tomcat-idle-watch.desktop"

cp -a "$REPO_DIR/login/configs/kscreenlockerrc" "$CFG_DIR/kscreenlockerrc"
cp -a "$REPO_DIR/login/configs/ksplashrc" "$CFG_DIR/ksplashrc"

# 7. Generate Plasma 6 layout (preserving activityId & [Updates] performed=...)
python3 "$SCRIPT_DIR/generate-plasma-layout.py" \
  --home "$TARGET_HOME" \
  --source-config-dir "$PRE_BKP/kde" \
  --out-dir "$CFG_DIR"

# 8. Install user-space systemd units & loopback NO_PROXY drop-in
SYSTEMD_USER_DIR="$CFG_DIR/systemd/user"
mkdir -p "$SYSTEMD_USER_DIR/plasma-plasmashell.service.d"
cp -a "$REPO_DIR/systemd/smile-daemon.service" "$SYSTEMD_USER_DIR/smile-daemon.service"
cp -a "$REPO_DIR/systemd/smile-idle-watch.service" "$SYSTEMD_USER_DIR/smile-idle-watch.service"
cp -a "$REPO_DIR/systemd/plasma-plasmashell-no-proxy.conf" \
  "$SYSTEMD_USER_DIR/plasma-plasmashell.service.d/99-smileos-no-proxy.conf"

# 9. Save SmileOS profile snapshot & active marker
SMILE_SNAP="$PROFILES_DIR/smileos"
rm -rf "$SMILE_SNAP"
mkdir -p "$SMILE_SNAP/kde" "$SMILE_SNAP/gtk" "$SMILE_SNAP/firefox"
for f in "${KDE_FILES[@]}"; do
  [ -f "$CFG_DIR/$f" ] && cp -a "$CFG_DIR/$f" "$SMILE_SNAP/kde/$f"
done
for v in gtk-3.0 gtk-4.0; do
  [ -d "$CFG_DIR/$v" ] && cp -a "$CFG_DIR/$v" "$SMILE_SNAP/gtk/$v"
done
if [ "$SKIP_FIREFOX" -eq 0 ]; then
  shopt -s nullglob
  FF_PROFS=("$TARGET_HOME/.mozilla/firefox/"*.default-release "$TARGET_HOME/.config/mozilla/firefox/"*.default-release)
  shopt -u nullglob
  ff_idx=0
  for prof in "${FF_PROFS[@]}"; do
    [ -d "$prof" ] || continue
    ff_idx=$((ff_idx + 1))
    slot="$SMILE_SNAP/firefox/prof-$ff_idx"
    mkdir -p "$slot"
    printf '%s\n' "$prof" > "$slot/profile_path.txt"
    [ -f "$prof/user.js" ] && cp -a "$prof/user.js" "$slot/user.js"
    [ -d "$prof/chrome" ] && cp -a "$prof/chrome" "$slot/chrome"
  done
fi
printf 'smileos\n' > "$DATA_DIR/active_profile"

# 10. Reload services in live mode only
if [ "$DRY_RUN" -eq 0 ] && [ "$SKIP_RELOAD" -eq 0 ]; then
  pkill -f "konsole.*TomcatHUD" 2>/dev/null || true
  for unit in tomcat-telemetryd.service tomcat-idle-watch.service tomcat-hud-terminal.service; do
    systemctl --user stop "$unit" 2>/dev/null || true
  done
  systemctl --user daemon-reload
  systemctl --user enable --now smile-daemon.service smile-idle-watch.service
  if command -v plasma-apply-colorscheme >/dev/null 2>&1; then
    plasma-apply-colorscheme BreezeDark 2>/dev/null || true
    plasma-apply-colorscheme SmileOS 2>/dev/null || true
  fi
  rm -f "$TARGET_HOME"/.cache/icon-cache.kcache "$TARGET_HOME"/.cache/plasma_theme_*.kcache
  rm -rf "$TARGET_HOME"/.cache/kwin/qmlcache/*
  qdbus-qt6 org.kde.KWin /KWin reconfigure 2>/dev/null || true
  systemctl --user reset-failed plasma-plasmashell.service 2>/dev/null || true
  systemctl --user start plasma-plasmashell.service
fi

echo "=== SmileOS V1 installation complete (profile=smileos) ==="
echo "Rollback anytime with: $DATA_DIR/scripts/rollback.sh"
echo "Note: Optional boot plasmalogin greeter was NOT touched (no sudo used)."
