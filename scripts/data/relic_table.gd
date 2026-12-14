class_name RelicTable
extends RefCounted
## Relics as data (DESIGN.md §6.10; plan E21b): passive run items found in a raid, held in the Relic bar
## (RelicBar) and lost with the raid. data/relics/<rarity>.json lists them ({"rarity", "relics": [{id, name,
## text, stats, effects, look}]}); data/config/relics.json holds the bar, the stats and their caps, the
## drop share, the extraction conversion and the trophy chance. A relic's "stats" are numbers the bar adds
## up (STATS: damage, fire rate, reload, accuracy, move speed, stamina, armor, carry weight, vision...);
## its "effects" are effect modules (EffectModules: bounce, pierce, statuses, triggers...), the same ones
## special weapons use, stacked on whatever gun is in hand, realistic or special. Not items: they never
## sit in a grid, a stash or a trader's list. They drop by the shared odds (SpecialOdds: roll()).
## problems() runs when the items load (ItemDB).

const DIR := "res://data/relics/"
const CONFIG_PATH := "res://data/config/relics.json"
## The pack's 19 relics (plan E21b), id -> rarity: every one must exist at its rarity.
const PACK := {"lucky_bullet": 0, "running_shoes": 0, "extra_pouch": 0, "bandolier": 1, "steel_plate_insert": 1,
	"coffee_thermos": 1, "rubber_bullets": 1, "scope_polisher": 2, "hot_lead": 2, "ice_pack": 2, "battery_pack": 2,
	"ghost_rounds": 3, "combat_medic_patch": 3, "roll_master": 3, "bullet_time_watch": 4, "gold_tooth": 4,
	"twin_barrel_charm": 4, "extraction_compass": 5, "crown_of_the_deep": 5}
## How many relics there are (the pack's 19 and 50 originals).
const COUNT := 69
## The stats a relic (or a synergy) may change, each capped in relics.json "stats".
const STATS: Array[String] = ["damage", "damage_per_floor", "fire_rate", "reload", "accuracy", "move_speed", "stamina",
	"stamina_regen", "roll_cost", "armor", "armor_hits", "carry", "vision", "ammo", "regen", "chest_value", "slots", "reveal",
	"burn_damage", "poison_damage", "shock_damage"]
## How each stat reads on a tooltip ("%s" takes the value: a share as a percentage, else the number).
const STAT_TEXT := {"damage": ["%s damage", true], "damage_per_floor": ["%s damage per floor descended", true],
	"fire_rate": ["%s fire rate", true], "reload": ["%s reload speed", true], "accuracy": ["%s accuracy", true],
	"move_speed": ["%s move speed", true], "stamina": ["%s stamina", false], "stamina_regen": ["%s stamina regen", true],
	"roll_cost": ["%s less stamina a roll", true], "armor": ["%s less armor wear", true], "armor_hits": ["%s armor hit before it wears", false],
	"carry": ["%s kg carry", false], "vision": ["%s vision range", true], "ammo": ["%s ammo capacity", true],
	"regen": ["%s HP/s while not shooting", false], "chest_value": ["%s value of loot from chests", true],
	"slots": ["%s relic slot", false], "reveal": ["Reveals the floor and its loot rooms", false],
	"burn_damage": ["%s burn damage", true], "poison_damage": ["%s poison damage", true], "shock_damage": ["%s shock damage", true]}
## The icon shapes (RelicLook).
const SHAPES: Array[String] = ["drop", "diamond", "circle", "square", "triangle", "hex", "star", "ring", "cross", "shield", "heart", "bolt"]

static var _config := {}
static var _relics := {}
static var _all: Array[Dictionary] = []
static var _load_problems: Array[String] = []


## data/config/relics.json.
static func config() -> Dictionary:
	if _config.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
		_config = parsed if parsed is Dictionary else {}
	return _config


## Reads the files again (tests that change them).
static func reload() -> void:
	_config = {}
	_relics = {}
	_all = []
	_load_problems = []


static func _load() -> void:
	if not _all.is_empty() or not _load_problems.is_empty():
		return
	for file in DirAccess.get_files_at(DIR):
		if not file.ends_with(".json"):
			continue
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DIR + file))
		if not parsed is Dictionary:
			_load_problems.append("relics: %s isn't a JSON object" % file)
			continue
		var rarity := ItemData.RARITY_IDS.find(str(parsed.get("rarity", "")))
		if rarity < 0:
			_load_problems.append("relics: %s needs a rarity (%s)" % [file, ", ".join(ItemData.RARITY_IDS)])
			continue
		for entry: Variant in parsed.get("relics", []):
			var relic := PmcAi.dict(entry).duplicate(true)
			var id := str(relic.get("id", ""))
			if id == "" or _relics.has(id):
				_load_problems.append("relics: %s: a relic without an id, or a second %s" % [file, id])
				continue
			relic.rarity = rarity
			relic.stats = PmcAi.dict(relic.get("stats"))
			relic.effects = PmcAi.dict(relic.get("effects"))
			relic.look = PmcAi.dict(relic.get("look"))
			_relics[id] = relic
			_all.append(relic)
	_all.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return str(a.name) < str(b.name) if a.rarity == b.rarity else int(a.rarity) < int(b.rarity))
	if _all.is_empty() and _load_problems.is_empty():
		_load_problems.append("relics: none in %s" % DIR)


