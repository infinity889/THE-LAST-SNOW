class_name TutorialController
extends Node

const GameManagerScript := preload("res://scripts/core/game_manager.gd")
const LocScript := preload("res://scripts/ui/loc.gd")

enum Step {
	INACTIVE,
	MOVE,
	ROLL,
	LAUNCH,
	BUILD,
	DONE,
}

const MOVE_TARGET_DIST := 2.0
const ROLL_TARGET_MASS := 15.0

signal step_changed(step: Step, prompt_text: String)
signal tutorial_finished()

@export var game_manager_path: NodePath
@export var player_path: NodePath
@export var wave_manager_path: NodePath
@export var building_system_path: NodePath

var current_step: Step = Step.INACTIVE

var _game_manager: Node = null
var _player: Node = null
var _snowball: Node = null
var _wave_manager: Node = null
var _building_system: Node = null

var _moved_distance: float = 0.0
var _training_mouse: Node = null


func _ready() -> void:
	if not game_manager_path.is_empty():
		_game_manager = get_node_or_null(game_manager_path)
	if not player_path.is_empty():
		_player = get_node_or_null(player_path)
	if not wave_manager_path.is_empty():
		_wave_manager = get_node_or_null(wave_manager_path)
	if not building_system_path.is_empty():
		_building_system = get_node_or_null(building_system_path)

	if _game_manager != null and not _game_manager.is_connected("state_changed", _on_game_state_changed):
		_game_manager.connect("state_changed", _on_game_state_changed)
	if _player != null:
		if not _player.is_connected("player_moved", _on_player_moved):
			_player.connect("player_moved", _on_player_moved)
		if _player.has_method("get_snowball_controller"):
			_snowball = _player.call("get_snowball_controller")
			if _snowball != null and not _snowball.is_connected("mass_changed", _on_snowball_mass_changed):
				_snowball.connect("mass_changed", _on_snowball_mass_changed)
	if _building_system != null and not _building_system.is_connected("structure_built", _on_structure_built):
		_building_system.connect("structure_built", _on_structure_built)


func reset() -> void:
	current_step = Step.INACTIVE
	_moved_distance = 0.0
	_training_mouse = null
	step_changed.emit(Step.INACTIVE, "")


func skip_tutorial() -> void:
	if current_step == Step.INACTIVE or current_step == Step.DONE:
		return
	_complete_and_start_waves()


func _on_game_state_changed(_prev: int, new_state: int) -> void:
	if new_state == GameManagerScript.State.TUTORIAL:
		_begin_tutorial()
	elif new_state == GameManagerScript.State.MAIN_MENU:
		reset()


func _begin_tutorial() -> void:
	_moved_distance = 0.0
	_training_mouse = null
	_set_step(Step.MOVE)


func _on_player_moved(dist: float) -> void:
	if current_step != Step.MOVE:
		return
	_moved_distance += maxf(0.0, dist)
	if _moved_distance >= MOVE_TARGET_DIST:
		_set_step(Step.ROLL)


func _on_snowball_mass_changed(current: float, _maximum: float) -> void:
	if current_step != Step.ROLL:
		return
	if current >= ROLL_TARGET_MASS:
		_set_step(Step.LAUNCH)
		_spawn_training_mouse()


func _spawn_training_mouse() -> void:
	if _wave_manager == null or not is_instance_valid(_wave_manager):
		return
	_training_mouse = _wave_manager.call("spawn_enemy", &"footman", &"C", true)
	if _training_mouse != null and not _training_mouse.is_connected("defeated", _on_training_mouse_defeated):
		_training_mouse.connect("defeated", _on_training_mouse_defeated)


func _on_training_mouse_defeated(_enemy: Node3D, _etype: StringName) -> void:
	_training_mouse = null
	if current_step == Step.LAUNCH:
		_set_step(Step.BUILD)


func _on_structure_built(_btype: int, _slot: Node, _node: Node3D) -> void:
	if current_step == Step.BUILD:
		_complete_and_start_waves()


func _complete_and_start_waves() -> void:
	_set_step(Step.DONE)
	tutorial_finished.emit()
	if _game_manager != null and is_instance_valid(_game_manager):
		_game_manager.call("reset_session")
	if _wave_manager != null and is_instance_valid(_wave_manager):
		_wave_manager.call("start_waves")


func _set_step(next_step: Step) -> void:
	current_step = next_step
	var prompt := ""
	match next_step:
		Step.MOVE:
			prompt = LocScript.t(&"tut_move")
		Step.ROLL:
			prompt = LocScript.t(&"tut_roll")
		Step.LAUNCH:
			prompt = LocScript.t(&"tut_launch")
		Step.BUILD:
			prompt = LocScript.t(&"tut_build")
		_:
			prompt = ""
	step_changed.emit(current_step, prompt)
