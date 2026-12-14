class_name SynergyCodexScreen
extends MenuScreen
## The Synergy Codex (DESIGN.md §6.10, §16.2): every synergy (SynergyTable) on a list beside
## the one picked, by name. A synergy you've found (RelicRecords: the first time you held every piece of it in a
## raid that counts) shows in full: its name, its pieces (relic tiles and gun names), what it does and its
## bonus lines. One not found yet is "???" with its hint and how many pieces it takes. Opened from
## CHARACTER (CODEX) beside COLLECTION. Hovering a list entry takes the focus, as on the menus; the arrows,
## the d-pad and the stick walk the list, Esc / B closes it.

const FOUND := RelicLook.SYNERGY_COLOR
const HIDDEN := UiTheme.TEXT_DIM

## The synergy the detail panel shows.
var picked := ""

var _list: VBoxContainer
var _detail: VBoxContainer
var _progress: Label
var _buttons := {}


func _ready() -> void:
	name = "SynergyCodexScreen"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(UiTheme.BG, 0.9)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var margin := MarginContainer.new()
	margin.name = "Margin"
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 56)
	margin.add_theme_constant_override("margin_top", 40)
	margin.add_theme_constant_override("margin_bottom", 32)
	add_child(margin)
	InputHub.pad_to_safe_area(margin)
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 14)
	margin.add_child(layout)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 18)
	layout.add_child(header)
	var title := Label.new()
	title.text = "SYNERGY CODEX"
	title.theme_type_variation = &"HeadingLabel"
	header.add_child(title)
	_progress = Label.new()
	_progress.name = "Progress"
	_progress.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(_progress)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	var back := Button.new()
	back.name = "BackButton"
	back.text = "BACK"
	back.custom_minimum_size = Vector2(160, 48)
	back.pressed.connect(close)
	header.add_child(back)
	var note := Label.new()
	note.text = "A synergy is found the first time you hold every piece of it in a raid: the relics in your Relic bar, the guns in your weapon slots. Hover a gun or a relic in the stash or the raid inventory to light up what it pairs with."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_color_override("font_color", HIDDEN)
	layout.add_child(note)
	var columns := HBoxContainer.new()
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override("separation", 24)
	layout.add_child(columns)
	var scroll := ScrollContainer.new()
	scroll.name = "ListScroll"
	scroll.custom_minimum_size.x = 460
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	columns.add_child(scroll)
	_list = VBoxContainer.new()
	_list.name = "List"
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 4)
	scroll.add_child(_list)
	var panel := PanelContainer.new()
	panel.name = "Detail"
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(panel)
	var pad := MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 24)
	panel.add_child(pad)
	_detail = VBoxContainer.new()
	_detail.add_theme_constant_override("separation", 14)
	pad.add_child(_detail)
	_fill_list()
	# It opens on the first synergy you've found (the first of all if none yet).
	var start := ""
	for synergy in SynergyTable.all():
		if start == "" or (RelicRecords.is_found(str(synergy.id)) and not RelicRecords.is_found(start)):
			start = str(synergy.id)
	if start != "":
		show_synergy(start)


## "12 / 78 found".
static func progress_text() -> String:
	return "%d / %d found" % [RelicRecords.found_count(), SynergyTable.all().size()]


## A list entry's text: "★ Wildfire" once found, else "???".
static func entry_text(id: String) -> String:
	return "★  " + SynergyTable.name_of(id) if RelicRecords.is_found(id) else "???"


func _fill_list() -> void:
	_progress.text = progress_text()
	var group := ButtonGroup.new()
	for synergy in SynergyTable.all():
		var id := str(synergy.id)
		var button := Button.new()
		button.name = "Entry_" + id
		button.text = entry_text(id)
		button.toggle_mode = true
		button.button_group = group
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.custom_minimum_size = Vector2(0, 44)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.add_theme_color_override("font_color", FOUND if RelicRecords.is_found(id) else HIDDEN)
		button.focus_entered.connect(show_synergy.bind(id))
		button.mouse_entered.connect(func() -> void: button.grab_focus())
		_list.add_child(button)
		_buttons[id] = button


## The detail panel on synergy `id`.
func show_synergy(id: String) -> void:
	picked = id
	if _buttons.has(id):
		var button := _buttons[id] as Button
		button.set_pressed_no_signal(true)
		if not button.has_focus():  # The list follows (focus scrolls it there; focus_entered comes back here once).
			button.grab_focus.call_deferred()
	for child in _detail.get_children():
		_detail.remove_child(child)
		child.queue_free()
	var synergy := SynergyTable.get_synergy(id)
	var found := RelicRecords.is_found(id)
	var needs: Array = synergy.get("parsed", [])
	var title := Label.new()
	title.name = "Name"
	title.text = SynergyTable.name_of(id) if found else "???"
	title.theme_type_variation = &"HeadingLabel"
	title.add_theme_color_override("font_color", FOUND if found else HIDDEN)
	_detail.add_child(title)
	if not found:
		_detail.add_child(_text("Hint", "Hint: " + str(synergy.get("hint", "")), UiTheme.TEXT))
		_detail.add_child(_text("Pieces", "It takes %d pieces. Hold them all in a raid to find it." % needs.size(), HIDDEN))
		return
	var pieces := HFlowContainer.new()
	pieces.name = "Pieces"
	pieces.add_theme_constant_override("h_separation", 16)
	pieces.add_theme_constant_override("v_separation", 8)
	_detail.add_child(pieces)
	for need: Dictionary in needs:
		var chip := HBoxContainer.new()
		chip.add_theme_constant_override("separation", 8)
		if str(need.kind) == "relic":
			chip.add_child(RelicIcon.new(str(need.id), 44.0))
		var label := Label.new()
		label.text = SynergyTable.need_text(need)
		label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		chip.add_child(label)
		pieces.add_child(chip)
	_detail.add_child(_text("Text", str(synergy.get("text", "")), UiTheme.TEXT_BRIGHT))
	for line in SynergyTable.bonus_lines(id):
		_detail.add_child(_text("Bonus", "•  " + line, FOUND))
	_detail.add_child(_text("Applies", "Applies while every piece is held%s." % (", with one of its guns in hand" if _needs_gun(needs) else ""), HIDDEN))


static func _needs_gun(needs: Array) -> bool:
	return needs.any(func(need: Dictionary) -> bool: return str(need.kind) != "relic")


func _text(id: String, text: String, color: Color) -> Label:
	var label := Label.new()
	label.name = id
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", color)
	return label
