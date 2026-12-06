class_name CastleWallManager
extends Node3D

## Manages the four persistent magical defensive snow walls surrounding the
## mechanical toy castle (CastleSnowWall_North / South / East / West).
## Reuses res://scenes/snow/snow_wall.tscn (no duplicate wall systems),
## coordinates cinematic emergence, idempotent skip/restart initialization,
## camera-aware repair target selection, safe restoration occupancy checks,
## and single-source-of-truth snowball consumption.

const SnowWallScene := preload("res://scenes/snow/snow_wall.tscn")

signal wall_damaged(wall: SnowWall, damage: float, remaining_hp: float)
signal wall_destroyed(wall: SnowWall)
signal wall_repaired(wall: SnowWall, restored_hp: float, cost: int)
signal wall_restored(wall: SnowWall, new_hp: float, cost: int)
signal repair_feedback(reason: StringName, wall: SnowWall)

@export_group("Perimeter Layout")
@export var perimeter_radius: float = 4.45
@export var wall_width: float = 4.35
@export var wall_height: float = 1.05
@export var wall_depth: float = 0.86

@export_group("Repair & Restoration")
@export var repair_interaction_range: float = 3.25
@export var repair_cooldown_sec: float = 0.45
@export var wall_max_health: float = 100.0
@export var wall_repair_amount: float = 25.0
@export var wall_restore_health: float = 50.0
@export var wall_repair_cost: int = 1
@export var wall_restore_cost: int = 2
@export var restore_player_margin: float = 0.48
@export var restore_enemy_margin: float = 0.18

var _parlor: Node = null
var _snow_grid: Node = null
var _castle_center: Vector3 = Vector3.ZERO
var _walls: Array[SnowWall] = []
var _walls_by_name: Dictionary = {}
var _current_target_wall: SnowWall = null
var _repair_cooldown_timer: float = 0.0
var _walls_created: bool = false


func configure(parlor: Node, snow_grid: Node) -> void:
	_parlor = parlor
	_snow_grid = snow_grid
	_castle_center = Vector3.ZERO
	if _parlor != null and _parlor.has_method("get_marker_position"):
		var ct: Vector3 = _parlor.call("get_marker_position", "Castle_Target")
		_castle_center = Vector3(ct.x, 0.0, ct.z)
	_ensure_walls_created()


func _process(delta: float) -> void:
	if _repair_cooldown_timer > 0.0:
		_repair_cooldown_timer = maxf(0.0, _repair_cooldown_timer - delta)


func _ensure_walls_created() -> void:
	if _walls_created and _walls.size() == 4:
		return

	# Reuse existing children if already present (strict idempotency, never duplicates)
	var specs: Array[Dictionary] = [
		{
			"name": "CastleSnowWall_North",
			"slot": "North",
			"offset": Vector3(0.0, 0.0, -perimeter_radius),
			"rot_y": 0.0,
			"label_ru": "СНЕЖНАЯ СТЕНА (СЕВЕР)",
		},
		{
			"name": "CastleSnowWall_South",
			"slot": "South",
			"offset": Vector3(0.0, 0.0, perimeter_radius),
			"rot_y": PI,
			"label_ru": "СНЕЖНАЯ СТЕНА (ЮГ)",
		},
		{
			"name": "CastleSnowWall_East",
			"slot": "East",
			"offset": Vector3(perimeter_radius, 0.0, 0.0),
			"rot_y": -PI * 0.5,
			"label_ru": "СНЕЖНАЯ СТЕНА (ВОСТОК)",
		},
		{
			"name": "CastleSnowWall_West",
			"slot": "West",
			"offset": Vector3(-perimeter_radius, 0.0, 0.0),
			"rot_y": PI * 0.5,
			"label_ru": "СНЕЖНАЯ СТЕНА (ЗАПАД)",
		},
	]

	_walls.clear()
	_walls_by_name.clear()

	for sp in specs:
		var wname := String(sp["name"])
		var wall := get_node_or_null(wname) as SnowWall
		if wall == null:
			wall = SnowWallScene.instantiate() as SnowWall
			wall.name = wname
			add_child(wall)

		wall.max_health = wall_max_health
		wall.repair_amount = wall_repair_amount
		wall.restore_health_amount = wall_restore_health
		wall.repair_cost = wall_repair_cost
		wall.restore_cost = wall_restore_cost
		wall.wall_width = wall_width
		wall.wall_height = wall_height
		wall.wall_depth = wall_depth

		var pos: Vector3 = _castle_center + (sp["offset"] as Vector3)
		wall.setup_castle_wall(
			String(sp["slot"]),
			_snow_grid,
			pos,
			float(sp["rot_y"]),
			String(sp["label_ru"])
		)

		if not wall.wall_damaged.is_connected(_on_wall_damaged):
			wall.wall_damaged.connect(_on_wall_damaged)
		if not wall.wall_destroyed.is_connected(_on_wall_destroyed):
			wall.wall_destroyed.connect(_on_wall_destroyed)

		_walls.append(wall)
		_walls_by_name[wname] = wall

	_walls_created = true


