class_name FloorLevel
extends RaidLevel
## A generated floor (DESIGN.md §5.3): maps/floor.tscn, the raid map script (RaidLevel) round a floor laid
## out by FloorGenerator from GameState.raid "seed", "floor" and "side" (or "floor_side" on a debug floor,
## which doesn't touch your profile) and built by FloorBuilder as it enters the tree, before anything in
## it is ready, so the RaidController runs it like any map: the raid's theme is the tier's (no map), you
## arrive at the Start room's SpawnPoint "Arrival", the AI PMC count is the floor's
## (scaling ai_pmcs) unless the raid sets "pmcs", and their gear rolls by the floor's pmc_difficulty. Then the navigation mesh is baked (RaidLevel), the
## flippable cover placed at the templates' spots, the minimap docked in the HUD's top right corner, and the
## Map button opens the full-floor map (FloorMapOverlay; no map item needed). Rooms are seen when you
## stand in them, come within SEE_DISTANCE of an open doorway into them, or have one of their extracts or
## their stairs on screen, not under a Secret room's lid (FloorRoom.reveal(); there's no fog of war,
## DESIGN.md §13.6); a room's enemies spawn when you first come into it or a room with a door to it
## (_on_room_entered()), a Combat room's as you walk into it (RoomFight: the slam, spawn markers, its trial
## and its reward).
## Debug (DESIGN.md §5.3): start(seed, floor, side) opens a debug floor (the test level's F11, or
## `-- --floor=N --seed=S [--side=scav]` on the command line: cmdline_request()); on a floor F11 builds the
## next seed's floor, Shift+F11 the next floor down, and the room layout is printed (FloorPlan.to_text())
## each time; its open stairs take you straight down. F10 (a debug build or a debug floor) shows every
## room's loot rolls (FloorLootOverlay).
## On a descent (FloorRun; GameState.raid "side"): the floor's soft pressure (FloorPressure), its boss
## room cleared counts for the run (RaidController.floor_cleared), and the open stairs ask first
## ("Descend to Floor N? Loot quality rises, but so does danger.": open_descend_prompt()); going down
## takes the next tier's entry item if it has one (Lab Zero's keycard below floor 10: refused, saying why,
## without one), saves the run at the next floor's entry with everything you carry and the run's tallies,
## and after a short fade with the floor's name builds the next floor (descend()).
## Teleporters (DESIGN.md §5.2): a room's pad activates once its room is cleared (a Combat room when its
## enemies are dead, any other when you walk in; Start's as you arrive), and from the full map you travel
## to an activated one (travel_to(): a short fade, and you stand on it) whenever no enemy is alive for you
## (travel_block() says why not). Nothing is saved mid-floor.

const SCENE := "res://maps/floor.tscn"
## Metres from an open doorway within which you see into the next room.
const SEE_DISTANCE := 7.0
const SEE_CHECK := 0.25
## Metres from a doorway's or corridor's middle line that count as in it (the camera pans along it).
const WALKWAY_REACH := 1.6
const MINIMAP_SIZE := 200.0
const DESCEND_TEXT := "Loot quality rises, but so does danger."
## The descend fade sits where the extract fade does (RaidLevel.FADE_LAYER).
const DESCEND_LAYER := 58
## Bots hunting you (DESIGN.md §5.2: no travel then): after you, in a fight or looking for you.
const HUNTING := [Bot.State.COMBAT, Bot.State.SEARCH, Bot.State.INVESTIGATE]

var plan: FloorPlan
var builder: FloorBuilder
var rooms: Array[FloorRoom] = []
## Microseconds: laying out and building the floor, and the rest of the set-up (the navigation bake, cover
## and the raid's start).
var generate_usec := 0
var setup_usec := 0
var minimap: FloorMap
## The floor's teleporter pads (Teleporter; DESIGN.md §5.2).
var teleporters: Array[Node3D] = []
## The floor's soft pressure (null on a debug floor).
var pressure: FloorPressure

var _see_timer := 0.0
var _travelling := false


