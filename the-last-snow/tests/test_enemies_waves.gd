extends RefCounted

const GameConfigScript := preload("res://scripts/data/game_config.gd")
const SnowGridScript := preload("res://scripts/snow/snow_grid.gd")
const CastleBaseScript := preload("res://scripts/world/base.gd")
const GameManagerScript := preload("res://scripts/core/game_manager.gd")
const BuildSlotScript := preload("res://scripts/world/build_slot.gd")
const SnowWallScene := preload("res://scenes/snow/snow_wall.tscn")
const SnowProjectileScene := preload("res://scenes/snow/snow_projectile.tscn")
const DamageableScript := preload("res://scripts/core/damageable.gd")

var _tree: SceneTree


func set_tree(tree: SceneTree) -> void:
	_tree = tree


func test_01_mouse_speed_snow_vs_cleared_wood(t: RefCounted) -> void:
	var enemy_cfg_script: Script = load("res://scripts/data/enemy_config.gd")
	var mouse_scene: PackedScene = load("res://scenes/enemies/mouse.tscn")
	t.assert_not_null(enemy_cfg_script, "enemy_config.gd must exist")
	t.assert_not_null(mouse_scene, "mouse.tscn must exist")
	if enemy_cfg_script == null or mouse_scene == null:
		return

	var cfg: Resource = GameConfigScript.new()
	var grid: Node3D = SnowGridScript.new()
	grid.call("configure", cfg)
	# Seed a full-depth snow strip along z = -3.75 (cell centers) and keep z = 3.75 bare wood
	for i in range(18):
		grid.call("deposit_snow", Vector3(-6.25 + float(i) * 0.5, 0.0, -3.75), 3.0, 1.0)

	var base: Node3D = CastleBaseScript.new()
	base.position = Vector3(10.0, 0.0, 0.0)
	var gm: Node = GameManagerScript.new()
	gm.call("transition_to", GameManagerScript.State.WAVE_1)

	var snow_mouse: Node3D = mouse_scene.instantiate()
	var wood_mouse: Node3D = mouse_scene.instantiate()

	var holder := Node3D.new()
	holder.add_child(grid)
	holder.add_child(base)
	holder.add_child(gm)
	holder.add_child(snow_mouse)
	holder.add_child(wood_mouse)
	_tree.root.add_child(holder)

	var footman_cfg: Resource = enemy_cfg_script.call("create_footman")
	snow_mouse.call(
		"setup",
		footman_cfg,
		PackedVector3Array([Vector3(-6.0, 0.0, -3.75), Vector3(2.0, 0.0, -3.75)]),
		grid,
		base,
		gm,
		cfg
	)
	wood_mouse.call(
		"setup",
		footman_cfg,
		PackedVector3Array([Vector3(-6.0, 0.0, 3.75), Vector3(2.0, 0.0, 3.75)]),
		grid,
		base,
		gm,
		cfg
	)

	for _step in range(10):
		snow_mouse.call("step_ai", 0.1)
		wood_mouse.call("step_ai", 0.1)

	var snow_dist := snow_mouse.position.x - (-6.0)
	var wood_dist := wood_mouse.position.x - (-6.0)
	t.assert_approx(wood_dist, 2.2, 0.15, "wood mouse travels ~2.2 units in 1s")
	t.assert_approx(snow_dist, 2.2 * 0.45, 0.15, "deep snow mouse travels ~0.99 units in 1s")
	t.assert_true(wood_dist > snow_dist * 1.9, "cleared wood mouse is clearly faster than snow mouse")

	_tree.root.remove_child(holder)
	holder.free()


