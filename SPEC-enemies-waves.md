# Spec: enemies-waves

**Module id:** `enemies-waves` (см. [CAPABILITY-MAP.md](./CAPABILITY-MAP.md))  
**Зависит от:** `arena-core` ([SPEC-arena-core.md](./SPEC-arena-core.md)), `snow-grid` ([SPEC-snow-grid.md](./SPEC-snow-grid.md)), `defense-buildings` ([SPEC-defense-buildings.md](./SPEC-defense-buildings.md))  
**Источник дизайна:** [NUTCRACKER_THE_LAST_SNOW_GDD.md](./NUTCRACKER_THE_LAST_SNOW_GDD.md) (§5.3, §8.2, §9, §17.3, §17.4, §18.4)

---

## Objective

Реализовать армию мышей и систему волн, делающую дилемму снега ощутимой каждую секунду:
1. **Конфиги врагов (`EnemyConfig`):** P0-параметры из GDD §9.1 для **Пехотинца** (`&"footman"`: 20 HP, 2.2 ед./с, 4 урона) и **Громилы** (`&"brute"`: 55 HP, 1.4 ед./с, 10 урона, увеличенный силуэт с бронёй/шлемом).
2. **ИИ мыши (`EnemyController`, `scenes/enemies/mouse.tscn`):** конечный автомат `MOVE / ATTACK_WALL / ATTACK_BASE / SLIDE / STUN / DEFEATED`. Реализует контракт `Damageable`, идёт по точкам `ArenaRoute`, замедляется глубоким снегом (`0.45×`) и заметно ускоряется на очищенном дереве (`1.0×`), останавливается и атакует `SnowWall` (не проходя сквозь стену), при входе на `SurfaceType.ICE` скользит `1.0 с` без поворота и при ударе о стену/границу оглушается на `1.4 с`, а дойдя до `CastleBase` — наносит урон базе.
3. **Устойчивость к багам движения и счёта:** отбрасывание от кома клампится внутри арены (враг не улетает за стены), сигнал `defeated` испускается **строго один раз**, защита от повторного урона одного снаряда по `projectile_id`, а кулдаун повторного скольжения (`0.6 с`) исключает вечное застревание на льду.
4. **Менеджер волн (`WaveManager`, `WaveConfig`):** 3 нарастающие волны (Волна 1: `A` — 12 пехотинцев; Волна 2: `A+B` — 18 пехотинцев + 3 громилы; Волна 3: `A+B+C` — 24 пехотинца + 4 громилы), спавн группами по 3–5 мышей, предупреждение о направлении угрозы за `4.5 с`, лимит `28` активных мышей (остальные ждут в очереди), точный переход `WAVE_1 → WAVE_2 → WAVE_3 → BOSS_INTRO` только после очистки очереди и всех живых врагов, плюс публичный `spawn_enemy(...)` для босса и туториала.

### Вне рамок этого модуля
- Мышь-факельщик и выбор обходов на развилках (P1, после MVP).
- Семиголовый Мышиный король (`boss-king`).
- HUD-индикаторы угроз, номера волны и звуки писка/удара (`ui-audio-release` — подписываются на сигналы `WaveManager` и `GameManager`).

---

## Tech Stack

- **Движок:** Godot `4.7.2-stable` (`GL Compatibility`)
- **Язык:** GDScript 2.0 (строгая типизация, фиксированные маршруты `ArenaRoute` без перестроения NavMesh)

---

## Commands

Из корня репозитория `c:\Users\lenovo\OneDrive\Desktop\githubprojects\THE-LAST-SNOW` (Windows PowerShell):

```powershell
$GODOT = "C:\Users\lenovo\OneDrive\Desktop\godots\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe"

# Проверка синтаксиса и загрузки проекта
& $GODOT --headless --path "the-last-snow" --quit

# Фокусный запуск тестов enemies-waves
& $GODOT --headless --path "the-last-snow" --script "res://tests/run_tests.gd" -- --filter=test_enemies_waves

# Полный прогон всех тестов
& $GODOT --headless --path "the-last-snow" --script "res://tests/run_tests.gd"
```

---

## Project Structure

Новые и изменяемые файлы внутри `the-last-snow/`:

