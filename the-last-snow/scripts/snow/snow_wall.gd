class_name SnowWall
extends StaticBody3D

## Defensive compacted snow fortification wall.
## Supports two modes while preserving 100% compatibility with existing systems:
## 1. Legacy slot mode (`setup()`): used by game.tscn / BuildingSystem (frees on collapse).
## 2. Castle defensive perimeter mode (`setup_castle_wall()`): persistent defensive slot
##    around the toy castle with 100 HP, sculpted low-poly battlements, 5 visual damage
##    states, cinematic rise animation, snow-based repair (+25 HP / 1 snowball), safe
##    restoration (50 HP / 2 snowballs), fireplace heat vulnerability, and contextual
##    health indicator.

const GameConfigScript := preload("res://scripts/data/game_config.gd")
const VisualPolish := preload("res://scripts/visuals/visual_polish_helper.gd")

const EPSILON := 0.001

signal hp_changed(current: float, maximum: float)
signal wall_damaged(wall: Node3D, damage: float, remaining_hp: float)
signal wall_repaired(wall: Node3D, restored_hp: float, new_hp: float)
signal wall_restored(wall: Node3D, new_hp: float)
signal wall_destroyed(wall: Node3D, returned_mass: float)
signal wall_melted(wall: Node3D)

@export var config: Resource

@export_group("Castle Defense Properties")
@export var max_health: float = 100.0
@export var repair_amount: float = 25.0
@export var restore_health_amount: float = 50.0
@export var repair_cost: int = 1
@export var restore_cost: int = 2
@export var wall_width: float = 4.35
@export var wall_height: float = 1.05
@export var wall_depth: float = 0.86
@export var heat_melt_damage_rate: float = 4.5

var max_hp: float = 60.0
var current_hp: float = 60.0
var current_health: float = 100.0
var initial_mass: float = 25.0
var current_mass: float = 25.0
var destroyed_state: bool = false
var wall_slot_id: String = ""
var display_name_ru: String = "СНЕЖНАЯ СТЕНА"

var _snow_grid: Node = null
var _slot: Node = null
var _is_destroyed: bool = false
var _persistent_slot_mode: bool = false
var _is_formed: bool = true
var _formation_progress: float = 1.0
var _restore_anim_timer: float = 0.0
var _restore_anim_duration: float = 0.52
var _repair_bounce_timer: float = 0.0
var _recent_damage_timer: float = 0.0
var _is_highlighted: bool = false
var _player_near: bool = false
var _damage_tier: int = 0
var _visual_time: float = 0.0

var _visuals: Node3D = null
var _collision_shape: CollisionShape3D = null

# Castle mode sculpted visuals (built lazily in setup_castle_wall)
var _castle_visuals_root: Node3D = null
var _wall_body_mesh: MeshInstance3D = null
var _wall_body_mat: StandardMaterial3D = null
var _merlons: Array[MeshInstance3D] = []
var _crack_groups: Array[Node3D] = []
var _destroyed_rubble: Node3D = null
var _target_highlight: MeshInstance3D = null
var _target_highlight_mat: StandardMaterial3D = null
var _health_bar_root: Node3D = null
var _health_bar_quad: MeshInstance3D = null
var _health_bar_mat: ShaderMaterial = null
var _hide_world_bar_for_hud: bool = false
var _formation_particles: CPUParticles3D = null
var _sparkle_particles: CPUParticles3D = null
var _impact_particles: CPUParticles3D = null

static var _cached_rampart_mesh: ArrayMesh = null
static var _cached_merlon_mesh: ArrayMesh = null
static var _cached_rubble_mesh: ArrayMesh = null


func _ready() -> void:
	if config == null:
		config = GameConfigScript.new()
	_collision_shape = get_node_or_null("CollisionShape3D") as CollisionShape3D
	_visuals = get_node_or_null("Visuals") as Node3D
	if not _persistent_slot_mode:
		collision_layer = GameConfigScript.LAYER_BUILDINGS
		collision_mask = 0
	if not is_in_group(&"snow_walls"):
		add_to_group(&"snow_walls")
	if not is_in_group(&"meltable"):
		add_to_group(&"meltable")
	_sync_visuals()


func _process(delta: float) -> void:
	if not _persistent_slot_mode or delta <= 0.0:
		return
	_visual_time += delta

	if _recent_damage_timer > 0.0:
		_recent_damage_timer = maxf(0.0, _recent_damage_timer - delta)

	if _restore_anim_timer > 0.0:
		_restore_anim_timer = maxf(0.0, _restore_anim_timer - delta)
		var u := 1.0 - (_restore_anim_timer / maxf(0.05, _restore_anim_duration))
		_apply_rise_transform(u)
		if _restore_anim_timer <= 0.0:
			_apply_rise_transform(1.0)

	if _repair_bounce_timer > 0.0:
		_repair_bounce_timer = maxf(0.0, _repair_bounce_timer - delta)
		var b := sin((_repair_bounce_timer / 0.34) * PI)
		if _castle_visuals_root != null and not _is_destroyed:
			_castle_visuals_root.scale.x = 1.0 + b * 0.025
			_castle_visuals_root.scale.z = 1.0 + b * 0.045
		if _repair_bounce_timer <= 0.0 and _castle_visuals_root != null:
			_castle_visuals_root.scale.x = 1.0
			_castle_visuals_root.scale.z = 1.0

	if _target_highlight != null and _target_highlight.visible and _target_highlight_mat != null:
		var pulse := 0.55 + 0.30 * sin(_visual_time * 4.5)
		var base_col := Color(0.95, 0.80, 0.44, pulse) if _is_destroyed else Color(0.56, 0.88, 1.0, pulse)
		_target_highlight_mat.albedo_color = base_col

	_update_world_health_bar()


## Legacy slot setup for game.tscn & test_defense_buildings.gd (preserved 100%).
func setup(snow_grid: Node, slot: Node, cfg: Resource = null) -> void:
	_persistent_slot_mode = false
	_is_formed = true
	_formation_progress = 1.0
	_snow_grid = snow_grid
	_slot = slot
	if cfg != null:
		config = cfg
	elif config == null:
		config = GameConfigScript.new()

	max_hp = float(config.get("wall_max_hp"))
	max_health = max_hp
	current_hp = max_hp
	current_health = current_hp
	initial_mass = float(config.get("wall_cost"))
	current_mass = initial_mass
	_is_destroyed = false
	destroyed_state = false
	collision_layer = GameConfigScript.LAYER_BUILDINGS
	collision_mask = 0
	if _collision_shape != null:
		_collision_shape.disabled = false
	if not is_in_group(&"snow_walls"):
		add_to_group(&"snow_walls")
	if not is_in_group(&"meltable"):
		add_to_group(&"meltable")
	_sync_visuals()


