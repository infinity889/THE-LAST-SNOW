class_name BuildingSystem
extends Node3D

const GameConfigScript := preload("res://scripts/data/game_config.gd")
const DamageableScript := preload("res://scripts/core/damageable.gd")
const SnowWallScene := preload("res://scenes/snow/snow_wall.tscn")
const IcePatchScript := preload("res://scripts/snow/ice_patch.gd")

enum BuildType {
	NONE,
	WALL,
	ICE,
}

const SNAP_RADIUS := 3.2
const MAX_BUILD_REACH := 12.0
const ACTOR_BLOCK_RADIUS := 1.15
const ICE_PATCH_RADIUS := 1.15

signal build_mode_changed(mode: BuildType)
signal structure_built(build_type: BuildType, slot: Node, structure: Node3D)
signal build_rejected(reason: StringName)

@export var config: Resource
@export var snow_grid_path: NodePath
@export var player_path: NodePath
@export var game_manager_path: NodePath
@export var slots_root_path: NodePath
@export var buildings_root_path: NodePath
@export var snow_globe_path: NodePath
@export var base_path: NodePath
@export var camera_path: NodePath

var current_mode: BuildType = BuildType.NONE

var _snow_grid: Node = null
var _player: Node3D = null
var _snowball: Node = null
var _game_manager: Node = null
var _slots_root: Node = null
var _buildings_root: Node = null
var _base: Node3D = null
var _camera: Camera3D = null

var _hovered_slot: Node3D = null
var _ghost_root: Node3D = null
var _ghost_mesh: MeshInstance3D = null
var _ghost_mat_valid: StandardMaterial3D = null
var _ghost_mat_invalid: StandardMaterial3D = null


func _ready() -> void:
	if config == null:
		config = GameConfigScript.new()

	if _snow_grid == null and not snow_grid_path.is_empty():
		_snow_grid = get_node_or_null(snow_grid_path)
	if _player == null and not player_path.is_empty():
		var p := get_node_or_null(player_path)
		if p is Node3D:
			_player = p as Node3D
	if _game_manager == null and not game_manager_path.is_empty():
		_game_manager = get_node_or_null(game_manager_path)
	if _slots_root == null and not slots_root_path.is_empty():
		_slots_root = get_node_or_null(slots_root_path)
	if _buildings_root == null and not buildings_root_path.is_empty():
		_buildings_root = get_node_or_null(buildings_root_path)
	if _base == null and not base_path.is_empty():
		var b := get_node_or_null(base_path)
		if b is Node3D:
			_base = b as Node3D
	if _camera == null and not camera_path.is_empty():
		var c := get_node_or_null(camera_path)
		if c is Camera3D:
			_camera = c as Camera3D

	if _player != null and _player.has_method("get_snowball_controller"):
		_snowball = _player.call("get_snowball_controller")

	if not snow_globe_path.is_empty():
		var sg := get_node_or_null(snow_globe_path)
		if sg != null:
			sg.set("external_recoverable_snow_provider", Callable(self, "get_total_external_recoverable_snow"))

	_ensure_ghost()


func setup(
	snow_grid: Node,
	player: Node3D,
	game_manager: Node,
	slots_root: Node,
	buildings_root: Node,
	cfg: Resource = null,
	base: Node3D = null,
	camera: Camera3D = null
) -> void:
	_snow_grid = snow_grid
	_player = player
	_game_manager = game_manager
	_slots_root = slots_root
	_buildings_root = buildings_root
	_base = base
	_camera = camera
	if cfg != null:
		config = cfg
	elif config == null:
		config = GameConfigScript.new()
	if _player != null and _player.has_method("get_snowball_controller"):
		_snowball = _player.call("get_snowball_controller")


func set_build_mode(mode: BuildType) -> void:
	if current_mode == mode:
		return
	current_mode = mode
	if _player != null and is_instance_valid(_player):
		_player.set("build_mode_active", current_mode != BuildType.NONE)
	_sync_ghost_visibility()
	build_mode_changed.emit(current_mode)


