class_name SnowGridSystem
extends Node3D

## Dynamic snow surface system for the 33 x 27 m Victorian Christmas parlor.
## Stores logical snow cells in contiguous typed arrays and renders organic,
## connected snow patches via a single Compatibility-safe MultiMeshInstance3D
## with per-cell jitter, soft mound geometry, pale-blue/white depth tinting,
## and dirty-cell-only updates.

enum SurfaceState {
	WOOD = 0,
	SNOW = 1,
	ICE = 2,
}

const EPSILON := 0.0001

signal snow_changed(total_snow: float)
signal cells_updated(indices: PackedInt32Array)

@export_group("Grid Dimensions")
@export var arena_bounds: Rect2 = Rect2(-16.5, -13.5, 33.0, 27.0)
@export var cell_size: float = 0.5
@export var cell_capacity: float = 1.0

@export_group("Gameplay Tuning")
@export var initial_snow_budget: float = 520.0
@export var deep_snow_speed_multiplier: float = 0.45
@export var clean_floor_speed_multiplier: float = 1.0

@export_group("Snow Visuals")
@export var snow_deep_color: Color = Color(0.96, 0.99, 1.0, 1.0)
@export var snow_thin_color: Color = Color(0.79, 0.90, 0.99, 1.0)
@export var snow_warm_edge_color: Color = Color(0.87, 0.93, 0.98, 1.0)
@export var max_visual_thickness: float = 0.24

var columns: int = 66
var rows: int = 54

var _snow_amount: PackedFloat32Array = PackedFloat32Array()
var _target_initial_snow: PackedFloat32Array = PackedFloat32Array()
var _surface_state: PackedByteArray = PackedByteArray()
var _heat_exposure: PackedFloat32Array = PackedFloat32Array()
var _blocked: PackedByteArray = PackedByteArray()

# Deterministic per-cell organic visual variation (no visible square grid)
var _cell_jitter_x: PackedFloat32Array = PackedFloat32Array()
var _cell_jitter_z: PackedFloat32Array = PackedFloat32Array()
var _cell_rot_y: PackedFloat32Array = PackedFloat32Array()
var _cell_scale_var: PackedFloat32Array = PackedFloat32Array()
var _cell_color_var: PackedFloat32Array = PackedFloat32Array()

var _total_snow: float = 0.0
var _layout_prepared: bool = false
var _initial_generated: bool = false

var _visuals_root: Node3D = null
var _effects_root: Node3D = null
var _snow_mm_instance: MultiMeshInstance3D = null
var _sparkle_particles: CPUParticles3D = null
var _burst_pool: Array[CPUParticles3D] = []
var _burst_cursor: int = 0

var _exclusion_zones: Array[Dictionary] = []
var _route_polylines: Array[PackedVector3Array] = []
var _heat_origin: Vector3 = Vector3(12.2, 0.0, 4.6)
var _heat_exclusion_radius: float = 3.8
var _globe_origin: Vector3 = Vector3(-8.2, 0.0, 9.6)
var _window_zone: Vector3 = Vector3(13.2, 0.0, -5.2)


func _ready() -> void:
	_allocate_grid()
	_build_visual_nodes()
	_refresh_all_visuals()


func configure_from_environment(parlor: Node) -> void:
	if parlor == null:
		return
	if parlor.has_method("get_arena_bounds"):
		arena_bounds = parlor.call("get_arena_bounds")
	if parlor.has_method("get_furniture_exclusion_zones"):
		_exclusion_zones = parlor.call("get_furniture_exclusion_zones")
	if parlor.has_method("get_invasion_routes"):
		_route_polylines.clear()
		var routes_dict: Dictionary = parlor.call("get_invasion_routes")
		for key in routes_dict.keys():
			var pts: PackedVector3Array = routes_dict[key]
			if not pts.is_empty():
				_route_polylines.append(pts)
	if parlor.has_method("get_marker_position"):
		var h_pos: Vector3 = parlor.call("get_marker_position", "HeatZone_Origin")
		if h_pos != Vector3.ZERO:
			_heat_origin = h_pos
		var g_pos: Vector3 = parlor.call("get_marker_position", "SnowGlobe_Magic_Origin")
		if g_pos != Vector3.ZERO:
			_globe_origin = g_pos
		var w_pos: Vector3 = parlor.call("get_marker_position", "Snow_Accumulation_Zone")
		if w_pos != Vector3.ZERO:
			_window_zone = w_pos

	_allocate_grid()
	_build_visual_nodes()
	prepare_initial_snow_layout()
	reset_snow()


