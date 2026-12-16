class_name Weapon
extends Node3D
## A gun in someone's hands (DESIGN.md §13.4): fire rate, magazine, reload, recoil, bloom, muzzle flash
## and a small kick of the model. The numbers come from a WeaponData resource, so every gun uses this
## script and scene (scenes/weapons/weapon.tscn). The actor holding it decides when to pull the
## trigger; each shot leaves as projectiles (the Projectiles autoload) in the gun's spread pattern (a
## cone, a shotgun's fan, a line) and fire pattern (single, burst, auto): DESIGN.md §13.4,
## data/config/projectiles.json. Each shot throws out a casing (CombatFx).
##
## Recoil kicks the aim: each shot climbs (vertical recoil: the aim moves out along the aim direction
## and rounds fly higher) and kicks left or right at random (horizontal recoil); recovery pulls it back.
## Bloom widens the cone shots land in: every shot adds to it (up to max bloom), and so do moving,
## sprinting, rolling and hip-firing (the holder reports these with set_stance()); it shrinks back at
## the gun's bloom recovery. A worn gun adds spread too.
##
## A gun from the inventory fires with its modded stats (WeaponStats.build()) and wears with every
## shot (DESIGN.md §12.1): below its malfunction threshold it can jam, and won't fire again until the
## jam is cleared (clear_jam(), on R), which throws the stuck round out.
##
## A special weapon (SpecialWeapons, DESIGN.md §6.9) is the same gun with more: every round it fires
## carries its effect modules and its own bullet colour (Projectiles.arm()), it looks like itself
## (SpecialLook on the Model node in place of the plain box) and makes its own synthesized shot sound
## (SpecialSounds). Its modules can change how it fires: a charging gun charges while the trigger is held
## and fires on release (charge_up(), Actor), a beam fires a continuous ray at its fire rate
## (Projectiles.beam()), every nth shot can be a massive one ("every"), a spiral sends its rounds round in a
## turning ring, "no_reload" feeds each shot straight from the spare rounds (its pool) and "gold" adds
## damage from your roubles. Special weapons don't wear or jam.

## A round was fired.
signal fired
## The trigger was pulled and nothing happened (once per pull): an empty magazine, a jam or a missing
## part.
signal dry_fired
## The gun jammed after a shot.
signal jammed
## A jam was cleared; `ejected` is true if the stuck round was thrown out.
signal jam_cleared(ejected: bool)
signal reload_started(duration: float)
signal reload_finished

## How long the muzzle flash shows, in seconds (3 physics ticks).
const FLASH_TIME := 0.05
## How far the model jumps back per shot, and how fast it returns (metres, metres per second).
const KICK_DISTANCE := 0.07
const KICK_RETURN := 1.2

## The gun's stats. Set by equip(), or directly for a gun that isn't an inventory item.
@export var data: WeaponData
## The gun's inventory item (name, weight, value), if it came from one.
var item: ItemData
## The round type loaded.
var ammo: ItemData
## Rounds in the magazine.
var rounds := 0
## Spare rounds of the loaded type, or -1 for unlimited.
var spare_rounds := 0
var is_reloading := false
## Why it can't be reloaded now ("" while it can): a Combat room's no-reloading trial (RoomFight, DESIGN.md
## §5.2). Not for a special weapon: its pool counts as its magazine.
var reload_lock := ""
## Where recoil has kicked the aim right now, in degrees: x sideways (+ right), y climb (+ up). The next
## shot goes there; it recovers toward zero.
var recoil_kick := Vector2.ZERO
## Bloom right now, in degrees: from shooting, and from moving, sprinting, rolling and hip-firing.
var shot_bloom := 0.0
var stance_bloom := 0.0
## Share of each kick the holder fights off (AI skill; 0 for the player).
var recoil_control := 0.0
## Recoil ×, from the holder's stims (DESIGN.md §13.7). The holder sets it every tick.
var recoil_multiplier := 1.0
## Reload and jam-clearing speed ×, from the holder's stims (DESIGN.md §13.8).
var reload_speed := 1.0
## 360 trick shot (DESIGN.md §13.4): the next shot deals the gun's trick-shot bonus damage. Set by the
## holder when a trick window opens; the first shot uses it up.
var trick_armed := false
## True while the shot being fired is a trick shot (hits land during it), so the holder can tell.
var firing_trick_shot := false
## The sight on this gun (VisionConfig.Optic): for the player, the sight fitted to it (WeaponStats);
## for AI, BotProfile.optic.
var optic := 0
## Condition of the gun (0-100), worn by every shot. Below 0 it never wears or jams (AI guns, guns that
## aren't inventory items).
var durability := -1.0
var is_jammed := false
var is_clearing := false
## True while the holder rolls (DESIGN.md §13.2): a reload or jam clearing in progress pauses and goes on
## after, and a burst in progress stops.
var on_hold := false

