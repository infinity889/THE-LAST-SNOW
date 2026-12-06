extends RefCounted

const ParlorScene := preload("res://scenes/levels/christmas_parlor.tscn")
const ParlorGameManagerScript := preload("res://scripts/gameplay/parlor_game_manager.gd")
const ParlorWaveManagerScript := preload("res://scripts/gameplay/parlor_wave_manager.gd")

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
	if _tree != null and _tree.paused:
		_tree.paused = false
	if _parlor != null and is_instance_valid(_parlor):
		if _parlor.is_inside_tree():
			_tree.root.remove_child(_parlor)
		_parlor.free()
	_parlor = null
	_gm = null


func test_01_wave_definitions_exact_counts_compositions_and_caps(t: RefCounted) -> void:
	var defs := ParlorWaveManagerScript.build_default_wave_definitions()
	t.assert_eq(defs.size(), 3, "Exactly 3 regular waves defined")

	var w1 := defs[0]
	t.assert_eq(int(w1["wave_number"]), 1, "Wave 1 number")
	t.assert_eq(String(w1["wave_name"]), "ПЕРВОЕ НАСТУПЛЕНИЕ", "Wave 1 Russian name")
	t.assert_eq(int(w1["soldier_count"]), 8, "Wave 1 has 8 soldiers")
	t.assert_eq(int(w1["archer_count"]), 0, "Wave 1 has 0 archers")
	t.assert_eq(int(w1["max_simultaneous"]), 5, "Wave 1 max simultaneous = 5")
	t.assert_approx(float(w1["preparation_duration"]), 6.0, 0.01, "Wave 1 prep = 6s")

	var w2 := defs[1]
	t.assert_eq(int(w2["wave_number"]), 2, "Wave 2 number")
	t.assert_eq(String(w2["wave_name"]), "ТАКТИЧЕСКОЕ НАСТУПЛЕНИЕ", "Wave 2 Russian name")
	t.assert_eq(int(w2["soldier_count"]), 8, "Wave 2 has 8 soldiers")
	t.assert_eq(int(w2["archer_count"]), 3, "Wave 2 has 3 archers")
	t.assert_eq(int(w2["max_simultaneous"]), 6, "Wave 2 max simultaneous = 6")
	t.assert_eq((w2["groups"] as Array).size(), 3, "Wave 2 has 3 attack groups")

	var w3 := defs[2]
	t.assert_eq(int(w3["wave_number"]), 3, "Wave 3 number")
	t.assert_eq(String(w3["wave_name"]), "ПОСЛЕДНЯЯ ОБОРОНА", "Wave 3 Russian name")
	t.assert_eq(int(w3["soldier_count"]), 11, "Wave 3 has 11 soldiers")
	t.assert_eq(int(w3["archer_count"]), 4, "Wave 3 has 4 archers")
	t.assert_eq(int(w3["max_simultaneous"]), 8, "Wave 3 max simultaneous = 8")
	t.assert_eq((w3["groups"] as Array).size(), 3, "Wave 3 has 3 attack groups")

	# Verify expanded spawn queue counts match declared totals for every wave
	_gm.initialize_and_start(false)
	var wm := _gm.wave_manager
	for wnum in [1, 2, 3]:
		wm.start_wave(wnum)
		var expected_total := int(defs[wnum - 1]["soldier_count"]) + int(defs[wnum - 1]["archer_count"])
		t.assert_eq(wm.total_planned_enemies, expected_total, "Wave %d planned queue matches exact total (%d)" % [wnum, expected_total])
		var s_cnt := 0
		var a_cnt := 0
		for item in wm._pending_spawns:
			if item["type"] == ParlorWaveManagerScript.ENEMY_SOLDIER:
				s_cnt += 1
			elif item["type"] == ParlorWaveManagerScript.ENEMY_ARCHER:
				a_cnt += 1
			else:
				t.assert_true(false, "Unexpected enemy type in Wave %d: %s" % [wnum, str(item["type"])])
		t.assert_eq(s_cnt, int(defs[wnum - 1]["soldier_count"]), "Wave %d expanded soldiers exact" % wnum)
		t.assert_eq(a_cnt, int(defs[wnum - 1]["archer_count"]), "Wave %d expanded archers exact" % wnum)


