extends RefCounted

const ParlorScene := preload("res://scenes/levels/christmas_parlor.tscn")
const ParlorGameManagerScript := preload("res://scripts/gameplay/parlor_game_manager.gd")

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


func _enter_boss_battle() -> RatKingController:
	_gm.initialize_and_start(false)
	_gm.skip_tutorial()
	_gm.start_boss_intro()
	_gm.cinematics.finish_boss_intro()
	return _gm.active_boss


func test_01_boss_attacks_nutcracker_stuns_for_3_seconds_then_switches_to_siege(t: RefCounted) -> void:
	var boss := _enter_boss_battle()
	t.assert_not_null(boss, "Rat King spawned in BOSS_BATTLE")
	t.assert_eq(boss.target_mode, RatKingController.TargetMode.PLAYER, "Rat King begins battle targeting Nutcracker")
	t.assert_true(boss.is_targeting_player(), "is_targeting_player() is true at battle start")

	var player := _gm.player
	var stun_events: Array[float] = []
	var aggro_events: Array[int] = []
	boss.player_stunned.connect(func(_b: Node3D, _p: Node3D, dur: float) -> void: stun_events.append(dur))
	boss.aggro_changed.connect(func(mode: int, _tgt: Node) -> void: aggro_events.append(mode))

	# Give Nutcracker snowballs so we can verify actions are blocked during stun
	player.get_snowball_controller().set_snowballs_for_test(3, 8.0)

	# Position Nutcracker in open south clearing in front of Rat King
	player.place_at(Vector3(0.0, 0.0, 8.2), Vector3(0.0, 0.0, 1.0))
	boss.global_position = Vector3(0.0, 0.0, 10.2)
	boss._ram_cooldown = 10.0

	# Step boss AI: should enter STRIKE_WINDUP and stun Nutcracker for 3.0 seconds
	var saw_windup := false
	for _i in range(25):
		boss.step_ai(0.1)
		if boss.state == RatKingController.BossState.STRIKE_WINDUP:
			saw_windup = true
		if player.is_stunned():
			break

	t.assert_true(saw_windup, "Rat King telegraphed melee strike on Nutcracker")
	t.assert_true(player.is_stunned(), "Nutcracker is stunned after Rat King strike")
	t.assert_approx(player.get_stun_time_remaining(), 3.0, 0.05, "Nutcracker stun lasts exact 3.0 seconds")
	t.assert_eq(stun_events.size(), 1, "player_stunned emitted once")
	t.assert_approx(stun_events[0], 3.0, 0.01, "player_stunned duration is 3.0s")
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.BOSS_BATTLE, "Nutcracker stun does not end or lose the game")

	# HUD shows stun overlay & Nutcracker cannot scoop, throw, or repair while stunned
	_gm.step_gameplay_progression(0.05)
	t.assert_true(_gm.hud.is_player_stun_visible(), "HUD displays player stun overlay")
	t.assert_false(player.try_toggle_snowball(true), "Stunned Nutcracker cannot scoop snow")
	t.assert_eq(player.try_launch_snowball(Vector3(0.0, 0.0, 1.0)), null, "Stunned Nutcracker cannot throw snowballs")
	var rep_res := _gm.try_repair_targeted_wall()
	t.assert_false(bool(rep_res["ok"]), "Stunned Nutcracker cannot repair walls")
	t.assert_eq(rep_res["reason"], &"player_stunned", "Wall repair reports player_stunned reason")

	# Immediately after stunning Nutcracker, Rat King switches to SIEGE to break walls & castle
	t.assert_eq(boss.target_mode, RatKingController.TargetMode.SIEGE, "Rat King switches to SIEGE immediately after stunning Nutcracker")
	t.assert_eq(boss.state, RatKingController.BossState.APPROACH, "Rat King immediately marches toward walls/castle")
	t.assert_true(aggro_events.has(RatKingController.TargetMode.SIEGE), "aggro_changed emitted SIEGE transition")