func _enter_tree() -> void:
	if plan != null:
		return
	var started := Time.get_ticks_usec()
	var raid := GameState.raid
	var side := str(raid.get("side", raid.get("floor_side", "pmc")))
	var wanted: Array = GameState.run.get("landmarks", []) if bool(raid.get("run", false)) and GameState.run.get("landmarks") is Array else []
	plan = FloorGenerator.plan(int(raid.get("seed", 1)), maxi(int(raid.get("floor", 1)), 1), side, wanted)
	builder = FloorBuilder.new(plan).build(self)
	rooms = builder.rooms
	raid["map"] = ""  # A floor is no map: its theme is where it is (RaidController.place()).
	raid["theme"] = plan.theme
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
	var environment := get_node_or_null("RaidEnvironment") as RaidEnvironment
	if environment:  # The run's time of day and weather, the same on every floor of it, no rain indoors (FloorConfig.conditions()).
		var conditions := FloorConfig.conditions(plan.run_seed, plan.theme)
		environment.time_of_day = conditions.time
		environment.weather = conditions.weather
	generate_usec = Time.get_ticks_usec() - started


func _ready() -> void:
	var started := Time.get_ticks_usec()
	super()
	setup_usec = Time.get_ticks_usec() - started
	for room in rooms:
		room.player = _player
		room.entered.connect(_on_room_entered.bind(room))
		room.cleared_room.connect(_on_room_cleared)
		if room.type() == "challenge":
			room.challenge = FloorChallenge.new()
			room.challenge.name = "Challenge%d" % room.id()
			room.challenge.level = self
			room.challenge.room = room
			add_child(room.challenge)
		if room.type() == "combat":  # Its fight (DESIGN.md §5.2): the slam, spawn markers, waves, trial, reward.
			room.fight = RoomFight.new()
			room.fight.name = "Fight%d" % room.id()
			room.fight.level = self
			room.fight.room = room
			add_child(room.fight)
	_roll_center_chests()
	teleporters.assign(builder.teleporters)
	for pad: Teleporter in builder.teleporters:
		var room := rooms[pad.room_id]
		if room.type() == "combat":
			room.cleared_room.connect(pad.activate)
		else:
			room.entered.connect(pad.activate)
		if room.type() != "start":
			pad.activated.connect(_on_teleporter_activated)
	_add_minimap()
	var camera := get_node_or_null("Camera3D") as TopDownCamera
	if camera:  # The view stays in your room (DESIGN.md §15).
		camera.view_bounds = clamp_view
		camera.keep_area = keep_area
		camera.snap()
	if _player:  # Relics (DESIGN.md §6.10): Crown of the Deep counts the floors down, the Compass shows the floor.
		if is_run():
			_player.relics.set_floors_down(int(GameState.run.get("floor", 1)) - int(GameState.run.get("start", 1)))
		_player.relics.changed.connect(_reveal_if_compass)
		_reveal_if_compass()
	if builder.floor_exit:
		builder.floor_exit.opened.connect(func() -> void: _raid.floor_cleared = true)
	if is_run():
		pressure = FloorPressure.new()
		pressure.name = "Pressure"
		pressure.level = self
		add_child(pressure)
		pressure.warned.connect(_on_pressure_warned)
		_report.call_deferred()
	if bool(GameState.raid.get("debug_floor", false)):
		print(plan.to_text())
		print("Floor built in %.0f ms (layout %.0f ms), set up with the navigation bake in %.0f ms" % [generate_usec / 1000.0,
			plan.plan_usec / 1000.0, setup_usec / 1000.0])


## The loot rooms' center chests (DESIGN.md §5.6): their items, rolled now for what you hold
## (LootRooms.held_of(): the guns in your weapon slots and the Relic bar, carried in), and the floor's boss
## for a Black Vault.
func _roll_center_chests() -> void:
	var held := LootRooms.held_of(_player)
	for room in rooms:
		for chest in room.center_chests:
			chest.level = self
			chest.room = room
			chest.boss_spawn = builder.boss_spawn
			chest.set_roll(LootRooms.center(plan, room.id(), chest.index, chest.tier_id, chest.twist, held), held)


## The room `point` is in (null if none: a corridor, outside).
func room_at(point: Vector3) -> FloorRoom:
	for room in rooms:
		if room.contains(point):
			return room
	return null


