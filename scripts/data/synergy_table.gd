class_name SynergyTable
extends RefCounted
## Synergies as data (DESIGN.md §6.10; plan E21b): data/synergies/*.json, each {id, name, needs, text, hint,
## stats, effects}. A need is "weapon:<special weapon id>", "relic:<relic id>" or "class:<weapon class>"
## (any gun of that class, realistic or special: "any shotgun"). Held: a weapon or class need by a gun
## in a weapon slot (primary, secondary, pistol; not the bags), a relic need by a relic in the Relic bar.
## Active: every need held. Its bonus (stats, as a relic's; effects, effect modules) applies while it's
## active and, if it needs a gun, while that gun (or one of them) is in hand (applies()). The Codex
## (SynergyCodex) shows the ones found in full and the rest as "???" with the hint. problems() runs when
## the items load (ItemDB): every special weapon must have a synergy of its own.

const DIR := "res://data/synergies/"
## The pack's 11 synergies (plan E21b).
const PACK: Array[String] = ["wildfire", "pinball_wizard", "absolute_zero", "storm_chaser", "speed_demon", "deadeye", "phantom",
	"matrix", "golden_hour", "double_trouble", "spin_doctor"]
## The fewest synergies of our own (on top of the pack's).
const MIN_ORIGINALS := 40
const KINDS: Array[String] = ["weapon", "relic", "class"]
## The weapon classes a class need may name.
const CLASSES: Array[String] = ["pistol", "smg", "shotgun", "assault_rifle", "lmg", "dmr", "bolt_action"]

static var _synergies := {}
static var _all: Array[Dictionary] = []
static var _load_problems: Array[String] = []
## Item id -> synergy ids that name it (weapon or relic), and class -> synergy ids.
static var _by_need := {}


## Reads the files again (tests that change them).
static func reload() -> void:
	_synergies = {}
	_all = []
	_load_problems = []
	_by_need = {}


static func _load() -> void:
	if not _all.is_empty() or not _load_problems.is_empty():
		return
	for file in DirAccess.get_files_at(DIR):
		if not file.ends_with(".json"):
			continue
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DIR + file))
		if not parsed is Dictionary:
			_load_problems.append("synergies: %s isn't a JSON object" % file)
			continue
		for entry: Variant in parsed.get("synergies", []):
			var synergy := PmcAi.dict(entry).duplicate(true)
			var id := str(synergy.get("id", ""))
			if id == "" or _synergies.has(id):
				_load_problems.append("synergies: %s: a synergy without an id, or a second %s" % [file, id])
				continue
			synergy.stats = PmcAi.dict(synergy.get("stats"))
			synergy.effects = PmcAi.dict(synergy.get("effects"))
			var needs: Array[Dictionary] = []
			for need: Variant in synergy.get("needs", []):
				var parts := str(need).split(":")
				needs.append({"kind": parts[0] if parts.size() == 2 else "", "id": parts[1] if parts.size() == 2 else str(need)})
				var key := str(need)
				if not _by_need.has(key):
					_by_need[key] = []
				_by_need[key].append(id)
			synergy.parsed = needs
			_synergies[id] = synergy
			_all.append(synergy)
	_all.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return str(a.name) < str(b.name))
	if _all.is_empty() and _load_problems.is_empty():
		_load_problems.append("synergies: none in %s" % DIR)


## Every synergy, by name.
static func all() -> Array[Dictionary]:
	_load()
	return _all


static func has(id: String) -> bool:
	_load()
	return _synergies.has(id)


## Synergy `id` ({} if there is none).
static func get_synergy(id: String) -> Dictionary:
	_load()
	return _synergies.get(id, {})


static func name_of(id: String) -> String:
	return str(get_synergy(id).get("name", id))


## A gun's weapon class ("" for anything else).
static func gun_class(data: ItemData) -> String:
	return str(data.weapon.weapon_class) if data and data.weapon else ""


## True if `need` ({kind, id}) is met by `guns` (the guns in the weapon slots) and `relics` (the bar's ids).
static func met(need: Dictionary, guns: Array[ItemData], relics: Array[String]) -> bool:
	match str(need.kind):
		"relic":
			return str(need.id) in relics
		"weapon", "class":
			for gun in guns:
				if gun_meets(need, gun):
					return true
	return false


## True if `gun` meets weapon or class need `need`.
static func gun_meets(need: Dictionary, gun: ItemData) -> bool:
	if gun == null:
		return false
	match str(need.kind):
		"weapon":
			return gun.id == str(need.id)
		"class":
			return gun_class(gun) == str(need.id)
	return false


## The synergies every need of which `guns` and `relics` hold, by name.
static func active(guns: Array[ItemData], relics: Array[String]) -> Array[String]:
	var result: Array[String] = []
	if relics.is_empty() and guns.size() < 2:
		return result  # Every synergy needs a relic or two guns.
	for synergy in all():
		var all_met := true
		for need: Dictionary in synergy.parsed:
			if not met(need, guns, relics):
				all_met = false
				break
		if all_met:
			result.append(str(synergy.id))
	return result


## True if active synergy `id`'s bonus applies with `hand` (the gun in hand): it needs no gun, or `hand`
## meets one of its gun needs.
static func applies(id: String, hand: ItemData) -> bool:
	var gun_needs := 0
	for need: Dictionary in PmcAi.dict(get_synergy(id)).get("parsed", []):
		if str(need.kind) in ["weapon", "class"]:
			gun_needs += 1
			if gun_meets(need, hand):
				return true
	return gun_needs == 0