func test_02_tutorial_skip_isolation_and_intro_watch_vs_skip_parity(t: RefCounted) -> void:
	# Run 1: Watch entire intro naturally -> private mouse from Scene 7 seamlessly persists!
	_gm.initialize_and_start(true)
	for _i in range(400):
		if _gm.intro_controller.has_finished:
			break
		_gm.intro_controller._process(0.1)
	var watched_snow := _gm.snow_grid.get_total_snow()
	var watched_walls := _gm.castle_walls.get_intact_wall_count()
	var watched_enemies := _gm._enemies_container.get_child_count()
	var watched_state := _gm.current_state
	t.assert_eq(watched_enemies, 1, "watching intro seamlessly hands off the revealed private mouse soldier")

	# Skipping tutorial while cutscene scout is alive keeps him alive and adopts him into Wave 1!
	var scout := _gm._enemies_container.get_child(0) as MouseSoldierController
	_gm.skip_tutorial()
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.WAVE_1, "skip_tutorial after watched intro starts Wave 1")
	t.assert_true(is_instance_valid(scout) and scout.is_in_group(&"mouse_enemies"), "cutscene mouse soldier stays alive into Wave 1")
	t.assert_true(_gm.wave_manager.is_registered_wave_enemy(scout), "cutscene mouse soldier is adopted into Wave 1 tracking")
	t.assert_eq(_gm.wave_manager.total_planned_enemies, 8, "Wave 1 total planned count remains exact 8 with adopted vanguard")
	t.assert_eq(_gm.wave_manager.currently_alive_enemies, 1, "Wave 1 starts with 1 alive enemy (adopted cutscene mouse)")
	t.assert_eq(_gm.wave_manager.remaining_to_spawn, 7, "Wave 1 schedules 7 remaining enemies after adopting cutscene mouse")
	t.assert_eq(_gm.wave_manager.get_remaining_enemies(), 8, "Wave 1 remaining total is exact 8")
	_simulate_clear_current_wave(8, 5, t, 1)
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.PREPARATION_1, "Wave 1 completes cleanly after defeating cutscene mouse + 7 spawns")

	# Run 2: Skip intro immediately (before Scene 7) -> 100% parity including private scout mouse!
	_gm.start_new_game_with_intro()
	_gm.intro_controller.finish_intro(true)
	t.assert_approx(_gm.snow_grid.get_total_snow(), watched_snow, 0.01, "watch vs skip produces identical snow")
	t.assert_eq(_gm.castle_walls.get_intact_wall_count(), watched_walls, "watch vs skip produces identical 4 intact walls")
	t.assert_eq(_gm._enemies_container.get_child_count(), watched_enemies, "watch vs skip produces identical enemy count (1 scout mouse)")
	t.assert_eq(_gm.current_state, watched_state, "watch vs skip enters identical state (TUTORIAL)")

	# Watching intro + progressing tutorial to Step 3 reuses the cutscene scout (never spawns a duplicate!)
	_gm.start_new_game_with_intro()
	for _i in range(400):
		if _gm.intro_controller.has_finished:
			break
		_gm.intro_controller._process(0.1)
	var watched_scout := _gm._enemies_container.get_child(0) as MouseSoldierController
	_gm.step_gameplay_progression(0.016)
	t.assert_true(_gm.hud.is_tutorial_card_visible(), "tutorial card visible immediately after cutscene")
	t.assert_true(_gm.hud.is_scout_tracker_visible(), "scout target marker visible immediately for cutscene scout")
	_gm.tutorial_controller.notify_player_moved(2.5)
	_gm.tutorial_controller.notify_snowball_created(8.0)
	_gm.tutorial_controller.notify_snowball_created(8.0)
	_gm.tutorial_controller.notify_snowball_updated(2.0, 5.0, true)
	t.assert_eq(_gm._enemies_container.get_child_count(), 1, "entering Step 3 reuses living cutscene scout without spawning a duplicate")
	t.assert_eq(_gm._enemies_container.get_child(0), watched_scout, "tracked Step 3 target is the exact cutscene scout mouse")
	# Defeating the cutscene scout completes tutorial cleanly and launches Wave 1 with full 12 spawns
	watched_scout.apply_snowball_impact(50.0, Vector3.FORWARD, 5.0, 8.0, 5001)
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.WAVE_1, "defeating cutscene scout transitions cleanly to Wave 1")
	t.assert_false(_gm.hud.is_tutorial_card_visible(), "tutorial card hidden once Wave 1 starts")
	t.assert_false(_gm.hud.is_scout_tracker_visible(), "scout marker hidden once scout is defeated")
	t.assert_eq(_gm.wave_manager.get_remaining_enemies(), 8, "Wave 1 starts with full 8 enemies after scout defeated in tutorial")

	# Restart without intro -> enter Step 3 spawns full-speed scout at Hole A; skipping tutorial adopts it into Wave 1
	_gm.restart_game(false)
	_gm.tutorial_controller.notify_player_moved(2.5)
	_gm.tutorial_controller.notify_snowball_created(8.0)
	_gm.tutorial_controller.notify_snowball_created(8.0)
	_gm.tutorial_controller.notify_snowball_updated(2.0, 5.0, true)
	t.assert_eq(_gm._enemies_container.get_child_count(), 1, "step 3 spawns full-speed scout at Hole A when intro was skipped early")
	var step3_scout := _gm._enemies_container.get_child(0) as MouseSoldierController
	t.assert_false(step3_scout.is_tutorial_mouse, "step 3 scout runs at normal speed (not slowed)")
	_gm.skip_tutorial()
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.WAVE_1, "skip_tutorial starts Wave 1")
	t.assert_true(is_instance_valid(step3_scout) and _gm.wave_manager.is_registered_wave_enemy(step3_scout), "living scout adopted into Wave 1 on tutorial skip")
	t.assert_eq(_gm.wave_manager.get_remaining_enemies(), 8, "Wave 1 total remains exact 8 with adopted scout")


