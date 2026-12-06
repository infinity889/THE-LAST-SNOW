extends Control

const Copy := preload("res://menu/copy.gd")
const Flags := preload("res://menu/flags.gd")
const ScoreRecordsScript := preload("res://scripts/gameplay/score_records.gd")
const Snowfall := preload("res://menu/snowfall.gd")
const Curtain := preload("res://menu/curtain.gd")
const ART := preload("res://menu/parlor.webp")
const CastStage := preload("res://menu/cast_stage.gd")
const CastEntry := preload("res://menu/cast_entry.gd")
const HolidayButton := preload("res://menu/holiday_button.gd")
const GRADE := preload("res://menu/art_grade.gdshader")
const BODY_FONT := preload("res://fonts/Manrope.ttf")
const DISPLAY_FONT := preload("res://fonts/CormorantGaramond.ttf")
const MIDNIGHT := preload("res://menu/midnight.wav")
const MENU_MUSIC := preload("res://menu/main_menu_music.mp3")
const GOLD := Color("#eccc93")
const ICE := Color("#bcd9e9")
const PAPER := Color("#faf2e0")
const SETTINGS := "user://menu.cfg"
const AUDIO_BUSES := {"volume": &"Master", "effectsVolume": &"SFX"}

@export var game_scene: PackedScene
@export var cast: Array[CastEntry] = []

var locale := "ru"
var audio_levels: Dictionary = {}
var fullscreen := false
var snow_enabled := true
var motion_enabled := true
var snowfall: Snowfall
var settings := ConfigFile.new()
var heading := FontVariation.new()
var language_picker: OptionButton
var play_button: Button
var settings_button: Button
var about_button: Button
var quit_button: Button
var confirm_quit: Button
var settings_panel: VBoxContainer
var settings_labels: Dictionary = {}
var audio_sliders: Dictionary = {}
var audio_readouts: Dictionary = {}
var save_timer: Timer
var back_button: Button
var practice_button: Button
var trim := preload("res://menu/winter_trim.gd").new()
var panel_title: Label
var panel_body: RichTextLabel
var overlay: ColorRect
var practice: Control
var ball: Label
var target: Label
var snowbank: ColorRect
var labels: Dictionary = {}
var page := ""
var step := 0
var chime: AudioStreamPlayer
var midnight: AudioStreamPlayer
var music_player: AudioStreamPlayer
var curtain: Curtain
var duel: CastStage
var menu_frame: VBoxContainer
var launching := false
var previous_focus: Control
var setting_controls: Array[Control] = []
var controller_bindings: Dictionary = {}

func _ready() -> void:
	if get_tree() != null:
		get_tree().paused = false
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	cast = cast.filter(func(entry: CastEntry) -> bool: return entry != null and entry.scene != null)
	heading = Loc.make_font_variation(DISPLAY_FONT, 570, true)
	var body_font := Loc.make_font_variation(BODY_FONT, 525, false)
	theme = Theme.new()
	theme.default_font = body_font
	theme.default_font_size = 20
	_bind_controller()
	settings.load(SETTINGS)
	var saved_locale := str(settings.get_value("menu", "language", "ru"))
	if Copy.TEXT.has(saved_locale):
		locale = saved_locale
	Loc.set_locale(locale, false)
	var previous_volume := 100.0 if bool(settings.get_value("menu", "sound", true)) else 0.0
	for key in AUDIO_BUSES:
		audio_levels[key] = clampf(float(settings.get_value("menu", key, previous_volume if key == "volume" else 100.0)), 0.0, 100.0)
	fullscreen = bool(settings.get_value("menu", "fullscreen", false))
	snow_enabled = bool(settings.get_value("menu", "snow", true))
	motion_enabled = bool(settings.get_value("menu", "motion", true))
	_build_menu()
	_build_overlay()
	_build_atmosphere()
	save_timer = Timer.new()
	save_timer.one_shot = true
	save_timer.wait_time = 0.25
	save_timer.timeout.connect(_save_settings)
	add_child(save_timer)
	for key in AUDIO_BUSES:
		_apply_volume(key)
	_apply_fullscreen()
	_localize()
	play_button.grab_focus()
	midnight.play()
	music_player.play()

