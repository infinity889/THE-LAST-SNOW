class_name FPArmMeshBuilder
extends RefCounted

## Builds stylized low-poly handcrafted wooden Nutcracker first-person arm & hand rigs.
## Designed for Godot 4.7 GL Compatibility & WebGL 2:
## - Clean tapered royal red sleeves, flared dark navy cuffs with antique gold trim & buttons
## - Visible carved wooden ball-and-socket wrist joint with brass hinge pins
## - Matte painted-wood / leather-like sculpted gloves with distinct thumb & 4 articulated fingers
## - Procedural painted-wood & matte-glove textures generated once and cached in memory

const VIEWMODEL_VISUAL_LAYER := 16  # Layer 5 (bit 4) — isolated from Isometric/Intro cameras

static var _mat_red_sleeve: StandardMaterial3D = null
static var _mat_navy_cuff: StandardMaterial3D = null
static var _mat_navy_inner: StandardMaterial3D = null
static var _mat_gold_trim: StandardMaterial3D = null
static var _mat_wood_joint: StandardMaterial3D = null
static var _mat_glove_main: StandardMaterial3D = null
static var _mat_glove_joint: StandardMaterial3D = null
static var _tex_wood_normal: ImageTexture = null
static var _tex_glove_normal: ImageTexture = null


