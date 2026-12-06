class_name FPViewModelController
extends Node3D

## Dedicated First-Person ViewModel controller for the miniature wooden Nutcracker.
## Cleanly separates transform layers so no two systems ever overwrite the same transform:
##   ViewModelRoot (self)  -> visibility + obstacle-aware wall retraction
##     SwayPivot           -> mouse look sway (visual only, zero aim latency)
##       BobPivot          -> velocity-driven wooden-soldier step bobbing
##         AnimationPivot  -> subtle idle & action global offset
##           LeftArmRoot   -> left arm pose + articulated thumb/fingers
##           RightArmRoot  -> right arm pose + articulated thumb/fingers + SnowballHoldPoint -> SnowballVisual
##     AnimationPlayer     -> lightweight animation state synchronization

const FPArmBuilder := preload("res://scripts/player/fp_arm_mesh_builder.gd")
const VisualPolish := preload("res://scripts/visuals/visual_polish_helper.gd")

enum ViewModelState {
	DISABLED,
	EMPTY_IDLE,
	HOLD_IDLE,
	WALK,
	RUN,
	PICKUP,
	FORM_SNOWBALL,
	AIM,
	THROW,
	REPAIR,
	RECOVER,
}

signal state_changed(prev_state: ViewModelState, new_state: ViewModelState)
signal audio_cue(cue_name: StringName)

@export_group("Sway")
@export var sway_pos_sensitivity: float = 0.00018
@export var sway_rot_sensitivity: float = 0.00085
@export var sway_max_pos: float = 0.020
@export var sway_max_rot_deg: float = 4.2
@export var sway_smooth_speed: float = 11.0

@export_group("Bobbing")
@export var bob_vertical_amp: float = 0.0085
@export var bob_horizontal_amp: float = 0.0075
@export var bob_roll_deg: float = 1.45
@export var bob_pitch_deg: float = 0.95
@export var bob_aim_scale: float = 0.28

@export_group("Obstacle Retraction")
@export var retract_probe_distance: float = 0.78
@export var retract_min_distance: float = 0.42
@export var retract_max_z: float = 0.105
@export var retract_max_y: float = -0.042
@export var retract_smooth_speed: float = 14.0

const PICKUP_DURATION := 0.17
const FORM_DURATION := 0.22
const THROW_DURATION := 0.28
const REPAIR_DURATION := 0.45
const RECOVER_DURATION := 0.18
const THROW_RELEASE_FRAC := 0.12  # ~34ms visual release window right as projectile exits hand
const REPAIR_ATTACH_FRAC := 0.48  # snowball visibly presses onto damaged wall halfway through gesture

const HELD_SNOWBALL_RADIUS := 0.038

# Base camera-relative arm framing (keeps hands cleanly in lower 20-30% of screen, center unobstructed)
# Right hand: dominant holding & throwing hand
# - Empty: relaxed inward palm angle (thumb up, naturally curled wooden-soldier fingers)
# - Holding: forearm angled inward (+40 deg yaw) so camera clearly sees ALL 4 curved fingers & thumb gripping the snowball!
const RIGHT_EMPTY_POS := Vector3(0.210, -0.212, -0.340)
const RIGHT_EMPTY_ROT := Vector3(6.0, 24.0, 96.0)

const RIGHT_HOLD_POS := Vector3(0.184, -0.168, -0.340)
const RIGHT_HOLD_ROT := Vector3(16.0, 38.0, 42.0)

const RIGHT_AIM_POS := Vector3(0.214, -0.138, -0.276)
const RIGHT_AIM_ROT := Vector3(30.0, 26.0, 52.0)

# Left hand: relaxed & lower on the left side (moves into view during snow pickup / formation)
const LEFT_RELAX_POS := Vector3(-0.236, -0.240, -0.356)
const LEFT_RELAX_ROT := Vector3(5.0, -26.0, -100.0)

const LEFT_AIM_POS := Vector3(-0.208, -0.204, -0.344)
const LEFT_AIM_ROT := Vector3(12.0, -22.0, -82.0)

var current_state: ViewModelState = ViewModelState.DISABLED

var _sway_pivot: Node3D = null
var _bob_pivot: Node3D = null
var _anim_pivot: Node3D = null
var _left_arm_root: Node3D = null
var _right_arm_root: Node3D = null
var _left_rig: Dictionary = {}
var _right_rig: Dictionary = {}
var _snowball_hold_point: Marker3D = null
var _snowball_visual: MeshInstance3D = null
var _fill_light: OmniLight3D = null
var _anim_player: AnimationPlayer = null
var _pickup_particles: CPUParticles3D = null
var _throw_particles: CPUParticles3D = null

var _enabled: bool = false
var _snowball_count: int = 0
var _unlimited_ammo: bool = false
var _is_aiming: bool = false
var _normal_snowball_mat: Material = null
var _magical_snowball_mat: StandardMaterial3D = null
var _aim_blend: float = 0.0
var _idle_time: float = 0.0
var _bob_phase: float = 0.0
var _bob_strength: float = 0.0

var _sway_target_pos: Vector3 = Vector3.ZERO
var _sway_target_rot: Vector3 = Vector3.ZERO
var _sway_cur_pos: Vector3 = Vector3.ZERO
var _sway_cur_rot: Vector3 = Vector3.ZERO

var _retract_blend: float = 0.0

var _action_timer: float = 0.0
var _pickup_was_empty: bool = false
var _form_cue_played: bool = false
var _recover_cue_played: bool = false
var _throw_particle_fired: bool = false
var _repair_particle_fired: bool = false

# Smooth current arm transforms (interpolated frame-rate-independently)
var _cur_r_pos: Vector3 = RIGHT_EMPTY_POS
var _cur_r_rot: Vector3 = RIGHT_EMPTY_ROT
var _cur_r_wrist: Vector3 = Vector3.ZERO
var _cur_l_pos: Vector3 = LEFT_RELAX_POS
var _cur_l_rot: Vector3 = LEFT_RELAX_ROT
var _cur_l_wrist: Vector3 = Vector3.ZERO

# Finger curl pose blends (PackedFloat32Array for zero-alloc typed assignment)
var _r_finger_prox: PackedFloat32Array = PackedFloat32Array([28.0, 32.0, 36.0, 40.0])
var _r_finger_dist: PackedFloat32Array = PackedFloat32Array([30.0, 34.0, 38.0, 42.0])
var _r_thumb_rot: Vector3 = Vector3(18.0, 8.0, 4.0)
var _r_thumb_tip: float = 20.0

