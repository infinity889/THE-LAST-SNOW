# Spec: ui-audio-release

**Module id:** `ui-audio-release` (см. [CAPABILITY-MAP.md](./CAPABILITY-MAP.md))  
**Зависит от:** `arena-core`, `snow-grid`, `player-snowball`, `defense-buildings`, `enemies-waves`, `boss-king`  
**Источник дизайна:** [NUTCRACKER_THE_LAST_SNOW_GDD.md](./NUTCRACKER_THE_LAST_SNOW_GDD.md) (§11, §12, §13, §15, §18.4, §20.3, §21)

---

## Objective

Завершить полный игровой цикл P0 (MVP) от стартового экрана до финала и подготовить проект к сдаче жюри хакатона:
1. **Полный UI-поток в `game.tscn` (без перезагрузки страницы):**
   - **Главное меню (`MainMenuOverlay`):** живая 3D-диорама гостиной на фоне, заголовок *«Щелкунчик: Последний снег»*, кнопка **«Играть»**, настройки громкости музыки/SFX и краткая справка об авторах.
   - **Пролог и Эпилог:** 3 короткие атмосферные сюжетные карточки перед обучением (с кнопкой **«Пропустить»** и кликом/пробелом) и финальная карточка рассвета при победе над Мышиным королём.
   - **Интерактивное обучение (`TutorialController`):** 4 последовательных шага через реальные действия игрока (движение `WASD` → сбор кома `>= 15` на `E` → сбивание учебной мыши `ЛКМ` → постройка баррикады `1 + ЛКМ`) с кнопкой **«Пропустить обучение»** и чистым сбросом арены к старту Волны 1.
   - **HUD:** HP замка, номер волны / 7 корон босса, таймер ночи `MM:SS`, масса снежного кома, баннеры угроз (`УГРОЗА: Норы A, B!`), контекстные подсказки (`Ударь короля саблей!`, `Снежный шар восполняет сугроб!`, `Без снега мыши бегут быстрее!`) и нижняя панель действий `[E] [ЛКМ] [1] [2] [ПКМ] [Esc]`.
   - **Пауза (`Esc`) и Экран результата:** `PROCESS_MODE_ALWAYS` на паузе, точная причина победы/поражения, оставшееся HP замка, время сессии, кнопки **«Играть снова»** (мгновенный чистый перезапуск без перезагрузки страницы) и **«Главное меню»**.
2. **Звук без лицензионных рисков (`AudioManager`):** процедурный синтез `AudioStreamWAV` при старте — рождественская мелодия музыкальной шкатулки / челесты (запускается после клика «Играть» для совместимости с WebAudio) + полный набор SFX (бой часов, хруст снега, запуск, попадание кома, строительство, разрушение стены, лёд, удар саблей, падение короны, замах босса, победа и поражение) с независимой регулировкой громкости музыки и эффектов.
3. **Каркас локализации (`Loc`):** все тексты UI вынесены в таблицу ключей (`ru` полностью заполнен в P0, структура готова для быстрого добавления `kk` и `en` без правки UI-скриптов).
4. **Документация и релизная готовность:** обновить корневой `README.md` и добавить `LICENSES.md` по требованиям ТЗ (§20.3), подтвердить 100% прохождение полного набора автотестов и снять рендер-скриншоты меню, HUD и экрана победы.

### Вне рамок этого модуля (отложенный этап после P0)
- Полные переводы `kk` / `en`, таблица рекордов и пасхалки Караганды/Казахстана (добавляются поверх готового `Loc` и `GameManager` отдельным проходом).
- Замена graybox-моделей на `.glb` из Blender MCP (отдельный арт-проход поверх стабильного P0).

---

## Tech Stack

- **Движок:** Godot `4.7.2-stable` (`GL Compatibility`)
- **Язык:** GDScript 2.0 (строгая типизация, встроенные `Control` / `CanvasLayer` темы, `AudioStreamWAV` 16-bit PCM синтез — 0 внешних аудиофайлов и 0 проблем с лицензиями/весом Web-сборки)

---

## Commands

Из корня репозитория `c:\Users\lenovo\OneDrive\Desktop\githubprojects\THE-LAST-SNOW` (Windows PowerShell):

