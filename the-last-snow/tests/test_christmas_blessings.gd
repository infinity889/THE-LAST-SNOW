extends RefCounted

const ParlorScene := preload("res://scenes/levels/christmas_parlor.tscn")
const ParlorGameManagerScript := preload("res://scripts/gameplay/parlor_game_manager.gd")
const GiftDefinitionScript := preload("res://scripts/gifts/gift_definition.gd")
const PlayerBuffControllerScript := preload("res://scripts/gifts/player_buff_controller.gd")
const ChristmasGiftScript := preload("res://scripts/gifts/christmas_gift.gd")
const ChristmasGiftManagerScript := preload("res://scripts/gifts/christmas_gift_manager.gd")
const FPViewModelScript := preload("res://scripts/player/fp_viewmodel_controller.gd")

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


func after_each() -> void:
	if _tree != null and _tree.paused:
		_tree.paused = false
	if _parlor != null and is_instance_valid(_parlor):
		if _parlor.is_inside_tree():
			_tree.root.remove_child(_parlor)
		_parlor.free()
	_parlor = null
	_gm = null


func test_01_definitions_weights_and_scripted_wave_gift_pools(t: RefCounted) -> void:
	t.assert_eq(
		ProjectSettings.get_setting("rendering/renderer/rendering_method", ""),
		"gl_compatibility",
		"Compatibility renderer must remain active"
	)

	var gmgr := _gm.gift_manager
	t.assert_not_null(gmgr, "ChristmasGiftManager initialized")
	t.assert_not_null(_gm.buff_controller, "PlayerBuffController initialized")
	t.assert_approx(gmgr.gift_spawn_interval, 10.0, 0.01, "Default spawn interval is 10.0s")
	t.assert_approx(gmgr.gift_lifetime, 20.0, 0.01, "Default gift lifetime is 20.0s")
	t.assert_eq(gmgr.max_active_gifts, 1, "Default max_active_gifts is 1")

	var blue := gmgr.get_definition_by_type(GiftDefinitionScript.GiftType.BLUE_WINTER_RUSH)
	var red := gmgr.get_definition_by_type(GiftDefinitionScript.GiftType.RED_ENDLESS_BLIZZARD)
	var gold := gmgr.get_definition_by_type(GiftDefinitionScript.GiftType.GOLDEN_CHRISTMAS_MIRACLE)
	t.assert_not_null(blue, "Blue gift definition loaded")
	t.assert_not_null(red, "Red gift definition loaded")
	t.assert_not_null(gold, "Golden gift definition loaded")

	t.assert_eq(blue.display_name_ru, "Ледяной каток", "Blue Russian name")
	t.assert_eq(red.display_name_ru, "Бесконечная метель", "Red Russian name")
	t.assert_eq(gold.display_name_ru, "Рождественское чудо", "Golden Russian name")
	t.assert_approx(blue.spawn_weight, 65.0, 0.01, "Blue weight = 65")
	t.assert_approx(red.spawn_weight, 30.0, 0.01, "Red weight = 30")
	t.assert_approx(gold.spawn_weight, 5.0, 0.01, "Golden weight = 5")
	t.assert_approx(blue.duration, 5.0, 0.01, "Blue duration = 5s")
	t.assert_approx(blue.effect_strength, 1.0, 0.001, "Blue strength = 1.0 (map ice, no speed boost)")
	t.assert_approx(red.duration, 10.0, 0.01, "Red duration = 10s")
	t.assert_true(gold.is_instant, "Golden gift is instant event")
	t.assert_eq(red.min_wave, 1, "Red gift min_wave = 1")
	t.assert_eq(blue.min_wave, 2, "Blue gift min_wave = 2")
	t.assert_eq(gold.min_wave, 3, "Golden gift min_wave = 3")
	t.assert_eq(gold.max_spawns_per_run, -1, "Golden gift has no per-run spawn cap")
	t.assert_ne(blue.box_size, red.box_size, "Blue and Red have distinct box silhouettes")
	t.assert_ne(red.box_size, gold.box_size, "Red and Golden have distinct box silhouettes")
	t.assert_ne(blue.hud_icon_symbol, red.hud_icon_symbol, "Blue and Red have distinct HUD icons")
	t.assert_ne(red.hud_icon_symbol, gold.hud_icon_symbol, "Red and Golden have distinct HUD icons")

	# Wave 1 scripted pool: ONLY Red gifts (100% Red, 0% Blue, 0% Golden)
	gmgr.set_random_seed(20261224)
	var w1_blue := 0
	var w1_red := 0
	var w1_gold := 0
	for _i in range(200):
		var d := gmgr.roll_gift_definition(1)
		if d.gift_type == GiftDefinitionScript.GiftType.BLUE_WINTER_RUSH:
			w1_blue += 1
		elif d.gift_type == GiftDefinitionScript.GiftType.RED_ENDLESS_BLIZZARD:
			w1_red += 1
		else:
			w1_gold += 1
	t.assert_eq(w1_red, 200, "Wave 1 spawns ONLY Red gifts")
	t.assert_eq(w1_blue, 0, "Blue gift NEVER rolls during Wave 1")
	t.assert_eq(w1_gold, 0, "Golden gift NEVER rolls during Wave 1")

	# Wave 2 scripted pool: Blue (~68.4%) and Red (~31.6%), 0% Golden
	gmgr.set_random_seed(20261225)
	var w2_blue := 0
	var w2_red := 0
	var w2_gold := 0
	for _i in range(600):
		var d := gmgr.roll_gift_definition(2)
		if d.gift_type == GiftDefinitionScript.GiftType.BLUE_WINTER_RUSH:
			w2_blue += 1
		elif d.gift_type == GiftDefinitionScript.GiftType.RED_ENDLESS_BLIZZARD:
			w2_red += 1
		else:
			w2_gold += 1
	t.assert_eq(w2_gold, 0, "Golden gift NEVER rolls during Wave 2")
	var w2_blue_ratio := float(w2_blue) / 600.0
	t.assert_true(w2_blue_ratio > 0.60 and w2_blue_ratio < 0.76, "Wave 2 normalized Blue ratio ~68.4%% (got %.3f)" % w2_blue_ratio)
	t.assert_true(w2_red > 120, "Wave 2 includes Red gifts (got %d)" % w2_red)

	# Wave 3 scripted pool: ONLY Golden gifts (100% Golden, repeatable without per-run cap)
	gmgr.set_random_seed(20261226)
	var w3_blue := 0
	var w3_red := 0
	var w3_gold := 0
	for _i in range(200):
		var d := gmgr.roll_gift_definition(3)
		if d.gift_type == GiftDefinitionScript.GiftType.BLUE_WINTER_RUSH:
			w3_blue += 1
		elif d.gift_type == GiftDefinitionScript.GiftType.RED_ENDLESS_BLIZZARD:
			w3_red += 1
		else:
			w3_gold += 1
	t.assert_eq(w3_gold, 200, "Wave 3 spawns ONLY Golden gifts")
	t.assert_eq(w3_blue, 0, "Blue gift NEVER rolls during Wave 3")
	t.assert_eq(w3_red, 0, "Red gift NEVER rolls during Wave 3")

	# Spawning a golden gift does NOT prevent subsequent golden gifts from spawning
	_gm.skip_tutorial()
	var g := gmgr.spawn_gift_of_type(GiftDefinitionScript.GiftType.GOLDEN_CHRISTMAS_MIRACLE)
	t.assert_not_null(g, "First Golden gift spawned")
	t.assert_true(gmgr.golden_gift_spawned_this_run, "golden_gift_spawned_this_run tracks golden spawn")
	# Expire without collecting
	g.step_gift(2.0) # Land
	g.step_gift(21.0) # Expire
	var after_gold := 0
	for _i in range(100):
		var d := gmgr.roll_gift_definition(3)
		if d.gift_type == GiftDefinitionScript.GiftType.GOLDEN_CHRISTMAS_MIRACLE:
			after_gold += 1
	t.assert_eq(after_gold, 100, "Wave 3 continues rolling Golden gifts repeatedly after previous golden spawn")

	# Boss Battle (Stage 4) pool: all 3 types (~65% Blue, ~30% Red, ~5% Golden), even after prior golden spawn
	gmgr.set_random_seed(20261227)
	var boss_blue := 0
	var boss_red := 0
	var boss_gold := 0
	for _i in range(2000):
		var d := gmgr.roll_gift_definition(4)
		if d.gift_type == GiftDefinitionScript.GiftType.BLUE_WINTER_RUSH:
			boss_blue += 1
		elif d.gift_type == GiftDefinitionScript.GiftType.RED_ENDLESS_BLIZZARD:
			boss_red += 1
		else:
			boss_gold += 1
	var boss_gold_ratio := float(boss_gold) / 2000.0
	t.assert_true(boss_blue > 1150, "Boss Battle includes Blue gifts (~65%%, got %d)" % boss_blue)
	t.assert_true(boss_red > 480, "Boss Battle includes Red gifts (~30%%, got %d)" % boss_red)
	t.assert_true(boss_gold_ratio > 0.03 and boss_gold_ratio < 0.075, "Boss Battle Golden ratio ~5%% (got %.3f)" % boss_gold_ratio)

	# Resetting clears spawn tracking
	gmgr.reset_all()
	t.assert_false(gmgr.golden_gift_spawned_this_run, "reset_all clears golden_gift_spawned_this_run")


