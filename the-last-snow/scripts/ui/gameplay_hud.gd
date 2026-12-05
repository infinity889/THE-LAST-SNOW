class_name GameplayHUD
extends CanvasLayer

## Compact premium Victorian Christmas gameplay HUD, Pause overlay, and Defeat screen.
## Remains completely hidden during the introductory cinematic.
## Unifies tutorial instructions, objective text, and transient notifications into a
## single sleek top ribbon so the upper battlefield stays unobstructed.

signal resume_requested()
signal restart_requested(replay_intro: bool)
signal main_menu_requested()

const COL_GOLD := Color("#D8B86A")
const COL_GOLD_MUTED := Color("#B89852")
const COL_NAVY := Color("#0C1322")
const COL_BURGUNDY := Color("#6E2028")
const COL_CRIMSON := Color("#A8303A")
const COL_AMBER := Color("#DF943E")
const COL_ICE := Color("#8FD4FA")
const COL_SNOW := Color("#EAF4FC")
const COL_IVORY := Color("#F4EFE3")
const COL_IVORY_MUTED := Color("#D7CEBC")

var _hud_root: Control = null
var _castle_panel: PanelContainer = null
var _castle_label: Label = null
var _castle_value_label: Label = null
var _castle_bar: ProgressBar = null
var _castle_fill_style: StyleBoxFlat = null

var _objective_panel: PanelContainer = null
var _objective_label: Label = null
var _objective_style_normal: StyleBoxFlat = null
var _objective_style_toast: StyleBoxFlat = null

var _snowball_label: Label = null
var _snowball_value_label: Label = null
var _snowball_bar: ProgressBar = null
var _snowball_slot_icons: Array[Panel] = []
var _snowball_slot_filled_style: StyleBoxFlat = null
var _snowball_slot_empty_style: StyleBoxFlat = null
var _speed_label: Label = null
var _speed_bar: ProgressBar = null
var _speed_fill_style: StyleBoxFlat = null

var _hints_panel: PanelContainer = null
var _hints_label: Label = null
var _crosshair_root: Control = null
var _crosshair_parts: Array[ColorRect] = []
var _is_first_person_hud: bool = true
var _is_holding_snowball_hud: bool = false

var _pause_overlay: ColorRect = null
var _defeat_overlay: ColorRect = null
var _defeat_stats_label: Label = null
var _victory_overlay: ColorRect = null
var _victory_stats_label: Label = null

var _boss_panel: PanelContainer = null
var _boss_label: Label = null
var _boss_crowns_label: Label = null
var _boss_bar: ProgressBar = null
var _target_boss_val: float = 240.0

var _current_objective_text: String = ""
var _toast_timer: float = 0.0
var _toast_fade_t: float = 0.0
var _castle_hp_ratio: float = 1.0
var _ui_time: float = 0.0
var _target_castle_val: float = 100.0
var _target_snowball_val: float = 0.0


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	set_hud_visible(false)
	set_pause_visible(false)
	set_defeat_visible(false)
	set_victory_visible(false)
	set_boss_bar_visible(false)


func _process(delta: float) -> void:
	_ui_time += delta

	# Smooth restrained progress bar interpolation
	if _castle_bar != null:
		_castle_bar.value = lerpf(_castle_bar.value, _target_castle_val, clampf(delta * 10.0, 0.0, 1.0))
	if _snowball_bar != null:
		_snowball_bar.value = lerpf(_snowball_bar.value, _target_snowball_val, clampf(delta * 12.0, 0.0, 1.0))
	if _boss_bar != null:
		_boss_bar.value = lerpf(_boss_bar.value, _target_boss_val, clampf(delta * 10.0, 0.0, 1.0))

	# Subtle restrained pulse on castle bar when critically low
	if _castle_fill_style != null and _castle_hp_ratio < 0.38:
		var pulse := 0.5 + 0.5 * sin(_ui_time * 5.0)
		_castle_fill_style.bg_color = COL_CRIMSON.lerp(Color("#D6484E"), pulse * 0.45)

	# Unified top-center ribbon toast timer -> smoothly reverts to active objective/tutorial
	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_fade_t < 1.0:
			_toast_fade_t = minf(1.0, _toast_fade_t + delta * 6.0)
			if _objective_panel != null:
				_objective_panel.modulate.a = lerpf(0.72, 1.0, _toast_fade_t)
		if _toast_timer <= 0.0:
			_apply_banner_state(false, "")


