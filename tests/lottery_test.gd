extends "res://tests/test_base.gd"
## Scratch-off lottery tickets (DESIGN.md §6.8; plan E16): the ticket items and prize tables and broken
## copies of them, the drops in the gas station, store shelf, drawer and jacket tables and on Scav bodies
## (every tier, Commons far more often than Mythic Million) and found in raid once extracted, prize rates
## over many seeded cards against each table, every prize kind paid (roubles, Drip, an item not found in
## raid, a banked spin used on the machine, a skin with wear and a duplicate's Drip, the pity counter
## untouched, an item waiting for room), higher tiers paying more, the trader price under the expected
## roubles and items, no trader or flea offer selling a ticket, no re-roll on reload and an unfinished card
## paid once, no scratching in a raid, selling, barters and the FIR hand-in quest line, the save round trip
## and a version 22 save, and DESIGN.md's tables.

## 2026-11-24 12:00 UTC: the clock the suite runs on (the Scorched Earth season in the machine).
const NOW := 1795521600.0
const TICKETS := ["ticket_lucky_scratch", "ticket_silver_rush", "ticket_gold_jackpot", "ticket_diamond_fortune", "ticket_mythic_million"]
## The named drop sources and their side roll's chance of a ticket.
const SOURCES := [["gas_station", 0.15], ["store_shelf", 0.12], ["drawer", 0.06], ["jacket", 0.08], ["scav_kit/loot", 0.05]]

var table: GDScript
var lottery: GDScript
var cos: GDScript
var work: GDScript
var selling: GDScript
var trading: GDScript
var quests: GDScript
var barters: GDScript
var ops: GDScript


func run() -> void:
	table = load("res://scripts/data/lottery_table.gd")
	lottery = load("res://scripts/progression/lottery.gd")
	cos = load("res://scripts/progression/cosmetics.gd")
	work = load("res://scripts/progression/hideout_work.gd")
	selling = load("res://scripts/progression/selling.gd")
	trading = load("res://scripts/progression/trading.gd")
	quests = load("res://scripts/progression/quest_log.gd")
	barters = load("res://scripts/data/barter_table.gd")
	ops = load("res://scripts/progression/operations.gd")
	work.now_override = NOW
	_data()
	_broken()
	_drops()
	_found_in_raid()
	_rates()
	_kinds()
	_economy()
	_never_sold()
	_no_reroll()
	_no_raid()
	_trading()
	_quest_line()
	_saves()
	_design()
	work.now_override = -1.0


## A new BEAR profile on the suite's clock, with lottery seed `seed`, nothing in a raid.
func _profile(seed := 7) -> void:
	work.now_override = NOW
	gs.raid = {}
	fresh_profile(0)
	gs.lottery = lottery.blank(seed)
	gs.cosmetics = cos.blank(seed + 100)


## A ticket of `id` in the stash (found in raid if `found`); returns it.
func _ticket(id: String, found := false, amount := 1) -> RefCounted:
	var piece: RefCounted = item(id, amount)
	piece.fir = found
	gs.stash.add(piece)
	for each in gs.stash.items:
		if each.data.id == id and each.fir == found:
			return each
	return piece


## The first card number at or after `from` whose roll of `ticket` gives a prize of `kind` (-1: none in
## 20,000).
func _number_for(ticket: String, kind: String, from := 0) -> int:
	for number in range(from, from + 20000):
		if str(lottery.roll(ticket, number, NOW).prize.kind) == kind:
			return number
	return -1


# --- The data ------------------------------------------------------------------------------------

