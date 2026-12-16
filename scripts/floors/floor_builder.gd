class_name FloorBuilder
extends RefCounted
## Builds a FloorPlan into a level from world nodes (DESIGN.md §5.3): for each room its floor, its outer
## walls (in the theme's colour) with a doorway on every edge it has a door on, its template scene (the
## gray-box cover takes the theme's tint; raised platforms a lighter deck) and what its markers stand for;
## between neighbouring rooms a short passage with a Door (a locked one for a Locked Key Room, showing its
## key) or, for a Secret room, a SecretWall where the doorway would be and a dark lid over the room until
## it breaks (SecretCover); between rooms a cell or more apart a corridor through the cells between, a
## Door at each end (_build_corridor()). Markers: the Start room's arrival (SpawnPoint "Arrival"), containers
## (LootBox) and loose loot (LootPickup) with seeds from (seed, floor, room, marker), lights, the theme's
## props, flippable cover spots (placed after the bake), Supply crates, a loot room's valuables chest and
## its center chest on a lit pedestal (CenterChest: two open pedestals for a pick-one-of-two room), the Challenge
## plate and its sealed reward chest, the Wandering Trader's stand, the Boss room's BossSpawn (always
## there, guards and health by depth), stairs or elevator (FloorExit) and dormant post-boss extract, the
## extraction rooms' ExtractZones by kind, the power switch, the rooms' Scav and guard zones (ScavZone,
## seeded; a Combat room's one per kind of its wave: WaveTable.roster()) and AI PMC starts (SpawnPoint,
## side PMC), and special weapons' ammo canisters by room type (SpecialAmmoPickup), and a room's teleporter
## pad (Teleporter: at its Teleporter marker, or on the clear cross through one of its cells, away from its
## markers). Each room gets a FloorRoom node.
## The level must have Navigation/Geometry, Navigation/Loot, Doors and Rooms nodes (maps/floor.tscn):
## everything solid goes under Navigation so the runtime bake walks round it.

const SCAV_PROFILE := preload("res://data/bots/scav.tres")
const GUARD_PROFILE := preload("res://data/bots/guard.tres")
const GRID_TEXTURE := preload("res://assets/textures/prototype_grid.png")
const LIGHT_HEIGHT := 2.6
const LIGHT_RANGE := 9.0
## Metres the dark ground reaches past the rooms (out of sight of the camera).
const BACKDROP_MARGIN := 120.0
## Metres from a cell's middle a teleporter pad with no marker stands, along its clear cross.
const PAD_OFFSET := 2.6

var plan: FloorPlan
var rooms: Array[FloorRoom] = []
## A connection: {"node": Door or SecretWall (room a's end), "kind", "rooms": [a, b], "at": its middle (the
## doorway between neighbours, half way down a corridor), "nodes": [a's end, b's end] (a corridor has a
## Door at each end; neighbours share one), "ends": [a's doorway, b's doorway] (the middle of each room's
## wall gap), "path": the walkway's points from a's doorway to b's (a corridor's bend between)}.
var links: Array[Dictionary] = []
## Flippable cover to place after the bake: {"kind", "at": [x, z], "yaw"}.
var flip_spots: Array = []
var arrival: SpawnPoint
var floor_exit: FloorExit
var boss_spawn: BossSpawn
var extracts: Array[ExtractZone] = []
## The special weapons' ammo canisters placed (DESIGN.md §6.9).
var special_ammo: Array[SpecialAmmoPickup] = []
## The loot rooms' center chests (DESIGN.md §5.6; FloorLevel rolls their items).
var center_chests: Array[CenterChest] = []
## The rooms' teleporter pads (DESIGN.md §5.2; FloorLevel activates them).
var teleporters: Array[Teleporter] = []
## The floor's destructible props and hazards (DESIGN.md §5.2; _props()).
var props: Array[BreakableProp] = []
var hazards: Array[FloorHazard] = []
var build_usec := 0

var _look := {}
var _wall_color := Color.GRAY
var _half_in := 5.0
var _thick := 0.4
var _door_width := 1.8
var _wall_height := 3.0
var _geometry: Node3D
var _loot: Node3D
var _doors: Node3D
var _content: Node3D


func _init(floor_plan: FloorPlan) -> void:
	plan = floor_plan


## Builds the floor into `level`. Returns self.
func build(level: Node3D) -> FloorBuilder:
	var started := Time.get_ticks_usec()
	_geometry = _node(level, "Navigation/Geometry")
	_loot = _node(level, "Navigation/Loot")
	_doors = _node(level, "Doors")
	_content = _node(level, "Rooms")
	_look = FloorConfig.look(plan.theme)
	_wall_color = FloorConfig.color(plan.theme, "wall")
	var grid := FloorConfig.grid()
	_thick = PmcAi.number(grid, "wall_thickness", 0.4)
	_half_in = plan.cell / 2.0 - PmcAi.number(grid, "inset", 1.0)
	_door_width = PmcAi.number(grid, "door_width", 1.8)
	_wall_height = PmcAi.number(_look, "wall_height", 3.0)
	_backdrop()
	for room in plan.rooms:
		_build_room(room)
	for door in plan.doors:
		_build_link(door)
	build_usec = Time.get_ticks_usec() - started
	return self


## A seed for one roll of this floor: (run seed, floor, parts...), never 0.
func seed_of(parts: Array) -> int:
	return plan.seed_of(parts)


static func _node(level: Node3D, path: String) -> Node3D:
	var found := level.get_node_or_null(path) as Node3D
	if found:
		return found
	var parent := level if path.get_base_dir() == "" else _node(level, path.get_base_dir())
	var made := Node3D.new()
	made.name = path.get_file()
	parent.add_child(made)
	return made


## A dark ground under the whole floor (only seen between rooms; nothing stands on it).
func _backdrop() -> void:
	var rect := plan.grid_rect()
	var mesh := MeshInstance3D.new()
	mesh.name = "Backdrop"
	var plane := PlaneMesh.new()
	plane.size = Vector2(rect.size.x * plan.cell, rect.size.y * plan.cell) + Vector2.ONE * BACKDROP_MARGIN * 2.0
	mesh.mesh = plane
	mesh.material_override = _material(FloorConfig.color(plan.theme, "background").darkened(0.2), false)
	mesh.position = Vector3((rect.position.x + rect.size.x / 2.0 - 0.5) * plan.cell, -0.3, (rect.position.y + rect.size.y / 2.0 - 0.5) * plan.cell)
	_content.add_child(mesh)


