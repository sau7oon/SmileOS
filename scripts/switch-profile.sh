#!/usr/bin/env bash
set -euo pipefail

# SmileOS V1 — Safe Profile Switcher: smileos | tomcatos | stock | status
# Strictly user-space (NO sudo), NEVER touches VPN or network routing.

PROFILE=""
DRY_RUN=0
TARGET_HOME="$HOME"

while [ "$#" -gt 0 ]; do
  case "$1" in
    smileos|tomcatos|stock|status)
      if [ -n "$PROFILE" ]; then
        echo "ERROR: Multiple profiles specified: $PROFILE and $1" >&2
        exit 2
      fi
      PROFILE="$1"
      ;;
    --dry-run)
      DRY_RUN=1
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
      echo "Usage: switch-profile.sh <smileos|tomcatos|stock|status> [--dry-run] [--target-home <dir>]"
      exit 0
      ;;
    *)
      echo "ERROR: Unknown argument: $1" >&2
      exit 2
      ;;
  esac
  shift
done

if [ -z "$PROFILE" ]; then
  echo "Usage: switch-profile.sh <smileos|tomcatos|stock|status> [--dry-run] [--target-home <dir>]" >&2
  exit 2
fi

DATA_DIR="$TARGET_HOME/.local/share/smileos"
PROFILES_DIR="$DATA_DIR/profiles"
BACKUPS_DIR="$DATA_DIR/backups"
CFG_DIR="$TARGET_HOME/.config"
SYSTEMD_USER_DIR="$CFG_DIR/systemd/user"
NO_PROXY_DROPIN="$SYSTEMD_USER_DIR/plasma-plasmashell.service.d/99-smileos-no-proxy.conf"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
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

current_profile() {
  if [ -f "$DATA_DIR/active_profile" ]; then
    tr -d '\r\n' < "$DATA_DIR/active_profile"
  else
    echo "unknown"
  fi
}

save_snapshot() {
  local name="$1"
  local snap="$PROFILES_DIR/$name"
  rm -rf "$snap"
  mkdir -p "$snap/kde" "$snap/gtk" "$snap/firefox" "$snap/autostart"
  : > "$snap/absent_files.txt"
  for desk in tomcat-hud-terminal.desktop tomcat-idle-watch.desktop; do
    if [ -f "$CFG_DIR/autostart/$desk" ]; then
      cp -a "$CFG_DIR/autostart/$desk" "$snap/autostart/$desk"
    fi
  done
  for f in "${KDE_FILES[@]}"; do
    if [ -f "$CFG_DIR/$f" ]; then
      cp -a "$CFG_DIR/$f" "$snap/kde/$f"
    else
      printf '%s\n' "$f" >> "$snap/absent_files.txt"
    fi
  done
  for v in gtk-3.0 gtk-4.0; do
    if [ -d "$CFG_DIR/$v" ]; then
      cp -a "$CFG_DIR/$v" "$snap/gtk/$v"
    else
      printf 'dir:%s\n' "$v" >> "$snap/absent_files.txt"
    fi
  done
  shopt -s nullglob
  local ff_profs=("$TARGET_HOME/.mozilla/firefox/"*.default-release "$TARGET_HOME/.config/mozilla/firefox/"*.default-release)
  shopt -u nullglob
  local idx=0
  for prof in "${ff_profs[@]}"; do
    [ -d "$prof" ] || continue
    idx=$((idx + 1))
    local slot="$snap/firefox/prof-$idx"
    mkdir -p "$slot"
    printf '%s\n' "$prof" > "$slot/profile_path.txt"
    if [ -f "$prof/user.js" ]; then
      cp -a "$prof/user.js" "$slot/user.js"
    else
      touch "$slot/absent_user_js"
    fi
    if [ -d "$prof/chrome" ]; then
      cp -a "$prof/chrome" "$slot/chrome"
    else
      touch "$slot/absent_chrome"
    fi
  done
}

