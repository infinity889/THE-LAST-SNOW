class_name MouseArrowProjectile
extends Node3D

## Ranged arrow fired by MouseArcher enemies at defensive SnowWalls or the Castle.
## Flies along a crisp ballistic arc, checks swept SnowWall interception (so intact
## snow fortifications shield the castle from incoming arrows), and applies damage
## cleanly upon impact.

signal hit_wall(wall: Node3D, damage: float, impact_pos: Vector3)
signal hit_castle(damage: float, impact_pos: Vector3)
signal finished(impact_pos: Vector3)

const EPSILON := 0.001

@export var flight_speed: float = 11.5
@export var arrow_gravity: float = 5.4
@export var max_lifetime: float = 2.6

var damage: float = 5.0
var velocity_3d: Vector3 = Vector3.ZERO
var elapsed_lifetime: float = 0.0
var is_finished: bool = false

var _target_pos: Vector3 = Vector3.ZERO
var _target_wall: SnowWall = null
var _castle_health: Node = null
var _arena_bounds: Rect2 = Rect2(-16.5, -13.5, 33.0, 27.0)
var _gameplay_active_check: Callable = Callable()
var _is_tutorial: bool = false
var _visual_root: Node3D = null


func _ready() -> void:
	add_to_group(&"enemy_projectiles")
	_build_arrow_visual()
	_align_to_velocity()


func launch(
	start_pos: Vector3,
	target_pos: Vector3,
	dmg: float,
	target_wall: SnowWall,
	castle_health: Node,
	bounds: Rect2 = Rect2(-16.5, -13.5, 33.0, 27.0),
	gameplay_active_cb: Callable = Callable(),
	tutorial_mode: bool = false
) -> void:
	damage = maxf(0.0, dmg)
	_target_pos = target_pos
	_target_wall = target_wall
	_castle_health = castle_health
	_arena_bounds = bounds
	_gameplay_active_check = gameplay_active_cb
	_is_tutorial = tutorial_mode
	elapsed_lifetime = 0.0
	is_finished = false

	if is_inside_tree():
		global_position = start_pos
	else:
		position = start_pos

	# Solve clean ballistic launch velocity to arc naturally onto target_pos
	var delta_vec := target_pos - start_pos
	var horiz := Vector3(delta_vec.x, 0.0, delta_vec.z)
	var horiz_dist := horiz.length()
	var travel_time := clampf(horiz_dist / maxf(1.0, flight_speed), 0.14, 1.45)
	var vx := delta_vec.x / travel_time
	var vz := delta_vec.z / travel_time
	var vy := (delta_vec.y + 0.5 * arrow_gravity * travel_time * travel_time) / travel_time
	velocity_3d = Vector3(vx, vy, vz)
	_align_to_velocity()


func _physics_process(delta: float) -> void:
	if is_finished:
		return
	if _gameplay_active_check.is_valid() and not bool(_gameplay_active_check.call()):
		return
	step_arrow(delta)


func step_arrow(delta: float) -> void:
	if is_finished or delta <= 0.0:
		return

	var prev_pos := global_position if is_inside_tree() else position
	velocity_3d.y -= arrow_gravity * delta
	var next_pos := prev_pos + velocity_3d * delta
	elapsed_lifetime += delta

	# 1. Check interception against any intact castle SnowWall along XZ segment
	var hit_w := _find_intersected_wall(prev_pos, next_pos)
	if hit_w != null:
		var impact := hit_w.get_closest_point_xz(next_pos)
		impact.y = clampf(next_pos.y, 0.28, 1.05)
		_apply_wall_hit(hit_w, impact)
		return

	# 1b. Solid furniture / room boundary collision on Layer 1 (excluding CastleCollision)
	if is_inside_tree() and get_world_3d() != null:
		var space := get_world_3d().direct_space_state
		if space != null:
			var query := PhysicsRayQueryParameters3D.create(prev_pos, next_pos, 1)
			var hit := space.intersect_ray(query)
			if not hit.is_empty():
				var collider: Object = hit.get("collider", null)
				if collider == null or not (collider is Node) or (collider as Node).name != "CastleCollision":
					_finish(hit["position"] as Vector3)
					return

	# 2. Check castle perimeter arrival (if castle is valid and not blocked)
	if _castle_health != null and is_instance_valid(_castle_health):
		var castle_pos: Vector3 = _castle_health.get("castle_position")
		var castle_r: float = float(_castle_health.get("attack_radius"))
		var dist_castle := Vector2(next_pos.x - castle_pos.x, next_pos.z - castle_pos.z).length()
		if dist_castle <= castle_r + 0.25 and next_pos.y <= 2.6:
			_apply_castle_hit(next_pos)
			return

	# 3. Check explicit target wall proximity (covers headless tests outside tree too)
	if _target_wall != null and is_instance_valid(_target_wall) and _target_wall.is_intact():
		if _target_wall.segment_intersects_xz(prev_pos, next_pos, 0.16) or _target_wall.get_distance_to_surface_xz(next_pos) <= 0.25:
			_apply_wall_hit(_target_wall, next_pos)
			return

	# Update position & heading
	if is_inside_tree():
		global_position = next_pos
	else:
		position = next_pos
	_align_to_velocity()

	# 4. Floor, room boundary, or max lifetime termination
	var out_of_bounds := (
		next_pos.y <= 0.04
		or next_pos.x < _arena_bounds.position.x
		or next_pos.x > _arena_bounds.end.x
		or next_pos.z < _arena_bounds.position.y
		or next_pos.z > _arena_bounds.end.y
		or elapsed_lifetime >= max_lifetime
	)
	if out_of_bounds:
		_finish(next_pos)


