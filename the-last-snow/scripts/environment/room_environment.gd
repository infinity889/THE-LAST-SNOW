class_name RoomEnvironment
extends Node3D

## Environment controller for the Victorian Christmas living room arena.
## Manages wall visibility modes (cinematic vs. isometric gameplay), window and
## snow globe intact/broken states, independent emissive lighting controls,
## fireplace heat illumination, animated clock part references, and gameplay markers.

signal mode_changed(is_gameplay_mode: bool)
signal window_state_changed(is_broken: bool)
signal snow_globe_state_changed(is_broken: bool)

const REQUIRED_MARKERS: Array[String] = [
	"Player_Spawn",
	"Nutcracker_Intro_Position",
	"Nutcracker_Camera_Target",
	"Castle_Target",
	"Castle_Damage_Effect_Origin",
	"Mouse_Spawn_A",
	"Mouse_Spawn_B",
	"Mouse_Spawn_C",
	"Snow_Window_Source",
	"Snow_Accumulation_Zone",
	"SnowGlobe_Magic_Origin",
	"HeatZone_Origin",
	"Firewood_Drop_Target",
	"Fire_Particles_Origin",
	"Wood_Source_A",
	"Wood_Source_B",
	"Stone_Start",
	"Stone_Window_Impact",
	"Stone_Globe_Impact",
]

@export_group("Initial Environment State")
@export var start_in_gameplay_mode: bool = true
@export var start_window_broken: bool = true
@export var start_snow_globe_broken: bool = true
@export var start_tree_lights_enabled: bool = true
@export var start_castle_lights_enabled: bool = true

@export_group("Fireplace Heat Lighting")
@export var fireplace_base_energy: float = 2.6
@export var fireplace_max_energy: float = 7.5
@export var fireplace_base_range: float = 11.0
@export var fireplace_max_range: float = 21.0
@export var fireplace_base_emission: float = 4.5
@export var fireplace_max_emission: float = 11.5

@export_group("Emissive Intensities")
@export var tree_lights_on_emission: float = 5.2
@export var castle_windows_on_emission: float = 5.2

@onready var room_model: Node3D = $Environment/RoomModel
@onready var gameplay_camera: Camera3D = $Cameras/GameplayCamera
@onready var intro_camera: Camera3D = $Cameras/IntroCamera
@onready var fireplace_light: OmniLight3D = $Lighting/FireplaceLight
@onready var castle_light: OmniLight3D = $Lighting/CastleLight
@onready var christmas_ambient_light: OmniLight3D = $Lighting/ChristmasAmbientLight
@onready var snow_globe_light: OmniLight3D = $Lighting/SnowGlobeLight
@onready var window_moon_fill: OmniLight3D = $Lighting/WindowMoonFill
@onready var moonlight: DirectionalLight3D = $Lighting/Moonlight
@onready var dynamic_snow_container: Node3D = $DynamicSnow
@onready var entities_container: Node3D = $Entities

# Base lighting energies captured at startup for clean intro/gameplay scaling
var _base_castle_light_energy: float = 1.15
var _base_christmas_light_energy: float = 1.5
var _base_globe_light_energy: float = 1.4
var _base_globe_light_range: float = 9.0
var _base_window_moon_energy: float = 1.9
var _heat_zone_ring: Node3D = null
var _catapult_stone_initial_pos: Vector3 = Vector3.ZERO
var _curtain_left_base_rot: Vector3 = Vector3.ZERO
var _curtain_right_base_rot: Vector3 = Vector3.ZERO

# Wall visibility groups
var walls_always_visible: Node3D
var walls_camera_occlusion: Node3D

# Window objects
var window_frame: Node3D
var window_glass_intact: Node3D
var window_glass_shards: Node3D
var window_handle: Node3D
var curtain_left: Node3D
var curtain_right: Node3D
var window_exterior_background: Node3D

