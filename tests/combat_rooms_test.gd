extends "res://tests/test_base.gd"
## Combat rooms' fights, enemy waves, room-clear rewards and trials (DESIGN.md §5.2, §5.5, §5.6, §13.9;
## plan E22b). The data files are sound and broken copies are caught; over many seeds every Combat room
## gets a wave that fits its floor and theme, dealt into exactly the floor's count of Scavs and guards
## (the §5.5 depth table holds whatever the files say) and its trial by the floor's odds, each on its own
## stream; the reward odds by floor and the rolls' seeding. On a built floor: walking into a Combat room
## slams its doors (sound, shake), shows a marker where each enemy will appear for the markers' seconds and
## only then spawns them there, never next to you; the doors open on the last kill with the cleared sound
## and banner, the reward drops at the centre and the room stays cleared. Each reward kind does what it
## says (health spread worst first, roubles, ammo for the gun in hand or a canister, the floor's key with
## one use, a scratch ticket, a small chest of its tier's rarities). Each trial shows its rule and keeps
## it: the timer (and no reward when it runs out), no reloading (a special weapon still can), the ambush's
## second wave; a beaten trial always drops the reward and a bonus chest.

const SCENE := "res://maps/floor.tscn"
const INVENTORY := "res://scripts/inventory/inventory.gd"
const GUN := "ak_74n"
const SPECIAL := "bouncer_smg"
const SEEDS := 150
## RoomFight.Phase.
const IDLE := 0
const WARNING := 1
const FIGHTING := 2
const BETWEEN := 3
const DONE := 4

var combat: GDScript
var waves: GDScript
var rewards: GDScript
var generator: GDScript
var plan_script: GDScript
var config: GDScript
var loot_rooms: GDScript
var floor_loot: GDScript
var loot_table: GDScript


func run() -> void:
	fresh_profile(0)
	combat = load("res://scripts/floors/combat_rooms.gd")
	waves = load("res://scripts/floors/wave_table.gd")
	rewards = load("res://scripts/floors/room_rewards.gd")
	generator = load("res://scripts/floors/floor_generator.gd")
	plan_script = load("res://scripts/floors/floor_plan.gd")
	config = load("res://scripts/floors/floor_config.gd")
	loot_rooms = load("res://scripts/floors/loot_rooms.gd")
	floor_loot = load("res://scripts/floors/floor_loot.gd")
	loot_table = load("res://scripts/data/loot_table.gd")
	_data()
	_waves()
	_wave_plans()
	_trial_rolls()
	_reward_odds()
	_reward_items()
	await _fight()
	await _few_spots()
	await _trials()


# --- Data -----------------------------------------------------------------------------------------------

func _data() -> void:
	section("combat_rooms.json, room_rewards.json and data/waves")
	check(combat.problems().is_empty(), "combat_rooms.json is sound: %s" % [combat.problems()])
	check(rewards.problems().is_empty(), "room_rewards.json is sound: %s" % [rewards.problems()])
	check(waves.problems().is_empty(), "every wave file is sound and every floor's theme has a wave for each fight: %s" % [waves.problems().slice(0, 4)])
	var breaks := [
		["slam", "seconds", 0.0], ["slam", "shake", 1.5], ["markers", "seconds", 0.0], ["markers", "seconds", 9.0], ["markers", "keep_away", -1.0],
		["markers", "spread", 6.0], ["markers", "spread_gap", 0.0], ["markers", "color", [1.0, 0.5]], ["cleared", "banner_seconds", 0.0], ["cleared", "sound", []], ["slam", "sound", [{"wave": "kazoo", "length": 0.2}]],
		["trials", "chance", [0.2, 1.4]], ["trials", "kinds", {}]]
	var missed: Array[String] = []
	for entry: Array in breaks:
		var broken: Dictionary = combat.data().duplicate(true)
		broken[entry[0]][entry[1]] = entry[2]
		if combat.problems_of(broken).is_empty():
			missed.append("%s.%s = %s" % entry)
	var trial_breaks := [["timed", "seconds", [0, 5]], ["timed", "from", 0], ["no_reload", "from", 99], ["ambush", "gap", -1.0], ["ambush", "name", ""], ["juggling", "weight", 1]]
	for entry: Array in trial_breaks:
		var broken: Dictionary = combat.data().duplicate(true)
		if not broken.trials.kinds.has(entry[0]):
			broken.trials.kinds[entry[0]] = {}
		broken.trials.kinds[entry[0]][entry[1]] = entry[2]
		if combat.problems_of(broken).is_empty():
			missed.append("trials.kinds.%s.%s = %s" % entry)
	check(missed.is_empty(), "broken combat_rooms.json entries are caught: the slam, the markers, the cleared banner and sounds, the trials (missed: %s)" % [missed])
	missed.clear()
	var reward_breaks := [
		["chance", [0.6, 0.3]], ["chance", [0.2, 1.2]], ["health", {"health_small": 40, "health_big": 20}], ["ammo", {"magazines": 0}],
		["roubles", {"base": 0, "per_floor": 500, "spread": [0.75, 1.25]}], ["chest", {"iron": [0.1, 0.5], "items": [3, 1]}],
		["trial_bonus", {"chance": 1.0, "chest": "golden"}], ["kinds", {"health_small": {"first": -1, "last": 4}}]]
	for entry: Array in reward_breaks:
		var broken: Dictionary = rewards.data().duplicate(true)
		broken[entry[0]] = entry[1]
		if rewards.problems_of(broken).is_empty():
			missed.append("%s = %s" % entry)
	var unknown: Dictionary = rewards.data().duplicate(true)
	unknown.kinds["free_money"] = {"first": 5, "last": 5}
	if rewards.problems_of(unknown).is_empty():
		missed.append("an unknown kind")
	check(missed.is_empty(), "broken room_rewards.json entries are caught: falling or impossible chances, health, ammo, roubles, the chest, the bonus, the kinds (missed: %s)" % [missed])
	missed.clear()
	var base: Dictionary = waves.find("scav_patrol")
	var wave_breaks := [
		["floors", [0, 4]], ["floors", [6, 3]], ["weight", 0], ["themes", ["atlantis"]], ["fights", ["picnic"]], ["enemies", []],
		["enemies", [{"profile": "boss_tagilla", "count": 1}]], ["enemies", [{"profile": "mimic", "count": 1}]], ["enemies", [{"profile": "scav", "count": 0}]],
		["enemies", [{"profile": "scav", "count": 1.5}]], ["enemies", [{"profile": "scav", "count": 1, "health": 9.0}]],
		["enemies", [{"profile": "scav", "count": 1, "speed": 0.1}]], ["enemies", [{"profile": "scav", "count": 1, "armour": 3}]], ["name", ""]]
	for entry: Array in wave_breaks:
		var broken: Dictionary = base.duplicate(true)
		broken[entry[0]] = entry[1]
		if waves.wave_problems(broken).is_empty():
			missed.append("%s = %s" % entry)
	check(missed.is_empty(), "a broken wave is caught: floors, weight, themes, fights, its kinds' profiles (not the boss's or the mimic's), counts, health, speed and fields (missed: %s)" % [missed])