restore_snapshot() {
  local snap="$1"
  if [ ! -d "$snap" ]; then
    echo "ERROR: Snapshot directory not found: $snap" >&2
    exit 1
  fi
  for f in "${KDE_FILES[@]}"; do
    if [ -f "$snap/kde/$f" ]; then
      cp -a "$snap/kde/$f" "$CFG_DIR/$f"
    elif [ -f "$snap/absent_files.txt" ] && grep -Fxq "$f" "$snap/absent_files.txt"; then
      rm -f "$CFG_DIR/$f"
    fi
  done
  for v in gtk-3.0 gtk-4.0; do
    if [ -d "$snap/gtk/$v" ]; then
      rm -rf "$CFG_DIR/$v"
      cp -a "$snap/gtk/$v" "$CFG_DIR/$v"
    elif [ -f "$snap/absent_files.txt" ] && grep -Fxq "dir:$v" "$snap/absent_files.txt"; then
      rm -rf "$CFG_DIR/$v"
    fi
  done
  if [ -d "$snap/firefox" ]; then
    for slot in "$snap/firefox"/prof-*; do
      [ -d "$slot" ] || continue
      [ -f "$slot/profile_path.txt" ] || continue
      local prof
      prof="$(tr -d '\r\n' < "$slot/profile_path.txt")"
      [ -d "$prof" ] || continue
      if [ -f "$slot/user.js" ]; then
        cp -a "$slot/user.js" "$prof/user.js"
      elif [ -f "$slot/absent_user_js" ]; then
        rm -f "$prof/user.js"
      fi
      if [ -d "$slot/chrome" ]; then
        rm -rf "$prof/chrome"
        cp -a "$slot/chrome" "$prof/chrome"
      elif [ -f "$slot/absent_chrome" ]; then
        rm -rf "$prof/chrome"
      fi
    done
  fi
  if [ -d "$snap/autostart" ]; then
    mkdir -p "$CFG_DIR/autostart"
    for desk in tomcat-hud-terminal.desktop tomcat-idle-watch.desktop; do
      if [ -f "$snap/autostart/$desk" ]; then
        cp -a "$snap/autostart/$desk" "$CFG_DIR/autostart/$desk"
      else
        rm -f "$CFG_DIR/autostart/$desk"
      fi
    done
  fi
}

reload_shell() {
  if [ "$DRY_RUN" -eq 1 ]; then
    return 0
  fi
  systemctl --user daemon-reload 2>/dev/null || true
  rm -f "$TARGET_HOME"/.cache/icon-cache.kcache "$TARGET_HOME"/.cache/plasma_theme_*.kcache
  qdbus-qt6 org.kde.KWin /KWin reconfigure 2>/dev/null || true
  systemctl --user reset-failed plasma-plasmashell.service 2>/dev/null || true
  systemctl --user start plasma-plasmashell.service 2>/dev/null || true
}

if [ "$PROFILE" = "status" ]; then
  CUR="$(current_profile)"
  echo "Active profile : $CUR"
  echo -n "Snapshots      : "
  if [ -d "$PROFILES_DIR" ]; then
    ls -1 "$PROFILES_DIR" 2>/dev/null | tr '\n' ' '
    echo ""
  else
    echo "(none)"
  fi
  if [ "$DRY_RUN" -eq 0 ] && command -v systemctl >/dev/null 2>&1; then
    for unit in smile-daemon.service smile-idle-watch.service tomcat-telemetryd.service; do
      state="$(systemctl --user is-active "$unit" 2>/dev/null || true)"
      echo "Unit $unit: ${state:-inactive}"
    done
  fi
  exit 0
fi

CUR="$(current_profile)"
mkdir -p "$PROFILES_DIR" "$CFG_DIR"

if [ "$CUR" = "smileos" ] || [ "$CUR" = "tomcatos" ] || [ "$CUR" = "stock" ]; then
  save_snapshot "$CUR"
fi

# Stop plasmashell before modifying panel/layout configs so it cannot overwrite them on exit
if [ "$DRY_RUN" -eq 0 ]; then
  systemctl --user stop plasma-plasmashell.service 2>/dev/null || true
fi

