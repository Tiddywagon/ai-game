class_name ScratchScreen
extends MenuScreen
## The scratch card (DESIGN.md §6.8, §16.6), opened over the inventory when a lottery ticket is scratched
## (InventoryScreen.open_scratch()). The card was already rolled and saved (Lottery.scratch()); this screen
## only shows it: the ticket in its colours with its name, a grid of panels under a silver coating and,
## under each panel, a symbol with what it pays (a win's three matching symbols, a loss's decoys).
##
## Drag with the left mouse button held, or a finger, to scratch: the coating is an image mask that a soft
## round brush erases; a panel uncovers whole once LotteryTable.screen().reveal_share of it is scratched
## off. With a controller the left stick (or the d-pad, or the arrow keys) moves a scratch cursor that
## scratches while A (ui_accept) is held. SCRATCH ALL uncovers everything. Once every panel is uncovered
## the prize is paid (Lottery.pay(), saved) and shown with a short animation and sound (the win sting of
## the ticket's rarity, or a falling "no win"); then COLLECT (a win) or CLOSE (a loss). The screen is
## modal: its opener keeps the focus inside it. Esc / B before the prize is paid scratches everything
## (it never closes an unpaid card); after, it closes. If the screen goes away unpaid (a scene change),
## the card is paid then (Lottery.settle()).

const DIM := Color(UiTheme.BG, 0.9)
## How long the prize takes to come in.
const REVEAL_SECONDS := 0.6

## The card being shown (Lottery's card dictionary).
var card: Dictionary = {}
## True once the prize is paid.
var paid := false
## What paying said (Lottery.pay()'s result).
var result: Dictionary = {}

var _card_view: Card
var _title: Label
var _rule: Label
var _prize: Label
var _hint: Label
var _scratch_all: Button
var _collect: Button
var _player: AudioStreamPlayer
var _scratch_player: AudioStreamPlayer
var _reveal_time := -1.0


static func create(for_card: Dictionary) -> ScratchScreen:
	var screen := ScratchScreen.new()
	screen.card = for_card
	return screen


func _ready() -> void:
	name = "ScratchScreen"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.name = "Shade"
	dim.color = DIM
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var margin := MarginContainer.new()
	margin.name = "Margin"
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	add_child(margin)
	var center := CenterContainer.new()
	margin.add_child(center)
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 10)
	center.add_child(layout)
	var data := ItemDB.get_item(str(card.get("ticket", "")))
	_title = Label.new()
	_title.name = "TicketTitle"
	_title.theme_type_variation = &"HeadingLabel"
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.text = "%s  ·  %s ticket" % [data.display_name.to_upper(), Palette.RARITY_NAMES[data.rarity]]
	_title.add_theme_color_override("font_color", Palette.rarity_color(data.rarity).lightened(0.2))
	layout.add_child(_title)
	_card_view = Card.new()
	_card_view.name = "Card"
	_card_view.setup(card, data)
	_card_view.panel_revealed.connect(_on_panel_revealed)
	_card_view.scratched.connect(_on_scratched)
	var holder := CenterContainer.new()
	holder.add_child(_card_view)
	layout.add_child(holder)
	_rule = Label.new()
	_rule.name = "Rule"
	_rule.theme_type_variation = &"DimLabel"
	_rule.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_rule.text = "Match 3 symbols to win that prize."
	layout.add_child(_rule)
	_prize = Label.new()
	_prize.name = "PrizeLine"
	_prize.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prize.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_prize.custom_minimum_size = Vector2(Card.WIDTH, 0)
	_prize.add_theme_font_size_override("font_size", 26)
	_prize.text = " "
	layout.add_child(_prize)
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 16)
	layout.add_child(buttons)
	_scratch_all = Button.new()
	_scratch_all.name = "ScratchAllButton"
	_scratch_all.text = "SCRATCH ALL"
	_scratch_all.custom_minimum_size = Vector2(220, 52)
	_scratch_all.pressed.connect(scratch_all)
	buttons.add_child(_scratch_all)
	_collect = Button.new()
	_collect.name = "CollectButton"
	_collect.text = "COLLECT"
	_collect.custom_minimum_size = Vector2(220, 52)
	_collect.disabled = true
	_collect.tooltip_text = "Scratch the card first"
	_collect.pressed.connect(collect)
	buttons.add_child(_collect)
	_hint = Label.new()
	_hint.name = "Hint"
	_hint.theme_type_variation = &"DimLabel"
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	layout.add_child(_hint)
	_player = AudioStreamPlayer.new()
	_player.bus = &"UI"
	add_child(_player)
	_scratch_player = AudioStreamPlayer.new()
	_scratch_player.bus = &"UI"
	_scratch_player.volume_db = -6.0
	add_child(_scratch_player)
	InputHub.device_changed.connect(_update_hint)
	_update_hint(InputHub.device)
	_card_view.grab_focus.call_deferred()


