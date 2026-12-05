extends RefCounted

const GameConfigScript := preload("res://scripts/data/game_config.gd")
const SnowGridScript := preload("res://scripts/snow/snow_grid.gd")
const BuildSlotScript := preload("res://scripts/world/build_slot.gd")
const GameManagerScript := preload("res://scripts/core/game_manager.gd")
const DamageableScript := preload("res://scripts/core/damageable.gd")

var _tree: SceneTree


class DummyEnemy extends Node3D:
	func apply_snowball_hit(_d: float, _dir: Vector3, _m: float, _id: int) -> bool:
		return true

	func apply_sword_hit(_d: float) -> bool:
		return true


func set_tree(tree: SceneTree) -> void:
	_tree = tree


func test_01_snow_wall_damage_destruction_60_percent_return_and_conservation(t: RefCounted) -> void:
	var wall_scene: PackedScene = load("res://scenes/snow/snow_wall.tscn")
	t.assert_not_null(wall_scene, "snow_wall.tscn must exist")
	if wall_scene == null:
		return

	var cfg: Resource = GameConfigScript.new()
	var grid: Node3D = SnowGridScript.new()
	grid.call("configure", cfg)
	grid.call("reset_grid")

	# Collect exact 25 units from floor to fund the wall
	var spent := float(grid.call("collect_snow", Vector3(-4.5, 0.0, -6.2), 5.0, 25.0))
	t.assert_approx(spent, 25.0, 0.05, "collected 25 snow for wall")

	var slot: Node3D = BuildSlotScript.new()
	slot.position = Vector3(0.0, 0.0, 3.0)

	var wall: StaticBody3D = wall_scene.instantiate()
	wall.position = slot.position
	wall.call("setup", grid, slot, cfg)
	slot.call("occupy", wall)

	var holder := Node3D.new()
	holder.add_child(grid)
	holder.add_child(slot)
	holder.add_child(wall)
	_tree.root.add_child(holder)

	t.assert_true(wall.is_in_group(&"snow_walls"), "wall in snow_walls group")
	t.assert_true(wall.is_in_group(&"meltable"), "wall in meltable group")
	t.assert_eq(wall.collision_layer, GameConfigScript.LAYER_BUILDINGS, "wall on Buildings layer")
	t.assert_approx(float(wall.get("current_hp")), 60.0, 0.01, "initial HP == 60")
	t.assert_approx(float(wall.get("current_mass")), 25.0, 0.01, "initial mass == 25")

	var returned_records: Array[float] = []
	wall.connect("wall_destroyed", func(_w: Node3D, ret: float) -> void: returned_records.append(ret))

	wall.call("take_damage", 20.0)
	t.assert_approx(float(wall.get("current_hp")), 40.0, 0.01, "HP reduced to 40")
	t.assert_false(bool(wall.call("is_destroyed")), "still standing")

	var floor_before := float(grid.call("get_total_floor_snow"))
	wall.call("take_damage", 50.0)
	t.assert_true(bool(wall.call("is_destroyed")), "destroyed at 0 HP")
	t.assert_eq(returned_records.size(), 1, "wall_destroyed emitted once")
	t.assert_approx(returned_records[0], 15.0, 0.05, "60% of 25 == 15.0 snow returned")
	t.assert_approx(float(grid.call("get_total_floor_snow")), floor_before + 15.0, 0.05, "floor gained 15.0 snow")
	t.assert_false(bool(slot.call("is_occupied")), "slot released on destruction")

	var err := float(grid.call("compute_conservation_error", 0.0, 0.0, 0.0, 0.0))
	t.assert_true(err < 0.01, "conservation error after wall break < 0.01 (got %.5f)" % err)

	_tree.root.remove_child(holder)
	holder.free()


