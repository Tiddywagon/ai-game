class_name FloorMap
extends Control
## The map of a generated floor (DESIGN.md §5.3, §13.9), drawn from its FloorRooms on the floor's grid:
## the minimap docked in the HUD's top right corner (`follow`: centred on you, floors.json map
## minimap_scale, clipped to its square) and the full-floor map (FloorMapOverlay: the floor fitted in, then
## zoomed (`zoom`, zoom_by()) and panned (`centre`, pan_by()), recentred on you when it opens).
## Rooms show as their shapes, the corridors and doorways between them: a room you've walked through
## lighter, one you've seen into darker, one only known (a room with a door to one you've walked into:
## DESIGN.md §13.9) as its outline; the room you're in has an amber outline. A Secret room shows only once
## it's found. Each shown room has its type's icon: Start (a house), Loot (a crate), a loot room's chest
## (DESIGN.md §5.6: its lid in the center chest's tier colour once seen, dimmed once its item is out),
## EXIT (an extraction room; its zone as a ring once found), the boss (B), supply (S), the Wandering Trader
## ($), a challenge (!), a Locked Key Room (K), a Secret room (?) with a hidden exit. What's in a room shows
## once it's seen: the stairs or elevator (a triangle, green once open), a landmark's gold diamond (and
## its name on the full map). A locked door is red with the key it needs (its name on the full map), a
## secret wall shows once broken. Teleporters (FloorLevel.teleporters) show once activated as a cyan
## ring, the one picked for travel (`picked`) brighter. You are the amber arrow. Redraws every REDRAW
## seconds.

const REDRAW := 0.1
const ROOM_KNOWN := Color(0.227, 0.259, 0.196, 0.35)
const ROOM_SEEN := UiTheme.BORDER
const ROOM_VISITED := UiTheme.BORDER_LIGHT
const ROOM_EDGE := UiTheme.TEXT_DIM
const CORRIDOR := UiTheme.BORDER
const LOCKED := UiTheme.DANGER
const LANDMARK := UiTheme.KHAKI
const TELEPORTER := Color("63d6e0")
const ICONS := {"extraction": ["EXIT", UiTheme.GOOD], "boss": ["B", UiTheme.DANGER],
	"supply": ["S", UiTheme.INFO], "trader": ["$", UiTheme.KHAKI], "challenge": ["!", UiTheme.WARNING], "locked": ["K", UiTheme.DANGER],
	"secret": ["?", UiTheme.OLIVE]}
## Pixels left round the floor when it's fitted in.
const FIT_MARGIN := 40.0

## The floor shown, and whether it follows the player (the minimap) or fits the floor (the full map).
var level: FloorLevel
var follow := true
## Minimap scale.
var pixels_per_metre := 3.0
## The full map: how far it's zoomed in (times the floor fitted in), and the ground point (x, z) at its
## middle.
var zoom := 1.0
var centre := Vector2.ZERO
## The teleporter picked for travel on the full map (FloorMapOverlay), or null.
var picked: Node3D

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


## A point on the control to the ground (x, z).
func to_ground(at: Vector2) -> Vector2:
	return (at - size / 2.0) / _scale() + _origin()


## Pixels a metre now.
func _scale() -> float:
	if follow or level == null or level.plan == null:
		return pixels_per_metre
	return fit_scale() * zoom


## Pixels a metre with the whole floor fitted in.
func fit_scale() -> float:
	var rect := _floor_rect()
	return minf((size.x - FIT_MARGIN) / rect.size.x, (size.y - FIT_MARGIN) / rect.size.y)


func _origin() -> Vector2:
	if level == null:
		return Vector2.ZERO
	if follow:
		return _player_flat() if level.player_node() else Vector2.ZERO
	return centre


func _player_flat() -> Vector2:
	var at := level.player_node().global_position
	return Vector2(at.x, at.z)


## The floor's bounds on the ground, in metres.
func _floor_rect() -> Rect2:
	var cells := level.plan.grid_rect()
	var cell := level.plan.cell
	return Rect2(Vector2(cells.position) * cell - Vector2.ONE * cell / 2.0, Vector2(cells.size) * cell)


## The full map: centred on you (as near as the floor's edges let it), at `zoom_factor` (below 0: as it is).
func recentre(zoom_factor := -1.0) -> void:
	if zoom_factor > 0.0:
		zoom = zoom_factor
	centre = _player_flat() if level and level.player_node() else _floor_rect().get_center()
	_keep_in()


## The full map: zoomed by `factor` within `limits` ([out, in]), the ground under `about` (a point on the
## control) staying put.
func zoom_by(factor: float, limits: Vector2, about := Vector2(-1, -1)) -> void:
	var pivot := size / 2.0 if about.x < 0.0 else about
	var ground := to_ground(pivot)
	zoom = clampf(zoom * factor, limits.x, limits.y)
	centre = ground - (pivot - size / 2.0) / _scale()
	_keep_in()


