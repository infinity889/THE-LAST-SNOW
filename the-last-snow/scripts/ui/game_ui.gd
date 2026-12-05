class_name GameUI
extends Control

const GameConfigScript := preload("res://scripts/data/game_config.gd")
const GameManagerScript := preload("res://scripts/core/game_manager.gd")
const LocScript := preload("res://scripts/ui/loc.gd")

@export var game_manager_path: NodePath
@export var wave_manager_path: NodePath
@export var building_system_path: NodePath
@export var tutorial_controller_path: NodePath
@export var snow_globe_path: NodePath
@export var boss_encounter_path: NodePath
@export var audio_manager_path: NodePath
@export var base_path: NodePath

var _game_manager: Node = null
var _wave_manager: Node = null
var _building_system: Node = null
var _tutorial_controller: Node = null
var _snow_globe: Node = null
var _boss_encounter: Node = null
var _audio_manager: Node = null
var _base: Node = null

var _overlays: Dictionary = {}
var _prologue_index: int = 0
var _prologue_label: Label = null
var _settings_box: VBoxContainer = null
var _credits_label: Label = null

# HUD elements
var _castle_label: Label = null
var _castle_bar: ProgressBar = null
var _wave_label: Label = null
var _timer_label: Label = null
var _snowball_label: Label = null
var _snowball_bar: ProgressBar = null
var _banner_panel: PanelContainer = null
var _banner_label: Label = null
var _tutorial_panel: PanelContainer = null
var _tutorial_label: Label = null
var _controls_label: Label = null
var _crosshair: Control = null

# Result elements
var _result_title: Label = null
var _result_reason: Label = null
var _result_stats: Label = null

var _banner_timer: float = 0.0
var _shown_heavy_tip: bool = false
var _last_finish_won: bool = false
var _last_finish_reason: StringName = &""
var _current_boss_crowns: int = 7


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	_resolve_refs()
	_build_ui_tree()
	_connect_signals()
	_sync_overlays_for_state(GameManagerScript.State.MAIN_MENU)


func _process(delta: float) -> void:
	if _banner_timer > 0.0:
		_banner_timer -= delta
		if _banner_timer <= 0.0 and _banner_panel != null:
			_banner_panel.visible = false


func _unhandled_input(event: InputEvent) -> void:
	if _game_manager == null:
		return
	var st := int(_game_manager.get("current_state"))

	if st == GameManagerScript.State.PROLOGUE:
		if event.is_action_pressed(&"ui_accept") or event.is_action_pressed(&"pause"):
			on_prologue_next_pressed()
			get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed(&"pause"):
		if st == GameManagerScript.State.PAUSED:
			toggle_pause()
			get_viewport().set_input_as_handled()
		elif bool(_game_manager.call("is_gameplay_active")):
			if _building_system != null and int(_building_system.get("current_mode")) != 0:
				return # Let BuildingSystem cancel build mode first
			toggle_pause()
			get_viewport().set_input_as_handled()


func is_overlay_visible(overlay_name: StringName) -> bool:
	var node: Control = _overlays.get(overlay_name, null)
	return node != null and node.visible


func is_crosshair_visible() -> bool:
	return _crosshair != null and _crosshair.visible


func on_play_pressed() -> void:
	if _audio_manager != null and _audio_manager.has_method("start_music"):
		_audio_manager.call("start_music")
	_prologue_index = 0
	_shown_heavy_tip = false
	if _game_manager != null:
		_game_manager.call("start_session", false)
	_update_prologue_slide()


func on_prologue_next_pressed() -> void:
	_prologue_index += 1
	if _prologue_index >= 3:
		on_skip_prologue_pressed()
	else:
		_update_prologue_slide()


func on_skip_prologue_pressed() -> void:
	if _game_manager != null:
		_game_manager.call("transition_to", GameManagerScript.State.TUTORIAL)


func on_skip_tutorial_pressed() -> void:
	if _tutorial_controller != null and _tutorial_controller.has_method("skip_tutorial"):
		_tutorial_controller.call("skip_tutorial")


