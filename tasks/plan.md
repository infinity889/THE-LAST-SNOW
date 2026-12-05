# Implementation Plan: ui-audio-release

**Spec:** [SPEC-ui-audio-release.md](../SPEC-ui-audio-release.md)  
**Capability Map:** [CAPABILITY-MAP.md](../CAPABILITY-MAP.md)  
**Previous Modules:** All 6 gameplay modules (`arena-core`, `snow-grid`, `player-snowball`, `defense-buildings`, `enemies-waves`, `boss-king`) — 36/36 tests green

## Overview

Реализуем финальный P0-модуль `ui-audio-release`: словарь ключей `Loc`, процедурный синтезатор рождественской музыки и 12 SFX `AudioManager`, 4-шаговый интерактивный туториал `TutorialController`, полный интерфейс `GameUI` (Главное меню, 3 карточки пролога, HUD, Пауза, Эпилог, Результат, 3 последовательных перезапуска без перезагрузки страницы), а также релизные `README.md` и `LICENSES.md`.

## Architecture Decisions

- **Процедурный 16-bit PCM `AudioStreamWAV`:** 100% оригинальное аудио (0 рисков авторских прав, 0 МБ к весу Web-сборки), музыка стартует только после пользовательского нажатия «Играть» (WebAudio compliance).
- **Единый `GameUI` с `PROCESS_MODE_ALWAYS` внутри `game.tscn`:** мгновенные переходы без перезагрузки сцены, живая 3D-арена на фоне главного меню, пауза работает при `get_tree().paused == true`.
- **«Играть снова» → сразу Волна 1:** после уже увиденного пролога/обучения повторный запуск экономит время игрока и жюри.

## Task List

- [ ] Task 1: TDD `Loc` (`scripts/ui/loc.gd`) and `AudioManager` (`scripts/audio/audio_manager.gd`)
- [ ] Task 2: TDD `TutorialController` (`scripts/ui/tutorial_controller.gd`), `GameUI` (`scripts/ui/game_ui.gd`), and wire `scenes/game.tscn`
- [ ] Task 3: Write `README.md` + `LICENSES.md`, verify full 7-module suite & 1280×720 UI screenshots (Menu, HUD, Victory)
