extends RefCounted

const GameManagerScript := preload("res://scripts/core/game_manager.gd")

var _tree: SceneTree


func set_tree(tree: SceneTree) -> void:
	_tree = tree


func test_01_loc_returns_russian_strings_and_safe_fallback(t: RefCounted) -> void:
	var loc_script: Script = load("res://scripts/ui/loc.gd")
	t.assert_not_null(loc_script, "loc.gd must exist")
	if loc_script == null:
		return

	var title: String = str(loc_script.call("t", &"title"))
	var play_btn: String = str(loc_script.call("t", &"btn_play"))
	var wave_fmt: String = str(loc_script.call("t", &"hud_wave", [2, 3]))
	var unknown: String = str(loc_script.call("t", &"nonexistent_key_xyz"))

	t.assert_true(title.length() > 4, "title string non-empty")
	t.assert_eq(play_btn, "Играть", "Play button in Russian")
	t.assert_true(wave_fmt.contains("2/3"), "format args substituted in wave label")
	t.assert_eq(unknown, "nonexistent_key_xyz", "unknown key falls back safely to key name")


func test_02_audio_manager_synthesizes_music_and_12_sfx_cleanly(t: RefCounted) -> void:
	var audio_script: Script = load("res://scripts/audio/audio_manager.gd")
	t.assert_not_null(audio_script, "audio_manager.gd must exist")
	if audio_script == null:
		return

	var audio: Node = audio_script.new()
	_tree.root.add_child(audio)

	t.assert_not_null(audio.call("get_music_stream"), "music AudioStreamWAV synthesized")
	var expected_sfx: Array[StringName] = [
		&"clock",
		&"snow_crunch",
		&"launch",
		&"hit",
		&"build",
		&"wall_break",
		&"ice",
		&"sword",
		&"crown",
		&"boss_alert",
		&"victory",
		&"defeat",
	]
	for sfx_name in expected_sfx:
		t.assert_true(bool(audio.call("has_sfx", sfx_name)), "has synthesized SFX: %s" % sfx_name)

	audio.call("set_music_volume", 0.5)
	audio.call("set_sfx_volume", 0.75)
	t.assert_approx(float(audio.get("music_volume")), 0.5, 0.001, "music volume stored")
	t.assert_approx(float(audio.get("sfx_volume")), 0.75, 0.001, "sfx volume stored")

	# Safe to invoke in headless without crashing
	audio.call("start_music")
	audio.call("play_sfx", &"clock")
	audio.call("play_sfx", &"victory")
	audio.call("stop_music")

	_tree.root.remove_child(audio)
	audio.free()


func test_03_tutorial_controller_four_action_steps_skip_and_wave1_handoff(t: RefCounted) -> void:
	var game_packed: PackedScene = load("res://scenes/game.tscn")
	var game: Node3D = game_packed.instantiate()
	_tree.root.add_child(game)

	var gm: Node = game.get_node("GameManager")
	var tut: Node = game.get_node("TutorialController")
	var player: Node3D = game.get_node("Player/Nutcracker")
	var grid: Node3D = game.get_node("World/SnowGrid")
	var bs: Node3D = game.get_node("BuildingSystem")
	var enemies_root: Node = game.get_node("Enemies")

	t.assert_true(tut.has_method("skip_tutorial"), "TutorialController script attached in game.tscn")
	if not tut.has_method("skip_tutorial"):
		_tree.root.remove_child(game)
		game.free()
		return

	var steps_enum: Dictionary = tut.get_script().get("Step")

	# Start tutorial -> Step 1: MOVE
	gm.call("start_session", true)
	t.assert_eq(int(tut.get("current_step")), steps_enum["MOVE"], "starts at MOVE step")

	# Complete MOVE -> Step 2: ROLL
	player.emit_signal("player_moved", 2.5)
	t.assert_eq(int(tut.get("current_step")), steps_enum["ROLL"], "advances to ROLL step")

	# Complete ROLL -> Step 3: LAUNCH (spawns 1 tutorial dummy mouse!)
	var sb: Node3D = player.call("get_snowball_controller")
	sb.call("toggle_snowball", player.position, Vector3.FORWARD)
	sb.set("mass", 25.0)
	sb.emit_signal("mass_changed", 25.0, 100.0)
	t.assert_eq(int(tut.get("current_step")), steps_enum["LAUNCH"], "advances to LAUNCH step")
	t.assert_true(enemies_root.get_child_count() >= 1, "spawned tutorial training mouse")

	# Defeat training mouse -> Step 4: BUILD
	for e in enemies_root.get_children():
		if is_instance_valid(e) and e.has_method("apply_snowball_hit"):
			e.call("apply_snowball_hit", 999.0, Vector3.FORWARD, 25.0, 777)
	t.assert_eq(int(tut.get("current_step")), steps_enum["BUILD"], "advances to BUILD step")

	# Build a SnowWall -> finishes tutorial, resets snow to 300, starts WAVE_1!
	player.position = Vector3(-3.0, 0.0, 2.4)
	var modes: Dictionary = bs.get_script().get("BuildType")
	var wall: Node3D = bs.call("try_build_at_slot", modes["WALL"], game.get_node("World/BuildSlots/Slot_C2"))
	t.assert_not_null(wall, "built tutorial barricade")
	t.assert_eq(int(tut.get("current_step")), steps_enum["DONE"], "tutorial finished")
	t.assert_eq(gm.get("current_state"), GameManagerScript.State.WAVE_1, "handed off to WAVE_1")
	t.assert_approx(float(grid.call("get_total_floor_snow")), 300.0, 0.1, "arena snow reset to 300 for Wave 1")

	# Also verify skip_tutorial() jumps cleanly from MOVE straight to WAVE_1
	gm.call("start_session", true)
	t.assert_eq(int(tut.get("current_step")), steps_enum["MOVE"], "restarted at MOVE")
	tut.call("skip_tutorial")
	t.assert_eq(gm.get("current_state"), GameManagerScript.State.WAVE_1, "skip_tutorial starts WAVE_1")

	_tree.root.remove_child(game)
	game.free()


