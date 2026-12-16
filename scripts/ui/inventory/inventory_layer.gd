extends CanvasLayer
## Opens the inventory in a raid (DESIGN.md §7): Tab (or Back on a controller) toggles it. Searching a
## container or body (F) opens it with that loot beside you; walking away closes it. The game keeps
## running: you can still walk, but not shoot or aim, while it's open. While the loot is open the AI
## leaves that container or body alone (Player.LOOTING_META).
## On a generated floor (DESIGN.md §17.1) the Tab key does two things: a tap opens the inventory when it's
## let go, holding it past floors.json map tab_hold shows the full map while it's held (FloorLevel.hold_map()).
## A controller's button opens the inventory at once (its map is a tap on View).

const SCREEN := preload("res://ui/inventory_screen.tscn")
## Searching closes once you're this much farther than the reach you opened it from.
const LOOT_LEEWAY := 1.0

@export var player: Player

var _screen: InventoryScreen
var _loot_source: Node3D
## Seconds Tab has been held on a floor (-1: it isn't), and whether that showed the map.
var _tab_held := -1.0
var _tab_map := false


func _ready() -> void:
	layer = 40  # Under the pause menu.
	if player:
		player.died.connect(close)
		player.loot_requested.connect(_on_loot_requested)


func is_open() -> bool:
	return _screen != null


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.is_action("toggle_inventory") and _floor() != null:
		if event.is_pressed() and not event.is_echo() and not is_open() and player and not player.is_dead and not get_tree().paused:
			_tab_held = 0.0
			_tab_map = false
			get_viewport().set_input_as_handled()
		elif event.is_released() and _tab_held >= 0.0:
			if _tab_map:
				_floor().hold_map(false)
			elif not is_open() and player and not player.is_dead and not get_tree().paused:
				open()
			_tab_held = -1.0
			_tab_map = false
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("toggle_inventory") and not is_open() and player and not player.is_dead and not get_tree().paused:
		open()
		get_viewport().set_input_as_handled()


## The generated floor this is on (null on a map).
func _floor() -> FloorLevel:
	return get_parent() as FloorLevel


func _process(delta: float) -> void:
	if _tab_held >= 0.0 and not _tab_map:
		_tab_held += delta
		if _tab_held >= PmcAi.number(FloorConfig.map_config(), "tab_hold", 0.25) and _floor():
			_tab_map = true
			_floor().hold_map(true)
	if _screen and is_instance_valid(_loot_source):
		var offset := _loot_source.global_position - player.global_position
		if Vector2(offset.x, offset.z).length() > Player.INTERACT_RANGE + LOOT_LEEWAY:
			close()


## Opens the inventory; with `loot` (a container's grid or a body's Inventory) shown beside it.
func open(loot: Variant = null, title := "", source: Node3D = null) -> void:
	if _screen:
		close()
	_screen = SCREEN.instantiate()
	_screen.inventory = player.inventory
	_screen.user = player
	_screen.loot = loot
	_screen.loot_title = title
	_screen.loot_search = source.get("search") if source else null
	_screen.loot_box = source as LootBox
	_loot_source = source
	if source:
		source.set_meta(Player.LOOTING_META, true)
	_screen.closed.connect(_on_closed)
	add_child(_screen)
	player.ui_open = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func close() -> void:
	if _screen:
		_screen.close()


func _on_loot_requested(title: String, loot: Variant, source: Node3D) -> void:
	if not player.is_dead and not get_tree().paused:
		open(loot, title, source)


func _on_closed() -> void:
	if is_instance_valid(_loot_source):
		_loot_source.remove_meta(Player.LOOTING_META)
	_screen = null
	_loot_source = null
	player.ui_open = false
	if not player.is_dead and not get_tree().paused:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
