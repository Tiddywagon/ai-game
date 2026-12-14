class_name FloorLootOverlay
extends CanvasLayer
## The loot debug overlay (DESIGN.md §5.3): F10 on a floor (in a debug build, or on a debug floor) lays a
## panel over the right of the screen with every room's loot rolls, to check the balance: the floor's
## depth (the tier's multiplier on Rare-and-above, its rarity row), the totals by rarity, then room by
## room its type and template, its rules (minimum, multipliers, the Secret room's Legendary chance) and
## what each container, chest and loose spot was filled with, in rarity colours with their letters (a
## sealed chest or cache shows "sealed" until it opens); a loot room's center chest (DESIGN.md §5.6) with
## its tier, the range it rolls, its twist, its item (its rarity and what it rolled as), its lock and how it
## stands (not in the totals: special weapons and relics have their own odds). It reads the built level, so
## it shows what is really there (FloorLoot.spots() gives the same numbers: tests/floor_loot_test.gd).

const LAYER := 70
const WIDTH := 0.42

var level: FloorLevel
var text: RichTextLabel


static func toggle(on: FloorLevel) -> void:
	var open := on.get_node_or_null("LootOverlay")
	if open:
		open.queue_free()
		return
	var overlay := FloorLootOverlay.new()
	overlay.name = "LootOverlay"
	overlay.level = on
	on.add_child(overlay)


## True where F10 opens it: a debug build, or a debug floor.
static func allowed() -> bool:
	return OS.is_debug_build() or bool(GameState.raid.get("debug_floor", false))


func _ready() -> void:
	layer = LAYER
	var panel := PanelContainer.new()
	panel.name = "Panel"
	panel.anchor_left = 1.0 - WIDTH
	panel.anchor_right = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_left = 0.0
	panel.offset_top = 70.0
	panel.offset_right = -16.0
	panel.offset_bottom = -16.0
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", UiTheme.panel_style(UiTheme.PANEL, 0.88))
	add_child(panel)
	text = RichTextLabel.new()
	text.name = "Rolls"
	text.bbcode_enabled = true
	text.scroll_active = true
	text.fit_content = false
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text.add_theme_font_size_override("normal_font_size", 13)
	text.add_theme_font_size_override("bold_font_size", 14)
	panel.add_child(text)
	refresh()


func refresh() -> void:
	text.text = describe(level)


## The overlay's text for `floor_level`: the depth line, the totals, then every room with rolls.
static func describe(floor_level: FloorLevel) -> String:
	var plan := floor_level.plan
	var lines: Array[String] = []
	var row := FloorLoot.depth(plan.floor_number)
	lines.append("[b]LOOT ROLLS · FLOOR %d · %s[/b]" % [plan.floor_number, str(plan.tier.get("name", plan.theme)).to_upper()])
	lines.append("Rare and above ×%s; tier rarity row %s; theme favours %s" % [_number(FloorLoot.multiplier(plan.floor_number)),
		_row(row.get("rarity", [])), _bias_text(plan.theme)])
	var totals := PackedInt32Array([0, 0, 0, 0, 0, 0])
	var room_lines: Array[String] = []
	for room in floor_level.rooms:
		var entries: Array[String] = []
		for box in room.boxes:
			if is_instance_valid(box):
				entries.append("%s: %s" % [box.title(), "sealed" if box.sealed else _items(box.rolled_items, totals)])
		for pickup in room.pickups:
			if is_instance_valid(pickup) and pickup.item:
				entries.append("loose: %s" % _items([pickup.item], totals))
		for chest in room.center_chests:
			if is_instance_valid(chest):
				entries.append(center_text(chest))
		for extra: Node in room.event_boxes:
			if is_instance_valid(extra):
				var box := extra as LootBox
				entries.append("%s: %s" % [box.title(), "not yet" if box.sealed else _items(box.rolled_items, totals)])
		if entries.is_empty():
			continue
		var type := str(room.room.type)
		room_lines.append("[b]Room %d · %s[/b] (%s) %s" % [room.id(), type.capitalize(), str(room.room.get("template_name", "")), _rules_text(type)])
		for entry in entries:
			room_lines.append("   " + entry)
	var counts: Array[String] = []
	for rarity in LootTable.RARITY_COUNT:
		counts.append("[color=#%s]%s %d[/color]" % [Palette.rarity_color(rarity).to_html(false), ItemData.RARITY_IDS[rarity].capitalize().replace("_", " "), totals[rarity]])
	lines.append("Rolled: " + ", ".join(counts))
	lines.append("")
	lines.append_array(room_lines)
	return "\n".join(lines)


