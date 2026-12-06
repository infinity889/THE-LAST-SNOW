class_name ParlorWaveManager
extends Node

## Authoritative 3-wave progression & spawn scheduler for NUTCRACKER: THE LAST SNOW.
## Manages exact configurable wave definitions for:
## - Wave 1: "ПЕРВОЕ НАСТУПЛЕНИЕ" (8 Soldiers, max 5 alive)
## - Wave 2: "ТАКТИЧЕСКОЕ НАСТУПЛЕНИЕ" (8 Soldiers + 3 Archers = 11, max 6 alive)
## - Wave 3: "ПОСЛЕДНЯЯ ОБОРОНА" (11 Soldiers + 4 Archers = 15, max 8 alive)
##
## Guarantees:
## - Only Mouse Soldier and Mouse Archer as ordinary wave enemies.
## - Strict single-registration and single-defeat counting per wave enemy.
## - Waves complete ONLY when every planned enemy has spawned AND been defeated.
## - Safe non-overlapping entrance spawning with temporary block deferral (never drops enemies).
## - Pre-spawn visual & audio warnings at Mouse_Spawn_A, Mouse_Spawn_B, Mouse_Spawn_C.

const ENEMY_SOLDIER := &"soldier"
const ENEMY_ARCHER := &"archer"

const ROUTE_FOR_ENTRANCE := {
	"A": "RouteA",
	"B": "RouteB",
	"C": "RouteC",
}

const MARKER_FOR_ENTRANCE := {
	"A": "Mouse_Spawn_A",
	"B": "Mouse_Spawn_B",
	"C": "Mouse_Spawn_C",
}

signal wave_started(wave_number: int, wave_name: String, total_enemies: int)
signal wave_completed(wave_number: int)
signal entrance_warning_triggered(entrance_id: String, world_pos: Vector3)
signal enemy_counts_changed(remaining_total: int, alive_count: int, remaining_to_spawn: int, total_planned: int)
signal spawn_requested(enemy_type: StringName, route_name: String, spawn_pos: Vector3)

@export var warning_lead_time: float = 2.2
@export var blocked_retry_delay: float = 0.45
@export var min_spawn_clearance_enemy: float = 1.25
@export var min_spawn_clearance_player: float = 2.4

var wave_definitions: Array[Dictionary] = []

var current_wave: int = 0
var current_wave_name: String = ""
var current_wave_roman: String = ""
var is_wave_active: bool = false
var wave_elapsed: float = 0.0

var total_planned_enemies: int = 0
var total_spawned_enemies: int = 0
var remaining_to_spawn: int = 0
var currently_alive_enemies: int = 0
var defeated_enemies: int = 0
var max_simultaneous_enemies: int = 5
var target_duration: float = 30.0
var preparation_duration: float = 6.0

var _parlor: Node = null
var _enemies_container: Node3D = null
var _player: Node3D = null
var _effects_root: Node3D = null
var _routes: Dictionary = {}
var _exclusion_zones: Array[Dictionary] = []
var _arena_bounds: Rect2 = Rect2(-16.5, -13.5, 33.0, 27.0)

var _spawn_callback: Callable = Callable()
var _active_check: Callable = Callable()

# Pending individual enemy spawn entries:
# [{"time": float, "type": StringName, "entrance": String, "route": String, "group_idx": int}]
var _pending_spawns: Array[Dictionary] = []
# Warning schedule per group/entrance:
# [{"time": float, "entrance": String, "fired": bool}]
var _pending_warnings: Array[Dictionary] = []

# Authoritative enemy registry keyed by instance_id -> true (prevents duplicate registration/defeat)
var _registered_wave_enemies: Dictionary = {}
var _defeated_wave_enemy_ids: Dictionary = {}

# Lightweight GL Compatibility entrance warning indicators (glowing mouse eyes + red rim glow)
var _warning_nodes: Dictionary = {}
var _warning_timers: Dictionary = {}
var _warning_anim_time: float = 0.0


func _ready() -> void:
	wave_definitions = build_default_wave_definitions()


