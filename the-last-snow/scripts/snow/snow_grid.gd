class_name SnowGrid
extends Node3D

const GameConfigScript := preload("res://scripts/data/game_config.gd")

enum SurfaceType {
	WOOD = 0,
	SNOW = 1,
	ICE = 2,
}

const EPSILON := 0.0001

signal snow_cells_changed(indices: PackedInt32Array)
signal snow_totals_changed(floor_snow: float, ice_mass: float)

@export var config: Resource
@export var routes_root_path: NodePath
@export var heat_zones_root_path: NodePath
@export var base_path: NodePath
@export var auto_initialize_from_world: bool = false

var _columns: int = 48
var _rows: int = 36
var _cell_size: float = 0.5
var _arena_size: Vector2 = Vector2(24.0, 18.0)
var _cell_capacity: float = 0.75
var _initial_snow_target: float = 300.0
var _mouse_min_speed_ratio: float = 0.45

var _snow_amount: PackedFloat32Array = PackedFloat32Array()
var _surface_type: PackedByteArray = PackedByteArray()
var _ice_mass: PackedFloat32Array = PackedFloat32Array()
var _blocked: PackedByteArray = PackedByteArray()

var _initial_snow_actual: float = 0.0
var _total_floor_snow: float = 0.0
var _total_ice_mass: float = 0.0
var _total_generated_snow: float = 0.0
var _total_melted_snow: float = 0.0
var _total_lost_snow: float = 0.0

var _snow_mm_node: MultiMeshInstance3D = null
var _ice_mm_node: MultiMeshInstance3D = null
var _visuals_ready: bool = false

var _last_blocked_circles: Array[Dictionary] = []
var _last_route_polylines: Array[PackedVector3Array] = []
var _last_heat_circles: Array[Dictionary] = []


func _ready() -> void:
	if config == null:
		config = GameConfigScript.new()
	if _snow_amount.is_empty():
		configure(config)
	_ensure_visuals()
	if auto_initialize_from_world:
		initialize_from_world_nodes()
	else:
		_refresh_all_visuals()


func initialize_from_world_nodes() -> void:
	var blocked: Array[Dictionary] = []
	var polylines: Array[PackedVector3Array] = []
	var heat_circles: Array[Dictionary] = []

	if not base_path.is_empty():
		var base_node := get_node_or_null(base_path)
		if base_node is Node3D:
			var rad := 2.0
			if base_node.get("attack_radius") != null:
				rad = float(base_node.get("attack_radius")) + 0.1
			blocked.append({"pos": (base_node as Node3D).global_position, "radius": rad})

	if not routes_root_path.is_empty():
		var routes_root := get_node_or_null(routes_root_path)
		if routes_root != null:
			for route in routes_root.get_children():
				if route.has_method("get_world_waypoints"):
					var pts: PackedVector3Array = route.call("get_world_waypoints")
					if not pts.is_empty():
						polylines.append(pts)
						blocked.append({"pos": pts[0], "radius": 1.1})

	if not heat_zones_root_path.is_empty():
		var hz_root := get_node_or_null(heat_zones_root_path)
		if hz_root != null:
			for hz in hz_root.get_children():
				if hz is Node3D and hz.get("heat_radius") != null:
					heat_circles.append({
						"pos": (hz as Node3D).global_position,
						"radius": float(hz.get("heat_radius")),
					})

	# Also keep Christmas tree and furnace prop corners clear
	blocked.append({"pos": Vector3(-10.2, 0.0, 6.8), "radius": 1.8})
	blocked.append({"pos": Vector3(11.4, 0.0, 3.0), "radius": 1.8})

	reset_grid(blocked, polylines, heat_circles)


