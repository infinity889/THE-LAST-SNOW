class_name MouseSoldierController
extends CharacterBody3D

## Basic Mouse Soldier infantry AI for NUTCRACKER: THE LAST SNOW.
## Uses the updated mouse_soldier.glb model, follows parlor invasion waypoints
## via CharacterBody3D physics (preventing furniture clipping), adapts speed
## dynamically to SnowGridSystem depth (0.45 in deep snow vs 1.0 on wood),
## handles snowball damage/knockback/hit-reactions/defeat, and attacks the castle.

enum EnemyState {
	CINEMATIC,
	IDLE,
	MOVE,
	HIT_STUN,
	SLIPPING,
	ATTACK_WALL,
	ATTACK_CASTLE,
	RETREATING,
	DEFEATED,
}

const ANIM_RUN := &"Run"
const ANIM_ATTACK := &"Attack"
const VisualPolish := preload("res://scripts/visuals/visual_polish_helper.gd")

signal hit_taken(enemy: Node3D, damage: float, remaining_hp: float)
signal defeated(enemy: Node3D)
signal attacked_wall(enemy: Node3D, wall: Node3D, damage: float)
signal attacked_castle(enemy: Node3D, damage: float)

@export_group("Stats")
@export var max_hp: float = 30.0
@export var base_speed: float = 2.4
@export var castle_attack_damage: float = 5.0
@export var wall_attack_damage: float = 8.0
@export var wall_damage_multiplier: float = 1.0
@export var prefer_wall_gaps: bool = false
@export var attack_interval: float = 1.5
@export var hit_radius: float = 0.58
@export var hit_height: float = 1.38
@export var gravity: float = 24.0
@export var rotation_speed: float = 10.0

var enemy_type: StringName = &"soldier"
var state: EnemyState = EnemyState.MOVE
var current_hp: float = 30.0
var is_tutorial_mouse: bool = false
var is_cinematic_mouse: bool = false
var is_boss_reinforcement: bool = false
var current_speed_multiplier: float = 1.0

var _waypoints: PackedVector3Array = PackedVector3Array()
var _waypoint_index: int = 0
var _snow_grid: Node = null
var _castle_health: Node = null
var _arena_bounds: Rect2 = Rect2(-16.5, -13.5, 33.0, 27.0)

var _visual_root: Node3D = null
var _skeleton: Skeleton3D = null
var _anim_player: AnimationPlayer = null
var _contact_shadow: MeshInstance3D = null

var _facing_dir: Vector3 = Vector3.FORWARD
var _knockback_velocity: Vector3 = Vector3.ZERO
var _stun_timer: float = 0.0
var _hit_recoil_timer: float = 0.0
var _attack_timer: float = 0.4
var _defeat_timer: float = 0.0
var _idle_bob_time: float = 0.0
var _seen_projectile_ids: Dictionary = {}
var _gameplay_active_check: Callable = Callable()
var _target_wall: SnowWall = null
var _stuck_check_timer: float = 0.0
var _stuck_anchor_pos: Vector3 = Vector3.ZERO
var _stuck_strikes: int = 0
var _detour_timer: float = 0.0
var _detour_side: float = 1.0
var _retreat_timer: float = 0.0
var _retreat_dir: Vector3 = Vector3.BACK
var _slip_velocity: Vector3 = Vector3.ZERO
var _slip_elapsed: float = 0.0
var _slip_fall_sign: float = 1.0
var _slip_tilt: float = 0.0


func _ready() -> void:
	add_to_group(&"mouse_enemies")
	_visual_root = get_node_or_null("VisualRoot") as Node3D
	_resolve_animation_player()
	_build_grounding_visuals()
	current_hp = max_hp


