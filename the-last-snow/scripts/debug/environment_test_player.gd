extends CharacterBody3D

## Minimal temporary debug capsule controller for validating environment scale,
## floor movement, furniture collisions, and arena containment.
## Not intended for production gameplay or release builds.

@export var move_speed: float = 6.5
@export var gravity: float = 22.0


func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= gravity * delta
	else:
		velocity.y = 0.0

	var input_vec := Vector2.ZERO
	if Input.is_action_pressed("move_right"):
		input_vec.x += 1.0
	if Input.is_action_pressed("move_left"):
		input_vec.x -= 1.0
	if Input.is_action_pressed("move_down"):
		input_vec.y += 1.0
	if Input.is_action_pressed("move_up"):
		input_vec.y -= 1.0

	var move_dir := Vector3.ZERO
	if input_vec.length_squared() > 0.001:
		input_vec = input_vec.normalized()
		var cam := get_viewport().get_camera_3d()
		if cam != null:
			var forward := -cam.global_basis.z
			forward.y = 0.0
			if forward.length_squared() < 0.001:
				forward = Vector3.FORWARD
			forward = forward.normalized()
			var right := cam.global_basis.x
			right.y = 0.0
			right = right.normalized()
			move_dir = (right * input_vec.x - forward * input_vec.y).normalized()
		else:
			move_dir = Vector3(input_vec.x, 0.0, input_vec.y)

	velocity.x = move_dir.x * move_speed
	velocity.z = move_dir.z * move_speed
	move_and_slide()
