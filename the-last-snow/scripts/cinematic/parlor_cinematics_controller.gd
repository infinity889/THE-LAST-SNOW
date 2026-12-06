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
const COL_EMERALD := Color("#3AD67A")
const COL_FESTIVE_RED := Color("#FF4655")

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
var _celebration_pos: Vector3 = Vector3(3.15, 0.0, 2.95)
var _celebration_facing: Vector3 = Vector3(0.55, 0.0, 0.85).normalized()
var _celebration_cam_close_start: Vector3 = Vector3(5.3, 1.75, 5.4)
var _celebration_cam_close_end: Vector3 = Vector3(1.5, 2.2, 6.2)
var _celebration_cam_wide_end: Vector3 = Vector3(6.6, 3.6, 7.8)
var _celebration_look_close: Vector3 = Vector3(2.35, 1.05, 2.2)
var _celebration_look_wide: Vector3 = Vector3(0.95, 1.85, 0.85)
var _fired_cues: Dictionary = {}

# Dynamic 3D victory VFX (always freed cleanly on cancel/finish/restart)
var _vfx_root: Node3D = null
var _festive_snow_particles: CPUParticles3D = null
var _celebration_halo_ring: MeshInstance3D = null
var _celebration_halo_mat: StandardMaterial3D = null
var _celebration_spot_light: OmniLight3D = null
var _firework_flashes: Array[Dictionary] = []

# Cinematic title card overlay + festive 2D sparkle drift
var _canvas_layer: CanvasLayer = null
var _sparkle_layer: Control = null
var _sparkle_items: Array[Dictionary] = []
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
	_cleanup_victory_vfx()
	_reset_player_visual_transform()
	if _parlor != null:
		_parlor.reset_tree_gift_magic_state()
		if _parlor.intro_camera != null:
			_parlor.intro_camera.fov = 48.0
	if _canvas_layer != null:
		_canvas_layer.visible = false
	if _sparkle_layer != null:
		_sparkle_layer.visible = false
		_sparkle_layer.modulate.a = 0.0
	if _title_box != null:
		_title_box.visible = false
		_title_box.modulate.a = 0.0
		_title_box.scale = Vector2.ONE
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
	if _ornament_label != null:
		_ornament_label.text = "—  ❄  —"
		_ornament_label.modulate.a = 1.0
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

	_select_safe_celebration_spot(_boss_defeat_pos)

	if _parlor != null:
		_parlor.set_cinematic_mode(true)
	if _player != null:
		_player.set_controls_enabled(false)
		_player.set_first_person_mode(false)
		_player.place_at(_celebration_pos, _celebration_facing)
		_reset_player_visual_transform()

	_setup_victory_vfx()

	_configure_title_card(
		Loc.t(&"victory_cinematic_title"),
		Loc.t(&"victory_cinematic_sub"),
		COL_GOLD,
		COL_ICE,
		Loc.t(&"cinematic_skip_esc_space")
	)
	if _ornament_label != null:
		_ornament_label.text = "✦   ❄   ✦"
	if _canvas_layer != null:
		_canvas_layer.visible = true
	if _sparkle_layer != null:
		_sparkle_layer.visible = true
		_sparkle_layer.modulate.a = 0.0
	if _skip_label != null:
		_skip_label.visible = true
	if _audio != null:
		_audio.play_sfx(&"victory")
		_audio.play_sfx(&"magic_burst", 1.08)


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
		_step_victory(delta)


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