func setup(
	waypoints: PackedVector3Array,
	snow_grid: Node,
	castle_health: Node,
	bounds: Rect2 = Rect2(-16.5, -13.5, 33.0, 27.0),
	gameplay_active_cb: Callable = Callable(),
	tutorial_mode: bool = false
) -> void:
	_waypoints = waypoints.duplicate()
	_waypoint_index = 1 if _waypoints.size() > 1 else 0
	_snow_grid = snow_grid
	_castle_health = castle_health
	_arena_bounds = bounds
	_gameplay_active_check = gameplay_active_cb
	is_tutorial_mouse = tutorial_mode
	is_cinematic_mouse = false

	current_hp = max_hp
	_seen_projectile_ids.clear()
	_knockback_velocity = Vector3.ZERO
	_stun_timer = 0.0
	_hit_recoil_timer = 0.0
	_attack_timer = 0.35
	_defeat_timer = 0.0
	_target_wall = null
	_stuck_check_timer = 0.0
	_stuck_strikes = 0
	_detour_timer = 0.0
	_detour_side = 1.0
	_retreat_timer = 0.0
	_slip_velocity = Vector3.ZERO
	_slip_elapsed = 0.0
	_slip_tilt = 0.0
	if _visual_root != null:
		_visual_root.rotation.x = 0.0
		_visual_root.rotation.z = 0.0
		_visual_root.position.y = 0.0
	state = EnemyState.MOVE

	if not _waypoints.is_empty():
		var start_p := Vector3(_waypoints[0].x, 0.0, _waypoints[0].z)
		_stuck_anchor_pos = start_p
		if is_inside_tree():
			global_position = start_p
		else:
			position = start_p
		if _waypoints.size() > 1:
			var d := Vector3(_waypoints[1].x - _waypoints[0].x, 0.0, _waypoints[1].z - _waypoints[0].z)
			if d.length_squared() > 0.001:
				_facing_dir = d.normalized()
				_snap_visual_facing()

	_play_run_anim()


## Advances _waypoint_index past any early waypoints that lie farther from the
## castle than world_pos (prevents backtracking when placed mid-route).
func advance_waypoint_for_position(world_pos: Vector3) -> void:
	if _waypoints.size() <= 1:
		return
	var castle_pos: Vector3 = _castle_health.get("castle_position") if (_castle_health != null and is_instance_valid(_castle_health)) else _waypoints[_waypoints.size() - 1]
	var cur_d := Vector2(world_pos.x - castle_pos.x, world_pos.z - castle_pos.z).length()
	var best_idx := _waypoints.size() - 1
	for i in range(1, _waypoints.size()):
		var wp := _waypoints[i]
		var wp_d := Vector2(wp.x - castle_pos.x, wp.z - castle_pos.z).length()
		if wp_d < cur_d - 0.15:
			best_idx = i
			break
	_waypoint_index = best_idx


func setup_cinematic(spawn_pos: Vector3, face_dir: Vector3) -> void:
	is_cinematic_mouse = true
	state = EnemyState.CINEMATIC
	remove_from_group(&"mouse_enemies")
	var flat_p := Vector3(spawn_pos.x, 0.0, spawn_pos.z)
	if is_inside_tree():
		global_position = flat_p
	else:
		position = flat_p
	var fd := Vector3(face_dir.x, 0.0, face_dir.z)
	_facing_dir = fd.normalized() if fd.length_squared() > 0.001 else Vector3.FORWARD
	_snap_visual_facing()
	# Start still (not running in place) until the emergence walk begins
	if _anim_player != null:
		_anim_player.stop()
	if _skeleton != null:
		_skeleton.reset_bone_poses()


func set_cinematic_idle() -> void:
	if _anim_player != null:
		_anim_player.stop()
	if _skeleton != null:
		_skeleton.reset_bone_poses()


func set_cinematic_march(speed_scale_val: float = 0.55) -> void:
	if _skeleton != null:
		_skeleton.reset_bone_poses()
	_play_run_anim(speed_scale_val)


