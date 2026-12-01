extends "res://tests/test_base.gd"
## Menus and raids (needs a display): every screen of the main menu opens and closes through its
## buttons (LOADOUT with AUTO-EQUIP and UNDO and its QUICK BUY tab buying a card and a lottery ticket scratched, CHARACTER and its COLLECTION, HIDEOUT's plan and station panel (a build, fuel, handing over, a craft collected, a cosmetic), the Collectors Shelf's 3D SHELF (place, move and remove with the mouse, keys, touch and its buttons; zoom and pan) and COLLECTION, TRADERS with every
## trader's tabs, a purchase and a sale, FLEA MARKET locked before level 15, then browsing, filtering,
## buying, listing, a sale and COLLECT, and opened from TRADERS, ENTER RAID up to the loadout check, SETTINGS), then a seeded PMC
## raid on each map and a Scav run joined mid-raid, with the AI on. A Logger counts every error the
## engine reports (script errors included): there must be none.
## Each raid renders its first and last 0.1 s; in between only the render loop pauses (scripts,
## physics and the AI run as ever): the fog-of-war masks make every rendered frame slow under xvfb.

## Counts the errors and warnings the engine reports while it's added (OS.add_logger()).
class ErrorCounter extends Logger:
	var errors := 0
	var warnings := 0
	var first := ""

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool,
			error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_WARNING:
			warnings += 1
			return
		errors += 1
		if first == "":
			first = "%s (%s:%d %s)" % [rationale if rationale != "" else code, file, line, function]

	func _log_message(_message: String, _error: bool) -> void:
		pass


## Game seconds of a raid drawn at its start and its end.
const RENDERED := 0.1
const MAPS := [["test_yard", "res://maps/test_level.tscn"], ["factory", "res://maps/factory.tscn"]]

var counter := ErrorCounter.new()
var menu: Node
var started := 0


func run() -> void:
	started = Time.get_ticks_msec()
	OS.add_logger(counter)
	DisplayServer.window_set_size(Vector2i(640, 360))  # Rendering a smaller window keeps the raids quick.
	fresh_profile(0)
	gs.stash.add(item("ssh68_helmet"))  # Something for AUTO-EQUIP to put on.
	gs.stash.add(item("fuel_can"))  # What the generator needs.
	gs.quests["zoya_introduction"] = {"state": "completed", "progress": [1, 2, 150000]}  # The Broker trades.
	change_scene_to_file("res://ui/main_menu.tscn")
	await frames(5)
	menu = current_scene
	check(menu != null and menu.scene_file_path == "res://ui/main_menu.tscn" and _find(menu, "Menu").visible
		and not _find(menu, "FactionPicker").visible, "the main menu opens on the profile")
	_menu_order()
	await _loadout()
	await _character()
	await _hideout()
	await _slot_machine()
	await _shelf()
	await _traders()
	await _quests()
	await _operations()
	await _flea()
	await _raid_setup()
	await _settings()
	check(counter.errors == 0, "no errors in the menus%s" % ("" if counter.errors == 0 else ": %d, first %s" % [counter.errors, counter.first]))
	for map: Array in MAPS:
		await _raid({"side": "pmc", "map": map[0], "loadout": gs.pmc_loadout(), "seed": 4, "boss": false}, map[1], 20.0)
	await _raid({"side": "scav", "map": "test_yard", "loadout": gs.scav_loadout(), "seed": 4, "boss": false, "offset": 400}, MAPS[0][1], 10.0)
	await _practice_raid()
	await _descent_run()
	OS.remove_logger(counter)


## The main menu's order (DESIGN.md §16.1): ENTER RAID, LOADOUT, CHARACTER, TRADERS, FLEA MARKET, HIDEOUT,
## QUESTS, a gap, QUIT; down from ENTER RAID walks them in that order (keyboard and controller).
func _menu_order() -> void:
	section("MAIN MENU")
	var buttons := _find(menu, "Buttons")
	var order: Array = buttons.get_children().filter(func(node: Node) -> bool: return node is Button).map(func(button: Button) -> String:
		return button.text.get_slice("   ·", 0))
	check(order == ["ENTER RAID", "LOADOUT", "CHARACTER", "TRADERS", "FLEA MARKET", "HIDEOUT", "QUESTS", "QUIT"], "the menu reads %s" % ", ".join(order))
	var gap := _find(buttons, "Gap") as Control
	check(gap != null and gap.get_index() == _find(buttons, "QuitButton").get_index() - 1 and gap.size_flags_vertical & Control.SIZE_EXPAND,
		"a gap before QUIT")
	var walked: Array[String] = []
	var at := _find(menu, "EnterRaidButton") as Control
	while at and at is Button and walked.size() < 10:
		walked.append(at.name)
		at = at.find_valid_focus_neighbor(SIDE_BOTTOM)
	check(walked.slice(0, 8) == ["EnterRaidButton", "LoadoutButton", "CharacterButton", "TradersButton", "FleaButton", "HideoutButton", "QuestsButton", "QuitButton"],
		"down from ENTER RAID walks the buttons in order: %s" % ", ".join(walked))


func section(title: String) -> void:
	super("%s   (%.1f s)" % [title, (Time.get_ticks_msec() - started) / 1000.0])


func _find(from: Node, name: String) -> Node:
	return from.find_child(name, true, false)


## Presses `button_name` on the main menu and returns the screen it opened (null if none).
func _open(button_name: String) -> Node:
	(_find(menu, button_name) as Button).pressed.emit()
	await frames(3)
	var host := _find(menu, "ScreenHost")
	return host.get_child(0) if host.get_child_count() == 1 else null


## Presses `button_name` on `screen` and checks the menu is back. First, every item view on it (all its
## tabs: they are built at once) uses the rarity function (_item_views()).
func _close(screen: Node, button_name: String, what: String) -> void:
	var views := _item_views(screen)
	if views.count > 0:
		check(views.bad.is_empty(), "%s: every item named next to its cell is named in its rarity colour (%d item views)%s" % [what, views.count,
			"" if views.bad.is_empty() else ": not " + ", ".join(views.bad.slice(0, 6))])
	(_find(screen, button_name) as Button).pressed.emit()
	await frames(3)
	check(not is_instance_valid(screen) and _find(menu, "ScreenHost").get_child_count() == 0 and _find(menu, "Menu").visible,
		"%s closes back to the menu" % what)


## QUESTS (DESIGN.md §11): the tabs, a quest accepted and tracked through its buttons, the trader filter,
## the chain line, and the log opened from TRADERS too.
func _quests() -> void:
	section("QUESTS")
	var quests: GDScript = load("res://scripts/progression/quest_log.gd")
	var screen := await _open("QuestsButton")
	check(screen != null and screen.name == "QuestsScreen", "QUESTS opens the quest log")
	if screen == null:
		return
	(_find(screen, "AvailableTab") as Button).pressed.emit()
	await frames(2)
	var row := _find(screen, "Quest_scrap_run") as Button
	check(row != null, "AVAILABLE lists Scrap Run")
	if row:
		row.pressed.emit()
		await frames(2)
	check((_find(screen, "QuestTitle") as Label).text == "SCRAP RUN", "picking it shows it")
	(_find(screen, "AcceptButton") as Button).pressed.emit()
	await frames(2)
	check(quests.state(quests.find("scrap_run")) == "active" and screen.tab == 0 and screen.selected == "scrap_run", "ACCEPT: it's active, the log follows it to ACTIVE")
	(_find(screen, "TrackButton") as Button).pressed.emit()
	await frames(2)
	check(quests.is_tracked(quests.find("scrap_run")) and (_find(screen, "TrackButton") as Button).text == "UNTRACK", "TRACK tracks it")
	var filter := _find(screen, "TraderFilter") as OptionButton
	for i in filter.item_count:
		if str(filter.get_item_metadata(i)) == "vera":
			filter.select(i)
			filter.item_selected.emit(i)
	await frames(2)
	check(screen.quests_on(0).is_empty() and screen.quests_on(1).all(func(quest: Dictionary) -> bool: return quest.trader == "vera"), "the trader filter shows Doc Vera's quests only")
	filter.select(0)
	filter.item_selected.emit(0)
	(_find(screen, "AvailableTab") as Button).pressed.emit()
	await frames(2)
	var yard_sweep := _find(screen, "Quest_yard_sweep") as Button
	if yard_sweep:
		yard_sweep.pressed.emit()
		await frames(2)
	var chain := _find(screen, "Chain") as Label
	check(chain != null and "after Scrap Run ✗" in chain.text, "a locked quest shows its chain (%s)" % (chain.text if chain else "none"))
	(_find(screen, "CompletedTab") as Button).pressed.emit()
	await frames(2)
	check(_find(screen, "Quest_zoya_introduction") != null, "COMPLETED lists A Word in His Ear")
	await _close(screen, "BackButton", "QUESTS")
	var traders := await _open("TradersButton")
	(_find(traders, "QuestsButton") as Button).pressed.emit()
	await frames(3)
	var log := _find(traders, "QuestsScreen")
	var dropdown: OptionButton = _find(log, "TraderFilter") if log else null
	check(log != null and log.trader_filter == "bulat" and dropdown.text == "Bulat" and str(dropdown.get_item_metadata(dropdown.selected)) == "bulat",
		"TRADERS opens the quest log on the trader shown, the dropdown on them (%s)" % (dropdown.text if dropdown else "none"))
	if log:
		log.set_trader("vera")
		await frames(1)
		check(dropdown.text == "Doc Vera" and log.quests_on(1).all(func(quest: Dictionary) -> bool: return quest.trader == "vera"), "set to another trader, the dropdown follows")
		log.set_trader("")
		check(dropdown.text == "All traders", "and back to all of them")
	if log:
		(_find(log, "BackButton") as Button).pressed.emit()
		await frames(3)
	check(_find(traders, "QuestsScreen") == null, "and closes back to TRADERS")
	await _close(traders, "BackButton", "TRADERS")
	gs.quests["scrap_run"] = {"state": "completed", "progress": [3, 2]}  # For the raid's tracker: a quest with raid objectives.
	quests.accept(quests.find("yard_sweep"))
	quests.set_tracked(quests.find("yard_sweep"), true)


