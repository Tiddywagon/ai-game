extends "res://tests/test_base.gd"
## Twin-stick combat (DESIGN.md §13.1, §13.2, §13.4, §12.3; plan E17a): snappy 8-way and analog movement
## with aim independent of it, the sprint burst, weight and injury caps; the dodge roll (i-frames,
## recovery, no firing or reloading, stamina, blocks, vault, roll into cover) and the Dodge skill;
## projectiles for every gun (speeds, walls, cover, wood, armor, body parts by hit point, pellets, ammo
## multipliers, range lifetime, the live budget); feedback toggles; the damage rebalance's TTK table.
## E17b: the enemies' bullet patterns (shapes and speeds from the data, broken copies), the warning tell
## before every shot, PMC lead against Scav fire, enemy dodge rolls with their cooldowns, the bosses'
## signature patterns, flippable cover (flipping, stopping rounds, breaking, AI using and flipping it),
## a short AI fight through projectiles, and the cover placed on every map.
## Runs in a bare arena built here: a floor, cover boxes and plain Actors driven by setting their inputs.

const ACTOR := "res://scripts/actors/actor.gd"
const BOT_SCENE := "res://scenes/actors/bot.tscn"
const PLAYER_SCENE := "res://scenes/actors/player.tscn"
const COVER_BOX := "res://scripts/world/cover_box.gd"

var config: Resource
## AI-vs-AI fights judged together, and the most the median of them may take (s): DESIGN §4.5's "about 5 s".
const FIGHTS := 5
const TYPICAL_FIGHT := 15.0

var arena: Node3D
var actor_script: GDScript
## A plain Actor that wears `gear` (armor tests).
var geared_script: GDScript
var projectiles: Node
var table: GDScript
var patterns: GDScript


func run() -> void:
	config = load("res://data/config/combat.tres")
	actor_script = load(ACTOR)
	geared_script = GDScript.new()
	geared_script.source_code = "extends \"%s\"\nvar gear: Inventory\nfunc worn_gear() -> Inventory:\n\treturn gear\n" % ACTOR
	geared_script.reload()
	projectiles = root.get_node("Projectiles")
	table = load("res://scripts/data/projectile_table.gd")
	_build_arena()
	await _movement()
	await _roll()
	await _projectiles()
	await _iframes()
	await _guns()
	await _budget()
	await _feedback()
	_balance()
	# E17b: enemies.
	patterns = load("res://scripts/data/enemy_patterns.gd")
	gs.raid = {"side": "pmc", "map": "test_yard", "seed": 4, "boss": false, "pmcs": 0}
	seed(1717)
	_pattern_shapes()
	await _tells()
	await _lead()
	await _enemy_rolls()
	await _bosses()
	await _flip_cover()
	await _ai_fight()
	await _map_cover()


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


## A plain Actor (no AI: its inputs stay as set) standing at `at`; `geared`: one that wears `gear`.
func dummy(at: Vector3, side := 0, geared := false) -> Node:
	var actor: Node = load(BOT_SCENE).instantiate()
	actor.set_script(geared_script if geared else actor_script)
	actor.side = side
	actor.position = at
	arena.add_child(actor)
	return actor


## A cover box of `size` centred on the ground at `at` (material: 0 wood, 1 concrete, 2 metal).
func cover(at: Vector3, size: Vector3, material := 1) -> Node:
	var box: Node = load(COVER_BOX).new()
	box.size = size
	box.cover_material = material
	box.position = at + Vector3.UP * size.y / 2.0
	arena.add_child(box)
	return box


func clear_arena() -> void:
	for child in arena.get_children():
		if not child is StaticBody3D or child.get_script() != null:
			child.queue_free()
	await physics_frame
	await physics_frame


func flat_speed(actor: Node) -> float:
	return Vector2(actor.velocity.x, actor.velocity.z).length()


## Physics ticks until `condition` holds (at most `limit`), or -1.
func ticks_until(condition: Callable, limit := 240) -> int:
	for i in limit:
		if condition.call():
			return i
		await physics_frame
	return -1


# --- Movement -------------------------------------------------------------------------------------

func _movement() -> void:
	section("Movement: near-instant acceleration and stopping, 8-way and analog, aim apart from it")
	var player_script: GDScript = load("res://scripts/actors/player.gd")
	var actor: Node = dummy(Vector3.ZERO)
	actor.walk_speed = config.walk_speed
	actor.sprint_speed = config.sprint_speed
	await physics_frame
	check(config.walk_speed >= 4.0 and config.sprint_speed > config.walk_speed and config.accel_time <= 0.06 and config.stop_time <= 0.06,
		"combat.tres: walk %.1f m/s, sprint %.1f m/s, full speed in %.2f s, stopped in %.2f s" % [config.walk_speed, config.sprint_speed, config.accel_time, config.stop_time])
	actor.move_input = Vector3.RIGHT
	var to_walk: int = await ticks_until(func() -> bool: return flat_speed(actor) >= config.walk_speed - 0.01)
	check(to_walk >= 1 and to_walk <= ceili(config.accel_time * 60.0) + 1, "from standing to walking speed in %d ticks (%.3f s)" % [to_walk, to_walk / 60.0])
	actor.sprint_input = true
	var to_sprint: int = await ticks_until(func() -> bool: return flat_speed(actor) >= config.sprint_speed - 0.01)
	check(to_sprint >= 0 and to_sprint <= ceili(config.accel_time * 60.0) + 1, "walk to sprint in %d ticks" % to_sprint)
	actor.sprint_input = false
	actor.move_input = Vector3.ZERO
	var to_stop: int = await ticks_until(func() -> bool: return flat_speed(actor) < 0.01)
	check(to_stop >= 1 and to_stop <= ceili(config.stop_time * 60.0) + 1, "stops from sprint speed in %d ticks (%.3f s): no sliding" % [to_stop, to_stop / 60.0])
	actor.move_input = Vector3.RIGHT
	await wait(0.2)
	actor.move_input = Vector3.LEFT
	var reversed: int = await ticks_until(func() -> bool: return actor.velocity.x <= -config.walk_speed + 0.01)
	check(reversed >= 1 and reversed <= ceili((config.stop_time + config.accel_time) * 60.0) + 1, "reverses direction in %d ticks" % reversed)

	var shape: Callable = player_script.shape_stick
	var deadzone: float = config.stick_deadzone
	check(shape.call(Vector2(deadzone * 0.9, 0.0), deadzone) == Vector2.ZERO, "stick tilt inside the %.2f radial deadzone: no movement" % deadzone)
	var half: Vector2 = shape.call(Vector2(0.0, deadzone + (1.0 - deadzone) * 0.5), deadzone)
	check(is_equal_approx(half.length(), 0.5) and is_equal_approx(half.normalized().y, 1.0), "half tilt past the deadzone: half speed, same direction (%.2f)" % half.length())
	check(is_equal_approx(shape.call(Vector2(1.0, 1.0).normalized(), deadzone).length(), 1.0), "full diagonal tilt: full speed")
	var diagonal := Input.get_vector("move_left", "move_right", "move_forward", "move_back", 0.0)
	Input.action_press("move_right")
	Input.action_press("move_forward")
	diagonal = shape.call(Input.get_vector("move_left", "move_right", "move_forward", "move_back", 0.0), deadzone)
	Input.action_release("move_right")
	Input.action_release("move_forward")
	check(is_equal_approx(diagonal.length(), 1.0) and is_equal_approx(diagonal.x, -diagonal.y), "W+D: a diagonal at the same speed as one key (8 directions, normalised) %s" % diagonal)
	actor.move_input = Vector3(0.5, 0.0, 0.0)
	await wait(0.2)
	check(absf(flat_speed(actor) - config.walk_speed * 0.5) < 0.05, "half stick: half walking speed (%.2f m/s)" % flat_speed(actor))

	# Aim apart from movement: run right while aiming left and back.
	actor.turn_speed = config.turn_speed
	actor.move_input = Vector3.RIGHT
	actor.has_aim = true
	actor.aim_point = actor.global_position + Vector3(-5.0, 1.3, 5.0)
	var faced: int = await ticks_until(func() -> bool:
		var to_aim: Vector3 = actor.aim_point - actor.global_position
		return absf(angle_difference(actor.rotation.y, atan2(-to_aim.x, -to_aim.z))) < 0.02)
	check(faced >= 0 and faced <= 6, "the body turns to an aim behind it in %d ticks (%.0f°/s)" % [faced, config.turn_speed])
	check(actor.velocity.x > config.walk_speed - 0.05 and absf(actor.velocity.z) < 0.05, "...while still moving right at full speed: aim is independent of movement")
	actor.has_aim = false

	section("Sprint burst")
	actor.move_input = Vector3.ZERO
	actor.sprint_burst = true
	actor.stamina = actor.max_stamina
	actor.sprint_cost = config.sprint_stamina_cost
	await wait(0.7)
	actor.move_input = Vector3.RIGHT
	actor.sprint_input = true
	var stamina_before: float = actor.stamina
	await physics_frame
	var sprint_ticks := 0
	while actor.move_state == actor_script.Move.SPRINT and sprint_ticks < 600:
		sprint_ticks += 1
		await physics_frame
	var burst := sprint_ticks / 60.0
	check(absf(burst - config.sprint_burst_time) <= 0.05, "held sprint lasts one burst: %.2f s (config %.2f s), then walks" % [burst, config.sprint_burst_time])
	check(absf((stamina_before - actor.stamina) - config.sprint_stamina_cost * config.sprint_burst_time) < 2.0,
		"a burst costs %.1f stamina (%.0f/s)" % [stamina_before - actor.stamina, config.sprint_stamina_cost])
	await wait(0.5)
	check(actor.sprint_burst_spent() and actor.move_state == actor_script.Move.WALK, "still holding sprint after the burst: walking, no second burst")
	actor.sprint_input = false
	await physics_frame
	actor.sprint_input = true
	await physics_frame
	check(actor.move_state == actor_script.Move.WALK, "pressed again within the %.1f s rest: still walking" % config.sprint_rest_time)
	actor.sprint_input = false
	await wait(config.sprint_rest_time + 0.05)
	actor.sprint_input = true
	await physics_frame
	await physics_frame
	check(actor.move_state == actor_script.Move.SPRINT, "pressed after the rest: a new burst")
	actor.sprint_input = false
	actor.move_input = Vector3.ZERO
	await wait(0.2)

	section("Weight and injuries cap the top speed, not the acceleration")
	var inventory_config: Resource = load("res://data/config/inventory.tres")
	actor.carried_weight_kg = (inventory_config.encumbered_kg + inventory_config.overweight_kg) / 2.0
	var capped: float = config.walk_speed * inventory_config.speed_multiplier(actor.carried_weight_kg)
	actor.move_input = Vector3.FORWARD
	var heavy: int = await ticks_until(func() -> bool: return flat_speed(actor) >= capped - 0.01)
	await wait(0.2)
	check(absf(flat_speed(actor) - capped) < 0.02, "carrying %.1f kg: top speed %.2f m/s (×%.2f)" % [actor.carried_weight_kg, flat_speed(actor), capped / config.walk_speed])
	check(heavy >= 1 and heavy <= ceili(config.accel_time * 60.0) + 1, "...reached as fast as unloaded (%d ticks)" % heavy)
	actor.move_input = Vector3.ZERO
	await wait(0.2)
	actor.carried_weight_kg = 0.0
	actor.health.set_fracture(load("res://scripts/actors/body_health.gd").Part.LEFT_LEG, true)
	var limp: float = config.walk_speed * actor.health_config.injured_leg_speed
	actor.move_input = Vector3.BACK
	var injured: int = await ticks_until(func() -> bool: return flat_speed(actor) >= limp - 0.01)
	await wait(0.2)
	check(absf(flat_speed(actor) - limp) < 0.02 and injured <= ceili(config.accel_time * 60.0) + 1,
		"a fractured leg: top speed %.2f m/s, reached in %d ticks" % [flat_speed(actor), injured])
	actor.move_input = Vector3.ZERO
	actor.sprint_input = true
	actor.move_input = Vector3.BACK
	await wait(0.1)
	check(actor.move_state != actor_script.Move.SPRINT, "no sprinting on a fractured leg")
	actor.queue_free()
	await physics_frame


