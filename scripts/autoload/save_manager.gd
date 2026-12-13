extends Node
## Autoload "SaveManager": saves and loads GameState (profile + stash) as JSON (DESIGN.md §15).
## The main menu loads the save at start-up and saves when a new profile is created.
## The file lives in Godot's user folder, e.g. on Windows:
## %APPDATA%\Godot\app_userdata\How to Extract\savegame.json
## The game was called "AI Game" before, and Godot names the user folder after the project: on the
## first start under the new name, migrate_user_folder() copies the save and the settings over.

const SAVE_PATH := "user://savegame.json"
## Increase when the save format changes, and convert old saves in load_game().
## Version 2 added equipment, pockets and skills; version 1 saves get the starter kit equipped.
## Version 3 stores the inventory as item instances in grids (with container contents and loaded
## rounds); version 2 equipment and pockets are converted, and get the Alpha secure container.
## Version 4 keeps each gun's rounds with their Found-in-Raid status (version 3 rounds load as not
## found in raid), and adds quests and hideout station levels.
## Version 5 adds weapon mods and durability (older guns load with their default parts, as new).
## Version 6 adds Drip and trick-shot stats (older profiles start at 0).
## Version 7 adds insurance: insured items and returns waiting for room in the stash (older saves have
## neither).
## Version 8 adds explored points of interest, the insurer you pick and timed insurance returns
## ({"item", "due", "insurer"}; version 7 returns waiting for room arrive at once).
## Version 9 renames the traders (DESIGN.md §10) and adds the reputation barters earned with each
## ("barter_reputation", 0 for older saves). Older saves get the new ids everywhere a trader id is
## saved (TRADER_IDS_V8): loyalty (Jaeger's merges into Bulat's: the higher level and reputation, the
## money spent added up; Mole starts fresh), the insurer you pick, insurance returns on their way and
## the insurer on every item (nested contents and parts too). Version 9 also raised every quest's
## reputation and moved USEC's starting bonus from The Broker to Tinker, so older saves get their
## reputation counted again (_recount_reputation()). The level is worked out again from the experience
## whatever the version (GameState.from_dict()).
## Version 10 adds trader stock (DESIGN.md §10, TraderStock): per trader the next restock time, the
## restock number, how many of each limited offer was bought since the last restock (by offer id; the
## fence's worn gear too) and how many of each Wanted item was sold. The Wanted lists and the fence's
## stock are rolled again from the trader and the restock number, so they aren't saved. Older saves
## start with full stock and a restock one period from loading.
## Version 11 adds the hideout's Stash station (DESIGN.md §8, §9): its level, saved with the other
## stations, sets the stash's size (no size is saved), so the stash is sized from it before its items
## load. Older saves get the Stash at level 1, the 10 × 30 they had; older builds refuse a version 11
## save, which could hold items past row 30.
## Version 12 makes the headset a character slot and adds the face cover slot and loadout presets
## (DESIGN.md §7, §12.2, §16.6). A headset fitted to a helmet in an older save (worn, in the stash or
## anywhere inside a container, at any depth) comes off the helmet (helmets have no headset slot any
## more): onto the headset slot if the helmet is worn and that slot is free, else into the stash as a
## loose item (upgrade() lists those under LOOSE_KEY; GameState.from_dict() places them, and one with
## no room waits in insurance_pending until there is, marked "from_save": Insurance announces it as an
## item from your old save, not an insurance return). An insured helmet's headset stays insured, with
## the helmet's insurer. A helmet on its way back from insurance (in either pending format) sends its
## headset back beside it, due at the same time. Older saves have no presets.
## Version 13 adds the LOADOUT screen's auto-equip options (DESIGN.md §16.6): "auto_equip": {"budget":
## roubles, 0 for no limit, "protect_legendary"}. Older saves get no limit and protect off (nothing to
## change in upgrade(): GameState.from_dict() fills them in).
## Version 14 adds Scav runs (DESIGN.md §2, ScavRuns): profile "scav" {"karma" (Mole's standing, -6 to
## +6), "ready_at" (unix time the next Scav run is ready; 0: ready), "kit" (this cooldown cycle's Scav
## kit, an inventory, or null until it's rolled)}. Older saves get karma 0, no cooldown and no kit
## (_upgrade_to_v14(), for any older version), and Mole's loyalty level follows the karma (LL1 at 0)
## whatever was saved for him.
## Version 15 adds custom quick-buy cards (DESIGN.md §16.6, QuickBuy): profile "quick_buys", up to five
## cards saved from your gear ({"id", "name", "custom", "gear", "parts", "rounds", "carried",
## "left_out"}), cleaned on load (QuickBuy.sanitize(): lines whose item or trader is gone are named in
## left_out). Older saves have none (nothing to change in upgrade(): GameState.from_dict() starts the
## list empty).
## Version 16 adds the flea market (DESIGN.md §10, FleaMarket): profile "flea" {"pressure": {item id:
## {"value", "bucket"}}, "bought": [listing ids still up that you bought], "listings": your own listings
## ({"id", "item", "price", "fee", "market", "listed", "ends", "sells", "state"}), "next_id", "clock" (the
## market's clock, unix time)}. The market's own listings are rolled again from the clock, so only what
## you bought is saved. Older saves start with none of it (nothing to change in upgrade():
## GameState.from_dict() starts it blank).
## Version 17 adds the hideout's real-time state (DESIGN.md §9, HideoutWork): profile "hideout_state"
## {"clock", "handed", "builds", "crafts", "ready", "power_on", "fuel", "production", "cards",
## "gym_ready", "cosmetics"}. Station levels stay in "hideout" as before, so older saves keep every level
## they built; they start with nothing handed over, building or crafting (crafts were instant before
## version 17), the generator on with no fuel and the clock at the moment they load (nothing to change in
## upgrade(): GameState.from_dict() starts the block blank).
## Version 18 adds collectible figures (DESIGN.md §6.6, Figures): profile "figures" {"shelf": [{"slot",
## "item"}] (the figures on the Collectors Shelf, each a whole item with its found-in-raid status: they
## aren't in the stash), "seen": [figure ids you've owned], "spin": {"day", "used"} (free Drip spins used
## on which real day)}. Older saves start with an empty shelf, nothing seen and no spin used (nothing to
## change in upgrade(): GameState.from_dict() starts the block blank); a figure a save has on a slot
## the shelf can't hold goes to the stash.
## Version 19 adds the quest system's new state (DESIGN.md §11, QuestLog): profile "quest_tracked" (up
## to three quest ids tracked on the HUD) and, on a quest's entry, "given" (how many times its quest
## items were handed out). Progress stays one number per objective, as before, so older saves keep every
## quest's state and progress (nothing to change in upgrade(): GameState.from_dict() tracks none).
## Version 20 adds skill points and lifetime stats (DESIGN.md §12.3, §16.2): each skill is saved as
## {"level", "points" (toward the next level)} instead of {"level", "progress" (0-1)}, for the new skills
## too (Covert movement, Crafting), and profile "stats" holds the lifetime stats (Stats). Older saves keep
## their XP, level and every skill level, the progress turned into points (Skills.from_save()), and start
## their stats at 0 (nothing to change in upgrade(): GameState.from_dict() does both).
## Version 21 adds the daily and weekly operational tasks (DESIGN.md §11, Operations): profile
## "operations" {"seed", "daily": {"number" (the day rolled), "level", "tasks", "bonus": {"roubles", "xp",
## "paid"}}, "weekly": {"number", "level", "tasks"}, "owed": [reward items waiting for room]}, each task
## with its objective, progress, rewards, re-rolls left and whether it's claimed. Older saves have none:
## they get a seed worked out from the save itself and today's and this week's sets rolled on load
## (nothing to change in upgrade(): GameState.from_dict() does it).
## Version 22 adds cosmetic skins and the Drip slot machine (DESIGN.md §6.7, Cosmetics): profile
## "cosmetics" {"seed", "rolls" (spins rolled: the next roll's number), "pity" (spins without an Epic or
## better), "spins", "owned": {skin id: wear} (the collection), "applied": {skin id: wear} (on your
## items), "outfits": {faction: skin id}, "last": [the last spin's results]}, and on each item
## "cosmetics": {slot: {"id", "wear"}}. The free spin's day was already saved with the figures (version
## 18). Older saves start with an empty collection and keep their Drip (nothing to change in upgrade():
## GameState.from_dict() starts the block blank, seeded from the save).
## Version 23 adds scratch-off lottery tickets (DESIGN.md §6.8, Lottery): profile "lottery" {"seed",
## "cards" (cards rolled: the next card's number), "card" (the last card: ticket, number, time, prize,
## panels, win, near_miss, fir, paid, result)}, the banked free spins in "cosmetics" ("banked") and the
## lifetime stats "tickets_scratched" and "best_ticket_win". Older saves start with no cards and no banked
## spins (nothing to change in upgrade(): GameState.from_dict() starts the block blank, seeded from the
## save); a card saved unpaid is paid when the save loads.
## Version 24 adds the descent run (DESIGN.md §2, §5.3, FloorRun): profile "run" {"seed", "side", "start",
## "floor", "deepest", "cleared", "kills", "bosses", "gear" (the floor-entry gear, with the in-raid
## found-in-raid marks "pending" and "brought" on its items), "carry" (the run's tallies at that floor
## entry)}, {} with no run under way, saved before floor 1 is built and at every floor entry; and the
## lifetime stats "deepest_pmc", "deepest_scav" and "floors_cleared". Older saves get no run (they were
## never saved mid-raid) and those stats at 0 (_upgrade_to_v24()).
## Version 25 puts the content on the floors (DESIGN.md §5.3, plan E19d): the old fixed maps' keys and map
## items are retired, so every one anywhere in an older save (the stash, your character, the secure
## container, containers inside them at any depth, the run's floor-entry gear, the Scav kit, flea
## listings, insurance returns) is exchanged (_upgrade_to_v25()): a key whose theme has locked rooms for
## the tier key (RETIRED_V24), with as large a share of its uses as the old key had left (at least one),
## plus roubles for any worth it had above the new key's; the others (the Customs Yard's dorm keys, the
## Factory exit key, the map items) for their worth in roubles (its value times the share of uses left).
## Explored points of interest move onto the themes' landmarks of the same id (MAP_THEMES_V24). What was
## exchanged is said once on the main menu (NOTES_KEY, GameState.upgrade_notes). Daily and weekly tasks
## saved on a map move onto its theme as they load (Operations._clean_task()).
## Version 26 adds special weapons (DESIGN.md §6.9, plan E21a): a special weapon's item saves its magazine
## and its own ammo pool ("loaded", "pool": ItemInstance.to_dict(); -1 for a pool that never runs out). No
## older save has one, so older saves load unchanged (upgrade() only stamps the version); a special weapon
## saved without them (a hand-edited save) comes in full (SpecialWeapons.fill()).
## Version 27 adds relics and synergies (DESIGN.md §6.10, plan E21b): the profile's "relics" block
## (RelicRecords: the Synergy Codex's found synergies, "codex", and the relic trophies for the Collectors
## Shelf, "trophies"), an item rolled into a container this raid ("chest": ItemInstance.from_chest, a Gold
## Tooth's bonus) and a descent's floor-entry carry with its Relic bar ("relics": RelicBar.to_save()).
## No older save has any of them, so older saves load unchanged (upgrade() only stamps the version):
## nothing found yet, no trophies, an empty bar.
const SAVE_VERSION := 27
## Where upgrade() lists items an old save had somewhere that no longer exists (version 12: headsets
## taken off helmets), for GameState.from_dict() to put in the stash. Never saved.
const LOOSE_KEY := "loose_items"
## Trader ids before version 9 -> the trader who took over (upgrade()).
const TRADER_IDS_V8 := {"prapor": "bulat", "therapist": "vera", "skier": "zoya", "peacekeeper": "broker",
	"mechanic": "tinker", "ragman": "stitch", "jaeger": "bulat"}
