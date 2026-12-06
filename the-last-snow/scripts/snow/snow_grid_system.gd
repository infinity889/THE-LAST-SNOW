class_name SnowGridSystem
extends Node3D

## Dynamic snow surface system for the 33 x 27 m Victorian Christmas parlor.
## Stores logical snow cells in contiguous typed arrays and renders a single
## continuous, organic snow blanket via a Compatibility-safe subdivided mesh
## driven by a dynamically updated smoothed RGBA8 snow-depth texture and
## custom organic snow shader.

const ORGANIC_SNOW_SHADER := preload("res://shaders/organic_snow.gdshader")

enum SurfaceState {
	WOOD = 0,
	SNOW = 1,
	ICE = 2,
}

const EPSILON := 0.0001

signal snow_changed(total_snow: float)
signal cells_updated(indices: PackedInt32Array)
signal map_ice_changed(active: bool)

@export_group("Grid Dimensions")
@export var arena_bounds: Rect2 = Rect2(-16.5, -13.5, 33.0, 27.0)
@export var cell_size: float = 0.5
@export var cell_capacity: float = 1.0

@export_group("Gameplay Tuning")
@export var initial_snow_budget: float = 1050.0
@export var initial_max_cell_fill: float = 0.88
@export var deep_snow_speed_multiplier: float = 0.45
@export var clean_floor_speed_multiplier: float = 1.0

@export_group("Snow Visuals")
@export var snow_deep_color: Color = Color(0.86, 0.89, 0.925, 1.0)
@export var snow_thin_color: Color = Color(0.58, 0.64, 0.73, 1.0)
@export var snow_warm_edge_color: Color = Color(0.75, 0.80, 0.86, 1.0)
@export var max_visual_thickness: float = 0.18

var columns: int = 66
var rows: int = 54

var _snow_amount: PackedFloat32Array = PackedFloat32Array()
var _target_initial_snow: PackedFloat32Array = PackedFloat32Array()
var _surface_state: PackedByteArray = PackedByteArray()
var _heat_exposure: PackedFloat32Array = PackedFloat32Array()
var _blocked: PackedByteArray = PackedByteArray()

# Reusable CPU scratch buffers for fast 2-pass separable Gaussian blur -> RGBA8 texture
var _norm_buf: PackedFloat32Array = PackedFloat32Array()
var _blur_tmp: PackedFloat32Array = PackedFloat32Array()
var _blur1_buf: PackedFloat32Array = PackedFloat32Array()
var _blur2_buf: PackedFloat32Array = PackedFloat32Array()
var _tex_bytes: PackedByteArray = PackedByteArray()
var _snow_image: Image = null
var _snow_texture: ImageTexture = null
var _snow_surface_mesh: MeshInstance3D = null
var _snow_shader_mat: ShaderMaterial = null
var _snow_tex_dirty: bool = false
var map_ice_active: bool = false
var _map_ice_blend: float = 0.0
var _ice_overlay_mesh: MeshInstance3D = null
var _ice_overlay_mat: StandardMaterial3D = null
var _ice_frost_particles: CPUParticles3D = null

var _total_snow: float = 0.0
var _layout_prepared: bool = false
var _initial_generated: bool = false

var _visuals_root: Node3D = null
var _effects_root: Node3D = null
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


func _process(delta: float) -> void:
	if _snow_tex_dirty:
		_flush_snow_texture()
	_step_map_ice_visuals(delta)


func set_map_ice_active(active: bool, instant: bool = false) -> void:
	var changed := (map_ice_active != active)
	map_ice_active = active
	if instant:
		_map_ice_blend = 1.0 if active else 0.0
	elif active and _map_ice_blend < 0.35:
		_map_ice_blend = 0.35
	_apply_map_ice_visuals()
	if changed:
		map_ice_changed.emit(active)


func is_map_ice_active() -> bool:
	return map_ice_active


