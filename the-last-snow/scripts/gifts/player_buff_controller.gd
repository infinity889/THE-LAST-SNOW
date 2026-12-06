class_name PlayerBuffController
extends Node

## Single authoritative manager for active temporary Christmas Blessings on the Nutcracker.
## Supports simultaneous coexistence of distinct buffs (Winter Rush + Endless Blizzard),
## refreshes duration without stacking strength on duplicate pickups, freezes cleanly
## during Pause and Boss Intro, ticks naturally during active combat and Preparation,
## and restores base player modifiers cleanly on expiration, terminal states, or restart.

enum BuffType {
	WINTER_RUSH = 0,
	ENDLESS_BLIZZARD = 1,
}

signal buff_activated(buff_type: BuffType, duration: float, strength: float)
signal buff_refreshed(buff_type: BuffType, duration: float, strength: float)
signal buff_expired(buff_type: BuffType)
signal buffs_changed()

const DEFAULT_DURATIONS := {
	BuffType.WINTER_RUSH: 12.0,
	BuffType.ENDLESS_BLIZZARD: 10.0,
}

const DEFAULT_STRENGTHS := {
	BuffType.WINTER_RUSH: 1.5,
	BuffType.ENDLESS_BLIZZARD: 1.0,
}

const BUFF_METADATA := {
	BuffType.WINTER_RUSH: {
		"name_key": &"gift_blue_name",
		"subtitle_key": &"gift_blue_sub",
		"name_ru": "Зимний рывок",
		"name_en": "Winter Rush",
		"name_kk": "Қысқы серпіліс",
		"subtitle_ru": "+50% скорости",
		"subtitle_en": "+50% speed",
		"subtitle_kk": "+50% жылдамдық",
		"icon": "❄",
		"accent": Color("#83C9FF"),
		"border": Color("#3266AD"),
	},
	BuffType.ENDLESS_BLIZZARD: {
		"name_key": &"gift_red_name",
		"subtitle_key": &"gift_red_sub",
		"name_ru": "Бесконечная метель",
		"name_en": "Endless Blizzard",
		"name_kk": "Шексіз боран",
		"subtitle_ru": "Бесконечные снежки",
		"subtitle_en": "Unlimited snowballs",
		"subtitle_kk": "Шексіз қар доптары",
		"icon": "❆",
		"accent": Color("#FF8176"),
		"border": Color("#B6303D"),
	},
}

# Active buffs keyed by BuffType -> {"remaining": float, "duration": float, "strength": float}
var _active_buffs: Dictionary = {}
var _timers_frozen: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE


func _process(delta: float) -> void:
	if delta <= 0.0:
		return
	if is_inside_tree() and get_tree().paused:
		return
	step_buffs(delta)


## Deterministic tick method (works in both runtime _process and headless unit tests).
func step_buffs(delta: float) -> void:
	if delta <= 0.0 or _timers_frozen or _active_buffs.is_empty():
		return

	var expired_types: Array[BuffType] = []
	for key in _active_buffs.keys():
		var btype: BuffType = key as BuffType
		var entry: Dictionary = _active_buffs[btype]
		var rem := maxf(0.0, float(entry["remaining"]) - delta)
		entry["remaining"] = rem
		if rem <= 0.0001:
			expired_types.append(btype)

	if expired_types.is_empty():
		return

	for btype in expired_types:
		_active_buffs.erase(btype)
		buff_expired.emit(btype)
	buffs_changed.emit()


func set_timers_frozen(frozen: bool) -> void:
	_timers_frozen = frozen


func are_timers_frozen() -> bool:
	return _timers_frozen


func has_buff(buff_type: BuffType) -> bool:
	if not _active_buffs.has(buff_type):
		return false
	return float((_active_buffs[buff_type] as Dictionary).get("remaining", 0.0)) > 0.0


func get_movement_speed_multiplier() -> float:
	if not has_buff(BuffType.WINTER_RUSH):
		return 1.0
	var entry: Dictionary = _active_buffs[BuffType.WINTER_RUSH]
	return maxf(1.0, float(entry.get("strength", 1.5)))


func has_unlimited_throwing_ammo() -> bool:
	return has_buff(BuffType.ENDLESS_BLIZZARD)


func get_remaining_duration(buff_type: BuffType) -> float:
	if not _active_buffs.has(buff_type):
		return 0.0
	return maxf(0.0, float((_active_buffs[buff_type] as Dictionary).get("remaining", 0.0)))


func get_total_duration(buff_type: BuffType) -> float:
	if not _active_buffs.has(buff_type):
		return float(DEFAULT_DURATIONS.get(buff_type, 10.0))
	return maxf(0.1, float((_active_buffs[buff_type] as Dictionary).get("duration", 10.0)))


func activate_buff(
	buff_type: BuffType,
	duration_override: float = -1.0,
	strength_override: float = -1.0
) -> void:
	var dur := duration_override if duration_override > 0.0 else float(DEFAULT_DURATIONS.get(buff_type, 10.0))
	var strength := strength_override if strength_override > 0.0 else float(DEFAULT_STRENGTHS.get(buff_type, 1.0))
	var already_active := has_buff(buff_type)

	# Refresh duration without ever stacking strength or accumulating duration beyond max
	_active_buffs[buff_type] = {
		"remaining": dur,
		"duration": dur,
		"strength": strength,
	}

	if already_active:
		buff_refreshed.emit(buff_type, dur, strength)
	else:
		buff_activated.emit(buff_type, dur, strength)
	buffs_changed.emit()


func remove_buff(buff_type: BuffType) -> void:
	if not _active_buffs.has(buff_type):
		return
	_active_buffs.erase(buff_type)
	buff_expired.emit(buff_type)
	buffs_changed.emit()


func clear_all_buffs() -> void:
	_timers_frozen = false
	if _active_buffs.is_empty():
		return
	var prev_keys: Array = _active_buffs.keys()
	_active_buffs.clear()
	for key in prev_keys:
		buff_expired.emit(key as BuffType)
	buffs_changed.emit()


func get_active_buff_count() -> int:
	return _active_buffs.size()


func get_active_buff_snapshots() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for btype in [BuffType.WINTER_RUSH, BuffType.ENDLESS_BLIZZARD]:
		if not has_buff(btype):
			continue
		var entry: Dictionary = _active_buffs[btype]
		var meta: Dictionary = BUFF_METADATA[btype]
		result.append({
			"type": btype,
			"name": Loc.t(meta["name_key"]),
			"subtitle": Loc.t(meta["subtitle_key"]),
			"name_ru": String(meta["name_ru"]),
			"name_en": String(meta["name_en"]),
			"name_kk": String(meta["name_kk"]),
			"subtitle_ru": String(meta["subtitle_ru"]),
			"subtitle_en": String(meta["subtitle_en"]),
			"subtitle_kk": String(meta["subtitle_kk"]),
			"icon": String(meta["icon"]),
			"accent": meta["accent"],
			"border": meta["border"],
			"remaining": float(entry["remaining"]),
			"duration": float(entry["duration"]),
			"strength": float(entry["strength"]),
			"frozen": _timers_frozen,
		})
	return result
