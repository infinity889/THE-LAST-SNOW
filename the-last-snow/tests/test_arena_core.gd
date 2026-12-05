extends RefCounted

var _tree: SceneTree


class FakeDamageable extends Node:
	func apply_snowball_hit(
		_damage: float,
		_impulse_dir: Vector3,
		_projectile_mass: float,
		_projectile_id: int
	) -> bool:
		return true

	func apply_sword_hit(_damage: float) -> bool:
		return true


class IncompleteDamageable extends Node:
	func apply_snowball_hit(
		_damage: float,
		_impulse_dir: Vector3,
		_projectile_mass: float,
		_projectile_id: int
	) -> bool:
		return true


func set_tree(tree: SceneTree) -> void:
	_tree = tree


func test_01_project_input_map_has_all_required_actions(t: RefCounted) -> void:
	var required_actions: Array[StringName] = [
		&"move_up",
		&"move_down",
		&"move_left",
		&"move_right",
		&"snowball_toggle",
		&"primary_action",
		&"cancel_action",
		&"build_wall",
		&"build_ice",
		&"pause",
	]
	for action in required_actions:
		t.assert_true(InputMap.has_action(action), "Missing InputMap action: %s" % action)
		t.assert_true(
			InputMap.action_get_events(action).size() >= 1,
			"Action has no bound events: %s" % action
		)


func test_02_project_physics_layers_are_named_consistently(t: RefCounted) -> void:
	var expected_layers := {
		"layer_names/3d_physics/layer_1": "World",
		"layer_names/3d_physics/layer_2": "Player",
		"layer_names/3d_physics/layer_3": "Enemies",
		"layer_names/3d_physics/layer_4": "Buildings",
		"layer_names/3d_physics/layer_5": "Projectiles",
		"layer_names/3d_physics/layer_6": "Zones",
	}
	for setting_path in expected_layers:
		t.assert_eq(
			ProjectSettings.get_setting(setting_path, ""),
			expected_layers[setting_path],
			"Physics layer mismatch for %s" % setting_path
		)


func test_03_game_config_defaults_and_grid_consistency(t: RefCounted) -> void:
	var config_script: Script = load("res://scripts/data/game_config.gd")
	t.assert_not_null(config_script, "game_config.gd must exist")
	if config_script == null:
		return

	var cfg: Resource = config_script.new()
	t.assert_approx(cfg.get("arena_size").x, 24.0, 0.001, "arena width")
	t.assert_approx(cfg.get("arena_size").y, 18.0, 0.001, "arena depth")
	t.assert_eq(cfg.get("grid_columns"), 48, "grid_columns")
	t.assert_eq(cfg.get("grid_rows"), 36, "grid_rows")
	t.assert_approx(cfg.get("cell_size"), 0.5, 0.001, "cell_size")
	t.assert_approx(
		float(cfg.get("grid_columns")) * float(cfg.get("cell_size")),
		cfg.get("arena_size").x,
		0.001,
		"grid columns * cell_size must equal arena width"
	)
	t.assert_approx(
		float(cfg.get("grid_rows")) * float(cfg.get("cell_size")),
		cfg.get("arena_size").y,
		0.001,
		"grid rows * cell_size must equal arena depth"
	)
	t.assert_approx(cfg.get("base_max_hp"), 100.0, 0.001, "base_max_hp")
	t.assert_approx(cfg.get("night_time_limit_sec"), 480.0, 0.001, "night_time_limit_sec")
	t.assert_approx(cfg.get("initial_snow"), 300.0, 0.001, "initial_snow")
	t.assert_approx(cfg.get("snowball_max_mass"), 100.0, 0.001, "snowball_max_mass")
	t.assert_approx(cfg.get("snowball_min_launch_mass"), 10.0, 0.001, "snowball_min_launch_mass")
	t.assert_approx(cfg.get("wall_cost"), 25.0, 0.001, "wall_cost")
	t.assert_approx(cfg.get("wall_max_hp"), 60.0, 0.001, "wall_max_hp")
	t.assert_approx(cfg.get("wall_return_ratio"), 0.60, 0.001, "wall_return_ratio")
	t.assert_approx(cfg.get("ice_cost"), 15.0, 0.001, "ice_cost")
	t.assert_approx(cfg.get("projectile_return_ratio"), 0.50, 0.001, "projectile_return_ratio")
	t.assert_true(
		cfg.get("wall_return_ratio") > 0.0 and cfg.get("wall_return_ratio") <= 1.0,
		"wall_return_ratio within (0, 1]"
	)
	t.assert_true(
		cfg.get("projectile_return_ratio") > 0.0 and cfg.get("projectile_return_ratio") <= 1.0,
		"projectile_return_ratio within (0, 1]"
	)
	t.assert_eq(cfg.get("COLOR_SNOW"), Color("#E5F1FA"), "COLOR_SNOW palette")
	t.assert_eq(cfg.get("COLOR_ICE"), Color("#83B4D4"), "COLOR_ICE palette")
	t.assert_eq(cfg.get("COLOR_WOOD"), Color("#684733"), "COLOR_WOOD palette")


