extends "res://tests/test_base.gd"
## Destructible props, flippable cover in every room and floor hazards (DESIGN.md §5.2 "Props and
## hazards", §13.3.1, §13.5.1; plan E22c). The prop and hazard files and room_props.json are sound and
## broken copies are caught; a new kind is a file (no code: its marker works in templates and the rolls
## deal it). The rolls are seeded and keep to their counts, and hazards come only from their floors, only
## in the room types that take them. In an arena: the player's own rounds set off a barrel, which warns
## (its fuse flash and ring) before it goes, hurts anyone in reach whose way to it is clear (the player
## too) and sets off the barrels near it; a crate breaks from rounds, blasts and a melee swing and drops a
## little seeded junk (Common or Uncommon only); each hazard hurts whoever stands in it, the player and
## the AI alike, only while it's on, every so often, putting its status on, and warns first (the tell).
## The budgets: many props and hazards cost rounds at most the effects ratio of plain ones timed alongside,
## and floors built with them take at most GENERATION_RATIO the time of floors built without. On built
## floors (every depth): every room has props, every room but Secret and Boss a flippable cover, props and
## hazards keep off the ways across, pads, starts, rewards, ramps and doorways, nothing spawns in a
## hazard, the AI's navigation mesh goes round them, and AI PMCs never start in a Combat room.

const SCENE := "res://maps/floor.tscn"
const PLAYER_SCENE := "res://scenes/actors/player.tscn"
const BOT_SCENE := "res://scenes/actors/bot.tscn"
const ACTOR := "res://scripts/actors/actor.gd"
const INVENTORY := "res://scripts/inventory/inventory.gd"
const COVER_BOX := "res://scripts/world/cover_box.gd"
const GUN := "ak_74n"
const AMMO := "ammo_545_ps"
## Seeds the rolls are checked over, per floor.
const SEEDS := 60
## Seeds whose floors are built (each at every depth).
const BUILT_SEEDS: Array[int] = [3, 8]
## The most floors with props and hazards may take to build and set up against the same floors without
## (the quietest of alternate builds): a ratio holds on any machine.
const GENERATION_RATIO := 1.6
## ItemData.Category.JUNK and Rarity.UNCOMMON.
const JUNK := 10
const UNCOMMON := 1

var room_props: GDScript
var prop_script: GDScript
var hazard_script: GDScript
var generator: GDScript
var flip: GDScript
var modules: GDScript
var mods: GDScript
var projectiles: Node
var arena: Node3D
var player: Node


func run() -> void:
	fresh_profile(0)
	room_props = load("res://scripts/floors/room_props.gd")
	prop_script = load("res://scripts/world/breakable_prop.gd")
	hazard_script = load("res://scripts/world/floor_hazard.gd")
	generator = load("res://scripts/floors/floor_generator.gd")
	flip = load("res://scripts/world/flip_cover.gd")
	modules = load("res://scripts/combat/effect_modules.gd")
	mods = load("res://scripts/inventory/weapon_mods.gd")
	projectiles = root.get_node("Projectiles")
	_data()
	_new_kind()
	_rolls()
	_build_arena()
	await _barrels()
	await _crates()
	await _hazards()
	await _budget()
	await _drop_arena()
	await _floors()
	await _generation()


# --- Data -----------------------------------------------------------------------------------------------