## Builds one complete articulated Nutcracker arm rig.
## side: +1.0 for Right Arm, -1.0 for Left Arm.
## Local palm space convention:
##   +Y = inner palm (faces up toward held snowball)
##   -Y = dorsal back of hand
##   -Z = forward toward fingertips
##   +Z = backward along forearm toward elbow/shoulder
##   +X * side = radial (thumb) side of the hand
static func build_arm_rig(side: float, rig_name: String) -> Dictionary:
	_ensure_materials()
	var s := 1.0 if side >= 0.0 else -1.0

	var root := Node3D.new()
	root.name = rig_name

	# 1. Forearm sleeve + navy cuff + gold trim/buttons + wooden wrist socket
	var forearm_node := Node3D.new()
	forearm_node.name = "Forearm"
	root.add_child(forearm_node)

	var sleeve_mi := _make_mesh_instance("RedUniformSleeve", _build_red_sleeve_mesh(), _mat_red_sleeve)
	forearm_node.add_child(sleeve_mi)

	var sleeve_band := _make_mesh_instance("GoldSleeveBand", _build_sleeve_band_mesh(), _mat_gold_trim)
	forearm_node.add_child(sleeve_band)

	var sleeve_piping := _make_mesh_instance("GoldSleevePiping", _build_sleeve_piping_mesh(s), _mat_gold_trim)
	forearm_node.add_child(sleeve_piping)

	var cuff_mi := _make_mesh_instance("NavyMilitaryCuff", _build_navy_cuff_mesh(), _mat_navy_cuff)
	forearm_node.add_child(cuff_mi)

	var cuff_inner := _make_mesh_instance("NavyCuffInterior", _build_cuff_interior_mesh(), _mat_navy_inner)
	forearm_node.add_child(cuff_inner)

	var gold_bands := _make_mesh_instance("GoldCuffTrim", _build_cuff_gold_trim_mesh(), _mat_gold_trim)
	forearm_node.add_child(gold_bands)

	var cuff_buttons := _make_mesh_instance("GoldCuffButtons", _build_cuff_buttons_mesh(s), _mat_gold_trim)
	forearm_node.add_child(cuff_buttons)

	# Carved wooden mechanical ball-joint visible inside the open cuff
	var wrist_ball := _make_mesh_instance("WoodenWristBall", _build_wooden_wrist_ball_mesh(), _mat_wood_joint)
	wrist_ball.position = Vector3(0.0, 0.0, 0.008)
	forearm_node.add_child(wrist_ball)

	var brass_pins := _make_mesh_instance("WristBrassPins", _build_wrist_brass_pins_mesh(), _mat_gold_trim)
	brass_pins.position = Vector3(0.0, 0.0, 0.005)
	forearm_node.add_child(brass_pins)

	# 2. Articulated Wrist Pivot -> Hand / Palm -> Fingers & SnowballHoldPoint
	var wrist_pivot := Node3D.new()
	wrist_pivot.name = "WristPivot"
	wrist_pivot.position = Vector3(0.0, 0.0, 0.0)
	root.add_child(wrist_pivot)

	var palm_root := Node3D.new()
	palm_root.name = "PalmRoot"
	wrist_pivot.add_child(palm_root)

	var glove_collar := _make_mesh_instance("GloveWristCollar", _build_glove_collar_mesh(), _mat_glove_joint)
	palm_root.add_child(glove_collar)

	var palm_mesh := _make_mesh_instance("GlovePalm", _build_sculpted_palm_mesh(s), _mat_glove_main)
	palm_root.add_child(palm_mesh)

	var thenar_pad := _make_mesh_instance("GloveThenarPad", _build_thenar_pad_mesh(s), _mat_glove_main)
	palm_root.add_child(thenar_pad)

	var dorsal_stitch := _make_mesh_instance("GloveDorsalStitch", _build_dorsal_stitch_mesh(), _mat_glove_joint)
	palm_root.add_child(dorsal_stitch)

	# Dedicated attachment marker inside the cupped palm for the held snowball
	var hold_point := Marker3D.new()
	hold_point.name = "SnowballHoldPoint" if s > 0.0 else "LeftPalmCupPoint"
	hold_point.position = Vector3(0.002 * s, 0.039, -0.041)
	palm_root.add_child(hold_point)

	# 3. Articulated Thumb (2 phalanges + sculpted knuckle joint)
	var thumb_mount := Node3D.new()
	thumb_mount.name = "ThumbMount"
	thumb_mount.position = Vector3(0.0295 * s, 0.006, -0.024)
	thumb_mount.rotation = Vector3(deg_to_rad(14.0), deg_to_rad(-28.0 * s), deg_to_rad(22.0 * s))
	palm_root.add_child(thumb_mount)

	var thumb_base := Node3D.new()
	thumb_base.name = "ThumbBase"
	thumb_mount.add_child(thumb_base)

	var thumb_prox := _make_mesh_instance("ThumbProximal", _build_phalanx_mesh(0.029, 0.0094, 0.0082, false), _mat_glove_main)
	thumb_base.add_child(thumb_prox)
	var thumb_knuckle := _make_mesh_instance("ThumbKnuckle", _build_knuckle_bead_mesh(0.0082), _mat_glove_joint)
	thumb_knuckle.position = Vector3(0.0, 0.0, -0.029)
	thumb_base.add_child(thumb_knuckle)

	var thumb_tip := Node3D.new()
	thumb_tip.name = "ThumbTip"
	thumb_tip.position = Vector3(0.0, 0.0, -0.029)
	thumb_base.add_child(thumb_tip)

	var thumb_dist := _make_mesh_instance("ThumbDistal", _build_phalanx_mesh(0.025, 0.0081, 0.0063, true), _mat_glove_main)
	thumb_tip.add_child(thumb_dist)

	# 4. Four Distinct Articulated Fingers (Index, Middle, Ring, Pinky) — cohesive natural spacing
	var finger_specs := [
		{"name": "Index",  "pos": Vector3( 0.0215 * s, 0.0010, -0.0625), "splay": -2.4 * s, "l1": 0.033, "l2": 0.027, "r1": 0.0079, "r2": 0.0069, "r3": 0.0054},
		{"name": "Middle", "pos": Vector3( 0.0072 * s, 0.0000, -0.0655), "splay": -0.5 * s, "l1": 0.036, "l2": 0.029, "r1": 0.0081, "r2": 0.0071, "r3": 0.0056},
		{"name": "Ring",   "pos": Vector3(-0.0074 * s, 0.0010, -0.0635), "splay":  1.4 * s, "l1": 0.033, "l2": 0.027, "r1": 0.0076, "r2": 0.0067, "r3": 0.0052},
		{"name": "Pinky",  "pos": Vector3(-0.0205 * s, 0.0030, -0.0585), "splay":  3.2 * s, "l1": 0.026, "l2": 0.022, "r1": 0.0068, "r2": 0.0059, "r3": 0.0047},
	]

	var finger_joints: Array[Dictionary] = []
	for spec in finger_specs:
		var fname: String = spec["name"]
		var mount := Node3D.new()
		mount.name = "%sMount" % fname
		mount.position = spec["pos"]
		mount.rotation = Vector3(0.0, deg_to_rad(float(spec["splay"])), 0.0)
		palm_root.add_child(mount)

		var mcp_bead := _make_mesh_instance("%sMCP" % fname, _build_knuckle_bead_mesh(float(spec["r1"]) * 0.98), _mat_glove_joint)
		mount.add_child(mcp_bead)

		var f_base := Node3D.new()
		f_base.name = "%sBase" % fname
		mount.add_child(f_base)

		var l1: float = float(spec["l1"])
		var l2: float = float(spec["l2"])
		var r1: float = float(spec["r1"])
		var r2: float = float(spec["r2"])
		var r3: float = float(spec["r3"])

		var prox := _make_mesh_instance("%sProximal" % fname, _build_phalanx_mesh(l1, r1, r2, false), _mat_glove_main)
		f_base.add_child(prox)

		var pip_bead := _make_mesh_instance("%sPIP" % fname, _build_knuckle_bead_mesh(r2 * 0.98), _mat_glove_joint)
		pip_bead.position = Vector3(0.0, 0.0, -l1)
		f_base.add_child(pip_bead)

		var f_tip := Node3D.new()
		f_tip.name = "%sTip" % fname
		f_tip.position = Vector3(0.0, 0.0, -l1)
		f_base.add_child(f_tip)

		var dist := _make_mesh_instance("%sDistal" % fname, _build_phalanx_mesh(l2, r2, r3, true), _mat_glove_main)
		f_tip.add_child(dist)

		finger_joints.append({"name": fname, "base": f_base, "tip": f_tip})

	return {
		"root": root,
		"forearm": forearm_node,
		"wrist": wrist_pivot,
		"palm": palm_root,
		"hold_point": hold_point,
		"thumb_base": thumb_base,
		"thumb_tip": thumb_tip,
		"fingers": finger_joints,
	}


