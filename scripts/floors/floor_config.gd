class_name FloorConfig
extends RefCounted
## The numbers of a descent (DESIGN.md §5.3): data/config/floors.json, read once. The tiers (floors, theme,
## its name, stairs or elevator, its key), how many rooms a floor has, the room
## grid, the room mix by floor, extraction, the soft pressure (for the run flow), the depth scaling table
## (one row per floor) and each theme's look. problems() checks it when the items load.

const PATH := "res://data/config/floors.json"
## Room footprints on the grid, as cells from the room's origin cell (x east, y south) (DESIGN.md §5.2): one
## cell, two-cell rooms, the long halls (3x1, 1x3), the big rooms (2x2, 3x2, 2x3, 3x3) and the shapes that
## aren't boxes (L, T: three across with one under the middle, U: three across with the middle one's top
## cell missing).
const SHAPES := {
	"1x1": [Vector2i(0, 0)],
	"2x1": [Vector2i(0, 0), Vector2i(1, 0)],
	"1x2": [Vector2i(0, 0), Vector2i(0, 1)],
	"2x2": [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)],
	"L": [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1)],
	"3x1": [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0)],
	"1x3": [Vector2i(0, 0), Vector2i(0, 1), Vector2i(0, 2)],
	"3x2": [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(2, 1)],
	"2x3": [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(0, 2), Vector2i(1, 2)],
	"3x3": [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(2, 1), Vector2i(0, 2),
		Vector2i(1, 2), Vector2i(2, 2)],
	"T": [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0), Vector2i(1, 1)],
	"U": [Vector2i(0, 0), Vector2i(2, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(2, 1)],
}
const ROOM_TYPES: Array[String] = ["start", "combat", "loot", "treasure", "locked", "supply", "trader", "secret",
	"challenge", "extraction", "boss"]
const EXITS: Array[String] = ["stairs", "elevator"]
const CONDITIONS: Array[String] = ["pay", "item", "power"]
const COLORS: Array[String] = ["floor", "corridor", "wall", "accent", "light", "ambient", "background"]
const CLIMATES: Array[String] = ["Temperate", "Hot", "Cold"]
## A run's times of day and weathers (floors.json "conditions"), in VisionConfig's order.
const TIMES: Array[String] = ["day", "dusk", "night"]
const WEATHERS: Array[String] = ["clear", "fog", "rain"]
const SCALING_RANGES: Array[String] = ["enemies", "loot_enemies", "boss_guards"]

static var _data := {}


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_data = parsed if parsed is Dictionary else {}
	return _data


## Reads the file again (tests that change it).
static func reload() -> void:
	_data = {}


## The deepest floor.
static func bottom() -> int:
	return maxi(int(data().get("bottom", 12)), 1)


## The tier floor `floor` is in (the last one past the bottom; {} if there are none).
static func tier_of(floor_number: int) -> Dictionary:
	var tiers: Array = data().get("tiers", [])
	for tier: Variant in tiers:
		var floors: Array = PmcAi.pair(PmcAi.dict(tier).get("floors"), [0, -1])
		if floor_number >= int(floors[0]) and floor_number <= int(floors[1]):
			return tier
	return PmcAi.dict(tiers.back()) if not tiers.is_empty() else {}


static func theme_of(floor_number: int) -> String:
	return str(tier_of(floor_number).get("theme", ""))


## The theme's look and props (floors.json themes).
static func look(theme: String) -> Dictionary:
	return PmcAi.dict(PmcAi.dict(data().get("themes")).get(theme))


## A theme's climate (DESIGN.md §13.7): {"name": Temperate / Hot / Cold, "energy", "hydration"} (how much
## faster than normal energy and hydration drain on its floors).
static func climate(theme: String) -> Dictionary:
	var entry := look(theme)
	return {"name": str(entry.get("climate", "Temperate")), "energy": PmcAi.number(entry, "energy_drain", 1.0),
		"hydration": PmcAi.number(entry, "hydration_drain", 1.0)}


## The display name of `theme` ("Foundry"; the id if no tier has it).
static func theme_name(theme: String) -> String:
	for tier: Variant in data().get("tiers", []):
		if str(PmcAi.dict(tier).get("theme", "")) == theme:
			return str(PmcAi.dict(tier).get("name", theme))
	return theme