func _data() -> void:
	section("data/props, data/hazards and room_props.json")
	check(room_props.problems().is_empty(), "the prop and hazard files and room_props.json are sound: %s" % [room_props.problems()])
	check(room_props.props().has("barrel") and room_props.props().has("junk_crate"), "the prop kinds are the files in data/props: %s" % [room_props.props().keys()])
	check(["spikes", "fire", "toxic", "electric"].all(func(id: String) -> bool: return room_props.hazards().has(id)),
		"the hazard kinds are the files in data/hazards: %s" % [room_props.hazards().keys()])
	check(room_props.prop_markers().has("Barrel") and room_props.prop_markers().has("JunkCrate"), "their template markers are named in the files: %s" % [room_props.prop_markers()])
	var cycled: Array = room_props.hazards().keys().filter(func(id: String) -> bool: return not room_props.hazard(id).get("cycle", {}).is_empty())
	check(cycled.has("spikes") and cycled.has("electric") and cycled.all(func(id: String) -> bool:
			return room_props.hazard(id).get("sounds", {}).get("tell", []) is Array and not room_props.hazard(id).sounds.tell.is_empty()),
		"the spikes and the electrified floor run on a cycle with a tell you hear: %s" % [cycled])
	check(["spikes", "fire", "toxic", "electric"].map(func(id: String) -> String: return str(room_props.hazard(id).get("hit", {}).get("status", "")))
		== ["bleed", "burn", "poison", "shock"], "spikes bleed you, fire burns, a toxic puddle poisons and the electrified floor shocks (StatusEffects)")
	var missed: Array[String] = []
	var prop_breaks := [["barrel", "marker", "Chest"], ["barrel", "marker", "JunkCrate"], ["barrel", "look", "sphere"], ["barrel", "material", "glass"],
		["barrel", "size", [3.0, 1.0, 1.0]], ["barrel", "health", 0], ["barrel", "floors", [0, 3]], ["barrel", "not_in", ["attic"]],
		["barrel", "breaks", {"loot_table": "res://data/loot_tables/junk_crate.tres"}],
		["barrel", "explode", {"radius": 0.2, "damage": 50, "fuse": 0.5, "chain_fuse": 0.2}],
		["barrel", "explode", {"radius": 3.0, "damage": 50, "fuse": 0.0, "chain_fuse": 0.2}],
		["barrel", "explode", {"radius": 3.0, "damage": 50, "fuse": 0.5, "chain_fuse": 0.2, "edge": 2.0}],
		["barrel", "cluster", {"chance": 0.5, "size": [1, 1]}], ["junk_crate", "breaks", {"loot_table": "res://nowhere.tres"}], ["junk_crate", "breaks", {}]]
	for entry: Array in prop_breaks:
		var broken: Dictionary = room_props.props().duplicate(true)
		broken[entry[0]][entry[1]] = entry[2]
		if room_props.problems_of(broken, room_props.hazards(), room_props.config()).is_empty():
			missed.append("%s.%s = %s" % entry)
	var hazard_breaks := [["fire", "look", "lava"], ["fire", "shape", "star"], ["fire", "size", 0.5], ["fire", "size", 4.0], ["fire", "from_floor", 0],
		["fire", "hit", {"status": "freeze_ray", "every": 0.5}], ["fire", "hit", {"every": 0.5}], ["fire", "hit", {"status": "burn", "every": 0.05}],
		["spikes", "cycle", {"off": 2.0, "tell": 0.0, "on": 1.0}], ["fire", "themes", {"moon": 1.0}]]
	for entry: Array in hazard_breaks:
		var broken: Dictionary = room_props.hazards().duplicate(true)
		broken[entry[0]][entry[1]] = entry[2]
		if room_props.problems_of(room_props.props(), broken, room_props.config()).is_empty():
			missed.append("%s.%s = %s" % entry)
	var bad_id: Dictionary = room_props.hazards().duplicate(true)
	bad_id["hot-coals"] = bad_id.fire.duplicate(true)
	if room_props.problems_of(room_props.props(), bad_id, room_props.config()).is_empty():
		missed.append("a hazard id that can't be a marker name")
	var config_breaks := {
		"a room type with no props": func(table: Dictionary) -> void: table.props.counts.combat = [0, 1],
		"hazards in Start rooms": func(table: Dictionary) -> void: table.hazards.rooms = ["start"],
		"a hazard chance over 1": func(table: Dictionary) -> void: table.hazards.chance = {"3": 1.5},
		"no spots": func(table: Dictionary) -> void: table.spots = [],
		"no cross to keep clear": func(table: Dictionary) -> void: table.clear.erase("cross"),
	}
	for what: String in config_breaks:
		var broken: Dictionary = room_props.config().duplicate(true)
		(config_breaks[what] as Callable).call(broken)
		if room_props.problems_of(room_props.props(), room_props.hazards(), broken).is_empty():
			missed.append(what)
	for rooms: Dictionary in [{"at_least": -1, "except": []}, {"at_least": 1, "except": ["attic"]}]:
		var broken: Dictionary = flip.data().duplicate(true)
		broken.rooms = rooms
		if flip.problems_of(broken).is_empty():
			missed.append("flip_cover.json rooms %s" % [rooms])
	var template: Node = load("res://rooms/common/loot_office.tscn").instantiate()
	for spot: Array in [["Hazard_lava", Vector3(3.15, 0.0, 3.15)], ["Barrel9", Vector3(0.4, 0.0, 3.0)]]:
		var marker := Marker3D.new()
		marker.name = spot[0]
		marker.position = spot[1]
		template.add_child(marker)
	var template_problems: Array = template.problems()
	if not template_problems.any(func(text: String) -> bool: return "Hazard_lava" in text and "names no hazard" in text):
		missed.append("a Hazard_lava marker")
	if not template_problems.any(func(text: String) -> bool: return "Barrel9" in text and "clear cross" in text):
		missed.append("a Barrel marker on the way across")
	template.free()
	check(missed.is_empty(), "broken copies are caught (each prop, hazard and room_props.json field, flip_cover.json's rooms, a template's markers): missed %s" % [missed])


## A new kind is a file: an entry read like one (no code) has its marker, is dealt by the rolls and built.
func _new_kind() -> void:
	section("A new prop kind is a file, not code")
	var entry: Dictionary = room_props.prop("barrel").duplicate(true)
	entry.marker = "OilDrum"
	entry.name = "Oil drum"
	entry.weight = 50.0
	entry.id = "oil_drum"
	room_props.props()["oil_drum"] = entry  # As if data/props/oil_drum.json had been read.
	var template_script: GDScript = load("res://scripts/floors/room_template.gd")
	check(template_script.marker_kind("OilDrum2") == "OilDrum" and room_props.prop_of_marker("OilDrum") == "oil_drum",
		"its marker (OilDrum2 in a template) names it")
	var dealt := 0
	for run_seed in range(1, 6):
		var plan: RefCounted = generator.plan(run_seed, 5)
		for room: Dictionary in plan.rooms:
			for group: Array in room_props.roll(plan, room).props:
				dealt += group.count("oil_drum")
	check(dealt > 0, "the rolls deal it with its weight (%d over 5 floors)" % dealt)
	check(room_props.problems().is_empty(), "and the check passes it: %s" % [room_props.problems()])
	room_props.reload()
	check(not room_props.props().has("oil_drum"), "(read again from the files)")


# --- The rolls --------------------------------------------------------------------------------------------

