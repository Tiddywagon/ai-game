extends Node
## Main menu (DESIGN.md §16): a slowly panning dusk scene with ambient music, the title top-left,
## the main buttons stacked on the left (ENTER RAID, LOADOUT, CHARACTER, TRADERS, FLEA MARKET (locked with
## "Level 15" before then: FleaMarket), HIDEOUT, QUESTS (the quest log: QuestsScreen), a gap, QUIT), the profile top-right (faction, "LEVEL 10 · 36,250 / 39,500
## XP" with a thin bar toward the next level, money) and Settings bottom-right.
## Each button opens a screen on top of the menu; screens emit `closed` when the player backs out.
## Started with `-- --floor=N --seed=S [--side=scav]` it opens that generated floor at once (a debug floor,
## FloorLevel.cmdline_request(); once a session).
## On first launch the player picks a faction, which creates the profile (each button says what the
## faction is and starts with, from data/config/factions.json: Factions). After a raid's summary it
## opens straight on the hideout (GameState.menu_return). Insured items on their way back (Insurance)
## show a countdown under the profile and arrive in the stash when due, whatever screen is open (the
## stash views redraw; a notice over the screen says what came back). Under it, while the Scav run
## cooldown runs, "Scav ready in 12:30" (ScavRuns), and under that what waits on the flea market ("Flea
## market: 2 sold (RUB 84,000): collect on the FLEA MARKET"), and the daily tasks ("Operations: 2 / 3
## dailies  ·  resets in 5:12:03"; Operations: a reset while the menu is open rolls the new sets and saves).
## A descent the game closed on (a crash, or quitting mid-run: FloorRun) is answered first, in a dialog that
## keeps the focus until you pick: RESUME (that floor again from its arrival point, with the gear and health
## you entered it with) or ABANDON (killed in action; insured gear rolls "taken" at its base chance only,
## then the raid summary). Esc doesn't close it.

const RAID_SETUP_SCENE := preload("res://ui/raid_setup.tscn")
const LOADOUT_SCENE := preload("res://ui/loadout_screen.tscn")
const CHARACTER_SCENE := preload("res://ui/character_screen.tscn")
const HIDEOUT_SCENE := preload("res://ui/hideout_screen.tscn")
const TRADERS_SCENE := preload("res://ui/traders_screen.tscn")
const FLEA_SCENE := preload("res://ui/flea_screen.tscn")
const SETTINGS_SCENE := preload("res://ui/settings_menu.tscn")
const LOADING_SCENE := "res://ui/loading_screen.tscn"
const RESULT_SCREEN := preload("res://ui/raid_result_screen.tscn")
const MUSIC_FADE_IN := 3.0
## Seconds "Bulat returned 2 insured items to your stash" stays up.
const ARRIVAL_TIME := 8.0

var _return_focus: Control
## Insurance returns: the countdown / arrival line under the profile, checked every second.
var _insurance_label: Label
var _insurance_timer: Timer
## "Scav ready in 12:30" while the Scav cooldown runs ("" once it's ready), updated with the same timer.
var _scav_label: Label
## What waits to be collected on the flea market ("" for nothing), with the same timer.
var _flea_label: Label
## The daily tasks' line ("Operations: 2 / 3 dailies  ·  resets in 5:12:03"), with the same timer.
var _ops_label: Label
var _arrival_text := ""
var _arrival_left := 0.0
## The same arrival line over an open screen, top centre.
var _notice: PanelContainer
## RESUME or ABANDON, while a descent waits (null otherwise).
var _resume_dialog: AcceptDialog

@onready var _menu: Control = %Menu
@onready var _host: Control = %ScreenHost
@onready var _music: AudioStreamPlayer = $Music
@onready var _quit_dialog: ConfirmationDialog = %QuitDialog
@onready var _faction_picker: Control = %FactionPicker

## The command line's debug floor has been opened (only once a session).
static var _cmdline_floor_done := false


