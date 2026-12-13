class_name RaidOutcome
extends RefCounted
## How a raid ended and what that does to your gear (DESIGN.md §2). Settling a raid:
##
## - Found in raid: loot you picked up becomes FIR only if you SURVIVED (extracted, not a Run Through).
##   Killed, missing in action or a Run Through: nothing gains FIR. Brought-in items keep their status.
## - PMC: surviving (or a Run Through) keeps everything you carry. Killed or MIA: everything is lost
##   except the secure container and what's inside it, and insured items, which come back to the
##   stash after the insurer's return time unless someone takes them first (Insurance.claim(): hostile
##   AI near your body; missing in action, nobody does).
## - Scav: surviving moves everything the Scav carries into the stash (what doesn't fit is left
##   behind). Dying costs nothing. The raid's karma changes (RaidController.karma_changes: friendly
##   Scavs killed, PMCs killed, extracting, with others) go to your Scav karma, however it ended
##   (ScavRuns.apply(), which also sets Mole's loyalty level).
## - Raid experience (none for a Run Through; GameState.add_xp(), which may raise the level), Drip (360
##   trick shots, kills, getting out with loot, levels: DESIGN.md §6.7) and 360 trick-shot stats are added
##   to the profile either way (Drip for getting out only if you SURVIVED). In a PMC raid the skins on
##   items you no longer have are lost, bound ones back to the collection (Cosmetics.reconcile()); in a PMC raid the raid's quest progress
##   (QuestRaid, counted live) is settled: survive-only progress and extract objectives count only when
##   you SURVIVED (DESIGN.md §11). Then the game is saved.
## - Relics (DESIGN.md §6.10; RelicConversion): extracting (SURVIVED or a Run Through) turns the Relic bar
##   into roubles and Drip by rarity, each relic with a chance of a found-in-raid trophy for the Collectors
##   Shelf; dying loses them. Gold Tooth's chest_value pays its share of the loot from containers that
##   became found in raid, in roubles. The from-a-container marks are cleared either way.

enum Status { SURVIVED, RUN_THROUGH, KILLED, MIA }

const TITLES := ["SURVIVED", "RUN THROUGH", "KILLED IN ACTION", "MISSING IN ACTION"]

var status := Status.SURVIVED
var side := "pmc"
## The player's faction in a PMC raid ("bear" / "usec"; "" as a Scav).
var faction := ""
var seconds := 0.0
var xp := 0
## The player's level before and after this raid's experience (the summary says "Level 11 → 12").
var level_before := 0
var level_after := 0
## Where the experience came from: {"kills", "looting", "trick_shots", "exploration", "survived"}.
var xp_parts := {}
var kills := 0
## Who you killed: [{"name", "side": "pmc" or "scav", "faction" (a PMC's), "role" (a boss's or guard's)}].
var kill_list: Array = []
## The summary's quest lines (QuestRaid.summary_lines()): what moved this raid.
var quest_lines: Array[String] = []
## The extract you left through ("" if you didn't).
var extract_name := ""
## Loot: what you picked up this raid and still carried at the end, and its base value (kept if you
## got out, lost if not).
var loot_count := 0
var loot_value := 0
## What each skill gained this raid (Skills.end_raid()): id -> {"earned", "points", "levels"}; the summary
## lists them.
var skill_gains := {}
## 360 trick shots this raid: rounds that hit, kills, and the Drip they earned.
var trick_hits := 0
var trick_kills := 0
var drip := 0
## The raid's other Drip (DESIGN.md §6.7, drip.json): {"extract", "loot", "kills", "levels"}; drip_total()
## adds the trick shots' too.
var drip_parts := {}
## PMC raids: the skins lost with items you no longer have, and the bound ones that went back to the
## collection (skin ids; Cosmetics.reconcile()).
var skins_lost: Array = []
var skins_returned: Array = []
## Items that became found in raid.
var found: Array[ItemInstance] = []
## Scav runs: items that went into the stash, and those that didn't fit.
var moved_to_stash: Array[ItemInstance] = []
var left_behind: Array[ItemInstance] = []
## Scav runs: this raid's karma changes ([{"reason", "delta"}]) and your Scav karma before and after
## them (ScavRuns).
var karma_changes: Array = []
var karma_before := 0.0
var karma_after := 0.0
## PMC deaths: the base value of the gear you brought in and lost (not the loot), the insured items
## on their way back to the stash (Insurance: they arrive in insurance_seconds, real time) and the
## insured items someone took.
var lost_value := 0
var insurance_returned: Array[ItemInstance] = []
var insurance_taken: Array[ItemInstance] = []
var insurance_seconds := 0.0
## The Relic bar at the end (DESIGN.md §6.10): extracted, each relic's conversion ([{"id", "roubles", "drip",
## "trophy"}]: RelicConversion.convert_bar()), the roubles paid and the relics kept as trophies; killed or
## missing, the relics lost (ids). The Drip is drip_parts.relics.
var relic_lines: Array = []
var relic_roubles := 0
var relic_trophies: Array = []
var relics_lost: Array = []
## Gold Tooth (relic stat chest_value): the roubles paid for found-in-raid loot from containers, and that
## loot's base value.
var chest_bonus := 0
var chest_loot_value := 0
## A descent (FloorRun): {"floor" (where it ended), "start", "deepest", "cleared" (floors whose boss room
## you cleared), "bosses" (boss kills), "abandoned" (ABANDON after a crash)}; {} for a fixed-map raid.
var floors := {}