func _build_room(room: Dictionary) -> void:
	var node := FloorRoom.new()
	node.name = "Room%d_%s" % [room.id, room.type]
	node.room = room
	node.cell_size = plan.cell
	node.half_inside = _half_in - _thick / 2.0
	node.position = plan.cell_centre(room.origin)
	_content.add_child(node)
	rooms.append(node)
	var floor_color := FloorConfig.color(plan.theme, "floor")
	var cells: Array = room.cells
	for at: Vector2i in cells:
		var centre := plan.cell_centre(at)
		var east := plan.cell / 2.0 if cells.has(at + Vector2i(1, 0)) else _half_in + _thick / 2.0
		var west := plan.cell / 2.0 if cells.has(at + Vector2i(-1, 0)) else _half_in + _thick / 2.0
		var south := plan.cell / 2.0 if cells.has(at + Vector2i(0, 1)) else _half_in + _thick / 2.0
		var north := plan.cell / 2.0 if cells.has(at + Vector2i(0, -1)) else _half_in + _thick / 2.0
		_slab("Floor%d_%d_%d" % [room.id, at.x, at.y], centre + Vector3((east - west) / 2.0, 0, (south - north) / 2.0),
			Vector2(east + west, south + north), floor_color)
		for side: String in RoomTemplate.SIDES:
			if not cells.has(at + RoomTemplate.SIDES[side]):
				_outer_wall(room, at, side)
	var template := load(room.template) as PackedScene if room.template != "" else null
	if template == null:
		return
	var scene := template.instantiate() as RoomTemplate
	scene.name = "Template%d" % room.id
	scene.position = plan.cell_centre(room.origin)
	for box in scene.find_children("*", "CoverBox", true, false):
		box.tint = CoverBox.COLORS[box.cover_material].lerp(_wall_color, 0.45)
	for deck in scene.find_children("*", "RaisedPlatform", true, false):  # Multi-level rooms: a lighter deck, the accent round its edge.
		deck.tint = floor_color.lightened(0.14)
		deck.edge_color = FloorConfig.color(plan.theme, "accent")
	for ramp in scene.find_children("*", "PlatformRamp", true, false):
		ramp.tint = floor_color.lightened(0.07)
	_geometry.add_child(scene)
	_markers(room, node, scene)
	_landmark(room, node)


## A room named after a landmark (DESIGN.md §5.3): a PointOfInterest over it (map_id the theme: its name
## and exploration as you walk in, quest places, its figure some floors) and its name painted on the floor.
func _landmark(room: Dictionary, node: FloorRoom) -> void:
	var id := str(room.get("landmark", ""))
	if id == "":
		return
	var rect := Rect2i(room.cells[0], Vector2i.ONE)
	for at: Vector2i in room.cells:
		rect = rect.expand(at).expand(at + Vector2i.ONE)
	var centre := plan.room_centre(int(room.id))
	var poi := PointOfInterest.new()
	poi.name = "Landmark_%s" % id
	poi.map_id = plan.theme
	poi.poi_id = id
	poi.size = Vector3((rect.size.x - 1) * plan.cell + 2.0 * _half_in, _wall_height, (rect.size.y - 1) * plan.cell + 2.0 * _half_in)
	poi.position = centre
	_content.add_child(poi)
	node.poi = poi
	var label := MapLabel.new()
	label.name = "Landmark%dName" % int(room.id)
	label.text = str(PoiTable.find(plan.theme, id).get("name", id))
	label.paint_size = 44
	label.position = centre + Vector3(0, 0, 1.2)
	_content.add_child(label)
	node.poi_label = label


## The outer wall of cell `at` on `side`: along the edge, its ends meeting the walls round the corner,
## with a doorway gap in the middle if a door or the secret wall goes there.
func _outer_wall(room: Dictionary, at: Vector2i, side: String) -> void:
	var step: Vector2i = RoomTemplate.SIDES[side]
	var along := Vector2i(absi(step.y), absi(step.x))  # Unit vector along the wall.
	var cells: Array = room.cells
	var reach := _half_in + _thick / 2.0
	var low := -(plan.cell - _half_in + _thick / 2.0) if cells.has(at - along) else -reach
	var high := (plan.cell - _half_in + _thick / 2.0) if cells.has(at + along) else reach
	var gap := _has_gap(room, at, side)
	var pieces: Array = [[low, -_door_width / 2.0], [_door_width / 2.0, high]] if gap else [[low, high]]
	var centre := plan.cell_centre(at) + Vector3(step.x, 0, step.y) * _half_in
	for piece: Array in pieces:
		var length := float(piece[1]) - float(piece[0])
		var mid := (float(piece[0]) + float(piece[1])) / 2.0
		var offset := Vector3(along.x, 0, along.y) * mid
		var size := Vector3(length if along.x == 1 else _thick, _wall_height, _thick if along.x == 1 else length)
		_wall("Wall%d_%d_%d_%s_%d" % [room.id, at.x, at.y, side, pieces.find(piece)], centre + offset, size, _wall_color)
	if bool(_look.get("outdoor", false)):
		_tree_line(centre, along, low, high, gap)


## True if a door or a secret wall sits on cell `at`'s `side`.
func _has_gap(room: Dictionary, at: Vector2i, side: String) -> bool:
	for door_id: int in room.doors:
		var door := plan.doors[door_id]
		if plan.door_cell(door, int(room.id)) == at and plan.door_step(door, int(room.id)) == RoomTemplate.SIDES[side]:
			return true
	return false


## Tree crowns along an outdoor theme's wall (they only look like a forest edge).
func _tree_line(centre: Vector3, along: Vector2i, low: float, high: float, gap: bool) -> void:
	var at := low + 1.0
	var crown := FloorConfig.color(plan.theme, "wall").darkened(0.15)
	while at < high - 0.5:
		if not gap or absf(at) > _door_width / 2.0 + 0.8:
			var tree := MeshInstance3D.new()
			var cone := CylinderMesh.new()
			cone.top_radius = 0.0
			cone.bottom_radius = 1.0 + 0.25 * (int(absf(at) * 3.0) % 3)
			cone.height = 2.4
			tree.mesh = cone
			tree.material_override = _material(crown.lightened(0.06 * (int(absf(at)) % 3)), false)
			tree.position = centre + Vector3(along.x, 0, along.y) * at + Vector3.UP * (_wall_height + 1.0)
			_content.add_child(tree)
		at += 2.2


