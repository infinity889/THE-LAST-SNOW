class_name SnowGlobeController
extends Node3D

## Controls the broken magical snow globe's residual Christmas magic after the
## introductory cinematic. Recharges automatically on a single authoritative
## 20-second timer during active gameplay (paused during INTRO, PAUSED, VICTORY,
## and DEFEAT), visually building internal illumination and frost motes before
## releasing a localized, generous snow pulse on nearby accessible floor cells.

const VisualPolish := preload("res://scripts/visuals/visual_polish_helper.gd")

enum GlobeState {
	DORMANT,
	CHARGING,
	READY,
	PULSING,
}

signal state_changed(previous_state: GlobeState, new_state: GlobeState)
signal recharge_updated(time_remaining: float, interval: float, progress: float, state: GlobeState)
signal pulse_anticipation_started()
signal snow_pulse_triggered(added_snow: float, pulse_count: int)

@export_group("Recharge & Snow Pulse Balance")
@export var recharge_interval: float = 20.0
@export var pulse_snow_amount: float = 220.0
@export var pulse_radius: float = 14.0
@export var pulse_max_cell_fill: float = 1.0
@export var anticipation_window: float = 3.0
@export var pulse_visual_duration: float = 1.5

@export_group("Lighting & VFX Tuning")
@export var dormant_light_energy: float = 0.38
@export var min_charge_light_energy: float = 0.55
@export var max_charge_light_energy: float = 1.45
@export var anticipation_light_energy: float = 2.15
@export var pulse_flash_light_energy: float = 3.25
@export var min_charge_light_range: float = 5.4
@export var max_charge_light_range: float = 7.8
@export var pulse_flash_light_range: float = 9.4

var state: GlobeState = GlobeState.DORMANT
var time_remaining: float = 20.0
var pulse_count: int = 0

var _parlor: RoomEnvironment = null
var _snow_grid: SnowGridSystem = null
var _gameplay_active_check: Callable = Callable()
var _globe_origin: Vector3 = Vector3(-8.2, 1.45, 9.6)

var _anticipation_fired: bool = false
var _pulse_visual_timer: float = 0.0
var _visual_time: float = 0.0
var _last_reported_sec: int = -1

# Lightweight GL Compatibility visual nodes (never repair broken glass)
var _core_halo: MeshInstance3D = null
var _core_halo_mat: StandardMaterial3D = null
var _pulse_ring: MeshInstance3D = null
var _pulse_ring_mat: StandardMaterial3D = null
var _charge_particles: CPUParticles3D = null
var _pulse_snow_burst: CPUParticles3D = null
var _room_snow_shower: CPUParticles3D = null


func configure(
	parlor: RoomEnvironment,
	snow_grid: SnowGridSystem,
	gameplay_active_cb: Callable = Callable()
) -> void:
	_parlor = parlor
	_snow_grid = snow_grid
	_gameplay_active_check = gameplay_active_cb
	if _parlor != null and _parlor.has_method("get_marker_position"):
		var origin := _parlor.get_marker_position("SnowGlobe_Magic_Origin")
		if origin != Vector3.ZERO:
			_globe_origin = origin
	_ensure_visuals()
	reset_state()


## Resets the snow globe to pre-cinematic DORMANT state (clean restart/intro).
func reset_state() -> void:
	_set_state(GlobeState.DORMANT)
	time_remaining = maxf(1.0, recharge_interval)
	pulse_count = 0
	_anticipation_fired = false
	_pulse_visual_timer = 0.0
	_visual_time = 0.0
	_last_reported_sec = -1
	_hide_active_effects()
	recharge_updated.emit(time_remaining, recharge_interval, 0.0, state)


## Begins the authoritative 20-second recharge cycle once gameplay starts.
## Idempotent: calling again while already CHARGING/READY/PULSING does not
## duplicate timers or prematurely reset an in-progress cycle unless force_reset is true.
func activate_recharge(force_reset: bool = false) -> void:
	if not force_reset and state != GlobeState.DORMANT:
		return
	time_remaining = maxf(1.0, recharge_interval)
	_anticipation_fired = false
	_pulse_visual_timer = 0.0
	_last_reported_sec = -1
	_set_state(GlobeState.CHARGING)
	if _charge_particles != null:
		_charge_particles.emitting = true
	_update_charge_visuals()
	recharge_updated.emit(time_remaining, recharge_interval, get_recharge_progress(), state)


func get_globe_origin() -> Vector3:
	return _globe_origin


func get_recharge_progress() -> float:
	if state == GlobeState.DORMANT:
		return 0.0
	if state == GlobeState.READY or state == GlobeState.PULSING:
		return 1.0
	var interval := maxf(0.1, recharge_interval)
	return clampf(1.0 - (time_remaining / interval), 0.0, 1.0)