func test_03_full_playthrough_wave1_to_boss_victory_and_accurate_stats(t: RefCounted) -> void:
	_gm.initialize_and_start(false)

	var signal_log: Array[String] = []
	_gm.wave_started.connect(func(n: int) -> void: signal_log.append("wave_started:%d" % n))
	_gm.wave_completed.connect(func(n: int) -> void: signal_log.append("wave_completed:%d" % n))
	_gm.preparation_started.connect(func(_d: float) -> void: signal_log.append("prep_started"))
	_gm.boss_intro_started.connect(func() -> void: signal_log.append("boss_intro"))
	_gm.boss_battle_started.connect(func() -> void: signal_log.append("boss_battle"))
	_gm.boss_defeated.connect(func() -> void: signal_log.append("boss_defeated"))
	_gm.game_won.connect(func() -> void: signal_log.append("game_won"))
	_gm.game_lost.connect(func() -> void: signal_log.append("game_lost"))

	# Skip tutorial -> Wave 1 begins
	_gm.skip_tutorial()
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.WAVE_1, "in WAVE_1")

	# Clear Wave 1 (8 Soldiers), verifying simultaneous cap <= 5 & timer alone never completes wave
	var w1_peak := _simulate_clear_current_wave(8, 5, t, 1)
	t.assert_true(w1_peak <= 5, "Wave 1 respected max_simultaneous <= 5 (peak=%d)" % w1_peak)
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.PREPARATION_1, "Wave 1 -> PREPARATION_1")
	t.assert_approx(_gm.preparation_time_remaining, 6.0, 0.05, "PREPARATION_1 starts at 6s")

	# During Preparation 1: damage castle & wall, verify they are NOT auto-restored and repair works!
	_gm.castle_health.take_damage(18.0)
	var south_wall := _gm.castle_walls.get_wall_by_name("CastleSnowWall_South")
	south_wall.take_damage(40.0)
	var sb := _gm.player.get_snowball_controller()
	sb.set_snowballs_for_test(3, 8.0)
	_gm.player.place_at(south_wall.global_position + Vector3(0.0, 0.0, 1.5), Vector3(0.0, 0.0, -1.0))
	var rep_res := _gm.castle_walls.try_repair_or_restore(south_wall, _gm.player)
	t.assert_true(bool(rep_res["ok"]), "wall repair works during preparation period")
	t.assert_approx(south_wall.current_health, 85.0, 0.01, "wall repaired from 60 -> 85 HP")

	# Step full 6s preparation countdown (globe continues ticking too!)
	var globe_t_before := _gm.snow_globe.time_remaining
	for _i in range(20):
		_gm.step_gameplay_progression(0.5)
		_gm.snow_globe.step_globe(0.5)
		if _gm.current_state == ParlorGameManagerScript.GameState.WAVE_2:
			break
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.WAVE_2, "PREPARATION_1 -> WAVE_2 after 6s")
	t.assert_approx(_gm.castle_health.current_hp, 82.0, 0.01, "castle HP persisted across preparation (not auto-healed)")
	t.assert_approx(south_wall.current_health, 85.0, 0.01, "wall HP persisted across preparation (not auto-restored)")
	t.assert_eq(sb.get_snowball_count(), 2, "snowball inventory persisted across preparation (not auto-refilled)")
	t.assert_true(_gm.snow_globe.time_remaining < globe_t_before or _gm.snow_globe.pulse_count > 0, "snow globe recharged during preparation")

	# Clear Wave 2 (8 Soldiers + 3 Archers = 11), verifying simultaneous cap <= 6
	var w2_peak := _simulate_clear_current_wave(11, 6, t, 2)
	t.assert_true(w2_peak <= 6, "Wave 2 respected max_simultaneous <= 6 (peak=%d)" % w2_peak)
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.PREPARATION_2, "Wave 2 -> PREPARATION_2")
	_gm.skip_preparation()
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.WAVE_3, "PREPARATION_2 early skip -> WAVE_3")

	# Clear Wave 3 (11 Soldiers + 4 Archers = 15), verifying simultaneous cap <= 8
	var w3_peak := _simulate_clear_current_wave(15, 8, t, 3)
	t.assert_true(w3_peak <= 8, "Wave 3 respected max_simultaneous <= 8 (peak=%d)" % w3_peak)
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.BOSS_PREPARATION, "Wave 3 -> BOSS_PREPARATION")
	t.assert_approx(_gm.preparation_time_remaining, 6.0, 0.05, "BOSS_PREPARATION starts at 6s")

	# Advance Boss Preparation -> BOSS_INTRO
	_gm.skip_preparation()
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.BOSS_INTRO, "BOSS_PREPARATION -> BOSS_INTRO")
	t.assert_not_null(_gm.active_boss, "Mouse King spawned for Boss Intro")
	var boss := _gm.active_boss
	t.assert_approx(boss.max_hp, 220.0, 0.01, "Mouse King starts with 220 HP")
	t.assert_eq(boss.remaining_crowns, 7, "Mouse King starts with 7 crowns")
	t.assert_eq(boss.get_phase(), 1, "Mouse King starts in Phase 1")

	# Verify NO damage can occur during Boss Intro
	t.assert_false(boss.apply_snowball_impact(20.0, Vector3.BACK, 5.0, 8.0, 8001), "Boss immune to damage during Boss Intro")
	t.assert_approx(boss.current_hp, 220.0, 0.01, "Boss HP unchanged during Boss Intro")

	# Complete 5s Boss Intro -> BOSS_BATTLE
	for _i in range(55):
		_gm.cinematics.step_cinematic(0.1)
		if _gm.current_state == ParlorGameManagerScript.GameState.BOSS_BATTLE:
			break
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.BOSS_BATTLE, "BOSS_INTRO -> BOSS_BATTLE")
	t.assert_true(_gm.hud._boss_panel.visible, "Boss HUD panel visible in BOSS_BATTLE")
	t.assert_eq(_gm.hud.get_active_crown_icon_count(), 7, "All 7 HUD crown icons active at full HP")

	# Track crown_lost single-fire events & phase transitions
	var lost_crowns: Array[int] = []
	var phases_seen: Array[int] = [1]
	boss.crown_lost.connect(func(rem: int) -> void: lost_crowns.append(rem))
	boss.phase_changed.connect(func(_p: int, np: int) -> void: phases_seen.append(np))

	# Verify Boss Royal Charge into wall enters CHARGE_RECOVERY window & anti-stunlock works
	var south_w := _gm.castle_walls.get_wall_by_name("CastleSnowWall_South")
	if south_w != null:
		boss.global_position = south_w.global_position + Vector3(0.0, 0.0, 1.3)
		boss._charge_dir = Vector3(0.0, 0.0, -1.0)
		boss._ram_distance_left = 5.0
		boss._enter_state(RatKingController.BossState.RAM_CHARGE, 0.0)
		boss.step_ai(0.1)
		t.assert_eq(boss.state, RatKingController.BossState.CHARGE_RECOVERY, "Boss Royal Charge into intact wall enters CHARGE_RECOVERY punish window")

	# Verify anti-stunlock protection (after stun expires, immediate hits cannot re-stun during immunity)
	boss._enter_state(RatKingController.BossState.STUNNED, 0.05)
	boss.step_ai(0.1)
	t.assert_true(boss._stun_immunity_timer > 3.0, "Boss gains stun immunity after stun recovers")
	var imm_id := 8050
	for _k in range(3):
		boss.apply_snowball_impact(5.0, Vector3.BACK, 4.0, 8.0, imm_id)
		imm_id += 1
	t.assert_ne(boss.state, RatKingController.BossState.STUNNED, "Anti-stunlock prevents immediate re-stun during immunity window")

	# Damage boss through Phase 1 -> Phase 2 (<= 70% = 154 HP)
	var proj_id := 8100
	while boss.current_hp > 152.0:
		boss.apply_snowball_impact(20.0, Vector3.BACK, 5.0, 8.0, proj_id)
		proj_id += 1
	t.assert_eq(boss.get_phase(), 2, "Boss enters Phase 2 (Royal Command) at <= 70% HP")

	# Verify Phase 2 Royal Command spawns reinforcements and enforces caps (<=3 alive, <=5 total)
	for _c in range(6):
		boss._royal_command_cooldown = 0.0
		boss._enter_state(RatKingController.BossState.APPROACH, 0.0)
		boss.step_ai(0.1)
		boss.step_ai(1.5)
	t.assert_true(_gm.get_living_boss_reinforcement_count() <= 3, "Boss living reinforcements capped at <= 3 (got %d)" % _gm.get_living_boss_reinforcement_count())
	t.assert_true(boss.total_reinforcements_summoned <= 5, "Boss total Phase 2 reinforcements capped at <= 5 (got %d)" % boss.total_reinforcements_summoned)
	t.assert_true(boss.total_reinforcements_summoned >= 2, "Boss actually summoned Phase 2 reinforcements")

	# Damage boss into Phase 3 (<= 35% = 77 HP)
	while boss.current_hp > 75.0:
		boss.apply_snowball_impact(20.0, Vector3.BACK, 5.0, 8.0, proj_id)
		proj_id += 1
	t.assert_eq(boss.get_phase(), 3, "Boss enters Phase 3 (The Last Crown) at <= 35% HP")
	t.assert_approx(boss.get_effective_walk_speed(), boss.walk_speed * 1.20, 0.01, "Phase 3 speed +20%")
	t.assert_approx(boss.get_effective_attack_interval(), boss.attack_interval * 0.80, 0.01, "Phase 3 attack cooldown -20%")
	var summoned_before_p3 := boss.total_reinforcements_summoned
	boss._royal_command_cooldown = 0.0
	boss._enter_state(RatKingController.BossState.APPROACH, 0.0)
	boss.step_ai(0.1)
	t.assert_eq(boss.total_reinforcements_summoned, summoned_before_p3, "Phase 3 stops summoning new reinforcements")

	# Place boss right in front of the South castle entrance before defeat to verify
	# the victory cinematic places the Nutcracker well clear of the fallen Rat King.
	boss.global_position = Vector3(0.0, 0.0, 3.2)

	# Defeat boss with snowballs -> VICTORY_CINEMATIC
	while boss.state != RatKingController.BossState.DEFEATED:
		boss.apply_snowball_impact(20.0, Vector3.BACK, 5.0, 8.0, proj_id)
		proj_id += 1

	t.assert_eq(boss.remaining_crowns, 0, "0 crowns remain at 0 HP")
	t.assert_eq(lost_crowns.size(), 7, "Exactly 7 single-fire crown_lost events emitted (got %d)" % lost_crowns.size())
	t.assert_eq(phases_seen, [1, 2, 3], "Boss progressed cleanly through Phases 1 -> 2 -> 3")
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.VICTORY_CINEMATIC, "Boss defeat -> VICTORY_CINEMATIC")
	var celeb_dist := Vector2(_gm.player.global_position.x - boss.global_position.x, _gm.player.global_position.z - boss.global_position.z).length()
	t.assert_true(celeb_dist >= 2.8, "Nutcracker victory celebration spot is well clear of fallen Rat King (dist=%.2f)" % celeb_dist)

	# Complete 12s Victory Cinematic -> VICTORY screen with accurate stats
	for _i in range(130):
		_gm.cinematics.step_cinematic(0.1)
		if _gm.current_state == ParlorGameManagerScript.GameState.VICTORY:
			break
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.VICTORY, "VICTORY_CINEMATIC -> VICTORY")
	t.assert_true(_gm.hud._victory_overlay.visible, "Victory results screen visible")

	var stats := _gm.get_runtime_statistics()
	t.assert_eq(int(stats["waves_completed"]), 3, "Stats: 3/3 waves completed")
	t.assert_eq(int(stats["soldiers_defeated"]), 27, "Stats: 27 regular wave soldiers defeated (8+8+11)")
	t.assert_eq(int(stats["archers_defeated"]), 7, "Stats: 7 regular wave archers defeated (0+3+4)")
	t.assert_true(bool(stats["boss_defeated"]), "Stats: Mouse King defeated")
	t.assert_eq(int(stats["walls_repaired"]), 1, "Stats: 1 wall repair recorded")
	t.assert_approx(float(stats["castle_hp"]), 82.0, 0.01, "Stats: remaining castle HP accurate")
	t.assert_true(float(stats["time_seconds"]) > 4.0, "Stats: real gameplay time recorded")

	# Verify exact music/progression signal order (and zero game_lost)
	t.assert_eq(
		signal_log,
		[
			"wave_started:1", "wave_completed:1", "prep_started",
			"wave_started:2", "wave_completed:2", "prep_started",
			"wave_started:3", "wave_completed:3", "prep_started",
			"boss_intro", "boss_battle", "boss_defeated", "game_won",
		],
		"All progression & future music integration signals emitted in exact canonical order"
	)