func _step_victory(delta: float = 0.016) -> void:
	_step_firework_flashes(delta)
	_step_sparkle_overlay(delta)

	# ==========================================================================
	# BEAT 1 (0.0 - 2.6s): Dynamic collapse of the Mouse King + golden impact burst
	# ==========================================================================
	if elapsed < 2.6:
		var u := smoothstep(0.0, 1.0, clampf(elapsed / 2.6, 0.0, 1.0))
		var bpos := _boss.global_position if (_boss != null and is_instance_valid(_boss)) else _boss_defeat_pos
		if _fire_once(&"victory_boss_burst"):
			_spawn_firework_burst(bpos + Vector3(0.0, 1.35, 0.0), COL_GOLD, COL_ICE, 42)
		var orbit_ang := lerpf(-0.62, 0.22, u)
		var dist := lerpf(4.3, 5.6, u)
		var cam_pos := bpos + Vector3(sin(orbit_ang) * dist, lerpf(1.9, 3.0, u), -cos(orbit_ang) * dist)
		if elapsed < 0.48:
			var shake := (1.0 - elapsed / 0.48) * 0.14
			cam_pos += Vector3(sin(elapsed * 54.0) * shake, cos(elapsed * 47.0) * shake * 0.7, 0.0)
		_set_cam(cam_pos, bpos + Vector3(0.0, 0.95, 0.0), lerpf(42.0, 48.0, u))
		if _title_box != null:
			_title_box.visible = false

	# ==========================================================================
	# BEAT 2 (2.6 - 5.2s): Christmas Tree lights surge + Star firework + Magic Snow
	# ==========================================================================
	elif elapsed < 5.2:
		var u := smoothstep(0.0, 1.0, clampf((elapsed - 2.6) / 2.6, 0.0, 1.0))
		var tree_base := _parlor.get_christmas_tree_base_position() if _parlor != null else Vector3(-14.0, 0.0, 10.6)
		var tree_star := _parlor.get_christmas_tree_star_position() if _parlor != null else Vector3(-14.0, 5.98, 10.6)

		if _fire_once(&"victory_tree_magic"):
			_trigger_remaining_mice_retreat()
			if _festive_snow_particles != null:
				_festive_snow_particles.emitting = true
			if _audio != null:
				_audio.play_sfx(&"magic_burst", 1.12)
		if elapsed >= 2.85 and _fire_once(&"victory_star_firework"):
			_spawn_firework_burst(tree_star, COL_GOLD, COL_FESTIVE_RED, 54)
			if _audio != null:
				_audio.play_sfx(&"wall_restore", 1.24)
		if elapsed >= 3.85 and _fire_once(&"victory_chime_2"):
			_spawn_firework_burst(tree_star + Vector3(1.6, -0.8, -1.4), COL_ICE, COL_GOLD, 36)
			if _audio != null:
				_audio.play_sfx(&"ice_freeze", 1.06)

		if _parlor != null:
			var pulse := 0.5 + 0.5 * sin((elapsed - 2.6) * 7.5)
			_parlor.set_tree_lights_intensity(lerpf(1.05, 1.48, u))
			_parlor.set_castle_lights_intensity(lerpf(1.05, 1.42, u))
			_parlor.set_tree_gift_magic_state(lerpf(0.35, 1.0, u), pulse * 0.85, u)

		var cam_start := tree_base + Vector3(7.2, 2.2, -5.8)
		var cam_end := tree_base + Vector3(8.5, 4.3, -3.2)
		var look_start := tree_base + Vector3(0.0, 2.35, 0.0)
		var look_end := tree_star + Vector3(0.35, -0.3, -0.35)
		_set_cam(cam_start.lerp(cam_end, u), look_start.lerp(look_end, u), lerpf(44.0, 50.0, u))
		if _title_box != null:
			_title_box.visible = false

	# ==========================================================================
	# BEAT 3 (5.2 - 8.8s): Nutcracker 360° spin-jump & festive dance + fireworks!
	# ==========================================================================
	elif elapsed < 8.8:
		var t_beat := elapsed - 5.2
		var u := smoothstep(0.0, 1.0, clampf(t_beat / 3.6, 0.0, 1.0))

		if _fire_once(&"victory_celebrate") and _player != null:
			_player.place_at(_celebration_pos, _celebration_facing)
			_play_nutcracker_cheer_anim()
			if _audio != null:
				_audio.play_sfx(&"wall_restore", 1.15)
		if elapsed >= 5.65 and _fire_once(&"victory_fw_1"):
			_spawn_firework_burst(_celebration_pos + Vector3(0.0, 0.45, 0.0), COL_ICE, COL_GOLD, 32)
			_spawn_firework_burst(Vector3(-2.6, 5.4, -1.6), COL_FESTIVE_RED, COL_GOLD, 48)
			if _audio != null:
				_audio.play_sfx(&"globe_pulse", 1.18)
		if elapsed >= 6.95 and _fire_once(&"victory_fw_2"):
			_spawn_firework_burst(Vector3(2.8, 5.8, -1.4), COL_EMERALD, COL_GOLD, 48)
			_play_nutcracker_cheer_anim()
			if _audio != null:
				_audio.play_sfx(&"boss_stun", 1.32)
		if elapsed >= 8.15 and _fire_once(&"victory_fw_3"):
			_spawn_firework_burst(Vector3(0.0, 6.4, -0.4), COL_ICE, COL_GOLD, 52)
			if _audio != null:
				_audio.play_sfx(&"magic_burst", 1.18)

		_animate_nutcracker_victory_dance(t_beat)
		_update_celebration_halo(t_beat, 1.0)
		if _parlor != null:
			var twinkle := 1.28 + 0.18 * sin(elapsed * 8.2)
			_parlor.set_tree_lights_intensity(twinkle)
			_parlor.set_castle_lights_intensity(1.32 + 0.14 * cos(elapsed * 6.5))
			_parlor.set_tree_gift_magic_state(0.65, 0.35 + 0.35 * sin(elapsed * 9.0), -1.0)

		var cam_pos := _celebration_cam_close_start.lerp(_celebration_cam_close_end, u)
		var look_pos := _celebration_look_close.lerp(_celebration_look_wide, u * 0.55)
		_set_cam(cam_pos, look_pos, lerpf(42.0, 48.0, u))

		if _title_box != null:
			var a := clampf((elapsed - 8.2) / 0.85, 0.0, 1.0)
			_title_box.visible = a > 0.01
			_title_box.modulate.a = a
			_title_box.pivot_offset = _title_box.size * 0.5
			var pop := lerpf(0.92, 1.0, smoothstep(0.0, 1.0, a))
			_title_box.scale = Vector2(pop, pop)

	# ==========================================================================
	# BEAT 4 (8.8 - 12.0s): Grand festive panorama + twin finale fireworks + title
	# ==========================================================================
	else:
		var t_beat := elapsed - 5.2
		var u := smoothstep(0.0, 1.0, clampf((elapsed - 8.8) / 3.2, 0.0, 1.0))

		if elapsed >= 9.55 and _fire_once(&"victory_fw_finale"):
			_spawn_firework_burst(Vector3(-3.8, 5.6, -0.5), COL_GOLD, COL_FESTIVE_RED, 56)
			_spawn_firework_burst(Vector3(3.8, 5.6, -0.5), COL_ICE, COL_GOLD, 56)
			_play_nutcracker_cheer_anim()
			if _audio != null:
				_audio.play_sfx(&"victory", 1.06)
				_audio.play_sfx(&"magic_burst", 1.22)

		_animate_nutcracker_victory_dance(t_beat)
		_update_celebration_halo(t_beat, 1.0)
		if _parlor != null:
			var twinkle := 1.32 + 0.16 * sin(elapsed * 7.4)
			_parlor.set_tree_lights_intensity(twinkle)
			_parlor.set_castle_lights_intensity(1.36 + 0.12 * sin(elapsed * 6.0))
			_parlor.set_tree_gift_magic_state(0.75, 0.4 + 0.4 * sin(elapsed * 8.0), -1.0)

		var cam_pos := _celebration_cam_close_end.lerp(_celebration_cam_wide_end, u)
		var look_pos := _celebration_look_close.lerp(_celebration_look_wide, lerpf(0.55, 1.0, u))
		_set_cam(cam_pos, look_pos, lerpf(48.0, 54.0, u))

		if _title_box != null:
			var a := clampf((elapsed - 8.2) / 0.85, 0.0, 1.0)
			_title_box.visible = a > 0.01
			_title_box.modulate.a = a
			_title_box.pivot_offset = _title_box.size * 0.5
			var pop := lerpf(0.92, 1.0, smoothstep(0.0, 1.0, a))
			_title_box.scale = Vector2(pop, pop)
		if _ornament_label != null:
			_ornament_label.modulate.a = 0.72 + 0.28 * sin(elapsed * 7.0)

	if elapsed >= VICTORY_DURATION:
		finish_victory_cinematic()


