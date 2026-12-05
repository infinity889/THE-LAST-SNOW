class_name GameManager
extends Node

const GameConfigScript := preload("res://scripts/data/game_config.gd")

const REASON_BOSS_DEFEATED := &"boss_defeated"
const REASON_BASE_DESTROYED := &"base_destroyed"
const REASON_NIGHT_EXPIRED := &"night_expired"

enum State {
	MAIN_MENU,
	PROLOGUE,
	TUTORIAL,
	WAVE_1,
	WAVE_2,
	WAVE_3,
	BOSS_INTRO,
	BOSS_FIGHT,
	EPILOGUE,
	VICTORY,
	DEFEAT,
	PAUSED,
}

signal state_changed(previous_state: State, new_state: State)
signal night_timer_updated(remaining_seconds: float, total_seconds: float)
signal base_hp_changed(current: float, maximum: float)
signal snow_mass_changed(current: float, maximum: float)
signal wave_started(wave_index: int)
signal wave_finished(wave_index: int)
signal enemy_defeated(enemy_type: StringName)
signal boss_crowns_changed(remaining: int)
signal game_finished(won: bool, reason: StringName)

@export var config: Resource
@export var base_path: NodePath
@export var snow_grid_path: NodePath
@export var snow_globe_path: NodePath
@export var player_path: NodePath
@export var building_system_path: NodePath
@export var wave_manager_path: NodePath
@export var boss_encounter_path: NodePath
@export var reset_container_paths: Array[NodePath] = []

var current_state: State = State.MAIN_MENU
var night_time_remaining: float = 480.0

var _state_before_pause: State = State.MAIN_MENU
var _is_finished: bool = false
var _base: Node = null
var _snow_grid: Node = null
var _snow_globe: Node = null
var _player: Node = null
var _building_system: Node = null
var _wave_manager: Node = null
var _boss_encounter: Node = null
var _reset_containers: Array[Node] = []


func _ready() -> void:
	_ensure_config()
	night_time_remaining = _get_night_limit()
	if not base_path.is_empty():
		var base_node := get_node_or_null(base_path)
		if base_node != null:
			bind_base(base_node)
	if not snow_grid_path.is_empty():
		_snow_grid = get_node_or_null(snow_grid_path)
	if not snow_globe_path.is_empty():
		_snow_globe = get_node_or_null(snow_globe_path)
	if not player_path.is_empty():
		_player = get_node_or_null(player_path)
	if not building_system_path.is_empty():
		_building_system = get_node_or_null(building_system_path)
	if not wave_manager_path.is_empty():
		_wave_manager = get_node_or_null(wave_manager_path)
	if not boss_encounter_path.is_empty():
		_boss_encounter = get_node_or_null(boss_encounter_path)
	for path in reset_container_paths:
		var container := get_node_or_null(path)
		if container != null:
			register_reset_container(container)


func _process(delta: float) -> void:
	advance_timer(delta)


func bind_base(base_node: Node) -> void:
	if _base != null:
		if _base.is_connected("hp_changed", _on_base_hp_changed):
			_base.disconnect("hp_changed", _on_base_hp_changed)
		if _base.is_connected("destroyed", _on_base_destroyed):
			_base.disconnect("destroyed", _on_base_destroyed)
	_base = base_node
	if _base != null:
		_base.connect("hp_changed", _on_base_hp_changed)
		_base.connect("destroyed", _on_base_destroyed)


func register_reset_container(container: Node) -> void:
	if container != null and not _reset_containers.has(container):
		_reset_containers.append(container)


func start_session(skip_intro: bool = false) -> void:
	reset_session()
	transition_to(State.TUTORIAL if skip_intro else State.PROLOGUE)


func transition_to(new_state: State) -> void:
	if current_state == new_state:
		return
	var previous := current_state
	current_state = new_state
	state_changed.emit(previous, new_state)


func set_paused(paused: bool) -> void:
	if paused:
		if current_state == State.PAUSED or _is_finished:
			return
		_state_before_pause = current_state
		transition_to(State.PAUSED)
		if is_inside_tree():
			get_tree().paused = true
	else:
		if current_state != State.PAUSED:
			return
		if is_inside_tree():
			get_tree().paused = false
		transition_to(_state_before_pause)


func is_gameplay_active() -> bool:
	return current_state in [
		State.TUTORIAL,
		State.WAVE_1,
		State.WAVE_2,
		State.WAVE_3,
		State.BOSS_FIGHT,
	]


func is_timer_running() -> bool:
	return current_state in [
		State.WAVE_1,
		State.WAVE_2,
		State.WAVE_3,
		State.BOSS_FIGHT,
	]


func advance_timer(delta: float) -> void:
	if _is_finished or not is_timer_running() or delta <= 0.0:
		return
	night_time_remaining = maxf(0.0, night_time_remaining - delta)
	night_timer_updated.emit(night_time_remaining, _get_night_limit())
	if night_time_remaining <= 0.0:
		finish_game(false, REASON_NIGHT_EXPIRED)


func finish_game(won: bool, reason: StringName) -> void:
	if _is_finished:
		return
	_is_finished = true
	if is_inside_tree() and get_tree().paused:
		get_tree().paused = false
	transition_to(State.VICTORY if won else State.DEFEAT)
	game_finished.emit(won, reason)


func reset_session() -> void:
	_ensure_config()
	_is_finished = false
	if is_inside_tree() and get_tree().paused:
		get_tree().paused = false
	night_time_remaining = _get_night_limit()
	night_timer_updated.emit(night_time_remaining, _get_night_limit())
	for container in _reset_containers:
		if not is_instance_valid(container):
			continue
		for child in container.get_children():
			var was_in_tree := child.is_inside_tree()
			container.remove_child(child)
			if was_in_tree:
				child.queue_free()
			else:
				child.free()
	if _base != null and is_instance_valid(_base):
		_base.set("max_hp", float(config.get("base_max_hp")))
		_base.call("reset")
	if _snow_grid != null and is_instance_valid(_snow_grid) and _snow_grid.has_method("reset_grid"):
		_snow_grid.call("reset_grid")
	if _snow_globe != null and is_instance_valid(_snow_globe) and _snow_globe.has_method("reset_state"):
		_snow_globe.call("reset_state")
	if _player != null and is_instance_valid(_player) and _player.has_method("reset_to_spawn"):
		_player.call("reset_to_spawn")
	if _building_system != null and is_instance_valid(_building_system) and _building_system.has_method("reset"):
		_building_system.call("reset")
	if _wave_manager != null and is_instance_valid(_wave_manager) and _wave_manager.has_method("reset"):
		_wave_manager.call("reset")
	if _boss_encounter != null and is_instance_valid(_boss_encounter) and _boss_encounter.has_method("reset"):
		_boss_encounter.call("reset")


func _ensure_config() -> void:
	if config == null:
		config = GameConfigScript.new()


func _get_night_limit() -> float:
	_ensure_config()
	return float(config.get("night_time_limit_sec"))


func _on_base_hp_changed(current: float, maximum: float) -> void:
	base_hp_changed.emit(current, maximum)


func _on_base_destroyed() -> void:
	finish_game(false, REASON_BASE_DESTROYED)