# --- Waves ----------------------------------------------------------------------------------------------

func _waves() -> void:
	section("Enemy waves (data/waves)")
	var ids: Array = waves.all().map(func(wave: Dictionary) -> String: return str(wave.id))
	check(ids.size() >= 8, "%d wave files: %s" % [ids.size(), ", ".join(ids)])
	var shallow: Array = waves.fitting(1, config.theme_of(1), "combat").map(func(wave: Dictionary) -> String: return str(wave.id))
	var deep: Array = waves.fitting(12, config.theme_of(12), "combat").map(func(wave: Dictionary) -> String: return str(wave.id))
	check(not "veterans" in shallow and "veterans" in deep and not "guard_detail" in waves.fitting(3, config.theme_of(3), "combat").map(func(wave: Dictionary) -> String: return str(wave.id))
		and shallow.size() < deep.size(), "deeper floors meet harder waves: floor 1 %s, floor 12 %s" % [shallow, deep])
	var themed_ok := true
	for wave: Dictionary in waves.all():
		var themes: Array = wave.get("themes", [])
		for floor_number in range(1, config.bottom() + 1):
			var theme: String = config.theme_of(floor_number)
			if not themes.is_empty() and not theme in themes and waves.fits(wave, floor_number, theme, "combat"):
				themed_ok = false
	check(themed_ok, "a theme's own wave fits only that theme's floors")
	check(waves.deal([2, 1], 5) == [3, 2] and waves.deal([1, 1, 1], 4) == [2, 1, 1] and waves.deal([3], 0) == [0], "places are dealt in proportion to the kinds' counts, the largest remainder first: %s, %s" % [waves.deal([2, 1], 5), waves.deal([1, 1, 1], 4)])
	var roster: Array = waves.roster("guard_detail", 4, 1)
	var described: Array = roster.map(func(part: Dictionary) -> String: return "%s ×%d%s" % [part.kind.get("name", part.kind.profile), part.count, " (guard)" if part.guard else ""])
	var scav_total := 0
	var guard_total := 0
	for part: Dictionary in roster:
		if part.guard:
			guard_total += int(part.count)
		else:
			scav_total += int(part.count)
	check(scav_total == 4 and guard_total == 1 and roster.size() == 3, "Guard detail with 4 Scav places and 1 guard place: %s" % [described])
	var plain: Array = waves.roster("guard_detail", 0, 0)
	var fallback: Array = waves.roster("scav_rushers", 2, 2)
	check(plain.is_empty() and fallback.back().guard and str(fallback.back().kind.profile) == "guard" and int(fallback.back().count) == 2,
		"a wave with no guards of its own fills guard places with plain guards; no places, no one")
	var unknown: Array = waves.roster("no_such_wave", 3, 1)
	check(unknown.size() == 2 and str(unknown[0].kind.profile) == "scav" and int(unknown[0].count) == 3 and str(unknown[1].kind.profile) == "guard",
		"an unknown wave is plain Scavs and guards (as before waves)")
	var rusher: Dictionary = {}
	for kind: Dictionary in waves.find("scav_rushers").enemies:
		if kind.has("name"):
			rusher = kind
	var made: Resource = waves.profile_of(rusher)
	var scav: Resource = load("res://data/bots/scav.tres")
	check(made.display_name == str(rusher.name) and is_equal_approx(made.health_multiplier, scav.health_multiplier * float(rusher.health))
		and is_equal_approx(made.walk_speed, scav.walk_speed * float(rusher.speed)) and made.pushes and made != scav and waves.profile_of(rusher) == made,
		"a kind with its own numbers is its own profile: %s, health ×%.2f, speed ×%.2f, pushes in (made once)" % [made.display_name, rusher.health, rusher.speed])
	check(waves.profile_of({"profile": "scav", "count": 2}) == scav, "a plain kind is the plain profile")
	var rng := RandomNumberGenerator.new()
	var counts := {}
	for i in 2000:
		rng.seed = i + 1
		var id: String = waves.pick(rng, 12, config.theme_of(12), "combat")
		counts[id] = int(counts.get(id, 0)) + 1
	var total_weight := 0.0
	for wave: Dictionary in waves.fitting(12, config.theme_of(12), "combat"):
		total_weight += float(wave.weight)
	var weights_ok := true
	for wave: Dictionary in waves.fitting(12, config.theme_of(12), "combat"):
		if absf(float(counts.get(wave.id, 0)) / 2000.0 - float(wave.weight) / total_weight) > 0.04:
			weights_ok = false
	check(weights_ok and counts.size() == waves.fitting(12, config.theme_of(12), "combat").size(), "pick() takes the waves that fit by weight: %s" % [counts])


## Over many floors: every Combat room's wave fits it and is dealt into exactly its count.
func _wave_plans() -> void:
	section("Waves on the floors (§5.5 stays true)")
	var fits_ok := true
	var counts_ok := true
	var ambush_ok := true
	var table_ok := true
	var by_floor := {}
	for floor_number in range(1, config.bottom() + 1):
		var row: Dictionary = config.scaling(floor_number)
		for run_seed in range(1, 41):
			var plan: RefCounted = generator.plan(run_seed, floor_number)
			for room: Dictionary in plan.rooms:
				if room.type != "combat":
					if str(room.wave) != "" or str(room.trial) != "":
						fits_ok = false
					continue
				var size := int(room.enemies) + int(room.guards)
				if size < int(row.enemies[0]) or size > int(row.enemies[1]):
					table_ok = false
				if size == 0:
					continue
				if not waves.fits(waves.find(room.wave), floor_number, plan.theme, "combat"):
					fits_ok = false
				var scavs := 0
				var guards := 0
				for part: Dictionary in waves.roster(room.wave, int(room.enemies), int(room.guards)):
					if part.guard:
						guards += int(part.count)
					else:
						scavs += int(part.count)
				if scavs != int(room.enemies) or guards != int(room.guards):
					counts_ok = false
				if (room.trial == "ambush") != (str(room.ambush_wave) != "") or (room.trial == "ambush" and not waves.fits(waves.find(room.ambush_wave), floor_number, plan.theme, "ambush")):
					ambush_ok = false
				if floor_number in [1, 6, 12]:
					var mix: Dictionary = by_floor.get(floor_number, {})
					mix[room.wave] = int(mix.get(room.wave, 0)) + 1
					by_floor[floor_number] = mix
	check(fits_ok, "every Combat room with enemies has a wave that fits its floor and theme; other rooms none")
	check(counts_ok, "each wave is dealt into exactly the room's Scavs and guards, so the counts are the floor's")
	check(table_ok, "a Combat room's enemies stay within the §5.5 row of its floor (floors.json scaling)")
	check(ambush_ok, "an ambush room has a second wave that fits an ambush; no other room has one")
	for floor_number: int in by_floor:
		print("    floor %d waves: %s" % [floor_number, by_floor[floor_number]])
	# Waves and trials have streams of their own: with one wave file, the floor is the same but for the waves.
	var before: RefCounted = generator.plan(5, 6)
	var only: Array[Dictionary] = [waves.find("scav_patrol")]
	waves._waves = only
	var after: RefCounted = generator.plan(5, 6)
	waves.reload()
	var same: bool = before.rooms.size() == after.rooms.size()
	var changed := false
	for i in mini(before.rooms.size(), after.rooms.size()):
		var a: Dictionary = before.rooms[i]
		var b: Dictionary = after.rooms[i]
		same = same and a.type == b.type and a.template == b.template and a.enemies == b.enemies and a.guards == b.guards and a.trial == b.trial \
			and a.pmc_spawn == b.pmc_spawn and a.landmark == b.landmark and a.teleporter == b.teleporter
		changed = changed or a.wave != b.wave
	check(same and changed, "the waves have their own stream: other wave files change only the waves, not the rooms, enemies, trials or anything else")