func test_02_mouse_blocks_at_snow_wall_destroys_it_and_resumes(t: RefCounted) -> void:
	var enemy_cfg_script: Script = load("res://scripts/data/enemy_config.gd")
	var mouse_scene: PackedScene = load("res://scenes/enemies/mouse.tscn")
	if enemy_cfg_script == null or mouse_scene == null:
		t.assert_true(false, "enemy_config.gd and mouse.tscn required")
		return

	var cfg: Resource = GameConfigScript.new()
	var grid: Node3D = SnowGridScript.new()
	grid.call("configure", cfg)
	grid.call("reset_grid")
	grid.call("collect_snow", Vector3(-4.5, 0.0, -6.2), 6.0, 25.0)

	var base: Node3D = CastleBaseScript.new()
	base.position = Vector3(0.0, 0.0, 0.0)
	var gm: Node = GameManagerScript.new()
	gm.call("transition_to", GameManagerScript.State.WAVE_2)

	var slot: Node3D = BuildSlotScript.new()
	slot.position = Vector3(0.0, 0.0, 3.0)
	var wall: StaticBody3D = SnowWallScene.instantiate()
	wall.position = slot.position
	wall.call("setup", grid, slot, cfg)
	slot.call("occupy", wall)

	var brute: Node3D = mouse_scene.instantiate()

	var holder := Node3D.new()
	holder.add_child(grid)
	holder.add_child(base)
	holder.add_child(gm)
	holder.add_child(slot)
	holder.add_child(wall)
	holder.add_child(brute)
	_tree.root.add_child(holder)

	var brute_cfg: Resource = enemy_cfg_script.call("create_brute")
	brute.call(
		"setup",
		brute_cfg,
		PackedVector3Array([Vector3(0.0, 0.0, 5.0), Vector3(0.0, 0.0, 3.0), Vector3(0.0, 0.0, 1.5)]),
		grid,
		base,
		gm,
		cfg
	)

	var states: Dictionary = brute.get_script().get("AIState")

	# Walk up to wall -> must stop and enter ATTACK_WALL, never pass z < 3.0 while wall stands
	for _i in range(30):
		brute.call("step_ai", 0.1)
		if int(brute.get("state")) == states["ATTACK_WALL"]:
			break

	t.assert_eq(int(brute.get("state")), states["ATTACK_WALL"], "brute stops to attack SnowWall")
	t.assert_true(brute.position.z > 3.0, "brute did not pass through wall")

	# Brute deals 10 dmg / 1.35s -> 6 hits destroys 60 HP wall, then trudges through returned snow rubble!
	for _i in range(155):
		brute.call("step_ai", 0.1)

	t.assert_true(bool(wall.call("is_destroyed")), "brute destroyed SnowWall")
	t.assert_true(brute.position.z < 2.9, "brute advanced past wall position (z < 2.9)")
	t.assert_true(float(base.get("current_hp")) < 100.0, "brute reached and damaged CastleBase after wall broke")

	_tree.root.remove_child(holder)
	holder.free()


func test_03_mouse_ice_slide_wall_stun_and_no_permanent_stuck(t: RefCounted) -> void:
	var enemy_cfg_script: Script = load("res://scripts/data/enemy_config.gd")
	var mouse_scene: PackedScene = load("res://scenes/enemies/mouse.tscn")
	if enemy_cfg_script == null or mouse_scene == null:
		t.assert_true(false, "enemy_config.gd and mouse.tscn required")
		return

	var cfg: Resource = GameConfigScript.new()
	var grid: Node3D = SnowGridScript.new()
	grid.call("configure", cfg)
	grid.call("set_ice_patch", Vector3(0.0, 0.0, 4.6), 1.15, 15.0)

	var base: Node3D = CastleBaseScript.new()
	base.position = Vector3(0.0, 0.0, 0.0)
	var gm: Node = GameManagerScript.new()
	gm.call("transition_to", GameManagerScript.State.WAVE_3)

	var slot: Node3D = BuildSlotScript.new()
	slot.position = Vector3(0.0, 0.0, 3.0)
	var wall: StaticBody3D = SnowWallScene.instantiate()
	wall.position = slot.position
	wall.call("setup", grid, slot, cfg)
	slot.call("occupy", wall)

	var mouse: Node3D = mouse_scene.instantiate()

	var holder := Node3D.new()
	holder.add_child(grid)
	holder.add_child(base)
	holder.add_child(gm)
	holder.add_child(slot)
	holder.add_child(wall)
	holder.add_child(mouse)
	_tree.root.add_child(holder)

	mouse.call(
		"setup",
		enemy_cfg_script.call("create_footman"),
		PackedVector3Array([Vector3(0.0, 0.0, 6.2), Vector3(0.0, 0.0, 3.0), Vector3(0.0, 0.0, 1.5)]),
		grid,
		base,
		gm,
		cfg
	)

	var states: Dictionary = mouse.get_script().get("AIState")
	var saw_slide := false
	var saw_stun := false
	for _i in range(40):
		mouse.call("step_ai", 0.1)
		var st := int(mouse.get("state"))
		if st == states["SLIDE"]:
			saw_slide = true
		if st == states["STUN"]:
			saw_stun = true
			break

	t.assert_true(saw_slide, "mouse entered SLIDE state on ICE")
	t.assert_true(saw_stun, "sliding into SnowWall triggered STUN combo")

	# After 2.0s stun recovers (never stuck permanently)
	for _i in range(25):
		mouse.call("step_ai", 0.1)
	t.assert_ne(int(mouse.get("state")), states["STUN"], "mouse recovers from STUN")

	_tree.root.remove_child(holder)
	holder.free()