## The full map: dragged by `pixels` (the floor moves with them).
func pan_by(pixels: Vector2) -> void:
	centre -= pixels / _scale()
	_keep_in()


## Keeps the floor in view: no further than its edges, centred on an axis it fits.
func _keep_in() -> void:
	var rect := _floor_rect()
	var half := size / 2.0 / _scale()
	centre.x = rect.get_center().x if rect.size.x <= half.x * 2.0 else clampf(centre.x, rect.position.x + half.x, rect.end.x - half.x)
	centre.y = rect.get_center().y if rect.size.y <= half.y * 2.0 else clampf(centre.y, rect.position.y + half.y, rect.end.y - half.y)


## Rooms seen.
func seen_rooms() -> Array[FloorRoom]:
	var result: Array[FloorRoom] = []
	if level:
		for room in level.rooms:
			if room.seen:
				result.append(room)
	return result


## Rooms on the map: seen, or known (their outline and icon).
func shown_rooms() -> Array[FloorRoom]:
	var result: Array[FloorRoom] = []
	if level:
		for room in level.rooms:
			if room.seen or room.known:
				result.append(room)
	return result


## The teleporters on the map: activated ones in rooms on it.
func shown_teleporters() -> Array[Node3D]:
	var result: Array[Node3D] = []
	if level:
		for pad in level.teleporters:
			if is_instance_valid(pad) and pad.active:
				result.append(pad)
	return result


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(UiTheme.BG, 0.82))
	if level == null or level.plan == null:
		return
	var scale_now := _scale()
	var font := get_theme_default_font()
	var player := level.player_node()
	var shown := shown_rooms()
	for link: Dictionary in level.builder.links:
		if not (shown.has(level.rooms[link.rooms[0]]) and shown.has(level.rooms[link.rooms[1]])):
			continue
		if link.kind == "secret" and not (link.node as SecretWall).is_broken:
			continue
		_draw_walkway(link, scale_now)
	var here := level.room_at(player.global_position) if player else null
	for room in shown:
		var fill := ROOM_VISITED if room.visited else ROOM_SEEN if room.seen else ROOM_KNOWN
		for at: Vector2i in room.room.cells:
			var rect := _cell_rect(room, at)
			draw_rect(Rect2(to_canvas(rect.position), rect.size * scale_now), fill)
		if room != here:
			_draw_outline(room, ROOM_EDGE if room.seen else Color(ROOM_EDGE, 0.8), 1.0)
	if here:
		_draw_outline(here, UiTheme.AMBER, 2.0)
	for link: Dictionary in level.builder.links:
		var a: FloorRoom = level.rooms[link.rooms[0]]
		var b: FloorRoom = level.rooms[link.rooms[1]]
		if not (shown.has(a) or shown.has(b)) or link.kind == "secret":
			continue
		var door := link.node as Door
		var at := to_canvas(Vector2(link.at.x, link.at.z))
		if door and door.locked:
			draw_circle(at, 5.0, LOCKED)
			draw_string(font, at + Vector2(-4, 4), "K", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, UiTheme.TEXT_BRIGHT)
			if not follow:
				draw_string(font, at + Vector2(8, 4), door.key_name(), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, LOCKED.lightened(0.2))
	for room in shown:
		_draw_icons(room, font, scale_now)
	for pad in shown_teleporters():
		var at := to_canvas(Vector2(pad.global_position.x, pad.global_position.z))
		var radius := 5.0 if follow else 8.0
		if pad == picked:
			draw_circle(at, radius + 6.0, Color(TELEPORTER, 0.3))
			draw_arc(at, radius + 6.0, 0.0, TAU, 24, UiTheme.TEXT_BRIGHT, 2.0, true)
		draw_arc(at, radius, 0.0, TAU, 20, TELEPORTER, 2.0, true)
		draw_circle(at, radius * 0.4, TELEPORTER)
	if player:
		var at := to_canvas(_player_flat())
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


