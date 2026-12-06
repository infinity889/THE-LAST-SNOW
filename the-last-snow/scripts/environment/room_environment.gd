class_name RoomEnvironment
extends Node3D

## Environment controller for the Victorian Christmas living room arena.
## Manages wall visibility modes (cinematic vs. isometric gameplay), window and
## snow globe intact/broken states, independent emissive lighting controls,
## fireplace heat illumination, animated clock part references, and gameplay markers.

signal mode_changed(is_gameplay_mode: bool)
signal window_state_changed(is_broken: bool)
signal snow_globe_state_changed(is_broken: bool)

const VisualPolish := preload("res://scripts/visuals/visual_polish_helper.gd")
const DIORAMA_BACKDROP_SHADER := preload("res://shaders/diorama_backdrop.gdshader")
const HEAT_ZONE_RING_SHADER := preload("res://shaders/heat_zone_ring.gdshader")
const STYLIZED_GLASS_SHADER := preload("res://shaders/stylized_glass.gdshader")

const GAMEPLAY_CAM_BASE_POS := Vector3(-28.4, 33.6, 28.4)
const GAMEPLAY_CAM_BASE_TARGET := Vector3(0.0, 0.55, 0.0)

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
@export var fireplace_base_energy: float = 3.05
@export var fireplace_max_energy: float = 5.4
@export var fireplace_base_range: float = 14.0
@export var fireplace_max_range: float = 17.5
@export var fireplace_base_emission: float = 2.35
@export var fireplace_max_emission: float = 4.6

@export_group("Emissive Intensities")
@export var tree_lights_on_emission: float = 2.95
@export var castle_windows_on_emission: float = 2.85
@export var garland_lights_on_emission: float = 2.85
@export var chandelier_bulbs_on_emission: float = 2.25

@onready var room_model: Node3D = $Environment/RoomModel
@onready var world_environment: WorldEnvironment = get_node_or_null("WorldEnvironment") as WorldEnvironment
@onready var gameplay_camera: Camera3D = $Cameras/GameplayCamera
@onready var intro_camera: Camera3D = $Cameras/IntroCamera
@onready var fireplace_light: OmniLight3D = $Lighting/FireplaceLight
@onready var castle_light: OmniLight3D = $Lighting/CastleLight
@onready var christmas_ambient_light: OmniLight3D = $Lighting/ChristmasAmbientLight
@onready var snow_globe_light: OmniLight3D = $Lighting/SnowGlobeLight
@onready var window_moon_fill: Light3D = $Lighting/WindowMoonFill
@onready var moonlight: DirectionalLight3D = $Lighting/Moonlight
@onready var wall_sconce_fill: OmniLight3D = get_node_or_null("Lighting/WallSconceFill") as OmniLight3D
@onready var wall_sconce_fill_east: OmniLight3D = get_node_or_null("Lighting/WallSconceFillEast") as OmniLight3D
@onready var wall_sconce_fill_south: OmniLight3D = get_node_or_null("Lighting/WallSconceFillSouth") as OmniLight3D
@onready var interior_warm_fill: OmniLight3D = get_node_or_null("Lighting/InteriorWarmFill") as OmniLight3D
@onready var dynamic_snow_container: Node3D = $DynamicSnow
@onready var entities_container: Node3D = $Entities

# Base lighting energies captured at startup for clean single-source-of-truth intro/gameplay scaling
var _base_ambient_color: Color = Color(0.878, 0.816, 0.737, 1.0)
var _base_ambient_energy: float = 0.62
var _base_castle_light_energy: float = 1.45
var _base_christmas_light_energy: float = 3.15
var _base_globe_light_energy: float = 0.88
var _base_globe_light_range: float = 6.2
var _base_window_moon_energy: float = 2.15
var _base_wall_sconce_energy: float = 1.75
var _base_wall_sconce_east_energy: float = 1.65
var _base_wall_sconce_south_energy: float = 1.50
var _base_interior_fill_energy: float = 1.25
var _fireplace_base_pos: Vector3 = Vector3(13.85, 1.35, 4.6)
var _fireplace_target_energy: float = 2.75
var _fireplace_target_emission: float = 2.25
var _tree_light_level: float = 1.0
var _tree_gift_charge_boost: float = 0.0
var _tree_gift_flash_boost: float = 0.0
var _tree_gift_wave_progress: float = -1.0
var _tree_star_material: StandardMaterial3D = null
var _base_tree_star_emission: float = 1.85
var _festive_blend: float = 1.0
var _atmosphere_time: float = 0.0
var _cam_follow_offset: Vector3 = Vector3.ZERO
var _heat_zone_ring: Node3D = null
var _heat_zone_overlay: MeshInstance3D = null
var _heat_zone_shader_mat: ShaderMaterial = null
var _diorama_backdrop: MeshInstance3D = null
var _parlor_ceiling: Node3D = null
var _window_moon_beam: MeshInstance3D = null
var _window_moon_shaft: MeshInstance3D = null
var _globe_magic_particles: CPUParticles3D = null
var _tree_glow_halos: Array[MeshInstance3D] = []
var _tree_glow_base_alphas: Array[float] = []
var _candle_halos: Array[MeshInstance3D] = []
var _garland_halos: Array[MeshInstance3D] = []
var _garland_halo_base_alphas: Array[float] = []
var _chandelier_halos: Array[MeshInstance3D] = []
var _fireplace_halo: MeshInstance3D = null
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
var _garland_lights_material: StandardMaterial3D
var _chandelier_bulb_material: StandardMaterial3D
var _garland_halo_material: StandardMaterial3D
var _candle_halo_material: StandardMaterial3D
var _chandelier_halo_material: StandardMaterial3D

# Cached spatial reference markers
var _markers: Dictionary = {}
var _intro_camera_markers: Dictionary = {}

# Current state tracking
var is_gameplay_mode: bool = true
var is_first_person_view: bool = false
var is_window_broken: bool = true
var is_snow_globe_broken: bool = true
var are_tree_lights_enabled: bool = true
var are_castle_lights_enabled: bool = true
var fireplace_heat_level: float = 0.0


func _ready() -> void:
	if world_environment != null and world_environment.environment != null:
		_base_ambient_color = world_environment.environment.ambient_light_color
		_base_ambient_energy = world_environment.environment.ambient_light_energy
	if castle_light != null:
		_base_castle_light_energy = castle_light.light_energy
	if christmas_ambient_light != null:
		_base_christmas_light_energy = christmas_ambient_light.light_energy
	if snow_globe_light != null:
		_base_globe_light_energy = snow_globe_light.light_energy
		_base_globe_light_range = snow_globe_light.omni_range
	if window_moon_fill != null:
		_base_window_moon_energy = window_moon_fill.light_energy
	if wall_sconce_fill != null:
		_base_wall_sconce_energy = wall_sconce_fill.light_energy
	if wall_sconce_fill_east != null:
		_base_wall_sconce_east_energy = wall_sconce_fill_east.light_energy
	if wall_sconce_fill_south != null:
		_base_wall_sconce_south_energy = wall_sconce_fill_south.light_energy
	if interior_warm_fill != null:
		_base_interior_fill_energy = interior_warm_fill.light_energy
	if fireplace_light != null:
		_fireplace_base_pos = fireplace_light.position
		fireplace_base_energy = fireplace_light.light_energy
		fireplace_base_range = fireplace_light.omni_range
	_resolve_environment_nodes()
	_disable_duplicate_imported_proxies()
	_ensure_no_static_floor_snow()
	_configure_shadow_casting()
	_configure_lighting_layers()
	_setup_unique_emissive_materials()
	_polish_room_materials()
	_cache_markers()
	_build_diorama_polish()
	reset_gameplay_camera()
	_apply_initial_states()