## Configures this SnowWall as one of the four persistent magical castle fortifications.
func setup_castle_wall(
	slot_id: String,
	snow_grid: Node,
	world_pos: Vector3,
	rot_y: float,
	label_ru: String = "СНЕЖНАЯ СТЕНА"
) -> void:
	_persistent_slot_mode = true
	wall_slot_id = slot_id
	display_name_ru = label_ru
	_snow_grid = snow_grid
	_slot = null
	max_health = maxf(1.0, max_health)
	max_hp = max_health
	current_health = max_health
	current_hp = max_health
	initial_mass = 25.0
	current_mass = 25.0
	_is_destroyed = false
	destroyed_state = false
	_is_formed = true
	_formation_progress = 1.0
	_recent_damage_timer = 0.0
	_restore_anim_timer = 0.0
	_repair_bounce_timer = 0.0

	if is_inside_tree():
		global_position = Vector3(world_pos.x, 0.0, world_pos.z)
	else:
		position = Vector3(world_pos.x, 0.0, world_pos.z)
	rotation = Vector3(0.0, rot_y, 0.0)

	# Configure collision shape to match sculpted fortification footprint
	_collision_shape = get_node_or_null("CollisionShape3D") as CollisionShape3D
	if _collision_shape != null:
		var box := BoxShape3D.new()
		box.size = Vector3(wall_width, wall_height, wall_depth)
		_collision_shape.shape = box
		_collision_shape.position = Vector3(0.0, wall_height * 0.5, 0.0)
		_collision_shape.disabled = false

	collision_layer = GameConfigScript.LAYER_BUILDINGS
	collision_mask = 0

	if not is_in_group(&"snow_walls"):
		add_to_group(&"snow_walls")
	if not is_in_group(&"castle_snow_walls"):
		add_to_group(&"castle_snow_walls")
	if not is_in_group(&"parlor_meltable"):
		add_to_group(&"parlor_meltable")

	_ensure_castle_visuals()
	_sync_visuals()


func get_localized_display_name() -> String:
	match wall_slot_id:
		"North":
			return Loc.t(&"wall_north")
		"South":
			return Loc.t(&"wall_south")
		"East":
			return Loc.t(&"wall_east")
		"West":
			return Loc.t(&"wall_west")
		_:
			return Loc.t(&"wall_default")


## Pre-cinematic state: invisible and non-colliding until the snow wave reaches the castle.
func set_pre_cinematic_hidden() -> void:
	if not _persistent_slot_mode:
		return
	_is_formed = false
	_formation_progress = 0.0
	_is_destroyed = false
	destroyed_state = false
	current_health = max_health
	current_hp = max_health
	_recent_damage_timer = 0.0
	_restore_anim_timer = 0.0
	_set_blocking_enabled(false)
	_ensure_castle_visuals()
	if _castle_visuals_root != null:
		_castle_visuals_root.visible = false
	if _destroyed_rubble != null:
		_destroyed_rubble.visible = false
	if _target_highlight != null:
		_target_highlight.visible = false
	if _health_bar_root != null:
		_health_bar_root.visible = false
	if _formation_particles != null:
		_formation_particles.emitting = false


## Drives the opening cinematic rise animation (0.0 -> 1.0) on the actual gameplay wall.
func set_formation_progress(progress: float) -> void:
	if not _persistent_slot_mode:
		return
	_ensure_castle_visuals()
	var prev := _formation_progress
	_formation_progress = clampf(progress, 0.0, 1.0)
	_is_destroyed = false
	destroyed_state = false
	current_health = max_health
	current_hp = max_health

	if _formation_progress <= 0.005:
		if _castle_visuals_root != null:
			_castle_visuals_root.visible = false
		_set_blocking_enabled(false)
		return

	if _castle_visuals_root != null:
		_castle_visuals_root.visible = true
	if _destroyed_rubble != null:
		_destroyed_rubble.visible = false

	_apply_rise_transform(_formation_progress)

	if _formation_particles != null:
		_formation_particles.emitting = _formation_progress > 0.02 and _formation_progress < 0.92

	if _formation_progress >= 0.999 and prev < 0.999:
		finalize_formed_full(true)


## Idempotently sets the wall to its final post-cinematic intact state (100 HP, collision ON).
func finalize_formed_full(play_sparkle: bool = false) -> void:
	if not _persistent_slot_mode:
		return
	_ensure_castle_visuals()
	_is_formed = true
	_formation_progress = 1.0
	_is_destroyed = false
	destroyed_state = false
	_restore_anim_timer = 0.0
	_repair_bounce_timer = 0.0
	_recent_damage_timer = 0.0
	current_health = max_health
	current_hp = max_health
	current_mass = initial_mass
	_set_blocking_enabled(true)
	if _castle_visuals_root != null:
		_castle_visuals_root.visible = true
	if _destroyed_rubble != null:
		_destroyed_rubble.visible = false
	if _formation_particles != null:
		_formation_particles.emitting = false
	_apply_rise_transform(1.0)
	_sync_visuals()
	if play_sparkle and _sparkle_particles != null:
		_sparkle_particles.restart()
		_sparkle_particles.emitting = true
	hp_changed.emit(current_health, max_health)


func is_formed() -> bool:
	return _is_formed


func is_destroyed() -> bool:
	return _is_destroyed


func is_intact() -> bool:
	return _is_formed and not _is_destroyed and current_health > EPSILON


func is_damaged() -> bool:
	return _is_formed and not _is_destroyed and current_health < max_health - EPSILON


func is_full_health() -> bool:
	return _is_formed and not _is_destroyed and current_health >= max_health - EPSILON


func get_health_ratio() -> float:
	if max_health <= EPSILON:
		return 0.0
	return clampf(current_health / max_health, 0.0, 1.0)


func get_damage_tier() -> int:
	return _damage_tier


func set_targeted_highlight(highlighted: bool, player_in_range: bool = false, suppress_world_bar: bool = false) -> void:
	_is_highlighted = highlighted
	_player_near = player_in_range
	_hide_world_bar_for_hud = suppress_world_bar
	if _target_highlight != null:
		_target_highlight.visible = _persistent_slot_mode and _is_formed and highlighted
	if _wall_body_mat != null:
		_wall_body_mat.rim = 0.34 if highlighted else 0.16
		_wall_body_mat.rim_tint = 0.55 if highlighted else 0.32
	_update_world_health_bar()


