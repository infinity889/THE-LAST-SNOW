class_name BossController
extends Node3D

const GameConfigScript := preload("res://scripts/data/game_config.gd")
const DamageableScript := preload("res://scripts/core/damageable.gd")
const SnowGridScript := preload("res://scripts/snow/snow_grid.gd")
const VisualPolish := preload("res://scripts/visuals/visual_polish_helper.gd")

const ANIM_WALK := &"Walk"
const ANIM_RAM := &"Ram"
const ANIM_SLASH := &"SwordSlash"
const ANIM_ROAR := &"RageRoar"

enum BossState {
	IDLE,
	INTRO,
	APPROACH,
	WINDUP,
	CHARGE,
	STUNNED,
	RECOVERING,
	DEFEATED,
}

const TOTAL_CROWNS := 7
const CROWN_DROPS_PER_CYCLE: Array[int] = [3, 2, 2]
const STUN_MIN_SNOWBALL_MASS := 20.0
const STUN_DURATION_SNOWBALL := 3.2
const STUN_DURATION_ICE_WALL := 3.5
const RECOVER_DURATION := 1.2
const CHARGE_RANGE := 6.6
const CHARGE_SPEED_BASE := 6.5
const CHARGE_SPEED_PHASE3 := 7.6
const APPROACH_SPEED := 2.0
const WALL_CHARGE_DAMAGE := 20.0

signal state_changed(new_state: BossState)
signal crowns_changed(remaining: int, dropped_now: int)
signal phase_changed(phase_index: int)
signal summon_requested(count: int)
signal defeated()

var hit_radius: float = 1.15
var remaining_crowns: int = TOTAL_CROWNS
var state: BossState = BossState.IDLE

var _snow_grid: Node = null
var _base: Node3D = null
var _game_manager: Node = null
var _game_config: Resource = null

var _cycle_index: int = 0
var _current_phase: int = 1
var _facing_dir: Vector3 = Vector3.FORWARD
var _charge_dir: Vector3 = Vector3.FORWARD
var _charge_distance_left: float = 0.0
var _charge_slipped_on_ice: bool = false
var _state_timer: float = 0.0
var _approach_cooldown: float = 0.8
var _seen_projectile_ids: Dictionary = {}
var _defeat_emitted: bool = false
var _anim_time: float = 0.0

var _visuals: Node3D = null
var _model_root: Node3D = null
var _anim_player: AnimationPlayer = null
var _skeleton: Skeleton3D = null
var _root_bone_idx: int = -1
var _contact_shadow: MeshInstance3D = null
var _heads_root: Node3D = null
var _crown_nodes: Array[Node3D] = []
var _head_nodes: Array[Node3D] = []
var _telegraph_node: Node3D = null
var _stun_halo: Node3D = null


func _ready() -> void:
	add_to_group(DamageableScript.GROUP_DAMAGEABLE)
	add_to_group(&"boss")
	_visuals = get_node_or_null("Visuals")
	_model_root = get_node_or_null("Visuals/RatKingModel") as Node3D
	_heads_root = get_node_or_null("Visuals/Heads")
	_telegraph_node = get_node_or_null("Visuals/ChargeTelegraph")
	_stun_halo = get_node_or_null("StunHalo")
	_resolve_model_components()
	_build_grounding_visuals()
	_ensure_seven_heads()
	_sync_crown_visuals()
	_sync_state_visuals()


func setup(
	snow_grid: Node,
	base: Node3D,
	game_manager: Node,
	game_cfg: Resource = null
) -> void:
	_snow_grid = snow_grid
	_base = base
	_game_manager = game_manager
	_game_config = game_cfg if game_cfg != null else GameConfigScript.new()

	remaining_crowns = TOTAL_CROWNS
	_cycle_index = 0
	_current_phase = 1
	_charge_distance_left = 0.0
	_charge_slipped_on_ice = false
	_state_timer = 0.0
	_approach_cooldown = 0.5
	_seen_projectile_ids.clear()
	_defeat_emitted = false
	state = BossState.INTRO

	if not is_in_group(DamageableScript.GROUP_DAMAGEABLE):
		add_to_group(DamageableScript.GROUP_DAMAGEABLE)
	if not is_in_group(&"boss"):
		add_to_group(&"boss")

	_ensure_seven_heads()
	_face_base()
	_sync_crown_visuals()
	_sync_state_visuals()