func test_04_damageable_contract_validates_group_and_methods(t: RefCounted) -> void:
	var dmg_script: Script = load("res://scripts/core/damageable.gd")
	t.assert_not_null(dmg_script, "damageable.gd must exist")
	if dmg_script == null:
		return

	var group_name: StringName = dmg_script.get("GROUP_DAMAGEABLE")
	t.assert_eq(group_name, &"damageable", "GROUP_DAMAGEABLE constant")

	var valid_node := FakeDamageable.new()
	t.assert_false(
		dmg_script.call("is_damageable", valid_node),
		"node without damageable group should fail"
	)
	valid_node.add_to_group(group_name)
	t.assert_true(
		dmg_script.call("is_damageable", valid_node),
		"conforming node in damageable group should pass"
	)

	var incomplete_node := IncompleteDamageable.new()
	incomplete_node.add_to_group(group_name)
	t.assert_false(
		dmg_script.call("is_damageable", incomplete_node),
		"node missing apply_sword_hit should fail"
	)

	t.assert_false(dmg_script.call("is_damageable", null), "null should fail safely")

	valid_node.free()
	incomplete_node.free()


func test_05_castle_base_damage_clamping_single_destroy_and_reset(t: RefCounted) -> void:
	var base_script: Script = load("res://scripts/world/base.gd")
	t.assert_not_null(base_script, "base.gd must exist")
	if base_script == null:
		return

	var base: Node3D = base_script.new()
	base.set("max_hp", 100.0)
	base.call("reset")

	var hp_events: Array[Vector2] = []
	var destroy_count := [0]
	base.connect("hp_changed", func(cur: float, mx: float) -> void: hp_events.append(Vector2(cur, mx)))
	base.connect("destroyed", func() -> void: destroy_count[0] += 1)

	base.call("take_damage", 0.0)
	base.call("take_damage", -10.0)
	t.assert_approx(base.get("current_hp"), 100.0, 0.001, "non-positive damage ignored")
	t.assert_eq(hp_events.size(), 0, "no hp_changed emitted for ignored damage")

	base.call("take_damage", 35.0)
	t.assert_approx(base.get("current_hp"), 65.0, 0.001, "hp reduced by 35")
	t.assert_eq(hp_events.size(), 1, "hp_changed emitted once")
	t.assert_eq(destroy_count[0], 0, "not destroyed yet")

	base.call("take_damage", 200.0)
	t.assert_approx(base.get("current_hp"), 0.0, 0.001, "hp clamped at 0")
	t.assert_eq(destroy_count[0], 1, "destroyed emitted once")

	base.call("take_damage", 10.0)
	t.assert_eq(destroy_count[0], 1, "destroyed must not fire twice")

	base.call("reset")
	t.assert_approx(base.get("current_hp"), 100.0, 0.001, "reset restores full HP")
	base.call("take_damage", 100.0)
	t.assert_eq(destroy_count[0], 2, "destroyed can fire again after reset")

	base.free()