func take_damage(amount: float) -> void:
	if _is_destroyed or not _is_formed or amount <= 0.0:
		return
	current_hp = maxf(0.0, current_hp - amount)
	current_health = current_hp
	_recent_damage_timer = 3.6
	hp_changed.emit(current_hp, max_hp)
	wall_damaged.emit(self, amount, current_hp)
	_spawn_impact_burst(0.75)
	_sync_visuals()
	if current_hp <= EPSILON:
		_destroy_by_enemies()


## Repairs a partially damaged castle wall (does NOT repair destroyed walls; use restore_wall).
func repair(amount: float = -1.0) -> float:
	if not _persistent_slot_mode or not _is_formed or _is_destroyed:
		return 0.0
	if current_health >= max_health - EPSILON:
		return 0.0
	var heal := repair_amount if amount <= 0.0 else amount
	var prev := current_health
	current_health = minf(max_health, current_health + heal)
	current_hp = current_health
	var restored := current_health - prev
	if restored <= EPSILON:
		return 0.0
	_repair_bounce_timer = 0.34
	_recent_damage_timer = 2.0
	_sync_visuals()
	_spawn_impact_burst(0.85)
	if _sparkle_particles != null:
		_sparkle_particles.restart()
		_sparkle_particles.emitting = true
	hp_changed.emit(current_health, max_health)
	wall_repaired.emit(self, restored, current_health)
	return restored


## Safely restores a destroyed castle wall at its original slot without duplicating nodes.
func restore_wall(restored_hp: float = -1.0) -> bool:
	if not _persistent_slot_mode or not _is_destroyed:
		return false
	var target_hp := clampf(restore_health_amount if restored_hp <= 0.0 else restored_hp, 1.0, max_health)
	_is_destroyed = false
	destroyed_state = false
	_is_formed = true
	current_health = target_hp
	current_hp = target_hp
	current_mass = initial_mass * get_health_ratio()
	_recent_damage_timer = 3.0
	_restore_anim_timer = _restore_anim_duration
	_set_blocking_enabled(true)

	if _castle_visuals_root != null:
		_castle_visuals_root.visible = true
	if _destroyed_rubble != null:
		_destroyed_rubble.visible = false
	_apply_rise_transform(0.08)
	_sync_visuals()
	_spawn_impact_burst(1.1)
	if _sparkle_particles != null:
		_sparkle_particles.restart()
		_sparkle_particles.emitting = true

	hp_changed.emit(current_health, max_health)
	wall_restored.emit(self, current_health)
	return true


## Heat melting interface:
## - In legacy mode (`_persistent_slot_mode == false`): preserves exact mass-based melt & queue_free.
## - In castle wall mode (`_persistent_slot_mode == true`): applies gradual heat HP loss when
##   called by FireplaceHeatController for a wall inside an active fireplace heat zone.
func apply_heat_melt(amount_or_delta: float) -> float:
	if _is_destroyed or not _is_formed or amount_or_delta <= 0.0:
		return 0.0

	if _persistent_slot_mode:
		return apply_fireplace_wall_heat(0.0, amount_or_delta)

	if current_mass <= EPSILON:
		return 0.0
	var rate := float(config.get("melt_rate_wall"))
	var loss := minf(current_mass, rate * amount_or_delta)
	current_mass = maxf(0.0, current_mass - loss)
	if current_mass <= EPSILON:
		loss += current_mass
		current_mass = 0.0

	var max_allowed_hp := max_hp * (current_mass / maxf(EPSILON, initial_mass))
	if current_hp > max_allowed_hp:
		current_hp = max_allowed_hp
		current_health = current_hp
		hp_changed.emit(current_hp, max_hp)

	_sync_visuals()

	if current_mass <= EPSILON:
		_melt_away()

	return loss


## Compacted magical snow wall melting inside an active FireplaceHeatController heat zone.
func apply_fireplace_wall_heat(fuel_level: float, delta_seconds: float) -> float:
	if not _persistent_slot_mode or _is_destroyed or not _is_formed or delta_seconds <= 0.0:
		return 0.0
	var mult := lerpf(1.0, 2.35, clampf(fuel_level, 0.0, 1.0))
	var dmg := heat_melt_damage_rate * mult * delta_seconds
	var prev := current_health
	current_health = maxf(0.0, current_health - dmg)
	current_hp = current_health
	_recent_damage_timer = 2.6
	var lost := prev - current_health
	if lost > EPSILON:
		hp_changed.emit(current_health, max_health)
		_sync_visuals()
		if current_health <= EPSILON:
			_collapse_castle_wall(true)
	return lost


func _destroy_by_enemies() -> void:
	if _is_destroyed:
		return
	if _persistent_slot_mode:
		_collapse_castle_wall(false)
		return

	_is_destroyed = true
	destroyed_state = true
	var returned := 0.0
	if _snow_grid != null and is_instance_valid(_snow_grid) and current_mass > EPSILON:
		var ratio := float(config.get("wall_return_ratio"))
		var target_return := current_mass * ratio
		var planned_loss := current_mass - target_return
		var pos := global_position if is_inside_tree() else position
		returned = float(_snow_grid.call("deposit_snow", pos, target_return, 4.0))
		var unplaced := maxf(0.0, target_return - returned)
		_snow_grid.call("record_lost_snow", planned_loss + unplaced)

	current_mass = 0.0
	current_hp = 0.0
	current_health = 0.0
	_release_slot()
	wall_destroyed.emit(self, returned)
	if is_inside_tree():
		queue_free()


func _collapse_castle_wall(by_melting: bool) -> void:
	if _is_destroyed:
		return
	_is_destroyed = true
	destroyed_state = true
	current_hp = 0.0
	current_health = 0.0
	current_mass = 0.0
	_damage_tier = 4
	_set_blocking_enabled(false)
	_spawn_impact_burst(1.35)
	_sync_visuals()
	if by_melting:
		wall_melted.emit(self)
	wall_destroyed.emit(self, 0.0)


func _melt_away() -> void:
	if _is_destroyed:
		return
	if _persistent_slot_mode:
		_collapse_castle_wall(true)
		return
	_is_destroyed = true
	destroyed_state = true
	current_mass = 0.0
	current_hp = 0.0
	current_health = 0.0
	_release_slot()
	wall_melted.emit(self)
	if is_inside_tree():
		queue_free()


func _release_slot() -> void:
	if _slot != null and is_instance_valid(_slot) and _slot.has_method("release"):
		_slot.call("release")
	_slot = null


