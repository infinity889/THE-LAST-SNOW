class_name NutcrackerController
extends CharacterBody3D

## Gameplay controller for the miniature wooden Nutcracker (First-Person + Isometric).
## Handles camera-relative WASD movement, smooth visual rotation, real-time animations
## from nutcracker.glb (with safe fallbacks for missing Awakening/Hit animations),
## handheld snowball scooping (E / hold E), first-person hands viewmodel, aiming (RMB),
## and 3D crosshair snowball throwing (LMB).

const ParlorSnowballControllerScript := preload("res://scripts/snow/parlor_snowball_controller.gd")
const VisualPolish := preload("res://scripts/visuals/visual_polish_helper.gd")
const FPViewModelScript := preload("res://scripts/player/fp_viewmodel_controller.gd")
const FPViewModelScene := preload("res://scenes/player/nutcracker_fp_viewmodel.tscn")
const PlayerBuffControllerScript := preload("res://scripts/gifts/player_buff_controller.gd")

signal moved_distance(distance: float)
signal snowball_created(initial_amount: float)
signal snowball_updated(snow_amount: float, max_snow: float, speed_multiplier: float, is_holding: bool)
signal snowball_launched(projectile: Node3D, launched_snow: float)
signal snowball_feedback(message_key: StringName)
signal viewmodel_audio_cue(cue_name: StringName)
signal repair_wall_requested()
signal stun_started(duration: float)
signal stun_ended()

@export_group("Movement")
@export var base_move_speed: float = 5.2
@export var acceleration: float = 16.0
@export var deceleration: float = 20.0
@export var rotation_speed: float = 12.0
@export var gravity: float = 24.0
@export var boss_stun_knockback: float = 5.2

@export_group("Aiming")
@export var aim_preview_length: float = 7.5
@export var passive_preview_length: float = 3.2

@export_group("First Person")
@export var fp_eye_height: float = 1.42
@export var fp_mouse_sensitivity: float = 0.0023
@export var fp_pitch_min_deg: float = -62.0
@export var fp_pitch_max_deg: float = 55.0
@export var fp_fov_normal: float = 74.0
@export var fp_fov_aim: float = 60.0
@export var scoop_hold_interval: float = 0.24

var controls_enabled: bool = false
var is_aiming: bool = false
var is_first_person: bool = false
var facing_direction: Vector3 = Vector3.FORWARD
var aim_direction: Vector3 = Vector3.FORWARD

var _gameplay_camera: Camera3D = null
var _head_pivot: Node3D = null
var _fp_camera: Camera3D = null
var _fp_yaw: float = 0.0
var _fp_pitch: float = deg_to_rad(-6.0)
var _fp_bob_phase: float = 0.0
var _fp_viewmodel: FPViewModelScript = null
var _scoop_hold_timer: float = 0.0
var _snow_grid: Node = null
var _projectiles_root: Node = null
var _arena_bounds: Rect2 = Rect2(-16.5, -13.5, 33.0, 27.0)

var _visual_root: Node3D = null
var _model_root: Node3D = null
var _skeleton: Skeleton3D = null
var _anim_player: AnimationPlayer = null
var _weapon_socket: Node3D = null
var _hold_point: Marker3D = null
var _aim_indicator: Node3D = null
var _aim_shaft: MeshInstance3D = null
var _aim_head: MeshInstance3D = null
var _aim_dots: Array[MeshInstance3D] = []
var _contact_shadow: MeshInstance3D = null
var _hero_ring: MeshInstance3D = null
var _hero_fill_light: OmniLight3D = null
var _snowball: ParlorSnowballController = null
var _buff_controller: PlayerBuffControllerScript = null
var _winter_rush_particles: CPUParticles3D = null
var _winter_rush_active: bool = false
var _stun_halo: Node3D = null

var _oneshot_active: bool = false
var _frozen_toy_mode: bool = false
var _awakening_active: bool = false
var _awakening_time: float = 0.0
var _awakening_start_pos: Vector3 = Vector3.ZERO
var _awakening_forward: Vector3 = Vector3.FORWARD
var _hit_flash_timer: float = 0.0
var _stun_timer: float = 0.0
var _stun_duration_total: float = 0.0
var _stun_elapsed: float = 0.0
var _stun_knockback_velocity: Vector3 = Vector3.ZERO
var _last_reported_snow: float = -1.0


func _ready() -> void:
	_visual_root = get_node_or_null("VisualRoot") as Node3D
	_head_pivot = get_node_or_null("HeadPivot") as Node3D
	_fp_camera = get_node_or_null("HeadPivot/FirstPersonCamera") as Camera3D
	_weapon_socket = get_node_or_null("WeaponSocket") as Node3D
	_hold_point = get_node_or_null("SnowballHoldPoint") as Marker3D
	_aim_indicator = get_node_or_null("AimIndicator") as Node3D
	_snowball = get_node_or_null("SnowballController") as ParlorSnowballController

	if _fp_camera != null:
		_fp_camera.fov = fp_fov_normal
		_fp_camera.current = false

	if _weapon_socket != null:
		# Nutcracker starts without a sword; hands remain free for snowball mechanics
		_weapon_socket.visible = false

	_resolve_model_components()
	_build_grounding_visuals()
	_build_fp_hands_viewmodel()
	_build_aim_indicator()
	_connect_snowball_signals()
	set_aim_indicator_visible(false)


func setup(
	gameplay_camera: Camera3D,
	snow_grid: Node,
	projectiles_root: Node,
	bounds: Rect2 = Rect2(-16.5, -13.5, 33.0, 27.0)
) -> void:
	_gameplay_camera = gameplay_camera
	_snow_grid = snow_grid
	_projectiles_root = projectiles_root
	_arena_bounds = bounds
	if _snowball != null:
		_snowball.setup(_snow_grid, _projectiles_root, _arena_bounds)


func get_snowball_controller() -> ParlorSnowballController:
	return _snowball


func get_first_person_camera() -> Camera3D:
	return _fp_camera


func get_head_pivot() -> Node3D:
	return _head_pivot


func set_first_person_mode(enabled: bool) -> void:
	is_first_person = enabled
	if _visual_root != null:
		_visual_root.visible = not enabled
	if _snowball != null and _snowball.has_method("set_first_person_hold"):
		_snowball.set_first_person_hold(enabled)
	if enabled:
		_fp_yaw = atan2(-facing_direction.x, -facing_direction.z)
		_fp_pitch = clampf(_fp_pitch, deg_to_rad(fp_pitch_min_deg), deg_to_rad(fp_pitch_max_deg))
		_apply_fp_camera_orientation()
		if _fp_camera != null:
			_fp_camera.fov = fp_fov_normal
			_fp_camera.current = true
		if _gameplay_camera != null:
			_gameplay_camera.current = false
	else:
		if _fp_camera != null:
			_fp_camera.current = false
		if _gameplay_camera != null:
			_gameplay_camera.current = true
	_sync_fp_hands_visibility()
	_update_grounding_visuals()


