class_name VisualPolishHelper
extends RefCounted

## Lightweight, GL Compatibility-safe procedural visual helpers for:
## - Soft radial contact shadows (characters, snowballs, castle, furniture)
## - Natural high-roughness snow material with subtle powdery grain
## - Subtle character rim lighting & silhouette readability polish

static var _contact_shadow_tex: ImageTexture = null
static var _hero_ring_tex: ImageTexture = null
static var _soft_glow_tex: ImageTexture = null
static var _snowball_normal_tex: NoiseTexture2D = null
static var _snowball_albedo_tex: ImageTexture = null
static var _snowball_unit_mesh: ArrayMesh = null


static func get_contact_shadow_texture() -> ImageTexture:
	if _contact_shadow_tex != null:
		return _contact_shadow_tex
	var sz := 64
	var bytes := PackedByteArray()
	bytes.resize(sz * sz * 4)
	var half := float(sz - 1) * 0.5
	for y in range(sz):
		for x in range(sz):
			var dx := (float(x) - half) / half
			var dy := (float(y) - half) / half
			var r := sqrt(dx * dx + dy * dy)
			# Smooth radial bell curve: dense core under feet, silky falloff to 0 at edge
			var core := exp(-r * r * 3.8)
			var edge := clampf(1.0 - smoothstep(0.62, 1.0, r), 0.0, 1.0)
			var a := clampf(core * edge, 0.0, 1.0)
			var idx := (y * sz + x) * 4
			bytes[idx] = 255
			bytes[idx + 1] = 255
			bytes[idx + 2] = 255
			bytes[idx + 3] = clampi(int(roundf(a * 255.0)), 0, 255)
	var img := Image.create_from_data(sz, sz, false, Image.FORMAT_RGBA8, bytes)
	_contact_shadow_tex = ImageTexture.create_from_image(img)
	return _contact_shadow_tex


static func get_hero_ring_texture() -> ImageTexture:
	if _hero_ring_tex != null:
		return _hero_ring_tex
	var sz := 64
	var bytes := PackedByteArray()
	bytes.resize(sz * sz * 4)
	var half := float(sz - 1) * 0.5
	for y in range(sz):
		for x in range(sz):
			var dx := (float(x) - half) / half
			var dy := (float(y) - half) / half
			var r := sqrt(dx * dx + dy * dy)
			# Very delicate ring around r = 0.78
			var band := exp(-pow((r - 0.78) / 0.095, 2.0))
			var outer_fade := clampf(1.0 - smoothstep(0.88, 1.0, r), 0.0, 1.0)
			var a := clampf(band * outer_fade, 0.0, 1.0)
			var idx := (y * sz + x) * 4
			bytes[idx] = 255
			bytes[idx + 1] = 255
			bytes[idx + 2] = 255
			bytes[idx + 3] = clampi(int(roundf(a * 255.0)), 0, 255)
	var img := Image.create_from_data(sz, sz, false, Image.FORMAT_RGBA8, bytes)
	_hero_ring_tex = ImageTexture.create_from_image(img)
	return _hero_ring_tex


static func get_soft_glow_texture() -> ImageTexture:
	if _soft_glow_tex != null:
		return _soft_glow_tex
	var sz := 64
	var bytes := PackedByteArray()
	bytes.resize(sz * sz * 4)
	var half := float(sz - 1) * 0.5
	for y in range(sz):
		for x in range(sz):
			var dx := (float(x) - half) / half
			var dy := (float(y) - half) / half
			var r := sqrt(dx * dx + dy * dy)
			var halo := exp(-r * r * 3.4) * 0.76 + exp(-r * r * 14.0) * 0.24
			var fade := clampf(1.0 - smoothstep(0.62, 1.0, r), 0.0, 1.0)
			var a := clampf(halo * fade, 0.0, 1.0)
			var idx := (y * sz + x) * 4
			bytes[idx] = 255
			bytes[idx + 1] = 255
			bytes[idx + 2] = 255
			bytes[idx + 3] = clampi(int(roundf(a * 255.0)), 0, 255)
	var img := Image.create_from_data(sz, sz, false, Image.FORMAT_RGBA8, bytes)
	_soft_glow_tex = ImageTexture.create_from_image(img)
	return _soft_glow_tex


static func create_soft_glow_sprite(
	size: float,
	color: Color,
	opacity: float = 0.28,
	node_name: String = "SoftGlow"
) -> MeshInstance3D:
	var quad := QuadMesh.new()
	quad.size = Vector2(size, size)

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.billboard_keep_scale = true
	mat.albedo_texture = get_soft_glow_texture()
	mat.albedo_color = Color(color.r, color.g, color.b, clampf(opacity, 0.0, 1.0))
	mat.render_priority = 3
	quad.material = mat

	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = quad
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