## The trader each faction's starting reputation went to before version 9 (old ids).
const FACTION_TRADER_V8 := {"BEAR": "prapor", "USEC": "peacekeeper"}


## The old fixed maps' keys and map items retired in version 25 and what each becomes: the tier key of
## its theme's floors, or "" for its worth in roubles (_upgrade_to_v25()).
const RETIRED_V24 := {"office_key": "foundry_office_key", "factory_lab_key": "foundry_office_key", "factory_exit_key": "",
	"dorm_key": "", "marked_key": "", "lodge_key": "pinewood_cabin_key", "cellar_key": "pinewood_cabin_key",
	"resort_west_key": "bayside_villa_key", "resort_east_key": "bayside_villa_key", "admin_office_key": "bayside_villa_key",
	"keycard_red": "lab_keycard", "keycard_violet": "lab_keycard", "keycard_black": "lab_keycard", "factory_map": "", "test_yard_map": ""}
## The old maps' floor themes (version 24 explored lists move onto them).
const MAP_THEMES_V24 := {"test_yard": "customs", "customs_yard": "customs", "factory": "foundry", "woodland": "pinewood",
	"shoreline": "bayside", "labs": "lab_zero"}
## Where upgrade() lists what an old save had exchanged (version 25), for the main menu to say once
## (GameState.upgrade_notes). Never saved.
const NOTES_KEY := "upgrade_notes"