var _cooldown := 0.0
var _since_shot := 0.0
var _reload_left := 0.0
var _reload_duration := 0.0
var _clear_left := 0.0
## False after a shot until the trigger is released (semi-auto guns need a new click).
var _trigger_reset := true
## True once this pull has reported an empty magazine.
var _dry_this_pull := false
var _flash_left := 0.0
## Rounds still to come in this burst (a burst gun keeps firing them, trigger held or not).
var _burst_left := 0
## What stance bloom is heading for (set_stance()).
var _stance_target := 0.0
var _rng := RandomNumberGenerator.new()
## A special weapon's (DESIGN.md §6.9): its effect modules ({} for an ordinary gun), its bullets' colour
## (clear: the side's), the shots fired since it came into hand (for "every") and, for a charging gun,
## how charged it is (0-1).
var effects := {}
## The relics' and synergies' (DESIGN.md §6.10; RelicBar, set by the holder: set_relics()): their stats
## (damage, fire_rate, reload, accuracy, ...) and their module sets, stacked on the gun's own in `effects`.
var boosts := {}
var bullet_color := Color.TRANSPARENT
var shots_fired := 0
var charge_level := 0.0
var _spiral_turn := 0.0
var _own_effects := {}
var _relic_modules: Array = []
## `effects` without what only the gun or its holder uses (EffectModules.for_rounds()): what rounds carry.
var _round_fx := {}
var _sound: AudioStreamPlayer3D
var _look: Node3D
var _box_mesh: Mesh

@onready var muzzle: Marker3D = $Muzzle
@onready var _model: Node3D = $Model
@onready var _flash: Node3D = $Muzzle/Flash
@onready var _flash_light: OmniLight3D = $Muzzle/FlashLight


func _ready() -> void:
	_flash.visible = false
	_flash_light.visible = false
	visible = data != null


## Puts `gun` (an ItemData with weapon stats, or null for empty hands) in hand with a full magazine of
## `ammo_item`, plus `spare` rounds of it (-1 for unlimited). `stats` are its modded stats, if it has
## any (else its .tres). Starts unworn (durability -1): the holder sets `durability` if it wears.
func equip(gun: ItemData, ammo_item: ItemData, spare: int, stats: WeaponData = null) -> void:
	item = gun
	data = stats if stats else (gun.weapon if gun else null)
	cancel_reload()
	_burst_left = 0
	trick_armed = false
	is_jammed = false
	is_clearing = false
	durability = -1.0
	set_ammo(ammo_item)
	rounds = data.magazine_size if data and ammo else 0
	spare_rounds = spare
	recoil_kick = Vector2.ZERO
	shot_bloom = 0.0
	stance_bloom = 0.0
	_cooldown = 0.0
	_own_effects = SpecialWeapons.effects(gun) if gun else {}
	_combine_effects()
	bullet_color = SpecialWeapons.color(gun) if gun else Color.TRANSPARENT
	shots_fired = 0
	charge_level = 0.0
	_spiral_turn = 0.0
	_dress_special(gun)
	visible = data != null


## The relics' and synergies' stats and module sets (RelicBar.stats(), modules()): from now on on top of
## whatever gun is in hand.
func set_relics(stats: Dictionary, modules: Array) -> void:
	boosts = stats
	_relic_modules = modules
	_combine_effects()


func _combine_effects() -> void:
	effects = EffectModules.combine([_own_effects] + _relic_modules) if not _relic_modules.is_empty() else _own_effects
	_round_fx = EffectModules.for_rounds(effects)


