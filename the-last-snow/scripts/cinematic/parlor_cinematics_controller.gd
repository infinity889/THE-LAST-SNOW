class_name ParlorCinematicsController
extends Node

## Real-time Boss Introduction (5.0s) and Final Victory Cinematic (12.0s)
## for NUTCRACKER: THE LAST SNOW.
## Reuses existing parlor lighting, IntroCamera, RatKingController, NutcrackerController,
## and ParlorAudioController SFX. Never references missing music tracks.
## Fully skippable and cleanly cancellable on restart or return to main menu.

signal boss_intro_finished()
signal victory_cinematic_finished()

enum Mode {
	NONE,
	BOSS_INTRO,
	VICTORY,
}

const BOSS_INTRO_DURATION := 5.0
const VICTORY_DURATION := 12.0
const DISPLAY_FONT_FILE := preload("res://fonts/CormorantGaramond.ttf")
const BODY_FONT_FILE := preload("res://fonts/Manrope.ttf")

const COL_GOLD := Color("#E2C070")
const COL_ICE := Color("#A8DCF6")
const COL_IVORY := Color("#F6F0E2")
const COL_CRIMSON := Color("#C23A42")

var mode: Mode = Mode.NONE
var elapsed: float = 0.0

var _parlor: RoomEnvironment = null
var _player: NutcrackerController = null
var _audio: ParlorAudioController = null
var _boss: RatKingController = null
var _enemies_container: Node3D = null

var _boss_start_pos: Vector3 = Vector3(0.0, 0.0, 11.2)
var _boss_end_pos: Vector3 = Vector3(0.0, 0.0, 9.0)
var _boss_defeat_pos: Vector3 = Vector3(0.0, 0.0, 6.0)
var _fired_cues: Dictionary = {}

# Cinematic title card overlay
var _canvas_layer: CanvasLayer = null
var _title_box: VBoxContainer = null
var _ornament_label: Label = null
var _title_main: Label = null
var _title_sub: Label = null
var _skip_label: Label = null


func configure(
	parlor: RoomEnvironment,
	player: NutcrackerController,
	audio: ParlorAudioController,
	enemies_container: Node3D
) -> void:
	_parlor = parlor
	_player = player
	_audio = audio
	_enemies_container = enemies_container
	_build_overlay_ui()
	cancel_all()
	Loc.add_listener(_on_locale_changed)


func _exit_tree() -> void:
	Loc.remove_listener(_on_locale_changed)


func _on_locale_changed(_locale: StringName) -> void:
	apply_localization()


func apply_localization() -> void:
	if mode == Mode.BOSS_INTRO:
		_configure_title_card(
			Loc.t(&"boss_intro_title"),
			Loc.t(&"boss_seven_crowns_upper"),
			COL_GOLD,
			COL_CRIMSON.lightened(0.28),
			Loc.t(&"cinematic_skip_esc")
		)
	elif mode == Mode.VICTORY:
		_configure_title_card(
			Loc.t(&"victory_cinematic_title"),
			Loc.t(&"victory_cinematic_sub"),
			COL_GOLD,
			COL_ICE,
			Loc.t(&"cinematic_skip_esc_space")
		)


func is_playing() -> bool:
	return mode != Mode.NONE


func cancel_all() -> void:
	mode = Mode.NONE
	elapsed = 0.0
	_boss = null
	_fired_cues.clear()
	if _canvas_layer != null:
		_canvas_layer.visible = false
	if _title_box != null:
		_title_box.visible = false
		_title_box.modulate.a = 0.0
	if _skip_label != null:
		_skip_label.visible = false


func start_boss_intro(boss: RatKingController, spawn_pos: Vector3, march_target: Vector3) -> void:
	cancel_all()
	mode = Mode.BOSS_INTRO
	elapsed = 0.0
	_boss = boss
	_boss_start_pos = Vector3(spawn_pos.x, 0.0, spawn_pos.z)
	_boss_end_pos = Vector3(march_target.x, 0.0, march_target.z)

	if _parlor != null:
		_parlor.set_cinematic_mode(true)
	if _player != null:
		_player.set_controls_enabled(false)
		_player.set_first_person_mode(false)
	if _boss != null and is_instance_valid(_boss):
		_boss.global_position = _boss_start_pos
		var march_dir := _boss_end_pos - _boss_start_pos
		if march_dir.length_squared() > 0.001:
			_boss.set_cinematic_facing(march_dir.normalized())
		_boss.play_intro_march(0.95)

	_configure_title_card(
		Loc.t(&"boss_intro_title"),
		Loc.t(&"boss_seven_crowns_upper"),
		COL_GOLD,
		COL_CRIMSON.lightened(0.28),
		Loc.t(&"cinematic_skip_esc")
	)
	if _canvas_layer != null:
		_canvas_layer.visible = true
	if _skip_label != null:
		_skip_label.visible = true
	if _audio != null:
		_audio.play_sfx(&"war_drum", 0.85)


