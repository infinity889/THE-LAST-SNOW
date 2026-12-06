class_name RatKingController
extends CharacterBody3D

## Playable Mouse King (Seven Crowns) final boss controller for NUTCRACKER: THE LAST SNOW.
## Uses rat_king_animated.glb with all 4 animations (Walk, Ram, SwordSlash, RageRoar),
## three distinct combat phases, seven-crown progression with single-fire crown-loss events,
## telegraphed Royal Strike & Royal Charge with punish recovery windows, Phase 2 Royal Command
## reinforcements with strict caps, anti-stunlock immunity, SnowGridSystem speed response,
## and reliable stuck recovery.

enum BossState {
	CINEMATIC_INTRO,
	INTRO_ROAR,
	APPROACH,
	WINDUP,
	RAM_CHARGE,
	CHARGE_RECOVERY,
	STRIKE_WINDUP,
	ATTACK_WALL,
	ATTACK_CASTLE,
	ROYAL_COMMAND_CAST,
	STUNNED,
	DEFEATED,
}

enum BossPhase {
	PHASE_1_ROYAL_ASSAULT = 1,
	PHASE_2_ROYAL_COMMAND = 2,
	PHASE_3_THE_LAST_CROWN = 3,
}

const ANIM_WALK := &"Walk"
const ANIM_RAM := &"Ram"
const ANIM_SLASH := &"SwordSlash"
const ANIM_ROAR := &"RageRoar"
const VisualPolish := preload("res://scripts/visuals/visual_polish_helper.gd")

signal health_changed(current_hp: float, max_hp: float, crowns_left: int)
signal phase_changed(previous_phase: int, new_phase: int)
signal crown_lost(crowns_remaining: int)
signal stunned(duration: float)
signal roar_triggered()
signal summon_requested(count: int)
signal royal_command_requested(soldiers: int, archers: int)
signal attacked_wall(boss: Node3D, wall: Node3D, damage: float)
signal attacked_castle(boss: Node3D, damage: float)
signal defeated(boss: Node3D)

@export_group("Boss Stats")
@export var max_hp: float = 300.0
@export var walk_speed: float = 2.15
@export var ram_speed: float = 7.2
@export var castle_attack_damage: float = 12.0
@export var wall_attack_damage: float = 34.0
@export var ram_wall_damage: float = 55.0
@export var attack_interval: float = 1.65
@export var strike_windup_duration: float = 0.45
@export var ram_trigger_distance: float = 8.0
@export var ram_cooldown_sec: float = 7.2
@export var charge_windup_duration: float = 1.1
@export var charge_recovery_duration: float = 1.75
@export var royal_command_cooldown_sec: float = 17.0
@export var royal_command_cast_duration: float = 1.25
@export var max_simultaneous_reinforcements: int = 4
@export var max_total_phase2_reinforcements: int = 9
@export var stun_snowball_mass_threshold: float = 24.0
@export var hits_to_stun: int = 3
@export var stun_duration: float = 2.6
@export var stun_immunity_duration: float = 4.5
@export var hit_radius: float = 1.15
@export var hit_height: float = 2.4
@export var gravity: float = 24.0
@export var rotation_speed: float = 7.5
@export var auto_free_on_defeat: bool = false

var enemy_type: StringName = &"boss"
var state: BossState = BossState.INTRO_ROAR
var current_phase: BossPhase = BossPhase.PHASE_1_ROYAL_ASSAULT
var current_hp: float = 300.0
var remaining_crowns: int = 7
var total_reinforcements_summoned: int = 0

var _waypoints: PackedVector3Array = PackedVector3Array()
var _waypoint_index: int = 0
var _snow_grid: Node = null
var _castle_health: Node = null
var _arena_bounds: Rect2 = Rect2(-16.5, -13.5, 33.0, 27.0)
var _gameplay_active_check: Callable = Callable()
var _living_reinforcements_check: Callable = Callable()

var _visual_root: Node3D = null
var _model_root: Node3D = null
var _anim_player: AnimationPlayer = null
var _skeleton: Skeleton3D = null
var _root_bone_idx: int = -1
var _telegraph_node: Node3D = null
var _stun_halo: Node3D = null
var _contact_shadow: MeshInstance3D = null
var _strike_telegraph_ring: MeshInstance3D = null
var _crown_shatter_particles: CPUParticles3D = null

