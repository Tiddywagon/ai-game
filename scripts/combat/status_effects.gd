class_name StatusEffects
extends RefCounted
## Status effects on one actor (DESIGN.md §13.5.1; plan E21a): burn, poison, chill (stacks; enough
## freeze), freeze, shock, slow, bleed and charm, tuned in data/config/status_effects.json. Every actor
## has one (Actor.statuses), so anything can carry them: special weapons' rounds, blasts, puddles and
## chains put them on (EffectModules "status"), and E21b's relics and synergies use the same modules.
## One status of a kind per actor: a second source adds stacks (up to the kind's max) and refreshes the
## duration, so a burn from a weapon and one from a relic share one burn. A boss takes its kind's
## "boss" share of the duration and damage (0: immune; bosses never freeze or fall for a charm).
## Burn and poison deal damage over time, shared over every body part that still has HP
## (BodyHealth.status_damage()); shock deals a little at once and stuns briefly; chill slows per stack
## and freezes at freeze_at stacks (can't move, shoot or roll); slow slows; bleed starts the ordinary
## bleeds of §13.5 (a light one, a heavy one at heavy_at stacks); charm turns the actor to its
## charmer's side for a while (Actor.is_hostile()). The HUD shows the player's (Hud), and every other
## actor's float over its head (StatusMarks). problems() runs when the items load (ItemDB).

## A status started, stacked or ran out.
signal changed

const PATH := "res://data/config/status_effects.json"
const KINDS: Array[String] = ["burn", "poison", "chill", "freeze", "shock", "slow", "bleed", "charm"]
## Kinds that deal damage every tick.
const OVER_TIME: Array[String] = ["burn", "poison"]

static var _data := {}

var actor: Actor
## kind -> {"stacks": int, "left": seconds, "stun": seconds (shock), "source": the Actor who put it on
## (null if gone)}.
var active := {}
## Damage the statuses dealt so far, by kind (tests and the raid's numbers read it).
var dealt := {}


func _init(owner: Actor) -> void:
	actor = owner


# --- The file ---------------------------------------------------------------------------------------

static func data() -> Dictionary:
	if _data.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_data = parsed if parsed is Dictionary else {}
	return _data


## Reads the file again (tests that change it).
static func reload() -> void:
	_data = {}


## Kind `kind`'s entry ({} if there's none).
static func entry(kind: String) -> Dictionary:
	return PmcAi.dict(PmcAi.dict(data().get("statuses")).get(kind))


static func number(kind: String, key: String, fallback := 0.0) -> float:
	return PmcAi.number(entry(kind), key, fallback)


static func color(kind: String) -> Color:
	var rgb: Variant = entry(kind).get("color", [1, 1, 1])
	return Color(float(rgb[0]), float(rgb[1]), float(rgb[2])) if rgb is Array and (rgb as Array).size() >= 3 else Color.WHITE


static func tag(kind: String) -> String:
	return str(entry(kind).get("tag", kind.to_upper()))


static func title(kind: String) -> String:
	return str(entry(kind).get("name", kind.capitalize()))


## The trigger "slow time": enemies and their rounds go at this share of their speed.
static func slow_time_factor() -> float:
	return clampf(PmcAi.number(PmcAi.dict(data().get("slow_time")), "factor", 0.35), 0.05, 1.0)


# --- Putting them on --------------------------------------------------------------------------------

## True if this actor is a boss (its statuses last the kind's "boss" share).
func is_boss() -> bool:
	return actor != null and actor.get("role") == &"boss"


## The share of a status of `kind` this actor takes: 1, or the kind's boss share for a boss (0: immune).
func resistance(kind: String) -> float:
	return clampf(number(kind, "boss", 1.0), 0.0, 1.0) if is_boss() else 1.0


