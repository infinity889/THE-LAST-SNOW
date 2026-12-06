class_name IntroCutsceneController
extends Node

## Real-time 8-scene introductory cinematic controller for NUTCRACKER: THE LAST SNOW.
## Runs inside the actual Victorian living room using IntroCamera, Catapult_Stone,
## RoomEnvironment controls, real SnowGridSystem expansion, Nutcracker awakening,
## and Mouse Soldier reveal. Supports instant, idempotent skipping via ESC / finish_intro().

const MouseSoldierScene := preload("res://scenes/enemies/mouse_soldier.tscn")
const SnowGlobeControllerScript := preload("res://scripts/environment/snow_globe_controller.gd")
const CastleWallManagerScript := preload("res://scripts/snow/castle_wall_manager.gd")
const DISPLAY_FONT_FILE := preload("res://fonts/CormorantGaramond.ttf")
const BODY_FONT_FILE := preload("res://fonts/Manrope.ttf")

signal intro_started()
signal intro_scene_changed(scene_index: int)
signal intro_finished(was_skipped: bool)

const TOTAL_DURATION := 38.5

# Scene cue timestamps (38.5s total)
const T_SCENE2_CLOCK := 5.0
const T_MIDNIGHT_STRIKE := 6.8
const T_SCENE3_WINDOW := 9.0
const T_STONE_LAUNCH := 10.6
const T_WINDOW_IMPACT := 11.15
const T_SCENE4_GLOBE := 13.0
const T_GLOBE_IMPACT := 14.1
const T_SCENE5_SNOW := 17.0
const T_SCENE6_AWAKEN := 23.0
const T_SCENE7_MOUSE := 29.0
const T_SCENE8_TRANSITION := 34.0
const T_FINISH := 38.5

var is_playing: bool = false
var current_time: float = 0.0
var current_scene_index: int = 0
var has_finished: bool = false

var _parlor: RoomEnvironment = null
var _snow_grid: SnowGridSystem = null
var _player: NutcrackerController = null
var _window_snow: WindowSnowSource = null
var _fireplace_heat: FireplaceHeatController = null
var _audio: ParlorAudioController = null
var _snow_globe: SnowGlobeControllerScript = null
var _castle_walls: CastleWallManagerScript = null
var _effects_root: Node3D = null

# Cinematic overlay UI
var _canvas_layer: CanvasLayer = null
var _fade_rect: ColorRect = null
var _date_title_box: VBoxContainer = null
var _date_main_label: Label = null
var _date_sub_label: Label = null
var _game_title_box: VBoxContainer = null
var _game_title_top: Label = null
var _game_title_bottom: Label = null
var _skip_label: Label = null

# Temporary 3D cinematic FX nodes (cleaned up reliably in finish_intro)
var _magic_ring: MeshInstance3D = null
var _magic_ring_mat: StandardMaterial3D = null
var _castle_magic_ring: MeshInstance3D = null
var _castle_magic_ring_mat: StandardMaterial3D = null
var _glass_burst: CPUParticles3D = null
var _magic_burst: CPUParticles3D = null
var _cinematic_mouse: Node3D = null
var _glowing_eyes: Node3D = null
var has_scout_mouse_handoff: bool = false
var scout_mouse_handoff_pos: Vector3 = Vector3(-12.5, 0.0, -10.65)
var _scout_mouse_revealed: bool = false

# Cached markers
var _stone_start: Vector3 = Vector3(21.0, 5.4, -7.2)
var _stone_window: Vector3 = Vector3(16.42, 4.35, -5.2)
var _stone_globe: Vector3 = Vector3(-8.2, 1.65, 9.6)
var _globe_origin: Vector3 = Vector3(-8.2, 1.45, 9.6)
var _nutcracker_intro_pos: Vector3 = Vector3(-1.6, 0.0, 2.6)
var _nutcracker_cam_target: Vector3 = Vector3(-1.6, 0.95, 2.6)
var _player_spawn_pos: Vector3 = Vector3(0.0, 0.0, 3.2)
var _mouse_spawn_a: Vector3 = Vector3(-14.2, 0.0, -12.55)

# One-shot event flags so cues fire exactly once
var _fired_cues: Dictionary = {}
var _tick_accum: float = 0.0
var _shake_intensity: float = 0.0
var _base_cam_pos: Vector3 = Vector3.ZERO
var _rng := RandomNumberGenerator.new()


func configure(
	parlor: RoomEnvironment,
	snow_grid: SnowGridSystem,
	player: NutcrackerController,
	window_snow: WindowSnowSource,
	fireplace_heat: FireplaceHeatController,
	audio: ParlorAudioController,
	snow_globe: SnowGlobeControllerScript = null,
	castle_walls: CastleWallManagerScript = null
) -> void:
	_parlor = parlor
	_snow_grid = snow_grid
	_player = player
	_window_snow = window_snow
	_fireplace_heat = fireplace_heat
	_audio = audio
	_snow_globe = snow_globe
	_castle_walls = castle_walls
	_effects_root = parlor.get_node_or_null("Effects") as Node3D if parlor != null else null
	_rng.seed = 24122026

	if _parlor != null:
		_stone_start = _get_marker_or("Stone_Start", _stone_start)
		_stone_window = _get_marker_or("Stone_Window_Impact", _stone_window)
		_stone_globe = _get_marker_or("Stone_Globe_Impact", _stone_globe)
		_globe_origin = _get_marker_or("SnowGlobe_Magic_Origin", _globe_origin)
		_nutcracker_intro_pos = _get_marker_or("Nutcracker_Intro_Position", _nutcracker_intro_pos)
		_nutcracker_cam_target = _get_marker_or("Nutcracker_Camera_Target", _nutcracker_cam_target)
		_player_spawn_pos = _get_marker_or("Player_Spawn", _player_spawn_pos)
		_mouse_spawn_a = _get_marker_or("Mouse_Spawn_A", _mouse_spawn_a)

	_build_overlay_ui()
	_build_cinematic_vfx()
	Loc.add_listener(_on_locale_changed)


