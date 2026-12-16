class_name CombatRooms
extends RefCounted
## Combat rooms' numbers (DESIGN.md §5.2; plan E22b): data/config/combat_rooms.json, read once. The slam
## as you walk in (its seconds, camera shake and sound), the spawn markers (how long they glow before the
## enemies appear, their size and colour, and how near you an enemy never appears), the cleared sound and
## banner, and the trials: the room challenge variants of a Combat room (timed, no reloading, ambush), their
## chance by floor and their rules. RoomFight runs them; FloorGenerator rolls a room's trial (trial_of()).
## problems() runs when the items load (ItemDB).

const PATH := "res://data/config/combat_rooms.json"
const TRIALS: Array[String] = ["timed", "no_reload", "ambush"]

static var _data := {}


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_data = parsed if parsed is Dictionary else {}
	return _data


## Reads the file again (tests that change it).
static func reload() -> void:
	_data = {}


static func slam() -> Dictionary:
	return PmcAi.dict(data().get("slam"))


static func markers() -> Dictionary:
	return PmcAi.dict(data().get("markers"))


static func cleared() -> Dictionary:
	return PmcAi.dict(data().get("cleared"))


## Seconds a spawn marker glows before its enemy appears.
static func marker_seconds() -> float:
	return PmcAi.number(markers(), "seconds", 0.8)


static func marker_color() -> Color:
	var parts: Array = markers().get("color", [1.0, 0.3, 0.2])
	return Color(float(parts[0]), float(parts[1]), float(parts[2])) if parts.size() == 3 else Color(1.0, 0.3, 0.2)


## The slam's or the cleared sound ("slam", "cleared"): its parts mixed into one clip (ChestLook.sound()).
static func sound(kind: String) -> AudioStreamWAV:
	var parts: Variant = PmcAi.dict(data().get(kind)).get("sound")
	return ChestLook.sound(parts if parts is Array else [])


# --- Trials -------------------------------------------------------------------------------------------

static func trials() -> Dictionary:
	return PmcAi.dict(data().get("trials"))


## Trial `kind`'s entry ({} for none).
static func trial(kind: String) -> Dictionary:
	return PmcAi.dict(PmcAi.dict(trials().get("kinds")).get(kind))


static func trial_name(kind: String) -> String:
	return str(trial(kind).get("name", kind.capitalize()))


## The chance a Combat room on `floor_number` is a trial: trials "chance" [floor 1, bottom floor], evenly between.
static func trial_chance(floor_number: int) -> float:
	var span := PmcAi.pair(trials().get("chance"), [0.0, 0.0])
	var share := clampf(float(floor_number - 1) / maxf(FloorConfig.bottom() - 1, 1), 0.0, 1.0)
	return lerpf(float(span[0]), float(span[1]), share)


## The trial kinds a room on `floor_number` can roll, {kind: weight} (from their floor on).
static func trial_weights(floor_number: int) -> Dictionary:
	var result := {}
	for kind in TRIALS:
		var entry := trial(kind)
		if not entry.is_empty() and floor_number >= int(entry.get("from", 1)) and PmcAi.number(entry, "weight", 0.0) > 0.0:
			result[kind] = PmcAi.number(entry, "weight", 0.0)
	return result


## The trial a Combat room gets from `rng` (its stream): "" (most rooms), "timed", "no_reload" or "ambush".
## Always takes two rolls, so the rooms after it roll the same whatever this one got.
static func roll_trial(rng: RandomNumberGenerator, floor_number: int) -> String:
	var hit := rng.randf() < trial_chance(floor_number)
	var pick := rng.randf()
	var weights := trial_weights(floor_number)
	if not hit or weights.is_empty():
		return ""
	var total := 0.0
	for kind: String in weights:
		total += float(weights[kind])
	var at := pick * total
	for kind: String in weights:
		at -= float(weights[kind])
		if at < 0.0:
			return kind
	return str(weights.keys().back())


## A timed trial's seconds for a room of `enemies` enemies: seconds [base, more per enemy].
static func timed_seconds(enemies: int) -> float:
	var span := PmcAi.pair(trial("timed").get("seconds"), [20, 6])
	return float(span[0]) + float(span[1]) * maxi(enemies, 0)


## What trial `kind` asks, shown as the doors slam ("" for none).
static func trial_rule(kind: String, seconds := 0.0) -> String:
	match kind:
		"timed":
			return "Clear the room in %s for a bonus reward" % clock(seconds)
		"no_reload":
			return "No reloading until the room is clear: a special weapon's pool is its magazine"
		"ambush":
			return "Two waves: a second comes when the first is dead"
	return ""


## Seconds as "0:34".
static func clock(seconds: float) -> String:
	var whole := maxi(ceili(seconds), 0)
	return "%d:%02d" % [whole / 60, whole % 60]


