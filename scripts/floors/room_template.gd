class_name RoomTemplate
extends Node3D
## A hand-built room for generated floors (DESIGN.md §5.3): a gray-box scene in rooms/<theme>/ (that
## theme's floors) or rooms/common/ (any theme), with this script on its root. RoomLibrary finds every
## scene there when the game starts, so a new template is a new file and no code.
## The root's origin is the centre of the footprint's first cell (0, 0); cells run +X (east) and +Z
## (south), each FloorConfig.cell_size() square (12 m). The floor, the outer walls with their doorways
## and the doors are built round it by the generator (FloorBuilder): the template holds what is inside
## (CoverBox walls and cover, which take the theme's tint, and marker nodes). Keep the middle of each door
## socket's edge clear (the doorway, 2 m in) and the room's centre clear (the AI's way through).
## Markers are Marker3D children, by name (a number or _suffix after it is fine):
## Spawn (where you arrive, Start rooms), Enemy (where its enemies stand and roam), Container_<type> (a
## container: data/loot_tables/containers/<type>.tres), Loose (loose loot), Light (a ceiling light; the
## builder adds one per cell if there is none), Prop (one of the theme's props), FlipTable / FlipCrate
## (flippable cover), Supply (a supply crate), Chest (a loot room's valuables chest, against a wall),
## Pedestal (a loot room's center chest on its pedestal: keep 1.5 m clear either side along the marker's X
## for a pick-one-of-two room's pair, and its 1.7 x 1.2 m footprint off the room's centre), Trader (the Wandering
## Trader's stand), Plate (the Challenge room's plate), Boss and Guard (the boss and its guards' haunt),
## Stairs (the way down, sealed until the boss and guards are dead), BossExtract (the extract the boss
## room opens next to the stairs), Extract (an Extraction room's zone), PowerSwitch (where a power switch
## goes if the floor needs one here), Teleporter (where the room's teleporter pad goes if it gets one; else
## the builder finds a clear spot on the centre cross).
## Multi-level rooms (DESIGN.md §5.2): RaisedPlatform decks (at most floors.json levels "max_height" high)
## with a PlatformRamp up to each (its high end on the deck's edge, at most "max_slope" steep), kept off
## every doorway's way in. Markers on a deck stand on it (their y the deck's height); flippable cover
## stays on the ground.

const SIDES := {"N": Vector2i(0, -1), "E": Vector2i(1, 0), "S": Vector2i(0, 1), "W": Vector2i(-1, 0)}
## Marker names (prefixes) the builder knows.
const MARKERS: Array[String] = ["Spawn", "Enemy", "Container", "Loose", "Light", "Prop", "FlipTable", "FlipCrate",
	"Supply", "Chest", "Pedestal", "Trader", "Plate", "Boss", "Guard", "Stairs", "BossExtract", "Extract", "PowerSwitch", "Teleporter",
	"Hazard"]
## Metres in from a doorway's middle (and either side of it) kept clear of raised platforms and ramps.
const DOORWAY_CLEAR := Vector2(2.4, 2.5)

## The footprint on the room grid.
@export_enum("1x1", "2x1", "1x2", "2x2", "L", "3x1", "1x3", "3x2", "2x3", "3x3", "T", "U") var shape := "1x1"
## The room types it can serve (FloorConfig.ROOM_TYPES).
@export var types: PackedStringArray = PackedStringArray(["combat"])
## How often it's picked against the others that fit.
@export_range(0.05, 10.0, 0.05) var weight := 1.0
## Its door sockets, "x,y,side" (a cell of the footprint and N, E, S or W, on an outer edge); empty: a
## door can go on every outer edge.
@export var sockets: PackedStringArray = PackedStringArray()
@export var display_name := "Room"
## The landmarks this room is built as (DESIGN.md §5.3: ids of its theme's landmarks in pois.json): when
## the generator puts this template in a room of a type the landmark can name, the room is that landmark
## (one of them), before the floor's other landmarks are handed out. Not on an L-shaped template.
@export var landmarks: PackedStringArray = PackedStringArray()


## The footprint's cells.
func cells() -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	result.assign(FloorConfig.SHAPES.get(shape, [Vector2i.ZERO]))
	return result


## Every outer edge of the footprint, "x,y,side".
func outer_edges() -> PackedStringArray:
	return RoomTemplate.edges_of(cells())


static func edges_of(footprint: Array) -> PackedStringArray:
	var result := PackedStringArray()
	for cell: Vector2i in footprint:
		for side: String in SIDES:
			if not footprint.has(cell + SIDES[side]):
				result.append("%d,%d,%s" % [cell.x, cell.y, side])
	return result