func is_in_anticipation() -> bool:
	return state == GlobeState.CHARGING and time_remaining <= anticipation_window


func _process(delta: float) -> void:
	if delta <= 0.0:
		return
	if is_inside_tree() and get_tree().paused:
		return
	step_globe(delta)


## Deterministic tick method (callable directly in headless tests as well as _process).
func step_globe(delta: float) -> void:
	if delta <= 0.0 or state == GlobeState.DORMANT:
		return
	if _gameplay_active_check.is_valid() and not bool(_gameplay_active_check.call()):
		return

	_visual_time += delta

	match state:
		GlobeState.CHARGING:
			time_remaining = maxf(0.0, time_remaining - delta)
			if not _anticipation_fired and time_remaining <= anticipation_window and time_remaining > 0.0:
				_anticipation_fired = true
				pulse_anticipation_started.emit()

			_update_charge_visuals()

			var sec_ceil := int(ceilf(time_remaining))
			if sec_ceil != _last_reported_sec:
				_last_reported_sec = sec_ceil
				recharge_updated.emit(time_remaining, recharge_interval, get_recharge_progress(), state)

			if time_remaining <= 0.0001:
				_set_state(GlobeState.READY)
				trigger_magical_pulse()

		GlobeState.READY:
			trigger_magical_pulse()

		GlobeState.PULSING:
			_pulse_visual_timer += delta
			_update_pulse_visuals()
			if _pulse_visual_timer >= pulse_visual_duration:
				_pulse_visual_timer = 0.0
				time_remaining = maxf(1.0, recharge_interval)
				_anticipation_fired = false
				_last_reported_sec = -1
				if _pulse_ring != null:
					_pulse_ring.visible = false
				_set_state(GlobeState.CHARGING)
				_update_charge_visuals()
				recharge_updated.emit(time_remaining, recharge_interval, 0.0, state)


## Triggers the finite localized magical snow pulse around the broken snow globe.
## Preserves broken glass state; never regenerates the entire room; never spills
## snow elsewhere if nearby floor cells are already full.
func trigger_magical_pulse() -> float:
	if state == GlobeState.DORMANT:
		return 0.0

	_set_state(GlobeState.PULSING)
	_pulse_visual_timer = 0.0
	pulse_count += 1

	var added := 0.0
	if _snow_grid != null and is_instance_valid(_snow_grid):
		var floor_origin := Vector3(_globe_origin.x, 0.0, _globe_origin.z)
		if _snow_grid.has_method("add_snow_localized"):
			added = float(_snow_grid.add_snow_localized(
				floor_origin,
				pulse_radius,
				pulse_snow_amount,
				true,
				pulse_max_cell_fill
			))
		else:
			added = float(_snow_grid.add_snow_in_radius(
				floor_origin,
				pulse_radius,
				pulse_snow_amount,
				pulse_max_cell_fill
			))

	if _pulse_snow_burst != null:
		_pulse_snow_burst.global_position = _globe_origin + Vector3(0.0, 0.15, 0.0)
		_pulse_snow_burst.restart()
		_pulse_snow_burst.emitting = true

	if _room_snow_shower != null:
		_room_snow_shower.restart()
		_room_snow_shower.emitting = true

	if _pulse_ring != null:
		_pulse_ring.visible = true
		_pulse_ring.global_position = Vector3(_globe_origin.x, 0.22, _globe_origin.z)

	_update_pulse_visuals()
	recharge_updated.emit(0.0, recharge_interval, 1.0, state)
	snow_pulse_triggered.emit(added, pulse_count)
	return added


func _update_charge_visuals() -> void:
	var progress := get_recharge_progress()
	var in_anticipation := is_in_anticipation()
	var pulse_speed := 6.8 if in_anticipation else lerpf(1.6, 3.2, progress)
	var breath := 0.5 + 0.5 * sin(_visual_time * pulse_speed)

	var energy := lerpf(min_charge_light_energy, max_charge_light_energy, progress)
	var range_val := lerpf(min_charge_light_range, max_charge_light_range, progress)
	if in_anticipation:
		var ant_t := clampf(1.0 - (time_remaining / maxf(0.1, anticipation_window)), 0.0, 1.0)
		energy = lerpf(max_charge_light_energy, anticipation_light_energy, ant_t) + breath * 0.28
		range_val = lerpf(max_charge_light_range, max_charge_light_range + 1.0, ant_t)
	else:
		energy += breath * lerpf(0.06, 0.18, progress)

	if _parlor != null and is_instance_valid(_parlor):
		_parlor.set_globe_magic_light(energy, range_val)

	if _core_halo != null and _core_halo_mat != null:
		_core_halo.visible = true
		var halo_alpha := lerpf(0.08, 0.28, progress)
		if in_anticipation:
			halo_alpha = lerpf(0.28, 0.44, 1.0 - clampf(time_remaining / maxf(0.1, anticipation_window), 0.0, 1.0)) + breath * 0.06
		_core_halo_mat.albedo_color = Color(0.56, 0.88, 1.0, clampf(halo_alpha, 0.05, 0.48))
		var sc := lerpf(0.75, 1.18, progress) + breath * 0.06
		_core_halo.scale = Vector3.ONE * sc

	if _charge_particles != null:
		_charge_particles.emitting = true
		_charge_particles.speed_scale = lerpf(0.55, 1.45, progress) + (0.35 if in_anticipation else 0.0)


