#!/usr/bin/env python3
"""SmileOS V1 native KDE masked password dialog helper for SUDO_ASKPASS."""

from __future__ import annotations

import os
import shutil
import subprocess
import sys


def main() -> int:
    prompt = " ".join(sys.argv[1:]).strip() or "Password for sudo:"
    env = os.environ.copy()
    if not env.get("XDG_RUNTIME_DIR"):
        try:
            env["XDG_RUNTIME_DIR"] = f"/run/user/{os.getuid()}"
        except AttributeError:
            pass

    candidates: list[list[str]] = []
    if shutil.which("kdialog"):
        candidates.append([
            shutil.which("kdialog") or "/usr/bin/kdialog",
            "--title",
            "SMILE OS // SUDO AUTH",
            "--password",
            prompt,
        ])
    if shutil.which("ksshaskpass"):
        candidates.append([
            shutil.which("ksshaskpass") or "/usr/bin/ksshaskpass",
            prompt,
        ])
    if shutil.which("zenity"):
        candidates.append([
            shutil.which("zenity") or "/usr/bin/zenity",
            "--password",
            "--title=SMILE OS // SUDO AUTH",
        ])

    for cmd in candidates:
        try:
            res = subprocess.run(
                cmd,
                env=env,
                stdin=subprocess.DEVNULL,
                capture_output=True,
                text=True,
                check=False,
            )
            if res.returncode == 0:
                pw = (res.stdout or "").rstrip("\r\n")
                sys.stdout.write(pw + "\n")
                sys.stdout.flush()
                return 0
            # User cancelled or dismissed the dialog — do not fall through to another popup.
            return 1
        except OSError:
            continue

    sys.stderr.write("No graphical askpass helper available (install kdialog or ksshaskpass).\n")
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
