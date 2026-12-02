extends MenuScreen
## TRADERS screen (DESIGN.md §10, §11, §16.2): every trader (TraderTable) with your loyalty level, and
## for the one picked their role, personality, a greeting (one of three, picked each visit), loyalty,
## reputation, money spent and what the next level needs, when they restock (counting down; a restock
## while the screen is open redraws it, whatever noticed it first), and tabs to BUY (roubles or
## dollars: only what your loyalty level reaches, with a line saying how many more items each level
## above adds; limited offers say how many are left, SOLD OUT with the restock countdown at 0; at The
## Broker an EXCHANGE to buy and sell dollars; at Mole his worn gear; Mole's loyalty is your Scav karma:
## karma_lines()), SELL (Selling: what this trader
## buys of your stash, pockets, rig and backpack, each with its price and SELL, checkboxes and SELL
## SELECTED, a name filter, the WANTED strip of the items they pay extra for this restock; insured gear
## says so; selling valuables or insured gear asks first if the setting says so), BARTER (items for
## items: what each barter asks for counted from the stash with a check or a cross, its rewards, how many
## trades are left this restock, the quest a locked one waits for, FIND to see the stash with those
## items lit up in a panel that takes the trader list's place, and TRADE; only what your loyalty level
## reaches, with a line on what the levels above add), do their TASKS (accept, hand over, turn in),
## compare AMMO (every round of the gun in hand, or
## of any caliber: AmmoChart), at Stitch, UPGRADE gear (GearUpgradeRow) and, at the insurers (Bulat and
## Doc Vera: Insurance), INSURE the gear you'd take into a raid. A trader who isn't unlocked yet (The
## Broker, after Auntie Zoya's introduction) gives his locked line instead of a greeting, says how to
## unlock him and shows no tabs. Everything you get goes to the stash and is never found in raid.
## Requirements marked with the found-in-raid checkmark only take items that have it (Trading,
## QuestLog). Each deal saves the game and redraws the tabs, keeping the open tab and the keyboard or
## pad focus (or giving it to the tab bar); the SELL tab, which lists everything you own, is drawn only
## when shown, and a sale updates it in place and leaves the other tabs to be drawn when next shown.
## Right-click an item (long-press on touch: TouchGestures) to examine it. FLEA MARKET in the header
## opens the flea market over this screen (locked with "Level 15" before then: FleaMarket).

const FLEA_SCENE := preload("res://ui/flea_screen.tscn")

## Item cells in offer rows: pixels per grid cell, and the most room one may take.
const OFFER_CELL := 30.0
const OFFER_MAX := Vector2(150, 64)
## Barter reward cells: pixels per grid cell, and the most room one may take.
const REWARD_CELL := 44.0
const REWARD_MAX := Vector2(132, 44)

var _buttons: Array[Button] = []
var _traders: Array[Dictionary] = []
var _trader: Dictionary = {}
## The greeting each trader gave this visit, by id.
var _greetings := {}
## The caliber the AMMO tab compares ("" = the gun in hand's).
var _ammo_caliber := ""
## The SELL tab's ticked items (kept while you trade with one trader) and name filter, its item rows
## (each with the item as its "item" meta) and its SELL SELECTED button.
var _sell_picked: Array[ItemInstance] = []
var _sell_filter := ""
var _sell_rows: Array[Control] = []
var _sell_selected: Button
## Tabs to draw when they're next shown (_draw_stale()), by title.
var _stale: Array[String] = []
## True while _refresh() puts the tabs back (tab_changed draws nothing meanwhile).
var _refreshing := false
## The picked trader's restock number the tabs were drawn at (_tick() redraws when it moves on).
var _shown_restock := 0
## Dollars the EXCHANGE changes.
var _exchange_amount := 100
## Labels counting down to the restock: [Label, text with "{clock}" in it].
var _countdowns: Array = []
var _examine: ItemExaminePanel
## Asks before selling valuables and insured gear (Selling.needs_confirm()); runs `_on_confirm` when you
## say yes.
var _confirm: ConfirmationDialog
var _on_confirm := Callable()
## The FIND panel (quick find): the stash with what one barter asks for lit up and the rest dimmed, in
## the trader list's place while it's open; the barter it shows, and the lit item NEXT goes to.
var _find_panel: PanelContainer
var _find_grid: StashGrid
var _find_barter: Dictionary = {}
var _find_index := 0


func _ready() -> void:
	%BackButton.pressed.connect(close)
	var quests := Button.new()
	quests.name = "QuestsButton"
	quests.text = "QUESTS"
	quests.custom_minimum_size = Vector2(160, 48)
	quests.tooltip_text = "The quest log: every trader's quests, their chains and progress"
	%BackButton.add_sibling(quests)
	%BackButton.get_parent().move_child(quests, %BackButton.get_index())
	quests.pressed.connect(_open_quests)
	%FleaButton.disabled = not FleaMarket.is_unlocked()
	%FleaButton.text = "FLEA MARKET" if FleaMarket.is_unlocked() else "FLEA MARKET  ·  %s" % FleaMarket.lock_text()
	%FleaButton.tooltip_text = FleaMarket.lock_reason()
	%FleaButton.pressed.connect(_open_flea)
	_traders = TraderTable.all()
	var group := ButtonGroup.new()
	for trader: Dictionary in _traders:
		var button := Button.new()
		button.toggle_mode = true
		button.button_group = group
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.custom_minimum_size.y = 56
		button.name = "Trader_" + str(trader.id)
		Trading.update_loyalty(trader.id)
		button.text = _button_text(trader)
		button.pressed.connect(_show.bind(trader))
		button.focus_entered.connect(_show.bind(trader))
		%TraderList.add_child(button)
		_buttons.append(button)
	_buttons[0].grab_focus.call_deferred()
	_examine = ItemExaminePanel.new()
	_examine.name = "ItemExaminePanel"
	_examine.can_set_hotkey = false
	add_child(_examine)
	var gestures := TouchGestures.new()
	gestures.name = "TouchGestures"
	add_child(gestures)
	_confirm = ConfirmationDialog.new()
	_confirm.name = "SellConfirm"
	_confirm.title = "Sell this?"
	_confirm.ok_button_text = "SELL"
	_confirm.dialog_autowrap = true
	_confirm.min_size = Vector2i(560, 0)
	_confirm.confirmed.connect(func() -> void:
		if _on_confirm.is_valid():
			_on_confirm.call())
	add_child(_confirm)
	var clock := Timer.new()
	clock.name = "RestockClock"
	clock.timeout.connect(_tick)
	clock.autostart = true
	add_child(clock)
	%Tabs.tab_changed.connect(_on_tab_changed)
	_build_find_panel()
	_show(_traders[0])


## Another tab: draws it if it's stale (_draw_stale()) and closes FIND, which belongs to BARTER.
func _on_tab_changed(_tab: int) -> void:
	_draw_stale()
	var shown := %Tabs.get_current_tab_control() as Control
	if not _refreshing and _find_panel.visible and (shown == null or String(shown.name) != "BARTER"):
		_close_find()


## Opens the FLEA MARKET over this screen; closing it comes back here, the tabs drawn again (the stash
## and your money may have changed).
func _open_flea() -> void:
	var screen := FLEA_SCENE.instantiate()
	$Margin.hide()
	screen.closed.connect(func() -> void:
		$Margin.show()
		_refresh()
		%FleaButton.grab_focus())
	add_child(screen)


func _on_cancel() -> void:
	if _examine.visible:
		_examine.close()
	elif _find_panel.visible:
		_close_find()
	else:
		close()


