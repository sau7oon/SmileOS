import tempfile
import unittest

from smileos.auto_power import AutoPowerEngine
from smileos.config import SmilePaths


def _metrics(
    *,
    on_battery: bool = False,
    battery_pct: int = 80,
    cpu_temp: float = 55.0,
    procs: list[str] | None = None,
) -> dict:
    return {
        "fuel": {
            "on_battery": on_battery,
            "ac_online": not on_battery,
            "percent": battery_pct,
        },
        "temps": {"cpu": cpu_temp},
        "process_names": procs or [],
    }


class TestAutoPower(unittest.TestCase):
    def test_gaming_on_ac_switches_to_overdrive(self) -> None:
        eng = AutoPowerEngine(cooldown_sec=15.0)
        d = eng.evaluate(_metrics(on_battery=False, procs=["ultrakill.exe"]), now=100.0)
        self.assertEqual(d["profile"], "overdrive")
        self.assertEqual(d["sys_profile"], "performance")
        self.assertEqual(d["matched_rule"], "gaming_ac")
        self.assertTrue(d["should_switch"])

    def test_cooldown_prevents_flapping(self) -> None:
        eng = AutoPowerEngine(cooldown_sec=15.0)
        d1 = eng.evaluate(_metrics(on_battery=False, procs=["ultrakill"]), now=100.0)
        self.assertTrue(d1["should_switch"])
        d2 = eng.evaluate(_metrics(on_battery=False, procs=[]), now=105.0)
        self.assertEqual(d2["profile"], "standard")
        self.assertFalse(d2["should_switch"])
        self.assertTrue(d2["in_cooldown"])
        d3 = eng.evaluate(_metrics(on_battery=False, procs=[]), now=120.0)
        self.assertTrue(d3["should_switch"])

    def test_thermal_guard_bypasses_cooldown_and_latches(self) -> None:
        eng = AutoPowerEngine(cooldown_sec=60.0)
        eng.evaluate(_metrics(on_battery=False, procs=["blender"]), now=100.0)
        hot = eng.evaluate(_metrics(on_battery=False, cpu_temp=92.0, procs=["blender"]), now=102.0)
        self.assertEqual(hot["profile"], "survival")
        self.assertEqual(hot["matched_rule"], "thermal_guard")
        self.assertTrue(hot["should_switch"])
        self.assertTrue(hot["latched"])

        # Still latched at 84°C (above 80°C release threshold)
        warm = eng.evaluate(_metrics(on_battery=False, cpu_temp=84.0, procs=["blender"]), now=120.0)
        self.assertEqual(warm["profile"], "survival")
        self.assertTrue(warm["latched"])

        # Released at 79°C -> back to overdrive
        cool = eng.evaluate(_metrics(on_battery=False, cpu_temp=79.0, procs=["blender"]), now=200.0)
        self.assertEqual(cool["profile"], "overdrive")
        self.assertFalse(cool["latched"])

    def test_low_battery_and_persistence(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            paths = SmilePaths(config_dir=tmp, data_dir=tmp, runtime_dir=tmp)
            eng = AutoPowerEngine()
            eng.set_rules([
                {
                    "id": "custom_ac",
                    "name": "Custom AC",
                    "enabled": True,
                    "profile": "overdrive",
                    "conditions": {"ac_online": True, "battery_gte": 50},
                }
            ])
            eng.save_config(paths)
            reloaded = AutoPowerEngine.from_config(paths)
            d = reloaded.evaluate(_metrics(on_battery=False, battery_pct=60), now=10.0)
            self.assertEqual(d["profile"], "overdrive")
            self.assertEqual(d["matched_rule"], "custom_ac")


if __name__ == "__main__":
    unittest.main()