## The synergies `data` (an item: a gun) or relic `relic_id` is part of.
static func of_gun(data: ItemData) -> Array[String]:
	_load()
	var result: Array[String] = []
	if data == null or data.weapon == null:
		return result
	for key in ["weapon:" + data.id, "class:" + gun_class(data)]:
		for id: String in _by_need.get(key, []):
			if not id in result:
				result.append(id)
	return result


static func of_relic(relic_id: String) -> Array[String]:
	_load()
	var result: Array[String] = []
	result.assign(_by_need.get("relic:" + relic_id, []))
	return result


# --- The hover highlight (DESIGN.md §6.10) ----------------------------------------------------------------

## The partners of gun `data`: the needs of every synergy it's part of that it doesn't meet itself
## ({kind, id} each). Hovering it in the stash, the raid inventory or the Relic bar lights those up.
static func partners_of_gun(data: ItemData) -> Array:
	var result: Array = []
	for id in of_gun(data):
		for need: Dictionary in get_synergy(id).get("parsed", []):
			if not gun_meets(need, data) and not need in result:
				result.append(need)
	return result


## The partners of relic `relic_id`: the other needs of every synergy it's part of.
static func partners_of_relic(relic_id: String) -> Array:
	var result: Array = []
	for id in of_relic(relic_id):
		for need: Dictionary in get_synergy(id).get("parsed", []):
			if not (str(need.kind) == "relic" and str(need.id) == relic_id) and not need in result:
				result.append(need)
	return result


## True if gun `data` meets one of `needs` (it lights up).
static func lights_gun(data: ItemData, needs: Array) -> bool:
	if data == null or data.weapon == null:
		return false
	for need: Dictionary in needs:
		if gun_meets(need, data):
			return true
	return false


## True if relic `relic_id` is one of `needs` (it lights up).
static func lights_relic(relic_id: String, needs: Array) -> bool:
	for need: Dictionary in needs:
		if str(need.kind) == "relic" and str(need.id) == relic_id:
			return true
	return false


## What a need reads as: "Flare Pistol", "Hot Lead (relic)", "any shotgun".
static func need_text(need: Dictionary) -> String:
	match str(need.kind):
		"weapon":
			return ItemDB.get_item(str(need.id)).display_name if ItemDB.has_item(str(need.id)) else str(need.id)
		"relic":
			return "%s (relic)" % RelicTable.name_of(str(need.id))
		"class":
			return "any %s" % str(need.id).replace("_", " ").replace("smg", "SMG").replace("lmg", "LMG").replace("dmr", "DMR")
	return str(need.id)


## One line per bonus, for the Codex and tooltips.
static func bonus_lines(id: String) -> Array[String]:
	var synergy := get_synergy(id)
	var result := RelicTable.stat_lines(PmcAi.dict(synergy.get("stats")))
	result.append_array(EffectModules.lines(PmcAi.dict(synergy.get("effects"))))
	return result


# --- The data check -------------------------------------------------------------------------------------

## What's wrong with the synergies (empty when they're fine).
static func problems() -> Array[String]:
	var found: Array[String] = []
	_load()
	found.append_array(_load_problems)
	for id in PACK:
		if not has(id):
			found.append("synergies: the pack's %s is missing" % id)
	if all().size() < PACK.size() + MIN_ORIGINALS:
		found.append("synergies: %d, the plan wants the pack's %d and at least %d more" % [all().size(), PACK.size(), MIN_ORIGINALS])
	var names := {}
	var covered := {}
	for synergy in all():
		var label := "synergy %s" % synergy.id
		for key in ["name", "text", "hint"]:
			if str(synergy.get(key, "")) == "":
				found.append("%s: needs a %s" % [label, key])
		if names.has(str(synergy.get("name", ""))):
			found.append("%s: has the same name as %s" % [label, names[str(synergy.name)]])
		names[str(synergy.get("name", ""))] = synergy.id
		var needs: Array = synergy.parsed
		if needs.size() < 2:
			found.append("%s: needs at least two things" % label)
		var seen := {}
		for need: Dictionary in needs:
			var key := "%s:%s" % [need.kind, need.id]
			if seen.has(key):
				found.append("%s: names %s twice" % [label, key])
			seen[key] = true
			match str(need.kind):
				"weapon":
					var gun := ItemDB.get_item(str(need.id)) if ItemDB.has_item(str(need.id)) else null
					if gun == null or not SpecialWeapons.is_special(gun):
						found.append("%s: weapon %s isn't a special weapon" % [label, need.id])
					covered[str(need.id)] = true
				"relic":
					if not RelicTable.has(str(need.id)):
						found.append("%s: relic %s doesn't exist" % [label, need.id])
				"class":
					if not str(need.id) in CLASSES:
						found.append("%s: class %s isn't one of %s" % [label, need.id, CLASSES])
				_:
					found.append("%s: a need must be weapon:<id>, relic:<id> or class:<weapon class>" % label)
		var stats: Dictionary = synergy.stats
		var fx: Dictionary = synergy.effects
		if stats.is_empty() and fx.is_empty():
			found.append("%s: gives nothing (no stats and no effects)" % label)
		for stat: String in stats:
			if not stat in RelicTable.STATS or not PmcAi.is_number(stats[stat]) or is_zero_approx(float(stats[stat])):
				found.append("%s: stat %s must be one of %s, with a number other than 0" % [label, stat, RelicTable.STATS])
		for key: String in fx:
			if key in EffectModules.WEAPON_ONLY:
				found.append("%s: %s is a weapon's own module, not a synergy's" % [label, key])
		found.append_array(EffectModules.problems_of(fx, label))
	for gun in SpecialWeapons.all():
		if not covered.has(gun.id):
			found.append("synergies: special weapon %s has no synergy of its own" % gun.id)
	return found
