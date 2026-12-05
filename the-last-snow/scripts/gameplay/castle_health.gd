class_name CastleHealth
extends Node

## Manages the mechanical toy castle's health, damage effects, and defeat trigger.

signal health_changed(current: float, maximum: float)
signal damaged(amount: float, current: float, maximum: float)
signal destroyed()

@export var max_hp: float = 100.0
@export var castle_position: Vector3 = Vector3.ZERO
@export var attack_radius: float = 2.45

var current_hp: float = 100.0
var is_destroyed_flag: bool = false

var _damage_origin: Vector3 = Vector3(0.0, 1.55, 1.15)
var _hit_particles: CPUParticles3D = null


func _ready() -> void:
	reset()


func configure_from_environment(parlor: Node) -> void:
	if parlor == null:
		return
	if parlor.has_method("get_marker_position"):
		var ct: Vector3 = parlor.call("get_marker_position", "Castle_Target")
		castle_position = Vector3(ct.x, 0.0, ct.z)
		var dmg_pos: Vector3 = parlor.call("get_marker_position", "Castle_Damage_Effect_Origin")
		if dmg_pos != Vector3.ZERO:
			_damage_origin = dmg_pos
	_ensure_hit_particles(parlor)


func take_damage(amount: float) -> void:
	if is_destroyed_flag or amount <= 0.0:
		return
	current_hp = maxf(0.0, current_hp - amount)
	_play_damage_fx()
	damaged.emit(amount, current_hp, max_hp)
	health_changed.emit(current_hp, max_hp)
	if current_hp <= 0.001:
		current_hp = 0.0
		is_destroyed_flag = true
		destroyed.emit()


func is_destroyed() -> bool:
	return is_destroyed_flag


func reset() -> void:
	current_hp = max_hp
	is_destroyed_flag = false
	health_changed.emit(current_hp, max_hp)


func _ensure_hit_particles(parent_node: Node) -> void:
	if _hit_particles != null and is_instance_valid(_hit_particles):
		return
	var effects_root := parent_node.get_node_or_null("Effects") as Node3D
	var host: Node = effects_root if effects_root != null else parent_node

	var chip := BoxMesh.new()
	chip.size = Vector3(0.14, 0.14, 0.14)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.95, 0.72, 0.3, 1.0)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.55, 0.2, 1.0)
	mat.emission_energy_multiplier = 0.9
	chip.material = mat

	_hit_particles = CPUParticles3D.new()
	_hit_particles.name = "CastleDamageParticles"
	_hit_particles.one_shot = true
	_hit_particles.explosiveness = 0.9
	_hit_particles.emitting = false
	_hit_particles.amount = 14
	_hit_particles.lifetime = 0.5
	_hit_particles.mesh = chip
	_hit_particles.direction = Vector3(0.0, 1.0, 0.4)
	_hit_particles.spread = 70.0
	_hit_particles.gravity = Vector3(0.0, -9.8, 0.0)
	_hit_particles.initial_velocity_min = 2.0
	_hit_particles.initial_velocity_max = 4.6
	host.add_child(_hit_particles)
	_hit_particles.global_position = _damage_origin


func _play_damage_fx() -> void:
	if _hit_particles != null and is_instance_valid(_hit_particles):
		_hit_particles.global_position = _damage_origin
		_hit_particles.restart()
		_hit_particles.emitting = true
