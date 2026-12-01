class_name LootTable
extends Resource
## Rolls loot for one kind of spot (DESIGN.md §6.2). Every container type has its own table in
## data/loot_tables/ (crate.tres, medical_bag.tres, safe.tres...), plus loose_loot.tres for items on
## the ground and default.tres, the plain base table.
##
## A roll picks a rarity by weight: the base weights × this table's rarity multipliers × the map's (Lab Zero
## doubles Epic and Legendary). Then it picks an item of that rarity the table allows, weighted by each
## item's loot_weight × the table's item_weights. A table allows every item in its item list, of its
## categories, of its groups, with any of its tags or of its types (all of them together; anything but
## collectible figures and lottery tickets if it has none of these: they only come from the tables that
## name them, DESIGN.md §6.6, §6.8): a toolbox rolls the Hardware and Tools groups, a safe anything tagged
## "valuable" (DESIGN.md §6.5). Rarities with nothing allowed in them get no weight, so the others
## share their chance. Pass a RandomNumberGenerator for repeatable results. Rolled inside a point of
## interest (DESIGN.md §5.2), items matching its focus tags weigh PoiConfig.focus_weight times more.
## A table can add a side roll: `extra_chance` of one more item from `extra_table` (the gas station,
## store shelf, drawer, jacket and Scav body tables' lottery ticket, DESIGN.md §6.8), with the same map
## and zone multipliers.
## On a generated floor (DESIGN.md §5.3, FloorLoot.rules()) a roll also takes `rules`: {"min": the lowest
## rarity it can roll (a Treasure room's Rare, a Locked room's Ultra Rare), "legendary": a chance (0-1)
## the roll is Legendary whatever the weights (a Secret room's; only if the table holds a Legendary),
## "bias": [{"groups", "categories", "types", "tags", "from" (a rarity), "weight"}] (the floor theme's
## item groups: weight × for the items an entry matches, among their rarity), "extra_items": more items
## per roll() (a Supply room by depth), "fallback": a LootTable rolled instead when nothing at or above
## "min" can drop from this one}. Without rules a roll uses the rng exactly as before.

const RARITY_COUNT := 6

@export var display_name := "Default"
## Base weight of each rarity, indexed by ItemData.Rarity. They don't have to add up to 100.
@export var rarity_weights: PackedFloat32Array = [55.0, 25.0, 12.0, 5.0, 2.5, 0.5]
## This table's boost (or cut) per rarity: a safe drops rarer loot than a crate. Missing entries are 1.
@export var rarity_multipliers: PackedFloat32Array = [1.0, 1.0, 1.0, 1.0, 1.0, 1.0]
## Item categories it can roll (ItemData.Category).
@export var categories: Array[ItemData.Category] = []
## These item ids: a medical bag holds bandages, medkits...
@export var items: PackedStringArray = []
## Items of these groups (ItemData.group, DESIGN.md §6.5): a toolbox rolls "Hardware" and "Tools".
@export var groups: PackedStringArray = []
## Items with any of these tags (ItemData.tags): a safe rolls anything "valuable".
@export var tags: PackedStringArray = []
## Weight × for the items only `groups` or `tags` bring in (a weapon box's valuables are a side line).
@export_range(0.0, 10.0, 0.05) var tag_weight := 1.0
## Items of these types (their "type" stat): a safe also holds stims ("stim").
@export var types: PackedStringArray = []
## Weight × for the items only `types` brings in (a safe's stims are a side line: 0.3).
@export_range(0.0, 10.0, 0.05) var type_weight := 1.0
## Extra weight for some items among their rarity, by id (default 1): {"intel_folder": 2.0}.
@export var item_weights: Dictionary = {}
## How many items one roll() gives: a random number from x to y.
@export var item_count := Vector2i(1, 1)
## A side roll after the items: this chance (0-1) of one more item from `extra_table`.
@export_range(0.0, 1.0, 0.005) var extra_chance := 0.0
## The table the side roll picks from (data/loot_tables/lottery_tickets.tres: a ticket by its rarity).
@export var extra_table: LootTable


## What candidates() found, by rarity, while the table's lists and the items stay as they were.
var _candidates := {}
var _candidates_stamp := 0


