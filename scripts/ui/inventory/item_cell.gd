class_name ItemCell
extends Control
## One item drawn on its own, as in the grid (rarity colours, count, found-in-raid checkmark), for lists
## outside the inventory: trader offers, quest and hideout requirements, crafts, the raid result.
## Sized to the item's footprint at `cell_size` per cell, or to `box` when set; `count` shows another
## count than the item's (a barter giving two medkits). Right-click (a long press on a touch screen)
## asks for it to be examined.

signal examine_requested(item: ItemInstance)

var item: ItemInstance:
	set(value):
		item = value
		_resize()
var cell_size := 40.0:
	set(value):
		cell_size = value
		_resize()
## A fixed size to fit the item into instead (keeps lists tidy).
var box := Vector2.ZERO:
	set(value):
		box = value
		_resize()
## The count drawn in the corner instead of the item's own (-1: the item's).
var count := -1:
	set(value):
		count = value
		queue_redraw()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	size_flags_vertical = Control.SIZE_SHRINK_CENTER


func _resize() -> void:
	if item:
		custom_minimum_size = box if box != Vector2.ZERO else Vector2(item.data.size) * cell_size
	queue_redraw()


func _draw() -> void:
	if item:
		ItemDraw.draw(self, item, Rect2(Vector2.ZERO, size).grow(-1.0), false, 1.0, count)


func _gui_input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if click and click.pressed and click.button_index == MOUSE_BUTTON_RIGHT and item:
		examine_requested.emit(item)
		accept_event()


func _make_custom_tooltip(for_text: String) -> Object:
	return ItemDraw.make_tooltip(for_text, item)


func _get_tooltip(at: Vector2) -> String:
	if item == null:
		return ""
	var lines := ItemDraw.tooltip_at(item, Rect2(Vector2.ZERO, size).grow(-1.0), at).split("\n")
	if lines.size() > 2 and lines[lines.size() - 1].begins_with("Right-click") and examine_requested.get_connections().is_empty():
		lines.remove_at(lines.size() - 1)
	return "\n".join(lines)


## A wrapping row of item chips (DESIGN.md §6.2: where rarity colours appear): each item's cell and its
## name in its rarity colour, "×2" for more than one. `entries` holds [item id, count] pairs; unknown ids
## are left out. For reward lists: quests, operations, lottery prizes.
static func chips(entries: Array) -> HFlowContainer:
	var flow := HFlowContainer.new()
	flow.name = "RewardItems"
	flow.add_theme_constant_override("h_separation", 18)
	flow.add_theme_constant_override("v_separation", 6)
	for entry: Array in entries:
		var item := ItemInstance.create(str(entry[0]), 1)
		if item == null:
			continue
		var chip := HBoxContainer.new()
		chip.add_theme_constant_override("separation", 8)
		var cell := ItemCell.new()
		cell.box = Vector2(36, 36)
		cell.item = item
		chip.add_child(cell)
		var name := Label.new()
		name.text = item.data.display_name + ("  ×%d" % int(entry[1]) if int(entry[1]) > 1 else "")
		name.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		Palette.paint_item(name, item)
		chip.add_child(name)
		flow.add_child(chip)
	return flow
