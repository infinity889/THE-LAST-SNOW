# Spec: boss-king

**Module id:** `boss-king` (см. [CAPABILITY-MAP.md](./CAPABILITY-MAP.md))  
**Зависит от:** `arena-core`, `snow-grid`, `player-snowball`, `defense-buildings`, `enemies-waves`  
**Источник дизайна:** [NUTCRACKER_THE_LAST_SNOW_GDD.md](./NUTCRACKER_THE_LAST_SNOW_GDD.md) (§3.4, §9.1, §10, §12, §14.2, §17.4, §18.4)

---

## Objective

Реализовать кульминацию игры — битву с семиголовым Мышиным королём и сюжетный переход с туфелькой Мари и саблей:
1. **Образ босса (`mouse_king.tscn`):** крупный силуэт в тёмном бархатном плаще, **7 мышиных голов** и **7 золотых корон** (`Crown_0..6`), падающих на пол при сбивании; красная полоса телеграфирования рывка на полу и голубое кольцо оглушения над головами.
2. **Сюжетный переход (`BossEncounter`, состояние `BOSS_INTRO`):** сразу после завершения Волны 3 запускает короткую сценку (`2.5 с`, пропускаемую/детерминируемую) — Мышиный король выходит на центральный маршрут `C`, пролетает туфелька Мари и отвлекает его, Щелкунчику разблокируется сабля (`player.unlock_sword(true)`), и игра переходит в `BOSS_FIGHT`.
3. **Механика 7 корон и 3 циклов оглушения (P0):**
   - Пока король не оглушён, удары саблей не снимают короны (`apply_sword_hit` возвращает `false`).
   - Оглушение открывается двумя путями: попаданием снежного кома массой `>= 20.0` (окно `3.2 с`) **или** столкновением короля со стеной/границей после скольжения по `SurfaceType.ICE` во время рывка (окно `3.5 с`).
   - Удар саблей по оглушённому королю сбивает пакет корон `[3, 2, 2]` (итого ровно `7` корон за 3 цикла), роняет золотые короны на пол, включает короткую неуязвимость `RECOVERING` (`1.2 с`, гарантированный выход без застревания) и переводит фазы (Фаза 2 призывает 3 пехотинцев через `WaveManager`; Фаза 3 ускоряет замах с `1.0 с` до `0.7 с`).
4. **Чистая победа и сброс:** при потере всех 7 корон оставшиеся призванные мыши сразу рассеиваются (по GDD §12 не нужно добивать миньонов), а `GameManager.finish_game(true, &"boss_defeated")` завершает сессию победой; `GameManager.reset_session()` полностью очищает босса, туфельку и упавшие короны.

### Вне рамок этого модуля
- Вариант с 7 отдельными циклами (P1, после проверки P0).
- Экран пролога/эпилога, полоса 7 корон в HUD и музыка/SFX (`ui-audio-release` — подписываются на `GameManager.boss_crowns_changed` и сигналы босса).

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

# Фокусный запуск тестов boss-king
& $GODOT --headless --path "the-last-snow" --script "res://tests/run_tests.gd" -- --filter=test_boss_king

# Полный прогон всех тестов (все 6 модулей)
& $GODOT --headless --path "the-last-snow" --script "res://tests/run_tests.gd"
```

---

## Project Structure

Новые и изменяемые файлы внутри `the-last-snow/`:

```text
the-last-snow/
├── scenes/
│   ├── game.tscn                       # Добавление узла BossEncounter и связей с GameManager / Player / WaveManager
│   └── enemies/
│       └── mouse_king.tscn             # Семиголовый Мышиный король (плащ, 7 голов, 7 корон, телеграф рывка, ореол оглушения)
├── scripts/
│   └── enemies/
│       ├── boss_controller.gd          # Конечный автомат короля, Damageable, 7 корон [3,2,2], рывок, лёд+стена, фазы
│       └── boss_encounter.gd           # Координатор BOSS_INTRO (туфелька Мари + сабля) -> BOSS_FIGHT -> победа + сброс
└── tests/
    └── test_boss_king.gd               # Юнит- и интеграционные тесты boss-king