func _animate_nutcracker_victory_dance(t_dance: float) -> void:
	if _player == null or not is_instance_valid(_player):
		return
	var vr := _player.get_node_or_null("VisualRoot") as Node3D
	if vr == null:
		return

	var base_yaw := atan2(-_celebration_facing.x, -_celebration_facing.z)

	# 0.0 - 0.16s: Playful anticipation crouch before heroic spin-jump
	if t_dance < 0.16:
		var c := clampf(t_dance / 0.16, 0.0, 1.0)
		vr.position.y = 0.0
		vr.rotation.y = base_yaw
		vr.rotation.z = 0.0
		vr.scale = Vector3(lerpf(1.0, 1.12, c), lerpf(1.0, 0.85, c), lerpf(1.0, 1.12, c))
	# 0.16 - 1.06s: Energetic 360-degree mid-air victory pirouette!
	elif t_dance < 1.06:
		var j := clampf((t_dance - 0.16) / 0.90, 0.0, 1.0)
		var arc := 4.0 * j * (1.0 - j) # smooth parabola 0 -> 1 -> 0
		vr.position.y = arc * 0.58
		vr.rotation.y = base_yaw + smoothstep(0.0, 1.0, j) * TAU
		vr.rotation.z = sin(j * PI) * 0.14
		var stretch := lerpf(1.0, 1.12, arc)
		var pinch := 1.0 / sqrt(stretch)
		vr.scale = Vector3(pinch, stretch, pinch)
	# 1.06 - 1.26s: Bouncy squash landing
	elif t_dance < 1.26:
		var l := clampf((t_dance - 1.06) / 0.20, 0.0, 1.0)
		var sq := sin(l * PI)
		vr.position.y = 0.0
		vr.rotation.y = base_yaw
		vr.rotation.z = 0.0
		vr.scale = Vector3(1.0 + sq * 0.13, 1.0 - sq * 0.14, 1.0 + sq * 0.13)
	# 1.26s+: Upbeat festive holiday groove (alternating hops, sway, lively squash-and-stretch)
	else:
		var g := t_dance - 1.26
		var hop_wave := absf(sin(g * 6.4))
		var sway_wave := sin(g * 3.2)
		vr.position.y = pow(hop_wave, 1.35) * 0.19
		vr.rotation.y = base_yaw + sway_wave * 0.34
		vr.rotation.z = sway_wave * 0.13
		var sy := lerpf(0.93, 1.08, hop_wave)
		var sxz := 1.0 / sqrt(sy)
		vr.scale = Vector3(sxz, sy, sxz)


