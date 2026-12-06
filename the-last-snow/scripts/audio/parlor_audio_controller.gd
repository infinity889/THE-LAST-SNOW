class_name ParlorAudioController
extends Node

## Self-contained Compatibility/Web-safe procedural audio controller for
## NUTCRACKER: THE LAST SNOW. Synthesizes atmospheric Christmas Eve music,
## winter wind, clock ticking/chimes, glass/magic shatter, wood creaks,
## mouse squeaks/drums, snowball impacts, and castle damage SFX with zero
## external file dependencies or size overhead.

const SAMPLE_RATE := 16000
const CUTSCENE_MUSIC := preload("res://assets/audio/cutscene_music.mp3")
const WAVE_1_MUSIC := preload("res://assets/audio/wave_1_music.mp3")
const WAVE_2_MUSIC := preload("res://assets/audio/wave_2_music.mp3")
const WAVE_3_MUSIC := preload("res://assets/audio/wave_3_music.mp3")
const PREPARATION_MUSIC := preload("res://assets/audio/preparation_music.mp3")
const BOSS_MUSIC := preload("res://assets/audio/boss_music.mp3")
const WAVE_MUSIC_TRACKS: Dictionary = {
	1: WAVE_1_MUSIC,
	2: WAVE_2_MUSIC,
	3: WAVE_3_MUSIC,
}

@export var music_volume: float = 0.36
@export var preparation_music_volume: float = 0.46
@export var wave_music_volume: float = 0.50
@export var boss_music_volume: float = 0.56
@export var cutscene_music_volume: float = 0.56
@export var ambient_volume: float = 0.24
@export var sfx_volume: float = 0.72

var _music_player: AudioStreamPlayer = null
var _cutscene_music_player: AudioStreamPlayer = null
var _wind_player: AudioStreamPlayer = null
var _sfx_players: Array[AudioStreamPlayer] = []
var _sfx_cursor: int = 0

var _music_stream: AudioStreamWAV = null
var _wind_stream: AudioStreamWAV = null
var _sfx_bank: Dictionary = {}
var _cooldowns: Dictionary = {}

var _active_wave_music: int = 0
var _is_preparation_music_active: bool = false
var _is_boss_music_active: bool = false
var _music_base_volume: float = 0.36
var _music_fade_progress: float = 1.0
var _music_fade_duration: float = 0.45
var _music_ducked: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_players()
	_synthesize_bank()


func _exit_tree() -> void:
	stop_all()


func _process(delta: float) -> void:
	for k in _cooldowns.keys():
		var rem: float = float(_cooldowns[k]) - delta
		if rem <= 0.0:
			_cooldowns.erase(k)
		else:
			_cooldowns[k] = rem
	if _music_player != null and _music_player.playing and _music_fade_progress < 1.0:
		_music_fade_progress = minf(1.0, _music_fade_progress + delta / maxf(0.05, _music_fade_duration))
		_apply_music_volume()


func get_music_player() -> AudioStreamPlayer:
	return _music_player


func get_wave_music_stream(wave_number: int) -> AudioStream:
	return WAVE_MUSIC_TRACKS.get(wave_number, null) as AudioStream


func get_active_wave_music() -> int:
	return _active_wave_music


func get_preparation_music_stream() -> AudioStream:
	return PREPARATION_MUSIC


func is_preparation_music_active() -> bool:
	return _is_preparation_music_active


func get_boss_music_stream() -> AudioStream:
	return BOSS_MUSIC


func is_boss_music_active() -> bool:
	return _is_boss_music_active


func start_music(low_intro_mix: bool = false) -> void:
	stop_cutscene_music()
	if _music_player == null or _music_stream == null:
		return
	var switching := (_active_wave_music != 0 or _is_preparation_music_active or _is_boss_music_active or _music_player.stream != _music_stream)
	_active_wave_music = 0
	_is_preparation_music_active = false
	_is_boss_music_active = false
	_music_base_volume = music_volume * (0.65 if low_intro_mix else 1.0)
	if switching or not _music_player.playing:
		_music_player.stream = _music_stream
		_music_fade_progress = 0.25 if switching else 1.0
		_apply_music_volume()
		_music_player.play()
	else:
		_apply_music_volume()