## Dramatic battle-cry pose: mouse stops cleanly and raises his sword high into the air!
func set_cinematic_sword_rally(raise_blend: float, rally_time: float = 0.0) -> void:
	if _anim_player != null and _anim_player.is_playing():
		_anim_player.stop()
	if _skeleton == null:
		return
	_skeleton.reset_bone_poses()

	var b := clampf(raise_blend, 0.0, 1.0)
	var ease_b := b * b * (3.0 - 2.0 * b)
	# Subtle energetic sword pump once raised high
	var pump := sin(rally_time * 9.0) * 0.10 * clampf((b - 0.75) / 0.25, 0.0, 1.0)

	# Lift right arm OUTWARD & HIGH UP (+Z rotates +X toward +Y), counter-rotating wrist so sword points straight skyward!
	_rotate_bone_in_skeleton_space("Shoulder_R", Vector3(0.0, 0.0, 1.0), 0.22 * ease_b)
	_rotate_bone_in_skeleton_space("UpperArm_R", Vector3(0.0, 0.0, 1.0), (1.82 + pump) * ease_b)
	_rotate_bone_in_skeleton_space("UpperArm_R", Vector3(1.0, 0.0, 0.0), 0.35 * ease_b)
	_rotate_bone_in_skeleton_space("Forearm_R", Vector3(0.0, 0.0, 1.0), 0.12 * ease_b)
	_rotate_bone_in_skeleton_space("Hand_R", Vector3(0.0, 0.0, 1.0), -0.95 * ease_b)
	_rotate_bone_in_skeleton_space("Sword", Vector3(0.0, 0.0, 1.0), -0.45 * ease_b)

	# Proud chest lift, head tilted UP in a battle cry, left arm pulled back into a clenched fist
	_rotate_bone_in_skeleton_space("Chest", Vector3(1.0, 0.0, 0.0), 0.12 * ease_b)
	_rotate_bone_in_skeleton_space("Head", Vector3(1.0, 0.0, 0.0), 0.22 * ease_b)
	_rotate_bone_in_skeleton_space("UpperArm_L", Vector3(1.0, 0.0, 0.0), -0.25 * ease_b)
	_rotate_bone_in_skeleton_space("UpperArm_L", Vector3(0.0, 0.0, 1.0), -0.22 * ease_b)
	_rotate_bone_in_skeleton_space("Forearm_L", Vector3(1.0, 0.0, 0.0), 0.45 * ease_b)


func _rotate_bone_in_skeleton_space(bone_name: String, skel_axis: Vector3, radians: float) -> void:
	if _skeleton == null or absf(radians) < 0.0001:
		return
	var idx := _skeleton.find_bone(bone_name)
	if idx < 0:
		return
	var parent_idx := _skeleton.get_bone_parent(idx)
	var parent_basis := _skeleton.get_bone_global_pose(parent_idx).basis if parent_idx >= 0 else Basis.IDENTITY
	var local_axis := (parent_basis.inverse() * skel_axis).normalized()
	var cur_rot := _skeleton.get_bone_pose_rotation(idx)
	_skeleton.set_bone_pose_rotation(idx, Quaternion(local_axis, radians) * cur_rot)


func get_available_animations() -> PackedStringArray:
	if _anim_player == null:
		return PackedStringArray()
	return _anim_player.get_animation_list()


func is_slipped_on_ice() -> bool:
	return state == EnemyState.SLIPPING


func _is_floor_iced() -> bool:
	if _snow_grid == null or not is_instance_valid(_snow_grid):
		return false
	if _snow_grid.has_method("is_map_ice_active"):
		return bool(_snow_grid.call("is_map_ice_active"))
	return false


func _enter_slipping() -> void:
	if state == EnemyState.SLIPPING or state == EnemyState.DEFEATED or state == EnemyState.RETREATING or is_cinematic_mouse:
		return
	state = EnemyState.SLIPPING
	_target_wall = null
	_slip_elapsed = 0.0
	_slip_fall_sign = 1.0 if (get_instance_id() % 2 == 0) else -1.0
	var fwd := _facing_dir if _facing_dir.length_squared() > 0.001 else Vector3.FORWARD
	var side := Vector3(-fwd.z, 0.0, fwd.x) * _slip_fall_sign
	_slip_velocity = (fwd * 0.85 + side * 0.35).normalized() * 3.6
	if _anim_player != null and _anim_player.is_playing():
		_anim_player.pause()


func _exit_slipping() -> void:
	_slip_velocity = Vector3.ZERO
	_slip_elapsed = 0.0
	_slip_tilt = 0.0
	if _visual_root != null:
		_visual_root.rotation.x = 0.0
		_visual_root.rotation.z = 0.0
		_visual_root.position.y = 0.0
	if state == EnemyState.SLIPPING:
		state = EnemyState.MOVE
		_play_run_anim()


func apply_snowball_impact(
	damage: float,
	impulse_dir: Vector3,
	knockback_strength: float,
	_snow_mass: float,
	projectile_id: int
) -> bool:
	if state == EnemyState.DEFEATED or state == EnemyState.RETREATING or is_cinematic_mouse:
		return false
	if _seen_projectile_ids.has(projectile_id):
		return false
	_seen_projectile_ids[projectile_id] = true

	var flat_dir := Vector3(impulse_dir.x, 0.0, impulse_dir.z)
	if flat_dir.length_squared() > 0.001:
		_knockback_velocity = flat_dir.normalized() * clampf(knockback_strength, 3.0, 12.5)

	current_hp = maxf(0.0, current_hp - maxf(0.0, damage))
	_hit_recoil_timer = 0.28
	hit_taken.emit(self, damage, current_hp)

	if current_hp <= 0.001:
		_enter_defeated()
		return true

	_stun_timer = 0.32
	state = EnemyState.HIT_STUN
	if _anim_player != null:
		_anim_player.pause()
	return true


