class_name IcePatch
extends Node3D

const SnowGridScript := preload("res://scripts/snow/snow_grid.gd")

signal ice_melted(patch: Node3D)

var _snow_grid: Node = null
var _slot: Node = null
var _owned_cells: PackedInt32Array = PackedInt32Array()
var _is_melted: bool = false


func _ready() -> void:
	add_to_group(&"ice_patches")


func setup(snow_grid: Node, slot: Node, radius: float = 1.15, ice_mass: float = 15.0) -> void:
	_snow_grid = snow_grid
	_slot = slot
	_is_melted = false
	if not is_in_group(&"ice_patches"):
		add_to_group(&"ice_patches")

	if _snow_grid == null:
		return

	var pos := global_position if is_inside_tree() else position
	if _slot is Node3D:
		pos = (_slot as Node3D).global_position if (_slot as Node3D).is_inside_tree() else (_slot as Node3D).position

	_owned_cells = _snow_grid.call("set_ice_patch", pos, radius, ice_mass)
	if not _snow_grid.is_connected("snow_cells_changed", _on_snow_cells_changed):
		_snow_grid.connect("snow_cells_changed", _on_snow_cells_changed)

	if _owned_cells.is_empty():
		_finish_melted()


func is_melted() -> bool:
	return _is_melted


func _on_snow_cells_changed(_dirty_indices: PackedInt32Array) -> void:
	if _is_melted or _snow_grid == null or not is_instance_valid(_snow_grid):
		return
	for idx in _owned_cells:
		if int(_snow_grid.call("get_surface_at_index", idx)) == SnowGridScript.SurfaceType.ICE:
			return
	_finish_melted()


func _finish_melted() -> void:
	if _is_melted:
		return
	_is_melted = true
	if _snow_grid != null and is_instance_valid(_snow_grid):
		if _snow_grid.is_connected("snow_cells_changed", _on_snow_cells_changed):
			_snow_grid.disconnect("snow_cells_changed", _on_snow_cells_changed)
	if _slot != null and is_instance_valid(_slot) and _slot.has_method("release"):
		_slot.call("release")
	_slot = null
	ice_melted.emit(self)
	if is_inside_tree():
		queue_free()
