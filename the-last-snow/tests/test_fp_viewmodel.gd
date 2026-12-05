extends RefCounted

const ParlorScene := preload("res://scenes/levels/christmas_parlor.tscn")
const FPViewModelScript := preload("res://scripts/player/fp_viewmodel_controller.gd")
const FPArmBuilderScript := preload("res://scripts/player/fp_arm_mesh_builder.gd")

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
	_gm.initialize_and_start(false)
	_gm.set_camera_view_mode(true, false)


func after_each() -> void:
	if _parlor != null and is_instance_valid(_parlor):
		if _parlor.is_inside_tree():
			_tree.root.remove_child(_parlor)
		_parlor.free()
	_parlor = null
	_gm = null


func test_01_viewmodel_hierarchy_layers_and_compatibility_renderer(t: RefCounted) -> void:
	t.assert_eq(
		ProjectSettings.get_setting("rendering/renderer/rendering_method", ""),
		"gl_compatibility",
		"Compatibility renderer must remain active"
	)

	var vm := _gm.player.get_fp_viewmodel()
	t.assert_not_null(vm, "NutcrackerPlayer has dedicated FPViewModelController")
	t.assert_true(vm.visible, "ViewModel is visible in active First-Person mode even when empty")
	t.assert_not_null(vm.get_node_or_null("SwayPivot"), "SwayPivot exists")
	t.assert_not_null(vm.get_node_or_null("SwayPivot/BobPivot"), "BobPivot exists")
	t.assert_not_null(vm.get_node_or_null("SwayPivot/BobPivot/AnimationPivot"), "AnimationPivot exists")
	t.assert_not_null(vm.get_node_or_null("SwayPivot/BobPivot/AnimationPivot/LeftArmRoot"), "LeftArmRoot exists")
	t.assert_not_null(vm.get_node_or_null("SwayPivot/BobPivot/AnimationPivot/RightArmRoot"), "RightArmRoot exists")
	t.assert_not_null(vm.get_node_or_null("AnimationPlayer"), "ViewModel AnimationPlayer exists")
	t.assert_not_null(vm.get_snowball_hold_point(), "Dedicated SnowballHoldPoint Marker3D exists")
	t.assert_not_null(vm.get_snowball_visual(), "Dedicated SnowballVisual exists")
	t.assert_eq(
		vm.get_snowball_visual().get_parent(),
		vm.get_snowball_hold_point(),
		"SnowballVisual is attached directly to SnowballHoldPoint inside RightPalm"
	)

	# Verify ViewModel visual layer isolation from Isometric and Intro cameras
	var vm_layer := FPArmBuilderScript.VIEWMODEL_VISUAL_LAYER
	t.assert_eq(vm.get_snowball_visual().layers, vm_layer, "SnowballVisual uses dedicated ViewModel layer")
	t.assert_eq(
		_gm.parlor.gameplay_camera.cull_mask & vm_layer,
		0,
		"Isometric GameplayCamera excludes ViewModel layer"
	)
	t.assert_eq(
		_gm.parlor.intro_camera.cull_mask & vm_layer,
		0,
		"IntroCamera excludes ViewModel layer"
	)

	# Verify no ViewModel mesh casts world shadows
	var shadow_casters := 0
	var stack: Array[Node] = [vm]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		for c in cur.get_children():
			stack.append(c)
		if cur is MeshInstance3D:
			if (cur as MeshInstance3D).cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				shadow_casters += 1
	t.assert_eq(shadow_casters, 0, "ViewModel meshes must never cast shadows across the room")


