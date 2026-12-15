class_name CenterChest
extends Node3D
## A loot room's center chest (DESIGN.md §5.6): on a lit pedestal in the middle of the room, a chest of the
## room's tier (ChestLook; LootRooms: the tier and twist are the room's, rolled from the floor's seed)
## holding exactly one special weapon or relic (LootRooms.center(), rolled when the floor is entered, for
## the guns in your weapon slots and the Relic bar then: set_roll()). The item floats over the shut chest
## as a dark silhouette. F opens it: the chest shakes (the heavier tiers), the lid swings up with the
## tier's sound, a beam in the item's rarity colour shoots up and the item pops out to float over the open
## chest, in colour: a special weapon (LootPickup, marked from_chest for the Gold Tooth) or a relic
## (RelicPickup), taken with F like any other.
## Locks (loot_rooms.json locks): a Military or Gilded chest opens with a lockpick (one pick, tried first),
## the floor's key (LootRooms.floor_key(), one use) or its lock shot off (your rounds only, the tier's
## lock_health of damage; LootRooms.shot_destroys(): a seeded chance the item is wrecked with it); a Black
## Vault stays sealed until the floor's boss is dead. A label over a locked or sealed chest says what opens
## it once you're close.
## Twists (LootRooms.twist_of()): a pick-one-of-two room has two open pedestals instead of a chest, a
## special weapon on one and a relic on the other, in colour, each labelled with the synergies it would
## make with what you hold (and lighting them on the HUD's Relic bar while it's in reach: synergy_needs());
## taking one, the other fades away. A mimic's chest looks like any other but for a twitch of its lid: F
## (or a shot) springs it into an enemy (a Bot of the mimic profile in the chest's shape, chomping) that
## drops the item, with its beam, when it dies. A cursed chest (a dark violet aura and ring) holds an item
## rolled a tier higher and brings an elite wave of boss guards through the room's doors when it opens.
## Bots leave all of it alone.

signal opened
## The item came out (`kind` "weapon" or "relic"; "" when the shot wrecked it).
signal popped(kind: String, id: String)
## The item was taken (or the other pedestal's was: this one is gone).
signal taken

const META := &"center_chest"
const REACH := 1.9
## Metres from the chest within which its label shows.
const LABEL_RANGE := 7.0
## Metres over the floating item where its label's title ends and its note begins.
const LABEL_HEIGHT := 0.95
## Pick-one-of-two: how far each pedestal stands from the marker, along its X.
const PAIR_SPREAD := 1.4
## How far (in label pixels) a pick-two pedestal's words reach past its middle, toward the other one.
const SIDE_LABEL_INSET := 40.0
const FACE_TILT := 55.0
## Metres more a relic floats (its charm is round, a gun lies flat).
const RELIC_LIFT := 0.3
const SWAY := 25.0
const CURSE_COLOR := Color(0.55, 0.15, 0.85)
const ANNOUNCE_COLOR := Color(0.75, 0.45, 1.0)
const BOT_SCENE := preload("res://scenes/actors/bot.tscn")
const GUARD_PROFILE := preload("res://data/bots/guard.tres")

## The room's tier and twist ("", "pick_two", "mimic", "cursed"), its room and which pedestal it is.
var tier_id := "wooden"
var twist := ""
var room_id := -1
var index := 0
var floor_number := 1
## Its roll (set_roll()): "weapon" or "relic", the item, its rarity, and the tier it rolled as.
var kind := ""
var item_id := ""
var rarity := 0
var rolled_tier := ""
## What you held when it was rolled, and the synergies its item would make with it.
var held := {}
var synergies: Array[String] = []
## A key-locked chest's floor key, and whether shooting its lock off wrecks the item (seeded).
var floor_key := ""
var wrecks_if_shot := false
var boss_spawn: BossSpawn
## The other pedestal of a pick-one-of-two room.
var partner: CenterChest
var level: Node
var room: FloorRoom
## "closed", "opening", "open" (the item out), "taken", "gone" (the other pedestal's was taken),
## "wrecked" (shot open, the item destroyed) or "mimic" (sprung).
var state := "closed"
var unlocked := false
var lock_damage := 0.0
## The item once it's out (LootPickup or RelicPickup), the mimic once sprung, the cursed wave.
var pickup: Node3D
var mimic: Bot
var wave: Array[Bot] = []
## How it was opened: "" (F), "lockpick", "key", "shot", "boss" (a Black Vault after the boss).
var opened_by := ""

