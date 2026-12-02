extends "res://tests/test_base.gd"
## The hideout (DESIGN.md §9): every station's data and the loader's checks (a broken copy for each
## rule), rules.json and the cosmetics; loading saves from before the hideout's real-time state (version
## 16) with their levels kept; handing items over; builds and crafts in real time, also while the game is
## closed (a save loaded later); generator fuel and power (half-speed crafts, the fuel running out while
## closed); the Bitcoin Farm, the Water Collector, the Gym, the Intelligence Center (Scav cooldown,
## insurance price and return time), Security's scouting of the floors, the Shooting Range's practice raid; cosmetics;
## the needed-for icon and its hover text; the HIDEOUT screen through its buttons (headless); and
## DESIGN.md §9's table of every level, generated from the data.

const NOW := 1_000_000.0
const HOUR := 3600.0

var hideout: GDScript
var work: GDScript


func run() -> void:
	hideout = load("res://scripts/progression/hideout.gd")
	work = load("res://scripts/progression/hideout_work.gd")
	_data()
	_loader()
	_migration()
	_handover()
	_builds()
	_crafts()
	_fuel()
	_farm()
	_water()
	_gym()
	_intelligence()
	_security()
	_shooting_range()
	_cosmetics()
	await _icon()
	await _screen()
	_design_table()
	work.now_override = -1.0


## Gives `amount` of `id` to the stash, found in raid or not.
func _give(id: String, amount := 1, found := false) -> void:
	for i in amount:
		var piece := item(id)
		piece.fir = found
		gs.stash.add(piece)


## Moves the hideout clock on `minutes` and brings it up to date.
func _later(minutes: float) -> void:
	work.now_override += minutes * 60.0
	work.update()


## A station built to `at_level` at once (for the checks that need it).
func _built(id: String, at_level := 1) -> Dictionary:
	gs.hideout[id] = at_level
	return hideout.find(id)


func _requirement(id: String, count: int, fir: bool) -> RefCounted:
	return load("res://scripts/progression/requirement.gd").from_dict({"item": id, "count": count, "fir": fir})


## A new BEAR profile at `when` with plenty of money.
func _profile(when := NOW) -> void:
	work.now_override = when
	fresh_profile()
	gs.roubles = 50_000_000


func _data() -> void:
	section("Every station's data")
	check(hideout.problems().is_empty(), "the hideout data has no problems (%s)" % str(hideout.problems()))
	var ids: Array = hideout.stations().map(func(station: Dictionary) -> String: return station.id)
	check(ids == hideout.ALL_STATIONS and ids.size() == 15, "all 15 stations (the Slot Machine since E15), in order (%s)" % str(ids))
	for station: Dictionary in hideout.stations():
		var levels: int = station.levels.size()
		if station.id == hideout.SLOT_MACHINE:  # Since E15: one level, there from the start, nothing to build.
			check(levels == 1 and hideout.start_level(station) == 1 and hideout.level(station) == 1, "the Slot Machine is there from the start, with nothing to build")
			continue
		check(levels == (4 if station.id == "stash" else 3), "%s has %d levels" % [station.name, levels])
		var times: Array = station.levels.map(func(entry: Dictionary) -> float: return float(entry.build_minutes))
		var rising := true
		for i in range(1, times.size()):
			rising = rising and times[i] > times[i - 1]
		var first: float = times[hideout.start_level(station)] if hideout.start_level(station) < times.size() else 0.0
		check(rising and first <= (60.0 if station.id == "stash" else 30.0) and times[-1] >= 150.0 and times[-1] <= 360.0,
			"%s builds in real time: minutes for the first level built, hours for the top (%s min)" % [station.name, str(times)])
		var fir := true
		for entry: Dictionary in station.levels.slice(1):
			for wanted: Dictionary in entry.get("requires", []):
				fir = fir and bool(wanted.get("fir", false))
		check(fir, "%s: every item from level 2 must be found in raid" % station.name)
	for id in ["water_collector", "bitcoin_farm"]:
		var caps: Array = hideout.find(id).levels.map(func(entry: Dictionary) -> int: return int(entry.produces.cap))
		check(caps[0] < caps[1] and caps[1] < caps[2], "the %s holds more each level (%s)" % [id, str(caps)])
	var slots: Array = hideout.find("generator").levels.map(func(entry: Dictionary) -> int: return int(entry.fuel_slots))
	var efficiency: Array = hideout.find("generator").levels.map(func(entry: Dictionary) -> float: return float(entry.fuel_efficiency))
	check(slots == [2, 4, 6] and efficiency == [1.0, 1.25, 1.5], "generator levels add fuel slots (%s) and efficiency (%s)" % [str(slots), str(efficiency)])
	var cards: Array = hideout.find("bitcoin_farm").levels.map(func(entry: Dictionary) -> int: return int(entry.card_slots))
	check(cards == [3, 6, 10] and hideout.find("bitcoin_farm").cards.item == "gpu", "the farm takes more graphics cards each level (%s)" % str(cards))
	var cooldown: Array = hideout.find("intelligence_center").levels.map(func(entry: Dictionary) -> float: return float(entry.scav_cooldown))
	check(cooldown == [0.9, 0.8, 0.7], "the Intelligence Center shortens the Scav cooldown more each level (%s)" % str(cooldown))
	check(hideout.find("bitcoin_farm").unpowered_rate == 0.0 and hideout.unpowered_rate(hideout.find("bitcoin_farm")) == 0.0
		and hideout.unpowered_rate(hideout.find("medstation")) == 0.5 and hideout.unpowered_rate(hideout.find("gym")) == 1.0,
		"without power the farm stops, crafts go at half speed, the Gym doesn't care")
	var needs_level := false
	var needs_loyalty := false
	for station: Dictionary in hideout.stations():
		for entry: Dictionary in station.levels:
			needs_level = needs_level or entry.has("player_level")
			needs_loyalty = needs_loyalty or entry.has("traders")
	check(needs_level and needs_loyalty, "some levels need a player level, some a trader's loyalty level")
	var crafts := 0
	for station: Dictionary in hideout.stations():
		crafts += hideout.all_crafts(station).size()
	check(crafts == 60 and hideout.all_crafts(hideout.find("lavatory")).size() == 7, "all 57 earlier crafts and the Lavatory's two new ones, and the Workbench's quest-gated one from E11 (%d)" % crafts)
	check(hideout.cosmetics().size() == 4 and hideout.plan_size() == Vector2i(32, 20) and hideout.craft_queue_size() == 3,
		"four cosmetics, a 32 x 20 plan, three crafts queued a station")