func start_preparation_music() -> bool:
	stop_cutscene_music()
	if _music_player == null:
		return false
	var track := get_preparation_music_stream()
	if track == null:
		return false
	if track is AudioStreamMP3:
		(track as AudioStreamMP3).loop = true
	_active_wave_music = 0
	_is_boss_music_active = false
	_music_base_volume = preparation_music_volume
	if _is_preparation_music_active and _music_player.playing and _music_player.stream == track:
		_apply_music_volume()
		return true
	_is_preparation_music_active = true
	_music_player.stream = track
	_music_fade_progress = 0.20
	_apply_music_volume()
	_music_player.play(0.0)
	return true


func start_wave_music(wave_number: int) -> bool:
	stop_cutscene_music()
	if _music_player == null:
		return false
	var track := get_wave_music_stream(wave_number)
	if track == null:
		return false
	if track is AudioStreamMP3:
		(track as AudioStreamMP3).loop = true
	_is_preparation_music_active = false
	_is_boss_music_active = false
	_music_base_volume = wave_music_volume
	if _active_wave_music == wave_number and _music_player.playing and _music_player.stream == track:
		_apply_music_volume()
		return true
	_active_wave_music = wave_number
	_music_player.stream = track
	_music_fade_progress = 0.20
	_apply_music_volume()
	_music_player.play(0.0)
	return true


func start_boss_music() -> bool:
	stop_cutscene_music()
	if _music_player == null:
		return false
	var track := get_boss_music_stream()
	if track == null:
		return false
	if track is AudioStreamMP3:
		(track as AudioStreamMP3).loop = true
	_active_wave_music = 0
	_is_preparation_music_active = false
	_music_base_volume = boss_music_volume
	if _is_boss_music_active and _music_player.playing and _music_player.stream == track:
		_apply_music_volume()
		return true
	_is_boss_music_active = true
	_music_player.stream = track
	_music_fade_progress = 0.20
	_apply_music_volume()
	_music_player.play(0.0)
	return true


func stop_music() -> void:
	_active_wave_music = 0
	_is_preparation_music_active = false
	_is_boss_music_active = false
	_music_fade_progress = 1.0
	if _music_player != null and _music_player.playing:
		_music_player.stop()


func set_music_ducked(ducked: bool) -> void:
	_music_ducked = ducked
	_apply_music_volume()


func start_cutscene_music() -> void:
	_active_wave_music = 0
	_is_preparation_music_active = false
	_is_boss_music_active = false
	_music_ducked = false
	_music_fade_progress = 1.0
	if _music_player != null and _music_player.playing:
		_music_player.stop()
	if _cutscene_music_player == null or CUTSCENE_MUSIC == null:
		return
	_cutscene_music_player.stream = CUTSCENE_MUSIC
	_cutscene_music_player.volume_db = linear_to_db(maxf(0.0001, cutscene_music_volume))
	_cutscene_music_player.play(0.0)


func stop_cutscene_music() -> void:
	if _cutscene_music_player != null and _cutscene_music_player.playing:
		_cutscene_music_player.stop()


func get_cutscene_music_player() -> AudioStreamPlayer:
	return _cutscene_music_player


func set_music_intensity(normalized: float) -> void:
	if _music_player == null:
		return
	var base := boss_music_volume if _is_boss_music_active else (preparation_music_volume if _is_preparation_music_active else (wave_music_volume if _active_wave_music > 0 else music_volume))
	_music_base_volume = base * clampf(normalized, 0.0, 1.2)
	_apply_music_volume()


func _apply_music_volume() -> void:
	if _music_player == null:
		return
	var duck_mult := 0.42 if _music_ducked else 1.0
	var vol := _music_base_volume * _music_fade_progress * duck_mult
	_music_player.volume_db = linear_to_db(maxf(0.0001, vol))


func start_winter_wind(strength: float = 0.65) -> void:
	if _wind_player == null or _wind_stream == null:
		return
	_wind_player.volume_db = linear_to_db(maxf(0.0001, ambient_volume * clampf(strength, 0.05, 1.3)))
	if not _wind_player.playing:
		_wind_player.stream = _wind_stream
		_wind_player.play()


func stop_winter_wind() -> void:
	if _wind_player != null and _wind_player.playing:
		_wind_player.stop()


func stop_all() -> void:
	_active_wave_music = 0
	_is_preparation_music_active = false
	_is_boss_music_active = false
	_music_ducked = false
	_music_fade_progress = 1.0
	if _music_player != null and _music_player.playing:
		_music_player.stop()
	if _cutscene_music_player != null and _cutscene_music_player.playing:
		_cutscene_music_player.stop()
	if _wind_player != null and _wind_player.playing:
		_wind_player.stop()
	for p in _sfx_players:
		if is_instance_valid(p) and p.playing:
			p.stop()