## OPERATIONS (DESIGN.md §11): the main menu's line, the tab in the quest log with the dailies and
## weeklies under their resets, a task claimed and a daily re-rolled through the buttons.
func _operations() -> void:
	section("OPERATIONS")
	var ops: GDScript = load("res://scripts/progression/operations.gd")
	var quests: GDScript = load("res://scripts/progression/quest_log.gd")
	var line := _find(menu, "OperationsLabel") as Label
	await wait(1.1)
	check(line != null and line.text.begins_with("Operations: 0 / 3 dailies  ·  resets in "), "the main menu line: %s" % (line.text if line else "none"))
	var screen := await _open("QuestsButton")
	(_find(screen, "OperationsTab") as Button).pressed.emit()
	await frames(2)
	check(screen.tab == 3 and _find(screen, "DailyHeader") != null and _find(screen, "WeeklyHeader") != null and (_find(screen, "DailyHeader") as Label).text.begins_with("DAILIES   ·   resets in "),
		"OPERATIONS lists the dailies and the weeklies under their resets (%s)" % ((_find(screen, "DailyHeader") as Label).text if _find(screen, "DailyHeader") else "none"))
	check(not (_find(screen, "TraderFilter") as Control).visible, "with no trader filter")
	var first: Dictionary = ops.tasks("daily")[0]
	first.progress = [quests.objective_count(first, 0)]
	var row := _find(screen, "Quest_" + str(first.id)) as Button
	var listed := row != null  # The list is drawn again once it's pressed.
	if row:
		row.pressed.emit()
		await frames(2)
	var title := (_find(screen, "QuestTitle") as Label).text
	var rewards := (_find(screen, "Rewards") as Label).text if _find(screen, "Rewards") else "none"
	check(listed and title == str(first.name).to_upper() and rewards.contains("15% chance of a rare item"),
		"picking a daily shows it, its rewards and the rare item's chance (%s; %s)" % [title, rewards])
	var money: int = gs.roubles
	var claim := _find(screen, "ClaimButton") as Button
	check(claim != null and not claim.disabled, "a finished daily has CLAIM")
	if claim:
		claim.pressed.emit()
		await frames(2)
	check(ops.state(first) == "completed" and gs.roubles == money + int(first.rewards.roubles) and (_find(screen, "Status") as Label).text.begins_with("Claimed: "),
		"CLAIM pays it (%s)" % (_find(screen, "Status") as Label).text)
	var second: Dictionary = ops.tasks("daily")[1]
	(_find(screen, "Quest_" + str(second.id)) as Button).pressed.emit()
	await frames(2)
	var reroll := _find(screen, "RerollButton") as Button
	check(reroll != null and reroll.text == "RE-ROLL  ·  %s" % load("res://scripts/ui/ui_format.gd").money(ops.reroll_fee(second)), "an open daily has RE-ROLL with its fee (%s)" % (reroll.text if reroll else "none"))
	if reroll:
		reroll.pressed.emit()
		await frames(2)
	var fresh: Dictionary = ops.tasks("daily")[1]
	check(fresh != second and screen.selected == str(fresh.id) and (_find(screen, "RerollButton") as Button).disabled, "RE-ROLL swaps it and picks the new one, which can't be re-rolled again")
	(_find(screen, "Quest_" + str(ops.tasks("weekly")[0].id)) as Button).pressed.emit()
	await frames(2)
	check(_find(screen, "RerollButton") == null and (_find(screen, "TaskState") as Label).text.begins_with("WEEKLY TASK"), "a weekly has no re-roll")
	await _close(screen, "BackButton", "QUESTS")
	await wait(1.1)
	check(line.text.begins_with("Operations: 1 / 3 dailies"), "the line counts the claimed one: %s" % line.text)


## The inventory and stash as text, the stash in cell order.
func _gear_state() -> String:
	var stash: Array = gs.stash.to_array()
	stash.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return [a.y, a.x] < [b.y, b.x])
	return JSON.stringify([gs.inventory.to_dict(), stash], "", true, true)


func _loadout() -> void:
	section("LOADOUT")
	var screen := await _open("LoadoutButton")
	check(screen != null and screen.scene_file_path == "res://ui/loadout_screen.tscn" and not _find(menu, "Menu").visible, "LOADOUT opens over the menu")
	var slots: Array = load("res://scripts/inventory/inventory.gd").SLOTS
	check(slots.all(func(slot: Array) -> bool: return _find(screen, "Slot_" + slot[0]) != null), "it shows all 11 slots")
	var stats: Array = screen.find_children("Stat_*", "Label", true, false)
	check(stats.size() >= 5 and stats.all(func(label: Label) -> bool: return label.text != ""), "and the stats (%d)" % stats.size())
	var before := _gear_state()
	(_find(screen, "AutoEquipButton") as Button).pressed.emit()
	await frames(3)
	var summary: Control = _find(screen, "AutoEquipShade")
	check(summary != null and summary.visible and (_find(screen, "SummaryLines") as Control).get_child_count() > 0, "AUTO-EQUIP shows its summary")
	check(gs.inventory.equipment.helmet != null and gs.inventory.equipment.helmet.data.id == "ssh68_helmet" and gs.stash.count_of("ssh68_helmet") == 0,
		"the helmet from the stash is put on")
	(_find(screen, "SummaryUndo") as Button).pressed.emit()
	await frames(3)
	check(not summary.visible and gs.inventory.equipment.helmet == null and _gear_state() == before, "UNDO closes it and puts everything back")
	(_find(screen, "TabQuickBuy") as Button).pressed.emit()
	await frames(3)
	var tab: Control = _find(screen, "QuickBuyTab")
	check(tab.visible and not _find(screen, "Columns").visible and _find(tab, "Card_last_resort") != null
		and _find(tab, "QuickBuyCards").get_child_count() == 9, "the QUICK BUY tab shows the nine BEAR cards")
	(_find(_find(tab, "Card_last_resort"), "CardBuy") as Button).pressed.emit()
	await frames(3)
	check((_find(screen, "QuickBuyShade") as Control).visible and get_root().gui_get_focus_owner() == _find(screen, "DialogConfirm"),
		"BUY on Last Resort opens the confirm dialog, CONFIRM focused")
	var roubles: int = gs.roubles
	(_find(screen, "DialogConfirm") as Button).pressed.emit()
	await frames(3)
	check(not (_find(screen, "QuickBuyShade") as Control).visible and gs.inventory.equipment.pistol != null
		and gs.inventory.equipment.pistol.data.id == "pm_pistol" and gs.roubles < roubles, "CONFIRM buys it: the PM is on, the money paid")
	gs.roubles = roubles  # The screens below count on the money they started with.
	await _scratch_card(screen)
	await _cosmetics_tab(screen)
	(_find(screen, "TabLoadout") as Button).pressed.emit()
	await frames(2)
	check(_find(screen, "Columns").visible and not tab.visible, "LOADOUT is back")
	await _close(screen, "CloseButton", "LOADOUT")


## A lottery ticket scratched from the stash on LOADOUT (DESIGN.md §6.8): SCRATCH in the examine panel opens
## the card (rolled and saved), a mouse drag over a panel uncovers it, the focus stays on the card, SCRATCH
## ALL pays and shows the prize line, Esc closes it once paid; a second card: Esc before it's paid scratches
## it all rather than closing.
func _scratch_card(screen: Node) -> void:
	section("SCRATCH CARD")
	(_find(screen, "TabLoadout") as Button).pressed.emit()
	await frames(2)
	var lottery: GDScript = load("res://scripts/progression/lottery.gd")
	var number := 0
	while not (lottery.roll("ticket_gold_jackpot", number, load("res://scripts/progression/hideout_work.gd").now()).prize.kind == "roubles"):
		number += 1
	gs.lottery.cards = number
	var ticket: RefCounted = item("ticket_gold_jackpot", 2)
	gs.stash.add(ticket)
	screen.examine(ticket)
	await frames(2)
	var use: Button = _find(screen, "UseButton")
	check(use.visible and use.text == "SCRATCH" and not use.disabled, "a ticket's examine panel has SCRATCH")
	var roubles: int = gs.roubles
	use.pressed.emit()
	await frames(3)
	var card_screen: Node = _find(screen, "ScratchScreen")
	check(card_screen != null and ticket.count == 1 and not gs.lottery.card.paid and int(gs.lottery.card.number) == number and gs.roubles == roubles,
		"SCRATCH opens the card: one ticket taken, the card rolled and saved unpaid")
	var card: Control = card_screen.card_view()
	check(get_root().gui_get_focus_owner() == card, "the card has the focus")
	var panel: Rect2 = card_screen.panel_rect(0)
	var to_screen := card.get_global_transform()
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = to_screen * (panel.position + Vector2(6, 8))
	get_root().push_input(press, true)
	var y := 8.0
	var left := true
	while y < panel.size.y:
		var motion := InputEventMouseMotion.new()
		motion.button_mask = MOUSE_BUTTON_MASK_LEFT
		motion.position = to_screen * (panel.position + Vector2(panel.size.x - 6 if left else 6, y))
		get_root().push_input(motion, true)
		y += 14.0
		left = not left
		await frames(1)
	press = press.duplicate()
	press.pressed = false
	get_root().push_input(press, true)
	await frames(2)
	check(card.is_revealed(0) and card_screen.revealed_count() >= 1 and not card_screen.paid, "dragging the mouse over the first panel scratches it off (%d of %d uncovered)" % [card_screen.revealed_count(), card.panel_count()])
	for i in 4:
		var tab := InputEventAction.new()
		tab.action = &"ui_focus_next"
		tab.pressed = true
		get_root().push_input(tab, true)
		await frames(1)
		var owner: Control = get_root().gui_get_focus_owner()
		if not (owner != null and card_screen.is_ancestor_of(owner)):
			check(false, "Tab keeps the focus inside the card screen (it went to %s)" % (owner.name if owner else "nothing"))
			break
	check(card_screen.is_ancestor_of(get_root().gui_get_focus_owner()), "the focus stays inside the scratch screen")
	(_find(card_screen, "ScratchAllButton") as Button).pressed.emit()
	await frames(3)
	var prize: Dictionary = gs.lottery.card.prize
	check(card_screen.paid and card_screen.revealed_count() == card.panel_count() and gs.lottery.card.paid and gs.roubles == roubles + int(prize.amount),
		"SCRATCH ALL uncovers every panel and pays %s" % prize.text)
	check(card_screen.prize_line().begins_with("You win %s" % prize.text) and get_root().gui_get_focus_owner() == _find(card_screen, "CollectButton"),
		"the prize line says it (%s) and COLLECT has the focus" % card_screen.prize_line())
	var escape := InputEventAction.new()
	escape.action = &"ui_cancel"
	escape.pressed = true
	get_root().push_input(escape, true)
	await frames(3)
	check(not is_instance_valid(card_screen) and is_instance_valid(screen) and _find(screen, "Columns").visible, "Esc closes the paid card, back on LOADOUT")
	screen.examine(ticket)
	await frames(2)
	(_find(screen, "UseButton") as Button).pressed.emit()
	await frames(3)
	card_screen = _find(screen, "ScratchScreen")
	get_root().push_input(escape, true)
	await frames(3)
	check(is_instance_valid(card_screen) and card_screen.paid and gs.lottery.card.paid and gs.stash.count_of("ticket_gold_jackpot") == 0,
		"on an unpaid card Esc scratches it all and pays instead of closing")
	(_find(card_screen, "CollectButton") as Button).pressed.emit()
	await frames(3)
	check(not is_instance_valid(card_screen), "COLLECT / CLOSE closes it")
	gs.roubles = roubles