func _allocate_grid() -> void:
	columns = maxi(8, int(roundf(arena_bounds.size.x / maxf(0.1, cell_size))))
	rows = maxi(8, int(roundf(arena_bounds.size.y / maxf(0.1, cell_size))))
	var count := columns * rows

	_snow_amount.resize(count)
	_target_initial_snow.resize(count)
	_surface_state.resize(count)
	_heat_exposure.resize(count)
	_blocked.resize(count)
	_cell_jitter_x.resize(count)
	_cell_jitter_z.resize(count)
	_cell_rot_y.resize(count)
	_cell_scale_var.resize(count)
	_cell_color_var.resize(count)

	_snow_amount.fill(0.0)
	_target_initial_snow.fill(0.0)
	_surface_state.fill(SurfaceState.WOOD)
	_heat_exposure.fill(0.0)
	_blocked.fill(0)

	# Deterministic hash per cell for organic jitter, rotation, scale, and tint
	for cz in range(rows):
		for cx in range(columns):
			var idx := cz * columns + cx
			var h1 := _hash2(cx, cz, 17)
			var h2 := _hash2(cx, cz, 53)
			var h3 := _hash2(cx, cz, 97)
			var h4 := _hash2(cx, cz, 131)
			var h5 := _hash2(cx, cz, 193)
			_cell_jitter_x[idx] = (h1 * 2.0 - 1.0) * cell_size * 0.28
			_cell_jitter_z[idx] = (h2 * 2.0 - 1.0) * cell_size * 0.28
			_cell_rot_y[idx] = h3 * TAU
			_cell_scale_var[idx] = lerpf(0.92, 1.24, h4)
			_cell_color_var[idx] = h5

	if _snow_mm_instance != null and _snow_mm_instance.multimesh != null:
		_snow_mm_instance.multimesh.instance_count = count

	_layout_prepared = false
	_initial_generated = false
	_total_snow = 0.0


func prepare_initial_snow_layout() -> void:
	if _snow_amount.is_empty():
		_allocate_grid()

	var count := columns * rows
	_blocked.fill(0)
	_target_initial_snow.fill(0.0)

	# Mark wall margin & furniture/castle exclusion cells as blocked
	var margin := 0.85
	var min_x := arena_bounds.position.x + margin
	var max_x := arena_bounds.end.x - margin
	var min_z := arena_bounds.position.y + margin
	var max_z := arena_bounds.end.y - margin

	for cz in range(rows):
		for cx in range(columns):
			var idx := cz * columns + cx
			var wp := cell_to_world(Vector2i(cx, cz))
			if wp.x < min_x or wp.x > max_x or wp.z < min_z or wp.z > max_z:
				_blocked[idx] = 1
				continue
			if _is_inside_exclusion(wp):
				_blocked[idx] = 1

	# Organic snow distribution: covers enemy routes (A/B/C), central drifts around
	# the toy castle, globe shatter zone, and tactical side drifts, while keeping
	# fireplace heat zone clear and avoiding rigid square edges.
	var tactical_drifts: Array[Dictionary] = [
		{"pos": Vector3(_globe_origin.x + 2.4, 0.0, _globe_origin.z - 2.4), "radius": 4.2, "weight": 0.95},
		{"pos": Vector3(-5.8, 0.0, 4.2), "radius": 3.8, "weight": 0.92},
		{"pos": Vector3(4.5, 0.0, 3.8), "radius": 3.3, "weight": 0.80},
		{"pos": Vector3(0.0, 0.0, -5.8), "radius": 3.5, "weight": 0.88},
		{"pos": Vector3(-8.5, 0.0, -1.2), "radius": 3.2, "weight": 0.82},
		{"pos": Vector3(6.8, 0.0, -3.5), "radius": 3.4, "weight": 0.85},
		{"pos": Vector3(0.0, 0.0, 4.8), "radius": 3.4, "weight": 0.90},
	]

	var weights := PackedFloat32Array()
	weights.resize(count)
	weights.fill(0.0)

	for cz in range(rows):
		for cx in range(columns):
			var idx := cz * columns + cx
			if _blocked[idx] == 1:
				continue
			var wp := cell_to_world(Vector2i(cx, cz))

			# Keep fireplace melting hearth mostly clear initially
			var heat_d := _flat_dist(wp, _heat_origin)
			if heat_d < _heat_exclusion_radius:
				continue

			# Subtle organic multi-sine noise so drift edges look natural & fluffy
			var organic_noise := (
				sin(wp.x * 0.43 + wp.z * 0.27) * 0.25
				+ cos(wp.x * 0.29 - wp.z * 0.51) * 0.25
				+ sin((wp.x + wp.z) * 0.71) * 0.12
			) # approx [-0.62, +0.62]

			var w := 0.0
			# 1. Invasion route snow (strategic defense that players risk clearing!)
			for poly in _route_polylines:
				var d := _dist_to_polyline(wp, poly)
				var eff_rad := 2.65 + organic_noise * 0.85
				if d < eff_rad:
					var rw := clampf(1.0 - (d / eff_rad) * 0.68, 0.22, 1.0)
					w = maxf(w, rw)

			# 2. Tactical side & central drifts
			for drift in tactical_drifts:
				var d := _flat_dist(wp, drift["pos"])
				var eff_rad := float(drift["radius"]) + organic_noise * 0.9
				if d < eff_rad:
					var dw := float(drift["weight"]) * clampf(1.0 - (d / eff_rad) * 0.72, 0.18, 1.0)
					w = maxf(w, dw)

			# 3. Soft taper near fireplace perimeter
			if heat_d < _heat_exclusion_radius + 2.2:
				var fade := clampf((heat_d - _heat_exclusion_radius) / 2.2, 0.0, 1.0)
				w *= fade

			if w > 0.16:
				weights[idx] = w * clampf(0.82 + organic_noise * 0.28, 0.45, 1.15)

	# Distribute initial_snow_budget proportionally with capacity clamping
	var remaining := initial_snow_budget
	for _iter in range(10):
		if remaining <= EPSILON:
			break
		var wsum := 0.0
		for i in range(count):
			if weights[i] > 0.0 and _target_initial_snow[i] < cell_capacity - EPSILON:
				wsum += weights[i]
		if wsum <= EPSILON:
			break
		var added := 0.0
		for i in range(count):
			if weights[i] <= 0.0:
				continue
			var headroom := cell_capacity - _target_initial_snow[i]
			if headroom <= EPSILON:
				continue
			var share := remaining * (weights[i] / wsum)
			var delta_snow := minf(headroom, share)
			_target_initial_snow[i] += delta_snow
			added += delta_snow
		remaining -= added
		if added <= EPSILON:
			break

	_layout_prepared = true


