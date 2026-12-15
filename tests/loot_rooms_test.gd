extends "res://tests/test_base.gd"
## E21c (docs/plan/E21_special_weapons_relics_loot_rooms.md; DESIGN.md §5.6): loot rooms and chest tiers.
## loot_rooms.json and its check (broken copies); the loot rooms a floor (1 on floors 1-2, 1-2 on 3-6, 2-3
## on 7-12) and their places (never next to Start) over many seeds; the tier odds of each floor; the twists'
## chances and floors; the center chest's rarity ranges, its weapon-or-relic split and the synergy weighting
## (it only moves which item, never the kind or the rarity); the Challenge reward and the bosses' drops
## pinned as they were before; the valuables chest; DESIGN.md's Legendary table meeting its targets. On a
## built floor: each loot room's chests where the plan says, holding what LootRooms rolls; the F10 lines,
## the map icon and the Extraction Compass; the locks (the floor key, one use; the lockpick, tried first;
## the lock shot off, by your rounds only, a real one through Projectiles too, and the seeded chance it
## wrecks the item); the Black Vault and the floor's boss; pick one of two (the other goes; the synergy
## labels and the Relic bar's hover highlight); the mimic (springs, drops the item when it dies); the cursed
## chest (a tier up, the elite wave); every special weapon out of a chest marked from_chest.

const ROOMS := "res://scripts/floors/loot_rooms.gd"
const GENERATOR := "res://scripts/floors/floor_generator.gd"
const LOOT := "res://scripts/floors/floor_loot.gd"
const CHEST := "res://scripts/world/center_chest.gd"
const TIERS := ["wooden", "iron", "steel", "military", "gilded", "black_vault"]
## ItemData.Rarity and Category values (no class names here: the autoloads don't exist yet when it compiles).
const RARE := 2
const ULTRA_RARE := 3
const EPIC := 4
const LEGENDARY := 5
const FIGURE := 16
## Seeds laid out per floor for the counts and places.
const PLAN_SEEDS := 24
## floor_loot_test.gd's targets for DESIGN.md's Legendary table (Legendary items per 100 floors).
const TARGETS := {"1-4": [0.0, 1.0], "5-8": [2.0, 10.0], "9-12": [20.0, 60.0]}
## Pinned before E21c (tests/floor_loot_test.gd's ways of rolling them): the Challenge reward chest's items
## and relic, floors [1, 4, 7, 10, 12] × seeds [11, 222, 3333], and the boss's special weapon and relic,
## floors [1, 6, 12] × seeds [5, 77, 901, 4242]. Loot rooms change neither.
const PINNED_REWARD := [
	[1, 11, ["ammo_762x51_m80", "salewa", "ammo_9x19_ap", "ammo_45_ap", "sawn_off_double"], ""],
	[1, 222, ["military_hdd", "ammo_9x19_pbp", "angled_foregrip", "muzzle_762x39_suppressor", "headset_comtac"], "knee_pads"],
	[1, 3333, ["tempest_stock_adjust", "halcyon_b5", "muzzle_556_brake", "gold_bar", "ar_stock_precision", "static_lmg"], ""],
	[4, 11, ["armor_6b23", "ak_74n", "muzzle_762x39_suppressor", "ammo_762x39_bp", "bitcoin", "fuel_conditioner"], "bandolier"],
	[4, 222, ["ir_laser", "tempest_stock_adjust", "ssd_drive", "epoxy_resin", "ar_stock_precision", "venom_carbine"], ""],
	[4, 3333, ["muzzle_9mm_suppressor", "ammo_12ga_ap20", "muzzle_762_brake", "pinewood_cabin_key", "wasp_mag_41", "ophthalmoscope", "piercer_dmr"], ""],
	[7, 11, ["combat_scope_3x", "tempest_drum_20", "angled_foregrip", "brigand_mag_35", "sawn_off_double"], ""],
	[7, 222, ["huntsman_chassis", "ammo_45_ap", "three_btg", "armor_korund", "foundry_office_key", "ammo_9x19_pbp", "lightning_rod"], ""],
	[7, 3333, ["surv12", "warden_stock_tactical", "sat_phone", "muzzle_556_brake", "ammo_762x51_m61", "military_hdd"], "ice_pack"],
	[10, 11, ["ammo_762x51_m80", "ammo_45_match", "thermal_module", "ammo_9x19_pbp", "ar_grip_competition", "fuel_conditioner"], "lifting_belt"],
	[10, 222, ["ammo_556_epr", "gzhel_armor", "ammo_338_tacx", "rig_triton"], "fork_bullet"],
	[10, 3333, ["ammo_762x54r_snb", "ammo_545_bt", "brigand_45", "warden_stock_tactical", "muzzle_762_brake", "frostbite_sniper"], ""],
	[12, 11, ["ammo_45_ap", "raid_pack", "ceramic_shards", "sentry_helmet", "hydra_pistol"], ""],
	[12, 222, ["ammo_12ga_flechette", "pack_pilgrim", "bitcoin", "foundry_office_key"], "coffee_thermos"],
	[12, 3333, ["rig_triton", "ifak", "sentry_helmet", "svd", "ak_mag_60", "hailstorm_shotgun"], ""],
]
const PINNED_BOSS := [[1, 5, "", ""], [1, 77, "", ""], [1, 901, "", ""], [1, 4242, "", "rubber_bullets"], [6, 5, "rusty_peashooter", ""],
	[6, 77, "", ""], [6, 901, "", ""], [6, 4242, "", ""], [12, 5, "", ""], [12, 77, "", "thunder_jar"], [12, 901, "homing_burst_pistol", ""],
	[12, 4242, "", "tracer_paint"]]

var rooms: GDScript
var generator: GDScript
var floor_loot: GDScript
var level: Node3D
var player: Node3D
var loot_room: Node
var messages: Array[String] = []
## Every hit the player took on the built floor (none: every enemy stands still).
var hurt: Array[float] = []
## Where the tried chests stand (the loot room's pedestal), under what, and the ones standing now.
var spot := Vector3.ZERO
var holder: Node
var made: Array[Node3D] = []


func run() -> void:
	rooms = load(ROOMS)
	generator = load(GENERATOR)
	floor_loot = load(LOOT)
	fresh_profile(0)
	_data()
	_broken()
	_counts()
	_tier_odds()
	_twists()
	_center_ranges()
	_split()
	_synergy_weighting()
	_pinned()
	_valuables()
	_legendary_table()
	await _built()
	await _locks()
	await _shooting()
	await _black_vault()
	await _pick_two()
	await _mimic()
	await _cursed()
	process_frame.disconnect(_calm)
	check(not player.is_dead and hurt.is_empty(), "no enemy touched you while the chests were tried (%s)" % [hurt])
	level.queue_free()
	await process_frame


# --- The data ----------------------------------------------------------------------------------------------

