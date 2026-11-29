class_name EnemyGunner
extends RefCounted
## How an AI shoots and dodges (DESIGN.md §4.5): it plays bullet patterns (EnemyPatterns) instead of
## holding the trigger. Each pattern starts with its tell: a warning glow on the body for the
## pattern's glow time (a boss's signature also flashes white and plays the wind-up tone); then its
## rounds leave on the pattern's schedule (single and burst through the gun, one round each; the volley
## types one round per volley through Weapon.fire_volley()), then a pause from the profile, then the
## next. Its profile (EnemyPatterns.profile(): Scav, guard, boss, or an AI PMC's pmc_ai.json
## "shooting") picks the pattern by range, sets its aim error, how far it leads a moving target and
## its turn rate. A boss also has two to four signature patterns (bosses.json "combat") picked by range
## and its HP, one every signature_cooldown; it stands its ground while one plays.
## Dodge rolls: rounds fired at it (Projectiles -> Ballistics.warn_nearby() -> note_incoming(), so only
## rounds already on a line at it are looked at) that will reach it within the profile's react time
## make it roll sideways out of their line, with the profile's chance (once per round) and cooldown, by
## the same roll and i-frames as the player's (Actor.try_roll()).

enum Phase { IDLE, TELL, FIRING }

## The most rounds kept in mind as incoming.
const MAX_INCOMING := 8
## A round passing this close to the chest counts as one that will hit.
const HIT_RADIUS := 0.75
## Wait before trying again when no pattern fits (out of every range, empty gun).
const RETRY_PAUSE := 0.4
## A round that still can't leave this long after its time ends the pattern there.
const OVERRUN := 0.4
## How quickly the glow fades after the first round leaves (share per second).
const GLOW_FADE := 8.0

var bot: Bot
## The resolved shooting profile and, for a boss, its signature patterns.
var profile := {}
var signatures: Array = []
var phase := Phase.IDLE
## The pattern playing (its name, its entry) and whether it's a boss signature.
var pattern_name := ""
var current := {}
var signature := false
## Counters the tests and the debug overlay read.
var tells := 0
var volleys := 0
var dodge_rolls := 0
## Per pattern started: {"pattern", "tell_at", "glow", "first_at"} (seconds on this gunner's clock;
## first_at -1 until its first round leaves). The last 16.
var history: Array[Dictionary] = []
## Seconds of the gunner's clock (advanced by update()).
var clock := 0.0

var _clock_in_phase := 0.0
var _times := PackedFloat32Array()
var _next := 0
var _aim := Vector3.FORWARD
var _pause := 0.0
var _signature_wait := 0.0
var _roll_wait := 0.0
var _incoming: Array[RefCounted] = []
var _glow := 0.0
var _rng := RandomNumberGenerator.new()


func _init(owner: Bot, seed_value: int) -> void:
	bot = owner
	_rng.seed = seed_value
	resolve()


## Reads the bot's profile: a boss's (with its signature patterns), a guard's, an AI PMC's or a
## Scav's. Sets its turn rate and aim error from it.
func resolve() -> void:
	var id := profile_id()
	profile = EnemyPatterns.profile(id)
	signatures = []
	if id == "boss" and bot.boss_spawn:
		signatures = PmcAi.dict(bot.boss_spawn.entry.get("combat")).get("patterns", [])
	if profile.has("turn_rate"):
		bot.turn_speed = float(profile.turn_rate)
	if profile.has("aim_error"):
		bot.spread_degrees = float(profile.aim_error)
	var wait: Array = profile.get("signature_cooldown", [2.0, 3.0])
	_signature_wait = _rng.randf_range(float(wait[0]), float(wait[1])) * 0.5  # Opens with its bursts.


func profile_id() -> String:
	if bot.is_boss():
		return "boss"
	if bot.is_guard():
		return "guard"
	return "pmc" if bot.side == Actor.Side.PMC else "scav"


## True while a pattern's tell or rounds are under way.
func busy() -> bool:
	return phase != Phase.IDLE


## True while a boss's signature pattern plays (it stands still and doesn't roll).
func rooted() -> bool:
	return signature and phase != Phase.IDLE


## The warning glow showing now, 0-1.
func glow() -> float:
	return _glow


