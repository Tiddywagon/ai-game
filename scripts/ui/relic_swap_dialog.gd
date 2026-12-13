class_name RelicSwapDialog
extends AcceptDialog
## The Relic bar is full (DESIGN.md §6.10): pick the slot the new relic takes, or LEAVE IT. Modal over the
## raid, which pauses (the window keeps keyboard and controller focus); each slot is a button with the
## relic's tile, name and what it does. A relic whose slot you can't give up (it adds a slot in use:
## RelicBar.can_swap()) is greyed out. The relic you take out lies where the new one was (RelicPickup).

const NAME := "RelicSwapDialog"

var player: Player
var pickup: RelicPickup
var buttons: Array[Button] = []
var _mouse_before := Input.MOUSE_MODE_CAPTURED


## Opens the dialog for `pickup` (the relic on the ground) and `player`'s bar, once.
static func open(who: Player, relic: RelicPickup) -> RelicSwapDialog:
	var scene := who.get_tree().current_scene
	var existing := scene.get_node_or_null(NAME) as RelicSwapDialog
	if existing:
		return existing
	var dialog := RelicSwapDialog.new()
	dialog.name = NAME
	dialog.player = who
	dialog.pickup = relic
	scene.add_child(dialog)
	dialog._show()
	return dialog


func _show() -> void:
	title = "Relic bar full"
	exclusive = true
	process_mode = Node.PROCESS_MODE_ALWAYS
	ok_button_text = "LEAVE IT"
	min_size = Vector2i(640, 0)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	add_child(box)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	header.add_child(RelicIcon.new(pickup.relic_id, 56.0))
	var text := Label.new()
	text.text = "Take %s?\n%s\nPick the relic it replaces: that one stays here." % [RelicTable.name_of(pickup.relic_id),
		str(RelicTable.get_relic(pickup.relic_id).get("text", ""))]
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.custom_minimum_size.x = 520
	header.add_child(text)
	box.add_child(header)
	var grid := GridContainer.new()
	grid.name = "Slots"
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 6)
	box.add_child(grid)
	for index in player.relics.ids.size():
		var id := player.relics.ids[index]
		var button := Button.new()
		button.name = "Slot%d" % index
		button.text = RelicTable.name_of(id)
		button.icon = null
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.custom_minimum_size = Vector2(300, 52)
		button.tooltip_text = RelicTable.tooltip(id)
		button.disabled = not player.relics.can_swap(index, pickup.relic_id)
		var tile := RelicIcon.new(id, 40.0)
		tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tile.position = Vector2(6, 6)
		button.add_child(tile)
		button.text = "        " + button.text
		button.pressed.connect(choose.bind(index))
		grid.add_child(button)
		buttons.append(button)
	_mouse_before = Input.mouse_mode
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	confirmed.connect(close)
	canceled.connect(close)
	popup_centered()
	for button in buttons:
		if not button.disabled:
			button.grab_focus()
			break


## The new relic takes slot `index` (the old one stays on the ground) and the dialog closes.
func choose(index: int) -> bool:
	var done := is_instance_valid(pickup) and pickup.swap_into(player, index)
	close()
	return done


func close() -> void:
	if is_queued_for_deletion():
		return
	get_tree().paused = false
	Input.mouse_mode = _mouse_before
	hide()
	queue_free()
