#!/usr/bin/env bash
set -euo pipefail

# SmileOS V1 — Emergency Recovery Script (safe from TTY Ctrl+Alt+F3)
# Zero GUI/DBus requirement, NO sudo, NEVER touches VPN or network.

DRY_RUN=0
TARGET_HOME="$HOME"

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
    -h|--help)
      echo "Usage: emergency-rollback.sh [--dry-run] [--target-home <dir>]"
      exit 0
      ;;
    *)
      echo "ERROR: Unknown option: $1" >&2
      exit 2
      ;;
  esac
  shift
done

TS="$(date +%Y%m%d-%H%M%S)"
DATA_DIR="$TARGET_HOME/.local/share/smileos"
CFG_DIR="$TARGET_HOME/.config"
BKP_DIR="$DATA_DIR/backups/emergency-$TS"
LATEST_BKP="$DATA_DIR/backups/latest"
SYSTEMD_USER_DIR="$CFG_DIR/systemd/user"
mkdir -p "$BKP_DIR"

echo "[1/4] Stopping SmileOS user daemons and plasmashell..."
if [ "$DRY_RUN" -eq 0 ]; then
  if command -v systemctl >/dev/null 2>&1; then
    systemctl --user stop plasma-plasmashell.service 2>/dev/null || true
    systemctl --user disable --now smile-daemon.service smile-idle-watch.service 2>/dev/null || true
  fi
  pkill -f "smile_daemon.py" 2>/dev/null || true
  pkill -f "smileos.idle_watch" 2>/dev/null || true
fi

echo "[2/4] Moving away user-space SmileOS overrides..."
if [ -d "$TARGET_HOME/.local/share/plasma/wallpapers/com.smileos.loginwallpaper" ]; then
  mv "$TARGET_HOME/.local/share/plasma/wallpapers/com.smileos.loginwallpaper" "$BKP_DIR/com.smileos.loginwallpaper"
  echo "  -> Moved com.smileos.loginwallpaper to $BKP_DIR"
fi

if [ -d "$TARGET_HOME/.local/share/plasma/look-and-feel/org.smileos.desktop" ]; then
  mv "$TARGET_HOME/.local/share/plasma/look-and-feel/org.smileos.desktop" "$BKP_DIR/org.smileos.desktop"
  echo "  -> Moved org.smileos.desktop to $BKP_DIR"
fi

if [ -d "$TARGET_HOME/.local/share/kwin/effects/login" ]; then
  mv "$TARGET_HOME/.local/share/kwin/effects/login" "$BKP_DIR/kwin_effect_login"
  echo "  -> Moved kwin/effects/login to $BKP_DIR"
fi

if [ -d "$TARGET_HOME/.local/share/fonts/SmileOS" ]; then
  mv "$TARGET_HOME/.local/share/fonts/SmileOS" "$BKP_DIR/fonts_SmileOS"
  echo "  -> Moved fonts/SmileOS to $BKP_DIR"
fi

if [ -d "$CFG_DIR/Kvantum/SmileOS-Retro" ]; then
  mv "$CFG_DIR/Kvantum/SmileOS-Retro" "$BKP_DIR/Kvantum_SmileOS-Retro"
  echo "  -> Moved Kvantum/SmileOS-Retro to $BKP_DIR"
fi
if [ -f "$CFG_DIR/Kvantum/kvantum.kvconfig" ] && grep -q "SmileOS-Retro" "$CFG_DIR/Kvantum/kvantum.kvconfig" 2>/dev/null; then
  mv "$CFG_DIR/Kvantum/kvantum.kvconfig" "$BKP_DIR/kvantum.kvconfig"
fi
rmdir "$CFG_DIR/Kvantum" 2>/dev/null || true

if [ -d "$TARGET_HOME/.local/share/plasma/shells/org.kde.plasma.desktop" ]; then
  mv "$TARGET_HOME/.local/share/plasma/shells/org.kde.plasma.desktop" "$BKP_DIR/shells_org.kde.plasma.desktop"
  echo "  -> Moved shadowing shells/org.kde.plasma.desktop to $BKP_DIR"
fi
rmdir "$TARGET_HOME/.local/share/plasma/shells" 2>/dev/null || true

if [ -f "$SYSTEMD_USER_DIR/plasma-plasmashell.service.d/99-smileos-no-proxy.conf" ]; then
  mv "$SYSTEMD_USER_DIR/plasma-plasmashell.service.d/99-smileos-no-proxy.conf" "$BKP_DIR/99-smileos-no-proxy.conf"
  echo "  -> Moved 99-smileos-no-proxy.conf to $BKP_DIR"
fi
rmdir "$SYSTEMD_USER_DIR/plasma-plasmashell.service.d" 2>/dev/null || true

echo "[3/4] Recovering Plasma configs..."
for f in kscreenlockerrc ksplashrc plasma-org.kde.plasma.desktop-appletsrc plasmashellrc kdeglobals kwinrc plasmarc; do
  if [ -f "$CFG_DIR/$f" ]; then
    cp -a "$CFG_DIR/$f" "$BKP_DIR/$f"
  fi
done

if [ -d "$LATEST_BKP/kde" ]; then
  for f in kdeglobals kwinrc kwinrulesrc plasmarc plasmashellrc kscreenlockerrc ksplashrc konsolerc plasma-org.kde.plasma.desktop-appletsrc; do
    if [ -f "$LATEST_BKP/kde/$f" ]; then
      cp -a "$LATEST_BKP/kde/$f" "$CFG_DIR/$f"
    elif [ -f "$LATEST_BKP/absent_files.txt" ] && grep -Fxq "$f" "$LATEST_BKP/absent_files.txt"; then
      rm -f "$CFG_DIR/$f"
    fi
  done
  echo "  -> Restored KDE configs from $LATEST_BKP"
else
  rm -f "$CFG_DIR/kscreenlockerrc" "$CFG_DIR/ksplashrc" \
        "$CFG_DIR/plasma-org.kde.plasma.desktop-appletsrc" "$CFG_DIR/plasmashellrc"
  echo "  -> No pre-install backup found; reset lockscreen, splash, and panel configs to stock defaults"
fi

echo "[4/4] Reloading Plasma & checking optional system login override..."
if [ "$DRY_RUN" -eq 0 ] && command -v systemctl >/dev/null 2>&1; then
  systemctl --user daemon-reload 2>/dev/null || true
  systemctl --user reset-failed plasma-plasmashell.service 2>/dev/null || true
  systemctl --user start plasma-plasmashell.service 2>/dev/null || true
fi

if [ -f "/etc/plasmalogin.conf.d/99-smileos-plasmalogin.conf" ]; then
  echo "  -> Optional system login override detected at /etc/plasmalogin.conf.d/99-smileos-plasmalogin.conf."
  echo "     This script does not run sudo. To revert it manually:"
  echo "       sudo rm -f /etc/plasmalogin.conf.d/99-smileos-plasmalogin.conf"
else
  echo "  -> No system-level /etc/plasmalogin.conf.d/99-smileos-plasmalogin.conf active."
fi

echo "Done. Emergency backup saved to: $BKP_DIR"