func test_02_spawn_timer_10s_combat_only_wave_preservation_and_tree_activation(t: RefCounted) -> void:
	var gmgr := _gm.gift_manager
	gmgr.set_random_seed(101)

	# During TUTORIAL, gift timer must NOT tick down
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.TUTORIAL, "Starts in TUTORIAL")
	gmgr.step_gift_manager(10.0)
	t.assert_approx(gmgr.time_until_next_gift, 10.0, 0.01, "Gift timer frozen during TUTORIAL")
	t.assert_eq(gmgr.total_gifts_spawned, 0, "No gifts spawn during TUTORIAL")

	# Start Wave 1: timer ticks down during active combat
	_gm.skip_tutorial()
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.WAVE_1, "Entered WAVE_1")

	var base_tree_energy: float = _gm.parlor.christmas_ambient_light.light_energy
	var activation_started := [false]
	gmgr.tree_activation_started.connect(func() -> void: activation_started[0] = true)

	# Step to 8.0s elapsed (2.0s remaining): not yet in anticipation
	gmgr.step_gift_manager(8.0)
	t.assert_approx(gmgr.time_until_next_gift, 2.0, 0.02, "2.0s remaining after 8.0s of Wave 1 combat")
	t.assert_eq(gmgr.total_gifts_spawned, 0, "No gift spawned before 10.0s")

	# Step 1.3s -> 0.7s remaining: Stage 1 Anticipation active!
	gmgr.step_gift_manager(1.3)
	t.assert_true(activation_started[0], "Tree activation anticipation fired ~1.2s before release")
	t.assert_eq(gmgr.tree_stage, ChristmasGiftManagerScript.TreeMagicStage.ANTICIPATION, "Tree in ANTICIPATION stage")
	t.assert_true(_gm.parlor._tree_gift_charge_boost > 0.2, "Tree lighting intensified during anticipation")

	# Step 0.75s -> hits 10.0s mark: Stage 2 Release!
	gmgr.step_gift_manager(0.75)
	t.assert_eq(gmgr.total_gifts_spawned, 1, "First gift spawned exactly at 10.0s of Wave 1 combat")
	t.assert_not_null(gmgr.active_gift, "Active gift reference stored")
	t.assert_eq(gmgr.active_gift.get_gift_type(), GiftDefinitionScript.GiftType.RED_ENDLESS_BLIZZARD, "Wave 1 spawns Red gift")
	t.assert_eq(gmgr.tree_stage, ChristmasGiftManagerScript.TreeMagicStage.RELEASE_RECOVERY, "Tree entered RELEASE_RECOVERY stage")

	# Max active gifts = 1 strictly respected
	var second_attempt := gmgr.spawn_gift_of_type(GiftDefinitionScript.GiftType.BLUE_WINTER_RUSH)
	t.assert_eq(second_attempt, null, "max_active_gifts = 1 prevents spawning a second simultaneous gift")

	# Step 1.0s -> Stage 3 Recovery completes and restores original tree lighting cleanly!
	gmgr.step_gift_manager(1.0)
	t.assert_eq(gmgr.tree_stage, ChristmasGiftManagerScript.TreeMagicStage.IDLE, "Tree returned to IDLE after recovery")
	t.assert_approx(_gm.parlor._tree_gift_charge_boost, 0.0, 0.001, "Tree charge boost fully restored to 0")
	t.assert_approx(_gm.parlor._tree_gift_flash_boost, 0.0, 0.001, "Tree flash boost fully restored to 0")
	t.assert_approx(_gm.parlor.christmas_ambient_light.light_energy, base_tree_energy, 0.15, "Original tree light energy preserved")

	# Collect active gift, advance timer until 8.0s remaining, then end Wave 1 -> Preparation 1!
	gmgr.active_gift.step_gift(2.0) # Land
	t.assert_true(gmgr.active_gift.try_collect_by(_gm.player), "Player collects gift")
	gmgr.time_until_next_gift = 8.0
	_gm._start_preparation(ParlorGameManagerScript.GameState.PREPARATION_1, 20.0)
	gmgr.step_gift_manager(12.0)
	t.assert_approx(gmgr.time_until_next_gift, 8.0, 0.01, "Gift countdown frozen at 8.0s during PREPARATION_1")

	# Resume Wave 2 -> countdown resumes from 8.0s (NOT reset to 10.0s!)
	_gm.skip_preparation()
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.WAVE_2, "Entered WAVE_2")
	gmgr.step_gift_manager(8.1)
	t.assert_eq(gmgr.total_gifts_spawned, 2, "Second gift spawned 8.0s into Wave 2 using preserved timer")
	t.assert_ne(gmgr.active_gift.get_gift_type(), GiftDefinitionScript.GiftType.GOLDEN_CHRISTMAS_MIRACLE, "Wave 2 gift is Blue or Red (never Golden)")

	# Advance to Wave 3 -> spawns Golden gift
	gmgr.active_gift.step_gift(2.0)
	gmgr.active_gift.try_collect_by(_gm.player)
	_gm.start_wave(3)
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.WAVE_3, "Entered WAVE_3")
	gmgr.step_gift_manager(10.1)
	t.assert_eq(gmgr.total_gifts_spawned, 3, "Third gift spawned in Wave 3")
	t.assert_eq(gmgr.active_gift.get_gift_type(), GiftDefinitionScript.GiftType.GOLDEN_CHRISTMAS_MIRACLE, "Wave 3 spawns Golden gift")