## The floors of `theme`'s tier, [first, last] ([0, -1] if no tier has it).
static func theme_floors(theme: String) -> Array:
	for tier: Variant in data().get("tiers", []):
		if str(PmcAi.dict(tier).get("theme", "")) == theme:
			return PmcAi.pair(PmcAi.dict(tier).get("floors"), [0, -1])
	return [0, -1]


## Every theme id, in floor order.
static func theme_ids() -> Array[String]:
	var result: Array[String] = []
	for tier: Variant in data().get("tiers", []):
		result.append(str(PmcAi.dict(tier).get("theme", "")))
	return result


## A colour of a theme's look ([r, g, b]).
static func color(theme: String, key: String, fallback := Color(0.5, 0.5, 0.5)) -> Color:
	var value: Variant = look(theme).get(key)
	if value is Array and value.size() == 3:
		return Color(float(value[0]), float(value[1]), float(value[2]))
	return fallback


## [min, max] rooms on `floor`: floor 1's range growing evenly to the bottom floor's.
static func room_range(floor_number: int) -> Vector2i:
	var rooms := PmcAi.dict(data().get("rooms"))
	var first := PmcAi.pair(rooms.get("first"), [8, 12])
	var last := PmcAi.pair(rooms.get("last"), [18, 22])
	var share := clampf(float(floor_number - 1) / maxf(bottom() - 1, 1), 0.0, 1.0)
	return Vector2i(roundi(lerpf(float(first[0]), float(last[0]), share)), roundi(lerpf(float(first[1]), float(last[1]), share)))


## How many rooms floor `floor_number` names after its theme's landmarks (DESIGN.md §5.3): landmarks
## "count" [floor 1, bottom floor], evenly between.
static func landmark_count(floor_number: int) -> int:
	var count := PmcAi.pair(PmcAi.dict(data().get("landmarks")).get("count"), [4, 7])
	var share := clampf(float(floor_number - 1) / maxf(bottom() - 1, 1), 0.0, 1.0)
	return roundi(lerpf(float(count[0]), float(count[1]), share))


## A run's time of day and weather (DESIGN.md §5.3, §13.6): {"time": VisionConfig.TimeOfDay, "weather":
## VisionConfig.Weather}, each rolled by its weight in floors.json "conditions" from `run_seed` alone, so
## every floor of the run (and a RESUME) has the same. On a floor of an indoor `theme` the weather goes
## through conditions "indoor" (rain doesn't fall under a roof: a rainy run is clear there).
static func conditions(run_seed: int, theme := "") -> Dictionary:
	var table := PmcAi.dict(data().get("conditions"))
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([run_seed, "conditions"])
	var time := _pick(rng, PmcAi.dict(table.get("time")), TIMES)
	var weather := _pick(rng, PmcAi.dict(table.get("weather")), WEATHERS)
	if is_indoor(theme):
		weather = str(PmcAi.dict(table.get("indoor")).get(weather, weather))
	return {"time": TIMES.find(time), "weather": WEATHERS.find(weather)}


## True if `theme` is under a roof (floors.json themes "indoor"): the run's weather there goes through
## conditions "indoor".
static func is_indoor(theme: String) -> bool:
	return bool(PmcAi.dict(PmcAi.dict(data().get("themes")).get(theme)).get("indoor", false))


static func _pick(rng: RandomNumberGenerator, weights: Dictionary, names: Array[String]) -> String:
	var total := 0.0
	for name in names:
		total += maxf(float(weights.get(name, 0.0)), 0.0)
	var roll := rng.randf() * total
	for name in names:
		roll -= maxf(float(weights.get(name, 0.0)), 0.0)
		if roll < 0.0:
			return name
	return names[0]


## The depth scaling row for `floor` (the bottom's past it).
static func scaling(floor_number: int) -> Dictionary:
	var rows: Array = data().get("scaling", [])
	for row: Variant in rows:
		if int(PmcAi.dict(row).get("floor", 0)) == floor_number:
			return row
	return PmcAi.dict(rows.back()) if not rows.is_empty() and floor_number > 0 else {}


