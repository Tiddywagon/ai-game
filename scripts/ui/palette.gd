class_name Palette
extends RefCounted
## Colours that depend on settings (DESIGN.md §6.2, §17): rarity colours switch to a distinct palette
## in each colorblind mode. Rarity names are shown next to colours too, so colour is never the only cue.

const RARITY_NAMES := ["Common", "Uncommon", "Rare", "Ultra Rare", "Epic", "Legendary"]
const RARITY_SHORT := ["C", "U", "R", "UR", "E", "L"]
## How much an item's name is lightened from its rarity colour.
const NAME_LIFT := 0.15
## A dimmed item name's opacity.
const DIMMED_ALPHA := 0.5
## Indexed by ItemData.Rarity.
const RARITY_COLORS := {
	"none": [Color("9a9a96"), Color("5fae5a"), Color("4a8fd8"), Color("9b59d0"), Color("e08a2e"), Color("e8c23a")],
	# Red-green safe (Okabe-Ito): blue/orange/yellow and brightness carry the difference.
	"protanopia": [Color("9a9a96"), Color("56b4e9"), Color("0072b2"), Color("cc79a7"), Color("e69f00"), Color("f0e442")],
	"deuteranopia": [Color("9a9a96"), Color("56b4e9"), Color("0072b2"), Color("cc79a7"), Color("e69f00"), Color("f0e442")],
	# Blue-yellow safe: teal, red and pink stay apart.
	"tritanopia": [Color("9a9a96"), Color("00a99d"), Color("3f6fd8"), Color("d94f8a"), Color("e0532e"), Color("f4f4f4")],
}


static func rarity_color(rarity: int) -> Color:
	var mode: String = Settings.get_value("interface", "colorblind_mode")
	return RARITY_COLORS.get(mode, RARITY_COLORS.none)[clampi(rarity, 0, 5)]


## The one rarity function every item view uses (DESIGN.md §6.2, "Where rarity colours appear"):
## `item` is an ItemInstance, an ItemData or a rarity number. Returns its rarity (0-5).
static func item_rarity(item: Variant) -> int:
	if item is ItemInstance:
		return clampi((item as ItemInstance).data.rarity, 0, 5)
	if item is ItemData:
		return clampi((item as ItemData).rarity, 0, 5)
	return clampi(int(item), 0, 5)


## An item's rarity colour in the current colorblind palette (cells, borders, swatches).
static func item_color(item: Variant) -> Color:
	return rarity_color(item_rarity(item))


## An item's name colour: its rarity colour lifted a little, so a name reads on the dark panels.
static func item_name_color(item: Variant) -> Color:
	return item_color(item).lightened(NAME_LIFT)


## An item's rarity letter (C, U, R, UR, E, L), shown next to the colour so colour is never the only cue.
static func item_letter(item: Variant) -> String:
	return RARITY_SHORT[item_rarity(item)]


## Paints a label or button that names an item in the item's rarity colour (every state of a button), and
## marks it with the rarity (meta "rarity"), which is how the UI suite finds item views. `dimmed` (sold
## out, can't be sold, already insured) keeps the colour at half strength.
static func paint_item(control: Control, item: Variant, dimmed := false) -> void:
	var color := Color(item_name_color(item), DIMMED_ALPHA if dimmed else 1.0)
	for state: String in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color", "default_color"]:
		control.add_theme_color_override(state, color)
	control.set_meta(&"rarity", item_rarity(item))


## How well a round does against an armor class (0-1 chance to penetrate), from good to bad, in the
## current colorblind palette. Ammo charts also show the chance as how full each square is, so colour
## is never the only cue.
const EFFECTIVENESS_COLORS := {
	"none": [Color("4fb35a"), Color("a6c84a"), Color("e3b236"), Color("e07a2e"), Color("c8443a")],
	"protanopia": [Color("0072b2"), Color("56b4e9"), Color("f0e442"), Color("e69f00"), Color("d55e00")],
	"deuteranopia": [Color("0072b2"), Color("56b4e9"), Color("f0e442"), Color("e69f00"), Color("d55e00")],
	"tritanopia": [Color("00a99d"), Color("7fd4c8"), Color("f4f4f4"), Color("e88aa8"), Color("e0532e")],
}
## Chance thresholds for the colours above (at least 80%, 50%, 20%, above 0, none).
const EFFECTIVENESS_STEPS := [0.8, 0.5, 0.2, 0.0001]


static func effectiveness_color(chance: float) -> Color:
	var mode: String = Settings.get_value("interface", "colorblind_mode")
	var colors: Array = EFFECTIVENESS_COLORS.get(mode, EFFECTIVENESS_COLORS.none)
	for i in EFFECTIVENESS_STEPS.size():
		if chance >= EFFECTIVENESS_STEPS[i]:
			return colors[i]
	return colors[-1]