## LOADOUT's COSMETICS tab (DESIGN.md §6.7): the character and the gear listed, a gun picked, a skin from
## the collection previewed (not applied), APPLY and REMOVE, a sticker on its own slot, the outfit, the
## turning model dragged and zoomed, and the skins collection opened from it.
func _cosmetics_tab(screen: Node) -> void:
	var cos: GDScript = load("res://scripts/progression/cosmetics.gd")
	for id in ["core_ash_camo", "core_patrol_green", "core_smiley", "core_taiga_fatigues"]:
		gs.cosmetics.owned[id] = 0.2
	(_find(screen, "TabCosmetics") as Button).pressed.emit()
	await frames(3)
	var tab: Control = _find(screen, "CosmeticsTab")
	var targets: Node = _find(tab, "Targets")
	check(tab.visible and not _find(screen, "Columns").visible and targets.get_child_count() >= 3 and "Character" in (targets.get_child(0) as Button).text,
		"the COSMETICS tab lists the character and the gear (%d)" % targets.get_child_count())
	var guns: Array = tab.targets().filter(func(each: Variant) -> bool: return each is RefCounted and each.is_gun() and each.data.id == "ak_74n")
	var gun: RefCounted = guns[0]
	var index: int = tab.targets().find(gun)
	(targets.get_child(index) as Button).pressed.emit()
	await frames(2)
	check(_find(tab, "TargetTitle").text == gun.data.display_name.to_upper() and _find(tab, "Slot_sticker") != null and _find(tab, "Slot_charm") != null,
		"an AK picked: its SKIN, STICKER and CHARM slots")
	check(_find(tab, "Skin_core_ash_camo") != null and _find(tab, "Skin_core_patrol_green") != null and _find(tab, "Skin_core_smiley") == null,
		"the skins that fit its skin slot are listed")
	(_find(tab, "Skin_core_ash_camo") as Button).pressed.emit()
	(_find(tab, "PreviewButton") as Button).pressed.emit()
	await frames(2)
	var model: Node3D = _find(tab, "SkinModel")
	check(model != null and tab.previewing == "core_ash_camo" and gun.cosmetics.is_empty(), "PREVIEW shows it on the model without applying it")
	var view: Control = _find(tab, "Preview3D")
	var yaw: float = tab.yaw
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	view.gui_input.emit(press)
	var drag := InputEventMouseMotion.new()
	drag.relative = Vector2(80, 0)
	drag.button_mask = MOUSE_BUTTON_MASK_LEFT
	view.gui_input.emit(drag)
	press.pressed = false
	view.gui_input.emit(press)
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	var zoom: float = tab.zoom
	view.gui_input.emit(wheel)
	check(absf(tab.yaw - yaw) > 0.5 and tab.zoom < zoom, "a drag turns the model, the wheel zooms")
	(_find(tab, "ApplyButton") as Button).pressed.emit()
	await frames(2)
	check(gun.cosmetics.get("skin", {}).get("id", "") == "core_ash_camo" and not cos.in_collection("core_ash_camo"), "APPLY puts Ash Camo on the AK")
	(_find(tab, "Slot_sticker") as Button).pressed.emit()
	await frames(1)
	(_find(tab, "Skin_core_smiley") as Button).pressed.emit()
	(_find(tab, "ApplyButton") as Button).pressed.emit()
	await frames(2)
	check(gun.cosmetics.get("sticker", {}).get("id", "") == "core_smiley", "a sticker on its own slot")
	(_find(tab, "RemoveButton") as Button).pressed.emit()
	await frames(2)
	check(not gun.cosmetics.has("sticker") and cos.in_collection("core_smiley") and gun.cosmetics.has("skin"), "REMOVE takes the sticker off, the skin stays")
	(targets.get_child(0) as Button).pressed.emit()
	await frames(2)
	(_find(tab, "Skin_core_taiga_fatigues") as Button).pressed.emit()
	(_find(tab, "ApplyButton") as Button).pressed.emit()
	await frames(2)
	check(cos.outfit() == "core_taiga_fatigues", "the character wears the BEAR outfit")
	(_find(tab, "SkinsButton") as Button).pressed.emit()
	await frames(3)
	var skins: Node = _find(screen, "SkinsScreen")
	check(skins != null and _find(skins, "Card_core_ash_camo") != null, "COLLECTION opens the skins collection over it")
	var cancel := InputEventAction.new()
	cancel.action = "ui_cancel"
	cancel.pressed = true
	Input.parse_input_event(cancel)
	await frames(3)
	check(not is_instance_valid(skins) and tab.visible, "Esc closes it back to the tab")
	cos.remove(gun, "skin")
	cos.wear_outfit("")


func _character() -> void:
	section("CHARACTER")
	var screen := await _open("CharacterButton")
	check(screen != null and screen.scene_file_path == "res://ui/character_screen.tscn", "CHARACTER opens")
	check(_find(screen, "XpBar") != null and _find(screen, "ScavKarma") != null and _find(screen, "StashCount") != null, "it shows experience, karma and the stash")
	var xp_text: Label = _find(screen, "XpText")
	check(xp_text != null and "more for level %d" % (gs.level + 1) in xp_text.text, "and what the next level takes (%s)" % (xp_text.text if xp_text else "none"))
	var skill_rows: Array = _find(screen, "SkillsList").get_children()
	var endurance: Node = _find(screen, "Skill_endurance")
	check(skill_rows.size() == 16 and endurance != null and _find(endurance, "Progress") is ProgressBar and "sprinting" in (_find(endurance, "Info") as Label).text,
		"SKILLS: 16 skills (Dodge since E17a), each with its level, a progress bar, its bonus and what trains it")
	check(_find(screen, "SkillsScroll").visible and not _find(screen, "LifetimeScroll").visible, "SKILLS is the tab shown first")
	(_find(screen, "StatsTab") as Button).pressed.emit()
	await frames(2)
	check(_find(screen, "LifetimeScroll").visible and not _find(screen, "SkillsScroll").visible and _find(screen, "Stat_Kills") != null and _find(screen, "Stat_Survival rate") != null,
		"LIFETIME STATS shows the lifetime stats")
	(_find(screen, "SkillsTab") as Button).pressed.emit()
	await frames(2)
	check(_find(screen, "SkillsScroll").visible, "and SKILLS comes back")
	(_find(screen, "CollectionButton") as Button).pressed.emit()
	await frames(3)
	var collection: Node = _find(screen, "CollectionScreen")
	check(collection != null and collection.tab == collection.COLLECTION and not _find(screen, "Margin").visible and _find(collection, "Set_raiders") != null,
		"COLLECTION opens the figure collection over CHARACTER")
	(_find(collection, "BackButton") as Button).pressed.emit()
	await frames(3)
	check(not is_instance_valid(collection) and _find(screen, "Margin").visible, "and BACK returns to CHARACTER")
	await _close(screen, "BackButton", "CHARACTER")


