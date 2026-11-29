class_name Lottery
extends RefCounted
## Scratching lottery tickets (DESIGN.md §6.8; the prize tables are LotteryTable's). Out of a raid only:
## scratch() takes one ticket from its stack, rolls its card (roll(): seeded by the profile's seed and the
## card's number, so reloading can't roll it again), keeps it as the open card and saves, all before the
## scratch screen opens. The screen only shows what was decided; pay() pays the prize once, when the card
## is revealed (or the screen goes away, or the game loads with a card still unpaid: settle()), and saves.
##
## Prizes: roubles, Drip, an item (in the stash, never found in raid; one with no room waits with the
## daily tasks' owed items, Operations.deliver_owed(), and arrives when there's room), free spins banked on
## the slot machine (Cosmetics.bank_spins()), a skin from the machine's pool with its wear (a duplicate
## pays its Drip back; the machine's pity counter and rolls don't move), or nothing.
##
## GameState.lottery: {"seed" (the profile's roll seed), "cards" (cards rolled so far: the next card's
## number), "card" (the last card rolled, {} for none: {"number", "ticket", "time", "prize", "panels",
## "win", "near_miss", "fir", "paid", "result"})}. Saved (to_save()).

## A card's prize: {"kind", "row" (its prize row), "symbol", "text", and "amount" (roubles, Drip), "item" and
## "count" (an item), "count" (spins), "skin", "rarity", "wear" (a skin)}. A panel: {"symbol", "text"}.


## A new profile's lottery: no cards, a random seed (`seed` when 0 or more).
static func blank(seed := -1) -> Dictionary:
	return {"seed": seed if seed >= 0 else randi(), "cards": 0, "card": {}}


static func state() -> Dictionary:
	return GameState.lottery


static func to_save() -> Dictionary:
	return state().duplicate(true)


## The lottery from a save (none before version 23: blank, seeded by `fallback_seed`, so reloading the same
## old save rolls the same). A card for a ticket or a kind that no longer exists is dropped.
static func from_save(saved: Variant, fallback_seed: int) -> Dictionary:
	if not saved is Dictionary:
		return blank(absi(fallback_seed))
	var result := blank(absi(int(saved.get("seed", fallback_seed))))
	result.cards = maxi(int(saved.get("cards", 0)), 0)
	var card: Variant = saved.get("card", {})
	if card is Dictionary and not card.is_empty() and LotteryTable.tickets().has(str(card.get("ticket", ""))) and card.get("prize") is Dictionary \
			and str(card.prize.get("kind", "")) in LotteryTable.KINDS and card.get("panels") is Array:
		result.card = (card as Dictionary).duplicate(true)
		result.card.number = int(card.get("number", 0))
		result.card.paid = bool(card.get("paid", false))
	return result


## True when `item` is a lottery ticket.
static func is_ticket(item: ItemInstance) -> bool:
	return item != null and LotteryTable.is_ticket(item.data)


## The card rolled but not yet paid ({} for none).
static func open_card() -> Dictionary:
	var card: Dictionary = state().get("card", {})
	return card if not card.is_empty() and not card.get("paid", false) else {}


# --- Scratching ---------------------------------------------------------------------------------

## Why `item` can't be scratched now ("" if it can): not a ticket, in a raid, or not in `holder`.
static func scratch_block_reason(item: ItemInstance, holder: InventoryGrid = null) -> String:
	if not is_ticket(item):
		return "Not a lottery ticket"
	if not GameState.raid.is_empty():
		return "Scratch it after the raid"
	if holder == null or not item in holder.items:
		return "Only from your stash or what you carry"
	return ""


## Scratches one ticket of the stack `item` in `holder`: takes it (a scratched ticket is gone), rolls its
## card, keeps it as the open card and saves, before anything is shown. A card still unpaid from before is
## paid first. Returns the card ({} if blocked).
static func scratch(item: ItemInstance, holder: InventoryGrid) -> Dictionary:
	if scratch_block_reason(item, holder) != "":
		return {}
	settle()
	Operations.deliver_owed()
	var ticket := item.data.id
	var fir := item.fir
	if item.count > 1:
		item.count -= 1
	else:
		holder.remove(item)
	holder.changed.emit()
	var card := roll(ticket, int(state().cards), HideoutWork.now())
	card.fir = fir
	state().cards = int(state().cards) + 1
	state().card = card
	Stats.add("tickets_scratched")
	SaveManager.save_game()
	return card