func _data() -> void:
	section("loot_rooms.json")
	check(rooms.problems().is_empty(), "loot_rooms.json has no problems: %s" % [rooms.problems()])
	check(Array(rooms.tier_ids()) == TIERS, "six tiers, lowest first: %s" % [rooms.tier_ids()])
	var ranges := {}
	var locks := {}
	for id: String in TIERS:
		var span: Vector3 = rooms.center_range(id)
		ranges[id] = [int(span.x), int(span.y), snappedf(span.z, 0.001)]
		locks[id] = rooms.lock_of(id)
	check(ranges == {"wooden": [0, 1, 0.0], "iron": [1, 2, 0.0], "steel": [2, 3, 0.0], "military": [3, 4, 0.0], "gilded": [4, 4, 0.1], "black_vault": [5, 5, 0.0]},
		"center ranges: Wooden C-U, Iron U-R, Steel R-UR, Military UR-E, Gilded Epic (10%% Legendary), Black Vault Legendary: %s" % [ranges])
	check(locks == {"wooden": "", "iron": "", "steel": "", "military": "key", "gilded": "key", "black_vault": "boss"},
		"Military and Gilded are key-locked, the Black Vault waits for the boss: %s" % [locks])
	var counts := []
	for floor_number in range(1, 13):
		var span: Vector2i = rooms.count_range(floor_number)
		counts.append("%d:%d-%d" % [floor_number, span.x, span.y])
	check(counts == ["1:1-1", "2:1-1", "3:1-2", "4:1-2", "5:1-2", "6:1-2", "7:2-3", "8:2-3", "9:2-3", "10:2-3", "11:2-3", "12:2-3"],
		"loot rooms a floor: 1 on floors 1-2, 1-2 on 3-6, 2-3 on 7-12 (%s)" % [counts])
	var config: GDScript = load("res://scripts/floors/floor_config.gd")
	check(not config.mix().has("treasure"), "the old 75% Treasure chance is gone from floors.json's mix")
	var top: PackedFloat32Array = rooms.tier_percents(1)
	check(absf(top[2] - 100.0 / 12.0) < 0.1 and is_equal_approx(top[4], 1.0) and is_equal_approx(top[5], 0.2),
		"floors 1-2: Steel about 1 in 12 (%.1f%%), Gilded 1 in 100 (%.1f%%), Black Vault 1 in 500 (%.1f%%)" % [top[2], top[4], top[5]])
	var common := []
	for i in TIERS.size():
		var from := int(rooms.tier(TIERS[i]).get("common_from", 0))
		common.append("%s %d (%.0f%%)" % [TIERS[i], from, rooms.tier_percents(from)[i]])
	check(common.size() == 6 and rooms.tier(TIERS[0]).common_from == 1 and rooms.tier(TIERS[1]).common_from == 2 and rooms.tier(TIERS[2]).common_from == 3
		and rooms.tier(TIERS[3]).common_from == 5 and rooms.tier(TIERS[4]).common_from == 7 and rooms.tier(TIERS[5]).common_from == 9,
		"each tier common from its floor (Wooden 1, Iron 2, Steel 3, Military 5, Gilded 7, Black Vault 9): %s" % [common])
	var pick: RefCounted = item("lockpick")
	check(pick != null and pick.data.category == load("res://scripts/data/item_data.gd").Category.KEY and is_equal_approx(pick.charges, 3.0) and rooms.lockpick_id() == "lockpick",
		"the lockpick set is a key item with 3 picks")
	var offers: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/traders/offers.json"))
	var sold: Array = offers.zoya.buy.filter(func(offer: Dictionary) -> bool: return offer.get("item", "") == "lockpick")
	check(sold.size() == 1 and int(sold[0].price) == 21000 and int(sold[0].stock) == 3, "Auntie Zoya sells the lockpick set (RUB 21,000, 3 a restock)")
	var keys: Array = [rooms.floor_key(1), rooms.floor_key(2), rooms.floor_key(3), rooms.floor_key(5), rooms.floor_key(12)]
	check(keys[0] == "foundry_office_key" and keys[1] == keys[0] and keys[2] == keys[0] and keys[3] == "pinewood_cabin_key" and keys[4] == "lab_keycard",
		"a locked chest takes the floor's tier key; the keyless Customs Yard's the Foundry office key: %s" % [keys])
	check(is_equal_approx(rooms.destroy_chance(), 0.3) and rooms.lock_health("military") > 0.0 and rooms.lock_health("gilded") > rooms.lock_health("military"),
		"shooting a lock off: 30%% to wreck the item; the Gilded lock holds longer (%.0f / %.0f)" % [rooms.lock_health("military"), rooms.lock_health("gilded")])


func _broken() -> void:
	section("loot_rooms.json: broken copies")
	var cases := {
		"a floor's odds not adding up to 100": [func(d: Dictionary) -> void: d.odds[0].percent[0] = 50.0, "sums to"],
		"a missing odds row": [func(d: Dictionary) -> void: d.odds.pop_back(), "no row for floor 12"],
		"five tiers": [func(d: Dictionary) -> void: d.tiers.pop_back(), "six chest tiers"],
		"a tier's lock that isn't one": [func(d: Dictionary) -> void: d.tiers[3].lock = "magic", "lock must be"],
		"a key lock with no lock_health": [func(d: Dictionary) -> void: d.tiers[3].erase("lock_health"), "lock_health"],
		"two tiers that look alike": [func(d: Dictionary) -> void: d.tiers[1].look = d.tiers[0].look.duplicate(true), "look the same"],
		"a Legendary chance far too big": [func(d: Dictionary) -> void: d.tiers[4].legendary = 0.9, "small chance"],
		"tiers out of order": [func(d: Dictionary) -> void: d.tiers[5].lowest = "common", "lowest first"],
		"a count of 0 loot rooms": [func(d: Dictionary) -> void: d.rooms[0].count = [0, 1], "count must be"],
		"rooms not reaching the bottom floor": [func(d: Dictionary) -> void: d.rooms.pop_back(), "bottom floor"],
		"a tier not common on its floor": [func(d: Dictionary) -> void: d.tiers[5].common_from = 8, "not common"],
		"a tier as common before its floor": [func(d: Dictionary) -> void: d.tiers[5].common_from = 11, "not much rarer"],
		"a synergy weight of 10": [func(d: Dictionary) -> void: d.center.synergy_weight = 10.0, "synergy_weight"],
		"a relic share above 1": [func(d: Dictionary) -> void: d.center.relic_share = 1.5, "relic_share"],
		"a lockpick that isn't a key": [func(d: Dictionary) -> void: d.locks.lockpick = "bandage", "lockpick must be"],
		"a destroy chance of 2": [func(d: Dictionary) -> void: d.locks.destroy = 2.0, "destroy"],
		"mimics from floor 2": [func(d: Dictionary) -> void: d.twists.mimic.from = 2, "floor 4"],
		"a twist on a tier that doesn't exist": [func(d: Dictionary) -> void: d.twists.cursed.tiers = ["wooden", "obsidian"], "must be chest tiers"],
		"twist chances adding up past 1": [func(d: Dictionary) -> void: d.twists.pick_two.chance = 0.95, "add up to more than 1"],
		"a mimic with a special weapon": [func(d: Dictionary) -> void: d.twists.mimic.gun = "static_lmg", "ordinary gun"],
		"a cursed wave with no health": [func(d: Dictionary) -> void: d.twists.cursed.wave.health = 0.5, "cursed.wave"],
		"a lock sound with no parts": [func(d: Dictionary) -> void: d.locks.sounds.unlock = [], "locks.sounds.unlock"],
		"a pedestal colour that isn't one": [func(d: Dictionary) -> void: d.pedestal.light = "bright", "pedestal.light"],
		"a chest sound with a wave that isn't one": [func(d: Dictionary) -> void: d.tiers[0].sound = [{"wave": "kazoo"}], "tier wooden: sound"],
	}
	for what: String in cases:
		var copy: Dictionary = rooms.data().duplicate(true)
		(cases[what][0] as Callable).call(copy)
		var found: Array = rooms.problems_of(copy)
		var named: Array = found.filter(func(problem: String) -> bool: return cases[what][1] in problem)
		check(not named.is_empty(), "caught: %s (%s)" % [what, named[0] if not named.is_empty() else found])
	check(not rooms.problems_of({}).is_empty(), "caught: a missing file")


