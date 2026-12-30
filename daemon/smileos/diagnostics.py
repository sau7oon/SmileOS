"""DAMAGE REPORT diagnostics engine (8 categories, 5 severity levels)."""

from __future__ import annotations

import datetime as dt
import re
import time
from typing import Any

OPERATIONAL = 0
NOTICE = 1
WARNING = 2
DAMAGED = 3
CRITICAL = 4

SEVERITY_META: dict[int, tuple[str, str]] = {
    OPERATIONAL: ("OPERATIONAL", "#FFFFFF"),
    NOTICE: ("NOTICE", "#38BDF8"),
    WARNING: ("WARNING", "#FFD600"),
    DAMAGED: ("DAMAGED", "#FF7A00"),
    CRITICAL: ("CRITICAL", "#FF001E"),
}

CATEGORIES: tuple[str, ...] = (
    "CORE",
    "OPTICS",
    "MEMORY",
    "STORAGE",
    "UPLINK",
    "POWER",
    "SERVICES",
    "KERNEL",
)

CATEGORY_ZONE: dict[str, str] = {
    "CORE": "core",
    "OPTICS": "optics",
    "MEMORY": "memory",
    "STORAGE": "storage",
    "UPLINK": "uplink",
    "POWER": "power",
    "SERVICES": "services",
    "KERNEL": "kernel",
}

CRITICAL_UNITS: frozenset[str] = frozenset({
    "NetworkManager.service",
    "firewalld.service",
    "dbus.service",
    "dbus-broker.service",
    "plasmashell.service",
    "plasma-plasmashell.service",
    "pipewire.service",
    "wireplumber.service",
    "systemd-journald.service",
    "systemd-logind.service",
})

# Harmless firmware/platform messages observed on Fedora / AMD laptops.
KERNEL_NOISE_PATTERNS: tuple[re.Pattern[str], ...] = (
    re.compile(r"virt/tdx:\s*TDX not supported", re.IGNORECASE),
    re.compile(r"ACPI BIOS (Warning|Error).*_SB\.", re.IGNORECASE),
    re.compile(r"Bluetooth:\s*hci\d+:.*Reading supported features", re.IGNORECASE),
    re.compile(r"integrity:\s*Problem loading X\.509 certificate", re.IGNORECASE),
    re.compile(r"hub\s+\d+-\d+:\d+\.\d+:\s*config failed", re.IGNORECASE),
    re.compile(r"kvm_amd:\s*SVM disabled", re.IGNORECASE),
)

CORE_KERNEL_RE = re.compile(r"(PROCHOT|thermal.*throttl|Machine check|mce:.*Hardware Error)", re.IGNORECASE)
OPTICS_KERNEL_RE = re.compile(r"(amdgpu.*(reset|timeout|fault|ERROR|hang)|drm:.*ERROR|NVRM:\s*Xid|i915.*(hang|reset))", re.IGNORECASE)
MEMORY_KERNEL_RE = re.compile(r"(Out of memory|oom-killer|Killed process|invoked oom-killer)", re.IGNORECASE)
STORAGE_KERNEL_RE = re.compile(r"(I/O error|nvme\d+.*(reset|timeout|error)|EXT4-fs error|BTRFS error|XFS.*error|Buffer I/O error)", re.IGNORECASE)
KERNEL_CRIT_RE = re.compile(r"(BUG:|Oops:|Call Trace:|Kernel panic|Hardware Error)", re.IGNORECASE)


def _format_ts(ts: float) -> str:
    return dt.datetime.fromtimestamp(ts).strftime("%H:%M:%S")


def is_kernel_noise(line: str) -> bool:
    return any(pat.search(line) for pat in KERNEL_NOISE_PATTERNS)


def _summary_status(max_sev: int) -> str:
    if max_sev >= DAMAGED:
        return "CRIT"
    if max_sev >= WARNING:
        return "WARN"
    return "OK"