## Authoritative defeat path invoked by Golden Gift — Christmas Miracle.
## Triggers normal hit_taken, _enter_defeated(), death animation, collision cleanup,
## and WaveManager/GameManager defeat notifications exactly once.
func defeat_by_christmas_miracle(origin_pos: Vector3 = Vector3.ZERO) -> bool:
	if state == EnemyState.DEFEATED or state == EnemyState.RETREATING or is_cinematic_mouse:
		return false
	var cur_pos := global_position if is_inside_tree() else position
	var away := Vector3(cur_pos.x - origin_pos.x, 0.0, cur_pos.z - origin_pos.z)
	if away.length_squared() > 0.001:
		_knockback_velocity = away.normalized() * 6.5
	var lethal_dmg := maxf(1.0, current_hp)
	current_hp = 0.0
	_hit_recoil_timer = 0.28
	hit_taken.emit(self, lethal_dmg, 0.0)
	_enter_defeated()
	return true


func _physics_process(delta: float) -> void:
	if is_cinematic_mouse:
		return

	if state == EnemyState.DEFEATED:
		_step_defeat_animation(delta)
		return

	if state == EnemyState.RETREATING:
		_step_retreat(delta)
		return

	if _gameplay_active_check.is_valid() and not bool(_gameplay_active_check.call()):
		velocity = Vector3.ZERO
		if _anim_player != null and _anim_player.is_playing():
			_anim_player.pause()
		return

	step_ai(delta)


func step_ai(delta: float) -> void:
	if delta <= 0.0 or state == EnemyState.DEFEATED:
		return

	# Visual hit recoil fallback (mouse_soldier.glb has no dedicated Hit animation)
	if _hit_recoil_timer > 0.0:
		_hit_recoil_timer = maxf(0.0, _hit_recoil_timer - delta)
		if _visual_root != null and state != EnemyState.SLIPPING:
			var frac := _hit_recoil_timer / 0.28
			_visual_root.rotation.x = -0.34 * sin(frac * PI)
			if _hit_recoil_timer <= 0.0:
				_visual_root.rotation.x = 0.0

	# Map-wide Ice Rink check: ordinary mice slip and fall while ice is active
	if state != EnemyState.SLIPPING and state != EnemyState.RETREATING and _is_floor_iced():
		_enter_slipping()

	# Decay knockback velocity smoothly
	var horiz_vel := Vector3.ZERO
	if _knockback_velocity.length_squared() > 0.01:
		horiz_vel = _knockback_velocity
		_knockback_velocity = _knockback_velocity.move_toward(Vector3.ZERO, 24.0 * delta)

	match state:
		EnemyState.SLIPPING:
			_slip_elapsed += delta
			_slip_tilt = minf(1.0, _slip_tilt + delta * 5.2)
			horiz_vel += _slip_velocity
			_slip_velocity = _slip_velocity.move_toward(Vector3.ZERO, 4.8 * delta)
			if _visual_root != null:
				var wiggle := sin(_slip_elapsed * 11.0) * 0.06 * _slip_tilt
				_visual_root.rotation.z = _slip_fall_sign * (1.38 * _slip_tilt + wiggle)
				_visual_root.rotation.x = -0.32 * _slip_tilt
				_visual_root.position.y = lerpf(0.0, 0.16, _slip_tilt)
			if not _is_floor_iced():
				_exit_slipping()
		EnemyState.HIT_STUN:
			_stun_timer -= delta
			if _stun_timer <= 0.0:
				state = EnemyState.MOVE
				_play_run_anim()
		EnemyState.IDLE:
			_idle_bob_time += delta
			if _visual_root != null:
				_visual_root.position.y = sin(_idle_bob_time * 3.0) * 0.025
		EnemyState.ATTACK_WALL:
			_step_attack_wall(delta)
		EnemyState.ATTACK_CASTLE:
			_step_attack_castle(delta)
		EnemyState.MOVE:
			horiz_vel += _compute_move_velocity(delta)

	velocity.x = horiz_vel.x
	velocity.z = horiz_vel.z
	if is_on_floor():
		velocity.y = -0.25
	else:
		velocity.y -= gravity * delta

	if is_inside_tree():
		move_and_slide()
		if state == EnemyState.MOVE:
			_check_wall_slide_collision()
		var pad := 0.45
		global_position.x = clampf(global_position.x, _arena_bounds.position.x + pad, _arena_bounds.end.x - pad)
		global_position.z = clampf(global_position.z, _arena_bounds.position.y + pad, _arena_bounds.end.y - pad)
		if global_position.y < 0.0:
			global_position.y = 0.0
	else:
		position += Vector3(velocity.x, 0.0, velocity.z) * delta
	_update_grounding_visuals()


