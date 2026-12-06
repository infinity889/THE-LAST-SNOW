class_name ScoreRecords
extends RefCounted

## Authoritative score calculation and persistent local Top-5 leaderboard for
## NUTCRACKER: THE LAST SNOW. Stores best score and ranked runs inside
## user://menu.cfg under [records] (Web IndexedDB & Desktop compatible).

const DEFAULT_PATH := "user://menu.cfg"
const MAX_LEADERBOARD_ENTRIES := 5

const POINTS_SOLDIER := 100
const POINTS_ARCHER := 150
const POINTS_WAVE_CLEAR := 300
const POINTS_BOSS_DEFEAT := 1500
const POINTS_WALL_REPAIR := 50
const POINTS_PER_CASTLE_HP := 15
const SPEED_PAR_SECONDS := 420.0
const SPEED_POINTS_PER_SECOND := 3.0


static func compute_score(stats: Dictionary) -> int:
	var soldiers := maxi(0, int(stats.get("soldiers_defeated", 0)))
	var archers := maxi(0, int(stats.get("archers_defeated", 0)))
	var waves := maxi(0, int(stats.get("waves_completed", 0)))
	var repaired := maxi(0, int(stats.get("walls_repaired", 0)))
	var boss_defeated := bool(stats.get("boss_defeated", false))
	var castle_hp := maxf(0.0, float(stats.get("castle_hp", 0.0)))
	var elapsed := maxf(0.0, float(stats.get("time_seconds", 0.0)))

	var total := (
		soldiers * POINTS_SOLDIER
		+ archers * POINTS_ARCHER
		+ waves * POINTS_WAVE_CLEAR
		+ repaired * POINTS_WALL_REPAIR
	)
	if boss_defeated:
		total += POINTS_BOSS_DEFEAT
		total += int(roundf(castle_hp)) * POINTS_PER_CASTLE_HP
		if elapsed > 0.0 and elapsed < SPEED_PAR_SECONDS:
			total += int(roundf((SPEED_PAR_SECONDS - elapsed) * SPEED_POINTS_PER_SECOND))
	return maxi(0, total)


static func load_best_score(path: String = DEFAULT_PATH) -> int:
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return 0
	var best := maxi(0, int(cfg.get_value("records", "best_score", 0)))
	var board := load_leaderboard(path)
	if not board.is_empty():
		best = maxi(best, int(board[0].get("score", 0)))
	return best


static func load_leaderboard(path: String = DEFAULT_PATH) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return out
	var raw: Variant = cfg.get_value("records", "leaderboard", [])
	if raw is Array:
		for item in raw:
			if item is Dictionary:
				var d: Dictionary = item
				out.append({
					"score": maxi(0, int(d.get("score", 0))),
					"victory": bool(d.get("victory", false)),
					"time_sec": maxi(0, int(d.get("time_sec", 0))),
					"wave": maxi(0, int(d.get("wave", 0))),
				})
	_sort_entries(out)
	if out.size() > MAX_LEADERBOARD_ENTRIES:
		out.resize(MAX_LEADERBOARD_ENTRIES)
	return out


static func record_run(stats: Dictionary, is_victory: bool, path: String = DEFAULT_PATH, persist: bool = true) -> Dictionary:
	var score := compute_score(stats)
	var prev_best := load_best_score(path)
	var board := load_leaderboard(path)

	var entry := {
		"score": score,
		"victory": is_victory,
		"time_sec": maxi(0, int(floorf(float(stats.get("time_seconds", 0.0))))),
		"wave": maxi(0, int(stats.get("highest_wave_reached", 0))),
	}

	var is_new_record := score > 0 and score > prev_best
	var best_score := maxi(prev_best, score)

	if score > 0:
		board.append(entry)
		_sort_entries(board)
		if board.size() > MAX_LEADERBOARD_ENTRIES:
			board.resize(MAX_LEADERBOARD_ENTRIES)

	var rank := -1
	for i in range(board.size()):
		var b := board[i]
		if int(b["score"]) == score and bool(b["victory"]) == is_victory and int(b["time_sec"]) == int(entry["time_sec"]):
			rank = i + 1
			break

	if persist:
		var cfg := ConfigFile.new()
		cfg.load(path) # Preserve existing menu/language/audio settings in same file
		cfg.set_value("records", "best_score", best_score)
		cfg.set_value("records", "leaderboard", board)
		cfg.save(path)

	return {
		"score": score,
		"best_score": best_score,
		"is_new_record": is_new_record,
		"rank": rank,
		"leaderboard": board,
	}


static func clear_records(path: String = DEFAULT_PATH) -> void:
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return
	if cfg.has_section("records"):
		cfg.erase_section("records")
		cfg.save(path)


static func format_score(value: int) -> String:
	var s := str(maxi(0, value))
	var out := ""
	var n := s.length()
	for i in range(n):
		if i > 0 and (n - i) % 3 == 0:
			out += " "
		out += s[i]
	return out


static func _sort_entries(entries: Array[Dictionary]) -> void:
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var sa := int(a.get("score", 0))
		var sb := int(b.get("score", 0))
		if sa != sb:
			return sa > sb
		var va := bool(a.get("victory", false))
		var vb := bool(b.get("victory", false))
		if va != vb:
			return va
		return int(a.get("time_sec", 0)) < int(b.get("time_sec", 0))
	)