## Card number `number` of ticket `ticket_id`, scratched at `time` (the season in the slot machine, for a
## skin): its prize, its panels and whether it wins. The same number always rolls the same card.
static func roll(ticket_id: String, number: int, time: float) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = ("ticket:%d:%s:%d" % [int(state().get("seed", 0)), ticket_id, number]).hash()
	var rows := LotteryTable.prizes(ticket_id)
	var weights := PackedFloat32Array()
	for row: Dictionary in rows:
		weights.append(maxf(float(row.get("weight", 0.0)), 0.0))
	var index := _pick(rng, weights)
	var row: Dictionary = rows[index] if index >= 0 else {"kind": "nothing"}
	var prize := {"kind": str(row.get("kind", "nothing")), "row": index, "symbol": LotteryTable.symbol(row)}
	match prize.kind:
		"roubles":
			if row.has("amount"):
				prize.amount = int(row.amount)
			else:
				var steps := (int(row.max) - int(row.min)) / LotteryTable.ROUBLE_STEP
				prize.amount = int(row.min) + rng.randi_range(0, steps) * LotteryTable.ROUBLE_STEP
		"drip":
			prize.amount = int(row.amount)
		"item":
			prize.count = int(row.get("count", 1))
			if row.has("item"):
				prize.item = str(row.item)
			else:
				var pool := LotteryTable.pool(row.pick)
				var item_weights := PackedFloat32Array()
				for data in pool:
					item_weights.append(data.loot_weight)
				var pick := _pick(rng, item_weights)
				prize.item = pool[pick].id if pick >= 0 else ""
		"spin":
			prize.count = int(row.get("count", 1))
		"skin":
			prize.merge(Cosmetics.prize_roll(rng, LotteryTable.rarity_of(row.get("rarity", "")), time))
	prize.text = prize_text(prize)
	var card := {"number": number, "ticket": ticket_id, "time": time, "prize": prize, "win": prize.kind != "nothing", "near_miss": false,
		"fir": false, "paid": false, "result": {}}
	card.panels = _panels(rng, ticket_id, card)
	return card


## The panels of `card`: a win shows its prize's symbol on three of them, a loss never three of a kind (and
## on LotteryTable.near_miss() of losses, two of the card's top symbol). The other panels show decoys from
## the ticket's own symbols (LotteryTable.symbols_of()), at most two of each.
static func _panels(rng: RandomNumberGenerator, ticket_id: String, card: Dictionary) -> Array:
	var grid := LotteryTable.panels(ticket_id)
	var count := grid.x * grid.y
	var prize: Dictionary = card.prize
	var symbols: Array[String] = []
	symbols.resize(count)
	var order: Array = range(count)
	_shuffle(rng, order)
	var used := {}
	var top := _top_symbol(ticket_id)
	var taken := 0
	if card.win:
		for i in 3:
			symbols[order[i]] = str(prize.symbol)
		used[str(prize.symbol)] = 3
		taken = 3
	elif rng.randf() < LotteryTable.near_miss():
		card.near_miss = true
		for i in 2:
			symbols[order[i]] = top
		used[top] = 2
		taken = 2
	var decoys: Array = LotteryTable.symbols_of(ticket_id).filter(func(each: String) -> bool: return each != str(prize.get("symbol", "")))
	for i in range(taken, count):
		var choices: Array = decoys.filter(func(each: String) -> bool: return int(used.get(each, 0)) < 2)
		var picked: String = choices[rng.randi_range(0, choices.size() - 1)]
		symbols[order[i]] = picked
		used[picked] = int(used.get(picked, 0)) + 1
	var result := []
	for i in count:
		var winning: bool = card.win and symbols[i] == str(prize.symbol)
		result.append({"symbol": symbols[i], "text": short_text(prize) if winning else _decoy_text(rng, ticket_id, symbols[i])})
	return result