var _facing_dir: Vector3 = Vector3.FORWARD
var _charge_dir: Vector3 = Vector3.FORWARD
var _state_timer: float = 0.0
var _ram_cooldown: float = 3.6
var _ram_distance_left: float = 0.0
var _royal_command_cooldown: float = 2.5
var _attack_timer: float = 0.45
var _hit_recoil_timer: float = 0.0
var _defeat_timer: float = 0.0
var _knockback_velocity: Vector3 = Vector3.ZERO
var _seen_projectile_ids: Dictionary = {}
var _hits_since_stun: int = 0
var _stun_immunity_timer: float = 0.0
var _target_wall: SnowWall = null
var _pending_strike_is_castle: bool = false
var _emitted_crown_losses: Dictionary = {}

# Stuck recovery tracking
var _stuck_check_timer: float = 0.0
var _stuck_anchor_pos: Vector3 = Vector3.ZERO
var _stuck_strikes: int = 0
var _detour_timer: float = 0.0
var _detour_side: float = 1.0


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
	current_phase = BossPhase.PHASE_1_ROYAL_ASSAULT
	_sync_state_visuals()


func setup(
	waypoints: PackedVector3Array,
	snow_grid: Node,
	castle_health: Node,
	bounds: Rect2 = Rect2(-16.5, -13.5, 33.0, 27.0),
	gameplay_active_cb: Callable = Callable(),
	living_reinforcements_cb: Callable = Callable(),
	start_in_cinematic_intro: bool = false
) -> void:
	_waypoints = waypoints.duplicate()
	_waypoint_index = 1 if _waypoints.size() > 1 else 0
	_snow_grid = snow_grid
	_castle_health = castle_health
	_arena_bounds = bounds
	_gameplay_active_check = gameplay_active_cb
	_living_reinforcements_check = living_reinforcements_cb

	current_hp = max_hp
	remaining_crowns = 7
	current_phase = BossPhase.PHASE_1_ROYAL_ASSAULT
	total_reinforcements_summoned = 0
	_emitted_crown_losses.clear()
	_seen_projectile_ids.clear()
	_knockback_velocity = Vector3.ZERO
	_hit_recoil_timer = 0.0
	_defeat_timer = 0.0
	_ram_cooldown = 3.6
	_royal_command_cooldown = 2.0
	_attack_timer = 0.45
	_hits_since_stun = 0
	_stun_immunity_timer = 0.0
	_target_wall = null
	_pending_strike_is_castle = false
	_stuck_check_timer = 0.0
	_stuck_strikes = 0
	_detour_timer = 0.0
	_detour_side = 1.0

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

	if start_in_cinematic_intro:
		_enter_state(BossState.CINEMATIC_INTRO, 0.0)
	else:
		_enter_state(BossState.INTRO_ROAR, 1.35)
		roar_triggered.emit()
	health_changed.emit(current_hp, max_hp, remaining_crowns)


func start_battle_after_intro() -> void:
	if state == BossState.DEFEATED:
		return
	_stuck_anchor_pos = global_position if is_inside_tree() else position
	_ram_cooldown = 3.2
	_attack_timer = 0.45
	_enter_state(BossState.APPROACH, 0.0)


func play_intro_march(speed_sc: float = 0.85) -> void:
	_play_anim(ANIM_WALK, 0.12, speed_sc)


func play_intro_roar() -> void:
	_play_anim(ANIM_ROAR, 0.08, 0.92)
	roar_triggered.emit()


func set_cinematic_facing(dir: Vector3) -> void:
	var flat := Vector3(dir.x, 0.0, dir.z)
	if flat.length_squared() > 0.001:
		_facing_dir = flat.normalized()
		_snap_visual_facing()


func get_available_animations() -> PackedStringArray:
	if _anim_player == null:
		return PackedStringArray()
	return _anim_player.get_animation_list()


func get_phase() -> int:
	return int(current_phase)


func get_effective_walk_speed() -> float:
	return walk_speed * (1.20 if current_phase == BossPhase.PHASE_3_THE_LAST_CROWN else 1.0)


func get_effective_attack_interval() -> float:
	return attack_interval * (0.80 if current_phase == BossPhase.PHASE_3_THE_LAST_CROWN else 1.0)


