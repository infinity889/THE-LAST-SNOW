extends RefCounted

const ParlorScene := preload("res://scenes/levels/christmas_parlor.tscn")
const ParlorGameManagerScript := preload("res://scripts/gameplay/parlor_game_manager.gd")
const GiftDefinitionScript := preload("res://scripts/gifts/gift_definition.gd")
const CopyScript := preload("res://menu/copy.gd")
const BODY_FONT := preload("res://fonts/Manrope.ttf")
const DISPLAY_FONT := preload("res://fonts/CormorantGaramond.ttf")

var _tree: SceneTree
var _parlor: Node3D = null
var _gm: ParlorGameManager = null


func set_tree(tree: SceneTree) -> void:
	_tree = tree


func after_each() -> void:
	if _tree != null and _tree.paused:
		_tree.paused = false
	if _parlor != null and is_instance_valid(_parlor):
		if _parlor.is_inside_tree():
			_tree.root.remove_child(_parlor)
		_parlor.free()
	_parlor = null
	_gm = null
	Loc.set_locale(&"ru", false)


func _spawn_parlor(play_intro: bool = false) -> void:
	_parlor = ParlorScene.instantiate()
	_gm = _parlor.get_node("GameManager") as ParlorGameManager
	_gm.auto_start_on_ready = false
	_tree.root.add_child(_parlor)
	_gm.initialize_and_start(play_intro)


func _extract_format_tokens(text: String) -> Array[String]:
	var tokens: Array[String] = []
	var i := 0
	while i < text.length():
		if text[i] == "%":
			if i + 1 < text.length() and text[i + 1] == "%":
				i += 2
				continue
			var j := i + 1
			while j < text.length() and text[j] in ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9", ".", "-", "+"]:
				j += 1
			if j < text.length():
				tokens.append(text.substr(i, j - i + 1))
				i = j + 1
				continue
		i += 1
	return tokens


func test_01_all_three_locales_have_complete_key_parity_and_valid_placeholders(t: RefCounted) -> void:
	var ru: Dictionary = Loc.STRINGS_RU
	var en: Dictionary = Loc.STRINGS_EN
	var kk: Dictionary = Loc.STRINGS_KK

	t.assert_eq(en.size(), ru.size(), "STRINGS_EN has same key count as STRINGS_RU")
	t.assert_eq(kk.size(), ru.size(), "STRINGS_KK has same key count as STRINGS_RU")

	for key in ru.keys():
		t.assert_true(en.has(key), "STRINGS_EN contains key %s" % String(key))
		t.assert_true(kk.has(key), "STRINGS_KK contains key %s" % String(key))
		var ru_val := String(ru[key])
		var en_val := String(en.get(key, ""))
		var kk_val := String(kk.get(key, ""))
		t.assert_true(not ru_val.is_empty(), "RU value non-empty for %s" % String(key))
		t.assert_true(not en_val.is_empty(), "EN value non-empty for %s" % String(key))
		t.assert_true(not kk_val.is_empty(), "KK value non-empty for %s" % String(key))

		var ru_tok := _extract_format_tokens(ru_val)
		var en_tok := _extract_format_tokens(en_val)
		var kk_tok := _extract_format_tokens(kk_val)
		t.assert_eq(en_tok, ru_tok, "EN format tokens match RU for %s" % String(key))
		t.assert_eq(kk_tok, ru_tok, "KK format tokens match RU for %s" % String(key))

	# Also verify menu/copy.gd parity across ru, kk, en
	var copy_ru: Dictionary = CopyScript.TEXT["ru"]
	var copy_kk: Dictionary = CopyScript.TEXT["kk"]
	var copy_en: Dictionary = CopyScript.TEXT["en"]
	t.assert_eq(copy_kk.size(), copy_ru.size(), "copy.gd kk key count matches ru")
	t.assert_eq(copy_en.size(), copy_ru.size(), "copy.gd en key count matches ru")
	for mkey in copy_ru.keys():
		t.assert_true(copy_kk.has(mkey), "copy.gd kk has key %s" % String(mkey))
		t.assert_true(copy_en.has(mkey), "copy.gd en has key %s" % String(mkey))
	t.assert_eq(String(copy_ru["rat"]), "Мышиный король", "Menu RU boss name unified to Мышиный король")
	t.assert_eq(String(copy_en["rat"]), "Mouse King", "Menu EN boss name unified to Mouse King")
	t.assert_eq(String(copy_kk["rat"]), "Тышқан патшасы", "Menu KK boss name unified to Тышқан патшасы")


