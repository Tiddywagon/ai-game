extends "res://tests/test_base.gd"
## E19c (docs/plan/E19_floor_descent.md): loot by depth on generated floors, the tier keys and the special
## rooms' content (DESIGN.md §5.3, §6.2). floor_loot.json and its check; the tier multipliers on
## Rare-and-above rolls on top of the container's and the room type's; the room minimums (Treasure at
## least Rare, Locked at least Ultra Rare) and the Secret room's Legendary chance on any floor; the
## themes' item groups; the seeded simulation producing the Legendary table (nearly impossible on 1-4,
## rare on 5-8, realistic on 9-12) written in DESIGN; a built floor's containers rolling what the plan
## says (the loot overlay's numbers).

const LOOT := "res://scripts/floors/floor_loot.gd"
const GENERATOR := "res://scripts/floors/floor_generator.gd"
## Floors laid out per floor for the Legendary table.
const SIM_SEEDS := 40
## The targets the table is checked against, Legendary items per 100 floors (DESIGN.md §5.3).
const TARGETS := {"1-4": [0.0, 1.0], "5-8": [2.0, 10.0], "9-12": [20.0, 60.0]}
## Outside Secret rooms floors 1-4 stay under 1 Legendary in 200 floors.
const EARLY_OUTSIDE_SECRET := 0.5
## ItemData.Rarity and Category values (no class names here: the autoloads don't exist yet when it compiles).
const RARE := 2
const ULTRA_RARE := 3
const LEGENDARY := 5
const FIGURE := 16
const TICKET := 17

var floor_loot: GDScript
var generator: GDScript
var loot_table: GDScript


func run() -> void:
	floor_loot = load(LOOT)
	generator = load(GENERATOR)
	loot_table = load("res://scripts/data/loot_table.gd")
	fresh_profile(0)
	_data()
	_rules()
	_bias()
	_table()
	await _built()


func _data() -> void:
	section("floor_loot.json")
	check(floor_loot.problems().is_empty(), "floor_loot.json has no problems: %s" % [floor_loot.problems()])
	var wanted := {1: 1.0, 2: 1.0, 3: 1.3, 4: 1.3, 5: 1.6, 6: 1.6, 7: 2.0, 8: 2.0, 9: 2.5, 10: 2.5, 11: 3.0, 12: 3.0}
	var got := {}
	for floor_number: int in wanted:
		got[floor_number] = floor_loot.multiplier(floor_number)
	check(got == wanted, "the tier multipliers: 1-2 ×1.0, 3-4 ×1.3, 5-6 ×1.6, 7-8 ×2.0, 9-10 ×2.5, 11-12 ×3.0: %s" % [got])
	var deep: PackedFloat32Array = floor_loot.depth_multipliers(9)
	var row: Array = floor_loot.depth(9).rarity
	check(is_equal_approx(deep[0], float(row[0])) and is_equal_approx(deep[1], float(row[1])) and is_equal_approx(deep[2], float(row[2]) * 2.5)
		and is_equal_approx(deep[5], float(row[5]) * 2.5), "the multiplier lands on Rare and above only, on top of the tier's rarity row: %s" % [deep])
	var crate := load("res://data/loot_tables/crate.tres")
	var rules: Dictionary = floor_loot.rules(9, "megamall", "loot")
	var plain = crate.weights(null, PackedFloat32Array())
	var floor_weights = crate.weights(null, rules.boost)
	var room: Array = floor_loot.room("loot").multipliers
	check(is_equal_approx(floor_weights[2], plain[2] * deep[2] * float(room[2])) and is_equal_approx(floor_weights[0], plain[0] * deep[0] * float(room[0])),
		"on top of the container's own multipliers and the room type's")
	var broken: Dictionary = floor_loot.data().duplicate(true)
	broken.rooms.treasure.erase("min")
	broken.rooms.locked.min = "rare"
	broken.depth[1].multiplier = 0.5
	broken.themes.erase("foundry")
	broken.containers.chest = "no_such_chest"
	var found: Array = floor_loot.problems_of(broken)
	check(found.any(func(p: String) -> bool: return "Treasure" in p) and found.any(func(p: String) -> bool: return "Locked" in p)
		and found.any(func(p: String) -> bool: return "multiplier" in p) and found.any(func(p: String) -> bool: return "foundry" in p)
		and found.any(func(p: String) -> bool: return "no_such_chest" in p), "a broken copy is caught: %s" % [found])