func is_position_iced(world_position: Vector3) -> bool:
	if map_ice_active:
		return true
	var cell := world_to_cell(world_position)
	var idx := cell.y * columns + cell.x
	if idx >= 0 and idx < _surface_state.size():
		return _surface_state[idx] == SurfaceState.ICE
	return false


func _step_map_ice_visuals(delta: float) -> void:
	var target := 1.0 if map_ice_active else 0.0
	if absf(_map_ice_blend - target) <= 0.001:
		return
	var rate := 3.6 if map_ice_active else 2.6
	_map_ice_blend = move_toward(_map_ice_blend, target, rate * maxf(0.0, delta))
	_apply_map_ice_visuals()


func _apply_map_ice_visuals() -> void:
	var b := clampf(_map_ice_blend, 0.0, 1.0)
	if _snow_shader_mat != null:
		_snow_shader_mat.set_shader_parameter("ice_glaze", b)
	if _ice_overlay_mesh != null:
		_ice_overlay_mesh.visible = b > 0.01
	if _ice_overlay_mat != null:
		_ice_overlay_mat.albedo_color = Color(0.58, 0.86, 1.0, 0.44 * b)
		_ice_overlay_mat.emission_energy_multiplier = 0.42 * b
	if _ice_frost_particles != null:
		_ice_frost_particles.emitting = map_ice_active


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
	_norm_buf.resize(count)
	_blur_tmp.resize(count)
	_blur1_buf.resize(count)
	_blur2_buf.resize(count)
	_tex_bytes.resize(count * 4)

	_snow_amount.fill(0.0)
	_target_initial_snow.fill(0.0)
	_surface_state.fill(SurfaceState.WOOD)
	_heat_exposure.fill(0.0)
	_blocked.fill(0)
	_norm_buf.fill(0.0)
	_blur_tmp.fill(0.0)
	_blur1_buf.fill(0.0)
	_blur2_buf.fill(0.0)
	_tex_bytes.fill(0)

	_snow_image = Image.create_from_data(columns, rows, false, Image.FORMAT_RGBA8, _tex_bytes)
	_snow_texture = ImageTexture.create_from_image(_snow_image)
	if _snow_shader_mat != null:
		_sync_shader_uniforms()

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

	# Expansive organic battlefield snow distribution (~85-90% of playable floor):
	# Forms a continuous winter blanket emanating from the shattered snow globe with
	# moderate baseline snow depth, deeper drifts along invasion routes & globe/castle
	# approaches, small naturally uncovered parquet pockets, and a partially clear
	# fireplace hearth heat zone.
	var tactical_drifts: Array[Dictionary] = [
		{"pos": Vector3(_globe_origin.x + 2.2, 0.0, _globe_origin.z - 2.2), "radius": 4.8, "weight": 0.96},
		{"pos": Vector3(-5.8, 0.0, 4.2), "radius": 4.2, "weight": 0.90},
		{"pos": Vector3(4.5, 0.0, 3.8), "radius": 3.6, "weight": 0.78},
		{"pos": Vector3(0.0, 0.0, -5.8), "radius": 4.2, "weight": 0.88},
		{"pos": Vector3(-8.8, 0.0, -1.6), "radius": 4.0, "weight": 0.84},
		{"pos": Vector3(6.8, 0.0, -3.6), "radius": 4.0, "weight": 0.86},
		{"pos": Vector3(0.0, 0.0, 5.2), "radius": 3.8, "weight": 0.90},
		{"pos": Vector3(_window_zone.x - 1.2, 0.0, _window_zone.z), "radius": 3.8, "weight": 0.88},
	]

	var weights := PackedFloat32Array()
	weights.resize(count)
	weights.fill(0.0)
	var min_cover_depth := 0.22
	var max_init_cap := minf(cell_capacity, clampf(initial_max_cell_fill, 0.45, 1.0))

	for cz in range(rows):
		for cx in range(columns):
			var idx := cz * columns + cx
			if _blocked[idx] == 1:
				continue
			var wp := cell_to_world(Vector2i(cx, cz))

			# Multi-scale organic noise for natural undulating depth & small bare pockets
			var organic_noise := (
				sin(wp.x * 0.43 + wp.z * 0.27) * 0.28
				+ cos(wp.x * 0.29 - wp.z * 0.51) * 0.28
				+ sin((wp.x + wp.z) * 0.71) * 0.14
			) # approx [-0.70, +0.70]
			var pocket_noise := (
				sin(wp.x * 0.55 - wp.z * 0.47 + 1.1) * 0.42
				+ cos(wp.x * 0.36 + wp.z * 0.62 - 0.7) * 0.38
				+ sin((wp.x - wp.z) * 0.83) * 0.20
			) # approx [-1.0, +1.0]

			# Keep fireplace hearth partially clear with an organic feathered boundary
			var heat_d := _flat_dist(wp, _heat_origin)
			var hearth_clear_r := (_heat_exclusion_radius - 0.75) + organic_noise * 0.65
			if heat_d < hearth_clear_r:
				continue

			# Base connected snow blanket across the playable parlor floor (moderate depth)
			var base_w := clampf(0.42 + organic_noise * 0.18, 0.24, 0.62)

			# Deeper snow accumulations along invasion routes and key tactical zones
			var feature_w := 0.0
			for poly in _route_polylines:
				var d := _dist_to_polyline(wp, poly)
				var eff_rad := 2.85 + organic_noise * 0.80
				if d < eff_rad:
					var rw := clampf(1.0 - (d / eff_rad) * 0.62, 0.32, 1.0)
					feature_w = maxf(feature_w, rw)

			for drift in tactical_drifts:
				var d := _flat_dist(wp, drift["pos"])
				var eff_rad := float(drift["radius"]) + organic_noise * 0.85
				if d < eff_rad:
					var dw := float(drift["weight"]) * clampf(1.0 - (d / eff_rad) * 0.68, 0.26, 1.0)
					feature_w = maxf(feature_w, dw)

			# Preserve small naturally uncovered wooden parquet pockets (~6-8% of floor)
			# primarily in outer/off-route regions so the room looks organic, not stamped
			var dist_castle := _flat_dist(wp, Vector3.ZERO)
			if feature_w < 0.48 and dist_castle > 4.6 and pocket_noise < -0.42:
				continue

			var w := maxf(base_w, feature_w)

			# Soft organic taper near fireplace heat perimeter
			if heat_d < hearth_clear_r + 2.4:
				var fade := clampf((heat_d - hearth_clear_r) / 2.4, 0.0, 1.0)
				w *= lerpf(0.38, 1.0, fade)

			weights[idx] = maxf(0.18, w * clampf(0.88 + organic_noise * 0.24, 0.55, 1.18))

	# Seed covered cells with a moderate visual floor so every covered cell reads
	# continuously, then distribute the remaining initial_snow_budget proportionally
	# into deeper drifts without maxing out the entire room.
	var covered_count := 0
	for i in range(count):
		if weights[i] > 0.0:
			covered_count += 1

	var remaining := initial_snow_budget
	if covered_count > 0:
		var base_seed := minf(min_cover_depth, remaining / float(covered_count))
		for i in range(count):
			if weights[i] > 0.0:
				_target_initial_snow[i] = base_seed
				remaining -= base_seed

	for _iter in range(10):
		if remaining <= EPSILON:
			break
		var wsum := 0.0
		for i in range(count):
			if weights[i] > 0.0 and _target_initial_snow[i] < max_init_cap - EPSILON:
				wsum += weights[i]
		if wsum <= EPSILON:
			break
		var added := 0.0
		for i in range(count):
			if weights[i] <= 0.0:
				continue
			var headroom := max_init_cap - _target_initial_snow[i]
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
	set_map_ice_active(false, true)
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
		_flush_snow_texture()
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