func test_04_mouse_damageable_projectile_hit_single_defeat_and_tutorial_dummy(t: RefCounted) -> void:
	var enemy_cfg_script: Script = load("res://scripts/data/enemy_config.gd")
	var mouse_scene: PackedScene = load("res://scenes/enemies/mouse.tscn")
	if enemy_cfg_script == null or mouse_scene == null:
		t.assert_true(false, "enemy_config.gd and mouse.tscn required")
		return

	var cfg: Resource = GameConfigScript.new()
	var grid: Node3D = SnowGridScript.new()
	grid.call("configure", cfg)
	var base: Node3D = CastleBaseScript.new()
	base.position = Vector3(0.0, 0.0, 0.0)
	var gm: Node = GameManagerScript.new()
	gm.call("transition_to", GameManagerScript.State.WAVE_1)

	var mouse: Node3D = mouse_scene.instantiate()
	var dummy: Node3D = mouse_scene.instantiate()

	var holder := Node3D.new()
	holder.add_child(grid)
	holder.add_child(base)
	holder.add_child(gm)
	holder.add_child(mouse)
	holder.add_child(dummy)
	_tree.root.add_child(holder)

	mouse.call(
		"setup",
		enemy_cfg_script.call("create_footman"),
		PackedVector3Array([Vector3(0.0, 0.0, 4.0), Vector3(0.0, 0.0, 1.5)]),
		grid,
		base,
		gm,
		cfg,
		false
	)
	dummy.call(
		"setup",
		enemy_cfg_script.call("create_footman"),
		PackedVector3Array([Vector3(0.0, 0.0, 1.6), Vector3(0.0, 0.0, 1.5)]),
		grid,
		base,
		gm,
		cfg,
		true
	)

	t.assert_true(DamageableScript.is_damageable(mouse), "mouse fulfills Damageable contract")

	# Tutorial dummy reaches base and attacks, but deals 0 damage to CastleBase!
	for _i in range(25):
		dummy.call("step_ai", 0.1)
	t.assert_approx(float(base.get("current_hp")), 100.0, 0.001, "tutorial dummy deals 0 damage to base")

	# SnowProjectile kills mouse and triggers defeated exactly once
	var defeat_count := [0]
	mouse.connect("defeated", func(_e: Node3D, _type: StringName) -> void: defeat_count[0] += 1)

	var proj: Node3D = SnowProjectileScene.instantiate()
	proj.position = Vector3(0.0, 0.0, 6.0)
	proj.call("launch_setup", 25.0, Vector3(0.0, 0.0, -1.0), grid, cfg) # 38 dmg > 20 HP
	holder.add_child(proj)

	proj.call("step_motion", 0.3)
	t.assert_eq(defeat_count[0], 1, "mouse defeated once by snowball")
	# Repeated damage after defeat is ignored
	t.assert_false(bool(mouse.call("apply_sword_hit", 25.0)), "defeated mouse ignores further hits")
	t.assert_eq(defeat_count[0], 1, "defeated signal never fires twice")

	_tree.root.remove_child(holder)
	holder.free()


