class_name ParlorGameManager
extends Node

## Authoritative full-game progression controller for NUTCRACKER: THE LAST SNOW.
## Orchestrates the complete gameplay flow from Opening Cinematic -> Interactive Tutorial ->
## Wave 1 -> Preparation 1 -> Wave 2 -> Preparation 2 -> Wave 3 -> Boss Preparation ->
## Mouse King Introduction -> Final Boss Battle -> Victory Cinematic -> Victory / Defeat,
## with full pause suspension, clean restart, main menu cleanup, runtime statistics,
## and clean music-ready state transition signals.

const NutcrackerPlayerScene := preload("res://scenes/player/nutcracker_player.tscn")
const MouseSoldierScene := preload("res://scenes/enemies/mouse_soldier.tscn")
const MouseArcherScene := preload("res://scenes/enemies/mouse_archer.tscn")
const RatKingScene := preload("res://scenes/enemies/rat_king.tscn")
const MAIN_MENU_SCENE_PATH := "res://menu/main_menu.tscn"
const SnowGridSystemScript := preload("res://scripts/snow/snow_grid_system.gd")
const WindowSnowSourceScript := preload("res://scripts/environment/window_snow_source.gd")
const FireplaceHeatControllerScript := preload("res://scripts/environment/fireplace_heat_controller.gd")
const SnowGlobeControllerScript := preload("res://scripts/environment/snow_globe_controller.gd")
const CastleWallManagerScript := preload("res://scripts/snow/castle_wall_manager.gd")
const CastleHealthScript := preload("res://scripts/gameplay/castle_health.gd")
const IntroCutsceneControllerScript := preload("res://scripts/cinematic/intro_cutscene_controller.gd")
const ParlorCinematicsControllerScript := preload("res://scripts/cinematic/parlor_cinematics_controller.gd")
const ParlorTutorialControllerScript := preload("res://scripts/gameplay/parlor_tutorial_controller.gd")
const ParlorWaveManagerScript := preload("res://scripts/gameplay/parlor_wave_manager.gd")
const PlayerBuffControllerScript := preload("res://scripts/gifts/player_buff_controller.gd")
const ChristmasGiftManagerScript := preload("res://scripts/gifts/christmas_gift_manager.gd")
const GiftDefinitionScript := preload("res://scripts/gifts/gift_definition.gd")
const ChristmasGiftScript := preload("res://scripts/gifts/christmas_gift.gd")
const GameplayHUDScript := preload("res://scripts/ui/gameplay_hud.gd")
const ParlorAudioControllerScript := preload("res://scripts/audio/parlor_audio_controller.gd")
const ScoreRecordsScript := preload("res://scripts/gameplay/score_records.gd")

enum GameState {
	MAIN_MENU,
	INTRO,
	TUTORIAL,
	WAVE_1,
	PREPARATION_1,
	WAVE_2,
	PREPARATION_2,
	WAVE_3,
	BOSS_PREPARATION,
	BOSS_INTRO,
	BOSS_BATTLE,
	VICTORY_CINEMATIC,
	VICTORY,
	DEFEAT,
	PAUSED,
	PLAYING,
}

# Core progression & future music integration signals (Section 3)
signal state_changed(previous_state: GameState, new_state: GameState)
signal wave_started(wave_number: int)
signal wave_completed(wave_number: int)
signal preparation_started(duration: float)
signal boss_intro_started()
signal boss_battle_started()
signal boss_spawned(boss: Node3D)
signal boss_defeated()
signal game_won()
signal game_lost()
signal enemy_spawned(enemy: Node3D)
signal enemy_defeated(total_defeated: int)

@export var auto_start_on_ready: bool = true
@export var default_first_person_view: bool = true
@export var preparation_duration_sec: float = 6.0
@export var boss_preparation_duration_sec: float = 6.0
@export var score_storage_path: String = "user://menu.cfg"

const BOSS_SPAWN_POS := Vector3(0.0, 0.0, 11.2)
const BOSS_INTRO_MARCH_POS := Vector3(0.0, 0.0, 9.0)

var current_state: GameState = GameState.INTRO
var is_first_person_view: bool = true
var current_wave: int = 0
var preparation_time_remaining: float = 0.0

# Runtime gameplay statistics (never hardcoded)
var total_defeated_enemies: int = 0
var soldiers_defeated: int = 0
var archers_defeated: int = 0
var waves_completed: int = 0
var highest_wave_reached: int = 0
var boss_was_defeated: bool = false
var snowballs_thrown: int = 0
var walls_repaired_count: int = 0
var gameplay_elapsed_seconds: float = 0.0
var current_score: int = 0
var best_score: int = 0
var is_new_record: bool = false
var last_leaderboard: Array[Dictionary] = []
var _run_score_recorded: bool = false

var active_boss: RatKingController = null
var _intro_scout_mouse: MouseSoldierController = null
var _boss_has_spawned: bool = false
var _terminal_resolved: bool = false
var _camera_mode_before_cinematic: bool = true

var parlor: RoomEnvironment = null
var snow_grid: SnowGridSystem = null
var window_snow: WindowSnowSource = null
var fireplace_heat: FireplaceHeatController = null
var snow_globe: SnowGlobeControllerScript = null
var castle_walls: CastleWallManagerScript = null
var player: NutcrackerController = null
var castle_health: CastleHealth = null
var intro_controller: IntroCutsceneController = null
var cinematics: ParlorCinematicsControllerScript = null
var tutorial_controller: ParlorTutorialController = null
var wave_manager: ParlorWaveManagerScript = null
var buff_controller: PlayerBuffControllerScript = null
var gift_manager: ChristmasGiftManagerScript = null
var hud: GameplayHUD = null
var audio: ParlorAudioController = null

var _state_before_pause: GameState = GameState.WAVE_1
var _routes: Dictionary = {}
var _spawn_route_cursor: int = 0
var _boss_reinforcement_ids: Dictionary = {}
var _defeated_enemy_ids: Dictionary = {}
var _enemies_container: Node3D = null
var _buildings_container: Node3D = null
var _snowballs_container: Node3D = null
var _player_container: Node3D = null
var _initialized: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	parlor = get_parent() as RoomEnvironment
	if parlor == null:
		push_error("ParlorGameManager must be a child of ChristmasParlor (RoomEnvironment).")
		return

	# If instanced inside EnvironmentTest debug scene, do not hijack debug controls
	if get_tree() != null and get_tree().current_scene != null and get_tree().current_scene.name == "EnvironmentTest":
		auto_start_on_ready = false
		return

	if auto_start_on_ready:
		call_deferred("initialize_and_start", true)


func initialize_and_start(play_intro: bool = true) -> void:
	_ensure_systems_initialized()
	if play_intro:
		start_new_game_with_intro()
	else:
		restart_game(false)