var _l_finger_prox: PackedFloat32Array = PackedFloat32Array([30.0, 34.0, 38.0, 42.0])
var _l_finger_dist: PackedFloat32Array = PackedFloat32Array([32.0, 36.0, 40.0, 44.0])
var _l_thumb_rot: Vector3 = Vector3(18.0, -8.0, -4.0)
var _l_thumb_tip: float = 20.0

var _built: bool = false


func _ready() -> void:
	_ensure_built()
	visible = false
	current_state = ViewModelState.DISABLED


func ensure_initialized() -> void:
	_ensure_built()


func _ensure_built() -> void:
	if _built:
		return
	_built = true

	# Dedicated ViewModel-only soft fill light (Layer 5 ONLY — never lights the room!)
	_fill_light = get_node_or_null("ViewModelFillLight") as OmniLight3D
	if _fill_light == null:
		_fill_light = OmniLight3D.new()
		_fill_light.name = "ViewModelFillLight"
		add_child(_fill_light)
	_fill_light.position = Vector3(0.05, 0.20, 0.08)
	_fill_light.light_color = Color(1.0, 0.945, 0.875, 1.0)
	_fill_light.light_energy = 0.34
	_fill_light.omni_range = 1.6
	_fill_light.omni_attenuation = 1.2
	_fill_light.shadow_enabled = false
	_fill_light.light_cull_mask = FPArmBuilder.VIEWMODEL_VISUAL_LAYER

	# Clean separated transform hierarchy
	_sway_pivot = _ensure_node3d(self, "SwayPivot")
	_bob_pivot = _ensure_node3d(_sway_pivot, "BobPivot")
	_anim_pivot = _ensure_node3d(_bob_pivot, "AnimationPivot")

	_left_arm_root = _ensure_node3d(_anim_pivot, "LeftArmRoot")
	_right_arm_root = _ensure_node3d(_anim_pivot, "RightArmRoot")

	# Build articulated Nutcracker wooden toy arms
	_left_rig = FPArmBuilder.build_arm_rig(-1.0, "LeftArm")
	_left_arm_root.add_child(_left_rig["root"])

	_right_rig = FPArmBuilder.build_arm_rig(1.0, "RightArm")
	_right_arm_root.add_child(_right_rig["root"])

	# Attach single compacted snowball to RightArm's SnowballHoldPoint inside PalmRoot
	_snowball_hold_point = _right_rig["hold_point"] as Marker3D
	var snow_mesh := VisualPolish.create_compacted_snowball_mesh(HELD_SNOWBALL_RADIUS, 12, 18)
	_snowball_visual = MeshInstance3D.new()
	_snowball_visual.name = "SnowballVisual"
	_snowball_visual.mesh = snow_mesh
	_snowball_visual.visible = false
	_snowball_visual.layers = FPArmBuilder.VIEWMODEL_VISUAL_LAYER
	_snowball_visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_snowball_hold_point.add_child(_snowball_visual)
	if snow_mesh.get_surface_count() > 0:
		_normal_snowball_mat = snow_mesh.surface_get_material(0)
	_magical_snowball_mat = VisualPolish.create_natural_snowball_material()
	_magical_snowball_mat.albedo_color = Color(0.98, 0.94, 0.96, 1.0)
	_magical_snowball_mat.emission_enabled = true
	_magical_snowball_mat.emission = Color("#FF8176")
	_magical_snowball_mat.emission_energy_multiplier = 0.24
	_magical_snowball_mat.rim_enabled = true
	_magical_snowball_mat.rim = 0.38
	_magical_snowball_mat.rim_tint = 0.65

	# Lightweight snow particle puffs (pickup/form + throw release)
	_build_snow_particles()

	# Lightweight AnimationPlayer node for scene clarity and state sync
	_anim_player = get_node_or_null("AnimationPlayer") as AnimationPlayer
	if _anim_player == null:
		_anim_player = AnimationPlayer.new()
		_anim_player.name = "AnimationPlayer"
		add_child(_anim_player)
	_register_lightweight_animations()

	# Enforce ViewModel visual layer & no shadows across all meshes
	FPArmBuilder.apply_viewmodel_layer(self)
	_apply_arm_transforms_immediate()


func _ensure_node3d(parent: Node, node_name: String) -> Node3D:
	var existing := parent.get_node_or_null(node_name) as Node3D
	if existing != null:
		return existing
	var n := Node3D.new()
	n.name = node_name
	parent.add_child(n)
	return n


func _build_snow_particles() -> void:
	var puff_mesh := SphereMesh.new()
	puff_mesh.radius = 0.0042
	puff_mesh.height = 0.0084
	puff_mesh.radial_segments = 6
	puff_mesh.rings = 3
	var puff_mat := StandardMaterial3D.new()
	puff_mat.albedo_color = Color(0.92, 0.96, 1.0, 0.78)
	puff_mat.roughness = 0.94
	puff_mat.metallic = 0.0
	puff_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	puff_mesh.material = puff_mat

	_pickup_particles = CPUParticles3D.new()
	_pickup_particles.name = "PickupSnowParticles"
	_pickup_particles.one_shot = true
	_pickup_particles.explosiveness = 0.88
	_pickup_particles.emitting = false
	_pickup_particles.amount = 10
	_pickup_particles.lifetime = 0.36
	_pickup_particles.mesh = puff_mesh
	_pickup_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	_pickup_particles.emission_sphere_radius = 0.038
	_pickup_particles.direction = Vector3(0.15, 0.85, -0.1)
	_pickup_particles.spread = 58.0
	_pickup_particles.gravity = Vector3(0.0, -2.8, 0.0)
	_pickup_particles.initial_velocity_min = 0.25
	_pickup_particles.initial_velocity_max = 0.65
	_pickup_particles.scale_amount_min = 0.55
	_pickup_particles.scale_amount_max = 1.15
	_pickup_particles.layers = FPArmBuilder.VIEWMODEL_VISUAL_LAYER
	_pickup_particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_anim_pivot.add_child(_pickup_particles)

	_throw_particles = CPUParticles3D.new()
	_throw_particles.name = "ThrowSnowParticles"
	_throw_particles.one_shot = true
	_throw_particles.explosiveness = 0.92
	_throw_particles.emitting = false
	_throw_particles.amount = 8
	_throw_particles.lifetime = 0.28
	_throw_particles.mesh = puff_mesh
	_throw_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	_throw_particles.emission_sphere_radius = 0.032
	_throw_particles.direction = Vector3(-0.15, 0.25, -1.0)
	_throw_particles.spread = 38.0
	_throw_particles.gravity = Vector3(0.0, -2.2, 0.0)
	_throw_particles.initial_velocity_min = 0.45
	_throw_particles.initial_velocity_max = 1.05
	_throw_particles.scale_amount_min = 0.5
	_throw_particles.scale_amount_max = 1.0
	_throw_particles.layers = FPArmBuilder.VIEWMODEL_VISUAL_LAYER
	_throw_particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_anim_pivot.add_child(_throw_particles)