```text
the-last-snow/
├── scenes/
│   ├── game.tscn                       # Подключение WaveManager к Routes, Enemies, SnowGrid, Base, GameManager
│   └── enemies/
│       └── mouse.tscn                  # Универсальная graybox-сцена мыши (Пехотинец + параметрический Громила)
├── scripts/
│   ├── core/
│   │   └── wave_manager.gd             # Очередь спавна, 3 волны, предупреждения, лимит 28, переходы волн
│   ├── data/
│   │   ├── enemy_config.gd             # EnemyConfig (пресеты footman / brute)
│   │   └── wave_config.gd              # WaveConfig (состав, группы, маршруты, интервалы 3 волн P0)
│   └── enemies/
│       └── enemy_controller.gd         # Конечный автомат мыши + Damageable + лёд/стена/база
└── tests/
    └── test_enemies_waves.gd           # Юнит- и интеграционные тесты enemies-waves
```

---

## Boundary Contracts (Provider APIs)

### 1. `EnemyConfig` (`res://scripts/data/enemy_config.gd`)
```gdscript
const TYPE_FOOTMAN := &"footman"
const TYPE_BRUTE := &"brute"

static func create_footman() -> EnemyConfig # 20 HP, 2.2 speed, 4 dmg, 1.1s cd, scale 1.0
static func create_brute() -> EnemyConfig   # 55 HP, 1.4 speed, 10 dmg, 1.35s cd, scale 1.42
```

### 2. `EnemyController` (`res://scripts/enemies/enemy_controller.gd`)
- Группы: `&"damageable"`, `&"enemies"`.
- Физический слой: `LAYER_ENEMIES` (бит 3).
- `enum AIState { MOVE, ATTACK_WALL, ATTACK_BASE, SLIDE, STUN, DEFEATED }`
- Сигналы:
  - `signal defeated(enemy: Node3D, enemy_type: StringName)`
  - `signal state_changed(new_state: AIState)`
- Публичный API:
  - `setup(enemy_cfg: Resource, waypoints: PackedVector3Array, snow_grid: Node, base: Node3D, game_manager: Node, game_cfg: Resource = null, tutorial_dummy: bool = false) -> void`
  - `step_ai(delta: float) -> void` — детерминированный шаг ИИ (удобно для headless-тестов и `_physics_process`).
  - `apply_snowball_hit(damage: float, impulse_dir: Vector3, projectile_mass: float, projectile_id: int) -> bool` — реализация `Damageable`.
  - `apply_sword_hit(damage: float) -> bool` — реализация `Damageable` (в P0 сабля наносит `25.0` урона обычным мышам, чтобы игрок мог отбиваться от мелких мышей на фазе босса).

### 3. `WaveManager` (`res://scripts/core/wave_manager.gd`)
- Сигналы:
  - `signal wave_warning_started(wave_index: int, routes: Array[StringName], countdown: float)`
  - `signal wave_started(wave_index: int)`
  - `signal wave_finished(wave_index: int)`
  - `signal all_waves_completed()`
  - `signal enemy_spawned(enemy: Node3D, enemy_type: StringName)`
- Публичный API:
  - `start_waves() -> void` — запускает последовательность с Волны 1 (с фазой предупреждения `4.5 с`).
  - `start_wave(wave_index: int) -> void` — запускает конкретную волну (`1..3`).
  - `step_waves(delta: float) -> void` — детерминированный шаг спавна, предупреждений и проверки завершения.
  - `spawn_enemy(enemy_type: StringName, route_id: StringName, tutorial_dummy: bool = false) -> Node3D` — внешний спавн (для `boss-king` и `TutorialController`).
  - `get_alive_count() -> int` / `get_pending_spawn_count() -> int` / `get_current_wave_index() -> int`
  - `reset() -> void` — сбрасывает очереди, таймеры, счётчики (вызывается из `GameManager.reset_session()`).

---

## Code Style

- Строгая типизация, `preload(...)`, детерминированные методы шага (`step_ai(delta)`, `step_waves(delta)`).
- Приоритет состояний ИИ по GDD §17.3: `DEFEATED → STUN → SLIDE → ATTACK_WALL → ATTACK_BASE → MOVE`.

