extends "res://tests/test_base.gd"
## E19c (docs/plan/E19_floor_descent.md): loot by depth on generated floors, the tier keys and the special
## rooms' content (DESIGN.md §5.3, §6.2). floor_loot.json and its check; the tier multipliers on
## Rare-and-above rolls on top of the container's and the room type's; the room minimums (Treasure at
## least Rare, Locked at least Ultra Rare) and the Secret room's Legendary chance on any floor; the
## themes' item groups; the seeded simulation producing the Legendary table (nearly impossible on 1-4,
## rare on 5-8, realistic on 9-12) written in DESIGN; a built floor's containers rolling what the plan
## says, and the loot overlay (F10) showing them. The tier keys (items with uses, a tier's locked doors
## taking its key, one use; Lab Zero's keycard; bosses' key drops, Zoya selling them at LL3-4, found in
## raid by rarity); the Wandering Trader's prices (never a resale profit: buying from him and selling to
## him or any trader, his buy prices never above the best trader's, barters), buying, selling and
## bartering with exact money and the trade panel; the floor events from floor 3 (seeded, their rooms
## and times); on one built floor: the Supply crates, a loot room's valuables chest, the Challenge fight and its
## reward chest, the locked door and its key, the trader's panel and the events going off.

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
	_keys()
	_trader_prices()
	_events_data()
	await _special_floor()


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
	broken.containers.valuables = "no_such_chest"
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
		# 1.4: Lab Zero's groups (stims, intel, top-tier gear) are common everywhere, and the retired keycards (E19d) were intel too.
		check(own > others * 1.4, "%s floors favour their item groups: %s of loose loot against %s elsewhere" % [theme, shares[theme].get_slice(" vs ", 0), shares[theme].get_slice(" vs ", 1)])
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
## spot on them (containers, loose loot, Supply crates, the loot rooms' valuables chests, the Challenge reward chest, a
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
							and item_rolled.data.category != TICKET and not item_rolled.data.has_tag("special"):  # Own odds (E21a).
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


const TIER_KEYS := {4: "foundry_office_key", 6: "pinewood_cabin_key", 8: "bayside_villa_key", 10: "megamall_security_key", 12: "lab_keycard"}