static func apply_viewmodel_layer(node: Node, layer_mask: int = VIEWMODEL_VISUAL_LAYER) -> void:
	if node == null:
		return
	var stack: Array[Node] = [node]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		for c in cur.get_children():
			stack.append(c)
		if cur is VisualInstance3D:
			var vi := cur as VisualInstance3D
			vi.layers = layer_mask
		if cur is GeometryInstance3D:
			(cur as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


# ==============================================================================
# MATERIALS & PROCEDURAL HANDCRAFTED TEXTURES (GL Compatibility / WebGL 2 safe)
# ==============================================================================

static func _ensure_materials() -> void:
	if _mat_red_sleeve != null:
		return

	_tex_wood_normal = _generate_wood_grain_normal(128)
	_tex_glove_normal = _generate_glove_grain_normal(128)

	# 1. Royal Red Painted Wood Military Sleeve (#9E3037)
	# Note: albedo_color is WHITE so the painted-wood albedo_texture renders at exact target luminance!
	_mat_red_sleeve = StandardMaterial3D.new()
	_mat_red_sleeve.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
	_mat_red_sleeve.albedo_texture = _generate_painted_wood_albedo(Color("#9E3037"), Color("#7E2228"), Color("#B4434A"), 128, 101)
	_mat_red_sleeve.roughness = 0.68
	_mat_red_sleeve.metallic = 0.02
	_mat_red_sleeve.metallic_specular = 0.26
	_mat_red_sleeve.normal_enabled = true
	_mat_red_sleeve.normal_scale = 0.42
	_mat_red_sleeve.normal_texture = _tex_wood_normal
	_mat_red_sleeve.rim_enabled = true
	_mat_red_sleeve.rim = 0.24
	_mat_red_sleeve.rim_tint = 0.35

	# 2. Dark Navy Military Cuff (#293F5C)
	_mat_navy_cuff = StandardMaterial3D.new()
	_mat_navy_cuff.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
	_mat_navy_cuff.albedo_texture = _generate_painted_wood_albedo(Color("#293F5C"), Color("#1C2D44"), Color("#39557A"), 128, 202)
	_mat_navy_cuff.roughness = 0.72
	_mat_navy_cuff.metallic = 0.04
	_mat_navy_cuff.metallic_specular = 0.24
	_mat_navy_cuff.normal_enabled = true
	_mat_navy_cuff.normal_scale = 0.38
	_mat_navy_cuff.normal_texture = _tex_wood_normal
	_mat_navy_cuff.rim_enabled = true
	_mat_navy_cuff.rim = 0.26
	_mat_navy_cuff.rim_tint = 0.32

	# 2b. Recessed Cuff Interior
	_mat_navy_inner = StandardMaterial3D.new()
	_mat_navy_inner.albedo_color = Color("#162233")
	_mat_navy_inner.roughness = 0.90
	_mat_navy_inner.metallic = 0.0
	_mat_navy_inner.metallic_specular = 0.08

	# 3. Antique Golden Decorative Trim & Buttons (#C9A45D)
	_mat_gold_trim = StandardMaterial3D.new()
	_mat_gold_trim.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
	_mat_gold_trim.albedo_texture = _generate_painted_wood_albedo(Color("#C9A45D"), Color("#A57E3B"), Color("#DFBF7A"), 64, 303)
	_mat_gold_trim.roughness = 0.38
	_mat_gold_trim.metallic = 0.62
	_mat_gold_trim.metallic_specular = 0.52
	_mat_gold_trim.normal_enabled = true
	_mat_gold_trim.normal_scale = 0.22
	_mat_gold_trim.normal_texture = _tex_wood_normal
	_mat_gold_trim.rim_enabled = true
	_mat_gold_trim.rim = 0.22
	_mat_gold_trim.rim_tint = 0.45

	# 4. Carved Wooden Mechanical Wrist Joint (warm lacquered beech/walnut)
	_mat_wood_joint = StandardMaterial3D.new()
	_mat_wood_joint.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
	_mat_wood_joint.albedo_texture = _generate_painted_wood_albedo(Color("#8E5D38"), Color("#6C4223"), Color("#AD7B50"), 128, 404)
	_mat_wood_joint.roughness = 0.54
	_mat_wood_joint.metallic = 0.03
	_mat_wood_joint.metallic_specular = 0.32
	_mat_wood_joint.normal_enabled = true
	_mat_wood_joint.normal_scale = 0.50
	_mat_wood_joint.normal_texture = _tex_wood_normal
	_mat_wood_joint.rim_enabled = true
	_mat_wood_joint.rim = 0.24
	_mat_wood_joint.rim_tint = 0.40

	# 5. Matte Toy-Leather / Painted-Wood Gloves (#343139 — never glossy black plastic!)
	_mat_glove_main = StandardMaterial3D.new()
	_mat_glove_main.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
	_mat_glove_main.albedo_texture = _generate_painted_wood_albedo(Color("#36333D"), Color("#292630"), Color("#45414F"), 128, 505)
	_mat_glove_main.roughness = 0.78
	_mat_glove_main.metallic = 0.03
	_mat_glove_main.metallic_specular = 0.20
	_mat_glove_main.normal_enabled = true
	_mat_glove_main.normal_scale = 0.46
	_mat_glove_main.normal_texture = _tex_glove_normal
	_mat_glove_main.rim_enabled = true
	_mat_glove_main.rim = 0.34
	_mat_glove_main.rim_tint = 0.28

	# 5b. Subtle Knuckle / Stitching Accent (cohesive matte slate matching glove palette)
	_mat_glove_joint = StandardMaterial3D.new()
	_mat_glove_joint.albedo_color = Color("#423E4B")
	_mat_glove_joint.roughness = 0.74
	_mat_glove_joint.metallic = 0.04
	_mat_glove_joint.metallic_specular = 0.22
	_mat_glove_joint.normal_enabled = true
	_mat_glove_joint.normal_scale = 0.32
	_mat_glove_joint.normal_texture = _tex_glove_normal
	_mat_glove_joint.rim_enabled = true
	_mat_glove_joint.rim = 0.30
	_mat_glove_joint.rim_tint = 0.28


static func _generate_painted_wood_albedo(base_col: Color, dark_col: Color, light_col: Color, sz: int, seed_val: int) -> ImageTexture:
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var grain := FastNoiseLite.new()
	grain.seed = seed_val
	grain.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	grain.frequency = 0.045
	grain.fractal_octaves = 3

	var fine := FastNoiseLite.new()
	fine.seed = seed_val + 77
	fine.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	fine.frequency = 0.19
	fine.fractal_octaves = 2

	for y in range(sz):
		for x in range(sz):
			# Elongated along V (sleeve/wood length) for authentic painted wood grain
			var g := grain.get_noise_2d(float(x) * 2.6, float(y) * 0.42)
			var f := fine.get_noise_2d(float(x) * 1.4, float(y) * 1.4)
			var t := clampf(0.5 + g * 0.42 + f * 0.14, 0.0, 1.0)
			var col: Color
			if t < 0.5:
				col = dark_col.lerp(base_col, t * 2.0)
			else:
				col = base_col.lerp(light_col, (t - 0.5) * 2.0)
			img.set_pixel(x, y, col)
	return ImageTexture.create_from_image(img)


static func _generate_wood_grain_normal(sz: int) -> ImageTexture:
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var noise := FastNoiseLite.new()
	noise.seed = 6123
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.06
	noise.fractal_octaves = 3

	var h := PackedFloat32Array()
	h.resize(sz * sz)
	for y in range(sz):
		for x in range(sz):
			var v := noise.get_noise_2d(float(x) * 2.8, float(y) * 0.45)
			h[y * sz + x] = v

	for y in range(sz):
		for x in range(sz):
			var xm := (x - 1 + sz) % sz
			var xp := (x + 1) % sz
			var ym := (y - 1 + sz) % sz
			var yp := (y + 1) % sz
			var dx := (h[y * sz + xp] - h[y * sz + xm]) * 1.8
			var dy := (h[yp * sz + x] - h[ym * sz + x]) * 1.8
			var n := Vector3(-dx, -dy, 1.0).normalized()
			img.set_pixel(x, y, Color(n.x * 0.5 + 0.5, n.y * 0.5 + 0.5, n.z * 0.5 + 0.5, 1.0))
	return ImageTexture.create_from_image(img)


static func _generate_glove_grain_normal(sz: int) -> ImageTexture:
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var noise := FastNoiseLite.new()
	noise.seed = 9411
	noise.noise_type = FastNoiseLite.TYPE_CELLULAR
	noise.frequency = 0.16
	noise.fractal_octaves = 2

	var h := PackedFloat32Array()
	h.resize(sz * sz)
	for y in range(sz):
		for x in range(sz):
			h[y * sz + x] = noise.get_noise_2d(float(x), float(y))

	for y in range(sz):
		for x in range(sz):
			var xm := (x - 1 + sz) % sz
			var xp := (x + 1) % sz
			var ym := (y - 1 + sz) % sz
			var yp := (y + 1) % sz
			var dx := (h[y * sz + xp] - h[y * sz + xm]) * 1.4
			var dy := (h[yp * sz + x] - h[ym * sz + x]) * 1.4
			var n := Vector3(-dx, -dy, 1.0).normalized()
			img.set_pixel(x, y, Color(n.x * 0.5 + 0.5, n.y * 0.5 + 0.5, n.z * 0.5 + 0.5, 1.0))
	return ImageTexture.create_from_image(img)


# ==============================================================================
# SCULPTED STYLIZED LOW-POLY MESH GENERATORS
# ==============================================================================

static func _make_mesh_instance(node_name: String, mesh: Mesh, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	if mat != null and mesh != null and mesh.get_surface_count() > 0:
		mi.set_surface_override_material(0, mat)
	mi.layers = VIEWMODEL_VISUAL_LAYER
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## Generic beveled multi-ring loft along Z (rings MUST be ordered with increasing Z).
## Each ring dict: {"z": float, "rx": float, "ry": float, "ox": float, "oy": float}
static func _build_loft_mesh(
	rings: Array[Dictionary],
	segs: int = 12,
	cap_front: bool = true,
	cap_back: bool = true,
	invert_winding: bool = false,
	uv_v_scale: float = 4.0
) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var ring_pts: Array[Array] = []
	var ring_v: Array[float] = []
	var z_min := float(rings[0]["z"])
	var z_span := maxf(0.001, float(rings[rings.size() - 1]["z"]) - z_min)

	for r in rings:
		var z := float(r["z"])
		var rx := float(r["rx"])
		var ry := float(r["ry"])
		var ox := float(r.get("ox", 0.0))
		var oy := float(r.get("oy", 0.0))
		var pts: Array[Vector3] = []
		for s in range(segs + 1):
			var phi := (float(s) / float(segs)) * TAU
			pts.append(Vector3(ox + cos(phi) * rx, oy + sin(phi) * ry, z))
		ring_pts.append(pts)
		ring_v.append(((z - z_min) / z_span) * uv_v_scale)

	for i in range(rings.size() - 1):
		var p_a: Array = ring_pts[i]
		var p_b: Array = ring_pts[i + 1]
		var va := ring_v[i]
		var vb := ring_v[i + 1]
		for s in range(segs):
			var u0 := float(s) / float(segs)
			var u1 := float(s + 1) / float(segs)
			var a0: Vector3 = p_a[s]
			var a1: Vector3 = p_a[s + 1]
			var b0: Vector3 = p_b[s]
			var b1: Vector3 = p_b[s + 1]
			if not invert_winding:
				st.set_uv(Vector2(u0, va)); st.add_vertex(a0)
				st.set_uv(Vector2(u0, vb)); st.add_vertex(b0)
				st.set_uv(Vector2(u1, va)); st.add_vertex(a1)

				st.set_uv(Vector2(u0, vb)); st.add_vertex(b0)
				st.set_uv(Vector2(u1, vb)); st.add_vertex(b1)
				st.set_uv(Vector2(u1, va)); st.add_vertex(a1)
			else:
				st.set_uv(Vector2(u0, va)); st.add_vertex(a0)
				st.set_uv(Vector2(u1, va)); st.add_vertex(a1)
				st.set_uv(Vector2(u0, vb)); st.add_vertex(b0)

				st.set_uv(Vector2(u0, vb)); st.add_vertex(b0)
				st.set_uv(Vector2(u1, va)); st.add_vertex(a1)
				st.set_uv(Vector2(u1, vb)); st.add_vertex(b1)

	if cap_front:
		var first_r := rings[0]
		var c_front := Vector3(float(first_r.get("ox", 0.0)), float(first_r.get("oy", 0.0)), float(first_r["z"]))
		var pf: Array = ring_pts[0]
		for s in range(segs):
			st.set_uv(Vector2(0.5, 0.5)); st.add_vertex(c_front)
			st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(pf[s])
			st.set_uv(Vector2(1.0, 0.0)); st.add_vertex(pf[s + 1])

	if cap_back:
		var last_r := rings[rings.size() - 1]
		var c_back := Vector3(float(last_r.get("ox", 0.0)), float(last_r.get("oy", 0.0)), float(last_r["z"]))
		var pb: Array = ring_pts[rings.size() - 1]
		for s in range(segs):
			st.set_uv(Vector2(0.5, 0.5)); st.add_vertex(c_back)
			st.set_uv(Vector2(1.0, 0.0)); st.add_vertex(pb[s + 1])
			st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(pb[s])

	st.generate_normals()
	st.generate_tangents()
	return st.commit()


static func _build_red_sleeve_mesh() -> ArrayMesh:
	# Compact, tapered royal military forearm sleeve (length ~0.22m, oval bevelled profile)
	var rings: Array[Dictionary] = [
		{"z": 0.068, "rx": 0.0305, "ry": 0.0275},
		{"z": 0.078, "rx": 0.0325, "ry": 0.0295},
		{"z": 0.120, "rx": 0.0355, "ry": 0.0320},
		{"z": 0.175, "rx": 0.0390, "ry": 0.0350},
		{"z": 0.215, "rx": 0.0415, "ry": 0.0372},  # subtle wooden sleeve crease
		{"z": 0.245, "rx": 0.0410, "ry": 0.0368},
		{"z": 0.295, "rx": 0.0445, "ry": 0.0400},
	]
	return _build_loft_mesh(rings, 12, false, true, false, 3.0)


static func _build_sleeve_band_mesh() -> ArrayMesh:
	var band_rings: Array[Dictionary] = [
		{"z": 0.198, "rx": 0.0402, "ry": 0.0362},
		{"z": 0.201, "rx": 0.0418, "ry": 0.0377},
		{"z": 0.209, "rx": 0.0422, "ry": 0.0380},
		{"z": 0.212, "rx": 0.0408, "ry": 0.0368},
	]
	return _build_loft_mesh(band_rings, 12, false, false, false, 1.0)


static func _build_sleeve_piping_mesh(side: float) -> ArrayMesh:
	# Outer golden piping strip along sleeve seam (+X * side, slightly upper)
	var st := SurfaceTool.new()
	var strip := BoxMesh.new()
	strip.size = Vector3(0.0055, 0.0055, 0.195)
	var xf := Transform3D(Basis.from_euler(Vector3(0.0, deg_to_rad(3.4 * side), 0.0)), Vector3(0.0365 * side, 0.009, 0.172))
	st.append_from(strip, 0, xf)
	st.generate_normals()
	st.generate_tangents()
	return st.commit()


static func _build_navy_cuff_mesh() -> ArrayMesh:
	# Flared dark navy military cuff with distinct bevelled shoulders & subtle wrist taper
	var rings: Array[Dictionary] = [
		{"z": 0.015, "rx": 0.0310, "ry": 0.0278},
		{"z": 0.019, "rx": 0.0332, "ry": 0.0298},
		{"z": 0.034, "rx": 0.0344, "ry": 0.0308},
		{"z": 0.056, "rx": 0.0362, "ry": 0.0324},
		{"z": 0.071, "rx": 0.0374, "ry": 0.0334},
		{"z": 0.076, "rx": 0.0335, "ry": 0.0302},
	]
	return _build_loft_mesh(rings, 12, false, false, false, 1.4)


static func _build_cuff_interior_mesh() -> ArrayMesh:
	# Recessed dark cuff rim + inner wall so the wooden wrist ball emerges from inside the cuff
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Outer-to-inner beveled rim lip at z = 0.015 -> 0.018
	var lip_rings: Array[Dictionary] = [
		{"z": 0.015, "rx": 0.0310, "ry": 0.0278},
		{"z": 0.016, "rx": 0.0265, "ry": 0.0238},
		{"z": 0.036, "rx": 0.0245, "ry": 0.0220},
	]
	var inner_wall := _build_loft_mesh(lip_rings, 12, false, true, true, 1.0)
	st.append_from(inner_wall, 0, Transform3D.IDENTITY)
	st.generate_normals()
	return st.commit()


static func _build_cuff_gold_trim_mesh() -> ArrayMesh:
	# Twin chamfered antique gold borders around the navy cuff (matching loft vertex format)
	var st := SurfaceTool.new()
	var wrist_band: Array[Dictionary] = [
		{"z": 0.016, "rx": 0.0322, "ry": 0.0289},
		{"z": 0.018, "rx": 0.0344, "ry": 0.0309},
		{"z": 0.024, "rx": 0.0348, "ry": 0.0313},
		{"z": 0.026, "rx": 0.0336, "ry": 0.0302},
	]
	st.append_from(_build_loft_mesh(wrist_band, 12, false, false, false, 1.0), 0, Transform3D.IDENTITY)

	var seam_band: Array[Dictionary] = [
		{"z": 0.064, "rx": 0.0368, "ry": 0.0330},
		{"z": 0.067, "rx": 0.0389, "ry": 0.0348},
		{"z": 0.074, "rx": 0.0390, "ry": 0.0349},
		{"z": 0.077, "rx": 0.0342, "ry": 0.0308},
	]
	st.append_from(_build_loft_mesh(seam_band, 12, false, false, false, 1.0), 0, Transform3D.IDENTITY)
	return st.commit()


static func _build_cuff_buttons_mesh(side: float) -> ArrayMesh:
	# Three small ornate golden buttons + loops merged into 1 draw call per arm
	var st := SurfaceTool.new()
	var btn_mesh := CylinderMesh.new()
	btn_mesh.top_radius = 0.0042
	btn_mesh.bottom_radius = 0.0048
	btn_mesh.height = 0.0036
	btn_mesh.radial_segments = 10

	var bar_mesh := BoxMesh.new()
	bar_mesh.size = Vector3(0.011, 0.0022, 0.0026)

	var z_positions := [0.034, 0.047, 0.060]
	for i in range(z_positions.size()):
		var zp: float = z_positions[i]
		var r_at_z := lerpf(0.0342, 0.0368, float(i) / 2.0)
		var angle := deg_to_rad(28.0) if side > 0.0 else deg_to_rad(152.0)
		var pos := Vector3(cos(angle) * r_at_z, sin(angle) * (r_at_z * 0.90), zp)

		var btn_xf := Transform3D(Basis.from_euler(Vector3(0.0, 0.0, deg_to_rad(-62.0 * side))), pos)
		st.append_from(btn_mesh, 0, btn_xf)

		var bar_xf := Transform3D(
			Basis.from_euler(Vector3(0.0, 0.0, deg_to_rad(26.0 * side))),
			pos + Vector3(-0.003 * side, 0.002, 0.0)
		)
		st.append_from(bar_mesh, 0, bar_xf)

	st.generate_normals()
	st.generate_tangents()
	return st.commit()


static func _build_wooden_wrist_ball_mesh() -> ArrayMesh:
	# Faceted low-poly carved wooden ball joint (classic wooden toy craftsmanship)
	var sph := SphereMesh.new()
	sph.radius = 0.0225
	sph.height = 0.043
	sph.radial_segments = 12
	sph.rings = 7
	var st := SurfaceTool.new()
	st.append_from(sph, 0, Transform3D.IDENTITY)
	st.generate_normals()
	return st.commit()


static func _build_wrist_brass_pins_mesh() -> ArrayMesh:
	# Small twin brass axle pin caps on the sides of the wooden wrist joint
	var st := SurfaceTool.new()
	var pin := CylinderMesh.new()
	pin.top_radius = 0.0052
	pin.bottom_radius = 0.0052
	pin.height = 0.048
	pin.radial_segments = 8
	var xf := Transform3D(Basis.from_euler(Vector3(0.0, 0.0, PI * 0.5)), Vector3.ZERO)
	st.append_from(pin, 0, xf)
	st.generate_normals()
	return st.commit()


static func _build_glove_collar_mesh() -> ArrayMesh:
	# Snug dark glove wrist band hugging the front of the wooden wrist ball
	var rings: Array[Dictionary] = [
		{"z": -0.013, "rx": 0.0235, "ry": 0.0145},
		{"z": -0.005, "rx": 0.0242, "ry": 0.0185},
		{"z":  0.002, "rx": 0.0232, "ry": 0.0205},
		{"z":  0.005, "rx": 0.0210, "ry": 0.0190},
	]
	return _build_loft_mesh(rings, 12, false, false, false, 1.0)


static func _build_sculpted_palm_mesh(side: float) -> ArrayMesh:
	# Ergonomic sculpted wooden-toy glove palm (solid beveled multi-ring loft with tangents):
	# Narrower at wrist, widening cleanly to knuckle arch, subtly cupped on +Y palm face.
	var palm_rings: Array[Dictionary] = [
		{"z": -0.066, "rx": 0.0308, "ry": 0.0108, "ox": 0.0005 * side, "oy": -0.0004},
		{"z": -0.056, "rx": 0.0326, "ry": 0.0124, "ox": 0.0012 * side, "oy": -0.0008},
		{"z": -0.040, "rx": 0.0322, "ry": 0.0130, "ox": 0.0024 * side, "oy": -0.0012},
		{"z": -0.024, "rx": 0.0296, "ry": 0.0134, "ox": 0.0026 * side, "oy": -0.0008},
		{"z": -0.010, "rx": 0.0242, "ry": 0.0144, "ox": 0.0000,        "oy":  0.0000},
	]
	return _build_loft_mesh(palm_rings, 12, true, true, false, 1.5)


static func _build_thenar_pad_mesh(side: float) -> ArrayMesh:
	# Sculpted thenar (thumb-base) mound on +X * side so thumb joins palm seamlessly
	var st := SurfaceTool.new()
	var thenar := SphereMesh.new()
	thenar.radius = 0.0155
	thenar.height = 0.026
	thenar.radial_segments = 10
	thenar.rings = 6
	var t_xf := Transform3D(
		Basis.from_scale(Vector3(0.90, 0.80, 1.28)),
		Vector3(0.021 * side, 0.0022, -0.026)
	)
	st.append_from(thenar, 0, t_xf)
	st.generate_normals()
	st.generate_tangents()
	return st.commit()


static func _build_dorsal_stitch_mesh() -> ArrayMesh:
	# Three classic royal glove stitched dorsal ribs on the back (-Y) of the hand
	var st := SurfaceTool.new()
	var rib := BoxMesh.new()
	rib.size = Vector3(0.0032, 0.0026, 0.034)
	for x_off in [-0.013, 0.0, 0.013]:
		var xf := Transform3D(
			Basis.from_euler(Vector3(0.0, x_off * 2.2, 0.0)),
			Vector3(x_off, -0.0124, -0.039)
		)
		st.append_from(rib, 0, xf)
	st.generate_normals()
	return st.commit()


static func _build_phalanx_mesh(length: float, r_base: float, r_tip: float, rounded_tip: bool) -> ArrayMesh:
	# Stylized faceted wooden-toy finger segment extending from z = 0 to z = -length
	var rings: Array[Dictionary] = []
	if rounded_tip:
		rings = [
			{"z": -length,          "rx": r_tip * 0.42, "ry": r_tip * 0.36},
			{"z": -length * 0.86,   "rx": r_tip * 0.94, "ry": r_tip * 0.82},
			{"z": -length * 0.45,   "rx": lerpf(r_base, r_tip, 0.50), "ry": lerpf(r_base, r_tip, 0.50) * 0.88},
			{"z": 0.0,              "rx": r_base,       "ry": r_base * 0.90},
		]
	else:
		rings = [
			{"z": -length,          "rx": r_tip,  "ry": r_tip * 0.88},
			{"z": -length * 0.50,   "rx": lerpf(r_base, r_tip, 0.50) * 0.96, "ry": lerpf(r_base, r_tip, 0.50) * 0.86},
			{"z": 0.0,              "rx": r_base, "ry": r_base * 0.90},
		]
	return _build_loft_mesh(rings, 8, true, true, false, 1.0)


static func _build_knuckle_bead_mesh(radius: float) -> ArrayMesh:
	var sph := SphereMesh.new()
	sph.radius = radius
	sph.height = radius * 1.85
	sph.radial_segments = 8
	sph.rings = 5
	var st := SurfaceTool.new()
	st.append_from(sph, 0, Transform3D.IDENTITY)
	st.generate_normals()
	return st.commit()