func _register_lightweight_animations() -> void:
	if _anim_player == null:
		return
	var lib := AnimationLibrary.new()
	for anim_name in ["empty_idle", "hold_idle", "walk", "pickup", "form_snowball", "aim", "throw", "repair", "recover"]:
		var anim := Animation.new()
		anim.length = 0.4
		anim.loop_mode = Animation.LOOP_LINEAR if anim_name in ["empty_idle", "hold_idle", "walk", "aim"] else Animation.LOOP_NONE
		lib.add_animation(StringName(anim_name), anim)
	if _anim_player.has_animation_library(&""):
		_anim_player.remove_animation_library(&"")
	_anim_player.add_animation_library(&"", lib)


# ==============================================================================
# PUBLIC API FOR NUTCRACKER CONTROLLER & TESTS
# ==============================================================================

func get_state() -> ViewModelState:
	return current_state


func get_state_name() -> String:
	return String(ViewModelState.keys()[int(current_state)])


func get_snowball_hold_point() -> Marker3D:
	return _snowball_hold_point


func get_snowball_visual() -> MeshInstance3D:
	return _snowball_visual


func get_visible_snowball_count() -> int:
	if not visible or _snowball_visual == null:
		return 0
	return 1 if _snowball_visual.visible else 0


func get_release_world_position() -> Vector3:
	if _snowball_hold_point != null and _snowball_hold_point.is_inside_tree():
		return _snowball_hold_point.global_position
	return global_position if is_inside_tree() else position


func _has_effective_snowball() -> bool:
	return _snowball_count > 0 or _unlimited_ammo


func set_unlimited_ammo(enabled: bool, real_snowball_count: int) -> void:
	_ensure_built()
	_unlimited_ammo = enabled
	_snowball_count = maxi(0, real_snowball_count)
	if _snowball_visual != null:
		_snowball_visual.material_override = _magical_snowball_mat if _unlimited_ammo else null
	if not _enabled:
		if _snowball_visual != null:
			_snowball_visual.visible = false
		return
	# Never cancel an in-progress THROW / REPAIR / PICKUP / FORM_SNOWBALL / RECOVER animation!
	if _has_effective_snowball():
		if current_state == ViewModelState.EMPTY_IDLE:
			_set_state(ViewModelState.HOLD_IDLE)
	else:
		_is_aiming = false
		if current_state in [ViewModelState.HOLD_IDLE, ViewModelState.AIM]:
			_set_state(ViewModelState.EMPTY_IDLE)
	_sync_snowball_visual(false)


func has_unlimited_ammo() -> bool:
	return _unlimited_ammo


func set_active(enabled: bool, snowball_count: int) -> void:
	_ensure_built()
	var was_enabled := _enabled
	_enabled = enabled
	_snowball_count = maxi(0, snowball_count)
	visible = _enabled
	if _fill_light != null:
		_fill_light.visible = _enabled

	if not _enabled:
		_is_aiming = false
		_aim_blend = 0.0
		_retract_blend = 0.0
		_sway_target_pos = Vector3.ZERO
		_sway_target_rot = Vector3.ZERO
		_sway_cur_pos = Vector3.ZERO
		_sway_cur_rot = Vector3.ZERO
		position = Vector3.ZERO
		rotation = Vector3.ZERO
		if _snowball_visual != null:
			_snowball_visual.visible = false
		_set_state(ViewModelState.DISABLED)
		return

	if not was_enabled:
		# Snap cleanly to match current authoritative inventory (or Endless Blizzard virtual snowball) on camera mode switch
		_action_timer = 0.0
		_retract_blend = 0.0
		position = Vector3.ZERO
		rotation = Vector3.ZERO
		if _has_effective_snowball():
			_cur_r_pos = RIGHT_HOLD_POS
			_cur_r_rot = RIGHT_HOLD_ROT
			_set_state(ViewModelState.HOLD_IDLE)
		else:
			_cur_r_pos = RIGHT_EMPTY_POS
			_cur_r_rot = RIGHT_EMPTY_ROT
			_set_state(ViewModelState.EMPTY_IDLE)
		_cur_l_pos = LEFT_RELAX_POS
		_cur_l_rot = LEFT_RELAX_ROT
		_sync_snowball_visual(false)
		_apply_arm_transforms_immediate()
	else:
		sync_inventory(_snowball_count)


func sync_inventory(snowball_count: int) -> void:
	_snowball_count = maxi(0, snowball_count)
	if not _enabled:
		if _snowball_visual != null:
			_snowball_visual.visible = false
		return
	if not _has_effective_snowball():
		_is_aiming = false
		if current_state in [ViewModelState.HOLD_IDLE, ViewModelState.AIM]:
			_set_state(ViewModelState.EMPTY_IDLE)
	else:
		if current_state == ViewModelState.EMPTY_IDLE:
			_set_state(ViewModelState.HOLD_IDLE)
	_sync_snowball_visual(false)


func reset_viewmodel(snowball_count: int = 0) -> void:
	_snowball_count = maxi(0, snowball_count)
	_unlimited_ammo = false
	if _snowball_visual != null:
		_snowball_visual.material_override = null
	_is_aiming = false
	_aim_blend = 0.0
	_action_timer = 0.0
	_retract_blend = 0.0
	_sway_target_pos = Vector3.ZERO
	_sway_target_rot = Vector3.ZERO
	_sway_cur_pos = Vector3.ZERO
	_sway_cur_rot = Vector3.ZERO
	_bob_phase = 0.0
	_bob_strength = 0.0
	position = Vector3.ZERO
	rotation = Vector3.ZERO
	if _enabled:
		_set_state(ViewModelState.HOLD_IDLE if _has_effective_snowball() else ViewModelState.EMPTY_IDLE)
	else:
		_set_state(ViewModelState.DISABLED)
	_sync_snowball_visual(false)
	_apply_arm_transforms_immediate()


