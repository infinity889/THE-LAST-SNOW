# Spec: arena-core

**Module id:** `arena-core` (см. [CAPABILITY-MAP.md](./CAPABILITY-MAP.md))  
**Зависит от:** — (корневой модуль)  
**Источник дизайна:** [NUTCRACKER_THE_LAST_SNOW_GDD.md](./NUTCRACKER_THE_LAST_SNOW_GDD.md) (§5, §12, §14, §16, §17)

---

## Objective

Создать стабильный, тестируемый фундамент игры **NUTCRACKER: THE LAST SNOW** в Godot 4.7.2:
1. Настроить проект (`project.godot`): физические слои, `InputMap`, `GL Compatibility`, проверенный физический движок для Web-экспорта.
2. Зафиксировать единый источник конфигурации (`GameConfig`) и межмодульные контракты (`GameManager`, сигналы, интерфейс `Damageable`, структуры маршрутов и слотов строительства), чтобы все 6 последующих модулей подключались без циклических зависимостей и магических чисел.
3. Собрать изометрическую graybox-арену (`game.tscn`) 24 × 18 игровых единиц с читаемой композицией сверху: пол-паркет, границы, центральный игрушечный замок (`Base`, 100 HP), 3 норы (`A`, `B`, `C`) с точками маршрутов, выделенные слоты строительства, визуально обозначенная зона печи (`HeatZone`) и снежный шар Дроссельмейера (`SnowGlobe`).
4. Подготовить и проверить ранний **Web-экспорт (HTML5/WebGL)** + headless-тестовый раннер, чтобы на 1-м же этапе убедиться в работоспособности пайплайна сборки и тестов.

### Вне рамок этого модуля
- Логика сетки снега, сбора и таяния (`snow-grid`).
- Движение Щелкунчика, ком, снаряды и сабля (`player-snowball`).
- Строительство баррикад и льда (`defense-buildings`).
- Спавн и ИИ врагов/босса (`enemies-waves`, `boss-king`).
- Финальный HUD, туториал, аудио и 3D-модели из Blender (`ui-audio-release`).

---

## Tech Stack

- **Движок:** Godot `4.7.2-stable` (Windows 64-bit, `GL Compatibility` renderer)
- **Язык:** GDScript 2.0 (строгая типизация)
- **Физика:** проверить совместимость `Jolt Physics` с Web-экспортом; при любой несовместимости или раздувании WASM переключить `physics/3d/physics_engine` на `DEFAULT` (`GodotPhysics3D`)
- **Экспорт:** Web (HTML5/WebGL, single-threaded без `SharedArrayBuffer` для запуска на itch.io / GitHub Pages без спецзаголовков COOP/COEP) + Windows Desktop резерв
- **Инструменты проверки:** Godot console CLI (`--headless`) + `godot-mcp-toolkit` (уже подключён в проекте)

---

## Commands

Все команды запускаются из корня репозитория `c:\Users\lenovo\OneDrive\Desktop\githubprojects\THE-LAST-SNOW` (Windows PowerShell):

```powershell
# Переменная с путём к консольному бинарнику Godot 4.7.2
$GODOT = "C:\Users\lenovo\OneDrive\Desktop\godots\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe"

# Проверка синтаксиса и импорта проекта (headless)
& $GODOT --headless --path "the-last-snow" --quit

# Запуск всех headless-тестов (возвращает код 0 при успехе, != 0 при падении)
& $GODOT --headless --path "the-last-snow" --script "res://tests/run_tests.gd"

# Запуск основной игровой сцены локально
& $GODOT --path "the-last-snow" "res://scenes/game.tscn"

# Тестовый Web-экспорт (требует установленных export templates 4.7.2)
New-Item -ItemType Directory -Force -Path "builds/web" | Out-Null
& $GODOT --headless --path "the-last-snow" --export-release "Web" "../builds/web/index.html"

# Локальный HTTP-сервер для проверки Web-сборки в браузере
python -m http.server 8080 --directory "builds/web"
```

