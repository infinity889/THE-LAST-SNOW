class_name MouseArcherController
extends CharacterBody3D

## Ranged Mouse Archer enemy AI for NUTCRACKER: THE LAST SNOW.
## Uses mouse_archer.glb (animations: "Run", "Shoot"), follows parlor invasion waypoints
## via CharacterBody3D physics, slows down in deep snow via SnowGridSystem, stops at
## ranged distance to loose arrows at blocking SnowWalls or the toy Castle, and
## synchronizes MouseArrowProjectile release with the exact frame Arrow_Visual leaves
## the bow during the "Shoot" animation.

enum EnemyState {
	IDLE,
	MOVE,
	HIT_STUN,
	SLIPPING,
	SHOOT_WALL,
	SHOOT_CASTLE,
	RETREATING,
	DEFEATED,
}

const ANIM_RUN := &"Run"
const ANIM_SHOOT := &"Shoot"
const VisualPolish := preload("res://scripts/visuals/visual_polish_helper.gd")
const ArrowProjectileScript := preload("res://scripts/enemies/mouse_arrow_projectile.gd")

signal hit_taken(enemy: Node3D, damage: float, remaining_hp: float)
signal defeated(enemy: Node3D)
signal arrow_fired(archer: Node3D, arrow: Node3D, target_pos: Vector3)
signal attacked_wall(enemy: Node3D, wall: Node3D, damage: float)
signal attacked_castle(enemy: Node3D, damage: float)

@export_group("Stats")
@export var max_hp: float = 20.0
@export var base_speed: float = 2.0
@export var attack_range: float = 6.5
@export var castle_attack_damage: float = 5.5
@export var wall_attack_damage: float = 7.5
@export var attack_interval: float = 2.5
@export var shoot_release_time: float = 0.92
@export var hit_radius: float = 0.54
@export var hit_height: float = 1.48
@export var gravity: float = 24.0
@export var rotation_speed: float = 9.5

var enemy_type: StringName = &"archer"
var state: EnemyState = EnemyState.MOVE
var current_hp: float = 20.0
var is_tutorial_mouse: bool = false
var is_boss_reinforcement: bool = false
var current_speed_multiplier: float = 1.0

var _waypoints: PackedVector3Array = PackedVector3Array()
var _waypoint_index: int = 0
var _snow_grid: Node = null
var _castle_health: Node = null
var _projectiles_container: Node = null
var _arena_bounds: Rect2 = Rect2(-16.5, -13.5, 33.0, 27.0)

var _visual_root: Node3D = null
var _anim_player: AnimationPlayer = null
var _bow_node: Node3D = null
var _contact_shadow: MeshInstance3D = null
var _aim_telegraph_glow: MeshInstance3D = null

var _facing_dir: Vector3 = Vector3.FORWARD
var _knockback_velocity: Vector3 = Vector3.ZERO
var _stun_timer: float = 0.0
var _hit_recoil_timer: float = 0.0
var _shot_cooldown: float = 0.35
var _is_drawing_shot: bool = false
var _shot_elapsed: float = 0.0
var _shot_released: bool = false
var _shot_clip_duration: float = 1.458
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
	add_to_group(&"mouse_archers")
	_visual_root = get_node_or_null("VisualRoot") as Node3D
	_resolve_model_components()
	_build_grounding_visuals()
	current_hp = max_hp


func setup(
	waypoints: PackedVector3Array,
	snow_grid: Node,
	castle_health: Node,
	bounds: Rect2 = Rect2(-16.5, -13.5, 33.0, 27.0),
	gameplay_active_cb: Callable = Callable(),
	tutorial_mode: bool = false,
	projectiles_container: Node = null
) -> void:
	_waypoints = waypoints.duplicate()
	_waypoint_index = 1 if _waypoints.size() > 1 else 0
	_snow_grid = snow_grid
	_castle_health = castle_health
	_arena_bounds = bounds
	_gameplay_active_check = gameplay_active_cb
	is_tutorial_mouse = tutorial_mode
	_projectiles_container = projectiles_container

	current_hp = max_hp
	_seen_projectile_ids.clear()
	_knockback_velocity = Vector3.ZERO
	_stun_timer = 0.0
	_hit_recoil_timer = 0.0
	_shot_cooldown = 0.35
	_cancel_draw()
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