func apply_mouse_look(delta_px: Vector2) -> void:
	_fp_yaw -= delta_px.x * fp_mouse_sensitivity
	_fp_pitch = clampf(
		_fp_pitch - delta_px.y * fp_mouse_sensitivity,
		deg_to_rad(fp_pitch_min_deg),
		deg_to_rad(fp_pitch_max_deg)
	)
	facing_direction = get_fp_forward_direction()
	aim_direction = facing_direction
	_apply_fp_camera_orientation()
	if _fp_viewmodel != null:
		_fp_viewmodel.add_look_input(delta_px)


func get_fp_forward_direction() -> Vector3:
	var fwd := Vector3(-sin(_fp_yaw), 0.0, -cos(_fp_yaw))
	return fwd.normalized() if fwd.length_squared() > 0.0001 else Vector3.FORWARD


func _apply_fp_camera_orientation() -> void:
	if _head_pivot != null:
		_head_pivot.rotation = Vector3(_fp_pitch, _fp_yaw, 0.0)
	if _visual_root != null:
		_visual_root.rotation.y = _fp_yaw


func get_animation_player() -> AnimationPlayer:
	return _anim_player


func get_available_animations() -> PackedStringArray:
	if _anim_player == null:
		return PackedStringArray()
	return _anim_player.get_animation_list()


func set_buff_controller(buff_controller: PlayerBuffControllerScript) -> void:
	if _buff_controller != null and is_instance_valid(_buff_controller):
		if _buff_controller.buffs_changed.is_connected(_on_buffs_changed):
			_buff_controller.buffs_changed.disconnect(_on_buffs_changed)
	_buff_controller = buff_controller
	if _buff_controller != null and is_instance_valid(_buff_controller):
		if not _buff_controller.buffs_changed.is_connected(_on_buffs_changed):
			_buff_controller.buffs_changed.connect(_on_buffs_changed)
	_on_buffs_changed()


func get_buff_controller() -> PlayerBuffControllerScript:
	return _buff_controller


func _on_buffs_changed() -> void:
	var has_rush := _buff_controller != null and is_instance_valid(_buff_controller) and _buff_controller.has_buff(PlayerBuffControllerScript.BuffType.WINTER_RUSH)
	var has_blizzard := _buff_controller != null and is_instance_valid(_buff_controller) and _buff_controller.has_unlimited_throwing_ammo()
	_winter_rush_active = has_rush

	if _snowball != null:
		_snowball.set_unlimited_throwing_ammo(has_blizzard)
	if _fp_viewmodel != null:
		_fp_viewmodel.set_unlimited_ammo(has_blizzard, get_snowball_count())
	if not has_throwable_snowball():
		is_aiming = false
		set_aim_indicator_visible(false)

	if _hero_ring != null and _hero_ring.mesh != null:
		var rmat := _hero_ring.mesh.surface_get_material(0) as StandardMaterial3D
		if rmat != null:
			rmat.albedo_color = Color("#83C9FF") if has_rush else Color(0.95, 0.80, 0.44, 0.34)
			if has_rush:
				rmat.albedo_color.a = 0.56
	if _winter_rush_particles != null:
		_winter_rush_particles.emitting = has_rush and controls_enabled and not _frozen_toy_mode and not _awakening_active


func get_current_speed_multiplier() -> float:
	var snow_mult := _snowball.get_speed_multiplier() if _snowball != null else 1.0
	var buff_mult := (
		_buff_controller.get_movement_speed_multiplier()
		if (_buff_controller != null and is_instance_valid(_buff_controller))
		else 1.0
	)
	return snow_mult * buff_mult


func get_current_move_speed() -> float:
	return base_move_speed * get_current_speed_multiplier()


func has_throwable_snowball() -> bool:
	return _snowball != null and _snowball.can_throw_any()


func get_held_snow_amount() -> float:
	if _snowball == null:
		return 0.0
	return _snowball.get_held_snow_amount()


func get_snowball_count() -> int:
	if _snowball == null:
		return 0
	return _snowball.get_snowball_count()


func get_max_snowballs() -> int:
	if _snowball == null:
		return 5
	return _snowball.get_max_snowballs()


func is_holding_snowball() -> bool:
	return _snowball != null and _snowball.is_holding()


func get_fp_hands_root() -> Node3D:
	return _fp_viewmodel


func get_fp_viewmodel() -> FPViewModelScript:
	return _fp_viewmodel


func set_controls_enabled(enabled: bool) -> void:
	controls_enabled = enabled
	if not enabled:
		is_aiming = false
		velocity = Vector3.ZERO
		set_aim_indicator_visible(false)
	if _winter_rush_particles != null:
		_winter_rush_particles.emitting = _winter_rush_active and controls_enabled and not _frozen_toy_mode and not _awakening_active
	_sync_fp_hands_visibility()


func set_frozen_toy_pose(frozen: bool) -> void:
	_frozen_toy_mode = frozen
	_awakening_active = false
	_clear_skeleton_overrides()
	if _anim_player != null:
		if frozen:
			if _anim_player.has_animation(&"idle"):
				_anim_player.play(&"idle", 0.0)
				_anim_player.seek(0.0, true)
			_anim_player.pause()
		else:
			_play_anim(&"idle", 0.15)


## Procedural fallback Awakening sequence using the Nutcracker's real Skeleton3D bones
## (nutcracker.glb does not include a dedicated "Awakening" clip).
## Sequence: subtle hand/finger twitch -> head rises -> arms stir -> looks around -> first step.
func start_awakening_sequence() -> void:
	_frozen_toy_mode = false
	_awakening_active = true
	_awakening_time = 0.0
	_awakening_start_pos = global_position if is_inside_tree() else position
	_awakening_forward = facing_direction.normalized() if facing_direction.length_squared() > 0.001 else Vector3.FORWARD
	if _anim_player != null:
		if _anim_player.has_animation(&"idle"):
			_anim_player.play(&"idle", 0.0)
			_anim_player.seek(0.0, true)
		_anim_player.pause()


func finish_awakening_sequence() -> void:
	_awakening_active = false
	_frozen_toy_mode = false
	_clear_skeleton_overrides()
	if _visual_root != null:
		_visual_root.position = Vector3.ZERO
	_play_anim(&"idle", 0.15)