```gdscript
func step_ai(delta: float) -> void:
	if state == AIState.DEFEATED or delta <= 0.0:
		return
	if _ice_reentry_cooldown > 0.0:
		_ice_reentry_cooldown = maxf(0.0, _ice_reentry_cooldown - delta)
	match state:
		AIState.STUN:
			_step_stun(delta)
		AIState.SLIDE:
			_step_slide(delta)
		_:
			_step_normal_or_combat(delta)
```

---

## Testing Strategy

- **Фреймворк:** `res://tests/run_tests.gd`, новый набор `res://tests/test_enemies_waves.gd`.
- **Unit-тесты:**
  1. Скорость на снегу vs дереве: мышь на глубоком снегу (`0.45×`) проходит значительно меньшую дистанцию за `1.0 с`, чем мышь на очищенном дереве (`1.0×`).
  2. Снежная баррикада: мышь на пути останавливается в `ATTACK_WALL`, не проходит сквозь стену, наносит урон по кулдауну, разрушает стену (возврат `60%` снега) и продолжает движение к базе.
  3. Лёд + стена (комбо): вход на `SurfaceType.ICE` переводит мышь в `SLIDE`; столкновение со стеной во время `SLIDE` переводит в `STUN` на `1.4 с`; после окончания `STUN`/`SLIDE` мышь не застревает навсегда и продолжает путь.
  4. `Damageable` и `SnowProjectile`: попадание запущенного кома наносит урон ровно 1 раз, отбрасывает в пределах границ арены и при `HP <= 0` испускает `defeated` ровно один раз; `tutorial_dummy` не отнимает HP у замка.
  5. `WaveManager`: 3 волны имеют ожидаемый состав (12 / 21 / 28 мышей), предупреждение перед спавном, уважают кап `28` активных врагов, завершают волну строго при `pending == 0 && alive == 0`, и после Волны 3 переводят `GameManager` в `BOSS_INTRO`.
- **Интеграционный + визуальный тест:**
  - Загрузка `game.tscn`: `WaveManager` подключён к 3 маршрутам, `Enemies`, `SnowGrid`, `Base` и `GameManager`; `reset_session()` очищает очереди и врагов.
  - Рендер-снимок 1280×720 с отрядом Пехотинцев и Громил на маршрутах `A`, `B`, `C` подтверждает визуальное различие Пехотинца и бронированного Громилы.

---

## Boundaries

- **Always:**
  - TDD (RED → GREEN), прогон полного набора всех 5 модулей (`EXIT=0`).
  - Гарантировать отсутствие застревания врагов и ровно одно списание из счётчика `alive` при гибели.
- **Ask first:**
  - Изменение числа волн (`3`), базовых HP/скоростей Пехотинца и Громилы или капа `28` врагов.
- **Never:**
  - Использовать перестроение `NavigationMesh` каждый кадр или ragdoll-физику на мышах.
  - Разрешать мышам проходить сквозь неразрушенную `SnowWall`.

---

## Success Criteria

1. Все тесты 5 модулей (`arena-core`, `snow-grid`, `player-snowball`, `defense-buildings`, `enemies-waves`) проходят в `--headless` с `EXIT=0` без ошибок и утечек.
2. Мыши заметно ускоряются на очищенном дереве, останавливаются и ломают `SnowWall`, скользят по `ICE` и оглушаются при ударе о стену.
3. Все 3 волны корректно проходят полный цикл `warning → spawn (cap 28) → clear → next wave → BOSS_INTRO`, а `reset_session()` полностью сбрасывает `WaveManager`.
4. Живой рендер-снимок 1280×720 подтверждает читаемые силуэты Пехотинцев и Громил на маршрутах арены.

---

## Open Questions

1. **Урон саблей по обычным мышам в фазе босса:** в спеке заложено `25.0` урона по обычным мышам (убивает Пехотинца с 1 удара, Громилу с 3 ударов), чтобы в финале игрок мог отбиваться от призванных пехотинцев саблей, даже если ком занят боссом. Подходит?
2. **Пауза между волнами:** `4.5 с` предупреждения (стрелки угроз + время добежать/докатать ком) перед каждой волной — оставляем `4.5 с`?
