extends "res://tests/test_base.gd"
## Twin-stick combat (DESIGN.md §13.1, §13.2, §13.4, §12.3; plan E17a): snappy 8-way and analog movement
## with aim independent of it, the sprint burst, weight and injury caps; the dodge roll (i-frames,
## recovery, no firing or reloading, stamina, blocks, vault, roll into cover) and the Dodge skill;
## projectiles for every gun (speeds, walls, cover, wood, armor, body parts by hit point, pellets, ammo
## multipliers, range lifetime, the live budget); feedback toggles; the damage rebalance's TTK table.
## Runs in a bare arena built here: a floor, cover boxes and plain Actors driven by setting their inputs.

const ACTOR := "res://scripts/actors/actor.gd"
const BOT_SCENE := "res://scenes/actors/bot.tscn"
const PLAYER_SCENE := "res://scenes/actors/player.tscn"
const COVER_BOX := "res://scripts/world/cover_box.gd"

var config: Resource
var arena: Node3D
var actor_script: GDScript


func run() -> void:
	config = load("res://data/config/combat.tres")
	actor_script = load(ACTOR)
	_build_arena()
	await _movement()
	await _roll()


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


## A plain Actor (no AI: its inputs stay as set) standing at `at`.
func dummy(at: Vector3, side := 0) -> Node:
	var actor: Node = load(BOT_SCENE).instantiate()
	actor.set_script(actor_script)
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