func _set_blocking_enabled(enabled: bool) -> void:
	collision_layer = GameConfigScript.LAYER_BUILDINGS if enabled else 0
	collision_mask = 0
	if _collision_shape != null:
		_collision_shape.disabled = not enabled


# ==============================================================================
# ORIENTED BOUNDING BOX GEOMETRY HELPERS (Targeting, Enemy Interaction, Safety)
# ==============================================================================

func to_local_xz(world_pos: Vector3) -> Vector2:
	var center := global_position if is_inside_tree() else position
	var rel := Vector3(world_pos.x - center.x, 0.0, world_pos.z - center.z)
	var cos_y := cos(-rotation.y)
	var sin_y := sin(-rotation.y)
	var lx := rel.x * cos_y + rel.z * sin_y
	var lz := -rel.x * sin_y + rel.z * cos_y
	return Vector2(lx, lz)


func get_closest_point_xz(world_pos: Vector3) -> Vector3:
	var lp := to_local_xz(world_pos)
	var hx := wall_width * 0.5
	var hz := wall_depth * 0.5
	var clx := clampf(lp.x, -hx, hx)
	var clz := clampf(lp.y, -hz, hz)
	var cos_y := cos(rotation.y)
	var sin_y := sin(rotation.y)
	var wx := clx * cos_y + clz * sin_y
	var wz := -clx * sin_y + clz * cos_y
	var center := global_position if is_inside_tree() else position
	return Vector3(center.x + wx, 0.0, center.z + wz)


func get_distance_to_surface_xz(world_pos: Vector3) -> float:
	var lp := to_local_xz(world_pos)
	var hx := wall_width * 0.5
	var hz := wall_depth * 0.5
	var dx := maxf(0.0, absf(lp.x) - hx)
	var dz := maxf(0.0, absf(lp.y) - hz)
	return sqrt(dx * dx + dz * dz)


func contains_circle_xz(world_pos: Vector3, radius: float, margin: float = 0.0) -> bool:
	return get_distance_to_surface_xz(world_pos) <= maxf(0.0, radius + margin)


## Segment intersection in XZ against this wall's OBB (used to verify castle LOS / blocking).
func segment_intersects_xz(a: Vector3, b: Vector3, pad: float = 0.15) -> bool:
	var la := to_local_xz(a)
	var lb := to_local_xz(b)
	var hx := wall_width * 0.5 + pad
	var hz := wall_depth * 0.5 + pad
	var d := lb - la
	var tmin := 0.0
	var tmax := 1.0

	if absf(d.x) < 0.00001:
		if la.x < -hx or la.x > hx:
			return false
	else:
		var t1 := (-hx - la.x) / d.x
		var t2 := (hx - la.x) / d.x
		if t1 > t2:
			var tmp := t1
			t1 = t2
			t2 = tmp
		tmin = maxf(tmin, t1)
		tmax = minf(tmax, t2)
		if tmin > tmax:
			return false

	if absf(d.y) < 0.00001:
		if la.y < -hz or la.y > hz:
			return false
	else:
		var t1 := (-hz - la.y) / d.y
		var t2 := (hz - la.y) / d.y
		if t1 > t2:
			var tmp := t1
			t1 = t2
			t2 = tmp
		tmin = maxf(tmin, t1)
		tmax = minf(tmax, t2)
		if tmin > tmax:
			return false

	return tmax >= 0.0 and tmin <= 1.0


## 3D ray vs wall OBB test (works even when destroyed/collision-disabled for FP crosshair targeting).
func ray_intersects_bounds(ray_origin: Vector3, ray_dir: Vector3, max_dist: float) -> float:
	var center := global_position if is_inside_tree() else position
	var inv_basis := Basis(Vector3.UP, -rotation.y)
	var lo := inv_basis * (ray_origin - center)
	var ld := inv_basis * ray_dir
	var min_b := Vector3(-wall_width * 0.5 - 0.15, -0.05, -wall_depth * 0.5 - 0.18)
	var max_b := Vector3(wall_width * 0.5 + 0.15, wall_height + 0.22, wall_depth * 0.5 + 0.18)

	var tmin := 0.0
	var tmax := max_dist
	for axis in range(3):
		var o_a := lo[axis]
		var d_a := ld[axis]
		var b_min := min_b[axis]
		var b_max := max_b[axis]
		if absf(d_a) < 0.00001:
			if o_a < b_min or o_a > b_max:
				return -1.0
		else:
			var t1 := (b_min - o_a) / d_a
			var t2 := (b_max - o_a) / d_a
			if t1 > t2:
				var tmp := t1
				t1 = t2
				t2 = tmp
			tmin = maxf(tmin, t1)
			tmax = minf(tmax, t2)
			if tmin > tmax:
				return -1.0
	return tmin if tmin >= 0.0 and tmin <= max_dist else -1.0


# ==============================================================================
# SCULPTED STYLIZED SNOW FORTIFICATION VISUALS & 5-STATE DAMAGE REPRESENTATION
# ==============================================================================

func _sync_visuals() -> void:
	if not _persistent_slot_mode:
		if _visuals == null or max_hp <= EPSILON:
			return
		var ratio := clampf(current_hp / max_hp, 0.25, 1.0)
		_visuals.scale = Vector3(1.0, ratio, 1.0)
		return

	if _castle_visuals_root == null:
		return

	if not _is_formed:
		_castle_visuals_root.visible = false
		if _destroyed_rubble != null:
			_destroyed_rubble.visible = false
		return

	if _is_destroyed or current_health <= EPSILON:
		_damage_tier = 4
		_castle_visuals_root.visible = false
		if _destroyed_rubble != null:
			_destroyed_rubble.visible = true
		_update_world_health_bar()
		return

	_castle_visuals_root.visible = true
	if _destroyed_rubble != null:
		_destroyed_rubble.visible = false

	var ratio := get_health_ratio()
	var height_scale := 1.0
	if ratio > 0.75:
		_damage_tier = 0
		height_scale = 1.0
	elif ratio > 0.50:
		_damage_tier = 1
		height_scale = 0.96
	elif ratio > 0.25:
		_damage_tier = 2
		height_scale = 0.87
	else:
		_damage_tier = 3
		height_scale = 0.74

	if _restore_anim_timer <= 0.0 and _formation_progress >= 0.999:
		_castle_visuals_root.scale.y = height_scale
		_castle_visuals_root.position.y = 0.0

	# Progressive battlement chipping (readable from both FP and Isometric)
	var merlon_vis := [
		[true, true, true, true],     # Tier 0: 100-76%
		[true, true, true, true],     # Tier 1: 75-51% (light cracks, battlements slightly settled)
		[true, false, true, false],   # Tier 2: 50-26% (missing snow chunks)
		[false, false, true, false],  # Tier 3: 25-1% (severely weakened)
	]
	var vis_arr: Array = merlon_vis[clampi(_damage_tier, 0, 3)]
	for i in range(_merlons.size()):
		if i < vis_arr.size():
			_merlons[i].visible = bool(vis_arr[i])
			_merlons[i].scale.y = 1.0 if _damage_tier == 0 else (0.90 if _damage_tier == 1 else 0.80)

	# Progressive crack groups (0 = none, 1 = light, 2 = medium, 3 = heavy)
	for g_idx in range(_crack_groups.size()):
		_crack_groups[g_idx].visible = (_damage_tier > g_idx)

	# Subtle snow albedo cool-grey deepening as wall weakens
	if _wall_body_mat != null:
		var tint_t := float(_damage_tier) / 3.0
		_wall_body_mat.albedo_color = Color(0.92, 0.95, 0.985, 1.0).lerp(Color(0.76, 0.83, 0.90, 1.0), tint_t * 0.55)

	_update_world_health_bar()


