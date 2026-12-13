class_name EffectModules
extends RefCounted
## Effect modules (DESIGN.md §6.9, §13.4.3; plan E21a): what special weapons (and, from E21b, relics and
## synergies) add to a round, as plain data. A set of modules is a Dictionary, module name -> its
## numbers; combine() stacks any number of sets into one, so they combine on any weapon, and Projectiles
## runs the result on every round (pooled data: no node per bullet). Shared numbers and caps are in
## data/config/special_weapons.json "modules".
##
## Bullet behaviours: bounce (wall bounces), pierce (bodies passed, -1 all), home (degrees a second it
## turns toward the nearest enemy), split ({count, after: metres, angle}), chain ({count, range, share}:
## lightning to nearby enemies), boomerang ({out: metres}: out and back, hitting on both legs), charge
## ({time, min, damage, speed}: hold to charge, release to fire), beam ({range, split, split_range}: a
## continuous ray), orbit ({radius: m, speed: degrees a second, time: s}: circles the shooter), explode ({radius, damage, on: hit,
## end or both}). The special weapons' own: stick (seconds a round stays stuck in a wall), pull ({radius,
## strength, bullets}: drags enemies, and swallows enemy rounds), reflect (metres: turns enemy rounds it
## touches into yours), ricochet (kills a round flies on from, to the next enemy), knockback (metres a
## second of push), trail and puddle ({status, radius, time; every: metres}: hazards along the path or
## where it lands), light ({time, range}: a flare's light where it lands), every ({n, damage, size,
## effects}: every nth shot is bigger and adds modules), spiral ({count, turn}: a bullet-hell spiral),
## no_reload (fires straight from the pool), gold ({per, bonus, max}: damage from your roubles), trick
## ({multiplier, pierce}: a 360 trick shot's own rule, the Golden 360's).
## Statuses: status ({kind: chance 0-1 a hit puts a stack on}: StatusEffects).
## Triggers: on_hit and on_kill ({action: value}: heal HP, money roubles, slow_time seconds, reload
## rounds (0: the whole magazine), shockwave damage around you, stamina points); relics and synergies (E21b,
## DESIGN.md §6.10) add on_roll (a roll starts), on_dodge (a roll's i-frames let a round through, once a
## roll), on_room_clear (a floor room you're in is cleared) and on_descend (you go down a floor), which the
## holder runs (Player.on_effect_trigger()), not the rounds.
## Relics' and synergies' own (BOOSTS): chain_plus (a chain jumps to that many more; a round without a
## chain arcs to that many when its shock lands), ghost (rounds pass through cover: CoverBox, flipped cover,
## containers; never walls or doors), phase (a ricochet flies through walls), twin (more rounds a shot, at
## relics.json twin damage), pellets (× a shot's pellets), crit ({chance, multiplier}: a shot's damage),
## spread ({status kind: metres}: a hit on a target with that status spreads a stack to enemies that near),
## shatter ({damage, radius}: a frozen enemy killed bursts, hurting its neighbours), bounce_window (seconds
## of flight a round's wall bounces are free) and bounce_damage (share more damage per bounce), charge_speed
## (× how fast a gun charges), slow_scale (× a slow_time trigger's seconds), slowmo_damage (share more damage
## while time is slowed), money_scale (× money a trigger pays), roll_spin (degrees a roll adds to a 360
## trick shot's spin).
##
## Stacking (combine()): counts add (bounce, pierce, ricochet, split's and chain's counts, knockback,
## home), with "all" (-1) piercing beating any count, each up to its cap; for the rest each number takes
## the larger (a split's distance the shorter), a blast's damage adds and its radius takes the larger;
## a status's chances add (a burn from a weapon and one from a relic share one burn on the target:
## StatusEffects); trigger values add. The weapon-only modules (boomerang, charge, beam, orbit, every,
## spiral, no_reload, trick) come from the first set that has them.

const PATH := "res://data/config/special_weapons.json"
const BEHAVIOURS: Array[String] = ["bounce", "pierce", "home", "split", "chain", "boomerang", "charge", "beam", "orbit", "explode"]
const EXTRAS: Array[String] = ["stick", "pull", "reflect", "ricochet", "knockback", "trail", "puddle", "light", "every", "spiral",
	"no_reload", "gold", "trick"]