func add_look_input(delta_px: Vector2) -> void:
	if not _enabled:
		return
	var aim_mult := 0.38 if _is_aiming else 1.0
	_sway_target_pos.x = clampf(_sway_target_pos.x - delta_px.x * sway_pos_sensitivity * aim_mult, -sway_max_pos, sway_max_pos)
	_sway_target_pos.y = clampf(_sway_target_pos.y + delta_px.y * sway_pos_sensitivity * aim_mult, -sway_max_pos * 0.85, sway_max_pos * 0.85)
	var max_rot := deg_to_rad(sway_max_rot_deg)
	_sway_target_rot.y = clampf(_sway_target_rot.y - delta_px.x * sway_rot_sensitivity * aim_mult, -max_rot, max_rot)
	_sway_target_rot.x = clampf(_sway_target_rot.x - delta_px.y * sway_rot_sensitivity * 0.75 * aim_mult, -max_rot * 0.8, max_rot * 0.8)
	_sway_target_rot.z = clampf(_sway_target_rot.z + delta_px.x * sway_rot_sensitivity * 0.55 * aim_mult, -max_rot * 0.7, max_rot * 0.7)


func trigger_pickup(new_count: int, previous_count: int) -> void:
	_snowball_count = maxi(0, new_count)
	if not _enabled:
		return
	_pickup_was_empty = (previous_count <= 0)
	_action_timer = 0.0
	_form_cue_played = false
	_set_state(ViewModelState.PICKUP)
	_fire_pickup_particles(Vector3(-0.12, -0.22, -0.38))
	_sync_snowball_visual(true)


func trigger_throw(remaining_count: int) -> void:
	_snowball_count = maxi(0, remaining_count)
	if not _enabled:
		return
	_action_timer = 0.0
	_recover_cue_played = false
	_throw_particle_fired = false
	_set_state(ViewModelState.THROW)
	_sync_snowball_visual(true)


## Plays the first-person wall repair packing animation (~0.45s).
## Strictly visual: inventory consumption is already performed atomically by gameplay logic.
func trigger_repair(remaining_count: int) -> void:
	_snowball_count = maxi(0, remaining_count)
	if not _enabled:
		return
	_action_timer = 0.0
	_recover_cue_played = false
	_repair_particle_fired = false
	_set_state(ViewModelState.REPAIR)
	_sync_snowball_visual(true)


func step_viewmodel(
	delta: float,
	horiz_speed: float,
	max_move_speed: float,
	aiming: bool,
	snowball_count: int,
	fp_camera: Camera3D,
	exclude_rid: RID
) -> void:
	_ensure_built()
	_snowball_count = maxi(0, snowball_count)
	_is_aiming = aiming and _has_effective_snowball() and _enabled

	if not _enabled or not visible:
		return

	var dt := maxf(0.0, minf(delta, 0.1))
	_idle_time += dt

	# 1. Step state machine & action timers
	_step_state_machine(dt, horiz_speed, max_move_speed)

	# 2. Step SwayPivot (mouse look lag, frame-rate independent)
	_step_sway(dt)

	# 3. Step BobPivot (velocity-driven wooden-soldier step cadence)
	_step_bobbing(dt, horiz_speed, max_move_speed)

	# 4. Step wall/furniture/castle retraction on ViewModelRoot
	_step_obstacle_retraction(dt, fp_camera, exclude_rid)

	# 5. Evaluate arm transforms, wrist tilts, and articulated finger poses for current state
	_step_arms_and_fingers(dt)

	# 6. Keep held snowball synchronized with state & authoritative inventory
	_sync_snowball_visual(true)


# ==============================================================================
# STATE MACHINE
# ==============================================================================

func _set_state(next_state: ViewModelState) -> void:
	if current_state == next_state:
		return
	var prev := current_state
	current_state = next_state
	_sync_anim_player_clip(next_state)
	state_changed.emit(prev, next_state)


func _sync_anim_player_clip(st: ViewModelState) -> void:
	if _anim_player == null:
		return
	var clip := ""
	match st:
		ViewModelState.EMPTY_IDLE: clip = "empty_idle"
		ViewModelState.HOLD_IDLE: clip = "hold_idle"
		ViewModelState.WALK, ViewModelState.RUN: clip = "walk"
		ViewModelState.PICKUP: clip = "pickup"
		ViewModelState.FORM_SNOWBALL: clip = "form_snowball"
		ViewModelState.AIM: clip = "aim"
		ViewModelState.THROW: clip = "throw"
		ViewModelState.REPAIR: clip = "repair"
		ViewModelState.RECOVER: clip = "recover"
	if not clip.is_empty() and _anim_player.has_animation(clip):
		if _anim_player.current_animation != clip:
			_anim_player.play(clip)


func _step_state_machine(dt: float, horiz_speed: float, max_move_speed: float) -> void:
	var target_aim := 1.0 if _is_aiming else 0.0
	_aim_blend = lerpf(_aim_blend, target_aim, 1.0 - exp(-dt * 12.0))

	match current_state:
		ViewModelState.PICKUP:
			_action_timer += dt
			if _action_timer >= PICKUP_DURATION:
				_action_timer = 0.0
				_set_state(ViewModelState.FORM_SNOWBALL)
				if not _form_cue_played:
					_form_cue_played = true
					_fire_pickup_particles(Vector3(0.05, -0.17, -0.35))
					audio_cue.emit(&"snow_pack")
		ViewModelState.FORM_SNOWBALL:
			_action_timer += dt
			if _action_timer >= FORM_DURATION:
				_action_timer = 0.0
				_transition_to_locomotion_state(horiz_speed, max_move_speed)
		ViewModelState.THROW:
			_action_timer += dt
			var frac := _action_timer / THROW_DURATION
			if frac >= THROW_RELEASE_FRAC and not _throw_particle_fired:
				_throw_particle_fired = true
				_fire_throw_particles()
			if _action_timer >= THROW_DURATION:
				_action_timer = 0.0
				_set_state(ViewModelState.RECOVER)
		ViewModelState.REPAIR:
			_action_timer += dt
			var rfrac := _action_timer / REPAIR_DURATION
			if rfrac >= REPAIR_ATTACH_FRAC and not _repair_particle_fired:
				_repair_particle_fired = true
				_fire_pickup_particles(Vector3(0.06, -0.15, -0.46))
				audio_cue.emit(&"snow_pack")
			if _action_timer >= REPAIR_DURATION:
				_action_timer = 0.0
				_set_state(ViewModelState.RECOVER)
		ViewModelState.RECOVER:
			_action_timer += dt
			if _has_effective_snowball() and _action_timer >= RECOVER_DURATION * 0.42 and not _recover_cue_played:
				_recover_cue_played = true
				audio_cue.emit(&"wood_joint_click")
			if _action_timer >= RECOVER_DURATION:
				_action_timer = 0.0
				_transition_to_locomotion_state(horiz_speed, max_move_speed)
		_:
			_transition_to_locomotion_state(horiz_speed, max_move_speed)