func _rolls() -> void:
	section("The rolls: seeded, in their counts, hazards from their floors and in their room types")
	var plan: RefCounted = generator.plan(17, 9)
	var same := true
	var differ := false
	for room: Dictionary in plan.rooms:
		var first: Dictionary = room_props.roll(plan, room)
		same = same and first == room_props.roll(generator.plan(17, 9), plan.rooms[room.id])
		differ = differ or first != room_props.roll(generator.plan(18, 9), room)
	check(same and differ, "a room's roll is seeded by the floor and the room: the same again, another floor's differs")
	var counts_ok := true
	var early: Array[String] = []
	var wrong_room: Array[String] = []
	var first_seen := {}
	var rooms_with := {}
	var rooms_of := {}
	var first_floor: int = room_props.first_hazard_floor()
	for floor_number in range(1, 13):
		for run_seed in range(1, SEEDS + 1):
			var floor_plan: RefCounted = generator.plan(run_seed * 7 + floor_number, floor_number)
			for room: Dictionary in floor_plan.rooms:
				var roll: Dictionary = room_props.roll(floor_plan, room)
				var span: Vector2i = room_props.prop_span(str(room.type), (room.cells as Array).size())
				var total := 0
				for group: Array in roll.props:
					total += group.size()
				counts_ok = counts_ok and total == int(roll.count) and total >= span.x and total <= span.y
				rooms_of[floor_number] = int(rooms_of.get(floor_number, 0)) + (1 if room.type in room_props.config().hazards.rooms else 0)
				if not roll.hazards.is_empty():
					rooms_with[floor_number] = int(rooms_with.get(floor_number, 0)) + 1
				if not str(room.type) in room_props.config().hazards.rooms and not roll.hazards.is_empty():
					wrong_room.append("%s on floor %d" % [room.type, floor_number])
				for id: String in roll.hazards:
					if not room_props.hazard_on(id, floor_number):
						early.append("%s on floor %d" % [id, floor_number])
					first_seen[id] = mini(int(first_seen.get(id, 99)), floor_number)
	check(counts_ok, "every room rolls its type's count of props (room_props.json props counts, one more each extra cell, at most max)")
	check(early.is_empty() and first_floor >= 2, "hazards come only from their floors (the first on floor %d): %s" % [first_floor, early.slice(0, 4)])
	check(wrong_room.is_empty(), "and only in the room types that take them (%s): %s" % [room_props.config().hazards.rooms, wrong_room.slice(0, 4)])
	var on_time := true
	for id: String in room_props.hazards():
		on_time = on_time and int(first_seen.get(id, 99)) == int(room_props.hazard(id).from_floor)
	check(on_time, "each kind turns up from its own first floor: %s" % [first_seen])
	var share := func(floor_number: int) -> float: return float(rooms_with.get(floor_number, 0)) / maxf(float(rooms_of.get(floor_number, 1)), 1.0)
	check(share.call(first_floor - 1) == 0.0 and share.call(4) < share.call(8) and share.call(8) < share.call(12) and share.call(12) > 0.6,
		"deeper floors have more of them: %.0f%% of the rooms that can on floor %d, %.0f%% on 4, %.0f%% on 8, %.0f%% on 12"
		% [share.call(first_floor - 1) * 100.0, first_floor - 1, share.call(4) * 100.0, share.call(8) * 100.0, share.call(12) * 100.0])


# --- The arena ----------------------------------------------------------------------------------------

func _build_arena() -> void:
	arena = Node3D.new()
	arena.name = "Arena"
	var ground := StaticBody3D.new()
	ground.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(300.0, 1.0, 300.0)
	shape.shape = box
	shape.position.y = -0.5
	ground.add_child(shape)
	arena.add_child(ground)
	root.add_child(arena)
	current_scene = arena


func _drop_arena() -> void:
	projectiles.clear()
	arena.queue_free()
	await process_frame
	await process_frame


func prop(kind: String, at: Vector3, loot_seed := 7) -> Node3D:
	var made: Node3D = prop_script.new()
	made.kind = kind
	made.loot_seed = loot_seed
	made.position = at
	arena.add_child(made)
	return made


## A plain Actor (no AI) no hit kills soon, a Scav.
func sponge(at: Vector3) -> Node3D:
	var actor: Node3D = load(BOT_SCENE).instantiate()
	actor.set_script(load(ACTOR))
	actor.side = 1
	actor.position = at
	arena.add_child(actor)
	actor.health.hp.fill(100000.0)
	return actor