func stop_cinematic_sfx() -> void:
	for p in _sfx_players:
		if is_instance_valid(p) and p.playing:
			p.stop()


func play_sfx(sfx_name: StringName, pitch_scale: float = 1.0, min_cooldown: float = 0.0) -> void:
	if sfx_volume <= 0.001 or not _sfx_bank.has(sfx_name) or _sfx_players.is_empty():
		return
	if min_cooldown > 0.0 and _cooldowns.has(sfx_name):
		return
	if min_cooldown > 0.0:
		_cooldowns[sfx_name] = min_cooldown

	var p := _sfx_players[_sfx_cursor]
	_sfx_cursor = (_sfx_cursor + 1) % _sfx_players.size()
	p.stream = _sfx_bank[sfx_name]
	p.pitch_scale = clampf(pitch_scale, 0.5, 2.0)
	p.volume_db = linear_to_db(maxf(0.0001, sfx_volume))
	p.play()


func _build_players() -> void:
	var music_bus := &"Music" if AudioServer.get_bus_index(&"Music") != -1 else &"Master"
	var sfx_bus := &"SFX" if AudioServer.get_bus_index(&"SFX") != -1 else &"Master"

	_music_player = AudioStreamPlayer.new()
	_music_player.name = "MusicPlayer"
	_music_player.bus = music_bus
	add_child(_music_player)

	_cutscene_music_player = AudioStreamPlayer.new()
	_cutscene_music_player.name = "CutsceneMusicPlayer"
	_cutscene_music_player.bus = music_bus
	_cutscene_music_player.stream = CUTSCENE_MUSIC
	add_child(_cutscene_music_player)

	_wind_player = AudioStreamPlayer.new()
	_wind_player.name = "WindAmbientPlayer"
	_wind_player.bus = sfx_bus
	add_child(_wind_player)

	for i in range(8):
		var sp := AudioStreamPlayer.new()
		sp.name = "SfxPlayer_%d" % i
		sp.bus = sfx_bus
		add_child(sp)
		_sfx_players.append(sp)


func _synthesize_bank() -> void:
	_music_stream = _make_christmas_eve_celesta_loop()
	_wind_stream = _make_winter_wind_loop()

	_sfx_bank[&"clock_tick"] = _make_click(920.0, 0.05, 0.32)
	_sfx_bank[&"clock_bell"] = _make_deep_bell(146.83, 1.9, 0.58)
	_sfx_bank[&"stone_whoosh"] = _make_sweep(340.0, 120.0, 0.32, 0.35)
	_sfx_bank[&"glass_break"] = _make_glass_shatter(0.55, 0.55)
	_sfx_bank[&"globe_crack"] = _make_tone_seq([1760.0, 2349.3, 1318.5], 0.06, 0.44)
	_sfx_bank[&"magic_burst"] = _make_magic_shimmer(1.35, 0.52)
	_sfx_bank[&"wood_creak"] = _make_sweep(210.0, 145.0, 0.28, 0.34)
	_sfx_bank[&"mouse_squeak"] = _make_sweep(2400.0, 3450.0, 0.14, 0.28)
	_sfx_bank[&"war_drum"] = _make_sweep(130.0, 52.0, 0.28, 0.52)
	_sfx_bank[&"mouse_step"] = _make_click(420.0, 0.04, 0.22)
	_sfx_bank[&"snow_crunch"] = _make_filtered_noise(0.11, 0.26, 0.35)
	_sfx_bank[&"snow_pack"] = _make_filtered_noise(0.09, 0.20, 0.45)
	_sfx_bank[&"wood_joint_click"] = _make_click(520.0, 0.032, 0.16)
	_sfx_bank[&"snowball_launch"] = _make_sweep(390.0, 165.0, 0.22, 0.42)
	_sfx_bank[&"snowball_hit"] = _make_sweep(205.0, 68.0, 0.19, 0.55)
	_sfx_bank[&"snowball_scatter"] = _make_filtered_noise(0.24, 0.34, 0.42)
	_sfx_bank[&"wind_gust"] = _make_filtered_noise(1.1, 0.32, 0.12)
	_sfx_bank[&"castle_hit"] = _make_sweep(165.0, 62.0, 0.25, 0.52)
	_sfx_bank[&"boss_roar"] = _make_sweep(195.0, 58.0, 0.72, 0.62)
	_sfx_bank[&"boss_stun"] = _make_tone_seq([659.25, 880.0, 1174.66], 0.08, 0.44)
	_sfx_bank[&"victory"] = _make_tone_seq([523.25, 659.25, 783.99, 1046.5], 0.16, 0.46)
	_sfx_bank[&"defeat"] = _make_tone_seq([329.63, 293.66, 261.63, 220.0], 0.26, 0.42)
	_sfx_bank[&"snow_wave"] = _make_filtered_noise(1.35, 0.28, 0.22)
	_sfx_bank[&"wall_form"] = _make_tone_seq([392.0, 523.25, 659.25, 783.99], 0.11, 0.36)
	_sfx_bank[&"globe_anticipation"] = _make_tone_seq([783.99, 987.77, 1174.66], 0.10, 0.26)
	_sfx_bank[&"globe_pulse"] = _make_magic_shimmer(0.82, 0.38)
	_sfx_bank[&"wall_hit"] = _make_sweep(175.0, 74.0, 0.16, 0.38)
	_sfx_bank[&"wall_collapse"] = _make_filtered_noise(0.42, 0.44, 0.28)
	_sfx_bank[&"wall_repair"] = _make_tone_seq([587.33, 880.0], 0.08, 0.32)
	_sfx_bank[&"wall_restore"] = _make_tone_seq([440.0, 587.33, 880.0, 1046.5], 0.09, 0.38)
	_sfx_bank[&"bow_shoot"] = _make_sweep(680.0, 220.0, 0.16, 0.34)
	_sfx_bank[&"arrow_hit"] = _make_click(310.0, 0.055, 0.28)
	_sfx_bank[&"ice_freeze"] = _make_tone_seq([1174.66, 1567.98, 2093.0, 2637.02], 0.075, 0.42)


