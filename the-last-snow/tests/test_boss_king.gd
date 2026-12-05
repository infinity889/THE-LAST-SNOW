extends RefCounted

const GameConfigScript := preload("res://scripts/data/game_config.gd")
const SnowGridScript := preload("res://scripts/snow/snow_grid.gd")
const CastleBaseScript := preload("res://scripts/world/base.gd")
const GameManagerScript := preload("res://scripts/core/game_manager.gd")
const BuildSlotScript := preload("res://scripts/world/build_slot.gd")
const SnowWallScene := preload("res://scenes/snow/snow_wall.tscn")
const DamageableScript := preload("res://scripts/core/damageable.gd")

var _tree: SceneTree


func set_tree(tree: SceneTree) -> void:
	_tree = tree


func test_01_boss_sword_blocked_until_stunned_and_snowball_mass_threshold(t: RefCounted) -> void:
	var boss_scene: PackedScene = load("res://scenes/enemies/mouse_king.tscn")
	t.assert_not_null(boss_scene, "mouse_king.tscn must exist")
	if boss_scene == null:
		return

	var cfg: Resource = GameConfigScript.new()
	var grid: Node3D = SnowGridScript.new()
	grid.call("configure", cfg)
	var base: Node3D = CastleBaseScript.new()
	var gm: Node = GameManagerScript.new()
	gm.call("transition_to", GameManagerScript.State.BOSS_FIGHT)

	var boss: Node3D = boss_scene.instantiate()
	boss.position = Vector3(0.0, 0.0, 6.5)

	var holder := Node3D.new()
	holder.add_child(grid)
	holder.add_child(base)
	holder.add_child(gm)
	holder.add_child(boss)
	_tree.root.add_child(holder)

	boss.call("setup", grid, base, gm, cfg)
	boss.call("begin_fight")

	var states: Dictionary = boss.get_script().get("BossState")
	t.assert_true(DamageableScript.is_damageable(boss), "Mouse King implements Damageable")
	t.assert_eq(int(boss.get("remaining_crowns")), 7, "starts with 7 crowns")

	# Sword cannot damage unstunned King
	t.assert_false(bool(boss.call("apply_sword_hit", 1.0)), "sword blocked while not stunned")
	t.assert_eq(int(boss.get("remaining_crowns")), 7, "still 7 crowns")

	# Small snowball (< 20 mass) does NOT stun King
	boss.call("apply_snowball_hit", 22.0, Vector3.BACK, 15.0, 101)
	t.assert_ne(int(boss.get("state")), states["STUNNED"], "15 mass snowball does not stun King")

	# Snowball >= 20 mass stuns King!
	boss.call("apply_snowball_hit", 38.0, Vector3.BACK, 25.0, 102)
	t.assert_eq(int(boss.get("state")), states["STUNNED"], "25 mass snowball stuns King")

	_tree.root.remove_child(holder)
	holder.free()


