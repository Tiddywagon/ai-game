class_name WanderingTrader
extends RefCounted
## The Wandering Trader of a floor's trader room (DESIGN.md §5.3, §10): data/config/wandering_trader.json.
## He sells a few items rolled from the floor's loot (seeded by the run, the floor and his room, with the
## floor's depth and theme), buys what you carry and offers a couple of barters, all at a markup, all for
## roubles from your money (as a pay extract takes it), all of it in the raid: what you buy or barter goes
## into your pockets, rig or backpack, not found in raid (it can't go on the flea market), and is lost if
## you die with it like anything else; what you sell is paid at once.
## No resale profit, ever (problems() checks the numbers; tests/floor_loot_test.gd the prices):
## - his price (sell_price()) is sell_markup (above 1) times the more of the item's worth and the most any
##   trader would ever pay for it (Selling.best_resale(): top loyalty, whole or in parts) with a Wanted
##   bonus on top, rounded up: buying from him and selling to him or anyone never pays;
## - what he pays (buy_price()) is buy_share (below 1) of what the best-paying trader pays you for it now,
##   rounded down: never above the best trader's, and below his own price;
## - a barter asks for barter goods whose best resale adds up to at least markup times the most the
##   item could ever fetch (a Wanted bonus included): buying the goods from a trader (never below their
##   resale, Trading.resale_floor()) and selling on what he gives never pays.

const PATH := "res://data/config/wandering_trader.json"

static var _data := {}
static var _goods: Array[Dictionary] = []

## What he sells: {"item": ItemInstance, "price": roubles, "sold": bool}.
var stock: Array[Dictionary] = []
## His barters: {"good": item id, "count", "item": ItemInstance he gives, "done": bool}.
var barters: Array[Dictionary] = []


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_data = parsed if parsed is Dictionary else {}
	return _data


static func reload() -> void:
	_data = {}
	_goods.clear()


static func display_name() -> String:
	return str(data().get("name", "Wandering trader"))


static func markup() -> float:
	return PmcAi.number(data(), "sell_markup", 1.5)


static func buy_share() -> float:
	return PmcAi.number(data(), "buy_share", 0.5)


## What he charges for `item`, in roubles: sell_markup × the more of its worth and its best resale with
## a Wanted bonus, rounded up.
static func sell_price(item: ItemInstance) -> int:
	var resale := float(Selling.best_resale(item)) * TraderStock.wanted_multiplier()
	return ceili(maxf(float(Selling.item_value(item)), resale) * markup())


## What he pays for `item`, in roubles: buy_share of what the best-paying unlocked trader pays you for it
## now (a dollar at the dollar rate), rounded down; 0 if nobody buys it.
static func buy_price(item: ItemInstance) -> int:
	return floori(best_trader_price(item) * buy_share())


## What the best-paying unlocked trader pays you for `item` now, in roubles.
static func best_trader_price(item: ItemInstance) -> int:
	var best := 0
	for trader_id in TraderTable.ids():
		if TraderTable.is_unlocked(trader_id) and Selling.buys(trader_id, item.data):
			best = maxi(best, Trading.spent_value(Selling.price(trader_id, item), Selling.currency(trader_id)))
	return best


## His stock and barters on `plan`'s floor, in room `room_id`, seeded by (seed, floor, room).
static func make(plan: FloorPlan, room_id: int) -> WanderingTrader:
	var trader := WanderingTrader.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = plan.seed_of(["trader", room_id])
	var rules := FloorLoot.rules(plan.floor_number, plan.theme, "trader")
	var stock_rule := PmcAi.dict(data().get("stock"))
	var stock_rules := rules.duplicate()
	stock_rules["min"] = maxi(int(rules.get("min", 0)), FloorLoot.rarity_index(stock_rule.get("min", "common")))
	var count: Array = PmcAi.pair(stock_rule.get("count"), [5, 7])
	for i in rng.randi_range(int(count[0]), int(count[1])):
		var rolled := LootPickup.LOOSE.roll_items(rng, null, rules.boost, [], stock_rules)
		if not rolled.is_empty() and sell_price(rolled[0]) > 0:
			trader.stock.append({"item": rolled[0], "price": sell_price(rolled[0]), "sold": false})
	var barter_rule := PmcAi.dict(data().get("barters"))
	var barter_rules := rules.duplicate()
	barter_rules["min"] = maxi(int(rules.get("min", 0)), FloorLoot.rarity_index(barter_rule.get("min", "rare")))
	var most := maxi(int(barter_rule.get("max_count", 5)), 1)
	var barter_count: Array = PmcAi.pair(barter_rule.get("count"), [2, 3])
	for i in rng.randi_range(int(barter_count[0]), int(barter_count[1])):
		var rolled := LootPickup.LOOSE.roll_items(rng, null, rules.boost, [], barter_rules)
		if rolled.is_empty():
			continue
		var need := barter_need(rolled[0])
		var options := goods().filter(func(good: Dictionary) -> bool: return float(good.resale) * most >= need)
		if options.is_empty() or need <= 0.0:
			continue
		var good: Dictionary = options[rng.randi_range(0, options.size() - 1)]
		trader.barters.append({"good": good.id, "count": maxi(ceili(need / float(good.resale)), 1), "item": rolled[0], "done": false})
	return trader


## The roubles of barter goods (at their best resale) a barter for `item` asks for: markup × the most it
## could ever be sold for, a Wanted bonus included.
static func barter_need(item: ItemInstance) -> float:
	return float(Selling.best_resale(item)) * TraderStock.wanted_multiplier() * PmcAi.number(PmcAi.dict(data().get("barters")), "markup", 1.5)