case "$PROFILE" in
  smileos)
    if [ ! -d "$PROFILES_DIR/smileos" ]; then
      echo "ERROR: SmileOS snapshot missing; run install.sh first." >&2
      exit 1
    fi
    restore_snapshot "$PROFILES_DIR/smileos"
    mkdir -p "$SYSTEMD_USER_DIR/plasma-plasmashell.service.d"
    if [ -f "$REPO_DIR/systemd/plasma-plasmashell-no-proxy.conf" ]; then
      cp -a "$REPO_DIR/systemd/plasma-plasmashell-no-proxy.conf" "$NO_PROXY_DROPIN"
    fi
    if [ "$DRY_RUN" -eq 0 ]; then
      pkill -f "konsole.*TomcatHUD" 2>/dev/null || true
      for unit in tomcat-telemetryd.service tomcat-idle-watch.service tomcat-hud-terminal.service; do
        systemctl --user stop "$unit" 2>/dev/null || true
      done
      systemctl --user daemon-reload
      systemctl --user enable --now smile-daemon.service smile-idle-watch.service
    fi
    printf 'smileos\n' > "$DATA_DIR/active_profile"
    reload_shell
    echo "Switched profile -> smileos"
    ;;

  tomcatos)
    SRC_SNAP=""
    if [ -d "$PROFILES_DIR/tomcatos" ]; then
      SRC_SNAP="$PROFILES_DIR/tomcatos"
    elif [ -d "$PROFILES_DIR/pre-smileos" ]; then
      SRC_SNAP="$PROFILES_DIR/pre-smileos"
    elif [ -d "$BACKUPS_DIR/latest" ]; then
      SRC_SNAP="$BACKUPS_DIR/latest"
    fi
    if [ -z "$SRC_SNAP" ]; then
      echo "ERROR: No TomcatOS or pre-smileos snapshot found." >&2
      exit 1
    fi
    restore_snapshot "$SRC_SNAP"
    if [ "$DRY_RUN" -eq 0 ]; then
      systemctl --user disable --now smile-daemon.service smile-idle-watch.service 2>/dev/null || true
      if systemctl --user list-unit-files tomcat-telemetryd.service >/dev/null 2>&1; then
        systemctl --user start tomcat-telemetryd.service 2>/dev/null || true
      fi
    fi
    printf 'tomcatos\n' > "$DATA_DIR/active_profile"
    reload_shell
    echo "Switched profile -> tomcatos (from $SRC_SNAP)"
    ;;

  stock)
    if [ "$DRY_RUN" -eq 0 ]; then
      pkill -f "konsole.*TomcatHUD" 2>/dev/null || true
      systemctl --user disable --now smile-daemon.service smile-idle-watch.service 2>/dev/null || true
      for unit in tomcat-telemetryd.service tomcat-idle-watch.service tomcat-hud-terminal.service; do
        systemctl --user stop "$unit" 2>/dev/null || true
      done
    fi
    rm -f "$CFG_DIR/autostart/tomcat-hud-terminal.desktop" "$CFG_DIR/autostart/tomcat-idle-watch.desktop"
    rm -f "$NO_PROXY_DROPIN"
    rmdir "$SYSTEMD_USER_DIR/plasma-plasmashell.service.d" 2>/dev/null || true
    rm -f "$CFG_DIR/kscreenlockerrc" "$CFG_DIR/ksplashrc" \
          "$CFG_DIR/plasma-org.kde.plasma.desktop-appletsrc" "$CFG_DIR/plasmashellrc"

    python3 - "$CFG_DIR" <<'PY'
import sys
from pathlib import Path

cfg_dir = Path(sys.argv[1])

def set_ini_values(path: Path, updates: dict[str, dict[str, str]]) -> None:
    lines = path.read_text(encoding="utf-8", errors="replace").splitlines() if path.is_file() else []
    remaining = {sec: dict(kv) for sec, kv in updates.items()}
    out: list[str] = []
    cur_sec: str | None = None

    def flush(sec: str | None) -> None:
        if sec is not None and sec in remaining and remaining[sec]:
            for k, v in remaining[sec].items():
                out.append(f"{k}={v}")
            remaining[sec].clear()

    for line in lines:
        s = line.strip()
        if s.startswith("[") and s.endswith("]"):
            flush(cur_sec)
            cur_sec = s[1:-1]
            out.append(line)
            continue
        if cur_sec in remaining and "=" in line and not s.startswith("#"):
            k = line.split("=", 1)[0].strip()
            if k in remaining[cur_sec]:
                out.append(f"{k}={remaining[cur_sec].pop(k)}")
                continue
        out.append(line)
    flush(cur_sec)
    for sec, kv in remaining.items():
        if kv:
            if out and out[-1].strip() != "":
                out.append("")
            out.append(f"[{sec}]")
            for k, v in kv.items():
                out.append(f"{k}={v}")
    path.write_text("\n".join(out) + "\n", encoding="utf-8")

set_ini_values(cfg_dir / "kdeglobals", {
    "General": {"ColorScheme": "BreezeDark"},
    "Icons": {"Theme": "breeze-dark"},
    "KDE": {
        "LookAndFeelPackage": "org.kde.breezedark.desktop",
        "widgetStyle": "Breeze",
    },
})
set_ini_values(cfg_dir / "plasmarc", {
    "Theme": {"name": "default"},
})
set_ini_values(cfg_dir / "kwinrc", {
    "org.kde.kdecoration2": {
        "library": "org.kde.breeze",
        "theme": "Breeze",
        "BorderSize": "Normal",
    },
})
PY

    shopt -s nullglob
    FF_PROFS=("$TARGET_HOME/.mozilla/firefox/"*.default-release "$TARGET_HOME/.config/mozilla/firefox/"*.default-release)
    shopt -u nullglob
    for prof in "${FF_PROFS[@]}"; do
      [ -d "$prof" ] || continue
      rm -f "$prof/user.js" "$prof/chrome/userChrome.css" "$prof/chrome/userContent.css" "$prof/chrome/smileos_bg.png"
    done

    printf 'stock\n' > "$DATA_DIR/active_profile"
    reload_shell
    echo "Switched profile -> stock (Fedora KDE BreezeDark)"
    ;;
esac
