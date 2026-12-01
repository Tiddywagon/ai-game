class_name FloorLevel
extends RaidLevel
## A generated floor (DESIGN.md §5.3): maps/floor.tscn, the raid map script (RaidLevel) round a floor laid
## out by FloorGenerator from GameState.raid "seed", "floor" and "side" (or "floor_side" on a debug floor,
## which doesn't touch your profile) and built by FloorBuilder as it enters the tree, before anything in
## it is ready, so the RaidController runs it like any map: the raid's map is the tier's (floors.json
## "map"), you arrive at the Start room's SpawnPoint "Arrival", the AI PMC count is the floor's
## (scaling ai_pmcs) unless the raid sets "pmcs", and their gear rolls by the floor's pmc_difficulty. Then the navigation mesh is baked (RaidLevel), the
## flippable cover placed at the templates' spots, the minimap put in the HUD's top left corner, and the
## Map button opens the full-floor map (FloorMapOverlay; no map item needed). Rooms are seen when you
## stand in them or come within SEE_DISTANCE of an open doorway into them (FloorRoom.reveal()); a room's
## enemies spawn when you first come into it or a room with a door to it (_on_room_entered()).
## Debug (DESIGN.md §5.3): start(seed, floor, side) opens a debug floor (the test level's F11, or
## `-- --floor=N --seed=S [--side=scav]` on the command line: cmdline_request()); on a floor F11 builds the
## next seed's floor, Shift+F11 the next floor down, and the room layout is printed (FloorPlan.to_text())
## each time; its open stairs take you straight down.

const SCENE := "res://maps/floor.tscn"
## Metres from an open doorway within which you see into the next room.
const SEE_DISTANCE := 7.0
const SEE_CHECK := 0.25
const MINIMAP_SIZE := 200.0
const MINIMAP_MARGIN := 16.0

var plan: FloorPlan
var builder: FloorBuilder
var rooms: Array[FloorRoom] = []
## Microseconds: laying out and building the floor, and the rest of the set-up (the navigation bake, cover
## and the raid's start).
var generate_usec := 0
var setup_usec := 0
var minimap: FloorMap

var _see_timer := 0.0


func _enter_tree() -> void:
	if plan != null:
		return
	var started := Time.get_ticks_usec()
	var raid := GameState.raid
	var side := str(raid.get("side", raid.get("floor_side", "pmc")))
	plan = FloorGenerator.plan(int(raid.get("seed", 1)), maxi(int(raid.get("floor", 1)), 1), side)
	builder = FloorBuilder.new(plan).build(self)
	rooms = builder.rooms
	raid["map"] = str(plan.tier.get("map", "test_yard"))
	raid["spawn"] = "Arrival"
	if not raid.has("pmcs"):
		raid["pmcs"] = int(plan.scaling.get("ai_pmcs", 0))
	raid["pmc_difficulty"] = int(plan.scaling.get("pmc_difficulty", 1))
	var controller := get_node("Raid") as RaidController
	controller.map_id = raid.map
	if builder.arrival:
		var arrival_player := get_node("Player") as Node3D
		arrival_player.transform = Transform3D(Basis(Vector3.UP, builder.arrival.rotation.y), builder.arrival.position)
	if builder.floor_exit:
		builder.floor_exit.descend_requested.connect(_on_descend_requested)
	generate_usec = Time.get_ticks_usec() - started


func _ready() -> void:
	var started := Time.get_ticks_usec()
	super()
	setup_usec = Time.get_ticks_usec() - started
	for room in rooms:
		room.player = _player
		room.entered.connect(_on_room_entered.bind(room))
	_add_minimap()
	if bool(GameState.raid.get("debug_floor", false)):
		print(plan.to_text())
		print("Floor built in %.0f ms (layout %.0f ms), set up with the navigation bake in %.0f ms" % [generate_usec / 1000.0,
			plan.plan_usec / 1000.0, setup_usec / 1000.0])


func player_node() -> Player:
	return _player if is_inside_tree() and is_instance_valid(_player) else null