## problems() on a broken copy of the data: each rule caught.
func _loader() -> void:
	section("Loader checks")
	var original: Array = hideout._stations.duplicate(true)
	var cases := [
		["an unknown level key", func(all: Array) -> void: all[0].levels[0]["speed"] = 2, "unknown key \"speed\""],
		["no build time", func(all: Array) -> void: all[0].levels[1].erase("build_minutes"), "needs build_minutes"],
		["a level-2 item not found in raid", func(all: Array) -> void: all[0].levels[1].requires[0].erase("fir"), "must be found in raid"],
		["an item named twice", func(all: Array) -> void: all[0].levels[0].requires.append({"item": "fuel_can", "count": 1}), "names fuel_can twice"],
		["overlapping rooms", func(all: Array) -> void: all[1].room = [1, 1, 3, 3], "overlaps"],
		["a room off the plan", func(all: Array) -> void: all[0].room = [30, 0, 6, 5], "isn't inside"],
		["a missing station", func(all: Array) -> void: all.pop_back(), "no slot_machine station"],
		["a player level that doesn't exist", func(all: Array) -> void: all[0].levels[2].player_level = 999, "player_level 999"],
		["fuel on another station", func(all: Array) -> void: all[2]["fuel"] = {"fuel_can": 10}, "only the generator has fuel"],
		["a farm level without card slots", func(all: Array) -> void: _station(all, "bitcoin_farm").levels[1].erase("card_slots"), "needs \"card_slots\""],
		["a production cap of 0", func(all: Array) -> void: _station(all, "water_collector").levels[0].produces.cap = 0, "produces needs"],
		["a craft without a time", func(all: Array) -> void: _station(all, "medstation").levels[0].crafts[0].erase("minutes"), "needs minutes above 0"],
		["two crafts with one id", func(all: Array) -> void: _station(all, "workbench").levels[0].crafts[1].id = "bs_rounds", "an id no other craft has"],
		["scouting on the wrong station", func(all: Array) -> void: all[0].levels[0]["scouting"] = 1, "only the security station sets scouting"],
		["an insurance multiplier above 1", func(all: Array) -> void: _station(all, "intelligence_center").levels[0].insurance_price = 1.5, "insurance_price is a multiplier"],
		["generator efficiency going down", func(all: Array) -> void: all[0].levels[2].fuel_efficiency = 0.5, "never go down"],
	]
	for case: Array in cases:
		var copy: Array = original.duplicate(true)
		case[1].call(copy)
		hideout._stations.assign(copy)
		var found: Array = hideout.problems()
		check(found.any(func(problem: String) -> bool: return case[2] in problem), "%s is caught (%s)" % [case[0], str(found)])
	hideout._stations.assign(original)
	var cosmetics: Array = hideout._cosmetics.duplicate(true)
	hideout._cosmetics[1].slot = "lighting"
	check(hideout.problems().any(func(problem: String) -> bool: return "another cosmetic has it" in problem), "two cosmetics in one slot are caught")
	hideout._cosmetics.assign(cosmetics)
	check(hideout.problems().is_empty(), "the real data is back without problems")


