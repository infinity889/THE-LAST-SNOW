# Spec: player-snowball

**Module id:** `player-snowball` (см. [CAPABILITY-MAP.md](./CAPABILITY-MAP.md))  
**Зависит от:** `arena-core` ([SPEC-arena-core.md](./SPEC-arena-core.md)), `snow-grid` ([SPEC-snow-grid.md](./SPEC-snow-grid.md))  
**Источник дизайна:** [NUTCRACKER_THE_LAST_SNOW_GDD.md](./NUTCRACKER_THE_LAST_SNOW_GDD.md) (§4.1, §6.3, §7, §8.2, §10.2, §14.1, §17.4, §18.2)

---

## Objective

Реализовать прямое управление Щелкунчиком и центральную физико-аркадную механику снежного кома:
1. **Управление Щелкунчиком (`PlayerController`, `nutcracker.tscn`):** плавное движение на `WASD`/стрелках по плоскости арены, прицеливание курсором мыши на пол `Y=0`, отсутствие замедления от рыхлого снега без кома (P0), лёгкая инерция `~0.25 с` на льду (`SnowGrid.SurfaceType.ICE`), читаемый стилизованный graybox-силуэт деревянной игрушки (мундир `#A83B40`, золото `#D4AC62`, белая повязка на челюсти).
2. **Жизненный цикл кома (`SnowballController`):** `NONE → ROLLING ↔ DROPPED`, `ROLLING → LAUNCHED`, `ROLLING → CONSUMED` (для строительства), `ROLLING/DROPPED → MELTED → NONE`. Строго **один** незапущенный ком на карте (нельзя создать второй, пока первый оставлен на полу).
3. **Формулы GDD §7.3:** рост диаметра (`0.35 + 1.65 * sqrt(mass/100)`), замедление героя (`base_speed / (1 + mass * 0.014)`), урон запуска (`round(mass * 1.5)`), сбор снега ~12 раз/с при движении с остановкой на капе `100.0`.
4. **Снаряд (`SnowProjectile`):** запуск по ЛКМ в сторону курсора (при массе `>= 10.0`, лимит `3` активных снаряда), swept-проверка столкновений вдоль отрезка движения `[prev_pos, next_pos]` (быстрый ком не пролетает сквозь мышей), **максимум один удар** по каждой цели (`Damageable`), постепенная потеря массы на пробитии и рассеивание `50%` остатка обратно в `SnowGrid` при остановке — с сохранением инварианта `< 0.01`.
5. **Удар саблей в финале:** разблокируемый `unlock_sword(true)` ближний взмах по ЛКМ (когда ком не в руках и не активен режим строительства), наносящий удар по `Damageable.apply_sword_hit(...)`.

### Вне рамок этого модуля
- Режим строительства баррикад и льда (`defense-buildings` — потребляет API `SnowballController.consume_carried_mass()` и флаг приоритета ввода).
- ИИ врагов и босса (`enemies-waves`, `boss-king` — реализуют `Damageable`).
- HUD-шкалы и туториал (`ui-audio-release` — подписываются на сигналы).

---

## Tech Stack

- **Движок:** Godot `4.7.2-stable` (`GL Compatibility`)
- **Язык:** GDScript 2.0 (строгая типизация, аркадная кинематика на `CharacterBody3D` + геометрический sweep для снарядов, без тяжелых `RigidBody3D`)

---

## Commands

Из корня репозитория `c:\Users\lenovo\OneDrive\Desktop\githubprojects\THE-LAST-SNOW` (Windows PowerShell):

```powershell
$GODOT = "C:\Users\lenovo\OneDrive\Desktop\godots\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe"

# Проверка синтаксиса и загрузки проекта
& $GODOT --headless --path "the-last-snow" --quit

# Фокусный запуск тестов player-snowball
& $GODOT --headless --path "the-last-snow" --script "res://tests/run_tests.gd" -- --filter=test_player_snowball

# Полный прогон всех тестов (arena-core + snow-grid + player-snowball)
& $GODOT --headless --path "the-last-snow" --script "res://tests/run_tests.gd"
```

---

## Project Structure

Новые и изменяемые файлы внутри `the-last-snow/`:

```text
the-last-snow/
├── scenes/
│   ├── game.tscn                         # Инстанс Nutcracker в Player, связь SnowGlobe с recoverable snow
│   ├── player/
│   │   └── nutcracker.tscn               # CharacterBody3D Щелкунчика + визуал кома + сабля
│   └── snow/
│       └── snow_projectile.tscn          # Снаряд запущенного кома
├── scripts/
│   ├── player/
│   │   └── player_controller.gd          # Движение WASD, инерция льда, прицел, ввод E/LMB, сабля
│   └── snow/
│       ├── snowball_controller.gd        # Формулы массы, состояние NONE/ROLLING/DROPPED, сбор, таяние, расход
│       └── snow_projectile.gd            # Полёт, swept-коллизия с Damageable, пробитие, рассеивание 50%
└── tests/
    └── test_player_snowball.gd           # Юнит- и интеграционные тесты player-snowball
```

---

## Boundary Contracts (Provider APIs)