func _ready() -> void:
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	(_music.stream as AudioStreamOggVorbis).loop = true
	_music.volume_db = -40.0
	_music.play()
	InputHub.fit_to_safe_area(_menu)  # Clear of notches on phones and tablets.
	create_tween().tween_property(_music, "volume_db", 0.0, MUSIC_FADE_IN).set_ease(Tween.EASE_OUT)
	%EnterRaidButton.pressed.connect(_open.bind(RAID_SETUP_SCENE, %EnterRaidButton))
	%LoadoutButton.pressed.connect(_open.bind(LOADOUT_SCENE, %LoadoutButton))
	%HideoutButton.pressed.connect(_open.bind(HIDEOUT_SCENE, %HideoutButton))
	%CharacterButton.pressed.connect(_open.bind(CHARACTER_SCENE, %CharacterButton))
	%TradersButton.pressed.connect(_open.bind(TRADERS_SCENE, %TradersButton))
	%FleaButton.pressed.connect(_open.bind(FLEA_SCENE, %FleaButton))
	%QuestsButton.pressed.connect(func() -> void: _open_screen(QuestsScreen.create(), %QuestsButton))
	%SettingsButton.pressed.connect(_open.bind(SETTINGS_SCENE, %SettingsButton))
	%QuitButton.pressed.connect(_ask_quit)
	_quit_dialog.confirmed.connect(get_tree().quit)
	%BearButton.pressed.connect(_choose_faction.bind(GameState.Faction.BEAR))
	%UsecButton.pressed.connect(_choose_faction.bind(GameState.Faction.USEC))
	%BearButton.text = faction_text(GameState.Faction.BEAR)
	%UsecButton.text = faction_text(GameState.Faction.USEC)
	var floor_request := FloorLevel.cmdline_request()  # Debug: `-- --floor=N --seed=S` opens a generated floor.
	if not floor_request.is_empty() and not _cmdline_floor_done:
		_cmdline_floor_done = true
		get_tree().create_timer(0.0).timeout.connect(FloorLevel.start.bind(int(floor_request.seed), int(floor_request.floor), str(floor_request.side)))
	_insurance_label = Label.new()
	_insurance_label.name = "InsuranceLabel"
	_insurance_label.theme_type_variation = &"DimLabel"
	_insurance_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	%MoneyLabel.add_sibling(_insurance_label)
	_scav_label = Label.new()
	_scav_label.name = "ScavLabel"
	_scav_label.theme_type_variation = &"DimLabel"
	_scav_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_insurance_label.add_sibling(_scav_label)
	_flea_label = Label.new()
	_flea_label.name = "FleaLabel"
	_flea_label.theme_type_variation = &"DimLabel"
	_flea_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_scav_label.add_sibling(_flea_label)
	_ops_label = Label.new()
	_ops_label.name = "OperationsLabel"
	_ops_label.theme_type_variation = &"DimLabel"
	_ops_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_flea_label.add_sibling(_ops_label)
	_notice = PanelContainer.new()
	_notice.name = "InsuranceNotice"
	_notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_notice.add_child(Label.new())
	_notice.hide()
	_host.add_sibling(_notice)  # Over the screens, under the dialogs.
	_notice.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 24)
	_notice.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_insurance_timer = Timer.new()
	_insurance_timer.wait_time = 1.0
	_insurance_timer.timeout.connect(_check_insurance.bind(1.0))
	add_child(_insurance_timer)
	_insurance_timer.start()
	_load_profile()


func _unhandled_input(event: InputEvent) -> void:
	# Back out of the main menu itself: ask before quitting.
	if event.is_action_pressed("ui_cancel") and _host.get_child_count() == 0 and not _faction_picker.visible and _resume_dialog == null:
		_ask_quit()
		get_viewport().set_input_as_handled()


func _load_profile() -> void:
	if GameState.faction == GameState.Faction.NONE and SaveManager.has_save():
		SaveManager.load_game()
	var has_profile := GameState.faction != GameState.Faction.NONE
	_check_insurance(0.0)
	_faction_picker.visible = not has_profile
	_menu.visible = has_profile
	_refresh_profile()
	var notes := GameState.upgrade_notes.duplicate()
	GameState.upgrade_notes.clear()
	if has_profile and FloorRun.is_active() and GameState.raid.is_empty():
		ask_resume(notes)
	elif has_profile and not notes.is_empty():
		show_upgrade_notes(notes)
	elif has_profile and GameState.menu_return == "hideout":
		GameState.menu_return = ""
		_open(HIDEOUT_SCENE, %HideoutButton)
	else:
		(%EnterRaidButton if has_profile else %UsecButton).grab_focus.call_deferred()


## A faction button's text: its name, background, starting gun and armor, and its trader reputation
## bonus ("USEC\nWestern private military contractor\nStarting kit: Kestrel AR, PACA soft armor\n...").
static func faction_text(faction: int) -> String:
	var id := Factions.of_profile(faction)
	var lines: Array[String] = [Factions.display_name(id), Factions.background(id), "Starting kit: %s" % Factions.kit_summary(id)]
	if GameState.FACTION_TRADER.has(faction):
		lines.append("Starts with %+.2f reputation with %s" % [GameState.FACTION_REP_BONUS, TraderTable.display_name(str(GameState.FACTION_TRADER[faction]))])
	return "\n".join(lines)