func _ensure_systems_initialized() -> void:
	if _initialized or parlor == null:
		return
	_initialized = true
	Loc.ensure_loaded()
	Loc.add_listener(_on_locale_changed)

	_routes = parlor.get_invasion_routes()
	_player_container = parlor.get_node_or_null("Entities/Player") as Node3D
	_enemies_container = parlor.get_node_or_null("Entities/Enemies") as Node3D
	_buildings_container = parlor.get_node_or_null("Entities/Buildings") as Node3D
	_snowballs_container = parlor.get_node_or_null("Entities/Snowballs") as Node3D

	# 1. SnowGridSystem inside DynamicSnow container
	var dynamic_snow_host := parlor.get_node_or_null("DynamicSnow") as Node3D
	snow_grid = dynamic_snow_host.get_node_or_null("SnowGridSystem") as SnowGridSystem if dynamic_snow_host != null else null
	if snow_grid == null:
		snow_grid = SnowGridSystemScript.new()
		snow_grid.name = "SnowGridSystem"
		if dynamic_snow_host != null:
			dynamic_snow_host.add_child(snow_grid)
		else:
			parlor.add_child(snow_grid)
	snow_grid.configure_from_environment(parlor)

	# 2. WindowSnowSource
	window_snow = WindowSnowSourceScript.new()
	window_snow.name = "WindowSnowSource"
	parlor.add_child(window_snow)
	window_snow.configure(parlor, snow_grid)

	# 3. FireplaceHeatController
	fireplace_heat = FireplaceHeatControllerScript.new()
	fireplace_heat.name = "FireplaceHeatController"
	parlor.add_child(fireplace_heat)
	fireplace_heat.configure(parlor, snow_grid)

	# 3b. SnowGlobeController (20s renewable localized snow pulse)
	snow_globe = parlor.get_node_or_null("SnowGlobeController") as SnowGlobeControllerScript
	if snow_globe == null:
		snow_globe = SnowGlobeControllerScript.new()
		snow_globe.name = "SnowGlobeController"
		parlor.add_child(snow_globe)
	snow_globe.configure(parlor, snow_grid, Callable(self, "is_gameplay_active"))

	# 3c. CastleWallManager (4 persistent magical snow wall segments around castle)
	var wall_host: Node = _buildings_container if _buildings_container != null else parlor
	castle_walls = wall_host.get_node_or_null("CastleWallManager") as CastleWallManagerScript
	if castle_walls == null:
		castle_walls = CastleWallManagerScript.new()
		castle_walls.name = "CastleWallManager"
		wall_host.add_child(castle_walls)
	castle_walls.configure(parlor, snow_grid)

	# 4. CastleHealth
	castle_health = CastleHealthScript.new()
	castle_health.name = "CastleHealth"
	add_child(castle_health)
	castle_health.configure_from_environment(parlor)

	# 5. NutcrackerPlayer
	player = _player_container.get_node_or_null("NutcrackerPlayer") as NutcrackerController if _player_container != null else null
	if player == null:
		player = NutcrackerPlayerScene.instantiate() as NutcrackerController
		if _player_container != null:
			_player_container.add_child(player)
		else:
			parlor.add_child(player)
	player.setup(parlor.gameplay_camera, snow_grid, _snowballs_container, parlor.get_arena_bounds())

	# 6. Audio (preserves existing opening cinematic soundtrack & existing SFX; no missing music)
	audio = ParlorAudioControllerScript.new()
	audio.name = "ParlorAudioController"
	add_child(audio)

	# 7. IntroCutsceneController
	intro_controller = IntroCutsceneControllerScript.new()
	intro_controller.name = "IntroCutsceneController"
	add_child(intro_controller)
	intro_controller.configure(parlor, snow_grid, player, window_snow, fireplace_heat, audio, snow_globe, castle_walls)

	# 7b. Boss Intro & Final Victory Cinematics Controller
	cinematics = ParlorCinematicsControllerScript.new()
	cinematics.name = "ParlorCinematicsController"
	add_child(cinematics)
	cinematics.configure(parlor, player, audio, _enemies_container)

	# 8. TutorialController
	tutorial_controller = ParlorTutorialControllerScript.new()
	tutorial_controller.name = "ParlorTutorialController"
	add_child(tutorial_controller)

	# 8b. Authoritative 3-Wave Manager
	wave_manager = ParlorWaveManagerScript.new()
	wave_manager.name = "ParlorWaveManager"
	add_child(wave_manager)
	wave_manager.configure(
		parlor,
		_enemies_container,
		player,
		Callable(self, "_spawn_wave_enemy"),
		Callable(self, "is_regular_wave_state")
	)

	# 8c. Authoritative Christmas Blessings Buff Controller & Gift Manager
	buff_controller = PlayerBuffControllerScript.new()
	buff_controller.name = "PlayerBuffController"
	add_child(buff_controller)
	player.set_buff_controller(buff_controller)

	gift_manager = ChristmasGiftManagerScript.new()
	gift_manager.name = "ChristmasGiftManager"
	parlor.add_child(gift_manager)
	gift_manager.configure(
		parlor,
		buff_controller,
		player,
		_enemies_container,
		audio,
		Callable(self, "is_gift_combat_state"),
		Callable(self, "get_gift_wave_stage"),
		Callable(self, "get_active_boss")
	)

	# 9. GameplayHUD
	hud = GameplayHUDScript.new()
	hud.name = "GameplayHUD"
	add_child(hud)

	_connect_signals()
	_connect_window_focus_signals()


func _exit_tree() -> void:
	Loc.remove_listener(_on_locale_changed)


func _on_locale_changed(_locale: StringName) -> void:
	if not _initialized:
		return
	var active_state := _state_before_pause if current_state == GameState.PAUSED else current_state
	if hud != null:
		match active_state:
			GameState.TUTORIAL:
				if tutorial_controller != null:
					tutorial_controller.refresh_localization()
			GameState.WAVE_1, GameState.WAVE_2, GameState.WAVE_3:
				hud.update_objective(Loc.t(&"obj_defend_castle"))
				if wave_manager != null:
					hud.update_wave_status(current_wave, wave_manager.get_total_wave_count(), wave_manager.get_remaining_enemies())
			GameState.PREPARATION_1, GameState.PREPARATION_2:
				hud.update_objective(Loc.t(&"obj_prep_normal"))
				hud.update_preparation_countdown(preparation_time_remaining, false)
			GameState.BOSS_PREPARATION:
				hud.update_objective(Loc.t(&"obj_prep_boss"))
				hud.update_preparation_countdown(preparation_time_remaining, true)
			GameState.BOSS_BATTLE:
				hud.update_objective(Loc.t(&"obj_defeat_boss"))
			GameState.DEFEAT:
				hud.set_defeat_visible(true, total_defeated_enemies, get_runtime_statistics())
			GameState.VICTORY:
				hud.set_victory_visible(true, total_defeated_enemies, get_runtime_statistics())
	_sync_gift_and_buff_hud()
	_sync_tutorial_scout_tracker()
	if castle_walls != null and player != null and hud != null and is_gameplay_active():
		var prompt_state := castle_walls.update_targeting_and_highlights(
			player,
			is_first_person_view,
			parlor.gameplay_camera if parlor != null else null
		)
		hud.update_wall_prompt(prompt_state)


func _connect_window_focus_signals() -> void:
	if not is_inside_tree():
		return
	var win := get_window()
	if win == null:
		return
	if not win.focus_exited.is_connected(_on_window_focus_exited):
		win.focus_exited.connect(_on_window_focus_exited)
	if not win.focus_entered.is_connected(_on_window_focus_entered):
		win.focus_entered.connect(_on_window_focus_entered)


func _on_window_focus_exited() -> void:
	if not _initialized or DisplayServer.get_name() == "headless":
		return
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Input.flush_buffered_events()


func _on_window_focus_entered() -> void:
	if not _initialized or not is_gameplay_active():
		return
	if should_auto_capture_mouse():
		call_deferred("_deferred_refresh_gameplay_input")


