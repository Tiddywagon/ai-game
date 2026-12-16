class_name RoomRewards
extends RefCounted
## Room-clear rewards (Isaac style: DESIGN.md §5.6; plan E22b): data/config/room_rewards.json, read once.
## A Combat room cleared has a chance (by floor) of one reward at its centre: a small or big health pickup,
## ammo for the gun in hand (a canister with a special weapon), the floor's key with one use, roubles, a
## scratch ticket or a small chest (Wooden or Iron, 1-2 items of its tier's rarities). roll() decides it
## from the room's seed, the same every time and whatever else happens on the floor; a trial beaten
## (CombatRooms) always drops it and adds a chest. The items are made when it drops (RoomFight): the
## ammo for what you hold then, the rest from seeds of their own. problems() runs when the items load (ItemDB).

const PATH := "res://data/config/room_rewards.json"
const KINDS: Array[String] = ["health_small", "health_big", "ammo", "key", "roubles", "ticket", "chest"]
const CHEST_TIERS: Array[String] = ["wooden", "iron"]
const TICKETS := "res://data/loot_tables/lottery_tickets.tres"

static var _data := {}


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_data = parsed if parsed is Dictionary else {}
	return _data


## Reads the file again (tests that change it).
static func reload() -> void:
	_data = {}


## How far down `floor_number` is, 0 on floor 1 to 1 on the bottom floor.
static func depth_share(floor_number: int) -> float:
	return clampf(float(floor_number - 1) / maxf(FloorConfig.bottom() - 1, 1), 0.0, 1.0)


## The chance a cleared Combat room on `floor_number` drops a reward.
static func chance(floor_number: int) -> float:
	var span := PmcAi.pair(data().get("chance"), [0.0, 0.0])
	return lerpf(float(span[0]), float(span[1]), depth_share(floor_number))


## The kinds' weights on `floor_number`: {kind: weight}, in KINDS order.
static func weights(floor_number: int) -> Dictionary:
	var kinds := PmcAi.dict(data().get("kinds"))
	var result := {}
	for kind in KINDS:
		var entry := PmcAi.dict(kinds.get(kind))
		result[kind] = lerpf(PmcAi.number(entry, "first", 0.0), PmcAi.number(entry, "last", 0.0), depth_share(floor_number))
	return result


## The share of each kind among the rewards on `floor_number` (weights() over their sum).
static func shares(floor_number: int) -> Dictionary:
	var found := weights(floor_number)
	var total := 0.0
	for kind: String in found:
		total += float(found[kind])
	for kind: String in found:
		found[kind] = float(found[kind]) / maxf(total, 0.0001)
	return found


## The share of Iron chests among the small chests on `floor_number`.
static func iron_share(floor_number: int) -> float:
	var span := PmcAi.pair(PmcAi.dict(data().get("chest")).get("iron"), [0.0, 0.0])
	return lerpf(float(span[0]), float(span[1]), depth_share(floor_number))


## A health pickup's HP ("health_small", "health_big").
static func health_hp(kind: String) -> float:
	return PmcAi.number(PmcAi.dict(data().get("health")), kind, 0.0)


static func trial_bonus() -> Dictionary:
	return PmcAi.dict(data().get("trial_bonus"))


## Room `room_id`'s reward on `plan`'s floor: {"kind" ("" for none), "roubles" (the amount, were it
## roubles), "chest" (wooden or iron, were it a chest), "items" (how many in it), "bonus" (a trial beaten:
## the bonus chest's tier, else "")}. `beaten`: a trial was beaten in it (the kind always drops). Every roll
## is taken whatever comes up, from the room's own stream, so the reward is the same each time.
static func roll(plan: FloorPlan, room_id: int, beaten := false) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = plan.seed_of(["room_reward", room_id])
	var floor_number := plan.floor_number
	var drop := rng.randf() < chance(floor_number)
	var kind := _weighted(rng, weights(floor_number))
	var money := PmcAi.dict(data().get("roubles"))
	var spread := PmcAi.pair(money.get("spread"), [1.0, 1.0])
	var roubles := roundi((PmcAi.number(money, "base", 1000.0) + PmcAi.number(money, "per_floor", 0.0) * (floor_number - 1))
		* rng.randf_range(float(spread[0]), float(spread[1])) / 100.0) * 100
	var tier := "iron" if rng.randf() < iron_share(floor_number) else "wooden"
	var count_span := PmcAi.pair(PmcAi.dict(data().get("chest")).get("items"), [1, 2])
	var items := rng.randi_range(int(count_span[0]), int(count_span[1]))
	if beaten and PmcAi.number(trial_bonus(), "chance", 1.0) >= 1.0:
		drop = true
	return {"kind": kind if drop else "", "roubles": roubles, "chest": tier, "items": items,
		"bonus": str(trial_bonus().get("chest", "")) if beaten else ""}