func test_03_landing_validation_flight_pre_touchdown_redirect_idle_and_expiration(t: RefCounted) -> void:
	var gmgr := _gm.gift_manager
	_gm.skip_tutorial()

	# Verify every single configured landing marker is valid & accessible
	t.assert_true(gmgr.landing_positions.size() >= 12, "At least 12 landing markers configured (%d)" % gmgr.landing_positions.size())
	for i in range(gmgr.landing_positions.size()):
		var p: Vector3 = gmgr.landing_positions[i]
		t.assert_true(
			gmgr.is_landing_position_valid(p, false, false),
			"Landing marker #%d at %s is valid and clear of furniture/walls" % [i, str(p)]
		)

	# Verify invalid spots (castle center, tree base, fireplace, snow wall) are rejected
	t.assert_false(gmgr.is_landing_position_valid(Vector3(0.0, 0.0, 0.0), false, false), "Castle interior rejected")
	t.assert_false(gmgr.is_landing_position_valid(Vector3(-14.0, 0.0, 10.6), false, false), "Tree base rejected")
	t.assert_false(gmgr.is_landing_position_valid(Vector3(15.5, 0.0, 4.6), false, false), "Fireplace interior rejected")
	t.assert_false(gmgr.is_landing_position_valid(Vector3(0.0, 0.0, 4.45), false, false), "Intact South snow wall rejected")
	t.assert_false(gmgr.is_landing_position_valid(Vector3(20.0, 0.0, 0.0), false, false), "Outside room rejected")

	# Spawn a gift toward a target, verify flight arc & disabled pickup during flight
	var target_pos := Vector3(7.0, 0.0, -2.8)
	_gm.player.place_at(Vector3(-6.0, 0.0, 4.0))
	var gift := gmgr.spawn_gift_of_type(GiftDefinitionScript.GiftType.BLUE_WINTER_RUSH, target_pos)
	t.assert_not_null(gift, "Blue gift spawned")
	t.assert_eq(gift.state, ChristmasGiftScript.GiftState.FLYING, "Gift starts in FLYING state")
	t.assert_true(gift.flight_duration >= 0.8 and gift.flight_duration <= 1.3, "Flight duration within 0.8-1.3s (%.2f)" % gift.flight_duration)
	t.assert_false(gift.is_pickup_enabled(), "Pickup Area3D strictly disabled while flying")
	t.assert_false(gift.try_collect_by(_gm.player), "Cannot collect gift during flight")

	# Advance to midpoint of flight -> gift rises along parabolic arc
	gift.step_gift(gift.flight_duration * 0.5)
	t.assert_true(gift.global_position.y > 1.8, "Gift arcs through the air during flight (y=%.2f)" % gift.global_position.y)

	# Edge case 10: Move an enemy onto the target spot mid-flight -> pre-touchdown re-validation redirects landing!
	var blocker := _gm.spawn_mouse_soldier("RouteB", false, target_pos, false)
	t.assert_not_null(blocker, "Spawned blocking mouse on landing spot")
	gift.step_gift(gift.flight_duration * 0.65)
	t.assert_eq(gift.state, ChristmasGiftScript.GiftState.LANDED, "Gift landed cleanly")
	t.assert_true(gift.is_pickup_enabled(), "Pickup enabled after landing")
	var dist_from_enemy := Vector2(gift.global_position.x - target_pos.x, gift.global_position.z - target_pos.z).length()
	t.assert_true(dist_from_enemy > 0.8, "Pre-touchdown re-validation shifted landing clear of blocking enemy (dist=%.2f)" % dist_from_enemy)
	t.assert_approx(gift.lifetime_remaining, 20.0, 0.05, "20-second lifetime starts upon landing")

	# Enemies must NEVER collect gifts
	t.assert_false(gift.try_collect_by(blocker), "Enemy cannot collect gift")

	# Step 16s -> enters final-5s expiration warning window
	gift.step_gift(16.0)
	t.assert_true(gift.is_in_expiration_warning(), "Gift enters final-5s expiration warning")
	t.assert_eq(gift.state, ChristmasGiftScript.GiftState.LANDED, "Still collectible at 4s remaining")

	# Step 4.2s -> expires atomically; subsequent pickup attempt fails cleanly (edge case 11)
	gift.step_gift(4.2)
	t.assert_eq(gift.state, ChristmasGiftScript.GiftState.EXPIRED, "Gift expired after 20s")
	t.assert_false(gift.is_pickup_enabled(), "Pickup disabled immediately upon expiration")
	t.assert_false(gift.try_collect_by(_gm.player), "Expired gift cannot be collected")
	t.assert_eq(gmgr.active_gift, null, "Manager active_gift cleared upon expiration")


