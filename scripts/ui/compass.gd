class_name Compass
extends Control
## The HUD compass (DESIGN.md §13.9): a strip at the top centre with N, E, S and W, the eight-wind
## points, the degrees every 15° and a tick every 5°, turning with the way you face. The camera never
## turns (north is up the screen and the map, -Z), so the compass follows you: toward the reticle while
## you aim (Player.vision_facing()), else the way your body faces. What is straight ahead sits under the
## amber caret, and the heading reads under it ("NE 047"). Markers along the
## strip's bottom edge: the tracked quests' objectives on this map (an amber diamond) and the extracts you
## know (a square in the extract's state colour: open, needs something, closed; one you haven't found is
## left off, as on the extract list; on a generated floor, those whose room you've seen), and on a
## generated floor the stairs or elevator down once you've seen the boss room (a triangle pointing
## down, grey while sealed: FloorExit). There is no squad or placed marker in the game to show. A marker
## behind you sits at the strip's nearer edge as an arrow. Heading every frame, markers every
## MARKER_INTERVAL seconds; it redraws only when either changes.

## Degrees across the strip.
const SPAN := 180.0
const STRIP_HEIGHT := 40.0
## The markers' band under the strip, then the heading readout.
const MARKER_BAND := 16.0
const READOUT_HEIGHT := 26.0
const MARKER_INTERVAL := 0.25
const POINTS := ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]

## Whose heading it shows.
var player: Actor
## Where the tracked quests and the extracts come from (null outside a raid: no markers).
var raid: RaidController
## Degrees clockwise from north, 0-360.
var heading := 0.0
## [{"kind": "quest" / "extract", "bearing": degrees from north, "color", "name", "distance": metres}].
var markers: Array[Dictionary] = []
var _marker_left := 0.0


func _init() -> void:
	name = "Compass"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(640.0, STRIP_HEIGHT + MARKER_BAND + READOUT_HEIGHT)


## Degrees clockwise from north (-Z) of a direction on the ground (x, z).
static func heading_of(direction: Vector2) -> float:
	return fposmod(rad_to_deg(atan2(direction.x, -direction.y)), 360.0)


## The bearing from `from` to `to`, degrees clockwise from north.
static func bearing(from: Vector3, to: Vector3) -> float:
	return heading_of(Vector2(to.x - from.x, to.z - from.z))


## How far round from the heading a bearing is, -180 (left) to 180 (right).
static func offset(bearing_degrees: float, heading_degrees: float) -> float:
	return wrapf(bearing_degrees - heading_degrees, -180.0, 180.0)


## "N", "NE", ... for a heading.
static func point_name(degrees: float) -> String:
	return POINTS[roundi(fposmod(degrees, 360.0) / 45.0) % 8]


## "NE 047".
func heading_text() -> String:
	return "%s %03d" % [point_name(heading), roundi(heading) % 360]


## Where a bearing sits along the strip (pixels from its left edge; off the strip when behind you).
func x_of(bearing_degrees: float) -> float:
	return size.x * 0.5 + offset(bearing_degrees, heading) / (SPAN * 0.5) * size.x * 0.5


func _process(delta: float) -> void:
	if player == null or not is_instance_valid(player):
		return
	var turned := heading_of(player.vision_facing())
	var moved := absf(offset(turned, heading)) > 0.2
	heading = turned
	_marker_left -= delta
	if _marker_left <= 0.0:
		_marker_left = MARKER_INTERVAL
		refresh_markers()
		moved = true
	if moved:
		queue_redraw()


## Collects the markers: the tracked quests' objective places on this map not done yet, and the extracts
## you know.
func refresh_markers() -> void:
	markers.clear()
	if player == null or raid == null:
		return
	if raid.quest_raid:
		for id in QuestLog.tracked():
			var quest := QuestLog.find(id)
			if quest.is_empty():
				continue
			for i in quest.get("objectives", []).size():
				if raid.quest_raid.progress(quest, i) >= QuestLog.objective_count(quest, i):
					continue
				var place := raid.quest_raid.place_of(quest, i, get_tree())
				if not place.is_empty():
					_add("quest", place.position, UiTheme.AMBER, QuestLog.title(quest))
	for zone in raid.available_extracts():
		if not zone.found:
			continue  # A generated floor's extract you haven't seen yet.
		var state := zone.status_state(player)
		if state != "unknown":
			_add("extract", zone.global_position, ExtractZone.STATE_COLORS[state], zone.extract_name)
	for node in get_tree().get_nodes_in_group("compass_marks"):  # The stairs down, once found (FloorExit).
		var mark: Dictionary = node.compass_mark()
		if not mark.is_empty():
			_add(str(mark.kind), mark.at, mark.color, str(mark.name))