func _make_christmas_eve_celesta_loop() -> AudioStreamWAV:
	# Mysterious E-minor winter celesta waltz (16 notes, seamless loop)
	var melody: Array[float] = [
		659.25, 783.99, 987.77, 932.33,
		987.77, 783.99, 659.25, 587.33,
		523.25, 659.25, 783.99, 659.25,
		587.33, 493.88, 440.00, 493.88,
	]
	var bass: Array[float] = [
		164.81, 0.0, 246.94, 0.0,
		164.81, 0.0, 246.94, 0.0,
		130.81, 0.0, 196.00, 0.0,
		146.83, 0.0, 123.47, 0.0,
	]
	var step_sec := 0.42
	var step_samples := int(step_sec * float(SAMPLE_RATE))
	var total := step_samples * melody.size()
	var pcm := PackedByteArray()
	pcm.resize(total * 2)

	for i in range(total):
		var idx := mini(melody.size() - 1, i / step_samples)
		var lt := float(i % step_samples) / float(SAMPLE_RATE)
		var f := melody[idx]
		var env := exp(-lt * 5.8) * minf(1.0, lt * 90.0)
		var s := (sin(TAU * f * lt) * 0.24 + sin(TAU * f * 2.0 * lt) * 0.07 + sin(TAU * f * 3.0 * lt) * 0.025) * env
		var bf := bass[idx]
		if bf > 0.0:
			var benv := exp(-lt * 3.2) * minf(1.0, lt * 45.0)
			s += sin(TAU * bf * lt) * 0.14 * benv
		_write_i16(pcm, i, clampf(s, -0.95, 0.95))

	var wav := _wrap_pcm(pcm)
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = total
	return wav


func _make_winter_wind_loop() -> AudioStreamWAV:
	var dur := 3.2
	var total := int(dur * float(SAMPLE_RATE))
	var pcm := PackedByteArray()
	pcm.resize(total * 2)
	var lp := 0.0
	var seed_val := 918273
	for i in range(total):
		seed_val = (seed_val * 1103515245 + 12345) & 0x7fffffff
		var white := (float(seed_val % 2000) / 1000.0) - 1.0
		lp += (white - lp) * 0.06
		var frac := float(i) / float(total)
		var swell := 0.55 + 0.45 * sin(frac * TAU)
		_write_i16(pcm, i, clampf(lp * swell * 0.65, -0.95, 0.95))
	var wav := _wrap_pcm(pcm)
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = total
	return wav