func _keys() -> void:
	section("Keys per tier")
	var config: GDScript = load("res://scripts/floors/floor_config.gd")
	var last_rarity := -1
	var last_weight := 99.0
	var names := []
	var ordered := true
	for floor_number: int in TIER_KEYS:
		var id: String = TIER_KEYS[floor_number]
		var data: Resource = db.get_item(id)
		check(str(config.tier_of(floor_number).get("key", "")) == id and data != null and data.category == 11 and int(data.stats.get("uses", 0)) >= 2,
			"floors %s open with the %s, a key with %d uses" % [config.tier_of(floor_number).floors, data.display_name if data else id, int(data.stats.get("uses", 0)) if data else 0])
		names.append(data.display_name)
		ordered = ordered and data.rarity >= last_rarity and data.loot_weight <= last_weight
		last_rarity = data.rarity
		last_weight = data.loot_weight
		var plan: RefCounted = generator.plan(3, floor_number, "pmc")
		var doors: Array = plan.doors.filter(func(door: Dictionary) -> bool: return door.kind == "locked")
		check(not doors.is_empty() and doors.all(func(door: Dictionary) -> bool: return door.key == id), "floor %d's locked door needs the %s" % [floor_number, data.display_name])
	check("Foundry office key" in names and "Bayside villa key" in names, "the Foundry office key and the Bayside villa key among them: %s" % [names])
	check(ordered, "deeper tiers' keys are rarer in loot (rarity up, loot weight down)")
	for floor_number in [1, 2, 3, 5]:
		check(generator.plan(3, floor_number, "pmc").of_type("locked").is_empty(), "no Locked Key Room on floor %d" % floor_number)
	var holders := ["res://data/loot_tables/jacket.tres", "res://data/loot_tables/safe.tres", "res://data/loot_tables/filing_cabinet.tres"]
	for id: String in TIER_KEYS.values():
		var data: Resource = db.get_item(id)
		check(holders.any(func(path: String) -> bool: return load(path).candidates(data.rarity).has(data)), "the %s turns up in raid (a jacket, safe or filing cabinet)" % data.display_name)
	var counts := {}
	for floor_number in [2, 5, 10, 12]:
		var own := 0
		var next := 0
		var tier_key := str(config.tier_of(floor_number).get("key", ""))
		var next_key: String = floor_loot.next_key(floor_number)
		for run_seed in 400:
			var dropped: Array = floor_loot.boss_keys(generator.plan(run_seed + 1, floor_number, "pmc"))
			own += 1 if tier_key != "" and tier_key in dropped else 0
			next += 1 if next_key != "" and next_key in dropped else 0
		counts[floor_number] = [own, next, next_key]
	check(counts[2][2] == "foundry_office_key" and counts[2][0] == 0 and counts[2][1] > 60 and counts[2][1] < 140,
		"Customs' boss carries the Foundry office key about a quarter of the time: %s in 400" % counts[2][1])
	check(counts[5][2] == "bayside_villa_key" and counts[5][0] > 20 and counts[5][0] < 70 and counts[5][1] > 60 and counts[5][1] < 140,
		"Pinewood's boss carries its own key about 1 in 10 and the Bayside villa key about 1 in 4: %s" % [counts[5]])
	check(counts[10][2] == "lab_keycard" and counts[12][2] == "" and counts[12][1] == 0, "Megamall's boss may carry the Lab Zero keycard; the bottom has no next key: %s" % [counts])
	var trading: GDScript = load("res://scripts/progression/trading.gd")
	var offers: Array = trading.offers("zoya").get("buy", [])
	for id: String in TIER_KEYS.values():
		var offer: Array = offers.filter(func(o: Dictionary) -> bool: return o.item == id)
		check(offer.size() == 1 and int(offer[0].get("ll", 1)) >= 3, "Auntie Zoya sells the %s at high loyalty (LL%s)" % [id, offer[0].get("ll", 1) if not offer.is_empty() else "-"])
	check(trading.problems().is_empty(), "the offers pass the trading rules (no resale profit, loyalty by rarity): %s" % [trading.problems()])
	var inventory: RefCounted = gs.pmc_loadout()
	var worn: RefCounted = item("lab_keycard")
	worn.charges = 1.0
	inventory.pockets.add(item("lab_keycard"))
	inventory.pockets.add(worn)
	var level_script: GDScript = load("res://scripts/floors/floor_level.gd")
	check(level_script._find_item(inventory, "lab_keycard") == worn, "going down to floor 11 takes the most worn Lab Zero keycard you carry")


## A few items of every kind, for the trader's prices.
const PRICE_SAMPLE := ["bolts", "gpu", "ak_74n", "bandage", "salewa", "gold_chain", "bitcoin", "ledx", "intel_folder", "foundry_office_key"]


