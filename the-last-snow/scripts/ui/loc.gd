class_name Loc
extends RefCounted

## Unified localization manager for NUTCRACKER: THE LAST SNOW.
## Supports Russian ("ru"), Kazakh ("kk"), and English ("en"), synchronized with
## user://menu.cfg ([menu] language=...) across Main Menu, Cinematics, Gameplay HUD,
## Tutorial, Waves, Castle Walls, Christmas Blessings, and legacy scenes.

const SETTINGS_PATH := "user://menu.cfg"
const SUPPORTED_LOCALES: Array[StringName] = [&"kk", &"ru", &"en"]
const LOCALE_DISPLAY_NAMES := {
	&"kk": "Қазақша",
	&"ru": "Русский",
	&"en": "English",
}

static var current_locale: StringName = &"ru"
static var _loaded_from_settings: bool = false
static var _listeners: Array[Callable] = []
static var _ui_fallback_fonts: Array[Font] = []
static var _serif_fallback_fonts: Array[Font] = []

const STRINGS_RU := {
	# --- Legacy / Shared UI keys ---
	&"title": "ЩЕЛКУНЧИК: ПОСЛЕДНИЙ СНЕГ",
	&"subtitle": "Собирая снег для атаки, ты одновременно открываешь дорогу врагам.",
	&"btn_play": "Играть",
	&"btn_settings": "Настройки",
	&"btn_credits": "О проекте",
	&"btn_back": "Назад",
	&"btn_skip": "Пропустить",
	&"btn_next": "Далее",
	&"btn_skip_tutorial": "Пропустить обучение",
	&"btn_resume": "Продолжить",
	&"btn_restart": "Заново",
	&"btn_play_again": "Играть снова",
	&"btn_main_menu": "Главное меню",
	&"btn_to_result": "К результату",
	&"settings_title": "НАСТРОЙКИ ЗВУКА",
	&"label_music": "Музыка",
	&"label_sfx": "Эффекты",
	&"credits_text": "NUTCRACKER: THE LAST SNOW\nРождественский геймдев-хакатон (56 часов)\nТемы: №11 «Щелкунчик и Мышиный король» + №7 «Всё решает снег»\nДвижок: Godot 4.7 · 100% оригинальный код и процедурный звук.",
	&"prologue_1": "В сочельник, когда часы пробили полночь, игрушки мастера Дроссельмейера ожили...",
	&"prologue_2": "Из нор хлынула армия семиголового Мышиного короля. Волшебный шар рассыпал снег по паркету гостиной.",
	&"prologue_3": "Защити игрушечный замок! Снег замедляет мышей — но катая ком для атаки и стен, ты оголяешь пол и ускоряешь врагов.",
	&"epilogue_title": "РАССВЕТ НАД ГОСТИНОЙ",
	&"epilogue_body": "Семь золотых корон рассыпались по полу. Мари приняла Щелкунчика таким, какой он есть — проклятие снято, а рождественское утро принесло мир в игрушечный замок!",
	&"tut_move": "Обучение 1/4: Двигайся на [WASD] или стрелках",
	&"tut_roll": "Обучение 2/4: Нажми [E] и прокати ком по сугробу (собери ≥ 15 ед. снега)",
	&"tut_launch": "Обучение 3/4: Наведи курсор на учебную мышь и нажми [ЛКМ], чтобы сбить её комом!",
	&"tut_build": "Обучение 4/4: Набери ≥ 25 снега, нажми [1] и кликни [ЛКМ] по золотому слоту — построй баррикаду!",
	&"hud_castle": "ЗАМОК: %d/%d",
	&"hud_wave": "ВОЛНА %d/%d",
	&"hud_tutorial": "ОБУЧЕНИЕ",
	&"hud_boss_intro": "МЫШИНЫЙ КОРОЛЬ!",
	&"hud_boss_crowns": "КОРОЛЬ · КОРОНЫ: %d/7",
	&"hud_snowball": "КОМ: %d/100",
	&"hud_ball_none": "Руки свободны",
	&"hud_ball_rolling": "Катится",
	&"hud_ball_dropped": "Ком на полу",
	&"hud_controls": "[WASD] Ходьба   [Мышь] Обзор   [E] Ком   [ЛКМ] Запуск / Сабля   [1] Баррикада (25)   [2] Лёд (15)   [ПКМ] Отмена   [Esc] Пауза",
	&"banner_warning": "⚠ УГРОЗА: Волна %d — Норы %s (%d с)",
	&"banner_heavy_ball": "Тяжёлый ком — герой движется медленнее!",
	&"banner_snow_dilemma": "Без снега мыши бегут быстрее! Береги снег на маршрутах.",
	&"banner_emergency_snow": "❄ Снежный шар Дроссельмейера восполняет сугроб на севере!",
	&"banner_slipper_intro": "Мари бросает туфельку! Щелкунчик получает саблю!",
	&"banner_boss_stunned": "⚔ КОРОЛЬ ОГЛУШЁН! Подбеги и ударь САБЛЕЙ [ЛКМ]!",
	&"banner_build_rejected_snow": "Недостаточно снега в коме для строительства!",
	&"banner_build_rejected_slot": "Нельзя построить здесь — выбери свободный золотой слот!",
	&"banner_build_rejected_limit": "Достигнут лимит построек этого типа!",
	&"pause_title": "ПАУЗА",
	&"result_victory": "ПОБЕДА!",
	&"result_defeat": "ПОРАЖЕНИЕ",
	&"reason_boss_defeated": "Семь корон Мышиного короля сбиты — замок спасён!",
	&"reason_base_destroyed": "Игрушечный замок разрушен армией мышей.",
	&"reason_night_expired": "Наступил рассвет, а проклятие не успели снять.",
	&"result_stats": "Здоровье замка: %d/100   ·   Время сессии: %s",

	# --- Window & Cinematics ---
	&"window_title": "Щелкунчик — Последний снег",
	&"intro_date_main": "24 декабря",
	&"intro_date_sub": "Канун Рождества",
	&"intro_title_top": "ЩЕЛКУНЧИК",
	&"intro_title_bottom": "ПОСЛЕДНИЙ СНЕГ",
	&"cinematic_skip_esc": "ESC — Пропустить",
	&"cinematic_skip_esc_space": "ESC / Space — Пропустить",
	&"boss_name": "Мышиный король",
	&"boss_name_upper": "МЫШИНЫЙ КОРОЛЬ",
	&"boss_intro_title": "♛   МЫШИНЫЙ КОРОЛЬ   ♛",
	&"boss_seven_crowns_upper": "СЕМЬ КОРОН",
	&"boss_seven_crowns": "Семь корон",
	&"victory_cinematic_title": "РОЖДЕСТВО СПАСЕНО",
	&"victory_cinematic_sub": "Игрушечный замок спасён",

	# --- Parlor HUD Cards ---
	&"hud_castle_title": "✦ ЗАМОК",
	&"hud_globe_title": "❄ СНЕЖНЫЙ ШАР",
	&"hud_globe_pulse": "Импульс!",
	&"hud_globe_countdown": "До импульса: %d сек.",
	&"hud_gift_title": "ПОДАРОК ЁЛКИ",
	&"hud_gift_awakening": "ЁЛКА ПРОБУЖДАЕТСЯ!",
	&"hud_gift_in_room": "%s ПОДАРОК В КОМНАТЕ",
	&"hud_gift_active_timer": "%s (%d сек.)",
	&"hud_gift_paused": "Пауза (ост. %d сек.)",
	&"hud_gift_next": "Следующий подарок: %d сек.",
	&"hud_snowballs_title": "❄ СНЕЖКИ:",
	&"hud_snowballs_for_repair": "Для ремонта: %d/%d",
	&"hud_snowballs_full": "Руки полны",
	&"hud_snowballs_holding": "В руках: %d шт.",
	&"hud_snowballs_empty": "Пусто [E]",
	&"hud_seconds_short": "%d сек.",
	&"hud_gift_tracker_on": "%s %dм",
	&"hud_gift_tracker_off": "%s %s %dм",

	# --- Waves & Preparation ---
	&"hud_wave_status_title": "ВОЛНА %d / %d",
	&"hud_wave_enemies_left": "Осталось врагов: %d",
	&"hud_prep_title": "ПОДГОТОВКА",
	&"hud_prep_boss_title": "МЫШИНЫЙ КОРОЛЬ ПРИБЛИЖАЕТСЯ",
	&"hud_prep_countdown": "Следующая волна через: %d сек.",
	&"hud_prep_boss_countdown": "Битва с боссом через: %d сек.",
	&"wave_1_roman": "ВОЛНА I",
	&"wave_1_name": "ПЕРВОЕ НАСТУПЛЕНИЕ",
	&"wave_1_subtitle": "Первое наступление",
	&"wave_1_cleared": "ВОЛНА 1 ОТРАЖЕНА",
	&"wave_2_roman": "ВОЛНА II",
	&"wave_2_name": "ТАКТИЧЕСКОЕ НАСТУПЛЕНИЕ",
	&"wave_2_subtitle": "Тактическое наступление",
	&"wave_2_cleared": "ВОЛНА 2 ОТРАЖЕНА",
	&"wave_3_roman": "ВОЛНА III",
	&"wave_3_name": "ПОСЛЕДНЯЯ ОБОРОНА",
	&"wave_3_subtitle": "Последняя оборона",
	&"wave_3_cleared": "ВОЛНА 3 ОТРАЖЕНА",
	&"wave_fallback_roman": "ВОЛНА %d",
	&"wave_fallback_cleared": "ВОЛНА %d ОТРАЖЕНА",
	&"wave_cleared_next_sub": "Подготовьтесь к следующему натиску",
	&"wave_cleared_boss_sub": "Мышиный король приближается",

	# --- Tutorial Card & Scout Tracker ---
	&"key_lmb": "ЛКМ",
	&"tut_card_header": "✦ ОБУЧЕНИЕ  ·  ШАГ %d / %d",
	&"tut_card_skip": "TAB — Пропустить",
	&"tut_step_move_text": "Оглядитесь и подойдите к снегу (WASD).",
	&"tut_step_collect_text": "Соберите 2 снежка со снега (E).",
	&"tut_step_scout_text": "Остановите мышь-разведчика снежками (ЛКМ)!",
	&"tut_step_done_text": "Защитите игрушечный замок!",
	&"tut_move_title": "Подойдите к снегу",
	&"tut_move_detail": "Двигайтесь с помощью WASD и оглядитесь мышью",
	&"tut_collect_title": "Соберите снежки",
	&"tut_collect_detail": "Нажмите E рядом со снегом (в руках до 5 шт.)",
	&"tut_collect_progress": "Снежки: %d / %d",
	&"tut_scout_title": "Остановите разведчика!",
	&"tut_scout_detail_need_snow": "Нет снежков — наберите снег [E] и добейте разведчика",
	&"tut_scout_detail_throw": "Цельтесь по маркеру и бросайте снежки (2 попадания)",
	&"tut_scout_progress": "Попадания: %d / %d",
	&"tut_tip_wall_repair": "Повреждённые стены можно починить снегом — подойдите к стене и нажмите R (1 снежок).",
	&"tut_tip_snow_globe": "Снежный шар восстанавливает магию каждые 20 секунд.",
	&"hud_scout_on_screen": "▼  РАЗВЕДЧИК  ·  %dм",
	&"hud_scout_off_screen": "%s  ⚔ РАЗВЕДЧИК  ·  %dм",

	# --- Castle Walls ---
	&"wall_default": "СНЕЖНАЯ СТЕНА",
	&"wall_north": "СНЕЖНАЯ СТЕНА (СЕВЕР)",
	&"wall_south": "СНЕЖНАЯ СТЕНА (ЮГ)",
	&"wall_east": "СНЕЖНАЯ СТЕНА (ВОСТОК)",
	&"wall_west": "СНЕЖНАЯ СТЕНА (ЗАПАД)",
	&"wall_prompt_clear_space": "Освободите место, чтобы восстановить стену",
	&"wall_prompt_restore_lack": "R — Восстановить стену (%d снежка · не хватает снежков)",
	&"wall_prompt_restore": "R — Восстановить стену (%d снежка)",
	&"wall_prompt_repair_lack": "R — Починить стену (%d снежок · соберите снег [E])",
	&"wall_prompt_repair": "R — Починить стену (%d снежок)",
	&"wall_prompt_full": "Стена цела",

	# --- Bottom Control Hints ---
	&"hints_holding": "ЛКМ  Кинуть   ·   E  Собрать   ·   R  Стена   ·   ПКМ  Прицел   ·   V  Камера   ·   ESC  Пауза",
	&"hints_empty": "WASD  Движение   ·   E  Собрать снег   ·   R  Стена   ·   V  Камера   ·   ESC  Пауза",
	&"hints_skip_tutorial": "   ·   TAB  Пропустить обучение",
	&"hints_skip_prep": "   ·   ENTER  Начать волну сейчас",

	# --- Objectives & Gameplay Toasts ---
	&"obj_defend_castle": "Защитите игрушечный замок!",
	&"obj_prep_normal": "Подготовка: соберите снег [E] и почините стены [R].",
	&"obj_prep_boss": "Соберите снег и восстановите стены перед боем с Мышиным королём!",
	&"obj_defeat_boss": "Одолейте Мышиного короля!",
	&"toast_no_snow_nearby": "Подойдите ближе к снегу, чтобы поднять снежок!",
	&"toast_hands_full": "В руках уже максимум снежков (5 / 5)!",
	&"toast_globe_pulse": "Снежный шар выпустил свежий магический снег!",
	&"toast_wall_destroyed": "Снежная стена разрушена! Нажмите R с 2 снежками, чтобы восстановить её.",
	&"toast_wall_restored": "Снежная стена восстановлена!",
	&"toast_wall_need_repair": "Для ремонта стены нужен 1 снежок — соберите снег [E]!",
	&"toast_wall_need_restore": "Для восстановления стены нужно 2 снежка — соберите снег [E]!",
	&"toast_wall_full": "Снежная стена уже полностью цела.",
	&"toast_wall_blocked_enemy": "Нельзя восстановить стену, пока на её месте находятся мыши!",
	&"toast_wall_blocked_player": "Отойдите на шаг от места стены, чтобы восстановить её.",
	&"toast_wind_gust": "Порыв ветра занёс свежий снег у окна!",
	&"toast_cam_fp": "Вид от первого лица (V — переключить)",
	&"toast_cam_iso": "Изометрический вид (V — переключить)",
	&"toast_click_capture": "Кликните ЛКМ по окну игры для обзора мышью",
	&"toast_boss_phase2": "Фаза II: Мышиный король призывает подкрепление!",
	&"toast_boss_phase3": "Фаза III: Последняя корона — Мышиный король в ярости!",
	&"toast_boss_stunned": "Мышиный король оглушён! Забросайте его снежками!",
	&"toast_boss_summon": "Мышиный король зовёт подкрепление!",
	&"toast_player_stunned": "Мышиный король оглушил Щелкунчика на %d сек. — он идёт ломать стены!",
	&"toast_boss_aggro_player": "Мышиный король разозлился от снега и нападает на Щелкунчика!",
	&"hud_player_stunned_title": "ОГЛУШЁН",
	&"hud_player_stunned_sub": "Мышиный король атакует стены и замок · %.1f с",
	&"hud_boss_target_player": "⚔ Цель: Щелкунчик (оглушает на 3 сек.)",
	&"hud_boss_target_siege": "🏰 Цель: Стены и замок (киньте снег, чтобы отвлечь!)",

	# --- Christmas Blessings (Gifts & Buffs) ---
	&"gift_blue_name": "Ледяной каток",
	&"gift_blue_sub": "Лёд на карте · мыши падают",
	&"gift_red_name": "Бесконечная метель",
	&"gift_red_sub": "Бесконечные снежки",
	&"gift_gold_name": "Рождественское чудо",
	&"gift_gold_banner": "РОЖДЕСТВЕНСКОЕ ЧУДО",
	&"gift_rarity_common": "ОБЫЧНЫЙ",
	&"gift_rarity_rare": "РЕДКИЙ",
	&"gift_rarity_legendary": "ЛЕГЕНДАРНЫЙ",
	&"toast_gift_spawn_legendary": "★ Рождественская ёлка выпустила ЛЕГЕНДАРНЫЙ золотой подарок!",
	&"toast_gift_spawn": "Рождественская ёлка выпустила магический подарок!",
	&"toast_gift_blue": "❄ Ледяной каток: пол покрылся льдом на %d сек. — мыши падают!",
	&"toast_gift_red": "❆ Бесконечная метель: бесконечные снежки на %d сек.!",
	&"miracle_sub_default": "Древняя магия Рождества очищает поле боя!",
	&"miracle_sub_clear": "Магия Рождества очищает поле боя!",
	&"miracle_sub_both": "Побеждено мышей: %d  ·  Мышиный король: -%d HP",
	&"miracle_sub_boss": "Мышиный король получил %d ед. магического урона!",
	&"miracle_sub_enemies": "Побеждено врагов на поле боя: %d",

	# --- Pause, Defeat & Victory Overlays ---
	&"pause_subtitle": "Защита игрушечного замка приостановлена",
	&"pause_language": "Язык",
	&"btn_restart_parlor": "Начать заново",
	&"btn_replay_intro": "Повторить вступление",
	&"defeat_title": "РОЖДЕСТВО ПОТЕРЯНО",
	&"defeat_subtitle": "Армия Мышиного короля разрушила игрушечный замок.",
	&"btn_try_again": "Попробовать снова",
	&"defeat_stats_short": "Врагов побеждено: %d",
	&"defeat_stats_full": "Наивысшая волна: %s\nВрагов побеждено: %d\nВремя выживания: %02d:%02d",
	&"victory_title": "РОЖДЕСТВО СПАСЕНО",
	&"victory_subtitle": "Мышиный король повержен — игрушечный замок и рождественская ночь спасены!",
	&"victory_stats_short": "Мышиный король: Побеждён\nМышей побеждено: %d",
	&"victory_stats_full": "Волны: %d / %d\nМышиный король: Побеждён\nМышей побеждено: %d (Солдаты: %d · Лучники: %d)\nБрошено снежков: %d  ·  Стен починено: %d\nЗдоровье замка: %d / %d\nВремя прохождения: %02d:%02d",
	&"stats_wave_tutorial": "Обучение",
	&"stats_wave_num": "Волна %d / %d",

	# --- Score & Local Leaderboard ---
	&"hud_score_title": "★ СЧЁТ",
	&"hud_best_score_short": "Рекорд: %s",
	&"score_result_line": "★ СЧЁТ: %s   ·   РЕКОРД: %s",
	&"score_new_record": "★ НОВЫЙ РЕКОРД! ★",
	&"leaderboard_title": "ТАБЛИЦА РЕКОРДОВ (ТОП-5)",
	&"leaderboard_entry_win": "#%d  %s очк.  ·  Победа (%02d:%02d)",
	&"leaderboard_entry_loss": "#%d  %s очк.  ·  Волна %d (%02d:%02d)",
	&"leaderboard_entry_boss": "#%d  %s очк.  ·  Босс (%02d:%02d)",
	&"leaderboard_empty": "Пока нет записей",
}