func _show(trader: Dictionary) -> void:
	if trader == _trader:
		return
	_trader = trader
	_sell_picked.clear()  # Prices differ from trader to trader.
	if _find_panel.visible:
		_close_find()
	for button_index in _buttons.size():  # Focus moving (keys, a pad) picks a trader too, not just a click.
		_buttons[button_index].set_pressed_no_signal(button_index == _traders.find(trader))
	_refresh()


## "Bulat   ·   LL2", or "The Broker   ·   LOCKED".
func _button_text(trader: Dictionary) -> String:
	if not TraderTable.is_unlocked(trader.id):
		return "%s   ·   LOCKED" % trader.name
	return "%s   ·   LL%d" % [trader.name, int(GameState.trader_loyalty[trader.id].level)]


## Redraws the selected trader: info, greeting, loyalty, money and the tabs, keeping the open tab and
## the focus (_focus_trail()). SELL is drawn when it's shown (_draw_stale()): it lists everything you
## own, the slow part with a full stash.
func _refresh() -> void:
	var trail := _focus_trail()
	var trader := _trader
	var tab: int = %Tabs.current_tab
	_refreshing = true
	for child in %Tabs.get_children():
		%Tabs.remove_child(child)
		child.queue_free()
	_stale.clear()
	%TraderName.text = trader.name.to_upper()
	if not TraderTable.is_unlocked(trader.id):
		var line := TraderTable.locked_greeting(trader.id)  # Not a greeting: he doesn't know you yet.
		%Greeting.text = "“%s”" % line if line != "" else ""
	else:
		if not _greetings.has(trader.id):
			_greetings[trader.id] = TraderTable.greeting(trader.id)
		%Greeting.text = "“%s”" % _greetings[trader.id]
	%TraderInfo.text = "%s: %s\nCurrency: %s  ·  %s\n%s" % [trader.role, trader.specialty, TraderTable.currency_name(trader.id),
		trader.unique, trader.personality]
	_countdowns.clear()
	if not TraderTable.is_unlocked(trader.id):
		_refreshing = false
		_update_header()
		%Loyalty.text = "Locked. " + TraderTable.lock_text(trader.id)
		%Tabs.hide()
		%Restock.hide()
		return
	%Tabs.show()
	%Restock.show()
	Trading.update_loyalty(trader.id)
	_shown_restock = TraderStock.restock_number(trader.id)
	_countdowns.append([%Restock, "Restock in {clock}  ·  %s" % ("new worn gear, new wanted items" if trader.id == TraderStock.used_trader()
		else "limited stock refills, new wanted items")])
	_build_buy(trader)
	_add_tab("SELL")
	_stale.append("SELL")
	_build_barters(trader)
	_build_tasks(trader)
	_build_ammo()
	if trader.id in GearUpgrades.sources():
		_build_upgrades(trader)
	if Insurance.insurers().any(func(each: Dictionary) -> bool: return each.id == trader.id):
		_build_insurance(trader)
	%Tabs.current_tab = clampi(tab, 0, %Tabs.get_tab_count() - 1)
	_refreshing = false
	_update_header()
	_draw_stale()
	_update_countdowns()
	_restore_focus(trail)
	if _find_panel.visible:
		_fill_find()


## The money, every trader's button (their loyalty level) and the picked trader's loyalty lines.
func _update_header() -> void:
	%Money.text = "%s      %s" % [UiFormat.money(GameState.roubles), UiFormat.money(GameState.dollars, "USD")]
	for button_index in _buttons.size():
		_buttons[button_index].text = _button_text(_traders[button_index])
	if TraderTable.is_unlocked(_trader.id):
		%Loyalty.text = "\n".join(_loyalty_lines(_trader))


## Draws the open tab if it's waiting to be drawn when shown (SELL after a refresh, any tab after a sale).
func _draw_stale() -> void:
	if _refreshing or not %Tabs.visible or %Tabs.get_current_tab_control() == null:
		return
	var title := String(%Tabs.get_current_tab_control().name)
	if not title in _stale:
		return
	_stale.erase(title)
	match title:
		"BUY":
			_build_buy(_trader)
		"SELL":
			_build_sell(_trader)
		"BARTER":
			_build_barters(_trader)
		"TASKS":
			_build_tasks(_trader)
		"AMMO":
			_build_ammo()
		"UPGRADES":
			_build_upgrades(_trader)
		"INSURE":
			_build_insurance(_trader)
	_update_countdowns()


## Where the keyboard or pad focus is in the tabs (the tab bar too), as child indexes down from %Tabs
## ([] if it isn't there), so _restore_focus() finds the same place after the tabs are drawn again.
func _focus_trail() -> Array[int]:
	var trail: Array[int] = []
	var focused := get_viewport().gui_get_focus_owner()
	if focused == null or not %Tabs.is_ancestor_of(focused):
		return trail
	var node: Node = focused
	while node != %Tabs:
		trail.push_front(node.get_index(true))
		node = node.get_parent()
	return trail


## Gives the focus back to the control at `trail` (_focus_trail()), or to the tab bar if it's gone.
func _restore_focus(trail: Array[int]) -> void:
	if trail.is_empty():
		return
	var node: Node = %Tabs
	for index in trail:
		node = node.get_child(index, true) if node and index < node.get_child_count(true) else null
	var control := node as Control
	if control and control.is_visible_in_tree() and control.focus_mode != Control.FOCUS_NONE:
		control.grab_focus()
	else:
		(%Tabs as TabContainer).get_tab_bar().grab_focus()


## Every second: a restock redraws the trader (stock refilled, new wanted items), also one that came
## due while something else looked at the stock first (a hover, a tick box); otherwise the countdowns
## tick.
func _tick() -> void:
	if _trader.is_empty() or not TraderTable.is_unlocked(_trader.id):
		return
	if TraderStock.restock_number(_trader.id) != _shown_restock:
		%Status.text = "%s restocked." % _trader.name
		_refresh()
		return
	_update_countdowns()


func _update_countdowns() -> void:
	_countdowns = _countdowns.filter(func(entry: Array) -> bool: return is_instance_valid(entry[0]) and not (entry[0] as Node).is_queued_for_deletion())
	if _trader.is_empty() or not TraderTable.is_unlocked(_trader.id):
		return
	var clock := TraderStock.countdown_text(_trader.id)
	for entry: Array in _countdowns:
		(entry[0] as Label).text = str(entry[1]).replace("{clock}", clock)


## "Loyalty level 2  ·  reputation 0.27 (0.05 from barters)  ·  spent RUB 812,000", then what the next
## level needs. Mole's loyalty is your Scav karma (karma_lines()).
func _loyalty_lines(trader: Dictionary) -> Array[String]:
	if TraderTable.follows_karma(trader.id):
		return karma_lines(trader.id)
	var loyalty: Dictionary = GameState.trader_loyalty[trader.id]
	var bartered := Trading.barter_reputation(trader.id)
	var lines: Array[String] = ["Loyalty level %d  ·  reputation %.2f%s  ·  spent %s" % [loyalty.level, loyalty.reputation,
		" (%.2f from barters)" % bartered if bartered > 0.0 else "", UiFormat.money(loyalty.spent)]]
	var next: int = loyalty.level + 1
	var need := Progression.loyalty_needs(next)
	if TraderTable.max_loyalty(trader.id) <= 1:
		lines.append("%s's loyalty stays at level 1 for now." % trader.name)
	elif next > TraderTable.max_loyalty(trader.id) or need.is_empty():
		lines.append("Highest loyalty level reached.")
	else:
		lines.append("Next level (LL%d) needs: player level %d, reputation %.2f, %s spent with %s%s. Barters add %.2f reputation each, up to %.2f." % [
			next, need.player_level, need.reputation, UiFormat.money(need.spent), trader.name,
			" (a dollar counts as %s)" % UiFormat.money(roundi(Progression.dollar_rate())) if trader.currency == "USD" else "",
			Progression.barter_reputation(), Progression.barter_reputation_cap()])
	var prices := Trading.discount_text(trader.id)
	if prices != "":
		lines.append(prices + ".")
	return lines