func _trader_prices() -> void:
	section("The Wandering Trader's prices: never a resale profit")
	var trader_script: GDScript = load("res://scripts/floors/wandering_trader.gd")
	var selling: GDScript = load("res://scripts/progression/selling.gd")
	var stock_script: GDScript = load("res://scripts/progression/trader_stock.gd")
	check(trader_script.problems().is_empty(), "wandering_trader.json has no problems: %s" % [trader_script.problems()])
	var broken: Dictionary = trader_script.data().duplicate(true)
	broken.sell_markup = 0.9
	broken.buy_share = 1.1
	broken.barters.markup = 1.0
	var found: Array = trader_script.problems_of(broken)
	check(found.size() >= 3, "a broken copy is caught (markup below 1, a buy share of 1 or more): %s" % [found])
	var wanted: float = stock_script.wanted_multiplier()
	var bad := []
	var checked := 0
	var items_to_price := []
	for id: String in PRICE_SAMPLE:
		if db.has_item(id):
			items_to_price.append(item(id))
	for floor_number in [3, 7, 11]:
		var plan: RefCounted = generator.plan(17, floor_number, "pmc")
		var trader: RefCounted = trader_script.make(plan, 1)
		check(trader.stock.size() >= 5 and trader.stock.size() <= 7 and trader.stock.all(func(o: Dictionary) -> bool: return o.item.data.rarity >= 1),
			"floor %d: he sells 5-7 items, Uncommon or better (%d)" % [floor_number, trader.stock.size()])
		var again: RefCounted = trader_script.make(plan, 1)
		check(again.stock.map(func(o: Dictionary) -> String: return o.item.data.id) == trader.stock.map(func(o: Dictionary) -> String: return o.item.data.id)
			and again.barters.size() == trader.barters.size(), "his goods are seeded by the run, the floor and his room")
		for offer: Dictionary in trader.stock:
			items_to_price.append(offer.item)
			if int(offer.price) != trader_script.sell_price(offer.item):
				bad.append("%s price %d" % [offer.item.data.id, offer.price])
		for barter: Dictionary in trader.barters:
			var goods_value: int = selling.best_resale(item(barter.good)) * int(barter.count)
			if float(goods_value) < selling.best_resale(barter.item) * wanted * float(trader_script.data().barters.markup) or int(barter.count) > int(trader_script.data().barters.max_count):
				bad.append("barter %s for %d× %s" % [barter.item.data.id, barter.count, barter.good])
	for it: RefCounted in items_to_price:
		checked += 1
		var price: int = trader_script.sell_price(it)
		var top: int = selling.best_resale(it)
		var pays: int = trader_script.buy_price(it)
		var best: int = trader_script.best_trader_price(it)
		if price <= ceili(top * wanted) or pays > best or pays >= price:
			bad.append("%s: his price %d, any trader at most %d (×%.1f Wanted), he pays %d, the best trader %d" % [it.data.id, price, top, wanted, pays, best])
	check(bad.is_empty() and checked >= 15, "for %d items his price is above what any trader would ever pay (a Wanted bonus included), and what he pays is at most the best trader's and below his price: %s" % [checked, bad])
	check(is_equal_approx(trader_script.markup(), 1.3) and is_equal_approx(trader_script.buy_share(), 0.7), "a 30% markup on what he sells, 70% of the best trader's price for what he buys")


func _events_data() -> void:
	section("Floor events from floor 3 (seeded)")
	var early := 0
	var airdrops := 0
	var caches := 0
	var wrong := []
	var rule: Dictionary = floor_loot.data().events
	for run_seed in 300:
		for floor_number in [1, 2]:
			early += floor_loot.events(generator.plan(run_seed + 1, floor_number, "pmc")).size()
		var plan: RefCounted = generator.plan(run_seed + 1, 5, "pmc")
		var events: Array = floor_loot.events(plan)
		for event: Dictionary in events:
			airdrops += 1 if event.kind == "airdrop" else 0
			caches += 1 if event.kind == "cache" else 0
			var room: Dictionary = plan.rooms[event.room]
			if not room.type in ["combat", "loot"] or int(room.distance) < 2 or float(event.time) < float(rule.window[0]) or float(event.time) > float(rule.window[1]):
				wrong.append(event)
		if events.size() == 2 and events[0].room == events[1].room:
			wrong.append(events)
		if run_seed < 20 and str(floor_loot.events(generator.plan(run_seed + 1, 5, "pmc"))) != str(events):
			wrong.append("not seeded")
	check(early == 0, "no floor events on floors 1-2")
	check(airdrops > 75 and airdrops < 135 and caches > 60 and caches < 120, "from floor 3: an airdrop on about 35%% of floors, a weapon cache on about 30%% (%d and %d in 300)" % [airdrops, caches])
	check(wrong.is_empty(), "each in a Combat or Loot room two or more doors from Start (not the same one), %d-%d s into the floor: %s" % [rule.window[0], rule.window[1], wrong.slice(0, 3)])