func _data() -> void:
	section("The ticket items and the prize tables")
	check(table.problems().is_empty(), "LotteryTable.problems() is clean (%s)" % str(table.problems().slice(0, 3)))
	var rarities := []
	for id: String in TICKETS:
		var data: Resource = db.get_item(id) if db.has_item(id) else null
		if not check(data != null, "%s exists" % id):
			continue
		rarities.append(data.rarity)
		check(data.category_name() == "ticket" and data.size == Vector2i.ONE and data.base_value > 0 and data.weight_kg > 0.0 and data.get_icon() != null
			and data.stats.get("ticket") is Dictionary, "%s: a 1×1 ticket with a value, a weight, an icon and its card colours" % data.display_name)
	check(rarities == [0, 1, 2, 4, 5], "the tiers are Common, Uncommon, Rare, Epic and Legendary, no Ultra Rare ticket (%s)" % str(rarities))
	check(table.tickets() == TICKETS, "a prize table for each ticket, in tier order")
	var names: Array = TICKETS.map(func(id: String) -> String: return db.get_item(id).display_name)
	check(names == ["Lucky Scratch", "Silver Rush", "Gold Jackpot", "Diamond Fortune", "Mythic Million"], "named as asked: %s" % str(names))
	var panels: Array = TICKETS.map(func(id: String) -> int: return table.panels(id).x * table.panels(id).y)
	check(panels == [3, 4, 6, 8, 9], "more panels on higher tiers: %s" % str(panels))
	var kinds := {}
	for id: String in TICKETS:
		for row: Dictionary in table.prizes(id):
			kinds[row.kind] = true
	check(kinds.size() == 6, "every prize kind is in the tables: %s" % str(kinds.keys()))
	var mythic: Array = table.prizes("ticket_mythic_million")
	var legendary_skin: Array = mythic.filter(func(row: Dictionary) -> bool: return row.kind == "skin" and row.rarity == "legendary")
	var jackpot: Array = mythic.filter(func(row: Dictionary) -> bool: return row.kind == "roubles" and int(row.get("amount", 0)) >= 10000000)
	check(legendary_skin.size() == 1 and float(legendary_skin[0].weight) <= 1.0 and jackpot.size() == 1 and float(jackpot[0].weight) <= 1.0,
		"Mythic Million: a small chance of a Legendary skin and of a 10,000,000 rouble payout")
	var nothing: Array = TICKETS.map(func(id: String) -> float: return 1.0 - float(table.expected(id).win))
	check(nothing[0] > nothing[1] and nothing[1] > nothing[2] and nothing[2] > nothing[3]
		and nothing[3] > nothing[4], "better odds on higher tiers: nothing %s" % str(nothing.map(func(x: float) -> String: return "%d%%" % roundi(x * 100.0))))


func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


## Broken copies of lottery.json: each kind of mistake is named by problems().
func _broken() -> void:
	section("Broken prize tables are caught")
	var good: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/config/lottery.json"))
	var bad: Dictionary = good.duplicate(true)
	var rows: Array = bad.tickets.ticket_lucky_scratch.prizes
	rows.append({"kind": "jackpot", "weight": 1})
	rows.append({"kind": "roubles", "weight": 0, "amount": 5})
	rows.append({"kind": "item", "item": "no_such_item", "weight": 1})
	rows.append({"kind": "skin", "rarity": "mythical", "weight": 1})
	rows.append({"kind": "item", "pick": {"rarity": "legendary", "category": "food"}, "weight": 1})
	rows.append({"kind": "roubles", "min": 500, "max": 100, "weight": 1})
	rows.append({"kind": "spin", "count": 1, "weight": 1, "colour": "red"})
	bad.tickets.ticket_silver_rush.panels = [1, 2]
	bad.tickets.ticket_mythic_million.prizes = [{"kind": "nothing", "weight": 1}]
	bad.tickets.erase("ticket_gold_jackpot")
	var path := "user://lottery_broken.json"
	_write(path, JSON.stringify(bad))
	table.config_path = path
	var found: Array = table.problems()
	var text := "\n".join(found)
	for wanted: Array in [["kind \"jackpot\"", "an unknown kind"], ["weight must be a number above 0", "a weight of 0"], ["no_such_item doesn't exist", "a missing item"],
			["rarity \"mythical\"", "an unknown rarity"], ["no item matches the pick", "a pick nothing matches"], ["min below max", "a range upside down"],
			["unknown key \"colour\"", "an unknown key"], ["panels must be", "too few panels"], ["ticket_gold_jackpot has no prize table", "a ticket with no table"],
			["no more than the ticket below it", "a tier paying less than the one below"], ["more than 70%", "a ticket selling for more than its share"]]:
		check(wanted[0] in text, "%s is named (%s)" % [wanted[1], wanted[0]])
	table.config_path = table.PATH
	check(table.problems().is_empty(), "the real file is clean again")


# --- Drops ---------------------------------------------------------------------------------------

