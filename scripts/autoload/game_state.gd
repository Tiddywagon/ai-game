extends Node
## Autoload "GameState": the current player profile, inventory (equipment, pockets and what's in
## them), skills and stash, plus the raid being set up. Data only, apart from add_xp(), the one place
## experience is added (it raises the level). SaveManager writes it to disk and reads it back.

## The player's level went up (add_xp()): several levels at once give one signal.
signal level_changed(old_level: int, new_level: int)
## Skill `id` went up (Skills.add()): several levels at once give one signal.
signal skill_levelled(id: String, old_level: int, new_level: int)

enum Faction { NONE, BEAR, USEC }

## Starting reputation bonus by faction (DESIGN.md §3): a trader id from TraderTable.
const FACTION_TRADER: Dictionary[Faction, String] = {Faction.BEAR: "bulat", Faction.USEC: "tinker"}
## The insurer a new profile uses (an id in data/config/insurers.json).
const DEFAULT_INSURER := "bulat"
const FACTION_REP_BONUS := 0.05
## Starting money for a new character (DESIGN.md §14).
const START_ROUBLES := 500_000
const START_DOLLARS := 0
## What a new character's hotkeys 1-5 use (item ids; DESIGN.md §17.1).
const DEFAULT_HOTKEYS := ["bandage", "painkillers", "ai2_medkit", "frag_grenade", "flashbang_grenade"]
const HOTKEY_COUNT := 5
## A new character starts with full energy and hydration (DESIGN.md §13.7).
const START_ENERGY := 100.0
const START_HYDRATION := 100.0

