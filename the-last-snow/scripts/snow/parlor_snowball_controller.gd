class_name ParlorSnowballController
extends Node3D

## Manages the Nutcracker's physically rolled snowball in world space:
## creating from real floor snow, rolling & growing smoothly while moving,
## conserving snow 1:1 with SnowGridSystem, releasing/grabbing idle snowballs,
## fireplace heat melting, obstacle validation, and launching projectiles.

const SnowballProjectileScene := preload("res://scenes/snow/snowball_projectile.tscn")
const VisualPolish := preload("res://scripts/visuals/visual_polish_helper.gd")

enum SnowballState {
	NONE,
	HOLDING,
	IDLE_ON_GROUND,
}

const EPSILON := 0.001

signal snowball_changed(snow_amount: float, max_snow: float, state: SnowballState, speed_multiplier: float)
signal snowball_created(initial_amount: float)
signal snowball_launched(projectile: Node3D, launched_snow: float)
signal snowball_feedback(message_key: StringName)

@export_group("Capacity & Formulas")
@export var max_snow_amount: float = 100.0
@export var min_launch_snow: float = 5.0
@export var starter_collect_amount: float = 6.0
@export var min_snow_to_start: float = 1.2
@export var min_radius: float = 0.24
@export var max_radius: float = 0.92
@export var slowdown_factor: float = 0.014
@export var min_speed_multiplier: float = 0.35

@export_group("Collection & Grabbing")
@export var start_search_radius: float = 2.4
@export var grab_idle_radius: float = 2.6
@export var collect_tick_interval: float = 0.06
@export var min_move_for_collection: float = 0.03
@export var max_active_projectiles: int = 4

var state: SnowballState = SnowballState.NONE
var snow_amount: float = 0.0
var idle_position: Vector3 = Vector3.ZERO

var _snow_grid: Node = null
var _projectiles_root: Node = null
var _arena_bounds: Rect2 = Rect2(-16.5, -13.5, 33.0, 27.0)

var _visual_radius: float = 0.24
var _ball_mesh: MeshInstance3D = null
var _ball_shadow: MeshInstance3D = null
var _roll_particles: CPUParticles3D = null
var _collect_timer: float = 0.0
var _moved_accum: float = 0.0
var _last_ball_pos: Vector3 = Vector3.ZERO
var _first_person_hold: bool = false


static func compute_speed_multiplier(amount: float, factor: float = 0.014, min_mult: float = 0.35) -> float:
	var clamped := maxf(0.0, amount)
	return clampf(1.0 / (1.0 + clamped * factor), min_mult, 1.0)


static func compute_target_radius(amount: float, max_cap: float = 100.0, r_min: float = 0.24, r_max: float = 0.92) -> float:
	var size_ratio := clampf(amount / maxf(1.0, max_cap), 0.0, 1.0)
	return lerpf(r_min, r_max, pow(size_ratio, 1.0 / 3.0))


func _ready() -> void:
	top_level = true
	add_to_group(&"parlor_meltable")
	_ensure_visuals()
	_hide_visuals()


func setup(snow_grid: Node, projectiles_root: Node, bounds: Rect2 = Rect2(-16.5, -13.5, 33.0, 27.0)) -> void:
	_snow_grid = snow_grid
	_projectiles_root = projectiles_root
	_arena_bounds = bounds
	if not is_in_group(&"parlor_meltable"):
		add_to_group(&"parlor_meltable")


func is_holding() -> bool:
	return state == SnowballState.HOLDING


func has_snowball_on_ground() -> bool:
	return state == SnowballState.IDLE_ON_GROUND


func get_held_snow_amount() -> float:
	return snow_amount if state == SnowballState.HOLDING else 0.0


func get_speed_multiplier() -> float:
	if state != SnowballState.HOLDING:
		return 1.0
	return compute_speed_multiplier(snow_amount, slowdown_factor, min_speed_multiplier)


func get_current_radius() -> float:
	return compute_target_radius(snow_amount, max_snow_amount, min_radius, max_radius)


func get_ball_world_position() -> Vector3:
	return global_position if is_inside_tree() else position


func reset() -> void:
	state = SnowballState.NONE
	snow_amount = 0.0
	idle_position = Vector3.ZERO
	_visual_radius = min_radius
	_collect_timer = 0.0
	_moved_accum = 0.0
	_hide_visuals()
	_emit_state()