func _compute_move_velocity(delta: float) -> Vector3:
	var cur_pos := global_position if is_inside_tree() else position

	# Check if reached castle attack perimeter (only when no intact snow wall blocks LOS!)
	if _castle_health != null and is_instance_valid(_castle_health):
		var castle_pos: Vector3 = _castle_health.get("castle_position")
		var castle_r: float = float(_castle_health.get("attack_radius"))
		var dist_castle := Vector2(cur_pos.x - castle_pos.x, cur_pos.z - castle_pos.z).length()
		var blocking_to_castle := _find_blocking_castle_wall(cur_pos, castle_pos)
		if dist_castle <= castle_r + hit_radius and blocking_to_castle == null:
			state = EnemyState.ATTACK_CASTLE
			_attack_timer = 0.25
			var to_castle := Vector3(castle_pos.x - cur_pos.x, 0.0, castle_pos.z - cur_pos.z)
			if to_castle.length_squared() > 0.001:
				_facing_dir = to_castle.normalized()
			return Vector3.ZERO

	# Advance along route waypoints
	var target := _get_current_target()
	var to_target := Vector3(target.x - cur_pos.x, 0.0, target.z - cur_pos.z)
	var dist := to_target.length()
	if dist <= 0.65 and _waypoint_index < _waypoints.size() - 1:
		_waypoint_index += 1
		target = _get_current_target()
		to_target = Vector3(target.x - cur_pos.x, 0.0, target.z - cur_pos.z)
		dist = to_target.length()

	if dist <= 0.05:
		return Vector3.ZERO

	var move_dir := to_target / dist

	# Stuck detection & recovery (recalculates route, engages nearby blocking wall, or detours)
	if _detour_timer > 0.0:
		_detour_timer = maxf(0.0, _detour_timer - delta)
		var lateral := Vector3(-move_dir.z * _detour_side, 0.0, move_dir.x * _detour_side)
		move_dir = (move_dir * 0.45 + lateral * 0.85).normalized()

	_stuck_check_timer += delta
	if _stuck_check_timer >= 0.75:
		_stuck_check_timer = 0.0
		var moved_xz := Vector2(cur_pos.x - _stuck_anchor_pos.x, cur_pos.z - _stuck_anchor_pos.z).length()
		_stuck_anchor_pos = cur_pos
		if moved_xz < 0.16:
			_stuck_strikes += 1
			var fallback_wall := _find_any_adjacent_intact_wall(cur_pos, hit_radius + 1.15)
			if fallback_wall != null:
				_stuck_strikes = 0
				_enter_attack_wall(fallback_wall, cur_pos)
				return Vector3.ZERO
			_detour_side = -_detour_side
			_detour_timer = 1.15
			if _stuck_strikes >= 2 and _waypoint_index < _waypoints.size() - 1:
				_waypoint_index += 1
			if _stuck_strikes >= 3 and is_inside_tree():
				# Gently recover position out of tight obstacle corner while staying inside arena
				var to_center := Vector3(-cur_pos.x, 0.0, -cur_pos.z)
				if to_center.length_squared() > 0.01:
					var recover_dir := (to_center.normalized() + Vector3(-to_center.z, 0.0, to_center.x).normalized() * _detour_side * 0.55).normalized()
					global_position += recover_dir * 0.45
					_stuck_anchor_pos = global_position
				_stuck_strikes = 0
		elif moved_xz >= 0.28:
			_stuck_strikes = 0

	# Obstacle-aware snow wall detection:
	# - Scouts (`prefer_wall_gaps`) steer around intact wall ends through corner gaps.
	# - Regular soldiers engage intact walls obstructing their route.
	var near_wall := _find_obstructing_wall_in_range(cur_pos, move_dir, hit_radius + 0.55)
	if near_wall != null:
		if prefer_wall_gaps:
			var detour := _compute_gap_steer_dir(cur_pos, near_wall)
			if detour.length_squared() > 0.001:
				move_dir = detour
		else:
			_enter_attack_wall(near_wall, cur_pos)
			return Vector3.ZERO
	_facing_dir = _facing_dir.slerp(move_dir, clampf(rotation_speed * delta, 0.0, 1.0))
	_facing_dir.y = 0.0
	if _facing_dir.length_squared() > 0.001:
		_facing_dir = _facing_dir.normalized()
	_smooth_visual_facing(delta)

	# Query actual snow surface underneath mouse
	var speed_mult := 1.0
	if _snow_grid != null and is_instance_valid(_snow_grid) and _snow_grid.has_method("get_surface_speed_multiplier"):
		speed_mult = float(_snow_grid.call("get_surface_speed_multiplier", cur_pos))
	current_speed_multiplier = speed_mult

	var effective_speed := base_speed * speed_mult
	if is_tutorial_mouse:
		effective_speed *= 0.58

	_play_run_anim(clampf(effective_speed / 2.2, 0.45, 1.55))
	return move_dir * effective_speed


