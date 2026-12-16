class_name FloorMapOverlay
extends CanvasLayer
## The full-floor map in a generated floor (DESIGN.md §5.3, §13.9, §17.1): on the Map button (M, View on a
## controller) or while Tab is held (`held`: it goes when Tab is let go; InventoryLayer). The floor as far as
## you know it (FloorMap, not following you), recentred on you when it opens at floors.json map open_zoom;
## zoom with the mouse wheel, the triggers or +/- (between map zoom's out and in, zoom_step a notch), pan by
## dragging, the right stick or the arrow keys (pan_speed), Home or R3 recentres. The floor and theme as a
## title, a legend, and the controls.
## Teleporters (DESIGN.md §5.2): click an activated pad's ring (or LB/RB through them) to pick it, click it
## again (or Enter, A) to travel there: FloorLevel.travel_to(), refused with the reason shown under the map
## (FloorLevel.travel_block()). No map item needed: it replaces the fixed maps' MapOverlay on floors. You
## can still walk while it's open, but not shoot or aim.

## Pixels a click may be off a pad's ring and still pick it; and a press that moves less than DRAG_SLOP
## is a click, not a drag.
const PICK_REACH := 18.0
const DRAG_SLOP := 6.0
const STICK_DEADZONE := 0.2
## Notches of zoom a second with a trigger held fully.
const TRIGGER_ZOOM := 3.0

var map: FloorMap
var level: FloorLevel
## Opened by holding Tab: it goes when Tab is let go.
var held := false
## Why the last travel was refused ("" for none).
var refusal := ""

var _status: Label
var _dragging := false
var _dragged := 0.0
var _drag_button := 0
var _config := {}


func _ready() -> void:
	layer = 90
	process_mode = Node.PROCESS_MODE_ALWAYS


func show_floor(floor_level: FloorLevel) -> void:
	level = floor_level
	_config = FloorConfig.map_config()
	var dim := ColorRect.new()
	dim.color = UiTheme.BG
	dim.modulate.a = 0.75
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var title := Label.new()
	title.name = "Title"
	title.text = "FLOOR %d  -  %s" % [level.plan.floor_number, str(level.plan.tier.get("name", "")).to_upper()]
	title.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	title.position.y = 24.0
	title.grow_horizontal = Control.GROW_DIRECTION_BOTH
	UiTheme.display(title, 36)
	add_child(title)
	map = FloorMap.new()
	map.name = "FloorMap"
	map.level = level
	map.follow = false
	map.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	map.offset_left = 120.0
	map.offset_right = -120.0
	map.offset_top = 90.0
	map.offset_bottom = -110.0
	add_child(map)
	map.zoom = open_zoom()
	map.recentre.call_deferred(open_zoom())  # Once it has its size.
	var legend := Label.new()
	legend.name = "Legend"
	legend.text = "house: start    crate: loot    chest: loot room    EXIT extract    B boss    triangle: the way down    S supply    $ trader    ! challenge    K locked    ? secret    ◆ landmark    ring: teleporter"
	legend.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	legend.position.y -= 76.0
	legend.grow_horizontal = Control.GROW_DIRECTION_BOTH
	legend.add_theme_font_size_override("font_size", 14)
	legend.add_theme_color_override("font_color", UiTheme.TEXT)
	add_child(legend)
	var keys := Label.new()
	keys.name = "Controls"
	keys.text = "Wheel / triggers / + -  zoom    Drag / right stick / arrows  pan    Home / R3  recentre    Click a ring (LB / RB)  pick    again (Enter / A)  travel    %s  close" % Settings.key_label("map_view")
	keys.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	keys.position.y -= 50.0
	keys.grow_horizontal = Control.GROW_DIRECTION_BOTH
	keys.add_theme_font_size_override("font_size", 13)
	keys.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	add_child(keys)
	_status = Label.new()
	_status.name = "Status"
	_status.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_status.position.y = 74.0
	_status.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_status.add_theme_font_size_override("font_size", 16)
	add_child(_status)
	_update_status()
	var player := level.player_node()
	if player:
		player.ui_open = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## The zoom it opens at (floors.json map open_zoom).
func open_zoom() -> float:
	return PmcAi.number(_config, "open_zoom", 1.0)


## floors.json map zoom: [out, in].
func zoom_limits() -> Vector2:
	var pair := PmcAi.pair(_config.get("zoom"), [0.6, 4.0])
	return Vector2(float(pair[0]), float(pair[1]))


func _step() -> float:
	return PmcAi.number(_config, "zoom_step", 1.25)