func _choose_faction(faction: int) -> void:
	GameState.new_profile(faction)
	SaveManager.save_game()
	_faction_picker.hide()
	_menu.show()
	_refresh_profile()
	%EnterRaidButton.grab_focus()


func _refresh_profile() -> void:
	var has_profile := GameState.faction != GameState.Faction.NONE
	%FactionLabel.text = GameState.Faction.find_key(GameState.faction) if has_profile else ""
	%LevelLabel.text = "LEVEL %d   ·   %s" % [GameState.level, Progression.xp_text(GameState.xp, GameState.level)] if has_profile else ""
	%XpBar.value = Progression.level_progress(GameState.xp, GameState.level) * 100.0
	%XpBar.visible = has_profile
	%MoneyLabel.text = "%s      %s      %s" % [UiFormat.money(GameState.roubles), UiFormat.money(GameState.dollars, "USD"), UiFormat.drip(GameState.drip)] if has_profile else ""
	var flea := %FleaButton as Button
	flea.disabled = has_profile and not FleaMarket.is_unlocked()
	flea.text = "FLEA MARKET" if not flea.disabled else "FLEA MARKET   ·   %s" % FleaMarket.lock_text()
	flea.tooltip_text = FleaMarket.lock_reason() if flea.disabled else ""


## Delivers insurance returns that are due, on time whatever screen is open (grid views redraw when
## the stash changes, and a drag only moves its item when dropped), and updates the line under the
## profile: "Bulat returned 2 insured items to your stash" for a while (also over an open screen),
## else "Insurance returns in 1:42" (or "1 item from your old save waiting for room in the stash").
func _check_insurance(delta: float) -> void:
	_scav_label.text = ScavRuns.ready_text() if GameState.faction != GameState.Faction.NONE and not ScavRuns.is_ready() else ""
	var listed: int = GameState.flea.listings.size() if GameState.faction != GameState.Faction.NONE else 0
	if listed > 0 and not FleaMarket.update().is_empty():
		SaveManager.save_game()  # A listing sold or came back while you were away or in the menu.
	_flea_label.text = FleaMarket.notice_text() if listed > 0 else ""
	if GameState.faction != GameState.Faction.NONE and GameState.raid.is_empty() and not Operations.is_current():
		Operations.update()  # The day or week turned over while the menu was open.
		SaveManager.save_game()
	elif GameState.faction != GameState.Faction.NONE and GameState.raid.is_empty() and not GameState.operations.get("owed", []).is_empty() \
			and Operations.deliver_owed() > 0:
		SaveManager.save_game()  # Owed task rewards and lottery prizes, once the stash has room.
	_ops_label.text = Operations.menu_text() if GameState.faction != GameState.Faction.NONE else ""
	if GameState.faction == GameState.Faction.NONE:
		_insurance_label.text = ""
		_fit_labels()
		return
	if not GameState.insurance_pending.is_empty():
		var arrived := Insurance.deliver_due()
		if not arrived.is_empty():
			SaveManager.save_game()
			_arrival_text = Insurance.arrival_text(arrived)
			_arrival_left = ARRIVAL_TIME
			UiSounds.play_click()
	_arrival_left -= delta
	_notice.visible = _arrival_left > 0.0 and _host.get_child_count() > 0
	(_notice.get_child(0) as Label).text = _arrival_text
	var countdown := Insurance.countdown_text()
	if _arrival_left > 0.0:
		_insurance_label.text = _arrival_text
	elif countdown != "":
		_insurance_label.text = "Insurance returns in %s" % countdown if Insurance.next_due() > 0.0 else "Insurance returns waiting for room in the stash"
	elif Insurance.from_save_waiting() > 0:
		var count := Insurance.from_save_waiting()
		_insurance_label.text = "%d item%s from your old save waiting for room in the stash" % [count, "" if count == 1 else "s"]
	else:
		_insurance_label.text = ""
	_fit_labels()


## The lines under the profile take room only when they say something, so the next one moves up.
func _fit_labels() -> void:
	for label: Label in [_insurance_label, _scav_label, _flea_label, _ops_label]:
		label.visible = label.text != ""


func _open(scene: PackedScene, from: Control) -> void:
	_open_screen(scene.instantiate(), from)


## Shows `screen` (a MenuScreen) over the menu; `from` gets the focus back when it closes.
func _open_screen(screen: Control, from: Control) -> void:
	_return_focus = from
	_menu.hide()
	screen.closed.connect(_on_screen_closed)
	_host.add_child(screen)