# Snow globe objects
var globe_base: Node3D
var globe_miniature_village: Node3D
var globe_glass_intact: Node3D
var globe_glass_broken: Node3D
var globe_shards: Node3D

# Christmas tree objects
var tree_trunk: Node3D
var tree_branches: Node3D
var tree_ornaments: Node3D
var tree_lights: MeshInstance3D
var tree_star: Node3D

# Toy castle objects
var castle_body: Node3D
var castle_gate: Node3D
var castle_windows: MeshInstance3D
var castle_gears: Node3D
var castle_rug: Node3D

# Fireplace objects
var fireplace_body: Node3D
var fireplace_grate: Node3D
var fireplace_fire: MeshInstance3D
var firewood_pile: Node3D

# Grandfather clock animated components
var clock_body: Node3D
var clock_face: Node3D
var clock_hour_hand: Node3D
var clock_minute_hand: Node3D
var clock_pendulum: Node3D

# Mouse entrances and cutscene props
var hole_a: Node3D
var hole_b: Node3D
var hole_c: Node3D
var catapult_stone: Node3D
var wood_chunk: Node3D

# Unique runtime material overrides so each light group can be animated independently
var _tree_lights_material: StandardMaterial3D
var _castle_windows_material: StandardMaterial3D
var _fireplace_fire_material: StandardMaterial3D

# Cached spatial reference markers
var _markers: Dictionary = {}
var _intro_camera_markers: Dictionary = {}

# Current state tracking
var is_gameplay_mode: bool = true
var is_window_broken: bool = true
var is_snow_globe_broken: bool = true
var are_tree_lights_enabled: bool = true
var are_castle_lights_enabled: bool = true
var fireplace_heat_level: float = 0.0


func _ready() -> void:
	if castle_light != null:
		_base_castle_light_energy = castle_light.light_energy
	if christmas_ambient_light != null:
		_base_christmas_light_energy = christmas_ambient_light.light_energy
	if snow_globe_light != null:
		_base_globe_light_energy = snow_globe_light.light_energy
		_base_globe_light_range = snow_globe_light.omni_range
	if window_moon_fill != null:
		_base_window_moon_energy = window_moon_fill.light_energy
	_resolve_environment_nodes()
	_disable_duplicate_imported_proxies()
	_ensure_no_static_floor_snow()
	_setup_unique_emissive_materials()
	_cache_markers()
	_apply_initial_states()


func _resolve_environment_nodes() -> void:
	if room_model == null:
		push_error("RoomEnvironment: Missing Environment/RoomModel node.")
		return

	walls_always_visible = _find_node3d("Walls_Always_Visible")
	walls_camera_occlusion = _find_node3d("Walls_Camera_Occlusion")

	window_frame = _find_node3d("Window_Frame")
	window_glass_intact = _find_node3d("Window_Glass_Intact")
	window_glass_shards = _find_node3d("Window_Glass_Shards")
	window_handle = _find_node3d("Window_Handle")
	curtain_left = _find_node3d("Curtain_Left")
	curtain_right = _find_node3d("Curtain_Right")
	window_exterior_background = _find_node3d("Window_Exterior_Background")

	globe_base = _find_node3d("Globe_Base")
	globe_miniature_village = _find_node3d("Globe_Miniature_Village")
	globe_glass_intact = _find_node3d("Globe_Glass_Intact")
	globe_glass_broken = _find_node3d("Globe_Glass_Broken")
	globe_shards = _find_node3d("Globe_Shards")

	tree_trunk = _find_node3d("Tree_Trunk")
	tree_branches = _find_node3d("Tree_Branches")
	tree_ornaments = _find_node3d("Tree_Ornaments")
	tree_lights = _find_node3d("Tree_Lights") as MeshInstance3D
	tree_star = _find_node3d("Tree_Star")

	castle_body = _find_node3d("Castle_Body")
	castle_gate = _find_node3d("Castle_Gate")
	castle_windows = _find_node3d("Castle_Windows") as MeshInstance3D
	castle_gears = _find_node3d("Castle_Gears")
	castle_rug = _find_node3d("Castle_Rug")

	fireplace_body = _find_node3d("Fireplace_Body")
	fireplace_grate = _find_node3d("Fireplace_Grate")
	fireplace_fire = _find_node3d("Fireplace_Fire") as MeshInstance3D
	firewood_pile = _find_node3d("Firewood_Pile")

	clock_body = _find_node3d("Clock_Body")
	clock_face = _find_node3d("Clock_Face")
	clock_hour_hand = _find_node3d("Clock_Hour_Hand")
	clock_minute_hand = _find_node3d("Clock_Minute_Hand")
	clock_pendulum = _find_node3d("Clock_Pendulum")

	hole_a = _find_node3d("Hole_A")
	hole_b = _find_node3d("Hole_B")
	hole_c = _find_node3d("Hole_C")
	catapult_stone = _find_node3d("Catapult_Stone")
	wood_chunk = _find_node3d("Wood_Chunk")
	_heat_zone_ring = _find_node3d("HeatZone_Ring")
	if catapult_stone != null:
		_catapult_stone_initial_pos = catapult_stone.global_position
	if curtain_left != null:
		_curtain_left_base_rot = curtain_left.rotation
	if curtain_right != null:
		_curtain_right_base_rot = curtain_right.rotation