func test_04_safe_entrance_spawning_blocking_deferral_warnings_and_stuck_recovery(t: RefCounted) -> void:
	_gm.initialize_and_start(false)
	_gm.skip_tutorial()
	var wm := _gm.wave_manager

	# Place player directly on top of Mouse_Spawn_A so initial candidate is blocked
	var ent_a := wm.get_entrance_world_position("A")
	_gm.player.place_at(ent_a, Vector3.FORWARD)
	t.assert_false(wm.is_spawn_position_safe(ent_a), "Cannot spawn directly on top of player")

	# Step Wave 1 forward: warning triggers, safe offset or deferral spawns without losing any planned enemy!
	wm.step_wave(0.1)
	t.assert_true(wm.is_entrance_warning_active("A"), "Entrance A warning lights up for Group 1")
	_gm.player.place_at(Vector3(0.0, 0.0, 3.2), Vector3.FORWARD)
	for _i in range(60):
		wm.step_wave(0.2)
	t.assert_eq(wm.total_spawned_enemies + wm.remaining_to_spawn, 8, "Zero planned enemies lost after blocked entrance deferral")

	# Stuck recovery test: place a soldier jammed against SofaCollision with zero movement
	var soldier := _gm.spawn_mouse_soldier("RouteA", false, Vector3(-9.2, 0.0, -11.3))
	soldier._stuck_anchor_pos = soldier.global_position
	soldier._stuck_check_timer = 0.70
	soldier._stuck_strikes = 2
	var wp_before := soldier._waypoint_index
	soldier.step_ai(0.1)
	t.assert_true(soldier._detour_timer > 0.0 or soldier._waypoint_index > wp_before, "Stuck soldier triggers detour / route recovery")


