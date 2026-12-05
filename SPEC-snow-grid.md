# Spec: snow-grid

**Module id:** `snow-grid` (см. [CAPABILITY-MAP.md](./CAPABILITY-MAP.md))  
**Зависит от:** `arena-core` ([SPEC-arena-core.md](./SPEC-arena-core.md))  
**Источник дизайна:** [NUTCRACKER_THE_LAST_SNOW_GDD.md](./NUTCRACKER_THE_LAST_SNOW_GDD.md) (§5, §6, §14, §17.1, §18.2)

---

## Objective

Реализовать сердце игровой дилеммы **NUTCRACKER: THE LAST SNOW** — физически присутствующий на полу арены ограниченный снег, управляемый через быструю 2D-сетку:
1. **Сетка `SnowGrid` (48 × 36, шаг 0.5):** хранит плоские массивы количества снега, типа поверхности (`WOOD`, `SNOW`, `ICE`) и массы льда на арене 24 × 18; стартово раскладывает ровно `300.0` ед. снега по маршрутам `A/B/C` и боковым сугробам, оставляя зону печи и занятые препятствиями клетки свободными.
2. **Единое API ресурса:** сбор (`collect_snow`), возврат/рассыпание с переливом по соседям (`deposit_snow`), установка ледяного участка (`set_ice_patch`), таяние (`melt_snow`), чтение поверхности и модификатора скорости мышей (`get_surface_at`, `get_speed_modifier_at` — от `1.0` на дереве до `0.45` в глубоком снегу).
3. **Строгий инвариант сохранения ресурса:** снег никогда не уходит в минус, не дублируется и не исчезает при полном коме; все категории (пол, лёд, таяние, генерация, внешние объекты) сходятся с формулой GDD §18.2.
4. **Дискретное таяние (`HeatZone`) и аварийное восполнение (`SnowGlobe`):** печь растапливает снег, лёд и внешние объекты группы `&"meltable"` 4 раза/с; снежный шар восполняет снег со скоростью `5 ед./с` только когда суммарный доступный снег падает ниже `20 ед.`, до `30 ед.` (гистерезис против фарма и защита от тупика).
5. **Оптимизированный WebGL-визуал:** два `MultiMeshInstance3D` (матовые снежные плитки с масштабом по глубине + глянцевые голубые ледяные плитки) с обновлением только изменившихся индексов — 2 draw call на всю карту, ноль `CollisionShape3D` на клетках снега.

### Вне рамок этого модуля
- Катание, перенос и запуск кома игроком (`player-snowball`).
- UI-режим строительства и снежные баррикады (`defense-buildings`).
- Движение мышей по сетке (`enemies-waves`).

---

## Tech Stack

- **Движок:** Godot `4.7.2-stable` (`GL Compatibility`)
- **Язык:** GDScript 2.0 (строгая типизация, плоские `PackedFloat32Array` / `PackedByteArray`)
- **Рендеринг:** `MultiMeshInstance3D` (инстансинг без динамических коллайдеров)

---

## Commands

Из корня репозитория `c:\Users\lenovo\OneDrive\Desktop\githubprojects\THE-LAST-SNOW` (Windows PowerShell):

```powershell
$GODOT = "C:\Users\lenovo\OneDrive\Desktop\godots\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe"

# Проверка синтаксиса и загрузки проекта
& $GODOT --headless --path "the-last-snow" --quit

# Фокусный запуск только тестов snow-grid
& $GODOT --headless --path "the-last-snow" --script "res://tests/run_tests.gd" -- --filter=test_snow_grid

# Полный прогон всех тестов (arena-core + snow-grid)
& $GODOT --headless --path "the-last-snow" --script "res://tests/run_tests.gd"
```

---

## Project Structure

Новые и изменяемые файлы внутри `the-last-snow/`:

