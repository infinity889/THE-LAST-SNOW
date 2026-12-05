class_name GameplayHUD
extends CanvasLayer

## Minimal Victorian Christmas gameplay HUD, Pause overlay, and Defeat screen.
## Remains completely hidden during the introductory cinematic.

signal resume_requested()
signal restart_requested(replay_intro: bool)

const COL_GOLD := Color("#D8B464")
const COL_NAVY := Color("#10192A")
const COL_BURGUNDY := Color("#74232B")
const COL_ICE := Color("#8CD1F7")
const COL_IVORY := Color("#F5EFE2")

var _hud_root: Control = null
var _castle_label: Label = null
var _castle_bar: ProgressBar = null
var _objective_panel: PanelContainer = null
var _objective_label: Label = null
var _snowball_label: Label = null
var _snowball_bar: ProgressBar = null
var _speed_label: Label = null
var _hints_label: Label = null
var _toast_panel: PanelContainer = null
var _toast_label: Label = null
var _pause_overlay: ColorRect = null
var _defeat_overlay: ColorRect = null
var _defeat_stats_label: Label = null

var _toast_timer: float = 0.0


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	set_hud_visible(false)
	set_pause_visible(false)
	set_defeat_visible(false)


func _process(delta: float) -> void:
	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0 and _toast_panel != null:
			_toast_panel.visible = false


func set_hud_visible(vis: bool) -> void:
	if _hud_root != null:
		_hud_root.visible = vis


func set_pause_visible(vis: bool) -> void:
	if _pause_overlay != null:
		_pause_overlay.visible = vis


func set_defeat_visible(vis: bool, defeated_count: int = 0) -> void:
	if _defeat_overlay != null:
		_defeat_overlay.visible = vis
	if vis and _defeat_stats_label != null:
		_defeat_stats_label.text = "Остановлено мышей-солдат: %d" % defeated_count


func update_castle_health(current: float, maximum: float) -> void:
	if _castle_label != null:
		_castle_label.text = "ЗАМОК: %d / %d" % [int(roundf(current)), int(roundf(maximum))]
	if _castle_bar != null:
		_castle_bar.max_value = maxf(1.0, maximum)
		_castle_bar.value = clampf(current, 0.0, maximum)


func update_objective(text: String) -> void:
	if _objective_label != null:
		_objective_label.text = text
	if _objective_panel != null:
		_objective_panel.visible = not text.is_empty()


func update_snowball(snow_amount: float, max_snow: float, speed_multiplier: float, is_holding: bool) -> void:
	var pct := int(roundf(clampf(speed_multiplier, 0.0, 1.0) * 100.0))
	if _snowball_label != null:
		_snowball_label.text = "СНЕЖНЫЙ КОМ: %d / %d" % [int(roundf(snow_amount)), int(roundf(max_snow))]
	if _snowball_bar != null:
		_snowball_bar.max_value = maxf(1.0, max_snow)
		_snowball_bar.value = clampf(snow_amount, 0.0, max_snow)
	if _speed_label != null:
		_speed_label.text = "СКОРОСТЬ: %d%%" % pct
		_speed_label.add_theme_color_override("font_color", COL_GOLD if pct < 70 else COL_ICE)
	if _hints_label != null:
		if is_holding:
			_hints_label.text = "E — Отпустить ком   ·   ПКМ — Прицел   ·   ЛКМ — Запустить   ·   ESC — Пауза"
		else:
			_hints_label.text = "WASD — Движение   ·   E — Создать / Взять снежный ком   ·   ESC — Пауза"


func show_toast(text: String, duration: float = 2.6) -> void:
	if _toast_panel == null or _toast_label == null:
		return
	_toast_label.text = text
	_toast_panel.visible = true
	_toast_timer = duration


