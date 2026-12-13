class_name LootBox
extends Node3D
## A container to search in a raid (DESIGN.md §6.2, §7): a crate, toolbox, jacket, weapon box, medical
## bag, safe, filing cabinet or duffle bag, set by its LootContainer type. At the start of the raid it's
## filled from the type's own LootTable (with the map's multipliers, and a LootZone's if it stands in
## one) and everything inside is hidden. Inside a point of interest it's one of the POI's spawn points
## (DESIGN.md §5.2): it may stay empty this raid, and rolls with the POI's tier and focus tags. A
## `concealed` one (a stash under a floor hatch) can't be seen or opened until revealed.
## F nearby opens it beside your inventory and searches it: items turn up one by one (LootSearch).
## Whatever you take out is loot (found in raid if you extract with it). Big types are solid: they block
## movement and bullets and the AI walks around them. Placeholder shapes in the type's colour for now.

@export var container: LootContainer
## Rolls the same contents every time when not 0 (for tests).
@export var loot_seed := 0
## Hidden (under a floor hatch, FloorHatch) until reveal().
@export var concealed := false:
	set(value):
		concealed = value
		visible = not value
## Shut, with nothing rolled into it, until unseal(): a raid event's crate on its way down, a weapon
## cache that hasn't opened yet (RaidEvents).
@export var sealed := false
## Rolls only from its own table, whatever point of interest it stands in (raid event crates).
@export var ignore_poi := false
## On a generated floor: the floor's rules for this container (FloorLoot.rules(): its depth, room type
## and theme, and "add": items it always holds) in place of the map's multipliers.
var loot_rules := {}
## The floor room it stands in (-1: none), for the loot overlay.
var room_id := -1
## What it was filled with (before you took anything; what didn't fit isn't there), for the loot overlay.
var rolled_items: Array[ItemInstance] = []
## A chest's relic (its special drop as a relic, DESIGN.md §6.10: "" for none) and its pickup once it lies.
var relic_drop := ""
var relic_pickup: RelicPickup

var grid: InventoryGrid
var search: LootSearch


func _ready() -> void:
	add_to_group("interactables")
	_build_look()
	grid = InventoryGrid.new(container.grid_size if container else Vector2i(4, 3), &"loot")
	search = LootSearch.new(func() -> Array[InventoryGrid]: return [grid], container.search_time if container else 1.0)
	roll()


func title() -> String:
	return container.display_name if container else "Container"


## Fills the grid from the type's loot table (what doesn't fit is skipped) and hides it all.
func roll() -> void:
	if container == null or container.loot_table == null or sealed:
		return
	var rng := RandomNumberGenerator.new()
	if loot_seed != 0:
		rng.seed = loot_seed
	else:
		rng.randomize()
	if not loot_rules.is_empty():
		rolled_items.clear()
		for item in FloorLoot.roll_container(container, rng, loot_rules):
			if grid.add(item):  # What doesn't fit is skipped, as on the maps.
				rolled_items.append(item)
		_roll_figure(rng, rolled_items)
		_mark_chest(rolled_items)
		relic_drop = FloorLoot.roll_relic(rng, loot_rules)  # A relic instead of the special weapon (E21b).
		if relic_drop != "":
			_drop_relic.call_deferred(relic_drop)
			search.hide_all()
			return
		var special := FloorLoot.roll_special(rng, loot_rules)
		if special:
			rolled_items.append(special)
			if not grid.add(special):
				_spill.call_deferred(special)  # A special weapon is never lost: it lies beside the chest.
		search.hide_all()
		return
	var boost := LootZone.boost_at(get_tree(), global_position) if is_inside_tree() else PackedFloat32Array()
	var poi := PointOfInterest.at(get_tree(), global_position) if is_inside_tree() and loot_seed == 0 and not ignore_poi else null
	if poi and not poi.spot_active(self):
		poi.record(self, "container", false, [])
		return  # Not one of the POI's spawn points this raid: empty.
	var focus: Array = poi.focus() if poi else []
	if poi:
		boost = LootTable.combine_boosts(boost, poi.loot_boost())
	var rolled := container.loot_table.roll_items(rng, MapInfo.find(GameState.raid.get("map", "")), boost, focus)
	for item in rolled:
		grid.add(item)
	_roll_figure(rng, rolled)
	_mark_chest(rolled)
	rolled_items = rolled
	if poi:
		poi.record(self, "container", true, rolled)
	search.hide_all()


