class_name WindowSnowSource
extends Node3D

## Controls fresh winter snowfall entering through the single broken Victorian window.
## Disabled while the window is intact; once broken, emits visual snowfall particles
## and triggers periodic wind gusts that deposit real snow into SnowGridSystem near
## Snow_Accumulation_Zone up to a tactical cap so the room never floods automatically.

signal snow_gust_triggered(added_snow: float)

@export_group("Snow Replenishment")
@export var gust_interval: float = 20.0
@export var gust_snow_amount: float = 25.0
@export var accumulation_radius: float = 3.2
@export var max_zone_snow: float = 65.0
@export var initial_gust_delay: float = 12.0

var is_enabled: bool = false
var is_accumulation_active: bool = false

var _parlor: Node = null
var _snow_grid: Node = null
var _window_source_pos: Vector3 = Vector3(16.15, 4.25, -5.2)
var _accumulation_pos: Vector3 = Vector3(13.2, 0.0, -5.2)

var _gust_timer: float = 12.0
var _gust_visual_timer: float = 0.0
var _curtain_phase: float = 0.0
var _snowfall_particles: CPUParticles3D = null
var _gust_particles: CPUParticles3D = null


func configure(parlor: Node, snow_grid: Node) -> void:
	_parlor = parlor
	_snow_grid = snow_grid
	if parlor != null and parlor.has_method("get_marker_position"):
		var ws: Vector3 = parlor.call("get_marker_position", "Snow_Window_Source")
		if ws != Vector3.ZERO:
			_window_source_pos = ws
		var az: Vector3 = parlor.call("get_marker_position", "Snow_Accumulation_Zone")
		if az != Vector3.ZERO:
			_accumulation_pos = Vector3(az.x, 0.0, az.z)
	_ensure_particles()
	reset_state()


func reset_state() -> void:
	is_enabled = false
	is_accumulation_active = false
	_gust_timer = initial_gust_delay
	_gust_visual_timer = 0.0
	if _snowfall_particles != null:
		_snowfall_particles.emitting = false
	if _gust_particles != null:
		_gust_particles.emitting = false


## Enables visual snowfall through the broken window (called at Window Break in Intro).
## Set accumulate = true once gameplay starts so gusts replenish SnowGridSystem.
func set_window_snow_enabled(visual_enabled: bool, accumulate_enabled: bool = true) -> void:
	is_enabled = visual_enabled
	is_accumulation_active = visual_enabled and accumulate_enabled
	if _snowfall_particles != null:
		_snowfall_particles.emitting = is_enabled


func _process(delta: float) -> void:
	if not is_enabled:
		return

	_curtain_phase += delta * 2.8
	if _gust_visual_timer > 0.0:
		_gust_visual_timer = maxf(0.0, _gust_visual_timer - delta)
		var gust_strength := clampf(_gust_visual_timer / 2.2, 0.15, 1.0)
		if _parlor != null and _parlor.has_method("set_curtain_gust"):
			_parlor.call("set_curtain_gust", gust_strength, _curtain_phase * 2.1)
	else:
		if _parlor != null and _parlor.has_method("set_curtain_gust"):
			_parlor.call("set_curtain_gust", 0.24, _curtain_phase)

	if not is_accumulation_active:
		return

	_gust_timer -= delta
	if _gust_timer <= 0.0:
		_gust_timer = gust_interval
		trigger_snow_gust()


func trigger_snow_gust() -> float:
	if not is_enabled or _snow_grid == null or not is_instance_valid(_snow_grid):
		return 0.0

	_gust_visual_timer = 2.4
	if _gust_particles != null:
		_gust_particles.restart()
		_gust_particles.emitting = true

	var existing := float(_snow_grid.call("get_snow_in_radius", _accumulation_pos, accumulation_radius))
	var room_left := maxf(0.0, max_zone_snow - existing)
	var added := 0.0
	if room_left > 0.25:
		var deposit_amount := minf(gust_snow_amount, room_left)
		added = float(_snow_grid.call("add_snow_in_radius", _accumulation_pos, accumulation_radius, deposit_amount))
		if added > 0.1 and _snow_grid.has_method("spawn_snow_burst"):
			_snow_grid.call("spawn_snow_burst", _accumulation_pos + Vector3(0.0, 0.3, 0.0), 1.0)

	snow_gust_triggered.emit(added)
	return added


func _ensure_particles() -> void:
	var flake_mesh := BoxMesh.new()
	flake_mesh.size = Vector3(0.09, 0.09, 0.09)
	var flake_mat := StandardMaterial3D.new()
	flake_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flake_mat.albedo_color = Color(0.90, 0.96, 1.0, 0.88)
	flake_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flake_mesh.material = flake_mat

	if _snowfall_particles == null:
		_snowfall_particles = CPUParticles3D.new()
		_snowfall_particles.name = "WindowSnowfallParticles"
		_snowfall_particles.emitting = false
		_snowfall_particles.amount = 36
		_snowfall_particles.lifetime = 2.6
		_snowfall_particles.mesh = flake_mesh
		_snowfall_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		_snowfall_particles.emission_box_extents = Vector3(0.25, 1.1, 1.55)
		_snowfall_particles.direction = Vector3(-0.85, -0.45, 0.05)
		_snowfall_particles.spread = 28.0
		_snowfall_particles.gravity = Vector3(-0.35, -1.6, 0.0)
		_snowfall_particles.initial_velocity_min = 1.4
		_snowfall_particles.initial_velocity_max = 2.8
		_snowfall_particles.scale_amount_min = 0.6
		_snowfall_particles.scale_amount_max = 1.25
		add_child(_snowfall_particles)
	_snowfall_particles.global_position = _window_source_pos

	if _gust_particles == null:
		_gust_particles = CPUParticles3D.new()
		_gust_particles.name = "WindowSnowGustParticles"
		_gust_particles.one_shot = true
		_gust_particles.explosiveness = 0.55
		_gust_particles.emitting = false
		_gust_particles.amount = 28
		_gust_particles.lifetime = 1.65
		_gust_particles.mesh = flake_mesh
		_gust_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		_gust_particles.emission_box_extents = Vector3(0.25, 1.0, 1.5)
		_gust_particles.direction = Vector3(-0.92, -0.35, 0.0)
		_gust_particles.spread = 24.0
		_gust_particles.gravity = Vector3(-0.6, -2.1, 0.0)
		_gust_particles.initial_velocity_min = 3.2
		_gust_particles.initial_velocity_max = 5.6
		_gust_particles.scale_amount_min = 0.8
		_gust_particles.scale_amount_max = 1.5
		add_child(_gust_particles)
	_gust_particles.global_position = _window_source_pos