# --- The data check ----------------------------------------------------------------------------------------

static func problems() -> Array[String]:
	return problems_of(data())


## What's wrong with `table` (combat_rooms.json's contents).
static func problems_of(table: Dictionary) -> Array[String]:
	var found: Array[String] = []
	if table.is_empty():
		return ["combat_rooms.json: missing or not a JSON object"]
	var slam_entry := PmcAi.dict(table.get("slam"))
	if PmcAi.number(slam_entry, "seconds", -1.0) <= 0.0 or PmcAi.number(slam_entry, "seconds", -1.0) > 1.0:
		found.append("combat_rooms.json: slam seconds must be above 0, at most 1")
	if PmcAi.number(slam_entry, "shake", -1.0) < 0.0 or PmcAi.number(slam_entry, "shake", -1.0) > 1.0:
		found.append("combat_rooms.json: slam shake must be 0 to 1")
	var marks := PmcAi.dict(table.get("markers"))
	if PmcAi.number(marks, "seconds", -1.0) < 0.2 or PmcAi.number(marks, "seconds", -1.0) > 3.0:
		found.append("combat_rooms.json: markers seconds must be 0.2 to 3")
	if PmcAi.number(marks, "radius", -1.0) <= 0.0 or PmcAi.number(marks, "keep_away", -1.0) < 0.0:
		found.append("combat_rooms.json: markers need a radius above 0 and a keep_away of 0 or more")
	if PmcAi.number(marks, "spread", -1.0) < 0.0 or PmcAi.number(marks, "spread", -1.0) > 4.0 or PmcAi.number(marks, "spread_gap", -1.0) < 0.5:
		found.append("combat_rooms.json: markers spread must be 0 to 4 m (on a cell's clear cross) and spread_gap at least 0.5 m")
	var tint: Variant = marks.get("color")
	if not (tint is Array and tint.size() == 3 and tint.all(PmcAi.is_number)):
		found.append("combat_rooms.json: markers color must be [r, g, b]")
	if PmcAi.number(PmcAi.dict(table.get("cleared")), "banner_seconds", -1.0) <= 0.0:
		found.append("combat_rooms.json: cleared needs banner_seconds above 0")
	for kind: String in ["slam", "cleared"]:
		var parts: Variant = PmcAi.dict(table.get(kind)).get("sound")
		if not (parts is Array) or (parts as Array).is_empty():
			found.append("combat_rooms.json: %s needs a sound (a list of parts)" % kind)
			continue
		for part: Variant in parts:
			if not (part is Dictionary) or not str(PmcAi.dict(part).get("wave", "")) in SpecialSounds.WAVES or PmcAi.number(PmcAi.dict(part), "length", 0.0) <= 0.0:
				found.append("combat_rooms.json: %s's sound parts need a wave (%s) and a length" % [kind, ", ".join(SpecialSounds.WAVES)])
				break
	var trial_table := PmcAi.dict(table.get("trials"))
	var chance := PmcAi.pair(trial_table.get("chance"), [-1, -1])
	if float(chance[0]) < 0.0 or float(chance[1]) < 0.0 or float(chance[0]) > 1.0 or float(chance[1]) > 1.0:
		found.append("combat_rooms.json: trials chance must be [floor 1, bottom floor], each 0 to 1")
	var kinds := PmcAi.dict(trial_table.get("kinds"))
	for kind: Variant in kinds:
		if not str(kind) in TRIALS:
			found.append("combat_rooms.json: unknown trial %s (%s)" % [kind, ", ".join(TRIALS)])
	for kind in TRIALS:
		var entry := PmcAi.dict(kinds.get(kind))
		if entry.is_empty():
			found.append("combat_rooms.json: trials needs %s" % kind)
			continue
		if PmcAi.number(entry, "weight", -1.0) < 0.0 or int(entry.get("from", 0)) < 1 or int(entry.get("from", 0)) > FloorConfig.bottom() or str(entry.get("name", "")) == "":
			found.append("combat_rooms.json: trial %s needs a name, a weight of 0 or more and a from floor 1 to %d" % [kind, FloorConfig.bottom()])
	var timed := PmcAi.dict(kinds.get("timed"))
	var seconds := PmcAi.pair(timed.get("seconds"), [-1, -1])
	if float(seconds[0]) <= 0.0 or float(seconds[1]) < 0.0 or PmcAi.number(timed, "warn", -1.0) < 0.0:
		found.append("combat_rooms.json: the timed trial needs seconds [base above 0, per enemy 0 or more] and warn 0 or more")
	if PmcAi.number(PmcAi.dict(kinds.get("ambush")), "gap", -1.0) < 0.0:
		found.append("combat_rooms.json: the ambush needs a gap of 0 or more seconds")
	return found
