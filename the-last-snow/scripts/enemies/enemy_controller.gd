class_name EnemyController
extends Node3D

const GameConfigScript := preload("res://scripts/data/game_config.gd")
const EnemyConfigScript := preload("res://scripts/data/enemy_config.gd")
const DamageableScript := preload("res://scripts/core/damageable.gd")
const SnowGridScript := preload("res://scripts/snow/snow_grid.gd")

enum AIState {
	MOVE,
	ATTACK_WALL,
	ATTACK_BASE,
	SLIDE,
	STUN,
	DEFEATED,
}

const SLIDE_DURATION := 1.0
const SLIDE_SPEED_MULT := 1.15
const WALL_SLIDE_STUN_DURATION := 1.4
const HEAVY_SNOWBALL_STUN_DURATION := 0.35
const ICE_REENTRY_COOLDOWN := 0.6
const WAYPOINT_REACH_DIST := 0.38
const SWORD_DAMAGE_TO_MOUSE := 25.0
const ANIM_RUN := &"Run"
const ANIM_ATTACK := &"Attack"

signal defeated(enemy: Node3D, enemy_type: StringName)
signal state_changed(new_state: AIState)

var enemy_type: StringName = EnemyConfigScript.TYPE_FOOTMAN
var max_hp: float = 20.0
var current_hp: float = 20.0
var base_speed: float = 2.2
var attack_damage: float = 4.0
var attack_interval: float = 1.1
var hit_radius: float = 0.48
var is_tutorial_dummy: bool = false
var state: AIState = AIState.MOVE

var _waypoints: PackedVector3Array = PackedVector3Array()
var _waypoint_index: int = 0
var _snow_grid: Node = null
var _base: Node3D = null
var _game_manager: Node = null
var _game_config: Resource = null

var _facing_dir: Vector3 = Vector3.FORWARD
var _slide_dir: Vector3 = Vector3.FORWARD
var _slide_timer: float = 0.0
var _stun_timer: float = 0.0
var _ice_reentry_cooldown: float = 0.0
var _attack_cooldown: float = 0.0
var _target_wall: Node3D = null
var _seen_projectile_ids: Dictionary = {}
var _defeat_emitted: bool = false

var _visuals: Node3D = null
var _armor_node: Node3D = null
var _stun_halo: Node3D = null
var _anim_player: AnimationPlayer = null
var _last_speed_mod: float = 1.0


func _ready() -> void:
	add_to_group(DamageableScript.GROUP_DAMAGEABLE)
	add_to_group(&"enemies")
	_visuals = get_node_or_null("Visuals")
	_armor_node = get_node_or_null("Visuals/BruteArmor")
	_stun_halo = get_node_or_null("StunHalo")
	_resolve_anim_player()
	_sync_stun_visual()
	_sync_animation()


func setup(
	enemy_cfg: Resource,
	waypoints: PackedVector3Array,
	snow_grid: Node,
	base: Node3D,
	game_manager: Node,
	game_cfg: Resource = null,
	tutorial_dummy: bool = false
) -> void:
	var cfg := enemy_cfg if enemy_cfg != null else EnemyConfigScript.create_footman()
	enemy_type = cfg.get("enemy_type")
	max_hp = float(cfg.get("max_hp"))
	current_hp = max_hp
	base_speed = float(cfg.get("base_speed"))
	attack_damage = float(cfg.get("attack_damage"))
	attack_interval = float(cfg.get("attack_interval"))
	hit_radius = float(cfg.get("hit_radius"))
	is_tutorial_dummy = tutorial_dummy

	_waypoints = waypoints.duplicate()
	_waypoint_index = 1 if _waypoints.size() > 1 else 0
	_snow_grid = snow_grid
	_base = base
	_game_manager = game_manager
	_game_config = game_cfg if game_cfg != null else GameConfigScript.new()

	_seen_projectile_ids.clear()
	_defeat_emitted = false
	_target_wall = null
	_slide_timer = 0.0
	_stun_timer = 0.0
	_ice_reentry_cooldown = 0.0
	_attack_cooldown = 0.0
	state = AIState.MOVE

	if not _waypoints.is_empty():
		position = Vector3(_waypoints[0].x, 0.0, _waypoints[0].z)
		if is_inside_tree():
			global_position = Vector3(_waypoints[0].x, 0.0, _waypoints[0].z)
		if _waypoints.size() > 1:
			var d := Vector3(_waypoints[1].x - _waypoints[0].x, 0.0, _waypoints[1].z - _waypoints[0].z)
			if d.length_squared() > 0.0001:
				_facing_dir = d.normalized()

	if not is_in_group(DamageableScript.GROUP_DAMAGEABLE):
		add_to_group(DamageableScript.GROUP_DAMAGEABLE)
	if not is_in_group(&"enemies"):
		add_to_group(&"enemies")

	_visuals = get_node_or_null("Visuals")
	_armor_node = get_node_or_null("Visuals/BruteArmor")
	_stun_halo = get_node_or_null("StunHalo")
	_last_speed_mod = 1.0
	_resolve_anim_player()

	if _visuals != null:
		var s := float(cfg.get("visual_scale"))
		_visuals.scale = Vector3.ONE * s
		_update_facing_visual()
	if _armor_node != null:
		_armor_node.visible = bool(cfg.get("is_armored"))
	_sync_stun_visual()
	_sync_animation()