## Each named source has the side roll; many seeded containers and bodies give every tier, Commons far
## more often than Mythic Million; the anything-tables never roll a ticket.
func _drops() -> void:
	section("Where tickets drop")
	var tickets: Resource = load("res://data/loot_tables/lottery_tickets.tres")
	for source: Array in SOURCES:
		var loot: Resource = load("res://data/loot_tables/%s.tres" % source[0])
		check(loot.extra_table == tickets and is_equal_approx(loot.extra_chance, source[1]), "%s: a %d%% chance of a ticket" % [source[0], roundi(source[1] * 100.0)])
		var rng := RandomNumberGenerator.new()
		rng.seed = 21
		var rolls := 600
		var with_ticket := 0
		for i in rolls:
			if loot.roll(rng).any(func(entry: Dictionary) -> bool: return str(entry.id).begins_with("ticket_")):
				with_ticket += 1
		var share := float(with_ticket) / rolls
		check(absf(share - source[1]) < 4.0 * sqrt(source[1] * (1.0 - source[1]) / rolls), "%s: %d of %d containers held a ticket (%.1f%%)" % [source[0], with_ticket, rolls, share * 100.0])
	# The tier: the ticket table's own rarity weights, the same in every source.
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var counts := {}
	var rolls := 4000
	for i in rolls:
		var id: String = tickets.roll_item(rng).id
		counts[id] = int(counts.get(id, 0)) + 1
	print("  tiers over %d tickets: %s" % [rolls, str(counts)])
	check(TICKETS.all(func(id: String) -> bool: return int(counts.get(id, 0)) > 0), "every tier drops")
	check(int(counts.get("ticket_lucky_scratch", 0)) > 50 * int(counts.get("ticket_mythic_million", 1)), "Lucky Scratch over 50 times as often as Mythic Million")
	var chances: PackedFloat32Array = tickets.chances()
	check(absf(chances[0] - 55.0 / 95.0) < 0.001 and chances[3] == 0.0 and absf(chances[5] - 0.5 / 95.0) < 0.001,
		"by rarity like other loot: Common %.1f%%, Legendary %.2f%%, no Ultra Rare" % [chances[0] * 100.0, chances[5] * 100.0])
	# Each source: every tier over its side rolls (what decides a ticket's tier: the rest of the container
	# was rolled above), until all five have turned up.
	for source: Array in SOURCES:
		var loot: Resource = load("res://data/loot_tables/%s.tres" % source[0])
		var source_rng := RandomNumberGenerator.new()
		source_rng.seed = 33
		var seen := {}
		var tickets_rolled := 0
		while seen.size() < 5 and tickets_rolled < 4000:
			seen[loot.extra_table.roll_item(source_rng).id] = true
			tickets_rolled += 1
		check(seen.size() == 5, "%s: all five tiers within %d tickets (about %d containers)" % [source[0], tickets_rolled, roundi(tickets_rolled / source[1])])
	# Scav bodies: the kit's loot, rolled as a body is.
	var kit: Resource = load("res://data/bots/scav_kit.tres")
	var body_rng := RandomNumberGenerator.new()
	body_rng.seed = 9
	var bodies := 0
	for i in 300:
		var inventory: RefCounted = kit.build(body_rng)
		if inventory.all_items().any(func(each: RefCounted) -> bool: return str(each.data.id).begins_with("ticket_")):
			bodies += 1
	check(bodies >= 5 and bodies <= 30, "Scav bodies: %d of 300 carried a ticket" % bodies)
	var anything: Array = []
	for name: String in ["loose_loot", "default", "crate", "duffle_bag", "safe"]:
		var other: Resource = load("res://data/loot_tables/%s.tres" % name)
		for rarity in 6:
			for data: Resource in other.candidates(rarity):
				if data.category_name() == "ticket":
					anything.append("%s: %s" % [name, data.id])
	check(anything.is_empty(), "no other table rolls a ticket (loose loot, default, crate, duffle bag, safe) %s" % str(anything))


## A ticket looted in a raid is found in raid once you extract with it (and only then).
func _found_in_raid() -> void:
	section("Found tickets are found in raid")
	_profile()
	var fir: GDScript = load("res://scripts/inventory/found_in_raid.gd")
	var inventory: RefCounted = load("res://scripts/inventory/inventory.gd").new()
	fir.mark_brought_in(inventory)
	var looted: RefCounted = item("ticket_gold_jackpot")
	inventory.add(looted)
	fir.claim(inventory)
	check(looted.fir_pending and not looted.fir, "looted in a raid: pending")
	fir.resolve(inventory.all_items(), true)
	check(looted.fir, "extracted with: found in raid")
	var lost: RefCounted = item("ticket_gold_jackpot")
	inventory.add(lost)
	fir.claim(inventory)
	fir.resolve(items([lost]), false)
	check(not lost.fir, "a raid not survived: not found in raid")


# --- Prizes --------------------------------------------------------------------------------------