## A floor-4 seed with every special room and both events (a Locked room is always there on floor 4).
## The locked door's key label (DESIGN.md §13.9; plan E22c): small, and wherever the camera puts the door
## on a 1920 x 1080 screen it sits inside the screen and clear of the HUD's fixed panels, over the doorway
## when nothing's in the way.
func _key_label(level: Node3D, door: Node3D, player: Node3D) -> void:
	var size_before := root.size
	root.size = Vector2i(1920, 1080)
	var camera: Camera3D = level.get_node("Camera3D")
	var hud: Node = level.get_node("HUD")
	var label: Label = door._key_label
	camera.set_process(false)
	camera.set_physics_process(false)
	player.global_position = door.global_position + door.global_basis.z * 1.5
	player.reset_physics_interpolation()
	await physics_frame
	await process_frame
	await process_frame
	var screen: Rect2 = level.get_viewport().get_visible_rect()
	var over: Vector3 = door.global_position + Vector3.UP * (door.height + door.get_script().KEY_LABEL_RISE)
	var distance := camera.global_position.distance_to(over)
	var bad: Array[String] = []
	var over_door := false
	for share: Vector2 in [Vector2(0.1, 0.93), Vector2(0.18, 0.75), Vector2(0.5, 0.97), Vector2(0.9, 0.93), Vector2(0.08, 0.05), Vector2(0.93, 0.06), Vector2(0.5, 0.5)]:
		var pixel := screen.position + screen.size * share
		camera.global_position = over - camera.project_ray_normal(pixel) * distance
		camera.reset_physics_interpolation()
		await process_frame
		await process_frame
		label.visible = true
		door._place_key_label()
		var rect := Rect2(label.position, label.size)
		var panels: Array[Rect2] = hud.panel_rects()
		if not screen.encloses(rect) or panels.any(func(panel: Rect2) -> bool: return panel.intersects(rect)):
			bad.append("the door at %s: the label at %s" % [pixel, rect])
		if share == Vector2(0.5, 0.5):
			over_door = Vector2(rect.get_center().x, rect.end.y).distance_to(pixel) < 2.0
	check(label.get_theme_font_size("font_size") <= 24 and label.size.y < 48.0, "the key label is small (%d px text, %.0f px tall)" % [label.get_theme_font_size("font_size"), label.size.y])
	check(bad.is_empty(), "wherever the door is on screen (by each corner, under the HUD's panels), its label is on screen and off them: %s" % [bad])
	check(over_door, "and over the doorway when nothing's in the way")
	camera.set_process(true)
	camera.set_physics_process(true)
	root.size = size_before
	await process_frame


func _rich_seed(floor_number: int) -> int:
	for run_seed in range(1, 4000):
		var plan: RefCounted = generator.plan(run_seed, floor_number, "pmc")
		var kinds: Array = floor_loot.events(plan).map(func(e: Dictionary) -> String: return e.kind)
		if not plan.of_type("challenge").is_empty() and not plan.of_type("trader").is_empty() and not plan.of_type("treasure").is_empty() \
				and "airdrop" in kinds and "cache" in kinds:
			return run_seed
	return -1