var faction: Faction = Faction.NONE
var level: int = 1
var xp: int = 0
var roubles: int = START_ROUBLES
var dollars: int = START_DOLLARS
## Drip: the cosmetic currency (DESIGN.md §6.7): earned from extracts, kills, quests, daily and weekly
## tasks, levels and 360 trick-shot kills; spent only on the slot machine. Never money: nothing buys,
## sells or trades it.
var drip: int = 0
## 360 trick shots over the whole profile: rounds that hit, and kills.
var trick_shots := {"hits": 0, "kills": 0}
## Trader id (TraderTable) -> {"level": loyalty level 1-4, "reputation": float, "spent": money spent in
## roubles (dollars at Progression.dollar_rate()), "barter_reputation": the part of the reputation barters
## earned (capped)} (DESIGN.md §10).
var trader_loyalty: Dictionary = {}
## Trader id -> {"restock": unix time of the next restock, "number": restocks so far (1: the first
## stock), "bought": {offer id: how many bought since the last restock}, "wanted": {item id: how many of
## that Wanted item sold to them since}} (DESIGN.md §10, TraderStock).
var trader_stock: Dictionary = {}
## The stash grid (DESIGN.md §8). Its size comes from the hideout's Stash station (Hideout.stash_size()).
var stash: InventoryGrid
## Equipment, pockets and everything in them.
var inventory := Inventory.new()
## Skill id (Skills) -> {"level": 0-50, "points": toward the next level}.
var skills: Dictionary = {}
## Lifetime stats (Stats; DESIGN.md §16.2): raids, kills, shots, damage, loot, money, quests, crafts.
var stats: Dictionary = {}
## Quest id -> {"state": "active" or "completed", "progress": [handed over so far, per objective]}.
## Quests not in here haven't been accepted (DESIGN.md §11, QuestLog). An entry may also have "given":
## how many times the quest's items (a marker) were handed out (accepting, and each free retake).
var quests: Dictionary = {}
## The quests tracked on the HUD (ids, at most QuestLog.MAX_TRACKED; QuestLog.set_tracked()).
var quest_tracked: Array[String] = []
## Hideout station id -> level built (DESIGN.md §9, Hideout). Missing: not built. The Stash starts at
## level 1 (Hideout.starting_levels()).
var hideout: Dictionary = {}
## What the hideout is doing over real time (DESIGN.md §9, HideoutWork): handed-over items, builds,
## crafts, fuel, production, graphics cards, the Gym and cosmetics.
var hideout_state: Dictionary = {}
## The PMC's energy and hydration (DESIGN.md §13.7): carried from raid to raid, recovering over real
## time out of raid (Consumables.recover_profile()), from `metabolism_time` (Unix seconds, 0: not yet).
var energy := START_ENERGY
var hydration := START_HYDRATION
var metabolism_time := 0.0
## Insured items on their way back (DESIGN.md §2, Insurance): {"item": ItemInstance.to_dict(), "due":
## unix time, "insurer"}, delivered to the stash once due and there's room (Insurance.deliver_due()).
## An item an old save had nowhere to put waits here too, marked Insurance.FROM_SAVE (SaveManager).
var insurance_pending: Array = []
## The trader you insure with (an id in data/config/insurers.json).
var insurer := DEFAULT_INSURER
## Hotkeys 1-5: the item id each one uses (the first one you carry), "" for none.
var hotkeys: Array = DEFAULT_HOTKEYS.duplicate()
## Points of interest you've been in, by map (DESIGN.md §5.2): {map id: [POI ids]}.
var explored: Dictionary = {}
## Saved loadouts (DESIGN.md §16.6, LoadoutPresets), at most LoadoutPresets.MAX: each {"name", "slots":
## {slot: {"id", "parts": {slot path: part id}, "upgrade", "ammo", "rounds"}}, "pockets" / "rig" /
## "backpack": [{"id", "count"}]}.
var loadout_presets: Array = []
## The LOADOUT screen's auto-equip options (DESIGN.md §16.6, LoadoutPlanner.clean_options()): {"budget":
## roubles, 0 for no limit, "protect_legendary"}.
var auto_equip: Dictionary = {"budget": 0, "protect_legendary": false}
## Custom quick-buy cards (QuickBuy.save_custom(), DESIGN.md §16.6), up to QuickBuyTable.max_custom():
## cards like those in data/quick_buy/ with "custom": true and "left_out" (what no trader sold).
var quick_buys: Array = []
## Your side of the flea market (DESIGN.md §10, FleaMarket): {"pressure": {item id: {"value": share,
## "bucket": the drift bucket it was set in}}, "bought": {listing id: true} (listings still up that you
## bought), "listings": your own listings, "next_id": the next one's number, "clock": the market's clock
## (unix time it was last brought up to date; it never runs backwards)}.
var flea: Dictionary = FleaMarket.blank()
## Collectible figures (DESIGN.md §6.6, Figures): {"shelf": {slot: ItemInstance} (the figures on the
## Collectors Shelf: kept there, not in the stash), "seen": [figure ids you've owned], "spin": {"day",
## "used"} (free Drip spins used on which real day)}.
var figures: Dictionary = Figures.blank()
## Daily and weekly operational tasks (DESIGN.md §11, Operations): {"seed" (the profile's roll seed),
## "daily": {"number" (the day rolled), "level" (yours at the roll), "tasks", "bonus": {"roubles", "xp",
## "paid"}}, "weekly": {"number", "level", "tasks"}, "owed": [reward items waiting for room]}.
var operations: Dictionary = Operations.blank()
## Cosmetic skins and the slot machine (DESIGN.md §6.7, Cosmetics): {"seed", "rolls", "pity", "spins",
## "owned": {skin id: wear} (the collection), "applied": {skin id: wear} (on your items), "outfits":
## {faction: skin id}, "last": [the last spin's results], "banked" (free spins won on lottery tickets)}.
var cosmetics: Dictionary = Cosmetics.blank()
## Scratch-off lottery tickets (DESIGN.md §6.8, Lottery): {"seed" (the profile's roll seed), "cards" (the
## next card's number), "card" (the last card rolled: its prize, panels and whether it's paid)}.
var lottery: Dictionary = Lottery.blank()
## Relics and synergies (DESIGN.md §6.10, RelicRecords): {"codex": [synergy ids found], "trophies":
## [{"id", "floor", "time"}] (relic trophies for the Collectors Shelf)}. Relics themselves are raid-only.
var relics: Dictionary = RelicRecords.blank()
## Scav runs (DESIGN.md §2, ScavRuns): your Scav karma (Mole's standing, -6 to +6), the unix time the
## next Scav run is ready (0: ready), and this cooldown cycle's Scav kit (null until it's rolled; used up
## when you deploy).
var scav_karma := 0.0
var scav_ready_at := 0.0
var scav_kit: Inventory = null
## The descent under way (FloorRun; DESIGN.md §2, §5.3): its seed, side, floor, deepest floor, floors
## cleared, kills, bosses, the floor-entry gear and tallies; {} when there is none. Saved: a run the game
## closed on is resumed or abandoned from the main menu.
var run: Dictionary = {}
## What the last save upgrade exchanged, said once by the main menu (SaveManager.NOTES_KEY: the old maps'
## keys). Not saved.
var upgrade_notes: Array[String] = []
## The raid being set up or played: {"map": map id, "side": "pmc" or "scav", "loadout": Inventory,
## "offset": seconds into the raid a Scav run joins (RaidSetup rolls it; ScavRuns)}. Not saved.
var raid: Dictionary = {}
## The screen the main menu opens when it loads ("hideout" after a raid's summary; "" for none). Not
## saved.
var menu_return := ""


