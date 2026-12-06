class_name ParlorTutorialController
extends Node

## Concise 3-step combat tutorial following the opening cutscene:
##   1. MOVE         — Move toward snow (WASD)
##   2. COLLECT_SNOW — Scoop 2 snowballs from floor (E)
##   3. DEFEAT_SCOUT — Defeat the cutscene scout Mouse Soldier (LMB)
##
## Wall repair (R) remains contextual and triggers only when a castle snow wall
## actually takes damage for the first time. Supports skipping via Tab at any time.

enum TutorialStep {
	INACTIVE = 0,
	MOVE = 1,
	COLLECT_SNOW = 2,
	DEFEAT_SCOUT = 3,
	COMPLETED = 4,
}

signal step_changed(step: TutorialStep, instruction_text: String)
signal tutorial_state_updated(payload: Dictionary)
signal tutorial_scout_requested()
signal tutorial_skipped()
signal tutorial_completed()
signal contextual_tip_requested(text: String, duration: float)

const TOTAL_STEPS := 3
const MOVE_THRESHOLD := 1.8
const TARGET_SNOWBALLS := 2
const TARGET_SCOUT_HITS := 2

const STEP_TEXT_KEYS := {
	TutorialStep.MOVE: &"tut_step_move_text",
	TutorialStep.COLLECT_SNOW: &"tut_step_collect_text",
	TutorialStep.DEFEAT_SCOUT: &"tut_step_scout_text",
	TutorialStep.COMPLETED: &"tut_step_done_text",
}

var current_step: TutorialStep = TutorialStep.INACTIVE
var is_active: bool = false
var was_skipped: bool = false
var repair_prompt_shown: bool = false
var repair_tutorial_completed: bool = false
var globe_tip_shown: bool = false

var _has_started: bool = false
var _has_completed: bool = false
var _moved_accum: float = 0.0
var _snowballs_scooped: int = 0
var _held_snowballs: int = 0
var _scout_hits: int = 0
var _scout_hp_ratio: float = 1.0
var _scout_defeated: bool = false
var _scout_requested: bool = false


func start_tutorial() -> void:
	if _has_started:
		return
	_has_started = true
	_has_completed = false
	was_skipped = false
	is_active = true
	_moved_accum = 0.0
	_snowballs_scooped = 0
	_held_snowballs = 0
	_scout_hits = 0
	_scout_hp_ratio = 1.0
	_scout_defeated = false
	_scout_requested = false
	_set_step(TutorialStep.MOVE, false)


func skip_tutorial() -> void:
	if _has_completed:
		return
	_has_started = true
	_has_completed = true
	was_skipped = true
	is_active = false
	current_step = TutorialStep.COMPLETED
	step_changed.emit(TutorialStep.COMPLETED, _get_step_text(TutorialStep.COMPLETED))
	tutorial_state_updated.emit({"visible": false})
	tutorial_skipped.emit()
	tutorial_completed.emit()


func reset() -> void:
	_has_started = false
	_has_completed = false
	was_skipped = false
	is_active = false
	current_step = TutorialStep.INACTIVE
	_moved_accum = 0.0
	_snowballs_scooped = 0
	_held_snowballs = 0
	_scout_hits = 0
	_scout_hp_ratio = 1.0
	_scout_defeated = false
	_scout_requested = false
	repair_prompt_shown = false
	repair_tutorial_completed = false
	globe_tip_shown = false
	step_changed.emit(TutorialStep.INACTIVE, "")
	tutorial_state_updated.emit({"visible": false})


func notify_player_moved(distance: float) -> void:
	if not is_active or current_step != TutorialStep.MOVE:
		return
	_moved_accum += maxf(0.0, distance)
	if _moved_accum >= MOVE_THRESHOLD:
		if _get_snow_collected() >= TARGET_SNOWBALLS:
			_enter_defeat_scout_step()
		else:
			_set_step(TutorialStep.COLLECT_SNOW, true)
	else:
		_emit_state(false)


func notify_snowball_created(_initial_amount: float) -> void:
	if not is_active:
		return
	_snowballs_scooped += 1
	_held_snowballs = maxi(_held_snowballs, 1)
	if current_step == TutorialStep.MOVE:
		if _get_snow_collected() >= TARGET_SNOWBALLS:
			_enter_defeat_scout_step()
		else:
			_set_step(TutorialStep.COLLECT_SNOW, true)
	elif current_step == TutorialStep.COLLECT_SNOW:
		if _get_snow_collected() >= TARGET_SNOWBALLS:
			_enter_defeat_scout_step()
		else:
			_emit_state(false)
	elif current_step == TutorialStep.DEFEAT_SCOUT:
		_emit_state(false)


func notify_snowball_updated(snowball_count: float, _max_snowballs: float, is_holding: bool) -> void:
	if not is_active:
		return
	_held_snowballs = int(roundf(snowball_count)) if is_holding else 0
	if current_step == TutorialStep.COLLECT_SNOW:
		if _get_snow_collected() >= TARGET_SNOWBALLS:
			_enter_defeat_scout_step()
		else:
			_emit_state(false)
	elif current_step == TutorialStep.DEFEAT_SCOUT:
		_emit_state(false)


