class_name WaveManager
extends Node

const GameConfigScript := preload("res://scripts/data/game_config.gd")
const EnemyConfigScript := preload("res://scripts/data/enemy_config.gd")
const WaveConfigScript := preload("res://scripts/data/wave_config.gd")
const GameManagerScript := preload("res://scripts/core/game_manager.gd")
const MouseScene := preload("res://scenes/enemies/mouse.tscn")

signal wave_warning_started(wave_index: int, routes: Array, countdown: float)
signal wave_started(wave_index: int)
signal wave_finished(wave_index: int)
signal all_waves_completed()
signal enemy_spawned(enemy: Node3D, enemy_type: StringName)

@export var config: Resource
@export var routes_root_path: NodePath
@export var enemies_root_path: NodePath
@export var snow_grid_path: NodePath
@export var base_path: NodePath
@export var game_manager_path: NodePath

var _waves: Array[Resource] = []
var _routes_by_id: Dictionary = {}
var _enemies_root: Node = null
var _snow_grid: Node = null
var _base: Node3D = null
var _game_manager: Node = null

var _is_running_waves: bool = false
var _current_wave_index: int = 0
var _warning_timer: float = 0.0
var _in_warning: bool = false
var _spawn_queue: Array[Dictionary] = [] # [{"time": float, "type": StringName, "route": StringName}]
var _wave_elapsed: float = 0.0
var _alive_count: int = 0


func _ready() -> void:
	if config == null:
		config = GameConfigScript.new()
	_waves = WaveConfigScript.create_default_p0_waves()
	_resolve_scene_refs()


func _resolve_scene_refs() -> void:
	if not routes_root_path.is_empty():
		var routes_root := get_node_or_null(routes_root_path)
		if routes_root != null:
			_routes_by_id.clear()
			for child in routes_root.get_children():
				if child.get("route_id") != null:
					_routes_by_id[child.get("route_id")] = child
	if not enemies_root_path.is_empty():
		_enemies_root = get_node_or_null(enemies_root_path)
	if not snow_grid_path.is_empty():
		_snow_grid = get_node_or_null(snow_grid_path)
	if not base_path.is_empty():
		var b := get_node_or_null(base_path)
		if b is Node3D:
			_base = b as Node3D
	if not game_manager_path.is_empty():
		_game_manager = get_node_or_null(game_manager_path)
		if _game_manager != null and _game_manager.get("config") != null:
			config = _game_manager.get("config")


func _process(delta: float) -> void:
	if not _is_running_waves:
		return
	if _game_manager != null and not bool(_game_manager.call("is_gameplay_active")):
		return
	step_waves(delta)


func start_waves() -> void:
	_is_running_waves = true
	start_wave(1)


func start_wave(wave_index: int) -> void:
	if wave_index < 1 or wave_index > _waves.size():
		return
	_current_wave_index = wave_index
	var wave_cfg: Resource = _waves[wave_index - 1]
	_build_spawn_queue(wave_cfg)
	_wave_elapsed = 0.0
	_warning_timer = float(wave_cfg.get("warning_duration"))
	_in_warning = _warning_timer > 0.0
	_is_running_waves = true

	if _game_manager != null:
		var target_state := GameManagerScript.State.WAVE_1
		if wave_index == 2:
			target_state = GameManagerScript.State.WAVE_2
		elif wave_index == 3:
			target_state = GameManagerScript.State.WAVE_3
		_game_manager.call("transition_to", target_state)

	var route_list: Array = wave_cfg.get("routes")
	wave_warning_started.emit(wave_index, route_list, _warning_timer)
	if not _in_warning:
		_emit_wave_started(wave_index)