static func grid() -> Dictionary:
	return PmcAi.dict(data().get("grid"))


## True if `shape` fills its box (every footprint but L, T and U): a landmark's PointOfInterest is a box.
static func is_rect(shape: String) -> bool:
	var cells: Array = SHAPES.get(shape, [])
	var rect := Rect2i(Vector2i.ZERO, Vector2i.ONE)
	for cell: Vector2i in cells:
		rect = rect.expand(cell).expand(cell + Vector2i.ONE)
	return not cells.is_empty() and rect.size.x * rect.size.y == cells.size()


## How rooms are joined (DESIGN.md §5.2; floors.json "corridors"): "apart" (the chance a room is put a
## corridor away from the room it grows from instead of wall to wall), "length" ([min, max] empty cells
## the corridor crosses) and "bend" (the chance it turns once on the way).
static func corridors() -> Dictionary:
	return PmcAi.dict(data().get("corridors"))


## Multi-level rooms (floors.json "levels"): "max_height" (metres: the highest a raised platform may
## stand) and "max_slope" (degrees: the steepest its ramps may climb).
static func levels() -> Dictionary:
	return PmcAi.dict(data().get("levels"))


## The teleporters (floors.json "teleporters"): "chance" (a room has one), "never" (room types that
## never do), "always" (room types that always do), "fade_seconds" (the travel's fade out and in).
static func teleporters() -> Dictionary:
	return PmcAi.dict(data().get("teleporters"))


## The full-floor map (floors.json "map"): "minimap_size" (px), "minimap_scale" (px a metre), "zoom"
## ([out, in]: times the floor fitted to the screen), "open_zoom", "zoom_step", "pan_speed" (px a second
## on the right stick or the arrows), "tab_hold" (seconds Tab is held before the map shows).
static func map_config() -> Dictionary:
	return PmcAi.dict(data().get("map"))


static func cell_size() -> float:
	return PmcAi.number(grid(), "cell", 12.0)


static func mix() -> Dictionary:
	return PmcAi.dict(data().get("mix"))


static func extraction() -> Dictionary:
	return PmcAi.dict(data().get("extraction"))


## True if Locked Key Rooms can generate on `floor` (mix.locked.floors).
static func locked_on(floor_number: int) -> bool:
	return floor_number in PmcAi.dict(mix().get("locked")).get("floors", []).map(func(value: Variant) -> int: return int(value))


static func problems() -> Array[String]:
	return problems_of(data())