func begin_fight() -> void:
	if state == BossState.DEFEATED:
		return
	_approach_cooldown = 0.45
	_set_state(BossState.APPROACH)


func get_phase() -> int:
	if remaining_crowns >= 5:
		return 1
	if remaining_crowns >= 3:
		return 2
	return 3


func get_available_animations() -> PackedStringArray:
	if _anim_player == null:
		return PackedStringArray()
	return _anim_player.get_animation_list()


func _physics_process(delta: float) -> void:
	_anim_time += delta
	_animate_heads()
	_lock_root_horizontal_motion()
	if _stun_halo != null and _stun_halo.visible:
		_stun_halo.rotation.y += delta * 2.8
	if _game_manager != null and not bool(_game_manager.call("is_gameplay_active")):
		return
	step_boss(delta)


func step_boss(delta: float) -> void:
	if delta <= 0.0 or state in [BossState.IDLE, BossState.INTRO, BossState.DEFEATED]:
		return

	match state:
		BossState.STUNNED:
			_state_timer -= delta
			if _state_timer <= 0.0:
				_state_timer = 0.0
				_approach_cooldown = 0.6
				_set_state(BossState.APPROACH)
		BossState.RECOVERING:
			_state_timer -= delta
			if _state_timer <= 0.0:
				_state_timer = 0.0
				_approach_cooldown = 0.65
				_set_state(BossState.APPROACH)
		BossState.WINDUP:
			_face_base()
			_state_timer -= delta
			if _state_timer <= 0.0:
				_start_charge()
		BossState.CHARGE:
			_step_charge(delta)
		BossState.APPROACH:
			_step_approach(delta)


func apply_snowball_hit(
	_damage: float,
	_impulse_dir: Vector3,
	projectile_mass: float,
	projectile_id: int
) -> bool:
	if state in [BossState.IDLE, BossState.INTRO, BossState.DEFEATED]:
		return false
	if _seen_projectile_ids.has(projectile_id):
		return false
	_seen_projectile_ids[projectile_id] = true

	if state in [BossState.STUNNED, BossState.RECOVERING]:
		return true

	if projectile_mass >= STUN_MIN_SNOWBALL_MASS:
		_enter_stun(STUN_DURATION_SNOWBALL)
	return true


func apply_sword_hit(_damage: float) -> bool:
	if state != BossState.STUNNED or remaining_crowns <= 0:
		return false

	var drop_count := mini(remaining_crowns, CROWN_DROPS_PER_CYCLE[_cycle_index])
	_cycle_index = mini(_cycle_index + 1, CROWN_DROPS_PER_CYCLE.size() - 1)
	remaining_crowns = maxi(0, remaining_crowns - drop_count)
	_sync_crown_visuals()
	crowns_changed.emit(remaining_crowns, drop_count)

	if remaining_crowns <= 0:
		_finish_defeat()
		return true

	var new_phase := get_phase()
	if new_phase != _current_phase:
		_current_phase = new_phase
		phase_changed.emit(_current_phase)
		if _current_phase == 2:
			summon_requested.emit(3)

	_enter_recovering()
	return true