---

## Project Structure

Все игровые файлы находятся внутри `the-last-snow/`:

```text
the-last-snow/
├── project.godot                     # Настройки, InputMap, слои коллизий
├── export_presets.cfg                # Пресеты Web (single-thread) и Windows Desktop
├── scenes/
│   ├── game.tscn                     # Основная сцена арены (иерархия по GDD §16.3)
│   └── props/
│       └── base.tscn                 # Игрушечный замок (Base, 100 HP, graybox)
├── scripts/
│   ├── core/
│   │   ├── game_manager.gd           # Единый источник состояния сессии, таймер, сигналы
│   │   ├── game_events.gd            # (или сигналы в GameManager) — централизованный контракт
│   │   └── damageable.gd             # Константы группы и валидация контракта Damageable
│   ├── data/
│   │   └── game_config.gd            # Ресурс/класс GameConfig со всеми константами баланса и карты
│   └── world/
│       ├── base.gd                   # HP базы, take_damage(), reset(), сигналы
│       ├── arena_route.gd            # Описание маршрута A/B/C (spawn + упорядоченные waypoints)
│       ├── build_slot.gd             # Слот строительства (id, позиция, занятость, ссылка на постройку)
│       ├── heat_zone_marker.gd       # Зона печи (позиция, радиус, визуал-индикатор; таяние подключит snow-grid)
│       └── snow_globe_marker.gd      # Снежный шар (позиция, радиус безопасной зоны)
└── tests/
    ├── run_tests.gd                  # Лёгкий headless SceneTree-раннер (без сторонних аддонов)
    ├── test_assert.gd                # Хелперы утверждений (assert_eq, assert_true, assert_approx)
    └── test_arena_core.gd            # Юнит- и сцен-тесты для arena-core
```

*(Корневой `.gitignore` обновляется так, чтобы не коммитить `builds/` и `.godot/`.)*

---

## Boundary Contracts (Provider APIs)

Эти контракты определяются в `arena-core` и используются всеми последующими модулями:

### 1. Физические слои (`project.godot`)
| Бит | Имя слоя | Кто находится на слое |
|---:|---|---|
| 1 | `World` | Пол, границы комнаты, декор с коллизией |
| 2 | `Player` | `CharacterBody3D` Щелкунчика |
| 3 | `Enemies` | Пехотинец, Громила, Мышиный король |
| 4 | `Buildings` | Снежные баррикады |
| 5 | `Projectiles` | Запущенный снежный ком |
| 6 | `Zones` | Зоны взаимодействия (`Base`, `BuildSlot`, `HeatZone`, `IcePatch`) |

### 2. InputMap (`project.godot`)
- `move_up` (`W`, `Up`)
- `move_down` (`S`, `Down`)
- `move_left` (`A`, `Left`)
- `move_right` (`D`, `Right`)
- `snowball_toggle` (`E`)
- `primary_action` (`Mouse Left`)
- `cancel_action` (`Mouse Right`)
- `build_wall` (`1`)
- `build_ice` (`2`)
- `pause` (`Escape`)

### 3. `GameConfig` (`res://scripts/data/game_config.gd`)
Централизованный `Resource` (с безопасными значениями по умолчанию из GDD):
- Карта: `arena_size := Vector2(24.0, 18.0)`, `grid_columns := 48`, `grid_rows := 36`, `cell_size := 0.5`.
- Сессия: `base_max_hp := 100.0`, `night_time_limit_sec := 480.0` (8 минут активного геймплея).
- Экономика снега: `initial_snow := 300.0`, `snowball_max_mass := 100.0`, `snowball_min_launch_mass := 10.0`, `wall_cost := 25.0`, `wall_max_hp := 60.0`, `wall_return_ratio := 0.60`, `ice_cost := 15.0`, `projectile_return_ratio := 0.50`, `emergency_threshold := 20.0`, `emergency_target := 30.0`, `emergency_rate_per_sec := 5.0`.
- Скорости/лимиты: `player_base_speed := 4.5`, `max_walls := 4`, `max_ice_patches := 3`, `max_active_projectiles := 3`, `max_active_enemies := 28`.
- Палитра (`Color`): `COLOR_SNOW (#E5F1FA)`, `COLOR_ICE (#83B4D4)`, `COLOR_COAT (#A83B40)`, `COLOR_GOLD (#D4AC62)`, `COLOR_WOOD (#684733)`, `COLOR_SHADOW (#202B3B)`.

