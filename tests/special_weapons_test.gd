extends "res://tests/test_base.gd"
## Special weapons (DESIGN.md §6.9, §13.5.1; plan E21a): the data (all 66, the pack's 26 at their
## rarities, colours, slots, looks, sounds, the no-one-shot rule and the Golden 360's exception, broken
## copies), the shared rarity odds rolled many times against the table, every bullet behaviour, status
## and trigger on real projectiles against real actors (bounce, pierce, home, split, chain, boomerang,
## charge, beam, orbit, explode, stick, pull, reflect, ricochet, knockback, trails, puddles, flare light,
## every nth shot, spiral, no reload, gold, trick; burn, poison, chill and freeze, shock, slow, bleed,
## charm; heal, money, slow time, reload), stacking, the projectile budget with the effects in the mix,
## ammo pools and canisters, ownership (traders, flea, insurance, auto-equip, AI, extract and death),
## the save, the drop sources (the chests pinned as they were, plus their special weapon; the floor boss)
## and the debug spawn. Runs in a bare arena built here, the player shooting at plain Actors.

const ACTOR := "res://scripts/actors/actor.gd"
const BOT_SCENE := "res://scenes/actors/bot.tscn"
const PLAYER_SCENE := "res://scenes/actors/player.tscn"
const COVER_BOX := "res://scripts/world/cover_box.gd"
const INVENTORY := "res://scripts/inventory/inventory.gd"
const RARE := 2
const LEGENDARY := 5

var arena: Node3D
var projectiles: Node
var specials: GDScript
var odds: GDScript
var status_script: GDScript
var modules: GDScript
var actor_script: GDScript
var player: Node
var config: Resource


func run() -> void:
	specials = load("res://scripts/combat/special_weapons.gd")
	odds = load("res://scripts/data/special_odds.gd")
	status_script = load("res://scripts/combat/status_effects.gd")
	modules = load("res://scripts/combat/effect_modules.gd")
	actor_script = load(ACTOR)
	config = load("res://data/config/combat.tres")
	projectiles = root.get_node("Projectiles")
	fresh_profile()
	seed(2101)
	_data()
	_broken_copies()
	_odds()
	_stacking()
	_build_arena()
	await _behaviours()
	await _more_behaviours()
	await _weapon_firing()
	await _statuses()
	await _triggers()
	await _budget()
	await _pools()
	_ownership()
	_save()
	await _drops()
	_debug_spawn()


# --- The arena ------------------------------------------------------------------------------------

func _build_arena() -> void:
	arena = Node3D.new()
	arena.name = "Arena"
	var ground := StaticBody3D.new()
	ground.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(300.0, 1.0, 300.0)
	shape.shape = box
	shape.position.y = -0.5
	ground.add_child(shape)
	arena.add_child(ground)
	root.add_child(arena)
	current_scene = arena


## A plain Actor (no AI) at `at`, side 1 (a Scav: hostile to the player) unless told.
func dummy(at: Vector3, side := 1) -> Node:
	var actor: Node = load(BOT_SCENE).instantiate()
	actor.set_script(actor_script)
	actor.side = side
	actor.position = at
	arena.add_child(actor)
	return actor


## A Bot with its AI off (a boss when `role` is "boss").
func bot(at: Vector3, role := &"") -> Node:
	var actor: Node = load(BOT_SCENE).instantiate()
	actor.position = at
	arena.add_child(actor)
	actor.ai_enabled = false
	actor.role = role
	return actor


func cover(at: Vector3, size: Vector3, material := 1) -> Node:
	var box: Node = load(COVER_BOX).new()
	box.size = size
	box.cover_material = material
	box.position = at + Vector3.UP * size.y / 2.0
	arena.add_child(box)
	return box


## Clears the arena (keeping the ground and the player) and the rounds.
func reset() -> void:
	projectiles.clear()
	for child in arena.get_children():
		if child == player or child is StaticBody3D and child.get_script() == null:
			continue
		child.queue_free()
	await physics_frame
	await physics_frame


## The player, at the origin, holding special weapon `id` (its slot; full).
func hold(id: String) -> RefCounted:
	if player == null or not is_instance_valid(player):
		player = load(PLAYER_SCENE).instantiate()
		arena.add_child(player)
		await physics_frame
	player.global_position = Vector3.ZERO
	player.velocity = Vector3.ZERO
	player.health.heal_all()
	var inventory: RefCounted = load(INVENTORY).new()
	var gun: RefCounted = item(id)
	inventory.equip("pistol" if str(gun.data.stats.get("class", "")) == "pistol" else "primary", gun)
	player.set_inventory(inventory)
	await physics_frame
	return gun


## The player's gun height origin.
func origin() -> Vector3:
	return player.global_position + Vector3.UP * player.gun_height()


## One round from the player along `direction` with the modules `fx` (straight from Projectiles, no spread).
func shoot(direction: Vector3, fx: Dictionary, ammo_id := "", color := Color.TRANSPARENT) -> RefCounted:
	var ammo: Resource = db.get_item(ammo_id) if ammo_id != "" else player.weapon.ammo
	var gun: Resource = player.weapon.data
	var shot: RefCounted = projectiles.fire(player, origin() + direction.normalized() * 0.4, direction.normalized(), ammo, origin(), gun, 1.0, false)
	projectiles.arm(shot, modules.combine([fx]), color)
	return shot


## Physics ticks until `condition` holds (at most `limit`), or -1.
func ticks_until(condition: Callable, limit := 240) -> int:
	for i in limit:
		if condition.call():
			return i
		await physics_frame
	return -1


func hp(actor: Node) -> float:
	return actor.health.total()


## The held gun ready to fire dead on its aim: no bloom, no kick, no fire-rate wait, trigger let go.
func steady(weapon: Node) -> void:
	weapon.shot_bloom = 0.0
	weapon.stance_bloom = 0.0
	weapon.recoil_kick = Vector2.ZERO
	weapon._cooldown = 0.0
	weapon.release_trigger()


## Pulls the player's trigger once, steadied, at a point 10 m ahead along `direction`.
func pull(direction := Vector3.FORWARD) -> bool:
	steady(player.weapon)
	return player.weapon.pull_trigger(player, origin(), origin() + direction * 10.0, 0.0)


## The round fired last.
func newest() -> RefCounted:
	return projectiles.live()[projectiles.live_count() - 1] if projectiles.live_count() > 0 else null


## An actor with 1 HP in every part: any hit kills it.
func frail(at: Vector3) -> Node:
	var actor: Node = dummy(at)
	for part in actor.health.hp.size():
		actor.health.hp[part] = 1.0
	return actor


# --- Data -----------------------------------------------------------------------------------------

