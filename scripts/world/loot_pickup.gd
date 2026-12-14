class_name LootPickup
extends Node3D
## An item lying loose on the ground in a raid (DESIGN.md §2, §6.2). F nearby picks it up into the
## pockets, rig or backpack (it's then loot: found in raid if you extract with it). Either a set item,
## or rolled at the start of the raid from a LootTable (normally loose_loot.tres, any item) with the
## map's multipliers (and a LootZone's if it lies in one); a spot only has something on it
## `spawn_chance` of the time. Inside a point of interest a rolled spot is one of the POI's spawn points
## instead (DESIGN.md §5.2): the POI decides whether it has anything this raid, and it rolls from the
## POI's focus items most of the time (PoiConfig.focus_share), with the POI's tier multipliers. Hidden
## while out of sight, like enemies. A small box the size of the item, in its rarity colour, for now; a
## lottery ticket is a flat card in its own colours (DESIGN.md §6.8); a special weapon is its own model
## (SpecialLook, DESIGN.md §6.9), on its side, or floating over a loot room's open center chest
## (float_height, DESIGN.md §5.6).

const LOOSE := preload("res://data/loot_tables/loose_loot.tres")

## A set item, or "" to roll one from `loot_table`.
@export var item_id := ""
@export var count := 1
@export var loot_table: LootTable = LOOSE
## Chance (0-1) that a rolled spot has anything on it this raid.
@export_range(0.0, 1.0, 0.05) var spawn_chance := 1.0
## Rolls the same item every time when not 0 (for tests).
@export var loot_seed := 0
## On a generated floor: the floor's rules for this spot (FloorLoot.rules(): its depth, room type and
## theme) in place of the map's multipliers.
var loot_rules := {}

var item: ItemInstance
## Floats this high over its spot, bobbing and tilted to the camera (a center chest's item, DESIGN.md
## §5.6); 0: it lies on the ground.
var float_height := 0.0

var _mesh: MeshInstance3D
## A special weapon's model (SpecialLook) in place of the box.
var _model: Node3D
var _time := 0.0


func _ready() -> void:
	add_to_group("interactables")
	if item == null:
		item = _make_item()
	if item == null:
		queue_free()
		return
	set_process(float_height > 0.0)
	if SpecialWeapons.is_special(item.data):  # Its own look (DESIGN.md §6.9), lying on its side or floating.
		_model = ChestLook.item_model("weapon", item.data.id)
		if float_height > 0.0:
			_model.position.y = float_height
			var glow := OmniLight3D.new()
			glow.light_color = Palette.rarity_color(item.data.rarity)
			glow.light_energy = 0.9
			glow.omni_range = 1.8
			glow.position.y = float_height
			add_child(glow)
		else:
			_model.rotation.x = -PI / 2.0
			_model.position.y = 0.08
		add_child(_model)
		return
	_mesh = MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(item.data.size.x * 0.22, 0.12, item.data.size.y * 0.22)
	_mesh.mesh = box
	_mesh.position.y = 0.06
	var material := StandardMaterial3D.new()
	material.albedo_color = Palette.rarity_color(item.data.rarity)
	material.emission_enabled = true
	material.emission = Palette.rarity_color(item.data.rarity) * 0.25
	if LotteryTable.is_ticket(item.data):  # A flat card, face up, a little turned.
		box.size = Vector3(0.16, 0.008, 0.24)
		_mesh.position.y = 0.004
		_mesh.rotation.y = 0.35
		material.albedo_texture = item.data.get_icon()
		material.albedo_color = Color.WHITE
		material.emission = Color.from_string(str(item.data.stats.get("ticket", {}).get("face", "335544")), Color.BLACK) * 0.3
	_mesh.material_override = material
	add_child(_mesh)


func _make_item() -> ItemInstance:
	var poi := PointOfInterest.at(get_tree(), global_position) if is_inside_tree() and loot_seed == 0 else null
	if item_id != "":
		var placed := ItemInstance.create(item_id, count)
		if poi:
			poi.record(self, "loose", true, [placed])
		return placed
	if loot_table == null:
		return null
	var rng := RandomNumberGenerator.new()
	if loot_seed != 0:
		rng.seed = loot_seed
	else:
		rng.randomize()
	if not loot_rules.is_empty():
		var floor_rolled := FloorLoot.roll_loose(loot_table, rng, loot_rules, spawn_chance)
		return floor_rolled[0] if not floor_rolled.is_empty() else null
	var boost := LootZone.boost_at(get_tree(), global_position) if is_inside_tree() else PackedFloat32Array()
	var table := loot_table
	if poi:
		if not poi.spot_active(self):
			poi.record(self, "loose", false, [])
			return null
		boost = LootTable.combine_boosts(boost, poi.loot_boost())
		if rng.randf() < PoiTable.CONFIG.focus_share:
			table = PoiTable.focus_table(poi.focus())
	elif rng.randf() >= spawn_chance:
		return null
	var rolled := table.roll_items(rng, MapInfo.find(GameState.raid.get("map", "")), boost)
	if poi:
		poi.record(self, "loose", not rolled.is_empty(), rolled)
	return rolled[0] if not rolled.is_empty() else null


func _process(delta: float) -> void:
	_time += delta
	var shown: Node3D = _model if _model else _mesh
	if shown and float_height > 0.0:
		shown.position.y = float_height + sin(_time * 2.0) * 0.06
		shown.rotation = Vector3(deg_to_rad(-55.0), sin(_time * 1.2) * deg_to_rad(25.0), 0.0)


func interact_text() -> String:
	return "Pick up %s%s" % [item.data.display_name, " ×%d" % item.count if item.count > 1 else ""]


## The hover highlight (DESIGN.md §6.10): a special weapon's synergy partners, for the Relic bar.
func synergy_needs() -> Array:
	return SynergyTable.partners_of_gun(item.data) if item and SpecialWeapons.is_special(item.data) else []


func can_interact(_player: Player) -> bool:
	return item != null and visible


func interact(player: Player) -> void:
	if player.pick_up(item):
		item = null
		queue_free()
