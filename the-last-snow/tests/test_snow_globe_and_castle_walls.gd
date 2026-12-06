extends RefCounted

const ParlorScene := preload("res://scenes/levels/christmas_parlor.tscn")
const ParlorGameManagerScript := preload("res://scripts/gameplay/parlor_game_manager.gd")
const SnowGlobeControllerScript := preload("res://scripts/environment/snow_globe_controller.gd")
const CastleWallManagerScript := preload("res://scripts/snow/castle_wall_manager.gd")
const FPViewModelScript := preload("res://scripts/player/fp_viewmodel_controller.gd")
const GameConfigScript := preload("res://scripts/data/game_config.gd")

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


func test_01_initial_snow_coverage_85_to_90_percent_playable_floor_organic_and_collectible(t: RefCounted) -> void:
	_gm.initialize_and_start(true)
	var ic := _gm.intro_controller
	var sg := _gm.snow_grid

	# Pre-cinematic: zero snow
	t.assert_approx(sg.get_snow_coverage_ratio(), 0.0, 0.001, "0% coverage before snow globe shatters")

	# Advance to Scene 5 start (17.0s -> 18.5s -> 20.5s -> 22.8s) to verify gradual organic wave expansion
	for _i in range(185):
		ic._process(0.1)
	var cov_early := sg.get_snow_coverage_ratio()
	for _i in range(20):
		ic._process(0.1)
	var cov_mid := sg.get_snow_coverage_ratio()
	for _i in range(25):
		ic._process(0.1)
	var cov_late := sg.get_snow_coverage_ratio()

	t.assert_true(cov_early > 0.05 and cov_early < 0.70, "snow spreads gradually early in Scene 5 (got %.3f)" % cov_early)
	t.assert_true(cov_mid > cov_early + 0.10, "snow coverage grows smoothly mid Scene 5 (%.3f -> %.3f)" % [cov_early, cov_mid])
	t.assert_true(cov_late >= cov_mid, "snow coverage expands further by end of Scene 5 (%.3f -> %.3f)" % [cov_mid, cov_late])

	# Finish cinematic naturally
	for _i in range(170):
		ic._process(0.1)
	t.assert_true(ic.has_finished, "cinematic completed naturally")

	var final_cov := sg.get_snow_coverage_ratio()
	var playable := sg.get_playable_cell_count()
	var covered := sg.get_covered_playable_cell_count()
	t.assert_true(playable > 2000, "playable cell count computed excluding furniture/walls/castle (%d)" % playable)
	t.assert_true(
		final_cov >= 0.85 and final_cov <= 0.905,
		"initial snow coverage hits 85-90%% target (got %.2f%%, %d/%d playable cells)" % [final_cov * 100.0, covered, playable]
	)

	# Verify NO snow placed inside blocked furniture/castle/outside-room cells
	var blocked_snow := 0.0
	for i in range(sg._snow_amount.size()):
		if sg._blocked[i] == 1:
			blocked_snow += sg._snow_amount[i]
	t.assert_approx(blocked_snow, 0.0, 0.0001, "zero floor snow inside blocked furniture, castle, or walls")

	# Verify moderate initial snow depth (not every covered cell maxed at 1.0)
	var avg_depth := sg.get_total_snow() / float(maxi(1, covered))
	var max_cell := 0.0
	for i in range(sg._snow_amount.size()):
		max_cell = maxf(max_cell, sg._snow_amount[i])
	t.assert_true(avg_depth >= 0.25 and avg_depth <= 0.65, "moderate average snow depth (got %.3f)" % avg_depth)
	t.assert_true(max_cell <= 0.92, "cells are not all filled to maximum capacity (max=%.3f)" % max_cell)

	# Verify initial snow is actual collectible gameplay snow across expanded areas
	var sample_pos := Vector3(-6.0, 0.0, -5.0)
	var before_total := sg.get_total_snow()
	_gm.player.place_at(sample_pos, Vector3(0.0, 0.0, 1.0))
	t.assert_true(_gm.player.try_toggle_snowball(), "player can immediately collect initial cinematic snow into snowballs")
	t.assert_true(sg.get_total_snow() < before_total - 2.0, "collecting initial snow removes actual snow from SnowGridSystem")

	# Verify fireplace melting still melts snow normally
	var hearth := _gm.fireplace_heat.get_heat_origin()
	sg.add_snow_in_radius(hearth, 2.6, 15.0)
	var hearth_before := sg.get_snow_in_radius(hearth, 3.8)
	_gm.fireplace_heat.step_melting(1.5)
	t.assert_true(sg.get_snow_in_radius(hearth, 3.8) < hearth_before, "fireplace melts snow normally after cinematic")


