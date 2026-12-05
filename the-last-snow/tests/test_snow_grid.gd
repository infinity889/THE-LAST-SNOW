extends RefCounted

const GameConfigScript := preload("res://scripts/data/game_config.gd")
const GameManagerScript := preload("res://scripts/core/game_manager.gd")

var _tree: SceneTree


class FakeMeltable extends Node3D:
	var mass: float = 20.0
	var melt_rate: float = 4.0

	func apply_heat_melt(delta_seconds: float) -> float:
		var loss := minf(mass, melt_rate * delta_seconds)
		mass -= loss
		return loss


func set_tree(tree: SceneTree) -> void:
	_tree = tree


func _make_default_routes() -> Array[PackedVector3Array]:
	return [
		PackedVector3Array([
			Vector3(-10.5, 0, -7.2),
			Vector3(-6.8, 0, -4.8),
			Vector3(-3.8, 0, -2.5),
			Vector3(-1.5, 0, -1.0),
		]),
		PackedVector3Array([
			Vector3(10.5, 0, -7.2),
			Vector3(6.8, 0, -4.8),
			Vector3(3.8, 0, -2.5),
			Vector3(1.5, 0, -1.0),
		]),
		PackedVector3Array([
			Vector3(0.0, 0, 7.8),
			Vector3(0.0, 0, 5.2),
			Vector3(0.0, 0, 3.0),
			Vector3(0.0, 0, 1.7),
		]),
	]


func _make_default_blocked() -> Array[Dictionary]:
	return [
		{"pos": Vector3(0.0, 0.0, 0.0), "radius": 2.0}, # Castle Base
		{"pos": Vector3(-10.5, 0.0, -7.2), "radius": 1.1}, # Hole A
		{"pos": Vector3(10.5, 0.0, -7.2), "radius": 1.1}, # Hole B
		{"pos": Vector3(0.0, 0.0, 7.8), "radius": 1.1}, # Hole C
		{"pos": Vector3(-10.2, 0.0, 6.8), "radius": 1.8}, # Christmas tree
		{"pos": Vector3(11.4, 0.0, 3.0), "radius": 1.8}, # Furnace prop
	]


func _make_default_heat() -> Array[Dictionary]:
	return [
		{"pos": Vector3(8.6, 0.0, 3.0), "radius": 3.4},
	]


func test_01_world_cell_coordinate_mapping_and_clamping(t: RefCounted) -> void:
	var grid_script: Script = load("res://scripts/snow/snow_grid.gd")
	t.assert_not_null(grid_script, "snow_grid.gd must exist")
	if grid_script == null:
		return

	var grid: Node3D = grid_script.new()
	grid.call("configure", GameConfigScript.new())

	t.assert_eq(grid.call("world_to_cell", Vector3(-12.0, 0.0, -9.0)), Vector2i(0, 0), "NW corner")
	t.assert_eq(grid.call("world_to_cell", Vector3(0.0, 0.0, 0.0)), Vector2i(24, 18), "center cell")
	t.assert_eq(grid.call("world_to_cell", Vector3(11.99, 0.0, 8.99)), Vector2i(47, 35), "SE corner")
	t.assert_eq(grid.call("world_to_cell", Vector3(-99.0, 0.0, -99.0)), Vector2i(0, 0), "clamp min")
	t.assert_eq(grid.call("world_to_cell", Vector3(99.0, 0.0, 99.0)), Vector2i(47, 35), "clamp max")

	var center_world: Vector3 = grid.call("cell_to_world", Vector2i(0, 0))
	t.assert_approx(center_world.x, -11.75, 0.001, "cell (0,0) center x")
	t.assert_approx(center_world.z, -8.75, 0.001, "cell (0,0) center z")
	t.assert_approx(center_world.y, 0.0, 0.001, "cell center y == 0")

	grid.free()