var _chest: Node3D
var _float: Node3D
var _float_y := 1.5
var _float_base := 1.5
var _label: Label3D
var _note: Label3D
var _curse: Node3D
var _time := 0.0
var _viewer: Player
var _sealed_said := false


func _ready() -> void:
	add_to_group("interactables")
	add_to_group("center_chests")
	set_meta("bots_skip", true)
	_time = float(index) * 1.7
	_build()
	if item_id != "":
		_build_float()
	_refresh_label()


## Its item: `roll` from LootRooms.center(), for `held_now` (LootRooms.held_of()).
func set_roll(roll: Dictionary, held_now := {}) -> void:
	kind = str(roll.get("kind", ""))
	item_id = str(roll.get("id", ""))
	rolled_tier = str(roll.get("tier", tier_id))
	rarity = item_rarity(kind, item_id, int(roll.get("rarity", 0)))
	held = held_now
	synergies = LootRooms.synergies_with(kind, item_id, held) if item_id != "" else [] as Array[String]
	if is_inside_tree():
		_build_float()
		_refresh_label()


## The rarity center item `id` is (`fallback` if it's unknown).
static func item_rarity(item_kind: String, id: String, fallback := 0) -> int:
	if item_kind == "relic":
		return RelicTable.rarity_of(id) if RelicTable.has(id) else fallback
	return ItemDB.get_item(id).rarity if ItemDB.has_item(id) else fallback


func lock() -> String:
	return "" if twist == "pick_two" else LootRooms.lock_of(tier_id)


## True while a Black Vault's boss lives.
func sealed() -> bool:
	if lock() != "boss":
		return false
	var boss := boss_spawn.boss if boss_spawn and is_instance_valid(boss_spawn) else null
	return boss != null and is_instance_valid(boss) and not boss.is_dead


## True while a Military or Gilded chest's lock holds.
func locked() -> bool:
	return lock() == "key" and not unlocked


func is_pedestal() -> bool:
	return twist == "pick_two"


## The item's name ("Splitter AR", "Hot Lead").
func item_name() -> String:
	return LootRooms.item_name(kind, item_id)


## The hover highlight (DESIGN.md §6.10): the needs of the synergies its item is part of, for the Relic bar.
func synergy_needs() -> Array:
	if not is_pedestal() or state != "closed" or item_id == "":
		return []
	return SynergyTable.partners_of_relic(item_id) if kind == "relic" else SynergyTable.partners_of_gun(ItemDB.get_item(item_id))


## "★ Wildfire (with Hot Lead (relic))" for each synergy its item would make with what you hold.
func synergy_lines() -> Array[String]:
	var lines: Array[String] = []
	for id in synergies:
		var others: Array[String] = []
		for need: Dictionary in SynergyTable.get_synergy(id).get("parsed", []):
			var own := (str(need.kind) == "relic" and str(need.id) == item_id) if kind == "relic" \
				else (ItemDB.has_item(item_id) and SynergyTable.gun_meets(need, ItemDB.get_item(item_id)))
			if not own:
				others.append(SynergyTable.need_text(need))
		lines.append("★ %s (with %s)" % [SynergyTable.name_of(id), ", ".join(others)])
	return lines


# --- Looks -------------------------------------------------------------------------------------------------