## What it rolled came from a container (ItemInstance.from_chest: a Gold Tooth's bonus, DESIGN.md §6.10).
static func _mark_chest(items: Array[ItemInstance]) -> void:
	for item in items:
		item.from_chest = true


## A chest's relic (DESIGN.md §6.10) lies beside it (RelicPickup), glowing.
func _drop_relic(id: String) -> void:
	if not is_inside_tree():
		return
	relic_pickup = RelicPickup.drop(get_parent(), id, global_position + global_basis.z * 0.9 + global_basis.x * 0.35)


## `item` (a chest's special weapon that didn't fit) on the floor beside it.
func _spill(item: ItemInstance) -> void:
	if not is_inside_tree():
		return
	var pickup := LootPickup.new()
	pickup.name = "Spilled" + item.data.id.to_pascal_case()
	pickup.item = item
	get_parent().add_child(pickup)
	pickup.global_position = global_position + global_basis.z * 0.9


## Now and then a collectible figure too (DESIGN.md §6.6), rolled on a stream of its own.
func _roll_figure(rng: RandomNumberGenerator, rolled: Array[ItemInstance]) -> void:
	var figure := FigureTable.roll_container(container.id, FigureTable.stream(rng, "container"), str(loot_rules.get("room", ""))) if FigureTable.drops_in_raid() else null
	if figure and grid.add(figure):
		rolled.append(figure)


## Shows a concealed container (its hatch was opened).
func reveal() -> void:
	concealed = false


## Opens a sealed container: its loot is rolled now, hidden until searched.
func unseal() -> void:
	if not sealed:
		return
	sealed = false
	roll()


func interact_text() -> String:
	if sealed:
		return "%s: sealed shut" % title()
	return ("Open %s" if search.is_done() else "Search %s") % title()


func can_interact(_player: Player) -> bool:
	return not concealed


func interact(player: Player) -> void:
	if sealed:
		player.action_blocked.emit("The %s is sealed shut" % title().to_lower())
		return
	player.open_loot(title().to_upper(), grid, self)


