class_name SnowProjectile
extends Node3D

const GameConfigScript := preload("res://scripts/data/game_config.gd")
const DamageableScript := preload("res://scripts/core/damageable.gd")

signal hit_target(target: Node, damage: float, combo_count: int)
signal scattered(world_pos: Vector3, returned_mass: float)

const SPEED := 10.5
const MAX_LIFETIME := 2.2
const MIN_CONTINUE_MASS := 4.0
const HIT_MASS_LOSS_RATIO := 0.18
const HIT_MIN_MASS_LOSS := 6.0

static var _next_projectile_id: int = 1

var projectile_id: int = 0
var current_mass: float = 0.0
var direction: Vector3 = Vector3.FORWARD
var combo_count: int = 0
var has_stopped: bool = false

var _elapsed: float = 0.0
var _snow_grid: Node = null
var _config: Resource = null
var _hit_instance_ids: Dictionary = {}
var _visual_mesh: MeshInstance3D = null


func _ready() -> void:
	_visual_mesh = get_node_or_null("Visual")
	_sync_visual()


func launch_setup(
	mass: float,
	travel_dir: Vector3,
	snow_grid: Node,
	cfg: Resource = null
) -> void:
	projectile_id = _next_projectile_id
	_next_projectile_id += 1
	current_mass = maxf(0.0, mass)
	var flat_dir := Vector3(travel_dir.x, 0.0, travel_dir.z)
	direction = flat_dir.normalized() if flat_dir.length_squared() > 0.0001 else Vector3.FORWARD
	_snow_grid = snow_grid
	_config = cfg if cfg != null else GameConfigScript.new()
	combo_count = 0
	has_stopped = false
	_elapsed = 0.0
	_hit_instance_ids.clear()
	_sync_visual()


func _physics_process(delta: float) -> void:
	step_motion(delta)


func step_motion(delta: float) -> void:
	if has_stopped or delta <= 0.0:
		return

	if _config == null:
		_config = GameConfigScript.new()

	var prev_pos := global_position if is_inside_tree() else position
	var travel_step := SPEED * delta
	var next_pos := prev_pos + direction * travel_step
	_elapsed += delta

	# Clamp / stop at arena inner walls (and castle obstacle if physics world available)
	var arena_size: Vector2 = _config.get("arena_size")
	var half_x := arena_size.x * 0.5 - 0.55
	var half_z := arena_size.y * 0.5 - 0.55
	var hit_wall := false

	if absf(next_pos.x) >= half_x or absf(next_pos.z) >= half_z:
		next_pos.x = clampf(next_pos.x, -half_x, half_x)
		next_pos.z = clampf(next_pos.z, -half_z, half_z)
		hit_wall = true

	if not hit_wall and is_inside_tree() and get_world_3d() != null:
		var space := get_world_3d().direct_space_state
		if space != null:
			var ray_start := Vector3(prev_pos.x, 0.45, prev_pos.z)
			var ray_end := Vector3(next_pos.x, 0.45, next_pos.z)
			var query := PhysicsRayQueryParameters3D.create(
				ray_start,
				ray_end,
				GameConfigScript.LAYER_WORLD
			)
			var result := space.intersect_ray(query)
			if not result.is_empty():
				var hit_p: Vector3 = result["position"]
				next_pos = Vector3(hit_p.x, 0.0, hit_p.z) - direction * 0.35
				hit_wall = true

	# Swept sphere-vs-segment hit checks against all Damageable nodes
	_sweep_damageables(prev_pos, next_pos)

	if is_inside_tree():
		global_position = Vector3(next_pos.x, 0.0, next_pos.z)
	else:
		position = Vector3(next_pos.x, 0.0, next_pos.z)

	if _visual_mesh != null:
		var roll_axis := Vector3.UP.cross(direction).normalized()
		if roll_axis.length_squared() > 0.001:
			_visual_mesh.rotate(roll_axis, travel_step / maxf(0.2, get_radius()))
	_sync_visual()

	if hit_wall or _elapsed >= MAX_LIFETIME or current_mass < MIN_CONTINUE_MASS:
		stop_and_scatter()


func get_radius() -> float:
	var diam := 0.35 + 1.65 * sqrt(clampf(current_mass, 0.0, 100.0) / 100.0)
	return diam * 0.5


func stop_and_scatter() -> void:
	if has_stopped:
		return
	has_stopped = true

	var pos := global_position if is_inside_tree() else position
	var returned := 0.0
	if _snow_grid != null and is_instance_valid(_snow_grid) and current_mass > 0.0001:
		var ratio := float(_config.get("projectile_return_ratio"))
		var target_return := current_mass * ratio
		var planned_loss := current_mass - target_return
		returned = float(_snow_grid.call("deposit_snow", pos, target_return, 4.0))
		var unplaced := maxf(0.0, target_return - returned)
		_snow_grid.call("record_lost_snow", planned_loss + unplaced)
	current_mass = 0.0
	scattered.emit(pos, returned)
	if is_inside_tree():
		queue_free()


func _sweep_damageables(seg_start: Vector3, seg_end: Vector3) -> void:
	if not is_inside_tree():
		return

	var a2 := Vector2(seg_start.x, seg_start.z)
	var b2 := Vector2(seg_end.x, seg_end.z)
	var ab := b2 - a2
	var ab_len_sq := ab.length_squared()
	var ball_r := get_radius()

	var candidates: Array[Array] = []
	for node in get_tree().get_nodes_in_group(DamageableScript.GROUP_DAMAGEABLE):
		if not is_instance_valid(node) or not (node is Node3D):
			continue
		var iid := node.get_instance_id()
		if _hit_instance_ids.has(iid):
			continue
		if not DamageableScript.is_damageable(node):
			continue

		var n3 := node as Node3D
		var p2 := Vector2(n3.global_position.x, n3.global_position.z)
		var t_param := 0.0
		if ab_len_sq > 0.00001:
			t_param = clampf((p2 - a2).dot(ab) / ab_len_sq, 0.0, 1.0)
		var closest := a2 + ab * t_param
		var target_r := 0.5
		if n3.get("hit_radius") != null:
			target_r = float(n3.get("hit_radius"))
		if p2.distance_to(closest) <= ball_r + target_r:
			candidates.append([t_param, n3])

	candidates.sort_custom(func(x: Array, y: Array) -> bool: return float(x[0]) < float(y[0]))

	for entry in candidates:
		if current_mass < MIN_CONTINUE_MASS:
			break
		var target: Node3D = entry[1]
		var iid := target.get_instance_id()
		_hit_instance_ids[iid] = true

		var damage := roundf(clampf(current_mass, 0.0, 100.0) * 1.5)
		var applied := bool(target.call("apply_snowball_hit", damage, direction, current_mass, projectile_id))
		if applied:
			combo_count += 1
			hit_target.emit(target, damage, combo_count)
			var loss := minf(current_mass, maxf(HIT_MIN_MASS_LOSS, current_mass * HIT_MASS_LOSS_RATIO))
			current_mass = maxf(0.0, current_mass - loss)
			if _snow_grid != null and is_instance_valid(_snow_grid) and loss > 0.0:
				_snow_grid.call("record_lost_snow", loss)


func _sync_visual() -> void:
	if _visual_mesh == null:
		return
	var r := get_radius()
	_visual_mesh.scale = Vector3.ONE * (r * 2.0)
	_visual_mesh.position = Vector3(0.0, r, 0.0)
