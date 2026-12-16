class_name FloorMap
extends Control
## The map of a generated floor (DESIGN.md §5.3), drawn from its FloorRooms: the minimap in the HUD's top
## left corner (`follow`: centred on you, a fixed scale, clipped to its square) and the full-floor map
## (FloorMapOverlay: the whole floor fitted in). Only rooms you've seen are drawn (the ones you've walked
## through lighter), with their doorways; a room's icon shows once you've seen it: EXIT (an extraction
## room; its zone as a ring), the boss (B) and the stairs or elevator (a triangle, green once open),
## a loot room's chest (DESIGN.md §5.6: its lid in the center chest's tier colour, dimmed once its item is
## out), supply (S), the Wandering Trader ($), a challenge (!), a Locked Key Room (K); a locked
## door is red with the key it needs (its name on the full map), a secret wall shows once broken; a
## landmark room has a gold diamond (and its name on the full map). You
## are the amber arrow. Redraws every REDRAW seconds.

const REDRAW := 0.1
const ROOM_SEEN := UiTheme.BORDER
const ROOM_VISITED := UiTheme.BORDER_LIGHT
const CORRIDOR := UiTheme.BORDER
const LOCKED := UiTheme.DANGER
const LANDMARK := UiTheme.KHAKI
const ICONS := {"extraction": ["EXIT", UiTheme.GOOD], "boss": ["B", UiTheme.DANGER],
	"supply": ["S", UiTheme.INFO], "trader": ["$", UiTheme.KHAKI], "challenge": ["!", UiTheme.WARNING], "locked": ["K", UiTheme.DANGER],
	"secret": ["?", UiTheme.OLIVE]}

## The floor shown, and whether it follows the player (the minimap) or fits the floor (the full map).
var level: FloorLevel
var follow := true
## Minimap scale.
var pixels_per_metre := 3.0

var _timer := 0.0


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	_timer -= delta
	if _timer <= 0.0:
		_timer = REDRAW
		queue_redraw()


## Ground (x, z) to a point on the control.
func to_canvas(point: Vector2) -> Vector2:
	return (point - _origin()) * _scale() + size / 2.0


func _scale() -> float:
	if follow or level == null or level.plan == null:
		return pixels_per_metre
	var rect := _floor_rect()
	return minf((size.x - 40.0) / rect.size.x, (size.y - 40.0) / rect.size.y)


func _origin() -> Vector2:
	if level == null:
		return Vector2.ZERO
	if follow and level.player_node():
		var at := level.player_node().global_position
		return Vector2(at.x, at.z)
	return _floor_rect().get_center()


## The floor's bounds on the ground, in metres.
func _floor_rect() -> Rect2:
	var cells := level.plan.grid_rect()
	var cell := level.plan.cell
	return Rect2(Vector2(cells.position) * cell - Vector2.ONE * cell / 2.0, Vector2(cells.size) * cell)


