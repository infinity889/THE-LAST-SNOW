class_name CastleBase
extends Node3D

signal hp_changed(current: float, maximum: float)
signal destroyed()

@export var max_hp: float = 100.0
@export var attack_radius: float = 1.9

var current_hp: float = 100.0
var _is_destroyed: bool = false


func _ready() -> void:
	reset()


func take_damage(amount: float) -> void:
	if _is_destroyed or amount <= 0.0:
		return
	current_hp = maxf(0.0, current_hp - amount)
	hp_changed.emit(current_hp, max_hp)
	if current_hp <= 0.0:
		_is_destroyed = true
		destroyed.emit()


func is_destroyed() -> bool:
	return _is_destroyed


func reset() -> void:
	current_hp = max_hp
	_is_destroyed = false
	hp_changed.emit(current_hp, max_hp)