const STRINGS_EN := {
	# --- Legacy / Shared UI keys ---
	&"title": "NUTCRACKER: THE LAST SNOW",
	&"subtitle": "Gathering snow to attack also clears the floor for your enemies.",
	&"btn_play": "Play",
	&"btn_settings": "Settings",
	&"btn_credits": "About",
	&"btn_back": "Back",
	&"btn_skip": "Skip",
	&"btn_next": "Next",
	&"btn_skip_tutorial": "Skip Tutorial",
	&"btn_resume": "Resume",
	&"btn_restart": "Restart",
	&"btn_play_again": "Play Again",
	&"btn_main_menu": "Main Menu",
	&"btn_to_result": "Results",
	&"settings_title": "AUDIO SETTINGS",
	&"label_music": "Music",
	&"label_sfx": "Sound Effects",
	&"credits_text": "NUTCRACKER: THE LAST SNOW\nChristmas Game Jam (56 hours)\nThemes: #11 'The Nutcracker and the Mouse King' + #7 'Snow Decides Everything'\nEngine: Godot 4.7 · 100% original code and procedural audio.",
	&"prologue_1": "On Christmas Eve, as the clock struck midnight, Master Drosselmeyer's toys came alive...",
	&"prologue_2": "The seven-crowned Mouse King's army poured from the burrows. The magic snow globe scattered snow across the parlor floor.",
	&"prologue_3": "Defend the Toy Castle! Snow slows the mice — but rolling snow for attacks and walls bares the floor and speeds them up.",
	&"epilogue_title": "DAWN OVER THE PARLOR",
	&"epilogue_body": "Seven golden crowns scattered across the floor. Marie accepted the Nutcracker as he was — the curse is broken, and Christmas morning brought peace to the Toy Castle!",
	&"tut_move": "Tutorial 1/4: Move with [WASD] or arrow keys",
	&"tut_roll": "Tutorial 2/4: Press [E] and roll a snowball across the drift (gather ≥ 15 snow)",
	&"tut_launch": "Tutorial 3/4: Aim at the training mouse and press [LMB] to knock it down!",
	&"tut_build": "Tutorial 4/4: Gather ≥ 25 snow, press [1] and click [LMB] on a golden slot to build a barricade!",
	&"hud_castle": "CASTLE: %d/%d",
	&"hud_wave": "WAVE %d/%d",
	&"hud_tutorial": "TUTORIAL",
	&"hud_boss_intro": "THE MOUSE KING!",
	&"hud_boss_crowns": "KING · CROWNS: %d/7",
	&"hud_snowball": "SNOWBALL: %d/100",
	&"hud_ball_none": "Hands free",
	&"hud_ball_rolling": "Rolling",
	&"hud_ball_dropped": "Snowball on floor",
	&"hud_controls": "[WASD] Move   [Mouse] Look   [E] Snowball   [LMB] Throw / Saber   [1] Barricade (25)   [2] Ice (15)   [RMB] Cancel   [Esc] Pause",
	&"banner_warning": "⚠ ALERT: Wave %d — Burrows %s (%ds)",
	&"banner_heavy_ball": "Heavy snowball — movement is slower!",
	&"banner_snow_dilemma": "Mice run faster on bare wood! Protect the snow on their routes.",
	&"banner_emergency_snow": "❄ Drosselmeyer's Snow Globe replenishes the northern snowdrift!",
	&"banner_slipper_intro": "Marie throws her slipper! The Nutcracker draws his saber!",
	&"banner_boss_stunned": "⚔ THE KING IS STUNNED! Rush in and strike with SABER [LMB]!",
	&"banner_build_rejected_snow": "Not enough snow in your snowball to build!",
	&"banner_build_rejected_slot": "Cannot build here — choose an open golden slot!",
	&"banner_build_rejected_limit": "Building limit reached for this type!",
	&"pause_title": "PAUSED",
	&"result_victory": "VICTORY!",
	&"result_defeat": "DEFEAT",
	&"reason_boss_defeated": "All seven crowns of the Mouse King are shattered — the castle is saved!",
	&"reason_base_destroyed": "The Toy Castle was destroyed by the mouse army.",
	&"reason_night_expired": "Dawn broke before the curse could be lifted.",
	&"result_stats": "Castle health: %d/100   ·   Session time: %s",

	# --- Window & Cinematics ---
	&"window_title": "Nutcracker — The Last Snow",
	&"intro_date_main": "December 24",
	&"intro_date_sub": "Christmas Eve",
	&"intro_title_top": "NUTCRACKER",
	&"intro_title_bottom": "THE LAST SNOW",
	&"cinematic_skip_esc": "ESC — Skip",
	&"cinematic_skip_esc_space": "ESC / Space — Skip",
	&"boss_name": "Mouse King",
	&"boss_name_upper": "MOUSE KING",
	&"boss_intro_title": "♛   MOUSE KING   ♛",
	&"boss_seven_crowns_upper": "SEVEN CROWNS",
	&"boss_seven_crowns": "Seven Crowns",
	&"victory_cinematic_title": "CHRISTMAS SAVED",
	&"victory_cinematic_sub": "The Toy Castle Is Saved",

	# --- Parlor HUD Cards ---
	&"hud_castle_title": "✦ CASTLE",
	&"hud_globe_title": "❄ SNOW GLOBE",
	&"hud_globe_pulse": "Pulse!",
	&"hud_globe_countdown": "Next pulse: %ds",
	&"hud_gift_title": "TREE GIFT",
	&"hud_gift_awakening": "TREE AWAKENING!",
	&"hud_gift_in_room": "%s GIFT IN ROOM",
	&"hud_gift_active_timer": "%s (%ds)",
	&"hud_gift_paused": "Paused (%ds left)",
	&"hud_gift_next": "Next gift: %ds",
	&"hud_snowballs_title": "❄ SNOWBALLS:",
	&"hud_snowballs_for_repair": "For repair: %d/%d",
	&"hud_snowballs_full": "Hands full",
	&"hud_snowballs_holding": "Holding: %d",
	&"hud_snowballs_empty": "Empty [E]",
	&"hud_seconds_short": "%ds",
	&"hud_gift_tracker_on": "%s %dm",
	&"hud_gift_tracker_off": "%s %s %dm",

	# --- Waves & Preparation ---
	&"hud_wave_status_title": "WAVE %d / %d",
	&"hud_wave_enemies_left": "Enemies remaining: %d",
	&"hud_prep_title": "PREPARATION",
	&"hud_prep_boss_title": "THE MOUSE KING APPROACHES",
	&"hud_prep_countdown": "Next wave in: %ds",
	&"hud_prep_boss_countdown": "Boss battle in: %ds",
	&"wave_1_roman": "WAVE I",
	&"wave_1_name": "THE FIRST ASSAULT",
	&"wave_1_subtitle": "The First Assault",
	&"wave_1_cleared": "WAVE 1 CLEARED",
	&"wave_2_roman": "WAVE II",
	&"wave_2_name": "THE TACTICAL ASSAULT",
	&"wave_2_subtitle": "The Tactical Assault",
	&"wave_2_cleared": "WAVE 2 CLEARED",
	&"wave_3_roman": "WAVE III",
	&"wave_3_name": "THE LAST DEFENSE",
	&"wave_3_subtitle": "The Last Defense",
	&"wave_3_cleared": "WAVE 3 CLEARED",
	&"wave_fallback_roman": "WAVE %d",
	&"wave_fallback_cleared": "WAVE %d CLEARED",
	&"wave_cleared_next_sub": "Prepare for the next assault",
	&"wave_cleared_boss_sub": "The Mouse King approaches",

	# --- Tutorial Card & Scout Tracker ---
	&"key_lmb": "LMB",
	&"tut_card_header": "✦ TUTORIAL  ·  STEP %d / %d",
	&"tut_card_skip": "TAB — Skip",
	&"tut_step_move_text": "Look around and walk toward the snow (WASD).",
	&"tut_step_collect_text": "Scoop 2 snowballs from the snow (E).",
	&"tut_step_scout_text": "Stop the scout mouse with snowballs (LMB)!",
	&"tut_step_done_text": "Defend the Toy Castle!",
	&"tut_move_title": "Walk to the snow",
	&"tut_move_detail": "Move with WASD and look around with the mouse",
	&"tut_collect_title": "Gather snowballs",
	&"tut_collect_detail": "Press E near snow (hold up to 5)",
	&"tut_collect_progress": "Snowballs: %d / %d",
	&"tut_scout_title": "Stop the scout!",
	&"tut_scout_detail_need_snow": "Out of snowballs — gather snow [E] and finish the scout",
	&"tut_scout_detail_throw": "Aim at the marker and throw snowballs (2 hits)",
	&"tut_scout_progress": "Hits: %d / %d",
	&"tut_tip_wall_repair": "Damaged walls can be repaired with snow — approach a wall and press R (1 snowball).",
	&"tut_tip_snow_globe": "The Snow Globe restores magical snow every 20 seconds.",
	&"hud_scout_on_screen": "▼  SCOUT  ·  %dm",
	&"hud_scout_off_screen": "%s  ⚔ SCOUT  ·  %dm",

	# --- Castle Walls ---
	&"wall_default": "SNOW WALL",
	&"wall_north": "SNOW WALL (NORTH)",
	&"wall_south": "SNOW WALL (SOUTH)",
	&"wall_east": "SNOW WALL (EAST)",
	&"wall_west": "SNOW WALL (WEST)",
	&"wall_prompt_clear_space": "Clear the space to rebuild the wall",
	&"wall_prompt_restore_lack": "R — Rebuild wall (%d snowballs · not enough)",
	&"wall_prompt_restore": "R — Rebuild wall (%d snowballs)",
	&"wall_prompt_repair_lack": "R — Repair wall (%d snowball · gather snow [E])",
	&"wall_prompt_repair": "R — Repair wall (%d snowball)",
	&"wall_prompt_full": "Wall intact",

	# --- Bottom Control Hints ---
	&"hints_holding": "LMB  Throw   ·   E  Gather   ·   R  Wall   ·   RMB  Aim   ·   V  Camera   ·   ESC  Pause",
	&"hints_empty": "WASD  Move   ·   E  Gather snow   ·   R  Wall   ·   V  Camera   ·   ESC  Pause",
	&"hints_skip_tutorial": "   ·   TAB  Skip tutorial",
	&"hints_skip_prep": "   ·   ENTER  Start wave now",

	# --- Objectives & Gameplay Toasts ---
	&"obj_defend_castle": "Defend the Toy Castle!",
	&"obj_prep_normal": "Preparation: gather snow [E] and repair walls [R].",
	&"obj_prep_boss": "Gather snow and rebuild walls before facing the Mouse King!",
	&"obj_defeat_boss": "Defeat the Mouse King!",
	&"toast_no_snow_nearby": "Move closer to snow to scoop a snowball!",
	&"toast_hands_full": "Hands already full of snowballs (5 / 5)!",
	&"toast_globe_pulse": "The Snow Globe released fresh magical snow!",
	&"toast_wall_destroyed": "A snow wall fell! Press R with 2 snowballs to rebuild it.",
	&"toast_wall_restored": "Snow wall rebuilt!",
	&"toast_wall_need_repair": "Need 1 snowball to repair the wall — gather snow [E]!",
	&"toast_wall_need_restore": "Need 2 snowballs to rebuild the wall — gather snow [E]!",
	&"toast_wall_full": "The snow wall is already at full health.",
	&"toast_wall_blocked_enemy": "Cannot rebuild the wall while mice are in the way!",
	&"toast_wall_blocked_player": "Step back from the wall footprint to rebuild it.",
	&"toast_wind_gust": "A winter gust blew fresh snow in by the window!",
	&"toast_cam_fp": "First-person view (V — toggle)",
	&"toast_cam_iso": "Isometric view (V — toggle)",
	&"toast_click_capture": "Click the game window with LMB to enable mouse look",
	&"toast_boss_phase2": "Phase II: The Mouse King summons reinforcements!",
	&"toast_boss_phase3": "Phase III: The Last Crown — the Mouse King is enraged!",
	&"toast_boss_stunned": "The Mouse King is stunned! Pelt him with snowballs!",
	&"toast_boss_summon": "The Mouse King calls reinforcements!",
	&"toast_player_stunned": "The Mouse King stunned the Nutcracker for %ds — he is heading for the walls!",
	&"toast_boss_aggro_player": "Hit by snow, the Mouse King turns his fury onto the Nutcracker!",
	&"hud_player_stunned_title": "STUNNED",
	&"hud_player_stunned_sub": "The Mouse King is attacking walls & castle · %.1fs",
	&"hud_boss_target_player": "⚔ Target: Nutcracker (stuns for 3s)",
	&"hud_boss_target_siege": "🏰 Target: Walls & Castle (throw snow to pull aggro!)",

	# --- Christmas Blessings (Gifts & Buffs) ---
	&"gift_blue_name": "Ice Rink",
	&"gift_blue_sub": "Icy floor · mice slip & fall",
	&"gift_red_name": "Endless Blizzard",
	&"gift_red_sub": "Unlimited Snowballs",
	&"gift_gold_name": "Christmas Miracle",
	&"gift_gold_banner": "CHRISTMAS MIRACLE",
	&"gift_rarity_common": "COMMON",
	&"gift_rarity_rare": "RARE",
	&"gift_rarity_legendary": "LEGENDARY",
	&"toast_gift_spawn_legendary": "★ The Christmas tree released a LEGENDARY golden gift!",
	&"toast_gift_spawn": "The Christmas tree released a magical gift!",
	&"toast_gift_blue": "❄ Ice Rink: floor frozen for %ds — ordinary mice slip and fall!",
	&"toast_gift_red": "❆ Endless Blizzard: unlimited snowballs for %ds!",
	&"miracle_sub_default": "Ancient Christmas magic clears the battlefield!",
	&"miracle_sub_clear": "Christmas magic clears the battlefield!",
	&"miracle_sub_both": "Mice defeated: %d  ·  Mouse King: -%d HP",
	&"miracle_sub_boss": "The Mouse King took %d magical damage!",
	&"miracle_sub_enemies": "Enemies defeated on the field: %d",

	# --- Pause, Defeat & Victory Overlays ---
	&"pause_subtitle": "Defense of the Toy Castle is paused",
	&"pause_language": "Language",
	&"btn_restart_parlor": "Restart",
	&"btn_replay_intro": "Replay Intro",
	&"defeat_title": "CHRISTMAS LOST",
	&"defeat_subtitle": "The Mouse King's army has destroyed the Toy Castle.",
	&"btn_try_again": "Try Again",
	&"defeat_stats_short": "Enemies defeated: %d",
	&"defeat_stats_full": "Highest wave: %s\nEnemies defeated: %d\nSurvival time: %02d:%02d",
	&"victory_title": "CHRISTMAS SAVED",
	&"victory_subtitle": "The Mouse King is defeated — the Toy Castle and Christmas night are saved!",
	&"victory_stats_short": "Mouse King: Defeated\nMice defeated: %d",
	&"victory_stats_full": "Waves: %d / %d\nMouse King: Defeated\nMice defeated: %d (Soldiers: %d · Archers: %d)\nSnowballs thrown: %d  ·  Walls repaired: %d\nCastle health: %d / %d\nCompletion time: %02d:%02d",
	&"stats_wave_tutorial": "Tutorial",
	&"stats_wave_num": "Wave %d / %d",

	# --- Score & Local Leaderboard ---
	&"hud_score_title": "★ SCORE",
	&"hud_best_score_short": "Best: %s",
	&"score_result_line": "★ SCORE: %s   ·   BEST: %s",
	&"score_new_record": "★ NEW RECORD! ★",
	&"leaderboard_title": "LEADERBOARD (TOP 5)",
	&"leaderboard_entry_win": "#%d  %s pts  ·  Victory (%02d:%02d)",
	&"leaderboard_entry_loss": "#%d  %s pts  ·  Wave %d (%02d:%02d)",
	&"leaderboard_entry_boss": "#%d  %s pts  ·  Boss (%02d:%02d)",
	&"leaderboard_empty": "No records yet",
}