func _process(delta: float) -> void:
	if map == null:
		return
	var pan := Vector2.ZERO
	if Input.is_key_pressed(KEY_LEFT):
		pan.x -= 1.0
	if Input.is_key_pressed(KEY_RIGHT):
		pan.x += 1.0
	if Input.is_key_pressed(KEY_UP):
		pan.y -= 1.0
	if Input.is_key_pressed(KEY_DOWN):
		pan.y += 1.0
	var zoom_in := 0.0
	if not Input.get_connected_joypads().is_empty():
		var stick := Vector2(Input.get_joy_axis(0, JOY_AXIS_RIGHT_X), Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y))
		if stick.length() > STICK_DEADZONE:
			pan += stick
		zoom_in = Input.get_joy_axis(0, JOY_AXIS_TRIGGER_RIGHT) - Input.get_joy_axis(0, JOY_AXIS_TRIGGER_LEFT)
	if pan != Vector2.ZERO:
		map.pan_by(-pan.limit_length(1.0) * PmcAi.number(_config, "pan_speed", 900.0) * delta)  # The view moves the way you push.
	if absf(zoom_in) > STICK_DEADZONE:
		map.zoom_by(pow(_step(), zoom_in * TRIGGER_ZOOM * delta), zoom_limits())


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("map_view") or event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close()
		return
	if event is InputEventMouseButton:
		_mouse_button(event as InputEventMouseButton)
	elif event is InputEventMouseMotion and _dragging:
		var motion: Vector2 = (event as InputEventMouseMotion).relative
		_dragged += motion.length()
		map.pan_by(motion)
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.is_pressed() and not event.is_echo():
		match (event as InputEventKey).keycode:
			KEY_EQUAL, KEY_PLUS, KEY_KP_ADD:
				map.zoom_by(_step(), zoom_limits())
			KEY_MINUS, KEY_KP_SUBTRACT:
				map.zoom_by(1.0 / _step(), zoom_limits())
			KEY_HOME:
				map.recentre()
			KEY_ENTER, KEY_KP_ENTER:
				travel()
			_:
				return
		get_viewport().set_input_as_handled()
	elif event is InputEventJoypadButton and event.is_pressed():
		match (event as InputEventJoypadButton).button_index:
			JOY_BUTTON_LEFT_SHOULDER:
				cycle(-1)
			JOY_BUTTON_RIGHT_SHOULDER:
				cycle(1)
			JOY_BUTTON_A:
				travel()
			JOY_BUTTON_RIGHT_STICK:
				map.recentre()
			_:
				return
		get_viewport().set_input_as_handled()


func _mouse_button(event: InputEventMouseButton) -> void:
	var at := map.get_global_transform_with_canvas().affine_inverse() * event.position
	match event.button_index:
		MOUSE_BUTTON_WHEEL_UP:
			if event.pressed:
				map.zoom_by(_step(), zoom_limits(), at)
		MOUSE_BUTTON_WHEEL_DOWN:
			if event.pressed:
				map.zoom_by(1.0 / _step(), zoom_limits(), at)
		MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT:
			if event.pressed:
				_dragging = true
				_dragged = 0.0
				_drag_button = event.button_index
			elif _dragging and event.button_index == _drag_button:
				_dragging = false
				if _dragged < DRAG_SLOP and event.button_index == MOUSE_BUTTON_LEFT:
					click(at)
		_:
			return
	get_viewport().set_input_as_handled()


## A click at `at` (on the map control): picks the activated pad there, or travels if it's already picked.
func click(at: Vector2) -> void:
	var nearest: Node3D = null
	var best := PICK_REACH
	for pad in map.shown_teleporters():
		var distance := map.to_canvas(Vector2(pad.global_position.x, pad.global_position.z)).distance_to(at)
		if distance < best:
			best = distance
			nearest = pad
	if nearest == null:
		return
	if nearest == map.picked:
		travel()
	else:
		pick(nearest)


## Picks `pad` for travel.
func pick(pad: Node3D) -> void:
	map.picked = pad
	refusal = ""
	_update_status()
	map.queue_redraw()


## Picks the next (`step` 1) or previous (-1) activated pad, by room.
func cycle(step: int) -> void:
	var pads := map.shown_teleporters()
	if pads.is_empty():
		return
	pads.sort_custom(func(a: Node3D, b: Node3D) -> bool: return int(a.room_id) < int(b.room_id))
	var index := pads.find(map.picked)
	pick(pads[posmod(index + step, pads.size()) if index >= 0 else (0 if step > 0 else pads.size() - 1)])


## Travels to the picked pad (FloorLevel.travel_to()) and closes, or says why not.
func travel() -> void:
	if map.picked == null:
		refusal = "Pick an active teleporter first"
		_update_status()
		return
	refusal = level.travel_block(map.picked)
	if refusal == "" and level.travel_to(map.picked):
		close()
		return
	_update_status()


func _update_status() -> void:
	if _status == null:
		return
	if refusal != "":
		_status.text = "CAN'T TRAVEL: %s" % refusal
		_status.add_theme_color_override("font_color", UiTheme.DANGER)
	elif map and map.picked:
		_status.text = "TRAVEL TO: %s    (click it again, Enter or A)" % _room_name(int(map.picked.room_id))
		_status.add_theme_color_override("font_color", FloorMap.TELEPORTER)
	else:
		var count := map.shown_teleporters().size() if map else 0
		_status.text = "%d active teleporter%s: pick one to travel" % [count, "" if count == 1 else "s"] if count > 0 else ""
		_status.add_theme_color_override("font_color", UiTheme.TEXT_DIM)


func _room_name(id: int) -> String:
	var room := level.rooms[id]
	if room.poi:
		return room.poi.poi_name()
	return "%s room" % room.type().capitalize() if room.type() != "trader" else "Wandering Trader"


func close() -> void:
	var player := level.player_node() if level else null
	if player:
		var inventory_open := false
		var inventory := level.get_node_or_null("InventoryLayer")
		if inventory and inventory.has_method("is_open"):
			inventory_open = inventory.is_open()
		player.ui_open = inventory_open
		if not inventory_open and not player.is_dead and not level.get_tree().paused:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	queue_free()