# --- Rooms, tiers and twists --------------------------------------------------------------------------------

func _counts() -> void:
	section("Loot rooms: how many and where (%d seeds a floor)" % PLAN_SEEDS)
	var seen := {}
	var wrong: Array[String] = []
	var rolls_wrong: Array[String] = []
	for floor_number in range(1, 13):
		var span: Vector2i = rooms.count_range(floor_number)
		seen[floor_number] = {}
		for run_seed in range(1, PLAN_SEEDS + 1):
			var plan: RefCounted = generator.plan(run_seed * 31 + 7, floor_number, "pmc")
			var loot: Array = plan.of_type("treasure")
			seen[floor_number][loot.size()] = true
			if loot.size() < span.x or loot.size() > span.y or loot.size() != plan.loot_rooms:
				wrong.append("floor %d seed %d: %d loot rooms" % [floor_number, run_seed, loot.size()])
			var near: Array = plan.touching(plan.start) + plan.neighbours(plan.start)
			for room: Dictionary in loot:
				if room.id in near:
					wrong.append("floor %d seed %d: loot room %d next to Start" % [floor_number, run_seed, room.id])
				var rolled: Dictionary = rooms.room_roll(plan, room.id)
				if room.chest_tier != rolled.tier or room.twist != rolled.twist or not room.chest_tier in TIERS:
					rolls_wrong.append("floor %d seed %d room %d" % [floor_number, run_seed, room.id])
	check(wrong.is_empty(), "every floor has its count of loot rooms and none touches or neighbours Start: %s" % [wrong.slice(0, 4)])
	var bands := {"1-2": [1, 2], "3-6": [3, 6], "7-12": [7, 12]}
	var by_band := {}
	for band: String in bands:
		var counts := {}
		for floor_number in range(bands[band][0], bands[band][1] + 1):
			counts.merge(seen[floor_number])
		var keys := counts.keys()
		keys.sort()
		by_band[band] = keys
	check(by_band == {"1-2": [1], "3-6": [1, 2], "7-12": [2, 3]}, "every count comes up: %s" % [by_band])
	check(rolls_wrong.is_empty(), "each loot room's chest tier and twist are its seeded room_roll(): %s" % [rolls_wrong.slice(0, 4)])
	var plan_a: RefCounted = generator.plan(4242, 7, "pmc")
	var plan_b: RefCounted = generator.plan(4242, 7, "pmc")
	check(plan_a.to_text() == plan_b.to_text() and "chest" in plan_a.to_text(), "the same seed lays the same loot rooms and chests (to_text() names them)")


func _tier_odds() -> void:
	section("Chest tier odds per floor (20000 seeded rolls a floor)")
	var worst := 0.0
	var where := ""
	for floor_number in range(1, 13):
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(["tier_odds", floor_number])
		var counts := {}
		var rolls := 20000
		for i in rolls:
			var id: String = rooms.roll_tier(floor_number, rng)
			counts[id] = int(counts.get(id, 0)) + 1
		var row: PackedFloat32Array = rooms.tier_percents(floor_number)
		for i in TIERS.size():
			var want := row[i] / 100.0
			var got := float(counts.get(TIERS[i], 0)) / rolls
			var allowed := 4.0 * sqrt(want * (1.0 - want) / rolls) + 0.0005
			var off := absf(got - want) / allowed
			if off > worst:
				worst = off
				where = "floor %d %s: %.2f%% for %.2f%%" % [floor_number, TIERS[i], got * 100.0, want * 100.0]
	check(worst <= 1.0, "every floor's tiers come up at their odds (within 4 standard errors; the worst: %s)" % where)
	var deep: PackedFloat32Array = rooms.tier_percents(12)
	var top: PackedFloat32Array = rooms.tier_percents(1)
	check(deep[5] > top[5] * 50.0 and deep[0] < top[0] / 50.0, "deeper floors roll better chests (Black Vault %.1f%% on 1, %.0f%% on 12)" % [top[5], deep[5]])


func _twists() -> void:
	section("The twists")
	check(rooms.twist_of(0.05, 6, "steel") == "pick_two" and rooms.twist_of(0.15, 6, "steel") == "mimic" and rooms.twist_of(0.25, 6, "steel") == "cursed"
		and rooms.twist_of(0.5, 6, "steel") == "", "one roll: pick one of two below 12%, a mimic the next 10%, cursed the 10% after")
	check(rooms.twist_of(0.15, 3, "steel") == "" and rooms.twist_of(0.15, 4, "steel") == "mimic", "mimics from floor 4 only")
	check(TIERS.all(func(id: String) -> bool: return rooms.twist_of(0.05, 9, id) != "" or id == "black_vault")
		and ["pick_two", "mimic", "cursed"].all(func(twist: String) -> bool: return not rooms.twist_allowed(twist, 12, "black_vault")),
		"never a twist on a Black Vault")
	var rng := RandomNumberGenerator.new()
	rng.seed = 2121
	var counts := {}
	var rolls := 20000
	for i in rolls:
		var got: String = rooms.twist_of(rng.randf(), 6, "military")
		counts[got] = int(counts.get(got, 0)) + 1
	var share := func(id: String) -> float: return float(counts.get(id, 0)) / rolls
	check(absf(share.call("pick_two") - 0.12) < 0.01 and absf(share.call("mimic") - 0.1) < 0.01 and absf(share.call("cursed") - 0.1) < 0.01,
		"on floor 6: pick one of two %.1f%%, mimic %.1f%%, cursed %.1f%% (12 / 10 / 10)" % [share.call("pick_two") * 100.0, share.call("mimic") * 100.0, share.call("cursed") * 100.0])
	check(rooms.item_tier("iron", "mimic") == "steel" and rooms.item_tier("steel", "cursed") == "military" and rooms.item_tier("gilded", "cursed") == "black_vault"
		and rooms.item_tier("steel", "pick_two") == "steel" and rooms.item_tier("military", "") == "military",
		"a mimic's and a cursed chest's item rolls a tier higher (a cursed Gilded chest's as a Black Vault's)")
	var wave: Dictionary = rooms.cursed_wave(1)
	var deep_wave: Dictionary = rooms.cursed_wave(12)
	check(wave.size == 3 and deep_wave.size == 5 and wave.guards == wave.size and is_equal_approx(float(wave.health), 1.4),
		"the cursed wave: 3 boss guards on floor 1, 5 on floor 12, ×1.4 health (%s, %s)" % [wave, deep_wave])


