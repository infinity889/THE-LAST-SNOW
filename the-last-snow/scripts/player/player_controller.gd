class_name PlayerController
extends CharacterBody3D

const GameConfigScript := preload("res://scripts/data/game_config.gd")
const DamageableScript := preload("res://scripts/core/damageable.gd")
const SnowGridScript := preload("res://scripts/snow/snow_grid.gd")
const SnowballControllerScript := preload("res://scripts/snow/snowball_controller.gd")

const SPAWN_POSITION := Vector3(0.0, 0.0, 2.4)
const SWORD_RANGE := 2.8
const SWORD_HALF_ANGLE_DEG := 55.0
const SWORD_COOLDOWN := 0.55
const SWORD_DAMAGE := 1.0
const ICE_DAMP_RATE := 4.0
const NORMAL_DAMP_RATE := 22.0
const NORMAL_ACCEL_RATE := 18.0
const ICE_ACCEL_RATE := 5.5
const MOUSE_SENSITIVITY := 0.0024
const PITCH_MIN_DEG := -65.0
const PITCH_MAX_DEG := 55.0

signal sword_swung(hits: int)
signal player_moved(distance: float)

@export var config: Resource
@export var snow_grid_path: NodePath
@export var projectiles_root_path: NodePath
@export var game_manager_path: NodePath
@export var snow_globe_path: NodePath
@export var camera_path: NodePath

var build_mode_active: bool = false
var sword_unlocked: bool = false
var facing_direction: Vector3 = Vector3.FORWARD

var _snow_grid: Node = null
var _projectiles_root: Node = null
var _game_manager: Node = null
var _head_pivot: Node3D = null
var _camera: Camera3D = null
var _snowball: Node3D = null
var _visual_root: Node3D = null
var _anim_player: AnimationPlayer = null
var _sword_visual: Node3D = null
var _sword_rest_rot: Vector3 = Vector3.ZERO
var _oneshot_anim_active: bool = false

var _sword_cooldown_left: float = 0.0
var _sword_swing_fx_left: float = 0.0


func _ready() -> void:
	if config == null:
		config = GameConfigScript.new()

	_head_pivot = get_node_or_null("HeadPivot")
	_visual_root = get_node_or_null("Visuals")
	if _visual_root != null:
		_visual_root.visible = false # First-person mode hides own body mesh
		var found_anim := _visual_root.find_child("AnimationPlayer", true, false)
		if found_anim is AnimationPlayer:
			_anim_player = found_anim as AnimationPlayer
			if not _anim_player.animation_finished.is_connected(_on_animation_finished):
				_anim_player.animation_finished.connect(_on_animation_finished)
			play_animation(&"idle", 0.0)

	var fp_cam := get_node_or_null("HeadPivot/FirstPersonCamera")
	if fp_cam is Camera3D:
		_camera = fp_cam as Camera3D
		_camera.current = true
		_sword_visual = _camera.get_node_or_null("ViewmodelSword")
		if _sword_visual != null:
			_sword_rest_rot = _sword_visual.rotation

	_snowball = get_node_or_null("SnowballController")
	if _snowball == null:
		_snowball = SnowballControllerScript.new()
		_snowball.name = "SnowballController"
		add_child(_snowball)
	_snowball.top_level = true

	if _snow_grid == null and not snow_grid_path.is_empty():
		_snow_grid = get_node_or_null(snow_grid_path)
	if _projectiles_root == null and not projectiles_root_path.is_empty():
		_projectiles_root = get_node_or_null(projectiles_root_path)
	if _game_manager == null and not game_manager_path.is_empty():
		_game_manager = get_node_or_null(game_manager_path)

	_snowball.call("setup", _snow_grid, _projectiles_root, config)
	_connect_bridges()
	_sync_sword_visual()
	facing_direction = get_aim_direction()


func setup(
	snow_grid: Node,
	projectiles_root: Node,
	game_manager: Node,
	cfg: Resource = null,
	camera: Camera3D = null
) -> void:
	_snow_grid = snow_grid
	_projectiles_root = projectiles_root
	_game_manager = game_manager
	if camera != null:
		_camera = camera
	if cfg != null:
		config = cfg
	elif config == null:
		config = GameConfigScript.new()

	if _snowball != null:
		_snowball.call("setup", _snow_grid, _projectiles_root, config)
	_connect_bridges()


func get_first_person_camera() -> Camera3D:
	return _camera


func get_snowball_controller() -> Node3D:
	return _snowball


func get_animation_player() -> AnimationPlayer:
	return _anim_player


func play_animation(anim_name: StringName, blend: float = 0.15, is_oneshot: bool = false) -> bool:
	if _anim_player == null or not _anim_player.has_animation(anim_name):
		return false
	if is_oneshot:
		_oneshot_anim_active = true
		_anim_player.play(anim_name, blend)
		return true
	if _anim_player.current_animation != String(anim_name) or not _anim_player.is_playing():
		_anim_player.play(anim_name, blend)
	return true


