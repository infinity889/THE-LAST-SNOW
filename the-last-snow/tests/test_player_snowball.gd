extends RefCounted

const GameConfigScript := preload("res://scripts/data/game_config.gd")
const DamageableScript := preload("res://scripts/core/damageable.gd")
const SnowGridScript := preload("res://scripts/snow/snow_grid.gd")
const GameManagerScript := preload("res://scripts/core/game_manager.gd")

var _tree: SceneTree


class FakeTarget extends Node3D:
	var hit_radius: float = 0.5
	var snowball_hits: int = 0
	var sword_hits: int = 0
	var total_damage: float = 0.0
	var last_projectile_id: int = -1
	var _seen_ids: Dictionary = {}

	func apply_snowball_hit(
		damage: float,
		_impulse_dir: Vector3,
		_projectile_mass: float,
		projectile_id: int
	) -> bool:
		if _seen_ids.has(projectile_id):
			return false
		_seen_ids[projectile_id] = true
		snowball_hits += 1
		total_damage += damage
		last_projectile_id = projectile_id
		return true

	func apply_sword_hit(damage: float) -> bool:
		sword_hits += 1
		total_damage += damage
		return true


func set_tree(tree: SceneTree) -> void:
	_tree = tree


func test_01_gdd_snowball_formulas_match_table(t: RefCounted) -> void:
	var ctrl_script: Script = load("res://scripts/snow/snowball_controller.gd")
	t.assert_not_null(ctrl_script, "snowball_controller.gd must exist")
	if ctrl_script == null:
		return

	var base_speed := 4.5
	var expected := [
		# [mass, speed_ratio, diameter, damage]
		[10.0, 0.877, 0.872, 15.0],
		[25.0, 0.741, 1.175, 38.0],
		[50.0, 0.588, 1.517, 75.0],
		[75.0, 0.488, 1.779, 113.0],
		[100.0, 0.417, 2.000, 150.0],
	]
	for row in expected:
		var m := float(row[0])
		var spd := float(ctrl_script.call("compute_player_speed", base_speed, m))
		var diam := float(ctrl_script.call("compute_ball_diameter", m))
		var dmg := float(ctrl_script.call("compute_launch_damage", m))
		t.assert_approx(spd / base_speed, float(row[1]), 0.01, "speed ratio at mass %.0f" % m)
		t.assert_approx(diam, float(row[2]), 0.01, "diameter at mass %.0f" % m)
		t.assert_approx(dmg, float(row[3]), 0.01, "launch damage at mass %.0f" % m)


func test_02_snow_projectile_swept_collision_single_hit_combo_and_conservation(t: RefCounted) -> void:
	var proj_script: Script = load("res://scripts/snow/snow_projectile.gd")
	t.assert_not_null(proj_script, "snow_projectile.gd must exist")
	if proj_script == null:
		return

	var cfg: Resource = GameConfigScript.new()
	var grid: Node3D = SnowGridScript.new()
	grid.call("configure", cfg)
	grid.call("reset_grid")

	var holder := Node3D.new()
	holder.add_child(grid)

	# Collect 30 units from grid so total budget starts accurately at 300
	var launch_mass := float(grid.call("collect_snow", Vector3(0.0, 0.0, 0.0), 6.0, 30.0))
	t.assert_approx(launch_mass, 30.0, 0.05, "collected 30 for projectile test")

	# Place two FakeTargets along +X path (tests swept hit even with large delta step)
	var target1 := FakeTarget.new()
	target1.position = Vector3(1.5, 0.0, 0.0)
	target1.add_to_group(DamageableScript.GROUP_DAMAGEABLE)
	holder.add_child(target1)

	var target2 := FakeTarget.new()
	target2.position = Vector3(4.5, 0.0, 0.0)
	target2.add_to_group(DamageableScript.GROUP_DAMAGEABLE)
	holder.add_child(target2)

	var proj: Node3D = proj_script.new()
	proj.position = Vector3(0.0, 0.0, 0.0)
	proj.call("launch_setup", launch_mass, Vector3(1.0, 0.0, 0.0), grid, cfg)
	holder.add_child(proj)

	_tree.root.add_child(holder)

	# Large 0.25s step moves ~2.625 units -> sweeps cleanly over target1 at x=1.5!
	proj.call("step_motion", 0.25)
	t.assert_eq(target1.snowball_hits, 1, "swept collision hit target1 without tunneling")
	t.assert_eq(target2.snowball_hits, 0, "target2 not reached yet")

	# Second step hits target2 and does NOT hit target1 again
	proj.call("step_motion", 0.25)
	t.assert_eq(target1.snowball_hits, 1, "target1 never hit twice by same projectile")
	t.assert_eq(target2.snowball_hits, 1, "target2 hit on second step")
	t.assert_eq(int(proj.get("combo_count")), 2, "combo count == 2")

	# Expire projectile to trigger 50% snow scatter back to SnowGrid
	proj.call("step_motion", 3.0)
	t.assert_true(bool(proj.get("has_stopped")), "projectile stopped on lifetime expire")

	var err := float(grid.call("compute_conservation_error", 0.0, 0.0, 0.0, 0.0))
	t.assert_true(err < 0.01, "conservation error after bowling + scatter < 0.01 (got %.5f)" % err)

	_tree.root.remove_child(holder)
	holder.free()


