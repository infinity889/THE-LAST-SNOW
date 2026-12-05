class_name RatKingController
extends CharacterBody3D

## Playable Rat King boss controller for the Christmas Parlor vertical slice.
## Uses rat_king_animated.glb with all 4 animations (Walk, Ram, SwordSlash, RageRoar),
## CharacterBody3D physics, SnowGridSystem speed slowdown, snowball damage & heavy-ball stun,
## telegraphed Ram charges, Castle sword slashes, and mid-fight minion summons.

enum BossState {
	INTRO_ROAR,
	APPROACH,
	WINDUP,
	RAM_CHARGE,
	ATTACK_CASTLE,
	STUNNED,
	DEFEATED,
}

const ANIM_WALK := &"Walk"
const ANIM_RAM := &"Ram"
const ANIM_SLASH := &"SwordSlash"
const ANIM_ROAR := &"RageRoar"
const VisualPolish := preload("res://scripts/visuals/visual_polish_helper.gd")

signal health_changed(current_hp: float, max_hp: float, crowns_left: int)
signal stunned(duration: float)
signal roar_triggered()
signal summon_requested(count: int)
signal attacked_castle(boss: Node3D, damage: float)
signal defeated(boss: Node3D)

@export_group("Boss Stats")
@export var max_hp: float = 200.0
@export var walk_speed: float = 2.0
@export var ram_speed: float = 7.0
@export var castle_attack_damage: float = 12.0
@export var attack_interval: float = 1.65
@export var ram_trigger_distance: float = 7.2
@export var ram_cooldown_sec: float = 6.5
@export var stun_snowball_mass_threshold: float = 24.0
@export var hits_to_stun: int = 3
@export var stun_duration: float = 2.8
@export var hit_radius: float = 1.15
@export var hit_height: float = 2.4
@export var gravity: float = 24.0
@export var rotation_speed: float = 7.5

var state: BossState = BossState.INTRO_ROAR
var current_hp: float = 200.0
var remaining_crowns: int = 7

var _waypoints: PackedVector3Array = PackedVector3Array()
var _waypoint_index: int = 0
var _snow_grid: Node = null
var _castle_health: Node = null
var _arena_bounds: Rect2 = Rect2(-16.5, -13.5, 33.0, 27.0)
var _gameplay_active_check: Callable = Callable()

var _visual_root: Node3D = null
var _model_root: Node3D = null
var _anim_player: AnimationPlayer = null
var _skeleton: Skeleton3D = null
var _root_bone_idx: int = -1
var _telegraph_node: Node3D = null
var _stun_halo: Node3D = null
var _contact_shadow: MeshInstance3D = null

var _facing_dir: Vector3 = Vector3.FORWARD
var _charge_dir: Vector3 = Vector3.FORWARD
var _state_timer: float = 0.0
var _ram_cooldown: float = 3.2
var _ram_distance_left: float = 0.0
var _attack_timer: float = 0.45
var _hit_recoil_timer: float = 0.0
var _defeat_timer: float = 0.0
var _knockback_velocity: Vector3 = Vector3.ZERO
var _seen_projectile_ids: Dictionary = {}
var _summoned_phase2: bool = false
var _hits_since_stun: int = 0


func _ready() -> void:
	add_to_group(&"mouse_enemies")
	add_to_group(&"rat_king_boss")
	_visual_root = get_node_or_null("VisualRoot") as Node3D
	_model_root = get_node_or_null("VisualRoot/RatKingModel") as Node3D
	_telegraph_node = get_node_or_null("VisualRoot/ChargeTelegraph") as Node3D
	_stun_halo = get_node_or_null("StunHalo") as Node3D
	_resolve_model_components()
	_build_grounding_visuals()
	current_hp = max_hp
	remaining_crowns = 7
	_sync_state_visuals()