func set_projectiles_container(container: Node) -> void:
	_projectiles_container = container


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
	if state == EnemyState.SLIPPING or state == EnemyState.DEFEATED or state == EnemyState.RETREATING:
		return
	_cancel_draw()
	_target_wall = null
	state = EnemyState.SLIPPING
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
	if state == EnemyState.DEFEATED or state == EnemyState.RETREATING:
		return false
	if _seen_projectile_ids.has(projectile_id):
		return false
	_seen_projectile_ids[projectile_id] = true

	var flat_dir := Vector3(impulse_dir.x, 0.0, impulse_dir.z)
	if flat_dir.length_squared() > 0.001:
		_knockback_velocity = flat_dir.normalized() * clampf(knockback_strength, 3.0, 12.5)

	current_hp = maxf(0.0, current_hp - maxf(0.0, damage))
	_hit_recoil_timer = 0.28
	_cancel_draw()
	hit_taken.emit(self, damage, current_hp)

	if current_hp <= 0.001:
		_enter_defeated()
		return true

	_stun_timer = 0.36
	state = EnemyState.HIT_STUN
	if _anim_player != null:
		_anim_player.pause()
	return true


## Authoritative defeat path invoked by Golden Gift — Christmas Miracle.
## Cancels any active bow draw and triggers full normal defeat logic & wave notifications once.
func defeat_by_christmas_miracle(origin_pos: Vector3 = Vector3.ZERO) -> bool:
	if state == EnemyState.DEFEATED or state == EnemyState.RETREATING:
		return false
	var cur_pos := global_position if is_inside_tree() else position
	var away := Vector3(cur_pos.x - origin_pos.x, 0.0, cur_pos.z - origin_pos.z)
	if away.length_squared() > 0.001:
		_knockback_velocity = away.normalized() * 6.5
	var lethal_dmg := maxf(1.0, current_hp)
	current_hp = 0.0
	_hit_recoil_timer = 0.28
	_cancel_draw()
	hit_taken.emit(self, lethal_dmg, 0.0)
	_enter_defeated()
	return true


func _physics_process(delta: float) -> void:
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

	if _hit_recoil_timer > 0.0:
		_hit_recoil_timer = maxf(0.0, _hit_recoil_timer - delta)
		if _visual_root != null and state != EnemyState.SLIPPING:
			var frac := _hit_recoil_timer / 0.28
			_visual_root.rotation.x = -0.34 * sin(frac * PI)
			if _hit_recoil_timer <= 0.0:
				_visual_root.rotation.x = 0.0

	# Map-wide Ice Rink check: ordinary archers slip, cancel bow draw, and fall while ice is active
	if state != EnemyState.SLIPPING and state != EnemyState.RETREATING and _is_floor_iced():
		_enter_slipping()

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
				_visual_root.position.y = sin(_idle_bob_time * 3.0) * 0.022
		EnemyState.SHOOT_WALL:
			_step_shoot_wall(delta)
		EnemyState.SHOOT_CASTLE:
			_step_shoot_castle(delta)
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

	# Check if in ranged firing distance of castle or an intact blocking wall (with clear LOS)
	if _castle_health != null and is_instance_valid(_castle_health):
		var castle_pos: Vector3 = _castle_health.get("castle_position")
		var castle_r: float = float(_castle_health.get("attack_radius"))
		var dist_castle := Vector2(cur_pos.x - castle_pos.x, cur_pos.z - castle_pos.z).length()
		var blocking_wall := _find_blocking_castle_wall(cur_pos, castle_pos)
		if blocking_wall != null:
			var wall_dist := blocking_wall.get_distance_to_surface_xz(cur_pos)
			var wall_aim := blocking_wall.get_closest_point_xz(cur_pos) + Vector3(0.0, 0.62, 0.0)
			if wall_dist <= attack_range and _has_clear_furniture_los(cur_pos, wall_aim):
				_enter_shoot_wall(blocking_wall, cur_pos)
				return Vector3.ZERO
		elif dist_castle <= castle_r + attack_range and _has_clear_furniture_los(cur_pos, Vector3(castle_pos.x, 0.95, castle_pos.z)):
			_enter_shoot_castle(castle_pos, cur_pos)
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

	# Stuck detection & recovery
	if _detour_timer > 0.0:
		_detour_timer = maxf(0.0, _detour_timer - delta)
		var lateral := Vector3(-move_dir.z * _detour_side, 0.0, move_dir.x * _detour_side)
		move_dir = (move_dir * 0.45 + lateral * 0.85).normalized()

	_stuck_check_timer += delta
	if _stuck_check_timer >= 0.75:
		_stuck_check_timer = 0.0
		var moved_xz := Vector2(cur_pos.x - _stuck_anchor_pos.x, cur_pos.z - _stuck_anchor_pos.z).length()
		_stuck_anchor_pos = cur_pos
		if moved_xz < 0.14:
			_stuck_strikes += 1
			_detour_side = -_detour_side
			_detour_timer = 1.15
			if _stuck_strikes >= 2 and _waypoint_index < _waypoints.size() - 1:
				_waypoint_index += 1
			if _stuck_strikes >= 3 and is_inside_tree():
				var to_center := Vector3(-cur_pos.x, 0.0, -cur_pos.z)
				if to_center.length_squared() > 0.01:
					var recover_dir := (to_center.normalized() + Vector3(-to_center.z, 0.0, to_center.x).normalized() * _detour_side * 0.55).normalized()
					global_position += recover_dir * 0.45
					_stuck_anchor_pos = global_position
				_stuck_strikes = 0
		elif moved_xz >= 0.25:
			_stuck_strikes = 0

	# Also engage any intact wall directly obstructing our forward path within range
	var near_wall := _find_obstructing_wall_in_range(cur_pos, move_dir, attack_range * 0.85)
	if near_wall != null:
		var wall_aim := near_wall.get_closest_point_xz(cur_pos) + Vector3(0.0, 0.62, 0.0)
		if _has_clear_furniture_los(cur_pos, wall_aim):
			_enter_shoot_wall(near_wall, cur_pos)
			return Vector3.ZERO

	_facing_dir = _facing_dir.slerp(move_dir, clampf(rotation_speed * delta, 0.0, 1.0))
	_facing_dir.y = 0.0
	if _facing_dir.length_squared() > 0.001:
		_facing_dir = _facing_dir.normalized()
	_smooth_visual_facing(delta)

	var speed_mult := 1.0
	if _snow_grid != null and is_instance_valid(_snow_grid) and _snow_grid.has_method("get_surface_speed_multiplier"):
		speed_mult = float(_snow_grid.call("get_surface_speed_multiplier", cur_pos))
	current_speed_multiplier = speed_mult

	var effective_speed := base_speed * speed_mult
	if is_tutorial_mouse:
		effective_speed *= 0.65

	_play_run_anim(clampf(effective_speed / 1.9, 0.45, 1.45))
	return move_dir * effective_speed