## The doorway or corridor `point` is in (within WALKWAY_REACH of its middle line): {"link" (a
## FloorBuilder link), "t" (0 at room a's doorway to 1 at room b's, by the distance along it)}; {} if none.
func walkway_at(point: Vector3) -> Dictionary:
	var flat := Vector2(point.x, point.z)
	var best := {}
	var nearest := WALKWAY_REACH
	for link: Dictionary in builder.links:
		var points: Array = link.path
		var total := 0.0
		for i in points.size() - 1:
			total += (points[i] as Vector3).distance_to(points[i + 1])
		var walked := 0.0
		for i in points.size() - 1:
			var a := Vector2(points[i].x, points[i].z)
			var along := Vector2(points[i + 1].x, points[i + 1].z) - a
			var length := along.length()
			var share := clampf((flat - a).dot(along) / maxf(length * length, 0.0001), 0.0, 1.0)
			var off := flat.distance_to(a + along * share)
			if off < nearest:
				nearest = off
				best = {"link": link, "t": clampf((walked + share * length) / maxf(total, 0.0001), 0.0, 1.0)}
			walked += length
	return best


## The camera on a floor (DESIGN.md §15; TopDownCamera.view_bounds): `wanted` (the followed point, leaned
## toward your aim) moved so `camera`'s view round it at `zoom_factor` shows no more than camera.json rooms
## past_walls beyond the walls of the room you stand in (`at`), a room smaller than the view centred on
## screen (room_view()). In a doorway or corridor it's part way from one room's view to the other's by how
## far along you are (walkway_at()): a pan, never a snap. You always stay inside keep_area(): keep_on_screen
## of the screen's half width and height from its middle, clear of the HUD's panels, worked out on screen
## (TopDownCamera.keep_in_view()). Anywhere else it follows freely.
func clamp_view(at: Vector3, wanted: Vector3, camera: TopDownCamera, zoom_factor := 1.0) -> Vector3:
	var result := wanted
	var room := room_at(at)
	if room:
		result = room_view(room, wanted, camera, zoom_factor)
	else:
		var way := walkway_at(at)
		if way.is_empty():
			return wanted
		var from := room_view(rooms[int(way.link.rooms[0])], wanted, camera, zoom_factor)
		var to := room_view(rooms[int(way.link.rooms[1])], wanted, camera, zoom_factor)
		result = from.lerp(to, smoothstep(0.0, 1.0, float(way.t)))
	return camera.keep_in_view(at, result, zoom_factor, keep_area())


## Where the camera keeps you on screen (TopDownCamera.keep_area, DESIGN.md §13.6): camera.json rooms
## keep_on_screen of the screen's half width and height round its middle, clear of the HUD's fixed
## panels (Hud.safe_area()), as shares of the screen (0-1 from its top left).
func keep_area() -> Rect2:
	var keep := CameraConfig.number("rooms", "keep_on_screen", 0.6)
	var hud := get_node_or_null("HUD")
	if hud and hud.has_method("safe_area"):
		return hud.safe_area(keep)
	return Rect2(Vector2.ONE * (0.5 - keep / 2.0), Vector2.ONE * keep)


## `wanted` moved so `camera`'s view round it shows no more than camera.json rooms past_walls beyond
## `room`'s inner walls; on an axis the room (with that margin) is smaller than the view, the room is
## centred on screen (north to south by its edges' places on screen: the far side looks shorter).
static func room_view(room: FloorRoom, wanted: Vector3, camera: TopDownCamera, zoom_factor := 1.0) -> Vector3:
	var view := camera.ground_view(zoom_factor)
	var box := room.bounds().grow(CameraConfig.number("rooms", "past_walls", 1.5))
	var low := box.position - view.position
	var high := box.end - view.end
	var result := wanted
	result.x = box.get_center().x if low.x > high.x else clampf(wanted.x, low.x, high.x)
	if low.y <= high.y:
		result.z = clampf(wanted.z, low.y, high.y)
		return result
	var lo := high.y  # Where its north and south edges are as far above and below the screen's middle.
	var hi := low.y
	for i in 24:
		var mid := (lo + hi) / 2.0
		if camera.screen_share(mid - box.position.y, zoom_factor) + camera.screen_share(mid - box.end.y, zoom_factor) > 0.0:
			hi = mid
		else:
			lo = mid
	result.z = (lo + hi) / 2.0
	return result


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
		for end in 2:  # Each end: near its open doorway, coming from a room you've been in, you see into its room.
			var room: FloorRoom = rooms[link.rooms[end]]
			if room.seen or not rooms[link.rooms[1 - end]].visited:
				continue
			var node: Node = link.nodes[end]
			var open: bool = (node as Door).is_open if node is Door else (node as SecretWall).is_broken
			var at: Vector3 = link.ends[end] if link.nodes[0] != link.nodes[1] else link.at
			if open and Vector2(at.x - _player.global_position.x, at.z - _player.global_position.z).length() <= SEE_DISTANCE:
				room.reveal()
	for room in rooms:
		if not room.seen and _way_out_on_screen(room):
			room.reveal()