func _apply_rise_transform(u: float) -> void:
	if _castle_visuals_root == null:
		return
	var t := clampf(u, 0.0, 1.0)
	var ease_t := 1.0 - pow(1.0 - t, 3.0)
	var target_y_scale := 1.0
	if _damage_tier == 1:
		target_y_scale = 0.96
	elif _damage_tier == 2:
		target_y_scale = 0.87
	elif _damage_tier == 3:
		target_y_scale = 0.74
	_castle_visuals_root.scale = Vector3(
		lerpf(0.86, 1.0, ease_t),
		lerpf(0.05, target_y_scale, ease_t),
		lerpf(0.55, 1.0, ease_t)
	)
	_castle_visuals_root.position.y = lerpf(-0.14, 0.0, ease_t)


func _update_world_health_bar() -> void:
	if _health_bar_root == null or _health_bar_mat == null:
		return
	if not _persistent_slot_mode or not _is_formed or _hide_world_bar_for_hud:
		_health_bar_root.visible = false
		return
	var ratio := get_health_ratio()
	var is_critical := (not _is_destroyed) and ratio <= 0.30
	var show_bar := (
		_is_highlighted
		or _recent_damage_timer > 0.0
		or (_player_near and (is_damaged() or _is_destroyed))
		or is_critical
	)
	# Never clutter healthy walls with floating UI
	if is_full_health():
		show_bar = false
	_health_bar_root.visible = show_bar
	if not show_bar:
		return

	_health_bar_mat.set_shader_parameter("fill_ratio", ratio)
	var col := Color(0.56, 0.84, 0.98, 0.96)
	if ratio <= 0.25:
		col = Color(0.84, 0.26, 0.30, 0.96)
	elif ratio <= 0.55:
		col = Color(0.88, 0.62, 0.26, 0.96)
	_health_bar_mat.set_shader_parameter("fill_color", col)


func _spawn_impact_burst(intensity: float = 1.0) -> void:
	if _impact_particles == null:
		return
	_impact_particles.initial_velocity_min = 1.4 * intensity
	_impact_particles.initial_velocity_max = 3.6 * intensity
	_impact_particles.restart()
	_impact_particles.emitting = true


func _ensure_castle_visuals() -> void:
	if _castle_visuals_root != null:
		return

	# Hide legacy 3-box scene meshes when running in Castle Defense mode
	if _visuals != null:
		for child in _visuals.get_children():
			if child is Node3D:
				(child as Node3D).visible = false

	var host: Node = _visuals if _visuals != null else self

	_castle_visuals_root = Node3D.new()
	_castle_visuals_root.name = "CastleSnowFortification"
	host.add_child(_castle_visuals_root)

	_wall_body_mat = VisualPolish.create_natural_snowball_material()
	_wall_body_mat.albedo_color = Color(0.92, 0.95, 0.985, 1.0)
	_wall_body_mat.roughness = 0.92
	_wall_body_mat.metallic_specular = 0.14
	_wall_body_mat.rim_enabled = true
	_wall_body_mat.rim = 0.16
	_wall_body_mat.rim_tint = 0.32

	# 1. Sculpted rounded snow rampart body (cached shared geometry)
	_wall_body_mesh = MeshInstance3D.new()
	_wall_body_mesh.name = "SculptedSnowRampart"
	_wall_body_mesh.mesh = _get_or_build_rampart_mesh(wall_width, 0.86, wall_depth)
	_wall_body_mesh.material_override = _wall_body_mat
	_wall_body_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_castle_visuals_root.add_child(_wall_body_mesh)

	# 2. Four handcrafted rounded snow battlements (merlons) along top ridge
	_merlons.clear()
	var merlon_mesh := _get_or_build_merlon_mesh()
	var merlon_xs := [-1.52, -0.52, 0.52, 1.52]
	for i in range(merlon_xs.size()):
		var m := MeshInstance3D.new()
		m.name = "SnowBattlement_%d" % i
		m.mesh = merlon_mesh
		m.material_override = _wall_body_mat
		m.position = Vector3(merlon_xs[i], 0.82, 0.0)
		m.rotation.y = deg_to_rad(-3.5 if i % 2 == 0 else 3.0)
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		_castle_visuals_root.add_child(m)
		_merlons.append(m)

	# 3. Progressive crack / fracture visuals (3 tiers, lightweight unshaded/shaded ice-blue fissures)
	_build_crack_groups(_castle_visuals_root)

	# 4. Destroyed wall rubble & restorable slot outline
	_destroyed_rubble = _build_destroyed_rubble(host)
	_destroyed_rubble.visible = false

	# 5. Subtle target highlight frame on floor around wall
	_target_highlight = _build_target_highlight(host)
	_target_highlight.visible = false

	# 6. Contextual 3D billboard health bar (hidden when healthy & untargeted)
	_build_world_health_bar(host)

	# 7. Lightweight snow formation, sparkle, and impact particles
	_build_wall_particles(host)