func _build_ui() -> void:
	var serif := SystemFont.new()
	serif.font_names = PackedStringArray(["Georgia", "Times New Roman", "Cambria", "serif"])

	_hud_root = Control.new()
	_hud_root.name = "GameplayHUDRoot"
	_hud_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hud_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hud_root)

	# TOP LEFT — Castle Health
	var castle_panel := PanelContainer.new()
	castle_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	castle_panel.offset_left = 18.0
	castle_panel.offset_top = 14.0
	castle_panel.offset_right = 250.0
	castle_panel.offset_bottom = 86.0
	castle_panel.add_theme_stylebox_override("panel", _make_panel_style(COL_NAVY, COL_GOLD, 0.86))
	castle_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(castle_panel)

	var castle_box := VBoxContainer.new()
	castle_box.add_theme_constant_override("separation", 6)
	castle_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	castle_panel.add_child(castle_box)

	_castle_label = Label.new()
	_castle_label.text = "ЗАМОК: 100 / 100"
	_castle_label.add_theme_font_override("font", serif)
	_castle_label.add_theme_font_size_override("font_size", 17)
	_castle_label.add_theme_color_override("font_color", COL_GOLD)
	castle_box.add_child(_castle_label)

	_castle_bar = ProgressBar.new()
	_castle_bar.max_value = 100.0
	_castle_bar.value = 100.0
	_castle_bar.show_percentage = false
	_castle_bar.custom_minimum_size = Vector2(190, 12)
	_castle_bar.add_theme_stylebox_override("background", _make_bar_style(Color(0.08, 0.1, 0.16, 0.95)))
	_castle_bar.add_theme_stylebox_override("fill", _make_bar_style(COL_BURGUNDY.lightened(0.22)))
	castle_box.add_child(_castle_bar)

	# TOP CENTER — Objective / Tutorial Instruction
	_objective_panel = PanelContainer.new()
	_objective_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_objective_panel.offset_left = -245.0
	_objective_panel.offset_right = 245.0
	_objective_panel.offset_top = 14.0
	_objective_panel.offset_bottom = 72.0
	_objective_panel.add_theme_stylebox_override("panel", _make_panel_style(COL_NAVY, COL_GOLD, 0.88))
	_objective_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(_objective_panel)

	_objective_label = Label.new()
	_objective_label.text = "Защитите игрушечный замок!"
	_objective_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_objective_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_objective_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_objective_label.add_theme_font_override("font", serif)
	_objective_label.add_theme_font_size_override("font_size", 18)
	_objective_label.add_theme_color_override("font_color", COL_IVORY)
	_objective_panel.add_child(_objective_label)

	# TOP RIGHT — Snowball Mass & Movement Speed
	var sb_panel := PanelContainer.new()
	sb_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	sb_panel.offset_left = -265.0
	sb_panel.offset_top = 14.0
	sb_panel.offset_right = -18.0
	sb_panel.offset_bottom = 104.0
	sb_panel.add_theme_stylebox_override("panel", _make_panel_style(COL_NAVY, COL_ICE, 0.86))
	sb_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(sb_panel)

	var sb_box := VBoxContainer.new()
	sb_box.add_theme_constant_override("separation", 5)
	sb_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sb_panel.add_child(sb_box)

	_snowball_label = Label.new()
	_snowball_label.text = "СНЕЖНЫЙ КОМ: 0 / 100"
	_snowball_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_snowball_label.add_theme_font_override("font", serif)
	_snowball_label.add_theme_font_size_override("font_size", 16)
	_snowball_label.add_theme_color_override("font_color", COL_IVORY)
	sb_box.add_child(_snowball_label)

	_snowball_bar = ProgressBar.new()
	_snowball_bar.max_value = 100.0
	_snowball_bar.value = 0.0
	_snowball_bar.show_percentage = false
	_snowball_bar.custom_minimum_size = Vector2(205, 11)
	_snowball_bar.add_theme_stylebox_override("background", _make_bar_style(Color(0.08, 0.12, 0.19, 0.95)))
	_snowball_bar.add_theme_stylebox_override("fill", _make_bar_style(COL_ICE))
	sb_box.add_child(_snowball_bar)

	_speed_label = Label.new()
	_speed_label.text = "СКОРОСТЬ: 100%"
	_speed_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_speed_label.add_theme_font_size_override("font_size", 14)
	_speed_label.add_theme_color_override("font_color", COL_ICE)
	sb_box.add_child(_speed_label)

	# Contextual Toast under Objective
	_toast_panel = PanelContainer.new()
	_toast_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_toast_panel.offset_left = -240.0
	_toast_panel.offset_right = 240.0
	_toast_panel.offset_top = 88.0
	_toast_panel.offset_bottom = 132.0
	_toast_panel.add_theme_stylebox_override("panel", _make_panel_style(COL_BURGUNDY, COL_GOLD, 0.88))
	_toast_panel.visible = false
	_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(_toast_panel)

	_toast_label = Label.new()
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_toast_label.add_theme_font_size_override("font_size", 16)
	_toast_label.add_theme_color_override("font_color", COL_IVORY)
	_toast_panel.add_child(_toast_label)

	# BOTTOM CENTER — Contextual Action Hints
	var hints_panel := PanelContainer.new()
	hints_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	hints_panel.offset_left = -380.0
	hints_panel.offset_right = 380.0
	hints_panel.offset_top = -54.0
	hints_panel.offset_bottom = -16.0
	hints_panel.add_theme_stylebox_override("panel", _make_panel_style(COL_NAVY, COL_GOLD, 0.80))
	hints_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(hints_panel)

	_hints_label = Label.new()
	_hints_label.text = "WASD — Движение   ·   E — Создать / Взять снежный ком   ·   ESC — Пауза"
	_hints_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hints_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hints_label.add_theme_font_size_override("font_size", 15)
	_hints_label.add_theme_color_override("font_color", COL_IVORY)
	hints_panel.add_child(_hints_label)

	# PAUSE OVERLAY
	_pause_overlay = _build_modal_overlay(
		"PauseOverlay",
		serif,
		"ПАУЗА",
		"Защита игрушечного замка приостановлена",
		[
			{"text": "Продолжить", "accent": true, "cb": func() -> void: resume_requested.emit()},
			{"text": "Начать заново", "accent": false, "cb": func() -> void: restart_requested.emit(false)},
			{"text": "Повторить вступление", "accent": false, "cb": func() -> void: restart_requested.emit(true)},
		]
	)

	# DEFEAT OVERLAY
	_defeat_overlay = _build_modal_overlay(
		"DefeatOverlay",
		serif,
		"ЗАМОК РАЗРУШЕН",
		"Армия Мышиного короля прорвалась к игрушечному замку.",
		[
			{"text": "Заново", "accent": true, "cb": func() -> void: restart_requested.emit(false)},
			{"text": "Сначала (со вступлением)", "accent": false, "cb": func() -> void: restart_requested.emit(true)},
		],
		true
	)


