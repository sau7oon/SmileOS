#!/usr/bin/env bash
set -euo pipefail

# SmileOS V1 — Stage 5 Verification & Sandboxed Dry-Run Harness
# Never touches real $HOME, /etc, live systemd, TomcatOS, or VPN.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

SIM_HOME="$(mktemp -d /tmp/smileos-dryrun-XXXXXX)"
BENCH_DIR="$(mktemp -d /tmp/smileos-bench-XXXXXX)"
trap 'rm -rf "$SIM_HOME" "$BENCH_DIR"' EXIT

echo "[1/5] Shell syntax check (bash -n)..."
for shf in "$REPO_DIR/scripts/"*.sh; do
  bash -n "$shf"
done
echo "  OK: all scripts/*.sh passed bash -n"

echo "[2/5] Python compile check (scripts + daemon)..."
python3 -m py_compile "$REPO_DIR/scripts/generate-plasma-layout.py"
python3 -m compileall -q "$REPO_DIR/daemon"
echo "  OK: Python compile clean"

echo "[3/5] Static safety audit (no sudo exec, no VPN/network commands, no shell=True)..."
python3 - "$REPO_DIR" <<'PY'
import re, sys
from pathlib import Path

repo = Path(sys.argv[1])
targets = list((repo / "scripts").glob("*.sh")) + list((repo / "scripts").glob("*.py")) + list((repo / "systemd").glob("*"))
forbidden_exec = [
    (r"(^|[;&|]\s*)sudo\s+", "sudo invocation"),
    (r"\bnmcli\b", "nmcli network control"),
    (r"\bmihomo\b", "mihomo VPN call"),
    (r"\bkoala-clash\b", "koala-clash VPN call"),
    (r"\bip\s+link\b", "ip link interface control"),
    (r"shell\s*=\s*True", "subprocess shell=True"),
]

for fp in targets:
    if not fp.is_file() or fp.name == "verify-stage5.sh":
        continue
    for lineno, raw in enumerate(fp.read_text(encoding="utf-8").splitlines(), 1):
        s = raw.strip()
        if not s or s.startswith("#") or s.startswith("echo "):
            continue
        for pat, desc in forbidden_exec:
            if re.search(pat, s):
                raise AssertionError(f"Safety violation ({desc}) in {fp}:{lineno}: {s}")

# Check systemd units exist and carry loopback NO_PROXY where needed
daemon_unit = (repo / "systemd/smile-daemon.service").read_text(encoding="utf-8")
assert "NO_PROXY=127.0.0.1,localhost" in daemon_unit
assert "After=plasma-workspace.target graphical-session.target" in daemon_unit
idle_unit = (repo / "systemd/smile-idle-watch.service").read_text(encoding="utf-8")
assert "smileos.idle_watch" in idle_unit
assert "After=plasma-workspace.target graphical-session.target" in idle_unit
dropin = (repo / "systemd/plasma-plasmashell-no-proxy.conf").read_text(encoding="utf-8")
assert "NO_PROXY=127.0.0.1,localhost" in dropin
assert "KillMode=process" in dropin
import xml.etree.ElementTree as ET
ET.parse(repo / "themes/plasma-theme/SmileOS-Dark/widgets/panel-background.svg")
print("  OK: static safety audit & systemd unit checks passed")
PY

echo "[4/5] End-to-end sandboxed dry-run simulation in $SIM_HOME..."
MOCK_ACT="11111111-2222-3333-4444-555555555555"
MOCK_UPDATES="/usr/share/plasma/shells/org.kde.plasma.desktop/contents/updates/mock.js"
mkdir -p "$SIM_HOME/.config/gtk-3.0" "$SIM_HOME/.mozilla/firefox/mock.default-release/chrome"

cat > "$SIM_HOME/.config/kdeglobals" <<'EOF'
[General]
ColorScheme=TomcatPurple

[Icons]
Theme=Tomcat-Purple-Icons

[KDE]
LookAndFeelPackage=org.kde.breezedark.desktop
EOF

cat > "$SIM_HOME/.config/kwinrc" <<'EOF'
[org.kde.kdecoration2]
BorderSize=None
library=org.kde.kwin.aurorae
theme=TomcatOS-F14
EOF

cat > "$SIM_HOME/.config/plasmarc" <<'EOF'
[Theme]
name=Tomcat-Purple
EOF

cat > "$SIM_HOME/.config/plasmashellrc" <<EOF
[PlasmaViews][Panel 57]
thickness=38

[Updates]
performed=$MOCK_UPDATES
EOF

cat > "$SIM_HOME/.config/kscreenlockerrc" <<'EOF'
[Greeter]
WallpaperPlugin=com.tomcatos.loginwallpaper
EOF