```powershell
$GODOT = "C:\Users\lenovo\OneDrive\Desktop\godots\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe"

# Проверка синтаксиса и загрузки проекта
& $GODOT --headless --path "the-last-snow" --quit

# Фокусный запуск тестов ui-audio-release
& $GODOT --headless --path "the-last-snow" --script "res://tests/run_tests.gd" -- --filter=test_ui_audio_release

# Полный прогон всех 7 модулей
& $GODOT --headless --path "the-last-snow" --script "res://tests/run_tests.gd"

# Web-экспорт (после установки export templates 4.7.2)
& $GODOT --headless --path "the-last-snow" --export-release "Web" "../builds/web/index.html"
```

---

## Project Structure

Новые и изменяемые файлы:

```text
README.md                                    # Итоговый README для жюри и репозитория (GDD §20.3)
LICENSES.md                                  # Реестр лицензий (100% оригинальный код, геометрия и процедурный звук)
the-last-snow/
├── scenes/
│   └── game.tscn                            # Подключение AudioManager, TutorialController, UIRoot (Menu/Prologue/HUD/Pause/Epilogue/Result)
├── scripts/
│   ├── audio/
│   │   └── audio_manager.gd                 # Процедурная музыка (челеста/шкатулка) + 12 SFX + громкость
│   └── ui/
│       ├── loc.gd                           # Ключи локализации (RU в P0, готово к KZ/EN)
│       ├── tutorial_controller.gd           # 4-шаговый интерактивный туториал + пропуск + сброс арены в Волну 1
│       └── game_ui.gd                       # Единый контроллер MainMenu, Prologue, HUD, Pause, Epilogue, Result
└── tests/
    └── test_ui_audio_release.gd             # Тесты UI-потока, туториала, аудио, паузы и 3 последовательных перезапусков
```

---

## Boundary Contracts

### 1. `Loc` (`res://scripts/ui/loc.gd`)
- `static func t(key: StringName, args: Array = []) -> String` — возвращает локализованную строку по ключу (поддерживает `%s` / `%d` подстановку), никогда не падает на неизвестном ключе.

### 2. `AudioManager` (`res://scripts/audio/audio_manager.gd`)
- Генерирует компактные `AudioStreamWAV` при старте (`SAMPLE_RATE = 22050`, 16-bit mono — минимальная нагрузка на CPU/память и WebGL).
- Публичный API:
  - `start_music() -> void` / `stop_music() -> void`
  - `set_music_volume(linear_0_to_1: float) -> void` / `set_sfx_volume(linear_0_to_1: float) -> void`
  - `play_sfx(sfx_name: StringName) -> void` (`&"clock"`, `&"snow_crunch"`, `&"launch"`, `&"hit"`, `&"build"`, `&"wall_break"`, `&"ice"`, `&"sword"`, `&"crown"`, `&"boss_alert"`, `&"victory"`, `&"defeat"`).
- Автоматически подключается к сигналам `GameManager`, `WaveManager`, `BuildingSystem`, `PlayerController`, `BossEncounter`.

### 3. `TutorialController` (`res://scripts/ui/tutorial_controller.gd`)
- `enum Step { INACTIVE, MOVE, ROLL, LAUNCH, BUILD, DONE }`
- Сигналы: `signal step_changed(step: Step, prompt_text: String)`, `signal tutorial_finished()`.
- При входе `GameManager` в `TUTORIAL` запускает шаг `MOVE`, слушает реальные сигналы (`player_moved`, `snow_mass_changed`, гибель учебной мыши, `structure_built`); на `skip_tutorial()` или завершении `BUILD` чисто сбрасывает арену (`SnowGrid.reset_grid()`, `BuildingSystem.reset()`, `Base.reset()`, `Player.reset_to_spawn()`) и запускает `WaveManager.start_waves()`.

### 4. `GameUI` (`res://scripts/ui/game_ui.gd`)
- `process_mode = Node.PROCESS_MODE_ALWAYS` — меню паузы и кнопки работают при `get_tree().paused == true`.
- Реагирует на `GameManager.state_changed`, `base_hp_changed`, `snow_mass_changed`, `night_timer_updated`, `boss_crowns_changed`, `game_finished`, `WaveManager.wave_warning_started`, `SnowGlobe.emergency_refill_changed`, `TutorialController.step_changed`.
- Не содержит логики игрового баланса — только отображение сигналов и передачу пользовательских команд в `GameManager` / `TutorialController` / `AudioManager`.
- Кнопка `Esc` в активном геймплее (когда `BuildingSystem.current_mode == NONE`) переключает паузу `GameManager.set_paused(...)`.