func get_effective_ram_cooldown() -> float:
	return ram_cooldown_sec * (0.72 if current_phase == BossPhase.PHASE_3_THE_LAST_CROWN else 1.0)


func apply_snowball_impact(
	damage: float,
	impulse_dir: Vector3,
	knockback_strength: float,
	snow_mass: float,
	projectile_id: int
) -> bool:
	# No damage may occur during the Boss Intro or once defeated
	if state == BossState.DEFEATED or state == BossState.CINEMATIC_INTRO:
		return false
	if _seen_projectile_ids.has(projectile_id):
		return false
	_seen_projectile_ids[projectile_id] = true

	var dmg_mult := 1.25 if (state == BossState.STUNNED or state == BossState.CHARGE_RECOVERY) else 1.0
	var applied_dmg := maxf(0.0, damage) * dmg_mult
	current_hp = maxf(0.0, current_hp - applied_dmg)
	_hit_recoil_timer = 0.22

	var flat_dir := Vector3(impulse_dir.x, 0.0, impulse_dir.z)
	if flat_dir.length_squared() > 0.001:
		_knockback_velocity = flat_dir.normalized() * clampf(knockback_strength * 0.36, 1.2, 4.4)

	# Seven Crowns calculation: 7 equal 1/7 sections, strictly monotonic & single-fire
	var new_crowns := _compute_crowns_for_hp(current_hp)
	if new_crowns < remaining_crowns:
		var old_crowns := remaining_crowns
		remaining_crowns = new_crowns
		for c in range(old_crowns - 1, new_crowns - 1, -1):
			if not _emitted_crown_losses.has(c):
				_emitted_crown_losses[c] = true
				_trigger_crown_shatter_vfx()
				crown_lost.emit(c)

	health_changed.emit(current_hp, max_hp, remaining_crowns)

	if current_hp <= 0.001:
		current_hp = 0.0
		remaining_crowns = 0
		_enter_defeated()
		return true

	# Update boss combat phase based on HP thresholds (100-70% P1, 70-35% P2, 35-0% P3)
	_update_phase_for_hp()

	# Stagger buildup with anti-stunlock immunity window
	if state != BossState.STUNNED and _stun_immunity_timer <= 0.0:
		_hits_since_stun += 1
		if snow_mass >= stun_snowball_mass_threshold or _hits_since_stun >= hits_to_stun:
			_hits_since_stun = 0
			_enter_state(BossState.STUNNED, stun_duration)
			stunned.emit(stun_duration)

	return true


## Applies legendary Christmas Miracle damage (default 10% of max_hp) through the
## authoritative boss health system. Strictly clamps damage so the Mouse King always
## retains at least 1 HP (cannot deliver the final killing blow), preserves crown
## progression, phase transitions, health bar updates, and attack/stagger rules.
func apply_christmas_miracle_damage(damage_ratio: float = 0.10) -> float:
	if state == BossState.DEFEATED or state == BossState.CINEMATIC_INTRO:
		return 0.0

	var raw_dmg := max_hp * clampf(damage_ratio, 0.0, 1.0)
	var max_allowed := maxf(0.0, current_hp - 1.0)
	var applied_dmg := minf(raw_dmg, max_allowed)
	_hit_recoil_timer = 0.26

	if applied_dmg <= 0.0001:
		current_hp = maxf(1.0, current_hp)
		health_changed.emit(current_hp, max_hp, remaining_crowns)
		return 0.0

	current_hp = maxf(1.0, current_hp - applied_dmg)

	var new_crowns := _compute_crowns_for_hp(current_hp)
	if new_crowns < remaining_crowns:
		var old_crowns := remaining_crowns
		remaining_crowns = new_crowns
		for c in range(old_crowns - 1, new_crowns - 1, -1):
			if not _emitted_crown_losses.has(c):
				_emitted_crown_losses[c] = true
				_trigger_crown_shatter_vfx()
				crown_lost.emit(c)

	health_changed.emit(current_hp, max_hp, remaining_crowns)
	_update_phase_for_hp()
	return applied_dmg


func _compute_crowns_for_hp(hp: float) -> int:
	if hp <= 0.001:
		return 0
	var ratio := clampf(hp / maxf(1.0, max_hp), 0.0, 1.0)
	return clampi(int(ceilf(ratio * 7.0 - 0.0001)), 1, 7)


