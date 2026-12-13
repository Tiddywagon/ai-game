class_name ItemDraw
extends RefCounted
## Draws one inventory item into a rectangle (DESIGN.md §7): the rarity-coloured background and border,
## its icon (turned when the item is), a name strip, the stack count and the rarity letter, so colour is
## never the only cue, the found-in-raid checkmark in the bottom-right corner (faded while it's only
## pending, during a raid) and a gold "+N" for upgraded gear. Meds with several uses show the uses
## left ("2/3") and medkits their HP left, where a stack shows its count (not on tiny icons). Insured
## gear has a blue corner in the top right. An item the hideout or a quest still needs carries the
## needed-for icon (a small house) on its left edge, amber, grey when only crafts, barters or gear upgrades
## take it (ItemUses.marker()); hovering it says what for and how many more. Used by grids, equipment
## slots, the drag preview and item lists. A special weapon (DESIGN.md §6.9) has a thin bar along its
## bottom edge in its bullet colour: how full its ammo pool is (also in its tooltip, as a bar and in words).

const TEXT_COLOR := UiTheme.TEXT_BRIGHT
const NAME_STRIP := 18.0
## The found-in-raid checkmark: size, colour, and how faded it is until you extract.
const FIR_SIZE := 14.0
const FIR_COLOR := UiTheme.TEXT_BRIGHT
const FIR_PENDING_ALPHA := 0.35
## The "+N" of an upgraded item.
const UPGRADE_COLOR := UiTheme.WARNING
## The corner of insured gear, and its size.
const INSURED_COLOR := UiTheme.INFO
const INSURED_SIZE := 11.0
## The needed-for icon: its size, and its colours (needed by the hideout or a quest; only used).
const NEEDED_SIZE := 11.0
const NEEDED_COLOR := UiTheme.WARNING
const USED_COLOR := UiTheme.TEXT


static func draw(canvas: CanvasItem, item: ItemInstance, rect: Rect2, turned: bool, alpha := 1.0, count := -1) -> void:
	var color := Palette.item_color(item)
	canvas.draw_rect(rect, Color(color.darkened(0.7), 0.9 * alpha))
	var icon := item.data.get_icon()
	var fit := _fit(Vector2(icon.get_size()) if not turned else Vector2(icon.get_height(), icon.get_width()), rect.grow(-3.0))
	if turned:
		canvas.draw_set_transform(fit.get_center(), PI / 2.0)
		var size := Vector2(fit.size.y, fit.size.x)
		canvas.draw_texture_rect(icon, Rect2(-size / 2.0, size), false, Color(UiTheme.UNTINTED, alpha))
		canvas.draw_set_transform(Vector2.ZERO)
	else:
		canvas.draw_texture_rect(icon, fit, false, Color(UiTheme.UNTINTED, alpha))
	SkinLook.draw_icon_mark(canvas, item, rect, alpha)  # A skinned item shows its skin's colours in a corner.
	canvas.draw_rect(rect, Color(color, alpha), false, 2.0)
	var font := ThemeDB.fallback_font
	if canvas is Control:
		font = canvas.get_theme_default_font()
	if rect.size.y >= 40.0:
		canvas.draw_rect(Rect2(rect.position + Vector2(2, 2), Vector2(rect.size.x - 4, NAME_STRIP)), Color(UiTheme.BG, 0.6 * alpha))
		canvas.draw_string(font, rect.position + Vector2(5, 15), short_name(item.data.display_name, rect.size.x), HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 8, 12, Color(TEXT_COLOR, alpha))
	canvas.draw_string(font, rect.position + Vector2(5, rect.size.y - 5), Palette.item_letter(item), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(color.lightened(0.2), alpha))
	if item.upgrade_level > 0:
		canvas.draw_string(font, rect.position + Vector2(0, rect.size.y - 5), "+%d" % item.upgrade_level, HORIZONTAL_ALIGNMENT_CENTER,
			rect.size.x, 12, Color(UPGRADE_COLOR, alpha))
	if item.insured:
		var corner_at := rect.position + Vector2(rect.size.x - 2.0, 2.0)
		canvas.draw_colored_polygon(PackedVector2Array([corner_at, corner_at + Vector2(-INSURED_SIZE, 0), corner_at + Vector2(0, INSURED_SIZE)]),
			Color(INSURED_COLOR, alpha))
	var needed := ItemUses.marker(item.data.id)
	if needed != ItemUses.Marker.NONE:
		draw_needed_icon(canvas, needed_icon_rect(rect), needed == ItemUses.Marker.NEEDED, alpha)
	var marked := has_fir_mark(item)
	if marked:
		draw_fir_mark(canvas, fir_mark_rect(rect), item.fir_pending and not item.fir, alpha)
	var shown := item.count if count < 0 else count
	var corner := ""
	if shown > 1 or item.data.max_stack > 1:
		corner = str(shown)
	elif Consumables.is_consumable(item.data) and Consumables.max_charges(item.data) > 1.0 and rect.size.y >= 40.0:
		corner = str(ceili(item.charges)) if Consumables.is_medkit(item.data) else "%d/%d" % [roundi(item.charges), roundi(Consumables.max_charges(item.data))]
	if corner != "":
		# Right-aligned in the corner, or just above the checkmark.
		var baseline := rect.size.y - (FIR_SIZE + 7.0 if marked else 5.0)
		var used := item.is_part_used()
		canvas.draw_string(font, rect.position + Vector2(0, baseline), corner, HORIZONTAL_ALIGNMENT_RIGHT, rect.size.x - 5, 13,
			Color(UiTheme.WARNING if used else TEXT_COLOR, alpha))
	if item.contents and not item.contents.items.is_empty():
		# A small dot: there's something inside.
		canvas.draw_circle(rect.position + Vector2(rect.size.x - 8, NAME_STRIP + 10), 3.5, Color(TEXT_COLOR, 0.8 * alpha))
	if SpecialWeapons.is_special(item.data):
		var bar := Rect2(rect.position + Vector2(3.0, rect.size.y - 5.0), Vector2(rect.size.x - 6.0, 3.0))
		canvas.draw_rect(bar, Color(UiTheme.BG, 0.7 * alpha))
		canvas.draw_rect(Rect2(bar.position, Vector2(bar.size.x * SpecialWeapons.pool_fraction(item), bar.size.y)),
			Color(SpecialWeapons.color(item.data), alpha))