func test_04_blue_gift_winter_rush_speed_modifiers_coexistence_and_refresh(t: RefCounted) -> void:
	_gm.skip_tutorial()
	var player := _gm.player
	var sb := player.get_snowball_controller()
	var bc := _gm.buff_controller
	var sg := _gm.snow_grid
	var base_spd := player.base_move_speed

	# 0 snowballs baseline, no ice on floor
	sb.set_snowballs_for_test(0, 8.0)
	t.assert_approx(player.get_current_move_speed(), base_spd, 0.001, "Baseline speed with 0 snowballs")
	t.assert_false(sg.is_map_ice_active(), "Map ice inactive before Blue gift")

	# Spawn ordinary mice (Soldier + Archer) to verify they slip & fall on the 5s ice
	var soldier := _gm.spawn_mouse_soldier("RouteA", false, Vector3(-6.0, 0.0, -5.0))
	var archer := _gm.spawn_mouse_archer("RouteB", false, Vector3(6.0, 0.0, -5.0))
	t.assert_false(soldier.is_slipped_on_ice(), "Soldier upright before ice")
	t.assert_false(archer.is_slipped_on_ice(), "Archer upright before ice")

	# Collect Blue gift -> 5.0s map-wide Ice Rink (no player speed boost!)
	var g := _gm.gift_manager.spawn_gift_of_type(GiftDefinitionScript.GiftType.BLUE_WINTER_RUSH, Vector3(-5.2, 0.0, 7.6))
	g.step_gift(2.0)
	player.place_at(g.global_position)
	g.try_collect_by(player)
	t.assert_true(bc.has_buff(PlayerBuffControllerScript.BuffType.WINTER_RUSH), "Ice Rink buff active")
	t.assert_true(bc.has_map_ice(), "PlayerBuffController reports map ice active")
	t.assert_true(sg.is_map_ice_active(), "SnowGridSystem activates map-wide ice")
	t.assert_approx(bc.get_remaining_duration(PlayerBuffControllerScript.BuffType.WINTER_RUSH), 5.0, 0.05, "Blue Ice Rink duration = 5s")
	t.assert_approx(player.get_current_move_speed(), base_spd, 0.001, "Blue gift no longer boosts player move speed")

	# Ordinary mice immediately slip & topple onto the ice
	for _i in range(15):
		soldier.step_ai(0.05)
		archer.step_ai(0.05)
	t.assert_true(soldier.is_slipped_on_ice(), "Ordinary Mouse Soldier slips and falls on map ice")
	t.assert_true(archer.is_slipped_on_ice(), "Ordinary Mouse Archer slips and falls on map ice")
	t.assert_true(absf(soldier._visual_root.rotation.z) > 0.9, "Fallen Mouse Soldier visibly tilted onto side")
	t.assert_true(absf(archer._visual_root.rotation.z) > 0.9, "Fallen Mouse Archer visibly tilted onto side")

	# Rat King boss stays upright (only ordinary mice fall)
	var boss := _gm.spawn_rat_king("RouteC", false)
	boss.start_battle_after_intro()
	boss.step_ai(0.1)
	t.assert_eq(boss.state, RatKingController.BossState.APPROACH, "Rat King boss does NOT fall on ice")
	boss.queue_free()

	# Repeated blue gift pickup refreshes duration cleanly to 5.0s
	bc.step_buffs(2.0)
	t.assert_approx(bc.get_remaining_duration(PlayerBuffControllerScript.BuffType.WINTER_RUSH), 3.0, 0.05, "2s elapsed -> 3s remaining")
	bc.activate_buff(PlayerBuffControllerScript.BuffType.WINTER_RUSH, 5.0, 1.0)
	t.assert_approx(bc.get_remaining_duration(PlayerBuffControllerScript.BuffType.WINTER_RUSH), 5.0, 0.05, "Duplicate Ice Rink refreshed to 5s")

	# Coexistence with Red gift: expiring Blue leaves Red active!
	bc.activate_buff(PlayerBuffControllerScript.BuffType.ENDLESS_BLIZZARD, 10.0, 1.0)
	t.assert_eq(bc.get_active_buff_count(), 2, "Ice Rink and Endless Blizzard coexist simultaneously")
	_gm.step_gameplay_progression(0.05)
	t.assert_eq(_gm.hud.get_visible_buff_card_count(), 2, "HUD shows 2 simultaneous buff cards")

	# Blue expires after 5s -> ice melts & surviving ordinary mice stand back up while Red stays active
	bc.step_buffs(5.1)
	t.assert_false(bc.has_buff(PlayerBuffControllerScript.BuffType.WINTER_RUSH), "Blue Ice Rink expired after 5s")
	t.assert_false(sg.is_map_ice_active(), "SnowGridSystem deactivated map ice on expiration")
	t.assert_true(bc.has_buff(PlayerBuffControllerScript.BuffType.ENDLESS_BLIZZARD), "Red Endless Blizzard still active")

	soldier.step_ai(0.05)
	archer.step_ai(0.05)
	t.assert_false(soldier.is_slipped_on_ice(), "Mouse Soldier recovers upright after ice melts")
	t.assert_false(archer.is_slipped_on_ice(), "Mouse Archer recovers upright after ice melts")
	t.assert_approx(soldier._visual_root.rotation.z, 0.0, 0.01, "Mouse Soldier upright rotation restored")
	t.assert_approx(archer._visual_root.rotation.z, 0.0, 0.01, "Mouse Archer upright rotation restored")


