class_name LotteryTable
extends RefCounted
## The scratch-off lottery tickets' prize tables (DESIGN.md §6.8), read from data/config/lottery.json and
## checked by problems() when the items load. Each ticket item (category "ticket", data/items/tickets/)
## has one table: its panels [columns, rows] and weighted prizes of six kinds: nothing, roubles (an
## amount or a range), Drip, an item (named, or picked by rarity and category, group or tag), free slot
## machine spins and a cosmetic skin of a rarity. Lottery rolls and pays them; this class only reads the
## data, works out what each table pays on average (expected()) and writes DESIGN.md's tables.

const PATH := "res://data/config/lottery.json"
const KINDS: Array[String] = ["nothing", "roubles", "drip", "item", "spin", "skin"]
## The keys each kind may have (besides kind, weight and symbol).
const KIND_KEYS := {"nothing": [], "roubles": ["amount", "min", "max"], "drip": ["amount"], "item": ["item", "pick", "count"],
	"spin": ["count"], "skin": ["rarity"]}
const PICK_KEYS := ["rarity", "category", "group", "tag"]
## Symbols drawn on the panels (ScratchScreen draws each). The DECOYS are only ever decoys.
const SYMBOLS: Array[String] = ["coin", "bag", "crown", "drop", "crate", "gem", "star", "mask", "clover", "horseshoe", "bell", "cherry"]
const DECOYS: Array[String] = ["clover", "horseshoe", "bell", "cherry"]
## A range of roubles is rolled in steps of this many.
const ROUBLE_STEP := 100

## Tests point it at a broken copy: the next config() reads it (and they set it back after).
static var config_path := PATH
static var _data := {}
## The file _data was read from ("": not read yet).
static var _loaded_from := ""
static var _pools := {}
static var _expected := {}


## Forgets what was read and worked out, so the next config() reads the file again. (Through a script
## object from load(), call clear() rather than reload(): that name is the engine's own Script.reload().)
static func clear() -> void:
	_loaded_from = ""


static func config() -> Dictionary:
	if _loaded_from != config_path:
		_loaded_from = config_path
		_pools = {}
		_expected = {}
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(config_path)) if FileAccess.file_exists(config_path) else null
		_data = parsed if parsed is Dictionary else {}
	return _data


## The ticket item ids with a table, in file order (Lucky Scratch first).
static func tickets() -> Array[String]:
	var result: Array[String] = []
	var block: Variant = config().get("tickets", {})
	if block is Dictionary:
		for id: Variant in block:
			result.append(str(id))
	return result


## True when `data` is a lottery ticket.
static func is_ticket(data: ItemData) -> bool:
	return data != null and data.category == ItemData.Category.TICKET


static func table(ticket_id: String) -> Dictionary:
	var block: Variant = config().get("tickets", {})
	var entry: Variant = block.get(ticket_id, {}) if block is Dictionary else {}
	return entry if entry is Dictionary else {}


## The ticket's prize rows.
static func prizes(ticket_id: String) -> Array:
	var rows: Variant = table(ticket_id).get("prizes", [])
	return rows if rows is Array else []


## The ticket's panels, [columns, rows] (3 × 1 if the table doesn't say).
static func panels(ticket_id: String) -> Vector2i:
	var grid: Variant = table(ticket_id).get("panels", [3, 1])
	return Vector2i(int(grid[0]), int(grid[1])) if grid is Array and grid.size() == 2 else Vector2i(3, 1)


static func max_sell_share() -> float:
	return float(config().get("max_sell_share", 0.7))


static func near_miss() -> float:
	return clampf(float(config().get("near_miss", 0.0)), 0.0, 1.0)


## The scratch screen's numbers: {"brush" (radius, card pixels), "reveal_share"}.
static func screen() -> Dictionary:
	var block: Variant = config().get("screen", {})
	return {"brush": float(block.get("brush", 26.0)) if block is Dictionary else 26.0,
		"reveal_share": float(block.get("reveal_share", 0.55)) if block is Dictionary else 0.55}