## An item not searched yet: a dark cell with a question mark. With `progress` 0-1, it's the one being
## searched: a ring fills up around the mark.
static func draw_unknown(canvas: CanvasItem, rect: Rect2, progress := -1.0) -> void:
	canvas.draw_rect(rect, Color(UiTheme.PANEL, 0.95))
	canvas.draw_rect(rect, Color(UiTheme.TEXT_BRIGHT, 0.35 if progress >= 0.0 else 0.15), false, 1.0)
	var font := ThemeDB.fallback_font
	if canvas is Control:
		font = canvas.get_theme_default_font()
	var centre := rect.get_center()
	var radius := minf(minf(rect.size.x, rect.size.y) * 0.32, 16.0)
	canvas.draw_string(font, centre + Vector2(-radius, radius * 0.55), "?", HORIZONTAL_ALIGNMENT_CENTER, radius * 2.0, int(radius * 1.5), Color(UiTheme.TEXT_BRIGHT, 0.45))
	if progress >= 0.0:
		canvas.draw_arc(centre, radius + 3.0, 0.0, TAU, 32, Color(UiTheme.TEXT_BRIGHT, 0.12), 3.0, true)
		canvas.draw_arc(centre, radius + 3.0, -PI / 2.0, -PI / 2.0 + TAU * progress, 32, UiTheme.WARNING, 3.0, true)


## The hover highlight's ring (DESIGN.md §6.10): `rect` outlined in synergy gold with a soft glow and a
## small star in its top-left corner: this gun makes a synergy with the gun or relic under the pointer.
static func draw_synergy_ring(canvas: CanvasItem, rect: Rect2) -> void:
	canvas.draw_rect(rect.grow(1.0), Color(RelicLook.SYNERGY_COLOR, 0.3), false, 6.0)
	canvas.draw_rect(rect.grow(-1.0), RelicLook.SYNERGY_COLOR, false, 2.5)
	var star := RelicLook.outline("star")
	var at := rect.position + Vector2(10.0, 10.0)
	var points := PackedVector2Array()
	for point in star:
		points.append(at + point * 8.0)
	canvas.draw_colored_polygon(points, RelicLook.SYNERGY_COLOR)


