import unittest

from smileos.diagnostics import CRITICAL, DAMAGED, NOTICE, OPERATIONAL, WARNING, DamageAnalyzer


def healthy_raw() -> dict:
    return {
        "cpu_percent": 18.0,
        "ram": {"used_gib": 6.0, "total_gib": 16.0, "available_gib": 10.0, "percent": 37.5},
        "swap_percent": 0.0,
        "temps": {"cpu": 48.0, "gpu": 45.0, "nvme": 36.0},
        "cpu_freq": {"cur_mhz": 2400, "max_mhz": 4500, "ratio": 0.533},
        "thermal_throttle_count": None,
        "disks": [{"mount": "/", "percent": 30.0, "free_gib": 500.0}],
        "net": {"connectivity": "full", "internet_ok": True},
        "air": {"wifi_enabled": True},
        "vpn": {"state": "disconnected", "device": "Meta", "error": ""},
        "fuel": {"percent": 82, "on_battery": True, "battery_health_pct": 96},
        "failed_units": [],
        "kernel_errors": ["Dec 26 21:07:57 fedora kernel: virt/tdx: TDX not supported by the host platform"],
        "smart": None,
    }


class TestDiagnostics(unittest.TestCase):
    def test_healthy_system_filters_tdx_noise(self) -> None:
        analyzer = DamageAnalyzer()
        rep = analyzer.evaluate(healthy_raw(), {"vpn_desired_state": False}, now=1000.0)
        self.assertEqual(rep["count"], 0)
        self.assertEqual(rep["max_severity"], OPERATIONAL)
        self.assertEqual(rep["summary"], {"thermals": "OK", "storage": "OK", "services": "OK"})

    def test_heavy_gaming_load_is_not_damage(self) -> None:
        raw = healthy_raw()
        raw["cpu_percent"] = 99.0
        raw["temps"]["cpu"] = 78.0
        raw["temps"]["gpu"] = 76.0
        rep = DamageAnalyzer().evaluate(raw, {"vpn_desired_state": False}, now=1000.0)
        self.assertEqual(rep["count"], 0)

    def test_intentional_vpn_off_vs_unexpected_drop(self) -> None:
        raw = healthy_raw()
        raw["vpn"] = {"state": "disconnected", "device": "Meta", "error": "Koala Clash is not running"}

        # User turned VPN off -> NOT an error
        rep_off = DamageAnalyzer().evaluate(raw, {"vpn_desired_state": False}, now=1000.0)
        self.assertEqual(rep_off["zones"]["uplink"]["severity"], OPERATIONAL)

        # First launch / unset intent -> NOT an error
        rep_none = DamageAnalyzer().evaluate(raw, {"vpn_desired_state": None}, now=1000.0)
        self.assertEqual(rep_none["zones"]["uplink"]["severity"], OPERATIONAL)

        # VPN was desired ON and dropped -> DAMAGED on wings (uplink)
        rep_drop = DamageAnalyzer().evaluate(raw, {"vpn_desired_state": True}, now=1000.0)
        self.assertEqual(rep_drop["zones"]["uplink"]["severity"], DAMAGED)
        inc = [i for i in rep_drop["incidents"] if i["category"] == "UPLINK"][0]
        self.assertIn("vpn_reconnect", inc["actions"])

    def test_all_eight_categories_detected(self) -> None:
        raw = healthy_raw()
        raw["temps"] = {"cpu": 95.0, "gpu": 96.0, "nvme": 76.0}
        raw["ram"] = {"percent": 97.0, "available_gib": 0.4, "used_gib": 15.6, "total_gib": 16.0}
        raw["vpn"] = {"state": "disconnected", "device": "Meta", "error": "dropped"}
        raw["fuel"] = {"percent": 5, "on_battery": True, "battery_health_pct": 55}
        raw["failed_units"] = [
            {"unit": "foo-worker.service", "scope": "user", "state": "failed", "raw": "foo-worker.service failed"},
            {"unit": "firewalld.service", "scope": "system", "state": "failed", "raw": "firewalld.service failed"},
        ]
        raw["kernel_errors"] = [
            "kernel: BUG: unable to handle page fault",
        ]
        rep = DamageAnalyzer().evaluate(raw, {"vpn_desired_state": True}, now=2000.0)
        cats_with_issues = {i["category"] for i in rep["incidents"]}
        self.assertEqual(
            cats_with_issues,
            {"CORE", "OPTICS", "MEMORY", "STORAGE", "UPLINK", "POWER", "SERVICES", "KERNEL"},
        )
        self.assertEqual(rep["max_severity"], CRITICAL)
        self.assertEqual(rep["summary"]["thermals"], "CRIT")
        self.assertEqual(rep["summary"]["storage"], "CRIT")
        self.assertEqual(rep["summary"]["services"], "CRIT")

    def test_first_seen_persists_and_clears(self) -> None:
        analyzer = DamageAnalyzer()
        raw_bad = healthy_raw()
        raw_bad["temps"]["cpu"] = 88.0
        r1 = analyzer.evaluate(raw_bad, {"vpn_desired_state": False}, now=100.0)
        self.assertEqual(r1["incidents"][0]["detected_at"], 100.0)
        r2 = analyzer.evaluate(raw_bad, {"vpn_desired_state": False}, now=150.0)
        self.assertEqual(r2["incidents"][0]["detected_at"], 100.0)
        # Resolved
        analyzer.evaluate(healthy_raw(), {"vpn_desired_state": False}, now=200.0)
        self.assertEqual(analyzer.first_seen, {})
        # Recurrence gets new timestamp
        r3 = analyzer.evaluate(raw_bad, {"vpn_desired_state": False}, now=300.0)
        self.assertEqual(r3["incidents"][0]["detected_at"], 300.0)

    def test_battery_health_notice(self) -> None:
        raw = healthy_raw()
        raw["fuel"]["battery_health_pct"] = 70
        rep = DamageAnalyzer().evaluate(raw, {"vpn_desired_state": False}, now=1000.0)
        self.assertEqual(rep["max_severity"], NOTICE)

    def test_specialized_kernel_logs_routed(self) -> None:
        raw = healthy_raw()
        raw["kernel_errors"] = [
            "amdgpu 0000:03:00.0: GPU reset begin!",
            "Out of memory: Killed process 1234 (chrome)",
            "nvme0n1: I/O error, dev nvme0n1, sector 42",
        ]
        rep = DamageAnalyzer().evaluate(raw, {"vpn_desired_state": False}, now=1000.0)
        self.assertEqual(rep["zones"]["optics"]["severity"], CRITICAL)
        self.assertEqual(rep["zones"]["memory"]["severity"], DAMAGED)
        self.assertEqual(rep["zones"]["storage"]["severity"], CRITICAL)
        self.assertEqual(rep["zones"]["kernel"]["severity"], OPERATIONAL)

    def test_cpu_warning_threshold(self) -> None:
        raw = healthy_raw()
        raw["temps"]["cpu"] = 86.0
        rep = DamageAnalyzer().evaluate(raw, {"vpn_desired_state": False}, now=1000.0)
        self.assertEqual(rep["zones"]["core"]["severity"], WARNING)


if __name__ == "__main__":
    unittest.main()