func notify_snowball_launched(_launched_snow: float) -> void:
	if not is_active:
		return
	if current_step == TutorialStep.DEFEAT_SCOUT:
		_emit_state(false)


func notify_scout_hit(remaining_hp: float, max_hp: float = 30.0) -> void:
	if not is_active:
		return
	_scout_hits = mini(TARGET_SCOUT_HITS, _scout_hits + 1)
	_scout_hp_ratio = clampf(remaining_hp / maxf(1.0, max_hp), 0.0, 1.0)
	if current_step == TutorialStep.DEFEAT_SCOUT:
		_emit_state(false)


func notify_scout_defeated() -> void:
	_scout_defeated = true
	_scout_hits = TARGET_SCOUT_HITS
	_scout_hp_ratio = 0.0
	if not is_active:
		return
	_complete_tutorial()


func _enter_defeat_scout_step() -> void:
	if _scout_defeated:
		_complete_tutorial()
		return
	_set_step(TutorialStep.DEFEAT_SCOUT, true)
	if not _scout_requested:
		_scout_requested = true
		tutorial_scout_requested.emit()


func _complete_tutorial() -> void:
	if _has_completed:
		return
	_has_completed = true
	is_active = false
	current_step = TutorialStep.COMPLETED
	step_changed.emit(TutorialStep.COMPLETED, _get_step_text(TutorialStep.COMPLETED))
	tutorial_state_updated.emit({"visible": false})
	tutorial_completed.emit()


## Contextual repair tutorial: triggered ONLY once a defensive wall actually takes damage.
func notify_wall_damaged() -> void:
	if repair_tutorial_completed or repair_prompt_shown:
		return
	repair_prompt_shown = true
	contextual_tip_requested.emit(
		Loc.t(&"tut_tip_wall_repair"),
		4.5
	)


## Completes the wall repair tutorial ONLY after an actual successful repair/restoration,
## then shares the snow globe 20-second recharge tip.
func notify_wall_repaired() -> void:
	if repair_tutorial_completed:
		return
	repair_tutorial_completed = true
	if not globe_tip_shown:
		globe_tip_shown = true
		contextual_tip_requested.emit(
			Loc.t(&"tut_tip_snow_globe"),
			3.8
		)


func get_hud_payload(step_advanced: bool = false) -> Dictionary:
	if not is_active:
		return {"visible": false}

	match current_step:
		TutorialStep.MOVE:
			var prog := clampf(_moved_accum / MOVE_THRESHOLD, 0.0, 1.0)
			return {
				"visible": true,
				"step_index": 1,
				"total_steps": TOTAL_STEPS,
				"keys": ["WASD"],
				"title": Loc.t(&"tut_move_title"),
				"detail": Loc.t(&"tut_move_detail"),
				"progress": prog,
				"progress_text": "%d%%" % int(roundf(prog * 100.0)),
				"step_advanced": step_advanced,
			}
		TutorialStep.COLLECT_SNOW:
			var collected := mini(TARGET_SNOWBALLS, _get_snow_collected())
			var prog := clampf(float(collected) / float(TARGET_SNOWBALLS), 0.0, 1.0)
			return {
				"visible": true,
				"step_index": 2,
				"total_steps": TOTAL_STEPS,
				"keys": ["E"],
				"title": Loc.t(&"tut_collect_title"),
				"detail": Loc.t(&"tut_collect_detail"),
				"progress": prog,
				"progress_text": Loc.t(&"tut_collect_progress", [collected, TARGET_SNOWBALLS]),
				"step_advanced": step_advanced,
			}
		TutorialStep.DEFEAT_SCOUT:
			var hits := mini(TARGET_SCOUT_HITS, _scout_hits)
			var prog := clampf(float(hits) / float(TARGET_SCOUT_HITS), 0.0, 1.0)
			var needs_snow := _held_snowballs <= 0
			var lmb_key := Loc.t(&"key_lmb")
			return {
				"visible": true,
				"step_index": 3,
				"total_steps": TOTAL_STEPS,
				"keys": ["E", lmb_key] if needs_snow else [lmb_key],
				"title": Loc.t(&"tut_scout_title"),
				"detail": (
					Loc.t(&"tut_scout_detail_need_snow")
					if needs_snow
					else Loc.t(&"tut_scout_detail_throw")
				),
				"progress": prog,
				"progress_text": Loc.t(&"tut_scout_progress", [hits, TARGET_SCOUT_HITS]),
				"step_advanced": step_advanced,
			}
	return {"visible": false}


func refresh_localization() -> void:
	if is_active:
		_emit_state(false)


func _get_step_text(step: TutorialStep) -> String:
	if STEP_TEXT_KEYS.has(step):
		return Loc.t(STEP_TEXT_KEYS[step])
	return ""


func _get_snow_collected() -> int:
	return maxi(_snowballs_scooped, _held_snowballs)


func _set_step(step: TutorialStep, step_advanced: bool) -> void:
	current_step = step
	var text: String = _get_step_text(step)
	step_changed.emit(step, text)
	_emit_state(step_advanced)


func _emit_state(step_advanced: bool) -> void:
	tutorial_state_updated.emit(get_hud_payload(step_advanced))