func _ready() -> void:
	_reset(Faction.NONE)


## A fresh level-1 character of the given faction, with the faction's starter kit equipped and its
## starter stash (DESIGN.md §16.4, data/config/factions.json).
func new_profile(new_faction: Faction) -> void:
	_reset(new_faction)
	_give_starter_kit()
	Operations.update()  # Today's dailies and this week's weeklies.


## True once the player has picked a faction (or loaded a save).
## Synergy `id` found (the Synergy Codex, DESIGN.md §6.10). True the first time.
func discover_synergy(id: String) -> bool:
	return RelicRecords.discover(id)


func has_profile() -> bool:
	return faction != Faction.NONE


## What a PMC takes into a raid: a copy of the inventory. (Raid results aren't written back yet.)
func pmc_loadout() -> Inventory:
	return inventory.duplicate_deep()


## A copy of this cooldown cycle's Scav kit (DESIGN.md §16.3, ScavRuns.kit(): rolled once a cycle, by
## your karma's kit tier): nothing from the stash is at risk.
func scav_loadout() -> Inventory:
	return ScavRuns.kit().duplicate_deep()


## Puts item `id` on hotkey `index` (0-4; "" clears it), taking it off any other hotkey.
func set_hotkey(index: int, id: String) -> void:
	for i in hotkeys.size():
		if hotkeys[i] == id:
			hotkeys[i] = ""
	if index >= 0 and index < HOTKEY_COUNT:
		hotkeys[index] = id


## The hotkey (0-4) item `id` is on, or -1.
func hotkey_of(id: String) -> int:
	return hotkeys.find(id) if id != "" else -1


## Adds `amount` experience: raid settle (RaidOutcome) and quest turn-in (QuestLog) come through here.
## The level rises as experience crosses Progression's thresholds, several levels at once if need be,
## and never falls; a level-up emits level_changed and checks every trader's loyalty again
## (Trading.update_all_loyalty()) and pays drip.json's Drip per level gained. Returns how many levels
## were gained.
func add_xp(amount: int) -> int:
	if amount > 0:
		xp += amount
	var old_level := level
	level = maxi(level, Progression.level_for_xp(xp))
	if level == old_level:
		return 0
	drip += SkinTable.level_drip() * (level - old_level)  # Drip for every level gained (DESIGN.md §6.7).
	level_changed.emit(old_level, level)
	Trading.update_all_loyalty()
	return level - old_level


## Marks POI `poi_id` on `map_id` explored. False if it already was.
func explore(map_id: String, poi_id: String) -> bool:
	var list: Array = explored.get(map_id, [])
	if poi_id in list:
		return false
	list.append(poi_id)
	explored[map_id] = list
	return true


## How many of `map_id`'s points of interest you've explored (that still exist).
func explored_count(map_id: String) -> int:
	var ids := PoiTable.for_place(map_id).map(func(entry: Dictionary) -> String: return str(entry.get("id", "")))
	return explored.get(map_id, []).filter(func(id: String) -> bool: return id in ids).size()


## Share (0-1) of `map_id`'s points of interest you've explored.
func exploration(map_id: String) -> float:
	var total := PoiTable.for_place(map_id).size()
	return float(explored_count(map_id)) / total if total > 0 else 0.0


