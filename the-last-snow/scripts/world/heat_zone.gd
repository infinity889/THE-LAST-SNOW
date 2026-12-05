class_name HeatZone
extends "res://scripts/world/heat_zone_marker.gd"

const GameConfigScript := preload("res://scripts/data/game_config.gd")

const GROUP_MELTABLE := &"meltable"
const METHOD_APPLY_MELT := &"apply_heat_melt"

@export var snow_grid_path: NodePath
@export var game_manager_path: NodePath
@export var config: Resource

var _snow_grid: Node = null
var _game_manager: Node = null
var _accumulator: float = 0.0


func _ready() -> void:
	if config == null:
		config = GameConfigScript.new()
	if _snow_grid == null and not snow_grid_path.is_empty():
		_snow_grid = get_node_or_null(snow_grid_path)
	if _game_manager == null and not game_manager_path.is_empty():
		_game_manager = get_node_or_null(game_manager_path)


func setup(snow_grid: Node, game_manager: Node, cfg: Resource = null) -> void:
	_snow_grid = snow_grid
	_game_manager = game_manager
	if cfg != null:
		config = cfg
	elif config == null:
		config = GameConfigScript.new()


func _process(delta: float) -> void:
	tick_heat(delta)


func tick_heat(delta: float) -> void:
	if not is_active or delta <= 0.0 or _snow_grid == null:
		return
	if _game_manager != null and not bool(_game_manager.call("is_gameplay_active")):
		return

	if config == null:
		config = GameConfigScript.new()

	var interval := maxf(0.05, float(config.get("environment_tick_interval")))
	_accumulator += delta
	while _accumulator >= interval:
		_accumulator -= interval
		_apply_melt_step(interval)


func _apply_melt_step(step_dt: float) -> void:
	var cell_rate := float(config.get("melt_rate_cell"))
	_snow_grid.call("melt_snow", global_position, heat_radius, cell_rate * step_dt)

	if not is_inside_tree():
		return

	for node in get_tree().get_nodes_in_group(GROUP_MELTABLE):
		if not is_instance_valid(node) or not (node is Node3D):
			continue
		if not node.has_method(METHOD_APPLY_MELT):
			continue
		if contains_world_point((node as Node3D).global_position):
			var melted := float(node.call(METHOD_APPLY_MELT, step_dt))
			if melted > 0.0:
				_snow_grid.call("record_melted_external", melted)