func setup(
	waypoints: PackedVector3Array,
	snow_grid: Node,
	castle_health: Node,
	bounds: Rect2 = Rect2(-16.5, -13.5, 33.0, 27.0),
	gameplay_active_cb: Callable = Callable()
) -> void:
	_waypoints = waypoints.duplicate()
	_waypoint_index = 1 if _waypoints.size() > 1 else 0
	_snow_grid = snow_grid
	_castle_health = castle_health
	_arena_bounds = bounds
	_gameplay_active_check = gameplay_active_cb

	current_hp = max_hp
	remaining_crowns = 7
	_seen_projectile_ids.clear()
	_knockback_velocity = Vector3.ZERO
	_hit_recoil_timer = 0.0
	_defeat_timer = 0.0
	_ram_cooldown = 3.2
	_attack_timer = 0.45
	_summoned_phase2 = false
	_hits_since_stun = 0

	if not _waypoints.is_empty():
		var start_p := Vector3(_waypoints[0].x, 0.0, _waypoints[0].z)
		if is_inside_tree():
			global_position = start_p
		else:
			position = start_p
		if _waypoints.size() > 1:
			var d := Vector3(_waypoints[1].x - _waypoints[0].x, 0.0, _waypoints[1].z - _waypoints[0].z)
			if d.length_squared() > 0.001:
				_facing_dir = d.normalized()
				_snap_visual_facing()

	_enter_state(BossState.INTRO_ROAR, 1.55)
	roar_triggered.emit()
	health_changed.emit(current_hp, max_hp, remaining_crowns)


func get_available_animations() -> PackedStringArray:
	if _anim_player == null:
		return PackedStringArray()
	return _anim_player.get_animation_list()


func apply_snowball_impact(
	damage: float,
	impulse_dir: Vector3,
	knockback_strength: float,
	snow_mass: float,
	projectile_id: int
) -> bool:
	if state == BossState.DEFEATED:
		return false
	if _seen_projectile_ids.has(projectile_id):
		return false
	_seen_projectile_ids[projectile_id] = true

	var dmg_mult := 1.25 if state == BossState.STUNNED else 1.0
	var applied_dmg := maxf(0.0, damage) * dmg_mult
	current_hp = maxf(0.0, current_hp - applied_dmg)
	remaining_crowns = clampi(int(ceilf((current_hp / maxf(1.0, max_hp)) * 7.0)), 0, 7)
	_hit_recoil_timer = 0.24

	var flat_dir := Vector3(impulse_dir.x, 0.0, impulse_dir.z)
	if flat_dir.length_squared() > 0.001:
		_knockback_velocity = flat_dir.normalized() * clampf(knockback_strength * 0.42, 1.5, 5.2)

	health_changed.emit(current_hp, max_hp, remaining_crowns)

	if current_hp <= 0.001:
		_enter_defeated()
		return true

	# Mid-fight rage summon at 50% HP
	if not _summoned_phase2 and current_hp <= max_hp * 0.55:
		_summoned_phase2 = true
		roar_triggered.emit()
		summon_requested.emit(2)

	# Heavy snowball OR repeated handheld snowball barrage stuns the Rat King!
	if state != BossState.STUNNED:
		_hits_since_stun += 1
		if snow_mass >= stun_snowball_mass_threshold or _hits_since_stun >= hits_to_stun:
			_hits_since_stun = 0
			_enter_state(BossState.STUNNED, stun_duration)
			stunned.emit(stun_duration)

	return true


func _physics_process(delta: float) -> void:
	_lock_root_horizontal_motion()
	if _stun_halo != null and _stun_halo.visible:
		_stun_halo.rotation.y += delta * 2.8

	if state == BossState.DEFEATED:
		_step_defeat_animation(delta)
		return

	if _gameplay_active_check.is_valid() and not bool(_gameplay_active_check.call()):
		velocity = Vector3.ZERO
		if _anim_player != null and _anim_player.is_playing():
			_anim_player.pause()
		return

	step_ai(delta)


