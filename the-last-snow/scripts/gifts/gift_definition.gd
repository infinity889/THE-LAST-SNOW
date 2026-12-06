class_name GiftDefinition
extends Resource

## Configurable data definition for a magical Christmas Blessing present
## released by the Christmas tree in NUTCRACKER: THE LAST SNOW.

enum GiftType {
	BLUE_WINTER_RUSH = 0,
	RED_ENDLESS_BLIZZARD = 1,
	GOLDEN_CHRISTMAS_MIRACLE = 2,
}

enum GiftRarity {
	COMMON = 0,
	RARE = 1,
	LEGENDARY = 2,
}

@export_group("Identity")
@export var gift_type: GiftType = GiftType.BLUE_WINTER_RUSH
@export var id: StringName = &"winter_rush"
@export var display_name_en: String = "Winter Rush"
@export var display_name_ru: String = "Зимний рывок"
@export var display_name_kk: String = "Қысқы серпіліс"
@export var banner_title_ru: String = "ЗИМНИЙ РЫВОК"
@export var banner_title_en: String = "WINTER RUSH"
@export var banner_title_kk: String = "ҚЫСҚЫ СЕРПІЛІС"
@export var effect_summary_ru: String = "+50% скорости"
@export var effect_summary_en: String = "+50% Movement Speed"
@export var effect_summary_kk: String = "+50% жылдамдық"
@export var rarity: GiftRarity = GiftRarity.COMMON

@export_group("Spawn & Balance")
@export var spawn_weight: float = 65.0
@export var min_wave: int = 1
@export var max_spawns_per_run: int = -1
@export var duration: float = 12.0
@export var effect_strength: float = 1.5
@export var is_instant: bool = false

@export_group("Visual Appearance")
@export var main_color: Color = Color("#3266AD")
@export var secondary_color: Color = Color("#24477C")
@export var ribbon_color: Color = Color("#DCE9F5")
@export var accent_color: Color = Color("#83C9FF")
@export var box_size: Vector3 = Vector3(0.56, 0.54, 0.56)
@export var particle_count: int = 12
@export var hud_icon_symbol: String = "❄"

@export_group("Audio Cues")
@export var pickup_sfx: StringName = &"wall_repair"


func get_rarity_name_ru() -> String:
	match rarity:
		GiftRarity.COMMON:
			return "ОБЫЧНЫЙ"
		GiftRarity.RARE:
			return "РЕДКИЙ"
		GiftRarity.LEGENDARY:
			return "ЛЕГЕНДАРНЫЙ"
	return ""


func get_rarity_name_en() -> String:
	match rarity:
		GiftRarity.COMMON:
			return "COMMON"
		GiftRarity.RARE:
			return "RARE"
		GiftRarity.LEGENDARY:
			return "LEGENDARY"
	return ""


func get_localized_display_name() -> String:
	match Loc.get_locale():
		&"en":
			return display_name_en if not display_name_en.is_empty() else display_name_ru
		&"kk":
			return display_name_kk if not display_name_kk.is_empty() else display_name_ru
		_:
			return display_name_ru


func get_localized_banner_title() -> String:
	match Loc.get_locale():
		&"en":
			return banner_title_en if not banner_title_en.is_empty() else banner_title_ru
		&"kk":
			return banner_title_kk if not banner_title_kk.is_empty() else banner_title_ru
		_:
			return banner_title_ru


func get_localized_effect_summary() -> String:
	match Loc.get_locale():
		&"en":
			return effect_summary_en if not effect_summary_en.is_empty() else effect_summary_ru
		&"kk":
			return effect_summary_kk if not effect_summary_kk.is_empty() else effect_summary_ru
		_:
			return effect_summary_ru


func get_localized_rarity_name() -> String:
	match rarity:
		GiftRarity.COMMON:
			return Loc.t(&"gift_rarity_common")
		GiftRarity.RARE:
			return Loc.t(&"gift_rarity_rare")
		GiftRarity.LEGENDARY:
			return Loc.t(&"gift_rarity_legendary")
	return ""
