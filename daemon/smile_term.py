#!/usr/bin/env python3
"""SmileOS V1 lightweight command runner for the collapsible V1 shell.

Supports:
- Persistent working directory (`cd`, `cd -`, `cd ~`)
- Detached GUI launches (`firefox`, `dolphin`, `open <app|url|path>`, trailing `&`)
  so launched apps never get killed by a command timeout
- Interactive TTY/curses routing to a detached SmileOS Konsole window
- Masked KDE askpass dialog (`SUDO_ASKPASS`) for `sudo` admin commands
"""

from __future__ import annotations

import base64
import json
import os
import re
import shlex
import shutil
import subprocess
import sys

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
if SCRIPT_DIR not in sys.path:
    sys.path.insert(0, SCRIPT_DIR)

from smileos.config import ensure_dir, get_paths  # noqa: E402

MAX_OUTPUT_BYTES = 6144
TIMEOUT_SEC = 30
SUDO_TIMEOUT_SEC = 120

_SHELL_OP_RE = re.compile(r"[|><;&]|&&|\|\|")
_CLI_INFO_FLAGS = frozenset({"-h", "--help", "-v", "-V", "--version"})
_CURATED_GUI_BINS = frozenset({
    "xdg-open", "kioclient", "gtk-launch",
    "firefox", "chromium", "google-chrome", "brave", "librewolf", "zen-browser",
    "dolphin", "nautilus", "thunar", "konsole", "kitty", "alacritty",
    "kate", "kwrite", "code", "codium", "cursor", "antigravity",
    "steam", "lutris", "heroic", "discord", "vesktop", "telegram-desktop",
    "vlc", "mpv", "obs", "gimp", "inkscape", "blender", "libreoffice",
    "spectacle", "okular", "gwenview", "kcalc", "ark", "elisa", "spotify",
    "plasma-systemmonitor", "systemsettings", "koala-clash",
})
_INTERACTIVE_TUI_BINS = frozenset({
    "vim", "nvim", "nano", "vi", "emacs", "htop", "btop", "top",
    "less", "more", "man", "tmux", "screen", "su", "ssh", "fzf", "ranger", "mc",
})
_SUDO_INTERACTIVE_SUBS = frozenset({
    "su", "bash", "sh", "zsh", "fish", "nano", "vim", "nvim", "vi",
    "htop", "btop", "top", "less", "man", "visudo",
})
_URL_PREFIXES = ("http://", "https://", "file://", "mailto:")
_APP_DIRS = (
    "/usr/share/applications",
    "/usr/local/share/applications",
    "/var/lib/flatpak/exports/share/applications",
    os.path.expanduser("~/.local/share/flatpak/exports/share/applications"),
    os.path.expanduser("~/.local/share/applications"),
)

_SUDO_WRAPPER_PREAMBLE = """sudo() {
  for _a in "$@"; do
    case "$_a" in
      -S|--stdin|-n|--non-interactive|-k|--kill|-K|--remove-timestamp|-h|--help|-V|--version)
        command sudo "$@"; return $? ;;
      --) break ;;
      -*) ;;
      *) break ;;
    esac
  done
  command sudo -A "$@"
}
"""


def _short_cwd(cwd: str) -> str:
    home = os.path.expanduser("~")
    if cwd == home:
        return "~"
    if cwd.startswith(home + os.sep):
        return "~" + cwd[len(home):]
    return cwd


def _load_path_file(path: str, fallback: str) -> str:
    try:
        val = open(path, "r", encoding="utf-8").read().strip()
        if val and os.path.isdir(val):
            return val
    except OSError:
        pass
    return fallback


def _save_path_file(path: str, value: str) -> None:
    try:
        ensure_dir(os.path.dirname(path), mode=0o700)
        with open(path, "w", encoding="utf-8") as fh:
            fh.write(value)
    except OSError:
        pass