func _rules() -> void:
	section("Room minimums and the Secret room's Legendary chance")
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var crate := load("res://data/loot_tables/crate.tres")
	var fridge := load("res://data/loot_tables/fridge.tres")
	var treasure: Dictionary = floor_loot.rules(1, "customs", "treasure")
	var locked: Dictionary = floor_loot.rules(4, "foundry", "locked")
	var lowest_treasure := 9
	var lowest_locked := 9
	var empty := 0
	for i in 400:
		for data in crate.roll_items(rng, null, treasure.boost, [], treasure):
			lowest_treasure = mini(lowest_treasure, data.data.rarity)
		var from_fridge = fridge.roll_items(rng, null, locked.boost, [], locked)
		if from_fridge.is_empty():
			empty += 1
		for data in from_fridge + crate.roll_items(rng, null, locked.boost, [], locked):
			lowest_locked = mini(lowest_locked, data.data.rarity)
	check(lowest_treasure == RARE, "a Treasure room rolls Rare or better, even a crate on floor 1 (lowest: %d)" % lowest_treasure)
	check(lowest_locked >= ULTRA_RARE and empty == 0,
		"a Locked room rolls Ultra Rare or better; a fridge with nothing that good rolls from the fallback table instead of nothing (lowest %d, empty %d)" % [lowest_locked, empty])
	var loose := load("res://data/loot_tables/loose_loot.tres")
	var secret: Dictionary = floor_loot.rules(1, "customs", "secret")
	var plain: Dictionary = floor_loot.rules(1, "customs", "loot")
	var secret_chance = loose.chances(null, secret.boost, secret)[LEGENDARY]
	var plain_chance = loose.chances(null, plain.boost, plain)[LEGENDARY]
	check(secret_chance >= float(floor_loot.room("secret").legendary) and secret_chance > plain_chance * 5.0,
		"a Secret room has its small Legendary chance on floor 1 too (%.4f a roll, %.5f outside)" % [secret_chance, plain_chance])
	var legendary := 0
	for i in 4000:
		var rolled = loose.roll_item(rng, null, secret.boost, [], secret)
		if rolled and rolled.rarity == LEGENDARY:
			legendary += 1
	check(legendary > 0 and legendary < 40, "4000 Secret-room rolls on floor 1 turn up a few Legendaries (%d)" % legendary)
	var untouched := RandomNumberGenerator.new()
	untouched.seed = 5
	var before = crate.roll(untouched)
	untouched.seed = 5
	check(before == crate.roll(untouched, null, PackedFloat32Array(), [], {}), "a roll without floor rules is what it always was")


func _bias() -> void:
	section("The themes' item groups")
	var loose := load("res://data/loot_tables/loose_loot.tres")
	var themes: Array = floor_loot.data().themes.keys()
	var rolled = {}
	for theme: String in themes:
		var rng := RandomNumberGenerator.new()
		rng.seed = 900
		var rules: Dictionary = floor_loot.rules(7, theme, "loot")
		var list := []
		for i in 1500:
			var data = loose.roll_item(rng, null, rules.boost, [], rules)
			if data:
				list.append(data)
		rolled[theme] = list
	var shares := {}
	for theme: String in themes:
		var bias: Array = floor_loot.theme_bias(theme)
		var own := _share(rolled[theme], bias)
		var others := 0.0
		for other: String in themes:
			if other != theme:
				others += _share(rolled[other], bias) / (themes.size() - 1)
		shares[theme] = "%.0f%% vs %.0f%%" % [own * 100.0, others * 100.0]
		check(own > others * 1.5, "%s floors favour their item groups: %s of loose loot against %s elsewhere" % [theme, shares[theme].get_slice(" vs ", 0), shares[theme].get_slice(" vs ", 1)])
	var customs: Array = floor_loot.theme_bias("customs")
	check(customs.any(func(e: Dictionary) -> bool: return "ammo" in e.get("categories", []) and "Household" in e.get("groups", [])),
		"Customs favours starter barter goods and ammo")
	var lab: Array = floor_loot.theme_bias("lab_zero")
	check(lab.any(func(e: Dictionary) -> bool: return "stim" in e.get("types", []) and "Intel" in e.get("groups", []))
		and lab.any(func(e: Dictionary) -> bool: return "armor" in e.get("categories", []) and int(e.get("from", 0)) >= ULTRA_RARE),
		"Lab Zero favours stims, intel and top-tier gear")


