extends "res://tests/test_base.gd"
## UI polish (E18, DESIGN.md §16.0, §6.2, §13, §17): the one theme and its palette (the project theme,
## its colours and fonts, no UI script or scene building its own colours), the rarity colour function,
## the compass's heading and markers, and every settings option applying, saving and loading.

const UI_THEME := "res://scripts/ui/ui_theme.gd"
const PALETTE := "res://scripts/ui/palette.gd"
## UI scripts whose colours are pictures, not the interface's look: placeholder item icons, 3D models
## of figures and skins, the maps, the body silhouette's health scale, the reticle (its colour is a
## setting), sound markers and the gun charts. The palettes themselves live in ui_theme.gd and
## palette.gd. Elsewhere a picture's line is marked "# art" (the scratch card, the slot machine's reels
## and lights, the Collectors Shelf's wood and lamps).
const ART_SCRIPTS := ["ui_theme.gd", "palette.gd", "item_icons.gd", "skin_look.gd", "skin_swatch.gd", "skin_model.gd", "figure_model.gd",
	"slot_sounds.gd", "hideout_map.gd", "map_overlay.gd", "body_silhouette.gd", "reticle.gd",
	"sound_markers.gd", "recoil_pattern_view.gd", "spread_circle_view.gd", "stim_icons.gd", "cover_icon.gd", "met_mark.gd", "ammo_chart.gd"]


func run() -> void:
	_theme()
	_literals()
	_compass()
	_rarity()
	await _settings()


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


## No UI script builds its own colours, fonts or style colours (only the art in ART_SCRIPTS and lines
## marked "# art", the 3D shelf's wood and lamps), and every colour a UI scene sets is a palette colour.
func _literals() -> void:
	section("Colours from the palette")
	var literal := RegEx.create_from_string("Color\\(\\s*[-0-9.\"]|Color8\\(|Color\\.(?!TRANSPARENT\\b)[A-Z_]{3,}|Color\\.(html|from_)")
	var font := RegEx.create_from_string("\\.(ttf|otf|woff2?)\"|SystemFont|FontFile\\.new")
	var scripts := _files("res://scripts/ui", ".gd")
	var found: Array[String] = []
	var fonts: Array[String] = []
	for path in scripts:
		var lines := FileAccess.get_file_as_string(path).split("\n")
		for i in lines.size():
			if path.get_file() not in ART_SCRIPTS and not lines[i].contains("# art") and literal.search(lines[i]):
				found.append("%s:%d" % [path.get_file(), i + 1])
			if path.get_file() != "ui_theme.gd" and font.search(lines[i]):
				fonts.append("%s:%d" % [path.get_file(), i + 1])
	check(scripts.size() > 50 and found.is_empty(), "no UI script outside the art list builds a colour literal (%d scripts)%s" % [scripts.size(),
		"" if found.is_empty() else ": " + ", ".join(found.slice(0, 12))])
	check(fonts.is_empty(), "no UI script loads a font of its own%s" % ("" if fonts.is_empty() else ": " + ", ".join(fonts)))
	var palette: GDScript = load(UI_THEME)
	var allowed: Array[Color] = [Color.BLACK, Color.WHITE]
	for name: String in palette.get_script_constant_map():
		if palette.get_script_constant_map()[name] is Color:
			allowed.append(palette.get_script_constant_map()[name])
	var colour := RegEx.create_from_string("(?<![A-Za-z])Color\\(([-0-9.e]+), ([-0-9.e]+), ([-0-9.e]+)")
	var off: Array[String] = []
	var themed: Array[String] = []
	for path in _files("res://ui", ".tscn"):
		var text := FileAccess.get_file_as_string(path)
		for match in colour.search_all(text):
			var rgb := Color(float(match.get_string(1)), float(match.get_string(2)), float(match.get_string(3)))
			if not allowed.any(func(each: Color) -> bool: return absf(each.r - rgb.r) + absf(each.g - rgb.g) + absf(each.b - rgb.b) < 0.003):
				off.append("%s %s" % [path.get_file(), match.get_string()])
		if text.contains("\ntheme = "):
			themed.append(path.get_file())
	check(off.is_empty(), "every colour the UI scenes set is a palette colour, black or white%s" % ("" if off.is_empty() else ": " + ", ".join(off.slice(0, 8))))
	check(themed.is_empty(), "no scene swaps in another theme%s" % ("" if themed.is_empty() else ": " + ", ".join(themed)))


## Every file under `dir` (recursively) ending in `suffix`.
func _files(dir: String, suffix: String) -> Array[String]:
	var found: Array[String] = []
	for file in DirAccess.get_files_at(dir):
		if file.ends_with(suffix):
			found.append(dir.path_join(file))
	for sub in DirAccess.get_directories_at(dir):
		found.append_array(_files(dir.path_join(sub), suffix))
	return found