func _exit_tree() -> void:
	Loc.remove_listener(_on_locale_changed)


func _on_locale_changed(_locale: StringName) -> void:
	apply_localization()


func apply_localization() -> void:
	if _date_main_label != null:
		_date_main_label.text = Loc.t(&"intro_date_main")
	if _date_sub_label != null:
		_date_sub_label.text = Loc.t(&"intro_date_sub")
	if _game_title_top != null:
		_game_title_top.text = Loc.t(&"intro_title_top")
	if _game_title_bottom != null:
		_game_title_bottom.text = Loc.t(&"intro_title_bottom")
	if _skip_label != null:
		_skip_label.text = Loc.t(&"cinematic_skip_esc")


func start_intro() -> void:
	_cleanup_cinematic_entities()
	has_finished = false
	is_playing = true
	current_time = 0.0
	current_scene_index = 1
	has_scout_mouse_handoff = false
	_scout_mouse_revealed = false
	_fired_cues.clear()
	_tick_accum = 0.0
	_shake_intensity = 0.0

	# Enforce clean pre-cinematic state across all systems
	if _parlor != null:
		_parlor.reset_to_intro_state()
	if _snow_grid != null:
		_snow_grid.reset_snow()
	if _window_snow != null:
		_window_snow.reset_state()
	if _fireplace_heat != null:
		_fireplace_heat.reset_state()
	if _snow_globe != null:
		_snow_globe.reset_state()
	if _castle_walls != null:
		_castle_walls.reset_to_pre_cinematic()
	if _player != null:
		_player.set_first_person_mode(false)
		_player.set_controls_enabled(false)
		_player.reset_for_gameplay(_nutcracker_intro_pos, Vector3(-0.35, 0.0, 0.94))
		_player.set_frozen_toy_pose(true)

	if _magic_ring != null:
		_magic_ring.visible = false
	if _castle_magic_ring != null:
		_castle_magic_ring.visible = false
	if _canvas_layer != null:
		apply_localization()
		_canvas_layer.visible = true
	if _fade_rect != null:
		_fade_rect.color = Color(0.0, 0.0, 0.0, 1.0)
	if _date_title_box != null:
		_date_title_box.visible = true
		_date_title_box.modulate.a = 0.0
	if _game_title_box != null:
		_game_title_box.visible = false
		_game_title_box.modulate.a = 0.0
	if _skip_label != null:
		_skip_label.visible = true

	if _audio != null:
		_audio.start_cutscene_music()
		_audio.start_winter_wind(0.55)

	intro_started.emit()
	intro_scene_changed.emit(1)


func _unhandled_input(event: InputEvent) -> void:
	if not is_playing or has_finished:
		return
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo and ke.keycode == KEY_ESCAPE:
			finish_intro(true)
			get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not is_playing or has_finished:
		return

	current_time += delta
	_step_clock_pendulum(current_time)

	# Determine active scene index for telemetry/signals
	var next_scene := _compute_scene_index(current_time)
	if next_scene != current_scene_index:
		current_scene_index = next_scene
		intro_scene_changed.emit(current_scene_index)

	# Execute timeline scenes
	if current_time < T_SCENE2_CLOCK:
		_step_scene1_christmas_eve(delta)
	elif current_time < T_SCENE3_WINDOW:
		_step_scene2_midnight(delta)
	elif current_time < T_SCENE4_GLOBE:
		_step_scene3_window_breaks(delta)
	elif current_time < T_SCENE5_SNOW:
		_step_scene4_snow_globe(delta)
	elif current_time < T_SCENE6_AWAKEN:
		_step_scene5_magic_snow(delta)
	elif current_time < T_SCENE7_MOUSE:
		_step_scene6_awakening(delta)
	elif current_time < T_SCENE8_TRANSITION:
		_step_scene7_mouse_army(delta)
	elif current_time < T_FINISH:
		_step_scene8_gameplay_transition(delta)
	else:
		finish_intro(false)
		return

	# Apply subtle camera shake decay on top of IntroCamera
	if _shake_intensity > 0.001 and _parlor != null and _parlor.intro_camera != null:
		_shake_intensity = maxf(0.0, _shake_intensity - delta * 0.55)
		var offset := Vector3(
			_rng.randf_range(-1.0, 1.0),
			_rng.randf_range(-1.0, 1.0),
			_rng.randf_range(-1.0, 1.0)
		) * _shake_intensity
		_parlor.intro_camera.global_position = _base_cam_pos + offset


