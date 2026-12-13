class_name RelicConversion
extends RefCounted
## What the Relic bar is worth when a raid ends (DESIGN.md §6.10; RaidOutcome.settle()). Relics are raid-only
## and never reach the stash. Extracting (SURVIVED or a Run Through) turns each relic in the bar into roubles
## and Drip by its rarity (relics.json conversion), and each one has trophy_chance of leaving a found-in-raid
## trophy for the Collectors Shelf as well (RelicRecords.add_trophy()). Dying loses them all.
## Gold Tooth's chest_value pays its share of the base value of the loot taken from containers this raid
## that became found in raid (ItemInstance.from_chest), once, in roubles. The items keep their own prices,
## so nothing sells for more than it did and nothing can be bought to farm it.


## The bar's relics `ids` converted: {"lines": [{"id", "roubles", "drip", "trophy"}], "roubles", "drip",
## "trophies": [relic ids kept as trophies]}. Each relic's trophy roll comes from `rng`, in bar order.
## Ids that no longer exist are skipped.
static func convert_bar(ids: Array, rng: RandomNumberGenerator) -> Dictionary:
	var result := {"lines": [], "roubles": 0, "drip": 0, "trophies": []}
	var chance := RelicTable.trophy_chance()
	for entry: Variant in ids:
		var id := str(entry)
		if not RelicTable.has(id):
			continue
		var worth := RelicTable.conversion(RelicTable.rarity_of(id))
		var trophy := rng.randf() < chance
		result.lines.append({"id": id, "roubles": worth.x, "drip": worth.y, "trophy": trophy})
		result.roubles += worth.x
		result.drip += worth.y
		if trophy:
			result.trophies.append(id)
	return result


## Gold Tooth: `share` of the base value of the `found` items (those that just became found in raid) that
## were taken from containers this raid. 0 without a share.
static func chest_bonus(found: Array[ItemInstance], share: float) -> int:
	if share <= 0.0:
		return 0
	var total := 0
	for item in found:
		if item.from_chest:
			total += item.data.base_value * item.count
	return roundi(total * share)


## Clears the from-a-container marks of `items` (the raid is over: they count once).
static func clear_marks(items: Array[ItemInstance]) -> void:
	for item in items:
		item.from_chest = false


## A converted relic's summary line: "Lucky Bullet (Common)  +5,000 ₽  +2 Drip", with "  ·  trophy kept"
## when it left one.
static func line_text(line: Dictionary) -> String:
	var id := str(line.get("id", ""))
	var text := "%s (%s)  +%s  +%d Drip" % [RelicTable.name_of(id), Palette.RARITY_NAMES[RelicTable.rarity_of(id)],
		UiFormat.money(int(line.get("roubles", 0))), int(line.get("drip", 0))]
	if bool(line.get("trophy", false)):
		text += "  ·  trophy kept"
	return text