func _transition_to_locomotion_state(horiz_speed: float, max_move_speed: float) -> void:
	if _is_aiming and _has_effective_snowball():
		_set_state(ViewModelState.AIM)
		return
	if horiz_speed > maxf(0.25, max_move_speed * 0.72):
		_set_state(ViewModelState.RUN)
	elif horiz_speed > 0.25:
		_set_state(ViewModelState.WALK)
	elif _has_effective_snowball():
		_set_state(ViewModelState.HOLD_IDLE)
	else:
		_set_state(ViewModelState.EMPTY_IDLE)


# ==============================================================================
# SWAY, BOBBING & OBSTACLE RETRACTION (SEPARATE PIVOTS!)
# ==============================================================================

func _step_sway(dt: float) -> void:
	var decay := 1.0 - exp(-dt * sway_smooth_speed)
	_sway_target_pos = _sway_target_pos.lerp(Vector3.ZERO, decay * 0.78)
	_sway_target_rot = _sway_target_rot.lerp(Vector3.ZERO, decay * 0.78)
	_sway_cur_pos = _sway_cur_pos.lerp(_sway_target_pos, decay)
	_sway_cur_rot = _sway_cur_rot.lerp(_sway_target_rot, decay)
	if _sway_pivot != null:
		_sway_pivot.position = _sway_cur_pos
		_sway_pivot.rotation = _sway_cur_rot


func _step_bobbing(dt: float, horiz_speed: float, max_move_speed: float) -> void:
	var speed_frac := clampf(horiz_speed / maxf(1.0, max_move_speed), 0.0, 1.0)
	var target_strength := speed_frac * lerpf(1.0, bob_aim_scale, _aim_blend)
	if current_state in [ViewModelState.PICKUP, ViewModelState.FORM_SNOWBALL, ViewModelState.THROW, ViewModelState.REPAIR]:
		target_strength *= 0.35
	_bob_strength = lerpf(_bob_strength, target_strength, 1.0 - exp(-dt * 10.0))

	if speed_frac > 0.06:
		# Crisp tiny wooden-soldier marching rhythm
		_bob_phase = fmod(_bob_phase + dt * lerpf(7.5, 11.2, speed_frac), TAU * 2.0)
	else:
		# Settle phase gently when idle
		_bob_phase = lerpf(_bob_phase, 0.0, 1.0 - exp(-dt * 6.0))

	if _bob_pivot != null:
		var by := -absf(sin(_bob_phase)) * bob_vertical_amp * _bob_strength
		var bx := cos(_bob_phase * 0.5) * bob_horizontal_amp * _bob_strength
		var broll := sin(_bob_phase * 0.5) * deg_to_rad(bob_roll_deg) * _bob_strength
		var bpitch := sin(_bob_phase) * deg_to_rad(bob_pitch_deg) * _bob_strength
		_bob_pivot.position = Vector3(bx, by, 0.0)
		_bob_pivot.rotation = Vector3(bpitch, 0.0, broll)


func _step_obstacle_retraction(dt: float, fp_camera: Camera3D, exclude_rid: RID) -> void:
	var target_retract := 0.0
	if fp_camera != null and is_inside_tree() and get_world_3d() != null:
		var space := get_world_3d().direct_space_state
		if space != null:
			var cam_pos := fp_camera.global_position
			var cam_fwd := -fp_camera.global_basis.z.normalized()
			var cam_right := fp_camera.global_basis.x.normalized()
			var cam_up := fp_camera.global_basis.y.normalized()

			# Probe straight ahead and slightly lower-right (where the holding hand extends)
			var probes := [
				[cam_pos, cam_pos + cam_fwd * retract_probe_distance],
				[cam_pos + cam_right * 0.14 - cam_up * 0.12, cam_pos + cam_right * 0.14 - cam_up * 0.12 + cam_fwd * retract_probe_distance],
			]
			var min_dist := retract_probe_distance
			for p in probes:
				var q := PhysicsRayQueryParameters3D.create(p[0], p[1], 1 | 64)
				if exclude_rid.is_valid():
					q.exclude = [exclude_rid]
				var hit := space.intersect_ray(q)
				if not hit.is_empty():
					var d := (p[0] as Vector3).distance_to(hit["position"] as Vector3)
					min_dist = minf(min_dist, d)

			if min_dist < retract_probe_distance:
				target_retract = clampf(
					(retract_probe_distance - min_dist) / maxf(0.05, retract_probe_distance - retract_min_distance),
					0.0,
					1.0
				)

	_retract_blend = lerpf(_retract_blend, target_retract, 1.0 - exp(-dt * retract_smooth_speed))
	position = Vector3(0.0, retract_max_y * _retract_blend, retract_max_z * _retract_blend)
	rotation = Vector3(deg_to_rad(8.0 * _retract_blend), 0.0, 0.0)


# ==============================================================================
# ARM POSES & ARTICULATED WOODEN-TOY FINGERS
# ==============================================================================