func test_05_wave_manager_three_waves_warning_cap_and_boss_intro_transition(t: RefCounted) -> void:
	var wave_cfg_script: Script = load("res://scripts/data/wave_config.gd")
	var wm_script: Script = load("res://scripts/core/wave_manager.gd")
	t.assert_not_null(wave_cfg_script, "wave_config.gd must exist")
	t.assert_not_null(wm_script, "wave_manager.gd must exist")
	if wave_cfg_script == null or wm_script == null:
		return

	var game_packed: PackedScene = load("res://scenes/game.tscn")
	var game: Node3D = game_packed.instantiate()
	_tree.root.add_child(game)

	var wm: Node = game.get_node("WaveManager")
	var gm: Node = game.get_node("GameManager")
	var enemies_root: Node = game.get_node("Enemies")
	var cfg: Resource = gm.get("config")
	cfg.set("max_active_enemies", 4) # small cap to test spawn queueing cleanly

	var warnings: Array[int] = []
	var started_waves: Array[int] = []
	var finished_waves: Array[int] = []
	var all_done := [false]
	wm.connect("wave_warning_started", func(idx: int, _r: Array, _cd: float) -> void: warnings.append(idx))
	wm.connect("wave_started", func(idx: int) -> void: started_waves.append(idx))
	wm.connect("wave_finished", func(idx: int) -> void: finished_waves.append(idx))
	wm.connect("all_waves_completed", func() -> void: all_done[0] = true)

	# Verify 3 P0 wave compositions match spec (12, 21, 28)
	var waves: Array = wave_cfg_script.call("create_default_p0_waves")
	t.assert_eq(waves.size(), 3, "3 P0 waves defined")
	t.assert_eq(int(waves[0].call("get_total_enemy_count")), 12, "Wave 1 has 12 enemies")
	t.assert_eq(int(waves[1].call("get_total_enemy_count")), 21, "Wave 2 has 21 enemies")
	t.assert_eq(int(waves[2].call("get_total_enemy_count")), 28, "Wave 3 has 28 enemies")

	# Start waves: enters WAVE_1 with warning before first spawn
	wm.call("start_waves")
	t.assert_eq(gm.get("current_state"), GameManagerScript.State.WAVE_1, "GameManager entered WAVE_1")
	t.assert_eq(warnings.size(), 1, "Wave 1 warning emitted")
	t.assert_eq(int(wm.call("get_alive_count")), 0, "0 alive during warning")

	# Step past 4.5s warning + spawn ticks -> active enemies must respect cap 4!
	for _i in range(30):
		wm.call("step_waves", 0.5)
	t.assert_true(int(wm.call("get_alive_count")) <= 4, "alive count capped at max_active_enemies (4)")
	t.assert_true(int(wm.call("get_pending_spawn_count")) > 0, "remaining wave 1 enemies queued")

	# Clear all 3 waves by defeating spawned enemies cleanly (~95s total wave timeline)
	for _round in range(130):
		if all_done[0]:
			break
		wm.call("step_waves", 1.0)
		for enemy in enemies_root.get_children():
			if is_instance_valid(enemy) and enemy.has_method("apply_snowball_hit"):
				enemy.call("apply_snowball_hit", 999.0, Vector3.ZERO, 50.0, 9000 + _round)

	t.assert_true(all_done[0], "all 3 waves completed cleanly")
	t.assert_eq(started_waves, [1, 2, 3], "started waves 1, 2, 3 in order")
	t.assert_eq(finished_waves, [1, 2, 3], "finished waves 1, 2, 3 in order")
	t.assert_eq(gm.get("current_state"), GameManagerScript.State.BOSS_INTRO, "transitioned to BOSS_INTRO after Wave 3")

	_tree.root.remove_child(game)
	game.free()