static func create_contact_shadow(
	radius: float,
	opacity: float = 0.50,
	tint: Color = Color(0.045, 0.045, 0.065, 1.0),
	node_name: String = "ContactShadow"
) -> MeshInstance3D:
	var quad := PlaneMesh.new()
	quad.size = Vector2(radius * 2.0, radius * 2.0)

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.albedo_texture = get_contact_shadow_texture()
	mat.albedo_color = Color(tint.r, tint.g, tint.b, clampf(opacity, 0.0, 1.0))
	mat.render_priority = 1
	quad.material = mat

	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = quad
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = Vector3(0.0, 0.018, 0.0)
	return mi


static func create_hero_underfoot_ring(
	radius: float = 0.78,
	opacity: float = 0.34,
	color: Color = Color(0.92, 0.78, 0.44, 1.0)
) -> MeshInstance3D:
	var quad := PlaneMesh.new()
	quad.size = Vector2(radius * 2.0, radius * 2.0)

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.albedo_texture = get_hero_ring_texture()
	mat.albedo_color = Color(color.r, color.g, color.b, opacity)
	mat.render_priority = 2
	quad.material = mat

	var mi := MeshInstance3D.new()
	mi.name = "HeroUnderfootRing"
	mi.mesh = quad
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = Vector3(0.0, 0.022, 0.0)
	return mi


static func get_snowball_albedo_texture() -> ImageTexture:
	if _snowball_albedo_tex != null:
		return _snowball_albedo_tex
	var sz := 128
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var noise := FastNoiseLite.new()
	noise.seed = 40721
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.085
	noise.fractal_octaves = 3
	var grain := FastNoiseLite.new()
	grain.seed = 88913
	grain.noise_type = FastNoiseLite.TYPE_CELLULAR
	grain.frequency = 0.24
	grain.fractal_octaves = 1

	for y in range(sz):
		for x in range(sz):
			var n := noise.get_noise_2d(float(x), float(y)) * 0.5 + 0.5
			var g := grain.get_noise_2d(float(x), float(y)) * 0.5 + 0.5
			# Soft compacted snow: pale warm-white highlights with cool pale-blue compacted dips
			var lum := clampf(0.84 + n * 0.11 + (g - 0.5) * 0.055, 0.76, 0.98)
			var r := clampf(lum * 0.965, 0.0, 1.0)
			var gr := clampf(lum * 0.988, 0.0, 1.0)
			var b := clampf(lum * 1.025, 0.0, 1.0)
			img.set_pixel(x, y, Color(r, gr, b, 1.0))
	_snowball_albedo_tex = ImageTexture.create_from_image(img)
	return _snowball_albedo_tex


static func create_natural_snowball_material() -> StandardMaterial3D:
	if _snowball_normal_tex == null:
		var noise := FastNoiseLite.new()
		noise.seed = 12242
		noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		noise.frequency = 0.11
		noise.fractal_octaves = 3
		_snowball_normal_tex = NoiseTexture2D.new()
		_snowball_normal_tex.width = 128
		_snowball_normal_tex.height = 128
		_snowball_normal_tex.seamless = true
		_snowball_normal_tex.as_normal_map = true
		_snowball_normal_tex.bump_strength = 3.2
		_snowball_normal_tex.noise = noise

	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.92, 0.945, 0.975, 1.0)
	mat.albedo_texture = get_snowball_albedo_texture()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.95
	mat.metallic = 0.0
	mat.metallic_specular = 0.12
	mat.emission_enabled = false
	mat.normal_enabled = true
	mat.normal_scale = 0.78
	mat.normal_texture = _snowball_normal_tex
	mat.rim_enabled = true
	mat.rim = 0.14
	mat.rim_tint = 0.30
	return mat


