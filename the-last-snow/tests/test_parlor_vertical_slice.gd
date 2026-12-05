extends RefCounted

const ParlorScene := preload("res://scenes/levels/christmas_parlor.tscn")
const ParlorGameManagerScript := preload("res://scripts/gameplay/parlor_game_manager.gd")
const ParlorSnowballControllerScript := preload("res://scripts/snow/parlor_snowball_controller.gd")
const ParlorTutorialControllerScript := preload("res://scripts/gameplay/parlor_tutorial_controller.gd")

var _tree: SceneTree
var _parlor: Node3D = null
var _gm: ParlorGameManager = null


func set_tree(tree: SceneTree) -> void:
	_tree = tree


func before_each() -> void:
	_parlor = ParlorScene.instantiate()
	_gm = _parlor.get_node("GameManager") as ParlorGameManager
	_gm.auto_start_on_ready = false
	_tree.root.add_child(_parlor)


func after_each() -> void:
	if _parlor != null and is_instance_valid(_parlor):
		if _parlor.is_inside_tree():
			_tree.root.remove_child(_parlor)
		_parlor.free()
	_parlor = null
	_gm = null


func test_01_project_settings_and_pre_cinematic_intro_state(t: RefCounted) -> void:
	t.assert_eq(
		ProjectSettings.get_setting("application/run/main_scene", ""),
		"res://menu/main_menu.tscn",
		"main_scene must point to res://menu/main_menu.tscn"
	)
	t.assert_eq(
		ProjectSettings.get_setting("rendering/renderer/rendering_method", ""),
		"gl_compatibility",
		"Compatibility renderer must remain enabled"
	)

	_gm.initialize_and_start(true)
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.INTRO, "starts in INTRO")
	t.assert_false(_gm.parlor.is_gameplay_mode, "all 4 walls visible during INTRO")
	t.assert_true(_gm.parlor.walls_camera_occlusion.visible, "foreground occlusion walls visible in INTRO")
	t.assert_false(_gm.parlor.is_window_broken, "window intact before intro impact")
	t.assert_false(_gm.parlor.is_snow_globe_broken, "snow globe intact before intro impact")
	t.assert_false(_gm.parlor.are_tree_lights_enabled, "tree lights off initially")
	t.assert_false(_gm.parlor.are_castle_lights_enabled, "castle windows off initially")
	t.assert_approx(_gm.snow_grid.get_total_snow(), 0.0, 0.001, "floor has zero snow before magic wave")
	t.assert_false(_gm.player.controls_enabled, "player controls disabled during intro")
	t.assert_false(_gm.hud._hud_root.visible, "gameplay HUD hidden during intro")

	# Verify Nutcracker starts without sword
	var ws := _gm.player.get_node_or_null("WeaponSocket") as Node3D
	t.assert_not_null(ws, "WeaponSocket exists")
	t.assert_false(ws.visible, "Nutcracker starts without sword")
	t.assert_true(_gm.player.get_available_animations().has("idle"), "Nutcracker has idle anim")
	t.assert_true(_gm.player.get_available_animations().has("walk"), "Nutcracker has walk anim")
	t.assert_true(_gm.player.get_available_animations().has("run"), "Nutcracker has run anim")
	t.assert_true(_gm.player.get_available_animations().has("hold_snow"), "Nutcracker has hold_snow anim")
	t.assert_true(_gm.player.get_available_animations().has("throw_snow"), "Nutcracker has throw_snow anim")