const STRINGS_KK := {
	# --- Legacy / Shared UI keys ---
	&"title": "ЖАҢҒАҚ ШАҚҚЫШ: СОҢҒЫ ҚАР",
	&"subtitle": "Шабуылға қар жинай отырып, жауларға жол ашасың.",
	&"btn_play": "Ойнау",
	&"btn_settings": "Баптаулар",
	&"btn_credits": "Ойын туралы",
	&"btn_back": "Артқа",
	&"btn_skip": "Өткізіп жіберу",
	&"btn_next": "Келесі",
	&"btn_skip_tutorial": "Оқытуды өткізу",
	&"btn_resume": "Жалғастыру",
	&"btn_restart": "Қайта бастау",
	&"btn_play_again": "Қайта ойнау",
	&"btn_main_menu": "Басты мәзір",
	&"btn_to_result": "Нәтижеге",
	&"settings_title": "ДЫБЫС БАПТАУЛАРЫ",
	&"label_music": "Музыка",
	&"label_sfx": "Әсерлер",
	&"credits_text": "ЖАҢҒАҚ ШАҚҚЫШ: СОҢҒЫ ҚАР\nРождестволық геймдев-хакатон (56 сағат)\nТақырыптар: №11 «Жаңғақ шаққыш пен Тышқан патшасы» + №7 «Бәрін қар шешеді»\nҚозғалтқыш: Godot 4.7 · 100% түпнұсқа код және процедуралық дыбыс.",
	&"prologue_1": "Рождество қарсаңында сағат түн ортасын соққанда, шебер Дроссельмейердің ойыншықтары тірілді...",
	&"prologue_2": "Індерден жеті тәжді Тышқан патшасының әскері ағылды. Сиқырлы шар қонақ бөлменің еденіне қар шашты.",
	&"prologue_3": "Ойыншық қамалды қорға! Қар тышқандарды баяулатады — бірақ шабуыл мен қабырға үшін қар жинағанда еден ашылып, жау жылдамдайды.",
	&"epilogue_title": "ҚОНАҚ БӨЛМЕДЕГІ ТАҢ",
	&"epilogue_body": "Жеті алтын тәж еденге шашылды. Мари Жаңғақ шаққышты бар қалпында қабылдады — қарғыс жойылып, Рождество таңы ойыншық қамалға тыныштық әкелді!",
	&"tut_move": "Оқыту 1/4: [WASD] немесе бағыт пернелерімен қозғал",
	&"tut_roll": "Оқыту 2/4: [E] басып, қар домалағын домалат (≥ 15 қар жина)",
	&"tut_launch": "Оқыту 3/4: Оқу тышқанына көздеп, қар добымен құлату үшін [LMB] бас!",
	&"tut_build": "Оқыту 4/4: ≥ 25 қар жинап, [1] бас та, алтын орынға [LMB] шертіп бөгет сал!",
	&"hud_castle": "ҚАМАЛ: %d/%d",
	&"hud_wave": "ТОЛҚЫН %d/%d",
	&"hud_tutorial": "ОҚЫТУ",
	&"hud_boss_intro": "ТЫШҚАН ПАТШАСЫ!",
	&"hud_boss_crowns": "ПАТША · ТӘЖДЕР: %d/7",
	&"hud_snowball": "ҚАР ДОБЫ: %d/100",
	&"hud_ball_none": "Қол бос",
	&"hud_ball_rolling": "Домалап жатыр",
	&"hud_ball_dropped": "Қар добы еденде",
	&"hud_controls": "[WASD] Қозғалыс   [Тінтуір] Көрініс   [E] Қар добы   [LMB] Лақтыру / Қылыш   [1] Бөгет (25)   [2] Мұз (15)   [RMB] Болдырмау   [Esc] Кідіріс",
	&"banner_warning": "⚠ ҚАУІП: %d-толқын — Індер %s (%d сек.)",
	&"banner_heavy_ball": "Ауыр қар добы — кейіпкер баяу қозғалады!",
	&"banner_snow_dilemma": "Қарсыз тышқандар жылдам жүгіреді! Жолдағы қарды сақта.",
	&"banner_emergency_snow": "❄ Дроссельмейердің қар шары солтүстіктегі қарды толықтырады!",
	&"banner_slipper_intro": "Мари туфлиін лақтырды! Жаңғақ шаққыш қылышқа ие болды!",
	&"banner_boss_stunned": "⚔ ПАТША ЕСЕҢГІРЕДІ! Жақындап ҚЫЛЫШПЕН [LMB] ұр!",
	&"banner_build_rejected_snow": "Құрылысқа қар добындағы қар жеткіліксіз!",
	&"banner_build_rejected_slot": "Мұнда салуға болмайды — бос алтын орынды таңда!",
	&"banner_build_rejected_limit": "Бұл түрдегі құрылыстар шегіне жетті!",
	&"pause_title": "КІДІРІС",
	&"result_victory": "ЖЕҢІС!",
	&"result_defeat": "ЖЕҢІЛІС",
	&"reason_boss_defeated": "Тышқан патшасының жеті тәжі құлатылды — қамал құтқарылды!",
	&"reason_base_destroyed": "Ойыншық қамалды тышқандар әскері қиратты.",
	&"reason_night_expired": "Қарғыс жойылмай тұрып таң атты.",
	&"result_stats": "Қамал денсаулығы: %d/100   ·   Ойын уақыты: %s",

	# --- Window & Cinematics ---
	&"window_title": "Жаңғақ шаққыш — Соңғы қар",
	&"intro_date_main": "24 желтоқсан",
	&"intro_date_sub": "Рождество қарсаңы",
	&"intro_title_top": "ЖАҢҒАҚ ШАҚҚЫШ",
	&"intro_title_bottom": "СОҢҒЫ ҚАР",
	&"cinematic_skip_esc": "ESC — Өткізіп жіберу",
	&"cinematic_skip_esc_space": "ESC / Бос орын — Өткізіп жіберу",
	&"boss_name": "Тышқан патшасы",
	&"boss_name_upper": "ТЫШҚАН ПАТШАСЫ",
	&"boss_intro_title": "♛   ТЫШҚАН ПАТШАСЫ   ♛",
	&"boss_seven_crowns_upper": "ЖЕТІ ТӘЖ",
	&"boss_seven_crowns": "Жеті тәж",
	&"victory_cinematic_title": "РОЖДЕСТВО ҚҰТҚАРЫЛДЫ",
	&"victory_cinematic_sub": "Ойыншық қамал құтқарылды",

	# --- Parlor HUD Cards ---
	&"hud_castle_title": "✦ ҚАМАЛ",
	&"hud_globe_title": "❄ ҚАР ШАРЫ",
	&"hud_globe_pulse": "Толқын!",
	&"hud_globe_countdown": "Келесі толқын: %d сек.",
	&"hud_gift_title": "ШЫРША СЫЙЛЫҒЫ",
	&"hud_gift_awakening": "ШЫРША ОЯНЫП ЖАТЫР!",
	&"hud_gift_in_room": "%s БӨЛМЕДЕ СЫЙЛЫҚ БАР",
	&"hud_gift_active_timer": "%s (%d сек.)",
	&"hud_gift_paused": "Кідіріс (%d сек. қалды)",
	&"hud_gift_next": "Келесі сыйлық: %d сек.",
	&"hud_snowballs_title": "❄ ҚАР ДОПТАРЫ:",
	&"hud_snowballs_for_repair": "Жөндеуге: %d/%d",
	&"hud_snowballs_full": "Қол толы",
	&"hud_snowballs_holding": "Қолда: %d дана",
	&"hud_snowballs_empty": "Бос [E]",
	&"hud_seconds_short": "%d сек.",
	&"hud_gift_tracker_on": "%s %d м",
	&"hud_gift_tracker_off": "%s %s %d м",

	# --- Waves & Preparation ---
	&"hud_wave_status_title": "ТОЛҚЫН %d / %d",
	&"hud_wave_enemies_left": "Қалған жаулар: %d",
	&"hud_prep_title": "ДАЙЫНДЫҚ",
	&"hud_prep_boss_title": "ТЫШҚАН ПАТШАСЫ ЖАҚЫНДАП КЕЛЕДІ",
	&"hud_prep_countdown": "Келесі толқын: %d сек.",
	&"hud_prep_boss_countdown": "Бас жаумен шайқас: %d сек.",
	&"wave_1_roman": "I ТОЛҚЫН",
	&"wave_1_name": "АЛҒАШҚЫ ШАБУЫЛ",
	&"wave_1_subtitle": "Алғашқы шабуыл",
	&"wave_1_cleared": "1-ТОЛҚЫН ТОЙТАРЫЛДЫ",
	&"wave_2_roman": "II ТОЛҚЫН",
	&"wave_2_name": "ТАКТИКАЛЫҚ ШАБУЫЛ",
	&"wave_2_subtitle": "Тактикалық шабуыл",
	&"wave_2_cleared": "2-ТОЛҚЫН ТОЙТАРЫЛДЫ",
	&"wave_3_roman": "III ТОЛҚЫН",
	&"wave_3_name": "СОҢҒЫ ҚОРҒАНЫС",
	&"wave_3_subtitle": "Соңғы қорғаныс",
	&"wave_3_cleared": "3-ТОЛҚЫН ТОЙТАРЫЛДЫ",
	&"wave_fallback_roman": "%d-ТОЛҚЫН",
	&"wave_fallback_cleared": "%d-ТОЛҚЫН ТОЙТАРЫЛДЫ",
	&"wave_cleared_next_sub": "Келесі шабуылға дайындалыңыз",
	&"wave_cleared_boss_sub": "Тышқан патшасы жақындап келеді",

	# --- Tutorial Card & Scout Tracker ---
	&"key_lmb": "LMB",
	&"tut_card_header": "✦ ОҚЫТУ  ·  %d / %d ҚАДАМ",
	&"tut_card_skip": "TAB — Өткізу",
	&"tut_step_move_text": "Айналаға қарап, қарға жақындаңыз (WASD).",
	&"tut_step_collect_text": "Қардан 2 қар добын жинаңыз (E).",
	&"tut_step_scout_text": "Барлаушы тышқанды қар доптарымен тоқтатыңыз (LMB)!",
	&"tut_step_done_text": "Ойыншық қамалды қорғаңыз!",
	&"tut_move_title": "Қарға жақындаңыз",
	&"tut_move_detail": "WASD арқылы қозғалып, тінтуірмен айналаға қараңыз",
	&"tut_collect_title": "Қар доптарын жинаңыз",
	&"tut_collect_detail": "Қардың жанында E басыңыз (қолда 5-ке дейін)",
	&"tut_collect_progress": "Қар доптары: %d / %d",
	&"tut_scout_title": "Барлаушыны тоқтатыңыз!",
	&"tut_scout_detail_need_snow": "Қар добы жоқ — қар жинап [E], барлаушыны тоқтатыңыз",
	&"tut_scout_detail_throw": "Белгіге көздеп, қар добын лақтырыңыз (2 тигізу)",
	&"tut_scout_progress": "Тигізу: %d / %d",
	&"tut_tip_wall_repair": "Зақымдалған қабырғаларды қармен жөндеуге болады — қабырғаға жақындап R басыңыз (1 қар добы).",
	&"tut_tip_snow_globe": "Қар шары әр 20 секунд сайын сиқырлы қарды қалпына келтіреді.",
	&"hud_scout_on_screen": "▼  БАРЛАУШЫ  ·  %d м",
	&"hud_scout_off_screen": "%s  ⚔ БАРЛАУШЫ  ·  %d м",

	# --- Castle Walls ---
	&"wall_default": "ҚАР ҚАБЫРҒАСЫ",
	&"wall_north": "ҚАР ҚАБЫРҒАСЫ (СОЛТҮСТІК)",
	&"wall_south": "ҚАР ҚАБЫРҒАСЫ (ОҢТҮСТІК)",
	&"wall_east": "ҚАР ҚАБЫРҒАСЫ (ШЫҒЫС)",
	&"wall_west": "ҚАР ҚАБЫРҒАСЫ (БАТЫС)",
	&"wall_prompt_clear_space": "Қабырғаны қалпына келтіру үшін орынды босатыңыз",
	&"wall_prompt_restore_lack": "R — Қабырғаны қалпына келтіру (%d қар добы · жеткіліксіз)",
	&"wall_prompt_restore": "R — Қабырғаны қалпына келтіру (%d қар добы)",
	&"wall_prompt_repair_lack": "R — Қабырғаны жөндеу (%d қар добы · қар жинаңыз [E])",
	&"wall_prompt_repair": "R — Қабырғаны жөндеу (%d қар добы)",
	&"wall_prompt_full": "Қабырға бүтін",

	# --- Bottom Control Hints ---
	&"hints_holding": "LMB  Лақтыру   ·   E  Жинау   ·   R  Қабырға   ·   RMB  Көздеу   ·   V  Камера   ·   ESC  Кідіріс",
	&"hints_empty": "WASD  Қозғалыс   ·   E  Қар жинау   ·   R  Қабырға   ·   V  Камера   ·   ESC  Кідіріс",
	&"hints_skip_tutorial": "   ·   TAB  Оқытуды өткізу",
	&"hints_skip_prep": "   ·   ENTER  Толқынды қазір бастау",

	# --- Objectives & Gameplay Toasts ---
	&"obj_defend_castle": "Ойыншық қамалды қорғаңыз!",
	&"obj_prep_normal": "Дайындық: қар жинап [E], қабырғаларды жөндеңіз [R].",
	&"obj_prep_boss": "Тышқан патшасымен шайқас алдында қар жинап, қабырғаларды қалпына келтіріңіз!",
	&"obj_defeat_boss": "Тышқан патшасын жеңіңіз!",
	&"toast_no_snow_nearby": "Қар добын алу үшін қарға жақындаңыз!",
	&"toast_hands_full": "Қолда қар доптары толық (5 / 5)!",
	&"toast_globe_pulse": "Қар шары жаңа сиқырлы қар шашты!",
	&"toast_wall_destroyed": "Қар қабырғасы қирады! Қалпына келтіру үшін 2 қар добымен R басыңыз.",
	&"toast_wall_restored": "Қар қабырғасы қалпына келтірілді!",
	&"toast_wall_need_repair": "Қабырғаны жөндеу үшін 1 қар добы керек — қар жинаңыз [E]!",
	&"toast_wall_need_restore": "Қабырғаны қалпына келтіру үшін 2 қар добы керек — қар жинаңыз [E]!",
	&"toast_wall_full": "Қар қабырғасы толық бүтін.",
	&"toast_wall_blocked_enemy": "Орнында тышқандар тұрғанда қабырғаны қалпына келтіруге болмайды!",
	&"toast_wall_blocked_player": "Қабырғаны қалпына келтіру үшін бір қадам артқа шегініңіз.",
	&"toast_wind_gust": "Жел екпіні терезе маңына жаңа қар әкелді!",
	&"toast_cam_fp": "Бірінші жақ көрінісі (V — ауыстыру)",
	&"toast_cam_iso": "Изометриялық көрініс (V — ауыстыру)",
	&"toast_click_capture": "Тінтуірмен қарау үшін ойын терезесін басыңыз",
	&"toast_boss_phase2": "II кезең: Тышқан патшасы қосымша күш шақырады!",
	&"toast_boss_phase3": "III кезең: Соңғы тәж — Тышқан патшасы ашуға мінді!",
	&"toast_boss_stunned": "Тышқан патшасы есеңгіреді! Қар доптарымен атқылаңыз!",
	&"toast_boss_summon": "Тышқан патшасы көмекке шақырады!",
	&"toast_player_stunned": "Тышқан патшасы Щелкунчикті %d сек. есеңгіретті — ол қабырғаларды бұзуға бет алды!",
	&"toast_boss_aggro_player": "Қар тиген Тышқан патшасы ашуланып, Щелкунчикке шабуылдады!",
	&"hud_player_stunned_title": "ЕСЕҢГІРЕДІ",
	&"hud_player_stunned_sub": "Тышқан патшасы қабырғалар мен қамалға шабуылдауда · %.1f с",
	&"hud_boss_target_player": "⚔ Нысана: Щелкунчик (3 сек. есеңгіретеді)",
	&"hud_boss_target_siege": "🏰 Нысана: Қабырғалар мен қамал (алаңдату үшін қар лақтырыңыз!)",

	# --- Christmas Blessings (Gifts & Buffs) ---
	&"gift_blue_name": "Мұз айдыны",
	&"gift_blue_sub": "Едендегі мұз · тышқандар құлайды",
	&"gift_red_name": "Шексіз боран",
	&"gift_red_sub": "Шексіз қар доптары",
	&"gift_gold_name": "Рождество ғажайыбы",
	&"gift_gold_banner": "РОЖДЕСТВО ҒАЖАЙЫБЫ",
	&"gift_rarity_common": "ҚАРАПАЙЫМ",
	&"gift_rarity_rare": "СИРЕК",
	&"gift_rarity_legendary": "АҢЫЗ",
	&"toast_gift_spawn_legendary": "★ Рождество шыршасы АҢЫЗ алтын сыйлық сыйлады!",
	&"toast_gift_spawn": "Рождество шыршасы сиқырлы сыйлық түсірді!",
	&"toast_gift_blue": "❄ Мұз айдыны: еден %d сек. мұзбен жабылды — тышқандар тайып құлайды!",
	&"toast_gift_red": "❆ Шексіз боран: %d сек. бойы шексіз қар доптары!",
	&"miracle_sub_default": "Ежелгі Рождество сиқыры шайқас алаңын тазартады!",
	&"miracle_sub_clear": "Рождество сиқыры шайқас алаңын тазартады!",
	&"miracle_sub_both": "Жеңілген тышқандар: %d  ·  Тышқан патшасы: -%d HP",
	&"miracle_sub_boss": "Тышқан патшасы %d сиқырлы зақым алды!",
	&"miracle_sub_enemies": "Алаңда жеңілген жаулар: %d",

	# --- Pause, Defeat & Victory Overlays ---
	&"pause_subtitle": "Ойыншық қамалды қорғау уақытша тоқтатылды",
	&"pause_language": "Тіл",
	&"btn_restart_parlor": "Қайта бастау",
	&"btn_replay_intro": "Кіріспені қайталау",
	&"defeat_title": "РОЖДЕСТВО ЖОҒАЛДЫ",
	&"defeat_subtitle": "Тышқан патшасының әскері ойыншық қамалды қиратты.",
	&"btn_try_again": "Қайта көру",
	&"defeat_stats_short": "Жеңілген жаулар: %d",
	&"defeat_stats_full": "Ең жоғарғы толқын: %s\nЖеңілген жаулар: %d\nАман қалу уақыты: %02d:%02d",
	&"victory_title": "РОЖДЕСТВО ҚҰТҚАРЫЛДЫ",
	&"victory_subtitle": "Тышқан патшасы жеңілді — ойыншық қамал мен Рождество түні құтқарылды!",
	&"victory_stats_short": "Тышқан патшасы: Жеңілді\nЖеңілген тышқандар: %d",
	&"victory_stats_full": "Толқындар: %d / %d\nТышқан патшасы: Жеңілді\nЖеңілген тышқандар: %d (Сарбаздар: %d · Садақшылар: %d)\nЛақтырылған қар добы: %d  ·  Жөнделген қабырға: %d\nҚамал денсаулығы: %d / %d\nӨту уақыты: %02d:%02d",
	&"stats_wave_tutorial": "Оқыту",
	&"stats_wave_num": "Толқын %d / %d",

	# --- Score & Local Leaderboard ---
	&"hud_score_title": "★ ҰПАЙ",
	&"hud_best_score_short": "Рекорд: %s",
	&"score_result_line": "★ ҰПАЙ: %s   ·   РЕКОРД: %s",
	&"score_new_record": "★ ЖАҢА РЕКОРД! ★",
	&"leaderboard_title": "РЕКОРДТАР КЕСТЕСІ (ТОП-5)",
	&"leaderboard_entry_win": "#%d  %s ұпай  ·  Жеңіс (%02d:%02d)",
	&"leaderboard_entry_loss": "#%d  %s ұпай  ·  Толқын %d (%02d:%02d)",
	&"leaderboard_entry_boss": "#%d  %s ұпай  ·  Босс (%02d:%02d)",
	&"leaderboard_empty": "Әзірге жазбалар жоқ",
}