func _enter_shoot_wall(wall: SnowWall, cur_pos: Vector3) -> void:
	_target_wall = wall
	state = EnemyState.SHOOT_WALL
	_cancel_draw()
	_shot_cooldown = minf(_shot_cooldown, 0.30)
	var closest := wall.get_closest_point_xz(cur_pos)
	var to_wall := Vector3(closest.x - cur_pos.x, 0.0, closest.z - cur_pos.z)
	if to_wall.length_squared() > 0.001:
		_facing_dir = to_wall.normalized()


func _enter_shoot_castle(castle_pos: Vector3, cur_pos: Vector3) -> void:
	_target_wall = null
	state = EnemyState.SHOOT_CASTLE
	_cancel_draw()
	_shot_cooldown = minf(_shot_cooldown, 0.30)
	var to_castle := Vector3(castle_pos.x - cur_pos.x, 0.0, castle_pos.z - cur_pos.z)
	if to_castle.length_squared() > 0.001:
		_facing_dir = to_castle.normalized()


func _step_shoot_wall(delta: float) -> void:
	if _target_wall == null or not is_instance_valid(_target_wall) or not _target_wall.is_intact():
		_target_wall = null
		_cancel_draw()
		state = EnemyState.MOVE
		_play_run_anim()
		return

	var cur_pos := global_position if is_inside_tree() else position
	var surf_dist := _target_wall.get_distance_to_surface_xz(cur_pos)
	if surf_dist > attack_range + 1.25:
		_target_wall = null
		_cancel_draw()
		state = EnemyState.MOVE
		_play_run_anim()
		return

	var aim_pt := _target_wall.get_closest_point_xz(cur_pos)
	aim_pt.y = 0.62
	_face_target(aim_pt, cur_pos, delta)
	_step_ranged_shot(delta, aim_pt, _target_wall, wall_attack_damage)


func _step_shoot_castle(delta: float) -> void:
	if _castle_health == null or not is_instance_valid(_castle_health):
		_cancel_draw()
		state = EnemyState.IDLE
		return

	var cur_pos := global_position if is_inside_tree() else position
	var castle_pos: Vector3 = _castle_health.get("castle_position")
	var blocking_wall := _find_blocking_castle_wall(cur_pos, castle_pos)
	if blocking_wall != null:
		_enter_shoot_wall(blocking_wall, cur_pos)
		return

	var castle_r: float = float(_castle_health.get("attack_radius"))
	var dist_castle := Vector2(cur_pos.x - castle_pos.x, cur_pos.z - castle_pos.z).length()
	if dist_castle > castle_r + attack_range + 1.25:
		_cancel_draw()
		state = EnemyState.MOVE
		_play_run_anim()
		return

	var aim_pt := Vector3(castle_pos.x, 0.95, castle_pos.z)
	_face_target(aim_pt, cur_pos, delta)
	_step_ranged_shot(delta, aim_pt, null, castle_attack_damage)


