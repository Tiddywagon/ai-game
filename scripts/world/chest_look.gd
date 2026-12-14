class_name ChestLook
extends RefCounted
## How a loot room's center chest looks and sounds (DESIGN.md §5.6), by its tier's "look" and "sound" in
## loot_rooms.json (LootRooms): build() makes the chest, a base and a lid hinged at its back edge (the
## "Lid" node: open() swings it up), front to +Z (the camera's side), in the tier's style: planks (the
## brown Wooden crate), rivets (the gray riveted Iron chest), reinforced (the blue Steel chest with
## silver corners), latch (the purple Military chest with a padlocked latch and a lock light), gilded
## (dark wood with orange-gold trim and a glowing gem) or vault (the black-and-gold Black Vault, glowing).
## item_model() is the special weapon or relic it holds (SpecialLook, RelicLook); silhouette() turns a
## model into a dark shape with a pale rim (what floats over a shut chest); beam() is the rarity-coloured
## light beam that shoots up when the item pops out; sound() mixes a tier's parts into one clip
## (SpecialSounds blocks with "at" seconds), made once.

const LID := "Lid"
const INSIDE := "Inside"
const LOCK_LIGHT := "LockLight"
const AURA := "Aura"
const LOCKED_GLOW := Color(1.0, 0.25, 0.2)
const OPEN_GLOW := Color(0.3, 1.0, 0.45)
const SILHOUETTE := Color(0.03, 0.03, 0.04)
const RIM := Color(0.78, 0.8, 0.86)
## The beam's height and radius (metres).
const BEAM_HEIGHT := 9.0
const BEAM_RADIUS := 0.26

static var _sounds := {}
static var _silhouette: StandardMaterial3D


## Tier `tier_id`'s size [x, y, z] in metres.
static func size_of(tier_id: String) -> Vector3:
	var size: Array = PmcAi.dict(LootRooms.tier(tier_id).get("look")).get("size", [1.0, 0.6, 0.65])
	return Vector3(float(size[0]), float(size[1]), float(size[2])) if size.size() == 3 else Vector3(1.0, 0.6, 0.65)


## The height of the base (the lid is the rest).
static func base_height(tier_id: String) -> float:
	return size_of(tier_id).y * 0.62


## Tier `tier_id`'s look block {body, trim, glow, glow_amount, style, size, open}.
static func look_of(tier_id: String) -> Dictionary:
	return PmcAi.dict(LootRooms.tier(tier_id).get("look"))


## Tier `tier_id`'s opening: {"seconds", "angle" (degrees), "shake" (seconds before)}.
static func opening(tier_id: String) -> Dictionary:
	var open := PmcAi.dict(look_of(tier_id).get("open"))
	return {"seconds": PmcAi.number(open, "seconds", 0.6), "angle": PmcAi.number(open, "angle", 100.0), "shake": PmcAi.number(open, "shake", 0.0)}


static func color(tier_id: String, key: String, fallback := Color.GRAY) -> Color:
	return Color.from_string(str(look_of(tier_id).get(key, "")), fallback)


