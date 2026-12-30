# SmileOS v0.1.0 Alpha (V1) — DESIGN SPEC

## 1. Идентичность

| Параметр | Значение |
|---|---|
| Название | `SmileOS` |
| Кодовое имя | `V1` |
| Версия | `0.1.0-alpha` |
| Платформа | Fedora Linux 45, KDE Plasma 6.8+ (Wayland) |
| Графический логотип | **Нет** (используется только текстовое название `SmileOS` / `V1 | SmileOS`) |
| Обои по умолчанию | `assets/wallpapers/v1_descent_1920x1200.png` (`V1 // Descent`, остальные 5 обоев — в `assets/wallpapers/`) |
| Шрифтовой стек | `"VCR OSD Mono", "Hack", "Liberation Mono", monospace` |
| Вход (`MACHINE ACCESS`) | Штатный `plasma-login-manager` (поля по центру) + `WallpaperPlugin` |
| Загрузка | User-space `KSplash` (`SMILE OS // MACHINE INTERFACE // V1 ... NOW SMILE.`) |

## 2. Цветовая палитра (Design Tokens)

| Токен | HEX | Назначение |
|---|---|---|
| `bg.base` | `#000000` | Основной фон панелей, окон и обоев |
| `bg.surface` | `#0A0A0A` | Вторичные поверхности, карточки, попапы |
| `bg.elevated` | `#121212` | Ховер/активные строки |
| `fg.primary` | `#FFFFFF` | Основной текст, рамки, базовый чертёж V1 |
| `fg.muted` | `#9A9A9A` | Подписи, единицы измерения, вторичная информация |
| `border.subtle` | `#2E2E2E` | Разделители, сетки графиков |
| `border.strong` | `#FFFFFF` | Внешние рамки `1px` ключевых панелей |
| `accent.red` | `#E60019` | Главный красный акцент (V1, выделения, курсор) |
| `accent.red_bright` | `#FF001E` | Активная рамка окна, `CRITICAL` |
| `accent.yellow` | `#FFD600` | Ранг `P`, `ULTRAKILL`, плашка `BATTERY HEALTH` |

### Уровни `DAMAGE REPORT`

| Код | Название | HEX | Смысл |
|---|---|---|---|
| `0` | `OPERATIONAL` | `#FFFFFF` | Всё штатно |
| `1` | `NOTICE` | `#38BDF8` | Информационное событие |
| `2` | `WARNING` | `#FFD600` | Потенциальная проблема |
| `3` | `DAMAGED` | `#FF7A00` | Компонент работает некорректно |
| `4` | `CRITICAL` | `#FF001E` | Серьёзная неисправность |

## 3. Геометрия оболочки (база 1920×1200, адаптивно через `uiScale`)

- **Top Bar (`34px`, Always Visible):**
  - Слева: `V1 | SmileOS`
  - Центр: `CPU xx% | RAM xx% | TEMP xx°C | ↓ x.x MB/s | ↑ xxx KB/s | xx%`
  - Справа: системный трей Plasma + часы
- **Right Panel (`272px`, Always Visible):**
  - `SYSTEM / 60s`: CPU, RAM, GPU, TEMP + sparklines за 60 секунд
  - `NETWORK`: скорости `↓` / `↑` (автоматическое масштабирование `B/s` / `KB/s` / `MB/s`) + статус VPN/Wi-Fi
  - `FUEL RANK`: ранг ULTRAKILL, процент заряда, шкала, `POWER DRAW (W)`, ETA, `BATTERY HEALTH`
  - `POWER PROFILE`: `SURVIVAL`, `STANDARD`, `OVERDRIVE`, `AUTO` (с настройкой правил)
- **Bottom Bar (`40px`, Always Visible):**
  - Слева: `Apps`, `Terminal`, `Files` (подсветка активного окна через `TasksModel`)
  - Центр: `/// DAMAGE REPORT [00] ///` (цвет/индикация зависит от максимальной серьёзности)
  - Справа: `Network`, `Settings`, `Power`