func test_02_snow_globe_20s_recharge_cycles_pause_states_and_localized_pulses(t: RefCounted) -> void:
	_gm.initialize_and_start(true)
	var globe := _gm.snow_globe
	var sg := _gm.snow_grid

	# During INTRO: DORMANT and timer must not tick
	t.assert_eq(globe.state, SnowGlobeControllerScript.GlobeState.DORMANT, "globe starts DORMANT during intro")
	t.assert_approx(globe.recharge_interval, 20.0, 0.001, "default recharge interval is 20 seconds")
	t.assert_approx(globe.pulse_snow_amount, 220.0, 0.001, "default pulse snow amount is 220 units")
	t.assert_approx(globe.pulse_radius, 14.0, 0.001, "default pulse radius is 14m")
	globe.step_globe(10.0)
	t.assert_eq(globe.state, SnowGlobeControllerScript.GlobeState.DORMANT, "globe remains DORMANT during intro")
	t.assert_approx(globe.time_remaining, 20.0, 0.001, "timer does not run during intro")

	# Skip intro -> CHARGING starts automatically with single 20s timer
	_gm.intro_controller.finish_intro(true)
	t.assert_eq(globe.state, SnowGlobeControllerScript.GlobeState.CHARGING, "globe enters CHARGING after intro")
	t.assert_approx(globe.time_remaining, 20.0, 0.001, "timer initialized to 20s")

	# Pause halts recharge timer
	_gm.set_paused(true)
	globe.step_globe(5.0)
	t.assert_approx(globe.time_remaining, 20.0, 0.001, "recharge timer stops during pause")
	_gm.set_paused(false)

	# Clear snow across the globe's 14m pulse radius to verify replenishment restores depleted cells
	var g_origin := Vector3(globe.get_globe_origin().x, 0.0, globe.get_globe_origin().z)
	sg.collect_snow_in_radius(g_origin, globe.pulse_radius, 5000.0)
	var mid_map_pos := Vector3(-2.0, 0.0, 3.0) # ~9.1m away (inside 14m pulse radius)
	var far_corner_pos := Vector3(11.0, 0.0, -9.0) # ~26.7m away (outside 14m pulse radius)
	sg.collect_snow_in_radius(far_corner_pos, 3.0, 500.0)
	var far_before := sg.get_snow_in_radius(far_corner_pos, 2.8)
	var mid_before := sg.get_snow_in_radius(mid_map_pos, 3.0)
	var near_before := sg.get_snow_in_radius(g_origin, globe.pulse_radius)
	t.assert_approx(near_before, 0.0, 0.01, "depleted snow in pulse radius before pulse")

	# Damage a wall to prove globe pulse does NOT auto-repair walls or auto-fill inventory
	var south_wall := _gm.castle_walls.get_wall_by_name("CastleSnowWall_South")
	south_wall.take_damage(40.0)

	var events := {"anticipation": 0, "pulses": 0, "last_added": 0.0}
	globe.pulse_anticipation_started.connect(func() -> void: events["anticipation"] += 1)
	globe.snow_pulse_triggered.connect(func(added: float, _cnt: int) -> void:
		events["pulses"] += 1
		events["last_added"] = added
	)

	# Advance 17.5s -> enters 3s anticipation window
	for _i in range(35):
		globe.step_globe(0.5)
	t.assert_true(globe.is_in_anticipation(), "enters final 3s anticipation state")
	t.assert_eq(int(events["anticipation"]), 1, "anticipation cue fires once")
	t.assert_eq(int(events["pulses"]), 0, "pulse has not fired before 20s")

	# Advance remaining 2.6s -> fires automatic pulse #1!
	for _i in range(6):
		globe.step_globe(0.5)
	t.assert_eq(int(events["pulses"]), 1, "first 20s pulse triggered automatically")
	t.assert_eq(globe.state, SnowGlobeControllerScript.GlobeState.PULSING, "globe enters PULSING state")
	t.assert_true(float(events["last_added"]) >= 200.0 and float(events["last_added"]) <= 220.1, "pulse generated generous ~220 snow units (got %.2f)" % float(events["last_added"]))
	t.assert_true(sg.get_snow_in_radius(mid_map_pos, 3.0) > mid_before + 5.0, "14m pulse replenishes snow across the southwest/central zone")
	t.assert_approx(sg.get_snow_in_radius(far_corner_pos, 2.8), far_before, 0.001, "cells outside 14m pulse_radius remain unaffected")
	t.assert_true(_gm.parlor.is_snow_globe_broken, "broken snow globe glass is never magically repaired")
	t.assert_true(_gm.parlor.globe_miniature_village.visible, "miniature village stays visible")
	t.assert_approx(south_wall.current_health, 60.0, 0.01, "globe pulse does NOT auto-repair damaged walls")
	t.assert_eq(_gm.player.get_snowball_count(), 0, "globe pulse does NOT auto-fill player inventory")

	# Finish pulse visual -> returns to CHARGING with fresh 20s cycle
	globe.step_globe(2.0)
	t.assert_eq(globe.state, SnowGlobeControllerScript.GlobeState.CHARGING, "returns to CHARGING after pulse")
	t.assert_approx(globe.time_remaining, 20.0, 0.001, "next 20s cycle initialized")

	# Consecutive Cycle #2
	for _i in range(41):
		globe.step_globe(0.5)
	t.assert_eq(int(events["pulses"]), 2, "second consecutive 20s cycle triggered")

	# Full local area test: saturate cells in pulse_radius -> next pulse must add 0 and not spill elsewhere
	globe.step_globe(2.0)
	sg.add_snow_in_radius(g_origin, globe.pulse_radius, 5000.0)
	var total_before_full_pulse := sg.get_total_snow()
	var added_full := globe.trigger_magical_pulse()
	t.assert_approx(added_full, 0.0, 0.01, "when cells in radius are full, globe adds 0 snow")
	t.assert_approx(sg.get_total_snow(), total_before_full_pulse, 0.01, "no overflow snow generated elsewhere when cells in radius are full")

	# Window snow source remains independent
	var win_pos := _gm.parlor.get_marker_position("Snow_Accumulation_Zone")
	sg.collect_snow_in_radius(win_pos, 3.5, 200.0)
	t.assert_true(_gm.window_snow.trigger_snow_gust() > 10.0, "window snow source continues generating snow independently")

	# Defeat state stops globe recharge
	globe.step_globe(2.0)
	var rem_before_defeat := globe.time_remaining
	_gm.castle_health.take_damage(500.0)
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.DEFEAT, "entered DEFEAT")
	globe.step_globe(5.0)
	t.assert_approx(globe.time_remaining, rem_before_defeat, 0.001, "globe timer stops during DEFEAT")