func _build_modal_overlay(
	overlay_name: String,
	serif_font: Font,
	title_text: String,
	subtitle_text: String,
	buttons: Array,
	include_stats: bool = false
) -> ColorRect:
	var bg := ColorRect.new()
	bg.name = overlay_name
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.04, 0.06, 0.12, 0.76)
	add_child(bg)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(460, 0)
	card.add_theme_stylebox_override("panel", _make_panel_style(COL_NAVY, COL_GOLD, 0.96))
	center.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 14)
	card.add_child(vbox)

	var title := Label.new()
	title.text = title_text
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", serif_font)
	title.add_theme_font_size_override("font_size", 32)
	title.add_theme_color_override("font_color", COL_GOLD)
	vbox.add_child(title)

	var sub := Label.new()
	sub.text = subtitle_text
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.add_theme_font_size_override("font_size", 16)
	sub.add_theme_color_override("font_color", COL_IVORY)
	vbox.add_child(sub)

	if include_stats:
		_defeat_stats_label = Label.new()
		_defeat_stats_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_defeat_stats_label.add_theme_font_size_override("font_size", 15)
		_defeat_stats_label.add_theme_color_override("font_color", COL_ICE)
		vbox.add_child(_defeat_stats_label)

	var btn_box := VBoxContainer.new()
	btn_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	btn_box.add_theme_constant_override("separation", 10)
	vbox.add_child(btn_box)

	for b in buttons:
		var btn := Button.new()
		btn.text = str(b["text"])
		btn.custom_minimum_size = Vector2(250, 44)
		btn.add_theme_font_size_override("font_size", 17)
		var bg_col := COL_BURGUNDY if bool(b["accent"]) else Color(0.14, 0.21, 0.34, 1.0)
		var st := _make_panel_style(bg_col, COL_GOLD, 1.0)
		st.content_margin_top = 8.0
		st.content_margin_bottom = 8.0
		btn.add_theme_stylebox_override("normal", st)
		var hover := _make_panel_style(bg_col.lightened(0.14), COL_GOLD, 1.0)
		hover.content_margin_top = 8.0
		hover.content_margin_bottom = 8.0
		btn.add_theme_stylebox_override("hover", hover)
		btn.add_theme_color_override("font_color", COL_IVORY)
		var cb: Callable = b["cb"]
		btn.pressed.connect(cb)
		btn_box.add_child(btn)

	return bg


func _make_panel_style(bg: Color, border: Color, alpha: float) -> StyleBoxFlat:
	var st := StyleBoxFlat.new()
	st.bg_color = Color(bg.r, bg.g, bg.b, alpha)
	st.border_color = border
	st.set_border_width_all(2)
	st.set_corner_radius_all(8)
	st.content_margin_left = 16.0
	st.content_margin_right = 16.0
	st.content_margin_top = 10.0
	st.content_margin_bottom = 10.0
	return st


func _make_bar_style(col: Color) -> StyleBoxFlat:
	var st := StyleBoxFlat.new()
	st.bg_color = col
	st.set_corner_radius_all(4)
	return st