func test_05_red_gift_endless_blizzard_empty_inventory_viewmodel_and_wall_repair_rules(t: RefCounted) -> void:
	_gm.skip_tutorial()
	_gm.set_camera_view_mode(true, false)
	var player := _gm.player
	var sb := player.get_snowball_controller()
	var vm := player.get_fp_viewmodel()
	var bc := _gm.buff_controller

	# Edge case 3: Collect Red gift with EMPTY inventory (0 / 5)
	sb.set_snowballs_for_test(0, 8.0)
	player._step_fp_hands(0.0, 0.03)
	t.assert_eq(vm.get_visible_snowball_count(), 0, "Empty hands before Red gift")

	var g := _gm.gift_manager.spawn_gift_of_type(GiftDefinitionScript.GiftType.RED_ENDLESS_BLIZZARD, Vector3(3.4, 0.0, 8.6))
	g.step_gift(2.0)
	player.place_at(g.global_position)
	g.try_collect_by(player)

	t.assert_true(bc.has_unlimited_throwing_ammo(), "ENDLESS_BLIZZARD active")
	t.assert_approx(bc.get_remaining_duration(PlayerBuffControllerScript.BuffType.ENDLESS_BLIZZARD), 10.0, 0.05, "Red buff lasts 10.0s")
	t.assert_eq(sb.get_snowball_count(), 0, "Real inventory remains 0/5")
	t.assert_eq(_gm.hud._snowball_value_label.text, "∞", "HUD displays unlimited throwing symbol ∞")
	t.assert_eq(_gm.hud._speed_label.text, "Для ремонта: 0/5", "HUD displays actual repair inventory 0/5")

	# FPS ViewModel immediately displays EXACTLY ONE virtual snowball in hand
	player._step_fp_hands(0.0, 0.03)
	t.assert_eq(vm.get_visible_snowball_count(), 1, "FPS ViewModel holds exactly 1 virtual snowball with empty inventory")

	# Throw snowball with empty inventory -> spawns 1 normal projectile, respects normal cooldown, inventory stays 0
	var proj := player.try_launch_snowball(Vector3(0.0, 0.0, -1.0))
	t.assert_not_null(proj, "Throw succeeds during Endless Blizzard with 0/5 inventory")
	t.assert_approx(proj.get_damage(), 20.0, 0.01, "Normal projectile damage unchanged (20)")
	t.assert_approx(proj.launch_speed, 19.5, 0.01, "Normal projectile speed unchanged (19.5)")
	t.assert_eq(sb.get_snowball_count(), 0, "Real inventory still 0/5 after throw")
	t.assert_eq(player.try_launch_snowball(Vector3(0.0, 0.0, -1.0)), null, "Normal throw cooldown still enforced")
	t.assert_eq(vm.get_state(), FPViewModelScript.ViewModelState.THROW, "ViewModel plays THROW animation")

	# Advance past THROW -> RECOVER -> next virtual snowball reforms cleanly!
	for _i in range(24):
		sb.update_snowball(player.global_position, Vector3.FORWARD, Vector3.ZERO, 0.0, 0.03)
		player._step_fp_hands(0.0, 0.03)
	t.assert_eq(vm.get_visible_snowball_count(), 1, "Next virtual snowball reformed cleanly after RECOVER")

	# Edge cases 5 & 6: Wall repair & restoration MUST require REAL snowballs even during Endless Blizzard!
	var south_wall := _gm.castle_walls.get_wall_by_name("CastleSnowWall_South")
	south_wall.take_damage(40.0)
	player.place_at(south_wall.global_position + Vector3(0.0, 0.0, 1.5), Vector3(0.0, 0.0, -1.0))
	var rep_fail := _gm.castle_walls.try_repair_or_restore(south_wall, player)
	t.assert_false(bool(rep_fail["ok"]), "Wall repair blocked at 0 real snowballs during Endless Blizzard")

	# Give 3 real snowballs -> throw 3 times (inventory stays 3/5), then repair wall (inventory drops 3 -> 2), then destroy & restore wall (2 -> 0)!
	sb.set_snowballs_for_test(3, 8.0)
	_gm._on_player_buffs_changed()
	t.assert_eq(_gm.hud._speed_label.text, "Для ремонта: 3/5", "HUD repair counter shows 3/5")
	for _k in range(3):
		sb._throw_cooldown_timer = 0.0
		var p_k := player.try_launch_snowball(Vector3(0.0, 0.0, -1.0))
		t.assert_not_null(p_k, "Throw #%d succeeds" % _k)
	t.assert_eq(sb.get_snowball_count(), 3, "Inventory remains 3/5 after multiple Endless Blizzard throws")

	_gm.castle_walls._repair_cooldown_timer = 0.0
	var rep_ok := _gm.castle_walls.try_repair_or_restore(south_wall, player)
	t.assert_true(bool(rep_ok["ok"]), "Wall repair succeeds when real snowballs >= 1")
	t.assert_eq(sb.get_snowball_count(), 2, "Wall repair consumed 1 REAL snowball (3 -> 2)")

	south_wall.take_damage(200.0) # Destroy wall
	t.assert_true(south_wall.is_destroyed(), "Wall destroyed")
	_gm.castle_walls._repair_cooldown_timer = 0.0
	var rest_ok := _gm.castle_walls.try_repair_or_restore(south_wall, player)
	t.assert_true(bool(rest_ok["ok"]), "Destroyed wall restoration succeeds with 2 real snowballs")
	t.assert_eq(sb.get_snowball_count(), 0, "Wall restoration consumed 2 REAL snowballs (2 -> 0)")

	# Edge case 4: Red buff expires MID-THROW animation -> committed throw finishes cleanly, returns to EMPTY_IDLE!
	sb._throw_cooldown_timer = 0.0
	var mid_proj := player.try_launch_snowball(Vector3(0.0, 0.0, -1.0))
	t.assert_not_null(mid_proj, "Committed throw started before expiration")
	t.assert_eq(vm.get_state(), FPViewModelScript.ViewModelState.THROW, "In THROW state")
	bc.step_buffs(10.5) # Expire mid-throw!
	t.assert_false(bc.has_unlimited_throwing_ammo(), "Endless Blizzard expired mid-throw")
	t.assert_eq(vm.get_state(), FPViewModelScript.ViewModelState.THROW, "Expiration did NOT abruptly cancel THROW")
	for _i in range(24):
		player._step_fp_hands(0.0, 0.03)
	t.assert_eq(vm.get_state(), FPViewModelScript.ViewModelState.EMPTY_IDLE, "Returned cleanly to EMPTY_IDLE after throw+recover with 0 real snowballs")
	t.assert_eq(vm.get_visible_snowball_count(), 0, "Zero visible snowballs after expiration with 0 real inventory")
	t.assert_eq(_gm.hud._snowball_value_label.text, "0 / 5", "HUD restored normal 0 / 5 display")