func set_hud_visible(vis: bool) -> void:
	if _hud_root != null:
		_hud_root.visible = vis
	_sync_crosshair_visibility()


func set_first_person_mode(enabled: bool) -> void:
	_is_first_person_hud = enabled
	_sync_crosshair_visibility()
	_refresh_hints_text()


func is_crosshair_visible() -> bool:
	return _crosshair_root != null and _crosshair_root.visible


func _sync_crosshair_visibility() -> void:
	if _crosshair_root == null:
		return
	var hud_on := _hud_root != null and _hud_root.visible
	var pause_on := _pause_overlay != null and _pause_overlay.visible
	var defeat_on := _defeat_overlay != null and _defeat_overlay.visible
	var victory_on := _victory_overlay != null and _victory_overlay.visible
	_crosshair_root.visible = hud_on and _is_first_person_hud and not pause_on and not defeat_on and not victory_on


func set_pause_visible(vis: bool) -> void:
	if _pause_overlay != null:
		_pause_overlay.visible = vis
	_sync_crosshair_visibility()


func set_defeat_visible(vis: bool, defeated_count: int = 0) -> void:
	if _defeat_overlay != null:
		_defeat_overlay.visible = vis
	if vis and _defeat_stats_label != null:
		_defeat_stats_label.text = "Остановлено мышей-солдат: %d" % defeated_count
	_sync_crosshair_visibility()


func set_victory_visible(vis: bool, defeated_count: int = 0) -> void:
	if _victory_overlay != null:
		_victory_overlay.visible = vis
	if vis and _victory_stats_label != null:
		_victory_stats_label.text = "Крысиный король повержен! Остановлено мышей: %d" % defeated_count
	_sync_crosshair_visibility()


func set_boss_bar_visible(vis: bool) -> void:
	if _boss_panel != null:
		_boss_panel.visible = vis


func update_boss_health(current_hp: float, max_hp: float, crowns_left: int) -> void:
	var max_safe := maxf(1.0, max_hp)
	_target_boss_val = clampf(current_hp, 0.0, max_safe)
	if _boss_bar != null:
		_boss_bar.max_value = max_safe
		if absf(_boss_bar.value - _target_boss_val) > max_safe * 0.5:
			_boss_bar.value = _target_boss_val
	if _boss_crowns_label != null:
		_boss_crowns_label.text = "♛ %d / 7" % clampi(crowns_left, 0, 7)


func update_castle_health(current: float, maximum: float) -> void:
	var max_safe := maxf(1.0, maximum)
	_castle_hp_ratio = clampf(current / max_safe, 0.0, 1.0)
	_target_castle_val = clampf(current, 0.0, max_safe)
	if _castle_value_label != null:
		_castle_value_label.text = "%d / %d" % [int(roundf(current)), int(roundf(maximum))]
	if _castle_bar != null:
		_castle_bar.max_value = max_safe
		if absf(_castle_bar.value - _target_castle_val) > max_safe * 0.5:
			_castle_bar.value = _target_castle_val
	if _castle_fill_style != null and _castle_hp_ratio >= 0.38:
		_castle_fill_style.bg_color = COL_CRIMSON.lerp(Color("#B83B40"), _castle_hp_ratio * 0.4)


func update_objective(text: String) -> void:
	_current_objective_text = text
	if _toast_timer <= 0.0:
		_apply_banner_state(false, "")