func reset_to_pre_cinematic() -> void:
	_ensure_walls_created()
	_current_target_wall = null
	_repair_cooldown_timer = 0.0
	for wall in _walls:
		if is_instance_valid(wall):
			wall.set_targeted_highlight(false, false)
			wall.set_pre_cinematic_hidden()


## Animates all four defensive snow walls rising organically as the magical wave
## sweeps over the castle from the southwest snow globe (West & South rise slightly
## ahead of North & East for a natural directional wave sweep).
func set_formation_progress(global_progress: float) -> void:
	_ensure_walls_created()
	var g := clampf(global_progress, 0.0, 1.0)
	var stagger := {
		"CastleSnowWall_West": 0.0,
		"CastleSnowWall_South": 0.06,
		"CastleSnowWall_North": 0.14,
		"CastleSnowWall_East": 0.20,
	}
	for wall in _walls:
		if not is_instance_valid(wall):
			continue
		var delay := float(stagger.get(wall.name, 0.0))
		var local_p := clampf((g - delay) / maxf(0.2, 1.0 - delay), 0.0, 1.0)
		wall.set_formation_progress(local_p)


## Idempotent post-cinematic / skip / restart finalizer.
## Guarantees all 4 walls exist at full health with collision active, zero duplicates.
func finalize_initial_walls(play_sparkle: bool = false) -> void:
	_ensure_walls_created()
	_current_target_wall = null
	_repair_cooldown_timer = 0.0
	for wall in _walls:
		if is_instance_valid(wall):
			wall.set_targeted_highlight(false, false)
			wall.finalize_formed_full(play_sparkle)


func get_walls() -> Array[SnowWall]:
	return _walls


func get_wall_by_name(wall_name: String) -> SnowWall:
	return _walls_by_name.get(wall_name, null) as SnowWall


func get_intact_wall_count() -> int:
	var n := 0
	for wall in _walls:
		if is_instance_valid(wall) and wall.is_intact():
			n += 1
	return n


func get_current_target_wall() -> SnowWall:
	return _current_target_wall


func clear_highlights() -> void:
	_current_target_wall = null
	for wall in _walls:
		if is_instance_valid(wall):
			wall.set_targeted_highlight(false, false)