func test_02_boss_sieges_walls_and_castle_during_stun_and_ignores_stray_snow_before_3s(t: RefCounted) -> void:
	var boss := _enter_boss_battle()
	var player := _gm.player

	# Stun Nutcracker for 3.0s and place Boss in SIEGE near South wall
	player.place_at(Vector3(6.0, 0.0, 8.0), Vector3(-1.0, 0.0, 0.0))
	t.assert_true(player.apply_boss_stun(3.0, Vector3(5.0, 0.0, 8.0)), "Apply 3s stun to Nutcracker")
	boss._set_target_mode(RatKingController.TargetMode.SIEGE, false)

	var south_wall := _gm.castle_walls.get_wall_by_name("CastleSnowWall_South")
	t.assert_not_null(south_wall, "South wall exists")
	boss.global_position = south_wall.global_position + Vector3(0.0, 0.0, 1.3)
	boss._enter_state(RatKingController.BossState.APPROACH, 0.0)
	boss._ram_cooldown = 10.0

	# Stray in-flight snowball hits boss at t=1.0s while Nutcracker is STILL stunned -> must NOT re-aggro!
	player.step_stun(1.0)
	t.assert_true(player.is_stunned(), "Nutcracker still stunned at 1.0s")
	t.assert_true(boss.apply_snowball_impact(15.0, Vector3.FORWARD, 4.0, 8.0, 9101), "Boss takes snowball damage")
	t.assert_eq(boss.target_mode, RatKingController.TargetMode.SIEGE, "Snowball hit during Nutcracker's 3s stun does NOT pull aggro")

	# Boss engages and damages South snow wall
	var wall_hp_before := south_wall.current_health
	for _i in range(15):
		boss.step_ai(0.15)
		if south_wall.current_health < wall_hp_before:
			break
	t.assert_true(south_wall.current_health < wall_hp_before, "Rat King breaks South snow wall in SIEGE mode")

	# Once wall is destroyed, boss advances to attack the Toy Castle
	south_wall.take_damage(south_wall.current_health + 10.0)
	t.assert_true(south_wall.is_destroyed(), "South wall destroyed")
	var castle_hp_before := _gm.castle_health.current_hp
	for _i in range(90):
		boss.step_ai(0.1)
		if boss.state == RatKingController.BossState.APPROACH:
			boss.global_position += Vector3(boss.velocity.x, 0.0, boss.velocity.z) * 0.1
		if _gm.castle_health.current_hp < castle_hp_before:
			break
	t.assert_true(
		_gm.castle_health.current_hp < castle_hp_before,
		"Rat King attacks the Toy Castle after breaching wall (state=%d pos=%s vel=%s hp=%.1f)" % [int(boss.state), str(boss.global_position), str(boss.velocity), _gm.castle_health.current_hp]
	)