### 4. `GameManager` (`res://scripts/core/game_manager.gd`)
```gdscript
enum State {
	MAIN_MENU,
	PROLOGUE,
	TUTORIAL,
	WAVE_1,
	WAVE_2,
	WAVE_3,
	BOSS_INTRO,
	BOSS_FIGHT,
	EPILOGUE,
	VICTORY,
	DEFEAT,
	PAUSED,
}
```
Сигналы `GameManager`:
- `signal state_changed(previous_state: State, new_state: State)`
- `signal night_timer_updated(remaining_seconds: float, total_seconds: float)`
- `signal base_hp_changed(current: float, maximum: float)`
- `signal snow_mass_changed(current: float, maximum: float)`
- `signal wave_started(wave_index: int)`
- `signal wave_finished(wave_index: int)`
- `signal enemy_defeated(enemy_type: StringName)`
- `signal boss_crowns_changed(remaining: int)`
- `signal game_finished(won: bool, reason: StringName)`

Публичный API `GameManager`:
- `start_session(skip_intro: bool = false) -> void`
- `transition_to(new_state: State) -> void`
- `set_paused(paused: bool) -> void` — запоминает предыдущее активное состояние, ставит/снимает паузу без потери таймера.
- `is_gameplay_active() -> bool` — `true` в `TUTORIAL`, `WAVE_1`, `WAVE_2`, `WAVE_3`, `BOSS_FIGHT`.
- `is_timer_running() -> bool` — `true` только в `WAVE_1`, `WAVE_2`, `WAVE_3`, `BOSS_FIGHT` (не тикает в `TUTORIAL`, `PROLOGUE`, `BOSS_INTRO`, `PAUSED`).
- `finish_game(won: bool, reason: StringName) -> void` — **идемпотентно**: повторные вызовы в рамках одной сессии игнорируются; при `won == true` переход в `VICTORY`, при `won == false` в `DEFEAT`.
- `reset_session() -> void` — сбрасывает `is_finished`, `night_time_remaining`, `Base.reset()`, очищает динамические контейнеры (`Snowballs`, `Buildings`, `Enemies`).
- Причины завершения (`StringName`): `&"boss_defeated"`, `&"base_destroyed"`, `&"night_expired"`.

### 5. `Base` (`res://scripts/world/base.gd`)
- `max_hp: float = 100.0`, `current_hp: float = 100.0`
- `signal hp_changed(current: float, maximum: float)`
- `signal destroyed()`
- `take_damage(amount: float) -> void` — игнорирует `amount <= 0` и повторные вызовы при `current_hp <= 0`; зажимает `current_hp >= 0`; при достижении `0` ровно один раз испускает `destroyed`.
- `reset() -> void` — восстанавливает `current_hp = max_hp` и испускает `hp_changed`.

### 6. Контракт `Damageable` (`res://scripts/core/damageable.gd`)
- Группа: `const GROUP_DAMAGEABLE := &"damageable"`
- Любой враг/босс, добавленный в группу `&"damageable"`, обязан реализовать:
  - `func apply_snowball_hit(damage: float, impulse_dir: Vector3, projectile_mass: float, projectile_id: int) -> bool`
  - `func apply_sword_hit(damage: float) -> bool`