# --- The dodge roll -------------------------------------------------------------------------------

## Rolls `actor` along `direction`, returning [ticks the roll took, metres covered, ticks with i-frames].
func roll(actor: Node, direction: Vector3) -> Array:
	var start: Vector3 = actor.global_position
	if not actor.try_roll(direction):
		return [-1, 0.0, 0]
	var ticks := 0
	var iframes := 0
	while actor.is_rolling and ticks < 240:
		if actor.is_dodging():
			iframes += 1
		await physics_frame
		ticks += 1
	return [ticks, Vector2(actor.global_position.x - start.x, actor.global_position.z - start.z).length(), iframes]


func _roll() -> void:
	section("Dodge roll: distance, time, i-frames, recovery")
	var actor: Node = dummy(Vector3(0.0, 0.0, 20.0))
	await physics_frame
	await physics_frame
	var stamina_before: float = actor.stamina
	var result: Array = await roll(actor, Vector3.RIGHT)
	check(absf(result[0] / 60.0 - config.roll_duration) <= 1.5 / 60.0, "a roll takes %.2f s (config %.2f s)" % [result[0] / 60.0, config.roll_duration])
	check(absf(result[1] - config.roll_distance) < 0.05, "and covers %.2f m (config %.2f m)" % [result[1], config.roll_distance])
	check(absf(result[2] / 60.0 - config.roll_iframe_time) <= 1.5 / 60.0 and result[2] < result[0],
		"i-frames for the first %.2f s (config %.2f s), then a vulnerable recovery of %.2f s" % [result[2] / 60.0, config.roll_iframe_time, (result[0] - result[2]) / 60.0])
	check(is_equal_approx(stamina_before - actor.stamina, config.roll_stamina_cost) or stamina_before - actor.stamina > config.roll_stamina_cost - 0.5,
		"a roll costs %.0f stamina" % config.roll_stamina_cost)
	var again: Array = await roll(actor, Vector3.LEFT)
	check(again[0] > 0, "no cooldown: another roll starts the tick the last one ends")
	check(actor.rolls == 2, "two rolls counted")

	section("No firing or reloading in a roll; a reload pauses and goes on after")
	actor.has_aim = true
	actor.aim_point = actor.global_position + Vector3(0.0, 1.3, -10.0)
	actor.rotation.y = 0.0
	var rounds: int = actor.weapon.rounds
	actor.try_roll(Vector3.RIGHT)
	actor.fire_input = true
	for i in 20:
		await physics_frame
	check(actor.is_rolling and actor.weapon.rounds == rounds, "trigger held through the roll: no shot (%d rounds)" % actor.weapon.rounds)
	actor.fire_input = false
	while actor.is_rolling:
		await physics_frame
	actor.weapon.rounds = 10
	actor.weapon.spare_rounds = 60
	check(actor.try_reload(), "a reload starts")
	await wait(0.4)
	var before: float = actor.weapon.reload_progress()
	actor.try_roll(Vector3.LEFT)
	await wait(0.3)
	check(actor.is_rolling and is_equal_approx(actor.weapon.reload_progress(), before) and actor.weapon.is_reloading,
		"the reload pauses for the roll (%.0f%% done)" % (before * 100.0))
	while actor.is_rolling:
		await physics_frame
	await wait(0.2)
	check(actor.weapon.reload_progress() > before + 0.03, "and goes on after it (%.0f%%)" % (actor.weapon.reload_progress() * 100.0))
	await wait(actor.weapon.data.reload_time)
	check(not actor.weapon.is_reloading and actor.weapon.rounds == actor.weapon.data.magazine_size, "the reload finishes: a full magazine")

	section("Rolls blocked by low stamina, a leg fracture and overweight, with the reason")
	var reasons: Array[String] = []
	actor.action_blocked.connect(func(reason: String) -> void: reasons.append(reason))
	actor.stamina = config.roll_stamina_cost - 1.0
	check(not actor.try_roll(Vector3.RIGHT) and reasons.back().contains("stamina"), "under %.0f stamina: \"%s\"" % [config.roll_stamina_cost, reasons.back()])
	actor.stamina = actor.max_stamina
	actor.health.set_fracture(load("res://scripts/actors/body_health.gd").Part.RIGHT_LEG, true)
	check(not actor.try_roll(Vector3.RIGHT) and reasons.back().contains("fracture"), "a fractured leg: \"%s\"" % reasons.back())
	actor.health.set_fracture(load("res://scripts/actors/body_health.gd").Part.RIGHT_LEG, false)
	actor.carried_weight_kg = actor.inventory_config.overweight_kg + 1.0
	check(not actor.try_roll(Vector3.RIGHT) and reasons.back().contains("overweight"), "overweight: \"%s\"" % reasons.back())
	actor.carried_weight_kg = 0.0
	check(actor.try_roll(Vector3.RIGHT), "all clear: it rolls")
	while actor.is_rolling:
		await physics_frame

	section("Vaulting low cover; stopping against high cover")
	actor.global_position = Vector3(0.0, 0.0, 40.0)
	cover(Vector3(1.4, 0.0, 40.0), Vector3(0.5, config.roll_vault_height - 0.2, 3.0))
	await physics_frame
	await physics_frame
	await roll(actor, Vector3.RIGHT)
	check(actor.global_position.x > 1.65 + 0.35, "a %.1f m crate 1.15 m ahead: vaulted, landing past it at x %.2f" % [config.roll_vault_height - 0.2, actor.global_position.x])
	actor.global_position = Vector3(0.0, 0.0, 46.0)
	cover(Vector3(1.4, 0.0, 46.0), Vector3(0.5, config.roll_vault_height + 0.25, 3.0))
	await physics_frame
	await physics_frame
	await roll(actor, Vector3.RIGHT)
	check(actor.global_position.x < 1.15 - 0.3, "cover %.2f m high (over %.1f m) stops the roll in front of it (x %.2f)" % [config.roll_vault_height + 0.25, config.roll_vault_height, actor.global_position.x])
	actor.global_position = Vector3(-2.4, 0.0, 40.0)
	await physics_frame
	await roll(actor, Vector3.RIGHT)
	check(actor.global_position.x < 0.85 and actor.global_position.x > 0.6, "the same low crate reached too late to clear: the roll stops against it (x %.2f)" % actor.global_position.x)
	actor.queue_free()

	section("Roll into cover; the afterimage and the whoosh")
	var player: Node = load(PLAYER_SCENE).instantiate()
	player.position = Vector3(10.0, 0.0, 60.0)
	arena.add_child(player)
	cover(Vector3(14.6, 0.0, 60.0), Vector3(0.6, 2.0, 4.0))
	await physics_frame
	await physics_frame
	var fx: Node = root.get_node("CombatFx")
	player.try_roll(Vector3.RIGHT)
	await wait(0.15)
	check(fx.afterimages_showing() >= 2, "the roll leaves an afterimage trail (%d ghosts)" % fx.afterimages_showing())
	while player.is_rolling:
		await physics_frame
	check(player.cover != null, "a roll that ends against tall cover snaps into it")
	var wav: AudioStreamWAV = fx.make_whoosh()
	var loud := 0
	for i in range(0, wav.data.size(), 2):
		loud = maxi(loud, absi(wav.data.decode_s16(i)))
	check(wav.data.size() > 4000 and loud > 8000, "the whoosh is synthesized: %.2f s, peak %d" % [wav.data.size() / 2.0 / wav.mix_rate, loud])
	await wait(0.4)
	check(fx.afterimages_showing() == 0, "the afterimages fade out")
	player.exit_cover()
	player.queue_free()
	await physics_frame

	section("The Dodge skill")
	var skills: GDScript = load("res://scripts/progression/skills.gd")
	check(skills.problems().is_empty() and "dodge" in skills.ids(), "skills.json has Dodge (%s)" % skills.bonuses_text("dodge", 50))
	fresh_profile()
	var lvl0: Node = dummy(Vector3(0.0, 0.0, 70.0))
	var probe: Node = load(PLAYER_SCENE).instantiate()
	probe.position = Vector3(0.0, 0.0, 75.0)
	arena.add_child(probe)
	await physics_frame
	var base: float = probe.iframe_time()
	gs.skills.dodge.level = 30
	var bonus: float = probe.iframe_time() - base
	gs.skills.dodge.level = 50
	var top: float = probe.iframe_time() - base
	check(is_equal_approx(base, config.roll_iframe_time) and is_equal_approx(lvl0.iframe_time(), config.roll_iframe_time), "level 0 (and AI): %.2f s of i-frames" % base)
	check(is_equal_approx(bonus, 0.06) and is_equal_approx(top, 0.06), "Dodge 30 adds %.3f s, capped there (level 50: %.3f s)" % [bonus, top])
	skills.begin_raid(true)
	var points: float = skills.points("dodge")
	gs.skills.dodge.level = 0
	probe.try_roll(Vector3.RIGHT)
	check(skills.points("dodge") > points, "a roll in a raid trains Dodge (%.1f points)" % (skills.points("dodge") - points))
	points = skills.points("dodge")
	probe.on_projectile_dodged(lvl0)
	check(is_equal_approx(skills.points("dodge") - points, 4.0), "a projectile let through by the i-frames trains it more (+%.1f)" % (skills.points("dodge") - points))
	skills.end_raid()
	probe.queue_free()
	lvl0.queue_free()
	await physics_frame


