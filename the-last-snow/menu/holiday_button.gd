extends Button

const CREAM := Color("#fff2d9")
const GOLD := Color("#f5cc8d")
const ICE := Color("#bbd6e4")
const BERRY := Color("#c16a6c")

var primary := false
var ornament := &""


func decorate(is_primary: bool, symbol := &"") -> void:
	primary = is_primary
	ornament = symbol
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	custom_minimum_size.y = 62 if primary else (53 if ornament != &"" else 48)
	add_theme_font_size_override("font_size", 23 if primary else 19)
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		add_theme_color_override(state, CREAM)
	add_theme_color_override("font_disabled_color", Color("#92a2ae"))
	add_theme_stylebox_override("normal", _box(Color("#67292c") if primary else Color("#10232de8"), Color("#d39b61") if primary else Color("#607d8b")))
	add_theme_stylebox_override("hover", _box(Color("#853b3c") if primary else Color("#1e3b46"), GOLD if primary else ICE))
	add_theme_stylebox_override("pressed", _box(Color("#522329") if primary else Color("#0b1c27"), GOLD if primary else Color("#9cbaca")))
	add_theme_stylebox_override("disabled", _box(Color("#19232c"), Color("#54636a")))
	var focus := _box(Color.TRANSPARENT, GOLD)
	focus.set_border_width_all(2)
	focus.set_expand_margin_all(3)
	focus.shadow_size = 0
	add_theme_stylebox_override("focus", focus)
	for signal_name in [&"mouse_entered", &"mouse_exited", &"focus_entered", &"focus_exited", &"button_down", &"button_up"]:
		connect(signal_name, queue_redraw)


func _box(fill: Color, rim: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = rim
	style.set_border_width_all(1)
	style.border_width_bottom = 2
	style.set_corner_radius_all(5)
	style.shadow_color = Color("#060a0fc9")
	style.shadow_size = 5
	style.shadow_offset = Vector2(0, 3)
	style.content_margin_left = 56.0 if ornament != &"" else 20.0
	style.content_margin_right = 48.0 if ornament != &"" else 20.0
	style.content_margin_top = 7.0
	style.content_margin_bottom = 7.0
	return style


func _draw() -> void:
	if ornament == &"":
		return
	var active := has_focus() or is_hovered() or is_pressed()
	var metal := GOLD if primary else ICE
	var edge := Color(metal, .32 if active else .20)
	var ink := Color(metal, .97 if active else .79)
	var w := size.x
	var h := size.y
	draw_line(Vector2(11, 5), Vector2(w - 11, 5), edge, 1.0, true)
	draw_line(Vector2(11, h - 6), Vector2(w - 11, h - 6), edge, 1.0, true)
	_corner(Vector2(8, 8), 1.0, 1.0, edge)
	_corner(Vector2(w - 8, 8), -1.0, 1.0, edge)
	_corner(Vector2(8, h - 8), 1.0, -1.0, edge)
	_corner(Vector2(w - 8, h - 8), -1.0, -1.0, edge)
	var middle := Vector2(29, h * .5)
	var tail := Vector2(w - 26, h * .5)
	_glyph(middle, ink)
	if primary:
		draw_line(tail - Vector2(10, 0), tail + Vector2(5, 0), ink, 1.3, true)
		draw_polyline(PackedVector2Array([tail + Vector2(1, -4), tail + Vector2(6, 0), tail + Vector2(1, 4)]), ink, 1.3, true)
		draw_circle(tail - Vector2(14, 0), 1.4, ink, true, -1.0, true)
	else:
		_diamond(tail, 3.9 if active else 2.6, ink)
		draw_line(tail + Vector2(7, 0), tail + Vector2(12, 0), edge, 1.0, true)


func _corner(at: Vector2, x_dir: float, y_dir: float, tint: Color) -> void:
	draw_polyline(PackedVector2Array([at + Vector2(0, 7 * y_dir), at, at + Vector2(8 * x_dir, 0)]), tint, 1.0, true)
	draw_line(at + Vector2(3 * x_dir, 5 * y_dir), at + Vector2(6 * x_dir, 2 * y_dir), tint, 1.0, true)


func _glyph(at: Vector2, tint: Color) -> void:
	match ornament:
		&"star":
			_diamond(at, 11.5, tint)
			_diamond(at, 4.4, tint)
			for angle in [0.0, PI / 2.0, PI, PI * 1.5]:
				draw_circle(at + Vector2.from_angle(angle) * 14.4, 1.05, tint, true, -1.0, true)
		&"snow":
			for ray in range(6):
				var angle := TAU * ray / 6.0 - PI / 2.0
				var axis := Vector2.from_angle(angle)
				var tip := at + axis * 10.5
				var fork := at + axis * 6.7
				draw_line(at, tip, tint, 1.2, true)
				draw_line(fork, fork + Vector2.from_angle(angle - .66) * 3.4, tint, 1.05, true)
				draw_line(fork, fork + Vector2.from_angle(angle + .66) * 3.4, tint, 1.05, true)
		&"bell":
			draw_polyline(_points(at, [Vector2(-8, 5), Vector2(-6, 2), Vector2(-5, -5), Vector2(-2, -8), Vector2(2, -8), Vector2(5, -5), Vector2(6, 2), Vector2(8, 5), Vector2(-8, 5)]), tint, 1.3, true)
			draw_circle(at + Vector2(0, 8), 1.45, tint, true, -1.0, true)
			draw_line(at + Vector2(-3, -10), at + Vector2(3, -10), Color(GOLD, .8), 1.2, true)
		&"fir":
			draw_polyline(_points(at, [Vector2(0, -10), Vector2(-5, -3), Vector2(-2.5, -3), Vector2(-7.6, 4), Vector2(-3.8, 4), Vector2(-8.4, 8), Vector2(8.4, 8), Vector2(3.8, 4), Vector2(7.6, 4), Vector2(2.5, -3), Vector2(5, -3), Vector2(0, -10)]), tint, 1.2, true)
			draw_circle(at + Vector2(0, 2), 1.7, BERRY, true, -1.0, true)


func _points(at: Vector2, offsets: Array) -> PackedVector2Array:
	var points := PackedVector2Array()
	for point: Vector2 in offsets:
		points.append(at + point)
	return points


func _diamond(at: Vector2, radius: float, tint: Color) -> void:
	draw_polyline(_points(at, [Vector2(0, -radius), Vector2(radius * .84, 0), Vector2(0, radius), Vector2(-radius * .84, 0), Vector2(0, -radius)]), tint, 1.2, true)