cat > "$SIM_HOME/.config/plasma-org.kde.plasma.desktop-appletsrc" <<EOF
[Containments][1]
activityId=$MOCK_ACT
plugin=org.kde.plasma.folder
EOF

printf '[Settings]\ngtk-application-prefer-dark-theme=1\n' > "$SIM_HOME/.config/gtk-3.0/settings.ini"
printf 'user_pref("mock.tomcat", true);\n' > "$SIM_HOME/.mozilla/firefox/mock.default-release/user.js"
printf '/* mock tomcat chrome */\n' > "$SIM_HOME/.mozilla/firefox/mock.default-release/chrome/userChrome.css"
mkdir -p "$SIM_HOME/.config/autostart"
printf '[Desktop Entry]\nName=TOMCAT OS HUD Terminal\n' > "$SIM_HOME/.config/autostart/tomcat-hud-terminal.desktop"
cat > "$SIM_HOME/.config/kwinrulesrc" <<'EOF'
[General]
Order=steam,tomcat-hud-terminal

[tomcat-hud-terminal]
Description=TOMCAT OS Persistent HUD Terminal
wmclass=org.kde.konsole
EOF

ORIG_SNAP="$(mktemp -d /tmp/smileos-orig-XXXXXX)"
trap 'rm -rf "$SIM_HOME" "$BENCH_DIR" "$ORIG_SNAP"' EXIT
cp -a "$SIM_HOME/.config/kdeglobals" "$ORIG_SNAP/kdeglobals"
cp -a "$SIM_HOME/.config/kwinrc" "$ORIG_SNAP/kwinrc"
cp -a "$SIM_HOME/.config/kwinrulesrc" "$ORIG_SNAP/kwinrulesrc"
cp -a "$SIM_HOME/.config/kscreenlockerrc" "$ORIG_SNAP/kscreenlockerrc"
cp -a "$SIM_HOME/.config/plasma-org.kde.plasma.desktop-appletsrc" "$ORIG_SNAP/appletsrc"
cp -a "$SIM_HOME/.mozilla/firefox/mock.default-release/chrome/userChrome.css" "$ORIG_SNAP/userChrome.css"
cp -a "$SIM_HOME/.config/autostart/tomcat-hud-terminal.desktop" "$ORIG_SNAP/tomcat-hud-terminal.desktop"

# 4a. Install dry-run
"$REPO_DIR/scripts/install.sh" --dry-run --target-home "$SIM_HOME" >/dev/null

# Verify staged artifacts
test -L "$SIM_HOME/.local/share/smileos/backups/latest"
test -f "$SIM_HOME/.local/share/smileos/daemon/smile_daemon.py"
test -f "$SIM_HOME/.local/share/smileos/daemon/smile_ctl.py"
test -f "$SIM_HOME/.local/share/smileos/daemon/smile_term.py"
test ! -f "$SIM_HOME/.config/autostart/tomcat-hud-terminal.desktop"
test -f "$SIM_HOME/.local/share/smileos/backups/latest/autostart/tomcat-hud-terminal.desktop"
grep -q "^Order=steam$" "$SIM_HOME/.config/kwinrulesrc"
! grep -q "tomcat-hud-terminal" "$SIM_HOME/.config/kwinrulesrc"
test -f "$SIM_HOME/.local/share/wallpapers/SmileOS/v1_descent_1920x1200.png"
test -f "$SIM_HOME/.local/share/aurorae/themes/SmileOS-V1/metadata.json"
test -L "$SIM_HOME/.local/share/kwin/decorations/SmileOS-V1"
test -f "$SIM_HOME/.local/share/color-schemes/SmileOS.colors"
test -f "$SIM_HOME/.local/share/plasma/desktoptheme/SmileOS-Dark/metadata.json"
test -f "$SIM_HOME/.local/share/icons/SmileOS-Icons/index.theme"
test -f "$SIM_HOME/.local/share/plasma/look-and-feel/org.smileos.desktop/contents/splash/Splash.qml"
test -f "$SIM_HOME/.local/share/plasma/wallpapers/com.smileos.loginwallpaper/contents/images/v1_ultrakill_schematic.png"
test -f "$SIM_HOME/.local/share/konsole/SmileOS.profile"
test -f "$SIM_HOME/.config/gtk-3.0/gtk.css"
test -f "$SIM_HOME/.config/gtk-4.0/gtk.css"
test -f "$SIM_HOME/.mozilla/firefox/mock.default-release/chrome/smileos_bg.png"
test -f "$SIM_HOME/.config/systemd/user/smile-daemon.service"
test -f "$SIM_HOME/.config/systemd/user/smile-idle-watch.service"
test -f "$SIM_HOME/.config/systemd/user/plasma-plasmashell.service.d/99-smileos-no-proxy.conf"
test -f "$SIM_HOME/.config/ksplashrc"