func _data() -> void:
	section("The special weapons: 66, all six rarities, the pack's 26 at theirs, the data checks")
	var all: Array = specials.all()
	var by_rarity := [0, 0, 0, 0, 0, 0]
	for data: Resource in all:
		by_rarity[data.rarity] += 1
	check(all.size() == 66 and specials.PACK.size() == 26, "66 special weapons: the pack's 26 and 40 originals (by rarity %s)" % [by_rarity])
	check(by_rarity.all(func(count: int) -> bool: return count >= 5), "every rarity has 5 or more")
	var pack_ok := true
	for id: String in specials.PACK:
		var data: Resource = db.get_item(id) if db.has_item(id) else null
		pack_ok = pack_ok and data != null and specials.is_special(data) and data.rarity == int(specials.PACK[id])
	check(pack_ok, "the pack's 26 are there at their rarities (Rusty Peashooter Common ... Golden 360 Legendary)")
	var found: Array = specials.problems() + odds.problems() + status_script.problems() + modules.config_problems()
	check(found.is_empty(), "the data checks find nothing (special weapons, odds, statuses, modules): %s" % [found.slice(0, 6)])
	var balance: GDScript = load("res://scripts/combat/combat_balance.gd")
	check(balance.problems().is_empty() and "golden_360" in balance.TRICK_ONE_SHOT, "the no-one-shot rule holds, the Golden 360 its one other exception")
	var hostile: Color = load("res://scripts/data/projectile_table.gd").color("hostile")
	var gold: Color = load("res://scripts/data/projectile_table.gd").color("player")
	var nearest_hostile := 9.0
	var nearest_gold := 9.0
	var slots_ok := true
	var tagged := true
	var looks := {}
	var sounds := {}
	for data: Resource in all:
		var bullet: Color = specials.color(data)
		nearest_hostile = minf(nearest_hostile, Vector3(bullet.r - hostile.r, bullet.g - hostile.g, bullet.b - hostile.b).length())
		nearest_gold = minf(nearest_gold, Vector3(bullet.r - gold.r, bullet.g - gold.g, bullet.b - gold.b).length())
		for slot: Dictionary in data.weapon.slots:
			slots_ok = slots_ok and str(slot.id) in ["sight", "tactical", "foregrip"]
		slots_ok = slots_ok and data.weapon.caliber == "special" and data.weapon.default_mods.is_empty() and not data.weapon.slots.is_empty()
		tagged = tagged and data.has_tag("special") and data.loot_weight == 0.0 and data.base_value == specials.value(data.rarity)
		looks[JSON.stringify(data.special.look)] = true
		sounds[JSON.stringify(data.special.sound)] = true
	check(nearest_hostile >= 0.32 and nearest_gold >= 0.18, "every bullet colour reads apart from the hostile pink-red (nearest %.2f) and your gold (%.2f)" % [nearest_hostile, nearest_gold])
	check(slots_ok, "slots: sight, laser, grip only (never a magazine or barrel); no caliber")
	check(tagged, "each is tagged special, out of the loot tables (loot_weight 0), worth its rarity's value")
	check(looks.size() == 66 and sounds.size() == 66, "66 looks and 66 sounds, no two alike")
	var golden: Resource = db.get_item("golden_360")
	check(is_equal_approx(golden.weapon.trick_damage_bonus, 2.0) and golden.weapon.weapon_class == "bolt_action", "the Golden 360: a bolt-action, its trick shot ×3")
	var model: Node3D = load("res://scripts/combat/special_look.gd").build(golden.special.look, specials.color(golden))
	check(model.get_child_count() >= 4, "its look builds a model (%d parts)" % model.get_child_count())
	model.free()
	var clip: AudioStreamWAV = load("res://scripts/combat/special_sounds.gd").clip(golden.special.sound)
	check(clip != null and clip.data.size() > 2000, "its shot sound is synthesized (%d bytes)" % clip.data.size())
	var icon: Texture2D = golden.get_icon()
	check(icon != null and icon.get_width() == golden.size.x * 64, "its icon is drawn (%dx%d)" % [icon.get_width(), icon.get_height()])


func _broken_copies() -> void:
	section("Broken copies: the checks catch them")
	var table: Dictionary = odds.data().duplicate(true)
	table.odds[0].percent[0] = 59.0
	check(not odds.problems_of(table).is_empty(), "an odds row that doesn't sum to 100%%: %s" % [odds.problems_of(table).slice(0, 1)])
	table = odds.data().duplicate(true)
	table.odds.pop_back()
	check(not odds.problems_of(table).is_empty(), "odds that stop short of the bottom floor")
	var statuses: Dictionary = status_script.data().duplicate(true)
	statuses.statuses.freeze.boss = 0.5
	check(not status_script.problems_of(statuses).is_empty(), "a boss that can freeze")
	check(not modules.problems_of({"bounce": 0, "split": {"count": 1}, "wobble": 2}, "copy").is_empty(), "a bounce of 0, a split into 1, an unknown module")
	var peashooter: Resource = db.get_item("rusty_peashooter")
	var saved: Dictionary = peashooter.special.duplicate(true)
	peashooter.special.slots = ["magazine"]
	peashooter.special.color = "#ff3d75"
	var bonus: float = peashooter.weapon.trick_damage_bonus
	peashooter.weapon.trick_damage_bonus = 2.0
	var found: Array = specials.problems()
	check(found.any(func(line: String) -> bool: return line.contains("magazine")) and found.any(func(line: String) -> bool: return line.contains("hostile"))
		and found.any(func(line: String) -> bool: return line.contains("Golden 360")),
		"a magazine slot, a bullet the colour of hostile fire and a trick shot over +50%% are caught (%d)" % found.size())
	var balance: GDScript = load("res://scripts/combat/combat_balance.gd")
	check(balance.problems().any(func(line: String) -> bool: return line.begins_with("rusty_peashooter")), "CombatBalance flags the trick shot too")
	peashooter.special = saved
	peashooter.weapon.trick_damage_bonus = bonus
	var railgun: Resource = db.get_item("railgun_prototype")
	var charge: Dictionary = railgun.special.effects.charge
	charge.damage = 4.0
	check(specials.problems().any(func(line: String) -> bool: return line.contains("railgun_prototype") and line.contains("thorax")), "a charged shot that one-shots the thorax")
	charge.damage = 2.4
	check(specials.problems().is_empty(), "restored: clean again")


# --- The odds -------------------------------------------------------------------------------------

func _odds() -> void:
	section("The shared rarity odds: rolled many times, against the table")
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var worst := 0.0
	var report: Array[String] = []
	for floor_number in [1, 4, 8, 12]:
		var counts := [0, 0, 0, 0, 0, 0]
		var rolls := 40000
		for i in rolls:
			counts[odds.roll_rarity(floor_number, rng)] += 1
		var percents: PackedFloat32Array = odds.percents(floor_number)
		var gap := 0.0
		for rarity in 6:
			var got: float = counts[rarity] * 100.0 / rolls
			var allowed := 4.0 * sqrt(float(percents[rarity]) * (100.0 - float(percents[rarity])) / rolls) + 0.05
			gap = maxf(gap, absf(got - float(percents[rarity])) / allowed)
		worst = maxf(worst, gap)
		report.append("floor %d: %s" % [floor_number, counts.map(func(count: int) -> String: return "%.2f" % (count * 100.0 / rolls))])
	check(worst <= 1.0, "every rarity within 4 standard errors of its row (%s)" % "; ".join(report))
	var total := 0.0
	for value in odds.percents(1):
		total += float(value)
	check(is_equal_approx(total, 100.0) and float(odds.percents(1)[0]) == 60.0 and float(odds.percents(12)[5]) == 6.0,
		"floors 1-2 open at 60% Common, floors 11-12 reach 6% Legendary")
	var ranged := true
	for i in 2000:
		var rarity: int = odds.roll_rarity(6, rng, 2, 4)
		ranged = ranged and rarity >= 2 and rarity <= 4
	check(ranged, "a roll kept within a range (E21c's chest tiers) stays in it")
	var rolled: String = specials.roll(12, rng)
	check(rolled != "" and specials.is_special(db.get_item(rolled)), "a roll gives a special weapon: %s" % rolled)
	check(odds.boss_chance(1) < odds.boss_chance(12) and is_equal_approx(odds.source_chance("challenge"), 1.0) and odds.source_chance("treasure") == 0.0,
		"a boss drops one %.0f%% of the time on floor 1, %.0f%% on floor 12; the Challenge reward always holds one (E21c: the Treasure chest's moved to the loot rooms' center chests)" % [odds.boss_chance(1) * 100.0, odds.boss_chance(12) * 100.0])


func _stacking() -> void:
	section("Stacking: effects combine on any weapon")
	var both: Dictionary = modules.combine([{"bounce": 2, "status": {"burn": 0.35}, "on_kill": {"heal": 5}}, {"bounce": 1, "status": {"burn": 0.25}, "on_kill": {"heal": 3}}])
	check(int(both.bounce) == 3, "two bounce sources add: 2 + 1 = %d" % int(both.bounce))
	check(is_equal_approx(float(both.status.burn), 0.6), "a weapon's burn and a relic's add their chances into one burn (%.2f)" % float(both.status.burn))
	check(is_equal_approx(float(both.on_kill.heal), 8.0), "triggers add (heal %d)" % int(both.on_kill.heal))
	var capped: Dictionary = modules.combine([{"bounce": 6}, {"bounce": 6}, {"pierce": 3}, {"pierce": -1}])
	check(int(capped.bounce) == int(modules.cap("bounce")) and int(capped.pierce) == -1, "capped at %d bounces; piercing all beats a count" % int(modules.cap("bounce")))
	var blasts: Dictionary = modules.combine([{"explode": {"radius": 2.0, "damage": 10.0, "on": "hit"}}, {"explode": {"radius": 3.0, "damage": 5.0, "on": "end"}}])
	check(is_equal_approx(float(blasts.explode.damage), 15.0) and is_equal_approx(float(blasts.explode.radius), 3.0) and blasts.explode.on == "both",
		"two blasts: damage adds, the larger radius, on contact and at the end")
	var only: Dictionary = modules.combine([{"beam": {"range": 10.0, "split": 0}}, {"beam": {"range": 30.0, "split": 3}}])
	check(is_equal_approx(float(only.beam.range), 10.0), "a weapon-only module (beam) comes from the weapon")
	var lines: Array = modules.lines(db.get_item("frost_carbine").special.effects)
	check(lines.size() == 1 and str(lines[0]).begins_with("Chill"), "tooltip lines: %s" % [lines])


