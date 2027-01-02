import base64
import http.client
import json
import os
import stat
import subprocess
import sys
import tempfile
import unittest

from smile_daemon import SmileDaemon
import smile_term
from smileos.actions import execute_damage_action
from smileos.collectors import classify_v1_module, format_v1_log_entry
from smileos.config import SmilePaths, cleanup_stale_tmp_files
from smileos.http_api import ReadOnlyHTTPServer
from smileos.ipc import IPCServer, send_ipc_command


class TestDaemonIntegration(unittest.TestCase):
    def test_daemon_step_writes_valid_telemetry_schema(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            paths = SmilePaths(
                config_dir=os.path.join(tmp, "cfg"),
                data_dir=os.path.join(tmp, "data"),
                runtime_dir=os.path.join(tmp, "run"),
            )
            daemon = SmileDaemon(paths=paths)
            snap = daemon.step(force=True, apply_auto=False)

            for key in ("meta", "system", "history", "net", "vpn", "fuel", "power", "integrity", "damage_report", "clock"):
                self.assertIn(key, snap)

            self.assertTrue(os.path.isfile(paths.telemetry_file))
            with open(paths.telemetry_file, "r", encoding="utf-8") as fh:
                disk_snap = json.load(fh)
            self.assertEqual(disk_snap["meta"]["brand"], "SmileOS")
            self.assertEqual(disk_snap["meta"]["codename"], "V1")
            self.assertEqual(len(disk_snap["damage_report"]["categories"]), 8)
            self.assertEqual(len(disk_snap["damage_report"]["zones"]), 8)

    def test_ipc_permissions_and_roundtrip(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            paths = SmilePaths(
                config_dir=os.path.join(tmp, "cfg"),
                data_dir=os.path.join(tmp, "data"),
                runtime_dir=os.path.join(tmp, "run"),
            )
            daemon = SmileDaemon(paths=paths)
            daemon.step(force=True, apply_auto=False)
            server = IPCServer(paths.ipc_socket, daemon.handle_ipc)
            server.start()
            try:
                mode = stat.S_IMODE(os.stat(paths.ipc_socket).st_mode)
                self.assertEqual(mode, 0o600)
                ping = send_ipc_command({"cmd": "ping"}, paths=paths)
                self.assertIsNotNone(ping)
                assert ping is not None
                self.assertTrue(ping["ok"])
                self.assertEqual(ping["brand"], "SmileOS")

                rules = send_ipc_command({"cmd": "rules_list"}, paths=paths)
                assert rules is not None
                self.assertTrue(rules["ok"])
                self.assertGreaterEqual(len(rules["rules"]), 3)
            finally:
                server.stop()

    def test_action_rejects_invalid_unit_names(self) -> None:
        bad = execute_damage_action("restart_user_unit:foo;rm -rf /")
        self.assertFalse(bad["ok"])
        bad_log = execute_damage_action("open_unit_log:system:../etc/passwd")
        self.assertFalse(bad_log["ok"])

    def test_readonly_http_api_get_and_405_on_post(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            paths = SmilePaths(
                config_dir=os.path.join(tmp, "cfg"),
                data_dir=os.path.join(tmp, "data"),
                runtime_dir=os.path.join(tmp, "run"),
            )
            daemon = SmileDaemon(paths=paths)
            daemon.step(force=True, apply_auto=False)
            srv = ReadOnlyHTTPServer(
                port=0,
                get_snapshot=daemon._get_snapshot_copy,
                get_apps=daemon._get_apps_list,
                get_rules=daemon._get_rules_payload,
                get_kernel_log=lambda: ["kernel: test warning"],
            )
            srv.start()
            try:
                conn = http.client.HTTPConnection("127.0.0.1", srv.port, timeout=2)
                conn.request("GET", "/health")
                resp = conn.getresponse()
                self.assertEqual(resp.status, 200)
                health = json.loads(resp.read().decode("utf-8"))
                self.assertTrue(health["ok"])
                self.assertEqual(health["brand"], "SmileOS")
                conn.close()

                conn = http.client.HTTPConnection("127.0.0.1", srv.port, timeout=2)
                conn.request("GET", "/telemetry")
                resp = conn.getresponse()
                self.assertEqual(resp.status, 200)
                self.assertEqual(resp.getheader("Cache-Control"), "no-store")
                snap = json.loads(resp.read().decode("utf-8"))
                self.assertIn("integrity", snap)
                self.assertIn("damage_report", snap)
                conn.close()

                conn = http.client.HTTPConnection("127.0.0.1", srv.port, timeout=2)
                conn.request("GET", "/rules")
                resp = conn.getresponse()
                self.assertEqual(resp.status, 200)
                rules = json.loads(resp.read().decode("utf-8"))
                self.assertTrue(rules["ok"])
                self.assertGreaterEqual(len(rules["rules"]), 3)
                conn.close()

                conn = http.client.HTTPConnection("127.0.0.1", srv.port, timeout=2)
                conn.request("GET", "/logs/kernel")
                resp = conn.getresponse()
                self.assertEqual(resp.status, 200)
                klog = json.loads(resp.read().decode("utf-8"))
                self.assertTrue(klog["ok"])
                self.assertEqual(klog["lines"], ["kernel: test warning"])
                conn.close()

                conn = http.client.HTTPConnection("127.0.0.1", srv.port, timeout=2)
                conn.request("POST", "/logs/kernel", body=b"{}")
                resp = conn.getresponse()
                self.assertEqual(resp.status, 405)
                resp.read()
                conn.close()

                conn = http.client.HTTPConnection("127.0.0.1", srv.port, timeout=2)
                conn.request("POST", "/telemetry", body=b"{}")
                resp = conn.getresponse()
                self.assertEqual(resp.status, 405)
                resp.read()
                conn.close()
            finally:
                srv.stop()

    def test_cleanup_stale_tmp_files(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            stale = os.path.join(tmp, ".tmp-stale123.json")
            keep = os.path.join(tmp, "state.json")
            with open(stale, "w", encoding="utf-8") as fh:
                fh.write("{}")
            with open(keep, "w", encoding="utf-8") as fh:
                fh.write('{"ok": true}')

            removed = cleanup_stale_tmp_files(tmp)
            self.assertEqual(removed, 1)
            self.assertFalse(os.path.exists(stale))
            self.assertTrue(os.path.exists(keep))

    def test_vpn_cold_boot_late_connect_latches_true(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            paths = SmilePaths(
                config_dir=os.path.join(tmp, "cfg"),
                data_dir=os.path.join(tmp, "data"),
                runtime_dir=os.path.join(tmp, "run"),
            )
            daemon = SmileDaemon(paths=paths)
            self.assertIsNone(daemon.state["vpn_desired_state"])

            # Cold boot before Koala Clash starts -> remains None (not locked False)
            daemon._sync_vpn_initial_intent({"state": "disconnected", "tun_enable": False})
            self.assertIsNone(daemon.state["vpn_desired_state"])

            # Koala Clash starts a few seconds later -> automatically arms monitoring
            daemon._sync_vpn_initial_intent({"state": "connected", "tun_enable": True})
            self.assertTrue(daemon.state["vpn_desired_state"])

    def test_smile_term_cd_exec_truncation_and_base64(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            env = dict(os.environ)
            env["SMILEOS_RUNTIME_DIR"] = os.path.join(tmp, "run")
            target_dir = os.path.join(tmp, "sub")
            os.makedirs(target_dir, exist_ok=True)
            term_bin = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "daemon", "smile_term.py"))

            def call_b64(cmd_str: str) -> dict:
                payload = base64.b64encode(cmd_str.encode("utf-8")).decode("ascii")
                res = subprocess.run([sys.executable, term_bin, payload], env=env, capture_output=True, text=True, check=True)
                return json.loads(res.stdout)

            r_cd = call_b64(f"cd '{target_dir}'")
            self.assertTrue(r_cd["ok"])
            self.assertEqual(r_cd["cwd"], target_dir)

            r_pwd = call_b64("pwd")
            self.assertTrue(r_pwd["ok"])
            self.assertEqual(r_pwd["stdout"].strip(), target_dir)

            r_big = call_b64("python3 -c 'print(\"A\" * 9000)'")
            self.assertTrue(r_big["ok"])
            self.assertIn("output truncated", r_big["stdout"])
            self.assertLess(len(r_big["stdout"].encode("utf-8")), smile_term.MAX_OUTPUT_BYTES + 200)

            r_cyr = call_b64("echo привет")
            self.assertTrue(r_cyr["ok"])
            self.assertEqual(r_cyr["stdout"].strip(), "привет")

            r_clr = call_b64("clear")
            self.assertTrue(r_clr["cleared"])

    def test_smile_term_detached_launch_and_sudo_wrapper(self) -> None:
        import signal
        import time

        askpass_bin = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "daemon", "smile_askpass.py"))
        self.assertTrue(os.path.isfile(askpass_bin))
        self.assertTrue(os.access(askpass_bin, os.X_OK))

        gui_bins = smile_term._discover_gui_binaries()
        self.assertEqual(smile_term._classify_execution_mode("firefox", gui_bins), "gui")
        self.assertEqual(smile_term._classify_execution_mode("firefox --version", gui_bins), "cli")
        self.assertEqual(smile_term._classify_execution_mode("sleep 5 &", gui_bins), "background")
        self.assertEqual(smile_term._classify_execution_mode("sudo reboot", gui_bins), "cli")
        self.assertEqual(smile_term._classify_execution_mode("sudo -i", gui_bins), "konsole")
        self.assertEqual(smile_term._classify_execution_mode("nano /tmp/x", gui_bins), "konsole")

        with tempfile.TemporaryDirectory() as tmp:
            env = dict(os.environ)
            env["SMILEOS_RUNTIME_DIR"] = os.path.join(tmp, "run")
            term_bin = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "daemon", "smile_term.py"))
            payload = base64.b64encode(b"sleep 2 &").decode("ascii")
            t0 = time.monotonic()
            res = subprocess.run([sys.executable, term_bin, payload], env=env, capture_output=True, text=True, check=True)
            elapsed = time.monotonic() - t0
            self.assertLess(elapsed, 1.0)
            data = json.loads(res.stdout)
            self.assertTrue(data["ok"])
            self.assertTrue(data["launched"])
            self.assertIn("[LAUNCHED]", data["stdout"])
            # Clean up detached test process group if still running.
            import re
            m = re.search(r"PID (\d+)", data["stdout"])
            if m:
                try:
                    os.killpg(int(m.group(1)), signal.SIGTERM)
                except OSError:
                    pass

    def test_v1_log_classifier_formatter_and_snapshot(self) -> None:
        self.assertEqual(classify_v1_module("", "kernel", "boot ok"), "CORE")
        self.assertEqual(classify_v1_module("plasma-kwin_wayland.service", "kwin_wayland", "frame"), "OPTICS")
        self.assertEqual(classify_v1_module("NetworkManager.service", "NetworkManager", "link up"), "UPLINK")
        self.assertEqual(classify_v1_module("upower.service", "upowerd", "bat 80%"), "POWER")
        self.assertEqual(classify_v1_module("pipewire.service", "pipewire", "sink ready"), "AUDIO")
        self.assertEqual(classify_v1_module("smile-daemon.service", "python3", "tick"), "V1.OS")
        self.assertEqual(classify_v1_module("crond.service", "crond", "job"), "SYS")

        # Noise filtered out
        self.assertIsNone(
            format_v1_log_entry({"SYSLOG_IDENTIFIER": "systemd", "MESSAGE": "Unit stopped with left-over process"})
        )

        # Byte-list MESSAGE, ANSI escape stripping, truncation, severity colors
        long_bytes = list(b"\x1b[31merror\x1b[0m: " + b"x" * 120)
        crit = format_v1_log_entry({
            "PRIORITY": "3",
            "SYSLOG_IDENTIFIER": "kernel",
            "MESSAGE": long_bytes,
            "__REALTIME_TIMESTAMP": "1700000000000000",
        })
        self.assertIsNotNone(crit)
        assert crit is not None
        self.assertEqual(crit["tag"], "CORE")
        self.assertEqual(crit["sev"], "CRIT")
        self.assertEqual(crit["color"], "#FF001E")
        self.assertNotIn("\x1b", crit["msg"])
        self.assertLessEqual(len(crit["msg"]), 74)
        self.assertTrue(crit["msg"].endswith("…"))

        warn = format_v1_log_entry({
            "PRIORITY": 4,
            "SYSLOG_IDENTIFIER": "NetworkManager",
            "MESSAGE": "signal low",
        })
        self.assertIsNotNone(warn)
        assert warn is not None
        self.assertEqual(warn["tag"], "UPLINK")
        self.assertEqual(warn["sev"], "WARN")
        self.assertEqual(warn["color"], "#FFD600")

        ok_v1 = format_v1_log_entry({
            "PRIORITY": 6,
            "SYSLOG_IDENTIFIER": "smile-daemon",
            "MESSAGE": "[SmileOS] module synced",
        })
        self.assertIsNotNone(ok_v1)
        assert ok_v1 is not None
        self.assertEqual(ok_v1["tag"], "V1.OS")
        self.assertEqual(ok_v1["sev"], "OK")
        self.assertEqual(ok_v1["color"], "#FF001E")
        self.assertEqual(ok_v1["msg_color"], "#FFFFFF")

        with tempfile.TemporaryDirectory() as tmp:
            paths = SmilePaths(
                config_dir=os.path.join(tmp, "cfg"),
                data_dir=os.path.join(tmp, "data"),
                runtime_dir=os.path.join(tmp, "run"),
            )
            daemon = SmileDaemon(paths=paths)
            snap = daemon.step(force=True, apply_auto=False)
            self.assertIn("v1_log", snap)
            v1_log = snap["v1_log"]
            self.assertIsInstance(v1_log, list)
            self.assertGreaterEqual(len(v1_log), 1)
            self.assertLessEqual(len(v1_log), 16)
            for row in v1_log:
                for field in ("ts", "tag", "sev", "color", "msg_color", "msg"):
                    self.assertIn(field, row)

    def test_smile_fetch_outputs_v1_banner_and_telemetry(self) -> None:
        fetch_bin = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "daemon", "smile_fetch.py"))
        with tempfile.TemporaryDirectory() as tmp:
            telem_path = os.path.join(tmp, "telemetry.json")
            with open(telem_path, "w", encoding="utf-8") as fh:
                json.dump({
                    "integrity": {"rank": "P", "label": "PERFECT"},
                    "fuel": {"present": True, "percent": 71, "rank": "Supreme"},
                }, fh)
            env = dict(os.environ)
            env["SMILEOS_RUNTIME_DIR"] = tmp
            res = subprocess.run(
                [sys.executable, fetch_bin, "--tip-index", "0", "--no-color"],
                env=env,
                capture_output=True,
                text=True,
                check=True,
            )
            out = res.stdout
            for needle in (
                "SmileOS 0.1.0 Alpha (V1)",
                "Tip of the day:",
                "MANKIND IS DEAD.",
                "BLOOD IS FUEL.",
                "HELL IS FULL.",
                "P | PERFECT",
                "71% Supreme",
                "SmileOS-Icons [Crimson]",
                "VCR OSD Mono",
            ):
                self.assertIn(needle, out)



if __name__ == "__main__":
    unittest.main()