## Clears all snow on the floor so the wooden parquet is completely clean
## (pre-cinematic Christmas Eve state).
func reset_snow() -> void:
	if _snow_amount.is_empty():
		_allocate_grid()
	_snow_amount.fill(0.0)
	_surface_state.fill(SurfaceState.WOOD)
	_heat_exposure.fill(0.0)
	_total_snow = 0.0
	_initial_generated = false
	_refresh_all_visuals()
	set_sparkles_enabled(false)
	snow_changed.emit(_total_snow)


## Organically expands real gameplay snow from the snow globe origin during
## Intro Scene 5. Safe to call repeatedly as wave_radius increases; never
## exceeds each cell's target initial snow amount.
func expand_magical_snow_wave(origin: Vector3, wave_radius: float, feather: float = 2.6) -> float:
	if not _layout_prepared:
		prepare_initial_snow_layout()
	if wave_radius <= 0.0:
		return 0.0

	var dirty := PackedInt32Array()
	var added_total := 0.0
	var count := columns * rows

	for i in range(count):
		var target := _target_initial_snow[i]
		if target <= EPSILON or _snow_amount[i] >= target - EPSILON:
			continue
		var wp := cell_to_world(Vector2i(i % columns, i / columns))
		var dx := wp.x - origin.x
		var dz := wp.z - origin.z
		var dist := sqrt(dx * dx + dz * dz)
		var angle := atan2(dz, dx)
		# Organic magic wave edge distortion (avoids rigid circular/square front)
		var wave_wobble := (
			sin(angle * 5.0 + dist * 0.25) * 1.15
			+ cos(angle * 3.0 - dist * 0.18) * 0.85
		)
		var effective_r := wave_radius + wave_wobble
		if dist <= effective_r:
			var fill_t := clampf((effective_r - dist) / maxf(0.4, feather), 0.0, 1.0)
			var desired := target * fill_t
			if desired > _snow_amount[i] + EPSILON:
				var delta := desired - _snow_amount[i]
				_snow_amount[i] = desired
				_surface_state[i] = SurfaceState.SNOW
				_total_snow += delta
				added_total += delta
				dirty.append(i)

	if not dirty.is_empty():
		_update_visual_cells(dirty)
		cells_updated.emit(dirty)
		snow_changed.emit(_total_snow)
		if _total_snow > 15.0:
			set_sparkles_enabled(true)

	return added_total