func wall(at: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "Wall"
	body.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	body.position = at + Vector3.UP * size.y / 2.0
	arena.add_child(body)
	return body


func ensure_player() -> void:
	if player == null or not is_instance_valid(player):
		player = load(PLAYER_SCENE).instantiate()
		arena.add_child(player)
		await physics_frame
	place(player, Vector3.ZERO)
	player.health.heal_all()
	player.statuses.clear()


func place(actor: Node3D, at: Vector3) -> void:
	actor.global_position = at
	actor.velocity = Vector3.ZERO
	actor.reset_physics_interpolation()


func hold_gun() -> void:
	await ensure_player()
	var inventory: RefCounted = load(INVENTORY).new()
	var gun: RefCounted = item(GUN)
	gun.load_rounds(load(ITEM).full_rounds(AMMO, mods.capacity(gun)))
	inventory.equip("primary", gun)
	inventory.add(item(AMMO, 60))
	player.set_inventory(inventory)
	await physics_frame


func origin() -> Vector3:
	return player.global_position + Vector3.UP * player.gun_height()


## One shot from the player's gun along `direction` (level, as the player fires).
func pull(direction: Vector3) -> bool:
	var weapon: Node = player.weapon
	weapon.shot_bloom = 0.0
	weapon.stance_bloom = 0.0
	weapon.recoil_kick = Vector2.ZERO
	weapon._cooldown = 0.0
	weapon.release_trigger()
	return weapon.pull_trigger(player, origin(), origin() + direction.normalized() * 10.0, 0.0)


func gone(node: Variant) -> bool:
	return not is_instance_valid(node) or node.is_gone


func ticks_until(condition: Callable, limit := 240) -> int:
	for i in limit:
		if condition.call():
			return i
		await physics_frame
	return -1


# --- Barrels ----------------------------------------------------------------------------------------------

func _barrels() -> void:
	section("Exploding barrels: your rounds set one off, it warns, it blows, it chains")
	await hold_gun()
	var first := prop("barrel", Vector3(0.0, 0.0, -8.0))
	var second := prop("barrel", Vector3(1.6, 0.0, -8.6))
	var third := prop("barrel", Vector3(3.6, 0.0, -9.0))
	var far := prop("barrel", Vector3(-8.0, 0.0, -8.0))
	var crate := prop("junk_crate", Vector3(-1.8, 0.0, -8.6), 11)
	var near := sponge(Vector3(-0.5, 0.0, -10.0))
	wall(Vector3(0.0, 0.0, -10.7), Vector3(3.0, 3.0, 0.3))
	var hidden := sponge(Vector3(0.0, 0.0, -11.3))
	var outside := sponge(Vector3(0.0, 0.0, -15.0))
	var full: float = near.health.total()
	var player_full: float = player.health.total()
	await physics_frame
	await physics_frame
	var health_before: float = first.health
	var shots := 0
	var lit_after := -1
	while lit_after < 0 and shots < 4:
		pull(Vector3.FORWARD)
		shots += 1
		lit_after = await ticks_until(func() -> bool: return first.is_lit(), 8)
	var fuse: float = room_props.prop("barrel").explode.fuse
	var chain_fuse: float = room_props.prop("barrel").explode.chain_fuse
	var left_at_lit: float = first.fuse_left
	check(lit_after >= 0 and first.lit_by == player and not first.is_gone and left_at_lit > fuse - 0.1,
		"your gun's rounds, fired level over its top (it's struck to head height), light it: %d of them for its %.0f health; its blast is yours" % [shots, health_before])
	await frames(3)
	check(first._material.emission_enabled and first._ring != null and first._ring.visible,
		"it warns before it goes: its fuse flash (it glows on and off) and a ring of its reach on the floor")
	var times := {}
	var tick := 0
	while tick < 240 and not gone(third):
		await physics_frame
		tick += 1
		for entry: Array in [["first", first], ["second", second], ["third", third]]:
			if not times.has(entry[0]) and gone(entry[1]):
				times[entry[0]] = tick / 60.0
	check(times.has("first") and absf(float(times.first) - left_at_lit) < 0.1,
		"it goes %.2f s after it was lit (its fuse: %.2f s)" % [float(times.get("first", -1.0)) + fuse - left_at_lit, fuse])
	check(times.has("second") and times.has("third") and absf(float(times.second) - float(times.first) - chain_fuse) < 0.1
		and absf(float(times.third) - float(times.second) - chain_fuse) < 0.1,
		"the barrel beside it goes %.2f s later and the next %.2f s after that (the chain fuse: %.2f s)"
		% [float(times.get("second", 0.0)) - float(times.get("first", 0.0)), float(times.get("third", 0.0)) - float(times.get("second", 0.0)), chain_fuse])
	check(is_instance_valid(far) and not far.is_lit() and far.health == float(room_props.prop("barrel").health), "one out of its reach is untouched")
	check(near.health.total() < full - 40.0, "someone in reach is hurt (%.0f damage)" % (full - near.health.total()))
	check(hidden.health.total() == full and outside.health.total() == full, "behind a wall or out of reach no one is")
	check(gone(crate), "the junk crate beside them broke in the blast")
	check(player.health.total() == player_full, "and you, 8 m off, are fine")
	await _clear()
	# The player is hurt like anyone: a barrel someone else set off.
	await ensure_player()
	var full_player: float = player.health.total()
	var close := prop("barrel", Vector3(0.0, 0.0, -1.6))
	await physics_frame
	close.light()
	await wait(fuse + 0.2)
	check(gone(close) and player.health.total() < full_player - 30.0,
		"it hurts you too when you stand by it (%.0f damage at 1.6 m)" % (full_player - player.health.total()))
	await _clear()
	# A grenade's or a round's blast sets one off as well.
	var struck := prop("barrel", Vector3(5.0, 0.0, 5.0))
	await physics_frame
	prop_script.blast_props(self, Vector3(5.0, 0.5, 6.5), 4.0, 120.0)
	check(struck.is_lit() and absf(struck.fuse_left - chain_fuse) < 0.01, "any other blast in reach (a grenade, a round's) lights it on the chain fuse")
	await wait(chain_fuse + 0.2)
	await _clear()


func _clear() -> void:
	projectiles.clear()
	for child in arena.get_children():
		if child != player and not (child is StaticBody3D and child.name != "Wall"):
			child.queue_free()
	if player:
		player.statuses.clear()
		player.health.heal_all()
	await physics_frame
	await physics_frame


# --- Crates --------------------------------------------------------------------------------------------

func _crates() -> void:
	section("Junk crates: they break and drop a little junk, seeded")
	await ensure_player()
	var all_junk := true
	var counts := {}
	var ids := {}
	var same := true
	for loot_seed in range(1, 41):
		var crate := prop("junk_crate", Vector3(10.0, 0.0, 10.0 + loot_seed), loot_seed)
		var twin := prop("junk_crate", Vector3(14.0, 0.0, 10.0 + loot_seed), loot_seed)
		await physics_frame
		var drops: Array = []
		var twin_drops: Array = []
		crate.broke.connect(func(made: Array) -> void: drops.append_array(made))
		twin.broke.connect(func(made: Array) -> void: twin_drops.append_array(made))
		crate.take_damage(1000.0)
		twin.break_apart()
		counts[drops.size()] = int(counts.get(drops.size(), 0)) + 1
		for i in drops.size():
			var it: RefCounted = drops[i].item
			all_junk = all_junk and it.data.category == JUNK and int(it.data.rarity) <= UNCOMMON
			ids[it.data.id] = true
			same = same and i < twin_drops.size() and twin_drops[i].item.data.id == it.data.id
	check(not counts.has(0) and counts.keys().all(func(n: int) -> bool: return n >= 1 and n <= 2), "each drops 1-2 items (junk_crate.tres item_count): %s" % [counts])
	check(all_junk, "all of it junk, Common or Uncommon (its own table: the floor's loot rules don't reach it)")
	check(same and ids.size() >= 8, "seeded by the floor, the room and the crate: the same seed drops the same (%d kinds over 40 seeds)" % ids.size())
	await _clear()
	# Your rounds and your knife.
	await hold_gun()
	var shot := prop("junk_crate", Vector3(0.0, 0.0, -6.0), 3)
	await physics_frame
	var shots := 0
	while not gone(shot) and shots < 6:
		pull(Vector3.FORWARD)
		shots += 1
		await frames(8)
	check(gone(shot), "rounds break one (%d shots)" % shots)
	var knifed := prop("junk_crate", Vector3(0.0, 0.0, -1.1), 4)
	await physics_frame
	player.has_aim = true
	player.aim_point = Vector3(0.0, 0.0, -5.0)
	var before: float = knifed.health
	player.melee_strike()
	check(gone(knifed) or knifed.health < before, "a melee swing at one in front of you strikes it (%.0f to %.0f)" % [before, knifed.health if is_instance_valid(knifed) else 0.0])
	player.has_aim = false
	await _clear()


# --- Hazards --------------------------------------------------------------------------------------------

func _hazards() -> void:
	section("Hazards: each hurts whoever stands in it while it's on, puts its status on, and warns first")
	await ensure_player()
	var kinds: Array = room_props.hazards().keys()
	var made := {}
	var standing := {}
	var hits := {}
	var phases := {}
	var looks := {}
	for i in kinds.size():
		var id: String = kinds[i]
		var hazard: Node3D = hazard_script.new()
		hazard.kind = id
		hazard.offset = 0.0
		hazard.position = Vector3(-30.0 + i * 8.0, 0.0, 40.0)
		arena.add_child(hazard)
		made[id] = hazard
		var actor: Node3D = sponge(hazard.position)
		standing[id] = actor
		hits[id] = []
		phases[id] = []
		looks[id] = {}
	# The player stands in the fire, a Scav with its AI in the toxic puddle (the AI alike).
	var bot: Node3D = load(BOT_SCENE).instantiate()
	bot.profile = load("res://data/bots/scav.tres")
	bot.position = made.toxic.position + Vector3(0.6, 0.0, 0.0)
	arena.add_child(bot)
	bot.ai_enabled = false
	place(player, made.fire.position + Vector3(0.0, 0.0, 0.7))
	for id: String in kinds:  # Before their first tick: [the tick, who, whether its status went on named after it].
		var list: Array = hits[id]
		var phase_list: Array = phases[id]
		var status := str(room_props.hazard(id).hit.status)
		var named := str(room_props.hazard(id).name)
		made[id].hit_actor.connect(func(actor: Node) -> void:
			list.append([phase_list.size(), actor, actor.statuses.has(status) and str(actor.statuses.active[status].get("origin", "")) == named]))
	var longest := 0.0
	for id: String in kinds:
		var cycle: Dictionary = made[id].cycle()
		longest = maxf(longest, float(cycle.get("off", 0.0)) + float(cycle.get("tell", 0.0)) + float(cycle.get("on", 2.5)))
	for tick in int((longest + 1.0) * 60.0):
		await physics_frame
		for id: String in kinds:
			var hazard: Node3D = made[id]
			phases[id].append(hazard.phase)
			var look: Dictionary = looks[id]
			var strength: float = hazard._floor_material.get_shader_parameter("strength")
			look[hazard.phase] = strength
			if hazard._spikes:
				look["spike_%d" % hazard.phase] = maxf(float(look.get("spike_%d" % hazard.phase, 0.0)), hazard.spike_rise)
	for id: String in kinds:
		var hazard: Node3D = made[id]
		var entry: Dictionary = room_props.hazard(id)
		var every: float = entry.hit.every
		var phase_list: Array = phases[id]
		var mine: Array = (hits[id] as Array).filter(func(hit: Array) -> bool: return hit[1] == standing[id])
		var off_hits: Array = mine.filter(func(hit: Array) -> bool: return int(hit[0]) >= phase_list.size() or phase_list[int(hit[0])] != 2)
		var first_on := phase_list.find(2)
		var spacing_ok := true
		for i in range(1, mine.size()):
			var apart := (int(mine[i][0]) - int(mine[i - 1][0])) / 60.0
			spacing_ok = spacing_ok and apart >= every - 0.02
		var status := str(entry.hit.status)
		var label := "%s (%s)" % [entry.name, id]
		check(not mine.is_empty() and off_hits.is_empty() and int(mine[0][0]) - first_on <= 8 and spacing_ok,
			"%s: hits whoever stands in it as it comes on (%d ticks after) and every %.1f s while on, never while off or warning (%d hits, %d off)"
			% [label, int(mine[0][0]) - first_on if not mine.is_empty() else -1, every, mine.size(), off_hits.size()])
		check(not mine.is_empty() and mine.all(func(hit: Array) -> bool: return hit[2]), "%s: puts %s on them each time, named after it (for the death screen)" % [label, status])
		if not hazard.cycle().is_empty():
			var look: Dictionary = looks[id]
			check(phase_list.has(0) and phase_list.has(1) and phase_list.find(1) < first_on and float(look.get(1, 0.0)) > float(look.get(0, 0.0)) and float(look.get(2, 0.0)) > float(look.get(1, 0.0)),
				"%s: off, then a tell (it brightens: %.2f, %.2f, %.2f) before it's on" % [label, float(look.get(0, 0.0)), float(look.get(1, 0.0)), float(look.get(2, 0.0))])
			if hazard._spikes:
				check(float(look.get("spike_1", 0.0)) > float(look.get("spike_0", 0.0)) and float(look.get("spike_2", 0.0)) > 0.9,
					"%s: the spikes poke up as the tell (%.2f of their height down, %.2f poking, %.2f up)" % [label, float(look.get("spike_0", 0.0)), float(look.get("spike_1", 0.0)), float(look.get("spike_2", 0.0))])
	check((hits.fire as Array).any(func(hit: Array) -> bool: return hit[1] == player and hit[2]), "the player in the fire burns")
	check((hits.toxic as Array).any(func(hit: Array) -> bool: return hit[1] == bot and hit[2]), "a Scav (a bot) in the toxic puddle is poisoned: the AI alike")
	# Off it, it doesn't touch you.
	var count_before: int = (hits.fire as Array).size()
	var fire_actor: Node3D = standing.fire
	place(fire_actor, made.fire.position + Vector3(0.0, 0.0, made.fire.half() + 0.3))
	place(player, made.fire.position + Vector3(0.0, 0.0, -made.fire.half() - 0.3))
	await wait(1.2)
	check((hits.fire as Array).size() == count_before, "a step out of it and it doesn't touch you")
	var death_screen: GDScript = load("res://scripts/ui/death_screen.gd")
	var lines: Array = death_screen.describe({"kind": "hazard", "weapon": "Spike trap", "damage": 14.0, "part": 5})
	check(lines[0] == "Killed by a spike trap", "the death screen names it: %s" % [lines])
	bot.queue_free()
	await _clear()


# --- The budget -----------------------------------------------------------------------------------

func _budget() -> void:
	var table: GDScript = load("res://scripts/data/projectile_table.gd")
	section("The budget with props and hazards: 400 rounds among 48 props and 16 hazards cost at most %.1fx rounds among plain cover" % table.effects_ratio())
	await hold_gun()
	var with_them := Node3D.new()
	var plain := Node3D.new()
	var kinds: Array = room_props.hazards().keys()
	for i in 48:
		var angle := i * TAU / 48.0
		var at := Vector3(cos(angle), 0.0, sin(angle)) * (6.0 + (i % 3) * 2.5)
		var kind := "barrel" if i % 2 == 0 else "junk_crate"
		var made: Node3D = prop_script.new()
		made.kind = kind
		made.position = at
		with_them.add_child(made)
		var box: Node3D = load(COVER_BOX).new()
		box.size = room_props.size_of(kind)
		box.cover_material = 2 if kind == "barrel" else 0
		box.position = at + Vector3.UP * box.size.y / 2.0
		plain.add_child(box)
	for i in 16:
		var hazard: Node3D = hazard_script.new()
		hazard.kind = kinds[i % kinds.size()]
		hazard.offset = i * 0.37
		hazard.position = Vector3(cos(i * TAU / 16.0 + 0.1), 0.0, sin(i * TAU / 16.0 + 0.1)) * 16.0
		with_them.add_child(hazard)
	for i in 16:
		sponge(Vector3(cos(i * TAU / 16.0 + 0.1), 0.0, sin(i * TAU / 16.0 + 0.1)) * 16.0)
	for i in 10:
		var outer := wall(Vector3(cos(i * TAU / 10.0), 0.0, sin(i * TAU / 10.0)) * 22.0, Vector3(14.0, 3.0, 0.6))
		outer.rotation.y = -i * TAU / 10.0 + PI / 2.0
	arena.add_child(with_them)
	await physics_frame
	for made in with_them.get_children():
		if made.has_method("take_damage"):
			made.health = 1.0e12  # They stand through the timing (every hit still flashes them).
	arena.remove_child(with_them)
	var budget: int = table.budget()
	var fx: Dictionary = modules.for_rounds(modules.combine([]))
	var hazard_time := {"last": 0}
	var timed_hazards := func(_i: int) -> int:  # The hazards' own update, counted with the tick (a tick late).
		var spent: int = hazard_script.spent_usec - int(hazard_time.last)
		hazard_time.last = hazard_script.spent_usec
		return spent
	var busy: Array = []
	var bare: Array = []
	var fewest := budget
	for w in BUDGET_WINDOWS * 2:
		var on := w % 2 == 0
		projectiles.clear()
		if on:
			if plain.get_parent():
				arena.remove_child(plain)
			arena.add_child(with_them)
		else:
			if with_them.get_parent():
				arena.remove_child(with_them)
			arena.add_child(plain)
		await physics_frame
		hazard_time.last = hazard_script.spent_usec
		var fire := func(fired: int) -> void:
			var direction := Vector3.FORWARD.rotated(Vector3.UP, fired * 2.39996)
			var shot: RefCounted = projectiles.fire(player, origin() + direction * 0.4, direction, player.weapon.ammo, origin(), player.weapon.data, 1.0, false)
			projectiles.arm(shot, fx, Color.TRANSPARENT)
			shot.reach = 400.0
		var window: Dictionary = await steady_ticks(projectiles, budget, fire, timed_hazards if on else Callable())
		if on:
			busy.append(window.ticks)
			fewest = mini(fewest, window.fewest)
		else:
			bare.append(window.ticks)
	check(fewest >= budget / 2, "at least %d rounds in flight after every tick timed (of %d)" % [fewest, budget])
	check_effects_cost(busy, bare, table.effects_ratio(), "400 rounds among props and hazards (the hazards' own update counted in)")
	var per_tick: float = float(hazard_script.spent_usec) / maxf(float(hazard_script.ticks), 1.0)
	print("  (a hazard's update: %.1f us a tick on average)" % per_tick)
	projectiles.clear()
	if with_them.get_parent():
		arena.remove_child(with_them)
	with_them.free()
	plain.queue_free()
	await _clear()


# --- Built floors ----------------------------------------------------------------------------------------

func _build_level(run_seed: int, floor_number: int) -> Node3D:
	gs.raid = {"seed": run_seed, "floor": floor_number, "floor_side": "pmc"}
	var level: Node3D = load(SCENE).instantiate()
	root.add_child(level)
	for bot in level.get_tree().get_nodes_in_group("bots"):
		bot.ai_enabled = false
	var map := level.get_world_3d().navigation_map
	var arrival: Vector3 = level.plan.cell_centre(level.plan.rooms[1].origin)
	for i in 600:  # Until the navigation map has this floor's mesh (its sync runs on a thread).
		await physics_frame
		if NavigationServer3D.map_get_iteration_id(map) > 0 and NavigationServer3D.map_get_closest_point_owner(map, arrival) == level.get_node("Navigation").get_rid():
			break
	return level


func _free_level(level: Node) -> void:
	projectiles.clear()
	level.queue_free()
	await process_frame
	await process_frame


## The flat box a prop stands on (turned with it).
func _prop_rect(made: Node3D) -> Rect2:
	var size: Vector3 = room_props.size_of(made.kind)
	var turned := absf(sin(made.rotation.y)) > 0.5
	var extent := Vector2(size.z, size.x) / 2.0 if turned else Vector2(size.x, size.z) / 2.0
	return Rect2(Vector2(made.global_position.x, made.global_position.z) - extent, extent * 2.0)


func _hazard_rect(hazard: Node3D) -> Rect2:
	var half: float = hazard.half()
	return Rect2(Vector2(hazard.global_position.x, hazard.global_position.z) - Vector2.ONE * half, Vector2.ONE * half * 2.0)


static func _gap(rect: Rect2, point: Vector3) -> float:
	return Vector2(maxf(maxf(rect.position.x - point.x, point.x - rect.end.x), 0.0), maxf(maxf(rect.position.y - point.z, point.z - rect.end.y), 0.0)).length()


func _floors() -> void:
	section("On built floors: every room's props and flippable cover, hazards in their places, kept clear, gone round")
	var cross: float = room_props.clear("cross", 1.5)
	var no_props: Array[String] = []
	var no_flip: Array[String] = []
	var early: Array[String] = []
	var wrong_room: Array[String] = []
	var on_cross: Array[String] = []
	var crowding: Array[String] = []
	var on_decks: Array[String] = []
	var spawn_in: Array[String] = []
	var not_carved: Array[String] = []
	var through: Array[String] = []
	var pmc_in_combat: Array[String] = []
	var paths := 0
	var prop_total := 0
	var hazard_total := 0
	var spread_checked := 0
	var spread_in: Array[String] = []
	for run_seed: int in BUILT_SEEDS:
		for floor_number in range(1, 13):
			var level := await _build_level(run_seed, floor_number)
			var plan: RefCounted = level.plan
			var map := level.get_world_3d().navigation_map
			var builder: RefCounted = level.builder
			var flips: Array = level.find_children("*", "FlipCover", true, false)
			var where := "seed %d floor %d" % [run_seed, floor_number]
			var starts: Array = level.find_children("PmcStart*", "", true, false)
			for start: Node3D in starts:
				for room: Node in level.rooms:
					if room.contains(start.global_position) and room.room.type == "combat":
						pmc_in_combat.append("%s room %d" % [where, room.id()])
			for room: Node in level.rooms:
				var type: String = room.room.type
				var label := "%s room %d %s (%s)" % [where, room.id(), type, plan.rooms[room.id()].template_name]
				prop_total += room.props.size()
				hazard_total += room.hazards.size()
				if room.props.is_empty():
					no_props.append(label)
				if flip.room_minimum(type) > 0 and not flips.any(func(cover: Node3D) -> bool: return room.contains(cover.global_position)):
					no_flip.append(label)
				if not room.hazards.is_empty() and type in ["start", "secret"]:
					wrong_room.append(label)
				# What they keep clear of: the reward, the pad, the starts, the doorways, the decks and ramps.
				var keep: Array[Vector3] = [plan.room_centre(room.id())]
				if room.fight:
					keep.append(room.fight.reward_spot())
				if room.teleporter:
					keep.append(room.teleporter.global_position)
				for start: Node3D in starts:
					if room.contains(start.global_position):
						keep.append(start.global_position)
				if builder.arrival and room.contains(builder.arrival.global_position):
					keep.append(builder.arrival.global_position)
				for door: Node3D in room.doors:
					keep.append(door.global_position)
				var decks: Array[Rect2] = []
				var template: Node = level.find_child("Template%d" % room.id(), true, false)
				if template:
					for node in template.find_children("*", "RaisedPlatform", true, false) + template.find_children("*", "PlatformRamp", true, false):
						var foot: Rect2 = node.footprint()
						decks.append(Rect2(foot.position + Vector2(template.global_position.x, template.global_position.z), foot.size))
				var rects: Array[Rect2] = []
				for made: Node3D in room.props:
					rects.append(_prop_rect(made))
				for hazard: Node3D in room.hazards:
					rects.append(_hazard_rect(hazard))
					if not room_props.hazard_on(hazard.kind, floor_number):
						early.append("%s: %s" % [label, hazard.kind])
				for rect in rects:
					var centre := rect.get_center()
					var cell: Vector2 = Vector2(roundf(centre.x / plan.cell), roundf(centre.y / plan.cell)) * plan.cell
					var offset: Vector2 = centre - cell
					if absf(offset.x) - rect.size.x / 2.0 < cross - 0.01 or absf(offset.y) - rect.size.y / 2.0 < cross - 0.01 \
							or not room.contains(Vector3(centre.x, 0.0, centre.y)):
						on_cross.append("%s at %s" % [label, centre])
					for point in keep:
						if _gap(rect, point) < 1.0:
							crowding.append("%s at %s, %.2f m from %s" % [label, centre, _gap(rect, point), point])
					for deck in decks:
						if deck.intersects(rect):
							on_decks.append("%s at %s" % [label, centre])
				for point: Vector3 in room.enemy_points + keep:
					if room.in_hazard(point, 0.3):
						spawn_in.append("%s: %s" % [label, point])
				for hazard: Node3D in room.hazards:
					var centre: Vector3 = hazard.global_position
					var closest := NavigationServer3D.map_get_closest_point(map, centre + Vector3.UP * 0.3)
					if hazard.covers(Vector3(closest.x, centre.y, closest.z), -0.05):
						not_carved.append("%s: %s at %s" % [label, hazard.kind, centre])
					for along: Vector3 in [Vector3.RIGHT, Vector3.BACK]:
						var from := NavigationServer3D.map_get_closest_point(map, centre + along * (hazard.half() + 1.2))
						var to := NavigationServer3D.map_get_closest_point(map, centre - along * (hazard.half() + 1.2))
						if Vector2(from.x - centre.x, from.z - centre.z).length() > hazard.half() + 2.2 or Vector2(to.x - centre.x, to.z - centre.z).length() > hazard.half() + 2.2:
							continue
						var path := NavigationServer3D.map_get_path(map, from, to, true)
						if path.is_empty():
							continue
						paths += 1
						for i in range(1, path.size()):
							for step in 20:
								var at: Vector3 = path[i - 1].lerp(path[i], step / 20.0)
								if hazard.covers(Vector3(at.x, centre.y, at.z), -0.05):
									through.append("%s: %s at %s" % [label, hazard.kind, centre])
									break
				if room.fight and not room.hazards.is_empty() and spread_checked < 6:  # Its extra spawn spots, never in one.
					var counts: Array[int] = []
					for zone in room.zones:
						counts.append(zone.count)
						zone.count = 30
					var before: int = room.enemy_points.size()
					room.fight._add_spots(room.zones, Vector3.INF, 3.0)
					var added: Array = room.enemy_points.slice(before)
					spread_checked += 1 if not added.is_empty() else 0
					for point: Vector3 in added:
						if room.in_hazard(point, 0.5):
							spread_in.append("%s: %s" % [label, point])
					for i in counts.size():
						room.zones[i].count = counts[i]
			if floor_number < room_props.first_hazard_floor() and not builder.hazards.is_empty():
				early.append("%s: %d hazards" % [where, builder.hazards.size()])
			await _free_level(level)
	check(no_props.is_empty(), "every room has destructible props (%d on %d floors): %s" % [prop_total, BUILT_SEEDS.size() * 12, no_props.slice(0, 4)])
	check(no_flip.is_empty(), "every room but Secret and Boss has a table or crate to flip (flip_cover.json rooms): %s" % [no_flip.slice(0, 4)])
	check(early.is_empty() and hazard_total > 20, "hazards only from their floors (%d placed): %s" % [hazard_total, early.slice(0, 4)])
	check(wrong_room.is_empty(), "none in a Start or Secret room: %s" % [wrong_room.slice(0, 4)])
	check(on_cross.is_empty(), "props and hazards stand inside their rooms off every cell's clear cross (the way across, the doorways, the corridors' mouths): %s" % [on_cross.slice(0, 4)])
	check(crowding.is_empty(), "at least 1 m from the room's middle and reward, its teleporter pad, the starts and its doors: %s" % [crowding.slice(0, 4)])
	check(on_decks.is_empty(), "never on a deck or a ramp: %s" % [on_decks.slice(0, 4)])
	check(spawn_in.is_empty(), "no spawn marker, reward or start lies in a hazard: %s" % [spawn_in.slice(0, 4)])
	check(spread_checked >= 3 and spread_in.is_empty(), "a Combat room's extra spawn spots keep out of its hazards (%d rooms checked): %s" % [spread_checked, spread_in.slice(0, 4)])
	check(not_carved.is_empty(), "the AI's navigation mesh has a hole where each hazard is: %s" % [not_carved.slice(0, 4)])
	check(paths >= 20 and through.is_empty(), "and the AI's paths past one go round it (%d paths): %s" % [paths, through.slice(0, 4)])
	check(pmc_in_combat.is_empty(), "AI PMCs never start in a Combat room (they don't hold its doors): %s" % [pmc_in_combat.slice(0, 4)])


# --- Generation budget ------------------------------------------------------------------------------------

func _generation() -> void:
	section("The generation budget: floors with props and hazards build in at most %.1fx the time of floors without" % GENERATION_RATIO)
	var best := {}
	for window in 4:
		for on: bool in [true, false]:
			room_props.enabled = on if window % 2 == 0 else not on
			for floor_number: int in [1, 6, 12]:
				gs.raid = {"seed": 42, "floor": floor_number, "floor_side": "pmc"}
				var level: Node3D = load(SCENE).instantiate()
				root.add_child(level)
				var key := "%s_%d" % [room_props.enabled, floor_number]
				var total: int = level.generate_usec + level.setup_usec
				best[key] = mini(int(best.get(key, total)), total)
				await _free_level(level)
	room_props.enabled = true
	var with_them := 0
	var without := 0
	var parts: Array[String] = []
	for floor_number: int in [1, 6, 12]:
		with_them += int(best["true_%d" % floor_number])
		without += int(best["false_%d" % floor_number])
		parts.append("floor %d %.0f ms against %.0f" % [floor_number, best["true_%d" % floor_number] / 1000.0, best["false_%d" % floor_number] / 1000.0])
	var ratio := float(with_them) / maxf(float(without), 1.0)
	check(ratio <= GENERATION_RATIO, "laid out, built and set up with the navigation bake: %.2fx (%s; the quickest of 4 builds each)" % [ratio, ", ".join(parts)])
	check([1, 6, 12].all(func(n: int) -> bool: return int(best["true_%d" % n]) < 1500000), "and each still under 1.5 s")