func configure(
	parlor: Node,
	enemies_container: Node3D,
	player: Node3D,
	spawn_cb: Callable,
	active_check_cb: Callable = Callable()
) -> void:
	_parlor = parlor
	_enemies_container = enemies_container
	_player = player
	_spawn_callback = spawn_cb
	_active_check = active_check_cb
	_effects_root = parlor.get_node_or_null("Effects") as Node3D if parlor != null else null

	if parlor != null:
		if parlor.has_method("get_invasion_routes"):
			_routes = parlor.call("get_invasion_routes")
		if parlor.has_method("get_furniture_exclusion_zones"):
			_exclusion_zones = parlor.call("get_furniture_exclusion_zones")
		if parlor.has_method("get_arena_bounds"):
			_arena_bounds = parlor.call("get_arena_bounds")

	if wave_definitions.is_empty():
		wave_definitions = build_default_wave_definitions()

	_build_entrance_warning_visuals()
	reset_all()


static func build_default_wave_definitions() -> Array[Dictionary]:
	return [
		# ======================================================================
		# WAVE 1 — THE FIRST ASSAULT (8 Soldiers, 0 Archers, max 5 alive)
		# ======================================================================
		{
			"wave_number": 1,
			"roman": Loc.t(&"wave_1_roman"),
			"wave_name": Loc.t(&"wave_1_name"),
			"subtitle": Loc.t(&"wave_1_subtitle"),
			"cleared_banner": Loc.t(&"wave_1_cleared"),
			"soldier_count": 8,
			"archer_count": 0,
			"available_entrances": ["A", "B", "C"],
			"max_simultaneous": 5,
			"target_duration": 30.0,
			"preparation_duration": 6.0,
			"groups": [
				{
					"start_time": 0.0,
					"interval": 1.1,
					"spawns": [
						{"entrance": "A", "soldiers": 4, "archers": 0},
					],
				},
				{
					"start_time": 8.0,
					"interval": 1.1,
					"spawns": [
						{"entrance": "B", "soldiers": 2, "archers": 0},
						{"entrance": "C", "soldiers": 2, "archers": 0},
					],
				},
			],
		},
		# ======================================================================
		# WAVE 2 — THE TACTICAL ASSAULT (8 Soldiers, 3 Archers = 11, max 6 alive)
		# ======================================================================
		{
			"wave_number": 2,
			"roman": Loc.t(&"wave_2_roman"),
			"wave_name": Loc.t(&"wave_2_name"),
			"subtitle": Loc.t(&"wave_2_subtitle"),
			"cleared_banner": Loc.t(&"wave_2_cleared"),
			"soldier_count": 8,
			"archer_count": 3,
			"available_entrances": ["A", "B", "C"],
			"max_simultaneous": 6,
			"target_duration": 38.0,
			"preparation_duration": 6.0,
			"groups": [
				{
					"start_time": 0.0,
					"interval": 1.05,
					"spawns": [
						{"entrance": "A", "soldiers": 2, "archers": 0},
						{"entrance": "B", "soldiers": 1, "archers": 1},
					],
				},
				{
					"start_time": 7.5,
					"interval": 1.05,
					"spawns": [
						{"entrance": "B", "soldiers": 2, "archers": 0},
						{"entrance": "C", "soldiers": 1, "archers": 1},
					],
				},
				{
					"start_time": 15.0,
					"interval": 1.05,
					"spawns": [
						{"entrance": "C", "soldiers": 2, "archers": 0},
						{"entrance": "A", "soldiers": 0, "archers": 1},
					],
				},
			],
		},
		# ======================================================================
		# WAVE 3 — THE LAST DEFENSE (11 Soldiers, 4 Archers = 15, max 8 alive)
		# ======================================================================
		{
			"wave_number": 3,
			"roman": Loc.t(&"wave_3_roman"),
			"wave_name": Loc.t(&"wave_3_name"),
			"subtitle": Loc.t(&"wave_3_subtitle"),
			"cleared_banner": Loc.t(&"wave_3_cleared"),
			"soldier_count": 11,
			"archer_count": 4,
			"available_entrances": ["A", "B", "C"],
			"max_simultaneous": 8,
			"target_duration": 46.0,
			"preparation_duration": 6.0,
			"groups": [
				{
					"start_time": 0.0,
					"interval": 1.0,
					"spawns": [
						{"entrance": "A", "soldiers": 2, "archers": 1},
						{"entrance": "B", "soldiers": 1, "archers": 0},
						{"entrance": "C", "soldiers": 1, "archers": 0},
					],
				},
				{
					"start_time": 8.5,
					"interval": 1.0,
					"spawns": [
						{"entrance": "A", "soldiers": 1, "archers": 0},
						{"entrance": "B", "soldiers": 2, "archers": 1},
						{"entrance": "C", "soldiers": 1, "archers": 0},
					],
				},
				{
					"start_time": 17.0,
					"interval": 1.0,
					"spawns": [
						{"entrance": "A", "soldiers": 1, "archers": 1},
						{"entrance": "B", "soldiers": 1, "archers": 0},
						{"entrance": "C", "soldiers": 1, "archers": 1},
					],
				},
			],
		},
	]