func _center_ranges() -> void:
	section("The center chest's item: rarity in the tier's range")
	var outside: Array[String] = []
	var legendary := {}
	for id: String in TIERS:
		var span: Vector3 = rooms.center_range(id)
		for floor_number in [1, 6, 12]:
			var rng := RandomNumberGenerator.new()
			rng.seed = hash(["center_range", id, floor_number])
			for i in 2000:
				var rarity: int = rooms.roll_rarity(floor_number, id, rng)
				if rarity == LEGENDARY:
					legendary[id] = int(legendary.get(id, 0)) + 1
				if (rarity < int(span.x) or rarity > int(span.y)) and not (rarity == LEGENDARY and span.z > 0.0):
					outside.append("%s floor %d: %d" % [id, floor_number, rarity])
	check(outside.is_empty(), "every tier's rarity stays in its range: %s" % [outside.slice(0, 4)])
	var gilded := float(legendary.get("gilded", 0)) / 6000.0
	check(absf(gilded - 0.1) < 0.015, "a Gilded chest is Legendary %.1f%% of the time (10%%)" % (gilded * 100.0))
	check(int(legendary.get("black_vault", 0)) == 6000 and int(legendary.get("military", 0)) == 0, "a Black Vault always, a Military chest never")
	var empty: Array[String] = []
	for rarity in 6:
		for kind in ["weapon", "relic"]:
			if rooms.candidates(kind, rarity).is_empty():
				empty.append("%s %d" % [kind, rarity])
	check(empty.is_empty(), "there are special weapons and relics of every rarity to pick from: %s" % [empty])
	var plan: RefCounted = generator.plan(77, 9, "pmc")
	var mismatched: Array[String] = []
	for room_id in 40:
		for id: String in TIERS:
			var roll: Dictionary = rooms.center(plan, room_id, 0, id, "")
			var actual: int = load(CHEST).item_rarity(roll.kind, roll.id, -1)
			if roll.id == "" or actual != int(roll.rarity) or roll.tier != id:
				mismatched.append("%s %s" % [id, roll])
	check(mismatched.is_empty(), "the item is always of the rolled rarity, a special weapon or a relic: %s" % [mismatched.slice(0, 3)])


func _split() -> void:
	section("Weapon or relic, about 50/50")
	var relics := 0
	var total := 0
	for run_seed in range(1, 41):
		var plan: RefCounted = generator.plan(run_seed, 1 + run_seed % 12, "pmc")
		for room_id in 25:
			var roll: Dictionary = rooms.center(plan, room_id, 0, "steel", "")
			total += 1
			if roll.kind == "relic":
				relics += 1
	var share := float(relics) / total
	check(absf(share - rooms.relic_share()) < 0.04, "a relic %.1f%% of the time in %d chests (relic_share %.2f)" % [share * 100.0, total, rooms.relic_share()])
	var plan: RefCounted = generator.plan(31, 6, "pmc")
	var both := true
	for room_id in 20:
		both = both and rooms.center(plan, room_id, 0, "iron", "pick_two").kind == "weapon" and rooms.center(plan, room_id, 1, "iron", "pick_two").kind == "relic"
	check(both, "pick one of two: a special weapon on one pedestal, a relic on the other")
	var first: Dictionary = rooms.center(plan, 3, 0, "military", "")
	check(first == rooms.center(plan, 3, 0, "military", "") and first != rooms.center(plan, 4, 0, "military", ""), "seeded by the room: the same room rolls the same item")


func _synergy_weighting() -> void:
	section("Synergy weighting")
	var table: GDScript = load("res://scripts/data/synergy_table.gd")
	var relic_table: GDScript = load("res://scripts/data/relic_table.gd")
	# A relic in the bar that some relics of a rarity would pair with, and others not.
	var found := {}
	for rarity in 5:
		var pool: Array = rooms.candidates("relic", rarity)
		for held_relic: Dictionary in relic_table.all():
			var held := {"guns": [], "relics": [str(held_relic.id)]}
			var pairing := pool.filter(func(id: String) -> bool: return not rooms.synergies_with("relic", id, held).is_empty())
			if pairing.size() >= 1 and pairing.size() * 3 <= pool.size():
				found = {"rarity": rarity, "held": held, "pool": pool, "pairing": pairing}
				break
		if not found.is_empty():
			break
	if not check(not found.is_empty(), "a relic in the bar some relics of a rarity pair with (%s)" % [found.get("held", {})]):
		return
	var weight: float = rooms.synergy_weight()
	var n := float(found.pool.size())
	var k := float(found.pairing.size())
	var picks := {"with": 0, "without": 0}
	var draws := 6000
	for mode: String in picks:
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(["synergy_weighting", mode])
		for i in draws:
			var id: String = rooms.pick("relic", found.rarity, rng, found.held if mode == "with" else {})
			if id in found.pairing:
				picks[mode] += 1
	var plain := k / n
	var weighted := weight * k / (weight * k + n - k)
	var got_plain := float(picks.without) / draws
	var got_weighted := float(picks.with) / draws
	check(absf(got_plain - plain) < 0.025 and absf(got_weighted - weighted) < 0.025 and weight == 2.0,
		"with %s in the bar, the %d of %d relics that would make a synergy come up %.1f%% (×%.0f weight: %.1f%%) against %.1f%% (%.1f%%) unweighted"
		% [found.held.relics[0], int(k), int(n), got_weighted * 100.0, weight, weighted * 100.0, got_plain * 100.0, plain * 100.0])
	# What you hold only moves which item it is: never the kind or the rarity.
	var plan: RefCounted = generator.plan(555, 8, "pmc")
	var same := true
	var moved := 0
	for room_id in 60:
		var bare: Dictionary = rooms.center(plan, room_id, 0, "steel", "")
		var holding: Dictionary = rooms.center(plan, room_id, 0, "steel", "", found.held)
		same = same and bare.kind == holding.kind and bare.rarity == holding.rarity
		moved += 1 if bare.id != holding.id else 0
	check(same, "what you hold never moves the kind or the rarity (%d of 60 items moved)" % moved)
	# A synergy you already have isn't one it would make.
	var pair: Dictionary = {}
	for synergy: Dictionary in table.all():
		var needs: Array = synergy.get("parsed", [])
		if needs.size() == 2 and needs.all(func(need: Dictionary) -> bool: return need.kind == "relic"):
			pair = {"id": synergy.id, "a": str(needs[0].id), "b": str(needs[1].id)}
			break
	if check(not pair.is_empty(), "a synergy of two relics (%s)" % [pair]):
		var makes: Array = rooms.synergies_with("relic", pair.b, {"guns": [], "relics": [pair.a]})
		var already: Array = rooms.synergies_with("relic", pair.b, {"guns": [], "relics": [pair.a, pair.b]})
		check(pair.id in makes and not pair.id in already, "%s makes %s with %s in the bar, and not again once both are there" % [pair.b, pair.id, pair.a])


