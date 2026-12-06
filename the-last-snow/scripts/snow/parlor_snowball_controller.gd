class_name ParlorSnowballController
extends Node3D

## Manages the Nutcracker's handheld snowballs in world space:
## scooping real floor snow into compact hand-sized snowballs (up to max_snowballs),
## conserving snow 1:1 with SnowGridSystem, melting held snow near the fireplace,
## displaying a compact held snowball in 3rd-person view (hidden in FP where the
## camera viewmodel renders the player's hands), and throwing 3D snowball projectiles.

const SnowballProjectileScene := preload("res://scenes/snow/snowball_projectile.tscn")
const VisualPolish := preload("res://scripts/visuals/visual_polish_helper.gd")

enum SnowballState {
	NONE,
	HOLDING,
	IDLE_ON_GROUND,
}

const EPSILON := 0.001

signal snowball_changed(snowball_count: int, max_snowballs: int, state: SnowballState, speed_multiplier: float)
signal snowball_created(initial_amount: float)
signal snowball_launched(projectile: Node3D, launched_snow: float)
signal snowball_feedback(message_key: StringName)

@export_group("Handheld Capacity & Snow Cost")
@export var max_snowballs: int = 5
@export var snow_per_ball: float = 8.0
@export var min_snow_to_pickup: float = 2.0
@export var handheld_world_radius: float = 0.16
@export var slowdown_per_ball: float = 0.024
@export var min_speed_multiplier: float = 0.85

@export_group("Pickup & Throwing")
@export var pickup_search_radius: float = 2.6
@export var throw_cooldown: float = 0.28
@export var max_active_projectiles: int = 8

var state: SnowballState = SnowballState.NONE
var snow_amount: float = 0.0
var _ball_masses: Array[float] = []

var _snow_grid: Node = null
var _projectiles_root: Node = null
var _arena_bounds: Rect2 = Rect2(-16.5, -13.5, 33.0, 27.0)

var _ball_mesh: MeshInstance3D = null
var _reserve_meshes: Array[MeshInstance3D] = []
var _first_person_hold: bool = false
var _unlimited_throwing_ammo: bool = false
var _throw_cooldown_timer: float = 0.0
var _last_player_pos: Vector3 = Vector3.ZERO


static func compute_speed_multiplier(count: int, per_ball: float = 0.024, min_mult: float = 0.85) -> float:
	var clamped := maxi(0, count)
	return clampf(1.0 - float(clamped) * per_ball, min_mult, 1.0)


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
	return not _ball_masses.is_empty()


func has_unlimited_throwing_ammo() -> bool:
	return _unlimited_throwing_ammo


func set_unlimited_throwing_ammo(enabled: bool) -> void:
	if _unlimited_throwing_ammo == enabled:
		return
	_unlimited_throwing_ammo = enabled
	if can_throw_any():
		_sync_world_visuals(_last_player_pos, Vector3.FORWARD)
	else:
		_hide_visuals()
	_emit_state()


func can_throw_any() -> bool:
	return (not _ball_masses.is_empty()) or _unlimited_throwing_ammo


func has_snowball_on_ground() -> bool:
	return false


func get_snowball_count() -> int:
	return _ball_masses.size()


func get_max_snowballs() -> int:
	return max_snowballs


func get_held_snow_amount() -> float:
	return snow_amount if is_holding() else 0.0


func get_speed_multiplier() -> float:
	return compute_speed_multiplier(_ball_masses.size(), slowdown_per_ball, min_speed_multiplier)


func get_current_radius() -> float:
	return handheld_world_radius


func get_ball_world_position() -> Vector3:
	return global_position if is_inside_tree() else position


func reset() -> void:
	state = SnowballState.NONE
	snow_amount = 0.0
	_ball_masses.clear()
	_unlimited_throwing_ammo = false
	_throw_cooldown_timer = 0.0
	_hide_visuals()
	_emit_state()


## Helper for tests or scripted setups to place a specific number of snowballs directly into hands.
func set_snowballs_for_test(count: int, mass_per_ball: float = -1.0) -> void:
	var per_ball := snow_per_ball if mass_per_ball <= 0.0 else mass_per_ball
	_ball_masses.clear()
	var n := clampi(count, 0, max_snowballs)
	for _i in range(n):
		_ball_masses.append(per_ball)
	_recompute_snow_state()
	_sync_world_visuals(_last_player_pos, Vector3.FORWARD)
	_emit_state()


