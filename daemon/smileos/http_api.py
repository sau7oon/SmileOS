"""Read-only loopback HTTP API for zero-fork QML telemetry polling."""

from __future__ import annotations

import json
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from typing import Any, Callable
from urllib.parse import parse_qs, urlparse

from .config import BRAND, VERSION

DEFAULT_HTTP_HOST = "127.0.0.1"
DEFAULT_HTTP_PORT = 17421


class ReadOnlyHTTPServer:
    """Serves GET /health, /telemetry, /apps, /rules strictly on loopback."""

    def __init__(
        self,
        *,
        host: str = DEFAULT_HTTP_HOST,
        port: int = DEFAULT_HTTP_PORT,
        get_snapshot: Callable[[], dict[str, Any]],
        get_apps: Callable[[], list[dict[str, str]]],
        get_rules: Callable[[], dict[str, Any]],
        get_kernel_log: Callable[[], list[str]] | None = None,
        get_unit_log: Callable[[str, str], list[str]] | None = None,
    ) -> None:
        self.host = host
        self.requested_port = int(port)
        self.port: int = self.requested_port
        self._get_snapshot = get_snapshot
        self._get_apps = get_apps
        self._get_rules = get_rules
        self._get_kernel_log = get_kernel_log
        self._get_unit_log = get_unit_log
        self._server: ThreadingHTTPServer | None = None
        self._thread: threading.Thread | None = None

    def _make_handler(self) -> type[BaseHTTPRequestHandler]:
        get_snapshot = self._get_snapshot
        get_apps = self._get_apps
        get_rules = self._get_rules
        get_kernel_log = self._get_kernel_log
        get_unit_log = self._get_unit_log

        class Handler(BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def log_message(self, format: str, *args: object) -> None:  # noqa: A002
                return  # Silent in daemon mode

            def _send_json(self, code: int, payload: Any) -> None:
                body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
                self.send_response(code)
                self.send_header("Content-Type", "application/json; charset=utf-8")
                self.send_header("Cache-Control", "no-store")
                self.send_header("Content-Length", str(len(body)))
                self.send_header("Connection", "close")
                self.end_headers()
                try:
                    self.wfile.write(body)
                except (BrokenPipeError, ConnectionResetError):
                    return

            def do_GET(self) -> None:  # noqa: N802
                parsed = urlparse(self.path)
                path = parsed.path
                if path == "/health":
                    self._send_json(200, {"ok": True, "brand": BRAND, "version": VERSION})
                    return
                if path == "/telemetry":
                    self._send_json(200, get_snapshot())
                    return
                if path == "/apps":
                    self._send_json(200, {"ok": True, "items": get_apps()})
                    return
                if path == "/rules":
                    self._send_json(200, get_rules())
                    return
                if path == "/logs/kernel":
                    lines = get_kernel_log() if get_kernel_log is not None else []
                    self._send_json(200, {"ok": True, "title": "KERNEL LOG // BOOT WARNING+", "lines": lines})
                    return
                if path == "/logs/unit":
                    qs = parse_qs(parsed.query)
                    scope = (qs.get("scope") or [""])[0].strip().lower()
                    unit = (qs.get("unit") or [""])[0].strip()
                    if scope not in ("system", "user") or not unit:
                        self._send_json(400, {"ok": False, "error": "Invalid scope or unit"})
                        return
                    lines = get_unit_log(scope, unit) if get_unit_log is not None else []
                    self._send_json(200, {"ok": True, "title": f"UNIT LOG // {unit}", "lines": lines})
                    return
                self._send_json(404, {"ok": False, "error": "Not found"})

            def _method_not_allowed(self) -> None:
                self._send_json(405, {"ok": False, "error": "Read-only API: GET only"})

            def do_POST(self) -> None:  # noqa: N802
                self._method_not_allowed()

            def do_PUT(self) -> None:  # noqa: N802
                self._method_not_allowed()

            def do_PATCH(self) -> None:  # noqa: N802
                self._method_not_allowed()

            def do_DELETE(self) -> None:  # noqa: N802
                self._method_not_allowed()

        return Handler

    def start(self) -> None:
        class _ReusableServer(ThreadingHTTPServer):
            allow_reuse_address = True
            daemon_threads = True

        srv = _ReusableServer((self.host, self.requested_port), self._make_handler())
        self.port = int(srv.server_address[1])
        self._server = srv
        self._thread = threading.Thread(target=srv.serve_forever, daemon=True)
        self._thread.start()

    def stop(self) -> None:
        if self._server is not None:
            try:
                self._server.shutdown()
                self._server.server_close()
            except Exception:
                pass
            self._server = None
        if self._thread is not None:
            self._thread.join(timeout=1.5)
            self._thread = None