## The user folder's name before the game was renamed "How to Extract" (migrate_user_folder()).
const OLD_FOLDER := "AI Game"
## What migrate_user_folder() copies: the save and the settings (Settings loads user://settings.cfg).
const MIGRATED_FILES: Array[String] = ["savegame.json", "settings.cfg"]


func _init() -> void:
	# Before any autoload reads the save or the settings (Settings comes after SaveManager).
	migrate_user_folder()


## Copies the save and the settings from the old user folder ("AI Game", next to this one) into the
## user folder when this one doesn't have them yet. The old folder is left as it is. `old_dir` and
## `new_dir` are for tests. Returns the files copied.
static func migrate_user_folder(old_dir := "", new_dir := "") -> Array[String]:
	var copied: Array[String] = []
	if new_dir == "":
		new_dir = OS.get_user_data_dir()
	if old_dir == "":
		old_dir = new_dir.get_base_dir().path_join(OLD_FOLDER)
	if old_dir.simplify_path() == new_dir.simplify_path() or not DirAccess.dir_exists_absolute(old_dir):
		return copied
	for file in MIGRATED_FILES:
		var from := old_dir.path_join(file)
		var to := new_dir.path_join(file)
		if FileAccess.file_exists(from) and not FileAccess.file_exists(to):
			DirAccess.make_dir_recursive_absolute(new_dir)
			if DirAccess.copy_absolute(from, to) == OK:
				copied.append(file)
	return copied