## E key interaction: scoop snow from the floor into the player's hands as a hand-sized snowball.
func toggle_interact(player_pos: Vector3, player_forward: Vector3, silent_when_full: bool = false) -> bool:
	return pickup_snowball(player_pos, player_forward, silent_when_full)


func pickup_snowball(player_pos: Vector3, player_forward: Vector3, silent_when_full: bool = false) -> bool:
	_last_player_pos = player_pos
	if _ball_masses.size() >= max_snowballs:
		if not silent_when_full:
			snowball_feedback.emit(&"hands_full")
		return false

	if _snow_grid == null or not is_instance_valid(_snow_grid):
		return false

	var dir := _flat_dir(player_forward)
	var check_pos := player_pos + dir * 0.95
	var available := float(_snow_grid.call("get_snow_in_radius", check_pos, pickup_search_radius))
	if available < min_snow_to_pickup:
		available = float(_snow_grid.call("get_snow_in_radius", player_pos, pickup_search_radius))
		check_pos = player_pos

	if available < min_snow_to_pickup:
		if not silent_when_full:
			snowball_feedback.emit(&"no_snow_nearby")
		return false

	var gathered := float(_snow_grid.call("collect_snow_in_radius", check_pos, pickup_search_radius, snow_per_ball))
	if gathered <= EPSILON:
		if not silent_when_full:
			snowball_feedback.emit(&"no_snow_nearby")
		return false

	_ball_masses.append(gathered)
	_recompute_snow_state()
	_sync_world_visuals(player_pos, dir)

	if _snow_grid.has_method("spawn_snow_burst"):
		_snow_grid.call("spawn_snow_burst", Vector3(check_pos.x, 0.22, check_pos.z), 0.55)

	snowball_created.emit(gathered)
	_emit_state()
	return true


## Called each physics tick to keep world-space hand position & cooldowns synced.
## Does NOT auto-collect snow on the ground while moving.
func update_snowball(player_pos: Vector3, facing_dir: Vector3, _move_dir: Vector3, _moved_distance: float, delta: float) -> float:
	_last_player_pos = player_pos
	if _throw_cooldown_timer > 0.0:
		_throw_cooldown_timer = maxf(0.0, _throw_cooldown_timer - delta)

	var dir := _flat_dir(facing_dir)
	_set_world_pos(player_pos + dir * 0.45)

	if not can_throw_any():
		_hide_visuals()
		return 0.0

	_sync_world_visuals(player_pos, dir)
	return 0.0


func can_launch() -> bool:
	if _ball_masses.is_empty() and not _unlimited_throwing_ammo:
		return false
	if _throw_cooldown_timer > EPSILON:
		return false
	if _projectiles_root != null and is_instance_valid(_projectiles_root):
		var active := 0
		for child in _projectiles_root.get_children():
			if is_instance_valid(child) and not bool(child.get("is_finished")):
				active += 1
		if active >= max_active_projectiles:
			return false
	return true


func launch(spawn_pos: Vector3, aim_direction: Vector3, use_3d_arc: bool = true) -> SnowballProjectile:
	if not can_launch():
		return null

	var used_virtual_ammo := _unlimited_throwing_ammo
	var launched_amount: float = snow_per_ball
	if not used_virtual_ammo:
		launched_amount = _ball_masses.pop_back()
		_recompute_snow_state()
	_throw_cooldown_timer = throw_cooldown

	var dir := aim_direction.normalized() if aim_direction.length_squared() > 0.0001 else Vector3.FORWARD
	var proj := SnowballProjectileScene.instantiate() as SnowballProjectile
	if used_virtual_ammo:
		# Virtual snowballs from Endless Blizzard deal identical normal damage/speed/physics
		# without inflating floor snow conservation or altering real inventory.
		proj.snow_recovery_ratio = 0.0
	if _projectiles_root != null and is_instance_valid(_projectiles_root):
		_projectiles_root.add_child(proj)
	proj.position = spawn_pos
	if proj.is_inside_tree():
		proj.global_position = spawn_pos
	proj.launch_setup(launched_amount, dir, _snow_grid, _arena_bounds, -1.0, use_3d_arc)

	if not can_throw_any():
		_hide_visuals()
	else:
		_sync_world_visuals(_last_player_pos, _flat_dir(dir))

	_emit_state()
	snowball_launched.emit(proj, launched_amount)
	return proj