func _build_crack_groups(parent_node: Node3D) -> void:
	_crack_groups.clear()
	var crack_mat := StandardMaterial3D.new()
	crack_mat.albedo_color = Color(0.38, 0.49, 0.62, 0.86)
	crack_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	crack_mat.roughness = 0.96
	crack_mat.metallic = 0.0
	crack_mat.metallic_specular = 0.08

	# Fine tapered jagged snow crevices hugging the sloped front/back faces of the rampart
	# (slope tilts inward ~10 deg from bottom z=0.48 to top z=0.36)
	var tier_specs: Array[Array] = [
		# Tier 1 (75-51%): delicate initial hairline snow fractures
		[
			{"pos": Vector3(-0.78, 0.50, 0.415), "len": 0.34, "w": 0.022, "rot_z": 0.68, "face": 1.0},
			{"pos": Vector3(-0.66, 0.38, 0.432), "len": 0.22, "w": 0.018, "rot_z": 1.15, "face": 1.0},
			{"pos": Vector3(0.68, 0.48, -0.415), "len": 0.32, "w": 0.022, "rot_z": -0.62, "face": -1.0},
		],
		# Tier 2 (50-26%): deeper branching fractures + chipped top hollow shadow
		[
			{"pos": Vector3(0.08, 0.56, 0.405), "len": 0.48, "w": 0.032, "rot_z": -0.78, "face": 1.0},
			{"pos": Vector3(0.24, 0.38, 0.432), "len": 0.34, "w": 0.024, "rot_z": -1.25, "face": 1.0},
			{"pos": Vector3(-1.18, 0.44, -0.422), "len": 0.44, "w": 0.030, "rot_z": 0.72, "face": -1.0},
			{"pos": Vector3(1.12, 0.52, 0.412), "len": 0.38, "w": 0.026, "rot_z": 0.55, "face": 1.0},
			{"pos": Vector3(-0.52, 0.84, 0.0), "len": 0.56, "w": 0.26, "rot_z": 0.0, "face": 0.0},
		],
		# Tier 3 (25-1%): major structural snow fissures threatening collapse
		[
			{"pos": Vector3(-0.24, 0.46, 0.420), "len": 0.66, "w": 0.044, "rot_z": 0.92, "face": 1.0},
			{"pos": Vector3(-0.08, 0.28, 0.446), "len": 0.42, "w": 0.034, "rot_z": 0.48, "face": 1.0},
			{"pos": Vector3(0.42, 0.44, -0.422), "len": 0.62, "w": 0.042, "rot_z": -0.86, "face": -1.0},
			{"pos": Vector3(-1.35, 0.50, 0.414), "len": 0.46, "w": 0.034, "rot_z": -0.64, "face": 1.0},
			{"pos": Vector3(1.52, 0.84, 0.0), "len": 0.58, "w": 0.28, "rot_z": 0.0, "face": 0.0},
		],
	]

	for t_idx in range(tier_specs.size()):
		var grp := Node3D.new()
		grp.name = "CrackGroup_%d" % t_idx
		grp.visible = false
		parent_node.add_child(grp)
		for spec in tier_specs[t_idx]:
			var face := float(spec["face"])
			var mi := MeshInstance3D.new()
			if absf(face) < 0.1:
				# Darkened snow-scoop indentation on top where a battlement broke away
				var scoop := CylinderMesh.new()
				scoop.top_radius = float(spec["len"]) * 0.48
				scoop.bottom_radius = float(spec["len"]) * 0.35
				scoop.height = 0.035
				scoop.radial_segments = 8
				scoop.material = crack_mat
				mi.mesh = scoop
				mi.position = spec["pos"]
			else:
				var prism := PrismMesh.new()
				prism.size = Vector3(float(spec["len"]), float(spec["w"]), 0.016)
				prism.material = crack_mat
				mi.mesh = prism
				mi.position = spec["pos"]
				mi.rotation = Vector3(deg_to_rad(-9.5 * face), 0.0, float(spec["rot_z"]))
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			grp.add_child(mi)
		_crack_groups.append(grp)


func _build_destroyed_rubble(parent_node: Node) -> Node3D:
	var root := Node3D.new()
	root.name = "DestroyedRubble"
	parent_node.add_child(root)

	var rubble_mesh := _get_or_build_rubble_mesh()
	var rubble_specs := [
		{"pos": Vector3(-1.65, 0.0, 0.05), "scale": Vector3(0.85, 0.34, 0.72), "rot": 0.25},
		{"pos": Vector3(-0.35, 0.0, -0.10), "scale": Vector3(0.70, 0.22, 0.60), "rot": -0.40},
		{"pos": Vector3(0.85, 0.0, 0.08), "scale": Vector3(0.65, 0.24, 0.55), "rot": 0.55},
		{"pos": Vector3(1.70, 0.0, -0.04), "scale": Vector3(0.82, 0.30, 0.68), "rot": -0.20},
	]
	for i in range(rubble_specs.size()):
		var sp: Dictionary = rubble_specs[i]
		var mi := MeshInstance3D.new()
		mi.name = "RubbleMound_%d" % i
		mi.mesh = rubble_mesh
		mi.material_override = _wall_body_mat
		mi.position = sp["pos"]
		mi.scale = sp["scale"]
		mi.rotation.y = float(sp["rot"])
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)

	# Subtle icy foundation outline so the player can clearly see restorable wall slot
	var outline_mat := StandardMaterial3D.new()
	outline_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	outline_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	outline_mat.albedo_color = Color(0.62, 0.85, 0.98, 0.42)
	var edge_specs := [
		{"pos": Vector3(0.0, 0.04, wall_depth * 0.5), "sz": Vector3(wall_width, 0.02, 0.07)},
		{"pos": Vector3(0.0, 0.04, -wall_depth * 0.5), "sz": Vector3(wall_width, 0.02, 0.07)},
		{"pos": Vector3(-wall_width * 0.5, 0.04, 0.0), "sz": Vector3(0.07, 0.02, wall_depth)},
		{"pos": Vector3(wall_width * 0.5, 0.04, 0.0), "sz": Vector3(0.07, 0.02, wall_depth)},
	]
	for e in edge_specs:
		var bm := BoxMesh.new()
		bm.size = e["sz"]
		bm.material = outline_mat
		var mi := MeshInstance3D.new()
		mi.mesh = bm
		mi.position = e["pos"]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)

	return root


func _build_target_highlight(parent_node: Node) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw := wall_width * 0.5 + 0.16
	var hd := wall_depth * 0.5 + 0.16
	var thick := 0.10
	var strips := [
		[Vector2(-hw, hd - thick), Vector2(hw, hd)],
		[Vector2(-hw, -hd), Vector2(hw, -hd + thick)],
		[Vector2(-hw, -hd + thick), Vector2(-hw + thick, hd - thick)],
		[Vector2(hw - thick, -hd + thick), Vector2(hw, hd - thick)],
	]
	for s in strips:
		var a: Vector2 = s[0]
		var b: Vector2 = s[1]
		var p0 := Vector3(a.x, 0.06, a.y)
		var p1 := Vector3(b.x, 0.06, a.y)
		var p2 := Vector3(b.x, 0.06, b.y)
		var p3 := Vector3(a.x, 0.06, b.y)
		st.add_vertex(p0)
		st.add_vertex(p1)
		st.add_vertex(p2)
		st.add_vertex(p0)
		st.add_vertex(p2)
		st.add_vertex(p3)
	st.generate_normals()

	_target_highlight_mat = StandardMaterial3D.new()
	_target_highlight_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_target_highlight_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_target_highlight_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_target_highlight_mat.albedo_color = Color(0.56, 0.88, 1.0, 0.72)

	var mi := MeshInstance3D.new()
	mi.name = "RepairHighlightFrame"
	mi.mesh = st.commit()
	mi.material_override = _target_highlight_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent_node.add_child(mi)
	return mi