func toggle_pause() -> void:
	if _game_manager == null:
		return
	var is_paused := int(_game_manager.get("current_state")) == GameManagerScript.State.PAUSED
	_game_manager.call("set_paused", not is_paused)


func on_play_again_pressed() -> void:
	if _audio_manager != null and _audio_manager.has_method("start_music"):
		_audio_manager.call("start_music")
	_shown_heavy_tip = false
	if _game_manager != null:
		_game_manager.call("reset_session")
	if _wave_manager != null and _wave_manager.has_method("start_waves"):
		_wave_manager.call("start_waves")


func on_main_menu_pressed() -> void:
	if _game_manager != null:
		_game_manager.call("reset_session")
		_game_manager.call("transition_to", GameManagerScript.State.MAIN_MENU)


func on_epilogue_continue_pressed() -> void:
	_hide_all_overlays()
	_populate_result_screen(_last_finish_won, _last_finish_reason)
	_set_overlay_visible(&"result", true)


func show_banner(text: String, duration: float = 3.5) -> void:
	if _banner_panel == null or _banner_label == null:
		return
	_banner_label.text = text
	_banner_panel.visible = true
	_banner_timer = duration


func _resolve_refs() -> void:
	if not game_manager_path.is_empty():
		_game_manager = get_node_or_null(game_manager_path)
	if not wave_manager_path.is_empty():
		_wave_manager = get_node_or_null(wave_manager_path)
	if not building_system_path.is_empty():
		_building_system = get_node_or_null(building_system_path)
	if not tutorial_controller_path.is_empty():
		_tutorial_controller = get_node_or_null(tutorial_controller_path)
	if not snow_globe_path.is_empty():
		_snow_globe = get_node_or_null(snow_globe_path)
	if not boss_encounter_path.is_empty():
		_boss_encounter = get_node_or_null(boss_encounter_path)
	if not audio_manager_path.is_empty():
		_audio_manager = get_node_or_null(audio_manager_path)
	if not base_path.is_empty():
		_base = get_node_or_null(base_path)


func _connect_signals() -> void:
	if _game_manager != null:
		_game_manager.connect("state_changed", _on_state_changed)
		_game_manager.connect("base_hp_changed", _on_base_hp_changed)
		_game_manager.connect("snow_mass_changed", _on_snow_mass_changed)
		_game_manager.connect("night_timer_updated", _on_night_timer_updated)
		_game_manager.connect("boss_crowns_changed", _on_boss_crowns_changed)
		_game_manager.connect("game_finished", _on_game_finished)

	if _wave_manager != null:
		_wave_manager.connect("wave_warning_started", _on_wave_warning)

	if _building_system != null:
		_building_system.connect("build_rejected", _on_build_rejected)

	if _tutorial_controller != null:
		_tutorial_controller.connect("step_changed", _on_tutorial_step_changed)

	if _snow_globe != null:
		_snow_globe.connect("emergency_refill_changed", func(active: bool) -> void:
			if active:
				show_banner(LocScript.t(&"banner_emergency_snow"), 4.0)
		)

	if _boss_encounter != null:
		_boss_encounter.connect("intro_started", func() -> void:
			show_banner(LocScript.t(&"banner_slipper_intro"), 3.0)
			var boss: Node = _boss_encounter.call("get_active_boss")
			if boss != null and not boss.is_connected("state_changed", _on_boss_state_changed):
				boss.connect("state_changed", _on_boss_state_changed)
		)


func _on_state_changed(_prev: int, new_state: int) -> void:
	_sync_overlays_for_state(new_state)
	_refresh_wave_header(new_state)


func _on_base_hp_changed(current: float, maximum: float) -> void:
	if _castle_label != null:
		_castle_label.text = LocScript.t(&"hud_castle", [int(roundf(current)), int(roundf(maximum))])
	if _castle_bar != null:
		_castle_bar.max_value = maxf(1.0, maximum)
		_castle_bar.value = current


func _on_snow_mass_changed(current: float, maximum: float) -> void:
	if _snowball_label != null:
		_snowball_label.text = LocScript.t(&"hud_snowball", [int(roundf(current))])
	if _snowball_bar != null:
		_snowball_bar.max_value = maxf(1.0, maximum)
		_snowball_bar.value = current
	if current >= 65.0 and not _shown_heavy_tip:
		_shown_heavy_tip = true
		show_banner(LocScript.t(&"banner_heavy_ball"), 3.2)


