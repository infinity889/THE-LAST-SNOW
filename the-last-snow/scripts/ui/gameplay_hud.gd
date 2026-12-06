class_name GameplayHUD
extends CanvasLayer

## Complete Victorian Christmas gameplay HUD, Wave Announcements, Pause overlay,
## Defeat screen, and Victory Results screen for NUTCRACKER: THE LAST SNOW.
## Remains hidden during cinematics and preserves an unobstructed center battlefield.

signal resume_requested()
signal restart_requested(replay_intro: bool)
signal main_menu_requested()

const GiftDefinitionScript := preload("res://scripts/gifts/gift_definition.gd")
const ChristmasGiftScript := preload("res://scripts/gifts/christmas_gift.gd")
const Flags := preload("res://menu/flags.gd")
const ScoreRecordsScript := preload("res://scripts/gameplay/score_records.gd")
const BODY_FONT_FILE := preload("res://fonts/Manrope.ttf")
const DISPLAY_FONT_FILE := preload("res://fonts/CormorantGaramond.ttf")

const COL_GOLD := Color("#D8B86A")
const COL_GOLD_BRIGHT := Color("#F0D48A")
const COL_GOLD_MUTED := Color("#B89852")
const COL_NAVY := Color("#0C1322")
const COL_BURGUNDY := Color("#6E2028")
const COL_CRIMSON := Color("#A8303A")
const COL_AMBER := Color("#DF943E")
const COL_ICE := Color("#8FD4FA")
const COL_SNOW := Color("#EAF4FC")
const COL_IVORY := Color("#F4EFE3")
const COL_IVORY_MUTED := Color("#D7CEBC")
const COL_CROWN_INACTIVE := Color("#3D4254")

var _hud_root: Control = null
var _castle_panel: PanelContainer = null
var _castle_label: Label = null
var _castle_value_label: Label = null
var _castle_bar: ProgressBar = null
var _castle_fill_style: StyleBoxFlat = null

var _globe_panel: PanelContainer = null
var _globe_label: Label = null
var _globe_value_label: Label = null
var _globe_bar: ProgressBar = null
var _globe_fill_style: StyleBoxFlat = null

# Christmas Blessings gift countdown card (top-left under Snow Globe)
var _gift_panel: PanelContainer = null
var _gift_panel_style_normal: StyleBoxFlat = null
var _gift_panel_style_urgent: StyleBoxFlat = null
var _gift_panel_style_active: StyleBoxFlat = null
var _gift_title_label: Label = null
var _gift_value_label: Label = null
var _gift_bar: ProgressBar = null
var _gift_fill_style: StyleBoxFlat = null
var _gift_urgent_active: bool = false
var _target_gift_val: float = 0.0

# Active Christmas Blessing buff cards (top-right under Snowball Inventory)
var _buffs_container: VBoxContainer = null
var _buff_cards: Dictionary = {}

# Unlimited throwing ammo HUD override (Endless Blizzard)
var _unlimited_ammo_active: bool = false
var _last_real_snowball_count: int = 0
var _last_max_snowball_count: int = 5
var _snowball_bar_fill_style: StyleBoxFlat = null

# First-person world/off-screen gift tracker indicator
var _gift_tracker_panel: PanelContainer = null
var _gift_tracker_style: StyleBoxFlat = null
var _gift_tracker_label: Label = null

# Dedicated 3-step Tutorial Card (top-center) & Scout Target Marker (world/off-screen)
var _tutorial_panel: PanelContainer = null
var _tutorial_panel_style: StyleBoxFlat = null
var _tutorial_step_label: Label = null
var _tutorial_skip_label: Label = null
var _tutorial_keys_row: HBoxContainer = null
var _tutorial_title_label: Label = null
var _tutorial_detail_label: Label = null
var _tutorial_bar: ProgressBar = null
var _tutorial_bar_fill_style: StyleBoxFlat = null
var _tutorial_progress_label: Label = null
var _tutorial_displayed_keys: Array[String] = []
var _target_tutorial_val: float = 0.0
var _tutorial_flash_timer: float = 0.0
var _font_display: Font = null
var _font_ui_bold: Font = null
var _font_ui_med: Font = null

var _scout_tracker_panel: PanelContainer = null
var _scout_tracker_style: StyleBoxFlat = null
var _scout_tracker_label: Label = null
var _scout_tracker_urgent: bool = false

var _wave_panel: PanelContainer = null
var _wave_title_label: Label = null
var _wave_detail_label: Label = null
var _wave_panel_style_normal: StyleBoxFlat = null
var _wave_panel_style_prep: StyleBoxFlat = null
var _wave_panel_style_warning: StyleBoxFlat = null
var _prep_urgent_active: bool = false

var _wall_prompt_panel: PanelContainer = null
var _wall_prompt_title: Label = null
var _wall_prompt_hp_label: Label = null
var _wall_prompt_bar: ProgressBar = null
var _wall_prompt_bar_fill: StyleBoxFlat = null
var _wall_prompt_action_label: Label = null

var _objective_panel: PanelContainer = null
var _objective_label: Label = null
var _objective_style_normal: StyleBoxFlat = null
var _objective_style_toast: StyleBoxFlat = null

var _snowball_label: Label = null
var _snowball_value_label: Label = null
var _snowball_bar: ProgressBar = null
var _snowball_slot_icons: Array[Panel] = []
var _snowball_slot_filled_style: StyleBoxFlat = null
var _snowball_slot_empty_style: StyleBoxFlat = null
var _speed_label: Label = null
var _speed_bar: ProgressBar = null
var _speed_fill_style: StyleBoxFlat = null
var _score_panel: PanelContainer = null
var _score_title_label: Label = null
var _score_value_label: Label = null
var _score_best_label: Label = null
var _last_score: int = 0
var _last_best_score: int = 0

var _hints_panel: PanelContainer = null
var _hints_label: Label = null
var _crosshair_root: Control = null
var _crosshair_parts: Array[ColorRect] = []
var _is_first_person_hud: bool = true
var _is_holding_snowball_hud: bool = false
var _tutorial_skip_hint_active: bool = false
var _prep_skip_hint_active: bool = false

# Non-blocking Wave Announcement card
var _announce_root: CenterContainer = null
var _announce_panel: PanelContainer = null
var _announce_panel_style_normal: StyleBoxFlat = null
var _announce_panel_style_miracle: StyleBoxFlat = null
var _announce_title: Label = null
var _announce_subtitle: Label = null
var _announce_timer: float = 0.0
var _announce_duration: float = 2.6

var _pause_overlay: ColorRect = null
var _pause_lang_label: Label = null
var _pause_lang_picker: OptionButton = null
var _defeat_overlay: ColorRect = null
var _defeat_score_label: Label = null
var _defeat_new_record_label: Label = null
var _defeat_stats_label: Label = null
var _defeat_board_panel: PanelContainer = null
var _defeat_board_title: Label = null
var _defeat_board_body: Label = null
var _victory_overlay: ColorRect = null
var _victory_score_label: Label = null
var _victory_new_record_label: Label = null
var _victory_stats_label: Label = null
var _victory_board_panel: PanelContainer = null
var _victory_board_title: Label = null
var _victory_board_body: Label = null
var _modal_refs: Dictionary = {}

# Cached dynamic state for live locale switching
var _last_wave_mode: String = ""
var _last_wave_number: int = 1
var _last_total_waves: int = 3
var _last_remaining_enemies: int = 0
var _last_prep_seconds: float = 0.0
var _last_prep_is_boss: bool = false
var _last_globe_time_rem: float = 20.0
var _last_globe_interval: float = 20.0
var _last_globe_progress: float = 0.0
var _last_globe_pulsing: bool = false
var _last_globe_anticipation: bool = false
var _last_defeat_count: int = 0
var _last_defeat_stats: Dictionary = {}
var _last_victory_count: int = 0
var _last_victory_stats: Dictionary = {}

var _boss_panel: PanelContainer = null
var _boss_label: Label = null
var _boss_crowns_label: Label = null
var _boss_crown_icons: Array[Label] = []
var _boss_bar: ProgressBar = null
var _boss_target_label: Label = null
var _boss_targeting_player: bool = true
var _target_boss_val: float = 300.0

var _player_stun_root: Control = null
var _player_stun_vignette: ColorRect = null
var _player_stun_panel: PanelContainer = null
var _player_stun_title_label: Label = null
var _player_stun_sub_label: Label = null
var _player_stun_bar: ProgressBar = null
var _last_player_stun_rem: float = 0.0
var _last_player_stun_total: float = 3.0

var _current_objective_text: String = ""
var _toast_timer: float = 0.0
var _toast_fade_t: float = 0.0
var _castle_hp_ratio: float = 1.0
var _ui_time: float = 0.0
var _target_castle_val: float = 100.0
var _target_snowball_val: float = 0.0
var _target_globe_val: float = 0.0
var _globe_anticipation_active: bool = false


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	Loc.ensure_loaded()
	_build_ui()
	apply_localization()
	Loc.add_listener(_on_locale_changed)
	set_hud_visible(false)
	set_pause_visible(false)
	set_defeat_visible(false)
	set_victory_visible(false)
	set_boss_bar_visible(false)
	hide_wave_announcement()


func _exit_tree() -> void:
	Loc.remove_listener(_on_locale_changed)


func _on_locale_changed(_locale: StringName) -> void:
	apply_localization()


func apply_localization() -> void:
	if _castle_label != null:
		_castle_label.text = Loc.t(&"hud_castle_title")
	if _globe_label != null:
		_globe_label.text = Loc.t(&"hud_globe_title")
	if _boss_label != null:
		_boss_label.text = Loc.t(&"boss_name_upper")
	if _boss_target_label != null:
		update_boss_target_mode(_boss_targeting_player)
	if _player_stun_title_label != null:
		_player_stun_title_label.text = "✦  %s  ✦" % Loc.t(&"hud_player_stunned_title")
	if _player_stun_root != null and _player_stun_root.visible:
		update_player_stun(_last_player_stun_rem, _last_player_stun_total)
	if _snowball_label != null:
		_snowball_label.text = Loc.t(&"hud_snowballs_title")
	if _score_title_label != null:
		_score_title_label.text = Loc.t(&"hud_score_title")
	update_score(_last_score, _last_best_score)
	if _tutorial_skip_label != null:
		_tutorial_skip_label.text = Loc.t(&"tut_card_skip")
	if _pause_lang_label != null:
		_pause_lang_label.text = Loc.t(&"pause_language")
	if _pause_lang_picker != null:
		var loc_idx := Loc.SUPPORTED_LOCALES.find(Loc.get_locale())
		if loc_idx >= 0 and _pause_lang_picker.selected != loc_idx:
			_pause_lang_picker.select(loc_idx)

	for modal_key in _modal_refs.keys():
		var info: Dictionary = _modal_refs[modal_key]
		var title_lbl: Label = info.get("title", null)
		if title_lbl != null:
			title_lbl.text = Loc.t(info["title_key"])
		var sub_lbl: Label = info.get("subtitle", null)
		if sub_lbl != null:
			sub_lbl.text = Loc.t(info["subtitle_key"])
		var btns: Array = info.get("buttons", [])
		for binfo in btns:
			var btn: Button = binfo["button"]
			if btn != null:
				btn.text = Loc.t(binfo["text_key"])

	_apply_snowball_card_display(_last_real_snowball_count, _last_max_snowball_count)
	_refresh_hints_text()
	update_snow_globe(
		_last_globe_time_rem,
		_last_globe_interval,
		_last_globe_progress,
		_last_globe_pulsing,
		_last_globe_anticipation
	)
	if _wave_panel != null and _wave_panel.visible:
		if _last_wave_mode == "wave":
			update_wave_status(_last_wave_number, _last_total_waves, _last_remaining_enemies)
		elif _last_wave_mode == "prep":
			update_preparation_countdown(_last_prep_seconds, _last_prep_is_boss)
	if _defeat_overlay != null and _defeat_overlay.visible:
		_render_defeat_stats(_last_defeat_count, _last_defeat_stats)
	if _victory_overlay != null and _victory_overlay.visible:
		_render_victory_stats(_last_victory_count, _last_victory_stats)


func _on_pause_language_selected(index: int) -> void:
	if index < 0 or index >= Loc.SUPPORTED_LOCALES.size():
		return
	Loc.set_locale(Loc.SUPPORTED_LOCALES[index], true)


