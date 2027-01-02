#!/usr/bin/env bash
set -euo pipefail

# SmileOS V1 — Clean Rollback Script (user-space, NO sudo, NEVER touches VPN)

DRY_RUN=0
TARGET_HOME="$HOME"
BACKUP_DIR=""

while [ "$#" -gt 0 ]; do
  case "$1" in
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
    --backup)
      shift
      if [ "$#" -eq 0 ]; then
        echo "ERROR: --backup requires a directory path" >&2
        exit 2
      fi
      BACKUP_DIR="$1"
      ;;
    -h|--help)
      echo "Usage: rollback.sh [--backup <dir>] [--dry-run] [--target-home <dir>]"
      exit 0
      ;;
    *)
      echo "ERROR: Unknown option: $1" >&2
      exit 2
      ;;
  esac
  shift
done

DATA_DIR="$TARGET_HOME/.local/share/smileos"
CFG_DIR="$TARGET_HOME/.config"
SYSTEMD_USER_DIR="$CFG_DIR/systemd/user"
if [ -z "$BACKUP_DIR" ]; then
  BACKUP_DIR="$DATA_DIR/backups/latest"
fi

if [ ! -d "$BACKUP_DIR" ]; then
  echo "ERROR: Backup directory not found: $BACKUP_DIR" >&2
  exit 1
fi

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

echo "=== SmileOS V1 Rollback ==="
echo "Target home : $TARGET_HOME"
echo "Backup dir  : $BACKUP_DIR"
echo "Dry-run     : $DRY_RUN"

# 1. Stop plasmashell and SmileOS user services before restoring panel/layout configs
if [ "$DRY_RUN" -eq 0 ] && command -v systemctl >/dev/null 2>&1; then
  systemctl --user stop plasma-plasmashell.service 2>/dev/null || true
  systemctl --user disable --now smile-daemon.service smile-idle-watch.service 2>/dev/null || true
fi
rm -f \
  "$SYSTEMD_USER_DIR/smile-daemon.service" \
  "$SYSTEMD_USER_DIR/smile-idle-watch.service" \
  "$SYSTEMD_USER_DIR/plasma-plasmashell.service.d/99-smileos-no-proxy.conf"
rmdir "$SYSTEMD_USER_DIR/plasma-plasmashell.service.d" 2>/dev/null || true
if [ "$DRY_RUN" -eq 0 ] && command -v systemctl >/dev/null 2>&1; then
  systemctl --user daemon-reload 2>/dev/null || true
fi

# 2. Remove SmileOS plasmoids
for pkg in "${PLASMOIDS[@]}"; do
  if [ "$DRY_RUN" -eq 1 ]; then
    rm -rf "$TARGET_HOME/.local/share/plasma/plasmoids/$pkg"
  elif command -v kpackagetool6 >/dev/null 2>&1; then
    if kpackagetool6 --type Plasma/Applet --show "$pkg" >/dev/null 2>&1; then
      kpackagetool6 --type Plasma/Applet --remove "$pkg" || true
    fi
  fi
done

# 3. Restore KDE configs (removing files that did not exist before install)
for f in "${KDE_FILES[@]}"; do
  if [ -f "$BACKUP_DIR/kde/$f" ]; then
    cp -a "$BACKUP_DIR/kde/$f" "$CFG_DIR/$f"
    echo "  Restored ~/.config/$f"
  elif [ -f "$BACKUP_DIR/absent_files.txt" ] && grep -Fxq "$f" "$BACKUP_DIR/absent_files.txt"; then
    rm -f "$CFG_DIR/$f"
    echo "  Removed ~/.config/$f (absent before install)"
  fi
done

# 4. Restore GTK 3/4 configs
for v in gtk-3.0 gtk-4.0; do
  if [ -d "$BACKUP_DIR/gtk/$v" ]; then
    rm -rf "$CFG_DIR/$v"
    cp -a "$BACKUP_DIR/gtk/$v" "$CFG_DIR/$v"
    echo "  Restored ~/.config/$v/"
  elif [ -f "$BACKUP_DIR/absent_files.txt" ] && grep -Fxq "dir:$v" "$BACKUP_DIR/absent_files.txt"; then
    rm -rf "$CFG_DIR/$v"
    echo "  Removed ~/.config/$v/ (absent before install)"
  fi
done

# 5. Restore Firefox profile styling
if [ -d "$BACKUP_DIR/firefox" ]; then
  for slot in "$BACKUP_DIR/firefox"/prof-*; do
    [ -d "$slot" ] || continue
    [ -f "$slot/profile_path.txt" ] || continue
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
    echo "  Restored Firefox profile: $prof"
  done
fi

# 5b. Restore backed-up TomcatOS autostart entries if present
if [ -d "$BACKUP_DIR/autostart" ]; then
  mkdir -p "$CFG_DIR/autostart"
  for desk in tomcat-hud-terminal.desktop tomcat-idle-watch.desktop; do
    if [ -f "$BACKUP_DIR/autostart/$desk" ]; then
      cp -a "$BACKUP_DIR/autostart/$desk" "$CFG_DIR/autostart/$desk"
      echo "  Restored ~/.config/autostart/$desk"
    fi
  done
fi

# 6. Clear SmileOS runtime & caches
rm -f "$TARGET_HOME"/.cache/icon-cache.kcache "$TARGET_HOME"/.cache/plasma_theme_SmileOS*.kcache
rm -rf "$TARGET_HOME/.local/share/kwin/effects/login"
rm -rf "$TARGET_HOME/.local/share/fonts/SmileOS"
rm -rf "$CFG_DIR/Kvantum/SmileOS-Retro"
if [ -f "$CFG_DIR/Kvantum/kvantum.kvconfig" ] && grep -q "SmileOS-Retro" "$CFG_DIR/Kvantum/kvantum.kvconfig" 2>/dev/null; then
  rm -f "$CFG_DIR/Kvantum/kvantum.kvconfig"
fi
rmdir "$CFG_DIR/Kvantum" 2>/dev/null || true
if [ "$DRY_RUN" -eq 0 ] && command -v fc-cache >/dev/null 2>&1; then
  fc-cache -f "$TARGET_HOME/.local/share/fonts" >/dev/null 2>&1 || true
fi
if [ "$DRY_RUN" -eq 0 ]; then
  RUNTIME_DIR="${XDG_RUNTIME_DIR:-/tmp}/smileos"
  rm -rf "$RUNTIME_DIR"
fi

rm -f "$DATA_DIR/active_profile"

# 7. Restart previously active TomcatOS units and reload Plasma/KWin in live mode
if [ "$DRY_RUN" -eq 0 ]; then
  if [ -f "$BACKUP_DIR/active_tomcat_units.txt" ] && command -v systemctl >/dev/null 2>&1; then
    while IFS= read -r unit; do
      [ -n "$unit" ] || continue
      systemctl --user start "$unit" 2>/dev/null || true
    done < "$BACKUP_DIR/active_tomcat_units.txt"
  fi
  qdbus-qt6 org.kde.KWin /KWin reconfigure 2>/dev/null || true
  systemctl --user reset-failed plasma-plasmashell.service 2>/dev/null || true
  systemctl --user start plasma-plasmashell.service 2>/dev/null || true
fi

echo "=== SmileOS V1 rollback complete ==="
