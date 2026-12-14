class_name SpecialOdds
extends RefCounted
## The shared rarity odds (DESIGN.md §6.9; plan E21): data/config/special_odds.json, read once. One roll
## for a special weapon (E21a; relics and loot rooms' center chests use the same table from E21b and
## E21c) picks a rarity by the floor's row of percentages (every rarity possible on every floor, the
## higher ones much rarer early), then an item of that rarity. These rolls are their own, like figures
## and lottery tickets: they never count in the loot tables or DESIGN §5.6's Legendary table. The file
## also says where special weapons drop outside loot rooms: a floor boss's chance by floor and the
## Challenge room's reward chest (source_chance()); a loot room's center chest rolls on these odds within
## its tier's range (LootRooms). problems() runs when
## the items load (ItemDB).

const PATH := "res://data/config/special_odds.json"
const RARITY_COUNT := 6
## The drop sources with one chance each (the boss's goes by floor: boss_chance()).
const SOURCES: Array[String] = ["challenge"]

static var _data := {}


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_data = parsed if parsed is Dictionary else {}
	return _data


## Reads the file again (tests that change it).
static func reload() -> void:
	_data = {}


## The odds row of `floor_number` (percent per rarity, Common first; the last row past the bottom).
static func percents(floor_number: int) -> PackedFloat32Array:
	var rows: Array = data().get("odds", [])
	var found: Variant = null
	for row: Variant in rows:
		var floors: Array = PmcAi.pair(PmcAi.dict(row).get("floors"), [0, -1])
		if floor_number >= int(floors[0]) and floor_number <= int(floors[1]):
			found = row
			break
	if found == null and not rows.is_empty():
		found = rows.back() if floor_number > 1 else rows.front()
	var result := PackedFloat32Array()
	for value: Variant in PmcAi.dict(found).get("percent", []):
		result.append(float(value))
	if result.size() != RARITY_COUNT:
		result = PackedFloat32Array([100, 0, 0, 0, 0, 0])
	return result


## The chance (0-1) of each rarity on one roll on `floor_number`.
static func chances(floor_number: int) -> PackedFloat32Array:
	var row := percents(floor_number)
	var total := 0.0
	for value in row:
		total += value
	var result := PackedFloat32Array()
	for value in row:
		result.append(value / total if total > 0.0 else 0.0)
	return result


## One rarity (ItemData.Rarity) rolled with `rng` on `floor_number`'s odds, kept within [`lowest`,
## `highest`] (the range renormalised: E21c's chest tiers).
static func roll_rarity(floor_number: int, rng: RandomNumberGenerator, lowest := 0, highest := RARITY_COUNT - 1) -> int:
	var row := percents(floor_number)
	var total := 0.0
	for rarity in range(lowest, highest + 1):
		total += row[rarity]
	if total <= 0.0:
		return lowest
	var pick := rng.randf() * total
	for rarity in range(lowest, highest + 1):
		pick -= row[rarity]
		if pick < 0.0:
			return rarity
	return highest


## The chance (0-1) a floor boss drops a special weapon on `floor_number`.
static func boss_chance(floor_number: int) -> float:
	var rows: Array = PmcAi.dict(data().get("sources")).get("boss", [])
	for row: Variant in rows:
		var entry := PmcAi.dict(row)
		var floors: Array = PmcAi.pair(entry.get("floors"), [0, -1])
		if floor_number >= int(floors[0]) and floor_number <= int(floors[1]):
			return clampf(PmcAi.number(entry, "chance", 0.0), 0.0, 1.0)
	return clampf(PmcAi.number(PmcAi.dict(rows.back()), "chance", 0.0), 0.0, 1.0) if not rows.is_empty() else 0.0


## The chance (0-1) source `kind` ("challenge") holds a special weapon.
static func source_chance(kind: String) -> float:
	return clampf(PmcAi.number(PmcAi.dict(data().get("sources")), kind, 0.0), 0.0, 1.0)


## What's wrong with special_odds.json (empty when it's fine).
static func problems() -> Array[String]:
	return problems_of(data())


static func problems_of(table: Dictionary) -> Array[String]:
	var found: Array[String] = []
	if table.is_empty():
		return ["special_odds.json: missing or not a JSON object"]
	found.append_array(_band_problems(table.get("odds"), "odds", func(entry: Dictionary, label: String) -> Array[String]:
		var bad: Array[String] = []
		var values: Variant = entry.get("percent")
		if not values is Array or (values as Array).size() != RARITY_COUNT:
			return ["special_odds.json: %s needs 6 percentages (Common to Legendary)" % label]
		var total := 0.0
		for value: Variant in values:
			if not PmcAi.is_number(value) or float(value) <= 0.0:
				bad.append("special_odds.json: %s: every rarity must be possible (above 0)" % label)
				break
			total += float(value)
		if absf(total - 100.0) > 0.001:
			bad.append("special_odds.json: %s sums to %.3f%%, not 100%%" % [label, total])
		return bad))
	var sources := PmcAi.dict(table.get("sources"))
	found.append_array(_band_problems(sources.get("boss"), "sources.boss", func(entry: Dictionary, label: String) -> Array[String]:
		var chance := PmcAi.number(entry, "chance", -1.0)
		return [] as Array[String] if chance >= 0.0 and chance <= 1.0 else ["special_odds.json: %s: chance must be 0-1" % label] as Array[String]))
	for kind in SOURCES:
		var chance := PmcAi.number(sources, kind, -1.0)
		if chance < 0.0 or chance > 1.0:
			found.append("special_odds.json: sources.%s must be a chance 0-1" % kind)
	return found


## Rows of {"floors": [first, last], ...} covering floor 1 to the bottom in order, each checked by `check`.
static func _band_problems(rows: Variant, label: String, check: Callable) -> Array[String]:
	var found: Array[String] = []
	if not rows is Array or (rows as Array).is_empty():
		return ["special_odds.json: %s needs rows of floors" % label]
	var next := 1
	for row: Variant in rows:
		var entry := PmcAi.dict(row)
		var floors: Array = PmcAi.pair(entry.get("floors"), [0, -1])
		if int(floors[0]) != next or int(floors[1]) < int(floors[0]):
			found.append("special_odds.json: %s must cover the floors in order from 1 (at floor %d)" % [label, next])
		next = int(floors[1]) + 1
		found.append_array(check.call(entry, "%s floors %s" % [label, floors]))
	if next != FloorConfig.bottom() + 1:
		found.append("special_odds.json: %s must reach the bottom floor (%d)" % [label, FloorConfig.bottom()])
	return found