## A karma trader's loyalty lines (Mole: ScavRuns): "Loyalty level 2  ·  your Scav karma +1.6 (−6 to +6)
## ·  spent RUB 40,000", what the next level needs and how karma moves, and below 0 that he pays less and
## charges more.
static func karma_lines(trader_id: String) -> Array[String]:
	var loyalty: Dictionary = GameState.trader_loyalty[trader_id]
	var karma := ScavRuns.karma()
	var bounds := ScavRuns.karma_range()
	var name := TraderTable.display_name(trader_id)
	var lines: Array[String] = ["Loyalty level %d  ·  your Scav karma %s (%s to %s)  ·  spent %s" % [loyalty.level, ScavRuns.number_text(karma, true),
		ScavRuns.number_text(bounds.x, true), ScavRuns.number_text(bounds.y, true), UiFormat.money(loyalty.spent)]]
	var levels := TraderTable.karma_levels(trader_id)
	var next := int(loyalty.level) + 1
	if next > TraderTable.max_loyalty(trader_id) or next - 2 >= levels.size():
		lines.append("Highest loyalty level reached.")
	else:
		lines.append("Next level (LL%d) at Scav karma %s." % [next, ScavRuns.number_text(float(levels[next - 2]), true)])
	lines.append("As a Scav: a friendly Scav killed %s (a boss %s), a PMC killed %s, an extract %s, %s more with a Scav beside you." % [
		ScavRuns.number_text(ScavRuns.change_for("friendly_kill"), true), ScavRuns.number_text(ScavRuns.change_for("boss_kill"), true),
		ScavRuns.number_text(ScavRuns.change_for("pmc_kill"), true), ScavRuns.number_text(ScavRuns.change_for("extract"), true),
		ScavRuns.number_text(ScavRuns.change_for("extract_with_others"), true)])
	if karma < 0.0:
		lines.append("Below 0 %s pays less (%d%% of an item's worth now) and his gear is dearer and more worn." % [name, roundi(Selling.rate(trader_id) * 100.0)])
	return lines


## The BUY tab: what your loyalty level reaches (Trading.shown_offers(): the fence's worn gear too),
## with how many a limited offer has left or SOLD OUT and the restock countdown, then a line on what the
## levels above add; at The Broker the EXCHANGE first.
func _build_buy(trader: Dictionary) -> void:
	var rows := _add_tab("BUY")
	if trader.has("notice"):
		rows.add_child(_note(str(trader.notice)))
	if trader.id == Trading.exchange_trader():
		rows.add_child(_exchange_box())
		rows.add_child(HSeparator.new())
	var shown := Trading.shown_offers(trader.id)
	for offer: Dictionary in shown:
		var item := Trading.offer_item(offer)
		if item == null:
			continue
		var row := HBoxContainer.new()
		row.name = "Offer_" + str(offer.get("id", offer.item))
		row.add_theme_constant_override("separation", 14)
		row.add_child(_cell(item))
		var name := Label.new()
		name.name = "OfferText"
		var level := Trading.offer_level(offer)
		var details: Array[String] = [Trading.price_text(trader.id, offer)]
		if level > 1:
			details.append("LL%d" % level)
		if item.has_durability() and offer.get("used", false):
			details.append("worn: durability %d / %d" % [roundi(item.durability), roundi(item.max_durability)])
		var left := TraderStock.left(trader.id, offer)
		if left > 0:
			details.append("%d left" % left)
		var heading := "%s%s" % [item.title(), "  ×%d" % item.count if item.count > 1 else ""]
		name.text = "%s\n%s" % [heading, "   ·   ".join(details)]
		if left == 0:
			details.append("SOLD OUT  ·  restock in {clock}")
			name.theme_type_variation = &"DimLabel"
			_countdowns.append([name, "%s\n%s" % [heading, "   ·   ".join(details)]])
		Palette.paint_item(name, item, left == 0)
		name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(name)
		row.add_child(_action_button("BUY", Trading.buy_block_reason(offer, trader.id), func() -> String: return Trading.buy(trader.id, offer)))
		rows.add_child(row)
		rows.add_child(HSeparator.new())
	var hidden := Trading.hidden_text(trader.id)
	if hidden != "":
		var more := _note(hidden + " (raise your loyalty level to see them)")
		more.name = "HiddenOffers"
		rows.add_child(more)
	elif shown.is_empty() and not trader.has("notice"):
		rows.add_child(_note("Nothing for sale."))


## The EXCHANGE (The Broker): buy dollars dearer than you sell them; an amount and a button each way.
func _exchange_box() -> Control:
	var box := VBoxContainer.new()
	box.name = "Exchange"
	box.add_theme_constant_override("separation", 8)
	var title := Label.new()
	title.theme_type_variation = &"AccentLabel"
	title.text = "EXCHANGE  ·  a dollar costs %s, and fetches %s" % [UiFormat.money(Trading.exchange_roubles(1, true)), UiFormat.money(Trading.exchange_roubles(1, false))]
	box.add_child(title)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 12)
	var amount := SpinBox.new()
	amount.name = "ExchangeAmount"
	amount.min_value = 1
	amount.max_value = 1000000
	amount.step = 1
	amount.prefix = "$"
	amount.value = _exchange_amount
	amount.custom_minimum_size.x = 170
	line.add_child(amount)
	var buy := Button.new()
	buy.name = "BuyDollars"
	var sell := Button.new()
	sell.name = "SellDollars"
	for button in [buy, sell]:
		button.custom_minimum_size = Vector2(240, 44)
		line.add_child(button)
	var update := func() -> void:
		buy.text = "BUY %s  ·  %s" % [UiFormat.money(_exchange_amount, "USD"), UiFormat.money(Trading.exchange_roubles(_exchange_amount, true))]
		sell.text = "SELL %s  ·  %s" % [UiFormat.money(_exchange_amount, "USD"), UiFormat.money(Trading.exchange_roubles(_exchange_amount, false))]
		buy.tooltip_text = Trading.exchange_block_reason(_exchange_amount, true)
		sell.tooltip_text = Trading.exchange_block_reason(_exchange_amount, false)
		buy.disabled = buy.tooltip_text != ""
		sell.disabled = sell.tooltip_text != ""
	update.call()
	amount.value_changed.connect(func(value: float) -> void:
		_exchange_amount = roundi(value)
		update.call())
	for pair in [[buy, true], [sell, false]]:
		var buying: bool = pair[1]
		(pair[0] as Button).pressed.connect(func() -> void:
			var result := Trading.buy_dollars(_exchange_amount) if buying else Trading.sell_dollars(_exchange_amount)
			if result == "":
				SaveManager.save_game()
			%Status.text = result if result != "" else ("Bought %s." if buying else "Sold %s.") % UiFormat.money(_exchange_amount, "USD")
			_refresh.call_deferred())
	box.add_child(line)
	box.add_child(_note("Changing money doesn't count toward the money spent with %s; the dollars count when you spend them with him." % TraderTable.display_name(Trading.exchange_trader())))
	return box