func _step_attack_wall(delta: float) -> void:
	if _target_wall == null or not is_instance_valid(_target_wall) or not _target_wall.is_intact():
		_target_wall = null
		state = EnemyState.MOVE
		_play_run_anim()
		return

	var cur_pos := global_position if is_inside_tree() else position
	var surf_dist := _target_wall.get_distance_to_surface_xz(cur_pos)
	if surf_dist > hit_radius + 0.95:
		_target_wall = null
		state = EnemyState.MOVE
		_play_run_anim()
		return

	var closest := _target_wall.get_closest_point_xz(cur_pos)
	var to_wall := Vector3(closest.x - cur_pos.x, 0.0, closest.z - cur_pos.z)
	if to_wall.length_squared() > 0.001:
		_facing_dir = to_wall.normalized()
		_smooth_visual_facing(delta)

	_attack_timer -= delta
	if _attack_timer <= 0.0:
		_attack_timer = attack_interval
		_play_attack_anim()
		if not is_tutorial_mouse:
			var dmg := wall_attack_damage * maxf(0.1, wall_damage_multiplier)
			_target_wall.take_damage(dmg)
			attacked_wall.emit(self, _target_wall, dmg)
			if not is_instance_valid(_target_wall) or not _target_wall.is_intact():
				_target_wall = null
				state = EnemyState.MOVE
				_play_run_anim()


func _enter_attack_wall(wall: SnowWall, cur_pos: Vector3) -> void:
	_target_wall = wall
	state = EnemyState.ATTACK_WALL
	_attack_timer = 0.25
	var closest := wall.get_closest_point_xz(cur_pos)
	var to_wall := Vector3(closest.x - cur_pos.x, 0.0, closest.z - cur_pos.z)
	if to_wall.length_squared() > 0.001:
		_facing_dir = to_wall.normalized()


func _check_wall_slide_collision() -> void:
	if prefer_wall_gaps:
		return
	for i in range(get_slide_collision_count()):
		var col := get_slide_collision(i)
		if col == null:
			continue
		var collider := col.get_collider()
		if collider is SnowWall:
			var w := collider as SnowWall
			if w.is_intact():
				_enter_attack_wall(w, global_position)
				return


func _find_blocking_castle_wall(from_pos: Vector3, to_pos: Vector3) -> SnowWall:
	if not is_inside_tree():
		return null
	for node in get_tree().get_nodes_in_group(&"castle_snow_walls"):
		if node is SnowWall:
			var w := node as SnowWall
			if w.is_intact() and w.segment_intersects_xz(from_pos, to_pos, 0.12):
				return w
	return null


