extends Node
## Autoload "ItemDB": every item definition in the game, loaded once at startup (DESIGN.md §6, §15).
## Reads everything under data/items/, including subfolders:
## - .tres files: one ItemData resource each (made in the Inspector).
## - .json files: one item object, or a list of them (keys in ItemData.from_dict()).
## Adding an item never needs code: drop a file in. Ids must be unique across both kinds. Once loaded,
## the trader offers and barters (Trading.problems()) and the hideout stations (Hideout.problems()) are
## checked against the items, and so are the Scav kit tiers' pocket items (ScavRuns.item_problems()) and
## the quick-buy cards (QuickBuyTable.problems()), the flea market's rules (FleaTable.problems()), the
## quests (QuestLog.problems()), the collectible figures (FigureTable.problems()), the skills (Skills.problems():
## every gun trains a weapon class skill), the cosmetic skins and slot machine (SkinTable.problems()) and
## the lottery tickets' prize tables (LotteryTable.problems()), and the projectiles and damage rules
## (ProjectileTable.problems(), CombatBalance.problems(): every round's type, the no-one-shot rule), the
## enemies' bullet patterns (EnemyPatterns.problems()), the flippable cover (FlipCover.problems()) and the
## generated floors' numbers, room templates and loot by depth (FloorConfig.problems(), RoomLibrary.problems(),
## FloorLoot.problems(), WanderingTrader.problems()), the camera's view (CameraConfig.problems()), and the special
## weapons' shared rarity odds, status effects, effect modules and the weapons themselves (SpecialOdds.problems(),
## StatusEffects.problems(), EffectModules.config_problems(), SpecialWeapons.problems()), and the relics and
## synergies (RelicTable.problems(), SynergyTable.problems()), and the loot rooms' chest tiers, odds, locks
## and twists (LootRooms.problems()), and the Combat rooms' slam, markers and trials, the enemy waves and the
## room-clear rewards (CombatRooms.problems(), WaveTable.problems(), RoomRewards.problems()).
## Usage: ItemDB.get_item("bandage").display_name

const ITEMS_DIR := "res://data/items"

var _items: Dictionary[String, ItemData] = {}
## Items by rarity, for loot rolls.
var _by_rarity: Array[Array] = []
## Goes up with every item added (LootTable keeps what it can roll until it changes).
var revision := 0


func _ready() -> void:
	_load_dir(ITEMS_DIR)
	for rarity in ItemData.Rarity.size():
		_by_rarity.append([])
	for item: ItemData in _items.values():
		_by_rarity[item.rarity].append(item)
		for problem in ItemGroups.problems(item):
			push_warning("ItemDB: " + problem)
	print("ItemDB: loaded %d items" % _items.size())
	# The trader offers and barters name items and follow rarity rules: checked once the items are here.
	for problem in Trading.problems():
		push_warning("Trading: " + problem)
	for problem in Hideout.problems():
		push_warning("Hideout: " + problem)
	for problem in ScavRuns.item_problems():
		push_warning("ScavRuns: " + problem)
	for problem in QuickBuyTable.problems():
		push_warning("QuickBuyTable: " + problem)
	for problem in FleaTable.problems():
		push_warning("FleaTable: " + problem)
	for problem in QuestLog.problems():
		push_warning("QuestLog: " + problem)
	for problem in FigureTable.problems():
		push_warning("FigureTable: " + problem)
	for problem in Skills.problems():
		push_warning("Skills: " + problem)
	for problem in SkinTable.problems():
		push_warning("SkinTable: " + problem)
	for problem in LotteryTable.problems():
		push_warning("LotteryTable: " + problem)
	for problem in ProjectileTable.problems() + CombatBalance.problems() + EnemyPatterns.problems() + FlipCover.problems():
		push_warning("Projectiles: " + problem)
	for problem in FloorConfig.problems() + RoomLibrary.problems() + FloorLoot.problems() + WanderingTrader.problems():
		push_warning("Floors: " + problem)
	for problem in CameraConfig.problems():
		push_warning("Camera: " + problem)
	for problem in SpecialOdds.problems() + StatusEffects.problems() + EffectModules.config_problems() + SpecialWeapons.problems():
		push_warning("SpecialWeapons: " + problem)
	for problem in RelicTable.problems() + SynergyTable.problems():
		push_warning("Relics: " + problem)
	for problem in LootRooms.problems():
		push_warning("LootRooms: " + problem)
	for problem in CombatRooms.problems() + WaveTable.problems() + RoomRewards.problems():
		push_warning("CombatRooms: " + problem)
	for problem in RoomProps.problems():
		push_warning("RoomProps: " + problem)