## Fallback Hit reaction (nutcracker.glb does not include a dedicated "Hit" clip).
func play_hit_reaction() -> void:
	_hit_flash_timer = 0.28


func is_stunned() -> bool:
	return _stun_timer > 0.0


func get_stun_time_remaining() -> float:
	return maxf(0.0, _stun_timer)


func get_stun_duration() -> float:
	return maxf(0.0, _stun_duration_total)


## Stuns the Nutcracker for `duration` seconds (e.g. 3.0s from Rat King strike/charge).
## Cannot kill or damage the Nutcracker — strictly immobilizes and suspends combat actions
## until the stun timer expires.
func apply_boss_stun(duration: float = 3.0, source_pos: Vector3 = Vector3.INF) -> bool:
	if _frozen_toy_mode or _awakening_active or not controls_enabled:
		return false
	if is_stunned():
		return false
	var clamped_dur := maxf(0.1, duration)
	_stun_timer = clamped_dur
	_stun_duration_total = clamped_dur
	_stun_elapsed = 0.0
	is_aiming = false
	_scoop_hold_timer = 0.0
	set_aim_indicator_visible(false)
	velocity.x = 0.0
	velocity.z = 0.0

	if source_pos.is_finite():
		var cur_pos := global_position if is_inside_tree() else position
		var away := Vector3(cur_pos.x - source_pos.x, 0.0, cur_pos.z - source_pos.z)
		if away.length_squared() > 0.001:
			_stun_knockback_velocity = away.normalized() * boss_stun_knockback
		else:
			_stun_knockback_velocity = Vector3.BACK * (boss_stun_knockback * 0.6)
	else:
		_stun_knockback_velocity = Vector3.ZERO

	play_hit_reaction()
	if _stun_halo != null:
		_stun_halo.visible = not is_first_person
	if _anim_player != null and _anim_player.has_animation(&"idle"):
		_play_anim(&"idle", 0.08)
	stun_started.emit(clamped_dur)
	return true


func clear_stun(emit_end_signal: bool = false) -> void:
	var was_stunned := _stun_timer > 0.0
	_stun_timer = 0.0
	_stun_duration_total = 0.0
	_stun_elapsed = 0.0
	_stun_knockback_velocity = Vector3.ZERO
	if _stun_halo != null:
		_stun_halo.visible = false
	if _visual_root != null:
		_visual_root.rotation.z = 0.0
	if _head_pivot != null:
		_head_pivot.rotation.z = 0.0
	if was_stunned and emit_end_signal:
		stun_ended.emit()


## Deterministic stun step used by _physics_process and headless tests.
func step_stun(delta: float) -> void:
	if delta <= 0.0 or _stun_timer <= 0.0:
		return
	_stun_elapsed += delta
	_stun_timer = maxf(0.0, _stun_timer - delta)
	is_aiming = false
	_scoop_hold_timer = 0.0
	set_aim_indicator_visible(false)

	var frac_rem := clampf(_stun_timer / maxf(0.1, _stun_duration_total), 0.0, 1.0)
	var wobble := sin(_stun_elapsed * 9.0) * 0.045 * frac_rem
	if is_first_person:
		if _head_pivot != null:
			_head_pivot.rotation = Vector3(_fp_pitch, _fp_yaw, wobble)
		if _fp_camera != null:
			_fp_camera.fov = lerpf(_fp_camera.fov, fp_fov_normal, clampf(delta * 9.0, 0.0, 1.0))
	else:
		if _visual_root != null:
			_visual_root.rotation.z = wobble * 2.6
	if _stun_halo != null:
		_stun_halo.visible = not is_first_person
		_stun_halo.rotation.y += delta * 3.4

	if _stun_knockback_velocity.length_squared() > 0.01:
		velocity.x = _stun_knockback_velocity.x
		velocity.z = _stun_knockback_velocity.z
		_stun_knockback_velocity = _stun_knockback_velocity.move_toward(Vector3.ZERO, 18.0 * delta)
	else:
		velocity.x = lerpf(velocity.x, 0.0, clampf(deceleration * delta, 0.0, 1.0))
		velocity.z = lerpf(velocity.z, 0.0, clampf(deceleration * delta, 0.0, 1.0))

	if is_inside_tree():
		if is_on_floor():
			velocity.y = -0.25
		else:
			velocity.y -= gravity * delta
		move_and_slide()
		var pad := 0.55
		global_position.x = clampf(global_position.x, _arena_bounds.position.x + pad, _arena_bounds.end.x - pad)
		global_position.z = clampf(global_position.z, _arena_bounds.position.y + pad, _arena_bounds.end.y - pad)
		if global_position.y < 0.0:
			global_position.y = 0.0

	if _stun_timer <= 0.0:
		_stun_duration_total = 0.0
		_stun_elapsed = 0.0
		_stun_knockback_velocity = Vector3.ZERO
		if _stun_halo != null:
			_stun_halo.visible = false
		if _visual_root != null:
			_visual_root.rotation.z = 0.0
		if _head_pivot != null:
			_head_pivot.rotation = Vector3(_fp_pitch, _fp_yaw, 0.0)
		stun_ended.emit()


func place_at(world_pos: Vector3, face_dir: Vector3 = Vector3.FORWARD) -> void:
	var flat_pos := Vector3(world_pos.x, 0.0, world_pos.z)
	if is_inside_tree():
		global_position = flat_pos
	else:
		position = flat_pos
	velocity = Vector3.ZERO
	var flat_dir := Vector3(face_dir.x, 0.0, face_dir.z)
	facing_direction = flat_dir.normalized() if flat_dir.length_squared() > 0.001 else Vector3.FORWARD
	aim_direction = facing_direction
	_fp_yaw = atan2(-facing_direction.x, -facing_direction.z)
	_fp_pitch = deg_to_rad(-6.0)
	_apply_fp_camera_orientation()


func reset_for_gameplay(spawn_pos: Vector3, face_dir: Vector3 = Vector3(0.0, 0.0, 1.0)) -> void:
	_awakening_active = false
	_frozen_toy_mode = false
	_oneshot_active = false
	is_aiming = false
	_hit_flash_timer = 0.0
	_scoop_hold_timer = 0.0
	clear_stun(false)
	_clear_skeleton_overrides()
	_winter_rush_active = false
	if _winter_rush_particles != null:
		_winter_rush_particles.emitting = false
	if _snowball != null:
		_snowball.reset()
	if _fp_viewmodel != null:
		_fp_viewmodel.reset_viewmodel(0)
	place_at(spawn_pos, face_dir)
	set_aim_indicator_visible(false)
	_sync_fp_hands_visibility()
	_play_anim(&"idle", 0.05)