func _play_nutcracker_cheer_anim() -> void:
	if _player == null or not is_instance_valid(_player):
		return
	var ap: AnimationPlayer = _player.get_animation_player()
	if ap == null:
		return
	if ap.has_animation(&"throw_snow"):
		ap.play(&"throw_snow", 0.08, 1.15)
	elif ap.has_animation(&"gather_snow"):
		ap.play(&"gather_snow", 0.08, 1.1)


func _reset_player_visual_transform() -> void:
	if _player == null or not is_instance_valid(_player):
		return
	var vr := _player.get_node_or_null("VisualRoot") as Node3D
	if vr != null:
		vr.position.y = 0.0
		vr.rotation.z = 0.0
		vr.scale = Vector3.ONE


func _select_safe_celebration_spot(boss_pos: Vector3) -> void:
	# Candidate hero spots on open courtyard diagonals (clear of Castle at (0,0,0) and
	# clear of the 4 SnowWalls at radius 4.45), choosing the side furthest from the fallen boss.
	var candidates: Array[Dictionary] = [
		{
			"pos": Vector3(3.15, 0.0, 2.95),
			"facing": Vector3(0.55, 0.0, 0.85).normalized(),
			"cam_close_start": Vector3(5.3, 1.75, 5.4),
			"cam_close_end": Vector3(1.5, 2.2, 6.2),
			"cam_wide_end": Vector3(6.6, 3.6, 7.8),
			"look_close": Vector3(2.35, 1.05, 2.2),
			"look_wide": Vector3(0.95, 1.85, 0.85),
		},
		{
			"pos": Vector3(-3.15, 0.0, 2.95),
			"facing": Vector3(-0.55, 0.0, 0.85).normalized(),
			"cam_close_start": Vector3(-5.3, 1.75, 5.4),
			"cam_close_end": Vector3(-1.5, 2.2, 6.2),
			"cam_wide_end": Vector3(-6.6, 3.6, 7.8),
			"look_close": Vector3(-2.35, 1.05, 2.2),
			"look_wide": Vector3(-0.95, 1.85, 0.85),
		},
		{
			"pos": Vector3(3.4, 0.0, -2.95),
			"facing": Vector3(0.55, 0.0, -0.85).normalized(),
			"cam_close_start": Vector3(5.5, 1.75, -5.4),
			"cam_close_end": Vector3(1.6, 2.2, -6.2),
			"cam_wide_end": Vector3(6.6, 3.6, -7.6),
			"look_close": Vector3(2.45, 1.05, -2.2),
			"look_wide": Vector3(0.95, 1.85, -0.85),
		},
		{
			"pos": Vector3(-3.4, 0.0, -2.95),
			"facing": Vector3(-0.55, 0.0, -0.85).normalized(),
			"cam_close_start": Vector3(-5.5, 1.75, -5.4),
			"cam_close_end": Vector3(-1.6, 2.2, -6.2),
			"cam_wide_end": Vector3(-6.6, 3.6, -7.6),
			"look_close": Vector3(-2.45, 1.05, -2.2),
			"look_wide": Vector3(-0.95, 1.85, -0.85),
		},
	]

	var best: Dictionary = candidates[0]
	var best_score := -1.0
	var boss_xz := Vector2(boss_pos.x, boss_pos.z)

	for i in range(candidates.size()):
		var cand: Dictionary = candidates[i]
		var pos: Vector3 = cand["pos"]
		var dist_boss := Vector2(pos.x, pos.z).distance_to(boss_xz)
		# Slight preference for South-facing front-of-castle diagonals when already well clear (>= 3.0m)
		var front_bonus := 0.8 if i < 2 else 0.0
		var score := minf(dist_boss, 5.5) + front_bonus
		if dist_boss < 3.0:
			score -= (3.0 - dist_boss) * 4.0
		if score > best_score:
			best_score = score
			best = cand

	_celebration_pos = best["pos"]
	_celebration_facing = best["facing"]
	_celebration_cam_close_start = best["cam_close_start"]
	_celebration_cam_close_end = best["cam_close_end"]
	_celebration_cam_wide_end = best["cam_wide_end"]
	_celebration_look_close = best["look_close"]
	_celebration_look_wide = best["look_wide"]


