class_name WanderingTraderStand
extends Node3D
## The Wandering Trader standing at a trader room's Trader marker (DESIGN.md §5.3): a figure in the
## theme's accent colour under a "WANDERING TRADER" sign. F nearby opens his trade panel
## (WanderingTraderPanel: buy, sell, barter, the raid paused while it's open). His goods and barters
## (WanderingTrader) are rolled when the floor is built, seeded by the run, the floor and his room.

const REACH := 2.2

var trader: WanderingTrader
var color := Color(0.8, 0.6, 0.3)


func _ready() -> void:
	add_to_group("interactables")
	var figure := MeshInstance3D.new()
	figure.name = "Figure"
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.35
	capsule.height = 1.7
	figure.mesh = capsule
	figure.position.y = 0.85
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	figure.material_override = material
	add_child(figure)
	var pack := MeshInstance3D.new()  # A trader's pack on his back.
	var box := BoxMesh.new()
	box.size = Vector3(0.55, 0.7, 0.3)
	pack.mesh = box
	pack.position = Vector3(0, 1.05, 0.38)
	var pack_material := StandardMaterial3D.new()
	pack_material.albedo_color = Color(0.36, 0.27, 0.16)
	pack.material_override = pack_material
	add_child(pack)
	var sign := Label3D.new()
	sign.name = "Sign"
	sign.text = WanderingTrader.display_name().to_upper()
	sign.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sign.font_size = 36
	sign.pixel_size = 0.01
	sign.outline_size = 8
	sign.position.y = 2.3
	sign.visible = false  # Until his room is seen (FloorRoom.reveal()): never through the fog of war.
	add_child(sign)


func interact_reach() -> float:
	return REACH


func interact_text() -> String:
	return "Trade with the %s" % WanderingTrader.display_name().to_lower()


func can_interact(_player: Player) -> bool:
	return trader != null


func interact(player: Player) -> void:
	WanderingTraderPanel.open(self, player)