## E key interaction:
## - NONE: grab nearby idle snowball, OR create a fresh snowball from real nearby snow.
## - HOLDING: release the snowball onto the floor in front of the player.
## - IDLE_ON_GROUND: grab it if within reach, or create a new one if far away (only if old is gone).
func toggle_interact(player_pos: Vector3, player_forward: Vector3) -> bool:
	var dir := _flat_dir(player_forward)

	if state == SnowballState.HOLDING:
		if snow_amount <= EPSILON:
			state = SnowballState.NONE
			snow_amount = 0.0
			_hide_visuals()
			_emit_state()
			return true
		idle_position = _compute_validated_hold_pos(player_pos, dir)
		state = SnowballState.IDLE_ON_GROUND
		_set_world_pos(idle_position)
		if _roll_particles != null:
			_roll_particles.emitting = false
		_emit_state()
		return true

	if state == SnowballState.IDLE_ON_GROUND:
		var dist_to_idle := Vector2(player_pos.x - idle_position.x, player_pos.z - idle_position.z).length()
		if dist_to_idle <= grab_idle_radius:
			state = SnowballState.HOLDING
			_last_ball_pos = _compute_validated_hold_pos(player_pos, dir)
			_set_world_pos(_last_ball_pos)
			_emit_state()
			return true
		snowball_feedback.emit(&"snowball_too_far")
		return false

	# State == NONE: attempt to create a snowball by collecting real snow near the player
	if _snow_grid == null or not is_instance_valid(_snow_grid):
		return false

	var check_pos := player_pos + dir * 0.9
	var available := float(_snow_grid.call("get_snow_in_radius", check_pos, start_search_radius))
	if available < min_snow_to_start:
		available = float(_snow_grid.call("get_snow_in_radius", player_pos, start_search_radius))
		check_pos = player_pos

	if available < min_snow_to_start:
		snowball_feedback.emit(&"no_snow_nearby")
		return false

	var gathered := float(_snow_grid.call("collect_snow_in_radius", check_pos, start_search_radius, minf(starter_collect_amount, max_snow_amount)))
	if gathered <= EPSILON:
		snowball_feedback.emit(&"no_snow_nearby")
		return false

	snow_amount = gathered
	_visual_radius = get_current_radius()
	state = SnowballState.HOLDING
	_collect_timer = 0.0
	_moved_accum = 0.0
	_last_ball_pos = _compute_validated_hold_pos(player_pos, dir)
	_set_world_pos(_last_ball_pos)
	_show_visuals()
	if _snow_grid.has_method("spawn_snow_burst"):
		_snow_grid.call("spawn_snow_burst", _last_ball_pos + Vector3(0.0, _visual_radius, 0.0), 0.7)
	snowball_created.emit(snow_amount)
	_emit_state()
	return true


## Called each physics tick while player moves. Collects snow strictly while rolling!
func update_snowball(player_pos: Vector3, facing_dir: Vector3, move_dir: Vector3, moved_distance: float, delta: float) -> float:
	if state == SnowballState.NONE:
		_hide_visuals()
		return 0.0

	if state == SnowballState.IDLE_ON_GROUND:
		_set_world_pos(idle_position)
		_smooth_visual_radius(delta)
		if _roll_particles != null:
			_roll_particles.emitting = false
		return 0.0

	var dir := _flat_dir(facing_dir)
	var target_pos := _compute_validated_hold_pos(player_pos, dir)
	var ball_step := Vector2(target_pos.x - _last_ball_pos.x, target_pos.z - _last_ball_pos.z).length()
	_set_world_pos(target_pos)
	_last_ball_pos = target_pos

	# Rotate sphere according to actual movement direction
	var roll_dir := _flat_dir(move_dir) if move_dir.length_squared() > 0.001 else dir
	if _ball_mesh != null and moved_distance > 0.002:
		var roll_axis := Vector3.UP.cross(roll_dir)
		if roll_axis.length_squared() > 0.0001:
			_ball_mesh.rotate(roll_axis.normalized(), moved_distance / maxf(0.18, _visual_radius))

	_smooth_visual_radius(delta)

	# Standing still must NEVER collect snow
	var is_moving := moved_distance > 0.008 or ball_step > 0.01
	var gathered := 0.0
	if is_moving:
		_moved_accum += maxf(moved_distance, ball_step * 0.7)
		_collect_timer += delta
		if _collect_timer >= collect_tick_interval and _moved_accum >= min_move_for_collection:
			_collect_timer = 0.0
			_moved_accum = 0.0
			if _snow_grid != null and is_instance_valid(_snow_grid):
				var headroom := maxf(0.0, max_snow_amount - snow_amount)
				if headroom > EPSILON:
					var collect_r := clampf(get_current_radius() * 1.15 + 0.38, 0.65, 1.55)
					gathered = float(_snow_grid.call("collect_snow_in_radius", target_pos, collect_r, headroom))
					if gathered > EPSILON:
						snow_amount = minf(max_snow_amount, snow_amount + gathered)
						_emit_state()
	else:
		_collect_timer = 0.0
		_moved_accum = 0.0

	if _roll_particles != null:
		_roll_particles.emitting = is_moving and gathered > 0.0
		_roll_particles.position = Vector3(0.0, 0.14, 0.0)

	return gathered