func test_02_initial_layout_exact_budget_routes_covered_and_dry_zones(t: RefCounted) -> void:
	var grid_script: Script = load("res://scripts/snow/snow_grid.gd")
	t.assert_not_null(grid_script, "snow_grid.gd must exist")
	if grid_script == null:
		return

	var grid: Node3D = grid_script.new()
	grid.call("configure", GameConfigScript.new())
	grid.call("reset_grid", _make_default_blocked(), _make_default_routes(), _make_default_heat())

	var total_snow: float = float(grid.call("get_total_floor_snow"))
	t.assert_approx(total_snow, 300.0, 0.05, "initial floor snow must equal 300.0")

	var castle_cell: Vector2i = grid.call("world_to_cell", Vector3(0.0, 0.0, 0.0))
	t.assert_approx(float(grid.call("get_snow_at_cell", castle_cell)), 0.0, 0.001, "castle footprint dry")

	var furnace_cell: Vector2i = grid.call("world_to_cell", Vector3(8.6, 0.0, 3.0))
	t.assert_approx(float(grid.call("get_snow_at_cell", furnace_cell)), 0.0, 0.001, "furnace heat zone dry")

	# All 3 routes must have snow along their midpoints
	for mid_pt in [Vector3(-6.8, 0.0, -4.8), Vector3(6.8, 0.0, -4.8), Vector3(0.0, 0.0, 5.2)]:
		var c: Vector2i = grid.call("world_to_cell", mid_pt)
		t.assert_true(
			float(grid.call("get_snow_at_cell", c)) > 0.1,
			"route midpoint %s must contain snow" % str(mid_pt)
		)

	grid.free()


func test_03_speed_modifier_follows_depth_and_surface_type(t: RefCounted) -> void:
	var grid_script: Script = load("res://scripts/snow/snow_grid.gd")
	t.assert_not_null(grid_script, "snow_grid.gd must exist")
	if grid_script == null:
		return

	var grid: Node3D = grid_script.new()
	grid.call("configure", GameConfigScript.new())
	grid.call("reset_grid", _make_default_blocked(), _make_default_routes(), _make_default_heat())

	# Bare wood inside furnace zone
	t.assert_approx(float(grid.call("get_speed_modifier_at", Vector3(8.6, 0.0, 3.0))), 1.0, 0.001, "wood == 1.0")

	# Deposit full depth (0.75) onto an empty dry spot away from blocked cells
	var test_pos := Vector3(-8.0, 0.0, 2.0)
	grid.call("collect_snow", test_pos, 1.0, 100.0) # clear first
	t.assert_approx(float(grid.call("get_speed_modifier_at", test_pos)), 1.0, 0.001, "cleared cell == 1.0")

	grid.call("deposit_snow", test_pos, 0.75)
	t.assert_approx(float(grid.call("get_speed_modifier_at", test_pos)), 0.45, 0.01, "full snow == 0.45")

	# Ice surface keeps speed modifier 1.0 (slide handled by AI)
	grid.call("set_ice_patch", test_pos, 0.6, 15.0)
	t.assert_eq(grid.call("get_surface_at", test_pos), 2, "surface is ICE (2)")
	t.assert_approx(float(grid.call("get_speed_modifier_at", test_pos)), 1.0, 0.001, "ice modifier == 1.0")

	grid.free()


func test_04_collect_snow_respects_capacity_and_ignores_ice(t: RefCounted) -> void:
	var grid_script: Script = load("res://scripts/snow/snow_grid.gd")
	t.assert_not_null(grid_script, "snow_grid.gd must exist")
	if grid_script == null:
		return

	var grid: Node3D = grid_script.new()
	grid.call("configure", GameConfigScript.new())
	grid.call("reset_grid", _make_default_blocked(), _make_default_routes(), _make_default_heat())

	var before_total := float(grid.call("get_total_floor_snow"))

	# Full snowball (max_amount == 0) must collect nothing and lose nothing
	var zero_collected := float(grid.call("collect_snow", Vector3(-6.8, 0.0, -4.8), 1.5, 0.0))
	t.assert_approx(zero_collected, 0.0, 0.0001, "max_amount 0 collects 0")
	t.assert_approx(float(grid.call("get_total_floor_snow")), before_total, 0.0001, "floor unchanged")

	# Partial collect respects cap exactly
	var cap := 3.5
	var got := float(grid.call("collect_snow", Vector3(-6.8, 0.0, -4.8), 2.0, cap))
	t.assert_approx(got, cap, 0.001, "collected equals cap when enough snow available")
	t.assert_approx(
		float(grid.call("get_total_floor_snow")),
		before_total - got,
		0.001,
		"floor snow decreased by exact collected amount"
	)

	# Ice patch cannot be collected by snowball
	var ice_spot := Vector3(0.0, 0.0, 4.0)
	grid.call("set_ice_patch", ice_spot, 1.0, 15.0)
	var ice_before := float(grid.call("get_total_ice_mass"))
	var ice_collected := float(grid.call("collect_snow", ice_spot, 0.6, 50.0))
	t.assert_approx(ice_collected, 0.0, 0.001, "cannot collect loose snow from ICE cells")
	t.assert_approx(float(grid.call("get_total_ice_mass")), ice_before, 0.001, "ice mass untouched")

	grid.free()


