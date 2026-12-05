extends Control

const Entry := preload("res://menu/cast_entry.gd")
const MAIN := -1
const RIM := Color("#ffc17c")

var cast: Array[Entry] = []
var models: Array[Node3D] = []
var pivots: Array[Node3D] = []
var players: Array[AnimationPlayer] = []
var skeletons: Array[Skeleton3D] = []
var poses: Array[Dictionary] = []
var camera := Camera3D.new()
var camera_target := Vector3(0.0, 0.49, 0.0)
var world: SubViewport
var featured := MAIN
var angle := 0.0
var desired_angle := 0.0
var clock := 0.0
var ambient_motion := true:
	set(enabled):
		if ambient_motion == enabled:
			return
		ambient_motion = enabled
		if is_node_ready() and move == &"" and featured != MAIN:
			for index in models.size():
				_idle(index)
var move := &""
var scene_tween: Tween
var flash := OmniLight3D.new()


func _ready() -> void:
	var display := SubViewportContainer.new()
	display.stretch = true
	display.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(display)
	display.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	world = SubViewport.new()
	world.own_world_3d = true
	world.transparent_bg = true
	world.msaa_3d = Viewport.MSAA_2X
	display.add_child(world)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	var ambient := Environment.new()
	ambient.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	ambient.ambient_light_color = Color("#bacadc")
	ambient.ambient_light_energy = 0.75
	camera.environment = ambient
	world.add_child(camera)
	_light(Vector3(-43, -32, 0), Color("#ffe4bb"), 1.20)
	_light(Vector3(-19, 48, 0), Color("#afd8ff"), 0.64)
	_light(Vector3(-29, 159, 0), Color("#ffd39a"), 0.88)
	flash.position = Vector3(0.0, 0.74, 0.45)
	flash.light_color = RIM
	flash.light_energy = 0.0
	flash.omni_range = 1.5
	world.add_child(flash)
	add_child(sparks)
	sparks.draw.connect(_burst)
	add_child(clash)
	clash.stream = preload("res://menu/clash.wav")
	clash.bus = &"SFX"
	for entry in cast:
		_add_actor(entry)
	reset()


func _light(angles: Vector3, tint: Color, energy: float) -> void:
	var light := DirectionalLight3D.new()
	light.rotation_degrees = angles
	light.light_color = tint
	light.light_energy = energy
	world.add_child(light)


func _add_actor(entry: Entry) -> void:
	var pivot := Node3D.new()
	world.add_child(pivot)
	var model := entry.scene.instantiate() as Node3D
	pivot.add_child(model)
	model.scale = Vector3.ONE * entry.model_scale
	model.position = entry.model_offset
	pivots.append(pivot)
	models.append(model)
	var player := model.find_children("*", "AnimationPlayer", true, false)
	players.append(player[0] as AnimationPlayer if not player.is_empty() else null)
	var skeleton := model.find_children("*", "Skeleton3D", true, false)
	var rig := skeleton[0] as Skeleton3D if not skeleton.is_empty() else null
	skeletons.append(rig)
	var rest := {}
	if rig:
		for bone_name in [&"Chest", &"Heads", &"Heads_R", &"Heads_L", &"Cape", &"CapeHem"]:
			var bone := rig.find_bone(bone_name)
			if bone != -1:
				rest[bone_name] = [bone, rig.get_bone_pose_rotation(bone)]
	poses.append(rest)
	if rig and entry.title_key == "hero" and rig.find_bone("hand.R") >= 0:
		var grip := BoneAttachment3D.new()
		rig.add_child(grip)
		grip.bone_name = "hand.R"
		var blade := preload("res://assets/models/characters/nutcracker_sword.glb").instantiate() as Node3D
		grip.add_child(blade)
		var hand := rig.get_bone_global_rest(rig.find_bone("hand.R"))
		
		blade.position = Vector3(0,.037,0)
		blade.basis = hand.basis.orthonormalized().inverse()*Basis(Vector3.UP,-.98)*Basis(Vector3.RIGHT,-.98)


