class_name FloorLoot
extends RefCounted
## Loot by depth on a generated floor (DESIGN.md §5.3, §6.2): data/config/floor_loot.json, read once.
## Every container and loose spot on a floor rolls its own table with rules() (LootTable "rules") in place
## of the map's multipliers: the floor tier's multiplier on Rare-and-above rolls (1-2 ×1.0 up to 11-12
## ×3.0) and its own rarity row (keeping Epic and Legendary scarce up top), the room type's multipliers
## and minimum (Treasure at least Rare, Locked at least Ultra Rare, a Secret room's small Legendary
## chance on any floor), and the theme's favoured item groups (Customs barter goods and ammo, Foundry
## hardware and tools, and so on). The special markers' containers (Supply crates by depth, a loot room's
## valuables chest, the Challenge reward chest), a Locked room's guaranteed extra (a figure, valuable or stim, half
## the time), the boss's key drop and the floor events (an airdrop, a weapon cache that opens mid-floor,
## from floor 3) are seeded from (seed, floor) here too, so the builder and the balance table agree:
## spots() lists every loot spot of a plan, expected() what one gives on average, roll_spot() what it
## gives this run. problems() checks the file when the items load.

const PATH := "res://data/config/floor_loot.json"
const CONTAINERS := "res://data/loot_tables/containers/%s.tres"
const EVENT_CONTAINERS := {"airdrop": "res://data/loot_tables/containers/airdrop_crate.tres",
	"cache": "res://data/loot_tables/containers/weapon_cache.tres"}
const EXTRA_KINDS: Array[String] = ["figure", "valuable", "stim"]
## Room types a floor event can happen in.
const EVENT_ROOMS: Array[String] = ["combat", "loot"]

static var _data := {}
static var _tables := {}


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_data = parsed if parsed is Dictionary else {}
	return _data


static func reload() -> void:
	_data = {}
	_tables.clear()


## The rarity (ItemData.Rarity) a name in the file is ("rare"), `fallback` if it isn't one.
static func rarity_index(rarity_name: Variant, fallback := 0) -> int:
	var index := ItemData.RARITY_IDS.find(str(rarity_name))
	return index if index >= 0 else fallback


## The depth row of `floor_number`'s tier: {"floors", "multiplier", "rarity"}.
static func depth(floor_number: int) -> Dictionary:
	for row: Variant in data().get("depth", []):
		var floors: Array = PmcAi.pair(PmcAi.dict(row).get("floors"), [0, -1])
		if floor_number >= int(floors[0]) and floor_number <= int(floors[1]):
			return row
	return {}


## The tier's multiplier on Rare-and-above rolls on `floor_number` (1 off the table).
static func multiplier(floor_number: int) -> float:
	return PmcAi.number(depth(floor_number), "multiplier", 1.0)


## The rarity multipliers the floor's depth puts on every roll: the tier's rarity row, times its
## multiplier from from_rarity up.
static func depth_multipliers(floor_number: int) -> PackedFloat32Array:
	var row := depth(floor_number)
	var result := _floats(row.get("rarity", []))
	var from := rarity_index(data().get("from_rarity", "rare"), ItemData.Rarity.RARE)
	for rarity in LootTable.RARITY_COUNT:
		if rarity >= from:
			result[rarity] *= PmcAi.number(row, "multiplier", 1.0)
	return result


## A room type's entry in "rooms": {"multipliers", "min", "legendary"}.
static func room(type: String) -> Dictionary:
	return PmcAi.dict(PmcAi.dict(data().get("rooms")).get(type))


## The item groups `theme`'s floors favour (LootTable rules "bias"), rarities as numbers.
static func theme_bias(theme: String) -> Array:
	var result := []
	for entry: Variant in PmcAi.dict(data().get("themes")).get(theme, []):
		var row: Dictionary = PmcAi.dict(entry).duplicate()
		row["from"] = rarity_index(row.get("from", "common"))
		result.append(row)
	return result


