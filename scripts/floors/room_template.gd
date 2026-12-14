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
## goes if the floor needs one here).

const SIDES := {"N": Vector2i(0, -1), "E": Vector2i(1, 0), "S": Vector2i(0, 1), "W": Vector2i(-1, 0)}
## Marker names (prefixes) the builder knows.
const MARKERS: Array[String] = ["Spawn", "Enemy", "Container", "Loose", "Light", "Prop", "FlipTable", "FlipCrate",
	"Supply", "Chest", "Pedestal", "Trader", "Plate", "Boss", "Guard", "Stairs", "BossExtract", "Extract", "PowerSwitch"]

## The footprint on the room grid.
@export_enum("1x1", "2x1", "1x2", "2x2", "L") var shape := "1x1"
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
	for prefix in MARKERS:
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
	if not landmarks.is_empty() and shape == "L":
		found.append("%s: an L-shaped room can't be a landmark" % label)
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
	return found
