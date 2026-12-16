extends CanvasLayer
## In-raid HUD (DESIGN.md §13, §17): body silhouette with status effects, a red vignette while in
## pain, stamina bar, movement state, a shield icon in cover,
## short messages such as "Can't roll: overweight", the raid name, the ammo panel (rounds in the
## magazine, spare rounds, loaded ammo, reload progress), the aiming reticle and hit markers.
## Vision (DESIGN.md §13.6): direction markers for sounds from off screen (SoundMarkers), a white-out while blinded,
## time of day and weather next to the raid name, and the sight in use or the binoculars.
## Raid (DESIGN.md §2, §5): the time left under the raid name (amber in the last 5 minutes, red in the
## last minute); on a descent's floor no clock: the floor and its theme in place of the map name
## ("FLOOR 3  ·  FOUNDRY  ·  PMC  ·  DAY  ·  CLEAR") and under it the soft pressure's mark (FloorPressure:
## "PRESSURE" in amber once warned, "PRESSURE  ·  WAVE 2" in red once its waves come; nothing before); your extracts for a few seconds at raid start and whenever you press O (Show extracts),
## each marked Open, Unknown (a random one you haven't seen), Closed or with what it still needs ("Pay
## RUB 7,000", "Needs Factory exit key", "No backpack"); an "F  Search ..." prompt when a container, body
## or item is in reach; and while extracting a countdown with a progress ring around you (or why the
## extract you're in won't take you yet).
## 360 trick shots (DESIGN.md §13.4): "TRICK SHOT READY" while the window is open, a gold hit marker
## and a sound sting for a trick-shot hit, and a kill banner with the bonus experience and Drip.
## Consumables (DESIGN.md §13.7): energy and hydration bars under stamina (amber when hungry or
## thirsty, red at 0) with a pulsing warning under them (HUNGRY, THIRSTY, EXHAUSTION, DEHYDRATION), the
## view blurring at 0, running effects beside the body (benefits green, drawbacks red, with the time
## left), what E would treat, and a progress bar with the item's name while one is being used.
## Stims (DESIGN.md §13.8): a row of icons over the body with countdown timers (StimIcons).
## Points of interest (DESIGN.md §5.2): walking into one for the first time in a raid shows its name for
## a few seconds near the top, with its tier and focus, and "NEW AREA" with the experience and how much of
## the map you've explored the first time ever ("HIDDEN AREA FOUND" for a hidden one). Raid events
## (airdrops, supply trucks, weapon caches) are announced in the same place (announce()).
## On a generated floor (DESIGN.md §13.9) the minimap docks in the top right corner (dock_minimap()) and the
## floor's panel (the floor line, the pressure mark, the extracts, the quest tracker) moves to the top left,
## left-aligned at FLOOR_PANEL_WIDTH, both scaled with the HUD from their corners.
## Quests (DESIGN.md §11): the tracked quests' (and daily and weekly tasks') raid objectives for this map top-right under the clock
## (QuestTracker, live from the raid's QuestRaid), a toast when an objective moves or completes ("Kill
## Scavs: 3 / 5", "Objective complete: ..."), and while placing a quest item a PLACING countdown with a
## gold ring round you.
## Layout (DESIGN.md §13.9): the compass at the top centre (Compass: heading, tracked quests' places, known
## extracts), toasts and prompts in fixed rows (see "Fixed places"), the middle third of the screen kept
## clear, loot toasts in the item's rarity colour over the ammo panel, a tick on the stamina bar per roll;
## colours from UiTheme (DESIGN.md §16.7).
## HUD scale, opacity, units and reticle come from Settings.

const NORMAL_COLOR := UiTheme.TEXT
const EXHAUSTED_COLOR := UiTheme.DANGER
## Shield colour while peeking, i.e. exposed.
const PEEK_COLOR := UiTheme.WARNING
## Round count colours: a third of a magazine or less, and empty.
const LOW_AMMO_COLOR := UiTheme.WARNING
const EMPTY_COLOR := UiTheme.DANGER
const MESSAGE_TIME := 2.0
## Indexed by CoverBox.CoverMaterial.
const MATERIAL_NAMES := ["wood", "concrete", "metal"]
const EXTRACT_COLOR := UiTheme.GOOD
const EXTRACT_BLOCKED_COLOR := UiTheme.WARNING
const CLOSED_COLOR := UiTheme.DANGER
## The extract progress ring around the player, in pixels.
const RING_RADIUS := 52.0
const RING_WIDTH := 7.0
## The raid clock turns amber, then red, with this many seconds left.
const CLOCK_WARNING := 300.0
const CLOCK_DANGER := 60.0
const TRICK_STING := preload("res://assets/audio/sfx/trick_sting.wav")
## How long the trick-shot kill banner stays up.
const BANNER_TIME := 2.6
const RAID_CONFIG: RaidConfig = preload("res://data/config/raid.tres")
const BUFF_COLOR := UiTheme.GOOD
const DRAWBACK_COLOR := UiTheme.DANGER
const ENERGY_COLOR := UiTheme.KHAKI
const HYDRATION_COLOR := UiTheme.INFO
## How often the E hint works out what it would use, in seconds.
const HINT_INTERVAL := 0.25
const BLUR_SHADER := preload("res://assets/shaders/depleted_blur.gdshader")

## The player whose status is shown.
@export var player: Player

## How long the quest toast stays up, in seconds.
const QUEST_TOAST_TIME := 3.0
## Fixed places (DESIGN.md §13.9, 1920 x 1080 before HUD scale; the window keeps the aspect, so 1280 x 720
## is the same layout two-thirds the size). Top centre, pixels from the top: the compass, the area / raid
## event name under it, then the skill and quest toasts. Bottom centre, pixels from the bottom (negative):
## the item-use line and bar, the extract countdown, TRICK SHOT READY, the F prompt, then short messages.
## The middle third of the screen (CENTRE_ZONE, the player and the fight) is left clear.
const COMPASS_TOP := 12.0
## On a floor: the minimap's and the floor panel's distance from the screen's edges, and the panel's width.
const DOCK_MARGIN := 20.0
const FLOOR_PANEL_WIDTH := 250.0
const POI_ROW := 104.0
const SKILL_TOAST_ROW := 184.0
const QUEST_TOAST_ROW := 224.0
## A Combat room's trial bar (DESIGN.md §5.2: "TIMED TRIAL  ·  0:27") while its doors are shut.
const TRIAL_ROW := 272.0
const USE_ROW := -356.0
const EXTRACT_ROW := -300.0
const TRICK_ROW := -234.0
const PROMPT_ROW := -176.0
const MESSAGE_ROW := -128.0
## Full-width rows keep this far from the screen's sides.
const ROW_INSET := 24.0
## The play area's centre, a share of the screen each way, that no HUD text or panel covers.
const CENTRE_ZONE := Rect2(1.0 / 3.0, 1.0 / 3.0, 1.0 / 3.0, 1.0 / 3.0)
## The gap the camera keeps between you and a fixed panel on a floor (safe_area()), as a share of the screen.
const PANEL_GAP := 0.01
## The quest tracker's objective lines (its quest names are a size up).
const TRACKER_FONT := 15
## Loot toasts over the ammo panel: how many at once and how long each stays (fading over its last second).
const LOOT_TOASTS := 4
const LOOT_TOAST_TIME := 3.5
const QUEST_COLOR := UiTheme.AMBER
const QUEST_DONE_COLOR := UiTheme.GOOD
## The skill and level toast (DESIGN.md §12.3, §2.2): how long it stays up, its colour.
const SKILL_TOAST_TIME := 3.5
const SKILL_COLOR := UiTheme.INFO