## The rarity index a row's rarity names (-1 for none or an unknown one).
static func rarity_of(name: Variant) -> int:
	return ItemData.RARITY_IDS.find(str(name).to_lower().replace(" ", "_"))


## The symbol a winning row shows on its panels: its own "symbol", else by kind (a valuable's gem).
static func symbol(row: Dictionary) -> String:
	if row.has("symbol"):
		return str(row.symbol)
	match str(row.get("kind", "")):
		"roubles":
			return "coin"
		"drip":
			return "drop"
		"item":
			var data := ItemDB.get_item(str(row.item)) if row.has("item") and ItemDB.has_item(str(row.item)) else null
			var valuable: bool = (data != null and data.category == ItemData.Category.VALUABLE) \
				or (row.get("pick") is Dictionary and str(row.pick.get("category", "")) == "valuable") or (row.get("pick") is Dictionary and row.pick.has("tag"))
			return "gem" if valuable else "crate"
		"spin":
			return "star"
		"skin":
			return "mask"
	return ""


## The symbols a ticket's panels may show: its prizes' symbols and the DECOYS (never a symbol for a prize
## it doesn't have, so a Lucky Scratch never teases a crown).
static func symbols_of(ticket_id: String) -> Array[String]:
	var result: Array[String] = []
	for row: Variant in prizes(ticket_id):
		var each := symbol(row) if row is Dictionary else ""
		if each != "" and not each in result:
			result.append(each)
	for each in DECOYS:
		if not each in result:
			result.append(each)
	return result


## The items a row's "pick" can give: of its rarity, and its category, group or tag; worth something, found
## as loot (loot weight above 0: no quest items or boss uniques), never a figure or a ticket. Sorted by id.
static func pool(pick: Dictionary) -> Array[ItemData]:
	var key := JSON.stringify(pick)
	if _pools.has(key):
		return _pools[key]
	var result: Array[ItemData] = []
	var rarity := rarity_of(pick.get("rarity", ""))
	for data in ItemDB.all_items():
		if data.rarity != rarity or data.base_value <= 0 or data.loot_weight <= 0.0 or is_ticket(data) or data.category == ItemData.Category.FIGURE:
			continue
		if pick.has("category") and data.category_name() != str(pick.category):
			continue
		if pick.has("group") and data.group != str(pick.group):
			continue
		if pick.has("tag") and not data.has_tag(str(pick.tag)):
			continue
		result.append(data)
	result.sort_custom(func(a: ItemData, b: ItemData) -> bool: return a.id < b.id)
	_pools[key] = result
	return result


## What a prize row pays in roubles on average: its amount (a range's middle), or its items at the best
## trader's top-loyalty price (a pick: the pool's by loot weight). Drip, spins and skins count 0 here.
static func cash_value(row: Dictionary) -> float:
	match str(row.get("kind", "")):
		"roubles":
			return float(row.amount) if row.has("amount") else (float(row.get("min", 0)) + float(row.get("max", 0))) * 0.5
		"item":
			var count := int(row.get("count", 1))
			if row.has("item"):
				return Selling.best_resale(ItemInstance.create(str(row.item), count)) if ItemDB.has_item(str(row.item)) else 0.0
			var items := pool(row.get("pick", {}))
			var total := 0.0
			var weights := 0.0
			for data in items:
				total += Selling.best_resale(ItemInstance.create(data.id, count)) * data.loot_weight
				weights += data.loot_weight
			return total / weights if weights > 0.0 else 0.0
	return 0.0