func has_save() -> bool:
	return FileAccess.file_exists(SAVE_PATH)


## Writes GameState to disk. Returns true on success.
func save_game() -> bool:
	var data := GameState.to_dict()
	data["version"] = SAVE_VERSION
	# Write a temporary file first, so a crash while saving can't corrupt the existing save.
	var temp_path := SAVE_PATH + ".tmp"
	var file := FileAccess.open(temp_path, FileAccess.WRITE)
	if file == null:
		push_error("SaveManager: can't write %s (%s)" % [temp_path, error_string(FileAccess.get_open_error())])
		return false
	file.store_string(JSON.stringify(data, "\t"))
	file.close()
	var err := DirAccess.rename_absolute(temp_path, SAVE_PATH)
	if err != OK:
		push_error("SaveManager: can't replace %s (%s)" % [SAVE_PATH, error_string(err)])
		return false
	return true


## Loads the save into GameState. Returns false if there is no usable save;
## GameState is left unchanged in that case.
func load_game() -> bool:
	if not has_save():
		return false
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	if not data is Dictionary:
		push_error("SaveManager: %s is not valid save data" % SAVE_PATH)
		return false
	if int(data.get("version", 0)) > SAVE_VERSION:
		push_error("SaveManager: the save was made by a newer version of the game")
		return false
	GameState.from_dict(data)
	return true


