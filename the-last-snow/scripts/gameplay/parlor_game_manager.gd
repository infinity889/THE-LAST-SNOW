class_name ParlorGameManager
extends Node

## Central vertical-slice game state orchestrator for NUTCRACKER: THE LAST SNOW.
## Manages clean state transitions (INTRO, TUTORIAL, PLAYING, PAUSED, DEFEAT),
## wires RoomEnvironment, SnowGridSystem, WindowSnowSource, FireplaceHeatController,
## NutcrackerController, MouseSoldier spawning, CastleHealth, IntroCutsceneController,
## ParlorTutorialController, GameplayHUD, and ParlorAudioController.

const NutcrackerPlayerScene := preload("res://scenes/player/nutcracker_player.tscn")
const MouseSoldierScene := preload("res://scenes/enemies/mouse_soldier.tscn")
const RatKingScene := preload("res://scenes/enemies/rat_king.tscn")
const MAIN_MENU_SCENE_PATH := "res://menu/main_menu.tscn"
const SnowGridSystemScript := preload("res://scripts/snow/snow_grid_system.gd")
const WindowSnowSourceScript := preload("res://scripts/environment/window_snow_source.gd")
const FireplaceHeatControllerScript := preload("res://scripts/environment/fireplace_heat_controller.gd")
const CastleHealthScript := preload("res://scripts/gameplay/castle_health.gd")
const IntroCutsceneControllerScript := preload("res://scripts/cinematic/intro_cutscene_controller.gd")
const ParlorTutorialControllerScript := preload("res://scripts/gameplay/parlor_tutorial_controller.gd")
const GameplayHUDScript := preload("res://scripts/ui/gameplay_hud.gd")
const ParlorAudioControllerScript := preload("res://scripts/audio/parlor_audio_controller.gd")

enum GameState {
	INTRO,
	TUTORIAL,
	PLAYING,
	PAUSED,
	DEFEAT,
	VICTORY,
}

signal state_changed(previous_state: GameState, new_state: GameState)
signal enemy_spawned(enemy: Node3D)
signal enemy_defeated(total_defeated: int)
signal boss_spawned(boss: Node3D)
signal boss_defeated()

@export var auto_start_on_ready: bool = true
@export var default_first_person_view: bool = true
@export var max_active_enemies: int = 8
@export var reinforcement_interval: float = 6.5
@export var boss_spawn_defeated_threshold: int = 6

var current_state: GameState = GameState.INTRO
var is_first_person_view: bool = true
var total_defeated_enemies: int = 0
var active_boss: RatKingController = null
var _boss_has_spawned: bool = false

var parlor: RoomEnvironment = null
var snow_grid: SnowGridSystem = null
var window_snow: WindowSnowSource = null
var fireplace_heat: FireplaceHeatController = null
var player: NutcrackerController = null
var castle_health: CastleHealth = null
var intro_controller: IntroCutsceneController = null
var tutorial_controller: ParlorTutorialController = null
var hud: GameplayHUD = null
var audio: ParlorAudioController = null

var _state_before_pause: GameState = GameState.PLAYING
var _routes: Dictionary = {}
var _pending_spawn_queue: Array[Dictionary] = []
var _reinforcement_timer: float = 0.0
var _spawn_route_cursor: int = 0
var _enemies_container: Node3D = null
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

	_routes = parlor.get_invasion_routes()
	_player_container = parlor.get_node_or_null("Entities/Player") as Node3D
	_enemies_container = parlor.get_node_or_null("Entities/Enemies") as Node3D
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

	# 6. Audio
	audio = ParlorAudioControllerScript.new()
	audio.name = "ParlorAudioController"
	add_child(audio)

	# 7. IntroCutsceneController
	intro_controller = IntroCutsceneControllerScript.new()
	intro_controller.name = "IntroCutsceneController"
	add_child(intro_controller)
	intro_controller.configure(parlor, snow_grid, player, window_snow, fireplace_heat, audio)

	# 8. TutorialController
	tutorial_controller = ParlorTutorialControllerScript.new()
	tutorial_controller.name = "ParlorTutorialController"
	add_child(tutorial_controller)

	# 9. GameplayHUD
	hud = GameplayHUDScript.new()
	hud.name = "GameplayHUD"
	add_child(hud)

	_connect_signals()


