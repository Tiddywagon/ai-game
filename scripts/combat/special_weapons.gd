class_name SpecialWeapons
extends RefCounted
## Special weapons (DESIGN.md §6.9; plan E21a): Gungeon-style guns on top of the realistic ones. Each is
## an ordinary weapon item in data/items/special/ with a "special" block (ItemData.special) that the
## item loader turns into its WeaponData (make_weapon(): a class's gun as the template, its own numbers on
## top, no caliber, a few attachment slots and never a magazine or barrel) and its own round (round_of():
## damage, penetration, pellets; not an item: it never drops or sells). On top come its effect modules
## (effects(): EffectModules, run by Projectiles), its bullet colour, its look (SpecialLook: model and
## icon) and its shot sound (SpecialSounds).
##
## The block: {"class": a weapon class (the template: pistol, smg, shotgun, assault_rifle, lmg, dmr,
## bolt_action; pistols go in the pistol slot), "gun": {fire_rate, automatic, magazine, reload, spread,
## hip, recoil, bloom, damage_scale, speed, size, pattern, arc, fire_pattern, burst, burst_interval,
## velocity}, "round": {damage, penetration, pellets, pellet_spread, type}, "pool": rounds in
## its ammo pool (-1: never runs out), "slots": attachment slots (sight, tactical: a laser or light,
## foregrip: the parts that fit any gun), "effects": modules, "color": "#rrggbb" (its bullets), "look": {shape, body, accent,
## parts, length, barrels}, "sound": {wave, pitch, end, length, noise}}.
##
## Own ammo pools: no caliber; each special weapon's rounds come from its own pool, saved on the item
## (ItemInstance.pool: spare rounds, ItemInstance.loaded: in the magazine), shown as a bar on the HUD and
## in its tooltip, refilled by the ammo canisters in rooms (SpecialAmmoPickup: refill()). Player-only:
## the AI never carry them (bots don't loot them: Bot), but their effects hit enemies. Normal items
## otherwise: extract and keep, die and lose; traders buy them at their value and none sells them.
## They drop by the shared odds (SpecialOdds: roll()). problems() runs when the items load (ItemDB).

## The pack's 26 special weapons (plan E21a), id -> rarity: every one must exist at its rarity.
const PACK := {"rusty_peashooter": 0, "nail_gun": 0, "flare_pistol": 0, "sawn_off_double": 0, "bouncer_smg": 1,
	"frost_carbine": 1, "shock_revolver": 1, "leech_rifle": 1, "toxic_sprayer": 1, "homing_burst_pistol": 2, "splitter_ar": 2,
	"railgun_prototype": 2, "grenade_launcher_mk2": 2, "boomerang_blade": 2, "black_hole_cannon": 3, "mirror_shotgun": 3,
	"swarm_launcher": 3, "ricochet_sniper": 3, "dragonbreath_lmg": 4, "time_slip_pistol": 4, "gold_rush_rifle": 4, "prism_beam": 4,
	"extraction_ender": 5, "the_last_round": 5, "bullet_storm": 5, "golden_360": 5}
## How many special weapons there are (the pack's 26 and 40 originals).
const COUNT := 66
## The gun each class's template comes from.
const TEMPLATES := {"pistol": "res://data/weapons/pm.tres", "smg": "res://data/weapons/hornet_smg.tres",
	"shotgun": "res://data/weapons/warden_870.tres", "assault_rifle": "res://data/weapons/ak_74n.tres",
	"lmg": "res://data/weapons/grizzly_74.tres", "dmr": "res://data/weapons/svd.tres", "bolt_action": "res://data/weapons/mosin.tres"}
## Attachment slots a special weapon may take (never a magazine or a barrel).
const SLOTS := {"sight": "Sight", "tactical": "Laser / light", "foregrip": "Grip"}
const CALIBER := "special"
## A special round's id: this and the weapon's id.
const ROUND_PREFIX := "special_round:"
## Marks a weapon debug_give() handed out (the next one takes it back).
const DEBUG_GIFT := "debug_gift"
const SHAPES: Array[String] = ["pistol", "revolver", "smg", "rifle", "carbine", "shotgun", "sniper", "lmg", "launcher", "cannon",
	"beam", "sprayer", "blade", "nailer"]
const PARTS: Array[String] = ["scope", "drum", "tank", "fins", "orb", "coil", "stock", "blade", "box", "rail"]

static var _rounds := {}
static var _all: Array[ItemData] = []
static var _revision := -1


## True if `data` is a special weapon.
static func is_special(data: ItemData) -> bool:
	return data != null and not data.special.is_empty()