## Deletes the save file, e.g. when starting a new character.
func delete_save() -> void:
	if has_save():
		DirAccess.remove_absolute(SAVE_PATH)


## Save `data` brought up to SAVE_VERSION (a copy; GameState.from_dict() reads it). Version 8 and
## older: the version 9 trader ids and reputation (see the version notes). Version 9: nothing to change
## (no trader stock yet: GameState.from_dict() gives full stock and a restock from now). Version 10 and
## older: the Stash station at level 1. Version 11 and older: headsets off helmets (LOOSE_KEY lists the
## ones for the stash). Version 12: nothing to change (no auto-equip options: the defaults).
## Version 13 and older: Scav karma 0, no cooldown, no kit. Version 14: nothing to change (no custom
## quick-buy cards). Versions 15 to 22: nothing to change (no flea market, no hideout state, no figures, no
## tracked quests, no lifetime stats, no tasks, no skins, no lottery cards: blank). Version 23 and older:
## no descent run, the floor stats at 0 (_upgrade_to_v24()). Version 24 and older: the retired keys and
## map items exchanged, exploration moved onto the themes (_upgrade_to_v25()). Version 25: nothing to
## change (no special weapons, so no pools to load).
## Data with no version is taken as current.
func upgrade(data: Dictionary) -> Dictionary:
	var version := int(data.get("version", SAVE_VERSION))
	if version >= SAVE_VERSION:
		return data
	var result := data.duplicate(true)
	if version < 9:
		_upgrade_to_v9(result)
	if version < 11:
		_upgrade_to_v11(result)
	if version < 12:
		_upgrade_to_v12(result)
	if version < 14:
		_upgrade_to_v14(result)
	if version < 24:
		_upgrade_to_v24(result)
	if version < 25:
		_upgrade_to_v25(result)
	result.version = SAVE_VERSION
	return result


## Version 24 and older to version 25 (in place): every retired key and map item exchanged (RETIRED_V24),
## the roubles credited, explored points of interest moved onto the themes' landmarks, and a line for
## the main menu under NOTES_KEY when anything was exchanged.
func _upgrade_to_v25(result: Dictionary) -> void:
	var tally := {"keys": {}, "refunded": {}, "refund": 0}
	_retire_items(result, tally)
	var profile: Variant = result.get("profile")
	if not profile is Dictionary:
		return
	profile.roubles = int(profile.get("roubles", 0)) + int(tally.refund)
	if profile.get("explored") is Dictionary:
		var moved := {}
		for map_id: String in profile.explored:
			var place := str(MAP_THEMES_V24.get(map_id, map_id))
			for id: Variant in profile.explored[map_id]:
				var list: Array = moved.get_or_add(place, [])
				if not str(id) in list and not PoiTable.find(place, str(id)).is_empty():
					list.append(str(id))
			if PoiTable.maps().has(map_id):  # The practice yard and the Factory fixture keep their own too.
				moved[map_id] = (profile.explored[map_id] as Array).duplicate()
		profile.explored = moved
	var parts: Array[String] = []
	for id: String in tally.keys:
		var count := int(tally.keys[id])
		parts.append(("%d× %s" % [count, ItemDB.get_item(id).display_name]) if count > 1 else ItemDB.get_item(id).display_name)
	if not parts.is_empty() or int(tally.refund) > 0:
		var line := "The fixed maps are gone, and their keys with them."
		if not parts.is_empty():
			line += " Your old keys became the floors' keys: %s." % ", ".join(parts)
		if int(tally.refund) > 0:
			line += " %s for the rest (%d old keys and maps)." % [UiFormat.money(int(tally.refund)), int(tally.refunded.values().reduce(func(sum: int, n: int) -> int: return sum + n, 0))]
		result[NOTES_KEY] = [line]


