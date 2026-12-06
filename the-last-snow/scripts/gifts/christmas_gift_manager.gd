class_name ChristmasGiftManager
extends Node3D

## Authoritative manager for the CHRISTMAS BLESSINGS magical gift system.
## Controls:
## - Single 10-second active-combat gift countdown preserved across waves
## - 3-stage Christmas tree magical activation (Anticipation -> Release -> Recovery)
## - Scripted per-wave gift pools:
##   * Wave 1: Red only (Endless Blizzard)
##   * Wave 2: Blue (65) & Red (30)
##   * Wave 3: Golden only (Christmas Miracle, repeatable)
##   * Boss Battle (Stage 4): All 3 types weighted (Blue 65, Red 30, Golden 5)
## - 16 validated room-wide landing locations with pre-touchdown re-validation
## - Max 1 active uncollected gift on the battlefield with 20-second post-landing lifetime
## - Dispatch of Winter Rush, Endless Blizzard, and Christmas Miracle (+ golden shockwave VFX)
## - Strict state isolation across pause, preparation, boss intro, victory, defeat, and restart

const ChristmasGiftScene := preload("res://scenes/gifts/christmas_gift.tscn")
const GiftDefinitionScript := preload("res://scripts/gifts/gift_definition.gd")
const ChristmasGiftScript := preload("res://scripts/gifts/christmas_gift.gd")
const PlayerBuffControllerScript := preload("res://scripts/gifts/player_buff_controller.gd")
const BlueGiftRes := preload("res://resources/gifts/blue_gift.tres")
const RedGiftRes := preload("res://resources/gifts/red_gift.tres")
const GoldenGiftRes := preload("res://resources/gifts/golden_gift.tres")
const VisualPolish := preload("res://scripts/visuals/visual_polish_helper.gd")

enum TreeMagicStage {
	IDLE = 0,
	ANTICIPATION = 1,
	RELEASE_RECOVERY = 2,
}

signal countdown_updated(time_remaining: float, interval: float, is_combat_ticking: bool, is_charging: bool)
signal tree_activation_started()
signal gift_spawned(gift: ChristmasGiftScript, definition: GiftDefinitionScript, landing_pos: Vector3)
signal gift_landed(gift: ChristmasGiftScript, definition: GiftDefinitionScript, landing_pos: Vector3)
signal gift_collected(definition: GiftDefinitionScript, result_summary: Dictionary)
signal gift_expired(definition: GiftDefinitionScript)
signal christmas_miracle_triggered(defeated_ordinary_count: int, boss_damage_dealt: float)

@export_group("Spawn & Timing")
@export var gift_spawn_interval: float = 10.0
@export var gift_lifetime: float = 20.0
@export var max_active_gifts: int = 1
@export var anticipation_duration: float = 1.2
@export var recovery_duration: float = 0.85

@export_group("Landing Clearance")
@export var arena_edge_margin: float = 1.25
@export var furniture_extra_margin: float = 0.55
@export var wall_clearance_margin: float = 1.05
@export var player_clearance_margin: float = 2.6
@export var enemy_clearance_margin: float = 1.35

@export_group("Gift Definitions")
@export var gift_definitions: Array[Resource] = []
## Scripted per-wave gift type pools keyed by wave stage (1=Wave 1, 2=Wave 2, 3=Wave 3, 4=Boss Battle).
## Stages not listed fall back to all definitions passing min_wave and max_spawns_per_run.
@export var wave_gift_pools: Dictionary = {
	1: [GiftDefinitionScript.GiftType.RED_ENDLESS_BLIZZARD],
	2: [
		GiftDefinitionScript.GiftType.BLUE_WINTER_RUSH,
		GiftDefinitionScript.GiftType.RED_ENDLESS_BLIZZARD,
	],
	3: [GiftDefinitionScript.GiftType.GOLDEN_CHRISTMAS_MIRACLE],
	4: [
		GiftDefinitionScript.GiftType.BLUE_WINTER_RUSH,
		GiftDefinitionScript.GiftType.RED_ENDLESS_BLIZZARD,
		GiftDefinitionScript.GiftType.GOLDEN_CHRISTMAS_MIRACLE,
	],
}

@export_group("Validated Landing Locations")
@export var landing_positions: Array[Vector3] = [
	Vector3(-5.2, 0.0, 7.6),    # Near magical snow globe
	Vector3(-10.8, 0.0, 5.2),   # Southwest corridor between tree, globe & rocking horse
	Vector3(-10.5, 0.0, -1.5),  # West lane between rocking horse & wooden train
	Vector3(-11.2, 0.0, -7.8),  # Northwest near Mouse Entrance A & sofa
	Vector3(-6.8, 0.0, -9.2),   # North-west in front of sofa & grandfather clock
	Vector3(-0.8, 0.0, -8.8),   # North open arena between clock & toy cabinet
	Vector3(5.5, 0.0, -8.8),    # North-east between toy cabinet & armchair
	Vector3(10.6, 0.0, -8.2),   # Northeast near Mouse Entrance B & side table
	Vector3(11.8, 0.0, -3.4),   # Near broken East window snow accumulation zone
	Vector3(9.6, 0.0, 1.8),     # East battlefield approaching fireplace
	Vector3(9.4, 0.0, 6.8),     # Near fireplace hearth (tactical heat-zone risk)
	Vector3(7.2, 0.0, 10.2),    # South-east open floor (clear of SE presents)
	Vector3(3.4, 0.0, 8.6),     # South-east near Mouse Entrance C & castle south
	Vector3(-3.6, 0.0, 9.2),    # South-west between Mouse Entrance C & snow globe
	Vector3(-7.2, 0.0, -3.2),   # Mid-west open battlefield around castle
	Vector3(7.0, 0.0, -2.8),    # Mid-east open battlefield around castle
]

