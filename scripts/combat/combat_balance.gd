class_name CombatBalance
extends RefCounted
## The damage rebalance (DESIGN.md §13.4): every bullet's damage × its gun's damage scale (damage_scale():
## CombatConfig.bullet_damage_scale, or the class's or gun's own; pellets × pellet_damage_scale), so a
## few hits don't kill, while armor, penetration and body parts still decide fights. problems() holds
## every round, from every gun that fires it, to the rule: no single round (one pellet of a shot shell)
## kills from full health, fragmenting at its worst, except to an unprotected head a heavy round (damage
## stat at least heavy_round_damage) or one from a gun class in one_shot_head_classes (bolt-action
## rifles); 360 trick shots' bonus (+50%: STANDARD_TRICK_BONUS) is the one exception on top, and the
## Golden 360's (TRICK_ONE_SHOT, a special weapon: ×3 and piercing, DESIGN.md §6.9) the one other. Special
## weapons' own rounds are held to the rule by SpecialWeapons.problems() (charged, every-nth, gold and blasts
## counted).
## ttk_table() works out the hits to kill for one gun of each class with its everyday round, from the
## data (seeded, so the same every run), and design_table() writes it as DESIGN.md's table; the combat
## suite checks DESIGN has it as the data gives it.

const CONFIG: CombatConfig = preload("res://data/config/combat.tres")
const HEALTH: HealthConfig = preload("res://data/config/health.tres")
## One gun per class for the table, with its caliber's everyday (Common) round.
const TABLE_GUNS := [["pm_pistol", "pistol"], ["hornet_smg", "smg"], ["warden_870", "shotgun"], ["ak_74n", "assault_rifle"],
	["grizzly_74", "lmg"], ["svd", "dmr"], ["mosin_rifle", "bolt_action"]]
## The armored target: a fresh class 4 vest over the thorax.
const ARMOR_ID := "armor_6b23"
## Seeded trials per armored row (its median is the table's number).
const TRIALS := 41
## The 360 trick shot's bonus every trick-shot gun has (WeaponData.trick_damage_bonus: +50%).
const STANDARD_TRICK_BONUS := 0.5
## The one other exception to the no-one-shot rule (DESIGN.md §13.4.4): the guns whose trick shot may
## deal more, the Golden 360's ×3 that pierces (a Legendary special weapon, DESIGN.md §6.9).
const TRICK_ONE_SHOT: Array[String] = ["golden_360"]


## The scale on `gun`'s bullets: the gun's own damage_scale, else its class's
## (CombatConfig.class_damage_scale), else CombatConfig.bullet_damage_scale (also with no gun).
static func damage_scale(gun: WeaponData, config: CombatConfig = CONFIG) -> float:
	if gun != null:
		if gun.damage_scale > 0.0:
			return gun.damage_scale
		if config.class_damage_scale.has(gun.weapon_class):
			return float(config.class_damage_scale[gun.weapon_class])
	return config.bullet_damage_scale


## The damage one round of `ammo` fired from `gun` leaves the muzzle with: its damage stat ×
## `multiplier` (a trick shot) × the gun's damage_scale(), and × pellet_damage_scale for each pellet of
## a shot shell.
static func round_damage(ammo: ItemData, multiplier := 1.0, config: CombatConfig = CONFIG, gun: WeaponData = null) -> float:
	var damage := float(ammo.stats.get("damage", 40)) * multiplier * damage_scale(gun, config)
	if Weapon.pellet_count(ammo) > 1:
		damage *= config.pellet_damage_scale
	return damage


## The most one round of `ammo` fired from `gun` can take off one body part from the muzzle: its
## scaled damage (per pellet), fragmenting if it can (no trick-shot bonus).
static func worst_hit(ammo: ItemData, config: CombatConfig = CONFIG, gun: WeaponData = null) -> float:
	var damage := round_damage(ammo, 1.0, config, gun)
	if float(ammo.stats.get("fragmentation", 0.0)) > 0.0:
		damage *= 1.0 + config.fragmentation_damage_bonus
	return damage


## True if `ammo` is a heavy round (may one-shot an unprotected head).
static func is_heavy(ammo: ItemData, config: CombatConfig = CONFIG) -> bool:
	return float(ammo.stats.get("damage", 0.0)) >= config.heavy_round_damage


## True if `ammo` fired from `gun` may kill an unprotected head in one hit: a heavy round, or any round
## from a gun class in CombatConfig.one_shot_head_classes.
static func may_one_shot_head(ammo: ItemData, gun: WeaponData, config: CombatConfig = CONFIG) -> bool:
	return is_heavy(ammo, config) or (gun != null and gun.weapon_class in config.one_shot_head_classes)


## The guns (ItemData) that fire each caliber, caliber -> Array.
static func guns_by_caliber() -> Dictionary:
	var guns := {}
	for item: ItemData in ItemDB.all_items():
		if item.weapon != null and item.weapon.caliber != "":
			if not guns.has(item.weapon.caliber):
				guns[item.weapon.caliber] = []
			guns[item.weapon.caliber].append(item)
	return guns