## Rooms seen ({id: FloorRoom}).
func seen_rooms() -> Array[FloorRoom]:
	var result: Array[FloorRoom] = []
	if level:
		for room in level.rooms:
			if room.seen:
				result.append(room)
	return result


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(UiTheme.BG, 0.82))
	if level == null or level.plan == null:
		return
	var scale_now := _scale()
	var font := get_theme_default_font()
	var player := level.player_node()
	for link: Dictionary in level.builder.links:
		var a: FloorRoom = level.rooms[link.rooms[0]]
		var b: FloorRoom = level.rooms[link.rooms[1]]
		if not (a.seen and b.seen):
			continue
		if link.kind == "secret" and not (link.node as SecretWall).is_broken:
			continue
		_draw_walkway(link, scale_now)
	for room in seen_rooms():
		var inside := room.contains(player.global_position) if player else false
		for at: Vector2i in room.room.cells:
			var rect := _cell_rect(room, at)
			draw_rect(Rect2(to_canvas(rect.position), rect.size * scale_now), ROOM_VISITED if room.visited else ROOM_SEEN)
		if inside:
			for at: Vector2i in room.room.cells:
				var rect := _cell_rect(room, at)
				draw_rect(Rect2(to_canvas(rect.position), rect.size * scale_now), UiTheme.AMBER, false, 1.5)
	for link: Dictionary in level.builder.links:
		var a: FloorRoom = level.rooms[link.rooms[0]]
		var b: FloorRoom = level.rooms[link.rooms[1]]
		if not (a.seen or b.seen) or link.kind == "secret":
			continue
		var door := link.node as Door
		var at := to_canvas(Vector2(link.at.x, link.at.z))
		if door and door.locked:
			draw_circle(at, 5.0, LOCKED)
			draw_string(font, at + Vector2(-4, 4), "K", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, UiTheme.TEXT_BRIGHT)
			if not follow:
				draw_string(font, at + Vector2(8, 4), door.key_name(), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, LOCKED.lightened(0.2))
		elif door and not (a.seen and b.seen):
			draw_rect(Rect2(at - Vector2(3, 3), Vector2(6, 6)), UiTheme.TEXT_DIM)
	for room in seen_rooms():
		_draw_icons(room, font, scale_now)
	if player:
		var at := to_canvas(Vector2(player.global_position.x, player.global_position.z))
		var facing := player.vision_facing() if player.has_method("vision_facing") else Vector2(0, -1)
		var forward := facing.normalized() * 8.0
		var side := Vector2(-forward.y, forward.x) * 0.6
		draw_colored_polygon(PackedVector2Array([at + forward, at - forward * 0.6 + side, at - forward * 0.6 - side]), UiTheme.AMBER)
	draw_rect(Rect2(Vector2.ZERO, size), UiTheme.BORDER, false, 1.0)


## A link's walkway: the passage between neighbours, or a corridor's length, 2.4 m wide.
func _draw_walkway(link: Dictionary, scale_now: float) -> void:
	var points: Array = link.get("path", [link.at, link.at])
	for i in points.size() - 1:
		var from: Vector3 = points[i]
		var to: Vector3 = points[i + 1]
		var rect := Rect2(Vector2(minf(from.x, to.x), minf(from.z, to.z)), Vector2.ZERO).grow(1.2)
		rect = rect.expand(Vector2(maxf(from.x, to.x), maxf(from.z, to.z)) + Vector2.ONE * 1.2)
		draw_rect(Rect2(to_canvas(rect.position), rect.size * scale_now), CORRIDOR)


## A cell's inside on the ground (to its walls, or to the next cell of the same room).
func _cell_rect(room: FloorRoom, at: Vector2i) -> Rect2:
	var cell := room.cell_size
	var cells: Array = room.room.cells
	var inside := room.half_inside
	var west := cell / 2.0 if cells.has(at + Vector2i(-1, 0)) else inside
	var east := cell / 2.0 if cells.has(at + Vector2i(1, 0)) else inside
	var north := cell / 2.0 if cells.has(at + Vector2i(0, -1)) else inside
	var south := cell / 2.0 if cells.has(at + Vector2i(0, 1)) else inside
	return Rect2(Vector2(at.x * cell - west, at.y * cell - north), Vector2(west + east, north + south))


## A loot room's icon's colours: {"lid": its tier's colour (the trim's for Gilded and Black Vault), "alpha":
## dimmed once every center chest in it is open, gone or sprung}.
static func loot_icon(room: FloorRoom) -> Dictionary:
	var tier := str(room.room.get("chest_tier", ""))
	var spent := not room.center_chests.is_empty() and room.center_chests.all(func(chest: CenterChest) -> bool: return chest.state != "closed")
	var lid := ChestLook.color(tier, "trim" if tier in ["gilded", "black_vault"] else "body", UiTheme.AMBER).lightened(0.25) if tier != "" else UiTheme.AMBER
	return {"lid": lid, "alpha": 0.45 if spent else 0.95}