## The SELL tab: a note on what this trader pays, the WANTED strip, a name filter and SELL SELECTED,
## then everything of yours they buy (Selling.sellable_items(): the stash, pockets, rig and backpack),
## each with a tick box, where it is, its price and SELL. _update_sell() fills in the prices and states,
## then and after each sale.
func _build_sell(trader: Dictionary) -> void:
	var rows := _add_tab("SELL")
	var note := _note("")
	note.name = "SellNote"
	rows.add_child(note)
	var wanted := VBoxContainer.new()
	wanted.name = "Wanted"
	wanted.add_theme_constant_override("separation", 10)
	rows.add_child(wanted)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 12)
	var filter := LineEdit.new()
	filter.name = "SellFilter"
	filter.placeholder_text = "Filter by name"
	filter.text = _sell_filter
	filter.clear_button_enabled = true
	filter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	filter.text_changed.connect(func(text: String) -> void:
		_sell_filter = text
		_apply_sell_filter())
	top.add_child(filter)
	_sell_selected = Button.new()
	_sell_selected.name = "SellSelected"
	_sell_selected.custom_minimum_size = Vector2(300, 44)
	_sell_selected.pressed.connect(func() -> void: _sell(trader, _sell_picked.duplicate()))
	top.add_child(_sell_selected)
	rows.add_child(top)
	_sell_rows.clear()
	for entry: Dictionary in Selling.sellable_items():
		var item: ItemInstance = entry.item
		if not Selling.buys(trader.id, item.data):
			continue
		var row := HBoxContainer.new()
		row.name = "Sell_%d" % _sell_rows.size()
		row.add_theme_constant_override("separation", 14)
		row.set_meta("item", item)
		row.set_meta("where", entry.where)
		var pick := CheckBox.new()
		pick.name = "Pick"
		pick.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		pick.toggled.connect(func(on: bool) -> void:
			if on and not item in _sell_picked:
				_sell_picked.append(item)
			elif not on:
				_sell_picked.erase(item)
			_update_picked(trader))
		row.add_child(pick)
		row.add_child(_cell(item))
		var label := Label.new()
		label.name = "SellText"
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(label)
		var sell_one := Button.new()
		sell_one.name = "SellButton"
		sell_one.text = "SELL"
		sell_one.custom_minimum_size = Vector2(150, 44)
		sell_one.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		sell_one.pressed.connect(func() -> void: _sell(trader, [item]))
		row.add_child(sell_one)
		rows.add_child(row)
		_sell_rows.append(row)
	var nothing := _note("You have nothing %s buys in your stash, pockets, rig or backpack." % trader.name)
	nothing.name = "NothingToSell"
	rows.add_child(nothing)
	_update_sell(trader)


## Brings the SELL tab up to date without drawing it again (the end of _build_sell(), and after each
## sale, which with a full stash would take a moment): rows of what's gone are dropped, the rest get
## their price, Wanted bonus, "insured" and whether they can be sold now (a container just emptied
## can); the note, the WANTED strip and SELL SELECTED follow. If the focus was on a row that went, the
## next row takes it.
func _update_sell(trader: Dictionary) -> void:
	var rows := %Tabs.get_node_or_null("SELL/Rows") as VBoxContainer
	if rows == null:
		return
	var currency := Selling.currency(trader.id)
	var bonus := roundi((TraderStock.wanted_multiplier() - 1.0) * 100.0)
	(rows.get_node("SellNote") as Label).text = "%s pays %d%% of what an item is worth at your loyalty level%s, in %s; sales count toward the money spent with %s." % [
		trader.name, roundi(Selling.rate(trader.id) * 100.0), " (more for some kinds of item)" if _has_multipliers(trader.id) else "",
		TraderTable.currency_name(trader.id).to_lower(), trader.name]
	_fill_wanted(rows.get_node("Wanted"), trader)
	var focused := get_viewport().gui_get_focus_owner()
	var refocus := -1
	var kept: Array[Control] = []
	var reasons := {}
	for row in _sell_rows:
		var item: ItemInstance = row.get_meta("item")
		if Selling.locate(item).is_empty():  # Sold.
			if focused and row.is_ancestor_of(focused):
				refocus = kept.size()
			rows.remove_child(row)
			row.queue_free()
			continue
		kept.append(row)
		var reason := Selling.sell_block_reason(trader.id, item)
		reasons[item] = reason
		var notes: Array[String] = [str(row.get_meta("where")), UiFormat.money(Selling.price(trader.id, item), currency)]
		var wanted_units := mini(item.count, TraderStock.wanted_left(trader.id, item.data.id))
		if wanted_units > 0:
			notes.append("WANTED +%d%%%s" % [bonus, " on %d" % wanted_units if wanted_units < item.count else ""])
		if item.insured:
			notes.append("insured: the insurance goes with it")
		var label := row.get_node("SellText") as Label
		label.text = "%s%s\n%s" % [item.title(), "  ×%d" % item.count if item.count > 1 else "", "   ·   ".join(notes)]
		label.theme_type_variation = &"DimLabel" if reason != "" else &""
		Palette.paint_item(label, item, reason != "")
		var sell_one := row.get_node("SellButton") as Button
		sell_one.disabled = reason != ""
		sell_one.tooltip_text = reason
	_sell_rows = kept
	_sell_picked = _sell_picked.filter(func(item: ItemInstance) -> bool: return reasons.get(item, "x") == "")
	for row in kept:
		var pick := row.get_node("Pick") as CheckBox
		var item: ItemInstance = row.get_meta("item")
		pick.disabled = reasons[item] != ""
		pick.tooltip_text = reasons[item]
		pick.set_pressed_no_signal(item in _sell_picked)
	(rows.get_node("NothingToSell") as Control).visible = kept.is_empty()
	_update_picked(trader)
	_apply_sell_filter()
	if refocus >= 0:
		var next := kept[mini(refocus, kept.size() - 1)] if not kept.is_empty() else null
		if next:
			var button := next.get_node("SellButton") as Button
			(next.get_node("Pick") as Control if button.disabled else button).grab_focus()
		else:
			(%Tabs as TabContainer).get_tab_bar().grab_focus()


## The WANTED strip in `box`: what `trader` pays extra for until the restock, each with its price and
## how many more they take (hidden if they want nothing).
func _fill_wanted(box: Control, trader: Dictionary) -> void:
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()
	var wanted := TraderStock.wanted(trader.id)
	box.visible = not wanted.is_empty()
	if wanted.is_empty():
		return
	var title := Label.new()
	title.theme_type_variation = &"AccentLabel"
	title.text = "WANTED until the restock: +%d%%, up to %d of each" % [roundi((TraderStock.wanted_multiplier() - 1.0) * 100.0),
		int(TraderStock.wanted_rules().get("per_item", 0))]
	box.add_child(title)
	var strip := HFlowContainer.new()
	strip.name = "WantedStrip"
	strip.add_theme_constant_override("h_separation", 28)
	strip.add_theme_constant_override("v_separation", 8)
	for id in wanted:
		var sample := ItemInstance.create(id)
		if sample == null:
			continue
		var cell := HBoxContainer.new()
		cell.name = "Wanted_" + id
		cell.add_theme_constant_override("separation", 10)
		cell.add_child(_cell(sample))
		var label := Label.new()
		var more := TraderStock.wanted_left(trader.id, id)
		label.text = "%s\n%s  ·  %s" % [sample.data.display_name, UiFormat.money(Selling.price(trader.id, sample), Selling.currency(trader.id)),
			"%d more" % more if more > 0 else "no more this restock"]
		Palette.paint_item(label, sample)
		label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		cell.add_child(label)
		strip.add_child(cell)
	box.add_child(strip)
	box.add_child(HSeparator.new())


## SELL SELECTED's text and state for what's ticked.
func _update_picked(trader: Dictionary) -> void:
	if not is_instance_valid(_sell_selected):
		return
	_sell_selected.text = "SELL SELECTED (%d)  ·  %s" % [_sell_picked.size(), UiFormat.money(Selling.total(trader.id, _sell_picked), Selling.currency(trader.id))]
	_sell_selected.disabled = _sell_picked.is_empty()
	_sell_selected.tooltip_text = "Tick items below to sell them together" if _sell_picked.is_empty() else ""