static func problems_of(table: Dictionary) -> Array[String]:
	var found: Array[String] = []
	var bottom_floor := int(table.get("bottom", 0))
	if bottom_floor < 1:
		found.append("floors.json: bottom must be 1 or more")
	var themes := PmcAi.dict(table.get("themes"))
	var next := 1
	for tier: Variant in table.get("tiers", []):
		var entry := PmcAi.dict(tier)
		var floors: Variant = entry.get("floors")
		var name := str(entry.get("name", "?"))
		if not floors is Array or floors.size() != 2 or int(floors[0]) != next or int(floors[1]) < int(floors[0]):
			found.append("floors.json: tier %s must cover floors from %d on, [first, last]" % [name, next])
		else:
			next = int(floors[1]) + 1
		if not themes.has(str(entry.get("theme", ""))):
			found.append("floors.json: tier %s's theme has no look in themes" % name)
		if not str(entry.get("exit", "")) in EXITS:
			found.append("floors.json: tier %s's exit must be stairs or elevator" % name)
		if BossTable.themes().get(str(entry.get("theme", "")), {}).is_empty():
			found.append("floors.json: tier %s's theme has no boss in bosses.json" % name)
		for field in ["key", "entry_item"]:
			var item := str(entry.get(field, ""))
			if item != "" and not ItemDB.has_item(item):
				found.append("floors.json: tier %s's %s %s is not an item" % [name, field, item])
	if next - 1 != bottom_floor:
		found.append("floors.json: the tiers must cover floors 1 to %d" % bottom_floor)
	var rooms := PmcAi.dict(table.get("rooms"))
	for key in ["first", "last"]:
		var span: Variant = rooms.get(key)
		if not span is Array or span.size() != 2 or int(span[0]) < 4 or int(span[1]) < int(span[0]):
			found.append("floors.json: rooms.%s must be [min, max] with at least 4 rooms" % key)
	var conditions := PmcAi.dict(table.get("conditions"))
	for key: String in ["time", "weather"]:
		var weights := PmcAi.dict(conditions.get(key))
		var names: Array[String] = TIMES if key == "time" else WEATHERS
		var total := 0.0
		for name: Variant in weights:
			total += float(weights[name]) if str(name) in names and float(weights[name]) >= 0.0 else -1000.0
		if total <= 0.0:
			found.append("floors.json: conditions.%s must weigh %s (0 or more, some above 0)" % [key, ", ".join(names)])
	var indoor_weather: Variant = conditions.get("indoor", {})
	if not indoor_weather is Dictionary or (indoor_weather as Dictionary).keys().any(func(name: Variant) -> bool:
			return not str(name) in WEATHERS or not str(indoor_weather[name]) in WEATHERS):
		found.append("floors.json: conditions.indoor must turn weathers into weathers (%s)" % ", ".join(WEATHERS))
	var landmark_count: Variant = PmcAi.dict(table.get("landmarks")).get("count")
	if not landmark_count is Array or landmark_count.size() != 2 or int(landmark_count[0]) < 0 or int(landmark_count[1]) < int(landmark_count[0]):
		found.append("floors.json: landmarks.count must be [floor 1, bottom floor], 0 or more, not falling")
	var grid_entry := PmcAi.dict(table.get("grid"))
	var cell := PmcAi.number(grid_entry, "cell", 0.0)
	var inset := PmcAi.number(grid_entry, "inset", -1.0)
	if cell < 8.0:
		found.append("floors.json: grid.cell must be at least 8 metres")
	if inset < 0.5 or inset > cell / 4.0:
		found.append("floors.json: grid.inset must be 0.5 to a quarter of a cell")
	if PmcAi.number(grid_entry, "door_width", 0.0) < 1.2 or PmcAi.number(grid_entry, "door_width", 0.0) > cell / 3.0:
		found.append("floors.json: grid.door_width must be 1.2 metres to a third of a cell")
	if PmcAi.number(grid_entry, "wall_thickness", 0.0) <= 0.0 or PmcAi.number(grid_entry, "centre_clear", -1.0) < 0.0:
		found.append("floors.json: grid.wall_thickness must be above 0 and centre_clear 0 or more")
	if PmcAi.number(grid_entry, "secret_wall_health", 0.0) <= 0.0:
		found.append("floors.json: grid.secret_wall_health must be above 0")
	var loops := PmcAi.number(grid_entry, "loops", -1.0)
	if loops < 0.0 or loops > 1.0:
		found.append("floors.json: grid.loops must be a chance, 0 to 1")
	var shapes := PmcAi.dict(table.get("shapes"))
	if shapes.is_empty() or float(shapes.get("1x1", 0)) <= 0.0:
		found.append("floors.json: shapes must weigh 1x1 above 0")
	for shape: String in shapes:
		if not SHAPES.has(shape) or float(shapes[shape]) < 0.0:
			found.append("floors.json: shapes.%s is not a footprint (%s) with a weight" % [shape, ", ".join(SHAPES.keys())])
	found.append_array(_layout_problems(table))
	found.append_array(_mix_problems(PmcAi.dict(table.get("mix")), bottom_floor))
	found.append_array(_extraction_problems(PmcAi.dict(table.get("extraction"))))
	found.append_array(_run_problems(PmcAi.dict(table.get("pressure")), PmcAi.dict(table.get("run")), bottom_floor))
	var rows: Array = table.get("scaling", [])
	for i in bottom_floor:
		var row: Dictionary = PmcAi.dict(rows[i]) if i < rows.size() else {}
		if int(row.get("floor", 0)) != i + 1:
			found.append("floors.json: scaling needs a row for floor %d, in order" % (i + 1))
			continue
		for key in SCALING_RANGES:
			var span: Variant = row.get(key)
			if not span is Array or span.size() != 2 or int(span[0]) < 0 or int(span[1]) < int(span[0]):
				found.append("floors.json: scaling floor %d's %s must be [min, max]" % [i + 1, key])
		if PmcAi.number(row, "guard_share", -1.0) < 0.0 or PmcAi.number(row, "guard_share", -1.0) > 1.0:
			found.append("floors.json: scaling floor %d's guard_share must be 0 to 1" % (i + 1))
		if int(row.get("ai_pmcs", -1)) < 0 or int(row.get("pmc_difficulty", 0)) < 1 or int(row.get("pmc_difficulty", 0)) > 5:
			found.append("floors.json: scaling floor %d needs ai_pmcs 0 or more and pmc_difficulty 1-5" % (i + 1))
		if PmcAi.number(row, "boss_health", 0.0) <= 0.0:
			found.append("floors.json: scaling floor %d's boss_health must be above 0" % (i + 1))
		if i > 0 and rows.size() > i and _total(row) < _total(PmcAi.dict(rows[i - 1])):
			found.append("floors.json: scaling floor %d is easier than the floor above" % (i + 1))
	for theme: String in themes:
		var entry := PmcAi.dict(themes[theme])
		for key in COLORS:
			var value: Variant = entry.get(key)
			if not value is Array or value.size() != 3:
				found.append("floors.json: theme %s needs a colour %s [r, g, b]" % [theme, key])
		if not str(entry.get("climate", "")) in CLIMATES:
			found.append("floors.json: theme %s's climate must be Temperate, Hot or Cold" % theme)
		if not entry.get("indoor", false) is bool:
			found.append("floors.json: theme %s's indoor must be true or false" % theme)
		for drain in ["energy_drain", "hydration_drain"]:
			if PmcAi.number(entry, drain, 0.0) < 0.5 or PmcAi.number(entry, drain, 0.0) > 3.0:
				found.append("floors.json: theme %s's %s must be 0.5 to 3" % [theme, drain])
		if PmcAi.number(entry, "wall_height", 0.0) < 2.4:
			found.append("floors.json: theme %s's wall_height must be at least 2.4 metres" % theme)
		var props: Variant = entry.get("props")
		if not props is Array or props.is_empty():
			found.append("floors.json: theme %s needs props" % theme)
			continue
		for prop: Variant in props:
			var shape := PmcAi.dict(prop)
			var size: Variant = shape.get("size")
			if not str(shape.get("shape", "")) in ["box", "cylinder"] or not size is Array or size.size() != 3 \
					or (size as Array).any(func(v: Variant) -> bool: return float(v) <= 0.0) or not shape.get("color") is Array:
				found.append("floors.json: theme %s has a prop without a shape (box or cylinder), size and colour" % theme)
	return found