func test_05_deposit_overflow_melt_and_full_conservation_invariant(t: RefCounted) -> void:
	var grid_script: Script = load("res://scripts/snow/snow_grid.gd")
	t.assert_not_null(grid_script, "snow_grid.gd must exist")
	if grid_script == null:
		return

	var grid: Node3D = grid_script.new()
	grid.call("configure", GameConfigScript.new())
	grid.call("reset_grid", _make_default_blocked(), _make_default_routes(), _make_default_heat())

	# 1. Collect 40 units into "held"
	var held := float(grid.call("collect_snow", Vector3(-6.8, 0.0, -4.8), 4.0, 40.0))
	t.assert_true(held > 10.0, "collected meaningful snow for test")

	# 2. Spend 15 units on an ice patch (displaces existing floor snow cleanly)
	var ice_cost := 15.0
	if held >= ice_cost:
		held -= ice_cost
		grid.call("set_ice_patch", Vector3(0.0, 0.0, 4.0), 1.1, ice_cost)

	# 3. Scatter 12 units (exceeding single-cell capacity 0.75 -> BFS ring overflow!)
	var to_scatter := minf(12.0, held)
	var half_return := to_scatter * 0.5
	var half_lost := to_scatter - half_return
	held -= to_scatter
	var deposited := float(grid.call("deposit_snow", Vector3(-4.0, 0.0, 2.0), half_return, 5.0))
	t.assert_approx(deposited, half_return, 0.001, "overflow deposit places full returned amount")
	grid.call("record_lost_snow", half_lost)

	# 4. Melt both loose snow and ice completely at ice spot
	var melted_ice := float(grid.call("melt_snow", Vector3(0.0, 0.0, 4.0), 1.5, 50.0))
	t.assert_true(melted_ice >= ice_cost - 0.01, "melt removes ice mass")
	t.assert_eq(grid.call("get_surface_at", Vector3(0.0, 0.0, 4.0)), 0, "melted ice becomes WOOD (0)")

	# 5. Emergency snow generation
	var gen_added := float(grid.call("deposit_snow", Vector3(0.0, 0.0, -7.2), 5.0, 3.0))
	grid.call("record_generated_snow", gen_added)

	# Check conservation invariant (GDD §18.2)
	var err := float(grid.call("compute_conservation_error", held, 0.0, 0.0, 0.0))
	t.assert_true(err < 0.01, "conservation error must be < 0.01 (got %.5f)" % err)

	grid.free()


func test_06_heat_zone_discrete_melting_and_meltable_contract(t: RefCounted) -> void:
	var hz_script: Script = load("res://scripts/world/heat_zone.gd")
	var grid_script: Script = load("res://scripts/snow/snow_grid.gd")
	t.assert_not_null(hz_script, "heat_zone.gd must exist")
	if hz_script == null:
		return

	var cfg: Resource = GameConfigScript.new()
	var gm: Node = GameManagerScript.new()
	var grid: Node3D = grid_script.new()
	grid.call("configure", cfg)
	grid.call("deposit_snow", Vector3(8.6, 0.0, 3.0), 4.0, 2.0)

	var hz: Node3D = hz_script.new()
	hz.position = Vector3(8.6, 0.0, 3.0)
	hz.set("heat_radius", 3.4)
	hz.call("setup", grid, gm, cfg)

	var meltable := FakeMeltable.new()
	meltable.position = Vector3(8.0, 0.0, 3.0)
	meltable.add_to_group(&"meltable")

	var root_holder := Node3D.new()
	root_holder.add_child(gm)
	root_holder.add_child(grid)
	root_holder.add_child(hz)
	root_holder.add_child(meltable)
	_tree.root.add_child(root_holder)

	# Should NOT melt in MAIN_MENU / PROLOGUE
	var floor_before := float(grid.call("get_total_floor_snow"))
	hz.call("tick_heat", 1.0)
	t.assert_approx(float(grid.call("get_total_floor_snow")), floor_before, 0.001, "no melt while inactive")
	t.assert_approx(meltable.mass, 20.0, 0.001, "meltable untouched while inactive")

	# Activate WAVE_1 -> tick 1.0s (4 discrete 0.25s ticks)
	gm.call("transition_to", GameManagerScript.State.WAVE_1)
	hz.call("tick_heat", 1.0)
	t.assert_true(float(grid.call("get_total_floor_snow")) < floor_before, "floor snow melted in active gameplay")
	t.assert_approx(meltable.mass, 16.0, 0.01, "meltable lost 4.0 units over 1.0s")
	t.assert_true(float(grid.call("get_total_melted_snow")) >= 4.0, "external melt recorded in SnowGrid")

	_tree.root.remove_child(root_holder)
	root_holder.free()