func _step_arms_and_fingers(dt: float) -> void:
	# Subtle mechanical wooden-toy idle micro-motion (restrained, never heavy breathing)
	var idle_s := 1.0 - _aim_blend * 0.65
	var idle_y := sin(_idle_time * 1.9) * 0.0024 * idle_s
	var idle_x := cos(_idle_time * 1.25) * 0.0014 * idle_s
	var idle_wrist_r := sin(_idle_time * 2.1 + 0.5) * 1.2 * idle_s
	var idle_wrist_l := cos(_idle_time * 1.8) * 1.0 * idle_s

	if _anim_pivot != null:
		_anim_pivot.position = Vector3(idle_x, idle_y, 0.0)

	# Default baseline targets based on whether right hand holds a snowball (real or Endless Blizzard virtual) + aim blend
	var has_ball := _has_effective_snowball()
	var base_r_pos := RIGHT_HOLD_POS.lerp(RIGHT_AIM_POS, _aim_blend) if has_ball else RIGHT_EMPTY_POS
	var base_r_rot := RIGHT_HOLD_ROT.lerp(RIGHT_AIM_ROT, _aim_blend) if has_ball else RIGHT_EMPTY_ROT
	var base_l_pos := LEFT_RELAX_POS.lerp(LEFT_AIM_POS, _aim_blend)
	var base_l_rot := LEFT_RELAX_ROT.lerp(LEFT_AIM_ROT, _aim_blend)

	var tgt_r_pos := base_r_pos
	var tgt_r_rot := base_r_rot
	var tgt_r_wrist := Vector3(idle_wrist_r, 0.0, 0.0)

	var tgt_l_pos := base_l_pos
	var tgt_l_rot := base_l_rot
	var tgt_l_wrist := Vector3(idle_wrist_l, 0.0, 0.0)

	# Target finger poses:
	# Right hand: snug natural wrap around the 0.038m snowball when holding, relaxed curved toy pose when empty
	var tgt_r_prox := PackedFloat32Array([54.0, 60.0, 58.0, 54.0]) if has_ball else PackedFloat32Array([44.0, 50.0, 56.0, 62.0])
	var tgt_r_dist := PackedFloat32Array([48.0, 54.0, 52.0, 48.0]) if has_ball else PackedFloat32Array([46.0, 50.0, 54.0, 58.0])
	var tgt_r_thumb := Vector3(30.0, 14.0, 4.0) if has_ball else Vector3(22.0, 14.0, 8.0)
	var tgt_r_thumb_tip := 26.0 if has_ball else 28.0

	if _is_aiming and has_ball:
		tgt_r_prox = PackedFloat32Array([58.0, 64.0, 62.0, 58.0])
		tgt_r_dist = PackedFloat32Array([52.0, 56.0, 54.0, 50.0])
		tgt_r_thumb = Vector3(34.0, 18.0, 8.0)
		tgt_r_thumb_tip = 30.0

	# Left hand: relaxed natural wooden toy soldier pose (gently curved, never splayed)
	var tgt_l_prox := PackedFloat32Array([46.0, 52.0, 58.0, 64.0])
	var tgt_l_dist := PackedFloat32Array([48.0, 52.0, 56.0, 60.0])
	var tgt_l_thumb := Vector3(22.0, -14.0, -8.0)
	var tgt_l_thumb_tip := 28.0

	var pose_speed := 15.0

	match current_state:
		ViewModelState.PICKUP:
			var u := _ease_in_out_cubic(clampf(_action_timer / PICKUP_DURATION, 0.0, 1.0))
			# Left hand swoops down & forward to scoop fresh snow cleanly
			tgt_l_pos = base_l_pos.lerp(Vector3(-0.125, -0.268, -0.415), u)
			tgt_l_rot = base_l_rot.lerp(Vector3(-18.0, -14.0, -6.0), u)
			tgt_l_wrist = Vector3(lerpf(0.0, 18.0, u), 0.0, 0.0)
			tgt_l_prox = PackedFloat32Array([38.0, 42.0, 42.0, 38.0])
			tgt_l_dist = PackedFloat32Array([36.0, 40.0, 40.0, 36.0])
			tgt_l_thumb = Vector3(26.0, -16.0, -8.0)
			tgt_l_thumb_tip = 26.0
			# Right hand shifts gently inward to receive/compress snow
			tgt_r_pos = base_r_pos.lerp(Vector3(0.140, -0.185, -0.352), u)
			tgt_r_rot = base_r_rot.lerp(Vector3(14.0, 28.0, 36.0), u)
			pose_speed = 24.0

		ViewModelState.FORM_SNOWBALL:
			var u := clampf(_action_timer / FORM_DURATION, 0.0, 1.0)
			var squeeze := sin(u * PI)
			# Both hands come closely together to shape/pack a compact snowball
			var l_meet := Vector3(0.038, -0.162, -0.346) + Vector3(0.016 * squeeze, 0.010 * squeeze, -0.006 * squeeze)
			var r_meet := Vector3(0.114, -0.166, -0.344) + Vector3(-0.016 * squeeze, 0.008 * squeeze, -0.006 * squeeze)
			if u < 0.55:
				var u1 := _ease_out_cubic(u / 0.55)
				tgt_l_pos = Vector3(-0.105, -0.240, -0.395).lerp(l_meet, u1)
				tgt_l_rot = Vector3(-14.0, -20.0, -34.0).lerp(Vector3(14.0, -44.0, -58.0), u1)
				tgt_r_pos = Vector3(0.145, -0.180, -0.350).lerp(r_meet, u1)
				tgt_r_rot = Vector3(14.0, 36.0, 42.0).lerp(Vector3(16.0, 42.0, 54.0), u1)
			else:
				var u2 := _ease_in_out_cubic((u - 0.55) / 0.45)
				tgt_l_pos = l_meet.lerp(base_l_pos, u2)
				tgt_l_rot = Vector3(14.0, -44.0, -58.0).lerp(base_l_rot, u2)
				tgt_r_pos = r_meet.lerp(base_r_pos, u2)
				tgt_r_rot = Vector3(16.0, 42.0, 54.0).lerp(base_r_rot, u2)
			tgt_l_prox = PackedFloat32Array([48.0, 54.0, 52.0, 48.0])
			tgt_l_dist = PackedFloat32Array([44.0, 48.0, 46.0, 42.0])
			tgt_l_thumb = Vector3(32.0, -18.0, -10.0)
			tgt_l_thumb_tip = 28.0
			tgt_r_prox = PackedFloat32Array([52.0, 58.0, 56.0, 52.0])
			tgt_r_dist = PackedFloat32Array([46.0, 52.0, 50.0, 46.0])
			pose_speed = 38.0

		ViewModelState.THROW:
			var tp := clampf(_action_timer / THROW_DURATION, 0.0, 1.0)
			pose_speed = 34.0
			if tp < 0.14:
				# A. Snappy anticipation / wrist cock right before release
				var u := _ease_out_cubic(tp / 0.14)
				tgt_r_pos = base_r_pos + Vector3(0.032, 0.030, 0.055) * u
				tgt_r_rot = base_r_rot + Vector3(18.0, -6.0, 12.0) * u
				tgt_r_wrist = Vector3(16.0 * u, 0.0, 0.0)
				tgt_l_pos = base_l_pos + Vector3(-0.015, -0.010, -0.012) * u
			elif tp < 0.56:
				# B & C. Fast forward whip + natural finger release open!
				var u := _ease_out_cubic((tp - 0.14) / 0.42)
				var wind_p := base_r_pos + Vector3(0.032, 0.030, 0.055)
				var wind_r := base_r_rot + Vector3(18.0, -6.0, 12.0)
				var swing_p := Vector3(0.088, -0.155, -0.448)
				var swing_r := Vector3(-22.0, 10.0, 14.0)
				tgt_r_pos = wind_p.lerp(swing_p, u) + Vector3(0.0, sin(u * PI) * 0.032, 0.0)
				tgt_r_rot = wind_r.lerp(swing_r, u)
				tgt_r_wrist = Vector3(lerpf(16.0, -24.0, u), 0.0, 0.0)
				# Fingers naturally open on release!
				tgt_r_prox = PackedFloat32Array([6.0, 4.0, 8.0, 12.0])
				tgt_r_dist = PackedFloat32Array([6.0, 5.0, 8.0, 10.0])
				tgt_r_thumb = Vector3(6.0, 4.0, 0.0)
				tgt_r_thumb_tip = 6.0
				# Left hand subtle recoil counter-balance
				tgt_l_pos = base_l_pos + Vector3(-0.018, -0.016, 0.018) * u
				tgt_l_rot = base_l_rot + Vector3(-6.0, -6.0, -4.0) * u
			else:
				# D. Soft damped follow-through
				var u := _ease_out_cubic((tp - 0.56) / 0.44)
				tgt_r_pos = Vector3(0.088, -0.155, -0.448).lerp(Vector3(0.148, -0.215, -0.370), u)
				tgt_r_rot = Vector3(-22.0, 10.0, 14.0).lerp(Vector3(-6.0, 16.0, 20.0), u)
				tgt_r_wrist = Vector3(lerpf(-24.0, -6.0, u), 0.0, 0.0)
				tgt_r_prox = PackedFloat32Array([14.0, 16.0, 20.0, 24.0])
				tgt_r_dist = PackedFloat32Array([14.0, 16.0, 20.0, 24.0])
				tgt_r_thumb = Vector3(10.0, 6.0, 2.0)
				tgt_r_thumb_tip = 12.0
				tgt_l_pos = (base_l_pos + Vector3(-0.018, -0.016, 0.018)).lerp(base_l_pos, u)
				tgt_l_rot = (base_l_rot + Vector3(-6.0, -6.0, -4.0)).lerp(base_l_rot, u)

		ViewModelState.REPAIR:
			var rp := clampf(_action_timer / REPAIR_DURATION, 0.0, 1.0)
			pose_speed = 28.0
			if rp < 0.48:
				# Bring held snowball smoothly forward toward damaged snow wall
				var u := _ease_in_out_cubic(rp / 0.48)
				tgt_r_pos = base_r_pos.lerp(Vector3(0.068, -0.145, -0.462), u)
				tgt_r_rot = base_r_rot.lerp(Vector3(-8.0, 22.0, 32.0), u)
				tgt_r_wrist = Vector3(lerpf(0.0, -14.0, u), 0.0, 0.0)
				tgt_l_pos = base_l_pos.lerp(Vector3(-0.095, -0.175, -0.425), u)
				tgt_l_rot = base_l_rot.lerp(Vector3(-4.0, -32.0, -42.0), u)
			elif rp < 0.72:
				# Press & pack snow firmly into the damaged cracks
				var u := _ease_out_cubic((rp - 0.48) / 0.24)
				var press := sin(u * PI) * 0.024
				tgt_r_pos = Vector3(0.068, -0.145, -0.462 - press)
				tgt_r_rot = Vector3(-8.0, 22.0, 32.0).lerp(Vector3(-18.0, 14.0, 18.0), u)
				tgt_r_wrist = Vector3(lerpf(-14.0, -22.0, u), 0.0, 0.0)
				tgt_r_prox = PackedFloat32Array([22.0, 20.0, 22.0, 26.0])
				tgt_r_dist = PackedFloat32Array([18.0, 18.0, 20.0, 22.0])
				tgt_l_pos = Vector3(-0.095, -0.175, -0.425 - press * 0.8)
				tgt_l_rot = Vector3(-4.0, -32.0, -42.0)
			else:
				# Smoothly pull hands back ready for next snowball or idle
				var u := _ease_in_out_cubic((rp - 0.72) / 0.28)
				tgt_r_pos = Vector3(0.068, -0.145, -0.462).lerp(Vector3(0.160, -0.215, -0.355), u)
				tgt_r_rot = Vector3(-18.0, 14.0, 18.0).lerp(Vector3(0.0, 20.0, 36.0), u)
				tgt_l_pos = Vector3(-0.095, -0.175, -0.425).lerp(base_l_pos, u)
				tgt_l_rot = Vector3(-4.0, -32.0, -42.0).lerp(base_l_rot, u)

		ViewModelState.RECOVER:
			var u := clampf(_action_timer / RECOVER_DURATION, 0.0, 1.0)
			pose_speed = 24.0
			if _has_effective_snowball():
				# Right hand briefly dips down to ready the next snowball from reserve, then returns cleanly
				if u < 0.45:
					var u1 := _ease_in_out_cubic(u / 0.45)
					tgt_r_pos = Vector3(0.148, -0.215, -0.370).lerp(Vector3(0.205, -0.258, -0.312), u1)
					tgt_r_rot = Vector3(-6.0, 16.0, 20.0).lerp(Vector3(-12.0, 26.0, 28.0), u1)
					tgt_r_prox = PackedFloat32Array([30.0, 34.0, 34.0, 32.0])
					tgt_r_dist = PackedFloat32Array([28.0, 32.0, 32.0, 30.0])
				else:
					var u2 := _ease_out_cubic((u - 0.45) / 0.55)
					tgt_r_pos = Vector3(0.205, -0.258, -0.312).lerp(base_r_pos, u2)
					tgt_r_rot = Vector3(-12.0, 26.0, 28.0).lerp(base_r_rot, u2)
			else:
				# Inventory empty: smoothly settle right hand back into EMPTY_IDLE
				var u_ret := _ease_in_out_cubic(u)
				tgt_r_pos = Vector3(0.148, -0.215, -0.370).lerp(RIGHT_EMPTY_POS, u_ret)
				tgt_r_rot = Vector3(-6.0, 16.0, 20.0).lerp(RIGHT_EMPTY_ROT, u_ret)

	var blend := 1.0 - exp(-dt * pose_speed)
	_cur_r_pos = _cur_r_pos.lerp(tgt_r_pos, blend)
	_cur_r_rot = _cur_r_rot.lerp(tgt_r_rot, blend)
	_cur_r_wrist = _cur_r_wrist.lerp(tgt_r_wrist, blend)

	_cur_l_pos = _cur_l_pos.lerp(tgt_l_pos, blend)
	_cur_l_rot = _cur_l_rot.lerp(tgt_l_rot, blend)
	_cur_l_wrist = _cur_l_wrist.lerp(tgt_l_wrist, blend)

	var f_blend := 1.0 - exp(-dt * (pose_speed * 1.15))
	for i in range(4):
		_r_finger_prox[i] = lerpf(_r_finger_prox[i], tgt_r_prox[i], f_blend)
		_r_finger_dist[i] = lerpf(_r_finger_dist[i], tgt_r_dist[i], f_blend)
		_l_finger_prox[i] = lerpf(_l_finger_prox[i], tgt_l_prox[i], f_blend)
		_l_finger_dist[i] = lerpf(_l_finger_dist[i], tgt_l_dist[i], f_blend)
	_r_thumb_rot = _r_thumb_rot.lerp(tgt_r_thumb, f_blend)
	_r_thumb_tip = lerpf(_r_thumb_tip, tgt_r_thumb_tip, f_blend)
	_l_thumb_rot = _l_thumb_rot.lerp(tgt_l_thumb, f_blend)
	_l_thumb_tip = lerpf(_l_thumb_tip, tgt_l_thumb_tip, f_blend)

	_apply_arm_transforms_immediate()