func _process(delta: float) -> void:
	_ui_time += delta

	# Smooth restrained progress bar interpolation
	if _castle_bar != null:
		_castle_bar.value = lerpf(_castle_bar.value, _target_castle_val, clampf(delta * 10.0, 0.0, 1.0))
	if _snowball_bar != null:
		_snowball_bar.value = lerpf(_snowball_bar.value, _target_snowball_val, clampf(delta * 12.0, 0.0, 1.0))
	if _boss_bar != null:
		_boss_bar.value = lerpf(_boss_bar.value, _target_boss_val, clampf(delta * 10.0, 0.0, 1.0))
	if _globe_bar != null:
		_globe_bar.value = lerpf(_globe_bar.value, _target_globe_val, clampf(delta * 10.0, 0.0, 1.0))
	if _gift_bar != null:
		_gift_bar.value = lerpf(_gift_bar.value, _target_gift_val, clampf(delta * 10.0, 0.0, 1.0))
	if _tutorial_bar != null:
		_tutorial_bar.value = lerpf(_tutorial_bar.value, _target_tutorial_val, clampf(delta * 12.0, 0.0, 1.0))
	if _tutorial_flash_timer > 0.0 and _tutorial_panel_style != null:
		_tutorial_flash_timer = maxf(0.0, _tutorial_flash_timer - delta)
		var flash_u := clampf(_tutorial_flash_timer / 0.55, 0.0, 1.0)
		_tutorial_panel_style.border_color = COL_GOLD.lerp(Color("#FFF2B8"), flash_u)
	if _scout_tracker_panel != null and _scout_tracker_panel.visible and _scout_tracker_style != null:
		var spulse := 0.5 + 0.5 * sin(_ui_time * (7.5 if _scout_tracker_urgent else 4.2))
		var base_b := Color("#EE6A58") if _scout_tracker_urgent else COL_AMBER
		var hi_b := COL_GOLD_BRIGHT if _scout_tracker_urgent else COL_GOLD
		_scout_tracker_style.border_color = base_b.lerp(hi_b, spulse * 0.55)
	if _gift_urgent_active and _gift_panel != null and _gift_panel.visible and _gift_value_label != null:
		var gift_p := 0.5 + 0.5 * sin(_ui_time * 8.0)
		_gift_value_label.add_theme_color_override("font_color", COL_GOLD_BRIGHT.lerp(Color("#FFF5CC"), gift_p))
		if _gift_fill_style != null:
			_gift_fill_style.bg_color = COL_GOLD.lerp(COL_GOLD_BRIGHT, gift_p)
	if _globe_fill_style != null and _globe_anticipation_active:
		var g_pulse := 0.5 + 0.5 * sin(_ui_time * 7.0)
		_globe_fill_style.bg_color = COL_ICE.lerp(COL_GOLD, g_pulse * 0.55)

	# Subtle restrained pulse on castle bar when critically low
	if _castle_fill_style != null and _castle_hp_ratio < 0.38:
		var pulse := 0.5 + 0.5 * sin(_ui_time * 5.0)
		_castle_fill_style.bg_color = COL_CRIMSON.lerp(Color("#D6484E"), pulse * 0.45)

	# Final 3-second preparation warning pulse
	if _prep_urgent_active and _wave_panel != null and _wave_panel.visible and _wave_detail_label != null:
		var wpulse := 0.5 + 0.5 * sin(_ui_time * 8.5)
		_wave_detail_label.add_theme_color_override("font_color", COL_GOLD_BRIGHT.lerp(Color("#FF7A7A"), wpulse))

	# Unified top-center ribbon toast timer -> smoothly reverts to active objective/tutorial
	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_fade_t < 1.0:
			_toast_fade_t = minf(1.0, _toast_fade_t + delta * 6.0)
			if _objective_panel != null:
				_objective_panel.modulate.a = lerpf(0.72, 1.0, _toast_fade_t)
		if _toast_timer <= 0.0:
			_apply_banner_state(false, "")

	# Smooth non-blocking Wave Announcement fade-in / hold / fade-out
	if _announce_timer > 0.0 and _announce_root != null:
		_announce_timer = maxf(0.0, _announce_timer - delta)
		var elapsed := _announce_duration - _announce_timer
		var alpha := 1.0
		if elapsed < 0.35:
			alpha = clampf(elapsed / 0.35, 0.0, 1.0)
		elif _announce_timer < 0.55:
			alpha = clampf(_announce_timer / 0.55, 0.0, 1.0)
		_announce_root.modulate.a = alpha
		if _announce_timer <= 0.0:
			_announce_root.visible = false


func set_hud_visible(vis: bool) -> void:
	if _hud_root != null:
		_hud_root.visible = vis
	if not vis:
		hide_wave_announcement()
		hide_gift_tracker()
		hide_scout_tracker()
		update_player_stun(0.0, 3.0)
	_sync_crosshair_visibility()


func set_first_person_mode(enabled: bool) -> void:
	_is_first_person_hud = enabled
	_sync_crosshair_visibility()
	_refresh_hints_text()


func set_tutorial_skip_hint(enabled: bool) -> void:
	_tutorial_skip_hint_active = enabled
	_refresh_hints_text()


func set_preparation_skip_hint(enabled: bool) -> void:
	_prep_skip_hint_active = enabled
	_refresh_hints_text()


func is_crosshair_visible() -> bool:
	return _crosshair_root != null and _crosshair_root.visible


func _sync_crosshair_visibility() -> void:
	if _crosshair_root == null:
		return
	var hud_on := _hud_root != null and _hud_root.visible
	var pause_on := _pause_overlay != null and _pause_overlay.visible
	var defeat_on := _defeat_overlay != null and _defeat_overlay.visible
	var victory_on := _victory_overlay != null and _victory_overlay.visible
	_crosshair_root.visible = hud_on and _is_first_person_hud and not pause_on and not defeat_on and not victory_on


func set_pause_visible(vis: bool) -> void:
	if _pause_overlay != null:
		_pause_overlay.visible = vis
	if vis:
		hide_wave_announcement()
		hide_scout_tracker()
	if not vis and is_inside_tree():
		var vp := get_viewport()
		if vp != null:
			vp.gui_release_focus()
	_sync_crosshair_visibility()


func set_defeat_visible(vis: bool, defeated_count: int = 0, stats: Dictionary = {}) -> void:
	if _defeat_overlay != null:
		_defeat_overlay.visible = vis
	if vis:
		_last_defeat_count = defeated_count
		_last_defeat_stats = stats.duplicate()
		hide_wave_announcement()
		hide_tutorial_card()
		hide_scout_tracker()
		_render_defeat_stats(defeated_count, stats)
	if not vis and is_inside_tree():
		var vp := get_viewport()
		if vp != null:
			vp.gui_release_focus()
	_sync_crosshair_visibility()


func update_score(current_score: int, best_score: int) -> void:
	_last_score = maxi(0, current_score)
	_last_best_score = maxi(0, best_score)
	if _score_title_label != null:
		_score_title_label.text = Loc.t(&"hud_score_title")
	if _score_value_label != null:
		_score_value_label.text = ScoreRecordsScript.format_score(_last_score)
	if _score_best_label != null:
		_score_best_label.visible = _last_best_score > 0
		_score_best_label.text = Loc.t(&"hud_best_score_short", [ScoreRecordsScript.format_score(_last_best_score)])


func _format_leaderboard_text(board_raw: Variant) -> String:
	if not (board_raw is Array) or (board_raw as Array).is_empty():
		return Loc.t(&"leaderboard_empty")
	var lines: PackedStringArray = PackedStringArray()
	var arr: Array = board_raw
	var limit := mini(5, arr.size())
	for i in range(limit):
		var item: Variant = arr[i]
		if not (item is Dictionary):
			continue
		var d: Dictionary = item
		var sc_str := ScoreRecordsScript.format_score(int(d.get("score", 0)))
		var tsec := maxi(0, int(d.get("time_sec", 0)))
		var mm := tsec / 60
		var ss := tsec % 60
		if bool(d.get("victory", false)):
			lines.append(Loc.t(&"leaderboard_entry_win", [i + 1, sc_str, mm, ss]))
		else:
			var w := int(d.get("wave", 1))
			if w >= 4:
				lines.append(Loc.t(&"leaderboard_entry_boss", [i + 1, sc_str, mm, ss]))
			else:
				lines.append(Loc.t(&"leaderboard_entry_loss", [i + 1, sc_str, maxi(1, w), mm, ss]))
	return "\n".join(lines) if not lines.is_empty() else Loc.t(&"leaderboard_empty")


func _render_score_and_leaderboard(
	score_lbl: Label,
	new_rec_lbl: Label,
	board_panel: PanelContainer,
	board_title: Label,
	board_body: Label,
	stats: Dictionary
) -> void:
	var has_score := stats.has("score")
	if score_lbl != null:
		score_lbl.visible = has_score
		if has_score:
			var sc := ScoreRecordsScript.format_score(int(stats.get("score", 0)))
			var bst := ScoreRecordsScript.format_score(int(stats.get("best_score", 0)))
			score_lbl.text = Loc.t(&"score_result_line", [sc, bst])
	if new_rec_lbl != null:
		var is_nr := bool(stats.get("is_new_record", false))
		new_rec_lbl.visible = has_score and is_nr
		new_rec_lbl.text = Loc.t(&"score_new_record")
	if board_panel != null:
		var board_raw: Variant = stats.get("leaderboard", [])
		var show_board := has_score and (board_raw is Array) and not (board_raw as Array).is_empty()
		board_panel.visible = show_board
		if show_board:
			if board_title != null:
				board_title.text = Loc.t(&"leaderboard_title")
			if board_body != null:
				board_body.text = _format_leaderboard_text(board_raw)


func _render_defeat_stats(defeated_count: int, stats: Dictionary) -> void:
	_render_score_and_leaderboard(
		_defeat_score_label,
		_defeat_new_record_label,
		_defeat_board_panel,
		_defeat_board_title,
		_defeat_board_body,
		stats
	)
	if _defeat_stats_label == null:
		return
	if stats.is_empty():
		_defeat_stats_label.text = Loc.t(&"defeat_stats_short", [defeated_count])
	else:
		var highest_wave := String(stats.get("highest_wave_label", Loc.t(&"stats_wave_num", [1, 3])))
		var total_def := int(stats.get("total_defeated", defeated_count))
		var secs := int(floorf(float(stats.get("time_seconds", 0.0))))
		_defeat_stats_label.text = Loc.t(
			&"defeat_stats_full",
			[highest_wave, total_def, secs / 60, secs % 60]
		)


func set_victory_visible(vis: bool, defeated_count: int = 0, stats: Dictionary = {}) -> void:
	if _victory_overlay != null:
		_victory_overlay.visible = vis
	if vis:
		_last_victory_count = defeated_count
		_last_victory_stats = stats.duplicate()
		hide_wave_announcement()
		hide_tutorial_card()
		hide_scout_tracker()
		_render_victory_stats(defeated_count, stats)
	if not vis and is_inside_tree():
		var vp := get_viewport()
		if vp != null:
			vp.gui_release_focus()
	_sync_crosshair_visibility()


func _render_victory_stats(defeated_count: int, stats: Dictionary) -> void:
	_render_score_and_leaderboard(
		_victory_score_label,
		_victory_new_record_label,
		_victory_board_panel,
		_victory_board_title,
		_victory_board_body,
		stats
	)
	if _victory_stats_label == null:
		return
	if stats.is_empty():
		_victory_stats_label.text = Loc.t(&"victory_stats_short", [defeated_count])
	else:
		var waves_done := int(stats.get("waves_completed", 3))
		var total_waves := int(stats.get("total_waves", 3))
		var soldiers := int(stats.get("soldiers_defeated", 0))
		var archers := int(stats.get("archers_defeated", 0))
		var total_mice := int(stats.get("total_defeated", defeated_count))
		var thrown := int(stats.get("snowballs_thrown", 0))
		var repaired := int(stats.get("walls_repaired", 0))
		var castle_hp := int(roundf(float(stats.get("castle_hp", 0.0))))
		var castle_max := int(roundf(float(stats.get("castle_max_hp", 100.0))))
		var secs := int(floorf(float(stats.get("time_seconds", 0.0))))
		_victory_stats_label.text = Loc.t(
			&"victory_stats_full",
			[waves_done, total_waves, total_mice, soldiers, archers, thrown, repaired, castle_hp, castle_max, secs / 60, secs % 60]
		)


func update_wave_status(wave_number: int, total_waves: int, remaining_enemies: int) -> void:
	_prep_urgent_active = false
	_last_wave_mode = "wave"
	_last_wave_number = wave_number
	_last_total_waves = total_waves
	_last_remaining_enemies = remaining_enemies
	if _wave_panel == null:
		return
	_wave_panel.visible = true
	if _wave_panel_style_normal != null:
		_wave_panel.add_theme_stylebox_override("panel", _wave_panel_style_normal)
	if _wave_title_label != null:
		_wave_title_label.text = Loc.t(&"hud_wave_status_title", [wave_number, total_waves])
		_wave_title_label.add_theme_color_override("font_color", COL_GOLD)
	if _wave_detail_label != null:
		_wave_detail_label.text = Loc.t(&"hud_wave_enemies_left", [maxi(0, remaining_enemies)])
		_wave_detail_label.add_theme_color_override("font_color", COL_IVORY)


func update_preparation_countdown(seconds_left: float, is_boss_prep: bool = false) -> void:
	_last_wave_mode = "prep"
	_last_prep_seconds = seconds_left
	_last_prep_is_boss = is_boss_prep
	if _wave_panel == null:
		return
	_wave_panel.visible = true
	var secs := maxi(0, int(ceilf(seconds_left)))
	var urgent := seconds_left > 0.0 and seconds_left <= 3.0
	_prep_urgent_active = urgent
	if urgent and _wave_panel_style_warning != null:
		_wave_panel.add_theme_stylebox_override("panel", _wave_panel_style_warning)
	elif _wave_panel_style_prep != null:
		_wave_panel.add_theme_stylebox_override("panel", _wave_panel_style_prep)

	if _wave_title_label != null:
		_wave_title_label.text = Loc.t(&"hud_prep_boss_title") if is_boss_prep else Loc.t(&"hud_prep_title")
		_wave_title_label.add_theme_color_override("font_color", COL_GOLD_BRIGHT if is_boss_prep else COL_ICE)
	if _wave_detail_label != null:
		_wave_detail_label.text = (
			Loc.t(&"hud_prep_boss_countdown", [secs])
			if is_boss_prep
			else Loc.t(&"hud_prep_countdown", [secs])
		)
		if not urgent:
			_wave_detail_label.add_theme_color_override("font_color", COL_IVORY)


func hide_wave_status() -> void:
	_prep_urgent_active = false
	_last_wave_mode = ""
	if _wave_panel != null:
		_wave_panel.visible = false


func show_wave_announcement(title_text: String, subtitle_text: String = "", duration: float = 2.6) -> void:
	if _announce_root == null or _announce_title == null:
		return
	if _announce_panel != null and _announce_panel_style_normal != null:
		_announce_panel.add_theme_stylebox_override("panel", _announce_panel_style_normal)
	_announce_title.add_theme_color_override("font_color", COL_GOLD_BRIGHT)
	_announce_title.text = title_text
	if _announce_subtitle != null:
		_announce_subtitle.text = subtitle_text
		_announce_subtitle.visible = not subtitle_text.is_empty()
		_announce_subtitle.add_theme_color_override("font_color", COL_ICE)
	_announce_duration = maxf(1.2, duration)
	_announce_timer = _announce_duration
	_announce_root.modulate.a = 0.0
	_announce_root.visible = true


