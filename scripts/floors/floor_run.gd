class_name FloorRun
extends RefCounted
## A descent (DESIGN.md §2, §5.3, §16.3): the run on the profile (GameState.run, saved), from READY in
## ENTER RAID until it settles as Extracted or Killed. {} when there is none.
##
## {"seed": the run's seed (every floor's layout, rooms, spawns and loot come from it and the floor),
## "side": "pmc" or "scav", "start": the floor it began on (a PMC 1, a Scav seeded 1-4: start_floor()),
## "floor": the floor you're on, "deepest": the deepest floor reached, "cleared": floors whose boss room
## you cleared before this one, "kills" and "bosses": the run's kills and boss kills before this floor,
## "gear": what you carried as you entered this floor (Inventory.to_dict(), with the in-raid found-in-raid
## marks), "carry": the run's tallies at that moment (RaidController.carry_out(): experience, the kill
## list, karma, quest progress, skills, lifetime-stat counts, your health), "landmarks": the landmark ids
## your quests and tasks needed when the run began (QuestLog.wanted_landmarks(); a PMC run's), which
## every floor of the run names first (FloorGenerator.plan())}.
##
## The seed is saved before floor 1 is built (begin()) and the profile saves at every floor entry
## (enter_floor()), so a crash or a closed game can't re-roll a floor: the next start offers RESUME (that
## floor again from its arrival point with the gear you entered it with: raid()) or ABANDON (abandon():
## Killed, the insurance "taken" roll with only its base chance, nobody being near your body).

## {"pmc_floor", "scav_floors": [first, last], "descend_fade_seconds"} (floors.json "run").
static func config() -> Dictionary:
	return PmcAi.dict(FloorConfig.data().get("run"))


static func is_active() -> bool:
	return not GameState.run.is_empty()


## The deepest floor you've reached as a PMC: the lifetime stat, or the PMC run under way's if deeper
## (a quest's depth objective, the operations' reach).
static func deepest_pmc() -> int:
	var deepest := int(Stats.get_value("deepest_pmc"))
	if str(GameState.run.get("side", "")) == "pmc":
		deepest = maxi(deepest, int(GameState.run.get("deepest", 0)))
	return deepest


## The floor a run of `side` with `run_seed` starts on: a PMC's pmc_floor (1); a Scav's seeded in
## scav_floors (1-4), so the same seed always starts the same floor.
static func start_floor(side: String, run_seed: int) -> int:
	var bottom := FloorConfig.bottom()
	if side != "scav":
		return clampi(int(config().get("pmc_floor", 1)), 1, bottom)
	var span := PmcAi.pair(config().get("scav_floors"), [1, 4])
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([run_seed, "scav_floor"])
	return clampi(rng.randi_range(int(span[0]), int(span[1])), 1, bottom)


## A new run of `side` carrying `loadout` (READY): the run's seed and first floor go on the profile and
## it is saved before the floor is built. Returns GameState.raid for its first floor.
static func begin(side: String, loadout: Inventory, run_seed: int) -> Dictionary:
	var first := start_floor(side, run_seed)
	GameState.run = {"seed": run_seed, "side": side, "start": first, "floor": first, "deepest": first, "cleared": 0, "kills": 0,
		"bosses": 0, "gear": loadout.to_dict(), "carry": {}, "landmarks": QuestLog.wanted_landmarks() if side == "pmc" else []}
	SaveManager.save_game()
	GameState.raid = raid(loadout)
	return GameState.raid


## GameState.raid for the run's floor: its seed, floor and side, carrying `loadout` (the floor-entry gear
## from the save when null: a resumed run) and the run's tallies.
static func raid(loadout: Inventory = null) -> Dictionary:
	var run := GameState.run
	return {"seed": int(run.get("seed", 1)), "floor": int(run.get("floor", 1)), "side": str(run.get("side", "pmc")),
		"loadout": loadout if loadout else gear(), "carry": PmcAi.dict(run.get("carry")).duplicate(true), "run": true}