func _update_phase_for_hp() -> void:
	var ratio := current_hp / maxf(1.0, max_hp)
	var next_phase := current_phase
	if ratio <= 0.35:
		next_phase = BossPhase.PHASE_3_THE_LAST_CROWN
	elif ratio <= 0.70:
		next_phase = BossPhase.PHASE_2_ROYAL_COMMAND

	if next_phase != current_phase:
		var prev := current_phase
		current_phase = next_phase
		if next_phase == BossPhase.PHASE_2_ROYAL_COMMAND:
			_royal_command_cooldown = minf(_royal_command_cooldown, 1.5)
		elif next_phase == BossPhase.PHASE_3_THE_LAST_CROWN:
			_ram_cooldown = minf(_ram_cooldown, 2.2)
		roar_triggered.emit()
		phase_changed.emit(int(prev), int(next_phase))


func _physics_process(delta: float) -> void:
	_lock_root_horizontal_motion()
	if _stun_halo != null and _stun_halo.visible:
		_stun_halo.rotation.y += delta * 2.8

	if state == BossState.CINEMATIC_INTRO:
		_update_grounding_visuals()
		return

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
	if delta <= 0.0 or state == BossState.DEFEATED or state == BossState.CINEMATIC_INTRO:
		return

	if _hit_recoil_timer > 0.0:
		_hit_recoil_timer = maxf(0.0, _hit_recoil_timer - delta)
		if _visual_root != null:
			var frac := _hit_recoil_timer / 0.22
			_visual_root.rotation.x = -0.16 * sin(frac * PI)
			if _hit_recoil_timer <= 0.0:
				_visual_root.rotation.x = 0.0

	var horiz_vel := Vector3.ZERO
	if _knockback_velocity.length_squared() > 0.01:
		horiz_vel = _knockback_velocity
		_knockback_velocity = _knockback_velocity.move_toward(Vector3.ZERO, 22.0 * delta)

	if _ram_cooldown > 0.0:
		_ram_cooldown = maxf(0.0, _ram_cooldown - delta)
	if _stun_immunity_timer > 0.0:
		_stun_immunity_timer = maxf(0.0, _stun_immunity_timer - delta)
	if current_phase == BossPhase.PHASE_2_ROYAL_COMMAND and _royal_command_cooldown > 0.0:
		_royal_command_cooldown = maxf(0.0, _royal_command_cooldown - delta)

	match state:
		BossState.INTRO_ROAR:
			_state_timer -= delta
			if _state_timer <= 0.0:
				_enter_state(BossState.APPROACH, 0.0)
		BossState.STUNNED:
			_state_timer -= delta
			if _state_timer <= 0.0:
				_stun_immunity_timer = stun_immunity_duration
				_enter_state(BossState.APPROACH, 0.0)
		BossState.CHARGE_RECOVERY:
			_state_timer -= delta
			if _state_timer <= 0.0:
				if _target_wall != null and is_instance_valid(_target_wall) and _target_wall.is_intact():
					_enter_state(BossState.ATTACK_WALL, 0.0)
				else:
					_target_wall = null
					_enter_state(BossState.APPROACH, 0.0)
		BossState.ROYAL_COMMAND_CAST:
			_face_castle(delta)
			_state_timer -= delta
			if _state_timer <= 0.0:
				_execute_royal_command()
				_enter_state(BossState.APPROACH, 0.0)
		BossState.WINDUP:
			_face_castle(delta)
			_state_timer -= delta
			if _state_timer <= 0.0:
				_ram_distance_left = 7.4
				_charge_dir = _facing_dir
				_enter_state(BossState.RAM_CHARGE, 0.0)
		BossState.RAM_CHARGE:
			horiz_vel += _step_ram_charge(delta)
		BossState.STRIKE_WINDUP:
			_step_strike_windup(delta)
		BossState.ATTACK_WALL:
			_step_attack_wall(delta)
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


func _can_trigger_royal_command() -> bool:
	if current_phase != BossPhase.PHASE_2_ROYAL_COMMAND:
		return false
	if _royal_command_cooldown > 0.0:
		return false
	if total_reinforcements_summoned >= max_total_phase2_reinforcements:
		return false
	var alive_reinf := 0
	if _living_reinforcements_check.is_valid():
		alive_reinf = int(_living_reinforcements_check.call())
	return alive_reinf < max_simultaneous_reinforcements