func show_miracle_announcement(title_text: String = "", subtitle_text: String = "", duration: float = 2.8) -> void:
	if _announce_root == null or _announce_title == null:
		return
	var resolved_title := title_text if not title_text.is_empty() else Loc.t(&"gift_gold_banner")
	var resolved_sub := subtitle_text if not subtitle_text.is_empty() else Loc.t(&"miracle_sub_default")
	if _announce_panel != null and _announce_panel_style_miracle != null:
		_announce_panel.add_theme_stylebox_override("panel", _announce_panel_style_miracle)
	_announce_title.add_theme_color_override("font_color", Color("#FFE39A"))
	_announce_title.text = "★  %s  ★" % resolved_title
	if _announce_subtitle != null:
		_announce_subtitle.text = resolved_sub
		_announce_subtitle.visible = not resolved_sub.is_empty()
		_announce_subtitle.add_theme_color_override("font_color", COL_IVORY)
	_announce_duration = maxf(1.4, duration)
	_announce_timer = _announce_duration
	_announce_root.modulate.a = 0.0
	_announce_root.visible = true


func hide_wave_announcement() -> void:
	_announce_timer = 0.0
	if _announce_root != null:
		_announce_root.visible = false
		_announce_root.modulate.a = 0.0


func set_boss_bar_visible(vis: bool) -> void:
	if _boss_panel != null:
		_boss_panel.visible = vis


func update_boss_target_mode(targeting_player: bool) -> void:
	_boss_targeting_player = targeting_player
	if _boss_target_label == null:
		return
	if targeting_player:
		_boss_target_label.text = Loc.t(&"hud_boss_target_player")
		_boss_target_label.add_theme_color_override("font_color", Color("#FF9B71"))
	else:
		_boss_target_label.text = Loc.t(&"hud_boss_target_siege")
		_boss_target_label.add_theme_color_override("font_color", COL_ICE)


func update_player_stun(time_remaining: float, total_duration: float = 3.0) -> void:
	_last_player_stun_rem = maxf(0.0, time_remaining)
	_last_player_stun_total = maxf(0.1, total_duration)
	if _player_stun_root == null:
		return
	var active := _last_player_stun_rem > 0.001
	_player_stun_root.visible = active
	if not active:
		return
	var ratio := clampf(_last_player_stun_rem / _last_player_stun_total, 0.0, 1.0)
	if _player_stun_title_label != null:
		_player_stun_title_label.text = "✦  %s  ✦" % Loc.t(&"hud_player_stunned_title")
	if _player_stun_sub_label != null:
		_player_stun_sub_label.text = Loc.t(&"hud_player_stunned_sub", [_last_player_stun_rem])
	if _player_stun_bar != null:
		_player_stun_bar.max_value = _last_player_stun_total
		_player_stun_bar.value = _last_player_stun_rem
	if _player_stun_vignette != null:
		var pulse := 0.5 + 0.5 * sin(_ui_time * 9.0)
		_player_stun_vignette.color = Color(0.95, 0.72, 0.24, lerpf(0.08, 0.20, ratio) + pulse * 0.03)


func is_player_stun_visible() -> bool:
	return _player_stun_root != null and _player_stun_root.visible


func update_boss_health(current_hp: float, max_hp: float, crowns_left: int) -> void:
	var max_safe := maxf(1.0, max_hp)
	var clamped_crowns := clampi(crowns_left, 0, 7)
	_target_boss_val = clampf(current_hp, 0.0, max_safe)
	if _boss_bar != null:
		_boss_bar.max_value = max_safe
		if absf(_boss_bar.value - _target_boss_val) > max_safe * 0.5:
			_boss_bar.value = _target_boss_val
	if _boss_crowns_label != null:
		_boss_crowns_label.text = "♛ %d / 7" % clamped_crowns
	for i in range(_boss_crown_icons.size()):
		var icon := _boss_crown_icons[i]
		var active := i < clamped_crowns
		icon.add_theme_color_override("font_color", COL_GOLD_BRIGHT if active else COL_CROWN_INACTIVE)
		icon.modulate.a = 1.0 if active else 0.42


func get_active_crown_icon_count() -> int:
	var count := 0
	for icon in _boss_crown_icons:
		if icon != null and icon.modulate.a > 0.7:
			count += 1
	return count


func update_castle_health(current: float, maximum: float) -> void:
	var max_safe := maxf(1.0, maximum)
	_castle_hp_ratio = clampf(current / max_safe, 0.0, 1.0)
	_target_castle_val = clampf(current, 0.0, max_safe)
	if _castle_value_label != null:
		_castle_value_label.text = "%d / %d" % [int(roundf(current)), int(roundf(maximum))]
	if _castle_bar != null:
		_castle_bar.max_value = max_safe
		if absf(_castle_bar.value - _target_castle_val) > max_safe * 0.5:
			_castle_bar.value = _target_castle_val
	if _castle_fill_style != null and _castle_hp_ratio >= 0.38:
		_castle_fill_style.bg_color = COL_CRIMSON.lerp(Color("#B83B40"), _castle_hp_ratio * 0.4)


func update_snow_globe(
	time_remaining: float,
	_interval: float,
	progress: float,
	is_pulsing: bool = false,
	is_anticipation: bool = false
) -> void:
	_last_globe_time_rem = time_remaining
	_last_globe_interval = _interval
	_last_globe_progress = progress
	_last_globe_pulsing = is_pulsing
	_last_globe_anticipation = is_anticipation
	var clamped_p := clampf(progress, 0.0, 1.0)
	_target_globe_val = clamped_p * 100.0
	_globe_anticipation_active = is_anticipation and not is_pulsing
	if _globe_bar != null:
		if absf(_globe_bar.value - _target_globe_val) > 60.0:
			_globe_bar.value = _target_globe_val
	if _globe_value_label != null:
		if is_pulsing:
			_globe_value_label.text = Loc.t(&"hud_globe_pulse")
			_globe_value_label.add_theme_color_override("font_color", COL_GOLD)
		else:
			var secs := maxi(0, int(ceilf(time_remaining)))
			_globe_value_label.text = Loc.t(&"hud_globe_countdown", [secs])
			_globe_value_label.add_theme_color_override("font_color", COL_GOLD if is_anticipation else COL_SNOW)
	if _globe_fill_style != null and not _globe_anticipation_active:
		_globe_fill_style.bg_color = COL_GOLD if is_pulsing else COL_ICE


func update_wall_prompt(payload: Dictionary) -> void:
	if _wall_prompt_panel == null:
		return
	var vis := bool(payload.get("visible", false))
	_wall_prompt_panel.visible = vis
	if not vis:
		return
	var cur_hp := float(payload.get("current_hp", 0.0))
	var max_hp := maxf(1.0, float(payload.get("max_hp", 100.0)))
	var ratio := clampf(cur_hp / max_hp, 0.0, 1.0)
	if _wall_prompt_title != null:
		_wall_prompt_title.text = "❄ %s" % String(payload.get("wall_name", Loc.t(&"wall_default")))
	if _wall_prompt_hp_label != null:
		_wall_prompt_hp_label.text = "%d / %d" % [int(roundf(cur_hp)), int(roundf(max_hp))]
	if _wall_prompt_bar != null:
		_wall_prompt_bar.max_value = max_hp
		_wall_prompt_bar.value = cur_hp
	if _wall_prompt_bar_fill != null:
		if ratio > 0.55:
			_wall_prompt_bar_fill.bg_color = COL_ICE
		elif ratio > 0.25:
			_wall_prompt_bar_fill.bg_color = COL_AMBER
		else:
			_wall_prompt_bar_fill.bg_color = COL_CRIMSON
	if _wall_prompt_action_label != null:
		var prompt_txt := String(payload.get("prompt_text", ""))
		_wall_prompt_action_label.text = prompt_txt
		var can_act := bool(payload.get("can_act", false))
		var is_full := bool(payload.get("is_full", false))
		var col := COL_GOLD if can_act else (COL_ICE if is_full else COL_IVORY_MUTED)
		_wall_prompt_action_label.add_theme_color_override("font_color", col)


func update_objective(text: String) -> void:
	_current_objective_text = text
	if _toast_timer <= 0.0:
		_apply_banner_state(false, "")


func update_snowball(snowball_count: float, max_snowballs: float, _speed_multiplier: float, is_holding: bool) -> void:
	var max_safe := maxf(1.0, max_snowballs)
	var count_i := int(roundf(clampf(snowball_count, 0.0, max_safe)))
	var max_i := int(roundf(max_safe))
	_last_real_snowball_count = count_i
	_last_max_snowball_count = max_i
	_is_holding_snowball_hud = is_holding or _unlimited_ammo_active
	_apply_snowball_card_display(count_i, max_i)
	_refresh_hints_text()
	_sync_crosshair_tint()


func set_unlimited_ammo_hud(enabled: bool, real_count: int = -1, max_count: int = -1) -> void:
	_unlimited_ammo_active = enabled
	if real_count >= 0:
		_last_real_snowball_count = real_count
	if max_count > 0:
		_last_max_snowball_count = max_count
	_is_holding_snowball_hud = (_last_real_snowball_count > 0) or _unlimited_ammo_active
	_apply_snowball_card_display(_last_real_snowball_count, _last_max_snowball_count)
	_refresh_hints_text()
	_sync_crosshair_tint()


func _apply_snowball_card_display(count_i: int, max_i: int) -> void:
	var max_safe := maxf(1.0, float(max_i))
	if _unlimited_ammo_active:
		_target_snowball_val = max_safe
		if _snowball_value_label != null:
			_snowball_value_label.text = "∞"
			_snowball_value_label.add_theme_color_override("font_color", Color("#FF8176"))
		if _snowball_bar != null:
			_snowball_bar.max_value = max_safe
			_snowball_bar.value = max_safe
		if _snowball_bar_fill_style != null:
			_snowball_bar_fill_style.bg_color = Color("#FF8176")
		for i in range(_snowball_slot_icons.size()):
			var slot := _snowball_slot_icons[i]
			slot.visible = i < max_i
			slot.add_theme_stylebox_override(
				"panel",
				_snowball_slot_filled_style if i < count_i else _snowball_slot_empty_style
			)
		if _speed_label != null:
			_speed_label.text = Loc.t(&"hud_snowballs_for_repair", [count_i, max_i])
			_speed_label.add_theme_color_override("font_color", COL_GOLD_BRIGHT if count_i > 0 else COL_IVORY_MUTED)
		if _speed_fill_style != null:
			_speed_fill_style.bg_color = Color("#FF8176")
		if _speed_bar != null:
			_speed_bar.value = clampf((float(count_i) / max_safe) * 100.0, 0.0, 100.0)
		return

	_target_snowball_val = clampf(float(count_i), 0.0, max_safe)
	if _snowball_value_label != null:
		_snowball_value_label.text = "%d / %d" % [count_i, max_i]
		_snowball_value_label.add_theme_color_override("font_color", COL_SNOW)
	if _snowball_bar != null:
		_snowball_bar.max_value = max_safe
		if count_i <= 0:
			_snowball_bar.value = 0.0
	if _snowball_bar_fill_style != null:
		_snowball_bar_fill_style.bg_color = COL_ICE
	for i in range(_snowball_slot_icons.size()):
		var slot := _snowball_slot_icons[i]
		slot.visible = i < max_i
		var filled := i < count_i
		slot.add_theme_stylebox_override(
			"panel",
			_snowball_slot_filled_style if filled else _snowball_slot_empty_style
		)
	if _speed_label != null:
		var status_text := (
			Loc.t(&"hud_snowballs_full")
			if count_i >= max_i
			else (Loc.t(&"hud_snowballs_holding", [count_i]) if count_i > 0 else Loc.t(&"hud_snowballs_empty"))
		)
		_speed_label.text = status_text
		var status_col := COL_GOLD if count_i >= max_i else (COL_ICE if count_i > 0 else COL_IVORY_MUTED)
		_speed_label.add_theme_color_override("font_color", status_col)
		if _speed_fill_style != null:
			_speed_fill_style.bg_color = status_col
	if _speed_bar != null:
		_speed_bar.value = clampf((float(count_i) / max_safe) * 100.0, 0.0, 100.0)


# ==============================================================================
# CHRISTMAS BLESSINGS HUD (COUNTDOWN, ACTIVE BUFFS, GIFT DIRECTIONAL TRACKER)
# ==============================================================================

func hide_gift_countdown() -> void:
	_gift_urgent_active = false
	if _gift_panel != null:
		_gift_panel.visible = false


