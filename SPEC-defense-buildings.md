# Spec: defense-buildings

**Module id:** `defense-buildings` (см. [CAPABILITY-MAP.md](./CAPABILITY-MAP.md))  
**Зависит от:** `arena-core` ([SPEC-arena-core.md](./SPEC-arena-core.md)), `snow-grid` ([SPEC-snow-grid.md](./SPEC-snow-grid.md)), `player-snowball` ([SPEC-player-snowball.md](./SPEC-player-snowball.md))  
**Источник дизайна:** [NUTCRACKER_THE_LAST_SNOW_GDD.md](./NUTCRACKER_THE_LAST_SNOW_GDD.md) (§6.4, §6.5, §7.1, §8.1, §8.2, §17.2, §18.2)

---

## Objective

Реализовать тактическое строительство из собранного снега (глаголы твиста **«строить»** и **«скользить»**):
1. **Режим строительства (`BuildingSystem`):** переключение клавишами `1` (снежная баррикада, `25` снега) и `2` (ледяная дорожка, `15` снега), отмена ПКМ / `Esc`, приоритет над запуском кома (`PlayerController.build_mode_active = true`), привязка курсора к ближайшему `BuildSlot` с полупрозрачным не-коллидирующим призраком (зелёный/голубой — валидно, красный — недопустимо).
2. **Атомарный расход снега:** запрет строительства при нехватке снега, занятом слоте, превышении лимита (`4` стены / `3` ледяных участка) или наложении на героя/врага (для стены); списание `SnowballController.consume_carried_mass(cost)` ровно один раз после успешного создания объекта.
3. **Снежная баррикада (`SnowWall`, `snow_wall.tscn`):** препятствие на слое `Buildings`, `60 HP`, `25` массы снега. Разрушение врагами возвращает `60%` **оставшейся** массы в `SnowGrid` (40% списывается в потери); таяние в `HeatZone` (`2 ед./с`) уменьшает массу и верхний предел HP пропорционально, а при обнулении массы стена исчезает (`0%` возврата) и освобождает слот.
4. **Ледяная дорожка (`IcePatch`):** закладывает в `SnowGrid` участок `SurfaceType.ICE` массой `15` (вытесняя прежний рыхлый снег на соседние клетки), автоматически отслеживает полное таяние своих клеток и освобождает слот.
5. **Единый учёт снега и чистый сброс:** масса всех активных стен учитывается в `SnowGlobe` (по GDD §6.5) и в формуле сохранения (`compute_conservation_error < 0.01`); `GameManager.reset_session()` полностью освобождает слоты и выключает режим строительства.

### Вне рамок этого модуля
- Деревянная пушка Фрица и ручное раскладывание снега (P1, после MVP).
- Поведение мышей при столкновении со стеной или входе на лёд (`enemies-waves`, `boss-king`).
- HUD-подсказки и кнопки строительства на экране (`ui-audio-release` — подписываются на сигналы `BuildingSystem`).

---

## Tech Stack

- **Движок:** Godot `4.7.2-stable` (`GL Compatibility`)
- **Язык:** GDScript 2.0 (строгая типизация, `preload(...)`)

---

## Commands

Из корня репозитория `c:\Users\lenovo\OneDrive\Desktop\githubprojects\THE-LAST-SNOW` (Windows PowerShell):

```powershell
$GODOT = "C:\Users\lenovo\OneDrive\Desktop\godots\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe"

# Проверка синтаксиса и загрузки проекта
& $GODOT --headless --path "the-last-snow" --quit

# Фокусный запуск тестов defense-buildings
& $GODOT --headless --path "the-last-snow" --script "res://tests/run_tests.gd" -- --filter=test_defense_buildings

# Полный прогон всех тестов
& $GODOT --headless --path "the-last-snow" --script "res://tests/run_tests.gd"
```

---

## Project Structure

Новые и изменяемые файлы внутри `the-last-snow/`:

```text
the-last-snow/
├── scenes/
│   ├── game.tscn                       # Подключение BuildingSystem к World/BuildSlots, Player, SnowGrid, Buildings
│   └── snow/
│       └── snow_wall.tscn              # StaticBody3D снежной баррикады (3 снежных блока, слой Buildings)
├── scripts/
│   ├── building/
│   │   └── building_system.gd          # Режим 1/2, валидация, призрак, атомарное строительство, учёт стен
│   └── snow/
│       ├── snow_wall.gd                # HP, take_damage(), apply_heat_melt(), возврат 60% снега при разрушении
│       └── ice_patch.gd                # Трекер ледяного участка на BuildSlot (освобождение слота после таяния)
└── tests/
    └── test_defense_buildings.gd       # Юнит- и интеграционные тесты defense-buildings
```