## What scratching `ticket_id` pays on average: {"cash" (roubles and items, cash_value()), "drip", "spins",
## "skins" (the chance of a skin), "win" (the chance of any prize), "best_price" (the most a trader pays
## for the ticket: Selling.best_resale()), "share" (best_price / cash)}.
static func expected(ticket_id: String) -> Dictionary:
	if _expected.has(ticket_id):
		return _expected[ticket_id]
	var result := {"cash": 0.0, "drip": 0.0, "spins": 0.0, "skins": 0.0, "win": 0.0, "best_price": 0, "share": 0.0}
	var total := 0.0
	for row: Variant in prizes(ticket_id):
		if row is Dictionary:
			total += maxf(float(row.get("weight", 0.0)), 0.0)
	if total <= 0.0:
		return result
	for row: Variant in prizes(ticket_id):
		if not row is Dictionary:
			continue
		var chance := maxf(float(row.get("weight", 0.0)), 0.0) / total
		result.cash += chance * cash_value(row)
		match str(row.get("kind", "")):
			"drip":
				result.drip += chance * float(row.get("amount", 0))
			"spin":
				result.spins += chance * float(row.get("count", 1))
			"skin":
				result.skins += chance
		if str(row.get("kind", "")) != "nothing":
			result.win += chance
	if ItemDB.has_item(ticket_id):
		result.best_price = Selling.best_resale(ItemInstance.create(ticket_id))
	result.share = float(result.best_price) / result.cash if result.cash > 0.0 else INF
	_expected[ticket_id] = result
	return result


## A prize row in words: "RUB 30,000-50,000", "15 Drip", "Bitcoin", "An Uncommon valuable", "2 free spins",
## "A Rare skin", "Nothing".
static func row_text(row: Dictionary) -> String:
	match str(row.get("kind", "")):
		"roubles":
			if row.has("amount"):
				return UiFormat.money(int(row.amount))
			return "%s-%s" % [UiFormat.money(int(row.get("min", 0))), UiFormat.thousands(int(row.get("max", 0)))]
		"drip":
			return UiFormat.drip(int(row.get("amount", 0)))
		"item":
			var count := int(row.get("count", 1))
			if row.has("item"):
				var name := ItemDB.get_item(str(row.item)).display_name if ItemDB.has_item(str(row.item)) else str(row.item)
				return name + (" ×%d" % count if count > 1 else "")
			var pick: Dictionary = row.get("pick", {})
			var rarity := rarity_of(pick.get("rarity", ""))
			var rarity_name: String = Palette.RARITY_NAMES[rarity] if rarity >= 0 else "?"
			var what := "item"
			if pick.has("category"):
				what = {"junk": "barter good", "valuable": "valuable"}.get(str(pick.category), str(pick.category).replace("_", " "))
			elif pick.has("group"):
				what = "%s item" % str(pick.group)
			elif pick.has("tag"):
				what = "%s item" % str(pick.tag)
			return "%s %s %s" % ["An" if rarity_name.left(1) in ["U", "E"] else "A", rarity_name, what]
		"spin":
			var spins := int(row.get("count", 1))
			return "%d free spin%s" % [spins, "" if spins == 1 else "s"]
		"skin":
			var rarity := rarity_of(row.get("rarity", ""))
			var rarity_name: String = Palette.RARITY_NAMES[rarity] if rarity >= 0 else "?"
			return "%s %s skin" % ["An" if rarity_name.left(1) in ["U", "E"] else "A", rarity_name]
	return "Nothing"


# --- Checks -------------------------------------------------------------------------------------

