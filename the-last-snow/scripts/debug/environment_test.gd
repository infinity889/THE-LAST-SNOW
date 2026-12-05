extends Node3D

## Environment debugging harness for ChristmasParlor.
## Uses F1-F6 keys directly without adding conflicting InputMap entries.
## Automatically disables debug controls in non-debug/release builds.

const RoomEnvironmentScript = preload("res://scripts/environment/room_environment.gd")

@onready var parlor: RoomEnvironmentScript = $ChristmasParlor as RoomEnvironmentScript
@onready var test_player: CharacterBody3D = $EnvironmentTestPlayer
@onready var status_label: Label = $DebugHUD/Panel/StatusLabel

var _fireplace_step_index: int = 0
var _fireplace_steps: PackedFloat32Array = PackedFloat32Array([0.0, 0.5, 1.0])
var _using_intro_camera: bool = false
var _intro_preset_index: int = 0
var _intro_presets: PackedStringArray = PackedStringArray()


func _ready() -> void:
	if not OS.is_debug_build():
		set_process_unhandled_input(false)
		set_process(false)
		if has_node("DebugHUD"):
			$DebugHUD.visible = false
		return

	if parlor != null:
		_intro_presets = parlor.get_intro_camera_preset_names()
		if test_player != null:
			var spawn_pos := parlor.get_marker_position("Player_Spawn")
			if spawn_pos != Vector3.ZERO:
				test_player.global_position = spawn_pos + Vector3(0.0, 0.05, 0.0)
	_update_hud()


func _process(_delta: float) -> void:
	_update_hud()


func _unhandled_input(event: InputEvent) -> void:
	if not OS.is_debug_build() or parlor == null:
		return
	if not (event is InputEventKey):
		return
	var key_event := event as InputEventKey
	if not key_event.pressed or key_event.echo:
		return

	match key_event.keycode:
		KEY_F1:
			if parlor.is_gameplay_mode:
				parlor.set_cinematic_mode(false)
			else:
				parlor.set_gameplay_mode(false)
			get_viewport().set_input_as_handled()
		KEY_F2:
			if parlor.is_window_broken:
				parlor.set_window_intact()
			else:
				parlor.set_window_broken()
			get_viewport().set_input_as_handled()
		KEY_F3:
			if parlor.is_snow_globe_broken:
				parlor.set_snow_globe_intact()
			else:
				parlor.set_snow_globe_broken()
			get_viewport().set_input_as_handled()
		KEY_F4:
			var next_state := not (parlor.are_tree_lights_enabled and parlor.are_castle_lights_enabled)
			parlor.set_tree_lights_enabled(next_state)
			parlor.set_castle_lights_enabled(next_state)
			get_viewport().set_input_as_handled()
		KEY_F5:
			_fireplace_step_index = (_fireplace_step_index + 1) % _fireplace_steps.size()
			parlor.set_fireplace_heat_level(_fireplace_steps[_fireplace_step_index])
			get_viewport().set_input_as_handled()
		KEY_F6:
			if key_event.shift_pressed and _using_intro_camera and _intro_presets.size() > 0:
				_intro_preset_index = (_intro_preset_index + 1) % _intro_presets.size()
				parlor.set_active_camera_intro(_intro_presets[_intro_preset_index])
			else:
				_using_intro_camera = not _using_intro_camera
				if _using_intro_camera:
					var preset := _intro_presets[_intro_preset_index] if _intro_presets.size() > 0 else ""
					parlor.set_active_camera_intro(preset)
				else:
					parlor.set_active_camera_gameplay()
			get_viewport().set_input_as_handled()


func _update_hud() -> void:
	if status_label == null or parlor == null:
		return
	var cam_text := "GameplayCamera (Ortho)"
	if _using_intro_camera:
		var preset := _intro_presets[_intro_preset_index] if _intro_presets.size() > 0 else "Default"
		cam_text = "IntroCamera (%s)" % preset
	var player_pos := test_player.global_position if test_player != null else Vector3.ZERO
	status_label.text = (
		"ENVIRONMENT DEBUG | FPS: %d | Pos: (%.1f, %.1f, %.1f)\n" % [
			Engine.get_frames_per_second(), player_pos.x, player_pos.y, player_pos.z
		]
		+ "[F1] Walls: %s   [F2] Window: %s   [F3] Globe: %s\n" % [
			"Gameplay (2 hidden)" if parlor.is_gameplay_mode else "Cinematic (All 4)",
			"Broken" if parlor.is_window_broken else "Intact",
			"Broken" if parlor.is_snow_globe_broken else "Intact",
		]
		+ "[F4] Tree/Castle Lights: %s   [F5] Fireplace Heat: %.0f%%\n" % [
			"ON" if parlor.are_tree_lights_enabled else "OFF",
			parlor.fireplace_heat_level * 100.0,
		]
		+ "[F6] Camera: %s (Shift+F6 cycle intro)   [WASD] Move test capsule" % cam_text
	)