## One tick. `engaged`: it sees its target and may shoot this tick (Bot._shoot_when_ready()). Plays
## the pattern under way, starts the next when the pause is over, and fades the glow.
func update(delta: float, engaged: bool) -> void:
	clock += delta
	_signature_wait -= delta
	_roll_wait -= delta
	var target := bot.target
	if phase != Phase.IDLE and (not engaged or target == null or target.is_dead or bot.is_rolling):
		cancel()
	match phase:
		Phase.IDLE:
			_pause -= delta
			if engaged and _pause <= 0.0 and target and not target.is_dead:
				_start(target)
		Phase.TELL:
			_clock_in_phase += delta
			var length := tell_time(current)
			var share := clampf(_clock_in_phase / maxf(length, 0.001), 0.0, 1.0)
			var tell_table := EnemyPatterns.tells()
			_set_glow(lerpf(float(tell_table.get("start", 0.2)), 1.0, share) * float(tell_table.get("strength", 0.9)))
			bot.aim_point = _aim_point(target)
			if _clock_in_phase >= length:
				phase = Phase.FIRING
				_clock_in_phase = 0.0
				_next = 0
				_fire_due(target)
		Phase.FIRING:
			_clock_in_phase += delta
			_fire_due(target)
	if phase != Phase.TELL and not (signature and phase == Phase.FIRING):
		_set_glow(maxf(_glow - GLOW_FADE * delta, 0.0))


## Stops the pattern under way (lost the target, ducked, rolled); a short pause before the next.
func cancel() -> void:
	if phase == Phase.IDLE:
		return
	var was_signature := signature
	phase = Phase.IDLE
	signature = false
	_pause = RETRY_PAUSE
	if was_signature:
		_signature_wait = _cooldown()


## Seconds the tell of `entry` shows before its first round.
static func tell_time(entry: Dictionary) -> float:
	return float(PmcAi.dict(entry.get("tell")).get("glow", 0.3))


func _start(target: Actor) -> void:
	if not bot.weapon.has_gun() or bot.weapon.is_reloading:
		return
	if bot.weapon.rounds == 0:
		bot.try_reload()
		return
	var distance := bot.global_position.distance_to(target.global_position)
	var health_share := bot.health.total() / maxf(bot.health.max_total(), 1.0)
	var chosen := ""
	if not signatures.is_empty() and _signature_wait <= 0.0:
		chosen = EnemyPatterns.pick(signatures, distance, health_share, bot.weapon.rounds, _rng)
	signature = chosen != ""
	if chosen == "":
		chosen = EnemyPatterns.pick(profile.get("patterns", []), distance, health_share, -1, _rng)
	if chosen == "":
		_pause = RETRY_PAUSE
		return
	pattern_name = chosen
	current = EnemyPatterns.pattern(chosen)
	_times = EnemyPatterns.volley_times(current)
	phase = Phase.TELL
	_clock_in_phase = 0.0
	tells += 1
	history.append({"pattern": chosen, "tell_at": clock, "glow": tell_time(current), "first_at": -1.0})
	if history.size() > 16:
		history.pop_front()
	bot.aim_point = _aim_point(target)
	var tell := PmcAi.dict(current.get("tell"))
	if bool(tell.get("flash", false)):
		bot.flash_white(float(EnemyPatterns.tells().get("flash_strength", 0.75)))
	if bool(tell.get("sound", false)):
		CombatFx.windup(bot.global_position, tell_time(current))


## Fires every round or volley whose time has come. A gun round that can't leave yet (the gun's fire
## rate, still turning) waits for a later tick; an empty gun ends the pattern.
func _fire_due(target: Actor) -> void:
	while _next < _times.size() and _clock_in_phase >= _times[_next] - 0.0001:
		if bot.weapon.rounds == 0:
			_finish()
			bot.try_reload()
			return
		if not _fire(target, _next):
			if _clock_in_phase - _times[_next] > OVERRUN:
				_finish()  # A slow gun (a bolt-action's burst) or still turning: the rest is dropped.
			return
		if _next == 0 and not history.is_empty():
			history[-1].first_at = clock
		_next += 1
		volleys += 1
	if _next >= _times.size():
		_finish()


func _finish() -> void:
	var pause: Array = profile.get("pause", [0.8, 1.2])
	_pause = _rng.randf_range(float(pause[0]), float(pause[1]))
	if signature:
		_signature_wait = _cooldown()
	phase = Phase.IDLE
	signature = false


func _cooldown() -> float:
	var wait: Array = profile.get("signature_cooldown", [2.0, 3.0])
	return _rng.randf_range(float(wait[0]), float(wait[1]))


