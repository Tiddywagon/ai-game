class_name FloorPlan
extends RefCounted
## A generated floor as data (DESIGN.md §5.3), made by FloorGenerator.plan() and built into a level by
## FloorBuilder. Rooms sit on a grid of FloorConfig.cell_size() cells (x east, y south), Start's first
## cell at (0, 0).
## A room: {"id", "type" (FloorConfig.ROOM_TYPES), "shape", "origin" (its template's cell (0, 0) on the
## grid), "cells" (grid cells), "template" (scene path), "template_name", "distance" (doors from Start),
## "enemies" (Scavs), "guards" (boss guards among its enemies, or the boss's guards in the Boss room),
## "extract" ("" or the extract's kind: always, conditional, hidden or boss), "condition" (a conditional
## extract's: {"kind": pay, item or power, "price", "item"}), "power_switch" (a power switch stands
## here), "pmc_spawn" (AI PMCs can start here), "landmark" (the landmark it's named after, pois.json
## themes; "" for none), "chest_tier" and "twist" (a loot room's center chest tier and twist, LootRooms;
## "" elsewhere), "doors" (door ids)}.
## A door: {"id", "rooms": [a, b], "cells": [cell in a, cell in b] (neighbours), "kind" ("door", "locked":
## needs the tier's key, or "secret": a cracked wall to break), "key"}.

const LETTERS := {"start": "S", "combat": "C", "loot": "L", "treasure": "T", "locked": "K", "supply": "U",
	"trader": "M", "secret": "H", "challenge": "X", "extraction": "E", "boss": "B"}

var run_seed := 0
var floor_number := 1
var side := "pmc"
var theme := ""
## The floor's tier (floors.json) and depth scaling row.
var tier := {}
var scaling := {}
var cell := 12.0
var rooms: Array[Dictionary] = []
var doors: Array[Dictionary] = []
var start := 0
var boss := -1
## Layout attempts it took (each a new sub-seed; almost always 1).
var attempts := 0
## The loot rooms (Treasure rooms) the floor was given (LootRooms.count_range(): FloorGenerator).
var loot_rooms := 0
## Microseconds the plan took.
var plan_usec := 0

var _cell_rooms := {}


## A seed for one roll of this floor: (run seed, floor, parts...), never 0 (FloorBuilder, FloorLoot).
func seed_of(parts: Array) -> int:
	return maxi(hash([run_seed, floor_number] + parts) & 0x7FFFFFFF, 1)


## The room on grid cell `at` (-1 if none).
func room_at(at: Vector2i) -> int:
	return int(_cell_rooms.get(at, -1))


func add_room(room: Dictionary) -> int:
	room.id = rooms.size()
	room.doors = []
	rooms.append(room)
	for at: Vector2i in room.cells:
		_cell_rooms[at] = room.id
	return room.id


func add_door(a: int, b: int, cell_a: Vector2i, cell_b: Vector2i, kind := "door", key := "") -> int:
	var door := {"id": doors.size(), "rooms": [a, b], "cells": [cell_a, cell_b], "kind": kind, "key": key}
	doors.append(door)
	rooms[a].doors.append(door.id)
	rooms[b].doors.append(door.id)
	return door.id


## The rooms `id` has a door to.
func neighbours(id: int) -> Array[int]:
	var result: Array[int] = []
	for door_id: int in rooms[id].doors:
		var pair: Array = doors[door_id].rooms
		result.append(int(pair[1]) if int(pair[0]) == id else int(pair[0]))
	return result


## The rooms whose cells touch `id`'s (side by side on the grid, with or without a door).
func touching(id: int) -> Array[int]:
	var result: Array[int] = []
	for at: Vector2i in rooms[id].cells:
		for step: Vector2i in RoomTemplate.SIDES.values():
			var other := room_at(at + step)
			if other >= 0 and other != id and not other in result:
				result.append(other)
	return result


## Doors from `from` to every room it reaches ({id: doors}), not going through `avoid`.
func distances(from := start, avoid := -1) -> Dictionary:
	var result := {from: 0}
	var queue: Array[int] = [from]
	while not queue.is_empty():
		var id: int = queue.pop_front()
		for next in neighbours(id):
			if next == avoid or result.has(next):
				continue
			result[next] = int(result[id]) + 1
			queue.append(next)
	return result


func boss_room() -> Dictionary:
	return rooms[boss] if boss >= 0 else {}