## The rules a roll in a `type` room on `floor_number` (of `theme`) takes (LootTable "rules"): "boost"
## (the depth's and the room's multipliers), "min", "legendary", "bias", "fallback" and "room" (its type, for the
## figure chance: FigureTable.container_chance()).
static func rules(floor_number: int, theme: String, type: String) -> Dictionary:
	var entry := room(type)
	var result := {"boost": LootTable.combine_boosts(depth_multipliers(floor_number), _floats(entry.get("multipliers", []))),
		"bias": theme_bias(theme), "room": type}
	if entry.has("min"):
		result["min"] = rarity_index(entry.get("min"))
	if PmcAi.number(entry, "legendary", 0.0) > 0.0:
		result["legendary"] = PmcAi.number(entry, "legendary", 0.0)
	var fallback := table(str(data().get("fallback", "")))
	if fallback:
		result["fallback"] = fallback
	return result


## One more item in a Supply crate every supply_extra_every floors (floor 4: +1, floor 12: +3).
static func supply_extra(floor_number: int) -> int:
	var every := int(data().get("supply_extra_every", 0))
	return floor_number / every if every > 0 else 0


static func table(path: String) -> LootTable:
	if path == "" or not ResourceLoader.exists(path):
		return null
	if not _tables.has(path):
		_tables[path] = load(path)
	return _tables[path] as LootTable


static func container(path: String) -> LootContainer:
	if path == "" or not ResourceLoader.exists(path):
		return null
	if not _tables.has(path):
		_tables[path] = load(path)
	return _tables[path] as LootContainer


static func container_path(id: String) -> String:
	return CONTAINERS % id


# --- Spots -------------------------------------------------------------------------------------------

## The loot spot marker `marker_name` (the `index`th of its kind in the template) becomes in `room` of
## `plan`, or {} if it isn't one there: {"kind": container, loose, supply, valuables or reward, "container"
## (a LootContainer path, "" for loose), "seed", "rules", "sealed" (the reward chest, until the
## challenge is beaten)}. A Locked room's first container carries its guaranteed extra ("add"). A loot
## room's (Treasure room's) Chest marker is its valuables chest (containers.valuables: valuables and junk,
## the room's multipliers without its Rare minimum: DESIGN.md §5.6); its special weapon or relic is the
## center chest's (CenterChest, LootRooms), outside these spots. The Challenge reward chest rolls a special
## weapon too ("special": {floor, chance}; roll_special(), DESIGN.md §6.9), on its own stream.
static func spot(plan: FloorPlan, room_entry: Dictionary, marker_name: String, index: int) -> Dictionary:
	var type := str(room_entry.type)
	var id := int(room_entry.id)
	var kind := RoomTemplate.marker_kind(marker_name)
	var spot_rules := rules(plan.floor_number, plan.theme, type)
	var containers := PmcAi.dict(data().get("containers"))
	match kind:
		"Container":
			if type == "locked" and index == 0:
				var extra := locked_extra(plan, id)
				if extra != "":
					spot_rules["add"] = [extra]
			return {"kind": "container", "container": RoomTemplate.container_path(marker_name), "seed": plan.seed_of(["container", id, index]),
				"rules": spot_rules, "sealed": false}
		"Loose":
			return {"kind": "loose", "container": "", "seed": plan.seed_of(["loose", id, index]), "rules": spot_rules, "sealed": false}
		"Supply":
			var supply: Array = containers.get("supply", [])
			if type == "supply" and not supply.is_empty():
				spot_rules["extra_items"] = supply_extra(plan.floor_number)
				return {"kind": "supply", "container": container_path(str(supply[index % supply.size()])), "seed": plan.seed_of(["supply", id, index]),
					"rules": spot_rules, "sealed": false}
		"Chest":
			if type == "treasure":  # A loot room's valuables chest: valuables and junk of any rarity (no room minimum).
				spot_rules.erase("min")
				return {"kind": "valuables", "container": container_path(str(containers.get("valuables", "valuables_chest"))), "seed": plan.seed_of(["chest", id]),
					"rules": spot_rules, "sealed": false}
			if type == "challenge":
				spot_rules["special"] = {"floor": plan.floor_number, "chance": SpecialOdds.source_chance("challenge")}
				return {"kind": "reward", "container": container_path(str(containers.get("reward", "weapon_box"))), "seed": plan.seed_of(["reward", id]),
					"rules": spot_rules, "sealed": true}
	return {}