func _build() -> void:
	var stand := LootRooms.pedestal()
	var height := PmcAi.number(stand, "height", 0.35)
	var size := ChestLook.size_of(tier_id) if not is_pedestal() else Vector3(0.7, 0.0, 0.7)
	var foot := Vector2(size.x + 0.4, size.z + 0.4)
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color.from_string(str(stand.get("color", "#57534d")), Color.DIM_GRAY)
	stone.roughness = 0.95
	var top := StandardMaterial3D.new()
	top.albedo_color = Color.from_string(str(stand.get("top", "#7a756c")), Color.GRAY)
	top.roughness = 0.7
	var light_color := Color.from_string(str(stand.get("light", "#ffe9c4")), Color.WHITE)
	var base_height := height + (0.45 if is_pedestal() else 0.0)  # An open pedestal is a taller column.
	_mesh_box(self, "Pedestal", Vector3(foot.x, base_height, foot.y), Vector3(0, base_height / 2.0, 0), stone)
	_mesh_box(self, "PedestalTop", Vector3(foot.x + 0.1, 0.05, foot.y + 0.1), Vector3(0, base_height - 0.025, 0), top)
	var rim := StandardMaterial3D.new()  # A faint lit rim round the top.
	rim.albedo_color = light_color
	rim.emission_enabled = true
	rim.emission = light_color
	rim.emission_energy_multiplier = 0.6
	_mesh_box(self, "PedestalRim", Vector3(foot.x + 0.12, 0.02, foot.y + 0.12), Vector3(0, base_height - 0.06, 0), rim)
	var spot := SpotLight3D.new()
	spot.name = "Spot"
	spot.light_color = light_color
	spot.light_energy = PmcAi.number(stand, "light_energy", 2.6)
	spot.spot_range = 5.0
	spot.spot_angle = 26.0
	spot.position = Vector3(0, 3.6, 0.6)
	spot.rotation.x = -deg_to_rad(80.0)
	add_child(spot)
	if not is_pedestal():
		_chest = ChestLook.build(tier_id)
		_chest.position.y = base_height
		add_child(_chest)
		ChestLook.set_locked(_chest, locked())
	_float_base = base_height + (size.y if not is_pedestal() else 0.15) + PmcAi.number(stand, "float", 0.55)
	_float_y = _float_base
	if twist == "cursed":
		_build_curse(size, base_height)
	var body := StaticBody3D.new()
	body.name = "Body"
	body.collision_layer = 1  # World: blocks movement and bullets, baked into the navmesh.
	body.collision_mask = 0
	body.set_meta("cover_material", CoverBox.CoverMaterial.METAL)
	body.set_meta(META, self)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(foot.x, base_height + size.y, foot.y)
	shape.shape = box
	shape.position.y = box.size.y / 2.0
	body.add_child(shape)
	add_child(body)
	_label = _make_label("Label", 30, VERTICAL_ALIGNMENT_BOTTOM)
	_note = _make_label("Note", 22, VERTICAL_ALIGNMENT_TOP)


func _build_curse(size: Vector3, base_height: float) -> void:
	_curse = Node3D.new()
	_curse.name = "Curse"
	add_child(_curse)
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = maxf(size.x, size.z) * 0.62
	torus.outer_radius = torus.inner_radius + 0.05
	ring.mesh = torus
	var glow := StandardMaterial3D.new()
	glow.albedo_color = CURSE_COLOR
	glow.emission_enabled = true
	glow.emission = CURSE_COLOR
	glow.emission_energy_multiplier = 2.2
	ring.material_override = glow
	ring.position.y = base_height + size.y * 0.5
	_curse.add_child(ring)
	for i in 4:  # Dark wisps round it.
		var wisp := MeshInstance3D.new()
		var sphere := SphereMesh.new()
		sphere.radius = 0.06
		sphere.height = 0.12
		wisp.mesh = sphere
		wisp.material_override = glow
		var angle := TAU * i / 4.0
		wisp.position = Vector3(cos(angle), 0, sin(angle)) * (torus.inner_radius + 0.1) + Vector3(0, base_height + size.y + 0.1, 0)
		_curse.add_child(wisp)
	var aura := OmniLight3D.new()
	aura.light_color = CURSE_COLOR
	aura.light_energy = 1.6
	aura.omni_range = 3.0
	aura.position = Vector3(0, base_height + size.y + 0.3, 0.4)
	_curse.add_child(aura)


