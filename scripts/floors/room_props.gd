class_name RoomProps
extends RefCounted
## Props and hazards in a generated floor's rooms (DESIGN.md §5.2 "Props and hazards"; plan E22c), as
## data: a prop kind is a file in data/props/ (barrel.json: an exploding barrel; junk_crate.json: a crate
## of junk), a hazard kind a file in data/hazards/ (spikes, fire, toxic, electric), each id its file's
## name, and data/config/room_props.json says how many props each room type gets, which rooms roll hazards
## from which floor and how many, and what they keep clear of (its _comment has every field). A template
## can place them with markers (a prop kind's "marker", e.g. Barrel or JunkCrate; Hazard_<kind>); the
## builder adds the rest on the room's free spots (FloorBuilder._props()). A new kind is a new file, no
## code. roll() is seeded by the floor and the room. problems() runs when the items load (ItemDB).

const PROP_DIR := "res://data/props"
const HAZARD_DIR := "res://data/hazards"
const PATH := "res://data/config/room_props.json"
const PROP_LOOKS: Array[String] = ["barrel", "crate"]
const HAZARD_LOOKS: Array[String] = ["spikes", "fire", "puddle", "grid"]
const SHAPES: Array[String] = ["disc", "square"]
const MATERIALS := {"wood": CoverBox.CoverMaterial.WOOD, "concrete": CoverBox.CoverMaterial.CONCRETE, "metal": CoverBox.CoverMaterial.METAL}
## A hazard's marker: Hazard_<kind>.
const HAZARD_MARKER := "Hazard"

## False: the builder places none (the generation budget's baseline in the tests).
static var enabled := true

static var _props := {}
static var _hazards := {}
static var _config := {}


# --- The files ------------------------------------------------------------------------------------------

## Every prop kind: id -> its entry ("id" added), in id order.
static func props() -> Dictionary:
	if _props.is_empty():
		_props = _read_dir(PROP_DIR)
	return _props


## Every hazard kind: id -> its entry ("id" added), in id order.
static func hazards() -> Dictionary:
	if _hazards.is_empty():
		_hazards = _read_dir(HAZARD_DIR)
	return _hazards


static func config() -> Dictionary:
	if _config.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_config = parsed if parsed is Dictionary else {}
	return _config


## Reads the files again (tests that change them).
static func reload() -> void:
	_props.clear()
	_hazards.clear()
	_config.clear()


static func prop(id: String) -> Dictionary:
	return PmcAi.dict(props().get(id))


static func hazard(id: String) -> Dictionary:
	return PmcAi.dict(hazards().get(id))


## room_props.json clear `key` (metres).
static func clear(key: String, fallback := 0.0) -> float:
	return PmcAi.number(PmcAi.dict(config().get("clear")), key, fallback)


## The template markers the prop kinds answer to (Barrel, JunkCrate...): RoomTemplate.marker_kind().
static func prop_markers() -> Array[String]:
	var result: Array[String] = []
	for id: String in props():
		var marker := str(prop(id).get("marker", ""))
		if marker != "" and not marker in result:
			result.append(marker)
	return result


## The prop kind whose marker is `marker` ("" if none).
static func prop_of_marker(marker: String) -> String:
	for id: String in props():
		if str(prop(id).get("marker", "")) == marker:
			return id
	return ""


## The hazard kind a Hazard_<kind> marker names (a trailing number dropped: Hazard_fire2 is fire).
static func hazard_of_marker(node_name: String) -> String:
	var kind := node_name.trim_prefix(HAZARD_MARKER + "_")
	while kind != "" and kind[kind.length() - 1].is_valid_int():
		kind = kind.left(kind.length() - 1)
	return kind.trim_suffix("_")


## Prop `id`'s footprint [x, height, z] in metres.
static func size_of(id: String) -> Vector3:
	var size: Variant = prop(id).get("size", [0.8, 1.0, 0.8])
	return Vector3(float(size[0]), float(size[1]), float(size[2])) if size is Array and (size as Array).size() >= 3 else Vector3(0.8, 1.0, 0.8)


## Half the width of hazard `id`'s footprint (its radius, or half its side).
static func hazard_half(id: String) -> float:
	return PmcAi.number(hazard(id), "size", 2.0) / 2.0


static func color_of(entry: Dictionary, key: String, fallback: Color) -> Color:
	var rgb: Variant = entry.get(key)
	return Color(float(rgb[0]), float(rgb[1]), float(rgb[2])) if rgb is Array and (rgb as Array).size() >= 3 else fallback


## Hazard `id`'s colour: its own, or its status's.
static func hazard_color(id: String) -> Color:
	var entry := hazard(id)
	return color_of(entry, "color", StatusEffects.color(str(PmcAi.dict(entry.get("hit")).get("status", ""))))