## Shows only the SELL rows whose item's name has the filter text in it.
func _apply_sell_filter() -> void:
	var wanted_text := _sell_filter.strip_edges().to_lower()
	for row in _sell_rows:
		row.visible = wanted_text == "" or wanted_text in (row.get_meta("item") as ItemInstance).data.display_name.to_lower()


## True if `trader_id` pays more or less than their rate for some items.
func _has_multipliers(trader_id: String) -> bool:
	return Selling.rules(trader_id).get("buys", []).any(func(entry: Dictionary) -> bool: return not is_equal_approx(float(entry.get("multiplier", 1.0)), 1.0))


## Sells `items` to `trader`, asking first when they include valuables or insured gear and the setting
## says so.
func _sell(trader: Dictionary, items: Array) -> void:
	if items.is_empty():
		return
	var go := func() -> void:
		var paid := Selling.total(trader.id, items)
		var result := Selling.sell(trader.id, items)
		if result == "":
			SaveManager.save_game()
			_sell_picked.clear()
		%Status.text = result if result != "" else "Sold %d item%s to %s for %s." % [items.size(), "" if items.size() == 1 else "s", trader.name,
			UiFormat.money(paid, Selling.currency(trader.id))]
		_after_sale.call_deferred(trader)
	if Selling.needs_confirm(items):
		_on_confirm = go
		_confirm.dialog_text = Selling.confirm_text(trader.id, items)
		_confirm.popup_centered()
	else:
		go.call()


## After a sale: the money, loyalty and SELL tab brought up to date in place (_update_sell()), and the
## FIND panel if it's open (what it counts and lights may be gone); the other tabs are drawn again when
## next shown (what you can afford now, a new loyalty level's offers).
func _after_sale(trader: Dictionary) -> void:
	if trader != _trader or not TraderTable.is_unlocked(trader.id):
		return
	_update_header()
	if not "SELL" in _stale:
		_update_sell(trader)
	if _find_panel.visible:
		_fill_find()
	for index in %Tabs.get_tab_count():
		var title := String(%Tabs.get_tab_control(index).name)
		if title != "SELL" and not title in _stale:
			_stale.append(title)


## The BARTER tab: the barters your loyalty level reaches (Trading.shown_barters()), each a row from
## _barter_row(), then a line on what the levels above add.
func _build_barters(trader: Dictionary) -> void:
	var rows := _add_tab("BARTER")
	if trader.has("notice"):
		rows.add_child(_note(str(trader.notice)))
	var shown := Trading.shown_barters(trader.id)
	for barter in shown:
		rows.add_child(_barter_row(trader, barter))
		rows.add_child(HSeparator.new())
	var hidden := Trading.hidden_barter_text(trader.id)
	if hidden != "":
		var more := _note(hidden + " (raise your loyalty level to see them)")
		more.name = "HiddenBarters"
		rows.add_child(more)
	elif shown.is_empty() and not trader.has("notice"):
		rows.add_child(_note("No barters."))


