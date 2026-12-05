class_name ArenaRoute
extends Node3D

@export var route_id: StringName = &"A"


func get_spawn_position() -> Vector3:
	var points := get_world_waypoints()
	if points.is_empty():
		return global_position
	return points[0]


func get_world_waypoints() -> PackedVector3Array:
	var points := PackedVector3Array()
	for child in get_children():
		if child is Marker3D:
			points.append((child as Marker3D).global_position)
	return points