## What's wrong with the lottery data (empty if nothing): the file, every ticket item having a table and
## every table a ticket item, the panels, each prize's kind, weight, keys, amounts, rarities, items and
## pools, and the economy rule (no ticket sells for more than max_sell_share of what it pays on average,
## and each tier pays more than the one below).
static func problems() -> Array[String]:
	var found: Array[String] = []
	var data := config()
	if data.is_empty():
		found.append("%s is missing or not a JSON object" % config_path)
		return found
	for key: String in ["max_sell_share", "near_miss"]:
		var value: Variant = data.get(key)
		if not (value is float or value is int) or float(value) <= 0.0 or float(value) > 1.0:
			found.append("%s: %s must be a number above 0, at most 1" % [config_path, key])
	var screen_block: Variant = data.get("screen")
	if not screen_block is Dictionary or float(screen_block.get("brush", 0)) <= 0.0 or float(screen_block.get("reveal_share", 0)) <= 0.0 \
			or float(screen_block.get("reveal_share", 0)) > 1.0:
		found.append("%s: screen needs a brush above 0 and a reveal_share above 0, at most 1" % config_path)
	if not data.get("tickets") is Dictionary or (data.tickets as Dictionary).is_empty():
		found.append("%s: tickets must list a prize table per ticket" % config_path)
		return found
	for data_item in ItemDB.all_items():
		if is_ticket(data_item) and not tickets().has(data_item.id):
			found.append("%s: ticket %s has no prize table" % [config_path, data_item.id])
	var previous := -1.0
	for id in tickets():
		var where := "%s: %s" % [config_path, id]
		if not ItemDB.has_item(id) or not is_ticket(ItemDB.get_item(id)):
			found.append("%s isn't a ticket item (category \"ticket\")" % where)
			continue
		var entry: Variant = (data.tickets as Dictionary)[id]
		if not entry is Dictionary:
			found.append("%s must be {panels, prizes}" % where)
			continue
		var grid: Variant = entry.get("panels")
		if not grid is Array or grid.size() != 2 or not _whole(grid[0]) or not _whole(grid[1]) or int(grid[0]) < 1 or int(grid[1]) < 1 \
				or int(grid[0]) * int(grid[1]) < 3 or int(grid[0]) * int(grid[1]) > 12:
			found.append("%s: panels must be [columns, rows], 3 to 12 panels" % where)
		var rows: Variant = entry.get("prizes")
		if not rows is Array or rows.is_empty():
			found.append("%s has no prizes" % where)
			continue
		var weights := 0.0
		for index in rows.size():
			found.append_array(row_problems(rows[index], "%s prize %d" % [where, index + 1]))
			if rows[index] is Dictionary:
				weights += maxf(float(rows[index].get("weight", 0.0)), 0.0)
		if weights <= 0.0:
			found.append("%s: the weights add up to 0" % where)
			continue
		var paid := expected(id)
		if paid.cash <= previous:
			found.append("%s pays %s on average, no more than the ticket below it" % [where, UiFormat.money(roundi(paid.cash))])
		previous = paid.cash
		if paid.cash <= 0.0 or float(paid.best_price) > max_sell_share() * paid.cash:
			found.append("%s sells for %s, more than %d%% of the %s in roubles and items it pays on average" % [where,
				UiFormat.money(int(paid.best_price)), roundi(max_sell_share() * 100.0), UiFormat.money(roundi(paid.cash))])
	return found