func _fire(target: Actor, index: int) -> bool:
	var origin := bot.global_position + Vector3.UP * bot.gun_height()
	var speed := float(current.get("speed_scale", 1.0))
	var size := float(current.get("size_scale", 1.0))
	if EnemyPatterns.through_gun(current):
		var point := _aim_point(target)
		bot.aim_point = point
		if not bot.faces(point):
			return false  # Still turning toward it.
		bot.weapon.release_trigger()
		var fired := bot.weapon.pull_trigger(bot, origin, point, bot.spread_degrees, false, speed, size)
		bot.weapon.cancel_burst()  # One round per pattern shot, whatever the gun's own fire mode.
		return fired
	# A volley: aimed afresh for fans and shotgun bursts, from the first volley's aim for the rest
	# (a ring, spiral or sweep keeps its shape around where it started).
	var kind := str(current.get("type", ""))
	if index == 0 or kind in ["fan", "shotgun"]:
		var point := _aim_point(target)
		bot.aim_point = point
		_aim = Weapon.cone(Vector3(point.x - origin.x, 0.0, point.z - origin.z).normalized(), bot.spread_degrees)
		_aim.y = 0.0
	var directions := EnemyPatterns.directions(current, _aim, index, _rng)
	return bot.weapon.fire_volley(bot, origin, directions, speed, size, float(current.get("damage_scale", 1.0)))


## Where to aim at `target` now: its chest, led by the profile's share of where it will be when a
## round of the pattern gets there.
func _aim_point(target: Actor) -> Vector3:
	if target == null:
		return bot.aim_point
	var seen: Variant = bot.visible_point_of(target)
	var at: Vector3 = seen if seen != null else target.chest_point()
	var origin := bot.global_position + Vector3.UP * bot.gun_height()
	var speed := ProjectileTable.speed(bot.weapon.data, bot.weapon.ammo, false) * float(current.get("speed_scale", 1.0))
	return EnemyPatterns.lead_point(origin, at, target.velocity, speed, float(profile.get("lead", 0.0)))


func _set_glow(amount: float) -> void:
	if is_equal_approx(amount, _glow):
		return
	_glow = amount
	bot.show_tell(amount, EnemyPatterns.tell_color(signature))


# --- Dodge rolls ------------------------------------------------------------------------------------

## A round was fired on a line at the bot (Ballistics.warn_nearby()): keep it in mind.
func note_incoming(shot: RefCounted) -> void:
	if float(PmcAi.dict(profile.get("roll")).get("chance", 0.0)) <= 0.0 or shot.shooter == null or not bot.is_hostile(shot.shooter):
		return
	if _incoming.size() >= MAX_INCOMING:
		_incoming.pop_front()
	_incoming.append(shot)


## Rolls out of the way of a round that will hit within the profile's react time (once per round, by
## its chance), if the cooldown is over and it can roll. Looks only at the rounds noted as incoming.
## True if it rolled.
func update_dodge() -> bool:
	if _incoming.is_empty():
		return false
	var roll := PmcAi.dict(profile.get("roll"))
	var react := float(roll.get("react", 0.4))
	var chest := bot.chest_point()
	var kept: Array[RefCounted] = []
	var threat: RefCounted = null
	for shot in _incoming:
		if shot.ended:
			continue
		var offset: Vector3 = chest - shot.position
		var heading: Vector3 = shot.direction
		var along := offset.dot(heading)
		if along < 0.0:
			continue  # Gone past.
		var miss := (offset - heading * along).length()
		if miss > HIT_RADIUS:
			continue  # It moved out of the way already.
		if along / maxf(float(shot.speed), 0.1) > react:
			kept.append(shot)  # Not yet: look again next tick.
			continue
		if threat == null:
			threat = shot
	_incoming = kept
	if threat == null or _roll_wait > 0.0 or rooted() or bot.is_rolling or (bot.cover and not bot.is_peeking):
		return false
	if bot.roll_block_reason() != "" or _rng.randf() >= float(roll.get("chance", 0.0)):
		return false
	var heading: Vector3 = threat.direction
	var side := heading.cross(Vector3.UP)
	side.y = 0.0
	side = side.normalized()
	var from: Vector3 = threat.position
	if side.dot(chest - from) < 0.0:
		side = -side  # Away from the round's line.
	if bot.test_move(bot.global_transform, side * bot.config.roll_distance):
		side = -side  # Blocked that way: the other.
	cancel()
	if not bot.try_roll(side):
		return false
	_roll_wait = float(roll.get("cooldown", 3.0))
	_incoming.clear()
	dodge_rolls += 1
	return true


## Seconds until it may roll again.
func roll_wait() -> float:
	return maxf(_roll_wait, 0.0)