func _process(delta: float) -> void:
	_atmosphere_time += delta
	# Low-amplitude smooth natural firelight flicker (never aggressive or distracting)
	if fireplace_light != null:
		var flicker := (
			sin(_atmosphere_time * 4.8) * 0.028
			+ sin(_atmosphere_time * 8.7 + 1.4) * 0.016
			+ cos(_atmosphere_time * 2.6 + 0.6) * 0.016
		)
		var energy_scale := 1.0 + flicker * (1.0 + fireplace_heat_level * 0.22)
		fireplace_light.light_energy = maxf(0.25, _fireplace_target_energy * energy_scale)
		fireplace_light.position = _fireplace_base_pos + Vector3(
			sin(_atmosphere_time * 3.5) * 0.020,
			cos(_atmosphere_time * 4.3) * 0.018,
			sin(_atmosphere_time * 3.1 + 1.1) * 0.022
		)
		if _fireplace_fire_material != null:
			_fireplace_fire_material.emission_energy_multiplier = maxf(0.65, _fireplace_target_emission * (1.0 + flicker * 0.9))
		if _fireplace_halo != null and _fireplace_halo.mesh != null:
			var hmat := _fireplace_halo.mesh.surface_get_material(0) as StandardMaterial3D
			if hmat != null:
				hmat.albedo_color.a = clampf((0.20 + fireplace_heat_level * 0.14) * (1.0 + flicker * 1.2), 0.10, 0.38)

	# Restrained warm festive Christmas tree shimmer (+ optional temporary Christmas Blessings charge/release overlay)
	if _tree_lights_material != null and _tree_light_level > 0.01:
		var twinkle := 0.96 + 0.04 * sin(_atmosphere_time * 2.0) + 0.02 * cos(_atmosphere_time * 4.1)
		var gift_light_mult := 1.0 + _tree_gift_charge_boost * 0.58 + _tree_gift_flash_boost * 0.95
		_tree_lights_material.emission_energy_multiplier = tree_lights_on_emission * _tree_light_level * twinkle * gift_light_mult
		if _tree_star_material != null:
			var star_mult := 1.0 + _tree_gift_charge_boost * 1.25 + _tree_gift_flash_boost * 2.25
			_tree_star_material.emission_energy_multiplier = _base_tree_star_emission * clampf(_tree_light_level, 0.0, 1.0) * star_mult
		if christmas_ambient_light != null:
			var base_tree_e := lerpf(0.0, _base_christmas_light_energy, clampf(_tree_light_level, 0.0, 1.0))
			var amb_mult := 1.0 + _tree_gift_charge_boost * 0.34 + _tree_gift_flash_boost * 0.52
			christmas_ambient_light.light_energy = base_tree_e * (0.97 + 0.03 * sin(_atmosphere_time * 2.0)) * amb_mult
		var halo_count := maxi(1, _tree_glow_halos.size())
		for i in range(_tree_glow_halos.size()):
			var halo := _tree_glow_halos[i]
			if halo != null and halo.mesh != null:
				var hm := halo.mesh.surface_get_material(0) as StandardMaterial3D
				if hm != null:
					var wave := 0.92 + 0.08 * sin(_atmosphere_time * (1.7 + float(i % 3) * 0.50) + float(i) * 1.7)
					var halo_boost := 1.0 + _tree_gift_charge_boost * (0.75 if i == 0 else 0.38)
					if _tree_gift_flash_boost > 0.001 and i == 0:
						halo_boost += _tree_gift_flash_boost * 1.15
					if _tree_gift_wave_progress >= 0.0 and _tree_gift_wave_progress <= 1.2:
						var frac_i := float(i) / float(maxi(1, halo_count - 1))
						var dist_w := absf(frac_i - _tree_gift_wave_progress)
						var band := clampf(1.0 - dist_w / 0.36, 0.0, 1.0)
						halo_boost += band * band * 0.95
					hm.albedo_color.a = clampf(_tree_glow_base_alphas[i] * clampf(_tree_light_level, 0.0, 1.0) * wave * halo_boost, 0.0, 0.72)

	# Subtle warm breathing on garland fairy lights & batched halos
	if _garland_lights_material != null:
		var g_level := lerpf(0.12, 1.0, _festive_blend)
		var g_wave := 0.96 + 0.04 * sin(_atmosphere_time * 1.65 + 0.8)
		_garland_lights_material.emission_energy_multiplier = garland_lights_on_emission * g_level * g_wave
	if _garland_halo_material != null:
		var gw := 0.93 + 0.07 * sin(_atmosphere_time * 1.7 + 0.4)
		_garland_halo_material.albedo_color.a = 0.34 * lerpf(0.06, 1.0, _festive_blend) * gw

	# Subtle organic candlelight breathing on batched wall sconce halos
	if _candle_halo_material != null:
		var c_scale := lerpf(0.55, 1.0, _festive_blend)
		_candle_halo_material.albedo_color.a = (0.36 + 0.032 * sin(_atmosphere_time * 3.1) + 0.016 * cos(_atmosphere_time * 5.7)) * c_scale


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