func _on_night_timer_updated(remaining: float, _total: float) -> void:
	if _timer_label != null:
		_timer_label.text = _format_time(remaining)


func _on_boss_crowns_changed(remaining: int) -> void:
	_current_boss_crowns = remaining
	if _wave_label != null:
		_wave_label.text = LocScript.t(&"hud_boss_crowns", [remaining])


func _on_boss_state_changed(boss_state: int) -> void:
	# BossController.BossState.STUNNED == 5
	if boss_state == 5:
		show_banner(LocScript.t(&"banner_boss_stunned"), 3.2)


func _on_wave_warning(wave_index: int, routes: Array, countdown: float) -> void:
	var names := PackedStringArray()
	for r in routes:
		names.append(str(r))
	show_banner(LocScript.t(&"banner_warning", [wave_index, ", ".join(names), int(ceilf(countdown))]), countdown)


func _on_build_rejected(reason: StringName) -> void:
	if reason == &"insufficient_snow":
		show_banner(LocScript.t(&"banner_build_rejected_snow"), 2.2)
	elif reason == &"limit_reached":
		show_banner(LocScript.t(&"banner_build_rejected_limit"), 2.2)
	elif reason != &"inactive_state":
		show_banner(LocScript.t(&"banner_build_rejected_slot"), 2.0)


func _on_tutorial_step_changed(step: int, prompt: String) -> void:
	if _tutorial_panel == null or _tutorial_label == null:
		return
	var active := not prompt.is_empty() and step >= 1 and step <= 4
	_tutorial_panel.visible = active
	_tutorial_label.text = prompt


func _on_game_finished(won: bool, reason: StringName) -> void:
	_last_finish_won = won
	_last_finish_reason = reason
	_hide_all_overlays()
	if won:
		_set_overlay_visible(&"epilogue", true)
	else:
		_populate_result_screen(won, reason)
		_set_overlay_visible(&"result", true)


func _sync_overlays_for_state(st: int) -> void:
	_hide_all_overlays()
	if _crosshair != null:
		_crosshair.visible = false
	match st:
		GameManagerScript.State.MAIN_MENU:
			_set_overlay_visible(&"main_menu", true)
		GameManagerScript.State.PROLOGUE:
			_set_overlay_visible(&"prologue", true)
		GameManagerScript.State.TUTORIAL, GameManagerScript.State.WAVE_1, GameManagerScript.State.WAVE_2, GameManagerScript.State.WAVE_3, GameManagerScript.State.BOSS_INTRO, GameManagerScript.State.BOSS_FIGHT:
			_set_overlay_visible(&"hud", true)
			if _crosshair != null:
				_crosshair.visible = (st != GameManagerScript.State.BOSS_INTRO)
		GameManagerScript.State.PAUSED:
			_set_overlay_visible(&"hud", true)
			_set_overlay_visible(&"pause", true)
		GameManagerScript.State.VICTORY:
			_set_overlay_visible(&"epilogue", true)
		GameManagerScript.State.DEFEAT:
			_populate_result_screen(false, _last_finish_reason)
			_set_overlay_visible(&"result", true)


func _refresh_wave_header(st: int) -> void:
	if _wave_label == null:
		return
	match st:
		GameManagerScript.State.TUTORIAL:
			_wave_label.text = LocScript.t(&"hud_tutorial")
		GameManagerScript.State.WAVE_1:
			_wave_label.text = LocScript.t(&"hud_wave", [1, 3])
		GameManagerScript.State.WAVE_2:
			_wave_label.text = LocScript.t(&"hud_wave", [2, 3])
		GameManagerScript.State.WAVE_3:
			_wave_label.text = LocScript.t(&"hud_wave", [3, 3])
		GameManagerScript.State.BOSS_INTRO:
			_wave_label.text = LocScript.t(&"hud_boss_intro")
		GameManagerScript.State.BOSS_FIGHT:
			_wave_label.text = LocScript.t(&"hud_boss_crowns", [_current_boss_crowns])