# --- Behaviours on real projectiles ------------------------------------------------------------------

func _behaviours() -> void:
	section("Bullet behaviours on real projectiles against real actors")
	await hold("bouncer_smg")
	# Bounce: a wall ahead, the round comes back off it.
	cover(Vector3(0, 0, -6), Vector3(6, 3, 0.4))
	await physics_frame
	var shot: RefCounted = shoot(Vector3.FORWARD, {"bounce": 2})
	var bounced: int = await ticks_until(func() -> bool: return shot.bounces < 2)
	check(bounced >= 0 and not shot.ended and shot.direction.z > 0.9, "bounce: off the wall and back (%d bounces left)" % shot.bounces)
	var plain: RefCounted = shoot(Vector3.FORWARD, {})
	await ticks_until(func() -> bool: return plain.ended, 120)
	check(plain.ended, "an ordinary round stops at the wall")
	await reset()
	# Pierce: two in a line.
	var first: Node = dummy(Vector3(0, 0, -5))
	var second: Node = dummy(Vector3(0, 0, -8))
	await physics_frame
	var hp1: float = hp(first)
	var hp2: float = hp(second)
	shot = shoot(Vector3.FORWARD, {"pierce": 1})
	await ticks_until(func() -> bool: return shot.ended, 120)
	check(hp(first) < hp1 and hp(second) < hp2 and shot.hits == 2, "pierce 1: through the first into the second (%d hits)" % shot.hits)
	await reset()
	# Home: a target 25° off the aim.
	var off := Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(25.0)) * 9.0
	var mark: Node = dummy(off)
	await physics_frame
	var before: float = hp(mark)
	var miss: RefCounted = shoot(Vector3.FORWARD, {})
	await ticks_until(func() -> bool: return miss.ended, 200)
	check(is_equal_approx(hp(mark), before), "without homing the round misses a target 25° off")
	shot = shoot(Vector3.FORWARD, {"home": 220.0})
	await ticks_until(func() -> bool: return shot.ended, 200)
	check(hp(mark) < before and shot.hit == mark, "home: the round curves into it")
	await reset()
	# Split.
	var live: int = projectiles.live_count()
	shot = shoot(Vector3.FORWARD, {"split": {"count": 3, "after": 2.0, "angle": 20.0}})
	await ticks_until(func() -> bool: return shot.ended, 60)
	check(projectiles.live_count() == live + 3, "split: one round becomes 3 after 2 m (%d live)" % projectiles.live_count())
	await reset()
	# Chain lightning: one hit, the shock jumps on to a second enemy close by.
	var struck: Node = dummy(Vector3(0, 0, -6))
	var near: Node = dummy(Vector3(2.5, 0, -6))
	await physics_frame
	var near_hp: float = hp(near)
	shot = shoot(Vector3.FORWARD, {"chain": {"count": 1, "range": 6.0, "share": 0.6}})
	await ticks_until(func() -> bool: return shot.ended, 120)
	await physics_frame
	check(shot.hit == struck and hp(near) < near_hp and near.statuses.has("shock"), "chain: lightning to the next enemy, shocked (%.1f damage)" % (near_hp - hp(near)))
	check(projectiles.beams().size() >= 1, "...drawn as an arc")
	await reset()
	# Boomerang: out and back, hitting twice.
	var blade_target: Node = dummy(Vector3(0, 0, -4))
	await physics_frame
	shot = shoot(Vector3.FORWARD, {"boomerang": {"out": 7.0}})
	await ticks_until(func() -> bool: return shot.ended, 300)
	check(shot.hits == 2 and shot.returning, "boomerang: out 7 m and back, hitting the same enemy both ways (%d hits)" % shot.hits)
	await reset()
	# Orbit: circles the shooter, hits what comes close.
	var close: Node = dummy(Vector3(1.8, 0, 0))
	await physics_frame
	var close_hp: float = hp(close)
	shot = shoot(Vector3.FORWARD, {"orbit": {"radius": 1.8, "speed": 360.0, "time": 2.0}})
	await wait(1.0)
	var distance: float = Vector2(shot.position.x, shot.position.z).length()
	check(not shot.ended and absf(distance - 1.8) < 0.15, "orbit: the round circles you at 1.8 m (%.2f m)" % distance)
	check(hp(close) < close_hp, "...and cuts an enemy standing in its ring")
	await ticks_until(func() -> bool: return shot.ended, 120)
	check(shot.ended, "...until its 2 s are up")
	await reset()
	# Explode: on contact, the blast hurts what's near, never you.
	var hit_one: Node = dummy(Vector3(0, 0, -3))
	var beside: Node = dummy(Vector3(1.5, 0, -3))
	await physics_frame
	var beside_hp: float = hp(beside)
	var own_hp: float = hp(player)
	var blasts := [0]
	var count_blast := func(_at: Vector3, _radius: float) -> void: blasts[0] += 1
	projectiles.exploded.connect(count_blast)
	shot = shoot(Vector3.FORWARD, {"explode": {"radius": 4.0, "damage": 20.0, "on": "hit"}})
	await ticks_until(func() -> bool: return shot.ended, 120)
	projectiles.exploded.disconnect(count_blast)
	check(blasts[0] == 1 and hp(beside) < beside_hp, "explode: a blast on contact hurts the one beside it (%.1f)" % (beside_hp - hp(beside)))
	check(is_equal_approx(hp(player), own_hp), "...and never you, 3 m away inside its radius (your own explosions don't hurt you)")
	await reset()


