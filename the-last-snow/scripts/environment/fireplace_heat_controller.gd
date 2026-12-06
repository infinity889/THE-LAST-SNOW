class_name FireplaceHeatController
extends Node3D

## Controls the Victorian fireplace's dynamic heat zone:
## melts floor snow inside the heat radius, shrinks held/idle snowballs brought
## near the hearth, updates RoomEnvironment fireplace illumination, and exposes
## add_fuel(amount) for future Mouse Saboteur enemies.

signal fuel_changed(current_fuel: float, heat_radius: float)
signal snow_melted(ground_melted: float, snowball_melted: float)

@export_group("Heat Zone Tuning")
@export var base_heat_radius: float = 3.8
@export var base_melting_rate: float = 0.30
@export var maximum_heat_radius: float = 6.8
@export var maximum_melting_rate: float = 0.90
@export var current_fuel_level: float = 0.0
@export var fuel_decay_per_second: float = 0.015

@export_group("Snowball Melting")
@export var snowball_base_melt_rate: float = 5.5
@export var snowball_max_melt_rate: float = 12.5
@export var tick_interval: float = 0.25

var is_melting_active: bool = false

var _parlor: Node = null
var _snow_grid: Node = null
var _heat_origin: Vector3 = Vector3(12.2, 0.0, 4.6)
var _fire_particles_origin: Vector3 = Vector3(14.8, 0.95, 4.6)
var _tick_accum: float = 0.0
var _ember_particles: CPUParticles3D = null


func configure(parlor: Node, snow_grid: Node) -> void:
	_parlor = parlor
	_snow_grid = snow_grid
	if parlor != null and parlor.has_method("get_marker_position"):
		var ho: Vector3 = parlor.call("get_marker_position", "HeatZone_Origin")
		if ho != Vector3.ZERO:
			_heat_origin = Vector3(ho.x, 0.0, ho.z)
		var fpo: Vector3 = parlor.call("get_marker_position", "Fire_Particles_Origin")
		if fpo != Vector3.ZERO:
			_fire_particles_origin = fpo
	_ensure_embers()
	reset_state()


func reset_state() -> void:
	current_fuel_level = 0.0
	is_melting_active = false
	_tick_accum = 0.0
	if _ember_particles != null:
		_ember_particles.emitting = true
		_ember_particles.amount = 10


func set_melting_active(active: bool) -> void:
	is_melting_active = active
	if _parlor != null:
		if active:
			if _parlor.has_method("set_fireplace_heat_level"):
				_parlor.call("set_fireplace_heat_level", current_fuel_level)
			if _parlor.has_method("set_heat_zone_visual_radius"):
				_parlor.call("set_heat_zone_visual_radius", get_current_heat_radius())
			if _parlor.has_method("set_heat_ring_visible"):
				_parlor.call("set_heat_ring_visible", true)
		else:
			if _parlor.has_method("set_heat_ring_visible"):
				_parlor.call("set_heat_ring_visible", false)
	if _ember_particles != null:
		_ember_particles.emitting = true


func get_current_heat_radius() -> float:
	return lerpf(base_heat_radius, maximum_heat_radius, clampf(current_fuel_level, 0.0, 1.0))


func get_current_melting_rate() -> float:
	return lerpf(base_melting_rate, maximum_melting_rate, clampf(current_fuel_level, 0.0, 1.0))


func get_current_snowball_melt_rate() -> float:
	return lerpf(snowball_base_melt_rate, snowball_max_melt_rate, clampf(current_fuel_level, 0.0, 1.0))


func get_heat_origin() -> Vector3:
	return _heat_origin


## Public interface for future Mouse Saboteur enemies delivering wooden pieces.
func add_fuel(amount: float) -> void:
	if amount <= 0.0:
		return
	current_fuel_level = clampf(current_fuel_level + amount, 0.0, 1.0)
	if _parlor != null:
		if _parlor.has_method("set_fireplace_heat_level"):
			_parlor.call("set_fireplace_heat_level", current_fuel_level)
		if _parlor.has_method("set_heat_zone_visual_radius"):
			_parlor.call("set_heat_zone_visual_radius", get_current_heat_radius())
	fuel_changed.emit(current_fuel_level, get_current_heat_radius())


func _process(delta: float) -> void:
	if not is_melting_active or delta <= 0.0:
		return

	if current_fuel_level > 0.0 and fuel_decay_per_second > 0.0:
		current_fuel_level = maxf(0.0, current_fuel_level - fuel_decay_per_second * delta)
		if _parlor != null:
			if _parlor.has_method("set_fireplace_heat_level"):
				_parlor.call("set_fireplace_heat_level", current_fuel_level)
			if _parlor.has_method("set_heat_zone_visual_radius"):
				_parlor.call("set_heat_zone_visual_radius", get_current_heat_radius())

	_tick_accum += delta
	var step := maxf(0.05, tick_interval)
	while _tick_accum >= step:
		_tick_accum -= step
		step_melting(step)


func step_melting(step_dt: float) -> void:
	var radius := get_current_heat_radius()
	var ground_melted := 0.0
	if _snow_grid != null and is_instance_valid(_snow_grid) and _snow_grid.has_method("melt_snow_in_radius"):
		ground_melted = float(_snow_grid.call("melt_snow_in_radius", _heat_origin, radius, get_current_melting_rate() * step_dt))

	var snowball_melted := 0.0
	if is_inside_tree():
		var sb_loss := get_current_snowball_melt_rate() * step_dt
		for node in get_tree().get_nodes_in_group(&"parlor_meltable"):
			if not is_instance_valid(node) or not (node is Node3D):
				continue
			if node.has_method("apply_fireplace_wall_heat") and node.has_method("get_distance_to_surface_xz"):
				var wall_d := float(node.call("get_distance_to_surface_xz", _heat_origin))
				if wall_d <= radius:
					snowball_melted += float(node.call("apply_fireplace_wall_heat", current_fuel_level, step_dt))
				continue
			if not node.has_method("apply_heat_melt"):
				continue
			var pos := (node as Node3D).global_position
			var flat_d := Vector2(pos.x - _heat_origin.x, pos.z - _heat_origin.z).length()
			if flat_d <= radius:
				snowball_melted += float(node.call("apply_heat_melt", sb_loss))

	if ground_melted > 0.0 or snowball_melted > 0.0:
		snow_melted.emit(ground_melted, snowball_melted)


func _ensure_embers() -> void:
	if _ember_particles != null:
		_ember_particles.global_position = _fire_particles_origin
		return
	var ember_mesh := BoxMesh.new()
	ember_mesh.size = Vector3(0.08, 0.08, 0.08)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.56, 0.16, 0.92)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ember_mesh.material = mat

	_ember_particles = CPUParticles3D.new()
	_ember_particles.name = "FireplaceEmbers"
	_ember_particles.amount = 14
	_ember_particles.lifetime = 1.6
	_ember_particles.mesh = ember_mesh
	_ember_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_ember_particles.emission_box_extents = Vector3(0.35, 0.25, 0.75)
	_ember_particles.direction = Vector3(-0.35, 1.0, 0.0)
	_ember_particles.spread = 28.0
	_ember_particles.gravity = Vector3(0.0, 0.6, 0.0)
	_ember_particles.initial_velocity_min = 0.6
	_ember_particles.initial_velocity_max = 1.5
	_ember_particles.scale_amount_min = 0.5
	_ember_particles.scale_amount_max = 1.15
	add_child(_ember_particles)
	_ember_particles.global_position = _fire_particles_origin