const TRIGGERS: Array[String] = ["on_hit", "on_kill", "on_roll", "on_dodge", "on_room_clear", "on_descend"]
## The triggers a weapon's rounds fire (the rest are E21b's: relics and synergies).
const ROUND_TRIGGERS: Array[String] = ["on_hit", "on_kill"]
const ACTIONS: Array[String] = ["heal", "money", "slow_time", "reload", "shockwave", "stamina"]
const WEAPON_ONLY: Array[String] = ["boomerang", "charge", "beam", "orbit", "every", "spiral", "no_reload", "trick"]
## Relics' and synergies' modules (E21b).
const BOOSTS: Array[String] = ["chain_plus", "ghost", "phase", "twin", "pellets", "crit", "spread", "shatter", "bounce_window",
	"bounce_damage", "charge_speed", "slow_scale", "slowmo_damage", "money_scale", "roll_spin"]
## What the gun or the holder does, never a round (for_rounds() leaves them out).
const NOT_ROUNDS: Array[String] = ["on_roll", "on_dodge", "on_room_clear", "on_descend", "twin", "pellets", "crit", "charge_speed",
	"slow_scale", "slowmo_damage", "money_scale", "roll_spin", "stats"]
## Counts that add up (capped).
const ADDED: Array[String] = ["bounce", "pierce", "home", "ricochet", "knockback", "chain_plus", "twin"]

static var _data := {}


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_data = parsed if parsed is Dictionary else {}
	return _data


## Reads the file again (tests that change it).
static func reload() -> void:
	_data = {}


## A shared number from "modules".
static func number(key: String, fallback := 0.0) -> float:
	return PmcAi.number(PmcAi.dict(data().get("modules")), key, fallback)


## A number from one of the "modules" groups ("beam", "hazards").
static func group(name: String, key: String, fallback := 0.0) -> float:
	return PmcAi.number(PmcAi.dict(PmcAi.dict(data().get("modules")).get(name)), key, fallback)


## The cap on `key` (caps), or `fallback`.
static func cap(key: String, fallback := 99.0) -> float:
	return PmcAi.number(PmcAi.dict(PmcAi.dict(data().get("modules")).get("caps")), key, fallback)


## The most one trigger `action` can do at once.
static func trigger_cap(action: String) -> float:
	return PmcAi.number(PmcAi.dict(data().get("triggers")), action, 0.0)


# --- Stacking ---------------------------------------------------------------------------------------

## `sources` (sets of modules: the weapon's first, then relics', synergies') stacked into one set by the
## rules above, capped.
static func combine(sources: Array) -> Dictionary:
	var result := {}
	for source: Variant in sources:
		if not source is Dictionary:
			continue
		for key: String in source:
			var value: Variant = source[key]
			if key in WEAPON_ONLY:
				if not result.has(key):
					result[key] = value.duplicate(true) if value is Dictionary else value
			elif key in ADDED:
				if key == "pierce" and (int(value) < 0 or int(result.get("pierce", 0)) < 0):
					result.pierce = -1
				else:
					result[key] = float(result.get(key, 0)) + float(value)
			elif key == "status" or key in TRIGGERS or key == "stats":
				var into: Dictionary = result.get(key, {})
				for part: String in PmcAi.dict(value):
					into[part] = float(into.get(part, 0.0)) + float(value[part])
				result[key] = into
			elif key == "explode":
				var blast: Dictionary = result.get("explode", {})
				var adding := PmcAi.dict(value)
				var on := str(blast.get("on", adding.get("on", "hit")))
				if blast.has("on") and adding.has("on") and str(adding.on) != on:
					on = "both"
				blast.radius = maxf(float(blast.get("radius", 0.0)), float(adding.get("radius", 0.0)))
				blast.damage = float(blast.get("damage", 0.0)) + float(adding.get("damage", 0.0))
				blast.on = on
				result.explode = blast
			elif value is Dictionary:
				var merged: Dictionary = result.get(key, {}).duplicate()
				for part: String in value:
					var adding: Variant = value[part]
					if not merged.has(part):
						merged[part] = adding
					elif PmcAi.is_number(adding):
						if key == "split" and part == "after":
							merged[part] = minf(float(merged[part]), float(adding))
						elif part == "count":
							merged[part] = float(merged[part]) + float(adding)
						else:
							merged[part] = maxf(float(merged[part]), float(adding))
				result[key] = merged
			elif PmcAi.is_number(value):
				result[key] = maxf(float(result.get(key, 0.0)), float(value))
			elif not result.has(key):
				result[key] = value
	_cap(result)
	return result