## True if one of `room`'s extracts or its stairs is on screen and not under a Secret room's lid: you can
## see it, so it's found.
func _way_out_on_screen(room: FloorRoom) -> bool:
	var points: Array[Vector3] = []
	for zone in room.extracts:
		if zone.visible and not zone.covered:
			points.append(zone.global_position)
	if room.floor_exit and room.floor_exit.has_stairs:
		points.append(room.floor_exit.global_position)
	return points.any(func(point: Vector3) -> bool: return CameraConfig.on_screen(self, point) and not SecretCover.covers(point))


## A room was cleared: the player's on_room_clear relics.
func _on_room_cleared() -> void:
	if is_instance_valid(_player):
		_player.on_room_cleared()


## With the Extraction Compass in the Relic bar (relics: reveal), the whole floor shows on the maps: every
## room but the Secret ones, the loot rooms too (their chest icon, DESIGN.md §5.6).
func _reveal_if_compass() -> void:
	if is_instance_valid(_player) and _player.relic_stat("reveal") > 0.0:
		reveal_map()


## Every room but the Secret ones is seen (FloorRoom.reveal()).
func reveal_map() -> void:
	for room in rooms:
		if room.type() != "secret":
			room.reveal()


## You came into `room` for the first time: its enemies and its neighbours' spawn (out of sight behind
## their doors), but a Combat room's only as you walk into it (its RoomFight, with spawn markers), and the
## rooms it has a door to are known on the maps (their outline and icon; a Secret room only once it's
## found: DESIGN.md §13.9).
func _on_room_entered(room: FloorRoom) -> void:
	if room.type() != "combat":
		room.wake()
	room.know()
	for id in plan.neighbours(room.id()):
		if rooms[id].type() != "combat":
			rooms[id].wake()
		if rooms[id].type() != "secret" or rooms[id].seen:
			rooms[id].know()


## The minimap, docked in the HUD's top right corner (Hud.dock_minimap(): the floor's panel moves to the top
## left), floors.json map minimap_size across.
func _add_minimap() -> void:
	var hud := get_node_or_null("HUD")
	minimap = FloorMap.new()
	minimap.name = "Minimap"
	minimap.level = self
	minimap.pixels_per_metre = PmcAi.number(FloorConfig.map_config(), "minimap_scale", 2.4)
	var side := PmcAi.number(FloorConfig.map_config(), "minimap_size", MINIMAP_SIZE)
	minimap.size = Vector2(side, side)
	if hud and hud.has_method("dock_minimap"):
		hud.dock_minimap(minimap)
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


## Holding Tab (DESIGN.md §17.1; InventoryLayer): the full map shows while it's held (`held`), and goes
## when it's let go. Not while it's already open from the Map button.
func hold_map(held: bool) -> void:
	var open := get_node_or_null("MapOverlay") as FloorMapOverlay
	if held and open == null and _player and not _player.is_dead and not _raid.is_over():
		toggle_map()
		(get_node("MapOverlay") as FloorMapOverlay).held = true
	elif not held and open and open.held:
		open.close()


func _on_teleporter_activated() -> void:
	var hud := get_node_or_null("HUD")
	if hud and hud.has_method("show_message"):
		hud.show_message("Teleporter active: travel from the map (%s)" % Settings.key_label("map_view"), 3.0)


