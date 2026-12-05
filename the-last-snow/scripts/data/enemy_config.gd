class_name EnemyConfig
extends Resource

const TYPE_FOOTMAN := &"footman"
const TYPE_BRUTE := &"brute"

@export var enemy_type: StringName = TYPE_FOOTMAN
@export var max_hp: float = 20.0
@export var base_speed: float = 2.2
@export var attack_damage: float = 4.0
@export var attack_interval: float = 1.1
@export var hit_radius: float = 0.48
@export var visual_scale: float = 1.0
@export var is_armored: bool = false


static func create_footman() -> Resource:
	var cfg := new()
	cfg.enemy_type = TYPE_FOOTMAN
	cfg.max_hp = 20.0
	cfg.base_speed = 2.2
	cfg.attack_damage = 4.0
	cfg.attack_interval = 1.1
	cfg.hit_radius = 0.48
	cfg.visual_scale = 1.0
	cfg.is_armored = false
	return cfg


static func create_brute() -> Resource:
	var cfg := new()
	cfg.enemy_type = TYPE_BRUTE
	cfg.max_hp = 55.0
	cfg.base_speed = 1.4
	cfg.attack_damage = 10.0
	cfg.attack_interval = 1.35
	cfg.hit_radius = 0.68
	cfg.visual_scale = 1.42
	cfg.is_armored = true
	return cfg