func _hideout() -> void:
	section("HIDEOUT")
	var hideout: GDScript = load("res://scripts/progression/hideout.gd")
	var work: GDScript = load("res://scripts/progression/hideout_work.gd")
	var screen := await _open("HideoutButton")
	var map: Node = _find(screen, "Map") if screen else null
	var rooms: Array = hideout.stations().filter(func(station: Dictionary) -> bool: return _find(map, "Room_" + station.id) is Button)
	check(screen != null and rooms.size() == 15, "HIDEOUT shows the plan with every station as a room")
	var room: Button = _find(map, "Room_generator")
	check("Can be built" in room.text and "Locked" in (_find(map, "Room_bitcoin_farm") as Button).text, "the generator's room says it can be built, the farm's that it's locked")
	room.pressed.emit()
	await frames(2)
	var details: Node = _find(screen, "Details")
	var build: Button = _find(details, "Build")
	check(build != null and not build.disabled and build.text == "BUILD" and _find(details, "Level_3") != null, "its panel shows the upgrade tree with BUILD")
	build.pressed.emit()
	await frames(3)
	check(gs.hideout_state.builds.has("generator") and gs.roubles == 450000 and gs.stash.count_of("fuel_can") == 0, "pressing it starts the generator's build")
	check((_find(screen, "Status") as Label).text == "Done." and _find(details, "BuildCountdown") != null and "Building" in room.text,
		"the panel counts the build down, the room says Building")
	work.now_override = Time.get_unix_time_from_system() + 4.0 * 60.0
	screen._tick()
	await frames(2)
	check(gs.hideout.get("generator", 0) == 1 and _find(details, "FuelGauge") != null and _find(details, "PowerSwitch") != null,
		"four minutes later it's built: the fuel gauge and the switch")
	gs.stash.add(item("fuel_can"))
	screen._refresh()
	await frames(2)
	(_find(details, "AddFuel") as Button).pressed.emit()
	await frames(3)
	check(gs.hideout_state.fuel.size() == 1 and work.has_power() and (_find(details, "FuelGauge") as ProgressBar).value > 0.4
		and (_find(screen, "Power") as Label).text.begins_with("POWER ON"), "ADD FUEL CAN fills a slot: power on, the gauge up")
	(_find(details, "PowerSwitch") as CheckButton).button_pressed = false
	await frames(3)
	check(not work.has_power() and (_find(screen, "Power") as Label).text.begins_with("NO POWER"), "the switch turns the generator off")
	(_find(details, "PowerSwitch") as CheckButton).button_pressed = true
	await frames(3)
	(_find(map, "Room_medstation") as Button).pressed.emit()
	await frames(2)
	var hand: Button = _find(details, "HandOver_bandage")
	check(hand != null and not hand.disabled, "the Medstation's bandages have HAND OVER")
	hand.pressed.emit()
	await frames(3)
	check(hideout.handed(hideout.find("medstation"), "bandage") == 2 and "2 / 2 in" in (_find(_find(details, "HandOver_bandage").get_parent(), "Count") as Label).text,
		"handing over shows 2 / 2")
	(_find(details, "Build") as Button).pressed.emit()
	await frames(3)
	work.now_override += 6.0 * 60.0
	screen._tick()
	await frames(2)
	gs.stash.add(item("duct_tape"))
	screen._refresh()
	await frames(2)
	(_find(details, "Craft_medkit") as Button).pressed.emit()
	await frames(3)
	check(work.queue(hideout.find("medstation")).size() == 1 and _find(details, "Queue_0") != null and "Crafting" in (_find(map, "Room_medstation") as Button).text,
		"CRAFT queues the medkit: the queue counts it down, the room says Crafting")
	var medkits: int = gs.stash.count_of("ai2_medkit")
	work.now_override += 6.0 * 60.0
	screen._tick()
	await frames(2)
	check("READY" in (_find(map, "Room_medstation") as Button).text and _find(details, "Collect") != null, "done: the room says it's ready, the panel has COLLECT")
	(_find(details, "Collect") as Button).pressed.emit()
	await frames(3)
	check(gs.stash.count_of("ai2_medkit") == medkits + 1, "COLLECT puts the medkit in the stash")
	(_find(screen, "DecorButton") as Button).pressed.emit()
	await frames(2)
	gs.stash.add(item("toilet_paper"))
	gs.stash.add(item("toilet_paper"))
	gs.stash.add(item("duct_tape"))
	screen._refresh()
	await frames(2)
	(_find(details, "Buy_poster_wall") as Button).pressed.emit()
	await frames(3)
	check(gs.hideout_state.cosmetics == ["poster_wall"], "DECOR buys the poster wall (%s)" % (_find(screen, "Status") as Label).text)
	work.now_override = -1.0
	await _close(screen, "BackButton", "HIDEOUT")


## The Slot Machine (DESIGN.md §6.7): its room in HIDEOUT, OPEN THE MACHINE, SPIN with the reels turning
## and SKIP, the result card, SPIN ×10 with its row of ten, ODDS, the pity line, not enough Drip, and the
## skins collection (SKINS): owned in colour, missing as silhouettes, a kind filter.
func _slot_machine() -> void:
	section("SLOT MACHINE")
	var screen := await _open("HideoutButton")
	var room: Button = _find(_find(screen, "Map"), "Room_slot_machine")
	gs.drip = 1500
	room.pressed.emit()
	await frames(2)
	check(room != null and _find(screen, "OpenSlots") != null and _find(screen, "OpenSkins") != null, "the Slot Machine's room opens its panel")
	(_find(screen, "OpenSlots") as Button).pressed.emit()
	await frames(3)
	var machine: Node = _find(screen, "SlotMachineScreen")
	check(machine != null and (_find(machine, "Drip") as Label).text == "1,500 Drip" and "within 80 spins" in (_find(machine, "Pity") as Label).text,
		"OPEN THE MACHINE: the Drip and the pity line")
	(_find(machine, "SpinButton") as Button).pressed.emit()
	await frames(10)
	var reel: Control = _find(machine, "Reel3")
	check(machine.animating and gs.drip == 1400 + int(gs.cosmetics.last[0].drip) and gs.cosmetics.spins == 1 and (_find(machine, "SkipButton") as Button).visible,
		"SPIN: paid and saved at once, the reels turn")
	(_find(machine, "SkipButton") as Button).pressed.emit()
	await frames(3)
	var first: Dictionary = gs.cosmetics.last[0]
	check(not machine.animating and (_find(machine, "ResultName") as Label).text == str(load("res://scripts/data/skin_table.gd").find(first.skin).name)
		and _find(_find(machine, "ResultCard"), "SkinModel") != null and is_equal_approx(reel.reel_at, round(reel.reel_at)), "SKIP lands the reels and shows the result card")
	(_find(machine, "SpinTenButton") as Button).pressed.emit()
	await frames(2)
	(_find(machine, "SkipButton") as Button).pressed.emit()
	await frames(3)
	check(_find(machine, "TenRow").get_child_count() == 10 and gs.cosmetics.spins == 11, "SPIN ×10: ten results in a row")
	(_find(machine, "OddsButton") as Button).pressed.emit()
	await frames(1)
	check((_find(machine, "OddsPanel") as Control).visible, "ODDS shows the table")
	gs.drip = 50
	machine.refresh()
	check((_find(machine, "SpinButton") as Button).disabled and (_find(machine, "SpinTenButton") as Button).disabled, "50 Drip: no spin")
	(_find(machine, "BackButton") as Button).pressed.emit()
	await frames(3)
	check(not is_instance_valid(machine) and get_root().gui_get_focus_owner() == _find(screen, "OpenSlots"), "BACK returns to the hideout, focus on the button")
	(_find(screen, "OpenSkins") as Button).pressed.emit()
	await frames(3)
	var skins: Node = _find(screen, "SkinsScreen")
	var table: GDScript = load("res://scripts/data/skin_table.gd")
	var owned_id: String = gs.cosmetics.owned.keys()[0]
	var missing_id: String = table.skins().filter(func(skin: Dictionary) -> bool: return not gs.cosmetics.owned.has(skin.id))[0].id
	var cards: Array = skins.find_children("Card_*", "PanelContainer", true, false)
	check(cards.size() == table.skins().size() and _find(_find(skins, "Card_" + owned_id), "Swatch") != null
		and _find(_find(skins, "Card_" + missing_id), "Silhouette") != null and (_find(_find(skins, "Card_" + missing_id), "State") as Label).text == "Missing",
		"SKINS: every skin (%d), owned in colour, missing as silhouettes" % cards.size())
	var filter: OptionButton = _find(skins, "KindFilter")
	var charm: int = table.KINDS.find("charm") + 1
	filter.select(charm)
	filter.item_selected.emit(charm)
	await frames(2)
	cards = skins.find_children("Card_*", "PanelContainer", true, false)
	check(not cards.is_empty() and cards.all(func(card: Node) -> bool: return table.find(str(card.name).trim_prefix("Card_")).kind == "charm"),
		"the kind filter shows charms only (%d)" % cards.size())
	(_find(skins, "BackButton") as Button).pressed.emit()
	await frames(2)
	gs.drip = 0
	await _close(screen, "BackButton", "HIDEOUT")