## Every relic, by rarity then name.
static func all() -> Array[Dictionary]:
	_load()
	return _all


## True if a relic has id `id`.
static func has(id: String) -> bool:
	_load()
	return _relics.has(id)


## Relic `id` ({} if there is none).
static func get_relic(id: String) -> Dictionary:
	_load()
	return _relics.get(id, {})


## Relic `id`'s name ("" if there is none).
static func name_of(id: String) -> String:
	return str(get_relic(id).get("name", ""))


## Relic `id`'s rarity (ItemData.Rarity; 0 if there is none).
static func rarity_of(id: String) -> int:
	return int(get_relic(id).get("rarity", 0))


## The relics of `rarity`.
static func of_rarity(rarity: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for relic in all():
		if int(relic.rarity) == rarity:
			result.append(relic)
	return result


## One relic rolled with `rng` on `floor_number`'s shared odds (SpecialOdds), its rarity kept within
## [`lowest`, `highest`]: the rarity first, then one of that rarity evenly. "" if there are none.
static func roll(floor_number: int, rng: RandomNumberGenerator, lowest := 0, highest := 5) -> String:
	var rarity := SpecialOdds.roll_rarity(floor_number, rng, lowest, highest)
	for step in 6:  # A rarity with none (data being edited): the nearest below, then above.
		for candidate in [rarity - step, rarity + step]:
			if candidate < 0 or candidate > 5:
				continue
			var pool := of_rarity(candidate)
			if not pool.is_empty():
				return str(pool[rng.randi() % pool.size()].id)
	return ""


# --- Config ---------------------------------------------------------------------------------------------

## A number from relics.json (`group` "" for a top-level one).
static func number(group: String, key: String, fallback := 0.0) -> float:
	var table := config() if group == "" else PmcAi.dict(config().get(group))
	return PmcAi.number(table, key, fallback)


## The Relic bar's slots at the start of a raid.
static func base_slots() -> int:
	return int(number("bar", "slots", 6.0))


## The most slots the bar can have.
static func max_slots() -> int:
	return int(number("bar", "max_slots", 9.0))


## The most the bar's relics and synergies can add up to on `stat`, either way.
static func stat_cap(stat: String) -> float:
	return number("stats", stat, 0.0)


## The chance a special drop (the Challenge reward chest, a floor boss) is a relic (a loot room's center chest
## has its own: LootRooms.relic_share()).
static func relic_share() -> float:
	return clampf(number("drops", "relic_share", 0.5), 0.0, 1.0)


## The roubles (x) and Drip (y) a relic of `rarity` is worth on extraction.
static func conversion(rarity: int) -> Vector2i:
	var rows: Array = config().get("conversion", [])
	if rows.is_empty():
		return Vector2i.ZERO
	var row := PmcAi.dict(rows[clampi(rarity, 0, rows.size() - 1)])
	return Vector2i(int(PmcAi.number(row, "roubles")), int(PmcAi.number(row, "drip")))


## The chance an extracted relic is kept as a found-in-raid trophy too.
static func trophy_chance() -> float:
	return clampf(number("", "trophy_chance", 0.05), 0.0, 1.0)


# --- Text -----------------------------------------------------------------------------------------------

## `stats` (a relic's or the bar's) as tooltip lines, e.g. "+5% damage".
static func stat_lines(stats: Dictionary) -> Array[String]:
	var result: Array[String] = []
	for stat in STATS:
		if not stats.has(stat) or is_zero_approx(float(stats[stat])):
			continue
		var value := float(stats[stat])
		var form: Array = STAT_TEXT.get(stat, ["%s " + stat, false])
		var shown := ("%+d%%" % roundi(value * 100.0)) if bool(form[1]) else ("%+d" % roundi(value) if is_equal_approx(value, roundf(value)) else "%+.1f" % value)
		result.append(str(form[0]) % shown if "%s" in str(form[0]) else str(form[0]))
	return result


## Relic `id`'s tooltip: its name, rarity and what it does.
static func tooltip(id: String) -> String:
	var relic := get_relic(id)
	if relic.is_empty():
		return id
	return "%s\n%s relic\n%s" % [relic.name, Palette.RARITY_NAMES[int(relic.rarity)], relic.get("text", "")]


# --- The data check -------------------------------------------------------------------------------------

## What's wrong with the relics and relics.json (empty when they're fine).
static func problems() -> Array[String]:
	var found: Array[String] = []
	_load()
	found.append_array(_load_problems)
	var table := config()
	if table.is_empty():
		found.append("relics.json: missing or not a JSON object")
		return found
	if all().size() != COUNT:
		found.append("relics: %d, the plan has %d (the pack's 19 and 50 originals)" % [all().size(), COUNT])
	for id: String in PACK:
		if not has(id) or rarity_of(id) != int(PACK[id]):
			found.append("relics: the pack's %s must be a relic of rarity %s" % [id, ItemData.RARITY_IDS[int(PACK[id])]])
	for rarity in 6:
		if of_rarity(rarity).size() < 5:
			found.append("relics: fewer than 5 of rarity %s" % ItemData.RARITY_IDS[rarity])
	if base_slots() < 1 or max_slots() < base_slots():
		found.append("relics.json: bar.slots must be 1 or more and max_slots at least that")
	for stat in STATS:
		if stat_cap(stat) <= 0.0:
			found.append("relics.json: stats.%s must be a cap above 0" % stat)
	if number("", "regen_delay", -1.0) <= 0.0:
		found.append("relics.json: regen_delay must be above 0")
	if number("twin", "damage", -1.0) <= 0.0 or number("twin", "damage", -1.0) > 1.0 or number("twin", "angle", -1.0) < 0.0:
		found.append("relics.json: twin needs damage (0-1) and angle (degrees)")
	if number("shockwave", "radius", -1.0) <= 0.0:
		found.append("relics.json: shockwave.radius must be above 0")
	if number("drops", "relic_share", -1.0) < 0.0 or number("drops", "relic_share", -1.0) > 1.0 or number("drops", "pickup_radius", -1.0) <= 0.0:
		found.append("relics.json: drops needs relic_share (0-1) and pickup_radius (m)")
	var chance := number("", "trophy_chance", -1.0)
	if chance < 0.0 or chance > 1.0:
		found.append("relics.json: trophy_chance must be 0-1")
	var rows: Array = table.get("conversion", []) if table.get("conversion") is Array else []
	if rows.size() != 6:
		found.append("relics.json: conversion needs 6 rows (Common to Legendary)")
	else:
		for rarity in range(1, 6):
			if conversion(rarity).x <= conversion(rarity - 1).x or conversion(rarity).y < conversion(rarity - 1).y or conversion(0).x <= 0:
				found.append("relics.json: conversion must pay more roubles (and no less Drip) the rarer the relic")
				break
	var seen_looks := {}
	var names := {}
	for relic in all():
		var label := "relic %s" % relic.id
		if str(relic.get("name", "")) == "" or str(relic.get("text", "")) == "":
			found.append("%s: needs a name and a text" % label)
		if names.has(str(relic.get("name", ""))):
			found.append("%s: has the same name as %s" % [label, names[str(relic.name)]])
		names[str(relic.get("name", ""))] = relic.id
		var stats: Dictionary = relic.stats
		var fx: Dictionary = relic.effects
		if stats.is_empty() and fx.is_empty():
			found.append("%s: does nothing (no stats and no effects)" % label)
		for stat: String in stats:
			if not stat in STATS or not PmcAi.is_number(stats[stat]) or is_zero_approx(float(stats[stat])):
				found.append("%s: stat %s must be one of %s, with a number other than 0" % [label, stat, STATS])
			elif absf(float(stats[stat])) > stat_cap(stat) + 0.0001:
				found.append("%s: %s is over its cap (%s)" % [label, stat, stat_cap(stat)])
		for key: String in fx:
			if key in EffectModules.WEAPON_ONLY:
				found.append("%s: %s is a weapon's own module, not a relic's" % [label, key])
		found.append_array(EffectModules.problems_of(fx, label))
		var look: Dictionary = relic.look
		var hex := str(look.get("color", ""))
		if not str(look.get("shape", "")) in SHAPES or not hex.begins_with("#") or hex.length() != 7:
			found.append("%s: look needs a shape (%s) and a color (#rrggbb)" % [label, SHAPES])
		var key := "%s %s" % [look.get("shape"), hex.to_lower()]
		if seen_looks.has(key):
			found.append("%s: looks the same as %s" % [label, seen_looks[key]])
		seen_looks[key] = relic.id
	return found