func _find_intersected_wall(a: Vector3, b: Vector3) -> SnowWall:
	if not is_inside_tree():
		return null
	# Ignore arrows flying well over the wall parapet
	if minf(a.y, b.y) > 1.38:
		return null
	for node in get_tree().get_nodes_in_group(&"castle_snow_walls"):
		if node is SnowWall:
			var w := node as SnowWall
			if w.is_intact() and w.segment_intersects_xz(a, b, 0.14):
				return w
	return null


func _apply_wall_hit(wall: SnowWall, impact_pos: Vector3) -> void:
	if is_finished:
		return
	if not _is_tutorial and wall != null and is_instance_valid(wall) and wall.is_intact():
		wall.take_damage(damage)
	hit_wall.emit(wall, damage, impact_pos)
	_finish(impact_pos)


func _apply_castle_hit(impact_pos: Vector3) -> void:
	if is_finished:
		return
	if not _is_tutorial and _castle_health != null and is_instance_valid(_castle_health):
		_castle_health.call("take_damage", damage)
	hit_castle.emit(damage, impact_pos)
	_finish(impact_pos)


func _finish(impact_pos: Vector3) -> void:
	if is_finished:
		return
	is_finished = true
	if is_inside_tree():
		global_position = impact_pos
	else:
		position = impact_pos
	finished.emit(impact_pos)
	if is_inside_tree():
		queue_free()


func _align_to_velocity() -> void:
	if velocity_3d.length_squared() < 0.0001:
		return
	var dir := velocity_3d.normalized()
	var up := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.96 else Vector3.RIGHT
	if is_inside_tree():
		look_at(global_position + dir, up)
	else:
		basis = Basis.looking_at(dir, up)


func _build_arrow_visual() -> void:
	if _visual_root != null:
		return
	_visual_root = Node3D.new()
	_visual_root.name = "ArrowVisual"
	add_child(_visual_root)

	# Shaft (dark stained wood oriented along -Z forward)
	var shaft_mat := StandardMaterial3D.new()
	shaft_mat.albedo_color = Color(0.32, 0.18, 0.10, 1.0)
	shaft_mat.roughness = 0.65

	var shaft := MeshInstance3D.new()
	var shaft_mesh := CylinderMesh.new()
	shaft_mesh.top_radius = 0.016
	shaft_mesh.bottom_radius = 0.018
	shaft_mesh.height = 0.62
	shaft_mesh.radial_segments = 6
	shaft.mesh = shaft_mesh
	shaft.material_override = shaft_mat
	shaft.rotation.x = PI * 0.5
	shaft.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_visual_root.add_child(shaft)

	# Brushed brass arrowhead at -Z tip (with subtle warm glint for visibility)
	var tip_mat := StandardMaterial3D.new()
	tip_mat.albedo_color = Color(0.86, 0.69, 0.30, 1.0)
	tip_mat.metallic = 0.65
	tip_mat.roughness = 0.28
	tip_mat.emission_enabled = true
	tip_mat.emission = Color(0.85, 0.64, 0.22, 1.0)
	tip_mat.emission_energy_multiplier = 0.35

	var tip := MeshInstance3D.new()
	var tip_mesh := CylinderMesh.new()
	tip_mesh.top_radius = 0.002
	tip_mesh.bottom_radius = 0.042
	tip_mesh.height = 0.14
	tip_mesh.radial_segments = 6
	tip.mesh = tip_mesh
	tip.material_override = tip_mat
	tip.position = Vector3(0.0, 0.0, -0.36)
	tip.rotation.x = -PI * 0.5
	tip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_visual_root.add_child(tip)

	# Scarlet feather fletching at +Z tail (matches MouseArcher's Scarlet feathers material)
	var fletch_mat := StandardMaterial3D.new()
	fletch_mat.albedo_color = Color(0.76, 0.12, 0.16, 1.0)
	fletch_mat.roughness = 0.72
	fletch_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	fletch_mat.emission_enabled = true
	fletch_mat.emission = Color(0.65, 0.10, 0.14, 1.0)
	fletch_mat.emission_energy_multiplier = 0.22

	var fletch_mesh := BoxMesh.new()
	fletch_mesh.size = Vector3(0.095, 0.006, 0.16)
	for angle in [0.0, PI * 0.5]:
		var f := MeshInstance3D.new()
		f.mesh = fletch_mesh
		f.material_override = fletch_mat
		f.position = Vector3(0.0, 0.0, 0.24)
		f.rotation.z = angle
		f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_visual_root.add_child(f)