func start_victory_cinematic(boss: RatKingController) -> void:
	cancel_all()
	mode = Mode.VICTORY
	elapsed = 0.0
	_boss = boss
	if _boss != null and is_instance_valid(_boss):
		_boss_defeat_pos = Vector3(_boss.global_position.x, 0.0, _boss.global_position.z)
	else:
		_boss_defeat_pos = Vector3(0.0, 0.0, 6.2)

	if _parlor != null:
		_parlor.set_cinematic_mode(true)
	if _player != null:
		_player.set_controls_enabled(false)
		_player.set_first_person_mode(false)
		_player.place_at(Vector3(0.0, 0.0, 3.4), Vector3(0.0, 0.0, 1.0))

	_configure_title_card(
		Loc.t(&"victory_cinematic_title"),
		Loc.t(&"victory_cinematic_sub"),
		COL_GOLD,
		COL_ICE,
		Loc.t(&"cinematic_skip_esc_space")
	)
	if _canvas_layer != null:
		_canvas_layer.visible = true
	if _skip_label != null:
		_skip_label.visible = true
	if _audio != null:
		_audio.play_sfx(&"victory")


func finish_boss_intro() -> void:
	if mode != Mode.BOSS_INTRO:
		return
	var b := _boss
	cancel_all()
	if b != null and is_instance_valid(b):
		b.global_position = _boss_end_pos
		var to_castle := Vector3(-_boss_end_pos.x, 0.0, -_boss_end_pos.z)
		if to_castle.length_squared() > 0.001:
			b.set_cinematic_facing(to_castle.normalized())
	boss_intro_finished.emit()


func finish_victory_cinematic() -> void:
	if mode != Mode.VICTORY:
		return
	cancel_all()
	if _parlor != null:
		_parlor.set_tree_lights_intensity(1.15)
		_parlor.set_castle_lights_intensity(1.15)
	victory_cinematic_finished.emit()


func _unhandled_input(event: InputEvent) -> void:
	if mode == Mode.NONE:
		return
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo:
			if ke.keycode == KEY_ESCAPE or ke.physical_keycode == KEY_ESCAPE:
				if mode == Mode.BOSS_INTRO:
					finish_boss_intro()
				elif mode == Mode.VICTORY:
					finish_victory_cinematic()
				get_viewport().set_input_as_handled()
			elif mode == Mode.VICTORY and (ke.keycode == KEY_SPACE or ke.physical_keycode == KEY_SPACE):
				finish_victory_cinematic()
				get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if mode == Mode.NONE or delta <= 0.0:
		return
	if is_inside_tree() and get_tree().paused:
		return
	step_cinematic(delta)


func step_cinematic(delta: float) -> void:
	if mode == Mode.NONE or delta <= 0.0:
		return
	elapsed += delta
	if mode == Mode.BOSS_INTRO:
		_step_boss_intro()
	elif mode == Mode.VICTORY:
		_step_victory()