class DamageAnalyzer:
    """Evaluates raw hardware/OS metrics into structured DAMAGE REPORT data."""

    def __init__(self, first_seen: dict[str, float] | None = None) -> None:
        self.first_seen: dict[str, float] = dict(first_seen or {})

    def _incident(
        self,
        *,
        inc_id: str,
        category: str,
        severity: int,
        title: str,
        reason: str,
        source: str,
        log_excerpt: str = "",
        actions: list[str] | None = None,
        now: float,
    ) -> dict[str, Any]:
        detected_at = float(self.first_seen.setdefault(inc_id, now))
        sev_name, color = SEVERITY_META[severity]
        return {
            "id": inc_id,
            "category": category,
            "zone": CATEGORY_ZONE[category],
            "severity": severity,
            "severity_name": sev_name,
            "color": color,
            "title": title,
            "reason": reason,
            "detected_at": round(detected_at, 2),
            "detected_at_str": _format_ts(detected_at),
            "source": source,
            "log_excerpt": (log_excerpt or "")[:500],
            "actions": list(actions or []),
        }

    def evaluate(
        self,
        raw: dict[str, Any],
        state: dict[str, Any] | None = None,
        now: float | None = None,
    ) -> dict[str, Any]:
        ts = float(now if now is not None else time.time())
        st = state or {}
        incidents: list[dict[str, Any]] = []
        active_ids: set[str] = set()

        def emit(
            inc_id: str,
            category: str,
            severity: int,
            title: str,
            reason: str,
            source: str,
            log_excerpt: str = "",
            actions: list[str] | None = None,
        ) -> None:
            active_ids.add(inc_id)
            incidents.append(
                self._incident(
                    inc_id=inc_id,
                    category=category,
                    severity=severity,
                    title=title,
                    reason=reason,
                    source=source,
                    log_excerpt=log_excerpt,
                    actions=actions,
                    now=ts,
                )
            )

        temps = raw.get("temps") or {}
        cpu_temp = temps.get("cpu")
        gpu_temp = temps.get("gpu")
        nvme_temp = temps.get("nvme")
        cpu_pct = raw.get("cpu_percent")
        cpu_freq = raw.get("cpu_freq") or {}
        kernel_logs: list[str] = list(raw.get("kernel_errors") or [])

        # Separate specialized kernel errors from general KERNEL errors.
        other_kernel_logs: list[str] = []
        core_klogs: list[str] = []
        optics_klogs: list[str] = []
        memory_klogs: list[str] = []
        storage_klogs: list[str] = []

        for entry in kernel_logs:
            msg = str(entry).strip()
            if not msg or is_kernel_noise(msg):
                continue
            if OPTICS_KERNEL_RE.search(msg):
                optics_klogs.append(msg)
            elif MEMORY_KERNEL_RE.search(msg):
                memory_klogs.append(msg)
            elif STORAGE_KERNEL_RE.search(msg):
                storage_klogs.append(msg)
            elif CORE_KERNEL_RE.search(msg):
                core_klogs.append(msg)
            else:
                other_kernel_logs.append(msg)

        # 1. CORE: CPU overheating & throttling (high utilization alone is NOT damage)
        if cpu_temp is not None:
            if cpu_temp >= 98.0:
                emit(
                    "core_temp",
                    "CORE",
                    CRITICAL,
                    f"CPU critical temp: {cpu_temp:.1f}°C",
                    "Температура процессора достигла критического порога (>= 98°C).",
                    "hwmon/cpu",
                    actions=["power_mode:survival", "open_sysmon"],
                )
            elif cpu_temp >= 93.0:
                emit(
                    "core_temp",
                    "CORE",
                    DAMAGED,
                    f"CPU overheating: {cpu_temp:.1f}°C",
                    "Сильный перегрев процессора (>= 93°C). Рекомендуется снизить нагрузку или профиль питания.",
                    "hwmon/cpu",
                    actions=["power_mode:survival", "open_sysmon"],
                )
            elif cpu_temp >= 85.0:
                emit(
                    "core_temp",
                    "CORE",
                    WARNING,
                    f"CPU warm: {cpu_temp:.1f}°C",
                    "Повышенная температура процессора (>= 85°C).",
                    "hwmon/cpu",
                    actions=["open_sysmon"],
                )

        throttle_events = raw.get("thermal_throttle_count")
        freq_ratio = cpu_freq.get("ratio")
        amd_throttling = (
            cpu_temp is not None
            and cpu_temp >= 90.0
            and cpu_pct is not None
            and cpu_pct >= 50.0
            and freq_ratio is not None
            and freq_ratio < 0.60
        )
        if (throttle_events is not None and throttle_events > 0) or amd_throttling or core_klogs:
            detail_parts = []
            if throttle_events:
                detail_parts.append(f"счётчик thermal_throttle={throttle_events}")
            if amd_throttling:
                detail_parts.append(
                    f"частота {int(freq_ratio * 100)}% от максимума при {cpu_temp:.1f}°C и нагрузке {cpu_pct:.0f}%"
                )
            if core_klogs:
                detail_parts.append("события троттлинга/MCE в журнале ядра")
            emit(
                "core_throttle",
                "CORE",
                DAMAGED if (core_klogs or (cpu_temp is not None and cpu_temp >= 93.0)) else WARNING,
                "CPU thermal throttling",
                "Обнаружен троттлинг процессора: " + "; ".join(detail_parts) + ".",
                "cpufreq/kernel",
                log_excerpt="\n".join(core_klogs[:3]),
                actions=["power_mode:survival", "open_kernel_log"],
            )

        # 2. OPTICS: GPU temp & driver faults
        if gpu_temp is not None:
            if gpu_temp >= 102.0:
                emit(
                    "optics_temp",
                    "OPTICS",
                    CRITICAL,
                    f"GPU critical temp: {gpu_temp:.1f}°C",
                    "Температура видеоядра достигла критического порога (>= 102°C).",
                    "hwmon/gpu",
                    actions=["power_mode:survival", "open_sysmon"],
                )
            elif gpu_temp >= 95.0:
                emit(
                    "optics_temp",
                    "OPTICS",
                    DAMAGED,
                    f"GPU overheating: {gpu_temp:.1f}°C",
                    "Сильный перегрев видеоядра (>= 95°C).",
                    "hwmon/gpu",
                    actions=["power_mode:survival", "open_sysmon"],
                )
            elif gpu_temp >= 86.0:
                emit(
                    "optics_temp",
                    "OPTICS",
                    WARNING,
                    f"GPU warm: {gpu_temp:.1f}°C",
                    "Повышенная температура видеоядра (>= 86°C).",
                    "hwmon/gpu",
                    actions=["open_sysmon"],
                )

        if optics_klogs:
            is_fatal = any(re.search(r"(hang|reset|Xid|fault)", x, re.IGNORECASE) for x in optics_klogs)
            emit(
                "optics_driver",
                "OPTICS",
                CRITICAL if is_fatal else DAMAGED,
                "GPU driver error detected",
                "В журнале ядра зафиксированы ошибки или сбросы видеодрайвера.",
                "journalctl -k",
                log_excerpt="\n".join(optics_klogs[:3]),
                actions=["open_kernel_log"],
            )

        # 3. MEMORY: RAM pressure, Swap, OOM
        ram = raw.get("ram") or {}
        ram_pct = ram.get("percent")
        ram_avail = ram.get("available_gib")
        if ram_pct is not None:
            if ram_pct >= 96.0 and (ram_avail is None or ram_avail < 0.8):
                emit(
                    "memory_ram",
                    "MEMORY",
                    DAMAGED,
                    f"RAM exhausted: {ram_pct:.1f}%",
                    f"Свободно мало оперативной памяти ({ram_avail if ram_avail is not None else '?'} GiB). Риск срабатывания OOM.",
                    "/proc/meminfo",
                    actions=["open_sysmon"],
                )
            elif ram_pct >= 92.0 and (ram_avail is None or ram_avail < 1.5):
                emit(
                    "memory_ram",
                    "MEMORY",
                    WARNING,
                    f"RAM pressure: {ram_pct:.1f}%",
                    f"Высокое заполнение памяти ({ram_pct:.1f}%, свободно {ram_avail if ram_avail is not None else '?'} GiB).",
                    "/proc/meminfo",
                    actions=["open_sysmon"],
                )

        swap_pct = raw.get("swap_percent")
        if swap_pct is not None:
            if swap_pct >= 92.0:
                emit(
                    "memory_swap",
                    "MEMORY",
                    DAMAGED,
                    f"Swap exhausted: {swap_pct:.1f}%",
                    "Раздел подкачки практически заполнен (>= 92%).",
                    "/proc/meminfo",
                    actions=["open_sysmon"],
                )
            elif swap_pct >= 75.0:
                emit(
                    "memory_swap",
                    "MEMORY",
                    WARNING,
                    f"Swap high: {swap_pct:.1f}%",
                    "Высокое использование Swap (>= 75%).",
                    "/proc/meminfo",
                    actions=["open_sysmon"],
                )

        if memory_klogs:
            emit(
                "memory_oom",
                "MEMORY",
                DAMAGED,
                "OOM killer triggered",
                "Ядро принудительно завершило процесс из-за нехватки оперативной памяти.",
                "journalctl -k",
                log_excerpt="\n".join(memory_klogs[:3]),
                actions=["open_kernel_log", "open_sysmon"],
            )

        # 4. STORAGE: Disk usage, NVMe temp, filesystem I/O errors, optional SMART
        disks = raw.get("disks") or []
        if not disks and raw.get("disk"):
            disks = [{"mount": "/", **raw["disk"]}]
        for d in disks:
            mount = d.get("mount", "/")
            dpct = d.get("percent")
            if dpct is None:
                continue
            free_gib = d.get("free_gib")
            inc_id = "storage_space_" + mount.strip("/").replace("/", "_") if mount != "/" else "storage_space_root"
            if dpct >= 98.0:
                emit(
                    inc_id,
                    "STORAGE",
                    CRITICAL,
                    f"Disk {mount} full: {dpct:.1f}%",
                    f"Критически мало места на {mount} (свободно {free_gib if free_gib is not None else '?'} GiB).",
                    f"statvfs({mount})",
                    actions=["open_files"],
                )
            elif dpct >= 95.0:
                emit(
                    inc_id,
                    "STORAGE",
                    DAMAGED,
                    f"Disk {mount} nearly full: {dpct:.1f}%",
                    f"Очень мало свободного места на {mount} ({dpct:.1f}%).",
                    f"statvfs({mount})",
                    actions=["open_files"],
                )
            elif dpct >= 88.0:
                emit(
                    inc_id,
                    "STORAGE",
                    WARNING,
                    f"Disk {mount} high usage: {dpct:.1f}%",
                    f"Заполнено {dpct:.1f}% раздела {mount}.",
                    f"statvfs({mount})",
                    actions=["open_files"],
                )

        if nvme_temp is not None:
            if nvme_temp >= 82.0:
                emit(
                    "storage_nvme_temp",
                    "STORAGE",
                    CRITICAL,
                    f"NVMe critical temp: {nvme_temp:.1f}°C",
                    "Критическая температура SSD NVMe (>= 82°C).",
                    "hwmon/nvme",
                )
            elif nvme_temp >= 75.0:
                emit(
                    "storage_nvme_temp",
                    "STORAGE",
                    DAMAGED,
                    f"NVMe overheating: {nvme_temp:.1f}°C",
                    "Перегрев SSD NVMe (>= 75°C).",
                    "hwmon/nvme",
                )
            elif nvme_temp >= 65.0:
                emit(
                    "storage_nvme_temp",
                    "STORAGE",
                    WARNING,
                    f"NVMe warm: {nvme_temp:.1f}°C",
                    "Повышенная температура SSD NVMe (>= 65°C).",
                    "hwmon/nvme",
                )

        if storage_klogs:
            emit(
                "storage_io_error",
                "STORAGE",
                CRITICAL,
                "Storage I/O or FS error",
                "Обнаружены ошибки ввода-вывода накопителя или файловой системы.",
                "journalctl -k",
                log_excerpt="\n".join(storage_klogs[:3]),
                actions=["open_kernel_log"],
            )

        smart = raw.get("smart")
        if isinstance(smart, dict):
            crit_warn = smart.get("critical_warning") or 0
            wear = smart.get("percentage_used")
            if crit_warn > 0:
                emit(
                    "storage_smart_crit",
                    "STORAGE",
                    CRITICAL,
                    "SMART critical warning",
                    f"Накопитель сообщил критический флаг SMART (critical_warning={crit_warn}).",
                    "smart-cache",
                )
            elif wear is not None and wear >= 90:
                emit(
                    "storage_smart_wear",
                    "STORAGE",
                    WARNING,
                    f"SSD wear high: {wear}%",
                    f"Износ ресурса SSD достиг {wear}%.",
                    "smart-cache",
                )

        # 5. UPLINK: Smart VPN intent tracking + Wi-Fi/internet connectivity
        vpn = raw.get("vpn") or {}
        net = raw.get("net") or {}
        air = raw.get("air") or {}

        vpn_state = vpn.get("state", "disconnected")
        desired_vpn = st.get("vpn_desired_state")
        if desired_vpn is True and vpn_state != "connected":
            err = vpn.get("error") or "Соединение VPN потеряно"
            emit(
                "uplink_vpn_drop",
                "UPLINK",
                DAMAGED,
                "VPN tunnel dropped",
                f"VPN был активен, но неожиданно отключился (состояние: {vpn_state}, интерфейс: {vpn.get('device', 'Meta')}).",
                "mihomo/Meta",
                log_excerpt=str(err),
                actions=["vpn_reconnect", "open_kcm_network"],
            )

        wifi_enabled = air.get("wifi_enabled")
        conn = str(net.get("connectivity") or "unknown").lower()
        if wifi_enabled is True and conn in ("none", "portal", "limited"):
            sev = DAMAGED if conn == "none" else WARNING
            title = "No internet uplink" if conn == "none" else f"Limited uplink ({conn})"
            emit(
                "uplink_internet",
                "UPLINK",
                sev,
                title,
                f"Wi-Fi включён, но доступ в интернет ограничен (NetworkManager: {conn}).",
                "nmcli",
                actions=["open_kcm_network"],
            )

        # 6. POWER: Low battery & battery health degradation
        fuel = raw.get("fuel") or {}
        bat_pct = fuel.get("percent")
        on_battery = bool(fuel.get("on_battery", False))
        bat_health = fuel.get("battery_health_pct")
        if bat_pct is not None and on_battery:
            if bat_pct <= 7:
                emit(
                    "power_battery_low",
                    "POWER",
                    CRITICAL,
                    f"Battery critical: {bat_pct}%",
                    "Критически низкий заряд аккумулятора при работе от батареи.",
                    "sysfs/power_supply",
                    actions=["power_mode:survival"],
                )
            elif bat_pct <= 15:
                emit(
                    "power_battery_low",
                    "POWER",
                    WARNING,
                    f"Battery low: {bat_pct}%",
                    "Низкий заряд аккумулятора. Рекомендуется подключить питание.",
                    "sysfs/power_supply",
                    actions=["power_mode:survival"],
                )

        if bat_health is not None:
            if bat_health < 60:
                emit(
                    "power_battery_health",
                    "POWER",
                    WARNING,
                    f"Battery degraded: {bat_health}%",
                    f"Остаточная ёмкость аккумулятора снизилась до {bat_health}% от проектной.",
                    "sysfs/power_supply",
                )
            elif bat_health < 75:
                emit(
                    "power_battery_health",
                    "POWER",
                    NOTICE,
                    f"Battery wear noticed: {bat_health}%",
                    f"Износ аккумулятора: здоровье {bat_health}% от проектной ёмкости.",
                    "sysfs/power_supply",
                )

        # 7. SERVICES: Failed systemd units (system & user)
        failed_units = list(raw.get("failed_units") or [])
        for fu in failed_units[:8]:
            unit = str(fu.get("unit") or "").strip()
            scope = str(fu.get("scope") or "system")
            u_state = str(fu.get("state") or "failed")
            if not unit:
                continue
            is_crit = unit in CRITICAL_UNITS
            acts = [f"open_unit_log:{scope}:{unit}"]
            if scope == "user":
                acts.insert(0, f"restart_user_unit:{unit}")
            emit(
                f"service_failed:{scope}:{unit}",
                "SERVICES",
                CRITICAL if is_crit else DAMAGED,
                f"Service failed: {unit}",
                f"Служба ({scope}) находится в состоянии '{u_state}'.",
                f"systemd/{scope}",
                log_excerpt=str(fu.get("raw") or ""),
                actions=acts,
            )

        # 8. KERNEL: Remaining non-noise kernel errors
        if other_kernel_logs:
            is_crit = any(KERNEL_CRIT_RE.search(ln) for ln in other_kernel_logs)
            is_multi = len(other_kernel_logs) >= 3
            sev = CRITICAL if is_crit else (DAMAGED if is_multi else WARNING)
            emit(
                "kernel_errors",
                "KERNEL",
                sev,
                f"Kernel errors: {len(other_kernel_logs)}",
                "Обнаружены ошибки ядра Linux в текущем сеансе загрузки.",
                "journalctl -b -k -p 3",
                log_excerpt="\n".join(other_kernel_logs[:4]),
                actions=["open_kernel_log"],
            )

        # Prune resolved incident timestamps so a future recurrence gets a fresh timestamp.
        self.first_seen = {k: v for k, v in self.first_seen.items() if k in active_ids}

        incidents.sort(key=lambda item: (-item["severity"], item["category"], item["id"]))

        zones: dict[str, dict[str, Any]] = {}
        categories: dict[str, dict[str, Any]] = {}
        for cat in CATEGORIES:
            cat_incs = [i for i in incidents if i["category"] == cat]
            cat_sev = max((i["severity"] for i in cat_incs), default=OPERATIONAL)
            sev_name, color = SEVERITY_META[cat_sev]
            zone_name = CATEGORY_ZONE[cat]
            info = {
                "severity": cat_sev,
                "severity_name": sev_name,
                "color": color,
                "count": len(cat_incs),
            }
            categories[cat] = info
            zones[zone_name] = dict(info)

        max_sev = max((i["severity"] for i in incidents), default=OPERATIONAL)
        max_name, max_color = SEVERITY_META[max_sev]

        thermals_sev = max(
            (i["severity"] for i in incidents if i["id"] in ("core_temp", "core_throttle", "optics_temp", "storage_nvme_temp")),
            default=OPERATIONAL,
        )
        storage_sev = categories["STORAGE"]["severity"]
        services_sev = categories["SERVICES"]["severity"]

        return {
            "count": len(incidents),
            "max_severity": max_sev,
            "max_severity_name": max_name,
            "max_severity_color": max_color,
            "incidents": incidents,
            "zones": zones,
            "categories": categories,
            "summary": {
                "thermals": _summary_status(thermals_sev),
                "storage": _summary_status(storage_sev),
                "services": _summary_status(services_sev),
            },
            "first_seen": dict(self.first_seen),
        }