# ==============================================================================
# VICTORY FESTIVE 3D VFX (GL-Compatibility lightweight fireworks, snow & halo)
# ==============================================================================

func _setup_victory_vfx() -> void:
	_cleanup_victory_vfx()
	if _parlor == null:
		return
	var host: Node = _parlor.get_node_or_null("Effects")
	if host == null:
		host = _parlor

	_vfx_root = Node3D.new()
	_vfx_root.name = "VictoryFestiveVFX"
	host.add_child(_vfx_root)

	# 1. Room-wide magical falling Christmas snow & sparkles
	var flake_mesh := SphereMesh.new()
	flake_mesh.radius = 0.055
	flake_mesh.height = 0.11
	flake_mesh.radial_segments = 6
	flake_mesh.rings = 3
	var flake_mat := StandardMaterial3D.new()
	flake_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flake_mat.vertex_color_use_as_albedo = true
	flake_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flake_mesh.material = flake_mat

	var snow_grad := Gradient.new()
	snow_grad.colors = PackedColorArray([
		Color(1.0, 0.98, 0.88, 0.0),
		Color(0.92, 0.97, 1.0, 0.92),
		Color(1.0, 0.92, 0.68, 0.85),
		Color(0.85, 0.95, 1.0, 0.0),
	])
	snow_grad.offsets = PackedFloat32Array([0.0, 0.18, 0.72, 1.0])

	_festive_snow_particles = CPUParticles3D.new()
	_festive_snow_particles.name = "FestiveSnowfall"
	_festive_snow_particles.mesh = flake_mesh
	_festive_snow_particles.amount = 110
	_festive_snow_particles.lifetime = 3.8
	_festive_snow_particles.preprocess = 1.2
	_festive_snow_particles.emitting = false
	_festive_snow_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_festive_snow_particles.emission_box_extents = Vector3(11.5, 0.4, 11.5)
	_festive_snow_particles.direction = Vector3(0.0, -1.0, 0.0)
	_festive_snow_particles.spread = 22.0
	_festive_snow_particles.gravity = Vector3(0.0, -0.55, 0.0)
	_festive_snow_particles.initial_velocity_min = 0.85
	_festive_snow_particles.initial_velocity_max = 1.75
	_festive_snow_particles.scale_amount_min = 0.55
	_festive_snow_particles.scale_amount_max = 1.25
	_festive_snow_particles.color_ramp = snow_grad
	_festive_snow_particles.position = Vector3(0.0, 7.2, 1.0)
	_vfx_root.add_child(_festive_snow_particles)

	# 2. Warm golden celebration halo ring + heroic holiday light around Nutcracker
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 0.62
	ring_mesh.outer_radius = 0.76
	ring_mesh.rings = 24
	ring_mesh.ring_segments = 8
	_celebration_halo_mat = StandardMaterial3D.new()
	_celebration_halo_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_celebration_halo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_celebration_halo_mat.albedo_color = Color(1.0, 0.86, 0.42, 0.0)
	ring_mesh.material = _celebration_halo_mat

	_celebration_halo_ring = MeshInstance3D.new()
	_celebration_halo_ring.name = "CelebrationHaloRing"
	_celebration_halo_ring.mesh = ring_mesh
	_celebration_halo_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_celebration_halo_ring.position = _celebration_pos + Vector3(0.0, 0.08, 0.0)
	_vfx_root.add_child(_celebration_halo_ring)

	_celebration_spot_light = OmniLight3D.new()
	_celebration_spot_light.name = "CelebrationHolidayLight"
	_celebration_spot_light.light_color = Color(1.0, 0.88, 0.62, 1.0)
	_celebration_spot_light.light_energy = 0.0
	_celebration_spot_light.omni_range = 6.2
	_celebration_spot_light.shadow_enabled = false
	_celebration_spot_light.position = _celebration_pos + Vector3(0.0, 2.2, 0.0)
	_vfx_root.add_child(_celebration_spot_light)


