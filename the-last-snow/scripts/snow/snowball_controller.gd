class_name SnowballController
extends Node3D

const GameConfigScript := preload("res://scripts/data/game_config.gd")
const SnowProjectileScene := preload("res://scenes/snow/snow_projectile.tscn")

enum BallState {
	NONE,
	ROLLING,
	DROPPED,
}

const PICKUP_RADIUS := 2.2
const COLLECT_TICK_INTERVAL := 0.08
const EPSILON := 0.001

signal mass_changed(current: float, maximum: float)
signal state_changed(new_state: BallState)
signal projectile_launched(projectile: Node3D, mass: float)

@export var config: Resource

var state: BallState = BallState.NONE
var mass: float = 0.0
var dropped_position: Vector3 = Vector3.ZERO

var _snow_grid: Node = null
var _projectiles_root: Node = null
var _collect_accum: float = 0.0
var _moved_accum: float = 0.0
var _ball_visual: MeshInstance3D = null


static func compute_player_speed(base_speed: float, ball_mass: float) -> float:
	var clamped := clampf(ball_mass, 0.0, 100.0)
	return base_speed / (1.0 + clamped * 0.014)


static func compute_ball_diameter(ball_mass: float) -> float:
	var clamped := clampf(ball_mass, 0.0, 100.0)
	return 0.35 + 1.65 * sqrt(clamped / 100.0)


static func compute_launch_damage(ball_mass: float) -> float:
	return roundf(clampf(ball_mass, 0.0, 100.0) * 1.5)


func _ready() -> void:
	if config == null:
		config = GameConfigScript.new()
	add_to_group(&"meltable")
	_ensure_visual()
	_sync_visual(Vector3.ZERO, Vector3.FORWARD, 0.0)


func setup(snow_grid: Node, projectiles_root: Node, cfg: Resource = null) -> void:
	_snow_grid = snow_grid
	_projectiles_root = projectiles_root
	if cfg != null:
		config = cfg
	elif config == null:
		config = GameConfigScript.new()
	if not is_in_group(&"meltable"):
		add_to_group(&"meltable")


func toggle_snowball(hero_pos: Vector3, hero_forward: Vector3) -> void:
	var dir := _flat_dir(hero_forward)
	match state:
		BallState.NONE:
			mass = 0.0
			_set_state(BallState.ROLLING)
			_sync_visual(hero_pos, dir, 0.0)
			mass_changed.emit(mass, _get_max_mass())
		BallState.ROLLING:
			if mass <= EPSILON:
				mass = 0.0
				_set_state(BallState.NONE)
				_sync_visual(hero_pos, dir, 0.0)
				mass_changed.emit(0.0, _get_max_mass())
			else:
				dropped_position = _compute_ball_world_pos(hero_pos, dir)
				_set_state(BallState.DROPPED)
				_sync_visual(dropped_position, dir, 0.0)
				mass_changed.emit(0.0, _get_max_mass())
		BallState.DROPPED:
			var flat_dist := Vector2(hero_pos.x - dropped_position.x, hero_pos.z - dropped_position.z).length()
			if flat_dist <= PICKUP_RADIUS:
				_set_state(BallState.ROLLING)
				_sync_visual(hero_pos, dir, 0.0)
				mass_changed.emit(mass, _get_max_mass())


func step_rolling_collection(
	hero_pos: Vector3,
	hero_forward: Vector3,
	moved_distance: float,
	delta: float
) -> float:
	var dir := _flat_dir(hero_forward)
	if state == BallState.DROPPED:
		_sync_visual(dropped_position, dir, 0.0)
		return 0.0
	if state != BallState.ROLLING:
		_sync_visual(hero_pos, dir, 0.0)
		return 0.0

	_sync_visual(hero_pos, dir, moved_distance)
	_moved_accum += maxf(0.0, moved_distance)
	_collect_accum += maxf(0.0, delta)

	if _collect_accum < COLLECT_TICK_INTERVAL or _moved_accum < 0.04:
		return 0.0

	_collect_accum = 0.0
	_moved_accum = 0.0

	if _snow_grid == null:
		return 0.0

	var max_mass := _get_max_mass()
	var headroom := maxf(0.0, max_mass - mass)
	if headroom <= EPSILON:
		return 0.0

	var ball_pos := _compute_ball_world_pos(hero_pos, dir)
	var collect_radius := clampf(compute_ball_diameter(mass) * 0.55 + 0.35, 0.65, 1.35)
	var gathered := float(_snow_grid.call("collect_snow", ball_pos, collect_radius, headroom))
	if gathered > 0.0:
		mass = minf(max_mass, mass + gathered)
		_sync_visual(hero_pos, dir, 0.0)
		mass_changed.emit(mass, max_mass)
	return gathered


func get_carried_mass() -> float:
	return mass if state == BallState.ROLLING else 0.0


func consume_carried_mass(amount: float) -> bool:
	if state != BallState.ROLLING or amount <= 0.0:
		return false
	if mass + EPSILON < amount:
		return false
	mass = maxf(0.0, mass - amount)
	if mass <= EPSILON:
		mass = 0.0
		_set_state(BallState.NONE)
	_sync_visual(global_position if is_inside_tree() else position, Vector3.FORWARD, 0.0)
	mass_changed.emit(get_carried_mass(), _get_max_mass())
	return true