## The chest of tier `tier_id`, its bottom at y 0.
static func build(tier_id: String) -> Node3D:
	var look := look_of(tier_id)
	var size := size_of(tier_id)
	var style := str(look.get("style", "planks"))
	var body_color := color(tier_id, "body", Color(0.42, 0.27, 0.14))
	var trim_color := color(tier_id, "trim", Color(0.2, 0.2, 0.2))
	var glow_color := color(tier_id, "glow", Color.BLACK)
	var glow := PmcAi.number(look, "glow_amount", 0.0)
	var metal := style in ["rivets", "reinforced", "latch", "vault"]
	var body := _material(body_color, 0.55 if metal else 0.0, 0.5 if metal else 0.85)
	var trim := _material(trim_color, 0.8 if style in ["rivets", "reinforced", "gilded", "vault"] else 0.3, 0.35)
	var lit := _glow(glow_color, 1.6)
	var root := Node3D.new()
	root.name = "ChestLook"
	root.set_meta("tier", tier_id)
	var base_h := size.y * 0.62
	var lid_h := size.y - base_h
	var front := size.z / 2.0
	_box(root, Vector3(size.x, base_h, size.z), Vector3(0, base_h / 2.0, 0), body)
	var inside := _box(root, Vector3(size.x * 0.86, 0.012, size.z * 0.8), Vector3(0, base_h + 0.006, 0), _material(Color(0.03, 0.025, 0.03), 0.0, 1.0))
	inside.name = INSIDE
	var lid := Node3D.new()
	lid.name = LID
	lid.position = Vector3(0, base_h, -front)  # Hinged along the back edge.
	root.add_child(lid)
	_box(lid, Vector3(size.x, lid_h, size.z), Vector3(0, lid_h / 2.0, front), body)
	match style:
		"planks":
			for y in [0.34, 0.67]:  # Plank seams.
				_box(root, Vector3(size.x * 1.002, 0.016, 0.012), Vector3(0, base_h * y, front + 0.004), trim)
			for z in [0.25, 0.5, 0.75]:
				_box(lid, Vector3(size.x * 1.002, 0.012, 0.016), Vector3(0, lid_h + 0.004, size.z * z), trim)
			for x in [-1.0, 1.0]:  # Corner boards.
				_box(root, Vector3(0.07, base_h, 0.02), Vector3(x * (size.x / 2.0 - 0.035), base_h / 2.0, front + 0.01), trim)
				_box(lid, Vector3(0.07, lid_h, 0.02), Vector3(x * (size.x / 2.0 - 0.035), lid_h / 2.0, size.z + 0.01), trim)
			_box(root, Vector3(0.1, 0.12, 0.025), Vector3(0, base_h - 0.06, front + 0.014), _material(Color(0.36, 0.34, 0.3), 0.7, 0.5))  # The hasp.
		"rivets":
			var rivet := _material(trim_color.lightened(0.45), 0.9, 0.3)
			for x in [-0.3, 0.3]:  # Iron straps over the front and the lid, studded with rivets.
				_box(root, Vector3(0.09, base_h, 0.016), Vector3(x * size.x, base_h / 2.0, front + 0.008), trim)
				_box(lid, Vector3(0.09, lid_h, 0.016), Vector3(x * size.x, lid_h / 2.0, size.z + 0.008), trim)
				_box(lid, Vector3(0.09, 0.016, size.z), Vector3(x * size.x, lid_h + 0.008, front), trim)
				for y in [0.2, 0.5, 0.8]:
					_box(root, Vector3(0.035, 0.035, 0.02), Vector3(x * size.x, base_h * y, front + 0.018), rivet)
				for z in [0.2, 0.5, 0.8]:
					_box(lid, Vector3(0.035, 0.02, 0.035), Vector3(x * size.x, lid_h + 0.018, size.z * z), rivet)
			_box(root, Vector3(size.x * 1.01, 0.05, size.z * 1.01), Vector3(0, 0.025, 0), trim)  # The foot band.
			_box(root, Vector3(0.13, 0.14, 0.03), Vector3(0, base_h - 0.07, front + 0.016), trim)
		"reinforced":
			var silver := _material(trim_color, 0.9, 0.25)
			for x in [-1.0, 1.0]:  # Silver corner guards, top and bottom.
				for y in [0.06, base_h - 0.06]:
					_box(root, Vector3(0.14, 0.12, 0.03), Vector3(x * (size.x / 2.0 - 0.06), y, front + 0.012), silver)
				_box(lid, Vector3(0.14, lid_h * 0.9, 0.03), Vector3(x * (size.x / 2.0 - 0.06), lid_h / 2.0, size.z + 0.012), silver)
			_box(root, Vector3(size.x * 1.01, 0.08, size.z * 1.01), Vector3(0, base_h * 0.45, 0), silver)  # A thick band round it.
			_box(lid, Vector3(size.x * 0.5, 0.02, size.z * 0.55), Vector3(0, lid_h + 0.01, front), silver)  # The raised lid plate.
			_box(root, Vector3(size.x * 1.004, 0.014, size.z * 1.004), Vector3(0, base_h - 0.006, 0), lit if glow > 0.0 else silver)  # The seam glows.
			_box(root, Vector3(0.16, 0.12, 0.03), Vector3(0, base_h - 0.08, front + 0.02), silver)
		"latch":
			var dark := _material(trim_color, 0.6, 0.5)
			for x in [-1.0, 1.0]:  # Dark edge strips and side handles.
				_box(root, Vector3(0.06, base_h, 0.02), Vector3(x * (size.x / 2.0 - 0.03), base_h / 2.0, front + 0.01), dark)
				_box(lid, Vector3(0.06, lid_h, 0.02), Vector3(x * (size.x / 2.0 - 0.03), lid_h / 2.0, size.z + 0.01), dark)
				_box(root, Vector3(0.03, 0.06, 0.22), Vector3(x * (size.x / 2.0 + 0.02), base_h * 0.6, 0), dark)
			for x in [-0.32, 0.32]:  # Yellow stencil bars.
				_box(lid, Vector3(0.16, 0.012, 0.05), Vector3(x * size.x, lid_h + 0.005, size.z * 0.82), _material(Color(0.9, 0.75, 0.2), 0.0, 0.8))
			_box(root, Vector3(size.x * 1.004, 0.012, size.z * 1.004), Vector3(0, base_h - 0.005, 0), lit)  # The seam glows.
			_padlock(root, Vector3(0, base_h - 0.06, front + 0.02), dark, trim_color.lightened(0.5), 1.0)
		"gilded":
			var gold := _material(trim_color, 0.95, 0.2)
			for x in [-1.0, 1.0]:  # A gold frame round the front, gold corner caps.
				_box(root, Vector3(0.05, base_h, 0.02), Vector3(x * (size.x / 2.0 - 0.025), base_h / 2.0, front + 0.01), gold)
				_box(lid, Vector3(0.05, lid_h, 0.02), Vector3(x * (size.x / 2.0 - 0.025), lid_h / 2.0, size.z + 0.01), gold)
				_box(root, Vector3(0.1, 0.1, 0.1), Vector3(x * (size.x / 2.0 - 0.03), 0.05, front - 0.03), gold)
				_box(lid, Vector3(0.1, 0.06, 0.1), Vector3(x * (size.x / 2.0 - 0.03), lid_h, size.z - 0.03), gold)
			for y in [0.03, base_h - 0.025]:
				_box(root, Vector3(size.x * 1.01, 0.05, 0.02), Vector3(0, y, front + 0.01), gold)
			for z in [0.03, size.z - 0.03]:  # The lid's gold rim: a frame round its top.
				_box(lid, Vector3(size.x * 1.01, 0.03, 0.06), Vector3(0, lid_h + 0.005, z), gold)
			for x in [-1.0, 1.0]:
				_box(lid, Vector3(0.06, 0.03, size.z), Vector3(x * (size.x / 2.0 - 0.03), lid_h + 0.005, front), gold)
			var gem := MeshInstance3D.new()  # A glowing gem on the lid.
			var sphere := SphereMesh.new()
			sphere.radius = 0.07
			sphere.height = 0.1
			gem.mesh = sphere
			gem.material_override = _glow(glow_color, 2.2)
			gem.position = Vector3(0, lid_h + 0.03, front)
			lid.add_child(gem)
			_padlock(root, Vector3(0, base_h - 0.07, front + 0.02), gold, glow_color, 1.1)
		"vault":
			var gold := _material(trim_color, 0.95, 0.2)
			for y in [0.06, base_h * 0.5]:  # Gold bands.
				_box(root, Vector3(size.x * 1.012, 0.05, size.z * 1.012), Vector3(0, y, 0), gold)
			for x in [-1.0, 1.0]:
				_box(root, Vector3(0.06, base_h, 0.02), Vector3(x * (size.x / 2.0 - 0.03), base_h / 2.0, front + 0.012), gold)
				_box(lid, Vector3(0.06, lid_h, 0.02), Vector3(x * (size.x / 2.0 - 0.03), lid_h / 2.0, size.z + 0.012), gold)
				for z in [0.3, 0.7]:  # Glowing runes along the lid.
					_box(lid, Vector3(0.05, 0.01, 0.12), Vector3(x * size.x * 0.32, lid_h + 0.006, size.z * z), lit)
			_box(root, Vector3(size.x * 1.006, 0.018, size.z * 1.006), Vector3(0, base_h - 0.008, 0), lit)  # The seam glows gold.
			var dial := MeshInstance3D.new()  # The vault dial.
			var disc := CylinderMesh.new()
			disc.top_radius = 0.12
			disc.bottom_radius = 0.12
			disc.height = 0.04
			dial.mesh = disc
			dial.material_override = gold
			dial.rotation.x = PI / 2.0
			dial.position = Vector3(0, base_h * 0.68, front + 0.02)
			root.add_child(dial)
			_box(root, Vector3(0.05, 0.05, 0.02), Vector3(0, base_h * 0.68, front + 0.045), lit)
			var emblem := _box(lid, Vector3(0.16, 0.016, 0.16), Vector3(0, lid_h + 0.008, front), _glow(glow_color, 2.4))
			emblem.rotation.y = PI / 4.0  # A gold diamond.
	if glow > 0.0:
		var aura := OmniLight3D.new()
		aura.name = AURA
		aura.light_color = glow_color
		aura.light_energy = glow * 2.2
		aura.omni_range = 1.6 + glow * 1.6
		aura.position = Vector3(0, size.y + 0.25, front + 0.2)
		root.add_child(aura)
	return root