func step_ai(delta: float) -> void:
	if delta <= 0.0 or state == BossState.DEFEATED:
		return

	if _hit_recoil_timer > 0.0:
		_hit_recoil_timer = maxf(0.0, _hit_recoil_timer - delta)
		if _visual_root != null:
			var frac := _hit_recoil_timer / 0.24
			_visual_root.rotation.x = -0.18 * sin(frac * PI)
			if _hit_recoil_timer <= 0.0:
				_visual_root.rotation.x = 0.0

	var horiz_vel := Vector3.ZERO
	if _knockback_velocity.length_squared() > 0.01:
		horiz_vel = _knockback_velocity
		_knockback_velocity = _knockback_velocity.move_toward(Vector3.ZERO, 22.0 * delta)

	if _ram_cooldown > 0.0:
		_ram_cooldown = maxf(0.0, _ram_cooldown - delta)

	match state:
		BossState.INTRO_ROAR:
			_state_timer -= delta
			if _state_timer <= 0.0:
				_enter_state(BossState.APPROACH, 0.0)
		BossState.STUNNED:
			_state_timer -= delta
			if _state_timer <= 0.0:
				_enter_state(BossState.APPROACH, 0.0)
		BossState.WINDUP:
			_face_castle(delta)
			_state_timer -= delta
			if _state_timer <= 0.0:
				_ram_distance_left = 7.0
				_charge_dir = _facing_dir
				_enter_state(BossState.RAM_CHARGE, 0.0)
		BossState.RAM_CHARGE:
			horiz_vel += _step_ram_charge(delta)
		BossState.ATTACK_CASTLE:
			_step_attack_castle(delta)
		BossState.APPROACH:
			horiz_vel += _step_approach(delta)

	velocity.x = horiz_vel.x
	velocity.z = horiz_vel.z
	if is_on_floor():
		velocity.y = -0.25
	else:
		velocity.y -= gravity * delta

	if is_inside_tree():
		move_and_slide()
		var pad := 0.95
		global_position.x = clampf(global_position.x, _arena_bounds.position.x + pad, _arena_bounds.end.x - pad)
		global_position.z = clampf(global_position.z, _arena_bounds.position.y + pad, _arena_bounds.end.y - pad)
		if global_position.y < 0.0:
			global_position.y = 0.0
	else:
		position += Vector3(velocity.x, 0.0, velocity.z) * delta

	_update_grounding_visuals()


func _step_approach(delta: float) -> Vector3:
	var cur_pos := global_position if is_inside_tree() else position

	if _castle_health != null and is_instance_valid(_castle_health):
		var castle_pos: Vector3 = _castle_health.get("castle_position")
		var castle_r: float = float(_castle_health.get("attack_radius"))
		var dist_castle := Vector2(cur_pos.x - castle_pos.x, cur_pos.z - castle_pos.z).length()
		if dist_castle <= castle_r + hit_radius + 0.15:
			_attack_timer = 0.35
			_enter_state(BossState.ATTACK_CASTLE, 0.0)
			return Vector3.ZERO
		if dist_castle <= ram_trigger_distance and dist_castle > castle_r + hit_radius + 1.8 and _ram_cooldown <= 0.0:
			_ram_cooldown = ram_cooldown_sec
			_enter_state(BossState.WINDUP, 1.05)
			roar_triggered.emit()
			return Vector3.ZERO

	var target := _get_current_target()
	var to_target := Vector3(target.x - cur_pos.x, 0.0, target.z - cur_pos.z)
	var dist := to_target.length()
	if dist <= 0.85 and _waypoint_index < _waypoints.size() - 1:
		_waypoint_index += 1
		target = _get_current_target()
		to_target = Vector3(target.x - cur_pos.x, 0.0, target.z - cur_pos.z)
		dist = to_target.length()

	if dist <= 0.05:
		return Vector3.ZERO

	var move_dir := to_target / dist
	_facing_dir = _facing_dir.slerp(move_dir, clampf(rotation_speed * delta, 0.0, 1.0))
	_facing_dir.y = 0.0
	if _facing_dir.length_squared() > 0.001:
		_facing_dir = _facing_dir.normalized()
	_smooth_visual_facing(delta)

	var speed_mult := 1.0
	if _snow_grid != null and is_instance_valid(_snow_grid) and _snow_grid.has_method("get_surface_speed_multiplier"):
		var raw_mult := float(_snow_grid.call("get_surface_speed_multiplier", cur_pos))
		speed_mult = lerpf(1.0, raw_mult, 0.65)

	var eff_speed := walk_speed * speed_mult
	_play_anim(ANIM_WALK, 0.14, clampf(eff_speed / 1.9, 0.55, 1.45))
	return move_dir * eff_speed