# Decorative SE presents exclusion (from RoomEnvironment visual layout)
const SE_PRESENTS_POS := Vector3(14.1, 0.0, 10.6)
const SE_PRESENTS_RADIUS := 2.25

var time_until_next_gift: float = 10.0
var golden_gift_spawned_this_run: bool = false
var total_gifts_spawned: int = 0
var total_gifts_collected: int = 0
var tree_stage: TreeMagicStage = TreeMagicStage.IDLE
var active_gift: ChristmasGiftScript = null

var _parlor: RoomEnvironment = null
var _buff_controller: PlayerBuffControllerScript = null
var _player: NutcrackerController = null
var _enemies_container: Node3D = null
var _effects_root: Node3D = null
var _audio: ParlorAudioController = null
var _combat_active_check: Callable = Callable()
var _wave_stage_getter: Callable = Callable()
var _active_boss_getter: Callable = Callable()

var _arena_bounds: Rect2 = Rect2(-16.5, -13.5, 33.0, 27.0)
var _exclusion_zones: Array[Dictionary] = []
var _spawn_counts_by_id: Dictionary = {}
var _recent_landing_indices: Array[int] = []
var _rng := RandomNumberGenerator.new()

var _session_id: int = 1
var _anticipation_announced: bool = false
var _recovery_elapsed: float = 0.0
var _last_reported_sec: int = -1
var _last_reported_combat: bool = false

# Lightweight GL Compatibility Christmas Tree & Legendary Shockwave VFX nodes
var _tree_charge_particles: CPUParticles3D = null
var _tree_release_burst: CPUParticles3D = null
var _shockwave_ring: MeshInstance3D = null
var _shockwave_ring_mat: StandardMaterial3D = null
var _shockwave_inner_ring: MeshInstance3D = null
var _shockwave_inner_mat: StandardMaterial3D = null
var _shockwave_particles: CPUParticles3D = null
var _shockwave_active: bool = false
var _shockwave_elapsed: float = 0.0
var _shockwave_duration: float = 1.25
var _shockwave_origin: Vector3 = Vector3.ZERO
var _enemy_flash_pool: Array[MeshInstance3D] = []
var _enemy_flash_timers: PackedFloat32Array = PackedFloat32Array()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_rng.randomize()
	_ensure_default_definitions()


func configure(
	parlor: RoomEnvironment,
	buff_controller: PlayerBuffControllerScript,
	player: NutcrackerController,
	enemies_container: Node3D,
	audio: ParlorAudioController,
	combat_active_cb: Callable,
	wave_stage_cb: Callable,
	active_boss_cb: Callable = Callable()
) -> void:
	_parlor = parlor
	_buff_controller = buff_controller
	_player = player
	_enemies_container = enemies_container
	_audio = audio
	_combat_active_check = combat_active_cb
	_wave_stage_getter = wave_stage_cb
	_active_boss_getter = active_boss_cb
	_effects_root = parlor.get_node_or_null("Effects") as Node3D if parlor != null else null

	if _parlor != null:
		_arena_bounds = _parlor.get_arena_bounds()
		_exclusion_zones = _parlor.get_furniture_exclusion_zones()

	_ensure_default_definitions()
	_ensure_vfx_nodes()
	reset_all()


func _ensure_default_definitions() -> void:
	if gift_definitions.is_empty():
		gift_definitions = [BlueGiftRes, RedGiftRes, GoldenGiftRes]


func set_random_seed(seed_value: int) -> void:
	_rng.seed = seed_value


func get_definition_by_type(gift_type: int) -> GiftDefinitionScript:
	_ensure_default_definitions()
	for def in gift_definitions:
		var gdef := def as GiftDefinitionScript
		if gdef != null and gdef.gift_type == gift_type:
			return gdef
	return null


func get_active_gift_count() -> int:
	if active_gift != null and is_instance_valid(active_gift) and active_gift.is_active_in_world():
		return 1
	return 0


func is_combat_spawning_enabled() -> bool:
	if _combat_active_check.is_valid():
		return bool(_combat_active_check.call())
	return false


func get_current_wave_stage() -> int:
	if _wave_stage_getter.is_valid():
		return int(_wave_stage_getter.call())
	return 1


## Completely resets the gift system for a brand-new game or restart.
func reset_all() -> void:
	_session_id += 1
	time_until_next_gift = maxf(1.0, gift_spawn_interval)
	golden_gift_spawned_this_run = false
	total_gifts_spawned = 0
	total_gifts_collected = 0
	_spawn_counts_by_id.clear()
	_recent_landing_indices.clear()
	_last_reported_sec = -1
	_last_reported_combat = false

	_cancel_tree_activation()
	_clear_active_gift_immediately()
	_stop_shockwave_vfx()
	countdown_updated.emit(time_until_next_gift, gift_spawn_interval, false, false)


## Called when a combat wave ends and enters preparation:
## - Cancels pending tree activation effects
## - Removes uncollected or flying gifts safely
## - PRESERVES remaining spawn countdown (never resets between waves!)
func on_combat_wave_ended() -> void:
	_cancel_tree_activation()
	_clear_active_gift_immediately()
	_last_reported_sec = -1
	countdown_updated.emit(time_until_next_gift, gift_spawn_interval, false, false)


