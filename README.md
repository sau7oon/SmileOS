<p align="center">
  <img src="./assets/previews/banner.png" alt="SmileOS V1 — ULTRAKILL-inspired KDE Plasma 6 Desktop Environment" width="100%" />
</p>

<p align="center">
  <sub><em>Note: The cover banner above is a promotional graphic artwork, not an actual OS screenshot — see real desktop &amp; boot screenshots in <a href="#visual-preview">Visual Preview</a> below.</em></sub>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/status-active%20development%20(alpha)-E60019?style=for-the-badge" alt="Active Development" />
  <img src="https://img.shields.io/badge/Fedora-KDE%20Plasma%206%20(Wayland)-FFFFFF?style=for-the-badge&labelColor=111111" alt="Fedora KDE Plasma 6 Wayland" />
  <img src="https://img.shields.io/badge/install-user--space%20(no%20sudo)-FFD000?style=for-the-badge&labelColor=111111" alt="User-Space Install" />
  <img src="https://img.shields.io/badge/license-GPL--3.0-FFFFFF?style=for-the-badge&labelColor=111111" alt="GPL-3.0 License" />
</p>

# SmileOS v0.1.0 Alpha (Codename: V1)

An **ULTRAKILL / V1-inspired** custom desktop environment, live hardware diagnostics HUD, and visual theme suite for **Fedora Linux / KDE Plasma 6 (Wayland)**.

SmileOS transforms your laptop into a live diagnostic machine interface — tracking system health, power draw, thermal state, VPN link stability, and live journald events in real time using a lightweight pure-Python daemon and native KDE Plasma 6 QML widgets.

> [!IMPORTANT]
> **Work in Progress (`v0.1.0 Alpha`):** SmileOS is currently under **active development**. New features, HUD modules, diagnostic checks, visual refinements, and customization tools will continue to be added over time. Layouts, config keys, and visuals may evolve between alpha updates.

> **Safe & Reversible:** SmileOS is a user-space customization layer — **not** a custom ISO. Core installation requires **no `sudo`**, never modifies VPN or network settings, and automatically creates a full pre-install backup so you can switch back or roll back at any time (including from a TTY).

---

## Visual Preview

### Live Desktop (Fedora KDE Plasma 6 — Wayland)

<p align="center">
  <img src="./assets/previews/desktop.png" alt="SmileOS V1 Live Desktop Screenshot" width="100%" />
</p>

| Boot Splash (`KSplash` Typewriter) | Lock / Login Screen (`MACHINE ACCESS`) |
| --- | --- |
| <img src="./themes/look-and-feel/org.smileos.desktop/contents/previews/splash.png" alt="SmileOS KSplash Boot Sequence" width="100%" /> | <img src="./assets/previews/login_preview.png" alt="SmileOS MACHINE ACCESS Lock and Login Screen" width="100%" /> |

---

## Core Features

### Left Panel — `SYSTEM INTEGRITY` (`org.smileos.integrity`)
- **Integrity Rank Engine (`P / S / A / B / C / D`):** scores actual system health from live checks — sustained gaming or heavy workload without overheating or throttling never lowers your rank.
- **Interactive V1 Damage Schematic:** multi-layer SVG wireframe (`240×288`, 8 independent damage zones) that highlights affected subsystems in real time.
- **`STATUS UPDATE:` Typewriter Card:** ULTRAKILL-style two-column status readout (`MACHINE ID: V1`, `LOCATION: APPROACHING HELL`, `CURRENT OBJECTIVE: FIND A WEAPON` + `MANKIND IS DEAD. / BLOOD IS FUEL. / HELL IS FULL.`) with tuned per-segment pauses and click-to-replay.
- **Collapsible Inline `V1 SHELL` (`smile_term.py`):** compact command bar under the V1 diagram that expands into an inline terminal supporting `.desktop` GUI app auto-detection, detached background launches (GUI apps stay open after launching), built-in `open`, and native `kdialog` `SUDO_ASKPASS` password prompts for `sudo` commands.
- **Live Uptime:** real system uptime and active session duration.