func _build_world_health_bar(parent_node: Node) -> void:
	_health_bar_root = Node3D.new()
	_health_bar_root.name = "WallHealthIndicator"
	_health_bar_root.position = Vector3(0.0, 1.32, 0.0)
	_health_bar_root.visible = false
	parent_node.add_child(_health_bar_root)

	# Single-quad Compatibility-safe billboard health bar (frame + antique gold trim + fill
	# rendered together so fill and frame NEVER misalign at any camera angle).
	var bar_shader := Shader.new()
	bar_shader.code = """
shader_type spatial;
render_mode unshaded, depth_test_disabled, cull_disabled;

uniform float fill_ratio : hint_range(0.0, 1.0) = 1.0;
uniform vec4 fill_color : source_color = vec4(0.56, 0.84, 0.98, 0.96);

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		INV_VIEW_MATRIX[0],
		INV_VIEW_MATRIX[1],
		INV_VIEW_MATRIX[2],
		MODEL_MATRIX[3]
	);
}

void fragment() {
	vec2 uv = UV;
	bool border = (uv.x < 0.025 || uv.x > 0.975 || uv.y < 0.14 || uv.y > 0.86);
	if (border) {
		ALBEDO = vec3(0.847, 0.722, 0.416);
		ALPHA = 0.88;
	} else {
		float inner_x = clamp((uv.x - 0.04) / 0.92, 0.0, 1.0);
		if (inner_x <= fill_ratio && uv.y > 0.22 && uv.y < 0.78) {
			ALBEDO = fill_color.rgb;
			ALPHA = fill_color.a;
		} else {
			ALBEDO = vec3(0.047, 0.075, 0.133);
			ALPHA = 0.86;
		}
	}
}
"""
	_health_bar_mat = ShaderMaterial.new()
	_health_bar_mat.shader = bar_shader
	_health_bar_mat.render_priority = 12

	var quad := QuadMesh.new()
	quad.size = Vector2(1.05, 0.115)
	quad.material = _health_bar_mat

	_health_bar_quad = MeshInstance3D.new()
	_health_bar_quad.name = "BillboardBar"
	_health_bar_quad.mesh = quad
	_health_bar_quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_health_bar_root.add_child(_health_bar_quad)


func _build_wall_particles(parent_node: Node) -> void:
	var puff_mesh := SphereMesh.new()
	puff_mesh.radius = 0.075
	puff_mesh.height = 0.15
	puff_mesh.radial_segments = 6
	puff_mesh.rings = 4
	var puff_mat := StandardMaterial3D.new()
	puff_mat.albedo_color = Color(0.93, 0.97, 1.0, 0.92)
	puff_mat.roughness = 0.92
	puff_mesh.material = puff_mat

	_formation_particles = CPUParticles3D.new()
	_formation_particles.name = "WallFormParticles"
	_formation_particles.emitting = false
	_formation_particles.amount = 16
	_formation_particles.lifetime = 0.75
	_formation_particles.mesh = puff_mesh
	_formation_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_formation_particles.emission_box_extents = Vector3(wall_width * 0.45, 0.18, wall_depth * 0.45)
	_formation_particles.position = Vector3(0.0, 0.28, 0.0)
	_formation_particles.direction = Vector3(0.0, 1.0, 0.0)
	_formation_particles.spread = 45.0
	_formation_particles.gravity = Vector3(0.0, -3.2, 0.0)
	_formation_particles.initial_velocity_min = 1.2
	_formation_particles.initial_velocity_max = 2.6
	_formation_particles.scale_amount_min = 0.45
	_formation_particles.scale_amount_max = 1.05
	parent_node.add_child(_formation_particles)

	var spark_mesh := BoxMesh.new()
	spark_mesh.size = Vector3(0.055, 0.055, 0.055)
	var spark_mat := StandardMaterial3D.new()
	spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	spark_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	spark_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	spark_mat.albedo_color = Color(0.62, 0.90, 1.0, 0.85)
	spark_mesh.material = spark_mat

	_sparkle_particles = CPUParticles3D.new()
	_sparkle_particles.name = "WallMagicSparkles"
	_sparkle_particles.one_shot = true
	_sparkle_particles.explosiveness = 0.78
	_sparkle_particles.emitting = false
	_sparkle_particles.amount = 14
	_sparkle_particles.lifetime = 0.85
	_sparkle_particles.mesh = spark_mesh
	_sparkle_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_sparkle_particles.emission_box_extents = Vector3(wall_width * 0.46, 0.35, wall_depth * 0.42)
	_sparkle_particles.position = Vector3(0.0, 0.65, 0.0)
	_sparkle_particles.direction = Vector3(0.0, 1.0, 0.0)
	_sparkle_particles.spread = 65.0
	_sparkle_particles.gravity = Vector3(0.0, 0.25, 0.0)
	_sparkle_particles.initial_velocity_min = 0.5
	_sparkle_particles.initial_velocity_max = 1.6
	parent_node.add_child(_sparkle_particles)

	_impact_particles = CPUParticles3D.new()
	_impact_particles.name = "WallImpactParticles"
	_impact_particles.one_shot = true
	_impact_particles.explosiveness = 0.90
	_impact_particles.emitting = false
	_impact_particles.amount = 16
	_impact_particles.lifetime = 0.62
	_impact_particles.mesh = puff_mesh
	_impact_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_impact_particles.emission_box_extents = Vector3(wall_width * 0.38, 0.32, wall_depth * 0.38)
	_impact_particles.position = Vector3(0.0, 0.55, 0.0)
	_impact_particles.direction = Vector3(0.0, 0.85, 0.0)
	_impact_particles.spread = 80.0
	_impact_particles.gravity = Vector3(0.0, -9.2, 0.0)
	_impact_particles.initial_velocity_min = 1.5
	_impact_particles.initial_velocity_max = 3.8
	_impact_particles.scale_amount_min = 0.5
	_impact_particles.scale_amount_max = 1.15
	parent_node.add_child(_impact_particles)