## Idempotently guarantees the full initial gameplay snow distribution exists.
## Safe to call both after a partial intro wave and when skipping the intro:
## never duplicates or doubles already-generated snow.
func generate_initial_snow() -> void:
	if not _layout_prepared:
		prepare_initial_snow_layout()
	if _initial_generated:
		return

	var dirty := PackedInt32Array()
	var count := columns * rows
	for i in range(count):
		var target := _target_initial_snow[i]
		if target > EPSILON and _snow_amount[i] < target - EPSILON:
			var delta := target - _snow_amount[i]
			_snow_amount[i] = target
			_surface_state[i] = SurfaceState.SNOW
			_total_snow += delta
			dirty.append(i)

	_initial_generated = true
	if not dirty.is_empty():
		_update_visual_cells(dirty)
		cells_updated.emit(dirty)
		snow_changed.emit(_total_snow)
	set_sparkles_enabled(_total_snow > 5.0)


func world_to_cell(world_position: Vector3) -> Vector2i:
	var cx := clampi(floori((world_position.x - arena_bounds.position.x) / cell_size), 0, columns - 1)
	var cz := clampi(floori((world_position.z - arena_bounds.position.y) / cell_size), 0, rows - 1)
	return Vector2i(cx, cz)


func cell_to_world(cell: Vector2i) -> Vector3:
	var wx := arena_bounds.position.x + (float(cell.x) + 0.5) * cell_size
	var wz := arena_bounds.position.y + (float(cell.y) + 0.5) * cell_size
	return Vector3(wx, 0.0, wz)


