class_name ProjectileTable
extends RefCounted
## data/config/projectiles.json (DESIGN.md §13.4): projectile speed, size and spread pattern by weapon
## class, the round-type speed and size multipliers, the side speed scales, colours, trails and the live
## budget. Read once; Projectiles and Weapon use it. problems() runs when the items load (ItemDB).

const PATH := "res://data/config/projectiles.json"
const CLASSES: Array[String] = ["pistol", "smg", "shotgun", "assault_rifle", "lmg", "dmr", "bolt_action"]
const PATTERNS: Array[String] = ["cone", "fan", "line"]
const ROUND_TYPES: Array[String] = ["ap", "ball", "soft"]

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_data = parsed if parsed is Dictionary else {}
	return _data


## The class entry of `weapon_class` ({} if none).
static func class_entry(weapon_class: String) -> Dictionary:
	return data().get("classes", {}).get(weapon_class, {})


## `gun`'s projectile speed in m/s before ammo and side: its own, else its class's.
static func gun_speed(gun: WeaponData) -> float:
	if gun == null:
		return float(class_entry("assault_rifle").get("speed", 35.0))
	if gun.projectile_speed > 0.0:
		return gun.projectile_speed
	return float(class_entry(gun.weapon_class).get("speed", 35.0))


## `gun`'s core radius in metres before ammo: its own, else its class's.
static func gun_size(gun: WeaponData) -> float:
	if gun and gun.projectile_size > 0.0:
		return gun.projectile_size
	return float(class_entry(gun.weapon_class if gun else "assault_rifle").get("size", 0.09))


## `gun`'s spread pattern: "cone", "fan" or "line".
static func spread_pattern(gun: WeaponData) -> String:
	if gun and gun.spread_pattern != "":
		return gun.spread_pattern
	return str(class_entry(gun.weapon_class if gun else "assault_rifle").get("spread_pattern", "cone"))


## A fan's arc in degrees for `gun` firing pellets that spread `pellet_spread` degrees.
static func fan_arc(gun: WeaponData, pellet_spread: float) -> float:
	if gun and gun.pattern_arc > 0.0:
		return gun.pattern_arc * gun.pellet_spread_multiplier
	var scale := float(class_entry(gun.weapon_class if gun else "shotgun").get("fan_arc_scale", 2.0))
	return pellet_spread * scale * (gun.pellet_spread_multiplier if gun else 1.0)


## `ammo`'s type: its round_type stat ("ap", "ball", "soft"), ball if it has none.
static func round_type(ammo: ItemData) -> String:
	var kind := str(ammo.stats.get("round_type", "ball")) if ammo else "ball"
	return kind if kind in ROUND_TYPES else "ball"


## `ammo`'s speed multiplier: its projectile_speed stat, else its type's.
static func ammo_speed(ammo: ItemData) -> float:
	if ammo and ammo.stats.has("projectile_speed"):
		return float(ammo.stats.projectile_speed)
	return float(data().get("round_types", {}).get(round_type(ammo), {}).get("speed", 1.0))


## `ammo`'s size multiplier: its projectile_size stat, else its type's.
static func ammo_size(ammo: ItemData) -> float:
	if ammo and ammo.stats.has("projectile_size"):
		return float(ammo.stats.projectile_size)
	return float(data().get("round_types", {}).get(round_type(ammo), {}).get("size", 1.0))


## Speed multiplier for rounds the player fires (`player` true) or an AI fires.
static func side_speed(player: bool) -> float:
	return float(data().get("sides", {}).get("player" if player else "ai", 1.0))


## A projectile's speed in m/s: the gun's (or class's) × the round's multiplier × the side's.
static func speed(gun: WeaponData, ammo: ItemData, player: bool) -> float:
	return gun_speed(gun) * ammo_speed(ammo) * side_speed(player)


## A projectile's core radius in metres: the gun's (or class's) × the round's multiplier.
static func size(gun: WeaponData, ammo: ItemData) -> float:
	return gun_size(gun) * ammo_size(ammo)


