@tool
class_name Door
extends Node3D
## A door in a doorway (DESIGN.md §5): F opens or closes it, swinging the panel 90° on its hinge.
## Closed, it blocks movement, sight and bullets (wood ones can be shot through, metal ones can't).
## A locked door needs its key (`key_id`) on you: F unlocks it, using one of the key's uses (the key is
## gone when they run out), and it stays unlocked for the raid. The AI opens unlocked doors it walks
## up to, and never paths through locked ones (RaidLevel bakes them shut). A door can instead be shut
## until the map's power comes on (`needs_power`: a blast door) or until a Lever is pulled (`lever_id`:
## a bunker's shutter); then it unlocks and swings open by itself (DESIGN.md §5.2). The node's origin is the
## middle of the doorway at floor level; the panel lies along local X, opening toward local -Z (or +Z
## with `opens_back`). An open panel blocks sight, bullets and you, but not the AI (let_through()): the
## navmesh is baked with the doorway clear, so a bot walking past the hinge side would run into it.
## A room can hold a door shut for a while (hold(): a generated floor's Combat room slams it as you walk
## in and holds it until its enemies are dead, DESIGN.md §5.2): it closes, nobody opens it and F says why, until release(). A locked door
## with `show_key` shows the key it needs over the doorway when you come near.

const SWING_TIME := 0.35
## AI within this distance of a closed, unlocked door opens it.
const AI_OPEN_DISTANCE := 1.4
const LOCKED_COLOR := Color(0.75, 0.2, 0.15)
const POWER_COLOR := Color(0.95, 0.65, 0.15)
const LEVER_COLOR := Color(0.35, 0.55, 0.85)
## Seconds between checks whether the power or lever has opened a shut door.
const MECHANISM_CHECK := 0.25
## Metres from the doorway within which a locked door's key label shows.
const KEY_LABEL_RANGE := 5.0
## The key label (DESIGN.md §13.9): its font size and outline in the canvas's pixels (1920 x 1080), how high
## over the doorway it hangs (metres), and the gap it keeps from the screen's edges and the HUD's panels.
const KEY_LABEL_FONT := 22
const KEY_LABEL_OUTLINE := 6
const KEY_LABEL_RISE := 0.5
const KEY_LABEL_GAP := 8.0

@export var width := 1.2:
	set(value):
		width = value
		_build()
@export var height := 2.2:
	set(value):
		height = value
		_build()
@export_enum("Wood", "Concrete", "Metal") var cover_material := 0:
	set(value):
		cover_material = value
		_build()
@export var opens_back := false
@export var locked := false:
	set(value):
		locked = value
		_build()
## The key that unlocks it (an item id), if locked.
@export var key_id := ""
## Locked (no key) until the map's power is on, or until the lever with this id is pulled.
@export var needs_power := false
@export var lever_id := ""
## For the map and prompts: "Office door".
@export var door_name := "Door"
## Shows the key it needs over the doorway while it's locked and you're within KEY_LABEL_RANGE.
@export var show_key := false

## Why a room holds it shut ("" while it doesn't): hold(), release().
var held_reason := ""

var is_open := false
## The player who last looked at it, for the prompt (set by can_interact()).
var _viewer: Player
var _mechanism_timer := 0.0

var _pivot: Node3D
var _panel: StaticBody3D
var _tween: Tween
## The key label: on the screen's own canvas (under the HUD), over the doorway but kept on screen and off
## the HUD's fixed panels (_place_key_label()).
var _key_label: Label

const THICKNESS := 0.1


func _enter_tree() -> void:
	if not Engine.is_editor_hint():
		add_to_group("doors")


func _ready() -> void:
	_build()
	if Engine.is_editor_hint():
		return
	add_to_group("interactables")


func _process(_delta: float) -> void:
	if _key_label and _key_label.visible:
		_place_key_label()


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	if _key_label:
		var player := get_tree().get_first_node_in_group("player") as Node3D
		_key_label.visible = locked and player != null and _flat_distance(player.global_position) < KEY_LABEL_RANGE
	if held_reason != "":
		return
	if locked and is_mechanical():
		_mechanism_timer -= delta
		if _mechanism_timer <= 0.0:
			_mechanism_timer = MECHANISM_CHECK
			if mechanism_ready():
				locked = false
				set_open(true)
		return
	if is_open or locked:
		return
	for bot in get_tree().get_nodes_in_group("bots"):
		if bot is Bot and not bot.is_dead and bot.ai_enabled and _flat_distance(bot.global_position) < AI_OPEN_DISTANCE:
			set_open(true)
			return