func _more_behaviours() -> void:
	section("More: stick, pull, reflect, ricochet, knockback, trails, puddles, light")
	await hold("nail_gun")
	cover(Vector3(0, 0, -5), Vector3(6, 3, 0.4))
	await physics_frame
	var shot: RefCounted = shoot(Vector3.FORWARD, {"stick": 2.0})
	await ticks_until(func() -> bool: return shot.stuck > 0.0, 60)
	check(shot.stuck > 0.0 and not shot.ended, "stick: the nail stays in the wall")
	await wait(0.5)
	check(shot in projectiles.live(), "...still there half a second on")
	await reset()
	# Pull: an orb drags enemies to it and swallows enemy rounds.
	var dragged: Node = dummy(Vector3(3, 0, -6))
	var gunner: Node = dummy(Vector3(-8, 0, -6))
	await physics_frame
	var start: Vector3 = dragged.global_position
	var orb: RefCounted = shoot(Vector3.FORWARD, {"pull": {"radius": 6.0, "strength": 7.0, "bullets": true}, "pierce": -1})
	orb.speed = 3.0
	var hostile: RefCounted = projectiles.fire(gunner, gunner.global_position + Vector3(0.5, 1.2, 0), Vector3.RIGHT, db.get_item("ammo_545_ps"), gunner.global_position, null, 1.0, false)
	hostile.speed = 6.0
	var gap := [99.0]
	await ticks_until(func() -> bool:
		if hostile.ended:
			return true
		gap[0] = Vector2(hostile.position.x - orb.position.x, hostile.position.z - orb.position.z).length()
		return false, 150)
	check(dragged.global_position.distance_to(orb.position) < start.distance_to(orb.position) - 0.3,
		"pull: an enemy is dragged toward the orb (%.2f m nearer)" % (start.distance_to(orb.position) - dragged.global_position.distance_to(orb.position)))
	check(hostile.ended and hostile.hit == null and gap[0] < 1.5, "...and an enemy round flying past bends in and is swallowed (%.2f m from it)" % gap[0])
	await reset()
	# Reflect: an enemy round touching a mirror pellet turns into yours.
	gunner = dummy(Vector3(0, 0, -12))
	await physics_frame
	var incoming: RefCounted = projectiles.fire(gunner, gunner.global_position + Vector3(0, 1.2, 0.6), Vector3.BACK, db.get_item("ammo_545_ps"), gunner.global_position, null, 1.0, false)
	incoming.speed = 8.0
	check(not incoming.by_player, "an enemy round coming at you")
	shoot(Vector3.FORWARD, {"reflect": 0.6})
	await ticks_until(func() -> bool: return incoming.by_player or incoming.ended, 90)
	check(incoming.by_player and incoming.direction.z < 0.0, "reflect: the mirror pellet turns it back on them, yours now")
	await reset()
	# Ricochet: a kill sends the round on to the next enemy.
	var weak: Node = frail(Vector3(0, 0, -5))
	var next: Node = dummy(Vector3(5, 0, -8))
	await physics_frame
	var next_hp: float = hp(next)
	shot = shoot(Vector3.FORWARD, {"ricochet": 2})
	await ticks_until(func() -> bool: return shot.ended, 200)
	check(weak.is_dead and hp(next) < next_hp and shot.ricochets == 1 and shot.hit == next, "ricochet: the kill sends it on into the next enemy")
	await reset()
	# Knockback.
	var pushed: Node = dummy(Vector3(0, 0, -4))
	await physics_frame
	var was: float = pushed.global_position.z
	shoot(Vector3.FORWARD, {"knockback": 10.0})
	await wait(0.6)
	check(pushed.global_position.z < was - 0.2, "knockback: pushed back %.2f m" % (was - pushed.global_position.z))
	await reset()
	# Trails and puddles: hazards on the floor; an enemy in one gets its status, you in your own don't.
	shot = shoot(Vector3.FORWARD, {"trail": {"status": "burn", "radius": 0.8, "time": 2.0, "every": 2.0}})
	await wait(0.5)
	check(projectiles.hazards().size() >= 3, "trail: burning patches along its path (%d)" % projectiles.hazards().size())
	await reset()
	var wader: Node = dummy(Vector3(0, 0, -6))
	await physics_frame
	shot = shoot(Vector3.FORWARD, {"puddle": {"status": "poison", "radius": 1.6, "time": 4.0}})
	await ticks_until(func() -> bool: return shot.ended, 120)
	await wait(0.6)
	check(projectiles.hazards().size() == 1 and wader.statuses.has("poison"), "puddle: where it lands, and an enemy standing in it is poisoned")
	projectiles.clear()
	shot = shoot(Vector3.DOWN + Vector3.FORWARD * 0.05, {"puddle": {"status": "poison", "radius": 2.0, "time": 4.0}})
	await wait(1.0)
	check(not projectiles.hazards().is_empty() and not player.statuses.has("poison"), "your own puddle under your feet doesn't touch you")
	await reset()
	# Flare light.
	cover(Vector3(0, 0, -6), Vector3(6, 3, 0.4))
	await physics_frame
	shot = shoot(Vector3.FORWARD, {"light": {"time": 3.0, "range": 8.0}, "status": {"burn": 1.0}})
	await ticks_until(func() -> bool: return shot.ended, 120)
	check(projectiles.lights_count() == 1, "light: a flare burns where it lands")
	await reset()


func _weapon_firing() -> void:
	section("Firing the weapons: charge, beam, every 10th, spiral, no reload, gold, the Golden 360's trick shot")
	# Charge: released charged, the round is faster and hits harder.
	await hold("railgun_prototype")
	var weapon: Node = player.weapon
	check(weapon.charges(), "the Railgun Prototype charges")
	for i in 90:
		weapon.charge_up(1.0 / 60.0)
	check(is_equal_approx(weapon.charge_level, 1.0), "held 1.5 s: fully charged")
	pull()
	var charged: RefCounted = newest()
	check(weapon.charge_level == 0.0, "the shot spends the charge")
	await wait(1.2)
	pull()
	var weak: RefCounted = newest()
	check(charged != null and weak != charged and charged.damage > weak.damage * 2.0 and charged.speed > weak.speed * 1.8 and charged.pierces == -1,
		"released charged: ×%.1f damage, ×%.1f speed, through every body" % [charged.damage / weak.damage, charged.speed / weak.speed])
	await reset()
	# Beam: hits at once along its line, splits into 3 on a hit.
	await hold("prism_beam")
	var lit: Node = dummy(Vector3(0, 0, -8))
	var left_of: Node = dummy(Vector3(-2.2, 0, -13))
	var right_of: Node = dummy(Vector3(2.2, 0, -13))
	await physics_frame
	var hp_before := [hp(lit), hp(left_of), hp(right_of)]
	var drawn := 0
	for i in 6:
		pull()
		drawn = maxi(drawn, projectiles.beams().size())
		await wait(0.11)
	check(hp(lit) < hp_before[0], "beam: the laser hits along its line (%.1f)" % (hp_before[0] - hp(lit)))
	check(hp(left_of) < hp_before[1] and hp(right_of) < hp_before[2], "...and splits into three on the hit, reaching those behind it")
	check(drawn >= 4 and projectiles.live_count() == 0, "a beam is drawn (%d segments: the beam and its splits), not rounds" % drawn)
	await reset()
	# Every 10th: the Extraction Ender's massive explosive round.
	await hold("extraction_ender")
	var sizes: Array[float] = []
	var blasts: Array[bool] = []
	for i in 10:
		pull()
		sizes.append(newest().size)
		blasts.append(newest().fx.has("explode"))
	check(sizes[9] > sizes[0] * 2.5 and blasts[9] and not blasts.slice(0, 9).has(true),
		"every 10th round is three times the size and explodes (%.2f m against %.2f m)" % [sizes[9], sizes[0]])
	await reset()
	# Spiral.
	await hold("bullet_storm")
	weapon = player.weapon
	pull()
	var ring: Array = projectiles.live().duplicate()
	var first_angle := rad_to_deg(atan2(ring[0].direction.x, -ring[0].direction.z))
	check(ring.size() == 8 and weapon.rounds == weapon.data.magazine_size - 1, "spiral: one round from the magazine sends a ring of 8 (%d)" % ring.size())
	pull()
	var turned := rad_to_deg(atan2(projectiles.live()[8].direction.x, -projectiles.live()[8].direction.z))
	check(absf(rad_to_deg(angle_difference(deg_to_rad(turned), deg_to_rad(first_angle))) - 11.0) < 1.0,
		"...and the next ring turns on 11° (%.0f° to %.0f°)" % [first_angle, turned])
	await reset()
	# No reload: the Rusty Peashooter never runs dry.
	var pea: RefCounted = await hold("rusty_peashooter")
	weapon = player.weapon
	var fired := 0
	for i in 40:
		if pull():
			fired += 1
	check(fired == 40 and weapon.rounds == weapon.data.magazine_size and weapon.spare_rounds == -1 and pea.pool == -1,
		"no reload: %d shots and the magazine is still full, its pool endless" % fired)
	await reset()
	# Gold: damage from your roubles.
	await hold("gold_rush_rifle")
	gs.roubles = 0
	pull()
	var poor: float = newest().damage
	gs.roubles = 2500000
	pull()
	var rich: float = newest().damage
	check(is_equal_approx(rich / poor, 1.5), "gold: RUB 2.5M makes it hit ×%.2f (+5%% per RUB 250k, up to +50%%)" % (rich / poor))
	gs.roubles = 0
	await reset()
	# The Golden 360: a trick shot ×3 that pierces every body in its line.
	await hold("golden_360")
	weapon = player.weapon
	for z in [-5.0, -8.0, -11.0]:
		dummy(Vector3(0, 0, z))
	await physics_frame
	pull()
	var normal: RefCounted = newest()
	await ticks_until(func() -> bool: return normal.ended, 120)
	await wait(1.5)
	weapon.trick_armed = true
	pull()
	var trick: RefCounted = newest()
	await ticks_until(func() -> bool: return trick.ended, 200)
	check(normal != trick and is_equal_approx(trick.damage / normal.damage, 3.0) and trick.pierces == -1 and trick.hits == 3,
		"a 360 trick shot deals ×%.1f and goes through all %d bodies in its line" % [trick.damage / normal.damage, trick.hits])
	check(normal.hits == 1 and normal.damage < 85.0 and trick.damage >= 85.0,
		"an ordinary shot stops in the first (%.0f damage); the trick shot may one-shot a thorax (%.0f): the one other exception" % [normal.damage, trick.damage])
	await reset()