## Called when entering Boss Intro: pauses spawning & clears any uncollected gift safely.
func on_boss_intro_started() -> void:
	_cancel_tree_activation()
	_clear_active_gift_immediately()
	_last_reported_sec = -1
	countdown_updated.emit(time_until_next_gift, gift_spawn_interval, false, false)


## Called on Victory Cinematic, Victory, Defeat, or Main Menu:
## Cancels everything and restores original Christmas tree lighting immediately.
func on_terminal_or_menu_entered() -> void:
	_session_id += 1
	_cancel_tree_activation()
	_clear_active_gift_immediately()
	_stop_shockwave_vfx()
	_last_reported_sec = -1
	countdown_updated.emit(time_until_next_gift, gift_spawn_interval, false, false)


func _process(delta: float) -> void:
	if delta <= 0.0:
		return
	if is_inside_tree() and get_tree().paused:
		return
	step_gift_manager(delta)


## Deterministic tick method (works in runtime _process and headless automated tests).
func step_gift_manager(delta: float) -> void:
	if delta <= 0.0:
		return

	_step_shockwave_vfx(delta)
	_step_tree_recovery(delta)

	var combat_active := is_combat_spawning_enabled()
	if not combat_active:
		if tree_stage == TreeMagicStage.ANTICIPATION:
			_cancel_tree_activation()
		if _last_reported_combat:
			_last_reported_combat = false
			countdown_updated.emit(time_until_next_gift, gift_spawn_interval, false, false)
		return

	# Clean up stale reference if gift finished dissolving
	if active_gift != null and (not is_instance_valid(active_gift) or not active_gift.is_active_in_world()):
		active_gift = null

	var can_spawn_more := get_active_gift_count() < max_active_gifts

	if can_spawn_more:
		time_until_next_gift = maxf(0.0, time_until_next_gift - delta)

		# Stage 1 — Anticipation (~1.2s before the 10s release moment)
		if time_until_next_gift <= anticipation_duration and time_until_next_gift > 0.0:
			if tree_stage != TreeMagicStage.ANTICIPATION:
				tree_stage = TreeMagicStage.ANTICIPATION
				_anticipation_announced = false
			if not _anticipation_announced:
				_anticipation_announced = true
				_start_tree_anticipation_vfx()
				tree_activation_started.emit()
			var charge_t := 1.0 - clampf(time_until_next_gift / maxf(0.05, anticipation_duration), 0.0, 1.0)
			if _parlor != null and is_instance_valid(_parlor):
				_parlor.set_tree_gift_magic_state(charge_t, 0.0, -1.0)

		# Stage 2 — Magical Release at the 10-second spawn moment
		if time_until_next_gift <= 0.0001:
			var spawned := _release_next_weighted_gift()
			if spawned != null:
				time_until_next_gift = maxf(1.0, gift_spawn_interval)
			else:
				# Safety fallback: retry shortly if no valid landing position existed this tick
				time_until_next_gift = 1.0
				_cancel_tree_activation()

	var sec_ceil := int(ceilf(time_until_next_gift))
	var charging := (tree_stage == TreeMagicStage.ANTICIPATION)
	if sec_ceil != _last_reported_sec or not _last_reported_combat:
		_last_reported_sec = sec_ceil
		_last_reported_combat = true
		countdown_updated.emit(time_until_next_gift, gift_spawn_interval, true, charging)


# ==============================================================================
# SCRIPTED PER-WAVE GIFT POOLS & WEIGHTED RARITY SELECTION
# Wave 1: Red | Wave 2: Blue (65) + Red (30) | Wave 3: Golden | Boss (4): All 3
# ==============================================================================

func get_allowed_gift_types_for_wave(wave_stage: int) -> Array:
	if wave_gift_pools.has(wave_stage):
		var pool_val: Variant = wave_gift_pools[wave_stage]
		if pool_val is Array:
			return pool_val as Array
	return []


func get_eligible_definitions(wave_stage: int = -1) -> Array[GiftDefinitionScript]:
	_ensure_default_definitions()
	var w_stage := wave_stage if wave_stage >= 0 else get_current_wave_stage()
	var has_scripted_pool := wave_gift_pools.has(w_stage)
	var allowed_types := get_allowed_gift_types_for_wave(w_stage)
	var eligible: Array[GiftDefinitionScript] = []
	for raw_def in gift_definitions:
		var def := raw_def as GiftDefinitionScript
		if def == null or def.spawn_weight <= 0.0:
			continue
		if has_scripted_pool and not allowed_types.has(def.gift_type):
			continue
		if w_stage < def.min_wave:
			continue
		if def.max_spawns_per_run >= 0:
			var prev_count := int(_spawn_counts_by_id.get(def.id, 0))
			if prev_count >= def.max_spawns_per_run:
				continue
		eligible.append(def)
	return eligible


## Selects exactly one eligible GiftDefinition using proportional weighted random selection
## within the current wave stage's scripted pool (Wave 1: Red, Wave 2: Blue+Red, Wave 3: Golden,
## Boss Battle: Blue+Red+Golden).
func roll_gift_definition(wave_stage: int = -1) -> GiftDefinitionScript:
	var eligible := get_eligible_definitions(wave_stage)
	if eligible.is_empty():
		return get_definition_by_type(GiftDefinitionScript.GiftType.RED_ENDLESS_BLIZZARD)

	var total_weight := 0.0
	for def in eligible:
		total_weight += maxf(0.0, def.spawn_weight)
	if total_weight <= 0.0001:
		return eligible[0]

	var roll := _rng.randf() * total_weight
	var accum := 0.0
	for def in eligible:
		accum += maxf(0.0, def.spawn_weight)
		if roll <= accum:
			return def
	return eligible[eligible.size() - 1]