func _configure_shadow_casting() -> void:
	# Prevent outer shell walls and occlusion walls from casting harsh diagonal shadow
	# cuts across the interior or changing shadows when toggling First-Person vs Isometric.
	# Furniture, Toy Castle, Christmas Tree, Snow Globe, Fireplace, and characters keep shadows.
	var no_shadow_names: Array[String] = [
		"Wall_North",
		"Wall_East",
		"Wall_South",
		"Wall_West",
		"Window_Exterior_Background",
		"Window_Glass_Intact",
		"Window_Glass_Shards",
		"Globe_Glass_Intact",
		"Globe_Glass_Broken",
		"Globe_Shards",
		"Christmas_Garlands",
		"Christmas_Garlands_Occlusion",
		"Christmas_Wreaths",
		"Christmas_Wreath_South",
		"Christmas_Wreath_Door",
		"Wall_Sconces",
		"Wall_Sconces_Occlusion",
		"Victorian_Paintings_North",
		"Victorian_Paintings_South",
		"Victorian_Paintings_West",
		"Door_Frame",
		"Door_Panel",
		"Door_Handle",
		"BuildSlot_Markers",
		"Castle_Rug",
		"HeatZone_Ring",
	]
	if room_model == null:
		return
	var stack: Array[Node] = [room_model]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		for c in cur.get_children():
			stack.append(c)
		if cur is MeshInstance3D and no_shadow_names.has(cur.name):
			(cur as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Assigns walls, wall decorations, curtains, window frame, and perimeter furniture to
## visual Layer 2 so dedicated warm candlelight fills (WallSconceFillEast / WallSconceFillSouth)
## illuminate the upper room & walls without exceeding OpenGL Compatibility's 8-lights-per-object
## cap on Floor_Parquet or SnowSurface.
func _configure_lighting_layers() -> void:
	if room_model == null:
		return
	var layer2_names: Array[String] = [
		"Wall_North",
		"Wall_East",
		"Wall_South",
		"Wall_West",
		"Christmas_Garlands",
		"Christmas_Garlands_Occlusion",
		"Christmas_Wreaths",
		"Christmas_Wreath_South",
		"Christmas_Wreath_Door",
		"Wall_Sconces",
		"Wall_Sconces_Occlusion",
		"Victorian_Paintings_North",
		"Victorian_Paintings_South",
		"Victorian_Paintings_West",
		"Door_Frame",
		"Door_Panel",
		"Door_Handle",
		"Curtain_Left",
		"Curtain_Right",
		"Window_Frame",
		"Window_Handle",
		"Victorian_Sofa",
		"Victorian_Armchair",
		"Side_Table_Books",
		"Clock_Body",
		"Clock_Face",
		"Clock_Hour_Hand",
		"Clock_Minute_Hand",
		"Clock_Pendulum",
		"ToyCabinet",
		"Fireplace_Body",
		"Fireplace_Grate",
		"Fireplace_Fire",
		"Firewood_Pile",
		"Christmas_Presents_SE",
		"Christmas_Presents_SW",
		"Hole_A",
		"Hole_B",
		"Hole_C",
		"Wooden_Rocking_Horse",
		"Miniature_Wooden_Train",
	]
	var stack: Array[Node] = [room_model]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		for c in cur.get_children():
			stack.append(c)
		if cur is MeshInstance3D and layer2_names.has(cur.name):
			(cur as MeshInstance3D).layers = 2

	# Isolate First-Person ViewModel layer (Layer 5, bit 4 = 16):
	# - Excluded from Isometric GameplayCamera and IntroCamera so FP arms never leak into them.
	# - Included in the 7 key room lights so FP hands react organically to fireplace warmth,
	#   Christmas lights, moonlight, and interior fill (7 room lights + 1 ViewModelFillLight = 8 max).
	const VM_LAYER := 16
	if gameplay_camera != null:
		gameplay_camera.cull_mask = gameplay_camera.cull_mask & (~VM_LAYER)
	if intro_camera != null:
		intro_camera.cull_mask = intro_camera.cull_mask & (~VM_LAYER)
	for room_light in [
		moonlight,
		window_moon_fill,
		fireplace_light,
		christmas_ambient_light,
		castle_light,
		snow_globe_light,
		interior_warm_fill,
	]:
		if room_light != null:
			room_light.light_cull_mask = room_light.light_cull_mask | VM_LAYER


func _setup_unique_emissive_materials() -> void:
	_tree_lights_material = _duplicate_surface_material(tree_lights, 0)
	if _tree_lights_material != null:
		_tree_lights_material.albedo_color = Color(1.0, 0.886, 0.667, 1.0)
		_tree_lights_material.emission = Color(1.0, 0.81, 0.44, 1.0)
	_castle_windows_material = _duplicate_surface_material(castle_windows, 0)
	if _castle_windows_material != null:
		_castle_windows_material.albedo_color = Color(1.0, 0.902, 0.722, 1.0)
		_castle_windows_material.emission = Color(1.0, 0.83, 0.48, 1.0)
	_fireplace_fire_material = _duplicate_surface_material(fireplace_fire, 0)
	if _fireplace_fire_material != null:
		_fireplace_fire_material.albedo_color = Color(1.0, 0.757, 0.541, 1.0)
		_fireplace_fire_material.emission = Color(1.0, 0.66, 0.32, 1.0)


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
	is_first_person_view = false
	if walls_always_visible != null:
		walls_always_visible.visible = true
	if walls_camera_occlusion != null:
		walls_camera_occlusion.visible = true
	if _parlor_ceiling != null:
		_parlor_ceiling.visible = true
	if _diorama_backdrop != null:
		_diorama_backdrop.visible = false
	if switch_camera:
		set_active_camera_intro()
	mode_changed.emit(false)


## Hides the two camera-facing walls and their attached decorations while keeping
## rear walls and all physical collision boundaries active (isometric diorama view).
func set_gameplay_mode(switch_camera: bool = false) -> void:
	is_gameplay_mode = true
	is_first_person_view = false
	if walls_always_visible != null:
		walls_always_visible.visible = true
	if walls_camera_occlusion != null:
		walls_camera_occlusion.visible = false
	if _parlor_ceiling != null:
		_parlor_ceiling.visible = false
	if _diorama_backdrop != null:
		_diorama_backdrop.visible = true
	if switch_camera:
		set_active_camera_gameplay()
	mode_changed.emit(true)


## Enables full 360-degree interior room visibility (all 4 walls + coffered ceiling)
## for First-Person View inside the Victorian Christmas parlor.
func set_first_person_environment() -> void:
	is_gameplay_mode = true
	is_first_person_view = true
	if walls_always_visible != null:
		walls_always_visible.visible = true
	if walls_camera_occlusion != null:
		walls_camera_occlusion.visible = true
	if _parlor_ceiling != null:
		_parlor_ceiling.visible = true
	if _diorama_backdrop != null:
		_diorama_backdrop.visible = false
	if gameplay_camera != null:
		gameplay_camera.current = false
	if intro_camera != null:
		intro_camera.current = false
	mode_changed.emit(true)


func reset_gameplay_camera() -> void:
	_cam_follow_offset = Vector3.ZERO
	if gameplay_camera != null:
		gameplay_camera.look_at_from_position(GAMEPLAY_CAM_BASE_POS, GAMEPLAY_CAM_BASE_TARGET, Vector3.UP)


## Subtle constrained isometric camera follow keeping the Nutcracker comfortably framed
## while always keeping the toy castle and all enemy entrances tactically readable.
func update_gameplay_camera_follow(player_world_pos: Vector3, delta: float) -> void:
	if gameplay_camera == null or not is_gameplay_mode or is_first_person_view:
		return
	if gameplay_camera.projection != Camera3D.PROJECTION_ORTHOGONAL:
		if _diorama_backdrop != null:
			_diorama_backdrop.visible = false
		return
	if _diorama_backdrop != null:
		_diorama_backdrop.visible = true
	var desired := Vector3(
		clampf(player_world_pos.x * 0.20, -2.5, 2.5),
		0.0,
		clampf(player_world_pos.z * 0.18, -2.0, 2.0)
	)
	var blend := clampf(delta * 3.4, 0.0, 1.0)
	_cam_follow_offset = _cam_follow_offset.lerp(desired, blend)
	gameplay_camera.look_at_from_position(
		GAMEPLAY_CAM_BASE_POS + _cam_follow_offset,
		GAMEPLAY_CAM_BASE_TARGET + _cam_follow_offset,
		Vector3.UP
	)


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
	if _window_moon_beam != null:
		_window_moon_beam.visible = false
	if _window_moon_shaft != null:
		_window_moon_shaft.visible = false
	window_state_changed.emit(false)


func set_window_broken() -> void:
	is_window_broken = true
	if window_frame != null:
		window_frame.visible = true
	if window_glass_intact != null:
		window_glass_intact.visible = false
	if window_glass_shards != null:
		window_glass_shards.visible = true
	if _window_moon_beam != null:
		_window_moon_beam.visible = true
	if _window_moon_shaft != null:
		_window_moon_shaft.visible = true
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
	if _globe_magic_particles != null:
		_globe_magic_particles.emitting = false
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
	if _globe_magic_particles != null:
		_globe_magic_particles.emitting = true
	snow_globe_state_changed.emit(true)


func set_tree_lights_enabled(enabled: bool) -> void:
	are_tree_lights_enabled = enabled
	set_tree_lights_intensity(1.0 if enabled else 0.0)


func set_tree_lights_intensity(normalized_intensity: float) -> void:
	var clamped := clampf(normalized_intensity, 0.0, 1.5)
	_tree_light_level = clamped
	are_tree_lights_enabled = clamped > 0.01
	if _tree_lights_material != null:
		_tree_lights_material.emission_enabled = clamped > 0.001
		_tree_lights_material.emission_energy_multiplier = tree_lights_on_emission * clamped
	if _tree_star_material != null:
		_tree_star_material.emission_enabled = clamped > 0.001
		_tree_star_material.emission_energy_multiplier = _base_tree_star_emission * clampf(clamped, 0.0, 1.0)
	if christmas_ambient_light != null:
		christmas_ambient_light.light_energy = lerpf(0.0, _base_christmas_light_energy, clampf(clamped, 0.0, 1.0))
	for i in range(_tree_glow_halos.size()):
		var halo := _tree_glow_halos[i]
		if halo != null:
			halo.visible = clamped > 0.02
			if halo.mesh != null:
				var hm := halo.mesh.surface_get_material(0) as StandardMaterial3D
				if hm != null:
					hm.albedo_color.a = _tree_glow_base_alphas[i] * clampf(clamped, 0.0, 1.0)


## Temporary non-destructive Christmas Blessings lighting boost for the Christmas tree.
## Preserves all original baseline lighting values and never interferes with the opening cinematic.
func set_tree_gift_magic_state(charge_level: float, flash_level: float, wave_progress: float = -1.0) -> void:
	_tree_gift_charge_boost = clampf(charge_level, 0.0, 1.0)
	_tree_gift_flash_boost = clampf(flash_level, 0.0, 1.0)
	_tree_gift_wave_progress = wave_progress
	if _tree_light_level > 0.01:
		var gift_light_mult := 1.0 + _tree_gift_charge_boost * 0.58 + _tree_gift_flash_boost * 0.95
		if _tree_lights_material != null:
			_tree_lights_material.emission_energy_multiplier = tree_lights_on_emission * _tree_light_level * gift_light_mult
		if _tree_star_material != null:
			var star_mult := 1.0 + _tree_gift_charge_boost * 1.25 + _tree_gift_flash_boost * 2.25
			_tree_star_material.emission_energy_multiplier = _base_tree_star_emission * clampf(_tree_light_level, 0.0, 1.0) * star_mult
		if christmas_ambient_light != null:
			var base_tree_e := lerpf(0.0, _base_christmas_light_energy, clampf(_tree_light_level, 0.0, 1.0))
			christmas_ambient_light.light_energy = base_tree_e * (1.0 + _tree_gift_charge_boost * 0.34 + _tree_gift_flash_boost * 0.52)


func reset_tree_gift_magic_state() -> void:
	_tree_gift_charge_boost = 0.0
	_tree_gift_flash_boost = 0.0
	_tree_gift_wave_progress = -1.0
	set_tree_lights_intensity(_tree_light_level)


func get_christmas_tree_base_position() -> Vector3:
	var col := get_node_or_null("CollisionGeometry/FurnitureCollisions/ChristmasTreeCollision") as Node3D
	if col != null:
		return Vector3(col.global_position.x, 0.0, col.global_position.z)
	return Vector3(-14.0, 0.0, 10.6)


func get_christmas_tree_star_position() -> Vector3:
	if tree_star != null and is_instance_valid(tree_star) and tree_star.is_inside_tree():
		return tree_star.global_position
	var base := get_christmas_tree_base_position()
	return Vector3(base.x, 5.98, base.z)


func get_christmas_tree_gift_spawn_position() -> Vector3:
	var base := get_christmas_tree_base_position()
	# Emerge cleanly from beneath the lower tree branches facing into the parlor
	return Vector3(base.x + 1.65, 0.65, base.z - 1.45)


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
		castle_light.light_energy = lerpf(0.0, _base_castle_light_energy, clampf(clamped, 0.0, 1.0))


## Controls fireplace light energy, light range, and fire mesh emission independently.
## normalized_heat: 0.0 = base fireplace warmth, 1.0 = maximum sabotage heat.
func set_fireplace_heat_level(normalized_heat: float) -> void:
	fireplace_heat_level = clampf(normalized_heat, 0.0, 1.0)
	_fireplace_target_energy = lerpf(fireplace_base_energy, fireplace_max_energy, fireplace_heat_level)
	_fireplace_target_emission = lerpf(fireplace_base_emission, fireplace_max_emission, fireplace_heat_level)
	if fireplace_light != null:
		fireplace_light.light_energy = _fireplace_target_energy
		fireplace_light.omni_range = lerpf(fireplace_base_range, fireplace_max_range, fireplace_heat_level)
	if _fireplace_fire_material != null:
		_fireplace_fire_material.emission_enabled = true
		_fireplace_fire_material.emission_energy_multiplier = _fireplace_target_emission
	if _heat_zone_shader_mat != null:
		_heat_zone_shader_mat.set_shader_parameter("heat_level", fireplace_heat_level)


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
	set_globe_magic_light(0.38, 5.5)
	set_festive_atmosphere_blend(0.0)
	if _heat_zone_ring != null:
		_heat_zone_ring.visible = false
	if _heat_zone_overlay != null:
		_heat_zone_overlay.visible = false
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
	_fireplace_target_energy = 0.95
	_fireplace_target_emission = 1.25
	if fireplace_light != null:
		fireplace_light.light_energy = _fireplace_target_energy
		fireplace_light.omni_range = 7.5
	if _fireplace_fire_material != null:
		_fireplace_fire_material.emission_enabled = true
		_fireplace_fire_material.emission_energy_multiplier = _fireplace_target_emission
	if _heat_zone_shader_mat != null:
		_heat_zone_shader_mat.set_shader_parameter("heat_level", 0.0)


## Smoothly blends ambient, wall candlelight, chandelier, and garland lighting between
## State A (quiet sleeping Victorian Christmas Eve before magic) and State B (warm festive gameplay).
func set_festive_atmosphere_blend(blend: float) -> void:
	var t := clampf(blend, 0.0, 1.0)
	_festive_blend = t
	if world_environment != null and world_environment.environment != null:
		var quiet_ambient := Color(0.75, 0.77, 0.82, 1.0)
		world_environment.environment.ambient_light_color = quiet_ambient.lerp(_base_ambient_color, t)
		world_environment.environment.ambient_light_energy = lerpf(_base_ambient_energy * 0.76, _base_ambient_energy, t)
	if window_moon_fill != null:
		window_moon_fill.light_energy = lerpf(_base_window_moon_energy * 0.72, _base_window_moon_energy, t)
	if wall_sconce_fill != null:
		wall_sconce_fill.light_energy = lerpf(_base_wall_sconce_energy * 0.48, _base_wall_sconce_energy, t)
	if wall_sconce_fill_east != null:
		wall_sconce_fill_east.light_energy = lerpf(_base_wall_sconce_east_energy * 0.45, _base_wall_sconce_east_energy, t)
	if wall_sconce_fill_south != null:
		wall_sconce_fill_south.light_energy = lerpf(_base_wall_sconce_south_energy * 0.45, _base_wall_sconce_south_energy, t)
	if interior_warm_fill != null:
		interior_warm_fill.light_energy = lerpf(_base_interior_fill_energy * 0.42, _base_interior_fill_energy, t)
	if _garland_lights_material != null:
		_garland_lights_material.emission_energy_multiplier = garland_lights_on_emission * lerpf(0.14, 1.0, t)
	if _chandelier_bulb_material != null:
		_chandelier_bulb_material.emission_energy_multiplier = chandelier_bulbs_on_emission * lerpf(0.14, 1.0, t)
	if _chandelier_halo_material != null:
		_chandelier_halo_material.albedo_color.a = lerpf(0.02, 0.24, t)


## Restores exact final gameplay lighting (called on intro completion or skip so both are identical).
func restore_gameplay_lighting() -> void:
	set_festive_atmosphere_blend(1.0)
	set_globe_magic_light(_base_globe_light_energy, _base_globe_light_range)


func get_base_globe_light_energy() -> float:
	return _base_globe_light_energy


func get_base_globe_light_range() -> float:
	return _base_globe_light_range


func set_globe_magic_light(energy: float, range_val: float = -1.0) -> void:
	if snow_globe_light != null:
		snow_globe_light.light_energy = maxf(0.0, energy)
		snow_globe_light.omni_range = range_val if range_val > 0.0 else _base_globe_light_range


func set_heat_ring_visible(vis: bool) -> void:
	if _heat_zone_ring != null:
		_heat_zone_ring.visible = false
	if _heat_zone_overlay != null:
		_heat_zone_overlay.visible = vis


func set_heat_zone_visual_radius(radius: float) -> void:
	if _heat_zone_overlay != null:
		var diam := maxf(1.5, radius * 2.0)
		_heat_zone_overlay.scale = Vector3(diam, 1.0, diam)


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


## Enhances imported GLB material response for GL Compatibility:
## - Natural satin herringbone parquet (no harsh fireplace hotspot glare)
## - Readable warm walnut/mahogany wainscoting & furniture
## - Desaturated Victorian navy wallpaper & matte plush velvet fabrics
## - Antique brass/gold tuned for Compatibility (avoids dark metallic reflections)
## - Believable Fresnel stylized glass for Snow Globe, shards, and window glass
## - Warm golden festive emissives (candles, fairy lights, castle, tree)
func _polish_room_materials() -> void:
	if room_model == null:
		return

	# Crisp crystal Fresnel glass materials (GL Compatibility / WebGL 2 safe; no thick blue plastic)
	var globe_dome_glass := ShaderMaterial.new()
	globe_dome_glass.shader = STYLIZED_GLASS_SHADER
	globe_dome_glass.set_shader_parameter("tint_color", Color(0.88, 0.94, 0.98, 1.0))
	globe_dome_glass.set_shader_parameter("rim_color", Color(0.620, 0.851, 0.937, 1.0))
	globe_dome_glass.set_shader_parameter("base_alpha", 0.032)
	globe_dome_glass.set_shader_parameter("fresnel_alpha", 0.28)
	globe_dome_glass.set_shader_parameter("fresnel_power", 3.6)
	globe_dome_glass.set_shader_parameter("rim_emission", 0.20)
	globe_dome_glass.set_shader_parameter("glass_roughness", 0.04)
	globe_dome_glass.set_shader_parameter("glass_specular", 0.96)

	var globe_shard_glass := ShaderMaterial.new()
	globe_shard_glass.shader = STYLIZED_GLASS_SHADER
	globe_shard_glass.set_shader_parameter("tint_color", Color(0.88, 0.93, 0.97, 1.0))
	globe_shard_glass.set_shader_parameter("rim_color", Color(0.70, 0.86, 0.94, 1.0))
	globe_shard_glass.set_shader_parameter("base_alpha", 0.035)
	globe_shard_glass.set_shader_parameter("fresnel_alpha", 0.18)
	globe_shard_glass.set_shader_parameter("fresnel_power", 3.8)
	globe_shard_glass.set_shader_parameter("rim_emission", 0.05)
	globe_shard_glass.set_shader_parameter("glass_roughness", 0.05)
	globe_shard_glass.set_shader_parameter("glass_specular", 0.88)

	var window_pane_glass := ShaderMaterial.new()
	window_pane_glass.shader = STYLIZED_GLASS_SHADER
	window_pane_glass.set_shader_parameter("tint_color", Color(0.88, 0.93, 0.98, 1.0))
	window_pane_glass.set_shader_parameter("rim_color", Color(0.659, 0.788, 0.929, 1.0))
	window_pane_glass.set_shader_parameter("base_alpha", 0.05)
	window_pane_glass.set_shader_parameter("fresnel_alpha", 0.24)
	window_pane_glass.set_shader_parameter("fresnel_power", 3.2)
	window_pane_glass.set_shader_parameter("rim_emission", 0.05)
	window_pane_glass.set_shader_parameter("glass_roughness", 0.05)
	window_pane_glass.set_shader_parameter("glass_specular", 0.90)

	var polished_mats: Dictionary = {}
	var stack: Array[Node] = [room_model]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		for c in cur.get_children():
			stack.append(c)
		if not (cur is MeshInstance3D):
			continue
		var mi := cur as MeshInstance3D
		if mi.mesh == null:
			continue
		for s in range(mi.mesh.get_surface_count()):
			var mat := mi.get_active_material(s)
			if not (mat is StandardMaterial3D):
				continue
			var sm := mat as StandardMaterial3D
			var mname := sm.resource_name

			# Stylized Fresnel glass overrides (per-mesh distinction between dome vs shards)
			if mname == "Mat_Glass_Globe":
				if mi.name == "Globe_Shards":
					mi.set_surface_override_material(s, globe_shard_glass)
				else:
					mi.set_surface_override_material(s, globe_dome_glass)
				continue
			elif mname == "Mat_Window_Glass":
				mi.set_surface_override_material(s, window_pane_glass)
				continue

			if polished_mats.has(mname):
				mi.set_surface_override_material(s, polished_mats[mname])
				continue

			var modified: StandardMaterial3D = null
			if mname == "Mat_Parquet_Herringbone":
				modified = sm.duplicate() as StandardMaterial3D
				modified.roughness = 0.62
				modified.metallic_specular = 0.32
				modified.albedo_color = Color(0.95, 0.88, 0.80, 1.0)
			elif mname == "Mat_Mahogany_Deep":
				modified = sm.duplicate() as StandardMaterial3D
				modified.albedo_color = Color(0.25, 0.15, 0.098, 1.0)
				modified.roughness = 0.56
				modified.metallic_specular = 0.34
			elif mname == "Mat_Mahogany_Dark":
				modified = sm.duplicate() as StandardMaterial3D
				modified.albedo_color = Color(1.16, 1.06, 0.96, 1.0)
				modified.roughness = 0.54
				modified.metallic_specular = 0.34
			elif mname == "Mat_Mahogany_Trim":
				modified = sm.duplicate() as StandardMaterial3D
				modified.albedo_color = Color(1.14, 1.05, 0.95, 1.0)
				modified.roughness = 0.48
				modified.metallic_specular = 0.38
			elif mname == "Mat_Wallpaper_Night":
				modified = sm.duplicate() as StandardMaterial3D
				modified.albedo_color = Color(1.18, 1.22, 1.32, 1.0)
				modified.roughness = 0.88
				modified.metallic_specular = 0.18
			elif mname == "Mat_Furnace_Terracotta":
				modified = sm.duplicate() as StandardMaterial3D
				modified.albedo_color = Color(0.50, 0.22, 0.16, 1.0)
				modified.roughness = 0.72
				modified.metallic_specular = 0.28
			elif mname == "Mat_Furnace_Trim":
				modified = sm.duplicate() as StandardMaterial3D
				modified.albedo_color = Color(0.38, 0.17, 0.13, 1.0)
				modified.roughness = 0.74
				modified.metallic_specular = 0.26
			elif mname == "Mat_Burgundy_Velvet" or mname == "Mat_Curtain_Burgundy" or mname == "Mat_Burgundy_Rug":
				modified = sm.duplicate() as StandardMaterial3D
				modified.roughness = 0.90
				modified.metallic_specular = 0.18
				modified.albedo_color = Color(1.08, 0.94, 0.94, 1.0)
				modified.rim_enabled = true
				modified.rim = 0.16
				modified.rim_tint = 0.40
			elif mname == "Mat_Pine_Foliage":
				modified = sm.duplicate() as StandardMaterial3D
				modified.albedo_color = Color(0.145, 0.34, 0.185, 1.0)
				modified.roughness = 0.76
				modified.metallic_specular = 0.24
				modified.rim_enabled = true
				modified.rim = 0.15
				modified.rim_tint = 0.32
			elif mname == "Mat_Pine_Dark":
				modified = sm.duplicate() as StandardMaterial3D
				modified.albedo_color = Color(0.095, 0.24, 0.13, 1.0)
				modified.roughness = 0.80
				modified.metallic_specular = 0.20
			elif mname == "Mat_Pine_Light":
				modified = sm.duplicate() as StandardMaterial3D
				modified.albedo_color = Color(0.20, 0.44, 0.25, 1.0)
				modified.roughness = 0.72
				modified.metallic_specular = 0.26
				modified.rim_enabled = true
				modified.rim = 0.18
				modified.rim_tint = 0.38
			elif mname == "Mat_Ornament_Red":
				modified = sm.duplicate() as StandardMaterial3D
				modified.albedo_color = Color(0.84, 0.19, 0.22, 1.0)
				modified.roughness = 0.22
				modified.metallic = 0.32
				modified.metallic_specular = 0.72
			elif mname == "Mat_Gold_Brass" or mname == "Mat_Antique_Brass":
				modified = sm.duplicate() as StandardMaterial3D
				modified.metallic = 0.48
				modified.roughness = 0.34
				modified.metallic_specular = 0.68
				modified.albedo_color = sm.albedo_color.lightened(0.18)
			elif mname == "Mat_Gold_Inlay":
				modified = sm.duplicate() as StandardMaterial3D
				modified.emission_energy_multiplier = 0.16
				modified.metallic = 0.45
				modified.roughness = 0.42
				modified.albedo_color = Color(0.74, 0.59, 0.34, 1.0)
			elif mname == "Mat_Magic_Blue":
				modified = sm.duplicate() as StandardMaterial3D
				modified.albedo_color = Color(0.620, 0.851, 0.937, 1.0)
				modified.emission = Color(0.620, 0.851, 0.937, 1.0)
				modified.emission_energy_multiplier = 0.95
			elif mname == "Mat_Snow_Preview":
				modified = sm.duplicate() as StandardMaterial3D
				modified.emission_enabled = false
				modified.roughness = 0.92
				modified.metallic_specular = 0.15
				modified.albedo_color = Color(0.90, 0.925, 0.95, 1.0)
			elif mname == "Mat_Cream_Wood":
				modified = sm.duplicate() as StandardMaterial3D
				modified.roughness = 0.62
				modified.metallic_specular = 0.28
				modified.albedo_color = Color(0.92, 0.87, 0.79, 1.0)
			elif mname == "Mat_Red_Paint":
				modified = sm.duplicate() as StandardMaterial3D
				modified.roughness = 0.44
				modified.metallic_specular = 0.38
				modified.albedo_color = Color(1.06, 0.98, 0.96, 1.0)
			elif mname == "Mat_Castle_TrimWood" or mname == "Mat_Toy_WoodLight":
				modified = sm.duplicate() as StandardMaterial3D
				modified.roughness = 0.56
				modified.metallic_specular = 0.32
			elif mname == "Mat_Castle_WindowWarm":
				modified = sm.duplicate() as StandardMaterial3D
				modified.albedo_color = Color(1.0, 0.902, 0.722, 1.0)
				modified.emission = Color(1.0, 0.82, 0.48, 1.0)
				modified.emission_energy_multiplier = 2.15
			elif mname == "Mat_Cabinet_Glow":
				modified = sm.duplicate() as StandardMaterial3D
				modified.emission = Color(1.0, 0.84, 0.54, 1.0)
				modified.emission_energy_multiplier = 1.65
			elif mname == "Mat_ClockFace_Cream":
				modified = sm.duplicate() as StandardMaterial3D
				modified.emission = Color(0.46, 0.40, 0.28, 1.0)
				modified.emission_energy_multiplier = 0.52
			elif mname == "Mat_Window_Exterior":
				modified = sm.duplicate() as StandardMaterial3D
				modified.emission = Color(0.76, 0.86, 0.96, 1.0)
				modified.emission_energy_multiplier = 0.95
			elif mname == "Mat_Emissive_FairyLight":
				modified = sm.duplicate() as StandardMaterial3D
				modified.albedo_color = Color(1.0, 0.886, 0.667, 1.0)
				modified.emission = Color(1.0, 0.80, 0.42, 1.0)
				modified.emission_energy_multiplier = garland_lights_on_emission
				_garland_lights_material = modified
			elif mname == "Mat_Emissive_Candle":
				modified = sm.duplicate() as StandardMaterial3D
				modified.albedo_color = Color(1.0, 0.839, 0.627, 1.0)
				modified.emission = Color(1.0, 0.78, 0.40, 1.0)
				modified.emission_energy_multiplier = 2.75
			if modified != null:
				polished_mats[mname] = modified
				mi.set_surface_override_material(s, modified)


## Builds lightweight Compatibility-safe diorama presentation & grounding elements:
## - Midnight gradient backdrop behind GameplayCamera
## - Handcrafted dark-walnut diorama plinth under the 33x27 floor
## - Grounded soft AO/contact shadows beneath Castle, Tree, Globe, and furniture
## - Subtle readable fireplace heat danger ring shader
## - Soft broken-window moonlight accent & controlled snow globe frost motes
## - Lightweight warm additive glow halos for wall candles, fireplace heart, and tree lights
func _build_diorama_polish() -> void:
	var polish_root := get_node_or_null("VisualPolish") as Node3D
	if polish_root == null:
		polish_root = Node3D.new()
		polish_root.name = "VisualPolish"
		add_child(polish_root)

	if tree_star is MeshInstance3D:
		var star_mi := tree_star as MeshInstance3D
		if star_mi.mesh != null and star_mi.mesh.get_surface_count() > 0:
			var star_mat := _duplicate_surface_material(star_mi, 0)
			if star_mat != null:
				star_mat.albedo_color = Color(1.0, 0.84, 0.44, 1.0)
				star_mat.emission_enabled = true
				star_mat.emission = Color(1.0, 0.76, 0.30, 1.0)
				star_mat.emission_energy_multiplier = _base_tree_star_emission
				_tree_star_material = star_mat

	# 1. Far-plane radial midnight winter-night backdrop attached to GameplayCamera
	if _diorama_backdrop == null and gameplay_camera != null:
		var bg_quad := QuadMesh.new()
		bg_quad.size = Vector2(240.0, 160.0)
		var bg_mat := ShaderMaterial.new()
		bg_mat.shader = DIORAMA_BACKDROP_SHADER
		bg_quad.material = bg_mat

		_diorama_backdrop = MeshInstance3D.new()
		_diorama_backdrop.name = "DioramaBackdrop"
		_diorama_backdrop.mesh = bg_quad
		_diorama_backdrop.position = Vector3(0.0, 0.0, -145.0)
		_diorama_backdrop.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		gameplay_camera.add_child(_diorama_backdrop)

	# 2. Handcrafted dark-walnut Victorian diorama plinth with antique brass trim
	var plinth_box := BoxMesh.new()
	plinth_box.size = Vector3(33.55, 0.56, 27.55)
	var plinth_mat := StandardMaterial3D.new()
	plinth_mat.albedo_color = Color(0.12, 0.08, 0.06, 1.0)
	plinth_mat.roughness = 0.62
	plinth_mat.metallic = 0.04
	plinth_box.material = plinth_mat
	var plinth := MeshInstance3D.new()
	plinth.name = "DioramaPlinth"
	plinth.mesh = plinth_box
	plinth.position = Vector3(0.0, -0.29, 0.0)
	plinth.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	polish_root.add_child(plinth)

	var trim_box := BoxMesh.new()
	trim_box.size = Vector3(33.72, 0.08, 27.72)
	var trim_mat := StandardMaterial3D.new()
	trim_mat.albedo_color = Color(0.66, 0.53, 0.28, 1.0)
	trim_mat.roughness = 0.38
	trim_mat.metallic = 0.48
	trim_box.material = trim_mat
	var plinth_trim := MeshInstance3D.new()
	plinth_trim.name = "DioramaBrassTrim"
	plinth_trim.mesh = trim_box
	plinth_trim.position = Vector3(0.0, -0.54, 0.0)
	plinth_trim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	polish_root.add_child(plinth_trim)

	# 3. Grounded soft contact shadows beneath Toy Castle, Tree, Snow Globe & all key furniture/props
	var shadows_root := Node3D.new()
	shadows_root.name = "StaticContactShadows"
	polish_root.add_child(shadows_root)

	var shadow_tint := Color(0.045, 0.045, 0.065, 1.0)
	var castle_shadow := VisualPolish.create_contact_shadow(2.75, 0.54, shadow_tint, "CastleContactShadow")
	castle_shadow.position = Vector3(0.0, 0.025, 0.0)
	shadows_root.add_child(castle_shadow)

	var shadow_specs: Array[Dictionary] = [
		{"name": "TreeShadow", "pos": Vector3(-14.0, 0.014, 10.6), "sx": 2.95, "sz": 2.95, "op": 0.52},
		{"name": "GlobeShadow", "pos": Vector3(-8.2, 0.014, 9.6), "sx": 2.15, "sz": 2.15, "op": 0.50},
		{"name": "FireplaceShadow", "pos": Vector3(14.95, 0.014, 4.6), "sx": 2.35, "sz": 2.65, "op": 0.46},
		{"name": "FirewoodShadow", "pos": Vector3(15.35, 0.014, 6.78), "sx": 0.85, "sz": 0.95, "op": 0.46},
		{"name": "SofaShadow", "pos": Vector3(-9.2, 0.014, -12.3), "sx": 3.2, "sz": 1.45, "op": 0.50},
		{"name": "ClockShadow", "pos": Vector3(-4.2, 0.014, -12.6), "sx": 1.38, "sz": 1.15, "op": 0.50},
		{"name": "CabinetShadow", "pos": Vector3(2.8, 0.014, -12.55), "sx": 2.15, "sz": 1.25, "op": 0.50},
		{"name": "ArmchairShadow", "pos": Vector3(8.2, 0.014, -12.15), "sx": 1.65, "sz": 1.45, "op": 0.48},
		{"name": "SideTableShadow", "pos": Vector3(11.0, 0.014, -12.45), "sx": 1.1, "sz": 1.1, "op": 0.46},
		{"name": "ToyChestShadow", "pos": Vector3(0.0, 0.014, 13.0), "sx": 2.5, "sz": 1.25, "op": 0.48},
		{"name": "RockingHorseShadow", "pos": Vector3(-14.85, 0.014, 0.85), "sx": 1.15, "sz": 0.72, "op": 0.44},
		{"name": "WoodenTrainShadow", "pos": Vector3(-14.9, 0.014, -6.8), "sx": 0.75, "sz": 1.75, "op": 0.44},
		{"name": "PresentsSEShadow", "pos": Vector3(14.1, 0.014, 10.6), "sx": 2.0, "sz": 1.7, "op": 0.44},
	]
	for spec in shadow_specs:
		var cs := VisualPolish.create_contact_shadow(1.0, float(spec["op"]), shadow_tint, String(spec["name"]))
		cs.position = spec["pos"]
		cs.scale = Vector3(float(spec["sx"]), 1.0, float(spec["sz"]))
		shadows_root.add_child(cs)

	# 4. Warm readable animated fireplace heat danger ring
	if _heat_zone_overlay == null:
		var heat_quad := PlaneMesh.new()
		heat_quad.size = Vector2(1.0, 1.0)
		_heat_zone_shader_mat = ShaderMaterial.new()
		_heat_zone_shader_mat.shader = HEAT_ZONE_RING_SHADER
		_heat_zone_shader_mat.set_shader_parameter("heat_level", fireplace_heat_level)
		heat_quad.material = _heat_zone_shader_mat

		_heat_zone_overlay = MeshInstance3D.new()
		_heat_zone_overlay.name = "HeatZoneOverlay"
		_heat_zone_overlay.mesh = heat_quad
		_heat_zone_overlay.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var ho := get_marker_position("HeatZone_Origin")
		if ho == Vector3.ZERO:
			ho = Vector3(12.2, 0.0, 4.6)
		_heat_zone_overlay.position = Vector3(ho.x, 0.022, ho.z)
		_heat_zone_overlay.scale = Vector3(7.6, 1.0, 7.6)
		polish_root.add_child(_heat_zone_overlay)
		if _heat_zone_ring != null:
			_heat_zone_ring.visible = false

	# 5. Subtle desaturated moonlight floor shimmer & delicate slanted window shaft entering East window
	if _window_moon_beam == null:
		var beam_plane := PlaneMesh.new()
		beam_plane.size = Vector2(7.6, 5.2)
		var beam_mat := StandardMaterial3D.new()
		beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		beam_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		beam_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		beam_mat.albedo_texture = VisualPolish.get_contact_shadow_texture()
		beam_mat.albedo_color = Color(0.659, 0.788, 0.929, 0.11)
		beam_plane.material = beam_mat

		_window_moon_beam = MeshInstance3D.new()
		_window_moon_beam.name = "WindowMoonPool"
		_window_moon_beam.mesh = beam_plane
		var wz := get_marker_position("Snow_Accumulation_Zone")
		if wz == Vector3.ZERO:
			wz = Vector3(13.2, 0.0, -5.2)
		_window_moon_beam.position = Vector3(wz.x - 0.6, 0.022, wz.z + 0.4)
		_window_moon_beam.rotation.y = deg_to_rad(14.0)
		_window_moon_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		polish_root.add_child(_window_moon_beam)

	if _window_moon_shaft == null:
		var shaft_quad := QuadMesh.new()
		shaft_quad.size = Vector2(4.2, 7.6)
		var shaft_mat := StandardMaterial3D.new()
		shaft_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		shaft_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		shaft_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		shaft_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		shaft_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		shaft_mat.albedo_texture = VisualPolish.get_soft_glow_texture()
		shaft_mat.albedo_color = Color(0.659, 0.788, 0.929, 0.055)
		shaft_quad.material = shaft_mat

		_window_moon_shaft = MeshInstance3D.new()
		_window_moon_shaft.name = "WindowMoonShaft"
		_window_moon_shaft.mesh = shaft_quad
		_window_moon_shaft.position = Vector3(13.6, 2.55, -5.0)
		_window_moon_shaft.rotation = Vector3(deg_to_rad(-10.0), deg_to_rad(-82.0), deg_to_rad(38.0))
		_window_moon_shaft.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		polish_root.add_child(_window_moon_shaft)

	# 6. Controlled magical frost motes rising subtly from the broken snow globe
	if _globe_magic_particles == null:
		var mote_mesh := SphereMesh.new()
		mote_mesh.radius = 0.026
		mote_mesh.height = 0.052
		mote_mesh.radial_segments = 6
		mote_mesh.rings = 3
		var mote_mat := StandardMaterial3D.new()
		mote_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mote_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mote_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		mote_mat.albedo_color = Color(0.620, 0.851, 0.937, 0.44)
		mote_mesh.material = mote_mat

		_globe_magic_particles = CPUParticles3D.new()
		_globe_magic_particles.name = "GlobeAmbientMagic"
		_globe_magic_particles.amount = 14
		_globe_magic_particles.lifetime = 2.4
		_globe_magic_particles.preprocess = 0.8
		_globe_magic_particles.mesh = mote_mesh
		_globe_magic_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		_globe_magic_particles.emission_sphere_radius = 0.92
		_globe_magic_particles.direction = Vector3(0.0, 1.0, 0.0)
		_globe_magic_particles.spread = 36.0
		_globe_magic_particles.gravity = Vector3(0.0, 0.08, 0.0)
		_globe_magic_particles.initial_velocity_min = 0.20
		_globe_magic_particles.initial_velocity_max = 0.48
		_globe_magic_particles.scale_amount_min = 0.55
		_globe_magic_particles.scale_amount_max = 1.05
		var go := get_marker_position("SnowGlobe_Magic_Origin")
		if go == Vector3.ZERO:
			go = Vector3(-8.2, 1.45, 9.6)
		_globe_magic_particles.position = go + Vector3(0.0, 0.15, 0.0)
		polish_root.add_child(_globe_magic_particles)

	# 7. Lightweight warm glow halos for wall candles, garlands, fireplace hearth, and Christmas tree
	_build_decorative_glow_halos(polish_root)

	# 8. Small festive Victorian accents (fireplace Christmas stockings & garland red bows, zero collision)
	_build_festive_accents(polish_root)

	# 9. Victorian coffered ceiling & brass chandelier (visible in First-Person & Intro only;
	#    cast_shadow = OFF so Moonlight still illuminates the floor cleanly; layers = 2)
	if _parlor_ceiling == null:
		_parlor_ceiling = _build_victorian_ceiling()
		_parlor_ceiling.visible = false
		polish_root.add_child(_parlor_ceiling)


func _build_decorative_glow_halos(polish_root: Node3D) -> void:
	_candle_halos.clear()
	_garland_halos.clear()
	_garland_halo_base_alphas.clear()
	_tree_glow_halos.clear()
	_tree_glow_base_alphas.clear()

	# Warm localized hearth glow right inside the firebox flames (balanced to avoid white blowout)
	if _fireplace_halo == null:
		_fireplace_halo = VisualPolish.create_soft_glow_sprite(2.35, Color(1.0, 0.72, 0.44, 1.0), 0.20, "FireplaceCoreHalo")
		_fireplace_halo.position = Vector3(14.48, 0.92, 4.6)
		polish_root.add_child(_fireplace_halo)

	# Rich warm golden halos around the Christmas tree star & bulb tiers (scaled by _tree_light_level)
	var tree_halo_specs: Array[Dictionary] = [
		{"pos": Vector3(-14.0, 5.98, 10.6), "size": 1.60, "alpha": 0.28},
		{"pos": Vector3(-13.1, 4.65, 9.85), "size": 1.75, "alpha": 0.26},
		{"pos": Vector3(-12.7, 3.65, 9.45), "size": 1.95, "alpha": 0.28},
		{"pos": Vector3(-13.4, 2.75, 8.75), "size": 2.05, "alpha": 0.28},
		{"pos": Vector3(-12.15, 2.10, 9.80), "size": 2.15, "alpha": 0.28},
		{"pos": Vector3(-12.95, 1.35, 8.65), "size": 2.20, "alpha": 0.26},
		{"pos": Vector3(-14.6, 2.45, 9.05), "size": 1.90, "alpha": 0.24},
	]
	for idx in range(tree_halo_specs.size()):
		var sp := tree_halo_specs[idx]
		var halo := VisualPolish.create_soft_glow_sprite(
			float(sp["size"]),
			Color(1.0, 0.84, 0.50, 1.0),
			float(sp["alpha"]),
			"TreeWarmHalo_%d" % idx
		)
		halo.position = sp["pos"]
		polish_root.add_child(halo)
		_tree_glow_halos.append(halo)
		_tree_glow_base_alphas.append(float(sp["alpha"]))

	# Auto-discover candle flames & garland fairy lights so halos match the GLB geometry exactly
	# and occlusion-wall halos hide automatically in Isometric mode.
	# Batched with MultiMeshInstance3D so all candles & garlands render in just 4 draw calls total!
	if room_model == null:
		return
	var candle_meshes: Array[MeshInstance3D] = []
	var garland_meshes: Array[MeshInstance3D] = []
	var stack: Array[Node] = [room_model]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		for c in cur.get_children():
			stack.append(c)
		if cur is MeshInstance3D:
			var mi := cur as MeshInstance3D
			if mi.mesh == null:
				continue
			for s in range(mi.mesh.get_surface_count()):
				var mat := mi.get_active_material(s)
				if mat == null:
					continue
				if mat.resource_name == "Mat_Emissive_Candle":
					candle_meshes.append(mi)
					break
				elif mat.resource_name == "Mat_Emissive_FairyLight" and mi.name.begins_with("Christmas_Garlands"):
					garland_meshes.append(mi)
					break

	_candle_halo_material = _create_shared_halo_material(Color(1.0, 0.80, 0.48, 0.36))
	var candle_quad := QuadMesh.new()
	candle_quad.size = Vector2(2.15, 2.15)
	candle_quad.material = _candle_halo_material

	var candle_pos_vis: Array[Vector3] = []
	var candle_pos_occ: Array[Vector3] = []
	for mi in candle_meshes:
		var is_occlusion := (walls_camera_occlusion != null and walls_camera_occlusion.is_ancestor_of(mi))
		for s in range(mi.mesh.get_surface_count()):
			var mat := mi.get_active_material(s)
			if mat == null or mat.resource_name != "Mat_Emissive_Candle":
				continue
			for center in _extract_surface_clusters(mi, s, 0.45):
				var p := center + Vector3(0.0, 0.04, 0.0)
				if is_occlusion:
					candle_pos_occ.append(p)
				else:
					candle_pos_vis.append(p)
	_spawn_batched_halos(polish_root, candle_quad, candle_pos_vis, "CandleHalosVisible")
	if walls_camera_occlusion != null:
		_spawn_batched_halos(walls_camera_occlusion, candle_quad, candle_pos_occ, "CandleHalosOcclusion")

	_garland_halo_material = _create_shared_halo_material(Color(1.0, 0.84, 0.50, 0.34))
	var garland_quad := QuadMesh.new()
	garland_quad.size = Vector2(1.55, 1.55)
	garland_quad.material = _garland_halo_material

	var garland_pos_vis: Array[Vector3] = []
	var garland_pos_occ: Array[Vector3] = []
	for mi in garland_meshes:
		var is_occlusion := (walls_camera_occlusion != null and walls_camera_occlusion.is_ancestor_of(mi))
		for s in range(mi.mesh.get_surface_count()):
			var mat := mi.get_active_material(s)
			if mat == null or mat.resource_name != "Mat_Emissive_FairyLight":
				continue
			for center in _extract_surface_clusters(mi, s, 1.15):
				if is_occlusion:
					garland_pos_occ.append(center)
				else:
					garland_pos_vis.append(center)
	_spawn_batched_halos(polish_root, garland_quad, garland_pos_vis, "GarlandHalosVisible")
	if walls_camera_occlusion != null:
		_spawn_batched_halos(walls_camera_occlusion, garland_quad, garland_pos_occ, "GarlandHalosOcclusion")


func _create_shared_halo_material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.billboard_keep_scale = true
	mat.albedo_texture = VisualPolish.get_soft_glow_texture()
	mat.albedo_color = color
	mat.render_priority = 3
	return mat


func _spawn_batched_halos(parent_node: Node3D, quad: QuadMesh, world_positions: Array[Vector3], node_name: String) -> void:
	if parent_node == null or world_positions.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = quad
	mm.instance_count = world_positions.size()
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent_node.add_child(mmi)
	var inv_parent := parent_node.global_transform.affine_inverse() if parent_node.is_inside_tree() else Transform3D.IDENTITY
	for i in range(world_positions.size()):
		var local_p: Vector3 = inv_parent * world_positions[i]
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, local_p))