func _step_approach(delta: float) -> void:
	_face_base()
	var cur_pos := _get_world_pos()
	var base_pos := _get_base_pos()
	var to_base := Vector3(base_pos.x - cur_pos.x, 0.0, base_pos.z - cur_pos.z)
	var dist := to_base.length()

	if _approach_cooldown > 0.0:
		_approach_cooldown -= delta

	if dist > CHARGE_RANGE:
		var speed_mod := 1.0
		if _snow_grid != null and is_instance_valid(_snow_grid):
			var raw_mod := float(_snow_grid.call("get_speed_modifier_at", cur_pos))
			speed_mod = lerpf(1.0, raw_mod, 0.65)
		var dir := to_base / dist
		var step := APPROACH_SPEED * speed_mod * delta
		_set_world_pos(_clamp_to_arena(cur_pos + dir * step))
		return

	if _approach_cooldown <= 0.0:
		_charge_dir = to_base.normalized() if dist > 0.001 else Vector3.FORWARD
		_state_timer = 0.7 if get_phase() == 3 else 1.0
		_set_state(BossState.WINDUP)


func _start_charge() -> void:
	_charge_distance_left = CHARGE_RANGE + 0.8
	_charge_slipped_on_ice = false
	_set_state(BossState.CHARGE)


func _step_charge(delta: float) -> void:
	var cur_pos := _get_world_pos()
	if _snow_grid != null and is_instance_valid(_snow_grid):
		if int(_snow_grid.call("get_surface_at", cur_pos)) == SnowGridScript.SurfaceType.ICE:
			_charge_slipped_on_ice = true

	var spd := CHARGE_SPEED_PHASE3 if get_phase() == 3 else CHARGE_SPEED_BASE
	var step := spd * delta
	var next_pos := cur_pos + _charge_dir * step
	_charge_distance_left -= step

	if _snow_grid != null and is_instance_valid(_snow_grid):
		if int(_snow_grid.call("get_surface_at", next_pos)) == SnowGridScript.SurfaceType.ICE:
			_charge_slipped_on_ice = true

	# Check SnowWall collision during charge
	var hit_wall := _find_hit_wall(next_pos)
	if hit_wall != null:
		hit_wall.call("take_damage", WALL_CHARGE_DAMAGE)
		var wpos := _node_world_pos(hit_wall)
		var away := Vector3(cur_pos.x - wpos.x, 0.0, cur_pos.z - wpos.z)
		if away.length_squared() > 0.0001:
			_set_world_pos(_clamp_to_arena(wpos + away.normalized() * (1.25 + hit_radius)))
		if _charge_slipped_on_ice:
			_enter_stun(STUN_DURATION_ICE_WALL)
		else:
			_approach_cooldown = 1.0
			_set_state(BossState.APPROACH)
		return

	# Check CastleBase impact
	if _base != null and is_instance_valid(_base):
		var base_pos := _get_base_pos()
		var base_rad := float(_base.get("attack_radius")) if _base.get("attack_radius") != null else 1.9
		if _flat_dist(next_pos, base_pos) <= base_rad + hit_radius:
			var dmg := 12.0 + float(get_phase() - 1) * 4.0 # 12 / 16 / 20
			_base.call("take_damage", dmg)
			_play_anim(ANIM_SLASH, 0.06, 1.15)
			# Recoil back to charge distance for next cycle
			var back_dir := (cur_pos - base_pos)
			back_dir.y = 0.0
			var recoil_dir := back_dir.normalized() if back_dir.length_squared() > 0.001 else Vector3.BACK
			_set_world_pos(_clamp_to_arena(base_pos + recoil_dir * 5.2))
			_approach_cooldown = 1.1
			_set_state(BossState.APPROACH)
			return

	# Check arena wall hit while slipping on ice -> STUN!
	var clamped := _clamp_to_arena(next_pos)
	if clamped.distance_to(next_pos) > 0.01:
		_set_world_pos(clamped)
		if _charge_slipped_on_ice:
			_enter_stun(STUN_DURATION_ICE_WALL)
		else:
			_approach_cooldown = 0.9
			_set_state(BossState.APPROACH)
		return

	_set_world_pos(next_pos)
	if _charge_distance_left <= 0.0:
		_approach_cooldown = 0.85
		_set_state(BossState.APPROACH)