func _release_next_weighted_gift() -> ChristmasGiftScript:
	var chosen := roll_gift_definition(get_current_wave_stage())
	if chosen == null:
		return null
	return spawn_gift_with_definition(chosen)


## Spawns a specific gift type cleanly (respects max_active_gifts unless force_replace is true).
func spawn_gift_of_type(
	gift_type: int,
	target_override: Vector3 = Vector3.INF,
	force_replace: bool = false
) -> ChristmasGiftScript:
	var def := get_definition_by_type(gift_type)
	if def == null:
		return null
	return spawn_gift_with_definition(def, target_override, force_replace)


func spawn_gift_with_definition(
	def: GiftDefinitionScript,
	target_override: Vector3 = Vector3.INF,
	force_replace: bool = false
) -> ChristmasGiftScript:
	if def == null:
		return null
	if get_active_gift_count() >= max_active_gifts:
		if force_replace:
			_clear_active_gift_immediately()
		else:
			return null

	var landing_pos := target_override
	if not landing_pos.is_finite():
		landing_pos = select_random_landing_position()
	if not landing_pos.is_finite():
		return null

	var origin_pos := (
		_parlor.get_christmas_tree_gift_spawn_position()
		if (_parlor != null and is_instance_valid(_parlor))
		else Vector3(-12.35, 0.65, 9.15)
	)

	var gift := ChristmasGiftScene.instantiate() as ChristmasGiftScript
	gift.name = "ActiveChristmasGift_%d" % (total_gifts_spawned + 1)
	var host: Node = _effects_root if _effects_root != null else self
	host.add_child(gift)
	gift.configure(
		def,
		origin_pos,
		landing_pos,
		gift_lifetime,
		_player,
		Callable(self, "revalidate_landing_position"),
		_session_id
	)

	gift.landed.connect(_on_gift_landed)
	gift.collected.connect(_on_gift_collected)
	gift.expired.connect(_on_gift_expired)

	active_gift = gift
	total_gifts_spawned += 1
	_spawn_counts_by_id[def.id] = int(_spawn_counts_by_id.get(def.id, 0)) + 1
	if def.gift_type == GiftDefinitionScript.GiftType.GOLDEN_CHRISTMAS_MIRACLE:
		golden_gift_spawned_this_run = true

	_trigger_tree_release_vfx()
	gift_spawned.emit(gift, def, landing_pos)
	return gift


# ==============================================================================
# VALIDATED LANDING POSITION SELECTION & PRE-TOUCHDOWN RE-VALIDATION
# ==============================================================================

func select_random_landing_position() -> Vector3:
	if landing_positions.is_empty():
		return Vector3(0.0, 0.0, 8.2)

	var fresh_indices: Array[int] = []
	var valid_indices: Array[int] = []
	for i in range(landing_positions.size()):
		var pos := landing_positions[i]
		if is_landing_position_valid(pos, true, true):
			valid_indices.append(i)
			if not _recent_landing_indices.has(i):
				fresh_indices.append(i)

	var pool := fresh_indices if not fresh_indices.is_empty() else valid_indices
	if not pool.is_empty():
		var chosen_idx: int = pool[_rng.randi_range(0, pool.size() - 1)]
		_record_recent_landing(chosen_idx)
		return landing_positions[chosen_idx]

	# Relaxed pass (ignoring enemy clearance only, still strictly avoiding walls/furniture/player)
	for i in range(landing_positions.size()):
		if is_landing_position_valid(landing_positions[i], false, true):
			_record_recent_landing(i)
			return landing_positions[i]

	# Final pass (strictly avoiding walls & furniture; never softlock)
	for i in range(landing_positions.size()):
		if is_landing_position_valid(landing_positions[i], false, false):
			_record_recent_landing(i)
			return landing_positions[i]

	return Vector3(0.0, 0.0, 8.2)


func _record_recent_landing(idx: int) -> void:
	_recent_landing_indices.append(idx)
	while _recent_landing_indices.size() > 3:
		_recent_landing_indices.remove_at(0)


## Called shortly before touchdown and on landing to guarantee the destination did not
## become blocked by a restored snow wall or moving enemy/player during flight.
func revalidate_landing_position(candidate: Vector3) -> Vector3:
	var flat := Vector3(candidate.x, 0.0, candidate.z)
	if is_landing_position_valid(flat, true, false):
		return flat

	# Search concentric nearby offsets first so the flight adjustment stays natural & smooth
	for radius in [1.25, 2.05, 2.85]:
		for step_i in range(8):
			var ang := float(step_i) * (TAU / 8.0)
			var probe := Vector3(flat.x + cos(ang) * radius, 0.0, flat.z + sin(ang) * radius)
			if is_landing_position_valid(probe, true, false):
				return probe

	# Fallback to nearest valid configured marker
	var best_pos := flat
	var best_d := INF
	for pos in landing_positions:
		if is_landing_position_valid(pos, true, false):
			var d := Vector2(pos.x - flat.x, pos.z - flat.z).length()
			if d < best_d:
				best_d = d
				best_pos = pos
	if best_d < INF:
		return best_pos
	return flat