## Colours the lock light of a chest built by build() (if it has one): red locked, green open.
static func set_locked(chest: Node3D, locked: bool) -> void:
	var lamp := chest.find_child(LOCK_LIGHT, true, false) as MeshInstance3D
	if lamp:
		lamp.material_override = _glow(LOCKED_GLOW if locked else OPEN_GLOW, 2.0)


## A padlock hanging on the seam at `at`: body, shackle and a lock light.
static func _padlock(root: Node3D, at: Vector3, body: Material, shackle_color: Color, scale: float) -> void:
	_box(root, Vector3(0.22, 0.08, 0.03) * scale, at + Vector3(0, 0.06, 0), body)  # The latch plate.
	_box(root, Vector3(0.13, 0.12, 0.05) * scale, at + Vector3(0, -0.05, 0.02), body)
	var shackle := MeshInstance3D.new()
	var ring := TorusMesh.new()
	ring.inner_radius = 0.035 * scale
	ring.outer_radius = 0.05 * scale
	shackle.mesh = ring
	shackle.material_override = _material(shackle_color, 0.9, 0.3)
	shackle.rotation.x = PI / 2.0
	shackle.position = at + Vector3(0, 0.03, 0.03)
	root.add_child(shackle)
	var lamp := MeshInstance3D.new()
	lamp.name = LOCK_LIGHT
	var dot := SphereMesh.new()
	dot.radius = 0.022 * scale
	dot.height = 0.044 * scale
	lamp.mesh = dot
	lamp.material_override = _glow(LOCKED_GLOW, 2.0)
	lamp.position = at + Vector3(0, -0.04, 0.05)
	root.add_child(lamp)