## Over many seeded cards each prize comes up at its weight's share, and a card's panels show its prize.
func _rates() -> void:
	section("Prize rates over many cards")
	_profile(3)
	for id: String in TICKETS:
		var rows: Array = table.prizes(id)
		var total := 0.0
		for row: Dictionary in rows:
			total += float(row.weight)
		var counts := []
		counts.resize(rows.size())
		counts.fill(0)
		var cards := 6000
		var panels_ok := true
		var near := 0
		var losses := 0
		for number in cards:
			var card: Dictionary = lottery.roll(id, number, NOW)
			counts[int(card.prize.row)] += 1
			var symbols: Array = card.panels.map(func(panel: Dictionary) -> String: return str(panel.symbol))
			var most := 0
			for symbol: String in symbols:
				most = maxi(most, symbols.count(symbol))
			if card.win:
				panels_ok = panels_ok and symbols.count(str(card.prize.symbol)) == 3 and most == 3
			else:
				losses += 1
				near += 1 if card.near_miss else 0
				panels_ok = panels_ok and most <= 2
			panels_ok = panels_ok and symbols.size() == table.panels(id).x * table.panels(id).y
		var worst := 0.0
		for index in rows.size():
			var expected := float(rows[index].weight) / total
			var sigma := sqrt(expected * (1.0 - expected) / cards)
			worst = maxf(worst, absf(float(counts[index]) / cards - expected) / maxf(sigma, 0.0005))
		check(worst < 4.0, "%s: every prize within 4 sigma of its weight over %d cards (worst %.1f)" % [db.get_item(id).display_name, cards, worst])
		check(panels_ok, "%s: a win shows its symbol on three panels, a loss never three of a kind" % db.get_item(id).display_name)
		check(absf(float(near) / maxi(losses, 1) - table.near_miss()) < 0.05, "%s: %d%% of losses tease a near miss" % [db.get_item(id).display_name, roundi(near * 100.0 / maxi(losses, 1))])
	var again: Dictionary = lottery.roll("ticket_gold_jackpot", 17, NOW)
	check(again == lottery.roll("ticket_gold_jackpot", 17, NOW), "the same number always rolls the same card")
	var average := []
	for id: String in TICKETS:
		var sum := 0.0
		for number in 3000:
			sum += table.cash_value(table.prizes(id)[int(lottery.roll(id, number, NOW).prize.row)])
		average.append(sum / 3000.0)
	check(average[0] < average[1] and average[1] < average[2] and average[2] < average[3] and average[3] < average[4],
		"higher tiers pay more on average over 3,000 cards: %s" % str(average.map(func(x: float) -> int: return roundi(x))))