func is_valid_cell(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.x < columns and cell.y >= 0 and cell.y < rows


func get_snow_amount(world_position: Vector3) -> float:
	if _snow_amount.is_empty():
		return 0.0
	var c := world_to_cell(world_position)
	return _snow_amount[c.y * columns + c.x]


func get_snow_depth(world_position: Vector3) -> float:
	if cell_capacity <= EPSILON:
		return 0.0
	return clampf(get_snow_amount(world_position) / cell_capacity, 0.0, 1.0)


func get_snow_in_radius(world_position: Vector3, radius: float) -> float:
	if radius <= 0.0 or _snow_amount.is_empty():
		return 0.0
	var sum := 0.0
	for idx in _get_cells_in_radius_sorted(world_position, radius):
		if _surface_state[idx] == SurfaceState.SNOW:
			sum += _snow_amount[idx]
	return sum


func get_total_snow() -> float:
	return _total_snow


func add_snow(world_position: Vector3, amount: float) -> float:
	if amount <= EPSILON or _snow_amount.is_empty():
		return 0.0
	var c := world_to_cell(world_position)
	var idx := c.y * columns + c.x
	if _blocked[idx] == 1 or _surface_state[idx] == SurfaceState.ICE:
		return 0.0
	var headroom := maxf(0.0, cell_capacity - _snow_amount[idx])
	var added := minf(headroom, amount)
	if added <= EPSILON:
		return 0.0
	_snow_amount[idx] += added
	_surface_state[idx] = SurfaceState.SNOW
	_total_snow += added
	var dirty := PackedInt32Array([idx])
	_update_visual_cells(dirty)
	cells_updated.emit(dirty)
	snow_changed.emit(_total_snow)
	return added


func remove_snow(world_position: Vector3, amount: float) -> float:
	if amount <= EPSILON or _snow_amount.is_empty():
		return 0.0
	var c := world_to_cell(world_position)
	var idx := c.y * columns + c.x
	if _surface_state[idx] != SurfaceState.SNOW:
		return 0.0
	var available := _snow_amount[idx]
	if available <= EPSILON:
		return 0.0
	var removed := minf(available, amount)
	_snow_amount[idx] = maxf(0.0, available - removed)
	if _snow_amount[idx] <= EPSILON:
		removed += _snow_amount[idx]
		_snow_amount[idx] = 0.0
		_surface_state[idx] = SurfaceState.WOOD
	_total_snow = maxf(0.0, _total_snow - removed)
	var dirty := PackedInt32Array([idx])
	_update_visual_cells(dirty)
	cells_updated.emit(dirty)
	snow_changed.emit(_total_snow)
	return removed


func collect_snow_in_radius(world_position: Vector3, radius: float, max_amount: float) -> float:
	if max_amount <= EPSILON or radius <= 0.0 or _snow_amount.is_empty():
		return 0.0
	var candidates := _get_cells_in_radius_sorted(world_position, radius)
	var collected := 0.0
	var dirty := PackedInt32Array()

	for idx in candidates:
		if collected >= max_amount - EPSILON:
			break
		if _surface_state[idx] != SurfaceState.SNOW:
			continue
		var available := _snow_amount[idx]
		if available <= EPSILON:
			continue
		var take := minf(available, max_amount - collected)
		_snow_amount[idx] = maxf(0.0, available - take)
		if _snow_amount[idx] <= EPSILON:
			var dust := _snow_amount[idx]
			if collected + take + dust <= max_amount + EPSILON:
				take += dust
			_snow_amount[idx] = 0.0
			_surface_state[idx] = SurfaceState.WOOD
		collected += take
		dirty.append(idx)

	if not dirty.is_empty():
		_recompute_total_snow()
		_update_visual_cells(dirty)
		cells_updated.emit(dirty)
		snow_changed.emit(_total_snow)
	return collected


func add_snow_in_radius(
	world_position: Vector3,
	radius: float,
	amount: float,
	max_cell_cap_override: float = -1.0
) -> float:
	if amount <= EPSILON or radius <= 0.0 or _snow_amount.is_empty():
		return 0.0
	var cap := cell_capacity if max_cell_cap_override <= 0.0 else minf(cell_capacity, max_cell_cap_override)
	var candidates := _get_cells_in_radius_sorted(world_position, radius)
	if candidates.is_empty():
		return 0.0

	# Organic radial falloff weights so scattered / gust snow forms soft natural piles
	var valid_indices := PackedInt32Array()
	var valid_weights := PackedFloat32Array()
	for idx in candidates:
		if _blocked[idx] == 1 or _surface_state[idx] == SurfaceState.ICE:
			continue
		if _snow_amount[idx] >= cap - EPSILON:
			continue
		var wp := cell_to_world(Vector2i(idx % columns, idx / columns))
		var d := _flat_dist(wp, world_position)
		var w := clampf(1.0 - (d / maxf(0.25, radius)) * 0.65, 0.25, 1.0)
		valid_indices.append(idx)
		valid_weights.append(w)

	if valid_indices.is_empty():
		return 0.0

	var placed := 0.0
	var remaining := amount
	var dirty_map: Dictionary = {}

	for _pass in range(4):
		if remaining <= EPSILON:
			break
		var wsum := 0.0
		for k in range(valid_indices.size()):
			var idx := valid_indices[k]
			if _snow_amount[idx] < cap - EPSILON:
				wsum += valid_weights[k]
		if wsum <= EPSILON:
			break
		var step_added := 0.0
		for k in range(valid_indices.size()):
			var idx := valid_indices[k]
			var headroom := cap - _snow_amount[idx]
			if headroom <= EPSILON:
				continue
			var add := minf(headroom, remaining * (valid_weights[k] / wsum))
			if add <= EPSILON:
				continue
			_snow_amount[idx] += add
			_surface_state[idx] = SurfaceState.SNOW
			step_added += add
			placed += add
			dirty_map[idx] = true
		remaining -= step_added
		if step_added <= EPSILON:
			break

	if not dirty_map.is_empty():
		var dirty := PackedInt32Array()
		for idx_key in dirty_map.keys():
			dirty.append(int(idx_key))
		_recompute_total_snow()
		_update_visual_cells(dirty)
		cells_updated.emit(dirty)
		snow_changed.emit(_total_snow)
	return placed


func melt_snow_in_radius(world_position: Vector3, radius: float, amount_per_cell: float) -> float:
	if radius <= 0.0 or amount_per_cell <= EPSILON or _snow_amount.is_empty():
		return 0.0
	var candidates := _get_cells_in_radius_sorted(world_position, radius)
	var melted := 0.0
	var dirty := PackedInt32Array()

	for idx in candidates:
		var wp := cell_to_world(Vector2i(idx % columns, idx / columns))
		var dist_ratio := clampf(_flat_dist(wp, world_position) / maxf(0.1, radius), 0.0, 1.0)
		# Stronger melting near the hearth, softer near outer radius
		var heat_factor := lerpf(1.0, 0.35, dist_ratio)
		_heat_exposure[idx] = maxf(_heat_exposure[idx], heat_factor)
		if _surface_state[idx] != SurfaceState.SNOW:
			continue
		var cur := _snow_amount[idx]
		if cur <= EPSILON:
			continue
		var loss := minf(cur, amount_per_cell * heat_factor)
		_snow_amount[idx] = maxf(0.0, cur - loss)
		if _snow_amount[idx] <= EPSILON:
			loss += _snow_amount[idx]
			_snow_amount[idx] = 0.0
			_surface_state[idx] = SurfaceState.WOOD
		melted += loss
		dirty.append(idx)

	if not dirty.is_empty():
		_recompute_total_snow()
		_update_visual_cells(dirty)
		cells_updated.emit(dirty)
		snow_changed.emit(_total_snow)
	return melted


## Returns the enemy movement speed multiplier at world_position:
## 1.0 on clean wooden parquet, smoothly interpolating to 0.45 in deep snow.
func get_surface_speed_multiplier(world_position: Vector3) -> float:
	if _snow_amount.is_empty():
		return clean_floor_speed_multiplier
	# Sample a tight 3x3 smoothed neighborhood so movement speed transitions cleanly
	var center := world_to_cell(world_position)
	var center_idx := center.y * columns + center.x
	var depth := clampf(_snow_amount[center_idx] / maxf(EPSILON, cell_capacity), 0.0, 1.0)
	if _surface_state[center_idx] != SurfaceState.SNOW:
		return clean_floor_speed_multiplier
	return lerpf(clean_floor_speed_multiplier, deep_snow_speed_multiplier, depth)


func set_sparkles_enabled(enabled: bool) -> void:
	if _sparkle_particles != null:
		_sparkle_particles.emitting = enabled


func spawn_snow_burst(world_position: Vector3, intensity: float = 1.0) -> void:
	if _burst_pool.is_empty():
		return
	var p := _burst_pool[_burst_cursor]
	_burst_cursor = (_burst_cursor + 1) % _burst_pool.size()
	p.global_position = Vector3(world_position.x, maxf(0.25, world_position.y), world_position.z)
	p.initial_velocity_min = 1.6 * clampf(intensity, 0.5, 2.0)
	p.initial_velocity_max = 4.2 * clampf(intensity, 0.5, 2.0)
	p.restart()
	p.emitting = true


func _build_visual_nodes() -> void:
	if _visuals_root == null:
		_visuals_root = get_node_or_null("SnowVisuals") as Node3D
		if _visuals_root == null:
			_visuals_root = Node3D.new()
			_visuals_root.name = "SnowVisuals"
			add_child(_visuals_root)

	if _effects_root == null:
		_effects_root = get_node_or_null("SnowEffects") as Node3D
		if _effects_root == null:
			_effects_root = Node3D.new()
			_effects_root.name = "SnowEffects"
			add_child(_effects_root)

	if _snow_mm_instance == null:
		var snow_mesh := _create_organic_snow_mound_mesh()
		var snow_mat := StandardMaterial3D.new()
		snow_mat.vertex_color_use_as_albedo = true
		snow_mat.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
		snow_mat.roughness = 0.72
		snow_mat.metallic = 0.04
		snow_mat.emission_enabled = true
		snow_mat.emission = Color(0.68, 0.85, 1.0, 1.0)
		snow_mat.emission_energy_multiplier = 0.08
		snow_mesh.surface_set_material(0, snow_mat)

		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = snow_mesh
		mm.instance_count = columns * rows

		_snow_mm_instance = MultiMeshInstance3D.new()
		_snow_mm_instance.name = "OrganicSnowMultiMesh"
		_snow_mm_instance.multimesh = mm
		_snow_mm_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_visuals_root.add_child(_snow_mm_instance)

	if _sparkle_particles == null:
		_sparkle_particles = CPUParticles3D.new()
		_sparkle_particles.name = "SnowSparkles"
		_sparkle_particles.amount = 42
		_sparkle_particles.lifetime = 2.6
		_sparkle_particles.preprocess = 0.5
		_sparkle_particles.emitting = false
		_sparkle_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		_sparkle_particles.emission_box_extents = Vector3(13.5, 0.25, 10.5)
		_sparkle_particles.position = Vector3(0.0, 0.35, 0.0)
		_sparkle_particles.direction = Vector3(0.0, 1.0, 0.0)
		_sparkle_particles.spread = 35.0
		_sparkle_particles.gravity = Vector3(0.0, 0.05, 0.0)
		_sparkle_particles.initial_velocity_min = 0.12
		_sparkle_particles.initial_velocity_max = 0.35
		_sparkle_particles.scale_amount_min = 0.06
		_sparkle_particles.scale_amount_max = 0.14
		var glint_mesh := BoxMesh.new()
		glint_mesh.size = Vector3(0.11, 0.11, 0.11)
		var glint_mat := StandardMaterial3D.new()
		glint_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		glint_mat.albedo_color = Color(0.84, 0.95, 1.0, 0.9)
		glint_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		glint_mesh.material = glint_mat
		_sparkle_particles.mesh = glint_mesh
		_effects_root.add_child(_sparkle_particles)

	if _burst_pool.is_empty():
		var puff_mesh := SphereMesh.new()
		puff_mesh.radius = 0.1
		puff_mesh.height = 0.2
		puff_mesh.radial_segments = 6
		puff_mesh.rings = 4
		var puff_mat := StandardMaterial3D.new()
		puff_mat.albedo_color = Color(0.92, 0.97, 1.0, 1.0)
		puff_mat.roughness = 0.82
		puff_mat.emission_enabled = true
		puff_mat.emission = Color(0.65, 0.85, 1.0, 1.0)
		puff_mat.emission_energy_multiplier = 0.16
		puff_mesh.material = puff_mat

		for i in range(6):
			var burst := CPUParticles3D.new()
			burst.name = "SnowBurst_%d" % i
			burst.one_shot = true
			burst.explosiveness = 0.88
			burst.emitting = false
			burst.amount = 14
			burst.lifetime = 0.55
			burst.direction = Vector3(0.0, 1.0, 0.0)
			burst.spread = 70.0
			burst.gravity = Vector3(0.0, -9.8, 0.0)
			burst.initial_velocity_min = 1.8
			burst.initial_velocity_max = 4.0
			burst.scale_amount_min = 0.5
			burst.scale_amount_max = 1.25
			burst.mesh = puff_mesh
			_effects_root.add_child(burst)
			_burst_pool.append(burst)


## Builds a soft, low-poly rounded snow pillow mesh (no sharp cylinder edges,
## tapered skirt blending smoothly into adjacent mounds and wooden parquet).
func _create_organic_snow_mound_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var segs := 10
	var inner_r := cell_size * 0.52
	var outer_r := cell_size * 0.92
	var apex := Vector3(0.0, 1.0, 0.0)

	var inner_ring: Array[Vector3] = []
	var outer_ring: Array[Vector3] = []
	for i in range(segs):
		var a := float(i) * TAU / float(segs)
		var wobble := 1.0 + sin(a * 3.0) * 0.09 + cos(a * 2.0) * 0.07
		var ca := cos(a)
		var sa := sin(a)
		inner_ring.append(Vector3(ca * inner_r * wobble, 0.72, sa * inner_r * wobble))
		outer_ring.append(Vector3(ca * outer_r * wobble, 0.02, sa * outer_r * wobble))

	# Cap triangles (apex -> inner ring, CW winding from above so normals point +Y)
	for i in range(segs):
		var next_i := (i + 1) % segs
		st.set_color(Color.WHITE)
		st.add_vertex(apex)
		st.set_color(Color(0.96, 0.99, 1.0, 1.0))
		st.add_vertex(inner_ring[i])
		st.set_color(Color(0.96, 0.99, 1.0, 1.0))
		st.add_vertex(inner_ring[next_i])

	# Soft beveled skirt (inner ring -> outer ring, CW winding from above so normals point +Y)
	for i in range(segs):
		var next_i := (i + 1) % segs
		var c_in := Color(0.95, 0.98, 1.0, 1.0)
		var c_out := Color(0.84, 0.92, 0.99, 1.0)
		st.set_color(c_in)
		st.add_vertex(inner_ring[i])
		st.set_color(c_out)
		st.add_vertex(outer_ring[next_i])
		st.set_color(c_in)
		st.add_vertex(inner_ring[next_i])

		st.set_color(c_in)
		st.add_vertex(inner_ring[i])
		st.set_color(c_out)
		st.add_vertex(outer_ring[i])
		st.set_color(c_out)
		st.add_vertex(outer_ring[next_i])

	st.generate_normals()
	return st.commit()


func _refresh_all_visuals() -> void:
	if _snow_mm_instance == null or _snow_mm_instance.multimesh == null:
		return
	var count := columns * rows
	for i in range(count):
		_update_visual_cell(i)


func _update_visual_cells(indices: PackedInt32Array) -> void:
	if _snow_mm_instance == null or _snow_mm_instance.multimesh == null:
		return
	for idx in indices:
		_update_visual_cell(idx)


func _update_visual_cell(idx: int) -> void:
	var mm := _snow_mm_instance.multimesh
	if idx < 0 or idx >= mm.instance_count:
		return

	var amt := _snow_amount[idx]
	if _surface_state[idx] == SurfaceState.SNOW and amt > EPSILON:
		var depth := clampf(amt / maxf(EPSILON, cell_capacity), 0.0, 1.0)
		var wp := cell_to_world(Vector2i(idx % columns, idx / columns))
		var px := wp.x + _cell_jitter_x[idx]
		var pz := wp.z + _cell_jitter_z[idx]
		var s_horiz := lerpf(0.62, 1.18, sqrt(depth)) * _cell_scale_var[idx]
		var s_vert := lerpf(0.035, max_visual_thickness, pow(depth, 0.78))
		var rot_basis := Basis(Vector3.UP, _cell_rot_y[idx]).scaled(Vector3(s_horiz, s_vert, s_horiz))
		mm.set_instance_transform(idx, Transform3D(rot_basis, Vector3(px, 0.008, pz)))

		# Blend pale ice-blue at thin edges into bright cold white in deep drifts
		var base_col := snow_thin_color.lerp(snow_deep_color, clampf(depth * 1.15, 0.0, 1.0))
		var tinted := base_col.lerp(snow_warm_edge_color, _cell_color_var[idx] * 0.22)
		mm.set_instance_color(idx, tinted)
	else:
		mm.set_instance_transform(idx, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3(0.0, -8.0, 0.0)))
		mm.set_instance_color(idx, Color(0.0, 0.0, 0.0, 0.0))