func _process(delta: float) -> void:
	if ambient_motion and move != &"Duel":
		clock += delta
	if featured == MAIN and models.size() >= 2:
		if move == &"" and (ambient_motion or size != last_size): _duel(0)
		return
	angle = lerp_angle(angle, desired_angle, 1.0 - exp(-8.0 * delta)) if ambient_motion else desired_angle
	for index in models.size():
		if not pivots[index].visible:
			continue
		var entry := cast[index]
		var sway := 0.036 * sin(clock * 0.75 + index * 1.7) if ambient_motion else 0.0
		var yaw := deg_to_rad(entry.front_yaw + entry.home_turn) + sway
		if featured == index:
			yaw = deg_to_rad(entry.front_yaw) + angle + sway
			if move == &"Ram":
				yaw = -0.12
		models[index].rotation.y = yaw
		if move == &"" and ambient_motion and (players[index] == null or not players[index].has_animation("idle")):
			_idle_pose(index)
	if featured >= 0 and move == &"Ram":
		var shift := _root_x(featured)
		camera_target.x = 0.19 * shift + 0.39
		_look()
	queue_redraw()


func _idle_pose(index: int) -> void:
	var rig := skeletons[index]
	var rest := poses[index]
	if not rig:
		return
	var phase := clock * 1.47
	for key in rest:
		var phase_offset := 0.0 if key == &"Chest" else (0.46 if key == &"Heads" else 0.9)
		var strength := 0.012 if key == &"Chest" else 0.021
		var saved: Array = rest[key]
		var turn := Basis.from_euler(Vector3(sin(phase - phase_offset) * strength, cos(phase - phase_offset) * strength * .7, sin(phase + .31) * strength * .42))
		rig.set_bone_pose_rotation(saved[0], saved[1] * turn.get_rotation_quaternion())


func _idle(index: int) -> void:
	var player := players[index]
	if player:
		player.stop()
	if skeletons[index]:
		skeletons[index].reset_bone_poses()
	if player and player.has_animation("idle") and ambient_motion:
		if player.get_animation("idle").loop_mode == Animation.LOOP_NONE:
			player.get_animation("idle").loop_mode = Animation.LOOP_LINEAR
		player.play("idle")


func _look() -> void:
	camera.position = camera_target + Vector3(0.0, 0.15, 3.8)
	camera.look_at(camera_target)


func reset() -> void:
	if scene_tween and scene_tween.is_valid():
		scene_tween.kill()
	featured = MAIN
	age = -1
	sparks.queue_redraw()
	anchor_left = .355
	anchor_right = .991
	move = &""
	flash.light_energy = 0.0
	camera.size = 1.50
	camera_target = Vector3(0.01, 0.54, 0)
	_look()
	for index in models.size():
		var center := float(models.size() - 1) * .5
		pivots[index].position = Vector3((index - center) * .86, 0, .02 if index == 0 else -.035)
		pivots[index].rotation = Vector3.ZERO
		pivots[index].visible = index < 2
		_idle(index)


	if models.size() >= 2:
		_prepare()

func _prepare():
	if players[0]: players[0].stop()
	if skeletons[0]: skeletons[0].reset_bone_poses()
	guard.clear()
	if skeletons[0]:
		for i in skeletons[0].get_bone_count():
			guard[i] = skeletons[0].get_bone_pose_rotation(i)
	if players[1] and players[1].has_animation("SwordSlash"):
		players[1].play("SwordSlash")
		players[1].pause()
	_duel(0)

func feature(index: int) -> void:
	featured = index
	angle = 0.0
	desired_angle = 0.0
	move = &""
	camera.size = 1.36
	camera_target = Vector3(0.01, 0.55, 0)
	_look()
	for i in models.size():
		pivots[i].position = Vector3.ZERO
		pivots[i].rotation = Vector3.ZERO
		pivots[i].visible = i == index
		_idle(i)