func _physics_process(delta: float) -> void:
	if _awakening_active:
		_step_awakening(delta)
		return

	if _hit_flash_timer > 0.0:
		_hit_flash_timer = maxf(0.0, _hit_flash_timer - delta)
		if _visual_root != null:
			_visual_root.rotation.x = sin(_hit_flash_timer * 28.0) * 0.18 * (_hit_flash_timer / 0.28)
		if _hit_flash_timer <= 0.0 and _visual_root != null:
			_visual_root.rotation.x = 0.0

	if _frozen_toy_mode:
		_update_grounding_visuals()
		return

	if not controls_enabled:
		if not is_on_floor():
			velocity.y -= gravity * delta
			move_and_slide()
		_update_grounding_visuals()
		return

	if is_stunned():
		step_stun(delta)
		if is_first_person:
			_step_fp_hands(0.0, delta)
		_update_grounding_visuals()
		return

	# 1. Read WASD input and transform into camera-relative XZ movement
	var input_2d := Input.get_vector(&"move_left", &"move_right", &"move_up", &"move_down")
	var move_dir := _fp_relative_dir(input_2d) if is_first_person else _camera_relative_dir(input_2d)
	var max_speed := get_current_move_speed()
	var target_vel := move_dir * max_speed

	var rate := acceleration if move_dir.length_squared() > 0.001 else deceleration
	var blend := clampf(rate * delta, 0.0, 1.0)
	velocity.x = lerpf(velocity.x, target_vel.x, blend)
	velocity.z = lerpf(velocity.z, target_vel.z, blend)

	if is_on_floor():
		velocity.y = -0.25
	else:
		velocity.y -= gravity * delta

	var prev_pos := global_position
	move_and_slide()

	# Safety clamp inside parlor boundaries (backup to CollisionGeometry)
	var pad := 0.55
	var clamped_x := clampf(global_position.x, _arena_bounds.position.x + pad, _arena_bounds.end.x - pad)
	var clamped_z := clampf(global_position.z, _arena_bounds.position.y + pad, _arena_bounds.end.y - pad)
	if clamped_x != global_position.x or clamped_z != global_position.z:
		global_position.x = clamped_x
		global_position.z = clamped_z
	if global_position.y < 0.0:
		global_position.y = 0.0

	var moved := Vector2(global_position.x - prev_pos.x, global_position.z - prev_pos.z).length()
	if moved > 0.001:
		moved_distance.emit(moved)

	# 2. Continuous scooping while holding E
	if Input.is_action_pressed(&"snowball_toggle"):
		_scoop_hold_timer += delta
		if _scoop_hold_timer >= scoop_hold_interval:
			_scoop_hold_timer = 0.0
			try_toggle_snowball(true)
	else:
		_scoop_hold_timer = 0.0

	# 3. Aiming (RMB hold) & direction
	var holding := has_throwable_snowball()
	is_aiming = holding and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)

	if is_first_person:
		facing_direction = get_fp_forward_direction()
		aim_direction = facing_direction
		_step_fp_camera_feel(moved, delta)
		_step_fp_hands(moved, delta)
	else:
		var cursor_dir := get_cursor_aim_direction()
		if cursor_dir.length_squared() > 0.001:
			aim_direction = cursor_dir

		# 3b. Rotate Nutcracker smoothly toward aim direction (when aiming) or movement direction
		var desired_face := facing_direction
		if is_aiming:
			desired_face = aim_direction
		elif move_dir.length_squared() > 0.01:
			desired_face = move_dir

		if desired_face.length_squared() > 0.001:
			facing_direction = facing_direction.slerp(desired_face.normalized(), clampf(rotation_speed * delta, 0.0, 1.0))
			facing_direction.y = 0.0
			if facing_direction.length_squared() > 0.0001:
				facing_direction = facing_direction.normalized()
			if _visual_root != null:
				var target_yaw := atan2(-facing_direction.x, -facing_direction.z)
				_visual_root.rotation.y = lerp_angle(_visual_root.rotation.y, target_yaw, clampf(rotation_speed * delta, 0.0, 1.0))

	# 4. Update handheld snowball world state & cooldowns
	if _snowball != null:
		_snowball.update_snowball(global_position, facing_direction, move_dir, moved, delta)

	# 5. Update floor aiming preview & contact shadow height
	_update_aim_indicator(holding)
	_update_grounding_visuals()

	# 6. Update Nutcracker locomotion / snow-push animation
	_update_animation_state()


func _unhandled_input(event: InputEvent) -> void:
	if not controls_enabled:
		return

	if is_first_person and event is InputEventMouseMotion:
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			apply_mouse_look((event as InputEventMouseMotion).relative)
			get_viewport().set_input_as_handled()
		return

	if is_stunned():
		return

	if event.is_action_pressed(&"snowball_toggle"):
		_scoop_hold_timer = 0.0
		try_toggle_snowball(false)
		get_viewport().set_input_as_handled()
	elif (
		(InputMap.has_action(&"repair_wall") and event.is_action_pressed(&"repair_wall"))
		or (event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo and ((event as InputEventKey).physical_keycode == KEY_R or (event as InputEventKey).keycode == KEY_R))
	):
		repair_wall_requested.emit()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and (mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_RIGHT):
			if is_first_person and DisplayServer.get_name() != "headless":
				var ds_desynced := (
					Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
					and DisplayServer.mouse_get_mode() != DisplayServer.MOUSE_MODE_CAPTURED
				)
				var needs_capture := Input.mouse_mode != Input.MOUSE_MODE_CAPTURED or ds_desynced
				if needs_capture:
					var vp := get_viewport()
					if vp != null:
						vp.gui_release_focus()
					var win := get_window()
					if win != null:
						win.grab_focus()
					if ds_desynced:
						Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
					Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
					if mb.button_index == MOUSE_BUTTON_LEFT:
						get_viewport().set_input_as_handled()
						return
			if mb.button_index == MOUSE_BUTTON_LEFT and has_throwable_snowball():
				try_launch_snowball()
				get_viewport().set_input_as_handled()


func try_toggle_snowball(silent_when_full: bool = false) -> bool:
	if _snowball == null or is_stunned():
		return false
	var prev_count := get_snowball_count()
	var ok := _snowball.pickup_snowball(global_position, facing_direction, silent_when_full)
	if ok:
		if _fp_viewmodel != null:
			_fp_viewmodel.trigger_pickup(get_snowball_count(), prev_count)
		_sync_fp_hands_visibility()
		if _anim_player != null and _anim_player.has_animation(&"gather_snow"):
			_play_anim(&"gather_snow", 0.08, true)
	return ok