func _on_animation_finished(_anim_name: StringName) -> void:
	_oneshot_anim_active = false


func _update_locomotion_animation() -> void:
	if _anim_player == null or _oneshot_anim_active:
		return
	var speed := Vector2(velocity.x, velocity.z).length()
	if speed > 3.6:
		play_animation(&"run", 0.15)
	elif speed > 0.25:
		play_animation(&"walk", 0.15)
	elif get_carried_mass() > 0.001:
		play_animation(&"hold_snow", 0.15)
	else:
		play_animation(&"idle", 0.15)


func get_carried_mass() -> float:
	if _snowball == null:
		return 0.0
	return float(_snowball.call("get_carried_mass"))


func get_total_recoverable_snow() -> float:
	if _snowball == null:
		return 0.0
	return float(_snowball.call("get_total_recoverable_snow"))


func get_current_move_speed() -> float:
	if config == null:
		config = GameConfigScript.new()
	var base_speed := float(config.get("player_base_speed"))
	var carried := get_carried_mass()
	if carried <= 0.001:
		return base_speed
	return SnowballControllerScript.compute_player_speed(base_speed, carried)


func get_aim_direction() -> Vector3:
	var yaw_basis := Basis(Vector3.UP, rotation.y)
	var fwd := -yaw_basis.z
	fwd.y = 0.0
	return fwd.normalized() if fwd.length_squared() > 0.0001 else Vector3.FORWARD


func apply_mouse_look(delta_px: Vector2) -> void:
	rotation.y -= delta_px.x * MOUSE_SENSITIVITY
	if _head_pivot != null:
		var next_pitch := _head_pivot.rotation.x - delta_px.y * MOUSE_SENSITIVITY
		_head_pivot.rotation.x = clampf(
			next_pitch,
			deg_to_rad(PITCH_MIN_DEG),
			deg_to_rad(PITCH_MAX_DEG)
		)
	facing_direction = get_aim_direction()


func unlock_sword(unlocked: bool) -> void:
	sword_unlocked = unlocked
	_sync_sword_visual()


func reset_to_spawn() -> void:
	position = SPAWN_POSITION
	rotation = Vector3.ZERO
	if _head_pivot != null:
		_head_pivot.rotation = Vector3(deg_to_rad(-8.0), 0.0, 0.0)
	velocity = Vector3.ZERO
	facing_direction = Vector3.FORWARD
	build_mode_active = false
	sword_unlocked = false
	_sword_cooldown_left = 0.0
	_sword_swing_fx_left = 0.0
	if _snowball != null:
		_snowball.call("reset")
	_sync_sword_visual()


func step_cooldowns(delta: float) -> void:
	if delta <= 0.0:
		return
	if _sword_cooldown_left > 0.0:
		_sword_cooldown_left = maxf(0.0, _sword_cooldown_left - delta)
	if _sword_swing_fx_left > 0.0:
		_sword_swing_fx_left = maxf(0.0, _sword_swing_fx_left - delta)
		if _sword_visual != null:
			var t := 1.0 - (_sword_swing_fx_left / 0.2)
			var swing_offset := sin(clampf(t, 0.0, 1.0) * PI)
			_sword_visual.rotation = _sword_rest_rot + Vector3(-0.65 * swing_offset, 0.85 * swing_offset, 0.35 * swing_offset)
			if _sword_swing_fx_left <= 0.0:
				_sword_visual.rotation = _sword_rest_rot


func step_velocity(input_dir_2d: Vector2, delta: float) -> void:
	if delta <= 0.0:
		return
	var move_speed := get_current_move_speed()
	var yaw_basis := Basis(Vector3.UP, rotation.y)
	var desired := (yaw_basis.x * input_dir_2d.x) + (yaw_basis.z * input_dir_2d.y)
	desired.y = 0.0
	if desired.length_squared() > 1.0:
		desired = desired.normalized()
	var target_vel := desired * move_speed

	var on_ice := false
	if _snow_grid != null and is_instance_valid(_snow_grid):
		var pos := global_position if is_inside_tree() else position
		on_ice = int(_snow_grid.call("get_surface_at", pos)) == SnowGridScript.SurfaceType.ICE

	var has_input := desired.length_squared() > 0.001
	var rate: float
	if on_ice:
		rate = ICE_ACCEL_RATE if has_input else ICE_DAMP_RATE
	else:
		rate = NORMAL_ACCEL_RATE if has_input else NORMAL_DAMP_RATE

	var mass_weight := 1.0 / (1.0 + get_carried_mass() * 0.008)
	var blend := clampf(rate * mass_weight * delta, 0.0, 1.0)
	velocity.x = lerpf(velocity.x, target_vel.x, blend)
	velocity.z = lerpf(velocity.z, target_vel.z, blend)
	velocity.y = 0.0
	facing_direction = get_aim_direction()