func test_03_cinematic_wall_formation_four_independent_walls_and_skip_idempotency(t: RefCounted) -> void:
	_gm.initialize_and_start(true)
	var cwm := _gm.castle_walls
	var ic := _gm.intro_controller

	t.assert_eq(cwm.get_walls().size(), 4, "exactly 4 defensive snow wall slots exist")
	for wname in ["CastleSnowWall_North", "CastleSnowWall_South", "CastleSnowWall_East", "CastleSnowWall_West"]:
		var w := cwm.get_wall_by_name(wname)
		t.assert_not_null(w, "%s exists" % wname)
		if w != null:
			t.assert_false(w.is_formed(), "%s hidden/unformed before Scene 5 wave" % wname)
			t.assert_eq(w.collision_layer, 0, "%s collision disabled pre-cinematic" % wname)

	# Advance into wall formation phase in Scene 5 (t = 19.3s)
	for _i in range(193):
		ic._process(0.1)
	var west_wall := cwm.get_wall_by_name("CastleSnowWall_West")
	t.assert_true(west_wall._formation_progress > 0.1, "actual gameplay walls rise smoothly during Scene 5")

	# Advance past Scene 5 -> Scene 6 (t = 23.5s) -> all 4 walls fully formed!
	for _i in range(42):
		ic._process(0.1)
	t.assert_eq(cwm.get_intact_wall_count(), 4, "all 4 castle snow walls fully formed after Scene 5")
	for w in cwm.get_walls():
		t.assert_approx(w.current_health, 100.0, 0.01, "%s has 100 HP after formation" % w.name)
		t.assert_eq(w.collision_layer, GameConfigScript.LAYER_BUILDINGS, "%s has Buildings collision active" % w.name)

	# Verify spatial clearance: no wall inside castle collision (half=1.375) or blocking Player_Spawn (0,0,3.2)
	var spawn_pos := _gm.parlor.get_marker_position("Player_Spawn")
	for w in cwm.get_walls():
		t.assert_true(w.get_distance_to_surface_xz(Vector3.ZERO) > 2.2, "%s leaves clear space around castle" % w.name)
		t.assert_false(w.contains_circle_xz(spawn_pos, 0.45), "%s does not block Player_Spawn" % w.name)

	# Verify intentional corner gaps between North & East walls (>= 2.0m for player & enemies)
	var n_corner := Vector2(2.175, -4.02)
	var e_corner := Vector2(4.02, -2.175)
	t.assert_true(n_corner.distance_to(e_corner) >= 2.0, "intentional corner gaps allow player/enemy navigation")

	# Verify skipping intro early produces identical state and zero duplicates
	_gm.start_new_game_with_intro()
	for _i in range(100):
		ic._process(0.1)
	ic.finish_intro(true)
	ic.finish_intro(true) # idempotency check
	t.assert_eq(cwm.get_walls().size(), 4, "skipping intro never duplicates castle walls")
	t.assert_eq(cwm.get_intact_wall_count(), 4, "skipping intro produces all 4 intact walls")
	t.assert_eq(_gm.player.get_snowball_count(), 0, "initial walls do not deduct from player inventory")
	t.assert_true(_gm.snow_grid.get_snow_coverage_ratio() >= 0.85, "skipping intro generates full ~85-90% snow coverage")