func validate_placement(build_type: BuildType, slot: Node) -> StringName:
	if build_type == BuildType.NONE:
		return &"invalid_slot"
	if _game_manager != null and not bool(_game_manager.call("is_gameplay_active")):
		return &"inactive_state"
	if slot == null or not is_instance_valid(slot) or not (slot is Node3D):
		return &"invalid_slot"
	if slot.has_method("is_occupied") and bool(slot.call("is_occupied")):
		return &"slot_occupied"
	if build_type == BuildType.WALL and slot.get("allow_wall") != null and not bool(slot.get("allow_wall")):
		return &"invalid_slot"
	if build_type == BuildType.ICE and slot.get("allow_ice") != null and not bool(slot.get("allow_ice")):
		return &"invalid_slot"

	if config == null:
		config = GameConfigScript.new()

	if build_type == BuildType.WALL and get_active_wall_count() >= int(config.get("max_walls")):
		return &"limit_reached"
	if build_type == BuildType.ICE and get_active_ice_count() >= int(config.get("max_ice_patches")):
		return &"limit_reached"

	var slot_pos := _node_world_pos(slot as Node3D)
	if build_type == BuildType.WALL and _is_slot_blocked_by_actor(slot_pos):
		return &"blocked_by_actor"

	var cost := _get_cost(build_type)
	var carried := _get_carried_mass()
	if carried + 0.001 < cost:
		return &"insufficient_snow"

	return &""


func try_build_at_slot(build_type: BuildType, slot: Node) -> Node3D:
	var reason := validate_placement(build_type, slot)
	if not reason.is_empty():
		build_rejected.emit(reason)
		return null

	var cost := _get_cost(build_type)
	if _snowball == null or not bool(_snowball.call("consume_carried_mass", cost)):
		build_rejected.emit(&"insufficient_snow")
		return null

	var structure := _spawn_structure(build_type, slot as Node3D, cost)
	if structure != null:
		set_build_mode(BuildType.NONE)
		structure_built.emit(build_type, slot, structure)
	return structure


func get_active_wall_count() -> int:
	if _buildings_root == null or not is_instance_valid(_buildings_root):
		return 0
	var count := 0
	for child in _buildings_root.get_children():
		if is_instance_valid(child) and child.is_in_group(&"snow_walls"):
			if not child.has_method("is_destroyed") or not bool(child.call("is_destroyed")):
				count += 1
	return count


func get_active_ice_count() -> int:
	if _buildings_root == null or not is_instance_valid(_buildings_root):
		return 0
	var count := 0
	for child in _buildings_root.get_children():
		if is_instance_valid(child) and child.is_in_group(&"ice_patches"):
			if not child.has_method("is_melted") or not bool(child.call("is_melted")):
				count += 1
	return count


func get_total_wall_snow() -> float:
	if _buildings_root == null or not is_instance_valid(_buildings_root):
		return 0.0
	var total := 0.0
	for child in _buildings_root.get_children():
		if is_instance_valid(child) and child.is_in_group(&"snow_walls"):
			if not child.has_method("is_destroyed") or not bool(child.call("is_destroyed")):
				total += maxf(0.0, float(child.get("current_mass")))
	return total


func get_total_external_recoverable_snow() -> float:
	var player_snow := 0.0
	if _player != null and is_instance_valid(_player) and _player.has_method("get_total_recoverable_snow"):
		player_snow = float(_player.call("get_total_recoverable_snow"))
	return player_snow + get_total_wall_snow()


func compute_wall_yaw(slot_pos: Vector3) -> float:
	var target := Vector3.ZERO
	if _base != null and is_instance_valid(_base):
		target = _node_world_pos(_base)
	var to_castle := Vector3(target.x - slot_pos.x, 0.0, target.z - slot_pos.z)
	if to_castle.length_squared() <= 0.0001:
		return 0.0
	return atan2(to_castle.x, to_castle.z)


func reset() -> void:
	set_build_mode(BuildType.NONE)
	_hovered_slot = null
	if _slots_root != null and is_instance_valid(_slots_root):
		for slot in _slots_root.get_children():
			if slot.has_method("release"):
				slot.call("release")