func _connect_signals() -> void:
	intro_controller.intro_finished.connect(_on_intro_finished)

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
				hud.show_toast("Подойдите ближе к снегу, чтобы поднять снежок!", 2.2)
			&"hands_full":
				hud.show_toast("В руках уже максимум снежков (5 / 5)!", 1.8)
	)
	if player.has_signal("viewmodel_audio_cue"):
		player.viewmodel_audio_cue.connect(func(cue_name: StringName) -> void:
			audio.play_sfx(cue_name, randf_range(0.94, 1.06), 0.12)
		)

	window_snow.snow_gust_triggered.connect(func(added: float) -> void:
		audio.play_sfx(&"wind_gust", 1.0, 1.0)
		if added > 1.0 and is_gameplay_active():
			hud.show_toast("Порыв ветра занёс свежий снег у окна!", 2.6)
	)

	tutorial_controller.step_changed.connect(func(_step: int, text: String) -> void:
		if not text.is_empty():
			hud.update_objective(text)
	)
	tutorial_controller.tutorial_mouse_requested.connect(_on_tutorial_mouse_requested)
	tutorial_controller.test_group_requested.connect(_on_test_group_requested)
	tutorial_controller.tutorial_completed.connect(_on_tutorial_completed)

	hud.resume_requested.connect(func() -> void: set_paused(false))
	hud.restart_requested.connect(func(replay_intro: bool) -> void: restart_game(replay_intro))
	hud.main_menu_requested.connect(return_to_main_menu)


func start_new_game_with_intro() -> void:
	_ensure_systems_initialized()
	if is_inside_tree() and get_tree().paused:
		get_tree().paused = false

	_clear_runtime_entities()
	_pending_spawn_queue.clear()
	total_defeated_enemies = 0
	active_boss = null
	_boss_has_spawned = false
	_reinforcement_timer = 0.0
	castle_health.reset()
	tutorial_controller.reset()

	hud.set_hud_visible(false)
	hud.set_pause_visible(false)
	hud.set_defeat_visible(false)
	hud.set_victory_visible(false)
	hud.set_boss_bar_visible(false)
	hud.update_castle_health(castle_health.current_hp, castle_health.max_hp)
	hud.update_snowball(0.0, float(player.get_max_snowballs()), 1.0, false)

	_set_state(GameState.INTRO)
	_sync_mouse_capture()
	intro_controller.start_intro()


func restart_game(replay_intro: bool = false) -> void:
	_ensure_systems_initialized()
	if is_inside_tree() and get_tree().paused:
		get_tree().paused = false

	if replay_intro:
		start_new_game_with_intro()
		return

	_clear_runtime_entities()
	_pending_spawn_queue.clear()
	total_defeated_enemies = 0
	active_boss = null
	_boss_has_spawned = false
	_reinforcement_timer = 0.0
	castle_health.reset()
	tutorial_controller.reset()
	snow_grid.reset_snow()
	if hud != null:
		hud.set_victory_visible(false)
		hud.set_boss_bar_visible(false)

	# Establish clean post-intro gameplay state immediately without replaying intro
	intro_controller.has_finished = false
	intro_controller.is_playing = false
	intro_controller.has_scout_mouse_handoff = false
	intro_controller._scout_mouse_revealed = false
	intro_controller.finish_intro(true)


func is_gameplay_active() -> bool:
	return current_state == GameState.TUTORIAL or current_state == GameState.PLAYING


func set_paused(paused: bool) -> void:
	if paused:
		if not is_gameplay_active():
			return
		_state_before_pause = current_state
		_set_state(GameState.PAUSED)
		player.set_controls_enabled(false)
		hud.set_pause_visible(true)
		_sync_mouse_capture()
		if is_inside_tree():
			get_tree().paused = true
	else:
		if current_state != GameState.PAUSED:
			return
		if is_inside_tree():
			get_tree().paused = false
		hud.set_pause_visible(false)
		_set_state(_state_before_pause)
		player.set_controls_enabled(true)
		_sync_mouse_capture()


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
				"Вид от первого лица (V — переключить)" if first_person else "Изометрический вид (V — переключить)",
				2.0
			)
	_sync_mouse_capture()