## The items small chest `index` (0: the reward's own, 1: a trial's bonus chest) of room `room_id` holds:
## `count` items of loose loot with the floor's rules for a Combat room, kept to `tier`'s rarities
## (loot_rooms.json tiers' lowest and highest), each marked from_chest. Seeded by the room and the chest.
static func chest_items(plan: FloorPlan, room_id: int, tier: String, count: int, index := 0) -> Array[ItemInstance]:
	var rng := RandomNumberGenerator.new()
	rng.seed = plan.seed_of(["reward_chest", room_id, index])
	var rules := chest_rules(plan.floor_number, plan.theme, tier)
	var result: Array[ItemInstance] = []
	for i in count:
		for item in LootPickup.LOOSE.roll_items(rng, null, rules.get("boost", PackedFloat32Array()), [], rules).slice(0, 1):
			item.from_chest = true  # Out of a chest: a Gold Tooth's bonus (DESIGN.md §6.10).
			result.append(item)
	return result


## The rules a small chest of `tier` rolls with: the floor's for a Combat room, no rarity under its
## tier's lowest and none over its highest (×0 from there up).
static func chest_rules(floor_number: int, theme: String, tier: String) -> Dictionary:
	var rules := FloorLoot.rules(floor_number, theme, "combat")
	var entry := LootRooms.tier(tier)
	var low := FloorLoot.rarity_index(entry.get("lowest"), 0)
	var high := FloorLoot.rarity_index(entry.get("highest"), LootTable.RARITY_COUNT - 1)
	var cap := PackedFloat32Array()
	for rarity in LootTable.RARITY_COUNT:
		cap.append(1.0 if rarity <= high else 0.0)
	rules["boost"] = LootTable.combine_boosts(rules.get("boost", PackedFloat32Array()), cap)
	rules["min"] = low
	return rules


## Room `room_id`'s scratch ticket: one off the lottery table with the floor's rules, seeded by the room.
static func ticket(plan: FloorPlan, room_id: int) -> ItemInstance:
	var table := FloorLoot.table(TICKETS)
	if table == null:
		return null
	var rng := RandomNumberGenerator.new()
	rng.seed = plan.seed_of(["reward_ticket", room_id])
	var rules := FloorLoot.rules(plan.floor_number, plan.theme, "combat")
	var rolled := table.roll_items(rng, null, rules.get("boost", PackedFloat32Array()), [], rules)
	return rolled[0] if not rolled.is_empty() else null


## The floor's key with one use left (LootRooms.floor_key(): the tier's, or on a keyless floor the next
## tier's), or null.
static func key(floor_number: int) -> ItemInstance:
	var id := LootRooms.floor_key(floor_number)
	var item := ItemInstance.create(id) if id != "" and ItemDB.has_item(id) else null
	if item:
		item.charges = 1
	return item


## The ammo reward for `player` now: {"item": rounds of what's loaded in the gun in hand (its commonest
## round if none), magazines × its magazine, at most a stack} or {"canister": true} with a special weapon
## in hand; with nothing in hand, the first gun in a weapon slot; {} with no gun at all.
static func ammo_for(player: Player) -> Dictionary:
	if player == null or player.inventory == null:
		return {}
	var gun := player.weapon_in_hand()
	if gun == null or gun.data.weapon == null:
		var slot := player.inventory.weapon_slot()
		gun = player.inventory.equipment[slot] if slot != "" else null
	if gun == null or gun.data.weapon == null:
		return {}
	if SpecialWeapons.is_special(gun.data):
		return {"canister": true}
	var id := gun.loaded_ammo if gun.loaded_ammo != "" else LootTable.ammo_for(gun.data.weapon.caliber)
	if id == "" or not ItemDB.has_item(id):
		return {}
	var rounds := ceili(gun.data.weapon.magazine_size * PmcAi.number(PmcAi.dict(data().get("ammo")), "magazines", 1.0))
	var item := ItemInstance.create(id, clampi(rounds, 1, ItemDB.get_item(id).max_stack))
	return {"item": item} if item else {}