func update_snowball(snowball_count: float, max_snowballs: float, _speed_multiplier: float, is_holding: bool) -> void:
	var max_safe := maxf(1.0, max_snowballs)
	var count_i := int(roundf(clampf(snowball_count, 0.0, max_safe)))
	var max_i := int(roundf(max_safe))
	_target_snowball_val = clampf(snowball_count, 0.0, max_safe)
	if _snowball_value_label != null:
		_snowball_value_label.text = "%d / %d" % [count_i, max_i]
	if _snowball_bar != null:
		_snowball_bar.max_value = max_safe
		if count_i <= 0:
			_snowball_bar.value = 0.0
	for i in range(_snowball_slot_icons.size()):
		var slot := _snowball_slot_icons[i]
		slot.visible = i < max_i
		var filled := i < count_i
		slot.add_theme_stylebox_override(
			"panel",
			_snowball_slot_filled_style if filled else _snowball_slot_empty_style
		)
	if _speed_label != null:
		var status_text := "Руки полны" if count_i >= max_i else ("В руках: %d шт." % count_i if count_i > 0 else "Пусто [E]")
		_speed_label.text = status_text
		var status_col := COL_GOLD if count_i >= max_i else (COL_ICE if count_i > 0 else COL_IVORY_MUTED)
		_speed_label.add_theme_color_override("font_color", status_col)
		if _speed_fill_style != null:
			_speed_fill_style.bg_color = status_col
	if _speed_bar != null:
		_speed_bar.value = clampf((float(count_i) / max_safe) * 100.0, 0.0, 100.0)
	_is_holding_snowball_hud = is_holding
	_refresh_hints_text()
	_sync_crosshair_tint()


func _refresh_hints_text() -> void:
	if _hints_label == null:
		return
	if _is_first_person_hud:
		if _is_holding_snowball_hud:
			_hints_label.text = "ЛКМ  Кинуть снежок   ·   E  Поднять ещё   ·   ПКМ  Прицел   ·   V  Камера   ·   ESC  Пауза"
		else:
			_hints_label.text = "WASD  Движение   ·   Мышь  Обзор   ·   E  Поднять снег   ·   V  Камера   ·   ESC  Пауза"
	else:
		if _is_holding_snowball_hud:
			_hints_label.text = "ЛКМ  Кинуть снежок   ·   E  Поднять ещё   ·   ПКМ  Прицел   ·   V  Камера   ·   ESC  Пауза"
		else:
			_hints_label.text = "WASD  Движение   ·   E  Поднять снег в руки   ·   V  Камера   ·   ESC  Пауза"


func _sync_crosshair_tint() -> void:
	var tint := COL_ICE if _is_holding_snowball_hud else COL_GOLD
	for rect in _crosshair_parts:
		rect.color = Color(tint.r, tint.g, tint.b, 0.90)


func show_toast(text: String, duration: float = 2.4) -> void:
	if text.is_empty():
		return
	# Avoid redundant banner flicker if toast duplicates the active objective
	if text == _current_objective_text:
		return
	_toast_timer = duration
	_toast_fade_t = 0.0
	_apply_banner_state(true, text)


func _apply_banner_state(is_toast: bool, toast_text: String) -> void:
	if _objective_panel == null or _objective_label == null:
		return
	var display_text := toast_text if is_toast else _current_objective_text
	if display_text.is_empty():
		_objective_panel.visible = false
		return
	_objective_panel.visible = true
	_objective_panel.modulate.a = 1.0
	_objective_label.text = "❄  %s  ❄" % display_text
	if is_toast and _objective_style_toast != null:
		_objective_panel.add_theme_stylebox_override("panel", _objective_style_toast)
	elif _objective_style_normal != null:
		_objective_panel.add_theme_stylebox_override("panel", _objective_style_normal)