func _special_floor() -> void:
	section("On a built floor: Supply, Treasure, the locked door, the trader, the Challenge, the events")
	var run_seed := _rich_seed(4)
	check(run_seed > 0, "a floor-4 seed with every special room and both events (%d)" % run_seed)
	gs.raid = {"seed": run_seed, "floor": 4, "floor_side": "pmc"}
	gs.roubles = 2000000
	var level: Node3D = load("res://maps/floor.tscn").instantiate()
	root.add_child(level)
	for i in 30:
		await physics_frame
	_calm_all()
	var player: Node3D = level.player_node()
	var plan: RefCounted = level.plan
	var messages := []
	player.action_blocked.connect(func(text: String) -> void: messages.append(text))
	# Supply: food, ammo and meds by depth.
	var supply: Node = level.rooms[plan.of_type("supply")[0].id]
	var crates: Array = supply.boxes.filter(func(box: Node) -> bool: return box.name.begins_with("Box_supply"))
	var kinds := {"fridge": [8], "ammo_crate": [1], "medical_crate": [7]}
	var fine := crates.size() >= 2
	for box: Node in crates:
		var allowed: Array = kinds.get(box.container.id, [])
		fine = fine and not allowed.is_empty() and box.rolled_items.all(func(it: RefCounted) -> bool: return it.data.category in allowed or it.data.group == "Medical supply" or it.data.category == FIGURE)
	check(fine, "the Supply room's crates hold food, ammo and meds (%s)" % [crates.map(func(box: Node) -> String: return box.container.id)])
	check(floor_loot.supply_extra(4) == 1 and floor_loot.supply_extra(12) == 3 and floor_loot.supply_extra(3) == 0, "a Supply crate rolls one more item every 4 floors")
	# A loot (Treasure) room's valuables chest (E21c: it replaced the Treasure chest): 2-5 valuables and junk,
	# a scratch ticket on the side now and then, never a special weapon (that's the center chest's).
	var treasure: Node = level.rooms[plan.of_type("treasure")[0].id]
	var valuable_groups := ["Jewelry", "Tech", "Intel", "Currency", "Collectibles", "Electronics"]
	var chest_items: Array = treasure.chest.rolled_items if treasure.chest != null else []
	var plain: Array = chest_items.filter(func(it: RefCounted) -> bool: return it.data.group in valuable_groups)
	check(treasure.chest != null and treasure.chest.container.id == "valuables_chest" and plain.size() >= 2 and plain.size() <= 5
		and chest_items.all(func(it: RefCounted) -> bool: return it.data.group in valuable_groups or it.data.category == FIGURE or it.data.id.begins_with("ticket_")),
		"the loot room's valuables chest holds 2-5 valuables (a ticket or figure aside, no special weapon): %s" % [chest_items.map(func(it: RefCounted) -> String: return it.data.id)])
	# The locked door and its key.
	var locked_room: Node = level.rooms[plan.of_type("locked")[0].id]
	var door: Node = null
	for each: Node in locked_room.doors:
		if each.locked:
			door = each
	check(door != null and door.key_id == "foundry_office_key" and door._key_label != null and "NEEDS: FOUNDRY OFFICE KEY" == door._key_label.text,
		"the locked door needs the Foundry office key and says so over the doorway")
	await _key_label(level, door, player)
	door.interact(player)
	check(door.locked and "Locked: needs the Foundry office key" in messages.back(), "without the key it stays shut, saying why: %s" % [messages.back()])
	var key: RefCounted = item("foundry_office_key")
	player.inventory.pockets.add(key)
	door._viewer = player
	check("Unlock with the Foundry office key" == door.interact_text(), "with it on you the prompt names it")
	door.interact(player)
	check(not door.locked and int(key.charges) == 3 and "3 uses left" in messages.back(), "F opens it for one use of the key (3 of 4 left): %s" % messages.back())
	# The Wandering Trader: buy, sell, barter, through his panel.
	for grid in player.inventory.ammo_grids():  # Room for what the trader sells.
		for it in grid.items.duplicate():
			grid.remove(it)
	player.inventory.unequip("backpack")  # And an empty big pack, whatever this seed's trader has (a plate carrier).
	player.inventory.equip("backpack", item("pack_pilgrim"))
	var stand: Node = level.rooms[plan.of_type("trader")[0].id].trader_stand
	check(stand != null and stand.trader.stock.size() >= 5 and stand.interact_text() == "Trade with the wandering trader", "the trader stands in his room with his goods")
	var panel_script: GDScript = load("res://scripts/ui/wandering_trader_panel.gd")
	var panel: Node = panel_script.open(stand, player)
	await process_frame
	check(paused and panel.visible and panel.exclusive, "F opens his trade panel over the paused raid, modal")
	var first_row: Node = panel.buy_rows.get_child(0)
	var buy_button: Button = first_row.get_child(2)
	check(panel.gui_get_focus_owner() == buy_button, "the focus is on the first BUY")
	var offer: Dictionary = stand.trader.stock[0]
	var shown: String = first_row.get_child(1).text
	var before: int = gs.roubles
	buy_button.pressed.emit()
	var bought: RefCounted = offer.item
	check(gs.roubles == before - int(offer.price) and shown == load("res://scripts/ui/ui_format.gd").money(int(offer.price)) and offer.sold
		and player.inventory.holder_of(bought) != null and bought.brought_in and not bought.fir and not bought.fir_pending,
		"BUY takes exactly the price shown (%s) and puts the item on you, not found in raid" % shown)
	check(stand.trader.buy(0, player.inventory) == "Sold" and gs.roubles == before - int(offer.price), "it's sold: buying it again does nothing")
	gs.roubles = 10
	check(stand.trader.buy(1, player.inventory).begins_with("Not enough roubles") and not stand.trader.stock[1].sold and gs.roubles == 10, "without the money he refuses")
	gs.roubles = 2000000
	var loot: RefCounted = item("gpu")
	player.inventory.add(loot)
	panel.refresh()
	var sell_row: Node = null
	for row: Node in panel.sell_rows.get_children():
		if row.get_child_count() == 3 and row.get_child(0).text == loot.data.display_name:
			sell_row = row
	var pays: int = load("res://scripts/floors/wandering_trader.gd").buy_price(loot)
	before = gs.roubles
	check(sell_row != null and sell_row.get_child(1).text == load("res://scripts/ui/ui_format.gd").money(pays), "SELL shows what he pays for your graphics card")
	if sell_row:
		sell_row.get_child(2).pressed.emit()
	check(gs.roubles == before + pays and player.inventory.holder_of(loot) == null, "SELL pays exactly that and takes it")
	var secure: RefCounted = player.inventory.equipment.get("secure")
	if secure:
		var hidden_item: RefCounted = item("gold_chain")
		secure.contents.add(hidden_item)
		check(load("res://scripts/floors/wandering_trader.gd").sell_block_reason(hidden_item, player.inventory).begins_with("Take it out of your secure"), "nothing out of the secure container")
	if not stand.trader.barters.is_empty():
		var barter: Dictionary = stand.trader.barters[0]
		check(stand.trader.barter(0, player.inventory).begins_with("Needs"), "a barter wants its goods first")
		var good_data: Resource = db.get_item(barter.good)
		if good_data.max_stack >= int(barter.count):
			player.inventory.add(item(barter.good, int(barter.count)))
		else:
			for i in int(barter.count):
				player.inventory.add(item(barter.good))
		var had: int = player.inventory.count_of(barter.good)
		var reason: String = stand.trader.barter(0, player.inventory)
		check(reason == "" and player.inventory.count_of(barter.good) == had - int(barter.count) and player.inventory.holder_of(barter.item) != null and barter.item.brought_in,
			"then it takes exactly %d× %s for the %s: %s" % [barter.count, barter.good, barter.item.data.id, reason])
	panel.get_ok_button().pressed.emit()
	await process_frame
	check(not paused and level.get_node_or_null("TraderPanel") == null, "CLOSE shuts it and the raid goes on")
	# The Challenge.
	var challenge_room: Node = level.rooms[plan.of_type("challenge")[0].id]
	var challenge: Node = challenge_room.challenge
	var reward: Node = challenge_room.chest
	check(challenge != null and reward != null and reward.sealed and reward.grid.items.is_empty(), "the Challenge room's reward chest is sealed and empty until it's beaten")
	var config: GDScript = load("res://scripts/floors/floor_config.gd")
	var harder := range(1, 13).all(func(f: int) -> bool:
		var row: Dictionary = config.scaling(f)
		var size: int = challenge.wave_size(1, f)
		return size > int(row.enemies[1]) and float(challenge.guards_in(size, f)) / size > float(row.guard_share))
	check(harder and float(floor_loot.data().challenge.health) > 1.0, "its waves are harder than the floor on every floor: more enemies than a Combat room (%d on floor 4, %d on floor 12), more of them boss guards, more health" % [
		challenge.wave_size(1, 4), challenge.wave_size(1, 12)])
	challenge.wave_started.connect(func(_number: int, bots: Array) -> void:
		for bot in bots:
			bot.ai_enabled = false)
	_calm_all()
	player.global_position = challenge_room.spots.Plate[0]
	await wait(0.5)
	_calm_all()
	var held: bool = challenge_room.doors.all(func(d: Node) -> bool: return d.locked or d.held_reason != "")
	check(challenge.active and challenge.wave == 1 and challenge.alive().size() == challenge.wave_size(1, 4) and held,
		"stepping on the plate seals the room and the first wave comes (%d enemies)" % challenge.alive().size())
	for bot in challenge.spawned:
		bot.ai_enabled = false
	var sizes := [challenge.alive().size()]
	for wave in range(2, challenge.wave_count() + 1):
		for bot in challenge.alive():
			bot.die()
		await wait(float(floor_loot.data().challenge.gap) + 0.3)
		_calm_all()
		sizes.append(challenge.alive().size())
	check(challenge.wave == challenge.wave_count() and not challenge.done and sizes[1] > sizes[0], "the next waves come once each is dead, bigger: %s" % [sizes])
	var wave_table: GDScript = load("res://scripts/floors/wave_table.gd")
	check(challenge.wave_ids.size() == challenge.wave_count() and challenge.wave_ids.all(func(id: String) -> bool: return wave_table.fits(wave_table.find(id), 4, plan.theme, "challenge")),
		"each wave is a challenge wave file for the floor (data/waves): %s" % [challenge.wave_ids])
	for bot in challenge.alive():
		bot.die()
	await wait(0.3)
	var reward_spot: Dictionary = floor_loot.spots(plan).filter(func(spot: Dictionary) -> bool: return spot.kind == "reward")[0]
	var expected: Array = floor_loot.roll_spot(reward_spot).map(func(it: RefCounted) -> String: return it.data.id)
	check(challenge.done and challenge_room.doors.all(func(d: Node) -> bool: return d.held_reason == "") and not reward.sealed and reward.rolled_items.size() >= 4
		and reward.rolled_items.filter(func(it: RefCounted) -> bool: return it.data.category != FIGURE).map(func(it: RefCounted) -> String: return it.data.id) == expected,
		"beat the last wave: the doors open and the reward chest unseals with 4-6 items, its seeded roll: %s" % [expected])
	check(reward.rolled_items.all(func(it: RefCounted) -> bool: return it.data.rarity >= RARE or it.data.category == FIGURE or it.data.has_tag("special")),
		"all Rare or better (the special weapon has its own odds, E21a)")
	# The events.
	var events_node: Node = level.get_node("RaidEvents")
	var planned: Array = floor_loot.events(plan)
	var cache_event: Dictionary = planned.filter(func(e: Dictionary) -> bool: return e.kind == "cache")[0]
	var cache: Node = level.rooms[cache_event.room].event_boxes[0] if not level.rooms[cache_event.room].event_boxes.is_empty() else null
	check(cache != null and cache.sealed and events_node.events.is_empty(), "the weapon cache stands sealed in its room from the start")
	var controller: Node = level.get_node("Raid")
	controller.elapsed = 400.0
	await wait(0.3)
	var cache_spot: Dictionary = floor_loot.spots(plan).filter(func(spot: Dictionary) -> bool: return spot.kind == "cache")[0]
	var fit_grid: RefCounted = load("res://scripts/inventory/inventory_grid.gd").new(floor_loot.container(str(cache_spot.container)).grid_size, &"loot")
	var cache_items: Array = floor_loot.roll_spot(cache_spot).filter(func(it: RefCounted) -> bool: return it.data.has_tag("special") or fit_grid.add(it)) \
		.map(func(it: RefCounted) -> String: return it.data.id)  # What doesn't fit the crate is skipped, as on the maps.
	check(events_node.events.size() == 2 and cache and not cache.sealed and cache.rolled_items.filter(func(it: RefCounted) -> bool: return it.data.category != FIGURE)
		.map(func(it: RefCounted) -> String: return it.data.id) == cache_items, "at its time on the floor it opens, holding its seeded roll with the floor's rules")
	var hud: Node = level.get_node_or_null("HUD")
	check(hud != null and ("AIRDROP" in hud.announcement() or "WEAPON CACHE" in hud.announcement()), "announced on the HUD: %s" % (hud.announcement() if hud else ""))
	var drop: Dictionary = events_node.events.filter(func(e: Dictionary) -> bool: return e.kind == "airdrop")[0]
	await wait(9.6)
	check(drop.ready and drop.box and not drop.box.sealed and drop.box.global_position.distance_to(plan.room_centre(drop.room)) < 0.5 and drop.box.rolled_items.size() >= 1,
		"the airdrop comes down into its room and can be searched")
	level.queue_free()
	await process_frame


## Every bot's AI off (nobody shoots while the test walks about).
func _calm_all() -> void:
	for bot in root.get_tree().get_nodes_in_group("bots"):
		bot.ai_enabled = false