func _connect_signals() -> void:
	intro_controller.intro_finished.connect(_on_intro_finished)
	cinematics.boss_intro_finished.connect(_on_boss_intro_finished)
	cinematics.victory_cinematic_finished.connect(_on_victory_cinematic_finished)

	castle_health.health_changed.connect(func(cur: float, mx: float) -> void:
		hud.update_castle_health(cur, mx)
	)
	castle_health.damaged.connect(func(_amt: float, _cur: float, _mx: float) -> void:
		audio.play_sfx(&"castle_hit")
	)
	castle_health.destroyed.connect(_on_castle_destroyed)

	player.moved_distance.connect(func(d: float) -> void:
		tutorial_controller.notify_player_moved(d)
	)
	player.snowball_created.connect(func(amt: float) -> void:
		audio.play_sfx(&"snow_crunch", 1.0, 0.14)
		tutorial_controller.notify_snowball_created(amt)
	)
	player.snowball_updated.connect(func(count: float, mx: float, spd: float, holding: bool) -> void:
		hud.update_snowball(count, mx, spd, holding)
		tutorial_controller.notify_snowball_updated(count, mx, holding)
	)
	player.snowball_launched.connect(func(proj: Node3D, amt: float) -> void:
		snowballs_thrown += 1
		audio.play_sfx(&"snowball_launch")
		tutorial_controller.notify_snowball_launched(amt)
		if proj != null:
			if proj.has_signal("enemy_hit"):
				proj.connect("enemy_hit", func(_e: Node3D, _d: float, _c: int, _p: Vector3) -> void:
					audio.play_sfx(&"snowball_hit", randf_range(0.92, 1.08), 0.06)
				)
			if proj.has_signal("broke_apart"):
				proj.connect("broke_apart", func(_p: Vector3, _r: float, _obs: bool) -> void:
					audio.play_sfx(&"snowball_scatter", 1.0, 0.08)
				)
	)
	player.snowball_feedback.connect(func(msg_key: StringName) -> void:
		match msg_key:
			&"no_snow_nearby":
				hud.show_toast(Loc.t(&"toast_no_snow_nearby"), 2.2)
			&"hands_full":
				hud.show_toast(Loc.t(&"toast_hands_full"), 1.8)
	)
	if player.has_signal("viewmodel_audio_cue"):
		player.viewmodel_audio_cue.connect(func(cue_name: StringName) -> void:
			audio.play_sfx(cue_name, randf_range(0.94, 1.06), 0.12)
		)
	if player.has_signal("repair_wall_requested"):
		player.repair_wall_requested.connect(func() -> void:
			try_repair_targeted_wall()
		)
	if player.has_signal("stun_started"):
		player.stun_started.connect(func(dur: float) -> void:
			if hud != null:
				hud.update_player_stun(dur, dur)
				hud.show_toast(Loc.t(&"toast_player_stunned", [int(roundf(dur))]), 3.0)
			if audio != null:
				audio.play_sfx(&"boss_stun", 0.82, 0.2)
		)
	if player.has_signal("stun_ended"):
		player.stun_ended.connect(func() -> void:
			if hud != null:
				hud.update_player_stun(0.0, 3.0)
		)

	if snow_globe != null:
		snow_globe.recharge_updated.connect(func(rem: float, interval: float, prog: float, gstate: int) -> void:
			var pulsing := (gstate == SnowGlobeControllerScript.GlobeState.PULSING)
			var ant := snow_globe.is_in_anticipation()
			hud.update_snow_globe(rem, interval, prog, pulsing, ant)
		)
		snow_globe.pulse_anticipation_started.connect(func() -> void:
			if is_gameplay_active():
				audio.play_sfx(&"globe_anticipation", 1.0, 1.5)
		)
		snow_globe.snow_pulse_triggered.connect(func(added: float, _pulse_num: int) -> void:
			audio.play_sfx(&"globe_pulse", 1.0, 0.8)
			if added > 1.0 and is_gameplay_active():
				hud.show_toast(Loc.t(&"toast_globe_pulse"), 2.4)
		)

	if castle_walls != null:
		castle_walls.wall_damaged.connect(func(_wall: SnowWall, _dmg: float, _rem: float) -> void:
			audio.play_sfx(&"wall_hit", randf_range(0.92, 1.08), 0.14)
			tutorial_controller.notify_wall_damaged()
		)
		castle_walls.wall_destroyed.connect(func(_wall: SnowWall) -> void:
			audio.play_sfx(&"wall_collapse", 1.0, 0.25)
			if is_gameplay_active():
				hud.show_toast(Loc.t(&"toast_wall_destroyed"), 3.2)
		)
		castle_walls.wall_repaired.connect(func(_wall: SnowWall, _restored: float, _cost: int) -> void:
			walls_repaired_count += 1
			audio.play_sfx(&"wall_repair", randf_range(0.95, 1.05), 0.10)
			tutorial_controller.notify_wall_repaired()
			_refresh_live_score()
		)
		castle_walls.wall_restored.connect(func(_wall: SnowWall, _new_hp: float, _cost: int) -> void:
			walls_repaired_count += 1
			audio.play_sfx(&"wall_restore", 1.0, 0.14)
			tutorial_controller.notify_wall_repaired()
			_refresh_live_score()
			if is_gameplay_active():
				hud.show_toast(Loc.t(&"toast_wall_restored"), 2.2)
		)
		castle_walls.repair_feedback.connect(func(reason: StringName, _wall: SnowWall) -> void:
			match reason:
				&"insufficient_snowballs_repair":
					hud.show_toast(Loc.t(&"toast_wall_need_repair"), 2.2)
				&"insufficient_snowballs_restore":
					hud.show_toast(Loc.t(&"toast_wall_need_restore"), 2.4)
				&"wall_full_health":
					hud.show_toast(Loc.t(&"toast_wall_full"), 1.8)
				&"position_blocked_enemy":
					hud.show_toast(Loc.t(&"toast_wall_blocked_enemy"), 2.4)
				&"position_blocked_player":
					hud.show_toast(Loc.t(&"toast_wall_blocked_player"), 2.2)
		)

	window_snow.snow_gust_triggered.connect(func(added: float) -> void:
		audio.play_sfx(&"wind_gust", 1.0, 1.0)
		if added > 1.0 and is_gameplay_active():
			hud.show_toast(Loc.t(&"toast_wind_gust"), 2.6)
	)

	tutorial_controller.step_changed.connect(func(_step: int, text: String) -> void:
		if tutorial_controller.is_active:
			hud.update_objective("")
		elif not text.is_empty():
			hud.update_objective(text)
	)
	tutorial_controller.tutorial_state_updated.connect(func(payload: Dictionary) -> void:
		hud.update_tutorial_card(payload)
		if bool(payload.get("step_advanced", false)) and is_gameplay_active() and audio != null:
			audio.play_sfx(&"wall_repair", 1.18, 0.08)
	)
	tutorial_controller.contextual_tip_requested.connect(func(text: String, dur: float) -> void:
		if is_gameplay_active():
			hud.show_toast(text, dur)
	)
	tutorial_controller.tutorial_scout_requested.connect(_on_tutorial_scout_requested)
	tutorial_controller.tutorial_completed.connect(_on_tutorial_completed)

	wave_manager.wave_started.connect(_on_wave_manager_wave_started)
	wave_manager.wave_completed.connect(_on_wave_manager_wave_completed)
	wave_manager.entrance_warning_triggered.connect(_on_entrance_warning_triggered)
	wave_manager.enemy_counts_changed.connect(_on_wave_enemy_counts_changed)

	if buff_controller != null:
		buff_controller.buffs_changed.connect(_on_player_buffs_changed)
	if gift_manager != null:
		gift_manager.countdown_updated.connect(_on_gift_countdown_updated)
		gift_manager.gift_spawned.connect(_on_gift_spawned)
		gift_manager.gift_collected.connect(_on_gift_collected)
		gift_manager.gift_expired.connect(_on_gift_expired)

	hud.resume_requested.connect(func() -> void: set_paused(false))
	hud.restart_requested.connect(func(replay_intro: bool) -> void: restart_game(replay_intro))
	hud.main_menu_requested.connect(return_to_main_menu)


# ==============================================================================
# STATE QUERIES
# ==============================================================================

func is_gameplay_active() -> bool:
	return (
		current_state == GameState.TUTORIAL
		or current_state == GameState.WAVE_1
		or current_state == GameState.PREPARATION_1
		or current_state == GameState.WAVE_2
		or current_state == GameState.PREPARATION_2
		or current_state == GameState.WAVE_3
		or current_state == GameState.BOSS_PREPARATION
		or current_state == GameState.BOSS_BATTLE
		or current_state == GameState.PLAYING
	)


func is_regular_wave_state() -> bool:
	return (
		current_state == GameState.WAVE_1
		or current_state == GameState.WAVE_2
		or current_state == GameState.WAVE_3
	)


func is_preparation_state() -> bool:
	return (
		current_state == GameState.PREPARATION_1
		or current_state == GameState.PREPARATION_2
		or current_state == GameState.BOSS_PREPARATION
	)


func is_gift_combat_state() -> bool:
	return (
		current_state == GameState.WAVE_1
		or current_state == GameState.WAVE_2
		or current_state == GameState.WAVE_3
		or current_state == GameState.BOSS_BATTLE
	)


func get_gift_wave_stage() -> int:
	match current_state:
		GameState.WAVE_1:
			return 1
		GameState.WAVE_2:
			return 2
		GameState.WAVE_3:
			return 3
		GameState.BOSS_BATTLE:
			return 4
	return maxi(1, current_wave)


func get_active_boss() -> RatKingController:
	return active_boss if (active_boss != null and is_instance_valid(active_boss)) else null


func is_terminal_state() -> bool:
	return (
		_terminal_resolved
		or current_state == GameState.VICTORY_CINEMATIC
		or current_state == GameState.VICTORY
		or current_state == GameState.DEFEAT
	)


# ==============================================================================
# START, RESTART & MAIN MENU
# ==============================================================================

func start_new_game_with_intro() -> void:
	_ensure_systems_initialized()
	_reset_run_state()

	hud.set_hud_visible(false)
	hud.set_pause_visible(false)
	hud.set_defeat_visible(false)
	hud.set_victory_visible(false)
	hud.set_boss_bar_visible(false)
	hud.update_player_stun(0.0, 3.0)
	hud.hide_wave_status()
	hud.hide_wave_announcement()
	hud.hide_gift_countdown()
	hud.hide_gift_tracker()
	hud.hide_tutorial_card()
	hud.hide_scout_tracker()
	hud.clear_active_buffs_display()
	hud.set_unlimited_ammo_hud(false, 0, player.get_max_snowballs())
	hud.set_tutorial_skip_hint(false)
	hud.set_preparation_skip_hint(false)
	hud.update_wall_prompt({"visible": false})
	hud.update_castle_health(castle_health.current_hp, castle_health.max_hp)
	hud.update_snowball(0.0, float(player.get_max_snowballs()), 1.0, false)
	if snow_globe != null:
		hud.update_snow_globe(snow_globe.time_remaining, snow_globe.recharge_interval, 0.0, false, false)

	_set_state(GameState.INTRO)
	_sync_mouse_capture()
	intro_controller.start_intro()


func restart_game(replay_intro: bool = false) -> void:
	_ensure_systems_initialized()
	if replay_intro:
		start_new_game_with_intro()
		return

	_reset_run_state()
	snow_grid.reset_snow()
	if hud != null:
		hud.set_pause_visible(false)
		hud.set_defeat_visible(false)
		hud.set_victory_visible(false)
		hud.set_boss_bar_visible(false)
		hud.update_player_stun(0.0, 3.0)
		hud.hide_wave_status()
		hud.hide_wave_announcement()
		hud.hide_gift_countdown()
		hud.hide_gift_tracker()
		hud.clear_active_buffs_display()
		hud.set_unlimited_ammo_hud(false, 0, player.get_max_snowballs())
		hud.set_tutorial_skip_hint(false)
		hud.set_preparation_skip_hint(false)
		hud.update_wall_prompt({"visible": false})

	# Establish clean post-intro gameplay state immediately without replaying intro
	intro_controller.has_finished = false
	intro_controller.is_playing = false
	intro_controller.has_scout_mouse_handoff = false
	intro_controller._scout_mouse_revealed = false
	intro_controller.finish_intro(true)