## Every loot spot of `plan`, room by room in the order FloorBuilder places them (spot() with "room" and
## "type" added), and the floor events' crates (events()).
static func spots(plan: FloorPlan) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for room_entry in plan.rooms:
		var template := RoomLibrary.entry_of(str(room_entry.template))
		var count := {}
		for marker_name: String in template.get("marker_names", PackedStringArray()):
			var kind := RoomTemplate.marker_kind(marker_name)
			var index := int(count.get(kind, 0))
			count[kind] = index + 1
			var found := spot(plan, room_entry, marker_name, index)
			if not found.is_empty():
				found["room"] = room_entry.id
				found["type"] = room_entry.type
				result.append(found)
	for event in events(plan):
		var event_rules := rules(plan.floor_number, plan.theme, str(plan.rooms[event.room].type))
		result.append({"kind": event.kind, "container": event.container, "seed": event.seed, "rules": event_rules, "sealed": true,
			"room": event.room, "type": plan.rooms[event.room].type})
	return result


## What a container rolls with `rules` (FloorLoot rules: their "boost", and "add": items it always holds,
## first), as LootBox fills it (before its figure roll).
static func roll_container(box: LootContainer, rng: RandomNumberGenerator, spot_rules: Dictionary) -> Array[ItemInstance]:
	var result: Array[ItemInstance] = []
	for id: Variant in spot_rules.get("add", []):
		var added := ItemInstance.create(str(id))
		if added:
			result.append(added)
	if box and box.loot_table:
		result.append_array(box.loot_table.roll_items(rng, null, spot_rules.get("boost", PackedFloat32Array()), [], spot_rules))
	return result


## The special weapon a chest's `rules` give (their "special": {floor, chance}; the Challenge reward), or null: its chance, then SpecialWeapons.roll() on the floor's
## odds, on a stream of its own from `rng`'s seed (it doesn't move `rng`, so what else the chest holds is
## as before). Not counted in expected(): special weapons have their own odds (SpecialOdds), outside
## DESIGN.md §5.6's table.
static func roll_special(rng: RandomNumberGenerator, spot_rules: Dictionary) -> ItemInstance:
	var special := PmcAi.dict(spot_rules.get("special"))
	if special.is_empty():
		return null
	var stream := RandomNumberGenerator.new()
	stream.seed = hash([rng.seed, "special"])
	if stream.randf() >= PmcAi.number(special, "chance", 0.0):
		return null
	var id := SpecialWeapons.roll(int(special.get("floor", 1)), stream)
	return ItemInstance.create(id) if id != "" else null


## The relic a chest's special drop is instead of a special weapon (DESIGN.md §6.10: the Challenge reward
## chest's), or "": the drop happens as roll_special() decides (its chance, on its stream), then on a stream
## of its own relics.json drops relic_share of them are a relic, RelicTable.roll() on the floor's odds.
## roll_special() is then not used: the chest holds the relic (beside it) or the weapon, never both.
static func roll_relic(rng: RandomNumberGenerator, spot_rules: Dictionary) -> String:
	var special := PmcAi.dict(spot_rules.get("special"))
	if special.is_empty():
		return ""
	var drop := RandomNumberGenerator.new()
	drop.seed = hash([rng.seed, "special"])
	if drop.randf() >= PmcAi.number(special, "chance", 0.0):
		return ""
	var stream := RandomNumberGenerator.new()
	stream.seed = hash([rng.seed, "relic"])
	if stream.randf() >= RelicTable.relic_share():
		return ""
	return RelicTable.roll(int(special.get("floor", 1)), stream)