func test_02_inventory_states_0_to_5_always_show_at_most_one_snowball(t: RefCounted) -> void:
	var sb := _gm.player.get_snowball_controller()
	var vm := _gm.player.get_fp_viewmodel()

	# Test every inventory state from 0/5 through 5/5
	for count in range(6):
		sb.set_snowballs_for_test(count, 8.0)
		for _i in range(6):
			_gm.player._step_fp_hands(0.0, 0.03)
		var expected_vis := 0 if count == 0 else 1
		t.assert_eq(
			vm.get_visible_snowball_count(),
			expected_vis,
			"Inventory %d/5 must display exactly %d visible held snowball" % [count, expected_vis]
		)
		if count == 0:
			t.assert_eq(vm.get_state(), FPViewModelScript.ViewModelState.EMPTY_IDLE, "0/5 enters EMPTY_IDLE")
		else:
			t.assert_eq(vm.get_state(), FPViewModelScript.ViewModelState.HOLD_IDLE, "%d/5 enters HOLD_IDLE" % count)

		# Verify HUD stays 1:1 synchronized as single source of truth
		t.assert_eq(_gm.hud._snowball_value_label.text, "%d / 5" % count, "HUD counter matches %d / 5" % count)


func test_03_pickup_form_aim_throw_recover_and_no_duplication(t: RefCounted) -> void:
	var player := _gm.player
	var sb := player.get_snowball_controller()
	var vm := player.get_fp_viewmodel()

	# Stand on dense snow drift and pick up 2 snowballs
	var drift_pos := Vector3(0.0, 0.0, 5.2)
	player.place_at(drift_pos, Vector3(0.0, 0.0, 1.0))
	_gm.snow_grid.add_snow_in_radius(drift_pos + Vector3(0.0, 0.0, 0.9), 2.4, 24.0)

	t.assert_true(player.try_toggle_snowball(), "First scoop succeeds")
	t.assert_eq(sb.get_snowball_count(), 1, "Inventory is exactly 1 (no duplication)")
	t.assert_eq(vm.get_state(), FPViewModelScript.ViewModelState.PICKUP, "Pickup enters PICKUP state")

	# Advance past PICKUP (0.17s) into FORM_SNOWBALL
	for _i in range(8):
		player._step_fp_hands(0.0, 0.03)
	t.assert_eq(vm.get_state(), FPViewModelScript.ViewModelState.FORM_SNOWBALL, "Transitions PICKUP -> FORM_SNOWBALL")
	t.assert_eq(vm.get_visible_snowball_count(), 1, "Single formed snowball appears in right hand")

	# Advance past FORM_SNOWBALL into HOLD_IDLE
	for _i in range(12):
		player._step_fp_hands(0.0, 0.03)
	t.assert_eq(vm.get_state(), FPViewModelScript.ViewModelState.HOLD_IDLE, "Transitions FORM_SNOWBALL -> HOLD_IDLE")

	# Pick up second snowball -> still only 1 visible snowball, inventory == 2
	t.assert_true(player.try_toggle_snowball(), "Second scoop succeeds")
	t.assert_eq(sb.get_snowball_count(), 2, "Inventory is exactly 2")
	for _i in range(20):
		player._step_fp_hands(0.0, 0.03)
	t.assert_eq(vm.get_visible_snowball_count(), 1, "2/5 displays exactly 1 held snowball")

	# Enter AIM state
	player.is_aiming = true
	player._step_fp_hands(0.0, 0.03)
	t.assert_eq(vm.get_state(), FPViewModelScript.ViewModelState.AIM, "Holding aim enters AIM state")

	# Throw snowball -> exactly 1 projectile spawned, inventory decrements once (2 -> 1)
	var proj_before := _gm._snowballs_container.get_child_count()
	var proj := player.try_launch_snowball()
	t.assert_not_null(proj, "Throw launches authoritative SnowballProjectile")
	t.assert_eq(_gm._snowballs_container.get_child_count(), proj_before + 1, "Exactly 1 projectile created (no duplicate)")
	t.assert_eq(sb.get_snowball_count(), 1, "Inventory decremented exactly once (2 -> 1)")
	t.assert_eq(vm.get_state(), FPViewModelScript.ViewModelState.THROW, "Throw enters THROW state")

	# Past release frame -> held snowball disappears while airborne
	for _i in range(4):
		player._step_fp_hands(0.0, 0.03)
	t.assert_eq(vm.get_visible_snowball_count(), 0, "Held snowball disappears after release frame")

	# Advance into RECOVER and finish -> next reserve snowball returns cleanly!
	for _i in range(18):
		player._step_fp_hands(0.0, 0.03)
	t.assert_eq(vm.get_visible_snowball_count(), 1, "Next snowball from reserve returns to right hand")
	t.assert_eq(sb.get_snowball_count(), 1, "Recovery never duplicates inventory")

	# Throw final snowball (1 -> 0) -> recovers into EMPTY_IDLE with 0 visible snowballs
	sb.update_snowball(drift_pos, Vector3(0.0, 0.0, 1.0), Vector3.ZERO, 0.0, 0.35)
	player.is_aiming = false
	var proj2 := player.try_launch_snowball()
	t.assert_not_null(proj2, "Final snowball launches cleanly")
	t.assert_eq(sb.get_snowball_count(), 0, "Inventory is now 0/5")
	for _i in range(24):
		player._step_fp_hands(0.0, 0.03)
	t.assert_eq(vm.get_state(), FPViewModelScript.ViewModelState.EMPTY_IDLE, "Empty inventory settles to EMPTY_IDLE")
	t.assert_eq(vm.get_visible_snowball_count(), 0, "Zero snowballs visible when empty")