## The corridors, the multi-level rooms, the teleporters and the full map (DESIGN.md §5.2, §5.8).
static func _layout_problems(table: Dictionary) -> Array[String]:
	var found: Array[String] = []
	var ways := PmcAi.dict(table.get("corridors"))
	var length: Variant = ways.get("length")
	if PmcAi.number(ways, "apart", -1.0) < 0.0 or PmcAi.number(ways, "apart", -1.0) > 1.0 or PmcAi.number(ways, "bend", -1.0) < 0.0 \
			or PmcAi.number(ways, "bend", -1.0) > 1.0:
		found.append("floors.json: corridors.apart and corridors.bend must be chances, 0 to 1")
	if not length is Array or length.size() != 2 or int(length[0]) < 1 or int(length[1]) < int(length[0]) or int(length[1]) > 3:
		found.append("floors.json: corridors.length must be [min, max] cells, 1 to 3")
	var levels_entry := PmcAi.dict(table.get("levels"))
	if PmcAi.number(levels_entry, "max_height", 0.0) <= 0.0 or PmcAi.number(levels_entry, "max_height", 0.0) > 0.8:
		found.append("floors.json: levels.max_height must be above 0 and at most 0.8 m (low enough to shoot over)")
	if PmcAi.number(levels_entry, "max_slope", 0.0) <= 0.0 or PmcAi.number(levels_entry, "max_slope", 0.0) > 40.0:
		found.append("floors.json: levels.max_slope must be above 0 and at most 40 degrees (the AI and you walk up it)")
	var pads := PmcAi.dict(table.get("teleporters"))
	var chance := PmcAi.number(pads, "chance", -1.0)
	var never: Variant = pads.get("never")
	var always: Variant = pads.get("always")
	if chance < 0.0 or chance > 1.0 or PmcAi.number(pads, "fade_seconds", 0.0) <= 0.0:
		found.append("floors.json: teleporters needs a chance 0 to 1 and fade_seconds above 0")
	if not never is Array or not always is Array or (never as Array).any(func(v: Variant) -> bool: return not str(v) in ROOM_TYPES) \
			or (always as Array).any(func(v: Variant) -> bool: return not str(v) in ROOM_TYPES or v in never) or not "start" in (always as Array) \
			or not ["boss", "secret", "locked"].all(func(type: String) -> bool: return type in (never as Array)):
		found.append("floors.json: teleporters.never must hold boss, secret and locked, always must hold start, both room types, none in both")
	var map := PmcAi.dict(table.get("map"))
	var zoom: Variant = map.get("zoom")
	if not zoom is Array or zoom.size() != 2 or float(zoom[0]) <= 0.0 or float(zoom[1]) <= float(zoom[0]) \
			or PmcAi.number(map, "open_zoom", 0.0) < float(zoom[0]) or PmcAi.number(map, "open_zoom", 0.0) > float(zoom[1]):
		found.append("floors.json: map.zoom must be [out, in] above 0 with open_zoom between")
	if PmcAi.number(map, "zoom_step", 0.0) <= 1.0 or PmcAi.number(map, "pan_speed", 0.0) <= 0.0 or PmcAi.number(map, "minimap_size", 0.0) < 120.0 \
			or PmcAi.number(map, "minimap_scale", 0.0) <= 0.0:
		found.append("floors.json: map needs a zoom_step above 1, a pan_speed above 0, a minimap_size of 120 px or more and a minimap_scale above 0")
	var hold := PmcAi.number(map, "tab_hold", 0.0)
	if hold < 0.1 or hold > 0.6:
		found.append("floors.json: map.tab_hold must be 0.1 to 0.6 s (a tap still opens the inventory, a hold shows the map)")
	return found