### 7. Арена `game.tscn`
- Иерархия строго по GDD §16.3: `World` (`Environment`, `DirectionalLight3D` — **один** источник теней, фиксированная ортографическая `Camera3D` под наклоном ~55°, охватывающая всю арену 24 × 18, `Floor` + статические границы, `Base` в центре `(0, 0, 0)`, `HeatZones/FurnaceZone` на восточной стороне, `SnowGlobe` на северной стороне, `Routes/RouteA`, `RouteB`, `RouteC` от трёх нор к замку, `BuildSlots` — 6–9 предварительно расставленных валидных площадок поперёк маршрутов), контейнеры `SnowGrid`, `Player`, `Snowballs`, `Buildings`, `Enemies`, менеджеры `GameManager`, `WaveManager`, `BuildingSystem`, `TutorialController`, `UI`.
- Все 3 маршрута (`RouteA`, `RouteB`, `RouteC`) заданы `Marker3D`-точками внутри `ArenaRoute` и имеют валидные, непустые траектории к `Base`.

---

## Code Style

- Строгая статическая типизация для переменных, параметров и возвращаемых значений (`var hp: float`, `func reset() -> void`).
- `class_name` в `PascalCase`, файлы и папки в `snake_case`, сигналы в `past_tense` (`base_hp_changed`), константы в `UPPER_SNAKE_CASE`.
- Никакого геймплейного баланса «зашитого» внутри UI; числа берутся из `GameConfig`.
- Пример эталонного кода (`scripts/world/base.gd`):

```gdscript
class_name CastleBase
extends Node3D

signal hp_changed(current: float, maximum: float)
signal destroyed()

@export var max_hp: float = 100.0

var current_hp: float = 100.0
var _is_destroyed: bool = false


func _ready() -> void:
	reset()


func take_damage(amount: float) -> void:
	if _is_destroyed or amount <= 0.0:
		return
	current_hp = maxf(0.0, current_hp - amount)
	hp_changed.emit(current_hp, max_hp)
	if current_hp <= 0.0:
		_is_destroyed = true
		destroyed.emit()


func reset() -> void:
	current_hp = max_hp
	_is_destroyed = false
	hp_changed.emit(current_hp, max_hp)
```

---

## Testing Strategy

- **Фреймворк:** встроенный zero-dependency раннер `res://tests/run_tests.gd` (наследуется от `SceneTree`, запускается через `Godot_v4.7.2-stable_win64_console.exe --headless --path the-last-snow --script res://tests/run_tests.gd`). Zero-dependency выбран намеренно, чтобы не тащить тяжёлые аддоны в Web-сборку и репозиторий.
- **Уровень 1 — Unit-тесты (`tests/test_arena_core.gd`):**
  - `GameConfig`: проверка размеров арены (`24×18`), согласованности `grid_columns * cell_size == arena_size.x` и `grid_rows * cell_size == arena_size.y`, положительных цен и коэффициентов возврата в `[0, 1]`.
  - `CastleBase`: уменьшение HP, игнорирование отрицательного/нулевого урона, ровно один сигнал `destroyed` при смертельном и повторном уроне, полный сброс через `reset()`.
  - `GameManager`: переходы состояний, идемпотентность `finish_game` (нельзя победить после поражения и наоборот), работа паузы с возвратом в исходное состояние, таймер ночи тикает только в активных волнах/боссе и вызывает поражение `&"night_expired"` на `0.0`, автоматическое поражение `&"base_destroyed"` по сигналу `Base.destroyed`, чистый `reset_session()`.
- **Уровень 2 — Scene / Integration тесты (`tests/test_arena_core.gd`):**
  - Загрузка `res://scenes/game.tscn` без ошибок.
  - Проверка наличия всех обязательных узлов иерархии, 3 маршрутов (`RouteA`, `RouteB`, `RouteC`) с ≥ 2 точками в каждом (последняя в радиусе атаки `Base`), ≥ 6 `BuildSlot`, `FurnaceZone`, `SnowGlobe`, фиксированной ортографической `Camera3D`, одного теневого `DirectionalLight3D`.
  - Проверка всех 10 действий `InputMap` и 6 именованных слоёв физики в `ProjectSettings`.