func _update_pulse_visuals() -> void:
	var u := clampf(_pulse_visual_timer / maxf(0.1, pulse_visual_duration), 0.0, 1.0)
	var ease_out := 1.0 - pow(1.0 - u, 3.0)

	# Controlled localized cyan flash that settles smoothly back to low charge glow
	if _parlor != null and is_instance_valid(_parlor):
		var flash_e := lerpf(pulse_flash_light_energy, min_charge_light_energy, ease_out)
		var flash_r := lerpf(pulse_flash_light_range, min_charge_light_range, ease_out)
		_parlor.set_globe_magic_light(flash_e, flash_r)

	if _core_halo != null and _core_halo_mat != null:
		_core_halo.visible = true
		_core_halo_mat.albedo_color = Color(0.65, 0.94, 1.0, lerpf(0.52, 0.08, ease_out))
		_core_halo.scale = Vector3.ONE * lerpf(1.38, 0.75, ease_out)

	if _pulse_ring != null and _pulse_ring_mat != null:
		var ring_r := lerpf(1.25, pulse_radius, ease_out)
		var ring_a := clampf((1.0 - u) * 0.62, 0.0, 0.65)
		_pulse_ring.visible = ring_a > 0.015
		_pulse_ring.global_position = Vector3(_globe_origin.x, 0.22, _globe_origin.z)
		_pulse_ring.scale = Vector3(ring_r, 1.0, ring_r)
		_pulse_ring_mat.albedo_color = Color(0.52, 0.88, 1.0, ring_a)
		_pulse_ring_mat.emission_energy_multiplier = 1.6 * (1.0 - u)


func _hide_active_effects() -> void:
	if _core_halo != null:
		_core_halo.visible = false
	if _pulse_ring != null:
		_pulse_ring.visible = false
	if _charge_particles != null:
		_charge_particles.emitting = false
	if _pulse_snow_burst != null:
		_pulse_snow_burst.emitting = false
	if _room_snow_shower != null:
		_room_snow_shower.emitting = false