## Returns the approximate visual surface height (Y offset in meters) of the
## continuous snow blanket at world_position, so contact shadows sit cleanly
## on top of snowdrifts or directly on exposed parquet.
func get_snow_visual_height(world_position: Vector3) -> float:
	if _blur1_buf.is_empty():
		return 0.0
	var c := world_to_cell(world_position)
	var idx := c.y * columns + c.x
	var s1 := _blur1_buf[idx]
	var s2 := _blur2_buf[idx]
	if s1 <= 0.04 and _norm_buf[idx] <= 0.04:
		return 0.0
	var smooth_cov := lerpf(s1, s2, 0.55)
	var h_shape := smoothstep(0.03, 0.82, smooth_cov)
	var shoulder := smoothstep(0.04, 0.30, s1) * 0.032
	return 0.005 + shoulder + pow(h_shape, 0.78) * max_visual_thickness * 0.95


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


func get_playable_cell_count() -> int:
	var playable := 0
	for i in range(_blocked.size()):
		if _blocked[i] == 0:
			playable += 1
	return playable


func get_covered_playable_cell_count(min_depth: float = 0.05) -> int:
	var covered := 0
	var count := mini(_blocked.size(), _snow_amount.size())
	for i in range(count):
		if _blocked[i] == 0 and _surface_state[i] == SurfaceState.SNOW and _snow_amount[i] >= min_depth:
			covered += 1
	return covered


