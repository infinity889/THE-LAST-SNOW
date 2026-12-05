# Tasks: ui-audio-release

## Task 1: Implement `Loc` and procedural `AudioManager` (TDD)
- [x] `Loc.t(key, args)` со всеми RU-строками меню, пролога, туториала, HUD, паузы, эпилога и результата + безопасный fallback.
- [x] `AudioManager`: синтез рождественской мелодии (`AudioStreamWAV`, loop) + 12 SFX, регулировка громкости музыки/SFX и безопасный запуск в headless/Web.

## Task 2: Implement `TutorialController`, `GameUI`, and wire `game.tscn` (TDD)
- [x] `TutorialController`: 4 шага (`MOVE → ROLL → LAUNCH → BUILD`), `skip_tutorial()`, чистый сброс арены и автостарт Волны 1.
- [x] `GameUI`: Главное меню, Пролог (3 карточки + пропуск), HUD (HP замка, Волна/7 корон, таймер, ком, баннеры угроз/подсказок, нижняя панель), Пауза (`PROCESS_MODE_ALWAYS`), Эпилог победы, Экран результата.
- [x] Проверка 3 последовательных перезапусков без утечек, ошибок и с возвратом 300 снега и 100 HP.

## Task 3: Release docs and full visual/headless verification
- [x] Корневые `README.md` и `LICENSES.md` по требованиям ТЗ.
- [x] Полный прогон всех 7 модулей (`EXIT=0`, 0 ошибок/варнингов).
- [x] 1280×720 рендер-снимки Главного меню, HUD/туториала и Экрана победы проверены визуально (кириллица и контраст читаемы).