## Idempotent method establishing EVERY required post-intro world & gameplay state.
## Safe to call when the intro ends naturally, when skipping at any second, or more than once.
func finish_intro(was_skipped: bool = false) -> void:
	if has_finished:
		return
	var was_playing := is_playing
	has_finished = true
	is_playing = false
	_shake_intensity = 0.0

	# Always hand off the private scout mouse when finishing or skipping an active intro cutscene
	# (uses his exact Scene 7/8 position if revealed, or his Hole_A reveal spot if skipped early).
	if _scout_mouse_revealed or was_playing:
		has_scout_mouse_handoff = true
		if _cinematic_mouse != null and is_instance_valid(_cinematic_mouse):
			scout_mouse_handoff_pos = Vector3(_cinematic_mouse.global_position.x, 0.0, _cinematic_mouse.global_position.z)
		else:
			scout_mouse_handoff_pos = Vector3(-12.85, 0.0, -11.35)
	else:
		has_scout_mouse_handoff = false

	_cleanup_cinematic_entities()

	if _magic_ring != null:
		_magic_ring.visible = false
	if _castle_magic_ring != null:
		_castle_magic_ring.visible = false
	if _canvas_layer != null:
		_canvas_layer.visible = false
	if _date_title_box != null:
		_date_title_box.visible = false
	if _game_title_box != null:
		_game_title_box.visible = false
	if _skip_label != null:
		_skip_label.visible = false

	# 1. Final parlor environment state (broken window, broken globe, lights ON, walls hidden, ortho camera)
	if _parlor != null:
		_parlor.set_window_broken()
		_parlor.set_snow_globe_broken()
		_parlor.set_tree_lights_intensity(1.0)
		_parlor.set_castle_lights_intensity(1.0)
		if _parlor.has_method("restore_gameplay_lighting"):
			_parlor.call("restore_gameplay_lighting")
		else:
			_parlor.set_globe_magic_light(0.72, 6.2)
		_parlor.set_fireplace_heat_level(0.0)
		_parlor.set_heat_ring_visible(true)
		_parlor.set_gameplay_mode(true)
		if _parlor.clock_hour_hand != null:
			_parlor.clock_hour_hand.rotation = Vector3.ZERO
		if _parlor.clock_minute_hand != null:
			_parlor.clock_minute_hand.rotation = Vector3.ZERO
		if _parlor.catapult_stone != null:
			_parlor.catapult_stone.visible = true
			_parlor.catapult_stone.global_position = Vector3(_globe_origin.x + 1.15, 0.26, _globe_origin.z - 0.95)

	# 2. Idempotent initial gameplay snow (~85-90% playable floor, never duplicates)
	if _snow_grid != null:
		_snow_grid.generate_initial_snow()

	# 2b. Idempotent four magical castle snow wall segments (100 HP, collision active, no duplicates)
	if _castle_walls != null:
		_castle_walls.finalize_initial_walls(false)

	# 3. Active window snow replenishment, fireplace melting, and renewable 30s snow globe timer
	if _window_snow != null:
		_window_snow.set_window_snow_enabled(true, true)
	if _fireplace_heat != null:
		_fireplace_heat.set_melting_active(true)
	if _snow_globe != null:
		_snow_globe.activate_recharge(false)

	# 4. Nutcracker ready at gameplay spawn facing the Toy Castle in clean idle pose without sword
	if _player != null:
		_player.finish_awakening_sequence()
		_player.reset_for_gameplay(_player_spawn_pos, Vector3(0.0, 0.0, -1.0))

	# 5. Clean audio handoff (prevent overlapping intro sound effects)
	if _audio != null:
		_audio.stop_cutscene_music()
		if was_skipped:
			_audio.stop_cinematic_sfx()
		_audio.start_music(false)
		_audio.start_winter_wind(0.32)

	intro_finished.emit(was_skipped)


# ==============================================================================
# 8-SCENE CINEMATIC CHOREOGRAPHY
# ==============================================================================

func _step_scene1_christmas_eve(delta: float) -> void:
	# 00:00 - 00:05: Black screen -> "24 декабря / Канун Рождества" -> fade into dark parlor
	_tick_accum += delta
	if _tick_accum >= 1.0:
		_tick_accum -= 1.0
		if _audio != null:
			_audio.play_sfx(&"clock_tick", 1.0)

	if _date_title_box != null:
		var a := 0.0
		if current_time < 1.6:
			a = clampf((current_time - 0.35) / 1.15, 0.0, 1.0)
		elif current_time < 3.2:
			a = 1.0
		else:
			a = clampf(1.0 - (current_time - 3.2) / 1.1, 0.0, 1.0)
		_date_title_box.visible = a > 0.01
		_date_title_box.modulate.a = a

	if _fade_rect != null:
		var fade_a := 1.0 - clampf((current_time - 2.6) / 2.2, 0.0, 1.0)
		_fade_rect.color = Color(0.0, 0.0, 0.0, fade_a)

	# Gentle drift from Camera_Intro_Room
	if _parlor != null and _parlor.intro_camera != null:
		var t := clampf(current_time / T_SCENE2_CLOCK, 0.0, 1.0)
		var pos := Vector3(-12.2, 4.4, 7.8).lerp(Vector3(-10.2, 4.1, 6.2), smoothstep(0.0, 1.0, t))
		_set_intro_cam(pos, Vector3(0.0, 2.2, -2.0))


func _step_scene2_midnight(delta: float) -> void:
	# 00:05 - 00:09: Close-up on Grandfather Clock, minute hand reaches 12, midnight bells
	if _date_title_box != null:
		_date_title_box.visible = false
	if _fade_rect != null:
		_fade_rect.color.a = 0.0

	var local_t := clampf((current_time - T_SCENE2_CLOCK) / (T_SCENE3_WINDOW - T_SCENE2_CLOCK), 0.0, 1.0)
	var cam_pos := Vector3(-4.2, 4.75, -7.2).lerp(Vector3(-4.2, 4.92, -9.0), smoothstep(0.0, 1.0, local_t))
	_set_intro_cam(cam_pos, Vector3(-4.2, 4.9, -12.2))

	# Rotate minute & hour hands smoothly to midnight (12:00) at T_MIDNIGHT_STRIKE
	var hand_t := clampf((current_time - T_SCENE2_CLOCK) / (T_MIDNIGHT_STRIKE - T_SCENE2_CLOCK), 0.0, 1.0)
	if _parlor != null:
		if _parlor.clock_minute_hand != null:
			_parlor.clock_minute_hand.rotation = Vector3(0.0, 0.0, lerpf(deg_to_rad(14.0), 0.0, smoothstep(0.0, 1.0, hand_t)))
		if _parlor.clock_hour_hand != null:
			_parlor.clock_hour_hand.rotation = Vector3(0.0, 0.0, lerpf(deg_to_rad(1.2), 0.0, smoothstep(0.0, 1.0, hand_t)))

	if current_time < T_MIDNIGHT_STRIKE:
		_tick_accum += delta
		if _tick_accum >= 0.85:
			_tick_accum -= 0.85
			if _audio != null:
				_audio.play_sfx(&"clock_tick", 1.05)

	if current_time >= T_MIDNIGHT_STRIKE and _fire_once(&"bell_1"):
		if _audio != null:
			_audio.play_sfx(&"clock_bell", 1.0)
	if current_time >= T_MIDNIGHT_STRIKE + 1.05 and _fire_once(&"bell_2"):
		if _audio != null:
			_audio.play_sfx(&"clock_bell", 0.99)
	if current_time >= 8.25 and _fire_once(&"suspicious_mouse"):
		if _audio != null:
			_audio.play_sfx(&"mouse_squeak", 0.88)