func _extract_surface_clusters(mi: MeshInstance3D, surface_idx: int, merge_radius: float) -> Array[Vector3]:
	var result: Array[Vector3] = []
	var arrays := mi.mesh.surface_get_arrays(surface_idx)
	if arrays.is_empty():
		return result
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var clusters: Array[Dictionary] = []
	for v in verts:
		var wv: Vector3 = mi.global_transform * v if mi.is_inside_tree() else (mi.transform * v)
		var placed := false
		for cl in clusters:
			if (cl["sum"] / float(cl["n"])).distance_to(wv) < merge_radius:
				cl["sum"] += wv
				cl["n"] += 1
				placed = true
				break
		if not placed:
			clusters.append({"sum": wv, "n": 1})
	for cl in clusters:
		result.append(cl["sum"] / float(cl["n"]))
	return result


## Adds lightweight, zero-collision Victorian Christmas decorative accents:
## - Three crimson-and-cream Christmas stockings hanging neatly along the fireplace mantle
## - Small festive crimson ribbon bows accenting the existing wall garlands
func _build_festive_accents(polish_root: Node3D) -> void:
	var accents_root := Node3D.new()
	accents_root.name = "FestiveAccents"
	polish_root.add_child(accents_root)

	var crimson_mat := StandardMaterial3D.new()
	crimson_mat.albedo_color = Color(0.72, 0.14, 0.18, 1.0)
	crimson_mat.roughness = 0.78
	crimson_mat.metallic_specular = 0.22
	crimson_mat.rim_enabled = true
	crimson_mat.rim = 0.20

	var cream_cuff_mat := StandardMaterial3D.new()
	cream_cuff_mat.albedo_color = Color(0.92, 0.87, 0.78, 1.0)
	cream_cuff_mat.roughness = 0.88
	cream_cuff_mat.metallic_specular = 0.14

	var gold_trim_mat := StandardMaterial3D.new()
	gold_trim_mat.albedo_color = Color(0.86, 0.69, 0.34, 1.0)
	gold_trim_mat.roughness = 0.34
	gold_trim_mat.metallic = 0.48

	# 1. Three Victorian Christmas stockings hanging cleanly on the fireplace mantle lip
	var leg_mesh := BoxMesh.new()
	leg_mesh.size = Vector3(0.08, 0.36, 0.16)
	leg_mesh.material = crimson_mat

	var toe_mesh := BoxMesh.new()
	toe_mesh.size = Vector3(0.08, 0.14, 0.24)
	toe_mesh.material = crimson_mat

	var cuff_mesh := BoxMesh.new()
	cuff_mesh.size = Vector3(0.10, 0.10, 0.19)
	cuff_mesh.material = cream_cuff_mat

	var band_mesh := BoxMesh.new()
	band_mesh.size = Vector3(0.095, 0.03, 0.185)
	band_mesh.material = gold_trim_mat

	var stocking_z_positions: Array[float] = [3.62, 4.02, 5.54]
	for i in range(stocking_z_positions.size()):
		var stock := Node3D.new()
		stock.name = "FireplaceStocking_%d" % i
		stock.position = Vector3(14.18, 2.44, stocking_z_positions[i])
		stock.rotation = Vector3(deg_to_rad((i - 1) * 4.5), 0.0, 0.0)

		var leg := MeshInstance3D.new()
		leg.mesh = leg_mesh
		leg.layers = 2
		leg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		stock.add_child(leg)

		var toe := MeshInstance3D.new()
		toe.mesh = toe_mesh
		toe.position = Vector3(0.0, -0.14, 0.06 if i < 2 else -0.06)
		toe.layers = 2
		toe.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		stock.add_child(toe)

		var cuff := MeshInstance3D.new()
		cuff.mesh = cuff_mesh
		cuff.position = Vector3(0.0, 0.18, 0.0)
		cuff.layers = 2
		cuff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		stock.add_child(cuff)

		var band := MeshInstance3D.new()
		band.mesh = band_mesh
		band.position = Vector3(0.0, 0.11, 0.0)
		band.layers = 2
		band.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		stock.add_child(band)

		accents_root.add_child(stock)

	# 2. Small festive red bows along the existing wall garlands, batched into MultiMeshInstance3D
	#    (2 draw calls total instead of 100+, preserving Isometric occlusion cleanly!)
	var bow_mesh := _build_combined_bow_mesh(crimson_mat, gold_trim_mat)
	var bow_xforms_vis: Array[Transform3D] = []
	var bow_xforms_occ: Array[Transform3D] = []

	var garland_node_names: Array[String] = ["Christmas_Garlands", "Christmas_Garlands_Occlusion"]
	for gname in garland_node_names:
		var gmi := _find_node3d(gname) as MeshInstance3D
		if gmi == null or gmi.mesh == null:
			continue
		var is_occ := (walls_camera_occlusion != null and walls_camera_occlusion.is_ancestor_of(gmi))
		var clusters := _extract_surface_clusters(gmi, 0, 3.8)
		for p in clusters:
			if p.y < 4.8:
				continue
			var rot_y := 0.0
			var inward_n := Vector3.ZERO
			if absf(p.z) > 11.5:
				rot_y = 0.0
				inward_n = Vector3(0.0, 0.0, -signf(p.z) * 0.10)
			else:
				rot_y = PI * 0.5
				inward_n = Vector3(-signf(p.x) * 0.10, 0.0, 0.0)
			var xf := Transform3D(Basis.from_euler(Vector3(0.0, rot_y, 0.0)), p + inward_n + Vector3(0.0, -0.02, 0.0))
			if is_occ:
				bow_xforms_occ.append(xf)
			else:
				bow_xforms_vis.append(xf)

	_spawn_batched_bows(accents_root, bow_mesh, bow_xforms_vis, "GarlandBowsVisible")
	if walls_camera_occlusion != null:
		_spawn_batched_bows(walls_camera_occlusion, bow_mesh, bow_xforms_occ, "GarlandBowsOcclusion")


