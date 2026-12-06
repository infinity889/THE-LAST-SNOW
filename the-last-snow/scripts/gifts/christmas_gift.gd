class_name ChristmasGift
extends Node3D

## Reusable magical Christmas present for NUTCRACKER: THE LAST SNOW.
## Configures handcrafted Victorian box geometry, distinct silhouette/ribbon/bow
## designs per rarity (Blue / Red / Golden), deterministic parabolic flight from
## the Christmas tree, pre-touchdown landing validation, grounded idle floating
## & ground indicator, final-5s expiration urgency, atomic Area3D player-only
## pickup, and clean magical dissolve. GL Compatibility & WebGL 2 safe.

const VisualPolish := preload("res://scripts/visuals/visual_polish_helper.gd")
const GiftDefinitionScript := preload("res://scripts/gifts/gift_definition.gd")

enum GiftState {
	INACTIVE = 0,
	FLYING = 1,
	LANDED = 2,
	COLLECTED = 3,
	EXPIRED = 4,
}

signal landed(gift: Node3D, landing_pos: Vector3)
signal collected(gift: Node3D, definition: GiftDefinitionScript)
signal expired(gift: Node3D)

@export var default_lifetime: float = 20.0
@export var pickup_radius: float = 1.18
@export var min_flight_duration: float = 0.85
@export var max_flight_duration: float = 1.25
@export var idle_float_base_height: float = 0.30
@export var idle_float_amplitude: float = 0.075
@export var idle_rotate_speed: float = 0.78
@export var expiration_warning_window: float = 5.0

var definition: GiftDefinitionScript = null
var state: GiftState = GiftState.INACTIVE
var lifetime_total: float = 20.0
var lifetime_remaining: float = 20.0
var session_id: int = 0

var start_position: Vector3 = Vector3.ZERO
var target_position: Vector3 = Vector3.ZERO
var flight_duration: float = 1.05
var flight_elapsed: float = 0.0
var flight_arc_height: float = 3.4

var _player_ref: Node3D = null
var _revalidate_callback: Callable = Callable()
var _revalidated_pre_touchdown: bool = false
var _resolved: bool = false
var _pickup_enabled_flag: bool = false

var _idle_time: float = 0.0
var _bounce_timer: float = 0.0
var _dissolve_timer: float = 0.0
var _dissolve_duration: float = 0.36
var _flight_spin_axis: Vector3 = Vector3(0.25, 1.0, 0.15)

var _visual_root: Node3D = null
var _model_container: Node3D = null
var _star_topper: Node3D = null
var _pickup_area: Area3D = null
var _pickup_shape: CollisionShape3D = null
var _ground_ring: MeshInstance3D = null
var _ground_ring_mat: StandardMaterial3D = null
var _ground_inner_ring: MeshInstance3D = null
var _ground_inner_mat: StandardMaterial3D = null
var _contact_shadow: MeshInstance3D = null
var _aura_sprite: MeshInstance3D = null
var _aura_mat: StandardMaterial3D = null
var _vertical_beam: MeshInstance3D = null
var _vertical_beam_mat: StandardMaterial3D = null
var _icon_label: Label3D = null
var _trail_particles: CPUParticles3D = null
var _idle_particles: CPUParticles3D = null
var _burst_particles: CPUParticles3D = null

# Shared beveled unit box mesh cache (lightweight, zero redundant allocations)
static var _cached_bevel_box_mesh: ArrayMesh = null
static var _cached_star_mesh: ArrayMesh = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_ensure_base_nodes()
	_set_pickup_enabled(false)


func _ensure_base_nodes() -> void:
	if _visual_root == null:
		_visual_root = get_node_or_null("VisualRoot") as Node3D
		if _visual_root == null:
			_visual_root = Node3D.new()
			_visual_root.name = "VisualRoot"
			add_child(_visual_root)

	if _model_container == null:
		_model_container = _visual_root.get_node_or_null("ModelContainer") as Node3D
		if _model_container == null:
			_model_container = Node3D.new()
			_model_container.name = "ModelContainer"
			_visual_root.add_child(_model_container)

	if _pickup_area == null:
		_pickup_area = get_node_or_null("PickupArea") as Area3D
		if _pickup_area == null:
			_pickup_area = Area3D.new()
			_pickup_area.name = "PickupArea"
			add_child(_pickup_area)
		_pickup_area.collision_layer = 0
		_pickup_area.collision_mask = 2 # Layer 2 = Player ONLY
		_pickup_area.monitorable = false
		_pickup_area.monitoring = false

	if _pickup_shape == null:
		_pickup_shape = _pickup_area.get_node_or_null("CollisionShape3D") as CollisionShape3D
		if _pickup_shape == null:
			_pickup_shape = CollisionShape3D.new()
			_pickup_shape.name = "CollisionShape3D"
			var cyl := CylinderShape3D.new()
			cyl.radius = pickup_radius
			cyl.height = 1.85
			_pickup_shape.shape = cyl
			_pickup_shape.position = Vector3(0.0, 0.85, 0.0)
			_pickup_area.add_child(_pickup_shape)

	if not _pickup_area.body_entered.is_connected(_on_pickup_body_entered):
		_pickup_area.body_entered.connect(_on_pickup_body_entered)