## Rounds that break the no-one-shot rule with `config`'s damage scales, fired from any gun of their
## caliber, and rounds without a known round type.
static func problems(config: CombatConfig = CONFIG) -> Array[String]:
	var found: Array[String] = []
	var head := HEALTH.max_hp(BodyHealth.Part.HEAD)
	var thorax := HEALTH.max_hp(BodyHealth.Part.THORAX)
	var guns := guns_by_caliber()
	for item: ItemData in ItemDB.all_items():
		if item.category != ItemData.Category.AMMO or not item.stats.has("damage"):
			continue
		for gun_item in guns.get(str(item.stats.get("caliber", "")), [null]):
			var gun: WeaponData = gun_item.weapon if gun_item else null
			var from := " from the %s" % gun_item.display_name if gun_item else ""
			var worst := worst_hit(item, config, gun)
			if worst >= thorax:
				found.append("%s%s: one round can take %.0f off the thorax (%.0f HP)" % [item.id, from, worst, thorax])
			if worst >= head and not may_one_shot_head(item, gun, config):
				found.append("%s%s: one round can kill from the head (%.0f of %.0f HP) but it isn't a heavy round" % [item.id, from, worst, head])
		if not str(item.stats.get("round_type", "")) in ProjectileTable.ROUND_TYPES:
			found.append("%s: round_type must be one of %s" % [item.id, ProjectileTable.ROUND_TYPES])
	for item: ItemData in ItemDB.all_items():
		if item.weapon and item.weapon.trick_damage_bonus > STANDARD_TRICK_BONUS + 0.001 and not item.id in TRICK_ONE_SHOT:
			found.append("%s: a trick shot of +%d%%: only %s may deal more than +%d%%" % [item.id, roundi(item.weapon.trick_damage_bonus * 100.0),
				", ".join(TRICK_ONE_SHOT), roundi(STANDARD_TRICK_BONUS * 100.0)])
	return found


## The everyday round of `caliber`: its Common one (the first if none is).
static func everyday_round(caliber: String) -> ItemData:
	var first: ItemData = null
	for item: ItemData in ItemDB.all_items():
		if item.category == ItemData.Category.AMMO and str(item.stats.get("caliber", "")) == caliber:
			if item.rarity == ItemData.Rarity.COMMON:
				return item
			if first == null:
				first = item
	return first


## Shots (whole shells for shotguns, every pellet landing) of `ammo` fired from `gun` to take `hp` off
## one part: without armor (fragmentation rolled, seeded), or through a fresh piece of `armor_id` on the
## thorax. The median of TRIALS seeded runs.
static func shots_to_kill(ammo: ItemData, hp: float, part: int, armor_id := "", gun: WeaponData = null) -> int:
	var counts: Array[int] = []
	var shot := ArmorRules.shot(ammo, float(ammo.stats.get("penetration", 0)))
	for trial in TRIALS:
		var rng := RandomNumberGenerator.new()
		rng.seed = 4000 + trial
		var gear: Inventory = null
		if armor_id != "":
			gear = Inventory.new()
			gear.equipment["armor"] = ItemInstance.create(armor_id)
		var left := hp
		var shots := 0
		while left > 0.0 and shots < 200:
			shots += 1
			for pellet in Weapon.pellet_count(ammo):
				left -= float(ArmorRules.resolve(round_damage(ammo, 1.0, CONFIG, gun), shot, gear, part, rng).damage)
		counts.append(shots)
	counts.sort()
	return counts[counts.size() / 2]


## One row per class: {"gun", "class", "round", "damage" (per round or pellet), "pellets", "thorax",
## "head", "armored" (shots to kill), "ttk" (seconds to kill an unarmored thorax at the fire rate)}.
static func ttk_table() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for pair in TABLE_GUNS:
		var gun := ItemDB.get_item(pair[0])
		if gun == null or gun.weapon == null:
			continue
		var ammo := everyday_round(gun.weapon.caliber)
		if ammo == null:
			continue
		var thorax := shots_to_kill(ammo, HEALTH.max_hp(BodyHealth.Part.THORAX), BodyHealth.Part.THORAX, "", gun.weapon)
		var interval := gun.weapon.shot_interval()
		rows.append({"gun": gun.display_name, "class": gun.weapon.class_title(), "round": ammo.display_name,
			"damage": round_damage(ammo, 1.0, CONFIG, gun.weapon), "pellets": Weapon.pellet_count(ammo), "thorax": thorax,
			"head": shots_to_kill(ammo, HEALTH.max_hp(BodyHealth.Part.HEAD), BodyHealth.Part.HEAD, "", gun.weapon),
			"armored": shots_to_kill(ammo, HEALTH.max_hp(BodyHealth.Part.THORAX), BodyHealth.Part.THORAX, ARMOR_ID, gun.weapon),
			"ttk": (thorax - 1) * interval, "speed": ProjectileTable.speed(gun.weapon, ammo, true)})
	return rows


## DESIGN.md §13.4's time-to-kill table, worked out from the data.
static func design_table() -> String:
	var armor := ItemDB.get_item(ARMOR_ID)
	var lines: Array[String] = [
		"| Gun (class) | Everyday round | Damage a hit | Projectile | Hits to kill: thorax / head | Thorax through %s (class %d) | Time to kill (thorax, unarmored) |" % [
			armor.display_name if armor else ARMOR_ID, int(armor.stats.get("class", 0)) if armor else 0],
		"|---|---|---|---|---|---|---|"]
	for row in ttk_table():
		var damage := "%.1f" % row.damage if row.pellets <= 1 else "%.1f × %d pellets" % [row.damage, row.pellets]
		var unit := "shells" if row.pellets > 1 else "hits"
		lines.append("| %s (%s) | %s | %s | %.0f m/s | %d / %d %s | %d %s | %.2f s |" % [row.gun, row.class, row.round, damage,
			row.speed, row.thorax, row.head, unit, row.armored, unit, row.ttk])
	return "\n".join(lines)