func test_04_full_ui_flow_pause_epilogue_result_and_three_consecutive_restarts(t: RefCounted) -> void:
	var game_packed: PackedScene = load("res://scenes/game.tscn")
	var game: Node3D = game_packed.instantiate()
	_tree.root.add_child(game)

	var gm: Node = game.get_node("GameManager")
	var ui: Node = game.get_node_or_null("UI/GameUI")
	var grid: Node3D = game.get_node("World/SnowGrid")
	var base: Node3D = game.get_node("World/Base")

	t.assert_not_null(ui, "UI/GameUI exists in game.tscn")
	if ui == null:
		_tree.root.remove_child(game)
		game.free()
		return

	# Starts in MAIN_MENU with MainMenuOverlay visible
	t.assert_eq(gm.get("current_state"), GameManagerScript.State.MAIN_MENU, "boots in MAIN_MENU")
	t.assert_true(bool(ui.call("is_overlay_visible", &"main_menu")), "MainMenu visible at boot")

	# Click Play -> PROLOGUE -> Skip -> TUTORIAL -> Skip -> WAVE_1
	ui.call("on_play_pressed")
	t.assert_eq(gm.get("current_state"), GameManagerScript.State.PROLOGUE, "Play enters PROLOGUE")
	t.assert_true(bool(ui.call("is_overlay_visible", &"prologue")), "Prologue visible")

	ui.call("on_skip_prologue_pressed")
	t.assert_eq(gm.get("current_state"), GameManagerScript.State.TUTORIAL, "Skip Prologue enters TUTORIAL")
	t.assert_true(bool(ui.call("is_overlay_visible", &"hud")), "HUD visible in TUTORIAL")

	ui.call("on_skip_tutorial_pressed")
	t.assert_eq(gm.get("current_state"), GameManagerScript.State.WAVE_1, "Skip Tutorial enters WAVE_1")

	# Pause & resume
	ui.call("toggle_pause")
	t.assert_eq(gm.get("current_state"), GameManagerScript.State.PAUSED, "enters PAUSED")
	t.assert_true(bool(ui.call("is_overlay_visible", &"pause")), "Pause overlay visible")
	ui.call("toggle_pause")
	t.assert_eq(gm.get("current_state"), GameManagerScript.State.WAVE_1, "resumes WAVE_1")

	# Victory shows Epilogue first -> To Result shows ResultOverlay
	gm.call("finish_game", true, &"boss_defeated")
	t.assert_true(bool(ui.call("is_overlay_visible", &"epilogue")), "Victory shows Epilogue first")
	ui.call("on_epilogue_continue_pressed")
	t.assert_true(bool(ui.call("is_overlay_visible", &"result")), "Result visible after Epilogue")

	# GDD §18.4 QA requirement: 3 consecutive clean restarts without leaks/broken state!
	for run_idx in range(3):
		ui.call("on_play_again_pressed")
		t.assert_eq(gm.get("current_state"), GameManagerScript.State.WAVE_1, "restart %d enters WAVE_1" % (run_idx + 1))
		t.assert_approx(float(base.get("current_hp")), 100.0, 0.01, "restart %d restores 100 HP" % (run_idx + 1))
		t.assert_approx(float(grid.call("get_total_floor_snow")), 300.0, 0.1, "restart %d restores 300 snow" % (run_idx + 1))
		# Damage base to defeat -> ResultOverlay visible directly (no epilogue on defeat)
		base.call("take_damage", 999.0)
		t.assert_eq(gm.get("current_state"), GameManagerScript.State.DEFEAT, "run %d ends in DEFEAT" % (run_idx + 1))
		t.assert_true(bool(ui.call("is_overlay_visible", &"result")), "run %d shows Result overlay" % (run_idx + 1))

	_tree.root.remove_child(game)
	game.free()
