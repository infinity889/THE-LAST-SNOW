class_name WaveConfig
extends Resource

const EnemyConfigScript := preload("res://scripts/data/enemy_config.gd")

@export var wave_index: int = 1
@export var warning_duration: float = 4.5
@export var routes: Array[StringName] = []
## Each group is {"route": StringName, "type": StringName, "count": int, "delay": float, "spacing": float}
@export var groups: Array[Dictionary] = []


func get_total_enemy_count() -> int:
	var total := 0
	for g in groups:
		total += int(g.get("count", 0))
	return total


static func create_default_p0_waves() -> Array[Resource]:
	var w1 := new()
	w1.wave_index = 1
	w1.warning_duration = 4.5
	w1.routes = [&"A"]
	w1.groups = [
		{"route": &"A", "type": EnemyConfigScript.TYPE_FOOTMAN, "count": 4, "delay": 0.0, "spacing": 0.85},
		{"route": &"A", "type": EnemyConfigScript.TYPE_FOOTMAN, "count": 4, "delay": 9.0, "spacing": 0.8},
		{"route": &"A", "type": EnemyConfigScript.TYPE_FOOTMAN, "count": 4, "delay": 9.0, "spacing": 0.75},
	]

	var w2 := new()
	w2.wave_index = 2
	w2.warning_duration = 4.5
	w2.routes = [&"A", &"B"]
	w2.groups = [
		{"route": &"A", "type": EnemyConfigScript.TYPE_FOOTMAN, "count": 5, "delay": 0.0, "spacing": 0.75},
		{"route": &"B", "type": EnemyConfigScript.TYPE_FOOTMAN, "count": 4, "delay": 5.5, "spacing": 0.75},
		{"route": &"B", "type": EnemyConfigScript.TYPE_BRUTE, "count": 1, "delay": 1.2, "spacing": 1.2},
		{"route": &"A", "type": EnemyConfigScript.TYPE_FOOTMAN, "count": 5, "delay": 8.0, "spacing": 0.7},
		{"route": &"A", "type": EnemyConfigScript.TYPE_BRUTE, "count": 1, "delay": 1.2, "spacing": 1.2},
		{"route": &"B", "type": EnemyConfigScript.TYPE_FOOTMAN, "count": 4, "delay": 7.0, "spacing": 0.7},
		{"route": &"B", "type": EnemyConfigScript.TYPE_BRUTE, "count": 1, "delay": 1.2, "spacing": 1.2},
	]

	var w3 := new()
	w3.wave_index = 3
	w3.warning_duration = 4.5
	w3.routes = [&"A", &"B", &"C"]
	w3.groups = [
		{"route": &"A", "type": EnemyConfigScript.TYPE_FOOTMAN, "count": 5, "delay": 0.0, "spacing": 0.7},
		{"route": &"C", "type": EnemyConfigScript.TYPE_FOOTMAN, "count": 4, "delay": 4.5, "spacing": 0.7},
		{"route": &"C", "type": EnemyConfigScript.TYPE_BRUTE, "count": 1, "delay": 1.0, "spacing": 1.2},
		{"route": &"B", "type": EnemyConfigScript.TYPE_FOOTMAN, "count": 5, "delay": 6.5, "spacing": 0.65},
		{"route": &"B", "type": EnemyConfigScript.TYPE_BRUTE, "count": 1, "delay": 1.0, "spacing": 1.2},
		{"route": &"A", "type": EnemyConfigScript.TYPE_FOOTMAN, "count": 5, "delay": 7.0, "spacing": 0.65},
		{"route": &"A", "type": EnemyConfigScript.TYPE_BRUTE, "count": 1, "delay": 1.0, "spacing": 1.2},
		{"route": &"C", "type": EnemyConfigScript.TYPE_FOOTMAN, "count": 5, "delay": 6.5, "spacing": 0.65},
		{"route": &"C", "type": EnemyConfigScript.TYPE_BRUTE, "count": 1, "delay": 1.0, "spacing": 1.2},
	]

	return [w1, w2, w3]