func can_launch() -> bool:
	if state != SnowballState.HOLDING:
		return false
	if snow_amount + EPSILON < min_launch_snow:
		return false
	if _projectiles_root != null and is_instance_valid(_projectiles_root):
		var active := 0
		for child in _projectiles_root.get_children():
			if is_instance_valid(child) and not bool(child.get("is_finished")):
				active += 1
		if active >= max_active_projectiles:
			return false
	return true


func launch(player_pos: Vector3, aim_direction: Vector3) -> SnowballProjectile:
	if not can_launch():
		return null

	var dir := _flat_dir(aim_direction)
	var spawn_pos := _compute_validated_hold_pos(player_pos, dir)
	var launched_amount := snow_amount

	var proj := SnowballProjectileScene.instantiate() as SnowballProjectile
	if _projectiles_root != null and is_instance_valid(_projectiles_root):
		_projectiles_root.add_child(proj)
	proj.position = Vector3(spawn_pos.x, 0.0, spawn_pos.z)
	if proj.is_inside_tree():
		proj.global_position = Vector3(spawn_pos.x, 0.0, spawn_pos.z)
	proj.launch_setup(launched_amount, dir, _snow_grid, _arena_bounds)

	snow_amount = 0.0
	state = SnowballState.NONE
	_visual_radius = min_radius
	_hide_visuals()
	_emit_state()
	snowball_launched.emit(proj, launched_amount)
	return proj


## Called by FireplaceHeatController when the held or idle snowball enters the heat zone.
func apply_heat_melt(amount: float) -> float:
	if amount <= EPSILON or state == SnowballState.NONE or snow_amount <= EPSILON:
		return 0.0
	var lost := minf(snow_amount, amount)
	snow_amount = maxf(0.0, snow_amount - lost)
	if snow_amount <= EPSILON:
		lost += snow_amount
		snow_amount = 0.0
		state = SnowballState.NONE
		_hide_visuals()
	_emit_state()
	return lost


func set_first_person_hold(enabled: bool) -> void:
	_first_person_hold = enabled


func _compute_validated_hold_pos(player_pos: Vector3, dir: Vector3) -> Vector3:
	var r := get_current_radius()
	var base_dist := 1.22 if _first_person_hold else 0.72
	var min_safe := 0.85 if _first_person_hold else 0.45
	var desired_dist := base_dist + r
	var origin := Vector3(player_pos.x, 0.0, player_pos.z)
	var target := origin + dir * desired_dist

	# Validate space in front of player against walls & furniture (Layer 1)
	if is_inside_tree() and get_world_3d() != null:
		var space := get_world_3d().direct_space_state
		if space != null:
			var probe_y := maxf(0.38, r * 0.75)
			var from := Vector3(origin.x, probe_y, origin.z)
			var to := Vector3(target.x, probe_y, target.z) + dir * (r * 0.65)
			var q := PhysicsRayQueryParameters3D.create(from, to, 1)
			var hit := space.intersect_ray(q)
			if not hit.is_empty():
				var hp: Vector3 = hit["position"]
				var hit_dist := Vector2(hp.x - origin.x, hp.z - origin.z).length()
				var safe_dist := clampf(hit_dist - r * 0.78, min_safe, desired_dist)
				target = origin + dir * safe_dist

	# Clamp inside interior arena bounds
	var pad := r + 0.25
	target.x = clampf(target.x, _arena_bounds.position.x + pad, _arena_bounds.end.x - pad)
	target.z = clampf(target.z, _arena_bounds.position.y + pad, _arena_bounds.end.y - pad)
	return target