func _physics_process(delta: float) -> void:
	if _game_manager != null and not bool(_game_manager.call("is_gameplay_active")):
		return
	step_ai(delta)


func step_ai(delta: float) -> void:
	if state == AIState.DEFEATED or delta <= 0.0:
		return

	if _ice_reentry_cooldown > 0.0:
		_ice_reentry_cooldown = maxf(0.0, _ice_reentry_cooldown - delta)

	match state:
		AIState.STUN:
			_step_stun(delta)
		AIState.SLIDE:
			_step_slide(delta)
		_:
			_step_normal_or_combat(delta)


func apply_snowball_hit(
	damage: float,
	impulse_dir: Vector3,
	projectile_mass: float,
	projectile_id: int
) -> bool:
	if state == AIState.DEFEATED:
		return false
	if _seen_projectile_ids.has(projectile_id):
		return false
	_seen_projectile_ids[projectile_id] = true

	var knock_dir := Vector3(impulse_dir.x, 0.0, impulse_dir.z)
	if knock_dir.length_squared() > 0.0001:
		knock_dir = knock_dir.normalized()
		var knock_dist := clampf(0.35 + projectile_mass * 0.015, 0.4, 1.35)
		_set_world_pos(_clamp_to_arena(_get_world_pos() + knock_dir * knock_dist))

	current_hp = maxf(0.0, current_hp - maxf(0.0, damage))
	if current_hp <= 0.001:
		_defeat()
		return true

	if projectile_mass >= 25.0:
		_enter_stun(HEAVY_SNOWBALL_STUN_DURATION)
	return true


func apply_sword_hit(_damage: float) -> bool:
	if state == AIState.DEFEATED:
		return false
	current_hp = maxf(0.0, current_hp - SWORD_DAMAGE_TO_MOUSE)
	if current_hp <= 0.001:
		_defeat()
	else:
		_enter_stun(0.25)
	return true


func _step_stun(delta: float) -> void:
	_stun_timer -= delta
	if _stun_timer <= 0.0:
		_stun_timer = 0.0
		_set_state(AIState.MOVE)


func _step_slide(delta: float) -> void:
	_slide_timer -= delta
	var cur_pos := _get_world_pos()
	var step_dist := base_speed * SLIDE_SPEED_MULT * delta
	var next_pos := cur_pos + _slide_dir * step_dist

	# Check collision with any SnowWall along slide path -> STUN combo!
	var wall := _find_blocking_wall(next_pos, _slide_dir)
	if wall != null:
		var wall_pos := _node_world_pos(wall)
		var push_out := Vector3(cur_pos.x - wall_pos.x, 0.0, cur_pos.z - wall_pos.z)
		if push_out.length_squared() > 0.0001:
			_set_world_pos(_clamp_to_arena(wall_pos + push_out.normalized() * (1.02 + hit_radius)))
		_ice_reentry_cooldown = ICE_REENTRY_COOLDOWN
		_enter_stun(WALL_SLIDE_STUN_DURATION)
		return

	# Check arena border collision during slide -> brief stun
	var clamped := _clamp_to_arena(next_pos)
	if clamped.distance_to(next_pos) > 0.01:
		_set_world_pos(clamped)
		_ice_reentry_cooldown = ICE_REENTRY_COOLDOWN
		_enter_stun(0.75)
		return

	_set_world_pos(next_pos)
	if _slide_timer <= 0.0:
		_slide_timer = 0.0
		_ice_reentry_cooldown = ICE_REENTRY_COOLDOWN
		_set_state(AIState.MOVE)


