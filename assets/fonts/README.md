# SmileOS Font: VCR OSD Mono

The primary UI typeface for SmileOS (inspired by ULTRAKILL's interface) is **VCR OSD Mono** (`VCR_OSD_MONO_1.001.ttf`, by Riciery Leal, `75864` bytes, `spacing=100`).

All QML, CSS, and Konsole configs define a safe fallback stack for Cyrillic and extended Unicode glyphs:

```css
font-family: "VCR OSD Mono", "Hack", "Liberation Mono", monospace;
```

## Installation and Rollback (user-space, no `sudo`)

`VCR_OSD_MONO_1.001.ttf` is bundled in this repository and automatically installed into `~/.local/share/fonts/SmileOS/` by `scripts/install.sh` (and removed by `scripts/rollback.sh` and `scripts/emergency-rollback.sh`).

Manual installation from the repository root:

```bash
mkdir -p ~/.local/share/fonts/SmileOS
cp ./assets/fonts/VCR_OSD_MONO_1.001.ttf ~/.local/share/fonts/SmileOS/
fc-cache -fv ~/.local/share/fonts
```

Verification:

```bash
fc-match "VCR OSD Mono"
fc-match "VCR OSD Mono:lang=ru"
```

Rollback:

```bash
rm -rf ~/.local/share/fonts/SmileOS
fc-cache -fv ~/.local/share/fonts
```

> Note: Original `VCR OSD Mono` covers Latin glyphs, digits, and basic symbols; Cyrillic automatically falls back to `Noto Sans Mono` / `Hack`. Standard GTK applications keep `Noto Sans, 10` for readability.