## The status for reaching an extract: a Run Through if it was quick (under `run_through_seconds`, else
## RaidConfig.run_through_seconds: RaidController.run_through_seconds()) and you earned little.
static func extract_status(raid_seconds: float, raid_xp: int, config: RaidConfig, run_through_seconds := -1.0) -> Status:
	var quick := run_through_seconds if run_through_seconds >= 0.0 else config.run_through_seconds
	if raid_seconds < quick and raid_xp < config.run_through_xp:
		return Status.RUN_THROUGH
	return Status.SURVIVED


func survived() -> bool:
	return status == Status.SURVIVED or status == Status.RUN_THROUGH


## A PMC's energy and hydration go back to the profile at the end of a raid (DESIGN.md §13.7); after
## dying, at least ConsumablesConfig.after_death_minimum of each. Out of raid they recover from now on.
static func keep_metabolism(health: BodyHealth, died: bool) -> void:
	var floor_value := Consumables.CONFIG.after_death_minimum if died else 0.0
	GameState.energy = maxf(health.energy, floor_value)
	GameState.hydration = maxf(health.hydration, floor_value)
	GameState.metabolism_time = Time.get_unix_time_from_system()


## All the Drip this raid earned: trick shots, getting out (base and loot), kills and levels.
func drip_total() -> int:
	var total := drip
	for part: String in drip_parts:
		total += int(drip_parts[part])
	return total


## The summary's Drip line: "+93  (extract 20, loot 25, kills 18, trick shots 25, levels 50)".
func drip_text() -> String:
	var parts: Array[String] = []
	for entry: Array in [["extract", "extract"], ["loot", "loot"], ["kills", "kills"], ["levels", "levels"], ["relics", "relics"]]:
		if int(drip_parts.get(entry[0], 0)) > 0:
			parts.append("%s %d" % [entry[1], int(drip_parts[entry[0]])])
	if drip > 0:
		parts.append("trick shots %d" % drip)
	return "+%s%s" % [UiFormat.thousands(drip_total()), "  (%s)" % ", ".join(parts) if not parts.is_empty() else ""]


## Total base value of the items that became found in raid.
func found_value() -> int:
	var total := 0
	for item in found:
		total += item.data.base_value * item.count
	return total


## The side you played: "BEAR" or "USEC" for a PMC of that faction, "Scav", or "PMC" without a
## faction.
func side_text() -> String:
	if side == "scav":
		return "Scav"
	return Factions.display_name(StringName(faction)) if Factions.has(StringName(faction)) else "PMC"