func step_waves(delta: float) -> void:
	if not _is_running_waves or delta <= 0.0:
		return

	if _in_warning:
		_warning_timer -= delta
		if _warning_timer > 0.0:
			return
		_in_warning = false
		_emit_wave_started(_current_wave_index)

	_wave_elapsed += delta
	var active_cap := _get_max_active_enemies()

	while not _spawn_queue.is_empty():
		var next_entry: Dictionary = _spawn_queue[0]
		if float(next_entry["time"]) > _wave_elapsed:
			break
		if _alive_count >= active_cap:
			break
		_spawn_queue.pop_front()
		spawn_enemy(next_entry["type"], next_entry["route"], false)

	if _spawn_queue.is_empty() and _alive_count <= 0:
		_finish_current_wave()


func spawn_enemy(
	enemy_type: StringName,
	route_id: StringName,
	tutorial_dummy: bool = false
) -> Node3D:
	var route_node: Node = _routes_by_id.get(route_id, null)
	if route_node == null and not _routes_by_id.is_empty():
		route_node = _routes_by_id.values()[0]
	if route_node == null or not route_node.has_method("get_world_waypoints"):
		return null

	var waypoints: PackedVector3Array = route_node.call("get_world_waypoints")
	var enemy_cfg: Resource = (
		EnemyConfigScript.create_brute()
		if enemy_type == EnemyConfigScript.TYPE_BRUTE
		else EnemyConfigScript.create_footman()
	)

	var enemy: Node3D = MouseScene.instantiate()
	var parent_node: Node = _enemies_root if _enemies_root != null else self
	parent_node.add_child(enemy)
	enemy.call("setup", enemy_cfg, waypoints, _snow_grid, _base, _game_manager, _get_active_config(), tutorial_dummy)
	enemy.connect("defeated", _on_enemy_defeated)

	_alive_count += 1
	enemy_spawned.emit(enemy, enemy_type)
	return enemy


func get_alive_count() -> int:
	return _alive_count


func get_pending_spawn_count() -> int:
	return _spawn_queue.size()


func get_current_wave_index() -> int:
	return _current_wave_index


func reset() -> void:
	_is_running_waves = false
	_current_wave_index = 0
	_warning_timer = 0.0
	_in_warning = false
	_spawn_queue.clear()
	_wave_elapsed = 0.0
	_alive_count = 0


func _build_spawn_queue(wave_cfg: Resource) -> void:
	_spawn_queue.clear()
	var cursor_time := 0.0
	var groups: Array = wave_cfg.get("groups")
	for g in groups:
		cursor_time += float(g.get("delay", 0.0))
		var count := int(g.get("count", 0))
		var spacing := float(g.get("spacing", 0.75))
		var etype: StringName = g.get("type", EnemyConfigScript.TYPE_FOOTMAN)
		var route_id: StringName = g.get("route", &"A")
		for i in range(count):
			_spawn_queue.append({
				"time": cursor_time + float(i) * spacing,
				"type": etype,
				"route": route_id,
			})
	_spawn_queue.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["time"]) < float(b["time"]))


func _finish_current_wave() -> void:
	var finished_idx := _current_wave_index
	wave_finished.emit(finished_idx)
	if _game_manager != null:
		_game_manager.emit_signal("wave_finished", finished_idx)

	if finished_idx < _waves.size():
		start_wave(finished_idx + 1)
	else:
		_is_running_waves = false
		all_waves_completed.emit()
		if _game_manager != null:
			_game_manager.call("transition_to", GameManagerScript.State.BOSS_INTRO)


func _emit_wave_started(wave_index: int) -> void:
	wave_started.emit(wave_index)
	if _game_manager != null:
		_game_manager.emit_signal("wave_started", wave_index)


func _on_enemy_defeated(_enemy: Node3D, enemy_type: StringName) -> void:
	_alive_count = maxi(0, _alive_count - 1)
	if _game_manager != null:
		_game_manager.emit_signal("enemy_defeated", enemy_type)


func _get_active_config() -> Resource:
	if _game_manager != null and _game_manager.get("config") != null:
		return _game_manager.get("config")
	if config == null:
		config = GameConfigScript.new()
	return config


func _get_max_active_enemies() -> int:
	return maxi(1, int(_get_active_config().get("max_active_enemies")))