func _reset(new_faction: Faction) -> void:
	faction = new_faction
	level = 1
	xp = 0
	roubles = START_ROUBLES
	dollars = START_DOLLARS
	drip = 0
	trick_shots = {"hits": 0, "kills": 0}
	energy = START_ENERGY
	hydration = START_HYDRATION
	metabolism_time = 0.0
	hideout = Hideout.starting_levels()
	hideout_state = HideoutWork.blank()
	stash = InventoryGrid.new(Hideout.stash_size(), &"stash")
	trader_loyalty = {}
	for trader in TraderTable.ids():
		trader_loyalty[trader] = {"level": 1, "reputation": 0.0, "spent": 0, "barter_reputation": 0.0}
	if FACTION_TRADER.has(faction):
		trader_loyalty[FACTION_TRADER[faction]]["reputation"] += FACTION_REP_BONUS
	trader_stock = {}
	TraderStock.refresh_all()  # Full stock, restocks a period from now.
	inventory = Inventory.new()
	quests = {}
	quest_tracked = []
	insurance_pending = []
	insurer = DEFAULT_INSURER
	hotkeys = DEFAULT_HOTKEYS.duplicate()
	explored = {}
	loadout_presets = []
	auto_equip = LoadoutPlanner.clean_options({})
	quick_buys = []
	flea = FleaMarket.blank()
	figures = Figures.blank()
	operations = Operations.blank()
	cosmetics = Cosmetics.blank()
	lottery = Lottery.blank()
	relics = RelicRecords.blank()
	scav_karma = ScavRuns.start_karma()
	scav_ready_at = 0.0
	scav_kit = null
	run = {}
	skills = Skills.blank()
	stats = Stats.blank()


func _give_starter_kit() -> void:
	inventory = Inventory.starter(Factions.of_profile(faction))
	stash.load_array(Factions.starter_stash(Factions.of_profile(faction)))


## Converts the profile and stash to plain data for saving as JSON.
func to_dict() -> Dictionary:
	return {
		"profile": {
			"faction": Faction.find_key(faction),
			"level": level,
			"xp": xp,
			"roubles": roubles,
			"dollars": dollars,
			"drip": drip,
			"trick_shots": trick_shots.duplicate(),
			"trader_loyalty": trader_loyalty.duplicate(true),
			"trader_stock": trader_stock.duplicate(true),
			"inventory": inventory.to_dict(),
			"skills": skills.duplicate(true),
			"stats": stats.duplicate(true),
			"quests": quests.duplicate(true),
			"quest_tracked": quest_tracked.duplicate(),
			"hideout": hideout.duplicate(),
			"hideout_state": HideoutWork.to_save(),
			"metabolism": {"energy": snappedf(energy, 0.01), "hydration": snappedf(hydration, 0.01), "time": metabolism_time},
			"insurance_pending": insurance_pending.duplicate(true),
			"insurer": insurer,
			"hotkeys": hotkeys.duplicate(),
			"explored": explored.duplicate(true),
			"loadout_presets": loadout_presets.duplicate(true),
			"auto_equip": auto_equip.duplicate(),
			"quick_buys": quick_buys.duplicate(true),
			"flea": FleaMarket.to_save(),
			"figures": Figures.to_save(),
			"operations": Operations.to_save(),
			"cosmetics": Cosmetics.to_save(),
			"lottery": Lottery.to_save(),
			"relics": RelicRecords.to_save(),
			"scav": {"karma": scav_karma, "ready_at": scav_ready_at, "kit": scav_kit.to_dict() if scav_kit else null},
			"run": run.duplicate(true),
		},
		"stash": stash.to_array(),
	}


## {key: whole number} from saved {key: number} data (JSON reads every number as a float).
static func _counts(saved: Variant) -> Dictionary:
	var result := {}
	if saved is Dictionary:
		for key: Variant in saved:
			result[str(key)] = int(saved[key])
	return result