func _disable_duplicate_imported_proxies() -> void:
	# Explicit, editable collision primitives live under CollisionGeometry.
	# Disable auto-imported GLB boundary proxies so there are no duplicate StaticBody3D colliders.
	var imported_proxies := _find_node3d("Collision_Proxies_Root")
	if imported_proxies == null:
		return
	for child in imported_proxies.get_children():
		if child is CollisionObject3D:
			var col_obj := child as CollisionObject3D
			col_obj.collision_layer = 0
			col_obj.collision_mask = 0
			for sub in col_obj.get_children():
				if sub is CollisionShape3D:
					(sub as CollisionShape3D).disabled = true


func _ensure_no_static_floor_snow() -> void:
	if room_model == null:
		return
	var forbidden_tokens: Array[String] = [
		"snow_preview",
		"static_snow",
		"decorative_floor_snow",
	]
	var stack: Array[Node] = [room_model]
	while not stack.is_empty():
		var current: Node = stack.pop_back()
		for child in current.get_children():
			stack.append(child)
		var lname := current.name.to_lower()
		for token in forbidden_tokens:
			if lname.contains(token) and current is Node3D:
				(current as Node3D).visible = false


func _setup_unique_emissive_materials() -> void:
	_tree_lights_material = _duplicate_surface_material(tree_lights, 0)
	_castle_windows_material = _duplicate_surface_material(castle_windows, 0)
	_fireplace_fire_material = _duplicate_surface_material(fireplace_fire, 0)


func _duplicate_surface_material(mesh_inst: MeshInstance3D, surface_idx: int) -> StandardMaterial3D:
	if mesh_inst == null or mesh_inst.mesh == null:
		return null
	if surface_idx >= mesh_inst.mesh.get_surface_count():
		return null
	var source_mat: Material = mesh_inst.get_active_material(surface_idx)
	if source_mat == null:
		return null
	var unique_mat := source_mat.duplicate() as StandardMaterial3D
	if unique_mat != null:
		mesh_inst.set_surface_override_material(surface_idx, unique_mat)
	return unique_mat


func _cache_markers() -> void:
	_markers.clear()
	for marker_name in REQUIRED_MARKERS:
		var node := _find_node3d(marker_name)
		if node == null:
			var fallback_container := get_node_or_null("GameplayMarkers")
			if fallback_container != null:
				node = fallback_container.find_child(marker_name, true, false) as Node3D
		if node != null:
			_markers[marker_name] = node
		else:
			push_warning("RoomEnvironment: Required marker '%s' not found." % marker_name)

	_intro_camera_markers.clear()
	var cam_markers_root := get_node_or_null("GameplayMarkers/CinematicCameraMarkers")
	if cam_markers_root != null:
		for child in cam_markers_root.get_children():
			if child is Node3D:
				_intro_camera_markers[child.name] = child