# --- What loot rooms leave alone ------------------------------------------------------------------------------

func _pinned() -> void:
	section("The Challenge reward chest and the bosses' drops, as they were")
	var odds: GDScript = load("res://scripts/data/special_odds.gd")
	var got := []
	for row: Array in PINNED_REWARD:
		var f: int = row[0]
		var s: int = row[1]
		var rules: Dictionary = floor_loot.rules(f, "customs", "challenge")
		rules["special"] = {"floor": f, "chance": odds.source_chance("challenge")}
		var spot := {"kind": "reward", "container": floor_loot.container_path("challenge_chest"), "seed": s * 7919 + f, "rules": rules, "sealed": true}
		var ids: Array = floor_loot.roll_spot(spot).map(func(it: RefCounted) -> String: return it.data.id)
		got.append([f, s, ids, floor_loot.relic_of_spot(spot)])
	check(JSON.stringify(got) == JSON.stringify(PINNED_REWARD), "the Challenge reward chest rolls the same items, special weapons and relics: %s" % [_first_change(got, PINNED_REWARD)])
	var boss := []
	var relic_table: GDScript = load("res://scripts/data/relic_table.gd")
	for row: Array in PINNED_BOSS:
		var f: int = row[0]
		var s: int = row[1]
		var stream := RandomNumberGenerator.new()
		stream.seed = hash([s, "special", f])
		var weapon := ""
		var relic := ""
		if stream.randf() < odds.boss_chance(f):
			weapon = load("res://scripts/combat/special_weapons.gd").roll(f, stream)
		if weapon != "":
			var relic_stream := RandomNumberGenerator.new()
			relic_stream.seed = hash([s, "relic", f])
			if relic_stream.randf() < relic_table.relic_share():
				relic = relic_table.roll(f, relic_stream)
				weapon = ""
		boss.append([f, s, weapon, relic])
	check(JSON.stringify(boss) == JSON.stringify(PINNED_BOSS), "a boss drops the same special weapon or relic: %s" % [_first_change(boss, PINNED_BOSS)])
	check(odds.source_chance("treasure") == 0.0 and odds.source_chance("challenge") > 0.0, "the old Treasure chest's special roll is gone (the center chest has it now)")


func _first_change(got: Array, wanted: Array) -> String:
	for i in mini(got.size(), wanted.size()):
		if JSON.stringify(got[i]) != JSON.stringify(wanted[i]):
			return "%s, was %s" % [got[i], wanted[i]]
	return "none" if got.size() == wanted.size() else "%d rows, was %d" % [got.size(), wanted.size()]


func _valuables() -> void:
	section("The valuables chest")
	var groups := ["Jewelry", "Tech", "Intel", "Currency", "Collectibles", "Electronics"]
	var bad: Array[String] = []
	var chests := 0
	var legendary_early := 0
	for run_seed in range(1, 31):
		for floor_number in [2, 4, 8, 11]:
			var plan: RefCounted = generator.plan(run_seed * 13, floor_number, "pmc")
			for spot: Dictionary in floor_loot.spots(plan):
				if spot.kind != "valuables":
					continue
				chests += 1
				var rules: Dictionary = spot.rules
				var rolled: Array = floor_loot.roll_spot(spot)
				var plain := rolled.filter(func(it: RefCounted) -> bool: return it.data.group in groups)
				var extras := rolled.filter(func(it: RefCounted) -> bool: return not it.data.group in groups)
				if not spot.container.ends_with("valuables_chest.tres") or rules.has("special") or rules.has("min") or plain.size() < 2 or plain.size() > 5 \
						or extras.any(func(it: RefCounted) -> bool: return it.data.category != FIGURE and not it.data.id.begins_with("ticket_")):
					bad.append("floor %d seed %d: %s" % [floor_number, run_seed, rolled.map(func(it: RefCounted) -> String: return it.data.id)])
				if floor_number <= 4:
					legendary_early += rolled.filter(func(it: RefCounted) -> bool: return it.data.rarity == LEGENDARY).size()
	check(chests >= 120 and bad.is_empty(), "every loot room's valuables chest (%d) holds 2-5 valuables and junk, a ticket or figure aside, no minimum and no special: %s" % [chests, bad.slice(0, 3)])
	check(legendary_early == 0, "none of the floor 2 and 4 valuables chests held a Legendary (%d)" % legendary_early)


## DESIGN.md §5.6's Legendary table (floor_loot_test.gd prints it): every row meets its targets.
func _legendary_table() -> void:
	section("DESIGN.md's Legendary table")
	var text := FileAccess.get_file_as_string("res://DESIGN.md")
	var start := text.find("**The Legendary table**")
	var rows := {}
	if start >= 0:
		for line in text.substr(start, 4000).split("\n"):
			var cells := line.split("|", false)
			if cells.size() >= 7 and cells[0].strip_edges().is_valid_int():
				var legendary := cells[5].strip_edges().split(" (")
				rows[int(cells[0])] = [float(legendary[0]), float(legendary[1].trim_suffix(")")) if legendary.size() > 1 else 0.0]
	var wrong: Array[String] = []
	for floor_number in range(1, 13):
		var band := "1-4" if floor_number <= 4 else ("5-8" if floor_number <= 8 else "9-12")
		var row: Array = rows.get(floor_number, [-1.0, 0.0])
		if row[0] < TARGETS[band][0] or row[0] > TARGETS[band][1] or (floor_number <= 4 and row[0] - row[1] >= 0.5):
			wrong.append("floor %d: %s" % [floor_number, row])
	check(rows.size() == 12 and wrong.is_empty(), "its 12 rows meet the targets (1-4 under 1 a 100 floors, under 0.5 outside Secret rooms; 5-8 2-10; 9-12 20-60): %s" % [wrong])
	check("loot room" in text.substr(start, 1600).to_lower(), "it counts the loot rooms' valuables chests")


# --- A built floor --------------------------------------------------------------------------------------------