func _step_normal_or_combat(delta: float) -> void:
	var cur_pos := _get_world_pos()

	# 1. Check blocking SnowWall ahead
	var wall := _find_blocking_wall(cur_pos, _facing_dir)
	if wall != null:
		_target_wall = wall
		_set_state(AIState.ATTACK_WALL)
		_attack_cooldown -= delta
		if _attack_cooldown <= 0.0:
			_attack_cooldown = attack_interval
			_trigger_attack_animation()
			wall.call("take_damage", attack_damage)
		return
	_target_wall = null

	# 2. Check CastleBase attack range
	if _base != null and is_instance_valid(_base):
		var base_pos := _node_world_pos(_base)
		var attack_rad := float(_base.get("attack_radius")) if _base.get("attack_radius") != null else 1.9
		if _flat_dist(cur_pos, base_pos) <= attack_rad + hit_radius:
			_set_state(AIState.ATTACK_BASE)
			_attack_cooldown -= delta
			if _attack_cooldown <= 0.0:
				_attack_cooldown = attack_interval
				_trigger_attack_animation()
				if not is_tutorial_dummy:
					_base.call("take_damage", attack_damage)
			return

	# 3. Normal movement along waypoints
	_set_state(AIState.MOVE)
	var target_pos := _get_current_move_target()
	var to_target := Vector3(target_pos.x - cur_pos.x, 0.0, target_pos.z - cur_pos.z)
	var dist := to_target.length()
	if dist <= WAYPOINT_REACH_DIST and _waypoint_index < _waypoints.size() - 1:
		_waypoint_index += 1
		target_pos = _get_current_move_target()
		to_target = Vector3(target_pos.x - cur_pos.x, 0.0, target_pos.z - cur_pos.z)
		dist = to_target.length()

	if dist <= 0.001:
		return

	_facing_dir = to_target / dist
	_update_facing_visual()

	# Read surface from SnowGrid
	var speed_mod := 1.0
	if _snow_grid != null and is_instance_valid(_snow_grid):
		var surface := int(_snow_grid.call("get_surface_at", cur_pos))
		if surface == SnowGridScript.SurfaceType.ICE and _ice_reentry_cooldown <= 0.0:
			_slide_dir = _facing_dir
			_slide_timer = SLIDE_DURATION
			_set_state(AIState.SLIDE)
			return
		speed_mod = float(_snow_grid.call("get_speed_modifier_at", cur_pos))
	_last_speed_mod = speed_mod
	_update_run_anim_speed()

	var move_dist := minf(dist, base_speed * speed_mod * delta)
	var candidate_pos := _clamp_to_arena(cur_pos + _facing_dir * move_dist)

	# Prevent stepping inside a SnowWall on a large delta: clamp right onto attack ring
	var ahead_wall := _find_blocking_wall(candidate_pos, _facing_dir)
	if ahead_wall != null:
		var wall_pos := _node_world_pos(ahead_wall)
		var away := Vector3(cur_pos.x - wall_pos.x, 0.0, cur_pos.z - wall_pos.z)
		if away.length_squared() > 0.0001:
			_set_world_pos(_clamp_to_arena(wall_pos + away.normalized() * (1.05 + hit_radius)))
		_target_wall = ahead_wall
		_set_state(AIState.ATTACK_WALL)
		return

	_set_world_pos(candidate_pos)


func _find_blocking_wall(pos: Vector3, forward_dir: Vector3) -> Node3D:
	if not is_inside_tree():
		return null
	var stop_radius := 1.15 + hit_radius
	var best_wall: Node3D = null
	var best_dist := stop_radius
	for node in get_tree().get_nodes_in_group(&"snow_walls"):
		if not is_instance_valid(node) or not (node is Node3D):
			continue
		if node.has_method("is_destroyed") and bool(node.call("is_destroyed")):
			continue
		var wpos := _node_world_pos(node as Node3D)
		var delta_vec := Vector3(wpos.x - pos.x, 0.0, wpos.z - pos.z)
		var d := delta_vec.length()
		if d <= best_dist:
			if d < 0.95 or (d > 0.001 and (delta_vec / d).dot(forward_dir) >= -0.15):
				best_dist = d
				best_wall = node as Node3D
	return best_wall