## Every kind of prize, scratched from the stash and paid.
func _kinds() -> void:
	section("Every prize kind pays")
	# Roubles.
	_profile()
	var number := _number_for("ticket_silver_rush", "roubles")
	gs.lottery.cards = number
	var ticket: RefCounted = _ticket("ticket_silver_rush", false, 3)
	var roubles: int = gs.roubles
	var card: Dictionary = lottery.scratch(ticket, gs.stash)
	check(not card.is_empty() and ticket.count == 2 and gs.lottery.cards == number + 1 and gs.lottery.card == card and not card.paid and gs.roubles == roubles,
		"scratching takes one ticket off the stack, rolls card %d and keeps it unpaid" % number)
	var paid: Dictionary = lottery.pay(card)
	check(gs.roubles == roubles + int(card.prize.amount) and card.paid and "You win" in str(paid.text), "roubles: %s paid (%s)" % [card.prize.text, paid.text])
	check(lottery.pay(card).is_empty() and gs.roubles == roubles + int(card.prize.amount), "a paid card pays nothing more")
	check(int(gs.stats.tickets_scratched) == 1 and int(gs.stats.best_ticket_win) == int(card.prize.amount), "the stats count it and the best win")
	# Drip.
	gs.lottery.cards = _number_for("ticket_silver_rush", "drip")
	var drip: int = gs.drip
	card = lottery.scratch(ticket, gs.stash)
	lottery.pay(card)
	check(gs.drip == drip + int(card.prize.amount), "Drip: %s" % card.prize.text)
	# An item, not found in raid, from a found-in-raid ticket.
	gs.lottery.cards = _number_for("ticket_silver_rush", "item")
	var found: RefCounted = _ticket("ticket_silver_rush", true)
	card = lottery.scratch(found, gs.stash)
	var prize_id := str(card.prize.item)
	var before: int = gs.stash.count_of(prize_id)
	lottery.pay(card)
	var pieces: Array = gs.stash.items.filter(func(each: RefCounted) -> bool: return each.data.id == prize_id)
	check(card.fir and gs.stash.count_of(prize_id) == before + 1 and pieces.all(func(each: RefCounted) -> bool: return not each.fir),
		"an item: %s in the stash, not found in raid (the ticket was)" % card.prize.text)
	# A banked spin, used on the machine.
	gs.lottery.cards = _number_for("ticket_gold_jackpot", "spin")
	card = lottery.scratch(_ticket("ticket_gold_jackpot"), gs.stash)
	var rolls: int = gs.cosmetics.rolls
	var pity: int = gs.cosmetics.pity
	lottery.pay(card)
	check(cos.banked_spins() == int(card.prize.count) and gs.cosmetics.rolls == rolls and gs.cosmetics.pity == pity, "spins: %d banked on the machine" % int(card.prize.count))
	check(cos.spin_block_reason(1, false, true) == "" and cos.spin_block_reason(10, false, true) != "", "a banked spin is one spin at a time")
	gs.drip = 0
	var results: Array = cos.spin(1, false, true)
	check(results.size() == 1 and cos.banked_spins() == int(card.prize.count) - 1 and gs.cosmetics.rolls == rolls + 1 and gs.cosmetics.spins == 1 and gs.drip >= 0
		and results[0].free, "the machine spins it for no Drip: one banked spin used, a roll like any other")
	check(cos.spin_block_reason(1) != "", "and the Drip spin is still unaffordable (the banked spin cost nothing)")
	# A skin: wear, then a duplicate paying Drip back; the pity counter and the machine's rolls untouched.
	gs.lottery.cards = _number_for("ticket_diamond_fortune", "skin")
	card = lottery.scratch(_ticket("ticket_diamond_fortune"), gs.stash)
	rolls = gs.cosmetics.rolls
	pity = gs.cosmetics.pity
	var skins: GDScript = load("res://scripts/data/skin_table.gd")
	var skin_id := str(card.prize.skin)
	check(skins.has(skin_id) and int(card.prize.rarity) >= 3 and float(card.prize.wear) >= 0.0 and float(card.prize.wear) <= 1.0,
		"a skin: %s, from the machine's pool with its wear" % card.prize.text)
	lottery.pay(card)
	check(gs.cosmetics.owned.has(skin_id) and is_equal_approx(float(gs.cosmetics.owned[skin_id]), float(card.prize.wear)) and gs.cosmetics.rolls == rolls
		and gs.cosmetics.pity == pity, "in the collection with that wear; the machine's pity counter and rolls don't move")
	var duplicate: Dictionary = card.duplicate(true)
	duplicate.paid = false
	drip = gs.drip
	var again: Dictionary = lottery.pay(duplicate)
	check(again.duplicate and gs.drip == drip + skins.duplicate_drip(int(card.prize.rarity)) and "duplicate" in str(again.text),
		"the same skin again is a duplicate: %d Drip back" % skins.duplicate_drip(int(card.prize.rarity)))
	# Nothing.
	gs.lottery.cards = _number_for("ticket_lucky_scratch", "nothing")
	roubles = gs.roubles
	card = lottery.scratch(_ticket("ticket_lucky_scratch"), gs.stash)
	check(lottery.pay(card).text.begins_with("No win") and gs.roubles == roubles and gs.stash.count_of("ticket_lucky_scratch") == 0, "nothing: no win, and the ticket is gone")
	# An item with no room waits, like the daily tasks' owed items.
	_profile()
	var grid: GDScript = load("res://scripts/inventory/inventory_grid.gd")
	gs.stash = grid.new(Vector2i(1, 1), &"stash")
	gs.lottery.cards = _number_for("ticket_mythic_million", "item")
	var big: RefCounted = _ticket("ticket_mythic_million")
	card = lottery.scratch(big, gs.stash)
	gs.stash.add(item("bolts", 1))
	var result: Dictionary = lottery.pay(card)
	var prize := str(card.prize.item)
	check(int(result.owed) == 1 and gs.operations.owed.size() == 1 and str(gs.operations.owed[0].id) == prize and gs.stash.count_of(prize) == 0 and "waits for room" in str(result.text),
		"no room: %s waits with the owed items" % card.prize.text)
	gs.stash = grid.new(Vector2i(10, 30), &"stash")
	check(ops.deliver_owed() == 1 and gs.stash.count_of(prize) == 1 and gs.operations.owed.is_empty() and not gs.stash.items[0].fir, "and arrives once there's room, not found in raid")