func test_02_full_eight_scene_cinematic_timeline_and_real_snow_spread(t: RefCounted) -> void:
	_gm.initialize_and_start(true)
	var ic := _gm.intro_controller

	# Advance past window break (11.15s) -> t = 12.0s
	for _i in range(120):
		ic._process(0.1)
	t.assert_true(_gm.parlor.is_window_broken, "window shattered in scene 3")
	t.assert_true(_gm.window_snow.is_enabled, "window snowfall enabled after window break")
	t.assert_false(_gm.parlor.is_snow_globe_broken, "globe still intact before 14.1s")

	# Advance past globe shatter (14.1s) -> t = 15.0s
	for _i in range(30):
		ic._process(0.1)
	t.assert_true(_gm.parlor.is_snow_globe_broken, "snow globe shattered in scene 4")
	t.assert_true(_gm.parlor.globe_base.visible, "globe base stays visible")
	t.assert_true(_gm.parlor.globe_miniature_village.visible, "miniature village stays visible")

	# Advance midway through magic snow spread (17s -> 20.5s)
	for _i in range(55):
		ic._process(0.1)
	var mid_snow := _gm.snow_grid.get_total_snow()
	t.assert_true(mid_snow > 50.0, "real gameplay snow spreads organically during scene 5")

	# Finish entire cinematic (up to 39.0s)
	for _i in range(190):
		ic._process(0.1)
	t.assert_true(ic.has_finished, "intro finished naturally")
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.TUTORIAL, "transitioned into TUTORIAL")
	t.assert_true(_gm.parlor.is_gameplay_mode, "entered active gameplay mode")
	t.assert_true(_gm.is_first_person_view, "defaults to first-person view")
	t.assert_true(_gm.parlor.walls_camera_occlusion.visible, "all 4 parlor walls visible in first-person view")
	t.assert_true(_gm.player.get_first_person_camera().current, "perspective FirstPersonCamera active")
	t.assert_true(_gm.hud.is_crosshair_visible(), "crosshair visible in first-person gameplay")
	t.assert_true(_gm.parlor.are_tree_lights_enabled, "Christmas tree lights illuminated")
	t.assert_true(_gm.parlor.are_castle_lights_enabled, "castle windows illuminated")
	t.assert_true(_gm.snow_grid.get_total_snow() > 350.0, "full initial gameplay snow preserved")
	t.assert_true(_gm.player.controls_enabled, "player controls enabled")
	t.assert_true(_gm.hud._hud_root.visible, "HUD visible after intro")
	t.assert_eq(_gm._enemies_container.get_child_count(), 1, "scout mouse from Scene 7 seamlessly continues marching toward castle")
	var scout := _gm._enemies_container.get_child(0) as MouseSoldierController
	t.assert_not_null(scout, "handed-off scout is an active MouseSoldierController")
	if scout != null:
		t.assert_eq(scout.state, MouseSoldierController.EnemyState.MOVE, "scout mouse immediately runs toward the castle")
		t.assert_true(scout.is_in_group(&"mouse_enemies"), "scout mouse is targetable in mouse_enemies group")

	# Verify V toggle switches cleanly to isometric diorama view and back
	_gm.set_camera_view_mode(false)
	t.assert_false(_gm.parlor.walls_camera_occlusion.visible, "foreground occlusion walls hidden in isometric mode")
	t.assert_true(_gm.parlor.gameplay_camera.current, "orthographic GameplayCamera active in isometric mode")
	t.assert_false(_gm.hud.is_crosshair_visible(), "crosshair hidden in isometric mode")
	_gm.set_camera_view_mode(true)
	t.assert_true(_gm.player.get_first_person_camera().current, "FirstPersonCamera restored on toggle back")


func test_03_skip_intro_idempotency_and_no_snow_duplication(t: RefCounted) -> void:
	_gm.initialize_and_start(true)
	# Advance partway through snow spread then skip
	for _i in range(195):
		_gm.intro_controller._process(0.1)
	_gm.intro_controller.finish_intro(true)

	var snow_after_first := _gm.snow_grid.get_total_snow()
	t.assert_true(snow_after_first > 350.0, "skip generates full initial snow")
	t.assert_true(_gm.parlor.is_window_broken, "skip sets broken window")
	t.assert_true(_gm.parlor.is_snow_globe_broken, "skip sets broken globe")
	t.assert_true(_gm.parlor.is_gameplay_mode, "skip hides foreground walls")
	t.assert_eq(_gm.tutorial_controller.current_step, ParlorTutorialControllerScript.TutorialStep.MOVE, "tutorial starts at step 1")

	# Calling finish_intro again must be 100% idempotent
	_gm.intro_controller.finish_intro(true)
	t.assert_approx(_gm.snow_grid.get_total_snow(), snow_after_first, 0.001, "second finish_intro must not duplicate snow")