```

---

## Boundary Contracts (Provider APIs)

### 1. `BossController` (`res://scripts/enemies/boss_controller.gd`)
- Группы: `&"damageable"`, `&"boss"`.
- `enum BossState { IDLE, INTRO, APPROACH, WINDUP, CHARGE, STUNNED, RECOVERING, DEFEATED }`
- Константы P0:
  - `TOTAL_CROWNS := 7`
  - `CROWN_DROPS_PER_CYCLE := [3, 2, 2]`
  - `STUN_MIN_SNOWBALL_MASS := 20.0`
  - `STUN_DURATION_SNOWBALL := 3.2`
  - `STUN_DURATION_ICE_WALL := 3.5`
  - `RECOVER_DURATION := 1.2`
- Сигналы:
  - `signal state_changed(new_state: BossState)`
  - `signal crowns_changed(remaining: int, dropped_now: int)`
  - `signal phase_changed(phase_index: int)`
  - `signal summon_requested(count: int)`
  - `signal defeated()`
- Публичный API:
  - `setup(snow_grid: Node, base: Node3D, game_manager: Node, game_cfg: Resource = null) -> void`
  - `begin_fight() -> void` — переводит из `INTRO`/`IDLE` в `APPROACH`.
  - `step_boss(delta: float) -> void` — детерминированный шаг ИИ (`_physics_process` вызывает при `GameManager.is_gameplay_active()`).
  - `apply_snowball_hit(damage: float, impulse_dir: Vector3, projectile_mass: float, projectile_id: int) -> bool` — при `mass >= 20.0` и уязвимом к оглушению состоянии переводит в `STUNNED(3.2s)`.
  - `apply_sword_hit(damage: float) -> bool` — срабатывает **только** в `STUNNED`; снимает `[3, 2, 2]` корон, переводит в `RECOVERING(1.2s)` или `DEFEATED` на `0` корон.
  - `get_phase() -> int` — `1` (7..5), `2` (4..2), `3` (1..2 последняя стадия, при `remaining_crowns <= 2`).

### 2. `BossEncounter` (`res://scripts/enemies/boss_encounter.gd`)
- Подписывается на `GameManager.state_changed`: при входе в `BOSS_INTRO` спавнит `mouse_king.tscn` на `(0.0, 0.0, 7.2)`, запускает пролёт туфельки Мари (`2.5 с`), разблокирует `player.unlock_sword(true)` и переводит `GameManager` в `BOSS_FIGHT`.
- Подписывается на `boss.summon_requested` (вызывает `WaveManager.spawn_enemy(&"footman", ...)`), `boss.crowns_changed` (транслирует в `GameManager.boss_crowns_changed` и спавнит визуальные упавшие короны на полу) и `boss.defeated` (убирает оставшихся мышей из `Enemies` и вызывает `GameManager.finish_game(true, &"boss_defeated")`).
- Публичные методы: `step_intro(delta: float) -> void`, `skip_intro() -> void`, `get_active_boss() -> Node3D`, `reset() -> void` (вызывается из `GameManager.reset_session()`).

---

## Code Style

- Строгая типизация, `preload(...)`, детерминированные методы шага (`step_boss(delta)`, `step_intro(delta)`).
- Защита от вечной неуязвимости: `RECOVERING` всегда выходит в `APPROACH` по таймеру `1.2 с`, а `STUNNED` выходит в `APPROACH`, если игрок не успел ударить саблей за `3.2–3.5 с`.

```gdscript
func apply_sword_hit(_damage: float) -> bool:
	if state != BossState.STUNNED or remaining_crowns <= 0:
		return false
	var drop_count := mini(remaining_crowns, int(CROWN_DROPS_PER_CYCLE[_cycle_index]))
	_cycle_index = mini(_cycle_index + 1, CROWN_DROPS_PER_CYCLE.size() - 1)
	remaining_crowns = maxi(0, remaining_crowns - drop_count)
	_sync_crown_visuals()
	crowns_changed.emit(remaining_crowns, drop_count)
	if remaining_crowns <= 0:
		_finish_defeat()
	else:
		_enter_recovering()
	return true
```