## Higher tiers pay more; the trader price stays under the share of the roubles and items scratching pays.
func _economy() -> void:
	section("Tickets in the economy")
	_profile()
	var share: float = table.max_sell_share()
	var last := 0.0
	for id: String in TICKETS:
		var paid: Dictionary = table.expected(id)
		var price: int = selling.best_resale(item(id))
		check(price == int(paid.best_price) and float(price) <= share * float(paid.cash) and float(price) * 1.05 <= share * float(paid.cash),
			"%s sells for at most %s (%d%% of the %s it pays on average; under %d%% with the Collectors Shelf's 3%% too)" % [db.get_item(id).display_name,
			_money(price), roundi(float(paid.share) * 100.0), _money(roundi(paid.cash)), roundi(share * 100.0)])
		check(float(paid.cash) > last, "%s pays more on average than the tier below" % db.get_item(id).display_name)
		last = float(paid.cash)
	check(float(table.expected("ticket_mythic_million").drip) > float(table.expected("ticket_lucky_scratch").drip)
		and float(table.expected("ticket_mythic_million").spins) > float(table.expected("ticket_lucky_scratch").spins), "and more Drip and spins on top")


func _money(amount: int) -> String:
	return load("res://scripts/ui/ui_format.gd").money(amount)


## No trader sells a ticket (buy offers, the fence's used stock, barter rewards) and the flea market
## neither lists nor sells one.
func _never_sold() -> void:
	section("Tickets come only from raids")
	_profile()
	var stock: GDScript = load("res://scripts/progression/trader_stock.gd")
	var offered := []
	for trader: String in load("res://scripts/data/trader_table.gd").ids():
		for offer: Dictionary in trading.buy_list(trader):
			if str(offer.get("item", "")).begins_with("ticket_"):
				offered.append(offer.id)
	for number in 60:
		for offer: Dictionary in stock.used_offers_on("mole", number):
			if str(offer.get("item", "")).begins_with("ticket_"):
				offered.append(offer.id)
	for barter: Dictionary in barters.all():
		for reward: Dictionary in barters.rewards(barter):
			if str(reward.item).begins_with("ticket_"):
				offered.append(barter.id)
	check(offered.is_empty(), "no buy offer, worn stock over 60 restocks or barter reward is a ticket %s" % str(offered))
	var flea: GDScript = load("res://scripts/data/flea_table.gd")
	var market: GDScript = load("res://scripts/progression/flea_market.gd")
	var pooled := []
	for rarity in 6:
		pooled.append_array(flea.pool(rarity).filter(func(id: String) -> bool: return id.begins_with("ticket_")))
	check(pooled.is_empty() and TICKETS.all(func(id: String) -> bool: return flea.ban_reason(db.get_item(id)) == "Lottery tickets can't go on the flea market"),
		"the flea market never lists one: banned (\"Lottery tickets can't go on the flea market\")")
	gs.level = 20
	var mine: RefCounted = _ticket("ticket_gold_jackpot", true)
	check(market.list_block_reason(mine, 60000) == "Lottery tickets can't go on the flea market", "and a found-in-raid one can't be put up")


# --- Saving and reloading ------------------------------------------------------------------------

## The card is rolled and saved before the screen opens: a reload shows the same card, never a new roll;
## an unfinished card is paid once, on the next load.
func _no_reroll() -> void:
	section("No re-roll; an unfinished card is paid once")
	_profile(41)
	gs.lottery.cards = _number_for("ticket_gold_jackpot", "roubles")
	var card: Dictionary = lottery.scratch(_ticket("ticket_gold_jackpot"), gs.stash)
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(sm.SAVE_PATH))
	check(saved.profile.lottery.card.number == card.number and not saved.profile.lottery.card.paid and int(saved.profile.lottery.cards) == int(card.number) + 1
		and not saved.stash.any(func(entry: Dictionary) -> bool: return str(entry.id) == "ticket_gold_jackpot"),
		"the card is saved unpaid, the ticket gone from the saved stash, before anything is shown")
	var roubles: int = gs.roubles
	check(sm.load_game(), "the game loads again (quit on the scratch screen)")
	check(gs.lottery.card.paid and gs.roubles == roubles + int(card.prize.amount) and str(gs.lottery.card.prize.text) == str(card.prize.text)
		and int(gs.lottery.card.number) == int(card.number), "the unfinished card is paid on load: %s" % card.prize.text)
	var after: Dictionary = gs.to_dict()
	gs.from_dict(JSON.parse_string(JSON.stringify(after)))
	check(gs.roubles == roubles + int(card.prize.amount), "loading again pays nothing more")
	check(sm.load_game() and gs.roubles == roubles + int(card.prize.amount), "nor does loading the save it wrote")
	var next: Dictionary = lottery.scratch(_ticket("ticket_gold_jackpot"), gs.stash)
	check(int(next.number) == int(card.number) + 1, "the next ticket rolls the next card, not the same one")
	sm.load_game()
	check(gs.lottery.card.number == next.number, "reloading after a scratch keeps that card (%d), never a new roll" % int(next.number))