func test_04_handheld_snowball_pickup_stack_conservation_and_fp_hands(t: RefCounted) -> void:
	_gm.initialize_and_start(false)
	var sb := _gm.player.get_snowball_controller()

	# Verify nimble handheld speed multiplier across 0..5 snowballs
	t.assert_approx(ParlorSnowballControllerScript.compute_speed_multiplier(0), 1.0, 0.001, "0 snowballs = 100% speed")
	t.assert_true(ParlorSnowballControllerScript.compute_speed_multiplier(5) >= 0.85, "full hands keep nimble movement speed")

	# Move player onto snowy RouteC drift and scoop snow into hands
	var drift_pos := Vector3(0.0, 0.0, 5.2)
	_gm.player.place_at(drift_pos, Vector3(0.0, 0.0, 1.0))
	var floor_before := _gm.snow_grid.get_total_snow()

	var picked_1 := _gm.player.try_toggle_snowball()
	t.assert_true(picked_1, "E scoops a hand-sized snowball from nearby snow")
	t.assert_true(sb.is_holding(), "snowball enters HOLDING state")
	t.assert_eq(sb.get_snowball_count(), 1, "1 snowball held in hands")
	t.assert_true(sb.get_current_radius() <= 0.20, "held snowball fits compactly in hands")
	t.assert_approx(_gm.snow_grid.get_total_snow() + sb.get_held_snow_amount(), floor_before, 0.05, "exact 1:1 snow conservation on pickup")

	# First-person hands viewmodel shows active right-hand snowball
	var hands := _gm.player.get_fp_hands_root()
	t.assert_not_null(hands, "FirstPersonHands viewmodel exists")
	t.assert_true(hands.visible, "FirstPersonHands visible when holding snowballs in FP")

	# Walking around must NOT roll/collect snow from the floor automatically
	var mass_before_walk := sb.get_held_snow_amount()
	var walk_collected := sb.update_snowball(drift_pos + Vector3(0.0, 0.0, 1.0), Vector3(0.0, 0.0, 1.0), Vector3(0.0, 0.0, 1.0), 1.0, 0.25)
	t.assert_approx(walk_collected, 0.0, 0.0001, "walking no longer rolls/collects snow off the floor")
	t.assert_approx(sb.get_held_snow_amount(), mass_before_walk, 0.0001, "held snow unchanged while walking")

	# Scoop additional snowballs up to max capacity (5 in hands)
	for _i in range(4):
		_gm.snow_grid.add_snow_in_radius(drift_pos + Vector3(0.0, 0.0, 0.9), 2.2, 12.0)
		t.assert_true(_gm.player.try_toggle_snowball(), "can scoop additional snowballs into hands")
	t.assert_eq(sb.get_snowball_count(), 5, "hands hold up to 5 snowballs")
	t.assert_false(_gm.player.try_toggle_snowball(), "cannot exceed 5 snowballs in hands")