## Items of `rarity` this table can roll (loot_weight above 0). Kept until the table's lists or the
## items change (a floor rolls thousands of times).
func candidates(rarity: int) -> Array[ItemData]:
	var stamp := hash([categories, items, groups, tags, types, ItemDB.revision])
	if stamp != _candidates_stamp:
		_candidates.clear()
		_candidates_stamp = stamp
	if not _candidates.has(rarity):
		var anything := categories.is_empty() and items.is_empty() and groups.is_empty() and tags.is_empty() and types.is_empty()
		_candidates[rarity] = ItemDB.lootable(rarity, []).filter(func(item: ItemData) -> bool:
			return (anything and item.category != ItemData.Category.FIGURE and item.category != ItemData.Category.TICKET) or _source(item) != "")
	var found: Array[ItemData] = []
	found.assign(_candidates[rarity])
	return found


## Why this table holds `item`: "list" (its item list or categories), "tag" (only its groups or tags),
## "type" (only its types) or "" (it doesn't).
func _source(item: ItemData) -> String:
	if item.id in items or item.category in categories:
		return "list"
	if item.group in groups:
		return "tag"
	for tag in tags:
		if item.has_tag(tag):
			return "tag"
	if str(item.stats.get("type", "")) in types:
		return "type"
	return ""


## Weight of each rarity on `map` (null for no map): base × table × map × `boost` (a LootZone's: a
## locked office, a lab), 0 where nothing can drop.
func weights(map: MapInfo = null, boost := PackedFloat32Array()) -> PackedFloat32Array:
	var result := rarity_weights.duplicate()
	for rarity in RARITY_COUNT:
		result[rarity] *= _multiplier(rarity_multipliers, rarity)
		if map:
			result[rarity] *= _multiplier(map.loot_multipliers, rarity)
		result[rarity] *= _multiplier(boost, rarity)
		if candidates(rarity).is_empty():
			result[rarity] = 0.0
	return result


## Chance of each rarity (0-1) for a single roll, as weights() but adding up to 1; with floor `rules`
## (above) their minimum, forced Legendary chance and fallback table too.
func chances(map: MapInfo = null, boost := PackedFloat32Array(), rules := {}) -> PackedFloat32Array:
	var result := _rule_weights(map, boost, rules)
	var total := 0.0
	for weight in result:
		total += weight
	if total <= 0.0:
		var fallback := _fallback(rules)
		return fallback.chances(map, boost, _without_fallback(rules)) if fallback else result
	for rarity in RARITY_COUNT:
		result[rarity] = result[rarity] / total
	var legendary := float(rules.get("legendary", 0.0))
	if legendary > 0.0 and not candidates(ItemData.Rarity.LEGENDARY).is_empty():
		for rarity in RARITY_COUNT:
			result[rarity] *= 1.0 - legendary
		result[ItemData.Rarity.LEGENDARY] += legendary
	return result


## weights() with nothing below the rules' "min".
func _rule_weights(map: MapInfo, boost: PackedFloat32Array, rules: Dictionary) -> PackedFloat32Array:
	var result := weights(map, boost)
	for rarity in clampi(int(rules.get("min", 0)), 0, RARITY_COUNT):
		result[rarity] = 0.0
	return result


## Rolls a rarity (ItemData.Rarity), or -1 if nothing can drop (at or above the rules' "min").
func roll_rarity(rng: RandomNumberGenerator, map: MapInfo = null, boost := PackedFloat32Array(), rules := {}) -> int:
	var legendary := float(rules.get("legendary", 0.0))
	if legendary > 0.0 and rng.randf() < legendary and not candidates(ItemData.Rarity.LEGENDARY).is_empty():
		return ItemData.Rarity.LEGENDARY
	return _pick(rng, _rule_weights(map, boost, rules))


## Rolls one item: a rarity, then an item of that rarity (those matching `focus`, a POI's focus tags,
## weigh more; those matching the rules' "bias" too). Null if nothing can drop (the rules' "fallback"
## table rolls instead if they have one).
func roll_item(rng: RandomNumberGenerator, map: MapInfo = null, boost := PackedFloat32Array(), focus: Array = [], rules := {}) -> ItemData:
	var rarity := roll_rarity(rng, map, boost, rules)
	if rarity < 0:
		var fallback := _fallback(rules)
		return fallback.roll_item(rng, map, boost, focus, _without_fallback(rules)) if fallback else null
	var pool := candidates(rarity)
	var bias: Array = rules.get("bias", [])
	var pool_weights := PackedFloat32Array()
	for item in pool:
		var source := _source(item)
		var side_line := tag_weight if source == "tag" else type_weight if source == "type" else 1.0
		if not focus.is_empty() and PoiTable.matches_focus(item, focus):
			side_line *= PoiTable.CONFIG.focus_weight
		if not bias.is_empty():
			side_line *= bias_weight(item, bias)
		pool_weights.append(item.loot_weight * float(item_weights.get(item.id, 1.0)) * side_line)
	var index := _pick(rng, pool_weights)
	return pool[index] if index >= 0 else null