func _exit_tree() -> void:
	for action in controller_bindings:
		InputMap.action_erase_event(action, controller_bindings[action])
	if is_instance_valid(chime):
		chime.stop()
	if is_instance_valid(midnight):
		midnight.stop()
	if is_instance_valid(music_player):
		music_player.stop()

func _bind_controller() -> void:
	for binding in [[&"ui_accept", JOY_BUTTON_A], [&"ui_cancel", JOY_BUTTON_B]]:
		var action: StringName = binding[0]
		var input := InputEventJoypadButton.new()
		input.device = -1
		input.button_index = binding[1]
		if not InputMap.action_has_event(action, input):
			InputMap.action_add_event(action, input)
			controller_bindings[action] = input

func _build_menu() -> void:
	var art := TextureRect.new()
	art.texture = ART
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_add_layer(art)

	var grade := ColorRect.new()
	var material := ShaderMaterial.new()
	material.shader = GRADE
	grade.material = material
	_add_layer(grade)

	duel = CastStage.new()
	duel.cast = cast
	duel.ambient_motion = motion_enabled
	duel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(duel)
	var shade := GradientTexture2D.new()
	shade.gradient = Gradient.new()
	shade.gradient.colors = PackedColorArray([Color(0,0,0,0),Color(.02,.025,.04,.92)])
	shade.fill_from = Vector2(0,.84)
	shade.fill_to = Vector2(0,1)
	var lower := TextureRect.new()
	lower.texture = shade
	lower.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_add_layer(lower)
	duel.set_meta("lower",lower)
	snowfall = Snowfall.new()
	snowfall.visible = snow_enabled
	snowfall.set_process(snow_enabled and motion_enabled)
	_add_layer(snowfall)

	menu_frame = VBoxContainer.new()
	menu_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(menu_frame)
	menu_frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	menu_frame.offset_left = 84
	menu_frame.offset_right = -84
	menu_frame.offset_top = 46
	menu_frame.offset_bottom = -27
	menu_frame.add_theme_constant_override("separation", 12)

	var header := HBoxContainer.new()
	menu_frame.add_child(header)
	labels.eyebrow = _label("", 17, GOLD)
	labels.eyebrow.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(labels.eyebrow)
	var header_space := Control.new()
	header_space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_space.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(header_space)
	language_picker = OptionButton.new()
	language_picker.custom_minimum_size = Vector2(179, 48)
	language_picker.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	language_picker.add_theme_constant_override("icon_max_width", 23)
	language_picker.get_popup().add_theme_constant_override("icon_max_width", 23)
	for index in 3:
		language_picker.add_icon_item(Flags.icon(index), ["Қазақша", "Русский", "English"][index])
	_style_option(language_picker)
	header.add_child(language_picker)
	language_picker.select(["kk", "ru", "en"].find(locale))
	language_picker.item_selected.connect(_change_language)
	_line(menu_frame)

	var body := Control.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu_frame.add_child(body)
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 0)
	body.add_child(column)
	column.anchor_top = .119
	column.offset_right = 565

	labels.hero = _label("", 104, PAPER, true)
	labels.title = _label("", 56, ICE, true)
	for key in ["hero", "title"]:
		var title_line: Label = labels[key]
		title_line.add_theme_color_override("font_shadow_color", Color("#05090cea"))
		title_line.add_theme_constant_override("shadow_offset_y", 3)
		column.add_child(title_line)

	var actions := VBoxContainer.new()
	actions.add_theme_constant_override("separation", 9)
	actions.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	actions.custom_minimum_size.x = 362
	var spacer := Control.new()
	spacer.custom_minimum_size.y = 35
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(spacer)
	column.add_child(actions)
	play_button = _menu_action(actions, &"Play", _play, &"star", true)
	settings_button = _menu_action(actions, &"Settings", _open_overlay.bind("settings"), &"snow")
	about_button = _menu_action(actions, &"About", _open_overlay.bind("about"), &"bell")
	quit_button = _menu_action(actions, &"Quit", _open_overlay.bind("quit"), &"fir")
	_link_vertical([play_button, settings_button, about_button, quit_button, language_picker])
	var best_spacer := Control.new()
	best_spacer.custom_minimum_size.y = 14
	best_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(best_spacer)
	labels.best_score = _label("", 18, GOLD)
	labels.best_score.add_theme_color_override("font_shadow_color", Color("#05090cea"))
	labels.best_score.add_theme_constant_override("shadow_offset_y", 2)
	column.add_child(labels.best_score)

	_line(menu_frame)
	var footer := HBoxContainer.new()
	menu_frame.add_child(footer)
	labels.credit = _label("", 16, ICE)
	labels.credit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(labels.credit)
	labels.cast_line = _label("", 16, PAPER)
	footer.add_child(labels.cast_line)
	chime = AudioStreamPlayer.new()
	chime.stream = _make_chime()
	chime.volume_db = -8.0
	chime.bus = &"SFX"
	add_child(chime)