## Creates a compact, slightly irregular hand-packed low-poly snowball ArrayMesh
## with deterministic organic surface variation, gentle thumb/palm indentations,
## and soft cool-grey crevice vertex shading. Shared across FPS ViewModel, 3P hold,
## and SnowballProjectile so all snowballs have a cohesive stylized look.
static func create_compacted_snowball_mesh(
	radius: float = 0.5,
	rings: int = 12,
	segments: int = 18,
	mat: Material = null
) -> ArrayMesh:
	var use_cache := is_equal_approx(radius, 0.5) and rings == 12 and segments == 18 and mat == null
	if use_cache and _snowball_unit_mesh != null:
		return _snowball_unit_mesh

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var grid_pos: Array[Array] = []
	var grid_uv: Array[Array] = []
	var grid_col: Array[Array] = []

	for r in range(rings + 1):
		var v := float(r) / float(rings)
		var theta := v * PI
		var sin_t := sin(theta)
		var cos_t := cos(theta)
		var row_pos: Array[Vector3] = []
		var row_uv: Array[Vector2] = []
		var row_col: Array[Color] = []

		for s in range(segments + 1):
			var u := float(s) / float(segments)
			var phi := u * TAU
			var dir := Vector3(sin_t * cos(phi), cos_t, sin_t * sin(phi))

			# Deterministic multi-frequency organic hand-packed snow irregularity
			var d1 := sin(dir.x * 3.6 + 0.5) * cos(dir.y * 3.1 - 0.3) * sin(dir.z * 3.4 + 0.9) * 0.055
			var d2 := cos(dir.x * 6.4 - dir.z * 5.8 + 1.1) * sin(dir.y * 5.9 + 0.4) * 0.028
			var d3 := sin((dir.x + dir.y - dir.z) * 9.5) * 0.014
			# Subtle overall asymmetry (hand-compressed slightly oblate & organic)
			var disp := 1.0 + d1 + d2 + d3
			var p := Vector3(dir.x * 1.02, dir.y * 0.96, dir.z * 1.01) * (radius * disp)

			# Soft crevice darkening in compacted indentations & subtle bright snow ridges
			var shade := clampf(0.935 + (d1 + d2) * 0.85, 0.86, 1.0)
			var col := Color(shade * 0.965, shade * 0.985, minf(1.0, shade * 1.02), 1.0)

			row_pos.append(p)
			row_uv.append(Vector2(u * 2.0, v * 2.0))
			row_col.append(col)

		grid_pos.append(row_pos)
		grid_uv.append(row_uv)
		grid_col.append(row_col)

	for r in range(rings):
		for s in range(segments):
			var p00: Vector3 = grid_pos[r][s]
			var p10: Vector3 = grid_pos[r + 1][s]
			var p11: Vector3 = grid_pos[r + 1][s + 1]
			var p01: Vector3 = grid_pos[r][s + 1]

			var uv00: Vector2 = grid_uv[r][s]
			var uv10: Vector2 = grid_uv[r + 1][s]
			var uv11: Vector2 = grid_uv[r + 1][s + 1]
			var uv01: Vector2 = grid_uv[r][s + 1]

			var c00: Color = grid_col[r][s]
			var c10: Color = grid_col[r + 1][s]
			var c11: Color = grid_col[r + 1][s + 1]
			var c01: Color = grid_col[r][s + 1]

			if r > 0:
				st.set_color(c00)
				st.set_uv(uv00)
				st.add_vertex(p00)
				st.set_color(c10)
				st.set_uv(uv10)
				st.add_vertex(p10)
				st.set_color(c01)
				st.set_uv(uv01)
				st.add_vertex(p01)
			if r < rings - 1:
				st.set_color(c10)
				st.set_uv(uv10)
				st.add_vertex(p10)
				st.set_color(c11)
				st.set_uv(uv11)
				st.add_vertex(p11)
				st.set_color(c01)
				st.set_uv(uv01)
				st.add_vertex(p01)

	st.generate_normals()
	st.generate_tangents()
	var mesh := st.commit()
	var final_mat: Material = mat if mat != null else create_natural_snowball_material()
	if mesh.get_surface_count() > 0:
		mesh.surface_set_material(0, final_mat)
	if use_cache:
		_snowball_unit_mesh = mesh
	return mesh


## Applies subtle rim lighting and shadow casting to character meshes so
## the Nutcracker and Mouse Soldiers stay clearly readable on both bright snow
## and warm dark parquet without glowing artificially.
static func polish_character_materials(
	root_node: Node,
	rim_strength: float = 0.42,
	rim_tint: float = 0.35,
	albedo_tint: Color = Color(1.0, 1.0, 1.0, 1.0)
) -> void:
	if root_node == null:
		return
	var stack: Array[Node] = [root_node]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		for child in cur.get_children():
			stack.append(child)
		if cur is MeshInstance3D:
			var mi := cur as MeshInstance3D
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			if mi.mesh == null:
				continue
			for s in range(mi.mesh.get_surface_count()):
				var src_mat := mi.get_active_material(s)
				if src_mat is StandardMaterial3D:
					var m := (src_mat as StandardMaterial3D).duplicate() as StandardMaterial3D
					m.rim_enabled = true
					m.rim = rim_strength
					m.rim_tint = rim_tint
					if albedo_tint != Color(1.0, 1.0, 1.0, 1.0):
						m.albedo_color = Color(
							m.albedo_color.r * albedo_tint.r,
							m.albedo_color.g * albedo_tint.g,
							m.albedo_color.b * albedo_tint.b,
							m.albedo_color.a
						)
					mi.set_surface_override_material(s, m)