func _station(all: Array, id: String) -> Dictionary:
	for station: Dictionary in all:
		if station.id == id:
			return station
	return {}


func _migration() -> void:
	section("Saves from before version 17")
	_profile()
	var old := {"version": 16, "profile": {"faction": "BEAR", "level": 9, "xp": 30000, "roubles": 250000,
		"hideout": {"stash": 2, "generator": 2, "medstation": 3, "lavatory": 2, "workbench": 1}},
		"stash": [{"id": "gpu", "x": 0, "y": 0}]}
	var result: Dictionary = sm.upgrade(old)
	check(int(result.version) == sm.SAVE_VERSION and sm.SAVE_VERSION >= 18, "a version 16 save comes up to the current version")
	work.now_override = NOW + 5.0 * HOUR
	gs.from_dict(old)
	check(gs.hideout == {"stash": 2, "generator": 2, "medstation": 3, "lavatory": 2, "workbench": 1, "slot_machine": 1},
		"every level it built is kept, and the Slot Machine is there (%s)" % str(gs.hideout))
	check(gs.stash.size == Vector2i(10, 40) and gs.stash.count_of("gpu") == 1, "the stash keeps its level-2 size and its items")
	var state: Dictionary = gs.hideout_state
	check(is_equal_approx(state.clock, NOW + 5.0 * HOUR) and state.builds.is_empty() and state.crafts.is_empty() and state.fuel.is_empty()
		and state.handed.is_empty() and state.cosmetics.is_empty(), "it starts with nothing handed over, building, crafting or fuelled, the clock at load")
	var saved: Dictionary = gs.to_dict()
	check(saved.profile.hideout_state is Dictionary and saved.profile.hideout_state.has("clock"), "the hideout state is saved")
	var junk := {"clock": "x", "handed": {"medstation": {"bandage": 2, "no_such_item": 4}, "no_such_station": {"bolts": 1}},
		"crafts": {"medstation": [{"id": "medkit", "output": {"item": "ai2_medkit", "count": 1}, "left": 50.0, "total": 300.0}, "junk"]},
		"cards": [{"id": "gpu"}, {"id": "no_such_item"}], "cosmetics": ["poster_wall", "no_such_cosmetic", "poster_wall"]}
	var clean: Dictionary = work.from_save(junk)
	check(clean.handed == {"medstation": {"bandage": 2}} and clean.crafts.medstation.size() == 1 and clean.crafts.medstation[0].left == 50.0
		and clean.cards.size() == 1 and clean.cosmetics == ["poster_wall"], "a damaged state is cleaned: unknown stations, items and cosmetics drop out")


func _handover() -> void:
	section("Handing items over")
	_profile()
	var generator: Dictionary = _built("generator")
	var level2: Array = hideout.requirements(hideout.next_level(generator))
	var cans: RefCounted = level2[0]
	check(cans.item_id == "fuel_can" and cans.count == 2 and cans.fir, "Generator level 2 wants 2 fuel cans found in raid")
	_give("fuel_can", 1, false)
	check(hideout.hand_over(generator, cans) == "You have none found in raid" and hideout.handed(generator, "fuel_can") == 0,
		"one that isn't found in raid doesn't count")
	_give("fuel_can", 1, true)
	check(hideout.hand_over(generator, cans) == "" and hideout.handed(generator, "fuel_can") == 1 and hideout.still_needed(generator, cans) == 1
		and gs.stash.count_of("fuel_can") == 1, "the found-in-raid one is handed over: 1 / 2, the other stays in the stash")
	check(hideout.upgrade(generator) == "Missing items", "the build can't start with items missing")
	_give("fuel_can", 3, true)
	check(hideout.hand_over(generator, cans) == "" and hideout.handed(generator, "fuel_can") == 2 and gs.stash.count_of("fuel_can") == 3,
		"handing over again takes only the one still needed")
	check(hideout.hand_over(generator, cans) == "All handed over", "then that item is done")
	gs.to_dict()
	var saved: Dictionary = gs.to_dict()
	gs.from_dict(saved)
	check(hideout.handed(generator, "fuel_can") == 2, "what's handed over is kept on the station through a save")
	_give("wires", 1, true)
	_give("pressure_gauge", 1, true)
	var roubles: int = gs.roubles
	check(hideout.upgrade(generator) == "" and hideout.is_building(generator) and gs.roubles == roubles and gs.stash.count_of("wires") == 0
		and gs.stash.count_of("fuel_can") == 3 and gs.hideout_state.handed.get("generator", {}).is_empty(),
		"BUILD hands over the rest you have and starts: the handed cans are used, the 3 in the stash kept")
	check(hideout.hand_over(generator, cans) == "Building", "nothing more is handed over while it builds")
	var medstation: Dictionary = hideout.find("medstation")
	gs.roubles = 1000
	_give("bandage", 2)
	check(hideout.upgrade(medstation) == "Not enough roubles" and search_count("bandage") >= 2, "the money is paid when the build starts")