func is_landing_position_valid(
	pos: Vector3,
	check_enemies: bool = true,
	check_player: bool = true
) -> bool:
	# 1. Strictly inside accessible parlor floor boundaries
	if (
		pos.x < _arena_bounds.position.x + arena_edge_margin
		or pos.x > _arena_bounds.end.x - arena_edge_margin
		or pos.z < _arena_bounds.position.y + arena_edge_margin
		or pos.z > _arena_bounds.end.y - arena_edge_margin
	):
		return false

	# 2. Clear of ALL furniture, castle, fireplace, snow globe, and tree exclusion zones
	for zone in _exclusion_zones:
		var zpos: Vector3 = zone["pos"]
		if bool(zone.get("is_box", false)):
			var he: Vector2 = zone["half_extents"]
			if absf(pos.x - zpos.x) <= he.x + furniture_extra_margin and absf(pos.z - zpos.z) <= he.y + furniture_extra_margin:
				return false
		else:
			var rad: float = float(zone.get("radius", 1.0))
			if Vector2(pos.x - zpos.x, pos.z - zpos.z).length() <= rad + furniture_extra_margin:
				return false

	# 2b. Clear of decorative SE presents cluster
	if Vector2(pos.x - SE_PRESENTS_POS.x, pos.z - SE_PRESENTS_POS.z).length() <= SE_PRESENTS_RADIUS:
		return false

	# 3. Clear of all intact defensive castle snow walls
	if is_inside_tree():
		for node in get_tree().get_nodes_in_group(&"castle_snow_walls"):
			if node is SnowWall:
				var wall := node as SnowWall
				if wall.is_intact() and wall.get_distance_to_surface_xz(pos) < wall_clearance_margin:
					return false

	# 4. Never land directly on top of the player
	if check_player and _player != null and is_instance_valid(_player):
		var ppos := _player.global_position if _player.is_inside_tree() else _player.position
		if Vector2(pos.x - ppos.x, pos.z - ppos.z).length() < player_clearance_margin:
			return false

	# 5. Never land inside a living enemy collision volume
	if check_enemies and _enemies_container != null and is_instance_valid(_enemies_container):
		for child in _enemies_container.get_children():
			if not is_instance_valid(child) or not (child is Node3D):
				continue
			if not child.is_in_group(&"mouse_enemies"):
				continue
			var n3 := child as Node3D
			var epos := n3.global_position if n3.is_inside_tree() else n3.position
			var e_rad := float(n3.get("hit_radius")) if n3.get("hit_radius") != null else 0.58
			if Vector2(pos.x - epos.x, pos.z - epos.z).length() < e_rad + enemy_clearance_margin:
				return false

	return true


# ==============================================================================
# GIFT LIFECYCLE CALLBACKS & EFFECT APPLICATION
# ==============================================================================

func _on_gift_landed(gift: ChristmasGiftScript, landing_pos: Vector3) -> void:
	if gift == null or gift.session_id != _session_id:
		return
	if _audio != null:
		_audio.play_sfx(&"snow_pack", 1.12, 0.08)
	gift_landed.emit(gift, gift.definition, landing_pos)


func _on_gift_expired(gift: ChristmasGiftScript) -> void:
	if gift == null or gift.session_id != _session_id:
		return
	if active_gift == gift:
		active_gift = null
	if _audio != null:
		_audio.play_sfx(&"snowball_scatter", 1.18, 0.10)
	gift_expired.emit(gift.definition)


func _on_gift_collected(gift: ChristmasGiftScript, def: GiftDefinitionScript) -> void:
	if gift == null or def == null or gift.session_id != _session_id:
		return
	if active_gift == gift:
		active_gift = null
	total_gifts_collected += 1

	var summary := apply_gift_effect(def)
	if _audio != null and not String(def.pickup_sfx).is_empty():
		var pitch := 1.08 if def.gift_type == GiftDefinitionScript.GiftType.BLUE_WINTER_RUSH else 1.0
		_audio.play_sfx(def.pickup_sfx, pitch, 0.05)

	gift_collected.emit(def, summary)


func apply_gift_effect(def: GiftDefinitionScript) -> Dictionary:
	if def == null:
		return {}

	match def.gift_type:
		GiftDefinitionScript.GiftType.BLUE_WINTER_RUSH:
			if _buff_controller != null:
				_buff_controller.activate_buff(
					PlayerBuffControllerScript.BuffType.WINTER_RUSH,
					def.duration,
					def.effect_strength
				)
			return {"type": &"ice_rink", "duration": def.duration}

		GiftDefinitionScript.GiftType.RED_ENDLESS_BLIZZARD:
			if _buff_controller != null:
				_buff_controller.activate_buff(
					PlayerBuffControllerScript.BuffType.ENDLESS_BLIZZARD,
					def.duration,
					def.effect_strength
				)
			return {"type": &"endless_blizzard", "duration": def.duration}

		GiftDefinitionScript.GiftType.GOLDEN_CHRISTMAS_MIRACLE:
			return _execute_christmas_miracle(def.effect_strength)

	return {}


# ==============================================================================
# GOLDEN GIFT — CHRISTMAS MIRACLE (AUTHORITATIVE ENEMY & BOSS RESOLUTION)
# ==============================================================================