func _build_combined_bow_mesh(crimson_mat: Material, gold_mat: Material) -> ArrayMesh:
	var am := ArrayMesh.new()
	var st_red := SurfaceTool.new()
	st_red.begin(Mesh.PRIMITIVE_TRIANGLES)
	var wing_box := BoxMesh.new()
	wing_box.size = Vector3(0.30, 0.14, 0.08)
	st_red.append_from(wing_box, 0, Transform3D.IDENTITY)
	var tail_box := BoxMesh.new()
	tail_box.size = Vector3(0.065, 0.22, 0.055)
	for side in [-1.0, 1.0]:
		var t_xf := Transform3D(Basis.from_euler(Vector3(0.0, 0.0, side * deg_to_rad(14.0))), Vector3(side * 0.06, -0.13, 0.0))
		st_red.append_from(tail_box, 0, t_xf)
	st_red.set_material(crimson_mat)
	st_red.commit(am)

	var st_gold := SurfaceTool.new()
	st_gold.begin(Mesh.PRIMITIVE_TRIANGLES)
	var knot := BoxMesh.new()
	knot.size = Vector3(0.10, 0.10, 0.10)
	st_gold.append_from(knot, 0, Transform3D.IDENTITY)
	st_gold.set_material(gold_mat)
	st_gold.commit(am)
	return am