func _step_ram_charge(delta: float) -> Vector3:
	var cur_pos := global_position if is_inside_tree() else position
	var step_dist := ram_speed * delta
	_ram_distance_left -= step_dist

	if _castle_health != null and is_instance_valid(_castle_health):
		var castle_pos: Vector3 = _castle_health.get("castle_position")
		var castle_r: float = float(_castle_health.get("attack_radius"))
		var dist_castle := Vector2(cur_pos.x - castle_pos.x, cur_pos.z - castle_pos.z).length()
		if dist_castle <= castle_r + hit_radius + 0.25:
			_castle_health.call("take_damage", castle_attack_damage * 1.4)
			attacked_castle.emit(self, castle_attack_damage * 1.4)
			_play_anim(ANIM_SLASH, 0.06, 1.15)
			_attack_timer = attack_interval
			_enter_state(BossState.ATTACK_CASTLE, 0.0)
			return Vector3.ZERO

	if _ram_distance_left <= 0.0:
		_enter_state(BossState.APPROACH, 0.0)
		return Vector3.ZERO

	return _charge_dir * ram_speed


func _step_attack_castle(delta: float) -> void:
	if _castle_health == null or not is_instance_valid(_castle_health):
		return
	var cur_pos := global_position if is_inside_tree() else position
	var castle_pos: Vector3 = _castle_health.get("castle_position")
	var castle_r: float = float(_castle_health.get("attack_radius"))
	var dist_castle := Vector2(cur_pos.x - castle_pos.x, cur_pos.z - castle_pos.z).length()
	if dist_castle > castle_r + hit_radius + 0.75:
		_enter_state(BossState.APPROACH, 0.0)
		return

	_face_castle(delta)
	_attack_timer -= delta
	if _attack_timer <= 0.0:
		_attack_timer = attack_interval
		_play_anim(ANIM_SLASH, 0.08, 1.05)
		_castle_health.call("take_damage", castle_attack_damage)
		attacked_castle.emit(self, castle_attack_damage)


func _enter_state(next_state: BossState, duration: float) -> void:
	state = next_state
	_state_timer = duration
	_sync_state_visuals()


func _enter_defeated() -> void:
	if state == BossState.DEFEATED:
		return
	state = BossState.DEFEATED
	_defeat_timer = 0.0
	remove_from_group(&"mouse_enemies")
	remove_from_group(&"rat_king_boss")
	collision_layer = 0
	collision_mask = 0
	_sync_state_visuals()
	defeated.emit(self)


func _step_defeat_animation(delta: float) -> void:
	_defeat_timer += delta
	var frac := clampf(_defeat_timer / 0.85, 0.0, 1.0)
	if _visual_root != null:
		_visual_root.rotation.x = lerpf(0.0, -PI * 0.48, frac)
		_visual_root.scale = Vector3.ONE * lerpf(1.0, 0.25, frac * frac)
	if _defeat_timer >= 0.92:
		queue_free()


func _sync_state_visuals() -> void:
	if _telegraph_node != null:
		_telegraph_node.visible = (state == BossState.WINDUP)
	if _stun_halo != null:
		_stun_halo.visible = (state == BossState.STUNNED)
	if _contact_shadow != null:
		_contact_shadow.visible = (state != BossState.DEFEATED)

	match state:
		BossState.INTRO_ROAR:
			_play_anim(ANIM_ROAR, 0.08, 0.95)
		BossState.APPROACH:
			_play_anim(ANIM_WALK, 0.14, 1.0)
		BossState.WINDUP:
			_play_anim(ANIM_ROAR, 0.08, 1.35)
		BossState.RAM_CHARGE:
			_play_anim(ANIM_RAM, 0.06, 1.25)
		BossState.ATTACK_CASTLE:
			_play_anim(ANIM_SLASH, 0.08, 1.0)
		BossState.STUNNED:
			if _anim_player != null:
				_anim_player.pause()
		BossState.DEFEATED:
			if _anim_player != null:
				_anim_player.stop()