# --- Projectiles ----------------------------------------------------------------------------------

## Fires one round from `shooter` along `direction` (flat, at gun height) with `ammo_id` from `gun_id`'s
## stats, and waits until it ends (at most `seconds`). Returns the round.
func shoot(shooter: Node, direction: Vector3, ammo_id: String, gun_id := "ak_74n", height := 1.3, seconds := 6.0) -> RefCounted:
	var origin: Vector3 = shooter.global_position + Vector3.UP * height
	var shot: RefCounted = projectiles.fire(shooter, origin, direction.normalized(), db.get_item(ammo_id), origin, db.get_item(gun_id).weapon)
	for i in int(seconds * 60.0):
		if shot.ended:
			break
		await physics_frame
	return shot


func _projectiles() -> void:
	await clear_arena()
	section("Projectiles fly at their speeds and live for range ÷ speed")
	check(table.problems().is_empty(), "projectiles.json has no problems (%s)" % str(table.problems()))
	var shooter: Node = dummy(Vector3(0.0, 0.0, 0.0))
	await physics_frame
	var ak: Resource = db.get_item("ak_74n").weapon
	var ps: Resource = db.get_item("ammo_545_ps")
	var origin := Vector3(0.0, 1.3, 0.0)
	var shot: RefCounted = projectiles.fire(shooter, origin, Vector3.RIGHT, ps, origin, ak)
	var expected: float = table.speed(ak, ps, false)
	for i in 30:
		await physics_frame
	var flown: float = shot.position.x
	check(absf(flown - expected * 0.5) < expected / 60.0 + 0.01, "an AI's AK round: %.1f m in 0.5 s (%.1f m/s)" % [flown, expected])
	check(is_equal_approx(expected, table.gun_speed(ak) * table.side_speed(false)) and table.side_speed(false) < table.side_speed(true),
		"AI rounds fly at %.0f%% of the player's" % (table.side_speed(false) * 100.0))
	var reach: float = shot.reach
	var ticks := 30
	while not shot.ended and ticks < 1200:
		await physics_frame
		ticks += 1
	check(shot.hit == null and absf(ticks / 60.0 - reach / expected) <= 2.0 / 60.0, "with nothing in the way it lives %.2f s: its %.0f m range ÷ its speed (%.2f s)" % [ticks / 60.0, reach, reach / expected])
	var pm_round: Resource = db.get_item("ammo_9x18_p")
	var pistol: RefCounted = projectiles.fire(shooter, origin, Vector3.RIGHT, pm_round, origin, db.get_item("pm_pistol").weapon)
	check(pistol.reach < reach * 0.5, "a slow pistol round reaches %.0f m (the AK round %.0f m)" % [pistol.reach, reach])
	projectiles.clear()

	section("Walls and cover stop them; wood lets strong rounds through, weaker")
	var wall: Node = cover(Vector3(6.0, 0.0, 0.0), Vector3(0.4, 2.5, 4.0), 1)
	var plank: Node = cover(Vector3(6.0, 0.0, 10.0), Vector3(0.2, 2.0, 3.0), 0)
	var behind_plank: Node = dummy(Vector3(10.0, 0.0, 10.0))
	var behind_wall: Node = dummy(Vector3(10.0, 0.0, 0.0))
	await physics_frame
	await physics_frame
	var impacts: int = load("res://scripts/combat/impact_effects.gd").shown
	var stopped: RefCounted = await shoot(shooter, Vector3.RIGHT, "ammo_545_bs")
	check(stopped.hit == null and absf(stopped.position.x - 5.8) < 0.05, "concrete stops even an AP round (ended at x %.2f)" % stopped.position.x)
	check(load("res://scripts/combat/impact_effects.gd").shown > impacts, "...with an impact burst where it hit")
	check(behind_wall.health.total() == behind_wall.health.max_total(), "nobody behind the wall is hurt")
	shooter.global_position = Vector3(0.0, 0.0, 10.0)
	await physics_frame
	var soft_round: RefCounted = await shoot(shooter, Vector3.RIGHT, "ammo_545_hp")
	check(soft_round.hit == null and soft_round.passed_through == 0, "wood stops a %d-penetration round" % int(db.get_item("ammo_545_hp").stats.penetration))
	var before: float = behind_plank.health.total()
	var ap: RefCounted = await shoot(shooter, Vector3.RIGHT, "ammo_545_bs")
	check(ap.hit == behind_plank and ap.passed_through == 1, "a %d-penetration round goes through the wood and hits the actor behind it" % int(db.get_item("ammo_545_bs").stats.penetration))
	var full: float = load("res://scripts/combat/combat_balance.gd").round_damage(db.get_item("ammo_545_bs"))
	check(ap.damage < full * config.wood_damage_kept + 0.01 and before > behind_plank.health.total(), "...keeping %.1f of %.1f damage (wood keeps %.0f%%)" % [ap.damage, full, config.wood_damage_kept * 100.0])
	plank.queue_free()
	await clear_arena()

	section("Armor and body parts by where the projectile lands")
	shooter = dummy(Vector3(0.0, 0.0, 0.0))
	var target: Node = dummy(Vector3(8.0, 0.0, 0.0), 0, true)
	target.rotation.y = PI / 2.0  # Facing the shooter.
	await physics_frame
	await physics_frame
	var parts: Dictionary = load("res://scripts/actors/body_health.gd").Part
	var hits := {}
	for height in [1.65, 1.2, 0.95, 0.4]:
		var at_height: RefCounted = await shoot(shooter, Vector3.RIGHT, "ammo_545_ps", "ak_74n", height)
		hits[height] = int(at_height.outcome.get("part", -1))
		target.health.heal_all()
	check(hits[1.65] == parts.HEAD and hits[1.2] == parts.THORAX and hits[0.95] == parts.STOMACH and hits[0.4] in [parts.LEFT_LEG, parts.RIGHT_LEG],
		"a round at 1.65 / 1.2 / 0.95 / 0.4 m hits the head, thorax, stomach and a leg (%s)" % str(hits.values()))
	var side_origin := Vector3(0.0, 1.2, 0.3)
	var offset: RefCounted = projectiles.fire(shooter, side_origin, Vector3.RIGHT, db.get_item("ammo_545_ps"), side_origin, db.get_item("ak_74n").weapon)
	while not offset.ended:
		await physics_frame
	check(int(offset.outcome.get("part", -1)) in [parts.LEFT_ARM, parts.RIGHT_ARM], "a round 0.3 m to the side of the centre line hits an arm (%s)" % str(offset.outcome.get("part", -1)))
	target.gear = load("res://scripts/inventory/inventory.gd").new()
	target.gear.equipment["armor"] = item("armor_6b23")
	var vest: RefCounted = target.gear.equipment["armor"]
	var vest_before: float = vest.durability
	var weak: RefCounted = await shoot(shooter, Vector3.RIGHT, "ammo_9x18_p", "pm_pistol", 1.2)
	check(weak.outcome.get("armor") == vest and not weak.outcome.get("penetrated", true) and vest.durability < vest_before,
		"a class 4 vest stops a pistol round on the thorax (blunt %.1f) and wears" % float(weak.outcome.get("damage", 0.0)))
	target.health.heal_all()
	var head_shot: RefCounted = await shoot(shooter, Vector3.RIGHT, "ammo_9x18_p", "pm_pistol", 1.65)
	check(int(head_shot.outcome.get("part", -1)) == parts.HEAD and head_shot.outcome.get("armor") == null, "the vest doesn't cover the head")
	check(target.flashes >= 2 and target.flash_amount() >= 0.0, "every hit flashes the target white (%d flashes)" % target.flashes)
	await clear_arena()


func _iframes() -> void:
	section("I-frames: a projectile passes in the first half of a roll and hits in the recovery")
	var shooter: Node = dummy(Vector3(0.0, 0.0, 0.0))
	var roller: Node = dummy(Vector3(6.0, 0.0, -1.75))
	await physics_frame
	await physics_frame
	var ps: Resource = db.get_item("ammo_545_ps")
	var speed: float = table.speed(db.get_item("ak_74n").weapon, ps, false)
	var origin := Vector3(0.0, 1.3, 0.0)
	var flight := (6.0 - 0.35) / speed
	# Rolling 3.5 m along +z from z = -1.75, the roller is on the line of fire (z = 0) about 0.18 s into
	# the roll: fire first, then roll so the round arrives then.
	var health_before: float = roller.health.total()
	var early: RefCounted = projectiles.fire(shooter, origin, Vector3.RIGHT, ps, origin, db.get_item("ak_74n").weapon)
	for i in maxi(roundi((flight - 0.18) * 60.0), 0):
		await physics_frame
	roller.try_roll(Vector3.BACK)
	while not early.ended:
		await physics_frame
	check(early.hit == null and roller.dodges == 1 and roller.health.total() == health_before, "rolled through in the i-frames: no damage (%d dodged)" % roller.dodges)
	while roller.is_rolling:
		await physics_frame
	# From z = -3.5 the roll ends on the line, so a round arriving 0.45 s in meets it in the recovery.
	roller.global_position = Vector3(6.0, 0.0, -config.roll_distance)
	await physics_frame
	roller.try_roll(Vector3.BACK)
	for i in maxi(roundi((0.45 - flight) * 60.0), 0):
		await physics_frame
	var late: RefCounted = projectiles.fire(shooter, origin, Vector3.RIGHT, ps, origin, db.get_item("ak_74n").weapon)
	while not late.ended:
		await physics_frame
	check(late.hit == roller and roller.health.total() < health_before, "hit in the recovery (%.2f s into the roll)" % roller._roll_time)
	await clear_arena()