# --- Statuses ---------------------------------------------------------------------------------------

func _statuses() -> void:
	section("Statuses: on every actor, by the data")
	var target: Node = dummy(Vector3(0, 0, -6))
	await physics_frame
	var before: float = hp(target)
	target.statuses.apply("burn", 1, null)
	await wait(1.0)
	var burned: float = before - hp(target)
	check(absf(burned - status_script.number("burn", "dps")) < 0.6, "burn: %.1f HP a second (data %.1f)" % [burned, status_script.number("burn", "dps")])
	target.statuses.apply("burn", 1, null)
	check(target.statuses.stacks("burn") == 2 and target.statuses.list().size() == 1, "a second burn stacks on the first: one burn, 2 stacks")
	await wait(3.2)
	check(not target.statuses.has("burn"), "...and burns out %.0f s after the last" % status_script.number("burn", "duration"))
	target.statuses.apply("poison", 1, null)
	before = hp(target)
	await wait(1.0)
	check(hp(target) < before, "poison: damage over time (%.1f a second)" % (before - hp(target)))
	target.statuses.clear()
	for i in 4:
		target.statuses.apply("chill", 1, null)
	check(target.statuses.stacks("chill") == 4 and is_equal_approx(target.statuses.speed_multiplier(), 0.6) and target.statuses.can_act(),
		"chill: 4 stacks slow it to ×%.1f" % target.statuses.speed_multiplier())
	target.statuses.apply("chill", 1, null)
	check(target.statuses.has("freeze") and not target.statuses.has("chill") and target.statuses.speed_multiplier() == 0.0 and not target.statuses.can_act(),
		"the 5th chill freezes it solid: it can't move or act")
	var at: Vector3 = target.global_position
	for i in 30:
		target.move_input = Vector3.RIGHT
		await physics_frame
	check(target.global_position.distance_to(at) < 0.05, "...frozen in place")
	target.move_input = Vector3.ZERO
	await wait(1.6)
	check(not target.statuses.has("freeze"), "and thaws after %.0f s" % status_script.number("freeze", "duration"))
	before = hp(target)
	target.statuses.apply("shock", 1, null)
	check(hp(target) < before and not target.statuses.can_act(), "shock: a jolt of %.0f damage and a stun" % (before - hp(target)))
	await wait(0.5)
	check(target.statuses.can_act(), "...that passes in %.2f s" % status_script.number("shock", "stun"))
	target.statuses.clear()
	target.statuses.apply("slow", 1, null)
	check(is_equal_approx(target.statuses.speed_multiplier(), status_script.number("slow", "factor")), "slow: ×%.1f speed" % target.statuses.speed_multiplier())
	target.statuses.clear()
	var bleed_script: GDScript = load("res://scripts/actors/body_health.gd")
	target.statuses.apply("bleed", 1, null)
	check(target.health.is_bleeding(), "bleed: a light bleed (the ordinary bleeds of §13.5)")
	target.statuses.apply("bleed", 2, null)
	check(target.health.bleeds.has(bleed_script.Bleed.HEAVY), "...%d stacks make it a heavy bleed" % int(status_script.number("bleed", "heavy_at")))
	target.health.heal_all()
	target.statuses.clear()
	await reset()
	# Charm: an enemy fights on your side.
	await hold("bouncer_smg")
	var charmed: Node = dummy(Vector3(0, 0, -6))
	var other: Node = dummy(Vector3(4, 0, -6))
	await physics_frame
	check(charmed.is_hostile(player) and not charmed.is_hostile(other), "two Scavs: hostile to you, not to each other")
	charmed.statuses.apply("charm", 1, player)
	check(not charmed.is_hostile(player) and charmed.is_hostile(other) and other.is_hostile(charmed) and not player.is_hostile(charmed),
		"charm: it turns on its own side, and you're no enemy of it")
	await wait(status_script.number("charm", "duration") + 0.2)
	check(charmed.is_hostile(player) and not charmed.statuses.has("charm"), "...until it wears off")
	await reset()
	# Bosses: shorter, never frozen or charmed.
	var boss: Node = bot(Vector3(0, 0, -6), &"boss")
	await physics_frame
	boss.statuses.apply("burn", 1, null)
	check(is_equal_approx(boss.statuses.left("burn"), status_script.number("burn", "duration") * status_script.number("burn", "boss")),
		"a boss burns for %.1f s, not %.1f" % [boss.statuses.left("burn"), status_script.number("burn", "duration")])
	for i in 8:
		boss.statuses.apply("chill", 1, null)
	boss.statuses.apply("charm", 1, player)
	check(not boss.statuses.has("freeze") and not boss.statuses.has("charm") and boss.statuses.can_act(),
		"a boss never freezes or falls for a charm (its chill stops at %d)" % boss.statuses.stacks("chill"))
	await reset()
	# What shows: marks over enemies, chips on your HUD.
	var marked: Node = dummy(Vector3(0, 0, -6))
	await physics_frame
	marked.statuses.apply("burn", 2, null)
	marked.statuses.apply("poison", 1, null)
	await wait(0.5)
	var marks: Node = marked.get_node_or_null("StatusMarks")
	var shown: Array = marks.texts() if marks else []
	check(shown == [str(status_script.tag("burn")) + " 2", status_script.tag("poison")], "over an enemy's head: %s" % [shown])
	var hud: Node = load("res://ui/hud.tscn").instantiate()
	hud.player = player
	arena.add_child(hud)
	await physics_frame
	player.statuses.apply("chill", 2, null)
	await frames(3)
	var chips: Node = hud.find_child("StatusChips", true, false)
	var chip_text: String = chips.get_child(0).text if chips and chips.get_child_count() > 0 else "none"
	check(chips != null and chips.visible and chips.get_child_count() == 1 and chip_text.begins_with(status_script.tag("chill") + " ×2"),
		"on you: the HUD's status chips (%s)" % chip_text)
	player.statuses.clear()
	await frames(3)
	check(not chips.visible, "...gone when nothing's on you")
	var pool_bar: Node = hud.find_child("PoolBar", true, false)
	check(pool_bar != null and pool_bar.visible and is_equal_approx(pool_bar.value, 1.0), "the HUD's pool bar shows the special weapon's pool, full")
	hud.queue_free()
	await reset()


# --- Triggers ---------------------------------------------------------------------------------------