var _message_time := 0.0
var _quest_toast: Label
var _quest_toast_left := 0.0
var _skill_toast: Label
var _skill_toast_left := 0.0
## The player level the raid's experience so far reaches (the toast says when it goes up).
var _raid_level := 0
var _level_check := 0.0
var _tracker: VBoxContainer
## The floor's minimap once docked (dock_minimap()), and the side the floor's panel's text sits on.
var _minimap: Control
var _panel_side := "right"
var _tracker_left := 0.0
var _raid: RaidController
var _raid_line := ""
## The soft pressure's mark under the floor line (a descent's floor only).
var _pressure_mark: Label
var _prompt: Label
## The prompt's button icon (keycap, controller button), and the row holding both.
var _prompt_icon: PromptIcon
var _prompt_row: Control
## What the prompt was coloured for (an item on the ground is named in its rarity colour).
var _prompt_target: Object
var _extract: Label
var _extract_ring: Control
## Seconds the extract list stays up.
var _extract_list_left := 0.0
var _trick_ready: Label
## The trial bar (show_trial()) and the ROOM CLEARED banner (show_room_banner(), DESIGN.md §5.2).
var _trial_bar: Label
var _room_banner: Control
var _room_title: Label
var _room_detail: Label
var _room_tween: Tween
var _sting: AudioStreamPlayer
var _banner: Control
var _banner_title: Label
var _banner_detail: Label
var _banner_tween: Tween
var _poi_box: VBoxContainer
var _poi_title: Label
var _poi_detail: Label
var _poi_tween: Tween
var _energy_bar: ProgressBar
var _energy_label: Label
var _hydration_bar: ProgressBar
var _hydration_label: Label
var _buffs: Label
var _drawbacks: Label
var _treat_hint: Label
var _use_label: Label
var _use_bar: ProgressBar
var _hint_time := 0.0
var _metabolism_warning: Label
var _blur: ColorRect
var _stim_icons: StimIcons
## A special weapon's pool bar and its fill (in its bullet colour), and the chips for the statuses on
## you (_status_kinds: the kinds they show, to rebuild them only when that changes).
var _pool_bar: ProgressBar
var _pool_fill: StyleBoxFlat
var _status_row: HFlowContainer
var _status_kinds := ""
var _compass: Compass
## The Relic bar above the weapon panel (DESIGN.md §6.10) and the SYNERGY! banner.
var _relic_view: RelicBarView
var _synergy_banner: Control
var _synergy_title: Label
var _synergy_detail: Label
var _synergy_tween: Tween
var _loot_toasts: VBoxContainer
var _roll_ticks: RollTicks

@onready var _root: Control = %HudRoot
@onready var _bottom_left: Control = %BottomLeft
@onready var _bar: ProgressBar = %StaminaBar
@onready var _fill: StyleBoxFlat = _bar.get_theme_stylebox("fill")
@onready var _state: Label = %MoveState
@onready var _message: Label = %Message
@onready var _cover_panel: Control = %CoverPanel
@onready var _cover_icon = %CoverIcon  # cover_icon.gd
@onready var _cover_label: Label = %CoverLabel
@onready var _reticle = %Reticle  # reticle.gd


func _ready() -> void:
	add_to_group("hud")  # Door finds it: a key label stays off the panels (panel_rects()).
	_reticle.player = player
	if player:
		%Silhouette.health = player.health
		player.action_blocked.connect(show_message)
		player.died.connect(show_message.bind("KILLED IN ACTION", 10.0))
		player.hit_landed.connect(func(target: Actor, _damage: float, _at: Vector3) -> void:
			if Settings.get_value("gameplay", "hit_markers"):
				_reticle.show_hit_marker(target.is_dead, player.weapon.firing_trick_shot, not player.last_hit.get("penetrated", true)))
		player.trick_shot_ready.connect(_on_trick_shot_ready)
		player.trick_shot_hit.connect(_on_trick_shot_hit)
	%SoundMarkers.player = player
	_build_prompt()
	_extract = _add_center_label(EXTRACT_ROW, 40, EXTRACT_COLOR)
	_extract.name = "ExtractCountdown"
	_trick_ready = _add_center_label(TRICK_ROW, 34, Player.TRICK_COLOR)  # Below the player, above the F prompt.
	_trick_ready.name = "TrickReady"
	_sting = AudioStreamPlayer.new()
	_sting.stream = TRICK_STING
	_sting.bus = &"Effects"
	add_child(_sting)
	_build_banner()
	_build_poi_label()
	_skill_toast = _add_top_label(SKILL_TOAST_ROW, 24, SKILL_COLOR)  # Under the compass and the area name.
	_skill_toast.name = "SkillToast"
	_quest_toast = _add_top_label(QUEST_TOAST_ROW, 26, QUEST_COLOR)
	_quest_toast.name = "QuestToast"
	_trial_bar = _add_top_label(TRIAL_ROW, 24, UiTheme.AMBER)
	_trial_bar.name = "TrialBar"
	_build_room_banner()
	GameState.skill_levelled.connect(_on_skill_levelled)
	_raid_level = GameState.level
	for label: Label in [%Rounds, %WeaponName, %HealthTotal]:
		label.add_theme_font_override("font", UiTheme.DISPLAY_FONT)
	_build_tracker()
	_build_compass()
	_build_loot_toasts()
	_place_message()
	_connect_raid.call_deferred()
	_build_consumables()
	_build_special_hud()
	_build_relic_hud()
	_extract_ring = Control.new()
	_extract_ring.name = "ExtractRing"
	_extract_ring.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_extract_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_extract_ring.draw.connect(_draw_extract_ring)
	add_child(_extract_ring)
	_extract_list_left = RAID_CONFIG.extract_list_seconds
	_pressure_mark = Label.new()
	_pressure_mark.name = "PressureMark"
	_pressure_mark.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_pressure_mark.add_theme_font_size_override("font_size", 14)
	_pressure_mark.hide()
	%RaidInfo.add_sibling(_pressure_mark)
	VisionSystem.conditions_changed.connect(_update_raid_info)
	_update_raid_info()
	for panel: Control in [%TopRight, _bottom_left, %BottomRight]:
		InputHub.nudge_to_safe_area(panel)  # Clear of notches on phones.
	Settings.applied.connect(_apply_settings)
	_apply_settings()


## Shows your extracts for RaidConfig.extract_list_seconds.
func show_extract_list() -> void:
	_extract_list_left = (_raid.config if _raid else RAID_CONFIG).extract_list_seconds


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("show_extracts") and player and not player.is_dead:
		show_extract_list()


## Shows `text` above the stamina panel for `duration` seconds.
## The POI name label, top centre (under the raid clock's height).
func _build_poi_label() -> void:
	_poi_box = VBoxContainer.new()
	_poi_box.name = "PoiLabel"
	_poi_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_poi_box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_poi_box.offset_left = -500.0
	_poi_box.offset_right = 500.0
	_poi_box.offset_top = POI_ROW
	_poi_box.add_theme_constant_override("separation", 2)
	_poi_box.modulate.a = 0.0
	_root.add_child(_poi_box)
	_poi_title = Label.new()
	_poi_title.name = "Title"
	_poi_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_poi_title.add_theme_font_size_override("font_size", 34)
	_poi_title.add_theme_constant_override("outline_size", 6)
	_poi_title.add_theme_color_override("font_outline_color", Color(UiTheme.OUTLINE, 0.85))
	_poi_box.add_child(_poi_title)
	_poi_detail = Label.new()
	_poi_detail.name = "Detail"
	_poi_detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_poi_detail.add_theme_font_size_override("font_size", 18)
	_poi_detail.add_theme_constant_override("outline_size", 4)
	_poi_detail.add_theme_color_override("font_outline_color", Color(UiTheme.OUTLINE, 0.85))
	_poi_box.add_child(_poi_detail)


func _connect_raid() -> void:
	if _raid == null:
		_raid = get_tree().get_first_node_in_group("raid_controller") as RaidController
	if _raid and not _raid.poi_entered.is_connected(_on_poi_entered):
		_raid.poi_entered.connect(_on_poi_entered)
	_compass.raid = _raid
	if _raid and _raid.quest_raid and not _raid.quest_raid.progressed.is_connected(show_quest_toast):
		_raid.quest_raid.progressed.connect(show_quest_toast)


func _exit_tree() -> void:
	if GameState.skill_levelled.is_connected(_on_skill_levelled):
		GameState.skill_levelled.disconnect(_on_skill_levelled)


## A skill levelled up in the raid: "STRENGTH 12  ·  1.2 kg more before the weight slows you, ..." (its
## bonuses now).
func _on_skill_levelled(id: String, _old_level: int, new_level: int) -> void:
	var bonuses := RegEx.create_from_string(" \\([^)]*\\)").sub(Skills.bonuses_text(id), "", true)  # Short: no notes in brackets.
	show_skill_toast("%s %d  ·  %s" % [Skills.display_name(id).to_upper(), new_level, bonuses])


## The skill toast: `text` for SKILL_TOAST_TIME seconds.
func show_skill_toast(text: String) -> void:
	_skill_toast.text = text
	_skill_toast.show()
	_skill_toast_left = SKILL_TOAST_TIME


## The raid's experience so far took the player to a new level: a toast (the level is yours when the raid
## settles; a Run Through earns none).
func _check_raid_level(delta: float) -> void:
	_level_check -= delta
	if _level_check > 0.0 or _raid == null or not _raid.counts_for_profile():
		return
	_level_check = 0.25
	var reached := Progression.level_for_xp(GameState.xp + _raid.xp)
	if reached > _raid_level:
		_raid_level = reached
		show_skill_toast("LEVEL %d  ·  yours at the end of the raid" % reached)


## The quest toast: `text` for QUEST_TOAST_TIME seconds, green once the objective is complete.
func show_quest_toast(text: String, done: bool) -> void:
	_quest_toast.text = text
	_quest_toast.add_theme_color_override("font_color", QUEST_DONE_COLOR if done else QUEST_COLOR)
	_quest_toast.show()
	_quest_toast_left = QUEST_TOAST_TIME
	_update_tracker()