func search_count(id: String) -> int:
	return load("res://scripts/progression/item_search.gd").count(id, false)


func _builds() -> void:
	section("Builds take real time, also while the game is closed")
	_profile()
	var lavatory: Dictionary = hideout.find("lavatory")
	_give("duct_tape")
	_give("toilet_paper")
	check(hideout.upgrade(lavatory) == "" and hideout.level(lavatory) == 0 and is_equal_approx(hideout.build_seconds_left(lavatory), 180.0),
		"the Lavatory's level 1 starts: 3 minutes to go")
	check(hideout.upgrade(lavatory).begins_with("Building: 3 min left"), "UPGRADE says it's building (%s)" % hideout.upgrade(lavatory))
	_later(1.0)
	check(hideout.level(lavatory) == 0 and is_equal_approx(hideout.build_seconds_left(lavatory), 120.0), "a minute later: 2 minutes left")
	var saved: Dictionary = gs.to_dict()
	work.now_override += 10.0 * HOUR
	gs.from_dict(saved)
	check(hideout.level(lavatory) == 1 and not hideout.is_building(lavatory), "closed for 10 hours: it finished meanwhile")
	var stash_station: Dictionary = hideout.find("stash")
	gs.trader_loyalty.bulat.level = 2
	for id in ["bolts", "screws"]:
		_give(id, 5, true)
	_give("duct_tape", 2, true)
	check(hideout.upgrade(stash_station) == "" and gs.stash.size == Vector2i(10, 30), "the Stash's level 2 starts building")
	saved = gs.to_dict()
	work.now_override += 41.0 * 60.0
	gs.from_dict(saved)
	check(gs.hideout.stash == 2 and gs.stash.size == Vector2i(10, 40), "loaded 41 minutes later, the stash has grown")
	var gym: Dictionary = hideout.find("gym")
	gs.level = 1
	gs.hideout.rest_space = 2
	gs.hideout.gym = 2
	check(hideout.upgrade(gym) == "Needs player level 12", "the Gym's level 3 needs player level 12")
	var clock: float = gs.hideout_state.clock
	work.now_override -= 2.0 * HOUR
	work.update()
	check(gs.hideout_state.clock == clock, "the clock never runs backwards")
	work.now_override += 2.0 * HOUR


func _crafts() -> void:
	section("Crafts: queued, real time, collected")
	_profile()
	var medstation: Dictionary = _built("medstation")
	var recipe: Dictionary = hideout.all_crafts(medstation)[2][1]  # Glucose shot, 5 minutes.
	check(recipe.id == "glucose_shot" and int(recipe.minutes) == 5, "the glucose shot takes 5 minutes")
	_give("empty_injector", 5)
	_give("sugar", 5)
	for i in 3:
		check(work.craft(medstation, recipe) == "", "craft %d is queued" % (i + 1))
	check(work.craft(medstation, recipe) == "The queue is full (3)" and search_count("empty_injector") == 2, "a fourth doesn't fit the queue; inputs went for three")
	_built("generator")
	gs.hideout_state.fuel.append({"item": "fuel_can", "left": 4.0 * HOUR})
	check(work.has_power(), "with fuel the generator powers the hideout")
	_later(4.0)
	check(work.ready(medstation).is_empty() and work.queue(medstation).size() == 3 and is_equal_approx(work.queue(medstation)[0].left, 60.0),
		"4 minutes in, the first has a minute left")
	_later(2.0)
	check(work.ready(medstation).size() == 1 and work.queue(medstation).size() == 2 and is_equal_approx(work.queue(medstation)[0].left, 240.0),
		"6 minutes in: one done, the next a minute in")
	var saved: Dictionary = gs.to_dict()
	work.now_override += 1.0 * HOUR
	gs.from_dict(saved)
	check(work.ready(medstation).size() == 3 and work.queue(medstation).is_empty(), "loaded an hour later, all three are done")
	var shots: int = gs.stash.count_of("glucose_shot")
	check(work.collect(medstation) == "" and gs.stash.count_of("glucose_shot") == shots + 3 and work.ready(medstation).is_empty(), "COLLECT puts the three in the stash")
	var fir := 0
	for each in gs.stash.items:
		if each.data.id == "glucose_shot" and each.fir:
			fir += 1
	check(fir == 3, "found in raid, as crafts always are")
	check(work.collect(medstation) == "Nothing to collect", "nothing left to collect")
	check(work.craft(medstation, recipe) == "", "another one queued")
	gs.hideout_state.power_on = false
	_later(5.0)
	check(work.ready(medstation).is_empty() and is_equal_approx(work.queue(medstation)[0].left, 150.0), "generator off: 5 minutes do half the work")
	gs.hideout_state.power_on = true
	_later(2.5)
	var filler := []
	while gs.stash.add(item("gold_bar")):
		filler.append(true)
	check(work.collect(medstation) == "No room in the stash" and work.ready(medstation).size() == 1, "with the stash full the craft waits")


