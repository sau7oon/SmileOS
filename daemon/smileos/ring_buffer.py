"""60-second ring buffer for SmileOS sparkline graphs."""

from __future__ import annotations

from collections import deque
from typing import Any


class MetricHistory:
    """Stores up to `maxlen` samples for CPU, RAM, GPU, and TEMP."""

    def __init__(self, maxlen: int = 60) -> None:
        self.maxlen = max(1, int(maxlen))
        self._cpu: deque[float | None] = deque(maxlen=self.maxlen)
        self._ram: deque[float | None] = deque(maxlen=self.maxlen)
        self._gpu: deque[float | None] = deque(maxlen=self.maxlen)
        self._temp: deque[float | None] = deque(maxlen=self.maxlen)

    @staticmethod
    def _clean(value: float | int | None) -> float | None:
        if value is None:
            return None
        try:
            num = float(value)
        except (TypeError, ValueError):
            return None
        if num != num:  # NaN guard
            return None
        return round(num, 1)

    def push(
        self,
        cpu: float | int | None = None,
        ram: float | int | None = None,
        gpu: float | int | None = None,
        temp: float | int | None = None,
    ) -> None:
        self._cpu.append(self._clean(cpu))
        self._ram.append(self._clean(ram))
        self._gpu.append(self._clean(gpu))
        self._temp.append(self._clean(temp))

    def to_dict(self) -> dict[str, Any]:
        return {
            "window_sec": self.maxlen,
            "count": len(self._cpu),
            "cpu": list(self._cpu),
            "ram": list(self._ram),
            "gpu": list(self._gpu),
            "temp": list(self._temp),
        }