func configure(
	gift_def: GiftDefinitionScript,
	origin_pos: Vector3,
	dest_pos: Vector3,
	lifetime_sec: float = 20.0,
	player_ref: Node3D = null,
	revalidate_cb: Callable = Callable(),
	run_session_id: int = 0
) -> void:
	_ensure_base_nodes()
	definition = gift_def
	session_id = run_session_id
	_player_ref = player_ref
	_revalidate_callback = revalidate_cb
	_revalidated_pre_touchdown = false
	_resolved = false

	start_position = origin_pos
	target_position = Vector3(dest_pos.x, 0.0, dest_pos.z)
	lifetime_total = maxf(1.0, lifetime_sec)
	lifetime_remaining = lifetime_total

	var dist := Vector2(target_position.x - start_position.x, target_position.z - start_position.z).length()
	flight_duration = clampf(0.86 + dist * 0.018, min_flight_duration, max_flight_duration)
	flight_arc_height = clampf(2.4 + dist * 0.12, 2.6, 4.4)
	flight_elapsed = 0.0
	_idle_time = 0.0
	_bounce_timer = 0.0
	_dissolve_timer = 0.0
	_flight_spin_axis = Vector3(0.18, 1.0, 0.14).normalized()

	_build_rarity_visuals()
	_set_pickup_enabled(false)
	state = GiftState.FLYING

	if is_inside_tree():
		global_position = start_position
	else:
		position = start_position

	_visual_root.position = Vector3.ZERO
	_visual_root.rotation = Vector3.ZERO
	_visual_root.scale = Vector3.ONE * 0.35

	if _ground_ring != null:
		_ground_ring.visible = false
	if _ground_inner_ring != null:
		_ground_inner_ring.visible = false
	if _contact_shadow != null:
		_contact_shadow.visible = false
	if _vertical_beam != null:
		_vertical_beam.visible = false
	if _icon_label != null:
		_icon_label.visible = false
	if _trail_particles != null:
		_trail_particles.emitting = true
	if _idle_particles != null:
		_idle_particles.emitting = false


func get_gift_type() -> int:
	if definition != null:
		return definition.gift_type
	return GiftDefinitionScript.GiftType.BLUE_WINTER_RUSH


func is_pickup_enabled() -> bool:
	return (
		state == GiftState.LANDED
		and not _resolved
		and _pickup_enabled_flag
		and _pickup_area != null
		and _pickup_shape != null
	)


func is_active_in_world() -> bool:
	return state == GiftState.FLYING or state == GiftState.LANDED


func is_in_expiration_warning() -> bool:
	return state == GiftState.LANDED and lifetime_remaining <= expiration_warning_window


func _process(delta: float) -> void:
	if delta <= 0.0:
		return
	if is_inside_tree() and get_tree().paused:
		return
	step_gift(delta)


## Deterministic tick method (callable in runtime _process and headless unit tests).
func step_gift(delta: float) -> void:
	if delta <= 0.0:
		return

	match state:
		GiftState.FLYING:
			_step_flight(delta)
		GiftState.LANDED:
			_step_landed(delta)
		GiftState.COLLECTED, GiftState.EXPIRED:
			_step_dissolve(delta)


func _step_flight(delta: float) -> void:
	flight_elapsed += delta
	var u := clampf(flight_elapsed / maxf(0.05, flight_duration), 0.0, 1.0)

	# Re-validate landing spot shortly before touchdown in case an enemy or restored wall moved onto it
	if u >= 0.78 and not _revalidated_pre_touchdown:
		_revalidated_pre_touchdown = true
		if _revalidate_callback.is_valid():
			var adjusted: Variant = _revalidate_callback.call(target_position)
			if adjusted is Vector3 and (adjusted as Vector3).is_finite():
				target_position = Vector3((adjusted as Vector3).x, 0.0, (adjusted as Vector3).z)

	# Smooth initial acceleration and controlled curved descent
	var horiz_t := _ease_in_out_quad(u)
	var flat_pos := Vector3(
		lerpf(start_position.x, target_position.x, horiz_t),
		0.0,
		lerpf(start_position.z, target_position.z, horiz_t)
	)
	var base_y := lerpf(start_position.y, idle_float_base_height, u)
	var arc_y := 4.0 * u * (1.0 - u) * flight_arc_height
	var cur_pos := Vector3(flat_pos.x, maxf(0.18, base_y + arc_y), flat_pos.z)

	if is_inside_tree():
		global_position = cur_pos
	else:
		position = cur_pos

	# Scale smoothly out of the Christmas tree branches
	var pop_scale := lerpf(0.38, 1.0, clampf(u * 3.5, 0.0, 1.0))
	_visual_root.scale = Vector3.ONE * pop_scale
	_visual_root.rotation = Vector3(
		sin(u * PI) * 0.28,
		u * TAU * 1.5,
		cos(u * PI) * 0.16
	)

	if u >= 1.0:
		_complete_landing()


func _complete_landing() -> void:
	# Final pre-touchdown safety check
	if _revalidate_callback.is_valid():
		var adjusted: Variant = _revalidate_callback.call(target_position)
		if adjusted is Vector3 and (adjusted as Vector3).is_finite():
			target_position = Vector3((adjusted as Vector3).x, 0.0, (adjusted as Vector3).z)

	state = GiftState.LANDED
	lifetime_remaining = lifetime_total
	_idle_time = 0.0
	_bounce_timer = 0.32

	var floor_pos := Vector3(target_position.x, 0.0, target_position.z)
	if is_inside_tree():
		global_position = floor_pos
	else:
		position = floor_pos

	_visual_root.position = Vector3(0.0, idle_float_base_height, 0.0)
	_visual_root.rotation = Vector3.ZERO
	_visual_root.scale = Vector3.ONE

	if _ground_ring != null:
		_ground_ring.visible = true
	if _ground_inner_ring != null:
		_ground_inner_ring.visible = true
	if _contact_shadow != null:
		_contact_shadow.visible = true
	if _vertical_beam != null:
		_vertical_beam.visible = true
	if _icon_label != null:
		_icon_label.visible = true
	if _trail_particles != null:
		_trail_particles.emitting = false
	if _idle_particles != null:
		_idle_particles.emitting = true
	if _burst_particles != null:
		_burst_particles.position = Vector3(0.0, 0.35, 0.0)
		_burst_particles.restart()
		_burst_particles.emitting = true

	_set_pickup_enabled(true)
	landed.emit(self, floor_pos)

	# Check immediately if player is already inside pickup radius upon landing
	_check_player_proximity_pickup()


