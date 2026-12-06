extends ColorRect

const BODY_FONT := preload("res://fonts/Manrope.ttf")

var emblem: Label
var caption: Label
var motion: Tween
var is_intro := false
var _font: FontVariation

func _ready() -> void:
	color = Color("#07101c")
	mouse_filter = Control.MOUSE_FILTER_STOP
	_font = Loc.make_font_variation(BODY_FONT, 540, false)
	emblem = _line("❄", 68, Color("#eccc93"))
	caption = _line("", 23, Color("#d7e8f1"))
	var layout := VBoxContainer.new()
	layout.alignment = BoxContainer.ALIGNMENT_CENTER
	layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(layout)
	layout.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layout.add_child(emblem)
	layout.add_child(caption)
	hide()

func intro(text: String) -> void:
	is_intro = true
	caption.text = text
	caption.modulate.a = 0.0
	emblem.modulate.a = 0.0
	modulate.a = 1.0
	show()
	motion = create_tween()
	motion.tween_property(emblem, "modulate:a", 1.0, 0.38)
	motion.parallel().tween_property(caption, "modulate:a", 1.0, 0.42).set_delay(0.15)
	motion.tween_interval(0.48)
	motion.tween_callback(dismiss_intro)

func dismiss_intro() -> void:
	if not is_intro:
		return
	is_intro = false
	if motion.is_running():
		motion.kill()
	reveal()

func cover(text: String) -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	caption.text = text
	caption.modulate.a = 1.0
	emblem.modulate.a = 1.0
	modulate.a = 0.0
	show()
	motion = create_tween()
	motion.tween_property(self, "modulate:a", 1.0, 0.44).set_trans(Tween.TRANS_SINE)
	motion.tween_interval(0.48)
	await motion.finished

func reveal() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	motion = create_tween()
	motion.tween_property(self, "modulate:a", 0.0, 0.57).set_trans(Tween.TRANS_SINE)
	motion.tween_callback(hide)

func _input(event: InputEvent) -> void:
	if not visible:
		return
	var pointer := event as InputEventMouseButton
	var skip := event.is_action_pressed("ui_accept") or event.is_action_pressed("ui_cancel")
	skip = skip or (pointer != null and pointer.pressed and pointer.button_index == MOUSE_BUTTON_LEFT)
	if skip and is_intro:
		dismiss_intro()
	if event is InputEventKey or event is InputEventJoypadButton:
		get_viewport().set_input_as_handled()

func _line(value: String, font_size: int, tint: Color) -> Label:
	var label := Label.new()
	label.text = value
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if _font != null:
		label.add_theme_font_override("font", _font)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", tint)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label