## `modules` without what only the gun or its holder uses (NOT_ROUNDS): what a round carries.
static func for_rounds(modules: Dictionary) -> Dictionary:
	var result := {}
	for key: String in modules:
		if not key in NOT_ROUNDS:
			result[key] = modules[key]
	return result


static func _cap(result: Dictionary) -> void:
	if result.has("chain_plus") and result.has("chain"):
		result.chain.count = float(result.chain.get("count", 0)) + float(result.chain_plus)  # Battery Pack: one more jump.
	for key in ["bounce", "home", "ricochet", "knockback", "chain_plus", "twin"]:
		if result.has(key):
			result[key] = minf(float(result[key]), cap(key))
	if result.has("pierce") and int(result.pierce) >= 0:
		result.pierce = mini(int(result.pierce), int(cap("pierce")))
	for key in ["split", "chain"]:
		if result.has(key):
			result[key].count = minf(float(result[key].get("count", 1)), cap(key))
	if result.has("explode"):
		result.explode.radius = minf(float(result.explode.radius), cap("explode_radius"))
	if result.has("pellets"):
		result.pellets = minf(float(result.pellets), cap("pellets"))
	if result.has("status"):
		for kind: String in result.status:
			result.status[kind] = clampf(float(result.status[kind]), 0.0, cap("status_chance", 1.0))
	for trigger in TRIGGERS:
		for action: String in PmcAi.dict(result.get(trigger)):
			var limit := trigger_cap(action)
			if limit > 0.0:
				result[trigger][action] = minf(float(result[trigger][action]), limit)


# --- Text -----------------------------------------------------------------------------------------