## Atomically consumes `count` snowballs from the authoritative handheld inventory
## (used by snow-based wall repair and destroyed-wall restoration).
## Never consumes partially if inventory < count; emits snowball_changed once.
func consume_snowballs(count: int) -> bool:
	if count <= 0 or _ball_masses.size() < count:
		return false
	for _i in range(count):
		_ball_masses.pop_back()
	_recompute_snow_state()
	if not is_holding():
		_hide_visuals()
	else:
		_sync_world_visuals(_last_player_pos, Vector3.FORWARD)
	_emit_state()
	return true


## Called by FireplaceHeatController when the player stands in the fireplace heat zone while holding snowballs.
func apply_heat_melt(amount: float) -> float:
	if amount <= EPSILON or _ball_masses.is_empty():
		return 0.0

	var remaining_melt := amount
	var total_lost := 0.0
	while remaining_melt > EPSILON and not _ball_masses.is_empty():
		var top_idx := _ball_masses.size() - 1
		var top_mass := _ball_masses[top_idx]
		if top_mass <= remaining_melt + EPSILON:
			total_lost += top_mass
			remaining_melt -= top_mass
			_ball_masses.pop_back()
		else:
			_ball_masses[top_idx] = top_mass - remaining_melt
			total_lost += remaining_melt
			remaining_melt = 0.0

	_recompute_snow_state()
	if not is_holding():
		_hide_visuals()
	_emit_state()
	return total_lost


func set_first_person_hold(enabled: bool) -> void:
	_first_person_hold = enabled
	if enabled:
		_hide_visuals()
	elif can_throw_any():
		_sync_world_visuals(_last_player_pos, Vector3.FORWARD)


func _recompute_snow_state() -> void:
	var total := 0.0
	for m in _ball_masses:
		total += m
	snow_amount = total
	state = SnowballState.HOLDING if not _ball_masses.is_empty() else SnowballState.NONE


func _ensure_visuals() -> void:
	if _ball_mesh == null:
		var compacted_ball := VisualPolish.create_compacted_snowball_mesh(0.5, 12, 18)

		_ball_mesh = MeshInstance3D.new()
		_ball_mesh.name = "HeldSnowballMesh"
		_ball_mesh.mesh = compacted_ball
		_ball_mesh.visible = false
		_ball_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		add_child(_ball_mesh)

		_reserve_meshes.clear()
		for i in range(4):
			var rmesh := MeshInstance3D.new()
			rmesh.name = "ReserveSnowball_%d" % i
			rmesh.mesh = compacted_ball
			rmesh.visible = false
			rmesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(rmesh)
			_reserve_meshes.append(rmesh)


func _sync_world_visuals(player_pos: Vector3, dir: Vector3) -> void:
	if _first_person_hold or not can_throw_any():
		_hide_visuals()
		return

	var right := Vector3(-dir.z, 0.0, dir.x).normalized()
	var hand_anchor := Vector3(player_pos.x, 0.0, player_pos.z) + dir * 0.50
	_set_world_pos(hand_anchor)

	var d := handheld_world_radius * 2.0
	if _ball_mesh != null:
		_ball_mesh.visible = true
		_ball_mesh.scale = Vector3.ONE * d
		# Active throwing snowball on the left hand when carrying 2+, or right hand when carrying 1
		var side_offset := -0.16 if _ball_masses.size() >= 2 else 0.16
		_ball_mesh.position = right * side_offset + Vector3(0.0, 0.96, 0.0)

	# Show reserve snowballs cradled against the right side / belly in 3rd-person view
	var reserve_count := maxi(0, _ball_masses.size() - 1)
	var offsets := [
		Vector3(0.16, 0.92, 0.02),
		Vector3(0.11, 0.95, -0.05),
		Vector3(0.20, 0.97, -0.04),
		Vector3(0.14, 1.03, 0.00),
	]
	for i in range(_reserve_meshes.size()):
		var rm := _reserve_meshes[i]
		rm.visible = i < reserve_count
		if rm.visible:
			rm.scale = Vector3.ONE * (d * 0.78)
			var off: Vector3 = offsets[i]
			rm.position = right * off.x + dir * off.z + Vector3(0.0, off.y, 0.0)


func _hide_visuals() -> void:
	if _ball_mesh != null:
		_ball_mesh.visible = false
	for rm in _reserve_meshes:
		if rm != null:
			rm.visible = false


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
	snowball_changed.emit(_ball_masses.size(), max_snowballs, state, get_speed_multiplier())