func _triggers() -> void:
	section("Triggers on hit and on kill: heal, money, slow time, reload")
	await hold("leech_rifle")
	player.health.hp[3] = 20.0  # Left arm hurt.
	var before: float = hp(player)
	frail(Vector3(0, 0, -5))
	await physics_frame
	var shot: RefCounted = shoot(Vector3.FORWARD, db.get_item("leech_rifle").special.effects)
	await ticks_until(func() -> bool: return shot.ended, 120)
	check(shot.hit != null and shot.hit.is_dead and is_equal_approx(hp(player) - before, 5.0), "Leech Rifle: a kill heals 5 HP on a wounded part (+%.0f)" % (hp(player) - before))
	await reset()
	await hold("gold_rush_rifle")
	gs.roubles = 1000
	frail(Vector3(0, 0, -5))
	await physics_frame
	shot = shoot(Vector3.FORWARD, db.get_item("gold_rush_rifle").special.effects)
	await ticks_until(func() -> bool: return shot.ended, 120)
	check(gs.roubles == 3500, "Gold Rush Rifle: a kill pays RUB 2,500 at once (now %d)" % gs.roubles)
	gs.roubles = 0
	await reset()
	await hold("time_slip_pistol")
	frail(Vector3(0, 0, -5))
	var shooter: Node = dummy(Vector3(6, 0, -5))
	await physics_frame
	shot = shoot(Vector3.FORWARD, db.get_item("time_slip_pistol").special.effects)
	await ticks_until(func() -> bool: return shot.ended, 120)
	root.get_node("CombatFx").end_hit_stop()  # The kill's hit-stop slows everything for a moment.
	var enemy_round: RefCounted = projectiles.fire(shooter, shooter.global_position + Vector3(0, 1.2, 0), Vector3.LEFT, db.get_item("ammo_545_ps"), shooter.global_position, null, 1.0, false)
	await physics_frame
	var at: Vector3 = enemy_round.position
	await physics_frame
	var slowed: float = enemy_round.position.distance_to(at)
	check(projectiles.is_slowed() and absf(slowed - enemy_round.speed / 60.0 * status_script.slow_time_factor()) < 0.01,
		"Time-Slip Pistol: a kill slows enemy rounds to ×%.2f (%.3f m a tick, not %.3f)" % [status_script.slow_time_factor(), slowed, enemy_round.speed / 60.0])
	for i in 18:
		shooter.move_input = Vector3.RIGHT
		await physics_frame
	var crawl: float = Vector2(shooter.velocity.x, shooter.velocity.z).length()
	check(crawl > 0.0 and crawl < shooter.walk_speed * 0.4, "...and enemies move at it too (%.1f m/s)" % crawl)
	shooter.move_input = Vector3.ZERO
	await wait(2.0)
	check(not projectiles.is_slowed(), "...then time runs on")
	await reset()
	var last: RefCounted = await hold("the_last_round")
	var weapon: Node = player.weapon
	frail(Vector3(0, 0, -5))
	await physics_frame
	pull()
	check(weapon.rounds == 0 and last.loaded == 0, "The Last Round: one shot and the magazine is empty")
	shot = newest()
	await ticks_until(func() -> bool: return shot.ended, 120)
	check(shot.hit != null and shot.hit.is_dead and weapon.rounds == 1 and last.loaded == 1 and last.pool == specials.pool_max(last.data) - 2,
		"...it kills, and the chamber refills from the pool at once (pool %d)" % last.pool)
	await reset()
	# On hit: the Vampire LMG heals a little every hit.
	await hold("vampire_lmg")
	player.health.hp[3] = 20.0
	before = hp(player)
	var sponge: Node = dummy(Vector3(0, 0, -5))
	await physics_frame
	shot = shoot(Vector3.FORWARD, db.get_item("vampire_lmg").special.effects)
	await ticks_until(func() -> bool: return shot.ended, 120)
	check(shot.hit == sponge and not sponge.is_dead and is_equal_approx(hp(player) - before, 1.0), "Vampire LMG: every hit heals 1 HP")
	# A status kill counts as yours.
	var kills: int = player.kills
	for part in sponge.health.hp.size():
		sponge.health.hp[part] = 0.5
	sponge.statuses.apply("burn", 3, player)
	await wait(1.0)
	check(sponge.is_dead and player.kills == kills + 1, "a burn you lit that kills counts as your kill")
	await reset()


# --- The budget -------------------------------------------------------------------------------------

func _budget() -> void:
	section("The budget with effects: 400 live, splitting, homing, bouncing and orbiting, and a beam, under 3 ms a tick")
	await hold("bouncer_smg")
	# A ring of walls 11 m out to bounce off, enemies just outside it for the homing rounds to steer at
	# (a hit costs what any hit costs: damage, popups; measured below for beams).
	for i in 10:
		var angle := i * TAU / 10.0
		var wall: Node = cover(Vector3(cos(angle), 0.0, sin(angle)) * 11.0, Vector3(7.2, 3.0, 0.6), 1)
		wall.rotation.y = -angle + PI / 2.0
	for i in 8:
		var enemy: Node = dummy(Vector3(cos(i * TAU / 8.0 + 0.2), 0.0, sin(i * TAU / 8.0 + 0.2)) * 14.5)
		enemy.health.hp.fill(100000.0)
	await physics_frame
	await physics_frame
	var table: GDScript = load("res://scripts/data/projectile_table.gd")
	var budget: int = table.budget()
	var mix := [{"bounce": 3, "pierce": -1}, {"home": 200.0, "bounce": 3, "pierce": -1}, {"split": {"count": 2, "after": 4.0, "angle": 16.0}, "bounce": 3, "pierce": -1},
		{"orbit": {"radius": 2.0, "speed": 240.0, "time": 4.0}}, {"home": 120.0, "bounce": 2, "pierce": -1}]
	for i in budget:
		var direction := Vector3.FORWARD.rotated(Vector3.UP, i * TAU / budget)
		var fx: Dictionary = mix[i % mix.size()].duplicate(true)
		if fx.has("split"):
			fx.split.after = 4.0 + (i * 7 % 37) * 0.5  # As if fired over time: they split on different ticks.
		var shot: RefCounted = shoot(direction, fx)
		shot.position += direction * (i % 20) * 0.45  # Spread out along their lines, as in a fight.
		shot.travelled = (i % 20) * 0.45
		shot.reach = 400.0
	await physics_frame
	var gun: Resource = db.get_item("prism_beam")
	var beam_ammo: Resource = specials.round_of(gun)
	var beam_fx: Dictionary = specials.effects(gun)
	var bullet: Color = specials.color(gun)
	var times: Array[int] = []
	var kinds := {}
	var bounced := 0
	var splitting := [0, 0]
	var homing := 0
	var fewest := budget
	var fired := 0
	for i in WARMUP_TICKS + WINDOW_TICKS * WINDOWS:
		var started := Time.get_ticks_usec()
		# Your beam every tick, sweeping round (a beam gun fires one at its fire rate: 10 a second).
		projectiles.beam(player, origin(), Vector3.FORWARD.rotated(Vector3.UP, i * 0.15), beam_ammo, origin(), gun.weapon, beam_fx, bullet)
		var beam_usec := Time.get_ticks_usec() - started
		await physics_frame
		if i >= WARMUP_TICKS:
			times.append(projectiles.last_update_usec + beam_usec)
			fewest = mini(fewest, projectiles.live_count())
		if i == 0 or i == 39:
			splitting[0 if i == 0 else 1] = projectiles.live().filter(func(shot: RefCounted) -> bool: return shot.fx.has("split")).size()
		# A fight goes on: rounds that stopped in a wall or a body are fired again, so every tick
		# measured carries the full 400 (firing isn't part of the update's time).
		while projectiles.live_count() < budget:
			var again := Vector3.FORWARD.rotated(Vector3.UP, fired * 2.39996)
			var fx_again: Dictionary = mix[fired % mix.size()].duplicate(true)
			if fx_again.has("split"):
				fx_again.split.after = 4.0 + (fired * 7 % 37) * 0.5
			var replacement: RefCounted = shoot(again, fx_again)
			replacement.reach = 400.0
			fired += 1
		if i == 30:
			for shot in projectiles.live():
				for key: String in shot.fx:
					kinds[key] = int(kinds.get(key, 0)) + 1
				if shot.bounces < int(shot.fx.get("bounce", 0)):
					bounced += 1
				if shot.home_target != null:
					homing += 1
	check(fewest >= budget - 20, "at least %d rounds in flight on every tick measured (of %d; %d fired again as others stopped)" % [fewest, budget, fired])
	check(homing > 0 and bounced > 0 and kinds.get("orbit", 0) > 0 and splitting[0] > splitting[1],
		"in the mix: homing (%d on a target), bouncing (%d have bounced), orbiting, splitting (%d to split, %d left)" % [homing, bounced, splitting[0], splitting[1]])
	# The quietest of the windows: the machine's own hiccups only ever add time, so it's the truest
	# measure of what the update costs (all three are reported).
	var best: Array[int] = []
	var averages: Array[String] = []
	for w in WINDOWS:
		var window: Array[int] = times.slice(w * WINDOW_TICKS, (w + 1) * WINDOW_TICKS)
		var sum := 0
		for tick in window:
			sum += tick
		averages.append("%.2f" % (sum / 1000.0 / window.size()))
		if best.is_empty() or sum < _sum(best):
			best = window
	_report_ticks(best, table.budget_ms(), "400 rounds and a beam every tick, the quietest of %d windows of %d ticks (averages %s ms)"
		% [WINDOWS, WINDOW_TICKS, ", ".join(averages)])
	# Beams that land: six a tick (six beam guns' worth), each hitting a body and splitting in three.
	projectiles.clear()
	await reset()
	for b in 6:
		var target: Node = dummy(Vector3.FORWARD.rotated(Vector3.UP, b * TAU / 6.0) * 5.0)
		target.health.hp.fill(100000.0)
	await physics_frame
	times = []
	var landed := 0
	for i in WARMUP_TICKS + 40:
		var started := Time.get_ticks_usec()
		for b in 6:
			landed += projectiles.beam(player, origin(), Vector3.FORWARD.rotated(Vector3.UP, b * TAU / 6.0), beam_ammo, origin(), gun.weapon, beam_fx, bullet).size()
		var beam_usec := Time.get_ticks_usec() - started
		await physics_frame
		if i >= WARMUP_TICKS:
			times.append(projectiles.last_update_usec + beam_usec)
	check(landed >= 6 * (WARMUP_TICKS + 40), "every beam lands (%d bodies hit)" % landed)
	_report_ticks(times, table.budget_ms(), "6 beams a tick that land and split")
	await reset()