## One line per module for tooltips and the examine panel, e.g. "Bounces off walls 2×".
static func lines(modules: Dictionary) -> Array[String]:
	var result: Array[String] = []
	for key: String in BEHAVIOURS + EXTRAS:
		if not modules.has(key):
			continue
		var value: Variant = modules[key]
		var entry := PmcAi.dict(value)
		match key:
			"bounce":
				result.append("Bounces off walls %d×" % int(value))
			"pierce":
				result.append("Pierces every body in its path" if int(value) < 0 else "Pierces %d bod%s" % [int(value), "y" if int(value) == 1 else "ies"])
			"home":
				result.append("Homes in on enemies (%d°/s)" % int(value))
			"split":
				result.append("Splits into %d after %s m" % [int(entry.get("count", 2)), _short(entry.get("after", 5))])
			"chain":
				result.append("Chain lightning to %d enem%s" % [int(entry.get("count", 1)), "y" if int(entry.get("count", 1)) == 1 else "ies"])
			"boomerang":
				result.append("Flies out %s m and comes back, hitting both ways" % _short(entry.get("out", 10)))
			"charge":
				result.append("Hold to charge (%s s), release to fire: up to %s× damage" % [_short(entry.get("time", 1)), _short(entry.get("damage", 2))])
			"beam":
				result.append("Continuous beam" + (", splits into %d on a hit" % int(entry.get("split", 0)) if int(entry.get("split", 0)) > 0 else ""))
			"orbit":
				result.append("Rounds orbit you for %s s" % _short(entry.get("time", 3)))
			"explode":
				result.append("Explodes %s (%s m)" % ["on contact" if str(entry.get("on", "hit")) == "hit" else ("at the end" if str(entry.get("on")) == "end" else "on contact and at the end"),
					_short(entry.get("radius", 2))])
			"stick":
				result.append("Sticks in walls")
			"pull":
				result.append("Pulls enemies in" + (" and swallows their rounds" if bool(entry.get("bullets", false)) else ""))
			"reflect":
				result.append("Turns enemy rounds it touches against them")
			"ricochet":
				result.append("Flies on to the next enemy after a kill (%d×)" % int(value))
			"knockback":
				result.append("Knocks back")
			"trail":
				result.append("Leaves a trail of %s" % StatusEffects.title(str(entry.get("status", "burn"))).to_lower())
			"puddle":
				result.append("Leaves %s puddles" % str(entry.get("status", "poison")))
			"light":
				result.append("Lights up where it lands")
			"every":
				result.append("Every %s shot is a massive round" % _ordinal(int(entry.get("n", 10))))
			"spiral":
				result.append("Fires a spiral of %d rounds" % int(entry.get("count", 6)))
			"no_reload":
				result.append("Never needs reloading")
			"gold":
				result.append("More damage the more roubles you have (up to +%d%%)" % roundi(float(entry.get("max", 0.3)) * 100.0))
			"trick":
				result.append("360 trick shots deal ×%s damage%s" % [_short(entry.get("multiplier", 3)), " and pierce" if bool(entry.get("pierce", false)) else ""])
	for key: String in BOOSTS:
		if not modules.has(key):
			continue
		var value: Variant = modules[key]
		var entry := PmcAi.dict(value)
		match key:
			"chain_plus":
				result.append("Shock chains to %d more enem%s" % [int(value), "y" if int(value) == 1 else "ies"])
			"ghost":
				result.append("Rounds pass through cover")
			"phase":
				result.append("Ricochets fly through walls")
			"twin":
				result.append("Every shot fires %d more bullet%s" % [int(value), "" if int(value) == 1 else "s"])
			"pellets":
				result.append("×%s pellets" % _short(value))
			"crit":
				result.append("%s crit for ×%s damage" % ["Shots" if PmcAi.number(entry, "chance") >= 0.999 else "%d%% of shots" % roundi(PmcAi.number(entry, "chance") * 100.0),
					_short(entry.get("multiplier", 2))])
			"spread":
				for kind: String in entry:
					result.append("%s spreads to enemies within %s m" % [StatusEffects.title(kind), _short(entry[kind])])
			"shatter":
				result.append("Frozen enemies shatter when killed (%s m)" % _short(entry.get("radius", 3)))
			"bounce_window":
				result.append("Unlimited bounces for %s s" % _short(value))
			"bounce_damage":
				result.append("+%d%% damage per bounce" % roundi(float(value) * 100.0))
			"charge_speed":
				result.append("Charges ×%s faster" % _short(value))
			"slow_scale":
				result.append("Slow-mo lasts ×%s" % _short(value))
			"slowmo_damage":
				result.append("+%d%% damage during slow-mo" % roundi(float(value) * 100.0))
			"money_scale":
				result.append("×%s roubles from triggers" % _short(value))
			"roll_spin":
				result.append("A roll counts as %d° of a 360 spin" % int(value))
	for kind: String in PmcAi.dict(modules.get("status")):
		var chance := float(modules.status[kind])
		result.append("%s%s" % [StatusEffects.title(kind), "" if chance >= 0.999 else " (%d%% a hit)" % roundi(chance * 100.0)])
	for trigger in TRIGGERS:
		for action: String in PmcAi.dict(modules.get(trigger)):
			result.append("%s: %s" % [TRIGGER_TEXT.get(trigger, trigger), _action_text(action, float(modules[trigger][action]))])
	return result


const TRIGGER_TEXT := {"on_hit": "On a hit", "on_kill": "On a kill", "on_roll": "On a roll", "on_dodge": "On a dodge",
	"on_room_clear": "Room cleared", "on_descend": "Down a floor"}


static func _action_text(action: String, value: float) -> String:
	match action:
		"shockwave":
			return "a %s-damage shockwave around you" % _short(value)
		"stamina":
			return "+%s stamina" % _short(value)
		"heal":
			return "heal %s HP" % _short(value)
		"money":
			return "RUB %d" % roundi(value)
		"slow_time":
			return "enemies and their rounds slow down for %s s" % _short(value)
		"reload":
			return "instant reload" if value <= 0.0 else "%d round%s back" % [roundi(value), "" if roundi(value) == 1 else "s"]
	return action


static func _short(value: Variant) -> String:
	var number := float(value)
	return str(roundi(number)) if is_equal_approx(number, roundf(number)) else "%.1f" % number


static func _ordinal(n: int) -> String:
	var suffix := "th"
	if n % 100 < 11 or n % 100 > 13:
		suffix = {1: "st", 2: "nd", 3: "rd"}.get(n % 10, "th")
	return "%d%s" % [n, suffix]