func _recompute_total_snow() -> void:
	var total := 0.0
	for i in range(_snow_amount.size()):
		total += _snow_amount[i]
	_total_snow = total


func _get_cells_in_radius_sorted(world_position: Vector3, radius: float) -> PackedInt32Array:
	var center := world_to_cell(world_position)
	var step := ceili(radius / maxf(0.1, cell_size)) + 1
	var min_x := maxi(0, center.x - step)
	var max_x := mini(columns - 1, center.x + step)
	var min_z := maxi(0, center.y - step)
	var max_z := mini(rows - 1, center.y + step)
	var rad_sq := radius * radius

	var pairs: Array[Array] = []
	for cz in range(min_z, max_z + 1):
		for cx in range(min_x, max_x + 1):
			var wp := cell_to_world(Vector2i(cx, cz))
			var dx := wp.x - world_position.x
			var dz := wp.z - world_position.z
			var d_sq := dx * dx + dz * dz
			if d_sq <= rad_sq + 0.0001:
				pairs.append([d_sq, cz * columns + cx])

	pairs.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	var out := PackedInt32Array()
	out.resize(pairs.size())
	for i in range(pairs.size()):
		out[i] = int(pairs[i][1])
	return out


func _is_inside_exclusion(wp: Vector3) -> bool:
	for z in _exclusion_zones:
		var zp: Vector3 = z["pos"]
		if bool(z.get("is_box", false)):
			var he: Vector2 = z["half_extents"]
			if absf(wp.x - zp.x) <= he.x and absf(wp.z - zp.z) <= he.y:
				return true
		else:
			var rad := float(z.get("radius", 1.0))
			if _flat_dist(wp, zp) <= rad:
				return true
	return false


func _flat_dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _dist_to_polyline(p: Vector3, poly: PackedVector3Array) -> float:
	if poly.is_empty():
		return INF
	var p2 := Vector2(p.x, p.z)
	if poly.size() == 1:
		return p2.distance_to(Vector2(poly[0].x, poly[0].z))
	var best := INF
	for i in range(poly.size() - 1):
		var a2 := Vector2(poly[i].x, poly[i].z)
		var b2 := Vector2(poly[i + 1].x, poly[i + 1].z)
		var closest := Geometry2D.get_closest_point_to_segment(p2, a2, b2)
		best = minf(best, p2.distance_to(closest))
	return best


func _hash2(x: int, z: int, salt: int) -> float:
	var n: int = (x * 374761393 + z * 668265263 + salt * 1442695041) & 0x7fffffff
	n = ((n ^ (n >> 13)) * 1274126177) & 0x7fffffff
	return float(n & 0xFFFF) / 65535.0
