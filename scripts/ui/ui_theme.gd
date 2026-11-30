class_name UiTheme
extends RefCounted
## The one dark military theme (DESIGN.md §16.0, the style guide). `ui/theme/menu_theme.tres` is the
## project's custom theme (Project Settings > GUI > Theme > Custom), so every screen, dialog and tooltip
## gets it from the root; this palette holds the same colours for what code draws or tints itself (HUD
## bars, item cells, rows that change colour with state), so no screen builds its own colours.
## Rarity colours, their colorblind palettes and letters stay in Palette (DESIGN.md §6.2).

# Backgrounds and panels.
## Behind a full screen (its backdrop, at the screen's own opacity over the 3D scene).
const BG := Color("0c0e0b")
## A panel's fill (at PANEL_ALPHA).
const PANEL := Color("141812")
const PANEL_ALPHA := 0.94
## Rows, cards and slots inside a panel.
const PANEL_RAISED := Color("1e231b")
## Panel and row borders; BORDER_LIGHT for a hovered row.
const BORDER := Color("3a4232")
const BORDER_LIGHT := Color("5a6449")

# Accents: olive drab, khaki, amber.
## Selected tabs, positive bars, owned and built things.
const OLIVE := Color("71803f")
## Section headings and secondary highlights.
const KHAKI := Color("c9b98c")
## Focus, the primary action, the selected row, prices you pay.
const AMBER := Color("e0a33b")

# Text.
const TEXT := Color("d9d6c7")
const TEXT_BRIGHT := Color("f6f3e8")
const TEXT_DIM := Color("8f8c80")
const TEXT_DISABLED := Color("64625a")
## Outline behind text drawn over the 3D world (HUD).
const OUTLINE := Color("000000")
## White: a texture drawn as it is (an icon's modulate), never a text or panel colour.
const UNTINTED := Color("ffffff")

# States.
const GOOD := Color("8cc05a")
const WARNING := Color("e8b83e")
const DANGER := Color("d4503f")
## Neutral information that isn't a warning (water, skill toasts, the squad).
const INFO := Color("7fb2dc")

# Fonts: one display font for titles, headings, big buttons and HUD numbers; the engine's built-in
# sans for text.
const DISPLAY_FONT: FontFile = preload("res://assets/fonts/BarlowCondensed-SemiBold.woff2")

# Sizes (pixels at 100% interface size).
const SIZE_TITLE := 76
const SIZE_HEADING := 30
const SIZE_SUBHEADING := 22
const SIZE_TEXT := 18
const SIZE_SMALL := 15
const SIZE_HUD := 17


## `color` at `alpha` (a palette colour faded, the one way code makes a see-through colour).
static func fade(color: Color, alpha: float) -> Color:
	return Color(color, alpha)


## A flat panel style in the palette: `fill` at `alpha`, a 1 px `border` (none when `border` is
## transparent), `margin` pixels of padding.
static func panel_style(fill := PANEL, alpha := PANEL_ALPHA, border := BORDER, margin := 10.0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(fill, alpha)
	style.border_color = border
	if border.a > 0.0:
		style.set_border_width_all(1)
	style.set_content_margin_all(margin)
	style.anti_aliasing = false
	return style


## A bar's fill or background in `color` (no padding, so an empty bar draws nothing).
static func bar_style(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_content_margin_all(0.0)
	style.anti_aliasing = false
	return style


## Text over the 3D world (HUD): a dark outline so it reads on any floor.
static func outline(control: Control, size := 5) -> void:
	control.add_theme_color_override("font_outline_color", OUTLINE)
	control.add_theme_constant_override("outline_size", size)


## Titles and headings: the display font at `size`.
static func display(control: Control, size := SIZE_HEADING) -> void:
	control.add_theme_font_override("font", DISPLAY_FONT)
	control.add_theme_font_size_override("font_size", size)
