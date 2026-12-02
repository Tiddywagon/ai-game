class_name FloorExit
extends Node3D
## The way down from a generated floor (DESIGN.md §5.3): stairs or an elevator in the boss room, sealed
## (a grey shutter over it; F says why) until the floor's boss and every one of its guards are dead.
## Then the seal lifts, `opened` fires and the boss room's extract wakes beside it (ExtractZone.wake()):
## extract, or go deeper. Open, F asks to go down (descend_requested: the run flow shows the "Descend to
## Floor N?" prompt and takes you down; a debug floor goes straight down). On the bottom floor there are
## no stairs (`has_stairs` off): it only wakes the extract. `required_item` is what going down needs
## (floors.json entry_item: Lab Zero's keycard below floor 10). Solid, so nobody walks into the shaft.
## On the compass and the floor map once you've seen its room (`found`).

signal opened
signal descend_requested(player: Player)

const SEAL_COLOR := Color(0.55, 0.57, 0.6)
const OPEN_COLOR := Color(0.35, 1.0, 0.45)
const SIZE := Vector3(3.0, 1.1, 3.0)
## Seconds between checks whether the boss and guards are dead.
const CHECK := 0.25

@export_enum("stairs", "elevator") var kind := "stairs"
@export var has_stairs := true
## The floor it leads down to.
@export var next_floor := 2
@export var required_item := ""

## The boss room's boss and guards (null: nobody to kill), and the extract it wakes.
var boss_spawn: BossSpawn
var extract: ExtractZone
var is_open := false
## Seen its room: on the compass and the floor map, and its sign drawn (not before, through the fog).
var found := false:
	set(value):
		found = value
		if _sign:
			_sign.visible = found

var _check := 0.0
var _seal: Node3D
var _sign: Label3D


func _ready() -> void:
	add_to_group("floor_exits")
	add_to_group("compass_marks")
	if has_stairs:
		add_to_group("interactables")
		_build()


func _physics_process(delta: float) -> void:
	if is_open:
		return
	_check -= delta
	if _check > 0.0:
		return
	_check = CHECK
	if boss_defeated():
		open()


## True once the boss room's boss and guards are all dead (or none came).
func boss_defeated() -> bool:
	if boss_spawn == null or not is_instance_valid(boss_spawn):
		return true
	var squad: Array = boss_spawn.guards.duplicate()
	if boss_spawn.boss:
		squad.append(boss_spawn.boss)
	return squad.all(func(bot: Bot) -> bool: return not is_instance_valid(bot) or bot.is_dead)


## Lifts the seal and wakes the boss room's extract.
func open() -> void:
	if is_open:
		return
	is_open = true
	if _seal:
		_seal.visible = false
	if _sign:
		_sign.modulate = OPEN_COLOR
		_sign.text = _title().to_upper()
	if extract:
		extract.wake()
	opened.emit()


func interact_reach() -> float:
	return 2.6


func can_interact(player: Player) -> bool:
	return has_stairs and not player.is_dead


func interact_text() -> String:
	if not is_open:
		return "Sealed: kill the boss and its guards"
	var text := "%s to floor %d" % ["Take the elevator down" if kind == "elevator" else "Go down the stairs", next_floor]
	return text + ("  (takes a %s)" % ExtractTable.item_name(required_item) if required_item != "" else "")


func interact(player: Player) -> void:
	if not is_open:
		player.action_blocked.emit(interact_text())
		return
	descend_requested.emit(player)


## The compass marker ({} until found): a triangle, green once open.
func compass_mark() -> Dictionary:
	if not found or not has_stairs:
		return {}
	return {"kind": "stairs", "at": global_position, "color": OPEN_COLOR if is_open else SEAL_COLOR, "name": _title()}


func _title() -> String:
	return "Elevator down" if kind == "elevator" else "Stairs down"


## A railed stairwell (or an elevator car's frame) going down, and the seal over it.
func _build() -> void:
	var body := StaticBody3D.new()
	body.name = "Body"
	body.collision_layer = Actor.WORLD_MASK
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = SIZE
	shape.shape = box
	shape.position.y = SIZE.y / 2.0
	body.add_child(shape)
	add_child(body)
	var dark := Color(0.06, 0.06, 0.07)
	var rail := Color(0.85, 0.72, 0.2) if kind == "stairs" else Color(0.6, 0.64, 0.7)
	_part(Vector3(0, 0.02, 0), Vector3(SIZE.x - 0.2, 0.04, SIZE.z - 0.2), dark)  # The shaft.
	if kind == "stairs":
		for i in 5:  # Steps going down into the dark.
			_part(Vector3(0, 0.05, -SIZE.z / 2.0 + 0.4 + i * 0.5), Vector3(SIZE.x - 0.6, 0.04, 0.3), Color(0.5, 0.5, 0.5).darkened(0.15 * i))
	else:
		_part(Vector3(0, 0.05, 0), Vector3(SIZE.x - 0.7, 0.04, SIZE.z - 0.7), Color(0.32, 0.34, 0.38))  # The car's floor.
	for side in [-1.0, 1.0]:
		_part(Vector3(side * SIZE.x / 2.0, SIZE.y / 2.0, 0), Vector3(0.12, SIZE.y, SIZE.z), rail)
	_part(Vector3(0, SIZE.y / 2.0, -SIZE.z / 2.0), Vector3(SIZE.x, SIZE.y, 0.12), rail)
	_seal = Node3D.new()
	_seal.name = "Seal"
	add_child(_seal)
	var seal_mesh := _part(Vector3(0, SIZE.y + 0.02, 0), Vector3(SIZE.x, 0.06, SIZE.z), SEAL_COLOR)
	seal_mesh.reparent(_seal)
	for i in 4:
		var bar := _part(Vector3(-SIZE.x / 2.0 + 0.4 + i * 0.73, SIZE.y + 0.07, 0), Vector3(0.12, 0.05, SIZE.z), SEAL_COLOR.darkened(0.4))
		bar.reparent(_seal)
	_sign = Label3D.new()
	_sign.text = "SEALED"
	_sign.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_sign.no_depth_test = true
	_sign.font_size = 44
	_sign.pixel_size = 0.01
	_sign.outline_size = 10
	_sign.modulate = SEAL_COLOR
	_sign.position = Vector3(0, SIZE.y + 1.4, 0)
	_sign.visible = found
	add_child(_sign)


func _part(at: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.8
	mesh.material_override = material
	mesh.position = at
	add_child(mesh)
	return mesh