## The symbol of the ticket's biggest rouble prize (what a near miss teases).
static func _top_symbol(ticket_id: String) -> String:
	var best := -1.0
	var symbol := "crown"
	for row: Dictionary in LotteryTable.prizes(ticket_id):
		if str(row.get("kind", "")) == "roubles" and LotteryTable.cash_value(row) > best:
			best = LotteryTable.cash_value(row)
			symbol = LotteryTable.symbol(row)
	return symbol


## What a decoy panel says under its symbol: an amount from the ticket's table for money and Drip, else
## the kind's word, or nothing for the symbols that are only decoys.
static func _decoy_text(rng: RandomNumberGenerator, ticket_id: String, symbol: String) -> String:
	var matching := []
	for row: Dictionary in LotteryTable.prizes(ticket_id):
		if LotteryTable.symbol(row) == symbol:
			matching.append(row)
	if matching.is_empty():
		return {"coin": "RUB", "bag": "RUB", "crown": "JACKPOT", "drop": "DRIP", "crate": "ITEM", "gem": "VALUABLE", "star": "SPIN", "mask": "SKIN"}.get(symbol, "")
	var row: Dictionary = matching[rng.randi_range(0, matching.size() - 1)]
	var fake := {"kind": row.kind, "amount": int(row.get("amount", row.get("min", 0))), "count": int(row.get("count", 1)), "rarity": LotteryTable.rarity_of(row.get("rarity", ""))}
	return short_text(fake)


## A prize on a panel: "RUB 7,500", "15 DRIP", "ITEM", "2 SPINS", "SKIN".
static func short_text(prize: Dictionary) -> String:
	match str(prize.get("kind", "")):
		"roubles":
			return UiFormat.money(int(prize.get("amount", 0)))
		"drip":
			return "%s DRIP" % UiFormat.thousands(int(prize.get("amount", 0)))
		"item":
			return "ITEM"
		"spin":
			var spins := int(prize.get("count", 1))
			return "%d SPIN%s" % [spins, "" if spins == 1 else "S"]
		"skin":
			return "SKIN"
	return ""


## A card's prize in words: "RUB 7,500", "15 Drip", "Gold chain", "2 free spins", "Rare skin: Ash Camo
## (Field-Tested)", "No win".
static func prize_text(prize: Dictionary) -> String:
	match str(prize.get("kind", "")):
		"roubles":
			return UiFormat.money(int(prize.amount))
		"drip":
			return UiFormat.drip(int(prize.amount))
		"item":
			var data := ItemDB.get_item(str(prize.get("item", ""))) if ItemDB.has_item(str(prize.get("item", ""))) else null
			return (data.display_name if data else "?") + (" ×%d" % int(prize.count) if int(prize.get("count", 1)) > 1 else "")
		"spin":
			var spins := int(prize.get("count", 1))
			return "%d free spin%s" % [spins, "" if spins == 1 else "s"]
		"skin":
			var skin := SkinTable.find(str(prize.get("skin", "")))
			return "%s skin: %s (%s)" % [Palette.RARITY_NAMES[int(prize.get("rarity", 0))], str(skin.get("name", "?")), SkinTable.wear_name(float(prize.get("wear", 0.0)))]
	return "No win"


# --- Paying -------------------------------------------------------------------------------------