## Rooms of `type`.
func of_type(type: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for room in rooms:
		if room.type == type:
			result.append(room)
	return result


## The floor's extracts: [{"room", "kind", "condition"}], the boss room's last.
func extracts() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for room in rooms:
		if room.extract != "" and room.extract != "boss":
			result.append({"room": room.id, "kind": room.extract, "condition": room.condition})
	if boss >= 0:
		result.append({"room": boss, "kind": "boss", "condition": {}})
	return result


## Rooms that are an extraction room (an extract that isn't the boss room's).
func extraction_rooms() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for room in rooms:
		if room.extract != "" and room.extract != "boss":
			result.append(room)
	return result


## The grid's bounds in cells.
func grid_rect() -> Rect2i:
	var rect := Rect2i(rooms[0].cells[0], Vector2i.ONE)
	for room in rooms:
		for at: Vector2i in room.cells:
			rect = rect.expand(at).expand(at + Vector2i.ONE)
	return rect


## A cell's centre in the level (metres, on the ground).
func cell_centre(at: Vector2i) -> Vector3:
	return Vector3(at.x * cell, 0.0, at.y * cell)


## The rooms named after landmarks: {landmark id: room id}.
func landmarks() -> Dictionary:
	var result := {}
	for room in rooms:
		if str(room.get("landmark", "")) != "":
			result[str(room.landmark)] = int(room.id)
	return result


## A room's centre: the middle of its cells for a room that fills its box (a 1x1's cell centre, the middle
## of a 2x2 or a 3x1), else the centre of its cell nearest their middle (an L's corner cell, a T's middle
## top cell, a U's bottom middle): always inside it and on its clear centre cross.
func room_centre(id: int) -> Vector3:
	var room := rooms[id]
	var sum := Vector3.ZERO
	for at: Vector2i in room.cells:
		sum += cell_centre(at)
	var middle: Vector3 = sum / room.cells.size()
	if FloorConfig.is_rect(str(room.shape)):
		return middle
	var best: Vector3 = cell_centre(room.origin)
	for at: Vector2i in room.cells:
		if cell_centre(at).distance_to(middle) < best.distance_to(middle) - 0.001:
			best = cell_centre(at)
	return best


## The room layout as text (the debug regenerate prints it): a line per room, the extracts, and a grid.
func to_text() -> String:
	var lines := PackedStringArray()
	lines.append("Floor %d (%s), seed %d, %s: %d rooms, %d doors; Boss %d doors from Start" % [floor_number,
		str(tier.get("name", theme)), run_seed, side.to_upper(), rooms.size(), doors.size(), int(boss_room().get("distance", -1))])
	for room in rooms:
		var extra := ""
		if int(room.enemies) + int(room.guards) > 0:
			extra += "  enemies %d" % (int(room.enemies) + int(room.guards))
			if int(room.guards) > 0:
				extra += " (%d guard%s)" % [room.guards, "" if int(room.guards) == 1 else "s"]
		if room.extract != "":
			extra += "  extract: %s%s" % [room.extract, _condition_text(room.condition)]
		if room.power_switch:
			extra += "  power switch"
		if room.pmc_spawn:
			extra += "  AI PMC start"
		if str(room.get("landmark", "")) != "":
			extra += "  landmark: %s" % str(PoiTable.find(theme, str(room.landmark)).get("name", room.landmark))
		if str(room.get("chest_tier", "")) != "":
			extra += "  chest: %s%s" % [LootRooms.tier_name(str(room.chest_tier)), ", " + LootRooms.twist_name(str(room.twist)) if str(room.twist) != "" else ""]
		var links := PackedStringArray()
		for door_id: int in room.doors:
			var door := doors[door_id]
			var other: int = door.rooms[1] if int(door.rooms[0]) == room.id else door.rooms[0]
			links.append(str(other) + ("" if door.kind == "door" else " (%s%s)" % [door.kind, ": " + str(door.key) if door.key != "" else ""]))
		lines.append("  #%-2d %-10s %-3s at %-8s %-26s dist %d  doors to %s%s" % [room.id, room.type, room.shape,
			"%d,%d" % [room.origin.x, room.origin.y], room.template_name, room.distance, ", ".join(links), extra])
	var rect := grid_rect()
	lines.append("  Grid (%s):" % ", ".join(LETTERS.keys().map(func(type: String) -> String: return "%s %s" % [LETTERS[type], type])))
	for y in range(rect.position.y, rect.end.y):
		var row := "    "
		for x in range(rect.position.x, rect.end.x):
			var id := room_at(Vector2i(x, y))
			row += ("%s%-2d" % [LETTERS.get(rooms[id].type, "?"), id]) if id >= 0 else " . "
			row += " "
		lines.append(row)
	return "\n".join(lines)


static func _condition_text(condition: Dictionary) -> String:
	match str(condition.get("kind", "")):
		"pay":
			return " (pay %s)" % UiFormat.money(int(condition.get("price", 0)))
		"item":
			return " (hand over a %s)" % str(condition.get("item", ""))
		"power":
			return " (power on)"
	return ""