func get_wave_definition(wave_number: int) -> Dictionary:
	for def in wave_definitions:
		if int(def.get("wave_number", 0)) == wave_number:
			return def
	return {}


func get_localized_wave_roman(wave_number: int) -> String:
	match wave_number:
		1:
			return Loc.t(&"wave_1_roman")
		2:
			return Loc.t(&"wave_2_roman")
		3:
			return Loc.t(&"wave_3_roman")
	return Loc.t(&"wave_fallback_roman", [wave_number])


func get_localized_wave_name(wave_number: int) -> String:
	match wave_number:
		1:
			return Loc.t(&"wave_1_name")
		2:
			return Loc.t(&"wave_2_name")
		3:
			return Loc.t(&"wave_3_name")
	return Loc.t(&"wave_fallback_roman", [wave_number])


func get_localized_wave_subtitle(wave_number: int) -> String:
	match wave_number:
		1:
			return Loc.t(&"wave_1_subtitle")
		2:
			return Loc.t(&"wave_2_subtitle")
		3:
			return Loc.t(&"wave_3_subtitle")
	return ""


func get_localized_wave_cleared_banner(wave_number: int) -> String:
	match wave_number:
		1:
			return Loc.t(&"wave_1_cleared")
		2:
			return Loc.t(&"wave_2_cleared")
		3:
			return Loc.t(&"wave_3_cleared")
	return Loc.t(&"wave_fallback_cleared", [wave_number])


func get_total_wave_count() -> int:
	return wave_definitions.size()


func get_remaining_enemies() -> int:
	return maxi(0, currently_alive_enemies + remaining_to_spawn)


func reset_all() -> void:
	is_wave_active = false
	current_wave = 0
	current_wave_name = ""
	current_wave_roman = ""
	wave_elapsed = 0.0
	total_planned_enemies = 0
	total_spawned_enemies = 0
	remaining_to_spawn = 0
	currently_alive_enemies = 0
	defeated_enemies = 0
	max_simultaneous_enemies = 5
	target_duration = 30.0
	preparation_duration = 6.0
	_pending_spawns.clear()
	_pending_warnings.clear()
	_registered_wave_enemies.clear()
	_defeated_wave_enemy_ids.clear()
	_hide_all_warnings()


func stop_wave() -> void:
	is_wave_active = false
	_pending_spawns.clear()
	_pending_warnings.clear()
	_hide_all_warnings()