## Procedural stylized low-poly compacted snow rampart mesh:
## rounded irregular edges, wider snow-drift base skirt, subtle horizontal snow
## layering, and pale-blue crevice vertex shading. Cached once across all 4 walls.
static func _get_or_build_rampart_mesh(width: float, height: float, depth: float) -> ArrayMesh:
	if _cached_rampart_mesh != null:
		return _cached_rampart_mesh
	_cached_rampart_mesh = _build_sculpted_snow_block(width, height, depth, 14, 5, 4, true)
	return _cached_rampart_mesh


static func _get_or_build_merlon_mesh() -> ArrayMesh:
	if _cached_merlon_mesh != null:
		return _cached_merlon_mesh
	_cached_merlon_mesh = _build_sculpted_snow_block(0.76, 0.30, 0.68, 5, 3, 3, false)
	return _cached_merlon_mesh


static func _get_or_build_rubble_mesh() -> ArrayMesh:
	if _cached_rubble_mesh != null:
		return _cached_rubble_mesh
	_cached_rubble_mesh = _build_sculpted_snow_block(1.1, 0.55, 0.95, 6, 3, 4, true)
	return _cached_rubble_mesh


static func _build_sculpted_snow_block(
	width: float,
	height: float,
	depth: float,
	seg_x: int,
	seg_y: int,
	seg_z: int,
	has_drift_skirt: bool
) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var hx := width * 0.5
	var hz := depth * 0.5

	# Build a closed sculpted box by subdividing all 6 faces and applying deterministic
	# rounded snow pillowing + subtle organic drift irregularity to every vertex.
	var eval_pt := func(u: float, v: float, w: float) -> Dictionary:
		# u in [-1, 1] along X, v in [0, 1] along Y, w in [-1, 1] along Z
		# Rounded corners & gentle taper from wider base drift to softer crest
		var taper_z := lerpf(1.16 if has_drift_skirt else 1.04, 0.80, pow(v, 0.85))
		var taper_x := lerpf(1.04 if has_drift_skirt else 1.01, 0.93, pow(v, 1.15))

		# Rounded edge softening near ends & top crest
		var end_round := 1.0 - 0.14 * pow(absf(u), 3.2)
		var top_round := 1.0 - 0.10 * pow(maxf(0.0, v - 0.65) / 0.35, 2.0) * (absf(w) * 0.7 + absf(u) * 0.3)

		var x := u * hx * taper_x
		var z := w * hz * taper_z * end_round
		var y := v * height * top_round

		# Subtle organic compacted snow layering & hand-packed bumps
		var layer_ridge := sin(v * PI * 3.0) * 0.024 * (1.0 - absf(v - 0.5) * 1.4)
		var n1 := sin(x * 1.9 + z * 2.1 + v * 2.4) * 0.036
		var n2 := cos(x * 3.7 - z * 3.2 + 0.8) * 0.018
		var edge_mask := clampf(v * 2.5, 0.0, 1.0) # keep bottom sitting cleanly on floor
		z += (layer_ridge + n1 + n2) * signf(w) * edge_mask if absf(w) > 0.15 else 0.0
		y += (n1 * 0.65 + n2 * 0.45) * edge_mask
		x += n2 * 0.5 * signf(u) * edge_mask if absf(u) > 0.15 else 0.0

		# Soft winter shading: bright snowy top crest, pale ice-blue crevices/skirt
		var crest := clampf(0.84 + v * 0.16 + n1 * 0.9, 0.78, 1.0)
		var col := Color(crest * 0.955, crest * 0.985, minf(1.0, crest * 1.03), 1.0)
		return {
			"pos": Vector3(x, maxf(0.0, y), z),
			"uv": Vector2((x + hx) * 0.55, (y + z) * 0.55),
			"col": col,
		}

	var emit_quad := func(a: Dictionary, b: Dictionary, c: Dictionary, d: Dictionary) -> void:
		for pt in [a, b, c, a, c, d]:
			st.set_color(pt["col"])
			st.set_uv(pt["uv"])
			st.add_vertex(pt["pos"])

	# Front (+Z) and Back (-Z) faces
	for iy in range(seg_y):
		var v0 := float(iy) / float(seg_y)
		var v1 := float(iy + 1) / float(seg_y)
		for ix in range(seg_x):
			var u0 := lerpf(-1.0, 1.0, float(ix) / float(seg_x))
			var u1 := lerpf(-1.0, 1.0, float(ix + 1) / float(seg_x))
			# +Z face
			emit_quad.call(eval_pt.call(u0, v0, 1.0), eval_pt.call(u0, v1, 1.0), eval_pt.call(u1, v1, 1.0), eval_pt.call(u1, v0, 1.0))
			# -Z face
			emit_quad.call(eval_pt.call(u1, v0, -1.0), eval_pt.call(u1, v1, -1.0), eval_pt.call(u0, v1, -1.0), eval_pt.call(u0, v0, -1.0))

	# Top (+Y) face
	for iz in range(seg_z):
		var w0 := lerpf(-1.0, 1.0, float(iz) / float(seg_z))
		var w1 := lerpf(-1.0, 1.0, float(iz + 1) / float(seg_z))
		for ix in range(seg_x):
			var u0 := lerpf(-1.0, 1.0, float(ix) / float(seg_x))
			var u1 := lerpf(-1.0, 1.0, float(ix + 1) / float(seg_x))
			emit_quad.call(eval_pt.call(u0, 1.0, w0), eval_pt.call(u1, 1.0, w0), eval_pt.call(u1, 1.0, w1), eval_pt.call(u0, 1.0, w1))

	# Left (-X) and Right (+X) end caps
	for iy in range(seg_y):
		var v0 := float(iy) / float(seg_y)
		var v1 := float(iy + 1) / float(seg_y)
		for iz in range(seg_z):
			var w0 := lerpf(-1.0, 1.0, float(iz) / float(seg_z))
			var w1 := lerpf(-1.0, 1.0, float(iz + 1) / float(seg_z))
			# +X face
			emit_quad.call(eval_pt.call(1.0, v0, w1), eval_pt.call(1.0, v1, w1), eval_pt.call(1.0, v1, w0), eval_pt.call(1.0, v0, w0))
			# -X face
			emit_quad.call(eval_pt.call(-1.0, v0, w0), eval_pt.call(-1.0, v1, w0), eval_pt.call(-1.0, v1, w1), eval_pt.call(-1.0, v0, w1))

	st.generate_normals()
	st.generate_tangents()
	return st.commit()