func update_gift_countdown(
	time_remaining: float,
	interval: float,
	is_combat_ticking: bool,
	is_charging: bool = false,
	is_preparation_paused: bool = false,
	active_gift_def: GiftDefinitionScript = null,
	active_gift_remaining: float = 0.0
) -> void:
	if _gift_panel == null:
		return
	if not is_combat_ticking and not is_preparation_paused and active_gift_def == null:
		_gift_panel.visible = false
		_gift_urgent_active = false
		return

	_gift_panel.visible = true
	var secs := maxi(0, int(ceilf(time_remaining)))
	var safe_int := maxf(1.0, interval)

	if active_gift_def != null:
		_gift_urgent_active = false
		if _gift_panel_style_active != null:
			_gift_panel_style_active.border_color = Color(active_gift_def.accent_color.r, active_gift_def.accent_color.g, active_gift_def.accent_color.b, 0.90)
			_gift_panel.add_theme_stylebox_override("panel", _gift_panel_style_active)
		if _gift_title_label != null:
			_gift_title_label.text = Loc.t(&"hud_gift_in_room", [active_gift_def.hud_icon_symbol])
			_gift_title_label.add_theme_color_override("font_color", active_gift_def.accent_color)
		if _gift_value_label != null:
			var rem_s := maxi(1, int(ceilf(active_gift_remaining)))
			_gift_value_label.text = Loc.t(&"hud_gift_active_timer", [active_gift_def.get_localized_display_name(), rem_s])
			_gift_value_label.add_theme_color_override("font_color", COL_IVORY)
		_target_gift_val = clampf((active_gift_remaining / 20.0) * 100.0, 0.0, 100.0)
		if _gift_fill_style != null:
			_gift_fill_style.bg_color = active_gift_def.accent_color
		return

	if is_preparation_paused:
		_gift_urgent_active = false
		if _gift_panel_style_normal != null:
			_gift_panel.add_theme_stylebox_override("panel", _gift_panel_style_normal)
		if _gift_title_label != null:
			_gift_title_label.text = Loc.t(&"hud_gift_title")
			_gift_title_label.add_theme_color_override("font_color", COL_GOLD_MUTED)
		if _gift_value_label != null:
			_gift_value_label.text = Loc.t(&"hud_gift_paused", [secs])
			_gift_value_label.add_theme_color_override("font_color", COL_IVORY_MUTED)
		_target_gift_val = clampf((1.0 - (time_remaining / safe_int)) * 100.0, 0.0, 100.0)
		if _gift_fill_style != null:
			_gift_fill_style.bg_color = COL_GOLD_MUTED
		return

	var urgent := is_charging or (time_remaining > 0.0 and time_remaining <= 3.0)
	_gift_urgent_active = urgent
	if urgent and _gift_panel_style_urgent != null:
		_gift_panel.add_theme_stylebox_override("panel", _gift_panel_style_urgent)
	elif _gift_panel_style_normal != null:
		_gift_panel.add_theme_stylebox_override("panel", _gift_panel_style_normal)

	if _gift_title_label != null:
		_gift_title_label.text = Loc.t(&"hud_gift_awakening") if is_charging else Loc.t(&"hud_gift_title")
		_gift_title_label.add_theme_color_override("font_color", COL_GOLD_BRIGHT if urgent else COL_GOLD)
	if _gift_value_label != null:
		_gift_value_label.text = Loc.t(&"hud_gift_next", [secs])
		if not urgent:
			_gift_value_label.add_theme_color_override("font_color", COL_IVORY)
	_target_gift_val = clampf((1.0 - (time_remaining / safe_int)) * 100.0, 0.0, 100.0)
	if _gift_fill_style != null and not urgent:
		_gift_fill_style.bg_color = COL_GOLD


func update_active_buffs(snapshots: Array[Dictionary]) -> void:
	if _buffs_container == null:
		return
	var seen_types: Dictionary = {}
	for snap in snapshots:
		var btype: int = int(snap.get("type", 0))
		seen_types[btype] = true
		var card_info: Dictionary = _ensure_buff_card(btype, snap)
		var card: PanelContainer = card_info["panel"]
		var title_lbl: Label = card_info["title"]
		var sub_lbl: Label = card_info["subtitle"]
		var timer_lbl: Label = card_info["timer"]
		var bar: ProgressBar = card_info["bar"]
		card.visible = true
		var display_name := String(snap.get("name", snap.get("name_ru", "")))
		var display_sub := String(snap.get("subtitle", snap.get("subtitle_ru", "")))
		title_lbl.text = "%s %s" % [String(snap.get("icon", "✦")), display_name]
		sub_lbl.text = display_sub
		var rem := float(snap.get("remaining", 0.0))
		var total := maxf(0.1, float(snap.get("duration", 10.0)))
		var secs := maxi(1, int(ceilf(rem)))
		timer_lbl.text = Loc.t(&"hud_seconds_short", [secs])
		bar.max_value = total
		bar.value = clampf(rem, 0.0, total)

	for btype_key in _buff_cards.keys():
		if not seen_types.has(btype_key):
			var card_info: Dictionary = _buff_cards[btype_key]
			var card: PanelContainer = card_info["panel"]
			card.visible = false


func clear_active_buffs_display() -> void:
	for btype_key in _buff_cards.keys():
		var card_info: Dictionary = _buff_cards[btype_key]
		var card: PanelContainer = card_info["panel"]
		card.visible = false


func get_visible_buff_card_count() -> int:
	var n := 0
	for btype_key in _buff_cards.keys():
		var card: PanelContainer = (_buff_cards[btype_key] as Dictionary)["panel"]
		if card != null and card.visible:
			n += 1
	return n


func _ensure_buff_card(btype: int, snap: Dictionary) -> Dictionary:
	if _buff_cards.has(btype):
		return _buff_cards[btype]

	var accent: Color = snap.get("accent", COL_ICE)
	var border: Color = snap.get("border", COL_GOLD)

	var card := PanelContainer.new()
	card.name = "BuffCard_%d" % btype
	card.custom_minimum_size = Vector2(292, 0)
	card.add_theme_stylebox_override("panel", _make_card_style(COL_NAVY, border.lightened(0.18), 0.90))
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_buffs_container.add_child(card)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 5)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(vb)

	var hdr := HBoxContainer.new()
	hdr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(hdr)

	var title_lbl := Label.new()
	title_lbl.text = "%s %s" % [String(snap.get("icon", "✦")), String(snap.get("name", snap.get("name_ru", "")))]
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_label(title_lbl, _font_ui_bold, 15, accent)
	hdr.add_child(title_lbl)

	var timer_lbl := Label.new()
	timer_lbl.text = Loc.t(&"hud_seconds_short", [12])
	timer_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_style_label(timer_lbl, _font_ui_bold, 15, COL_IVORY)
	hdr.add_child(timer_lbl)

	var sub_lbl := Label.new()
	sub_lbl.text = String(snap.get("subtitle", snap.get("subtitle_ru", "")))
	_style_label(sub_lbl, _font_ui_med, 14, COL_IVORY_MUTED)
	vb.add_child(sub_lbl)

	var bar := ProgressBar.new()
	bar.max_value = 12.0
	bar.value = 12.0
	bar.show_percentage = false
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.custom_minimum_size = Vector2(260, 8)
	bar.add_theme_stylebox_override("background", _make_bar_bg_style())
	bar.add_theme_stylebox_override("fill", _make_bar_fill_style(accent))
	vb.add_child(bar)

	var info := {"panel": card, "title": title_lbl, "subtitle": sub_lbl, "timer": timer_lbl, "bar": bar}
	_buff_cards[btype] = info
	return info


func hide_gift_tracker() -> void:
	if _gift_tracker_panel != null:
		_gift_tracker_panel.visible = false


func is_tutorial_card_visible() -> bool:
	return _tutorial_panel != null and _tutorial_panel.visible


func is_scout_tracker_visible() -> bool:
	return _scout_tracker_panel != null and _scout_tracker_panel.visible


func get_tutorial_displayed_keys() -> Array[String]:
	return _tutorial_displayed_keys.duplicate()


func hide_tutorial_card() -> void:
	if _tutorial_panel != null:
		_tutorial_panel.visible = false
	_tutorial_displayed_keys.clear()
	_target_tutorial_val = 0.0


func update_tutorial_card(payload: Dictionary) -> void:
	if _tutorial_panel == null:
		return
	var vis := bool(payload.get("visible", false))
	_tutorial_panel.visible = vis
	if not vis:
		_tutorial_displayed_keys.clear()
		return

	var step_idx := int(payload.get("step_index", 1))
	var total_steps := maxi(1, int(payload.get("total_steps", 3)))
	var title := String(payload.get("title", ""))
	var detail := String(payload.get("detail", ""))
	var progress := clampf(float(payload.get("progress", 0.0)), 0.0, 1.0)
	var progress_text := String(payload.get("progress_text", ""))
	var step_advanced := bool(payload.get("step_advanced", false))

	if _tutorial_step_label != null:
		_tutorial_step_label.text = Loc.t(&"tut_card_header", [step_idx, total_steps])
	if _tutorial_title_label != null:
		_tutorial_title_label.text = title
	if _tutorial_detail_label != null:
		_tutorial_detail_label.text = detail
	if _tutorial_progress_label != null:
		_tutorial_progress_label.text = progress_text

	_target_tutorial_val = progress * 100.0
	if _tutorial_bar != null and step_advanced:
		_tutorial_bar.value = _target_tutorial_val
	if _tutorial_bar_fill_style != null:
		_tutorial_bar_fill_style.bg_color = COL_AMBER if step_idx == 3 else COL_ICE

	var keys_raw: Array = payload.get("keys", [])
	var next_keys: Array[String] = []
	for k in keys_raw:
		next_keys.append(String(k))
	if next_keys != _tutorial_displayed_keys:
		_rebuild_tutorial_keycaps(next_keys)

	if step_advanced:
		_tutorial_flash_timer = 0.55


func _rebuild_tutorial_keycaps(keys: Array[String]) -> void:
	_tutorial_displayed_keys = keys.duplicate()
	if _tutorial_keys_row == null:
		return
	for child in _tutorial_keys_row.get_children():
		_tutorial_keys_row.remove_child(child)
		child.free()

	for i in range(keys.size()):
		if i > 0:
			var plus := Label.new()
			plus.text = "+"
			_style_label(plus, _font_ui_bold, 16, COL_GOLD_MUTED)
			plus.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_tutorial_keys_row.add_child(plus)

		var cap := PanelContainer.new()
		cap.name = "Keycap_%s" % keys[i]
		cap.custom_minimum_size = Vector2(58, 44)
		cap.add_theme_stylebox_override("panel", _make_keycap_style())
		cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_tutorial_keys_row.add_child(cap)

		var lbl := Label.new()
		lbl.text = keys[i]
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_style_label(lbl, _font_ui_bold, 17, COL_GOLD_BRIGHT)
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cap.add_child(lbl)


func hide_scout_tracker() -> void:
	if _scout_tracker_panel != null:
		_scout_tracker_panel.visible = false
	_scout_tracker_urgent = false


## Updates the on-screen / edge-clamped target indicator pointing to the tutorial scout mouse.
## Works in both First-Person and Isometric camera modes while keeping the center crosshair clear.
func update_scout_tracker(
	scout_node: Node3D,
	camera: Camera3D,
	player_pos: Vector3,
	is_combat_step: bool = false
) -> void:
	if _scout_tracker_panel == null or _scout_tracker_label == null:
		return
	var hud_on := _hud_root != null and _hud_root.visible
	var modal_on := (
		(_pause_overlay != null and _pause_overlay.visible)
		or (_defeat_overlay != null and _defeat_overlay.visible)
		or (_victory_overlay != null and _victory_overlay.visible)
	)
	if (
		not hud_on
		or modal_on
		or scout_node == null
		or not is_instance_valid(scout_node)
		or not scout_node.is_in_group(&"mouse_enemies")
		or camera == null
		or not is_instance_valid(camera)
		or not is_inside_tree()
	):
		_scout_tracker_panel.visible = false
		_scout_tracker_urgent = false
		return

	var vp := get_viewport()
	if vp == null:
		_scout_tracker_panel.visible = false
		return
	var vp_size := vp.get_visible_rect().size
	if vp_size.x < 10.0 or vp_size.y < 10.0:
		_scout_tracker_panel.visible = false
		return

	_scout_tracker_urgent = is_combat_step
	var spos := scout_node.global_position if scout_node.is_inside_tree() else scout_node.position
	var world_pt := Vector3(spos.x, spos.y + 1.55, spos.z)
	var dist_m := maxi(1, int(roundf(Vector2(spos.x - player_pos.x, spos.z - player_pos.z).length())))

	var behind := camera.is_position_behind(world_pt)
	var screen_pt := camera.unproject_position(world_pt)
	var center := vp_size * 0.5
	if behind:
		screen_pt = center - (screen_pt - center)

	var margin_x := 110.0
	var margin_top := 196.0
	var margin_bottom := 112.0
	var is_on_screen := (
		not behind
		and screen_pt.x >= margin_x
		and screen_pt.x <= vp_size.x - margin_x
		and screen_pt.y >= margin_top
		and screen_pt.y <= vp_size.y - margin_bottom
	)

	var pos := screen_pt
	if is_on_screen:
		pos.y = maxf(margin_top, pos.y - 28.0)
		var from_center := pos - center
		if _is_first_person_hud and from_center.length() < 60.0:
			pos.y = center.y - 66.0
		_scout_tracker_label.text = Loc.t(&"hud_scout_on_screen", [dist_m])
	else:
		var dir := (screen_pt - center)
		if dir.length_squared() < 0.001:
			dir = Vector2(-1.0, 0.0)
		dir = dir.normalized()
		var half_w := maxf(40.0, center.x - margin_x)
		var half_h := maxf(40.0, minf(center.y - margin_top, center.y - margin_bottom))
		var scale_x := half_w / maxf(0.001, absf(dir.x))
		var scale_y := half_h / maxf(0.001, absf(dir.y))
		pos = center + dir * minf(scale_x, scale_y)
		var arrow := "▶"
		if absf(dir.x) > absf(dir.y):
			arrow = "▶" if dir.x > 0.0 else "◀"
		else:
			arrow = "▼" if dir.y > 0.0 else "▲"
		_scout_tracker_label.text = Loc.t(&"hud_scout_off_screen", [arrow, dist_m])

	_scout_tracker_panel.visible = true
	if _scout_tracker_style != null:
		_scout_tracker_style.bg_color = Color(COL_BURGUNDY.r, COL_BURGUNDY.g, COL_BURGUNDY.b, 0.90 if is_combat_step else 0.80)
	_scout_tracker_label.add_theme_color_override("font_color", Color("#FFE8C2") if is_combat_step else COL_IVORY)
	var panel_sz := _scout_tracker_panel.get_combined_minimum_size()
	_scout_tracker_panel.position = Vector2(
		clampf(pos.x - panel_sz.x * 0.5, 18.0, vp_size.x - panel_sz.x - 18.0),
		clampf(pos.y - panel_sz.y * 0.5, 160.0, vp_size.y - panel_sz.y - 84.0)
	)