### 1. Формулы и состояние `SnowballController` (`res://scripts/snow/snowball_controller.gd`)

```gdscript
enum BallState {
	NONE,
	ROLLING,
	DROPPED,
}

signal mass_changed(current: float, maximum: float)
signal state_changed(new_state: BallState)
signal projectile_launched(projectile: Node3D, mass: float)
```

Статические формулы (GDD §7.3):
- `static func compute_player_speed(base_speed: float, mass: float) -> float` → `base_speed / (1.0 + clampf(mass, 0.0, 100.0) * 0.014)`
- `static func compute_ball_diameter(mass: float) -> float` → `0.35 + 1.65 * sqrt(clampf(mass, 0.0, 100.0) / 100.0)`
- `static func compute_launch_damage(mass: float) -> float` → `roundf(clampf(mass, 0.0, 100.0) * 1.5)`

Публичные методы (контракт для `defense-buildings`, `SnowGlobe`, `GameManager`, `HUD`):
- `toggle_snowball(hero_pos: Vector3, hero_forward: Vector3) -> void` — реализует правило одного незапущенного кома:
  - `NONE → ROLLING` (масса `0.0`);
  - `ROLLING → DROPPED` (если `mass > 0.0`, оставляет видимый тающий ком в точке перед героем), либо `ROLLING → NONE` (если `mass <= 0.0`);
  - `DROPPED → ROLLING` (только если герой в радиусе подбора `<= 2.2` от оставленного кома; иначе ничего не делает).
- `step_rolling_collection(hero_pos: Vector3, hero_forward: Vector3, moved_distance: float, delta: float) -> float` — при `ROLLING` и движении собирает снег из `SnowGrid` перед героем с учётом оставшейся вместимости `max_mass - mass`.
- `get_carried_mass() -> float` — возвращает массу активного кома (`0.0`, если состояние не `ROLLING`).
- `consume_carried_mass(amount: float) -> bool` — атомарное списание для `BuildingSystem`: проверяет `state == ROLLING` и `mass >= amount - 0.001`; вычитает ровно один раз; если остаток `<= 0.001`, обнуляет и переводит в `NONE`.
- `can_launch() -> bool` — `state == ROLLING`, `mass >= config.snowball_min_launch_mass` (`10.0`), число активных `SnowProjectile` `< config.max_active_projectiles` (`3`).
- `launch(origin: Vector3, direction: Vector3) -> Node3D` — создаёт `SnowProjectile` в контейнере `Snowballs`, передаёт ему полную массу кома, сбрасывает контроллер в `NONE` (`mass = 0.0`), возвращает снаряд (или `null`, если `not can_launch()`).
- `apply_heat_melt(delta_seconds: float) -> float` — реализация контракта `&"meltable"` (ставка `config.melt_rate_snowball = 4.0 ед./с` для `ROLLING` и `DROPPED`); при достижении `0.0` переводит в `NONE`.
- `get_total_recoverable_snow() -> float` — `carried_or_dropped_mass + sum(active_projectiles.current_mass)` (передаётся в `SnowGlobe.external_recoverable_snow_provider`).
- `reset() -> void` — сбрасывает ком в `NONE`, массу в `0.0`, убирает `DROPPED`-визуал.

### 2. `SnowProjectile` (`res://scripts/snow/snow_projectile.gd`)
- Параметры запуска: `speed = 10.5`, `max_lifetime = 2.2`, `hit_mass_loss_ratio = 0.18` (минимум `6.0` ед. на попадание), остановка при `mass < 4.0`, истечении времени или столкновении с границей/препятствием.
- Swept-проверка: на каждом шаге `step_motion(delta)` проверяет отрезок `[prev_pos, next_pos]` против всех узлов в `Damageable.GROUP_DAMAGEABLE` (дистанция до отрезка `<= ball_radius + target_radius`), гарантируя **не более 1 попадания на цель** (`_hit_instance_ids`).
- При остановке: возвращает `mass * config.projectile_return_ratio` (`50%`) через `snow_grid.deposit_snow(...)`, а невозвращённую часть (+ возможный остаток переполнения) списывает через `snow_grid.record_lost_snow(...)`.
- Сигналы: `signal hit_target(target: Node, damage: float, combo_count: int)`, `signal scattered(position: Vector3, returned_mass: float)`.

### 3. `PlayerController` (`res://scripts/player/player_controller.gd`)
- Свойство `var build_mode_active: bool = false` — при `true` ЛКМ игнорируется контроллером игрока (приоритет у `BuildingSystem`, GDD §7.1).
- `unlock_sword(unlocked: bool) -> void` / `try_sword_strike(aim_dir: Vector3) -> int` (возвращает число поражённых целей в секторе `range = 2.6`, полуугол `55°`, `cooldown = 0.55 с`, `damage = 1.0`).
- `reset_to_spawn() -> void` — возвращает Щелкунчика на стартовую точку `(0.0, 0.0, 2.4)` перед замком, сбрасывает скорость, инерцию льда, `sword_unlocked = false` и `SnowballController.reset()`.
- Сигналы: `signal sword_swung(hits: int)`, `signal player_moved(distance: float)` (для шагов туториала).