## A relic stat (0 without one).
func boost_of(key: String) -> float:
	return float(boosts.get(key, 0.0))


## Swaps the loaded round type, keeping the counts.
func set_ammo(ammo_item: ItemData) -> void:
	ammo = ammo_item
	if data and ammo and ammo.stats.get("caliber", "") != data.caliber:
		push_warning("Weapon: %s doesn't fit a %s gun" % [ammo.display_name, data.caliber])


func has_gun() -> bool:
	return data != null and ammo != null


func display_name() -> String:
	return item.display_name if item else ""


## The spread cone of the next shot in degrees: base spread, wear, and bloom (shooting, moving,
## hip-firing).
func spread() -> float:
	if data == null:
		return 0.0
	var spread_now := data.base_spread * ammo_spread(ammo) + WeaponStats.wear_spread(durability) + shot_bloom + stance_bloom
	return spread_now * (1.0 - boost_of("accuracy")) if boosts.has("accuracy") else spread_now  # Relics: accuracy.


## How the holder is moving and aiming, every tick: `speed_ratio` 1 = sprint speed, `aim_blend` 1 =
## the sight is up (0 = hip-firing). Bloom heads for what these add.
func set_stance(speed_ratio: float, sprinting: bool, rolling: bool, aim_blend: float) -> void:
	if data == null:
		_stance_target = 0.0
		return
	_stance_target = data.move_spread * clampf(speed_ratio, 0.0, 1.0) + data.hip_spread * clampf(1.0 - aim_blend, 0.0, 1.0)
	if sprinting:
		_stance_target += data.sprint_spread
	if rolling:
		_stance_target += data.roll_spread