func _get_current_move_target() -> Vector3:
	if _waypoint_index < _waypoints.size():
		return _waypoints[_waypoint_index]
	if _base != null and is_instance_valid(_base):
		return _node_world_pos(_base)
	return Vector3.ZERO


func _enter_stun(duration: float) -> void:
	_stun_timer = maxf(_stun_timer, duration)
	_set_state(AIState.STUN)


func _defeat() -> void:
	if _defeat_emitted:
		return
	_defeat_emitted = true
	_set_state(AIState.DEFEATED)
	remove_from_group(DamageableScript.GROUP_DAMAGEABLE)
	remove_from_group(&"enemies")
	defeated.emit(self, enemy_type)
	if is_inside_tree():
		queue_free()


func _set_state(new_state: AIState) -> void:
	if state == new_state:
		return
	state = new_state
	_sync_stun_visual()
	_sync_animation()
	state_changed.emit(new_state)


func _resolve_anim_player() -> void:
	if _visuals == null:
		_anim_player = null
		return
	_anim_player = _visuals.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if _anim_player != null and _anim_player.has_animation(ANIM_RUN):
		var run_anim := _anim_player.get_animation(ANIM_RUN)
		if run_anim != null:
			run_anim.loop_mode = Animation.LOOP_LINEAR


func _sync_animation() -> void:
	if _anim_player == null:
		return
	match state:
		AIState.MOVE:
			if _anim_player.has_animation(ANIM_RUN):
				_update_run_anim_speed()
				if _anim_player.current_animation != ANIM_RUN or not _anim_player.is_playing():
					_anim_player.play(ANIM_RUN, 0.15)
		AIState.SLIDE:
			if _anim_player.has_animation(ANIM_RUN):
				_anim_player.speed_scale = 0.25
				if _anim_player.current_animation != ANIM_RUN or not _anim_player.is_playing():
					_anim_player.play(ANIM_RUN, 0.1)
		AIState.ATTACK_WALL, AIState.ATTACK_BASE:
			_trigger_attack_animation()
		AIState.STUN:
			_anim_player.pause()
		AIState.DEFEATED:
			_anim_player.stop()


func _update_run_anim_speed() -> void:
	if _anim_player == null or state != AIState.MOVE:
		return
	_anim_player.speed_scale = clampf((base_speed * _last_speed_mod) / 2.0, 0.45, 1.8)


func _trigger_attack_animation() -> void:
	if _anim_player == null or not _anim_player.has_animation(ANIM_ATTACK):
		return
	_anim_player.speed_scale = clampf(0.85 / maxf(attack_interval, 0.35), 0.75, 1.6)
	_anim_player.stop()
	_anim_player.play(ANIM_ATTACK, 0.08)


func _sync_stun_visual() -> void:
	if _stun_halo != null:
		_stun_halo.visible = (state == AIState.STUN)


func _update_facing_visual() -> void:
	if _visuals != null and _facing_dir.length_squared() > 0.0001:
		_visuals.rotation.y = atan2(-_facing_dir.x, -_facing_dir.z)


func _clamp_to_arena(pos: Vector3) -> Vector3:
	var arena_size := Vector2(24.0, 18.0)
	if _game_config != null:
		arena_size = _game_config.get("arena_size")
	var hx := arena_size.x * 0.5 - 0.6
	var hz := arena_size.y * 0.5 - 0.6
	return Vector3(clampf(pos.x, -hx, hx), 0.0, clampf(pos.z, -hz, hz))


func _get_world_pos() -> Vector3:
	return global_position if is_inside_tree() else position


func _set_world_pos(pos: Vector3) -> void:
	var flat := Vector3(pos.x, 0.0, pos.z)
	if is_inside_tree():
		global_position = flat
	else:
		position = flat


func _node_world_pos(n: Node3D) -> Vector3:
	return n.global_position if n.is_inside_tree() else n.position


func _flat_dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