---

## Boundary Contracts (Provider APIs)

### 1. `SnowWall` (`res://scripts/snow/snow_wall.gd`, `class_name SnowWall extends StaticBody3D`)
- Группы: `&"snow_walls"`, `&"meltable"`.
- Физический слой: `LAYER_BUILDINGS` (бит 4).
- Сигналы:
  - `signal hp_changed(current: float, maximum: float)`
  - `signal wall_destroyed(wall: Node3D, returned_mass: float)`
  - `signal wall_melted(wall: Node3D)`
- Публичный API (для `enemies-waves`, `boss-king`, `HeatZone`, `BuildingSystem`):
  - `setup(snow_grid: Node, slot: Node, cfg: Resource = null) -> void`
  - `take_damage(amount: float) -> void` — снижает `current_hp`, при `<= 0` возвращает `current_mass * config.wall_return_ratio` (`60%`) в `SnowGrid.deposit_snow(...)`, записывает `40%` (+ возможный неразмещённый остаток) через `snow_grid.record_lost_snow(...)`, освобождает `slot.release()`, испускает `wall_destroyed` и удаляет узел.
  - `apply_heat_melt(delta_seconds: float) -> float` — тает `current_mass` со скоростью `config.melt_rate_wall` (`2.0 ед./с`); клампит `current_hp = minf(current_hp, max_hp * (current_mass / initial_mass))`; при `current_mass <= 0.001` освобождает слот, испускает `wall_melted` и удаляет узел (`0%` возврата снега).
  - `is_destroyed() -> bool`

### 2. `IcePatch` (`res://scripts/snow/ice_patch.gd`, `class_name IcePatch extends Node3D`)
- Группа: `&"ice_patches"`.
- Сигнал: `signal ice_melted(patch: Node3D)`
- Публичный API:
  - `setup(snow_grid: Node, slot: Node, radius: float, ice_mass: float) -> void` — вызывает `snow_grid.set_ice_patch(slot.global_position, radius, ice_mass)`, сохраняет `_owned_cells`, подписывается на `snow_grid.snow_cells_changed`.
  - При обнулении всех принадлежащих клеток (все стали `WOOD`) освобождает `slot.release()`, испускает `ice_melted` и удаляет узел.

### 3. `BuildingSystem` (`res://scripts/building/building_system.gd`, `class_name BuildingSystem extends Node3D`)
```gdscript
enum BuildType {
	NONE,
	WALL,
	ICE,
}

signal build_mode_changed(mode: BuildType)
signal structure_built(build_type: BuildType, slot: Node, structure: Node3D)
signal build_rejected(reason: StringName)
```
Причины отказа (`StringName`): `&"inactive_state"`, `&"invalid_slot"`, `&"slot_occupied"`, `&"limit_reached"`, `&"blocked_by_actor"`, `&"insufficient_snow"`.

Публичные методы:
- `set_build_mode(mode: BuildType) -> void` — обновляет режим, синхронизирует `player.build_mode_active = (mode != BuildType.NONE)`, показывает/скрывает `GhostPreview`, испускает `build_mode_changed`.
- `validate_placement(build_type: BuildType, slot: Node) -> StringName` — возвращает `&""` (валидно) или код причины отказа.
- `try_build_at_slot(build_type: BuildType, slot: Node) -> Node3D` — атомарно проверяет `validate_placement`, создаёт `SnowWall` или `IcePatch`, занимает слот, списывает цену ровно один раз через `snowball.consume_carried_mass(cost)`, возвращает созданный узел (или `null` при отказе, испуская `build_rejected`).
- `get_active_wall_count() -> int` / `get_active_ice_count() -> int`
- `get_total_wall_snow() -> float` — сумма `current_mass` активных стен (добавляется к `SnowGlobe.external_recoverable_snow_provider`).
- `reset() -> void` — выходит из режима строительства, очищает постройки и освобождает все `BuildSlot` в `World/BuildSlots`.

---

## Code Style

- Строгая статическая типизация, `preload(...)`, атомарный порядок в `try_build_at_slot`: **validate → consume → instantiate & occupy** (если списание не прошло — ничего не создаётся; если `validate` не прошёл — снег не списывается).