func _find_hit_wall(pos: Vector3) -> Node3D:
	if not is_inside_tree():
		return null
	var hit_rad := 1.1 + hit_radius
	for node in get_tree().get_nodes_in_group(&"snow_walls"):
		if not is_instance_valid(node) or not (node is Node3D):
			continue
		if node.has_method("is_destroyed") and bool(node.call("is_destroyed")):
			continue
		if _flat_dist(pos, _node_world_pos(node as Node3D)) <= hit_rad:
			return node as Node3D
	return null


func _enter_stun(duration: float) -> void:
	_state_timer = duration
	_charge_slipped_on_ice = false
	_set_state(BossState.STUNNED)


func _enter_recovering() -> void:
	_state_timer = RECOVER_DURATION
	_set_state(BossState.RECOVERING)


func _finish_defeat() -> void:
	if _defeat_emitted:
		return
	_defeat_emitted = true
	_set_state(BossState.DEFEATED)
	remove_from_group(DamageableScript.GROUP_DAMAGEABLE)
	defeated.emit()


func _set_state(new_state: BossState) -> void:
	if state == new_state:
		return
	state = new_state
	_sync_state_visuals()
	state_changed.emit(new_state)


func _sync_state_visuals() -> void:
	if _telegraph_node != null:
		_telegraph_node.visible = (state == BossState.WINDUP)
	if _stun_halo != null:
		_stun_halo.visible = (state == BossState.STUNNED)
	if _visuals != null and state != BossState.DEFEATED:
		_visuals.rotation.x = 0.0
	if _contact_shadow != null:
		_contact_shadow.visible = (state != BossState.DEFEATED)

	match state:
		BossState.INTRO:
			_play_anim(ANIM_ROAR, 0.1, 0.9)
		BossState.APPROACH:
			_play_anim(ANIM_WALK, 0.14, 1.0)
		BossState.WINDUP:
			_play_anim(ANIM_ROAR, 0.08, 1.35)
		BossState.CHARGE:
			_play_anim(ANIM_RAM, 0.06, 1.25)
		BossState.STUNNED:
			if _anim_player != null:
				_anim_player.pause()
		BossState.RECOVERING:
			_play_anim(ANIM_ROAR, 0.1, 1.15)
		BossState.DEFEATED:
			if _anim_player != null:
				_anim_player.stop()
			if _visuals != null:
				_visuals.rotation.x = -PI * 0.45


func _resolve_model_components() -> void:
	if _model_root == null:
		return
	_anim_player = _model_root.find_child("AnimationPlayer", true, false) as AnimationPlayer
	_skeleton = _model_root.find_child("Skeleton3D", true, false) as Skeleton3D
	if _skeleton != null:
		_root_bone_idx = _skeleton.find_bone("Root")
	if _anim_player != null and _anim_player.has_animation(ANIM_WALK):
		var walk_anim := _anim_player.get_animation(ANIM_WALK)
		if walk_anim != null:
			walk_anim.loop_mode = Animation.LOOP_LINEAR
	VisualPolish.polish_character_materials(_model_root, 0.34, 0.30, Color(1.04, 1.02, 1.04, 1.0))


func _build_grounding_visuals() -> void:
	if _contact_shadow == null:
		_contact_shadow = VisualPolish.create_contact_shadow(1.55, 0.58, Color(0.04, 0.035, 0.06, 1.0), "BossContactShadow")
		_contact_shadow.position.y = 0.02
		add_child(_contact_shadow)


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


func _sync_crown_visuals() -> void:
	for i in range(_crown_nodes.size()):
		if is_instance_valid(_crown_nodes[i]):
			_crown_nodes[i].visible = (i < remaining_crowns)