func try_launch_snowball(direction_override: Vector3 = Vector3.ZERO) -> SnowballProjectile:
	if _snowball == null or is_stunned() or not _snowball.can_launch():
		return null

	var spawn_pos := _compute_throw_spawn_position()
	var launch_dir := direction_override
	if launch_dir.length_squared() < 0.001:
		if is_first_person:
			launch_dir = _compute_fp_throw_direction(spawn_pos)
		else:
			launch_dir = _compute_iso_throw_direction(spawn_pos)
	else:
		launch_dir = launch_dir.normalized()

	var flat_dir := Vector3(launch_dir.x, 0.0, launch_dir.z)
	if flat_dir.length_squared() > 0.001:
		facing_direction = flat_dir.normalized()
		aim_direction = facing_direction
		if not is_first_person and _visual_root != null:
			_visual_root.rotation.y = atan2(-facing_direction.x, -facing_direction.z)

	var proj := _snowball.launch(spawn_pos, launch_dir, true)
	if proj != null:
		if _fp_viewmodel != null:
			_fp_viewmodel.trigger_throw(get_snowball_count())
		_sync_fp_hands_visibility()
		if not has_throwable_snowball():
			is_aiming = false
			set_aim_indicator_visible(false)
		if _anim_player != null and _anim_player.has_animation(&"throw_snow"):
			_play_anim(&"throw_snow", 0.06, true)
	return proj


## Plays the wall repair / restoration gesture in both First-Person and Isometric modes.
## Strictly visual: snowball inventory is already updated atomically by CastleWallManager.
func play_repair_animation(wall_point: Vector3 = Vector3.INF) -> void:
	if wall_point.is_finite() and not is_first_person:
		var cur_pos := global_position if is_inside_tree() else position
		var to_w := Vector3(wall_point.x - cur_pos.x, 0.0, wall_point.z - cur_pos.z)
		if to_w.length_squared() > 0.001:
			facing_direction = to_w.normalized()
			if _visual_root != null:
				_visual_root.rotation.y = atan2(-facing_direction.x, -facing_direction.z)

	if _fp_viewmodel != null:
		_fp_viewmodel.trigger_repair(get_snowball_count())
	_sync_fp_hands_visibility()

	if not is_first_person:
		if _anim_player != null:
			if _anim_player.has_animation(&"gather_snow"):
				_play_anim(&"gather_snow", 0.06, true)
			elif _anim_player.has_animation(&"throw_snow"):
				_play_anim(&"throw_snow", 0.06, true)
		if _snow_grid != null and is_instance_valid(_snow_grid) and _snow_grid.has_method("spawn_snow_burst") and wall_point.is_finite():
			_snow_grid.call("spawn_snow_burst", Vector3(wall_point.x, 0.65, wall_point.z), 0.72)


func _compute_throw_spawn_position() -> Vector3:
	# Right hand is the active holding & throwing hand
	if is_first_person and _fp_camera != null and is_inside_tree():
		var cam_pos := _fp_camera.global_position
		var cam_fwd := -_fp_camera.global_basis.z
		var cam_right := _fp_camera.global_basis.x
		var cam_up := _fp_camera.global_basis.y
		return cam_pos + cam_fwd * 0.62 + cam_right * 0.14 - cam_up * 0.10
	var base_p := global_position if is_inside_tree() else position
	var fwd := facing_direction.normalized() if facing_direction.length_squared() > 0.001 else Vector3.FORWARD
	var right := Vector3(-fwd.z, 0.0, fwd.x).normalized()
	return Vector3(base_p.x, 1.02, base_p.z) + fwd * 0.52 + right * 0.14


func _compute_fp_throw_direction(spawn_pos: Vector3) -> Vector3:
	if _fp_camera == null or not is_inside_tree():
		return get_fp_forward_direction()
	var cam_origin := _fp_camera.global_position
	var cam_dir := -_fp_camera.global_basis.z.normalized()
	var target_point := cam_origin + cam_dir * 26.0

	if get_world_3d() != null:
		var space := get_world_3d().direct_space_state
		if space != null:
			# Raycast against World (Layer 1) + Enemies (Layer 3)
			var q := PhysicsRayQueryParameters3D.create(cam_origin, cam_origin + cam_dir * 32.0, 1 | 4)
			q.exclude = [get_rid()]
			var hit := space.intersect_ray(q)
			if not hit.is_empty():
				var hp: Vector3 = hit["position"]
				if cam_origin.distance_to(hp) >= 2.2:
					target_point = hp

	var to_target := target_point - spawn_pos
	return to_target.normalized() if to_target.length_squared() > 0.001 else cam_dir


func _compute_iso_throw_direction(spawn_pos: Vector3) -> Vector3:
	var cursor_dir := get_cursor_aim_direction()
	var flat := cursor_dir if cursor_dir.length_squared() > 0.001 else facing_direction
	flat = Vector3(flat.x, 0.0, flat.z).normalized()
	if not is_inside_tree():
		return flat
	var cam := _gameplay_camera if _gameplay_camera != null else get_viewport().get_camera_3d()
	if cam != null:
		var mouse_pos := get_viewport().get_mouse_position()
		var ray_origin := cam.project_ray_origin(mouse_pos)
		var ray_dir := cam.project_ray_normal(mouse_pos)
		var target_plane := Plane(Vector3.UP, 0.65)
		var hit: Variant = target_plane.intersects_ray(ray_origin, ray_dir)
		if hit != null:
			var hp: Vector3 = hit
			var delta_v := hp - spawn_pos
			if Vector2(delta_v.x, delta_v.z).length() >= 1.2:
				return delta_v.normalized()
	return (flat + Vector3(0.0, -0.04, 0.0)).normalized()


func get_cursor_aim_direction() -> Vector3:
	if not is_inside_tree():
		return facing_direction
	var cam := _gameplay_camera
	if cam == null:
		cam = get_viewport().get_camera_3d()
	if cam == null:
		return facing_direction

	var mouse_pos := get_viewport().get_mouse_position()
	var ray_origin := cam.project_ray_origin(mouse_pos)
	var ray_dir := cam.project_ray_normal(mouse_pos)
	var floor_plane := Plane(Vector3.UP, 0.0)
	var hit: Variant = floor_plane.intersects_ray(ray_origin, ray_dir)
	if hit == null:
		return facing_direction
	var hit_vec: Vector3 = hit
	var to_cursor := Vector3(hit_vec.x - global_position.x, 0.0, hit_vec.z - global_position.z)
	if to_cursor.length_squared() < 0.04:
		return facing_direction
	return to_cursor.normalized()