## Selects the best wall candidate for repair/restoration in either camera mode:
## - First-Person: prefers the wall under/near the crosshair within range (never behind player).
## - Isometric: prefers the wall hovered by the mouse cursor within range, falling back
##   to the nearest valid damaged/destroyed wall in interaction range.
func select_repair_target(
	player: NutcrackerController,
	is_first_person: bool,
	gameplay_camera: Camera3D = null
) -> SnowWall:
	if player == null or not is_instance_valid(player):
		return null
	var player_pos := player.global_position if player.is_inside_tree() else player.position

	if is_first_person:
		var fp_cam := player.get_first_person_camera()
		var ray_origin := fp_cam.global_position if (fp_cam != null and fp_cam.is_inside_tree()) else (player_pos + Vector3(0.0, 1.42, 0.0))
		var ray_dir := (-fp_cam.global_basis.z).normalized() if (fp_cam != null and fp_cam.is_inside_tree()) else player.facing_direction.normalized()

		# 1. Exact crosshair ray hit on any wall OBB within repair_interaction_range
		var best_ray_wall: SnowWall = null
		var best_ray_dist := INF
		for wall in _walls:
			if not is_instance_valid(wall) or not wall.is_formed():
				continue
			var surf_d := wall.get_distance_to_surface_xz(player_pos)
			if surf_d > repair_interaction_range:
				continue
			var hit_t := wall.ray_intersects_bounds(ray_origin, ray_dir, repair_interaction_range + 2.0)
			if hit_t >= 0.0 and hit_t < best_ray_dist:
				best_ray_dist = hit_t
				best_ray_wall = wall
		if best_ray_wall != null:
			return best_ray_wall

		# 2. Generous forward-cone fallback in FP (still strictly in front of camera, never behind!)
		var best_cone_wall: SnowWall = null
		var best_cone_score := -INF
		for wall in _walls:
			if not is_instance_valid(wall) or not wall.is_formed():
				continue
			var surf_d := wall.get_distance_to_surface_xz(player_pos)
			if surf_d > repair_interaction_range:
				continue
			var closest := wall.get_closest_point_xz(player_pos) + Vector3(0.0, 0.55, 0.0)
			var to_wall := (closest - ray_origin).normalized()
			var align := to_wall.dot(ray_dir)
			if align < 0.45:
				continue
			var priority := 0.35 if (wall.is_damaged() or wall.is_destroyed()) else 0.0
			var score := align * 2.0 - surf_d * 0.35 + priority
			if score > best_cone_score:
				best_cone_score = score
				best_cone_wall = wall
		return best_cone_wall

	# ISOMETRIC MODE:
	# 1. Check mouse cursor projection first (if inside tree & camera valid)
	var cursor_world := Vector3.INF
	if is_inside_tree():
		var cam := gameplay_camera if gameplay_camera != null else get_viewport().get_camera_3d()
		if cam != null:
			var mpos := get_viewport().get_mouse_position()
			var ro := cam.project_ray_origin(mpos)
			var rd := cam.project_ray_normal(mpos)
			var hit: Variant = Plane(Vector3.UP, 0.45).intersects_ray(ro, rd)
			if hit != null:
				cursor_world = hit as Vector3

	if cursor_world.is_finite():
		var hovered_wall: SnowWall = null
		var hovered_dist := 1.45
		for wall in _walls:
			if not is_instance_valid(wall) or not wall.is_formed():
				continue
			var player_surf_d := wall.get_distance_to_surface_xz(player_pos)
			if player_surf_d > repair_interaction_range:
				continue
			var cur_d := wall.get_distance_to_surface_xz(cursor_world)
			if cur_d < hovered_dist:
				hovered_dist = cur_d
				hovered_wall = wall
		if hovered_wall != null:
			return hovered_wall

	# 2. Nearest valid damaged/destroyed wall within interaction range (favoring facing direction)
	var best_iso_wall: SnowWall = null
	var best_iso_score := INF
	var fwd := Vector3(player.facing_direction.x, 0.0, player.facing_direction.z)
	if fwd.length_squared() > 0.001:
		fwd = fwd.normalized()
	else:
		fwd = Vector3.FORWARD

	for wall in _walls:
		if not is_instance_valid(wall) or not wall.is_formed():
			continue
		var surf_d := wall.get_distance_to_surface_xz(player_pos)
		if surf_d > repair_interaction_range:
			continue
		var closest := wall.get_closest_point_xz(player_pos)
		var to_w := Vector3(closest.x - player_pos.x, 0.0, closest.z - player_pos.z)
		var facing_pen := 0.0
		if to_w.length_squared() > 0.01:
			var dot_f := to_w.normalized().dot(fwd)
			# Strongly prefer walls in front / beside player rather than directly behind
			if dot_f < -0.35 and surf_d > 1.25:
				continue
			facing_pen = (1.0 - dot_f) * 0.45
		var actionable_bonus := -1.1 if (wall.is_damaged() or wall.is_destroyed()) else 0.6
		var score := surf_d + facing_pen + actionable_bonus
		if score < best_iso_score:
			best_iso_score = score
			best_iso_wall = wall

	return best_iso_wall