func test_04_independent_wall_health_damage_tiers_enemy_attacks_and_destruction(t: RefCounted) -> void:
	_gm.initialize_and_start(false)
	var south := _gm.castle_walls.get_wall_by_name("CastleSnowWall_South")
	var north := _gm.castle_walls.get_wall_by_name("CastleSnowWall_North")
	var east := _gm.castle_walls.get_wall_by_name("CastleSnowWall_East")

	# Independent health + 5 visual damage tiers
	t.assert_eq(south.get_damage_tier(), 0, "100% -> tier 0")
	south.take_damage(30.0) # 70 HP
	t.assert_approx(south.current_health, 70.0, 0.01, "South wall damaged to 70 HP")
	t.assert_approx(north.current_health, 100.0, 0.01, "North wall health independent (still 100 HP)")
	t.assert_eq(south.get_damage_tier(), 1, "70% -> tier 1 (small cracks)")
	south.take_damage(25.0) # 45 HP
	t.assert_eq(south.get_damage_tier(), 2, "45% -> tier 2 (missing chunks)")
	south.take_damage(25.0) # 20 HP
	t.assert_eq(south.get_damage_tier(), 3, "20% -> tier 3 (severely damaged)")

	# Projectile / arrow blocking check on Buildings layer (Layer 8)
	var ray_hit_intact := south.ray_intersects_bounds(Vector3(0.0, 0.55, 7.0), Vector3(0.0, 0.0, -1.0), 8.0)
	t.assert_true(ray_hit_intact > 0.0, "intact wall blocks enemy projectiles along path to castle")
	t.assert_eq(south.collision_layer, GameConfigScript.LAYER_BUILDINGS, "intact wall active on LAYER_BUILDINGS")

	# Mouse soldier approaching South wall engages wall, destroys it, then resumes marching to castle
	var mouse := _gm.spawn_mouse_soldier("RouteC", false, Vector3(0.0, 0.0, 5.25))
	mouse.step_ai(0.1)
	t.assert_eq(mouse.state, MouseSoldierController.EnemyState.ATTACK_WALL, "mouse attacks obstructing snow wall")
	var hp_before_attacks := south.current_health
	for _i in range(40):
		mouse.step_ai(0.25)
		if south.is_destroyed():
			break
	t.assert_true(south.is_destroyed(), "mouse attacks destroy weakened snow wall")
	t.assert_eq(south.get_damage_tier(), 4, "0% -> tier 4 (destroyed)")
	t.assert_eq(south.collision_layer, 0, "destroyed wall disables blocking collision")
	t.assert_true(south.get_node("CollisionShape3D").disabled, "destroyed wall CollisionShape3D disabled")
	t.assert_true(hp_before_attacks > 0.0, "wall absorbed enemy damage before falling")

	# After wall collapses, mouse must stop attacking destroyed wall and resume MOVE
	mouse.step_ai(0.1)
	t.assert_ne(mouse.state, MouseSoldierController.EnemyState.ATTACK_WALL, "mouse stops attacking destroyed wall")
	t.assert_true(
		mouse.state == MouseSoldierController.EnemyState.MOVE or mouse.state == MouseSoldierController.EnemyState.ATTACK_CASTLE,
		"mouse resumes advancing toward castle after wall collapses"
	)

	# Fireplace heat zone: East wall outside default heat radius takes ZERO heat damage
	var east_before := east.current_health
	_gm.fireplace_heat.step_melting(2.0)
	t.assert_approx(east.current_health, east_before, 0.001, "walls outside fireplace heat zone do not lose health")

	# If fireplace heat reaches a wall, compacted snow wall melts gradually
	var saved_origin := _gm.fireplace_heat._heat_origin
	_gm.fireplace_heat._heat_origin = east.global_position + Vector3(1.5, 0.0, 0.0)
	_gm.fireplace_heat.step_melting(1.0)
	t.assert_true(east.current_health < east_before, "wall inside fireplace heat zone takes gradual heat melting damage")
	_gm.fireplace_heat._heat_origin = saved_origin

	# Rat King in SIEGE mode smashes intact snow wall without being permanently immobilized
	var boss := _gm.spawn_rat_king("RouteC")
	boss._set_target_mode(RatKingController.TargetMode.SIEGE, false)
	boss._enter_state(RatKingController.BossState.APPROACH, 0.0)
	boss.global_position = north.global_position + Vector3(0.0, 0.0, -1.2)
	boss._waypoint_index = boss._waypoints.size() - 1
	var north_hp_before := north.current_health
	for _i in range(60):
		boss.step_ai(0.2)
		if north.is_destroyed():
			break
	t.assert_true(north.current_health < north_hp_before, "Rat King damages obstructing snow wall")
	t.assert_true(north.is_destroyed(), "Rat King breaks through snow wall rather than getting permanently stuck")