```text
the-last-snow/
├── scripts/
│   ├── data/
│   │   └── game_config.gd            # + snow_cell_capacity (0.75) и параметры тика
│   ├── snow/
│   │   └── snow_grid.gd              # SnowGrid (данные, API, инвариант, MultiMesh)
│   └── world/
│       ├── heat_zone.gd              # Расширяет/заменяет heat_zone_marker.gd: дискретное таяние + контракт "meltable"
│       └── snow_globe.gd             # Расширяет/заменяет snow_globe_marker.gd: аварийный сугроб (20 -> 30 ед.)
├── scenes/
│   └── game.tscn                     # Подключение SnowGrid, HeatZone и SnowGlobe в дереве World
└── tests/
    └── test_snow_grid.gd             # Юнит- и интеграционные тесты snow-grid
```

---

## Boundary Contracts (Provider APIs)

### 1. `SnowGrid` (`res://scripts/snow/snow_grid.gd`, `class_name SnowGrid extends Node3D`)

```gdscript
enum SurfaceType {
	WOOD = 0,
	SNOW = 1,
	ICE = 2,
}

signal snow_cells_changed(indices: PackedInt32Array)
signal snow_totals_changed(floor_snow: float, ice_mass: float)
```

Публичные методы:
- `configure(cfg: Resource) -> void` — применяет `GameConfig` (`arena_size`, `grid_columns`, `grid_rows`, `cell_size`, `initial_snow`, `snow_cell_capacity`).
- `reset_grid(blocked_circles: Array[Dictionary] = [], route_polylines: Array[PackedVector3Array] = [], heat_circles: Array[Dictionary] = []) -> void` — сбрасывает сетку, помечает заблокированные зоны (замок, норы, ёлка, печь), раскладывает ровно `config.initial_snow` (`300.0`) по маршрутам и боковым сугробам (вне печи и заблокированных клеток), обнуляет счётчики `total_generated_snow / total_melted_snow / total_lost_snow`, полностью обновляет MultiMesh.
- `world_to_cell(world_pos: Vector3) -> Vector2i` — клампит в `[0..cols-1, 0..rows-1]`.
- `cell_to_world(cell: Vector2i) -> Vector3` — мировой центр клетки на `y = 0.0`.
- `is_valid_cell(cell: Vector2i) -> bool`
- `get_snow_at_cell(cell: Vector2i) -> float`
- `get_depth(cell: Vector2i) -> float` — `clampf(snow / cell_capacity, 0.0, 1.0)` (для `ICE`/`WOOD` всегда `0.0`).
- `get_surface_at(world_pos: Vector3) -> SurfaceType`
- `get_speed_modifier_at(world_pos: Vector3) -> float` — на `SNOW`: `lerpf(1.0, config.mouse_snow_min_speed_ratio, get_depth(cell))` (`0.45` в глубоком снегу); на `WOOD` и `ICE`: `1.0`.
- `collect_snow(world_pos: Vector3, radius: float, max_amount: float) -> float` — собирает только с `SNOW`-клеток (игнорирует `ICE` и `WOOD`), не превышает `max_amount`, переводит опустевшие клетки в `WOOD`, обновляет только грязные индексы MultiMesh, испускает `snow_cells_changed`.
- `deposit_snow(world_pos: Vector3, amount: float, max_spread_radius: float = 5.0) -> float` — раскладывает снег в ближайшие незаблокированные не-`ICE` клетки, расширяясь кольцами при переполнении клетки (`cell_capacity`); возвращает фактически уложенный объём.
- `set_ice_patch(world_pos: Vector3, radius: float, ice_mass_total: float) -> PackedInt32Array` — переводит незаблокированные клетки в `ICE` с распределённой массой `ice_mass_total`. Если на клетках уже лежал рыхлый снег, он аккуратно переносится в соседние клетки через `deposit_snow`, чтобы не нарушать инвариант сохранения.
- `melt_snow(world_pos: Vector3, radius: float, amount_per_cell: float) -> float` — тает `SNOW` и `ICE` в радиусе; `SNOW <= 0` → `WOOD`, `ICE <= 0` → `WOOD` (не рыхлый снег!). Никогда не даёт отрицательных значений; прибавляет фактически растаявшее к `total_melted_snow`.
- Бухгалтерия и инвариант:
  - `get_total_floor_snow() -> float`
  - `get_total_ice_mass() -> float`
  - `get_total_melted_snow() -> float`
  - `get_total_generated_snow() -> float`
  - `get_total_lost_snow() -> float`
  - `record_generated_snow(amount: float) -> void`
  - `record_melted_external(amount: float) -> void`
  - `record_lost_snow(amount: float) -> void`
  - `compute_conservation_error(held_snow: float, dropped_snow: float, projectile_snow: float, wall_snow: float) -> float`