func test_02_snow_wall_melting_hp_clamp_partial_melt_then_break_and_full_melt(t: RefCounted) -> void:
	var wall_scene: PackedScene = load("res://scenes/snow/snow_wall.tscn")
	t.assert_not_null(wall_scene, "snow_wall.tscn must exist")
	if wall_scene == null:
		return

	var cfg: Resource = GameConfigScript.new()
	var grid: Node3D = SnowGridScript.new()
	grid.call("configure", cfg)
	grid.call("reset_grid")

	# Fund two walls (50 snow total)
	var spent := float(grid.call("collect_snow", Vector3(-4.5, 0.0, -6.2), 8.0, 50.0))
	t.assert_approx(spent, 50.0, 0.05, "collected 50 snow for 2 walls")

	var slot1: Node3D = BuildSlotScript.new()
	slot1.position = Vector3(4.8, 0.0, 1.0)
	var wall1: StaticBody3D = wall_scene.instantiate()
	wall1.position = slot1.position
	wall1.call("setup", grid, slot1, cfg)
	slot1.call("occupy", wall1)

	var slot2: Node3D = BuildSlotScript.new()
	slot2.position = Vector3(6.8, 0.0, -4.8)
	var wall2: StaticBody3D = wall_scene.instantiate()
	wall2.position = slot2.position
	wall2.call("setup", grid, slot2, cfg)
	slot2.call("occupy", wall2)

	var holder := Node3D.new()
	holder.add_child(grid)
	holder.add_child(slot1)
	holder.add_child(wall1)
	holder.add_child(slot2)
	holder.add_child(wall2)
	_tree.root.add_child(holder)

	# Wall 1: melt 5.0s at 2 u/s -> loses 10 mass (remaining 15), HP clamped to 60 * 15/25 = 36
	var melted1 := float(wall1.call("apply_heat_melt", 5.0))
	grid.call("record_melted_external", melted1)
	t.assert_approx(melted1, 10.0, 0.01, "wall1 melted 10.0 mass")
	t.assert_approx(float(wall1.get("current_mass")), 15.0, 0.01, "wall1 remaining mass == 15")
	t.assert_approx(float(wall1.get("current_hp")), 36.0, 0.05, "wall1 HP clamped to remaining mass ratio")

	# Now mice destroy partially melted wall1 -> returns 60% of REMAINING 15 = 9.0
	var ret1 := [0.0]
	wall1.connect("wall_destroyed", func(_w: Node3D, ret: float) -> void: ret1[0] = ret)
	wall1.call("take_damage", 40.0)
	t.assert_approx(ret1[0], 9.0, 0.05, "returns 60% of remaining 15 mass == 9.0")
	t.assert_false(bool(slot1.call("is_occupied")), "slot1 released")

	# Wall 2: full melt (15.0s at 2 u/s >= 25) -> 0% returned to floor, slot2 released
	var floor_before := float(grid.call("get_total_floor_snow"))
	var melted2 := float(wall2.call("apply_heat_melt", 15.0))
	grid.call("record_melted_external", melted2)
	t.assert_approx(melted2, 25.0, 0.01, "wall2 melted all 25 mass")
	t.assert_approx(float(grid.call("get_total_floor_snow")), floor_before, 0.001, "0% returned on full melt")
	t.assert_false(bool(slot2.call("is_occupied")), "slot2 released on full melt")

	var err := float(grid.call("compute_conservation_error", 0.0, 0.0, 0.0, 0.0))
	t.assert_true(err < 0.01, "conservation error after partial+full melt < 0.01 (got %.5f)" % err)

	_tree.root.remove_child(holder)
	holder.free()


func test_03_ice_patch_sets_grid_displaces_snow_and_releases_slot_on_melt(t: RefCounted) -> void:
	var ice_script: Script = load("res://scripts/snow/ice_patch.gd")
	t.assert_not_null(ice_script, "ice_patch.gd must exist")
	if ice_script == null:
		return

	var cfg: Resource = GameConfigScript.new()
	var grid: Node3D = SnowGridScript.new()
	grid.call("configure", cfg)
	grid.call("reset_grid")

	var spent := float(grid.call("collect_snow", Vector3(-4.5, 0.0, -6.2), 6.0, 15.0))
	t.assert_approx(spent, 15.0, 0.05, "collected 15 for ice patch")

	var slot: Node3D = BuildSlotScript.new()
	slot.position = Vector3(0.0, 0.0, 5.2)

	var patch: Node3D = ice_script.new()
	patch.position = slot.position
	slot.call("occupy", patch)

	var holder := Node3D.new()
	holder.add_child(grid)
	holder.add_child(slot)
	holder.add_child(patch)
	_tree.root.add_child(holder)

	patch.call("setup", grid, slot, 1.15, 15.0)
	t.assert_eq(int(grid.call("get_surface_at", slot.position)), SnowGridScript.SurfaceType.ICE, "slot surface is ICE")
	t.assert_true(bool(slot.call("is_occupied")), "slot occupied by IcePatch")

	# Melt all ice cells -> IcePatch must auto-release the slot!
	grid.call("melt_snow", slot.position, 2.0, 100.0)
	t.assert_eq(int(grid.call("get_surface_at", slot.position)), SnowGridScript.SurfaceType.WOOD, "melted ice becomes WOOD")
	t.assert_false(bool(slot.call("is_occupied")), "slot auto-released when ice melts")

	var err := float(grid.call("compute_conservation_error", 0.0, 0.0, 0.0, 0.0))
	t.assert_true(err < 0.01, "conservation error after ice build + melt < 0.01 (got %.5f)" % err)

	_tree.root.remove_child(holder)
	holder.free()