func test_03_after_3s_stun_snowball_hit_while_breaking_walls_or_castle_reaggros_boss(t: RefCounted) -> void:
	var boss := _enter_boss_battle()
	var player := _gm.player
	var stun_ended_count := [0]
	player.stun_ended.connect(func() -> void: stun_ended_count[0] += 1)

	# 1. Stun Nutcracker for 3.0s and advance past 3.0s -> Nutcracker recovers
	player.place_at(Vector3(0.0, 0.0, 10.0), Vector3(0.0, 0.0, -1.0))
	player.apply_boss_stun(3.0, Vector3(0.0, 0.0, 11.0))
	player.step_stun(2.9)
	t.assert_true(player.is_stunned(), "Nutcracker still stunned at 2.9s")
	player.step_stun(0.2)
	t.assert_false(player.is_stunned(), "Nutcracker recovers after 3.0s")
	t.assert_eq(stun_ended_count[0], 1, "stun_ended emitted once")
	_gm.step_gameplay_progression(0.05)
	t.assert_false(_gm.hud.is_player_stun_visible(), "HUD hides stun overlay after 3.0s")

	# 2. Boss is in SIEGE mode actively breaking South wall
	var south_wall := _gm.castle_walls.get_wall_by_name("CastleSnowWall_South")
	boss._set_target_mode(RatKingController.TargetMode.SIEGE, false)
	boss.global_position = south_wall.global_position + Vector3(0.0, 0.0, 1.25)
	boss._enter_state(RatKingController.BossState.APPROACH, 0.0)
	boss._ram_cooldown = 10.0
	boss.step_ai(0.1)
	t.assert_eq(boss.state, RatKingController.BossState.ATTACK_WALL, "Boss is actively attacking the South wall")

	# 3. Nutcracker throws a real snowball that hits the Rat King -> immediate aggro switch onto Nutcracker!
	var aggro_to_player := [0]
	boss.aggro_changed.connect(func(mode: int, _tgt: Node) -> void:
		if mode == RatKingController.TargetMode.PLAYER:
			aggro_to_player[0] += 1
	)
	player.get_snowball_controller().set_snowballs_for_test(3, 8.0)
	var throw_dir := (boss.global_position + Vector3(0.0, 1.0, 0.0) - (player.global_position + Vector3(0.0, 1.0, 0.0))).normalized()
	var proj := player.try_launch_snowball(throw_dir)
	t.assert_not_null(proj, "Recovered Nutcracker can throw snowball at Rat King")
	for _i in range(40):
		if not is_instance_valid(proj) or proj.is_finished:
			break
		proj.step_projectile(0.025)

	t.assert_eq(boss.target_mode, RatKingController.TargetMode.PLAYER, "Snowball hit re-aggros Rat King onto Nutcracker")
	t.assert_eq(aggro_to_player[0], 1, "aggro_changed emitted PLAYER aggro once")
	t.assert_eq(boss.state, RatKingController.BossState.APPROACH, "Rat King stops attacking wall and switches to chasing Nutcracker")
	t.assert_eq(boss._target_wall, null, "Rat King dropped wall target upon re-aggro")

	# Verify Rat King actually moves away from wall toward Nutcracker (positive Z velocity & displacement)
	var z_before := boss.global_position.z
	for _step in range(8):
		boss.step_ai(0.05)
		boss.global_position += Vector3(boss.velocity.x, 0.0, boss.velocity.z) * 0.05
	t.assert_true(boss.velocity.z > 1.0, "Re-aggroed Rat King velocity points strongly toward Nutcracker")
	t.assert_true(
		boss.global_position.z > z_before + 0.5,
		"Re-aggroed Rat King marches away from wall toward Nutcracker (z_before=%.2f z_after=%.2f state=%d vel=%s)" % [z_before, boss.global_position.z, int(boss.state), str(boss.velocity)]
	)

	# 4. Also verify snowball re-aggros boss when attacking the Castle directly
	boss._set_target_mode(RatKingController.TargetMode.SIEGE, false)
	boss._enter_state(RatKingController.BossState.ATTACK_CASTLE, 0.0)
	t.assert_true(boss.apply_snowball_impact(10.0, Vector3.FORWARD, 4.0, 8.0, 9202), "Snowball hits boss attacking castle")
	t.assert_eq(boss.target_mode, RatKingController.TargetMode.PLAYER, "Snowball pulls aggro off castle onto Nutcracker")
	t.assert_eq(boss.state, RatKingController.BossState.APPROACH, "Boss interrupts castle attack to pursue Nutcracker")


func test_04_ram_charge_player_stun_full_cycle_repeat_and_clean_restart(t: RefCounted) -> void:
	var boss := _enter_boss_battle()
	var player := _gm.player

	# Place player in front of boss for a player-targeted RAM_CHARGE
	boss.global_position = Vector3(0.0, 0.0, 10.5)
	player.place_at(Vector3(0.0, 0.0, 8.8), Vector3(0.0, 0.0, 1.0))
	boss._set_target_mode(RatKingController.TargetMode.PLAYER, false)
	boss._ram_target_is_player = true
	boss._charge_dir = Vector3(0.0, 0.0, -1.0)
	boss._ram_distance_left = 7.0
	boss._enter_state(RatKingController.BossState.RAM_CHARGE, 0.0)

	boss.step_ai(0.15)
	t.assert_true(player.is_stunned(), "Player-targeted RAM_CHARGE stuns Nutcracker")
	t.assert_approx(player.get_stun_time_remaining(), 3.0, 0.05, "RAM_CHARGE stun duration is 3.0s")
	t.assert_eq(boss.target_mode, RatKingController.TargetMode.SIEGE, "Boss switches immediately to SIEGE after RAM_CHARGE stun")
	t.assert_eq(boss.state, RatKingController.BossState.APPROACH, "Boss immediately heads to walls/castle without wasting stun window")

	# Wait 3s -> recover -> snowball hit triggers Boss STUNNED AND still sets aggro back to PLAYER
	player.step_stun(3.1)
	t.assert_false(player.is_stunned(), "Nutcracker recovered after 3s")
	boss._stun_immunity_timer = 0.0
	boss._hits_since_stun = boss.hits_to_stun - 1
	t.assert_true(boss.apply_snowball_impact(12.0, Vector3.BACK, 5.0, 8.0, 9301), "3rd snowball hits sieging boss")
	t.assert_eq(boss.state, RatKingController.BossState.STUNNED, "Boss enters STUNNED on stagger hit")
	t.assert_eq(boss.target_mode, RatKingController.TargetMode.PLAYER, "Boss remembers PLAYER aggro even when staggered")

	# When boss recovers from his own stun, he resumes chasing Nutcracker
	boss._state_timer = 0.05
	boss.step_ai(0.1)
	t.assert_eq(boss.state, RatKingController.BossState.APPROACH, "Boss exits STUNNED into APPROACH")
	t.assert_eq(boss.target_mode, RatKingController.TargetMode.PLAYER, "Boss stays aggroed on Nutcracker after stagger recovery")

	# Clean restart clears player stun and HUD stun overlay
	player.apply_boss_stun(3.0, boss.global_position)
	t.assert_true(player.is_stunned(), "Player stunned before restart")
	_gm.restart_game(false)
	t.assert_false(_gm.player.is_stunned(), "Restart clears Nutcracker stun cleanly")
	t.assert_false(_gm.hud.is_player_stun_visible(), "Restart hides HUD stun overlay")


