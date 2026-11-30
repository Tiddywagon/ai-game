class_name EnemyPatterns
extends RefCounted
## data/config/enemy_patterns.json (DESIGN.md §4.5): the enemies' bullet patterns, their warning tells
## and the shooting profiles of Scavs, boss guards and bosses (an AI PMC's is pmc_ai.json "shooting", a
## boss's signature patterns bosses.json "combat"). Read once; EnemyGunner plays them. The shapes are
## worked out here (directions(), volley_times()) so the tests can check them without a fight.
## problems() runs when the items load (ItemDB).

const PATH := "res://data/config/enemy_patterns.json"
## Patterns that go through the gun: one round from the magazine per projectile.
const GUN_TYPES: Array[String] = ["single", "burst"]
## Patterns that spend one round per volley and send several projectiles.
const VOLLEY_TYPES: Array[String] = ["fan", "ring", "spiral", "sweep", "shotgun"]
## The numbers each type needs (above 0 unless listed in ZERO_OK).
const TYPE_FIELDS := {
	"single": [],
	"burst": ["count", "interval"],
	"fan": ["count", "arc", "volleys"],
	"ring": ["count", "volleys"],
	"spiral": ["arms", "turn_rate", "rate", "duration"],
	"sweep": ["count", "arc", "sweep_time", "sweeps", "rate"],
	"shotgun": ["pellets", "arc", "volleys"],
}
const ZERO_OK: Array[String] = ["interval", "offset", "spacing", "jitter"]
const PROFILE_IDS: Array[String] = ["scav", "guard", "boss"]
## The most projectiles one pattern may send (a check on the data: the live budget is 400).
const MAX_PROJECTILES := 80

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_data = parsed if parsed is Dictionary else {}
	return _data


static func patterns() -> Dictionary:
	return PmcAi.dict(data().get("patterns"))


## The pattern `pattern_name` ({} if there's none).
static func pattern(pattern_name: String) -> Dictionary:
	return PmcAi.dict(patterns().get(pattern_name))


## Damage multiplier for an AI's rounds hitting another AI (never the player's, nor rounds at them).
static func ai_vs_ai_damage() -> float:
	return float(data().get("ai_vs_ai_damage", 1.0))


static func tells() -> Dictionary:
	return PmcAi.dict(data().get("tells"))


static func tell_color(boss: bool) -> Color:
	var rgb: Variant = tells().get("boss_color" if boss else "color", [1.0, 0.4, 0.1])
	return Color(float(rgb[0]), float(rgb[1]), float(rgb[2])) if rgb is Array and rgb.size() >= 3 else Color(1.0, 0.4, 0.1)


## The shooting profile `id` ("scav", "guard", "boss"; "pmc" is pmc_ai.json's "shooting").
static func profile(id: String) -> Dictionary:
	if id == "pmc":
		return PmcAi.dict(PmcAi.data().get("shooting"))
	return PmcAi.dict(PmcAi.dict(data().get("profiles")).get(id))


## True if `entry`'s rounds each come from the gun (single, burst); false for the volley types.
static func through_gun(entry: Dictionary) -> bool:
	return str(entry.get("type", "single")) in GUN_TYPES


## Seconds after the tell at which each volley (or each round of a burst) leaves.
static func volley_times(entry: Dictionary) -> PackedFloat32Array:
	var times := PackedFloat32Array()
	var kind := str(entry.get("type", "single"))
	match kind:
		"single":
			times.append(0.0)
		"burst":
			for i in maxi(int(entry.get("count", 1)), 1):
				times.append(i * float(entry.get("interval", 0.1)))
		"spiral":
			var step := 1.0 / maxf(float(entry.get("rate", 1.0)), 0.01)
			for i in maxi(floori(float(entry.get("duration", 0.0)) / step + 0.0001), 1):
				times.append(i * step)
		"sweep":
			# Evenly spaced from the start of the first sweep to the end of the last, about rate a second.
			var length := float(entry.get("sweep_time", 1.0)) * maxi(int(entry.get("sweeps", 1)), 1)
			var count := maxi(roundi(length * float(entry.get("rate", 1.0))) + 1, 2)
			for i in count:
				times.append(length * i / (count - 1))
		_:
			for i in maxi(int(entry.get("volleys", 1)), 1):
				times.append(i * float(entry.get("interval", 0.0)))
	return times


## Rounds the pattern takes from the magazine: one per projectile through the gun, one per volley else.
static func rounds_needed(entry: Dictionary) -> int:
	return volley_times(entry).size()