func _reset_run_state() -> void:
	if is_inside_tree() and get_tree().paused:
		get_tree().paused = false
	if cinematics != null:
		cinematics.cancel_all()
	if wave_manager != null:
		wave_manager.reset_all()
	if buff_controller != null:
		buff_controller.clear_all_buffs()
	if gift_manager != null:
		gift_manager.reset_all()
	_clear_runtime_entities()

	current_wave = 0
	preparation_time_remaining = 0.0
	total_defeated_enemies = 0
	soldiers_defeated = 0
	archers_defeated = 0
	waves_completed = 0
	highest_wave_reached = 0
	boss_was_defeated = false
	snowballs_thrown = 0
	walls_repaired_count = 0
	gameplay_elapsed_seconds = 0.0
	current_score = 0
	is_new_record = false
	_run_score_recorded = false
	best_score = ScoreRecordsScript.load_best_score(score_storage_path)
	last_leaderboard = ScoreRecordsScript.load_leaderboard(score_storage_path)
	if hud != null:
		hud.update_score(current_score, best_score)
	active_boss = null
	_intro_scout_mouse = null
	_boss_has_spawned = false
	_terminal_resolved = false
	_spawn_route_cursor = 0
	_boss_reinforcement_ids.clear()
	_defeated_enemy_ids.clear()

	castle_health.reset()
	tutorial_controller.reset()
	if snow_globe != null:
		snow_globe.reset_state()
	if window_snow != null:
		window_snow.reset_state()
	if fireplace_heat != null:
		fireplace_heat.reset_state()
	if castle_walls != null:
		castle_walls.reset_to_pre_cinematic()
	if snow_grid != null:
		snow_grid.set_map_ice_active(false, true)
	if audio != null:
		audio.set_music_ducked(false)


func return_to_main_menu() -> void:
	if is_inside_tree() and get_tree().paused:
		get_tree().paused = false
	if cinematics != null:
		cinematics.cancel_all()
	if wave_manager != null:
		wave_manager.reset_all()
	if buff_controller != null:
		buff_controller.clear_all_buffs()
	if gift_manager != null:
		gift_manager.on_terminal_or_menu_entered()
	_intro_scout_mouse = null
	_clear_runtime_entities()
	if fireplace_heat != null:
		fireplace_heat.set_melting_active(false)
	if window_snow != null:
		window_snow.set_window_snow_enabled(false, false)
	if snow_globe != null:
		snow_globe.reset_state()
	if player != null:
		player.set_controls_enabled(false)
	_set_state(GameState.MAIN_MENU)
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if audio != null:
		audio.stop_all()
	if is_inside_tree():
		get_tree().change_scene_to_file(MAIN_MENU_SCENE_PATH)


# ==============================================================================
# PAUSE & CAMERA CONTROLS
# ==============================================================================

func set_paused(paused: bool) -> void:
	if paused:
		if not is_gameplay_active():
			return
		_state_before_pause = current_state
		_set_state(GameState.PAUSED)
		if buff_controller != null:
			buff_controller.set_timers_frozen(true)
		player.set_controls_enabled(false)
		if castle_walls != null:
			castle_walls.clear_highlights()
		hud.update_wall_prompt({"visible": false})
		hud.hide_gift_tracker()
		hud.hide_scout_tracker()
		hud.set_pause_visible(true)
		if audio != null:
			audio.set_music_ducked(true)
		_sync_mouse_capture()
		if is_inside_tree():
			get_tree().paused = true
	else:
		if current_state != GameState.PAUSED:
			return
		if is_inside_tree():
			get_tree().paused = false
		hud.set_pause_visible(false)
		if audio != null:
			audio.set_music_ducked(false)
		_set_state(_state_before_pause)
		if buff_controller != null:
			buff_controller.set_timers_frozen(current_state == GameState.BOSS_INTRO)
		player.set_controls_enabled(true)
		_acquire_gameplay_input_focus()


func set_camera_view_mode(first_person: bool, announce: bool = false) -> void:
	is_first_person_view = first_person
	if parlor != null:
		if first_person:
			parlor.set_first_person_environment()
		else:
			parlor.set_gameplay_mode(true)
			parlor.reset_gameplay_camera()
	if player != null:
		player.set_first_person_mode(first_person)
	if hud != null:
		hud.set_first_person_mode(first_person)
		if announce:
			hud.show_toast(
				Loc.t(&"toast_cam_fp") if first_person else Loc.t(&"toast_cam_iso"),
				2.0
			)
	_sync_mouse_capture(false)


## Returns true when the game should programmatically lock the mouse into MOUSE_MODE_CAPTURED.
## In Godot 4.4-4.7 on Windows, programmatically calling MOUSE_MODE_CAPTURED from a cutscene/state
## transition inside the Editor's embedded/floating Game View causes Win32 focus to drop back to
## the editor host (breaking WASD, E, R, ESC and mouse until minimize/restore). When embedded, we
## keep the cursor visible on transitions so keyboard controls work immediately and capture cleanly
## on the player's click inside the Game View. Standalone windows and exported builds auto-capture.
func should_auto_capture_mouse(embedded_override: int = -1) -> bool:
	if not is_gameplay_active() or not is_first_person_view:
		return false
	var is_embedded := _is_embedded_in_editor() if embedded_override < 0 else (embedded_override != 0)
	return not is_embedded


func _sync_mouse_capture(force_rebind: bool = false) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if should_auto_capture_mouse():
		var ds_desynced := (
			Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
			and DisplayServer.mouse_get_mode() != DisplayServer.MOUSE_MODE_CAPTURED
		)
		if force_rebind or ds_desynced:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		elif Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	else:
		if Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _is_embedded_in_editor() -> bool:
	return Engine.has_method("is_embedded_in_editor") and bool(Engine.call("is_embedded_in_editor"))


func _acquire_gameplay_input_focus() -> void:
	if not is_inside_tree():
		return
	var vp := get_viewport()
	if vp != null:
		vp.gui_release_focus()
	if DisplayServer.get_name() == "headless":
		return
	Input.flush_buffered_events()
	var win := get_window()
	if _is_embedded_in_editor():
		# Keep MOUSE_MODE_VISIBLE until user clicks inside the embedded Game View so the
		# Godot Editor does not steal keyboard focus away from WASD / E / R / ESC.
		if Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		if win != null:
			win.grab_focus()
		if is_first_person_view and hud != null:
			hud.show_toast(Loc.t(&"toast_click_capture"), 3.2)
		return
	if win != null:
		if not DisplayServer.window_is_focused():
			DisplayServer.window_move_to_foreground()
		win.grab_focus()
	_sync_mouse_capture(false)
	call_deferred("_deferred_refresh_gameplay_input")


func _deferred_refresh_gameplay_input() -> void:
	if not is_inside_tree() or not is_gameplay_active():
		return
	var vp := get_viewport()
	if vp != null:
		vp.gui_release_focus()
	if DisplayServer.get_name() == "headless" or _is_embedded_in_editor():
		return
	var win := get_window()
	if win != null and not DisplayServer.window_is_focused():
		win.grab_focus()
	if should_auto_capture_mouse():
		var needs_rebind := (
			Input.mouse_mode != Input.MOUSE_MODE_CAPTURED
			or DisplayServer.mouse_get_mode() != DisplayServer.MOUSE_MODE_CAPTURED
		)
		if needs_rebind:
			_sync_mouse_capture(true)


func _notification(what: int) -> void:
	if not _initialized:
		return
	match what:
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT:
			_on_window_focus_exited()
		NOTIFICATION_APPLICATION_FOCUS_IN, NOTIFICATION_WM_WINDOW_FOCUS_IN:
			_on_window_focus_entered()


func _unhandled_input(event: InputEvent) -> void:
	if not _initialized:
		return
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo:
			if ke.keycode == KEY_ESCAPE or ke.physical_keycode == KEY_ESCAPE:
				if current_state == GameState.PAUSED:
					set_paused(false)
					get_viewport().set_input_as_handled()
				elif is_gameplay_active():
					set_paused(true)
					get_viewport().set_input_as_handled()
			elif (ke.physical_keycode == KEY_V or ke.keycode == KEY_V) and is_gameplay_active():
				set_camera_view_mode(not is_first_person_view, true)
				get_viewport().set_input_as_handled()
			elif (ke.physical_keycode == KEY_TAB or ke.keycode == KEY_TAB) and current_state == GameState.TUTORIAL:
				skip_tutorial()
				get_viewport().set_input_as_handled()
			elif (ke.keycode == KEY_ENTER or ke.keycode == KEY_KP_ENTER) and is_preparation_state():
				skip_preparation()
				get_viewport().set_input_as_handled()


# ==============================================================================
# PROGRESSION TICK
# ==============================================================================

func _process(delta: float) -> void:
	if not _initialized or not is_gameplay_active():
		return
	if is_inside_tree() and get_tree().paused:
		return

	step_gameplay_progression(delta)


func step_gameplay_progression(delta: float) -> void:
	if delta <= 0.0 or not is_gameplay_active():
		return

	# Track actual active gameplay elapsed time (suspended during pause & cinematics)
	gameplay_elapsed_seconds += delta

	if not is_first_person_view and parlor != null and player != null and parlor.has_method("update_gameplay_camera_follow"):
		parlor.update_gameplay_camera_follow(player.global_position, delta)

	if castle_walls != null and player != null and hud != null:
		var prompt_state := castle_walls.update_targeting_and_highlights(
			player,
			is_first_person_view,
			parlor.gameplay_camera if parlor != null else null
		)
		hud.update_wall_prompt(prompt_state)

	# Preparation countdown timer
	if is_preparation_state():
		preparation_time_remaining = maxf(0.0, preparation_time_remaining - delta)
		if hud != null:
			hud.update_preparation_countdown(
				preparation_time_remaining,
				current_state == GameState.BOSS_PREPARATION
			)
		if preparation_time_remaining <= 0.0001:
			_finish_current_preparation()

	# Keep Christmas Blessings HUD buff timers, countdown & FP gift tracker synchronized
	_sync_gift_and_buff_hud()
	_sync_tutorial_scout_tracker()
	if hud != null and player != null:
		hud.update_player_stun(player.get_stun_time_remaining(), player.get_stun_duration())