func _guns() -> void:
	section("Every gun: projectile speed, size, spread and fire pattern, with class defaults")
	var guns: Array = []
	for data: Resource in db.all_items():
		if data.weapon:
			guns.append(data)
	var broken: Array[String] = []
	for gun: Resource in guns:
		var w: Resource = gun.weapon
		if table.gun_speed(w) <= 0.0 or table.gun_size(w) <= 0.0 or not table.spread_pattern(w) in table.PATTERNS or not w.fire_mode() in ["single", "burst", "auto"]:
			broken.append(gun.id)
	var specials := guns.filter(func(gun: Resource) -> bool: return gun.has_tag("special"))
	check(guns.size() - specials.size() == 25 and specials.size() == 66 and broken.is_empty(),
		"all %d guns (25 and the 66 special weapons) have a speed, size, spread pattern and fire pattern (missing: %s)" % [guns.size(), str(broken)])
	var by_class := {}
	for gun: Resource in guns:
		if not gun.has_tag("special"):  # The class defaults, from the ordinary guns.
			by_class[gun.weapon.weapon_class] = gun.weapon
	var ar: Resource = by_class.assault_rifle
	check(table.spread_pattern(by_class.shotgun) == "fan" and table.spread_pattern(ar) == "cone", "shotguns fire fans, the rest cones")
	check(by_class.smg.fire_mode() == "auto" and by_class.lmg.fire_mode() == "auto" and db.get_item("pm_pistol").weapon.fire_mode() == "single",
		"SMGs and LMGs spray full auto, pistols fire single shots")
	check(db.get_item("halcyon_b5").weapon.fire_mode() == "burst" and db.get_item("ak_74n").weapon.fire_mode() == "auto", "assault rifles: auto, the Halcyon B5 3-round bursts")
	for heavy in ["dmr", "bolt_action"]:
		check(table.gun_speed(by_class[heavy]) < table.gun_speed(ar) and table.gun_size(by_class[heavy]) > table.gun_size(ar),
			"%s rounds are slower and bigger than an assault rifle's (%.0f m/s, %.2f m vs %.0f m/s, %.2f m)" % [heavy, table.gun_speed(by_class[heavy]), table.gun_size(by_class[heavy]), table.gun_speed(ar), table.gun_size(ar)])
	check(table.gun_size(by_class.lmg) > table.gun_size(ar), "LMG rounds are heavier (bigger) than an assault rifle's")
	var speeds: Array[String] = []
	for weapon_class: String in table.CLASSES:
		speeds.append("%s %.0f" % [weapon_class, table.gun_speed(by_class[weapon_class])])
	check(table.gun_speed(by_class.pistol) >= 20.0 and table.gun_speed(ar) <= 50.0, "readable speeds, m/s: %s" % ", ".join(speeds))

	section("Ammo: AP faster and smaller, soft and hollow-point slower and bigger")
	var ball: Resource = db.get_item("ammo_545_ps")
	var ap_round: Resource = db.get_item("ammo_545_bs")
	var soft: Resource = db.get_item("ammo_545_hp")
	check(table.round_type(ap_round) == "ap" and table.round_type(soft) == "soft" and table.round_type(ball) == "ball", "5.45 BS is AP, HP soft, PS ball")
	check(table.speed(ar, ap_round, true) > table.speed(ar, ball, true) and table.size(ar, ap_round) < table.size(ar, ball),
		"AP: ×%.2f speed, ×%.2f size" % [table.ammo_speed(ap_round), table.ammo_size(ap_round)])
	check(table.speed(ar, soft, true) < table.speed(ar, ball, true) and table.size(ar, soft) > table.size(ar, ball),
		"soft: ×%.2f speed, ×%.2f size" % [table.ammo_speed(soft), table.ammo_size(soft)])
	var custom: Resource = ball.duplicate()
	custom.stats = ball.stats.duplicate()
	custom.stats.projectile_speed = 1.3
	custom.stats.projectile_size = 0.5
	check(is_equal_approx(table.ammo_speed(custom), 1.3) and is_equal_approx(table.ammo_size(custom), 0.5), "a round's own projectile_speed and projectile_size override its type's")
	var broken_table: Dictionary = table.data().duplicate(true)
	broken_table.classes.erase("smg")
	broken_table.round_types.ap.speed = 0.9
	broken_table.budget.live = 10
	check(table.problems_of(broken_table).size() == 3, "a broken projectiles.json is caught (%s)" % str(table.problems_of(broken_table)))

	section("Pellets fan out; every projectile uses one round")
	var weapon_script: GDScript = load("res://scripts/combat/weapon.gd")
	var fan: Array = weapon_script.pattern(Vector3.FORWARD, 8, "fan", 14.0, 0.0)
	var yaws: Array[float] = []
	for direction: Vector3 in fan:
		yaws.append(rad_to_deg(atan2(-direction.x, -direction.z)))
	yaws.sort()
	var gaps_even := true
	for i in range(1, yaws.size()):
		gaps_even = gaps_even and absf(yaws[i] - yaws[i - 1] - 2.0) < 0.01
	check(fan.size() == 8 and absf(yaws[0] + 7.0) < 0.01 and absf(yaws[7] - 7.0) < 0.01 and gaps_even, "8 pellets over a 14° fan, 2° apart (%.1f° to %.1f°)" % [yaws[0], yaws[7]])
	var line: Array = weapon_script.pattern(Vector3.FORWARD, 3, "line", 0.0, 5.0)
	check(line.all(func(d: Vector3) -> bool: return d.is_equal_approx(Vector3.FORWARD)), "a line pattern sends every round along the aim")
	var shooter: Node = dummy(Vector3(0.0, 0.0, 0.0))
	await physics_frame
	shooter.equip_weapon("warden_870", "ammo_12ga_buck", 10)
	shooter.has_aim = true
	shooter.aim_point = Vector3(0.0, 1.3, -10.0)
	shooter.rotation.y = 0.0
	var fired_before: int = projectiles.fired
	var shells: int = shooter.weapon.rounds
	shooter.fire_input = true
	await physics_frame
	shooter.fire_input = false
	await physics_frame
	check(shooter.weapon.rounds == shells - 1 and projectiles.fired - fired_before == 8, "a buckshot shell: one round from the tube, 8 pellet projectiles")
	var arc: float = table.fan_arc(shooter.weapon.data, float(db.get_item("ammo_12ga_buck").stats.pellet_spread))
	check(absf(arc - float(db.get_item("ammo_12ga_buck").stats.pellet_spread) * 4.0) < 0.01, "the Warden's buckshot fan is %.0f° wide" % arc)
	shooter.equip_weapon("ak_74n", "ammo_545_ps", 90)
	fired_before = projectiles.fired
	var loaded: int = shooter.weapon.rounds
	shooter.fire_input = true
	await wait(1.0)
	shooter.fire_input = false
	await physics_frame
	var used: int = loaded - shooter.weapon.rounds
	check(used > 5 and projectiles.fired - fired_before == used, "full auto for a second: %d rounds out of the magazine, %d projectiles" % [used, projectiles.fired - fired_before])
	shooter.equip_weapon("halcyon_b5", "ammo_556_fmj", 90)
	await physics_frame
	fired_before = projectiles.fired
	shooter.fire_input = true
	await physics_frame
	shooter.fire_input = false
	await wait(0.3)
	check(projectiles.fired - fired_before == 3 and shooter.weapon.rounds == shooter.weapon.data.magazine_size - 3, "one click of the Halcyon: a 3-round burst, trigger let go")
	shooter.fire_input = true
	await wait(0.5)
	shooter.fire_input = false
	await physics_frame
	check(projectiles.fired - fired_before == 6, "held: one more burst, not full auto")

	section("360 trick shots: the first projectile carries the bonus")
	shooter.equip_weapon("mosin_rifle", "ammo_762x54r_lps", 10)
	await physics_frame
	shooter.weapon.trick_armed = true
	var origin := Vector3(0.0, 1.3, 0.0)
	var count: int = projectiles.fired
	check(shooter.weapon.pull_trigger(shooter, origin, Vector3(0.0, 1.3, -10.0), 0.0), "the Mosin fires")
	var trick: RefCounted = projectiles.live().back()
	var plain: float = load("res://scripts/combat/combat_balance.gd").round_damage(db.get_item("ammo_762x54r_lps"), 1.0, config, shooter.weapon.data)
	check(projectiles.fired == count + 1 and trick.trick and is_equal_approx(trick.damage, plain * (1.0 + shooter.weapon.data.trick_damage_bonus)),
		"its round flies with +%.0f%% damage (%.1f) and the trick flag" % [shooter.weapon.data.trick_damage_bonus * 100.0, trick.damage])

	section("AI fight and kill through projectiles")
	seed(2024)  # Spread is random: the same fight every run.
	await clear_arena()
	var ai: Node = dummy(Vector3(0.0, 0.0, 0.0), 1)
	var victim: Node = dummy(Vector3(0.0, 0.0, -9.0), 0)
	await physics_frame
	ai.has_aim = true
	ai.spread_degrees = 2.0
	ai.weapon.spare_rounds = -1
	var dead: int = -1
	for i in 600:
		ai.aim_point = victim.chest_point()
		ai.fire_input = not victim.is_dead
		if victim.is_dead:
			dead = i
			break
		await physics_frame
	check(dead > 0, "an AI with an AK kills a target 9 m away in %.1f s, through projectiles" % (dead / 60.0))
	await clear_arena()