func _apply_arm_transforms_immediate() -> void:
	if _right_arm_root != null:
		_right_arm_root.position = _cur_r_pos
		_right_arm_root.rotation_degrees = _cur_r_rot
	if _left_arm_root != null:
		_left_arm_root.position = _cur_l_pos
		_left_arm_root.rotation_degrees = _cur_l_rot

	_apply_rig_joints(_right_rig, _cur_r_wrist, _r_thumb_rot, _r_thumb_tip, _r_finger_prox, _r_finger_dist)
	_apply_rig_joints(_left_rig, _cur_l_wrist, _l_thumb_rot, _l_thumb_tip, _l_finger_prox, _l_finger_dist)


func _apply_rig_joints(
	rig: Dictionary,
	wrist_deg: Vector3,
	thumb_deg: Vector3,
	thumb_tip_deg: float,
	finger_prox_deg: PackedFloat32Array,
	finger_dist_deg: PackedFloat32Array
) -> void:
	if rig.is_empty():
		return
	var wrist: Node3D = rig.get("wrist") as Node3D
	if wrist != null:
		wrist.rotation_degrees = wrist_deg
	var tb: Node3D = rig.get("thumb_base") as Node3D
	if tb != null:
		tb.rotation_degrees = thumb_deg
	var tt: Node3D = rig.get("thumb_tip") as Node3D
	if tt != null:
		tt.rotation_degrees = Vector3(thumb_tip_deg, 0.0, 0.0)
	var fingers: Array = rig.get("fingers", [])
	for i in range(mini(fingers.size(), 4)):
		var fdict: Dictionary = fingers[i]
		var fb: Node3D = fdict.get("base") as Node3D
		var ft: Node3D = fdict.get("tip") as Node3D
		if fb != null:
			fb.rotation_degrees = Vector3(finger_prox_deg[i], 0.0, 0.0)
		if ft != null:
			ft.rotation_degrees = Vector3(finger_dist_deg[i], 0.0, 0.0)