func start_wave(wave_number: int) -> bool:
	var def := get_wave_definition(wave_number)
	if def.is_empty():
		push_error("ParlorWaveManager: Unknown wave number %d" % wave_number)
		return false

	_pending_spawns.clear()
	_pending_warnings.clear()
	_registered_wave_enemies.clear()
	_defeated_wave_enemy_ids.clear()
	_hide_all_warnings()

	current_wave = wave_number
	current_wave_name = get_localized_wave_name(wave_number)
	current_wave_roman = get_localized_wave_roman(wave_number)
	max_simultaneous_enemies = maxi(1, int(def.get("max_simultaneous", 5)))
	target_duration = float(def.get("target_duration", 30.0))
	preparation_duration = float(def.get("preparation_duration", 6.0))

	wave_elapsed = 0.0
	total_spawned_enemies = 0
	currently_alive_enemies = 0
	defeated_enemies = 0

	# Expand groups into progressive individual enemy spawns (interleaved across entrances
	# within multi-entrance groups so no two enemies spawn on the exact same frame).
	var groups: Array = def.get("groups", [])
	for g_idx in range(groups.size()):
		var grp: Dictionary = groups[g_idx]
		var start_t := float(grp.get("start_time", 0.0))
		var interval := maxf(0.4, float(grp.get("interval", 1.25)))
		var entrance_entries: Array = grp.get("spawns", [])

		# Build per-entrance lists of enemy types so we can interleave smoothly
		var per_entrance_queues: Array[Dictionary] = []
		var max_len := 0
		for entry in entrance_entries:
			var ent_id := String(entry.get("entrance", "A"))
			var s_count := maxi(0, int(entry.get("soldiers", 0)))
			var a_count := maxi(0, int(entry.get("archers", 0)))
			var types: Array[StringName] = []
			for _s in range(s_count):
				types.append(ENEMY_SOLDIER)
			for _a in range(a_count):
				types.append(ENEMY_ARCHER)
			if not types.is_empty():
				per_entrance_queues.append({"entrance": ent_id, "types": types})
				max_len = maxi(max_len, types.size())
				_pending_warnings.append({
					"time": maxf(0.0, start_t - warning_lead_time),
					"entrance": ent_id,
					"fired": false,
				})

		var slot_cursor := 0
		for k in range(max_len):
			for eq in per_entrance_queues:
				var types: Array = eq["types"]
				if k >= types.size():
					continue
				var ent_id: String = eq["entrance"]
				var route_name: String = String(ROUTE_FOR_ENTRANCE.get(ent_id, "RouteA"))
				# Offset spawns within the group progressively so 10 enemies never spawn in one frame
				var spawn_time := start_t + float(slot_cursor) * interval
				_pending_spawns.append({
					"time": spawn_time,
					"type": types[k],
					"entrance": ent_id,
					"route": route_name,
					"group_idx": g_idx,
				})
				slot_cursor += 1

	_pending_spawns.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["time"]) < float(b["time"])
	)
	_pending_warnings.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["time"]) < float(b["time"])
	)

	total_planned_enemies = _pending_spawns.size()
	remaining_to_spawn = total_planned_enemies
	is_wave_active = true

	wave_started.emit(current_wave, current_wave_name, total_planned_enemies)
	_emit_counts()
	return true


func _process(delta: float) -> void:
	if delta <= 0.0:
		return
	if is_inside_tree() and get_tree().paused:
		return
	step_wave(delta)


## Deterministic tick method (works in both runtime _process and headless unit tests).
func step_wave(delta: float) -> void:
	if delta <= 0.0:
		return
	_step_warning_visuals(delta)
	if not is_wave_active:
		return
	if _active_check.is_valid() and not bool(_active_check.call()):
		return

	wave_elapsed += delta

	# 0. Fast-forward the next pending group if the arena is completely cleared,
	# eliminating idle dead-air between groups while preserving entrance warnings.
	if currently_alive_enemies == 0 and total_spawned_enemies > 0 and not _pending_spawns.is_empty():
		var next_spawn_t := float(_pending_spawns[0]["time"])
		var fast_forward_lead := 1.4
		if next_spawn_t > wave_elapsed + fast_forward_lead:
			var shift := next_spawn_t - (wave_elapsed + fast_forward_lead)
			for item in _pending_spawns:
				item["time"] = float(item["time"]) - shift
			for w in _pending_warnings:
				if not bool(w["fired"]):
					w["time"] = maxf(wave_elapsed, float(w["time"]) - shift)

	# 1. Trigger pre-spawn entrance warnings
	for w in _pending_warnings:
		if not bool(w["fired"]) and wave_elapsed >= float(w["time"]):
			w["fired"] = true
			trigger_entrance_warning(String(w["entrance"]))

	# 2. Spawn ready enemies while respecting max_simultaneous_enemies and safe clearance.
	# Never spawn more than 1 enemy per entrance per tick, and never drop blocked enemies.
	if not _pending_spawns.is_empty():
		var spawned_entrances_this_step: Dictionary = {}
		var idx := 0
		while idx < _pending_spawns.size():
			if currently_alive_enemies >= max_simultaneous_enemies:
				break
			var item: Dictionary = _pending_spawns[idx]
			if float(item["time"]) > wave_elapsed:
				break
			var ent_id: String = String(item["entrance"])
			if spawned_entrances_this_step.has(ent_id):
				idx += 1
				continue

			var safe_pos := find_safe_spawn_position(ent_id)
			if not safe_pos.is_finite():
				# Entrance temporarily occupied: defer briefly without losing the enemy
				item["time"] = wave_elapsed + blocked_retry_delay
				idx += 1
				continue

			var enemy_type: StringName = item["type"]
			var route_name: String = String(item["route"])
			_pending_spawns.remove_at(idx)
			remaining_to_spawn = _pending_spawns.size()
			spawned_entrances_this_step[ent_id] = true

			var spawned_node: Node3D = null
			if _spawn_callback.is_valid():
				spawned_node = _spawn_callback.call(enemy_type, route_name, safe_pos) as Node3D
			spawn_requested.emit(enemy_type, route_name, safe_pos)

			if spawned_node != null:
				register_wave_enemy(spawned_node)
			else:
				# Re-queue if spawn callback returned null unexpectedly (never silently drop)
				item["time"] = wave_elapsed + blocked_retry_delay
				_pending_spawns.insert(idx, item)
				remaining_to_spawn = _pending_spawns.size()
				break

	# 3. Verify wave completion (ONLY when every planned enemy spawned AND defeated)
	_check_wave_completion()