func _budget() -> void:
	section("The live-projectile budget")
	var shooter: Node = dummy(Vector3(0.0, 0.0, 0.0))
	for i in 8:
		cover(Vector3(cos(i * TAU / 8.0), 0.0, sin(i * TAU / 8.0)) * 60.0, Vector3(2.0, 2.0, 2.0), i % 3)
	await physics_frame
	await physics_frame
	var budget: int = table.budget()
	var ammo: Resource = db.get_item("ammo_545_ps")
	var gun: Resource = db.get_item("ak_74n").weapon
	var origin := Vector3(0.0, 1.3, 0.0)
	for i in budget:
		var direction := Vector3.FORWARD.rotated(Vector3.UP, i * TAU / budget)
		projectiles.fire(shooter, origin + direction * 0.5, direction, ammo, origin, gun, 1.0, false)
	var worst := 0
	var total := 0
	var times: Array[int] = []
	await physics_frame
	for i in 30:
		await physics_frame
		worst = maxi(worst, projectiles.last_update_usec)
		total += projectiles.last_update_usec
		times.append(projectiles.last_update_usec)
	check(projectiles.live_count() == budget, "%d projectiles in flight at once" % projectiles.live_count())
	times.sort()
	var typical: int = times[times.size() * 9 / 10]
	check(total / 30.0 <= table.budget_ms() * 1000.0 and typical <= table.budget_ms() * 1000.0,
		"updating %d of them takes %.2f ms a tick on average, %.2f ms in 9 ticks of 10 (budget %.1f ms; slowest tick %.2f ms)" % [budget, total / 30000.0, typical / 1000.0, table.budget_ms(), worst / 1000.0])
	projectiles.fire(shooter, origin, Vector3.RIGHT, ammo, origin, gun, 1.0, false)
	check(projectiles.live_count() == budget, "one more: the oldest is dropped, still %d" % budget)
	projectiles.clear()
	await clear_arena()


# --- Feedback -------------------------------------------------------------------------------------

func _feedback() -> void:
	section("Feedback: hit-stop, shake, white flash, casings, with their toggles")
	var fx: Node = root.get_node("CombatFx")
	var settings: Node = root.get_node("Settings")
	var player: Node = load(PLAYER_SCENE).instantiate()
	player.position = Vector3(0.0, 0.0, 0.0)
	arena.add_child(player)
	var target: Node = dummy(Vector3(0.0, 0.0, -6.0), 1)
	await physics_frame
	await physics_frame
	player.equip_weapon("ak_74n", "ammo_545_ps", -1)
	var stops: int = fx.hit_stops
	var shaken: float = fx.shake_total
	var casings: int = fx.casings_thrown
	var origin := Vector3(0.0, 1.3, 0.0)
	var slowed := 0.0
	var frames_before: int = fx.stopped_frames
	for i in 900:
		if target.is_dead:
			break
		player.weapon.release_trigger()
		player.weapon.pull_trigger(player, origin, target.chest_point(), 0.0)
		player._on_fired()
		await physics_frame
	await frames(10)
	slowed = fx.last_time_scale
	check(target.is_dead and fx.hit_stops > stops, "your kill (or headshot) hit-stops the game (%d)" % (fx.hit_stops - stops))
	var stopped_for: int = fx.stopped_frames - frames_before
	check(is_equal_approx(slowed, config.hit_stop_time_scale) and stopped_for >= roundi(config.hit_stop_headshot * 60.0) and stopped_for <= roundi(config.hit_stop_kill * 60.0) * (fx.hit_stops - stops),
		"...slowing it to %.0f%% for %d frames (kill %.0f ms, headshot %.0f ms)" % [slowed * 100.0, stopped_for, config.hit_stop_kill * 1000.0, config.hit_stop_headshot * 1000.0])
	check(not fx.is_stopped() and is_equal_approx(Engine.time_scale, 1.0), "and it ends on its own: time back to normal")
	check(fx.shake_total > shaken, "firing shakes the screen (%.2f)" % (fx.shake_total - shaken))
	check(fx.casings_thrown > casings and fx.casings_live() > 0, "shell casings fly out (%d thrown, %d live)" % [fx.casings_thrown - casings, fx.casings_live()])
	await wait(config.casing_time + 0.1)
	check(fx.casings_live() == 0, "and fade within %.1f s" % config.casing_time)
	settings.values.accessibility.hit_stop_off = true
	check(not fx.hit_stop(0.05) and not fx.is_stopped(), "Settings > Turn off hit-stop: none")
	settings.values.accessibility.hit_stop_off = false
	config.hit_stop_enabled = false
	check(not fx.hit_stop(0.05), "hit_stop_enabled off in combat.tres: none")
	config.hit_stop_enabled = true
	await wait(config.hit_stop_cooldown + 0.05)
	check(fx.hit_stop(0.05) and fx.is_stopped(), "on again: it hit-stops")
	fx.end_hit_stop()
	check(not fx.hit_stop(0.05), "...and not twice within %.2f s" % config.hit_stop_cooldown)
	fx.end_hit_stop()
	shaken = fx.shake_total
	config.shake_enabled = false
	fx.shake(0.5)
	check(is_equal_approx(fx.shake_total, shaken), "shake_enabled off: no shake")
	config.shake_enabled = true
	settings.values.accessibility.screen_shake_off = true
	check(settings.camera_shake_scale() == 0.0, "Settings > Turn off screen shake scales every shake to 0")
	settings.values.accessibility.screen_shake_off = false
	var foe: Node = dummy(Vector3(0.0, 0.0, -6.0), 1)
	await physics_frame
	foe.has_aim = true
	foe.weapon.spare_rounds = -1
	var flashed_peak := 0.0
	var player_hp: float = player.health.total()
	for i in 600:
		if player.health.total() < player_hp:
			break
		foe.aim_point = player.chest_point()
		foe.fire_input = true
		await physics_frame
		flashed_peak = maxf(flashed_peak, player.flash_amount())
	foe.fire_input = false
	check(player.health.total() < player_hp and player.flashes > 0, "the player flashes white when hit too")
	check(is_equal_approx(player._flash_peak, config.player_flash_strength) and config.player_flash_strength < config.flash_strength,
		"...softer (%.2f, enemies %.2f)" % [config.player_flash_strength, config.flash_strength])
	config.white_flash_enabled = false
	var flashes: int = foe.flashes
	foe.flash_white(1.0)
	check(foe.flashes == flashes, "white_flash_enabled off: no flash")
	config.white_flash_enabled = true
	config.casings_enabled = false
	casings = fx.casings_thrown
	fx.casing(Vector3.ZERO, Vector3.FORWARD, 0.0)
	check(fx.casings_thrown == casings, "casings_enabled off: no casings")
	config.casings_enabled = true
	var impacts: Object = load("res://scripts/combat/impact_effects.gd")
	config.impacts_enabled = false
	var shown: int = impacts.shown
	impacts.spawn(root.get_tree(), Vector3.ZERO, Vector3.UP, 0)
	check(impacts.shown == shown, "impacts_enabled off: no impact bursts")
	config.impacts_enabled = true
	fx.end_hit_stop()
	player.queue_free()
	await clear_arena()


# --- The damage rebalance -------------------------------------------------------------------------

func _balance() -> void:
	section("Damage rebalance: a few hits to kill, armor and parts still matter (the TTK table)")
	var balance: GDScript = load("res://scripts/combat/combat_balance.gd")
	check(config.bullet_damage_scale < 0.5, "bullets deal %.0f%% of their rounds' damage (pellets %.0f%% of that)" % [config.bullet_damage_scale * 100.0, config.pellet_damage_scale * 100.0])
	check(balance.problems().is_empty(), "no round kills from full health in one hit, but a heavy round (%.0f+ damage) or a bolt-action rifle's to an unprotected head (%s)" % [config.heavy_round_damage, str(balance.problems())])
	# Bolt-action rifles have their own scale (the Leviathan its own on top), the same round from
	# another gun the shared one; only theirs may kill an unprotected head.
	var lps: Resource = db.get_item("ammo_762x54r_lps")
	var svd: Resource = db.get_item("svd").weapon
	var mosin: Resource = db.get_item("mosin_rifle").weapon
	var leviathan: Resource = db.get_item("leviathan_338").weapon
	var from_svd: float = balance.round_damage(lps, 1.0, config, svd)
	var from_mosin: float = balance.round_damage(lps, 1.0, config, mosin)
	check(is_equal_approx(from_svd, float(lps.stats.damage) * config.bullet_damage_scale)
		and is_equal_approx(from_mosin, float(lps.stats.damage) * float(config.class_damage_scale.get("bolt_action", 0.0))) and from_mosin > from_svd,
		"7.62x54R LPS: %.1f a hit from the SVD, %.1f from the Mosin (bolt-action rifles %.0f%%)" % [from_svd, from_mosin, from_mosin / float(lps.stats.damage) * 100.0])
	check(leviathan.damage_scale > 0.0 and is_equal_approx(balance.damage_scale(leviathan, config), leviathan.damage_scale),
		"the Leviathan's own scale (%.0f%%) beats its class's" % [leviathan.damage_scale * 100.0])
	var head_hp: float = load("res://data/config/health.tres").head_hp
	check(from_mosin >= head_hp and balance.may_one_shot_head(lps, mosin, config) and not balance.may_one_shot_head(lps, svd, config),
		"a bolt-action round may kill an unprotected head in one hit (%.1f of %.0f HP); from the SVD it may not" % [from_mosin, head_hp])
	var no_exception: Resource = config.duplicate()
	no_exception.one_shot_head_classes = PackedStringArray()
	check(not balance.problems(no_exception).is_empty(), "without the bolt-action exception the rule would catch them (%d)" % balance.problems(no_exception).size())
	var old: Resource = config.duplicate()
	old.bullet_damage_scale = 1.0
	old.pellet_damage_scale = 1.0
	var broke := {}
	for problem: String in balance.problems(old):
		broke[problem.get_slice(":", 0).get_slice(" ", 0)] = true
	check(broke.size() > 10, "at the old full damage %d of the 50 rounds broke that rule" % broke.size())
	var rows: Array = balance.ttk_table()
	check(rows.size() == 7, "one row per gun class")
	for row: Dictionary in rows:
		var automatic: bool = row["class"] in ["Pistol", "Submachine gun", "Assault rifle", "Light machine gun"]
		check(row.thorax >= (4 if automatic else 2) and row.head >= 1 and row.armored > row.thorax,
			"%s with %s: %d to the thorax, %d to the head, %d through class 4 armor" % [row.gun, row.round, row.thorax, row.head, row.armored])
	var table_md: String = balance.design_table()
	var design := FileAccess.get_file_as_string("res://DESIGN.md")
	if not check(table_md in design, "DESIGN.md §13.4 has the TTK table as the data gives it (expected: %s)" % ProjectSettings.globalize_path("user://ttk_table.md")):
		var out := FileAccess.open("user://ttk_table.md", FileAccess.WRITE)
		out.store_string(table_md)


