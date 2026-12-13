class_name RelicRecords
extends RefCounted
## What the profile keeps of relics and synergies (DESIGN.md §6.10, §6.6; save version 27), in
## GameState.relics: {"codex": [synergy ids found, in the order found] (the Synergy Codex: a synergy is
## found the first time every need of it is held in a raid that counts), "trophies": [{"id": relic id,
## "floor": the floor it was extracted from, "time": unix time}] (relic trophies for the Collectors
## Shelf: relics themselves never reach the stash; on extraction each has relics.json trophy_chance of
## leaving a found-in-raid trophy as well as its roubles and Drip: RelicConversion)}.

static func blank() -> Dictionary:
	return {"codex": [], "trophies": []}


static func to_save() -> Dictionary:
	return GameState.relics.duplicate(true)


## The block back from a save (blank() for one from before version 27). Ids that no longer exist are
## kept: data being edited mustn't wipe a profile's finds (they're skipped where shown).
static func from_save(saved: Variant) -> Dictionary:
	var result := blank()
	if not saved is Dictionary:
		return result
	for id: Variant in saved.get("codex", []):
		if not str(id) in result.codex:
			result.codex.append(str(id))
	for entry: Variant in saved.get("trophies", []):
		if entry is Dictionary and str(entry.get("id", "")) != "":
			result.trophies.append({"id": str(entry.id), "floor": int(entry.get("floor", 0)), "time": float(entry.get("time", 0.0))})
	return result


## Marks synergy `id` found. True if it wasn't yet.
static func discover(id: String) -> bool:
	var codex: Array = GameState.relics.get("codex", [])
	if id in codex or not SynergyTable.has(id):
		return false
	codex.append(id)
	GameState.relics.codex = codex
	return true


static func is_found(id: String) -> bool:
	return id in GameState.relics.get("codex", [])


## Synergies found that still exist.
static func found_count() -> int:
	var count := 0
	for id: Variant in GameState.relics.get("codex", []):
		if SynergyTable.has(str(id)):
			count += 1
	return count


## A relic trophy of `id` from floor `floor_number`.
static func add_trophy(id: String, floor_number: int) -> void:
	var trophies: Array = GameState.relics.get("trophies", [])
	trophies.append({"id": id, "floor": floor_number, "time": Time.get_unix_time_from_system()})
	GameState.relics.trophies = trophies


## Every trophy, oldest first.
static func trophies() -> Array:
	return GameState.relics.get("trophies", [])


## Relic id -> how many trophies of it you have (relics that still exist).
static func trophy_counts() -> Dictionary:
	var result := {}
	for entry: Variant in trophies():
		var id := str(PmcAi.dict(entry).get("id", ""))
		if RelicTable.has(id):
			result[id] = int(result.get(id, 0)) + 1
	return result