func test_06_golden_gift_christmas_miracle_wave_enemies_spawn_queue_and_boss_rules(t: RefCounted) -> void:
	_gm.skip_tutorial()
	var gmgr := _gm.gift_manager
	var wm := _gm.wave_manager

	# Advance Wave 1 so 3 soldiers have spawned while 9 remain in the spawn queue (edge case 15)
	for _i in range(40):
		wm.step_wave(0.25)
		for child in _gm._enemies_container.get_children():
			if is_instance_valid(child) and child.has_method("step_ai"):
				child.call("step_ai", 0.25)
		if wm.currently_alive_enemies >= 3:
			break
	var alive_before := wm.currently_alive_enemies
	var pending_before := wm.remaining_to_spawn
	t.assert_true(alive_before >= 3, "At least 3 soldiers alive before miracle")
	t.assert_true(pending_before > 0, "Remaining enemies still queued in Wave 1")

	# Damage castle & wall slightly to confirm Golden Gift does NOT heal castle/walls/inventory
	_gm.castle_health.take_damage(15.0)
	var north_w := _gm.castle_walls.get_wall_by_name("CastleSnowWall_North")
	north_w.take_damage(30.0)
	_gm.player.get_snowball_controller().set_snowballs_for_test(1, 8.0)

	var gold_def := gmgr.get_definition_by_type(GiftDefinitionScript.GiftType.GOLDEN_CHRISTMAS_MIRACLE)
	var summary := gmgr.apply_gift_effect(gold_def)
	t.assert_eq(int(summary["defeated_ordinary_count"]), alive_before, "Defeated every living ordinary enemy")
	t.assert_eq(wm.currently_alive_enemies, 0, "WaveManager alive count updated to 0")
	t.assert_eq(wm.remaining_to_spawn, pending_before, "Scheduled enemies in spawn queue untouched")
	t.assert_eq(_gm.total_defeated_enemies, alive_before, "Campaign defeat statistics updated accurately")
	t.assert_true(wm.is_wave_active, "Wave remains active while scheduled enemies remain")
	t.assert_approx(_gm.castle_health.current_hp, 85.0, 0.01, "Castle health NOT reset by Golden Gift")
	t.assert_approx(north_w.current_health, 70.0, 0.01, "Snow walls NOT repaired by Golden Gift")
	t.assert_eq(_gm.player.get_snowball_count(), 1, "Player inventory NOT refilled by Golden Gift")

	# Edge case 14: Golden gift defeats FINAL living wave enemy -> completes Wave 1 cleanly!
	for _i in range(300):
		wm.step_wave(0.25)
		for child in _gm._enemies_container.get_children():
			if is_instance_valid(child) and child.has_method("step_ai"):
				child.call("step_ai", 0.25)
		if wm.remaining_to_spawn == 0:
			break
		if wm.currently_alive_enemies >= wm.max_simultaneous_enemies:
			# Defeat one via normal snowball to flush queue
			for child in _gm._enemies_container.get_children():
				if is_instance_valid(child) and child.is_in_group(&"mouse_enemies"):
					child.call("apply_snowball_impact", 60.0, Vector3.FORWARD, 5.0, 8.0, 99000 + _i)
					break
	t.assert_eq(wm.remaining_to_spawn, 0, "All Wave 1 enemies spawned")
	t.assert_true(wm.currently_alive_enemies > 0, "Final living Wave 1 enemies present")
	gmgr.apply_gift_effect(gold_def)
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.PREPARATION_1, "Golden gift defeating final living wave enemy completes Wave 1")
	t.assert_eq(_gm.total_defeated_enemies, 8, "Exact 8 Wave 1 enemies counted once each")

	# Edge cases 16, 17, 18, 19: Boss Battle + reinforcements + phase threshold + multi-crown + non-lethal clamp >= 1 HP!
	_gm.start_boss_intro()
	for _i in range(55):
		_gm.cinematics.step_cinematic(0.1)
		if _gm.current_state == ParlorGameManagerScript.GameState.BOSS_BATTLE:
			break
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.BOSS_BATTLE, "In BOSS_BATTLE")
	var boss := _gm.active_boss
	t.assert_not_null(boss, "Mouse King active")

	# Spawn 2 ordinary boss reinforcements (1 soldier + 1 archer)
	_gm.spawn_mouse_soldier("RouteA", false, Vector3(-6.0, 0.0, -4.0), true)
	_gm.spawn_mouse_archer("RouteB", false, Vector3(6.0, 0.0, -4.0), true)
	t.assert_eq(_gm.get_living_boss_reinforcement_count(), 2, "2 boss reinforcements alive")

	# Set boss right above Phase 2 threshold (165 HP / 220 HP) -> 10% damage (22 HP) drops to 143 HP (crosses Phase 2 at 154 HP!)
	boss.current_hp = 165.0
	var phases_seen: Array[int] = []
	var crowns_lost: Array[int] = []
	boss.phase_changed.connect(func(_p: int, np: int) -> void: phases_seen.append(np))
	boss.crown_lost.connect(func(rem: int) -> void: crowns_lost.append(rem))

	var boss_summary := gmgr.apply_gift_effect(gold_def)
	t.assert_eq(int(boss_summary["defeated_ordinary_count"]), 2, "Boss reinforcements defeated by Christmas Miracle")
	t.assert_eq(_gm.get_living_boss_reinforcement_count(), 0, "Reinforcement registry cleared cleanly")
	t.assert_approx(float(boss_summary["boss_damage_dealt"]), 22.0, 0.01, "Boss took exact 10%% max HP (22 HP)")
	t.assert_approx(boss.current_hp, 143.0, 0.01, "Boss HP reduced 165 -> 143")
	t.assert_eq(boss.get_phase(), 2, "Boss phase transition triggered cleanly to Phase 2")
	t.assert_true(phases_seen.has(2), "phase_changed signal emitted for Phase 2")
	t.assert_true(crowns_lost.size() >= 1, "Crown progression processed cleanly")

	# Multi-crown threshold test (simulate high-ratio call or crossing 2+ crowns): verify single-fire per crown
	boss.current_hp = 99.0
	boss.remaining_crowns = 4
	boss.apply_christmas_miracle_damage(0.32) # -70.4 HP -> 28.6 HP (4 -> 1 crowns = 3 crowns crossed!)
	t.assert_eq(boss.remaining_crowns, 1, "Multi-crown drop computed accurately")
	t.assert_eq(boss.get_phase(), 3, "Crossed cleanly into Phase 3")

	# Lethal clamp test (edge case 19): Boss at 12 HP -> 30 HP miracle damage MUST clamp to 1.0 HP!
	boss.current_hp = 12.0
	var clamped_dmg := boss.apply_christmas_miracle_damage(0.10)
	t.assert_approx(clamped_dmg, 11.0, 0.01, "Clamped damage dealt = 11.0 HP")
	t.assert_approx(boss.current_hp, 1.0, 0.001, "Boss retains at least 1.0 HP (never killed by Golden Gift)")
	t.assert_ne(boss.state, RatKingController.BossState.DEFEATED, "Boss remains alive for player to finish")
	t.assert_eq(boss.remaining_crowns, 1, "Final crown remains intact at 1 HP")