func test_03_snowball_lifecycle_single_ball_cap_consume_launch_and_melt(t: RefCounted) -> void:
	var ctrl_script: Script = load("res://scripts/snow/snowball_controller.gd")
	t.assert_not_null(ctrl_script, "snowball_controller.gd must exist")
	if ctrl_script == null:
		return

	var cfg: Resource = GameConfigScript.new()
	var grid: Node3D = SnowGridScript.new()
	grid.call("configure", cfg)
	grid.call("reset_grid")

	var projectiles_root := Node3D.new()
	var ctrl: Node3D = ctrl_script.new()
	ctrl.call("setup", grid, projectiles_root, cfg)

	var holder := Node3D.new()
	holder.add_child(grid)
	holder.add_child(projectiles_root)
	holder.add_child(ctrl)
	_tree.root.add_child(holder)

	var states: Dictionary = ctrl_script.get("BallState")
	t.assert_eq(ctrl.get("state"), states["NONE"], "starts in NONE")

	# Toggle NONE -> ROLLING, then empty cancel ROLLING -> NONE
	ctrl.call("toggle_snowball", Vector3.ZERO, Vector3.FORWARD)
	t.assert_eq(ctrl.get("state"), states["ROLLING"], "toggles to ROLLING")
	ctrl.call("toggle_snowball", Vector3.ZERO, Vector3.FORWARD)
	t.assert_eq(ctrl.get("state"), states["NONE"], "empty ROLLING cancels back to NONE")

	# Start rolling across the northern snowdrifts (z = -6.2) and collect snow up to 100 cap
	ctrl.call("toggle_snowball", Vector3(-8.0, 0.0, -6.2), Vector3.RIGHT)
	for step_i in range(45):
		var pos := Vector3(-8.0 + float(step_i) * 0.35, 0.0, -6.2)
		ctrl.call("step_rolling_collection", pos, Vector3.RIGHT, 0.35, 0.1)
	var after_cap_mass := float(ctrl.call("get_carried_mass"))
	t.assert_true(after_cap_mass <= 100.001 and after_cap_mass > 50.0, "collected substantial mass <= 100")

	# If capped at 100, further rolling loses 0 floor snow
	var floor_before := float(grid.call("get_total_floor_snow"))
	if after_cap_mass >= 99.9:
		ctrl.call("step_rolling_collection", Vector3(0.0, 0.0, 4.0), Vector3.FORWARD, 0.5, 0.1)
		t.assert_approx(float(grid.call("get_total_floor_snow")), floor_before, 0.001, "no snow lost at 100 cap")

	# Drop ball -> DROPPED; cannot create second ball far away; can pick up nearby
	ctrl.call("toggle_snowball", Vector3(2.0, 0.0, 0.0), Vector3.RIGHT)
	t.assert_eq(ctrl.get("state"), states["DROPPED"], "non-empty ball drops into DROPPED")
	t.assert_approx(float(ctrl.call("get_carried_mass")), 0.0, 0.001, "carried mass is 0 when DROPPED")
	t.assert_true(float(ctrl.call("get_total_recoverable_snow")) > 50.0, "dropped ball still recoverable")

	ctrl.call("toggle_snowball", Vector3(-8.0, 0.0, -5.0), Vector3.RIGHT)
	t.assert_eq(ctrl.get("state"), states["DROPPED"], "cannot spawn second ball while one is DROPPED")

	var drop_pos: Vector3 = ctrl.get("dropped_position")
	ctrl.call("toggle_snowball", drop_pos + Vector3(0.8, 0.0, 0.0), Vector3.RIGHT)
	t.assert_eq(ctrl.get("state"), states["ROLLING"], "picks up dropped ball within 2.2 radius")

	# Atomic consume_carried_mass for BuildingSystem
	var before_spend := float(ctrl.call("get_carried_mass"))
	t.assert_true(ctrl.call("consume_carried_mass", 25.0), "consumes 25 for wall")
	t.assert_approx(float(ctrl.call("get_carried_mass")), before_spend - 25.0, 0.01, "mass subtracted once")
	t.assert_false(ctrl.call("consume_carried_mass", 999.0), "rejects overspend")

	# Heat melt via &"meltable" contract (4 u/s)
	var before_melt := float(ctrl.call("get_carried_mass"))
	var melted := float(ctrl.call("apply_heat_melt", 1.0))
	grid.call("record_melted_external", melted)
	t.assert_approx(melted, 4.0, 0.01, "melts 4 u/s")
	t.assert_approx(float(ctrl.call("get_carried_mass")), before_melt - 4.0, 0.01, "mass decreased by 4")

	# Launch transitions ROLLING -> NONE and spawns SnowProjectile
	var launched: Node3D = ctrl.call("launch", Vector3(0.0, 0.0, 0.0), Vector3.FORWARD)
	t.assert_not_null(launched, "launch spawns projectile")
	t.assert_eq(ctrl.get("state"), states["NONE"], "launch resets controller to NONE")
	t.assert_eq(projectiles_root.get_child_count(), 1, "1 active projectile")

	# Verify total conservation (25 spent as hypothetical wall, rest in projectile/floor/melted)
	if launched != null:
		var proj_mass := float(launched.get("current_mass"))
		var err := float(grid.call("compute_conservation_error", 0.0, 0.0, proj_mass, 25.0))
		t.assert_true(err < 0.01, "conservation error < 0.01 (got %.5f)" % err)

	_tree.root.remove_child(holder)
	holder.free()