## The edges a door can go on.
func socket_edges() -> PackedStringArray:
	return outer_edges() if sockets.is_empty() else sockets


## Its markers named `prefix`, or `prefix` and then a number or "_..." (Boss1, Container_crate; not
## BossExtract for Boss), in scene order.
func markers(prefix: String) -> Array[Node3D]:
	var result: Array[Node3D] = []
	for child in find_children(prefix + "*", "Marker3D", true, false):
		if RoomTemplate.marker_kind(str(child.name)) == prefix:
			result.append(child)
	return result


## The marker kind a node name is (MARKERS), "" for none: the longest prefix followed by nothing, a digit
## or "_".
static func marker_kind(node_name: String) -> String:
	var best := ""
	for prefix in MARKERS + RoomProps.prop_markers():  # A prop kind's marker (Barrel, JunkCrate) is data.
		if node_name.begins_with(prefix) and prefix.length() > best.length():
			var rest := node_name.substr(prefix.length())
			if rest == "" or rest[0] == "_" or rest[0].is_valid_int():
				best = prefix
	return best


## The container a Container_<type> marker names (a trailing number dropped: Container_crate2 is a crate).
static func container_path(node_name: String) -> String:
	var type := node_name.trim_prefix("Container_")
	while type != "" and type[type.length() - 1].is_valid_int():
		type = type.left(type.length() - 1)
	return "res://data/loot_tables/containers/%s.tres" % type.trim_suffix("_")


## What's wrong with this template (empty if nothing).
func problems() -> Array[String]:
	var found: Array[String] = []
	var label := scene_file_path.get_file() if scene_file_path != "" else str(name)
	if not FloorConfig.SHAPES.has(shape):
		found.append("%s: shape %s is not a footprint" % [label, shape])
	if types.is_empty():
		found.append("%s: serves no room type" % label)
	for type in types:
		if not type in FloorConfig.ROOM_TYPES:
			found.append("%s: %s is not a room type" % [label, type])
	var edges := outer_edges()
	for socket in sockets:
		if not socket in edges:
			found.append("%s: socket %s is not on an outer edge of a %s room" % [label, socket, shape])
	var needs := {"start": ["Spawn"], "boss": ["Boss", "Stairs", "BossExtract"], "extraction": ["Extract"],
		"treasure": ["Chest", "Pedestal"], "trader": ["Trader"], "challenge": ["Plate"], "supply": ["Supply"]}
	for type in types:
		for marker: String in needs.get(type, []):
			if markers(marker).is_empty():
				found.append("%s: a %s room needs a %s marker" % [label, type, marker])
	if not landmarks.is_empty() and not FloorConfig.is_rect(shape):
		found.append("%s: a %s-shaped room can't be a landmark (its place is a box)" % [label, shape])
	for type in ["secret", "locked"]:
		if type in types and shape != "1x1":
			found.append("%s: %s rooms are 1x1 (one door)" % [label, type])
	var half := FloorConfig.cell_size() / 2.0
	for child in find_children("*", "Marker3D", true, false):
		var at := (child as Node3D).position
		var inside := cells().any(func(cell: Vector2i) -> bool:
			return absf(at.x - cell.x * half * 2.0) <= half and absf(at.z - cell.y * half * 2.0) <= half)
		if not inside:
			found.append("%s: marker %s is outside the footprint" % [label, child.name])
		if RoomTemplate.marker_kind(str(child.name)) == "":
			found.append("%s: marker %s is not a known marker" % [label, child.name])
		var kind := RoomTemplate.marker_kind(str(child.name))
		if kind == "Container" and not ResourceLoader.exists(RoomTemplate.container_path(str(child.name))):
			found.append("%s: marker %s names no container in data/loot_tables/containers" % [label, child.name])
		if kind == RoomProps.HAZARD_MARKER and RoomProps.hazard(RoomProps.hazard_of_marker(str(child.name))).is_empty():
			found.append("%s: marker %s names no hazard in data/hazards" % [label, child.name])
		if kind == RoomProps.HAZARD_MARKER or kind in RoomProps.prop_markers():  # Props and hazards keep clear of the way across.
			var reach := RoomProps.hazard_half(RoomProps.hazard_of_marker(str(child.name))) if kind == RoomProps.HAZARD_MARKER \
				else maxf(RoomProps.size_of(RoomProps.prop_of_marker(kind)).x, RoomProps.size_of(RoomProps.prop_of_marker(kind)).z) / 2.0
			var flat := Rect2(Vector2(at.x, at.z) - Vector2.ONE * reach, Vector2.ONE * reach * 2.0)
			var cross := RoomProps.clear("cross", 1.5)
			if cells().any(func(cell: Vector2i) -> bool:
					var middle := Vector2(cell) * half * 2.0
					return absf(flat.get_center().x - middle.x) < cross + reach or absf(flat.get_center().y - middle.y) < cross + reach) \
					or _doorway_rects().any(func(clear: Rect2) -> bool: return clear.intersects(flat)):
				found.append("%s: %s stands on a cell's clear cross or in a doorway's way in" % [label, child.name])
	var stairs_size := Vector2(FloorExit.SIZE.x, FloorExit.SIZE.z)
	for stairs in markers("Stairs"):  # The stairs are solid: never on a cell's centre (the way across) or in a doorway.
		var rect := Rect2(Vector2(stairs.position.x, stairs.position.z) - stairs_size / 2.0, stairs_size)
		if cells().any(func(cell: Vector2i) -> bool: return rect.grow(0.5).has_point(Vector2(cell) * half * 2.0)) \
				or _doorway_rects().any(func(clear: Rect2) -> bool: return clear.intersects(rect)):
			found.append("%s: the stairs (%s) stand on a cell's centre or in a doorway's way in" % [label, stairs.name])
	found.append_array(_level_problems(label))
	return found


