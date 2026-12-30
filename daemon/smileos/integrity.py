"""SYSTEM INTEGRITY rank computation (P / S / A / B / C / D)."""

from __future__ import annotations

from typing import Any

from .diagnostics import CRITICAL, DAMAGED, NOTICE, WARNING


def compute_system_integrity(damage_report: dict[str, Any]) -> dict[str, Any]:
    """Map active DAMAGE REPORT severities to an ULTRAKILL-style integrity rank.

    Normal heavy load (e.g. high CPU/GPU usage while gaming) does NOT create
    incidents and therefore preserves the P | PERFECT rank.
    """
    incidents = list(damage_report.get("incidents") or [])
    crit = sum(1 for i in incidents if int(i.get("severity", 0)) >= CRITICAL)
    damaged = sum(1 for i in incidents if int(i.get("severity", 0)) == DAMAGED)
    warn = sum(1 for i in incidents if int(i.get("severity", 0)) == WARNING)
    notice = sum(1 for i in incidents if int(i.get("severity", 0)) == NOTICE)

    if crit > 0:
        rank, label, color = "D", "CRITICAL", "#FF001E"
    elif damaged >= 1:
        rank, label, color = "C", "DAMAGED", "#FF7A00"
    elif warn >= 2:
        rank, label, color = "B", "DEGRADED", "#FFE600"
    elif warn == 1:
        rank, label, color = "A", "ACCEPTABLE", "#39E600"
    elif notice > 0:
        rank, label, color = "S", "STABLE", "#38BDF8"
    else:
        rank, label, color = "P", "PERFECT", "#FFD700"

    score = max(0, 100 - (crit * 40 + damaged * 20 + warn * 10 + notice * 3))
    return {
        "rank": rank,
        "label": label,
        "color": color,
        "score": score,
        "incident_count": len(incidents),
        "counts": {
            "critical": crit,
            "damaged": damaged,
            "warning": warn,
            "notice": notice,
        },
        "summary": dict(damage_report.get("summary") or {"thermals": "OK", "storage": "OK", "services": "OK"}),
    }