static func normalize_locale(locale_value: Variant) -> StringName:
	var raw := str(locale_value).strip_edges().to_lower()
	if raw.begins_with("kk") or raw.begins_with("kz"):
		return &"kk"
	if raw.begins_with("en"):
		return &"en"
	if raw.begins_with("ru"):
		return &"ru"
	return &"ru"


static func get_locale() -> StringName:
	return current_locale


static func get_table(locale: StringName = &"") -> Dictionary:
	var loc := current_locale if locale == &"" else normalize_locale(locale)
	match loc:
		&"en":
			return STRINGS_EN
		&"kk":
			return STRINGS_KK
		_:
			return STRINGS_RU


static func ensure_loaded(config_path: String = SETTINGS_PATH) -> StringName:
	if _loaded_from_settings:
		return current_locale
	return load_from_settings(config_path)


static func load_from_settings(config_path: String = SETTINGS_PATH) -> StringName:
	var cfg := ConfigFile.new()
	var err := cfg.load(config_path)
	var next_locale := &"ru"
	if err == OK:
		next_locale = normalize_locale(cfg.get_value("menu", "language", "ru"))
	_loaded_from_settings = true
	return set_locale(next_locale, false, config_path)


static func set_locale(
	locale_value: Variant,
	persist: bool = false,
	config_path: String = SETTINGS_PATH
) -> StringName:
	var normalized := normalize_locale(locale_value)
	var changed := (current_locale != normalized)
	current_locale = normalized
	_loaded_from_settings = true

	if persist:
		save_locale_to_settings(normalized, config_path)

	TranslationServer.set_locale(String(normalized))
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_title(t(&"window_title"))

	if changed:
		_notify_listeners()
	return current_locale