## Why you can't travel to `pad` now ("" if you can; DESIGN.md §5.2): it must be activated and in another
## room, and no enemy alive for you: none awake in the room you're in (its own, or any hostile standing in
## it) and no fight on in it (a Combat room's from its slam until its doors open: its markers, an ambush's
## wait), none hunting you (after you, in a fight or looking for you), no wave on (the floor's pressure, a
## challenge, a cursed chest's). A room's enemies you've never come into don't count: a Combat room's
## haven't spawned, other rooms' are awake behind its doors.
func travel_block(pad: Node3D) -> String:
	if _travelling:
		return "Already on the way"
	if pad == null or not is_instance_valid(pad) or not pad.get("active"):
		return "That teleporter isn't active: clear its room first"
	if _player == null or _player.is_dead or _raid.is_over():
		return "You can't travel now"
	var here := room_at(_player.global_position)
	if here and here.id() == int(pad.room_id):
		return "You're already in that room"
	if here and (not here.enemies_alive().is_empty() or here.fighting()):
		return "Enemies in this room: clear it first"
	if pressure and not pressure.alive().is_empty():
		return "A wave is hunting you"
	for room in rooms:
		if room.challenge and room.challenge.active and not room.challenge.done:
			return "The challenge is on"
		for chest in room.center_chests:
			if chest.wave.any(func(bot: Bot) -> bool: return is_instance_valid(bot) and not bot.is_dead):
				return "The cursed chest's wave is still alive"
	for node in get_tree().get_nodes_in_group("bots"):
		var bot := node as Bot
		if bot == null or bot.is_dead:
			continue
		if here and here.contains(bot.global_position) and bot.is_hostile(_player):
			return "Enemies in this room: clear it first"
		if bot.ai_enabled and bot.target == _player and bot.state in HUNTING:
			return "Something is hunting you"
	return ""


## Travels to `pad` if you can (travel_block()): a short fade (floors.json teleporters fade_seconds) out,
## you stand on the pad with the camera there (no pan across the floor), and a fade back in. True if it
## went.
func travel_to(pad: Node3D) -> bool:
	if travel_block(pad) != "":
		return false
	_travelling = true
	var seconds := PmcAi.number(FloorConfig.teleporters(), "fade_seconds", 0.35)
	var layer := CanvasLayer.new()
	layer.name = "TravelFade"
	layer.layer = DESCEND_LAYER
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)
	var black := ColorRect.new()
	black.color = Color.BLACK
	black.modulate.a = 0.0
	black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	black.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(black)
	var tween := layer.create_tween()
	tween.tween_property(black, "modulate:a", 1.0, seconds)
	tween.tween_callback(_arrive.bind(pad))
	tween.tween_property(black, "modulate:a", 0.0, seconds)
	tween.tween_callback(func() -> void:
		_travelling = false
		layer.queue_free())
	return true


func _arrive(pad: Node3D) -> void:
	if _player == null or _player.is_dead:
		return
	_player.global_position = pad.arrival_point()
	_player.velocity = Vector3.ZERO
	_player.reset_physics_interpolation()
	var camera := get_node_or_null("Camera3D") as TopDownCamera
	if camera:
		camera.snap()
	_see_timer = 0.0


## True on a descent's floor (ENTER RAID or RESUME; not a debug floor).
func is_run() -> bool:
	return GameState.raid.has("side") and not bool(GameState.raid.get("debug_floor", false))


## Security's report on the floor you've reached (Hideout.scout_plan(): its boss, how far in, its guards
## and AI PMCs by the station's level), in the HUD's announcement row; nothing without Security.
func _report() -> void:
	var line := Hideout.scouting_line(Hideout.scout_plan(plan))
	var hud := get_node_or_null("HUD")
	if line != "" and hud and hud.has_method("announce"):
		hud.announce("SECURITY REPORT", line, UiTheme.INFO)


## The pressure's warning: on the HUD, in the announcement row.
func _on_pressure_warned() -> void:
	var hud := get_node_or_null("HUD")
	if hud and hud.has_method("announce"):
		hud.announce("THE FLOOR KNOWS YOU'RE HERE", "Stay much longer and stronger waves come to the rooms you've cleared", UiTheme.WARNING)


## The open stairs: on a debug floor, straight down to the next floor; on a descent, the prompt.
func _on_descend_requested(who: Player) -> void:
	if bool(GameState.raid.get("debug_floor", false)):
		FloorLevel.start(plan.run_seed, plan.floor_number + 1, plan.side, _player.inventory)
		return
	if not is_run() or _raid.is_over() or who.is_dead:
		return
	var blocked := descend_block(who.inventory)
	if blocked != "":
		who.action_blocked.emit(blocked)
		return
	open_descend_prompt()


## Why you can't go down with `inventory` ("" if you can): the next tier's entry item (Lab Zero's
## keycard below floor 10) isn't on you.
func descend_block(inventory: Inventory) -> String:
	var needed := builder.floor_exit.required_item if builder.floor_exit else ""
	if needed == "" or _find_item(inventory, needed) != null:
		return ""
	return "You need a %s to go down to floor %d: the elevator's reader takes one" % [ExtractTable.item_name(needed), plan.floor_number + 1]