## Everything a floor's enemies add up to, for the "deeper is never easier" check.
static func _total(row: Dictionary) -> float:
	var enemies := PmcAi.pair(row.get("enemies"), [0, 0])
	var guards := PmcAi.pair(row.get("boss_guards"), [0, 0])
	return float(enemies[0]) + float(enemies[1]) + float(guards[0]) + float(guards[1]) + float(row.get("ai_pmcs", 0)) \
		+ PmcAi.number(row, "boss_health") * 10.0 + PmcAi.number(row, "guard_share") * 10.0


static func _mix_problems(entry: Dictionary, bottom_floor: int) -> Array[String]:
	var found: Array[String] = []
	if int(PmcAi.dict(entry.get("supply")).get("count", 0)) < 1:
		found.append("floors.json: mix.supply.count must be at least 1 (one Supply room a floor)")
	for kind in ["trader", "secret", "challenge"]:  # Loot (Treasure) rooms are counted in loot_rooms.json (LootRooms).
		var chance := PmcAi.number(PmcAi.dict(entry.get(kind)), "chance", -1.0)
		if chance < 0.0 or chance > 1.0 or int(PmcAi.dict(entry.get(kind)).get("from", 0)) < 1:
			found.append("floors.json: mix.%s needs a chance 0 to 1 and a first floor (from)" % kind)
	if entry.has("treasure"):
		found.append("floors.json: mix.treasure is gone (E21c): loot rooms are counted in loot_rooms.json")
	var locked := PmcAi.dict(entry.get("locked"))
	var floors: Variant = locked.get("floors")
	if not floors is Array or (floors as Array).any(func(v: Variant) -> bool: return int(v) < 1 or int(v) > bottom_floor):
		found.append("floors.json: mix.locked.floors must be floors 1 to %d" % bottom_floor)
	var count: Variant = locked.get("count")
	if not count is Array or count.size() != 2 or int(count[0]) < 0 or int(count[1]) < int(count[0]):
		found.append("floors.json: mix.locked.count must be [min, max]")
	var share := PmcAi.number(entry, "loot_share", -1.0)
	if share < 0.0 or share > 0.8:
		found.append("floors.json: mix.loot_share must be 0 to 0.8 (Combat rooms are the most)")
	return found