func _fuel() -> void:
	section("Generator fuel and power")
	_profile()
	var generator: Dictionary = hideout.find("generator")
	check(work.add_fuel() == "Build the Generator first" and not work.has_power(), "no generator, no fuel slots, no power")
	_built("generator")
	check(work.add_fuel() == "You have no fuel", "fuel goes in from the stash")
	_give("fuel_can", 3)
	check(work.add_fuel() == "" and work.add_fuel() == "" and work.add_fuel() == "Every fuel slot is full" and gs.stash.count_of("fuel_can") == 1,
		"level 1 has two fuel slots")
	check(work.has_power() and is_equal_approx(work.fuel_seconds_left(), 8.0 * HOUR) and is_equal_approx(work.fuel_fraction(), 1.0),
		"two cans: 8 hours of power, the gauge full")
	_later(60.0)
	check(is_equal_approx(work.fuel_seconds_left(), 7.0 * HOUR) and gs.hideout_state.fuel.size() == 2 and is_equal_approx(gs.hideout_state.fuel[0].left, 3.0 * HOUR),
		"an hour later: 7 hours left, the first can burning")
	work.set_power(false)
	_later(120.0)
	check(not work.has_power() and is_equal_approx(gs.hideout_state.fuel[0].left, 3.0 * HOUR), "switched off: no power and no fuel burns")
	work.set_power(true)
	gs.hideout.generator = 3
	_later(60.0)
	check(is_equal_approx(gs.hideout_state.fuel[0].left, 3.0 * HOUR - HOUR / 1.5), "at level 3 fuel lasts ×1.5: an hour burns 40 minutes of a can")
	check(work.add_fuel() == "" and gs.hideout_state.fuel.size() == 3, "level 3 has more slots")
	var medstation: Dictionary = _built("medstation")
	_give("empty_injector", 1)
	_give("sugar", 1)
	work.craft(medstation, hideout.all_crafts(medstation)[2][1])
	gs.hideout_state.fuel.assign([{"item": "fuel_can", "left": 100.0}])  # 150 seconds of power at ×1.5.
	var saved: Dictionary = gs.to_dict()
	work.now_override += 250.0
	gs.from_dict(saved)
	check(gs.hideout_state.fuel.is_empty() and not work.has_power(), "closed while the fuel ran out: the generator is dry")
	check(is_equal_approx(work.queue(medstation)[0].left, 300.0 - 150.0 - 50.0), "the craft ran full speed while there was power, half speed after (%s)" % work.queue(medstation)[0].left)