## What the template's markers stand for, in this room.
func _markers(room: Dictionary, node: FloorRoom, scene: RoomTemplate) -> void:
	var type: String = room.type
	var enemy_points: Array[Vector3] = []
	var count := {}
	var has_light := false
	var marked: Array[Vector3] = []
	var marks: Array[Dictionary] = []  # Every marker but the lights, props and hazards: {"kind", "at"} (_props()).
	var prop_marks: Array[Dictionary] = []
	var flip_marks: Array[Dictionary] = []
	var flips_before := flip_spots.size()
	var prop_markers := RoomProps.prop_markers()
	for marker in scene.find_children("*", "Marker3D", true, false):
		var kind := RoomTemplate.marker_kind(str(marker.name))
		var xform: Transform3D = scene.transform * (marker as Node3D).transform
		if kind == RoomProps.HAZARD_MARKER or kind in prop_markers:  # Placed with the room's roll (_props()).
			prop_marks.append({"kind": kind, "name": str(marker.name), "at": xform.origin})
			continue
		var index := int(count.get(kind, 0))
		count[kind] = index + 1
		if not kind in ["Light", "Enemy"]:
			marked.append(xform.origin)
		if kind != "Light":
			marks.append({"kind": kind, "at": xform.origin})
		if kind in ["FlipTable", "FlipCrate"]:
			flip_marks.append({"kind": "table" if kind == "FlipTable" else "crate", "name": str(marker.name), "at": [xform.origin.x, xform.origin.z],
				"yaw": rad_to_deg(xform.basis.get_euler().y)})
		match kind:
			"Teleporter":
				if bool(room.get("teleporter", false)) and node.teleporter == null:
					_teleporter(room, node, xform.origin)
			"Spawn":
				if type == "start" and arrival == null:
					arrival = SpawnPoint.new()
					arrival.name = "Arrival"
					arrival.transform = xform
					_content.add_child(arrival)
			"Enemy":
				enemy_points.append(xform.origin)
			"Container":
				_loot_spot(room, node, str(marker.name), index, xform)
			"Loose":
				var loose := FloorLoot.spot(plan, room, str(marker.name), index)
				var pickup := LootPickup.new()
				pickup.name = "Loose%d_%d" % [room.id, index]
				pickup.loot_seed = loose.seed
				pickup.loot_rules = loose.rules
				pickup.transform = xform
				_content.add_child(pickup)
				node.pickups.append(pickup)
			"Light":
				has_light = true
				_light(xform.origin)
			"Prop":
				_prop(xform, room.id, index)
			"FlipTable", "FlipCrate":  # The theme's chance and kinds (flip_cover.json themes).
				var flip := FlipCover.floor_kind(plan.theme, "table" if kind == "FlipTable" else "crate", seed_of(["flip", room.id, str(marker.name)]))
				if flip != "":
					flip_spots.append({"kind": flip, "at": [xform.origin.x, xform.origin.z], "yaw": rad_to_deg(xform.basis.get_euler().y),
						"marker": "table" if kind == "FlipTable" else "crate"})
			"Supply", "Chest":
				if _loot_spot(room, node, str(marker.name), index, xform):
					_spot(node, kind, xform.origin)
			"Pedestal":
				if type == "treasure" and node.center_chests.is_empty():
					_center_chests(room, node, xform)
			"Trader":
				if type == "trader" and node.trader_stand == null:
					node.trader_stand = _trader_stand(xform, room.id)
					_spot(node, kind, xform.origin)
			"Plate":
				if type == "challenge":
					_plate(xform.origin)
					_spot(node, kind, xform.origin)
			"Boss":
				if type == "boss":
					_boss(room, node, scene, xform)
			"Stairs":
				if type == "boss":
					_stairs(xform)
					node.floor_exit = floor_exit
			"BossExtract":
				if type == "boss":
					var zone := _extract(room, node, xform.origin, {"name": "Way out", "type": "always"})
					zone.floor_kind = "boss"
					zone.dormant = true
					zone.visible = false
					zone.monitoring = false
					if floor_exit:
						floor_exit.extract = zone
			"Extract":
				if room.extract in ["always", "conditional", "hidden"] and not node.extracts.any(func(zone: ExtractZone) -> bool: return not zone.dormant):
					_extract(room, node, xform.origin, _extract_rules(room, scene))
			"PowerSwitch":
				if room.power_switch:
					_power_switch(xform)
	if type == "treasure" and node.center_chests.is_empty():  # A template without a Pedestal: off the middle.
		_center_chests(room, node, Transform3D(Basis.IDENTITY, plan.room_centre(room.id) + Vector3(0, 0, -1.4)))
	if room.extract in ["always", "conditional", "hidden"] and node.extracts.is_empty():
		_extract(room, node, plan.room_centre(room.id), _extract_rules(room, scene))
	if room.power_switch and not count.has("PowerSwitch"):
		_power_switch(Transform3D(Basis.IDENTITY, plan.cell_centre(room.origin) + Vector3(-1.3, 0, -_half_in + _thick / 2.0 + 0.15)))
	if bool(room.get("teleporter", false)) and node.teleporter == null:
		_teleporter(room, node, _clear_spot(room, marked))
	if not has_light:
		for at: Vector2i in room.cells:
			_light(plan.cell_centre(at))
	if enemy_points.is_empty():
		enemy_points.append(plan.room_centre(room.id))
	node.enemy_points = enemy_points
	_special_ammo(room, enemy_points[0])
	if type == "combat" and str(room.get("wave", "")) != "":  # Its wave's kinds, as many as the floor's row says.
		var labels: Array[String] = []
		for part in WaveTable.roster(str(room.wave), int(room.enemies), int(room.guards)):
			var label := WaveTable.label_of(part.kind, bool(part.guard))
			if label in labels:
				label += str(labels.size())
			labels.append(label)
			node.zones.append(_zone(room, label, WaveTable.profile_of(part.kind), int(part.count), enemy_points))
	else:
		if int(room.enemies) > 0:
			node.zones.append(_zone(room, "Scavs", SCAV_PROFILE, int(room.enemies), enemy_points))
		if int(room.guards) > 0 and type != "boss":
			node.zones.append(_zone(room, "Guards", GUARD_PROFILE, int(room.guards), enemy_points))
	if room.pmc_spawn:  # On a cell's clear cross away from what the room put down (not on its chest or pad).
		var avoid := marked.duplicate()
		if node.teleporter:
			avoid.append(node.teleporter.position)
		var start := SpawnPoint.new()
		start.name = "PmcStart%d" % room.id
		start.side = "PMC"
		start.position = _clear_spot(room, avoid)
		_content.add_child(start)
		marks.append({"kind": "Spawn", "at": start.position})
	if node.teleporter:
		marks.append({"kind": "Teleporter", "at": node.teleporter.position})
	var space := _room_space(room, scene, marks)
	_owed_flip(room, node, flip_marks, flips_before, space)
	if RoomProps.enabled:
		_props(room, node, space, prop_marks)


## Room `room`'s teleporter pad at `at` (DESIGN.md §5.2).
func _teleporter(room: Dictionary, node: FloorRoom, at: Vector3) -> void:
	var pad := Teleporter.new()
	pad.name = "Teleporter%d" % room.id
	pad.room_id = room.id
	pad.position = Vector3(at.x, 0.0, at.z)
	_content.add_child(pad)
	node.teleporter = pad
	teleporters.append(pad)


## A spot for a pad with no marker: on the clear cross through one of the room's cells (a template keeps
## its cells' middles clear: RoomTemplate), PAD_OFFSET from the cell's middle, the one farthest from what
## the room's markers put down and its middle (where an extract or chest goes without a marker).
func _clear_spot(room: Dictionary, marked: Array[Vector3]) -> Vector3:
	var avoid := marked.duplicate()
	avoid.append(plan.room_centre(room.id))
	var best := plan.room_centre(room.id)
	var best_gap := -1.0
	for at: Vector2i in room.cells:
		for step: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD]:
			var spot := plan.cell_centre(at) + step * PAD_OFFSET
			var gap := 1000.0
			for point: Vector3 in avoid:
				gap = minf(gap, Vector2(point.x - spot.x, point.z - spot.z).length())
			if gap > best_gap + 0.01:
				best_gap = gap
				best = spot
	return best


# --- Props, hazards and the flippable cover a room is owed (DESIGN.md §5.2, §13.3.1; plan E22c) ---------

## Markers whose things are bigger than a point: metres more a prop or hazard keeps from them.
const MARK_REACH := {"Extract": 1.7, "BossExtract": 1.7, "Stairs": 1.8, "Trader": 1.0, "Boss": 1.4, "Plate": 1.2,
	"Teleporter": 1.3, "Pedestal": 0.9, "Chest": 0.6, "Supply": 0.6, "Container": 0.6, "PowerSwitch": 0.5}