```gdscript
func try_build_at_slot(build_type: BuildType, slot: Node) -> Node3D:
	var reason := validate_placement(build_type, slot)
	if not reason.is_empty():
		build_rejected.emit(reason)
		return null
	var cost := _get_cost(build_type)
	if not bool(_snowball.call("consume_carried_mass", cost)):
		build_rejected.emit(&"insufficient_snow")
		return null
	return _spawn_structure(build_type, slot, cost)
```

---

## Testing Strategy

- **Фреймворк:** `res://tests/run_tests.gd`, новый набор `res://tests/test_defense_buildings.gd`.
- **Unit-тесты:**
  1. `SnowWall` урон и разрушение: снижение HP, при разрушении врагами возвращается ровно `60%` оставшейся массы в `SnowGrid`, `40%` записывается в потери, слот освобождается, инвариант сохранения `< 0.01`.
  2. `SnowWall` таяние в `HeatZone`: тает по `2 ед./с`, HP клампится под оставшуюся массу (не выше `60 * (mass / 25)`), при полном таянии `0%` снега возвращается на пол, слот освобождается, сохранение `< 0.01`; при частичном таянии + последующем разрушении врагами возвращается `60%` именно от *оставшейся* массы!
  3. `IcePatch`: создаёт `SurfaceType.ICE` в `SnowGrid` (вытесняя рыхлый снег), при полном таянии клеток в `HeatZone` автоматически освобождает слот и уменьшает счётчик активных участков.
  4. `BuildingSystem` валидация и атомарность: отказ при нехватке снега (`&"insufficient_snow"`), занятом слоте (`&"slot_occupied"`), перекрытии игроком/врагом (`&"blocked_by_actor"`), достижении лимита `4` стены / `3` льда (`&"limit_reached"`) — снег ни разу не списывается при отказе; успешное строительство списывает ровно `25` / `15` один раз и синхронизирует `player.build_mode_active`.
- **Интеграционный + визуальный тест:**
  - Загрузка `game.tscn`: `BuildingSystem` подключён к 8 слотам, игроку, `SnowGrid`, `SnowGlobe` и `GameManager`; строительство стены + льда на слотах, `reset_session()` освобождает все слоты и возвращает `300.0` снега.
  - Рендер-снимок 1280×720 тестовой сцены со стеной на `Slot_C2` и льдом на `Slot_C1` подтверждает чёткое визуальное различие снежной баррикады и голубой ледяной дорожки.

---

## Boundaries

- **Always:**
  - TDD (RED → GREEN), прогон полного набора тестов всех 4 модулей (`EXIT=0`).
  - Проверять инвариант сохранения (`< 0.01`) для всех сценариев: постройка, частичное таяние + разрушение, полное таяние, лёд.
- **Ask first:**
  - Изменение цен (`25` / `15`), HP стены (`60`) или лимитов (`4` стены / `3` льда).
- **Never:**
  - Списывать снег при невалидной позиции или отказе строительства.
  - Оставлять «призрак» превью с активным коллайдером.

---

## Success Criteria

1. Все тесты (`test_arena_core`, `test_snow_grid`, `test_player_snowball`, `test_defense_buildings`) проходят в `--headless` с `EXIT=0` без ошибок/варнингов.
2. Атомарность строительства и возврат `60%` от *оставшейся* массы разрушенной стены / `0%` при таянии подтверждены тестами с погрешностью инварианта `< 0.01`.
3. `BuildingSystem` корректно перехватывает `LMB` в режиме строительства (`1`/`2`), отменяет режим по `RMB`/`Esc`, показывает цветной призрак без коллизии и полностью сбрасывается при `GameManager.reset_session()`.
4. Живой рендер-снимок подтверждает читаемые 3D-баррикаду и глянцевую ледяную дорожку на слотах арены.

---

## Open Questions

1. **Поведение режима строительства после постановки одной постройки:** после успешной постройки стены/льда автоматически выходить из режима строительства в `NONE` (чтобы игрок мог сразу катать/запускать следующий ком без лишнего нажатия `ПКМ`), или оставаться в режиме строительства, пока есть снег? *(Рекомендую авто-выход в `NONE` — меньше случайных двойных трат и быстрее ритм экшена!)*
2. **Ориентация снежной баррикады на слоте:** поворачивать баррикаду автоматически перпендикулярно линии «слот → замок» (чтобы на диагональных маршрутах `A` и `B` стена стояла ровно поперёк дороги, как в GDD §8.1)? *(Рекомендую да — сразу читается визуально и перекрывает коридор!)*