---

## Code Style

- Строгая типизация, `preload(...)`, программная сборка чистого адаптивного UI (1280×720 `canvas_items` stretch, контрастные тёмно-синие панели `#182130` с золотой рамкой `#D4AC62` и читаемым белым текстом) — легко тестировать и поддерживать без хрупких `.tscn`-конфликтов.

---

## Testing Strategy

- **Фреймворк:** `res://tests/run_tests.gd`, новый набор `res://tests/test_ui_audio_release.gd`.
- **Unit & Integration тесты:**
  1. `Loc`: проверка возврата непустых строк для всех ключевых экранов/подсказок и безопасного fallback для неизвестного ключа.
  2. `AudioManager`: проверка генерации музыкального потока (`AudioStreamWAV`) и всех 12 SFX, переключения громкости `[0..1]` и безопасного вызова `play_sfx` в headless-среде без ошибок.
  3. `TutorialController`: полный проход 4 шагов (`MOVE → ROLL → LAUNCH → BUILD`) + проверка `skip_tutorial()`, чистый сброс снега к `300.0` и автоматический старт `WAVE_1`.
  4. `GameUI` и полный сквозной цикл: старт в `MAIN_MENU` → нажатие «Играть» (`PROLOGUE`) → пропуск пролога (`TUTORIAL`) → пропуск туториала (`WAVE_1`) → пауза/снятие паузы (`PAUSED ↔ WAVE_1`) → поражение (`DEFEAT` + видимый `ResultOverlay`) → **3 последовательных перезапуска** через кнопку «Играть снова» без утечек, ошибок и с возвратом 300 снега и 100 HP замка (GDD §18.4!).
  5. Победный поток: победа над боссом показывает `EpilogueOverlay` → переход на `ResultOverlay` с текстом победы.
- **Визуальные рендер-снимки (1280×720):**
  - Стартовый экран (`MainMenuOverlay` поверх 3D-арены).
  - Живой геймплей с HUD, туториальной подсказкой и панелью действий.
  - Экран результата (Победа).

---

## Boundaries

- **Always:**
  - TDD (RED → GREEN), прогон полного набора всех 7 модулей (`EXIT=0`, 0 ошибок/варнингов).
  - Проверять кириллицу в UI (системный/стандартный шрифт Godot 4 поддерживает кириллицу из коробки — убедиться на реальном скриншоте!).
- **Ask first:**
  - Подключение внешних сторонних аудиофайлов или шрифтов со сторонними лицензиями.
- **Never:**
  - Зашивать баланс (цены, HP, таймеры) в UI-скрипты.
  - Перезагружать сцену через `reload_current_scene()` вместо чистого `GameManager.reset_session()`.

---

## Success Criteria

1. Все тесты всех 7 модулей (`arena-core`, `snow-grid`, `player-snowball`, `defense-buildings`, `enemies-waves`, `boss-king`, `ui-audio-release`) проходят в `--headless` с `EXIT=0` и нулём ошибок/варнингов.
2. Полный цикл *Меню → Пролог → Туториал → 3 волны → Босс → Эпилог → Результат → 3 последовательных перезапуска* проходит стабильно без вылетов и утечек состояния.
3. Синтезированная музыка и 12 SFX воспроизводятся без ошибок и управляются слайдерами громкости.
4. На 1280×720 скриншотах чётко читаются кириллица, Главное меню, HUD и экран результата.
5. Корневые `README.md` и `LICENSES.md` заполнены по требованиям ТЗ.

---

## Open Questions

1. **Пролог при повторной игре («Играть снова»):** при первом нажатии «Играть» из меню показываем 3 карточки пролога + туториал (оба с кнопкой «Пропустить»), а при нажатии «Играть снова» на экране результата сразу стартуем с Волны 1 (пропуская уже увиденные пролог и туториал, по GDD §4.5). Подходит?
2. **Музыка и SFX:** процедурный синтез челесты/музыкальной шкатулки и 12 SFX внутри `AudioManager` (100% свободно от авторских прав и ~0 МБ к весу Web-сборки). Одобряете?