## True if hazard `id` can appear on floor `floor_number` (from its from_floor down).
static func hazard_on(id: String, floor_number: int) -> bool:
	return not hazard(id).is_empty() and floor_number >= int(PmcAi.number(hazard(id), "from_floor", 1.0))


## The first floor any hazard appears on.
static func first_hazard_floor() -> int:
	var first := 1000
	for id: String in hazards():
		first = mini(first, int(PmcAi.number(hazard(id), "from_floor", 1.0)))
	return first


# --- The rolls --------------------------------------------------------------------------------------------

## The chance a room of `type` on floor `floor_number` rolls hazards (0 for a type that can't, or before the
## first floor listed): straight between the floors listed.
static func hazard_chance(type: String, floor_number: int) -> float:
	var table := PmcAi.dict(config().get("hazards"))
	if not type in PmcAi.dict(table).get("rooms", []):
		return 0.0
	return _between(PmcAi.dict(table.get("chance")), floor_number)


## How many props a room of `type` with `cells` cells gets: [min, max].
static func prop_span(type: String, cells: int) -> Vector2i:
	var table := PmcAi.dict(config().get("props"))
	var span := PmcAi.pair(PmcAi.dict(table.get("counts")).get(type), [1, 1])
	var extra := int(PmcAi.number(table, "per_extra_cell", 0.0)) * maxi(cells - 1, 0)
	var most := int(PmcAi.number(table, "max", 8.0))
	return Vector2i(clampi(int(span[0]) + extra, 1, most), clampi(int(span[1]) + extra, 1, most))


## How many hazards a room with `cells` cells gets on floor `floor_number` once it rolls them: [min, max].
static func hazard_span(floor_number: int, cells: int) -> Vector2i:
	var table := PmcAi.dict(config().get("hazards"))
	var counts := PmcAi.dict(table.get("count"))
	var span: Array = [1, 1]
	var best := 1000
	for key: String in counts:
		if int(key) >= floor_number and int(key) < best:
			best = int(key)
			span = PmcAi.pair(counts[key], [1, 1])
	if best == 1000:  # Past the last floor listed: its row.
		for key: String in counts:
			if best == 1000 or int(key) > best:
				best = int(key)
				span = PmcAi.pair(counts[key], [1, 1])
	var extra := int(PmcAi.number(table, "per_extra_cell", 0.0)) * maxi(cells - 1, 0)
	var most := int(PmcAi.number(table, "max", 4.0))
	return Vector2i(mini(int(span[0]) + extra, most), mini(int(span[1]) + extra, most))


## Room `room`'s rolled props and hazards on `plan`'s floor: {"props": [[prop kind ids]: each group one
## prop, or a cluster side by side], "count": props in all, "hazards": [hazard kind ids]}, before its
## template's markers (the builder counts a marker's against them). Seeded by the floor and the room.
static func roll(plan: FloorPlan, room: Dictionary) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = plan.seed_of(["props", int(room.id)])
	var type := str(room.type)
	var cells: int = (room.cells as Array).size()
	var span := prop_span(type, cells)
	var count := rng.randi_range(span.x, span.y)
	var groups: Array = []
	var total := 0
	while total < count:
		var id := _pick_prop(rng, plan, type)
		if id == "":
			break
		var cluster := PmcAi.dict(prop(id).get("cluster"))
		var size := 1
		if not cluster.is_empty() and rng.randf() < PmcAi.number(cluster, "chance", 0.0):
			var span_of := PmcAi.pair(cluster.get("size"), [2, 2])
			size = rng.randi_range(int(span_of[0]), int(span_of[1]))
		size = mini(size, count - total)
		var group: Array[String] = []
		for i in size:
			group.append(id)
		groups.append(group)
		total += size
	var found: Array[String] = []
	if rng.randf() < hazard_chance(type, plan.floor_number):
		var hazard_count := rng.randi_range(hazard_span(plan.floor_number, cells).x, hazard_span(plan.floor_number, cells).y)
		for i in hazard_count:
			var id := _pick_hazard(rng, plan)
			if id != "":
				found.append(id)
	return {"props": groups, "count": total, "hazards": found}


static func _pick_prop(rng: RandomNumberGenerator, plan: FloorPlan, type: String) -> String:
	var weights := {}
	for id: String in props():
		var entry := prop(id)
		var floors := PmcAi.pair(entry.get("floors"), [1, 99])
		if plan.floor_number < int(floors[0]) or plan.floor_number > int(floors[1]) or type in entry.get("not_in", []):
			continue
		weights[id] = PmcAi.number(entry, "weight", 1.0) * PmcAi.number(PmcAi.dict(entry.get("themes")), plan.theme, 1.0)
	return _weighted(rng, weights)