func test_05_separate_defeat_test_and_terminal_priority_rule(t: RefCounted) -> void:
	_gm.initialize_and_start(false)
	_gm.skip_tutorial()
	var events := {"won": 0, "lost": 0}
	_gm.game_won.connect(func() -> void: events["won"] += 1)
	_gm.game_lost.connect(func() -> void: events["lost"] += 1)

	# Destroy castle -> immediate DEFEAT
	_gm.castle_health.take_damage(100.0)
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.DEFEAT, "Castle at 0 HP triggers DEFEAT")
	t.assert_true(_gm.hud._defeat_overlay.visible, "Defeat screen displayed")
	t.assert_false(_gm.wave_manager.is_wave_active, "WaveManager stops spawning on DEFEAT")
	t.assert_eq(int(events["lost"]), 1, "game_lost emitted exactly once")

	# Attempting to defeat boss after castle destruction MUST NOT trigger victory
	var boss := _gm.spawn_rat_king("RouteC", false)
	if boss != null:
		boss.apply_snowball_impact(500.0, Vector3.BACK, 5.0, 20.0, 9999)
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.DEFEAT, "DEFEAT persists; victory never overrides defeat")
	t.assert_false(_gm.hud._victory_overlay.visible, "Victory overlay never shown alongside defeat")
	t.assert_eq(int(events["won"]), 0, "game_won never emitted after defeat")


func test_06_pause_resume_and_clean_restarts_from_every_stage(t: RefCounted) -> void:
	_gm.initialize_and_start(false)
	_gm.skip_tutorial()
	_gm.wave_manager.step_wave(1.0)
	_gm.step_gameplay_progression(1.0)

	var wave_before_pause := _gm.current_wave
	var elapsed_before_pause := _gm.gameplay_elapsed_seconds
	var globe_before_pause := _gm.snow_globe.time_remaining

	# Pause mid-Wave 1 -> everything suspended
	_gm.set_paused(true)
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.PAUSED, "Entered PAUSED from WAVE_1")
	t.assert_true(_tree.paused, "SceneTree paused")
	_gm.step_gameplay_progression(5.0)
	_gm.wave_manager.step_wave(5.0)
	_gm.snow_globe.step_globe(5.0)
	t.assert_approx(_gm.gameplay_elapsed_seconds, elapsed_before_pause, 0.001, "Stats timer suspended during pause")
	t.assert_approx(_gm.snow_globe.time_remaining, globe_before_pause, 0.001, "Snow globe suspended during pause")

	# Resume -> exact previous WAVE_1 state restored
	_gm.set_paused(false)
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.WAVE_1, "Resumed exact WAVE_1 state")
	t.assert_eq(_gm.current_wave, wave_before_pause, "Wave number preserved on resume")
	t.assert_false(_tree.paused, "SceneTree unpaused")

	# Restart from active Wave 1
	_gm.castle_health.take_damage(35.0)
	_gm.restart_game(false)
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.TUTORIAL, "Restart from Wave resets cleanly to TUTORIAL")
	t.assert_approx(_gm.castle_health.current_hp, 100.0, 0.001, "Castle HP reset to 100")
	t.assert_eq(_gm.total_defeated_enemies, 0, "Stats reset to 0")
	t.assert_eq(_gm._enemies_container.get_child_count(), 0, "Enemies cleared on restart")

	# Restart during Boss Battle
	_gm.skip_tutorial()
	_gm.start_boss_intro()
	_gm.cinematics.finish_boss_intro()
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.BOSS_BATTLE, "In BOSS_BATTLE")
	_gm.restart_game(false)
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.TUTORIAL, "Restart during Boss Battle resets cleanly")
	t.assert_eq(_gm.active_boss, null, "Active boss cleared on restart")
	t.assert_false(_gm._boss_has_spawned, "Boss spawn flag cleared on restart")

	# Restart after Victory
	_gm.skip_tutorial()
	_gm.start_boss_intro()
	_gm.cinematics.finish_boss_intro()
	_gm.active_boss.apply_snowball_impact(500.0, Vector3.BACK, 6.0, 20.0, 9555)
	_gm.cinematics.finish_victory_cinematic()
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.VICTORY, "Reached VICTORY before restart")
	_gm.restart_game(false)
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.TUTORIAL, "Restart after Victory resets cleanly")
	t.assert_false(_gm._terminal_resolved, "Terminal flag cleared after Victory restart")
	t.assert_false(_gm.hud._victory_overlay.visible, "Victory overlay hidden after restart")

	# Restart after Defeat
	_gm.castle_health.take_damage(100.0)
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.DEFEAT, "In DEFEAT")
	_gm.restart_game(false)
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.TUTORIAL, "Restart after Defeat works cleanly")
	t.assert_false(_gm._terminal_resolved, "Terminal flag cleared on restart")
	t.assert_false(_gm.hud._defeat_overlay.visible, "Defeat overlay hidden after restart")