## Opens or closes the door (swinging; sight and movement follow the panel). The AI walks through it
## from the moment it starts to open until it starts to close (let_through()).
## `seconds`: how long the swing takes (a Combat room's slam is quicker: hold()).
func set_open(open: bool, seconds := SWING_TIME) -> void:
	if open == is_open:
		return
	is_open = open
	if _tween:
		_tween.kill()
	_tween = create_tween()
	var angle := (90.0 if not opens_back else -90.0) if open else 0.0
	_tween.tween_property(_pivot, "rotation_degrees:y", angle, seconds).set_trans(Tween.TRANS_BACK if seconds < SWING_TIME else Tween.TRANS_LINEAR)
	for bot in get_tree().get_nodes_in_group("bots"):
		let_through(bot)


## Lets `body` (a bot) walk through the panel while the door is open, or makes it block it again once
## it's shut. Only the AI: you still bump into an open door, and it still blocks sight and bullets. Bot
## calls it for every door when it joins the raid; the door for every bot when it opens or closes.
func let_through(body: PhysicsBody3D) -> void:
	if _panel == null or body == null:
		return
	if is_open:
		body.add_collision_exception_with(_panel)
	else:
		body.remove_collision_exception_with(_panel)


# --- Interaction ---------------------------------------------------------------------------------

func interact_reach() -> float:
	return maxf(2.0, width)


func can_interact(player: Player) -> bool:
	_viewer = player
	return not player.is_dead


## True for a door the power or a lever opens (rather than a key).
func is_mechanical() -> bool:
	return needs_power or lever_id != ""


## True once what opens a mechanical door has happened: the power is on, or its lever is pulled.
func mechanism_ready() -> bool:
	if needs_power:
		var raid := get_tree().get_first_node_in_group("raid_controller") as RaidController
		return raid != null and raid.power_state() == "on"
	return lever_id != "" and Lever.is_pulled(get_tree(), lever_id)


func interact_text() -> String:
	if held_reason != "":
		return held_reason
	if locked and needs_power:
		return "Shut: the %s has no power" % door_name.to_lower()
	if locked and lever_id != "":
		return "Shut: the %s opens with a lever" % door_name.to_lower()
	if locked:
		var key := key_name()
		return "Unlock with the %s" % key if _held_key(_viewer) else "Locked: needs the %s" % key
	return ("Close the " if is_open else "Open the ") + door_name.to_lower()


func interact(player: Player) -> void:
	if held_reason != "":
		player.action_blocked.emit(held_reason)
		return
	if not locked:
		set_open(not is_open)
		return
	if is_mechanical():
		player.action_blocked.emit(interact_text())
		return
	var key := _held_key(player)
	if key == null:
		player.action_blocked.emit("Locked: needs the %s" % key_name())
		return
	var left := Keys.use(key, player.inventory)
	locked = false
	set_open(true)
	player.action_blocked.emit("Unlocked: %s" % ("the %s is used up" % key.data.display_name if left <= 0 else "%d use%s left on the key" % [left, "" if left == 1 else "s"]))


func key_name() -> String:
	var data := ItemDB.get_item(key_id) if ItemDB.has_item(key_id) else null
	return data.display_name if data else "key"


func _held_key(player: Player) -> ItemInstance:
	if player == null or player.inventory == null or key_id == "":
		return null
	for item in player.inventory.all_items():
		if item.data.id == key_id:
			return item
	return null


## Shuts the door and keeps it shut (nobody can open it; F shows `reason`) until release(). `seconds`: how
## fast it swings shut (a Combat room slams its doors: DESIGN.md §5.2).
func hold(reason: String, seconds := SWING_TIME) -> void:
	held_reason = reason
	set_open(false, seconds)


## Lets go of a held door, swinging it open if `open`.
func release(open := true) -> void:
	held_reason = ""
	if open:
		set_open(true)


## A box the AI's navigation is baked against while the door is locked (RaidLevel frees it after).
func nav_blocker() -> StaticBody3D:
	var body := StaticBody3D.new()
	body.add_to_group("nav_bake_only")
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(width + 0.2, height, 0.6)
	shape.shape = box
	body.add_child(shape)
	body.transform = global_transform.translated_local(Vector3(0, height / 2.0, 0))
	return body


# --- Look ----------------------------------------------------------------------------------------