## A center chest's line: "center: Steel chest (Rare-Ultra Rare), cursed: Splitter AR (Ultra Rare weapon,
## rolled as Military) · locked: lockpick, Foundry office key or a shot (spares it) · closed".
static func center_text(chest: CenterChest) -> String:
	var parts: Array[String] = []
	var head := "center: %s (%s)" % [LootRooms.tier_name(chest.tier_id), LootRooms.range_text(chest.tier_id)]
	if chest.twist != "":
		head += ", %s" % LootRooms.twist_name(chest.twist)
	var item := "nothing" if chest.item_id == "" else "[color=#%s]%s (%s %s%s)[/color]" % [Palette.rarity_color(chest.rarity).to_html(false),
		chest.item_name(), Palette.RARITY_NAMES[chest.rarity], chest.kind,
		", rolled as %s" % LootRooms.tier_name(chest.rolled_tier) if chest.rolled_tier != "" and chest.rolled_tier != chest.tier_id else ""]
	parts.append("%s: %s" % [head, item])
	match chest.lock():
		"key":
			parts.append("lock: lockpick, %s or a shot (%s)" % [chest._key_name(), "wrecks it" if chest.wrecks_if_shot else "spares it"])
		"boss":
			parts.append("sealed until the boss dies" if chest.sealed() else "boss dead: open")
	if chest.synergies.size() > 0:
		parts.append("synergy: %s" % ", ".join(chest.synergies.map(func(id: String) -> String: return SynergyTable.name_of(id))))
	parts.append(chest.state)
	return " · ".join(parts)


## A room type's rules in a few words: "at least Rare, ×1.2 Ultra Rare..."
static func _rules_text(type: String) -> String:
	var entry := FloorLoot.room(type)
	var parts: Array[String] = []
	if entry.has("min"):
		parts.append("at least %s" % str(entry.min).capitalize().replace("_", " "))
	if entry.has("multipliers"):
		parts.append("room %s" % _row(entry.multipliers))
	if PmcAi.number(entry, "legendary", 0.0) > 0.0:
		parts.append("%.1f%% Legendary a roll" % (PmcAi.number(entry, "legendary", 0.0) * 100.0))
	return "— " + "; ".join(parts) if not parts.is_empty() else ""


static func _items(list: Array, totals: PackedInt32Array) -> String:
	if list.is_empty():
		return "empty"
	var names: Array[String] = []
	for item: ItemInstance in list:
		totals[item.data.rarity] += 1
		names.append("[color=#%s]%s (%s)%s[/color]" % [Palette.item_color(item).to_html(false), item.data.display_name, Palette.item_letter(item),
			" ×%d" % item.count if item.count > 1 else ""])
	return ", ".join(names)


static func _bias_text(theme: String) -> String:
	var parts: Array[String] = []
	for entry: Dictionary in FloorLoot.theme_bias(theme):
		var names: Array = entry.get("groups", []) + entry.get("categories", []) + entry.get("types", [])
		parts.append("%s ×%s" % ["/".join(names), _number(float(entry.get("weight", 1.0)))])
	return ", ".join(parts) if not parts.is_empty() else "nothing"


static func _row(values: Variant) -> String:
	var parts: Array[String] = []
	if values is Array:
		for value: Variant in values:
			parts.append(_number(float(value)))
	return "[%s]" % " ".join(parts)


static func _number(value: float) -> String:
	return str(snappedf(value, 0.001))