## The Collectors Shelf: its panel in HIDEOUT opens the 3D shelf; a figure placed from the stash list,
## a slot picked with a click, a tap and the arrow keys, MOVE to a clicked slot, REMOVE, the wheel, a
## pinch and a drag zooming and panning; the COLLECTION tab with a model, a silhouette and set progress.
func _shelf() -> void:
	section("COLLECTORS SHELF")
	var figures: GDScript = load("res://scripts/progression/figures.gd")
	gs.hideout["collectors_shelf"] = 2
	var fox: RefCounted = item("figure_fox")
	gs.stash.add(fox)
	gs.stash.add(item("figure_rat"))
	var host := await _open("HideoutButton")
	(_find(_find(host, "Map"), "Room_collectors_shelf") as Button).pressed.emit()
	await frames(2)
	var open: Button = _find(host, "OpenShelf")
	check(open != null and not open.disabled and _find(host, "OpenCollection") != null, "the Collectors Shelf's panel has SHELF and COLLECTION")
	open.pressed.emit()
	await frames(4)
	var screen: Node = _find(host, "CollectionScreen")
	check(screen != null and screen.tab == screen.SHELF and _find(screen, "ShelfViewport") is SubViewport and _find(_find(screen, "ShelfWorld"), "Slot_27") != null
		and _find(_find(screen, "ShelfWorld"), "Slot_28") == null and _find(_find(screen, "ShelfWorld"), "Lamp_1") != null, "SHELF: a lit 3D shelf with 28 slots on two boards at level 2")
	(_find(screen, "Place_figure_fox") as Button).pressed.emit()
	await frames(2)
	check(figures.placed(0) == fox and gs.stash.count_of("figure_fox") == 0 and _find(_find(screen, "ShelfWorld"), "Figure_figure_fox") != null,
		"picking the fox from the stash list puts it in slot 1, where its model stands")
	var view: Control = _find(screen, "ShelfView")
	var click := func(slot: int, touch := false) -> void:
		var camera: Camera3D = _find(screen, "Camera")
		var scale := Vector2(_find(screen, "ShelfViewport").size) / view.size
		var at: Vector2 = camera.unproject_position(screen.slot_position(slot) + Vector3(0.0, 0.18, 0.0)) / scale
		if touch:
			var tap := InputEventScreenTouch.new()
			tap.position = at
			tap.pressed = true
			view.gui_input.emit(tap)
			tap = tap.duplicate()
			tap.pressed = false
			view.gui_input.emit(tap)
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = true
		event.position = at
		view.gui_input.emit(event)
	click.call(5)
	await frames(2)
	check(screen.selected == 5 and (_find(screen, "SlotTitle") as Label).text.begins_with("SLOT 6 OF 28"), "a click picks slot 6 (%s)" % (_find(screen, "SlotTitle") as Label).text)
	click.call(9, true)
	await frames(2)
	check(screen.selected == 9, "so does a tap (slot 10)")
	for action: String in ["ui_right", "ui_down", "ui_left"]:
		var key := InputEventAction.new()
		key.action = action
		key.pressed = true
		view.gui_input.emit(key)
	await frames(2)
	check(screen.selected == 9 + 14, "the arrow keys / d-pad step along a board and down to the next (%d)" % screen.selected)
	screen.pick_slot(0)
	await frames(2)
	(_find(screen, "Move") as Button).pressed.emit()
	await frames(2)
	check(screen.moving == 0 and (_find(screen, "Move") as Button).text == "CANCEL MOVE", "MOVE waits for the slot to move to")
	click.call(12)
	await frames(2)
	check(figures.placed(12) == fox and figures.placed(0) == null and screen.moving == -1 and screen.selected == 12, "a click on slot 13 moves the fox there")
	var zoom: float = screen.zoom
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	view.gui_input.emit(wheel)
	check(screen.zoom < zoom, "the wheel zooms in (%.2f from %.2f)" % [screen.zoom, zoom])
	zoom = screen.zoom
	for finger in 2:
		var touch := InputEventScreenTouch.new()
		touch.index = finger
		touch.pressed = true
		touch.position = Vector2(300 + finger * 100, 300)
		view.gui_input.emit(touch)
	var spread := InputEventScreenDrag.new()
	spread.index = 1
	spread.position = Vector2(600, 300)
	view.gui_input.emit(spread)
	check(screen.zoom < zoom, "two fingers spreading apart zoom in (%.2f from %.2f)" % [screen.zoom, zoom])
	for finger in 2:
		var lift := InputEventScreenTouch.new()
		lift.index = finger
		view.gui_input.emit(lift)
	var pan: Vector2 = screen.pan
	var drag := InputEventScreenDrag.new()
	drag.relative = Vector2(-120, 40)
	view.gui_input.emit(drag)
	check(screen.pan != pan, "a one-finger drag pans (%s)" % str(screen.pan))
	(_find(screen, "Remove") as Button).pressed.emit()
	await frames(2)
	check(figures.placed(12) == null and gs.stash.count_of("figure_fox") == 1 and (_find(screen, "Status") as Label).text == "Back in the stash.", "REMOVE puts the fox back in the stash")
	(_find(screen, "Place_figure_rat") as Button).pressed.emit()
	await frames(2)
	(_find(screen, "CollectionTab") as Button).pressed.emit()
	await frames(4)
	var rat: Node = _find(screen, "Card_figure_rat")
	var leshy: Node = _find(screen, "Card_figure_leshy")
	check(rat != null and _find(rat, "Model") != null and (_find(rat, "Name") as Label).text == "The Rat" and "shown" in (_find(rat, "State") as Label).text,
		"COLLECTION: the rat in colour, owned and displayed")
	check(leshy != null and _find(leshy, "Silhouette") != null and (_find(leshy, "Name") as Label).text == "???" and (_find(leshy, "State") as Label).text == "Missing",
		"a figure never owned is a dark silhouette with its name hidden")
	check((_find(_find(screen, "Set_raiders"), "Progress") as Label).text == "Raiders  1 / 6  ·  1 displayed" and (_find(_find(screen, "Set_wildlife"), "Progress") as Label).text == "Wildlife  1 / 6  ·  0 displayed",
		"each set's progress (%s)" % (_find(_find(screen, "Set_raiders"), "Progress") as Label).text)
	check("on while all 6 are displayed" in (_find(_find(screen, "Set_raiders"), "Bonus") as Label).text, "and its bonus, off")
	(_find(screen, "BackButton") as Button).pressed.emit()
	await frames(3)
	check(not is_instance_valid(screen) and _find(host, "Margin").visible, "BACK returns to the hideout")
	await _close(host, "BackButton", "HIDEOUT")


func _traders() -> void:
	section("TRADERS")
	var traders: GDScript = load("res://scripts/data/trader_table.gd")
	var screen := await _open("TradersButton")
	check(screen != null and screen.scene_file_path == "res://ui/traders_screen.tscn", "TRADERS opens")
	var tabs: TabContainer = _find(screen, "Tabs")
	for trader: Dictionary in traders.all():
		(_find(screen, "Trader_" + trader.id) as Button).pressed.emit()  # Draws the trader at once.
		var built := 0
		for tab in tabs.get_tab_count():
			tabs.current_tab = tab  # Draws the tab at once, if it's waiting to be drawn.
			built += 1 if tabs.get_tab_control(tab).get_node("Rows").get_child_count() > 0 else 0
		check((_find(screen, "TraderName") as Label).text == str(trader.name).to_upper() and tabs.visible and tabs.get_tab_count() >= 5
			and built == tabs.get_tab_count(), "%s: all %d tabs build" % [trader.name, tabs.get_tab_count()])
	(_find(screen, "Trader_zoya") as Button).pressed.emit()
	tabs.current_tab = 0
	var row: Node = _find(tabs, "Offer_zoya_nails")
	var buy: Button = row.find_children("*", "Button", false, false)[0] if row else null
	check(buy != null and buy.text == "BUY" and not buy.disabled, "Zoya's nails have a BUY button")
	var before: int = gs.roubles  # What the hideout's builds left.
	buy.pressed.emit()
	await frames(3)
	check(gs.stash.count_of("nails") == 1 and gs.roubles == before - 7500 and (_find(screen, "Status") as Label).text == "Done.", "pressing it buys them")
	tabs.current_tab = tabs.get_node("SELL").get_index()
	var sell_rows: Array = tabs.get_node("SELL/Rows").get_children().filter(func(child: Node) -> bool:
		return child.has_meta("item") and (child.get_meta("item") as RefCounted).data.id == "nails")
	check(sell_rows.size() == 1, "the nails are on Zoya's SELL tab")
	var price: int = load("res://scripts/progression/selling.gd").price("zoya", sell_rows[0].get_meta("item"))
	(sell_rows[0].get_node("SellButton") as Button).pressed.emit()
	await frames(3)
	check(price > 0 and gs.stash.count_of("nails") == 0 and gs.roubles == before - 7500 + price
		and (_find(screen, "Status") as Label).text.begins_with("Sold 1 item to Auntie Zoya"), "its SELL button sells them back (for %d)" % price)
	await _close(screen, "BackButton", "TRADERS")


