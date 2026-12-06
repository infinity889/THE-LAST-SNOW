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
	if _parlor != null and is_instance_valid(_parlor):
		if _parlor.is_inside_tree():
			_tree.root.remove_child(_parlor)
		_parlor.free()
	_parlor = null
	_gm = null


func test_01_archer_model_animations_and_groups(t: RefCounted) -> void:
	_gm.initialize_and_start(false)
	_gm.current_state = ParlorGameManagerScript.GameState.PLAYING

	var archer: MouseArcherController = _gm.spawn_mouse_archer("RouteC", false)
	t.assert_not_null(archer, "ParlorGameManager.spawn_mouse_archer spawns MouseArcherController")
	if archer == null:
		return

	t.assert_true(archer.is_in_group(&"mouse_enemies"), "MouseArcher is in mouse_enemies group")
	t.assert_true(archer.is_in_group(&"mouse_archers"), "MouseArcher is in mouse_archers group")

	var anims := archer.get_available_animations()
	t.assert_true(anims.has("Run"), "mouse_archer.glb has Run animation")
	t.assert_true(anims.has("Shoot"), "mouse_archer.glb has Shoot animation")

	# Verify model faces -Z in VisualRoot space (Bow in front, Quiver behind)
	var vr := archer.get_node("VisualRoot") as Node3D
	var bow := vr.find_child("Bow", true, false) as Node3D
	var quiver := vr.find_child("Quiver", true, false) as Node3D
	t.assert_not_null(bow, "MouseArcher has Bow node")
	t.assert_not_null(quiver, "MouseArcher has Quiver node")
	if bow != null and quiver != null:
		var bow_local := vr.global_transform.affine_inverse() * bow.global_position
		var quiver_local := vr.global_transform.affine_inverse() * quiver.global_position
		t.assert_true(bow_local.z < quiver_local.z, "Bow is in front (-Z) and Quiver is behind (+Z) inside VisualRoot")


func test_02_archer_shoots_blocking_wall_then_castle_when_wall_falls(t: RefCounted) -> void:
	_gm.initialize_and_start(false)
	_gm.current_state = ParlorGameManagerScript.GameState.PLAYING

	# Place archer along RouteC within attack_range of the South castle wall
	var archer: MouseArcherController = _gm.spawn_mouse_archer("RouteC", false, Vector3(0.0, 0.0, 7.5))
	t.assert_not_null(archer, "archer spawned on RouteC")
	if archer == null:
		return

	var fired_arrows: Array[MouseArrowProjectile] = []
	var wall_hits := {"count": 0, "wall": null}
	var castle_hits := {"count": 0}
	archer.arrow_fired.connect(func(_a: Node3D, arr: Node3D, _tp: Vector3) -> void:
		if arr is MouseArrowProjectile:
			fired_arrows.append(arr as MouseArrowProjectile)
	)
	archer.attacked_wall.connect(func(_e: Node3D, w: Node3D, _d: float) -> void:
		wall_hits["count"] = int(wall_hits["count"]) + 1
		wall_hits["wall"] = w
	)
	archer.attacked_castle.connect(func(_e: Node3D, _d: float) -> void:
		castle_hits["count"] = int(castle_hits["count"]) + 1
	)

	var castle_hp_before := _gm.castle_health.current_hp

	# Step AI until archer stops to shoot the intact South wall and releases an arrow
	for _i in range(45):
		archer.step_ai(0.05)
		if not fired_arrows.is_empty():
			break

	t.assert_eq(archer.state, MouseArcherController.EnemyState.SHOOT_WALL, "archer enters SHOOT_WALL when an intact wall blocks the castle")
	t.assert_eq(fired_arrows.size(), 1, "archer releases an arrow at the Shoot release moment")

	# Step the fired arrow until impact
	if not fired_arrows.is_empty():
		var arr := fired_arrows[0]
		for _i in range(80):
			if arr.is_finished:
				break
			arr.step_arrow(0.03)
		t.assert_true(arr.is_finished, "arrow finishes on wall impact")

	t.assert_eq(int(wall_hits["count"]), 1, "arrow damages blocking SnowWall")
	t.assert_eq(int(castle_hits["count"]), 0, "intact SnowWall shields castle from arrow")
	t.assert_approx(_gm.castle_health.current_hp, castle_hp_before, 0.001, "castle HP untouched while shielded by SnowWall")

	# Destroy the blocking wall -> archer switches to SHOOT_CASTLE and hits the castle!
	var blocking_wall: SnowWall = wall_hits["wall"] as SnowWall
	t.assert_not_null(blocking_wall, "blocking wall recorded")
	if blocking_wall != null:
		blocking_wall.take_damage(500.0)
		t.assert_true(blocking_wall.is_destroyed(), "blocking wall collapsed")

	fired_arrows.clear()
	for _i in range(90):
		archer.step_ai(0.05)
		if not fired_arrows.is_empty():
			break

	t.assert_eq(archer.state, MouseArcherController.EnemyState.SHOOT_CASTLE, "archer switches to SHOOT_CASTLE once blocking wall falls")
	t.assert_eq(fired_arrows.size(), 1, "archer fires arrow at exposed castle")

	if not fired_arrows.is_empty():
		var arr2 := fired_arrows[0]
		for _i in range(80):
			if arr2.is_finished:
				break
			arr2.step_arrow(0.03)
		t.assert_true(arr2.is_finished, "castle arrow finishes on impact")

	t.assert_eq(int(castle_hits["count"]), 1, "arrow hits exposed castle")
	t.assert_true(_gm.castle_health.current_hp < castle_hp_before, "castle HP reduced by archer arrow")


func test_03_snowball_one_shots_archer_and_cancels_draw(t: RefCounted) -> void:
	_gm.initialize_and_start(false)
	_gm.current_state = ParlorGameManagerScript.GameState.PLAYING

	var archer: MouseArcherController = _gm.spawn_mouse_archer("RouteC", false, Vector3(0.0, 0.0, 6.4))
	t.assert_not_null(archer, "archer spawned for snowball test")
	if archer == null:
		return

	var fired := {"count": 0}
	archer.arrow_fired.connect(func(_a: Node3D, _arr: Node3D, _tp: Vector3) -> void:
		fired["count"] = int(fired["count"]) + 1
	)

	# Begin drawing bow, then hit with a single handheld snowball before release
	for _i in range(12):
		archer.step_ai(0.05)

	var sb := _gm.player.get_snowball_controller()
	_gm.player.place_at(Vector3(0.0, 0.0, 3.2), Vector3(0.0, 0.0, 1.0))
	sb.set_snowballs_for_test(2, 8.0)
	var proj := _gm.player.try_launch_snowball(Vector3(0.0, -0.08, 1.0).normalized())
	t.assert_not_null(proj, "player launches snowball at archer")

	for _i in range(60):
		if proj.is_finished:
			break
		proj.step_projectile(0.03)

	t.assert_eq(archer.state, MouseArcherController.EnemyState.DEFEATED, "single handheld snowball defeats MouseArcher")
	t.assert_eq(_gm.total_defeated_enemies, 1, "defeating MouseArcher increments total_defeated_enemies")

	# Stepping further must NOT fire a phantom arrow
	for _i in range(25):
		archer.step_ai(0.05)
	t.assert_eq(int(fired["count"]), 0, "defeated archer does not fire phantom arrows")