func _step_ranged_shot(delta: float, target_pos: Vector3, target_wall: SnowWall, dmg: float) -> void:
	if not _is_drawing_shot:
		_shot_cooldown -= delta
		if _shot_cooldown <= 0.0:
			_is_drawing_shot = true
			_shot_elapsed = 0.0
			_shot_released = false
			_play_shoot_anim()
		return

	_shot_elapsed += delta
	if _aim_telegraph_glow != null:
		var draw_frac := clampf(_shot_elapsed / maxf(0.1, shoot_release_time), 0.0, 1.0)
		_aim_telegraph_glow.visible = not _shot_released
		_aim_telegraph_glow.scale = Vector3.ONE * lerpf(0.65, 1.45, draw_frac)
	if not _shot_released and _shot_elapsed >= shoot_release_time:
		_shot_released = true
		if _aim_telegraph_glow != null:
			_aim_telegraph_glow.visible = false
		_release_arrow(target_pos, target_wall, dmg)

	if _shot_elapsed >= _shot_clip_duration:
		_is_drawing_shot = false
		_shot_elapsed = 0.0
		_shot_released = false
		_shot_cooldown = maxf(0.35, attack_interval - _shot_clip_duration)


func _release_arrow(target_pos: Vector3, target_wall: SnowWall, dmg: float) -> void:
	var arrow := ArrowProjectileScript.new() as MouseArrowProjectile
	arrow.name = "MouseArrow"

	var spawn_pos := _get_bow_world_position()
	var host: Node = _projectiles_container
	if host == null or not is_instance_valid(host):
		host = get_parent()
	if host != null and is_instance_valid(host):
		host.add_child(arrow)

	arrow.hit_wall.connect(func(w: Node3D, d: float, _pos: Vector3) -> void:
		if is_instance_valid(self):
			attacked_wall.emit(self, w, d)
	)
	arrow.hit_castle.connect(func(d: float, _pos: Vector3) -> void:
		if is_instance_valid(self):
			attacked_castle.emit(self, d)
	)

	arrow.launch(
		spawn_pos,
		target_pos,
		dmg,
		target_wall,
		_castle_health,
		_arena_bounds,
		_gameplay_active_check,
		is_tutorial_mouse
	)
	arrow_fired.emit(self, arrow, target_pos)


func _get_bow_world_position() -> Vector3:
	if _bow_node != null and is_instance_valid(_bow_node) and _bow_node.is_inside_tree():
		return _bow_node.global_position + _facing_dir * 0.12
	var base_p := global_position if is_inside_tree() else position
	return base_p + Vector3(0.0, 0.82, 0.0) + _facing_dir * 0.35


func _cancel_draw() -> void:
	_is_drawing_shot = false
	_shot_elapsed = 0.0
	_shot_released = false
	if _aim_telegraph_glow != null:
		_aim_telegraph_glow.visible = false


func _has_clear_furniture_los(from_pos: Vector3, target_pos: Vector3) -> bool:
	if not is_inside_tree() or get_world_3d() == null:
		return true
	var space := get_world_3d().direct_space_state
	if space == null:
		return true
	var start := Vector3(from_pos.x, 0.85, from_pos.z)
	var end := Vector3(target_pos.x, 0.85, target_pos.z)
	var seg_len := start.distance_to(end)
	if seg_len < 0.35:
		return true
	var query := PhysicsRayQueryParameters3D.create(start, end, 1)
	query.exclude = [get_rid()]
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return true
	var collider: Object = hit.get("collider", null)
	if collider != null and collider is Node and (collider as Node).name == "CastleCollision":
		return true
	var hp: Vector3 = hit["position"]
	# Allow hits right at the destination target surface
	if hp.distance_to(end) <= 1.2:
		return true
	return false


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
	_cancel_draw()
	remove_from_group(&"mouse_enemies")
	remove_from_group(&"mouse_archers")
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


func _face_target(target_pos: Vector3, cur_pos: Vector3, delta: float) -> void:
	var to_t := Vector3(target_pos.x - cur_pos.x, 0.0, target_pos.z - cur_pos.z)
	if to_t.length_squared() > 0.001:
		_facing_dir = to_t.normalized()
		_smooth_visual_facing(delta)