func test_04_player_movement_ice_inertia_sword_cone_and_build_priority(t: RefCounted) -> void:
	var player_scene: PackedScene = load("res://scenes/player/nutcracker.tscn")
	t.assert_not_null(player_scene, "nutcracker.tscn must exist")
	if player_scene == null:
		return

	var cfg: Resource = GameConfigScript.new()
	var grid: Node3D = SnowGridScript.new()
	grid.call("configure", cfg)
	grid.call("reset_grid")
	grid.call("set_ice_patch", Vector3(0.0, 0.0, 0.0), 2.5, 15.0)

	var projectiles_root := Node3D.new()
	var gm: Node = GameManagerScript.new()
	gm.call("transition_to", GameManagerScript.State.BOSS_FIGHT)

	var player: CharacterBody3D = player_scene.instantiate()
	player.position = Vector3(0.0, 0.0, 0.0)
	player.call("setup", grid, projectiles_root, gm, cfg)

	var front_target := FakeTarget.new()
	front_target.position = Vector3(0.0, 0.0, -1.8) # in front along Vector3.FORWARD (0,0,-1)
	front_target.add_to_group(DamageableScript.GROUP_DAMAGEABLE)

	var back_target := FakeTarget.new()
	back_target.position = Vector3(0.0, 0.0, 1.8) # behind back
	back_target.add_to_group(DamageableScript.GROUP_DAMAGEABLE)

	var holder := Node3D.new()
	holder.add_child(grid)
	holder.add_child(projectiles_root)
	holder.add_child(gm)
	holder.add_child(player)
	holder.add_child(front_target)
	holder.add_child(back_target)
	_tree.root.add_child(holder)

	# Speed without ball == full base_speed (4.5) even on snow
	t.assert_approx(float(player.call("get_current_move_speed")), 4.5, 0.01, "full speed without ball")

	# Ice inertia: move +X on ICE then release input -> velocity decays smoothly (still > 1.0 after 0.05s)
	player.call("step_velocity", Vector2(1.0, 0.0), 0.1)
	player.call("step_velocity", Vector2.ZERO, 0.05)
	t.assert_true(player.velocity.x > 1.0, "ice retains short momentum after releasing input")

	# Sword locked by default
	t.assert_eq(int(player.call("try_sword_strike", Vector3.FORWARD)), 0, "sword locked initially")

	# Unlock sword: hits front target, misses back target, respects cooldown
	player.call("unlock_sword", true)
	t.assert_eq(int(player.call("try_sword_strike", Vector3.FORWARD)), 1, "sword hits front target")
	t.assert_eq(front_target.sword_hits, 1, "front target took 1 sword hit")
	t.assert_eq(back_target.sword_hits, 0, "back target untouched")
	t.assert_eq(int(player.call("try_sword_strike", Vector3.FORWARD)), 0, "sword blocked during cooldown")

	# Advance past cooldown (0.6s), then verify build_mode_active blocks primary action
	player.call("step_cooldowns", 0.6)
	player.set("build_mode_active", true)
	t.assert_false(bool(player.call("try_primary_action", Vector3.FORWARD)), "build_mode blocks LMB")
	t.assert_eq(front_target.sword_hits, 1, "no sword hit during build mode")

	player.set("build_mode_active", false)
	t.assert_true(bool(player.call("try_primary_action", Vector3.FORWARD)), "LMB triggers sword when unlocked & free")
	t.assert_eq(front_target.sword_hits, 2, "front target hit second time")

	# Reset returns to spawn (0, 0, 2.4) and locks sword
	player.call("reset_to_spawn")
	t.assert_approx(player.position.x, 0.0, 0.01, "reset x == 0")
	t.assert_approx(player.position.z, 2.4, 0.01, "reset z == 2.4")
	t.assert_false(bool(player.get("sword_unlocked")), "reset locks sword")

	_tree.root.remove_child(holder)
	holder.free()


