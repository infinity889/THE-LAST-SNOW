class_name SnowballProjectile
extends Node3D

## Thrown handheld snowball projectile launched by the Nutcracker.
## Flies along a crisp 3D ballistic arc toward the player's aim point, uses swept
## 3D segment hit detection against Mouse enemies (guaranteeing one-shot kills on
## regular mouse soldiers without tunneling), collides with solid room walls/furniture
## on Layer 1 (World) and the floor, and returns 50% of its snow mass to SnowGridSystem.

signal enemy_hit(enemy: Node3D, damage: float, combo_count: int, hit_pos: Vector3)
signal broke_apart(world_pos: Vector3, returned_snow: float, hit_obstacle: bool)

const VisualPolish := preload("res://scripts/visuals/visual_polish_helper.gd")
const EPSILON := 0.001

static var _next_id: int = 1

@export_group("Ballistics & Conservation")
@export var launch_speed: float = 19.5
@export var throw_gravity: float = 9.5
@export var max_roll_distance: float = 28.0
@export var max_lifetime: float = 2.4
@export var min_radius: float = 0.13
@export var max_radius: float = 0.28
@export var max_snow_capacity: float = 100.0
@export var damage_per_snow: float = 2.5
@export var min_throw_damage: float = 20.0
@export var snow_recovery_ratio: float = 0.50
@export var scatter_radius: float = 1.65
@export var base_knockback_strength: float = 5.0
@export var knockback_per_snow: float = 0.12

var projectile_id: int = 0
var snow_amount: float = 0.0
var launch_direction: Vector3 = Vector3.FORWARD
var velocity_3d: Vector3 = Vector3.ZERO
var use_3d_arc: bool = true
var remaining_distance: float = 28.0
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
	if _visual_mesh != null:
		_visual_mesh.mesh = VisualPolish.create_compacted_snowball_mesh(0.5, 12, 18)
	_sync_visual_scale()


func launch_setup(
	initial_snow: float,
	direction: Vector3,
	snow_grid: Node,
	bounds: Rect2 = Rect2(-16.5, -13.5, 33.0, 27.0),
	speed_override: float = -1.0,
	arc_enabled: bool = true
) -> void:
	projectile_id = _next_id
	_next_id += 1
	snow_amount = clampf(initial_snow, 0.0, max_snow_capacity)
	use_3d_arc = arc_enabled

	if speed_override > 0.0:
		launch_speed = speed_override

	if use_3d_arc:
		var dir_3d := direction.normalized() if direction.length_squared() > 0.0001 else Vector3.FORWARD
		# Slight upward arc compensation so medium-range throws land dead-on the crosshair
		var loft := clampf(0.055 * (1.0 - absf(dir_3d.y)), 0.0, 0.06)
		dir_3d = (dir_3d + Vector3(0.0, loft, 0.0)).normalized()
		launch_direction = dir_3d
		velocity_3d = dir_3d * launch_speed
	else:
		var flat_dir := Vector3(direction.x, 0.0, direction.z)
		launch_direction = flat_dir.normalized() if flat_dir.length_squared() > 0.0001 else Vector3.FORWARD
		velocity_3d = launch_direction * launch_speed

	_snow_grid = snow_grid
	_arena_bounds = bounds
	remaining_distance = max_roll_distance
	elapsed_lifetime = 0.0
	combo_count = 0
	is_finished = false
	_hit_enemy_ids.clear()
	_sync_visual_scale()


func get_radius() -> float:
	# Compact hand-sized snowball (0.14-0.16m for standard handheld throw)
	var ratio := clampf(snow_amount / 20.0, 0.0, 1.0)
	return lerpf(min_radius, 0.17, ratio) if snow_amount <= 20.0 else lerpf(0.17, max_radius, clampf((snow_amount - 20.0) / 80.0, 0.0, 1.0))


func get_damage() -> float:
	if snow_amount <= EPSILON:
		return 0.0
	return maxf(min_throw_damage, snow_amount * damage_per_snow)