## The floor's flippable cover: the templates' FlipTable and FlipCrate spots.
func _place_flip_cover() -> void:
	FlipCover.spawn_spots(self, builder.flip_spots, "floor %d" % plan.floor_number)


func _physics_process(delta: float) -> void:
	_see_timer -= delta
	if _see_timer > 0.0 or _player == null or _player.is_dead:
		return
	_see_timer = SEE_CHECK
	for link: Dictionary in builder.links:
		var a: FloorRoom = rooms[link.rooms[0]]
		var b: FloorRoom = rooms[link.rooms[1]]
		if a.visited == b.visited or (a.seen and b.seen):
			continue
		var node: Node = link.node
		var open: bool = (node as Door).is_open if node is Door else (node as SecretWall).is_broken
		var at: Vector3 = link.at
		if open and Vector2(at.x - _player.global_position.x, at.z - _player.global_position.z).length() <= SEE_DISTANCE:
			(b if a.visited else a).reveal()


## You came into `room` for the first time: its enemies and its neighbours' spawn (out of sight behind
## their doors).
func _on_room_entered(room: FloorRoom) -> void:
	room.wake()
	for id in plan.neighbours(room.id()):
		rooms[id].wake()


## The minimap in the HUD's top left corner.
func _add_minimap() -> void:
	var holder := get_node_or_null("HUD/HudRoot") as Control
	minimap = FloorMap.new()
	minimap.name = "Minimap"
	minimap.level = self
	minimap.position = Vector2(MINIMAP_MARGIN, MINIMAP_MARGIN)
	minimap.size = Vector2(MINIMAP_SIZE, MINIMAP_SIZE)
	if holder:
		holder.add_child(minimap)
	else:
		var layer := CanvasLayer.new()
		layer.name = "MinimapLayer"
		add_child(layer)
		layer.add_child(minimap)


## The Map button: the full-floor map (no map item needed on a floor).
func toggle_map() -> void:
	var open := get_node_or_null("MapOverlay")
	if open:
		open.close()
		return
	var overlay := FloorMapOverlay.new()
	overlay.name = "MapOverlay"
	add_child(overlay)
	overlay.show_floor(self)


## The open stairs: on a debug floor, straight down to the next floor (the run flow's prompt is E19b's).
func _on_descend_requested(_who: Player) -> void:
	if bool(GameState.raid.get("debug_floor", false)):
		FloorLevel.start(plan.run_seed, plan.floor_number + 1, plan.side, _player.inventory)


func _unhandled_input(event: InputEvent) -> void:
	super(event)
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or key.keycode != KEY_F11:
		return
	get_viewport().set_input_as_handled()
	if key.shift_pressed:
		FloorLevel.start(plan.run_seed, mini(plan.floor_number + 1, FloorConfig.bottom()), plan.side, _player.inventory)
	else:
		FloorLevel.start(plan.run_seed + 1, plan.floor_number, plan.side, _player.inventory)


## Opens a debug floor `floor_number` of seed `run_seed` (as `side`), carrying `loadout` (an Inventory;
## the starter kit if null). It doesn't count for the profile.
static func start(run_seed: int, floor_number: int, side := "pmc", loadout: Inventory = null) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	GameState.raid = {"seed": run_seed, "floor": floor_number, "floor_side": side, "debug_floor": true}
	if loadout:
		GameState.raid["loadout"] = loadout
	tree.paused = false
	tree.change_scene_to_file(SCENE)


## A debug floor asked for on the command line (after `--`): {"seed", "floor", "side"}, or {} if none.
static func cmdline_request(args := OS.get_cmdline_user_args()) -> Dictionary:
	var found := {}
	for arg in args:
		if arg.begins_with("--floor="):
			found["floor"] = clampi(int(arg.trim_prefix("--floor=")), 1, FloorConfig.bottom())
		elif arg.begins_with("--seed="):
			found["seed"] = int(arg.trim_prefix("--seed="))
		elif arg.begins_with("--side="):
			found["side"] = "scav" if arg.trim_prefix("--side=") == "scav" else "pmc"
	if not found.has("floor"):
		return {}
	return {"floor": found.floor, "seed": int(found.get("seed", 1)), "side": str(found.get("side", "pmc"))}