func _built() -> void:
	section("A built floor's loot rooms")
	var run_seed := _seed_with(6, "military", "")
	gs.raid = {"seed": run_seed, "floor": 6, "floor_side": "pmc"}
	level = load("res://maps/floor.tscn").instantiate()
	root.add_child(level)
	await physics_frame
	# Every enemy stands still while the chests are tried, the ones that spawn later too (the rooms round the
	# loot room wake as you're put in it).
	process_frame.connect(_calm)
	_calm()
	player = level.player_node()
	player.action_blocked.connect(func(text: String) -> void: messages.append(text))
	player.hurt.connect(func(damage: float) -> void: hurt.append(damage))
	var plan: RefCounted = level.plan
	var held: Dictionary = rooms.held_of(player)
	var wrong: Array[String] = []
	var chests := 0
	for room_data: Dictionary in plan.of_type("treasure"):
		var room: Node = level.rooms[room_data.id]
		var count: int = 2 if room_data.twist == "pick_two" else 1
		if room.center_chests.size() != count:
			wrong.append("room %d: %d center chests" % [room_data.id, room.center_chests.size()])
		for chest: Node3D in room.center_chests:
			chests += 1
			var roll: Dictionary = rooms.center(plan, room_data.id, chest.index, room_data.chest_tier, room_data.twist, held)
			if chest.tier_id != room_data.chest_tier or chest.twist != room_data.twist or chest.item_id != roll.id or chest.kind != roll.kind \
					or not room.contains(chest.global_position) or chest.state != "closed":
				wrong.append("room %d chest %d: %s %s %s, rolled %s" % [room_data.id, chest.index, chest.tier_id, chest.kind, chest.item_id, roll])
		if room.chest == null or room.chest.container.id != "valuables_chest":
			wrong.append("room %d: no valuables chest" % room_data.id)
	check(chests >= 1 and wrong.is_empty(), "every loot room has its valuables chest and its center chest (%d) of the plan's tier and twist, holding LootRooms.center()'s roll: %s" % [chests, wrong])
	loot_room = level.rooms[plan.of_type("treasure").filter(func(r: Dictionary) -> bool: return r.chest_tier == "military" and r.twist == "")[0].id]
	var real: Node3D = loot_room.center_chests[0]
	var body: Node = real.get_node("Body")
	check(real.is_in_group("interactables") and body is StaticBody3D and body.get_meta(load(CHEST).META) == real and real.has_meta("bots_skip"),
		"it is an interactable with a solid body that knows it (for rounds) and bots leave it alone")
	check(real.floor_key == "pinewood_cabin_key" and real.wrecks_if_shot == rooms.shot_destroys(plan, loot_room.id(), 0), "a Military chest on floor 6 takes the Pinewood ranger cabin key")
	# F10.
	var overlay_script: GDScript = load("res://scripts/floors/floor_loot_overlay.gd")
	overlay_script.toggle(level)
	await process_frame
	var overlay: Node = level.get_node_or_null("LootOverlay")
	var text: String = overlay.text.get_parsed_text() if overlay else ""
	check(overlay != null and "center: Military chest (Ultra Rare-Epic)" in text and real.item_name() in text and "lock: lockpick, Pinewood ranger cabin key or a shot" in text,
		"F10 shows the chest's tier and range, its roll and its lock: %s" % [overlay_script.center_text(real)])
	overlay_script.toggle(level)
	await process_frame
	# The map: its own icon; the Extraction Compass reveals the floor's loot rooms.
	var map_script: GDScript = load("res://scripts/ui/floor_map.gd")
	var look: Dictionary = map_script.loot_icon(loot_room)
	check(not map_script.ICONS.has("treasure") and look.alpha > 0.9 and look.lid.is_equal_approx(load("res://scripts/world/chest_look.gd").color("military", "body").lightened(0.25)),
		"a loot room's map icon is a chest with its lid in the tier's colour (%s)" % [look.lid])
	var unseen: Array = plan.of_type("treasure").filter(func(r: Dictionary) -> bool: return not level.rooms[r.id].seen)
	player.relics.add("extraction_compass")
	await process_frame
	var still: Array = plan.of_type("treasure").filter(func(r: Dictionary) -> bool: return not level.rooms[r.id].seen)
	check(not unseen.is_empty() and still.is_empty(), "the Extraction Compass reveals the loot rooms (%d unseen before)" % unseen.size())
	player.relics.remove_at(player.relics.ids.find("extraction_compass"))
	# The tries below stand their chests on this one's pedestal, an empty big pack on you for what comes out.
	spot = real.global_position
	holder = real.get_parent()
	loot_room.center_chests.clear()
	real.queue_free()
	for grid in player.inventory.ammo_grids():
		for it in grid.items.duplicate():
			grid.remove(it)
	player.inventory.unequip("backpack")
	player.inventory.equip("backpack", item("pack_pilgrim"))
	await process_frame


func _seed_with(floor_number: int, tier: String, twist: String) -> int:
	for run_seed in range(1, 4000):
		var plan: RefCounted = generator.plan(run_seed, floor_number, "pmc")
		if plan.of_type("treasure").any(func(r: Dictionary) -> bool: return r.chest_tier == tier and r.twist == twist):
			return run_seed
	return 1


## No enemy moves or shoots while the chests are tried.
func _calm() -> void:
	for bot in root.get_tree().get_nodes_in_group("bots"):
		bot.ai_enabled = false


## A center chest of `tier` and `twist` on the loot room's pedestal (`index` its pedestal), holding `id` (else
## the first `kind` of `rarity`), the player beside it. The ones tried before go first (with what came out of
## them), unless `keep` (the second pedestal of a pick-one-of-two).
func _chest(tier: String, twist: String, index: int, kind := "weapon", rarity := ULTRA_RARE, id := "", keep := false) -> Node3D:
	if not keep:
		for old: Node3D in made:
			if is_instance_valid(old):
				if is_instance_valid(old.pickup):
					old.pickup.queue_free()
				old.queue_free()
		made.clear()
		await process_frame
	var chest: Node3D = load(CHEST).new()
	chest.tier_id = tier
	chest.twist = twist
	chest.room_id = loot_room.id()
	chest.index = index
	chest.floor_number = 6
	chest.floor_key = rooms.floor_key(6) if rooms.lock_of(tier) == "key" else ""
	chest.wrecks_if_shot = false
	chest.level = level
	chest.room = loot_room
	chest.boss_spawn = level.builder.boss_spawn
	holder.add_child(chest)
	chest.global_position = spot
	made.append(chest)
	var item_id: String = id if id != "" else rooms.candidates(kind, rarity)[0]
	chest.set_roll({"kind": kind, "id": item_id, "rarity": rarity, "tier": tier}, {})
	player.global_position = spot + Vector3(0.0, 0.0, 1.3)
	chest.can_interact(player)  # As the player's focus does: its prompt is for what you carry.
	messages.clear()
	return chest


func _charges(id: String) -> float:
	var total := 0.0
	for it: RefCounted in player.inventory.all_items():
		if it.data.id == id:
			total += it.charges
	return total


