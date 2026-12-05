extends Resource

@export var scene: PackedScene
@export var title_key: String
@export var detail_key: String
@export var model_scale := 1.0
@export var model_offset := Vector3.ZERO
@export var front_yaw := 0.0
@export var home_turn := 0.0
@export var moves: Array[StringName] = []
@export var move_labels: Array[String] = []