func _update_hint(_device: int) -> void:
	if paid:
		_hint.text = ""
	elif InputHub.is_controller():
		_hint.text = "Hold A and move the left stick to scratch  ·  B: scratch it all"
	else:
		_hint.text = "Hold the left mouse button (or a finger) and drag over the panels to scratch  ·  Esc: scratch it all"


func _exit_tree() -> void:
	if not paid and not card.get("paid", false):
		Lottery.settle()


# --- Scratching ----------------------------------------------------------------------------------

## Scratches with the brush along a line in card pixels (tests and the card's own input).
func scratch_line(from: Vector2, to: Vector2) -> void:
	_card_view.scratch_line(from, to)


## Uncovers every panel at once, then pays.
func scratch_all() -> void:
	if paid:
		return
	_card_view.reveal_all()
	_finish()


## How many panels are uncovered.
func revealed_count() -> int:
	return _card_view.revealed_count()


## Panel `index`'s rectangle in card pixels.
func panel_rect(index: int) -> Rect2:
	return _card_view.panel_rect(index)


## The card's view (tests: its position on screen, the coating left).
func card_view() -> Control:
	return _card_view


func _on_scratched() -> void:
	var now := Time.get_ticks_msec()
	if not _scratch_player.playing:
		_scratch_player.stream = SlotSounds.clip("scratch")
		_scratch_player.pitch_scale = 0.9 + float(now % 7) * 0.03
		_scratch_player.play()


func _on_panel_revealed(_index: int) -> void:
	if paid:
		return
	_play("reveal")
	if _card_view.revealed_count() >= _card_view.panel_count():
		_finish()


## Every panel is uncovered: pay, then show the prize.
func _finish() -> void:
	if paid:
		return
	result = Lottery.pay(card)
	if result.is_empty():  # Paid already (a reload paid it): show what it was.
		result = card.get("result", {})
	paid = true
	_card_view.finished = true
	_reveal_time = 0.0
	_prize.text = str(result.get("text", Lottery.prize_text(card.prize)))
	var win: bool = card.get("win", false)
	_prize.add_theme_color_override("font_color", UiTheme.WARNING if win else UiTheme.TEXT)
	var prize: Dictionary = card.get("prize", {})
	if win and str(prize.get("kind", "")) == "item" and ItemDB.has_item(str(prize.get("item", ""))):
		Palette.paint_item(_prize, ItemDB.get_item(str(prize.item)))  # An item prize in its rarity colour.
	elif win and str(prize.get("kind", "")) == "skin":
		Palette.paint_item(_prize, int(prize.get("rarity", 0)))
	_prize.pivot_offset = _prize.size * 0.5
	_prize.scale = Vector2(0.6, 0.6)
	_prize.modulate.a = 0.0
	var tween := create_tween().set_parallel()
	tween.tween_property(_prize, "scale", Vector2.ONE, REVEAL_SECONDS).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(_prize, "modulate:a", 1.0, REVEAL_SECONDS * 0.5)
	var data := ItemDB.get_item(str(card.ticket))
	_play("sting_%d" % data.rarity if win else "lose")
	_collect.text = "COLLECT" if win else "CLOSE"
	_collect.disabled = false
	_collect.tooltip_text = ""
	_scratch_all.disabled = true
	_update_hint(InputHub.device)
	_collect.grab_focus.call_deferred()