func _check_wall_slide_collision() -> void:
	for i in range(get_slide_collision_count()):
		var col := get_slide_collision(i)
		if col == null:
			continue
		var collider := col.get_collider()
		if collider is SnowWall:
			var w := collider as SnowWall
			if w.is_intact():
				_enter_shoot_wall(w, global_position)
				return


func _find_blocking_castle_wall(from_pos: Vector3, to_pos: Vector3) -> SnowWall:
	if not is_inside_tree():
		return null
	var best: SnowWall = null
	var best_d := INF
	for node in get_tree().get_nodes_in_group(&"castle_snow_walls"):
		if node is SnowWall:
			var w := node as SnowWall
			if w.is_intact() and w.segment_intersects_xz(from_pos, to_pos, 0.14):
				var d := w.get_distance_to_surface_xz(from_pos)
				if d < best_d:
					best_d = d
					best = w
	return best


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
		var in_front := to_w.length_squared() < 0.02 or to_w.normalized().dot(move_dir) > 0.35
		var between_us_and_castle := wall_castle_d <= cur_castle_d + 0.45
		if in_front and between_us_and_castle and surf_d < best_dist:
			best_dist = surf_d
			best_wall = w
	return best_wall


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
	_cancel_draw()
	remove_from_group(&"mouse_enemies")
	remove_from_group(&"mouse_archers")
	collision_layer = 0
	collision_mask = 0
	if _anim_player != null:
		_anim_player.stop()
	if _contact_shadow != null:
		_contact_shadow.visible = false
	defeated.emit(self)


func _step_defeat_animation(delta: float) -> void:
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


func _resolve_model_components() -> void:
	if _visual_root == null:
		return
	_anim_player = _visual_root.find_child("AnimationPlayer", true, false) as AnimationPlayer
	_bow_node = _visual_root.find_child("Bow", true, false) as Node3D
	if _anim_player != null:
		if _anim_player.has_animation(ANIM_RUN):
			var run_anim := _anim_player.get_animation(ANIM_RUN)
			if run_anim != null:
				run_anim.loop_mode = Animation.LOOP_LINEAR
		if _anim_player.has_animation(ANIM_SHOOT):
			var shoot_anim := _anim_player.get_animation(ANIM_SHOOT)
			if shoot_anim != null:
				shoot_anim.loop_mode = Animation.LOOP_NONE
				_shot_clip_duration = maxf(0.5, shoot_anim.length)
	VisualPolish.polish_character_materials(_visual_root, 0.32, 0.26, Color(1.04, 1.02, 1.03, 1.0))


func _build_grounding_visuals() -> void:
	if _contact_shadow == null:
		_contact_shadow = VisualPolish.create_contact_shadow(0.66, 0.54, Color(0.045, 0.045, 0.065, 1.0), "ArcherContactShadow")
		add_child(_contact_shadow)
	if _aim_telegraph_glow == null and _visual_root != null:
		var orb := SphereMesh.new()
		orb.radius = 0.08
		orb.height = 0.16
		orb.radial_segments = 8
		orb.rings = 4
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(1.0, 0.34, 0.20, 0.88)
		orb.material = mat
		_aim_telegraph_glow = MeshInstance3D.new()
		_aim_telegraph_glow.name = "AimTelegraphGlow"
		_aim_telegraph_glow.mesh = orb
		_aim_telegraph_glow.position = Vector3(0.0, 0.92, -0.58)
		_aim_telegraph_glow.visible = false
		_aim_telegraph_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_visual_root.add_child(_aim_telegraph_glow)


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


func _play_shoot_anim() -> void:
	if _anim_player == null or not _anim_player.has_animation(ANIM_SHOOT):
		return
	_anim_player.speed_scale = 1.0
	_anim_player.stop()
	_anim_player.play(ANIM_SHOOT, 0.08)


func _snap_visual_facing() -> void:
	if _visual_root != null and _facing_dir.length_squared() > 0.001:
		_visual_root.rotation.y = atan2(-_facing_dir.x, -_facing_dir.z)


func _smooth_visual_facing(delta: float) -> void:
	if _visual_root != null and _facing_dir.length_squared() > 0.001:
		var target_yaw := atan2(-_facing_dir.x, -_facing_dir.z)
		_visual_root.rotation.y = lerp_angle(_visual_root.rotation.y, target_yaw, clampf(rotation_speed * delta, 0.0, 1.0))
