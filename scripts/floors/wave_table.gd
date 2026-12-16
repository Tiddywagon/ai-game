class_name WaveTable
extends RefCounted
## Enemy waves as data (DESIGN.md §5.5; plan E22b): one wave a file in data/waves/ (its file name is its
## id), read once. A wave is a list of enemy kinds, each a bot profile (data/bots/<profile>.tres) with a
## count and, optionally, its own name, health (×), speed (×) and whether it pushes in on you; the floors
## and themes it fits, the fights it serves (a Combat room's first wave, an ambush's second, a Challenge
## room's waves) and a weight. A new wave is a new file, no code.
## How many come is the floor's (FloorConfig scaling, DESIGN.md §5.5: a Combat room's enemies and how many
## of them are boss guards; a Challenge wave's own size), so the depth table stays true whatever the files
## hold; the wave says who: roster() deals the fight's Scav places among its Scav kinds and its guard
## places among its guard kinds (a kind of the "guard" profile, or with "guard": true), each in proportion
## to its count (largest remainder, the earlier kind first on a tie), plain Scavs or guards where it has
## none of that side. pick() chooses among the waves that fit, by weight, in id order.
## problems() runs when the items load (ItemDB).

const DIR := "res://data/waves"
const FIGHTS: Array[String] = ["combat", "ambush", "challenge"]
## Profiles a wave can't use: the boss and the mimic have their own spawns.
const NOT_IN_WAVES: Array[String] = ["boss", "mimic"]
const PROFILES := "res://data/bots/%s.tres"

static var _waves: Array[Dictionary] = []
static var _profiles := {}


## Every wave, in id order, each with "id" (its file's name) added.
static func all() -> Array[Dictionary]:
	if _waves.is_empty():
		var files: Array[String] = []
		for file in DirAccess.get_files_at(DIR):
			if file.ends_with(".json"):
				files.append(file)
		files.sort()
		for file in files:
			var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DIR.path_join(file)))
			var wave: Dictionary = parsed if parsed is Dictionary else {}
			wave["id"] = file.get_basename()
			_waves.append(wave)
	return _waves


## Reads the files again (tests that change them).
static func reload() -> void:
	_waves.clear()
	_profiles.clear()


## Wave `id` ({} if there's none).
static func find(id: String) -> Dictionary:
	for wave in all():
		if str(wave.id) == id:
			return wave
	return {}


static func name_of(id: String) -> String:
	return str(find(id).get("name", id.capitalize()))


## True if `wave` fits floor `floor_number` of `theme` in a `fight` (one of FIGHTS).
static func fits(wave: Dictionary, floor_number: int, theme: String, fight: String) -> bool:
	var floors := PmcAi.pair(wave.get("floors"), [1, FloorConfig.bottom()])
	var themes: Array = wave.get("themes", []) if wave.get("themes") is Array else []
	var fights: Array = wave.get("fights", []) if wave.get("fights") is Array else []
	return floor_number >= int(floors[0]) and floor_number <= int(floors[1]) and (themes.is_empty() or theme in themes) \
		and (fights.is_empty() or fight in fights) and PmcAi.number(wave, "weight", 1.0) > 0.0


