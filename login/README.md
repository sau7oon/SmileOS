# SmileOS — Lock Screen, Boot Splash, and Login Greeter

All user-space components in `login/` install into your home directory **without `sudo`**, without modifying system directories (`/etc`, `/usr`), and without touching VPN or network settings.

## User-Space Components (No `sudo`)

Installed automatically by `scripts/install.sh`:

1. **Lock Screen (`kscreenlocker`) — [`com.smileos.loginwallpaper`](./com.smileos.loginwallpaper)**
   - Pure black `#000000` canvas, single-scale engineering grid, corner crosshairs, dashed Vitruvian circle, and vertical `#E60019` stripe behind the canonical ULTRAKILL V1 T-pose schematic (`v1_ultrakill_schematic.png`).
   - Leaves the center frame clear for **native KDE login controls** (avatar, username, password field, unlock button).
   - Suppresses KDE's default `WallpaperFader` background blur (`DisableBlur=true` by default, configurable as **Sharp Background** in wallpaper settings) while keeping password UI animations and PAM intact.
   - Disables duplicate clock display via [`configs/kscreenlockerrc`](./configs/kscreenlockerrc).
   - Target paths: `~/.local/share/plasma/wallpapers/com.smileos.loginwallpaper` and `~/.config/kscreenlockerrc`.

2. **Boot Splash (`KSplash`) — [`org.smileos.desktop`](../themes/look-and-feel/org.smileos.desktop)**
   - VSync-driven `FrameAnimation` typewriter sequence (~1.62 s total, tuned to finish cleanly before KDE closes `ksplashqml`):
     - `SMILE OS`
     - `MACHINE INTERFACE // V1`
     - `CORE SYSTEMS ........ ONLINE`
     - `OPTICAL MODULE ...... ONLINE`
     - `MEMORY .............. ONLINE`
     - `POWER SUPPLY ........ ONLINE`
     - `ALL SYSTEMS OPERATIONAL.`
     - `YOU ARE ALIVE.`
     - `NOW SMILE.`
   - Paired with a user-space KWin 6 scripted effect ([`themes/kwin-effects/login`](../themes/kwin-effects/login)) that holds and fades out the final `NOW SMILE.` frame smoothly.
   - Config template: [`configs/ksplashrc`](./configs/ksplashrc).
   - Target paths: `~/.local/share/plasma/look-and-feel/org.smileos.desktop`, `~/.local/share/kwin/effects/login`, and `~/.config/ksplashrc`.

Preview the boot splash in a window without rebooting:

```bash
ksplashqml --window --test org.smileos.desktop
```

## Optional System Login Screen (`plasmalogin`, Requires `sudo`)

Fedora uses `plasma-login-manager` (`plasmalogin`), which runs before the user session starts and reads only system-wide directories (`/etc/plasmalogin.conf.d/` and `/usr/share/plasma/wallpapers/`). It is **not** modified automatically by `scripts/install.sh`.

> **Note:** If you previously had `/etc/plasmalogin.conf.d/99-tomcat-os.conf`, it sorts alphabetically **after** `99-smileos-plasmalogin.conf` (`t > s`) and would override it. The helper script backs it up to `/var/backups/smileos-plasmalogin/` before removing it.

Use the reversible helper [`apply-system-login.sh`](./apply-system-login.sh) (it never restarts `plasmalogin.service`, so your active session stays safe):

```bash
# Install (takes effect on next logout or reboot)
sudo ./login/apply-system-login.sh install

# Full rollback (removes SmileOS greeter config/wallpaper and restores backup if present)
sudo ./login/apply-system-login.sh rollback
```

Early-boot kernel splash (**Plymouth**) requires `sudo` and rebuilding `initramfs` (`dracut`), so it is intentionally left outside SmileOS.