# --- Trials ---------------------------------------------------------------------------------------------

func _trial_rolls() -> void:
	section("Trials by floor")
	var span: Array = combat.trials().chance
	check(is_equal_approx(combat.trial_chance(1), float(span[0])) and is_equal_approx(combat.trial_chance(config.bottom()), float(span[1]))
		and combat.trial_chance(6) > combat.trial_chance(1), "a Combat room's trial chance: %.0f%% on floor 1, %.0f%% on floor 6, %.0f%% on floor %d"
		% [combat.trial_chance(1) * 100.0, combat.trial_chance(6) * 100.0, combat.trial_chance(config.bottom()) * 100.0, config.bottom()])
	check(combat.trial_weights(1).keys() == ["timed"] and combat.trial_weights(2).keys() == ["timed", "no_reload"] and combat.trial_weights(3).size() == 3,
		"the timed trial from floor 1, no reloading from floor 2, the ambush from floor 3")
	var shares_ok := true
	var kinds_ok := true
	var seen := {}
	for floor_number in [1, 2, 3, 6, 12]:
		var rooms := 0
		var trials := 0
		for run_seed in range(1, SEEDS + 1):
			for room: Dictionary in generator.plan(run_seed, floor_number).rooms:
				if room.type != "combat" or int(room.enemies) + int(room.guards) == 0:
					continue
				rooms += 1
				if str(room.trial) != "":
					trials += 1
					seen[room.trial] = true
					if not combat.trial_weights(floor_number).has(room.trial):
						kinds_ok = false
		var share := float(trials) / maxi(rooms, 1)
		print("    floor %d: %d of %d Combat rooms are trials (%.1f%%, chance %.1f%%)" % [floor_number, trials, rooms, share * 100.0, combat.trial_chance(floor_number) * 100.0])
		if absf(share - combat.trial_chance(floor_number)) > 0.05:
			shares_ok = false
	check(shares_ok, "over %d seeds a floor's Combat rooms are trials at its chance" % SEEDS)
	check(kinds_ok and seen.size() == 3, "only the kinds a floor allows turn up, all three in all: %s" % [seen.keys()])
	var first: RefCounted = generator.plan(11, 6)
	var again: RefCounted = generator.plan(11, 6)
	check(first.rooms.map(func(room: Dictionary) -> String: return room.trial) == again.rooms.map(func(room: Dictionary) -> String: return room.trial),
		"the same seed and floor give the same trials")
	check(combat.timed_seconds(3) == float(combat.trial("timed").seconds[0]) + 3.0 * float(combat.trial("timed").seconds[1]) and combat.clock(34.2) == "0:35" and combat.clock(61.0) == "1:01",
		"a timed trial gives %s for 3 enemies (seconds [base, per enemy])" % combat.clock(combat.timed_seconds(3)))
	check(combat.trial_rule("timed", 37.0).contains("0:37") and combat.trial_rule("no_reload").contains("No reloading") and combat.trial_rule("ambush").contains("second"),
		"each trial has its rule to show")


# --- Rewards --------------------------------------------------------------------------------------------

## A bare plan for rolls: run `run_seed`, floor `floor_number`.
func _plan(run_seed: int, floor_number: int) -> RefCounted:
	var plan: RefCounted = plan_script.new()
	plan.run_seed = run_seed
	plan.floor_number = floor_number
	plan.theme = config.theme_of(floor_number)
	return plan