func _execute_royal_command() -> void:
	_royal_command_cooldown = royal_command_cooldown_sec
	var remaining_budget := maxi(0, max_total_phase2_reinforcements - total_reinforcements_summoned)
	if remaining_budget <= 0:
		return
	var alive_reinf := int(_living_reinforcements_check.call()) if _living_reinforcements_check.is_valid() else 0
	var room := maxi(0, max_simultaneous_reinforcements - alive_reinf)
	var allowed := mini(3, mini(remaining_budget, room))
	if allowed <= 0:
		return
	var archers := 1 if allowed >= 3 else 0
	var soldiers := allowed - archers
	total_reinforcements_summoned += allowed
	royal_command_requested.emit(soldiers, archers)
	summon_requested.emit(allowed)


func _step_approach(delta: float) -> Vector3:
	var cur_pos := global_position if is_inside_tree() else position

	# Phase 2 Royal Command check
	if _can_trigger_royal_command():
		roar_triggered.emit()
		_enter_state(BossState.ROYAL_COMMAND_CAST, royal_command_cast_duration)
		return Vector3.ZERO

	if _castle_health != null and is_instance_valid(_castle_health):
		var castle_pos: Vector3 = _castle_health.get("castle_position")
		var castle_r: float = float(_castle_health.get("attack_radius"))
		var dist_castle := Vector2(cur_pos.x - castle_pos.x, cur_pos.z - castle_pos.z).length()
		var blocking_wall := _find_blocking_castle_wall(cur_pos, castle_pos)
		if dist_castle <= castle_r + hit_radius + 0.15 and blocking_wall == null:
			_attack_timer = 0.35
			_enter_state(BossState.ATTACK_CASTLE, 0.0)
			return Vector3.ZERO
		if dist_castle <= ram_trigger_distance and dist_castle > castle_r + hit_radius + 1.7 and _ram_cooldown <= 0.0:
			_ram_cooldown = get_effective_ram_cooldown()
			_enter_state(BossState.WINDUP, charge_windup_duration)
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

	# Stuck detection & recovery
	if _detour_timer > 0.0:
		_detour_timer = maxf(0.0, _detour_timer - delta)
		var lateral := Vector3(-move_dir.z * _detour_side, 0.0, move_dir.x * _detour_side)
		move_dir = (move_dir * 0.45 + lateral * 0.85).normalized()

	_stuck_check_timer += delta
	if _stuck_check_timer >= 0.85:
		_stuck_check_timer = 0.0
		var moved_xz := Vector2(cur_pos.x - _stuck_anchor_pos.x, cur_pos.z - _stuck_anchor_pos.z).length()
		_stuck_anchor_pos = cur_pos
		if moved_xz < 0.16:
			_stuck_strikes += 1
			var adj_wall := _find_near_intact_wall(cur_pos, move_dir, hit_radius + 1.25)
			if adj_wall != null:
				_stuck_strikes = 0
				_target_wall = adj_wall
				_attack_timer = 0.25
				_enter_state(BossState.ATTACK_WALL, 0.0)
				return Vector3.ZERO
			_detour_side = -_detour_side
			_detour_timer = 1.1
			if _stuck_strikes >= 2 and _waypoint_index < _waypoints.size() - 1:
				_waypoint_index += 1
			if _stuck_strikes >= 3 and is_inside_tree():
				var to_center := Vector3(-cur_pos.x, 0.0, -cur_pos.z)
				if to_center.length_squared() > 0.01:
					global_position += to_center.normalized() * 0.5
					_stuck_anchor_pos = global_position
				_stuck_strikes = 0
		elif moved_xz >= 0.25:
			_stuck_strikes = 0

	var near_wall := _find_near_intact_wall(cur_pos, move_dir, hit_radius + 0.55)
	if near_wall != null:
		_target_wall = near_wall
		_attack_timer = 0.25
		_enter_state(BossState.ATTACK_WALL, 0.0)
		return Vector3.ZERO

	_facing_dir = _facing_dir.slerp(move_dir, clampf(rotation_speed * delta, 0.0, 1.0))
	_facing_dir.y = 0.0
	if _facing_dir.length_squared() > 0.001:
		_facing_dir = _facing_dir.normalized()
	_smooth_visual_facing(delta)

	var speed_mult := 1.0
	if _snow_grid != null and is_instance_valid(_snow_grid) and _snow_grid.has_method("get_surface_speed_multiplier"):
		var raw_mult := float(_snow_grid.call("get_surface_speed_multiplier", cur_pos))
		speed_mult = lerpf(1.0, raw_mult, 0.65)

	var eff_speed := get_effective_walk_speed() * speed_mult
	_play_anim(ANIM_WALK, 0.14, clampf(eff_speed / 1.9, 0.55, 1.65))
	return move_dir * eff_speed


