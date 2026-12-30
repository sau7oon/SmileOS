import unittest

from smileos.ring_buffer import MetricHistory


class TestRingBuffer(unittest.TestCase):
    def test_maxlen_and_rounding(self) -> None:
        buf = MetricHistory(maxlen=60)
        for i in range(75):
            buf.push(cpu=i + 0.14, ram=50.26, gpu=None if i % 2 else i, temp=45.0)
        data = buf.to_dict()
        self.assertEqual(data["window_sec"], 60)
        self.assertEqual(data["count"], 60)
        self.assertEqual(len(data["cpu"]), 60)
        self.assertEqual(data["cpu"][0], 15.1)
        self.assertEqual(data["cpu"][-1], 74.1)
        self.assertEqual(data["ram"][-1], 50.3)

    def test_nan_becomes_none(self) -> None:
        buf = MetricHistory(maxlen=5)
        buf.push(cpu=float("nan"), ram=12, gpu=34, temp=56)
        self.assertIsNone(buf.to_dict()["cpu"][0])
        self.assertEqual(buf.to_dict()["ram"][0], 12.0)


if __name__ == "__main__":
    unittest.main()