## What's in room `room` that its props, hazards and owed flippable cover keep clear of (RoomProps clear):
## {"blocked": [Rect2: cover, decks, ramps, a theme prop's box, grown by clear "cover"], "marks": [{"at":
## Vector2, "reach"}: every marker, the PMC start and the pad], "diagonals": [Vector2: the extra spawn
## spots on each cell's diagonals], "placed": [Rect2: its flippable cover, then the props placed],
## "hazards": [Rect2]}.
func _room_space(room: Dictionary, scene: RoomTemplate, marks: Array[Dictionary]) -> Dictionary:
	var blocked: Array[Rect2] = []
	var cover := RoomProps.clear("cover", 0.45)
	for box: CoverBox in scene.find_children("*", "CoverBox", true, false):
		blocked.append(_flat_box(scene.transform * box.transform, box.size).grow(cover))
	for node in scene.find_children("*", "RaisedPlatform", true, false) + scene.find_children("*", "PlatformRamp", true, false):
		var rect: Rect2 = node.footprint()
		blocked.append(Rect2(rect.position + Vector2(scene.position.x, scene.position.z), rect.size).grow(cover))
	var theme_reach := 0.0
	for entry: Variant in _look.get("props", []):
		var size: Array = PmcAi.dict(entry).get("size", [1, 1, 1])
		theme_reach = maxf(theme_reach, maxf(float(size[0]), float(size[2])) / 2.0)
	var points: Array[Dictionary] = []
	for mark in marks:
		var kind := str(mark.kind)
		var at: Vector3 = mark.at
		if kind in ["FlipTable", "FlipCrate"]:
			continue  # Its cover's own box (below).
		if kind == "Prop":
			blocked.append(Rect2(Vector2(at.x, at.z) - Vector2.ONE * theme_reach, Vector2.ONE * theme_reach * 2.0).grow(cover))
			continue
		points.append({"at": Vector2(at.x, at.z), "reach": float(MARK_REACH.get(kind, 0.0))})
	var placed: Array[Rect2] = []
	for spot: Dictionary in flip_spots:
		var at: Array = spot.at
		if (room.cells as Array).has(Vector2i(roundi(float(at[0]) / plan.cell), roundi(float(at[1]) / plan.cell))):
			placed.append(_flip_rect(spot))
	var diagonals: Array[Vector2] = []
	var spread := PmcAi.number(CombatRooms.markers(), "spread", 2.6)
	for at: Vector2i in room.cells:
		var middle := plan.cell_centre(at)
		for corner: Vector2 in [Vector2(1, 1), Vector2(1, -1), Vector2(-1, 1), Vector2(-1, -1)]:
			diagonals.append(Vector2(middle.x, middle.z) + corner * spread)
	return {"blocked": blocked, "marks": points, "diagonals": diagonals, "placed": placed, "hazards": [] as Array[Rect2]}


## The flat box (XZ) a box of `size` at `xform` covers.
static func _flat_box(xform: Transform3D, size: Vector3) -> Rect2:
	var rect := Rect2(Vector2(xform.origin.x, xform.origin.z), Vector2.ZERO)
	for corner: Vector3 in [Vector3(1, 0, 1), Vector3(1, 0, -1), Vector3(-1, 0, 1), Vector3(-1, 0, -1)]:
		var at := xform * (corner * size / 2.0)
		rect = rect.expand(Vector2(at.x, at.z))
	return rect


## The flat box a flippable cover spot ({"kind", "at", "yaw"}) stands on, upright.
static func _flip_rect(spot: Dictionary) -> Rect2:
	var size: Array = FlipCover.kind_entry(str(spot.kind)).get("upright", [1.6, 0.78, 0.9])
	var at: Array = spot.at
	return _flat_box(Transform3D(Basis(Vector3.UP, deg_to_rad(float(spot.get("yaw", 0.0)))), Vector3(float(at[0]), 0.0, float(at[1]))),
		Vector3(float(size[0]), 0.0, float(size[2])))


## True if a footprint `rect` in room `room` is free for a `what` ("prop", "hazard" or "cover"): off each
## cell's clear cross and inside its walls, clear of `space`'s cover, markers, diagonal spawn spots (not a
## hazard: RoomFight never uses a spot in one), props placed and hazards.
func _free(room: Dictionary, rect: Rect2, what: String, space: Dictionary) -> bool:
	var cross := RoomProps.clear("cross", 1.5)
	var inside := _half_in - _thick / 2.0 - RoomProps.clear("wall", 0.25)
	var centre := rect.get_center()
	var cell := Vector2i(roundi(centre.x / plan.cell), roundi(centre.y / plan.cell))
	if not (room.cells as Array).has(cell):
		return false
	var offset := centre - Vector2(cell) * plan.cell
	var half := rect.size / 2.0
	if absf(offset.x) - half.x < cross or absf(offset.y) - half.y < cross or absf(offset.x) + half.x > inside or absf(offset.y) + half.y > inside:
		return false
	for box: Rect2 in space.blocked:
		if box.intersects(rect):
			return false
	var keep := RoomProps.clear("hazard_marker", 0.7) if what == "hazard" else RoomProps.clear("marker", 1.3)
	for mark: Dictionary in space.marks:
		if _gap(rect, mark.at) < keep + float(mark.reach):
			return false
	if what != "hazard":
		for spot: Vector2 in space.diagonals:
			if _gap(rect, spot) < RoomProps.clear("spread", 1.3):
				return false
	var between := RoomProps.clear("hazard_gap", 0.5) if what == "hazard" else RoomProps.clear("between", 0.25)
	for other: Rect2 in space.placed:
		if other.grow(between).intersects(rect):
			return false
	for other: Rect2 in space.hazards:
		if other.grow(RoomProps.clear("hazard_gap", 0.5)).intersects(rect):
			return false
	return true


## How far `point` is from `rect` (0 inside it).
static func _gap(rect: Rect2, point: Vector2) -> float:
	return Vector2(maxf(maxf(rect.position.x - point.x, point.x - rect.end.x), 0.0), maxf(maxf(rect.position.y - point.y, point.y - rect.end.y), 0.0)).length()


## The prop spots of room `room` (RoomProps spots: each cell's quadrants), in a seeded order.
func _prop_spots(room: Dictionary, rng: RandomNumberGenerator) -> Array[Vector2]:
	var offsets: Array = RoomProps.config().get("spots", [1.95, 3.05, 4.15])
	var result: Array[Vector2] = []
	for at: Vector2i in room.cells:
		var middle := Vector2(at) * plan.cell
		for x: Variant in offsets:
			for z: Variant in offsets:
				for corner: Vector2 in [Vector2(1, 1), Vector2(1, -1), Vector2(-1, 1), Vector2(-1, -1)]:
					result.append(middle + corner * Vector2(float(x), float(z)))
	_shuffle_spots(result, rng)
	return result