func _step_scene3_window_breaks(_delta: float) -> void:
	# 00:09 - 00:13: Camera faces intact window -> short silence -> stone smashes through!
	var local_t := clampf((current_time - T_SCENE3_WINDOW) / (T_SCENE4_GLOBE - T_SCENE3_WINDOW), 0.0, 1.0)
	var cam_pos := Vector3(7.4, 3.8, -2.4).lerp(Vector3(6.6, 3.6, -1.2), local_t)
	var look_target := Vector3(16.4, 4.2, -5.2)

	if current_time >= T_STONE_LAUNCH and _parlor != null and _parlor.catapult_stone != null:
		_parlor.catapult_stone.visible = true
		if _fire_once(&"stone_whoosh") and _audio != null:
			_audio.play_sfx(&"stone_whoosh")

		if current_time < T_WINDOW_IMPACT:
			var u := clampf((current_time - T_STONE_LAUNCH) / (T_WINDOW_IMPACT - T_STONE_LAUNCH), 0.0, 1.0)
			_parlor.catapult_stone.global_position = _stone_start.lerp(_stone_window, u)
			_parlor.catapult_stone.rotate(Vector3(1.0, 0.4, 0.6).normalized(), 0.25)
		else:
			if _fire_once(&"window_shatter"):
				_parlor.set_window_broken()
				_shake_intensity = 0.22
				if _glass_burst != null:
					_glass_burst.global_position = _stone_window + Vector3(-0.35, 0.0, 0.0)
					_glass_burst.restart()
					_glass_burst.emitting = true
				if _window_snow != null:
					_window_snow.set_window_snow_enabled(true, false)
				if _audio != null:
					_audio.play_sfx(&"glass_break")
					_audio.start_winter_wind(0.85)

			# Continuous unbroken flight from Stone_Window_Impact -> Stone_Globe_Impact
			var fly_u := clampf((current_time - T_WINDOW_IMPACT) / (T_GLOBE_IMPACT - T_WINDOW_IMPACT), 0.0, 1.0)
			var stone_pos := _compute_interior_stone_pos(fly_u)
			_parlor.catapult_stone.global_position = stone_pos
			_parlor.catapult_stone.rotate(Vector3(0.7, 0.3, 1.0).normalized(), 0.22)
			look_target = look_target.lerp(stone_pos, clampf(fly_u * 1.4, 0.0, 0.85))
			_parlor.set_curtain_gust(1.25 * (1.0 - fly_u * 0.4), current_time * 9.0)

	_set_intro_cam(cam_pos, look_target)


func _step_scene4_snow_globe(_delta: float) -> void:
	# 00:13 - 00:17: Follow same stone into Drosselmeyer's magical snow globe -> shatter & blue pulse!
	var look_target := _stone_globe
	if _parlor != null and _parlor.catapult_stone != null:
		_parlor.catapult_stone.visible = true
		if current_time < T_GLOBE_IMPACT:
			var fly_u := clampf((current_time - T_WINDOW_IMPACT) / (T_GLOBE_IMPACT - T_WINDOW_IMPACT), 0.0, 1.0)
			var stone_pos := _compute_interior_stone_pos(fly_u)
			_parlor.catapult_stone.global_position = stone_pos
			_parlor.catapult_stone.rotate(Vector3(0.7, 0.3, 1.0).normalized(), 0.22)
			look_target = _stone_globe.lerp(stone_pos, 0.35)
		else:
			if _fire_once(&"globe_shatter"):
				_parlor.set_snow_globe_broken()
				_shake_intensity = 0.26
				if _magic_burst != null:
					_magic_burst.global_position = _globe_origin
					_magic_burst.restart()
					_magic_burst.emitting = true
				if _audio != null:
					_audio.play_sfx(&"globe_crack")
					_audio.play_sfx(&"magic_burst")

			var settle_u := clampf((current_time - T_GLOBE_IMPACT) / 1.1, 0.0, 1.0)
			var rest_pos := Vector3(_globe_origin.x + 1.15, 0.26, _globe_origin.z - 0.95)
			var arc_y := sin(settle_u * PI) * 0.45
			_parlor.catapult_stone.global_position = _stone_globe.lerp(rest_pos, settle_u) + Vector3(0.0, arc_y, 0.0)

			# Temporary magical flash right after shatter, settling gracefully
			var pulse_t := clampf((current_time - T_GLOBE_IMPACT) / (T_SCENE5_SNOW - T_GLOBE_IMPACT), 0.0, 1.0)
			var pulse_energy := lerpf(5.6, 2.1, pulse_t) + sin(pulse_t * PI * 3.0) * 0.45
			_parlor.set_globe_magic_light(pulse_energy, lerpf(15.0, 10.0, pulse_t))
			_update_magic_ring(lerpf(0.6, 5.2, smoothstep(0.0, 1.0, pulse_t)), 0.78 * (1.0 - pulse_t * 0.3))

	var cam_t := clampf((current_time - T_SCENE4_GLOBE) / (T_SCENE5_SNOW - T_SCENE4_GLOBE), 0.0, 1.0)
	var cam_pos := Vector3(-2.6, 2.75, 5.4).lerp(Vector3(-3.8, 3.4, 4.6), cam_t)
	_set_intro_cam(cam_pos, look_target)