# ==============================================================================
# PROGRESSION TRANSITIONS
# ==============================================================================

func _on_intro_finished(_was_skipped: bool) -> void:
	_set_state(GameState.TUTORIAL)
	hud.set_hud_visible(true)
	hud.set_pause_visible(false)
	hud.set_defeat_visible(false)
	hud.set_victory_visible(false)
	hud.set_boss_bar_visible(false)
	hud.update_player_stun(0.0, 3.0)
	hud.hide_wave_status()
	hud.hide_wave_announcement()
	hud.hide_gift_countdown()
	hud.hide_gift_tracker()
	hud.hide_tutorial_card()
	hud.hide_scout_tracker()
	hud.clear_active_buffs_display()
	hud.set_unlimited_ammo_hud(false, 0, player.get_max_snowballs())
	hud.set_tutorial_skip_hint(true)
	hud.set_preparation_skip_hint(false)
	hud.update_wall_prompt({"visible": false})
	hud.update_castle_health(castle_health.current_hp, castle_health.max_hp)
	hud.update_snowball(0.0, float(player.get_max_snowballs()), 1.0, false)
	if snow_globe != null:
		hud.update_snow_globe(
			snow_globe.time_remaining,
			snow_globe.recharge_interval,
			snow_globe.get_recharge_progress(),
			snow_globe.state == SnowGlobeControllerScript.GlobeState.PULSING,
			snow_globe.is_in_anticipation()
		)
	player.set_controls_enabled(true)
	set_camera_view_mode(default_first_person_view, false)
	tutorial_controller.start_tutorial()

	# Seamless handoff: if the private Mouse Soldier emerged during Scene 7, keep him alive
	# marching along RouteA right from where he stood in the cutscene!
	if intro_controller != null and intro_controller.has_scout_mouse_handoff:
		_intro_scout_mouse = spawn_mouse_soldier("RouteA", false, intro_controller.scout_mouse_handoff_pos)
		_bind_tutorial_scout(_intro_scout_mouse)
		intro_controller.has_scout_mouse_handoff = false

	_sync_tutorial_scout_tracker()
	_acquire_gameplay_input_focus()


func skip_tutorial() -> void:
	if current_state != GameState.TUTORIAL or tutorial_controller == null:
		return
	tutorial_controller.skip_tutorial()


func _bind_tutorial_scout(scout: MouseSoldierController) -> void:
	if scout == null or not is_instance_valid(scout):
		return
	if not scout.hit_taken.is_connected(_on_tutorial_scout_hit):
		scout.hit_taken.connect(_on_tutorial_scout_hit)


func _is_intro_scout_alive() -> bool:
	return (
		_intro_scout_mouse != null
		and is_instance_valid(_intro_scout_mouse)
		and _intro_scout_mouse.is_in_group(&"mouse_enemies")
		and _intro_scout_mouse.state != MouseSoldierController.EnemyState.DEFEATED
	)


func _on_tutorial_scout_requested() -> void:
	if current_state != GameState.TUTORIAL:
		return
	if _is_intro_scout_alive():
		if audio != null:
			audio.play_sfx(&"mouse_squeak", 1.0, 0.2)
		_sync_tutorial_scout_tracker()
		return
	if audio != null:
		audio.play_sfx(&"mouse_squeak")
	_intro_scout_mouse = spawn_mouse_soldier("RouteA", false, Vector3(-12.85, 0.0, -11.35))
	_bind_tutorial_scout(_intro_scout_mouse)
	_sync_tutorial_scout_tracker()


func _on_tutorial_scout_hit(enemy: Node3D, _damage: float, remaining_hp: float) -> void:
	if enemy != _intro_scout_mouse or current_state != GameState.TUTORIAL or tutorial_controller == null:
		return
	var max_hp_v: Variant = enemy.get("max_hp")
	var max_hp := float(max_hp_v) if max_hp_v != null else 30.0
	tutorial_controller.notify_scout_hit(remaining_hp, max_hp)


func _sync_tutorial_scout_tracker() -> void:
	if hud == null:
		return
	if current_state != GameState.TUTORIAL or not _is_intro_scout_alive():
		hud.hide_scout_tracker()
		return
	var cam: Camera3D = (
		player.get_first_person_camera()
		if (is_first_person_view and player != null)
		else (parlor.gameplay_camera if parlor != null else null)
	)
	var ppos := player.global_position if (player != null and player.is_inside_tree()) else Vector3.ZERO
	var is_combat_step := (
		tutorial_controller != null
		and tutorial_controller.current_step == ParlorTutorialControllerScript.TutorialStep.DEFEAT_SCOUT
	)
	hud.update_scout_tracker(_intro_scout_mouse, cam, ppos, is_combat_step)


func _on_tutorial_completed() -> void:
	if current_state != GameState.TUTORIAL:
		return
	_cleanup_tutorial_enemies()
	if hud != null:
		hud.hide_tutorial_card()
		hud.hide_scout_tracker()
		hud.set_tutorial_skip_hint(false)
		hud.update_objective(Loc.t(&"obj_defend_castle"))
	if tutorial_controller != null and not tutorial_controller.was_skipped and audio != null:
		audio.play_sfx(&"wall_restore", 1.12, 0.2)
	start_wave(1)


func start_wave(wave_number: int) -> bool:
	if is_terminal_state() or wave_manager == null:
		return false
	var target_state := GameState.WAVE_1
	if wave_number == 2:
		target_state = GameState.WAVE_2
	elif wave_number == 3:
		target_state = GameState.WAVE_3
	elif wave_number != 1:
		return false

	if current_state == target_state and wave_manager.is_wave_active:
		return false

	current_wave = wave_number
	highest_wave_reached = maxi(highest_wave_reached, wave_number)
	preparation_time_remaining = 0.0
	_set_state(target_state)
	if buff_controller != null:
		buff_controller.set_timers_frozen(false)
	if hud != null:
		hud.hide_tutorial_card()
		hud.hide_scout_tracker()
		hud.set_preparation_skip_hint(false)
		hud.set_tutorial_skip_hint(false)
		hud.set_boss_bar_visible(false)
	_sync_gift_and_buff_hud()
	var started := wave_manager.start_wave(wave_number)
	if started and wave_number == 1 and _intro_scout_mouse != null and is_instance_valid(_intro_scout_mouse):
		if _intro_scout_mouse.is_in_group(&"mouse_enemies") and _intro_scout_mouse.state != MouseSoldierController.EnemyState.DEFEATED:
			wave_manager.adopt_preexisting_enemy(_intro_scout_mouse, "A")
	return started


func _on_wave_manager_wave_started(wave_number: int, _wave_name: String, total_enemies: int) -> void:
	var roman := wave_manager.get_localized_wave_roman(wave_number)
	var subtitle := wave_manager.get_localized_wave_subtitle(wave_number)
	if hud != null:
		hud.update_wave_status(wave_number, wave_manager.get_total_wave_count(), total_enemies)
		hud.update_objective(Loc.t(&"obj_defend_castle"))
		hud.show_wave_announcement(roman, subtitle, 2.7)
	if audio != null:
		audio.start_wave_music(wave_number)
		audio.play_sfx(&"war_drum", 1.0, 0.2)
	wave_started.emit(wave_number)


func _on_wave_enemy_counts_changed(remaining_total: int, _alive: int, _to_spawn: int, _planned: int) -> void:
	if hud != null and is_regular_wave_state():
		hud.update_wave_status(current_wave, wave_manager.get_total_wave_count(), remaining_total)


func _on_entrance_warning_triggered(_entrance_id: String, _world_pos: Vector3) -> void:
	if audio != null and is_regular_wave_state():
		audio.play_sfx(&"mouse_squeak", randf_range(0.92, 1.08), 0.35)


func _on_wave_manager_wave_completed(wave_number: int) -> void:
	if is_terminal_state():
		return
	waves_completed = maxi(waves_completed, wave_number)
	var cleared_text := wave_manager.get_localized_wave_cleared_banner(wave_number)
	if hud != null:
		hud.show_wave_announcement(
			cleared_text,
			Loc.t(&"wave_cleared_next_sub") if wave_number < 3 else Loc.t(&"wave_cleared_boss_sub"),
			2.6
		)
	if audio != null:
		audio.play_sfx(&"wall_restore", 1.08, 0.2)
	_refresh_live_score()
	wave_completed.emit(wave_number)

	if wave_number == 1:
		_start_preparation(GameState.PREPARATION_1, preparation_duration_sec)
	elif wave_number == 2:
		_start_preparation(GameState.PREPARATION_2, preparation_duration_sec)
	elif wave_number == 3:
		_start_preparation(GameState.BOSS_PREPARATION, boss_preparation_duration_sec)