func _flea() -> void:
	section("FLEA MARKET")
	var flea: GDScript = load("res://scripts/progression/flea_market.gd")
	var stock: GDScript = load("res://scripts/progression/trader_stock.gd")
	var level: int = gs.level
	gs.level = 14
	menu._refresh_profile()
	var button: Button = _find(menu, "FleaButton")
	check(button.disabled and button.text.ends_with("Level 15"), "level 14: FLEA MARKET is locked (\"%s\")" % button.text)
	gs.level = 15
	menu._refresh_profile()
	check(not button.disabled and button.text == "FLEA MARKET", "level 15: it opens")
	stock.now_override = 2_000_000.0
	var screen := await _open("FleaButton")
	check(screen != null and screen.scene_file_path == "res://ui/flea_screen.tscn", "FLEA MARKET opens")
	var tabs: TabContainer = _find(screen, "Tabs")
	check(tabs.get_tab_count() == 3 and tabs.get_tab_title(0) == "BROWSE" and tabs.get_tab_title(1) == "SELL" and tabs.get_tab_title(2) == "MY LISTINGS",
		"tabs BROWSE, SELL and MY LISTINGS")
	var rows: Array = _find(screen, "Listings").get_children().filter(func(row: Node) -> bool: return row.has_meta("listing"))
	check(rows.size() == flea.listings().size() and rows.size() > 50, "BROWSE shows every listing up (%d)" % rows.size())
	var prices := rows.map(func(row: Node) -> int: return flea.price(row.get_meta("listing")))
	var sorted := prices.duplicate()
	sorted.sort()
	check(prices == sorted, "sorted by price, cheapest first")
	(_find(screen, "Sort") as OptionButton).select(1)
	(_find(screen, "Sort") as OptionButton).item_selected.emit(1)
	await frames(2)
	rows = _find(screen, "Listings").get_children().filter(func(row: Node) -> bool: return row.has_meta("listing"))
	var times := rows.map(func(row: Node) -> float: return flea.seconds_left(row.get_meta("listing")))
	var sorted_times := times.duplicate()
	sorted_times.sort()
	check(times == sorted_times, "sorted by time left")
	var target: Dictionary = rows[0].get_meta("listing")
	var search: LineEdit = _find(screen, "Search")
	search.text = target.item.data.display_name
	search.text_changed.emit(search.text)
	var visible := rows.filter(func(row: Node) -> bool: return row.visible)
	check(not visible.is_empty() and visible.all(func(row: Node) -> bool: return row.get_meta("listing").item.data.display_name.contains(target.item.data.display_name))
		and visible.size() < rows.size(), "the search shows only %s (%d rows)" % [target.item.data.display_name, visible.size()])
	search.text = ""
	search.text_changed.emit("")
	var rarity: OptionButton = _find(screen, "Rarity")
	rarity.select(1)
	rarity.item_selected.emit(1)
	check(rows.all(func(row: Node) -> bool: return row.visible == (row.get_meta("listing").item.data.rarity == 0)), "the rarity filter shows only Common listings")
	rarity.select(0)
	rarity.item_selected.emit(0)
	var cost: int = flea.price(target)
	var money: int = gs.roubles
	var buy: Button = rows[0].find_children("*", "Button", false, false)[0]
	check(buy.text == "BUY" and not buy.disabled, "the listing has a BUY button")
	buy.pressed.emit()
	await frames(3)
	check(gs.roubles == money - cost and (_find(screen, "Status") as Label).text.begins_with("Bought ") and flea.find(target.id).is_empty(),
		"BUY charges the price shown (%d) and the listing goes" % cost)
	var watch: RefCounted = item("roler")
	watch.fir = true
	gs.stash.add(watch)
	tabs.current_tab = 1
	screen._fill_all()
	await frames(2)
	var picks: Array = _find(screen, "StashItems").get_children().filter(func(row: Node) -> bool: return row.has_meta("item") and row.get_meta("item") == watch)
	check(picks.size() == 1, "SELL lists the found-in-raid Roler")
	(picks[0].get_node("Pick") as Button).pressed.emit()
	await frames(2)
	var price_box: SpinBox = _find(screen, "AskingPrice")
	check(price_box != null and roundi(price_box.value) == flea.market_price(watch) and (_find(screen, "Fee") as Label).text.begins_with("Fee: ")
		and (_find(screen, "Estimate") as Label).text.begins_with("Sells in"), "the form asks the market price and shows the fee and how fast it sells")
	var asking := roundi(price_box.value)
	var fee: int = flea.listing_fee(watch, asking)
	money = gs.roubles
	(_find(screen, "ListButton") as Button).pressed.emit()
	await frames(3)
	check(gs.roubles == money - fee, "LIST pays the fee (%d)" % fee)
	check(flea.own_listings().size() == 1 and gs.stash.find_holder(watch) == null, "and the Roler is listed")
	stock.now_override = 2_000_000.0 + 3600.0
	screen._tick()
	await frames(2)
	tabs.current_tab = 2
	var mine: Node = _find(screen, "Mine_own_1")
	var collect: Button = mine.find_children("*", "Button", false, false)[0] if mine else null
	check(collect != null and collect.text == "COLLECT" and tabs.get_tab_title(2) == "MY LISTINGS (1)", "an hour later it has sold: COLLECT")
	money = gs.roubles
	collect.pressed.emit()
	await frames(3)
	check(gs.roubles == money + asking and flea.own_listings().is_empty(), "COLLECT pays the asking price (%d)" % asking)
	await _close(screen, "BackButton", "FLEA MARKET")
	var traders := await _open("TradersButton")
	(_find(traders, "FleaButton") as Button).pressed.emit()
	await frames(3)
	var over: Node = _find(traders, "FleaScreen")
	check(over != null and not (_find(traders, "Margin") as Control).visible, "TRADERS opens the flea market over itself")
	(_find(over, "BackButton") as Button).pressed.emit()
	await frames(3)
	check(not is_instance_valid(over) and (_find(traders, "Margin") as Control).visible, "and comes back to TRADERS")
	await _close(traders, "BackButton", "TRADERS")
	stock.now_override = -1.0
	gs.level = level
	menu._refresh_profile()


## ENTER RAID (DESIGN.md §16.3): PMC or Scav, then the loadout check; no map list any more (every raid is
## a descent of generated floors from floor 1, plan E19b: the map step is gone, so this checks the new
## first step instead of the old map list).
func _raid_setup() -> void:
	section("ENTER RAID")
	var screen := await _open("EnterRaidButton")
	check(screen != null and _find(screen, "SideStep").visible and _find(screen, "MapStep") == null and _find(screen, "MapList") == null,
		"ENTER RAID opens on PMC or Scav: no map list, every raid is a descent")
	(_find(screen, "PmcButton") as Button).pressed.emit()
	await frames(2)
	check(_find(screen, "LoadoutStep").visible and _find(screen, "GearGrid").get_child_count() > 0 and screen.find_children("Checks", "Label", true, false)[0].text != "",
		"PMC goes on to the loadout check")
	check((_find(screen, "RaidSummary") as Label).text.begins_with("Floor 1 · Customs Yard") and (_find(screen, "InsureButton") as Button).visible,
		"which says the run starts on floor 1, with INSURE GEAR there as before")
	(_find(screen, "BackButton") as Button).pressed.emit()
	await frames(1)
	check(_find(screen, "SideStep").visible, "BACK steps back to PMC or Scav")
	await _close(screen, "BackButton", "ENTER RAID")


func _settings() -> void:
	section("SETTINGS")
	var screen := await _open("SettingsButton")
	check(screen != null and screen.scene_file_path == "res://ui/settings_menu.tscn" and _find(screen, "ApplyButton") != null, "SETTINGS opens")
	var settings := root.get_node("Settings")
	var missing: Array[String] = []
	for tab: String in settings.SCHEMA:
		for entry: Dictionary in settings.SCHEMA[tab]:
			if entry.type in ["toggle", "choice", "slider"] and _find(screen, "Option_" + entry.key) == null:
				missing.append(entry.key)
	check(missing.is_empty(), "every option has its control%s" % ("" if missing.is_empty() else ": not " + ", ".join(missing)))
	# Q / E (LB / RB) switch tabs and focus lands on the new tab's first control.
	var tabs := _find(screen, "Tabs") as TabContainer
	var next := InputEventAction.new()
	next.action = "ui_tab_next"
	next.pressed = true
	screen._unhandled_input(next)
	await frames(2)
	var focused := screen.get_viewport().gui_get_focus_owner()
	check(tabs.current_tab == 1 and focused != null and tabs.get_current_tab_control().is_ancestor_of(focused), "E goes to the next tab, focus on its first control")
	# Edits through the controls, then APPLY: applied, saved, shown again after reopening.
	var before: Dictionary = settings.values.duplicate(true)
	(_find(screen, "Option_show_fps") as CheckButton).button_pressed = true
	var units := _find(screen, "Option_units") as OptionButton
	for i in units.item_count:
		if units.get_item_metadata(i) == "imperial":
			units.select(i)
			units.item_selected.emit(i)
	(_find(screen, "Option_music") as HSlider).value = 0.25
	check(screen.is_dirty() and settings.get_value("interface", "show_fps") == false, "edits wait for APPLY")
	(_find(screen, "ApplyButton") as Button).pressed.emit()
	var saved: Dictionary = settings.load_settings()
	check(settings.get_value("interface", "show_fps") and settings.get_value("gameplay", "units") == "imperial" and is_equal_approx(settings.get_value("audio", "music"), 0.25)
		and saved.interface.show_fps and saved.gameplay.units == "imperial" and is_equal_approx(saved.audio.music, 0.25), "APPLY applies them and saves settings.cfg")
	await _close(screen, "BackButton", "SETTINGS")
	screen = await _open("SettingsButton")
	check((_find(screen, "Option_show_fps") as CheckButton).button_pressed and (_find(screen, "Option_units") as OptionButton).get_selected_metadata() == "imperial"
		and is_equal_approx((_find(screen, "Option_music") as HSlider).value, 0.25), "reopened, the controls show the saved values")
	await _close(screen, "BackButton", "SETTINGS")
	settings.apply(before)
	settings.save_settings()
	DisplayServer.window_set_size(Vector2i(640, 360))  # APPLY sized the window to the resolution setting.