## Kills by side: "4 (2 Scavs, 1 BEAR, 1 USEC)" (PMCs by faction), or "0".
func kills_text() -> String:
	if kills == 0:
		return "0"
	var scavs := kill_list.filter(func(kill: Dictionary) -> bool: return kill.get("side", "") == "scav" and not kill.has("role")).size()
	var guards := kill_list.filter(func(kill: Dictionary) -> bool: return kill.get("role", "") == "guard").size()
	var pmcs := {}
	for kill: Dictionary in kill_list:
		if kill.get("side", "") == "pmc":
			var faction_id := StringName(str(kill.get("faction", "")))
			var label := Factions.display_name(faction_id) if Factions.has(faction_id) else "PMC"
			pmcs[label] = pmcs.get(label, 0) + 1
	var parts: Array[String] = []
	for kill: Dictionary in kill_list:
		if kill.get("role", "") == "boss":
			parts.append(str(kill.name))  # A boss by name.
	if guards > 0:
		parts.append("%d guard%s" % [guards, "s" if guards > 1 else ""])
	if scavs > 0:
		parts.append("%d Scav%s" % [scavs, "s" if scavs > 1 else ""])
	for label: String in pmcs:
		parts.append("%d %s%s" % [pmcs[label], label, "s" if label == "PMC" and pmcs[label] > 1 else ""])
	return "%d (%s)" % [kills, ", ".join(parts)] if not parts.is_empty() else str(kills)


## The summary's karma line: "Killed a friendly Scav −1.0  ·  Extracted with a Scav +0.5 → karma 1.6"
## (ScavRuns.changes_text()), three changes to a line.
func karma_text() -> String:
	return ScavRuns.changes_text(karma_changes, karma_after, 3)


## Total base value of the insured items that came back.
func insurance_value() -> int:
	var total := 0
	for item in insurance_returned:
		total += item.value()
	return total