- **Left Panel `SYSTEM INTEGRITY` (виджет рабочего стола под окнами):**
  - Ранг (`P | PERFECT`, `S | STABLE`, `A | ACCEPTABLE`, `B | DEGRADED`, `C | DAMAGED`, `D | CRITICAL`)
  - Многослойный SVG-чертёж V1 (`240×288` aspect ratio) с выносками `OPTICS`, `CORE`, `UPLINK`
  - Статусы `THERMALS`, `STORAGE`, `SERVICES`
  - Счётчики времени работы ноутбука: `UPTIME` (система) и `SESSION` (сессия)

## 4. Категории `DAMAGE REPORT` и зоны чертежа V1

| Категория | SVG-слой (`assets/svg/zones/`) | Отслеживаемые метрики и события |
|---|---|---|
| `CORE` | `core.svg` | Перегрев CPU, аппаратный/эвристический троттлинг, PROCHOT/MCE |
| `OPTICS` | `optics.svg` | Перегрев GPU, ошибки/сбросы видеодрайвера (`amdgpu`/`drm`/`NVRM`) |
| `MEMORY` | `memory.svg` | Давление RAM (`percent` + `available`), Swap, OOM Killer |
| `STORAGE` | `storage.svg` | Свободное место `/` (и `/home`), температура NVMe, I/O ошибки ФС, опциональный SMART |
| `UPLINK` | `uplink.svg` | Внезапный обрыв VPN (при `vpn_desired_state=true`), потеря интернета при включённом Wi-Fi |
| `POWER` | `power.svg` | Критически низкий заряд от батареи, заметная деградация `BATTERY HEALTH` |
| `SERVICES` | `services.svg` | Упавшие `systemd` юниты (`system` и `user`) |
| `KERNEL` | `kernel.svg` | Ошибки ядра `journalctl -b -k -p 3` (после фильтрации известного шума, напр. `virt/tdx`) |

## 5. Шкала `FUEL RANK`

| Заряд | Ранг | HEX |
|---|---|---|
| `100%` | `ULTRAKILL` | `#FFD600` |
| `90–99%` | `SSSHitstorm` | `#FFD600` |
| `80–89%` | `SSadistic` | `#FFB703` |
| `65–79%` | `Supreme` | `#FF8800` |
| `50–64%` | `Anarchic` | `#FF5500` |
| `35–49%` | `Brutal` | `#FF2A2A` |
| `20–34%` | `Chaotic` | `#E60019` |
| `0–19%` | `Destructive` | `#CC0000` |

## 6. Правила безопасности и архитектура обмена данными

### Жёсткое правило VPN
- **НИКОГДА не отключать VPN** (Koala Clash / Mihomo / `Meta`) и не сбрасывать Wi-Fi / сеть ни в тестах, ни в скриптах разработки, ни при отладке.
- В UI плазмоида `org.smileos.bottombar` (попап `Network`) кнопка выключения VPN защищена **2-шаговым Safe Guard** подтверждением.

### Гибридный транспорт `smile-daemon` ↔ `QML`
- **Чтение телеметрии (0 форков Python):** read-only loopback HTTP API `http://127.0.0.1:17421` (`GET /health`, `GET /telemetry`, `GET /apps`, `GET /rules`; любые `POST/PUT/PATCH/DELETE` отклоняются с `405 Method Not Allowed`). В QML используется нативный `XMLHttpRequest`.
- **Изменяющие команды (только по клику пользователя):** Unix domain socket (`$XDG_RUNTIME_DIR/smileos/api.sock`, права `0600`) через CLI `smile_ctl.py` без `shell=True`.

## 7. Наследуемые функции TomcatOS

- Отслеживание времени работы ноутбука (`UPTIME` и `SESSION`).
- Интеграция с **Koala Clash / Mihomo** (`/tmp/koala-clash-mihomo-api.sock`, интерфейс `Meta`).
- Переключение профилей питания (`UPower.PowerProfiles` / `tuned-ppd`).
- Стилизация **Firefox** (`userChrome.css`, `userContent.css`) в эстетике SmileOS (Этап 3).
- Лаунчер `.desktop`-приложений (кэшированный), OSD смены раскладки, Wayland `ext_idle_notifier_v1`.
- Изолированные бэкапы и безопасный откат (Этап 5).