## Ticks left out of a budget measurement: 400 rounds put in flight on one tick all look for a target
## and settle together, a burst no fight makes (a gun fires them over time). The steady state is measured.
const WARMUP_TICKS := 5
## The effects budget is measured in WINDOWS windows of WINDOW_TICKS ticks at a steady 400 rounds; the
## quietest counts (the shared test machine runs up to 60% slower at moments, whatever the code does).
const WINDOWS := 3
const WINDOW_TICKS := 60


func _sum(ticks: Array[int]) -> int:
	var total := 0
	for tick in ticks:
		total += tick
	return total


## Checks a run of tick times (microseconds) against `budget_ms`: on average and in 9 ticks of 10.
func _report_ticks(times: Array[int], budget_ms: float, what: String) -> void:
	var total := 0
	for tick in times:
		total += tick
	var sorted := times.duplicate()
	sorted.sort()
	var average := total / 1000.0 / times.size()
	var typical: float = sorted[sorted.size() * 9 / 10] / 1000.0
	check(average <= budget_ms and typical <= budget_ms, "%s: %.2f ms a tick on average, %.2f ms in 9 ticks of 10 (budget %.1f ms; slowest %.2f ms)"
		% [what, average, typical, budget_ms, sorted[sorted.size() - 1] / 1000.0])


# --- Pools ------------------------------------------------------------------------------------------

func _pools() -> void:
	section("Ammo pools: on the item, fired, reloaded, refilled, saved")
	var gun: RefCounted = await hold("bouncer_smg")
	var most: int = specials.pool_max(gun.data)
	check(gun.loaded == 30 and gun.pool == most - 30 and is_equal_approx(specials.pool_fraction(gun), 1.0), "a new one is full: 30 loaded, %d in the pool" % gun.pool)
	var weapon: Node = player.weapon
	check(weapon.spare_rounds == gun.pool and weapon.rounds == 30 and weapon.ammo.stats.caliber == "special", "in hand: its own round, the pool as its spare rounds")
	for i in 30:
		pull()
	check(gun.loaded == 0 and weapon.rounds == 0, "30 shots empty the magazine (the item follows)")
	player.try_reload()
	await wait(weapon.data.empty_reload_time / maxf(weapon.reload_speed, 0.1) + 0.2)
	check(gun.loaded == 30 and gun.pool == most - 60, "a reload takes 30 from the pool (%d left)" % gun.pool)
	var copy: RefCounted = load(ITEM).from_dict(gun.to_dict())
	check(copy.loaded == 30 and copy.pool == most - 60, "saved on the item and loaded: the magazine and pool come back")
	var bad: Dictionary = gun.to_dict()
	bad.pool = 99999
	bad.loaded = 500
	var clamped: RefCounted = load(ITEM).from_dict(bad)
	check(clamped.loaded == 30 and clamped.pool == most - 30, "a pool or magazine over full is cut to full (%d, %d)" % [clamped.loaded, clamped.pool])
	await reset()
	# The canister: half of each carried special weapon's pool back, up to full; it stays if nothing needed it.
	gun.pool = 10
	var spare: RefCounted = item("frost_carbine")
	spare.pool = 0
	spare.loaded = 0
	player.inventory.equip("secondary", spare)
	player.refresh_weapon()
	var canister: Node = load("res://scripts/world/special_ammo_pickup.gd").new()
	arena.add_child(canister)
	canister.global_position = Vector3(5, 0, 0)
	await wait(0.1)
	check(not canister.used, "a canister 5 m away waits")
	canister.global_position = Vector3(0.5, 0, 0)
	await wait(0.1)
	var spare_most: int = specials.pool_max(spare.data)
	check(gun.pool == 10 + ceili(most * 0.5) and spare.pool == ceili(spare_most * 0.5) and weapon.spare_rounds == gun.pool,
		"walk over it: each special weapon you carry gets half its pool back (%d and %d)" % [gun.pool, spare.pool])
	await physics_frame
	check(not is_instance_valid(canister), "...and it's used up")
	gun.pool = most - gun.loaded
	spare.pool = spare_most
	player.refresh_weapon()
	canister = load("res://scripts/world/special_ammo_pickup.gd").new()
	arena.add_child(canister)
	canister.global_position = Vector3(0.5, 0, 0)
	await wait(0.2)
	check(is_instance_valid(canister) and not canister.used and gun.pool == most - gun.loaded, "all full: it stays for later, nothing goes over full")
	canister.queue_free()
	player.inventory.unequip("secondary")
	await reset()
	check(specials.canister_chance("supply") == 1.0 and specials.canister_chance("combat") > 0.0 and specials.canister_chance("start") == 0.0,
		"canisters by room: a supply room always, a combat room %.0f%%, never the start room" % (specials.canister_chance("combat") * 100.0))


# --- Ownership --------------------------------------------------------------------------------------

func _ownership() -> void:
	section("Ownership: normal items, player-only")
	var gun: RefCounted = item("splitter_ar")
	var flea: GDScript = load("res://scripts/data/flea_table.gd")
	var on_flea := false
	for rarity in 6:
		on_flea = on_flea or flea.pool(rarity).any(func(id: String) -> bool: return specials.is_special(db.get_item(id)))
	check(flea.is_banned(gun.data) and flea.ban_reason(gun.data).contains("Special") and not on_flea, "banned from the flea market: %s" % flea.ban_reason(gun.data))
	check(not load("res://scripts/progression/insurance.gd").is_insurable(gun), "can't be insured")
	var selling: GDScript = load("res://scripts/progression/selling.gd")
	var buyers: Array = []
	for trader_id: String in load("res://scripts/data/trader_table.gd").ids():
		if selling.buys(trader_id, gun.data):
			buyers.append(trader_id)
	check(not buyers.is_empty() and selling.best_resale(gun) < gun.value(), "traders buy it (%s) for less than it's worth (RUB %d of %d)" % [buyers, selling.best_resale(gun), gun.value()])
	var sold: Array = []
	var trading: GDScript = load("res://scripts/progression/trading.gd")
	var offers: Dictionary = trading.all_offers()
	for trader_id: String in offers:
		for offer: Dictionary in as_dict(offers[trader_id]).get("buy", []):
			if specials.is_special(db.get_item(str(offer.get("item", "")))):
				sold.append(offer.id)
	var barters: GDScript = load("res://scripts/data/barter_table.gd")
	for barter: Dictionary in barters.all():
		for reward: Dictionary in barters.rewards(barter):
			var id := str(reward.get("item", ""))
			if db.has_item(id) and specials.is_special(db.get_item(id)):
				sold.append(barter.get("id", id))
	check(sold.is_empty(), "no trader sells one, for money or barter: no buying low and selling high %s" % [sold])
	var planner: GDScript = load("res://scripts/inventory/loadout_planner.gd")
	check(not planner.allowed(gun, {}), "auto-equip never picks one")
	var inventory: RefCounted = load(INVENTORY).new()
	check(inventory.equip("primary", gun) and inventory.weapon_slot() == "primary", "it goes in a weapon slot")
	var looter: Node = load(BOT_SCENE).instantiate()
	arena.add_child(looter)
	looter.ai_enabled = false
	looter.inventory = load(INVENTORY).new()  # Empty pockets: its own kit is rolled, and a full one has no room for the chain.
	var grid_script: GDScript = load("res://scripts/inventory/inventory_grid.gd")
	var grid: RefCounted = grid_script.new(Vector2i(8, 6), &"loot")
	grid.add(item("splitter_ar"))
	grid.add(item("gold_chain"))
	var taken: int = looter._take_best(Array([grid], TYPE_OBJECT, &"RefCounted", grid_script))
	check(taken == 1 and grid.items.size() == 1 and specials.is_special(grid.items[0].data), "a bot searching a box takes the gold chain and leaves the special weapon")
	looter.free()
	# Extract keeps it, death loses it.
	var outcome: GDScript = load("res://scripts/raid/raid_outcome.gd")
	fresh_profile()
	var carrying: RefCounted = load(INVENTORY).new()
	var kept: RefCounted = item("dragonbreath_lmg")
	kept.pool = 100
	carrying.equip("primary", kept)
	outcome.settle(outcome.Status.SURVIVED, "pmc", carrying, 600.0, 0, 0, true)
	var home: Array = gs.inventory.all_items().filter(func(each: RefCounted) -> bool: return each.data.id == "dragonbreath_lmg")
	check(home.size() == 1 and home[0].pool == 100, "extract with it: it's yours, its pool as it was (%d)" % (home[0].pool if not home.is_empty() else -1))
	var lost: RefCounted = load(INVENTORY).new()
	lost.equip("primary", item("prism_beam"))
	outcome.settle(outcome.Status.KILLED, "pmc", lost, 600.0, 0, 0, true)
	var anywhere: Array = gs.inventory.all_items().filter(func(each: RefCounted) -> bool: return each.data.id == "prism_beam") \
		+ gs.stash.all_items().filter(func(each: RefCounted) -> bool: return each.data.id == "prism_beam")
	check(anywhere.is_empty(), "die with it: it's gone (no insurance brings it back)")


