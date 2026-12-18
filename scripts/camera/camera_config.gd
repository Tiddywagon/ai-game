class_name CameraConfig
extends RefCounted
## data/config/camera.json (DESIGN.md §13.6): how the camera keeps what matters in view with no fog of
## war. The cutaway round the player (Cutaway), the silhouettes of actors behind walls (Silhouette), how
## projectiles show behind walls (Projectiles), the Secret room's cover (SecretCover), what counts as on
## screen (on_screen(): sound markers, subtitles, finding exits), how far a vision range stim pulls the
## camera out (Player), the frame budget and the camera on a generated floor (rooms: its lean toward your
## aim and how it keeps the view in your room, FloorLevel.clamp_view()). Read once;
## problems() runs when the items load (ItemDB).

const PATH := "res://data/config/camera.json"
const SILHOUETTE_KINDS: Array[String] = ["player", "hostile", "boss", "neutral"]

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_data = parsed if parsed is Dictionary else {}
	return _data


## A number from `section` (`fallback` if it's missing).
static func number(section: String, key: String, fallback: float) -> float:
	var entry: Variant = data().get(section, {})
	return float(entry.get(key, fallback)) if entry is Dictionary else fallback


## The silhouette colour of `kind` (player, hostile, boss, neutral).
static func silhouette_color(kind: String) -> Color:
	var colors: Variant = data().get("silhouettes", {}).get("colors", {})
	var rgb: Variant = colors.get(kind) if colors is Dictionary else null
	if not rgb is Array or (rgb as Array).size() < 3:
		return Color(1.0, 0.24, 0.46)
	return Color(float(rgb[0]), float(rgb[1]), float(rgb[2]))


## True if `point` is on the screen of `node`'s viewport: in front of its camera and inside the view,
## inset by screen.inset of its size at each edge (a point right at the edge counts as off screen).
## False without a camera.
static func on_screen(node: Node, point: Vector3) -> bool:
	if node == null or not node.is_inside_tree():
		return false
	var viewport := node.get_viewport()
	var camera := viewport.get_camera_3d() if viewport else null
	if camera == null or camera.is_position_behind(point):
		return false
	var rect := viewport.get_visible_rect()
	var at := camera.unproject_position(point) - rect.position
	var inset := rect.size * number("screen", "inset", 0.02)
	return at.x >= inset.x and at.y >= inset.y and at.x <= rect.size.x - inset.x and at.y <= rect.size.y - inset.y


static func problems() -> Array[String]:
	return problems_of(data())


static func problems_of(table: Dictionary) -> Array[String]:
	var found: Array[String] = []
	var cut: Variant = table.get("cutaway", {})
	if not cut is Dictionary:
		found.append("camera.json: no cutaway")
		cut = {}
	for key in ["radius", "soft_edge", "focus_height", "depth_ramp", "tall_from"]:
		if float(cut.get(key, 0.0)) <= 0.0:
			found.append("camera.json: cutaway %s must be above 0" % key)
	if float(cut.get("soft_edge", 0.0)) >= float(cut.get("radius", 0.0)):
		found.append("camera.json: cutaway soft_edge must be less than its radius")
	if float(cut.get("radius", 0.0)) - float(cut.get("soft_edge", 0.0)) < 0.9:
		found.append("camera.json: the cutaway must cut fully at least 0.9 m round the player (radius - soft_edge): a standing body reaches that far on screen")
	if float(cut.get("stub_height", -1.0)) < 0.0 or float(cut.get("stub_height", 0.0)) > 0.6:
		found.append("camera.json: cutaway stub_height must be 0 to 0.6 m, or a wall's stub hides the feet of someone against it")
	if float(cut.get("depth_start", -1.0)) < 0.0:
		found.append("camera.json: cutaway depth_start can't be below 0")
	if float(cut.get("depth_start", 0.0)) + float(cut.get("depth_ramp", 0.0)) > 0.35:
		found.append("camera.json: cutaway depth_start + depth_ramp must be 0.35 m or less (the body's radius: whatever hides a player standing against it is at least that far toward the camera)")
	var looks: Variant = table.get("silhouettes", {})
	if not looks is Dictionary:
		found.append("camera.json: no silhouettes")
		looks = {}
	var colors: Variant = looks.get("colors", {})
	for kind in SILHOUETTE_KINDS:
		if not colors is Dictionary or not colors.get(kind) is Array or (colors[kind] as Array).size() < 3:
			found.append("camera.json: silhouette colour %s needs [r, g, b]" % kind)
	for key in ["fill", "rim"]:
		if float(looks.get(key, 0.0)) <= 0.0 or float(looks.get(key, 0.0)) > 1.0:
			found.append("camera.json: silhouettes %s must be above 0, at most 1" % key)
	if float(looks.get("margin", 0.0)) <= 0.0 or float(looks.get("self_radius", 0.0)) < 0.45:
		found.append("camera.json: silhouettes need a margin above 0 and a self_radius of 0.45 m or more (the body's 0.35 and its gear)")
	if float(looks.get("scale", 0.0)) < 1.0:
		found.append("camera.json: silhouettes scale can't be below 1 (it's drawn just over the body)")
	var shots: Variant = table.get("projectiles", {})
	var behind := float(shots.get("behind", 0.0)) if shots is Dictionary else 0.0
	if behind <= 0.0 or behind > 1.0:
		found.append("camera.json: projectiles behind must be above 0, at most 1: a projectile is never hidden")
	var cover: Variant = table.get("secret_cover", {})
	if not cover is Dictionary or float(cover.get("height", 0.0)) < 2.0 or float(cover.get("fade_seconds", -1.0)) < 0.0:
		found.append("camera.json: secret_cover needs a height of 2 m or more (over what's in the room) and fade_seconds")
	var inset := float(table.get("screen", {}).get("inset", -1.0)) if table.get("screen") is Dictionary else -1.0
	if inset < 0.0 or inset >= 0.25:
		found.append("camera.json: screen inset must be 0 to 0.25")
	var stims := float(table.get("stims", {}).get("vision_range_zoom", -1.0)) if table.get("stims") is Dictionary else -1.0
	if stims < 0.0 or stims > 2.0:
		found.append("camera.json: stims vision_range_zoom must be 0 to 2")
	if not table.get("budget") is Dictionary or float(table.budget.get("update_ratio", 0.0)) < 1.0:
		found.append("camera.json: budget needs update_ratio of 1 or more (a multiple of the reference timed alongside)")
	var rooms: Variant = table.get("rooms", {})
	if not rooms is Dictionary:
		found.append("camera.json: no rooms")
		rooms = {}
	if float(rooms.get("lean_share", -1.0)) < 0.0 or float(rooms.get("lean_share", 0.0)) > 0.5:
		found.append("camera.json: rooms lean_share must be 0 to 0.5 (more and you lose sight of yourself)")
	if float(rooms.get("lean_cap", -1.0)) < 0.0 or float(rooms.get("lean_cap", 0.0)) > 6.0:
		found.append("camera.json: rooms lean_cap must be 0 to 6 m")
	if float(rooms.get("past_walls", -1.0)) < 0.5 or float(rooms.get("past_walls", 0.0)) > 4.0:
		found.append("camera.json: rooms past_walls must be 0.5 to 4 m (a room's walls stay in view)")
	if float(rooms.get("keep_on_screen", 0.0)) < 0.4 or float(rooms.get("keep_on_screen", 0.0)) > 0.9:
		found.append("camera.json: rooms keep_on_screen must be 0.4 to 0.9 (you're never at the screen's edge)")
	return found
