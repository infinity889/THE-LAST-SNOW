class_name GameConfig
extends Resource

## Shared palette from GDD §14.1
const COLOR_SNOW := Color("#E5F1FA")
const COLOR_ICE := Color("#83B4D4")
const COLOR_COAT := Color("#A83B40")
const COLOR_GOLD := Color("#D4AC62")
const COLOR_WOOD := Color("#684733")
const COLOR_SHADOW := Color("#202B3B")

## Named 3D physics layer bits matching project.godot [layer_names]
const LAYER_WORLD := 1 << 0
const LAYER_PLAYER := 1 << 1
const LAYER_ENEMIES := 1 << 2
const LAYER_BUILDINGS := 1 << 3
const LAYER_PROJECTILES := 1 << 4
const LAYER_ZONES := 1 << 5

@export_group("Arena & Grid")
@export var arena_size: Vector2 = Vector2(24.0, 18.0)
@export var grid_columns: int = 48
@export var grid_rows: int = 36
@export var cell_size: float = 0.5
@export var snow_cell_capacity: float = 0.75
@export var environment_tick_interval: float = 0.25

@export_group("Session")
@export var base_max_hp: float = 100.0
@export var night_time_limit_sec: float = 480.0

@export_group("Snow Economy")
@export var initial_snow: float = 300.0
@export var snowball_max_mass: float = 100.0
@export var snowball_min_launch_mass: float = 10.0
@export var wall_cost: float = 25.0
@export var wall_max_hp: float = 60.0
@export var wall_return_ratio: float = 0.60
@export var ice_cost: float = 15.0
@export var projectile_return_ratio: float = 0.50
@export var emergency_threshold: float = 20.0
@export var emergency_target: float = 30.0
@export var emergency_rate_per_sec: float = 5.0

@export_group("Melt Rates (units/sec)")
@export var melt_rate_snowball: float = 4.0
@export var melt_rate_wall: float = 2.0
@export var melt_rate_cell: float = 1.0

@export_group("Speeds & Limits")
@export var player_base_speed: float = 4.5
@export var mouse_snow_min_speed_ratio: float = 0.45
@export var max_walls: int = 4
@export var max_ice_patches: int = 3
@export var max_active_projectiles: int = 3
@export var max_active_enemies: int = 28