func test_05_handheld_throw_one_shots_regular_mouse_and_returns_snow(t: RefCounted) -> void:
	_gm.initialize_and_start(false)
	var sb := _gm.player.get_snowball_controller()

	# Spawn regular Mouse Soldiers and verify lowered speed and one-shot HP
	var m1 := _gm.spawn_mouse_soldier("RouteC", false)
	var m2 := _gm.spawn_mouse_soldier("RouteC", false)
	m1.global_position = Vector3(0.0, 0.0, 6.2)
	m2.global_position = Vector3(0.0, 0.0, 9.2)
	t.assert_true(m1.base_speed <= 1.8, "regular mouse base_speed lowered for fair gameplay")
	t.assert_true(m1.max_hp <= 15.0, "regular mouse max_hp lowered for one-snowball defeat")
	t.assert_true(m1.get_available_animations().has("Run"), "MouseSoldier has Run anim")
	t.assert_true(m1.get_available_animations().has("Attack"), "MouseSoldier has Attack anim")

	# Give player 3 snowballs in hands and throw 1 directly at m1
	_gm.player.place_at(Vector3(0.0, 0.0, 3.2), Vector3(0.0, 0.0, 1.0))
	sb.set_snowballs_for_test(3, 8.0)
	var proj := _gm.player.try_launch_snowball(Vector3(0.0, -0.1, 1.0).normalized())
	t.assert_not_null(proj, "handheld snowball throws cleanly")
	t.assert_eq(sb.get_snowball_count(), 2, "throwing 1 snowball leaves 2 remaining in hands")
	t.assert_true(sb.is_holding(), "player remains holding remaining snowballs")

	var metrics := {"hits": 0, "returned": 0.0}
	proj.enemy_hit.connect(func(_e: Node3D, _d: float, c: int, _p: Vector3) -> void: metrics["hits"] = c)
	proj.broke_apart.connect(func(_pos: Vector3, ret: float, _obs: bool) -> void: metrics["returned"] = ret)

	var floor_before_scatter := _gm.snow_grid.get_total_snow()
	for _i in range(60):
		if proj.is_finished:
			break
		proj.step_projectile(0.03)

	t.assert_eq(int(metrics["hits"]), 1, "thrown snowball hits target mouse cleanly")
	t.assert_eq(m1.state, MouseSoldierController.EnemyState.DEFEATED, "regular mouse defeated by a single snowball")
	t.assert_true(proj.is_finished, "handheld snowball bursts on impact")
	t.assert_true(float(metrics["returned"]) > 0.5, "snowball returns 50% of its snow to floor")
	t.assert_approx(_gm.snow_grid.get_total_snow(), floor_before_scatter + float(metrics["returned"]), 0.1, "returned snow added cleanly to grid")

	# Wait cooldown and throw a second snowball at m2
	sb.update_snowball(Vector3(0.0, 0.0, 3.2), Vector3(0.0, 0.0, 1.0), Vector3.ZERO, 0.0, 0.3)
	var proj2 := _gm.player.try_launch_snowball(Vector3(0.0, -0.05, 1.0).normalized())
	t.assert_not_null(proj2, "can throw second snowball from stack")
	t.assert_eq(sb.get_snowball_count(), 1, "stack decrements to 1 remaining")
	for _i in range(60):
		if proj2.is_finished:
			break
		proj2.step_projectile(0.03)
	t.assert_eq(m2.state, MouseSoldierController.EnemyState.DEFEATED, "second regular mouse also defeated in one snowball")


func test_06_mouse_speed_snow_vs_cleared_wood_and_castle_defeat(t: RefCounted) -> void:
	_gm.initialize_and_start(false)
	var test_pos := Vector3(0.0, 0.0, 5.2)
	_gm.snow_grid.add_snow_in_radius(test_pos, 1.5, 25.0)
	var snow_mult := _gm.snow_grid.get_surface_speed_multiplier(test_pos)
	t.assert_true(snow_mult < 0.65, "deep snow strongly slows mice (~0.45)")

	# Clear snow in that spot -> exposed wood restores 1.0 speed!
	_gm.snow_grid.collect_snow_in_radius(test_pos, 1.6, 200.0)
	var wood_mult := _gm.snow_grid.get_surface_speed_multiplier(test_pos)
	t.assert_approx(wood_mult, 1.0, 0.001, "cleared wooden floor lets mice move at 100% speed")

	# Castle health damage -> defeat state
	_gm.castle_health.take_damage(30.0)
	t.assert_approx(_gm.castle_health.current_hp, 70.0, 0.001, "castle takes damage cleanly")
	_gm.castle_health.take_damage(80.0)
	t.assert_true(_gm.castle_health.is_destroyed(), "castle destroyed at 0 HP")
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.DEFEAT, "game transitions to DEFEAT")
	t.assert_false(_gm.player.controls_enabled, "controls disabled on DEFEAT")
	t.assert_true(_gm.hud._defeat_overlay.visible, "defeat screen shown")