func _on_screen_closed() -> void:
	_menu.show()
	_check_insurance(0.0)
	_notice.hide()  # The line under the profile has it now.
	_refresh_profile()
	_return_focus.grab_focus()


## What an older save's upgrade exchanged (GameState.upgrade_notes: the old maps' keys), once, in a dialog
## that keeps the focus (OK closes it).
func show_upgrade_notes(notes: Array) -> AcceptDialog:
	var dialog := AcceptDialog.new()
	dialog.name = "UpgradeNotes"
	dialog.title = "Your save, on the floors"
	dialog.dialog_text = "\n\n".join(notes)
	dialog.dialog_autowrap = true
	dialog.exclusive = true
	dialog.min_size = Vector2i(640, 0)
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)
	_menu.add_sibling(dialog)
	dialog.popup_centered()
	dialog.get_ok_button().grab_focus.call_deferred()
	return dialog


## The run the game closed on: RESUME or ABANDON (modal; Esc and the close button bring it back), with
## `notes` (what an older save's upgrade exchanged) under it.
func ask_resume(notes: Array = []) -> AcceptDialog:
	if _resume_dialog:
		return _resume_dialog
	var run := GameState.run
	_resume_dialog = AcceptDialog.new()
	_resume_dialog.name = "ResumeDialog"
	_resume_dialog.title = "Run cut short"
	_resume_dialog.dialog_text = resume_text() + ("\n\n" + "\n".join(notes) if not notes.is_empty() else "")
	_resume_dialog.ok_button_text = "RESUME"
	_resume_dialog.dialog_close_on_escape = false
	_resume_dialog.exclusive = true
	_resume_dialog.min_size = Vector2i(640, 0)
	_resume_dialog.dialog_autowrap = true
	var abandon := _resume_dialog.add_button("ABANDON", true, "abandon")
	abandon.name = "AbandonButton"
	_resume_dialog.get_ok_button().name = "ResumeButton"
	_resume_dialog.confirmed.connect(resume_run)
	_resume_dialog.custom_action.connect(func(action: StringName) -> void:
		if action == &"abandon":
			abandon_run())
	_resume_dialog.canceled.connect(func() -> void:  # Closed some other way: it still needs an answer.
		if FloorRun.is_active() and is_instance_valid(_resume_dialog):
			_resume_dialog.popup_centered.call_deferred())
	_menu.add_sibling(_resume_dialog)
	_resume_dialog.popup_centered()
	_resume_dialog.get_ok_button().grab_focus.call_deferred()
	print("Run cut short: %s, seed %d" % [FloorRun.floor_text(int(run.get("floor", 1))), int(run.get("seed", 0))])
	return _resume_dialog


## The resume dialog's text: where the run was and what each answer does.
static func resume_text() -> String:
	var run := GameState.run
	var side := Factions.side_name(str(run.get("side", "pmc")))
	var lines: Array[String] = ["Your run as a %s ended without an extract or a death: you were on %s (deepest floor %d, %d cleared)." % [side,
		FloorRun.floor_text(int(run.get("floor", 1))), int(run.get("deepest", 1)), int(run.get("cleared", 0))], "",
		"RESUME: the same floor again from where you arrived, with the gear and health you entered it with.",
		"ABANDON: counts as killed in action. %s" % ("Your Scav kit is lost; nothing from your stash was at risk." if run.get("side") == "scav" else
			"You keep your secure container; insured gear comes back unless it's taken (a %d%% chance: nobody was near you)." % roundi(Insurance.taken_chance(0) * 100.0))]
	return "\n".join(lines)


## RESUME: the floor the run was on, from its arrival point with the floor-entry gear.
func resume_run() -> void:
	if not FloorRun.is_active():
		return
	_resume_dialog = null
	GameState.raid = FloorRun.raid()
	GameState.raid.resumed = true
	get_tree().change_scene_to_file(LOADING_SCENE)


## ABANDON: the run settles as killed in action (FloorRun.abandon(), saved), then the raid summary.
func abandon_run() -> void:
	if not FloorRun.is_active():
		return
	if _resume_dialog:
		var dialog := _resume_dialog
		_resume_dialog = null
		dialog.hide()
		dialog.queue_free()
	var outcome := FloorRun.abandon()
	_refresh_profile()
	var screen := RESULT_SCREEN.instantiate()
	screen.name = "AbandonSummary"
	add_child(screen)
	screen.show_outcome(outcome, null)


func _ask_quit() -> void:
	_quit_dialog.popup_centered()
	_quit_dialog.get_cancel_button().grab_focus()