## COLLECT / CLOSE: closes once the prize is paid.
func collect() -> void:
	if paid:
		close()


## Esc / B: scratches everything while the card is unpaid, closes once it's paid.
func _on_cancel() -> void:
	if paid:
		close()
	else:
		scratch_all()


## The prize line ("" until the card is paid).
func prize_line() -> String:
	return _prize.text.strip_edges()


func _play(clip: String) -> void:
	_player.stream = SlotSounds.clip(clip)
	_player.play()


func _process(_delta: float) -> void:
	if _reveal_time >= 0.0:
		_reveal_time += _delta


## The card itself: drawn in code (DESIGN.md §6.8: original art), the panels under an Image coating.
class Card extends Control:
	signal panel_revealed(index: int)
	signal scratched

	const WIDTH := 760.0
	const HEADER := 132.0
	const FOOTER := 74.0
	const PANEL := 150.0
	const GAP := 16.0
	## The coating image is this share of the card's size (half: four card pixels to one).
	const MASK_SCALE := 0.5
	## A coating pixel counts as scratched off below this alpha.
	const CLEAR_ALPHA := 0.3
	## The controller's scratch cursor speed, card pixels a second.
	const CURSOR_SPEED := 520.0

	var card: Dictionary
	var data: ItemData
	var grid := Vector2i(3, 1)
	var finished := false
	var face := Color(0.2, 0.4, 0.3)  # art
	var accent := Color(0.95, 0.85, 0.4)  # art
	var rim := Color.WHITE  # art
	var _mask: Image
	var _texture: ImageTexture
	var _dirty := false
	var _panel_of := PackedByteArray()
	var _area := PackedInt32Array()
	var _cleared := PackedInt32Array()
	var _revealed: Array[bool] = []
	var _brush := 26.0
	var _reveal_share := 0.55
	var _dragging := false
	var _last := Vector2.ZERO
	var _cursor := Vector2(-1, -1)
	var _pad_held := false
	var _time := 0.0
	var _hover := Vector2(-1, -1)

	func setup(for_card: Dictionary, ticket: ItemData) -> void:
		card = for_card
		data = ticket
		grid = LotteryTable.panels(ticket.id)
		var look: Dictionary = ticket.stats.get("ticket", {})
		face = Color.from_string(str(look.get("face", "335544")), face)  # art
		accent = Color.from_string(str(look.get("accent", "eedd66")), accent)  # art
		rim = Palette.rarity_color(ticket.rarity)
		var screen := LotteryTable.screen()
		_brush = float(screen.brush)
		_reveal_share = float(screen.reveal_share)
		custom_minimum_size = Vector2(WIDTH, HEADER + grid.y * PANEL + (grid.y - 1) * GAP + FOOTER)
		size = custom_minimum_size
		focus_mode = Control.FOCUS_ALL
		clip_contents = true
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_CROSS
		_build_mask()
		_cursor = panel_rect(0).get_center()

	func panel_count() -> int:
		return grid.x * grid.y

	## Panel `index`'s rectangle in card pixels.
	func panel_rect(index: int) -> Rect2:
		var width := grid.x * PANEL + (grid.x - 1) * GAP
		var left := (WIDTH - width) * 0.5
		var column := index % grid.x
		var row := index / grid.x
		return Rect2(left + column * (PANEL + GAP), HEADER + row * (PANEL + GAP), PANEL, PANEL)

	func revealed_count() -> int:
		return _revealed.count(true)

	func is_revealed(index: int) -> bool:
		return _revealed[index]

	## The share of panel `index`'s coating scratched off (0-1).
	func cleared_share(index: int) -> float:
		return float(_cleared[index]) / maxf(float(_area[index]), 1.0)

	# --- The coating ---

	func _build_mask() -> void:
		var mask_size := Vector2i(ceili(custom_minimum_size.x * MASK_SCALE), ceili(custom_minimum_size.y * MASK_SCALE))
		_mask = Image.create(mask_size.x, mask_size.y, false, Image.FORMAT_RGBA8)
		_mask.fill(Color(0, 0, 0, 0))  # art
		_panel_of.resize(mask_size.x * mask_size.y)
		_panel_of.fill(255)
		_area.resize(panel_count())
		_area.fill(0)
		_cleared.resize(panel_count())
		_cleared.fill(0)
		_revealed.resize(panel_count())
		_revealed.fill(false)
		var rng := RandomNumberGenerator.new()
		rng.seed = int(card.get("number", 0)) * 31 + 7
		for index in panel_count():
			var area := _mask_rect(panel_rect(index))
			for y in range(area.position.y, area.end.y):
				for x in range(area.position.x, area.end.x):
					var edge := x == area.position.x or y == area.position.y or x == area.end.x - 1 or y == area.end.y - 1
					var stripe := 0.05 if (x + y) % 9 < 2 else 0.0
					var shade := 0.74 - float(y - area.position.y) / area.size.y * 0.12 - stripe + rng.randf_range(-0.035, 0.035)
					var tone := Color(shade, shade + 0.01, shade + 0.04, 1.0) if not edge else Color(0.5, 0.52, 0.56, 1.0)  # art
					_mask.set_pixel(x, y, tone)
					_panel_of[y * _mask.get_width() + x] = index
			_area[index] = area.size.x * area.size.y
		_texture = ImageTexture.create_from_image(_mask)

	func _mask_rect(rect: Rect2) -> Rect2i:
		return Rect2i(Vector2i((rect.position * MASK_SCALE).round()), Vector2i((rect.size * MASK_SCALE).round()))

	## Erases the coating along a line, a brush stamp every third of a radius.
	func scratch_line(from: Vector2, to: Vector2) -> void:
		if finished:
			return
		var steps := maxi(ceili(from.distance_to(to) / (_brush / 3.0)), 1)
		for step in steps + 1:
			_stamp(from.lerp(to, float(step) / steps))

	## One soft round brush stamp at `at` (card pixels): the coating's alpha falls toward the middle.
	func _stamp(at: Vector2) -> void:
		var centre := at * MASK_SCALE
		var radius := _brush * MASK_SCALE
		var width := _mask.get_width()
		var area := Rect2i(Vector2i((centre - Vector2(radius, radius)).floor()), Vector2i(ceili(radius * 2.0) + 1, ceili(radius * 2.0) + 1)).intersection(
			Rect2i(Vector2i.ZERO, _mask.get_size()))
		var touched := {}
		for y in range(area.position.y, area.end.y):
			for x in range(area.position.x, area.end.x):
				var index := _panel_of[y * width + x]
				if index == 255 or _revealed[index]:
					continue
				var distance := centre.distance_to(Vector2(x + 0.5, y + 0.5)) / radius
				if distance >= 1.0:
					continue
				var pixel := _mask.get_pixel(x, y)
				var left := minf(pixel.a, smoothstep(0.45, 1.0, distance))
				if left >= pixel.a:
					continue
				if pixel.a >= CLEAR_ALPHA and left < CLEAR_ALPHA:
					_cleared[index] += 1
				pixel.a = left
				_mask.set_pixel(x, y, pixel)
				touched[index] = true
		if touched.is_empty():
			return
		_dirty = true
		scratched.emit()
		for index: int in touched:
			if not _revealed[index] and cleared_share(index) >= _reveal_share:
				reveal(index)

	## Uncovers panel `index` whole.
	func reveal(index: int) -> void:
		if _revealed[index]:
			return
		_revealed[index] = true
		_mask.fill_rect(_mask_rect(panel_rect(index)), Color(0, 0, 0, 0))  # art
		_cleared[index] = _area[index]
		_dirty = true
		queue_redraw()
		panel_revealed.emit(index)

	func reveal_all() -> void:
		for index in panel_count():
			if not _revealed[index]:
				_revealed[index] = true
				_mask.fill_rect(_mask_rect(panel_rect(index)), Color(0, 0, 0, 0))  # art
				_cleared[index] = _area[index]
		_dirty = true
		queue_redraw()

	# --- Input ---

	func _gui_input(event: InputEvent) -> void:
		var button := event as InputEventMouseButton
		if button and button.button_index == MOUSE_BUTTON_LEFT:
			_dragging = button.pressed
			_last = button.position
			if button.pressed:
				grab_focus()
				scratch_line(button.position, button.position)
			accept_event()
			return
		var motion := event as InputEventMouseMotion
		if motion:
			_hover = motion.position
			queue_redraw()
			if _dragging and motion.button_mask & MOUSE_BUTTON_MASK_LEFT:
				scratch_line(_last, motion.position)
				_last = motion.position
			accept_event()
			return
		var touch := event as InputEventScreenTouch
		if touch:
			_dragging = touch.pressed
			_last = touch.position
			if touch.pressed:
				scratch_line(touch.position, touch.position)
			accept_event()
			return
		var drag := event as InputEventScreenDrag
		if drag:
			scratch_line(_last, drag.position)
			_last = drag.position
			accept_event()
			return
		# The stick, the d-pad and the arrows move the scratch cursor, not the focus; A scratches.
		for action: String in ["ui_left", "ui_right", "ui_up", "ui_down"]:
			if event.is_action(action):
				accept_event()
				return
		if event.is_action("ui_accept"):
			_pad_held = event.is_pressed()
			if _pad_held:
				scratch_line(_cursor, _cursor)
			accept_event()

	func _notification(what: int) -> void:
		if what == NOTIFICATION_MOUSE_EXIT:
			_hover = Vector2(-1, -1)
			queue_redraw()
		elif what == NOTIFICATION_FOCUS_EXIT:
			_pad_held = false

	func _process(delta: float) -> void:
		_time += delta
		if has_focus() and not finished:
			var move := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
			if move != Vector2.ZERO:
				var before := _cursor
				_cursor = (_cursor + move * CURSOR_SPEED * delta).clamp(Vector2.ZERO, size)
				if _pad_held and Input.is_action_pressed("ui_accept"):
					scratch_line(before, _cursor)
				queue_redraw()
		if _dirty:
			_dirty = false
			_texture.update(_mask)
			queue_redraw()
		if finished and card.get("win", false):
			queue_redraw()

	# --- Drawing ---

	func _draw() -> void:
		var bounds := Rect2(Vector2.ZERO, size)
		var font := get_theme_default_font()
		# The card: its face, a lighter band at the top, pinstripes in the accent, the rarity's border.
		draw_rect(bounds, face)
		draw_rect(Rect2(0, 0, size.x, HEADER - 18.0), face.lightened(0.12))
		var stripe := Color(accent, 0.07)
		var x := -size.y
		while x < size.x:
			draw_line(Vector2(x, size.y), Vector2(x + size.y, 0), stripe, 2.0)
			x += 22.0
		draw_rect(bounds.grow(-6.0), Color(accent, 0.55), false, 2.0)
		draw_rect(bounds, rim, false, 6.0)
		# The title, its motif in both corners, the rule.
		var title := data.display_name.to_upper()
		draw_string_outline(font, Vector2(0, 62), title, HORIZONTAL_ALIGNMENT_CENTER, size.x, 50, 8, face.darkened(0.5))
		draw_string(font, Vector2(0, 62), title, HORIZONTAL_ALIGNMENT_CENTER, size.x, 50, accent)
		draw_string(font, Vector2(0, 96), "MATCH 3 SYMBOLS  ·  WIN THAT PRIZE", HORIZONTAL_ALIGNMENT_CENTER, size.x, 18, Color(1, 1, 1, 0.8))  # art
		var motif := str(data.stats.get("ticket", {}).get("motif", "clover"))
		draw_symbol(self, motif, Vector2(54, 54), 34.0, accent)
		draw_symbol(self, motif, Vector2(size.x - 54, 54), 34.0, accent)
		# The panels: a symbol and what it pays, then the coating over them.
		for index in panel_count():
			var rect := panel_rect(index)
			draw_rect(rect, Color(0.96, 0.93, 0.84))  # art
			draw_rect(rect, face.darkened(0.3), false, 2.0)
			var panel: Dictionary = card.panels[index] if index < card.get("panels", []).size() else {}
			draw_symbol(self, str(panel.get("symbol", "")), rect.get_center() - Vector2(0, 14), 42.0)
			draw_string(font, Vector2(rect.position.x, rect.end.y - 16), str(panel.get("text", "")), HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 17,
				Color(0.18, 0.14, 0.1))  # art
		draw_texture_rect(_texture, Rect2(Vector2.ZERO, Vector2(_mask.get_size()) / MASK_SCALE), false)
		# A win: the three matching panels pulse in gold once the card is done.
		if finished and card.get("win", false):
			var glow := Color(1.0, 0.82, 0.25, 0.55 + 0.45 * sin(_time * 6.0))  # art
			for index in panel_count():
				if str(card.panels[index].symbol) == str(card.prize.symbol):
					draw_rect(panel_rect(index).grow(4.0), glow, false, 5.0)
		# The footer: the serial number and, once done, the result banner.
		var footer_y := size.y - FOOTER
		draw_string(font, Vector2(24, size.y - 18), "No. %06d-%02d" % [(int(card.get("number", 0)) * 7919 + 104729) % 1000000, int(card.get("number", 0)) % 100],
			HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1, 1, 1, 0.55))  # art
		draw_string(font, Vector2(0, size.y - 18), "NO CASH VALUE UNTIL SCRATCHED", HORIZONTAL_ALIGNMENT_RIGHT, size.x - 24, 15, Color(1, 1, 1, 0.55))  # art
		if finished:
			var win: bool = card.get("win", false)
			var banner := Rect2(40, footer_y + 6, size.x - 80, 34)
			draw_rect(banner, Color(0.1, 0.08, 0.02, 0.85) if win else Color(0.08, 0.08, 0.1, 0.85))  # art
			draw_string(font, Vector2(banner.position.x, banner.position.y + 26), ("WIN  ·  " + Lottery.short_text(card.prize)) if win else "NO WIN",
				HORIZONTAL_ALIGNMENT_CENTER, banner.size.x, 24, Color(1.0, 0.84, 0.35) if win else Color(0.7, 0.7, 0.74))  # art
		# The brush: a ring under the mouse, and the controller's cursor.
		if not finished:
			if _hover.x >= 0.0:
				draw_arc(_hover, _brush, 0.0, TAU, 32, Color(1, 1, 1, 0.5), 2.0)  # art
			if InputHub.is_controller() and has_focus():
				draw_arc(_cursor, _brush, 0.0, TAU, 32, Color(1.0, 0.85, 0.3, 0.9), 3.0)  # art
				draw_circle(_cursor, 3.0, Color(1.0, 0.85, 0.3))  # art

	## Draws symbol `id` (LotteryTable.SYMBOLS) centred on `at`, `radius` across, on `canvas`; in its own
	## colours, or all in `tint` when given (the card's corner motifs).
	static func draw_symbol(canvas: CanvasItem, id: String, at: Vector2, radius: float, tint := Color(0, 0, 0, 0)) -> void:  # art
		var r := radius
		var own := tint.a <= 0.0
		match id:
			"coin":
				canvas.draw_circle(at, r, Color(0.86, 0.66, 0.16) if own else tint)  # art
				canvas.draw_arc(at, r * 0.78, 0.0, TAU, 32, Color(0.6, 0.42, 0.08) if own else tint.darkened(0.3), r * 0.1)  # art
				canvas.draw_rect(Rect2(at - Vector2(r * 0.12, r * 0.42), Vector2(r * 0.24, r * 0.84)), Color(0.98, 0.84, 0.36) if own else tint.lightened(0.3))  # art
			"bag":
				var cloth := Color(0.58, 0.42, 0.24) if own else tint  # art
				canvas.draw_circle(at + Vector2(0, r * 0.18), r * 0.82, cloth)
				canvas.draw_colored_polygon(PackedVector2Array([at + Vector2(-r * 0.32, -r * 0.62), at + Vector2(r * 0.32, -r * 0.62),
					at + Vector2(r * 0.12, -r * 0.3), at + Vector2(-r * 0.12, -r * 0.3)]), cloth.darkened(0.15))
				canvas.draw_line(at + Vector2(-r * 0.3, -r * 0.34), at + Vector2(r * 0.3, -r * 0.34), Color(0.9, 0.75, 0.3) if own else tint.lightened(0.3), r * 0.12)  # art
				canvas.draw_circle(at + Vector2(0, r * 0.24), r * 0.3, Color(0.9, 0.75, 0.3) if own else tint.lightened(0.3))  # art
			"crown":
				var gold := Color(0.95, 0.75, 0.15) if own else tint  # art
				canvas.draw_colored_polygon(PackedVector2Array([at + Vector2(-r, r * 0.6), at + Vector2(-r, -r * 0.5), at + Vector2(-r * 0.5, 0.0),
					at + Vector2(0, -r * 0.8), at + Vector2(r * 0.5, 0.0), at + Vector2(r, -r * 0.5), at + Vector2(r, r * 0.6)]), gold)
				for spot: Vector2 in [Vector2(-r * 0.5, r * 0.3), Vector2(0, r * 0.3), Vector2(r * 0.5, r * 0.3)]:
					canvas.draw_circle(at + spot, r * 0.13, Color(0.8, 0.12, 0.2) if own else tint.darkened(0.4))  # art
			"drop":
				var water := Player.TRICK_COLOR if own else tint
				canvas.draw_circle(at + Vector2(0, r * 0.25), r * 0.66, water)
				canvas.draw_colored_polygon(PackedVector2Array([at + Vector2(0, -r), at + Vector2(r * 0.6, r * 0.05), at + Vector2(-r * 0.6, r * 0.05)]), water)
				canvas.draw_circle(at + Vector2(-r * 0.22, r * 0.12), r * 0.14, Color(1, 1, 1, 0.6))  # art
			"crate":
				var wood := Color(0.62, 0.45, 0.26) if own else tint  # art
				canvas.draw_rect(Rect2(at - Vector2(r * 0.8, r * 0.8), Vector2(r * 1.6, r * 1.6)), wood)
				for offset: float in [-0.3, 0.3]:
					canvas.draw_line(at + Vector2(-r * 0.8, r * offset), at + Vector2(r * 0.8, r * offset), wood.darkened(0.35), r * 0.08)
				canvas.draw_line(at + Vector2(-r * 0.8, -r * 0.8), at + Vector2(r * 0.8, r * 0.8), wood.darkened(0.35), r * 0.1)
			"gem":
				var stone := Color(0.4, 0.85, 0.95) if own else tint  # art
				canvas.draw_colored_polygon(PackedVector2Array([at + Vector2(-r * 0.9, -r * 0.25), at + Vector2(-r * 0.45, -r * 0.7), at + Vector2(r * 0.45, -r * 0.7),
					at + Vector2(r * 0.9, -r * 0.25), at + Vector2(0, r * 0.9)]), stone)
				canvas.draw_line(at + Vector2(-r * 0.9, -r * 0.25), at + Vector2(r * 0.9, -r * 0.25), stone.darkened(0.3), 2.0)
				canvas.draw_line(at + Vector2(-r * 0.3, -r * 0.25), at + Vector2(0, r * 0.9), stone.darkened(0.3), 2.0)
				canvas.draw_line(at + Vector2(r * 0.3, -r * 0.25), at + Vector2(0, r * 0.9), stone.darkened(0.3), 2.0)
			"star":
				var points := PackedVector2Array()
				for i in 10:
					var angle := -PI / 2.0 + i * PI / 5.0
					points.append(at + Vector2(cos(angle), sin(angle)) * (r if i % 2 == 0 else r * 0.42))
				canvas.draw_colored_polygon(points, Color(0.98, 0.82, 0.2) if own else tint)  # art
			"mask":
				var cloth := Color(0.55, 0.3, 0.75) if own else tint  # art
				canvas.draw_colored_polygon(PackedVector2Array([at + Vector2(-r, -r * 0.35), at + Vector2(r, -r * 0.35), at + Vector2(r * 0.85, r * 0.35),
					at + Vector2(r * 0.15, r * 0.45), at + Vector2(0, r * 0.2), at + Vector2(-r * 0.15, r * 0.45), at + Vector2(-r * 0.85, r * 0.35)]), cloth)
				canvas.draw_circle(at + Vector2(-r * 0.45, 0), r * 0.18, Color(0.96, 0.93, 0.84) if own else tint.darkened(0.5))  # art
				canvas.draw_circle(at + Vector2(r * 0.45, 0), r * 0.18, Color(0.96, 0.93, 0.84) if own else tint.darkened(0.5))  # art
			"clover":
				var leaf := Color(0.2, 0.62, 0.3) if own else tint  # art
				for offset: Vector2 in [Vector2(0, -0.42), Vector2(0.42, 0), Vector2(0, 0.42), Vector2(-0.42, 0)]:
					canvas.draw_circle(at + offset * r, r * 0.4, leaf)
				canvas.draw_line(at, at + Vector2(r * 0.5, r), leaf.darkened(0.3), r * 0.12)
			"horseshoe":
				var iron := Color(0.55, 0.57, 0.62) if own else tint  # art
				canvas.draw_arc(at + Vector2(0, -r * 0.1), r * 0.7, PI * 0.85, PI * 2.15, 24, iron, r * 0.3)
				for spot: Vector2 in [Vector2(-0.62, 0.15), Vector2(-0.66, -0.3), Vector2(0.62, 0.15), Vector2(0.66, -0.3)]:
					canvas.draw_circle(at + spot * r, r * 0.06, iron.darkened(0.5))
			"bell":
				var brass := Color(0.92, 0.72, 0.22) if own else tint  # art
				canvas.draw_colored_polygon(PackedVector2Array([at + Vector2(-r * 0.3, -r * 0.7), at + Vector2(r * 0.3, -r * 0.7), at + Vector2(r * 0.55, r * 0.2),
					at + Vector2(r * 0.85, r * 0.55), at + Vector2(-r * 0.85, r * 0.55), at + Vector2(-r * 0.55, r * 0.2)]), brass)
				canvas.draw_circle(at + Vector2(0, r * 0.72), r * 0.16, brass.darkened(0.3))
			"cherry":
				var stem := Color(0.25, 0.5, 0.2) if own else tint.darkened(0.3)  # art
				canvas.draw_line(at + Vector2(-r * 0.4, r * 0.3), at + Vector2(r * 0.1, -r * 0.8), stem, r * 0.08)
				canvas.draw_line(at + Vector2(r * 0.45, r * 0.3), at + Vector2(r * 0.1, -r * 0.8), stem, r * 0.08)
				canvas.draw_circle(at + Vector2(-r * 0.4, r * 0.4), r * 0.36, Color(0.82, 0.1, 0.15) if own else tint)  # art
				canvas.draw_circle(at + Vector2(r * 0.45, r * 0.4), r * 0.36, Color(0.82, 0.1, 0.15) if own else tint)  # art
			"bolt":
				canvas.draw_colored_polygon(PackedVector2Array([at + Vector2(r * 0.2, -r), at + Vector2(-r * 0.5, r * 0.1), at + Vector2(-r * 0.05, r * 0.1),
					at + Vector2(-r * 0.25, r), at + Vector2(r * 0.5, -r * 0.15), at + Vector2(r * 0.05, -r * 0.15)]), Color(0.95, 0.9, 0.4) if own else tint)  # art
			"bars":
				var gold := Color(0.95, 0.75, 0.2) if own else tint  # art
				for spot: Vector2 in [Vector2(-0.5, 0.35), Vector2(0.5, 0.35), Vector2(0.0, -0.3)]:
					var centre := at + spot * r
					canvas.draw_colored_polygon(PackedVector2Array([centre + Vector2(-r * 0.5, r * 0.25), centre + Vector2(r * 0.5, r * 0.25),
						centre + Vector2(r * 0.35, -r * 0.25), centre + Vector2(-r * 0.35, -r * 0.25)]), gold)