func turn(direction: int) -> void:
	if featured < 0:
		return
	if move == &"Ram":
		feature(featured)
	desired_angle = wrapf(desired_angle + direction * TAU / 8.0, -PI, PI)


func play_move(clip: StringName) -> void:
	if featured == MAIN or players[featured] == null or not players[featured].has_animation(clip):
		return
	var keep_angle := desired_angle
	feature(featured)
	angle = keep_angle
	desired_angle = keep_angle
	move = clip
	if clip == &"Ram":
		camera.size = 1.78
		pivots[featured].position.x = -.76
		camera_target.x = .39
		_look()
	players[featured].play(clip)


func _root_x(index: int) -> float:
	var rig := skeletons[index]
	if not rig:
		return 0.0
	var bone := rig.find_bone(&"Root")
	return rig.get_bone_pose_position(bone).x if bone != -1 else 0.0


var clash := AudioStreamPlayer.new()
var last_size := Vector2.ZERO
var guard := {}
var sparks := Node2D.new()
var age := -1.0
const HIT := .68

func strike() -> void:
	if models.size() < 2 or not ambient_motion:
		return
	move = &"Duel"
	scene_tween = create_tween()
	scene_tween.tween_method(_duel, 0.0, HIT, HIT)
	scene_tween.tween_callback(clash.play)
	scene_tween.tween_method(_duel, HIT, 1.62, 1.62-HIT)
	await scene_tween.finished

func _bend(key: String, radians: float, axis := Vector3.BACK) -> void:
	var rig := skeletons[0]
	if not rig: return
	var i := rig.find_bone(key)
	if i < 0: return
	var parent := rig.global_transform * rig.get_bone_global_pose(rig.get_bone_parent(i))
	var local := (parent.basis.inverse() * axis).normalized()
	rig.set_bone_pose_rotation(i, Quaternion(local, radians) * guard[i])

func _duel(t: float) -> void:
	age = t-HIT
	var wind := smoothstep(0.0,.43,t)
	var rush := pow(clampf((t-.43)/.25,0,1),2)
	var recoil := smoothstep(.062,.19,age)
	var settle := smoothstep(.20,.54,age)
	var drive := rush-.085*recoil+.068*settle
	var strain := (sin(age*17)*.003+sin(age*6)*.013)*recoil
	var breath := sin(clock*2.8)*(1-wind)
	var growl := sin(clock*3.5+.8)*(1-wind)
	var shift := smoothstep(0,.55,t)
	if has_meta("lower"): get_meta("lower").modulate.a = 1-shift
	anchor_left = 0
	anchor_right = 1
	last_size = size
	anchor_top = 0
	anchor_bottom = 1
	models[0].rotation.y = PI+1.21-.13*wind+.29*drive
	models[1].rotation.y = -2.91+.07*wind-.08*drive
	pivots[0].position.x = -.19-.275*smoothstep(.07,.47,t)+.108*drive+strain
	pivots[1].position.x = .18+.277*wind-.042*drive+strain
	pivots[1].position.z = -.035+.19*rush
	_bend("spine",-.20+.023*breath+.30*wind-.31*drive)
	_bend("head",.52-.023*breath-.54*wind+.31*drive)
	var idle_guard := 1.0 - wind
	_bend("upper_arm.R",.22+.025*breath+.22*idle_guard-.26*wind+1.22*drive)
	_bend("forearm.R",.63+.05*idle_guard+.21*wind-.41*drive)
	_bend("hand.R",-.51+.08*idle_guard+.13*wind-.49*drive)
	if skeletons[0] and skeletons[0].find_bone("hand.R") >= 0:
		var rig := skeletons[0]
		var wrist := rig.find_bone("hand.R")
		var up := rig.get_bone_global_rest(wrist).basis.inverse()*Vector3.UP
		rig.set_bone_pose_rotation(wrist,rig.get_bone_pose_rotation(wrist)*Quaternion(up.normalized(),-.56+1.35*idle_guard+1.54*wind))
	_bend("upper_arm.L",-.34*wind-.24*drive)
	_bend("thigh.R",.36*wind-.58*drive)
	_bend("shin.R",-.26*wind+.20*drive)
	_bend("thigh.L",.37*drive)
	_bend("cape_top",-.19*drive+.10*(recoil-settle))
	if players[1] and players[1].has_animation("SwordSlash"):
		players[1].seek(.095+.019*growl+.295*wind+.158*rush-.005*recoil+.004*settle,true)
		_rat_turn("Heads",.30*(1-wind)-.045*drive)
		_rat_turn("Chest",(.14+.018*growl)*(1-wind))
		_rat_turn("UpperArm_R",.26*(1-wind)-.31*drive)
		_rat_turn("Hand_R",.04*drive)
	var punch := exp(-maxf(0,age)*16) if age >= 0 else 0.0
	camera.size = .945+.06*wind-.385*rush-.036*punch-.058*settle
	camera_target = Vector3(.012-.067*rush+.014*punch*cos(age*65),.706-.016*wind+.029*rush+.009*punch*sin(age*91),0)
	camera_target.x -= .195*(1-shift)*camera.size*size.x/maxf(size.y,1)
	_look()
	flash.light_energy = .77*punch
	sparks.queue_redraw()

