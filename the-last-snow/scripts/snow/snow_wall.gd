class_name SnowWall
extends StaticBody3D

const GameConfigScript := preload("res://scripts/data/game_config.gd")

const EPSILON := 0.001

signal hp_changed(current: float, maximum: float)
signal wall_destroyed(wall: Node3D, returned_mass: float)
signal wall_melted(wall: Node3D)

@export var config: Resource

var max_hp: float = 60.0
var current_hp: float = 60.0
var initial_mass: float = 25.0
var current_mass: float = 25.0

var _snow_grid: Node = null
var _slot: Node = null
var _is_destroyed: bool = false
var _visuals: Node3D = null


func _ready() -> void:
	if config == null:
		config = GameConfigScript.new()
	collision_layer = GameConfigScript.LAYER_BUILDINGS
	collision_mask = 0
	add_to_group(&"snow_walls")
	add_to_group(&"meltable")
	_visuals = get_node_or_null("Visuals")
	_sync_visuals()


func setup(snow_grid: Node, slot: Node, cfg: Resource = null) -> void:
	_snow_grid = snow_grid
	_slot = slot
	if cfg != null:
		config = cfg
	elif config == null:
		config = GameConfigScript.new()

	max_hp = float(config.get("wall_max_hp"))
	current_hp = max_hp
	initial_mass = float(config.get("wall_cost"))
	current_mass = initial_mass
	_is_destroyed = false
	collision_layer = GameConfigScript.LAYER_BUILDINGS
	collision_mask = 0
	if not is_in_group(&"snow_walls"):
		add_to_group(&"snow_walls")
	if not is_in_group(&"meltable"):
		add_to_group(&"meltable")
	_sync_visuals()


func is_destroyed() -> bool:
	return _is_destroyed


func take_damage(amount: float) -> void:
	if _is_destroyed or amount <= 0.0:
		return
	current_hp = maxf(0.0, current_hp - amount)
	hp_changed.emit(current_hp, max_hp)
	_sync_visuals()
	if current_hp <= EPSILON:
		_destroy_by_enemies()


func apply_heat_melt(delta_seconds: float) -> float:
	if _is_destroyed or delta_seconds <= 0.0 or current_mass <= EPSILON:
		return 0.0

	var rate := float(config.get("melt_rate_wall"))
	var loss := minf(current_mass, rate * delta_seconds)
	current_mass = maxf(0.0, current_mass - loss)
	if current_mass <= EPSILON:
		loss += current_mass
		current_mass = 0.0

	var max_allowed_hp := max_hp * (current_mass / maxf(EPSILON, initial_mass))
	if current_hp > max_allowed_hp:
		current_hp = max_allowed_hp
		hp_changed.emit(current_hp, max_hp)

	_sync_visuals()

	if current_mass <= EPSILON:
		_melt_away()

	return loss


func _destroy_by_enemies() -> void:
	if _is_destroyed:
		return
	_is_destroyed = true

	var returned := 0.0
	if _snow_grid != null and is_instance_valid(_snow_grid) and current_mass > EPSILON:
		var ratio := float(config.get("wall_return_ratio"))
		var target_return := current_mass * ratio
		var planned_loss := current_mass - target_return
		var pos := global_position if is_inside_tree() else position
		returned = float(_snow_grid.call("deposit_snow", pos, target_return, 4.0))
		var unplaced := maxf(0.0, target_return - returned)
		_snow_grid.call("record_lost_snow", planned_loss + unplaced)

	current_mass = 0.0
	current_hp = 0.0
	_release_slot()
	wall_destroyed.emit(self, returned)
	if is_inside_tree():
		queue_free()


func _melt_away() -> void:
	if _is_destroyed:
		return
	_is_destroyed = true
	current_mass = 0.0
	current_hp = 0.0
	_release_slot()
	wall_melted.emit(self)
	if is_inside_tree():
		queue_free()


func _release_slot() -> void:
	if _slot != null and is_instance_valid(_slot) and _slot.has_method("release"):
		_slot.call("release")
	_slot = null


func _sync_visuals() -> void:
	if _visuals == null or max_hp <= EPSILON:
		return
	var ratio := clampf(current_hp / max_hp, 0.25, 1.0)
	_visuals.scale = Vector3(1.0, ratio, 1.0)