def _cap_output(text: str) -> str:
    raw = text.encode("utf-8", errors="replace")
    if len(raw) <= MAX_OUTPUT_BYTES:
        return text
    truncated = raw[:MAX_OUTPUT_BYTES].decode("utf-8", errors="ignore")
    return truncated + "\n... [output truncated at 6144 bytes]"


def _discover_gui_binaries() -> set[str]:
    bins = set(_CURATED_GUI_BINS)
    for d in _APP_DIRS:
        if not os.path.isdir(d):
            continue
        try:
            entries = os.listdir(d)
        except OSError:
            continue
        for fn in entries:
            if not fn.endswith(".desktop"):
                continue
            fpath = os.path.join(d, fn)
            term = False
            exe = ""
            try:
                in_de = False
                with open(fpath, "r", encoding="utf-8", errors="replace") as fh:
                    for ln in fh:
                        ln = ln.strip()
                        if ln.startswith("["):
                            in_de = (ln == "[Desktop Entry]")
                            continue
                        if not in_de or "=" not in ln:
                            continue
                        k, v = ln.split("=", 1)
                        k = k.strip()
                        v = v.strip()
                        if k == "Terminal" and v.lower() == "true":
                            term = True
                        elif k == "Exec" and not exe:
                            exe = v
            except OSError:
                continue
            if not term and exe:
                try:
                    toks = shlex.split(exe)
                except ValueError:
                    continue
                for tok in toks:
                    if "=" in tok and not tok.startswith("/"):
                        continue
                    base = os.path.basename(tok)
                    if base in ("env", "flatpak", "sh", "bash"):
                        continue
                    bins.add(base)
                    break
    return bins


def _spawn_detached(argv: list[str], cwd: str) -> int:
    env = os.environ.copy()
    if not env.get("XDG_RUNTIME_DIR"):
        try:
            env["XDG_RUNTIME_DIR"] = f"/run/user/{os.getuid()}"
        except AttributeError:
            pass
    proc = subprocess.Popen(
        argv,
        cwd=cwd,
        env=env,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
        close_fds=True,
    )
    return int(proc.pid)


def _strip_leading_env_assignments(tokens: list[str]) -> list[str]:
    idx = 0
    while idx < len(tokens):
        tok = tokens[idx]
        if "=" in tok and not tok.startswith("=") and "/" not in tok.split("=", 1)[0]:
            idx += 1
            continue
        break
    return tokens[idx:]


def _classify_execution_mode(cmd: str, gui_bins: set[str] | None = None) -> str:
    """Classify command into: 'background', 'konsole', 'gui', or 'cli'."""
    stripped = cmd.strip()
    if not stripped:
        return "cli"

    # Explicit background operator: single trailing '&' (not '&&').
    if stripped.endswith("&") and not stripped.endswith("&&"):
        return "background"

    if _SHELL_OP_RE.search(stripped):
        return "cli"

    try:
        tokens = _strip_leading_env_assignments(shlex.split(stripped))
    except ValueError:
        return "cli"
    if not tokens:
        return "cli"

    prog = os.path.basename(tokens[0])
    rest = tokens[1:]

    if any(flag in _CLI_INFO_FLAGS for flag in rest):
        return "cli"

    if prog in _INTERACTIVE_TUI_BINS:
        return "konsole"

    if prog == "sudo":
        for tok in rest:
            if tok in ("-i", "--login", "-s", "--shell", "-e", "--edit"):
                return "konsole"
            if tok.startswith("-"):
                continue
            sub = os.path.basename(tok)
            if sub in _SUDO_INTERACTIVE_SUBS:
                return "konsole"
            break
        return "cli"

    if prog == "flatpak" and len(rest) >= 1 and rest[0] == "run":
        return "gui"

    if gui_bins is None:
        gui_bins = _discover_gui_binaries()
    if prog in gui_bins:
        return "gui"

    return "cli"