## Hover text for an item. Food, drinks and stims that change energy or hydration preview it, e.g.
## "Energy 62 → 77 (+15)  ·  Hydration 40 → 35 (−5)" (Consumables.preview_text()); anything quests,
## the hideout, barters or gear upgrades take says so ("Needed for: 1 quest, 2 barters", ItemUses), and
## an item a trader wants this restock too ("Wanted by Doc Vera: +50% until restock", TraderStock).
static func tooltip(item: ItemInstance) -> String:
	var lines := [item.title() + (" ×%d" % item.count if item.count > 1 else ""),
		"%s (%s)  ·  %s  ·  %s" % [Palette.RARITY_NAMES[item.data.rarity], Palette.item_letter(item), Settings.format_weight(item.weight()), UiFormat.money(item.value())]]
	if SpecialWeapons.is_special(item.data):
		lines.append("Special weapon: no caliber, its own ammo pool")
		lines.append_array(SpecialWeapons.lines(item))
	elif item.is_gun():
		lines.append("Durability %.1f / %.1f" % [item.durability, item.max_durability])
	elif item.is_armor():
		lines.append("Class %d  ·  durability %.1f / %.1f" % [int(item.data.stats["class"]), item.durability, item.max_durability])
	if LotteryTable.is_ticket(item.data):
		for line: Array in Lottery.item_lines(item):
			lines.append(str(line[1]))
	var preview := Consumables.preview_text(item.data) if Consumables.is_consumable(item.data) else ""
	if preview != "":
		lines.append(preview + (" a use" if Consumables.max_charges(item.data) > 1.0 else ""))
	if Consumables.is_medkit(item.data):
		lines.append("%d / %d HP left" % [ceili(item.charges), roundi(Consumables.max_charges(item.data))])
	elif Consumables.is_consumable(item.data) and Consumables.max_charges(item.data) > 1.0:
		lines.append("%d / %d uses left" % [roundi(item.charges), roundi(Consumables.max_charges(item.data))])
	if GearUpgrades.is_upgradable(item.data):
		lines.append("Upgrade +%d of +%d" % [item.upgrade_level, GearUpgrades.max_level(item.data)])
	elif WeaponMods.is_mod(item.data):
		lines.append(ModPartRow.summary(item.data))
	var needed := ItemUses.summary(item.data.id)
	if needed != "":
		lines.append("Needed for: " + needed)
	var more := ItemUses.needed_text(item.data.id)
	if more != "":
		lines.append(more)
	var wanted := TraderStock.wanted_text(item.data.id)
	if wanted != "":
		lines.append(wanted)
	if item.insured:
		lines.append("Insured")
	lines.append_array(SkinLook.tooltip_lines(item))
	if has_fir_mark(item):
		lines.append(FoundInRaid.status_text(item))
	lines.append("Right-click: examine" + ("  ·  Double-click: open" if item.contents else ""))
	return "\n".join(lines)


## Hover text at `at` over `item` drawn in `rect`: just "Found in raid" over the checkmark, and what
## it's needed for over the needed-for icon.
static func tooltip_at(item: ItemInstance, rect: Rect2, at: Vector2) -> String:
	if has_fir_mark(item) and fir_mark_rect(rect).grow(3.0).has_point(at):
		return FoundInRaid.status_text(item)
	if ItemUses.marker(item.data.id) != ItemUses.Marker.NONE and needed_icon_rect(rect).grow(3.0).has_point(at):
		var more := ItemUses.needed_text(item.data.id)
		return more if more != "" else "Needed for: " + ItemUses.summary(item.data.id)
	return tooltip(item)


