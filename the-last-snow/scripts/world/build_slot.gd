class_name BuildSlot
extends Node3D

@export var slot_id: StringName = &""
@export var allow_wall: bool = true
@export var allow_ice: bool = true

var occupied_structure: Node = null


func is_occupied() -> bool:
	if occupied_structure != null and not is_instance_valid(occupied_structure):
		occupied_structure = null
	return occupied_structure != null


func occupy(structure: Node) -> void:
	occupied_structure = structure


func release() -> void:
	occupied_structure = null