func _build_ui() -> void:
	var serif := SystemFont.new()
	serif.font_names = PackedStringArray(["Georgia", "Times New Roman", "Cambria", "serif"])

	var clean_sans := SystemFont.new()
	clean_sans.font_names = PackedStringArray(["Segoe UI", "Trebuchet MS", "Verdana", "sans-serif"])

	_hud_root = Control.new()
	_hud_root.name = "GameplayHUDRoot"
	_hud_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hud_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hud_root)

	# =========================================================================
	# TOP BAR (Responsive MarginContainer so HUD scales cleanly at any aspect)
	# =========================================================================
	var top_margin := MarginContainer.new()
	top_margin.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_margin.add_theme_constant_override("margin_left", 14)
	top_margin.add_theme_constant_override("margin_right", 14)
	top_margin.add_theme_constant_override("margin_top", 10)
	top_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(top_margin)

	var top_row := HBoxContainer.new()
	top_row.alignment = BoxContainer.ALIGNMENT_BEGIN
	top_row.add_theme_constant_override("separation", 12)
	top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_margin.add_child(top_row)

	# --- TOP LEFT: Compact Castle Health Card ---
	_castle_panel = PanelContainer.new()
	_castle_panel.custom_minimum_size = Vector2(204, 0)
	_castle_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_castle_panel.add_theme_stylebox_override("panel", _make_card_style(COL_NAVY, COL_GOLD, 0.80))
	_castle_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_child(_castle_panel)

	var castle_box := VBoxContainer.new()
	castle_box.add_theme_constant_override("separation", 5)
	castle_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_castle_panel.add_child(castle_box)

	var castle_header := HBoxContainer.new()
	castle_header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	castle_box.add_child(castle_header)

	_castle_label = Label.new()
	_castle_label.text = "✦ ЗАМОК"
	_castle_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_castle_label.add_theme_font_override("font", serif)
	_castle_label.add_theme_font_size_override("font_size", 13)
	_castle_label.add_theme_color_override("font_color", COL_GOLD)
	castle_header.add_child(_castle_label)

	_castle_value_label = Label.new()
	_castle_value_label.text = "100 / 100"
	_castle_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_castle_value_label.add_theme_font_override("font", clean_sans)
	_castle_value_label.add_theme_font_size_override("font_size", 13)
	_castle_value_label.add_theme_color_override("font_color", COL_IVORY)
	castle_header.add_child(_castle_value_label)

	_castle_bar = ProgressBar.new()
	_castle_bar.max_value = 100.0
	_castle_bar.value = 100.0
	_castle_bar.show_percentage = false
	_castle_bar.custom_minimum_size = Vector2(180, 8)
	_castle_bar.add_theme_stylebox_override("background", _make_bar_bg_style())
	_castle_fill_style = _make_bar_fill_style(COL_CRIMSON.lightened(0.14))
	_castle_bar.add_theme_stylebox_override("fill", _castle_fill_style)
	castle_box.add_child(_castle_bar)

	# --- TOP CENTER: Single Unified Slim Objective / Tutorial / Alert Ribbon ---
	var center_col := VBoxContainer.new()
	center_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_col.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	center_col.add_theme_constant_override("separation", 6)
	center_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_child(center_col)

	var center_spacer := CenterContainer.new()
	center_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_spacer.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	center_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center_col.add_child(center_spacer)

	_objective_style_normal = _make_ribbon_style(COL_NAVY, COL_GOLD, 0.78)
	_objective_style_toast = _make_ribbon_style(COL_BURGUNDY, COL_GOLD, 0.86)

	_objective_panel = PanelContainer.new()
	_objective_panel.add_theme_stylebox_override("panel", _objective_style_normal)
	_objective_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center_spacer.add_child(_objective_panel)

	_objective_label = Label.new()
	_objective_label.text = "❄  Защитите игрушечный замок!  ❄"
	_objective_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_objective_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_objective_label.add_theme_font_override("font", serif)
	_objective_label.add_theme_font_size_override("font_size", 14)
	_objective_label.add_theme_color_override("font_color", COL_IVORY)
	_objective_panel.add_child(_objective_label)

	var boss_center := CenterContainer.new()
	boss_center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	boss_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center_col.add_child(boss_center)

	_boss_panel = PanelContainer.new()
	_boss_panel.custom_minimum_size = Vector2(340, 0)
	_boss_panel.add_theme_stylebox_override("panel", _make_card_style(Color("#1A0D1E"), COL_GOLD, 0.88))
	_boss_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boss_panel.visible = false
	boss_center.add_child(_boss_panel)

	var boss_box := VBoxContainer.new()
	boss_box.add_theme_constant_override("separation", 4)
	boss_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boss_panel.add_child(boss_box)

	var boss_hdr := HBoxContainer.new()
	boss_hdr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	boss_box.add_child(boss_hdr)

	_boss_label = Label.new()
	_boss_label.text = "♛ КРЫСИНЫЙ КОРОЛЬ"
	_boss_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_boss_label.add_theme_font_override("font", serif)
	_boss_label.add_theme_font_size_override("font_size", 13)
	_boss_label.add_theme_color_override("font_color", COL_GOLD)
	boss_hdr.add_child(_boss_label)

	_boss_crowns_label = Label.new()
	_boss_crowns_label.text = "♛ 7 / 7"
	_boss_crowns_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_boss_crowns_label.add_theme_font_override("font", clean_sans)
	_boss_crowns_label.add_theme_font_size_override("font_size", 13)
	_boss_crowns_label.add_theme_color_override("font_color", COL_IVORY)
	boss_hdr.add_child(_boss_crowns_label)

	_boss_bar = ProgressBar.new()
	_boss_bar.max_value = 240.0
	_boss_bar.value = 240.0
	_boss_bar.show_percentage = false
	_boss_bar.custom_minimum_size = Vector2(310, 8)
	_boss_bar.add_theme_stylebox_override("background", _make_bar_bg_style())
	_boss_bar.add_theme_stylebox_override("fill", _make_bar_fill_style(Color("#9D2A3F")))
	boss_box.add_child(_boss_bar)

	# --- TOP RIGHT: Compact Snowball Capacity & Speed Card ---
	var sb_panel := PanelContainer.new()
	sb_panel.custom_minimum_size = Vector2(214, 0)
	sb_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	sb_panel.add_theme_stylebox_override("panel", _make_card_style(COL_NAVY, COL_GOLD_MUTED, 0.80))
	sb_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_child(sb_panel)

	var sb_box := VBoxContainer.new()
	sb_box.add_theme_constant_override("separation", 4)
	sb_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sb_panel.add_child(sb_box)

	var sb_header := HBoxContainer.new()
	sb_header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sb_box.add_child(sb_header)

	_snowball_label = Label.new()
	_snowball_label.text = "❄ СНЕЖКИ В РУКАХ"
	_snowball_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_snowball_label.add_theme_font_override("font", serif)
	_snowball_label.add_theme_font_size_override("font_size", 12)
	_snowball_label.add_theme_color_override("font_color", COL_ICE)
	sb_header.add_child(_snowball_label)

	_snowball_value_label = Label.new()
	_snowball_value_label.text = "0 / 5"
	_snowball_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_snowball_value_label.add_theme_font_override("font", clean_sans)
	_snowball_value_label.add_theme_font_size_override("font_size", 13)
	_snowball_value_label.add_theme_color_override("font_color", COL_SNOW)
	sb_header.add_child(_snowball_value_label)

	_snowball_bar = ProgressBar.new()
	_snowball_bar.max_value = 5.0
	_snowball_bar.value = 0.0
	_snowball_bar.show_percentage = false
	_snowball_bar.custom_minimum_size = Vector2(190, 6)
	_snowball_bar.add_theme_stylebox_override("background", _make_bar_bg_style())
	_snowball_bar.add_theme_stylebox_override("fill", _make_bar_fill_style(COL_ICE))
	sb_box.add_child(_snowball_bar)

	# 5 crisp circular snowball slot icons synchronized 1:1 with authoritative inventory
	_snowball_slot_filled_style = StyleBoxFlat.new()
	_snowball_slot_filled_style.bg_color = Color("#EAF4FC")
	_snowball_slot_filled_style.border_color = Color(COL_GOLD.r, COL_GOLD.g, COL_GOLD.b, 0.90)
	_snowball_slot_filled_style.set_border_width_all(1)
	_snowball_slot_filled_style.set_corner_radius_all(8)

	_snowball_slot_empty_style = StyleBoxFlat.new()
	_snowball_slot_empty_style.bg_color = Color(0.06, 0.09, 0.16, 0.85)
	_snowball_slot_empty_style.border_color = Color(COL_ICE.r, COL_ICE.g, COL_ICE.b, 0.34)
	_snowball_slot_empty_style.set_border_width_all(1)
	_snowball_slot_empty_style.set_corner_radius_all(8)

	var slots_row := HBoxContainer.new()
	slots_row.alignment = BoxContainer.ALIGNMENT_BEGIN
	slots_row.add_theme_constant_override("separation", 6)
	slots_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sb_box.add_child(slots_row)

	_snowball_slot_icons.clear()
	for i in range(5):
		var slot := Panel.new()
		slot.name = "SnowballSlot_%d" % i
		slot.custom_minimum_size = Vector2(14, 14)
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.add_theme_stylebox_override("panel", _snowball_slot_empty_style)
		slots_row.add_child(slot)
		_snowball_slot_icons.append(slot)

	var speed_row := HBoxContainer.new()
	speed_row.add_theme_constant_override("separation", 8)
	speed_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sb_box.add_child(speed_row)

	_speed_label = Label.new()
	_speed_label.text = "Пусто [E]"
	_speed_label.add_theme_font_override("font", clean_sans)
	_speed_label.add_theme_font_size_override("font_size", 11)
	_speed_label.add_theme_color_override("font_color", COL_IVORY_MUTED)
	speed_row.add_child(_speed_label)

	_speed_bar = ProgressBar.new()
	_speed_bar.max_value = 100.0
	_speed_bar.value = 0.0
	_speed_bar.show_percentage = false
	_speed_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_speed_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_speed_bar.custom_minimum_size = Vector2(60, 4)
	_speed_bar.add_theme_stylebox_override("background", _make_bar_bg_style())
	_speed_fill_style = _make_bar_fill_style(COL_ICE)
	_speed_bar.add_theme_stylebox_override("fill", _speed_fill_style)
	speed_row.add_child(_speed_bar)

	# =========================================================================
	# BOTTOM CENTER: Slim, Subtle Control Hints
	# =========================================================================
	var bottom_margin := MarginContainer.new()
	bottom_margin.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom_margin.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bottom_margin.offset_top = -38.0
	bottom_margin.offset_bottom = 0.0
	bottom_margin.add_theme_constant_override("margin_bottom", 8)
	bottom_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(bottom_margin)

	var bottom_center := CenterContainer.new()
	bottom_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_margin.add_child(bottom_center)

	_hints_panel = PanelContainer.new()
	var hints_style := _make_ribbon_style(COL_NAVY, Color(COL_GOLD.r, COL_GOLD.g, COL_GOLD.b, 0.44), 0.62)
	hints_style.content_margin_left = 14.0
	hints_style.content_margin_right = 14.0
	hints_style.content_margin_top = 4.0
	hints_style.content_margin_bottom = 4.0
	_hints_panel.add_theme_stylebox_override("panel", hints_style)
	_hints_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_center.add_child(_hints_panel)

	_hints_label = Label.new()
	_hints_label.text = "WASD  Движение   ·   E  Поднять снег в руки   ·   ESC  Пауза"
	_hints_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hints_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hints_label.add_theme_font_override("font", clean_sans)
	_hints_label.add_theme_font_size_override("font_size", 12)
	_hints_label.add_theme_color_override("font_color", COL_IVORY_MUTED)
	_hints_panel.add_child(_hints_label)

	# =========================================================================
	# CENTER: Refined Victorian First-Person Crosshair
	# =========================================================================
	_crosshair_root = Control.new()
	_crosshair_root.name = "FirstPersonCrosshair"
	_crosshair_root.set_anchors_preset(Control.PRESET_CENTER)
	_crosshair_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crosshair_root.visible = false
	_hud_root.add_child(_crosshair_root)

	_crosshair_parts.clear()
	var tick_specs: Array[Array] = [
		[-1.5, -1.5, 3.0, 3.0],   # center dot
		[-11.0, -1.0, 6.0, 2.0],  # left tick
		[5.0, -1.0, 6.0, 2.0],    # right tick
		[-1.0, -11.0, 2.0, 6.0],  # top tick
		[-1.0, 5.0, 2.0, 6.0],    # bottom tick
	]
	for spec in tick_specs:
		var shadow_r := ColorRect.new()
		shadow_r.color = Color(0.03, 0.05, 0.10, 0.65)
		shadow_r.offset_left = float(spec[0]) - 1.0
		shadow_r.offset_top = float(spec[1]) - 1.0
		shadow_r.offset_right = float(spec[0]) + float(spec[2]) + 1.0
		shadow_r.offset_bottom = float(spec[1]) + float(spec[3]) + 1.0
		shadow_r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_crosshair_root.add_child(shadow_r)

		var fg := ColorRect.new()
		fg.color = Color(COL_GOLD.r, COL_GOLD.g, COL_GOLD.b, 0.90)
		fg.offset_left = float(spec[0])
		fg.offset_top = float(spec[1])
		fg.offset_right = float(spec[0]) + float(spec[2])
		fg.offset_bottom = float(spec[1]) + float(spec[3])
		fg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_crosshair_root.add_child(fg)
		_crosshair_parts.append(fg)

	# =========================================================================
	# PAUSE, DEFEAT & VICTORY OVERLAYS (Refined Victorian Christmas Card)
	# =========================================================================
	_pause_overlay = _build_modal_overlay(
		"PauseOverlay",
		serif,
		clean_sans,
		"ПАУЗА",
		"Защита игрушечного замка приостановлена",
		[
			{"text": "Продолжить", "accent": true, "cb": func() -> void: resume_requested.emit()},
			{"text": "Начать заново", "accent": false, "cb": func() -> void: restart_requested.emit(false)},
			{"text": "Повторить вступление", "accent": false, "cb": func() -> void: restart_requested.emit(true)},
			{"text": "В главное меню", "accent": false, "cb": func() -> void: main_menu_requested.emit()},
		]
	)

	_defeat_overlay = _build_modal_overlay(
		"DefeatOverlay",
		serif,
		clean_sans,
		"ЗАМОК РАЗРУШЕН",
		"Армия Крысиного короля прорвалась к игрушечному замку.",
		[
			{"text": "Заново", "accent": true, "cb": func() -> void: restart_requested.emit(false)},
			{"text": "Сначала (со вступлением)", "accent": false, "cb": func() -> void: restart_requested.emit(true)},
			{"text": "В главное меню", "accent": false, "cb": func() -> void: main_menu_requested.emit()},
		],
		"defeat"
	)

	_victory_overlay = _build_modal_overlay(
		"VictoryOverlay",
		serif,
		clean_sans,
		"ПОБЕДА!",
		"Крысиный король повержен — игрушечный замок и рождественская ночь спасены!",
		[
			{"text": "Играть снова", "accent": true, "cb": func() -> void: restart_requested.emit(false)},
			{"text": "В главное меню", "accent": false, "cb": func() -> void: main_menu_requested.emit()},
		],
		"victory"
	)