func configure(cfg: Resource) -> void:
	config = cfg if cfg != null else GameConfigScript.new()
	_arena_size = config.get("arena_size")
	_columns = int(config.get("grid_columns"))
	_rows = int(config.get("grid_rows"))
	_cell_size = float(config.get("cell_size"))
	_cell_capacity = float(config.get("snow_cell_capacity"))
	_initial_snow_target = float(config.get("initial_snow"))
	_mouse_min_speed_ratio = float(config.get("mouse_snow_min_speed_ratio"))

	var count := _columns * _rows
	_snow_amount.resize(count)
	_surface_type.resize(count)
	_ice_mass.resize(count)
	_blocked.resize(count)
	_snow_amount.fill(0.0)
	_surface_type.fill(SurfaceType.WOOD)
	_ice_mass.fill(0.0)
	_blocked.fill(0)

	_initial_snow_actual = 0.0
	_total_floor_snow = 0.0
	_total_ice_mass = 0.0
	_total_generated_snow = 0.0
	_total_melted_snow = 0.0
	_total_lost_snow = 0.0

	if _visuals_ready:
		_resize_multimeshes(count)
		_refresh_all_visuals()


func reset_grid(
	blocked_circles: Array[Dictionary] = [],
	route_polylines: Array[PackedVector3Array] = [],
	heat_circles: Array[Dictionary] = []
) -> void:
	if _snow_amount.is_empty():
		configure(config)

	if not blocked_circles.is_empty() or not route_polylines.is_empty() or not heat_circles.is_empty():
		_last_blocked_circles = blocked_circles.duplicate(true)
		_last_route_polylines = route_polylines.duplicate(true)
		_last_heat_circles = heat_circles.duplicate(true)

	var count := _columns * _rows
	_snow_amount.fill(0.0)
	_surface_type.fill(SurfaceType.WOOD)
	_ice_mass.fill(0.0)
	_blocked.fill(0)

	_total_generated_snow = 0.0
	_total_melted_snow = 0.0
	_total_lost_snow = 0.0

	# Mark blocked cells (Castle, Mouse Holes, Props)
	for cz in range(_rows):
		for cx in range(_columns):
			var idx := cz * _columns + cx
			var world_pos := cell_to_world(Vector2i(cx, cz))
			for circle in _last_blocked_circles:
				var cpos: Vector3 = circle["pos"]
				var crad: float = float(circle["radius"])
				if _flat_dist(world_pos, cpos) <= crad:
					_blocked[idx] = 1
					break

	# Compute organic weight map along routes + tactical side drifts, excluding heat zones
	var side_drifts: Array[Dictionary] = [
		{"pos": Vector3(-4.5, 0.0, -6.2), "radius": 2.6, "weight": 0.95},
		{"pos": Vector3(4.5, 0.0, -6.2), "radius": 2.6, "weight": 0.95},
		{"pos": Vector3(0.0, 0.0, -5.2), "radius": 1.8, "weight": 0.85},
		{"pos": Vector3(-5.8, 0.0, 3.6), "radius": 2.5, "weight": 0.90},
		{"pos": Vector3(3.4, 0.0, 5.4), "radius": 2.1, "weight": 0.80},
	]

	var weights := PackedFloat32Array()
	weights.resize(count)
	weights.fill(0.0)

	for cz in range(_rows):
		for cx in range(_columns):
			var idx := cz * _columns + cx
			if _blocked[idx] == 1:
				continue
			var pos := cell_to_world(Vector2i(cx, cz))

			var in_heat := false
			for hc in _last_heat_circles:
				if _flat_dist(pos, hc["pos"]) <= float(hc["radius"]) + 0.35:
					in_heat = true
					break
			if in_heat:
				continue

			var w := 0.0
			for poly in _last_route_polylines:
				var dist := _dist_to_polyline(pos, poly)
				if dist < 1.9:
					w = maxf(w, clampf(1.0 - (dist / 1.9) * 0.65, 0.25, 1.0))

			for drift in side_drifts:
				var d := _flat_dist(pos, drift["pos"])
				var rad := float(drift["radius"])
				if d < rad:
					var dw := float(drift["weight"]) * (1.0 - (d / rad) * 0.55)
					w = maxf(w, dw)

			weights[idx] = w

	# Distribute exact _initial_snow_target across weighted cells with capacity clamping
	var remaining := _initial_snow_target
	for _iter in range(10):
		if remaining <= EPSILON:
			break
		var weight_sum := 0.0
		for i in range(count):
			if weights[i] > 0.0 and _snow_amount[i] < _cell_capacity - EPSILON:
				weight_sum += weights[i]
		if weight_sum <= EPSILON:
			break
		var distributed := 0.0
		for i in range(count):
			if weights[i] <= 0.0:
				continue
			var headroom := _cell_capacity - _snow_amount[i]
			if headroom <= EPSILON:
				continue
			var share := remaining * (weights[i] / weight_sum)
			var add := minf(headroom, share)
			_snow_amount[i] += add
			distributed += add
		remaining -= distributed
		if distributed <= EPSILON:
			break

	# Fallback: if custom setup had no routes/drifts, spill remaining across unblocked non-heat cells
	if remaining > EPSILON:
		for i in range(count):
			if remaining <= EPSILON:
				break
			if _blocked[i] == 1:
				continue
			var pos := cell_to_world(Vector2i(i % _columns, i / _columns))
			var in_heat := false
			for hc in _last_heat_circles:
				if _flat_dist(pos, hc["pos"]) <= float(hc["radius"]):
					in_heat = true
					break
			if in_heat:
				continue
			var headroom := _cell_capacity - _snow_amount[i]
			if headroom > EPSILON:
				var add := minf(headroom, remaining)
				_snow_amount[i] += add
				remaining -= add

	_recompute_totals()
	_initial_snow_actual = _total_floor_snow

	for i in range(count):
		if _snow_amount[i] > EPSILON:
			_surface_type[i] = SurfaceType.SNOW
		else:
			_snow_amount[i] = 0.0
			_surface_type[i] = SurfaceType.WOOD

	_refresh_all_visuals()
	snow_totals_changed.emit(_total_floor_snow, _total_ice_mass)