func _reward_odds() -> void:
	section("Room-clear reward odds")
	check(is_equal_approx(rewards.chance(1), float(rewards.data().chance[0])) and is_equal_approx(rewards.chance(config.bottom()), float(rewards.data().chance[1])),
		"the chance a cleared Combat room drops a reward: %.0f%% on floor 1, %.0f%% on floor 6, %.0f%% on floor %d"
		% [rewards.chance(1) * 100.0, rewards.chance(6) * 100.0, rewards.chance(config.bottom()) * 100.0, config.bottom()])
	var odds_ok := true
	var kinds_ok := true
	var money_ok := true
	var iron_ok := true
	for floor_number in [1, 6, 12]:
		var drops := 0
		var tally := {}
		var chests := 0
		var irons := 0
		var rolls := 0
		var money: Dictionary = rewards.data().roubles
		var middle: float = float(money.base) + float(money.per_floor) * (floor_number - 1)
		for run_seed in range(1, 201):
			var plan := _plan(run_seed, floor_number)
			for room_id in 20:
				var roll: Dictionary = rewards.roll(plan, room_id)
				rolls += 1
				if roll.kind != "":
					drops += 1
					tally[roll.kind] = int(tally.get(roll.kind, 0)) + 1
				var amount := int(roll.roubles)
				if amount % 100 != 0 or amount < middle * float(money.spread[0]) - 100 or amount > middle * float(money.spread[1]) + 100:
					money_ok = false
				chests += 1
				if roll.chest == "iron":
					irons += 1
		var share := float(drops) / rolls
		var shares: Dictionary = rewards.shares(floor_number)
		var parts: Array[String] = []
		for kind: String in shares:
			var seen := float(tally.get(kind, 0)) / maxi(drops, 1)
			parts.append("%s %.0f%% (%.0f%%)" % [kind, seen * 100.0, float(shares[kind]) * 100.0])
			if absf(seen - float(shares[kind])) > 0.035:
				kinds_ok = false
		print("    floor %d: %.1f%% of %d rooms drop (chance %.1f%%): %s" % [floor_number, share * 100.0, rolls, rewards.chance(floor_number) * 100.0, ", ".join(parts)])
		if absf(share - rewards.chance(floor_number)) > 0.03:
			odds_ok = false
		if absf(float(irons) / chests - rewards.iron_share(floor_number)) > 0.04:
			iron_ok = false
	check(odds_ok, "over 4000 rooms a floor drops rewards at its chance")
	check(kinds_ok, "and each kind at its share of the floor's weights")
	check(money_ok, "roubles are base + per_floor a floor down × the spread, in hundreds")
	check(iron_ok, "a small chest is Iron at the floor's share (%.0f%% on floor 1, %.0f%% on floor 12), else Wooden" % [rewards.iron_share(1) * 100.0, rewards.iron_share(12) * 100.0])
	var plan := _plan(77, 6)
	var same := true
	var differs := false
	for room_id in 30:
		same = same and rewards.roll(plan, room_id) == rewards.roll(plan, room_id)
		differs = differs or rewards.roll(plan, room_id) != rewards.roll(plan, (room_id + 1) % 30)
	check(same and differs and rewards.roll(plan, 3) != rewards.roll(_plan(78, 6), 3), "a room's reward is the same every time (seeded by the run, floor and room) and another room's is its own")
	var beaten_ok := true
	for room_id in 40:
		var plain: Dictionary = rewards.roll(plan, room_id)
		var beaten: Dictionary = rewards.roll(plan, room_id, true)
		if beaten.kind == "" or beaten.bonus != str(rewards.trial_bonus().chest) or (plain.kind != "" and plain.kind != beaten.kind) or plain.bonus != "":
			beaten_ok = false
	check(beaten_ok, "a beaten trial always drops the room's reward (the same kind it would have rolled) and adds a %s chest" % rewards.trial_bonus().chest)
	# Expected value: what a room's reward is worth in roubles at most, against a floor's loot.
	var worth: float = rewards.chance(12) * (float(rewards.data().roubles.base) + float(rewards.data().roubles.per_floor) * 11) * float(rewards.data().roubles.spread[1])
	check(worth < 10000.0, "the roubles a cleared room gives on the bottom floor stay small (under %.0f on average at most): no profit loop, a room is cleared once" % worth)


func _reward_items() -> void:
	section("Reward items")
	var plan := _plan(31, 6)
	var range_ok := true
	var marked_ok := true
	var count_ok := true
	var tiers := {}
	for tier: String in ["wooden", "iron"]:
		var entry: Dictionary = loot_rooms.tier(tier)
		var low: int = floor_loot.rarity_index(entry.get("lowest"), 0)
		var high: int = floor_loot.rarity_index(entry.get("highest"), 5)
		var rarities := {}
		for room_id in 120:
			var items: Array = rewards.chest_items(plan, room_id, tier, 2)
			if items.size() != 2:
				count_ok = false
			for thing: RefCounted in items:
				rarities[thing.data.rarity] = true
				if thing.data.rarity < low or thing.data.rarity > high:
					range_ok = false
				if not thing.from_chest:
					marked_ok = false
		tiers[tier] = rarities.keys()
	check(range_ok and count_ok, "a small chest holds its count of loose loot within its tier's rarities (rarities seen: %s)" % [tiers])
	check(marked_ok, "each marked as from a chest (a Gold Tooth's bonus)")
	var first: Array = rewards.chest_items(plan, 4, "iron", 2).map(func(thing: RefCounted) -> String: return thing.data.id)
	var again: Array = rewards.chest_items(plan, 4, "iron", 2).map(func(thing: RefCounted) -> String: return thing.data.id)
	var bonus: Array = rewards.chest_items(plan, 4, "iron", 2, 1).map(func(thing: RefCounted) -> String: return thing.data.id)
	check(first == again and first != bonus, "a chest's items are seeded by the room and the chest: %s, the bonus chest %s" % [first, bonus])
	var tickets: Resource = load(rewards.TICKETS)
	var ticket: RefCounted = rewards.ticket(plan, 4)
	check(ticket != null and ticket.data.id in tickets.items and rewards.ticket(plan, 4).data.id == ticket.data.id, "a ticket is a scratch ticket off the lottery table, seeded by the room (%s)" % (ticket.data.id if ticket else "none"))
	var keys_ok := true
	var shown: Array[String] = []
	for floor_number in [1, 3, 5, 9, 12]:
		var key: RefCounted = rewards.key(floor_number)
		var want: String = loot_rooms.floor_key(floor_number)
		if key == null or key.data.id != want or not is_equal_approx(key.charges, 1.0):
			keys_ok = false
		shown.append("floor %d %s" % [floor_number, key.data.id if key else "none"])
	check(keys_ok, "a key is the floor's key (a keyless floor's: the next tier's) with one use left: %s" % ", ".join(shown))


# --- A fight --------------------------------------------------------------------------------------------