func _step_landed(delta: float) -> void:
	if _resolved:
		return

	_idle_time += delta
	lifetime_remaining = maxf(0.0, lifetime_remaining - delta)

	# Check atomic expiration first if timer reached zero
	if lifetime_remaining <= 0.0001:
		_trigger_expiration()
		return

	# Soft landing bounce decay
	var bounce_offset := 0.0
	var squash_y := 1.0
	var squash_xz := 1.0
	if _bounce_timer > 0.0:
		_bounce_timer = maxf(0.0, _bounce_timer - delta)
		var bt := 1.0 - (_bounce_timer / 0.32)
		bounce_offset = absf(sin(bt * PI * 2.0)) * 0.14 * (1.0 - bt)
		var squash := sin(bt * PI) * 0.14 * (1.0 - bt)
		squash_y = 1.0 - squash
		squash_xz = 1.0 + squash * 0.55

	# Gentle floating + slow rotation
	var float_y := idle_float_base_height + sin(_idle_time * 2.4) * idle_float_amplitude + bounce_offset
	_visual_root.position = Vector3(0.0, float_y, 0.0)
	_visual_root.rotation.y = fmod(_visual_root.rotation.y + idle_rotate_speed * delta, TAU)
	_visual_root.scale = Vector3(squash_xz, squash_y, squash_xz)

	if _star_topper != null:
		_star_topper.rotation.y += delta * 1.8

	# Urgency pulsing during final 5 seconds before expiration
	var warning := is_in_expiration_warning()
	var warn_ratio := 1.0 - clampf(lifetime_remaining / maxf(0.1, expiration_warning_window), 0.0, 1.0) if warning else 0.0
	var pulse_freq := lerpf(3.0, 12.5, warn_ratio) if warning else 2.6
	var pulse := 0.5 + 0.5 * sin(_idle_time * pulse_freq)

	var accent := definition.accent_color if definition != null else Color("#83C9FF")
	if _ground_ring != null and _ground_ring_mat != null:
		var ring_scale := lerpf(0.95, 1.08, pulse) if not warning else lerpf(0.90, 1.15, pulse)
		_ground_ring.scale = Vector3(ring_scale, 1.0, ring_scale)
		var ring_a := lerpf(0.50, 0.78, pulse) if not warning else lerpf(0.22, 0.92, pulse)
		_ground_ring_mat.albedo_color = Color(accent.r, accent.g, accent.b, ring_a)
	if _ground_inner_ring != null and _ground_inner_mat != null:
		_ground_inner_ring.rotation.y -= delta * (1.8 if warning else 0.65)
		_ground_inner_mat.albedo_color = Color(accent.r, accent.g, accent.b, lerpf(0.22, 0.45, pulse))
	if _aura_sprite != null and _aura_mat != null:
		var base_aura := 0.34 if (definition != null and definition.rarity == GiftDefinitionScript.GiftRarity.LEGENDARY) else 0.22
		var aura_a := base_aura * (lerpf(0.85, 1.15, pulse) if not warning else lerpf(0.45, 1.30, pulse))
		_aura_mat.albedo_color = Color(accent.r, accent.g, accent.b, clampf(aura_a, 0.05, 0.52))
	if _vertical_beam != null and _vertical_beam_mat != null:
		var beam_base := 0.14 if (definition != null and definition.rarity == GiftDefinitionScript.GiftRarity.LEGENDARY) else 0.09
		_vertical_beam_mat.albedo_color = Color(accent.r, accent.g, accent.b, beam_base * lerpf(0.75, 1.15, pulse))
	if _icon_label != null:
		_icon_label.position.y = float_y + 0.96 + sin(_idle_time * 3.0) * 0.04
		if warning:
			_icon_label.modulate = Color(1.0, 1.0, 1.0, lerpf(0.42, 1.0, pulse))
			_icon_label.text = "%s %d" % [definition.hud_icon_symbol if definition != null else "✦", maxi(1, int(ceilf(lifetime_remaining)))]
		else:
			_icon_label.modulate = Color(1.0, 1.0, 1.0, 0.95)
			_icon_label.text = definition.hud_icon_symbol if definition != null else "✦"

	# Reliable player proximity check alongside Area3D body_entered
	_check_player_proximity_pickup()


func _step_dissolve(delta: float) -> void:
	_dissolve_timer += delta
	var u := clampf(_dissolve_timer / maxf(0.05, _dissolve_duration), 0.0, 1.0)
	if _visual_root != null:
		var sc := lerpf(1.0, 0.02, u * u) if state == GiftState.EXPIRED else lerpf(1.0, 1.45, u) * (1.0 - u)
		_visual_root.scale = Vector3.ONE * maxf(0.001, sc)
		_visual_root.position.y += delta * (1.4 if state == GiftState.COLLECTED else 0.45)
		_visual_root.rotation.y += delta * 6.5
	if _ground_ring != null and _ground_ring_mat != null:
		_ground_ring_mat.albedo_color.a = lerpf(0.55, 0.0, u)
	if _ground_inner_ring != null and _ground_inner_mat != null:
		_ground_inner_mat.albedo_color.a = lerpf(0.30, 0.0, u)
	if _aura_sprite != null and _aura_mat != null:
		_aura_mat.albedo_color.a = lerpf(0.32, 0.0, u)
	if _vertical_beam != null:
		_vertical_beam.visible = false
	if _icon_label != null:
		_icon_label.visible = false
	if _contact_shadow != null:
		_contact_shadow.visible = false

	if _dissolve_timer >= _dissolve_duration:
		if is_inside_tree():
			queue_free()


func _on_pickup_body_entered(body: Node) -> void:
	try_collect_by(body)


func _check_player_proximity_pickup() -> void:
	if _resolved or state != GiftState.LANDED:
		return
	if _player_ref == null or not is_instance_valid(_player_ref):
		return
	var gpos := global_position if is_inside_tree() else position
	var ppos := _player_ref.global_position if _player_ref.is_inside_tree() else _player_ref.position
	if Vector2(gpos.x - ppos.x, gpos.z - ppos.z).length() <= pickup_radius + 0.38:
		try_collect_by(_player_ref)