func _apply_initial_states() -> void:
	if start_in_gameplay_mode:
		set_gameplay_mode(true)
	else:
		set_cinematic_mode(true)

	if start_window_broken:
		set_window_broken()
	else:
		set_window_intact()

	if start_snow_globe_broken:
		set_snow_globe_broken()
	else:
		set_snow_globe_intact()

	set_tree_lights_enabled(start_tree_lights_enabled)
	set_castle_lights_enabled(start_castle_lights_enabled)
	set_fireplace_heat_level(0.0)


func _find_node3d(target_name: String) -> Node3D:
	if room_model == null:
		return null
	return room_model.find_child(target_name, true, false) as Node3D


## Shows all four walls and attached decorations for cinematic presentation.
func set_cinematic_mode(switch_camera: bool = false) -> void:
	is_gameplay_mode = false
	if walls_always_visible != null:
		walls_always_visible.visible = true
	if walls_camera_occlusion != null:
		walls_camera_occlusion.visible = true
	if switch_camera:
		set_active_camera_intro()
	mode_changed.emit(false)


## Hides the two camera-facing walls and their attached decorations while keeping
## rear walls and all physical collision boundaries active.
func set_gameplay_mode(switch_camera: bool = false) -> void:
	is_gameplay_mode = true
	if walls_always_visible != null:
		walls_always_visible.visible = true
	if walls_camera_occlusion != null:
		walls_camera_occlusion.visible = false
	if switch_camera:
		set_active_camera_gameplay()
	mode_changed.emit(true)


func set_active_camera_gameplay() -> void:
	if gameplay_camera != null:
		gameplay_camera.current = true
	if intro_camera != null:
		intro_camera.current = false


func set_active_camera_intro(preset_name: String = "") -> void:
	if preset_name != "" and _intro_camera_markers.has(preset_name) and intro_camera != null:
		var marker: Node3D = _intro_camera_markers[preset_name]
		intro_camera.global_transform = marker.global_transform
	if intro_camera != null:
		intro_camera.current = true
	if gameplay_camera != null:
		gameplay_camera.current = false


func get_intro_camera_preset_names() -> PackedStringArray:
	var names := PackedStringArray()
	for key in _intro_camera_markers.keys():
		names.append(str(key))
	return names


func set_window_intact() -> void:
	is_window_broken = false
	if window_frame != null:
		window_frame.visible = true
	if window_glass_intact != null:
		window_glass_intact.visible = true
	if window_glass_shards != null:
		window_glass_shards.visible = false
	window_state_changed.emit(false)


func set_window_broken() -> void:
	is_window_broken = true
	if window_frame != null:
		window_frame.visible = true
	if window_glass_intact != null:
		window_glass_intact.visible = false
	if window_glass_shards != null:
		window_glass_shards.visible = true
	window_state_changed.emit(true)


func set_snow_globe_intact() -> void:
	is_snow_globe_broken = false
	if globe_base != null:
		globe_base.visible = true
	if globe_miniature_village != null:
		globe_miniature_village.visible = true
	if globe_glass_intact != null:
		globe_glass_intact.visible = true
	if globe_glass_broken != null:
		globe_glass_broken.visible = false
	if globe_shards != null:
		globe_shards.visible = false
	snow_globe_state_changed.emit(false)


func set_snow_globe_broken() -> void:
	is_snow_globe_broken = true
	if globe_base != null:
		globe_base.visible = true
	if globe_miniature_village != null:
		globe_miniature_village.visible = true
	if globe_glass_intact != null:
		globe_glass_intact.visible = false
	if globe_glass_broken != null:
		globe_glass_broken.visible = true
	if globe_shards != null:
		globe_shards.visible = true
	snow_globe_state_changed.emit(true)