func _farm() -> void:
	section("The Bitcoin Farm")
	_profile()
	var farm: Dictionary = hideout.find("bitcoin_farm")
	check(work.install_card() == "Build the Bitcoin Farm first", "no farm, no cards")
	_built("generator", 2)
	_built("bitcoin_farm")
	gs.hideout_state.fuel.assign([{"item": "fuel_can", "left": 1000.0 * HOUR}])
	check(work.install_card() == "You have no graphics card" and work.seconds_to_next("bitcoin_farm") == -1.0, "without cards it makes nothing")
	_give("gpu", 1, true)
	_give("gpu", 3, false)
	check(work.install_card() == "" and work.card_count() == 1 and gs.hideout_state.cards[0].fir == false, "a card goes in (one not found in raid first)")
	check(is_equal_approx(work.seconds_to_next("bitcoin_farm"), 24.0 * HOUR), "one card: a coin a day")
	check(work.install_card() == "" and work.install_card() == "" and work.install_card() == "Every card slot is full" and work.card_count() == 3,
		"level 1 takes three cards")
	check(is_equal_approx(work.production_speed("bitcoin_farm"), 1.5), "three cards: 1 + 2 × 0.25 = 1.5 times as fast")
	_later(16.0 * 60.0)
	check(work.production("bitcoin_farm").waiting == 1, "16 hours later a coin is waiting")
	var saved: Dictionary = gs.to_dict()
	work.now_override += 10.0 * 24.0 * HOUR
	gs.from_dict(saved)
	check(work.production("bitcoin_farm").waiting == 3, "ten days closed: it stops at its cap of three")
	var coins: int = gs.stash.count_of("bitcoin")
	check(work.collect_production("bitcoin_farm") == "" and gs.stash.count_of("bitcoin") == coins + 3 and work.production("bitcoin_farm").waiting == 0,
		"COLLECT puts the three coins in the stash")
	var fir: int = gs.stash.items.filter(func(each: RefCounted) -> bool: return each.data.id == "bitcoin" and each.fir).size()
	check(fir == 3, "found in raid")
	gs.hideout_state.fuel.clear()
	_later(48.0 * 60.0)
	check(work.production("bitcoin_farm").waiting == 0 and work.seconds_to_next("bitcoin_farm") == -1.0, "no power: the farm stops")
	var before: int = search_count("gpu")
	check(work.remove_card() == "" and work.card_count() == 2 and search_count("gpu") == before + 1, "a card comes back out into the stash")
	gs.hideout_state.cards.append({"id": "gpu", "fir": true})
	var fir_before: int = load("res://scripts/progression/item_search.gd").count("gpu", true)
	work.remove_card()
	check(load("res://scripts/progression/item_search.gd").count("gpu", true) == fir_before + 1, "as it went in: found in raid stays found in raid")


func _water() -> void:
	section("The Water Collector")
	_profile()
	_built("generator")
	_built("water_collector")
	gs.hideout_state.fuel.assign([{"item": "fuel_can", "left": 2.0 * HOUR}])
	var bottles: int = gs.stash.count_of("water_bottle")
	_later(120.0)
	check(work.production("water_collector").waiting == 1, "with power: a bottle every 2 hours")
	_later(240.0)
	check(work.production("water_collector").waiting == 2, "without power half as fast, up to its cap of 2")
	check(work.collect_production("water_collector") == "" and gs.stash.count_of("water_bottle") == bottles + 2, "collected into the stash")
	check(work.collect_production("water_collector") == "Nothing to collect", "then it's empty")


func _gym() -> void:
	section("The Gym")
	_profile()
	check(work.train("strength") == "Build the Gym first", "no Gym, no training")
	_built("gym")
	check(work.train("vitality") == "The Gym trains Strength or Endurance", "only Strength and Endurance")
	check(work.train("strength") == "" and is_equal_approx(gs.skills.strength.points, 30.0), "a session: 30 points, 30% of Strength level 1")
	check(work.train("endurance").begins_with("Rested in 8:00:00"), "the next one is 8 hours away")
	_later(8.0 * 60.0)
	gs.hideout.gym = 3
	check(work.train("endurance") == "" and is_equal_approx(gs.skills.endurance.points, 60.0), "at level 3 a session gives 60 points")
	check(work.train("strength").begins_with("Rested in 4:00:00"), "and comes round every 4 hours")


func _intelligence() -> void:
	section("The Intelligence Center")
	_profile()
	var insurance: GDScript = load("res://scripts/progression/insurance.gd")
	var scav: GDScript = load("res://scripts/raid/scav_runs.gd")
	var armor := item("slick_carrier")
	var base_price: int = insurance.price(armor)
	var base_cooldown: float = scav.cooldown_seconds()
	_built("generator")
	_built("intelligence_center")
	check(hideout.scav_cooldown_multiplier() == 1.0 and insurance.price(armor) == base_price, "built but without power: no bonus")
	gs.hideout_state.fuel.assign([{"item": "fuel_can", "left": 4.0 * HOUR}])
	check(is_equal_approx(hideout.scav_cooldown_multiplier(), 0.9) and is_equal_approx(scav.cooldown_seconds(), base_cooldown * 0.9),
		"with power: the Scav cooldown is 10% shorter")
	check(base_price == 33600 and insurance.price(armor) == 32000, "insurance costs 5%% less: %d, was %d" % [insurance.price(armor), base_price])
	gs.hideout.intelligence_center = 3
	gs.raid = {}
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	gs.insurance_pending.clear()
	insurance.schedule(items([armor]), rng)
	var due: float = float(gs.insurance_pending[0].due) - insurance.now()
	var hours: Array = insurance.insurer("bulat").return_hours
	check(due >= insurance.real_seconds(float(hours[0])) * 0.7 - 1.0 and due <= insurance.real_seconds(float(hours[1])) * 0.7 + 1.0,
		"at level 3 insured gear comes back in 70% of the time")
	check(is_equal_approx(hideout.insurance_price_multiplier(), 0.85) and is_equal_approx(hideout.scav_cooldown_multiplier(), 0.7), "and costs 15% less, the cooldown 30% shorter")
	gs.insurance_pending.clear()