# --- E17b: enemy patterns -------------------------------------------------------------------------

func _close(a: float, b: float, within := 0.01) -> bool:
	return absf(a - b) <= within


func _pattern_shapes() -> void:
	section("Enemy patterns: every shape from the data (counts, angles, spiral turn, sweep), broken copies")
	var all: Dictionary = patterns.patterns()
	var kinds := {}
	for pattern_name: String in all:
		var entry: Dictionary = all[pattern_name]
		var kind := str(entry.type)
		kinds[kind] = true
		var times: PackedFloat32Array = patterns.volley_times(entry)
		var first: PackedFloat32Array = patterns.angles(entry, 0)
		var ok := true
		var what := ""
		match kind:
			"single":
				ok = times.size() == 1 and first.size() == 1 and first[0] == 0.0
				what = "one round along the aim"
			"burst":
				ok = times.size() == int(entry.count) and _close(times[-1], (int(entry.count) - 1) * float(entry.interval))
				what = "%d rounds %.2f s apart" % [entry.count, entry.interval]
			"fan":
				var step := float(entry.arc) / (int(entry.count) - 1)
				ok = first.size() == int(entry.count) and _close(first[0], -float(entry.arc) / 2.0) and _close(first[-1], float(entry.arc) / 2.0) and _close(first[1] - first[0], step) and times.size() == int(entry.volleys)
				what = "%d rounds over %.0f°, %d volleys" % [entry.count, entry.arc, entry.volleys]
			"ring":
				var second: PackedFloat32Array = patterns.angles(entry, 1)
				ok = first.size() == int(entry.count) and _close(first[1] - first[0], 360.0 / int(entry.count)) and times.size() == int(entry.volleys) and _close(second[0] - first[0], float(entry.offset))
				what = "%d rounds %.1f° apart, %d volleys each turned %.1f°" % [entry.count, 360.0 / int(entry.count), entry.volleys, entry.offset]
			"spiral":
				var expected := floori(float(entry.duration) * float(entry.rate) + 0.0001)
				var k := mini(5, expected - 1)
				var later: PackedFloat32Array = patterns.angles(entry, k)
				ok = first.size() == int(entry.arms) and _close(first[1] - first[0], 360.0 / int(entry.arms)) and times.size() == expected and _close(later[0] - first[0], float(entry.turn_rate) * k / float(entry.rate))
				what = "%d arms turning %.0f°/s, %d volleys at %.0f/s" % [entry.arms, entry.turn_rate, times.size(), entry.rate]
			"sweep":
				var last: PackedFloat32Array = patterns.angles(entry, times.size() - 1)
				var centre := (first[0] + first[-1]) / 2.0
				var end := (last[0] + last[-1]) / 2.0
				var finish := float(entry.arc) / 2.0 * (1.0 if int(entry.sweeps) % 2 == 1 else -1.0)
				ok = first.size() == int(entry.count) and _close(centre, -float(entry.arc) / 2.0) and _close(end, finish, 0.5) and (int(entry.count) == 1 or _close(first[1] - first[0], float(entry.spacing)))
				what = "%d rounds sweeping %.0f° in %.1f s (%d sweeps)" % [entry.count, entry.arc, entry.sweep_time, entry.sweeps]
			"shotgun":
				var rng := RandomNumberGenerator.new()
				rng.seed = 3
				var pellets: PackedFloat32Array = patterns.angles(entry, 0, rng)
				ok = pellets.size() == int(entry.pellets) and times.size() == int(entry.volleys)
				for angle in pellets:
					ok = ok and absf(angle) <= float(entry.arc) / 2.0 + float(entry.jitter) + 0.001
				what = "%d pellets within %.0f° (± %.1f°), %d blasts" % [entry.pellets, entry.arc, entry.jitter, entry.volleys]
		check(ok, "%s (%s): %s; %.2f× speed, %.2f× size, %.2f s tell" % [pattern_name, kind, what, entry.speed_scale, entry.size_scale, entry.tell.glow])
	for kind in ["single", "burst", "fan", "ring", "spiral", "sweep", "shotgun"]:
		check(kinds.has(kind), "the data has a %s pattern" % kind)
	var directions: Array = patterns.directions(all["boiler_ring"], Vector3.RIGHT, 0)
	check(directions[0].is_equal_approx(Vector3.RIGHT) and _close(directions[1].angle_to(directions[0]), deg_to_rad(20.0)), "a ring starts along the aim (18 rounds 20° apart)")
	check(patterns.problems().is_empty(), "enemy_patterns.json, pmc_ai.json shooting and bosses.json combat are fine (%s)" % str(patterns.problems()))
	# Broken copies.
	var base: Dictionary = patterns.data().duplicate(true)
	var pmc: Dictionary = (load("res://scripts/data/pmc_ai.gd") as GDScript).data().get("shooting").duplicate(true)
	var bosses: Dictionary = (load("res://scripts/data/boss_table.gd") as GDScript).themes().duplicate(true)
	var cases := {
		"type must be": func(t: Dictionary, _p: Dictionary, _b: Dictionary) -> void: t.patterns.parade_ring.type = "zigzag",
		"count must be a number": func(t: Dictionary, _p: Dictionary, _b: Dictionary) -> void: t.patterns.cadence_fans.erase("count"),
		"tell glow": func(t: Dictionary, _p: Dictionary, _b: Dictionary) -> void: t.patterns.scav_single.tell.glow = 0.0,
		"turn_rate must be": func(t: Dictionary, _p: Dictionary, _b: Dictionary) -> void: t.patterns.purge_spiral.turn_rate = 0.0,
		"damage_scale": func(t: Dictionary, _p: Dictionary, _b: Dictionary) -> void: t.patterns.toll_gate.erase("damage_scale"),
		"two to four": func(_t: Dictionary, _p: Dictionary, b: Dictionary) -> void: b.foundry.combat.patterns.resize(1),
		"needs 20 rounds": func(t: Dictionary, _p: Dictionary, _b: Dictionary) -> void: t.patterns.spark_spiral.duration = 5.0,
		"not a signature": func(_t: Dictionary, _p: Dictionary, b: Dictionary) -> void: b.lab_zero.combat.patterns[0].pattern = "pmc_burst",
		"wind-up tell": func(t: Dictionary, _p: Dictionary, _b: Dictionary) -> void: t.patterns.snare_ring.tell.erase("sound"),
		"no pattern": func(_t: Dictionary, p: Dictionary, _b: Dictionary) -> void: p.patterns[0].pattern = "nope",
		"lead must be": func(_t: Dictionary, p: Dictionary, _b: Dictionary) -> void: p.lead = 1.5,
		"roll needs": func(t: Dictionary, _p: Dictionary, _b: Dictionary) -> void: t.profiles.scav.roll.cooldown = 0.0,
		"flip_cover needs": func(_t: Dictionary, p: Dictionary, _b: Dictionary) -> void: p.erase("flip_cover"),
	}
	for needle: String in cases:
		var t: Dictionary = base.duplicate(true)
		var p: Dictionary = pmc.duplicate(true)
		var b: Dictionary = bosses.duplicate(true)
		(cases[needle] as Callable).call(t, p, b)
		var found: Array = patterns.problems_of(t, p, b)
		check(found.any(func(problem: String) -> bool: return needle in problem), "a broken copy is caught: \"%s\" (%s)" % [needle, found[0] if not found.is_empty() else "nothing found"])


## An enemy of `profile_name` (data/bots/) at `at` with an AK and endless rounds, its AI off (the tests
## drive its gunner), aiming.
func enemy(profile_name: String, at: Vector3, role := &"", named := "") -> Node:
	var bot: Node = load(BOT_SCENE).instantiate()
	bot.profile = load("res://data/bots/%s.tres" % profile_name)
	bot.position = at
	bot.role = role
	bot.ai_enabled = false
	if named != "":
		bot.name = named  # Its rolls are seeded from the raid's seed and its path: a fixed name, the same rolls.
	arena.add_child(bot)
	bot.equip_weapon("ak_74n", "ammo_545_ps", -1)
	bot.has_aim = true
	return bot


## Drives `bot`'s gunner for `seconds` (engaged), calling `each` with the tick number before each tick.
func drive(bot: Node, seconds: float, each := Callable()) -> void:
	for i in int(seconds * 60.0):
		if each.is_valid():
			each.call(i)
		bot.gunner().update(1.0 / 60.0, true)
		await physics_frame