def _find_desktop_app(target: str) -> tuple[str, str] | None:
    """Return (desktop_id, full_path) matching app name or desktop stem case-insensitively."""
    needle = target.strip().lower()
    if not needle:
        return None
    try:
        from smileos.collectors import scan_desktop_apps
        items = scan_desktop_apps()
    except Exception:
        items = []

    exact: dict[str, str] | None = None
    partial: dict[str, str] | None = None
    for item in items:
        did = str(item.get("id") or "")
        stem = did[:-8].lower() if did.lower().endswith(".desktop") else did.lower()
        name = str(item.get("name") or "").lower()
        if needle == name or needle == stem:
            exact = item
            break
        if partial is None and (needle in name or needle in stem):
            partial = item
    chosen = exact or partial
    if not chosen:
        return None
    did = str(chosen["id"])
    for d in _APP_DIRS:
        candidate = os.path.join(d, did)
        if os.path.isfile(candidate):
            return did, candidate
    return did, ""


def _handle_open_builtin(arg_str: str, cwd: str) -> dict[str, object]:
    raw_arg = arg_str.strip()
    if not raw_arg:
        return {
            "ok": False,
            "cwd": cwd,
            "short_cwd": _short_cwd(cwd),
            "stdout": "",
            "stderr": "Usage: open <app|file|dir|url>",
            "exit_code": 1,
            "cleared": False,
            "launched": False,
        }
    try:
        tokens = shlex.split(raw_arg)
    except ValueError:
        tokens = [raw_arg]
    first = tokens[0]
    rest = tokens[1:]

    try:
        if first.startswith(_URL_PREFIXES):
            pid = _spawn_detached(["xdg-open", first], cwd)
            return {
                "ok": True,
                "cwd": cwd,
                "short_cwd": _short_cwd(cwd),
                "stdout": f"[LAUNCHED] {first} (PID {pid})",
                "stderr": "",
                "exit_code": 0,
                "cleared": False,
                "launched": True,
            }

        expanded = os.path.expanduser(os.path.expandvars(first))
        path_candidate = expanded if os.path.isabs(expanded) else os.path.join(cwd, expanded)
        if os.path.exists(path_candidate):
            norm = os.path.normpath(path_candidate)
            pid = _spawn_detached(["xdg-open", norm], cwd)
            return {
                "ok": True,
                "cwd": cwd,
                "short_cwd": _short_cwd(cwd),
                "stdout": f"[LAUNCHED] {_short_cwd(norm)} (PID {pid})",
                "stderr": "",
                "exit_code": 0,
                "cleared": False,
                "launched": True,
            }

        bin_path = shutil.which(first) or shutil.which(first.lower())
        if bin_path:
            pid = _spawn_detached([bin_path, *rest], cwd)
            return {
                "ok": True,
                "cwd": cwd,
                "short_cwd": _short_cwd(cwd),
                "stdout": f"[LAUNCHED] {os.path.basename(bin_path)} (PID {pid})",
                "stderr": "",
                "exit_code": 0,
                "cleared": False,
                "launched": True,
            }

        desk = _find_desktop_app(raw_arg)
        if desk is not None:
            desk_id, desk_path = desk
            if shutil.which("gtk-launch"):
                pid = _spawn_detached(["gtk-launch", desk_id], cwd)
            elif desk_path and shutil.which("kioclient"):
                pid = _spawn_detached(["kioclient", "exec", desk_path], cwd)
            else:
                raise RuntimeError("No launcher available (gtk-launch / kioclient)")
            return {
                "ok": True,
                "cwd": cwd,
                "short_cwd": _short_cwd(cwd),
                "stdout": f"[LAUNCHED] {desk_id} (PID {pid})",
                "stderr": "",
                "exit_code": 0,
                "cleared": False,
                "launched": True,
            }

        return {
            "ok": False,
            "cwd": cwd,
            "short_cwd": _short_cwd(cwd),
            "stdout": "",
            "stderr": f"open: '{raw_arg}': app, file, or URL not found",
            "exit_code": 1,
            "cleared": False,
            "launched": False,
        }
    except Exception as exc:
        return {
            "ok": False,
            "cwd": cwd,
            "short_cwd": _short_cwd(cwd),
            "stdout": "",
            "stderr": f"open failed: {exc}",
            "exit_code": 1,
            "cleared": False,
            "launched": False,
        }