func _fp_relative_dir(input_2d: Vector2) -> Vector3:
	if input_2d.length_squared() <= 0.0001:
		return Vector3.ZERO
	var fwd := get_fp_forward_direction()
	var right := Vector3(-fwd.z, 0.0, fwd.x)
	# Input.get_vector returns y = -1 for W (move_up), +1 for S (move_down)
	var world_dir := right * input_2d.x - fwd * input_2d.y
	world_dir.y = 0.0
	return world_dir.normalized() if world_dir.length_squared() > 0.001 else Vector3.ZERO


func _step_fp_camera_feel(moved: float, delta: float) -> void:
	if _head_pivot != null:
		var speed_frac := clampf(Vector2(velocity.x, velocity.z).length() / maxf(1.0, base_move_speed), 0.0, 1.0)
		var aim_damp := 0.30 if is_aiming else 1.0
		if moved > 0.002:
			_fp_bob_phase = fmod(_fp_bob_phase + delta * lerpf(7.5, 11.2, speed_frac), TAU * 2.0)
		else:
			_fp_bob_phase = lerpf(_fp_bob_phase, 0.0, clampf(delta * 6.0, 0.0, 1.0))
		# Restrained head motion to prevent motion sickness & preserve crisp aiming
		var bob_y := sin(_fp_bob_phase) * 0.011 * speed_frac * aim_damp
		var bob_x := cos(_fp_bob_phase * 0.5) * 0.005 * speed_frac * aim_damp
		_head_pivot.position = Vector3(bob_x, fp_eye_height + bob_y, 0.0)
	if _fp_camera != null:
		var target_fov := fp_fov_aim if is_aiming else fp_fov_normal
		_fp_camera.fov = lerpf(_fp_camera.fov, target_fov, clampf(delta * 9.0, 0.0, 1.0))


func _camera_relative_dir(input_2d: Vector2) -> Vector3:
	if input_2d.length_squared() <= 0.0001:
		return Vector3.ZERO
	var cam := _gameplay_camera
	if cam == null and is_inside_tree():
		cam = get_viewport().get_camera_3d()
	if cam == null:
		return Vector3(input_2d.x, 0.0, input_2d.y).normalized()

	var cam_fwd := -cam.global_basis.z
	cam_fwd.y = 0.0
	cam_fwd = cam_fwd.normalized() if cam_fwd.length_squared() > 0.001 else Vector3.FORWARD

	var cam_right := cam.global_basis.x
	cam_right.y = 0.0
	cam_right = cam_right.normalized() if cam_right.length_squared() > 0.001 else Vector3.RIGHT

	# Note: Input.get_vector returns y = -1 for move_up (W) and +1 for move_down (S)
	var world_dir := cam_right * input_2d.x - cam_fwd * input_2d.y
	world_dir.y = 0.0
	return world_dir.normalized() if world_dir.length_squared() > 0.001 else Vector3.ZERO


func _update_animation_state() -> void:
	if _anim_player == null or _oneshot_active:
		return
	var horiz_speed := Vector2(velocity.x, velocity.z).length()
	var holding := has_throwable_snowball()

	if holding:
		# Use hold_snow as Snow_Push animation; modulate speed when rolling
		if _anim_player.has_animation(&"hold_snow"):
			_anim_player.speed_scale = 1.25 if horiz_speed > 0.3 else 0.55
			_play_anim(&"hold_snow", 0.14)
		elif horiz_speed > 0.3:
			_anim_player.speed_scale = 0.9
			_play_anim(&"walk", 0.14)
		else:
			_anim_player.speed_scale = 1.0
			_play_anim(&"idle", 0.14)
		return

	_anim_player.speed_scale = 1.0
	if horiz_speed > base_move_speed * 0.65:
		_play_anim(&"run", 0.14)
	elif horiz_speed > 0.25:
		_play_anim(&"walk", 0.14)
	else:
		_play_anim(&"idle", 0.16)


func _play_anim(anim_name: StringName, blend: float = 0.14, is_oneshot: bool = false) -> bool:
	if _anim_player == null or not _anim_player.has_animation(anim_name):
		return false
	if is_oneshot:
		_oneshot_active = true
		_anim_player.speed_scale = 1.15
		_anim_player.play(anim_name, blend)
		return true
	if _anim_player.current_animation != String(anim_name) or not _anim_player.is_playing():
		_anim_player.play(anim_name, blend)
	return true


func _on_anim_finished(_anim_name: StringName) -> void:
	_oneshot_active = false


func _resolve_model_components() -> void:
	if _visual_root == null:
		return
	_model_root = _visual_root.get_node_or_null("NutcrackerModel") as Node3D
	if _model_root == null:
		return
	_skeleton = _model_root.find_child("Skeleton3D", true, false) as Skeleton3D
	_anim_player = _model_root.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if _anim_player != null:
		# Ensure looping flags on locomotion/hold clips
		for loop_name in [&"idle", &"walk", &"run", &"hold_snow"]:
			if _anim_player.has_animation(loop_name):
				var anim := _anim_player.get_animation(loop_name)
				if anim != null:
					anim.loop_mode = Animation.LOOP_LINEAR
		if not _anim_player.animation_finished.is_connected(_on_anim_finished):
			_anim_player.animation_finished.connect(_on_anim_finished)
		_play_anim(&"idle", 0.0)
	# Subtle warm rim lighting so the Nutcracker reads crisply on snow and wood without looking artificially lit
	VisualPolish.polish_character_materials(_model_root, 0.38, 0.36, Color(1.06, 1.04, 1.02, 1.0))