- **Уровень 3 — Визуальная и экспортная проверка:**
  - Запуск `game.tscn` через `godot-mcp-toolkit` + `runtime_screenshot` (вся арена 24×18, замок, 3 норы, печь, шар и слоты читаются сверху без обрезания).
  - Пробный Web-экспорт и проверка загрузки в браузере без ошибок консоли, размер ≤ 100 МБ.

---

## Boundaries

- **Always:**
  - Типизировать весь GDScript-код и запускать `tests/run_tests.gd` перед завершением каждой задачи.
  - Проверять отсутствие ошибок/варнингов парсера через `--headless --quit`.
  - Фиксировать все сторонние ассеты/лицензии (если появятся) в `README.md` / `LICENSES.md`.
  - Хранить баланс в `GameConfig`, а не размазывать константы по сценам.
- **Ask first:**
  - Изменение версии Godot или переключение физического движка (`Jolt Physics` → `GodotPhysics3D`), если Web-экспорт потребует этого.
  - Добавление любых сторонних плагинов/аддонов (кроме уже установленного `godot_mcp_toolkit`).
  - Изменение публичных сигнатур `GameManager`, `CastleBase` или контракта `Damageable` после утверждения спека.
- **Never:**
  - Редактировать `addons/godot_mcp_toolkit/` или коммитить `.godot/`, временные кеши и тяжёлые бинарники `builds/` в Git.
  - Удалять или ослаблять падающие тесты ради «зелёного» прогона.
  - Писать бизнес-логику волн, снега, игрока или врагов внутри `arena-core`.

---

## Success Criteria

Модуль `arena-core` считается завершённым, когда выполнены **все** условия:
1. `Godot_v4.7.2-stable_win64_console.exe --headless --path "the-last-snow" --quit` завершается с кодом `0` и без ошибок скриптов.
2. `Godot_v4.7.2-stable_win64_console.exe --headless --path "the-last-snow" --script "res://tests/run_tests.gd"` проходит 100% тестов `test_arena_core.gd` с кодом выхода `0`.
3. `res://scenes/game.tscn` открывается и запускается без ошибок, а на скриншоте камеры ортографически видна вся арена 24×18: замок в центре, 3 норы (`A`, `B`, `C`), 6–9 слотов строительства, зона печи и снежный шар.
4. `Base` теряет HP, ровно один раз сигналит `destroyed` на 0 HP, и `GameManager` ровно один раз переходит в `DEFEAT(&"base_destroyed")`; `reset_session()` полностью восстанавливает состояние.
5. Пресеты экспорта настроены в `export_presets.cfg`, тестовый Web-экспорт собирается (при установленных шаблонах 4.7.2) размером < 40 МБ и открывается в браузере без фатальных ошибок (либо зафиксирован и устранён конфликт Jolt/Web).

---

## Open Questions

1. **Export templates для Godot 4.7.2:** при проверке папки `%APPDATA%\Godot\export_templates` шаблоны для `4.7.2` сейчас не установлены. Готовы ли вы скачать шаблоны через Godot (`Editor → Manage Export Templates`) до шага проверки Web-экспорта в `arena-core`, или перенесём фактический запуск `--export-release "Web"` на момент, когда вы их докачаете?
2. **Физический движок для Web:** в `project.godot` сейчас включён `Jolt Physics`. Если на тесте Web-экспорта Jolt даст ошибку или заметно увеличит вес/нестабильность WASM, одобряете ли сразу переключение на стандартный `GodotPhysics3D` (наша игра аркадная, без ragdoll и сложной симуляции)?