---

## Code Style

- Строгая статическая типизация, `preload(...)` для зависимых скриптов, детерминированные методы шага (`step_motion(delta)`, `step_rolling_collection(...)`) для чистого headless-тестирования без привязки к частоте кадров.
- Пример формул (`scripts/snow/snowball_controller.gd`):

```gdscript
static func compute_player_speed(base_speed: float, mass: float) -> float:
	var clamped := clampf(mass, 0.0, 100.0)
	return base_speed / (1.0 + clamped * 0.014)


static func compute_ball_diameter(mass: float) -> float:
	var clamped := clampf(mass, 0.0, 100.0)
	return 0.35 + 1.65 * sqrt(clamped / 100.0)


static func compute_launch_damage(mass: float) -> float:
	return roundf(clampf(mass, 0.0, 100.0) * 1.5)
```

---

## Testing Strategy

- **Фреймворк:** `res://tests/run_tests.gd`, новый набор `res://tests/test_player_snowball.gd`.
- **Unit-тесты:**
  1. Формулы GDD §7.3: сверка всех 5 строк таблицы (`mass = 10, 25, 50, 75, 100`) по скорости героя, диаметру и урону.
  2. Жизненный цикл и правило одного кома: `NONE → ROLLING → DROPPED`, запрет подбора/создания нового кома вдали от оставленного, подбор в радиусе `<= 2.2`, отмена пустого кома (`mass == 0`) возвращает в `NONE`.
  3. Сбор и кап: катание над сугробом собирает снег в `SnowballController`, на капе `100.0` дополнительный снег с пола не исчезает; атомарный `consume_carried_mass` списывает ровно 1 раз и переводит в `NONE` при нулевом остатке.
  4. Запуск, лимит снарядов (`3`) и swept-коллизия: быстрый снаряд за 1 шаг (`delta = 0.25`) попадает в `FakeDamageable` на середине пути (не пролетает сквозь), наносит урон **строго 1 раз** одной цели, поражает 2 цели подряд (комбо = 2), снижает массу и при остановке рассеивает `50%` обратно в `SnowGrid` с ошибкой сохранения `< 0.01`.
  5. Таяние кома в `HeatZone`: `ROLLING` и `DROPPED` ком тает со скоростью `4 ед./с`, при обнулении переходит в `NONE`, сохранение снега `< 0.01`.
  6. Сабля и приоритет ввода: без `unlock_sword(true)` удар не срабатывает; после разблокировки попадает по цели в конусе перед героем, не попадает по цели за спиной, уважает кулдаун `0.55 с`; при `build_mode_active = true` ЛКМ не запускает ком и не бьёт саблей.
- **Интеграционный + визуальный тест:**
  - Загрузка `scenes/game.tscn`: Щелкунчик на стартовой позиции `(0, 0, 2.4)`, подключён к `SnowGrid`, `SnowGlobe` и `GameManager`; `reset_session()` возвращает героя на старт и сбрасывает ком.
  - Живой 1280×720 рендер-снимок `game.tscn` подтверждает видимый силуэт Щелкунчика перед замком.

---

## Boundaries

- **Always:**
  - Следовать TDD (RED → GREEN), прогонять полный набор (`arena-core` + `snow-grid` + `player-snowball`).
  - Поддерживать инвариант сохранения снега (`compute_conservation_error < 0.01`) во всех сценариях катания, запуска, пробития, рассеивания и таяния.
- **Ask first:**
  - Изменение коэффициентов формул GDD §7.3 или лимита активных снарядов (`3`).
- **Never:**
  - Завязывать `SnowProjectile` или `PlayerController` напрямую на конкретные скрипты врагов (только контракт `Damageable`).
  - Использовать `RigidBody3D` для симуляции веса кома.

---

## Success Criteria

1. Все тесты `test_arena_core.gd`, `test_snow_grid.gd` и `test_player_snowball.gd` проходят в `--headless` с `EXIT=0` без ошибок/варнингов.
2. Формулы скорости, диаметра и урона совпадают с таблицей GDD §7.3; swept-коллизия не пропускает цели и не бьёт одного врага дважды.
3. Полный цикл *сбор → запуск → пробитие врагов → рассеивание 50% + таяние* сохраняет суммарный баланс снега с погрешностью `< 0.01`.
4. На рендер-снимке `game.tscn` Щелкунчик чётко читается перед замком, управляется WASD + `E` + ЛКМ, и корректно сбрасывается через `GameManager.reset_session()`.

---

## Open Questions

1. **Пробитие комом нескольких врагов:** в спеке заложена потеря `18%` массы (минимум `6 ед.`) за каждую сбитую мышь, остановка при массе `< 4 ед.`: ком массой `25` сбивает ~3–4 мышей, ком массой `50` — ~5–6 мышей, ком `100` — ~8–9 мышей (боулинг-эффект из GDD §1.2!). Подходят такие числа для стартового баланса?
2. **Стартовая позиция Щелкунчика:** `(0.0, 0.0, 2.4)` — прямо перед южными воротами замка (сразу виден игроку, рядом с маршрутом `C` и слотом `C2`). Оставляем?