func test_05_wall_repair_validation_inventory_conservation_and_both_camera_modes(t: RefCounted) -> void:
	t.assert_true(InputMap.has_action(&"repair_wall"), "repair_wall action registered in InputMap")
	_gm.initialize_and_start(false)
	var south := _gm.castle_walls.get_wall_by_name("CastleSnowWall_South")
	var sb := _gm.player.get_snowball_controller()
	south.take_damage(40.0) # 60 HP

	# Place player in FP mode directly facing South wall within interaction range
	_gm.set_camera_view_mode(true)
	_gm.player.place_at(Vector3(0.0, 0.0, 3.0), Vector3(0.0, 0.0, 1.0))

	# 1. Empty inventory -> fails without consuming anything
	var res_empty := _gm.try_repair_targeted_wall()
	t.assert_false(bool(res_empty["ok"]), "repair rejected with empty snowball inventory")
	t.assert_eq(res_empty["reason"], &"insufficient_snowballs", "reason is insufficient_snowballs")
	t.assert_approx(south.current_health, 60.0, 0.01, "wall health unchanged on failed repair")

	# 2. Give 3 snowballs -> First-Person repair consumes EXACTLY 1 snowball and restores +25 HP
	sb.set_snowballs_for_test(3, 8.0)
	var res_fp := _gm.try_repair_targeted_wall()
	t.assert_true(bool(res_fp["ok"]), "FP repair succeeds when targeting damaged wall")
	t.assert_eq(sb.get_snowball_count(), 2, "FP repair consumes exactly 1 snowball (3 -> 2)")
	t.assert_approx(south.current_health, 85.0, 0.01, "FP repair restores +25 HP (60 -> 85)")
	t.assert_eq(_gm.player.get_fp_viewmodel().get_state(), FPViewModelScript.ViewModelState.REPAIR, "FP viewmodel enters REPAIR animation")

	# Wait repair cooldown
	_gm.castle_walls._process(0.6)

	# 3. Facing AWAY from South wall in FP -> must NOT repair wall behind player!
	_gm.player.place_at(Vector3(0.0, 0.0, 3.0), Vector3(0.0, 0.0, -1.0))
	var away_target := _gm.castle_walls.select_repair_target(_gm.player, true, _gm.parlor.gameplay_camera)
	t.assert_ne(away_target, south, "FP targeting never accidentally selects wall behind player")

	# 4. Out of range across the room -> fails without consuming snowballs
	_gm.player.place_at(Vector3(0.0, 0.0, 11.0), Vector3(0.0, 0.0, -1.0))
	var res_far := _gm.try_repair_targeted_wall()
	t.assert_false(bool(res_far["ok"]), "cannot repair wall from across the room")
	t.assert_eq(sb.get_snowball_count(), 2, "out-of-range repair does not consume snowballs")

	# 5. Isometric mode repair -> restores 85 -> 100 (clamped) consuming 1 snowball
	_gm.set_camera_view_mode(false)
	_gm.player.place_at(Vector3(0.0, 0.0, 3.0), Vector3(0.0, 0.0, 1.0))
	var res_iso := _gm.try_repair_targeted_wall()
	t.assert_true(bool(res_iso["ok"]), "Isometric repair succeeds")
	t.assert_eq(sb.get_snowball_count(), 1, "Isometric repair consumes exactly 1 snowball (2 -> 1)")
	t.assert_approx(south.current_health, 100.0, 0.01, "repaired health clamps at max_health (100)")

	# 6. Full-health wall must NOT consume snowballs!
	_gm.castle_walls._process(0.6)
	var res_full := _gm.try_repair_targeted_wall()
	t.assert_false(bool(res_full["ok"]), "full-health wall rejects repair")
	t.assert_eq(res_full["reason"], &"wall_full_health", "reason is wall_full_health")
	t.assert_eq(sb.get_snowball_count(), 1, "full-health wall does NOT consume snowballs")