func _process(_delta: float) -> void:
	if current_mode == BuildType.NONE:
		return
	if _game_manager != null and not bool(_game_manager.call("is_gameplay_active")):
		set_build_mode(BuildType.NONE)
		return
	_update_hovered_slot_and_ghost()


func _unhandled_input(event: InputEvent) -> void:
	if _game_manager != null and not bool(_game_manager.call("is_gameplay_active")):
		return

	if event.is_action_pressed(&"build_wall"):
		set_build_mode(BuildType.NONE if current_mode == BuildType.WALL else BuildType.WALL)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"build_ice"):
		set_build_mode(BuildType.NONE if current_mode == BuildType.ICE else BuildType.ICE)
		get_viewport().set_input_as_handled()
	elif current_mode != BuildType.NONE:
		if event.is_action_pressed(&"cancel_action") or event.is_action_pressed(&"pause"):
			set_build_mode(BuildType.NONE)
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed(&"primary_action"):
			_update_hovered_slot_and_ghost()
			try_build_at_slot(current_mode, _hovered_slot)
			get_viewport().set_input_as_handled()


func _spawn_structure(build_type: BuildType, slot: Node3D, cost: float) -> Node3D:
	var slot_pos := _node_world_pos(slot)
	var parent_node: Node = _buildings_root if _buildings_root != null else self

	if build_type == BuildType.WALL:
		var wall: Node3D = SnowWallScene.instantiate()
		parent_node.add_child(wall)
		wall.position = Vector3(slot_pos.x, 0.0, slot_pos.z)
		if wall.is_inside_tree():
			wall.global_position = Vector3(slot_pos.x, 0.0, slot_pos.z)
		wall.rotation.y = compute_wall_yaw(slot_pos)
		wall.call("setup", _snow_grid, slot, config)
		slot.call("occupy", wall)
		return wall

	if build_type == BuildType.ICE:
		var patch: Node3D = IcePatchScript.new()
		parent_node.add_child(patch)
		patch.position = Vector3(slot_pos.x, 0.0, slot_pos.z)
		if patch.is_inside_tree():
			patch.global_position = Vector3(slot_pos.x, 0.0, slot_pos.z)
		slot.call("occupy", patch)
		patch.call("setup", _snow_grid, slot, ICE_PATCH_RADIUS, cost)
		return patch

	return null


func _is_slot_blocked_by_actor(slot_pos: Vector3) -> bool:
	if _player != null and is_instance_valid(_player):
		var ppos := _node_world_pos(_player)
		if Vector2(ppos.x - slot_pos.x, ppos.z - slot_pos.z).length() < ACTOR_BLOCK_RADIUS:
			return true
	if is_inside_tree():
		for node in get_tree().get_nodes_in_group(DamageableScript.GROUP_DAMAGEABLE):
			if not is_instance_valid(node) or not (node is Node3D):
				continue
			var npos := (node as Node3D).global_position
			if Vector2(npos.x - slot_pos.x, npos.z - slot_pos.z).length() < ACTOR_BLOCK_RADIUS:
				return true
	return false


func _get_cost(build_type: BuildType) -> float:
	if config == null:
		config = GameConfigScript.new()
	return float(config.get("wall_cost")) if build_type == BuildType.WALL else float(config.get("ice_cost"))


func _get_carried_mass() -> float:
	if _snowball == null or not is_instance_valid(_snowball):
		return 0.0
	return float(_snowball.call("get_carried_mass"))


func _node_world_pos(n: Node3D) -> Vector3:
	return n.global_position if n.is_inside_tree() else n.position