func test_06_game_manager_states_pause_and_idempotent_finish(t: RefCounted) -> void:
	var gm_script: Script = load("res://scripts/core/game_manager.gd")
	t.assert_not_null(gm_script, "game_manager.gd must exist")
	if gm_script == null:
		return

	var gm: Node = gm_script.new()
	var states: Dictionary = gm_script.get("State")

	gm.call("start_session", false)
	t.assert_eq(gm.get("current_state"), states["PROLOGUE"], "start_session(false) enters PROLOGUE")
	t.assert_false(gm.call("is_gameplay_active"), "PROLOGUE is not active gameplay")
	t.assert_false(gm.call("is_timer_running"), "timer paused in PROLOGUE")

	gm.call("start_session", true)
	t.assert_eq(gm.get("current_state"), states["TUTORIAL"], "start_session(true) enters TUTORIAL")
	t.assert_true(gm.call("is_gameplay_active"), "TUTORIAL is active gameplay")
	t.assert_false(gm.call("is_timer_running"), "timer does not tick in TUTORIAL")

	gm.call("transition_to", states["WAVE_2"])
	t.assert_true(gm.call("is_gameplay_active"), "WAVE_2 is active gameplay")
	t.assert_true(gm.call("is_timer_running"), "timer ticks in WAVE_2")

	gm.call("set_paused", true)
	t.assert_eq(gm.get("current_state"), states["PAUSED"], "enters PAUSED")
	t.assert_false(gm.call("is_timer_running"), "timer stops when PAUSED")

	gm.call("set_paused", false)
	t.assert_eq(gm.get("current_state"), states["WAVE_2"], "resumes previous state WAVE_2")

	var finished_calls: Array[Array] = []
	gm.connect("game_finished", func(won: bool, reason: StringName) -> void: finished_calls.append([won, reason]))

	gm.call("finish_game", false, &"base_destroyed")
	gm.call("finish_game", true, &"boss_defeated")
	t.assert_eq(finished_calls.size(), 1, "finish_game must be idempotent")
	t.assert_eq(finished_calls[0][0], false, "first finish result preserved")
	t.assert_eq(finished_calls[0][1], &"base_destroyed", "first finish reason preserved")
	t.assert_eq(gm.get("current_state"), states["DEFEAT"], "state is DEFEAT")

	gm.free()


func test_07_game_manager_night_timer_base_link_and_reset(t: RefCounted) -> void:
	var gm_script: Script = load("res://scripts/core/game_manager.gd")
	var base_script: Script = load("res://scripts/world/base.gd")
	var cfg_script: Script = load("res://scripts/data/game_config.gd")
	t.assert_not_null(gm_script, "game_manager.gd must exist")
	t.assert_not_null(base_script, "base.gd must exist")
	if gm_script == null or base_script == null:
		return

	var cfg: Resource = cfg_script.new()
	cfg.set("night_time_limit_sec", 10.0)

	var gm: Node = gm_script.new()
	gm.set("config", cfg)
	var base: Node3D = base_script.new()
	var enemies_container := Node3D.new()
	var dummy_enemy := Node3D.new()
	enemies_container.add_child(dummy_enemy)

	gm.call("bind_base", base)
	gm.call("register_reset_container", enemies_container)

	var states: Dictionary = gm_script.get("State")
	var reasons: Array[StringName] = []
	gm.connect("game_finished", func(_won: bool, reason: StringName) -> void: reasons.append(reason))

	gm.call("reset_session")
	t.assert_eq(enemies_container.get_child_count(), 0, "reset_session clears registered containers")

	gm.call("transition_to", states["TUTORIAL"])
	gm.call("advance_timer", 5.0)
	t.assert_approx(gm.get("night_time_remaining"), 10.0, 0.001, "timer unchanged during TUTORIAL")

	gm.call("transition_to", states["WAVE_1"])
	gm.call("advance_timer", 4.0)
	t.assert_approx(gm.get("night_time_remaining"), 6.0, 0.001, "timer ticks during WAVE_1")

	gm.call("advance_timer", 10.0)
	t.assert_approx(gm.get("night_time_remaining"), 0.0, 0.001, "timer clamps at 0")
	t.assert_eq(reasons.size(), 1, "night_expired fires once")
	t.assert_eq(reasons[0], &"night_expired", "defeat reason is night_expired")

	gm.call("reset_session")
	t.assert_approx(gm.get("night_time_remaining"), 10.0, 0.001, "reset_session restores timer")
	t.assert_approx(base.get("current_hp"), 100.0, 0.001, "reset_session restores base HP")

	gm.call("transition_to", states["WAVE_1"])
	base.call("take_damage", 100.0)
	t.assert_eq(reasons.size(), 2, "base destruction triggers defeat after reset")
	t.assert_eq(reasons[1], &"base_destroyed", "defeat reason is base_destroyed")

	enemies_container.free()
	base.free()
	gm.free()