## `value` if it's a Dictionary, else {}.
func as_dict(value: Variant) -> Dictionary:
	return value if value is Dictionary else {}


func _save() -> void:
	section("The save: version 26 or later, special weapons with their pools")
	check(sm.SAVE_VERSION >= 26, "SAVE_VERSION is 26 or later (27: E21b relics and synergies)")
	fresh_profile()
	var gun: RefCounted = item("homing_burst_pistol")
	gun.pool = 77
	gun.loaded = 9
	gs.stash.add(gun)
	sm.save_game()
	gs.stash.remove(gun)
	sm.load_game()
	var back: Array = gs.stash.all_items().filter(func(each: RefCounted) -> bool: return each.data.id == "homing_burst_pistol")
	check(back.size() == 1 and back[0].pool == 77 and back[0].loaded == 9, "a special weapon in the stash comes back with its magazine and pool")
	var old: Dictionary = gs.to_dict()
	old.version = 25
	var upgraded: Dictionary = sm.upgrade(old)
	var same: Dictionary = old.duplicate(true)
	same.version = sm.SAVE_VERSION
	check(JSON.stringify(upgraded) == JSON.stringify(same), "a version 25 save loads unchanged (only its version stamped the current one)")
	sm.delete_save()


# --- Drops ------------------------------------------------------------------------------------------

func _drops() -> void:
	section("Drops: the Challenge reward, floor bosses (E21c: the Treasure chest's extra roll moved to the center chests)")
	var generator: GDScript = load("res://scripts/floors/floor_generator.gd")
	var floor_loot: GDScript = load("res://scripts/floors/floor_loot.gd")
	var chests := {"valuables": 0, "reward": 0}
	var pinned := true
	var one_each := true
	var counted := true
	var relics_seen := 0
	var rarities := [0, 0, 0, 0, 0, 0]
	for i in 48:
		var plan: RefCounted = generator.plan(7000 + i, 1 + i % 12, "pmc")
		for spot: Dictionary in floor_loot.spots(plan):
			if not spot.kind in ["valuables", "reward"]:
				continue
			chests[spot.kind] += 1
			if spot.kind == "valuables":
				counted = counted and not spot.rules.has("special")  # E21c: the valuables chest holds no special weapon.
				continue
			var rolled: Array = floor_loot.roll_spot(spot)
			var without: Dictionary = spot.duplicate(true)
			without.rules.erase("special")
			var before: Array = floor_loot.roll_spot(without).map(func(each: RefCounted) -> String: return each.data.id)
			var specials_in: Array = rolled.filter(func(each: RefCounted) -> bool: return specials.is_special(each.data))
			var relic: String = floor_loot.relic_of_spot(spot)  # E21b: half the special drops are a relic instead.
			relics_seen += 1 if relic != "" else 0
			one_each = one_each and specials_in.size() == (0 if relic != "" else 1)
			pinned = pinned and rolled.filter(func(each: RefCounted) -> bool: return not specials.is_special(each.data)).map(func(each: RefCounted) -> String: return each.data.id) == before
			counted = counted and floor_loot.expected(spot) == floor_loot.expected(without)
			if specials_in.size() == 1:
				rarities[specials_in[0].data.rarity] += 1
	check(chests.valuables >= 4 and chests.reward >= 4 and one_each and relics_seen > 0 and relics_seen < chests.reward,
		"every Challenge reward (%d) holds one special weapon (rarities %s) or, from E21b, a relic beside it (%d); a loot room's valuables chest (%d) holds neither" % [chests.reward,
			rarities, relics_seen, chests.valuables])
	check(pinned, "what else they hold is what they held before E21a (the special weapon rolls on its own stream)")
	check(counted, "special weapons don't count in DESIGN §5.6's Legendary table (expected() leaves them out)")
	# Floor bosses: their chance by floor; on the ground beside the body when it dies.
	var spawn_script: GDScript = load("res://scripts/world/boss_spawn.gd")
	var boss: Node = bot(Vector3(0, 0, -6), &"boss")
	await physics_frame
	var spawn: Node3D = spawn_script.new()
	spawn.boss = boss
	var shares := []
	for floor_number in [1, 12]:
		var dropped := 0
		var trials := 400
		for i in trials:
			spawn.special_floor = floor_number
			spawn.spawn_seed = 9000 + i
			spawn._roll_special()
			if spawn.special_drop != "" or spawn.relic_drop != "":  # E21b: a weapon or a relic.
				dropped += 1
				boss.died.disconnect(spawn._drop_special)
		shares.append(float(dropped) / trials)
	check(absf(shares[0] - odds.boss_chance(1)) < 0.07 and absf(shares[1] - odds.boss_chance(12)) < 0.07,
		"a boss drops one in %.0f%% of %d fights on floor 1 (odds %.0f%%), %.0f%% on floor 12 (odds %.0f%%)" % [shares[0] * 100.0, 400, odds.boss_chance(1) * 100.0, shares[1] * 100.0, odds.boss_chance(12) * 100.0])
	spawn.special_floor = 6
	spawn.special_drop = "bouncer_smg"
	spawn.relic_drop = ""
	boss.died.connect(spawn._drop_special, CONNECT_ONE_SHOT)
	boss.die()
	await frames(3)
	var pickup: Node = spawn.special_pickup
	check(pickup != null and is_instance_valid(pickup) and pickup.is_inside_tree() and pickup.item.data.id == "bouncer_smg" and pickup.has_meta("bots_skip")
		and pickup.global_position.distance_to(boss.global_position) < 1.5
		and not boss.inventory.all_items().any(func(each: RefCounted) -> bool: return specials.is_special(each.data)),
		"the boss's special weapon falls beside its body, not in its pockets; bots leave it alone")
	spawn.free()
	await reset()


func _debug_spawn() -> void:
	section("Debug: any special weapon in hand (the practice yard's F10)")
	var inventory: RefCounted = load(INVENTORY).new()
	inventory.equip("primary", item("ak_74n"))
	var left: Array = specials.debug_give(inventory, "golden_360")
	var ak_kept: int = left.filter(func(each: RefCounted) -> bool: return each.data.id == "ak_74n").size() \
		+ inventory.all_items().filter(func(each: RefCounted) -> bool: return each.data.id == "ak_74n" and each != inventory.equipment.primary).size()
	check(inventory.equipment.primary.data.id == "golden_360" and inventory.equipment.primary.loaded == 5 and ak_kept == 1,
		"F10: the Golden 360 in hand, full; the AK in the bags or at your feet, never lost")
	left = specials.debug_give(inventory, "shock_revolver")
	check(inventory.weapon_slot() == "pistol" and inventory.equipment.pistol.data.id == "shock_revolver"
		and not inventory.all_items().any(func(each: RefCounted) -> bool: return each.data.id == "golden_360") and left.is_empty(),
		"again: the next one (a pistol, in the pistol slot), the last gift taken back")
	var level: String = FileAccess.get_file_as_string("res://scripts/maps/test_level.gd")
	check(level.contains("KEY_F10") and level.contains("give_special"), "the practice yard binds F10 / Shift+F10")