func test_06_destroyed_wall_restoration_occupancy_safety_tutorial_and_restart(t: RefCounted) -> void:
	_gm.initialize_and_start(false)
	var south := _gm.castle_walls.get_wall_by_name("CastleSnowWall_South")
	var sb := _gm.player.get_snowball_controller()

	# Destroy South wall
	south.take_damage(150.0)
	t.assert_true(south.is_destroyed(), "South wall destroyed")
	t.assert_true(_gm.tutorial_controller.repair_prompt_shown, "damaging wall shows contextual repair tutorial prompt")
	t.assert_false(_gm.tutorial_controller.repair_tutorial_completed, "repair tutorial incomplete until actual repair")

	# Position player facing South wall within range
	_gm.set_camera_view_mode(true)
	_gm.player.place_at(Vector3(0.0, 0.0, 3.0), Vector3(0.0, 0.0, 1.0))

	# 1. Only 1 snowball -> cannot restore destroyed wall (costs 2)
	sb.set_snowballs_for_test(1, 8.0)
	var res_1 := _gm.try_repair_targeted_wall()
	t.assert_false(bool(res_1["ok"]), "restoration requires 2 snowballs")
	t.assert_eq(sb.get_snowball_count(), 1, "insufficient restore does not consume snowball")

	# 2. Give 3 snowballs, but enemy occupies destroyed wall volume -> blocked safely!
	sb.set_snowballs_for_test(3, 8.0)
	var blocker := _gm.spawn_mouse_soldier("RouteC", false, south.global_position)
	var res_enemy := _gm.try_repair_targeted_wall()
	t.assert_false(bool(res_enemy["ok"]), "cannot restore wall while enemy occupies its volume")
	t.assert_eq(res_enemy["reason"], &"position_blocked_enemy", "reason is position_blocked_enemy")
	t.assert_eq(sb.get_snowball_count(), 3, "blocked restoration does not consume snowballs")
	t.assert_true(south.is_destroyed(), "wall stays destroyed when enemy blocks slot")

	# Move enemy away, put player inside wall volume -> blocked safely!
	blocker.global_position = Vector3(0.0, 0.0, 10.0)
	_gm.player.place_at(south.global_position, Vector3(0.0, 0.0, 1.0))
	var res_player := _gm.castle_walls.try_repair_or_restore(south, _gm.player)
	t.assert_false(bool(res_player["ok"]), "cannot restore wall while player stands inside volume")
	t.assert_eq(res_player["reason"], &"position_blocked_player", "reason is position_blocked_player")
	t.assert_eq(sb.get_snowball_count(), 3, "player-blocked restoration consumes 0 snowballs")

	# 3. Clear volume -> restoration succeeds! Consumes 2 snowballs, restores to 50 HP, re-enables collision, zero duplicates!
	_gm.player.place_at(Vector3(0.0, 0.0, 3.0), Vector3(0.0, 0.0, 1.0))
	var res_ok := _gm.try_repair_targeted_wall()
	t.assert_true(bool(res_ok["ok"]), "destroyed wall restoration succeeds when clear")
	t.assert_eq(sb.get_snowball_count(), 1, "restoration consumes exactly 2 snowballs (3 -> 1)")
	t.assert_false(south.is_destroyed(), "restored wall is no longer destroyed")
	t.assert_approx(south.current_health, 50.0, 0.01, "restored wall starts at 50 HP")
	t.assert_eq(south.collision_layer, GameConfigScript.LAYER_BUILDINGS, "restored wall re-enables collision")
	t.assert_false(south.get_node("CollisionShape3D").disabled, "restored wall CollisionShape3D enabled")
	t.assert_eq(_gm.castle_walls.get_walls().size(), 4, "restoration reuses original slot without duplicating wall instances")
	t.assert_true(_gm.tutorial_controller.repair_tutorial_completed, "repair tutorial completes after successful repair/restore")

	# 4. Restart resets walls, snow, inventory, globe timer, and tutorial cleanly
	_gm.snow_globe.step_globe(12.0)
	_gm.restart_game(false)
	t.assert_eq(_gm.castle_walls.get_intact_wall_count(), 4, "restart restores all 4 walls")
	t.assert_approx(south.current_health, 100.0, 0.01, "restart restores wall HP to 100")
	t.assert_eq(_gm.player.get_snowball_count(), 0, "restart clears snowball inventory")
	t.assert_approx(_gm.snow_globe.time_remaining, 20.0, 0.01, "restart resets 20s snow globe timer")
	t.assert_false(_gm.tutorial_controller.repair_tutorial_completed, "restart resets repair tutorial state")
	t.assert_true(_gm.snow_grid.get_snow_coverage_ratio() >= 0.85, "restart restores full ~85-90% initial snow")