func _ensure_seven_heads() -> void:
	if _heads_root == null or not _head_nodes.is_empty():
		return

	var fur_mat := StandardMaterial3D.new()
	fur_mat.albedo_color = Color(0.2, 0.19, 0.25, 1.0)
	fur_mat.roughness = 0.78

	var ear_mat := StandardMaterial3D.new()
	ear_mat.albedo_color = Color(0.72, 0.44, 0.48, 1.0)
	ear_mat.roughness = 0.72

	var gold_mat := StandardMaterial3D.new()
	gold_mat.albedo_color = GameConfigScript.COLOR_GOLD
	gold_mat.metallic = 0.65
	gold_mat.roughness = 0.28
	gold_mat.emission_enabled = true
	gold_mat.emission = GameConfigScript.COLOR_GOLD
	gold_mat.emission_energy_multiplier = 0.25

	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.28
	head_mesh.height = 0.48

	var snout_mesh := CylinderMesh.new()
	snout_mesh.top_radius = 0.03
	snout_mesh.bottom_radius = 0.14
	snout_mesh.height = 0.26

	var ear_mesh := CylinderMesh.new()
	ear_mesh.top_radius = 0.12
	ear_mesh.bottom_radius = 0.12
	ear_mesh.height = 0.05

	var crown_mesh := CylinderMesh.new()
	crown_mesh.top_radius = 0.22
	crown_mesh.bottom_radius = 0.16
	crown_mesh.height = 0.22

	for i in range(TOTAL_CROWNS):
		var frac := float(i) / float(TOTAL_CROWNS - 1) # 0..1
		var angle := lerpf(-1.05, 1.05, frac)
		var arc_r := 0.85
		var hx := sin(angle) * arc_r
		var hz := -cos(angle) * 0.45 - 0.1
		var hy := 1.48 + (1.0 - absf(frac - 0.5) * 2.0) * 0.34

		var head_pivot := Node3D.new()
		head_pivot.name = "Head_%d" % i
		head_pivot.position = Vector3(hx, hy, hz)
		head_pivot.rotation.y = -angle * 0.65
		_heads_root.add_child(head_pivot)
		_head_nodes.append(head_pivot)

		var skull := MeshInstance3D.new()
		skull.mesh = head_mesh
		skull.material_override = fur_mat
		head_pivot.add_child(skull)

		var snout := MeshInstance3D.new()
		snout.mesh = snout_mesh
		snout.material_override = fur_mat
		snout.position = Vector3(0.0, -0.02, -0.28)
		snout.rotation_degrees.x = 90.0
		head_pivot.add_child(snout)

		for side in [-1.0, 1.0]:
			var ear := MeshInstance3D.new()
			ear.mesh = ear_mesh
			ear.material_override = ear_mat
			ear.position = Vector3(side * 0.18, 0.2, -0.05)
			ear.rotation_degrees.x = 90.0
			head_pivot.add_child(ear)

		var crown := MeshInstance3D.new()
		crown.name = "Crown_%d" % i
		crown.mesh = crown_mesh
		crown.material_override = gold_mat
		crown.position = Vector3(0.0, 0.34, 0.0)
		head_pivot.add_child(crown)
		_crown_nodes.append(crown)


func _animate_heads() -> void:
	for i in range(_head_nodes.size()):
		if is_instance_valid(_head_nodes[i]):
			var bob := sin(_anim_time * 3.5 + float(i) * 0.9) * 0.08
			_head_nodes[i].rotation.x = bob


func _face_base() -> void:
	var cur := _get_world_pos()
	var bpos := _get_base_pos()
	var d := Vector3(bpos.x - cur.x, 0.0, bpos.z - cur.z)
	if d.length_squared() > 0.0001:
		_facing_dir = d.normalized()
		if _visuals != null:
			_visuals.rotation.y = atan2(-_facing_dir.x, -_facing_dir.z)


func _get_base_pos() -> Vector3:
	if _base != null and is_instance_valid(_base):
		return _node_world_pos(_base)
	return Vector3.ZERO


func _clamp_to_arena(pos: Vector3) -> Vector3:
	var arena_size := Vector2(24.0, 18.0)
	if _game_config != null:
		arena_size = _game_config.get("arena_size")
	var hx := arena_size.x * 0.5 - 1.1
	var hz := arena_size.y * 0.5 - 1.1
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