func _build_tracker() -> void:
	_tracker = VBoxContainer.new()
	_tracker.name = "QuestTracker"
	_tracker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tracker.add_theme_constant_override("separation", 1)
	%TopRight.get_node("RaidBox").add_child(_tracker)


## The tracker's lines: each tracked quest's name, then its objectives that count on this floor (its
## theme's, its floor range's, or anywhere: QuestRaid.fits()) with their live progress: [[text, color], ...].
func tracker_lines() -> Array:
	var lines := []
	var raid := _raid.quest_raid if _raid else null
	for id in QuestLog.tracked():
		var quest := QuestLog.find(id)
		var rows := []
		for i in quest.objectives.size():
			var entry: Dictionary = quest.objectives[i]
			if (raid and not raid.fits(entry)) or not QuestLog.objective_type(quest, i) in QuestLog.RAID_TYPES:
				continue  # Another theme's or floor's, or one done out of raid.
			var count := QuestLog.objective_count(quest, i)
			var done := raid.progress(quest, i) if raid else QuestLog.progress(quest, i)
			rows.append(["  %s  %d / %d" % [QuestLog.objective_text(quest, i), done, count], QUEST_DONE_COLOR if done >= count else UiTheme.TEXT])
		if not rows.is_empty():
			lines.append([QuestLog.title(quest).to_upper(), QUEST_COLOR])
			lines.append_array(rows)
	return lines


func _update_tracker() -> void:
	var lines := tracker_lines()
	for child in _tracker.get_children():
		_tracker.remove_child(child)
		child.queue_free()
	for line: Array in lines:
		var label := Label.new()
		label.text = line[0]
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if _panel_side == "right" else HORIZONTAL_ALIGNMENT_LEFT
		label.theme_type_variation = &"HudLabel"
		label.add_theme_font_size_override("font_size", TRACKER_FONT if line[0].begins_with("  ") else TRACKER_FONT + 1)
		label.add_theme_color_override("font_color", line[1])
		_tracker.add_child(label)
	_tracker.visible = not lines.is_empty()


## The quest site being placed at (QuestSite.held running), or null.
func placing_site() -> QuestSite:
	for site in get_tree().get_nodes_in_group("quest_sites"):
		if site is QuestSite and site.held >= 0.0:
			return site
	return null


func _on_poi_entered(poi: PointOfInterest, first_time: bool) -> void:
	var detail := PoiTable.summary(poi.entry())
	if first_time:
		var gained := PoiTable.CONFIG.xp_discover_hidden if poi.is_hidden() else PoiTable.CONFIG.xp_discover
		detail = "%s  ·  +%d XP  ·  %s %d%% explored" % ["HIDDEN AREA FOUND" if poi.is_hidden() else "NEW AREA", gained,
			_raid.place_name() if _raid else "Map", roundi(GameState.exploration(poi.map_id) * 100.0)]
	var color: Color = MapOverlay.POI_COLORS[clampi(poi.tier(), 1, 3) - 1]
	announce(poi.poi_name().to_upper(), detail, Color(color, 1.0))


## Shows `title` and `detail` near the top for PoiConfig.label_seconds (a POI's name, a raid event).
func announce(title: String, detail: String, color := UiTheme.TEXT) -> void:
	_poi_title.text = title
	_poi_title.add_theme_color_override("font_color", color)
	_poi_detail.text = detail
	if _poi_tween:
		_poi_tween.kill()
	_poi_tween = create_tween()
	_poi_tween.tween_property(_poi_box, "modulate:a", 1.0, 0.25)
	_poi_tween.tween_interval(PoiTable.CONFIG.label_seconds)
	_poi_tween.tween_property(_poi_box, "modulate:a", 0.0, 0.6)


## The text of the POI / event label now ("" when it's faded out).
func announcement() -> String:
	return "%s · %s" % [_poi_title.text, _poi_detail.text] if _poi_box.modulate.a > 0.01 else ""


func show_message(text: String, duration := MESSAGE_TIME) -> void:
	_message.text = text
	_message_time = duration


func _update_raid_info() -> void:
	var raid := GameState.raid
	if _raid == null:
		_raid = get_tree().get_first_node_in_group("raid_controller") as RaidController
	var map := _raid.map if _raid else MapInfo.find(raid.get("map", ""))
	var place := map.display_name.to_upper() if map else "TEST YARD"
	if raid.has("floor"):  # A descent's floor: no map name, the floor and its theme (its own line).
		place = "FLOOR %d  ·  %s\n" % [int(raid.floor), str(FloorConfig.tier_of(int(raid.floor)).get("name", "")).to_upper()]
	_raid_line = ("%s%s  ·  %s  ·  %s" if place.ends_with("\n") else "%s  ·  %s  ·  %s  ·  %s") % [place,
		Factions.side_name(str(raid.get("side", raid.get("floor_side", "pmc")))).to_upper(), VisionSystem.time_name(VisionSystem.time_of_day).to_upper(),
		VisionSystem.weather_name(VisionSystem.weather).to_upper()]
	var climate := str(_raid.climate().name) if _raid else (map.climate if map else "Temperate")
	if climate != "Temperate":
		_raid_line += "  ·  %s" % climate.to_upper()
	_update_raid_clock()


## The raid name line and the time left, and the extract list.
func _update_raid_clock() -> void:
	if _raid == null:
		_raid = get_tree().get_first_node_in_group("raid_controller") as RaidController
	var text := _raid_line
	var color := NORMAL_COLOR
	if _raid and _raid.floor_number > 0:
		_update_pressure_mark()
	elif _raid:
		var seconds := ceili(_raid.time_left)
		text += "\n%d:%02d LEFT" % [seconds / 60, seconds % 60]
		if _raid.time_left <= CLOCK_DANGER:
			color = CLOSED_COLOR
		elif _raid.time_left <= CLOCK_WARNING:
			color = EXTRACT_BLOCKED_COLOR
	if %RaidInfo.text != text:
		%RaidInfo.text = text
	%RaidInfo.add_theme_color_override("font_color", color)
	var list := extract_list_text()
	if %ExtractList.text != list:
		%ExtractList.text = list
	%ExtractList.visible = _extract_list_left > 0.0 and list != ""
	%ExtractList.modulate.a = clampf(_extract_list_left, 0.0, 1.0)  # Fades out over its last second.


## The soft pressure's mark on a descent's floor: hidden while calm, "PRESSURE" in amber once warned,
## "PRESSURE  ·  WAVE n" in red once its waves come.
func _update_pressure_mark() -> void:
	var level := _raid.get_parent() as FloorLevel
	var pressure := level.pressure if level else null
	var state := pressure.state() if pressure else ""
	_pressure_mark.visible = state != ""
	if state == "":
		return
	var text := "PRESSURE  ·  WAVE %d" % pressure.waves if state == "waves" else "PRESSURE"
	if _pressure_mark.text != text:
		_pressure_mark.text = text
	_pressure_mark.add_theme_color_override("font_color", CLOSED_COLOR if state == "waves" else EXTRACT_BLOCKED_COLOR)


## The extract list (BBCode): "EXTRACTS", then each of your extracts with its mark (Open, Unknown,
## Closed or what it still needs), green when you can use it, amber while a condition isn't met, red
## when it's closed, grey while unknown. On a generated floor only those you've found (ExtractZone.found).
func extract_list_text() -> String:
	if _raid == null:
		return ""
	var zones := _raid.available_extracts().filter(func(zone: ExtractZone) -> bool: return zone.found)
	if zones.is_empty():
		return ""
	var lines := ["[%s][b]EXTRACTS[/b]  (%s)" % [_panel_side, Settings.key_label("show_extracts")]]
	for zone in zones:
		var color: Color = ExtractZone.STATE_COLORS[zone.status_state(player)]
		lines.append("[color=#%s]%s  ·  %s[/color]" % [color.to_html(false), zone.extract_name, zone.status_for(player)])
	return "\n".join(lines) + "[/%s]" % _panel_side