## Updates the lightweight First-Person world/off-screen gift directional indicator.
## Never obscures the center crosshair; automatically hidden in Isometric mode (where
## 3D floor ring & floating icon are directly readable) or when no gift is active.
func update_gift_tracker(
	active_gift: ChristmasGiftScript,
	camera: Camera3D,
	player_pos: Vector3
) -> void:
	if _gift_tracker_panel == null or _gift_tracker_label == null:
		return
	var hud_on := _hud_root != null and _hud_root.visible
	var modal_on := (
		(_pause_overlay != null and _pause_overlay.visible)
		or (_defeat_overlay != null and _defeat_overlay.visible)
		or (_victory_overlay != null and _victory_overlay.visible)
	)
	if (
		not hud_on
		or modal_on
		or not _is_first_person_hud
		or active_gift == null
		or not is_instance_valid(active_gift)
		or not active_gift.is_active_in_world()
		or active_gift.definition == null
		or camera == null
		or not is_instance_valid(camera)
		or not is_inside_tree()
	):
		_gift_tracker_panel.visible = false
		return

	var vp := get_viewport()
	if vp == null:
		_gift_tracker_panel.visible = false
		return
	var vp_size := vp.get_visible_rect().size
	if vp_size.x < 10.0 or vp_size.y < 10.0:
		_gift_tracker_panel.visible = false
		return

	var def := active_gift.definition
	var gpos := active_gift.global_position if active_gift.is_inside_tree() else active_gift.position
	var world_pt := Vector3(gpos.x, gpos.y + 1.15, gpos.z)
	var dist_m := maxi(1, int(roundf(Vector2(gpos.x - player_pos.x, gpos.z - player_pos.z).length())))

	var behind := camera.is_position_behind(world_pt)
	var screen_pt := camera.unproject_position(world_pt)
	var center := vp_size * 0.5
	if behind:
		screen_pt = center - (screen_pt - center)

	var margin_x := 82.0
	var margin_top := 124.0
	var margin_bottom := 92.0
	var is_on_screen := (
		not behind
		and screen_pt.x >= margin_x
		and screen_pt.x <= vp_size.x - margin_x
		and screen_pt.y >= margin_top
		and screen_pt.y <= vp_size.y - margin_bottom
	)

	var pos := screen_pt
	var arrow := ""
	if is_on_screen:
		# Keep small icon cleanly above the gift and never covering the center crosshair
		pos.y = maxf(margin_top, pos.y - 32.0)
		var from_center := pos - center
		if from_center.length() < 56.0:
			pos.y = center.y - 60.0
		_gift_tracker_label.text = Loc.t(&"hud_gift_tracker_on", [def.hud_icon_symbol, dist_m])
	else:
		var dir := (screen_pt - center)
		if dir.length_squared() < 0.001:
			dir = Vector2(1.0, 0.0)
		dir = dir.normalized()
		var half_w := maxf(40.0, center.x - margin_x)
		var half_h := maxf(40.0, minf(center.y - margin_top, center.y - margin_bottom))
		var scale_x := half_w / maxf(0.001, absf(dir.x))
		var scale_y := half_h / maxf(0.001, absf(dir.y))
		pos = center + dir * minf(scale_x, scale_y)
		if absf(dir.x) > absf(dir.y):
			arrow = "▶" if dir.x > 0.0 else "◀"
		else:
			arrow = "▼" if dir.y > 0.0 else "▲"
		_gift_tracker_label.text = Loc.t(&"hud_gift_tracker_off", [arrow, def.hud_icon_symbol, dist_m])

	_gift_tracker_panel.visible = true
	if _gift_tracker_style != null:
		_gift_tracker_style.border_color = Color(def.accent_color.r, def.accent_color.g, def.accent_color.b, 0.92)
	_gift_tracker_label.add_theme_color_override("font_color", def.accent_color.lightened(0.15))
	var panel_sz := _gift_tracker_panel.get_combined_minimum_size()
	_gift_tracker_panel.position = Vector2(
		clampf(pos.x - panel_sz.x * 0.5, 14.0, vp_size.x - panel_sz.x - 14.0),
		clampf(pos.y - panel_sz.y * 0.5, 96.0, vp_size.y - panel_sz.y - 68.0)
	)


func _refresh_hints_text() -> void:
	if _hints_label == null:
		return
	var base_hint := Loc.t(&"hints_holding") if _is_holding_snowball_hud else Loc.t(&"hints_empty")
	if _tutorial_skip_hint_active:
		base_hint += Loc.t(&"hints_skip_tutorial")
	elif _prep_skip_hint_active:
		base_hint += Loc.t(&"hints_skip_prep")
	_hints_label.text = base_hint


func _sync_crosshair_tint() -> void:
	var tint := COL_ICE if _is_holding_snowball_hud else COL_GOLD
	for rect in _crosshair_parts:
		rect.color = Color(tint.r, tint.g, tint.b, 0.90)


func show_toast(text: String, duration: float = 2.4) -> void:
	if text.is_empty():
		return
	if text == _current_objective_text:
		return
	_toast_timer = duration
	_toast_fade_t = 0.0
	_apply_banner_state(true, text)


func _apply_banner_state(is_toast: bool, toast_text: String) -> void:
	if _objective_panel == null or _objective_label == null:
		return
	var display_text := toast_text if is_toast else _current_objective_text
	if display_text.is_empty():
		_objective_panel.visible = false
		return
	_objective_panel.visible = true
	_objective_panel.modulate.a = 1.0
	_objective_label.text = "❄  %s  ❄" % display_text
	if is_toast and _objective_style_toast != null:
		_objective_panel.add_theme_stylebox_override("panel", _objective_style_toast)
	elif _objective_style_normal != null:
		_objective_panel.add_theme_stylebox_override("panel", _objective_style_normal)


func _init_fonts() -> void:
	_font_display = Loc.make_font_variation(DISPLAY_FONT_FILE, 680, true)
	_font_ui_bold = Loc.make_font_variation(BODY_FONT_FILE, 720, false)
	_font_ui_med = Loc.make_font_variation(BODY_FONT_FILE, 580, false)


func _style_label(lbl: Label, font: Font, font_size: int, color: Color, shadow_offset: int = 1) -> void:
	if font != null:
		lbl.add_theme_font_override("font", font)
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", color)
	lbl.add_theme_color_override("font_shadow_color", Color(0.02, 0.03, 0.06, 0.84))
	lbl.add_theme_constant_override("shadow_offset_x", 0)
	lbl.add_theme_constant_override("shadow_offset_y", shadow_offset)