## Attempts atomic collection by a candidate body. Validates that only the actual
## Nutcracker player can collect the gift and guarantees single activation.
func try_collect_by(body: Node) -> bool:
	if _resolved or state != GiftState.LANDED:
		return false
	if not _is_valid_player_collector(body):
		return false

	_resolved = true
	state = GiftState.COLLECTED
	_dissolve_timer = 0.0
	_dissolve_duration = 0.34
	_set_pickup_enabled(false)

	if _idle_particles != null:
		_idle_particles.emitting = false
	if _burst_particles != null:
		_burst_particles.position = Vector3(0.0, 0.45, 0.0)
		_burst_particles.restart()
		_burst_particles.emitting = true

	collected.emit(self, definition)
	return true


func _trigger_expiration() -> void:
	if _resolved or state != GiftState.LANDED:
		return
	_resolved = true
	state = GiftState.EXPIRED
	_dissolve_timer = 0.0
	_dissolve_duration = 0.36
	_set_pickup_enabled(false)

	if _idle_particles != null:
		_idle_particles.emitting = false
	if _burst_particles != null:
		_burst_particles.position = Vector3(0.0, 0.32, 0.0)
		_burst_particles.restart()
		_burst_particles.emitting = true

	expired.emit(self)


## Safely removes the gift immediately without triggering pickup rewards (e.g. wave end, restart, defeat).
func cancel_and_remove() -> void:
	_resolved = true
	state = GiftState.INACTIVE
	_set_pickup_enabled(false)
	if _trail_particles != null:
		_trail_particles.emitting = false
	if _idle_particles != null:
		_idle_particles.emitting = false
	if is_inside_tree():
		queue_free()


func _is_valid_player_collector(body: Node) -> bool:
	if body == null or not is_instance_valid(body):
		return false
	if _player_ref != null and is_instance_valid(_player_ref):
		return body == _player_ref
	return body is NutcrackerController


func _set_pickup_enabled(enabled: bool) -> void:
	_pickup_enabled_flag = enabled
	if _pickup_area != null:
		if is_inside_tree():
			_pickup_area.set_deferred("monitoring", enabled)
		else:
			_pickup_area.monitoring = enabled
	if _pickup_shape != null:
		if is_inside_tree():
			_pickup_shape.set_deferred("disabled", not enabled)
		else:
			_pickup_shape.disabled = not enabled


# ==============================================================================
# HANDCRAFTED VICTORIAN CHRISTMAS PRESENT VISUAL BUILDER
# ==============================================================================

