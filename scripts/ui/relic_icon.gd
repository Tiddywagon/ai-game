class_name RelicIcon
extends Control
## A relic's tile (DESIGN.md §6.10; RelicLook): a dark tile edged in its rarity's colour, its shape in its
## own colour and its initials. An empty slot (relic_id "") is a faint outline. `highlight` rings it in
## synergy gold (the hover highlight: it makes a synergy with what's under the pointer); `synergy` puts a
## small gold star in its corner (it's part of an active synergy). The Relic bar, the swap dialog, the
## Codex and the Collectors Shelf's list use it.

var relic_id := "":
	set(value):
		relic_id = value
		tooltip_text = RelicTable.tooltip(value) if value != "" else ""
		queue_redraw()
var highlight := false:
	set(value):
		if value != highlight:
			highlight = value
			queue_redraw()
var synergy := false:
	set(value):
		if value != synergy:
			synergy = value
			queue_redraw()
## Draw the initials (off for very small tiles).
var letters := true


func _init(id := "", side := 48.0) -> void:
	custom_minimum_size = Vector2(side, side)
	mouse_filter = Control.MOUSE_FILTER_PASS
	relic_id = id


func _draw() -> void:
	var box := Rect2(Vector2.ZERO, size)
	var middle := size / 2.0
	var radius := minf(size.x, size.y) / 2.0
	if relic_id == "":
		draw_rect(box.grow(-2.0), Color(UiTheme.TEXT_BRIGHT, 0.05))
		draw_rect(box.grow(-2.0), Color(UiTheme.TEXT_BRIGHT, 0.22), false, 1.5)
		return
	var rim := Palette.rarity_color(RelicTable.rarity_of(relic_id))
	draw_rect(box.grow(-2.0), Color(UiTheme.BG, 0.92))
	if highlight:  # The hover highlight: a gold wash under the shape, so it reads apart from a gold or orange rim.
		draw_rect(box.grow(-2.0), Color(RelicLook.SYNERGY_COLOR, 0.28))
	draw_rect(box.grow(-2.0), rim, false, 2.0 + RelicTable.rarity_of(relic_id) * 0.35)
	var points := RelicLook.outline(RelicLook.shape(relic_id))
	var scaled := PackedVector2Array()
	for point in points:
		scaled.append(middle + point * radius * 0.62)
	var tint := RelicLook.color(relic_id)
	if RelicLook.shape(relic_id) == "ring":
		draw_arc(middle, radius * 0.48, 0.0, TAU, 32, tint, radius * 0.22, true)
	else:
		draw_colored_polygon(scaled, tint)
		scaled.append(scaled[0])
		draw_polyline(scaled, tint.darkened(0.45), 1.5, true)
	if letters and size.x >= 36.0:
		var font := get_theme_default_font()
		var font_size := int(radius * 0.52)
		var text := RelicLook.initials(relic_id)
		var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		var at := Vector2(middle.x - width / 2.0, middle.y + font_size * 0.36)
		draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 4, Color(UiTheme.OUTLINE, 0.85))
		draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(UiTheme.TEXT_BRIGHT, 0.95))
	if synergy:
		var star := PackedVector2Array()
		for point in RelicLook.outline("star"):
			star.append(Vector2(size.x - radius * 0.32, radius * 0.32) + point * radius * 0.26)
		draw_colored_polygon(star, RelicLook.SYNERGY_COLOR)
	if highlight:
		draw_rect(box.grow(1.0), RelicLook.SYNERGY_COLOR, false, 3.0)