## Finds every retired item (RETIRED_V24) in `value` (a save's dictionaries and lists, at any depth) and
## exchanges it (_retire()): one that becomes roubles is taken out of its list (or its slot emptied).
func _retire_items(value: Variant, tally: Dictionary) -> void:
	if value is Array:
		for i in range(value.size() - 1, -1, -1):
			var entry: Variant = value[i]
			if entry is Dictionary and RETIRED_V24.has(str(entry.get("id", ""))):
				if _retire(entry, tally):
					value.remove_at(i)
			else:
				_retire_items(entry, tally)
	elif value is Dictionary:
		for key: Variant in value.keys():
			var entry: Variant = value[key]
			if entry is Dictionary and RETIRED_V24.has(str(entry.get("id", ""))):
				if _retire(entry, tally):
					value[key] = null
			else:
				_retire_items(entry, tally)


## Exchanges the retired item `entry` (an item's saved dictionary): into its tier key, in place, with the
## old key's share of uses (at least one) and roubles for any worth above the new key's; or, with no
## tier key, for its worth in roubles (true: take it out). The worth is its value times its share of
## uses left (times its count).
func _retire(entry: Dictionary, tally: Dictionary) -> bool:
	var old_id := str(entry.id)
	var old: ItemData = ItemDB.get_item(old_id) if ItemDB.has_item(old_id) else null
	var count := maxi(int(entry.get("count", 1)), 1)
	var share := 1.0
	if old and old.category == ItemData.Category.KEY:
		var old_max := maxf(float(Keys.max_uses(old)), 1.0)
		share = clampf(float(entry.get("charges", old_max)) / old_max, 0.0, 1.0)
	var worth := float(old.base_value if old else 0) * share * count
	var new_id := str(RETIRED_V24[old_id])
	if new_id == "" or not ItemDB.has_item(new_id):
		tally.refund = int(tally.refund) + roundi(worth)
		tally.refunded[old_id] = int(tally.refunded.get(old_id, 0)) + count
		return true
	var data := ItemDB.get_item(new_id)
	var new_max := maxi(Keys.max_uses(data), 1)
	var left := clampi(ceili(new_max * share), 1, new_max)
	entry.id = new_id
	entry.erase("charges")
	if left < new_max:
		entry.charges = float(left)
	tally.refund = int(tally.refund) + maxi(roundi(worth - float(data.base_value) * left / new_max), 0)
	tally.keys[new_id] = int(tally.keys.get(new_id, 0)) + 1
	return false


## Version 23 and older to version 24 (in place): no descent under way, and the floor stats at 0.
func _upgrade_to_v24(result: Dictionary) -> void:
	var profile: Variant = result.get("profile")
	if not profile is Dictionary:
		return
	profile.run = {}
	if profile.get("stats") is Dictionary:
		for key: String in ["deepest_pmc", "deepest_scav", "floors_cleared"]:
			profile.stats[key] = 0