func _share(list: Array, bias: Array) -> float:
	if list.is_empty():
		return 0.0
	return float(list.filter(func(data: Resource) -> bool: return loot_table.bias_weight(data, bias) > 1.0).size()) / list.size()


## The seeded simulation behind DESIGN.md §5.3's table: SIM_SEEDS floors laid out per floor, every loot
## spot on them (containers, loose loot, Supply crates, the Treasure chest, the Challenge reward chest, a
## Locked room's extra, the floor events' crates), the expected items of each rarity summed, and each
## spot rolled as it would be this run.
func _table() -> void:
	section("Loot by depth: the Legendary table (%d floors laid out per floor)" % SIM_SEEDS)
	var started := Time.get_ticks_msec()
	var per_floor := {}
	print("  Floor | items | Rare+ | Ultra Rare+ | Epic / floor | Legendary / 100 floors (Secret rooms) | rolled Legendary")
	for floor_number in range(1, 13):
		var sums := PackedFloat32Array([0, 0, 0, 0, 0, 0])
		var secret := 0.0
		var rolled = 0
		for i in SIM_SEEDS:
			var plan: RefCounted = generator.plan(5000 + i, floor_number, "pmc")
			for spot: Dictionary in floor_loot.spots(plan):
				var expected: PackedFloat32Array = floor_loot.expected(spot)
				for rarity in 6:
					sums[rarity] += expected[rarity]
				if spot.type == "secret":
					secret += expected[LEGENDARY]
				for item_rolled in floor_loot.roll_spot(spot):
					if item_rolled.data.rarity == LEGENDARY and item_rolled.data.category != FIGURE \
							and item_rolled.data.category != TICKET:
						rolled += 1
		var total := 0.0
		for value in sums:
			total += value
		var row := {"items": total / SIM_SEEDS, "rare": (sums[2] + sums[3] + sums[4] + sums[5]) / total, "ultra": (sums[3] + sums[4] + sums[5]) / total,
			"epic": sums[4] / SIM_SEEDS, "legendary": sums[5] * 100.0 / SIM_SEEDS, "secret": secret * 100.0 / SIM_SEEDS, "rolled": rolled}
		per_floor[floor_number] = row
		print("  | %d | %.0f | %.0f%% | %.0f%% | %.2f | %.2f (%.2f) | %d in %d floors |" % [floor_number, row.items, row.rare * 100.0, row.ultra * 100.0,
			row.epic, row.legendary, row.secret, rolled, SIM_SEEDS])
	for band: String in TARGETS:
		var floors := range(int(band.get_slice("-", 0)), int(band.get_slice("-", 1)) + 1)
		var limits: Array = TARGETS[band]
		var values := floors.map(func(f: int) -> float: return snappedf(per_floor[f].legendary, 0.01))
		check(floors.all(func(f: int) -> bool: return per_floor[f].legendary >= float(limits[0]) and per_floor[f].legendary <= float(limits[1])),
			"floors %s: %.0f-%.0f Legendary items per 100 floors (%s)" % [band, limits[0], limits[1], values])
	var outside := range(1, 5).map(func(f: int) -> float: return snappedf(per_floor[f].legendary - per_floor[f].secret, 0.01))
	check(outside.all(func(value: float) -> bool: return value < EARLY_OUTSIDE_SECRET),
		"outside Secret rooms floors 1-4 stay under 1 Legendary in 200 floors (%s per 100)" % [outside])
	var rolled_early := 0
	var rolled_deep := 0
	for f in range(1, 5):
		rolled_early += int(per_floor[f].rolled)
	for f in range(9, 13):
		rolled_deep += int(per_floor[f].rolled)
	check(rolled_early <= 2 and rolled_deep >= 20, "rolled as the run would: %d Legendaries in %d floors of 1-4, %d in %d floors of 9-12" % [rolled_early,
		SIM_SEEDS * 4, rolled_deep, SIM_SEEDS * 4])
	var early: float = (per_floor[1].rare + per_floor[2].rare + per_floor[3].rare + per_floor[4].rare) / 4.0
	var deep: float = (per_floor[9].rare + per_floor[10].rare + per_floor[11].rare + per_floor[12].rare) / 4.0
	check(per_floor[12].rare > per_floor[1].rare * 1.8 and deep > early * 1.4, "Rare-and-above loot rises with depth (%.0f%% on floor 1, %.0f%% on floors 1-4, %.0f%% on 9-12, %.0f%% on floor 12)" % [
		per_floor[1].rare * 100.0, early * 100.0, deep * 100.0, per_floor[12].rare * 100.0])
	print("  (the table took %d ms)" % (Time.get_ticks_msec() - started))