func test_02_boss_seven_crowns_three_cycles_recovering_exit_and_summon(t: RefCounted) -> void:
	var boss_scene: PackedScene = load("res://scenes/enemies/mouse_king.tscn")
	if boss_scene == null:
		t.assert_true(false, "mouse_king.tscn required")
		return

	var cfg: Resource = GameConfigScript.new()
	var grid: Node3D = SnowGridScript.new()
	grid.call("configure", cfg)
	var base: Node3D = CastleBaseScript.new()
	var gm: Node = GameManagerScript.new()
	gm.call("transition_to", GameManagerScript.State.BOSS_FIGHT)

	var boss: Node3D = boss_scene.instantiate()
	boss.position = Vector3(0.0, 0.0, 6.5)

	var holder := Node3D.new()
	holder.add_child(grid)
	holder.add_child(base)
	holder.add_child(gm)
	holder.add_child(boss)
	_tree.root.add_child(holder)

	boss.call("setup", grid, base, gm, cfg)
	boss.call("begin_fight")

	var states: Dictionary = boss.get_script().get("BossState")
	var crown_history: Array[int] = []
	var summon_total := [0]
	var defeated_count := [0]
	boss.connect("crowns_changed", func(rem: int, _dropped: int) -> void: crown_history.append(rem))
	boss.connect("summon_requested", func(cnt: int) -> void: summon_total[0] += cnt)
	boss.connect("defeated", func() -> void: defeated_count[0] += 1)

	# Cycle 1: stun -> sword -> drops 3 (remaining 4), enters RECOVERING + requests Phase 2 minions
	boss.call("apply_snowball_hit", 30.0, Vector3.BACK, 22.0, 201)
	t.assert_true(bool(boss.call("apply_sword_hit", 1.0)), "cycle 1 sword hit succeeds")
	t.assert_eq(int(boss.get("remaining_crowns")), 4, "4 crowns left after cycle 1")
	t.assert_eq(int(boss.get("state")), states["RECOVERING"], "enters RECOVERING after hit")
	t.assert_true(summon_total[0] >= 3, "Phase 2 requests minion summon")

	# Invulnerable during RECOVERING
	t.assert_false(bool(boss.call("apply_sword_hit", 1.0)), "sword blocked during RECOVERING")

	# Advance 1.4s -> guaranteed exit from RECOVERING (never stuck!)
	for _i in range(14):
		boss.call("step_boss", 0.1)
	t.assert_ne(int(boss.get("state")), states["RECOVERING"], "exits RECOVERING cleanly")

	# Cycle 2: stun -> sword -> drops 2 (remaining 2)
	boss.call("apply_snowball_hit", 30.0, Vector3.BACK, 22.0, 202)
	t.assert_true(bool(boss.call("apply_sword_hit", 1.0)), "cycle 2 sword hit succeeds")
	t.assert_eq(int(boss.get("remaining_crowns")), 2, "2 crowns left after cycle 2")
	for _i in range(14):
		boss.call("step_boss", 0.1)

	# Cycle 3: stun -> sword -> drops final 2 (remaining 0) -> DEFEATED!
	boss.call("apply_snowball_hit", 30.0, Vector3.BACK, 22.0, 203)
	t.assert_true(bool(boss.call("apply_sword_hit", 1.0)), "cycle 3 sword hit succeeds")
	t.assert_eq(int(boss.get("remaining_crowns")), 0, "0 crowns left after cycle 3")
	t.assert_eq(int(boss.get("state")), states["DEFEATED"], "King enters DEFEATED")
	t.assert_eq(defeated_count[0], 1, "defeated emitted exactly once")
	t.assert_eq(crown_history, [4, 2, 0], "crowns dropped in [3, 2, 2] steps")

	_tree.root.remove_child(holder)
	holder.free()


func test_03_boss_ice_charge_wall_stun_combo_and_base_charge_damage(t: RefCounted) -> void:
	var boss_scene: PackedScene = load("res://scenes/enemies/mouse_king.tscn")
	if boss_scene == null:
		t.assert_true(false, "mouse_king.tscn required")
		return

	var cfg: Resource = GameConfigScript.new()
	var grid: Node3D = SnowGridScript.new()
	grid.call("configure", cfg)
	grid.call("set_ice_patch", Vector3(0.0, 0.0, 4.8), 1.3, 15.0)

	var base: Node3D = CastleBaseScript.new()
	base.position = Vector3(0.0, 0.0, 0.0)
	var gm: Node = GameManagerScript.new()
	gm.call("transition_to", GameManagerScript.State.BOSS_FIGHT)

	var slot: Node3D = BuildSlotScript.new()
	slot.position = Vector3(0.0, 0.0, 3.0)
	var wall: StaticBody3D = SnowWallScene.instantiate()
	wall.position = slot.position
	wall.call("setup", grid, slot, cfg)
	slot.call("occupy", wall)

	var boss: Node3D = boss_scene.instantiate()
	boss.position = Vector3(0.0, 0.0, 6.2)

	var holder := Node3D.new()
	holder.add_child(grid)
	holder.add_child(base)
	holder.add_child(gm)
	holder.add_child(slot)
	holder.add_child(wall)
	holder.add_child(boss)
	_tree.root.add_child(holder)

	boss.call("setup", grid, base, gm, cfg)
	boss.call("begin_fight")

	var states: Dictionary = boss.get_script().get("BossState")
	var stunned_by_ice_wall := false
	for _i in range(45):
		boss.call("step_boss", 0.1)
		if int(boss.get("state")) == states["STUNNED"]:
			stunned_by_ice_wall = true
			break
	t.assert_true(stunned_by_ice_wall, "King charging across ICE into SnowWall gets STUNNED without snowball")

	# Remove wall & ice -> verify unobstructed charge reaches CastleBase and deals damage!
	wall.call("take_damage", 999.0)
	grid.call("melt_snow", Vector3(0.0, 0.0, 4.8), 2.0, 100.0)
	boss.position = Vector3(0.0, 0.0, 5.2)
	for _i in range(60):
		boss.call("step_boss", 0.1)
		if float(base.get("current_hp")) < 100.0:
			break
	t.assert_true(float(base.get("current_hp")) <= 88.0, "unobstructed King charge deals >= 12 dmg to CastleBase")

	_tree.root.remove_child(holder)
	holder.free()