func _build_rarity_visuals() -> void:
	if _model_container == null:
		return
	for child in _model_container.get_children():
		_model_container.remove_child(child)
		child.queue_free()
	_star_topper = null

	var main_col := definition.main_color if definition != null else Color("#3266AD")
	var sec_col := definition.secondary_color if definition != null else Color("#24477C")
	var rib_col := definition.ribbon_color if definition != null else Color("#DCE9F5")
	var acc_col := definition.accent_color if definition != null else Color("#83C9FF")
	var sz := definition.box_size if definition != null else Vector3(0.56, 0.54, 0.56)
	var rarity: int = definition.rarity if definition != null else GiftDefinitionScript.GiftRarity.COMMON
	var p_count := definition.particle_count if definition != null else 12

	var bevel_mesh := _get_beveled_unit_box_mesh()

	# Materials tuned for GL Compatibility (rich satin paper, antique metallic ribbon, restrained glow)
	var wrap_mat := StandardMaterial3D.new()
	wrap_mat.albedo_color = main_col
	wrap_mat.roughness = 0.42 if rarity == GiftDefinitionScript.GiftRarity.LEGENDARY else 0.56
	wrap_mat.metallic = 0.36 if rarity == GiftDefinitionScript.GiftRarity.LEGENDARY else 0.06
	wrap_mat.metallic_specular = 0.58 if rarity == GiftDefinitionScript.GiftRarity.LEGENDARY else 0.34
	wrap_mat.rim_enabled = true
	wrap_mat.rim = 0.36
	wrap_mat.rim_tint = 0.42
	if rarity == GiftDefinitionScript.GiftRarity.LEGENDARY:
		wrap_mat.emission_enabled = true
		wrap_mat.emission = acc_col
		wrap_mat.emission_energy_multiplier = 0.16

	var lid_shade_mat := StandardMaterial3D.new()
	lid_shade_mat.albedo_color = sec_col
	lid_shade_mat.roughness = 0.62
	lid_shade_mat.metallic = 0.22 if rarity == GiftDefinitionScript.GiftRarity.LEGENDARY else 0.04
	lid_shade_mat.rim_enabled = true
	lid_shade_mat.rim = 0.25

	var ribbon_mat := StandardMaterial3D.new()
	ribbon_mat.albedo_color = rib_col
	ribbon_mat.roughness = 0.32
	ribbon_mat.metallic = 0.34 if rarity != GiftDefinitionScript.GiftRarity.LEGENDARY else 0.16
	ribbon_mat.metallic_specular = 0.65
	ribbon_mat.emission_enabled = true
	ribbon_mat.emission = acc_col.lerp(rib_col, 0.65)
	ribbon_mat.emission_energy_multiplier = 0.24 if rarity == GiftDefinitionScript.GiftRarity.LEGENDARY else 0.12

	var accent_trim_mat := StandardMaterial3D.new()
	accent_trim_mat.albedo_color = acc_col
	accent_trim_mat.roughness = 0.26
	accent_trim_mat.metallic = 0.48
	accent_trim_mat.emission_enabled = true
	accent_trim_mat.emission = acc_col
	accent_trim_mat.emission_energy_multiplier = 0.55 if rarity == GiftDefinitionScript.GiftRarity.LEGENDARY else 0.26

	# 1. Softly beveled main box body
	var body_h := sz.y * 0.78
	var body_mi := MeshInstance3D.new()
	body_mi.name = "GiftBody"
	body_mi.mesh = bevel_mesh
	body_mi.material_override = wrap_mat
	body_mi.scale = Vector3(sz.x, body_h, sz.z)
	body_mi.position = Vector3(0.0, body_h * 0.5, 0.0)
	body_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_model_container.add_child(body_mi)

	# 2. Recessed dark secondary shadow collar right beneath the overhanging lid
	var collar_mi := MeshInstance3D.new()
	collar_mi.name = "LidShadowCollar"
	collar_mi.mesh = bevel_mesh
	collar_mi.material_override = lid_shade_mat
	collar_mi.scale = Vector3(sz.x * 1.015, sz.y * 0.06, sz.z * 1.015)
	collar_mi.position = Vector3(0.0, body_h - 0.015, 0.0)
	collar_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_model_container.add_child(collar_mi)

	# 3. Overhanging decorative beveled lid
	var lid_h := sz.y * 0.24
	var lid_y := body_h + lid_h * 0.42
	var lid_mi := MeshInstance3D.new()
	lid_mi.name = "GiftLid"
	lid_mi.mesh = bevel_mesh
	lid_mi.material_override = wrap_mat
	lid_mi.scale = Vector3(sz.x * 1.09, lid_h, sz.z * 1.09)
	lid_mi.position = Vector3(0.0, lid_y, 0.0)
	lid_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_model_container.add_child(lid_mi)

	# 4. Crossing satin ribbons wrapping body + lid cleanly (zero Z-fighting)
	var rib_w := sz.x * (0.19 if rarity == GiftDefinitionScript.GiftRarity.LEGENDARY else 0.16)
	var full_h := lid_y + lid_h * 0.5
	var rib_box := BoxMesh.new()
	rib_box.size = Vector3(1.0, 1.0, 1.0)

	var rib_x := MeshInstance3D.new()
	rib_x.name = "RibbonX"
	rib_x.mesh = rib_box
	rib_x.material_override = ribbon_mat
	rib_x.scale = Vector3(sz.x * 1.115, full_h + 0.018, rib_w)
	rib_x.position = Vector3(0.0, full_h * 0.5 + 0.004, 0.0)
	rib_x.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_model_container.add_child(rib_x)

	var rib_z := MeshInstance3D.new()
	rib_z.name = "RibbonZ"
	rib_z.mesh = rib_box
	rib_z.material_override = ribbon_mat
	rib_z.scale = Vector3(rib_w, full_h + 0.022, sz.z * 1.115)
	rib_z.position = Vector3(0.0, full_h * 0.5 + 0.005, 0.0)
	rib_z.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_model_container.add_child(rib_z)

	# 5. Rarity-specific architectural & bow silhouette details
	var bow_root := Node3D.new()
	bow_root.name = "RibbonBow"
	bow_root.position = Vector3(0.0, full_h + 0.02, 0.0)
	_model_container.add_child(bow_root)

	var knot := MeshInstance3D.new()
	knot.name = "BowKnot"
	knot.mesh = bevel_mesh
	knot.material_override = ribbon_mat
	knot.scale = Vector3(rib_w * 1.18, rib_w * 0.92, rib_w * 1.18)
	knot.position = Vector3(0.0, rib_w * 0.36, 0.0)
	knot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bow_root.add_child(knot)

	var loop_torus := TorusMesh.new()
	loop_torus.inner_radius = 0.042
	loop_torus.outer_radius = 0.088
	loop_torus.rings = 14
	loop_torus.ring_segments = 6

	if rarity == GiftDefinitionScript.GiftRarity.COMMON:
		# BLUE GIFT: Classic crisp 2-loop Victorian bow + angled ribbon tails + frosty crystal accent
		for side in [-1.0, 1.0]:
			var loop := MeshInstance3D.new()
			loop.mesh = loop_torus
			loop.material_override = ribbon_mat
			loop.position = Vector3(side * 0.115, 0.08, 0.0)
			loop.rotation_degrees = Vector3(90.0, 0.0, side * -24.0)
			loop.scale = Vector3(1.25, 0.72, 1.05)
			loop.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			bow_root.add_child(loop)

			var tail := MeshInstance3D.new()
			tail.mesh = rib_box
			tail.material_override = ribbon_mat
			tail.scale = Vector3(0.14, 0.018, 0.065)
			tail.position = Vector3(side * 0.12, 0.015, 0.075)
			tail.rotation_degrees = Vector3(0.0, side * -28.0, side * -12.0)
			tail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			bow_root.add_child(tail)

	elif rarity == GiftDefinitionScript.GiftRarity.RARE:
		# RED GIFT: Festive wide box + antique gold lid rim piping + lush 4-loop rosette bow
		var lid_rim := MeshInstance3D.new()
		lid_rim.name = "GoldLidTrim"
		lid_rim.mesh = bevel_mesh
		lid_rim.material_override = ribbon_mat
		lid_rim.scale = Vector3(sz.x * 1.12, 0.028, sz.z * 1.12)
		lid_rim.position = Vector3(0.0, lid_y - lid_h * 0.40, 0.0)
		lid_rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_model_container.add_child(lid_rim)

		for k in range(4):
			var ang := float(k) * (PI * 0.5) + PI * 0.25
			var loop := MeshInstance3D.new()
			loop.mesh = loop_torus
			loop.material_override = ribbon_mat
			loop.position = Vector3(cos(ang) * 0.125, 0.088, sin(ang) * 0.125)
			loop.rotation = Vector3(PI * 0.5, -ang, -0.35)
			loop.scale = Vector3(1.32, 0.78, 1.12)
			loop.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			bow_root.add_child(loop)

	else:
		# GOLDEN GIFT: Royal golden corner edge trims + ornate double-tier bow + miniature floating golden star topper!
		var corner_post := BoxMesh.new()
		corner_post.size = Vector3(0.055, body_h + 0.02, 0.055)
		for sx in [-1.0, 1.0]:
			for sz_sign in [-1.0, 1.0]:
				var post := MeshInstance3D.new()
				post.mesh = corner_post
				post.material_override = accent_trim_mat
				post.position = Vector3(sx * sz.x * 0.495, body_h * 0.5, sz_sign * sz.z * 0.495)
				post.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				_model_container.add_child(post)

		var top_frame := MeshInstance3D.new()
		top_frame.name = "RoyalGoldRim"
		top_frame.mesh = bevel_mesh
		top_frame.material_override = accent_trim_mat
		top_frame.scale = Vector3(sz.x * 1.135, 0.036, sz.z * 1.135)
		top_frame.position = Vector3(0.0, lid_y + lid_h * 0.36, 0.0)
		top_frame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_model_container.add_child(top_frame)

		for k in range(4):
			var ang := float(k) * (PI * 0.5) + PI * 0.25
			var loop := MeshInstance3D.new()
			loop.mesh = loop_torus
			loop.material_override = ribbon_mat
			loop.position = Vector3(cos(ang) * 0.145, 0.095, sin(ang) * 0.145)
			loop.rotation = Vector3(PI * 0.5, -ang, -0.40)
			loop.scale = Vector3(1.42, 0.85, 1.18)
			loop.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			bow_root.add_child(loop)

		_star_topper = Node3D.new()
		_star_topper.name = "LegendaryStarTopper"
		_star_topper.position = Vector3(0.0, 0.25, 0.0)
		var star_mi := MeshInstance3D.new()
		star_mi.mesh = _get_star_mesh()
		star_mi.material_override = accent_trim_mat
		star_mi.scale = Vector3.ONE * 0.15
		star_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_star_topper.add_child(star_mi)
		bow_root.add_child(_star_topper)

	# 6. Ground indicator rings, contact shadow, soft aura, vertical sparkle beam, world icon, particles
	_ensure_world_indicators(acc_col, rarity, p_count)