### 2. Контракт `Meltable` для `HeatZone`
- Любой внешний объект (ком, снежная баррикада), добавленный в группу `&"meltable"`, реализует:
  - `func apply_heat_melt(delta_seconds: float) -> float` (возвращает фактически растаявшую массу, которую `HeatZone` регистрирует через `snow_grid.record_melted_external(melted)`).
- `HeatZone` (`scripts/world/heat_zone.gd`) наследует `HeatZoneMarker`, тикает с шагом `0.25 с` (4 раза/с) только при `GameManager.is_gameplay_active()`, вызывает `snow_grid.melt_snow(...)` и обходит объекты в группе `&"meltable"`, попадающие в `contains_world_point(...)`.

### 3. `SnowGlobe` (`scripts/world/snow_globe.gd`)
- Наследует `SnowGlobeMarker`, тикает с шагом `0.25 с` при `GameManager.is_gameplay_active()`.
- Принимает опциональный `Callable` (`external_recoverable_snow_provider`) для учёта снега в руках/снарядах/стенах (по умолчанию `0.0`).
- Гистерезис: если `floor_snow + external < config.emergency_threshold` (`20.0`), включает `_refilling = true` и добавляет `min(config.emergency_rate_per_sec * dt, config.emergency_target - total)` через `snow_grid.deposit_snow(global_position, ...)` + `snow_grid.record_generated_snow(added)`; как только `total >= config.emergency_target` (`30.0`), выключает `_refilling = false`.

---

## Code Style

- Строгая типизация, `preload(...)` для зависимых скриптов (чтобы headless-тесты не зависели от кеша редактора), плоские массивы без выделения лишних объектов внутри горячих циклов.
- Пример фрагмента `SnowGrid`:

```gdscript
func get_speed_modifier_at(world_pos: Vector3) -> float:
	var cell := world_to_cell(world_pos)
	var idx := _cell_to_index(cell)
	if _surface_type[idx] != SurfaceType.SNOW:
		return 1.0
	var depth := clampf(_snow_amount[idx] / _cell_capacity, 0.0, 1.0)
	return lerpf(1.0, _mouse_min_speed_ratio, depth)
```

---

## Testing Strategy