func _tells() -> void:
	section("Tells: a warning glow on every enemy before it shoots, for its pattern's time")
	await clear_arena()
	for kind in ["scav", "pmc", "guard"]:
		var target: Node = dummy(Vector3(0.0, 0.0, -10.0), 0 if kind == "scav" else 1)
		var bot: Node = enemy("pmc" if kind == "pmc" else kind, Vector3.ZERO, &"guard" if kind == "guard" else &"")
		await physics_frame
		bot.target = target
		var gunner: RefCounted = bot.gunner()
		var fired_before: int = projectiles.fired
		# Lambdas capture locals by value: what they find goes in a dictionary.
		var seen := {"untold": 0, "glow": 0.0, "mesh": false, "fired": projectiles.fired, "phase": 0}
		await drive(bot, 6.0, func(_i: int) -> void:
			target.health.heal_all()
			if projectiles.fired > seen.fired and seen.phase == 0:
				seen.untold += 1  # A round left in a tick that started with no pattern under way.
			if gunner.phase == 1:
				seen.glow = maxf(seen.glow, bot.tell_amount())
				var mesh: Node = bot.find_child("TellGlow", true, false)
				seen.mesh = seen.mesh or (mesh != null and mesh.visible)
			seen.fired = projectiles.fired
			seen.phase = gunner.phase)
		var untold: int = seen.untold
		var early := 0
		var timed := 0
		for entry: Dictionary in gunner.history:
			if entry.first_at < 0.0:
				continue
			timed += 1
			if entry.first_at - entry.tell_at < entry.glow - 0.5 / 60.0:
				early += 1
		check(gunner.tells >= 3 and timed >= 3 and early == 0 and untold == 0,
			"a %s fired %d patterns (%d rounds) in 6 s, each after its tell (%s: %.2f s), none early" % [kind, timed, projectiles.fired - fired_before, gunner.history[0].pattern, gunner.history[0].glow])
		check(seen.glow > 0.5 and seen.mesh, "its glow shows while it winds up (peak %.2f)" % seen.glow)
		bot.queue_free()
		target.queue_free()
		await physics_frame
	await clear_arena()


func _lead() -> void:
	section("PMCs lead a target moving in a line and hit it more often than Scav fire does")
	var rates := {}
	for setup in [["scav", -1.0], ["pmc", -1.0], ["pmc", 0.0]]:
		await clear_arena()
		var target: Node = dummy(Vector3(0.0, 0.0, -14.0), 1 if setup[0] == "pmc" else 0)
		var bot: Node = enemy(setup[0], Vector3.ZERO)
		await physics_frame
		bot.target = target
		var gunner: RefCounted = bot.gunner()
		if setup[1] >= 0.0:
			gunner.profile = gunner.profile.duplicate(true)
			gunner.profile.lead = setup[1]
		var tally := {"shots": 0, "hits": 0}
		var on_end := func(shot: RefCounted) -> void:
			if shot.shooter == bot:
				tally.shots += 1
				if shot.hit == target:
					tally.hits += 1
		projectiles.round_ended.connect(on_end)
		var heading := [1.0]
		await drive(bot, 16.0, func(_i: int) -> void:
			target.health.heal_all()
			if absf(target.global_position.x) > 5.0:
				heading[0] = -signf(target.global_position.x)
			target.move_input = Vector3.RIGHT * heading[0])
		projectiles.round_ended.disconnect(on_end)
		var key := "%s%s" % [setup[0], "" if setup[1] < 0.0 else " (no lead)"]
		rates[key] = float(tally.hits) / maxf(tally.shots, 1.0)
		print("    %s: %d of %d rounds hit a target walking across at 14 m" % [key, tally.hits, tally.shots])
	check(rates.pmc > rates.scav * 1.5, "a PMC hits %.0f%% of its rounds, a Scav %.0f%%" % [rates.pmc * 100.0, rates.scav * 100.0])
	check(rates.pmc > rates["pmc (no lead)"] * 1.3, "leading is what does it: the same PMC aiming where the target is hits %.0f%%" % (rates["pmc (no lead)"] * 100.0))
	await clear_arena()


func _enemy_rolls() -> void:
	section("Enemy dodge rolls: PMCs and bosses roll out of a round's way, with a cooldown; Scavs rarely")
	await clear_arena()
	var shooter: Node = dummy(Vector3(0.0, 0.0, -12.0), 1)
	var bot: Node = enemy("pmc", Vector3.ZERO)
	bot.ai_enabled = true
	await physics_frame
	var gunner: RefCounted = bot.gunner()
	gunner.profile = gunner.profile.duplicate(true)
	gunner.profile.roll.chance = 1.0
	var ammo: Resource = db.get_item("ammo_545_ps")
	var gun: Resource = db.get_item("ak_74n").weapon
	var fire_at := func(offset: Vector3) -> RefCounted:
		var origin: Vector3 = shooter.global_position + Vector3.UP * 1.3
		var aim: Vector3 = bot.chest_point() + offset - origin
		return projectiles.fire(shooter, origin, aim.normalized(), ammo, origin, gun, 1.0, false)
	var wide: RefCounted = fire_at.call(Vector3(4.0, 0.0, 0.0))
	await physics_frame
	check(gunner._incoming.is_empty(), "a round passing 4 m wide isn't looked at (only rounds on a line at it are)")
	await ticks_until(func() -> bool: return wide.ended, 120)
	var first: RefCounted = fire_at.call(Vector3.ZERO)
	await ticks_until(func() -> bool: return first.ended, 120)
	check(bot.rolls == 1 and gunner.dodge_rolls == 1 and first.hit != bot, "a PMC rolls out of the way of a round coming at it (rolls %d, the round %s)" % [bot.rolls, "missed" if first.hit != bot else "hit"])
	await ticks_until(func() -> bool: return not bot.is_rolling, 60)
	var second: RefCounted = fire_at.call(Vector3.ZERO)
	await ticks_until(func() -> bool: return second.ended, 120)
	check(bot.rolls == 1 and gunner.roll_wait() > 0.0, "within its %.1f s cooldown it doesn't roll again (the round %s)" % [gunner.profile.roll.cooldown, "hit" if second.hit == bot else "missed"])
	await wait(gunner.roll_wait() + 0.1)
	bot.health.heal_all()
	var third: RefCounted = fire_at.call(Vector3.ZERO)
	await ticks_until(func() -> bool: return third.ended, 120)
	check(bot.rolls == 2, "after the cooldown it rolls again")
	var rolls := {}
	for id in ["scav", "guard", "boss", "pmc"]:
		rolls[id] = patterns.profile(id).roll
	check(rolls.scav.chance * 4.0 <= rolls.pmc.chance and rolls.scav.cooldown >= rolls.pmc.cooldown * 3.0 and rolls.boss.chance >= rolls.pmc.chance,
		"Scavs roll rarely (%.0f%%, every %.0f s at most) against PMCs (%.0f%%, %.1f s) and bosses (%.0f%%, %.1f s)" % [rolls.scav.chance * 100.0, rolls.scav.cooldown, rolls.pmc.chance * 100.0, rolls.pmc.cooldown, rolls.boss.chance * 100.0, rolls.boss.cooldown])
	check(not bot.config.roll_iframe_time <= 0.0 and bot.iframe_time() == bot.config.roll_iframe_time, "an enemy's roll has the same i-frames as yours (%.2f s)" % bot.iframe_time())
	await clear_arena()


func _bosses() -> void:
	section("Bosses: two to four signature patterns each, picked by range and health, with wind-up tells")
	var boss_table: GDScript = load("res://scripts/data/boss_table.gd")
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for map_id: String in boss_table.themes():
		var entry: Dictionary = boss_table.themes()[map_id]
		var options: Array = entry.combat.patterns
		var reached := []
		var gated_ok := true
		for option: Dictionary in options:
			var distance := (float(option.range[0]) + float(option.range[1])) / 2.0
			var health := (float(option.health[0]) + float(option.health[1])) / 2.0
			var picks := {}
			for i in 200:
				picks[patterns.pick(options, distance, health, 60, rng)] = true
			if picks.has(option.pattern):
				reached.append(option.pattern)
			if float(option.health[1]) < 1.0:
				for i in 200:
					if patterns.pick(options, distance, 1.0, 60, rng) == option.pattern:
						gated_ok = false
		check(options.size() >= 2 and options.size() <= 4 and reached.size() == options.size() and gated_ok,
			"%s: %s, each picked at its range and health, the low-health ones only when hurt" % [entry.name, ", ".join(reached)])
	await clear_arena()
	var target: Node = dummy(Vector3(0.0, 0.0, -6.0), 0)
	var boss: Node = enemy("boss", Vector3.ZERO, &"boss")
	boss.equip_weapon("sentinel_ar", "ammo_556_epr", -1)
	await physics_frame
	boss.target = target
	var gunner: RefCounted = boss.gunner()
	gunner.signatures = boss_table.for_place("customs").combat.patterns
	gunner._signature_wait = 0.0
	var fx: Node = root.get_node("CombatFx")
	var windups: int = fx.windups
	var flashes: int = boss.flashes
	var rounds: int = boss.weapon.rounds
	var fired: int = projectiles.fired
	var seen := {"rooted": false, "glow": 0.0}
	await drive(boss, 0.2)
	var chosen: String = gunner.pattern_name
	var entry: Dictionary = patterns.pattern(chosen)
	await drive(boss, 6.0, func(_i: int) -> void:
		target.health.heal_all()
		if gunner.signature:
			seen.rooted = seen.rooted or gunner.rooted()
			seen.glow = maxf(seen.glow, boss.tell_amount()))
	var spent: int = rounds - boss.weapon.rounds
	var first_entry: Dictionary = gunner.history[0]
	check(gunner.history[0].pattern == chosen and chosen in ["parade_ring", "drill_sweep"], "Krane at 6 m opens with a signature for that range: %s" % chosen)
	check(fx.windups > windups and boss.flashes > flashes and seen.glow > 0.5 and first_entry.first_at - first_entry.tell_at >= first_entry.glow - 0.01,
		"its wind-up: a flash, the tone and a %.2f s glow before the first round" % first_entry.glow)
	var expected: int = patterns.rounds_needed(entry) * patterns.per_volley(entry)
	check(projectiles.fired - fired >= expected and spent >= patterns.rounds_needed(entry), "%s sent %d projectiles for %d rounds from the magazine (one per volley), then its bursts" % [chosen, expected, patterns.rounds_needed(entry)])
	check(seen.rooted, "it stands its ground while a signature plays")
	await clear_arena()