func _execute_christmas_miracle(boss_damage_ratio: float = 0.10) -> Dictionary:
	var origin := (
		_player.global_position
		if (_player != null and is_instance_valid(_player) and _player.is_inside_tree())
		else Vector3.ZERO
	)

	# 1. Take a safe immutable snapshot of currently living enemies from the authoritative container
	var ordinary_targets: Array[Node3D] = []
	var boss_target: RatKingController = null

	if _enemies_container != null and is_instance_valid(_enemies_container):
		for child in _enemies_container.get_children():
			if not is_instance_valid(child) or not (child is Node3D):
				continue
			if not child.is_in_group(&"mouse_enemies"):
				continue
			if child is RatKingController or child.is_in_group(&"rat_king_boss"):
				boss_target = child as RatKingController
				continue
			var is_tut: Variant = child.get("is_tutorial_mouse")
			var is_cin: Variant = child.get("is_cinematic_mouse")
			if (is_tut != null and bool(is_tut)) or (is_cin != null and bool(is_cin)):
				continue
			ordinary_targets.append(child as Node3D)

	if boss_target == null and _active_boss_getter.is_valid():
		var maybe_boss: Variant = _active_boss_getter.call()
		if maybe_boss is RatKingController and is_instance_valid(maybe_boss):
			boss_target = maybe_boss as RatKingController

	# 2. Apply authoritative defeat to every currently living ordinary mouse (Soldiers, Archers, Boss Reinforcements).
	#    Never touches wave_manager._pending_spawns or hostile projectiles!
	var defeated_count := 0
	var defeated_positions: Array[Vector3] = []
	for enemy in ordinary_targets:
		if not is_instance_valid(enemy):
			continue
		var epos := enemy.global_position if enemy.is_inside_tree() else enemy.position
		var killed := false
		if enemy.has_method("defeat_by_christmas_miracle"):
			killed = bool(enemy.call("defeat_by_christmas_miracle", origin))
		elif enemy.has_method("apply_snowball_impact"):
			var away := Vector3(epos.x - origin.x, 0.0, epos.z - origin.z)
			var dir := away.normalized() if away.length_squared() > 0.001 else Vector3.FORWARD
			var max_h := float(enemy.get("max_hp")) if enemy.get("max_hp") != null else 100.0
			killed = bool(enemy.call("apply_snowball_impact", max_h + 100.0, dir, 6.5, 8.0, -90000 - enemy.get_instance_id()))
		if killed:
			defeated_count += 1
			defeated_positions.append(epos)

	# 3. Apply 10% max HP damage to Mouse King, strictly clamped so boss retains >= 1 HP!
	var boss_damage := 0.0
	if boss_target != null and is_instance_valid(boss_target):
		if boss_target.has_method("apply_christmas_miracle_damage"):
			boss_damage = float(boss_target.call("apply_christmas_miracle_damage", boss_damage_ratio))

	# 4. Trigger lightweight golden magical shockwave visual feedback (immediate gameplay effect already applied)
	_trigger_shockwave_vfx(origin, defeated_positions)
	christmas_miracle_triggered.emit(defeated_count, boss_damage)

	return {
		"type": &"christmas_miracle",
		"defeated_ordinary_count": defeated_count,
		"boss_damage_dealt": boss_damage,
	}


# ==============================================================================
# CHRISTMAS TREE ACTIVATION & LEGENDARY SHOCKWAVE VFX (GL COMPATIBILITY SAFE)
# ==============================================================================

func _start_tree_anticipation_vfx() -> void:
	if _audio != null:
		_audio.play_sfx(&"globe_anticipation", 1.16, 0.5)
	if _tree_charge_particles != null:
		_tree_charge_particles.emitting = true


func _trigger_tree_release_vfx() -> void:
	tree_stage = TreeMagicStage.RELEASE_RECOVERY
	_recovery_elapsed = 0.0
	_anticipation_announced = false
	if _tree_charge_particles != null:
		_tree_charge_particles.emitting = false
	if _tree_release_burst != null:
		_tree_release_burst.restart()
		_tree_release_burst.emitting = true
	if _parlor != null and is_instance_valid(_parlor):
		_parlor.set_tree_gift_magic_state(1.0, 1.0, 0.0)
	if _audio != null:
		_audio.play_sfx(&"wall_form", 1.12, 0.2)


func _step_tree_recovery(delta: float) -> void:
	if tree_stage != TreeMagicStage.RELEASE_RECOVERY:
		return
	_recovery_elapsed += delta
	var u := clampf(_recovery_elapsed / maxf(0.1, recovery_duration), 0.0, 1.0)
	var ease_out := 1.0 - pow(1.0 - u, 2.0)
	var flash_lvl := clampf(1.0 - u * 1.9, 0.0, 1.0)
	var charge_lvl := 1.0 - ease_out
	var wave_p := clampf(u * 1.55, 0.0, 1.25)

	if _parlor != null and is_instance_valid(_parlor):
		_parlor.set_tree_gift_magic_state(charge_lvl, flash_lvl, wave_p)

	if u >= 1.0:
		tree_stage = TreeMagicStage.IDLE
		if _parlor != null and is_instance_valid(_parlor):
			_parlor.reset_tree_gift_magic_state()


func _cancel_tree_activation() -> void:
	tree_stage = TreeMagicStage.IDLE
	_anticipation_announced = false
	_recovery_elapsed = 0.0
	if _tree_charge_particles != null:
		_tree_charge_particles.emitting = false
	if _tree_release_burst != null:
		_tree_release_burst.emitting = false
	if _parlor != null and is_instance_valid(_parlor):
		_parlor.reset_tree_gift_magic_state()


func _clear_active_gift_immediately() -> void:
	if active_gift != null and is_instance_valid(active_gift):
		active_gift.cancel_and_remove()
	active_gift = null