func _step_scene5_magic_snow(_delta: float) -> void:
	# 00:17 - 00:23: Magical wave expands REAL gameplay snow (~85-90% playable floor)
	# from SnowGlobe_Magic_Origin, sends protective magic to the mechanical castle so
	# four defensive snow walls rise from the floor, and illuminates tree & castle lights.
	var t := clampf((current_time - T_SCENE5_SNOW) / (T_SCENE6_AWAKEN - T_SCENE5_SNOW), 0.0, 1.0)
	var wave_r := lerpf(4.8, 38.5, smoothstep(0.0, 1.0, t))

	if _fire_once(&"snow_wave_sfx") and _audio != null:
		_audio.play_sfx(&"snow_wave", 1.0, 0.5)

	if _snow_grid != null:
		_snow_grid.expand_magical_snow_wave(_globe_origin, wave_r, 3.4)

	_update_magic_ring(wave_r, clampf(0.75 * (1.0 - t * 0.85), 0.0, 0.85))

	# Defensive snow wall formation synchronized with magical energy reaching the castle
	# (~18.1s -> 20.4s, duration ~2.3s inside the existing Scene 5 window).
	var wall_t := clampf((t - 0.18) / 0.38, 0.0, 1.0)
	if wall_t > 0.0:
		if _fire_once(&"castle_walls_form_start") and _audio != null:
			_audio.play_sfx(&"wall_form", 1.0, 0.5)
		if _castle_walls != null:
			_castle_walls.set_formation_progress(wall_t)
		_update_castle_magic_ring(
			lerpf(2.2, 6.0, smoothstep(0.0, 1.0, wall_t)),
			sin(wall_t * PI) * 0.72
		)
	elif _castle_magic_ring != null:
		_castle_magic_ring.visible = false

	if _parlor != null:
		# Illuminate Christmas tree as wave passes (~radius 6 -> 14)
		var tree_t := clampf((wave_r - 6.0) / 8.0, 0.0, 1.0)
		_parlor.set_tree_lights_intensity(tree_t)
		# Illuminate Toy Castle windows as wave passes (~radius 10.5 -> 19)
		var castle_t := clampf((wave_r - 10.5) / 8.5, 0.0, 1.0)
		_parlor.set_castle_lights_intensity(castle_t)
		# Settle snow globe glow & smoothly transition ambient fill into final gameplay lighting
		var target_globe_e: float = _parlor.get_base_globe_light_energy() if _parlor.has_method("get_base_globe_light_energy") else 0.88
		var target_globe_r: float = _parlor.get_base_globe_light_range() if _parlor.has_method("get_base_globe_light_range") else 6.2
		_parlor.set_globe_magic_light(lerpf(2.1, target_globe_e, t), lerpf(10.0, target_globe_r, t))
		if _parlor.has_method("set_festive_atmosphere_blend"):
			_parlor.call("set_festive_atmosphere_blend", smoothstep(0.0, 1.0, t))
		# Warm up fireplace embers to normal level
		if t > 0.55 and _fire_once(&"fireplace_warm"):
			_parlor.set_fireplace_heat_level(0.0)

	# High sweeping overview inside the parlor watching the magical snow carpet the floor
	# and the four defensive snow walls rise around the mechanical castle
	var cam_pos := Vector3(-11.8, 5.4, 10.6).lerp(Vector3(-5.8, 5.85, 10.8), smoothstep(0.0, 1.0, t))
	var look_pos := Vector3(-3.2, 0.85, 3.2).lerp(Vector3(0.4, 1.05, -0.4), smoothstep(0.0, 1.0, t))
	_set_intro_cam(cam_pos, look_pos)


func _step_scene6_awakening(_delta: float) -> void:
	# 00:23 - 00:29: Close-up on the updated Nutcracker awakening to life
	if _magic_ring != null:
		_magic_ring.visible = false
	if _castle_magic_ring != null:
		_castle_magic_ring.visible = false
	if _fire_once(&"start_awakening"):
		if _snow_grid != null:
			_snow_grid.generate_initial_snow()
		if _castle_walls != null:
			_castle_walls.finalize_initial_walls(false)
		if _player != null:
			_player.start_awakening_sequence()
		if _magic_burst != null:
			_magic_burst.global_position = _nutcracker_intro_pos + Vector3(0.0, 0.9, 0.0)
			_magic_burst.restart()
			_magic_burst.emitting = true
		if _audio != null:
			_audio.play_sfx(&"wood_creak", 1.05)

	if current_time >= T_SCENE6_AWAKEN + 1.5 and _fire_once(&"wood_creak_2") and _audio != null:
		_audio.play_sfx(&"wood_creak", 0.92)
	if current_time >= T_SCENE6_AWAKEN + 3.4 and _fire_once(&"wood_creak_3") and _audio != null:
		_audio.play_sfx(&"wood_creak", 1.12)

	var t := clampf((current_time - T_SCENE6_AWAKEN) / (T_SCENE7_MOUSE - T_SCENE6_AWAKEN), 0.0, 1.0)
	var cam_pos := Vector3(-3.4, 1.55, 5.1).lerp(Vector3(-2.35, 1.48, 5.45), smoothstep(0.0, 1.0, t))
	var target := _player.global_position + Vector3(0.0, 1.05, 0.0) if _player != null else _nutcracker_cam_target
	_set_intro_cam(cam_pos, target)