## Its raised platforms and ramps (multi-level rooms): every deck at most levels "max_height" high with a
## ramp of its height whose high end meets its edge, every ramp at most "max_slope" steep, none in a
## doorway's way in (DOORWAY_CLEAR), no flippable cover marker on a deck (it's placed on the ground).
func _level_problems(label: String) -> Array[String]:
	var found: Array[String] = []
	var decks: Array[Node] = find_children("*", "RaisedPlatform", true, false)
	var ramps: Array[Node] = find_children("*", "PlatformRamp", true, false)
	var most := PmcAi.number(FloorConfig.levels(), "max_height", 0.6)
	var steepest := PmcAi.number(FloorConfig.levels(), "max_slope", 25.0)
	var doorways := _doorway_rects()
	for node in decks + ramps:
		var rect: Rect2 = node.footprint()
		if doorways.any(func(clear: Rect2) -> bool: return clear.intersects(rect)):
			found.append("%s: %s stands in a doorway's way in" % [label, node.name])
	for deck: RaisedPlatform in decks:
		if deck.size.y <= 0.0 or deck.size.y > most + 0.001:
			found.append("%s: platform %s is %.2f m high (at most %.2f)" % [label, deck.name, deck.size.y, most])
		var rect := deck.footprint()
		var reached := ramps.any(func(ramp: PlatformRamp) -> bool:
			var top := ramp.high_end()
			var flat := Vector2(top.x, top.z)
			return absf(ramp.size.y - deck.size.y) < 0.02 and rect.grow(0.05).has_point(flat) and not rect.grow(-0.05).has_point(flat))
		if not reached:
			found.append("%s: platform %s has no ramp of its height up to its edge" % [label, deck.name])
		for marker in find_children("Flip*", "Marker3D", true, false):
			var at := (marker as Node3D).position
			if rect.has_point(Vector2(at.x, at.z)):
				found.append("%s: flippable cover %s is on platform %s (it's placed on the ground)" % [label, marker.name, deck.name])
	for ramp: PlatformRamp in ramps:
		if ramp.slope_degrees() > steepest + 0.01:
			found.append("%s: ramp %s climbs %.0f degrees (at most %.0f)" % [label, ramp.name, ramp.slope_degrees(), steepest])
	return found


## The way in through each door socket: DOORWAY_CLEAR in from the middle of its edge, on the ground.
func _doorway_rects() -> Array[Rect2]:
	var result: Array[Rect2] = []
	var cell := FloorConfig.cell_size()
	var inner := cell / 2.0 - PmcAi.number(FloorConfig.grid(), "inset", 1.0)
	for socket in socket_edges():
		var parts := socket.split(",")
		var centre := Vector2(int(parts[0]), int(parts[1])) * cell
		var step: Vector2i = SIDES.get(parts[2], Vector2i.ZERO)
		var edge := centre + Vector2(step) * inner
		var depth := DOORWAY_CLEAR.y
		var half := DOORWAY_CLEAR.x / 2.0
		if step.x != 0:
			result.append(Rect2(Vector2(edge.x - (depth if step.x > 0 else 0.0), edge.y - half), Vector2(depth, half * 2.0)))
		else:
			result.append(Rect2(Vector2(edge.x - half, edge.y - (depth if step.y > 0 else 0.0)), Vector2(half * 2.0, depth)))
	return result
