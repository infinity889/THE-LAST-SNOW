# Spec: first-person-view

**Module id:** `first-person-view` (апгрейд камеры и управления поверх P0)  
**Зависит от:** `arena-core`, `snow-grid`, `player-snowball`, `defense-buildings`, `ui-audio-release`  
**Референсы редизайна карты:** [map_redesign_blender_refs.md](file:///C:/Users/lenovo/.gemini/antigravity/brain/a77cb3ec-4b73-41cb-abf8-14ac8c6b74c3/map_redesign_blender_refs.md)

---

## Objective

Перевести **NUTCRACKER: THE LAST SNOW** с фиксированной изометрической камеры на полноценный **вид от первого лица (FPS)** глазами маленькой деревянной игрушки и подготовить сцену к бесшовному импорту будущей 3D-карты из Blender:
1. **Камера от первого лица (`Nutcracker/HeadPivot/FirstPersonCamera`):** перспективная камера (`fov = 75°`, высота глаз `1.45` ед.), поворот по горизонтали (`yaw`) вращает героя, наклон по вертикали (`pitch`) зажат в `[-65°, +55°]`. Тело героя скрыто в FPS-режиме; в правой нижней части экрана отображается 1st-person модель сабли после её разблокировки, а катаемый снежный ком виден прямо перед игроком без клиппинга.
2. **Захват мыши (`PointerLock`):** в активном геймплее (`TUTORIAL`, `WAVE_1..3`, `BOSS_FIGHT`) мышь захватывается (`MOUSE_MODE_CAPTURED`); в меню, прологе, паузе, эпилоге и результате автоматически освобождается (`MOUSE_MODE_VISIBLE`).
3. **Движение и прицел относительно взгляда:** `WASD` двигает относительно текущего направления взгляда камеры; запуск снежного кома, удар саблей и строительство (`1`/`2`) работают по **лучу из центра экрана** (прицел-перекрестие в центре HUD, авто-привязка к `BuildSlot` в зоне взгляда `<= 11.0` ед.).
4. **Вертикальный масштаб комнаты и слот для Blender `.glb`:** поднять стены-заглушки (`6.0` ед.), ёлку (`7.5` ед.), печь (`4.6` ед.) и добавить силуэты часов/шкафа на северной стене для мгновенного ощущения масштаба игрушки, а также выделить контейнер `World/CustomBlenderMap` для дроп-ин импорта `.glb` в масштабе 1:1 (`24 × 18`).

---

## Commands

```powershell
$GODOT = "C:\Users\lenovo\OneDrive\Desktop\godots\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe"
& $GODOT --headless --path "the-last-snow" --quit
& $GODOT --headless --path "the-last-snow" --script "res://tests/run_tests.gd"
```

---

## Testing Strategy & Success Criteria

- Новый набор `tests/test_first_person_view.gd` проверяет:
  1. Активность `FirstPersonCamera` (`PROJECTION_PERSPECTIVE`) внутри `Nutcracker/HeadPivot` и скрытие 3rd-person тела.
  2. `apply_mouse_look(delta_px)` корректно меняет `yaw` героя и клампит `pitch` в `[-65°, +55°]`.
  3. Движение `WASD` вращается вместе с `yaw` камеры (при повороте на 90° нажатие «вперёд» двигает вдоль нового взгляда).
  4. `get_aim_direction()` возвращает горизонтальный вектор взгляда камеры; `BuildingSystem` нацеливается из центра экрана.
  5. Наличие прицела (`Crosshair`) в `GameUI` (виден в активном геймплее, скрыт в меню/паузе) и наличие слота `World/CustomBlenderMap` в `game.tscn`.
- Все существующие тесты (7 модулей) + новые FPS-тесты проходят с `EXIT=0`.
- Сняты 4 живых 1280×720 скриншота из движка с разных ракурсов (включая реальный FPS-вид с прицелом, комом, замком и Мышиным королём!).
