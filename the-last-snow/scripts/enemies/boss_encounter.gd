class_name BossEncounter
extends Node3D

const GameConfigScript := preload("res://scripts/data/game_config.gd")
const GameManagerScript := preload("res://scripts/core/game_manager.gd")
const MouseKingScene := preload("res://scenes/enemies/mouse_king.tscn")

const BOSS_SPAWN_POS := Vector3(0.0, 0.0, 7.2)
const INTRO_DURATION := 2.5

signal intro_started()
signal intro_completed()
signal slipper_thrown()

@export var game_manager_path: NodePath
@export var snow_grid_path: NodePath
@export var base_path: NodePath
@export var player_path: NodePath
@export var wave_manager_path: NodePath
@export var enemies_root_path: NodePath

var _game_manager: Node = null
var _snow_grid: Node = null
var _base: Node3D = null
var _player: Node3D = null
var _wave_manager: Node = null
var _enemies_root: Node = null

var _active_boss: Node3D = null
var _intro_active: bool = false
var _intro_elapsed: float = 0.0
var _slipper_node: Node3D = null
var _dropped_crowns: Array[Node3D] = []


func _ready() -> void:
	if not game_manager_path.is_empty():
		_game_manager = get_node_or_null(game_manager_path)
	if not snow_grid_path.is_empty():
		_snow_grid = get_node_or_null(snow_grid_path)
	if not base_path.is_empty():
		var b := get_node_or_null(base_path)
		if b is Node3D:
			_base = b as Node3D
	if not player_path.is_empty():
		var p := get_node_or_null(player_path)
		if p is Node3D:
			_player = p as Node3D
	if not wave_manager_path.is_empty():
		_wave_manager = get_node_or_null(wave_manager_path)
	if not enemies_root_path.is_empty():
		_enemies_root = get_node_or_null(enemies_root_path)

	if _game_manager != null and not _game_manager.is_connected("state_changed", _on_game_state_changed):
		_game_manager.connect("state_changed", _on_game_state_changed)


func _process(delta: float) -> void:
	if _intro_active:
		step_intro(delta)


func get_active_boss() -> Node3D:
	if _active_boss != null and not is_instance_valid(_active_boss):
		_active_boss = null
	return _active_boss


func step_intro(delta: float) -> void:
	if not _intro_active or delta <= 0.0:
		return
	_intro_elapsed += delta
	var t := clampf(_intro_elapsed / INTRO_DURATION, 0.0, 1.0)
	if _slipper_node != null and is_instance_valid(_slipper_node):
		var start_p := Vector3(-11.0, 4.5, 4.0)
		var end_p := BOSS_SPAWN_POS + Vector3(0.0, 1.4, 0.0)
		var pos := start_p.lerp(end_p, t)
		pos.y += sin(t * PI) * 2.2
		_slipper_node.global_position = pos
		_slipper_node.rotation.y += delta * 9.0
		_slipper_node.rotation.x += delta * 6.0

	if _intro_elapsed >= INTRO_DURATION:
		_finish_intro()


func skip_intro() -> void:
	if _intro_active:
		_finish_intro()


func reset() -> void:
	_intro_active = false
	_intro_elapsed = 0.0
	if _slipper_node != null and is_instance_valid(_slipper_node):
		_slipper_node.queue_free()
	_slipper_node = null
	for c in _dropped_crowns:
		if is_instance_valid(c):
			c.queue_free()
	_dropped_crowns.clear()
	if _active_boss != null and is_instance_valid(_active_boss):
		_active_boss.queue_free()
	_active_boss = null


func _on_game_state_changed(_prev: int, new_state: int) -> void:
	if new_state == GameManagerScript.State.BOSS_INTRO:
		_begin_boss_intro()


