class_name ParlorTutorialController
extends Node

## 7-step interactive action-driven tutorial teaching the core dynamic snow loop
## right after the introductory cutscene.

enum TutorialStep {
	INACTIVE = 0,
	MOVE = 1,
	CREATE_SNOWBALL = 2,
	ROLL_SNOWBALL = 3,
	SLOWDOWN_DEMO = 4,
	LAUNCH_SNOWBALL = 5,
	CLEARED_PATH_TIP = 6,
	DEFEND_CASTLE = 7,
}

signal step_changed(step: TutorialStep, instruction_text: String)
signal tutorial_mouse_requested()
signal test_group_requested()
signal tutorial_completed()

const MOVE_THRESHOLD := 2.2
const ROLL_TARGET_SNOW := 3.0
const SLOWDOWN_DEMO_DURATION := 2.4
const CLEARED_PATH_TIP_DURATION := 4.0

const STEP_TEXTS := {
	TutorialStep.MOVE: "Используйте WASD для движения",
	TutorialStep.CREATE_SNOWBALL: "Подойдите к снегу и нажмите E, чтобы поднять снежок в руки",
	TutorialStep.ROLL_SNOWBALL: "Наберите ещё снежков в руки (нажимайте или держите E)",
	TutorialStep.SLOWDOWN_DEMO: "В руках помещается до 5 снежков — готовьтесь к броску!",
	TutorialStep.LAUNCH_SNOWBALL: "Прицельтесь в мышь и нажмите ЛКМ, чтобы кинуть снежок",
	TutorialStep.CLEARED_PATH_TIP: "Подбирая снег с пола, вы открываете мышам быстрый путь",
	TutorialStep.DEFEND_CASTLE: "Защитите игрушечный замок!",
}

var current_step: TutorialStep = TutorialStep.INACTIVE
var is_active: bool = false

var _has_started: bool = false
var _moved_accum: float = 0.0
var _step_timer: float = 0.0
var _mouse_spawned_for_step5: bool = false


func start_tutorial() -> void:
	if _has_started:
		return
	_has_started = true
	is_active = true
	_moved_accum = 0.0
	_step_timer = 0.0
	_mouse_spawned_for_step5 = false
	_set_step(TutorialStep.MOVE)


func reset() -> void:
	_has_started = false
	is_active = false
	current_step = TutorialStep.INACTIVE
	_moved_accum = 0.0
	_step_timer = 0.0
	_mouse_spawned_for_step5 = false
	step_changed.emit(TutorialStep.INACTIVE, "")


func _process(delta: float) -> void:
	if not is_active:
		return
	if current_step == TutorialStep.SLOWDOWN_DEMO:
		_step_timer += delta
		if _step_timer >= SLOWDOWN_DEMO_DURATION:
			_enter_launch_step()
	elif current_step == TutorialStep.CLEARED_PATH_TIP:
		_step_timer += delta
		if _step_timer >= CLEARED_PATH_TIP_DURATION:
			_enter_defend_step()


func notify_player_moved(distance: float) -> void:
	if not is_active or current_step != TutorialStep.MOVE:
		return
	_moved_accum += maxf(0.0, distance)
	if _moved_accum >= MOVE_THRESHOLD:
		_set_step(TutorialStep.CREATE_SNOWBALL)


func notify_snowball_created(_initial_amount: float) -> void:
	if not is_active:
		return
	if current_step == TutorialStep.MOVE or current_step == TutorialStep.CREATE_SNOWBALL:
		_set_step(TutorialStep.ROLL_SNOWBALL)


func notify_snowball_updated(snowball_count: float, max_snowballs: float, is_holding: bool) -> void:
	if not is_active or not is_holding:
		return
	if current_step == TutorialStep.ROLL_SNOWBALL and snowball_count >= ROLL_TARGET_SNOW:
		_step_timer = 0.0
		_set_step(TutorialStep.SLOWDOWN_DEMO)
	elif current_step == TutorialStep.SLOWDOWN_DEMO and snowball_count >= maxf(4.0, max_snowballs) and _step_timer >= 0.8:
		_enter_launch_step()


func notify_snowball_launched(_launched_snow: float) -> void:
	if not is_active:
		return
	if current_step == TutorialStep.SLOWDOWN_DEMO or current_step == TutorialStep.LAUNCH_SNOWBALL:
		_step_timer = 0.0
		_set_step(TutorialStep.CLEARED_PATH_TIP)


func _enter_launch_step() -> void:
	_set_step(TutorialStep.LAUNCH_SNOWBALL)
	if not _mouse_spawned_for_step5:
		_mouse_spawned_for_step5 = true
		tutorial_mouse_requested.emit()


func _enter_defend_step() -> void:
	_set_step(TutorialStep.DEFEND_CASTLE)
	is_active = false
	test_group_requested.emit()
	tutorial_completed.emit()


func _set_step(step: TutorialStep) -> void:
	current_step = step
	var text: String = str(STEP_TEXTS.get(step, ""))
	step_changed.emit(step, text)