---

## Testing Strategy

- **Фреймворк:** `res://tests/run_tests.gd`, новый набор `res://tests/test_boss_king.gd`.
- **Unit-тесты:**
  1. Защита от сабли без оглушения и оглушение комом `>= 20`: сабля в `APPROACH`/`WINDUP` возвращает `false` (остаётся 7 корон); ком массой `15` не оглушает; ком массой `25` переводит в `STUNNED`.
  2. Полный цикл 7 корон `[3, 2, 2]` и выход из неуязвимости: 1-й удар саблей → `4` короны + `RECOVERING` + призыв миньонов; во время `RECOVERING` удары игнорируются, через `1.3 с` гарантированный выход в `APPROACH` (не застревает в неуязвимости!); 2-й цикл → `2` короны; 3-й цикл → `0` корон и `DEFEATED`.
  3. Комбо «Лёд + Баррикада» на рывке: во время `CHARGE` король проезжает по `SurfaceType.ICE` и врезается в `SnowWall` → входит в `STUNNED(3.5s)` без снежного кома.
  4. Урон рывка по замку: без преград рывок доходит до `CastleBase` и наносит фазовый урон (`12` в фазе 1).
  5. `BossEncounter` сквозной цикл в `game.tscn`: переход в `BOSS_INTRO` спавнит короля, пролёт туфельки разблокирует саблю у Щелкунчика и переводит в `BOSS_FIGHT`, победа над королём убирает оставшихся мышей и вызывает `GameManager.finish_game(true, &"boss_defeated")`, а `reset_session()` всё очищает.
- **Визуальный тест:**
  - Рендер-снимок 1280×720 сцены `BOSS_FIGHT` с семиголовым Мышиным королём, 7 золотыми коронами, красной полосой телеграфа рывка и Щелкунчиком с золотой саблей.

---

## Boundaries

- **Always:**
  - TDD (RED → GREEN), прогон полного набора всех 6 модулей (`EXIT=0`).
  - Гарантировать, что босса можно оглушить даже при почти нулевом снеге на карте (аварийный сугроб `SnowGlobe` до 30 ед. >= порога оглушения `20 ед.`, плюс альтернатива «лёд + стена»).
- **Ask first:**
  - Изменение числа корон (`7`), циклов P0 (`[3, 2, 2]`) или минимальной массы кома для оглушения (`20.0`).
- **Never:**
  - Оставлять короля в состоянии `RECOVERING` без гарантированного выхода по таймеру.
  - Требовать добивания призванных мышей после потери последней 7-й короны.

---

## Success Criteria

1. Все тесты 6 модулей (`arena-core`, `snow-grid`, `player-snowball`, `defense-buildings`, `enemies-waves`, `boss-king`) проходят в `--headless` с `EXIT=0` без ошибок/варнингов.
2. Семиголовый король с 7 коронами проходит 3 цикла (`7 → 4 → 2 → 0`), оглушается комом `>= 20` или связкой «лёд + стена», не застревает в неуязвимости, призывает миньонов во 2-й фазе и приводит игру к `VICTORY(&"boss_defeated")`.
3. `BOSS_INTRO` разблокирует саблю Щелкунчика, а `GameManager.reset_session()` полностью сбрасывает сцену босса и саблю.
4. Рендер-снимок 1280×720 подтверждает узнаваемый образ семиголового Мышиного короля, 7 корон, полосу рывка и Щелкунчика с саблей.

---

## Open Questions

1. **Точка выхода Мышиного короля:** `(0.0, 0.0, 7.2)` (южная центральная дорожка `C`) — не перекрывает Снежный шар на севере (`z = -7.2`) и ставит короля прямо напротив замка и Щелкунчика. Оставляем?
2. **Порог массы кома для оглушения:** `20.0` (как в GDD §10.2) — легко набирается даже из аварийного сугроба `SnowGlobe` (`30.0`), но не позволяет спамить крошечными снежками по `10.0`. Подходит?
