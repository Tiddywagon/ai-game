extends MenuScreen
## ENTER RAID flow (DESIGN.md §16.3): PMC or Scav, then a loadout check (with INSURE GEAR for a PMC:
## Insurance, and EDIT LOADOUT, which opens the LOADOUT screen over the check and comes back to it with
## the loadout refreshed), then the loading screen and the descent's first floor (FloorRun: a PMC starts
## on floor 1, a Scav on a seeded floor 1-4; the run's seed is saved before the floor is built). Back (or
## Esc / B) steps back; from PMC or Scav it returns to the main menu.
## A Scav run (ScavRuns): SCAV is off while the cooldown runs
## ("Scav ready in 12:30", counting down), the loadout check shows this cycle's kit (rolled once a cycle,
## by your karma's kit tier: saved), and READY starts the cooldown and saves.

enum Step { SIDE, LOADOUT }

const LOADING_SCENE := "res://ui/loading_screen.tscn"
const LOADOUT_SCENE := preload("res://ui/loadout_screen.tscn")
const WARNING_COLOR := UiTheme.AMBER

var _step := Step.SIDE
var _side := "pmc"
var _loadout: Inventory
var _insure: Button
var _insure_note: Label
## Who insures your gear (Insurance.insurers(): Bulat cheap and slow, Doc Vera dearer and faster).
var _insurer: OptionButton
## EDIT LOADOUT, and the LOADOUT screen while it's open over the check.
var _edit: Button
var _loadout_screen: LoadoutScreen
## Counts the Scav cooldown down on the SCAV button, every second.
var _scav_timer: Timer

@onready var _steps: Array[Control] = [%SideStep, %LoadoutStep]
@onready var _step_labels: Array[Label] = [%SideStepLabel, %LoadoutStepLabel]
@onready var _next: Button = %NextButton


func _ready() -> void:
	var side_group := ButtonGroup.new()
	for button: Button in [%PmcButton, %ScavButton]:
		button.toggle_mode = true
		button.button_group = side_group
	%PmcButton.pressed.connect(_choose_side.bind("pmc"))
	%ScavButton.pressed.connect(_choose_side.bind("scav"))
	%PmcButton.focus_entered.connect(_choose_side.bind("pmc", false))
	%ScavButton.focus_entered.connect(_choose_side.bind("scav", false))
	%BackButton.pressed.connect(_on_cancel)
	_next.pressed.connect(_on_next)
	_edit = Button.new()
	_edit.name = "EditLoadoutButton"
	_edit.text = "EDIT LOADOUT"
	_edit.tooltip_text = "Change your gear: the LOADOUT screen, with the stash beside you"
	_edit.custom_minimum_size = Vector2(0, 44)
	_edit.pressed.connect(open_loadout)
	%GearGrid.get_parent().add_child(_edit)
	_scav_timer = Timer.new()
	_scav_timer.name = "ScavTimer"
	_scav_timer.wait_time = 1.0
	_scav_timer.timeout.connect(_update_scav_button)
	add_child(_scav_timer)
	_scav_timer.start()
	_update_scav_button()
	_insurer = OptionButton.new()
	_insurer.name = "InsurerPicker"
	_insurer.custom_minimum_size = Vector2(0, 40)
	for each: Dictionary in Insurance.insurers():
		_insurer.add_item("Insure with %s" % Insurance.insurer_text(each.id))
		_insurer.set_item_metadata(_insurer.item_count - 1, each.id)
	_insurer.item_selected.connect(_pick_insurer)
	%GearGrid.get_parent().add_child(_insurer)
	_insure = Button.new()
	_insure.name = "InsureButton"
	_insure.custom_minimum_size = Vector2(0, 44)
	_insure.pressed.connect(_insure_gear)
	%GearGrid.get_parent().add_child(_insure)
	_insure_note = Label.new()
	_insure_note.theme_type_variation = &"DimLabel"
	_insure_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_insure_note.custom_minimum_size.x = 560
	%GearGrid.get_parent().add_child(_insure_note)
	_show_step(Step.SIDE)


func _on_cancel() -> void:
	if _step == Step.SIDE:
		close()
	else:
		_show_step((_step - 1) as Step)


func _on_next() -> void:
	match _step:
		Step.SIDE:
			_show_step(Step.LOADOUT)
		Step.LOADOUT:
			_start_raid()


func _show_step(step: Step) -> void:
	_step = step
	for i in _steps.size():
		_steps[i].visible = i == step
		_step_labels[i].theme_type_variation = &"AccentLabel" if i == step else &"DimLabel"
	_next.text = "READY" if step == Step.LOADOUT else "NEXT"
	_next.disabled = false
	match step:
		Step.SIDE:
			_update_scav_button()
			(%PmcButton if _side == "pmc" else %ScavButton).grab_focus.call_deferred()
		Step.LOADOUT:
			if _side == "scav":
				var rolled := GameState.scav_kit == null
				_loadout = GameState.scav_loadout()
				if rolled:
					SaveManager.save_game()  # This cycle's kit: backing out or quitting doesn't roll another.
			else:
				_loadout = GameState.pmc_loadout()
			_show_loadout()
			_next.grab_focus.call_deferred()