## The F prompt, the extract countdown and TRICK SHOT READY.
func _update_raid_prompts() -> void:
	_trick_ready.visible = player != null and player.trick_window_left > 0.0 and not player.is_dead
	if _trick_ready.visible:
		_trick_ready.text = "TRICK SHOT READY  %.1f" % player.trick_window_left
	var target := player.focused_interactable if player and not player.ui_open and not player.is_dead else null
	_prompt_row.visible = target != null and not InputHub.touch_controls_visible()  # On touch the Interact button says it.
	if target:
		_prompt.text = target.interact_text()
	if target != _prompt_target:  # Recoloured only when what's in reach changes.
		_prompt_target = target
		if _relic_view:  # The hover highlight for an item on offer in the world (DESIGN.md §6.10).
			var needs: Array = target.synergy_needs() if target and target.has_method("synergy_needs") else []
			if needs != _relic_view.synergy_needs:
				_relic_view.synergy_needs = needs
		var loose := target as LootPickup
		if loose and loose.item:
			Palette.paint_item(_prompt, loose.item)
		elif _prompt.has_meta(&"rarity"):
			_prompt.remove_meta(&"rarity")
			_prompt.add_theme_color_override("font_color", NORMAL_COLOR)
	var left := _raid.extract_remaining() if _raid else -1.0
	var blocked := _raid.extract_block() if _raid else ""
	var site := placing_site()
	_extract.visible = left >= 0.0 or blocked != "" or site != null
	_extract_ring.visible = (left >= 0.0 or site != null) and not player.is_dead
	if _extract_ring.visible:
		_extract_ring.queue_redraw()
	if site:
		_extract.text = "PLACING  %.1f" % maxf(site.seconds() - site.held, 0.0)
		_extract.add_theme_color_override("font_color", QUEST_COLOR)
	elif left >= 0.0:
		_extract.text = "EXTRACTING  %.1f" % left
		_extract.add_theme_color_override("font_color", EXTRACT_COLOR)
	elif blocked != "":
		_extract.text = "CAN'T EXTRACT: %s" % blocked.to_upper()
		_extract.add_theme_color_override("font_color", EXTRACT_BLOCKED_COLOR)


## The extract countdown ring around the player: fills clockwise from the top (the seconds are in the
## EXTRACTING line).
func _draw_extract_ring() -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null or player == null or _raid == null:
		return
	var centre := camera.unproject_position(player.global_position + Vector3.UP * 0.9)
	var site := placing_site()
	var progress := site.place_progress() if site else _raid.extract_progress()
	var color := QUEST_COLOR if site else EXTRACT_COLOR
	_extract_ring.draw_arc(centre, RING_RADIUS, 0.0, TAU, 64, Color(UiTheme.OUTLINE, 0.55), RING_WIDTH + 4.0, true)
	_extract_ring.draw_arc(centre, RING_RADIUS, 0.0, TAU, 64, Color(color, 0.25), RING_WIDTH, true)
	if progress > 0.0:
		_extract_ring.draw_arc(centre, RING_RADIUS, -PI / 2.0, -PI / 2.0 + TAU * progress, 64, color, RING_WIDTH, true)


func _on_trick_shot_ready() -> void:
	_sting.pitch_scale = 0.6
	_sting.volume_db = -8.0
	_sting.play()


## A trick shot hit: the sting; a kill gets the banner too.
func _on_trick_shot_hit(target: Actor, _damage: float, _at: Vector3, killed: bool) -> void:
	_sting.pitch_scale = 1.0
	_sting.volume_db = 0.0
	_sting.play()
	if killed:
		var config := _raid.config if _raid else RAID_CONFIG
		show_trick_banner("%s DOWN  ·  +%d XP  ·  +%d DRIP" % [target.display_name().to_upper(), config.xp_trick_kill, config.drip_trick_kill])


## The kill banner: a dark band across the screen with "360 TRICK SHOT" sliding in, then fading.
func show_trick_banner(detail: String) -> void:
	_banner_detail.text = detail
	if _room_banner:
		_room_banner.hide()
	_banner.show()
	_banner.modulate.a = 1.0
	if _banner_tween:
		_banner_tween.kill()
	var reduced: bool = Settings.get_value("accessibility", "reduce_flashing")
	_banner.scale = Vector2(1.0, 0.2 if not reduced else 1.0)
	_banner_title.position.x = -260.0 if not reduced else 0.0
	_banner_tween = create_tween()
	_banner_tween.set_parallel()
	_banner_tween.tween_property(_banner, "scale:y", 1.0, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_banner_tween.tween_property(_banner_title, "position:x", 0.0, 0.3).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_banner_tween.chain().tween_property(_banner, "modulate:a", 0.0, 0.5).set_delay(BANNER_TIME - 0.5)
	_banner_tween.chain().tween_callback(_banner.hide)


func _build_banner() -> void:
	_banner = Control.new()
	_banner.name = "TrickBanner"
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.anchor_left = 0.0
	_banner.anchor_right = 1.0
	_banner.anchor_top = 0.22
	_banner.anchor_bottom = 0.22
	_banner.offset_bottom = 120.0
	_banner.pivot_offset = Vector2(0, 60)
	_banner.hide()
	_root.add_child(_banner)
	var band := ColorRect.new()
	band.color = Color(UiTheme.BG, 0.72)
	band.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.add_child(band)
	for edge in [0.0, 1.0]:
		var line := ColorRect.new()
		line.color = Player.TRICK_COLOR
		line.anchor_right = 1.0
		line.anchor_top = edge
		line.anchor_bottom = edge
		line.offset_top = -2.0 if edge > 0.0 else 0.0
		line.offset_bottom = 0.0 if edge > 0.0 else 2.0
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_banner.add_child(line)
	_banner_title = Label.new()
	_banner_title.name = "Title"
	_banner_title.text = "★  360 TRICK SHOT  ★"
	_banner_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_title.anchor_right = 1.0
	_banner_title.offset_top = 10.0
	_banner_title.offset_bottom = 72.0
	_banner_title.add_theme_font_size_override("font_size", 48)
	_banner_title.add_theme_color_override("font_color", Player.TRICK_COLOR)
	_banner_title.add_theme_color_override("font_outline_color", Color(UiTheme.OUTLINE, 0.9))
	_banner_title.add_theme_constant_override("outline_size", 10)
	_banner_title.add_theme_color_override("font_shadow_color", Color(UiTheme.OUTLINE, 0.6))
	_banner_title.add_theme_constant_override("shadow_offset_x", 3)
	_banner_title.add_theme_constant_override("shadow_offset_y", 3)
	_banner.add_child(_banner_title)
	_banner_detail = Label.new()
	_banner_detail.name = "Detail"
	_banner_detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_detail.anchor_right = 1.0
	_banner_detail.offset_top = 74.0
	_banner_detail.offset_bottom = 110.0
	_banner_detail.add_theme_font_size_override("font_size", 20)
	_banner_detail.add_theme_color_override("font_color", UiTheme.TEXT_BRIGHT)
	_banner.add_child(_banner_detail)


## Energy and hydration bars under stamina; effect lists and the E hint beside the body; the use
## progress bar above the player.
func _build_consumables() -> void:
	var rows: VBoxContainer = _bar.get_parent()
	var line := HBoxContainer.new()
	line.name = "Metabolism"
	line.add_theme_constant_override("separation", 12)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_child(line)
	rows.move_child(line, _bar.get_index() + 1)
	var energy := _metabolism_bar(line, "ENERGY", ENERGY_COLOR)
	_energy_label = energy[0]
	_energy_bar = energy[1]
	var hydration := _metabolism_bar(line, "WATER", HYDRATION_COLOR)
	_hydration_label = hydration[0]
	_hydration_bar = hydration[1]
	_metabolism_warning = Label.new()
	_metabolism_warning.name = "MetabolismWarning"
	_metabolism_warning.add_theme_font_size_override("font_size", 14)
	_metabolism_warning.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_metabolism_warning.hide()
	rows.add_child(_metabolism_warning)
	rows.move_child(_metabolism_warning, line.get_index() + 1)
	# Exhaustion and Dehydration blur the view: drawn first, under the rest of the HUD.
	_blur = ColorRect.new()
	_blur.name = "DepletedBlur"
	_blur.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_blur.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var blur_material := ShaderMaterial.new()
	blur_material.shader = BLUR_SHADER
	_blur.material = blur_material
	_blur.hide()
	_root.add_child(_blur)
	_root.move_child(_blur, 0)
	# Long messages ("Propital ...: regeneration +1.0 HP/s, painkiller") wrap instead of widening the panel.
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_message.custom_minimum_size.x = _bar.custom_minimum_size.x
	_stim_icons = StimIcons.new()
	_stim_icons.name = "StimIcons"
	_stim_icons.health = player.health if player else null
	_stim_icons.hide()
	var health_panel: Control = %Silhouette.get_parent().get_parent()
	_bottom_left.add_child(_stim_icons)
	_bottom_left.move_child(_stim_icons, health_panel.get_index())
	var info: VBoxContainer = %StatusList.get_parent()
	_buffs = _info_label(info, "Buffs", BUFF_COLOR)
	_drawbacks = _info_label(info, "Drawbacks", DRAWBACK_COLOR)
	_treat_hint = _info_label(info, "TreatHint", Color(NORMAL_COLOR, 0.75))
	_use_label = _add_center_label(USE_ROW, 24, NORMAL_COLOR)
	_use_label.name = "UseLabel"
	_use_bar = ProgressBar.new()
	_use_bar.name = "UseBar"
	_use_bar.show_percentage = false
	_use_bar.max_value = 1.0
	_use_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_use_bar.anchor_left = 0.5
	_use_bar.anchor_right = 0.5
	_use_bar.anchor_top = 1.0
	_use_bar.anchor_bottom = 1.0
	_use_bar.offset_left = -170.0
	_use_bar.offset_right = 170.0
	_use_bar.offset_top = USE_ROW + 42.0
	_use_bar.offset_bottom = USE_ROW + 52.0
	_use_bar.add_theme_stylebox_override("background", UiTheme.bar_style(Color(UiTheme.OUTLINE, 0.55)))
	_use_bar.add_theme_stylebox_override("fill", UiTheme.bar_style(BUFF_COLOR))
	_use_bar.hide()
	_root.add_child(_use_bar)


## A small "ENERGY 74" label and bar in `parent`: returns [label, bar].
func _metabolism_bar(parent: Control, title: String, color: Color) -> Array:
	var box := VBoxContainer.new()
	box.name = title.capitalize()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 2)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(box)
	var label := Label.new()
	label.add_theme_font_size_override("font_size", 13)
	label.add_theme_color_override("font_color", Color(NORMAL_COLOR, 0.85))
	label.text = title
	box.add_child(label)
	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(0, 8)
	bar.show_percentage = false
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_theme_stylebox_override("background", UiTheme.bar_style(Color(UiTheme.OUTLINE, 0.5)))
	bar.add_theme_stylebox_override("fill", UiTheme.bar_style(color))
	box.add_child(bar)
	return [label, bar]