## Returns the definition for `id`, or null (with a warning) if no item has that id.
func get_item(id: String) -> ItemData:
	if not _items.has(id):
		push_warning("ItemDB: unknown item id '%s'" % id)
		return null
	return _items[id]


func has_item(id: String) -> bool:
	return _items.has(id)


func all_items() -> Array[ItemData]:
	var result: Array[ItemData] = []
	result.assign(_items.values())
	return result


## Every round of `caliber` (DESIGN.md §6.4), commonest first, then by penetration and price.
func ammo_of(caliber: String) -> Array[ItemData]:
	var result: Array[ItemData] = []
	for item: ItemData in _items.values():
		if item.category == ItemData.Category.AMMO and str(item.stats.get("caliber", "")) == caliber:
			result.append(item)
	result.sort_custom(func(a: ItemData, b: ItemData) -> bool:
		if a.rarity != b.rarity:
			return a.rarity < b.rarity
		var pen_a := float(a.stats.get("penetration", 0))
		var pen_b := float(b.stats.get("penetration", 0))
		return pen_a < pen_b if pen_a != pen_b else a.base_value < b.base_value)
	return result


## Items of `rarity` that loot can drop (loot_weight above 0), limited to `categories` unless it's empty.
func lootable(rarity: int, categories: Array = []) -> Array[ItemData]:
	var result: Array[ItemData] = []
	for item: ItemData in _by_rarity[rarity]:
		if item.loot_weight > 0.0 and (categories.is_empty() or item.category in categories):
			result.append(item)
	return result


func _load_dir(path: String) -> void:
	for sub_dir in DirAccess.get_directories_at(path):
		_load_dir(path.path_join(sub_dir))
	for file_name in DirAccess.get_files_at(path):
		# In exported builds, resources are listed as "name.tres.remap".
		file_name = file_name.trim_suffix(".remap")
		var file_path := path.path_join(file_name)
		if file_name.ends_with(".tres") or file_name.ends_with(".res"):
			var item := load(file_path) as ItemData
			if item == null:
				push_error("ItemDB: %s is not an ItemData resource" % file_path)
			else:
				_add(item, file_path)
		elif file_name.ends_with(".json"):
			_load_json(file_path)


func _load_json(file_path: String) -> void:
	var text := FileAccess.get_file_as_string(file_path)
	var json := JSON.new()
	if json.parse(text) != OK:
		push_error("ItemDB: %s line %d: %s" % [file_path, json.get_error_line(), json.get_error_message()])
		return
	var entries: Array = json.data if json.data is Array else [json.data]
	for entry in entries:
		if not entry is Dictionary:
			push_error("ItemDB: %s: every item must be a JSON object" % file_path)
			continue
		var item := ItemData.from_dict(entry, file_path)
		if item:
			_add(item, file_path)


func _add(item: ItemData, file_path: String) -> void:
	if item.id.is_empty():
		push_error("ItemDB: %s has an item with no id" % file_path)
	elif _items.has(item.id):
		push_error("ItemDB: duplicate id '%s' in %s" % [item.id, file_path])
	else:
		_items[item.id] = item
		revision += 1