func _populate_result_screen(won: bool, reason: StringName) -> void:
	if _result_title != null:
		_result_title.text = LocScript.t(&"result_victory" if won else &"result_defeat")
		_result_title.add_theme_color_override(
			"font_color",
			GameConfigScript.COLOR_GOLD if won else Color(0.95, 0.36, 0.36, 1.0)
		)
	if _result_reason != null:
		var reason_key := &"reason_boss_defeated"
		if reason == &"base_destroyed":
			reason_key = &"reason_base_destroyed"
		elif reason == &"night_expired":
			reason_key = &"reason_night_expired"
		elif not won:
			reason_key = &"reason_base_destroyed"
		_result_reason.text = LocScript.t(reason_key)
	if _result_stats != null:
		var hp := int(roundf(float(_base.get("current_hp")))) if _base != null else 0
		var total_limit := 480.0
		var rem := 480.0
		if _game_manager != null:
			rem = float(_game_manager.get("night_time_remaining"))
			var cfg: Resource = _game_manager.get("config")
			if cfg != null:
				total_limit = float(cfg.get("night_time_limit_sec"))
		var elapsed := maxf(0.0, total_limit - rem)
		_result_stats.text = LocScript.t(&"result_stats", [hp, _format_time(elapsed)])


func _update_prologue_slide() -> void:
	if _prologue_label == null:
		return
	var keys: Array[StringName] = [&"prologue_1", &"prologue_2", &"prologue_3"]
	_prologue_label.text = LocScript.t(keys[clampi(_prologue_index, 0, keys.size() - 1)])


func _hide_all_overlays() -> void:
	for key in _overlays:
		var ctrl: Control = _overlays[key]
		if ctrl != null:
			ctrl.visible = false


func _set_overlay_visible(key: StringName, is_vis: bool) -> void:
	var ctrl: Control = _overlays.get(key, null)
	if ctrl != null:
		ctrl.visible = is_vis


func _format_time(seconds: float) -> String:
	var s := maxi(0, int(roundf(seconds)))
	return "%02d:%02d" % [s / 60, s % 60]


func _make_card_style(bg_alpha: float = 0.9) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.09, 0.13, 0.2, bg_alpha)
	style.border_color = GameConfigScript.COLOR_GOLD
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.content_margin_left = 22.0
	style.content_margin_right = 22.0
	style.content_margin_top = 18.0
	style.content_margin_bottom = 18.0
	return style


func _make_button(label_text: String, cb: Callable, accent: bool = false) -> Button:
	var btn := Button.new()
	btn.text = label_text
	btn.custom_minimum_size = Vector2(220, 44)
	btn.add_theme_font_size_override("font_size", 18)
	if accent:
		var st := StyleBoxFlat.new()
		st.bg_color = GameConfigScript.COLOR_COAT
		st.border_color = GameConfigScript.COLOR_GOLD
		st.set_border_width_all(2)
		st.set_corner_radius_all(8)
		btn.add_theme_stylebox_override("normal", st)
	btn.pressed.connect(cb)
	return btn


func _build_ui_tree() -> void:
	_build_main_menu()
	_build_prologue()
	_build_hud()
	_build_pause()
	_build_epilogue()
	_build_result()