## The one rarity function (DESIGN.md §6.2): instance, data and number agree; names are lifted from the
## colour; the colorblind palette applies; paint_item() colours every state and marks the rarity.
func _rarity() -> void:
	section("Rarity colours")
	var palette: GDScript = load(PALETTE)
	var settings := root.get_node("Settings")
	var ledx: RefCounted = item("ledx") if db.has_item("ledx") else item("bandage")
	var rarity: int = ledx.data.rarity
	check(palette.item_rarity(ledx) == rarity and palette.item_rarity(ledx.data) == rarity and palette.item_rarity(rarity) == rarity,
		"an item, its data and its rarity number give the same rarity")
	check(palette.item_color(ledx) == palette.rarity_color(rarity) and palette.item_name_color(ledx) == palette.rarity_color(rarity).lightened(palette.NAME_LIFT)
		and palette.item_letter(ledx) == palette.RARITY_SHORT[rarity], "its colour, name colour and letter")
	var normal: Color = palette.item_color(ledx)
	settings.values.interface.colorblind_mode = "tritanopia"
	check(palette.item_color(ledx) == palette.RARITY_COLORS.tritanopia[rarity] and palette.item_color(ledx) != normal, "the colorblind palette applies")
	settings.values.interface.colorblind_mode = "none"
	var button := Button.new()
	palette.paint_item(button, ledx, true)
	check(button.get_meta(&"rarity") == rarity and button.get_theme_color("font_hover_color") == button.get_theme_color("font_color")
		and is_equal_approx(button.get_theme_color("font_color").a, palette.DIMMED_ALPHA), "paint_item() colours every state, dimmed at half strength, and marks it")
	button.free()
	var tip: Control = load("res://scripts/ui/inventory/item_draw.gd").make_tooltip(load("res://scripts/ui/inventory/item_draw.gd").tooltip(ledx), ledx)
	var name := tip.find_child("TooltipName", true, false) as Label if tip else null
	check(name != null and name.get_theme_color("font_color") == palette.item_name_color(ledx) and name.text.begins_with(ledx.data.display_name),
		"an item's tooltip names it in its rarity colour")
	if tip:
		tip.free()


## Every option in Settings.SCHEMA changed, applied, saved and read back from settings.cfg as after a
## restart (key and controller bindings too); what each applies to where it can be seen headless.
func _settings() -> void:
	section("Settings apply, save and load")
	var settings := root.get_node("Settings")
	var start: Dictionary = settings.values.duplicate(true)
	var changed: Dictionary = settings.defaults()
	var touched: Array[String] = []
	for tab: String in settings.SCHEMA:
		for entry: Dictionary in settings.SCHEMA[tab]:
			if not entry.has("default"):
				continue
			var value: Variant = entry.default
			match entry.type:
				"toggle":
					value = not entry.default
				"slider":
					value = entry.max if not is_equal_approx(entry.default, entry.max) else entry.min
				"choice":
					var options: Array = settings.choices(tab, entry.key).map(func(option: Array) -> Variant: return option[0]).filter(func(option: Variant) -> bool:
						return typeof(option) == typeof(entry.default) and option != entry.default)
					if not options.is_empty():
						value = options[-1]
			if value != entry.default:
				changed[tab][entry.key] = value
				touched.append("%s.%s" % [tab, entry.key])
	changed.keybinds["reload"] = "key:%d" % KEY_K
	changed.padbinds["reload"] = "joy:%d" % JOY_BUTTON_Y
	settings.apply(changed)
	settings.save_settings()
	var loaded: Dictionary = settings.load_settings()
	var lost: Array[String] = []
	for tab: String in settings.SCHEMA:
		for key: String in changed[tab]:
			if str(loaded[tab][key]) != str(changed[tab][key]):
				lost.append("%s.%s" % [tab, key])
	check(touched.size() >= 60 and lost.is_empty(), "%d options changed, saved and read back as after a restart%s" % [touched.size(),
		"" if lost.is_empty() else ": lost " + ", ".join(lost)])
	check(loaded.keybinds.get("reload") == changed.keybinds.reload and loaded.padbinds.get("reload") == changed.padbinds.reload,
		"a key binding and a controller binding survive too")
	var g: Dictionary = changed.graphics
	check(Engine.max_fps == int(g.fps_limit) and is_equal_approx(root.scaling_3d_scale, g.render_scale), "graphics: the FPS limit and render scale apply")
	var bus_ok := true
	for key: String in settings.BUS_FOR_SLIDER:
		var bus := AudioServer.get_bus_index(settings.BUS_FOR_SLIDER[key])
		if bus >= 0 and not is_equal_approx(AudioServer.get_bus_volume_db(bus), linear_to_db(maxf(changed.audio[key], 0.0001))):
			bus_ok = false
	check(bus_ok, "audio: every volume slider sets its bus")
	check(InputMap.action_get_events("reload").any(func(event: InputEvent) -> bool: return event is InputEventKey and event.physical_keycode == KEY_K),
		"controls: the remapped key is on the action")
	check(is_equal_approx(InputMap.action_get_deadzone("move_forward"), changed.controls.controller_dead_zone), "controls: the stick dead zone applies")
	check(settings.camera_shake_scale() == 0.0 and settings.is_toggle("sprint_mode") and not root.get_node("CombatFx").hit_stop_allowed(),
		"accessibility: no screen shake, press instead of hold, no hit-stop")
	check(settings.format_distance(10.0).contains("ft"), "gameplay: imperial units (%s)" % settings.format_distance(10.0))
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	var camera := Camera3D.new()
	root.add_child(world)
	root.add_child(camera)
	check(world.environment.ssao_enabled == g.ambient_occlusion and world.environment.glow_enabled == g.bloom
		and is_equal_approx(camera.far, settings.VIEW_DISTANCE[g.view_distance]), "graphics: ambient occlusion, bloom and view distance reach the scene")
	world.free()
	camera.free()
	settings.apply(start)
	settings.save_settings()