func set_tree_lights_enabled(enabled: bool) -> void:
	are_tree_lights_enabled = enabled
	set_tree_lights_intensity(1.0 if enabled else 0.0)


func set_tree_lights_intensity(normalized_intensity: float) -> void:
	var clamped := clampf(normalized_intensity, 0.0, 1.5)
	are_tree_lights_enabled = clamped > 0.01
	if _tree_lights_material != null:
		_tree_lights_material.emission_enabled = clamped > 0.001
		_tree_lights_material.emission_energy_multiplier = tree_lights_on_emission * clamped
	if christmas_ambient_light != null:
		christmas_ambient_light.light_energy = lerpf(0.06, _base_christmas_light_energy, clampf(clamped, 0.0, 1.0))


func set_castle_lights_enabled(enabled: bool) -> void:
	are_castle_lights_enabled = enabled
	set_castle_lights_intensity(1.0 if enabled else 0.0)


func set_castle_lights_intensity(normalized_intensity: float) -> void:
	var clamped := clampf(normalized_intensity, 0.0, 1.5)
	are_castle_lights_enabled = clamped > 0.01
	if _castle_windows_material != null:
		_castle_windows_material.emission_enabled = clamped > 0.001
		_castle_windows_material.emission_energy_multiplier = castle_windows_on_emission * clamped
	if castle_light != null:
		castle_light.light_energy = lerpf(0.1, _base_castle_light_energy, clampf(clamped, 0.0, 1.0))


## Controls fireplace light energy, light range, and fire mesh emission independently.
## normalized_heat: 0.0 = base fireplace warmth, 1.0 = maximum sabotage heat.
func set_fireplace_heat_level(normalized_heat: float) -> void:
	fireplace_heat_level = clampf(normalized_heat, 0.0, 1.0)
	if fireplace_light != null:
		fireplace_light.light_energy = lerpf(fireplace_base_energy, fireplace_max_energy, fireplace_heat_level)
		fireplace_light.omni_range = lerpf(fireplace_base_range, fireplace_max_range, fireplace_heat_level)
	if _fireplace_fire_material != null:
		_fireplace_fire_material.emission_enabled = true
		_fireplace_fire_material.emission_energy_multiplier = lerpf(
			fireplace_base_emission,
			fireplace_max_emission,
			fireplace_heat_level
		)


func get_marker(marker_name: String) -> Node3D:
	return _markers.get(marker_name, null) as Node3D


func get_marker_position(marker_name: String) -> Vector3:
	var marker := get_marker(marker_name)
	if marker == null:
		return Vector3.ZERO
	return marker.global_position


func get_all_markers() -> Dictionary:
	return _markers.duplicate()


func get_clock_parts() -> Dictionary:
	return {
		"body": clock_body,
		"face": clock_face,
		"hour_hand": clock_hour_hand,
		"minute_hand": clock_minute_hand,
		"pendulum": clock_pendulum,
	}


func get_invasion_routes() -> Dictionary:
	var routes: Dictionary = {}
	var nav_root := get_node_or_null("Navigation")
	if nav_root == null:
		return routes
	for route_node in nav_root.get_children():
		var points := PackedVector3Array()
		for wp in route_node.get_children():
			if wp is Node3D:
				points.append((wp as Node3D).global_position)
		routes[route_node.name] = points
	return routes


