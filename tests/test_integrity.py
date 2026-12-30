import unittest

from smileos.diagnostics import CRITICAL, DAMAGED, NOTICE, WARNING
from smileos.integrity import compute_system_integrity


def _rep(*severities: int) -> dict:
    return {
        "incidents": [{"severity": s} for s in severities],
        "summary": {"thermals": "OK", "storage": "OK", "services": "OK"},
    }


class TestIntegrity(unittest.TestCase):
    def test_ranks(self) -> None:
        self.assertEqual(compute_system_integrity(_rep())["rank"], "P")
        self.assertEqual(compute_system_integrity(_rep())["label"], "PERFECT")

        self.assertEqual(compute_system_integrity(_rep(NOTICE))["rank"], "S")
        self.assertEqual(compute_system_integrity(_rep(NOTICE))["label"], "STABLE")

        self.assertEqual(compute_system_integrity(_rep(WARNING))["rank"], "A")
        self.assertEqual(compute_system_integrity(_rep(WARNING))["label"], "ACCEPTABLE")

        self.assertEqual(compute_system_integrity(_rep(WARNING, WARNING))["rank"], "B")
        self.assertEqual(compute_system_integrity(_rep(WARNING, WARNING))["label"], "DEGRADED")

        self.assertEqual(compute_system_integrity(_rep(DAMAGED))["rank"], "C")
        self.assertEqual(compute_system_integrity(_rep(DAMAGED))["label"], "DAMAGED")

        self.assertEqual(compute_system_integrity(_rep(CRITICAL))["rank"], "D")
        self.assertEqual(compute_system_integrity(_rep(CRITICAL))["label"], "CRITICAL")

    def test_all_six_rank_colors_are_distinct(self) -> None:
        samples = [
            _rep(),
            _rep(NOTICE),
            _rep(WARNING),
            _rep(WARNING, WARNING),
            _rep(DAMAGED),
            _rep(CRITICAL),
        ]
        results = [compute_system_integrity(s) for s in samples]
        colors = [r["color"] for r in results]
        self.assertEqual(len(set(colors)), 6)
        for col in colors:
            self.assertTrue(col.startswith("#"))


if __name__ == "__main__":
    unittest.main()