func test_04_boss_encounter_intro_slipper_sword_victory_and_clean_reset(t: RefCounted) -> void:
	var game_packed: PackedScene = load("res://scenes/game.tscn")
	var game: Node3D = game_packed.instantiate()
	_tree.root.add_child(game)

	var gm: Node = game.get_node("GameManager")
	var player: Node3D = game.get_node("Player/Nutcracker")
	var enemies_root: Node = game.get_node("Enemies")
	var encounter: Node = game.get_node_or_null("BossEncounter")

	t.assert_not_null(encounter, "BossEncounter node must exist in game.tscn")
	if encounter == null:
		_tree.root.remove_child(game)
		game.free()
		return

	var crowns_signals: Array[int] = []
	var finish_events: Array[Array] = []
	gm.connect("boss_crowns_changed", func(rem: int) -> void: crowns_signals.append(rem))
	gm.connect("game_finished", func(won: bool, reason: StringName) -> void: finish_events.append([won, reason]))

	# Entering BOSS_INTRO spawns Mouse King and starts Marie's slipper intro
	gm.call("transition_to", GameManagerScript.State.BOSS_INTRO)
	var boss: Node3D = encounter.call("get_active_boss")
	t.assert_not_null(boss, "Mouse King spawned on BOSS_INTRO")
	t.assert_false(bool(player.get("sword_unlocked")), "sword still locked until slipper lands")

	# Step 2.6s -> Marie's slipper finishes, sword unlocks, state enters BOSS_FIGHT!
	encounter.call("step_intro", 2.6)
	t.assert_true(bool(player.get("sword_unlocked")), "sword unlocked after Marie's slipper intro")
	t.assert_eq(gm.get("current_state"), GameManagerScript.State.BOSS_FIGHT, "entered BOSS_FIGHT")

	# Run all 3 stun+sword cycles -> Phase 2 spawns minions, final hit scatters them & triggers VICTORY!
	for cycle_id in [301, 302, 303]:
		boss.call("apply_snowball_hit", 35.0, Vector3.BACK, 25.0, cycle_id)
		boss.call("apply_sword_hit", 1.0)
		for _i in range(14):
			boss.call("step_boss", 0.1)

	t.assert_eq(crowns_signals, [7, 4, 2, 0], "GameManager received 7 -> 4 -> 2 -> 0 crowns")
	t.assert_eq(finish_events.size(), 1, "game_finished emitted once")
	if finish_events.size() == 1:
		t.assert_eq(finish_events[0][0], true, "Boss defeat is VICTORY")
		t.assert_eq(finish_events[0][1], &"boss_defeated", "reason is boss_defeated")

	# Remaining summoned mice must be cleared/fled automatically (GDD §12)
	var remaining_mice := 0
	for child in enemies_root.get_children():
		if is_instance_valid(child) and child.is_in_group(&"enemies"):
			remaining_mice += 1
	t.assert_eq(remaining_mice, 0, "remaining summoned mice scatter immediately on King defeat")

	# reset_session cleans up boss, dropped crowns, and locks sword
	gm.call("reset_session")
	t.assert_eq(encounter.call("get_active_boss"), null, "reset_session clears active boss")
	t.assert_false(bool(player.get("sword_unlocked")), "reset_session locks sword")

	_tree.root.remove_child(game)
	game.free()


func test_05_mouse_king_uses_rat_king_animated_model_and_animations(t: RefCounted) -> void:
	var boss_scene: PackedScene = load("res://scenes/enemies/mouse_king.tscn")
	t.assert_not_null(boss_scene, "mouse_king.tscn loads")
	if boss_scene == null:
		return

	var boss: Node3D = boss_scene.instantiate()
	_tree.root.add_child(boss)

	var model: Node = boss.get_node_or_null("Visuals/RatKingModel")
	t.assert_not_null(model, "mouse_king.tscn contains Visuals/RatKingModel")
	var anims: PackedStringArray = boss.call("get_available_animations")
	t.assert_true(anims.has("Walk"), "MouseKing has Walk animation")
	t.assert_true(anims.has("Ram"), "MouseKing has Ram animation")
	t.assert_true(anims.has("SwordSlash"), "MouseKing has SwordSlash animation")
	t.assert_true(anims.has("RageRoar"), "MouseKing has RageRoar animation")

	_tree.root.remove_child(boss)
	boss.free()