func _make_deep_bell(freq: float, dur: float, amp: float) -> AudioStreamWAV:
	var n := int(dur * float(SAMPLE_RATE))
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	for i in range(n):
		var t := float(i) / float(SAMPLE_RATE)
		var env := exp(-t * 1.95) * minf(1.0, t * 90.0)
		var s := (
			sin(TAU * freq * t) * 0.52
			+ sin(TAU * freq * 2.0 * t) * 0.28 * exp(-t * 1.1)
			+ sin(TAU * freq * 2.76 * t) * 0.14 * exp(-t * 2.2)
			+ sin(TAU * freq * 4.07 * t) * 0.08 * exp(-t * 3.0)
		) * env * amp
		_write_i16(pcm, i, clampf(s, -0.95, 0.95))
	return _wrap_pcm(pcm)


func _make_glass_shatter(dur: float, amp: float) -> AudioStreamWAV:
	var n := int(dur * float(SAMPLE_RATE))
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	var seed_val := 445566
	var freqs: Array[float] = [1920.0, 2680.0, 3410.0, 4120.0]
	for i in range(n):
		var t := float(i) / float(SAMPLE_RATE)
		seed_val = (seed_val * 1103515245 + 12345) & 0x7fffffff
		var noise := (float(seed_val % 2000) / 1000.0) - 1.0
		var burst_env := exp(-t * 9.5) * minf(1.0, t * 240.0)
		var tinkle := 0.0
		for k in range(freqs.size()):
			var delay := float(k) * 0.055
			if t > delay:
				var dt := t - delay
				tinkle += sin(TAU * freqs[k] * dt) * exp(-dt * 12.0) * 0.22
		var s := (noise * 0.58 * burst_env + tinkle) * amp
		_write_i16(pcm, i, clampf(s, -0.95, 0.95))
	return _wrap_pcm(pcm)


func _make_magic_shimmer(dur: float, amp: float) -> AudioStreamWAV:
	var n := int(dur * float(SAMPLE_RATE))
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	var chord: Array[float] = [523.25, 659.25, 783.99, 1046.5, 1318.5, 1567.98]
	for i in range(n):
		var t := float(i) / float(SAMPLE_RATE)
		var env := exp(-t * 2.1) * minf(1.0, t * 50.0)
		var s := sin(TAU * 130.81 * t) * exp(-t * 3.5) * 0.35
		for k in range(chord.size()):
			var f := chord[k] * (1.0 + 0.015 * sin(TAU * 5.0 * t + float(k)))
			s += sin(TAU * f * t) * 0.14 * env
		_write_i16(pcm, i, clampf(s * amp, -0.95, 0.95))
	return _wrap_pcm(pcm)


func _make_click(freq: float, dur: float, amp: float) -> AudioStreamWAV:
	var n := int(dur * float(SAMPLE_RATE))
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	for i in range(n):
		var t := float(i) / float(SAMPLE_RATE)
		var env := exp(-t * 65.0)
		var s := sin(TAU * freq * t) * env * amp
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
		var env := (1.0 - frac) * minf(1.0, frac * 22.0)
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
			var env := exp(-t * 7.5) * minf(1.0, t * 140.0)
			var s := (sin(TAU * f * t) * 0.72 + sin(TAU * f * 2.0 * t) * 0.28) * env * amp
			_write_i16(pcm, idx * per_note + j, clampf(s, -0.95, 0.95))
	return _wrap_pcm(pcm)


func _make_filtered_noise(dur: float, amp: float, lp_alpha: float) -> AudioStreamWAV:
	var n := int(dur * float(SAMPLE_RATE))
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	var seed_val := 314159
	var lp := 0.0
	for i in range(n):
		seed_val = (seed_val * 1103515245 + 12345) & 0x7fffffff
		var white := (float(seed_val % 2000) / 1000.0) - 1.0
		lp += (white - lp) * clampf(lp_alpha, 0.02, 1.0)
		var frac := float(i) / maxf(1.0, float(n))
		var env := (1.0 - frac) * minf(1.0, frac * 18.0)
		_write_i16(pcm, i, clampf(lp * env * amp, -0.95, 0.95))
	return _wrap_pcm(pcm)


func _write_i16(buf: PackedByteArray, idx: int, val: float) -> void:
	var v := int(roundf(val * 32767.0))
	buf[idx * 2] = v & 0xFF
	buf[idx * 2 + 1] = (v >> 8) & 0xFF


func _wrap_pcm(pcm: PackedByteArray) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = pcm
	return wav