## The title sits on top of its anchor and the note hangs under it (`align`), both at one point over the item,
## so the camera's tilt never runs them into each other.
func _make_label(label_name: String, font_size: int, align: VerticalAlignment) -> Label3D:
	var label := Label3D.new()
	label.name = label_name
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.font_size = font_size
	label.pixel_size = 0.01
	label.outline_size = 10
	label.vertical_alignment = align
	label.position.y = _float_y + LABEL_HEIGHT
	label.visible = false
	add_child(label)
	return label


## The item floating over it: a silhouette over a shut chest, in colour over an open pedestal.
func _build_float() -> void:
	if _float:
		_float.queue_free()
		_float = null
	_float_y = _float_base + (RELIC_LIFT if kind == "relic" else 0.0)  # A charm hangs round its middle: clear of the lid.
	if _label:
		_label.position.y = _float_y + LABEL_HEIGHT
		_note.position.y = _float_y + LABEL_HEIGHT
	if item_id == "" or state != "closed":
		return
	_float = Node3D.new()
	_float.name = "Float"
	_float.position.y = _float_y
	add_child(_float)
	var model := ChestLook.item_model(kind, item_id)
	_float.add_child(model)
	if is_pedestal():
		var light := OmniLight3D.new()
		light.light_color = Palette.rarity_color(rarity)
		light.light_energy = 1.0
		light.omni_range = 1.8
		_float.add_child(light)
	else:
		ChestLook.silhouette(model)


func _refresh_label() -> void:
	if _label == null:
		return
	_label.text = ""
	_note.text = ""
	_label.modulate = Color.WHITE
	_note.modulate = RelicLook.SYNERGY_COLOR
	if state != "closed":
		return
	if is_pedestal():
		_label.text = "%s · %s" % [item_name(), Palette.RARITY_NAMES[rarity]]
		_label.modulate = Palette.rarity_color(rarity).lightened(0.2)
		_note.text = "\n".join(synergy_lines())
		_side_labels()
	elif sealed():
		_label.text = "SEALED"
		_label.modulate = ChestLook.color(tier_id, "trim", Color.GOLD)
		_note.text = "Kill the floor boss"
		_note.modulate = _label.modulate
	elif locked():
		_label.text = "LOCKED"
		_label.modulate = Color(1.0, 0.55, 0.45)
		_note.text = "Lockpick · %s · or shoot the lock" % _key_name()
		_note.modulate = Color(1.0, 0.8, 0.75)
	elif twist == "cursed":
		_label.text = "CURSED"
		_label.modulate = ANNOUNCE_COLOR
		_note.text = "A better item, and an elite wave"
		_note.modulate = ANNOUNCE_COLOR.lightened(0.3)


## The two pedestals of a pick-two stand close: each one's words go out to its own side, so they never overlap.
func _side_labels() -> void:
	if not is_instance_valid(partner) or not is_inside_tree() or not partner.is_inside_tree():
		return
	var left := global_position.x < partner.global_position.x  # The camera looks north: west is screen-left.
	for label: Label3D in [_label, _note]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if left else HORIZONTAL_ALIGNMENT_LEFT
		label.offset.x = SIDE_LABEL_INSET * (1.0 if left else -1.0)


func _key_name() -> String:
	return ItemDB.get_item(floor_key).display_name if ItemDB.has_item(floor_key) else "floor key"


func _process(delta: float) -> void:
	_time += delta
	if _float:
		_float.position.y = _float_y + sin(_time * 2.0) * 0.06
		_float.rotation = Vector3(deg_to_rad(-FACE_TILT), sin(_time * 1.2) * deg_to_rad(SWAY), 0.0)
	if _curse:
		_curse.rotation.y += delta * 0.8
	if twist == "mimic" and state == "closed" and _chest:  # Its tell: now and then the lid twitches.
		var lid := _chest.get_node(ChestLook.LID) as Node3D
		var phase := fmod(_time, 4.5)
		lid.rotation.x = -absf(sin(phase * 14.0)) * 0.09 if phase < 0.45 else 0.0
	if _label:
		var player := _viewer if _viewer and is_instance_valid(_viewer) else get_tree().get_first_node_in_group("player") as Player
		var near := player != null and _flat_distance(player.global_position) < LABEL_RANGE
		_label.visible = near and _label.text != ""
		_note.visible = near and _note.text != ""
		if lock() == "boss" and state == "closed" and not sealed() and not _sealed_said:
			_sealed_said = true
			_refresh_label()
			if boss_spawn:
				_announce("THE BLACK VAULT OPENS", "The floor's boss is dead")