func try_primary_action(aim_dir: Vector3) -> bool:
	if build_mode_active:
		return false
	if _game_manager != null and not bool(_game_manager.call("is_gameplay_active")):
		return false

	if _snowball != null and int(_snowball.get("state")) == SnowballControllerScript.BallState.ROLLING:
		var origin := global_position if is_inside_tree() else position
		var proj: Node3D = _snowball.call("launch", origin, aim_dir)
		if proj != null:
			play_animation(&"throw_snow", 0.08, true)
		return proj != null

	if sword_unlocked:
		return try_sword_strike(aim_dir) > 0

	return false


func try_sword_strike(aim_dir: Vector3) -> int:
	if not sword_unlocked or build_mode_active or _sword_cooldown_left > 0.0:
		return 0
	if _snowball != null and int(_snowball.get("state")) == SnowballControllerScript.BallState.ROLLING:
		return 0

	var dir := Vector3(aim_dir.x, 0.0, aim_dir.z)
	dir = dir.normalized() if dir.length_squared() > 0.0001 else get_aim_direction()

	_sword_cooldown_left = SWORD_COOLDOWN
	_sword_swing_fx_left = 0.2

	var hits := 0
	if is_inside_tree():
		var origin := global_position
		var cos_limit := cos(deg_to_rad(SWORD_HALF_ANGLE_DEG))
		for node in get_tree().get_nodes_in_group(DamageableScript.GROUP_DAMAGEABLE):
			if not is_instance_valid(node) or not (node is Node3D):
				continue
			if not DamageableScript.is_damageable(node):
				continue
			var n3 := node as Node3D
			var to_target := Vector3(n3.global_position.x - origin.x, 0.0, n3.global_position.z - origin.z)
			var dist := to_target.length()
			if dist > SWORD_RANGE or dist < 0.001:
				continue
			if dir.dot(to_target / dist) >= cos_limit:
				if bool(n3.call("apply_sword_hit", SWORD_DAMAGE)):
					hits += 1

	sword_swung.emit(hits)
	return hits


func _physics_process(delta: float) -> void:
	step_cooldowns(delta)

	if _game_manager != null and not bool(_game_manager.call("is_gameplay_active")):
		velocity = Vector3.ZERO
		return

	var input_vec := Input.get_vector(&"move_left", &"move_right", &"move_up", &"move_down")
	step_velocity(input_vec, delta)

	var prev_pos := global_position
	move_and_slide()
	global_position.y = 0.0

	var moved := Vector2(global_position.x - prev_pos.x, global_position.z - prev_pos.z).length()
	if moved > 0.001:
		player_moved.emit(moved)

	if _snowball != null:
		_snowball.call("step_rolling_collection", global_position, get_aim_direction(), moved, delta)

	_update_locomotion_animation()


func _unhandled_input(event: InputEvent) -> void:
	if _game_manager != null and not bool(_game_manager.call("is_gameplay_active")):
		return

	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		apply_mouse_look((event as InputEventMouseMotion).relative)
		return

	if event.is_action_pressed(&"snowball_toggle") and _snowball != null:
		_snowball.call("toggle_snowball", global_position, get_aim_direction())
	elif event.is_action_pressed(&"primary_action"):
		if DisplayServer.get_name() != "headless" and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			return
		if not build_mode_active:
			try_primary_action(get_aim_direction())


func _sync_sword_visual() -> void:
	if _sword_visual != null:
		_sword_visual.visible = sword_unlocked


func _sync_mouse_capture_for_state() -> void:
	if DisplayServer.get_name() == "headless":
		return
	if _game_manager != null and bool(_game_manager.call("is_gameplay_active")):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	else:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _connect_bridges() -> void:
	if _snowball != null and _game_manager != null:
		if not _snowball.is_connected("mass_changed", _on_snowball_mass_changed):
			_snowball.connect("mass_changed", _on_snowball_mass_changed)
	if _game_manager != null:
		if not _game_manager.is_connected("state_changed", _on_game_state_changed):
			_game_manager.connect("state_changed", _on_game_state_changed)
	if not snow_globe_path.is_empty():
		var sg := get_node_or_null(snow_globe_path)
		if sg != null:
			sg.set("external_recoverable_snow_provider", Callable(self, "get_total_recoverable_snow"))


func _on_game_state_changed(_prev: int, _new_state: int) -> void:
	_sync_mouse_capture_for_state()


func _on_snowball_mass_changed(current: float, maximum: float) -> void:
	if _game_manager != null and is_instance_valid(_game_manager):
		_game_manager.emit_signal("snow_mass_changed", current, maximum)