func _build_main_menu() -> void:
	var root_bg := ColorRect.new()
	root_bg.name = "MainMenuOverlay"
	root_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_bg.color = Color(0.06, 0.09, 0.15, 0.62)
	add_child(root_bg)
	_overlays[&"main_menu"] = root_bg

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_bg.add_child(center)

	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", _make_card_style(0.92))
	card.custom_minimum_size = Vector2(560, 0)
	center.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	card.add_child(vbox)

	var title := Label.new()
	title.text = LocScript.t(&"title")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 32)
	title.add_theme_color_override("font_color", GameConfigScript.COLOR_GOLD)
	vbox.add_child(title)

	var sub := Label.new()
	sub.text = LocScript.t(&"subtitle")
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.add_theme_font_size_override("font_size", 16)
	sub.add_theme_color_override("font_color", GameConfigScript.COLOR_SNOW)
	vbox.add_child(sub)

	var btn_box := VBoxContainer.new()
	btn_box.add_theme_constant_override("separation", 10)
	btn_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	vbox.add_child(btn_box)

	btn_box.add_child(_make_button(LocScript.t(&"btn_play"), on_play_pressed, true))
	btn_box.add_child(_make_button(LocScript.t(&"btn_settings"), func() -> void:
		if _settings_box != null:
			_settings_box.visible = not _settings_box.visible
		if _credits_label != null:
			_credits_label.visible = false
	))
	btn_box.add_child(_make_button(LocScript.t(&"btn_credits"), func() -> void:
		if _credits_label != null:
			_credits_label.visible = not _credits_label.visible
		if _settings_box != null:
			_settings_box.visible = false
	))

	_settings_box = _make_volume_controls()
	_settings_box.visible = false
	vbox.add_child(_settings_box)

	_credits_label = Label.new()
	_credits_label.text = LocScript.t(&"credits_text")
	_credits_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_credits_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_credits_label.add_theme_font_size_override("font_size", 14)
	_credits_label.visible = false
	vbox.add_child(_credits_label)


func _build_prologue() -> void:
	var bg := ColorRect.new()
	bg.name = "PrologueOverlay"
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.05, 0.08, 0.14, 0.72)
	add_child(bg)
	_overlays[&"prologue"] = bg

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.add_child(center)

	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", _make_card_style(0.95))
	card.custom_minimum_size = Vector2(680, 0)
	center.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 18)
	card.add_child(vbox)

	_prologue_label = Label.new()
	_prologue_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prologue_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_prologue_label.add_theme_font_size_override("font_size", 22)
	_prologue_label.add_theme_color_override("font_color", GameConfigScript.COLOR_SNOW)
	vbox.add_child(_prologue_label)

	var hbox := HBoxContainer.new()
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox.add_theme_constant_override("separation", 16)
	vbox.add_child(hbox)

	hbox.add_child(_make_button(LocScript.t(&"btn_next"), on_prologue_next_pressed, true))
	hbox.add_child(_make_button(LocScript.t(&"btn_skip"), on_skip_prologue_pressed))