# Verify plasmoids + rewritten ctlBin
for pkg in org.smileos.topbar org.smileos.rightpanel org.smileos.integrity org.smileos.bottombar; do
  test -f "$SIM_HOME/.local/share/plasma/plasmoids/$pkg/metadata.json"
done
grep -q "$SIM_HOME/.local/share/smileos/daemon/smile_ctl.py" \
  "$SIM_HOME/.local/share/plasma/plasmoids/org.smileos.rightpanel/contents/ui/main.qml"
grep -q "$SIM_HOME/.local/share/smileos/daemon/smile_ctl.py" \
  "$SIM_HOME/.local/share/plasma/plasmoids/org.smileos.bottombar/contents/ui/main.qml"
grep -q "$SIM_HOME/.local/share/smileos/daemon/smile_ctl.py" \
  "$SIM_HOME/.local/share/plasma/plasmoids/org.smileos.integrity/contents/ui/main.qml"
grep -q "$SIM_HOME/.local/share/smileos/daemon/smile_term.py" \
  "$SIM_HOME/.local/share/plasma/plasmoids/org.smileos.integrity/contents/ui/main.qml"

# Verify generated Plasma layout preserves activityId, [Updates], unique applet IDs, thicknesses & always-visible
grep -q "activityId=$MOCK_ACT" "$SIM_HOME/.config/plasma-org.kde.plasma.desktop-appletsrc"
for applet in org.smileos.integrity org.smileos.topbar org.smileos.rightpanel org.smileos.bottombar; do
  grep -q "plugin=$applet" "$SIM_HOME/.config/plasma-org.kde.plasma.desktop-appletsrc"
done
python3 - "$SIM_HOME/.config/plasma-org.kde.plasma.desktop-appletsrc" "$SIM_HOME/.config/kdeglobals" "$SIM_HOME/.config/ksplashrc" <<'PY'
import re, sys
from pathlib import Path

appletsrc = Path(sys.argv[1]).read_text(encoding="utf-8")
ids = re.findall(r"^\[Containments\]\[\d+\]\[Applets\]\[(\d+)\]$", appletsrc, flags=re.MULTILINE)
assert len(ids) == 6, f"Expected 6 applets, got {ids}"
assert len(ids) == len(set(ids)), f"Duplicate applet IDs detected: {ids}"

kdeglobals = Path(sys.argv[2]).read_text(encoding="utf-8")
assert "LookAndFeelPackage=org.kde.breezedark.desktop" in kdeglobals
assert "[Colors:View]" in kdeglobals and "BackgroundNormal=0,0,0" in kdeglobals
assert "11,7,20" not in kdeglobals
ksplashrc = Path(sys.argv[3]).read_text(encoding="utf-8")
assert "Theme=org.smileos.desktop" in ksplashrc
PY
grep -q "performed=$MOCK_UPDATES" "$SIM_HOME/.config/plasmashellrc"
grep -q "thickness=34" "$SIM_HOME/.config/plasmashellrc"
grep -q "thickness=272" "$SIM_HOME/.config/plasmashellrc"
grep -q "thickness=40" "$SIM_HOME/.config/plasmashellrc"
grep -q "panelVisibility=0" "$SIM_HOME/.config/plasmashellrc"
test "$(grep -c 'panelVisibility=0' "$SIM_HOME/.config/plasmashellrc")" -eq 3

# 4b. Profile switcher round-trip
STATUS_OUT="$("$REPO_DIR/scripts/switch-profile.sh" status --dry-run --target-home "$SIM_HOME")"
grep -q "Active profile : smileos" <<<"$STATUS_OUT"

"$REPO_DIR/scripts/switch-profile.sh" tomcatos --dry-run --target-home "$SIM_HOME" >/dev/null
test "$(cat "$SIM_HOME/.local/share/smileos/active_profile")" = "tomcatos"
grep -q "ColorScheme=TomcatPurple" "$SIM_HOME/.config/kdeglobals"
cmp -s "$ORIG_SNAP/kscreenlockerrc" "$SIM_HOME/.config/kscreenlockerrc"

"$REPO_DIR/scripts/switch-profile.sh" smileos --dry-run --target-home "$SIM_HOME" >/dev/null
test "$(cat "$SIM_HOME/.local/share/smileos/active_profile")" = "smileos"
grep -q "ColorScheme=SmileOS" "$SIM_HOME/.config/kdeglobals"
test -f "$SIM_HOME/.config/ksplashrc"