## Fires one shot at `target` if the gun is ready: not reloading or on hold (a roll), the fire-rate
## delay has passed, there's a round in the magazine and (single and burst guns) the trigger was released
## since the last shot. A burst gun's click fires its first round and leaves the rest pending
## (burst_pending()): the holder calls this again with `continuing` for each. `extra_spread` is the
## shooter's own aim error in degrees. The shot's rounds leave as projectiles in the gun's spread
## pattern (pattern()). Returns true if a round went off.
func pull_trigger(shooter: Actor, origin: Vector3, target: Vector3, extra_spread: float, continuing := false,
		speed_scale := 1.0, size_scale := 1.0) -> bool:
	if not has_gun() or is_reloading or is_clearing or on_hold or _cooldown > 0.0:
		return false
	var mode := data.fire_mode()
	if continuing and _burst_left <= 0:
		return false
	if not continuing and mode != "auto" and not _trigger_reset:
		return false
	if rounds == 0 or is_jammed or data.missing_part != "":
		_burst_left = 0
		if not _dry_this_pull:
			_dry_this_pull = true
			dry_fired.emit()
		return false
	if continuing:
		_burst_left -= 1
	elif mode == "burst":
		_burst_left = data.burst_count - 1
	# Keep the leftover time when firing continuously, so the fire rate is exact at 60 ticks/s.
	var interval := data.burst_gap() if _burst_left > 0 else data.shot_interval()
	if boosts.has("fire_rate"):
		interval /= maxf(1.0 + boost_of("fire_rate"), 0.2)  # Relics: fire rate.
	_cooldown = (_cooldown if _cooldown > -get_physics_process_delta_time() else 0.0) + interval
	_trigger_reset = false
	rounds -= 1
	if effects.has("no_reload") and spare_rounds != 0:
		rounds += 1  # Fed straight from the pool: it never needs reloading.
		if spare_rounds > 0:
			spare_rounds -= 1
	var direction := cone(kicked((target - origin).normalized()), spread() + extra_spread)
	# A trick shot: more damage on the round itself, so armor still applies to it.
	firing_trick_shot = trick_armed
	trick_armed = false
	var damage_multiplier := 1.0 + data.trick_damage_bonus if firing_trick_shot else 1.0
	# A special weapon's modules: more damage from roubles, a charge, every nth shot.
	var fx := _round_fx
	var boost := 1.0
	shots_fired += 1
	if not boosts.is_empty():  # Relics and synergies: more damage, more during slow-mo.
		boost *= maxf(1.0 + boost_of("damage"), 0.1)
	if not effects.is_empty():
		boost *= SpecialWeapons.gold_multiplier(effects)
		if effects.has("slowmo_damage") and Projectiles.is_slowed():
			boost *= 1.0 + float(effects.slowmo_damage)
		var crit := PmcAi.dict(effects.get("crit"))
		if not crit.is_empty() and _rng.randf() < PmcAi.number(crit, "chance"):
			boost *= PmcAi.number(crit, "multiplier", 2.0)
		var charge := PmcAi.dict(effects.get("charge"))
		if not charge.is_empty():
			boost *= lerpf(1.0, PmcAi.number(charge, "damage", 2.0), charge_level)
			speed_scale *= lerpf(1.0, PmcAi.number(charge, "speed", 1.5), charge_level)
			size_scale *= lerpf(1.0, 1.8, charge_level)
			charge_level = 0.0
		var every := PmcAi.dict(effects.get("every"))
		if not every.is_empty() and shots_fired % maxi(int(PmcAi.number(every, "n", 10.0)), 2) == 0:
			boost *= PmcAi.number(every, "damage", 2.0)
			size_scale *= PmcAi.number(every, "size", 2.0)
			fx = EffectModules.combine([_round_fx, PmcAi.dict(every.get("effects"))])
	# Shot shells fire several pellets, each its own projectile, in the gun's pattern (a fan for
	# shotguns: chokes narrow it); the first one carries a trick shot's bonus.
	var pellets := pellet_count(ammo)
	if effects.has("pellets"):
		pellets = roundi(pellets * float(effects.pellets))  # Double Trouble.
	var pellet_spread := float(ammo.stats.get("pellet_spread", 0.0)) * data.pellet_spread_multiplier
	var kind := ProjectileTable.spread_pattern(data)
	var arc := ProjectileTable.fan_arc(data, float(ammo.stats.get("pellet_spread", 0.0)))
	var directions := pattern(direction, pellets, kind, arc, pellet_spread)
	var spiral := PmcAi.dict(effects.get("spiral"))
	if not spiral.is_empty():
		directions = spiral_directions(direction, int(PmcAi.number(spiral, "count", 6.0)), _spiral_turn)
		_spiral_turn = fmod(_spiral_turn + PmcAi.number(spiral, "turn", 12.0), 360.0)
	if effects.has("beam"):
		Projectiles.beam(shooter, origin, direction, ammo, muzzle.global_position, data, fx,
			bullet_color if bullet_color.a > 0.0 else ProjectileTable.color("player"), damage_multiplier * boost)
	else:
		for i in directions.size():
			var first := i == 0
			var line_scale := 1.0 - ProjectileTable.line_step() * i if kind == "line" else 1.0
			var shot := Projectiles.fire(shooter, origin, directions[i], ammo, muzzle.global_position, data,
				(damage_multiplier if first else 1.0) * boost, first, firing_trick_shot and first, maxf(line_scale, 0.3) * speed_scale, size_scale)
			if not fx.is_empty() or bullet_color.a > 0.0:
				Projectiles.arm(shot, fx, bullet_color)
		# Twin Barrel Charm: more rounds a shot, a little off the first, at relics.json twin damage.
		var twins := int(effects.get("twin", 0))
		for i in twins:
			var side := 1.0 if i % 2 == 0 else -1.0
			var angle := deg_to_rad(RelicTable.number("twin", "angle", 3.0) * side * (1 + floori(i / 2.0)))
			var twin := Projectiles.fire(shooter, origin, directions[0].rotated(Vector3.UP, angle), ammo, muzzle.global_position, data,
				boost * RelicTable.number("twin", "damage", 0.6), false, false, speed_scale, size_scale)
			if not fx.is_empty() or bullet_color.a > 0.0:
				Projectiles.arm(twin, fx, bullet_color)
	recoil_kick += WeaponStats.kick(data, _rng) * ammo_recoil(ammo) * (1.0 - clampf(recoil_control, 0.0, 1.0)) * recoil_multiplier
	shot_bloom = minf(shot_bloom + data.bloom_per_shot, data.max_bloom)
	_since_shot = 0.0
	_show_flash()
	if not effects.has("beam"):
		CombatFx.casing(global_position, direction, shooter.global_position.y, pellets > 1)
	if _sound:
		_sound.pitch_scale = _rng.randf_range(0.96, 1.04)
		_sound.play()
	_model.position.z = KICK_DISTANCE
	if durability >= 0.0:
		durability = maxf(durability - data.wear_per_shot(), 0.0)
	fired.emit()
	firing_trick_shot = false
	# The next round fails to feed.
	if rounds > 0 and randf() < data.malfunction_chance(durability):
		is_jammed = true
		_burst_left = 0
		jammed.emit()
	return true