func _rat_turn(key:String, radians:float, axis := Vector3.BACK):
	var rig := skeletons[1]
	if not rig: return
	var i := rig.find_bone(key)
	if i < 0: return
	var parent := rig.global_transform * rig.get_bone_global_pose(rig.get_bone_parent(i))
	rig.set_bone_pose_rotation(i,Quaternion((parent.basis.inverse()*axis).normalized(),radians)*rig.get_bone_pose_rotation(i))

func _burst() -> void:
	if age < 0 or age > .6: return
	var center := camera.unproject_position(Vector3(-.072,.655,.17))*size/Vector2(world.size)
	var unit := size.y/camera.size
	var glow := exp(-age*14)
	var gold := Color("#ffbe5a")
	for i in range(12,0,-1):
		sparks.draw_circle(center,unit*.008*i,Color(gold,.092*glow))
	for i in 8:
		var ray := Vector2.RIGHT.rotated(i*PI/4-.21)
		var side := ray.orthogonal()*.014*unit
		sparks.draw_colored_polygon(PackedVector2Array([center+side,center+ray*unit*(.16 if i%2==0 else .08),center-side]), Color(1,.965,.8,glow))
	var rng := RandomNumberGenerator.new()
	rng.seed = 204
	for i in 46:
		var v := Vector2.RIGHT.rotated(rng.randf()*TAU)*rng.randf_range(.39,1.72)
		var life := rng.randf_range(.14,.54)
		var w := unit*rng.randf_range(.002,.006)
		if age > life: continue
		var t := age+.021
		var head := center+unit*(v*t+Vector2.DOWN*1.52*t*t)
		var tail := head-unit*(v+Vector2.DOWN*3.04*t)*.023
		var alpha := 1.0-smoothstep(life*.42,life,age)
		sparks.draw_line(tail,head,Color(gold,alpha*.28),w*3,true)
		sparks.draw_line(tail,head,Color(1,.89,.59,alpha),w,true)


func _draw() -> void:
	if not is_instance_valid(world) or world.size.x < 10 or world.size.y < 10:
		return
	var ratio := size / Vector2(world.size)
	for index in pivots.size():
		var pivot := pivots[index]
		if not pivot.visible:
			continue
		var foot := pivot.position
		if featured == index and move == &"Ram":
			foot.x += _root_x(index) * cast[index].model_scale
		var point := camera.unproject_position(foot) * ratio
		for band in range(8):
			var width := size.y * (.22 - band * .018)
			var ellipse := PackedVector2Array()
			for i in range(36):
				var arc := float(i) * TAU / 36.0
				ellipse.append(point + Vector2(cos(arc) * width, sin(arc) * width * .155))
			draw_colored_polygon(ellipse, Color(.02, .025, .038, .09 + band * .012))