func _shuffle_spots(spots: Array[Vector2], rng: RandomNumberGenerator) -> void:
	for i in range(spots.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var swap := spots[i]
		spots[i] = spots[j]
		spots[j] = swap


## The flippable cover room `room` is owed (flip_cover.json rooms: at least one, but in the types it
## leaves out; DESIGN.md §13.3.1). First the room's own spots (added since `flips_before`) are made to fit:
## a rolled kind that won't (a table where only a crate goes) becomes its marker's kind, or goes. With
## none left, the first of its FlipTable / FlipCrate spots (`flip_marks`) that a kind fits gets one
## whatever the theme's chance; with none, a free spot of the room (_free()) gets the theme's kind, or
## another that fits.
func _owed_flip(room: Dictionary, node: FloorRoom, flip_marks: Array[Dictionary], flips_before: int, space: Dictionary) -> void:
	var mine := flip_spots.slice(flips_before)
	for spot: Dictionary in mine:
		if not _flip_fits(node, spot, space):
			spot.kind = str(spot.get("marker", spot.kind))
			if not _flip_fits(node, spot, space):
				flip_spots.erase(spot)
				(space.placed as Array[Rect2]).erase(_flip_rect(spot))
	if flip_spots.size() > flips_before or FlipCover.room_minimum(str(room.type)) <= 0:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_of(["flip_owed", room.id])
	var rolled := FlipCover.floor_kind(plan.theme, "crate", rng.randi(), true)
	var kinds: Array[String] = [rolled]
	for kind in FlipCover.KINDS:
		if not kind in kinds:
			kinds.append(kind)
	var spot := {}
	for mark in flip_marks:
		for kind in [FlipCover.floor_kind(plan.theme, str(mark.kind), seed_of(["flip", room.id, str(mark.name)]), true), str(mark.kind)]:
			var candidate := {"kind": kind, "at": mark.at, "yaw": mark.yaw}
			if spot.is_empty() and _flip_fits(node, candidate, space):
				spot = candidate
	if spot.is_empty():
		var spots := _prop_spots(room, rng)
		for kind in kinds:
			for at in spots:
				for yaw: float in [0.0, 90.0]:
					var candidate := {"kind": kind, "at": [at.x, at.y], "yaw": yaw}
					if spot.is_empty() and _free(room, _flip_rect(candidate), "cover", space):
						spot = candidate
			if not spot.is_empty():
				break
	if spot.is_empty():
		push_warning("Floor %d room %d (%s): no free spot for its flippable cover" % [plan.floor_number, room.id, room.template_name])
		return
	flip_spots.append(spot)
	(space.placed as Array[Rect2]).append(_flip_rect(spot))


## True if flippable cover `spot` stands inside room `node`'s walls, clear of its cover, decks and ramps.
func _flip_fits(node: FloorRoom, spot: Dictionary, space: Dictionary) -> bool:
	var rect := _flip_rect(spot)
	for corner: Vector2 in [rect.position, rect.end, Vector2(rect.position.x, rect.end.y), Vector2(rect.end.x, rect.position.y)]:
		if not node.contains(Vector3(corner.x, 0.0, corner.y), 0.05):
			return false
	var cover := RoomProps.clear("cover", 0.2)
	for box: Rect2 in space.blocked:
		if box.grow(-cover).intersects(rect):
			return false
	return true


## Room `room`'s destructible props and hazards (DESIGN.md §5.2 "Props and hazards"; RoomProps): its
## template's prop markers (Barrel, JunkCrate) and Hazard_<kind> markers first (a hazard only from its
## first floor), then the rest of its roll (RoomProps.roll(): at least as many props, as many hazards) on
## free spots (_free()): a cluster's barrels side by side, hazards on each cell's quadrant middles
## (hazard_spot). Each prop's drops are seeded by the floor, the room and the prop; each hazard starts at
## a seeded point of its cycle and is baked out of the navigation mesh (the AI walk round it).
func _props(room: Dictionary, node: FloorRoom, space: Dictionary, prop_marks: Array[Dictionary]) -> void:
	var roll := RoomProps.roll(plan, room)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_of(["prop_spots", room.id])
	var made := 0
	var hazards_made := 0
	for mark in prop_marks:
		var at: Vector3 = mark.at
		if str(mark.kind) == RoomProps.HAZARD_MARKER:
			var hazard_kind := RoomProps.hazard_of_marker(str(mark.name))
			if RoomProps.hazard_on(hazard_kind, plan.floor_number):
				_hazard(room, node, hazard_kind, Vector2(at.x, at.z), hazards_made, rng, space)
				hazards_made += 1
		else:
			_breakable(room, node, RoomProps.prop_of_marker(str(mark.kind)), Vector2(at.x, at.z), made, space)
			made += 1
	var narrowest := INF
	for id: String in RoomProps.props():
		narrowest = minf(narrowest, minf(RoomProps.size_of(id).x, RoomProps.size_of(id).z) / 2.0)
	var spots := _prop_spots(room, rng).filter(func(at: Vector2) -> bool:  # Once, against what's there already.
		return _free(room, Rect2(at - Vector2.ONE * narrowest, Vector2.ONE * narrowest * 2.0), "prop", space))
	for group: Array in roll.props:
		if made >= int(roll.count):
			break
		var first := Vector2.INF
		for kind: String in group:
			var size := RoomProps.size_of(kind)
			var half := Vector2(size.x, size.z) / 2.0
			var best := Vector2.INF
			for at in spots:  # A cluster's next one: the free spot nearest the first.
				if not _free(room, Rect2(at - half, half * 2.0), "prop", space):
					continue
				if first == Vector2.INF:
					best = at
					break
				if best == Vector2.INF or at.distance_to(first) < best.distance_to(first):
					best = at
			if best == Vector2.INF or (first != Vector2.INF and best.distance_to(first) > 2.4):
				break
			if first == Vector2.INF:
				first = best
			_breakable(room, node, kind, best, made, space)
			made += 1
	var hazard_spots: Array[Vector2] = []
	var offset := PmcAi.number(RoomProps.config(), "hazard_spot", 3.15)
	for at: Vector2i in room.cells:
		for corner: Vector2 in [Vector2(1, 1), Vector2(1, -1), Vector2(-1, 1), Vector2(-1, -1)]:
			hazard_spots.append(Vector2(at) * plan.cell + corner * offset)
	_shuffle_spots(hazard_spots, rng)
	for kind: String in roll.hazards:
		if hazards_made >= (roll.hazards as Array).size():
			break
		var half := RoomProps.hazard_half(kind)
		for at in hazard_spots:
			if _free(room, Rect2(at - Vector2.ONE * half, Vector2.ONE * half * 2.0), "hazard", space):
				_hazard(room, node, kind, at, hazards_made, rng, space)
				hazards_made += 1
				break


func _breakable(room: Dictionary, node: FloorRoom, kind: String, at: Vector2, index: int, space: Dictionary) -> void:
	if kind == "":
		return
	var prop := BreakableProp.new()
	prop.name = "%s%d_%d" % [kind.to_pascal_case(), room.id, index]
	prop.kind = kind
	prop.loot_seed = seed_of(["junk", room.id, index])
	prop.position = Vector3(at.x, 0.0, at.y)
	prop.rotation.y = deg_to_rad(float(seed_of(["prop_turn", room.id, index]) % 4) * 90.0) if str(RoomProps.prop(kind).get("look", "")) != "barrel" else 0.0
	_geometry.add_child(prop)
	node.props.append(prop)
	props.append(prop)
	var size := RoomProps.size_of(kind)
	(space.placed as Array[Rect2]).append(Rect2(at - Vector2(size.x, size.z) / 2.0, Vector2(size.x, size.z)))


func _hazard(room: Dictionary, node: FloorRoom, kind: String, at: Vector2, index: int, rng: RandomNumberGenerator, space: Dictionary) -> void:
	var hazard := FloorHazard.new()
	hazard.name = "Hazard%d_%d_%s" % [room.id, index, kind]
	hazard.kind = kind
	var cycle := PmcAi.dict(RoomProps.hazard(kind).get("cycle"))
	hazard.offset = rng.randf() * (PmcAi.number(cycle, "off", 0.0) + PmcAi.number(cycle, "tell", 0.0) + PmcAi.number(cycle, "on", 0.0))
	hazard.position = Vector3(at.x, 0.0, at.y)
	var half := RoomProps.hazard_half(kind)
	var obstacle := NavigationObstacle3D.new()  # Baked out of the navigation mesh: the AI walk round it.
	obstacle.name = "NavHole"
	obstacle.avoidance_enabled = false
	obstacle.affect_navigation_mesh = true
	obstacle.height = 2.0
	var outline := PackedVector3Array()
	if str(RoomProps.hazard(kind).get("shape", "disc")) == "square":
		outline = PackedVector3Array([Vector3(-half, 0, -half), Vector3(half, 0, -half), Vector3(half, 0, half), Vector3(-half, 0, half)])
	else:
		for i in 12:
			outline.append(Vector3(cos(TAU * i / 12.0), 0.0, sin(TAU * i / 12.0)) * half / cos(PI / 12.0))
	obstacle.vertices = outline
	hazard.add_child(obstacle)
	_geometry.add_child(hazard)
	node.hazards.append(hazard)
	hazards.append(hazard)
	(space.hazards as Array[Rect2]).append(Rect2(at - Vector2.ONE * half, Vector2.ONE * half * 2.0))


## A loot room's center chest on its lit pedestal at `xform` (DESIGN.md §5.6), of the room's tier and twist
## (LootRooms.room_roll(): the plan's chest_tier and twist), or a pick-one-of-two room's two open pedestals
## PAIR_SPREAD either side along the marker's X. Each faces the camera whatever the marker's turn. Its item
## is rolled when the floor is entered (FloorLevel).
func _center_chests(room: Dictionary, node: FloorRoom, xform: Transform3D) -> void:
	var tier := str(room.get("chest_tier", ""))
	if tier == "":
		return
	var twist := str(room.get("twist", ""))
	var spots: Array[Vector3] = [xform.origin]
	if twist == "pick_two":
		var side := xform.basis.x.normalized() * CenterChest.PAIR_SPREAD
		spots = [xform.origin - side, xform.origin + side]
	var made: Array[CenterChest] = []
	for i in spots.size():
		var chest := CenterChest.new()
		chest.name = "CenterChest%d_%d" % [room.id, i]
		chest.tier_id = tier
		chest.twist = twist
		chest.room_id = room.id
		chest.index = i
		chest.floor_number = plan.floor_number
		chest.floor_key = LootRooms.floor_key(plan.floor_number) if LootRooms.lock_of(tier) == "key" else ""
		chest.wrecks_if_shot = LootRooms.shot_destroys(plan, room.id, i)
		chest.position = spots[i]
		_loot.add_child(chest)
		made.append(chest)
	if made.size() == 2:
		made[0].partner = made[1]
		made[1].partner = made[0]
	node.center_chests.append_array(made)
	center_chests.append_array(made)
	_spot(node, "Pedestal", xform.origin)


## An ammo canister for special weapons in `room` at `at` (one of its enemy markers), by its type's chance
## (SpecialWeapons.canister_chance(), DESIGN.md §6.9), seeded by the floor.
func _special_ammo(room: Dictionary, at: Vector3) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_of(["special_ammo", room.id])
	if rng.randf() >= SpecialWeapons.canister_chance(str(room.type)):
		return
	var canister := SpecialAmmoPickup.new()
	canister.name = "SpecialAmmo%d" % room.id
	canister.position = at + Vector3(0.6, 0.0, 0.6)
	_content.add_child(canister)
	special_ammo.append(canister)


func _spot(node: FloorRoom, kind: String, at: Vector3) -> void:
	if not node.spots.has(kind):
		node.spots[kind] = []
	node.spots[kind].append(at)


## The container a loot marker stands for in `room` (FloorLoot.spot(): its type, seed and the floor's
## rules), or null if it's nothing here. A sealed one (the Challenge reward chest) is the room's `chest`.
func _loot_spot(room: Dictionary, node: FloorRoom, marker_name: String, index: int, xform: Transform3D) -> LootBox:
	var found := FloorLoot.spot(plan, room, marker_name, index)
	if found.is_empty():
		return null
	var box := LootBox.new()
	box.name = "Box_%s_%d_%d" % [found.kind, room.id, index]
	box.container = FloorLoot.container(str(found.container))
	box.loot_seed = found.seed
	box.loot_rules = found.rules
	box.room_id = room.id
	box.sealed = found.sealed
	box.transform = xform
	_loot.add_child(box)
	node.boxes.append(box)
	if found.kind in ["valuables", "reward"]:
		node.chest = box
	return box


func _light(at: Vector3) -> void:
	var light := OmniLight3D.new()
	light.light_color = FloorConfig.color(plan.theme, "light", Color.WHITE)
	light.light_energy = PmcAi.number(_look, "light_energy", 1.2)
	light.omni_range = LIGHT_RANGE
	light.position = at + Vector3.UP * LIGHT_HEIGHT
	_content.add_child(light)


## One of the theme's props at a Prop marker, picked by the floor's seed.
func _prop(xform: Transform3D, room_id: int, index: int) -> void:
	var props: Array = _look.get("props", [])
	if props.is_empty():
		return
	var entry := PmcAi.dict(props[seed_of(["prop", room_id, index]) % props.size()])
	var size_list: Array = entry.get("size", [1, 1, 1])
	var size := Vector3(float(size_list[0]), float(size_list[1]), float(size_list[2]))
	var colors: Array = entry.get("color", [0.5, 0.5, 0.5])
	var color := Color(float(colors[0]), float(colors[1]), float(colors[2]))
	if str(entry.get("shape", "box")) == "box":
		var box := CoverBox.new()
		box.name = "Prop%d_%d" % [room_id, index]
		box.size = size
		box.cover_material = CoverBox.CoverMaterial.METAL if size.y > 1.4 else CoverBox.CoverMaterial.WOOD
		box.tint = color
		box.transform = Transform3D(xform.basis, xform.origin + Vector3.UP * size.y / 2.0)
		_geometry.add_child(box)
		return
	var body := StaticBody3D.new()
	body.name = "Prop%d_%d" % [room_id, index]
	body.set_meta("cover_material", CoverBox.CoverMaterial.METAL)
	var shape := CollisionShape3D.new()
	var cylinder := CylinderShape3D.new()
	cylinder.radius = size.x / 2.0
	cylinder.height = size.y
	shape.shape = cylinder
	body.add_child(shape)
	var mesh := MeshInstance3D.new()
	var cylinder_mesh := CylinderMesh.new()
	cylinder_mesh.top_radius = size.x / 2.0
	cylinder_mesh.bottom_radius = size.x / 2.0
	cylinder_mesh.height = size.y
	mesh.mesh = cylinder_mesh
	mesh.material_override = _material(color, false)
	body.add_child(mesh)
	body.position = xform.origin + Vector3.UP * size.y / 2.0
	_geometry.add_child(body)


## The Wandering Trader at the Trader marker, his goods and barters rolled now (seeded by the room).
func _trader_stand(xform: Transform3D, room_id: int) -> WanderingTraderStand:
	var stand := WanderingTraderStand.new()
	stand.name = "TraderStand"
	stand.transform = xform
	stand.color = FloorConfig.color(plan.theme, "accent")
	stand.trader = WanderingTrader.make(plan, room_id)
	_content.add_child(stand)
	return stand


## The Challenge room's plate: a flat ring you step on.
func _plate(at: Vector3) -> void:
	var plate := MeshInstance3D.new()
	plate.name = "ChallengePlate"
	var disc := CylinderMesh.new()
	disc.top_radius = 1.0
	disc.bottom_radius = 1.0
	disc.height = 0.04
	plate.mesh = disc
	var material := _material(Color(0.9, 0.25, 0.2), false)
	material.emission_enabled = true
	material.emission = Color(0.9, 0.25, 0.2) * 0.4
	plate.material_override = material
	plate.position = at + Vector3.UP * 0.03
	_content.add_child(plate)


func _boss(room: Dictionary, node: FloorRoom, scene: RoomTemplate, xform: Transform3D) -> void:
	boss_spawn = BossSpawn.new()
	boss_spawn.name = "BossSpawn"
	boss_spawn.map_id = plan.theme
	boss_spawn.always = true
	boss_spawn.guard_count = int(room.guards)
	boss_spawn.health_scale = PmcAi.number(plan.scaling, "boss_health", 1.0)
	boss_spawn.spawn_seed = seed_of(["boss"])
	boss_spawn.extra_loot = PackedStringArray(FloorLoot.boss_keys(plan))
	boss_spawn.special_floor = plan.floor_number
	boss_spawn.transform = xform
	var index := 0
	for marker in scene.find_children("Guard*", "Marker3D", true, false):
		var haunt := Marker3D.new()
		haunt.name = "Haunt%d" % (index + 1)
		haunt.transform = xform.affine_inverse() * scene.transform * (marker as Node3D).transform
		boss_spawn.add_child(haunt)
		index += 1
	_content.add_child(boss_spawn)
	node.boss_spawn = boss_spawn


func _stairs(xform: Transform3D) -> void:
	floor_exit = FloorExit.new()
	floor_exit.name = "FloorExit"
	floor_exit.kind = str(plan.tier.get("exit", "stairs"))
	floor_exit.has_stairs = plan.floor_number < FloorConfig.bottom()
	floor_exit.next_floor = plan.floor_number + 1
	floor_exit.required_item = str(FloorConfig.tier_of(plan.floor_number + 1).get("entry_item", "")) \
		if FloorConfig.theme_of(plan.floor_number + 1) != plan.theme else ""
	floor_exit.transform = xform
	floor_exit.boss_spawn = boss_spawn
	_geometry.add_child(floor_exit)


## The extract rules of an extraction room (ExtractZone.configure()).
func _extract_rules(room: Dictionary, scene: RoomTemplate) -> Dictionary:
	var name := scene.display_name
	match str(room.extract):
		"hidden":
			return {"name": "Hidden exit", "type": "always"}
		"conditional":
			var condition: Dictionary = room.condition
			match str(condition.get("kind", "")):
				"pay":
					return {"name": "%s (paid)" % name, "type": "conditional", "price": int(condition.price)}
				"item":
					return {"name": "%s (supplies)" % name, "type": "conditional", "item": str(condition.item), "consumes": true}
				"power":
					return {"name": "%s (power)" % name, "type": "conditional", "power": true}
	return {"name": name, "type": "always"}


func _extract(room: Dictionary, node: FloorRoom, at: Vector3, rules: Dictionary) -> ExtractZone:
	var zone := ExtractZone.new()
	zone.name = "Extract%d_%d" % [room.id, node.extracts.size()]
	zone.configure(rules)
	zone.extract_name = str(rules.name)
	zone.floor_kind = str(room.condition.get("kind", "pay")) if room.extract == "conditional" else str(room.extract)
	zone.radius = PmcAi.number(FloorConfig.extraction(), "radius", 1.8)
	zone.found = false
	zone.position = at
	_content.add_child(zone)
	node.extracts.append(zone)
	extracts.append(zone)
	return zone


func _power_switch(xform: Transform3D) -> void:
	var switch := PowerSwitch.new()
	switch.name = "PowerSwitch"
	switch.switch_name = "Floor power switch"
	switch.transform = xform
	_content.add_child(switch)


func _zone(room: Dictionary, label: String, profile: BotProfile, count: int, points: Array[Vector3]) -> ScavZone:
	var zone := ScavZone.new()
	zone.name = "Room%d_%s" % [room.id, label]
	zone.zone_name = "%s %d" % [str(room.type).capitalize(), room.id]
	zone.profile = profile
	zone.count = count
	zone.spawn_seed = seed_of([label, room.id])
	zone.dormant = true  # Woken when you come into the room or one next to it (FloorLevel); a Combat room's by its fight.
	for point in points:
		var marker := Marker3D.new()
		marker.position = point
		zone.add_child(marker)
	_content.add_child(zone)
	return zone


## A door (or the secret wall) and the corridor between two rooms.
func _build_link(door: Dictionary) -> void:
	if not (door.get("path", []) as Array).is_empty():
		_build_corridor(door)
		return
	var a: int = door.rooms[0]
	var b: int = door.rooms[1]
	var cell_a: Vector2i = door.cells[0]
	var step: Vector2i = door.cells[1] - cell_a
	var dir := Vector3(step.x, 0, step.y)
	var across := Vector3(absf(dir.z), 0, absf(dir.x))
	var at := plan.cell_centre(cell_a) + dir * _half_in
	var middle := plan.cell_centre(cell_a) + dir * plan.cell / 2.0
	var length := plan.cell - 2.0 * _half_in
	var corridor_size := Vector2(_door_width + 2.0 * _thick, length + _thick) if step.y != 0 else Vector2(length + _thick, _door_width + 2.0 * _thick)
	_slab("Corridor%d" % door.id, middle, corridor_size, FloorConfig.color(plan.theme, "corridor"))
	for side in [-1.0, 1.0]:
		var wall_size := Vector3(_thick, _wall_height, length - _thick) if step.y != 0 else Vector3(length - _thick, _wall_height, _thick)
		_wall("CorridorWall%d_%d" % [door.id, int(side)], middle + across * side * (_door_width / 2.0 + _thick / 2.0), wall_size, _wall_color)
	var basis := Basis(Vector3.UP.cross(dir), Vector3.UP, dir)
	var node: Node3D
	if door.kind == "secret":
		var wall := SecretWall.new()
		wall.name = "SecretWall%d" % door.id
		wall.size = Vector3(_door_width + 0.02, _wall_height, _thick) if step.y != 0 else Vector3(_thick, _wall_height, _door_width + 0.02)
		wall.tint = _wall_color
		wall.health = PmcAi.number(FloorConfig.grid(), "secret_wall_health", 250.0)
		wall.position = at + Vector3.UP * _wall_height / 2.0
		_geometry.add_child(wall)
		rooms[a].secret_wall = wall
		rooms[b].secret_wall = wall
		for id: int in [a, b]:
			if rooms[id].type() == "secret" and rooms[id].secret_cover == null:
				_secret_cover(id, wall, door)
		node = wall
	else:
		var gate := Door.new()
		gate.name = "Door%d" % door.id
		gate.width = _door_width
		gate.cover_material = 2 if plan.theme in ["lab_zero", "megamall"] else 0
		gate.transform = Transform3D(basis, at)
		if door.kind == "locked":
			gate.locked = true
			gate.key_id = str(door.key)
			gate.show_key = true
			gate.door_name = "Locked door"
		else:
			gate.door_name = "Gate" if bool(_look.get("outdoor", false)) else "Door"
		_doors.add_child(gate)
		rooms[a].doors.append(gate)
		rooms[b].doors.append(gate)
		node = gate
	links.append({"node": node, "kind": door.kind, "rooms": [a, b], "at": middle, "nodes": [node, node],
		"ends": [at, at + dir * (plan.cell - 2.0 * _half_in)], "path": [at, at + dir * (plan.cell - 2.0 * _half_in)]})


## A corridor (DESIGN.md §5.2) between two rooms a cell or more apart: a walkway of the door's width
## through its cells, walled both sides (the outer wall round a bend's corner closed), lit at each cell, a
## Door at each room's doorway (opening into that room: each room's own door, so a combat lock holds it).
func _build_corridor(door: Dictionary) -> void:
	var a: int = door.rooms[0]
	var b: int = door.rooms[1]
	var cells: Array[Vector2i] = [door.cells[0]]
	cells.append_array(door.path)
	cells.append(door.cells[1])
	var ends: Array[Vector3] = []
	var steps: Array[Vector3] = []
	for id: int in [a, b]:
		var step := plan.door_step(door, id)
		steps.append(Vector3(step.x, 0, step.y))
		ends.append(plan.cell_centre(plan.door_cell(door, id)) + steps[-1] * _half_in)
	var points: Array[Vector3] = [ends[0]]
	for i in range(1, cells.size() - 1):
		if cells[i] - cells[i - 1] != cells[i + 1] - cells[i]:
			points.append(plan.cell_centre(cells[i]))
	points.append(ends[1])
	var inner := _door_width / 2.0  # How far a wall runs past a bend's centre line: short inside, long outside.
	var outer := _door_width / 2.0 + _thick
	var floor_color := FloorConfig.color(plan.theme, "corridor")
	var total := 0.0
	for i in points.size() - 1:
		var from := points[i]
		var dir := (points[i + 1] - from).normalized()
		var length := from.distance_to(points[i + 1])
		total += length
		var normal := Vector3(-dir.z, 0, dir.x)
		var x_wise := absf(dir.x) > 0.5
		var first := i == 0
		var last := i == points.size() - 2
		var low := -_thick / 2.0 if first else -outer
		var high := length + _thick / 2.0 if last else length + outer
		var slab_mid := from + dir * (low + high) / 2.0
		_slab("Corridor%d_%d" % [door.id, i], slab_mid, Vector2(high - low, 2.0 * outer) if x_wise else Vector2(2.0 * outer, high - low), floor_color)
		for side: float in [-1.0, 1.0]:
			var out := normal * side
			var start := _thick / 2.0 if first else (inner if out.dot(points[i - 1] - from) > 0.01 else -outer)
			var finish := length - _thick / 2.0 if last else (length - inner if out.dot(points[i + 2] - points[i + 1]) > 0.01 else length + outer)
			var centre := from + dir * (start + finish) / 2.0 + out * (_door_width / 2.0 + _thick / 2.0)
			var size := Vector3(finish - start, _wall_height, _thick) if x_wise else Vector3(_thick, _wall_height, finish - start)
			_wall("CorridorWall%d_%d_%d" % [door.id, i, int(side)], centre, size, _wall_color)
	for at: Vector2i in door.path:
		_light(plan.cell_centre(at))
	var gates: Array[Door] = []
	for end in 2:
		var gate := Door.new()
		gate.name = "Door%d%s" % [door.id, "" if end == 0 else "b"]
		gate.width = _door_width
		gate.cover_material = 2 if plan.theme in ["lab_zero", "megamall"] else 0
		gate.transform = Transform3D(Basis(Vector3.UP.cross(steps[end]), Vector3.UP, steps[end]), ends[end])
		gate.door_name = "Gate" if bool(_look.get("outdoor", false)) else "Door"
		_doors.add_child(gate)
		rooms[int(door.rooms[end])].doors.append(gate)
		gates.append(gate)
	var middle := ends[0]
	var walked := 0.0
	for i in points.size() - 1:
		var length := points[i].distance_to(points[i + 1])
		if walked + length >= total / 2.0:
			middle = points[i].lerp(points[i + 1], (total / 2.0 - walked) / length)
			break
		walked += length
	links.append({"node": gates[0], "kind": door.kind, "rooms": [a, b], "at": middle, "nodes": [gates[0], gates[1]],
		"ends": ends, "path": points})


## The dark lid over Secret room `id` until `wall` breaks (SecretCover; DESIGN.md §13.6), with a panel in
## the room's own doorway when the wall stands in the other room's (at the corridor's far end).
func _secret_cover(id: int, wall: SecretWall, door: Dictionary) -> void:
	var node := rooms[id]
	var cover := SecretCover.new()
	cover.name = "SecretCover%d" % id
	cover.room = node
	cover.wall = wall
	cover.wall_color = _wall_color
	cover.height = minf(CameraConfig.number("secret_cover", "height", 2.5), _wall_height - 0.3)
	var inner := _half_in - _thick / 2.0 + 0.02  # Just into the walls, so no seam shows.
	var cells: Array = node.room.cells
	for at: Vector2i in cells:
		var centre := plan.cell_centre(at)
		var east := plan.cell / 2.0 if cells.has(at + Vector2i(1, 0)) else inner
		var west := plan.cell / 2.0 if cells.has(at + Vector2i(-1, 0)) else inner
		var south := plan.cell / 2.0 if cells.has(at + Vector2i(0, 1)) else inner
		var north := plan.cell / 2.0 if cells.has(at + Vector2i(0, -1)) else inner
		cover.rects.append(Rect2(centre.x - west, centre.z - north, east + west, south + north))
	if int(door.rooms[0]) != id:
		var cell: Vector2i = door.cells[1]
		var step: Vector2i = door.cells[0] - cell
		cover.doorway = plan.cell_centre(cell) + Vector3(step.x, 0, step.y) * _half_in + Vector3.UP * _wall_height / 2.0
		cover.doorway_size = Vector3(_door_width + 0.02, _wall_height, _thick) if step.y != 0 else Vector3(_thick, _wall_height, _door_width + 0.02)
	node.secret_cover = cover
	_content.add_child(cover)


## A walkable floor: a slab the navigation mesh is baked on (its top at 0) in `color`.
func _slab(label: String, centre: Vector3, size: Vector2, color: Color) -> void:
	var body := StaticBody3D.new()
	body.name = label
	body.position = centre + Vector3.DOWN * 0.25
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(size.x, 0.5, size.y)
	shape.shape = box
	body.add_child(shape)
	var mesh := MeshInstance3D.new()
	var box_mesh := BoxMesh.new()
	box_mesh.size = box.size
	mesh.mesh = box_mesh
	mesh.material_override = _material(color, true)
	body.add_child(mesh)
	_geometry.add_child(body)


func _wall(label: String, centre: Vector3, size: Vector3, color: Color) -> void:
	var wall := CoverBox.new()
	wall.name = label
	wall.size = size
	wall.cover_material = CoverBox.CoverMaterial.CONCRETE
	wall.tint = color
	wall.position = centre + Vector3.UP * size.y / 2.0
	_geometry.add_child(wall)


static var _materials := {}


## A plain material of `color` (with the grid texture for floors), shared by every floor.
func _material(color: Color, gridded: bool) -> StandardMaterial3D:
	var key := "%s:%s" % [color.to_html(), gridded]
	if not _materials.has(key):
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.roughness = 0.92
		if gridded:
			material.albedo_texture = GRID_TEXTURE
			material.uv1_triplanar = true
			material.uv1_world_triplanar = true
		_materials[key] = material
	return _materials[key]