## Walking into a Combat room: the slam, the markers, the wave, the clear and the reward.
func _fight() -> void:
	section("A Combat room's fight")
	var run_seed := _seed_where(6, func(plan: RefCounted) -> bool:
		return plan.rooms.any(func(room: Dictionary) -> bool:
			return room.type == "combat" and room.trial == "" and int(room.enemies) + int(room.guards) >= 2 and room.wave != "scav_patrol" and not room.teleporter))
	var level := await _build_level(run_seed, 6)
	var plan: RefCounted = level.plan
	var entry: Dictionary = plan.rooms.filter(func(room: Dictionary) -> bool:
		return room.type == "combat" and room.trial == "" and int(room.enemies) + int(room.guards) >= 2 and room.wave != "scav_patrol" and not room.teleporter)[0]
	var room: Node3D = level.rooms[entry.id]
	var fight: Node = room.fight
	var player: Node3D = level.get_node("Player")
	var hud: Node = level.get_node("HUD")
	var fx: Node = root.get_node("CombatFx")
	var size := int(entry.enemies) + int(entry.guards)
	print("  seed %d floor 6, room %d (%s, %s): %d enemies" % [run_seed, entry.id, entry.template_name, waves.name_of(entry.wave), size])
	check(level.rooms.all(func(other: Node) -> bool: return other.type() != "combat" or other.fight != null and other.fight.trial == str(other.room.trial)),
		"every Combat room has its fight, with the plan's trial")
	check(level.rooms.all(func(other: Node) -> bool: return other.type() != "combat" or other.zones.all(func(zone: Node) -> bool: return zone.dormant and zone.spawned.is_empty())),
		"no Combat room's enemies are there before you walk in, not even next door to Start")
	fight.wave_started.connect(func(_number: int, bots: Array) -> void:
		for bot: Node in bots:
			bot.ai_enabled = false)
	var spot: Vector3 = fight.reward_spot()
	var at := _entry_point(room, spot)
	var shake_before: float = fx.shake_total
	var pad: Node3D = _other_pad(level, entry.id)
	await _place(level, at)
	await _until(func() -> bool: return fight.phase != IDLE, 1.0)
	var doors_held: bool = room.doors.all(func(door: Node) -> bool: return door.locked or (door.held_reason == fight.HOLD_REASON and not door.is_open))
	check(fight.phase == WARNING and room.is_locked and doors_held and not room.doors.is_empty(), "walking in, the %d doors slam shut (\"%s\")" % [room.doors.size(), fight.HOLD_REASON])
	check(is_equal_approx(fx.shake_total - shake_before, float(combat.slam().shake)), "with a camera shake (%.2f)" % (fx.shake_total - shake_before))
	check(_playing(player, combat.sound("slam")), "and the slam sound")
	var markers: Array = get_nodes_in_group("spawn_warnings")
	var marker_points: Array = markers.map(func(node: Node3D) -> Vector3: return node.global_position)
	var spawned: Array = room.zones.filter(func(zone: Node) -> bool: return not zone.spawned.is_empty())
	check(markers.size() == size and spawned.is_empty(), "a glowing marker shows where each of the %d enemies will appear, and none is there yet" % size)
	var keep: float = combat.markers().keep_away
	var nearest := INF
	for point: Vector3 in marker_points:
		nearest = minf(nearest, Vector2(point.x - at.x, point.z - at.z).length())
	check(nearest >= keep - 0.01, "none within %.1f m of you (nearest %.1f m)" % [keep, nearest])
	var spots := {}
	for point: Vector3 in marker_points:
		var closest: Vector3 = room.enemy_points[0]
		for spot_point: Vector3 in room.enemy_points:
			if spot_point.distance_to(point) < closest.distance_to(point):
				closest = spot_point
		spots[closest] = true
	check(spots.size() == mini(size, room.enemy_points.size()), "spread over the room's enemy spots: %d markers on %d of its %d spots" % [size, spots.size(), room.enemy_points.size()])
	if pad:
		pad.active = true
		check(level.travel_block(pad) == "Enemies in this room: clear it first", "while the markers glow you can't teleport away: \"%s\"" % level.travel_block(pad))
	await wait(combat.marker_seconds() - 0.25)
	check(room.zones.all(func(zone: Node) -> bool: return zone.spawned.is_empty()) and markers.all(func(node: Node) -> bool: return is_instance_valid(node)),
		"for %.1f s the markers glow and nobody's there" % combat.marker_seconds())
	await _until(func() -> bool: return fight.phase == FIGHTING and not room.enemies_alive(true).is_empty(), 0.6)
	var bots: Array = room.enemies_alive(true)
	var on_marks := bots.all(func(bot: Node3D) -> bool:
		return marker_points.any(func(point: Vector3) -> bool: return Vector2(point.x - bot.global_position.x, point.z - bot.global_position.z).length() < 0.3))
	check(bots.size() == size and on_marks and get_nodes_in_group("spawn_warnings").filter(func(node: Node) -> bool: return not node.is_queued_for_deletion()).is_empty(),
		"then they appear, each on its marker, and the markers go")
	var names := {}
	for kind: Dictionary in waves.find(entry.wave).enemies:
		names[str(kind.get("name", load("res://data/bots/%s.tres" % kind.profile).display_name))] = true
	var plain_names := {load("res://data/bots/scav.tres").display_name: true, load("res://data/bots/guard.tres").display_name: true}
	check(bots.all(func(bot: Node) -> bool: return names.has(bot.profile.display_name) or plain_names.has(bot.profile.display_name)),
		"they're the room's wave (%s): %s" % [waves.name_of(entry.wave), bots.map(func(bot: Node) -> String: return bot.profile.display_name)])
	for i in bots.size() - 1:
		bots[i].die()
	await wait(0.5)
	check(room.is_locked and fight.phase == FIGHTING, "the doors stay shut while one is alive")
	if pad:
		check(level.travel_block(pad) == "Enemies in this room: clear it first", "and you still can't teleport away")
	bots.back().die()
	await _until(func() -> bool: return fight.phase == DONE, 1.0)
	check(not room.is_locked and room.cleared and room.doors.all(func(door: Node) -> bool: return door.locked or (door.held_reason == "" and door.is_open)),
		"on the last kill the doors open and the room is cleared")
	check(_playing(player, combat.sound("cleared")), "with the cleared sound")
	check(hud.room_banner_text() == "ROOM CLEARED", "and the ROOM CLEARED banner")
	var roll: Dictionary = rewards.roll(plan, entry.id)
	check(fight.reward == roll, "its reward is the room's roll: %s" % (roll.kind if roll.kind != "" else "nothing this time"))
	if roll.kind != "":
		var node: Node3D = fight.rewards[0]
		check(fight.rewards.size() == 1 and Vector2(node.global_position.x - spot.x, node.global_position.z - spot.z).length() < 0.05 and room.contains(node.global_position, 1.0),
			"dropped at the room's centre (%.1f, %.1f)" % [spot.x, spot.z])
	else:
		check(fight.rewards.is_empty(), "nothing dropped")
	if pad:
		check(level.travel_block(pad) == "", "with the room clear you may teleport")
		pad.active = false
	await wait(float(combat.cleared().banner_seconds) + 0.3)
	check(hud.room_banner_text() == "", "the banner goes after %.1f s" % float(combat.cleared().banner_seconds))
	var outside: Vector3 = plan.room_centre(0)
	await _place(level, outside)
	await wait(0.5)
	await _place(level, at)
	await wait(0.5)
	check(fight.phase == DONE and not room.is_locked and fight.rewards.size() == (1 if roll.kind != "" else 0) and fight.rewards.all(func(node: Variant) -> bool: return is_instance_valid(node))
		and get_nodes_in_group("spawn_warnings").is_empty(),
		"walking back in, it stays cleared: no second fight, no second reward, the first still waiting")
	await _reward_drops(level, fight, room, at, spot)
	await _free_level(level)