static func _extraction_problems(entry: Dictionary) -> Array[String]:
	var found: Array[String] = []
	var distance: Variant = entry.get("always_distance")
	if not distance is Array or distance.size() != 2 or int(distance[0]) < 1 or int(distance[1]) < int(distance[0]):
		found.append("floors.json: extraction.always_distance must be [min, max] rooms from Start, at least 1")
	var chances: Variant = entry.get("extra_chances")
	if not chances is Array or chances.size() > 2 or (chances as Array).any(func(v: Variant) -> bool: return float(v) < 0.0 or float(v) > 1.0):
		found.append("floors.json: extraction.extra_chances must be up to two chances (1-3 extracts a floor)")
	var kinds := PmcAi.dict(entry.get("extra_kinds"))
	if kinds.keys().any(func(k: Variant) -> bool: return not str(k) in ["conditional", "hidden"]) or float(kinds.get("conditional", 0)) + float(kinds.get("hidden", 0)) <= 0.0:
		found.append("floors.json: extraction.extra_kinds must weigh conditional and hidden")
	var conditions := PmcAi.dict(entry.get("conditions"))
	if conditions.is_empty() or conditions.keys().any(func(k: Variant) -> bool: return not str(k) in CONDITIONS):
		found.append("floors.json: extraction.conditions must weigh pay, item and power")
	var price: Variant = entry.get("price")
	if not price is Array or price.size() != 2 or int(price[0]) <= 0 or int(price[1]) < 0:
		found.append("floors.json: extraction.price must be [roubles on floor 1, more per floor]")
	var items: Variant = entry.get("items")
	if not items is Array or items.is_empty() or (items as Array).any(func(v: Variant) -> bool: return not ItemDB.has_item(str(v))):
		found.append("floors.json: extraction.items must be item ids")
	if PmcAi.number(entry, "countdown", 0.0) <= 0.0 or PmcAi.number(entry, "radius", 0.0) < 0.8:
		found.append("floors.json: extraction needs a countdown above 0 and a radius of at least 0.8 metres")
	return found


## The soft pressure and the run: a warning before the first wave, waves that grow, a start floor for each
## side on the floors.
static func _run_problems(pressure: Dictionary, run: Dictionary, bottom_floor: int) -> Array[String]:
	var found: Array[String] = []
	var warn := PmcAi.number(pressure, "warn_seconds", 0.0)
	if warn <= 0.0 or PmcAi.number(pressure, "wave_seconds", 0.0) < warn or PmcAi.number(pressure, "wave_interval", 0.0) <= 0.0:
		found.append("floors.json: pressure needs warn_seconds above 0, wave_seconds after it and a wave_interval above 0")
	var size: Variant = pressure.get("wave_size")
	if not size is Array or size.size() != 2 or int(size[0]) < 1 or int(size[1]) < 0 or int(pressure.get("max_size", 0)) < int(size[0]) \
			or int(pressure.get("max_alive", 0)) < int(pressure.get("max_size", 0)):
		found.append("floors.json: pressure.wave_size must be [first, growth] with max_size at least the first and max_alive at least max_size")
	var share := PmcAi.number(pressure, "guard_share", -1.0)
	if share < 0.0 or share > 1.0 or PmcAi.number(pressure, "min_distance", -1.0) < 0.0 or PmcAi.number(pressure, "retry_seconds", 0.0) <= 0.0:
		found.append("floors.json: pressure needs a guard_share 0 to 1, a min_distance of 0 or more and retry_seconds above 0")
	var scav: Variant = run.get("scav_floors")
	if int(run.get("pmc_floor", 0)) < 1 or int(run.get("pmc_floor", 0)) > bottom_floor or not scav is Array or scav.size() != 2 \
			or int(scav[0]) < 1 or int(scav[1]) < int(scav[0]) or int(scav[1]) > bottom_floor:
		found.append("floors.json: run needs a pmc_floor and scav_floors [first, last] within floors 1 to %d" % bottom_floor)
	if PmcAi.number(run, "descend_fade_seconds", 0.0) <= 0.0:
		found.append("floors.json: run.descend_fade_seconds must be above 0")
	return found
