class_name RewardPickup
extends Node3D
## A room-clear reward you take by walking over it (DESIGN.md §5.6, plan E22b): a health pickup (small or
## big, room_rewards.json health: its HP spread over your damaged parts, the worst first, as a medkit's pool
## goes, never past a part's max and never into a blacked one; it stays while you're unhurt) or roubles
## (paid at once, as a Lucky Coin pays). Floating over a gold ring and bobbing, with a light, so it stands
## out at the room's centre. Bots leave it alone.

signal collected(kind: String, amount: float)

const RADIUS := 1.0
const RING_COLOR := Color(1.0, 0.82, 0.3)
const HEALTH_COLOR := Color(0.92, 0.2, 0.22)
const COIN_COLOR := Color(1.0, 0.78, 0.25)

## "health_small", "health_big" or "roubles", and its HP or roubles.
var kind := "health_small"
var amount := 40.0
var used := false

var _body: Node3D
var _time := 0.0
var _unhurt_said := false


func _ready() -> void:
	add_to_group("room_rewards")
	set_meta("bots_skip", true)
	add_child(ring(RING_COLOR))
	_body = Node3D.new()
	_body.name = "Body"
	add_child(_body)
	if kind == "roubles":
		for i in 3:
			var coin := MeshInstance3D.new()
			var disc := CylinderMesh.new()
			disc.top_radius = 0.16
			disc.bottom_radius = 0.16
			disc.height = 0.05
			coin.mesh = disc
			coin.material_override = _shiny(COIN_COLOR)
			coin.position = Vector3(0.02 * i, 0.06 * i, -0.01 * i)
			_body.add_child(coin)
	else:
		var big := kind == "health_big"
		var side := 0.34 if big else 0.24
		var box := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3(side, side * 0.55, side)
		box.mesh = mesh
		box.material_override = _shiny(Color(0.95, 0.95, 0.92))
		_body.add_child(box)
		for across: Vector3 in [Vector3(side * 0.62, 0.02, side * 0.2), Vector3(side * 0.2, 0.02, side * 0.62)]:
			var bar := MeshInstance3D.new()
			var bar_mesh := BoxMesh.new()
			bar_mesh.size = across
			bar.mesh = bar_mesh
			bar.material_override = _shiny(HEALTH_COLOR)
			bar.position.y = side * 0.28
			_body.add_child(bar)
	var light := OmniLight3D.new()
	light.light_color = COIN_COLOR if kind == "roubles" else HEALTH_COLOR
	light.light_energy = 0.8
	light.omni_range = 2.2
	light.position.y = 0.6
	add_child(light)


## A flat glowing ring on the floor (a reward's spot).
static func ring(tint: Color) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	mesh.name = "RewardRing"
	var torus := TorusMesh.new()
	torus.inner_radius = 0.5
	torus.outer_radius = 0.6
	mesh.mesh = torus
	mesh.scale = Vector3(1.0, 0.2, 1.0)
	mesh.position.y = 0.03
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = tint
	mesh.material_override = material
	return mesh


func _physics_process(delta: float) -> void:
	_time += delta
	if _body:
		_body.position.y = 0.45 + sin(_time * 2.4) * 0.07
		_body.rotation.y = _time * 1.6
	if used:
		return
	var player := get_tree().get_first_node_in_group("player") as Player
	if player and not player.is_dead:
		var offset := player.global_position - global_position
		if Vector2(offset.x, offset.z).length() <= RADIUS and absf(offset.y) < 1.5:
			collect(player)


## Gives it to `player`: the HP spread, or the roubles. Returns what it gave (0: you're unhurt, and it stays).
func collect(player: Player) -> float:
	if used or player == null or player.is_dead:
		return 0.0
	var given := 0.0
	if kind == "roubles":
		given = amount
		GameState.roubles += roundi(amount)
		Stats.earned(roundi(amount))
		player.action_blocked.emit("+%s" % UiFormat.money(roundi(amount)))
	else:
		given = spread_heal(player.health, amount)
		if given <= 0.0:
			if not _unhurt_said:
				_unhurt_said = true
				player.action_blocked.emit("You're unhurt: the health pickup stays for later")
			return 0.0
		player.action_blocked.emit("+%d HP" % ceili(given))
	used = true
	collected.emit(kind, given)
	queue_free()
	return given


## Spreads `hp` over `health`'s damaged parts as a medkit's pool goes: the part with the least of its max
## left first, each up to its max, never a blacked one. Returns the HP healed.
static func spread_heal(health: BodyHealth, hp: float) -> float:
	var left := hp
	var healed := 0.0
	while left > 0.01:
		var worst := -1
		for part in BodyHealth.Part.size():
			if health.is_damaged(part) and not health.is_blacked(part) and (worst < 0 or health.fraction(part) < health.fraction(worst)):
				worst = part
		if worst < 0:
			break
		var gave := health.heal(worst, left)
		if gave <= 0.0:
			break
		healed += gave
		left -= gave
	return healed


static func _shiny(tint: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = tint
	material.emission_enabled = true
	material.emission = tint * 0.35
	material.roughness = 0.4
	return material
