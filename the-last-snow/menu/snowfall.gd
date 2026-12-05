extends Control

var flakes := PackedVector3Array()
var elapsed := 0.0

func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 821
	for i in 58:
		var x := rng.randf_range(0.38, 1.0) if i < 42 else rng.randf()
		flakes.append(Vector3(x, rng.randf(), rng.randf_range(0.65, 2.25)))

func _process(delta: float) -> void:
	elapsed += delta
	queue_redraw()

func _draw() -> void:
	for flake in flakes:
		var x := flake.x * size.x + sin(elapsed * 0.42 + flake.y * TAU) * 18.0
		var y := fposmod(flake.y * size.y + elapsed * (8.0 + flake.z * 8.0), size.y)
		var fade := smoothstep(0.0, 36.0, y) * smoothstep(0.0, 36.0, size.y - y)
		var alpha := (0.15 + flake.z * 0.10) * fade
		draw_circle(Vector2(x, y), flake.z, Color(0.85, 0.94, 1.0, alpha), true, -1.0, true)