func _ensure_world_indicators(accent: Color, rarity: int, p_count: int) -> void:
	if _contact_shadow == null:
		_contact_shadow = VisualPolish.create_contact_shadow(0.68, 0.48, Color(0.04, 0.04, 0.07, 1.0), "GiftContactShadow")
		_contact_shadow.position = Vector3(0.0, 0.018, 0.0)
		add_child(_contact_shadow)

	if _ground_ring == null:
		var ring_plane := PlaneMesh.new()
		ring_plane.size = Vector2(2.15, 2.15)
		_ground_ring_mat = StandardMaterial3D.new()
		_ground_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_ground_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_ground_ring_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		_ground_ring_mat.albedo_texture = VisualPolish.get_hero_ring_texture()
		_ground_ring_mat.render_priority = 2
		ring_plane.material = _ground_ring_mat
		_ground_ring = MeshInstance3D.new()
		_ground_ring.name = "GroundIndicatorRing"
		_ground_ring.mesh = ring_plane
		_ground_ring.position = Vector3(0.0, 0.032, 0.0)
		_ground_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_ground_ring)
	_ground_ring_mat.albedo_color = Color(accent.r, accent.g, accent.b, 0.72)

	if _ground_inner_ring == null:
		var inner_torus := TorusMesh.new()
		inner_torus.inner_radius = 0.62
		inner_torus.outer_radius = 0.70
		inner_torus.rings = 24
		inner_torus.ring_segments = 6
		_ground_inner_mat = StandardMaterial3D.new()
		_ground_inner_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_ground_inner_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_ground_inner_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_ground_inner_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		inner_torus.material = _ground_inner_mat
		_ground_inner_ring = MeshInstance3D.new()
		_ground_inner_ring.name = "GroundInnerHalo"
		_ground_inner_ring.mesh = inner_torus
		_ground_inner_ring.position = Vector3(0.0, 0.045, 0.0)
		_ground_inner_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_ground_inner_ring)
	_ground_inner_mat.albedo_color = Color(accent.r, accent.g, accent.b, 0.36)

	if _aura_sprite == null:
		_aura_sprite = VisualPolish.create_soft_glow_sprite(1.85, accent, 0.25, "GiftMagicalAura")
		_aura_mat = _aura_sprite.mesh.surface_get_material(0) as StandardMaterial3D
		_aura_sprite.position = Vector3(0.0, 0.36, 0.0)
		_visual_root.add_child(_aura_sprite)
	var aura_size := 2.35 if rarity == GiftDefinitionScript.GiftRarity.LEGENDARY else (1.95 if rarity == GiftDefinitionScript.GiftRarity.RARE else 1.72)
	(_aura_sprite.mesh as QuadMesh).size = Vector2(aura_size, aura_size)
	_aura_mat.albedo_color = Color(accent.r, accent.g, accent.b, 0.32 if rarity == GiftDefinitionScript.GiftRarity.LEGENDARY else 0.22)

	if _vertical_beam == null:
		# Soft billboard vertical shimmer sprite using soft radial glow texture (zero harsh polygon edges in FP!)
		var beam_quad := QuadMesh.new()
		beam_quad.size = Vector2(1.15, 2.55)
		_vertical_beam_mat = StandardMaterial3D.new()
		_vertical_beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_vertical_beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_vertical_beam_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_vertical_beam_mat.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
		_vertical_beam_mat.billboard_keep_scale = true
		_vertical_beam_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		_vertical_beam_mat.albedo_texture = VisualPolish.get_soft_glow_texture()
		beam_quad.material = _vertical_beam_mat
		_vertical_beam = MeshInstance3D.new()
		_vertical_beam.name = "VerticalSparkleColumn"
		_vertical_beam.mesh = beam_quad
		_vertical_beam.position = Vector3(0.0, 1.20, 0.0)
		_vertical_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_vertical_beam)
	_vertical_beam_mat.albedo_color = Color(accent.r, accent.g, accent.b, 0.14 if rarity == GiftDefinitionScript.GiftRarity.LEGENDARY else 0.09)

	if _icon_label == null:
		_icon_label = Label3D.new()
		_icon_label.name = "GiftWorldIcon"
		_icon_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_icon_label.no_depth_test = false
		_icon_label.font_size = 56
		_icon_label.outline_size = 10
		_icon_label.outline_modulate = Color(0.05, 0.08, 0.14, 0.90)
		_icon_label.pixel_size = 0.0068
		_icon_label.position = Vector3(0.0, 1.28, 0.0)
		add_child(_icon_label)
	_icon_label.text = definition.hud_icon_symbol if definition != null else "✦"
	_icon_label.modulate = accent.lightened(0.22)

	# Lightweight bounded CPUParticles3D (trail, idle sparkles, landing/pickup burst)
	var sparkle_mesh: Mesh = null
	if rarity == GiftDefinitionScript.GiftRarity.LEGENDARY:
		sparkle_mesh = _get_star_mesh().duplicate()
	else:
		var sm := SphereMesh.new()
		sm.radius = 0.032
		sm.height = 0.064
		sm.radial_segments = 6
		sm.rings = 3
		sparkle_mesh = sm

	var pmat := StandardMaterial3D.new()
	pmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	pmat.albedo_color = Color(accent.r, accent.g, accent.b, 0.88)
	if sparkle_mesh is PrimitiveMesh:
		(sparkle_mesh as PrimitiveMesh).material = pmat
	elif sparkle_mesh is ArrayMesh and (sparkle_mesh as ArrayMesh).get_surface_count() > 0:
		(sparkle_mesh as ArrayMesh).surface_set_material(0, pmat)

	if _trail_particles == null:
		_trail_particles = CPUParticles3D.new()
		_trail_particles.name = "FlightTrailParticles"
		_trail_particles.local_coords = false
		_trail_particles.amount = 14
		_trail_particles.lifetime = 0.55
		_trail_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		_trail_particles.emission_sphere_radius = 0.18
		_trail_particles.direction = Vector3(0.0, 1.0, 0.0)
		_trail_particles.spread = 45.0
		_trail_particles.gravity = Vector3(0.0, -0.6, 0.0)
		_trail_particles.initial_velocity_min = 0.25
		_trail_particles.initial_velocity_max = 0.75
		_trail_particles.scale_amount_min = 0.04 if rarity == GiftDefinitionScript.GiftRarity.LEGENDARY else 0.55
		_trail_particles.scale_amount_max = 0.08 if rarity == GiftDefinitionScript.GiftRarity.LEGENDARY else 1.10
		_trail_particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_visual_root.add_child(_trail_particles)
	_trail_particles.mesh = sparkle_mesh
	_trail_particles.scale_amount_min = 0.045 if rarity == GiftDefinitionScript.GiftRarity.LEGENDARY else 0.55
	_trail_particles.scale_amount_max = 0.085 if rarity == GiftDefinitionScript.GiftRarity.LEGENDARY else 1.15

	if _idle_particles == null:
		_idle_particles = CPUParticles3D.new()
		_idle_particles.name = "IdleSparkleParticles"
		_idle_particles.emitting = false
		_idle_particles.lifetime = 1.65
		_idle_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
		_idle_particles.emission_ring_axis = Vector3.UP
		_idle_particles.emission_ring_radius = 0.62
		_idle_particles.emission_ring_inner_radius = 0.24
		_idle_particles.emission_ring_height = 0.30
		_idle_particles.direction = Vector3(0.0, 1.0, 0.0)
		_idle_particles.spread = 22.0
		_idle_particles.gravity = Vector3(0.0, 0.14, 0.0)
		_idle_particles.initial_velocity_min = 0.24
		_idle_particles.initial_velocity_max = 0.56
		_idle_particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_idle_particles)
	_idle_particles.position = Vector3(0.0, 0.25, 0.0)
	_idle_particles.amount = clampi(p_count, 8, 20)
	_idle_particles.mesh = sparkle_mesh
	_idle_particles.scale_amount_min = 0.045 if rarity == GiftDefinitionScript.GiftRarity.LEGENDARY else 0.55
	_idle_particles.scale_amount_max = 0.095 if rarity == GiftDefinitionScript.GiftRarity.LEGENDARY else 1.10

	if _burst_particles == null:
		_burst_particles = CPUParticles3D.new()
		_burst_particles.name = "GiftBurstParticles"
		_burst_particles.one_shot = true
		_burst_particles.explosiveness = 0.92
		_burst_particles.emitting = false
		_burst_particles.amount = 18
		_burst_particles.lifetime = 0.65
		_burst_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		_burst_particles.emission_sphere_radius = 0.24
		_burst_particles.direction = Vector3(0.0, 0.85, 0.0)
		_burst_particles.spread = 95.0
		_burst_particles.gravity = Vector3(0.0, -3.4, 0.0)
		_burst_particles.initial_velocity_min = 1.4
		_burst_particles.initial_velocity_max = 3.2
		_burst_particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_burst_particles)
	_burst_particles.mesh = sparkle_mesh
	_burst_particles.scale_amount_min = 0.05 if rarity == GiftDefinitionScript.GiftRarity.LEGENDARY else 0.65
	_burst_particles.scale_amount_max = 0.11 if rarity == GiftDefinitionScript.GiftRarity.LEGENDARY else 1.25


