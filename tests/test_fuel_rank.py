import os
import tempfile
import unittest

from smileos.collectors import read_power_supply
from smileos.fuel_rank import FUEL_RANKS, compute_fuel_rank, rank_for_percent


class TestFuelRank(unittest.TestCase):
    def test_all_eight_rank_boundaries(self) -> None:
        cases = [
            (100, "ULTRAKILL"),
            (99, "SSSHitstorm"),
            (90, "SSSHitstorm"),
            (89, "SSadistic"),
            (80, "SSadistic"),
            (79, "Supreme"),
            (65, "Supreme"),
            (64, "Anarchic"),
            (50, "Anarchic"),
            (49, "Brutal"),
            (35, "Brutal"),
            (34, "Chaotic"),
            (20, "Chaotic"),
            (19, "Destructive"),
            (0, "Destructive"),
        ]
        for pct, expected in cases:
            with self.subTest(pct=pct):
                name, color = rank_for_percent(pct)
                self.assertEqual(name, expected)
                self.assertTrue(color.startswith("#"))

    def test_all_eight_rank_colors_are_distinct(self) -> None:
        colors = {c for _, _, c in FUEL_RANKS}
        self.assertEqual(len(colors), 8)
        self.assertEqual(rank_for_percent(100), ("ULTRAKILL", "#FFD700"))
        self.assertEqual(rank_for_percent(42), ("Brutal", "#FFE600"))
        self.assertEqual(rank_for_percent(25), ("Chaotic", "#39E600"))
        self.assertEqual(rank_for_percent(10), ("Destructive", "#00A2FF"))

    def test_no_battery_returns_ac_direct(self) -> None:
        res = compute_fuel_rank(None, None)
        self.assertFalse(res["available"])
        self.assertEqual(res["rank"], "AC DIRECT")
        self.assertFalse(res["on_battery"])

    def test_discharging_metrics_and_health_cap(self) -> None:
        res = compute_fuel_rank(
            81,
            "Discharging",
            power_now_uw=8_600_000,
            energy_now_uwh=56_695_000,
            energy_full_uwh=69_993_000,
            energy_full_design_uwh=69_690_000,
            cycle_count=48,
            ac_online=False,
        )
        self.assertTrue(res["available"])
        self.assertEqual(res["rank"], "SSadistic")
        self.assertEqual(res["power_draw_w"], 8.6)
        self.assertEqual(res["battery_health_pct"], 100)
        self.assertEqual(res["cycle_count"], 48)
        self.assertTrue(res["on_battery"])
        self.assertEqual(res["time_remaining_text"], "06:35")

    def test_charging_eta_and_ema_smoothing(self) -> None:
        res = compute_fuel_rank(
            50,
            "Charging",
            power_now_uw=20_000_000,
            energy_now_uwh=30_000_000,
            energy_full_uwh=60_000_000,
            energy_full_design_uwh=60_000_000,
            ac_online=True,
            smoothed_power_w=10.0,
        )
        # EMA = 10 * 0.7 + 20 * 0.3 = 13.0 W; remaining = 30 Wh -> 2h18m
        self.assertEqual(res["smoothed_power_w"], 13.0)
        self.assertTrue(res["time_remaining_text"].endswith("to full"))
        self.assertEqual(res["time_remaining_text"], "02:18 to full")

    def test_filters_out_hidpp_mouse_battery(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            hidpp = os.path.join(tmp, "hidpp_battery_0")
            batt = os.path.join(tmp, "BATT")
            acad = os.path.join(tmp, "ACAD")
            for d in (hidpp, batt, acad):
                os.makedirs(d)

            def wf(folder: str, name: str, val: str) -> None:
                with open(os.path.join(folder, name), "w", encoding="utf-8") as fh:
                    fh.write(val)

            wf(hidpp, "type", "Battery")
            wf(hidpp, "capacity", "12")
            wf(hidpp, "status", "Discharging")

            wf(batt, "type", "Battery")
            wf(batt, "capacity", "84")
            wf(batt, "status", "Discharging")
            wf(batt, "power_now", "9500000")
            wf(batt, "energy_now", "50000000")
            wf(batt, "energy_full", "60000000")
            wf(batt, "energy_full_design", "65000000")
            wf(batt, "cycle_count", "20")

            wf(acad, "type", "Mains")
            wf(acad, "online", "0")

            parsed = read_power_supply(tmp)
            self.assertEqual(parsed["name"], "BATT")
            self.assertEqual(parsed["capacity"], 84)
            self.assertEqual(parsed["cycle_count"], 20)
            self.assertFalse(parsed["ac_online"])


if __name__ == "__main__":
    unittest.main()
