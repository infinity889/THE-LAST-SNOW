extends RefCounted

const GameManagerScript := preload("res://scripts/core/game_manager.gd")

var _tree: SceneTree


func set_tree(tree: SceneTree) -> void:
	_tree = tree


func test_01_nutcracker_has_active_first_person_camera_and_mouse_look_clamping(t: RefCounted) -> void:
	var game_packed: PackedScene = load("res://scenes/game.tscn")
	var game: Node3D = game_packed.instantiate()
	_tree.root.add_child(game)

	var player: CharacterBody3D = game.get_node("Player/Nutcracker")
	var head: Node3D = player.get_node_or_null("HeadPivot")
	var fp_cam: Camera3D = player.get_node_or_null("HeadPivot/FirstPersonCamera")
	var third_body: Node3D = player.get_node_or_null("Visuals")
	var blender_slot: Node3D = game.get_node_or_null("World/CustomBlenderMap")

	t.assert_not_null(head, "Nutcracker/HeadPivot exists")
	t.assert_not_null(fp_cam, "Nutcracker/HeadPivot/FirstPersonCamera exists")
	t.assert_not_null(blender_slot, "World/CustomBlenderMap drop-in node exists")
	if fp_cam != null:
		t.assert_eq(fp_cam.projection, Camera3D.PROJECTION_PERSPECTIVE, "FP camera is perspective")
		t.assert_true(fp_cam.current, "FP camera is active current camera")
	if third_body != null:
		t.assert_false(third_body.visible, "3rd-person body hidden in FP mode")

	# Apply extreme upward and downward mouse look -> pitch must stay clamped in [-65, +55] deg
	player.call("apply_mouse_look", Vector2(100.0, -5000.0))
	if head != null:
		var pitch_up := rad_to_deg(head.rotation.x)
		t.assert_true(pitch_up <= 55.5 and pitch_up >= 50.0, "upward pitch clamped near +55 deg (got %.1f)" % pitch_up)

	player.call("apply_mouse_look", Vector2(0.0, 10000.0))
	if head != null:
		var pitch_down := rad_to_deg(head.rotation.x)
		t.assert_true(pitch_down >= -65.5 and pitch_down <= -60.0, "downward pitch clamped near -65 deg (got %.1f)" % pitch_down)

	_tree.root.remove_child(game)
	game.free()


func test_02_camera_relative_movement_and_aim_direction(t: RefCounted) -> void:
	var game_packed: PackedScene = load("res://scenes/game.tscn")
	var game: Node3D = game_packed.instantiate()
	_tree.root.add_child(game)

	var player: CharacterBody3D = game.get_node("Player/Nutcracker")
	var gm: Node = game.get_node("GameManager")
	gm.call("transition_to", GameManagerScript.State.WAVE_1)

	# Rotate hero 90 deg left (yaw = +PI/2): local forward (-Z) now points toward world -X!
	player.rotation.y = PI * 0.5
	var aim: Vector3 = player.call("get_aim_direction")
	t.assert_approx(aim.x, -1.0, 0.02, "aim X points -1 after 90 deg left turn")
	t.assert_approx(aim.z, 0.0, 0.02, "aim Z is 0 after 90 deg left turn")

	# Pressing forward (input_dir_2d = (0, -1)) accelerates toward world -X!
	player.call("step_velocity", Vector2(0.0, -1.0), 0.1)
	t.assert_true(player.velocity.x < -1.0, "forward input moves along camera yaw (-X)")
	t.assert_approx(player.velocity.z, 0.0, 0.2, "no sideways drift when moving straight forward")

	_tree.root.remove_child(game)
	game.free()


func test_03_crosshair_visibility_matches_gameplay_state(t: RefCounted) -> void:
	var game_packed: PackedScene = load("res://scenes/game.tscn")
	var game: Node3D = game_packed.instantiate()
	_tree.root.add_child(game)

	var gm: Node = game.get_node("GameManager")
	var ui: Node = game.get_node("UI/GameUI")

	t.assert_false(bool(ui.call("is_crosshair_visible")), "crosshair hidden in MAIN_MENU")

	gm.call("transition_to", GameManagerScript.State.WAVE_1)
	t.assert_true(bool(ui.call("is_crosshair_visible")), "crosshair visible in active gameplay")

	gm.call("set_paused", true)
	t.assert_false(bool(ui.call("is_crosshair_visible")), "crosshair hidden when PAUSED")

	gm.call("set_paused", false)
	t.assert_true(bool(ui.call("is_crosshair_visible")), "crosshair visible again after resume")

	_tree.root.remove_child(game)
	game.free()