func _no_raid() -> void:
	section("Not in a raid")
	_profile()
	var ticket: RefCounted = _ticket("ticket_lucky_scratch")
	gs.raid = {"side": "pmc", "map": "test_yard", "loadout": gs.pmc_loadout(), "seed": 4, "boss": false, "pmcs": 0}
	check(lottery.scratch_block_reason(ticket, gs.stash) == "Scratch it after the raid", "in a raid: \"Scratch it after the raid\"")
	check(lottery.scratch(ticket, gs.stash).is_empty() and gs.stash.count_of("ticket_lucky_scratch") == 1 and int(gs.lottery.cards) == 0, "and nothing is taken or rolled")
	gs.raid = {}
	check(lottery.scratch_block_reason(ticket, gs.stash) == "" and lottery.scratch_block_reason(item("bolts"), gs.stash) == "Not a lottery ticket",
		"out of the raid it can be; a bolt can't")
	var loose: RefCounted = item("ticket_lucky_scratch")
	check(lottery.scratch_block_reason(loose, gs.stash) != "", "nor a ticket that isn't yours")


# --- Trading -------------------------------------------------------------------------------------

func _trading() -> void:
	section("Selling and barters")
	_profile()
	var ticket: RefCounted = _ticket("ticket_lucky_scratch")
	check(selling.buys("zoya", ticket.data) and selling.buys("mole", ticket.data) and not selling.buys("bulat", ticket.data) and not selling.buys("broker", ticket.data),
		"Auntie Zoya and Mole buy tickets; Bulat and The Broker don't")
	var price: int = selling.price("zoya", ticket)
	check(price == floori(5500 * 0.5) and selling.best_trader(ticket) == "zoya", "Auntie Zoya pays %s at LL1 (half its value), the best offer" % _money(price))
	var roubles: int = gs.roubles
	check(selling.sell("zoya", [ticket]) == "" and gs.roubles == roubles + price and gs.stash.count_of("ticket_lucky_scratch") == 0, "sold unscratched: the price shown is the price paid")
	var with_tickets: Array = barters.all().filter(func(barter: Dictionary) -> bool:
		return barters.requirements(barter).any(func(need: RefCounted) -> bool: return need.item_id.begins_with("ticket_")))
	var traders := {}
	for barter: Dictionary in with_tickets:
		traders[barter.trader] = true
	check(with_tickets.size() >= 3 and traders.size() >= 3, "%d barters take tickets, at %s" % [with_tickets.size(), ", ".join(traders.keys())])
	check(with_tickets.all(func(barter: Dictionary) -> bool: return barters.check(barter).is_empty()), "every one follows the barter rules and value checks")
	var several: Dictionary = barters.find("zoya_barter_lucky_scratch")
	var need: RefCounted = barters.requirements(several)[0]
	check(need.item_id == "ticket_lucky_scratch" and need.count >= 3, "Auntie Zoya's takes %d Lucky Scratch" % need.count)
	var higher: Array = with_tickets.filter(func(barter: Dictionary) -> bool: return barters.requirements(barter).any(func(each: RefCounted) -> bool:
		return db.get_item(each.item_id).rarity >= 4))
	check(not higher.is_empty(), "and one takes a higher tier: %s" % str(higher.map(func(barter: Dictionary) -> String: return barter.id)))
	_ticket("ticket_lucky_scratch", false, 4)
	check(trading.barter(several) == "" and gs.stash.count_of("ticket_lucky_scratch") == 0 and gs.stash.count_of("vodka") == 1 and gs.stash.count_of("canned_beef") == 1,
		"the barter trades: four tickets for a vodka and a tin of beef")
	var item_uses: GDScript = load("res://scripts/progression/item_uses.gd")
	check(item_uses.of("ticket_diamond_fortune").any(func(use: Dictionary) -> bool: return use.kind == "barter"), "a ticket a barter takes is marked needed for it")