## The barter goods he takes: every lootable item of the barters' groups with a resale, {"id", "resale"}
## (one of it, roubles), by id.
static func goods() -> Array[Dictionary]:
	if _goods.is_empty():
		var groups: Array = PmcAi.dict(data().get("barters")).get("groups", [])
		var ids: Array[String] = []
		for each in ItemDB.all_items():
			if each.group in groups and each.loot_weight > 0.0:
				ids.append(each.id)
		ids.sort()
		for id in ids:
			var resale := Selling.best_resale(ItemInstance.create(id))
			if resale > 0:
				_goods.append({"id": id, "resale": resale})
	return _goods


## True if `item` fits in `inventory`'s pockets, rig or backpack (after `taking` [id, count] out of it).
static func fits(inventory: Inventory, item: ItemInstance, taking := []) -> bool:
	var probe := inventory.duplicate_deep()
	if not taking.is_empty():
		probe.take(str(taking[0]), int(taking[1]))
	return probe.add(item.duplicate_deep())


## Buys his `index`th item: "" on success, else why not (sold, money, room).
func buy(index: int, inventory: Inventory) -> String:
	if index < 0 or index >= stock.size():
		return "No such item"
	var offer: Dictionary = stock[index]
	if offer.sold:
		return "Sold"
	if GameState.roubles < int(offer.price):
		return "Not enough roubles: %s needed" % UiFormat.money(int(offer.price))
	var item: ItemInstance = offer.item
	if not fits(inventory, item):
		return "No room for the %s" % item.data.display_name
	_mark_bought(item)
	inventory.add(item)
	GameState.roubles -= int(offer.price)
	Stats.spent(int(offer.price))
	offer.sold = true
	return ""


## Why he won't buy `item` from `inventory` ("" if he will).
static func sell_block_reason(item: ItemInstance, inventory: Inventory) -> String:
	if inventory.holder_of(item) == null:
		return "It isn't in your pockets, rig or backpack"
	for grid in inventory.grids():
		if grid.kind == &"secure" and grid.find_holder(item):
			return "Take it out of your secure container first"
	if not item.is_empty_container():
		return "Empty it first"
	if buy_price(item) <= 0:
		return "He doesn't want that"
	return ""


## Sells him `item`: "" on success (paid at once), else why not.
func sell(item: ItemInstance, inventory: Inventory) -> String:
	var reason := sell_block_reason(item, inventory)
	if reason != "":
		return reason
	var price := buy_price(item)
	inventory.remove_item(item)
	Cosmetics.strip(item)  # Its skins go back to the collection (DESIGN.md §6.7).
	GameState.roubles += price
	Stats.earned(price)
	return ""


## Why the `index`th barter can't go now ("" if it can).
func barter_block_reason(index: int, inventory: Inventory) -> String:
	if index < 0 or index >= barters.size():
		return "No such barter"
	var offer: Dictionary = barters[index]
	if offer.done:
		return "Traded"
	var have := inventory.count_of(str(offer.good))
	if have < int(offer.count):
		return "Needs %d× %s (you have %d)" % [int(offer.count), ExtractTable.item_name(str(offer.good)), have]
	if not fits(inventory, offer.item, [offer.good, offer.count]):
		return "No room for the %s" % (offer.item as ItemInstance).data.display_name
	return ""


## Trades the `index`th barter: its goods out of your pockets, rig and backpack, his item in.
func barter(index: int, inventory: Inventory) -> String:
	var reason := barter_block_reason(index, inventory)
	if reason != "":
		return reason
	var offer: Dictionary = barters[index]
	inventory.take(str(offer.good), int(offer.count))
	_mark_bought(offer.item)
	inventory.add(offer.item)
	offer.done = true
	return ""


## Bought, not looted: never found in raid, and not claimed as loot (FoundInRaid.claim()).
static func _mark_bought(item: ItemInstance) -> void:
	for each in item.all_items():
		each.fir = false
		each.fir_pending = false
		each.brought_in = true


static func problems() -> Array[String]:
	return problems_of(data())


static func problems_of(table: Dictionary) -> Array[String]:
	var found: Array[String] = []
	if table.is_empty():
		return ["wandering_trader.json: missing or not a JSON object"]
	if PmcAi.number(table, "sell_markup", 0.0) <= 1.0:
		found.append("wandering_trader.json: sell_markup must be above 1 (or what he sells could be sold on at a profit)")
	var share := PmcAi.number(table, "buy_share", -1.0)
	if share <= 0.0 or share >= 1.0:
		found.append("wandering_trader.json: buy_share must be above 0 and below 1 (never above the best trader's price)")
	var barter := PmcAi.dict(table.get("barters"))
	if PmcAi.number(barter, "markup", 0.0) <= 1.0:
		found.append("wandering_trader.json: barters.markup must be above 1")
	if int(barter.get("max_count", 0)) < 1:
		found.append("wandering_trader.json: barters.max_count must be 1 or more")
	for key in ["stock", "barters"]:
		var entry := PmcAi.dict(table.get(key))
		var count: Array = PmcAi.pair(entry.get("count"), [-1, -2])
		if int(count[0]) < 0 or int(count[1]) < int(count[0]):
			found.append("wandering_trader.json: %s.count must be [min, max]" % key)
		if FloorLoot.rarity_index(entry.get("min", ""), -1) < 0:
			found.append("wandering_trader.json: %s.min is not a rarity" % key)
	var groups: Array = barter.get("groups", []) if barter.get("groups") is Array else []
	if groups.is_empty() or not ItemDB.all_items().any(func(each: ItemData) -> bool: return each.group in groups):
		found.append("wandering_trader.json: barters.groups must name barter goods' groups")
	return found