static func _pick_hazard(rng: RandomNumberGenerator, plan: FloorPlan) -> String:
	var weights := {}
	for id: String in hazards():
		if hazard_on(id, plan.floor_number):
			var entry := hazard(id)
			weights[id] = PmcAi.number(entry, "weight", 1.0) * PmcAi.number(PmcAi.dict(entry.get("themes")), plan.theme, 1.0)
	return _weighted(rng, weights)


static func _weighted(rng: RandomNumberGenerator, weights: Dictionary) -> String:
	var total := 0.0
	for id: String in weights:
		total += maxf(float(weights[id]), 0.0)
	if total <= 0.0:
		return ""
	var roll_at := rng.randf() * total
	for id: String in weights:
		roll_at -= maxf(float(weights[id]), 0.0)
		if roll_at < 0.0:
			return id
	return str(weights.keys().back())


## `table` (floor -> number) at `floor_number`: straight between the floors listed, the last one's past
## them, 0 before the first.
static func _between(table: Dictionary, floor_number: int) -> float:
	var floors: Array[int] = []
	for key: String in table:
		floors.append(int(key))
	floors.sort()
	if floors.is_empty() or floor_number < floors[0]:
		return 0.0
	for i in floors.size() - 1:
		if floor_number <= floors[i + 1]:
			var share := float(floor_number - floors[i]) / float(floors[i + 1] - floors[i])
			return lerpf(float(table[str(floors[i])]), float(table[str(floors[i + 1])]), share)
	return float(table[str(floors.back())])


static func _read_dir(dir: String) -> Dictionary:
	var result := {}
	var files: Array[String] = []
	for file in DirAccess.get_files_at(dir):
		if file.ends_with(".json"):
			files.append(file)
	files.sort()
	for file in files:
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join(file)))
		var entry: Dictionary = parsed if parsed is Dictionary else {}
		entry["id"] = file.get_basename()
		result[file.get_basename()] = entry
	return result


# --- The data check ------------------------------------------------------------------------------------

## What's wrong with the prop and hazard files and room_props.json (empty when they're fine).
static func problems() -> Array[String]:
	return problems_of(props(), hazards(), config())