## The prompt before going down (modal; the raid pauses): DESCEND or STAY.
func open_descend_prompt() -> ConfirmationDialog:
	var open := get_node_or_null("DescendPrompt") as ConfirmationDialog
	if open:
		return open
	var dialog := ConfirmationDialog.new()
	dialog.name = "DescendPrompt"
	dialog.title = "Descend"
	var next := plan.floor_number + 1
	var lines: Array[String] = ["Descend to Floor %d?" % next, DESCEND_TEXT]
	if FloorConfig.theme_of(next) != plan.theme:
		lines.append("Below: %s." % str(FloorConfig.tier_of(next).get("name", "")))
	if builder.floor_exit.required_item != "":
		lines.append("Your %s is taken at the reader." % ExtractTable.item_name(builder.floor_exit.required_item))
	var report := Hideout.scouting_line(Hideout.scout_floor(plan.run_seed, next, plan.side, GameState.run.get("landmarks", []) if GameState.run.get("landmarks") is Array else []))
	if report != "":
		lines.append("Security: %s." % report)
	dialog.dialog_text = "\n".join(lines)
	dialog.ok_button_text = "DESCEND"
	dialog.cancel_button_text = "STAY"
	dialog.exclusive = true
	dialog.process_mode = Node.PROCESS_MODE_ALWAYS
	dialog.min_size = Vector2i(520, 0)
	add_child(dialog)
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	dialog.confirmed.connect(func() -> void:
		dialog.queue_free()
		descend())
	dialog.canceled.connect(func() -> void:
		dialog.queue_free()
		get_tree().paused = false)
	dialog.popup_centered()
	dialog.get_ok_button().grab_focus()
	return dialog


## Goes down (DESCEND): the next tier's entry item is taken, the run is saved at the next floor's entry
## with everything you carry and the run's tallies (FloorRun.enter_floor()), then a short fade with the
## floor's name and the next floor. False if you can't go (refused, saying why).
func descend() -> bool:
	get_tree().paused = false
	var next := plan.floor_number + 1
	if not is_run() or _raid.is_over() or _player.is_dead or builder.floor_exit == null or not builder.floor_exit.is_open or next > FloorConfig.bottom():
		return false
	var blocked := descend_block(_player.inventory)
	if blocked != "":
		_player.action_blocked.emit(blocked)
		return false
	if builder.floor_exit.required_item != "":
		_player.inventory.remove_item(_find_item(_player.inventory, builder.floor_exit.required_item))
	_raid.descending = true
	_player.on_descend()  # Relics' on_descend, before the run is saved (a resume can't run it twice).
	FloorRun.enter_floor(next, _player.inventory, _raid.carry_out())
	GameState.raid = FloorRun.raid(_player.inventory)
	$InventoryLayer.close()
	get_tree().paused = true
	var layer := CanvasLayer.new()
	layer.name = "DescendFade"
	layer.layer = DESCEND_LAYER
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)
	var black := ColorRect.new()
	black.color = Color(0, 0, 0, 0)
	black.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(black)
	var title := Label.new()
	title.name = "Title"
	title.text = FloorRun.floor_text(next).to_upper()
	title.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	UiTheme.display(title, 56)
	title.modulate.a = 0.0
	layer.add_child(title)
	var seconds := PmcAi.number(FloorRun.config(), "descend_fade_seconds", 1.2)
	var tween := layer.create_tween()
	tween.tween_property(black, "color:a", 1.0, seconds * 0.6)
	tween.parallel().tween_property(title, "modulate:a", 1.0, seconds * 0.4).set_delay(seconds * 0.3)
	tween.tween_interval(seconds * 0.4)
	tween.tween_callback(func() -> void:
		get_tree().paused = false
		get_tree().change_scene_to_file(SCENE))
	return true


## The `id` item on you (any grid, the secure container too) with the fewest uses left (a keycard the
## elevator keeps whole: the most worn one goes), or null.
static func _find_item(inventory: Inventory, id: String) -> ItemInstance:
	var found: ItemInstance = null
	for grid in inventory.grids():
		for item in grid.all_items():
			if item.data.id == id and (found == null or item.charges < found.charges):
				found = item
	return found


func _unhandled_input(event: InputEvent) -> void:
	super(event)
	var key := event as InputEventKey
	if key and key.pressed and not key.echo and key.keycode == KEY_F10 and FloorLootOverlay.allowed():
		get_viewport().set_input_as_handled()
		FloorLootOverlay.toggle(self)
		return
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