func _start_preparation(prep_state: GameState, duration: float) -> void:
	if is_terminal_state():
		return
	preparation_time_remaining = maxf(0.1, duration)
	_set_state(prep_state)
	if gift_manager != null:
		gift_manager.on_combat_wave_ended()
	if buff_controller != null:
		# Active buffs naturally tick down & expire during preparation
		buff_controller.set_timers_frozen(false)
	var is_boss_prep := (prep_state == GameState.BOSS_PREPARATION)
	if hud != null:
		hud.set_preparation_skip_hint(true)
		hud.hide_gift_tracker()
		hud.update_preparation_countdown(preparation_time_remaining, is_boss_prep)
		hud.update_objective(
			Loc.t(&"obj_prep_boss")
			if is_boss_prep
			else Loc.t(&"obj_prep_normal")
		)
	_sync_gift_and_buff_hud()
	if audio != null:
		audio.start_preparation_music()
	preparation_started.emit(preparation_time_remaining)


func skip_preparation() -> void:
	if not is_preparation_state():
		return
	preparation_time_remaining = 0.0
	_finish_current_preparation()


func _finish_current_preparation() -> void:
	if is_terminal_state():
		return
	if hud != null:
		hud.set_preparation_skip_hint(false)
	match current_state:
		GameState.PREPARATION_1:
			start_wave(2)
		GameState.PREPARATION_2:
			start_wave(3)
		GameState.BOSS_PREPARATION:
			start_boss_intro()


func start_boss_intro() -> void:
	if is_terminal_state() or _boss_has_spawned:
		return
	highest_wave_reached = 4 # Indicates Boss Encounter reached
	_camera_mode_before_cinematic = is_first_person_view
	_set_state(GameState.BOSS_INTRO)
	if gift_manager != null:
		gift_manager.on_boss_intro_started()
	if buff_controller != null:
		# Freeze active buff timers during Boss Introduction and resume on BOSS_BATTLE
		buff_controller.set_timers_frozen(true)

	if castle_walls != null:
		castle_walls.clear_highlights()
	if hud != null:
		hud.set_hud_visible(false)
		hud.hide_wave_status()
		hud.hide_wave_announcement()
		hud.update_wall_prompt({"visible": false})
	if player != null:
		player.set_controls_enabled(false)
	_sync_mouse_capture()

	var boss := spawn_rat_king("RouteC", true)
	if audio != null:
		audio.set_music_ducked(false)
		audio.start_boss_music()
	boss_intro_started.emit()
	if cinematics != null:
		cinematics.start_boss_intro(boss, BOSS_SPAWN_POS, BOSS_INTRO_MARCH_POS)
	else:
		_on_boss_intro_finished()


func _on_boss_intro_finished() -> void:
	if is_terminal_state():
		return
	_set_state(GameState.BOSS_BATTLE)
	if buff_controller != null:
		buff_controller.set_timers_frozen(false)
	if hud != null:
		hud.set_hud_visible(true)
		hud.hide_wave_status()
		hud.set_boss_bar_visible(true)
		if active_boss != null and is_instance_valid(active_boss):
			hud.update_boss_health(active_boss.current_hp, active_boss.max_hp, active_boss.remaining_crowns)
			hud.update_boss_target_mode(active_boss.is_targeting_player())
		hud.update_objective(Loc.t(&"obj_defeat_boss"))
		hud.show_wave_announcement(Loc.t(&"boss_name_upper"), Loc.t(&"boss_seven_crowns"), 2.6)
	if player != null:
		player.set_controls_enabled(true)
	set_camera_view_mode(_camera_mode_before_cinematic, false)
	_acquire_gameplay_input_focus()
	if active_boss != null and is_instance_valid(active_boss):
		active_boss.start_battle_after_intro()
	if audio != null:
		audio.set_music_ducked(false)
		audio.start_boss_music()
	_sync_gift_and_buff_hud()
	boss_battle_started.emit()


# ==============================================================================
# WALL REPAIR INTERACTION
# ==============================================================================

func try_repair_targeted_wall() -> Dictionary:
	if not is_gameplay_active() or castle_walls == null or player == null:
		return {"ok": false, "reason": &"inactive"}
	if player.is_stunned():
		return {"ok": false, "reason": &"player_stunned"}
	var target := castle_walls.select_repair_target(
		player,
		is_first_person_view,
		parlor.gameplay_camera if parlor != null else null
	)
	var result := castle_walls.try_repair_or_restore(target, player)
	if hud != null:
		var prompt_state := castle_walls.update_targeting_and_highlights(
			player,
			is_first_person_view,
			parlor.gameplay_camera if parlor != null else null
		)
		hud.update_wall_prompt(prompt_state)
	return result


# ==============================================================================
# ENEMY & BOSS SPAWNING
# ==============================================================================

func _spawn_wave_enemy(enemy_type: StringName, route_name: String, safe_pos: Vector3) -> Node3D:
	if is_terminal_state():
		return null
	if enemy_type == ParlorWaveManagerScript.ENEMY_ARCHER:
		return spawn_mouse_archer(route_name, false, safe_pos, false)
	return spawn_mouse_soldier(route_name, false, safe_pos, false)


func spawn_mouse_soldier(
	route_name: String,
	tutorial_mode: bool = false,
	start_pos_override: Vector3 = Vector3.INF,
	boss_reinforcement: bool = false
) -> MouseSoldierController:
	if _enemies_container == null or not _routes.has(route_name):
		return null
	var pts: PackedVector3Array = (_routes[route_name] as PackedVector3Array).duplicate()
	if pts.is_empty():
		return null

	# Subtle tactical approach variation on flank routes during active waves so
	# North, West, East, and South walls all engage incoming attackers.
	if not tutorial_mode and (is_regular_wave_state() or current_state == GameState.BOSS_BATTLE or current_state == GameState.PLAYING):
		var variant := _spawn_route_cursor % 3
		_spawn_route_cursor += 1
		if route_name == "RouteA" and pts.size() >= 3:
			if variant == 0:
				pts[2] = Vector3(-4.8, 0.0, -0.4) # Approaches CastleSnowWall_West
			elif variant == 1:
				pts[2] = Vector3(-0.6, 0.0, -5.2) # Approaches CastleSnowWall_North
		elif route_name == "RouteB" and pts.size() >= 3:
			if variant == 0:
				pts[2] = Vector3(4.8, 0.0, -0.4) # Approaches CastleSnowWall_East
			elif variant == 1:
				pts[2] = Vector3(0.6, 0.0, -5.2) # Approaches CastleSnowWall_North

	var mouse := MouseSoldierScene.instantiate() as MouseSoldierController
	mouse.prefer_wall_gaps = false
	mouse.is_boss_reinforcement = boss_reinforcement
	_enemies_container.add_child(mouse)
	mouse.setup(
		pts,
		snow_grid,
		castle_health,
		parlor.get_arena_bounds(),
		Callable(self, "is_gameplay_active"),
		tutorial_mode
	)
	if start_pos_override.is_finite():
		var flat_p := Vector3(start_pos_override.x, 0.0, start_pos_override.z)
		if mouse.is_inside_tree():
			mouse.global_position = flat_p
		else:
			mouse.position = flat_p
		mouse.advance_waypoint_for_position(flat_p)
	if boss_reinforcement:
		_boss_reinforcement_ids[mouse.get_instance_id()] = true
	mouse.defeated.connect(_on_mouse_defeated)
	enemy_spawned.emit(mouse)
	return mouse


func spawn_mouse_archer(
	route_name: String,
	tutorial_mode: bool = false,
	start_pos_override: Vector3 = Vector3.INF,
	boss_reinforcement: bool = false
) -> MouseArcherController:
	if _enemies_container == null or not _routes.has(route_name):
		return null
	var pts: PackedVector3Array = (_routes[route_name] as PackedVector3Array).duplicate()
	if pts.is_empty():
		return null

	var archer := MouseArcherScene.instantiate() as MouseArcherController
	archer.is_boss_reinforcement = boss_reinforcement
	_enemies_container.add_child(archer)
	archer.setup(
		pts,
		snow_grid,
		castle_health,
		parlor.get_arena_bounds(),
		Callable(self, "is_gameplay_active"),
		tutorial_mode,
		_snowballs_container
	)
	if start_pos_override.is_finite():
		var flat_p := Vector3(start_pos_override.x, 0.0, start_pos_override.z)
		if archer.is_inside_tree():
			archer.global_position = flat_p
		else:
			archer.position = flat_p
		archer.advance_waypoint_for_position(flat_p)
	if boss_reinforcement:
		_boss_reinforcement_ids[archer.get_instance_id()] = true
	archer.arrow_fired.connect(func(_a: Node3D, _arr: Node3D, _tp: Vector3) -> void:
		if audio != null:
			audio.play_sfx(&"bow_shoot", randf_range(0.94, 1.08), 0.12)
	)
	archer.defeated.connect(_on_mouse_defeated)
	enemy_spawned.emit(archer)
	return archer