## A Combat room whose template has fewer Enemy markers than its wave has enemies (a landmark's camp with
## one): spots are added round its cells' middles so the markers don't stack.
func _few_spots() -> void:
	section("A Combat room with fewer Enemy markers than enemies")
	var counts := {}
	var few := func(room: Dictionary) -> bool:
		if room.type != "combat" or room.template == "":
			return false
		if not counts.has(room.template):
			var scene: Node = load(str(room.template)).instantiate()
			counts[room.template] = scene.markers("Enemy").size()
			scene.free()
		return int(counts[room.template]) < int(room.enemies) + int(room.guards) and not room.teleporter
	var floor_number := 6
	var run_seed := _seed_where(floor_number, func(plan: RefCounted) -> bool: return plan.rooms.any(few))
	var level := await _build_level(run_seed, floor_number)
	var entry: Dictionary = level.plan.rooms.filter(few)[0]
	var room: Node3D = level.rooms[entry.id]
	var fight: Node = room.fight
	var size := int(entry.enemies) + int(entry.guards)
	var marked: int = counts[entry.template]
	print("  seed %d floor %d, room %d (%s): %d enemies, %d Enemy markers" % [run_seed, floor_number, entry.id, entry.template_name, size, marked])
	fight.wave_started.connect(func(_number: int, bots: Array) -> void:
		for bot: Node in bots:
			bot.ai_enabled = false)
	var at := _entry_point(room, fight.reward_spot())
	await _place(level, at)
	await _until(func() -> bool: return fight.phase != IDLE, 1.0)
	var points: Array = get_nodes_in_group("spawn_warnings").map(func(node: Node3D) -> Vector3: return node.global_position)
	var gap: float = combat.markers().spread_gap
	var map: RID = level.get_world_3d().navigation_map
	var added: Array = room.enemy_points.slice(marked)
	var spaced := true
	var on_mesh := true
	for i in room.enemy_points.size():
		for j in range(maxi(i + 1, marked), room.enemy_points.size()):
			var a: Vector3 = room.enemy_points[i]
			var b: Vector3 = room.enemy_points[j]
			spaced = spaced and Vector2(a.x - b.x, a.z - b.z).length() >= gap - 0.01
	for point: Vector3 in added:
		on_mesh = on_mesh and NavigationServer3D.map_get_closest_point(map, point).distance_to(point) < 0.05 and room.contains(point, 1.2)
	check(room.enemy_points.size() >= size and spaced and on_mesh,
		"it gets %d more spots round its cells' middles (%d in all for %d enemies), on the navigation mesh inside it and %.1f m or more from the rest" % [added.size(), room.enemy_points.size(), size, gap])
	var spots := {}
	for point: Vector3 in points:
		var closest: Vector3 = room.enemy_points[0]
		for spot_point: Vector3 in room.enemy_points:
			if spot_point.distance_to(point) < closest.distance_to(point):
				closest = spot_point
		spots[closest] = true
	check(points.size() == size and spots.size() == size, "so its %d markers stand on %d different spots, not stacked on its %d" % [points.size(), spots.size(), marked])
	await _until(func() -> bool: return fight.phase == FIGHTING and not room.enemies_alive(true).is_empty(), 1.0)
	var bots: Array = room.enemies_alive(true)
	check(bots.size() == size and bots.all(func(bot: Node3D) -> bool:
		return points.any(func(point: Vector3) -> bool: return Vector2(point.x - bot.global_position.x, point.z - bot.global_position.z).length() < 0.3)),
		"and its enemies appear on them")
	await _free_level(level)


## Each kind of reward dropped in the cleared room `room`, you at `away` (not on `spot`).
func _reward_drops(level: Node3D, fight: Node, room: Node3D, away: Vector3, spot: Vector3) -> void:
	section("Each reward")
	for node: Variant in fight.rewards:
		if is_instance_valid(node):
			node.free()
	fight.rewards.clear()
	var player: Node3D = level.get_node("Player")
	var health: RefCounted = player.health
	var arm := 3
	var thorax := 1
	# Health: the worst part first.
	health.heal_all()
	health.hp[arm] = health.max_hp(arm) * 0.25
	health.hp[thorax] = health.max_hp(thorax) * 0.7
	var arm_missing: float = health.max_hp(arm) - health.hp[arm]
	var thorax_before: float = health.hp[thorax]
	var small: Node3D = _drop(fight, "health_small", spot)
	await wait(0.2)
	check(is_instance_valid(small) and not small.used, "a health pickup waits on the floor")
	await _place(level, spot)
	await wait(0.3)
	var small_hp: float = rewards.health_hp("health_small")
	var arm_got: float = health.hp[arm] - health.max_hp(arm) * 0.25
	check(not is_instance_valid(small) and is_equal_approx(arm_got, minf(small_hp, arm_missing)) and is_equal_approx(health.hp[thorax], thorax_before + maxf(small_hp - arm_missing, 0.0)),
		"walking over the small one heals %.0f HP, the worst part first (the arm at 25%% gets %.0f)" % [small_hp, arm_got])
	await _place(level, away)
	health.heal_all()
	health.hp[arm] = health.max_hp(arm) * 0.25
	health.hp[thorax] = health.max_hp(thorax) * 0.5
	var missing: float = health.max_hp(arm) * 0.75 + health.max_hp(thorax) * 0.5
	var big: Node3D = _drop(fight, "health_big", spot)
	await _place(level, spot)
	await wait(0.3)
	var big_hp: float = rewards.health_hp("health_big")
	var healed: float = health.hp[arm] - health.max_hp(arm) * 0.25 + health.hp[thorax] - health.max_hp(thorax) * 0.5
	check(not is_instance_valid(big) and is_equal_approx(healed, minf(big_hp, missing)), "the big one heals %.0f HP across your parts (%.0f here)" % [big_hp, healed])
	await _place(level, away)
	health.heal_all()
	var spare: Node3D = _drop(fight, "health_small", spot)
	await _place(level, spot)
	await wait(0.3)
	check(is_instance_valid(spare) and not spare.used, "unhurt, you walk over it and it stays for later")
	await _place(level, away)
	spare.free()
	# Roubles.
	fight.reward = {"roubles": 2600, "items": 2}
	var before: int = gs.roubles
	var money: Node3D = _drop(fight, "roubles", spot)
	await _place(level, spot)
	await wait(0.3)
	check(not is_instance_valid(money) and gs.roubles == before + 2600, "roubles: walk over them and they're yours (+2600)")
	await _place(level, away)
	# Ammo for the gun in hand.
	var inventory: RefCounted = load(INVENTORY).new()
	var gun: RefCounted = item(GUN)
	inventory.equip("primary", gun)
	player.set_inventory(inventory)
	await wait(0.1)
	var round_id: String = gun.loaded_ammo if gun.loaded_ammo != "" else loot_table.ammo_for(gun.data.weapon.caliber)
	var want := clampi(ceili(gun.data.weapon.magazine_size * float(rewards.data().ammo.magazines)), 1, db.get_item(round_id).max_stack)
	var ammo: Node3D = _drop(fight, "ammo", spot)
	check(ammo != null and ammo.item.data.id == round_id and ammo.item.count == want and ammo.get_children().any(func(child: Node) -> bool: return child is MeshInstance3D),
		"ammo: %d rounds of %s for the %s in hand (%.1f magazines), on a gold ring" % [want, round_id, gun.data.display_name, float(rewards.data().ammo.magazines)])
	ammo.free()
	var special: RefCounted = item(SPECIAL)
	var special_inventory: RefCounted = load(INVENTORY).new()
	special_inventory.equip("primary", special)
	player.set_inventory(special_inventory)
	await wait(0.1)
	var canister: Node3D = _drop(fight, "ammo", spot)
	check(canister != null and str(canister.get_script().resource_path).ends_with("special_ammo_pickup.gd"), "with a special weapon in hand it's a canister for it")
	canister.free()
	player.set_inventory(inventory)
	# The key, the ticket.
	var key_node: Node3D = _drop(fight, "key", spot)
	check(key_node != null and key_node.item.data.id == loot_rooms.floor_key(6) and is_equal_approx(key_node.item.charges, 1.0), "a key: the floor's (%s) with one use" % loot_rooms.floor_key(6))
	key_node.free()
	var ticket_node: Node3D = _drop(fight, "ticket", spot)
	check(ticket_node != null and ticket_node.item.data.id.begins_with("ticket_"), "a scratch ticket (%s)" % (ticket_node.item.data.id if ticket_node else "none"))
	ticket_node.free()
	# A small chest.
	var chest: Node3D = _drop(fight, "chest", spot, "iron")
	var held: Array = chest.items.map(func(thing: RefCounted) -> String: return thing.data.id)
	check(chest.items.size() == 2 and chest.items.all(func(thing: RefCounted) -> bool: return thing.from_chest) and chest.interact_text().contains("iron"),
		"a small Iron chest with 2 items: %s (\"%s\")" % [held, chest.interact_text()])
	chest.interact(player)
	await wait(1.2)
	var popped: Array = chest.pickups.map(func(pickup: Node) -> String: return pickup.item.data.id)
	check(chest.state == "open" and popped == held, "opened with F it pops exactly its items out round it")
	for pickup: Node in chest.pickups:
		pickup.free()
	chest.free()


