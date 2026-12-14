class_name LootRooms
extends RefCounted
## Loot rooms and chest tiers (DESIGN.md §5.6; plan E21c): data/config/loot_rooms.json, read once. A loot
## room is the Treasure room type (the pack's "Treasure/Loot Room"): count() of them a floor, never next to
## the Start room (FloorGenerator places them), each with a valuables chest against a wall (a LootBox:
## FloorLoot's "valuables" spot) and a center chest on a lit pedestal in its middle (CenterChest) holding
## exactly one special weapon or relic.
##
## Everything here is seeded by (seed, floor, room), on streams of its own, so the layout and the other
## rolls never move: room_roll() gives a room its chest tier (the floor's odds row) and its twist (one roll:
## pick one of two, a mimic, a cursed chest), center() the center item: its kind (a relic relic_share of
## the time), its rarity (the tier's range of the floor's shared odds, SpecialOdds, renormalised; a Gilded
## chest's small Legendary chance; a mimic's and a cursed chest's tier_up tiers higher) and then the item,
## among that rarity's, an item that makes a synergy with what you hold weighing synergy_weight times more
## (held_of(): the Relic bar and the guns in your weapon slots). Each of those three on its own stream, so
## what you hold never moves the kind or the rarity. problems() runs when the items load (ItemDB).

const PATH := "res://data/config/loot_rooms.json"
const STYLES: Array[String] = ["planks", "rivets", "reinforced", "latch", "gilded", "vault"]
const LOCKS: Array[String] = ["", "key", "boss"]
const TWISTS: Array[String] = ["pick_two", "mimic", "cursed"]
const KINDS: Array[String] = ["weapon", "relic"]

static var _data := {}


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_data = parsed if parsed is Dictionary else {}
	return _data


## Reads the file again (tests that change it).
static func reload() -> void:
	_data = {}


# --- Rooms and tiers ----------------------------------------------------------------------------------

## How many loot rooms floor `floor_number` has: [min, max] (x, y).
static func count_range(floor_number: int) -> Vector2i:
	var rows: Array = data().get("rooms", [])
	for row: Variant in rows:
		var entry := PmcAi.dict(row)
		var floors: Array = PmcAi.pair(entry.get("floors"), [0, -1])
		if floor_number >= int(floors[0]) and floor_number <= int(floors[1]):
			var count: Array = PmcAi.pair(entry.get("count"), [1, 1])
			return Vector2i(int(count[0]), int(count[1]))
	return Vector2i(1, 1)


## The tiers, lowest first.
static func tiers() -> Array:
	return data().get("tiers", [])


## Tier `id`'s entry ({} if there's none).
static func tier(id: String) -> Dictionary:
	for entry: Variant in tiers():
		if str(PmcAi.dict(entry).get("id", "")) == id:
			return entry
	return {}


## Tier `id`'s place (0 the lowest; -1 if there's none).
static func tier_index(id: String) -> int:
	var list := tiers()
	for i in list.size():
		if str(PmcAi.dict(list[i]).get("id", "")) == id:
			return i
	return -1


static func tier_ids() -> Array[String]:
	var result: Array[String] = []
	for entry: Variant in tiers():
		result.append(str(PmcAi.dict(entry).get("id", "")))
	return result


static func tier_name(id: String) -> String:
	return str(tier(id).get("name", id.capitalize()))


## The chance (percent) of each tier on `floor_number`, in the tiers' order (the last row past the bottom).
static func tier_percents(floor_number: int) -> PackedFloat32Array:
	var rows: Array = data().get("odds", [])
	var found: Dictionary = {}
	for row: Variant in rows:
		if int(PmcAi.dict(row).get("floor", 0)) == floor_number:
			found = row
	if found.is_empty() and not rows.is_empty():
		found = PmcAi.dict(rows.back() if floor_number > 1 else rows.front())
	var result := PackedFloat32Array()
	for value: Variant in found.get("percent", []):
		result.append(float(value))
	return result


