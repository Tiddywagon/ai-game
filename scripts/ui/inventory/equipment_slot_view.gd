class_name EquipmentSlotView
extends Control
## One equipment slot on screen (DESIGN.md §7): the item in it, or the slot's name when empty. Drop an
## item that belongs there to equip it (the slot lights up green, or red if it doesn't fit there), on a
## filled slot too: the two swap (InventoryDrag.drop_swap(): the old one goes where the new one came
## from, or to the stash); drag it out to unequip. Dropping something on an equipped rig or backpack puts it inside, and (out of
## raid) a weapon part on an equipped gun fits it to a free slot. Right-click examines; double-click
## opens a rig, backpack or container; Ctrl-click quick-moves it to the stash.

signal examine_requested(item: ItemInstance)
signal open_requested(item: ItemInstance)
signal quick_move_requested(item: ItemInstance)

const OK_COLOR := Color(UiTheme.GOOD, 0.35)
const BAD_COLOR := Color(UiTheme.DANGER, 0.35)
const COMBINE_COLOR := Color(UiTheme.WARNING, 0.45)

var inventory: Inventory
var slot := ""
var title := ""

## 1 = would equip, 2 = would go inside, -1 = can't, 0 = not dragging over.
## The hover highlight (DESIGN.md §6.10; InventoryGridView.synergy_needs): the gun here is ringed if it
## meets one of these needs.
var synergy_needs: Array = []:
	set(value):
		if value != synergy_needs:
			synergy_needs = value
			queue_redraw()
var _hover := 0


func setup(owner: Inventory, slot_id: String, slot_name: String, cells: Vector2i) -> void:
	inventory = owner
	slot = slot_id
	title = slot_name
	custom_minimum_size = Vector2(cells) * InventoryGridView.CELL
	size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	mouse_filter = Control.MOUSE_FILTER_STOP
	inventory.changed.connect(queue_redraw)


func item() -> ItemInstance:
	return inventory.equipment.get(slot)


func _get_drag_data(_at: Vector2) -> Variant:
	if item() == null:
		return null
	var drag := InventoryDrag.new(item(), null, slot, inventory, false)
	set_drag_preview(InventoryDragPreview.create(drag))
	queue_redraw()
	return drag


func _can_drop_data(_at: Vector2, data: Variant) -> bool:
	if not data is InventoryDrag:
		return false
	var drag: InventoryDrag = data
	if drag.can_equip(inventory, slot) or drag.can_swap(inventory, slot):
		_hover = 1
	elif item() and (drag.can_insert(item()) or drag.install_path(item()) != "" or drag.can_load(item())):
		_hover = 2
	else:
		_hover = -1
	queue_redraw()
	return _hover > 0


func _drop_data(_at: Vector2, data: Variant) -> void:
	var drag: InventoryDrag = data
	if not drag.drop_on_slot(inventory, slot) and not drag.drop_swap(inventory, slot) and item() and not drag.insert(item()) \
			and not drag.install(item()):
		drag.load_into(item())
	_hover = 0
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAG_END or what == NOTIFICATION_MOUSE_EXIT:
		_hover = 0
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if click == null or not click.pressed or item() == null:
		return
	if click.button_index == MOUSE_BUTTON_RIGHT:
		examine_requested.emit(item())
		accept_event()
	elif click.button_index == MOUSE_BUTTON_LEFT and click.ctrl_pressed:
		quick_move_requested.emit(item())
		accept_event()
	elif click.button_index == MOUSE_BUTTON_LEFT and click.double_click and item().contents:
		open_requested.emit(item())
		accept_event()


func _make_custom_tooltip(for_text: String) -> Object:
	return ItemDraw.make_tooltip(for_text, item())


func _get_tooltip(at: Vector2) -> String:
	return ItemDraw.tooltip_at(item(), Rect2(Vector2.ZERO, size).grow(-2.0), at) if item() else "%s: empty" % title


func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	draw_rect(rect, Color(UiTheme.BG, 0.35))
	draw_rect(rect, Color(UiTheme.TEXT_BRIGHT, 0.12), false, 1.0)
	var equipped := item()
	if equipped:
		var lifted: bool = InventoryDrag.current != null and InventoryDrag.current.item == equipped and get_viewport().gui_is_dragging()
		ItemDraw.draw(self, equipped, rect.grow(-2.0), false, 0.3 if lifted else 1.0)
		if not synergy_needs.is_empty() and SynergyTable.lights_gun(equipped.data, synergy_needs):
			ItemDraw.draw_synergy_ring(self, rect.grow(-2.0))
	else:
		draw_string(get_theme_default_font(), Vector2(0, size.y / 2.0 + 5.0), title.to_upper(), HORIZONTAL_ALIGNMENT_CENTER, size.x, 12, Color(UiTheme.TEXT_BRIGHT, 0.25))
	if _hover != 0:
		var color: Color = {1: OK_COLOR, 2: COMBINE_COLOR, -1: BAD_COLOR}[_hover]
		draw_rect(rect, color)
		draw_rect(rect.grow(-1.5), Color(color, 0.95), false, 3.0)