## One barter: what it asks for (RequirementRow: counted from the stash, a check or a cross each), an
## arrow, what it gives (a cell each with its count and rarity colour, its name and rarity), then its
## loyalty level, how many trades are left this restock (SOLD OUT with the restock countdown at 0) or
## "Unlocks after <quest>", FIND (_open_find()) and TRADE (disabled with the reason as its tooltip).
func _barter_row(trader: Dictionary, barter: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.name = "Barter_" + str(barter.get("id", ""))
	row.add_theme_constant_override("separation", 18)
	var give := VBoxContainer.new()
	give.name = "Requires"
	give.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	give.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for wanted in BarterTable.requirements(barter):
		give.add_child(RequirementRow.create(wanted, -1, true))
	row.add_child(give)
	var arrow := Label.new()
	arrow.text = "→"
	arrow.add_theme_font_size_override("font_size", 28)
	arrow.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(arrow)
	var gets := VBoxContainer.new()
	gets.name = "Rewards"
	gets.custom_minimum_size.x = 300
	gets.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	gets.add_theme_constant_override("separation", 6)
	for entry in BarterTable.rewards(barter):
		var sample := BarterTable.reward_sample(entry)
		if sample == null:
			continue
		var line := HBoxContainer.new()
		line.name = "Reward_" + sample.data.id
		line.add_theme_constant_override("separation", 10)
		var cell := _cell(sample, REWARD_MAX, REWARD_CELL)
		cell.count = int(entry.get("count", 1))
		line.add_child(cell)
		var text := VBoxContainer.new()
		text.add_theme_constant_override("separation", 0)
		text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var name := Label.new()
		name.name = "RewardName"
		name.text = "%s%s%s" % ["Worn " if float(entry.get("durability", 1.0)) < 1.0 else "", sample.data.display_name,
			"  ×%d" % int(entry.get("count", 1)) if int(entry.get("count", 1)) > 1 else ""]
		Palette.paint_item(name, sample)
		text.add_child(name)
		var rarity := Label.new()
		rarity.name = "RewardRarity"
		rarity.text = "%s (%s)" % [Palette.RARITY_NAMES[sample.data.rarity], Palette.item_letter(sample)]
		Palette.paint_item(rarity, sample)
		rarity.add_theme_font_size_override("font_size", 14)
		text.add_child(rarity)
		line.add_child(text)
		gets.add_child(line)
	row.add_child(gets)
	var side := VBoxContainer.new()
	side.name = "Side"
	side.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	side.add_theme_constant_override("separation", 6)
	var info := Label.new()
	info.name = "BarterInfo"
	info.theme_type_variation = &"DimLabel"
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.custom_minimum_size.x = 150
	var details: Array[String] = []
	if BarterTable.level(barter) > 1:
		details.append("LL%d" % BarterTable.level(barter))
	var waits := BarterTable.quest_block_reason(barter)
	var left := TraderStock.left(trader.id, barter)
	if waits != "":
		details.append(waits)
		info.theme_type_variation = &"AccentLabel"
	elif left > 0:
		details.append("%d left this restock" % left)
	info.text = "\n".join(details)
	if waits == "" and left == 0:
		details.append("SOLD OUT  ·  restock in {clock}")
		_countdowns.append([info, "\n".join(details)])
	info.visible = not details.is_empty()
	side.add_child(info)
	var find := Button.new()
	find.name = "Find"
	find.text = "FIND"
	find.tooltip_text = "Show your stash with what this barter asks for lit up"
	find.custom_minimum_size = Vector2(150, 44)
	find.pressed.connect(_open_find.bind(barter))
	side.add_child(find)
	var trade := _action_button("TRADE", Trading.barter_block_reason(barter, trader.id), func() -> String: return Trading.barter(barter, trader.id),
		"Traded with %s: %s, in your stash." % [trader.name, BarterTable.reward_text(barter)])
	trade.name = "Trade"
	side.add_child(trade)
	row.add_child(side)
	return row


## Builds the FIND panel, hidden, next to the trader list: a title with NEXT (the next lit item) and
## CLOSE, the barter's requirements (counted from the stash), a note, and the stash (StashGrid) in a
## scroll container.
func _build_find_panel() -> void:
	_find_panel = PanelContainer.new()
	_find_panel.name = "FindPanel"
	_find_panel.visible = false
	_find_panel.custom_minimum_size.x = GameState.stash.size.x * StashGrid.CELL + 48.0
	var rows := VBoxContainer.new()
	rows.name = "Rows"
	rows.add_theme_constant_override("separation", 10)
	_find_panel.add_child(rows)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	var title := Label.new()
	title.name = "FindTitle"
	title.theme_type_variation = &"AccentLabel"
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(title)
	var next := Button.new()
	next.name = "FindNext"
	next.text = "NEXT"
	next.tooltip_text = "Scroll to the next item lit up"
	next.custom_minimum_size = Vector2(110, 44)
	next.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	next.pressed.connect(func() -> void: _scroll_to_match(_find_index + 1))
	top.add_child(next)
	var close_button := Button.new()
	close_button.name = "FindClose"
	close_button.text = "CLOSE"
	close_button.custom_minimum_size = Vector2(120, 44)
	close_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	close_button.pressed.connect(_close_find)
	top.add_child(close_button)
	rows.add_child(top)
	var needs := VBoxContainer.new()
	needs.name = "FindNeeds"
	rows.add_child(needs)
	var note := _note("")
	note.name = "FindNote"
	rows.add_child(note)
	var scroll := ScrollContainer.new()
	scroll.name = "FindScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_find_grid = StashGrid.new()
	_find_grid.name = "FindStash"
	_find_grid.drag_scroll = true  # A finger (or the mouse) drags the stash up and down.
	scroll.add_child(_find_grid)
	rows.add_child(scroll)
	var columns := %TraderList.get_parent()
	columns.add_child(_find_panel)
	columns.move_child(_find_panel, %TraderList.get_index() + 1)


## FIND for `barter`: the panel takes the trader list's place, lights up what the barter asks for in the
## stash (dimming the rest), scrolls to the first of it and gives the focus to CLOSE (B or Esc closes it
## too, and so do another tab and another trader).
func _open_find(barter: Dictionary) -> void:
	_find_barter = barter
	_find_index = 0
	%TraderList.hide()
	_find_panel.show()
	_fill_find()
	(_find_panel.find_child("FindClose", true, false) as Button).grab_focus()
	await get_tree().process_frame  # The scroll container takes the stash's size first.
	_scroll_to_match(0)


## Fills the FIND panel for its barter (again after a trade, a sale or a restock): the title, the
## requirements, the lit items and the note.
func _fill_find() -> void:
	var requirements := BarterTable.requirements(_find_barter)
	var highlight := {}
	for wanted in requirements:
		if wanted.is_generic():  # Any spare figure that fits lights up.
			for spare in Figures.matching_spares(wanted.figures, wanted.fir):
				highlight[spare.data.id] = wanted.fir
		else:
			highlight[wanted.item_id] = wanted.fir
	_find_grid.highlight = highlight
	(_find_panel.find_child("FindTitle", true, false) as Label).text = "FIND  ·  %s → %s" % [TraderTable.display_name(str(_find_barter.get("trader", ""))),
		BarterTable.reward_text(_find_barter)]
	var needs := _find_panel.find_child("FindNeeds", true, false)
	for child in needs.get_children():
		needs.remove_child(child)
		child.queue_free()
	for wanted in requirements:
		needs.add_child(RequirementRow.create(wanted, -1, true))
	var lit := _find_grid.lit_items()
	(_find_panel.find_child("FindNote", true, false) as Label).text = ("Lit up in your stash: what this barter asks for (a container with some inside lights up too); everything else is dimmed." if not lit.is_empty()
		else "None of it is in your stash: everything else is dimmed. Items on you count once they're in the stash.")
	(_find_panel.find_child("FindNext", true, false) as Button).disabled = lit.size() < 2
	_find_index = clampi(_find_index, 0, maxi(lit.size() - 1, 0))


## Scrolls the FIND stash to its lit item number `index` (wrapping round), with a cell of room above.
func _scroll_to_match(index: int) -> void:
	var lit := _find_grid.lit_items()
	if lit.is_empty() or not _find_panel.visible:
		return
	_find_index = posmod(index, lit.size())
	var scroll := _find_grid.get_parent() as ScrollContainer
	scroll.scroll_vertical = maxi(int(_find_grid.item_rect(lit[_find_index]).position.y - StashGrid.CELL), 0)


## Closes the FIND panel: the trader list is back, and the focus goes to the FIND button it came from.
func _close_find() -> void:
	if not _find_panel.visible:
		return
	var id := str(_find_barter.get("id", ""))
	_find_panel.hide()
	_find_barter = {}
	_find_grid.highlight = {}
	%TraderList.show()
	var row := %Tabs.get_node_or_null("BARTER/Rows/Barter_" + id)
	var button := row.find_child("Find", true, false) as Button if row else null
	if button and button.is_visible_in_tree():
		button.grab_focus()
	else:
		(%Tabs as TabContainer).get_tab_bar().grab_focus()


## The quest log over this screen, filtered to the trader shown; their tabs are drawn again after.
func _open_quests() -> void:
	var screen := QuestsScreen.create(null, str(_trader.get("id", "")))
	screen.closed.connect(func() -> void:
		_refresh()
		(find_child("QuestsButton", true, false) as Button).grab_focus())
	add_child(screen)


func _build_tasks(trader: Dictionary) -> void:
	var rows := _add_tab("TASKS")
	for quest in QuestLog.for_trader(trader.id):
		var state := QuestLog.state(quest)
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 6)
		var title := Label.new()
		title.theme_type_variation = &"AccentLabel"
		title.text = "%s  ·  %s" % [quest.name.to_upper(), {"locked": "LOCKED", "available": "AVAILABLE", "active": "ACTIVE",
			"ready": "READY TO TURN IN", "completed": "COMPLETED"}[state]]
		box.add_child(title)
		if QuestLog.where(quest) != "":  # Where it's played: "Floors 3–4 · Foundry".
			box.add_child(_note("Where: " + QuestLog.where(quest)))
		if state == "locked":
			box.add_child(_note(QuestLog.lock_reason(quest) + "."))
			rows.add_child(box)
			rows.add_child(HSeparator.new())
			continue
		box.add_child(_note(quest.get("description", "")))
		for i in quest.objectives.size():
			if not QuestLog.objective_type(quest, i) in QuestLog.HAND_TYPES:
				box.add_child(_raid_objective(quest, i, state))
				continue
			if QuestLog.objective_type(quest, i) == "roubles":
				box.add_child(_money_objective(quest, i, state))
				continue
			var wanted := QuestLog.objective(quest, i)
			var line := HBoxContainer.new()
			line.add_theme_constant_override("separation", 12)
			var requirement := RequirementRow.create(wanted, QuestLog.progress(quest, i) if state != "available" else -1)
			requirement.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			line.add_child(requirement)
			if state == "active" and QuestLog.progress(quest, i) < wanted.count:
				var reason := "" if wanted.have() > 0 else ("No found-in-raid %s" % wanted.title() if wanted.fir else "No spare figures that fit" if wanted.is_generic() else "None in your stash")
				line.add_child(_action_button("HAND OVER", reason, func() -> String:
					return "" if QuestLog.hand_in(quest, i) > 0 else "Nothing to hand over"))
			box.add_child(line)
		box.add_child(_note("Rewards: " + _rewards_text(quest.get("rewards", {}))))
		for unlock: Dictionary in ExtractTable.unlocked_by(quest.id):
			var map := MapInfo.find(unlock.map)
			var rules: Dictionary = unlock.entry.duplicate()
			rules.erase("quest")
			var needs := ", ".join(ExtractTable.condition_texts(rules))
			box.add_child(_note("Unlocks the %s extract on %s%s" % [unlock.entry.name, map.display_name if map else unlock.map,
				" (%s)" % needs if needs != "" else ""]))
		for barter: Dictionary in BarterTable.for_trader(str(quest.trader)).filter(func(each: Dictionary) -> bool: return BarterTable.quest(each) == quest.id):
			box.add_child(_note("Unlocks a barter with %s%s: %s" % [TraderTable.display_name(str(quest.trader)),
				" (%s only)" % Factions.display_name(QuestLog.faction_of(quest)) if QuestLog.faction_of(quest) != &"" else "", BarterTable.reward_text(barter)]))
		for unlocked: Dictionary in _traders.filter(func(each: Dictionary) -> bool: return TraderTable.unlock_quest(each.id) == quest.id):
			box.add_child(_note("Unlocks %s: %s" % [unlocked.name, str(unlocked.specialty).to_lower()]))
		for unlock: Dictionary in QuestLog.unlocks(quest).filter(func(each: Dictionary) -> bool: return each.kind in ["offer", "craft", "quick_buy"]):
			box.add_child(_note("Unlocks %s" % unlock.text))
		if QuestLog.can_retake_marker(quest):
			box.add_child(_action_button("TAKE MARKER AGAIN", "", func() -> String: return QuestLog.retake_marker(quest)))
		match state:
			"available":
				box.add_child(_action_button("ACCEPT", QuestLog.accept_block_reason(quest), func() -> String: return "" if QuestLog.accept(quest) else "Can't accept"))
			"ready":
				box.add_child(_action_button("TURN IN", QuestLog.complete_block_reason(quest), func() -> String: return QuestLog.complete(quest)))
		rows.add_child(box)
		rows.add_child(HSeparator.new())
	if rows.get_child_count() == 0:
		rows.add_child(_note("No tasks yet."))