func _find_obstructing_wall_in_range(cur_pos: Vector3, move_dir: Vector3, engage_range: float) -> SnowWall:
	if not is_inside_tree():
		return null
	var best_wall: SnowWall = null
	var best_dist := INF
	var castle_pos: Vector3 = _castle_health.get("castle_position") if (_castle_health != null and is_instance_valid(_castle_health)) else Vector3.ZERO
	var cur_castle_d := Vector2(cur_pos.x - castle_pos.x, cur_pos.z - castle_pos.z).length()

	for node in get_tree().get_nodes_in_group(&"castle_snow_walls"):
		if not (node is SnowWall):
			continue
		var w := node as SnowWall
		if not w.is_intact():
			continue
		var surf_d := w.get_distance_to_surface_xz(cur_pos)
		if surf_d > engage_range:
			continue
		var closest := w.get_closest_point_xz(cur_pos)
		var to_w := Vector3(closest.x - cur_pos.x, 0.0, closest.z - cur_pos.z)
		var wall_castle_d := Vector2(closest.x - castle_pos.x, closest.z - castle_pos.z).length()
		# Engage only walls that are ahead on our path toward the castle (never walls behind us)
		var in_front := to_w.length_squared() < 0.02 or to_w.normalized().dot(move_dir) > 0.25
		var between_us_and_castle := wall_castle_d <= cur_castle_d + 0.45
		if in_front and between_us_and_castle and surf_d < best_dist:
			best_dist = surf_d
			best_wall = w
	return best_wall


func _compute_gap_steer_dir(cur_pos: Vector3, wall: SnowWall) -> Vector3:
	var lp := wall.to_local_xz(cur_pos)
	var side := 1.0 if lp.x >= 0.0 else -1.0
	var local_tangent := Vector3(side, 0.0, 0.0)
	var world_tangent := (Basis(Vector3.UP, wall.rotation.y) * local_tangent).normalized()
	return world_tangent


func _find_any_adjacent_intact_wall(cur_pos: Vector3, engage_range: float) -> SnowWall:
	if not is_inside_tree():
		return null
	var best: SnowWall = null
	var best_d := INF
	for node in get_tree().get_nodes_in_group(&"castle_snow_walls"):
		if node is SnowWall:
			var w := node as SnowWall
			if w.is_intact():
				var d := w.get_distance_to_surface_xz(cur_pos)
				if d <= engage_range and d < best_d:
					best_d = d
					best = w
	return best


func enter_victory_retreat() -> void:
	if state == EnemyState.DEFEATED or state == EnemyState.RETREATING:
		return
	_slip_velocity = Vector3.ZERO
	_slip_tilt = 0.0
	if _visual_root != null:
		_visual_root.rotation.x = 0.0
		_visual_root.rotation.z = 0.0
		_visual_root.position.y = 0.0
	state = EnemyState.RETREATING
	_retreat_timer = 0.0
	remove_from_group(&"mouse_enemies")
	collision_layer = 0
	collision_mask = 0
	var cur_pos := global_position if is_inside_tree() else position
	var away := Vector3(cur_pos.x, 0.0, cur_pos.z)
	_retreat_dir = away.normalized() if away.length_squared() > 0.04 else Vector3(0.0, 0.0, 1.0)
	_facing_dir = _retreat_dir
	_snap_visual_facing()
	_play_run_anim(1.45)


func _step_retreat(delta: float) -> void:
	_retreat_timer += delta
	var move := _retreat_dir * (base_speed * 1.45) * delta
	if is_inside_tree():
		global_position += move
	else:
		position += move
	if _visual_root != null and _retreat_timer > 1.4:
		var fade_t := clampf((_retreat_timer - 1.4) / 0.8, 0.0, 1.0)
		_visual_root.scale = Vector3.ONE * lerpf(1.0, 0.05, fade_t)
	if _retreat_timer >= 2.25:
		queue_free()


func _step_attack_castle(delta: float) -> void:
	if _castle_health == null or not is_instance_valid(_castle_health):
		state = EnemyState.IDLE
		return
	var cur_pos := global_position if is_inside_tree() else position
	var castle_pos: Vector3 = _castle_health.get("castle_position")
	var blocking_wall := _find_blocking_castle_wall(cur_pos, castle_pos)
	if blocking_wall != null:
		_enter_attack_wall(blocking_wall, cur_pos)
		return
	var castle_r: float = float(_castle_health.get("attack_radius"))
	var dist_castle := Vector2(cur_pos.x - castle_pos.x, cur_pos.z - castle_pos.z).length()
	# If knocked back away from castle, resume moving toward it
	if dist_castle > castle_r + hit_radius + 0.55:
		state = EnemyState.MOVE
		_play_run_anim()
		return

	var to_castle := Vector3(castle_pos.x - cur_pos.x, 0.0, castle_pos.z - cur_pos.z)
	if to_castle.length_squared() > 0.001:
		_facing_dir = to_castle.normalized()
		_smooth_visual_facing(delta)

	_attack_timer -= delta
	if _attack_timer <= 0.0:
		_attack_timer = attack_interval
		_play_attack_anim()
		if not is_tutorial_mouse:
			_castle_health.call("take_damage", castle_attack_damage)
			attacked_castle.emit(self, castle_attack_damage)