func _begin_boss_intro() -> void:
	if get_active_boss() != null:
		return

	var boss: Node3D = MouseKingScene.instantiate()
	var parent_node: Node = _enemies_root if _enemies_root != null else self
	parent_node.add_child(boss)
	boss.position = BOSS_SPAWN_POS
	if boss.is_inside_tree():
		boss.global_position = BOSS_SPAWN_POS

	var cfg: Resource = _game_manager.get("config") if _game_manager != null else GameConfigScript.new()
	boss.call("setup", _snow_grid, _base, _game_manager, cfg)
	boss.connect("crowns_changed", _on_boss_crowns_changed)
	boss.connect("summon_requested", _on_boss_summon_requested)
	boss.connect("defeated", _on_boss_defeated)
	_active_boss = boss

	if _game_manager != null:
		_game_manager.emit_signal("boss_crowns_changed", 7)

	_spawn_marie_slipper()
	_intro_active = true
	_intro_elapsed = 0.0
	intro_started.emit()
	slipper_thrown.emit()


func _finish_intro() -> void:
	_intro_active = false
	if _slipper_node != null and is_instance_valid(_slipper_node):
		_slipper_node.queue_free()
	_slipper_node = null

	if _player != null and is_instance_valid(_player) and _player.has_method("unlock_sword"):
		_player.call("unlock_sword", true)

	if _active_boss != null and is_instance_valid(_active_boss):
		_active_boss.call("begin_fight")

	if _game_manager != null:
		_game_manager.call("transition_to", GameManagerScript.State.BOSS_FIGHT)
	intro_completed.emit()


func _on_boss_crowns_changed(remaining: int, dropped_now: int) -> void:
	if _game_manager != null:
		_game_manager.emit_signal("boss_crowns_changed", remaining)
	var origin := _active_boss.global_position if _active_boss != null and is_instance_valid(_active_boss) else Vector3.ZERO
	_spawn_dropped_crowns(origin, dropped_now)


func _on_boss_summon_requested(count: int) -> void:
	if _wave_manager == null or not is_instance_valid(_wave_manager):
		return
	var route_ids: Array[StringName] = [&"A", &"B", &"C"]
	for i in range(count):
		_wave_manager.call("spawn_enemy", &"footman", route_ids[i % route_ids.size()], false)


func _on_boss_defeated() -> void:
	# Scatter all remaining summoned mice immediately (GDD §12)
	if _enemies_root != null and is_instance_valid(_enemies_root):
		for child in _enemies_root.get_children():
			if is_instance_valid(child) and child != _active_boss and child.is_in_group(&"enemies"):
				child.remove_from_group(&"enemies")
				child.remove_from_group(&"damageable")
				child.queue_free()

	if _game_manager != null:
		_game_manager.call("finish_game", true, GameManagerScript.REASON_BOSS_DEFEATED)


func _spawn_marie_slipper() -> void:
	if _slipper_node != null and is_instance_valid(_slipper_node):
		_slipper_node.queue_free()
	var slipper := Node3D.new()
	slipper.name = "MarieSlipper"
	var body := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.32, 0.24, 0.68)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.95, 0.72, 0.76, 1.0)
	mat.emission_enabled = true
	mat.emission = Color(0.95, 0.72, 0.76, 1.0)
	mat.emission_energy_multiplier = 0.35
	mesh.material = mat
	body.mesh = mesh
	slipper.add_child(body)
	add_child(slipper)
	slipper.global_position = Vector3(-11.0, 4.5, 4.0)
	_slipper_node = slipper


func _spawn_dropped_crowns(origin: Vector3, count: int) -> void:
	var crown_mesh := CylinderMesh.new()
	crown_mesh.top_radius = 0.22
	crown_mesh.bottom_radius = 0.16
	crown_mesh.height = 0.2
	var gold_mat := StandardMaterial3D.new()
	gold_mat.albedo_color = GameConfigScript.COLOR_GOLD
	gold_mat.metallic = 0.65
	gold_mat.roughness = 0.28
	crown_mesh.material = gold_mat

	for i in range(count):
		var angle := float(_dropped_crowns.size() + i) * 1.15
		var offset := Vector3(cos(angle) * 1.4, 0.12, sin(angle) * 1.4)
		var prop := MeshInstance3D.new()
		prop.mesh = crown_mesh
		add_child(prop)
		prop.global_position = Vector3(origin.x + offset.x, 0.12, origin.z + offset.z)
		prop.rotation_degrees.z = 28.0
		_dropped_crowns.append(prop)
