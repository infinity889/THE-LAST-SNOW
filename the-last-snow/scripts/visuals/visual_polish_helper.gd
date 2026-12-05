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
			var halo := exp(-r * r * 5.2) * 0.72 + exp(-r * r * 18.0) * 0.28
			var fade := clampf(1.0 - smoothstep(0.68, 1.0, r), 0.0, 1.0)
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


static func create_natural_snowball_material() -> StandardMaterial3D:
	if _snowball_normal_tex == null:
		var noise := FastNoiseLite.new()
		noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		noise.frequency = 0.06
		noise.fractal_octaves = 3
		_snowball_normal_tex = NoiseTexture2D.new()
		_snowball_normal_tex.width = 128
		_snowball_normal_tex.height = 128
		_snowball_normal_tex.seamless = true
		_snowball_normal_tex.as_normal_map = true
		_snowball_normal_tex.bump_strength = 2.8
		_snowball_normal_tex.noise = noise

	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.84, 0.875, 0.91, 1.0)
	mat.roughness = 0.93
	mat.metallic = 0.0
	mat.metallic_specular = 0.15
	mat.emission_enabled = false
	mat.normal_enabled = true
	mat.normal_scale = 0.72
	mat.normal_texture = _snowball_normal_tex
	mat.rim_enabled = true
	mat.rim = 0.16
	mat.rim_tint = 0.25
	return mat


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
						m.albedo_color = albedo_tint
					mi.set_surface_override_material(s, m)