func _step_scene7_mouse_army(_delta: float) -> void:
	# 00:29 - 00:34: Reveal dark mouse entrance, glowing eyes, and updated Mouse Soldier emerging
	if _fire_once(&"mouse_scene_init"):
		if _player != null:
			_player.finish_awakening_sequence()
		_spawn_cinematic_mouse_reveal()
		if _audio != null:
			_audio.play_sfx(&"mouse_squeak", 0.95)

	if current_time >= T_SCENE7_MOUSE + 0.8 and _fire_once(&"drum_1") and _audio != null:
		_audio.play_sfx(&"war_drum", 1.0)
	if current_time >= T_SCENE7_MOUSE + 1.7 and _fire_once(&"drum_2") and _audio != null:
		_audio.play_sfx(&"war_drum", 0.95)
	if current_time >= T_SCENE7_MOUSE + 2.5 and _fire_once(&"mouse_sq_2") and _audio != null:
		_audio.play_sfx(&"mouse_squeak", 1.12)
	if current_time >= T_SCENE7_MOUSE + 2.7 and _fire_once(&"drum_3") and _audio != null:
		_audio.play_sfx(&"war_drum", 1.04)

	var t := clampf((current_time - T_SCENE7_MOUSE) / (T_SCENE8_TRANSITION - T_SCENE7_MOUSE), 0.0, 1.0)

	# Hide temporary eyes so the mouse standing cleanly beside Hole_A is the focus
	if _glowing_eyes != null:
		_glowing_eyes.visible = false

	# Mouse Soldier stands proudly right next to Hole_A and smoothly raises his sword in a battle rally!
	if _cinematic_mouse != null and is_instance_valid(_cinematic_mouse):
		var stand_p := Vector3(-12.85, 0.0, -11.35)
		_cinematic_mouse.visible = true
		_scout_mouse_revealed = true
		_cinematic_mouse.global_position = stand_p
		scout_mouse_handoff_pos = stand_p
		var raise_t := clampf((t - 0.08) / 0.30, 0.0, 1.0)
		var rally_time := maxf(0.0, current_time - (T_SCENE7_MOUSE + 1.2))
		if _cinematic_mouse.has_method("set_cinematic_sword_rally"):
			_cinematic_mouse.call("set_cinematic_sword_rally", raise_t, rally_time)

	var cam_pos := Vector3(-10.2, 2.0, -8.3).lerp(Vector3(-9.8, 2.08, -7.7), smoothstep(0.0, 1.0, t))
	_set_intro_cam(cam_pos, Vector3(-12.9, 0.92, -11.4))


func _step_scene8_gameplay_transition(delta: float) -> void:
	# 00:34 - 00:38.5: Smoothly glide into gameplay perspective and show game title
	var t := clampf((current_time - T_SCENE8_TRANSITION) / (T_FINISH - T_SCENE8_TRANSITION), 0.0, 1.0)

	if _fire_once(&"prep_transition"):
		if _glowing_eyes != null and is_instance_valid(_glowing_eyes):
			_glowing_eyes.visible = false
		if _player != null:
			_player.place_at(_player_spawn_pos, Vector3(0.0, 0.0, -1.0))

	# Keep the scout mouse visible on RouteA lowering his sword and beginning his march toward the castle
	if _cinematic_mouse != null and is_instance_valid(_cinematic_mouse):
		var lower_t := clampf(1.0 - t * 1.4, 0.0, 1.0)
		if lower_t > 0.05 and _cinematic_mouse.has_method("set_cinematic_sword_rally"):
			_cinematic_mouse.call("set_cinematic_sword_rally", lower_t, 0.0)
		else:
			if _cinematic_mouse.has_method("set_cinematic_march"):
				_cinematic_mouse.call("set_cinematic_march", 0.72)
			var march_target := Vector3(-9.2, 0.0, -7.6)
			var cur_pos := Vector3(_cinematic_mouse.global_position.x, 0.0, _cinematic_mouse.global_position.z)
			var next_pos := cur_pos.move_toward(march_target, 1.1 * delta)
			_cinematic_mouse.global_position = next_pos
			scout_mouse_handoff_pos = next_pos

	if _parlor != null:
		var from_pos := Vector3(-3.2, 3.0, 7.6)
		var to_pos := _player_spawn_pos + Vector3(0.0, 1.42, 0.45)
		var cam_pos := from_pos.lerp(to_pos, smoothstep(0.0, 1.0, clampf(t / 0.72, 0.0, 1.0)))
		var look_pos := _player_spawn_pos.lerp(Vector3(0.0, 1.4, -2.0), smoothstep(0.0, 1.0, clampf(t / 0.72, 0.0, 1.0)))
		_set_intro_cam(cam_pos, look_pos)

	# Title card: NUTCRACKER / THE LAST SNOW
	if _game_title_box != null:
		var a := 0.0
		if t < 0.25:
			a = clampf(t / 0.25, 0.0, 1.0)
		elif t < 0.72:
			a = 1.0
		else:
			a = clampf(1.0 - (t - 0.72) / 0.26, 0.0, 1.0)
		_game_title_box.visible = a > 0.01
		_game_title_box.modulate.a = a


# ==============================================================================
# HELPERS & VFX CONSTRUCTION
# ==============================================================================

func _compute_scene_index(t: float) -> int:
	if t < T_SCENE2_CLOCK:
		return 1
	if t < T_SCENE3_WINDOW:
		return 2
	if t < T_SCENE4_GLOBE:
		return 3
	if t < T_SCENE5_SNOW:
		return 4
	if t < T_SCENE6_AWAKEN:
		return 5
	if t < T_SCENE7_MOUSE:
		return 6
	if t < T_SCENE8_TRANSITION:
		return 7
	return 8


func _compute_interior_stone_pos(u: float) -> Vector3:
	var base_p := _stone_window.lerp(_stone_globe, u)
	base_p.y += sin(u * PI) * 0.85
	return base_p


func _set_intro_cam(pos: Vector3, look_at_target: Vector3) -> void:
	if _parlor == null or _parlor.intro_camera == null:
		return
	_base_cam_pos = pos
	_parlor.intro_camera.current = true
	if _parlor.gameplay_camera != null:
		_parlor.gameplay_camera.current = false
	_parlor.intro_camera.global_position = pos
	if pos.distance_to(look_at_target) > 0.05:
		_parlor.intro_camera.look_at(look_at_target, Vector3.UP)


func _step_clock_pendulum(t: float) -> void:
	if _parlor != null and _parlor.clock_pendulum != null:
		_parlor.clock_pendulum.rotation = Vector3(0.0, 0.0, sin(t * PI) * 0.14)


func _fire_once(cue_id: StringName) -> bool:
	if _fired_cues.has(cue_id):
		return false
	_fired_cues[cue_id] = true
	return true


func _get_marker_or(marker_name: String, fallback: Vector3) -> Vector3:
	if _parlor != null and _parlor.has_method("get_marker_position"):
		var v: Vector3 = _parlor.get_marker_position(marker_name)
		if v != Vector3.ZERO:
			return v
	return fallback