## The AMMO tab: every round of a caliber side by side (AmmoChart, extended), the gun in hand's by
## default; pick another caliber from the list.
func _build_ammo() -> void:
	var rows := _add_tab("AMMO")
	var held := _held_gun()
	var calibers: Array[String] = []
	for data in ItemDB.all_items():
		if data.weapon and data.weapon.caliber not in calibers:
			calibers.append(data.weapon.caliber)
	calibers.sort()
	var caliber := _ammo_caliber
	if caliber == "" or caliber not in calibers:
		caliber = held.data.weapon.caliber if held else calibers[0]
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 12)
	var label := Label.new()
	label.text = "Rounds for"
	top.add_child(label)
	var picker := OptionButton.new()
	picker.name = "CaliberPicker"
	for each in calibers:
		var text := each
		if held and held.data.weapon.caliber == each:
			text += "   ·   in hand: " + held.data.display_name
		picker.add_item(text)
	picker.selected = calibers.find(caliber)
	top.add_child(picker)
	rows.add_child(top)
	var chart := AmmoChart.new()
	chart.name = "AmmoChart"
	chart.extended = true
	rows.add_child(chart)
	var show := func(chosen: String) -> void:
		var in_hand := held != null and held.data.weapon.caliber == chosen
		chart.show_caliber(chosen, held.loaded_ammo if in_hand else "", WeaponStats.build(held, GameState.skills) if in_hand else null)
	show.call(caliber)
	picker.item_selected.connect(func(index: int) -> void:
		_ammo_caliber = calibers[index]
		show.call(_ammo_caliber))
	rows.add_child(_note("Velocity is out of the gun in hand (its barrel and parts) when it takes this caliber. Frag: chance to fragment in flesh (more damage, a bleed). Bleed: chance of a light / heavy bleed per hit. AP rounds go through armor but hurt less; soft rounds hurt the unarmored most. LL: the loyalty level a trader needs; the best AP rounds are only found in raid, made at the Workbench or bartered for Legendary valuables at LL4."))


## The UPGRADES tab (traders that upgrade gear): every piece of upgradable gear you own, with what the
## next level costs here (GearUpgradeRow).
func _build_upgrades(trader: Dictionary) -> void:
	var rows := _add_tab("UPGRADES")
	rows.add_child(_note("%s raises gear a level at a time, up to +%d at your loyalty level (rarer gear goes higher: Common +1 … Epic and Legendary +5). The Workbench in the hideout does it for less money." % [
		trader.name, GearUpgrades.source_max_level(trader.id)]))
	var owned := GearUpgrades.owned()
	for gear in owned:
		var row := GearUpgradeRow.create(gear, trader.id)
		row.upgraded.connect(func(_item: ItemInstance) -> void:
			%Status.text = "Upgraded."
			_refresh.call_deferred())
		rows.add_child(row)
		rows.add_child(HSeparator.new())
	if owned.is_empty():
		rows.add_child(_note("You have no gear to upgrade: armor, helmets, face shields, ballistic masks, headsets, rigs and backpacks."))


## The INSURE tab (insurers): what this trader charges and how long returns take, what's on its way
## back from them, and every piece of gear on your character that can be insured, each with INSURE
## (or who insures it), plus INSURE ALL and making them the insurer the loadout check's INSURE GEAR
## uses.
func _build_insurance(trader: Dictionary) -> void:
	var rows := _add_tab("INSURE")
	var insurer := Insurance.insurer(trader.id)
	var hours: Array = insurer.return_hours
	rows.add_child(_note("%s insures your gear for %d%% of its value, at least %s an item. If you die or go missing with it and nobody takes it off your body, it comes back to your stash %d-%d game hours later (%s-%s real time): guns with their parts, rigs and backpacks empty, no rounds. Ammo, meds, food, valuables and keys can't be insured; the secure container is never lost. Anything in your stash can be insured from its examine panel." % [
		trader.name, roundi(float(insurer.rate) * 100.0), UiFormat.money(Insurance.CONFIG.insurance_min_price), int(hours[0]), int(hours[1]),
		Insurance._clock(Insurance.real_seconds(float(hours[0]))), Insurance._clock(Insurance.real_seconds(float(hours[1])))]))
	var returning := Label.new()
	returning.name = "InsuranceReturning"
	returning.theme_type_variation = &"AccentLabel"
	rows.add_child(returning)
	var tick := func() -> void:
		returning.text = Insurance.pending_text(trader.id)
		returning.visible = returning.text != ""
	tick.call()
	var timer := Timer.new()
	timer.timeout.connect(tick)  # Counts down, and goes once it's arrived.
	returning.add_child(timer)
	timer.autostart = true
	var gear: Array[Dictionary] = []
	var uninsured: Array[ItemInstance] = []
	if GameState.inventory:
		gear = Insurance.gear(GameState.inventory)
		uninsured = Insurance.uninsured(GameState.inventory)
	var total := Insurance.total_price(uninsured, trader.id)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 14)
	var summary := Label.new()
	summary.text = "Your gear: %d of %d insured%s" % [gear.size() - uninsured.size(), gear.size(),
		"\nINSURE GEAR in the loadout check uses %s" % Insurance.insurer_name() if GameState.insurer != trader.id else "\n%s is your insurer in the loadout check" % trader.name]
	summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(summary)
	if GameState.insurer != trader.id:
		top.add_child(_action_button("USE %s" % trader.name.to_upper(), "", func() -> String:
			GameState.insurer = trader.id
			return ""))
	var all_reason := "All your gear is insured" if uninsured.is_empty() else ("Not enough roubles: %s needed" % UiFormat.money(total) if GameState.roubles < total else "")
	var insure_all := _action_button("INSURE ALL  ·  %s" % UiFormat.money(total) if not uninsured.is_empty() else "ALL INSURED", all_reason,
		func() -> String: return Insurance.insure(uninsured, trader.id))
	insure_all.name = "InsureAllButton"
	top.add_child(insure_all)
	rows.add_child(top)
	rows.add_child(HSeparator.new())
	for entry: Dictionary in gear:
		var item: ItemInstance = entry.item
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		row.add_child(_cell(item))
		var name := Label.new()
		name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		if item.insured:
			name.text = "%s\n%s  ·  insured with %s" % [item.data.display_name, entry.where, Insurance.insurer_name(item.insurer)]
			Palette.paint_item(name, item, true)
			row.add_child(name)
		else:
			var price := Insurance.price(item, trader.id)
			name.text = "%s\n%s  ·  %s" % [item.data.display_name, entry.where, UiFormat.money(price)]
			Palette.paint_item(name, item)
			row.add_child(name)
			row.add_child(_action_button("INSURE", "Not enough roubles" if GameState.roubles < price else "",
				func() -> String: return Insurance.insure([item], trader.id)))
		rows.add_child(row)
	if gear.is_empty():
		rows.add_child(_note("You carry nothing that can be insured: guns, weapon parts, armor, helmets, rigs, backpacks and melee weapons."))