## Every special weapon, by rarity then name.
static func all() -> Array[ItemData]:
	if _revision != ItemDB.revision:
		_revision = ItemDB.revision
		_all.clear()
		for item in ItemDB.all_items():
			if is_special(item):
				_all.append(item)
		_all.sort_custom(func(a: ItemData, b: ItemData) -> bool:
			return a.display_name < b.display_name if a.rarity == b.rarity else a.rarity < b.rarity)
	return _all


## The special weapons of `rarity`.
static func of_rarity(rarity: int) -> Array[ItemData]:
	var result: Array[ItemData] = []
	for item in all():
		if item.rarity == rarity:
			result.append(item)
	return result


## One special weapon rolled with `rng` on `floor_number`'s shared odds (SpecialOdds), its rarity kept
## within [`lowest`, `highest`]: the rarity first, then one of that rarity evenly. "" if there are none.
static func roll(floor_number: int, rng: RandomNumberGenerator, lowest := 0, highest := 5) -> String:
	var rarity := SpecialOdds.roll_rarity(floor_number, rng, lowest, highest)
	for step in 6:  # A rarity with none (data being edited): the nearest below, then above.
		for candidate in [rarity - step, rarity + step]:
			if candidate < 0 or candidate > 5:
				continue
			var pool := of_rarity(candidate)
			if not pool.is_empty():
				return pool[rng.randi() % pool.size()].id
	return ""


# --- What one is ------------------------------------------------------------------------------------

## `data`'s effect modules (EffectModules.combine() of its own; E21b stacks relics' and synergies' on top).
static func effects(data: ItemData) -> Dictionary:
	return EffectModules.combine([data.special.get("effects", {})]) if is_special(data) else {}


## Its bullets' colour (clear for an ordinary gun: its rounds keep the side's colour).
static func color(data: ItemData) -> Color:
	if not is_special(data):
		return Color.TRANSPARENT
	return Color.from_string(str(data.special.get("color", "#ffffff")), Color.WHITE)


## The rounds its pool holds when full (-1: it never runs out).
static func pool_max(data: ItemData) -> int:
	return int(data.special.get("pool", 100)) if is_special(data) else 0


## The magazine it fires from before a reload from the pool.
static func magazine(data: ItemData) -> int:
	return data.weapon.magazine_size if data and data.weapon else 0


## The round it fires (made once; never in ItemDB): a stand-in ammo item with its round's damage,
## penetration and pellets, caliber "special".
static func round_of(data: ItemData) -> ItemData:
	if not _rounds.has(data.id):
		var round_entry := PmcAi.dict(data.special.get("round"))
		var ammo := ItemData.new()
		ammo.id = ROUND_PREFIX + data.id
		ammo.display_name = "%s rounds" % data.display_name
		ammo.category = ItemData.Category.AMMO
		ammo.rarity = data.rarity
		ammo.loot_weight = 0.0
		ammo.max_stack = 9999
		ammo.stats = {"caliber": CALIBER, "damage": PmcAi.number(round_entry, "damage", 30.0), "penetration": PmcAi.number(round_entry, "penetration", 15.0),
			"round_type": str(round_entry.get("type", "ball"))}
		if int(round_entry.get("pellets", 1)) > 1:
			ammo.stats.pellets = int(round_entry.pellets)
			ammo.stats.pellet_spread = PmcAi.number(round_entry, "pellet_spread", 8.0)
		if round_entry.has("velocity"):
			ammo.stats.velocity = float(round_entry.velocity)
		_rounds[data.id] = ammo
	return _rounds[data.id]


## The round's id for Actor.equip_weapon().
static func round_id(data: ItemData) -> String:
	return ROUND_PREFIX + data.id


## The round with id `id` (round_id()), or null.
static func round_by_id(id: String) -> ItemData:
	var gun_id := id.trim_prefix(ROUND_PREFIX)
	return round_of(ItemDB.get_item(gun_id)) if id.begins_with(ROUND_PREFIX) and ItemDB.has_item(gun_id) else null