func test_02_settings_persistence_and_locale_normalization(t: RefCounted) -> void:
	t.assert_eq(Loc.normalize_locale("kk"), &"kk", "normalize kk")
	t.assert_eq(Loc.normalize_locale("kz"), &"kk", "normalize kz alias -> kk")
	t.assert_eq(Loc.normalize_locale("EN_US"), &"en", "normalize EN_US -> en")
	t.assert_eq(Loc.normalize_locale("ru_RU"), &"ru", "normalize ru_RU -> ru")
	t.assert_eq(Loc.normalize_locale("fr"), &"ru", "unsupported locale falls back to ru")

	var tmp_cfg := "user://test_localization_tmp.cfg"
	Loc.set_locale(&"kk", true, tmp_cfg)
	t.assert_eq(Loc.get_locale(), &"kk", "locale switched to kk")
	Loc.set_locale(&"ru", false, tmp_cfg)
	t.assert_eq(Loc.get_locale(), &"ru", "locale switched to ru without saving")

	var loaded := Loc.load_from_settings(tmp_cfg)
	t.assert_eq(loaded, &"kk", "load_from_settings restores saved kk locale")
	t.assert_eq(Loc.get_locale(), &"kk", "current_locale restored to kk")

	Loc.set_locale(&"en", true, tmp_cfg)
	t.assert_eq(Loc.load_from_settings(tmp_cfg), &"en", "load_from_settings restores saved en locale")

	var abs_tmp := ProjectSettings.globalize_path(tmp_cfg)
	if FileAccess.file_exists(tmp_cfg):
		DirAccess.remove_absolute(abs_tmp)


func test_03_parlor_hud_cinematics_tutorial_walls_and_gifts_in_english(t: RefCounted) -> void:
	Loc.set_locale(&"en", false)
	_spawn_parlor(true)

	# Opening intro cutscene overlay
	t.assert_eq(_gm.intro_controller._date_main_label.text, "December 24", "Intro date in EN")
	t.assert_eq(_gm.intro_controller._date_sub_label.text, "Christmas Eve", "Intro subtitle in EN")
	t.assert_eq(_gm.intro_controller._game_title_top.text, "NUTCRACKER", "Intro top title in EN")
	t.assert_eq(_gm.intro_controller._game_title_bottom.text, "THE LAST SNOW", "Intro bottom title in EN")
	t.assert_eq(_gm.intro_controller._skip_label.text, "ESC — Skip", "Intro skip hint in EN")

	# Finish intro -> Tutorial in EN
	_gm.intro_controller.finish_intro(true)
	t.assert_eq(_gm.hud._castle_label.text, "✦ CASTLE", "Castle card header in EN")
	t.assert_eq(_gm.hud._globe_label.text, "❄ SNOW GLOBE", "Snow globe header in EN")
	t.assert_eq(_gm.hud._snowball_label.text, "❄ SNOWBALLS:", "Snowball header in EN")
	t.assert_eq(_gm.hud._speed_label.text, "Empty [E]", "Empty hands label in EN")
	t.assert_eq(_gm.hud._tutorial_skip_label.text, "TAB — Skip", "Tutorial skip label in EN")
	t.assert_eq(_gm.hud._tutorial_title_label.text, "Walk to the snow", "Tutorial step 1 title in EN")
	t.assert_true(_gm.hud._hints_label.text.contains("Skip tutorial"), "Hints contain EN skip tutorial")

	# Advance tutorial to step 3 -> keycap badge is LMB (not ЛКМ!)
	_gm.tutorial_controller.notify_player_moved(2.5)
	_gm.tutorial_controller.notify_snowball_created(8.0)
	_gm.tutorial_controller.notify_snowball_created(8.0)
	_gm.tutorial_controller.notify_snowball_updated(2.0, 5.0, true)
	t.assert_eq(_gm.hud.get_tutorial_displayed_keys(), ["LMB"], "Tutorial step 3 keycap is LMB in EN")
	_gm.tutorial_controller.notify_snowball_updated(0.0, 5.0, false)
	t.assert_eq(_gm.hud.get_tutorial_displayed_keys(), ["E", "LMB"], "Tutorial step 3 empty-hands keycaps are E + LMB in EN")

	# Skip tutorial -> Wave 1 status & banner in EN
	_gm.skip_tutorial()
	t.assert_eq(_gm.hud._wave_title_label.text, "WAVE 1 / 3", "Wave 1 HUD title in EN")
	t.assert_true(_gm.hud._wave_detail_label.text.begins_with("Enemies remaining:"), "Wave 1 enemies remaining in EN")
	t.assert_eq(_gm.hud._announce_title.text, "WAVE I", "Wave 1 announcement title in EN")
	t.assert_eq(_gm.hud._announce_subtitle.text, "The First Assault", "Wave 1 announcement subtitle in EN")

	# Wall prompt in EN
	var south_wall := _gm.castle_walls.get_wall_by_name("CastleSnowWall_South")
	south_wall.take_damage(30.0)
	_gm.player.place_at(south_wall.global_position + Vector3(0.0, 0.0, 1.4), Vector3(0.0, 0.0, -1.0))
	var wall_payload := _gm.castle_walls.update_targeting_and_highlights(_gm.player, true)
	t.assert_eq(String(wall_payload["wall_name"]), "SNOW WALL (SOUTH)", "Wall name localized in EN")
	t.assert_true(String(wall_payload["prompt_text"]).contains("Repair wall"), "Wall repair prompt in EN")

	# Gift & active buff in EN
	var gift := _gm.gift_manager.spawn_gift_of_type(GiftDefinitionScript.GiftType.RED_ENDLESS_BLIZZARD, Vector3(3.4, 0.0, 8.6))
	gift.step_gift(2.0)
	_gm.player.place_at(gift.global_position)
	gift.try_collect_by(_gm.player)
	t.assert_eq(_gm.hud._speed_label.text, "For repair: 0/5", "Unlimited ammo repair readout in EN")
	var snaps := _gm.buff_controller.get_active_buff_snapshots()
	t.assert_eq(String(snaps[0]["name"]), "Endless Blizzard", "Active buff name in EN")
	t.assert_eq(String(snaps[0]["subtitle"]), "Unlimited Snowballs", "Active buff subtitle in EN")

	# Boss intro & victory overlays in EN
	_gm.start_boss_intro()
	t.assert_eq(_gm.cinematics._title_main.text, "♛   MOUSE KING   ♛", "Boss intro title in EN")
	t.assert_eq(_gm.cinematics._title_sub.text, "SEVEN CROWNS", "Boss intro subtitle in EN")
	_gm.cinematics.finish_boss_intro()
	t.assert_eq(_gm.hud._boss_label.text, "MOUSE KING", "Boss health bar title in EN")

	_gm.hud.set_victory_visible(true, 12, _gm.get_runtime_statistics())
	t.assert_true(_gm.hud._victory_stats_label.text.contains("Mouse King: Defeated"), "Victory stats in EN")