func test_05_boss_steers_around_walls_to_stun_nutcracker_first_before_damaging_walls_or_castle(t: RefCounted) -> void:
	var boss := _enter_boss_battle()
	var player := _gm.player
	var south_wall := _gm.castle_walls.get_wall_by_name("CastleSnowWall_South")
	var north_wall := _gm.castle_walls.get_wall_by_name("CastleSnowWall_North")
	var east_wall := _gm.castle_walls.get_wall_by_name("CastleSnowWall_East")
	var west_wall := _gm.castle_walls.get_wall_by_name("CastleSnowWall_West")

	# Place Nutcracker on the opposite (North) side of the castle behind intact snow walls
	player.place_at(Vector3(0.5, 0.0, -7.2), Vector3(0.0, 0.0, 1.0))
	boss.global_position = Vector3(0.0, 0.0, 6.2)
	boss._ram_cooldown = 10.0

	var castle_hp_before := _gm.castle_health.current_hp
	var ever_attacked_wall_before_stun := false
	var ever_attacked_castle_before_stun := false

	for _i in range(160):
		boss.step_ai(0.08)
		if boss.state == RatKingController.BossState.APPROACH:
			boss.global_position += Vector3(boss.velocity.x, 0.0, boss.velocity.z) * 0.08
		if not player.is_stunned():
			if boss.state == RatKingController.BossState.ATTACK_WALL:
				ever_attacked_wall_before_stun = true
			if boss.state == RatKingController.BossState.ATTACK_CASTLE:
				ever_attacked_castle_before_stun = true
		else:
			break

	t.assert_false(ever_attacked_wall_before_stun, "Rat King never enters ATTACK_WALL before stunning Nutcracker")
	t.assert_false(ever_attacked_castle_before_stun, "Rat King never enters ATTACK_CASTLE before stunning Nutcracker")
	t.assert_approx(south_wall.current_health, 100.0, 0.01, "South wall untouched before Nutcracker is stunned")
	t.assert_approx(north_wall.current_health, 100.0, 0.01, "North wall untouched before Nutcracker is stunned")
	t.assert_approx(east_wall.current_health, 100.0, 0.01, "East wall untouched before Nutcracker is stunned")
	t.assert_approx(west_wall.current_health, 100.0, 0.01, "West wall untouched before Nutcracker is stunned")
	t.assert_approx(_gm.castle_health.current_hp, castle_hp_before, 0.01, "Castle untouched before Nutcracker is stunned")
	t.assert_true(player.is_stunned(), "Rat King steered around walls and stunned Nutcracker first")
	t.assert_eq(boss.target_mode, RatKingController.TargetMode.SIEGE, "Rat King switched to SIEGE after stunning Nutcracker")

	# Now that Nutcracker is stunned, Rat King proceeds to attack the nearest blocking wall (North wall)
	var wall_damaged_after_stun := false
	for _j in range(100):
		boss.step_ai(0.1)
		if boss.state == RatKingController.BossState.APPROACH:
			boss.global_position += Vector3(boss.velocity.x, 0.0, boss.velocity.z) * 0.1
		if north_wall.current_health < 100.0:
			wall_damaged_after_stun = true
			break
	t.assert_true(wall_damaged_after_stun, "After stunning Nutcracker, Rat King immediately goes to break snow walls")