func _update_celebration_halo(t_dance: float, strength: float) -> void:
	var fade := clampf(t_dance / 0.65, 0.0, 1.0) * strength
	var pulse := 0.85 + 0.15 * sin(t_dance * 6.4)
	if _celebration_halo_ring != null and is_instance_valid(_celebration_halo_ring):
		var sc := 0.92 + 0.14 * sin(t_dance * 4.2)
		_celebration_halo_ring.scale = Vector3(sc, 1.0, sc)
		_celebration_halo_ring.rotation.y = t_dance * 1.4
	if _celebration_halo_mat != null:
		_celebration_halo_mat.albedo_color.a = fade * 0.68 * pulse
	if _celebration_spot_light != null and is_instance_valid(_celebration_spot_light):
		_celebration_spot_light.light_energy = fade * 2.35 * pulse


func _spawn_firework_burst(world_pos: Vector3, primary_col: Color, secondary_col: Color, count: int = 44) -> void:
	if _vfx_root == null or not is_instance_valid(_vfx_root):
		return

	var spark_mesh := SphereMesh.new()
	spark_mesh.radius = 0.075
	spark_mesh.height = 0.15
	spark_mesh.radial_segments = 6
	spark_mesh.rings = 3
	var spark_mat := StandardMaterial3D.new()
	spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	spark_mat.vertex_color_use_as_albedo = true
	spark_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	spark_mesh.material = spark_mat

	var grad := Gradient.new()
	grad.colors = PackedColorArray([
		Color(1.0, 0.98, 0.90, 1.0),
		primary_col,
		secondary_col,
		Color(secondary_col.r, secondary_col.g, secondary_col.b, 0.0),
	])
	grad.offsets = PackedFloat32Array([0.0, 0.25, 0.68, 1.0])

	var scale_curve := Curve.new()
	scale_curve.add_point(Vector2(0.0, 1.25))
	scale_curve.add_point(Vector2(0.35, 1.0))
	scale_curve.add_point(Vector2(1.0, 0.0))

	var burst := CPUParticles3D.new()
	burst.mesh = spark_mesh
	burst.amount = count
	burst.one_shot = true
	burst.explosiveness = 0.94
	burst.lifetime = 1.45
	burst.direction = Vector3(0.0, 1.0, 0.0)
	burst.spread = 180.0
	burst.gravity = Vector3(0.0, -3.1, 0.0)
	burst.initial_velocity_min = 2.0
	burst.initial_velocity_max = 5.4
	burst.damping_min = 1.2
	burst.damping_max = 2.4
	burst.scale_amount_min = 0.65
	burst.scale_amount_max = 1.35
	burst.scale_amount_curve = scale_curve
	burst.color_ramp = grad
	burst.position = world_pos
	_vfx_root.add_child(burst)
	burst.emitting = true

	var flash := OmniLight3D.new()
	flash.light_color = primary_col.lerp(Color.WHITE, 0.35)
	flash.light_energy = 4.2
	flash.omni_range = 9.5
	flash.shadow_enabled = false
	flash.position = world_pos
	_vfx_root.add_child(flash)
	_firework_flashes.append({"light": flash, "age": 0.0, "duration": 0.65})