func _build_look() -> void:
	var size := container.box_size if container else Vector3(0.9, 0.5, 0.6)
	var color := container.color if container else Color(0.35, 0.3, 0.22)
	_box(Vector3(0, size.y / 2.0, 0), size, color)
	var dark := color.darkened(0.45)
	var front := -size.z / 2.0 - 0.01
	match container.look if container else LootContainer.Look.BOX:
		LootContainer.Look.CRATE:
			for x in [-0.33, 0.0, 0.33]:  # Planks on the lid.
				_box(Vector3(x * size.x, size.y + 0.005, 0), Vector3(0.04, 0.01, size.z), dark)
		LootContainer.Look.TOOLBOX:
			_box(Vector3(0, size.y + 0.04, 0), Vector3(size.x * 0.5, 0.03, 0.04), dark)  # Handle.
		LootContainer.Look.JACKET:
			_box(Vector3(0, size.y + 0.02, -size.z * 0.38), Vector3(size.x * 0.5, 0.04, size.z * 0.2), dark)  # Collar.
		LootContainer.Look.MEDICAL_BAG:
			var red := Color(0.8, 0.12, 0.1)
			_box(Vector3(0, size.y + 0.005, 0), Vector3(size.x * 0.4, 0.01, size.z * 0.13), red)
			_box(Vector3(0, size.y + 0.005, 0), Vector3(size.x * 0.13, 0.01, size.z * 0.4), red)
		LootContainer.Look.SAFE:
			_box(Vector3(0.12, size.y * 0.6, front), Vector3(0.12, 0.12, 0.03), Color(0.7, 0.68, 0.6))  # Dial.
			_box(Vector3(-0.15, size.y * 0.5, front), Vector3(0.04, 0.22, 0.04), dark)  # Handle.
		LootContainer.Look.FRIDGE:
			_box(Vector3(0, size.y * 0.62, front), Vector3(size.x * 0.96, 0.015, 0.01), dark)  # Freezer door line.
			_box(Vector3(size.x * 0.36, size.y * 0.75, front - 0.02), Vector3(0.03, 0.16, 0.03), Color(0.7, 0.7, 0.72))
			_box(Vector3(size.x * 0.36, size.y * 0.38, front - 0.02), Vector3(0.03, 0.22, 0.03), Color(0.7, 0.7, 0.72))
		LootContainer.Look.SHELF:
			for i in 3:  # Shelves with a row of goods on each.
				var y := size.y * (0.08 + 0.32 * i)
				_box(Vector3(0, y, front + 0.02), Vector3(size.x * 0.96, 0.03, 0.06), dark)
				for x in [-0.32, -0.08, 0.16, 0.36]:
					_box(Vector3(x * size.x, y + 0.11, front + 0.08), Vector3(0.16, 0.18, 0.12),
						Color(0.85, 0.6, 0.25) if (i + int(x * 10.0)) % 2 == 0 else Color(0.3, 0.55, 0.8))
		LootContainer.Look.KITCHEN_CABINET:
			_box(Vector3(0, size.y * 0.5, front), Vector3(0.015, size.y * 0.9, 0.01), dark)  # Two doors.
			for x in [-0.08, 0.08]:
				_box(Vector3(x, size.y * 0.7, front - 0.01), Vector3(0.03, 0.12, 0.02), Color(0.75, 0.75, 0.72))
			_box(Vector3(0, size.y + 0.02, 0), Vector3(size.x * 1.04, 0.04, size.z * 1.04), Color(0.7, 0.68, 0.62))  # Worktop.
		LootContainer.Look.COUNTER:
			_box(Vector3(0, size.y + 0.02, 0), Vector3(size.x * 1.05, 0.04, size.z * 1.05), Color(0.82, 0.8, 0.76))  # Top.
			_box(Vector3(0, size.y * 0.55, front), Vector3(size.x * 0.96, 0.08, 0.01), Color(0.95, 0.8, 0.2))  # Stripe.
		LootContainer.Look.MEDICINE_CABINET:
			var red := Color(0.8, 0.12, 0.1)
			_box(Vector3(0, size.y * 0.6, front - 0.005), Vector3(size.x * 0.32, size.y * 0.09, 0.01), red)  # A red cross.
			_box(Vector3(0, size.y * 0.6, front - 0.005), Vector3(size.x * 0.09, size.y * 0.32, 0.01), red)
		LootContainer.Look.LAB_CABINET:
			_box(Vector3(0, size.y * 0.62, front - 0.005), Vector3(size.x * 0.82, size.y * 0.55, 0.01), Color(0.45, 0.75, 0.85))  # Glass door.
			_box(Vector3(0, size.y * 0.18, front - 0.005), Vector3(size.x * 0.9, 0.04, 0.01), Color(0.3, 0.85, 0.95))  # Lit stripe.
		LootContainer.Look.PC:
			_box(Vector3(0, size.y * 0.82, front - 0.005), Vector3(size.x * 0.7, 0.03, 0.01), dark.lightened(0.3))  # Drive bay.
			_box(Vector3(size.x * 0.25, size.y * 0.66, front - 0.008), Vector3(0.025, 0.025, 0.01), Color(0.3, 0.9, 0.4))  # Power light.
			_box(Vector3(size.x / 2.0 + 0.003, size.y * 0.5, 0), Vector3(0.006, size.y * 0.6, size.z * 0.6), Color(0.3, 0.32, 0.36))  # Side vent.
		LootContainer.Look.SERVER_RACK:
			for i in 7:  # Rack units, each with a row of status lights.
				var y := size.y * (0.1 + 0.12 * i)
				_box(Vector3(0, y, front - 0.005), Vector3(size.x * 0.86, size.y * 0.09, 0.01), Color(0.2, 0.21, 0.24))
				for x in [-0.3, -0.24, -0.18]:
					_box(Vector3(x * size.x, y, front - 0.012), Vector3(0.02, 0.02, 0.01),
						Color(0.3, 0.9, 0.4) if (i + int(x * 50.0)) % 3 != 0 else Color(0.95, 0.6, 0.15))
		LootContainer.Look.DRAWER:
			for i in 3:  # Drawers, each with two knobs.
				var y := size.y * (0.18 + 0.29 * i)
				_box(Vector3(0, y + size.y * 0.13, front), Vector3(size.x * 0.94, 0.015, 0.01), dark)
				for x in [-0.25, 0.25]:
					_box(Vector3(x * size.x, y, front - 0.01), Vector3(0.04, 0.04, 0.03), Color(0.8, 0.68, 0.35))
			_box(Vector3(0, size.y + 0.015, 0), Vector3(size.x * 1.03, 0.03, size.z * 1.04), color.darkened(0.2))  # Top.
		LootContainer.Look.MEDICAL_CRATE:
			var red := Color(0.8, 0.12, 0.1)
			_box(Vector3(0, size.y + 0.005, 0), Vector3(size.x * 0.82, 0.01, size.z * 0.82), Color(0.9, 0.9, 0.88))  # White panel...
			_box(Vector3(0, size.y + 0.01, 0), Vector3(size.z * 0.5, 0.01, size.z * 0.15), red)  # ...with a red cross.
			_box(Vector3(0, size.y + 0.01, 0), Vector3(size.z * 0.15, 0.01, size.z * 0.5), red)
			for x in [-0.45, 0.45]:  # Carry handles.
				_box(Vector3(x * size.x, size.y * 0.6, front - 0.02), Vector3(0.1, 0.03, 0.04), dark)
		LootContainer.Look.CHEST:
			var gold := Color(0.95, 0.75, 0.25)
			_box(Vector3(0, size.y * 0.62, 0), Vector3(size.x * 1.02, 0.02, size.z * 1.02), dark)  # The lid's seam.
			for x in [-0.36, 0.36]:  # Gold bands over the lid.
				_box(Vector3(x * size.x, size.y + 0.006, 0), Vector3(0.07, 0.012, size.z * 1.03), gold)
				_box(Vector3(x * size.x, size.y * 0.5, front - 0.006), Vector3(0.07, size.y, 0.012), gold)
			_box(Vector3(0, size.y * 0.6, front - 0.012), Vector3(0.14, 0.16, 0.025), gold)  # The lock plate.
		LootContainer.Look.FILING_CABINET:
			for i in 3:  # Drawers, each with a handle.
				var y := size.y * (0.2 + 0.31 * i)
				_box(Vector3(0, y + size.y * 0.15, front), Vector3(size.x * 0.92, 0.015, 0.01), dark)
				_box(Vector3(0, y + size.y * 0.06, front - 0.01), Vector3(size.x * 0.3, 0.03, 0.02), Color(0.75, 0.75, 0.72))
	if container and container.solid:
		var body := StaticBody3D.new()
		body.collision_layer = 1  # World: blocks movement and bullets, baked into the navmesh.
		body.collision_mask = 0
		body.set_meta("cover_material", container.cover_material)
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = size
		shape.shape = box
		shape.position.y = size.y / 2.0
		body.add_child(shape)
		add_child(body)


func _box(at: Vector3, box_size: Vector3, color: Color) -> void:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = box_size
	mesh.mesh = box
	mesh.position = at
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.85
	mesh.material_override = material
	add_child(mesh)