## Security on the floors (plan E19d): each floor's report from the same plan the floor is built from,
## more by the station's level.
func _security() -> void:
	section("Security: scouting the floors")
	_profile()
	check(hideout.scout_floor(9, 3).is_empty() and hideout.scouting_line(hideout.scout_floor(9, 3)) == "", "no Security, no scouting")
	_built("security")
	var plan: RefCounted = load("res://scripts/floors/floor_generator.gd").plan(9, 3)
	var first: Dictionary = hideout.scout_floor(9, 3)
	check(first.boss == "Iron Matvei, the Furnace King" and int(first.doors) == int(plan.boss_room().distance) and first.theme == "foundry"
		and not first.has("pmcs") and not first.has("guards"), "level 1: the floor's boss and how many doors in its room is (%s)" % hideout.scouting_line(first))
	gs.hideout.security = 2
	check(int(hideout.scout_floor(9, 3).pmcs) == plan.rooms.filter(func(room: Dictionary) -> bool: return room.pmc_spawn).size()
		and not hideout.scout_floor(9, 3).has("guards"), "level 2: and its AI PMCs")
	gs.hideout.security = 3
	var full: Dictionary = hideout.scout_floor(9, 3)
	check(int(full.guards) == int(plan.boss_room().guards), "level 3: and the boss's guards, exactly the floor's (%d)" % int(full.guards))
	var line: String = hideout.scouting_line(full)
	check(line.begins_with("Floor 3 · Foundry: Iron Matvei, the Furnace King, %d doors in" % int(full.doors)) and ("%d Stoker" % int(full.guards)) in line
		and "AI PMC" in line, "one line: %s" % line)
	check(hideout.scout_floor(9, 3) == full, "the same seed and floor always scout the same")
	check(hideout.scout_floor(9, 13).is_empty(), "nothing below the bottom floor")


func _shooting_range() -> void:
	section("The Shooting Range")
	_profile()
	check(hideout.practice_raid().is_empty(), "no Shooting Range, no practice")
	_built("shooting_range")
	var raid: Dictionary = hideout.practice_raid()
	check(raid.map == "test_yard" and raid.practice and raid.side == "pmc" and raid.pmcs == 0 and raid.boss == false, "level 1: the Test Yard, Scavs only")
	check(raid.loadout != gs.inventory, "with a copy of your gear: nothing you own is at stake")
	gs.hideout.shooting_range = 3
	raid = hideout.practice_raid()
	check(not raid.has("pmcs") and raid.boss == true, "level 3: AI PMCs and the boss too")
	gs.raid = raid
	var controller: Node = load("res://scripts/raid/raid_controller.gd").new()
	check(controller.is_real_raid() and controller.is_practice() and not controller.counts_for_profile(), "the raid counts as practice: nothing reaches the profile")
	controller.free()
	gs.raid = {}


func _cosmetics() -> void:
	section("Cosmetics")
	_profile()
	check(hideout.cosmetic_block_reason("poster_wall") == "Missing items" and hideout.cosmetic_in("posters").is_empty(), "the poster wall wants junk")
	_give("toilet_paper", 2)
	_give("duct_tape", 1)
	var roubles: int = gs.roubles
	check(hideout.buy_cosmetic("poster_wall") == "" and gs.roubles == roubles - 20000 and hideout.cosmetic_in("posters").id == "poster_wall"
		and gs.stash.count_of("toilet_paper") == 0, "bought for 20,000 and the junk: the plan shows it")
	check(hideout.buy_cosmetic("poster_wall") == "Already done", "once")
	var saved: Dictionary = gs.to_dict()
	gs.from_dict(saved)
	check(hideout.has_cosmetic("poster_wall"), "it's saved")


