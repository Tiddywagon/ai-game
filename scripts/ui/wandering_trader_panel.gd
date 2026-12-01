class_name WanderingTraderPanel
extends AcceptDialog
## The Wandering Trader's trade panel (DESIGN.md §5.3): a compact trade screen in a modal dialog (the
## raid pauses; keyboard and controller focus stay inside it; Esc or CLOSE shuts it). Your money on top,
## then three tabs: BUY (his goods, each with his price and BUY: the price shown is the price charged),
## SELL (what's in your pockets, rig and backpack, each with what he pays and SELL, or why he won't) and
## BARTER (his trades: the item "for 3× Bolts (you have 1)", TRADE), and a line saying how the last trade
## went. The prices and every rule are WanderingTrader's.

const NAME := "TraderPanel"

var stand: WanderingTraderStand
var player: Player
var money: Label
var tabs: TabContainer
var status: Label
var buy_rows: VBoxContainer
var sell_rows: VBoxContainer
var barter_rows: VBoxContainer


## Opens the panel for `trader_stand` (one at a time), pausing the raid.
static func open(trader_stand: WanderingTraderStand, who: Player) -> WanderingTraderPanel:
	var level: Node = trader_stand.get_parent()
	while level and not level is RaidLevel:
		level = level.get_parent()
	if level == null:
		level = trader_stand.get_tree().current_scene
	var existing := level.get_node_or_null(NAME) as WanderingTraderPanel
	if existing:
		return existing
	var panel := WanderingTraderPanel.new()
	panel.name = NAME
	panel.stand = trader_stand
	panel.player = who
	level.add_child(panel)
	return panel


func _ready() -> void:
	title = WanderingTrader.display_name()
	ok_button_text = "CLOSE"
	exclusive = true
	process_mode = Node.PROCESS_MODE_ALWAYS
	min_size = Vector2i(760, 540)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	add_child(box)
	money = Label.new()
	money.name = "Money"
	box.add_child(money)
	tabs = TabContainer.new()
	tabs.name = "Tabs"
	tabs.custom_minimum_size = Vector2(720, 400)
	box.add_child(tabs)
	buy_rows = _tab("BUY")
	sell_rows = _tab("SELL")
	barter_rows = _tab("BARTER")
	status = Label.new()
	status.name = "Status"
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(status)
	tabs.tab_changed.connect(func(_tab: int) -> void: _focus_first())
	confirmed.connect(close)
	canceled.connect(close)
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	refresh()
	popup_centered()
	_focus_first()


func close() -> void:
	get_tree().paused = false
	queue_free()


func _tab(tab_name: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = tab_name
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tabs.add_child(scroll)
	var rows := VBoxContainer.new()
	rows.name = "Rows"
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(rows)
	return rows


## Rebuilds the rows and the money line.
func refresh() -> void:
	money.text = "Your money: %s" % UiFormat.money(GameState.roubles)
	var trader := stand.trader
	_clear(buy_rows)
	for i in trader.stock.size():
		var offer: Dictionary = trader.stock[i]
		var item: ItemInstance = offer.item
		var reason := "Sold" if offer.sold else ("Not enough roubles" if GameState.roubles < int(offer.price) else "")
		_row(buy_rows, item, UiFormat.money(int(offer.price)), "SOLD" if offer.sold else "BUY", reason, _buy.bind(i))
	_clear(sell_rows)
	var any := false
	for item in sellable():
		any = true
		var reason := WanderingTrader.sell_block_reason(item, player.inventory)
		_row(sell_rows, item, UiFormat.money(WanderingTrader.buy_price(item)) if reason == "" else reason, "SELL", reason, _sell.bind(item))
	if not any:
		_note(sell_rows, "Nothing in your pockets, rig or backpack to sell.")
	_clear(barter_rows)
	for i in trader.barters.size():
		var offer: Dictionary = trader.barters[i]
		var reason := trader.barter_block_reason(i, player.inventory)
		var give := "for %d× %s" % [int(offer.count), ExtractTable.item_name(str(offer.good))]
		if reason.begins_with("Needs"):
			give += " (you have %d)" % player.inventory.count_of(str(offer.good))
		elif reason != "" and not offer.done:
			give += " · " + reason.to_lower()
		_row(barter_rows, offer.item, give, "TRADED" if offer.done else "TRADE", reason, _barter.bind(i))
	if trader.barters.is_empty():
		_note(barter_rows, "No barters on offer.")


## The top-level items in your pockets, rig and backpack (not the secure container).
func sellable() -> Array[ItemInstance]:
	var result: Array[ItemInstance] = []
	for grid in player.inventory.ammo_grids():
		result.append_array(grid.items)
	return result


func _row(rows: VBoxContainer, item: ItemInstance, price: String, action: String, reason: String, call: Callable) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var label := Label.new()
	label.text = item.data.display_name + (" ×%d" % item.count if item.count > 1 else "")
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.clip_text = true
	Palette.paint_item(label, item, reason != "")
	row.add_child(label)
	var cost := Label.new()
	cost.text = price
	cost.custom_minimum_size.x = 230
	cost.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(cost)
	var button := Button.new()
	button.text = action
	button.custom_minimum_size.x = 110
	button.disabled = reason != ""
	button.tooltip_text = reason
	button.pressed.connect(call)
	row.add_child(button)
	rows.add_child(row)


func _note(rows: VBoxContainer, text: String) -> void:
	var label := Label.new()
	label.text = text
	rows.add_child(label)


func _clear(rows: VBoxContainer) -> void:
	for child in rows.get_children():
		rows.remove_child(child)
		child.queue_free()


func _buy(index: int) -> void:
	var offer: Dictionary = stand.trader.stock[index]
	var reason := stand.trader.buy(index, player.inventory)
	_done(reason, "Bought the %s for %s" % [(offer.item as ItemInstance).data.display_name, UiFormat.money(int(offer.price))])


func _sell(item: ItemInstance) -> void:
	var price := WanderingTrader.buy_price(item)
	var reason := stand.trader.sell(item, player.inventory)
	_done(reason, "Sold the %s for %s" % [item.data.display_name, UiFormat.money(price)])


func _barter(index: int) -> void:
	var offer: Dictionary = stand.trader.barters[index]
	var reason := stand.trader.barter(index, player.inventory)
	_done(reason, "Traded %d× %s for the %s" % [int(offer.count), ExtractTable.item_name(str(offer.good)), (offer.item as ItemInstance).data.display_name])


func _done(reason: String, success: String) -> void:
	status.text = success if reason == "" else reason
	refresh()
	_focus_first()


## Focus on the open tab's first button that can be pressed, else CLOSE.
func _focus_first() -> void:
	var rows: VBoxContainer = [buy_rows, sell_rows, barter_rows][tabs.current_tab]
	for row in rows.get_children():
		for child in row.get_children():
			if child is Button and not (child as Button).disabled and not child.is_queued_for_deletion():
				(child as Button).grab_focus()
				return
	get_ok_button().grab_focus()