func get_knockback_strength() -> float:
	return base_knockback_strength + snow_amount * knockback_per_snow


func _physics_process(delta: float) -> void:
	step_projectile(delta)


func step_projectile(delta: float) -> void:
	if is_finished or delta <= 0.0:
		return

	var prev_pos := global_position if is_inside_tree() else position
	if use_3d_arc:
		velocity_3d.y -= throw_gravity * delta

	var step_vec := velocity_3d * delta
	var step_dist := step_vec.length()
	if step_dist > remaining_distance and step_dist > EPSILON:
		step_vec = step_vec * (remaining_distance / step_dist)
		step_dist = remaining_distance

	var next_pos := prev_pos + step_vec
	remaining_distance = maxf(0.0, remaining_distance - step_dist)
	elapsed_lifetime += delta

	var rad := get_radius()
	var hit_obstacle := false

	# 1. Floor impact check (for 3D airborne throws)
	if use_3d_arc and next_pos.y <= rad and velocity_3d.y <= 0.0:
		var t_floor := 1.0
		if prev_pos.y > rad and (prev_pos.y - next_pos.y) > EPSILON:
			t_floor = clampf((prev_pos.y - rad) / (prev_pos.y - next_pos.y), 0.0, 1.0)
		next_pos = prev_pos.lerp(next_pos, t_floor)
		next_pos.y = rad
		hit_obstacle = true

	# 2. Room boundary check
	var min_x := _arena_bounds.position.x + rad + 0.25
	var max_x := _arena_bounds.end.x - rad - 0.25
	var min_z := _arena_bounds.position.y + rad + 0.25
	var max_z := _arena_bounds.end.y - rad - 0.25
	if next_pos.x < min_x or next_pos.x > max_x or next_pos.z < min_z or next_pos.z > max_z:
		next_pos.x = clampf(next_pos.x, min_x, max_x)
		next_pos.z = clampf(next_pos.z, min_z, max_z)
		hit_obstacle = true

	# 3. Solid obstacle check against Layer 1 (World: walls, furniture, castle)
	if is_inside_tree() and get_world_3d() != null:
		var space := get_world_3d().direct_space_state
		if space != null:
			var travel_dir := (next_pos - prev_pos).normalized() if (next_pos - prev_pos).length_squared() > 0.00001 else launch_direction
			var ray_from := prev_pos
			var ray_to := next_pos + travel_dir * (rad * 0.75)
			if not use_3d_arc:
				var probe_y := maxf(0.35, rad)
				ray_from = Vector3(prev_pos.x, probe_y, prev_pos.z)
				ray_to = Vector3(next_pos.x, probe_y, next_pos.z) + travel_dir * (rad * 0.75)
			var query := PhysicsRayQueryParameters3D.create(ray_from, ray_to, 1)
			var hit := space.intersect_ray(query)
			if not hit.is_empty():
				var hp: Vector3 = hit["position"]
				next_pos = hp - travel_dir * (rad * 0.5)
				hit_obstacle = true

	# 4. Swept 3D segment hit detection against Mouse enemies
	var hit_enemy := _sweep_enemies(prev_pos, next_pos)

	# 5. Update transform and spin rotation
	var final_pos := next_pos if use_3d_arc else Vector3(next_pos.x, 0.0, next_pos.z)
	if is_inside_tree():
		global_position = final_pos
	else:
		position = final_pos

	if _visual_mesh != null:
		var spin_dir := Vector3(velocity_3d.x, 0.0, velocity_3d.z)
		if spin_dir.length_squared() > 0.001:
			var spin_axis := Vector3.UP.cross(spin_dir.normalized())
			if spin_axis.length_squared() > 0.0001:
				_visual_mesh.rotate(spin_axis.normalized(), step_dist / maxf(0.12, rad))
	_sync_visual_scale()

	# 6. Break apart on enemy impact, obstacle/floor impact, distance, or lifetime
	if hit_enemy or hit_obstacle or remaining_distance <= EPSILON or elapsed_lifetime >= max_lifetime:
		break_apart(hit_obstacle)