## The WeaponData of special weapon `id` from its block `block`: its class's template gun (TEMPLATES)
## with the block's numbers, caliber "special", its attachment slots and no default parts.
static func make_weapon(id: String, block: Dictionary) -> WeaponData:
	var template_path: String = TEMPLATES.get(str(block.get("class", "")), TEMPLATES.assault_rifle)
	var gun: WeaponData = (load(template_path) as WeaponData).duplicate()
	var numbers := PmcAi.dict(block.get("gun"))
	gun.caliber = CALIBER
	gun.platform = "special_" + id
	gun.default_mods = {}
	var slots: Array[Dictionary] = []
	for slot: Variant in block.get("slots", []):
		slots.append({"id": str(slot), "name": SLOTS.get(str(slot), str(slot).capitalize()), "kinds": [str(slot)]})
	gun.slots = slots
	var keys := {"fire_rate": "fire_rate", "automatic": "automatic", "magazine": "magazine_size", "reload": "reload_time",
		"spread": "base_spread", "hip": "hip_spread", "recoil": "vertical_recoil", "bloom": "bloom_per_shot", "max_bloom": "max_bloom",
		"damage_scale": "damage_scale", "speed": "projectile_speed", "size": "projectile_size", "pattern": "spread_pattern",
		"arc": "pattern_arc", "fire_pattern": "fire_pattern", "burst": "burst_count", "burst_interval": "burst_interval",
		"velocity": "muzzle_velocity"}
	for key: String in numbers:
		if keys.has(key):
			gun.set(keys[key], numbers[key])
	if numbers.has("reload"):
		gun.empty_reload_time = float(numbers.reload) * 1.2
	if numbers.has("recoil"):
		gun.horizontal_recoil = float(numbers.recoil) * 0.6
	var trick := PmcAi.dict(PmcAi.dict(block.get("effects")).get("trick"))
	if not trick.is_empty():
		gun.trick_damage_bonus = PmcAi.number(trick, "multiplier", 1.5) - 1.0  # The Golden 360's ×3.
	gun.durability_per_shot = 0.0  # Special weapons don't wear or jam: they run on their pool.
	gun.max_malfunction_chance = 0.0
	return gun


# --- Pools ---------------------------------------------------------------------------------------------

## Fills `item`'s magazine and pool (a new one, a debug gift).
static func fill(item: ItemInstance) -> void:
	if not is_special(item.data):
		return
	var most := pool_max(item.data)
	item.loaded = magazine(item.data) if most < 0 else mini(magazine(item.data), most)
	item.pool = -1 if most < 0 else most - item.loaded


## Rounds `item` holds, magazine and pool together (-1: never runs out).
static func rounds_left(item: ItemInstance) -> int:
	return -1 if item.pool < 0 else item.pool + item.loaded


## How full `item`'s pool is, 0-1 (1 for one that never runs out).
static func pool_fraction(item: ItemInstance) -> float:
	var most := pool_max(item.data)
	return 1.0 if most <= 0 or item.pool < 0 else clampf(float(rounds_left(item)) / most, 0.0, 1.0)


## The rounds its pool holds when full with a relic ammo bonus of `bonus` (a share: Extra Pouch's 0.2
## holds a fifth more; DESIGN.md §6.10).
static func pool_most(data: ItemData, bonus := 0.0) -> int:
	var most := pool_max(data)
	return most if most <= 0 else most + roundi(most * maxf(bonus, 0.0))


## Takes `item`'s pool back down to what it holds with a relic ammo bonus of `bonus` (the relic is gone).
## Returns the rounds taken (a pool's own: never items).
static func trim_pool(item: ItemInstance, bonus := 0.0) -> int:
	if not is_special(item.data) or item.pool < 0:
		return 0
	var over := rounds_left(item) - pool_most(item.data, bonus)
	if over <= 0:
		return 0
	var taken := mini(over, item.pool)
	item.pool -= taken
	return taken


## Gives `item` back `share` of its pool (an ammo canister), up to full (with a relic ammo bonus of
## `bonus`: the pool holds more). Returns the rounds added.
static func refill(item: ItemInstance, share: float, bonus := 0.0) -> int:
	var most := pool_most(item.data, bonus)
	if not is_special(item.data) or most <= 0 or item.pool < 0:
		return 0
	var room := most - rounds_left(item)
	var added := mini(ceili(most * share), maxi(room, 0))
	item.pool += added
	return added


## The special weapons `inventory` carries that an ammo canister refills (SpecialAmmoPickup): in the
## weapon slots, the pockets, rig and backpack (at any depth), not the secure container.
static func carried(inventory: Inventory) -> Array[ItemInstance]:
	var result: Array[ItemInstance] = []
	for slot in ["primary", "secondary", "pistol"]:
		var gun: ItemInstance = inventory.equipment.get(slot)
		if gun and is_special(gun.data):
			result.append(gun)
	var secure: ItemInstance = inventory.equipment.get("secure")
	for grid in inventory.grids():
		if secure and grid == secure.contents:
			continue
		for item in grid.all_items():
			if is_special(item.data) and not item in result:
				result.append(item)
	return result


## The chance a room of `type` has an ammo canister (special_weapons.json pickups rooms).
static func canister_chance(type: String) -> float:
	return PmcAi.number(PmcAi.dict(PmcAi.dict(EffectModules.data().get("pickups")).get("rooms")), type, 0.0)