## Projectiles one volley sends (1 for the gun types: the gun's own pellets aside).
static func per_volley(entry: Dictionary) -> int:
	match str(entry.get("type", "single")):
		"fan", "ring":
			return maxi(int(entry.get("count", 1)), 1)
		"spiral":
			return maxi(int(entry.get("arms", 1)), 1)
		"sweep":
			return maxi(int(entry.get("count", 1)), 1)
		"shotgun":
			return maxi(int(entry.get("pellets", 1)), 1)
	return 1


## Directions (flat, unit) of volley number `volley` of `entry` aimed along `aim`. Angles turn about
## the vertical, positive anticlockwise seen from above. A shotgun burst scatters each pellet by up to
## its jitter (`rng`); every other shape is exact.
static func directions(entry: Dictionary, aim: Vector3, volley: int, rng: RandomNumberGenerator = null) -> Array[Vector3]:
	aim = Vector3(aim.x, 0.0, aim.z).normalized()
	if aim.is_zero_approx():
		aim = Vector3.FORWARD
	var result: Array[Vector3] = []
	for angle in angles(entry, volley, rng):
		result.append(aim.rotated(Vector3.UP, deg_to_rad(angle)))
	return result


## The angles (degrees off the aim) of volley `volley`'s projectiles (directions()).
static func angles(entry: Dictionary, volley: int, rng: RandomNumberGenerator = null) -> PackedFloat32Array:
	var result := PackedFloat32Array()
	var count := per_volley(entry)
	match str(entry.get("type", "single")):
		"fan":
			var arc := float(entry.get("arc", 0.0))
			for i in count:
				result.append(0.0 if count == 1 else lerpf(-arc / 2.0, arc / 2.0, float(i) / (count - 1)))
		"ring":
			var start := float(entry.get("offset", 0.0)) * volley
			for i in count:
				result.append(start + 360.0 * i / count)
		"spiral":
			var turned := float(entry.get("turn_rate", 0.0)) * volley_times(entry)[mini(volley, rounds_needed(entry) - 1)]
			for i in count:
				result.append(turned + 360.0 * i / count)
		"sweep":
			var centre := sweep_angle(entry, volley_times(entry)[mini(volley, rounds_needed(entry) - 1)])
			var spacing := float(entry.get("spacing", 0.0))
			for i in count:
				result.append(centre + (i - (count - 1) / 2.0) * spacing)
		"shotgun":
			var arc := float(entry.get("arc", 0.0))
			var jitter := float(entry.get("jitter", 0.0))
			for i in count:
				var angle := 0.0 if count == 1 else lerpf(-arc / 2.0, arc / 2.0, float(i) / (count - 1))
				result.append(angle + (rng.randf_range(-jitter, jitter) if rng and jitter > 0.0 else 0.0))
		_:
			result.append(0.0)
	return result


## Where a sweeping fan's centre points `t` seconds in: from -arc/2 to +arc/2 over sweep_time, then
## back, as many times as its sweeps.
static func sweep_angle(entry: Dictionary, t: float) -> float:
	var arc := float(entry.get("arc", 0.0))
	var length := maxf(float(entry.get("sweep_time", 1.0)), 0.01)
	var leg := mini(floori(t / length), maxi(int(entry.get("sweeps", 1)), 1) - 1)
	var share := clampf((t - leg * length) / length, 0.0, 1.0)
	if leg % 2 == 1:
		share = 1.0 - share
	return lerpf(-arc / 2.0, arc / 2.0, share)


## A weighted pick among `options` (a profile's patterns: pattern, weight, range, health) usable at
## `distance` metres with `health_share` of its HP left and at most `rounds` rounds in the gun
## (-1: any). "" if none fits.
static func pick(options: Array, distance: float, health_share: float, rounds: int, rng: RandomNumberGenerator) -> String:
	var fits: Array[Dictionary] = []
	var total := 0.0
	for option: Variant in options:
		if not option is Dictionary:
			continue
		var reach: Array = option.get("range", [0.0, 1000.0])
		var health: Array = option.get("health", [0.0, 1.0])
		if distance < float(reach[0]) or distance > float(reach[1]):
			continue
		if health_share < float(health[0]) or health_share > float(health[1]):
			continue
		var entry := pattern(str(option.get("pattern", "")))
		if entry.is_empty() or (rounds >= 0 and not through_gun(entry) and rounds_needed(entry) > rounds):
			continue
		fits.append(option)
		total += maxf(float(option.get("weight", 1.0)), 0.0)
	if fits.is_empty():
		return ""
	var roll := rng.randf() * total
	for option in fits:
		roll -= maxf(float(option.get("weight", 1.0)), 0.0)
		if roll <= 0.0:
			return str(option.pattern)
	return str(fits[-1].pattern)