func _trigger_shockwave_vfx(origin: Vector3, enemy_positions: Array[Vector3]) -> void:
	_shockwave_active = true
	_shockwave_elapsed = 0.0
	_shockwave_origin = Vector3(origin.x, 0.24, origin.z)

	if _shockwave_ring != null:
		_shockwave_ring.visible = true
		_shockwave_ring.global_position = _shockwave_origin
		_shockwave_ring.scale = Vector3(0.8, 1.0, 0.8)
	if _shockwave_inner_ring != null:
		_shockwave_inner_ring.visible = true
		_shockwave_inner_ring.global_position = _shockwave_origin + Vector3(0.0, 0.08, 0.0)
		_shockwave_inner_ring.scale = Vector3(0.5, 1.0, 0.5)
	if _shockwave_particles != null:
		_shockwave_particles.global_position = _shockwave_origin + Vector3(0.0, 0.55, 0.0)
		_shockwave_particles.restart()
		_shockwave_particles.emitting = true

	# Activate pooled golden defeat flashes at defeated ordinary enemies (bounded pool, zero GC spikes)
	var count := mini(enemy_positions.size(), _enemy_flash_pool.size())
	for i in range(count):
		var flash := _enemy_flash_pool[i]
		if flash != null and is_instance_valid(flash):
			flash.visible = true
			flash.global_position = Vector3(enemy_positions[i].x, 0.85, enemy_positions[i].z)
			flash.scale = Vector3.ONE * 0.45
			_enemy_flash_timers[i] = 0.55


func _step_shockwave_vfx(delta: float) -> void:
	# Update pooled enemy defeat flashes
	for i in range(_enemy_flash_pool.size()):
		var t := _enemy_flash_timers[i]
		if t <= 0.0:
			continue
		t = maxf(0.0, t - delta)
		_enemy_flash_timers[i] = t
		var flash := _enemy_flash_pool[i]
		if flash != null and is_instance_valid(flash):
			if t <= 0.0:
				flash.visible = false
			else:
				var prog := 1.0 - (t / 0.55)
				flash.scale = Vector3.ONE * lerpf(0.45, 1.75, prog)
				var mat := flash.mesh.surface_get_material(0) as StandardMaterial3D
				if mat != null:
					mat.albedo_color.a = clampf((1.0 - prog) * 0.72, 0.0, 0.75)

	if not _shockwave_active:
		return

	_shockwave_elapsed += delta
	var u := clampf(_shockwave_elapsed / maxf(0.1, _shockwave_duration), 0.0, 1.0)
	var ease_out := 1.0 - pow(1.0 - u, 3.0)

	if _shockwave_ring != null and _shockwave_ring_mat != null:
		var r := lerpf(0.8, 15.0, ease_out)
		_shockwave_ring.scale = Vector3(r, 1.0, r)
		var alpha := clampf(sin(u * PI) * 0.85 * (1.0 - u * 0.45), 0.0, 0.82)
		_shockwave_ring_mat.albedo_color = Color(1.0, 0.89, 0.54, alpha)
		_shockwave_ring_mat.emission_energy_multiplier = lerpf(2.2, 0.15, u)

	if _shockwave_inner_ring != null and _shockwave_inner_mat != null:
		var r2 := lerpf(0.4, 11.2, clampf(ease_out * 1.1, 0.0, 1.0))
		_shockwave_inner_ring.scale = Vector3(r2, 1.0, r2)
		var alpha2 := clampf((1.0 - u) * 0.65, 0.0, 0.65)
		_shockwave_inner_mat.albedo_color = Color(1.0, 0.96, 0.80, alpha2)

	if u >= 1.0:
		_stop_shockwave_vfx()


func _stop_shockwave_vfx() -> void:
	_shockwave_active = false
	_shockwave_elapsed = 0.0
	if _shockwave_ring != null:
		_shockwave_ring.visible = false
	if _shockwave_inner_ring != null:
		_shockwave_inner_ring.visible = false
	if _shockwave_particles != null:
		_shockwave_particles.emitting = false
	for i in range(_enemy_flash_pool.size()):
		_enemy_flash_timers[i] = 0.0
		var flash := _enemy_flash_pool[i]
		if flash != null and is_instance_valid(flash):
			flash.visible = false