## An enemy pattern's volley (EnemyGunner, DESIGN.md §4.5): ONE round from the magazine sends a
## projectile along each of `directions` from `origin`, each with the round's damage × `damage_scale`
## and its speed and size × `speed_scale` and `size_scale` (the pattern's shape sets where they go: no
## recoil or spread is added). The shot is heard once. False (nothing fired) if the gun can't fire now:
## no gun, reloading, clearing a jam, held for a roll, empty, jammed or missing a part. The gun's own
## fire rate doesn't limit volleys (the pattern's rate does).
func fire_volley(shooter: Actor, origin: Vector3, directions: Array[Vector3], speed_scale := 1.0, size_scale := 1.0, damage_scale := 1.0) -> bool:
	if not has_gun() or is_reloading or is_clearing or on_hold or rounds == 0 or is_jammed or data.missing_part != "" or directions.is_empty():
		return false
	rounds -= 1
	for i in directions.size():
		Projectiles.fire(shooter, origin, directions[i], ammo, muzzle.global_position, data, damage_scale, i == 0, false, speed_scale, size_scale)
	shot_bloom = minf(shot_bloom + data.bloom_per_shot, data.max_bloom)
	_since_shot = 0.0
	_show_flash()
	CombatFx.casing(global_position, directions[0], shooter.global_position.y, pellet_count(ammo) > 1)
	_model.position.z = KICK_DISTANCE
	if durability >= 0.0:
		durability = maxf(durability - data.wear_per_shot(), 0.0)
	fired.emit()
	return true


## True while a burst has rounds still to fire.
func burst_pending() -> bool:
	return _burst_left > 0


## True if it charges (a special weapon's "charge"): hold the trigger to charge, release to fire (Actor).
func charges() -> bool:
	return effects.has("charge")


## Charges for `delta` seconds of the trigger held, if it could fire now (charge_level reaches 1 after
## the charge's time).
func charge_up(delta: float) -> void:
	if not has_gun() or is_reloading or is_clearing or on_hold or rounds == 0 or is_jammed:
		return
	charge_level = minf(charge_level + delta * float(effects.get("charge_speed", 1.0)) / maxf(PmcAi.number(PmcAi.dict(effects.get("charge")), "time", 1.0), 0.05), 1.0)


## True if letting go now fires: charged to at least the charge's minimum.
func charge_ready() -> bool:
	return charge_level > 0.0 and charge_level >= PmcAi.number(PmcAi.dict(effects.get("charge")), "min", 0.0)


func cancel_charge() -> void:
	charge_level = 0.0


## The trigger "reload" (DESIGN.md §13.5.1): the magazine tops up from the spare rounds at once (a
## reload in progress finishes now). False if there's nothing to load.
func instant_reload() -> bool:
	if not has_gun() or is_jammed or rounds >= data.magazine_size or spare_rounds == 0 or reload_locked():
		return false
	cancel_reload()
	_finish_reload()
	return true


## `count` directions evenly round a full turn in the ground plane, the first `turn` degrees on from
## `direction` (a spiral: the turn grows every shot).
static func spiral_directions(direction: Vector3, count: int, turn: float) -> Array[Vector3]:
	var result: Array[Vector3] = []
	var flat := Vector3(direction.x, 0.0, direction.z).normalized() if Vector2(direction.x, direction.z).length() > 0.001 else Vector3.FORWARD
	for i in maxi(count, 1):
		result.append(flat.rotated(Vector3.UP, deg_to_rad(turn + 360.0 * i / maxi(count, 1))))
	return result