func register_wave_enemy(enemy: Node3D) -> bool:
	if enemy == null or not is_instance_valid(enemy):
		return false
	var iid := enemy.get_instance_id()
	if _registered_wave_enemies.has(iid) or _defeated_wave_enemy_ids.has(iid):
		return false
	_registered_wave_enemies[iid] = true
	total_spawned_enemies += 1
	currently_alive_enemies += 1
	_emit_counts()
	return true


## Adopts a living pre-existing enemy (such as the cutscene vanguard scout mouse) into the
## active wave, replacing one matching pending spawn slot so total wave size stays exact and
## the wave cannot complete while that enemy is still alive.
func adopt_preexisting_enemy(enemy: Node3D, preferred_entrance: String = "A") -> bool:
	if not is_wave_active or enemy == null or not is_instance_valid(enemy):
		return false
	if not enemy.is_in_group(&"mouse_enemies"):
		return false
	var iid := enemy.get_instance_id()
	if _registered_wave_enemies.has(iid) or _defeated_wave_enemy_ids.has(iid):
		return false

	var etype_var: Variant = enemy.get("enemy_type")
	var etype: StringName = etype_var as StringName if etype_var != null else ENEMY_SOLDIER

	var match_idx := -1
	for i in range(_pending_spawns.size()):
		var item: Dictionary = _pending_spawns[i]
		if item["type"] == etype and String(item["entrance"]) == preferred_entrance:
			match_idx = i
			break
	if match_idx < 0:
		for i in range(_pending_spawns.size()):
			var item: Dictionary = _pending_spawns[i]
			if item["type"] == etype:
				match_idx = i
				break

	if match_idx >= 0:
		_pending_spawns.remove_at(match_idx)
		remaining_to_spawn = _pending_spawns.size()
	else:
		total_planned_enemies += 1

	return register_wave_enemy(enemy)


func notify_enemy_defeated(enemy: Node3D) -> bool:
	if enemy == null:
		return false
	var iid := enemy.get_instance_id()
	if not _registered_wave_enemies.has(iid):
		return false
	if _defeated_wave_enemy_ids.has(iid):
		return false
	_registered_wave_enemies.erase(iid)
	_defeated_wave_enemy_ids[iid] = true
	currently_alive_enemies = maxi(0, currently_alive_enemies - 1)
	defeated_enemies += 1
	_emit_counts()
	_check_wave_completion()
	return true


func is_registered_wave_enemy(enemy: Node3D) -> bool:
	if enemy == null:
		return false
	return _registered_wave_enemies.has(enemy.get_instance_id())


func _check_wave_completion() -> void:
	if not is_wave_active:
		return
	if remaining_to_spawn == 0 and currently_alive_enemies == 0 and total_spawned_enemies >= total_planned_enemies:
		is_wave_active = false
		_hide_all_warnings()
		wave_completed.emit(current_wave)


func _emit_counts() -> void:
	enemy_counts_changed.emit(
		get_remaining_enemies(),
		currently_alive_enemies,
		remaining_to_spawn,
		total_planned_enemies
	)


# ==============================================================================
# SAFE NON-OVERLAPPING ENTRANCE SPAWNING
# ==============================================================================

