#!/usr/bin/env bash
set -euo pipefail

# SmileOS V1 — Reversible system-level installer for plasma-login-manager (plasmalogin).
# Installs com.smileos.loginwallpaper into /usr/share/plasma/wallpapers/ and replaces
# /etc/plasmalogin.conf.d/99-tomcat-os.conf (backing it up safely first) with
# /etc/plasmalogin.conf.d/99-smileos-plasmalogin.conf.
#
# Does NOT invoke sudo itself and does NOT restart plasmalogin.service (which would
# terminate the active desktop session). Changes apply on the next reboot or logout.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WALLPAPER_SRC="$SCRIPT_DIR/com.smileos.loginwallpaper"
WALLPAPER_DST="/usr/share/plasma/wallpapers/com.smileos.loginwallpaper"
CONF_DIR="/etc/plasmalogin.conf.d"
CONF_SRC="$SCRIPT_DIR/configs/99-smileos-plasmalogin.conf"
CONF_DST="$CONF_DIR/99-smileos-plasmalogin.conf"
TOMCAT_CONF="$CONF_DIR/99-tomcat-os.conf"
BACKUP_DIR="/var/backups/smileos-plasmalogin"
TOMCAT_BACKUP="$BACKUP_DIR/99-tomcat-os.conf"

usage() {
  echo "Usage: sudo $0 {install|rollback}"
}

ACTION="${1:-}"
if [ "$ACTION" != "install" ] && [ "$ACTION" != "rollback" ]; then
  usage >&2
  exit 1
fi

if [ "$(id -u)" -ne 0 ]; then
  echo "Error: root privileges are required for /etc/plasmalogin.conf.d and /usr/share/plasma/wallpapers." >&2
  echo "Run manually in Konsole: sudo $0 $ACTION" >&2
  exit 1
fi

case "$ACTION" in
  install)
    if [ ! -f "$WALLPAPER_SRC/metadata.json" ]; then
      echo "Error: missing $WALLPAPER_SRC/metadata.json" >&2
      exit 1
    fi
    if [ ! -f "$CONF_SRC" ]; then
      echo "Error: missing $CONF_SRC" >&2
      exit 1
    fi

    echo "[1/4] Installing wallpaper plugin -> $WALLPAPER_DST"
    rm -rf "$WALLPAPER_DST"
    cp -a "$WALLPAPER_SRC" "$WALLPAPER_DST"
    chown -R root:root "$WALLPAPER_DST"
    chmod -R a+rX "$WALLPAPER_DST"

    echo "[2/4] Backing up conflicting TomcatOS config (if present)..."
    mkdir -p "$CONF_DIR"
    if [ -f "$TOMCAT_CONF" ]; then
      mkdir -p "$BACKUP_DIR"
      if [ ! -f "$TOMCAT_BACKUP" ]; then
        cp -a "$TOMCAT_CONF" "$TOMCAT_BACKUP"
        echo "  -> Backed up original $TOMCAT_CONF -> $TOMCAT_BACKUP"
      else
        echo "  -> Preserving existing backup $TOMCAT_BACKUP"
      fi
      rm -f "$TOMCAT_CONF"
      echo "  -> Removed $TOMCAT_CONF (so it cannot override 99-smileos-plasmalogin.conf alphabetically)"
    else
      echo "  -> No $TOMCAT_CONF present"
    fi

    echo "[3/4] Installing SmileOS config -> $CONF_DST"
    cp -a "$CONF_SRC" "$CONF_DST"
    chown root:root "$CONF_DST"
    chmod 0644 "$CONF_DST"

    echo "[4/4] Verification (plasmalogin.service is NOT restarted to keep your active session safe):"
    ls -la "$CONF_DIR"
    ls -la "$WALLPAPER_DST"
    echo "Done! SmileOS login screen will appear on the next reboot or logout."
    ;;

  rollback)
    echo "[1/3] Removing SmileOS login screen config and wallpaper..."
    rm -f "$CONF_DST"
    rm -rf "$WALLPAPER_DST"

    echo "[2/3] Restoring original TomcatOS config (if backed up)..."
    if [ -f "$TOMCAT_BACKUP" ]; then
      mkdir -p "$CONF_DIR"
      cp -a "$TOMCAT_BACKUP" "$TOMCAT_CONF"
      chown root:root "$TOMCAT_CONF"
      chmod 0644 "$TOMCAT_CONF"
      echo "  -> Restored $TOMCAT_CONF from $TOMCAT_BACKUP"
    else
      echo "  -> No backup found at $TOMCAT_BACKUP"
    fi

    echo "[3/3] Verification:"
    ls -la "$CONF_DIR"
    echo "Rollback complete! Applies on the next reboot or logout."
    ;;
esac