## The Shooting Range's practice raid played through: loot picked up, a Scav killed, a point of interest
## walked into, out through an extract. Nothing reaches the profile: stash, gear, experience, money,
## explored points, quests (one with kill and extract objectives active), insurance, karma, trick shots.
func _practice_raid() -> void:
	section("Shooting Range practice raid")
	var errors := counter.errors
	var quests: GDScript = load("res://scripts/progression/quest_log.gd")
	gs.hideout["shooting_range"] = 1
	gs.level = maxi(gs.level, 5)
	var line: Array = quests.shown().filter(func(quest: Dictionary) -> bool: return quests.faction_of(quest) != &"")
	for quest: Dictionary in line.slice(0, 2):
		gs.quests[quest.id] = {"state": "active", "progress": quest.objectives.map(func(_objective: Dictionary) -> int: return 0)}
	gs.insurance_pending = [{"due": 1e12, "items": [], "insurer": gs.insurer}]
	var before: Dictionary = gs.to_dict()
	var raid: Dictionary = load("res://scripts/progression/hideout.gd").practice_raid()
	raid.seed = 4
	gs.raid = raid
	change_scene_to_file(MAPS[0][1])
	await frames(3)
	var controller: Node = root.get_tree().get_first_node_in_group("raid_controller")
	var player: Node = controller.player if controller else null
	check(controller != null and controller.is_practice() and player != null, "the practice raid starts on the Test Yard")
	var pickups: Array = root.get_tree().get_nodes_in_group("interactables").filter(func(node: Node) -> bool:
		return node.get_script() == load("res://scripts/world/loot_pickup.gd") and node.item != null)
	# Loose loot is rolled unseeded: pick up the first piece the copied gear has room for where a pickup
	# goes (Inventory.add() fills ammo_grids(): never the secure container). Counted by its id, since a
	# stack of rounds can merge into one already carried.
	var fits: Array = pickups.filter(func(node: Node) -> bool:
		return player.inventory.ammo_grids().any(func(grid: RefCounted) -> bool: return grid.has_room_for(node.item)))
	var picked: RefCounted = fits[0].item if not fits.is_empty() else null
	var held := func(id: String) -> int:  # Anywhere on you: "Auto-equip on pickup" may have put gear in its slot.
		return player.inventory.all_items().reduce(func(total: int, piece: RefCounted) -> int: return total + (piece.count if piece.data.id == id else 0), 0)
	var carried: int = held.call(picked.data.id) if picked else 0
	var amount: int = picked.count if picked else 0
	if picked:
		fits[0].interact(player)
	check(picked != null and held.call(picked.data.id) == carried + amount, "loot is picked up (%s)" % (picked.data.display_name if picked else "none on the map that fits"))
	var scav_side: int = load("res://scripts/actors/actor.gd").Side.SCAV
	var scavs: Array = root.get_tree().get_nodes_in_group("bots").filter(func(bot: Node) -> bool: return not bot.is_dead and bot.side == scav_side)
	for bot: Node in root.get_tree().get_nodes_in_group("bots"):
		bot.ai_enabled = false  # Nobody shoots back while the test walks to the extract.
	if not scavs.is_empty():
		var hit: Dictionary = scavs[0].take_blow(10000.0, player, "melee", "Test", scavs[0].chest_point())
		player.on_hit_landed(scavs[0], 10000.0, scavs[0].chest_point(), hit)
	check(not scavs.is_empty() and scavs[0].is_dead and controller.kill_list.size() == 1 and controller.xp > 0,
		"a Scav is killed: on the kill list, experience counted in the raid (%d)" % (controller.xp if controller else 0))
	var poi: Node = root.get_tree().get_nodes_in_group("pois").filter(func(node: Node) -> bool: return not node.entry().is_empty())[0]
	player.global_position = poi.global_position
	await wait(0.6)
	check(poi.poi_id in controller.visited_pois, "a point of interest is walked into (%s)" % poi.poi_id)
	var zones: Array = root.get_tree().get_nodes_in_group("extract_zones").filter(func(zone: Node) -> bool: return zone.block_reason(player) == "")
	check(not zones.is_empty(), "an extract is open")
	if not zones.is_empty():
		player.global_position = zones[0].global_position
	var waited := 0.0
	while controller.outcome == null and waited < 12.0:
		await wait(0.5)
		waited += 0.5
	var outcome: RefCounted = controller.outcome
	check(outcome != null and outcome.survived() and outcome.xp == 0, "out through %s: survived, no experience" % (outcome.extract_name if outcome else "nothing"))
	var after: Dictionary = gs.to_dict()
	for key: String in ["level", "xp", "roubles", "dollars", "drip", "trick_shots", "trader_loyalty", "inventory", "skills", "quests", "explored",
			"insurance_pending", "scav"]:
		check(str(after.profile[key]) == str(before.profile[key]), "the profile's %s is untouched" % key)
	# The metabolism clock moves on in real time (out-of-raid recovery); energy and water don't change.
	check(after.profile.metabolism.energy == before.profile.metabolism.energy and after.profile.metabolism.hydration == before.profile.metabolism.hydration,
		"energy and water are untouched")
	check(str(after.stash) == str(before.stash), "the stash is untouched")
	check(counter.errors == errors, "no errors in the practice raid%s" % ("" if counter.errors == errors else ": %d, first %s" % [counter.errors - errors, counter.first]))
	gs.raid = {}


## Runs `raid` on `scene` for `seconds` of game time.
func _raid(raid: Dictionary, scene: String, seconds: float) -> void:
	var what := "%s raid on %s" % [raid.side.to_upper(), raid.map]
	section(what)
	var errors := counter.errors
	gs.raid = raid
	change_scene_to_file(scene)
	await frames(3)
	var bots: Array = root.get_tree().get_nodes_in_group("actors").filter(func(actor: Node) -> bool: return "ai_enabled" in actor)
	check(current_scene != null and current_scene.scene_file_path == scene, "%s starts" % what)
	check(not bots.is_empty() and bots.all(func(bot: Node) -> bool: return bot.ai_enabled), "with %d AI bots, their AI on" % bots.size())
	await wait(RENDERED)
	RenderingServer.render_loop_enabled = false
	await wait(seconds - RENDERED * 2.0)
	RenderingServer.render_loop_enabled = true
	await wait(RENDERED)
	check(current_scene != null and current_scene.scene_file_path == scene, "it is still running after %d s" % seconds)
	check(counter.errors == errors, "no errors in %d s of %s%s" % [seconds, what, "" if counter.errors == errors else ": %d, first %s" % [counter.errors - errors, counter.first]])
	if raid.side == "pmc" and raid.map == "test_yard":
		await _raid_quest_log()


## In a raid: the HUD tracker lists the tracked quest, and the pause menu's QUESTS opens the log
## read-only (no ACCEPT or TURN IN), live progress shown.
func _raid_quest_log() -> void:
	var hud := _find(current_scene, "QuestTracker") as VBoxContainer
	await wait(0.6)
	check(hud != null and hud.visible and hud.get_children().any(func(label: Node) -> bool: return label.text == "YARD SWEEP"),
		"the HUD tracker shows the tracked Yard Sweep's raid objectives")
	await _hud_layout()
	var pause := _find(current_scene, "PauseMenu")
	pause.open()
	(_find(pause, "QuestsButton") as Button).pressed.emit()
	await frames(3)
	var log := _find(pause, "QuestsScreen")
	check(log != null and log.raid != null and _find(log, "AcceptButton") == null and _find(log, "TurnInButton") == null,
		"the pause menu's QUESTS opens the log, read-only in a raid")
	if log:
		(_find(log, "BackButton") as Button).pressed.emit()
		await frames(3)
	pause.close()