## The SCAV button: off with "Scav ready in 12:30" while the cooldown runs (ScavRuns.side_text()); on
## again once it's over. On cooldown with SCAV picked, PMC is picked instead.
func _update_scav_button() -> void:
	var button: Button = %ScavButton
	var text := ScavRuns.side_text()
	if button.text != text:
		button.text = text
	button.disabled = not ScavRuns.is_ready()
	if button.disabled and _side == "scav":
		_side = "pmc"
		%PmcButton.set_pressed_no_signal(true)
		if _step == Step.LOADOUT:
			_show_step(Step.SIDE)


func _choose_side(side: String, advance := true) -> void:
	if side == "scav" and not ScavRuns.is_ready():
		return
	_side = side
	(%PmcButton if side == "pmc" else %ScavButton).set_pressed_no_signal(true)
	if advance and _step == Step.SIDE:
		_show_step(Step.LOADOUT)


func _show_loadout() -> void:
	var gear: GridContainer = %GearGrid
	for child in gear.get_children():
		child.queue_free()
	for slot in Inventory.SLOTS:
		var item: ItemInstance = _loadout.equipment[slot[0]]
		var text := "—"
		if item:
			text = item.data.display_name
			if item.insured:
				text += "  · insured"
			if item.contents:
				text += "  (%s)" % _contents_text(item.contents)
		_add_row(gear, slot[1], text, Palette.rarity_color(item.data.rarity) if item else Color(UiTheme.TEXT_BRIGHT, 0.35))
	var weapon_slot := _loadout.weapon_slot()
	var gun: ItemInstance = _loadout.equipment[weapon_slot] if weapon_slot != "" else null
	var ammo: ItemData = ItemDB.get_item(gun.loaded_ammo) if gun and gun.loaded_ammo != "" else null
	_add_row(gear, "Loaded ammo", ammo.display_name if ammo else "—", Palette.rarity_color(ammo.rarity) if ammo else Color(UiTheme.TEXT_BRIGHT, 0.35))
	_add_row(gear, "Pockets", _contents_text(_loadout.pockets), Color(UiTheme.TEXT_BRIGHT, 0.9))
	var weight := _loadout.total_weight()
	var config: InventoryConfig = load("res://data/config/inventory.tres")
	%WeightLabel.text = "Carried weight: %s" % Settings.format_weight(weight)

	var checks: Array[String] = []
	_next.disabled = false
	if _side == "scav":
		var span := PmcAi.pair(FloorRun.config().get("scav_floors"), [1, 4])
		checks.append("Scav run: random gear. Nothing from your stash is at risk.")
		checks.append("You start on a random floor from %d to %d: deeper floors have better loot and harder enemies." % [int(span[0]), int(span[1])])
		checks.append(ScavRuns.scav_attitude_text())
		checks.append("Karma %s: %s Scav kit. Your next Scav run is ready %s after you deploy." % [ScavRuns.number_text(ScavRuns.karma()),
			ScavRuns.tier_name(ScavRuns.kit_tier(ScavRuns.karma())).to_lower(), TraderStock.clock(ScavRuns.cooldown_seconds())])
	else:
		if _loadout.equipment.armor == null:
			checks.append("No body armor: every hit goes straight to your health.")
		if _loadout.equipment.helmet == null:
			checks.append("No helmet.")
		if not _loadout.has_category(ItemData.Category.MEDS):
			checks.append("No meds.")
		if _loadout.equipment.backpack == null:
			checks.append("No backpack: loot only fits in your pockets and rig.")
		if weight >= config.overweight_kg:
			checks.append("Overweight: you can't sprint or roll.")
		elif weight > config.encumbered_kg:
			checks.append("Heavy load: you'll move slower and tire faster.")
		if gun and gun.is_gun():
			var missing := WeaponMods.missing_part(gun)
			if missing != "":
				checks.append("Your %s can't fire: no %s. Fit one in the modding screen." % [gun.data.display_name, missing.to_lower()])
			elif gun.durability < gun.data.weapon.malfunction_threshold:
				checks.append("Your %s is worn (%d / %d): it may jam. Repair it in the modding screen." % [gun.data.display_name,
					roundi(gun.durability), roundi(gun.max_durability)])
		checks.append("If you die, everything you bring is lost, except your secure container and insured gear.")
	checks.append("No raid clock: extract from any extract you've found, or kill the floor's boss to go deeper. Linger and the floor sends stronger waves.")
	if Hideout.scouting() > 0:
		checks.append("Security reports each floor as you reach it, and the next one at the stairs: its boss and how far in%s." % [
			{1: "", 2: ", and its AI PMCs", 3: ", its guards and its AI PMCs"}.get(Hideout.scouting(), "")])
	%Checks.text = "\n".join(checks.map(func(line: String) -> String: return "•  " + line))
	%Checks.add_theme_color_override("font_color", WARNING_COLOR if _side == "pmc" else MenuEntryButton.TEXT)
	%RaidSummary.text = "%s  ·  %s" % [FloorRun.floor_text(FloorRun.start_floor("pmc", 0)) if _side == "pmc" else "Floor %d-%d (rolled as you deploy)" % PmcAi.pair(
		FloorRun.config().get("scav_floors"), [1, 4]), Factions.side_name(_side)]
	_update_insurance()