## The waves that fit (fits()), in id order.
static func fitting(floor_number: int, theme: String, fight: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for wave in all():
		if fits(wave, floor_number, theme, fight):
			result.append(wave)
	return result


## A wave's id for a fight, by weight among those that fit, from `rng` (one roll); "" if none fits.
static func pick(rng: RandomNumberGenerator, floor_number: int, theme: String, fight: String) -> String:
	var options := fitting(floor_number, theme, fight)
	var roll := rng.randf()
	var total := 0.0
	for wave in options:
		total += PmcAi.number(wave, "weight", 1.0)
	var at := roll * total
	for wave in options:
		at -= PmcAi.number(wave, "weight", 1.0)
		if at < 0.0:
			return str(wave.id)
	return str(options.back().id) if not options.is_empty() else ""


## True if kind `entry` (one of a wave's "enemies") takes a guard's place.
static func is_guard(entry: Dictionary) -> bool:
	return bool(entry.get("guard", str(entry.get("profile", "")) == "guard"))


## Wave `id` dealt into `scavs` Scav places and `guards` guard places: [{"kind": its entry, "count",
## "guard": bool}], kinds with none left out, Scavs first. An unknown wave is plain Scavs and guards.
static func roster(id: String, scavs: int, guards: int) -> Array[Dictionary]:
	var kinds: Array = find(id).get("enemies", []) if find(id).get("enemies") is Array else []
	var result: Array[Dictionary] = []
	for guard_side: bool in [false, true]:
		var places := guards if guard_side else scavs
		if places <= 0:
			continue
		var side: Array[Dictionary] = []
		for kind: Variant in kinds:
			if kind is Dictionary and is_guard(kind) == guard_side and int(PmcAi.number(kind, "count", 0.0)) > 0:
				side.append(kind)
		if side.is_empty():
			side.append({"profile": "guard" if guard_side else "scav", "count": 1})
		var dealt := deal(side.map(func(kind: Dictionary) -> int: return int(kind.count)), places)
		for i in side.size():
			if dealt[i] > 0:
				result.append({"kind": side[i], "count": dealt[i], "guard": guard_side})
	return result


## `places` shared out in proportion to `counts`: each gets its whole share, then the places left go to
## the largest remainders (the earlier on a tie).
static func deal(counts: Array, places: int) -> Array[int]:
	var total := 0
	for count: int in counts:
		total += maxi(count, 0)
	var result: Array[int] = []
	var left := places
	var remainders: Array[float] = []
	for count: int in counts:
		var exact := float(places * maxi(count, 0)) / maxf(total, 1)
		result.append(floori(exact))
		remainders.append(exact - floorf(exact))
		left -= floori(exact)
	while left > 0 and not result.is_empty():
		var best := 0
		for i in remainders.size():
			if remainders[i] > remainders[best] + 0.000001:
				best = i
		result[best] += 1
		remainders[best] = -1.0
		left -= 1
	return result


## The bot profile of kind `kind` (a copy with its name, health, speed and push), made once per kind.
static func profile_of(kind: Dictionary) -> BotProfile:
	var key := JSON.stringify(kind)
	if _profiles.has(key):
		return _profiles[key]
	var base := load(PROFILES % str(kind.get("profile", "scav"))) as BotProfile
	if base == null:
		base = load(PROFILES % "scav") as BotProfile
	var made := base
	if kind.has("name") or kind.has("health") or kind.has("speed") or kind.has("pushes"):
		made = base.duplicate() as BotProfile
		made.display_name = str(kind.get("name", base.display_name))
		made.health_multiplier = base.health_multiplier * PmcAi.number(kind, "health", 1.0)
		made.walk_speed = base.walk_speed * PmcAi.number(kind, "speed", 1.0)
		made.sprint_speed = base.sprint_speed * PmcAi.number(kind, "speed", 1.0)
		made.pushes = bool(kind.get("pushes", base.pushes))
	_profiles[key] = made
	return made


## A zone's label for kind `kind` ("Scavs" and "Guards" for the plain ones, as before waves; else its
## name run together: "ScavRusher").
static func label_of(kind: Dictionary, guard: bool) -> String:
	if not kind.has("name"):
		return "Guards" if guard else "Scavs"
	return str(kind.name).to_pascal_case()


# --- The data check ----------------------------------------------------------------------------------------

## What's wrong with the waves: each one's fields and kinds, and every floor's theme has a wave for each
## fight.
static func problems() -> Array[String]:
	var found: Array[String] = []
	if all().is_empty():
		return ["data/waves: no wave files"]
	for wave in all():
		found.append_array(wave_problems(wave))
	for floor_number in range(1, FloorConfig.bottom() + 1):
		var theme := FloorConfig.theme_of(floor_number)
		for fight in FIGHTS:
			if fitting(floor_number, theme, fight).is_empty():
				found.append("data/waves: no wave fits a %s fight on floor %d (%s)" % [fight, floor_number, theme])
	return found


## What's wrong with one wave (`wave`, with its "id").
static func wave_problems(wave: Dictionary) -> Array[String]:
	var found: Array[String] = []
	var label := "data/waves/%s.json" % str(wave.get("id", "?"))
	if str(wave.get("name", "")) == "":
		found.append("%s: needs a name" % label)
	var floors: Variant = wave.get("floors")
	if not (floors is Array and floors.size() == 2 and floors.all(PmcAi.is_number)) or int(floors[0]) < 1 or int(floors[1]) < int(floors[0]) \
			or int(floors[1]) > FloorConfig.bottom():
		found.append("%s: floors must be [first, last], 1 to %d" % [label, FloorConfig.bottom()])
	if PmcAi.number(wave, "weight", -1.0) <= 0.0:
		found.append("%s: weight must be above 0" % label)
	var themes: Variant = wave.get("themes", [])
	var known: Array[String] = []
	for row: Variant in FloorConfig.data().get("tiers", []):
		known.append(str(PmcAi.dict(row).get("theme", "")))
	if not themes is Array or (themes as Array).any(func(theme: Variant) -> bool: return not str(theme) in known):
		found.append("%s: themes must be a list of theme ids (%s), empty for any" % [label, ", ".join(known)])
	var fights: Variant = wave.get("fights", [])
	if not fights is Array or (fights as Array).any(func(fight: Variant) -> bool: return not str(fight) in FIGHTS):
		found.append("%s: fights must be a list of %s, empty for all" % [label, ", ".join(FIGHTS)])
	var kinds: Variant = wave.get("enemies")
	if not kinds is Array or (kinds as Array).is_empty():
		found.append("%s: needs enemies (a list of kinds)" % label)
		return found
	for kind_value: Variant in kinds:
		var kind := PmcAi.dict(kind_value)
		var profile := str(kind.get("profile", ""))
		var count: Variant = kind.get("count")
		if profile in NOT_IN_WAVES or not ResourceLoader.exists(PROFILES % profile) or not load(PROFILES % profile) is BotProfile:
			found.append("%s: kind %s: profile must be a bot profile in data/bots (not %s)" % [label, kind, ", ".join(NOT_IN_WAVES)])
		elif (load(PROFILES % profile) as BotProfile).side == Actor.Side.PMC:
			found.append("%s: kind %s: profile %s is an AI PMC's" % [label, kind, profile])
		if not (count is int or (count is float and is_equal_approx(count, roundf(count)))) or int(count) < 1:
			found.append("%s: kind %s: count must be a whole number, 1 or more" % [label, kind])
		if kind.has("health") and (PmcAi.number(kind, "health", 0.0) < 0.25 or PmcAi.number(kind, "health", 0.0) > 4.0):
			found.append("%s: kind %s: health must be 0.25 to 4" % [label, kind])
		if kind.has("speed") and (PmcAi.number(kind, "speed", 0.0) < 0.5 or PmcAi.number(kind, "speed", 0.0) > 2.0):
			found.append("%s: kind %s: speed must be 0.5 to 2" % [label, kind])
		if kind.has("name") and str(kind.name).strip_edges() == "":
			found.append("%s: kind %s: a name can't be empty" % [label, kind])
		for key: Variant in kind:
			if not str(key) in ["profile", "count", "name", "health", "speed", "pushes", "guard"]:
				found.append("%s: kind %s: unknown field %s" % [label, kind, key])
	return found