func _ensure_visuals() -> void:
	var host: Node = _parlor.get_node_or_null("Effects") if _parlor != null else self
	if host == null:
		host = self

	if _core_halo == null:
		_core_halo = VisualPolish.create_soft_glow_sprite(
			1.45,
			Color(0.56, 0.88, 1.0, 1.0),
			0.16,
			"SnowGlobeChargeHalo"
		)
		_core_halo_mat = _core_halo.mesh.surface_get_material(0) as StandardMaterial3D
		_core_halo.visible = false
		host.add_child(_core_halo)
	_core_halo.position = _globe_origin + Vector3(0.0, 0.16, 0.0)

	if _pulse_ring == null:
		var torus := TorusMesh.new()
		torus.inner_radius = 0.94
		torus.outer_radius = 1.0
		torus.rings = 28
		torus.ring_segments = 6
		_pulse_ring_mat = StandardMaterial3D.new()
		_pulse_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_pulse_ring_mat.albedo_color = Color(0.52, 0.88, 1.0, 0.55)
		_pulse_ring_mat.emission_enabled = true
		_pulse_ring_mat.emission = Color(0.42, 0.84, 1.0, 1.0)
		_pulse_ring_mat.emission_energy_multiplier = 1.35
		torus.material = _pulse_ring_mat

		_pulse_ring = MeshInstance3D.new()
		_pulse_ring.name = "SnowGlobePulseRing"
		_pulse_ring.mesh = torus
		_pulse_ring.visible = false
		_pulse_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		host.add_child(_pulse_ring)
	_pulse_ring.position = Vector3(_globe_origin.x, 0.22, _globe_origin.z)

	if _charge_particles == null:
		var mote := SphereMesh.new()
		mote.radius = 0.024
		mote.height = 0.048
		mote.radial_segments = 6
		mote.rings = 3
		var mmat := StandardMaterial3D.new()
		mmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		mmat.albedo_color = Color(0.64, 0.90, 1.0, 0.52)
		mote.material = mmat

		_charge_particles = CPUParticles3D.new()
		_charge_particles.name = "SnowGlobeRechargeMotes"
		_charge_particles.emitting = false
		_charge_particles.amount = 14
		_charge_particles.lifetime = 2.0
		_charge_particles.mesh = mote
		_charge_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		_charge_particles.emission_sphere_radius = 0.82
		_charge_particles.direction = Vector3(0.0, 1.0, 0.0)
		_charge_particles.spread = 38.0
		_charge_particles.gravity = Vector3(0.0, 0.14, 0.0)
		_charge_particles.initial_velocity_min = 0.18
		_charge_particles.initial_velocity_max = 0.45
		_charge_particles.scale_amount_min = 0.5
		_charge_particles.scale_amount_max = 1.0
		host.add_child(_charge_particles)
	_charge_particles.position = _globe_origin + Vector3(0.0, 0.12, 0.0)

	if _pulse_snow_burst == null:
		var flake := SphereMesh.new()
		flake.radius = 0.075
		flake.height = 0.15
		flake.radial_segments = 6
		flake.rings = 4
		var fmat := StandardMaterial3D.new()
		fmat.albedo_color = Color(0.92, 0.96, 1.0, 0.95)
		fmat.roughness = 0.90
		fmat.emission_enabled = true
		fmat.emission = Color(0.50, 0.85, 1.0, 1.0)
		fmat.emission_energy_multiplier = 0.35
		flake.material = fmat

		_pulse_snow_burst = CPUParticles3D.new()
		_pulse_snow_burst.name = "SnowGlobePulseBurst"
		_pulse_snow_burst.one_shot = true
		_pulse_snow_burst.explosiveness = 0.82
		_pulse_snow_burst.emitting = false
		_pulse_snow_burst.amount = 64
		_pulse_snow_burst.lifetime = 1.5
		_pulse_snow_burst.mesh = flake
		_pulse_snow_burst.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
		_pulse_snow_burst.emission_ring_axis = Vector3.UP
		_pulse_snow_burst.emission_ring_radius = 1.9
		_pulse_snow_burst.emission_ring_inner_radius = 0.85
		_pulse_snow_burst.emission_ring_height = 0.35
		_pulse_snow_burst.direction = Vector3(0.0, 0.82, 0.0)
		_pulse_snow_burst.spread = 88.0
		_pulse_snow_burst.gravity = Vector3(0.0, -5.4, 0.0)
		_pulse_snow_burst.initial_velocity_min = 3.2
		_pulse_snow_burst.initial_velocity_max = 8.8
		_pulse_snow_burst.scale_amount_min = 0.7
		_pulse_snow_burst.scale_amount_max = 1.6
		host.add_child(_pulse_snow_burst)
	_pulse_snow_burst.position = _globe_origin + Vector3(0.0, 0.15, 0.0)

	if _room_snow_shower == null:
		var shower_flake := SphereMesh.new()
		shower_flake.radius = 0.065
		shower_flake.height = 0.13
		shower_flake.radial_segments = 5
		shower_flake.rings = 3
		var sfmat := StandardMaterial3D.new()
		sfmat.albedo_color = Color(0.94, 0.97, 1.0, 0.92)
		sfmat.roughness = 0.90
		sfmat.emission_enabled = true
		sfmat.emission = Color(0.55, 0.88, 1.0, 1.0)
		sfmat.emission_energy_multiplier = 0.30
		shower_flake.material = sfmat

		_room_snow_shower = CPUParticles3D.new()
		_room_snow_shower.name = "SnowGlobeRoomShower"
		_room_snow_shower.one_shot = true
		_room_snow_shower.explosiveness = 0.25
		_room_snow_shower.emitting = false
		_room_snow_shower.amount = 96
		_room_snow_shower.lifetime = 2.0
		_room_snow_shower.mesh = shower_flake
		_room_snow_shower.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		_room_snow_shower.emission_box_extents = Vector3(8.5, 0.4, 7.0)
		_room_snow_shower.direction = Vector3(0.0, -1.0, 0.0)
		_room_snow_shower.spread = 22.0
		_room_snow_shower.gravity = Vector3(0.0, -3.4, 0.0)
		_room_snow_shower.initial_velocity_min = 1.2
		_room_snow_shower.initial_velocity_max = 2.8
		_room_snow_shower.scale_amount_min = 0.55
		_room_snow_shower.scale_amount_max = 1.35
		host.add_child(_room_snow_shower)
	_room_snow_shower.position = Vector3(_globe_origin.x + 2.5, 5.8, _globe_origin.z - 3.5)


func _set_state(next_state: GlobeState) -> void:
	if state == next_state:
		return
	var prev := state
	state = next_state
	state_changed.emit(prev, next_state)