func _ensure_visuals() -> void:
	if _ball_mesh == null:
		var sphere := SphereMesh.new()
		sphere.radius = 0.5
		sphere.height = 1.0
		sphere.radial_segments = 20
		sphere.rings = 14
		sphere.material = VisualPolish.create_natural_snowball_material()

		_ball_mesh = MeshInstance3D.new()
		_ball_mesh.name = "HeldSnowballMesh"
		_ball_mesh.mesh = sphere
		_ball_mesh.visible = false
		_ball_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		add_child(_ball_mesh)

	if _ball_shadow == null:
		_ball_shadow = VisualPolish.create_contact_shadow(0.55, 0.44, Color(0.06, 0.09, 0.17, 1.0), "SnowballShadow")
		_ball_shadow.visible = false
		add_child(_ball_shadow)

	if _roll_particles == null:
		var flake := SphereMesh.new()
		flake.radius = 0.045
		flake.height = 0.09
		flake.radial_segments = 6
		flake.rings = 4
		var fmat := StandardMaterial3D.new()
		fmat.albedo_color = Color(0.93, 0.96, 0.99, 0.92)
		fmat.roughness = 0.90
		fmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		flake.material = fmat

		_roll_particles = CPUParticles3D.new()
		_roll_particles.name = "SnowRollParticles"
		_roll_particles.emitting = false
		_roll_particles.amount = 14
		_roll_particles.lifetime = 0.42
		_roll_particles.mesh = flake
		_roll_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		_roll_particles.emission_sphere_radius = 0.28
		_roll_particles.direction = Vector3(0.0, 1.0, 0.0)
		_roll_particles.spread = 65.0
		_roll_particles.gravity = Vector3(0.0, -7.0, 0.0)
		_roll_particles.initial_velocity_min = 0.9
		_roll_particles.initial_velocity_max = 2.2
		add_child(_roll_particles)


func _show_visuals() -> void:
	if _ball_mesh != null:
		_ball_mesh.visible = true
		_ball_mesh.scale = Vector3.ONE * (_visual_radius * 2.0)
		_ball_mesh.position = Vector3(0.0, _visual_radius, 0.0)
	_sync_shadow_visual(true)


func _hide_visuals() -> void:
	if _ball_mesh != null:
		_ball_mesh.visible = false
	if _ball_shadow != null:
		_ball_shadow.visible = false
	if _roll_particles != null:
		_roll_particles.emitting = false


func _smooth_visual_radius(delta: float) -> void:
	if _ball_mesh == null:
		return
	var target_r := get_current_radius()
	_visual_radius = lerpf(_visual_radius, target_r, clampf(delta * 10.0, 0.0, 1.0))
	var vis := (state != SnowballState.NONE)
	_ball_mesh.visible = vis
	_ball_mesh.scale = Vector3.ONE * (_visual_radius * 2.0)
	_ball_mesh.position = Vector3(0.0, _visual_radius, 0.0)
	_sync_shadow_visual(vis)


func _sync_shadow_visual(vis: bool) -> void:
	if _ball_shadow == null:
		return
	_ball_shadow.visible = vis
	if not vis:
		return
	var s := maxf(0.45, _visual_radius * 2.25)
	_ball_shadow.scale = Vector3(s, 1.0, s)
	var surf_y := 0.018
	if _snow_grid != null and is_instance_valid(_snow_grid) and _snow_grid.has_method("get_snow_visual_height"):
		surf_y = float(_snow_grid.call("get_snow_visual_height", get_ball_world_position())) + 0.016
	_ball_shadow.position = Vector3(0.0, surf_y, 0.0)


func _set_world_pos(p: Vector3) -> void:
	var flat := Vector3(p.x, 0.0, p.z)
	if is_inside_tree():
		global_position = flat
	else:
		position = flat


func _flat_dir(v: Vector3) -> Vector3:
	var f := Vector3(v.x, 0.0, v.z)
	return f.normalized() if f.length_squared() > 0.0001 else Vector3.FORWARD


func _emit_state() -> void:
	snowball_changed.emit(get_held_snow_amount(), max_snow_amount, state, get_speed_multiplier())