func _build_grounding_visuals() -> void:
	if _contact_shadow == null:
		_contact_shadow = VisualPolish.create_contact_shadow(0.76, 0.56, Color(0.045, 0.045, 0.065, 1.0), "NutcrackerContactShadow")
		add_child(_contact_shadow)
	if _hero_ring == null:
		_hero_ring = VisualPolish.create_hero_underfoot_ring(0.72, 0.34, Color(0.95, 0.80, 0.44, 1.0))
		_hero_ring.visible = false
		add_child(_hero_ring)
	if _winter_rush_particles == null:
		var flake := SphereMesh.new()
		flake.radius = 0.028
		flake.height = 0.056
		flake.radial_segments = 6
		flake.rings = 3
		var fmat := StandardMaterial3D.new()
		fmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		fmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		fmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		fmat.albedo_color = Color(0.514, 0.788, 1.0, 0.78)
		flake.material = fmat

		_winter_rush_particles = CPUParticles3D.new()
		_winter_rush_particles.name = "WinterRushFootParticles"
		_winter_rush_particles.local_coords = false
		_winter_rush_particles.emitting = false
		_winter_rush_particles.amount = 14
		_winter_rush_particles.lifetime = 0.55
		_winter_rush_particles.mesh = flake
		_winter_rush_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
		_winter_rush_particles.emission_ring_axis = Vector3.UP
		_winter_rush_particles.emission_ring_radius = 0.42
		_winter_rush_particles.emission_ring_inner_radius = 0.14
		_winter_rush_particles.emission_ring_height = 0.14
		_winter_rush_particles.direction = Vector3(0.0, 0.45, 0.0)
		_winter_rush_particles.spread = 65.0
		_winter_rush_particles.gravity = Vector3(0.0, 0.35, 0.0)
		_winter_rush_particles.initial_velocity_min = 0.28
		_winter_rush_particles.initial_velocity_max = 0.72
		_winter_rush_particles.scale_amount_min = 0.5
		_winter_rush_particles.scale_amount_max = 1.15
		_winter_rush_particles.position = Vector3(0.0, 0.16, 0.0)
		_winter_rush_particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_winter_rush_particles)
	if _stun_halo == null:
		_stun_halo = Node3D.new()
		_stun_halo.name = "NutcrackerStunHalo"
		_stun_halo.position = Vector3(0.0, 1.82, 0.0)
		_stun_halo.visible = false
		var halo_mat := StandardMaterial3D.new()
		halo_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		halo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		halo_mat.albedo_color = Color(1.0, 0.86, 0.28, 0.92)
		var ring_mesh := TorusMesh.new()
		ring_mesh.inner_radius = 0.28
		ring_mesh.outer_radius = 0.36
		ring_mesh.rings = 18
		ring_mesh.ring_segments = 6
		ring_mesh.material = halo_mat
		var ring_inst := MeshInstance3D.new()
		ring_inst.mesh = ring_mesh
		ring_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_stun_halo.add_child(ring_inst)
		for i in range(3):
			var angle := float(i) * TAU / 3.0
			var star_mesh := SphereMesh.new()
			star_mesh.radius = 0.065
			star_mesh.height = 0.13
			star_mesh.material = halo_mat
			var star := MeshInstance3D.new()
			star.mesh = star_mesh
			star.position = Vector3(cos(angle) * 0.34, 0.04, sin(angle) * 0.34)
			star.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_stun_halo.add_child(star)
		add_child(_stun_halo)


func _update_grounding_visuals() -> void:
	var surf_y := 0.018
	if _snow_grid != null and is_instance_valid(_snow_grid) and _snow_grid.has_method("get_snow_visual_height"):
		var pos := global_position if is_inside_tree() else position
		surf_y = float(_snow_grid.call("get_snow_visual_height", pos)) + 0.018
	if _contact_shadow != null:
		_contact_shadow.position.y = surf_y
	var gameplay_vis := controls_enabled and not _frozen_toy_mode and not _awakening_active and not is_first_person
	if _hero_ring != null:
		_hero_ring.visible = gameplay_vis
		_hero_ring.position.y = surf_y + 0.004
	if _hero_fill_light != null:
		_hero_fill_light.visible = gameplay_vis
	if _contact_shadow != null:
		_contact_shadow.visible = not is_first_person
	if _stun_halo != null:
		_stun_halo.visible = is_stunned() and not is_first_person
	if _winter_rush_particles != null:
		var rush_vis := _winter_rush_active and controls_enabled and not _frozen_toy_mode and not _awakening_active
		var moving := Vector2(velocity.x, velocity.z).length() > 0.35
		_winter_rush_particles.emitting = rush_vis and (moving or not is_first_person)
		_winter_rush_particles.position.y = surf_y + 0.12


func _step_awakening(delta: float) -> void:
	_awakening_time += delta
	var t := _awakening_time

	if _skeleton != null:
		# 0.0 - 1.2s: subtle hand/finger twitch
		var twitch := sin(t * 14.0) * clampf(1.0 - absf(t - 0.8) / 0.8, 0.0, 1.0) * 0.22
		_set_bone_rot_offset("hand.R", Vector3(twitch, 0.0, twitch * 0.5))
		_set_bone_rot_offset("hand.L", Vector3(-twitch * 0.8, 0.0, 0.0))

		# 0.8 - 2.6s: head slowly rises from bowed toy pose
		var head_rise := smoothstep(0.6, 2.3, t)
		var head_pitch := lerpf(0.32, 0.0, head_rise)
		# 2.5 - 4.4s: looks around curiously (left -> right -> center)
		var look_yaw := 0.0
		if t > 2.3 and t < 4.6:
			var lt := (t - 2.3) / 2.3
			look_yaw = sin(lt * TAU) * 0.52
		_set_bone_rot_offset("head", Vector3(head_pitch, look_yaw, 0.0))

		# 1.6 - 3.6s: arms stir & lift slightly as wooden joints come alive
		var arm_wake := sin(clampf((t - 1.4) / 2.2, 0.0, 1.0) * PI)
		_set_bone_rot_offset("upper_arm.L", Vector3(-0.35 * arm_wake, 0.0, 0.22 * arm_wake))
		_set_bone_rot_offset("upper_arm.R", Vector3(-0.35 * arm_wake, 0.0, -0.22 * arm_wake))
		_set_bone_rot_offset("forearm.L", Vector3(-0.42 * arm_wake, 0.0, 0.0))
		_set_bone_rot_offset("forearm.R", Vector3(-0.42 * arm_wake, 0.0, 0.0))

	# 4.2 - 5.4s: takes his first step forward using real walk clip
	if t >= 4.2 and t < 5.4:
		_clear_skeleton_overrides()
		if _anim_player != null and _anim_player.has_animation(&"walk"):
			_anim_player.speed_scale = 0.72
			if _anim_player.current_animation != "walk" or not _anim_player.is_playing():
				_anim_player.play(&"walk", 0.2)
		var step_frac := clampf((t - 4.2) / 1.2, 0.0, 1.0)
		var target := _awakening_start_pos + _awakening_forward * (0.85 * step_frac)
		global_position = Vector3(target.x, 0.0, target.z)
	elif t >= 5.4:
		finish_awakening_sequence()


func _set_bone_rot_offset(bone_name: String, euler_offset: Vector3) -> void:
	if _skeleton == null:
		return
	var idx := _skeleton.find_bone(bone_name)
	if idx < 0:
		return
	var rest_rot := _skeleton.get_bone_rest(idx).basis.get_rotation_quaternion()
	var offset_q := Quaternion.from_euler(euler_offset)
	_skeleton.set_bone_pose_rotation(idx, rest_rot * offset_q)