func _update_magic_ring(radius: float, alpha: float) -> void:
	if _magic_ring == null or _magic_ring_mat == null:
		return
	_magic_ring.visible = alpha > 0.01
	_magic_ring.global_position = Vector3(_globe_origin.x, 0.22, _globe_origin.z)
	_magic_ring.scale = Vector3(radius, 1.0, radius)
	_magic_ring_mat.albedo_color = Color(0.45, 0.86, 1.0, clampf(alpha, 0.0, 1.0))
	_magic_ring_mat.emission_energy_multiplier = 2.6 * clampf(alpha, 0.0, 1.0)


func _update_castle_magic_ring(radius: float, alpha: float) -> void:
	if _castle_magic_ring == null or _castle_magic_ring_mat == null:
		return
	_castle_magic_ring.visible = alpha > 0.01
	_castle_magic_ring.global_position = Vector3(0.0, 0.24, 0.0)
	_castle_magic_ring.scale = Vector3(radius, 1.0, radius)
	_castle_magic_ring_mat.albedo_color = Color(0.55, 0.90, 1.0, clampf(alpha, 0.0, 1.0))
	_castle_magic_ring_mat.emission_energy_multiplier = 2.2 * clampf(alpha, 0.0, 1.0)


func _spawn_cinematic_mouse_reveal() -> void:
	var host: Node = _effects_root if _effects_root != null else _parlor
	if host == null:
		return

	# Pair of glowing amber/red eyes inside Hole_A darkness
	_glowing_eyes = Node3D.new()
	_glowing_eyes.name = "CinematicMouseEyes"
	var eye_mesh := SphereMesh.new()
	eye_mesh.radius = 0.065
	eye_mesh.height = 0.13
	var eye_mat := StandardMaterial3D.new()
	eye_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	eye_mat.albedo_color = Color(1.0, 0.22, 0.14, 1.0)
	eye_mesh.material = eye_mat
	for x_off in [-0.12, 0.12]:
		var e := MeshInstance3D.new()
		e.mesh = eye_mesh
		e.position = Vector3(x_off, 0.72, 0.0)
		_glowing_eyes.add_child(e)
	host.add_child(_glowing_eyes)
	_glowing_eyes.global_position = Vector3(-14.2, 0.0, -13.15)

	# Cinematic Mouse Soldier standing right next to Hole_A ready to raise his sword
	_cinematic_mouse = MouseSoldierScene.instantiate()
	_cinematic_mouse.name = "CinematicMouseSoldier"
	_cinematic_mouse.visible = true
	host.add_child(_cinematic_mouse)
	if _cinematic_mouse.has_method("setup_cinematic"):
		_cinematic_mouse.call("setup_cinematic", Vector3(-12.85, 0.0, -11.35), Vector3(0.55, 0.0, 0.83))
	_scout_mouse_revealed = true
	scout_mouse_handoff_pos = Vector3(-12.85, 0.0, -11.35)


func _cleanup_cinematic_entities() -> void:
	if _cinematic_mouse != null and is_instance_valid(_cinematic_mouse):
		_cinematic_mouse.queue_free()
	_cinematic_mouse = null
	if _glowing_eyes != null and is_instance_valid(_glowing_eyes):
		_glowing_eyes.queue_free()
	_glowing_eyes = null


func _build_cinematic_vfx() -> void:
	var host: Node = _effects_root if _effects_root != null else _parlor
	if host == null:
		return

	if _magic_ring == null:
		var torus := TorusMesh.new()
		torus.inner_radius = 0.945
		torus.outer_radius = 1.0
		torus.rings = 32
		torus.ring_segments = 8
		_magic_ring_mat = StandardMaterial3D.new()
		_magic_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_magic_ring_mat.albedo_color = Color(0.45, 0.86, 1.0, 0.65)
		_magic_ring_mat.emission_enabled = true
		_magic_ring_mat.emission = Color(0.36, 0.80, 1.0, 1.0)
		_magic_ring_mat.emission_energy_multiplier = 1.45
		torus.material = _magic_ring_mat

		_magic_ring = MeshInstance3D.new()
		_magic_ring.name = "MagicSnowWaveRing"
		_magic_ring.mesh = torus
		_magic_ring.visible = false
		_magic_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		host.add_child(_magic_ring)

	if _castle_magic_ring == null:
		var c_torus := TorusMesh.new()
		c_torus.inner_radius = 0.94
		c_torus.outer_radius = 1.0
		c_torus.rings = 32
		c_torus.ring_segments = 6
		_castle_magic_ring_mat = StandardMaterial3D.new()
		_castle_magic_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_castle_magic_ring_mat.albedo_color = Color(0.55, 0.90, 1.0, 0.65)
		_castle_magic_ring_mat.emission_enabled = true
		_castle_magic_ring_mat.emission = Color(0.42, 0.84, 1.0, 1.0)
		_castle_magic_ring_mat.emission_energy_multiplier = 1.65
		c_torus.material = _castle_magic_ring_mat

		_castle_magic_ring = MeshInstance3D.new()
		_castle_magic_ring.name = "CastleWallMagicRing"
		_castle_magic_ring.mesh = c_torus
		_castle_magic_ring.visible = false
		_castle_magic_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		host.add_child(_castle_magic_ring)

	if _glass_burst == null:
		var shard := PrismMesh.new()
		shard.size = Vector3(0.18, 0.24, 0.05)
		var gmat := StandardMaterial3D.new()
		gmat.albedo_color = Color(0.84, 0.94, 1.0, 0.82)
		gmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		gmat.roughness = 0.12
		gmat.emission_enabled = true
		gmat.emission = Color(0.55, 0.8, 1.0, 1.0)
		gmat.emission_energy_multiplier = 0.35
		shard.material = gmat

		_glass_burst = CPUParticles3D.new()
		_glass_burst.name = "WindowGlassBurst"
		_glass_burst.one_shot = true
		_glass_burst.explosiveness = 0.92
		_glass_burst.emitting = false
		_glass_burst.amount = 26
		_glass_burst.lifetime = 1.15
		_glass_burst.mesh = shard
		_glass_burst.direction = Vector3(-1.0, -0.15, 0.35)
		_glass_burst.spread = 48.0
		_glass_burst.gravity = Vector3(0.0, -11.0, 0.0)
		_glass_burst.initial_velocity_min = 3.5
		_glass_burst.initial_velocity_max = 8.5
		host.add_child(_glass_burst)

	if _magic_burst == null:
		var spark := BoxMesh.new()
		spark.size = Vector3(0.055, 0.055, 0.055)
		var mmat := StandardMaterial3D.new()
		mmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mmat.albedo_color = Color(0.68, 0.93, 1.0, 0.85)
		mmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		spark.material = mmat

		_magic_burst = CPUParticles3D.new()
		_magic_burst.name = "GlobeMagicBurst"
		_magic_burst.one_shot = true
		_magic_burst.explosiveness = 0.85
		_magic_burst.emitting = false
		_magic_burst.amount = 32
		_magic_burst.lifetime = 1.25
		_magic_burst.mesh = spark
		_magic_burst.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		_magic_burst.emission_sphere_radius = 0.55
		_magic_burst.direction = Vector3(0.0, 1.0, 0.0)
		_magic_burst.spread = 110.0
		_magic_burst.gravity = Vector3(0.0, -1.8, 0.0)
		_magic_burst.initial_velocity_min = 1.6
		_magic_burst.initial_velocity_max = 4.2
		_magic_burst.scale_amount_min = 0.55
		_magic_burst.scale_amount_max = 1.15
		host.add_child(_magic_burst)