func _spawn_batched_bows(parent_node: Node3D, bow_mesh: Mesh, world_xforms: Array[Transform3D], node_name: String) -> void:
	if parent_node == null or world_xforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = bow_mesh
	mm.instance_count = world_xforms.size()
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.layers = 2
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent_node.add_child(mmi)
	var inv_parent := parent_node.global_transform.affine_inverse() if parent_node.is_inside_tree() else Transform3D.IDENTITY
	for i in range(world_xforms.size()):
		mm.set_instance_transform(i, inv_parent * world_xforms[i])


func _build_victorian_ceiling() -> Node3D:
	var root_ceil := Node3D.new()
	root_ceil.name = "ParlorCeiling"
	_chandelier_halos.clear()

	# Atmospheric dark Victorian coffered ceiling (clearly darker than floor, walnut beams recognizable)
	var plaster_mat := StandardMaterial3D.new()
	plaster_mat.albedo_color = Color(0.195, 0.19, 0.225, 1.0)
	plaster_mat.roughness = 0.92
	plaster_mat.metallic = 0.0
	plaster_mat.metallic_specular = 0.14

	var beam_mat := StandardMaterial3D.new()
	beam_mat.albedo_color = Color(0.28, 0.17, 0.105, 1.0)
	beam_mat.roughness = 0.62
	beam_mat.metallic = 0.02
	beam_mat.metallic_specular = 0.24

	var brass_mat := StandardMaterial3D.new()
	brass_mat.albedo_color = Color(0.84, 0.67, 0.36, 1.0)
	brass_mat.roughness = 0.34
	brass_mat.metallic = 0.48

	var bulb_mat := StandardMaterial3D.new()
	bulb_mat.albedo_color = Color(1.0, 0.89, 0.68, 1.0)
	bulb_mat.emission_enabled = true
	bulb_mat.emission = Color(1.0, 0.81, 0.46, 1.0)
	bulb_mat.emission_energy_multiplier = chandelier_bulbs_on_emission
	_chandelier_bulb_material = bulb_mat

	# Main Victorian ceiling plane at y = 6.82 (single-sided downward-facing so cameras above never clip)
	var slab_mesh := PlaneMesh.new()
	slab_mesh.size = Vector2(34.4, 28.4)
	slab_mesh.material = plaster_mat
	var slab := MeshInstance3D.new()
	slab.name = "CeilingSlab"
	slab.mesh = slab_mesh
	slab.position = Vector3(0.0, 6.82, 0.0)
	slab.rotation = Vector3(PI, 0.0, 0.0)
	slab.layers = 2
	slab.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root_ceil.add_child(slab)

	# Transverse walnut ceiling beams (along Z) tucked cleanly beneath slab (no light bleed)
	var z_beam_mesh := BoxMesh.new()
	z_beam_mesh.size = Vector3(0.42, 0.30, 27.2)
	z_beam_mesh.material = beam_mat
	for bx in [-11.0, -5.5, 0.0, 5.5, 11.0]:
		var b := MeshInstance3D.new()
		b.mesh = z_beam_mesh
		b.position = Vector3(bx, 6.64, 0.0)
		b.layers = 2
		b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root_ceil.add_child(b)

	# Longitudinal walnut beams (along X)
	var x_beam_mesh := BoxMesh.new()
	x_beam_mesh.size = Vector3(33.2, 0.28, 0.40)
	x_beam_mesh.material = beam_mat
	for bz in [-7.5, 0.0, 7.5]:
		var b := MeshInstance3D.new()
		b.mesh = x_beam_mesh
		b.position = Vector3(0.0, 6.65, bz)
		b.layers = 2
		b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root_ceil.add_child(b)

	# Ornate brass chandelier silhouette above the Toy Castle (consistent room fill lives in Lighting/InteriorWarmFill)
	var stem_mesh := CylinderMesh.new()
	stem_mesh.top_radius = 0.06
	stem_mesh.bottom_radius = 0.09
	stem_mesh.height = 1.15
	stem_mesh.material = brass_mat
	var stem := MeshInstance3D.new()
	stem.mesh = stem_mesh
	stem.position = Vector3(0.0, 6.18, 0.0)
	stem.layers = 2
	stem.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root_ceil.add_child(stem)

	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 1.28
	ring_mesh.outer_radius = 1.44
	ring_mesh.rings = 20
	ring_mesh.ring_segments = 8
	ring_mesh.material = brass_mat
	var ring := MeshInstance3D.new()
	ring.mesh = ring_mesh
	ring.position = Vector3(0.0, 5.65, 0.0)
	ring.layers = 2
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root_ceil.add_child(ring)

	_chandelier_halo_material = _create_shared_halo_material(Color(1.0, 0.84, 0.52, 0.24))
	var ch_quad := QuadMesh.new()
	ch_quad.size = Vector2(1.25, 1.25)
	ch_quad.material = _chandelier_halo_material
	var ch_positions: Array[Vector3] = []

	var bulb_mesh := SphereMesh.new()
	bulb_mesh.radius = 0.10
	bulb_mesh.height = 0.24
	bulb_mesh.radial_segments = 8
	bulb_mesh.rings = 6
	bulb_mesh.material = bulb_mat
	for i in range(8):
		var a := float(i) * TAU / 8.0
		var bpos := Vector3(cos(a) * 1.36, 5.84, sin(a) * 1.36)
		var bulb := MeshInstance3D.new()
		bulb.mesh = bulb_mesh
		bulb.position = bpos
		bulb.layers = 2
		bulb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root_ceil.add_child(bulb)
		ch_positions.append(bpos)

	var ch_mm := MultiMesh.new()
	ch_mm.transform_format = MultiMesh.TRANSFORM_3D
	ch_mm.mesh = ch_quad
	ch_mm.instance_count = ch_positions.size()
	for i in range(ch_positions.size()):
		ch_mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, ch_positions[i]))
	var ch_mmi := MultiMeshInstance3D.new()
	ch_mmi.name = "ChandelierHalos"
	ch_mmi.multimesh = ch_mm
	ch_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root_ceil.add_child(ch_mmi)

	return root_ceil