func test_07_snow_globe_emergency_refill_hysteresis_anti_farm(t: RefCounted) -> void:
	var sg_script: Script = load("res://scripts/world/snow_globe.gd")
	var grid_script: Script = load("res://scripts/snow/snow_grid.gd")
	t.assert_not_null(sg_script, "snow_globe.gd must exist")
	if sg_script == null:
		return

	var cfg: Resource = GameConfigScript.new()
	var gm: Node = GameManagerScript.new()
	var grid: Node3D = grid_script.new()
	grid.call("configure", cfg)
	# Seed 25 units on floor (between threshold 20 and target 30)
	grid.call("deposit_snow", Vector3(0.0, 0.0, -7.2), 25.0, 4.0)

	var sg: Node3D = sg_script.new()
	sg.position = Vector3(0.0, 0.0, -7.2)
	sg.set("safe_radius", 2.5)
	sg.call("setup", grid, gm, cfg)

	gm.call("transition_to", GameManagerScript.State.WAVE_3)

	# Anti-farm: at 25 units (>= threshold 20), globe must NOT generate snow
	sg.call("tick_refill", 2.0)
	t.assert_approx(float(grid.call("get_total_floor_snow")), 25.0, 0.01, "no refill at 25 (above 20 threshold)")
	t.assert_approx(float(grid.call("get_total_generated_snow")), 0.0, 0.001, "0 generated above threshold")

	# Drain floor down to 10 units (< threshold 20) -> refill activates until 30
	grid.call("collect_snow", Vector3(0.0, 0.0, -7.2), 5.0, 15.0)
	t.assert_approx(float(grid.call("get_total_floor_snow")), 10.0, 0.05, "drained to 10")

	# 1.0s at 5 u/s -> +5 units (now 15, still refilling)
	sg.call("tick_refill", 1.0)
	t.assert_approx(float(grid.call("get_total_floor_snow")), 15.0, 0.1, "generated ~5 units in 1s")

	# 5.0s more -> caps cleanly at target 30.0 (does not overshoot!)
	sg.call("tick_refill", 5.0)
	t.assert_approx(float(grid.call("get_total_floor_snow")), 30.0, 0.1, "caps cleanly at 30.0")
	t.assert_approx(float(grid.call("get_total_generated_snow")), 20.0, 0.1, "recorded exact 20.0 generated")

	# Drain back to 25 again -> hysteresis OFF, must NOT refill!
	grid.call("collect_snow", Vector3(0.0, 0.0, -7.2), 5.0, 5.0)
	sg.call("tick_refill", 2.0)
	t.assert_approx(float(grid.call("get_total_floor_snow")), 25.0, 0.1, "hysteresis stays off at 25")

	sg.free()
	grid.free()
	gm.free()


func test_08_game_scene_initializes_snow_and_resets_cleanly(t: RefCounted) -> void:
	var game_packed: PackedScene = load("res://scenes/game.tscn")
	t.assert_not_null(game_packed, "game.tscn loads")
	if game_packed == null:
		return

	var game: Node3D = game_packed.instantiate()
	_tree.root.add_child(game)

	var grid: Node3D = game.get_node("World/SnowGrid")
	var gm: Node = game.get_node("GameManager")
	var hz: Node3D = game.get_node("World/HeatZones/FurnaceZone")
	var sg: Node3D = game.get_node("World/SnowGlobe")

	t.assert_true(grid.has_method("get_total_floor_snow"), "World/SnowGrid has SnowGrid script")
	t.assert_true(hz.has_method("tick_heat"), "FurnaceZone uses HeatZone script")
	t.assert_true(sg.has_method("tick_refill"), "SnowGlobe uses SnowGlobe script")
	t.assert_approx(float(grid.call("get_total_floor_snow")), 300.0, 0.05, "game.tscn starts with 300 snow")
	t.assert_not_null(grid.get_node_or_null("SnowTilesMultiMesh"), "Snow MultiMesh created")
	t.assert_not_null(grid.get_node_or_null("IceTilesMultiMesh"), "Ice MultiMesh created")

	# Drain some snow and verify GameManager.reset_session() restores full 300.0
	grid.call("collect_snow", Vector3(-6.8, 0.0, -4.8), 3.0, 30.0)
	t.assert_true(float(grid.call("get_total_floor_snow")) < 280.0, "snow decreased after collection")

	gm.call("reset_session")
	t.assert_approx(float(grid.call("get_total_floor_snow")), 300.0, 0.05, "reset_session restores 300 snow")

	_tree.root.remove_child(game)
	game.free()