## What a loose spot rolls with `rules`, as LootPickup does (a spawn roll first, always there on a floor).
static func roll_loose(loose: LootTable, rng: RandomNumberGenerator, spot_rules: Dictionary, spawn_chance := 1.0) -> Array[ItemInstance]:
	if rng.randf() >= spawn_chance or loose == null:
		return []
	return loose.roll_items(rng, null, spot_rules.get("boost", PackedFloat32Array()), [], spot_rules).slice(0, 1)


## What `spot` (spots()) gives this run: the items, seeded as the floor's LootBox or LootPickup rolls them.
static func roll_spot(spot_entry: Dictionary) -> Array[ItemInstance]:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(spot_entry.seed)
	if spot_entry.kind == "loose":
		return roll_loose(LootPickup.LOOSE, rng, spot_entry.rules)
	var items := roll_container(container(str(spot_entry.container)), rng, spot_entry.rules)
	if roll_relic(rng, spot_entry.rules) != "":
		return items  # Its special drop is a relic (relic_of_spot()), beside the chest.
	var special := roll_special(rng, spot_entry.rules)
	if special:
		items.append(special)
	return items


## The relic `spot` (spots()) drops beside its chest this run ("" for none: DESIGN.md §6.10).
static func relic_of_spot(spot_entry: Dictionary) -> String:
	if spot_entry.kind == "loose":
		return ""
	var rng := RandomNumberGenerator.new()
	rng.seed = int(spot_entry.seed)
	return roll_relic(rng, spot_entry.rules)


## How many items of each rarity `spot` gives on average (figures and lottery tickets left out: they
## have their own odds, DESIGN.md §6.6, §6.8); an event's crate counts whole (events() decided it).
static func expected(spot_entry: Dictionary) -> PackedFloat32Array:
	var result := PackedFloat32Array([0, 0, 0, 0, 0, 0])
	var spot_rules: Dictionary = spot_entry.rules
	var boost: PackedFloat32Array = spot_rules.get("boost", PackedFloat32Array())
	var loot: LootTable = LootPickup.LOOSE
	var count := 1.0
	if spot_entry.kind != "loose":
		var box := container(str(spot_entry.container))
		loot = box.loot_table if box else null
		count = (loot.item_count.x + loot.item_count.y) / 2.0 + maxi(int(spot_rules.get("extra_items", 0)), 0) if loot else 0.0
		for id: Variant in spot_rules.get("add", []):
			var added := ItemDB.get_item(str(id)) if ItemDB.has_item(str(id)) else null
			if added and added.category != ItemData.Category.FIGURE:
				result[added.rarity] += 1.0
	if loot == null:
		return result
	var chances := loot.chances(null, boost, spot_rules)
	for rarity in LootTable.RARITY_COUNT:
		result[rarity] += chances[rarity] * count
	return result


# --- Locked rooms, the boss's key, events --------------------------------------------------------------

## A Locked room's guaranteed extra (in its first container): a figure, a valuable or a stim, chance
## locked_extra.chance, seeded by (seed, floor, room); "" for none. The valuable and stim roll with the
## room's rules (at least Ultra Rare, the floor's multiplier).
static func locked_extra(plan: FloorPlan, room_id: int) -> String:
	var rule := PmcAi.dict(data().get("locked_extra"))
	var rng := RandomNumberGenerator.new()
	rng.seed = plan.seed_of(["locked_extra", room_id])
	if rng.randf() >= PmcAi.number(rule, "chance", 0.0):
		return ""
	var kind := _weighted(rng, PmcAi.dict(rule.get("kinds")))
	if kind == "figure":
		var figures := FigureTable.table(str(FigureTable.source("container").get("table", "")))
		var figure := figures.roll_item(rng) if figures else null
		return figure.id if figure else ""
	var from := table(str(PmcAi.dict(PmcAi.dict(data().get("containers")).get("locked_extras")).get(kind, "")))
	if from == null:
		return ""
	var room_rules := rules(plan.floor_number, plan.theme, "locked")
	var picked := from.roll_item(rng, null, room_rules.boost, [], room_rules)
	return picked.id if picked else ""