func _step_boss_intro() -> void:
	var t := clampf(elapsed / BOSS_INTRO_DURATION, 0.0, 1.0)

	# 0.0 - 2.0s: Mouse King marches out of south corridor into full view
	if _boss != null and is_instance_valid(_boss):
		var march_t := smoothstep(0.0, 1.0, clampf(elapsed / 2.0, 0.0, 1.0))
		_boss.global_position = _boss_start_pos.lerp(_boss_end_pos, march_t)
		if elapsed >= 2.0 and _fire_once(&"boss_intro_roar"):
			_boss.play_intro_roar()
			if _audio != null:
				_audio.play_sfx(&"boss_roar", 0.96)
		if elapsed >= 1.0 and _fire_once(&"boss_intro_drum2") and _audio != null:
			_audio.play_sfx(&"war_drum", 0.92)

	# Camera tracks the Mouse King from low dramatic angle, rising to reveal all 7 crowns
	var boss_pos := _boss.global_position if (_boss != null and is_instance_valid(_boss)) else _boss_end_pos
	var angle := lerpf(-0.32, 0.28, smoothstep(0.0, 1.0, t))
	var cam_dist := lerpf(5.8, 4.4, smoothstep(0.0, 1.0, t))
	var cam_h := lerpf(1.65, 2.75, smoothstep(0.0, 1.0, t))
	var cam_pos := boss_pos + Vector3(sin(angle) * cam_dist, cam_h, -cos(angle) * cam_dist)
	var look_pos := boss_pos + Vector3(0.0, lerpf(1.35, 2.05, t), 0.0)
	_set_cam(cam_pos, look_pos)

	# Title card fade-in (1.4s -> 4.3s)
	if _title_box != null:
		var a := 0.0
		if elapsed >= 1.2 and elapsed < 2.0:
			a = clampf((elapsed - 1.2) / 0.8, 0.0, 1.0)
		elif elapsed >= 2.0 and elapsed < 4.1:
			a = 1.0
		elif elapsed >= 4.1:
			a = clampf(1.0 - (elapsed - 4.1) / 0.8, 0.0, 1.0)
		_title_box.visible = a > 0.01
		_title_box.modulate.a = a

	if elapsed >= BOSS_INTRO_DURATION:
		finish_boss_intro()


func _step_victory() -> void:
	# 0.0 - 3.5s: Frame collapsing Mouse King & extinguishing crown sparks
	if elapsed < 3.5:
		var u := smoothstep(0.0, 1.0, clampf(elapsed / 3.5, 0.0, 1.0))
		var bpos := _boss.global_position if (_boss != null and is_instance_valid(_boss)) else _boss_defeat_pos
		var cam_pos := bpos + Vector3(lerpf(-4.2, -2.8, u), lerpf(2.3, 3.0, u), lerpf(-4.4, -3.6, u))
		_set_cam(cam_pos, bpos + Vector3(0.0, 0.9, 0.0))
		if _title_box != null:
			_title_box.visible = false
	# 3.5 - 6.5s: Remaining mice retreat & Christmas lights glow warmly
	elif elapsed < 6.5:
		if _fire_once(&"victory_retreat"):
			_trigger_remaining_mice_retreat()
			if _audio != null:
				_audio.play_sfx(&"magic_burst", 1.05)
		var u := smoothstep(0.0, 1.0, clampf((elapsed - 3.5) / 3.0, 0.0, 1.0))
		if _parlor != null:
			_parlor.set_tree_lights_intensity(lerpf(1.0, 1.32, u))
			_parlor.set_castle_lights_intensity(lerpf(1.0, 1.35, u))
		var cam_pos := Vector3(-6.2, 4.4, 7.2).lerp(Vector3(-3.8, 3.1, 6.8), u)
		var look_pos := Vector3(0.0, 1.3, 1.2).lerp(Vector3(0.0, 1.35, 0.2), u)
		_set_cam(cam_pos, look_pos)
	# 6.5 - 12.0s: Sweep across surviving Castle + celebrating Nutcracker + victory title
	else:
		if _fire_once(&"victory_celebrate") and _player != null:
			_player.place_at(Vector3(0.0, 0.0, 3.2), Vector3(0.0, 0.0, 1.0))
		var u := smoothstep(0.0, 1.0, clampf((elapsed - 6.5) / 5.5, 0.0, 1.0))
		# Joyful celebratory hop/sway for Nutcracker (safe fallback animation using VisualRoot)
		if _player != null and is_instance_valid(_player):
			var vr := _player.get_node_or_null("VisualRoot") as Node3D
			if vr != null:
				vr.position.y = absf(sin((elapsed - 6.5) * 4.5)) * 0.14
				vr.rotation.y = sin((elapsed - 6.5) * 2.2) * 0.25
		var cam_pos := Vector3(-3.6, 2.6, 6.8).lerp(Vector3(3.4, 2.8, 7.2), u)
		var look_pos := Vector3(0.0, 1.35, 0.8)
		_set_cam(cam_pos, look_pos)

		if _title_box != null:
			var a := clampf((elapsed - 7.4) / 1.1, 0.0, 1.0)
			_title_box.visible = a > 0.01
			_title_box.modulate.a = a

	if elapsed >= VICTORY_DURATION:
		# Reset Nutcracker celebratory visual offset
		if _player != null and is_instance_valid(_player):
			var vr := _player.get_node_or_null("VisualRoot") as Node3D
			if vr != null:
				vr.position.y = 0.0
		finish_victory_cinematic()