func get_snow_coverage_ratio(min_depth: float = 0.05) -> float:
	var playable := get_playable_cell_count()
	if playable <= 0:
		return 0.0
	return float(get_covered_playable_cell_count(min_depth)) / float(playable)


func get_target_initial_coverage_ratio(min_depth: float = 0.05) -> float:
	if not _layout_prepared:
		prepare_initial_snow_layout()
	var playable := 0
	var covered := 0
	var count := mini(_blocked.size(), _target_initial_snow.size())
	for i in range(count):
		if _blocked[i] == 0:
			playable += 1
			if _target_initial_snow[i] >= min_depth:
				covered += 1
	if playable <= 0:
		return 0.0
	return float(covered) / float(playable)


func get_cell_blocked(world_position: Vector3) -> bool:
	if _blocked.is_empty():
		return true
	var c := world_to_cell(world_position)
	return _blocked[c.y * columns + c.x] == 1


## Localized snow replenishment (used by SnowGlobeController's periodic magical pulse).
## Deposits snow ONLY on accessible non-blocked floor cells inside radius, never exceeds
## individual cell capacity, and preferentially replenishes depleted or partially depleted
## cells. If nearby cells are full, returns 0.0 without spilling snow elsewhere.
func add_snow_localized(
	world_position: Vector3,
	radius: float,
	amount: float,
	prefer_depleted: bool = true,
	max_cell_cap_override: float = -1.0
) -> float:
	if amount <= EPSILON or radius <= 0.0 or _snow_amount.is_empty():
		return 0.0
	var cap := cell_capacity if max_cell_cap_override <= 0.0 else minf(cell_capacity, max_cell_cap_override)
	var center := world_to_cell(world_position)
	var step := ceili(radius / maxf(0.1, cell_size)) + 1
	var min_x := maxi(0, center.x - step)
	var max_x := mini(columns - 1, center.x + step)
	var min_z := maxi(0, center.y - step)
	var max_z := mini(rows - 1, center.y + step)
	var rad_sq := radius * radius
	var inv_rad := 1.0 / maxf(0.25, radius)

	var valid_indices := PackedInt32Array()
	var valid_weights := PackedFloat32Array()
	for cz in range(min_z, max_z + 1):
		var row_off := cz * columns
		for cx in range(min_x, max_x + 1):
			var idx := row_off + cx
			if _blocked[idx] == 1 or _surface_state[idx] == SurfaceState.ICE:
				continue
			if _snow_amount[idx] >= cap - EPSILON:
				continue
			var wp := cell_to_world(Vector2i(cx, cz))
			var dx := wp.x - world_position.x
			var dz := wp.z - world_position.z
			var d_sq := dx * dx + dz * dz
			if d_sq > rad_sq + 0.0001:
				continue
			var d := sqrt(d_sq)
			var radial_w := clampf(1.0 - d * inv_rad * 0.45, 0.40, 1.0)
			var fill_ratio := clampf(_snow_amount[idx] / maxf(EPSILON, cap), 0.0, 1.0)
			# Strongly prefer depleted / empty cells over already deep cells
			var depletion_w := lerpf(1.65, 0.25, fill_ratio) if prefer_depleted else 1.0
			valid_indices.append(idx)
			valid_weights.append(radial_w * depletion_w)

	if valid_indices.is_empty():
		return 0.0

	var placed := 0.0
	var remaining := amount
	var dirty_map: Dictionary = {}

	for _pass in range(5):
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

	if _snow_surface_mesh == null:
		_snow_shader_mat = ShaderMaterial.new()
		_snow_shader_mat.shader = ORGANIC_SNOW_SHADER
		_sync_shader_uniforms()

		var plane := PlaneMesh.new()
		plane.size = arena_bounds.size
		plane.subdivide_width = maxi(32, columns * 2 - 1)
		plane.subdivide_depth = maxi(32, rows * 2 - 1)
		plane.material = _snow_shader_mat

		_snow_surface_mesh = MeshInstance3D.new()
		_snow_surface_mesh.name = "ContinuousSnowSurface"
		_snow_surface_mesh.mesh = plane
		_snow_surface_mesh.position = Vector3(
			arena_bounds.position.x + arena_bounds.size.x * 0.5,
			0.0,
			arena_bounds.position.y + arena_bounds.size.y * 0.5
		)
		_snow_surface_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_visuals_root.add_child(_snow_surface_mesh)
	else:
		var existing_plane := _snow_surface_mesh.mesh as PlaneMesh
		if existing_plane != null:
			existing_plane.size = arena_bounds.size
			existing_plane.subdivide_width = maxi(32, columns * 2 - 1)
			existing_plane.subdivide_depth = maxi(32, rows * 2 - 1)
		_snow_surface_mesh.position = Vector3(
			arena_bounds.position.x + arena_bounds.size.x * 0.5,
			0.0,
			arena_bounds.position.y + arena_bounds.size.y * 0.5
		)
		_sync_shader_uniforms()

	if _ice_overlay_mesh == null:
		_ice_overlay_mat = StandardMaterial3D.new()
		_ice_overlay_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_ice_overlay_mat.albedo_color = Color(0.58, 0.86, 1.0, 0.0)
		_ice_overlay_mat.roughness = 0.08
		_ice_overlay_mat.metallic = 0.10
		_ice_overlay_mat.emission_enabled = true
		_ice_overlay_mat.emission = Color(0.32, 0.72, 0.98, 1.0)
		_ice_overlay_mat.emission_energy_multiplier = 0.0
		_ice_overlay_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED

		var ice_plane := PlaneMesh.new()
		ice_plane.size = arena_bounds.size
		ice_plane.material = _ice_overlay_mat

		_ice_overlay_mesh = MeshInstance3D.new()
		_ice_overlay_mesh.name = "MapIceOverlay"
		_ice_overlay_mesh.mesh = ice_plane
		_ice_overlay_mesh.position = Vector3(
			arena_bounds.position.x + arena_bounds.size.x * 0.5,
			0.022,
			arena_bounds.position.y + arena_bounds.size.y * 0.5
		)
		_ice_overlay_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_ice_overlay_mesh.visible = false
		_visuals_root.add_child(_ice_overlay_mesh)
	else:
		var existing_ice := _ice_overlay_mesh.mesh as PlaneMesh
		if existing_ice != null:
			existing_ice.size = arena_bounds.size
		_ice_overlay_mesh.position = Vector3(
			arena_bounds.position.x + arena_bounds.size.x * 0.5,
			0.022,
			arena_bounds.position.y + arena_bounds.size.y * 0.5
		)

	if _ice_frost_particles == null:
		_ice_frost_particles = CPUParticles3D.new()
		_ice_frost_particles.name = "MapIceFrostParticles"
		_ice_frost_particles.amount = 36
		_ice_frost_particles.lifetime = 1.6
		_ice_frost_particles.emitting = false
		_ice_frost_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		_ice_frost_particles.emission_box_extents = Vector3(13.5, 0.12, 10.5)
		_ice_frost_particles.position = Vector3(0.0, 0.18, 0.0)
		_ice_frost_particles.direction = Vector3(0.0, 1.0, 0.0)
		_ice_frost_particles.spread = 45.0
		_ice_frost_particles.gravity = Vector3(0.0, 0.18, 0.0)
		_ice_frost_particles.initial_velocity_min = 0.15
		_ice_frost_particles.initial_velocity_max = 0.55
		_ice_frost_particles.scale_amount_min = 0.55
		_ice_frost_particles.scale_amount_max = 1.25
		var shard_mesh := BoxMesh.new()
		shard_mesh.size = Vector3(0.055, 0.055, 0.055)
		var shard_mat := StandardMaterial3D.new()
		shard_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		shard_mat.albedo_color = Color(0.72, 0.93, 1.0, 0.82)
		shard_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		shard_mesh.material = shard_mat
		_ice_frost_particles.mesh = shard_mesh
		_effects_root.add_child(_ice_frost_particles)

	_apply_map_ice_visuals()

	if _sparkle_particles == null:
		_sparkle_particles = CPUParticles3D.new()
		_sparkle_particles.name = "SnowSparkles"
		_sparkle_particles.amount = 24
		_sparkle_particles.lifetime = 3.0
		_sparkle_particles.preprocess = 0.5
		_sparkle_particles.emitting = false
		_sparkle_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		_sparkle_particles.emission_box_extents = Vector3(13.0, 0.2, 10.0)
		_sparkle_particles.position = Vector3(0.0, 0.35, 0.0)
		_sparkle_particles.direction = Vector3(0.0, 1.0, 0.0)
		_sparkle_particles.spread = 32.0
		_sparkle_particles.gravity = Vector3(0.0, 0.04, 0.0)
		_sparkle_particles.initial_velocity_min = 0.08
		_sparkle_particles.initial_velocity_max = 0.24
		_sparkle_particles.scale_amount_min = 0.4
		_sparkle_particles.scale_amount_max = 0.9
		var glint_mesh := SphereMesh.new()
		glint_mesh.radius = 0.025
		glint_mesh.height = 0.05
		glint_mesh.radial_segments = 5
		glint_mesh.rings = 3
		var glint_mat := StandardMaterial3D.new()
		glint_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		glint_mat.albedo_color = Color(0.88, 0.95, 1.0, 0.55)
		glint_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		glint_mesh.material = glint_mat
		_sparkle_particles.mesh = glint_mesh
		_effects_root.add_child(_sparkle_particles)

	if _burst_pool.is_empty():
		var puff_mesh := SphereMesh.new()
		puff_mesh.radius = 0.085
		puff_mesh.height = 0.17
		puff_mesh.radial_segments = 7
		puff_mesh.rings = 4
		var puff_mat := StandardMaterial3D.new()
		puff_mat.albedo_color = Color(0.93, 0.96, 0.99, 1.0)
		puff_mat.roughness = 0.90
		puff_mat.metallic = 0.0
		puff_mat.emission_enabled = false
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
			burst.scale_amount_min = 0.45
			burst.scale_amount_max = 1.1
			burst.mesh = puff_mesh
			_effects_root.add_child(burst)
			_burst_pool.append(burst)