## The keys the floor's boss carries (seeded by (seed, floor)): its own tier's key at boss_keys.own, the
## next tier's that has one at boss_keys.next.
static func boss_keys(plan: FloorPlan) -> Array[String]:
	var chances := PmcAi.dict(data().get("boss_keys"))
	var rng := RandomNumberGenerator.new()
	rng.seed = plan.seed_of(["boss_keys"])
	var result: Array[String] = []
	var own := str(plan.tier.get("key", ""))
	if rng.randf() < PmcAi.number(chances, "own", 0.0) and ItemDB.has_item(own):
		result.append(own)
	var next := next_key(plan.floor_number)
	if rng.randf() < PmcAi.number(chances, "next", 0.0) and ItemDB.has_item(next):
		result.append(next)
	return result


## The key of the first tier below `floor_number`'s that has one ("" from the last).
static func next_key(floor_number: int) -> String:
	var tier := FloorConfig.tier_of(floor_number)
	var last := int(PmcAi.pair(tier.get("floors"), [floor_number, floor_number])[1])
	for floor_below in range(last + 1, FloorConfig.bottom() + 1):
		var key := str(FloorConfig.tier_of(floor_below).get("key", ""))
		if key != "":
			return key
	return ""


## The floor's events (seeded by (seed, floor)), from events.from down: an airdrop and a weapon cache,
## each at its chance, in a Combat or Loot room two or more doors from Start (not the same room), going
## off at a time in the window: [{"kind", "room", "time", "seed", "container"}].
static func events(plan: FloorPlan) -> Array[Dictionary]:
	var rule := PmcAi.dict(data().get("events"))
	var result: Array[Dictionary] = []
	if plan.floor_number < int(rule.get("from", 999)):
		return result
	var rng := RandomNumberGenerator.new()
	rng.seed = plan.seed_of(["events"])
	var window: Array = PmcAi.pair(rule.get("window"), [60, 300])
	var used: Array[int] = []
	for kind: String in ["airdrop", "cache"]:
		var happens := rng.randf() < PmcAi.number(rule, kind, 0.0)
		var options: Array[int] = []
		for room_entry in plan.rooms:
			if str(room_entry.type) in EVENT_ROOMS and int(room_entry.distance) >= 2 and not int(room_entry.id) in used:
				options.append(int(room_entry.id))
		var pick := rng.randi_range(0, maxi(options.size() - 1, 0))
		var time := rng.randf_range(float(window[0]), float(window[1]))
		if not happens or options.is_empty():
			continue
		used.append(options[pick])
		result.append({"kind": kind, "room": options[pick], "time": time, "seed": plan.seed_of(["event", kind]),
			"container": EVENT_CONTAINERS[kind]})
	return result


static func _weighted(rng: RandomNumberGenerator, weights: Dictionary) -> String:
	var total := 0.0
	for key: Variant in weights:
		total += maxf(float(weights[key]), 0.0)
	var roll := rng.randf() * total
	var keys := weights.keys()
	keys.sort()
	for key: Variant in keys:
		roll -= maxf(float(weights[key]), 0.0)
		if roll < 0.0:
			return str(key)
	return str(keys.back()) if not keys.is_empty() else ""


static func _floats(values: Variant) -> PackedFloat32Array:
	var result := PackedFloat32Array([1, 1, 1, 1, 1, 1])
	if values is Array:
		for rarity in mini((values as Array).size(), LootTable.RARITY_COUNT):
			result[rarity] = float(values[rarity])
	return result


# --- Checks ------------------------------------------------------------------------------------------

static func problems() -> Array[String]:
	return problems_of(data())