func test_07_window_replenishment_fireplace_melting_tutorial_and_restart(t: RefCounted) -> void:
	_gm.initialize_and_start(false)

	# 1. Window snow replenishment
	var win_zone := _gm.parlor.get_marker_position("Snow_Accumulation_Zone")
	_gm.snow_grid.collect_snow_in_radius(win_zone, 3.5, 200.0)
	var before_gust := _gm.snow_grid.get_snow_in_radius(win_zone, 3.2)
	var added := _gm.window_snow.trigger_snow_gust()
	t.assert_true(added > 15.0, "window gust deposits fresh snow near broken window")
	t.assert_true(_gm.snow_grid.get_snow_in_radius(win_zone, 3.2) > before_gust + 15.0, "snow grid records window snow")

	# 2. Fireplace melting (ground + held snowball + add_fuel)
	var hearth := _gm.fireplace_heat.get_heat_origin()
	_gm.snow_grid.add_snow_in_radius(hearth, 2.5, 18.0)
	var snow_before_melt := _gm.snow_grid.get_snow_in_radius(hearth, 3.5)
	var sb := _gm.player.get_snowball_controller()
	sb.set_snowballs_for_test(3, 10.0)
	sb.global_position = hearth
	var r0 := _gm.fireplace_heat.get_current_heat_radius()
	_gm.fireplace_heat.add_fuel(0.5)
	t.assert_true(_gm.fireplace_heat.get_current_heat_radius() > r0, "add_fuel expands fireplace heat radius")
	_gm.fireplace_heat.step_melting(1.0)
	t.assert_true(_gm.snow_grid.get_snow_in_radius(hearth, 3.5) < snow_before_melt, "fireplace melts ground snow")
	t.assert_true(sb.snow_amount < 30.0, "fireplace melts held snowballs in heat zone")

	# 3. 7-step interactive tutorial progression
	var tut := _gm.tutorial_controller
	t.assert_eq(tut.current_step, ParlorTutorialControllerScript.TutorialStep.MOVE, "step 1: WASD")
	tut.notify_player_moved(3.0)
	t.assert_eq(tut.current_step, ParlorTutorialControllerScript.TutorialStep.CREATE_SNOWBALL, "step 2: press E")
	tut.notify_snowball_created(8.0)
	t.assert_eq(tut.current_step, ParlorTutorialControllerScript.TutorialStep.ROLL_SNOWBALL, "step 3: scoop more")
	tut.notify_snowball_updated(3.0, 5.0, true)
	t.assert_eq(tut.current_step, ParlorTutorialControllerScript.TutorialStep.SLOWDOWN_DEMO, "step 4: hand capacity info")
	tut._process(2.6)
	t.assert_eq(tut.current_step, ParlorTutorialControllerScript.TutorialStep.LAUNCH_SNOWBALL, "step 5: throw + mouse")
	t.assert_eq(_gm._enemies_container.get_child_count(), 1, "tutorial spawns 1 mouse on step 5")
	tut.notify_snowball_launched(8.0)
	t.assert_eq(tut.current_step, ParlorTutorialControllerScript.TutorialStep.CLEARED_PATH_TIP, "step 6: cleared path tip")
	tut._process(4.5)
	t.assert_eq(tut.current_step, ParlorTutorialControllerScript.TutorialStep.DEFEND_CASTLE, "step 7: defend castle")
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.PLAYING, "entered PLAYING after tutorial")

	# 4. First-person mouse look yaw/pitch clamping and pause crosshair toggle
	_gm.player.apply_mouse_look(Vector2(0.0, -5000.0))
	t.assert_true(rad_to_deg(_gm.player.get_head_pivot().rotation.x) <= 55.5, "FP pitch up clamped <= +55 deg")
	_gm.player.apply_mouse_look(Vector2(0.0, 10000.0))
	t.assert_true(rad_to_deg(_gm.player.get_head_pivot().rotation.x) >= -62.5, "FP pitch down clamped >= -62 deg")
	_gm.set_paused(true)
	t.assert_false(_gm.hud.is_crosshair_visible(), "crosshair hidden when paused")
	_gm.set_paused(false)
	t.assert_true(_gm.hud.is_crosshair_visible(), "crosshair restored after resume")

	# 5. Restart resets everything cleanly
	_gm.castle_health.take_damage(45.0)
	_gm.restart_game(false)
	t.assert_approx(_gm.castle_health.current_hp, 100.0, 0.001, "restart restores castle HP")
	t.assert_eq(_gm._enemies_container.get_child_count(), 0, "restart clears enemies")
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.TUTORIAL, "restart enters clean TUTORIAL")