## What's wrong with one prize row (empty if nothing).
static func row_problems(row: Variant, where: String) -> Array[String]:
	var found: Array[String] = []
	if not row is Dictionary:
		return ["%s must be {kind, weight, ...}" % where]
	var kind := str(row.get("kind", ""))
	if not kind in KINDS:
		return ["%s: kind \"%s\" is not one of %s" % [where, kind, ", ".join(KINDS)]]
	var weight: Variant = row.get("weight")
	if not (weight is float or weight is int) or float(weight) <= 0.0:
		found.append("%s: weight must be a number above 0" % where)
	for key: String in row:
		if not key in ["kind", "weight", "symbol"] and not key in KIND_KEYS[kind]:
			found.append("%s: unknown key \"%s\" for a %s prize" % [where, key, kind])
	if row.has("symbol") and not str(row.symbol) in SYMBOLS:
		found.append("%s: symbol \"%s\" is not one of %s" % [where, row.symbol, ", ".join(SYMBOLS)])
	match kind:
		"roubles":
			if row.has("amount") == (row.has("min") or row.has("max")):
				found.append("%s: roubles need an amount, or a min and a max" % where)
			elif row.has("amount") and (not _whole(row.amount) or int(row.amount) < 1):
				found.append("%s: amount must be a whole number, 1 or more" % where)
			elif not row.has("amount") and (not _whole(row.get("min")) or not _whole(row.get("max")) or int(row.get("min")) < 1 or int(row.get("max")) <= int(row.get("min"))):
				found.append("%s: min and max must be whole numbers, 1 or more, min below max" % where)
		"drip":
			if not _whole(row.get("amount")) or int(row.get("amount")) < 1:
				found.append("%s: amount must be a whole number, 1 or more" % where)
		"spin":
			if not _whole(row.get("count")) or int(row.get("count")) < 1:
				found.append("%s: count must be a whole number, 1 or more" % where)
		"skin":
			var rarity := rarity_of(row.get("rarity", ""))
			if rarity < 0:
				found.append("%s: rarity \"%s\" is not one of %s" % [where, row.get("rarity", ""), ", ".join(ItemData.RARITY_IDS)])
			elif Cosmetics.pool(rarity, "").is_empty():
				found.append("%s: there are no core %s skins" % [where, ItemData.RARITY_IDS[rarity]])
		"item":
			if row.has("count") and (not _whole(row.count) or int(row.count) < 1):
				found.append("%s: count must be a whole number, 1 or more" % where)
			if row.has("item") == row.has("pick"):
				found.append("%s: an item prize names an item or a pick, not both" % where)
			elif row.has("item"):
				if not ItemDB.has_item(str(row.item)):
					found.append("%s: item %s doesn't exist" % [where, row.item])
				elif is_ticket(ItemDB.get_item(str(row.item))) or ItemDB.get_item(str(row.item)).base_value <= 0:
					found.append("%s: item %s can't be a prize (a ticket, or worth nothing)" % [where, row.item])
			elif not row.pick is Dictionary:
				found.append("%s: pick must be {rarity, and category, group or tag}" % where)
			else:
				for key: String in row.pick:
					if not key in PICK_KEYS:
						found.append("%s: unknown pick key \"%s\"" % [where, key])
				if rarity_of(row.pick.get("rarity", "")) < 0:
					found.append("%s: pick rarity \"%s\" is not one of %s" % [where, row.pick.get("rarity", ""), ", ".join(ItemData.RARITY_IDS)])
				elif row.pick.has("category") and not str(row.pick.category) in ItemData.CATEGORY_NAMES:
					found.append("%s: pick category \"%s\" doesn't exist" % [where, row.pick.category])
				elif pool(row.pick).is_empty():
					found.append("%s: no item matches the pick %s" % [where, JSON.stringify(row.pick)])
	return found


static func _whole(value: Variant) -> bool:
	return (value is int or value is float) and is_equal_approx(float(value), roundf(float(value)))


# --- DESIGN.md ----------------------------------------------------------------------------------

## DESIGN.md §6.8's tables as the data has them (the lottery suite checks DESIGN.md has them): the tickets
## (rarity, panels, value, best price, average pay and the share), then each ticket's prize table.
static func design_table() -> String:
	var lines: Array[String] = ["| Ticket | Rarity | Panels | Value | Sells for (best) | Pays on average (roubles and items) | Sells for / pays | Wins | Drip, spins, skins on average |",
		"|---|---|---|---|---|---|---|---|---|"]
	for id in tickets():
		var data := ItemDB.get_item(id)
		var paid := expected(id)
		var grid := panels(id)
		lines.append("| %s | %s | %d (%d × %d) | %s | %s | %s | %d%% | %s%% | %s Drip, %s spins, %s%% skin |" % [data.display_name,
			Palette.RARITY_NAMES[data.rarity], grid.x * grid.y, grid.x, grid.y, UiFormat.money(data.base_value), UiFormat.money(int(paid.best_price)),
			UiFormat.money(roundi(paid.cash)), roundi(float(paid.share) * 100.0), String.num(float(paid.win) * 100.0, 1), String.num(float(paid.drip), 1),
			String.num(float(paid.spins), 2), String.num(float(paid.skins) * 100.0, 1)])
	for id in tickets():
		lines.append("")
		lines.append("| %s: prize | Chance | Pays on average |" % ItemDB.get_item(id).display_name)
		lines.append("|---|---|---|")
		var total := 0.0
		for row: Dictionary in prizes(id):
			total += float(row.weight)
		for row: Dictionary in prizes(id):
			var cash := cash_value(row)
			lines.append("| %s | %s%% | %s |" % [row_text(row), String.num(float(row.weight) * 100.0 / total, 2), UiFormat.money(roundi(cash)) if cash > 0.0 else "—"])
	return "\n".join(lines)