func test_04_sway_bobbing_camera_switching_and_restart_preservation(t: RefCounted) -> void:
	var player := _gm.player
	var sb := player.get_snowball_controller()
	var vm := player.get_fp_viewmodel()

	sb.set_snowballs_for_test(4, 8.0)
	player._step_fp_hands(0.0, 0.03)

	# Mouse sway responds and clamps cleanly without affecting gameplay aim
	var sway_pivot := vm.get_node("SwayPivot") as Node3D
	player.apply_mouse_look(Vector2(600.0, -400.0))
	player._step_fp_hands(0.0, 0.03)
	t.assert_true(sway_pivot.position.length() > 0.0005, "Mouse look produces visual sway on SwayPivot")
	t.assert_true(absf(sway_pivot.position.x) <= vm.sway_max_pos + 0.001, "Sway position is clamped")

	# Walking bobbing responds to actual velocity on BobPivot
	var bob_pivot := vm.get_node("SwayPivot/BobPivot") as Node3D
	player.velocity = Vector3(0.0, 0.0, 4.5)
	for _i in range(10):
		player._step_fp_hands(0.12, 0.03)
	t.assert_true(bob_pivot.position.length() > 0.0005, "Movement produces subtle hand bobbing on BobPivot")
	t.assert_true(
		vm.get_state() == FPViewModelScript.ViewModelState.WALK or vm.get_state() == FPViewModelScript.ViewModelState.RUN,
		"Velocity transitions ViewModel to WALK/RUN"
	)
	player.velocity = Vector3.ZERO

	# Repeated camera switching (FP <-> Isometric) preserves inventory & hides ViewModel in Isometric
	for _cycle in range(3):
		_gm.set_camera_view_mode(false, false)
		t.assert_false(vm.visible, "ViewModel hidden in Isometric mode")
		t.assert_true(player.get_node("VisualRoot").visible, "3rd-person Nutcracker visible in Isometric mode")
		t.assert_eq(sb.get_snowball_count(), 4, "Inventory preserved on switch to Isometric")

		_gm.set_camera_view_mode(true, false)
		t.assert_true(vm.visible, "ViewModel restored on switch back to First-Person")
		t.assert_false(player.get_node("VisualRoot").visible, "3rd-person Nutcracker hidden in First-Person")
		t.assert_eq(sb.get_snowball_count(), 4, "Inventory preserved without duplication on return to FP")
		t.assert_eq(vm.get_visible_snowball_count(), 1, "Single held snowball restored on return to FP")

	# Restart resets ViewModel & inventory cleanly
	_gm.restart_game(false)
	t.assert_eq(sb.get_snowball_count(), 0, "Restart resets inventory to 0")
	t.assert_eq(vm.get_visible_snowball_count(), 0, "Restart leaves zero snowballs visible")
	t.assert_true(vm.visible, "ViewModel remains active in FP after restart")