func _add_layer(layer: Control) -> void:
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(layer)
	layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _menu_action(parent: Control, key: StringName, action: Callable, symbol: StringName, primary := false) -> Button:
	var button := _button(primary, symbol)
	button.name = key
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	parent.add_child(button)
	button.pressed.connect(action)
	return button


func _style_option(option: OptionButton) -> void:
	option.add_theme_font_size_override("font_size", 17)
	option.add_theme_stylebox_override("normal", _style(Color("#0e171edb"), Color("#8f7a56"), 14))
	option.add_theme_stylebox_override("hover", _style(Color("#26323c"), GOLD, 14))
	option.add_theme_stylebox_override("pressed", _style(Color("#26323c"), GOLD, 14))
	option.add_theme_stylebox_override("focus", _style(Color.TRANSPARENT, GOLD, 0, 2))
	option.get_popup().add_theme_stylebox_override("panel", _style(Color("#15212c"), Color("#806f56"), 10))
	option.get_popup().add_theme_stylebox_override("hover", _style(Color("#344755"), Color.TRANSPARENT, 0))


func _link_vertical(controls: Array) -> void:
	var active := controls.filter(func(widget: Control) -> bool: return widget.visible and not (widget is BaseButton and widget.disabled))
	for i in active.size():
		var widget := active[i] as Control
		widget.focus_neighbor_top = widget.get_path_to(active[posmod(i - 1, active.size())])
		widget.focus_neighbor_bottom = widget.get_path_to(active[(i + 1) % active.size()])
		widget.focus_previous = widget.focus_neighbor_top
		widget.focus_next = widget.focus_neighbor_bottom


