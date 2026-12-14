class_name RelicPickup
extends Node3D
## A relic lying in a raid (DESIGN.md §6.10): a glowing charm (RelicLook.model()) that bobs and sways, leaning back to face the camera,
## where a loot room's center chest (DESIGN.md §5.6), a Challenge reward chest or a floor boss dropped it. F within relics.json
## pickup_radius takes it into a free slot of the Relic bar (Player.take_relic()); with the bar full a
## swap dialog opens (RelicSwapDialog: the raid pauses, focus stays in it): pick a slot, and the relic you
## take out lies here instead, so nothing is lost. Bots leave it alone (bots_skip).

## Taken into the bar, or swapped (`relic_id` is then the one left here).
signal taken(id: String)

@export var relic_id := ""

## How far the charm leans back to face the top-down camera (60° pitch), and how far it sways either way.
const FACE_TILT := 55.0
const SWAY := 30.0
## The charm's size on the ground (RelicLook.model() is shelf-sized).
const SCALE := 1.6

var _model: Node3D
var _time := 0.0


func _ready() -> void:
	add_to_group("interactables")
	set_meta("bots_skip", true)
	_build()


func _process(delta: float) -> void:
	_time += delta
	if _model:
		# Tilted back to face the 60° camera and swaying, never edge-on (a full turn read as a sliver).
		_model.position.y = 0.6 + sin(_time * 2.2) * 0.06
		_model.rotation = Vector3(deg_to_rad(-FACE_TILT), sin(_time * 1.4) * deg_to_rad(SWAY), 0.0)


func _build() -> void:
	if _model:
		_model.queue_free()
		_model = null
	if has_node("Glow"):
		var old := get_node("Glow")
		remove_child(old)
		old.queue_free()
	if relic_id == "" or not RelicTable.has(relic_id):
		return
	_model = RelicLook.model(relic_id)
	_model.scale = Vector3.ONE * SCALE
	add_child(_model)
	var light := OmniLight3D.new()
	light.name = "Glow"
	light.light_color = Palette.rarity_color(RelicTable.rarity_of(relic_id))
	light.light_energy = 0.8
	light.omni_range = 1.6
	light.position.y = 0.6
	add_child(light)  # On the pickup, not the swaying charm.


func interact_text() -> String:
	return "Pick up %s (relic)" % RelicTable.name_of(relic_id)


func interact_reach() -> float:
	return RelicTable.number("drops", "pickup_radius", 1.6)


func can_interact(_player: Player) -> bool:
	return relic_id != "" and visible


## The hover highlight (DESIGN.md §6.10): its synergy partners, for the Relic bar.
func synergy_needs() -> Array:
	return SynergyTable.partners_of_relic(relic_id) if relic_id != "" else []


## F: into a free slot, or the swap dialog when the bar is full.
func interact(player: Player) -> void:
	if relic_id == "" or player.is_dead:
		return
	var id := relic_id
	if player.take_relic(id):
		relic_id = ""
		taken.emit(id)
		queue_free()
		return
	RelicSwapDialog.open(player, self)


## Swaps this relic for the one in the bar's slot `index`: that one lies here now. False if it can't
## (RelicBar.can_swap()).
func swap_into(player: Player, index: int) -> bool:
	var id := relic_id
	var old := player.relics.swap(index, id)
	if old == "":
		return false
	relic_id = old
	player.action_blocked.emit("Swapped %s for %s" % [RelicTable.name_of(old), RelicTable.name_of(id)])
	taken.emit(id)
	_build()
	return true


## A relic pickup of `id` at `at` under `parent` (a chest's or a boss's drop).
static func drop(parent: Node, id: String, at: Vector3) -> RelicPickup:
	var pickup := RelicPickup.new()
	pickup.name = "Relic_" + id
	pickup.relic_id = id
	parent.add_child(pickup)
	pickup.global_position = at
	return pickup