## Settles the raid (see the class notes) with `inventory`, what the player has at the end. With
## `to_profile` false (the test level run on its own) only the found-in-raid marks change.
## `tricks`: {"hits", "kills": [{"side", "weapon_class"}], "drip"} from the RaidController.
## `details`: {"xp_parts", "kill_list", "extract", "looters" (hostile AI alive near the body), "faction"
## (the player's), "karma" (a Scav run's karma changes), "map" (the place: RaidController.place()),
## "theme" and "floor" (where it was, for the quests), "quest_raid" (the live quest count), "extract_kind"
## (the kind of extract you left by: ExtractZone.quest_kind()), "skills" (the skill gains), "relics" (the
## Relic bar's relic ids at the end), "chest_value" (its Gold Tooth share), "relic_seed" (the trophy
## rolls' seed; by default one from the raid)} from
## the RaidController, for
## the summary, insurance, karma and the quests' kill and extract objectives (a PMC raid's:
## QuestLog.record_raid()).
static func settle(end: Status, raid_side: String, inventory: Inventory, raid_seconds: float, raid_xp: int,
		raid_kills: int, to_profile: bool, tricks: Dictionary = {}, details: Dictionary = {}) -> RaidOutcome:
	var outcome := RaidOutcome.new()
	outcome.status = end
	outcome.side = raid_side
	outcome.seconds = raid_seconds
	outcome.xp = 0 if end == Status.RUN_THROUGH else raid_xp
	outcome.xp_parts = details.get("xp_parts", {})
	outcome.kills = raid_kills
	outcome.kill_list = details.get("kill_list", [])
	outcome.skill_gains = details.get("skills", {})
	outcome.extract_name = str(details.get("extract", ""))
	outcome.floors = (details.get("floors") as Dictionary).duplicate() if details.get("floors") is Dictionary else {}
	outcome.faction = str(details.get("faction", "")) if raid_side != "scav" else ""
	if raid_side == "scav":
		outcome.karma_changes = details.get("karma", [])
	outcome.karma_before = ScavRuns.karma()
	outcome.karma_after = ScavRuns.clamp_karma(outcome.karma_before + ScavRuns.total(outcome.karma_changes))
	var secured: Array[ItemInstance] = []
	if inventory.equipment.secure:
		secured = inventory.equipment.secure.all_items()
	var own_value := 0
	for item in inventory.all_items():
		if item.fir_pending and not item.brought_in:
			outcome.loot_count += 1
			outcome.loot_value += item.data.base_value * item.count
		elif not item in secured:
			own_value += item.data.base_value * item.count
	var trick_kill_list: Array = tricks.get("kills", [])
	outcome.trick_hits = int(tricks.get("hits", 0))
	outcome.trick_kills = trick_kill_list.size()
	outcome.drip = int(tricks.get("drip", 0))
	outcome.found = FoundInRaid.resolve(inventory.all_items(), end == Status.SURVIVED)
	var relic_ids: Array = details.get("relics", []) if details.get("relics") is Array else []
	var relic_drip := 0
	if outcome.survived():
		var seed_value: int = int(details.get("relic_seed", hash([relic_ids, raid_seconds, raid_kills, outcome.loot_value])))
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value
		var converted := RelicConversion.convert_bar(relic_ids, rng)
		outcome.relic_lines = converted.lines
		outcome.relic_roubles = converted.roubles
		outcome.relic_trophies = converted.trophies
		relic_drip = converted.drip
		outcome.chest_bonus = RelicConversion.chest_bonus(outcome.found, float(details.get("chest_value", 0.0)))
		if outcome.chest_bonus > 0:
			outcome.chest_loot_value = RelicConversion.chest_bonus(outcome.found, 1.0)
	else:
		outcome.relics_lost = relic_ids.filter(func(id: Variant) -> bool: return RelicTable.has(str(id)))
	RelicConversion.clear_marks(inventory.all_items())
	if not to_profile:
		return outcome
	GameState.roubles += outcome.relic_roubles + outcome.chest_bonus
	for id: Variant in outcome.relic_trophies:
		RelicRecords.add_trophy(str(id), int(details.get("floor", 0)))
	if raid_side == "scav":
		if outcome.survived():
			outcome._move_to_stash(inventory)
		outcome.karma_after = ScavRuns.apply(outcome.karma_changes)
	elif outcome.survived():
		GameState.inventory = inventory
	else:
		var kept := Inventory.new()
		outcome.lost_value = own_value  # Your own gear; the loot is counted in loot_value.
		var secure: ItemInstance = inventory.unequip("secure")
		if secure:
			kept.equip("secure", secure)
		GameState.inventory = kept
		var looters := int(details.get("looters", 0)) if end == Status.KILLED else -1
		var claim := Insurance.claim(inventory.all_items(), looters)
		outcome.insurance_returned = claim.returning
		outcome.insurance_taken = claim.taken
		outcome.insurance_seconds = maxf(Insurance.next_due(), 0.0)
	Stats.record_raid({"side": raid_side, "outcome": ["survived", "run_through", "killed", "mia"][end], "kills": outcome.kill_list, "xp": outcome.xp,
		"seconds": raid_seconds, "loot_value": outcome.loot_value if outcome.survived() else 0, "floors": outcome.floors}, details.get("stats", {}))
	outcome.level_before = GameState.level
	GameState.add_xp(outcome.xp)  # Pays the Drip of the levels gained.
	outcome.level_after = GameState.level
	GameState.drip += outcome.drip
	outcome.drip_parts = Cosmetics.raid_drip(end == Status.SURVIVED, outcome.loot_value, outcome.kill_list)
	GameState.drip += int(outcome.drip_parts.extract) + int(outcome.drip_parts.loot) + int(outcome.drip_parts.kills)
	outcome.drip_parts.levels = SkinTable.level_drip() * (outcome.level_after - outcome.level_before)
	outcome.drip_parts.relics = relic_drip
	GameState.drip += relic_drip
	if raid_side != "scav":
		var skins := Cosmetics.reconcile(true)
		outcome.skins_lost = skins.lost
		outcome.skins_returned = skins.returned
	GameState.trick_shots.hits += outcome.trick_hits
	GameState.trick_shots.kills += outcome.trick_kills
	var quest_raid: QuestRaid = details.get("quest_raid")
	if quest_raid:
		quest_raid.settle(end == Status.SURVIVED, str(details.get("extract_kind", "")), inventory)
		outcome.quest_lines = quest_raid.summary_lines()
	elif raid_side == "pmc":  # Settled without a raid's live count: the kill list all at once.
		QuestLog.record_trick_kills(trick_kill_list)
		QuestLog.record_raid(outcome.kill_list, end == Status.SURVIVED, str(details.get("theme", "")), int(details.get("floor", 0)))
	SaveManager.save_game()
	return outcome


func _move_to_stash(inventory: Inventory) -> void:
	var carried: Array[ItemInstance] = []
	for slot: String in inventory.equipment:
		var item := inventory.unequip(slot)
		if item:
			carried.append(item)
	for item in inventory.pockets.items.duplicate():
		inventory.pockets.remove(item)
		carried.append(item)
	for item in carried:
		if GameState.stash.add(item):
			moved_to_stash.append(item)
		else:
			left_behind.append(item)