## Where to aim to hit a target at `at` moving at `velocity` with a round fired from `from` at
## `speed` m/s: `lead` 0 is where it is, 1 where it will be when the round gets there (flat
## intercept; if the round can't catch it, as far as it would go in the round's flight time).
static func lead_point(from: Vector3, at: Vector3, velocity: Vector3, speed: float, lead: float) -> Vector3:
	velocity.y = 0.0
	if lead <= 0.0 or velocity.length_squared() < 0.0001 or speed <= 0.0:
		return at
	var offset := Vector3(at.x - from.x, 0.0, at.z - from.z)
	# |offset + velocity t| = speed t  ->  (v.v - s^2) t^2 + 2 (offset.v) t + offset.offset = 0
	var a := velocity.dot(velocity) - speed * speed
	var b := 2.0 * offset.dot(velocity)
	var c := offset.dot(offset)
	var t := offset.length() / speed
	if absf(a) > 0.0001:
		var disc := b * b - 4.0 * a * c
		if disc >= 0.0:
			var root := sqrt(disc)
			var t1 := (-b - root) / (2.0 * a)
			var t2 := (-b + root) / (2.0 * a)
			var best := INF
			for candidate in [t1, t2]:
				if candidate > 0.0 and candidate < best:
					best = candidate
			if best < INF:
				t = best
	return at + velocity * t * clampf(lead, 0.0, 1.0)


# --- Checks ----------------------------------------------------------------------------------------

## What's wrong with enemy_patterns.json, pmc_ai.json "shooting" and bosses.json "combat" (empty when
## it's all fine).
static func problems() -> Array[String]:
	return problems_of(data(), PmcAi.dict(PmcAi.data().get("shooting")), BossTable.maps())


static func problems_of(table: Dictionary, pmc: Dictionary, bosses: Dictionary) -> Array[String]:
	var found: Array[String] = []
	var all := PmcAi.dict(table.get("patterns"))
	if all.is_empty():
		found.append("enemy_patterns.json: no patterns")
	for pattern_name: String in all:
		found.append_array(_pattern_problems(pattern_name, all[pattern_name]))
	var tell_table := PmcAi.dict(table.get("tells"))
	for key in ["color", "boss_color"]:
		if not tell_table.get(key) is Array or (tell_table[key] as Array).size() < 3:
			found.append("enemy_patterns.json: tells %s needs [r, g, b]" % key)
	if float(table.get("ai_vs_ai_damage", 0.0)) < 1.0:
		found.append("enemy_patterns.json: ai_vs_ai_damage must be 1 or more")
	if float(tell_table.get("strength", 0.0)) <= 0.0:
		found.append("enemy_patterns.json: tells strength must be above 0")
	if float(tell_table.get("halo_scale", 1.15)) < 1.0:
		found.append("enemy_patterns.json: tells halo_scale must be at least 1 (the halo goes round the body)")
	if float(tell_table.get("ring_radius", 0.0)) > 0.0 and float(tell_table.get("ring_width", 0.2)) >= float(tell_table.get("ring_radius", 0.0)):
		found.append("enemy_patterns.json: tells ring_width must be less than ring_radius")
	var profiles := PmcAi.dict(table.get("profiles"))
	for id in PROFILE_IDS:
		found.append_array(_profile_problems("enemy_patterns.json profile %s" % id, PmcAi.dict(profiles.get(id)), all, id == "boss"))
	found.append_array(_profile_problems("pmc_ai.json shooting", pmc, all, false))
	var flip := PmcAi.dict(pmc.get("flip_cover"))
	if not (float(flip.get("chance", -1.0)) >= 0.0 and float(flip.get("chance", 2.0)) <= 1.0 and float(flip.get("radius", 0.0)) > 0.0):
		found.append("pmc_ai.json shooting: flip_cover needs a chance 0-1 and a radius above 0")
	for map_id: String in bosses:
		var entry := PmcAi.dict(bosses[map_id])
		var where := "bosses.json %s combat" % map_id
		var options: Variant = PmcAi.dict(entry.get("combat")).get("patterns")
		if not options is Array or (options as Array).size() < 2 or (options as Array).size() > 4:
			found.append("%s: needs two to four signature patterns" % where)
			continue
		var magazine := _boss_magazine(entry)
		for option: Variant in options:
			found.append_array(_option_problems(where, option, all))
			var shape := PmcAi.dict(all.get(str(PmcAi.dict(option).get("pattern", ""))))
			if shape.is_empty():
				continue
			if through_gun(shape):
				found.append("%s: %s is a gun pattern, not a signature" % [where, option.pattern])
			elif magazine > 0 and rounds_needed(shape) > magazine:
				found.append("%s: %s needs %d rounds, the boss's gun holds %d" % [where, option.pattern, rounds_needed(shape), magazine])
			if not bool(PmcAi.dict(shape.get("tell")).get("flash", false)) or not bool(PmcAi.dict(shape.get("tell")).get("sound", false)):
				found.append("%s: %s needs a wind-up tell (flash and sound)" % [where, option.pattern])
	return found