## Lightweight softly-beveled low-poly unit box ArrayMesh (shared across all gifts).
static func _get_beveled_unit_box_mesh() -> ArrayMesh:
	if _cached_bevel_box_mesh != null:
		return _cached_bevel_box_mesh

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Construct a clean chamfered/beveled box using 3 intersecting tapered bands + smooth normals
	var b := 0.075
	var h := 0.5
	var ih := h - b
	# 6 main faces + 12 edge bevel strips + 8 corner bevel triangles
	# Main flat faces
	_add_quad(st, Vector3(-ih, h, -ih), Vector3(ih, h, -ih), Vector3(ih, h, ih), Vector3(-ih, h, ih)) # +Y
	_add_quad(st, Vector3(-ih, -h, ih), Vector3(ih, -h, ih), Vector3(ih, -h, -ih), Vector3(-ih, -h, -ih)) # -Y
	_add_quad(st, Vector3(-ih, ih, h), Vector3(ih, ih, h), Vector3(ih, -ih, h), Vector3(-ih, -ih, h)) # +Z
	_add_quad(st, Vector3(ih, ih, -h), Vector3(-ih, ih, -h), Vector3(-ih, -ih, -h), Vector3(ih, -ih, -h)) # -Z
	_add_quad(st, Vector3(h, ih, ih), Vector3(h, ih, -ih), Vector3(h, -ih, -ih), Vector3(h, -ih, ih)) # +X
	_add_quad(st, Vector3(-h, ih, -ih), Vector3(-h, ih, ih), Vector3(-h, -ih, ih), Vector3(-h, -ih, -ih)) # -X

	# Top 4 bevel strips
	_add_quad(st, Vector3(-ih, h, ih), Vector3(ih, h, ih), Vector3(ih, ih, h), Vector3(-ih, ih, h))
	_add_quad(st, Vector3(ih, h, -ih), Vector3(-ih, h, -ih), Vector3(-ih, ih, -h), Vector3(ih, ih, -h))
	_add_quad(st, Vector3(ih, h, ih), Vector3(ih, h, -ih), Vector3(h, ih, -ih), Vector3(h, ih, ih))
	_add_quad(st, Vector3(-ih, h, -ih), Vector3(-ih, h, ih), Vector3(-h, ih, ih), Vector3(-h, ih, -ih))

	# Bottom 4 bevel strips
	_add_quad(st, Vector3(-ih, -ih, h), Vector3(ih, -ih, h), Vector3(ih, -h, ih), Vector3(-ih, -h, ih))
	_add_quad(st, Vector3(ih, -ih, -h), Vector3(-ih, -ih, -h), Vector3(-ih, -h, -ih), Vector3(ih, -h, -ih))
	_add_quad(st, Vector3(h, -ih, ih), Vector3(h, -ih, -ih), Vector3(ih, -h, -ih), Vector3(ih, -h, ih))
	_add_quad(st, Vector3(-h, -ih, -ih), Vector3(-h, -ih, ih), Vector3(-ih, -h, ih), Vector3(-ih, -h, -ih))

	# Vertical 4 corner bevel strips
	_add_quad(st, Vector3(ih, ih, h), Vector3(h, ih, ih), Vector3(h, -ih, ih), Vector3(ih, -ih, h))
	_add_quad(st, Vector3(h, ih, -ih), Vector3(ih, ih, -h), Vector3(ih, -ih, -h), Vector3(h, -ih, -ih))
	_add_quad(st, Vector3(-ih, ih, -h), Vector3(-h, ih, -ih), Vector3(-h, -ih, -ih), Vector3(-ih, -ih, -h))
	_add_quad(st, Vector3(-h, ih, ih), Vector3(-ih, ih, h), Vector3(-ih, -ih, h), Vector3(-h, -ih, ih))

	# 8 corner bevel triangles
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz_s in [-1.0, 1.0]:
				var vx := Vector3(sx * h, sy * ih, sz_s * ih)
				var vy := Vector3(sx * ih, sy * h, sz_s * ih)
				var vz := Vector3(sx * ih, sy * ih, sz_s * h)
				var n := Vector3(sx, sy, sz_s).normalized()
				var tri_n := (vy - vx).cross(vz - vx)
				if tri_n.dot(n) >= 0.0:
					_add_tri(st, vx, vy, vz)
				else:
					_add_tri(st, vx, vz, vy)

	st.generate_normals()
	_cached_bevel_box_mesh = st.commit()
	return _cached_bevel_box_mesh