func _build_ui() -> void:
	_init_fonts()
	var serif: Font = _font_display
	var clean_sans: Font = _font_ui_med

	_hud_root = Control.new()
	_hud_root.name = "GameplayHUDRoot"
	_hud_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hud_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hud_root)

	# =========================================================================
	# TOP BAR
	# =========================================================================
	var top_margin := MarginContainer.new()
	top_margin.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_margin.add_theme_constant_override("margin_left", 18)
	top_margin.add_theme_constant_override("margin_right", 18)
	top_margin.add_theme_constant_override("margin_top", 14)
	top_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(top_margin)

	var top_row := HBoxContainer.new()
	top_row.alignment = BoxContainer.ALIGNMENT_BEGIN
	top_row.add_theme_constant_override("separation", 16)
	top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_margin.add_child(top_row)

	# --- TOP LEFT COLUMN: Castle Health + Snow Globe Recharge ---
	var left_col := VBoxContainer.new()
	left_col.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	left_col.add_theme_constant_override("separation", 9)
	left_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_child(left_col)

	_castle_panel = PanelContainer.new()
	_castle_panel.custom_minimum_size = Vector2(292, 0)
	_castle_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_castle_panel.add_theme_stylebox_override("panel", _make_card_style(COL_NAVY, COL_GOLD, 0.88))
	_castle_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left_col.add_child(_castle_panel)

	var castle_box := VBoxContainer.new()
	castle_box.add_theme_constant_override("separation", 7)
	castle_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_castle_panel.add_child(castle_box)

	var castle_header := HBoxContainer.new()
	castle_header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	castle_box.add_child(castle_header)

	_castle_label = Label.new()
	_castle_label.text = Loc.t(&"hud_castle_title")
	_castle_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_label(_castle_label, _font_ui_bold, 16, COL_GOLD)
	castle_header.add_child(_castle_label)

	_castle_value_label = Label.new()
	_castle_value_label.text = "100 / 100"
	_castle_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_style_label(_castle_value_label, _font_ui_bold, 16, COL_IVORY)
	castle_header.add_child(_castle_value_label)

	_castle_bar = ProgressBar.new()
	_castle_bar.max_value = 100.0
	_castle_bar.value = 100.0
	_castle_bar.show_percentage = false
	_castle_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_castle_bar.custom_minimum_size = Vector2(260, 12)
	_castle_bar.add_theme_stylebox_override("background", _make_bar_bg_style())
	_castle_fill_style = _make_bar_fill_style(COL_CRIMSON.lightened(0.14))
	_castle_bar.add_theme_stylebox_override("fill", _castle_fill_style)
	castle_box.add_child(_castle_bar)

	_globe_panel = PanelContainer.new()
	_globe_panel.name = "SnowGlobeIndicator"
	_globe_panel.custom_minimum_size = Vector2(292, 0)
	_globe_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_globe_panel.add_theme_stylebox_override("panel", _make_card_style(COL_NAVY, COL_ICE, 0.86))
	_globe_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left_col.add_child(_globe_panel)

	var globe_box := VBoxContainer.new()
	globe_box.add_theme_constant_override("separation", 6)
	globe_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_globe_panel.add_child(globe_box)

	var globe_header := HBoxContainer.new()
	globe_header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	globe_box.add_child(globe_header)

	_globe_label = Label.new()
	_globe_label.text = Loc.t(&"hud_globe_title")
	_globe_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_label(_globe_label, _font_ui_bold, 15, COL_ICE)
	globe_header.add_child(_globe_label)

	_globe_value_label = Label.new()
	_globe_value_label.text = Loc.t(&"hud_globe_countdown", [30])
	_globe_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_style_label(_globe_value_label, _font_ui_med, 14, COL_SNOW)
	globe_box.add_child(_globe_value_label)

	_globe_bar = ProgressBar.new()
	_globe_bar.max_value = 100.0
	_globe_bar.value = 0.0
	_globe_bar.show_percentage = false
	_globe_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_globe_bar.custom_minimum_size = Vector2(260, 8)
	_globe_bar.add_theme_stylebox_override("background", _make_bar_bg_style())
	_globe_fill_style = _make_bar_fill_style(COL_ICE)
	_globe_bar.add_theme_stylebox_override("fill", _globe_fill_style)
	globe_box.add_child(_globe_bar)

	# --- TOP LEFT (3rd card): Christmas Gift Countdown Indicator ---
	_gift_panel_style_normal = _make_card_style(COL_NAVY, COL_GOLD, 0.86)
	_gift_panel_style_urgent = _make_card_style(COL_BURGUNDY, COL_GOLD_BRIGHT, 0.92)
	_gift_panel_style_active = _make_card_style(Color("#121A2C"), COL_GOLD_BRIGHT, 0.92)

	_gift_panel = PanelContainer.new()
	_gift_panel.name = "ChristmasGiftIndicator"
	_gift_panel.custom_minimum_size = Vector2(292, 0)
	_gift_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_gift_panel.add_theme_stylebox_override("panel", _gift_panel_style_normal)
	_gift_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_gift_panel.visible = false
	left_col.add_child(_gift_panel)

	var gift_box := VBoxContainer.new()
	gift_box.add_theme_constant_override("separation", 6)
	gift_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_gift_panel.add_child(gift_box)

	var gift_header := HBoxContainer.new()
	gift_header.add_theme_constant_override("separation", 8)
	gift_header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gift_box.add_child(gift_header)

	# Handcrafted crisp mini present icon (guaranteed rendering on Windows & WebGL!)
	var gift_icon := Control.new()
	gift_icon.custom_minimum_size = Vector2(18, 18)
	gift_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	gift_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var gi_box := ColorRect.new()
	gi_box.color = Color("#B6303D")
	gi_box.position = Vector2(1, 4)
	gi_box.size = Vector2(16, 13)
	gi_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gift_icon.add_child(gi_box)
	var gi_rib_v := ColorRect.new()
	gi_rib_v.color = COL_GOLD_BRIGHT
	gi_rib_v.position = Vector2(7, 2)
	gi_rib_v.size = Vector2(4, 15)
	gi_rib_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gift_icon.add_child(gi_rib_v)
	var gi_rib_h := ColorRect.new()
	gi_rib_h.color = COL_GOLD_BRIGHT
	gi_rib_h.position = Vector2(1, 9)
	gi_rib_h.size = Vector2(16, 3)
	gi_rib_h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gift_icon.add_child(gi_rib_h)
	gift_header.add_child(gift_icon)

	_gift_title_label = Label.new()
	_gift_title_label.text = Loc.t(&"hud_gift_title")
	_gift_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_label(_gift_title_label, _font_ui_bold, 15, COL_GOLD)
	gift_header.add_child(_gift_title_label)

	_gift_value_label = Label.new()
	_gift_value_label.text = Loc.t(&"hud_gift_next", [25])
	_gift_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_style_label(_gift_value_label, _font_ui_med, 14, COL_IVORY)
	gift_box.add_child(_gift_value_label)

	_gift_bar = ProgressBar.new()
	_gift_bar.max_value = 100.0
	_gift_bar.value = 0.0
	_gift_bar.show_percentage = false
	_gift_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_gift_bar.custom_minimum_size = Vector2(260, 8)
	_gift_bar.add_theme_stylebox_override("background", _make_bar_bg_style())
	_gift_fill_style = _make_bar_fill_style(COL_GOLD)
	_gift_bar.add_theme_stylebox_override("fill", _gift_fill_style)
	gift_box.add_child(_gift_bar)

	# --- TOP CENTER: Wave Counter / Preparation Timer / Boss Bar + Objective Ribbon ---
	var center_col := VBoxContainer.new()
	center_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_col.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	center_col.add_theme_constant_override("separation", 8)
	center_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_child(center_col)

	var wave_center := CenterContainer.new()
	wave_center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wave_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center_col.add_child(wave_center)

	_wave_panel_style_normal = _make_card_style(COL_NAVY, COL_GOLD, 0.88)
	_wave_panel_style_prep = _make_card_style(Color("#0E1D2E"), COL_ICE, 0.90)
	_wave_panel_style_warning = _make_card_style(COL_BURGUNDY, COL_GOLD_BRIGHT, 0.94)

	_wave_panel = PanelContainer.new()
	_wave_panel.name = "WaveStatusCard"
	_wave_panel.custom_minimum_size = Vector2(340, 0)
	_wave_panel.add_theme_stylebox_override("panel", _wave_panel_style_normal)
	_wave_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wave_panel.visible = false
	wave_center.add_child(_wave_panel)

	var wave_vbox := VBoxContainer.new()
	wave_vbox.add_theme_constant_override("separation", 4)
	wave_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wave_panel.add_child(wave_vbox)

	_wave_title_label = Label.new()
	_wave_title_label.text = Loc.t(&"hud_wave_status_title", [1, 3])
	_wave_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_style_label(_wave_title_label, serif, 22, COL_GOLD, 2)
	wave_vbox.add_child(_wave_title_label)

	_wave_detail_label = Label.new()
	_wave_detail_label.text = Loc.t(&"hud_wave_enemies_left", [12])
	_wave_detail_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_style_label(_wave_detail_label, _font_ui_med, 15, COL_IVORY)
	wave_vbox.add_child(_wave_detail_label)

	# Dedicated 3-step Tutorial Card (replaces wave card slot during TUTORIAL)
	var tut_center := CenterContainer.new()
	tut_center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tut_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center_col.add_child(tut_center)

	_tutorial_panel_style = _make_card_style(COL_NAVY, COL_GOLD, 0.92)
	_tutorial_panel_style.border_width_left = 2
	_tutorial_panel_style.border_width_right = 2
	_tutorial_panel_style.border_width_top = 2
	_tutorial_panel_style.border_width_bottom = 3
	_tutorial_panel_style.content_margin_left = 18.0
	_tutorial_panel_style.content_margin_right = 18.0
	_tutorial_panel_style.content_margin_top = 12.0
	_tutorial_panel_style.content_margin_bottom = 12.0

	_tutorial_panel = PanelContainer.new()
	_tutorial_panel.name = "TutorialCard"
	_tutorial_panel.custom_minimum_size = Vector2(520, 0)
	_tutorial_panel.add_theme_stylebox_override("panel", _tutorial_panel_style)
	_tutorial_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tutorial_panel.visible = false
	tut_center.add_child(_tutorial_panel)

	var tut_vbox := VBoxContainer.new()
	tut_vbox.add_theme_constant_override("separation", 9)
	tut_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tutorial_panel.add_child(tut_vbox)

	var tut_hdr := HBoxContainer.new()
	tut_hdr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tut_vbox.add_child(tut_hdr)

	_tutorial_step_label = Label.new()
	_tutorial_step_label.text = Loc.t(&"tut_card_header", [1, 3])
	_tutorial_step_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_label(_tutorial_step_label, _font_ui_bold, 15, COL_GOLD)
	_tutorial_step_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tut_hdr.add_child(_tutorial_step_label)

	_tutorial_skip_label = Label.new()
	_tutorial_skip_label.text = Loc.t(&"tut_card_skip")
	_tutorial_skip_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_style_label(_tutorial_skip_label, _font_ui_med, 13, COL_IVORY_MUTED)
	_tutorial_skip_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tut_hdr.add_child(_tutorial_skip_label)

	var tut_body := HBoxContainer.new()
	tut_body.add_theme_constant_override("separation", 16)
	tut_body.alignment = BoxContainer.ALIGNMENT_BEGIN
	tut_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tut_vbox.add_child(tut_body)

	_tutorial_keys_row = HBoxContainer.new()
	_tutorial_keys_row.name = "TutorialKeycaps"
	_tutorial_keys_row.add_theme_constant_override("separation", 7)
	_tutorial_keys_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_tutorial_keys_row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_tutorial_keys_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tut_body.add_child(_tutorial_keys_row)

	var tut_text_col := VBoxContainer.new()
	tut_text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tut_text_col.add_theme_constant_override("separation", 3)
	tut_text_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tut_body.add_child(tut_text_col)

	_tutorial_title_label = Label.new()
	_tutorial_title_label.text = Loc.t(&"tut_move_title")
	_style_label(_tutorial_title_label, serif, 23, COL_IVORY, 2)
	_tutorial_title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tut_text_col.add_child(_tutorial_title_label)

	_tutorial_detail_label = Label.new()
	_tutorial_detail_label.text = Loc.t(&"tut_move_detail")
	_style_label(_tutorial_detail_label, _font_ui_med, 15, COL_IVORY_MUTED)
	_tutorial_detail_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tut_text_col.add_child(_tutorial_detail_label)

	var tut_prog_row := HBoxContainer.new()
	tut_prog_row.add_theme_constant_override("separation", 10)
	tut_prog_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tut_vbox.add_child(tut_prog_row)

	_tutorial_bar = ProgressBar.new()
	_tutorial_bar.name = "TutorialProgressBar"
	_tutorial_bar.max_value = 100.0
	_tutorial_bar.value = 0.0
	_tutorial_bar.show_percentage = false
	_tutorial_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tutorial_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tutorial_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_tutorial_bar.custom_minimum_size = Vector2(220, 10)
	_tutorial_bar.add_theme_stylebox_override("background", _make_bar_bg_style())
	_tutorial_bar_fill_style = _make_bar_fill_style(COL_ICE)
	_tutorial_bar.add_theme_stylebox_override("fill", _tutorial_bar_fill_style)
	tut_prog_row.add_child(_tutorial_bar)

	_tutorial_progress_label = Label.new()
	_tutorial_progress_label.text = "0%"
	_tutorial_progress_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_style_label(_tutorial_progress_label, _font_ui_bold, 14, COL_ICE)
	_tutorial_progress_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tut_prog_row.add_child(_tutorial_progress_label)

	var boss_center := CenterContainer.new()
	boss_center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	boss_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center_col.add_child(boss_center)

	_boss_panel = PanelContainer.new()
	_boss_panel.name = "BossHealthPanel"
	_boss_panel.custom_minimum_size = Vector2(480, 0)
	_boss_panel.add_theme_stylebox_override("panel", _make_card_style(Color("#1A0D1E"), COL_GOLD, 0.92))
	_boss_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boss_panel.visible = false
	boss_center.add_child(_boss_panel)

	var boss_box := VBoxContainer.new()
	boss_box.add_theme_constant_override("separation", 6)
	boss_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boss_panel.add_child(boss_box)

	var boss_hdr := HBoxContainer.new()
	boss_hdr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	boss_box.add_child(boss_hdr)

	_boss_label = Label.new()
	_boss_label.text = Loc.t(&"boss_name_upper")
	_boss_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_label(_boss_label, serif, 22, COL_GOLD, 2)
	boss_hdr.add_child(_boss_label)

	_boss_crowns_label = Label.new()
	_boss_crowns_label.text = "♛ 7 / 7"
	_boss_crowns_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_style_label(_boss_crowns_label, _font_ui_bold, 15, COL_IVORY)
	boss_hdr.add_child(_boss_crowns_label)

	# Seven individual Crown Icons synchronized 1:1 with the 7 health sections
	var crowns_row := HBoxContainer.new()
	crowns_row.name = "SevenCrownsRow"
	crowns_row.alignment = BoxContainer.ALIGNMENT_CENTER
	crowns_row.add_theme_constant_override("separation", 14)
	crowns_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	boss_box.add_child(crowns_row)

	_boss_crown_icons.clear()
	for i in range(7):
		var c_lbl := Label.new()
		c_lbl.name = "BossCrown_%d" % i
		c_lbl.text = "♛"
		_style_label(c_lbl, serif, 22, COL_GOLD_BRIGHT, 2)
		c_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		crowns_row.add_child(c_lbl)
		_boss_crown_icons.append(c_lbl)

	_boss_bar = ProgressBar.new()
	_boss_bar.max_value = 300.0
	_boss_bar.value = 300.0
	_boss_bar.show_percentage = false
	_boss_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boss_bar.custom_minimum_size = Vector2(444, 13)
	_boss_bar.add_theme_stylebox_override("background", _make_bar_bg_style())
	_boss_bar.add_theme_stylebox_override("fill", _make_bar_fill_style(Color("#9D2A3F")))
	boss_box.add_child(_boss_bar)

	_boss_target_label = Label.new()
	_boss_target_label.name = "BossTargetLabel"
	_boss_target_label.text = Loc.t(&"hud_boss_target_player")
	_boss_target_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_boss_target_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_style_label(_boss_target_label, _font_ui_bold, 13, Color("#FF9B71"))
	boss_box.add_child(_boss_target_label)

	var center_spacer := CenterContainer.new()
	center_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_spacer.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	center_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center_col.add_child(center_spacer)

	_objective_style_normal = _make_ribbon_style(COL_NAVY, COL_GOLD, 0.88)
	_objective_style_toast = _make_ribbon_style(COL_BURGUNDY, COL_GOLD_BRIGHT, 0.94)

	_objective_panel = PanelContainer.new()
	_objective_panel.add_theme_stylebox_override("panel", _objective_style_normal)
	_objective_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center_spacer.add_child(_objective_panel)

	_objective_label = Label.new()
	_objective_label.text = "❄  %s  ❄" % Loc.t(&"obj_defend_castle")
	_objective_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_objective_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_style_label(_objective_label, _font_ui_bold, 15, COL_IVORY)
	_objective_panel.add_child(_objective_label)

	# --- TOP RIGHT COLUMN: Snowball Inventory Card + Active Christmas Blessing Buffs ---
	var right_col := VBoxContainer.new()
	right_col.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	right_col.add_theme_constant_override("separation", 9)
	right_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_child(right_col)

	var sb_panel := PanelContainer.new()
	sb_panel.custom_minimum_size = Vector2(292, 0)
	sb_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	sb_panel.add_theme_stylebox_override("panel", _make_card_style(COL_NAVY, COL_GOLD, 0.88))
	sb_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right_col.add_child(sb_panel)

	var sb_box := VBoxContainer.new()
	sb_box.add_theme_constant_override("separation", 7)
	sb_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sb_panel.add_child(sb_box)

	var sb_header := HBoxContainer.new()
	sb_header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sb_box.add_child(sb_header)

	_snowball_label = Label.new()
	_snowball_label.text = Loc.t(&"hud_snowballs_title")
	_snowball_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_label(_snowball_label, _font_ui_bold, 16, COL_ICE)
	sb_header.add_child(_snowball_label)

	_snowball_value_label = Label.new()
	_snowball_value_label.text = "0 / 5"
	_snowball_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_style_label(_snowball_value_label, _font_ui_bold, 16, COL_SNOW)
	sb_header.add_child(_snowball_value_label)

	_snowball_bar = ProgressBar.new()
	_snowball_bar.max_value = 5.0
	_snowball_bar.value = 0.0
	_snowball_bar.show_percentage = false
	_snowball_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_snowball_bar.custom_minimum_size = Vector2(260, 9)
	_snowball_bar.add_theme_stylebox_override("background", _make_bar_bg_style())
	_snowball_bar_fill_style = _make_bar_fill_style(COL_ICE)
	_snowball_bar.add_theme_stylebox_override("fill", _snowball_bar_fill_style)
	sb_box.add_child(_snowball_bar)

	_snowball_slot_filled_style = StyleBoxFlat.new()
	_snowball_slot_filled_style.bg_color = Color("#EAF4FC")
	_snowball_slot_filled_style.border_color = Color(COL_GOLD_BRIGHT.r, COL_GOLD_BRIGHT.g, COL_GOLD_BRIGHT.b, 0.96)
	_snowball_slot_filled_style.set_border_width_all(2)
	_snowball_slot_filled_style.set_corner_radius_all(10)
	_snowball_slot_filled_style.anti_aliasing = true
	_snowball_slot_filled_style.anti_aliasing_size = 0.6

	_snowball_slot_empty_style = StyleBoxFlat.new()
	_snowball_slot_empty_style.bg_color = Color(0.06, 0.09, 0.16, 0.90)
	_snowball_slot_empty_style.border_color = Color(COL_ICE.r, COL_ICE.g, COL_ICE.b, 0.45)
	_snowball_slot_empty_style.set_border_width_all(2)
	_snowball_slot_empty_style.set_corner_radius_all(10)
	_snowball_slot_empty_style.anti_aliasing = true
	_snowball_slot_empty_style.anti_aliasing_size = 0.6

	var slots_row := HBoxContainer.new()
	slots_row.alignment = BoxContainer.ALIGNMENT_BEGIN
	slots_row.add_theme_constant_override("separation", 8)
	slots_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sb_box.add_child(slots_row)

	_snowball_slot_icons.clear()
	for i in range(5):
		var slot := Panel.new()
		slot.name = "SnowballSlot_%d" % i
		slot.custom_minimum_size = Vector2(20, 20)
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.add_theme_stylebox_override("panel", _snowball_slot_empty_style)
		slots_row.add_child(slot)
		_snowball_slot_icons.append(slot)

	var speed_row := HBoxContainer.new()
	speed_row.add_theme_constant_override("separation", 10)
	speed_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sb_box.add_child(speed_row)

	_speed_label = Label.new()
	_speed_label.text = Loc.t(&"hud_snowballs_empty")
	_style_label(_speed_label, _font_ui_med, 14, COL_IVORY_MUTED)
	speed_row.add_child(_speed_label)

	_speed_bar = ProgressBar.new()
	_speed_bar.max_value = 100.0
	_speed_bar.value = 0.0
	_speed_bar.show_percentage = false
	_speed_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_speed_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_speed_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_speed_bar.custom_minimum_size = Vector2(76, 7)
	_speed_bar.add_theme_stylebox_override("background", _make_bar_bg_style())
	_speed_fill_style = _make_bar_fill_style(COL_ICE)
	_speed_bar.add_theme_stylebox_override("fill", _speed_fill_style)
	speed_row.add_child(_speed_bar)

	# Compact Live Score & Best Score Card (Top-Right)
	_score_panel = PanelContainer.new()
	_score_panel.name = "ScoreCard"
	_score_panel.custom_minimum_size = Vector2(292, 0)
	_score_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_score_panel.add_theme_stylebox_override("panel", _make_card_style(COL_NAVY, COL_GOLD, 0.86))
	_score_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right_col.add_child(_score_panel)

	var score_box := VBoxContainer.new()
	score_box.add_theme_constant_override("separation", 3)
	score_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_score_panel.add_child(score_box)

	var score_row := HBoxContainer.new()
	score_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	score_box.add_child(score_row)

	_score_title_label = Label.new()
	_score_title_label.text = Loc.t(&"hud_score_title")
	_score_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_label(_score_title_label, _font_ui_bold, 15, COL_GOLD)
	score_row.add_child(_score_title_label)

	_score_value_label = Label.new()
	_score_value_label.text = "0"
	_score_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_style_label(_score_value_label, _font_ui_bold, 16, COL_GOLD_BRIGHT)
	score_row.add_child(_score_value_label)

	_score_best_label = Label.new()
	_score_best_label.text = ""
	_score_best_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_score_best_label.visible = false
	_style_label(_score_best_label, _font_ui_med, 12, COL_IVORY_MUTED)
	score_box.add_child(_score_best_label)

	_buffs_container = VBoxContainer.new()
	_buffs_container.name = "ActiveBlessingBuffs"
	_buffs_container.add_theme_constant_override("separation", 8)
	_buffs_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right_col.add_child(_buffs_container)

	# First-Person lightweight directional gift tracker pill (screen-space, avoids crosshair)
	_gift_tracker_style = _make_ribbon_style(COL_NAVY, COL_GOLD_BRIGHT, 0.92)
	_gift_tracker_style.content_margin_left = 14.0
	_gift_tracker_style.content_margin_right = 14.0
	_gift_tracker_style.content_margin_top = 6.0
	_gift_tracker_style.content_margin_bottom = 6.0

	_gift_tracker_panel = PanelContainer.new()
	_gift_tracker_panel.name = "GiftDirectionalTracker"
	_gift_tracker_panel.add_theme_stylebox_override("panel", _gift_tracker_style)
	_gift_tracker_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_gift_tracker_panel.visible = false
	_hud_root.add_child(_gift_tracker_panel)

	_gift_tracker_label = Label.new()
	_gift_tracker_label.text = Loc.t(&"hud_gift_tracker_on", ["❄", 8])
	_style_label(_gift_tracker_label, _font_ui_bold, 15, COL_GOLD_BRIGHT)
	_gift_tracker_panel.add_child(_gift_tracker_label)

	# Tutorial scout target indicator (overhead on-screen / edge-clamped off-screen)
	_scout_tracker_style = _make_ribbon_style(COL_BURGUNDY, Color("#EE6A58"), 0.94)
	_scout_tracker_style.border_width_left = 2
	_scout_tracker_style.border_width_right = 2
	_scout_tracker_style.border_width_top = 2
	_scout_tracker_style.border_width_bottom = 3
	_scout_tracker_style.content_margin_left = 16.0
	_scout_tracker_style.content_margin_right = 16.0
	_scout_tracker_style.content_margin_top = 7.0
	_scout_tracker_style.content_margin_bottom = 7.0

	_scout_tracker_panel = PanelContainer.new()
	_scout_tracker_panel.name = "ScoutTargetMarker"
	_scout_tracker_panel.add_theme_stylebox_override("panel", _scout_tracker_style)
	_scout_tracker_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scout_tracker_panel.visible = false
	_hud_root.add_child(_scout_tracker_panel)

	_scout_tracker_label = Label.new()
	_scout_tracker_label.text = Loc.t(&"hud_scout_on_screen", [12])
	_style_label(_scout_tracker_label, _font_ui_bold, 15, Color("#FFE8C2"))
	_scout_tracker_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scout_tracker_panel.add_child(_scout_tracker_label)

	# =========================================================================
	# NON-BLOCKING WAVE ANNOUNCEMENT BANNER (Upper-center, clears crosshair!)
	# =========================================================================
	_announce_root = CenterContainer.new()
	_announce_root.name = "WaveAnnouncementRoot"
	_announce_root.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_announce_root.offset_top = 172.0
	_announce_root.offset_bottom = 312.0
	_announce_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_announce_root.visible = false
	_hud_root.add_child(_announce_root)

	_announce_panel = PanelContainer.new()
	_announce_panel.custom_minimum_size = Vector2(480, 0)
	_announce_panel_style_normal = _make_card_style(COL_NAVY, COL_GOLD, 0.92)
	_announce_panel_style_normal.content_margin_left = 34.0
	_announce_panel_style_normal.content_margin_right = 34.0
	_announce_panel_style_normal.content_margin_top = 16.0
	_announce_panel_style_normal.content_margin_bottom = 16.0
	_announce_panel_style_miracle = _make_card_style(Color("#241908"), Color("#FFE39A"), 0.95)
	_announce_panel_style_miracle.border_width_left = 2
	_announce_panel_style_miracle.border_width_right = 2
	_announce_panel_style_miracle.border_width_top = 2
	_announce_panel_style_miracle.border_width_bottom = 3
	_announce_panel_style_miracle.content_margin_left = 36.0
	_announce_panel_style_miracle.content_margin_right = 36.0
	_announce_panel_style_miracle.content_margin_top = 18.0
	_announce_panel_style_miracle.content_margin_bottom = 18.0
	_announce_panel.add_theme_stylebox_override("panel", _announce_panel_style_normal)
	_announce_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_announce_root.add_child(_announce_panel)

	var ann_vbox := VBoxContainer.new()
	ann_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	ann_vbox.add_theme_constant_override("separation", 5)
	ann_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_announce_panel.add_child(ann_vbox)

	var ann_orn := Label.new()
	ann_orn.text = "—  ❄  —"
	ann_orn.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_style_label(ann_orn, serif, 16, COL_ICE)
	ann_vbox.add_child(ann_orn)

	_announce_title = Label.new()
	_announce_title.text = Loc.t(&"wave_1_roman")
	_announce_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_style_label(_announce_title, serif, 38, COL_GOLD_BRIGHT, 2)
	ann_vbox.add_child(_announce_title)

	_announce_subtitle = Label.new()
	_announce_subtitle.text = Loc.t(&"wave_1_subtitle")
	_announce_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_style_label(_announce_subtitle, serif, 22, COL_ICE, 2)
	ann_vbox.add_child(_announce_subtitle)

	# =========================================================================
	# BOTTOM CENTER: Contextual Wall Prompt + Slim Control Hints
	# =========================================================================
	var bottom_margin := MarginContainer.new()
	bottom_margin.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom_margin.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bottom_margin.offset_top = -152.0
	bottom_margin.offset_bottom = 0.0
	bottom_margin.add_theme_constant_override("margin_bottom", 12)
	bottom_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(bottom_margin)

	var bottom_stack := VBoxContainer.new()
	bottom_stack.alignment = BoxContainer.ALIGNMENT_END
	bottom_stack.add_theme_constant_override("separation", 8)
	bottom_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_margin.add_child(bottom_stack)

	var wall_prompt_center := CenterContainer.new()
	wall_prompt_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_stack.add_child(wall_prompt_center)

	_wall_prompt_panel = PanelContainer.new()
	_wall_prompt_panel.name = "WallRepairPromptCard"
	_wall_prompt_panel.custom_minimum_size = Vector2(370, 0)
	_wall_prompt_panel.add_theme_stylebox_override("panel", _make_card_style(COL_NAVY, COL_GOLD, 0.90))
	_wall_prompt_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wall_prompt_panel.visible = false
	wall_prompt_center.add_child(_wall_prompt_panel)

	var wp_box := VBoxContainer.new()
	wp_box.add_theme_constant_override("separation", 6)
	wp_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wall_prompt_panel.add_child(wp_box)

	var wp_hdr := HBoxContainer.new()
	wp_hdr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wp_box.add_child(wp_hdr)

	_wall_prompt_title = Label.new()
	_wall_prompt_title.text = "❄ %s" % Loc.t(&"wall_default")
	_wall_prompt_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_label(_wall_prompt_title, _font_ui_bold, 15, COL_ICE)
	wp_hdr.add_child(_wall_prompt_title)

	_wall_prompt_hp_label = Label.new()
	_wall_prompt_hp_label.text = "100 / 100"
	_wall_prompt_hp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_style_label(_wall_prompt_hp_label, _font_ui_bold, 15, COL_IVORY)
	wp_hdr.add_child(_wall_prompt_hp_label)

	_wall_prompt_bar = ProgressBar.new()
	_wall_prompt_bar.max_value = 100.0
	_wall_prompt_bar.value = 100.0
	_wall_prompt_bar.show_percentage = false
	_wall_prompt_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wall_prompt_bar.custom_minimum_size = Vector2(336, 10)
	_wall_prompt_bar.add_theme_stylebox_override("background", _make_bar_bg_style())
	_wall_prompt_bar_fill = _make_bar_fill_style(COL_ICE)
	_wall_prompt_bar.add_theme_stylebox_override("fill", _wall_prompt_bar_fill)
	wp_box.add_child(_wall_prompt_bar)

	_wall_prompt_action_label = Label.new()
	_wall_prompt_action_label.text = Loc.t(&"wall_prompt_repair", [1])
	_wall_prompt_action_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_style_label(_wall_prompt_action_label, _font_ui_bold, 15, COL_GOLD)
	wp_box.add_child(_wall_prompt_action_label)

	var bottom_center := CenterContainer.new()
	bottom_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_stack.add_child(bottom_center)

	_hints_panel = PanelContainer.new()
	var hints_style := _make_ribbon_style(COL_NAVY, Color(COL_GOLD.r, COL_GOLD.g, COL_GOLD.b, 0.58), 0.84)
	hints_style.content_margin_left = 20.0
	hints_style.content_margin_right = 20.0
	hints_style.content_margin_top = 7.0
	hints_style.content_margin_bottom = 7.0
	_hints_panel.add_theme_stylebox_override("panel", hints_style)
	_hints_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_center.add_child(_hints_panel)

	_hints_label = Label.new()
	_hints_label.text = Loc.t(&"hints_empty")
	_hints_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hints_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_style_label(_hints_label, _font_ui_med, 15, COL_IVORY)
	_hints_panel.add_child(_hints_label)

	# =========================================================================
	# CENTER: Refined Victorian First-Person Crosshair
	# =========================================================================
	_crosshair_root = Control.new()
	_crosshair_root.name = "FirstPersonCrosshair"
	_crosshair_root.set_anchors_preset(Control.PRESET_CENTER)
	_crosshair_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crosshair_root.visible = false
	_hud_root.add_child(_crosshair_root)

	_crosshair_parts.clear()
	var tick_specs: Array[Array] = [
		[-2.0, -2.0, 4.0, 4.0],
		[-14.0, -1.0, 8.0, 2.0],
		[6.0, -1.0, 8.0, 2.0],
		[-1.0, -14.0, 2.0, 8.0],
		[-1.0, 6.0, 2.0, 8.0],
	]
	for spec in tick_specs:
		var shadow_r := ColorRect.new()
		shadow_r.color = Color(0.03, 0.05, 0.10, 0.72)
		shadow_r.offset_left = float(spec[0]) - 1.0
		shadow_r.offset_top = float(spec[1]) - 1.0
		shadow_r.offset_right = float(spec[0]) + float(spec[2]) + 1.0
		shadow_r.offset_bottom = float(spec[1]) + float(spec[3]) + 1.0
		shadow_r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_crosshair_root.add_child(shadow_r)

		var fg := ColorRect.new()
		fg.color = Color(COL_GOLD.r, COL_GOLD.g, COL_GOLD.b, 0.94)
		fg.offset_left = float(spec[0])
		fg.offset_top = float(spec[1])
		fg.offset_right = float(spec[0]) + float(spec[2])
		fg.offset_bottom = float(spec[1]) + float(spec[3])
		fg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_crosshair_root.add_child(fg)
		_crosshair_parts.append(fg)

	# =========================================================================
	# PLAYER STUN OVERLAY (3-SECOND BOSS STUN FEEDBACK)
	# =========================================================================
	_player_stun_root = Control.new()
	_player_stun_root.name = "PlayerStunOverlay"
	_player_stun_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_player_stun_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_player_stun_root.visible = false
	_hud_root.add_child(_player_stun_root)

	_player_stun_vignette = ColorRect.new()
	_player_stun_vignette.name = "PlayerStunVignette"
	_player_stun_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	_player_stun_vignette.color = Color(0.95, 0.72, 0.24, 0.16)
	_player_stun_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_player_stun_root.add_child(_player_stun_vignette)

	var stun_center := CenterContainer.new()
	stun_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	stun_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_player_stun_root.add_child(stun_center)

	_player_stun_panel = PanelContainer.new()
	_player_stun_panel.name = "PlayerStunPanel"
	_player_stun_panel.custom_minimum_size = Vector2(390, 0)
	_player_stun_panel.add_theme_stylebox_override("panel", _make_card_style(Color("#2B1810"), COL_GOLD_BRIGHT, 0.92))
	_player_stun_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stun_center.add_child(_player_stun_panel)

	var stun_box := VBoxContainer.new()
	stun_box.alignment = BoxContainer.ALIGNMENT_CENTER
	stun_box.add_theme_constant_override("separation", 6)
	stun_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_player_stun_panel.add_child(stun_box)

	_player_stun_title_label = Label.new()
	_player_stun_title_label.text = "✦  %s  ✦" % Loc.t(&"hud_player_stunned_title")
	_player_stun_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_player_stun_title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_style_label(_player_stun_title_label, serif, 28, COL_GOLD_BRIGHT, 2)
	stun_box.add_child(_player_stun_title_label)

	_player_stun_sub_label = Label.new()
	_player_stun_sub_label.text = Loc.t(&"hud_player_stunned_sub", [3.0])
	_player_stun_sub_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_player_stun_sub_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_style_label(_player_stun_sub_label, _font_ui_bold, 14, COL_IVORY)
	stun_box.add_child(_player_stun_sub_label)

	_player_stun_bar = ProgressBar.new()
	_player_stun_bar.max_value = 3.0
	_player_stun_bar.value = 3.0
	_player_stun_bar.show_percentage = false
	_player_stun_bar.custom_minimum_size = Vector2(340, 10)
	_player_stun_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_player_stun_bar.add_theme_stylebox_override("background", _make_bar_bg_style())
	_player_stun_bar.add_theme_stylebox_override("fill", _make_bar_fill_style(COL_GOLD_BRIGHT))
	stun_box.add_child(_player_stun_bar)

	# =========================================================================
	# PAUSE, DEFEAT & VICTORY OVERLAYS
	# =========================================================================
	_pause_overlay = _build_modal_overlay(
		"PauseOverlay",
		serif,
		clean_sans,
		&"pause_title",
		&"pause_subtitle",
		[
			{"text_key": &"btn_resume", "accent": true, "cb": func() -> void: resume_requested.emit()},
			{"text_key": &"btn_restart_parlor", "accent": false, "cb": func() -> void: restart_requested.emit(false)},
			{"text_key": &"btn_replay_intro", "accent": false, "cb": func() -> void: restart_requested.emit(true)},
			{"text_key": &"btn_main_menu", "accent": false, "cb": func() -> void: main_menu_requested.emit()},
		],
		"pause"
	)

	_defeat_overlay = _build_modal_overlay(
		"DefeatOverlay",
		serif,
		clean_sans,
		&"defeat_title",
		&"defeat_subtitle",
		[
			{"text_key": &"btn_try_again", "accent": true, "cb": func() -> void: restart_requested.emit(false)},
			{"text_key": &"btn_main_menu", "accent": false, "cb": func() -> void: main_menu_requested.emit()},
		],
		"defeat"
	)

	_victory_overlay = _build_modal_overlay(
		"VictoryOverlay",
		serif,
		clean_sans,
		&"victory_title",
		&"victory_subtitle",
		[
			{"text_key": &"btn_play_again", "accent": true, "cb": func() -> void: restart_requested.emit(false)},
			{"text_key": &"btn_main_menu", "accent": false, "cb": func() -> void: main_menu_requested.emit()},
		],
		"victory"
	)