## Places the room into its quiet, dark pre-cinematic Christmas Eve state:
## all four walls visible, intact window & snow globe, dim/off decorative lights,
## weak fireplace embers, hidden stone, clock hands just before midnight.
func reset_to_intro_state() -> void:
	set_cinematic_mode(true)
	set_active_camera_intro("Camera_Intro_Room")
	set_window_intact()
	set_snow_globe_intact()
	set_tree_lights_intensity(0.0)
	set_castle_lights_intensity(0.0)
	set_fireplace_intro_weak()
	set_globe_magic_light(0.45, 7.5)
	if window_moon_fill != null:
		window_moon_fill.light_energy = _base_window_moon_energy * 0.72
	if _heat_zone_ring != null:
		_heat_zone_ring.visible = false
	if catapult_stone != null:
		catapult_stone.visible = false
		var start_pos := get_marker_position("Stone_Start")
		if start_pos != Vector3.ZERO:
			catapult_stone.global_position = start_pos
		else:
			catapult_stone.global_position = _catapult_stone_initial_pos
		catapult_stone.rotation = Vector3.ZERO
	if clock_hour_hand != null:
		clock_hour_hand.rotation = Vector3(0.0, 0.0, deg_to_rad(1.2))
	if clock_minute_hand != null:
		clock_minute_hand.rotation = Vector3(0.0, 0.0, deg_to_rad(14.0))
	if clock_pendulum != null:
		clock_pendulum.rotation = Vector3.ZERO
	set_curtain_gust(0.0, 0.0)


func set_fireplace_intro_weak() -> void:
	fireplace_heat_level = 0.0
	if fireplace_light != null:
		fireplace_light.light_energy = 0.75
		fireplace_light.omni_range = 6.8
	if _fireplace_fire_material != null:
		_fireplace_fire_material.emission_enabled = true
		_fireplace_fire_material.emission_energy_multiplier = 1.6


func set_globe_magic_light(energy: float, range_val: float = -1.0) -> void:
	if snow_globe_light != null:
		snow_globe_light.light_energy = maxf(0.0, energy)
		snow_globe_light.omni_range = range_val if range_val > 0.0 else _base_globe_light_range


func set_heat_ring_visible(vis: bool) -> void:
	if _heat_zone_ring != null:
		_heat_zone_ring.visible = vis


func set_curtain_gust(strength: float, phase: float) -> void:
	if curtain_left != null:
		curtain_left.rotation = _curtain_left_base_rot + Vector3(0.0, sin(phase) * 0.08 * strength, -0.09 * strength * (0.65 + 0.35 * sin(phase * 1.4)))
	if curtain_right != null:
		curtain_right.rotation = _curtain_right_base_rot + Vector3(0.0, -sin(phase + 0.6) * 0.08 * strength, -0.09 * strength * (0.65 + 0.35 * cos(phase * 1.3)))


func get_arena_bounds() -> Rect2:
	# Exact interior wooden floor area from FloorCollision (33.0 x 27.0 centered at origin)
	return Rect2(-16.5, -13.5, 33.0, 27.0)


func get_furniture_exclusion_zones() -> Array[Dictionary]:
	var zones: Array[Dictionary] = []
	var col_root := get_node_or_null("CollisionGeometry")
	if col_root == null:
		return zones
	var castle_body_col := col_root.get_node_or_null("CastleCollision") as Node3D
	if castle_body_col != null:
		zones.append({"pos": castle_body_col.global_position, "half_extents": Vector2(1.75, 1.75), "is_box": true})
	var furn_root := col_root.get_node_or_null("FurnitureCollisions")
	if furn_root != null:
		for child in furn_root.get_children():
			if not (child is Node3D):
				continue
			var n3 := child as Node3D
			var shape_node := n3.get_node_or_null("CollisionShape3D") as CollisionShape3D
			if shape_node == null or shape_node.shape == null:
				continue
			if shape_node.shape is BoxShape3D:
				var sz := (shape_node.shape as BoxShape3D).size
				zones.append({
					"pos": n3.global_position,
					"half_extents": Vector2(sz.x * 0.5 + 0.35, sz.z * 0.5 + 0.35),
					"is_box": true,
				})
			elif shape_node.shape is CylinderShape3D:
				var rad := (shape_node.shape as CylinderShape3D).radius
				zones.append({
					"pos": n3.global_position,
					"radius": rad + 0.35,
					"is_box": false,
				})
	return zones