## Checks whether a destroyed wall's volume is completely clear of the player and enemies
## so restoration never traps or crushes actors.
func is_restore_position_clear(wall: SnowWall, player: Node3D = null) -> Dictionary:
	if wall == null or not is_instance_valid(wall):
		return {"clear": false, "reason": &"invalid_wall"}

	if player != null and is_instance_valid(player):
		var ppos := player.global_position if player.is_inside_tree() else player.position
		if wall.contains_circle_xz(ppos, restore_player_margin, 0.04):
			return {"clear": false, "reason": &"position_blocked_player"}

	if is_inside_tree():
		for node in get_tree().get_nodes_in_group(&"mouse_enemies"):
			if not is_instance_valid(node) or not (node is Node3D):
				continue
			var n3 := node as Node3D
			var e_rad := float(n3.get("hit_radius")) if n3.get("hit_radius") != null else 0.55
			if wall.contains_circle_xz(n3.global_position, e_rad, restore_enemy_margin):
				return {"clear": false, "reason": &"position_blocked_enemy"}

	return {"clear": true, "reason": &""}


## Updates wall highlights and returns contextual prompt payload for GameplayHUD.
func update_targeting_and_highlights(
	player: NutcrackerController,
	is_first_person: bool,
	gameplay_camera: Camera3D = null
) -> Dictionary:
	var target := select_repair_target(player, is_first_person, gameplay_camera)
	_current_target_wall = target

	var player_pos := player.global_position if (player != null and player.is_inside_tree()) else Vector3.ZERO
	var target_actionable := target != null and (target.is_damaged() or target.is_destroyed())
	for wall in _walls:
		if not is_instance_valid(wall):
			continue
		var in_range := (player != null) and wall.get_distance_to_surface_xz(player_pos) <= repair_interaction_range
		var hl := (wall == target) and (wall.is_damaged() or wall.is_destroyed())
		# In First-Person, when the sleek bottom HUD card already shows the targeted damaged wall,
		# suppress the redundant close-up 3D bar right above the wall to keep view clean.
		var suppress_3d := is_first_person and hl
		wall.set_targeted_highlight(hl, in_range, suppress_3d)

	if not target_actionable or player == null:
		return {"visible": false}

	var snowballs := player.get_snowball_count()
	var is_dest := target.is_destroyed()
	var is_dmg := target.is_damaged()
	var prompt_text := ""
	var can_act := false

	if is_dest:
		var clearance := is_restore_position_clear(target, player)
		if not bool(clearance["clear"]):
			prompt_text = Loc.t(&"wall_prompt_clear_space")
			can_act = false
		elif snowballs < target.restore_cost:
			prompt_text = Loc.t(&"wall_prompt_restore_lack", [target.restore_cost])
			can_act = false
		else:
			prompt_text = Loc.t(&"wall_prompt_restore", [target.restore_cost])
			can_act = true
	elif is_dmg:
		if snowballs < target.repair_cost:
			prompt_text = Loc.t(&"wall_prompt_repair_lack", [target.repair_cost])
			can_act = false
		else:
			prompt_text = Loc.t(&"wall_prompt_repair", [target.repair_cost])
			can_act = true
	else:
		# Healthy wall directly aimed at: subtle status only, no repair cost prompt
		return {
			"visible": true,
			"wall_name": target.get_localized_display_name(),
			"current_hp": target.current_health,
			"max_hp": target.max_health,
			"is_destroyed": false,
			"prompt_text": Loc.t(&"wall_prompt_full"),
			"can_act": false,
			"is_full": true,
		}

	return {
		"visible": true,
		"wall_name": target.get_localized_display_name(),
		"current_hp": target.current_health,
		"max_hp": target.max_health,
		"is_destroyed": is_dest,
		"prompt_text": prompt_text,
		"can_act": can_act,
		"is_full": false,
	}