def _build_exec_env() -> dict[str, str]:
    env = os.environ.copy()
    if not env.get("XDG_RUNTIME_DIR"):
        try:
            env["XDG_RUNTIME_DIR"] = f"/run/user/{os.getuid()}"
        except AttributeError:
            pass
    askpass = os.path.join(SCRIPT_DIR, "smile_askpass.py")
    if os.path.isfile(askpass) and os.access(askpass, os.X_OK):
        env["SUDO_ASKPASS"] = askpass
    elif shutil.which("ksshaskpass"):
        env["SUDO_ASKPASS"] = shutil.which("ksshaskpass") or "/usr/bin/ksshaskpass"
    return env


def run_shell_command(cmd_text: str) -> dict[str, object]:
    paths = get_paths()
    ensure_dir(paths.runtime_dir, mode=0o700)
    cwd_file = os.path.join(paths.runtime_dir, "term_cwd.txt")
    prev_file = os.path.join(paths.runtime_dir, "term_prev_cwd.txt")
    home = os.path.expanduser("~")
    cwd = _load_path_file(cwd_file, home)
    prev_cwd = _load_path_file(prev_file, cwd)

    cmd = cmd_text.strip()
    if not cmd:
        return {
            "ok": True,
            "cwd": cwd,
            "short_cwd": _short_cwd(cwd),
            "stdout": "",
            "stderr": "",
            "exit_code": 0,
            "cleared": False,
            "launched": False,
        }

    if cmd == "clear":
        return {
            "ok": True,
            "cwd": cwd,
            "short_cwd": _short_cwd(cwd),
            "stdout": "",
            "stderr": "",
            "exit_code": 0,
            "cleared": True,
            "launched": False,
        }

    if cmd == "open" or cmd.startswith("open "):
        arg_str = cmd[4:].strip() if cmd.startswith("open ") else ""
        return _handle_open_builtin(arg_str, cwd)

    if cmd == "cd" or cmd.startswith("cd "):
        arg = cmd[2:].strip() if cmd.startswith("cd ") else ""
        if len(arg) >= 2 and arg[0] == arg[-1] and arg[0] in ("'", '"'):
            arg = arg[1:-1]
        if not arg or arg == "~":
            target = home
        elif arg == "-":
            target = prev_cwd
        else:
            expanded = os.path.expanduser(os.path.expandvars(arg))
            target = expanded if os.path.isabs(expanded) else os.path.join(cwd, expanded)
        norm = os.path.normpath(target)
        if not os.path.isdir(norm):
            return {
                "ok": False,
                "cwd": cwd,
                "short_cwd": _short_cwd(cwd),
                "stdout": "",
                "stderr": f"cd: {arg}: No such file or directory",
                "exit_code": 1,
                "cleared": False,
                "launched": False,
            }
        _save_path_file(prev_file, cwd)
        _save_path_file(cwd_file, norm)
        return {
            "ok": True,
            "cwd": norm,
            "short_cwd": _short_cwd(norm),
            "stdout": "",
            "stderr": "",
            "exit_code": 0,
            "cleared": False,
            "launched": False,
        }

    mode = _classify_execution_mode(cmd)
    if mode in ("background", "gui"):
        bg_cmd = cmd[:-1].strip() if mode == "background" else cmd
        try:
            label = shlex.split(bg_cmd)[0]
        except Exception:
            label = bg_cmd[:32]
        try:
            pid = _spawn_detached(["/bin/bash", "-c", bg_cmd], cwd)
            return {
                "ok": True,
                "cwd": cwd,
                "short_cwd": _short_cwd(cwd),
                "stdout": f"[LAUNCHED] {label} (PID {pid})",
                "stderr": "",
                "exit_code": 0,
                "cleared": False,
                "launched": True,
            }
        except Exception as exc:
            return {
                "ok": False,
                "cwd": cwd,
                "short_cwd": _short_cwd(cwd),
                "stdout": "",
                "stderr": str(exc),
                "exit_code": 1,
                "cleared": False,
                "launched": False,
            }

    if mode == "konsole":
        konsole_bin = shutil.which("konsole")
        if konsole_bin:
            try:
                pid = _spawn_detached(
                    [konsole_bin, "--profile", "SmileOS", "--workdir", cwd, "-e", "/bin/bash", "-c", cmd],
                    cwd,
                )
                return {
                    "ok": True,
                    "cwd": cwd,
                    "short_cwd": _short_cwd(cwd),
                    "stdout": f"[KONSOLE] Opened interactive session (PID {pid})",
                    "stderr": "",
                    "exit_code": 0,
                    "cleared": False,
                    "launched": True,
                }
            except Exception as exc:
                return {
                    "ok": False,
                    "cwd": cwd,
                    "short_cwd": _short_cwd(cwd),
                    "stdout": "",
                    "stderr": f"konsole failed: {exc}",
                    "exit_code": 1,
                    "cleared": False,
                    "launched": False,
                }

    has_sudo = bool(re.search(r"\bsudo\b", cmd))
    timeout = SUDO_TIMEOUT_SEC if has_sudo else TIMEOUT_SEC
    wrapped_cmd = _SUDO_WRAPPER_PREAMBLE + cmd if has_sudo else cmd
    env = _build_exec_env()

    try:
        res = subprocess.run(
            ["/bin/bash", "-c", wrapped_cmd],
            cwd=cwd,
            env=env,
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
            timeout=timeout,
            check=False,
        )
        return {
            "ok": res.returncode == 0,
            "cwd": cwd,
            "short_cwd": _short_cwd(cwd),
            "stdout": _cap_output(res.stdout or ""),
            "stderr": _cap_output(res.stderr or ""),
            "exit_code": int(res.returncode),
            "cleared": False,
            "launched": False,
        }
    except subprocess.TimeoutExpired:
        return {
            "ok": False,
            "cwd": cwd,
            "short_cwd": _short_cwd(cwd),
            "stdout": "",
            "stderr": f"Command timed out after {timeout}s (append '&' or use 'open <app>' for GUI/background apps)",
            "exit_code": 124,
            "cleared": False,
            "launched": False,
        }
    except Exception as exc:
        return {
            "ok": False,
            "cwd": cwd,
            "short_cwd": _short_cwd(cwd),
            "stdout": "",
            "stderr": str(exc),
            "exit_code": 1,
            "cleared": False,
            "launched": False,
        }


def main(argv: list[str] | None = None) -> int:
    args = list(argv if argv is not None else sys.argv[1:])
    if not args:
        paths = get_paths()
        cwd = _load_path_file(os.path.join(paths.runtime_dir, "term_cwd.txt"), os.path.expanduser("~"))
        print(json.dumps({
            "ok": True,
            "cwd": cwd,
            "short_cwd": _short_cwd(cwd),
            "stdout": "",
            "stderr": "",
            "exit_code": 0,
            "cleared": False,
            "launched": False,
        }, ensure_ascii=False))
        return 0

    raw_b64 = args[0]
    try:
        cmd_text = base64.b64decode(raw_b64.encode("ascii"), validate=True).decode("utf-8", errors="replace")
    except Exception:
        print(json.dumps({
            "ok": False,
            "cwd": "",
            "short_cwd": "~",
            "stdout": "",
            "stderr": "Invalid base64 command payload",
            "exit_code": 2,
            "cleared": False,
            "launched": False,
        }, ensure_ascii=False))
        return 2

    out = run_shell_command(cmd_text)
    print(json.dumps(out, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