## The model of center item `id` (`kind` "weapon": its SpecialLook lying sideways, its side to +Z;
## "relic": its RelicLook charm), centred on its origin.
static func item_model(kind: String, id: String) -> Node3D:
	var holder := Node3D.new()
	holder.name = "Item"
	if kind == "relic":
		if RelicTable.has(id):
			var charm := RelicLook.model(id)
			charm.scale = Vector3.ONE * RelicPickup.SCALE
			holder.add_child(charm)
		return holder
	var data := ItemDB.get_item(id) if ItemDB.has_item(id) else null
	if data == null:
		return holder
	var look := SpecialLook.of(data)
	var gun := SpecialLook.build(look, SpecialWeapons.color(data))
	var length := PmcAi.number(look, "length", 0.0)
	if length <= 0.0:
		length = float(SpecialLook.SHAPES.get(str(look.get("shape", "rifle")), SpecialLook.SHAPES.rifle)[2])
	var turn := Node3D.new()
	turn.rotation.y = PI / 2.0  # Along X, its side to the camera.
	turn.scale = Vector3.ONE * 1.35
	gun.position.z = -(SpecialLook.FRONT + length / 2.0)
	turn.add_child(gun)
	holder.add_child(turn)
	return holder


## Turns `model` into a silhouette: every mesh dark and unlit with a pale rim, its lights off.
static func silhouette(model: Node3D) -> void:
	if _silhouette == null:
		_silhouette = StandardMaterial3D.new()
		_silhouette.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_silhouette.albedo_color = SILHOUETTE
		var rim := StandardMaterial3D.new()
		rim.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		rim.albedo_color = RIM
		rim.cull_mode = BaseMaterial3D.CULL_FRONT
		rim.grow = true
		rim.grow_amount = 0.018
		_silhouette.next_pass = rim
	for node in model.find_children("*", "", true, false):
		if node is MeshInstance3D:
			(node as MeshInstance3D).material_override = _silhouette
		elif node is Light3D:
			(node as Light3D).visible = false