func _clear_skeleton_overrides() -> void:
	if _skeleton == null:
		return
	_skeleton.reset_bone_poses()


func _build_aim_indicator() -> void:
	if _aim_indicator == null:
		_aim_indicator = Node3D.new()
		_aim_indicator.name = "AimIndicator"
		add_child(_aim_indicator)

	if _aim_shaft != null:
		return

	var gold_mat := StandardMaterial3D.new()
	gold_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gold_mat.albedo_color = Color(0.95, 0.76, 0.24, 0.92)
	gold_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gold_mat.no_depth_test = false

	var outline_mat := StandardMaterial3D.new()
	outline_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	outline_mat.albedo_color = Color(0.11, 0.16, 0.28, 0.88)
	outline_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	# Dark contrast backing strip so the golden arrow reads clearly on white snow AND dark wood
	var shaft_mesh := BoxMesh.new()
	shaft_mesh.size = Vector3(0.24, 0.03, 1.0)
	shaft_mesh.material = gold_mat
	_aim_shaft = MeshInstance3D.new()
	_aim_shaft.name = "AimShaft"
	_aim_shaft.mesh = shaft_mesh
	_aim_shaft.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_aim_indicator.add_child(_aim_shaft)

	var head_mesh := PrismMesh.new()
	head_mesh.size = Vector3(0.75, 0.85, 0.05)
	head_mesh.material = gold_mat
	_aim_head = MeshInstance3D.new()
	_aim_head.name = "AimHead"
	_aim_head.mesh = head_mesh
	_aim_head.rotation = Vector3(-PI * 0.5, 0.0, 0.0)
	_aim_head.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_aim_indicator.add_child(_aim_head)

	# Contrast trajectory dots
	_aim_dots.clear()
	for i in range(6):
		var dot_mesh := CylinderMesh.new()
		dot_mesh.top_radius = 0.16
		dot_mesh.bottom_radius = 0.16
		dot_mesh.height = 0.04
		dot_mesh.material = outline_mat if i % 2 == 0 else gold_mat
		var dot := MeshInstance3D.new()
		dot.name = "AimDot_%d" % i
		dot.mesh = dot_mesh
		dot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_aim_indicator.add_child(dot)
		_aim_dots.append(dot)


func set_aim_indicator_visible(vis: bool) -> void:
	if _aim_indicator != null:
		_aim_indicator.visible = vis


func _update_aim_indicator(holding: bool) -> void:
	if _aim_indicator == null:
		return
	if not holding or not controls_enabled or (is_first_person and not is_aiming):
		_aim_indicator.visible = false
		return

	_aim_indicator.visible = true
	var dir := aim_direction if (is_aiming and aim_direction.length_squared() > 0.001) else facing_direction
	dir = Vector3(dir.x, 0.0, dir.z).normalized()
	_aim_indicator.rotation = Vector3(0.0, atan2(-dir.x, -dir.z), 0.0)

	var length := aim_preview_length if is_aiming else passive_preview_length
	var start_z := -1.25 - (_snowball.get_current_radius() if _snowball != null else 0.3)

	if _aim_shaft != null:
		_aim_shaft.scale = Vector3(1.15 if is_aiming else 0.72, 1.0, length)
		_aim_shaft.position = Vector3(0.0, 0.24, start_z - length * 0.5)
	if _aim_head != null:
		_aim_head.scale = Vector3.ONE * (1.15 if is_aiming else 0.8)
		_aim_head.position = Vector3(0.0, 0.26, start_z - length - 0.35)
	for i in range(_aim_dots.size()):
		var dot := _aim_dots[i]
		dot.visible = is_aiming
		if is_aiming:
			var frac := float(i + 1) / float(_aim_dots.size() + 1)
			dot.position = Vector3(0.0, 0.26, start_z - length * frac)


func _connect_snowball_signals() -> void:
	if _snowball == null:
		return
	if not _snowball.snowball_created.is_connected(_on_sb_created):
		_snowball.snowball_created.connect(_on_sb_created)
	if not _snowball.snowball_changed.is_connected(_on_sb_changed):
		_snowball.snowball_changed.connect(_on_sb_changed)
	if not _snowball.snowball_launched.is_connected(_on_sb_launched):
		_snowball.snowball_launched.connect(_on_sb_launched)
	if not _snowball.snowball_feedback.is_connected(_on_sb_feedback):
		_snowball.snowball_feedback.connect(_on_sb_feedback)


func _on_sb_created(initial_amount: float) -> void:
	snowball_created.emit(initial_amount)


func _on_sb_changed(count: int, max_cap: int, sb_state: int, speed_mult: float) -> void:
	_sync_fp_hands_visibility()
	snowball_updated.emit(float(count), float(max_cap), speed_mult, sb_state == ParlorSnowballControllerScript.SnowballState.HOLDING)


func _build_fp_hands_viewmodel() -> void:
	if _fp_camera == null or _fp_viewmodel != null:
		return

	_fp_viewmodel = _fp_camera.get_node_or_null("ViewModelRoot") as FPViewModelScript
	if _fp_viewmodel == null:
		_fp_viewmodel = FPViewModelScene.instantiate() as FPViewModelScript
		_fp_viewmodel.name = "ViewModelRoot"
		_fp_camera.add_child(_fp_viewmodel)
	_fp_viewmodel.ensure_initialized()
	if not _fp_viewmodel.audio_cue.is_connected(_on_vm_audio_cue):
		_fp_viewmodel.audio_cue.connect(_on_vm_audio_cue)


func _on_vm_audio_cue(cue_name: StringName) -> void:
	viewmodel_audio_cue.emit(cue_name)


func _sync_fp_hands_visibility() -> void:
	if _fp_viewmodel == null:
		return
	var show_vm := is_first_person and controls_enabled and not _frozen_toy_mode and not _awakening_active
	_fp_viewmodel.set_active(show_vm, get_snowball_count())


func _step_fp_hands(_moved: float, delta: float) -> void:
	if _fp_viewmodel == null:
		return
	_sync_fp_hands_visibility()
	if not _fp_viewmodel.visible:
		return
	var horiz_speed := Vector2(velocity.x, velocity.z).length()
	_fp_viewmodel.step_viewmodel(
		delta,
		horiz_speed,
		get_current_move_speed(),
		is_aiming,
		get_snowball_count(),
		_fp_camera,
		get_rid()
	)


func _on_sb_launched(proj: Node3D, amount: float) -> void:
	snowball_launched.emit(proj, amount)


func _on_sb_feedback(msg_key: StringName) -> void:
	snowball_feedback.emit(msg_key)