## What's wrong with `table` (floor_loot.json's contents).
static func problems_of(table_data: Dictionary) -> Array[String]:
	var found: Array[String] = []
	if table_data.is_empty():
		return ["floor_loot.json: missing or not a JSON object"]
	if rarity_index(table_data.get("from_rarity", ""), -1) < 0:
		found.append("floor_loot.json: from_rarity is not a rarity")
	var next := 1
	for row: Variant in table_data.get("depth", []):
		var entry := PmcAi.dict(row)
		var floors: Array = PmcAi.pair(entry.get("floors"), [0, -1])
		if int(floors[0]) != next or int(floors[1]) < int(floors[0]):
			found.append("floor_loot.json: depth must cover the floors in order from 1 (at floor %d)" % next)
		next = int(floors[1]) + 1
		if PmcAi.number(entry, "multiplier", 0.0) < 1.0:
			found.append("floor_loot.json: depth floors %s: the multiplier must be 1 or more" % [floors])
		found.append_array(_multiplier_problems(entry.get("rarity", []), "depth floors %s rarity" % [floors]))
	if next != FloorConfig.bottom() + 1:
		found.append("floor_loot.json: depth must reach the bottom floor (%d)" % FloorConfig.bottom())
	var rooms := PmcAi.dict(table_data.get("rooms"))
	for type in FloorConfig.ROOM_TYPES:
		if not rooms.has(type):
			found.append("floor_loot.json: rooms has no %s" % type)
	for type: String in rooms:
		var entry := PmcAi.dict(rooms[type])
		if not type in FloorConfig.ROOM_TYPES:
			found.append("floor_loot.json: rooms: %s is not a room type" % type)
		if entry.has("min") and rarity_index(entry.get("min"), -1) < 0:
			found.append("floor_loot.json: rooms %s: min is not a rarity" % type)
		if PmcAi.number(entry, "legendary", 0.0) < 0.0 or PmcAi.number(entry, "legendary", 0.0) > 0.2:
			found.append("floor_loot.json: rooms %s: legendary must be a small chance (0-0.2)" % type)
		if entry.has("multipliers"):
			found.append_array(_multiplier_problems(entry.get("multipliers"), "rooms %s multipliers" % type))
	if rarity_index(PmcAi.dict(rooms.get("treasure")).get("min"), -1) < ItemData.Rarity.RARE:
		found.append("floor_loot.json: a Treasure room must roll at least Rare")
	if rarity_index(PmcAi.dict(rooms.get("locked")).get("min"), -1) < ItemData.Rarity.ULTRA_RARE:
		found.append("floor_loot.json: a Locked room must roll at least Ultra Rare")
	if PmcAi.number(PmcAi.dict(rooms.get("secret")), "legendary", 0.0) <= 0.0:
		found.append("floor_loot.json: a Secret room needs its small Legendary chance")
	if not table_data.get("fallback", "") is String or load_table(str(table_data.get("fallback", ""))) == null:
		found.append("floor_loot.json: fallback is not a loot table")
	var containers := PmcAi.dict(table_data.get("containers"))
	var ids: Array = (containers.get("supply", []) as Array).duplicate() if containers.get("supply") is Array else []
	if ids.is_empty():
		found.append("floor_loot.json: containers.supply needs the Supply crates")
	ids.append_array([containers.get("valuables", ""), containers.get("reward", "")])
	for id: Variant in ids:
		if not ResourceLoader.exists(CONTAINERS % str(id)):
			found.append("floor_loot.json: containers: no container type %s" % id)
	for kind in ["valuable", "stim"]:
		var path := str(PmcAi.dict(containers.get("locked_extras")).get(kind, ""))
		if load_table(path) == null:
			found.append("floor_loot.json: containers.locked_extras.%s is not a loot table" % kind)
	var extra := PmcAi.dict(table_data.get("locked_extra"))
	if PmcAi.number(extra, "chance", -1.0) < 0.0 or PmcAi.number(extra, "chance", -1.0) > 1.0:
		found.append("floor_loot.json: locked_extra.chance must be 0-1")
	for kind: String in PmcAi.dict(extra.get("kinds")):
		if not kind in EXTRA_KINDS:
			found.append("floor_loot.json: locked_extra.kinds: %s is not figure, valuable or stim" % kind)
	if int(table_data.get("supply_extra_every", 0)) < 1:
		found.append("floor_loot.json: supply_extra_every must be 1 or more")
	var themes := PmcAi.dict(table_data.get("themes"))
	for theme: String in PmcAi.dict(FloorConfig.data().get("themes")):
		if not themes.has(theme) or not themes[theme] is Array or (themes[theme] as Array).is_empty():
			found.append("floor_loot.json: themes has no item groups for %s" % theme)
	for theme: String in themes:
		for entry: Variant in themes[theme] if themes[theme] is Array else []:
			var row := PmcAi.dict(entry)
			if PmcAi.number(row, "weight", 0.0) <= 1.0:
				found.append("floor_loot.json: themes %s: an entry's weight must favour its items (above 1)" % theme)
			if row.has("from") and rarity_index(row.get("from"), -1) < 0:
				found.append("floor_loot.json: themes %s: from is not a rarity" % theme)
			if not _matches_any(row):
				found.append("floor_loot.json: themes %s: an entry matches no item" % theme)
	var keys := PmcAi.dict(table_data.get("boss_keys"))
	for key in ["own", "next"]:
		if PmcAi.number(keys, key, -1.0) < 0.0 or PmcAi.number(keys, key, -1.0) > 1.0:
			found.append("floor_loot.json: boss_keys.%s must be a chance 0-1" % key)
	for tier: Variant in FloorConfig.data().get("tiers", []):
		var key := str(PmcAi.dict(tier).get("key", ""))
		if key != "" and (not ItemDB.has_item(key) or not Keys.is_key(ItemDB.get_item(key)) or Keys.max_uses(ItemDB.get_item(key)) < 1):
			found.append("floors.json: tier key %s is not a key with uses" % key)
	var events := PmcAi.dict(table_data.get("events"))
	var window: Array = PmcAi.pair(events.get("window"), [0, -1])
	if int(events.get("from", 0)) < 1 or float(window[0]) < 0.0 or float(window[1]) < float(window[0]):
		found.append("floor_loot.json: events needs from (a floor) and a window [from, to] in seconds")
	for kind in ["airdrop", "cache"]:
		if PmcAi.number(events, kind, -1.0) < 0.0 or PmcAi.number(events, kind, -1.0) > 1.0:
			found.append("floor_loot.json: events.%s must be a chance 0-1" % kind)
	var challenge := PmcAi.dict(table_data.get("challenge"))
	if int(challenge.get("waves", 0)) < 1 or PmcAi.number(challenge, "health", 0.0) < 1.0:
		found.append("floor_loot.json: challenge needs waves (1 or more) and health (1 or more: harder than the floor)")
	var size: Array = PmcAi.pair(challenge.get("size"), [0, 0])
	if float(size[0]) < 1.0 or float(size[1]) < 0.0:
		found.append("floor_loot.json: challenge.size must be [enemies on floor 1, more per floor]")
	return found


static func load_table(path: String) -> LootTable:
	return load(path) as LootTable if path != "" and ResourceLoader.exists(path) else null


static func _multiplier_problems(values: Variant, label: String) -> Array[String]:
	if not values is Array or (values as Array).size() != LootTable.RARITY_COUNT:
		return ["floor_loot.json: %s needs 6 numbers (Common to Legendary)" % label]
	for value: Variant in values:
		if not (value is float or value is int) or float(value) < 0.0:
			return ["floor_loot.json: %s must be numbers 0 or more" % label]
	return []


static func _matches_any(row: Dictionary) -> bool:
	for each in ItemDB.all_items():
		if LootTable.bias_weight(each, [row.merged({"from": 0}, true)]) > 1.0:
			return true
	return false