func _build_modal_overlay(
	overlay_name: String,
	serif_font: Font,
	sans_font: Font,
	title_key: StringName,
	subtitle_key: StringName,
	buttons: Array,
	modal_slot: String = ""
) -> ColorRect:
	var bg := ColorRect.new()
	bg.name = overlay_name
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.03, 0.05, 0.10, 0.80)
	add_child(bg)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(540, 0)
	var card_style := _make_card_style(COL_NAVY, COL_GOLD, 0.96)
	card_style.content_margin_left = 36.0
	card_style.content_margin_right = 36.0
	card_style.content_margin_top = 30.0
	card_style.content_margin_bottom = 30.0
	card.add_theme_stylebox_override("panel", card_style)
	center.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 14)
	card.add_child(vbox)

	var ornament := Label.new()
	ornament.text = "—  ❄  —"
	ornament.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_style_label(ornament, serif_font, 18, COL_GOLD_MUTED)
	vbox.add_child(ornament)

	var title := Label.new()
	title.text = Loc.t(title_key)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_style_label(title, serif_font, 36, COL_GOLD, 2)
	vbox.add_child(title)

	var sub := Label.new()
	sub.text = Loc.t(subtitle_key)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_label(sub, sans_font, 17, COL_IVORY_MUTED)
	vbox.add_child(sub)

	if modal_slot == "pause":
		var lang_row := HBoxContainer.new()
		lang_row.alignment = BoxContainer.ALIGNMENT_CENTER
		lang_row.add_theme_constant_override("separation", 14)
		vbox.add_child(lang_row)

		_pause_lang_label = Label.new()
		_pause_lang_label.text = Loc.t(&"pause_language")
		_style_label(_pause_lang_label, _font_ui_bold if _font_ui_bold != null else sans_font, 16, COL_GOLD)
		lang_row.add_child(_pause_lang_label)

		_pause_lang_picker = OptionButton.new()
		_pause_lang_picker.name = "PauseLanguagePicker"
		_pause_lang_picker.custom_minimum_size = Vector2(184, 42)
		_pause_lang_picker.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		_pause_lang_picker.add_theme_font_override("font", _font_ui_med if _font_ui_med != null else sans_font)
		_pause_lang_picker.add_theme_font_size_override("font_size", 16)
		_pause_lang_picker.add_theme_constant_override("icon_max_width", 22)
		_pause_lang_picker.get_popup().add_theme_font_override("font", _font_ui_med if _font_ui_med != null else sans_font)
		_pause_lang_picker.get_popup().add_theme_constant_override("icon_max_width", 22)
		for index in range(Loc.SUPPORTED_LOCALES.size()):
			var loc_code: StringName = Loc.SUPPORTED_LOCALES[index]
			_pause_lang_picker.add_icon_item(Flags.icon(index), String(Loc.LOCALE_DISPLAY_NAMES[loc_code]))
		var opt_norm := _make_card_style(Color(0.09, 0.14, 0.24, 1.0), COL_GOLD_MUTED, 0.96)
		opt_norm.content_margin_left = 12.0
		opt_norm.content_margin_right = 12.0
		opt_norm.content_margin_top = 6.0
		opt_norm.content_margin_bottom = 6.0
		var opt_hover := _make_card_style(Color(0.16, 0.22, 0.34, 1.0), COL_GOLD_BRIGHT, 1.0)
		opt_hover.content_margin_left = 12.0
		opt_hover.content_margin_right = 12.0
		opt_hover.content_margin_top = 6.0
		opt_hover.content_margin_bottom = 6.0
		_pause_lang_picker.add_theme_stylebox_override("normal", opt_norm)
		_pause_lang_picker.add_theme_stylebox_override("hover", opt_hover)
		_pause_lang_picker.add_theme_stylebox_override("pressed", opt_hover)
		_pause_lang_picker.add_theme_color_override("font_color", COL_IVORY)
		var init_idx := Loc.SUPPORTED_LOCALES.find(Loc.get_locale())
		_pause_lang_picker.select(init_idx if init_idx >= 0 else 1)
		_pause_lang_picker.item_selected.connect(_on_pause_language_selected)
		lang_row.add_child(_pause_lang_picker)
	elif modal_slot == "defeat" or modal_slot == "victory":
		var score_lbl := Label.new()
		score_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		score_lbl.visible = false
		_style_label(score_lbl, _font_ui_bold if _font_ui_bold != null else sans_font, 20, COL_GOLD_BRIGHT, 2)
		vbox.add_child(score_lbl)

		var new_rec_lbl := Label.new()
		new_rec_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		new_rec_lbl.visible = false
		_style_label(new_rec_lbl, _font_ui_bold if _font_ui_bold != null else sans_font, 15, COL_GOLD, 1)
		vbox.add_child(new_rec_lbl)

		var stats_lbl := Label.new()
		stats_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_style_label(stats_lbl, sans_font, 15, COL_ICE)
		vbox.add_child(stats_lbl)

		var board_panel := PanelContainer.new()
		board_panel.name = "%sLeaderboardPanel" % modal_slot.capitalize()
		var b_style := _make_card_style(Color(0.05, 0.08, 0.15, 1.0), COL_GOLD_MUTED, 0.90)
		b_style.content_margin_left = 18.0
		b_style.content_margin_right = 18.0
		b_style.content_margin_top = 10.0
		b_style.content_margin_bottom = 10.0
		board_panel.add_theme_stylebox_override("panel", b_style)
		board_panel.visible = false
		vbox.add_child(board_panel)

		var board_vbox := VBoxContainer.new()
		board_vbox.add_theme_constant_override("separation", 5)
		board_panel.add_child(board_vbox)

		var board_title := Label.new()
		board_title.text = Loc.t(&"leaderboard_title")
		board_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_style_label(board_title, _font_ui_bold if _font_ui_bold != null else sans_font, 14, COL_GOLD)
		board_vbox.add_child(board_title)

		var board_body := Label.new()
		board_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_style_label(board_body, sans_font, 14, COL_IVORY)
		board_vbox.add_child(board_body)

		if modal_slot == "defeat":
			_defeat_score_label = score_lbl
			_defeat_new_record_label = new_rec_lbl
			_defeat_stats_label = stats_lbl
			_defeat_board_panel = board_panel
			_defeat_board_title = board_title
			_defeat_board_body = board_body
		elif modal_slot == "victory":
			_victory_score_label = score_lbl
			_victory_new_record_label = new_rec_lbl
			_victory_stats_label = stats_lbl
			_victory_board_panel = board_panel
			_victory_board_title = board_title
			_victory_board_body = board_body

	var btn_box := VBoxContainer.new()
	btn_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	btn_box.add_theme_constant_override("separation", 10)
	vbox.add_child(btn_box)

	var btn_refs: Array = []
	for b in buttons:
		var btn := Button.new()
		var t_key: StringName = b["text_key"]
		btn.text = Loc.t(t_key)
		btn.custom_minimum_size = Vector2(290, 48)
		btn.add_theme_font_override("font", _font_ui_bold if _font_ui_bold != null else sans_font)
		btn.add_theme_font_size_override("font_size", 18)
		var bg_col := COL_BURGUNDY if bool(b["accent"]) else Color(0.11, 0.16, 0.27, 1.0)
		var st := _make_card_style(bg_col, COL_GOLD, 0.96)
		st.content_margin_top = 10.0
		st.content_margin_bottom = 10.0
		btn.add_theme_stylebox_override("normal", st)
		var hover := _make_card_style(bg_col.lightened(0.14), COL_GOLD_BRIGHT, 1.0)
		hover.content_margin_top = 10.0
		hover.content_margin_bottom = 10.0
		btn.add_theme_stylebox_override("hover", hover)
		btn.add_theme_color_override("font_color", COL_IVORY)
		var cb: Callable = b["cb"]
		btn.pressed.connect(cb)
		btn_box.add_child(btn)
		btn_refs.append({"button": btn, "text_key": t_key})

	_modal_refs[overlay_name] = {
		"title": title,
		"title_key": title_key,
		"subtitle": sub,
		"subtitle_key": subtitle_key,
		"buttons": btn_refs,
	}

	return bg