func _flat_distance(at: Vector3) -> float:
	return Vector2(at.x - global_position.x, at.z - global_position.z).length()


# --- F ---------------------------------------------------------------------------------------------------

func interact_text() -> String:
	if is_pedestal():
		return "Take %s (the other one goes)" % item_name()
	if sealed():
		return "Sealed: kill the floor boss to open the Black Vault"
	if locked():
		var pick := _lockpick(_viewer)
		if pick:
			return "Pick the lock (%d pick%s left)" % [roundi(pick.charges), "" if roundi(pick.charges) == 1 else "s"]
		if _key(_viewer):
			return "Unlock with the %s" % _key_name()
		return "Locked: needs a lockpick, the %s or its lock shot off" % _key_name()
	return "Open the %s%s" % ["cursed " if twist == "cursed" else "", LootRooms.tier_name(tier_id)]


func interact_reach() -> float:
	return REACH


func can_interact(player: Player) -> bool:
	_viewer = player
	return state == "closed" and item_id != "" and not player.is_dead


func interact(player: Player) -> void:
	if state != "closed" or item_id == "" or player.is_dead:
		return
	if is_pedestal():
		_take_pedestal(player)
		return
	if sealed():
		player.action_blocked.emit("Sealed: the Black Vault opens once the floor's boss is dead")
		return
	if locked():
		var pick := _lockpick(player)
		var key := _key(player) if pick == null else null
		if pick == null and key == null:
			player.action_blocked.emit("Locked: needs a lockpick, the %s or its lock shot off" % _key_name())
			return
		var used: ItemInstance = pick if pick else key
		var left := Keys.use(used, player.inventory)
		unlocked = true
		opened_by = "lockpick" if pick else "key"
		ChestLook.set_locked(_chest, false)
		ChestLook.play(self, ChestLook.sound(LootRooms.lock_sound("unlock")))
		player.action_blocked.emit("%s: %s" % ["Lock picked" if pick else "Unlocked",
			("the %s is used up" % used.data.display_name) if left <= 0 else "%d %s left" % [left, ("pick" if left == 1 else "picks") if pick else ("use" if left == 1 else "uses")]])
	elif lock() == "boss":
		opened_by = "boss"
	if twist == "mimic":
		_spring(player)
		return
	open()


func _lockpick(player: Player) -> ItemInstance:
	return _carried(player, LootRooms.lockpick_id())


func _key(player: Player) -> ItemInstance:
	return _carried(player, floor_key) if floor_key != "" else null


func _carried(player: Player, id: String) -> ItemInstance:
	if player == null or player.inventory == null or id == "":
		return null
	for item in player.inventory.all_items():
		if item.data.id == id and item.charges > 0.0:
			return item
	return null


# --- Shooting the lock ----------------------------------------------------------------------------------

## A round struck it (Projectiles): yours wear a locked chest's lock down until it breaks (and spring a mimic).
func take_shot(damage: float, shooter: Node) -> void:
	if state != "closed" or not shooter is Player or damage <= 0.0:
		return
	if twist == "mimic":
		_spring(shooter as Player)
		return
	if not locked():
		return
	lock_damage += damage
	if lock_damage < LootRooms.lock_health(tier_id):
		return
	unlocked = true
	opened_by = "shot"
	ChestLook.set_locked(_chest, false)
	ChestLook.play(self, ChestLook.sound(LootRooms.lock_sound("break")))
	open(wrecks_if_shot)


# --- Opening -------------------------------------------------------------------------------------------