func can_launch() -> bool:
	if state != BallState.ROLLING:
		return false
	var min_launch := float(config.get("snowball_min_launch_mass"))
	if mass + EPSILON < min_launch:
		return false
	if _projectiles_root != null and is_instance_valid(_projectiles_root):
		var max_proj := int(config.get("max_active_projectiles"))
		var active_count := 0
		for child in _projectiles_root.get_children():
			if is_instance_valid(child) and not bool(child.get("has_stopped")):
				active_count += 1
		if active_count >= max_proj:
			return false
	return true


func launch(origin: Vector3, aim_dir: Vector3) -> Node3D:
	if not can_launch():
		return null

	var launch_mass := mass
	var dir := _flat_dir(aim_dir)
	var spawn_pos := _compute_ball_world_pos(origin, dir)

	var proj: Node3D = SnowProjectileScene.instantiate()
	if _projectiles_root != null and is_instance_valid(_projectiles_root):
		_projectiles_root.add_child(proj)
	proj.position = Vector3(spawn_pos.x, 0.0, spawn_pos.z)
	if proj.is_inside_tree():
		proj.global_position = Vector3(spawn_pos.x, 0.0, spawn_pos.z)
	proj.call("launch_setup", launch_mass, dir, _snow_grid, config)

	mass = 0.0
	_set_state(BallState.NONE)
	_sync_visual(origin, dir, 0.0)
	mass_changed.emit(0.0, _get_max_mass())
	projectile_launched.emit(proj, launch_mass)
	return proj


func apply_heat_melt(delta_seconds: float) -> float:
	if delta_seconds <= 0.0 or state == BallState.NONE or mass <= EPSILON:
		return 0.0
	var rate := float(config.get("melt_rate_snowball"))
	var loss := minf(mass, rate * delta_seconds)
	mass = maxf(0.0, mass - loss)
	if mass <= EPSILON:
		loss += mass
		mass = 0.0
		_set_state(BallState.NONE)
	mass_changed.emit(get_carried_mass(), _get_max_mass())
	if _ball_visual != null:
		_ball_visual.visible = (state != BallState.NONE)
		var r := compute_ball_diameter(mass) * 0.5
		_ball_visual.scale = Vector3.ONE * (r * 2.0)
		_ball_visual.position = Vector3(0.0, r, 0.0)
	return loss


func get_total_recoverable_snow() -> float:
	var total := mass if state != BallState.NONE else 0.0
	if _projectiles_root != null and is_instance_valid(_projectiles_root):
		for child in _projectiles_root.get_children():
			if is_instance_valid(child) and not bool(child.get("has_stopped")):
				total += maxf(0.0, float(child.get("current_mass")))
	return total


func reset() -> void:
	mass = 0.0
	dropped_position = Vector3.ZERO
	_collect_accum = 0.0
	_moved_accum = 0.0
	_set_state(BallState.NONE)
	if _ball_visual != null:
		_ball_visual.visible = false
	mass_changed.emit(0.0, _get_max_mass())


func _set_state(new_state: BallState) -> void:
	if state == new_state:
		return
	state = new_state
	state_changed.emit(new_state)


func _get_max_mass() -> float:
	if config == null:
		config = GameConfigScript.new()
	return float(config.get("snowball_max_mass"))


func _flat_dir(v: Vector3) -> Vector3:
	var flat := Vector3(v.x, 0.0, v.z)
	return flat.normalized() if flat.length_squared() > 0.0001 else Vector3.FORWARD


func _compute_ball_world_pos(hero_pos: Vector3, forward_dir: Vector3) -> Vector3:
	var radius := compute_ball_diameter(mass) * 0.5
	var offset := 1.25 + radius * 1.05
	return Vector3(hero_pos.x, 0.0, hero_pos.z) + forward_dir * offset


func _ensure_visual() -> void:
	if _ball_visual != null:
		return
	var sphere := SphereMesh.new()
	sphere.radius = 0.5
	sphere.height = 1.0
	sphere.radial_segments = 16
	sphere.rings = 10
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.93, 0.97, 1.0, 1.0)
	mat.roughness = 0.88
	sphere.material = mat

	_ball_visual = MeshInstance3D.new()
	_ball_visual.name = "ActiveSnowballMesh"
	_ball_visual.mesh = sphere
	_ball_visual.visible = false
	add_child(_ball_visual)


func _sync_visual(anchor_pos: Vector3, forward_dir: Vector3, moved_distance: float) -> void:
	var target_pos := anchor_pos
	if state == BallState.ROLLING:
		target_pos = _compute_ball_world_pos(anchor_pos, forward_dir)
	elif state == BallState.DROPPED:
		target_pos = dropped_position

	if is_inside_tree():
		global_position = Vector3(target_pos.x, 0.0, target_pos.z)
	else:
		position = Vector3(target_pos.x, 0.0, target_pos.z)

	if _ball_visual == null:
		return
	_ball_visual.visible = (state != BallState.NONE)
	if not _ball_visual.visible:
		return
	var r := compute_ball_diameter(mass) * 0.5
	var vis_r := r * 0.72 if state == BallState.ROLLING else r
	_ball_visual.scale = Vector3.ONE * (vis_r * 2.0)
	_ball_visual.position = Vector3(0.0, vis_r, 0.0)
	if state == BallState.ROLLING and moved_distance > 0.001:
		var roll_axis := Vector3.UP.cross(forward_dir).normalized()
		if roll_axis.length_squared() > 0.001:
			_ball_visual.rotate(roll_axis, moved_distance / maxf(0.2, r))