func world_to_cell(world_pos: Vector3) -> Vector2i:
	var half_x := _arena_size.x * 0.5
	var half_z := _arena_size.y * 0.5
	var cx := clampi(floori((world_pos.x + half_x) / _cell_size), 0, _columns - 1)
	var cz := clampi(floori((world_pos.z + half_z) / _cell_size), 0, _rows - 1)
	return Vector2i(cx, cz)


func cell_to_world(cell: Vector2i) -> Vector3:
	var half_x := _arena_size.x * 0.5
	var half_z := _arena_size.y * 0.5
	var wx := -half_x + (float(cell.x) + 0.5) * _cell_size
	var wz := -half_z + (float(cell.y) + 0.5) * _cell_size
	return Vector3(wx, 0.0, wz)


func is_valid_cell(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.x < _columns and cell.y >= 0 and cell.y < _rows


func get_snow_at_cell(cell: Vector2i) -> float:
	if not is_valid_cell(cell):
		return 0.0
	return _snow_amount[_cell_to_index(cell)]


func get_depth(cell: Vector2i) -> float:
	if not is_valid_cell(cell):
		return 0.0
	var idx := _cell_to_index(cell)
	if _surface_type[idx] != SurfaceType.SNOW or _cell_capacity <= EPSILON:
		return 0.0
	return clampf(_snow_amount[idx] / _cell_capacity, 0.0, 1.0)


func get_surface_at(world_pos: Vector3) -> int:
	var cell := world_to_cell(world_pos)
	return int(_surface_type[_cell_to_index(cell)])


func get_surface_at_index(idx: int) -> int:
	if idx < 0 or idx >= _surface_type.size():
		return SurfaceType.WOOD
	return int(_surface_type[idx])


func get_speed_modifier_at(world_pos: Vector3) -> float:
	var cell := world_to_cell(world_pos)
	var idx := _cell_to_index(cell)
	if _surface_type[idx] != SurfaceType.SNOW:
		return 1.0
	var depth := clampf(_snow_amount[idx] / _cell_capacity, 0.0, 1.0)
	return lerpf(1.0, _mouse_min_speed_ratio, depth)


func collect_snow(world_pos: Vector3, radius: float, max_amount: float) -> float:
	if max_amount <= EPSILON or radius <= 0.0:
		return 0.0

	var candidate_indices := _get_cells_in_radius_sorted(world_pos, radius)
	var collected := 0.0
	var dirty := PackedInt32Array()

	for idx in candidate_indices:
		if collected >= max_amount - EPSILON:
			break
		if _surface_type[idx] != SurfaceType.SNOW:
			continue
		var available := _snow_amount[idx]
		if available <= EPSILON:
			continue
		var take := minf(available, max_amount - collected)
		_snow_amount[idx] = available - take
		if _snow_amount[idx] <= EPSILON:
			# Snap dust remainder into collected without violating capacity
			var dust := _snow_amount[idx]
			if collected + take + dust <= max_amount + EPSILON:
				take += dust
			else:
				_total_lost_snow += dust
			_snow_amount[idx] = 0.0
			_surface_type[idx] = SurfaceType.WOOD
		collected += take
		dirty.append(idx)

	if not dirty.is_empty():
		_recompute_totals()
		_update_visual_cells(dirty)
		snow_cells_changed.emit(dirty)
		snow_totals_changed.emit(_total_floor_snow, _total_ice_mass)

	return collected


func deposit_snow(world_pos: Vector3, amount: float, max_spread_radius: float = 5.0) -> float:
	if amount <= EPSILON:
		return 0.0

	var candidate_indices := _get_cells_in_radius_sorted(world_pos, maxf(max_spread_radius, _cell_size))
	var placed := 0.0
	var remaining := amount
	var dirty := PackedInt32Array()

	for idx in candidate_indices:
		if remaining <= EPSILON:
			break
		if _blocked[idx] == 1 or _surface_type[idx] == SurfaceType.ICE:
			continue
		var headroom := _cell_capacity - _snow_amount[idx]
		if headroom <= EPSILON:
			continue
		var add := minf(headroom, remaining)
		_snow_amount[idx] += add
		_surface_type[idx] = SurfaceType.SNOW
		placed += add
		remaining -= add
		dirty.append(idx)

	if not dirty.is_empty():
		_recompute_totals()
		_update_visual_cells(dirty)
		snow_cells_changed.emit(dirty)
		snow_totals_changed.emit(_total_floor_snow, _total_ice_mass)

	return placed


func set_ice_patch(world_pos: Vector3, radius: float, ice_mass_total: float) -> PackedInt32Array:
	var touched := PackedInt32Array()
	if radius <= 0.0 or ice_mass_total <= EPSILON:
		return touched

	var candidates := _get_cells_in_radius_sorted(world_pos, radius)
	var valid_cells := PackedInt32Array()
	for idx in candidates:
		if _blocked[idx] == 0:
			valid_cells.append(idx)

	if valid_cells.is_empty():
		return touched

	var displaced_snow := 0.0
	var per_cell_ice := ice_mass_total / float(valid_cells.size())

	for idx in valid_cells:
		if _surface_type[idx] == SurfaceType.SNOW and _snow_amount[idx] > 0.0:
			displaced_snow += _snow_amount[idx]
			_snow_amount[idx] = 0.0
		_surface_type[idx] = SurfaceType.ICE
		_ice_mass[idx] += per_cell_ice
		touched.append(idx)

	if displaced_snow > EPSILON:
		var replaced := deposit_snow(world_pos, displaced_snow, radius + 5.0)
		var unplaced := maxf(0.0, displaced_snow - replaced)
		if unplaced > EPSILON:
			_total_lost_snow += unplaced

	_recompute_totals()
	_update_visual_cells(touched)
	snow_cells_changed.emit(touched)
	snow_totals_changed.emit(_total_floor_snow, _total_ice_mass)
	return touched


func melt_snow(world_pos: Vector3, radius: float, amount_per_cell: float) -> float:
	if radius <= 0.0 or amount_per_cell <= EPSILON:
		return 0.0

	var candidates := _get_cells_in_radius_sorted(world_pos, radius)
	var melted_total := 0.0
	var dirty := PackedInt32Array()

	for idx in candidates:
		var surface := _surface_type[idx]
		if surface == SurfaceType.SNOW:
			var cur := _snow_amount[idx]
			if cur <= 0.0:
				continue
			var loss := minf(cur, amount_per_cell)
			_snow_amount[idx] = maxf(0.0, cur - loss)
			if _snow_amount[idx] <= EPSILON:
				loss += _snow_amount[idx]
				_snow_amount[idx] = 0.0
				_surface_type[idx] = SurfaceType.WOOD
			melted_total += loss
			dirty.append(idx)
		elif surface == SurfaceType.ICE:
			var cur_ice := _ice_mass[idx]
			if cur_ice <= 0.0:
				_surface_type[idx] = SurfaceType.WOOD
				dirty.append(idx)
				continue
			var ice_loss := minf(cur_ice, amount_per_cell)
			_ice_mass[idx] = maxf(0.0, cur_ice - ice_loss)
			if _ice_mass[idx] <= EPSILON:
				ice_loss += _ice_mass[idx]
				_ice_mass[idx] = 0.0
				_surface_type[idx] = SurfaceType.WOOD
			melted_total += ice_loss
			dirty.append(idx)

	if melted_total > 0.0:
		_total_melted_snow += melted_total

	if not dirty.is_empty():
		_recompute_totals()
		_update_visual_cells(dirty)
		snow_cells_changed.emit(dirty)
		snow_totals_changed.emit(_total_floor_snow, _total_ice_mass)

	return melted_total


func get_total_floor_snow() -> float:
	return _total_floor_snow


func get_total_ice_mass() -> float:
	return _total_ice_mass


func get_total_melted_snow() -> float:
	return _total_melted_snow


func get_total_generated_snow() -> float:
	return _total_generated_snow


func get_total_lost_snow() -> float:
	return _total_lost_snow


func record_generated_snow(amount: float) -> void:
	if amount > 0.0:
		_total_generated_snow += amount


func record_melted_external(amount: float) -> void:
	if amount > 0.0:
		_total_melted_snow += amount


func record_lost_snow(amount: float) -> void:
	if amount > 0.0:
		_total_lost_snow += amount


func compute_conservation_error(
	held_snow: float,
	dropped_snow: float,
	projectile_snow: float,
	wall_snow: float
) -> float:
	var supply := _initial_snow_actual + _total_generated_snow
	var accounted := (
		_total_floor_snow
		+ _total_ice_mass
		+ held_snow
		+ dropped_snow
		+ projectile_snow
		+ wall_snow
		+ _total_melted_snow
		+ _total_lost_snow
	)
	return absf(supply - accounted)


func _cell_to_index(cell: Vector2i) -> int:
	return cell.y * _columns + cell.x


func _recompute_totals() -> void:
	var floor_sum := 0.0
	var ice_sum := 0.0
	for i in range(_snow_amount.size()):
		floor_sum += _snow_amount[i]
		ice_sum += _ice_mass[i]
	_total_floor_snow = floor_sum
	_total_ice_mass = ice_sum


func _get_cells_in_radius_sorted(world_pos: Vector3, radius: float) -> PackedInt32Array:
	var center := world_to_cell(world_pos)
	var step_radius := ceili(radius / _cell_size) + 1
	var min_x := maxi(0, center.x - step_radius)
	var max_x := mini(_columns - 1, center.x + step_radius)
	var min_z := maxi(0, center.y - step_radius)
	var max_z := mini(_rows - 1, center.y + step_radius)
	var rad_sq := radius * radius

	var pairs: Array[Array] = []
	for cz in range(min_z, max_z + 1):
		for cx in range(min_x, max_x + 1):
			var cpos := cell_to_world(Vector2i(cx, cz))
			var dx := cpos.x - world_pos.x
			var dz := cpos.z - world_pos.z
			var d_sq := dx * dx + dz * dz
			if d_sq <= rad_sq + 0.0001:
				pairs.append([d_sq, cz * _columns + cx])

	pairs.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	var result := PackedInt32Array()
	result.resize(pairs.size())
	for i in range(pairs.size()):
		result[i] = int(pairs[i][1])
	return result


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


func _ensure_visuals() -> void:
	if _visuals_ready:
		return

	var count := _columns * _rows

	var snow_mesh := CylinderMesh.new()
	snow_mesh.top_radius = _cell_size * 0.62
	snow_mesh.bottom_radius = _cell_size * 0.76
	snow_mesh.height = 0.16
	snow_mesh.radial_segments = 10
	snow_mesh.rings = 1
	var snow_mat := StandardMaterial3D.new()
	snow_mat.albedo_color = GameConfigScript.COLOR_SNOW
	snow_mat.roughness = 0.92
	snow_mesh.material = snow_mat

	var snow_mm := MultiMesh.new()
	snow_mm.transform_format = MultiMesh.TRANSFORM_3D
	snow_mm.mesh = snow_mesh
	snow_mm.instance_count = count

	_snow_mm_node = MultiMeshInstance3D.new()
	_snow_mm_node.name = "SnowTilesMultiMesh"
	_snow_mm_node.multimesh = snow_mm
	_snow_mm_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_snow_mm_node)

	var ice_mesh := BoxMesh.new()
	ice_mesh.size = Vector3(_cell_size * 1.05, 0.06, _cell_size * 1.05)
	var ice_mat := StandardMaterial3D.new()
	ice_mat.albedo_color = Color(
		GameConfigScript.COLOR_ICE.r,
		GameConfigScript.COLOR_ICE.g,
		GameConfigScript.COLOR_ICE.b,
		0.86
	)
	ice_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ice_mat.roughness = 0.14
	ice_mat.metallic = 0.12
	ice_mat.emission_enabled = true
	ice_mat.emission = GameConfigScript.COLOR_ICE
	ice_mat.emission_energy_multiplier = 0.18
	ice_mesh.material = ice_mat

	var ice_mm := MultiMesh.new()
	ice_mm.transform_format = MultiMesh.TRANSFORM_3D
	ice_mm.mesh = ice_mesh
	ice_mm.instance_count = count

	_ice_mm_node = MultiMeshInstance3D.new()
	_ice_mm_node.name = "IceTilesMultiMesh"
	_ice_mm_node.multimesh = ice_mm
	_ice_mm_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ice_mm_node)

	_visuals_ready = true