## Validates and performs repair OR destroyed-wall restoration atomically using
## the player's authoritative ParlorSnowballController inventory.
## Guarantees snowballs are consumed EXACTLY ONCE and ONLY when validation passes.
func try_repair_or_restore(wall: SnowWall, player: NutcrackerController) -> Dictionary:
	if _repair_cooldown_timer > 0.001:
		return {"ok": false, "reason": &"cooldown", "action": &"none"}
	if wall == null or not is_instance_valid(wall) or not wall.is_formed():
		repair_feedback.emit(&"no_wall_in_range", null)
		return {"ok": false, "reason": &"no_wall_in_range", "action": &"none"}
	if player == null or not is_instance_valid(player):
		return {"ok": false, "reason": &"invalid_player", "action": &"none"}

	var player_pos := player.global_position if player.is_inside_tree() else player.position
	if wall.get_distance_to_surface_xz(player_pos) > repair_interaction_range:
		repair_feedback.emit(&"out_of_range", wall)
		return {"ok": false, "reason": &"out_of_range", "action": &"none"}

	var sb := player.get_snowball_controller()
	if sb == null:
		return {"ok": false, "reason": &"no_inventory", "action": &"none"}

	# Branch A: Restore completely destroyed defensive wall
	if wall.is_destroyed():
		var cost := maxi(1, wall.restore_cost)
		if sb.get_snowball_count() < cost:
			repair_feedback.emit(&"insufficient_snowballs_restore", wall)
			return {"ok": false, "reason": &"insufficient_snowballs", "action": &"restore", "cost": cost}
		var clearance := is_restore_position_clear(wall, player)
		if not bool(clearance["clear"]):
			var r_key: StringName = clearance["reason"]
			repair_feedback.emit(r_key, wall)
			return {"ok": false, "reason": r_key, "action": &"restore", "cost": cost}
		if not sb.consume_snowballs(cost):
			repair_feedback.emit(&"insufficient_snowballs_restore", wall)
			return {"ok": false, "reason": &"insufficient_snowballs", "action": &"restore", "cost": cost}

		wall.restore_wall(wall.restore_health_amount)
		_repair_cooldown_timer = repair_cooldown_sec
		player.play_repair_animation(wall.get_closest_point_xz(player_pos))
		wall_restored.emit(wall, wall.current_health, cost)
		return {
			"ok": true,
			"reason": &"",
			"action": &"restore",
			"wall": wall,
			"hp_restored": wall.current_health,
			"cost": cost,
		}

	# Branch B: Repair partially damaged snow wall
	if wall.is_full_health():
		repair_feedback.emit(&"wall_full_health", wall)
		return {"ok": false, "reason": &"wall_full_health", "action": &"repair", "cost": 0}

	var rep_cost := maxi(1, wall.repair_cost)
	if sb.get_snowball_count() < rep_cost:
		repair_feedback.emit(&"insufficient_snowballs_repair", wall)
		return {"ok": false, "reason": &"insufficient_snowballs", "action": &"repair", "cost": rep_cost}
	if not sb.consume_snowballs(rep_cost):
		repair_feedback.emit(&"insufficient_snowballs_repair", wall)
		return {"ok": false, "reason": &"insufficient_snowballs", "action": &"repair", "cost": rep_cost}

	var restored := wall.repair(wall.repair_amount)
	_repair_cooldown_timer = repair_cooldown_sec
	player.play_repair_animation(wall.get_closest_point_xz(player_pos))
	wall_repaired.emit(wall, restored, rep_cost)
	return {
		"ok": true,
		"reason": &"",
		"action": &"repair",
		"wall": wall,
		"hp_restored": restored,
		"cost": rep_cost,
	}


func _on_wall_damaged(wall: Node3D, damage: float, remaining_hp: float) -> void:
	if wall is SnowWall:
		wall_damaged.emit(wall as SnowWall, damage, remaining_hp)


func _on_wall_destroyed(wall: Node3D, _returned_mass: float) -> void:
	if wall is SnowWall:
		wall_destroyed.emit(wall as SnowWall)