func _locks() -> void:
	section("Locks: the floor key, the lockpick")
	var chest := await _chest("military", "", 0)
	check(chest.locked() and chest.interact_text() == "Locked: needs a lockpick, the Pinewood ranger cabin key or its lock shot off", "a Military chest is locked: %s" % chest.interact_text())
	chest.interact(player)
	await process_frame
	check(chest.state == "closed" and messages.size() == 1 and messages[0].begins_with("Locked"), "F with nothing to open it: it stays shut and says what opens it (%s)" % [messages])
	var key: RefCounted = item("pinewood_cabin_key")
	player.inventory.add(key)
	var uses: float = key.charges
	check(chest.interact_text() == "Unlock with the Pinewood ranger cabin key", "carrying the key: %s" % chest.interact_text())
	var popped := []
	chest.popped.connect(func(kind: String, id: String) -> void: popped.append([kind, id]))
	chest.interact(player)
	check(chest.unlocked and chest.opened_by == "key" and is_equal_approx(_charges("pinewood_cabin_key"), uses - 1.0) and messages.back().begins_with("Unlocked"),
		"F with the key unlocks it, one use (%s)" % messages.back())
	await wait(3.0)
	var beams: Array = chest.get_parent().find_children("Beam", "Node3D", false, false)
	check(chest.state == "open" and popped == [["weapon", chest.item_id]] and is_instance_valid(chest.pickup) and chest.pickup.item.from_chest and not beams.is_empty(),
		"it opens: the special weapon pops out with its beam, marked from_chest (a Gold Tooth's bonus)")
	var weapon: RefCounted = chest.pickup.item
	chest.pickup.interact(player)
	await frames(2)
	check(player.inventory.all_items().has(weapon) and chest.state == "taken", "F takes it")
	# The lockpick, tried before the key.
	var picked := await _chest("gilded", "", 1)
	player.inventory.add(item("lockpick"))
	check(picked.interact_text() == "Pick the lock (3 picks left)", "a lockpick goes first: %s" % picked.interact_text())
	var keys_before := _charges("pinewood_cabin_key")
	picked.interact(player)
	check(picked.opened_by == "lockpick" and is_equal_approx(_charges("lockpick"), 2.0) and is_equal_approx(_charges("pinewood_cabin_key"), keys_before) and messages.back() == "Lock picked: 2 picks left",
		"F picks the lock with one pick; the key is kept (%s)" % messages.back())
	await wait(3.0)
	check(picked.state == "open" and is_instance_valid(picked.pickup), "and it opens")
	var last := await _chest("military", "", 2)
	for it: RefCounted in player.inventory.all_items():
		if it.data.id == "lockpick":
			it.charges = 1.0
	last.interact(player)
	check(_charges("lockpick") == 0.0 and not player.inventory.all_items().any(func(it: RefCounted) -> bool: return it.data.id == "lockpick") and "used up" in messages.back(),
		"the last pick used up, the set is gone (%s)" % messages.back())
	await wait(3.0)
	# A key with one use left goes too.
	for it: RefCounted in player.inventory.all_items():
		if it.data.id == "pinewood_cabin_key":
			it.charges = 1.0
	var one := await _chest("military", "", 3)
	one.interact(player)
	check(one.opened_by == "key" and not player.inventory.all_items().any(func(it: RefCounted) -> bool: return it.data.id == "pinewood_cabin_key"), "a key's last use used, it's gone")
	await wait(3.0)
	var open_chest := await _chest("steel", "", 4)
	check(not open_chest.locked() and open_chest.interact_text() == "Open the Steel chest", "lower tiers aren't locked: %s" % open_chest.interact_text())
	open_chest.interact(player)
	await wait(3.0)
	check(open_chest.state == "open" and open_chest.opened_by == "", "F opens it")


func _shooting() -> void:
	section("Locks: shooting the lock off")
	var chest := await _chest("military", "", 5)
	var health: float = rooms.lock_health("military")
	var bot: Node = root.get_tree().get_first_node_in_group("bots")
	chest.take_shot(health * 2.0, bot)
	check(chest.lock_damage == 0.0 and chest.state == "closed", "an enemy's rounds don't touch it")
	chest.take_shot(health * 0.6, player)
	check(chest.state == "closed" and chest.locked(), "the lock takes your rounds (%.0f of %.0f)" % [chest.lock_damage, health])
	chest.take_shot(health * 0.6, player)
	check(chest.unlocked and chest.opened_by == "shot", "enough of them and it breaks")
	await wait(3.0)
	check(chest.state == "open" and is_instance_valid(chest.pickup), "it opens with the item whole (its seed spared it)")
	var wrecked := await _chest("gilded", "", 6)
	wrecked.wrecks_if_shot = true
	var popped := []
	wrecked.popped.connect(func(kind: String, id: String) -> void: popped.append([kind, id]))
	wrecked.take_shot(rooms.lock_health("gilded"), player)
	await wait(3.0)
	check(wrecked.state == "wrecked" and wrecked.pickup == null and popped == [["", ""]] and messages.back().begins_with("The shots wrecked"),
		"or the shots wreck the item (%s)" % messages.back())
	var plain := await _chest("iron", "", 7)
	plain.take_shot(500.0, player)
	check(plain.state == "closed" and plain.lock_damage == 0.0, "an unlocked chest shrugs rounds off (F opens it)")
	# A real round, through Projectiles.
	var real := await _chest("military", "", 8)
	player.global_position = spot + Vector3(2.0, 0.0, 1.0)  # Out of the round's way.
	var from := real.global_position + Vector3(0.0, 0.5, 3.0)
	var projectiles: Node = root.get_node("Projectiles")
	projectiles.fire(player, from, Vector3.FORWARD, db.get_item("ammo_762x39_ps"), from)
	await wait(0.3)
	check(real.lock_damage > 0.0, "a round fired at it wears the lock (%.0f)" % real.lock_damage)
	# The destroy chance: seeded by the chest, 30% of them.
	var plan: RefCounted = level.plan
	var destroyed := 0
	for room_id in 300:
		for index in 2:
			destroyed += 1 if rooms.shot_destroys(plan, room_id, index) else 0
	check(absf(destroyed / 600.0 - rooms.destroy_chance()) < 0.06 and rooms.shot_destroys(plan, 5, 0) == rooms.shot_destroys(plan, 5, 0),
		"shooting it open wrecks the item %.0f%% of the time (30%%), the same for the same chest" % (destroyed / 6.0))


func _black_vault() -> void:
	section("The Black Vault and the boss")
	var vault := await _chest("black_vault", "", 9, "relic", LEGENDARY)
	var boss: Node = level.builder.boss_spawn.boss
	check(boss != null and vault.sealed() and vault.interact_text() == "Sealed: kill the floor boss to open the Black Vault", "sealed while the floor's boss lives: %s" % vault.interact_text())
	vault.interact(player)
	await process_frame
	check(vault.state == "closed" and messages.back().begins_with("Sealed"), "F leaves it shut (%s)" % messages.back())
	boss.die()
	await wait(0.3)
	check(not vault.sealed() and vault.interact_text() == "Open the Black Vault", "the boss dead, it opens: %s" % vault.interact_text())
	vault.interact(player)
	await wait(3.0)
	check(vault.state == "open" and vault.opened_by == "boss" and vault.rarity == LEGENDARY and is_instance_valid(vault.pickup), "with a Legendary inside")
	var relic: String = vault.item_id
	vault.pickup.interact(player)
	await process_frame
	check(relic in player.relics.ids, "a relic out of it goes on the Relic bar")