func test_04_parlor_kazakh_localization_and_live_pause_switching(t: RefCounted) -> void:
	Loc.set_locale(&"ru", false)
	_spawn_parlor(false)
	_gm.skip_tutorial()

	# Activate a blue gift buff so we also test live buff card re-translation
	var gift := _gm.gift_manager.spawn_gift_of_type(GiftDefinitionScript.GiftType.BLUE_WINTER_RUSH, Vector3(3.4, 0.0, 8.6))
	gift.step_gift(2.0)
	_gm.player.place_at(gift.global_position)
	gift.try_collect_by(_gm.player)

	# Pause and switch language LIVE from Russian -> Kazakh (index 0 = &"kk")
	_gm.set_paused(true)
	t.assert_not_null(_gm.hud._pause_lang_picker, "Pause overlay includes language picker")
	_gm.hud._pause_lang_picker.select(0)
	Loc.set_locale(&"kk", false)

	t.assert_eq(_gm.hud._castle_label.text, "✦ ҚАМАЛ", "Castle label live-updated to KK")
	t.assert_eq(_gm.hud._globe_label.text, "❄ ҚАР ШАРЫ", "Snow globe label live-updated to KK")
	t.assert_eq(_gm.hud._snowball_label.text, "❄ ҚАР ДОПТАРЫ:", "Snowballs label live-updated to KK")
	t.assert_eq(_gm.hud._wave_title_label.text, "ТОЛҚЫН 1 / 3", "Wave title live-updated to KK")
	t.assert_true(_gm.hud._wave_detail_label.text.begins_with("Қалған жаулар:"), "Wave enemies detail live-updated to KK")
	t.assert_eq(_gm.hud._boss_label.text, "ТЫШҚАН ПАТШАСЫ", "Boss bar title live-updated to KK")
	t.assert_eq(_gm.hud._pause_lang_label.text, "Тіл", "Pause language label live-updated to KK")

	var pause_info: Dictionary = _gm.hud._modal_refs["PauseOverlay"]
	t.assert_eq((pause_info["title"] as Label).text, "КІДІРІС", "Pause title live-updated to KK")
	t.assert_eq(((pause_info["buttons"] as Array)[0]["button"] as Button).text, "Жалғастыру", "Pause Resume button live-updated to KK")

	var buff_card_info: Dictionary = _gm.hud._buff_cards[0]
	t.assert_true((buff_card_info["title"] as Label).text.contains("Мұз айдыны"), "Active buff card title live-updated to KK")
	t.assert_eq((buff_card_info["subtitle"] as Label).text, "Едендегі мұз · тышқандар құлайды", "Active buff card subtitle live-updated to KK")

	# Also verify intro & victory cinematics in Kazakh
	_gm.set_paused(false)
	_gm.intro_controller.apply_localization()
	t.assert_eq(_gm.intro_controller._date_main_label.text, "24 желтоқсан", "Intro date in KK")
	t.assert_eq(_gm.intro_controller._game_title_top.text, "ЖАҢҒАҚ ШАҚҚЫШ", "Intro top title in KK")
	t.assert_eq(_gm.intro_controller._game_title_bottom.text, "СОҢҒЫ ҚАР", "Intro bottom title in KK")


func test_05_font_variations_attach_fallbacks_for_kazakh_and_symbols(t: RefCounted) -> void:
	var ui_font := Loc.make_font_variation(BODY_FONT, 600, false)
	var serif_font := Loc.make_font_variation(DISPLAY_FONT, 680, true)
	t.assert_not_null(ui_font, "UI FontVariation created")
	t.assert_not_null(serif_font, "Serif FontVariation created")
	t.assert_true(ui_font.fallbacks.size() >= 2, "UI FontVariation attaches Kazakh + symbol fallbacks")
	t.assert_true(serif_font.fallbacks.size() >= 2, "Serif FontVariation attaches serif + symbol fallbacks")