func test_04_building_system_validation_atomic_spend_limits_and_mode_priority(t: RefCounted) -> void:
	var bs_script: Script = load("res://scripts/building/building_system.gd")
	var player_scene: PackedScene = load("res://scenes/player/nutcracker.tscn")
	t.assert_not_null(bs_script, "building_system.gd must exist")
	if bs_script == null:
		return

	var cfg: Resource = GameConfigScript.new()
	var grid: Node3D = SnowGridScript.new()
	grid.call("configure", cfg)
	grid.call("reset_grid")

	var gm: Node = GameManagerScript.new()
	var projectiles_root := Node3D.new()
	var buildings_root := Node3D.new()
	var slots_root := Node3D.new()
	var slots: Array[Node3D] = []
	for i in range(5):
		var s: Node3D = BuildSlotScript.new()
		s.position = Vector3(-8.0 + float(i) * 4.0, 0.0, 5.0)
		slots_root.add_child(s)
		slots.append(s)

	var player: CharacterBody3D = player_scene.instantiate()
	player.position = Vector3(0.0, 0.0, 2.4)
	player.call("setup", grid, projectiles_root, gm, cfg)

	var bs: Node3D = bs_script.new()
	bs.call("setup", grid, player, gm, slots_root, buildings_root, cfg)

	var holder := Node3D.new()
	holder.add_child(grid)
	holder.add_child(gm)
	holder.add_child(projectiles_root)
	holder.add_child(buildings_root)
	holder.add_child(slots_root)
	holder.add_child(player)
	holder.add_child(bs)
	_tree.root.add_child(holder)

	var modes: Dictionary = bs_script.get("BuildType")
	var sb: Node3D = player.call("get_snowball_controller")

	# Mode priority syncs player.build_mode_active
	bs.call("set_build_mode", modes["WALL"])
	t.assert_true(bool(player.get("build_mode_active")), "build mode sets player.build_mode_active = true")

	# Rejects when gameplay inactive (MAIN_MENU)
	t.assert_eq(bs.call("validate_placement", modes["WALL"], slots[0]), &"inactive_state", "rejects inactive state")

	# Enter WAVE_1 with 0 carried snow -> rejects insufficient_snow without spending
	gm.call("transition_to", GameManagerScript.State.WAVE_1)
	t.assert_eq(bs.call("validate_placement", modes["WALL"], slots[0]), &"insufficient_snow", "rejects 0 snow")
	t.assert_eq(bs.call("try_build_at_slot", modes["WALL"], slots[0]), null, "returns null on rejection")

	# Give snowball 100 mass directly from floor snow (maintaining conservation)
	var collected := float(grid.call("collect_snow", Vector3(-4.5, 0.0, -6.2), 10.0, 100.0))
	sb.call("toggle_snowball", player.position, Vector3.FORWARD)
	sb.set("mass", collected)
	t.assert_approx(float(sb.call("get_carried_mass")), 100.0, 0.1, "snowball has 100 snow")

	# Rejects wall when player overlaps slot
	player.position = slots[0].position
	t.assert_eq(bs.call("validate_placement", modes["WALL"], slots[0]), &"blocked_by_actor", "rejects overlapping hero")
	t.assert_approx(float(sb.call("get_carried_mass")), 100.0, 0.1, "snow untouched on rejection")

	# Move player away, place dummy enemy on slot[0] -> still blocked_by_actor
	player.position = Vector3(0.0, 0.0, 2.4)
	var enemy := DummyEnemy.new()
	enemy.position = slots[0].position
	enemy.add_to_group(DamageableScript.GROUP_DAMAGEABLE)
	holder.add_child(enemy)
	t.assert_eq(bs.call("validate_placement", modes["WALL"], slots[0]), &"blocked_by_actor", "rejects overlapping enemy")
	holder.remove_child(enemy)
	enemy.free()

	# Valid wall build: spends exactly 25, occupies slot, auto-exits build mode to NONE!
	var w1: Node3D = bs.call("try_build_at_slot", modes["WALL"], slots[0])
	t.assert_not_null(w1, "wall 1 built")
	t.assert_approx(float(sb.call("get_carried_mass")), 75.0, 0.1, "spent exactly 25 once")
	t.assert_eq(bs.get("current_mode"), modes["NONE"], "auto-exits build mode to NONE after build")
	t.assert_false(bool(player.get("build_mode_active")), "player.build_mode_active cleared after build")
	t.assert_eq(bs.call("validate_placement", modes["WALL"], slots[0]), &"slot_occupied", "rejects occupied slot")

	# Build 3 more walls to hit max_walls = 4, then 5th must fail with limit_reached!
	for idx in [1, 2, 3]:
		t.assert_not_null(bs.call("try_build_at_slot", modes["WALL"], slots[idx]), "wall %d built" % (idx + 1))
	t.assert_eq(int(bs.call("get_active_wall_count")), 4, "4 active walls")
	t.assert_approx(float(bs.call("get_total_wall_snow")), 100.0, 0.1, "wall snow sum == 100")

	# Refill snowball with 30 more snow to test limit_reached specifically
	var extra := float(grid.call("collect_snow", Vector3(4.5, 0.0, -6.2), 10.0, 30.0))
	sb.call("toggle_snowball", player.position, Vector3.FORWARD)
	sb.set("mass", extra)
	t.assert_eq(bs.call("validate_placement", modes["WALL"], slots[4]), &"limit_reached", "5th wall rejected by max_walls=4")

	# Ice build on slot[4] succeeds (0/3 ice patches)
	var ice1: Node3D = bs.call("try_build_at_slot", modes["ICE"], slots[4])
	t.assert_not_null(ice1, "ice built on slot 4")
	t.assert_eq(int(bs.call("get_active_ice_count")), 1, "1 active ice patch")
	t.assert_approx(float(sb.call("get_carried_mass")), extra - 15.0, 0.1, "ice cost 15 subtracted")

	var err := float(grid.call("compute_conservation_error", float(sb.call("get_carried_mass")), 0.0, 0.0, float(bs.call("get_total_wall_snow"))))
	t.assert_true(err < 0.01, "conservation error with 4 walls + 1 ice < 0.01 (got %.5f)" % err)

	_tree.root.remove_child(holder)
	holder.free()