## Pays `card`'s prize (once: a paid card pays nothing more) and saves. Returns what happened: {"text" (the
## prize line), "owed" (prize items waiting for room), "duplicate" and "drip" (a skin you had)}; {} if
## there was nothing to pay.
static func pay(card: Dictionary) -> Dictionary:
	if card.is_empty() or card.get("paid", false):
		return {}
	var prize: Dictionary = card.prize
	var result := {"owed": 0, "duplicate": false, "drip": 0}
	var worth := 0
	match str(prize.kind):
		"roubles":
			GameState.roubles += int(prize.amount)
			Stats.earned(int(prize.amount))
			worth = int(prize.amount)
		"drip":
			GameState.drip += int(prize.amount)
		"item":
			for piece in prize_pieces(str(prize.get("item", "")), int(prize.get("count", 1))):
				worth += Selling.item_value(piece)
				if not GameState.stash.add(piece):
					GameState.operations.get_or_add("owed", []).append(piece.to_dict())
					result.owed = int(result.owed) + 1
		"spin":
			Cosmetics.bank_spins(int(prize.get("count", 1)))
		"skin":
			var skin := {"skin": str(prize.get("skin", "")), "rarity": int(prize.get("rarity", 0)), "wear": float(prize.get("wear", 0.0))}
			if SkinTable.has(skin.skin):
				Cosmetics.grant(skin)
				result.duplicate = skin.duplicate
				result.drip = int(skin.drip)
	Stats.best("best_ticket_win", worth)
	card.paid = true
	result.text = result_text(card, result)
	card.result = result
	SaveManager.save_game()
	return result


## A prize item as stacks no bigger than its max stack, never found in raid (FoundInRaid.Source.LOTTERY).
static func prize_pieces(id: String, count: int) -> Array[ItemInstance]:
	var result: Array[ItemInstance] = []
	var first := FoundInRaid.make(id, count, FoundInRaid.Source.LOTTERY)
	if first == null:
		return result
	if first.data.max_stack <= 1:
		first.count = 1
		result.append(first)
		for i in count - 1:
			result.append(FoundInRaid.make(id, 1, FoundInRaid.Source.LOTTERY))
		return result
	result.append(first)
	result.append_array(first.split_excess())
	return result


## The prize line once paid: "You win RUB 7,500!", "You win Bitcoin (no room in the stash: it waits for
## room)", "You win a Rare skin: ... (a duplicate: +40 Drip)", "No win this time".
static func result_text(card: Dictionary, result: Dictionary) -> String:
	var prize: Dictionary = card.prize
	if str(prize.kind) == "nothing":
		return "No win this time. Better luck on the next one."
	var text := "You win %s!" % prize_text(prize)
	if int(result.get("owed", 0)) > 0:
		text += "  No room in the stash: it waits for room and arrives once there is."
	elif str(prize.kind) == "item":
		text += "  In your stash (not found in raid)."
	elif str(prize.kind) == "spin":
		text += "  Banked on the slot machine (%d waiting)." % Cosmetics.banked_spins()
	elif str(prize.kind) == "skin":
		text += ("  A duplicate: +%s back." % UiFormat.drip(int(result.drip))) if result.get("duplicate", false) else "  In your skins collection."
	return text


## Pays the open card if there is one (on loading the game, before scratching another, and when the
## scratch screen goes away unpaid). True if it paid one.
static func settle() -> bool:
	var card := open_card()
	if card.is_empty():
		return false
	pay(card)
	return true


# --- Text ---------------------------------------------------------------------------------------

## The ticket lines for the tooltip and the examine panel: [[label, text]]: the tier and that it's
## unscratched, what it sells for and to whom, and what to do with it.
static func item_lines(item: ItemInstance) -> Array:
	var lines := []
	var grid := LotteryTable.panels(item.data.id)
	lines.append(["Ticket", "%s tier  ·  Unscratched  ·  %d panels" % [Palette.RARITY_NAMES[item.data.rarity], grid.x * grid.y]])
	var trader := Selling.best_trader(item)
	if trader != "":
		var one := ItemInstance.create(item.data.id) if item.count > 1 else item
		lines.append(["Sells for", "%s%s at %s" % [UiFormat.money(Selling.price(trader, one), Selling.currency(trader)), " each" if item.count > 1 else "",
			TraderTable.display_name(trader)]])
	lines.append(["Prize", "Scratch it outside a raid to win a prize"])
	return lines


# --- Rolls --------------------------------------------------------------------------------------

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


static func _shuffle(rng: RandomNumberGenerator, list: Array) -> void:
	for i in range(list.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var swap: Variant = list[i]
		list[i] = list[j]
		list[j] = swap