func _sync_mouse_capture() -> void:
	if DisplayServer.get_name() == "headless":
		return
	if is_gameplay_active() and is_first_person_view:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	else:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _unhandled_input(event: InputEvent) -> void:
	if not _initialized:
		return
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo and ke.keycode == KEY_ESCAPE:
			if current_state == GameState.PAUSED:
				set_paused(false)
				get_viewport().set_input_as_handled()
			elif is_gameplay_active():
				set_paused(true)
				get_viewport().set_input_as_handled()
		elif ke.pressed and not ke.echo and ke.keycode == KEY_V and is_gameplay_active():
			set_camera_view_mode(not is_first_person_view, true)
			get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not _initialized or not is_gameplay_active():
		return

	if not is_first_person_view and parlor != null and player != null and parlor.has_method("update_gameplay_camera_follow"):
		parlor.update_gameplay_camera_follow(player.global_position, delta)

	# Process staggered enemy spawns (from tutorial test group)
	if not _pending_spawn_queue.is_empty():
		var still_waiting: Array[Dictionary] = []
		for item in _pending_spawn_queue:
			item["delay"] = float(item["delay"]) - delta
			if float(item["delay"]) <= 0.0:
				spawn_mouse_soldier(String(item["route"]), bool(item.get("tutorial", false)))
			else:
				still_waiting.append(item)
		_pending_spawn_queue = still_waiting

	# Gentle ongoing skirmish reinforcements during PLAYING (vertical slice loop)
	if current_state == GameState.PLAYING and _pending_spawn_queue.is_empty():
		_reinforcement_timer += delta
		if _reinforcement_timer >= reinforcement_interval:
			_reinforcement_timer = 0.0
			if _get_active_enemy_count() < max_active_enemies:
				var route_names: Array[String] = ["RouteA", "RouteB", "RouteC"]
				var rname: String = route_names[_spawn_route_cursor % route_names.size()]
				_spawn_route_cursor += 1
				spawn_mouse_soldier(rname, false)


func return_to_main_menu() -> void:
	if is_inside_tree() and get_tree().paused:
		get_tree().paused = false
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if audio != null:
		audio.stop_all()
	if is_inside_tree():
		get_tree().change_scene_to_file(MAIN_MENU_SCENE_PATH)


func spawn_mouse_soldier(
	route_name: String,
	tutorial_mode: bool = false,
	start_pos_override: Vector3 = Vector3.INF
) -> MouseSoldierController:
	if _enemies_container == null or not _routes.has(route_name):
		return null
	var pts: PackedVector3Array = _routes[route_name]
	if pts.is_empty():
		return null

	var mouse := MouseSoldierScene.instantiate() as MouseSoldierController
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
	mouse.defeated.connect(_on_mouse_defeated)
	enemy_spawned.emit(mouse)
	return mouse


func spawn_rat_king(route_name: String = "RouteC") -> RatKingController:
	if _enemies_container == null or not _routes.has(route_name):
		return null
	if active_boss != null and is_instance_valid(active_boss):
		return active_boss
	var pts: PackedVector3Array = _routes[route_name]
	if pts.is_empty():
		return null

	var boss := RatKingScene.instantiate() as RatKingController
	_enemies_container.add_child(boss)
	boss.setup(
		pts,
		snow_grid,
		castle_health,
		parlor.get_arena_bounds(),
		Callable(self, "is_gameplay_active")
	)
	boss.health_changed.connect(func(cur: float, mx: float, crowns: int) -> void:
		if hud != null:
			hud.update_boss_health(cur, mx, crowns)
	)
	boss.roar_triggered.connect(func() -> void:
		if audio != null:
			audio.play_sfx(&"boss_roar", 1.0, 0.5)
	)
	boss.stunned.connect(func(_dur: float) -> void:
		if audio != null:
			audio.play_sfx(&"boss_stun", 1.0, 0.3)
		if hud != null:
			hud.show_toast("Крысиный король оглушён! Забросайте его снежками!", 2.8)
	)
	boss.summon_requested.connect(func(count: int) -> void:
		var rnames: Array[String] = ["RouteA", "RouteB", "RouteC"]
		for i in range(count):
			spawn_mouse_soldier(rnames[i % rnames.size()], false)
		if hud != null:
			hud.show_toast("Крысиный король зовёт подкрепление!", 2.6)
	)
	boss.defeated.connect(_on_rat_king_defeated)

	active_boss = boss
	_boss_has_spawned = true
	if hud != null:
		hud.set_boss_bar_visible(true)
		hud.update_boss_health(boss.current_hp, boss.max_hp, boss.remaining_crowns)
		hud.update_objective("Одолейте Крысиного короля!")
		hud.show_toast("♛ Появился Крысиный король! Забросайте его снежками, чтобы оглушить!", 3.6)
	boss_spawned.emit(boss)
	return boss