func _build_overlay_ui() -> void:
	if _canvas_layer != null:
		return

	_canvas_layer = CanvasLayer.new()
	_canvas_layer.name = "IntroCinematicOverlay"
	_canvas_layer.layer = 20
	_canvas_layer.visible = false
	add_child(_canvas_layer)

	var serif_font := Loc.make_font_variation(DISPLAY_FONT_FILE, 650, true)
	var sans_font := Loc.make_font_variation(BODY_FONT_FILE, 560, false)

	# Fullscreen black fade rect
	_fade_rect = ColorRect.new()
	_fade_rect.name = "BlackFade"
	_fade_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade_rect.color = Color(0.0, 0.0, 0.0, 1.0)
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas_layer.add_child(_fade_rect)

	# Scene 1 centered Christmas Eve date title
	var date_center := CenterContainer.new()
	date_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	date_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas_layer.add_child(date_center)

	_date_title_box = VBoxContainer.new()
	_date_title_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_date_title_box.add_theme_constant_override("separation", 12)
	_date_title_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	date_center.add_child(_date_title_box)

	_date_main_label = Label.new()
	_date_main_label.text = Loc.t(&"intro_date_main")
	_date_main_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_date_main_label.add_theme_font_override("font", serif_font)
	_date_main_label.add_theme_font_size_override("font_size", 52)
	_date_main_label.add_theme_color_override("font_color", Color("#E2C17A"))
	_date_title_box.add_child(_date_main_label)

	_date_sub_label = Label.new()
	_date_sub_label.text = Loc.t(&"intro_date_sub")
	_date_sub_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_date_sub_label.add_theme_font_override("font", serif_font)
	_date_sub_label.add_theme_font_size_override("font_size", 28)
	_date_sub_label.add_theme_color_override("font_color", Color("#CFC2A4"))
	_date_title_box.add_child(_date_sub_label)

	# Scene 8 centered game title card
	var title_center := CenterContainer.new()
	title_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	title_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas_layer.add_child(title_center)

	_game_title_box = VBoxContainer.new()
	_game_title_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_game_title_box.add_theme_constant_override("separation", 8)
	_game_title_box.visible = false
	_game_title_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_center.add_child(_game_title_box)

	_game_title_top = Label.new()
	_game_title_top.text = Loc.t(&"intro_title_top")
	_game_title_top.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_game_title_top.add_theme_font_override("font", serif_font)
	_game_title_top.add_theme_font_size_override("font_size", 64)
	_game_title_top.add_theme_color_override("font_color", Color("#E6C47B"))
	_game_title_top.add_theme_color_override("font_shadow_color", Color(0.04, 0.06, 0.12, 0.9))
	_game_title_top.add_theme_constant_override("shadow_offset_x", 3)
	_game_title_top.add_theme_constant_override("shadow_offset_y", 3)
	_game_title_box.add_child(_game_title_top)

	_game_title_bottom = Label.new()
	_game_title_bottom.text = Loc.t(&"intro_title_bottom")
	_game_title_bottom.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_game_title_bottom.add_theme_font_override("font", serif_font)
	_game_title_bottom.add_theme_font_size_override("font_size", 32)
	_game_title_bottom.add_theme_color_override("font_color", Color("#CFE9FF"))
	_game_title_bottom.add_theme_color_override("font_shadow_color", Color(0.04, 0.06, 0.12, 0.9))
	_game_title_bottom.add_theme_constant_override("shadow_offset_x", 2)
	_game_title_bottom.add_theme_constant_override("shadow_offset_y", 2)
	_game_title_box.add_child(_game_title_bottom)

	# Unobtrusive skip hint (bottom-right)
	_skip_label = Label.new()
	_skip_label.text = Loc.t(&"cinematic_skip_esc")
	_skip_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_skip_label.offset_left = -320.0
	_skip_label.offset_top = -48.0
	_skip_label.offset_right = -24.0
	_skip_label.offset_bottom = -18.0
	_skip_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_skip_label.add_theme_font_override("font", sans_font)
	_skip_label.add_theme_font_size_override("font_size", 16)
	_skip_label.add_theme_color_override("font_color", Color(0.92, 0.88, 0.78, 0.78))
	_skip_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas_layer.add_child(_skip_label)
