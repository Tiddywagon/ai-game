class_name InventoryGridView
extends Control
## An InventoryGrid on screen (DESIGN.md §7): cells, and every item at its footprint with its icon and
## rarity colours. Drag items to move them (Shift-drag splits a stack); while dragging, the cells under
## the item light up green where it fits, amber when it would stack or go inside a container, red when
## it can't go there. Right-click examines an item; double-click opens a rig, backpack or container.
## Hovering an item's checkmark says "Found in raid". With a `filter` (the stash's StashFilterBar), the
## items it doesn't match are dimmed, not hidden, so every cell stays where it is and drag and drop works
## as ever. Items not searched yet (in a container or on a body) are drawn as unknown and can't be moved;
## the one being searched shows a ring filling up (`search`). The view follows its grid growing.
## Ctrl-click quick-moves an item (to the stash, or back to you). `cell_size` zooms the grid (pinching
## the stash on a touch screen: zoom()). `synergy_needs` (the hover highlight, DESIGN.md §6.10) rings the
## guns that make a synergy with the gun or relic under the pointer in synergy gold.

signal examine_requested(item: ItemInstance)
signal open_requested(item: ItemInstance)
signal quick_move_requested(item: ItemInstance)

const CELL := 52.0
## How far zoom() goes (pixels per cell).
const MIN_CELL := 32.0
const MAX_CELL := 96.0
const LINE_COLOR := Color(UiTheme.TEXT_BRIGHT, 0.07)
const FITS_COLOR := Color(UiTheme.GOOD, 0.35)
const BLOCKED_COLOR := Color(UiTheme.DANGER, 0.35)
const COMBINE_COLOR := Color(UiTheme.WARNING, 0.45)
## How faded an item the filter doesn't match is.
const DIM_ALPHA := 0.18

## The grid shown.
var grid: InventoryGrid:
	set(value):
		if grid and grid.changed.is_connected(_on_grid_changed):
			grid.changed.disconnect(_on_grid_changed)
		grid = value
		if grid:
			grid.changed.connect(_on_grid_changed)
			custom_minimum_size = Vector2(grid.size) * cell_size
		queue_redraw()
## Pixels per cell (CELL unless zoomed).
var cell_size := CELL:
	set(value):
		cell_size = clampf(value, MIN_CELL, MAX_CELL)
		if grid:
			custom_minimum_size = Vector2(grid.size) * cell_size
			size = custom_minimum_size
		queue_redraw()
## The character's inventory, so items can be dragged from here onto equipment slots.
var inventory: Inventory
## The search going on in this grid, if any: its current item gets the progress ring.
var search: LootSearch
## Says which items match (func(item: ItemInstance) -> bool; StashFilterBar.matches): the rest are
## dimmed. None (an empty Callable): nothing is.
var filter: Callable:
	set(value):
		filter = value
		queue_redraw()

## The hover highlight: the synergy needs lit ({kind, id}: SynergyTable.partners_of_gun() /
## partners_of_relic()); the guns meeting one are ringed. Empty: none.
var synergy_needs: Array = []:
	set(value):
		if value != synergy_needs:
			synergy_needs = value
			queue_redraw()

var _hover := {}
## The item under the pointer when the tooltip was asked for (its name is painted in its rarity colour).
var _tip_item: ItemInstance


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP


## True if `item` is drawn faded because the filter doesn't match it.
func is_dimmed(item: ItemInstance) -> bool:
	return filter.is_valid() and not filter.call(item)


## The grid changed: redraw, and take its new size if it grew (the stash, InventoryGrid.resize()).
func _on_grid_changed() -> void:
	if custom_minimum_size != Vector2(grid.size) * cell_size:
		custom_minimum_size = Vector2(grid.size) * cell_size
	queue_redraw()


func cell_at(at: Vector2) -> Vector2i:
	return Vector2i((at / cell_size).floor())


## Zooms the grid by `factor` (within MIN_CELL..MAX_CELL per cell).
func zoom(factor: float) -> void:
	cell_size = cell_size * factor


## The centre of `cell` in this view's local coordinates.
func cell_centre(cell: Vector2i) -> Vector2:
	return (Vector2(cell) + Vector2(0.5, 0.5)) * cell_size


