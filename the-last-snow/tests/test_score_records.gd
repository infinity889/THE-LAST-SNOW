extends RefCounted

const ParlorScene := preload("res://scenes/levels/christmas_parlor.tscn")
const ParlorGameManagerScript := preload("res://scripts/gameplay/parlor_game_manager.gd")
const ScoreRecordsScript := preload("res://scripts/gameplay/score_records.gd")

const TEST_SCORE_PATH := "user://test_score_records_isolated.cfg"

var _tree: SceneTree = null
var _parlor: RoomEnvironment = null
var _gm: ParlorGameManager = null


func set_tree(tree: SceneTree) -> void:
	_tree = tree


func before_each() -> void:
	ScoreRecordsScript.clear_records(TEST_SCORE_PATH)
	if FileAccess.file_exists(TEST_SCORE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SCORE_PATH))


func after_each() -> void:
	if _parlor != null and is_instance_valid(_parlor):
		if _parlor.get_parent() != null:
			_parlor.get_parent().remove_child(_parlor)
		_parlor.free()
	_parlor = null
	_gm = null
	if FileAccess.file_exists(TEST_SCORE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SCORE_PATH))
	Loc.set_locale(&"ru", false)


func _spawn_parlor() -> void:
	_parlor = ParlorScene.instantiate() as RoomEnvironment
	_gm = _parlor.get_node("GameManager") as ParlorGameManager
	_gm.auto_start_on_ready = false
	_gm.score_storage_path = TEST_SCORE_PATH
	_tree.root.add_child(_parlor)
	_gm.initialize_and_start(false)


func test_01_score_formula_formatting_and_top5_persistence(t: RefCounted) -> void:
	t.assert_eq(ScoreRecordsScript.format_score(0), "0", "Format 0")
	t.assert_eq(ScoreRecordsScript.format_score(950), "950", "Format 3-digit score")
	t.assert_eq(ScoreRecordsScript.format_score(4320), "4 320", "Format 4-digit score with thousands separator")

	# Verify deterministic score calculation
	var defeat_stats := {
		"soldiers_defeated": 8,
		"archers_defeated": 2,
		"waves_completed": 1,
		"walls_repaired": 2,
		"boss_defeated": false,
		"castle_hp": 0.0,
		"time_seconds": 120.0,
		"highest_wave_reached": 2,
	}
	# 8*100 + 2*150 + 1*300 + 2*50 = 1500
	t.assert_eq(ScoreRecordsScript.compute_score(defeat_stats), 1500, "Defeat score matches formula")

	var victory_stats := {
		"soldiers_defeated": 10,
		"archers_defeated": 4,
		"waves_completed": 3,
		"walls_repaired": 3,
		"boss_defeated": true,
		"castle_hp": 80.0,
		"time_seconds": 220.0,
		"highest_wave_reached": 4,
	}
	# 10*100 + 4*150 + 3*300 + 3*50 + 1500 + 80*15 + (420-220)*3 = 1000+600+900+150+1500+1200+600 = 5950
	t.assert_eq(ScoreRecordsScript.compute_score(victory_stats), 5950, "Victory score includes boss, castle HP, and speed bonus")

	# Record 6 runs and verify Top-5 cap, descending order, and new record flag
	var r1 := ScoreRecordsScript.record_run(defeat_stats, false, TEST_SCORE_PATH, true)
	t.assert_true(bool(r1["is_new_record"]), "First positive run sets new record")
	t.assert_eq(int(r1["best_score"]), 1500, "Best score persisted as 1500")

	var r2 := ScoreRecordsScript.record_run(victory_stats, true, TEST_SCORE_PATH, true)
	t.assert_true(bool(r2["is_new_record"]), "Higher victory score sets new record")
	t.assert_eq(int(r2["best_score"]), 5950, "Best score updated to 5950")
	t.assert_eq(int(r2["rank"]), 1, "Highest score ranked #1")

	for extra in [1, 2, 3, 4]:
		var s := defeat_stats.duplicate()
		s["soldiers_defeated"] = extra * 2
		ScoreRecordsScript.record_run(s, false, TEST_SCORE_PATH, true)

	var loaded_best := ScoreRecordsScript.load_best_score(TEST_SCORE_PATH)
	var loaded_board := ScoreRecordsScript.load_leaderboard(TEST_SCORE_PATH)
	t.assert_eq(loaded_best, 5950, "Best score reloaded accurately from disk")
	t.assert_eq(loaded_board.size(), 5, "Leaderboard capped cleanly at Top-5 entries")
	t.assert_eq(int(loaded_board[0]["score"]), 5950, "Top entry is highest score")
	t.assert_true(int(loaded_board[0]["score"]) >= int(loaded_board[1]["score"]), "Leaderboard sorted descending")


func test_02_parlor_live_score_hud_victory_record_and_multilingual_leaderboard(t: RefCounted) -> void:
	_spawn_parlor()
	_gm.skip_tutorial()

	# Defeat a soldier -> live score updates on HUD
	var soldier := _gm.spawn_mouse_soldier("RouteA", false, Vector3(-4.0, 0.0, -5.0))
	soldier.apply_snowball_impact(60.0, Vector3.BACK, 5.0, 8.0, 7701)
	t.assert_eq(_gm.current_score, 100, "Defeating 1 soldier grants 100 live score")
	t.assert_eq(_gm.hud._score_value_label.text, "100", "HUD score card displays live score")

	# Defeat Rat King -> victory records score, sets new record, and renders leaderboard in RU/EN/KK
	_gm.start_boss_intro()
	_gm.cinematics.finish_boss_intro()
	_gm.gameplay_elapsed_seconds = 240.0
	_gm.active_boss.apply_snowball_impact(350.0, Vector3.BACK, 10.0, 30.0, 7702)
	_gm.cinematics.finish_victory_cinematic()

	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.VICTORY, "Reached VICTORY")
	t.assert_true(_gm.current_score > 1500, "Victory score includes boss + castle + speed bonuses")
	t.assert_true(_gm.is_new_record, "First victory marks NEW RECORD")
	t.assert_true(_gm.hud._victory_score_label.visible, "Victory score label visible")
	t.assert_true(_gm.hud._victory_new_record_label.visible, "Victory new record badge visible")
	t.assert_true(_gm.hud._victory_board_panel.visible, "Victory leaderboard panel visible")
	t.assert_true(_gm.hud._victory_board_title.text.contains("ТАБЛИЦА РЕКОРДОВ"), "Leaderboard title in RU")

	# Live locale switch to EN and KK re-renders score & leaderboard cleanly
	Loc.set_locale(&"en", false)
	t.assert_true(_gm.hud._victory_score_label.text.contains("SCORE:"), "Victory score re-translated to EN")
	t.assert_true(_gm.hud._victory_board_title.text.contains("LEADERBOARD"), "Leaderboard title re-translated to EN")

	Loc.set_locale(&"kk", false)
	t.assert_true(_gm.hud._victory_score_label.text.contains("ҰПАЙ:"), "Victory score re-translated to KK")
	t.assert_true(_gm.hud._victory_board_title.text.contains("РЕКОРДТАР КЕСТЕСІ"), "Leaderboard title re-translated to KK")

	# Restart loads persisted best score and resets current run score to 0
	_gm.restart_game(false)
	t.assert_eq(_gm.current_score, 0, "Restart resets live score to 0")
	t.assert_true(_gm.best_score > 1500, "Restart preserves persisted best score")
	t.assert_true(_gm.hud._score_best_label.visible, "HUD shows persisted Best Score on next run")