func spawn_rat_king(route_name: String = "RouteC", start_in_cinematic_intro: bool = false) -> RatKingController:
	if _enemies_container == null or not _routes.has(route_name):
		return null
	if active_boss != null and is_instance_valid(active_boss):
		return active_boss
	var pts: PackedVector3Array = (_routes[route_name] as PackedVector3Array).duplicate()
	if pts.is_empty():
		return null
	# Spawn boss cleanly inside wide south clearing (never forcing giant capsule through narrow gap)
	pts[0] = BOSS_SPAWN_POS

	var boss := RatKingScene.instantiate() as RatKingController
	boss.auto_free_on_defeat = false
	_enemies_container.add_child(boss)
	boss.setup(
		pts,
		snow_grid,
		castle_health,
		parlor.get_arena_bounds(),
		Callable(self, "is_gameplay_active"),
		Callable(self, "get_living_boss_reinforcement_count"),
		start_in_cinematic_intro,
		player
	)
	boss.health_changed.connect(func(cur: float, mx: float, crowns: int) -> void:
		if hud != null:
			hud.update_boss_health(cur, mx, crowns)
	)
	boss.crown_lost.connect(func(_crowns_rem: int) -> void:
		if audio != null:
			audio.play_sfx(&"boss_stun", 1.15, 0.15)
	)
	boss.phase_changed.connect(func(_prev_p: int, new_p: int) -> void:
		if hud != null:
			if new_p == RatKingController.BossPhase.PHASE_2_ROYAL_COMMAND:
				hud.show_toast(Loc.t(&"toast_boss_phase2"), 3.0)
			elif new_p == RatKingController.BossPhase.PHASE_3_THE_LAST_CROWN:
				hud.show_toast(Loc.t(&"toast_boss_phase3"), 3.2)
	)
	boss.roar_triggered.connect(func() -> void:
		if audio != null:
			audio.play_sfx(&"boss_roar", 1.0, 0.5)
	)
	boss.stunned.connect(func(_dur: float) -> void:
		if audio != null:
			audio.play_sfx(&"boss_stun", 1.0, 0.3)
		if hud != null:
			hud.show_toast(Loc.t(&"toast_boss_stunned"), 2.6)
	)
	var boss_aggro_seen_siege := [false]
	boss.aggro_changed.connect(func(new_mode: int, _tgt: Node) -> void:
		var targeting_player := (new_mode == RatKingController.TargetMode.PLAYER)
		if hud != null:
			hud.update_boss_target_mode(targeting_player)
		if not targeting_player:
			boss_aggro_seen_siege[0] = true
		elif boss_aggro_seen_siege[0]:
			if audio != null:
				audio.play_sfx(&"boss_roar", 1.12, 0.4)
			if hud != null:
				hud.show_toast(Loc.t(&"toast_boss_aggro_player"), 2.6)
	)
	boss.royal_command_requested.connect(_on_boss_royal_command)
	boss.defeated.connect(_on_rat_king_defeated)

	active_boss = boss
	_boss_has_spawned = true
	if hud != null and not start_in_cinematic_intro:
		hud.set_boss_bar_visible(true)
		hud.update_boss_health(boss.current_hp, boss.max_hp, boss.remaining_crowns)
		hud.update_boss_target_mode(boss.is_targeting_player())
		hud.update_objective(Loc.t(&"obj_defeat_boss"))
	boss_spawned.emit(boss)
	return boss


func _on_boss_royal_command(soldiers: int, archers: int) -> void:
	if is_terminal_state() or current_state != GameState.BOSS_BATTLE:
		return
	var entrances: Array[String] = ["A", "B", "C"]
	var cursor := 0
	for _s in range(soldiers):
		var ent := entrances[cursor % entrances.size()]
		cursor += 1
		var route := String(ParlorWaveManagerScript.ROUTE_FOR_ENTRANCE[ent])
		var safe := wave_manager.find_safe_spawn_position(ent) if wave_manager != null else Vector3.INF
		if wave_manager != null:
			wave_manager.trigger_entrance_warning(ent, 1.8)
		spawn_mouse_soldier(route, false, safe, true)
	for _a in range(archers):
		var ent := entrances[cursor % entrances.size()]
		cursor += 1
		var route := String(ParlorWaveManagerScript.ROUTE_FOR_ENTRANCE[ent])
		var safe := wave_manager.find_safe_spawn_position(ent) if wave_manager != null else Vector3.INF
		if wave_manager != null:
			wave_manager.trigger_entrance_warning(ent, 1.8)
		spawn_mouse_archer(route, false, safe, true)
	if hud != null and (soldiers + archers) > 0:
		hud.show_toast(Loc.t(&"toast_boss_summon"), 2.5)


func get_living_boss_reinforcement_count() -> int:
	return _boss_reinforcement_ids.size()


# ==============================================================================
# DEFEAT & VICTORY RESOLUTION
# ==============================================================================

func _on_mouse_defeated(enemy: Node3D) -> void:
	if enemy == null:
		return
	var iid := enemy.get_instance_id()
	if _defeated_enemy_ids.has(iid):
		return
	_defeated_enemy_ids[iid] = true
	_boss_reinforcement_ids.erase(iid)
	var was_intro_scout := (enemy == _intro_scout_mouse)
	if was_intro_scout:
		_intro_scout_mouse = null
		if hud != null:
			hud.hide_scout_tracker()

	# Tutorial dummy enemy is strictly isolated: never counts toward Wave 1 or campaign stats
	if bool(enemy.get("is_tutorial_mouse")):
		return

	total_defeated_enemies += 1
	var etype: Variant = enemy.get("enemy_type")
	if etype == &"archer":
		archers_defeated += 1
	else:
		soldiers_defeated += 1

	enemy_defeated.emit(total_defeated_enemies)
	_refresh_live_score()

	if wave_manager != null:
		wave_manager.notify_enemy_defeated(enemy)

	if was_intro_scout and current_state == GameState.TUTORIAL and tutorial_controller != null:
		tutorial_controller.notify_scout_defeated()


func _on_rat_king_defeated(boss: Node3D) -> void:
	# Castle destruction takes priority over victory if both reach 0 HP on the same physics tick
	if is_terminal_state() or (castle_health != null and castle_health.is_destroyed()):
		return
	_terminal_resolved = true
	boss_was_defeated = true
	_boss_reinforcement_ids.clear()
	_refresh_live_score()

	if wave_manager != null:
		wave_manager.stop_wave()
	if gift_manager != null:
		gift_manager.on_terminal_or_menu_entered()
	if buff_controller != null:
		buff_controller.clear_all_buffs()
	if snow_grid != null:
		snow_grid.set_map_ice_active(false)
	_clear_hostile_projectiles()

	# Freeze/disable ordinary mice attacks immediately; Victory Cinematic will make them retreat
	if _enemies_container != null:
		for child in _enemies_container.get_children():
			if is_instance_valid(child) and child != boss and child.is_in_group(&"mouse_enemies"):
				child.remove_from_group(&"mouse_enemies")

	player.set_controls_enabled(false)
	fireplace_heat.set_melting_active(false)
	if castle_walls != null:
		castle_walls.clear_highlights()
	if hud != null:
		hud.set_hud_visible(false)
		hud.update_wall_prompt({"visible": false})
		hud.set_boss_bar_visible(false)
		hud.update_player_stun(0.0, 3.0)
		hud.set_pause_visible(false)
		hud.hide_wave_status()
		hud.hide_wave_announcement()
		hud.hide_gift_countdown()
		hud.hide_gift_tracker()
		hud.clear_active_buffs_display()
		hud.set_unlimited_ammo_hud(false, player.get_snowball_count(), player.get_max_snowballs())

	_set_state(GameState.VICTORY_CINEMATIC)
	_sync_mouse_capture()
	if audio != null:
		audio.set_music_ducked(false)
		audio.start_music(true)
	boss_defeated.emit()

	if cinematics != null:
		cinematics.start_victory_cinematic(boss as RatKingController)
	else:
		_on_victory_cinematic_finished()


func _on_victory_cinematic_finished() -> void:
	if current_state == GameState.DEFEAT or current_state == GameState.VICTORY:
		return
	active_boss = null
	_clear_runtime_entities()
	_set_state(GameState.VICTORY)
	_sync_mouse_capture()
	_finalize_run_score(true)
	if hud != null:
		hud.set_hud_visible(false)
		hud.set_boss_bar_visible(false)
		hud.update_player_stun(0.0, 3.0)
		hud.set_pause_visible(false)
		hud.set_victory_visible(true, total_defeated_enemies, get_runtime_statistics())
	game_won.emit()


func _on_castle_destroyed() -> void:
	if current_state == GameState.DEFEAT or current_state == GameState.VICTORY:
		return
	# Even if victory cinematic somehow started on same tick, castle destruction takes priority
	_terminal_resolved = true
	if cinematics != null:
		cinematics.cancel_all()
	if wave_manager != null:
		wave_manager.stop_wave()
	if gift_manager != null:
		gift_manager.on_terminal_or_menu_entered()
	if buff_controller != null:
		buff_controller.clear_all_buffs()
	if snow_grid != null:
		snow_grid.set_map_ice_active(false)
	_clear_hostile_projectiles()

	_set_state(GameState.DEFEAT)
	player.set_controls_enabled(false)
	fireplace_heat.set_melting_active(false)
	if castle_walls != null:
		castle_walls.clear_highlights()
	_finalize_run_score(false)
	if hud != null:
		hud.update_wall_prompt({"visible": false})
		hud.set_boss_bar_visible(false)
		hud.update_player_stun(0.0, 3.0)
		hud.set_pause_visible(false)
		hud.hide_wave_status()
		hud.hide_wave_announcement()
		hud.hide_gift_countdown()
		hud.hide_gift_tracker()
		hud.clear_active_buffs_display()
		hud.set_unlimited_ammo_hud(false, player.get_snowball_count(), player.get_max_snowballs())
		hud.set_defeat_visible(true, total_defeated_enemies, get_runtime_statistics())
	_sync_mouse_capture()
	if audio != null:
		audio.stop_music()
		audio.play_sfx(&"defeat")
	game_lost.emit()