## Lightweight 3D 5-point Christmas star mesh for the Golden Gift topper & legendary star particles.
static func _get_star_mesh() -> ArrayMesh:
	if _cached_star_mesh != null:
		return _cached_star_mesh

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pts: Array[Vector3] = []
	var outer_r := 1.0
	var inner_r := 0.42
	for i in range(10):
		var a := float(i) * (TAU / 10.0) - PI * 0.5
		var r := outer_r if i % 2 == 0 else inner_r
		pts.append(Vector3(cos(a) * r, -sin(a) * r, 0.0))

	var front := Vector3(0.0, 0.0, 0.28)
	var back := Vector3(0.0, 0.0, -0.28)
	for i in range(10):
		var p0 := pts[i]
		var p1 := pts[(i + 1) % 10]
		_add_tri(st, front, p0, p1)
		_add_tri(st, back, p1, p0)

	st.generate_normals()
	_cached_star_mesh = st.commit()
	return _cached_star_mesh


static func _add_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	st.set_uv(Vector2(0.0, 0.0))
	st.add_vertex(a)
	st.set_uv(Vector2(1.0, 0.0))
	st.add_vertex(b)
	st.set_uv(Vector2(1.0, 1.0))
	st.add_vertex(c)
	st.set_uv(Vector2(0.0, 0.0))
	st.add_vertex(a)
	st.set_uv(Vector2(1.0, 1.0))
	st.add_vertex(c)
	st.set_uv(Vector2(0.0, 1.0))
	st.add_vertex(d)


static func _add_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	st.set_uv(Vector2(0.5, 0.5))
	st.add_vertex(a)
	st.set_uv(Vector2(1.0, 0.0))
	st.add_vertex(b)
	st.set_uv(Vector2(0.0, 1.0))
	st.add_vertex(c)


static func _ease_in_out_quad(t: float) -> float:
	var x := clampf(t, 0.0, 1.0)
	return 2.0 * x * x if x < 0.5 else 1.0 - pow(-2.0 * x + 2.0, 2.0) * 0.5