func test_07_snow_economy_balance_and_wave3_boss_performance_benchmark(t: RefCounted) -> void:
	_gm.initialize_and_start(false)

	# 1. Verify snow economy math for the complete campaign
	var initial_snow := _gm.snow_grid.get_total_snow()
	var globe_15_pulses := _gm.snow_globe.pulse_snow_amount * 15.0 # 15 pulses over 7.5 min
	var window_15_gusts := _gm.window_snow.gust_snow_amount * 15.0 # conservative partial collection
	var total_available_snow := initial_snow + globe_15_pulses + window_15_gusts

	# 64 soldiers x 2 + 21 archers x 1 + 15 boss hits + 45 misses = 209 throws x 4 net snow + 25 repairs x 8 snow
	var estimated_demand := 209.0 * 4.0 + 25.0 * 8.0
	print("[BALANCE] initial_snow=%.1f | renewable_est=%.1f | total_avail=%.1f | full_campaign_demand=%.1f" % [
		initial_snow, globe_15_pulses + window_15_gusts, total_available_snow, estimated_demand
	])
	t.assert_true(total_available_snow > estimated_demand * 1.25, "Snow economy has >25% safety margin for full campaign")

	# 2. Performance benchmark: 14 simultaneous Wave 3 enemies (10 Soldiers + 4 Archers) stepped for 60 frames
	_gm.skip_tutorial()
	_gm.start_wave(3)
	var active_units: Array[Node3D] = []
	var routes := ["RouteA", "RouteB", "RouteC"]
	for i in range(10):
		var m := _gm.spawn_mouse_soldier(routes[i % 3], false, Vector3(-6.0 + float(i) * 1.3, 0.0, -7.0))
		active_units.append(m)
	for i in range(4):
		var a := _gm.spawn_mouse_archer(routes[i % 3], false, Vector3(-4.0 + float(i) * 2.5, 0.0, 8.2))
		active_units.append(a)

	var t0 := Time.get_ticks_usec()
	for _frame in range(60):
		for u in active_units:
			if is_instance_valid(u):
				u.call("step_ai", 0.0167)
		_gm.step_gameplay_progression(0.0167)
	var wave3_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	var wave3_per_frame := wave3_ms / 60.0

	# 3. Boss + 4 reinforcements benchmark (60 frames)
	_gm._clear_runtime_entities()
	_gm.start_boss_intro()
	_gm.cinematics.finish_boss_intro()
	var boss := _gm.active_boss
	var reinf: Array[Node3D] = []
	for i in range(4):
		reinf.append(_gm.spawn_mouse_soldier(routes[i % 3], false, Vector3(-5.0 + float(i) * 3.0, 0.0, -6.5), true))

	var t1 := Time.get_ticks_usec()
	for _frame in range(60):
		if is_instance_valid(boss):
			boss.step_ai(0.0167)
		for r in reinf:
			if is_instance_valid(r):
				r.call("step_ai", 0.0167)
		_gm.step_gameplay_progression(0.0167)
	var boss_ms := float(Time.get_ticks_usec() - t1) / 1000.0
	var boss_per_frame := boss_ms / 60.0

	print("[PERF] Wave3(14 enemies) 60 frames=%.2f ms (%.3f ms/frame) | Boss+4reinf 60 frames=%.2f ms (%.3f ms/frame)" % [
		wave3_ms, wave3_per_frame, boss_ms, boss_per_frame
	])
	t.assert_true(wave3_per_frame < 6.0, "Wave 3 (14 enemies) frame simulation well under 6ms/frame (got %.3f ms)" % wave3_per_frame)
	t.assert_true(boss_per_frame < 6.0, "Boss + 4 reinforcements frame simulation well under 6ms/frame (got %.3f ms)" % boss_per_frame)