func _build_hud() -> void:
	var hud := Control.new()
	hud.name = "HUD"
	hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hud)
	_overlays[&"hud"] = hud

	# Top bar
	var top_panel := PanelContainer.new()
	top_panel.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_panel.offset_left = 18.0
	top_panel.offset_right = -18.0
	top_panel.offset_top = 12.0
	top_panel.offset_bottom = 78.0
	top_panel.add_theme_stylebox_override("panel", _make_card_style(0.82))
	top_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(top_panel)

	var top_hbox := HBoxContainer.new()
	top_hbox.add_theme_constant_override("separation", 24)
	top_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	top_hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_panel.add_child(top_hbox)

	# Castle HP block
	var castle_box := VBoxContainer.new()
	castle_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_hbox.add_child(castle_box)
	_castle_label = Label.new()
	_castle_label.text = LocScript.t(&"hud_castle", [100, 100])
	_castle_label.add_theme_font_size_override("font_size", 16)
	castle_box.add_child(_castle_label)
	_castle_bar = ProgressBar.new()
	_castle_bar.max_value = 100.0
	_castle_bar.value = 100.0
	_castle_bar.show_percentage = false
	_castle_bar.custom_minimum_size = Vector2(200, 14)
	castle_box.add_child(_castle_bar)

	# Wave + Night timer block
	var center_box := VBoxContainer.new()
	center_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_box.alignment = BoxContainer.ALIGNMENT_CENTER
	top_hbox.add_child(center_box)
	_wave_label = Label.new()
	_wave_label.text = LocScript.t(&"hud_wave", [1, 3])
	_wave_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_wave_label.add_theme_font_size_override("font_size", 19)
	_wave_label.add_theme_color_override("font_color", GameConfigScript.COLOR_GOLD)
	center_box.add_child(_wave_label)
	_timer_label = Label.new()
	_timer_label.text = "08:00"
	_timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_timer_label.add_theme_font_size_override("font_size", 15)
	center_box.add_child(_timer_label)

	# Snowball mass block
	var ball_box := VBoxContainer.new()
	ball_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_hbox.add_child(ball_box)
	_snowball_label = Label.new()
	_snowball_label.text = LocScript.t(&"hud_snowball", [0])
	_snowball_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_snowball_label.add_theme_font_size_override("font_size", 16)
	ball_box.add_child(_snowball_label)
	_snowball_bar = ProgressBar.new()
	_snowball_bar.max_value = 100.0
	_snowball_bar.value = 0.0
	_snowball_bar.show_percentage = false
	_snowball_bar.custom_minimum_size = Vector2(200, 14)
	ball_box.add_child(_snowball_bar)

	# Tutorial prompt bar (with Skip button)
	_tutorial_panel = PanelContainer.new()
	_tutorial_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_tutorial_panel.offset_left = -360.0
	_tutorial_panel.offset_right = 360.0
	_tutorial_panel.offset_top = 88.0
	_tutorial_panel.offset_bottom = 148.0
	_tutorial_panel.add_theme_stylebox_override("panel", _make_card_style(0.9))
	_tutorial_panel.visible = false
	hud.add_child(_tutorial_panel)

	var tut_hbox := HBoxContainer.new()
	tut_hbox.add_theme_constant_override("separation", 16)
	_tutorial_panel.add_child(tut_hbox)

	_tutorial_label = Label.new()
	_tutorial_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tutorial_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tutorial_label.add_theme_font_size_override("font_size", 16)
	tut_hbox.add_child(_tutorial_label)

	var skip_tut_btn := Button.new()
	skip_tut_btn.text = LocScript.t(&"btn_skip_tutorial")
	skip_tut_btn.pressed.connect(on_skip_tutorial_pressed)
	tut_hbox.add_child(skip_tut_btn)

	# Contextual threat/event banner
	_banner_panel = PanelContainer.new()
	_banner_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_banner_panel.offset_left = -320.0
	_banner_panel.offset_right = 320.0
	_banner_panel.offset_top = 156.0
	_banner_panel.offset_bottom = 204.0
	_banner_panel.add_theme_stylebox_override("panel", _make_card_style(0.88))
	_banner_panel.visible = false
	_banner_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(_banner_panel)

	_banner_label = Label.new()
	_banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_label.add_theme_font_size_override("font_size", 17)
	_banner_label.add_theme_color_override("font_color", GameConfigScript.COLOR_GOLD)
	_banner_panel.add_child(_banner_label)

	# Bottom controls bar
	var bottom_panel := PanelContainer.new()
	bottom_panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom_panel.offset_left = 60.0
	bottom_panel.offset_right = -60.0
	bottom_panel.offset_top = -54.0
	bottom_panel.offset_bottom = -12.0
	bottom_panel.add_theme_stylebox_override("panel", _make_card_style(0.78))
	bottom_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(bottom_panel)

	_controls_label = Label.new()
	_controls_label.text = LocScript.t(&"hud_controls")
	_controls_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_controls_label.add_theme_font_size_override("font_size", 15)
	_controls_label.add_theme_color_override("font_color", GameConfigScript.COLOR_SNOW)
	bottom_panel.add_child(_controls_label)

	# First-Person center crosshair
	_crosshair = Control.new()
	_crosshair.name = "Crosshair"
	_crosshair.set_anchors_preset(Control.PRESET_CENTER)
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crosshair.visible = false
	hud.add_child(_crosshair)

	var dot := ColorRect.new()
	dot.color = Color(1.0, 0.96, 0.85, 0.92)
	dot.size = Vector2(4, 4)
	dot.position = Vector2(-2, -2)
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crosshair.add_child(dot)

	for offset_rect in [
		Rect2(-12, -1, 7, 2),
		Rect2(5, -1, 7, 2),
		Rect2(-1, -12, 2, 7),
		Rect2(-1, 5, 2, 7),
	]:
		var tick := ColorRect.new()
		tick.color = Color(0.83, 0.67, 0.38, 0.85)
		tick.position = offset_rect.position
		tick.size = offset_rect.size
		tick.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_crosshair.add_child(tick)


