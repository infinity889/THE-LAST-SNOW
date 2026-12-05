class_name AudioManager
extends Node

const SAMPLE_RATE := 16000

@export var game_manager_path: NodePath
@export var wave_manager_path: NodePath
@export var building_system_path: NodePath
@export var player_path: NodePath
@export var boss_encounter_path: NodePath

var music_volume: float = 0.45
var sfx_volume: float = 0.75

var _music_player: AudioStreamPlayer = null
var _sfx_players: Array[AudioStreamPlayer] = []
var _sfx_cursor: int = 0
var _music_stream: AudioStreamWAV = null
var _sfx_streams: Dictionary = {}
var _crunch_cooldown: float = 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_players()
	_synthesize_all()
	_connect_game_signals()


func _exit_tree() -> void:
	stop_music()
	for p in _sfx_players:
		if is_instance_valid(p) and p.playing:
			p.stop()


func _process(delta: float) -> void:
	if _crunch_cooldown > 0.0:
		_crunch_cooldown = maxf(0.0, _crunch_cooldown - delta)


func get_music_stream() -> AudioStreamWAV:
	return _music_stream


func has_sfx(sfx_name: StringName) -> bool:
	return _sfx_streams.has(sfx_name)


func start_music() -> void:
	if _music_player == null or _music_stream == null:
		return
	if not _music_player.playing:
		_music_player.stream = _music_stream
		_music_player.play()


func stop_music() -> void:
	if _music_player != null and _music_player.playing:
		_music_player.stop()


func set_music_volume(linear_val: float) -> void:
	music_volume = clampf(linear_val, 0.0, 1.0)
	if _music_player != null:
		_music_player.volume_db = linear_to_db(maxf(0.0001, music_volume))


func set_sfx_volume(linear_val: float) -> void:
	sfx_volume = clampf(linear_val, 0.0, 1.0)
	var db := linear_to_db(maxf(0.0001, sfx_volume))
	for p in _sfx_players:
		p.volume_db = db


func play_sfx(sfx_name: StringName) -> void:
	if sfx_volume <= 0.001 or not _sfx_streams.has(sfx_name) or _sfx_players.is_empty():
		return
	if sfx_name == &"snow_crunch":
		if _crunch_cooldown > 0.0:
			return
		_crunch_cooldown = 0.22
	var player := _sfx_players[_sfx_cursor]
	_sfx_cursor = (_sfx_cursor + 1) % _sfx_players.size()
	player.stream = _sfx_streams[sfx_name]
	player.play()


func _build_players() -> void:
	_music_player = AudioStreamPlayer.new()
	_music_player.name = "MusicPlayer"
	_music_player.volume_db = linear_to_db(maxf(0.0001, music_volume))
	add_child(_music_player)

	for i in range(6):
		var sp := AudioStreamPlayer.new()
		sp.name = "SfxPlayer_%d" % i
		sp.volume_db = linear_to_db(maxf(0.0001, sfx_volume))
		add_child(sp)
		_sfx_players.append(sp)


func _connect_game_signals() -> void:
	var gm := get_node_or_null(game_manager_path) if not game_manager_path.is_empty() else null
	if gm != null:
		gm.connect("wave_started", func(_idx: int) -> void: play_sfx(&"clock"))
		gm.connect("boss_crowns_changed", func(rem: int) -> void:
			if rem < 7:
				play_sfx(&"crown")
		)
		gm.connect("game_finished", func(won: bool, _reason: StringName) -> void:
			play_sfx(&"victory" if won else &"defeat")
		)

	var bs := get_node_or_null(building_system_path) if not building_system_path.is_empty() else null
	if bs != null:
		bs.connect("structure_built", func(btype: int, _slot: Node, _node: Variant) -> void:
			play_sfx(&"ice" if btype == 2 else &"build")
		)

	var player := get_node_or_null(player_path) if not player_path.is_empty() else null
	if player != null:
		player.connect("sword_swung", func(_hits: int) -> void: play_sfx(&"sword"))
		if player.has_method("get_snowball_controller"):
			var sb: Node = player.call("get_snowball_controller")
			if sb != null:
				sb.connect("projectile_launched", func(proj: Node3D, _m: float) -> void:
					play_sfx(&"launch")
					if proj != null and proj.has_signal("hit_target"):
						proj.connect("hit_target", func(_t: Node, _d: float, _c: int) -> void: play_sfx(&"hit"))
				)
				sb.connect("mass_changed", func(cur: float, _mx: float) -> void:
					if cur > 0.5:
						play_sfx(&"snow_crunch")
				)

	var enc := get_node_or_null(boss_encounter_path) if not boss_encounter_path.is_empty() else null
	if enc != null:
		enc.connect("intro_started", func() -> void: play_sfx(&"boss_alert"))


