# Capability Map: Nutcracker — The Last Snow

**Проект:** *NUTCRACKER: THE LAST SNOW* («Щелкунчик: Последний снег») — прототип для 56-часового Рождественского геймдев-хакатона.  
**Темы хакатона:** №11 «Щелкунчик и Мышиный король» (тактика, tower defense) + №7 «Всё решает снег» (строить, лепить, таять, скользить).  
**Движок и цель:** Godot 4.7.2 (`GL Compatibility`), основной экспорт — Web (HTML5/WebGL ≤ 100 МБ, ≥ 30 FPS), резерв — Windows `.exe`.  
**Объём базового прохода:** строго P0 (MVP). Бонусы ТЗ (счёт/рекорды, локализация KZ/RU/EN, пасхалки Караганды/Казахстана) и P1-механики вынесены в отдельный этап после стабилизации полного цикла P0.

## Модули

| Module id | Зона ответственности | Зависит от | Спецификация |
|---|---|---|---|
| `arena-core` | Каркас проекта Godot, `GameConfig`, физические слои, InputMap, изометрическая арена (пол, 3 маршрута A/B/C, слоты строительства, маркеры печи и снежного шара), база (`Base` 100 HP), `GameManager`, контракты сигналов и интерфейс `Damageable`, ранний Web-экспорт | — | [SPEC-arena-core.md](./SPEC-arena-core.md) |
| `snow-grid` | Сетка поверхности (`WOOD`/`SNOW`/`ICE`), глубина снега, API сбора/возврата/таяния, инвариант сохранения ресурса, MultiMesh-визуал, таяние в `HeatZone` и аварийное пополнение из `SnowGlobe` | `arena-core` | [SPEC-snow-grid.md](./SPEC-snow-grid.md) |
| `player-snowball` | Управление Щелкунчиком (WASD/мышь), жизненный цикл кома (`NONE/ROLLING/DROPPED/LAUNCHED`), формулы массы/скорости/урона, `SnowProjectile` (swept-коллизия + рассеивание снега), удар саблей в финале | `arena-core`, `snow-grid` | [SPEC-player-snowball.md](./SPEC-player-snowball.md) |
| `defense-buildings` | Режим строительства (`1`/`2`, призрак, атомарное списание снега), снежная баррикада (HP, таяние, возврат 60% снега) и ледяная дорожка (триггер скольжения, таяние) | `arena-core`, `snow-grid`, `player-snowball` | [SPEC-defense-buildings.md](./SPEC-defense-buildings.md) |
| `enemies-waves` | ИИ мышей (маршрут, замедление снегом, скольжение по льду, оглушение о стену, атака стен/базы), Пехотинец и Громила, `WaveManager` (3 волны, предупреждения, лимит активных) | `arena-core`, `snow-grid`, `defense-buildings` | [SPEC-enemies-waves.md](./SPEC-enemies-waves.md) |
| `boss-king` | Семиголовый Мышиный король (7 корон, 3 цикла оглушения в P0), телеграфируемый рывок, оглушение комом/льдом со стеной, урон саблей, сюжетный переход (туфелька Мари + сабля) | `arena-core`, `snow-grid`, `player-snowball`, `defense-buildings`, `enemies-waves` | [SPEC-boss-king.md](./SPEC-boss-king.md) |
| `ui-audio-release` | Меню, пролог/эпилог, интерактивный туториал, HUD, пауза, экран результата и чистый перезапуск, `AudioManager` (музыка + SFX), ключи локализации, интеграция 3D-ассетов (Blender MCP) и финальная проверка Web/Windows-сборок | `arena-core`, `snow-grid`, `player-snowball`, `defense-buildings`, `enemies-waves`, `boss-king` | [SPEC-ui-audio-release.md](./SPEC-ui-audio-release.md) |

## Порядок разработки (Build Order)

```text
arena-core
  → snow-grid
  → player-snowball
  → defense-buildings
  → enemies-waves
  → boss-king
  → ui-audio-release
```

## После P0 (отложенный этап)

Только после стабильного прохождения всех критериев QA из P0:
- Счёт очков, комбо и локальный рекорд.
- Локализация `ru` / `kk` / `en`.
- 1–2 лёгкие пасхалки к Караганде и Казахстану.
- P1-механики из GDD по остатку времени (пушка Фрица, мышь-факельщик, ручной возврат снега, рывок).