func _update_hovered_slot_and_ghost() -> void:
	var cursor_pos := _get_cursor_world_pos()
	_hovered_slot = _find_nearest_slot(cursor_pos)
	if _ghost_root == null:
		return
	if _hovered_slot == null:
		_ghost_root.visible = false
		return

	_ghost_root.visible = true
	var slot_pos := _node_world_pos(_hovered_slot)
	_ghost_root.global_position = Vector3(slot_pos.x, 0.0, slot_pos.z)
	_ghost_root.rotation.y = compute_wall_yaw(slot_pos) if current_mode == BuildType.WALL else 0.0

	if _ghost_mesh != null:
		if current_mode == BuildType.WALL:
			_ghost_mesh.scale = Vector3(1.9, 1.0, 0.78)
			_ghost_mesh.position = Vector3(0.0, 0.5, 0.0)
		else:
			_ghost_mesh.scale = Vector3(2.2, 0.12, 2.2)
			_ghost_mesh.position = Vector3(0.0, 0.12, 0.0)

		var is_valid := validate_placement(current_mode, _hovered_slot).is_empty()
		_ghost_mesh.material_override = _ghost_mat_valid if is_valid else _ghost_mat_invalid


func _find_nearest_slot(world_pos: Vector3) -> Node3D:
	if _slots_root == null or not is_instance_valid(_slots_root):
		return null
	var best: Node3D = null
	var best_dist := SNAP_RADIUS
	for child in _slots_root.get_children():
		if not (child is Node3D):
			continue
		var s := child as Node3D
		var spos := _node_world_pos(s)
		var d := Vector2(spos.x - world_pos.x, spos.z - world_pos.z).length()
		if d <= best_dist:
			best_dist = d
			best = s
	return best


func _get_cursor_world_pos() -> Vector3:
	var cam := _camera if _camera != null else (get_viewport().get_camera_3d() if is_inside_tree() else null)
	if cam == null:
		return Vector3.ZERO
	# First-Person crosshair raycast from exact viewport center
	var screen_pt := get_viewport().get_visible_rect().size * 0.5
	var ray_origin := cam.project_ray_origin(screen_pt)
	var ray_dir := cam.project_ray_normal(screen_pt)
	var hit: Variant = Plane(Vector3.UP, 0.0).intersects_ray(ray_origin, ray_dir)
	if hit is Vector3:
		var hit_pos := hit as Vector3
		var from_origin := Vector3(hit_pos.x - ray_origin.x, 0.0, hit_pos.z - ray_origin.z)
		if from_origin.length() > MAX_BUILD_REACH:
			return Vector3(ray_origin.x, 0.0, ray_origin.z) + from_origin.normalized() * MAX_BUILD_REACH
		return hit_pos
	# Looking above horizon: project forward horizontally along look direction
	var flat_fwd := Vector3(ray_dir.x, 0.0, ray_dir.z)
	if flat_fwd.length_squared() > 0.0001:
		return Vector3(ray_origin.x, 0.0, ray_origin.z) + flat_fwd.normalized() * 6.0
	return Vector3.ZERO


func _ensure_ghost() -> void:
	if _ghost_root != null:
		return
	_ghost_root = Node3D.new()
	_ghost_root.name = "BuildGhostPreview"
	_ghost_root.visible = false
	add_child(_ghost_root)

	_ghost_mat_valid = StandardMaterial3D.new()
	_ghost_mat_valid.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ghost_mat_valid.albedo_color = Color(0.35, 0.88, 0.72, 0.45)
	_ghost_mat_valid.emission_enabled = true
	_ghost_mat_valid.emission = Color(0.35, 0.88, 0.72, 1.0)
	_ghost_mat_valid.emission_energy_multiplier = 0.4

	_ghost_mat_invalid = StandardMaterial3D.new()
	_ghost_mat_invalid.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ghost_mat_invalid.albedo_color = Color(0.95, 0.28, 0.26, 0.48)
	_ghost_mat_invalid.emission_enabled = true
	_ghost_mat_invalid.emission = Color(0.95, 0.28, 0.26, 1.0)
	_ghost_mat_invalid.emission_energy_multiplier = 0.45

	var box := BoxMesh.new()
	box.size = Vector3.ONE
	_ghost_mesh = MeshInstance3D.new()
	_ghost_mesh.mesh = box
	_ghost_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ghost_root.add_child(_ghost_mesh)


func _sync_ghost_visibility() -> void:
	if _ghost_root != null and current_mode == BuildType.NONE:
		_ghost_root.visible = false