func _synthesize_all() -> void:
	_music_stream = _make_christmas_music_box_loop()
	_sfx_streams[&"clock"] = _make_bell(330.0, 0.85, 0.45)
	_sfx_streams[&"snow_crunch"] = _make_noise_burst(0.11, 0.22)
	_sfx_streams[&"launch"] = _make_sweep(420.0, 170.0, 0.22, 0.35)
	_sfx_streams[&"hit"] = _make_sweep(190.0, 75.0, 0.16, 0.45)
	_sfx_streams[&"build"] = _make_tone_seq([262.0, 330.0], 0.08, 0.35)
	_sfx_streams[&"wall_break"] = _make_noise_burst(0.24, 0.4)
	_sfx_streams[&"ice"] = _make_tone_seq([880.0, 1175.0, 1397.0], 0.06, 0.28)
	_sfx_streams[&"sword"] = _make_sweep(1250.0, 480.0, 0.14, 0.35)
	_sfx_streams[&"crown"] = _make_tone_seq([784.0, 1046.5, 1568.0], 0.09, 0.38)
	_sfx_streams[&"boss_alert"] = _make_tone_seq([146.8, 138.6, 110.0], 0.22, 0.42)
	_sfx_streams[&"victory"] = _make_tone_seq([523.25, 659.25, 783.99, 1046.5], 0.14, 0.42)
	_sfx_streams[&"defeat"] = _make_tone_seq([392.0, 349.23, 311.13, 261.63], 0.18, 0.4)


func _make_christmas_music_box_loop() -> AudioStreamWAV:
	# Original winter celesta waltz loop (16 steps * 0.36s = 5.76s seamless loop)
	var melody_hz: Array[float] = [
		659.25, 783.99, 987.77, 783.99,
		659.25, 587.33, 493.88, 587.33,
		523.25, 659.25, 783.99, 659.25,
		587.33, 493.88, 440.00, 493.88,
	]
	var bass_hz: Array[float] = [
		164.81, 0.0, 246.94, 0.0,
		164.81, 0.0, 246.94, 0.0,
		130.81, 0.0, 196.00, 0.0,
		146.83, 0.0, 220.00, 0.0,
	]
	var step_sec := 0.36
	var total_samples := int(float(melody_hz.size()) * step_sec * float(SAMPLE_RATE))
	var pcm := PackedByteArray()
	pcm.resize(total_samples * 2)

	var step_samples := int(step_sec * float(SAMPLE_RATE))
	for i in range(total_samples):
		var step_idx := mini(melody_hz.size() - 1, i / step_samples)
		var local_t := float(i % step_samples) / float(SAMPLE_RATE)
		var f := melody_hz[step_idx]
		var env := exp(-local_t * 6.5) * minf(1.0, local_t * 80.0)
		var sample := (
			sin(TAU * f * local_t) * 0.22
			+ sin(TAU * f * 2.0 * local_t) * 0.08
		) * env

		var bf := bass_hz[step_idx]
		if bf > 0.0:
			var benv := exp(-local_t * 3.5) * minf(1.0, local_t * 50.0)
			sample += sin(TAU * bf * local_t) * 0.14 * benv

		_write_i16(pcm, i, clampf(sample, -0.95, 0.95))

	var wav := _wrap_pcm(pcm)
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = total_samples
	return wav


func _make_bell(freq: float, dur: float, amp: float) -> AudioStreamWAV:
	var n := int(dur * float(SAMPLE_RATE))
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	for i in range(n):
		var t := float(i) / float(SAMPLE_RATE)
		var env := exp(-t * 4.5) * minf(1.0, t * 120.0)
		var s := (sin(TAU * freq * t) * 0.7 + sin(TAU * freq * 2.01 * t) * 0.3) * env * amp
		_write_i16(pcm, i, clampf(s, -0.95, 0.95))
	return _wrap_pcm(pcm)


func _make_sweep(f0: float, f1: float, dur: float, amp: float) -> AudioStreamWAV:
	var n := int(dur * float(SAMPLE_RATE))
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	var phase := 0.0
	for i in range(n):
		var frac := float(i) / maxf(1.0, float(n))
		var f := lerpf(f0, f1, frac)
		phase += TAU * f / float(SAMPLE_RATE)
		var env := (1.0 - frac) * minf(1.0, frac * 18.0)
		_write_i16(pcm, i, clampf(sin(phase) * env * amp, -0.95, 0.95))
	return _wrap_pcm(pcm)


func _make_tone_seq(freqs: Array[float], note_dur: float, amp: float) -> AudioStreamWAV:
	var per_note := int(note_dur * float(SAMPLE_RATE))
	var n := per_note * freqs.size()
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	for idx in range(freqs.size()):
		var f := freqs[idx]
		for j in range(per_note):
			var t := float(j) / float(SAMPLE_RATE)
			var env := exp(-t * 8.0) * minf(1.0, t * 140.0)
			var s := (sin(TAU * f * t) * 0.75 + sin(TAU * f * 2.0 * t) * 0.25) * env * amp
			_write_i16(pcm, idx * per_note + j, clampf(s, -0.95, 0.95))
	return _wrap_pcm(pcm)


func _make_noise_burst(dur: float, amp: float) -> AudioStreamWAV:
	var n := int(dur * float(SAMPLE_RATE))
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	var seed_val: int = 1234567
	for i in range(n):
		seed_val = (seed_val * 1103515245 + 12345) & 0x7fffffff
		var noise := (float(seed_val % 2000) / 1000.0) - 1.0
		var frac := float(i) / maxf(1.0, float(n))
		var env := (1.0 - frac) * minf(1.0, frac * 25.0)
		_write_i16(pcm, i, clampf(noise * env * amp, -0.95, 0.95))
	return _wrap_pcm(pcm)


func _write_i16(buf: PackedByteArray, sample_idx: int, val: float) -> void:
	var v := int(roundf(val * 32767.0))
	buf[sample_idx * 2] = v & 0xFF
	buf[sample_idx * 2 + 1] = (v >> 8) & 0xFF


func _wrap_pcm(pcm: PackedByteArray) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = pcm
	return wav