func test_07_state_transitions_pause_prep_boss_intro_victory_defeat_restart_and_no_gift_run(t: RefCounted) -> void:
	_gm.skip_tutorial()
	var gmgr := _gm.gift_manager
	var bc := _gm.buff_controller

	# Edge case 12 & 20-22: Pause during tree charging, gift flight, and active buff freezes all timers
	bc.activate_buff(PlayerBuffControllerScript.BuffType.WINTER_RUSH, 5.0, 1.0)
	gmgr.time_until_next_gift = 0.8
	gmgr.step_gift_manager(0.1) # Enter ANTICIPATION
	t.assert_eq(gmgr.tree_stage, ChristmasGiftManagerScript.TreeMagicStage.ANTICIPATION, "Tree charging before pause")

	_gm.set_paused(true)
	t.assert_true(bc.are_timers_frozen(), "Buff timers frozen while paused")
	bc.step_buffs(2.0)
	t.assert_approx(bc.get_remaining_duration(PlayerBuffControllerScript.BuffType.WINTER_RUSH), 5.0, 0.01, "Buff duration unchanged during pause")
	gmgr.step_gift_manager(5.0)
	t.assert_approx(gmgr.time_until_next_gift, 0.7, 0.02, "Gift spawn timer unchanged during pause")
	_gm.set_paused(false)
	t.assert_false(bc.are_timers_frozen(), "Buff timers unfrozen after resume")

	# Edge case 12: Wave ends while gift is flying -> gift safely removed, timer preserved, buff keeps ticking in prep
	var flying_gift := gmgr.spawn_gift_of_type(GiftDefinitionScript.GiftType.BLUE_WINTER_RUSH)
	t.assert_eq(flying_gift.state, ChristmasGiftScript.GiftState.FLYING, "Gift is flying")
	gmgr.time_until_next_gift = 14.0
	_gm._start_preparation(ParlorGameManagerScript.GameState.PREPARATION_1, 20.0)
	t.assert_eq(gmgr.active_gift, null, "Flying gift safely removed on wave end")
	t.assert_approx(gmgr.time_until_next_gift, 14.0, 0.01, "Countdown preserved at 14.0s during preparation")
	bc.step_buffs(2.0)
	t.assert_approx(bc.get_remaining_duration(PlayerBuffControllerScript.BuffType.WINTER_RUSH), 3.0, 0.05, "Active buff ticks down naturally during preparation")

	# Boss Intro freezes active buffs and resumes them on BOSS_BATTLE
	_gm.start_boss_intro()
	t.assert_true(bc.are_timers_frozen(), "Buff timers frozen during BOSS_INTRO")
	bc.step_buffs(2.0)
	t.assert_approx(bc.get_remaining_duration(PlayerBuffControllerScript.BuffType.WINTER_RUSH), 3.0, 0.05, "Buff timer preserved across BOSS_INTRO")
	for _i in range(55):
		_gm.cinematics.step_cinematic(0.1)
		if _gm.current_state == ParlorGameManagerScript.GameState.BOSS_BATTLE:
			break
	t.assert_false(bc.are_timers_frozen(), "Buff timers resume on BOSS_BATTLE")

	# Edge cases 23 & 24: Restart while buff active & gift flying clears all temporary state
	gmgr.spawn_gift_of_type(GiftDefinitionScript.GiftType.GOLDEN_CHRISTMAS_MIRACLE)
	t.assert_true(gmgr.golden_gift_spawned_this_run, "Golden spawned before restart")
	_gm.restart_game(false)
	t.assert_eq(bc.get_active_buff_count(), 0, "Restart cleared all buffs")
	t.assert_eq(gmgr.active_gift, null, "Restart cleared flying gift")
	t.assert_approx(gmgr.time_until_next_gift, 10.0, 0.01, "Restart reset gift timer to 10.0s")
	t.assert_false(gmgr.golden_gift_spawned_this_run, "Restart reset golden spawn cap")
	t.assert_approx(_gm.parlor._tree_gift_charge_boost, 0.0, 0.001, "Restart restored tree lighting")

	# Edge case 25: Castle destroyed during gift activation cancels everything & restores lighting
	_gm.skip_tutorial()
	gmgr.time_until_next_gift = 0.6
	gmgr.step_gift_manager(0.1)
	bc.activate_buff(PlayerBuffControllerScript.BuffType.ENDLESS_BLIZZARD, 10.0, 1.0)
	_gm.castle_health.take_damage(999.0)
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.DEFEAT, "Castle destroyed -> DEFEAT")
	t.assert_eq(bc.get_active_buff_count(), 0, "DEFEAT cleared active buffs")
	t.assert_eq(gmgr.tree_stage, ChristmasGiftManagerScript.TreeMagicStage.IDLE, "DEFEAT cancelled tree activation")
	t.assert_approx(_gm.parlor._tree_gift_charge_boost, 0.0, 0.001, "DEFEAT restored tree lighting")

	# Separate full campaign run WITHOUT collecting ANY gifts -> game remains 100% beatable!
	_gm.restart_game(false)
	_gm.skip_tutorial()
	for wave_n: int in [1, 2, 3]:
		var wm := _gm.wave_manager
		var pid: int = wave_n * 10000
		for _step in range(600):
			wm.step_wave(0.25)
			gmgr.step_gift_manager(0.25)
			if gmgr.active_gift != null and is_instance_valid(gmgr.active_gift):
				gmgr.active_gift.step_gift(0.25)
			for child in _gm._enemies_container.get_children():
				if is_instance_valid(child) and child.is_in_group(&"mouse_enemies") and child.has_method("apply_snowball_impact"):
					child.call("apply_snowball_impact", 60.0, Vector3.FORWARD, 5.0, 8.0, pid)
					pid += 1
			if not wm.is_wave_active:
				break
		if _gm.is_preparation_state():
			_gm.skip_preparation()
	for _i in range(55):
		_gm.cinematics.step_cinematic(0.1)
		if _gm.current_state == ParlorGameManagerScript.GameState.BOSS_BATTLE:
			break
	var b := _gm.active_boss
	var bpid := 88000
	while b != null and is_instance_valid(b) and b.state != RatKingController.BossState.DEFEATED:
		b.apply_snowball_impact(25.0, Vector3.BACK, 5.0, 8.0, bpid)
		bpid += 1
	for _i in range(130):
		_gm.cinematics.step_cinematic(0.1)
		if _gm.current_state == ParlorGameManagerScript.GameState.VICTORY:
			break
	t.assert_eq(_gm.current_state, ParlorGameManagerScript.GameState.VICTORY, "Full campaign completed to VICTORY without collecting any gifts")
	t.assert_eq(gmgr.total_gifts_collected, 0, "Zero gifts collected during no-gift victory run")
	t.assert_eq(bc.get_active_buff_count(), 0, "Victory cleared all temporary buff state")