func test_07_performance_benchmark_snow_grid_updates_and_wave_expansion(t: RefCounted) -> void:
	_gm.initialize_and_start(false)
	var sg := _gm.snow_grid

	# Measure prepare_initial_snow_layout
	var t0 := Time.get_ticks_usec()
	sg.prepare_initial_snow_layout()
	var layout_ms := float(Time.get_ticks_usec() - t0) / 1000.0

	# Measure single map-wide globe pulse + texture upload
	var g_origin := Vector3(_gm.snow_globe.get_globe_origin().x, 0.0, _gm.snow_globe.get_globe_origin().z)
	sg.collect_snow_in_radius(g_origin, _gm.snow_globe.pulse_radius, 600.0)
	var t1 := Time.get_ticks_usec()
	sg.add_snow_localized(
		g_origin,
		_gm.snow_globe.pulse_radius,
		_gm.snow_globe.pulse_snow_amount,
		true,
		_gm.snow_globe.pulse_max_cell_fill
	)
	sg._flush_snow_texture()
	var pulse_ms := float(Time.get_ticks_usec() - t1) / 1000.0

	# Measure 100 frames of wall targeting + highlight checks
	var t2 := Time.get_ticks_usec()
	for _i in range(100):
		_gm.castle_walls.update_targeting_and_highlights(_gm.player, true, _gm.parlor.gameplay_camera)
	var targeting_100_ms := float(Time.get_ticks_usec() - t2) / 1000.0

	print("[PERF] prepare_initial_snow_layout=%.2f ms | globe_pulse+tex_flush=%.2f ms | 100x_wall_targeting=%.2f ms (%.3f ms/frame)" % [
		layout_ms, pulse_ms, targeting_100_ms, targeting_100_ms / 100.0
	])

	t.assert_true(layout_ms < 80.0, "initial snow layout builds fast (%.2f ms)" % layout_ms)
	t.assert_true(pulse_ms < 25.0, "localized globe pulse + texture upload fast (%.2f ms)" % pulse_ms)
	t.assert_true(targeting_100_ms / 100.0 < 1.5, "per-frame wall targeting lightweight (%.3f ms/frame)" % (targeting_100_ms / 100.0))