func _step_ram_charge(delta: float) -> Vector3:
	var cur_pos := global_position if is_inside_tree() else position
	var spd := ram_speed * (1.15 if current_phase == BossPhase.PHASE_3_THE_LAST_CROWN else 1.0)
	var step_dist := spd * delta
	_ram_distance_left -= step_dist

	# Ramming into an intact defensive snow wall deals siege damage and triggers recovery window
	var hit_wall := _find_near_intact_wall(cur_pos, _charge_dir, hit_radius + 0.45)
	if hit_wall != null:
		hit_wall.take_damage(ram_wall_damage)
		attacked_wall.emit(self, hit_wall, ram_wall_damage)
		_play_anim(ANIM_SLASH, 0.06, 1.15)
		_attack_timer = get_effective_attack_interval()
		_target_wall = hit_wall if (is_instance_valid(hit_wall) and hit_wall.is_intact()) else null
		_enter_state(BossState.CHARGE_RECOVERY, charge_recovery_duration)
		return Vector3.ZERO

	if _castle_health != null and is_instance_valid(_castle_health):
		var castle_pos: Vector3 = _castle_health.get("castle_position")
		var castle_r: float = float(_castle_health.get("attack_radius"))
		var dist_castle := Vector2(cur_pos.x - castle_pos.x, cur_pos.z - castle_pos.z).length()
		if dist_castle <= castle_r + hit_radius + 0.25 and _find_blocking_castle_wall(cur_pos, castle_pos) == null:
			var charge_dmg := castle_attack_damage * 1.35
			_castle_health.call("take_damage", charge_dmg)
			attacked_castle.emit(self, charge_dmg)
			_play_anim(ANIM_SLASH, 0.06, 1.15)
			_attack_timer = get_effective_attack_interval()
			_target_wall = null
			_enter_state(BossState.CHARGE_RECOVERY, charge_recovery_duration * 0.85)
			return Vector3.ZERO

	if _ram_distance_left <= 0.0:
		_target_wall = null
		_enter_state(BossState.CHARGE_RECOVERY, charge_recovery_duration * 0.75)
		return Vector3.ZERO

	return _charge_dir * spd


func _step_strike_windup(delta: float) -> void:
	if _pending_strike_is_castle:
		_face_castle(delta)
	elif _target_wall != null and is_instance_valid(_target_wall) and _target_wall.is_intact():
		var cur_pos := global_position if is_inside_tree() else position
		var closest := _target_wall.get_closest_point_xz(cur_pos)
		var d := Vector3(closest.x - cur_pos.x, 0.0, closest.z - cur_pos.z)
		if d.length_squared() > 0.001:
			_facing_dir = _facing_dir.slerp(d.normalized(), clampf(rotation_speed * delta, 0.0, 1.0)).normalized()
			_smooth_visual_facing(delta)

	_state_timer -= delta
	if _state_timer > 0.0:
		return

	# Resolve Royal Strike impact cleanly once
	if _pending_strike_is_castle:
		if _castle_health != null and is_instance_valid(_castle_health):
			var cur_pos := global_position if is_inside_tree() else position
			var castle_pos: Vector3 = _castle_health.get("castle_position")
			if _find_blocking_castle_wall(cur_pos, castle_pos) == null:
				_castle_health.call("take_damage", castle_attack_damage)
				attacked_castle.emit(self, castle_attack_damage)
		_attack_timer = maxf(0.45, get_effective_attack_interval() - strike_windup_duration)
		_enter_state(BossState.ATTACK_CASTLE, 0.0)
	else:
		if _target_wall != null and is_instance_valid(_target_wall) and _target_wall.is_intact():
			_target_wall.take_damage(wall_attack_damage)
			attacked_wall.emit(self, _target_wall, wall_attack_damage)
		_attack_timer = maxf(0.45, get_effective_attack_interval() * 0.9 - strike_windup_duration)
		if _target_wall != null and is_instance_valid(_target_wall) and _target_wall.is_intact():
			_enter_state(BossState.ATTACK_WALL, 0.0)
		else:
			_target_wall = null
			_enter_state(BossState.APPROACH, 0.0)