static func save_locale_to_settings(locale_value: Variant, config_path: String = SETTINGS_PATH) -> int:
	var normalized := normalize_locale(locale_value)
	var cfg := ConfigFile.new()
	cfg.load(config_path)
	cfg.set_value("menu", "language", String(normalized))
	return cfg.save(config_path)


static func add_listener(cb: Callable) -> void:
	if not cb.is_valid():
		return
	if not _listeners.has(cb):
		_listeners.append(cb)


static func remove_listener(cb: Callable) -> void:
	_listeners.erase(cb)


static func _notify_listeners() -> void:
	var alive: Array[Callable] = []
	for cb in _listeners:
		if cb.is_valid():
			alive.append(cb)
	_listeners = alive
	for cb in alive:
		cb.call(current_locale)


static func t(key: StringName, args: Array = []) -> String:
	var table: Dictionary = get_table(current_locale)
	var raw_val: Variant = table.get(key, null)
	if raw_val == null:
		raw_val = STRINGS_RU.get(key, String(key))
	var text := String(raw_val)
	if args.is_empty():
		return text
	return text % args


static func make_font_variation(base_font: Font, weight: int = 500, serif: bool = false) -> FontVariation:
	var variation := FontVariation.new()
	variation.base_font = base_font
	var ts := TextServerManager.get_primary_interface()
	if ts != null:
		var wght_tag := ts.name_to_tag("wght")
		if wght_tag != 0:
			variation.variation_opentype = {wght_tag: weight}
	variation.fallbacks = _get_serif_fallbacks() if serif else _get_ui_fallbacks()
	return variation


static func _get_ui_fallbacks() -> Array[Font]:
	if _ui_fallback_fonts.is_empty():
		var sans := SystemFont.new()
		sans.font_names = PackedStringArray(["Segoe UI", "DejaVu Sans", "Noto Sans", "Arial", "sans-serif"])
		var symbols := SystemFont.new()
		symbols.font_names = PackedStringArray(["Segoe UI Symbol", "Apple Symbols", "Noto Sans Symbols", "DejaVu Sans"])
		_ui_fallback_fonts = [sans, symbols]
	return _ui_fallback_fonts


static func _get_serif_fallbacks() -> Array[Font]:
	if _serif_fallback_fonts.is_empty():
		var serif_fb := SystemFont.new()
		serif_fb.font_names = PackedStringArray(["Georgia", "Times New Roman", "Cambria", "DejaVu Serif", "serif"])
		var symbols := SystemFont.new()
		symbols.font_names = PackedStringArray(["Segoe UI Symbol", "Apple Symbols", "Noto Sans Symbols", "DejaVu Sans"])
		_serif_fallback_fonts = [serif_fb, symbols]
	return _serif_fallback_fonts