func _build() -> void:
	if not is_inside_tree():
		return
	if _pivot:
		_pivot.free()
	_pivot = Node3D.new()
	_pivot.position = Vector3(-width / 2.0, 0, 0)
	add_child(_pivot)
	_panel = StaticBody3D.new()
	_panel.position = Vector3(width / 2.0, height / 2.0, 0)
	_panel.collision_layer = 1 | 8  # World and vision.
	_panel.collision_mask = 0
	_panel.set_meta("cover_material", cover_material)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(width, height, THICKNESS)
	shape.shape = box
	_panel.add_child(shape)
	var mesh := MeshInstance3D.new()
	var box_mesh := BoxMesh.new()
	box_mesh.size = box.size
	mesh.mesh = box_mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = [Color(0.55, 0.4, 0.25), Color(0.7, 0.7, 0.66), Color(0.4, 0.45, 0.5)][cover_material]
	material.roughness = 0.8
	mesh.material_override = material
	var tall := not Engine.is_editor_hint() and height > CameraConfig.number("cutaway", "tall_from", 1.35)
	if tall:
		mesh.material_override = Cutaway.material_for(material)  # Cut away round the player (DESIGN.md §13.6).
	_panel.add_child(mesh)
	if locked:
		var plate := MeshInstance3D.new()  # A red lock plate by the handle.
		var plate_mesh := BoxMesh.new()
		plate_mesh.size = Vector3(0.14, 0.22, THICKNESS + 0.04)
		plate.mesh = plate_mesh
		plate.position = Vector3(width / 2.0 - 0.18, 0.0, 0)
		var red := StandardMaterial3D.new()
		var plate_color := POWER_COLOR if needs_power else LEVER_COLOR if lever_id != "" else LOCKED_COLOR
		red.albedo_color = plate_color
		red.emission_enabled = true
		red.emission = plate_color * 0.5
		plate.material_override = Cutaway.material_for(red) if tall else red
		_panel.add_child(plate)
	if _key_label:
		_key_label.free()
		_key_label = null
	if locked and show_key and key_id != "" and not is_mechanical() and not Engine.is_editor_hint():
		_key_label = Label.new()
		_key_label.name = "KeyLabel"
		_key_label.text = "NEEDS: %s" % key_name().to_upper()
		_key_label.add_theme_font_size_override("font_size", KEY_LABEL_FONT)
		_key_label.add_theme_constant_override("outline_size", KEY_LABEL_OUTLINE)
		_key_label.add_theme_color_override("font_color", LOCKED_COLOR.lightened(0.35))
		_key_label.add_theme_color_override("font_outline_color", Color(0.05, 0.03, 0.03))
		_key_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_key_label.visible = false
		add_child(_key_label)  # A Control under a 3D node draws on the viewport's canvas, below the HUD's layer.
		_key_label.reset_size()
	_pivot.add_child(_panel)


## The key label over the doorway as the camera shows it, moved the least it takes to sit KEY_LABEL_GAP
## inside the screen and clear of the HUD's fixed panels (Hud.panel_rects(); DESIGN.md §13.9).
func _place_key_label() -> void:
	var camera := get_viewport().get_camera_3d()
	var over := global_position + Vector3.UP * (height + KEY_LABEL_RISE)
	if camera == null or camera.is_position_behind(over):
		_key_label.visible = false
		return
	var size := _key_label.size
	var at := camera.unproject_position(over) - Vector2(size.x / 2.0, size.y)
	var hud := get_tree().get_first_node_in_group("hud")
	var panels: Array[Rect2] = hud.panel_rects() if hud and hud.has_method("panel_rects") else []
	_key_label.position = clear_spot(Rect2(at, size), get_viewport().get_visible_rect().grow(-KEY_LABEL_GAP), panels, KEY_LABEL_GAP)


## Where `rect` goes (its top left) moved the least to be inside `screen` and `gap` clear of each of
## `panels`: tried as it is, then each panel's four sides off it, the nearest that fits.
static func clear_spot(rect: Rect2, screen: Rect2, panels: Array[Rect2], gap: float) -> Vector2:
	var inside := func(spot: Vector2) -> Vector2:
		return Vector2(clampf(spot.x, screen.position.x, maxf(screen.position.x, screen.end.x - rect.size.x)),
			clampf(spot.y, screen.position.y, maxf(screen.position.y, screen.end.y - rect.size.y)))
	var tries: Array[Vector2] = [inside.call(rect.position)]
	for panel in panels:
		var grown := panel.grow(gap)
		tries.append_array([Vector2(rect.position.x, grown.position.y - rect.size.y), Vector2(rect.position.x, grown.end.y),
			Vector2(grown.position.x - rect.size.x, rect.position.y), Vector2(grown.end.x, rect.position.y)].map(inside))
	var best: Vector2 = tries[0]
	var best_move := INF
	for spot: Vector2 in tries:
		var placed := Rect2(spot, rect.size)
		if panels.any(func(panel: Rect2) -> bool: return panel.grow(gap - 0.5).intersects(placed)):
			continue
		if spot.distance_to(rect.position) < best_move:
			best_move = spot.distance_to(rect.position)
			best = spot
	return best


func _flat_distance(at: Vector3) -> float:
	return Vector2(at.x - global_position.x, at.z - global_position.z).length()