func _icon() -> void:
	section("The needed-for icon")
	_profile()
	var uses: GDScript = load("res://scripts/progression/item_uses.gd")
	var draw: GDScript = load("res://scripts/ui/inventory/item_draw.gd")
	await process_frame
	check(uses.marker("pressure_gauge") == uses.Marker.NEEDED and uses.marker("pliers") == uses.Marker.USED and uses.marker("matches") == uses.Marker.NEEDED,
		"a hideout level needs pressure gauges; only crafts and barters take pliers; Market Day needs matches (E12)")
	var unused := ""
	for data: Resource in db.all_items():
		if uses.of(data.id).is_empty():
			unused = data.id
			break
	check(unused != "" and uses.marker(unused) == uses.Marker.NONE, "an item nothing takes has no icon (%s)" % unused)
	var gauge := item("pressure_gauge")
	var rect := Rect2(0, 0, 64, 64)
	var text: String = draw.tooltip_at(gauge, rect, draw.needed_icon_rect(rect).get_center())
	check("Hideout: Generator level 2 — 1 more, found in raid" in text and "Water Collector level 2" in text, "hovering the icon says what for and how many more (%s)" % text)
	_built("generator")
	_give("fuel_can", 1, true)
	hideout.hand_over(hideout.find("generator"), hideout.requirements(hideout.next_level(hideout.find("generator")))[0])
	await process_frame
	check("Hideout: Generator level 2 — 1 more, found in raid" in uses.needed_text("fuel_can"), "what's handed over counts: one more fuel can")
	gs.hideout.generator = 3
	gs.hideout.water_collector = 3
	gs.hideout.bitcoin_farm = 0
	await process_frame
	check(not "Generator" in uses.needed_text("pressure_gauge") and not "Water Collector" in uses.needed_text("pressure_gauge")
		and "Gym level 3" in uses.needed_text("pressure_gauge"), "built levels drop out (%s)" % uses.needed_text("pressure_gauge"))
	check(draw.tooltip(gauge).contains("Needed for:"), "the item's hover text still lists every use")


func _screen() -> void:
	section("The HIDEOUT screen")
	_profile(NOW)
	work.now_override = -1.0
	_give("fuel_can")
	var screen: Node = load("res://ui/hideout_screen.tscn").instantiate()
	root.add_child(screen)
	await frames(3)
	var map: Node = screen.find_child("Map", true, false)
	check(map.rooms.size() == 15, "the plan has a room for each station")
	for station: Dictionary in hideout.stations():
		(map.rooms[station.id] as Button).pressed.emit()
		await frames(1)
		var details: Node = screen.find_child("Details", true, false)
		if station.id == hideout.SLOT_MACHINE:  # Nothing to build (E15): the machine and the skins collection.
			check(screen.station() == station and details.find_child("OpenSlots", true, false) != null and details.find_child("OpenSkins", true, false) != null,
				"Slot Machine: its panel opens the machine and the skins")
			continue
		check(screen.station() == station and details.find_child("Level_1", true, false) != null and details.find_child("Build", true, false) != null,
			"%s: its panel shows the upgrade tree and BUILD" % station.name)
	(map.rooms["generator"] as Button).pressed.emit()
	await frames(1)
	(screen.find_child("Build", true, false) as Button).pressed.emit()
	await frames(2)
	check(hideout.is_building(hideout.find("generator")) and screen.find_child("BuildCountdown", true, false) != null, "BUILD starts the build and the countdown shows")
	screen.queue_free()
	await frames(1)


## DESIGN.md §9's table of every level, as the data has it: | Station | Level | Roubles | Items | Needs |
## Build | Gives |. The check fails while DESIGN.md says anything else (the expected table is written to
## user://hideout_table.md to paste in).
func _design_table() -> void:
	section("DESIGN.md's table of every level")
	var lines: Array[String] = ["| Station | Lvl | Roubles | Items (found in raid from level 2) | Needs | Build | Gives |", "|---|---|---|---|---|---|---|"]
	for station: Dictionary in hideout.stations():
		for entry: Dictionary in station.levels:
			var items := []
			for wanted: Dictionary in entry.get("requires", []):
				items.append("%s ×%d" % [db.get_item(wanted.item).display_name, int(wanted.count)])
			var needs := []
			for other: String in entry.get("stations", {}):
				needs.append("%s %d" % [hideout.find(other).name, int(entry.stations[other])])
			for trader: String in entry.get("traders", {}):
				needs.append("%s LL%d" % [load("res://scripts/data/trader_table.gd").display_name(trader), int(entry.traders[trader])])
			if entry.has("player_level"):
				needs.append("player level %d" % int(entry.player_level))
			var build: String = "from the start" if int(entry.level) <= hideout.start_level(station) else load("res://scripts/ui/ui_format.gd").duration(hideout.build_seconds(entry))
			lines.append("| %s | %d | %s | %s | %s | %s | %s |" % [station.name, int(entry.level), load("res://scripts/ui/ui_format.gd").thousands(int(entry.get("roubles", 0))),
				", ".join(items) if not items.is_empty() else "—", ", ".join(needs) if not needs.is_empty() else "—", build, ", ".join(hideout.gives(station, entry))])
	var table := "\n".join(lines)
	var design := FileAccess.get_file_as_string("res://DESIGN.md")
	if not table in design:
		var file := FileAccess.open("user://hideout_table.md", FileAccess.WRITE)
		file.store_string(table + "\n")
		file.close()
	check(table in design, "DESIGN.md §9 has the table of every level as the data has it (expected: %s)" % ProjectSettings.globalize_path("user://hideout_table.md"))