func _sweep_enemies(seg_start: Vector3, seg_end: Vector3) -> bool:
	if not is_inside_tree():
		return false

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
		var enemy_r := float(n3.get("hit_radius")) if n3.get("hit_radius") != null else 0.58
		if p2.distance_to(closest) <= ball_r + enemy_r + 0.12:
			# Vertical capsule check so high throws over a mouse don't unfairly connect,
			# while chest/head/leg throws reliably hit
			var seg_y := lerpf(seg_start.y, seg_end.y, t_param)
			var enemy_base_y := n3.global_position.y
			var enemy_h := float(n3.get("hit_height")) if n3.get("hit_height") != null else 1.45
			if (not use_3d_arc) or (seg_y >= enemy_base_y - 0.18 and seg_y <= enemy_base_y + enemy_h + ball_r + 0.2):
				candidates.append([t_param, n3, seg_start.lerp(seg_end, t_param)])

	if candidates.is_empty():
		return false

	candidates.sort_custom(func(x: Array, y: Array) -> bool: return float(x[0]) < float(y[0]))

	var any_hit := false
	for item in candidates:
		var enemy: Node3D = item[1]
		var impact_pt: Vector3 = item[2]
		var iid := enemy.get_instance_id()
		_hit_enemy_ids[iid] = true

		var dmg := get_damage()
		var knock := get_knockback_strength()
		var horiz_impulse := Vector3(velocity_3d.x, 0.0, velocity_3d.z)
		if horiz_impulse.length_squared() < 0.001:
			horiz_impulse = Vector3(launch_direction.x, 0.0, launch_direction.z)
		var hit_ok := bool(enemy.call("apply_snowball_impact", dmg, horiz_impulse.normalized(), knock, snow_amount, projectile_id))
		if hit_ok:
			any_hit = true
			combo_count += 1
			var hit_pos := Vector3(impact_pt.x, maxf(0.45, impact_pt.y), impact_pt.z)
			if _snow_grid != null and is_instance_valid(_snow_grid) and _snow_grid.has_method("spawn_snow_burst"):
				_snow_grid.call("spawn_snow_burst", hit_pos, 0.95)
			enemy_hit.emit(enemy, dmg, combo_count, hit_pos)
			# Handheld snowball bursts cleanly on the hit target
			break

	return any_hit


func break_apart(hit_obstacle: bool = false) -> void:
	if is_finished:
		return
	is_finished = true

	var pos := global_position if is_inside_tree() else position
	var floor_pos := Vector3(pos.x, 0.0, pos.z)
	var returned := 0.0
	if _snow_grid != null and is_instance_valid(_snow_grid) and snow_amount > EPSILON:
		var return_target := snow_amount * clampf(snow_recovery_ratio, 0.0, 1.0)
		if return_target > EPSILON and _snow_grid.has_method("add_snow_in_radius"):
			returned = float(_snow_grid.call("add_snow_in_radius", floor_pos, scatter_radius, return_target))
		if _snow_grid.has_method("spawn_snow_burst"):
			_snow_grid.call("spawn_snow_burst", Vector3(pos.x, maxf(0.22, pos.y), pos.z), 0.78)

	snow_amount = 0.0
	if _trail_particles != null:
		_trail_particles.emitting = false
	broke_apart.emit(floor_pos, returned, hit_obstacle)
	if is_inside_tree():
		queue_free()


func _sync_visual_scale() -> void:
	if _visual_mesh == null:
		return
	var r := get_radius()
	_visual_mesh.scale = Vector3.ONE * (r * 2.0)
	_visual_mesh.position = Vector3.ZERO if use_3d_arc else Vector3(0.0, r, 0.0)
	if _trail_particles != null:
		_trail_particles.position = Vector3.ZERO if use_3d_arc else Vector3(0.0, r * 0.6, 0.0)