# --- The data check ------------------------------------------------------------------------------------

## What's wrong with the module set `modules` (`label` names it in the messages).
static func problems_of(modules: Dictionary, label: String) -> Array[String]:
	var found: Array[String] = []
	for key: String in modules:
		var value: Variant = modules[key]
		var entry := PmcAi.dict(value)
		var bad := ""
		match key:
			"bounce", "ricochet":
				bad = "" if PmcAi.is_number(value) and int(value) >= 1 else "a count of 1 or more"
			"pierce":
				bad = "" if PmcAi.is_number(value) and (int(value) >= 1 or int(value) == -1) else "a count of 1 or more, or -1 for all"
			"home", "knockback", "stick", "reflect":
				bad = "" if PmcAi.is_number(value) and float(value) > 0.0 else "a number above 0"
			"split":
				bad = "" if PmcAi.number(entry, "count") >= 2 and PmcAi.number(entry, "after") > 0.0 and PmcAi.number(entry, "angle", -1.0) >= 0.0 else "count (2+), after (m) and angle"
			"chain":
				bad = "" if PmcAi.number(entry, "count") >= 1 and PmcAi.number(entry, "range") > 0.0 and PmcAi.number(entry, "share") > 0.0 and PmcAi.number(entry, "share") <= 1.0 \
					else "count (1+), range (m) and share (0-1)"
			"boomerang":
				bad = "" if PmcAi.number(entry, "out") > 0.0 else "out (metres)"
			"charge":
				bad = "" if PmcAi.number(entry, "time") > 0.0 and PmcAi.number(entry, "min", -1.0) >= 0.0 and PmcAi.number(entry, "min", -1.0) <= 1.0 \
					and PmcAi.number(entry, "damage") >= 1.0 and PmcAi.number(entry, "speed") > 0.0 else "time, min (0-1), damage (1+) and speed"
			"beam":
				bad = "" if PmcAi.number(entry, "range") > 0.0 and PmcAi.number(entry, "split", -1.0) >= 0.0 else "range (m) and split (0+)"
			"orbit":
				bad = "" if PmcAi.number(entry, "radius") > 0.0 and PmcAi.number(entry, "speed") > 0.0 and PmcAi.number(entry, "time") > 0.0 else "radius, speed and time"
			"explode":
				bad = "" if PmcAi.number(entry, "radius") > 0.0 and PmcAi.number(entry, "damage", -1.0) >= 0.0 and str(entry.get("on", "")) in ["hit", "end", "both"] \
					else "radius, damage and on (hit, end or both)"
			"pull":
				bad = "" if PmcAi.number(entry, "radius") > 0.0 and PmcAi.number(entry, "strength") > 0.0 else "radius and strength"
			"trail", "puddle":
				bad = "" if str(entry.get("status", "")) in StatusEffects.KINDS and PmcAi.number(entry, "radius") > 0.0 and PmcAi.number(entry, "time") > 0.0 \
					and (key == "puddle" or PmcAi.number(entry, "every") > 0.0) else "status (a kind), radius and time" + (" and every" if key == "trail" else "")
			"light":
				bad = "" if PmcAi.number(entry, "time") > 0.0 and PmcAi.number(entry, "range") > 0.0 else "time and range"
			"every":
				bad = "" if PmcAi.number(entry, "n") >= 2 and PmcAi.number(entry, "damage") >= 1.0 and PmcAi.number(entry, "size") > 0.0 else "n (2+), damage (1+) and size"
				if bad == "":
					found.append_array(problems_of(PmcAi.dict(entry.get("effects")), label + " every"))
			"spiral":
				bad = "" if PmcAi.number(entry, "count") >= 2 and PmcAi.number(entry, "turn", -1.0) >= 0.0 else "count (2+) and turn"
			"no_reload":
				bad = "" if value is bool and value else "true"
			"gold":
				bad = "" if PmcAi.number(entry, "per") > 0.0 and PmcAi.number(entry, "bonus") > 0.0 and PmcAi.number(entry, "max") > 0.0 else "per, bonus and max"
			"trick":
				bad = "" if PmcAi.number(entry, "multiplier") >= 1.0 else "multiplier (1+)"
			"status":
				for kind: String in entry:
					if not kind in StatusEffects.KINDS or not PmcAi.is_number(entry[kind]) or float(entry[kind]) <= 0.0 or float(entry[kind]) > 1.0:
						bad = "kinds of status with a chance above 0 up to 1"
				if not value is Dictionary or entry.is_empty():
					bad = "kinds of status with a chance above 0 up to 1"
			"stats":
				bad = "" if value is Dictionary else "stat changes"
			"chain_plus", "twin":
				bad = "" if PmcAi.is_number(value) and int(value) >= 1 else "a count of 1 or more"
			"ghost", "phase":
				bad = "" if value is bool and value else "true"
			"pellets", "charge_speed", "slow_scale", "money_scale":
				bad = "" if PmcAi.is_number(value) and float(value) > 1.0 else "a multiplier above 1"
			"bounce_window", "bounce_damage", "slowmo_damage", "roll_spin":
				bad = "" if PmcAi.is_number(value) and float(value) > 0.0 else "a number above 0"
			"crit":
				bad = "" if PmcAi.number(entry, "chance") > 0.0 and PmcAi.number(entry, "chance") <= 1.0 and PmcAi.number(entry, "multiplier") > 1.0 \
					else "chance (0-1) and multiplier (above 1)"
			"spread":
				for kind: String in entry:
					if not kind in StatusEffects.KINDS or not PmcAi.is_number(entry[kind]) or float(entry[kind]) <= 0.0:
						bad = "status kinds with a reach in metres"
				if entry.is_empty():
					bad = "status kinds with a reach in metres"
			"shatter":
				bad = "" if PmcAi.number(entry, "damage") > 0.0 and PmcAi.number(entry, "radius") > 0.0 else "damage and radius"
			_:
				if key in TRIGGERS:
					for action: String in entry:
						if not action in ACTIONS or not PmcAi.is_number(entry[action]) or float(entry[action]) < 0.0:
							bad = "actions (%s) with values of 0 or more" % ", ".join(ACTIONS)
					if not value is Dictionary or entry.is_empty():
						bad = "actions (%s) with values of 0 or more" % ", ".join(ACTIONS)
				else:
					bad = "a known module (%s)" % ", ".join(BEHAVIOURS + EXTRAS + BOOSTS + ["status"] + TRIGGERS)
		if bad != "":
			found.append("%s: %s needs %s" % [label, key, bad])
	if modules.has("beam") and (modules.has("charge") or modules.has("orbit") or modules.has("boomerang")):
		found.append("%s: a beam can't also charge, orbit or boomerang" % label)
	return found