func _info_label(parent: Control, node_name: String, color: Color) -> Label:
	var label := Label.new()
	label.name = node_name
	label.add_theme_font_size_override("font_size", 14)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = 240.0
	label.hide()
	parent.add_child(label)
	return label


## The F prompt: the interact button's icon for the device in use, then what it would do.
func _build_prompt() -> void:
	var centre := CenterContainer.new()
	centre.name = "Prompt"
	centre.anchor_left = 0.0
	centre.anchor_right = 1.0
	centre.anchor_top = 1.0
	centre.anchor_bottom = 1.0
	centre.offset_left = ROW_INSET
	centre.offset_right = -ROW_INSET
	centre.offset_top = PROMPT_ROW
	centre.offset_bottom = PROMPT_ROW + 40.0
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	centre.hide()
	_root.add_child(centre)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	centre.add_child(row)
	_prompt_icon = PromptIcon.new()
	_prompt_icon.action = "interact"
	_prompt_icon.icon_size = 30.0
	_prompt_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_prompt_icon)
	_prompt = Label.new()
	_prompt.add_theme_font_size_override("font_size", 22)
	_prompt.add_theme_color_override("font_color", NORMAL_COLOR)
	_prompt.add_theme_color_override("font_outline_color", UiTheme.OUTLINE)
	_prompt.add_theme_constant_override("outline_size", 6)
	_prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_prompt)
	_prompt_row = centre


## A label across the top centre, `from_top` pixels down (the toasts under the compass).
func _add_top_label(from_top: float, size: int, color: Color) -> Label:
	var label := _add_center_label(0.0, size, color)
	label.anchor_top = 0.0
	label.anchor_bottom = 0.0
	label.offset_top = from_top
	label.offset_bottom = from_top + size * 1.6
	return label


## The compass at the top centre (Compass): the player's heading, the tracked quests' objectives and the
## extracts you know.
func _build_compass() -> void:
	_compass = Compass.new()
	_compass.player = player
	_compass.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_compass.offset_left = -_compass.custom_minimum_size.x * 0.5
	_compass.offset_right = _compass.custom_minimum_size.x * 0.5
	_compass.offset_top = COMPASS_TOP
	_compass.offset_bottom = COMPASS_TOP + _compass.custom_minimum_size.y
	_root.add_child(_compass)


## Loot toasts: "+ Bandage ×2" in the item's rarity colour over the ammo panel when something is picked up
## off the ground (newest at the bottom), and the ticks on the stamina bar for each roll it holds.
func _build_loot_toasts() -> void:
	_loot_toasts = VBoxContainer.new()
	_loot_toasts.name = "LootToasts"
	_loot_toasts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_loot_toasts.add_theme_constant_override("separation", 0)
	var rows: Control = %WeaponName.get_parent()
	rows.add_child(_loot_toasts)
	rows.move_child(_loot_toasts, 0)
	if player:
		player.picked_up.connect(show_loot_toast)
	_roll_ticks = RollTicks.new()
	_roll_ticks.name = "RollTicks"
	_roll_ticks.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bar.add_child(_roll_ticks)


## A loot toast for `count` of `item` (picked up off the ground).
func show_loot_toast(item: ItemData, count: int) -> void:
	var label := Label.new()
	label.text = "+ %s%s  ·  %s" % [item.display_name, "  ×%d" % count if count > 1 else "", Palette.item_letter(item)]
	label.theme_type_variation = &"HudLabel"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.clip_text = true
	Palette.paint_item(label, item)
	label.set_meta(&"left", LOOT_TOAST_TIME)
	_loot_toasts.add_child(label)
	while _loot_toasts.get_child_count() > LOOT_TOASTS:
		var oldest := _loot_toasts.get_child(0)
		_loot_toasts.remove_child(oldest)
		oldest.queue_free()


func _update_loot_toasts(delta: float) -> void:
	for label: Label in _loot_toasts.get_children():
		var left: float = label.get_meta(&"left") - delta
		label.set_meta(&"left", left)
		label.modulate.a = clampf(left, 0.0, 1.0)
		if left <= 0.0:
			_loot_toasts.remove_child(label)
			label.queue_free()


## Short messages ("Can't roll: overweight") have their own place at the bottom centre, under the prompt.
func _place_message() -> void:
	_message.reparent(_root, false)
	_message.anchor_left = 0.0
	_message.anchor_right = 1.0
	_message.anchor_top = 1.0
	_message.anchor_bottom = 1.0
	_message.offset_left = ROW_INSET
	_message.offset_right = -ROW_INSET
	_message.offset_top = MESSAGE_ROW
	_message.offset_bottom = MESSAGE_ROW + 30.0
	_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


## The HUD's parts by name, for the layout check (DESIGN.md §13.9): the panels, the compass, the tracker,
## the toasts and prompts in their places, the Relic bar.
func layout_parts() -> Dictionary:
	var parts := {"Compass": _compass, "TopRight": %TopRight, "QuestTracker": _tracker, "BottomLeft": _bottom_left, "BottomRight": %BottomRight,
		"LootToasts": _loot_toasts, "PoiLabel": _poi_box, "SkillToast": _skill_toast, "QuestToast": _quest_toast, "Prompt": _prompt_row,
		"ExtractCountdown": _extract, "TrickReady": _trick_ready, "UseLabel": _use_label, "UseBar": _use_bar, "Message": _message,
		"RelicBar": _relic_view, "TrialBar": _trial_bar}
	if _minimap:
		parts["Minimap"] = _minimap
	return parts


## The fixed panels showing (the body panel, the raid's or floor's panel, the bottom right panel, the
## minimap, the Relic bar; DESIGN.md §13.9) as rects on screen, in the canvas's pixels (1920 x 1080 at
## 16:9): what the camera keeps you clear of on a floor (safe_area()) and a door's key label stays off
## (Door). The toasts and prompts come and go: not these.
func panel_rects() -> Array[Rect2]:
	var result: Array[Rect2] = []
	for control: Control in [_bottom_left, %TopRight, %BottomRight, _minimap, _relic_view]:
		if control and control.is_visible_in_tree() and control.size.x > 0.0 and control.size.y > 0.0:
			var xform := control.get_global_transform_with_canvas()
			result.append(Rect2(xform.origin, control.size * xform.get_scale()))
	return result


## Where the camera keeps you on a floor (DESIGN.md §13.6, §13.9), as shares of the screen (0-1 from its
## top left): `keep` of its half width and height round the middle, cut clear of each fixed panel
## (panel_rects(), PANEL_GAP of the screen from it) from whichever side loses the least of it.
func safe_area(keep: float) -> Rect2:
	var screen := get_viewport().get_visible_rect()
	var panels: Array[Rect2] = []
	for rect in panel_rects():
		panels.append(Rect2((rect.position - screen.position) / screen.size, rect.size / screen.size))
	return cut_clear(Rect2(Vector2.ONE * (0.5 - keep / 2.0), Vector2.ONE * keep), panels)


## `area` with each of `panels` (all in shares of the screen) cut off it, PANEL_GAP clear, from the side
## that leaves the most of it, never cutting the screen's middle out.
static func cut_clear(area: Rect2, panels: Array[Rect2]) -> Rect2:
	var middle := Vector2(0.5, 0.5)
	for panel in panels:
		var grown := panel.grow(PANEL_GAP)
		if not grown.intersects(area):
			continue
		var best := Rect2()
		for cut: Rect2 in [Rect2(Vector2(grown.end.x, area.position.y), Vector2(area.end.x - grown.end.x, area.size.y)),
				Rect2(area.position, Vector2(grown.position.x - area.position.x, area.size.y)),
				Rect2(Vector2(area.position.x, grown.end.y), Vector2(area.size.x, area.end.y - grown.end.y)),
				Rect2(area.position, Vector2(area.size.x, grown.position.y - area.position.y))]:
			if cut.size.x > 0.0 and cut.size.y > 0.0 and cut.has_point(middle) and cut.get_area() > best.get_area():
				best = cut
		if best.get_area() > 0.0:
			area = best
	return area