func _ensure_vfx_nodes() -> void:
	var host: Node = _effects_root if _effects_root != null else self
	var tree_base := _parlor.get_christmas_tree_base_position() if _parlor != null else Vector3(-14.0, 0.0, 10.6)
	var tree_spawn := _parlor.get_christmas_tree_gift_spawn_position() if _parlor != null else Vector3(-12.35, 0.65, 9.15)

	# 1. Tree anticipation sparkles around branches (bounded count = 18)
	if _tree_charge_particles == null:
		var sp_mesh := SphereMesh.new()
		sp_mesh.radius = 0.042
		sp_mesh.height = 0.084
		sp_mesh.radial_segments = 6
		sp_mesh.rings = 3
		var sp_mat := StandardMaterial3D.new()
		sp_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sp_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		sp_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		sp_mat.albedo_color = Color(1.0, 0.89, 0.56, 0.85)
		sp_mesh.material = sp_mat

		_tree_charge_particles = CPUParticles3D.new()
		_tree_charge_particles.name = "TreeGiftAnticipationSparkles"
		_tree_charge_particles.emitting = false
		_tree_charge_particles.amount = 18
		_tree_charge_particles.lifetime = 1.35
		_tree_charge_particles.mesh = sp_mesh
		_tree_charge_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		_tree_charge_particles.emission_box_extents = Vector3(1.55, 2.35, 1.55)
		_tree_charge_particles.direction = Vector3(0.0, 1.0, 0.0)
		_tree_charge_particles.spread = 40.0
		_tree_charge_particles.gravity = Vector3(0.0, 0.25, 0.0)
		_tree_charge_particles.initial_velocity_min = 0.35
		_tree_charge_particles.initial_velocity_max = 0.95
		_tree_charge_particles.scale_amount_min = 0.55
		_tree_charge_particles.scale_amount_max = 1.25
		_tree_charge_particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		host.add_child(_tree_charge_particles)
	_tree_charge_particles.position = Vector3(tree_base.x, 3.05, tree_base.z)

	# 2. Tree release burst beneath the tree (bounded count = 20, one-shot)
	if _tree_release_burst == null:
		var burst_mesh := SphereMesh.new()
		burst_mesh.radius = 0.052
		burst_mesh.height = 0.104
		burst_mesh.radial_segments = 6
		burst_mesh.rings = 3
		var burst_mat := StandardMaterial3D.new()
		burst_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		burst_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		burst_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		burst_mat.albedo_color = Color(1.0, 0.91, 0.62, 0.92)
		burst_mesh.material = burst_mat

		_tree_release_burst = CPUParticles3D.new()
		_tree_release_burst.name = "TreeGiftReleaseBurst"
		_tree_release_burst.one_shot = true
		_tree_release_burst.explosiveness = 0.92
		_tree_release_burst.emitting = false
		_tree_release_burst.amount = 20
		_tree_release_burst.lifetime = 0.78
		_tree_release_burst.mesh = burst_mesh
		_tree_release_burst.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		_tree_release_burst.emission_sphere_radius = 0.45
		_tree_release_burst.direction = Vector3(0.5, 0.85, -0.5)
		_tree_release_burst.spread = 80.0
		_tree_release_burst.gravity = Vector3(0.0, -2.2, 0.0)
		_tree_release_burst.initial_velocity_min = 1.6
		_tree_release_burst.initial_velocity_max = 3.8
		_tree_release_burst.scale_amount_min = 0.55
		_tree_release_burst.scale_amount_max = 1.35
		_tree_release_burst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		host.add_child(_tree_release_burst)
	_tree_release_burst.position = tree_spawn

	# 3. Legendary Christmas Miracle expanding golden shockwave rings + star burst
	if _shockwave_ring == null:
		var torus := TorusMesh.new()
		torus.inner_radius = 0.935
		torus.outer_radius = 1.0
		torus.rings = 36
		torus.ring_segments = 6
		_shockwave_ring_mat = StandardMaterial3D.new()
		_shockwave_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_shockwave_ring_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_shockwave_ring_mat.albedo_color = Color(1.0, 0.89, 0.54, 0.78)
		_shockwave_ring_mat.emission_enabled = true
		_shockwave_ring_mat.emission = Color(1.0, 0.82, 0.36, 1.0)
		_shockwave_ring_mat.emission_energy_multiplier = 2.0
		torus.material = _shockwave_ring_mat

		_shockwave_ring = MeshInstance3D.new()
		_shockwave_ring.name = "ChristmasMiracleShockwaveRing"
		_shockwave_ring.mesh = torus
		_shockwave_ring.visible = false
		_shockwave_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		host.add_child(_shockwave_ring)

	if _shockwave_inner_ring == null:
		var inner_t := TorusMesh.new()
		inner_t.inner_radius = 0.96
		inner_t.outer_radius = 1.0
		inner_t.rings = 28
		inner_t.ring_segments = 6
		_shockwave_inner_mat = StandardMaterial3D.new()
		_shockwave_inner_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_shockwave_inner_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_shockwave_inner_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_shockwave_inner_mat.albedo_color = Color(1.0, 0.96, 0.80, 0.60)
		inner_t.material = _shockwave_inner_mat

		_shockwave_inner_ring = MeshInstance3D.new()
		_shockwave_inner_ring.name = "ChristmasMiracleInnerRing"
		_shockwave_inner_ring.mesh = inner_t
		_shockwave_inner_ring.visible = false
		_shockwave_inner_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		host.add_child(_shockwave_inner_ring)

	if _shockwave_particles == null:
		var star_mesh := ChristmasGiftScript._get_star_mesh().duplicate()
		var smat := StandardMaterial3D.new()
		smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		smat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		smat.albedo_color = Color(1.0, 0.91, 0.62, 0.95)
		if star_mesh.get_surface_count() > 0:
			star_mesh.surface_set_material(0, smat)

		_shockwave_particles = CPUParticles3D.new()
		_shockwave_particles.name = "ChristmasMiracleStarBurst"
		_shockwave_particles.one_shot = true
		_shockwave_particles.explosiveness = 0.94
		_shockwave_particles.emitting = false
		_shockwave_particles.amount = 32
		_shockwave_particles.lifetime = 1.25
		_shockwave_particles.mesh = star_mesh
		_shockwave_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
		_shockwave_particles.emission_ring_axis = Vector3.UP
		_shockwave_particles.emission_ring_radius = 1.2
		_shockwave_particles.emission_ring_inner_radius = 0.4
		_shockwave_particles.emission_ring_height = 0.45
		_shockwave_particles.direction = Vector3(0.0, 0.32, 0.0)
		_shockwave_particles.spread = 180.0
		_shockwave_particles.gravity = Vector3(0.0, -1.6, 0.0)
		_shockwave_particles.initial_velocity_min = 4.5
		_shockwave_particles.initial_velocity_max = 11.5
		_shockwave_particles.angular_velocity_min = -180.0
		_shockwave_particles.angular_velocity_max = 180.0
		_shockwave_particles.scale_amount_min = 0.08
		_shockwave_particles.scale_amount_max = 0.16
		_shockwave_particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		host.add_child(_shockwave_particles)

	if _enemy_flash_pool.is_empty():
		_enemy_flash_timers.resize(16)
		for i in range(16):
			var flash := VisualPolish.create_soft_glow_sprite(1.45, Color("#FFE39A"), 0.70, "MiracleEnemyFlash_%d" % i)
			flash.visible = false
			host.add_child(flash)
			_enemy_flash_pool.append(flash)
			_enemy_flash_timers[i] = 0.0