func test_08_main_menu_loads_cast_audio_buses_and_wires_parlor_game_scene(t: RefCounted) -> void:
	t.assert_true(AudioServer.get_bus_index(&"Master") != -1, "Master audio bus exists")
	t.assert_true(AudioServer.get_bus_index(&"Music") != -1, "Music audio bus exists")
	t.assert_true(AudioServer.get_bus_index(&"SFX") != -1, "SFX audio bus exists")

	var menu_packed: PackedScene = load("res://menu/main_menu.tscn")
	t.assert_not_null(menu_packed, "res://menu/main_menu.tscn must load")
	if menu_packed == null:
		return

	var menu: Control = menu_packed.instantiate()
	_tree.root.add_child(menu)

	var gs: PackedScene = menu.get("game_scene")
	t.assert_not_null(gs, "MainMenu.game_scene must be assigned")
	if gs != null:
		t.assert_eq(gs.resource_path, "res://scenes/levels/christmas_parlor.tscn", "MainMenu launches christmas_parlor.tscn")

	var cast_arr: Array = menu.get("cast")
	t.assert_eq(cast_arr.size(), 2, "MainMenu cast contains Nutcracker and Rat King")

	var music_player: AudioStreamPlayer = menu.get("music_player")
	t.assert_not_null(music_player, "MainMenu creates background music_player")
	if music_player != null:
		t.assert_eq(music_player.bus, &"Music", "MainMenu music routes through Music bus")
		t.assert_not_null(music_player.stream, "MainMenu music stream is loaded")
		t.assert_true(music_player.playing, "MainMenu music starts playing on entry")

	var duel: Node = menu.get("duel")
	t.assert_not_null(duel, "CastStage duel showcase is instantiated")
	if duel != null:
		var models: Array = duel.get("models")
		t.assert_eq(models.size(), 2, "CastStage instantiated both Nutcracker and Rat King 3D models")
		var players: Array = duel.get("players")
		t.assert_eq(players.size(), 2, "CastStage resolved AnimationPlayers for both models")
		if players.size() == 2 and players[1] != null:
			var rat_ap: AnimationPlayer = players[1]
			for anim_name in ["Walk", "Ram", "SwordSlash", "RageRoar"]:
				t.assert_true(rat_ap.has_animation(anim_name), "Menu Rat King has animation %s" % anim_name)

	_tree.root.remove_child(menu)
	menu.free()


func test_09_rat_king_boss_in_parlor_animations_stun_and_victory(t: RefCounted) -> void:
	_gm.initialize_and_start(false)
	_gm.tutorial_controller.skip_tutorial() if _gm.tutorial_controller.has_method("skip_tutorial") else null
	_gm.current_state = ParlorGameManagerScript.GameState.PLAYING

	var boss: RatKingController = _gm.spawn_rat_king("RouteC")
	t.assert_not_null(boss, "spawn_rat_king spawns RatKingController in parlor")
	if boss == null:
		return

	var anims := boss.get_available_animations()
	t.assert_true(anims.has("Walk"), "Parlor Rat King has Walk animation")
	t.assert_true(anims.has("Ram"), "Parlor Rat King has Ram animation")
	t.assert_true(anims.has("SwordSlash"), "Parlor Rat King has SwordSlash animation")
	t.assert_true(anims.has("RageRoar"), "Parlor Rat King has RageRoar animation")
	t.assert_true(_gm.hud._boss_panel.visible, "Boss health bar is visible when Rat King spawns")

	# Repeated handheld snowball barrage (3 hits) stuns the Rat King
	var hp_before := boss.current_hp
	t.assert_true(boss.apply_snowball_impact(22.0, Vector3.BACK, 6.0, 8.0, 901), "Rat King accepts handheld hit 1")
	t.assert_true(boss.apply_snowball_impact(22.0, Vector3.BACK, 6.0, 8.0, 902), "Rat King accepts handheld hit 2")
	t.assert_true(boss.apply_snowball_impact(22.0, Vector3.BACK, 6.0, 8.0, 903), "Rat King accepts handheld hit 3")
	t.assert_true(boss.current_hp < hp_before, "Rat King HP drops on snowball hits")
	t.assert_eq(boss.state, RatKingController.BossState.STUNNED, "3 handheld snowballs stun Rat King")
	t.assert_true(boss.get_node("StunHalo").visible, "StunHalo visible while Rat King is stunned")

	# Defeating Rat King triggers VICTORY and cleans up HUD
	boss.apply_snowball_impact(500.0, Vector3.BACK, 8.0, 40.0, 904)
	t.assert_eq(boss.state, RatKingController.BossState.DEFEATED, "Rat King enters DEFEATED at 0 HP")
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.VICTORY, "ParlorGameManager transitions to VICTORY")
	t.assert_false(_gm.hud._boss_panel.visible, "Boss bar hidden after victory")
	t.assert_true(_gm.hud._victory_overlay.visible, "Victory overlay shown after defeating Rat King")