## On a generated floor (DESIGN.md §13.9): `map` (FloorMap, sized) docks in the top right corner, and the
## floor's panel (%TopRight) moves to the top left, FLOOR_PANEL_WIDTH wide, its text left-aligned; both
## scale with the HUD from their corners.
func dock_minimap(map: Control) -> void:
	_minimap = map
	var side := map.size
	map.anchor_left = 1.0
	map.anchor_right = 1.0
	map.anchor_top = 0.0
	map.anchor_bottom = 0.0
	map.offset_left = -DOCK_MARGIN - side.x
	map.offset_right = -DOCK_MARGIN
	map.offset_top = DOCK_MARGIN
	map.offset_bottom = DOCK_MARGIN + side.y
	map.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_root.add_child(map)
	InputHub.nudge_to_safe_area(map)
	var panel: Control = %TopRight
	panel.anchor_left = 0.0
	panel.anchor_right = 0.0
	panel.offset_left = DOCK_MARGIN
	panel.offset_right = DOCK_MARGIN + FLOOR_PANEL_WIDTH
	panel.offset_top = DOCK_MARGIN
	panel.grow_horizontal = Control.GROW_DIRECTION_END
	_panel_side = "left"
	%RaidInfo.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_pressure_mark.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	panel.remove_meta("safe_offsets")  # Its new place is the one the safe area nudges from.
	InputHub.nudge_to_safe_area(panel)
	_update_tracker()
	_update_raid_clock()
	_apply_settings()


# --- Relics (DESIGN.md §6.10) ---------------------------------------------------------------------------

## The Relic bar (above the weapon panel, right-aligned, scaled with it) and the SYNERGY! banner.
func _build_relic_hud() -> void:
	_relic_view = RelicBarView.new()
	_relic_view.anchor_left = 1.0
	_relic_view.anchor_right = 1.0
	_relic_view.anchor_top = 1.0
	_relic_view.anchor_bottom = 1.0
	_relic_view.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_relic_view.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_root.add_child(_relic_view)
	_relic_view.visible = player != null
	if player:
		_relic_view.show_bar(player.relics)
		player.synergy_found.connect(show_synergy_banner)
	_synergy_banner = Control.new()
	_synergy_banner.name = "SynergyBanner"
	_synergy_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_synergy_banner.anchor_right = 1.0
	_synergy_banner.anchor_top = 0.22
	_synergy_banner.anchor_bottom = 0.22
	_synergy_banner.offset_bottom = 120.0
	_synergy_banner.pivot_offset = Vector2(0, 60)
	_synergy_banner.hide()
	_root.add_child(_synergy_banner)
	var band := ColorRect.new()
	band.color = Color(UiTheme.BG, 0.72)
	band.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_synergy_banner.add_child(band)
	for edge in [0.0, 1.0]:
		var line := ColorRect.new()
		line.color = RelicLook.SYNERGY_COLOR
		line.anchor_right = 1.0
		line.anchor_top = edge
		line.anchor_bottom = edge
		line.offset_top = -2.0 if edge > 0.0 else 0.0
		line.offset_bottom = 0.0 if edge > 0.0 else 2.0
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_synergy_banner.add_child(line)
	_synergy_title = Label.new()
	_synergy_title.name = "Title"
	_synergy_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_synergy_title.anchor_right = 1.0
	_synergy_title.offset_top = 10.0
	_synergy_title.offset_bottom = 72.0
	_synergy_title.add_theme_font_size_override("font_size", 46)
	_synergy_title.add_theme_color_override("font_color", RelicLook.SYNERGY_COLOR)
	_synergy_title.add_theme_color_override("font_outline_color", Color(UiTheme.OUTLINE, 0.9))
	_synergy_title.add_theme_constant_override("outline_size", 10)
	_synergy_banner.add_child(_synergy_title)
	_synergy_detail = Label.new()
	_synergy_detail.name = "Detail"
	_synergy_detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_synergy_detail.anchor_right = 1.0
	_synergy_detail.offset_top = 74.0
	_synergy_detail.offset_bottom = 110.0
	_synergy_detail.add_theme_font_size_override("font_size", 20)
	_synergy_detail.add_theme_color_override("font_color", UiTheme.TEXT_BRIGHT)
	_synergy_banner.add_child(_synergy_detail)