static func _weighted(rng: RandomNumberGenerator, weights_in: Dictionary) -> String:
	var total := 0.0
	for kind: String in weights_in:
		total += maxf(float(weights_in[kind]), 0.0)
	var at := rng.randf() * total
	for kind: String in weights_in:
		at -= maxf(float(weights_in[kind]), 0.0)
		if at < 0.0:
			return kind
	return KINDS[0]


# --- The data check ----------------------------------------------------------------------------------------

static func problems() -> Array[String]:
	return problems_of(data())


## What's wrong with `table` (room_rewards.json's contents).
static func problems_of(table: Dictionary) -> Array[String]:
	var found: Array[String] = []
	if table.is_empty():
		return ["room_rewards.json: missing or not a JSON object"]
	var chance_span := PmcAi.pair(table.get("chance"), [-1, -1])
	if float(chance_span[0]) < 0.0 or float(chance_span[1]) > 1.0 or float(chance_span[1]) < float(chance_span[0]):
		found.append("room_rewards.json: chance must be [floor 1, bottom floor], 0 to 1, not falling with depth")
	var kinds := PmcAi.dict(table.get("kinds"))
	for kind: Variant in kinds:
		if not str(kind) in KINDS:
			found.append("room_rewards.json: unknown kind %s (%s)" % [kind, ", ".join(KINDS)])
	var sum_first := 0.0
	var sum_last := 0.0
	for kind in KINDS:
		var entry := PmcAi.dict(kinds.get(kind))
		if PmcAi.number(entry, "first", -1.0) < 0.0 or PmcAi.number(entry, "last", -1.0) < 0.0:
			found.append("room_rewards.json: kinds needs %s with first and last weights of 0 or more" % kind)
		sum_first += PmcAi.number(entry, "first", 0.0)
		sum_last += PmcAi.number(entry, "last", 0.0)
	if sum_first <= 0.0 or sum_last <= 0.0:
		found.append("room_rewards.json: the kinds' weights must add up above 0 on every floor")
	var health := PmcAi.dict(table.get("health"))
	if PmcAi.number(health, "health_small", 0.0) <= 0.0 or PmcAi.number(health, "health_big", 0.0) <= PmcAi.number(health, "health_small", 0.0):
		found.append("room_rewards.json: health needs health_small above 0 and health_big above it")
	if PmcAi.number(PmcAi.dict(table.get("ammo")), "magazines", 0.0) <= 0.0:
		found.append("room_rewards.json: ammo needs magazines above 0")
	var money := PmcAi.dict(table.get("roubles"))
	var spread := PmcAi.pair(money.get("spread"), [-1, -1])
	if PmcAi.number(money, "base", 0.0) <= 0.0 or PmcAi.number(money, "per_floor", -1.0) < 0.0 or float(spread[0]) <= 0.0 or float(spread[1]) < float(spread[0]):
		found.append("room_rewards.json: roubles needs a base above 0, per_floor 0 or more and a spread [low, high] above 0")
	var chest := PmcAi.dict(table.get("chest"))
	var iron := PmcAi.pair(chest.get("iron"), [-1, -1])
	var count := PmcAi.pair(chest.get("items"), [0, -1])
	if float(iron[0]) < 0.0 or float(iron[1]) > 1.0 or int(count[0]) < 1 or int(count[1]) < int(count[0]) or int(count[1]) > 4:
		found.append("room_rewards.json: chest needs iron [floor 1, bottom floor] 0 to 1 and items [min, max], 1 to 4")
	for tier in CHEST_TIERS:
		if LootRooms.tier(tier).is_empty():
			found.append("room_rewards.json: the small chest's tier %s isn't in loot_rooms.json" % tier)
		elif FloorLoot.rarity_index(LootRooms.tier(tier).get("highest"), 9) >= ItemData.Rarity.ULTRA_RARE:
			found.append("room_rewards.json: a small chest (%s) must stay under Ultra Rare (DESIGN.md §5.6's table leaves it out)" % tier)
	var bonus := trial_bonus_of(table)
	if PmcAi.number(bonus, "chance", -1.0) < 0.0 or PmcAi.number(bonus, "chance", -1.0) > 1.0 or not str(bonus.get("chest", "")) in CHEST_TIERS:
		found.append("room_rewards.json: trial_bonus needs a chance 0 to 1 and a chest (%s)" % ", ".join(CHEST_TIERS))
	if not ResourceLoader.exists(TICKETS):
		found.append("room_rewards.json: the ticket table %s is missing" % TICKETS)
	return found


static func trial_bonus_of(table: Dictionary) -> Dictionary:
	return PmcAi.dict(table.get("trial_bonus"))