## Restores the profile and stash from to_dict() data (older save versions are brought up to date
## first: SaveManager.upgrade()). Missing fields keep new-profile defaults. JSON turns every number into a
## float, so whole numbers are converted back with int(). The level is worked out again from the
## experience (never lower than the saved level), and loyalty levels are checked against it. Stations
## built from the start (the Stash) are never below their start level, and the stash takes its size
## from the Stash's level before its items load (items in the added rows keep their places). Items an
## old save had somewhere that's gone (SaveManager.LOOSE_KEY: headsets off helmets) go in the stash; one
## with no room waits in insurance_pending (due at once, marked Insurance.FROM_SAVE, no insurer),
## delivered when there's room. So does a figure the Collectors Shelf can't hold any more
## (Figures.from_save()). What a save upgrade exchanged is kept in upgrade_notes for the main menu.
func from_dict(data: Dictionary) -> void:
	data = SaveManager.upgrade(data)
	upgrade_notes.assign(data.get(SaveManager.NOTES_KEY, []).map(func(line: Variant) -> String: return str(line)))
	var profile: Dictionary = data.get("profile", {})
	_reset(Faction.get(profile.get("faction", "NONE"), Faction.NONE))
	xp = int(profile.get("xp", xp))
	level = maxi(int(profile.get("level", level)), Progression.level_for_xp(xp))
	roubles = int(profile.get("roubles", roubles))
	dollars = int(profile.get("dollars", dollars))
	drip = int(profile.get("drip", 0))
	var saved_metabolism: Dictionary = profile.get("metabolism", {})
	energy = float(saved_metabolism.get("energy", START_ENERGY))
	hydration = float(saved_metabolism.get("hydration", START_HYDRATION))
	metabolism_time = float(saved_metabolism.get("time", 0.0))
	var saved_tricks: Dictionary = profile.get("trick_shots", {})
	trick_shots = {"hits": int(saved_tricks.get("hits", 0)), "kills": int(saved_tricks.get("kills", 0))}

	var saved_loyalty: Dictionary = profile.get("trader_loyalty", {})
	for trader in saved_loyalty:
		if not trader_loyalty.has(trader):
			continue  # A trader that no longer exists.
		var entry: Dictionary = saved_loyalty[trader]
		trader_loyalty[trader] = {
			"level": clampi(int(entry.get("level", 1)), 1, TraderTable.max_loyalty(trader)),
			"reputation": float(entry.get("reputation", 0.0)),
			"spent": int(entry.get("spent", 0)),
			"barter_reputation": float(entry.get("barter_reputation", 0.0)),
		}

	var saved_stock: Dictionary = profile.get("trader_stock", {})
	for trader: String in saved_stock:
		var entry: Dictionary = saved_stock[trader]
		if trader_stock.has(trader) and entry.has("restock"):  # Older saves have none: full stock from now.
			trader_stock[trader] = {"restock": float(entry.restock), "number": maxi(int(entry.get("number", 1)), 1),
				"bought": _counts(entry.get("bought", {})), "wanted": _counts(entry.get("wanted", {}))}
	TraderStock.refresh_all()  # Restocks that came due while the game was closed.

	if profile.has("inventory"):
		inventory = Inventory.from_dict(profile.inventory)
	elif profile.has("equipment"):
		# Version 2: slot -> item id, plus the loaded ammo and a list of pocket stacks.
		inventory = Inventory.from_v2(profile.equipment, str(profile.get("weapon_ammo", "")), profile.get("pockets", []))
		inventory.equip("secure", ItemInstance.create("secure_alpha"))
	elif has_profile():
		# Version 1, from before equipment existed: start with the faction's starter kit worn.
		inventory = Inventory.starter(Factions.of_profile(faction))
	var saved_quests: Dictionary = profile.get("quests", {})
	for quest: String in saved_quests:
		var entry: Dictionary = saved_quests[quest]
		quests[quest] = {"state": str(entry.get("state", "active")),
			"progress": entry.get("progress", []).map(func(n: Variant) -> int: return int(n))}
		if int(entry.get("given", 0)) > 0:
			quests[quest].given = int(entry.given)
	quest_tracked = []
	for id: Variant in profile.get("quest_tracked", []):
		if quest_tracked.size() < QuestLog.MAX_TRACKED and not str(id) in quest_tracked:
			quest_tracked.append(str(id))
	insurance_pending = profile.get("insurance_pending", []).duplicate(true)
	insurer = str(profile.get("insurer", DEFAULT_INSURER))
	var saved_hotkeys: Array = profile.get("hotkeys", DEFAULT_HOTKEYS)
	for i in HOTKEY_COUNT:
		hotkeys[i] = str(saved_hotkeys[i]) if i < saved_hotkeys.size() else ""
	var saved_explored: Dictionary = profile.get("explored", {})
	for map_id: String in saved_explored:
		explored[map_id] = saved_explored[map_id].map(func(id: Variant) -> String: return str(id))
	var saved_scav: Dictionary = profile.get("scav", {}) if profile.get("scav") is Dictionary else {}
	scav_karma = ScavRuns.clamp_karma(float(saved_scav.get("karma", scav_karma)))
	scav_ready_at = float(saved_scav.get("ready_at", 0.0))
	scav_kit = ScavRuns.kit_from_save(saved_scav.get("kit"))  # One with an item that's gone: rolled afresh.
	var saved_run: Variant = profile.get("run")  # None before version 24.
	run = (saved_run as Dictionary).duplicate(true) if saved_run is Dictionary and saved_run.has("seed") and saved_run.get("gear") is Dictionary else {}
	for key: String in ["seed", "start", "floor", "deepest", "cleared", "kills", "bosses"]:
		if run.has(key):
			run[key] = int(run[key])
	var saved_hideout: Dictionary = profile.get("hideout", {})
	for station: String in saved_hideout:
		hideout[station] = maxi(int(saved_hideout[station]), int(hideout.get(station, 0)))
	hideout_state = HideoutWork.from_save(profile.get("hideout_state"))
	skills = Skills.from_save(profile.get("skills", {}))  # A version 19 save's progress becomes points.
	stats = Stats.from_save(profile.get("stats"))  # None before version 20: all 0.

	loadout_presets = LoadoutPresets.sanitize(profile.get("loadout_presets", []))
	auto_equip = LoadoutPlanner.clean_options(profile.get("auto_equip", {}))
	quick_buys = QuickBuy.sanitize(profile.get("quick_buys", []))
	flea = FleaMarket.from_save(profile.get("flea"))
	figures = Figures.from_save(profile.get("figures"))  # After the hideout: the shelf's level says how many it holds.

	stash.resize(Hideout.stash_size())
	stash.load_array(data.get("stash", []))
	for entry: Variant in data.get(SaveManager.LOOSE_KEY, []):
		var item := ItemInstance.from_dict(entry) if entry is Dictionary else null
		if item and not stash.add(item):
			insurance_pending.append({"item": item.to_dict(), "due": 0.0, "insurer": "", Insurance.FROM_SAVE: true})
	for item: ItemInstance in figures.get("loose", []):  # Figures the shelf can't hold any more: never lost.
		if not stash.add(item):
			insurance_pending.append({"item": item.to_dict(), "due": 0.0, "insurer": "", Insurance.FROM_SAVE: true})
	figures.erase("loose")
	Figures.update_seen()
	Trading.update_all_loyalty()
	HideoutWork.update()  # Builds, crafts, fuel and production carry on from the saved clock to now.
	# Before version 21 there were no tasks: the seed comes from the save itself, so reloading the same
	# old save rolls the same set. Then the sets catch up with the clock (a reset while the game was
	# closed pays the finished tasks and rolls the new set).
	operations = Operations.from_save(profile.get("operations"), JSON.stringify(profile).hash())
	Operations.update()
	# Before version 22 there were no skins: an empty collection (the Drip stays), seeded from the save.
	# Skins recorded on items that no item carries go back to the collection (never lost outside a raid).
	cosmetics = Cosmetics.from_save(profile.get("cosmetics"), ("skins:" + JSON.stringify(profile)).hash())
	Cosmetics.reconcile(false)
	# Before version 23 there were no lottery tickets: no cards, seeded from the save. A card rolled but not
	# paid (the game closed on the scratch screen) is paid now, once: the save it came from still holds it
	# unpaid only until the next save.
	lottery = Lottery.from_save(profile.get("lottery"), ("tickets:" + JSON.stringify(profile)).hash())
	Lottery.settle()
	# Before version 27 there were no relics: nothing found in the Synergy Codex, no relic trophies.
	relics = RelicRecords.from_save(profile.get("relics"))