## The pool as text: "84 / 240" or "∞".
static func pool_text(item: ItemInstance) -> String:
	return "∞" if item.pool < 0 else "%d / %d" % [rounds_left(item), pool_max(item.data)]


## The damage × from "gold": its bonus per `per` roubles you have, up to its max.
static func gold_multiplier(fx: Dictionary) -> float:
	var gold := PmcAi.dict(fx.get("gold"))
	if gold.is_empty():
		return 1.0
	var steps := floorf(float(GameState.roubles) / maxf(PmcAi.number(gold, "per", 100000.0), 1.0))
	return 1.0 + minf(steps * PmcAi.number(gold, "bonus", 0.0), PmcAi.number(gold, "max", 0.0))


## The trader value of a special weapon of `rarity` (special_weapons.json values).
static func value(rarity: int) -> int:
	var values: Array = EffectModules.data().get("values", [])
	return int(values[clampi(rarity, 0, values.size() - 1)]) if not values.is_empty() else 0


## One line per effect and the pool, for tooltips and the examine panel.
static func lines(item: ItemInstance) -> Array[String]:
	var result: Array[String] = ["Ammo pool: " + pool_text(item)]
	result.append_array(EffectModules.lines(effects(item.data)))
	return result


# --- Debug ---------------------------------------------------------------------------------------------

## The practice yard's F10 (TestLevel): special weapon `id`, full, in hand: the weapon slots are cleared
## (the guns in them go into the bags; the last weapon this gave is taken back) and it goes in its slot
## (a pistol's: the pistol slot). A gift, not loot (brought in). Returns what didn't fit in the bags (to
## drop at your feet), so nothing is lost.
static func debug_give(inventory: Inventory, id: String) -> Array[ItemInstance]:
	var left: Array[ItemInstance] = []
	var gun := ItemInstance.create(id) if ItemDB.has_item(id) else null
	if gun == null or not is_special(gun.data):
		return left
	gun.brought_in = true
	gun.set_meta(DEBUG_GIFT, true)
	for slot in ["primary", "secondary", "pistol"]:
		var old: ItemInstance = inventory.unequip(slot)
		if old and not old.has_meta(DEBUG_GIFT) and not inventory.add(old):
			left.append(old)
	inventory.equip("pistol" if str(gun.data.stats.get("class", "")) == "pistol" else "primary", gun)
	return left


# --- The data check -------------------------------------------------------------------------------------