"$REPO_DIR/scripts/switch-profile.sh" stock --dry-run --target-home "$SIM_HOME" >/dev/null
test "$(cat "$SIM_HOME/.local/share/smileos/active_profile")" = "stock"
grep -q "ColorScheme=BreezeDark" "$SIM_HOME/.config/kdeglobals"
test ! -f "$SIM_HOME/.config/ksplashrc"
test ! -f "$SIM_HOME/.config/plasma-org.kde.plasma.desktop-appletsrc"
test ! -f "$SIM_HOME/.config/systemd/user/plasma-plasmashell.service.d/99-smileos-no-proxy.conf"

# 4c. Full rollback byte-for-byte restoration
"$REPO_DIR/scripts/switch-profile.sh" smileos --dry-run --target-home "$SIM_HOME" >/dev/null
"$REPO_DIR/scripts/rollback.sh" --dry-run --target-home "$SIM_HOME" >/dev/null
cmp -s "$ORIG_SNAP/kdeglobals" "$SIM_HOME/.config/kdeglobals"
cmp -s "$ORIG_SNAP/kwinrc" "$SIM_HOME/.config/kwinrc"
cmp -s "$ORIG_SNAP/kscreenlockerrc" "$SIM_HOME/.config/kscreenlockerrc"
cmp -s "$ORIG_SNAP/kwinrulesrc" "$SIM_HOME/.config/kwinrulesrc"
cmp -s "$ORIG_SNAP/tomcat-hud-terminal.desktop" "$SIM_HOME/.config/autostart/tomcat-hud-terminal.desktop"
cmp -s "$ORIG_SNAP/appletsrc" "$SIM_HOME/.config/plasma-org.kde.plasma.desktop-appletsrc"
cmp -s "$ORIG_SNAP/userChrome.css" "$SIM_HOME/.mozilla/firefox/mock.default-release/chrome/userChrome.css"
test ! -f "$SIM_HOME/.config/ksplashrc"
test ! -f "$SIM_HOME/.config/systemd/user/smile-daemon.service"
test ! -f "$SIM_HOME/.config/systemd/user/plasma-plasmashell.service.d/99-smileos-no-proxy.conf"

# 4d. Emergency rollback dry-run
"$REPO_DIR/scripts/install.sh" --dry-run --target-home "$SIM_HOME" >/dev/null
"$REPO_DIR/scripts/emergency-rollback.sh" --dry-run --target-home "$SIM_HOME" >/dev/null
test ! -d "$SIM_HOME/.local/share/plasma/wallpapers/com.smileos.loginwallpaper"
test ! -d "$SIM_HOME/.local/share/plasma/look-and-feel/org.smileos.desktop"
test ! -f "$SIM_HOME/.config/systemd/user/plasma-plasmashell.service.d/99-smileos-no-proxy.conf"
ls -d "$SIM_HOME/.local/share/smileos/backups/emergency-"* >/dev/null
echo "  OK: install, switch-profile (smileos/tomcatos/stock), rollback (byte-for-byte), and emergency-rollback verified"

echo "[5/5] Isolated SmileDaemon performance benchmark..."
SMILEOS_CONFIG_DIR="$BENCH_DIR/cfg" \
SMILEOS_DATA_DIR="$BENCH_DIR/data" \
SMILEOS_RUNTIME_DIR="$BENCH_DIR/run" \
PYTHONPATH="$REPO_DIR/daemon" \
python3 - <<'PY'
import os, sys, time
from pathlib import Path

sys.path.insert(0, os.environ["PYTHONPATH"])
from smile_daemon import SmileDaemon

d = SmileDaemon()
# Prime counters
d.step(force=True, apply_auto=False)
# Warm step latency across 5 runs
times = []
for _ in range(5):
    t0 = time.perf_counter()
    d.step(force=False, apply_auto=False)
    times.append((time.perf_counter() - t0) * 1000.0)

avg_ms = sum(times) / len(times)
max_ms = max(times)
rss_kb = 0
for line in Path("/proc/self/status").read_text(encoding="utf-8").splitlines():
    if line.startswith("VmRSS:"):
        rss_kb = int(line.split()[1])
        break
tel_bytes = Path(d.paths.telemetry_file).stat().st_size
print(f"  OK: warm step avg={avg_ms:.2f} ms (max={max_ms:.2f} ms), VmRSS={rss_kb / 1024.0:.1f} MB, telemetry.json={tel_bytes / 1024.0:.2f} KB")
PY

echo "=== STAGE 5 VERIFICATION PASSED ==="