func _build_modal_overlay(
	overlay_name: String,
	serif_font: Font,
	sans_font: Font,
	title_text: String,
	subtitle_text: String,
	buttons: Array,
	stats_slot: String = ""
) -> ColorRect:
	var bg := ColorRect.new()
	bg.name = overlay_name
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.03, 0.05, 0.10, 0.78)
	add_child(bg)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(420, 0)
	var card_style := _make_card_style(COL_NAVY, COL_GOLD, 0.94)
	card_style.content_margin_left = 26.0
	card_style.content_margin_right = 26.0
	card_style.content_margin_top = 22.0
	card_style.content_margin_bottom = 22.0
	card.add_theme_stylebox_override("panel", card_style)
	center.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 12)
	card.add_child(vbox)

	var ornament := Label.new()
	ornament.text = "—  ❄  —"
	ornament.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ornament.add_theme_font_override("font", serif_font)
	ornament.add_theme_font_size_override("font_size", 14)
	ornament.add_theme_color_override("font_color", COL_GOLD_MUTED)
	vbox.add_child(ornament)

	var title := Label.new()
	title.text = title_text
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", serif_font)
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", COL_GOLD)
	vbox.add_child(title)

	var sub := Label.new()
	sub.text = subtitle_text
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.add_theme_font_override("font", sans_font)
	sub.add_theme_font_size_override("font_size", 14)
	sub.add_theme_color_override("font_color", COL_IVORY_MUTED)
	vbox.add_child(sub)

	if not stats_slot.is_empty():
		var stats_lbl := Label.new()
		stats_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		stats_lbl.add_theme_font_override("font", sans_font)
		stats_lbl.add_theme_font_size_override("font_size", 14)
		stats_lbl.add_theme_color_override("font_color", COL_ICE)
		vbox.add_child(stats_lbl)
		if stats_slot == "defeat":
			_defeat_stats_label = stats_lbl
		elif stats_slot == "victory":
			_victory_stats_label = stats_lbl

	var btn_box := VBoxContainer.new()
	btn_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	btn_box.add_theme_constant_override("separation", 8)
	vbox.add_child(btn_box)

	for b in buttons:
		var btn := Button.new()
		btn.text = str(b["text"])
		btn.custom_minimum_size = Vector2(236, 40)
		btn.add_theme_font_override("font", sans_font)
		btn.add_theme_font_size_override("font_size", 15)
		var bg_col := COL_BURGUNDY if bool(b["accent"]) else Color(0.11, 0.16, 0.27, 1.0)
		var st := _make_card_style(bg_col, COL_GOLD, 0.96)
		st.content_margin_top = 7.0
		st.content_margin_bottom = 7.0
		btn.add_theme_stylebox_override("normal", st)
		var hover := _make_card_style(bg_col.lightened(0.14), COL_GOLD, 1.0)
		hover.content_margin_top = 7.0
		hover.content_margin_bottom = 7.0
		btn.add_theme_stylebox_override("hover", hover)
		btn.add_theme_color_override("font_color", COL_IVORY)
		var cb: Callable = b["cb"]
		btn.pressed.connect(cb)
		btn_box.add_child(btn)

	return bg