func _on_intro_finished(_was_skipped: bool) -> void:
	_set_state(GameState.TUTORIAL)
	set_camera_view_mode(default_first_person_view, false)
	player.set_controls_enabled(true)
	hud.set_hud_visible(true)
	hud.set_pause_visible(false)
	hud.set_defeat_visible(false)
	hud.update_castle_health(castle_health.current_hp, castle_health.max_hp)
	hud.update_snowball(0.0, float(player.get_max_snowballs()), 1.0, false)
	tutorial_controller.start_tutorial()

	# Seamless handoff: if the scout mouse emerged during Scene 7, keep him alive marching toward the castle!
	if intro_controller != null and intro_controller.has_scout_mouse_handoff:
		spawn_mouse_soldier("RouteA", false, intro_controller.scout_mouse_handoff_pos)


func _on_tutorial_mouse_requested() -> void:
	# Spawn 1 tutorial Mouse Soldier at RouteC so it approaches directly in front of the player
	audio.play_sfx(&"mouse_squeak")
	spawn_mouse_soldier("RouteC", true)


func _on_test_group_requested() -> void:
	# Small vertical-slice test enemy group staggered across all 3 mouse entrances
	audio.play_sfx(&"war_drum")
	_pending_spawn_queue.append({"route": "RouteA", "delay": 0.4, "tutorial": false})
	_pending_spawn_queue.append({"route": "RouteB", "delay": 2.4, "tutorial": false})
	_pending_spawn_queue.append({"route": "RouteC", "delay": 4.6, "tutorial": false})
	_pending_spawn_queue.append({"route": "RouteA", "delay": 7.0, "tutorial": false})
	_pending_spawn_queue.append({"route": "RouteB", "delay": 9.2, "tutorial": false})


func _on_tutorial_completed() -> void:
	_set_state(GameState.PLAYING)
	hud.update_objective("Защитите игрушечный замок!")
	_reinforcement_timer = 0.0


func _on_mouse_defeated(_enemy: Node3D) -> void:
	total_defeated_enemies += 1
	enemy_defeated.emit(total_defeated_enemies)
	if (
		current_state == GameState.PLAYING
		and not _boss_has_spawned
		and total_defeated_enemies >= boss_spawn_defeated_threshold
	):
		spawn_rat_king("RouteC")


func _on_rat_king_defeated(_boss: Node3D) -> void:
	if current_state == GameState.VICTORY or current_state == GameState.DEFEAT:
		return
	active_boss = null
	_pending_spawn_queue.clear()
	# Scatter remaining mouse soldiers when their King falls
	if _enemies_container != null:
		for child in _enemies_container.get_children():
			if is_instance_valid(child) and child != _boss and child.is_in_group(&"mouse_enemies"):
				child.remove_from_group(&"mouse_enemies")
				child.queue_free()
	_set_state(GameState.VICTORY)
	player.set_controls_enabled(false)
	fireplace_heat.set_melting_active(false)
	if hud != null:
		hud.set_boss_bar_visible(false)
		hud.set_pause_visible(false)
		hud.set_victory_visible(true, total_defeated_enemies)
	_sync_mouse_capture()
	if audio != null:
		audio.play_sfx(&"victory")
	boss_defeated.emit()


func _on_castle_destroyed() -> void:
	if current_state == GameState.DEFEAT or current_state == GameState.VICTORY:
		return
	_set_state(GameState.DEFEAT)
	_pending_spawn_queue.clear()
	player.set_controls_enabled(false)
	fireplace_heat.set_melting_active(false)
	hud.set_boss_bar_visible(false)
	hud.set_pause_visible(false)
	hud.set_defeat_visible(true, total_defeated_enemies)
	_sync_mouse_capture()
	audio.play_sfx(&"defeat")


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