## `room`'s outline: the sides of its cells with no cell of its own beyond them.
func _draw_outline(room: FloorRoom, color: Color, width: float) -> void:
	var cells: Array = room.room.cells
	for at: Vector2i in cells:
		var rect := _cell_rect(room, at)
		var corners := [to_canvas(rect.position), to_canvas(Vector2(rect.end.x, rect.position.y)), to_canvas(rect.end),
			to_canvas(Vector2(rect.position.x, rect.end.y))]
		var sides := [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]
		for i in 4:
			if not cells.has(at + sides[i]):
				draw_line(corners[i], corners[(i + 1) % 4], color, width)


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
## center chest's tier colour (plain gold while the room is only known); dimmed once every center chest in
## it is open, gone or sprung. `size`: 1 on the full map, smaller on the minimap.
static func draw_loot_icon(canvas: CanvasItem, centre: Vector2, room: FloorRoom, size := 1.0) -> void:
	var look := loot_icon(room)
	var alpha: float = look.alpha
	var lid: Color = look.lid if room.seen else UiTheme.AMBER
	canvas.draw_circle(centre, 14.0 * size, Color(UiTheme.OUTLINE, 0.75 * alpha))
	canvas.draw_arc(centre, 14.0 * size, 0.0, TAU, 32, Color(UiTheme.AMBER, 0.8 * alpha), 1.5, true)
	canvas.draw_rect(Rect2(centre + Vector2(-9.0, -1.0) * size, Vector2(18.0, 8.0) * size), Color(UiTheme.AMBER, alpha))
	canvas.draw_rect(Rect2(centre + Vector2(-9.0, -7.0) * size, Vector2(18.0, 5.5) * size), Color(lid, alpha))
	canvas.draw_rect(Rect2(centre + Vector2(-9.0, -7.0) * size, Vector2(18.0, 14.0) * size), Color(UiTheme.OUTLINE, alpha), false, 1.0)
	canvas.draw_line(centre + Vector2(-9.0, -1.5) * size, centre + Vector2(9.0, -1.5) * size, Color(UiTheme.OUTLINE, alpha), 1.0)
	canvas.draw_rect(Rect2(centre + Vector2(-2.0, -3.0) * size, Vector2(4.0, 4.5) * size), Color(UiTheme.OUTLINE, alpha))


## The Start room's icon: a little house.
func _draw_start_icon(centre: Vector2, size: float) -> void:
	draw_circle(centre, 9.0 * size, Color(UiTheme.OUTLINE, 0.7))
	draw_colored_polygon(PackedVector2Array([centre + Vector2(0, -6) * size, centre + Vector2(6, -1) * size, centre + Vector2(4, -1) * size,
		centre + Vector2(4, 5) * size, centre + Vector2(-4, 5) * size, centre + Vector2(-4, -1) * size, centre + Vector2(-6, -1) * size]), UiTheme.TEXT)


## A Loot room's icon: a crate.
func _draw_crate_icon(centre: Vector2, size: float) -> void:
	draw_circle(centre, 9.0 * size, Color(UiTheme.OUTLINE, 0.7))
	var box := Rect2(centre - Vector2(5, 5) * size, Vector2(10, 10) * size)
	draw_rect(box, UiTheme.KHAKI)
	draw_rect(box, UiTheme.OUTLINE, false, 1.0)
	draw_line(box.position, box.end, UiTheme.OUTLINE, 1.0)
	draw_line(Vector2(box.end.x, box.position.y), Vector2(box.position.x, box.end.y), UiTheme.OUTLINE, 1.0)


func _draw_icons(room: FloorRoom, font: Font, scale_now: float) -> void:
	var centre_3d := level.plan.room_centre(room.id())
	var centre := to_canvas(Vector2(centre_3d.x, centre_3d.z))
	var size := 0.7 if follow else 1.0
	var icon: Array = ICONS.get(room.type(), [])
	if room.type() == "secret" and room.extracts.is_empty():
		icon = []
	if not icon.is_empty():
		var radius := (9.0 if str(icon[0]).length() == 1 else 15.0) * size
		draw_circle(centre, radius, Color(icon[1], 0.85))
		draw_string(font, centre + Vector2(-radius + 2.0, 4.0 * size), str(icon[0]), HORIZONTAL_ALIGNMENT_CENTER, radius * 2.0 - 4.0,
			roundi(11 * size) if str(icon[0]).length() == 1 else roundi(10 * size), UiTheme.OUTLINE)
	match room.type():
		"start":
			_draw_start_icon(centre, size)
		"loot":
			_draw_crate_icon(centre, size)
		"treasure":
			draw_loot_icon(self, centre, room, size)
	if not room.seen:
		return  # Only known: its outline and icon, not what's in it.
	var marked := not icon.is_empty() or room.type() in ["start", "loot", "treasure"]
	if room.poi:  # A landmark (DESIGN.md §5.3): a gold diamond, and its name on the full map.
		var mark := centre + Vector2(0.0, (19.0 if room.type() == "treasure" else 14.0 if marked else 0.0) * size)
		var d := 5.0 * size
		draw_colored_polygon(PackedVector2Array([mark + Vector2(0, -d), mark + Vector2(d, 0), mark + Vector2(0, d), mark + Vector2(-d, 0)]),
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
	if room.floor_exit and room.floor_exit.has_stairs:
		var exit_at := to_canvas(Vector2(room.floor_exit.global_position.x, room.floor_exit.global_position.z))
		var color := UiTheme.GOOD if room.floor_exit.is_open else UiTheme.TEXT_DIM
		var s := size
		draw_colored_polygon(PackedVector2Array([exit_at + Vector2(-7, -5) * s, exit_at + Vector2(7, -5) * s, exit_at + Vector2(0, 7) * s]), color)