func _build_pause() -> void:
	var bg := ColorRect.new()
	bg.name = "PauseOverlay"
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.04, 0.06, 0.12, 0.72)
	add_child(bg)
	_overlays[&"pause"] = bg

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.add_child(center)

	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", _make_card_style(0.95))
	card.custom_minimum_size = Vector2(400, 0)
	center.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	card.add_child(vbox)

	var title := Label.new()
	title.text = LocScript.t(&"pause_title")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", GameConfigScript.COLOR_GOLD)
	vbox.add_child(title)

	vbox.add_child(_make_volume_controls())
	vbox.add_child(_make_button(LocScript.t(&"btn_resume"), toggle_pause, true))
	vbox.add_child(_make_button(LocScript.t(&"btn_restart"), on_play_again_pressed))
	vbox.add_child(_make_button(LocScript.t(&"btn_main_menu"), on_main_menu_pressed))


func _build_epilogue() -> void:
	var bg := ColorRect.new()
	bg.name = "EpilogueOverlay"
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.1, 0.11, 0.2, 0.78)
	add_child(bg)
	_overlays[&"epilogue"] = bg

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.add_child(center)

	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", _make_card_style(0.95))
	card.custom_minimum_size = Vector2(640, 0)
	center.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 16)
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	card.add_child(vbox)

	var title := Label.new()
	title.text = LocScript.t(&"epilogue_title")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", GameConfigScript.COLOR_GOLD)
	vbox.add_child(title)

	var body := Label.new()
	body.text = LocScript.t(&"epilogue_body")
	body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_theme_font_size_override("font_size", 19)
	vbox.add_child(body)

	var btn := _make_button(LocScript.t(&"btn_to_result"), on_epilogue_continue_pressed, true)
	btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	vbox.add_child(btn)


func _build_result() -> void:
	var bg := ColorRect.new()
	bg.name = "ResultOverlay"
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.05, 0.08, 0.14, 0.78)
	add_child(bg)
	_overlays[&"result"] = bg

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.add_child(center)

	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", _make_card_style(0.95))
	card.custom_minimum_size = Vector2(540, 0)
	center.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	card.add_child(vbox)

	_result_title = Label.new()
	_result_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_title.add_theme_font_size_override("font_size", 34)
	vbox.add_child(_result_title)

	_result_reason = Label.new()
	_result_reason.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_reason.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_result_reason.add_theme_font_size_override("font_size", 18)
	vbox.add_child(_result_reason)

	_result_stats = Label.new()
	_result_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_stats.add_theme_font_size_override("font_size", 16)
	_result_stats.add_theme_color_override("font_color", GameConfigScript.COLOR_SNOW)
	vbox.add_child(_result_stats)

	var hbox := HBoxContainer.new()
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox.add_theme_constant_override("separation", 14)
	vbox.add_child(hbox)

	hbox.add_child(_make_button(LocScript.t(&"btn_play_again"), on_play_again_pressed, true))
	hbox.add_child(_make_button(LocScript.t(&"btn_main_menu"), on_main_menu_pressed))


func _make_volume_controls() -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)

	var m_lbl := Label.new()
	m_lbl.text = LocScript.t(&"label_music")
	box.add_child(m_lbl)
	var m_slider := HSlider.new()
	m_slider.min_value = 0.0
	m_slider.max_value = 1.0
	m_slider.step = 0.05
	m_slider.value = float(_audio_manager.get("music_volume")) if _audio_manager != null else 0.45
	m_slider.value_changed.connect(func(v: float) -> void:
		if _audio_manager != null:
			_audio_manager.call("set_music_volume", v)
	)
	box.add_child(m_slider)

	var s_lbl := Label.new()
	s_lbl.text = LocScript.t(&"label_sfx")
	box.add_child(s_lbl)
	var s_slider := HSlider.new()
	s_slider.min_value = 0.0
	s_slider.max_value = 1.0
	s_slider.step = 0.05
	s_slider.value = float(_audio_manager.get("sfx_volume")) if _audio_manager != null else 0.75
	s_slider.value_changed.connect(func(v: float) -> void:
		if _audio_manager != null:
			_audio_manager.call("set_sfx_volume", v)
	)
	box.add_child(s_slider)

	return box