## Opens it: the shake, the lid, the sound, then the item pops out with its beam (or, `wrecked`, in pieces).
func open(wrecked := false) -> void:
	if state != "closed":
		return
	state = "opening"
	_refresh_label()
	var how := ChestLook.opening(tier_id)
	var tween := create_tween()
	var shake := float(how.shake)
	if shake > 0.0 and _chest:
		var steps := maxi(int(shake / 0.05), 1)
		for i in steps:
			tween.tween_property(_chest, "position:x", (0.03 if i % 2 == 0 else -0.03), 0.05)
		tween.tween_property(_chest, "position:x", 0.0, 0.03)
	var sound := ChestLook.tier_sound(tier_id)
	tween.tween_callback(func() -> void: ChestLook.play(self, sound))
	if twist == "cursed":
		var curse := ChestLook.sound(LootRooms.lock_sound("curse"))
		tween.tween_callback(func() -> void: ChestLook.play(self, curse))
	if _chest:
		var lid := _chest.get_node(ChestLook.LID) as Node3D
		tween.tween_property(lid, "rotation:x", -deg_to_rad(float(how.angle)), float(how.seconds)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_callback(_pop.bind(wrecked))


func _pop(wrecked: bool) -> void:
	state = "wrecked" if wrecked else "open"
	if _float:
		_float.queue_free()
		_float = null
	if wrecked:
		ChestLook.play(self, ChestLook.sound(LootRooms.lock_sound("wreck")))
		_puff(Color(0.25, 0.22, 0.2))
		var player := _viewer if _viewer and is_instance_valid(_viewer) else get_tree().get_first_node_in_group("player") as Player
		if player:
			player.action_blocked.emit("The shots wrecked the %s inside" % item_name())
		opened.emit()
		popped.emit("", "")
		return
	_drop_item(global_position + Vector3.UP * (_float_y - 0.6))
	if twist == "cursed":
		_curse_wave()
	opened.emit()


## The item out at `at` (world): its beam, then the pickup floating there.
func _drop_item(at: Vector3) -> void:
	var parent := get_parent()
	ChestLook.beam(parent, Vector3(at.x, global_position.y, at.z), Palette.rarity_color(rarity), LootRooms.beam_seconds())
	if kind == "relic":
		var relic := RelicPickup.drop(parent, item_id, at)
		relic.name = "CenterRelic%d_%d" % [room_id, index]
		relic.taken.connect(_on_taken, CONNECT_ONE_SHOT)
		pickup = relic
	else:
		var item := ItemInstance.create(item_id)
		if item == null:
			return
		item.from_chest = true  # Came out of a chest: a Gold Tooth's bonus (DESIGN.md §6.10).
		var loose := LootPickup.new()
		loose.name = "CenterWeapon%d_%d" % [room_id, index]
		loose.item = item
		loose.float_height = 0.6
		loose.set_meta("bots_skip", true)
		parent.add_child(loose)
		loose.global_position = at
		loose.tree_exiting.connect(_on_taken, CONNECT_ONE_SHOT)
		pickup = loose
	popped.emit(kind, item_id)


func _on_taken(_id := "") -> void:
	if state in ["open", "mimic", "closed"]:
		state = "taken"
	taken.emit()


## Pick-one-of-two: this one comes off its pedestal (into your bag or the Relic bar, else floating there to
## take) and the other fades away.
func _take_pedestal(player: Player) -> void:
	state = "open"
	if _float:
		_float.queue_free()
		_float = null
	_refresh_label()
	ChestLook.play(self, ChestLook.tier_sound(tier_id))
	_drop_item(global_position + Vector3.UP * (_float_y - 0.6))
	if partner and is_instance_valid(partner):
		partner.vanish()
	if pickup and is_instance_valid(pickup):
		pickup.interact(player)
	opened.emit()


## The other pedestal was taken: its item fades away.
func vanish() -> void:
	if state != "closed":
		return
	state = "gone"
	_refresh_label()
	if _float:
		var going := _float
		_float = null
		var tween := create_tween()
		tween.tween_property(going, "scale", Vector3.ONE * 0.01, 0.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
		tween.tween_callback(going.queue_free)
	_puff(Palette.rarity_color(rarity))
	taken.emit()


func _puff(tint: Color) -> void:
	var puff := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.35
	sphere.height = 0.7
	puff.mesh = sphere
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(tint, 0.6)
	puff.material_override = material
	puff.position.y = _float_y
	add_child(puff)
	var tween := puff.create_tween()
	tween.tween_property(puff, "scale", Vector3.ONE * 2.2, 0.6)
	tween.parallel().tween_property(material, "albedo_color:a", 0.0, 0.6)
	tween.tween_callback(puff.queue_free)


# --- The cursed chest's wave ---------------------------------------------------------------------------

## The elite wave (LootRooms.cursed_wave()): boss guards, tougher, through the room's doors, coming for you.
func _curse_wave() -> void:
	var rule := LootRooms.cursed_wave(floor_number)
	var profile: BotProfile = GUARD_PROFILE.duplicate()
	profile.health_multiplier *= float(rule.health)
	var zone := ScavZone.new()
	zone.name = "Cursed%d_%d" % [room_id, index]
	zone.zone_name = "Cursed wave"
	zone.profile = profile
	zone.count = int(rule.size)
	var plan: FloorPlan = level.plan if level and "plan" in level else null
	zone.spawn_seed = plan.seed_of(["cursed", room_id, index]) if plan else hash(["cursed", room_id, index])
	for point in _wave_points():
		var marker := Marker3D.new()
		marker.position = point
		zone.add_child(marker)
	var parent := room.get_parent() if room and room.get_parent() else get_parent()
	parent.add_child(zone)
	wave.assign(zone.spawned)
	for bot in wave:
		bot.title = "Cursed guard"
	_alert_wave.call_deferred()
	_announce("CURSED", "%d elite guards are coming" % wave.size())


## Just outside each of the room's doorways (else round the room's edge).
func _wave_points() -> Array[Vector3]:
	var points: Array[Vector3] = []
	var centre := room.global_position if room else global_position
	if room:
		for door in room.doors:
			if is_instance_valid(door):
				var out := door.global_position - centre
				out.y = 0.0
				points.append(door.global_position + out.normalized() * 2.5)
	if points.is_empty():
		for i in 4:
			var angle := TAU * i / 4.0 + PI / 4.0
			points.append(global_position + Vector3(cos(angle), 0, sin(angle)) * 3.5)
	return points


func _alert_wave() -> void:
	var player := get_tree().get_first_node_in_group("player") as Player
	if player == null:
		return
	for bot in wave:
		if is_instance_valid(bot) and not bot.is_dead:
			bot.provoke(player)
			bot.investigate(player.global_position, true)


func _announce(title: String, detail: String) -> void:
	var hud := level.get_node_or_null("HUD") if level else null
	if hud and hud.has_method("announce"):
		hud.announce(title, detail, ANNOUNCE_COLOR)


# --- The mimic -----------------------------------------------------------------------------------------

## The chest springs into an enemy: a Bot of the mimic profile (data/bots/mimic.tres, its kit from
## loot_rooms.json) in the chest's shape, chomping, after `player`. It drops the item when it dies.
func _spring(player: Player) -> void:
	if state != "closed":
		return
	state = "mimic"
	_refresh_label()
	if _float:
		_float.queue_free()
		_float = null
	var rule := LootRooms.twist("mimic")
	var bot: Bot = BOT_SCENE.instantiate()
	bot.name = "Mimic%d_%d" % [room_id, index]
	bot.profile = load(str(rule.get("profile", "res://data/bots/mimic.tres"))) as BotProfile
	bot.title = "Mimic"
	bot.weapon_id = str(rule.get("gun", "warden_870"))  # What it holds from the start: its kit's gun.
	bot.inventory = _mimic_kit(rule)
	var toward := (player.global_position - global_position) if player else Vector3.BACK
	toward.y = 0.0
	var parent := room.get_parent() if room and room.get_parent() else get_parent()
	parent.add_child(bot)
	bot.global_position = global_position + (toward.normalized() if toward.length() > 0.1 else Vector3.BACK) * 1.4
	var capsule := bot.get_node_or_null("Body/Capsule") as Node3D
	if capsule:
		capsule.visible = false
	var gun := bot.get_node_or_null("Body/Gun") as Node3D
	if gun:
		gun.visible = false
	var jaw := MimicJaw.new()
	jaw.name = "MimicJaw"
	jaw.bot = bot
	jaw.tier_id = tier_id
	(bot.get_node("Body") as Node3D).add_child(jaw)
	mimic = bot
	if _chest:
		_chest.visible = false
	ChestLook.play(self, ChestLook.tier_sound(tier_id))
	bot.died.connect(_on_mimic_died, CONNECT_ONE_SHOT)
	if player:
		bot.provoke(player)
		bot.investigate.call_deferred(player.global_position, true)
		player.action_blocked.emit("It's a mimic!")
	_announce("MIMIC", "The %s bites back" % LootRooms.tier_name(tier_id).to_lower())


static func _mimic_kit(rule: Dictionary) -> Inventory:
	var kit := Inventory.new()
	var gun_id := str(rule.get("gun", "warden_870"))
	var ammo := str(rule.get("ammo", "ammo_12ga_buck"))
	if ItemDB.has_item(gun_id):
		kit.equip("primary", Inventory.loaded_gun(gun_id, ammo, 100.0))
	if ItemDB.has_item(ammo):
		var rounds := int(rule.get("rounds", 24))
		while rounds > 0:
			var stack := ItemInstance.create(ammo, mini(rounds, ItemDB.get_item(ammo).max_stack))
			rounds -= stack.count
			if not kit.add(stack):
				break
	var melee := str(rule.get("melee", "hatchet"))
	if ItemDB.has_item(melee):
		kit.equip("melee", ItemInstance.create(melee))
	return kit


func _on_mimic_died() -> void:
	var at := mimic.global_position if mimic and is_instance_valid(mimic) else global_position
	_drop_item(Vector3(at.x, global_position.y + 0.9, at.z) + Vector3(0.6, 0.0, 0.3))
	_announce("MIMIC DOWN", "It dropped the %s" % item_name())


static func _mesh_box(parent: Node3D, box_name: String, size: Vector3, at: Vector3, material: Material) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	mesh.name = box_name
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	mesh.position = at
	mesh.material_override = material
	parent.add_child(mesh)
	return mesh


## A mimic's body: the chest it was, turned to face its target, its lid chomping (wide and still once it's
## dead), with glowing eyes and teeth in the gap.
class MimicJaw:
	extends Node3D

	var bot: Bot
	var tier_id := "wooden"
	var _lid: Node3D
	var _time := 0.0

	func _ready() -> void:
		var chest := ChestLook.build(tier_id)
		chest.rotation.y = PI  # The body faces -Z; the chest's front is +Z.
		chest.position.y = 0.05
		add_child(chest)
		_lid = chest.get_node(ChestLook.LID) as Node3D
		var size := ChestLook.size_of(tier_id)
		var base := ChestLook.base_height(tier_id)
		var eye := StandardMaterial3D.new()
		eye.albedo_color = Color(1.0, 0.85, 0.2)
		eye.emission_enabled = true
		eye.emission = Color(1.0, 0.6, 0.1)
		eye.emission_energy_multiplier = 3.0
		var tooth := StandardMaterial3D.new()
		tooth.albedo_color = Color(0.95, 0.92, 0.82)
		for x in [-0.18, 0.18]:
			var ball := MeshInstance3D.new()
			var sphere := SphereMesh.new()
			sphere.radius = 0.05
			sphere.height = 0.1
			ball.mesh = sphere
			ball.material_override = eye
			ball.position = Vector3(x * size.x, 0.03, size.z * 0.85)
			_lid.add_child(ball)
		for i in 6:
			var fang := MeshInstance3D.new()
			var prism := BoxMesh.new()
			prism.size = Vector3(0.05, 0.08, 0.03)
			fang.mesh = prism
			fang.material_override = tooth
			fang.position = Vector3((float(i) - 2.5) / 6.0 * size.x * 0.8, base + 0.04, size.z / 2.0 - 0.03)
			chest.add_child(fang)

	func _process(delta: float) -> void:
		_time += delta
		if _lid == null:
			return
		if bot == null or not is_instance_valid(bot) or bot.is_dead:
			_lid.rotation.x = -deg_to_rad(110.0)
			return
		_lid.rotation.x = -(0.2 + 0.45 * absf(sin(_time * 9.0)))