func test_08_wave3_and_boss_performance_benchmark_with_active_gifts_and_vfx(t: RefCounted) -> void:
	_gm.skip_tutorial()
	var gmgr := _gm.gift_manager
	var bc := _gm.buff_controller

	# Wave 3 stress: 14 living enemies + active grounded gift + Winter Rush + Endless Blizzard + HUD sync
	_gm.start_wave(3)
	var wm := _gm.wave_manager
	for _i in range(120):
		wm.step_wave(0.25)
		if wm.currently_alive_enemies >= 14:
			break
	bc.activate_buff(PlayerBuffControllerScript.BuffType.WINTER_RUSH, 5.0, 1.0)
	bc.activate_buff(PlayerBuffControllerScript.BuffType.ENDLESS_BLIZZARD, 10.0, 1.0)
	var g := gmgr.spawn_gift_of_type(GiftDefinitionScript.GiftType.RED_ENDLESS_BLIZZARD)
	g.step_gift(2.0)

	var t0 := Time.get_ticks_usec()
	for _f in range(60):
		wm.step_wave(0.016)
		gmgr.step_gift_manager(0.016)
		bc.step_buffs(0.016)
		if g != null and is_instance_valid(g):
			g.step_gift(0.016)
		_gm.step_gameplay_progression(0.016)
	var w3_ms := float(Time.get_ticks_usec() - t0) / 1000.0

	# Boss Battle + Golden Miracle Shockwave stress
	_gm.restart_game(false)
	_gm.skip_tutorial()
	_gm.start_boss_intro()
	for _i in range(55):
		_gm.cinematics.step_cinematic(0.1)
		if _gm.current_state == ParlorGameManagerScript.GameState.BOSS_BATTLE:
			break
	for _r in range(4):
		_gm.spawn_mouse_soldier("RouteA", false, Vector3(-5.0 + float(_r) * 2.5, 0.0, -4.0), true)
	var gold_def := gmgr.get_definition_by_type(GiftDefinitionScript.GiftType.GOLDEN_CHRISTMAS_MIRACLE)
	gmgr.apply_gift_effect(gold_def)

	var t1 := Time.get_ticks_usec()
	for _f in range(60):
		gmgr.step_gift_manager(0.016)
		bc.step_buffs(0.016)
		if _gm.active_boss != null and is_instance_valid(_gm.active_boss):
			_gm.active_boss.step_ai(0.016)
		_gm.step_gameplay_progression(0.016)
	var boss_ms := float(Time.get_ticks_usec() - t1) / 1000.0

	print("[PERF_GIFTS] Wave3+Gifts+Buffs 60 frames=%.2f ms (%.3f ms/frame) | Boss+MiracleShockwave 60 frames=%.2f ms (%.3f ms/frame)" % [
		w3_ms, w3_ms / 60.0, boss_ms, boss_ms / 60.0
	])
	t.assert_true(w3_ms < 250.0, "Wave 3 with active gifts & buffs stays fast (<250ms/60f, got %.2f)" % w3_ms)
	t.assert_true(boss_ms < 250.0, "Boss Battle with Golden Miracle shockwave stays fast (<250ms/60f, got %.2f)" % boss_ms)