# ==============================================================================
# SINGLE SNOWBALL VISUAL SYNCHRONIZATION (NEVER > 1 VISIBLE SNOWBALL!)
# ==============================================================================

func _sync_snowball_visual(_in_motion: bool) -> void:
	if _snowball_visual == null:
		return
	if not _enabled or not visible:
		_snowball_visual.visible = false
		return

	match current_state:
		ViewModelState.THROW:
			# Disappears cleanly at the exact projectile release frame!
			var frac := _action_timer / THROW_DURATION
			_snowball_visual.visible = (frac < THROW_RELEASE_FRAC)
			_snowball_visual.scale = Vector3.ONE
		ViewModelState.REPAIR:
			# Held snowball stays visible while reaching the wall, then attaches/shrinks into wall
			var rfrac := _action_timer / REPAIR_DURATION
			if rfrac < REPAIR_ATTACH_FRAC:
				_snowball_visual.visible = true
				_snowball_visual.scale = Vector3.ONE
			elif rfrac < REPAIR_ATTACH_FRAC + 0.14:
				_snowball_visual.visible = true
				var shrink := clampf(1.0 - (rfrac - REPAIR_ATTACH_FRAC) / 0.14, 0.0, 1.0)
				_snowball_visual.scale = Vector3.ONE * lerpf(0.25, 1.0, shrink)
			else:
				_snowball_visual.visible = false
		ViewModelState.RECOVER:
			# Next snowball appears if reserve snowballs remain OR Endless Blizzard virtual ammo is active
			if _has_effective_snowball():
				var u := clampf(_action_timer / RECOVER_DURATION, 0.0, 1.0)
				if u >= 0.42:
					_snowball_visual.visible = true
					var pop := _ease_out_cubic(clampf((u - 0.42) / 0.36, 0.0, 1.0))
					_snowball_visual.scale = Vector3.ONE * lerpf(0.55, 1.0, pop)
				else:
					_snowball_visual.visible = false
			else:
				_snowball_visual.visible = false
		ViewModelState.PICKUP:
			if _pickup_was_empty and not _unlimited_ammo:
				_snowball_visual.visible = false
			else:
				_snowball_visual.visible = _has_effective_snowball()
				_snowball_visual.scale = Vector3.ONE
		ViewModelState.FORM_SNOWBALL:
			if _has_effective_snowball():
				_snowball_visual.visible = true
				if _pickup_was_empty and not _unlimited_ammo:
					var u := _ease_out_cubic(clampf(_action_timer / (FORM_DURATION * 0.65), 0.0, 1.0))
					_snowball_visual.scale = Vector3.ONE * lerpf(0.35, 1.0, u)
				else:
					_snowball_visual.scale = Vector3.ONE
			else:
				_snowball_visual.visible = false
		_:
			# Normal holding: EXACTLY ONE visible snowball when inventory >= 1 or Endless Blizzard active, ZERO otherwise
			_snowball_visual.visible = _has_effective_snowball()
			_snowball_visual.scale = Vector3.ONE


func _fire_pickup_particles(local_pos: Vector3) -> void:
	if _pickup_particles == null or not is_inside_tree():
		return
	_pickup_particles.position = local_pos
	_pickup_particles.restart()
	_pickup_particles.emitting = true


func _fire_throw_particles() -> void:
	if _throw_particles == null or not is_inside_tree():
		return
	_throw_particles.position = Vector3(0.14, -0.15, -0.40)
	_throw_particles.restart()
	_throw_particles.emitting = true


static func _ease_in_out_cubic(t: float) -> float:
	var x := clampf(t, 0.0, 1.0)
	return 4.0 * x * x * x if x < 0.5 else 1.0 - pow(-2.0 * x + 2.0, 3.0) * 0.5


static func _ease_out_cubic(t: float) -> float:
	var x := clampf(t, 0.0, 1.0)
	return 1.0 - pow(1.0 - x, 3.0)