func _refresh_live_score() -> void:
	current_score = ScoreRecordsScript.compute_score(_build_score_input_dict())
	if hud != null:
		hud.update_score(current_score, maxi(best_score, current_score))


func _finalize_run_score(is_victory: bool) -> void:
	if _run_score_recorded:
		return
	_run_score_recorded = true
	var should_persist := DisplayServer.get_name() != "headless" or score_storage_path != ScoreRecordsScript.DEFAULT_PATH
	var rec := ScoreRecordsScript.record_run(_build_score_input_dict(), is_victory, score_storage_path, should_persist)
	current_score = int(rec.get("score", 0))
	best_score = int(rec.get("best_score", best_score))
	is_new_record = bool(rec.get("is_new_record", false))
	var board_raw: Variant = rec.get("leaderboard", [])
	last_leaderboard.clear()
	if board_raw is Array:
		for item in board_raw:
			if item is Dictionary:
				last_leaderboard.append(item)
	if hud != null:
		hud.update_score(current_score, best_score)


func _build_score_input_dict() -> Dictionary:
	return {
		"waves_completed": waves_completed,
		"highest_wave_reached": highest_wave_reached,
		"soldiers_defeated": soldiers_defeated,
		"archers_defeated": archers_defeated,
		"boss_defeated": boss_was_defeated,
		"walls_repaired": walls_repaired_count,
		"castle_hp": castle_health.current_hp if castle_health != null else 0.0,
		"time_seconds": gameplay_elapsed_seconds,
	}


func get_runtime_statistics() -> Dictionary:
	var wave_label := Loc.t(&"stats_wave_tutorial")
	if highest_wave_reached >= 4:
		wave_label = Loc.t(&"boss_name")
	elif highest_wave_reached >= 1:
		wave_label = Loc.t(&"stats_wave_num", [highest_wave_reached, wave_manager.get_total_wave_count() if wave_manager != null else 3])
	var live_score := current_score if _run_score_recorded else ScoreRecordsScript.compute_score(_build_score_input_dict())
	return {
		"waves_completed": waves_completed,
		"total_waves": wave_manager.get_total_wave_count() if wave_manager != null else 3,
		"highest_wave_reached": highest_wave_reached,
		"highest_wave_label": wave_label,
		"soldiers_defeated": soldiers_defeated,
		"archers_defeated": archers_defeated,
		"boss_defeated": boss_was_defeated,
		"total_defeated": total_defeated_enemies,
		"snowballs_thrown": snowballs_thrown,
		"walls_repaired": walls_repaired_count,
		"castle_hp": castle_health.current_hp if castle_health != null else 0.0,
		"castle_max_hp": castle_health.max_hp if castle_health != null else 100.0,
		"time_seconds": gameplay_elapsed_seconds,
		"score": live_score,
		"best_score": maxi(best_score, live_score),
		"is_new_record": is_new_record,
		"leaderboard": last_leaderboard.duplicate(true),
	}


# ==============================================================================
# CLEANUP HELPERS
# ==============================================================================

func _cleanup_tutorial_enemies() -> void:
	if _enemies_container == null:
		return
	for child in _enemies_container.get_children():
		if is_instance_valid(child) and bool(child.get("is_tutorial_mouse")):
			child.remove_from_group(&"mouse_enemies")
			_enemies_container.remove_child(child)
			child.queue_free()


func _clear_hostile_projectiles() -> void:
	if _snowballs_container == null:
		return
	for child in _snowballs_container.get_children():
		if is_instance_valid(child) and child.is_in_group(&"enemy_projectiles"):
			child.queue_free()


func _get_active_enemy_count() -> int:
	if _enemies_container == null:
		return 0
	var count := 0
	for child in _enemies_container.get_children():
		if is_instance_valid(child) and child.is_in_group(&"mouse_enemies"):
			count += 1
	return count


func _clear_runtime_entities() -> void:
	for container in [_enemies_container, _snowballs_container]:
		if container == null:
			continue
		for child in container.get_children():
			container.remove_child(child)
			child.queue_free()


func _set_state(next_state: GameState) -> void:
	if current_state == next_state:
		return
	var prev := current_state
	current_state = next_state
	state_changed.emit(prev, next_state)


# ==============================================================================
# CHRISTMAS BLESSINGS SIGNAL HANDLERS & HUD SYNCHRONIZATION
# ==============================================================================

func _on_player_buffs_changed() -> void:
	if buff_controller != null and snow_grid != null:
		snow_grid.set_map_ice_active(buff_controller.has_map_ice())
	if hud == null or buff_controller == null:
		return
	var unlimited := buff_controller.has_unlimited_throwing_ammo()
	var real_cnt := player.get_snowball_count() if player != null else 0
	var max_cnt := player.get_max_snowballs() if player != null else 5
	hud.set_unlimited_ammo_hud(unlimited, real_cnt, max_cnt)
	hud.update_active_buffs(buff_controller.get_active_buff_snapshots())


func _on_gift_countdown_updated(time_rem: float, interval: float, combat_ticking: bool, charging: bool) -> void:
	if hud == null:
		return
	var ag := gift_manager.active_gift if gift_manager != null else null
	var ag_def: GiftDefinitionScript = ag.definition if (ag != null and is_instance_valid(ag) and ag.is_active_in_world()) else null
	var ag_rem: float = ag.lifetime_remaining if (ag != null and is_instance_valid(ag) and ag.is_active_in_world()) else 0.0
	hud.update_gift_countdown(
		time_rem,
		interval,
		combat_ticking,
		charging,
		is_preparation_state(),
		ag_def,
		ag_rem
	)


func _on_gift_spawned(_gift: ChristmasGiftScript, def: GiftDefinitionScript, _landing_pos: Vector3) -> void:
	if hud != null and def != null and is_gameplay_active():
		if def.rarity == GiftDefinitionScript.GiftRarity.LEGENDARY:
			hud.show_toast(Loc.t(&"toast_gift_spawn_legendary"), 3.2)
		else:
			hud.show_toast(Loc.t(&"toast_gift_spawn"), 2.4)
	_sync_gift_and_buff_hud()


func _on_gift_collected(def: GiftDefinitionScript, summary: Dictionary) -> void:
	if hud == null or def == null:
		return
	match def.gift_type:
		GiftDefinitionScript.GiftType.BLUE_WINTER_RUSH:
			hud.show_toast(Loc.t(&"toast_gift_blue", [int(roundf(def.duration))]), 2.8)
		GiftDefinitionScript.GiftType.RED_ENDLESS_BLIZZARD:
			hud.show_toast(Loc.t(&"toast_gift_red", [int(roundf(def.duration))]), 2.8)
		GiftDefinitionScript.GiftType.GOLDEN_CHRISTMAS_MIRACLE:
			var defeated_n := int(summary.get("defeated_ordinary_count", 0))
			var boss_dmg := float(summary.get("boss_damage_dealt", 0.0))
			var sub := Loc.t(&"miracle_sub_clear")
			if boss_dmg > 0.5 and defeated_n > 0:
				sub = Loc.t(&"miracle_sub_both", [defeated_n, int(roundf(boss_dmg))])
			elif boss_dmg > 0.5:
				sub = Loc.t(&"miracle_sub_boss", [int(roundf(boss_dmg))])
			elif defeated_n > 0:
				sub = Loc.t(&"miracle_sub_enemies", [defeated_n])
			hud.show_miracle_announcement(Loc.t(&"gift_gold_banner"), sub, 2.8)
	hud.hide_gift_tracker()
	_sync_gift_and_buff_hud()


func _on_gift_expired(_def: GiftDefinitionScript) -> void:
	if hud != null:
		hud.hide_gift_tracker()
	_sync_gift_and_buff_hud()


func _sync_gift_and_buff_hud() -> void:
	if hud == null:
		return
	if buff_controller != null:
		hud.update_active_buffs(buff_controller.get_active_buff_snapshots())
	if gift_manager != null:
		var ag := gift_manager.active_gift
		var has_active := ag != null and is_instance_valid(ag) and ag.is_active_in_world()
		var ag_def: GiftDefinitionScript = ag.definition if has_active else null
		var ag_rem: float = ag.lifetime_remaining if has_active else 0.0
		var show_panel := is_gift_combat_state() or is_preparation_state() or has_active
		if show_panel:
			hud.update_gift_countdown(
				gift_manager.time_until_next_gift,
				gift_manager.gift_spawn_interval,
				is_gift_combat_state(),
				gift_manager.tree_stage == ChristmasGiftManagerScript.TreeMagicStage.ANTICIPATION,
				is_preparation_state(),
				ag_def,
				ag_rem
			)
		else:
			hud.hide_gift_countdown()

		var cam: Camera3D = (
			player.get_first_person_camera()
			if (is_first_person_view and player != null)
			else (parlor.gameplay_camera if parlor != null else null)
		)
		var ppos := player.global_position if (player != null and player.is_inside_tree()) else Vector3.ZERO
		hud.update_gift_tracker(ag if has_active else null, cam, ppos)