## The HUD (DESIGN.md §13.9): every part shown at once, at 1920 x 1080 and in a 1280 x 720 window, at
## the default HUD scale and the largest: inside the screen, clear of the play area's middle third, the
## top-centre and bottom-centre rows apart; the compass's heading turns with the player and its markers
## sit on the bearings of a tracked quest's place and of the extracts you know.
func _hud_layout() -> void:
	section("HUD layout and compass")
	var hud := _find(current_scene, "HUD")
	var player: Node = root.get_tree().get_first_node_in_group("raid_controller").player
	var settings := root.get_node("Settings")
	hud.show_message("Can't roll: overweight", 5.0)
	hud.show_quest_toast("Kill Scavs: 1 / 3", false)
	hud.show_skill_toast("STRENGTH 3")
	hud.show_loot_toast(db.get_item("bandage"), 2)
	hud.announce("CORNER SHOP", "NEW AREA")
	var parts: Dictionary = hud.layout_parts()
	for name: String in ["ExtractCountdown", "TrickReady", "UseLabel"]:
		(parts[name] as Label).text = "EXTRACTING  7.0"
	check(parts.keys().all(func(name: String) -> bool: return parts[name] is Control), "the HUD has its parts: %s" % ", ".join(parts.keys()))
	var scale_before: float = settings.get_value("interface", "hud_scale")
	for window: Vector2i in [Vector2i(1920, 1080), Vector2i(1280, 720)]:
		DisplayServer.window_set_size(window)
		for hud_scale: float in [1.0, 1.5]:
			settings.values.interface.hud_scale = hud_scale  # Only the HUD listens: the window keeps its test size.
			settings.applied.emit()
			await frames(4)
			var screen: Rect2 = root.get_visible_rect()
			var middle := Rect2(screen.position + screen.size / 3.0, screen.size / 3.0)
			var outside: Array[String] = []
			var central: Array[String] = []
			for name: String in parts:
				var rect := _screen_rect(parts[name])
				if not screen.grow(-8.0).encloses(rect):
					outside.append("%s %s" % [name, rect])
				if rect.intersects(middle):
					central.append("%s %s" % [name, rect])
			check(outside.is_empty(), "%dx%d, HUD scale %d%%: every part inside the screen%s" % [window.x, window.y, roundi(hud_scale * 100.0),
				"" if outside.is_empty() else ": not " + ", ".join(outside)])
			check(central.is_empty(), "%dx%d, HUD scale %d%%: nothing over the middle third%s" % [window.x, window.y, roundi(hud_scale * 100.0),
				"" if central.is_empty() else ": " + ", ".join(central)])
			for row: Array in [["Compass", "PoiLabel", "SkillToast", "QuestToast"], ["UseLabel", "UseBar", "ExtractCountdown", "TrickReady", "Prompt", "Message"]]:
				var clash := ""
				for i in row.size() - 1:
					if _screen_rect(parts[row[i]]).end.y > _screen_rect(parts[row[i + 1]]).position.y + 0.5:
						clash = "%s runs into %s" % [row[i], row[i + 1]]
				check(clash == "", "%dx%d: %s each have their own row%s" % [window.x, window.y, ", ".join(row), "" if clash == "" else ": " + clash])
	settings.values.interface.hud_scale = scale_before
	settings.applied.emit()
	DisplayServer.window_set_size(Vector2i(640, 360))
	# The compass: heading from the facing; markers on the bearings of a tracked place and the known extracts.
	var compass: Control = parts.Compass
	var turned := []
	player.set_physics_process(false)  # Nothing turns the body back toward the reticle meanwhile.
	player.set_process(false)
	for facing: Vector3 in [Vector3.FORWARD, Vector3.RIGHT, Vector3.BACK, Vector3.LEFT]:
		player.look_at(player.global_position + facing, Vector3.UP)
		player.aim_point = player.global_position + facing * 5.0  # The compass follows the reticle while there is one.
		await frames(2)
		turned.append(roundi(compass.heading) % 360)
	player.set_physics_process(true)
	player.set_process(true)
	check(turned == [0, 90, 180, 270], "the compass turns with the player: north, east, south, west read %s" % str(turned))
	check(compass.heading_text() == "W 270", "and reads W 270 facing west (%s)" % compass.heading_text())
	var quests: GDScript = load("res://scripts/progression/quest_log.gd")
	var saved_quests: Dictionary = gs.quests.duplicate(true)
	var saved_tracked: Array[String] = gs.quest_tracked.duplicate()
	gs.quests["zoya_shopkeeping"] = {"state": "active", "progress": [0, 0, 0]}
	gs.quest_tracked.assign(["zoya_shopkeeping"])
	compass.refresh_markers()
	var shop: Node = root.get_tree().get_nodes_in_group("pois").filter(func(poi: Node) -> bool: return poi.poi_id == "corner_shop")[0]
	var want: float = compass.bearing(player.global_position, shop.global_position)
	var quest_marks: Array = compass.markers.filter(func(mark: Dictionary) -> bool: return mark.kind == "quest")
	check(quests.tracked() == ["zoya_shopkeeping"] and quest_marks.any(func(mark: Dictionary) -> bool: return absf(mark.bearing - want) < 0.5),
		"a tracked quest's place is marked on its bearing (%d°): %s" % [roundi(want), str(quest_marks.map(func(mark: Dictionary) -> int: return roundi(mark.bearing)))])
	var raid: Node = root.get_tree().get_first_node_in_group("raid_controller")
	var known: Array = raid.available_extracts().filter(func(zone: Node) -> bool: return zone.status_state(player) != "unknown")
	var extract_marks: Array = compass.markers.filter(func(mark: Dictionary) -> bool: return mark.kind == "extract")
	check(not known.is_empty() and extract_marks.size() == known.size() and known.all(func(zone: Node) -> bool:
		return extract_marks.any(func(mark: Dictionary) -> bool: return mark.name == zone.extract_name and absf(mark.bearing - compass.bearing(player.global_position, zone.global_position)) < 0.5)),
		"each extract you know is marked on its bearing (%d), none you don't" % extract_marks.size())
	gs.quests = saved_quests
	gs.quest_tracked.assign(saved_tracked)
	compass.refresh_markers()
	# Picking up off the ground: a loot toast in the item's rarity colour; "Auto-equip on pickup" puts gear in
	# an empty slot, and with it off the same gear goes in the bag.
	var cover: RefCounted = player.inventory.unequip("face_cover")
	var toasts: Node = _find(hud, "LootToasts")
	var shemagh: RefCounted = item("shemagh")
	check(player.pick_up(shemagh) and player.inventory.equipment.face_cover == shemagh, "auto-equip on pickup puts a face cover in its empty slot")
	var toast: Label = toasts.get_child(toasts.get_child_count() - 1)
	check(toast.text.begins_with("+ " + shemagh.data.display_name) and toast.get_meta(&"rarity") == shemagh.data.rarity
		and toast.get_theme_color("font_color") == load("res://scripts/ui/palette.gd").item_name_color(shemagh), "a loot toast names it in its rarity colour: %s" % toast.text)
	player.inventory.unequip("face_cover")
	settings.values.gameplay.auto_equip = false
	var second: RefCounted = item("shemagh")
	check(player.pick_up(second) and player.inventory.equipment.face_cover == null and player.inventory.holder_of(second) != null,
		"with auto-equip off it goes in the bag")
	player.inventory.remove_item(second)
	settings.values.gameplay.auto_equip = true
	if cover:
		player.inventory.equip("face_cover", cover)


## A HUD control's rectangle on the screen, with its scale.
func _screen_rect(control: Control) -> Rect2:
	var xform := control.get_global_transform()
	return Rect2(xform.origin, control.size * xform.get_scale())


## The item views on `screen` (DESIGN.md §6.2): each ItemCell draws its item in the rarity colour
## (ItemDraw); where a name stands beside it (a trader, flea, barter, hideout, quest or reward row), that
## name carries the item's rarity and its colour (Palette.paint_item()). {"count", "bad": [item names]}.
func _item_views(screen: Node) -> Dictionary:
	var palette: GDScript = load("res://scripts/ui/palette.gd")
	var cell_script: GDScript = load("res://scripts/ui/inventory/item_cell.gd")
	var bad: Array[String] = []
	var count := 0
	for cell: Node in screen.find_children("*", "Control", true, false).filter(func(node: Node) -> bool: return node.get_script() == cell_script):
		if cell.item == null or cell.get_parent() == null:
			continue
		var names: Array = cell.get_parent().find_children("*", "Label", true, false).filter(func(label: Label) -> bool:
			return label.text.begins_with(cell.item.data.display_name) or label.text.begins_with("Worn " + cell.item.data.display_name))
		if names.is_empty():
			continue  # A cell on its own (an icon row, the raid result's loot): ItemDraw colours it.
		count += 1
		var want: Color = palette.item_name_color(cell.item)
		var painted := false
		for label: Label in names:
			painted = painted or (label.get_meta(&"rarity", -1) == cell.item.data.rarity and Color(label.get_theme_color("font_color"), 1.0) == want)
		if not painted:
			bad.append(cell.item.data.display_name)
	return {"count": count, "bad": bad}


## A descent through the menu (plan E19b): ENTER RAID > PMC > the loadout check > READY, the loading
## screen and floor 1 with the AI on; the game "crashes" (the save as it was at the floor's entry loaded
## into a fresh main menu): RESUME / ABANDON in a modal dialog that Esc doesn't close, RESUME back to the
## same floor with the floor-entry gear; crashing again, ABANDON: killed in action and the summary.
func _descent_run() -> void:
	section("A descent from ENTER RAID; RESUME and ABANDON after a crash")
	var errors := counter.errors
	change_scene_to_file("res://ui/main_menu.tscn")
	await frames(5)
	menu = current_scene
	var screen := await _open("EnterRaidButton")
	(_find(screen, "PmcButton") as Button).pressed.emit()
	await frames(2)
	var carried: int = gs.inventory.all_items().size()
	(_find(screen, "NextButton") as Button).pressed.emit()
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("user://savegame.json"))
	check(saved.profile.run.has("seed") and int(saved.profile.run.floor) == 1 and current_scene is not Node3D, "READY saves the run's seed before the floor is built")
	var floor_scene := "res://maps/floor.tscn"
	for i in 600:
		await process_frame
		if current_scene and current_scene.scene_file_path == floor_scene and current_scene.is_node_ready():
			break
	var level := current_scene
	check(level != null and level.scene_file_path == floor_scene and level.plan.floor_number == 1 and level.plan.run_seed == int(saved.profile.run.seed),
		"the loading screen, then floor 1 of the run")
	await wait(RENDERED)
	RenderingServer.render_loop_enabled = false
	await wait(6.0)
	RenderingServer.render_loop_enabled = true
	await wait(RENDERED)
	check(current_scene == level and counter.errors == errors, "6 s on floor 1 with the AI on, no errors%s" % ("" if counter.errors == errors else ": %s" % counter.first))
	# The game closes mid-run: the next start loads the save made at the floor's entry.
	await _crash()
	var dialog := _find(menu, "ResumeDialog") as AcceptDialog
	check(dialog != null and dialog.visible and dialog.exclusive and "Floor 1 · Customs Yard" in dialog.dialog_text and not _find(menu, "ScreenHost").get_child_count(),
		"the next start asks first: RESUME or ABANDON the run cut short on floor 1")
	check(dialog != null and dialog.get_ok_button().has_focus() and _find(dialog, "AbandonButton") != null, "focus on RESUME, ABANDON beside it")
	var escape := InputEventAction.new()
	escape.action = "ui_cancel"
	escape.pressed = true
	Input.parse_input_event(escape)
	await frames(3)
	check(dialog.visible and gs.run.has("seed"), "Esc doesn't dismiss it: the run still needs an answer")
	dialog.get_ok_button().pressed.emit()
	for i in 600:
		await process_frame
		if current_scene and current_scene.scene_file_path == floor_scene and current_scene.is_node_ready():
			break
	level = current_scene
	var player: Node = level.get_node("Player") if level else null
	check(level != null and level.scene_file_path == floor_scene and level.plan.floor_number == 1 and level.plan.run_seed == int(saved.profile.run.seed)
		and player.inventory.all_items().size() == carried, "RESUME: the same floor of the same run, with the gear you entered it with")
	await wait(0.5)
	await _crash()
	dialog = _find(menu, "ResumeDialog") as AcceptDialog
	(_find(dialog, "AbandonButton") as Button).pressed.emit()
	await frames(3)
	var summary := _find(menu, "AbandonSummary")
	check(summary != null and (_find(summary, "Title") as Label).text == "KILLED IN ACTION" and "abandoned" in (_find(summary, "Subtitle") as Label).text
		and gs.run.is_empty() and gs.inventory.equipment.armor == null and gs.inventory.equipment.secure != null,
		"ABANDON: killed in action (the secure container kept), then the summary")
	(_find(summary, "MenuButton") as Button).pressed.emit()
	await frames(5)
	check(counter.errors == errors, "no errors in the descent%s" % ("" if counter.errors == errors else ": %d, first %s" % [counter.errors - errors, counter.first]))


## Simulates the game closing mid-run and starting again: the save (made at the floor's entry) loaded
## into a fresh main menu.
func _crash() -> void:
	paused = false
	gs.raid = {}
	gs.faction = gs.Faction.NONE
	change_scene_to_file("res://ui/main_menu.tscn")
	await frames(5)
	menu = current_scene