func _enter_defeated() -> void:
	if state == EnemyState.DEFEATED:
		return
	_slip_velocity = Vector3.ZERO
	_slip_tilt = 0.0
	if _visual_root != null:
		_visual_root.rotation.z = 0.0
		_visual_root.position.y = 0.0
	state = EnemyState.DEFEATED
	_defeat_timer = 0.0
	remove_from_group(&"mouse_enemies")
	collision_layer = 0
	collision_mask = 0
	if _anim_player != null:
		_anim_player.stop()
	if _contact_shadow != null:
		_contact_shadow.visible = false
	defeated.emit(self)


func _step_defeat_animation(delta: float) -> void:
	# Fallback defeat reaction (mouse_soldier.glb has no dedicated Death clip)
	_defeat_timer += delta
	var frac := clampf(_defeat_timer / 0.38, 0.0, 1.0)
	if _visual_root != null:
		_visual_root.rotation.x = lerpf(0.0, -PI * 0.48, frac)
		_visual_root.scale = Vector3.ONE * lerpf(1.0, 0.15, frac * frac)
	if _knockback_velocity.length_squared() > 0.05:
		global_position += _knockback_velocity * delta * 0.4
		_knockback_velocity = _knockback_velocity.move_toward(Vector3.ZERO, 20.0 * delta)
	if _defeat_timer >= 0.42:
		queue_free()


func _get_current_target() -> Vector3:
	if _waypoint_index < _waypoints.size():
		return _waypoints[_waypoint_index]
	if _castle_health != null and is_instance_valid(_castle_health):
		return _castle_health.get("castle_position")
	return Vector3.ZERO


func _resolve_animation_player() -> void:
	if _visual_root == null:
		return
	_skeleton = _visual_root.find_child("Skeleton3D", true, false) as Skeleton3D
	_anim_player = _visual_root.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if _anim_player != null and _anim_player.has_animation(ANIM_RUN):
		var anim := _anim_player.get_animation(ANIM_RUN)
		if anim != null:
			anim.loop_mode = Animation.LOOP_LINEAR
	# Subtle cool rim lighting so mouse soldiers read sharply on snow and wood without looking artificially lit
	VisualPolish.polish_character_materials(_visual_root, 0.34, 0.28, Color(1.04, 1.03, 1.05, 1.0))


func _build_grounding_visuals() -> void:
	if _contact_shadow == null:
		_contact_shadow = VisualPolish.create_contact_shadow(0.64, 0.54, Color(0.045, 0.045, 0.065, 1.0), "MouseContactShadow")
		add_child(_contact_shadow)


func _update_grounding_visuals() -> void:
	if _contact_shadow == null or state == EnemyState.DEFEATED:
		return
	var surf_y := 0.018
	if _snow_grid != null and is_instance_valid(_snow_grid) and _snow_grid.has_method("get_snow_visual_height"):
		var pos := global_position if is_inside_tree() else position
		surf_y = float(_snow_grid.call("get_snow_visual_height", pos)) + 0.016
	_contact_shadow.position.y = surf_y


func _play_run_anim(speed_sc: float = 1.0) -> void:
	if _anim_player == null or not _anim_player.has_animation(ANIM_RUN):
		return
	_anim_player.speed_scale = speed_sc
	if _anim_player.current_animation != String(ANIM_RUN) or not _anim_player.is_playing():
		_anim_player.play(ANIM_RUN, 0.12)


func _play_attack_anim() -> void:
	if _anim_player == null or not _anim_player.has_animation(ANIM_ATTACK):
		return
	_anim_player.speed_scale = 1.0
	_anim_player.stop()
	_anim_player.play(ANIM_ATTACK, 0.08)


func _snap_visual_facing() -> void:
	if _visual_root != null and _facing_dir.length_squared() > 0.001:
		_visual_root.rotation.y = atan2(-_facing_dir.x, -_facing_dir.z)


func _smooth_visual_facing(delta: float) -> void:
	if _visual_root != null and _facing_dir.length_squared() > 0.001:
		var target_yaw := atan2(-_facing_dir.x, -_facing_dir.z)
		_visual_root.rotation.y = lerp_angle(_visual_root.rotation.y, target_yaw, clampf(rotation_speed * delta, 0.0, 1.0))