static func problems_of(prop_table: Dictionary, hazard_table: Dictionary, table: Dictionary) -> Array[String]:
	var found: Array[String] = []
	if prop_table.is_empty():
		found.append("data/props: no prop kinds")
	var markers := {}
	for id: String in prop_table:
		var entry := PmcAi.dict(prop_table[id])
		var label := "data/props/%s.json" % id
		var marker := str(entry.get("marker", ""))
		if marker == "" or not marker.is_valid_identifier() or marker in RoomTemplate.MARKERS or markers.has(marker):
			found.append("%s: marker \"%s\" must be a new name (a template marker no other kind uses)" % [label, marker])
		markers[marker] = id
		if not str(entry.get("look", "")) in PROP_LOOKS:
			found.append("%s: look %s is not one of %s" % [label, entry.get("look"), PROP_LOOKS])
		if not str(entry.get("material", "")) in MATERIALS:
			found.append("%s: material %s is not one of %s" % [label, entry.get("material"), MATERIALS.keys()])
		var size: Variant = entry.get("size")
		if not (size is Array and (size as Array).size() == 3 and (size as Array).all(func(v: Variant) -> bool: return (v is float or v is int) and float(v) > 0.1 and float(v) <= 1.6)):
			found.append("%s: size must be [x, height, z], each 0.1-1.6 m" % label)
		if PmcAi.number(entry, "health", 0.0) <= 0.0:
			found.append("%s: health must be above 0" % label)
		var floors := PmcAi.pair(entry.get("floors"), [0, 0])
		if int(floors[0]) < 1 or int(floors[1]) < int(floors[0]):
			found.append("%s: floors must be [first, last] from 1" % label)
		for type: Variant in entry.get("not_in", []):
			if not str(type) in FloorConfig.ROOM_TYPES:
				found.append("%s: not_in %s is not a room type" % [label, type])
		var explode := PmcAi.dict(entry.get("explode"))
		var breaks := PmcAi.dict(entry.get("breaks"))
		if explode.is_empty() == breaks.is_empty():
			found.append("%s: needs explode or breaks (one of them)" % label)
		if not explode.is_empty():
			if PmcAi.number(explode, "radius", 0.0) <= 0.5 or PmcAi.number(explode, "damage", 0.0) <= 0.0:
				found.append("%s: explode needs a radius over 0.5 m and damage" % label)
			if PmcAi.number(explode, "fuse", 0.0) <= 0.0 or PmcAi.number(explode, "chain_fuse", 0.0) <= 0.0:
				found.append("%s: explode needs a fuse and a chain_fuse (seconds of warning)" % label)
			var edge := PmcAi.number(explode, "edge", 0.3)
			if edge < 0.0 or edge > 1.0:
				found.append("%s: explode edge must be 0-1" % label)
		if not breaks.is_empty():
			var path := str(breaks.get("loot_table", ""))
			if not ResourceLoader.exists(path) or not load(path) is LootTable:
				found.append("%s: breaks loot_table %s is not a LootTable" % [label, path])
		var cluster := PmcAi.dict(entry.get("cluster"))
		if not cluster.is_empty():
			var span := PmcAi.pair(cluster.get("size"), [0, 0])
			if int(span[0]) < 2 or int(span[1]) < int(span[0]):
				found.append("%s: cluster size must be [min, max] from 2" % label)
	if hazard_table.is_empty():
		found.append("data/hazards: no hazard kinds")
	for id: String in hazard_table:
		var entry := PmcAi.dict(hazard_table[id])
		var label := "data/hazards/%s.json" % id
		if not id.is_valid_identifier():
			found.append("%s: its id must work in a marker name (Hazard_%s)" % [label, id])
		if not str(entry.get("look", "")) in HAZARD_LOOKS:
			found.append("%s: look %s is not one of %s" % [label, entry.get("look"), HAZARD_LOOKS])
		if not str(entry.get("shape", "")) in SHAPES:
			found.append("%s: shape %s is not one of %s" % [label, entry.get("shape"), SHAPES])
		var size := PmcAi.number(entry, "size", 0.0)
		var spot := PmcAi.number(table, "hazard_spot", 3.15)
		var cross := PmcAi.number(PmcAi.dict(table.get("clear")), "cross", 1.5)
		if size < 1.0 or spot - size / 2.0 < cross or spot + size / 2.0 > FloorConfig.cell_size() / 2.0 - 1.2:
			found.append("%s: size %.1f doesn't fit between a cell's clear cross and its walls at hazard_spot %.2f" % [label, size, spot])
		if int(PmcAi.number(entry, "from_floor", 0.0)) < 1:
			found.append("%s: from_floor must be 1 or deeper" % label)
		var hit := PmcAi.dict(entry.get("hit"))
		var status := str(hit.get("status", ""))
		if status != "" and StatusEffects.entry(status).is_empty():
			found.append("%s: hit status %s is not a status (status_effects.json)" % [label, status])
		if status == "" and PmcAi.number(hit, "damage", 0.0) <= 0.0:
			found.append("%s: its hit needs a status or damage" % label)
		if PmcAi.number(hit, "every", 0.0) < 0.2:
			found.append("%s: hit every must be 0.2 s or more" % label)
		var cycle := PmcAi.dict(entry.get("cycle"))
		if not cycle.is_empty() and (PmcAi.number(cycle, "on", 0.0) <= 0.0 or PmcAi.number(cycle, "off", 0.0) <= 0.0 or PmcAi.number(cycle, "tell", 0.0) <= 0.0):
			found.append("%s: a cycle needs off, tell and on seconds above 0" % label)
		for theme: String in PmcAi.dict(entry.get("themes")):
			if not theme in FloorConfig.theme_ids():
				found.append("%s: themes %s is not a floor theme" % [label, theme])
	var counts := PmcAi.dict(PmcAi.dict(table.get("props")).get("counts"))
	for type in FloorConfig.ROOM_TYPES:
		var span := PmcAi.pair(counts.get(type), [0, 0])
		if int(span[0]) < 1 or int(span[1]) < int(span[0]):
			found.append("room_props.json: props counts %s must be [min, max] from 1 (every room has props)" % type)
	for type: Variant in PmcAi.dict(table.get("hazards")).get("rooms", []):
		if not str(type) in FloorConfig.ROOM_TYPES or str(type) in ["start", "secret"]:
			found.append("room_props.json: hazards rooms %s is not a room type hazards can go in" % type)
	for key: Variant in PmcAi.dict(PmcAi.dict(table.get("hazards")).get("chance")):
		var chance := float(PmcAi.dict(PmcAi.dict(table.get("hazards")).get("chance"))[key])
		if not str(key).is_valid_int() or chance < 0.0 or chance > 1.0:
			found.append("room_props.json: hazards chance %s must be a floor and a 0-1 chance" % key)
	var spots: Variant = table.get("spots")
	if not (spots is Array and not (spots as Array).is_empty()):
		found.append("room_props.json: spots must list offsets")
	for key in ["cross", "spread", "marker", "hazard_marker", "cover", "between", "hazard_gap", "wall"]:
		if not PmcAi.dict(table.get("clear")).has(key):
			found.append("room_props.json: clear needs %s" % key)
	return found