## The hover box for `item` (DESIGN.md §6.2): when `text` starts with the item's name, that first line in
## the item's rarity colour (Palette.paint_item()) over the rest; null (the plain tooltip) for anything else,
## such as "Found in raid" over the checkmark.
static func make_tooltip(text: String, item: ItemInstance) -> Control:
	if item == null or not text.begins_with(item.title()):
		return null
	var lines := text.split("\n", true, 1)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	var name := Label.new()
	name.name = "TooltipName"
	name.text = lines[0]
	Palette.paint_item(name, item)
	box.add_child(name)
	if lines.size() > 1:
		var rest := Label.new()
		rest.text = lines[1]
		box.add_child(rest)
	if SpecialWeapons.is_special(item.data):
		var bar := ProgressBar.new()
		bar.name = "PoolBar"
		bar.show_percentage = false
		bar.max_value = 1.0
		bar.value = SpecialWeapons.pool_fraction(item)
		bar.custom_minimum_size = Vector2(160, 6)
		var fill := StyleBoxFlat.new()
		fill.bg_color = SpecialWeapons.color(item.data)
		bar.add_theme_stylebox_override("fill", fill)
		box.add_child(bar)
		box.move_child(bar, 1)
	return box


## Where the needed-for icon goes in an item drawn in `rect`: the left edge, under the name strip (the
## top-left corner on small icons).
static func needed_icon_rect(rect: Rect2) -> Rect2:
	var top := NAME_STRIP + 5.0 if rect.size.y >= 40.0 else 3.0
	return Rect2(rect.position + Vector2(4.0, top), Vector2(NEEDED_SIZE, NEEDED_SIZE))


## The needed-for icon in `box`: a small house, amber when `needed` (the hideout or a quest), else grey.
static func draw_needed_icon(canvas: CanvasItem, box: Rect2, needed: bool, alpha := 1.0) -> void:
	var color := Color(NEEDED_COLOR if needed else USED_COLOR, alpha * (1.0 if needed else 0.7))
	var w := box.size.x
	var h := box.size.y
	var p := box.position
	var house := PackedVector2Array([p + Vector2(w * 0.5, 0), p + Vector2(w, h * 0.45), p + Vector2(w * 0.85, h * 0.45), p + Vector2(w * 0.85, h),
		p + Vector2(w * 0.15, h), p + Vector2(w * 0.15, h * 0.45), p + Vector2(0, h * 0.45)])
	canvas.draw_colored_polygon(house, Color(UiTheme.BG, 0.55 * alpha))
	canvas.draw_set_transform(box.get_center(), 0.0, Vector2(0.8, 0.8))
	var inner := PackedVector2Array()
	for point in house:
		inner.append(point - box.get_center())
	canvas.draw_colored_polygon(inner, color)
	canvas.draw_set_transform(Vector2.ZERO)


static func has_fir_mark(item: ItemInstance) -> bool:
	return item.fir or item.fir_pending


## Where the checkmark goes in an item drawn in `rect`: the bottom-right corner.
static func fir_mark_rect(rect: Rect2) -> Rect2:
	return Rect2(rect.end - Vector2(FIR_SIZE + 4.0, FIR_SIZE + 4.0), Vector2(FIR_SIZE, FIR_SIZE))


## The found-in-raid checkmark in `mark`: solid, or faded while `pending`.
static func draw_fir_mark(canvas: CanvasItem, mark: Rect2, pending: bool, alpha := 1.0) -> void:
	var a := alpha * (FIR_PENDING_ALPHA if pending else 1.0)
	canvas.draw_rect(mark, Color(UiTheme.BG, 0.85 * a))
	canvas.draw_rect(mark, Color(FIR_COLOR, 0.8 * a), false, 1.0)
	var points := PackedVector2Array([Vector2(0.22, 0.52), Vector2(0.42, 0.74), Vector2(0.8, 0.28)])
	for i in points.size():
		points[i] = mark.position + points[i] * mark.size
	canvas.draw_polyline(points, Color(FIR_COLOR, a), maxf(mark.size.x / 7.0, 1.5), true)


static func short_name(name: String, width: float) -> String:
	var max_chars := int(width / 7.0)
	return name if name.length() <= max_chars else name.substr(0, maxi(max_chars - 1, 1)) + "…"


## `size` scaled to fit inside `area`, centred.
static func _fit(size: Vector2, area: Rect2) -> Rect2:
	var scale_by := minf(area.size.x / size.x, area.size.y / size.y)
	var fitted := size * scale_by
	return Rect2(area.position + (area.size - fitted) / 2.0, fitted)