func _step_firework_flashes(delta: float) -> void:
	if _firework_flashes.is_empty():
		return
	var idx := _firework_flashes.size() - 1
	while idx >= 0:
		var item: Dictionary = _firework_flashes[idx]
		item["age"] = float(item["age"]) + delta
		var l: OmniLight3D = item["light"] as OmniLight3D
		var dur: float = maxf(0.1, float(item["duration"]))
		var t := clampf(float(item["age"]) / dur, 0.0, 1.0)
		if l != null and is_instance_valid(l):
			l.light_energy = lerpf(4.2, 0.0, smoothstep(0.0, 1.0, t))
			if t >= 1.0:
				l.queue_free()
				_firework_flashes.remove_at(idx)
		else:
			_firework_flashes.remove_at(idx)
		idx -= 1


func _step_sparkle_overlay(delta: float) -> void:
	if _sparkle_layer == null or not _sparkle_layer.visible:
		return
	var target_a := clampf((elapsed - 2.6) / 1.4, 0.0, 1.0)
	_sparkle_layer.modulate.a = target_a
	if target_a <= 0.01:
		return
	var vp_size := get_viewport().get_visible_rect().size if is_inside_tree() else Vector2(1440.0, 880.0)
	if vp_size.x < 10.0 or vp_size.y < 10.0:
		vp_size = Vector2(1440.0, 880.0)
	for s in _sparkle_items:
		var lbl: Label = s["label"] as Label
		if lbl == null or not is_instance_valid(lbl):
			continue
		var y_norm: float = fposmod(float(s["y"]) + float(s["speed"]) * delta, 1.08)
		s["y"] = y_norm
		var x_norm: float = float(s["x"]) + sin(elapsed * float(s["sway_freq"]) + float(s["phase"])) * 0.014
		lbl.position = Vector2(x_norm * vp_size.x, (y_norm - 0.04) * vp_size.y)
		lbl.modulate.a = (0.45 + 0.55 * absf(sin(elapsed * float(s["twinkle"]) + float(s["phase"]))))


func _cleanup_victory_vfx() -> void:
	_firework_flashes.clear()
	_festive_snow_particles = null
	_celebration_halo_ring = null
	_celebration_halo_mat = null
	_celebration_spot_light = null
	if _vfx_root != null and is_instance_valid(_vfx_root):
		_vfx_root.queue_free()
	_vfx_root = null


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


func _set_cam(pos: Vector3, look_target: Vector3, fov: float = -1.0) -> void:
	if _parlor == null or _parlor.intro_camera == null:
		return
	_parlor.intro_camera.current = true
	if _parlor.gameplay_camera != null:
		_parlor.gameplay_camera.current = false
	if fov > 0.0:
		_parlor.intro_camera.fov = fov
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

	# Festive 2D floating snowflakes & golden stars (visible only during Victory cinematic)
	_sparkle_layer = Control.new()
	_sparkle_layer.name = "FestiveSparkleOverlay"
	_sparkle_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_sparkle_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sparkle_layer.visible = false
	root.add_child(_sparkle_layer)

	var rng := RandomNumberGenerator.new()
	rng.seed = 20261225
	var glyphs := ["❄", "✦", "✧", "❅"]
	var cols := [COL_GOLD, COL_ICE, COL_IVORY, Color("#FFDC8A")]
	_sparkle_items.clear()
	for i in range(24):
		var sp := Label.new()
		sp.text = glyphs[i % glyphs.size()]
		sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sp.add_theme_font_override("font", serif)
		sp.add_theme_font_size_override("font_size", rng.randi_range(14, 26))
		sp.add_theme_color_override("font_color", cols[i % cols.size()])
		sp.add_theme_color_override("font_shadow_color", Color(0.02, 0.03, 0.08, 0.55))
		sp.add_theme_constant_override("shadow_offset_y", 1)
		_sparkle_layer.add_child(sp)
		_sparkle_items.append({
			"label": sp,
			"x": rng.randf_range(0.03, 0.97),
			"y": rng.randf_range(0.0, 1.0),
			"speed": rng.randf_range(0.06, 0.14),
			"sway_freq": rng.randf_range(1.2, 2.6),
			"twinkle": rng.randf_range(2.8, 5.8),
			"phase": rng.randf_range(0.0, TAU),
		})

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