func _get_drag_data(at: Vector2) -> Variant:
	var item := grid.item_at(cell_at(at))
	if item == null or item.hidden:
		return null
	var drag := InventoryDrag.new(item, grid, "", inventory, Input.is_key_pressed(KEY_SHIFT))
	set_drag_preview(InventoryDragPreview.create(drag))
	queue_redraw()
	return drag


func _can_drop_data(at: Vector2, data: Variant) -> bool:
	if not data is InventoryDrag:
		return false
	var drag: InventoryDrag = data
	var top_left := drag.target_cell(at / cell_size)
	var plan := drag.plan_grid(grid, cell_at(at), top_left)
	_hover = {"cell": top_left, "size": drag.footprint(), "plan": plan}
	queue_redraw()
	return not plan.is_empty()


func _drop_data(at: Vector2, data: Variant) -> void:
	var drag: InventoryDrag = data
	drag.drop_on_grid(grid, drag.plan_grid(grid, cell_at(at), drag.target_cell(at / cell_size)))
	_hover = {}
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAG_END or what == NOTIFICATION_MOUSE_EXIT:
		_hover = {}
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if click == null or not click.pressed:
		return
	var item := grid.item_at(cell_at(click.position))
	if item == null or item.hidden:
		return
	if click.button_index == MOUSE_BUTTON_RIGHT:
		examine_requested.emit(item)
		accept_event()
	elif click.button_index == MOUSE_BUTTON_LEFT and click.ctrl_pressed:
		quick_move_requested.emit(item)
		accept_event()
	elif click.button_index == MOUSE_BUTTON_LEFT and click.double_click and item.contents:
		open_requested.emit(item)
		accept_event()


## The item drawn at `at` (local position), or null (also for one not searched yet).
func item_at_position(at: Vector2) -> ItemInstance:
	var item := grid.item_at(cell_at(at)) if grid else null
	return item if item and not item.hidden else null


func _make_custom_tooltip(for_text: String) -> Object:
	return ItemDraw.make_tooltip(for_text, _tip_item)


func _get_tooltip(at: Vector2) -> String:
	var item := grid.item_at(cell_at(at)) if grid else null
	_tip_item = item if item and not item.hidden else null
	if item and item.hidden:
		return "Searching..." if search and search.current == item else "Not searched yet"
	return ItemDraw.tooltip_at(item, _rect_of(item), at) if item else ""


func _rect_of(item: ItemInstance) -> Rect2:
	return Rect2(Vector2(item.cell) * cell_size, Vector2(item.footprint()) * cell_size).grow(-2.0)


func _draw() -> void:
	if grid == null:
		return
	var area := Vector2(grid.size) * cell_size
	draw_rect(Rect2(Vector2.ZERO, area), Color(UiTheme.BG, 0.35))
	for x in grid.size.x + 1:
		draw_line(Vector2(x * cell_size, 0), Vector2(x * cell_size, area.y), LINE_COLOR)
	for y in grid.size.y + 1:
		draw_line(Vector2(0, y * cell_size), Vector2(area.x, y * cell_size), LINE_COLOR)
	var lifted: ItemInstance = InventoryDrag.current.item if InventoryDrag.current and not InventoryDrag.current.splitting else null
	for item in grid.items:
		var alpha := 1.0
		if item == lifted and get_viewport().gui_is_dragging():
			alpha = 0.3
		elif is_dimmed(item):
			alpha = DIM_ALPHA
		if item.hidden:
			ItemDraw.draw_unknown(self, _rect_of(item), search.progress() if search and search.current == item else -1.0)
		else:
			ItemDraw.draw(self, item, _rect_of(item), item.rotated, alpha)
			if not synergy_needs.is_empty() and SynergyTable.lights_gun(item.data, synergy_needs):
				ItemDraw.draw_synergy_ring(self, _rect_of(item))
	if _hover.is_empty():
		return
	var plan: Dictionary = _hover.plan
	var rect := Rect2(Vector2(_hover.cell) * cell_size, Vector2(_hover.size) * cell_size).intersection(Rect2(Vector2.ZERO, area))
	var color := FITS_COLOR if not plan.is_empty() else BLOCKED_COLOR
	if plan.has("target"):
		var target: ItemInstance = plan.target
		rect = Rect2(Vector2(target.cell) * cell_size, Vector2(target.footprint()) * cell_size)
		color = COMBINE_COLOR
	draw_rect(rect, color)
	# A solid outline too: the see-through item being dragged covers the fill.
	draw_rect(rect.grow(-1.5), Color(color, 0.95), false, 3.0)