func _make_card_style(bg: Color, border: Color, alpha: float) -> StyleBoxFlat:
	var st := StyleBoxFlat.new()
	st.bg_color = Color(bg.r, bg.g, bg.b, alpha)
	st.border_color = Color(border.r, border.g, border.b, 0.72)
	st.set_border_width_all(1)
	st.set_corner_radius_all(6)
	st.shadow_color = Color(0.0, 0.0, 0.0, 0.34)
	st.shadow_size = 6
	st.shadow_offset = Vector2(0, 2)
	st.content_margin_left = 12.0
	st.content_margin_right = 12.0
	st.content_margin_top = 7.0
	st.content_margin_bottom = 7.0
	return st


func _make_ribbon_style(bg: Color, border: Color, alpha: float) -> StyleBoxFlat:
	var st := StyleBoxFlat.new()
	st.bg_color = Color(bg.r, bg.g, bg.b, alpha)
	st.border_color = Color(border.r, border.g, border.b, 0.68)
	st.set_border_width_all(1)
	st.set_corner_radius_all(14)
	st.shadow_color = Color(0.0, 0.0, 0.0, 0.28)
	st.shadow_size = 5
	st.shadow_offset = Vector2(0, 2)
	st.content_margin_left = 18.0
	st.content_margin_right = 18.0
	st.content_margin_top = 6.0
	st.content_margin_bottom = 6.0
	return st


func _make_bar_bg_style() -> StyleBoxFlat:
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.045, 0.068, 0.125, 0.94)
	st.border_color = Color(COL_GOLD.r, COL_GOLD.g, COL_GOLD.b, 0.30)
	st.set_border_width_all(1)
	st.set_corner_radius_all(3)
	return st


func _make_bar_fill_style(col: Color) -> StyleBoxFlat:
	var st := StyleBoxFlat.new()
	st.bg_color = col
	st.set_corner_radius_all(3)
	return st