## What's wrong with special_weapons.json's shared numbers.
static func config_problems() -> Array[String]:
	var found: Array[String] = []
	var table := data()
	if table.is_empty():
		return ["special_weapons.json: missing or not a JSON object"]
	for key in ["bounce", "pierce", "home", "split", "chain", "ricochet", "knockback", "explode_radius", "status_chance", "chain_plus", "twin", "pellets"]:
		if cap(key, -1.0) <= 0.0:
			found.append("special_weapons.json: modules.caps.%s must be above 0" % key)
	for key in ["home_range", "home_cone", "split_damage", "chain_damage", "chain_range", "ricochet_range", "orbit_rehit", "pull_bullets"]:
		if number(key, -1.0) <= 0.0:
			found.append("special_weapons.json: modules.%s must be above 0" % key)
	for key in ["split_damage", "chain_damage", "explode_edge"]:
		if number(key, -1.0) < 0.0 or number(key, -1.0) > 1.0:
			found.append("special_weapons.json: modules.%s must be a share 0-1" % key)
	for key in ["width", "life", "split_angle", "cap"]:
		if group("beam", key, -1.0) <= 0.0:
			found.append("special_weapons.json: modules.beam.%s must be above 0" % key)
	for key in ["tick", "cap", "lights"]:
		if group("hazards", key, -1.0) <= 0.0:
			found.append("special_weapons.json: modules.hazards.%s must be above 0" % key)
	for action in ACTIONS:
		if PmcAi.number(PmcAi.dict(table.get("triggers")), action, -1.0) < 0.0:
			found.append("special_weapons.json: triggers.%s must be 0 or more" % action)
	return found
