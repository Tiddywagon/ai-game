extends CanvasLayer
## Death screen (DESIGN.md §16.5): says what killed you (who, with what, where it hit, from how far,
## or what you bled out from), shows your body as it was and a few raid stats. CONTINUE goes on to the
## raid summary (kills, loot, experience, gear and insurance); without a raid ending to show, it
## returns to the main menu.

## CONTINUE pressed: the level shows the raid summary.
signal continued

const MAIN_MENU := "res://ui/main_menu.tscn"
const FADE_TIME := 0.6


var _has_summary := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	%MenuButton.pressed.connect(_on_continue)
	%Root.modulate.a = 0.0
	create_tween().tween_property(%Root, "modulate:a", 1.0, FADE_TIME)


func show_death(player: Player, raid_seconds: float, outcome: RaidOutcome = null) -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var lines := describe(player.health.death_cause)
	%Cause.text = lines[0]
	%Detail.text = lines[1]
	%Detail.visible = lines[1] != ""
	%Silhouette.health = player.health
	var statuses := player.health.status_lines()
	statuses.append_array(player.health.effect_lines(false))
	statuses.append_array(player.health.effect_lines(true))
	%Statuses.text = "\n".join(statuses) if not statuses.is_empty() else "No status effects"
	var map := MapInfo.find(GameState.raid.get("map", ""))
	if GameState.raid.has("floor"):  # A descent's floor.
		_stat("Floor", FloorRun.floor_text(int(GameState.raid.floor)))
	else:
		_stat("Map", map.display_name if map else "Test Yard")
	var side := "Scav" if player.side == Actor.Side.SCAV else Factions.display_name(player.faction) if player.faction != &"" else "PMC"
	_stat("Side", outcome.side_text() if outcome else side)
	_stat("Time in raid", "%d:%02d" % [int(raid_seconds) / 60, int(raid_seconds) % 60])
	_stat("Kills", outcome.kills_text() if outcome else str(player.kills))
	_show_gear(player)
	_has_summary = outcome != null
	%MenuButton.text = "CONTINUE" if _has_summary else "BACK TO MENU"
	%MenuButton.grab_focus()


## Headline and detail line for a BodyHealth death cause, e.g.
## ["Shot in the head by a Scav", "AK-74N  ·  5.45x39 PS  ·  50 damage  ·  23 m"].
static func describe(cause: Dictionary) -> Array[String]:
	var fatal := _part_name(cause.get("fatal_part", -1))
	match cause.get("kind", ""):
		"shot":
			var part := _part_name(cause.part)
			var headline := "Shot in the %s by a %s" % [part, cause.get("attacker", "unknown attacker")]
			var details: Array[String] = []
			for key in ["weapon", "ammo"]:
				if cause.get(key, "") != "":
					details.append(cause[key])
			details.append("%d damage" % roundi(cause.damage))
			if cause.has("distance"):
				details.append(Settings.format_distance(cause.distance))
			var detail := "  ·  ".join(details)
			if part != fatal:
				detail += "\nThe %s was already gone: the damage spread to your %s." % [part, fatal]
			return [headline, detail]
		"melee":
			var part := _part_name(cause.part)
			return ["Hit in the %s by a %s" % [part, cause.get("attacker", "someone")],
				"%s  ·  %d damage" % [cause.get("weapon", "Melee"), roundi(cause.damage)]]
		"explosion":
			var thrower := " thrown by a %s" % cause.attacker if cause.get("attacker", "") != "" else ""
			return ["Caught in the blast of a %s%s" % [str(cause.get("weapon", "grenade")).to_lower(), thrower],
				"%d damage to the %s" % [roundi(cause.damage), _part_name(cause.part)]]
		"bleed":
			var kind := "Heavy bleed" if cause.bleed == BodyHealth.Bleed.HEAVY else "Light bleed"
			var detail := "%s from the %s" % [kind, _part_name(cause.part)]
			var source: Dictionary = cause.get("source", {})
			if source.has("attacker"):
				detail += ", from a wound by a %s" % source.attacker
				if source.get("weapon", "") != "":
					detail += " (%s)" % source.weapon
			return ["Bled out", detail + "."]
		"status", "shock":
			# A special weapon's status (DESIGN.md §13.5.1): a burn, poison or shock, or a chain's lightning.
			var status := str(cause.get("status", "shock"))
			var by := " from a %s" % cause.attacker if cause.get("attacker", "") != "" else ""
			var weapon := " (%s)" % cause.weapon if cause.get("weapon", "") != "" else ""
			var headline: String = {"burn": "Burned to death", "poison": "Poisoned", "shock": "Electrocuted"}.get(status, "Killed by %s" % StatusEffects.title(status).to_lower())
			return [headline + by, "%s%s  ·  %d damage, the last of your %s." % [StatusEffects.title(status), weapon, roundi(float(cause.get("damage", 0.0))), fatal]]
		"hazard":
			# A floor's hazard (DESIGN.md §5.2): a spike trap's spikes.
			return ["Killed by a %s" % str(cause.get("weapon", "hazard")).to_lower(), "%d damage to the %s" % [roundi(float(cause.get("damage", 0.0))), _part_name(cause.part)]]
		"exhaustion":
			return ["Died of exhaustion", "No energy left: Exhaustion wore every part of you down until your %s gave out." % fatal]
		"dehydration":
			return ["Died of thirst", "No hydration left: Dehydration wore every part of you down until your %s gave out." % fatal]
		"overdose":
			return ["Overdosed", "Too many stims too fast: the Overdose drained every part of you until your %s gave out." % fatal]
		"toxin":
			var item := ItemDB.get_item(str(cause.get("source", "")))
			return ["Poisoned", "Side effect of %s%s." % [item.display_name if item else "a stimulant",
				", spreading to your %s" % fatal if fatal != "stomach" else ""]]
	return ["Killed in action", ""]


static func _part_name(part: int) -> String:
	return BodyHealth.PART_NAMES[part].to_lower() if part >= 0 else "body"


## What you wore, left on your body (the secure container stays with you): each piece as a chip in its
## rarity colour (DESIGN.md §6.2).
func _show_gear(player: Player) -> void:
	var worn: Array = []
	for slot: String in player.inventory.equipment:
		var piece: ItemInstance = player.inventory.equipment[slot]
		if piece and slot != "secure":
			worn.append([piece.data.id, 1])
	if worn.is_empty():
		return
	var title := Label.new()
	title.name = "GearTitle"
	title.theme_type_variation = &"SectionLabel"
	title.text = "LEFT ON YOUR BODY"
	var at := %Stats.get_index() + 1
	%Stats.get_parent().add_child(title)
	%Stats.get_parent().move_child(title, at)
	var chips := ItemCell.chips(worn)
	chips.name = "Gear"
	%Stats.get_parent().add_child(chips)
	%Stats.get_parent().move_child(chips, at + 1)


func _stat(name: String, value: String) -> void:
	var label := Label.new()
	label.theme_type_variation = &"DimLabel"
	label.text = name
	var value_label := Label.new()
	value_label.text = value
	%Stats.add_child(label)
	%Stats.add_child(value_label)


func _on_continue() -> void:
	if _has_summary and not continued.get_connections().is_empty():
		continued.emit()
	else:
		_to_menu()


func _to_menu() -> void:
	get_tree().paused = false
	GameState.raid = {}
	get_tree().change_scene_to_file(MAIN_MENU)