## Version 11 and older to version 12 (in place): every headset fitted to a helmet comes off it. The
## worn helmet's goes on the headset slot when that's free; every other one (a helmet in the pockets, a
## rig, the backpack, the secure container or the stash, at any depth) is listed under LOOSE_KEY for the
## stash. A pending insurance return's headset becomes a return of its own, due with the helmet.
func _upgrade_to_v12(result: Dictionary) -> void:
	var loose: Array = []
	var profile: Variant = result.get("profile")
	if profile is Dictionary:
		var inventory: Variant = profile.get("inventory")
		if inventory is Dictionary and inventory.get("equipment") is Dictionary:
			var equipment: Dictionary = inventory.equipment
			var helmet: Variant = equipment.get("helmet")
			if helmet is Dictionary:
				var worn := _take_headset(helmet)
				if not worn.is_empty() and not equipment.get("headset") is Dictionary:
					worn.x = 0
					worn.y = 0
					worn.rotated = false
					equipment.headset = worn
				elif not worn.is_empty():
					loose.append(worn)
			for slot: Variant in equipment:
				if equipment[slot] is Dictionary:
					_take_headsets_inside(equipment[slot], loose)
		if inventory is Dictionary and inventory.get("pockets") is Array:
			for entry: Variant in inventory.pockets:
				_take_headsets_from(entry, loose)
		if profile.get("insurance_pending") is Array:
			var returns: Array = []
			for entry: Variant in profile.insurance_pending:
				returns.append(entry)
				if not entry is Dictionary:
					continue
				# Version 7 kept a bare item dictionary (due at once, Insurance.pending()).
				var item: Variant = entry.get("item") if entry.has("item") else entry
				if not item is Dictionary:
					continue
				var parts: Array = []
				_take_headsets_from(item, parts)
				for part: Dictionary in parts:
					returns.append({"item": part, "due": entry.get("due", 0.0) if entry.has("item") else 0.0,
						"insurer": entry.get("insurer", "") if entry.has("item") else ""})
			profile.insurance_pending = returns
	if result.get("stash") is Array:
		for entry: Variant in result.stash:
			_take_headsets_from(entry, loose)
	for part: Dictionary in loose:
		part.x = -1  # No saved spot: it goes wherever there's room.
		part.y = -1
		part.rotated = false
	result[LOOSE_KEY] = loose


## Takes the headset off the item dictionary `item` (its "mods" entry "headset") and returns it ({} if
## it has none). An insured helmet's insurance covered its headset, so the headset stays insured, with
## the same insurer.
func _take_headset(item: Dictionary) -> Dictionary:
	var mods: Variant = item.get("mods")
	if not mods is Dictionary or not mods.get("headset") is Dictionary:
		return {}
	var headset: Dictionary = mods.headset
	mods.erase("headset")
	if item.get("insured", false):
		headset.insured = true
		if str(item.get("insurer", "")) != "":
			headset.insurer = str(item.insurer)
	return headset


## `entry` (an item dictionary) and everything inside it: each headset taken off a helmet goes into `into`.
func _take_headsets_from(entry: Variant, into: Array) -> void:
	if not entry is Dictionary:
		return
	var headset := _take_headset(entry)
	if not headset.is_empty():
		into.append(headset)
	_take_headsets_inside(entry, into)


## Everything inside item dictionary `entry` (its contents, at any depth), as _take_headsets_from().
func _take_headsets_inside(entry: Dictionary, into: Array) -> void:
	if entry.get("contents") is Array:
		for inside: Variant in entry.contents:
			_take_headsets_from(inside, into)


## Version 13 and older to version 14 (in place): Scav runs, starting at karma 0 (Mole's standing), ready
## now, with no kit rolled yet; Mole's loyalty level goes back to what karma 0 gives (LL1).
func _upgrade_to_v14(result: Dictionary) -> void:
	var profile: Variant = result.get("profile")
	if not profile is Dictionary:
		return
	if not profile.get("scav") is Dictionary:
		profile.scav = {"karma": ScavRuns.start_karma(), "ready_at": 0.0, "kit": null}
	var loyalty: Variant = profile.get("trader_loyalty")
	if loyalty is Dictionary:
		for trader_id: String in loyalty:
			if TraderTable.follows_karma(trader_id) and loyalty[trader_id] is Dictionary:
				loyalty[trader_id].level = TraderTable.karma_level(trader_id, float(profile.scav.get("karma", 0.0)))