func test_05_game_scene_wires_nutcracker_snow_globe_and_reset(t: RefCounted) -> void:
	var game_packed: PackedScene = load("res://scenes/game.tscn")
	t.assert_not_null(game_packed, "game.tscn loads")
	if game_packed == null:
		return

	var game: Node3D = game_packed.instantiate()
	_tree.root.add_child(game)

	var nutcracker: Node3D = game.get_node_or_null("Player/Nutcracker")
	t.assert_not_null(nutcracker, "Player/Nutcracker exists in game.tscn")
	if nutcracker != null:
		t.assert_approx(nutcracker.position.x, 0.0, 0.01, "Nutcracker spawn x == 0")
		t.assert_approx(nutcracker.position.z, 2.4, 0.01, "Nutcracker spawn z == 2.4")

		var sg: Node = game.get_node("World/SnowGlobe")
		var provider: Callable = sg.get("external_recoverable_snow_provider")
		t.assert_true(provider.is_valid(), "SnowGlobe linked to snowball recoverable snow provider")

		nutcracker.position = Vector3(5.0, 0.0, -3.0)
		var gm: Node = game.get_node("GameManager")
		gm.call("reset_session")
		t.assert_approx(nutcracker.position.x, 0.0, 0.01, "reset_session restores Nutcracker x")
		t.assert_approx(nutcracker.position.z, 2.4, 0.01, "reset_session restores Nutcracker z")

	_tree.root.remove_child(game)
	game.free()