func _resize_multimeshes(count: int) -> void:
	if _snow_mm_node != null and _snow_mm_node.multimesh != null:
		_snow_mm_node.multimesh.instance_count = count
	if _ice_mm_node != null and _ice_mm_node.multimesh != null:
		_ice_mm_node.multimesh.instance_count = count


func _refresh_all_visuals() -> void:
	if not _visuals_ready:
		return
	var count := _columns * _rows
	for i in range(count):
		_update_visual_cell(i)


func _update_visual_cells(indices: PackedInt32Array) -> void:
	if not _visuals_ready:
		return
	for idx in indices:
		_update_visual_cell(idx)


func _update_visual_cell(idx: int) -> void:
	var snow_mm := _snow_mm_node.multimesh
	var ice_mm := _ice_mm_node.multimesh
	var zero_xform := Transform3D(Basis.from_scale(Vector3.ZERO), Vector3(0.0, -5.0, 0.0))

	var cell := Vector2i(idx % _columns, idx / _columns)
	var world_pos := cell_to_world(cell)
	var surface := _surface_type[idx]

	if surface == SurfaceType.SNOW and _snow_amount[idx] > EPSILON:
		var depth := clampf(_snow_amount[idx] / _cell_capacity, 0.0, 1.0)
		var sx := lerpf(0.72, 1.08, depth)
		var sy := lerpf(0.22, 1.0, depth)
		var pos := Vector3(world_pos.x, 0.08 * sy, world_pos.z)
		snow_mm.set_instance_transform(idx, Transform3D(Basis.from_scale(Vector3(sx, sy, sx)), pos))
		ice_mm.set_instance_transform(idx, zero_xform)
	elif surface == SurfaceType.ICE and _ice_mass[idx] > EPSILON:
		var pos := Vector3(world_pos.x, 0.035, world_pos.z)
		ice_mm.set_instance_transform(idx, Transform3D(Basis.IDENTITY, pos))
		snow_mm.set_instance_transform(idx, zero_xform)
	else:
		snow_mm.set_instance_transform(idx, zero_xform)
		ice_mm.set_instance_transform(idx, zero_xform)