## A loot room's icon (DESIGN.md §5.6) at `centre` on `canvas`: a little chest, gold, its lid in the
## center chest's tier colour; dimmed once every center chest in it is open, gone or sprung.
static func draw_loot_icon(canvas: CanvasItem, centre: Vector2, room: FloorRoom) -> void:
	var look := loot_icon(room)
	var alpha: float = look.alpha
	var lid: Color = look.lid
	canvas.draw_circle(centre, 14.0, Color(UiTheme.OUTLINE, 0.75 * alpha))
	canvas.draw_arc(centre, 14.0, 0.0, TAU, 32, Color(UiTheme.AMBER, 0.8 * alpha), 1.5, true)
	canvas.draw_rect(Rect2(centre + Vector2(-9.0, -1.0), Vector2(18.0, 8.0)), Color(UiTheme.AMBER, alpha))
	canvas.draw_rect(Rect2(centre + Vector2(-9.0, -7.0), Vector2(18.0, 5.5)), Color(lid, alpha))
	canvas.draw_rect(Rect2(centre + Vector2(-9.0, -7.0), Vector2(18.0, 14.0)), Color(UiTheme.OUTLINE, alpha), false, 1.0)
	canvas.draw_line(centre + Vector2(-9.0, -1.5), centre + Vector2(9.0, -1.5), Color(UiTheme.OUTLINE, alpha), 1.0)
	canvas.draw_rect(Rect2(centre + Vector2(-2.0, -3.0), Vector2(4.0, 4.5)), Color(UiTheme.OUTLINE, alpha))


func _draw_icons(room: FloorRoom, font: Font, scale_now: float) -> void:
	var centre_3d := level.plan.room_centre(room.id())
	var centre := to_canvas(Vector2(centre_3d.x, centre_3d.z))
	var icon: Array = ICONS.get(room.type(), [])
	if room.type() == "secret" and room.extracts.is_empty():
		icon = []
	if not icon.is_empty() and room.type() != "boss":
		var radius := 9.0 if str(icon[0]).length() == 1 else 15.0
		draw_circle(centre, radius, Color(icon[1], 0.85))
		draw_string(font, centre + Vector2(-radius + 3.0, 4.0), str(icon[0]), HORIZONTAL_ALIGNMENT_CENTER, radius * 2.0 - 6.0, 11, UiTheme.OUTLINE)
	if room.type() == "treasure":
		draw_loot_icon(self, centre, room)
	if room.poi:  # A landmark (DESIGN.md §5.3): a gold diamond, and its name on the full map.
		var mark := centre + Vector2(0.0, 19.0 if room.type() == "treasure" else 14.0 if not icon.is_empty() or room.type() == "boss" else 0.0)
		draw_colored_polygon(PackedVector2Array([mark + Vector2(0, -5), mark + Vector2(5, 0), mark + Vector2(0, 5), mark + Vector2(-5, 0)]),
			Color(LANDMARK, 0.9))
		if not follow:
			var text := room.poi.poi_name()
			var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
			var at := mark + Vector2(-width / 2.0, 19.0)
			draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 4, Color(UiTheme.OUTLINE, 0.8))  # Readable over the cell lines.
			draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, LANDMARK)
	for zone in room.extracts:
		if zone.available and zone.found:
			var at := to_canvas(Vector2(zone.global_position.x, zone.global_position.z))
			draw_arc(at, maxf(zone.radius * scale_now, 4.0), 0.0, TAU, 24, UiTheme.GOOD, 2.0)
	if room.type() == "boss":
		draw_circle(centre, 9.0, Color(ICONS.boss[1], 0.85))
		draw_string(font, centre + Vector2(-6.0, 4.0), "B", HORIZONTAL_ALIGNMENT_CENTER, 12.0, 11, UiTheme.OUTLINE)
		if room.floor_exit and room.floor_exit.has_stairs:
			var exit_at := to_canvas(Vector2(room.floor_exit.global_position.x, room.floor_exit.global_position.z))
			var color := UiTheme.GOOD if room.floor_exit.is_open else UiTheme.TEXT_DIM
			draw_colored_polygon(PackedVector2Array([exit_at + Vector2(-7, -5), exit_at + Vector2(7, -5), exit_at + Vector2(0, 7)]), color)