### Top Bar — `DAMAGE REPORT` (`org.smileos.topbar`)
- **8 Diagnostic Categories:** `CORE`, `OPTICS`, `MEMORY`, `STORAGE`, `UPLINK`, `POWER`, `SERVICES`, and `KERNEL`.
- **5 Severity Levels:** `OPERATIONAL`, `NOTICE`, `WARNING`, `DAMAGED`, and `CRITICAL`, with kernel noise filtering.
- **Smart `UPLINK` (Mihomo / Clash VPN):** intentionally disconnected VPNs are never treated as faults; unexpected drops trigger `DAMAGE REPORT`, highlight V1's wings on the schematic, and surface cause, timestamp, journal details, and recovery actions.
- **Kernel Log Viewer:** inspect filtered kernel diagnostics directly inside the report drawer.

### Right Panel — `FUEL RANK` & `V1 // SYS LOG` (`org.smileos.rightpanel`)
- **ULTRAKILL `FUEL RANK`:** maps battery charge to dynamically colored ranks (`100%` `ULTRAKILL` → `90–99%` `SSSHitstorm` → `80–89%` `SSadistic` → `65–79%` `Supreme` → `50–64%` `Anarchic` → `35–49%` `Brutal` → `20–34%` `Chaotic` → `0–19%` `Destructive`).
- **Live Power & Thermals:** real-time wattage (W), remaining runtime estimate, battery health (automatically ignoring wireless peripherals such as `hidpp_battery_*`), and flicker-free CPU / RAM / GPU / Temperature gauges.
- **`V1 // SYS LOG`:** live OS event stream merging `journalctl` entries with SmileOS state transitions (`power_mode`, `fuel.rank`, `vpn.state`, `integrity.rank`, `damage_count`), with `[LIVE]` / `[HOLD]` pause control.

### `POWER PROFILE: AUTO`
- Switches between `SURVIVAL`, `STANDARD`, and `OVERDRIVE` via `tuned-ppd` (`UPower.PowerProfiles`) using configurable rules, hysteresis, and thermal protection.

### Bottom Bar (`org.smileos.bottombar`)
- Collapsible bottom dock featuring a searchable application launcher and quick system controls.

### Lightweight Pure-Python Daemon (`smile-daemon` + `smile-idle-watch`)
- **Zero external Python dependencies:** Python 3 standard library only.
- **Low overhead:** ~25 MB RSS, ~1 ms warm collection cycle.
- **Zero SSD wear:** writes telemetry snapshots exclusively to `tmpfs` (`$XDG_RUNTIME_DIR/smileos/telemetry.json`).
- **Local IPC:** read-only loopback HTTP API (`127.0.0.1:17421`), UNIX domain socket control interface (`smile_ctl.py`), and Wayland `ext_idle_notifier_v1` idle watcher to dial down polling when asleep/idle.

### Visual Theme Suite
- **Color Scheme & Plasma Theme:** `SmileOS.colors` and `SmileOS-Dark` (monochrome `#000000` / `#FFFFFF` with `#E60019` crimson and `#FFD000` yellow accents).
- **KWin Window Decoration & Effects:** `SmileOS-V1` Aurorae theme (5 px sculpted pitch-black 3D frame, raised inset titlebar plate, framed app icon, double-beveled `[ _ ][ □ ]  [ × ]` controls) and user-space KWin 6 `login` hold-and-fade scripted effect.
- **Icons:** `SmileOS-Icons` icon theme with gradient crimson folders, retro crimson `Desktop` mini-screen icon, and high-legibility `Home` / `Trash` icons.
- **App Styling:** `SmileOS-Retro` Kvantum Qt6 theme (pitch-black 2 px double-bevels, sunken views, `#6E121B` selection, checkerboard scrollbars with boxed `▲`/`▼` buttons), matching GTK 3/4 themes, Konsole `SmileOS` profile with classic MenuBar and `smile_fetch.py` V1 telemetry banner, and Firefox `userChrome.css` / `userContent.css` dark styling with Blood Moon New Tab artwork.
- **Typography & Wallpapers:** bundled **VCR OSD Mono** font (`VCR_OSD_MONO_1.001.ttf` with clean Cyrillic fallback) and bundled 4K/HD V1 wallpapers.