## Mole's line asks for found-in-raid unscratched tickets of rising tiers.
func _quest_line() -> void:
	section("The hand-in quest line")
	_profile()
	var line: Array = ["mole_small_change", "mole_silver_lining", "mole_house_always_wins"].map(func(id: String) -> Dictionary: return quests.find(id))
	check(line.all(func(quest: Dictionary) -> bool: return not quest.is_empty() and quest.trader == "mole"), "Mole's three quests")
	var tiers := []
	for quest: Dictionary in line:
		for objective: Dictionary in quest.objectives:
			check(objective.type == "hand_in" and objective.fir == true and str(objective.item).begins_with("ticket_"), "%s asks for found-in-raid %s" % [quest.name, objective.item])
			tiers.append(db.get_item(str(objective.item)).rarity)
	check(tiers == [0, 1, 2, 4], "rising tiers: %s" % str(tiers))
	check(line[1].requires == ["mole_small_change"] and line[2].requires == ["mole_silver_lining"], "each after the one before")
	gs.quests["mole_no_questions"] = {"state": "completed", "progress": [2, 1]}
	gs.add_xp(load("res://scripts/progression/progression.gd").xp_for_level(5) - gs.xp)
	var first: Dictionary = line[0]
	check(quests.accept(first), "Small Change is accepted at level 5")
	_ticket("ticket_lucky_scratch", false, 3)
	check(quests.hand_in(first, 0) == 0 and gs.stash.count_of("ticket_lucky_scratch") == 3, "tickets not found in raid aren't taken")
	_ticket("ticket_lucky_scratch", true, 3)
	check(quests.hand_in(first, 0) == 3 and gs.stash.count_of("ticket_lucky_scratch") == 3, "three found in raid are")
	var roubles: int = gs.roubles
	check(quests.complete(first) == "" and gs.roubles == roubles + 30000, "turned in: its rewards")
	var item_uses: GDScript = load("res://scripts/progression/item_uses.gd")
	check(item_uses.of("ticket_silver_rush").any(func(use: Dictionary) -> bool: return use.kind == "quest" and use.fir), "the next quest marks Silver Rush as needed (found in raid)")


func _saves() -> void:
	section("Saved, and a version 22 save")
	_profile(55)
	gs.lottery.cards = _number_for("ticket_lucky_scratch", "roubles")
	var card: Dictionary = lottery.scratch(_ticket("ticket_lucky_scratch"), gs.stash)
	lottery.pay(card)
	cos.bank_spins(3)
	var data: Dictionary = gs.to_dict()
	var before: Dictionary = gs.lottery.duplicate(true)
	gs.from_dict(JSON.parse_string(JSON.stringify(data)))
	check(int(gs.lottery.seed) == int(before.seed) and int(gs.lottery.cards) == int(before.cards) and gs.lottery.card.number == before.card.number and gs.lottery.card.paid
		and cos.banked_spins() == 3 and int(gs.stats.tickets_scratched) == 1, "the seed, the card count, the last card, the banked spins and the stats round trip")
	var old: Dictionary = JSON.parse_string(JSON.stringify(data))
	old.version = 22
	old.profile.erase("lottery")
	old.profile.cosmetics.erase("banked")
	old.profile.stats.erase("tickets_scratched")
	old.profile.stats.erase("best_ticket_win")
	gs.from_dict(old)
	check(int(gs.lottery.cards) == 0 and gs.lottery.card.is_empty() and cos.banked_spins() == 0 and int(gs.stats.tickets_scratched) == 0, "a version 22 save: no cards, no banked spins")
	var seed_one: int = gs.lottery.seed
	gs.from_dict(old)
	check(int(gs.lottery.seed) == seed_one, "seeded from the save itself: reloading it rolls the same")
	var gone: Dictionary = JSON.parse_string(JSON.stringify(data))
	gone.profile.lottery.card.ticket = "ticket_no_such"
	gs.from_dict(gone)
	check(gs.lottery.card.is_empty(), "a card for a ticket that's gone is dropped")


## DESIGN.md §6.8 has the tables as the data has them (the expected text is written to user:// to paste in).
func _design() -> void:
	section("DESIGN.md's lottery tables")
	_profile()
	table.clear()
	var tables: String = table.design_table()
	var design := FileAccess.get_file_as_string("res://DESIGN.md")
	var found := Array(tables.split("\n\n")).all(func(part: String) -> bool: return part in design)
	if not found:
		_write("user://lottery_tables.md", tables + "\n")
	check(found, "DESIGN.md §6.8 has every ticket's table and expected value as the data has them (expected: %s)" % ProjectSettings.globalize_path("user://lottery_tables.md"))