func _step_attack_wall(delta: float) -> void:
	if _can_trigger_royal_command():
		roar_triggered.emit()
		_enter_state(BossState.ROYAL_COMMAND_CAST, royal_command_cast_duration)
		return
	if _target_wall == null or not is_instance_valid(_target_wall) or not _target_wall.is_intact():
		_target_wall = null
		_enter_state(BossState.APPROACH, 0.0)
		return
	var cur_pos := global_position if is_inside_tree() else position
	if _target_wall.get_distance_to_surface_xz(cur_pos) > hit_radius + 1.15:
		_target_wall = null
		_enter_state(BossState.APPROACH, 0.0)
		return
	var closest := _target_wall.get_closest_point_xz(cur_pos)
	var d := Vector3(closest.x - cur_pos.x, 0.0, closest.z - cur_pos.z)
	if d.length_squared() > 0.001:
		_facing_dir = _facing_dir.slerp(d.normalized(), clampf(rotation_speed * delta, 0.0, 1.0)).normalized()
		_smooth_visual_facing(delta)

	_attack_timer -= delta
	if _attack_timer <= 0.0:
		_pending_strike_is_castle = false
		_enter_state(BossState.STRIKE_WINDUP, strike_windup_duration)


func _step_attack_castle(delta: float) -> void:
	if _can_trigger_royal_command():
		roar_triggered.emit()
		_enter_state(BossState.ROYAL_COMMAND_CAST, royal_command_cast_duration)
		return
	if _castle_health == null or not is_instance_valid(_castle_health):
		return
	var cur_pos := global_position if is_inside_tree() else position
	var castle_pos: Vector3 = _castle_health.get("castle_position")
	var blocking_wall := _find_blocking_castle_wall(cur_pos, castle_pos)
	if blocking_wall != null:
		_target_wall = blocking_wall
		_enter_state(BossState.ATTACK_WALL, 0.0)
		return
	var castle_r: float = float(_castle_health.get("attack_radius"))
	var dist_castle := Vector2(cur_pos.x - castle_pos.x, cur_pos.z - castle_pos.z).length()
	if dist_castle > castle_r + hit_radius + 0.75:
		_enter_state(BossState.APPROACH, 0.0)
		return

	_face_castle(delta)
	_attack_timer -= delta
	if _attack_timer <= 0.0:
		_pending_strike_is_castle = true
		_enter_state(BossState.STRIKE_WINDUP, strike_windup_duration)


func _find_blocking_castle_wall(from_pos: Vector3, to_pos: Vector3) -> SnowWall:
	if not is_inside_tree():
		return null
	for node in get_tree().get_nodes_in_group(&"castle_snow_walls"):
		if node is SnowWall:
			var w := node as SnowWall
			if w.is_intact() and w.segment_intersects_xz(from_pos, to_pos, 0.12):
				return w
	return null


func _find_near_intact_wall(cur_pos: Vector3, dir: Vector3, engage_range: float) -> SnowWall:
	if not is_inside_tree():
		return null
	var best: SnowWall = null
	var best_d := INF
	for node in get_tree().get_nodes_in_group(&"castle_snow_walls"):
		if not (node is SnowWall):
			continue
		var w := node as SnowWall
		if not w.is_intact():
			continue
		var sd := w.get_distance_to_surface_xz(cur_pos)
		if sd > engage_range:
			continue
		var closest := w.get_closest_point_xz(cur_pos)
		var to_w := Vector3(closest.x - cur_pos.x, 0.0, closest.z - cur_pos.z)
		if to_w.length_squared() < 0.04 or to_w.normalized().dot(dir) > 0.2:
			if sd < best_d:
				best_d = sd
				best = w
	return best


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
	var dur := 0.85 if auto_free_on_defeat else 2.2
	var frac := clampf(_defeat_timer / dur, 0.0, 1.0)
	var ease_f := frac * frac * (3.0 - 2.0 * frac)
	if _visual_root != null:
		_visual_root.rotation.x = lerpf(0.0, -PI * 0.48, ease_f)
		_visual_root.position.y = lerpf(0.0, 0.28, ease_f)
		if auto_free_on_defeat:
			_visual_root.scale = Vector3.ONE * lerpf(1.0, 0.25, frac * frac)
	if auto_free_on_defeat and _defeat_timer >= 0.92:
		queue_free()


