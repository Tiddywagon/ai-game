class_name SpecialAmmoPickup
extends Node3D
## An ammo canister for special weapons (DESIGN.md §6.9): special weapons have no caliber, each runs on
## its own ammo pool, and these refill them. Walk over one (within special_weapons.json pickups radius)
## and every special weapon you carry (in a weapon slot, your pockets, rig or backpack; never what's in
## the secure container) gets back pickups refill of its full pool, up to full (SpecialWeapons.refill()).
## It's used up only if it refilled something: carry none, or all full, and it stays for later.
## Generated floors place them (FloorBuilder): by room type, with special_weapons.json pickups rooms'
## chance (a supply room always has one, a combat room now and then), at one of the room's enemy
## markers. A small glowing canister, turning.

signal collected(rounds: int)

## How much of each pool it gives back (special_weapons.json pickups refill), and how close you walk.
var share := 0.5
var radius := 1.3
var used := false

var _body: Node3D
var _spin := 0.0


func _ready() -> void:
	add_to_group("special_ammo")
	var pickups := PmcAi.dict(EffectModules.data().get("pickups"))
	share = PmcAi.number(pickups, "refill", share)
	radius = PmcAi.number(pickups, "radius", radius)
	_body = Node3D.new()
	_body.name = "Canister"
	add_child(_body)
	var can := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.13
	mesh.bottom_radius = 0.13
	mesh.height = 0.34
	can.mesh = mesh
	can.position.y = 0.2
	var shell := StandardMaterial3D.new()
	shell.albedo_color = Color(0.16, 0.18, 0.22)
	shell.metallic = 0.4
	can.material_override = shell
	_body.add_child(can)
	var band := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.13
	torus.outer_radius = 0.17
	band.mesh = torus
	band.position.y = 0.2
	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color(0.55, 1.0, 0.95)
	glow.emission_enabled = true
	glow.emission = Color(0.55, 1.0, 0.95)
	glow.emission_energy_multiplier = 1.6
	band.material_override = glow
	_body.add_child(band)


## The roll of each special weapon `player` carries: refilled by `share` of its pool. Returns the rounds
## added (0: nothing to refill, and it stays).
func collect(player: Player) -> int:
	if used or player == null or player.inventory == null:
		return 0
	var added := 0
	for item in SpecialWeapons.carried(player.inventory):
		added += SpecialWeapons.refill(item, share, player.relic_stat("ammo"))  # Relics: a bigger pool.
	if added <= 0:
		return 0
	used = true
	player.refresh_weapon()
	player.action_blocked.emit("Special ammo +%d" % added)
	collected.emit(added)
	queue_free()
	return added


func _physics_process(delta: float) -> void:
	_spin += delta * 2.0
	if _body:
		_body.rotation.y = _spin
		_body.position.y = 0.04 * sin(_spin * 1.5)
	if used:
		return
	var player := get_tree().get_first_node_in_group("player") as Player
	if player and not player.is_dead:
		var offset := player.global_position - global_position
		if Vector2(offset.x, offset.z).length() <= radius and absf(offset.y) < 1.5:
			collect(player)