func test_05_game_scene_wires_building_system_snow_globe_and_reset(t: RefCounted) -> void:
	var game_packed: PackedScene = load("res://scenes/game.tscn")
	t.assert_not_null(game_packed, "game.tscn loads")
	if game_packed == null:
		return

	var game: Node3D = game_packed.instantiate()
	_tree.root.add_child(game)

	var bs: Node = game.get_node("BuildingSystem")
	var gm: Node = game.get_node("GameManager")
	var grid: Node3D = game.get_node("World/SnowGrid")
	var player: Node3D = game.get_node("Player/Nutcracker")
	var sg: Node = game.get_node("World/SnowGlobe")
	var slot_c2: Node3D = game.get_node("World/BuildSlots/Slot_C2")

	t.assert_true(bs.has_method("try_build_at_slot"), "BuildingSystem script attached in game.tscn")
	if bs.has_method("try_build_at_slot"):
		gm.call("transition_to", GameManagerScript.State.WAVE_1)
		var sb: Node3D = player.call("get_snowball_controller")
		var gathered := float(grid.call("collect_snow", Vector3(-4.5, 0.0, -6.2), 8.0, 40.0))
		sb.call("toggle_snowball", player.position, Vector3.FORWARD)
		sb.set("mass", gathered)

		# Move player off Slot_C2 (player starts at z=2.4, Slot_C2 is at z=3.0 -> dist 0.6)
		player.position = Vector3(-2.5, 0.0, 2.4)
		var modes: Dictionary = bs.get_script().get("BuildType")
		var wall: Node3D = bs.call("try_build_at_slot", modes["WALL"], slot_c2)
		t.assert_not_null(wall, "built SnowWall on Slot_C2 in game.tscn")

		# SnowGlobe external provider must include BOTH carried (15) + wall (25) = 40
		var provider: Callable = sg.get("external_recoverable_snow_provider")
		t.assert_approx(float(provider.call()), gathered, 0.2, "SnowGlobe provider includes player + wall snow")

		# reset_session frees wall, releases Slot_C2, restores 300 floor snow
		gm.call("reset_session")
		t.assert_false(bool(slot_c2.call("is_occupied")), "reset_session releases occupied BuildSlot")
		t.assert_eq(int(bs.call("get_active_wall_count")), 0, "reset_session clears active walls")
		t.assert_approx(float(grid.call("get_total_floor_snow")), 300.0, 0.05, "reset_session restores 300 snow")

	_tree.root.remove_child(game)
	game.free()