## The gun you'd raid with (in hand), or null.
func _held_gun() -> ItemInstance:
	var slot := GameState.inventory.weapon_slot() if GameState.inventory else ""
	var gun: ItemInstance = GameState.inventory.equipment[slot] if slot != "" else null
	return gun if gun and gun.is_gun() else null


## A roubles objective: how much, how much is handed over so far, and HAND OVER (pays what you can).
func _money_objective(quest: Dictionary, index: int, state: String) -> Control:
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 12)
	var label := Label.new()
	var count := QuestLog.objective_count(quest, index)
	var paid := QuestLog.progress(quest, index)
	label.text = "Roubles   %s" % (UiFormat.money(count) if state == "available" else "%s / %s" % [UiFormat.money(paid), UiFormat.money(count)])
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if state != "available":
		label.add_theme_color_override("font_color", RequirementRow.MET_COLOR if paid >= count else RequirementRow.MISSING_COLOR)
	line.add_child(label)
	if state == "active" and paid < count:
		line.add_child(_action_button("HAND OVER", "No roubles" if GameState.roubles <= 0 else "", func() -> String:
			return "" if QuestLog.hand_in(quest, index) > 0 else "Nothing to hand over"))
	return line


## What an objective counted in raids shows: its badge, its colour (white: none) and its tooltip.
const RAID_OBJECTIVES := {
	"trick_kill": ["360", Player.TRICK_COLOR, "Counted the moment it happens in a PMC raid, and kept if you die: spin a full 360° with a bolt-action rifle or DMR, then kill with the first shot"],
	"kill": ["KILL", UiTheme.TEXT_BRIGHT, "Counted the moment it happens in a PMC raid, and kept if you die"],
	"visit": ["GO", UiTheme.TEXT_BRIGHT, "Counted when you reach the place in a PMC raid"],
	"place": ["PLACE", UiTheme.TEXT_BRIGHT, "Stand at the place in a PMC raid and hold the interact key: the item leaves your inventory"],
	"mark": ["MARK", UiTheme.TEXT_BRIGHT, "Stand at the place in a PMC raid and hold the interact key to set the quest's marker"],
	"extract": ["EXIT", UiTheme.TEXT_BRIGHT, "Counted when you extract from a PMC raid (a Run Through doesn't count)"],
	"extract_with": ["CARRY", UiTheme.TEXT_BRIGHT, "Counted when you extract from a PMC raid with the item on you; you keep it"],
	"explore": ["MAP", UiTheme.TEXT_BRIGHT, "Points of interest explored on the map, ever: those found before you took the task count too"],
	"craft": ["CRAFT", UiTheme.TEXT_BRIGHT, "Counted when you collect the craft at the hideout"],
	"upgrade": ["BUILD", UiTheme.TEXT_BRIGHT, "Done once the station is at that level (already built counts)"],
	"level": ["LEVEL", UiTheme.TEXT_BRIGHT, "Done once you reach that player level"],
	"loyalty": ["LL", UiTheme.TEXT_BRIGHT, "Done once you reach that loyalty level with the trader"],
}
## Survive-only objectives say so after their tooltip.
const SURVIVE_NOTE := ". Survive-only: a raid's progress counts only if you extract"


## An objective counted in raids (trick kills, kills, extracts, exploring): what it asks for and how many
## so far.
func _raid_objective(quest: Dictionary, index: int, state: String) -> Control:
	var type := QuestLog.objective_type(quest, index)
	var look: Array = RAID_OBJECTIVES[type]
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 10)
	var badge := Label.new()
	badge.text = look[0]
	badge.add_theme_color_override("font_color", look[1])
	badge.custom_minimum_size.x = 52
	badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	line.add_child(badge)
	var label := Label.new()
	label.text = QuestLog.objective_text(quest, index) + ("" if type in ["visit", "upgrade", "level", "loyalty"] else "  ×%d" % QuestLog.objective_count(quest, index))
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(label)
	if state != "available":
		var done := QuestLog.progress(quest, index)
		var count := Label.new()
		count.text = "%d / %d %s" % [done, QuestLog.objective_count(quest, index), {"explore": "explored", "craft": "crafted", "upgrade": "level", "level": "level",
			"loyalty": "LL"}.get(type, "in raids")]
		count.add_theme_color_override("font_color", RequirementRow.MET_COLOR if done >= QuestLog.objective_count(quest, index) else Color(UiTheme.TEXT_BRIGHT, 0.7))
		line.add_child(count)
	line.tooltip_text = look[2] + (SURVIVE_NOTE if quest.objectives[index].get("survive", false) else "")
	return line


func _rewards_text(rewards: Dictionary) -> String:
	var parts: Array[String] = []
	if int(rewards.get("roubles", 0)) > 0:
		parts.append(UiFormat.money(int(rewards.roubles)))
	if int(rewards.get("dollars", 0)) > 0:
		parts.append(UiFormat.money(int(rewards.dollars), "USD"))
	if int(rewards.get("xp", 0)) > 0:
		parts.append("%s XP" % UiFormat.thousands(int(rewards.xp)))
	if float(rewards.get("reputation", 0.0)) > 0.0:
		parts.append("+%.2f reputation" % float(rewards.reputation))
	if int(rewards.get("drip", 0)) > 0:
		parts.append("%d Drip" % int(rewards.drip))
	for reward in rewards.get("items", []):
		var data := ItemDB.get_item(str(reward.item))
		if data:
			parts.append(("%d × " % int(reward.count) if int(reward.get("count", 1)) > 1 else "") + data.display_name)
	return "  ·  ".join(parts) + "  (not found in raid)"


## A tab of `title` with a scrolling list; returns the list. If the tab is there already (one tab drawn
## again: _draw_stale()), its list, emptied.
func _add_tab(title: String) -> VBoxContainer:
	var scroll := %Tabs.get_node_or_null(title) as ScrollContainer
	if scroll:
		var list := scroll.get_node("Rows") as VBoxContainer
		for child in list.get_children():
			list.remove_child(child)
			child.queue_free()
		return list
	scroll = ScrollContainer.new()
	scroll.name = title
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var rows := VBoxContainer.new()
	rows.name = "Rows"
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 10)
	scroll.add_child(rows)
	%Tabs.add_child(scroll)
	return rows


## An item cell for an offer row: the item's footprint at `per_cell` pixels a cell, shrunk to fit `most`.
func _cell(item: ItemInstance, most := OFFER_MAX, per_cell := OFFER_CELL) -> ItemCell:
	var cell := ItemCell.new()
	var fit := Vector2(item.data.size) * per_cell
	cell.box = fit * minf(1.0, minf(most.x / fit.x, most.y / fit.y))
	cell.item = item
	cell.examine_requested.connect(_examine.show_item)
	return cell


## A button that runs `action` (returns "" or why it failed), saves, says `done` and refreshes. Disabled
## with the reason as its tooltip when `blocked` isn't "".
func _action_button(text: String, blocked: String, action: Callable, done := "Done.") -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(150, 44)
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.size_flags_horizontal = Control.SIZE_SHRINK_END
	button.disabled = blocked != ""
	button.tooltip_text = blocked
	button.pressed.connect(func() -> void:
		var result: String = action.call()
		if result == "":
			SaveManager.save_game()
		%Status.text = result if result != "" else done
		_refresh.call_deferred())
	return button


func _note(text: String) -> Label:
	var label := Label.new()
	label.theme_type_variation = &"DimLabel"
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label