func _pick_two() -> void:
	section("Pick one of two")
	# A special weapon that one relic in the bar makes a synergy with, and a relic beside it.
	var table: GDScript = load("res://scripts/data/synergy_table.gd")
	var pair := _gun_with_relic_partner()
	if not check(not pair.is_empty(), "a special weapon a relic makes a synergy with (%s)" % [pair]):
		return
	var weapon := await _chest("military", "pick_two", 0, "weapon", pair.rarity, pair.gun)
	var relic := await _chest("military", "pick_two", 1, "relic", pair.rarity, "", true)
	relic.global_position = spot + Vector3(2.0 * load(CHEST).PAIR_SPREAD, 0.0, 0.0)
	weapon.partner = relic
	relic.partner = weapon
	player.relics.add(pair.relic)
	var held: Dictionary = rooms.held_of(player)
	weapon.set_roll({"kind": "weapon", "id": weapon.item_id, "rarity": pair.rarity, "tier": "military"}, held)
	relic.set_roll({"kind": "relic", "id": relic.item_id, "rarity": pair.rarity, "tier": "military"}, held)
	var gun_needs: Array = table.partners_of_gun(db.get_item(weapon.item_id))
	check(weapon.lock() == "" and relic.lock() == "" and weapon.interact_text() == "Take %s (the other one goes)" % weapon.item_name(),
		"open pedestals, no lock even in a Military room: %s" % weapon.interact_text())
	check(not gun_needs.is_empty() and weapon.synergy_needs() == gun_needs and relic.synergy_needs() == table.partners_of_relic(relic.item_id),
		"each lights the Relic bar with what it pairs with (the hover highlight)")
	var lines: Array = weapon.synergy_lines()
	check(pair.synergy in weapon.synergies and lines.size() == weapon.synergies.size() and lines.all(func(line: String) -> bool: return line.begins_with("★ ")),
		"its label lists the synergies it would make with what you hold: %s" % [lines])
	player.global_position = spot + Vector3(0.0, 0.0, 0.9)
	_calm()
	await wait(0.3)
	var hud: Node = level.get_node_or_null("HUD")
	var view: Node = hud._relic_view if hud else null
	check(player.focused_interactable == weapon and view != null and view.synergy_needs == gun_needs, "in reach, the HUD's Relic bar shows its synergy needs")
	var gun: String = weapon.item_id
	weapon.interact(player)
	await wait(1.0)
	check(weapon.state in ["open", "taken"] and relic.state == "gone" and not relic.can_interact(player) and relic.pickup == null,
		"taking the special weapon, the relic goes (%s / %s)" % [weapon.state, relic.state])
	var taken: Array = player.inventory.all_items().filter(func(it: RefCounted) -> bool: return it.data.id == gun)
	check(taken.size() == 1 and taken[0].from_chest and weapon.state == "taken", "it's in your bag, from_chest")
	relic.interact(player)
	await process_frame
	check(relic.state == "gone" and not relic.item_id in player.relics.ids, "the other one can't be taken any more")


## {"gun", "relic", "rarity", "synergy"}: a special weapon one relic makes a synergy with, on its own.
func _gun_with_relic_partner() -> Dictionary:
	var table: GDScript = load("res://scripts/data/synergy_table.gd")
	for rarity in [EPIC, ULTRA_RARE, RARE, LEGENDARY, 1, 0]:
		for id: String in rooms.candidates("weapon", rarity):
			var data: Resource = db.get_item(id)
			for synergy: String in table.of_gun(data):
				var needs: Array = table.get_synergy(synergy).get("parsed", [])
				var relics := needs.filter(func(need: Dictionary) -> bool: return need.kind == "relic")
				if needs.size() == 2 and relics.size() == 1 and needs.any(func(need: Dictionary) -> bool: return need.kind != "relic" and table.gun_meets(need, data)):
					return {"gun": id, "relic": str(relics[0].id), "rarity": rarity, "synergy": synergy}
	return {}


func _mimic() -> void:
	section("The mimic")
	var mimic := await _chest("iron", "mimic", 0)
	check(mimic.interact_text() == "Open the Iron chest" and not mimic.locked(), "it looks like any Iron chest: %s" % mimic.interact_text())
	mimic.interact(player)
	var bot: Node = mimic.mimic
	if bot:
		bot.ai_enabled = false
	check(mimic.state == "mimic" and bot != null and bot.title == "Mimic" and is_equal_approx(bot.profile.health_multiplier, 3.0) and messages.back() == "It's a mimic!",
		"F springs it: a Mimic (×3 health) comes out at you")
	var kit: RefCounted = bot.inventory if bot else null
	check(kit != null and kit.equipment.primary != null and kit.equipment.primary.data.id == "warden_870" and kit.equipment.melee != null and kit.equipment.melee.data.id == "hatchet",
		"armed: a Warden 870 with buckshot and a hatchet")
	check(mimic.pickup == null, "no item while it lives")
	var at: Vector3 = bot.global_position
	bot.die()
	await wait(3.0)
	check(is_instance_valid(mimic.pickup) and mimic.pickup.item.from_chest and Vector2(mimic.pickup.global_position.x - at.x, mimic.pickup.global_position.z - at.z).length() < 2.0,
		"killed, it drops the item (from_chest) with its beam")
	var shot := await _chest("steel", "mimic", 1)
	shot.take_shot(10.0, player)
	if shot.mimic:
		shot.mimic.ai_enabled = false
	check(shot.state == "mimic" and shot.mimic != null, "a round into it springs it too")
	shot.mimic.die()
	await wait(0.5)
	var plan: RefCounted = level.plan
	check(rooms.center(plan, 3, 0, "iron", "mimic").tier == "steel", "a mimic's item rolls a tier up")


func _cursed() -> void:
	section("The cursed chest")
	var cursed := await _chest("steel", "cursed", 0)
	check(cursed.interact_text() == "Open the cursed Steel chest" and cursed.has_node("Curse"), "it looks cursed: %s" % cursed.interact_text())
	cursed.interact(player)
	for i in 240:  # Up to 4 s for the lid and the wave.
		if cursed.state != "opening" and cursed.state != "closed":
			break
		await process_frame
	var rule: Dictionary = rooms.cursed_wave(6)
	var guard_health: float = load("res://data/bots/guard.tres").health_multiplier
	var guard_name: String = load("res://data/bots/guard.tres").display_name
	var elite := func(bot: Node) -> bool: return bot.title == "Cursed guard" and bot.profile.display_name == guard_name and is_equal_approx(bot.profile.health_multiplier, guard_health * float(rule.health))
	check(cursed.wave.size() == int(rule.size) and cursed.wave.all(elite),
		"opening it brings an elite wave: %d boss guards with ×%.1f health (%s)" % [cursed.wave.size(), rule.health,
		cursed.wave.map(func(bot: Node) -> String: return "%s %s ×%.2f" % [bot.title, bot.profile.display_name, bot.profile.health_multiplier])])
	check(cursed.wave.all(func(bot: Node) -> bool: return bot.global_position.distance_to(cursed.global_position) > 3.0), "through the room's doors, not on top of you")
	check(is_instance_valid(cursed.pickup) and cursed.pickup.item.from_chest, "the item is out (from_chest)")
	var plan: RefCounted = level.plan
	check(rooms.center(plan, 3, 0, "steel", "cursed").tier == "military" and rooms.center(plan, 3, 0, "steel", "").tier == "steel", "a cursed chest's item rolls a tier up")
