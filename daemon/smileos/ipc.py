"""Local Unix domain socket IPC server/client (mode 0600)."""

from __future__ import annotations

import json
import os
import socket
import threading
from typing import Any, Callable

from .config import SmilePaths, ensure_dir, get_paths


class IPCServer:
    """Line-delimited JSON IPC server bound to a per-user Unix socket."""

    def __init__(
        self,
        socket_path: str,
        handler: Callable[[dict[str, Any]], dict[str, Any]],
    ) -> None:
        self.socket_path = socket_path
        self.handler = handler
        self._sock: socket.socket | None = None
        self._stop = threading.Event()
        self._thread: threading.Thread | None = None

    def start(self) -> None:
        parent = os.path.dirname(self.socket_path) or "."
        ensure_dir(parent, mode=0o700)
        if os.path.exists(self.socket_path):
            try:
                os.unlink(self.socket_path)
            except OSError:
                pass
        sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        sock.bind(self.socket_path)
        os.chmod(self.socket_path, 0o600)
        sock.listen(8)
        sock.settimeout(0.5)
        self._sock = sock
        self._thread = threading.Thread(target=self._serve, daemon=True)
        self._thread.start()

    def _serve(self) -> None:
        assert self._sock is not None
        while not self._stop.is_set():
            try:
                conn, _ = self._sock.accept()
            except socket.timeout:
                continue
            except OSError:
                break
            threading.Thread(target=self._handle_conn, args=(conn,), daemon=True).start()

    def _handle_conn(self, conn: socket.socket) -> None:
        try:
            conn.settimeout(2.0)
            buf = b""
            while b"\n" not in buf and len(buf) < 65536:
                chunk = conn.recv(4096)
                if not chunk:
                    break
                buf += chunk
            line = buf.split(b"\n", 1)[0].decode("utf-8", "replace").strip()
            if not line:
                resp = {"ok": False, "error": "Empty request"}
            else:
                req = json.loads(line)
                if not isinstance(req, dict):
                    resp = {"ok": False, "error": "Request must be a JSON object"}
                else:
                    resp = self.handler(req)
        except Exception as exc:
            resp = {"ok": False, "error": str(exc)}
        try:
            conn.sendall((json.dumps(resp, ensure_ascii=False) + "\n").encode("utf-8"))
        except OSError:
            pass
        finally:
            try:
                conn.close()
            except OSError:
                pass

    def stop(self) -> None:
        self._stop.set()
        if self._sock is not None:
            try:
                self._sock.close()
            except OSError:
                pass
            self._sock = None
        if self._thread is not None:
            self._thread.join(timeout=1.5)
        try:
            if os.path.exists(self.socket_path):
                os.unlink(self.socket_path)
        except OSError:
            pass


def send_ipc_command(
    payload: dict[str, Any],
    paths: SmilePaths | None = None,
    timeout: float = 3.0,
) -> dict[str, Any] | None:
    p = paths or get_paths()
    if not os.path.exists(p.ipc_socket):
        return None
    sock: socket.socket | None = None
    try:
        sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        sock.settimeout(timeout)
        sock.connect(p.ipc_socket)
        sock.sendall((json.dumps(payload, ensure_ascii=False) + "\n").encode("utf-8"))
        chunks: list[bytes] = []
        while True:
            chunk = sock.recv(4096)
            if not chunk:
                break
            chunks.append(chunk)
            if b"\n" in chunk:
                break
        raw = b"".join(chunks).split(b"\n", 1)[0].decode("utf-8", "replace").strip()
        return json.loads(raw) if raw else None
    except Exception:
        return None
    finally:
        if sock is not None:
            try:
                sock.close()
            except OSError:
                pass