func _make_card_style(bg: Color, border: Color, alpha: float) -> StyleBoxFlat:
	var st := StyleBoxFlat.new()
	st.bg_color = Color(bg.r, bg.g, bg.b, alpha)
	st.border_color = Color(border.r, border.g, border.b, 0.85)
	st.set_border_width_all(2)
	st.set_corner_radius_all(8)
	st.anti_aliasing = true
	st.anti_aliasing_size = 0.55
	st.shadow_color = Color(0.0, 0.0, 0.0, 0.44)
	st.shadow_size = 8
	st.shadow_offset = Vector2(0, 3)
	st.content_margin_left = 16.0
	st.content_margin_right = 16.0
	st.content_margin_top = 10.0
	st.content_margin_bottom = 10.0
	return st


func _make_ribbon_style(bg: Color, border: Color, alpha: float) -> StyleBoxFlat:
	var st := StyleBoxFlat.new()
	st.bg_color = Color(bg.r, bg.g, bg.b, alpha)
	st.border_color = Color(border.r, border.g, border.b, 0.84)
	st.set_border_width_all(2)
	st.set_corner_radius_all(16)
	st.anti_aliasing = true
	st.anti_aliasing_size = 0.55
	st.shadow_color = Color(0.0, 0.0, 0.0, 0.36)
	st.shadow_size = 6
	st.shadow_offset = Vector2(0, 2)
	st.content_margin_left = 22.0
	st.content_margin_right = 22.0
	st.content_margin_top = 8.0
	st.content_margin_bottom = 8.0
	return st


func _make_bar_bg_style() -> StyleBoxFlat:
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.04, 0.06, 0.11, 0.96)
	st.border_color = Color(COL_GOLD.r, COL_GOLD.g, COL_GOLD.b, 0.42)
	st.set_border_width_all(1)
	st.set_corner_radius_all(4)
	st.anti_aliasing = true
	st.anti_aliasing_size = 0.5
	return st


func _make_bar_fill_style(col: Color) -> StyleBoxFlat:
	var st := StyleBoxFlat.new()
	st.bg_color = col
	st.set_corner_radius_all(4)
	st.anti_aliasing = true
	st.anti_aliasing_size = 0.5
	return st


func _make_keycap_style() -> StyleBoxFlat:
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.11, 0.16, 0.27, 0.98)
	st.border_color = Color(COL_GOLD_BRIGHT.r, COL_GOLD_BRIGHT.g, COL_GOLD_BRIGHT.b, 0.96)
	st.border_width_left = 2
	st.border_width_right = 2
	st.border_width_top = 2
	st.border_width_bottom = 4
	st.set_corner_radius_all(7)
	st.anti_aliasing = true
	st.anti_aliasing_size = 0.55
	st.shadow_color = Color(0.0, 0.0, 0.0, 0.42)
	st.shadow_size = 4
	st.shadow_offset = Vector2(0, 2)
	st.content_margin_left = 13.0
	st.content_margin_right = 13.0
	st.content_margin_top = 7.0
	st.content_margin_bottom = 7.0
	return st