### Boot Splash & `MACHINE ACCESS` Login / Lock Screen
- **KSplash (`org.smileos.desktop`):** VSync-driven `FrameAnimation` typewriter boot sequence (`SMILE OS // MACHINE INTERFACE // V1 ... NOW SMILE.`, tuned to ~1.62 s so it completes cleanly inside KDE's splash window), seamlessly held and faded out by KWin's `login` effect.
- **Lock & Login Wallpaper (`com.smileos.loginwallpaper`):** pure black grid HUD with the canonical ULTRAKILL V1 T-pose schematic, native centered KDE login controls, and built-in `DisableBlur` (`Sharp Background`, enabled by default) to keep the background crisp while entering your password without altering PAM or password animations.

---

## Requirements

- **OS & Desktop:** Fedora Linux with KDE Plasma 6 (Wayland) — developed and tested on Fedora 45 / Plasma 6.8.
- **Runtime:** Python 3 (stdlib only), `systemd --user`, `kpackagetool6`.
- **Recommended tools:** `kvantum` (`sudo dnf install kvantum` — optional, for the full `SmileOS-Retro` 3D Qt widget theme; `install.sh` auto-detects `libkvantum.so` and falls back cleanly to `Breeze`), `kdialog` (for `V1 SHELL` masked `SUDO_ASKPASS` prompts), `konsole`, `tuned-ppd` or `power-profiles-daemon` (for `POWER PROFILE`), and Firefox (optional browser theme).

---

## Installation

### 1. Clone the repository

```bash
git clone https://github.com/sau7oon/SmileOS.git
cd SmileOS
```

### 2. Optional pre-flight verification

Verify shell syntax, Python compilation, safety audits, sandboxed dry-run install/rollback, unit tests, and daemon benchmark without touching your system:

```bash
PYTHONPATH=daemon python3 -m unittest discover -s tests -v
./scripts/verify-stage5.sh
```

### 3. Install in user-space (no `sudo`)

`install.sh` backs up your existing KDE, GTK, and Firefox configuration into `~/.local/share/smileos/backups/`, installs the daemon, plasmoids, themes, icons, font, wallpapers, lock screen wallpaper, boot splash, and `systemd --user` units, and never touches VPN/network settings:

```bash
./scripts/install.sh
```

Useful installer flags:

| Flag | Purpose |
| --- | --- |
| `--dry-run` | Stage the full install into a temporary directory without modifying `$HOME` |
| `--skip-firefox` | Leave your Firefox profile (`user.js` / `chrome/`) untouched |
| `--skip-reload` | Write files and configs without restarting `plasmashell` or services |
| `--target-home <dir>` | Install into an alternate home directory (for testing) |

### 4. Preview the boot splash without rebooting

```bash
ksplashqml --window --test org.smileos.desktop
```

### 5. Optional: Apply to the system boot login screen (`plasmalogin`, requires `sudo`)

Fedora's `plasma-login-manager` runs before your user session and only reads `/etc/plasmalogin.conf.d/` and `/usr/share/plasma/wallpapers/`. If you want the same `MACHINE ACCESS` wallpaper and sharp (unblurred) background on initial boot login, run the reversible helper manually (see [`login/README.md`](./login/README.md)):

```bash
# Install (applies on next logout or reboot; never kills your current session)
sudo ./login/apply-system-login.sh install

# Roll back system login screen changes
sudo ./login/apply-system-login.sh rollback
```

---

## Profile Switching & Rollback

```bash
# Check active profile
./scripts/switch-profile.sh status

# Switch back to stock KDE Plasma or return to SmileOS
./scripts/switch-profile.sh stock
./scripts/switch-profile.sh smileos

# Also supported if a TomcatOS pre-install profile snapshot was detected
./scripts/switch-profile.sh tomcatos

# Full rollback to your pre-install backup
./scripts/rollback.sh

# Emergency TTY recovery (Ctrl+Alt+F3, works with no GUI and no sudo)
./scripts/emergency-rollback.sh
```

Font-only installation and rollback details are documented in [`assets/fonts/README.md`](./assets/fonts/README.md).

---

## Standalone Daemon Test (Isolated)

Collect a single live telemetry snapshot into `/tmp` without installing anything:

```bash
SMILEOS_RUNTIME_DIR=/tmp/smileos-test/run \
SMILEOS_DATA_DIR=/tmp/smileos-test/data \
SMILEOS_CONFIG_DIR=/tmp/smileos-test/cfg \
python3 daemon/smile_daemon.py --once

SMILEOS_RUNTIME_DIR=/tmp/smileos-test/run \
SMILEOS_DATA_DIR=/tmp/smileos-test/data \
SMILEOS_CONFIG_DIR=/tmp/smileos-test/cfg \
python3 daemon/smile_ctl.py status
```

---

## Roadmap (In Progress)

Planned additions as SmileOS continues evolving beyond `v0.1.0 Alpha`:

- Interactive `POWER PROFILE: AUTO` rule editor UI inside Plasma widgets (thresholds, battery bands, thermal limits, and app rules).
- Expanded `DAMAGE REPORT` self-healing actions and richer per-category troubleshooting hints.
- Additional V1 HUD widgets, subtle status animations, and customization toggles.
- Broader application theme coverage across common Linux desktop utilities.

---

## Repository Structure

```text
SmileOS/
├── README.md                 # Project overview and installation guide
├── DESIGN_SPEC.md            # Visual & architecture specification
├── LICENSE                   # GNU GPL-3.0
├── assets/
│   ├── fonts/                # Bundled VCR OSD Mono font + README
│   ├── previews/             # GitHub hero banner, live desktop screenshot & login preview
│   ├── svg/                  # Layered V1 diagram (base + 8 damage zone SVGs)
│   └── wallpapers/           # Bundled 4K/HD V1 wallpapers + wallpapers.json
├── daemon/
│   ├── smile_daemon.py       # Telemetry & diagnostics daemon (--once supported)
│   ├── smile_ctl.py          # CLI controller & IPC client
│   ├── smile_term.py         # V1 SHELL command runner (detached GUI + sudo askpass)
│   ├── smile_askpass.py      # Native kdialog masked SUDO_ASKPASS helper
│   ├── smile_fetch.py        # Minimalist ULTRAKILL V1 terminal fetch banner
│   └── smileos/              # Collectors, diagnostics, integrity, fuel rank, IPC, idle watcher
├── plasmoids/
│   ├── org.smileos.topbar/       # Top bar + DAMAGE REPORT drawer
│   ├── org.smileos.bottombar/    # Collapsible bottom dock + app launcher
│   ├── org.smileos.rightpanel/   # FUEL RANK, gauges, V1 // SYS LOG
│   └── org.smileos.integrity/    # SYSTEM INTEGRITY, V1 schematic, STATUS UPDATE, V1 SHELL
├── themes/
│   ├── color-scheme/         # SmileOS.colors
│   ├── plasma-theme/         # SmileOS-Dark
│   ├── kvantum/SmileOS-Retro/# Pitch-black 3D double-bevel Kvantum Qt6 theme
│   ├── kwin-decoration/      # SmileOS-V1 (Aurorae)
│   ├── kwin-effects/login/   # KWin 6 splash hold-and-fade scripted effect
│   ├── look-and-feel/        # org.smileos.desktop (KSplash typewriter)
│   ├── icons/SmileOS-Icons/  # Gradient crimson folders & SmileOS icon theme
│   ├── konsole/              # SmileOS Konsole profile, colorscheme, bashrc
│   ├── gtk-3.0/ gtk-4.0/     # GTK dark styling
│   └── firefox/              # userChrome.css, userContent.css, user.js, New Tab art
├── login/
│   ├── com.smileos.loginwallpaper/  # MACHINE ACCESS wallpaper + DisableBlur option
│   ├── configs/                     # kscreenlockerrc, ksplashrc, 99-smileos-plasmalogin.conf
│   ├── apply-system-login.sh        # Optional reversible sudo installer for plasmalogin
│   └── README.md
├── systemd/                  # User-space daemon, idle watcher & loopback NO_PROXY drop-in
├── scripts/
│   ├── install.sh            # User-space installer with automatic backup
│   ├── switch-profile.sh     # Switch between smileos / stock (/ tomcatos)
│   ├── rollback.sh           # Restore pre-install backup
│   ├── emergency-rollback.sh # Headless TTY recovery script
│   ├── generate-plasma-layout.py
│   └── verify-stage5.sh      # Syntax, safety audit, dry-run & benchmark suite
└── tests/                    # unittest suite
```

---

## License & Attribution

- **Code & Configuration:** Licensed under the [GNU General Public License v3.0](./LICENSE).
- **ULTRAKILL Inspiration:** SmileOS is an unofficial fan customization project inspired by **ULTRAKILL** (created by Arsi "Hakita" Patala and published by New Blood Interactive). It is not affiliated with, endorsed by, or officially connected to them.
- **Typography:** Includes **VCR OSD Mono** (`VCR_OSD_MONO_1.001.ttf`) by Riciery Leal.