## A tier rolled with `rng` on `floor_number`'s odds.
static func roll_tier(floor_number: int, rng: RandomNumberGenerator) -> String:
	var row := tier_percents(floor_number)
	var ids := tier_ids()
	var total := 0.0
	for value in row:
		total += value
	var pick := rng.randf() * total
	for i in mini(row.size(), ids.size()):
		pick -= row[i]
		if pick < 0.0:
			return ids[i]
	return ids.back() if not ids.is_empty() else ""


## The twist's entry ({} if there's none).
static func twist(id: String) -> Dictionary:
	return PmcAi.dict(PmcAi.dict(data().get("twists")).get(id))


## True if twist `id` can happen on `floor_number` with a `tier_id` chest.
static func twist_allowed(id: String, floor_number: int, tier_id: String) -> bool:
	var entry := twist(id)
	return not entry.is_empty() and floor_number >= int(entry.get("from", 1)) and tier_id in entry.get("tiers", [])


## A loot room's twist, from one roll `roll` (0-1): each twist owns its chance's share of it in turn (pick
## one of two, mimic, cursed), and does nothing where it isn't allowed, so each comes up its chance of the
## rooms it's allowed in.
static func twist_of(roll: float, floor_number: int, tier_id: String) -> String:
	var from := 0.0
	for id in TWISTS:
		var chance := PmcAi.number(twist(id), "chance", 0.0)
		if roll >= from and roll < from + chance:
			return id if twist_allowed(id, floor_number, tier_id) else ""
		from += chance
	return ""


