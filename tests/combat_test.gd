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