func _build_atmosphere() -> void:
	midnight = AudioStreamPlayer.new()
	midnight.stream = MIDNIGHT
	midnight.bus = &"SFX"
	add_child(midnight)
	music_player = AudioStreamPlayer.new()
	music_player.stream = MENU_MUSIC
	music_player.bus = &"Music"
	music_player.volume_db = -6.0
	music_player.finished.connect(func() -> void:
		if not launching and is_inside_tree():
			music_player.play()
	)
	add_child(music_player)
	curtain = Curtain.new()
	add_child(curtain)
	curtain.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _build_overlay() -> void:
	overlay = ColorRect.new()
	overlay.color = Color("#080d16dc")
	add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	overlay.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var card := PanelContainer.new()
	card.custom_minimum_size.x = 620
	card.add_theme_stylebox_override("panel", _style(Color("#162331"), GOLD.darkened(0.32), 34))
	center.add_child(card)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 16)
	card.add_child(content)
	card.add_child(trim)
	panel_title = _label("", 46, PAPER, true)
	content.add_child(panel_title)
	panel_body = RichTextLabel.new()
	panel_body.bbcode_enabled = true
	panel_body.fit_content = true
	panel_body.scroll_active = false
	panel_body.add_theme_font_size_override("normal_font_size", 22)
	panel_body.custom_minimum_size.x = 555
	content.add_child(panel_body)
	_build_settings(content)

	practice = Control.new()
	practice.custom_minimum_size.y = 100
	content.add_child(practice)
	var floorboard := ColorRect.new()
	floorboard.color = Color("#654537")
	practice.add_child(floorboard)
	floorboard.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for y in [25, 50, 75]:
		var seam := ColorRect.new()
		seam.color = Color("#aa80664d")
		seam.anchor_right = 1.0
		seam.offset_top = y
		seam.offset_bottom = y + 2
		floorboard.add_child(seam)
	snowbank = ColorRect.new()
	snowbank.color = ICE
	snowbank.position = Vector2(24, 50)
	practice.add_child(snowbank)
	ball = _label("●", 53, Color("#e8f6fc"))
	target = _label("♛", 40, GOLD)
	practice.add_child(ball)
	practice.add_child(target)
	target.position = Vector2(459, 21)
	ball.position.y = 12

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 12)
	content.add_child(actions)
	practice_button = _button(true)
	actions.add_child(practice_button)
	practice_button.pressed.connect(_advance_training)
	confirm_quit = _button(true)
	actions.add_child(confirm_quit)
	confirm_quit.pressed.connect(_quit_game)
	back_button = _button(false)
	actions.add_child(back_button)
	back_button.pressed.connect(_close_overlay)
	overlay.hide()

func _build_settings(parent: VBoxContainer) -> void:
	settings_panel = VBoxContainer.new()
	settings_panel.add_theme_constant_override("separation", 10)
	parent.add_child(settings_panel)
	_settings_heading("audio")
	for key in AUDIO_BUSES:
		var row := _settings_row(key)
		var slider := HSlider.new()
		slider.name = key
		slider.max_value = 100.0
		slider.step = 1.0
		slider.custom_minimum_size = Vector2(206, 40)
		slider.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		slider.add_theme_stylebox_override("slider", _style(Color("#293d4e"), Color.TRANSPARENT, 3, 0))
		slider.add_theme_stylebox_override("grabber_area", _style(GOLD.darkened(0.18), Color.TRANSPARENT, 3, 0))
		slider.add_theme_stylebox_override("grabber_area_highlight", _style(GOLD, Color.TRANSPARENT, 3, 0))
		slider.add_theme_stylebox_override("focus", _style(Color.TRANSPARENT, GOLD, 0, 2))
		slider.set_value_no_signal(audio_levels[key])
		slider.value_changed.connect(_change_volume.bind(key))
		row.add_child(slider)
		setting_controls.append(slider)
		audio_sliders[key] = slider
		var readout := _label("", 20, GOLD)
		readout.custom_minimum_size.x = 60
		readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(readout)
		audio_readouts[key] = readout
	_line(settings_panel)
	_settings_heading("display")
	_settings_toggle("fullscreen", fullscreen, _set_fullscreen)
	_settings_toggle("snow", snow_enabled, _set_snow)
	_settings_toggle("motion", motion_enabled, _set_motion)

func _settings_heading(key: String) -> void:
	var label := _label("", 17, GOLD)
	settings_labels[key] = label
	settings_panel.add_child(label)