## Room `room_id` of `plan`'s chest tier and twist ({"tier", "twist"}), on the room's own stream.
static func room_roll(plan: FloorPlan, room_id: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = plan.seed_of(["loot_room", room_id])
	var tier_id := roll_tier(plan.floor_number, rng)
	return {"tier": tier_id, "twist": twist_of(rng.randf(), plan.floor_number, tier_id)}


## The tier a `twist` chest's item rolls as: tier_up tiers higher for a mimic or a cursed chest (at most the
## highest), else `tier_id`.
static func item_tier(tier_id: String, twist_id: String) -> String:
	var index := tier_index(tier_id)
	if twist_id in ["mimic", "cursed"] and index >= 0:
		index = mini(index + int(twist(twist_id).get("tier_up", 1)), tiers().size() - 1)
		return tier_ids()[index]
	return tier_id


## Tier `id`'s center range: [lowest, highest] rarities and its Legendary chance (x, y, z).
static func center_range(id: String) -> Vector3:
	var entry := tier(id)
	return Vector3(FloorLoot.rarity_index(entry.get("lowest"), 0), FloorLoot.rarity_index(entry.get("highest"), 5), PmcAi.number(entry, "legendary", 0.0))


# --- The center item ----------------------------------------------------------------------------------

static func relic_share() -> float:
	return clampf(PmcAi.number(PmcAi.dict(data().get("center")), "relic_share", 0.5), 0.0, 1.0)


static func synergy_weight() -> float:
	return maxf(PmcAi.number(PmcAi.dict(data().get("center")), "synergy_weight", 1.0), 1.0)


## What you hold for the synergy weighting: {"guns": the guns in your weapon slots (ItemData), "relics":
## the Relic bar's ids} (empty for nobody).
static func held_of(player: Player) -> Dictionary:
	var guns: Array[ItemData] = []
	var relics: Array[String] = []
	if player and player.inventory:
		for slot in ["primary", "secondary", "pistol"]:
			var gun: ItemInstance = player.inventory.equipment.get(slot)
			if gun and gun.data.weapon:
				guns.append(gun.data)
	if player and player.relics:
		relics.assign(player.relics.ids)
	return {"guns": guns, "relics": relics}


## The synergies gun `data` would make with `held` (held_of()): every need met once it's in a weapon slot,
## and not all met without it.
static func synergies_with_gun(data: ItemData, held: Dictionary) -> Array[String]:
	var guns: Array[ItemData] = []
	guns.assign(held.get("guns", []))
	var relics: Array[String] = []
	relics.assign(held.get("relics", []))
	var more := guns.duplicate()
	more.append(data)
	return _made(SynergyTable.of_gun(data), guns, relics, more, relics)


## The synergies relic `id` would make with `held` once it's in the Relic bar.
static func synergies_with_relic(id: String, held: Dictionary) -> Array[String]:
	var guns: Array[ItemData] = []
	guns.assign(held.get("guns", []))
	var relics: Array[String] = []
	relics.assign(held.get("relics", []))
	var more := relics.duplicate()
	more.append(id)
	return _made(SynergyTable.of_relic(id), guns, relics, guns, more)


static func _made(ids: Array[String], guns: Array[ItemData], relics: Array[String], more_guns: Array[ItemData], more_relics: Array[String]) -> Array[String]:
	var result: Array[String] = []
	for id in ids:
		var needs: Array = SynergyTable.get_synergy(id).get("parsed", [])
		var with := needs.all(func(need: Dictionary) -> bool: return SynergyTable.met(need, more_guns, more_relics))
		var without := needs.all(func(need: Dictionary) -> bool: return SynergyTable.met(need, guns, relics))
		if with and not without:
			result.append(id)
	return result


## The synergies center item `kind` ("weapon" or "relic") `id` would make with `held`.
static func synergies_with(kind: String, id: String, held: Dictionary) -> Array[String]:
	if kind == "relic":
		return synergies_with_relic(id, held)
	return synergies_with_gun(ItemDB.get_item(id), held) if ItemDB.has_item(id) else [] as Array[String]


## A center chest's item ({"kind", "id", "rarity", "tier"}: the tier it rolled as), in room `room_id` of
## `plan` (its `index`th pedestal), for `held` (held_of()). `tier_id`: the room's tier; `twist_id`: its twist
## (a pick-one-of-two room's first pedestal is a special weapon, its second a relic). Its kind, rarity and
## item each come from a stream of their own, so `held` only ever moves which item of the rarity it is.
static func center(plan: FloorPlan, room_id: int, index: int, tier_id: String, twist_id: String, held := {}) -> Dictionary:
	var base := plan.seed_of(["center", room_id, index])
	var kind_rng := RandomNumberGenerator.new()
	kind_rng.seed = hash([base, "kind"])
	var kind := "relic" if kind_rng.randf() < relic_share() else "weapon"
	if twist_id == "pick_two":
		kind = "weapon" if index % 2 == 0 else "relic"
	var rolled_tier := item_tier(tier_id, twist_id)
	var rarity_rng := RandomNumberGenerator.new()
	rarity_rng.seed = hash([base, "rarity"])
	var rarity := roll_rarity(plan.floor_number, rolled_tier, rarity_rng)
	var pick_rng := RandomNumberGenerator.new()
	pick_rng.seed = hash([base, "pick"])
	return {"kind": kind, "id": pick(kind, rarity, pick_rng, held), "rarity": rarity, "tier": rolled_tier}


## A rarity for a `tier_id` chest on `floor_number`: its Legendary chance first, then its range of the
## floor's shared odds (renormalised: SpecialOdds.roll_rarity()).
static func roll_rarity(floor_number: int, tier_id: String, rng: RandomNumberGenerator) -> int:
	var span := center_range(tier_id)
	var legendary := rng.randf() < span.z
	var rarity := SpecialOdds.roll_rarity(floor_number, rng, int(span.x), int(span.y))
	return ItemData.Rarity.LEGENDARY if legendary else rarity


## One `kind` item of `rarity` (the nearest rarity with any if there are none), picked with `rng`: an item
## that makes a synergy with `held` weighs synergy_weight() times more. "" if there are none at all.
static func pick(kind: String, rarity: int, rng: RandomNumberGenerator, held := {}) -> String:
	var pool := candidates(kind, rarity)
	if pool.is_empty():
		return ""
	var weights := PackedFloat32Array()
	var total := 0.0
	for id in pool:
		var weight := synergy_weight() if not held.is_empty() and not synergies_with(kind, id, held).is_empty() else 1.0
		weights.append(weight)
		total += weight
	var roll := rng.randf() * total
	for i in pool.size():
		roll -= weights[i]
		if roll < 0.0:
			return pool[i]
	return pool.back()


## The `kind` items of `rarity` a center chest can hold, by id (the nearest rarity below, then above, with
## any if none: data being edited).
static func candidates(kind: String, rarity: int) -> Array[String]:
	var result: Array[String] = []
	for step in 6:
		for candidate in [rarity - step, rarity + step]:
			if candidate < 0 or candidate > 5 or not result.is_empty():
				continue
			if kind == "relic":
				for relic in RelicTable.of_rarity(candidate):
					result.append(str(relic.id))
			else:
				for gun in SpecialWeapons.of_rarity(candidate):
					result.append(gun.id)
		if not result.is_empty():
			break
	return result


# --- Locks ---------------------------------------------------------------------------------------------

## Tier `id`'s lock: "" (F opens it), "key" (a floor key, a lockpick or shooting the lock off) or "boss"
## (the floor's boss dead).
static func lock_of(id: String) -> String:
	return str(tier(id).get("lock", ""))


## The damage tier `id`'s lock takes before it breaks when shot.
static func lock_health(id: String) -> float:
	return PmcAi.number(tier(id), "lock_health", 150.0)


static func locks() -> Dictionary:
	return PmcAi.dict(data().get("locks"))


## The lockpick's item id.
static func lockpick_id() -> String:
	return str(locks().get("lockpick", "lockpick"))


## The chance shooting a lock off wrecks the item inside.
static func destroy_chance() -> float:
	return clampf(PmcAi.number(locks(), "destroy", 0.3), 0.0, 1.0)


## Seconds the beam stands at full height after the item pops out.
static func beam_seconds() -> float:
	return PmcAi.number(locks(), "beam_seconds", 2.5)


## A lock sound's parts (locks.sounds: "unlock", "break", "wreck", "curse"; [] for none).
static func lock_sound(id: String) -> Array:
	var parts: Variant = PmcAi.dict(locks().get("sounds")).get(id)
	return parts if parts is Array else []


## The lit pedestal under a center chest (pedestal: colours, light, height, float).
static func pedestal() -> Dictionary:
	return PmcAi.dict(data().get("pedestal"))


## The floor key a key-locked chest on `floor_number` takes (one use): the tier's key, or on a floor whose
## tier has none (the Customs Yard's) the first deeper tier's (locks.keyless "next": the Foundry office key).
static func floor_key(floor_number: int) -> String:
	var own := str(FloorConfig.tier_of(floor_number).get("key", ""))
	if own != "" or str(locks().get("keyless", "next")) != "next":
		return own
	return FloorLoot.next_key(floor_number)


## Whether shooting room `room_id`'s center chest `index` open wrecks its item (seeded: the same every time).
static func shot_destroys(plan: FloorPlan, room_id: int, index: int) -> bool:
	var rng := RandomNumberGenerator.new()
	rng.seed = plan.seed_of(["center_lock", room_id, index])
	return rng.randf() < destroy_chance()


## The cursed chest's elite wave on `floor_number`: {"size", "guards", "health"}.
static func cursed_wave(floor_number: int) -> Dictionary:
	var wave := PmcAi.dict(twist("cursed").get("wave"))
	var size_rule: Array = PmcAi.pair(wave.get("size"), [3, 0.25])
	var size := maxi(int(float(size_rule[0]) + float(size_rule[1]) * (floor_number - 1)), 1)
	var guards := mini(roundi(size * clampf(PmcAi.number(wave, "guard_share", 1.0), 0.0, 1.0)), size)
	return {"size": size, "guards": guards, "health": PmcAi.number(wave, "health", 1.0)}


# --- Text ------------------------------------------------------------------------------------------------

## "Rare-Ultra Rare", "Epic (10% Legendary)", "Legendary".
static func range_text(id: String) -> String:
	var span := center_range(id)
	var text: String = Palette.RARITY_NAMES[int(span.x)] if int(span.x) == int(span.y) else "%s-%s" % [Palette.RARITY_NAMES[int(span.x)], Palette.RARITY_NAMES[int(span.y)]]
	if span.z > 0.0:
		text += " (%d%% Legendary)" % roundi(span.z * 100.0)
	return text


## A twist's name for the overlay and the HUD.
static func twist_name(id: String) -> String:
	return {"pick_two": "pick one of two", "mimic": "mimic", "cursed": "cursed"}.get(id, "")


## A center item's name ("Splitter AR", "Hot Lead").
static func item_name(kind: String, id: String) -> String:
	if kind == "relic":
		return RelicTable.name_of(id)
	return ItemDB.get_item(id).display_name if ItemDB.has_item(id) else id


# --- The data check ----------------------------------------------------------------------------------------

static func problems() -> Array[String]:
	return problems_of(data())


## What's wrong with `table` (loot_rooms.json's contents).
static func problems_of(table: Dictionary) -> Array[String]:
	var found: Array[String] = []
	if table.is_empty():
		return ["loot_rooms.json: missing or not a JSON object"]
	var next := 1
	for row: Variant in table.get("rooms", []):
		var entry := PmcAi.dict(row)
		var floors: Array = PmcAi.pair(entry.get("floors"), [0, -1])
		var count: Array = PmcAi.pair(entry.get("count"), [-1, -2])
		if int(floors[0]) != next or int(floors[1]) < int(floors[0]):
			found.append("loot_rooms.json: rooms must cover the floors in order from 1 (at floor %d)" % next)
		if int(count[0]) < 1 or int(count[1]) < int(count[0]) or int(count[1]) > 4:
			found.append("loot_rooms.json: rooms floors %s: count must be [min, max], 1 to 4" % [floors])
		next = int(floors[1]) + 1
	if next != FloorConfig.bottom() + 1:
		found.append("loot_rooms.json: rooms must reach the bottom floor (%d)" % FloorConfig.bottom())
	var list: Array = table.get("tiers", [])
	var ids: Array[String] = []
	var last_low := -1
	var last_from := 0
	for entry_value: Variant in list:
		var entry := PmcAi.dict(entry_value)
		var id := str(entry.get("id", ""))
		ids.append(id)
		var low := FloorLoot.rarity_index(entry.get("lowest"), -1)
		var high := FloorLoot.rarity_index(entry.get("highest"), -1)
		if id == "" or low < 0 or high < low:
			found.append("loot_rooms.json: tier %s needs an id and a range lowest-highest of rarities" % id)
		if low < last_low or int(entry.get("common_from", 0)) < last_from:
			found.append("loot_rooms.json: tier %s: tiers go lowest first (range and common_from)" % id)
		last_low = low
		last_from = int(entry.get("common_from", 0))
		var legendary := PmcAi.number(entry, "legendary", 0.0)
		if legendary < 0.0 or legendary > 0.5:
			found.append("loot_rooms.json: tier %s: legendary must be a small chance (0-0.5)" % id)
		if not str(entry.get("lock", "")) in LOCKS:
			found.append("loot_rooms.json: tier %s: lock must be empty, key or boss" % id)
		if str(entry.get("lock", "")) == "key" and PmcAi.number(entry, "lock_health", 0.0) <= 0.0:
			found.append("loot_rooms.json: tier %s: a key lock needs a lock_health above 0" % id)
		var look := PmcAi.dict(entry.get("look"))
		if not str(look.get("style", "")) in STYLES or not look.get("size") is Array or (look.get("size") as Array).size() != 3:
			found.append("loot_rooms.json: tier %s: look needs a style (%s) and a size [x, y, z]" % [id, ", ".join(STYLES)])
		for key in ["body", "trim", "glow"]:
			if not Color.html_is_valid(str(look.get(key, ""))):
				found.append("loot_rooms.json: tier %s: look.%s must be a colour #rrggbb" % [id, key])
		var open := PmcAi.dict(look.get("open"))
		if PmcAi.number(open, "seconds", 0.0) <= 0.0 or PmcAi.number(open, "angle", 0.0) <= 0.0:
			found.append("loot_rooms.json: tier %s: look.open needs seconds and an angle above 0" % id)
		var sound: Variant = entry.get("sound")
		if not sound is Array or (sound as Array).is_empty() or (sound as Array).any(func(part: Variant) -> bool:
				return not str(PmcAi.dict(part).get("wave", "")) in SpecialSounds.WAVES):
			found.append("loot_rooms.json: tier %s: sound needs parts with a wave (%s)" % [id, ", ".join(SpecialSounds.WAVES)])
	if ids.size() != 6:
		found.append("loot_rooms.json: there must be six chest tiers (%d)" % ids.size())
	var looks := {}
	for entry_value: Variant in list:
		var look := PmcAi.dict(PmcAi.dict(entry_value).get("look"))
		var key := "%s/%s/%s" % [look.get("style", ""), look.get("body", ""), look.get("trim", "")]
		if looks.has(key):
			found.append("loot_rooms.json: two tiers look the same (%s)" % key)
		looks[key] = true
	var rows: Array = table.get("odds", [])
	var by_floor := {}
	for row: Variant in rows:
		var entry := PmcAi.dict(row)
		var values: Array = entry.get("percent", []) if entry.get("percent") is Array else []
		var floor_number := int(entry.get("floor", 0))
		by_floor[floor_number] = values
		var total := 0.0
		for value: Variant in values:
			total += float(value) if PmcAi.is_number(value) else 0.0
		if values.size() != ids.size() or values.any(func(value: Variant) -> bool: return not PmcAi.is_number(value) or float(value) <= 0.0):
			found.append("loot_rooms.json: odds floor %d needs a percentage above 0 for every tier" % floor_number)
		elif absf(total - 100.0) > 0.001:
			found.append("loot_rooms.json: odds floor %d sums to %.3f%%, not 100%%" % [floor_number, total])
	for floor_number in range(1, FloorConfig.bottom() + 1):
		if not by_floor.has(floor_number):
			found.append("loot_rooms.json: odds has no row for floor %d" % floor_number)
	if found.is_empty():  # Each tier is common from its floor on, and much rarer (under half as likely) before it.
		for i in list.size():
			var from := int(PmcAi.dict(list[i]).get("common_from", 1))
			var at := float(by_floor.get(from, [])[i]) if by_floor.has(from) else 0.0
			if at < 5.0:
				found.append("loot_rooms.json: tier %s is not common (5%% or more) on its floor %d" % [ids[i], from])
			for earlier in range(1, from):
				if float(by_floor[earlier][i]) >= at * 0.5:
					found.append("loot_rooms.json: tier %s is not much rarer on floor %d than on its floor %d" % [ids[i], earlier, from])
	var center := PmcAi.dict(table.get("center"))
	if PmcAi.number(center, "relic_share", -1.0) < 0.0 or PmcAi.number(center, "relic_share", -1.0) > 1.0:
		found.append("loot_rooms.json: center.relic_share must be a chance 0-1")
	if PmcAi.number(center, "synergy_weight", 0.0) < 1.0 or PmcAi.number(center, "synergy_weight", 0.0) > 4.0:
		found.append("loot_rooms.json: center.synergy_weight must be 1-4 (a slight preference)")
	var lock_rules := PmcAi.dict(table.get("locks"))
	if not ItemDB.has_item(str(lock_rules.get("lockpick", ""))) or not Keys.is_key(ItemDB.get_item(str(lock_rules.get("lockpick", "")))):
		found.append("loot_rooms.json: locks.lockpick must be a key item")
	if not str(lock_rules.get("keyless", "")) in ["next", "none"]:
		found.append("loot_rooms.json: locks.keyless must be next or none")
	if PmcAi.number(lock_rules, "destroy", -1.0) < 0.0 or PmcAi.number(lock_rules, "destroy", -1.0) > 1.0:
		found.append("loot_rooms.json: locks.destroy must be a chance 0-1")
	for sound_id in ["unlock", "break", "wreck", "curse"]:
		var parts: Variant = PmcAi.dict(lock_rules.get("sounds")).get(sound_id)
		if not parts is Array or (parts as Array).is_empty() or (parts as Array).any(func(part: Variant) -> bool:
				return not str(PmcAi.dict(part).get("wave", "")) in SpecialSounds.WAVES):
			found.append("loot_rooms.json: locks.sounds.%s needs parts with a wave" % sound_id)
	var stand := PmcAi.dict(table.get("pedestal"))
	for key in ["color", "top", "light"]:
		if not Color.html_is_valid(str(stand.get(key, ""))):
			found.append("loot_rooms.json: pedestal.%s must be a colour #rrggbb" % key)
	if PmcAi.number(stand, "height", 0.0) <= 0.0 or PmcAi.number(stand, "float", 0.0) <= 0.0:
		found.append("loot_rooms.json: pedestal needs a height and a float above 0")
	var twists := PmcAi.dict(table.get("twists"))
	var chances := 0.0
	for id in TWISTS:
		var entry := PmcAi.dict(twists.get(id))
		var chance := PmcAi.number(entry, "chance", -1.0)
		chances += maxf(chance, 0.0)
		if chance < 0.0 or chance > 1.0 or int(entry.get("from", 0)) < 1:
			found.append("loot_rooms.json: twists.%s needs a chance 0-1 and a first floor (from)" % id)
		if not entry.get("tiers") is Array or (entry.get("tiers") as Array).any(func(t: Variant) -> bool: return not str(t) in ids):
			found.append("loot_rooms.json: twists.%s.tiers must be chest tiers" % id)
	if chances > 1.0:
		found.append("loot_rooms.json: the twists' chances add up to more than 1")
	if int(PmcAi.dict(twists.get("mimic")).get("from", 0)) < 4:
		found.append("loot_rooms.json: mimics come from floor 4")
	var mimic := PmcAi.dict(twists.get("mimic"))
	if not ResourceLoader.exists(str(mimic.get("profile", ""))):
		found.append("loot_rooms.json: twists.mimic.profile must be a bot profile")
	var mimic_gun := ItemDB.get_item(str(mimic.get("gun", ""))) if ItemDB.has_item(str(mimic.get("gun", ""))) else null
	if mimic_gun == null or mimic_gun.weapon == null or SpecialWeapons.is_special(mimic_gun) or not ItemDB.has_item(str(mimic.get("ammo", ""))) \
			or not ItemDB.has_item(str(mimic.get("melee", ""))) or int(mimic.get("rounds", 0)) < 1:
		found.append("loot_rooms.json: twists.mimic needs an ordinary gun, its ammo, rounds and a melee weapon")
	var wave := PmcAi.dict(PmcAi.dict(twists.get("cursed")).get("wave"))
	var size: Array = PmcAi.pair(wave.get("size"), [0, -1])
	if float(size[0]) < 1.0 or float(size[1]) < 0.0 or PmcAi.number(wave, "health", 0.0) < 1.0:
		found.append("loot_rooms.json: twists.cursed.wave needs size [enemies on floor 1, more per floor] and health (1 or more)")
	return found