static func _pattern_problems(pattern_name: String, value: Variant) -> Array[String]:
	var found: Array[String] = []
	var where := "enemy_patterns.json pattern %s" % pattern_name
	if not value is Dictionary:
		return ["%s isn't an object" % where]
	var entry: Dictionary = value
	var kind := str(entry.get("type", ""))
	if not TYPE_FIELDS.has(kind):
		return ["%s: type must be one of %s" % [where, TYPE_FIELDS.keys()]]
	for field: String in TYPE_FIELDS[kind] + ["speed_scale", "size_scale"]:
		var number: Variant = entry.get(field)
		if not (number is float or number is int) or (float(number) <= 0.0 and not field in ZERO_OK and field != "turn_rate") or (field == "turn_rate" and is_zero_approx(float(number))):
			found.append("%s: %s must be a number%s" % [where, field, "" if field in ZERO_OK else (" other than 0" if field == "turn_rate" else " above 0")])
	if kind in ["fan", "ring", "shotgun"] and int(entry.get("volleys", 1)) > 1 and float(entry.get("interval", 0.0)) <= 0.0:
		found.append("%s: more than one volley needs an interval above 0" % where)
	if not kind in GUN_TYPES and float(entry.get("damage_scale", 0.0)) <= 0.0:
		found.append("%s: a volley pattern needs a damage_scale above 0" % where)
	var tell := PmcAi.dict(entry.get("tell"))
	if float(tell.get("glow", 0.0)) <= 0.0:
		found.append("%s: needs a tell glow time above 0 (every enemy shot is warned)" % where)
	if rounds_needed(entry) * per_volley(entry) > MAX_PROJECTILES:
		found.append("%s: sends %d projectiles, more than %d" % [where, rounds_needed(entry) * per_volley(entry), MAX_PROJECTILES])
	return found


static func _profile_problems(where: String, entry: Dictionary, all: Dictionary, boss: bool) -> Array[String]:
	var found: Array[String] = []
	if entry.is_empty():
		return ["%s: missing" % where]
	var options: Variant = entry.get("patterns")
	if not options is Array or (options as Array).is_empty():
		found.append("%s: needs patterns" % where)
	else:
		for option: Variant in options:
			found.append_array(_option_problems(where, option, all))
	for key in ["pause"] + (["signature_cooldown"] if boss else []):
		var pair: Variant = entry.get(key)
		if not pair is Array or (pair as Array).size() != 2 or float(pair[0]) < 0.0 or float(pair[1]) < float(pair[0]):
			found.append("%s: %s must be [min, max] seconds" % [where, key])
	if float(entry.get("lead", -1.0)) < 0.0 or float(entry.get("lead", 2.0)) > 1.0:
		found.append("%s: lead must be 0-1" % where)
	if float(entry.get("aim_error", -1.0)) < 0.0 or float(entry.get("turn_rate", 0.0)) <= 0.0:
		found.append("%s: needs an aim_error of 0 or more and a turn_rate above 0" % where)
	var roll := PmcAi.dict(entry.get("roll"))
	if float(roll.get("chance", -1.0)) < 0.0 or float(roll.get("chance", 2.0)) > 1.0 or float(roll.get("cooldown", 0.0)) <= 0.0 or float(roll.get("react", 0.0)) <= 0.0:
		found.append("%s: roll needs a chance 0-1, a cooldown and a react time above 0" % where)
	return found


static func _option_problems(where: String, option: Variant, all: Dictionary) -> Array[String]:
	if not option is Dictionary:
		return ["%s: a pattern choice isn't an object" % where]
	var found: Array[String] = []
	if not all.has(str(option.get("pattern", ""))):
		found.append("%s: no pattern %s in enemy_patterns.json" % [where, option.get("pattern", "")])
	for key in ["range", "health"]:
		var pair: Variant = option.get(key, [0.0, 1.0])
		if not pair is Array or (pair as Array).size() != 2 or float(pair[1]) < float(pair[0]):
			found.append("%s: %s's %s must be [min, max]" % [where, option.get("pattern", ""), key])
	if float(option.get("weight", 0.0)) <= 0.0:
		found.append("%s: %s needs a weight above 0" % [where, option.get("pattern", "")])
	return found


## The magazine of the boss's main gun (its first "weapons" entry), 0 if it has none.
static func _boss_magazine(entry: Dictionary) -> int:
	var weapons := PmcAi.dict(PmcAi.dict(entry.get("boss")).get("weapons"))
	for gun_id: String in weapons:
		var item := ItemDB.get_item(gun_id)
		if item and item.weapon:
			return item.weapon.magazine_size
	return 0