## The directions of one shot's `count` rounds around `direction` (already spread by the cone):
## "fan" spreads them evenly over `arc` degrees side to side, each nudged at random by up to a fifth of
## `jitter`; "cone" sends each at random within `jitter` degrees; "line" sends them all along it (they
## leave one behind the other: slower each). One round goes straight along `direction`.
static func pattern(direction: Vector3, count: int, kind: String, arc: float, jitter: float) -> Array[Vector3]:
	var result: Array[Vector3] = []
	if count <= 1:
		result.append(direction)
		return result
	for i in count:
		match kind:
			"fan":
				var angle := lerpf(-arc / 2.0, arc / 2.0, float(i) / (count - 1))
				result.append(cone(direction.rotated(Vector3.UP, deg_to_rad(angle)), jitter * 0.2))
			"line":
				result.append(direction)
			_:
				result.append(cone(direction, jitter))
	return result


## How much `ammo_item` changes the kick of each shot: its "recoil" stat, % more (hot loads) or less
## (subsonic).
static func ammo_recoil(ammo_item: ItemData) -> float:
	return clampf(1.0 + float(ammo_item.stats.get("recoil", 0.0)) / 100.0, 0.5, 2.0) if ammo_item else 1.0


## How much `ammo_item` changes the gun's base spread: its "accuracy" stat, % tighter (match rounds)
## or looser.
static func ammo_spread(ammo_item: ItemData) -> float:
	return clampf(1.0 - float(ammo_item.stats.get("accuracy", 0.0)) / 100.0, 0.5, 2.0) if ammo_item else 1.0


## Rounds each shot of `ammo_item` fires: 1, or a shot shell's pellets.
static func pellet_count(ammo_item: ItemData) -> int:
	return maxi(int(ammo_item.stats.get("pellets", 1)), 1) if ammo_item else 1


## `direction` turned by the recoil kick: sideways, and up by the climb.
func kicked(direction: Vector3) -> Vector3:
	if recoil_kick.is_zero_approx():
		return direction
	var turned := direction.rotated(Vector3.UP, -deg_to_rad(recoil_kick.x))
	var side := turned.cross(Vector3.UP).normalized()
	if side.is_zero_approx():
		return turned
	return turned.rotated(side, deg_to_rad(recoil_kick.y)).normalized()


## Stops a burst in progress (the holder rolled).
func cancel_burst() -> void:
	_burst_left = 0


## Call every tick the trigger isn't held.
func release_trigger() -> void:
	_trigger_reset = true
	_dry_this_pull = false


## Why a reload can't start right now, or "" if it can.
func reload_block_reason() -> String:
	if not has_gun():
		return "no weapon"
	if is_reloading:
		return "already reloading"
	if reload_locked():
		return reload_lock
	if is_jammed:
		return "jammed"
	if data.magazine_size <= 0:
		return "no magazine"
	if rounds >= data.magazine_size:
		return "magazine full"
	if spare_rounds == 0:
		return "no spare ammo"
	return ""


## True while reload_lock holds for the gun in hand (never a special weapon's: its pool is its magazine).
func reload_locked() -> bool:
	return reload_lock != "" and not (item != null and SpecialWeapons.is_special(item))


## Starts a reload. Returns false if one can't start (see reload_block_reason()).
func reload() -> bool:
	if reload_block_reason() != "":
		return false
	is_reloading = true
	_reload_duration = data.empty_reload_time if rounds == 0 else data.reload_time
	_reload_left = _reload_duration
	reload_started.emit(_reload_duration)
	return true


func cancel_reload() -> void:
	is_reloading = false
	_reload_left = 0.0


## Starts clearing a jam (data.clear_time). Returns false if the gun isn't jammed or is already being
## cleared.
func clear_jam() -> bool:
	if not is_jammed or is_clearing:
		return false
	is_clearing = true
	_clear_left = data.clear_time
	return true


## 0 to 1 through the current reload or jam clearing; 0 when doing neither.
func reload_progress() -> float:
	if is_clearing and data.clear_time > 0.0:
		return 1.0 - _clear_left / data.clear_time
	if not is_reloading or _reload_duration <= 0.0:
		return 0.0
	return 1.0 - _reload_left / _reload_duration