func test_08_per_wave_music_tracks_transitions_pause_defeat_and_restart(t: RefCounted) -> void:
	_gm.initialize_and_start(false)
	var audio := _gm.audio
	t.assert_not_null(audio, "ParlorAudioController initialized")
	var player := audio.get_music_player()
	t.assert_not_null(player, "MusicPlayer initialized")
	t.assert_eq(player.bus, &"Music", "Wave music routes through Music bus")

	# Verify all 3 wave MP3 tracks are loaded and configured to loop
	var expected_paths := {
		1: "res://assets/audio/wave_1_music.mp3",
		2: "res://assets/audio/wave_2_music.mp3",
		3: "res://assets/audio/wave_3_music.mp3",
	}
	for wnum in [1, 2, 3]:
		var stream := audio.get_wave_music_stream(wnum)
		t.assert_not_null(stream, "Wave %d music stream preloaded" % wnum)
		if stream != null:
			t.assert_eq(stream.resource_path, expected_paths[wnum], "Wave %d maps to %s" % [wnum, expected_paths[wnum]])
			if stream is AudioStreamMP3:
				t.assert_true((stream as AudioStreamMP3).loop, "Wave %d MP3 has loop enabled" % wnum)

	# Tutorial plays ambient celesta (wave music inactive)
	t.assert_eq(audio.get_active_wave_music(), 0, "Tutorial does not play wave combat music")
	t.assert_true(player.playing, "Tutorial plays ambient music")

	# Wave 1 -> wave_1_music.mp3
	_gm.skip_tutorial()
	t.assert_eq(audio.get_active_wave_music(), 1, "Wave 1 activates wave 1 music")
	t.assert_true(player.playing, "Wave 1 music playing")
	t.assert_eq(player.stream.resource_path, expected_paths[1], "Wave 1 plays wave_1_music.mp3")

	# Pause ducks volume and resume restores it without stopping track
	audio._process(1.0) # finish initial fade-in
	var vol_playing := player.volume_db
	_gm.set_paused(true)
	t.assert_true(player.volume_db < vol_playing - 1.0, "Pause ducks wave music volume")
	_gm.set_paused(false)
	t.assert_approx(player.volume_db, vol_playing, 0.05, "Resume restores wave music volume")

	# Complete Wave 1 -> Preparation 1 plays preparation_music.mp3
	var prep_stream := audio.get_preparation_music_stream()
	t.assert_not_null(prep_stream, "Preparation music stream preloaded")
	if prep_stream != null:
		t.assert_eq(prep_stream.resource_path, "res://assets/audio/preparation_music.mp3", "Preparation music maps to preparation_music.mp3")
	_simulate_clear_current_wave(8, 5, t, 1)
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.PREPARATION_1, "Entered PREPARATION_1")
	t.assert_eq(audio.get_active_wave_music(), 0, "Preparation 1 clears wave combat music")
	t.assert_true(audio.is_preparation_music_active(), "Preparation 1 activates preparation music")
	t.assert_true(player.playing, "Preparation music playing during Preparation 1")
	t.assert_eq(player.stream.resource_path, "res://assets/audio/preparation_music.mp3", "Preparation 1 plays preparation_music.mp3")
	if prep_stream is AudioStreamMP3:
		t.assert_true((prep_stream as AudioStreamMP3).loop, "Preparation MP3 has loop enabled")

	# Wave 2 -> wave_2_music.mp3
	_gm.skip_preparation()
	t.assert_false(audio.is_preparation_music_active(), "Wave 2 clears preparation music flag")
	t.assert_eq(audio.get_active_wave_music(), 2, "Wave 2 activates wave 2 music")
	t.assert_true(player.playing, "Wave 2 music playing")
	t.assert_eq(player.stream.resource_path, expected_paths[2], "Wave 2 plays wave_2_music.mp3")

	# Complete Wave 2 -> Preparation 2 plays preparation_music.mp3
	_simulate_clear_current_wave(11, 6, t, 2)
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.PREPARATION_2, "Entered PREPARATION_2")
	t.assert_eq(audio.get_active_wave_music(), 0, "Preparation 2 clears wave combat music")
	t.assert_true(audio.is_preparation_music_active(), "Preparation 2 activates preparation music")
	t.assert_eq(player.stream.resource_path, "res://assets/audio/preparation_music.mp3", "Preparation 2 plays preparation_music.mp3")

	# Wave 3 -> wave_3_music.mp3
	_gm.skip_preparation()
	t.assert_false(audio.is_preparation_music_active(), "Wave 3 clears preparation music flag")
	t.assert_eq(audio.get_active_wave_music(), 3, "Wave 3 activates wave 3 music")
	t.assert_true(player.playing, "Wave 3 music playing")
	t.assert_eq(player.stream.resource_path, expected_paths[3], "Wave 3 plays wave_3_music.mp3")

	# Complete Wave 3 -> Boss Preparation plays preparation_music.mp3
	_simulate_clear_current_wave(15, 8, t, 3)
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.BOSS_PREPARATION, "Entered BOSS_PREPARATION")
	t.assert_eq(audio.get_active_wave_music(), 0, "Boss Preparation clears wave combat music")
	t.assert_true(audio.is_preparation_music_active(), "Boss Preparation activates preparation music")
	t.assert_eq(player.stream.resource_path, "res://assets/audio/preparation_music.mp3", "Boss Preparation plays preparation_music.mp3")
	t.assert_false(audio.is_boss_music_active(), "Boss music not active during Boss Preparation")

	# Boss Intro & Boss Battle -> boss_music.mp3 (looping, ducks on pause, stops on victory/defeat/restart)
	var boss_stream := audio.get_boss_music_stream()
	t.assert_not_null(boss_stream, "Boss music stream preloaded")
	if boss_stream != null:
		t.assert_eq(boss_stream.resource_path, "res://assets/audio/boss_music.mp3", "Boss music maps to boss_music.mp3")
	_gm.skip_preparation()
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.BOSS_INTRO, "Entered BOSS_INTRO")
	t.assert_false(audio.is_preparation_music_active(), "Boss Intro clears preparation music flag")
	t.assert_true(audio.is_boss_music_active(), "Boss Intro starts Rat King boss music")
	t.assert_true(player.playing, "Boss music playing during Boss Intro")
	t.assert_eq(player.stream.resource_path, "res://assets/audio/boss_music.mp3", "Boss Intro plays boss_music.mp3")
	if boss_stream is AudioStreamMP3:
		t.assert_true((boss_stream as AudioStreamMP3).loop, "Boss MP3 has loop enabled")

	_gm.cinematics.finish_boss_intro()
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.BOSS_BATTLE, "Entered BOSS_BATTLE")
	t.assert_true(audio.is_boss_music_active(), "Boss music stays active in BOSS_BATTLE")
	t.assert_true(player.playing, "Boss music playing in BOSS_BATTLE")
	t.assert_eq(player.stream.resource_path, "res://assets/audio/boss_music.mp3", "BOSS_BATTLE plays boss_music.mp3")

	audio._process(1.0)
	var boss_vol := player.volume_db
	_gm.set_paused(true)
	t.assert_true(player.volume_db < boss_vol - 1.0, "Pause ducks boss music volume")
	_gm.set_paused(false)
	t.assert_approx(player.volume_db, boss_vol, 0.05, "Resume restores boss music volume")

	# Defeating Rat King transitions boss music out to victory ambient
	_gm.active_boss.apply_snowball_impact(350.0, Vector3.BACK, 10.0, 30.0, 99801)
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.VICTORY_CINEMATIC, "Boss defeat enters VICTORY_CINEMATIC")
	t.assert_false(audio.is_boss_music_active(), "Boss defeat clears boss music active flag")

	# Defeat mid-boss stops boss music cleanly
	_gm.restart_game(false)
	_gm.skip_tutorial()
	_gm.start_boss_intro()
	_gm.cinematics.finish_boss_intro()
	t.assert_true(audio.is_boss_music_active(), "Boss music active before defeat check")
	_gm.castle_health.take_damage(100.0)
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.DEFEAT, "Entered DEFEAT during boss")
	t.assert_false(player.playing, "Defeat stops boss battle music")
	t.assert_false(audio.is_boss_music_active(), "Defeat clears boss music active flag")

	# Defeat mid-wave stops battle music cleanly
	_gm.restart_game(false)
	_gm.skip_tutorial()
	t.assert_eq(audio.get_active_wave_music(), 1, "Wave 1 music active before defeat check")
	_gm.castle_health.take_damage(100.0)
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.DEFEAT, "Entered DEFEAT")
	t.assert_false(player.playing, "Defeat stops wave battle music")
	t.assert_eq(audio.get_active_wave_music(), 0, "Defeat clears active wave music state")

	# Restart mid-wave without intro returns cleanly to ambient tutorial music
	_gm.restart_game(false)
	_gm.skip_tutorial()
	_gm.start_wave(2)
	t.assert_eq(audio.get_active_wave_music(), 2, "Wave 2 music active before restart")
	_gm.restart_game(false)
	t.assert_eq(audio.get_active_wave_music(), 0, "Restart without intro resets wave music back to ambient")
	t.assert_true(player.playing, "Ambient music resumes after skip-intro restart")

	# Restart mid-wave WITH intro stops wave music and plays cutscene music
	_gm.skip_tutorial()
	_gm.start_wave(3)
	t.assert_eq(audio.get_active_wave_music(), 3, "Wave 3 music active before intro restart")
	_gm.restart_game(true)
	t.assert_eq(audio.get_active_wave_music(), 0, "Restart with intro clears wave music")
	t.assert_false(player.playing, "Gameplay music stopped during intro replay")
	t.assert_true(audio.get_cutscene_music_player().playing, "Cutscene music plays on intro replay")