## The floor-entry gear from the save (a fresh Inventory each call), with its in-raid found-in-raid marks.
static func gear() -> Inventory:
	var saved: Variant = GameState.run.get("gear")
	return Inventory.from_dict(saved) if saved is Dictionary else Inventory.new()


## Going down to `floor_number` with `inventory` and the run's tallies `carry` (RaidController.carry_out()):
## the run moves on, `cleared` counts the floor left behind, and the profile saves (the floor-entry save).
static func enter_floor(floor_number: int, inventory: Inventory, carry: Dictionary) -> void:
	var run := GameState.run
	run.cleared = int(run.get("cleared", 0)) + 1
	run.floor = floor_number
	run.deepest = maxi(int(run.get("deepest", floor_number)), floor_number)
	run.kills = (carry.get("kill_list", []) as Array).size()
	run.bosses = boss_kills(carry.get("kill_list", []))
	run.gear = inventory.to_dict()
	run.carry = carry.duplicate(true)
	SaveManager.save_game()


## The run ends (it settles: RaidController.end_raid()): returns what it was and clears it.
static func finish() -> Dictionary:
	var ended := GameState.run
	GameState.run = {}
	return ended


static func boss_kills(kill_list: Array) -> int:
	return kill_list.filter(func(kill: Variant) -> bool: return kill is Dictionary and kill.get("role", "") == "boss").size()


## ABANDON after a crash: the run settles as Killed on its floor with the floor-entry gear and the tallies
## saved with it (no extract bonus), the insurance "taken" roll at its base chance (looters 0). Returns
## the outcome (already saved).
static func abandon() -> RaidOutcome:
	var run := finish()
	var carry := PmcAi.dict(run.get("carry"))
	var inventory: Inventory = Inventory.from_dict(run.gear) if run.get("gear") is Dictionary else Inventory.new()
	var kill_list: Array = carry.get("kill_list", [])
	var karma: Array = carry.get("karma", [])
	var quest := QuestRaid.new(FloorConfig.theme_of(int(run.get("floor", 1))), int(run.get("floor", 1)), str(run.get("side", "pmc")) == "pmc")
	quest.load_save(carry.get("quest"))
	var floor_number := int(run.get("floor", 1))
	if str(run.get("side", "pmc")) == "pmc":  # Energy and hydration as you entered the floor, at least the after-death minimum.
		var health := PmcAi.dict(carry.get("health"))
		var lowest := Consumables.CONFIG.after_death_minimum
		GameState.energy = maxf(float(health.get("energy", GameState.energy)), lowest)
		GameState.hydration = maxf(float(health.get("hydration", GameState.hydration)), lowest)
		GameState.metabolism_time = Time.get_unix_time_from_system()
	return RaidOutcome.settle(RaidOutcome.Status.KILLED, str(run.get("side", "pmc")), inventory, float(carry.get("seconds", 0.0)),
		int(carry.get("xp", 0)), kill_list.size(), true, {"hits": int(carry.get("trick_hits", 0)), "kills": carry.get("trick_kills", []),
			"drip": int(carry.get("drip", 0))},
		{"xp_parts": PmcAi.dict(carry.get("xp_parts")).duplicate(), "kill_list": kill_list, "looters": 0, "karma": karma,
			"faction": str(carry.get("faction", "")), "map": quest.theme, "theme": quest.theme, "floor": quest.floor_number, "quest_raid": quest, "skills": PmcAi.dict(carry.get("skills")),
			"stats": PmcAi.dict(carry.get("stats")),
			"floors": {"floor": floor_number, "start": int(run.get("start", floor_number)), "deepest": int(run.get("deepest", floor_number)),
				"cleared": int(run.get("cleared", 0)), "bosses": boss_kills(kill_list), "abandoned": true}})


## "Floor 3 · Foundry" for the main menu's dialog and the summary.
static func floor_text(floor_number: int) -> String:
	return "Floor %d · %s" % [floor_number, str(FloorConfig.tier_of(floor_number).get("name", ""))]