func _settings_row(key: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	settings_panel.add_child(row)
	var label := _label("", 21, PAPER)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	settings_labels[key] = label
	row.add_child(label)
	return row

func _settings_toggle(key: String, current: bool, on_toggle: Callable) -> void:
	var row := _settings_row(key)
	var toggle := CheckButton.new()
	toggle.name = key
	toggle.custom_minimum_size.y = 40
	toggle.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	toggle.set_pressed_no_signal(current)
	toggle.toggled.connect(on_toggle)
	row.add_child(toggle)
	setting_controls.append(toggle)

func _localize() -> void:
	for key: String in ["eyebrow", "hero", "title", "credit"]:
		labels[key].text = _text(key)
	labels.cast_line.text = "  ·  ".join(cast.slice(0, 2).map(func(entry: CastEntry) -> String: return _text(entry.title_key)))
	if labels.has("best_score"):
		var best := ScoreRecordsScript.load_best_score(SETTINGS)
		labels.best_score.visible = best > 0
		if best > 0:
			labels.best_score.text = _text("bestScore") % ScoreRecordsScript.format_score(best)
	labels.eyebrow.text = labels.eyebrow.text.to_upper()
	labels.hero.add_theme_font_size_override("font_size", 79 if locale == "kk" else 104)
	play_button.text = _text("play")
	settings_button.text = _text("settings")
	about_button.text = _text("about")
	quit_button.text = _text("quit")
	confirm_quit.text = _text("quit")
	for key in settings_labels:
		settings_labels[key].text = _text(key)
	for control in setting_controls:
		control.accessibility_name = _text(control.name)
	back_button.text = _text("back")
	DisplayServer.window_set_title(_text("hero") + " — " + _text("title"))

func _play() -> void:
	if curtain.visible or launching:
		return
	launching = true
	_tone()
	_set_menu_focus(Control.FOCUS_NONE)
	var fade := create_tween()
	fade.tween_property(menu_frame, "modulate:a", 0.0, 0.24)
	fade.tween_callback(menu_frame.hide)
	if is_instance_valid(music_player) and music_player.playing:
		var music_fade := create_tween()
		music_fade.tween_property(music_player, "volume_db", -42.0, 0.65)
		music_fade.tween_callback(music_player.stop)
	await duel.strike()
	await curtain.cover(_text("midnight"))
	if game_scene != null:
		var tree := get_tree()
		var transition_layer := CanvasLayer.new()
		transition_layer.layer = 100
		tree.root.add_child(transition_layer)
		curtain.reparent(transition_layer, false)
		var error := get_tree().change_scene_to_packed(game_scene)
		if error == OK:
			var transition := curtain
			tree.scene_changed.connect(func() -> void:
				transition.visibility_changed.connect(transition_layer.queue_free, CONNECT_ONE_SHOT)
				transition.reveal()
			, CONNECT_ONE_SHOT)
			return
		curtain.reparent(self, false)
		transition_layer.queue_free()
		push_error("Could not start game scene: %s" % error_string(error))
	duel.reset()
	menu_frame.modulate.a = 1.0
	menu_frame.show()
	launching = false
	_open_overlay("training")
	curtain.reveal()

func _open_overlay(next_page: String) -> void:
	if launching:
		return
	_tone()
	previous_focus = get_viewport().gui_get_focus_owner()
	page = next_page
	trim.page = page
	trim.set_process(motion_enabled)
	trim.queue_redraw()
	step = 0
	practice.visible = page == "training"
	practice_button.visible = practice.visible
	settings_panel.visible = page == "settings"
	confirm_quit.visible = page == "quit"
	_render_overlay()
	overlay.show()
	_set_menu_focus(Control.FOCUS_NONE)
	if page == "training":
		_link_vertical([practice_button, back_button])
		practice_button.grab_focus()
	elif page == "settings":
		_link_vertical(setting_controls + [back_button])
		audio_sliders.volume.grab_focus()
	else:
		_link_vertical([back_button, confirm_quit])
		back_button.grab_focus()

func _close_overlay() -> void:
	if page == "settings":
		save_timer.stop()
		_save_settings()
	overlay.hide()
	_set_menu_focus(Control.FOCUS_ALL)
	if is_instance_valid(previous_focus):
		previous_focus.grab_focus()
	else:
		play_button.grab_focus()

func _quit_game() -> void:
	confirm_quit.disabled = true
	chime.stop()
	midnight.stop()
	if is_instance_valid(music_player):
		music_player.stop()
	await get_tree().create_timer(0.1).timeout
	get_tree().quit()

func _set_menu_focus(mode: Control.FocusMode) -> void:
	for button in [play_button, settings_button, about_button, quit_button, language_picker]:
		button.focus_mode = mode

func _render_overlay() -> void:
	panel_title.text = _text(page)
	panel_body.visible = page != "settings"
	if page == "training":
		panel_body.text = _text("step%d" % step)
		practice_button.text = _text(["roll", "launch", "retry"][step])
		snowbank.size = Vector2(244 if step == 0 else 56, 25)
		ball.visible = step > 0
		ball.position.x = 408 if step == 2 else 104
		target.visible = step < 2
		return
	if page == "settings":
		return
	panel_body.text = _text(page + "Info")

func _advance_training() -> void:
	_tone()
	step = (step + 1) % 3
	_render_overlay()

func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel") or launching:
		return
	if overlay.visible:
		_close_overlay()
	else:
		return
	get_viewport().set_input_as_handled()

func _change_language(index: int) -> void:
	locale = ["kk", "ru", "en"][index]
	Loc.set_locale(locale, false)
	_localize()
	_save_settings()
	_tone()

func _change_volume(value: float, key: String) -> void:
	audio_levels[key] = value
	_apply_volume(key)
	save_timer.start()

func _apply_volume(key: String) -> void:
	var percent: float = audio_levels[key]
	audio_readouts[key].text = "%d%%" % roundi(percent)
	var bus := AudioServer.get_bus_index(AUDIO_BUSES[key])
	if bus == -1:
		return
	AudioServer.set_bus_mute(bus, percent == 0.0)
	AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(percent * 0.01, 0.001)))