func test_06_game_scene_wires_wave_manager_and_clean_reset(t: RefCounted) -> void:
	var game_packed: PackedScene = load("res://scenes/game.tscn")
	var game: Node3D = game_packed.instantiate()
	_tree.root.add_child(game)

	var wm: Node = game.get_node("WaveManager")
	var gm: Node = game.get_node("GameManager")
	var enemies_root: Node = game.get_node("Enemies")

	t.assert_true(wm.has_method("spawn_enemy"), "WaveManager script wired in game.tscn")
	if wm.has_method("spawn_enemy"):
		gm.call("transition_to", GameManagerScript.State.WAVE_1)
		var spawned: Node3D = wm.call("spawn_enemy", &"brute", &"B", false)
		t.assert_not_null(spawned, "external spawn_enemy works for boss/tutorial")
		t.assert_eq(int(wm.call("get_alive_count")), 1, "alive count tracks external spawn")

		gm.call("reset_session")
		t.assert_eq(int(wm.call("get_alive_count")), 0, "reset_session clears alive count")
		t.assert_eq(int(wm.call("get_pending_spawn_count")), 0, "reset_session clears spawn queue")
		t.assert_eq(enemies_root.get_child_count(), 0, "reset_session clears Enemies container")

	_tree.root.remove_child(game)
	game.free()


func test_07_mouse_model_and_animations_wired(t: RefCounted) -> void:
	var enemy_cfg_script: Script = load("res://scripts/data/enemy_config.gd")
	var mouse_scene: PackedScene = load("res://scenes/enemies/mouse.tscn")
	t.assert_not_null(mouse_scene, "mouse.tscn must load with imported mouse_soldier.glb")
	if enemy_cfg_script == null or mouse_scene == null:
		return

	var cfg: Resource = GameConfigScript.new()
	var grid: Node3D = SnowGridScript.new()
	grid.call("configure", cfg)
	var base: Node3D = CastleBaseScript.new()
	base.position = Vector3(0.0, 0.0, 0.0)
	var gm: Node = GameManagerScript.new()
	gm.call("transition_to", GameManagerScript.State.WAVE_1)

	var mouse: Node3D = mouse_scene.instantiate()
	var holder := Node3D.new()
	holder.add_child(grid)
	holder.add_child(base)
	holder.add_child(gm)
	holder.add_child(mouse)
	_tree.root.add_child(holder)

	var model: Node = mouse.get_node_or_null("Visuals/MouseSoldierModel")
	t.assert_not_null(model, "MouseSoldierModel must be instanced under Visuals")

	var anim_player: AnimationPlayer = mouse.find_child("AnimationPlayer", true, false) as AnimationPlayer
	t.assert_not_null(anim_player, "MouseSoldierModel must contain an AnimationPlayer")
	if anim_player != null:
		t.assert_true(anim_player.has_animation(&"Run"), "AnimationPlayer must have Run animation")
		t.assert_true(anim_player.has_animation(&"Attack"), "AnimationPlayer must have Attack animation")

	var footman_cfg: Resource = enemy_cfg_script.call("create_footman")
	mouse.call(
		"setup",
		footman_cfg,
		PackedVector3Array([Vector3(0.0, 0.0, 4.0), Vector3(0.0, 0.0, 0.0)]),
		grid,
		base,
		gm,
		cfg
	)

	if anim_player != null:
		t.assert_eq(anim_player.current_animation, "Run", "Run plays during MOVE state")
		var run_anim := anim_player.get_animation(&"Run")
		t.assert_eq(run_anim.loop_mode, Animation.LOOP_LINEAR, "Run animation loops linearly")

	# Advance mouse until it reaches CastleBase and starts attacking
	var states: Dictionary = mouse.get_script().get("AIState")
	for _i in range(40):
		mouse.call("step_ai", 0.1)
		if int(mouse.get("state")) == states["ATTACK_BASE"]:
			break

	t.assert_eq(int(mouse.get("state")), states["ATTACK_BASE"], "mouse enters ATTACK_BASE in range")
	if anim_player != null:
		t.assert_eq(anim_player.current_animation, "Attack", "Attack animation plays when slashing target")

	_tree.root.remove_child(holder)
	holder.free()
