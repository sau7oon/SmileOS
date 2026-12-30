"""Event-driven Wayland ext_idle_notifier_v1 watcher for SmileOS (0% CPU while waiting)."""

from __future__ import annotations

import fcntl
import os
import signal
import socket
import struct
import sys
import time

from .config import atomic_write_json, ensure_dir, get_paths

RUNNING = True


def _handle_sig(*_: object) -> None:
    global RUNNING
    RUNNING = False


def _pack_str(s: str) -> bytes:
    b = s.encode("utf-8") + b"\x00"
    pad = (4 - (len(b) % 4)) % 4
    return struct.pack("<I", len(b)) + b + (b"\x00" * pad)


def _send_msg(sock: socket.socket, obj_id: int, opcode: int, payload: bytes = b"") -> None:
    size = 8 + len(payload)
    sock.sendall(struct.pack("<II", obj_id, (size << 16) | opcode) + payload)


def _write_idle_state(path: str, is_idle: bool) -> None:
    atomic_write_json(
        path,
        {"idle": bool(is_idle), "since": round(time.time(), 2) if is_idle else 0.0},
        mode=0o600,
    )


def main() -> int:
    signal.signal(signal.SIGTERM, _handle_sig)
    signal.signal(signal.SIGINT, _handle_sig)

    paths = get_paths()
    ensure_dir(paths.runtime_dir, mode=0o700)
    timeout_ms = int(sys.argv[1]) if len(sys.argv) >= 2 else 300_000

    with open(paths.idle_lock_file, "w", encoding="utf-8") as lock_fd:
        try:
            fcntl.flock(lock_fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return 0

        _write_idle_state(paths.idle_state_file, False)

        sock_path = os.path.join(
            os.environ.get("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}"),
            os.environ.get("WAYLAND_DISPLAY", "wayland-0"),
        )
        # Wait briefly on cold boot for Wayland compositor socket to appear.
        wait_deadline = time.time() + 15.0
        while RUNNING and not os.path.exists(sock_path) and time.time() < wait_deadline:
            time.sleep(1.0)
        if not RUNNING or not os.path.exists(sock_path):
            return 0

        sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        try:
            try:
                sock.connect(sock_path)
            except OSError:
                return 0
            _send_msg(sock, 1, 1, struct.pack("<I", 2))
            _send_msg(sock, 1, 0, struct.pack("<I", 3))

            seat_name: int | None = None
            seat_ver = 1
            idle_name: int | None = None
            idle_ver = 1
            buf = b""
            sync_done = False

            while not sync_done and RUNNING:
                try:
                    data = sock.recv(4096)
                except OSError:
                    return 0
                if not data:
                    break
                buf += data
                while len(buf) >= 8:
                    obj_id, size_op = struct.unpack("<II", buf[:8])
                    size, op = size_op >> 16, size_op & 0xFFFF
                    if len(buf) < size:
                        break
                    payload = buf[8:size]
                    buf = buf[size:]
                    if obj_id == 2 and op == 0:
                        name, slen = struct.unpack("<II", payload[:8])
                        iface = payload[8 : 8 + slen - 1].decode("utf-8", "replace")
                        ver = struct.unpack("<I", payload[-4:])[0]
                        if iface == "wl_seat":
                            seat_name, seat_ver = name, min(ver, 5)
                        elif iface == "ext_idle_notifier_v1":
                            idle_name, idle_ver = name, min(ver, 1)
                    elif obj_id == 3 and op == 0:
                        sync_done = True

            if seat_name is None or idle_name is None:
                return 0

            _send_msg(
                sock,
                2,
                0,
                struct.pack("<I", seat_name) + _pack_str("wl_seat") + struct.pack("<II", seat_ver, 4),
            )
            _send_msg(
                sock,
                2,
                0,
                struct.pack("<I", idle_name)
                + _pack_str("ext_idle_notifier_v1")
                + struct.pack("<II", idle_ver, 5),
            )
            _send_msg(sock, 5, 1, struct.pack("<III", 6, timeout_ms, 4))

            sock.settimeout(2.0)
            while RUNNING:
                try:
                    data = sock.recv(4096)
                    if not data:
                        break
                    buf += data
                    while len(buf) >= 8:
                        obj_id, size_op = struct.unpack("<II", buf[:8])
                        size, op = size_op >> 16, size_op & 0xFFFF
                        if len(buf) < size:
                            break
                        buf = buf[size:]
                        if obj_id == 6:
                            if op == 0:
                                _write_idle_state(paths.idle_state_file, True)
                            elif op == 1:
                                _write_idle_state(paths.idle_state_file, False)
                except socket.timeout:
                    continue
                except OSError:
                    break
        except OSError:
            return 0
        finally:
            _write_idle_state(paths.idle_state_file, False)
            sock.close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