## The weight × `bias` (the rules' "bias" entries) gives `item`: every entry it matches, multiplied.
static func bias_weight(item: ItemData, bias: Array) -> float:
	var result := 1.0
	for entry: Dictionary in bias:
		if item.rarity < int(entry.get("from", 0)):
			continue
		var hit: bool = item.group in entry.get("groups", []) or ItemData.CATEGORY_NAMES[item.category] in entry.get("categories", []) \
			or str(item.stats.get("type", "")) in entry.get("types", []) or (entry.get("tags", []) as Array).any(func(tag: Variant) -> bool: return item.has_tag(str(tag)))
		if hit:
			result *= float(entry.get("weight", 1.0))
	return result


static func _fallback(rules: Dictionary) -> LootTable:
	return rules.get("fallback") as LootTable if rules.get("fallback") is LootTable else null


static func _without_fallback(rules: Dictionary) -> Dictionary:
	var rest := rules.duplicate()
	rest.erase("fallback")
	return rest


## Fills one container: item_count.x to item_count.y items (and the rules' "extra_items"), each {"id",
## "count"}, then the side roll's one (a single item: a ticket). Stackable items (ammo) come as a partial
## stack: a fifth to a half of a full one.
func roll(rng: RandomNumberGenerator, map: MapInfo = null, boost := PackedFloat32Array(), focus: Array = [], rules := {}) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for i in rng.randi_range(item_count.x, item_count.y) + maxi(int(rules.get("extra_items", 0)), 0):
		var item := roll_item(rng, map, boost, focus, rules)
		if item:
			var count := 1
			if item.max_stack > 1:
				count = rng.randi_range(maxi(item.max_stack / 5, 1), maxi(item.max_stack / 2, 1))
			result.append({"id": item.id, "count": count})
	if extra_table and extra_chance > 0.0 and rng.randf() < extra_chance:
		var extra := extra_table.roll_item(rng, map, boost)
		if extra:
			result.append({"id": extra.id, "count": 1})
	return result


## roll() as ready-made items: guns come loaded with a matching round, somewhat worn (60-95
## durability). Null entries are skipped.
func roll_items(rng: RandomNumberGenerator, map: MapInfo = null, boost := PackedFloat32Array(), focus: Array = [], rules := {}) -> Array[ItemInstance]:
	var result: Array[ItemInstance] = []
	for entry in roll(rng, map, boost, focus, rules):
		var item := ItemInstance.create(entry.id, entry.count)
		if item and item.data.weapon:
			item = Inventory.loaded_gun(entry.id, ammo_for(item.data.weapon.caliber), rng.randf_range(60.0, 95.0))
		if item:
			result.append(item)
	return result


## The everyday round for `caliber` (the commonest, least penetrating), or "" if there's none.
static func ammo_for(caliber: String) -> String:
	var rounds := ItemDB.ammo_of(caliber)
	return rounds[0].id if not rounds.is_empty() else ""


## Two sets of rarity multipliers multiplied together (an empty set counts as all 1).
static func combine_boosts(a: PackedFloat32Array, b: PackedFloat32Array) -> PackedFloat32Array:
	if a.is_empty():
		return b.duplicate()
	if b.is_empty():
		return a.duplicate()
	var result := PackedFloat32Array()
	for rarity in RARITY_COUNT:
		result.append(_multiplier(a, rarity) * _multiplier(b, rarity))
	return result


static func _multiplier(multipliers: PackedFloat32Array, rarity: int) -> float:
	return multipliers[rarity] if rarity < multipliers.size() else 1.0


## Index picked at random in proportion to `weights`, or -1 if they're all 0.
static func _pick(rng: RandomNumberGenerator, weights: PackedFloat32Array) -> int:
	var total := 0.0
	for weight in weights:
		total += weight
	if total <= 0.0:
		return -1
	var roll_at := rng.randf() * total
	for index in weights.size():
		roll_at -= weights[index]
		if roll_at < 0.0:
			return index
	return weights.size() - 1