## A beam of `tint` light from `at` (world) under `parent`, standing `seconds` then fading.
static func beam(parent: Node, at: Vector3, tint: Color, seconds: float) -> Node3D:
	var root := Node3D.new()
	root.name = "Beam"
	parent.add_child(root)
	root.global_position = at
	var column := MeshInstance3D.new()
	column.name = "Column"
	var shape := CylinderMesh.new()
	shape.top_radius = BEAM_RADIUS * 0.6
	shape.bottom_radius = BEAM_RADIUS
	shape.height = BEAM_HEIGHT
	shape.cap_top = false
	shape.cap_bottom = false
	column.mesh = shape
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.albedo_color = Color(tint, 0.75)
	column.material_override = material
	column.position.y = BEAM_HEIGHT / 2.0
	column.scale = Vector3(1.0, 0.05, 1.0)
	root.add_child(column)
	var core := MeshInstance3D.new()  # A bright core inside it.
	var thin := CylinderMesh.new()
	thin.top_radius = BEAM_RADIUS * 0.2
	thin.bottom_radius = BEAM_RADIUS * 0.3
	thin.height = BEAM_HEIGHT
	core.mesh = thin
	var bright := material.duplicate() as StandardMaterial3D
	bright.albedo_color = Color(tint.lightened(0.6), 0.9)
	core.material_override = bright
	column.add_child(core)
	core.position = Vector3.ZERO
	var light := OmniLight3D.new()
	light.name = "Light"
	light.light_color = tint
	light.light_energy = 4.0
	light.omni_range = 5.0
	light.position.y = 1.2
	root.add_child(light)
	var tween := root.create_tween()
	tween.tween_property(column, "scale:y", 1.0, 0.25).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_interval(maxf(seconds, 0.1))
	tween.tween_property(material, "albedo_color:a", 0.0, 0.8)
	tween.parallel().tween_property(bright, "albedo_color:a", 0.0, 0.8)
	tween.parallel().tween_property(light, "light_energy", 0.0, 0.8)
	tween.tween_callback(root.queue_free)
	return root


## The clip of sound `parts` (SpecialSounds blocks, each with "at": seconds into the clip), made once.
static func sound(parts: Array) -> AudioStreamWAV:
	var key := JSON.stringify(parts)
	if _sounds.has(key):
		return _sounds[key]
	var mixed := PackedFloat32Array()
	for part_value: Variant in parts:
		var part := PmcAi.dict(part_value)
		var start := int(maxf(PmcAi.number(part, "at", 0.0), 0.0) * SpecialSounds.RATE)
		var samples := SpecialSounds.samples(part)
		if mixed.size() < start + samples.size():
			mixed.resize(start + samples.size())  # (New samples are 0.)
		for i in samples.size():
			mixed[start + i] += samples[i] * 0.8
	_sounds[key] = SpecialSounds.wav(mixed)
	return _sounds[key]


## Tier `tier_id`'s opening sound.
static func tier_sound(tier_id: String) -> AudioStreamWAV:
	var parts: Variant = LootRooms.tier(tier_id).get("sound")
	return sound(parts if parts is Array else [])


## Plays `stream` at `node` (a one-shot player that frees itself).
static func play(node: Node3D, stream: AudioStream) -> void:
	if node == null or not node.is_inside_tree() or stream == null:
		return
	var player := AudioStreamPlayer3D.new()
	player.stream = stream
	player.bus = &"Effects"
	player.unit_size = 8.0
	player.max_distance = 40.0
	node.add_child(player)
	player.finished.connect(player.queue_free)
	player.play()


static func _box(parent: Node3D, size: Vector3, at: Vector3, material: Material) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	mesh.position = at
	mesh.material_override = material
	parent.add_child(mesh)
	return mesh


static func _material(albedo: Color, metallic: float, roughness: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = albedo
	material.metallic = metallic
	material.roughness = roughness
	return material


static func _glow(tint: Color, energy: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = tint
	material.emission_enabled = true
	material.emission = tint
	material.emission_energy_multiplier = energy
	return material
