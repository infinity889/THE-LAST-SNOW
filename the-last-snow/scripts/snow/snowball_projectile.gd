class_name SnowballProjectile
extends Node3D

## Rolling snowball bowling-ball projectile launched by the Nutcracker.
## Uses swept sphere-vs-segment hit detection to bowl through enemies cleanly
## without tunneling or double-hitting the same target, collides with solid
## room walls/furniture on Layer 1 (World), and returns a configurable ratio
## (50% default) of remaining snow mass to nearby floor cells on break/expiry.

signal enemy_hit(enemy: Node3D, damage: float, combo_count: int, hit_pos: Vector3)
signal broke_apart(world_pos: Vector3, returned_snow: float, hit_obstacle: bool)

const EPSILON := 0.001

static var _next_id: int = 1

@export_group("Ballistics & Conservation")
@export var launch_speed: float = 13.5
@export var max_roll_distance: float = 24.0
@export var max_lifetime: float = 2.6
@export var min_radius: float = 0.24
@export var max_radius: float = 0.92
@export var max_snow_capacity: float = 100.0
@export var damage_per_snow: float = 1.5
@export var min_continue_snow: float = 4.0
@export var hit_mass_loss_ratio: float = 0.20
@export var hit_min_mass_loss: float = 7.0
@export var snow_recovery_ratio: float = 0.50
@export var scatter_radius: float = 2.2
@export var base_knockback_strength: float = 4.5
@export var knockback_per_snow: float = 0.085

var projectile_id: int = 0
var snow_amount: float = 0.0
var launch_direction: Vector3 = Vector3.FORWARD
var remaining_distance: float = 24.0
var elapsed_lifetime: float = 0.0
var combo_count: int = 0
var is_finished: bool = false

var _snow_grid: Node = null
var _arena_bounds: Rect2 = Rect2(-16.5, -13.5, 33.0, 27.0)
var _hit_enemy_ids: Dictionary = {}
var _visual_mesh: MeshInstance3D = null
var _trail_particles: CPUParticles3D = null


func _ready() -> void:
	_visual_mesh = get_node_or_null("VisualMesh") as MeshInstance3D
	_trail_particles = get_node_or_null("TrailParticles") as CPUParticles3D
	_sync_visual_scale()


func launch_setup(
	initial_snow: float,
	direction: Vector3,
	snow_grid: Node,
	bounds: Rect2 = Rect2(-16.5, -13.5, 33.0, 27.0),
	speed_override: float = -1.0
) -> void:
	projectile_id = _next_id
	_next_id += 1
	snow_amount = clampf(initial_snow, 0.0, max_snow_capacity)
	var flat_dir := Vector3(direction.x, 0.0, direction.z)
	launch_direction = flat_dir.normalized() if flat_dir.length_squared() > 0.0001 else Vector3.FORWARD
	_snow_grid = snow_grid
	_arena_bounds = bounds
	if speed_override > 0.0:
		launch_speed = speed_override
	remaining_distance = max_roll_distance
	elapsed_lifetime = 0.0
	combo_count = 0
	is_finished = false
	_hit_enemy_ids.clear()
	_sync_visual_scale()


func get_radius() -> float:
	var size_ratio := clampf(snow_amount / maxf(1.0, max_snow_capacity), 0.0, 1.0)
	return lerpf(min_radius, max_radius, pow(size_ratio, 1.0 / 3.0))


func get_damage() -> float:
	return snow_amount * damage_per_snow


func get_knockback_strength() -> float:
	return base_knockback_strength + snow_amount * knockback_per_snow


func _physics_process(delta: float) -> void:
	step_projectile(delta)


func step_projectile(delta: float) -> void:
	if is_finished or delta <= 0.0:
		return

	var prev_pos := global_position if is_inside_tree() else position
	var step_dist := minf(launch_speed * delta, maxf(0.0, remaining_distance))
	var next_pos := prev_pos + launch_direction * step_dist
	remaining_distance = maxf(0.0, remaining_distance - step_dist)
	elapsed_lifetime += delta

	var rad := get_radius()
	var hit_obstacle := false

	# 1. Room boundary check
	var min_x := _arena_bounds.position.x + rad + 0.25
	var max_x := _arena_bounds.end.x - rad - 0.25
	var min_z := _arena_bounds.position.y + rad + 0.25
	var max_z := _arena_bounds.end.y - rad - 0.25
	if next_pos.x < min_x or next_pos.x > max_x or next_pos.z < min_z or next_pos.z > max_z:
		next_pos.x = clampf(next_pos.x, min_x, max_x)
		next_pos.z = clampf(next_pos.z, min_z, max_z)
		hit_obstacle = true

	# 2. Solid obstacle check against Layer 1 (World: walls, furniture, castle)
	if not hit_obstacle and is_inside_tree() and get_world_3d() != null:
		var space := get_world_3d().direct_space_state
		if space != null:
			var probe_y := maxf(0.35, rad * 0.7)
			var ray_from := Vector3(prev_pos.x, probe_y, prev_pos.z)
			var ray_to := Vector3(next_pos.x, probe_y, next_pos.z) + launch_direction * (rad * 0.85)
			var query := PhysicsRayQueryParameters3D.create(ray_from, ray_to, 1)
			var hit := space.intersect_ray(query)
			if not hit.is_empty():
				var hp: Vector3 = hit["position"]
				next_pos = Vector3(hp.x, 0.0, hp.z) - launch_direction * maxf(0.25, rad * 0.65)
				hit_obstacle = true

	# 3. Swept sphere-vs-segment hit detection against Mouse enemies
	_sweep_enemies(prev_pos, next_pos)

	# 4. Update transform and visual bowling rotation
	var flat_next := Vector3(next_pos.x, 0.0, next_pos.z)
	if is_inside_tree():
		global_position = flat_next
	else:
		position = flat_next

	if _visual_mesh != null:
		var roll_axis := Vector3.UP.cross(launch_direction)
		if roll_axis.length_squared() > 0.0001:
			_visual_mesh.rotate(roll_axis.normalized(), step_dist / maxf(0.18, rad))
	_sync_visual_scale()

	# 5. Break apart on obstacle hit, depleted mass, distance, or lifetime
	if hit_obstacle or remaining_distance <= EPSILON or elapsed_lifetime >= max_lifetime or snow_amount < min_continue_snow:
		break_apart(hit_obstacle)