func get_entrance_world_position(entrance_id: String) -> Vector3:
	var marker_name := String(MARKER_FOR_ENTRANCE.get(entrance_id, "Mouse_Spawn_A"))
	if _parlor != null and _parlor.has_method("get_marker_position"):
		var mp: Vector3 = _parlor.call("get_marker_position", marker_name)
		if mp != Vector3.ZERO:
			return Vector3(mp.x, 0.0, mp.z)
	var route_name := String(ROUTE_FOR_ENTRANCE.get(entrance_id, "RouteA"))
	if _routes.has(route_name):
		var pts: PackedVector3Array = _routes[route_name]
		if not pts.is_empty():
			return Vector3(pts[0].x, 0.0, pts[0].z)
	match entrance_id:
		"A":
			return Vector3(-14.2, 0.0, -12.55)
		"B":
			return Vector3(14.2, 0.0, -12.55)
		_:
			return Vector3(0.0, 0.0, 12.15)


func find_safe_spawn_position(entrance_id: String) -> Vector3:
	var base_pos := get_entrance_world_position(entrance_id)
	var route_name := String(ROUTE_FOR_ENTRANCE.get(entrance_id, "RouteA"))
	var inward_dir := Vector3(0.0, 0.0, -1.0)
	if _routes.has(route_name):
		var pts: PackedVector3Array = _routes[route_name]
		if pts.size() >= 2:
			var d := Vector3(pts[1].x - pts[0].x, 0.0, pts[1].z - pts[0].z)
			if d.length_squared() > 0.001:
				inward_dir = d.normalized()
	else:
		var to_center := Vector3(-base_pos.x, 0.0, -base_pos.z)
		if to_center.length_squared() > 0.001:
			inward_dir = to_center.normalized()

	var side_dir := Vector3(-inward_dir.z, 0.0, inward_dir.x)

	# Try exact entrance first, then nearby lateral/inward fan offsets (all inside arena & clear of furniture)
	var candidate_offsets: Array[Vector3] = [
		Vector3.ZERO,
		inward_dir * 0.85,
		inward_dir * 0.65 + side_dir * 0.95,
		inward_dir * 0.65 - side_dir * 0.95,
		inward_dir * 1.45,
		inward_dir * 1.45 + side_dir * 1.15,
		inward_dir * 1.45 - side_dir * 1.15,
	]

	for off in candidate_offsets:
		var cand := Vector3(base_pos.x + off.x, 0.0, base_pos.z + off.z)
		if is_spawn_position_safe(cand):
			return cand

	return Vector3.INF


func is_spawn_position_safe(pos: Vector3) -> bool:
	# 1. Inside arena boundaries with safe margin
	var pad := 0.65
	if (
		pos.x < _arena_bounds.position.x + pad
		or pos.x > _arena_bounds.end.x - pad
		or pos.z < _arena_bounds.position.y + pad
		or pos.z > _arena_bounds.end.y - pad
	):
		return false

	# 2. Clear of furniture and castle exclusion zones
	for zone in _exclusion_zones:
		var zpos: Vector3 = zone["pos"]
		if bool(zone.get("is_box", false)):
			var he: Vector2 = zone["half_extents"]
			if absf(pos.x - zpos.x) <= he.x + 0.35 and absf(pos.z - zpos.z) <= he.y + 0.35:
				return false
		else:
			var rad: float = float(zone.get("radius", 1.0))
			if Vector2(pos.x - zpos.x, pos.z - zpos.z).length() <= rad + 0.35:
				return false

	# 3. Clear of intact defensive snow walls
	if is_inside_tree():
		for node in get_tree().get_nodes_in_group(&"castle_snow_walls"):
			if node is SnowWall:
				var w := node as SnowWall
				if w.is_intact() and w.get_distance_to_surface_xz(pos) < 0.75:
					return false

	# 4. Never spawn directly on the player
	if _player != null and is_instance_valid(_player):
		var ppos := _player.global_position if _player.is_inside_tree() else _player.position
		if Vector2(pos.x - ppos.x, pos.z - ppos.z).length() < min_spawn_clearance_player:
			return false

	# 5. Never overlap another living enemy
	if _enemies_container != null and is_instance_valid(_enemies_container):
		for child in _enemies_container.get_children():
			if not is_instance_valid(child) or not (child is Node3D):
				continue
			if not child.is_in_group(&"mouse_enemies"):
				continue
			var n3 := child as Node3D
			var epos := n3.global_position if n3.is_inside_tree() else n3.position
			if Vector2(pos.x - epos.x, pos.z - epos.z).length() < min_spawn_clearance_enemy:
				return false

	return true