## Colour `kind` ("player", "hostile", "neutral").
static func color(kind: String) -> Color:
	var rgb: Array = data().get("colors", {}).get(kind, [1.0, 1.0, 1.0])
	return Color(float(rgb[0]), float(rgb[1]), float(rgb[2])) if rgb.size() >= 3 else Color.WHITE


static func trail(key: String, default: float) -> float:
	return float(data().get("trail", {}).get(key, default))


## Live projectiles allowed at once.
static func budget() -> int:
	return int(data().get("budget", {}).get("live", 400))


## The most a tick's update may take at the budget, in milliseconds.
static func budget_ms() -> float:
	return float(data().get("budget", {}).get("update_ms", 3.0))


## The most rounds carrying effect modules may cost a tick against plain rounds timed alongside them
## (the same count, the same arena, in alternate windows): a measure of the code that holds on any
## machine. Plain rounds take about 1.2 ms at the budget on the test machine, so 2.5 is the 3 ms budget.
static func effects_ratio() -> float:
	return float(data().get("budget", {}).get("effects_ratio", 2.5))


static func line_step() -> float:
	return float(data().get("line_step", 0.06))


## What's wrong with projectiles.json (empty when it's fine).
static func problems() -> Array[String]:
	return problems_of(data())


static func problems_of(table: Dictionary) -> Array[String]:
	var found: Array[String] = []
	var classes: Variant = table.get("classes", {})
	for weapon_class in CLASSES:
		var entry: Variant = classes.get(weapon_class) if classes is Dictionary else null
		if not entry is Dictionary:
			found.append("projectiles.json: no class %s" % weapon_class)
			continue
		if float(entry.get("speed", 0.0)) <= 0.0 or float(entry.get("size", 0.0)) <= 0.0:
			found.append("projectiles.json: %s needs a speed and size above 0" % weapon_class)
		if not str(entry.get("spread_pattern", "")) in PATTERNS:
			found.append("projectiles.json: %s spread_pattern must be one of %s" % [weapon_class, PATTERNS])
	var types: Variant = table.get("round_types", {})
	for kind in ROUND_TYPES:
		var entry: Variant = types.get(kind) if types is Dictionary else null
		if not entry is Dictionary or float(entry.get("speed", 0.0)) <= 0.0 or float(entry.get("size", 0.0)) <= 0.0:
			found.append("projectiles.json: round type %s needs a speed and size multiplier above 0" % kind)
	if types is Dictionary and types.has("ap") and types.has("soft") and types.ap is Dictionary and types.soft is Dictionary:
		if float(types.ap.get("speed", 1.0)) <= 1.0 or float(types.soft.get("speed", 1.0)) >= 1.0 \
				or float(types.ap.get("size", 1.0)) >= 1.0 or float(types.soft.get("size", 1.0)) <= 1.0:
			found.append("projectiles.json: AP rounds must be faster and smaller, soft rounds slower and bigger")
	var sides: Variant = table.get("sides", {})
	if not sides is Dictionary or float(sides.get("player", 0.0)) <= 0.0 or float(sides.get("ai", 0.0)) <= 0.0:
		found.append("projectiles.json: sides needs player and ai speed scales above 0")
	var colors: Variant = table.get("colors", {})
	for kind in ["player", "hostile", "neutral"]:
		if not colors is Dictionary or not colors.get(kind) is Array or (colors[kind] as Array).size() < 3:
			found.append("projectiles.json: colour %s needs [r, g, b]" % kind)
	var limits: Variant = table.get("budget", {})
	if not limits is Dictionary or int(limits.get("live", 0)) < 50 or float(limits.get("update_ms", 0.0)) <= 0.0 \
			or float(limits.get("effects_ratio", 0.0)) < 1.0:
		found.append("projectiles.json: budget needs live (50 or more), update_ms above 0 and effects_ratio of 1 or more")
	return found