func _sweep_enemies(seg_start: Vector3, seg_end: Vector3) -> void:
	if not is_inside_tree():
		return

	var a2 := Vector2(seg_start.x, seg_start.z)
	var b2 := Vector2(seg_end.x, seg_end.z)
	var ab := b2 - a2
	var ab_len_sq := ab.length_squared()
	var ball_r := get_radius()

	var candidates: Array[Array] = []
	for node in get_tree().get_nodes_in_group(&"mouse_enemies"):
		if not is_instance_valid(node) or not (node is Node3D):
			continue
		var iid := node.get_instance_id()
		if _hit_enemy_ids.has(iid):
			continue
		if not node.has_method("apply_snowball_impact"):
			continue
		var n3 := node as Node3D
		var p2 := Vector2(n3.global_position.x, n3.global_position.z)
		var t_param := 0.0
		if ab_len_sq > 0.00001:
			t_param = clampf((p2 - a2).dot(ab) / ab_len_sq, 0.0, 1.0)
		var closest := a2 + ab * t_param
		var enemy_r := float(n3.get("hit_radius")) if n3.get("hit_radius") != null else 0.55
		if p2.distance_to(closest) <= ball_r + enemy_r:
			candidates.append([t_param, n3])

	candidates.sort_custom(func(x: Array, y: Array) -> bool: return float(x[0]) < float(y[0]))

	for item in candidates:
		if snow_amount < min_continue_snow:
			break
		var enemy: Node3D = item[1]
		var iid := enemy.get_instance_id()
		_hit_enemy_ids[iid] = true

		var dmg := get_damage()
		var knock := get_knockback_strength()
		var hit_ok := bool(enemy.call("apply_snowball_impact", dmg, launch_direction, knock, snow_amount, projectile_id))
		if hit_ok:
			combo_count += 1
			var hit_pos := enemy.global_position + Vector3(0.0, 0.5, 0.0)
			if _snow_grid != null and is_instance_valid(_snow_grid) and _snow_grid.has_method("spawn_snow_burst"):
				_snow_grid.call("spawn_snow_burst", hit_pos, clampf(snow_amount / 45.0, 0.7, 1.8))
			enemy_hit.emit(enemy, dmg, combo_count, hit_pos)

			var loss := minf(snow_amount, maxf(hit_min_mass_loss, snow_amount * hit_mass_loss_ratio))
			snow_amount = maxf(0.0, snow_amount - loss)
			ball_r = get_radius()


func break_apart(hit_obstacle: bool = false) -> void:
	if is_finished:
		return
	is_finished = true

	var pos := global_position if is_inside_tree() else position
	var returned := 0.0
	if _snow_grid != null and is_instance_valid(_snow_grid) and snow_amount > EPSILON:
		var return_target := snow_amount * clampf(snow_recovery_ratio, 0.0, 1.0)
		if _snow_grid.has_method("add_snow_in_radius"):
			returned = float(_snow_grid.call("add_snow_in_radius", pos, scatter_radius, return_target))
		if _snow_grid.has_method("spawn_snow_burst"):
			_snow_grid.call("spawn_snow_burst", pos + Vector3(0.0, get_radius(), 0.0), clampf(0.8 + snow_amount / 60.0, 0.8, 1.8))

	snow_amount = 0.0
	if _trail_particles != null:
		_trail_particles.emitting = false
	broke_apart.emit(pos, returned, hit_obstacle)
	if is_inside_tree():
		queue_free()


func _sync_visual_scale() -> void:
	if _visual_mesh == null:
		return
	var r := get_radius()
	_visual_mesh.scale = Vector3.ONE * (r * 2.0)
	_visual_mesh.position = Vector3(0.0, r, 0.0)