func _add(kind: String, at: Vector3, color: Color, label: String) -> void:
	var from := player.global_position
	markers.append({"kind": kind, "bearing": bearing(from, at), "color": color, "name": label,
		"distance": Vector2(at.x - from.x, at.z - from.z).length()})


func _draw() -> void:
	var font := UiTheme.DISPLAY_FONT
	var strip := Rect2(0.0, 0.0, size.x, STRIP_HEIGHT)
	draw_rect(strip, Color(UiTheme.PANEL, 0.72))
	draw_rect(strip, UiTheme.BORDER, false, 1.0)
	var first := ceili((heading - SPAN * 0.5) / 5.0) * 5
	for degrees in range(first, int(heading + SPAN * 0.5) + 1, 5):
		var x := x_of(degrees)
		if x < 2.0 or x > size.x - 2.0:
			continue
		var at := posmod(degrees, 360)
		var edge := 1.0 - absf(x - size.x * 0.5) / (size.x * 0.5) * 0.6  # Dimmer toward the ends.
		if at % 45 == 0:
			var letter: String = POINTS[at / 45]
			var color := UiTheme.AMBER if at == 0 else UiTheme.TEXT_BRIGHT
			var font_size := 22 if at % 90 == 0 else 17
			draw_string(font, Vector2(x - 30.0, 25.0), letter, HORIZONTAL_ALIGNMENT_CENTER, 60.0, font_size, Color(color, edge))
			draw_line(Vector2(x, STRIP_HEIGHT - 9.0), Vector2(x, STRIP_HEIGHT), Color(color, edge), 2.0)
		elif at % 15 == 0:
			draw_string(font, Vector2(x - 20.0, 22.0), str(at), HORIZONTAL_ALIGNMENT_CENTER, 40.0, 13, Color(UiTheme.TEXT_DIM, edge))
			draw_line(Vector2(x, STRIP_HEIGHT - 7.0), Vector2(x, STRIP_HEIGHT), Color(UiTheme.TEXT_DIM, edge), 1.0)
		else:
			draw_line(Vector2(x, STRIP_HEIGHT - 4.0), Vector2(x, STRIP_HEIGHT), Color(UiTheme.TEXT_DIM, edge * 0.7), 1.0)
	for marker: Dictionary in markers:
		_draw_marker(marker)
	# The caret over the centre and the heading under it.
	var middle := size.x * 0.5
	draw_colored_polygon(PackedVector2Array([Vector2(middle - 7.0, 0.0), Vector2(middle + 7.0, 0.0), Vector2(middle, 8.0)]), UiTheme.AMBER)
	var readout := Rect2(middle - 44.0, STRIP_HEIGHT + MARKER_BAND, 88.0, READOUT_HEIGHT - 2.0)
	draw_rect(readout, Color(UiTheme.PANEL, 0.8))
	draw_rect(readout, UiTheme.BORDER, false, 1.0)
	draw_string(font, readout.position + Vector2(0.0, 19.0), heading_text(), HORIZONTAL_ALIGNMENT_CENTER, readout.size.x, 18, UiTheme.TEXT_BRIGHT)


## A marker along the strip's bottom edge: a diamond (quest) or a square (extract), in its colour with a
## dark outline; behind you, an arrow at the nearer edge.
func _draw_marker(marker: Dictionary) -> void:
	var off := offset(float(marker.bearing), heading)
	var color: Color = marker.color
	var y := STRIP_HEIGHT + MARKER_BAND * 0.5
	if absf(off) > SPAN * 0.5:
		var side := signf(off)
		var x := size.x * 0.5 + side * (size.x * 0.5 - 6.0)
		var arrow := PackedVector2Array([Vector2(x + side * 6.0, y), Vector2(x - side * 4.0, y - 6.0), Vector2(x - side * 4.0, y + 6.0)])
		draw_colored_polygon(arrow, Color(color, 0.7))
		return
	var x := x_of(float(marker.bearing))
	var shape: PackedVector2Array
	if marker.kind == "quest":
		shape = PackedVector2Array([Vector2(x, y - 7.0), Vector2(x + 7.0, y), Vector2(x, y + 7.0), Vector2(x - 7.0, y)])
	elif marker.kind == "stairs":
		shape = PackedVector2Array([Vector2(x - 7.0, y - 5.5), Vector2(x + 7.0, y - 5.5), Vector2(x, y + 6.5)])
	else:
		shape = PackedVector2Array([Vector2(x - 5.5, y - 5.5), Vector2(x + 5.5, y - 5.5), Vector2(x + 5.5, y + 5.5), Vector2(x - 5.5, y + 5.5)])
	var outline := shape.duplicate()
	outline.append(shape[0])
	draw_colored_polygon(shape, color)
	draw_polyline(outline, UiTheme.OUTLINE, 1.5)