# --- Trials on a floor ------------------------------------------------------------------------------------

func _trials() -> void:
	section("Trials in play")
	var run_seed := _seed_where(6, func(plan: RefCounted) -> bool:
		var got := {}
		for room: Dictionary in plan.rooms:
			if room.type == "combat" and int(room.enemies) + int(room.guards) >= 2:
				got[room.trial] = true
		return got.size() == 4)
	var level := await _build_level(run_seed, 6)
	var hud: Node = level.get_node("HUD")
	var player: Node3D = level.get_node("Player")
	var inventory: RefCounted = load(INVENTORY).new()
	var gun: RefCounted = item(GUN)
	gun.loaded_ammo = loot_table.ammo_for(gun.data.weapon.caliber)
	inventory.equip("primary", gun)
	player.set_inventory(inventory)
	await wait(0.1)
	check(player.weapon.has_gun() and player.weapon_in_hand() == gun, "you hold a %s, loaded" % gun.data.display_name)
	print("  seed %d floor 6" % run_seed)
	# Timed: beaten.
	var timed: Node3D = _trial_room(level, "timed")
	var fight: Node = timed.fight
	var at := await _enter(level, timed)
	var count: int = int(timed.room.enemies) + int(timed.room.guards)
	check(is_equal_approx(fight.time_limit, combat.timed_seconds(count)) and hud.announcement().contains(combat.trial_rule("timed", fight.time_limit)),
		"a timed trial shows its rule as the doors slam: \"%s\"" % hud.announcement())
	await _until(func() -> bool: return fight.phase == FIGHTING, 1.5)
	var left: float = fight.time_left
	check(hud.trial_text() == "TIMED TRIAL  ·  %s" % combat.clock(left), "the trial bar counts down: \"%s\"" % hud.trial_text())
	await wait(1.0)
	check(absf(left - fight.time_left - 1.0) < 0.05 and hud.trial_text().ends_with(combat.clock(fight.time_left)), "a second later %s" % combat.clock(fight.time_left))
	for bot: Node in timed.enemies_alive(true):
		bot.die()
	await _until(func() -> bool: return fight.phase == DONE, 1.0)
	var bonus: Array = fight.rewards.filter(func(node: Node) -> bool: return node.get("tier_id") == "iron" and node.name.ends_with("_1"))
	check(fight.trial_state == "beaten" and fight.reward.kind != "" and fight.rewards.size() == 2 and bonus.size() == 1,
		"beaten in time: the room's reward (%s) and a bonus Iron chest beside it" % fight.reward.kind)
	check(hud.room_banner_text() == "ROOM CLEARED" and hud.trial_text() == "", "the banner says so and the trial bar goes")
	await _leave(level, at)
	# Timed: out of time (a plain room made a timed trial).
	var slow: Node3D = _trial_room(level, "")
	slow.fight.trial = "timed"
	at = await _enter(level, slow)
	await _until(func() -> bool: return slow.fight.phase == FIGHTING, 1.5)
	slow.fight.time_left = 0.3
	await wait(0.5)
	check(slow.fight.trial_state == "failed" and hud.trial_text() == "TIME'S UP  ·  NO REWARD" and hud.announcement().begins_with("TIME'S UP") and slow.is_locked,
		"out of time: \"%s\", and the room plays on" % hud.trial_text())
	for bot: Node in slow.enemies_alive(true):
		bot.die()
	await _until(func() -> bool: return slow.fight.phase == DONE, 1.0)
	check(not slow.is_locked and slow.fight.rewards.is_empty() and slow.fight.reward.kind == "", "cleared too late: the doors open but no reward at all")
	await _leave(level, at)
	# No reloading.
	var dry: Node3D = _trial_room(level, "no_reload")
	at = await _enter(level, dry)
	var weapon: Node = player.weapon
	check(hud.announcement().contains("No reloading") and weapon.reload_block_reason() == dry.fight.RELOAD_LOCK and not weapon.instant_reload(),
		"no reloading: the rule shows and a reload is refused (\"%s\")" % weapon.reload_block_reason())
	await _until(func() -> bool: return dry.fight.phase == FIGHTING, 1.5)
	check(hud.trial_text() == "NO RELOADING", "the trial bar: \"%s\"" % hud.trial_text())
	var special_inventory: RefCounted = load(INVENTORY).new()
	special_inventory.equip("primary", item(SPECIAL))
	player.set_inventory(special_inventory)
	await wait(0.1)
	check(not weapon.reload_locked() and weapon.reload_block_reason() != dry.fight.RELOAD_LOCK, "a special weapon still reloads from its pool (its pool is its magazine)")
	player.set_inventory(inventory)
	await wait(0.1)
	for bot: Node in dry.enemies_alive(true):
		bot.die()
	await _until(func() -> bool: return dry.fight.phase == DONE, 1.0)
	check(dry.fight.trial_state == "beaten" and weapon.reload_lock == "" and weapon.reload_block_reason() != dry.fight.RELOAD_LOCK and dry.fight.rewards.size() == 2,
		"cleared: reloading is back, the trial beaten, the reward and the bonus chest")
	await _leave(level, at)
	# Ambush.
	var ambush: Node3D = _trial_room(level, "ambush")
	fight = ambush.fight
	var size: int = int(ambush.room.enemies) + int(ambush.room.guards)
	at = await _enter(level, ambush)
	check(hud.announcement().contains("second") and fight.waves == 2, "an ambush shows its rule: \"%s\"" % hud.announcement())
	await _until(func() -> bool: return fight.phase == FIGHTING, 1.5)
	check(hud.trial_text() == "AMBUSH  ·  WAVE 1 OF 2", "the trial bar: \"%s\"" % hud.trial_text())
	for bot: Node in ambush.enemies_alive(true):
		bot.die()
	await _until(func() -> bool: return fight.phase == BETWEEN, 1.0)
	var pad: Node3D = _other_pad(level, ambush.id())
	if pad:
		pad.active = true
		check(level.travel_block(pad) == "Enemies in this room: clear it first", "between the waves you still can't teleport away")
		pad.active = false
	check(fight.phase == BETWEEN and ambush.is_locked and hud.announcement().begins_with("AMBUSH"), "the first wave dead, the doors stay shut: \"%s\"" % hud.announcement())
	await _until(func() -> bool: return fight.phase == WARNING, float(combat.trial("ambush").gap) + 0.5)
	var second: Array = get_nodes_in_group("spawn_warnings")
	check(fight.phase == WARNING and fight.wave == 2 and second.size() == size, "after %.1f s the second wave's %d markers come up" % [float(combat.trial("ambush").gap), second.size()])
	await _until(func() -> bool: return fight.phase == FIGHTING, 1.5)
	var wave_two: Array = ambush.enemies_alive(true)
	check(wave_two.size() == size and wave_two.all(func(bot: Node) -> bool: return str(bot.get_parent().name).begins_with("Room%d_Ambush_" % ambush.id()))
		and hud.trial_text() == "AMBUSH  ·  WAVE 2 OF 2", "then %d more, the ambush wave (%s): \"%s\"" % [wave_two.size(), waves.name_of(ambush.room.ambush_wave), hud.trial_text()])
	for bot: Node in wave_two:
		bot.die()
	await _until(func() -> bool: return fight.phase == DONE, 1.0)
	check(fight.trial_state == "beaten" and not ambush.is_locked and fight.rewards.size() == 2, "both waves dead: the doors open, the reward and the bonus chest")
	await _free_level(level)