func _sync_shader_uniforms() -> void:
	if _snow_shader_mat == null:
		return
	if _snow_texture != null:
		_snow_shader_mat.set_shader_parameter("snow_map", _snow_texture)
	_snow_shader_mat.set_shader_parameter(
		"grid_texel_size",
		Vector2(1.0 / maxf(1.0, float(columns)), 1.0 / maxf(1.0, float(rows)))
	)
	_snow_shader_mat.set_shader_parameter(
		"arena_bounds",
		Vector4(arena_bounds.position.x, arena_bounds.position.y, arena_bounds.size.x, arena_bounds.size.y)
	)
	_snow_shader_mat.set_shader_parameter("max_thickness", max_visual_thickness)
	_snow_shader_mat.set_shader_parameter("snow_crest_color", snow_deep_color)
	_snow_shader_mat.set_shader_parameter("snow_shadow_tint", snow_thin_color)
	_snow_shader_mat.set_shader_parameter("snow_edge_tint", snow_warm_edge_color)
	_snow_shader_mat.set_shader_parameter("ice_glaze", clampf(_map_ice_blend, 0.0, 1.0))


func _refresh_all_visuals() -> void:
	_flush_snow_texture()


func _update_visual_cells(_indices: PackedInt32Array) -> void:
	_snow_tex_dirty = true
	if not is_inside_tree():
		_flush_snow_texture()