func test_08_game_scene_hierarchy_routes_slots_camera_and_wiring(t: RefCounted) -> void:
	var game_packed: PackedScene = load("res://scenes/game.tscn")
	t.assert_not_null(game_packed, "res://scenes/game.tscn must exist and load")
	if game_packed == null:
		return

	var game: Node3D = game_packed.instantiate()
	_tree.root.add_child(game)

	var required_paths := [
		"World",
		"World/WorldEnvironment",
		"World/DirectionalLight3D",
		"World/Camera3D",
		"World/Floor",
		"World/SnowGrid",
		"World/Base",
		"World/HeatZones",
		"World/HeatZones/FurnaceZone",
		"World/SnowGlobe",
		"World/Routes",
		"World/Routes/RouteA",
		"World/Routes/RouteB",
		"World/Routes/RouteC",
		"World/BuildSlots",
		"Player",
		"Snowballs",
		"Buildings",
		"Enemies",
		"GameManager",
		"WaveManager",
		"BuildingSystem",
		"TutorialController",
		"UI",
	]
	for path in required_paths:
		t.assert_not_null(game.get_node_or_null(path), "Missing required scene node: %s" % path)

	var cam: Camera3D = game.get_node_or_null("World/Camera3D")
	if cam != null:
		t.assert_eq(cam.projection, Camera3D.PROJECTION_ORTHOGONAL, "Camera3D must be orthogonal")
		var pitch_deg := absf(rad_to_deg(cam.rotation.x))
		t.assert_true(pitch_deg >= 48.0 and pitch_deg <= 62.0, "Camera pitch within ~50-60 deg")

	# Verify single shadow-casting light rule (GDD §17.6)
	var shadow_lights := 0
	for child in game.get_node("World").get_children():
		if child is Light3D and (child as Light3D).shadow_enabled:
			shadow_lights += 1
	t.assert_eq(shadow_lights, 1, "Exactly one shadow-casting light in World")

	var base: Node3D = game.get_node("World/Base")
	var base_attack_radius: float = float(base.get("attack_radius"))
	for route_name in ["RouteA", "RouteB", "RouteC"]:
		var route: Node3D = game.get_node("World/Routes/" + route_name)
		var points: PackedVector3Array = route.call("get_world_waypoints")
		t.assert_true(points.size() >= 2, "%s must have at least 2 waypoints" % route_name)
		if points.size() >= 2:
			var end_dist := points[points.size() - 1].distance_to(base.global_position)
			t.assert_true(
				end_dist <= base_attack_radius + 0.5,
				"%s final waypoint must reach base attack radius (dist=%.2f)" % [route_name, end_dist]
			)

	var slots_node := game.get_node("World/BuildSlots")
	t.assert_true(slots_node.get_child_count() >= 6, "At least 6 BuildSlots required")
	for slot in slots_node.get_children():
		t.assert_true(slot.has_method("is_occupied"), "BuildSlot implements is_occupied()")
		t.assert_false(slot.call("is_occupied"), "BuildSlot starts unoccupied")

	var furnace: Node3D = game.get_node("World/HeatZones/FurnaceZone")
	t.assert_true(float(furnace.get("heat_radius")) > 1.0, "FurnaceZone has positive heat_radius")

	var globe: Node3D = game.get_node("World/SnowGlobe")
	t.assert_true(float(globe.get("safe_radius")) > 1.0, "SnowGlobe has positive safe_radius")

	# Verify Base -> GameManager wiring inside instantiated scene
	var gm: Node = game.get_node("GameManager")
	var finished := []
	gm.connect("game_finished", func(won: bool, reason: StringName) -> void: finished.append([won, reason]))
	gm.call("start_session", true)
	base.call("take_damage", 999.0)
	t.assert_eq(finished.size(), 1, "Destroying Base in game.tscn triggers GameManager finish")
	if finished.size() == 1:
		t.assert_eq(finished[0][0], false, "Base destruction is defeat")
		t.assert_eq(finished[0][1], &"base_destroyed", "Reason is base_destroyed")

	_tree.root.remove_child(game)
	game.free()
