class_name RelicBarView
extends PanelContainer
## The Relic bar on screen (DESIGN.md §6.10, §13.9): one tile per slot (RelicIcon; an empty slot is a
## faint outline), "RELICS 2 / 6" over them, and a gold chip per active synergy (★ and its name; dimmed
## while its bonus doesn't apply because its gun isn't in hand). The HUD shows it above the weapon panel
## in the bottom right corner; the raid inventory shows it too (hover a tile: the hover highlight).
## Redrawn when the bar changes (RelicBar.changed).

## Tiles a row holds before it wraps (a 7th to 9th slot starts a second row).
const PER_ROW := 6

var bar: RelicBar
var tile_size := 34.0
## The hover highlight (DESIGN.md §6.10): the synergy needs lit; the relics meeting one are ringed in gold.
var synergy_needs: Array = []:
	set(value):
		synergy_needs = value
		for tile in _tiles:
			tile.highlight = tile.relic_id != "" and SynergyTable.lights_relic(tile.relic_id, synergy_needs)
var _title: Label
var _slots: GridContainer
var _synergies: HFlowContainer
var _tiles: Array[RelicIcon] = []


func _init(tile := 34.0) -> void:
	name = "RelicBar"
	tile_size = tile
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(UiTheme.BG, 0.55)
	style.set_content_margin_all(6.0)
	style.set_corner_radius_all(3)
	add_theme_stylebox_override("panel", style)
	var rows := VBoxContainer.new()
	rows.name = "Rows"
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_theme_constant_override("separation", 3)
	add_child(rows)
	_title = Label.new()
	_title.name = "Title"
	_title.add_theme_font_size_override("font_size", 12)
	_title.add_theme_color_override("font_color", Color(UiTheme.TEXT, 0.7))
	rows.add_child(_title)
	_slots = GridContainer.new()
	_slots.name = "Slots"
	_slots.columns = PER_ROW
	_slots.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_slots.add_theme_constant_override("h_separation", 4)
	_slots.add_theme_constant_override("v_separation", 4)
	rows.add_child(_slots)
	_synergies = HFlowContainer.new()
	_synergies.name = "Synergies"
	_synergies.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_synergies.add_theme_constant_override("h_separation", 4)
	_synergies.add_theme_constant_override("v_separation", 2)
	_synergies.custom_minimum_size.x = PER_ROW * (tile_size + 4.0) - 4.0
	rows.add_child(_synergies)


## Shows `relic_bar` (and follows it).
func show_bar(relic_bar: RelicBar) -> void:
	if bar and bar.changed.is_connected(refresh):
		bar.changed.disconnect(refresh)
	bar = relic_bar
	if bar:
		bar.changed.connect(refresh)
	refresh()


func refresh() -> void:
	for child in _slots.get_children():
		child.queue_free()
	for child in _synergies.get_children():
		child.queue_free()
	_tiles.clear()
	if bar == null:
		return
	var capacity := bar.capacity()
	_title.text = "RELICS  %d / %d" % [bar.ids.size(), capacity]
	var in_synergy := {}
	for id in bar.active:
		for need: Dictionary in PmcAi.dict(SynergyTable.get_synergy(id)).get("parsed", []):
			if str(need.kind) == "relic":
				in_synergy[str(need.id)] = true
	for i in maxi(capacity, bar.ids.size()):
		var id := bar.ids[i] if i < bar.ids.size() else ""
		var tile := RelicIcon.new(id, tile_size)
		tile.name = "Slot%d" % i
		tile.synergy = in_synergy.has(id)
		tile.highlight = id != "" and SynergyTable.lights_relic(id, synergy_needs)
		tile.mouse_filter = mouse_filter
		_slots.add_child(tile)
		_tiles.append(tile)
	for id in bar.active:
		_synergies.add_child(_chip(id, id in bar.applying()))
	_synergies.visible = not bar.active.is_empty()


## The slot tiles, in order.
func tiles() -> Array[RelicIcon]:
	return _tiles


## The synergy chips (one per active synergy).
func chips() -> Array[Node]:
	return _synergies.get_children().filter(func(child: Node) -> bool: return not child.is_queued_for_deletion())


## The relic under the pointer ("" if none).
func hovered_relic() -> String:
	var at := get_global_mouse_position()
	for tile in _tiles:
		if tile.relic_id != "" and tile.get_global_rect().has_point(at):
			return tile.relic_id
	return ""


## The tile under `at` (this view's local position), or null.
func tile_at(at: Vector2) -> RelicIcon:
	for tile in _tiles:
		if tile.get_global_rect().has_point(get_global_transform() * at):
			return tile
	return null


func _chip(id: String, applies: bool) -> Control:
	var chip := PanelContainer.new()
	chip.name = "Synergy_" + id
	chip.tooltip_text = "%s\n%s%s" % [SynergyTable.name_of(id), SynergyTable.get_synergy(id).get("text", ""),
		"" if applies else "\n(its gun isn't in hand)"]
	chip.mouse_filter = mouse_filter
	var style := StyleBoxFlat.new()
	style.bg_color = Color(RelicLook.SYNERGY_COLOR.darkened(0.84), 0.9)
	style.border_color = RelicLook.SYNERGY_COLOR
	style.set_border_width_all(1)
	style.set_corner_radius_all(3)
	style.content_margin_left = 5.0
	style.content_margin_right = 5.0
	chip.add_theme_stylebox_override("panel", style)
	var label := Label.new()
	label.text = "★ " + SynergyTable.name_of(id).to_upper()
	label.add_theme_font_size_override("font_size", 11)
	label.add_theme_color_override("font_color", RelicLook.SYNERGY_COLOR)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.add_child(label)
	chip.modulate.a = 1.0 if applies else 0.5
	return chip
