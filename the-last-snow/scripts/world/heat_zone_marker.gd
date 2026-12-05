class_name HeatZoneMarker
extends Node3D

@export var heat_radius: float = 3.4
@export var is_active: bool = true


func contains_world_point(world_pos: Vector3) -> bool:
	if not is_active:
		return false
	var flat_delta := Vector2(world_pos.x - global_position.x, world_pos.z - global_position.z)
	return flat_delta.length() <= heat_radius
