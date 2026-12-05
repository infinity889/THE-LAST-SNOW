class_name SnowGlobe
extends "res://scripts/world/snow_globe_marker.gd"

const GameConfigScript := preload("res://scripts/data/game_config.gd")

signal emergency_refill_changed(active: bool)

@export var snow_grid_path: NodePath
@export var game_manager_path: NodePath
@export var config: Resource

var external_recoverable_snow_provider: Callable = Callable()

var _snow_grid: Node = null
var _game_manager: Node = null
var _accumulator: float = 0.0
var _is_refilling: bool = false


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


func is_refilling() -> bool:
	return _is_refilling


func reset_state() -> void:
	_accumulator = 0.0
	if _is_refilling:
		_is_refilling = false
		emergency_refill_changed.emit(false)


func _process(delta: float) -> void:
	tick_refill(delta)


func tick_refill(delta: float) -> void:
	if delta <= 0.0 or _snow_grid == null:
		return
	if _game_manager != null and not bool(_game_manager.call("is_gameplay_active")):
		return

	if config == null:
		config = GameConfigScript.new()

	var interval := maxf(0.05, float(config.get("environment_tick_interval")))
	_accumulator += delta
	while _accumulator >= interval:
		_accumulator -= interval
		_step_refill(interval)


func _step_refill(step_dt: float) -> void:
	var threshold := float(config.get("emergency_threshold"))
	var target := float(config.get("emergency_target"))
	var rate := float(config.get("emergency_rate_per_sec"))

	var total_available := _get_total_recoverable_snow()

	if not _is_refilling and total_available < threshold:
		_is_refilling = true
		emergency_refill_changed.emit(true)

	if not _is_refilling:
		return

	if total_available >= target:
		_is_refilling = false
		emergency_refill_changed.emit(false)
		return

	var needed := target - total_available
	var to_add := minf(rate * step_dt, needed)
	if to_add <= 0.0:
		return

	var spawn_pos := global_position if is_inside_tree() else position
	var placed := float(_snow_grid.call("deposit_snow", spawn_pos, to_add, safe_radius))
	if placed > 0.0:
		_snow_grid.call("record_generated_snow", placed)

	if _get_total_recoverable_snow() >= target - 0.01:
		_is_refilling = false
		emergency_refill_changed.emit(false)


func _get_total_recoverable_snow() -> float:
	var floor_snow := float(_snow_grid.call("get_total_floor_snow"))
	var external := 0.0
	if external_recoverable_snow_provider.is_valid():
		external = maxf(0.0, float(external_recoverable_snow_provider.call()))
	return floor_snow + external