## A built floor's containers and loose loot hold what FloorLoot says for its spots (so the loot overlay
## and the table count what's really there).
func _built() -> void:
	section("A built floor rolls what the plan says")
	var run_seed := _seed_with_locked(6)
	gs.raid = {"seed": run_seed, "floor": 6, "floor_side": "pmc"}
	var level: Node3D = load("res://maps/floor.tscn").instantiate()
	root.add_child(level)
	await physics_frame
	var spots: Array = floor_loot.spots(level.plan)
	var boxes := level.find_children("Box_*", "Node3D", true, false)
	var matched := 0
	var wrong := []
	for spot: Dictionary in spots:
		if spot.kind in ["loose", "airdrop", "cache"]:
			continue
		var box: Node = null
		for each: Node in boxes:
			if each.loot_seed == int(spot.seed):
				box = each
		if box == null:
			wrong.append("no box for %s in room %d" % [spot.kind, spot.room])
			continue
		if box.sealed:
			matched += 1
			continue
		var expected: Array = floor_loot.roll_spot(spot).map(func(it: RefCounted) -> String: return it.data.id)
		var got: Array = box.rolled_items.filter(func(it: RefCounted) -> bool: return it.data.category != FIGURE or it.data.id in expected) \
			.map(func(it: RefCounted) -> String: return it.data.id)
		if got == expected:
			matched += 1
		else:
			wrong.append("%s: %s vs %s" % [box.name, got, expected])
	check(wrong.is_empty() and matched == boxes.size(), "every container on floor 6 (seed %d) holds its spot's roll (%d of %d): %s" % [run_seed, matched, boxes.size(), wrong])
	var locked_room: Dictionary = level.plan.of_type("locked")[0]
	var locked_boxes: Array = boxes.filter(func(box: Node) -> bool: return box.room_id == locked_room.id)
	var lowest := 9
	for box: Node in locked_boxes:
		for it: RefCounted in box.rolled_items:
			if it.data.category != FIGURE:
				lowest = mini(lowest, it.data.rarity)
	check(not locked_boxes.is_empty() and lowest >= ULTRA_RARE, "the Locked room's containers hold Ultra Rare or better (lowest %d)" % lowest)
	section("The loot debug overlay (F10)")
	var overlay_script: GDScript = load("res://scripts/floors/floor_loot_overlay.gd")
	overlay_script.toggle(level)
	await process_frame
	var overlay: Node = level.get_node_or_null("LootOverlay")
	var text: String = overlay.text.get_parsed_text() if overlay else ""
	var first: Node = locked_boxes[0]
	check(overlay != null and "FLOOR 6" in text and "Rare and above ×1.6" in text and ("Room %d · Locked" % locked_room.id) in text
		and "at least Ultra Rare" in text and first.rolled_items.all(func(it: RefCounted) -> bool: return it.data.display_name in text),
		"F10 shows the floor's depth, then every room's rolls with its rules (the Locked room's container: %s)" % [first.rolled_items.map(func(it: RefCounted) -> String: return it.data.display_name)])
	var totals := 0
	for box: Node in boxes:
		totals += box.rolled_items.size()
	check(text.begins_with("LOOT ROLLS") and "Rolled: Common" in text, "with the totals by rarity")
	overlay_script.toggle(level)
	await process_frame
	check(level.get_node_or_null("LootOverlay") == null, "F10 again closes it")
	level.queue_free()
	await process_frame


## A seed whose floor `floor_number` has a Locked room.
func _seed_with_locked(floor_number: int) -> int:
	for run_seed in range(1, 200):
		if not generator.plan(run_seed, floor_number, "pmc").of_type("locked").is_empty():
			return run_seed
	return 1