## Puts `stacks` of `kind` on, from `source` (who gets the credit). False if it didn't take: an unknown
## kind, a dead actor, or immune (a boss to charm and freeze). `origin`: what put it on when no one did (a
## floor's hazard, FloorHazard: "Fire patch"), named on the death screen.
func apply(kind: String, stacks := 1, source: Actor = null, origin := "") -> bool:
	if actor == null or actor.is_dead or stacks <= 0 or entry(kind).is_empty():
		return false
	var resist := resistance(kind)
	if resist <= 0.0:
		return false
	var duration := number(kind, "duration", 1.0) * resist
	var cap := maxi(int(number(kind, "max_stacks", 1.0)), 1)
	var current: Dictionary = active.get(kind, {"stacks": 0, "left": 0.0, "stun": 0.0, "source": null})
	current.stacks = mini(int(current.stacks) + stacks, cap)
	current.left = maxf(float(current.left), duration)
	if source:
		current.source = source
	current.origin = origin if source == null else ""
	match kind:
		"chill":
			var freeze_at := int(number("chill", "freeze_at", 5.0))
			if current.stacks >= freeze_at:
				if resistance("freeze") > 0.0:
					active.erase("chill")
					apply("freeze", 1, source)
					return true
				current.stacks = maxi(freeze_at - 1, 1)  # A boss that can't freeze stays one short of it.
		"shock":
			current.stun = number("shock", "stun", 0.3) * resist
			_damage("shock", number("shock", "damage", 0.0) * resist, source, origin)
		"bleed":
			_bleed(int(current.stacks) >= int(number("bleed", "heavy_at", 3.0)), source, origin)
		"charm":
			current.stacks = 1
	if actor.is_dead:
		return true
	active[kind] = current
	if kind == "charm":
		actor.on_charmed(source)
	changed.emit()
	return true


## True while `kind` is on.
func has(kind: String) -> bool:
	return active.has(kind)


func stacks(kind: String) -> int:
	return int(active[kind].stacks) if active.has(kind) else 0


func left(kind: String) -> float:
	return float(active[kind].left) if active.has(kind) else 0.0


## Every physics tick: damage over time, and stacks running out.
func tick(delta: float) -> void:
	if active.is_empty():
		return
	var ended: Array[String] = []
	for kind: String in active:
		var current: Dictionary = active[kind]
		current.left = float(current.left) - delta
		current.stun = maxf(float(current.get("stun", 0.0)) - delta, 0.0)
		if kind in OVER_TIME:
			_damage(kind, number(kind, "dps", 0.0) * int(current.stacks) * resistance(kind) * delta, current.source, str(current.get("origin", "")))
			if actor.is_dead:
				return
		if float(current.left) <= 0.0:
			ended.append(kind)
	for kind in ended:
		active.erase(kind)
		if kind == "charm":
			actor.on_charm_ended()
	if not ended.is_empty():
		changed.emit()


## Takes every status off (healed, or a new floor).
func clear() -> void:
	var charmed := active.has("charm")
	active.clear()
	if charmed:
		actor.on_charm_ended()
	changed.emit()


# --- What they do -------------------------------------------------------------------------------------

## Movement speed ×: 0 frozen, chill's slow per stack (never below 20%), slow's factor.
func speed_multiplier() -> float:
	if active.is_empty():
		return 1.0
	if active.has("freeze"):
		return 0.0
	var multiplier := 1.0
	if active.has("chill"):
		multiplier *= maxf(1.0 - number("chill", "slow_per_stack", 0.1) * stacks("chill"), 0.2)
	if active.has("slow"):
		multiplier *= clampf(number("slow", "factor", 0.7), 0.1, 1.0)
	return multiplier


## False while frozen or stunned by a shock: no moving, shooting or rolling.
func can_act() -> bool:
	if active.is_empty():
		return true
	return not active.has("freeze") and float(active.get("shock", {}).get("stun", 0.0)) <= 0.0


## Whoever charmed this actor (it fights on their side), or null.
func charmer() -> Actor:
	if not active.has("charm"):
		return null
	var source: Variant = active.charm.source
	return source if is_instance_valid(source) and not (source as Actor).is_dead else null


## What's on, for the HUD and the marks: [{"kind", "tag", "name", "color", "stacks", "left"}], in KINDS order.
func list() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for kind in KINDS:
		if active.has(kind):
			result.append({"kind": kind, "tag": tag(kind), "name": title(kind), "color": color(kind), "stacks": stacks(kind),
				"left": left(kind)})
	return result


func _damage(kind: String, amount: float, source: Variant, origin := "") -> void:
	if is_instance_valid(source):
		amount *= (source as Actor).status_damage_multiplier(kind)  # Relics and synergies: more burn, poison, shock.
	if amount <= 0.0 or actor.health == null or actor.health.is_dead:
		return
	var cause := {"kind": "status", "status": kind, "part": BodyHealth.Part.THORAX, "damage": amount}
	if is_instance_valid(source):
		cause.attacker = (source as Actor).display_name()
		cause.weapon = (source as Actor).weapon.display_name()
	elif origin != "":
		cause.weapon = origin  # A floor's hazard: "Burning (Fire patch)".
	actor.health.status_damage(amount, cause)
	dealt[kind] = float(dealt.get(kind, 0.0)) + amount
	if actor.health.is_dead and is_instance_valid(source):
		(source as Actor).on_status_kill(actor)