# ==============================================================================
# ENTRANCE WARNING VISUALS (Glowing Eyes + Subtle Red Indicator)
# ==============================================================================

func trigger_entrance_warning(entrance_id: String, duration: float = 2.6) -> void:
	_warning_timers[entrance_id] = maxf(float(_warning_timers.get(entrance_id, 0.0)), duration)
	var node: Node3D = _warning_nodes.get(entrance_id, null) as Node3D
	if node != null and is_instance_valid(node):
		node.visible = true
	entrance_warning_triggered.emit(entrance_id, get_entrance_world_position(entrance_id))


func is_entrance_warning_active(entrance_id: String) -> bool:
	return float(_warning_timers.get(entrance_id, 0.0)) > 0.0


func _build_entrance_warning_visuals() -> void:
	var host: Node = _effects_root if _effects_root != null else _parlor
	if host == null:
		return

	var eye_mesh := SphereMesh.new()
	eye_mesh.radius = 0.07
	eye_mesh.height = 0.14
	eye_mesh.radial_segments = 8
	eye_mesh.rings = 4
	var eye_mat := StandardMaterial3D.new()
	eye_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	eye_mat.albedo_color = Color(1.0, 0.20, 0.14, 1.0)
	eye_mesh.material = eye_mat

	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 0.55
	ring_mesh.outer_radius = 0.72
	ring_mesh.rings = 20
	ring_mesh.ring_segments = 6
	var ring_mat := StandardMaterial3D.new()
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.albedo_color = Color(0.95, 0.18, 0.16, 0.72)
	ring_mesh.material = ring_mat

	for ent_id in ["A", "B", "C"]:
		if _warning_nodes.has(ent_id) and is_instance_valid(_warning_nodes[ent_id]):
			continue
		var root := Node3D.new()
		root.name = "EntranceWarning_%s" % ent_id
		root.visible = false

		var base_pos := get_entrance_world_position(ent_id)
		var to_center := Vector3(-base_pos.x, 0.0, -base_pos.z)
		var yaw := atan2(-to_center.x, -to_center.z) if to_center.length_squared() > 0.01 else 0.0

		var eyes_holder := Node3D.new()
		eyes_holder.name = "GlowingEyes"
		eyes_holder.rotation.y = yaw
		for x_off in [-0.13, 0.13]:
			var eye := MeshInstance3D.new()
			eye.mesh = eye_mesh
			eye.position = Vector3(x_off, 0.68, 0.0)
			eye.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			eyes_holder.add_child(eye)
		root.add_child(eyes_holder)

		var ring := MeshInstance3D.new()
		ring.name = "WarningRing"
		ring.mesh = ring_mesh
		ring.position = Vector3(0.0, 0.08, 0.0)
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(ring)

		host.add_child(root)
		root.global_position = Vector3(base_pos.x, 0.0, base_pos.z)
		_warning_nodes[ent_id] = root
		_warning_timers[ent_id] = 0.0


func _step_warning_visuals(delta: float) -> void:
	_warning_anim_time += delta
	for ent_id in _warning_timers.keys():
		var rem := float(_warning_timers[ent_id])
		if rem <= 0.0:
			continue
		rem = maxf(0.0, rem - delta)
		_warning_timers[ent_id] = rem
		var node: Node3D = _warning_nodes.get(ent_id, null) as Node3D
		if node != null and is_instance_valid(node):
			node.visible = rem > 0.0
			if node.visible:
				var pulse := 0.88 + 0.20 * sin(_warning_anim_time * 9.0)
				var ring := node.get_node_or_null("WarningRing") as Node3D
				if ring != null:
					ring.scale = Vector3(pulse, 1.0, pulse)


func _hide_all_warnings() -> void:
	for ent_id in _warning_timers.keys():
		_warning_timers[ent_id] = 0.0
	for ent_id in _warning_nodes.keys():
		var node: Node3D = _warning_nodes[ent_id] as Node3D
		if node != null and is_instance_valid(node):
			node.visible = false