# Helper: simulates spawning & defeating every enemy in the current wave while verifying caps
func _simulate_clear_current_wave(expected_total: int, max_cap: int, t: RefCounted, wave_num: int) -> int:
	var wm := _gm.wave_manager
	var peak_alive := 0
	var proj_id := wave_num * 10000
	var guard := 0

	# Advance past wave time while holding 1 alive enemy -> verify timer alone NEVER completes wave!
	while wm.is_wave_active and guard < 600:
		guard += 1
		wm.step_wave(0.5)
		peak_alive = maxi(peak_alive, wm.currently_alive_enemies)
		t.assert_true(wm.currently_alive_enemies <= max_cap, "Wave %d never exceeds simultaneous cap %d" % [wave_num, max_cap])

		# Once at cap or wave_elapsed > 15s, defeat living wave enemies cleanly
		if wm.currently_alive_enemies >= max_cap or wm.remaining_to_spawn == 0 or (guard % 4 == 0):
			for child in _gm._enemies_container.get_children():
				if not is_instance_valid(child) or not child.is_in_group(&"mouse_enemies"):
					continue
				if wm.is_registered_wave_enemy(child):
					proj_id += 1
					child.call("apply_snowball_impact", 60.0, Vector3.BACK, 5.0, 8.0, proj_id)
					break

	t.assert_false(wm.is_wave_active, "Wave %d completed cleanly" % wave_num)
	t.assert_eq(wm.total_spawned_enemies, expected_total, "Wave %d spawned exact %d enemies" % [wave_num, expected_total])
	t.assert_eq(wm.defeated_enemies, expected_total, "Wave %d defeated exact %d enemies" % [wave_num, expected_total])
	t.assert_eq(wm.get_remaining_enemies(), 0, "Wave %d remaining enemies = 0 on completion" % wave_num)
	return peak_alive