func _trigger_remaining_mice_retreat() -> void:
	if _enemies_container == null:
		return
	for child in _enemies_container.get_children():
		if not is_instance_valid(child) or child == _boss:
			continue
		if child.has_method("enter_victory_retreat"):
			child.call("enter_victory_retreat")
		elif child.is_in_group(&"mouse_enemies"):
			child.remove_from_group(&"mouse_enemies")
			child.queue_free()


func _set_cam(pos: Vector3, look_target: Vector3) -> void:
	if _parlor == null or _parlor.intro_camera == null:
		return
	_parlor.intro_camera.current = true
	if _parlor.gameplay_camera != null:
		_parlor.gameplay_camera.current = false
	_parlor.intro_camera.global_position = pos
	if pos.distance_to(look_target) > 0.05:
		_parlor.intro_camera.look_at(look_target, Vector3.UP)


func _fire_once(cue_id: StringName) -> bool:
	if _fired_cues.has(cue_id):
		return false
	_fired_cues[cue_id] = true
	return true


func _configure_title_card(main_text: String, sub_text: String, main_col: Color, sub_col: Color, skip_text: String) -> void:
	if _title_main != null:
		_title_main.text = main_text
		_title_main.add_theme_color_override("font_color", main_col)
	if _title_sub != null:
		_title_sub.text = sub_text
		_title_sub.add_theme_color_override("font_color", sub_col)
	if _skip_label != null:
		_skip_label.text = skip_text


func _build_overlay_ui() -> void:
	if _canvas_layer != null:
		return
	_canvas_layer = CanvasLayer.new()
	_canvas_layer.name = "ParlorCinematicsOverlay"
	_canvas_layer.layer = 18
	_canvas_layer.visible = false
	add_child(_canvas_layer)

	var serif := Loc.make_font_variation(DISPLAY_FONT_FILE, 680, true)
	var sans := Loc.make_font_variation(BODY_FONT_FILE, 560, false)

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas_layer.add_child(root)

	var bottom_margin := MarginContainer.new()
	bottom_margin.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom_margin.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bottom_margin.offset_top = -185.0
	bottom_margin.offset_bottom = -42.0
	bottom_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bottom_margin)

	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_margin.add_child(center)

	_title_box = VBoxContainer.new()
	_title_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_title_box.add_theme_constant_override("separation", 6)
	_title_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title_box.visible = false
	center.add_child(_title_box)

	_ornament_label = Label.new()
	_ornament_label.text = "—  ❄  —"
	_ornament_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_ornament_label.add_theme_font_override("font", serif)
	_ornament_label.add_theme_font_size_override("font_size", 16)
	_ornament_label.add_theme_color_override("font_color", COL_GOLD)
	_title_box.add_child(_ornament_label)

	_title_main = Label.new()
	_title_main.text = Loc.t(&"boss_name_upper")
	_title_main.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_main.add_theme_font_override("font", serif)
	_title_main.add_theme_font_size_override("font_size", 42)
	_title_main.add_theme_color_override("font_color", COL_GOLD)
	_title_main.add_theme_color_override("font_shadow_color", Color(0.02, 0.03, 0.06, 0.88))
	_title_main.add_theme_constant_override("shadow_offset_y", 3)
	_title_box.add_child(_title_main)

	_title_sub = Label.new()
	_title_sub.text = Loc.t(&"boss_seven_crowns_upper")
	_title_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_sub.add_theme_font_override("font", serif)
	_title_sub.add_theme_font_size_override("font_size", 22)
	_title_sub.add_theme_color_override("font_color", COL_ICE)
	_title_sub.add_theme_color_override("font_shadow_color", Color(0.02, 0.03, 0.06, 0.85))
	_title_sub.add_theme_constant_override("shadow_offset_y", 2)
	_title_box.add_child(_title_sub)

	_skip_label = Label.new()
	_skip_label.text = Loc.t(&"cinematic_skip_esc")
	_skip_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_skip_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_skip_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_skip_label.offset_left = -320.0
	_skip_label.offset_top = -34.0
	_skip_label.offset_right = -18.0
	_skip_label.offset_bottom = -12.0
	_skip_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_skip_label.add_theme_font_override("font", sans)
	_skip_label.add_theme_font_size_override("font_size", 13)
	_skip_label.add_theme_color_override("font_color", Color(COL_IVORY.r, COL_IVORY.g, COL_IVORY.b, 0.72))
	_skip_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_skip_label)