func _resolve_model_components() -> void:
	if _model_root == null:
		return
	_anim_player = _model_root.find_child("AnimationPlayer", true, false) as AnimationPlayer
	_skeleton = _model_root.find_child("Skeleton3D", true, false) as Skeleton3D
	if _skeleton != null:
		_root_bone_idx = _skeleton.find_bone("Root")
	if _anim_player != null and _anim_player.has_animation(ANIM_WALK):
		var anim := _anim_player.get_animation(ANIM_WALK)
		if anim != null:
			anim.loop_mode = Animation.LOOP_LINEAR
	VisualPolish.polish_character_materials(_model_root, 0.34, 0.30, Color(1.04, 1.02, 1.04, 1.0))


func _build_grounding_visuals() -> void:
	if _contact_shadow == null:
		_contact_shadow = VisualPolish.create_contact_shadow(1.55, 0.58, Color(0.04, 0.035, 0.06, 1.0), "RatKingContactShadow")
		add_child(_contact_shadow)


func _update_grounding_visuals() -> void:
	if _contact_shadow == null or state == BossState.DEFEATED:
		return
	var surf_y := 0.02
	if _snow_grid != null and is_instance_valid(_snow_grid) and _snow_grid.has_method("get_snow_visual_height"):
		var pos := global_position if is_inside_tree() else position
		surf_y = float(_snow_grid.call("get_snow_visual_height", pos)) + 0.018
	_contact_shadow.position.y = surf_y


func _play_anim(anim_name: StringName, blend: float = 0.12, speed_sc: float = 1.0) -> void:
	if _anim_player == null or not _anim_player.has_animation(anim_name):
		return
	_anim_player.speed_scale = speed_sc
	if anim_name == ANIM_WALK:
		if _anim_player.current_animation != String(anim_name) or not _anim_player.is_playing():
			_anim_player.play(anim_name, blend)
	else:
		_anim_player.stop()
		_anim_player.play(anim_name, blend)


func _lock_root_horizontal_motion() -> void:
	if _skeleton == null or _root_bone_idx < 0:
		return
	var p := _skeleton.get_bone_pose_position(_root_bone_idx)
	if absf(p.x) > 0.0001 or absf(p.z) > 0.0001:
		_skeleton.set_bone_pose_position(_root_bone_idx, Vector3(0.0, p.y, 0.0))


func _face_castle(delta: float) -> void:
	if _castle_health == null or not is_instance_valid(_castle_health):
		return
	var cur_pos := global_position if is_inside_tree() else position
	var castle_pos: Vector3 = _castle_health.get("castle_position")
	var d := Vector3(castle_pos.x - cur_pos.x, 0.0, castle_pos.z - cur_pos.z)
	if d.length_squared() > 0.001:
		_facing_dir = _facing_dir.slerp(d.normalized(), clampf(rotation_speed * delta, 0.0, 1.0)).normalized()
		_smooth_visual_facing(delta)


func _get_current_target() -> Vector3:
	if _waypoint_index < _waypoints.size():
		return _waypoints[_waypoint_index]
	if _castle_health != null and is_instance_valid(_castle_health):
		return _castle_health.get("castle_position")
	return Vector3.ZERO


func _snap_visual_facing() -> void:
	if _visual_root != null and _facing_dir.length_squared() > 0.001:
		_visual_root.rotation.y = atan2(-_facing_dir.x, -_facing_dir.z)


func _smooth_visual_facing(delta: float) -> void:
	if _visual_root != null and _facing_dir.length_squared() > 0.001:
		var target_yaw := atan2(-_facing_dir.x, -_facing_dir.z)
		_visual_root.rotation.y = lerp_angle(_visual_root.rotation.y, target_yaw, clampf(rotation_speed * delta, 0.0, 1.0))