## What's wrong with the special weapons (empty when they're fine).
static func problems() -> Array[String]:
	var found: Array[String] = []
	var weapons := all()
	if weapons.size() != COUNT:
		found.append("special weapons: %d, the plan has %d (the pack's 26 and 40 originals)" % [weapons.size(), COUNT])
	for id: String in PACK:
		var item := ItemDB.get_item(id) if ItemDB.has_item(id) else null
		if item == null or not is_special(item) or item.rarity != int(PACK[id]):
			found.append("special weapons: the pack's %s must be a special weapon of rarity %s" % [id, ItemData.RARITY_IDS[int(PACK[id])]])
	for rarity in 6:
		if of_rarity(rarity).size() < 5:
			found.append("special weapons: fewer than 5 of rarity %s" % ItemData.RARITY_IDS[rarity])
	var hostile := ProjectileTable.color("hostile")
	var gold := ProjectileTable.color("player")
	var colors := PmcAi.dict(EffectModules.data().get("colors"))
	var seen_colors := {}
	var seen_looks := {}
	var seen_sounds := {}
	var thorax := CombatBalance.HEALTH.max_hp(BodyHealth.Part.THORAX)
	var head := CombatBalance.HEALTH.max_hp(BodyHealth.Part.HEAD)
	for item in weapons:
		var label := "special weapon %s" % item.id
		var block := item.special
		if not str(block.get("class", "")) in TEMPLATES:
			found.append("%s: class must be one of %s" % [label, TEMPLATES.keys()])
		if item.category != ItemData.Category.WEAPON or item.weapon == null or item.loot_weight > 0.0 or not item.has_tag("special"):
			found.append("%s: must be a weapon with its WeaponData, loot_weight 0 and the tag special" % label)
			continue
		if item.base_value != value(item.rarity):
			found.append("%s: value must be %d (its rarity's in special_weapons.json values)" % [label, value(item.rarity)])
		var pool := int(block.get("pool", 0))
		if pool == 0 or pool < -1 or (pool > 0 and pool < item.weapon.magazine_size):
			found.append("%s: pool must hold at least a magazine (or -1: it never runs out)" % label)
		for slot: Variant in block.get("slots", []):
			if not str(slot) in SLOTS:
				found.append("%s: slot %s isn't one it may take (%s; never a magazine or barrel)" % [label, slot, SLOTS.keys()])
		if (block.get("slots", []) as Array).is_empty() or (block.get("slots", []) as Array).size() > 3:
			found.append("%s: takes 1 to 3 attachment slots" % label)
		var fx := PmcAi.dict(block.get("effects"))
		found.append_array(EffectModules.problems_of(fx, label))
		var round_entry := PmcAi.dict(block.get("round"))
		if PmcAi.number(round_entry, "damage") <= 0.0 or PmcAi.number(round_entry, "penetration", -1.0) < 0.0:
			found.append("%s: its round needs damage and penetration" % label)
		var bullet := color(item)
		var hex := str(block.get("color", ""))
		if not hex.begins_with("#") or hex.length() != 7:
			found.append("%s: color must be #rrggbb" % label)
		elif _distance(bullet, hostile) < PmcAi.number(colors, "min_hostile", 0.3):
			found.append("%s: its bullets are too close to the hostile pink-red to read" % label)
		elif _distance(bullet, gold) < PmcAi.number(colors, "min_player", 0.18):
			found.append("%s: its bullets are too close to your warm gold to tell apart" % label)
		for other: String in seen_colors:
			if _distance(bullet, seen_colors[other]) < PmcAi.number(colors, "min_each", 0.035):
				found.append("%s: its bullets are too close to %s's" % [label, other])
		seen_colors[item.id] = bullet
		var look := PmcAi.dict(block.get("look"))
		if not str(look.get("shape", "")) in SHAPES:
			found.append("%s: look.shape must be one of %s" % [label, SHAPES])
		for part: Variant in look.get("parts", []):
			if not str(part) in PARTS:
				found.append("%s: look part %s isn't one of %s" % [label, part, PARTS])
		var look_key := JSON.stringify([look.get("shape"), look.get("body"), look.get("accent"), look.get("parts", [])])
		if seen_looks.has(look_key):
			found.append("%s: looks the same as %s" % [label, seen_looks[look_key]])
		seen_looks[look_key] = item.id
		var sound := PmcAi.dict(block.get("sound"))
		if not str(sound.get("wave", "")) in SpecialSounds.WAVES or PmcAi.number(sound, "pitch") <= 0.0 or PmcAi.number(sound, "length") <= 0.0:
			found.append("%s: sound needs a wave (%s), pitch and length" % [label, SpecialSounds.WAVES])
		var sound_key := JSON.stringify(sound)
		if seen_sounds.has(sound_key):
			found.append("%s: sounds the same as %s" % [label, seen_sounds[sound_key]])
		seen_sounds[sound_key] = item.id
		# The no-one-shot rule (DESIGN.md §13.4.4): its biggest round, charged or every-nth, with a blast.
		var ammo := round_of(item)
		var effects_all := effects(item)
		var biggest := maxf(PmcAi.number(PmcAi.dict(effects_all.get("charge")), "damage", 1.0), PmcAi.number(PmcAi.dict(effects_all.get("every")), "damage", 1.0))
		biggest *= 1.0 + PmcAi.number(PmcAi.dict(effects_all.get("gold")), "max", 0.0)
		var worst := CombatBalance.worst_hit(ammo, CombatBalance.CONFIG, item.weapon) * biggest
		var blast := PmcAi.number(PmcAi.dict(effects_all.get("explode")), "damage", 0.0) \
			+ PmcAi.number(PmcAi.dict(PmcAi.dict(PmcAi.dict(effects_all.get("every")).get("effects")).get("explode")), "damage", 0.0)
		if worst + blast >= thorax:
			found.append("%s: one round can take %.0f off the thorax (%.0f HP) with its blast" % [label, worst + blast, thorax])
		if worst >= head and not CombatBalance.may_one_shot_head(ammo, item.weapon):
			found.append("%s: one round can kill from the head (%.0f of %.0f HP) but it isn't a heavy round" % [label, worst, head])
		if item.weapon.trick_damage_bonus > CombatBalance.STANDARD_TRICK_BONUS + 0.001 and not item.id in CombatBalance.TRICK_ONE_SHOT:
			found.append("%s: only the Golden 360's trick shot may deal more than +%d%%" % [label, roundi(CombatBalance.STANDARD_TRICK_BONUS * 100.0)])
	return found


## How far apart two colours are (RGB distance).
static func _distance(a: Color, b: Color) -> float:
	return Vector3(a.r - b.r, a.g - b.g, a.b - b.b).length()