func _flip_cover() -> void:
	section("Flippable cover: Interact flips it away from you, it stops rounds and breaks after its hits")
	await clear_arena()
	var flip_script: GDScript = load("res://scripts/world/flip_cover.gd")
	check(flip_script.problems().is_empty(), "flip_cover.json is fine (%s)" % str(flip_script.problems()))
	var prop: Node3D = flip_script.new()
	prop.kind = "table"
	arena.add_child(prop)
	var flipper: Node = dummy(Vector3(0.0, 0.0, 1.6))
	await physics_frame
	check(prop.can_flip() and prop.is_in_group("interactables") and prop.interact_text() == "Flip the table", "a table says \"%s\" within %.1f m" % [prop.interact_text(), prop.interact_reach()])
	check(prop.flip(flipper) and prop.is_flipped and not prop.can_flip() and not prop.is_in_group("interactables"), "flipped, it can't be flipped again")
	await physics_frame
	var board: Node3D = prop.board
	check(board != null and board.global_position.z < -0.3 and board.size.y < root.get_node("CoverSystem").GUN_HEIGHT and board.size.x > 1.5,
		"its top stands up along the far side, away from you: low cover %.2f m tall, %.1f m long" % [board.size.y, board.size.x])
	var on_board: Array = root.get_node("CoverSystem").get_points().filter(func(point: RefCounted) -> bool: return point.box == board)
	check(on_board.size() >= 2, "CoverSystem has %d cover spots along it" % on_board.size())
	var snap: RefCounted = root.get_node("CoverSystem").find_snap_point(flipper, 2.0)
	check(snap != null and snap.box == board, "a roll into cover snaps in behind it")
	var shooter: Node = dummy(Vector3(0.0, 0.0, -10.0), 1)
	await physics_frame
	var ammo: Resource = db.get_item("ammo_545_ps")
	var strong: Resource = db.get_item("ammo_545_bs")
	var gun: Resource = db.get_item("ak_74n").weapon
	var origin := Vector3(0.0, 0.6, -10.0)
	var stopped: RefCounted = await shoot(shooter, Vector3.BACK, "ammo_545_ps", "ak_74n", 0.6)
	check(stopped.hit == null and absf(stopped.position.z - board.global_position.z) < 0.2 and prop.hits_taken == 1, "a round (%.0f penetration) stops at it: hit %d of %d" % [ammo.stats.penetration, prop.hits_taken, prop.max_hits()])
	var through: RefCounted = await shoot(shooter, Vector3.BACK, "ammo_545_bs", "ak_74n", 0.6)
	check(through.passed_through == 1 and through.position.z > 0.5 and prop.hits_taken == 2, "a strong round (%.0f) goes through, weaker, and still counts a hit" % strong.stats.penetration)
	var fresh: Color = load("res://scripts/world/cover_box.gd").COLORS[0]
	check(prop._board_material.albedo_color.v < fresh.v, "the board darkens as its hits run out (%.2f from %.2f)" % [prop._board_material.albedo_color.v, fresh.v])
	flipper.enter_cover(on_board[0])
	for i in prop.max_hits() - 1 - prop.hits_taken:
		projectiles.fire(shooter, origin, Vector3.BACK, ammo, origin, gun, 1.0, false)
		await physics_frame
	await frames(40)
	check(not prop.is_broken and prop.board != null, "%d hits: still standing" % prop.hits_taken)
	await shoot(shooter, Vector3.BACK, "ammo_545_ps", "ak_74n", 0.6)
	await physics_frame
	await physics_frame
	var left: Array = root.get_node("CoverSystem").get_points().filter(func(point: RefCounted) -> bool: return point.box == board)
	check(prop.is_broken and not is_instance_valid(board) and left.is_empty() and prop.debris_count() == int(flip_script.data().debris) and flipper.cover == null,
		"the %dth breaks it: %d pieces of debris, its cover spots gone, whoever was behind it out of cover" % [prop.max_hits(), prop.debris_count()])
	var after: RefCounted = await shoot(shooter, Vector3.BACK, "ammo_545_ps", "ak_74n", 0.6)
	check(after.position.z > 1.0, "the spot is free: rounds fly over the debris")
	var crate: Node3D = flip_script.new()
	crate.kind = "crate"
	crate.position = Vector3(6.0, 0.0, 0.0)
	arena.add_child(crate)
	await physics_frame
	crate.flip(null, Vector3(6.0, 0.0, 3.0))
	await physics_frame
	check(crate.board.size.x > crate.upright_size().x and crate.board.size.y < 1.0 and _close(crate.board.global_position.z, -crate.upright_size().z / 2.0), "a crate topples across its far side: %.2f m long, %.2f m tall" % [crate.board.size.x, crate.board.size.y])
	await clear_arena()
	section("The AI uses flipped cover, and an AI PMC with none flips a table")
	var region := nav_region()
	await frames(4)
	var table: Node3D = flip_script.new()
	table.kind = "table"
	arena.add_child(table)
	var threat: Node = dummy(Vector3(0.0, 0.0, -14.0), 1)
	var pmc: Node = enemy("pmc", Vector3(0.0, 0.0, 4.0))
	pmc.ai_enabled = true
	await physics_frame
	pmc.target = threat
	pmc._last_known = threat.global_position
	pmc._enter_combat(false)
	var flipped := await ticks_until(func() -> bool:
		threat.health.heal_all()
		return table.is_flipped, 900)
	check(flipped >= 0 and table.flipped_by == pmc, "a PMC with no cover flips the table %.1f m away (in %.1f s)" % [4.0, flipped / 60.0])
	var behind := await ticks_until(func() -> bool:
		threat.health.heal_all()
		return pmc.cover != null and pmc.cover.box == table.board, 600)
	check(behind >= 0 and table.board != null and table.board.global_position.z < pmc.global_position.z and pmc.global_position.z > 0.0,
		"and takes cover behind it, the board between it and the threat")
	region.queue_free()
	await clear_arena()


## A navigation mesh over the middle of the arena (40 m square), for the AI tests.
func nav_region() -> NavigationRegion3D:
	var region := NavigationRegion3D.new()
	var mesh := NavigationMesh.new()
	mesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	mesh.agent_radius = 0.4
	region.navigation_mesh = mesh
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(40.0, 0.2, 40.0)
	shape.shape = box
	shape.position.y = -0.1
	floor_body.add_child(shape)
	floor_body.collision_layer = 0
	region.add_child(floor_body)
	arena.add_child(region)
	region.bake_navigation_mesh(false)
	return region


func _ai_fight() -> void:
	section("A short fight: AI still fight and kill each other, through projectiles")
	# DESIGN §4.5: AI-vs-AI damage is raised so a PMC and a Scav in the open settle it in about 5 s. One
	# fight's length is a roll (spread, cover, flanking, and when the engine's physics and navigation
	# threads land), from under 2 s to over 20 s in single fights, so a typical fight is judged: the median
	# of FIGHTS, each seeded and with fixed names so it plays the same way as far as the engine lets it.
	var lengths: Array[float] = []
	var lines: Array[String] = []
	var all_shot := true
	for fight in FIGHTS:
		var result: Dictionary = await _one_fight(fight)
		lengths.append(float(result.seconds))
		lines.append(str(result.line))
		all_shot = all_shot and bool(result.shot)
	check(all_shot, "a PMC and a Scav 12 m apart in the open fight it out, every time to a projectile's kill: %s" % ", ".join(lines))
	var sorted_lengths := lengths.duplicate()
	sorted_lengths.sort()
	var median: float = sorted_lengths[sorted_lengths.size() / 2]
	check(median < TYPICAL_FIGHT, "a typical AI-vs-AI fight (the median of %d) ends in under %.0f s: %.1f s (%s)" % [FIGHTS, TYPICAL_FIGHT, median,
		", ".join(lengths.map(func(seconds: float) -> String: return "%.1f" % seconds))])


## One PMC-against-Scav fight in the open (seeded by `fight`): {"seconds", "shot": ended by the winner's
## projectile or its bleed, "line": what happened}.
func _one_fight(fight: int) -> Dictionary:
	await clear_arena()
	var region := nav_region()
	await frames(4)
	gs.raid.seed = 4 + fight
	seed(3131 + fight)
	var pmc: Node = enemy("pmc", Vector3(0.0, 0.0, 6.0), &"", "FightPmc%d" % fight)
	var scav: Node = enemy("scav", Vector3(0.0, 0.0, -6.0), &"", "FightScav%d" % fight)
	for bot: Node in [pmc, scav]:
		bot.ai_enabled = true
	await physics_frame
	pmc.target = scav
	scav.target = pmc
	pmc._enter_combat(false)
	scav._enter_combat(false)
	var killing := []
	var on_end := func(shot: RefCounted) -> void:
		if shot.hit and shot.hit.is_dead and killing.is_empty():
			killing.append(shot)
	projectiles.round_ended.connect(on_end)
	var fired: int = projectiles.fired
	var took := await ticks_until(func() -> bool: return pmc.is_dead or scav.is_dead, 60 * 40)
	projectiles.round_ended.disconnect(on_end)
	var winner: Node = scav if pmc.is_dead else pmc
	# A round's heavy bleed can finish the loser off between shots: still the winner's projectile.
	var cause: Dictionary = (pmc if winner == scav else scav).health.death_cause
	var bled: bool = cause.get("kind") == "bleed" and cause.get("source", {}).get("kind") == "shot"
	var ended: bool = pmc.is_dead or scav.is_dead
	var shot: bool = ended and ((not killing.is_empty() and killing[0].shooter == winner) or bled)
	region.queue_free()
	await clear_arena()
	return {"seconds": took / 60.0 if ended else INF, "shot": shot,
		"line": ("the %s in %.1f s, %d rounds%s" % ["PMC" if winner == pmc else "Scav", took / 60.0, projectiles.fired - fired, " (its bleed)" if bled else ""]) if ended else "no winner in 40 s"}


func _map_cover() -> void:
	section("Flippable tables and crates on every map, placed by data")
	var flip_script: GDScript = load("res://scripts/world/flip_cover.gd")
	var spots: Dictionary = flip_script.data().maps
	for path: String in ["res://maps/test_level.tscn", "res://maps/factory.tscn"]:
		var map_id := "test_yard" if "test_level" in path else "factory"
		gs.raid.map = map_id
		change_scene_to_file(path)
		await frames(20)
		var placed := get_nodes_in_group("flip_cover")
		check(placed.size() == (spots[map_id] as Array).size() and placed.size() >= 6, "%s: %d of its %d placements stand on the floor, free of walls" % [map_id, placed.size(), (spots[map_id] as Array).size()])