## Version 10 and older to version 11 (in place): the Stash station, at level 1 (the stash they had).
func _upgrade_to_v11(result: Dictionary) -> void:
	var profile: Variant = result.get("profile")
	if not profile is Dictionary:
		return
	if not profile.get("hideout") is Dictionary:
		profile.hideout = {}
	profile.hideout[Hideout.STASH] = maxi(int(profile.hideout.get(Hideout.STASH, 0)), 1)


## Version 8 and older to version 9 (in place): the new trader ids and reputation.
func _upgrade_to_v9(result: Dictionary) -> void:
	var profile: Dictionary = result.get("profile", {})
	var loyalty: Dictionary = profile.get("trader_loyalty", {})
	var renamed := {}
	for old_id: String in loyalty:
		var id: String = TRADER_IDS_V8.get(old_id, old_id)
		var entry: Dictionary = loyalty[old_id]
		if not renamed.has(id):
			renamed[id] = entry.duplicate()
			continue
		var kept: Dictionary = renamed[id]  # Two old traders became one (Jaeger into Bulat).
		kept.level = maxi(int(kept.get("level", 1)), int(entry.get("level", 1)))
		kept.reputation = maxf(float(kept.get("reputation", 0.0)), float(entry.get("reputation", 0.0)))
		kept.spent = int(kept.get("spent", 0)) + int(entry.get("spent", 0))
	_recount_reputation(renamed, str(profile.get("faction", "NONE")), profile.get("quests", {}))
	if profile.has("trader_loyalty") or not renamed.is_empty():
		profile.trader_loyalty = renamed
	if profile.has("insurer"):
		profile.insurer = TRADER_IDS_V8.get(str(profile.insurer), str(profile.insurer))
	_rename_insurers(profile.get("inventory", {}))
	_rename_insurers(profile.get("insurance_pending", []))
	_rename_insurers(result.get("stash", []))


## Before version 9 a trader's reputation came only from their quests and the faction bonus. Each
## trader in `loyalty` (version 9 ids) gets the faction bonus (GameState.FACTION_TRADER) plus today's
## reputation for every quest `quests` marks completed, or what the save had if that's more (less the
## old faction bonus where it moved to another trader: USEC's, from The Broker to Tinker).
func _recount_reputation(loyalty: Dictionary, faction: String, quests: Dictionary) -> void:
	var earned := {}
	var bonus_trader: String = GameState.FACTION_TRADER.get(GameState.Faction.get(faction, GameState.Faction.NONE), "")
	if bonus_trader != "":
		earned[bonus_trader] = GameState.FACTION_REP_BONUS
	for quest_id: String in quests:
		var quest := QuestLog.find(quest_id)
		if quest.is_empty() or str(quests[quest_id].get("state", "")) != "completed":
			continue
		var trader := str(quest.get("trader", ""))
		earned[trader] = float(earned.get(trader, 0.0)) + float(quest.get("rewards", {}).get("reputation", 0.0))
	var old_bonus_trader: String = TRADER_IDS_V8.get(FACTION_TRADER_V8.get(faction, ""), "")
	for id: String in earned:
		if not loyalty.has(id):
			loyalty[id] = {"level": 1, "reputation": 0.0, "spent": 0}
	for id: String in loyalty:
		var entry: Dictionary = loyalty[id]
		var saved := float(entry.get("reputation", 0.0))
		if id == old_bonus_trader and id != bonus_trader:
			saved = maxf(saved - GameState.FACTION_REP_BONUS, 0.0)
		entry.reputation = snappedf(maxf(saved, float(earned.get(id, 0.0))), Progression.REPUTATION_STEP)


## Renames every "insurer" in `value` (item dicts, lists of them, and whatever they hold) to its
## version 9 id.
func _rename_insurers(value: Variant) -> void:
	if value is Dictionary:
		if value.get("insurer") is String:
			value.insurer = TRADER_IDS_V8.get(value.insurer, value.insurer)
		for key: Variant in value:
			if value[key] is Dictionary or value[key] is Array:
				_rename_insurers(value[key])
	elif value is Array:
		for entry: Variant in value:
			_rename_insurers(entry)