- **Фреймворк:** существующий headless-раннер `res://tests/run_tests.gd`, новый набор `res://tests/test_snow_grid.gd`.
- **Unit-тесты (`tests/test_snow_grid.gd`):**
  1. Координаты: `world_to_cell` / `cell_to_world` по углам арены `(-12, -9)`, `(0, 0)`, `(12, 9)` и за границами (клампинг).
  2. Стартовая раскладка: после `reset_grid()` сумма `get_total_floor_snow()` равна `300.0 ± 0.05`, клетки внутри замка и печи имеют `0.0` снега, на всех 3 маршрутах `A/B/C` присутствует снег.
  3. Скорость мышей: глубокий снег даёт `0.45`, половина глубины `~0.725`, чистое дерево и лёд дают `1.0`.
  4. Сбор снега: `collect_snow` уменьшает клетки ровно на возвращённое значение, переводит опустевшие в `WOOD`, при `max_amount == 0` не снимает ни капли (полный ком не уничтожает снег), игнорирует `ICE`.
  5. Рассыпание и перелив: `deposit_snow` с большим объёмом (например, `20.0` в одну точку при `cell_capacity = 0.75`) раскладывает все `20.0` по соседним клеткам без потерь и не перезаписывает `ICE` или заблокированные клетки.
  6. Лёд и таяние: `set_ice_patch` переносит существующий рыхлый снег на соседей; `melt_snow` уменьшает `SNOW` и `ICE`, никогда не уходит `< 0`, растаявший лёд становится `WOOD` (не `SNOW`).
  7. Инвариант сохранения (GDD §18.2): сквозной сценарий *start(300) → collect → deposit → set_ice → melt → emergency_refill* даёт `compute_conservation_error(...) < 0.01`.
  8. `HeatZone` и `SnowGlobe`: `HeatZone` тает только при активном геймплее и вызывает `apply_heat_melt` у объекта в группе `&"meltable"`; `SnowGlobe` срабатывает при `< 20`, доводит до `30`, и НЕ срабатывает при `25` без повторного падения ниже `20` (анти-фарм).
- **Интеграционный + визуальный тест:**
  - `game.tscn` запускается с живым `SnowGrid`, `HeatZone` и `SnowGlobe`; `GameManager.reset_session()` переинициализирует снег до `300.0`.
  - Живой 1280×720 рендер-снимок `game.tscn` подтверждает видимые белые сугробы на маршрутах A/B/C и боковых зонах, чистый тёплый паркет вокруг печи и замка.

---

## Boundaries

- **Always:**
  - Следовать TDD (RED → GREEN) и прогонять полный набор (`test_arena_core` + `test_snow_grid`).
  - Проверять инвариант сохранения ресурса после каждой операции со снегом.
  - Обновлять только изменившиеся индексы `MultiMeshInstance3D`.
- **Ask first:**
  - Изменение разрешения сетки (`48 × 36`) или стартового бюджета снега (`300.0`).
  - Добавление тяжёлых шейдеров/частиц, способных просадить WebGL ниже 30 FPS.
- **Never:**
  - Создавать `CollisionShape3D` или отдельные `MeshInstance3D` на каждую клетку сетки.
  - Допускать отрицательный снег или молчаливое исчезновение ресурса.
  - Завязывать `SnowGrid` напрямую на скрипты игрока, врагов или постройки.

---

## Success Criteria

1. Все тесты `test_arena_core.gd` и `test_snow_grid.gd` проходят в `--headless` с `EXIT=0` и нулём ошибок/варнингов.
2. Инвариант сохранения снега держится с погрешностью `< 0.01` на полном сценарии (сбор, перелив, лёд, таяние, аварийное восполнение).
3. `SnowGrid` визуально отображает сугробы через `MultiMeshInstance3D` (2 draw call на всю сетку), а на рендер-снимке `game.tscn` чётко различимы глубокий снег, открытый деревянный паркет и чистая зона у печи.
4. `HeatZone` дискретно растапливает снег и `&"meltable"`-объекты, `SnowGlobe` спасает от тупика (`< 20 → 30`) без возможности бесконечного фарма.

---

## Open Questions

1. **Вместимость одной клетки `snow_cell_capacity`:** по расчёту для сетки `48 × 36` (шаг `0.5`) значение **`0.75` ед./клетку** даёт ~400–520 заснеженных клеток из `300 ед.` (сугробы на всех 3 маршрутах + 2 боковых сугроба, 1–2 сек катания на баррикаду 25 ед., 3–4 сек на средний ком 50 ед.). Подходит ли `0.75` как стартовое значение в `GameConfig`?
2. **Поведение при постановке льда поверх рыхлого снега:** в спеке заложено вытеснение существующего снега на соседние клетки через `deposit_snow` (чтобы игрок не «сжигал» случайно ресурс карты и инвариант был 100% честным). Оставляем так?
