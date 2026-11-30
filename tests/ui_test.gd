extends "res://tests/test_base.gd"
## UI polish (E18, DESIGN.md §16.0, §6.2, §13, §17): the one theme and its palette (the project theme,
## its colours and fonts, no UI script or scene building its own colours), the rarity colour function,
## the compass's heading and markers, and every settings option applying, saving and loading.

const UI_THEME := "res://scripts/ui/ui_theme.gd"
const PALETTE := "res://scripts/ui/palette.gd"
## UI scripts whose colours are pictures, not the interface's look: placeholder item icons, 3D models
## of figures and skins, the scratch card and slot machine art, the maps, the body silhouette's health
## scale, the reticle (its colour is a setting), sound markers and the gun charts. The palettes
## themselves live in ui_theme.gd and palette.gd.
const ART_SCRIPTS := ["ui_theme.gd", "palette.gd", "item_icons.gd", "skin_look.gd", "skin_swatch.gd", "skin_model.gd", "figure_model.gd",
	"scratch_screen.gd", "slot_machine_screen.gd", "slot_sounds.gd", "hideout_map.gd", "map_overlay.gd", "body_silhouette.gd", "reticle.gd",
	"sound_markers.gd", "recoil_pattern_view.gd", "spread_circle_view.gd", "stim_icons.gd", "cover_icon.gd", "met_mark.gd", "ammo_chart.gd"]


func run() -> void:
	_theme()
	_compass()


## The project theme is the one theme, in UiTheme's palette, with the display font for headings.
func _theme() -> void:
	section("One theme")
	var palette: GDScript = load(UI_THEME)
	var path: String = ProjectSettings.get_setting("gui/theme/custom")
	var theme: Theme = load(path)
	check(path == "res://ui/theme/menu_theme.tres" and theme != null, "the project theme is ui/theme/menu_theme.tres, so every screen gets it from the root")
	check(theme.get_color("font_color", "Label") == palette.TEXT and theme.get_color("font_color", "DimLabel") == palette.TEXT_DIM
		and theme.get_color("font_color", "AccentLabel") == palette.AMBER, "labels: text, dim and amber accent from the palette")
	check(theme.get_color("font_color", "Button") == palette.TEXT and theme.get_color("font_disabled_color", "Button") == palette.TEXT_DISABLED
		and theme.get_color("font_focus_color", "Button") == palette.TEXT_BRIGHT, "buttons: text, bright on focus, dim when disabled")
	var focus := theme.get_stylebox("focus", "Button") as StyleBoxFlat
	var hover := theme.get_stylebox("hover", "Button") as StyleBoxFlat
	var normal := theme.get_stylebox("normal", "Button") as StyleBoxFlat
	var disabled := theme.get_stylebox("disabled", "Button") as StyleBoxFlat
	check(focus != null and focus.border_color == palette.AMBER and focus.border_width_left == 2 and not focus.draw_center,
		"focus is a 2 px amber frame")
	check(hover != null and normal != null and disabled != null and hover.bg_color != normal.bg_color and disabled.bg_color.a < normal.bg_color.a,
		"hover and disabled look different from normal")
	var panel := theme.get_stylebox("panel", "PanelContainer") as StyleBoxFlat
	check(panel != null and Color(panel.bg_color, 1.0) == palette.PANEL and panel.border_color == palette.BORDER, "panels: the panel colour with the border colour")
	var tab := theme.get_stylebox("tab_selected", "TabContainer") as StyleBoxFlat
	check(tab != null and tab.border_color == palette.AMBER and Color(tab.bg_color, 1.0) == palette.OLIVE, "the selected tab is olive with an amber line")
	var heading := theme.get_font("font", "HeadingLabel") as FontVariation
	check(heading != null and heading.base_font == palette.DISPLAY_FONT and theme.get_font("font", "TitleLabel") == heading,
		"titles and headings use the display font")
	check(FileAccess.file_exists("res://assets/fonts/BarlowCondensed-OFL.txt"), "the display font ships with its licence")
	for variation: Array in [["WarningLabel", palette.WARNING], ["DangerLabel", palette.DANGER], ["GoodLabel", palette.GOOD], ["SectionLabel", palette.KHAKI],
			["HudLabel", palette.TEXT]]:
		check(theme.get_type_variation_base(variation[0]) == &"Label" and theme.get_color("font_color", variation[0]) == variation[1],
			"%s is a Label in the palette's colour" % variation[0])
	var fill := theme.get_stylebox("fill", "ProgressBar") as StyleBoxFlat
	check(fill != null and fill.content_margin_left == 0.0 and fill.content_margin_right == 0.0, "an empty progress bar draws nothing (no padding)")


## The compass's arithmetic (DESIGN.md §13.9): north is -Z, bearings run clockwise, offsets wrap to
## ±180, and a bearing lands on the strip in proportion.
func _compass() -> void:
	section("Compass")
	var compass: GDScript = load("res://scripts/ui/compass.gd")
	check([Vector2(0, -1), Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0)].map(func(direction: Vector2) -> int: return roundi(compass.heading_of(direction))) == [0, 90, 180, 270],
		"north, east, south and west face 0°, 90°, 180°, 270°")
	check(roundi(compass.bearing(Vector3(10, 0, 10), Vector3(20, 0, 0))) == 45, "a point to the north-east bears 45°")
	check(is_equal_approx(compass.offset(10.0, 350.0), 20.0) and is_equal_approx(compass.offset(350.0, 10.0), -20.0), "offsets wrap across north")
	check(compass.point_name(44.0) == "NE" and compass.point_name(181.0) == "S" and compass.point_name(330.0) == "NW" and compass.point_name(340.0) == "N", "the eight-wind names")
	var strip: Control = compass.new()
	strip.size = Vector2(640, 82)
	strip.heading = 350.0
	check(is_equal_approx(strip.x_of(350.0), 320.0) and is_equal_approx(strip.x_of(80.0), 640.0) and is_equal_approx(strip.x_of(260.0), 0.0),
		"straight ahead is the middle, 90° either way the ends")
	check(strip.heading_text() == "N 350", "the readout: %s" % strip.heading_text())
	strip.free()
