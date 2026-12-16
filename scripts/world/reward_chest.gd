class_name RewardChest
extends Node3D
## A room-clear reward's small chest (DESIGN.md §5.6, plan E22b): a Wooden or Iron chest (ChestLook, the
## loot rooms' tiers) on a gold ring at a cleared Combat room's centre, holding `items` (rolled as it
## dropped: RoomRewards.chest_items(), loose loot kept to its tier's rarities, each marked from_chest). F
## opens it: the lid swings up with its tier's sound and the items pop out round it as loose pickups, taken
## with F like any. Bots leave it alone.

signal opened

const REACH := 1.8
## Metres from its middle the items land, spread round it.
const SPREAD := 0.75

var tier_id := "wooden"
var items: Array[ItemInstance] = []
## "closed", "opening" or "open".
var state := "closed"
## The pickups its items became (they free themselves when taken).
var pickups: Array[LootPickup] = []

var _chest: Node3D


func _ready() -> void:
	add_to_group("interactables")
	add_to_group("room_rewards")
	set_meta("bots_skip", true)
	add_child(RewardPickup.ring(RewardPickup.RING_COLOR))
	_chest = ChestLook.build(tier_id)
	_chest.name = "Chest"
	add_child(_chest)


func interact_text() -> String:
	return "Open the %s" % LootRooms.tier_name(tier_id).to_lower()


func interact_reach() -> float:
	return REACH


func can_interact(_player: Player) -> bool:
	return state == "closed"


func interact(_player: Player) -> void:
	open()


## Opens it: the lid and the sound, then the items pop out round it.
func open() -> void:
	if state != "closed":
		return
	state = "opening"
	var how := ChestLook.opening(tier_id)
	ChestLook.play(self, ChestLook.tier_sound(tier_id))
	var tween := create_tween()
	var lid := _chest.get_node_or_null(ChestLook.LID) as Node3D
	if lid:
		tween.tween_property(lid, "rotation:x", -deg_to_rad(float(how.angle)), float(how.seconds)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	else:
		tween.tween_interval(float(how.seconds))
	tween.tween_callback(_pop)


func _pop() -> void:
	state = "open"
	var parent := get_parent()
	for i in items.size():
		var turn := TAU * float(i) / maxf(items.size(), 1) + 0.6
		var loose := LootPickup.new()
		loose.name = "%s_Item%d" % [name, i]
		loose.item = items[i]
		parent.add_child(loose)
		loose.global_position = global_position + Vector3(cos(turn), 0.0, sin(turn)) * SPREAD
		pickups.append(loose)
	opened.emit()