## INSURE GEAR: insures every insurable item you'd take that isn't yet (in the profile, which the
## loadout is a copy of), for its price; or says everything is.
func _update_insurance() -> void:
	_edit.visible = _side == "pmc"
	_insure.visible = _side == "pmc"
	_insure_note.visible = _side == "pmc"
	_insurer.visible = _side == "pmc" and _insurer.item_count > 1
	if _side != "pmc":
		return
	for i in _insurer.item_count:
		if _insurer.get_item_metadata(i) == Insurance.insurer().get("id", ""):
			_insurer.select(i)
	var uninsured := Insurance.uninsured(GameState.inventory)
	var cost := Insurance.total_price(uninsured)
	if uninsured.is_empty():
		_insure.text = "ALL GEAR INSURED"
		_insure.disabled = true
	else:
		_insure.text = "INSURE GEAR  ·  %d item%s  ·  %s" % [uninsured.size(), "" if uninsured.size() == 1 else "s", UiFormat.money(cost)]
		_insure.disabled = GameState.roubles < cost
	_insure.tooltip_text = "You have %s" % UiFormat.money(GameState.roubles)
	var chosen := Insurance.insurer()
	var hours: Array = chosen.get("return_hours", [24, 24])
	_insure_note.text = "Insured gear you lose comes back to your stash %d-%d game hours later (%s-%s real time; guns with their parts, rigs and backpacks empty), unless someone takes it off your body first. %s charges %d%% of an item's value, at least %s each." % [
		int(hours[0]), int(hours[1]), Insurance._clock(Insurance.real_seconds(float(hours[0]))), Insurance._clock(Insurance.real_seconds(float(hours[1]))),
		chosen.get("name", ""), roundi(float(chosen.get("rate", 0.0)) * 100.0), UiFormat.money(Insurance.CONFIG.insurance_min_price)]


## EDIT LOADOUT (a PMC's loadout check): opens the LOADOUT screen over the check. The check hides
## meanwhile, so the keyboard and controller focus can't reach BACK, INSURE GEAR or READY under it.
func open_loadout() -> void:
	if _loadout_screen or _side != "pmc" or _step != Step.LOADOUT:
		return
	get_viewport().gui_release_focus()
	$Margin.hide()
	_loadout_screen = LOADOUT_SCENE.instantiate()
	_loadout_screen.closed.connect(_on_loadout_closed)
	add_child(_loadout_screen)


## Back from LOADOUT (it saved as it closed): the check shows the gear you have now.
func _on_loadout_closed() -> void:
	_loadout_screen = null
	$Margin.show()
	_loadout = GameState.pmc_loadout()
	_show_loadout()
	_edit.grab_focus()


## Picks who insures your gear from now on (saved with the profile).
func _pick_insurer(index: int) -> void:
	GameState.insurer = str(_insurer.get_item_metadata(index))
	SaveManager.save_game()
	_update_insurance()


func _insure_gear() -> void:
	if Insurance.insure(Insurance.uninsured(GameState.inventory)) == "":
		SaveManager.save_game()
	_loadout = GameState.pmc_loadout()
	_show_loadout()


## "Bandage, 5.45x39 PS ×60" or "empty".
func _contents_text(grid: InventoryGrid) -> String:
	if grid.items.is_empty():
		return "empty"
	return ", ".join(grid.items.map(func(item: ItemInstance) -> String:
		return item.data.display_name + (" ×%d" % item.count if item.count > 1 else "")))


func _add_row(grid: GridContainer, name: String, value: String, color: Color) -> void:
	var label := Label.new()
	label.theme_type_variation = &"DimLabel"
	label.text = name
	var item_label := Label.new()
	item_label.text = value
	item_label.add_theme_color_override("font_color", color.lerp(UiTheme.TEXT_BRIGHT, 0.25))
	grid.add_child(label)
	grid.add_child(item_label)


## READY: the descent starts (FloorRun.begin(): a new seed, the first floor, the gear, saved before the
## floor is built; GameState.raid) and the loading screen comes. A Scav run starts the Scav cooldown
## (ScavRuns.deploy(), which saves). Nothing happens for a Scav run still on cooldown.
func _start_raid() -> void:
	if _side == "scav" and not ScavRuns.is_ready():
		return
	if _side == "scav":
		ScavRuns.deploy()
	var roll := RandomNumberGenerator.new()
	roll.randomize()
	FloorRun.begin(_side, _loadout, roll.randi() & 0x7FFFFFFF)
	get_tree().change_scene_to_file(LOADING_SCENE)