func _sync_state_visuals() -> void:
	if _telegraph_node != null:
		_telegraph_node.visible = (state == BossState.WINDUP)
	if _strike_telegraph_ring != null:
		_strike_telegraph_ring.visible = (state == BossState.STRIKE_WINDUP)
	if _stun_halo != null:
		_stun_halo.visible = (state == BossState.STUNNED or state == BossState.CHARGE_RECOVERY)
	if _contact_shadow != null:
		_contact_shadow.visible = (state != BossState.DEFEATED)

	match state:
		BossState.CINEMATIC_INTRO:
			pass
		BossState.INTRO_ROAR:
			_play_anim(ANIM_ROAR, 0.08, 0.95)
		BossState.APPROACH:
			_play_anim(ANIM_WALK, 0.14, 1.0)
		BossState.WINDUP:
			_play_anim(ANIM_ROAR, 0.08, 1.35)
		BossState.RAM_CHARGE:
			_play_anim(ANIM_RAM, 0.06, 1.25)
		BossState.CHARGE_RECOVERY:
			if _anim_player != null:
				_anim_player.pause()
		BossState.STRIKE_WINDUP:
			_play_anim(ANIM_SLASH, 0.06, 0.95)
		BossState.ROYAL_COMMAND_CAST:
			_play_anim(ANIM_ROAR, 0.08, 1.05)
		BossState.ATTACK_WALL:
			_play_anim(ANIM_WALK, 0.14, 0.45)
		BossState.ATTACK_CASTLE:
			_play_anim(ANIM_WALK, 0.14, 0.45)
		BossState.STUNNED:
			if _anim_player != null:
				_anim_player.pause()
		BossState.DEFEATED:
			if _anim_player != null:
				_anim_player.stop()


func _trigger_crown_shatter_vfx() -> void:
	if _crown_shatter_particles != null:
		_crown_shatter_particles.restart()
		_crown_shatter_particles.emitting = true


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
	if _strike_telegraph_ring == null and _visual_root != null:
		var torus := TorusMesh.new()
		torus.inner_radius = 1.25
		torus.outer_radius = 1.48
		torus.rings = 24
		torus.ring_segments = 6
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(1.0, 0.28, 0.18, 0.78)
		torus.material = mat
		_strike_telegraph_ring = MeshInstance3D.new()
		_strike_telegraph_ring.name = "StrikeTelegraphRing"
		_strike_telegraph_ring.mesh = torus
		_strike_telegraph_ring.position = Vector3(0.0, 0.14, -0.55)
		_strike_telegraph_ring.visible = false
		_strike_telegraph_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_visual_root.add_child(_strike_telegraph_ring)
	if _crown_shatter_particles == null:
		var spark := BoxMesh.new()
		spark.size = Vector3(0.11, 0.11, 0.11)
		var smat := StandardMaterial3D.new()
		smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		smat.albedo_color = Color(1.0, 0.84, 0.32, 1.0)
		spark.material = smat
		_crown_shatter_particles = CPUParticles3D.new()
		_crown_shatter_particles.name = "CrownShatterParticles"
		_crown_shatter_particles.one_shot = true
		_crown_shatter_particles.explosiveness = 0.92
		_crown_shatter_particles.emitting = false
		_crown_shatter_particles.amount = 18
		_crown_shatter_particles.lifetime = 0.75
		_crown_shatter_particles.mesh = spark
		_crown_shatter_particles.direction = Vector3(0.0, 1.0, 0.0)
		_crown_shatter_particles.spread = 85.0
		_crown_shatter_particles.gravity = Vector3(0.0, -7.5, 0.0)
		_crown_shatter_particles.initial_velocity_min = 2.4
		_crown_shatter_particles.initial_velocity_max = 5.2
		_crown_shatter_particles.position = Vector3(0.0, 2.55, 0.0)
		add_child(_crown_shatter_particles)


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