## The first Combat room of `level` with trial `trial` ("" for none) and 2 or more enemies.
func _trial_room(level: Node3D, trial: String) -> Node3D:
	for room: Node3D in level.rooms:
		if room.type() == "combat" and str(room.room.trial) == trial and int(room.room.enemies) + int(room.room.guards) >= 2 and room.fight.phase == IDLE:
			return room
	return null


## Walks you into `room` (at an enemy spot off its centre) until its doors slam; its enemies kept still.
## Returns where you stand.
func _enter(level: Node3D, room: Node3D) -> Vector3:
	var fight: Node = room.fight
	fight.wave_started.connect(func(_number: int, bots: Array) -> void:
		for bot: Node in bots:
			bot.ai_enabled = false)
	var at := _entry_point(room, fight.reward_spot())
	await _place(level, at)
	await _until(func() -> bool: return fight.phase != IDLE, 1.0)
	return at


## Out of the room and away (to Start).
func _leave(level: Node3D, _at: Vector3) -> void:
	await _place(level, level.plan.room_centre(0))
	await wait(0.3)


## Where you walk into `room`: one of its enemy spots brought a metre in towards `spot` (where its reward
## lands, the middle) so no wall pushes you back out past the slam's margin, the farthest from `spot`.
func _entry_point(room: Node3D, spot: Vector3) -> Vector3:
	var best := Vector3.INF
	for point: Vector3 in room.enemy_points:
		var toward := Vector3(spot.x - point.x, 0.0, spot.z - point.z)
		if toward.length() < 3.0:
			continue
		var inner := point + toward.normalized()
		if room.contains(inner, 1.4) and (best == Vector3.INF or Vector2(inner.x - spot.x, inner.z - spot.z).length() > Vector2(best.x - spot.x, best.z - spot.z).length()):
			best = inner
	return best if best != Vector3.INF else spot + Vector3(2.0, 0.0, 0.0)


## A teleporter pad in another room than `room_id` (null if the floor has none).
func _other_pad(level: Node3D, room_id: int) -> Node3D:
	for pad: Node3D in level.teleporters:
		if int(pad.room_id) != room_id:
			return pad
	return null


## Reward `kind` dropped by `fight` at `at` (the node).
func _drop(fight: Node, kind: String, at: Vector3, tier := "wooden") -> Node3D:
	var count: int = fight.rewards.size()
	fight._drop(kind, at, 0, tier)
	return fight.rewards[count] if fight.rewards.size() > count else null


## True if `node` has a sound player playing `stream`.
func _playing(node: Node, stream: AudioStream) -> bool:
	return node.get_children().any(func(child: Node) -> bool: return child is AudioStreamPlayer3D and child.stream == stream)


## Waits physics frames until `done` is true or `seconds` pass.
func _until(done: Callable, seconds: float) -> void:
	for i in int(ceil(seconds * 60.0)):
		if done.call():
			return
		await physics_frame


## Puts the player at `at` (on the floor) at once.
func _place(level: Node3D, at: Vector3) -> void:
	var player: Node3D = level.get_node("Player")
	player.global_position = at + Vector3.UP * 0.1
	player.velocity = Vector3.ZERO
	player.reset_physics_interpolation()
	await physics_frame


func _seed_where(floor_number: int, wanted: Callable) -> int:
	for run_seed in range(1, 400):
		if wanted.call(generator.plan(run_seed, floor_number)):
			return run_seed
	check(false, "a seed with what the check needs on floor %d" % floor_number)
	return 1


## A floor built into a level, every bot there still and the navigation map ready.
func _build_level(run_seed: int, floor_number: int) -> Node3D:
	gs.raid = {"seed": run_seed, "floor": floor_number, "floor_side": "pmc"}
	var level: Node3D = load(SCENE).instantiate()
	root.add_child(level)
	var map := level.get_world_3d().navigation_map
	var arrival: Vector3 = level.plan.cell_centre(level.plan.rooms[1].origin)
	for i in 600:
		await physics_frame
		if NavigationServer3D.map_get_iteration_id(map) > 0 and NavigationServer3D.map_get_closest_point(map, arrival).distance_to(arrival) < 1.0 \
				and NavigationServer3D.map_get_closest_point_owner(map, arrival) == level.get_node("Navigation").get_rid():  # This floor's mesh, not the last one's.
			break
	for bot in root.get_tree().get_nodes_in_group("bots"):
		bot.ai_enabled = false
	return level


func _free_level(level: Node) -> void:
	root.get_node("Projectiles").clear()
	level.queue_free()
	await process_frame
	await process_frame