## A bleed from a status: light on a random part that has HP (not the head), heavy if `heavy`.
func _bleed(heavy: bool, source: Variant, origin := "") -> void:
	var parts: Array[int] = []
	for part in BodyHealth.Part.size():
		if part != BodyHealth.Part.HEAD and actor.health.hp[part] > 0.0:
			parts.append(part)
	if parts.is_empty():
		return
	var part: int = parts[randi() % parts.size()]
	for existing in parts:  # A heavy bleed goes where a light one already is.
		if heavy and actor.health.bleeds[existing] == BodyHealth.Bleed.LIGHT:
			part = existing
			break
	var cause := {"kind": "shot", "part": part, "damage": 0.0}
	if is_instance_valid(source):
		cause.attacker = (source as Actor).display_name()
		cause.weapon = (source as Actor).weapon.display_name()
	elif origin != "":
		cause = {"kind": "hazard", "part": part, "damage": 0.0, "weapon": origin}
	actor.health.start_bleed(part, BodyHealth.Bleed.HEAVY if heavy else BodyHealth.Bleed.LIGHT, cause)


# --- The data check ------------------------------------------------------------------------------------

## What's wrong with status_effects.json (empty when it's fine).
static func problems() -> Array[String]:
	return problems_of(data())


static func problems_of(table: Dictionary) -> Array[String]:
	var found: Array[String] = []
	var statuses := PmcAi.dict(table.get("statuses"))
	for kind in KINDS:
		var row := PmcAi.dict(statuses.get(kind))
		if row.is_empty():
			found.append("status_effects.json: no status %s" % kind)
			continue
		if str(row.get("name", "")) == "" or str(row.get("tag", "")) == "":
			found.append("status_effects.json: %s needs a name and a tag" % kind)
		var rgb: Variant = row.get("color")
		if not rgb is Array or (rgb as Array).size() < 3:
			found.append("status_effects.json: %s needs a colour [r, g, b]" % kind)
		if PmcAi.number(row, "duration", 0.0) <= 0.0 or int(PmcAi.number(row, "max_stacks", 0.0)) < 1:
			found.append("status_effects.json: %s needs a duration above 0 and max_stacks of 1 or more" % kind)
		var boss := PmcAi.number(row, "boss", -1.0)
		if boss < 0.0 or boss > 1.0:
			found.append("status_effects.json: %s: boss must be a share 0-1" % kind)
	for kind in OVER_TIME:
		if PmcAi.number(PmcAi.dict(statuses.get(kind)), "dps", 0.0) <= 0.0:
			found.append("status_effects.json: %s needs dps above 0" % kind)
	var chill := PmcAi.dict(statuses.get("chill"))
	if int(PmcAi.number(chill, "freeze_at", 0.0)) < 2 or int(PmcAi.number(chill, "freeze_at", 0.0)) > int(PmcAi.number(chill, "max_stacks", 0.0)):
		found.append("status_effects.json: chill.freeze_at must be 2 or more and no more than its max_stacks")
	var slow_stack := PmcAi.number(chill, "slow_per_stack", 0.0)
	if slow_stack <= 0.0 or slow_stack >= 0.5:
		found.append("status_effects.json: chill.slow_per_stack must be above 0 and below 0.5")
	var slow := PmcAi.dict(statuses.get("slow"))
	if PmcAi.number(slow, "factor", 0.0) <= 0.0 or PmcAi.number(slow, "factor", 0.0) >= 1.0:
		found.append("status_effects.json: slow.factor must be above 0 and below 1")
	if PmcAi.number(PmcAi.dict(statuses.get("shock")), "stun", -1.0) < 0.0:
		found.append("status_effects.json: shock needs stun (seconds, 0 or more)")
	var bleed := PmcAi.dict(statuses.get("bleed"))
	if int(PmcAi.number(bleed, "heavy_at", 0.0)) < 2 or int(PmcAi.number(bleed, "heavy_at", 0.0)) > int(PmcAi.number(bleed, "max_stacks", 0.0)):
		found.append("status_effects.json: bleed.heavy_at must be 2 or more and no more than its max_stacks")
	for kind in ["freeze", "charm"]:
		if PmcAi.number(PmcAi.dict(statuses.get(kind)), "boss", 1.0) != 0.0:
			found.append("status_effects.json: bosses never %s (boss 0)" % ("freeze" if kind == "freeze" else "fall for a charm"))
	var factor := PmcAi.number(PmcAi.dict(table.get("slow_time")), "factor", 0.0)
	if factor <= 0.0 or factor >= 1.0:
		found.append("status_effects.json: slow_time.factor must be above 0 and below 1")
	return found