## "SYNERGY!  WILDFIRE" with what it does, sliding in like the trick-shot banner, then fading.
func show_synergy_banner(id: String) -> void:
	_synergy_title.text = "SYNERGY!  %s" % SynergyTable.name_of(id).to_upper()
	_synergy_detail.text = str(SynergyTable.get_synergy(id).get("text", ""))
	_banner.hide()
	if _room_banner:
		_room_banner.hide()
	_synergy_banner.show()
	_synergy_banner.modulate.a = 1.0
	if _synergy_tween:
		_synergy_tween.kill()
	var reduced: bool = Settings.get_value("accessibility", "reduce_flashing")
	_synergy_banner.scale = Vector2(1.0, 0.2 if not reduced else 1.0)
	_synergy_tween = create_tween()
	_synergy_tween.tween_property(_synergy_banner, "scale:y", 1.0, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_synergy_tween.tween_property(_synergy_banner, "modulate:a", 0.0, 0.5).set_delay(BANNER_TIME - 0.5)
	_synergy_tween.tween_callback(_synergy_banner.hide)
	_sting.pitch_scale = 1.3
	_sting.volume_db = -4.0
	_sting.play()


## A Combat room's trial bar under the toasts (DESIGN.md §5.2): `text` in `color` ("TIMED TRIAL  ·  0:27",
## "NO RELOADING", "AMBUSH  ·  WAVE 1 OF 2"); "" hides it.
func show_trial(text: String, color := UiTheme.AMBER) -> void:
	_trial_bar.text = text
	_trial_bar.add_theme_color_override("font_color", color)
	_trial_bar.visible = text != ""


## The trial bar's text while it shows ("" when it doesn't).
func trial_text() -> String:
	return _trial_bar.text if _trial_bar.visible else ""


## "ROOM CLEARED" on a short band across the top quarter (the trick-shot banner's place) with `detail`
## under it, for combat_rooms.json cleared banner_seconds; it replaces the other banners.
func show_room_banner(title: String, detail: String, color := UiTheme.GOOD) -> void:
	_room_title.text = title
	_room_title.add_theme_color_override("font_color", color)
	_room_detail.text = detail
	for line: ColorRect in _room_banner.get_children().filter(func(child: Node) -> bool: return child is ColorRect and child.name.begins_with("Rule")):
		line.color = color
	_banner.hide()
	_synergy_banner.hide()
	_room_banner.show()
	_room_banner.modulate.a = 1.0
	if _room_tween:
		_room_tween.kill()
	var seconds := PmcAi.number(CombatRooms.cleared(), "banner_seconds", 1.6)
	var reduced: bool = Settings.get_value("accessibility", "reduce_flashing")
	_room_banner.scale = Vector2(1.0, 0.2 if not reduced else 1.0)
	_room_tween = create_tween()
	_room_tween.tween_property(_room_banner, "scale:y", 1.0, 0.15).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_room_tween.tween_property(_room_banner, "modulate:a", 0.0, 0.4).set_delay(maxf(seconds - 0.4, 0.1))
	_room_tween.tween_callback(_room_banner.hide)


## The ROOM CLEARED banner's title while it shows ("" when it doesn't).
func room_banner_text() -> String:
	return _room_title.text if _room_banner.visible else ""


func _build_room_banner() -> void:
	_room_banner = Control.new()
	_room_banner.name = "RoomBanner"
	_room_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_room_banner.anchor_right = 1.0
	_room_banner.anchor_top = 0.22
	_room_banner.anchor_bottom = 0.22
	_room_banner.offset_bottom = 96.0
	_room_banner.pivot_offset = Vector2(0, 48)
	_room_banner.hide()
	_root.add_child(_room_banner)
	var band := ColorRect.new()
	band.color = Color(UiTheme.BG, 0.7)
	band.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_room_banner.add_child(band)
	for edge in [0.0, 1.0]:
		var line := ColorRect.new()
		line.name = "Rule%d" % int(edge)
		line.color = UiTheme.GOOD
		line.anchor_right = 1.0
		line.anchor_top = edge
		line.anchor_bottom = edge
		line.offset_top = -2.0 if edge > 0.0 else 0.0
		line.offset_bottom = 0.0 if edge > 0.0 else 2.0
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_room_banner.add_child(line)
	_room_title = Label.new()
	_room_title.name = "Title"
	_room_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_room_title.anchor_right = 1.0
	_room_title.offset_top = 8.0
	_room_title.offset_bottom = 60.0
	_room_title.add_theme_font_size_override("font_size", 40)
	_room_title.add_theme_font_override("font", UiTheme.DISPLAY_FONT)
	_room_title.add_theme_color_override("font_outline_color", Color(UiTheme.OUTLINE, 0.9))
	_room_title.add_theme_constant_override("outline_size", 10)
	_room_banner.add_child(_room_title)
	_room_detail = Label.new()
	_room_detail.name = "Detail"
	_room_detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_room_detail.anchor_right = 1.0
	_room_detail.offset_top = 60.0
	_room_detail.offset_bottom = 90.0
	_room_detail.add_theme_font_size_override("font_size", 18)
	_room_detail.add_theme_color_override("font_color", UiTheme.TEXT_BRIGHT)
	_room_banner.add_child(_room_detail)


## The SYNERGY! banner's text while it shows ("" when it doesn't).
func synergy_banner_text() -> String:
	return _synergy_title.text if _synergy_banner.visible else ""


## The Relic bar sits right above the weapon panel (which grows with loot toasts), at its scale.
func _place_relic_view() -> void:
	var corner: Control = %BottomRight
	_relic_view.scale = corner.scale
	var top := corner.position.y + corner.size.y * (1.0 - corner.scale.y)
	var right := corner.position.x + corner.size.x
	_relic_view.position = Vector2(right - _relic_view.size.x * corner.scale.x, top - 6.0 - _relic_view.size.y * corner.scale.y)


## The ticks on the stamina bar, one for each roll's worth of stamina (DESIGN.md §13.2): the bar shows at a
## glance how many rolls you have.
class RollTicks extends Control:
	var cost := 0.0
	var maximum := 100.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		if cost <= 0.0 or maximum <= 0.0:
			return
		var at := cost
		while at < maximum - 0.01:
			var x := roundf(size.x * at / maximum)
			draw_line(Vector2(x, 0.0), Vector2(x, size.y), Color(UiTheme.OUTLINE, 0.8), 2.0)
			at += cost


func _add_center_label(from_bottom: float, size: int, color: Color) -> Label:
	var label := Label.new()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", UiTheme.OUTLINE)
	label.add_theme_constant_override("outline_size", 6)
	label.anchor_left = 0.0
	label.anchor_right = 1.0
	label.anchor_top = 1.0
	label.anchor_bottom = 1.0
	label.offset_left = ROW_INSET
	label.offset_right = -ROW_INSET
	label.offset_top = from_bottom
	label.offset_bottom = from_bottom + size * 1.6
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.hide()
	_root.add_child(label)
	return label


func _apply_settings() -> void:
	_root.modulate.a = Settings.get_value("interface", "hud_opacity")
	var hud_scale: float = Settings.get_value("interface", "hud_scale")
	for control: Control in [_bottom_left, %TopRight, %BottomRight]:
		control.scale = Vector2.ONE * hud_scale
	if _minimap:
		_minimap.scale = Vector2.ONE * hud_scale


func _process(delta: float) -> void:
	# Scale the panels from the corner they're anchored to.
	_bottom_left.pivot_offset = Vector2(0.0, _bottom_left.size.y)
	%TopRight.pivot_offset = Vector2(%TopRight.size.x if _panel_side == "right" else 0.0, 0.0)
	if _minimap:
		_minimap.pivot_offset = Vector2(_minimap.size.x, 0.0)
	%BottomRight.pivot_offset = %BottomRight.size
	_place_relic_view()
	_message_time -= delta
	_message.visible = _message_time > 0.0
	_quest_toast_left -= delta
	_quest_toast.visible = _quest_toast_left > 0.0
	_check_raid_level(delta)
	_skill_toast_left -= delta
	_skill_toast.visible = _skill_toast_left > 0.0
	_update_loot_toasts(delta)
	_tracker_left -= delta
	if _tracker_left <= 0.0:
		_tracker_left = 0.5
		_update_tracker()
	_extract_list_left = maxf(_extract_list_left - delta, 0.0)
	_update_raid_clock()
	if player == null:
		return
	_update_raid_prompts()
	_bar.max_value = player.stamina_cap()
	_bar.value = player.stamina
	var roll_cost: float = player.roll_cost() if player.config else 0.0
	_fill.bg_color = EXHAUSTED_COLOR if player.is_exhausted else (LOW_AMMO_COLOR if player.stamina < roll_cost else NORMAL_COLOR)
	if _roll_ticks.cost != roll_cost or _roll_ticks.maximum != _bar.max_value:
		_roll_ticks.cost = roll_cost
		_roll_ticks.maximum = _bar.max_value
		_roll_ticks.queue_redraw()
	var text := "%s  ·  noise %s" % [_move_text(), Settings.format_distance(player.noise_radius)]
	if player.is_exhausted:
		text += "  ·  exhausted"
	if player.is_overweight():
		text += "  ·  overweight %s" % Settings.format_weight(player.carried_weight_kg)
	elif player.is_encumbered():
		text += "  ·  heavy %s" % Settings.format_weight(player.carried_weight_kg)
	_state.text = text
	_update_health(delta)
	_update_status_chips()
	_update_consumables(delta)
	_update_ammo()
	_update_blind()

	var cover := player.cover
	_cover_panel.visible = cover != null
	if cover:
		var cover_text := "%s cover · %s" % ["Low" if cover.is_low else "High", MATERIAL_NAMES[cover.material]]
		if player.is_peeking:
			cover_text += " · peeking"
		elif not cover.can_peek:
			cover_text += " · no peek here"
		_cover_label.text = cover_text
		_cover_icon.color = PEEK_COLOR if player.is_peeking else NORMAL_COLOR


func _update_health(delta: float) -> void:
	var health := player.health
	%HealthTotal.text = "HP %d / %d" % [ceili(health.total()), roundi(health.max_total())]
	var lines := health.status_lines()
	%StatusList.text = "\n".join(lines)
	%StatusList.visible = not lines.is_empty()
	# Pain: dark red edges, slowly pulsing (steady with "reduce flashing").
	var target := 0.0
	if health.has_pain() and not player.is_dead:
		target = 1.0 if Settings.get_value("accessibility", "reduce_flashing") else 0.8 + 0.2 * sin(Time.get_ticks_msec() / 400.0)
	%PainVignette.modulate.a = move_toward(%PainVignette.modulate.a, target, delta * 2.0)


func _update_consumables(delta: float) -> void:
	var health := player.health
	var tuning := Consumables.CONFIG
	_set_metabolism(_energy_bar, _energy_label, "ENERGY", health.energy, tuning.max_energy, ENERGY_COLOR, tuning.low_threshold)
	_set_metabolism(_hydration_bar, _hydration_label, "WATER", health.hydration, tuning.max_hydration, HYDRATION_COLOR, tuning.low_threshold)
	_update_metabolism_warning(health)
	var buffs := health.effect_lines(false)
	_buffs.text = "\n".join(buffs)
	_buffs.visible = not buffs.is_empty()
	var drawbacks := health.effect_lines(true)
	_drawbacks.text = "\n".join(drawbacks)
	_drawbacks.visible = not drawbacks.is_empty()
	_hint_time -= delta
	if _hint_time <= 0.0:
		_hint_time = HINT_INTERVAL
		_treat_hint.text = treat_hint_text()
	_treat_hint.visible = _treat_hint.text != "" and player.using_item == null and not player.is_dead
	var item := player.using_item
	_use_label.visible = item != null and not player.is_dead
	_use_bar.visible = _use_label.visible
	if item:
		_use_label.text = "USING  %s  %.1f" % [item.data.display_name.to_upper(), maxf(player.use_time_left, 0.0)]
		_use_bar.value = player.use_progress()


## Under the bars: HUNGRY / THIRSTY (amber) below the low threshold, EXHAUSTION / DEHYDRATION (red) at
## 0, pulsing (steady with "reduce flashing"); and the blur over the view at 0.
func _update_metabolism_warning(health: BodyHealth) -> void:
	var words: Array[String] = []
	if health.has_dehydration():
		words.append("DEHYDRATION")
	elif health.is_thirsty():
		words.append("THIRSTY")
	if health.has_exhaustion():
		words.append("EXHAUSTION")
	elif health.is_hungry():
		words.append("HUNGRY")
	var depleted := health.has_dehydration() or health.has_exhaustion()
	_metabolism_warning.visible = not words.is_empty() and not player.is_dead
	if _metabolism_warning.visible:
		var hint := "losing HP: eat or drink now" if depleted else "stamina recovers slower"
		_metabolism_warning.text = "%s  ·  %s" % ["  ·  ".join(words), hint]
		var pulse := 1.0 if Settings.get_value("accessibility", "reduce_flashing") else 0.65 + 0.35 * absf(sin(Time.get_ticks_msec() / 350.0))
		_metabolism_warning.add_theme_color_override("font_color", Color(EXHAUSTED_COLOR if depleted else LOW_AMMO_COLOR, pulse))
	var amount := health.blur_amount() if not player.is_dead else 0.0
	_blur.visible = amount > 0.0
	if _blur.visible:
		if not Settings.get_value("accessibility", "reduce_flashing"):
			amount *= 0.85 + 0.15 * sin(Time.get_ticks_msec() / 900.0)  # Swimming in and out.
		(_blur.material as ShaderMaterial).set_shader_parameter("amount", amount)


## "E  Bandage: light bleed": what the use_item key would do now, or "" if nothing needs treating.
func treat_hint_text() -> String:
	if player == null or player.is_dead:
		return ""
	var pick := Consumables.quick_pick(player.inventory, player.health)
	if pick.has("item"):
		var where := " (%s)" % BodyHealth.PART_NAMES[pick.part].to_lower() if int(pick.part) >= 0 else ""
		return "%s  %s: %s%s" % [Settings.key_label("use_item"), (pick.item as ItemInstance).data.display_name,
			Consumables.problem_name(pick.problem), where]
	var reason := str(pick.get("reason", ""))
	return reason if reason.begins_with("Nothing in") else ""


func _set_metabolism(bar: ProgressBar, label: Label, title: String, value: float, maximum: float, color: Color, low: float) -> void:
	bar.max_value = maximum
	bar.value = value
	var shown := color
	if value <= 0.0:
		shown = EXHAUSTED_COLOR
	elif value <= low:
		shown = LOW_AMMO_COLOR
	(bar.get_theme_stylebox("fill") as StyleBoxFlat).bg_color = shown
	label.text = "%s  %d" % [title, ceili(snappedf(value, 0.1))]
	label.add_theme_color_override("font_color", shown if value <= low else Color(NORMAL_COLOR, 0.85))


func _update_blind() -> void:
	var amount := clampf(player.blind_fraction() * 1.5, 0.0, 1.0) if player.is_blind() else 0.0
	%BlindOverlay.visible = amount > 0.0
	# "Reduce flashing effects": fade to dark instead of a white flash.
	var reduced: bool = Settings.get_value("accessibility", "reduce_flashing")
	%BlindOverlay.color = Color(UiTheme.BG, amount * 0.92) if reduced else Color(UiTheme.TEXT_BRIGHT, amount)


func _update_ammo() -> void:
	var weapon := player.weapon
	%BottomRight.visible = weapon.has_gun() or player.using_binoculars
	var gear: Array[String] = []
	if player.using_binoculars:
		gear.append("Binoculars in hand: can't shoot")
	else:
		var optic := VisionSystem.config.optic(weapon.optic)
		gear.append(optic.display_name if optic else "Iron sights")
	if player.flashlight_on:
		gear.append("flashlight on")
	%GearLine.text = "  ·  ".join(gear)
	if not weapon.has_gun():
		return
	var magazine := weapon.data.magazine_size
	%WeaponName.text = weapon.display_name().to_upper()
	%Rounds.text = str(weapon.rounds)
	var color := NORMAL_COLOR
	if weapon.rounds == 0:
		color = EMPTY_COLOR
	elif weapon.rounds * 3 <= magazine:
		color = LOW_AMMO_COLOR
	%Rounds.add_theme_color_override("font_color", color if not weapon.is_reloading else Color(color, 0.45))
	%MagSize.text = "/ %d" % magazine
	%Spare.text = "+%d" % weapon.spare_rounds if weapon.spare_rounds >= 0 else ""
	%Spare.add_theme_color_override("font_color", EMPTY_COLOR if weapon.spare_rounds == 0 else Color(NORMAL_COLOR, 0.8))
	%AmmoType.text = _weapon_state_text()
	%AmmoType.add_theme_color_override("font_color", EMPTY_COLOR if weapon.is_jammed or weapon.data.missing_part != "" \
		else Color(NORMAL_COLOR, 0.8))
	%ReloadBar.visible = weapon.is_reloading or weapon.is_clearing
	%ReloadBar.value = weapon.reload_progress()
	_update_pool()


## A special weapon's ammo pool (DESIGN.md §6.9): a bar in its bullet colour under the round count, how
## full its pool is (magazine and pool together; full for one that never runs out), and the spare count
## is its pool ("+∞" if it never runs out).
func _update_pool() -> void:
	var gun := player.held_gun()
	var special := gun != null and SpecialWeapons.is_special(gun.data) and player.weapon.has_gun()
	_pool_bar.visible = special
	if not special:
		return
	_pool_bar.value = SpecialWeapons.pool_fraction(gun)
	_pool_bar.tooltip_text = "Ammo pool: " + SpecialWeapons.pool_text(gun)
	_pool_fill.bg_color = player.weapon.bullet_color
	if player.weapon.spare_rounds < 0:
		%Spare.text = "+∞"
	if not player.weapon.is_reloading and not player.weapon.is_jammed:
		var charge := "  ·  CHARGE %d%%" % roundi(player.weapon.charge_level * 100.0) if player.weapon.charge_level > 0.0 else ""
		%AmmoType.text = "POOL %s  ·  %s%s" % [SpecialWeapons.pool_text(gun), player.weapon.data.fire_mode_text(), charge]


## The pool bar (under the ammo panel's rows) and the status chips (over the health list): what the
## statuses on you are (StatusEffects, DESIGN.md §13.5.1), each in its colour with its stacks and the
## seconds left.
func _build_special_hud() -> void:
	_pool_bar = ProgressBar.new()
	_pool_bar.name = "PoolBar"
	_pool_bar.show_percentage = false
	_pool_bar.max_value = 1.0
	_pool_bar.custom_minimum_size = Vector2(0, 6)
	_pool_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var back := StyleBoxFlat.new()
	back.bg_color = Color(UiTheme.BG, 0.6)
	_pool_fill = StyleBoxFlat.new()
	_pool_fill.bg_color = UiTheme.TEXT_BRIGHT
	_pool_bar.add_theme_stylebox_override("background", back)
	_pool_bar.add_theme_stylebox_override("fill", _pool_fill)
	_pool_bar.hide()
	%AmmoType.add_sibling(_pool_bar)
	_status_row = HFlowContainer.new()
	_status_row.name = "StatusChips"
	_status_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status_row.add_theme_constant_override("h_separation", 6)
	_status_row.hide()
	var info: VBoxContainer = %StatusList.get_parent()
	info.add_child(_status_row)
	info.move_child(_status_row, %StatusList.get_index())


## The status chips: rebuilt when what's on you changes, their seconds updated every frame.
func _update_status_chips() -> void:
	var on_you: Array[Dictionary] = []
	if player.statuses:
		on_you = player.statuses.list()
	_status_row.visible = not on_you.is_empty()
	var kinds := ",".join(on_you.map(func(status: Dictionary) -> String: return str(status.kind)))
	if kinds != _status_kinds:
		_status_kinds = kinds
		for child in _status_row.get_children():
			_status_row.remove_child(child)
			child.queue_free()
		for status in on_you:
			var chip := Label.new()
			chip.name = str(status.kind).capitalize()
			chip.add_theme_font_size_override("font_size", 15)
			chip.add_theme_color_override("font_color", StatusEffects.color(str(status.kind)))
			chip.add_theme_color_override("font_outline_color", Color(UiTheme.BG, 0.85))
			chip.add_theme_constant_override("outline_size", 4)
			chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_status_row.add_child(chip)
	for i in mini(on_you.size(), _status_row.get_child_count()):
		var status := on_you[i]
		var chip := _status_row.get_child(i) as Label
		var stacks := int(status.stacks)
		chip.text = "%s%s %.1fs" % [StatusEffects.tag(str(status.kind)), " ×%d" % stacks if stacks > 1 else "", float(status.left)]


## Under the round count: reloading, a jam, a missing part, or the loaded ammo and fire mode.
func _weapon_state_text() -> String:
	var weapon := player.weapon
	if weapon.is_clearing:
		return "CLEARING JAM"
	if weapon.is_jammed:
		return "JAMMED  ·  %s to clear" % Settings.key_label("reload")
	if weapon.data.missing_part != "":
		return "NO %s" % weapon.data.missing_part.to_upper()
	if weapon.is_reloading:
		return "RELOADING"
	return "%s  ·  %s" % [player.ammo_label(), weapon.data.fire_mode_text()]


func _move_text() -> String:
	if player.is_dead:
		return "Dead"
	match player.move_state:
		Actor.Move.ROLL:
			return "Rolling"
		Actor.Move.COVER:
			return "Peeking" if player.is_peeking else "In cover"
	if player.is_crouching:
		return "Crouching"
	match player.move_state:
		Actor.Move.WALK:
			return "Walking"
		Actor.Move.SPRINT:
			return "Sprinting"
	return "Standing"