func _set_fullscreen(enabled: bool) -> void:
	fullscreen = enabled
	_apply_fullscreen()
	_save_settings()

func _apply_fullscreen() -> void:
	if DisplayServer.get_name() != "headless":
		var mode := DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
		DisplayServer.window_set_mode(mode)

func _set_snow(enabled: bool) -> void:
	snow_enabled = enabled
	snowfall.visible = enabled
	snowfall.set_process(enabled and motion_enabled)
	_save_settings()

func _set_motion(enabled: bool) -> void:
	motion_enabled = enabled
	trim.set_process(enabled)
	duel.ambient_motion = motion_enabled
	snowfall.set_process(motion_enabled and snow_enabled)
	_save_settings()

func _save_settings() -> void:
	for key in AUDIO_BUSES:
		settings.set_value("menu", key, audio_levels[key])
	settings.set_value("menu", "fullscreen", fullscreen)
	settings.set_value("menu", "snow", snow_enabled)
	settings.set_value("menu", "motion", motion_enabled)
	settings.set_value("menu", "language", locale)
	settings.save(SETTINGS)

func _tone() -> void:
	if audio_levels.volume > 0.0 and audio_levels.effectsVolume > 0.0:
		chime.play()

func _make_chime() -> AudioStreamWAV:
	var rate := 22050
	var sample_count := 6200
	var samples := PackedByteArray()
	samples.resize(sample_count * 2)
	for i in sample_count:
		var time := float(i) / rate
		var envelope := minf(time * 160.0, 1.0) * exp(-time * 18.0)
		var sample := sin(TAU * 660.0 * time) + 0.26 * sin(TAU * 1320.0 * time)
		samples.encode_s16(i * 2, int(sample * envelope * 6200))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.data = samples
	return stream

func _text(key: String) -> String:
	return Copy.TEXT[locale].get(key, key)

func _label(value: String, font_size: int, tint: Color, serif := false) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", tint)
	if serif:
		label.add_theme_font_override("font", heading)
	return label

func _button(primary: bool, symbol := &"") -> Button:
	var button := HolidayButton.new()
	button.decorate(primary, symbol)
	return button


func _style(background: Color, border: Color, padding: int, width := 1) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(width)
	style.set_corner_radius_all(3)
	style.content_margin_left = padding
	style.content_margin_right = padding
	style.content_margin_top = padding
	style.content_margin_bottom = padding
	return style

func _line(parent: Control) -> void:
	var line := ColorRect.new()
	line.custom_minimum_size.y = 1
	line.color = Color("#eccc934c")
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(line)