func _physics_process(delta: float) -> void:
	_cooldown = maxf(_cooldown - delta, -1.0)
	_since_shot += delta
	if data:
		if _since_shot >= data.recovery_delay:
			recoil_kick = WeaponStats.recover(recoil_kick, data, delta)
		if _since_shot >= data.bloom_delay:
			shot_bloom = maxf(shot_bloom - data.bloom_recovery * delta, 0.0)
		if stance_bloom < _stance_target:
			stance_bloom = minf(stance_bloom + WeaponStats.CONFIG.stance_bloom_rise * delta, _stance_target)
		else:
			stance_bloom = maxf(stance_bloom - data.bloom_recovery * delta, _stance_target)
	if is_reloading and not on_hold:
		_reload_left -= delta * reload_speed * (1.0 + boost_of("reload"))
		if _reload_left <= 0.0:
			_finish_reload()
	if is_clearing and not on_hold:
		_clear_left -= delta * reload_speed
		if _clear_left <= 0.0:
			_finish_clearing()
	_model.position.z = move_toward(_model.position.z, 0.0, KICK_RETURN * delta)
	if _flash_left > 0.0:
		_flash_left -= delta
		if _flash_left <= 0.0:
			_flash.visible = false
			_flash_light.visible = false


## Tops the magazine up from the spare rounds. (The old magazine isn't kept separately yet.)
func _finish_reload() -> void:
	is_reloading = false
	var needed := data.magazine_size - rounds
	var taken := needed if spare_rounds < 0 else mini(needed, spare_rounds)
	rounds += taken
	if spare_rounds > 0:
		spare_rounds -= taken
	reload_finished.emit()


## The stuck round is thrown out (if there is one) and the gun can fire again.
func _finish_clearing() -> void:
	is_clearing = false
	is_jammed = false
	var ejected := rounds > 0
	if ejected:
		rounds -= 1
	jam_cleared.emit(ejected)


## A special weapon looks and sounds like itself: its SpecialLook on the Model in place of the plain box,
## and a speaker with its shot sound. An ordinary gun gets the box back.
func _dress_special(gun: ItemData) -> void:
	var model := get_node_or_null("Model") as MeshInstance3D
	if model == null:
		return
	if _look:
		model.remove_child(_look)
		_look.queue_free()
		_look = null
	if _box_mesh == null:
		_box_mesh = model.mesh
	var look := SpecialLook.of(gun) if gun else {}
	model.mesh = _box_mesh if look.is_empty() else null
	if not look.is_empty():
		_look = SpecialLook.build(look, bullet_color)
		model.add_child(_look)
	if gun and SpecialWeapons.is_special(gun):
		if _sound == null:
			_sound = AudioStreamPlayer3D.new()
			_sound.name = "ShotSound"
			_sound.bus = &"Effects"
			_sound.unit_size = 8.0
			_sound.max_distance = 45.0
			add_child(_sound)
		_sound.stream = SpecialSounds.clip(PmcAi.dict(gun.special.get("sound")))
	elif _sound:
		_sound.queue_free()
		_sound = null


func _show_flash() -> void:
	if not CombatFx.config.muzzle_flash_enabled:
		return
	# "Reduce flashing effects" keeps a small flash and no light.
	var reduced: bool = Settings.get_value("accessibility", "reduce_flashing")
	_flash.visible = true
	_flash.scale = Vector3.ONE * (0.55 if reduced else randf_range(0.85, 1.15))
	_flash.rotation.z = randf() * TAU
	_flash.reset_physics_interpolation()
	_flash_light.visible = not reduced
	_flash_left = FLASH_TIME


## `direction` turned by a random angle of up to `degrees`, spread evenly over the cone.
static func cone(direction: Vector3, degrees: float) -> Vector3:
	if degrees <= 0.0:
		return direction
	var side_axis := direction.cross(Vector3.UP).normalized()
	if side_axis.is_zero_approx():
		side_axis = Vector3.RIGHT
	var up_axis := side_axis.cross(direction).normalized()
	var angle := deg_to_rad(degrees) * sqrt(randf())
	var around := randf() * TAU
	return direction.rotated(side_axis, angle * sin(around)).rotated(up_axis, angle * cos(around)).normalized()