## Smooths the logical snow grid with two fast separable 3-tap Gaussian passes
## and uploads the packed RGBA8 image into the continuous snow shader texture.
func _flush_snow_texture() -> void:
	_snow_tex_dirty = false
	var count := columns * rows
	if count <= 0 or _snow_amount.size() != count:
		return

	var inv_cap := 1.0 / maxf(EPSILON, cell_capacity)
	for i in range(count):
		if _surface_state[i] == SurfaceState.SNOW and _snow_amount[i] > EPSILON:
			_norm_buf[i] = clampf(_snow_amount[i] * inv_cap, 0.0, 1.0)
		else:
			_norm_buf[i] = 0.0

	# Pass 1: 3x3 separable Gaussian blur -> _blur1_buf (seamless neighbor fusion)
	_separable_blur_3(_norm_buf, _blur_tmp, _blur1_buf)
	# Pass 2: wider 5x5 smooth pillow field -> _blur2_buf (gentle drift crests)
	_separable_blur_3(_blur1_buf, _blur_tmp, _blur2_buf)

	for i in range(count):
		var b := i * 4
		_tex_bytes[b] = clampi(int(roundf(_norm_buf[i] * 255.0)), 0, 255)
		_tex_bytes[b + 1] = clampi(int(roundf(_blur1_buf[i] * 255.0)), 0, 255)
		_tex_bytes[b + 2] = clampi(int(roundf(_blur2_buf[i] * 255.0)), 0, 255)
		_tex_bytes[b + 3] = clampi(int(roundf(clampf(_heat_exposure[i], 0.0, 1.0) * 255.0)), 0, 255)

	if _snow_image == null or _snow_image.get_width() != columns or _snow_image.get_height() != rows:
		_snow_image = Image.create_from_data(columns, rows, false, Image.FORMAT_RGBA8, _tex_bytes)
		_snow_texture = ImageTexture.create_from_image(_snow_image)
		_sync_shader_uniforms()
	else:
		_snow_image.set_data(columns, rows, false, Image.FORMAT_RGBA8, _tex_bytes)
		if _snow_texture == null:
			_snow_texture = ImageTexture.create_from_image(_snow_image)
			_sync_shader_uniforms()
		else:
			_snow_texture.update(_snow_image)


func _separable_blur_3(src: PackedFloat32Array, tmp: PackedFloat32Array, dst: PackedFloat32Array) -> void:
	var w := columns
	var h := rows
	# Horizontal pass [0.25, 0.5, 0.25]
	for z in range(h):
		var row_off := z * w
		for x in range(w):
			var xm := row_off + (x - 1 if x > 0 else 0)
			var xc := row_off + x
			var xp := row_off + (x + 1 if x < w - 1 else w - 1)
			tmp[xc] = src[xm] * 0.25 + src[xc] * 0.5 + src[xp] * 0.25
	# Vertical pass [0.25, 0.5, 0.25]
	for z in range(h):
		var zm := (z - 1 if z > 0 else 0) * w
		var zc := z * w
		var zp := (z + 1 if z < h - 1 else h - 1) * w
		for x in range(w):
			dst[zc + x] = tmp[zm + x] * 0.25 + tmp[zc + x] * 0.5 + tmp[zp + x] * 0.25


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
