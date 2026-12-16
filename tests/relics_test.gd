extends "res://tests/test_base.gd"
## Relics and synergies (DESIGN.md §6.10, §6.6, §13.5.1; plan E21b): the data (69 relics at their rarities,
## the pack's 19, 78 synergies with the pack's 11, a synergy for every special weapon, the data checks),
## the Relic bar (6 slots, the Charm Bracelet's 7th, swaps that keep the bar whole), every stat on a real
## player with a realistic gun (damage, per floor, fire rate, reload, accuracy, move speed, stamina and its
## regen, roll cost, armor and armor hits, carry, vision, ammo capacity with the trim, regen, status damage),
## the bullet behaviours on real rounds against real actors (bounce, ghost through cover, statuses, twin,
## chain_plus, Wildfire's spread, Absolute Zero's shatter, Pinball Wizard's window, Phantom's phase,
## Double Trouble's pellets, Deadeye's charge and crits, Matrix, Golden Hour, Speed Demon, Spin Doctor), the
## triggers (on roll, on dodge once a roll, on hit, on kill, room clear, descend), what "held" means and
## when a synergy applies, the SYNERGY! popup and HUD chips, the Codex (found only in a raid that counts),
## the hover highlight's partners, F on a relic and the swap, the drops' relic share, the extraction
## conversion and trophies, Gold Tooth with no profit, the save (version 27; a 26 loads unchanged), a
## floor (the Compass, room clears, container marks) and the projectile budget with relics in the mix.

const ACTOR := "res://scripts/actors/actor.gd"
const BOT_SCENE := "res://scenes/actors/bot.tscn"
const PLAYER_SCENE := "res://scenes/actors/player.tscn"
const COVER_BOX := "res://scripts/world/cover_box.gd"
const INVENTORY := "res://scripts/inventory/inventory.gd"
const CONCRETE := 1

var arena: Node3D
var projectiles: Node
var relic_table: GDScript
var synergy_table: GDScript
var bar_script: GDScript
var records: GDScript
var conversion: GDScript
var modules: GDScript
var specials: GDScript
var mods: GDScript
var outcome_script: GDScript
var skills: GDScript
var player: Node


func run() -> void:
	relic_table = load("res://scripts/data/relic_table.gd")
	synergy_table = load("res://scripts/data/synergy_table.gd")
	bar_script = load("res://scripts/combat/relic_bar.gd")
	records = load("res://scripts/progression/relic_records.gd")
	conversion = load("res://scripts/progression/relic_conversion.gd")
	modules = load("res://scripts/combat/effect_modules.gd")
	specials = load("res://scripts/combat/special_weapons.gd")
	mods = load("res://scripts/inventory/weapon_mods.gd")
	outcome_script = load("res://scripts/raid/raid_outcome.gd")
	skills = load("res://scripts/progression/skills.gd")
	projectiles = root.get_node("Projectiles")
	fresh_profile()
	seed(2122)
	_data()
	_bar()
	_build_arena()
	await _stats()
	await _ammo()
	await _behaviours()
	await _synergy_behaviours()
	await _triggers()
	await _armor()
	await _held()
	await _pickup()
	_drops()
	_conversion()
	_gold_tooth()
	_save()
	await _budget()
	await _floor()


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


## A plain Actor (no AI) at `at`, a Scav (hostile to the player).
func dummy(at: Vector3) -> Node:
	var actor: Node = load(BOT_SCENE).instantiate()
	actor.set_script(load(ACTOR))
	actor.side = 1
	actor.position = at
	arena.add_child(actor)
	return actor


## An actor no hit kills soon.
func sponge(at: Vector3) -> Node:
	var actor: Node = dummy(at)
	actor.health.hp.fill(100000.0)
	return actor


## An actor with 1 HP in every part: any hit kills it.
func frail(at: Vector3) -> Node:
	var actor: Node = dummy(at)
	for part in actor.health.hp.size():
		actor.health.hp[part] = 1.0
	return actor


func cover(at: Vector3, size: Vector3) -> Node:
	var box: Node = load(COVER_BOX).new()
	box.size = size
	box.cover_material = CONCRETE
	box.position = at + Vector3.UP * size.y / 2.0
	arena.add_child(box)
	return box


## A plain wall (no cover: nothing on it says what it's made of), on the world layer.
func wall(at: Vector3, size: Vector3) -> Node:
	var body := StaticBody3D.new()
	body.name = "Wall"
	body.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	body.position = at + Vector3.UP * size.y / 2.0
	arena.add_child(body)
	return body


## Clears the arena (keeping the ground and the player), the rounds, slow time and the relics.
func reset() -> void:
	projectiles.clear()
	projectiles.slow_left = 0.0
	for child in arena.get_children():
		if child == player or child is StaticBody3D and child.name != "Wall" and child.get_script() == null:
			continue
		child.queue_free()
	if player:
		while player.is_rolling:
			await physics_frame
		player.relics.clear()
		player.relics.set_floors_down(0)
		player.statuses.clear()
		player.global_position = Vector3.ZERO
		player.velocity = Vector3.ZERO
	await physics_frame
	await physics_frame


func ensure_player() -> void:
	if player == null or not is_instance_valid(player):
		player = load(PLAYER_SCENE).instantiate()
		arena.add_child(player)
		await physics_frame
	player.global_position = Vector3.ZERO
	player.velocity = Vector3.ZERO
	player.health.heal_all()


## The player holding realistic gun `id` loaded with `ammo_id` (full), `spare` more rounds in the pockets.
func hold_gun(id: String, ammo_id: String, spare := 60, slot := "primary") -> RefCounted:
	await ensure_player()
	var inventory: RefCounted = load(INVENTORY).new()
	var gun: RefCounted = item(id)
	gun.load_rounds(load(ITEM).full_rounds(ammo_id, mods.capacity(gun)))
	inventory.equip(slot, gun)
	if spare > 0:
		inventory.add(item(ammo_id, spare))
	player.set_inventory(inventory)
	await physics_frame
	return gun


## The player holding special weapon `id` (its slot; full).
func hold(id: String) -> RefCounted:
	await ensure_player()
	var inventory: RefCounted = load(INVENTORY).new()
	var gun: RefCounted = item(id)
	inventory.equip("pistol" if str(gun.data.stats.get("class", "")) == "pistol" else "primary", gun)
	player.set_inventory(inventory)
	await physics_frame
	return gun


## The Relic bar holds exactly `ids`.
func relics(ids: Array) -> void:
	player.relics.clear()
	for id: String in ids:
		player.relics.add(id)


func origin() -> Vector3:
	return player.global_position + Vector3.UP * player.gun_height()


## The held gun ready to fire dead on its aim.
func steady(weapon: Node) -> void:
	weapon.shot_bloom = 0.0
	weapon.stance_bloom = 0.0
	weapon.recoil_kick = Vector2.ZERO
	weapon._cooldown = 0.0
	weapon.release_trigger()


func pull(direction := Vector3.FORWARD) -> bool:
	steady(player.weapon)
	return player.weapon.pull_trigger(player, origin(), origin() + direction * 10.0, 0.0)


func newest() -> RefCounted:
	return projectiles.live()[projectiles.live_count() - 1] if projectiles.live_count() > 0 else null


## One round from the player along `direction` with the modules `fx` (straight from Projectiles).
func shoot(direction: Vector3, fx: Dictionary) -> RefCounted:
	var gun: Resource = player.weapon.data
	var shot: RefCounted = projectiles.fire(player, origin() + direction.normalized() * 0.4, direction.normalized(), player.weapon.ammo, origin(), gun, 1.0, false)
	projectiles.arm(shot, fx, Color.TRANSPARENT)
	return shot


func ticks_until(condition: Callable, limit := 240) -> int:
	for i in limit:
		if condition.call():
			return i
		await physics_frame
	return -1


func hp(actor: Node) -> float:
	return actor.health.total()


func near(a: float, b: float, tolerance := 0.001) -> bool:
	return absf(a - b) <= tolerance * maxf(absf(b), 1.0)


# --- Data -----------------------------------------------------------------------------------------

func _data() -> void:
	section("Data: 69 relics in six rarities, the pack's 19; 78 synergies, the pack's 11; every special weapon in one")
	var all: Array = relic_table.all()
	var by_rarity := [0, 0, 0, 0, 0, 0]
	for relic: Dictionary in all:
		by_rarity[int(relic.rarity)] += 1
	check(all.size() == 69 and relic_table.PACK.size() == 19, "69 relics: the pack's 19 and 50 originals (by rarity %s)" % [by_rarity])
	check(by_rarity.all(func(count: int) -> bool: return count >= 5), "every rarity has 5 or more")
	var pack_ok := true
	for id: String in relic_table.PACK:
		pack_ok = pack_ok and relic_table.has(id) and relic_table.rarity_of(id) == int(relic_table.PACK[id])
	check(pack_ok, "the pack's 19 at their rarities (Lucky Bullet Common ... Crown of the Deep Legendary)")
	check(relic_table.problems().is_empty(), "the relic data checks pass (%s)" % [relic_table.problems()])
	var tips_ok := all.all(func(relic: Dictionary) -> bool: return relic_table.tooltip(str(relic.id)).split("\n").size() >= 3)
	check(tips_ok, "every relic has a tooltip: name, rarity, what it does")
	var synergies: Array = synergy_table.all()
	var pack_synergies: Array = synergies.filter(func(entry: Dictionary) -> bool: return str(entry.id) in synergy_table.PACK)
	check(synergies.size() == 78 and pack_synergies.size() == 11 and synergies.size() - 11 >= 40, "78 synergies: the pack's 11 and %d of our own (40 or more)" % (synergies.size() - 11))
	check(synergy_table.problems().is_empty(), "the synergy data checks pass (%s)" % [synergy_table.problems()])
	var missing: Array = []
	for data: Resource in specials.all():
		var own := false
		for id: String in synergy_table.of_gun(data):
			for need: Dictionary in synergy_table.get_synergy(id).parsed:
				own = own or (str(need.kind) == "weapon" and str(need.id) == data.id)
		if not own:
			missing.append(data.id)
	check(missing.is_empty(), "every one of the %d special weapons is named by a synergy of its own (missing: %s)" % [specials.all().size(), missing])
	check(modules.config_problems().is_empty(), "the effect caps cover the relics' modules (chain_plus, twin, pellets, shockwave, stamina)")
	var lines: Array = synergy_table.bonus_lines("wildfire")
	check(lines.size() >= 2 and str(lines[0]).contains("burn"), "a synergy's bonus reads as lines: %s" % [lines])


# --- The bar --------------------------------------------------------------------------------------

func _bar() -> void:
	section("The Relic bar: 6 slots, more with a slot relic, a full bar swaps")
	var bar: RefCounted = bar_script.new()
	check(bar.capacity() == 6, "6 slots to start")
	for id: String in ["lucky_bullet", "running_shoes", "extra_pouch", "bandolier", "knee_pads", "grip_tape"]:
		bar.add(id)
	check(bar.is_full() and not bar.add("gun_oil_rag"), "a 7th relic doesn't fit a full bar")
	check(not bar.can_swap(0, "nonsense") and bar.can_swap(0, "charm_bracelet"), "a full bar offers a swap")
	var old: String = bar.swap(0, "charm_bracelet")
	check(old == "lucky_bullet" and bar.capacity() == 7 and not bar.is_full() and bar.add("gun_oil_rag"), "swapping in the Charm Bracelet makes 7 slots, and a 7th fits")
	check(not bar.can_swap(0, "lucky_bullet") and bar.swap(0, "lucky_bullet") == "",
		"the Charm Bracelet can't be swapped out while its slot is in use (7 relics, 6 slots)")
	var big: RefCounted = bar_script.new()
	for id: String in ["collectors_chain", "charm_bracelet"]:
		big.add(id)
	var three: Array[String] = ["collectors_chain", "charm_bracelet", "collectors_chain"]
	check(big.capacity() == 9 and bar_script.capacity_with(three) == relic_table.max_slots(),
		"Collector's Chain and the Bracelet: 9 slots, the most (%d)" % relic_table.max_slots())
	bar.set_floors_down(2)
	bar.clear()
	bar.add("crown_of_the_deep")
	check(near(bar.stat("damage"), 0.2), "Crown of the Deep, 2 floors down: +20% damage")
	var capped: RefCounted = bar_script.new()
	for id: String in ["executioner_coin", "executioner_coin", "executioner_coin", "executioner_coin", "executioner_coin"]:
		capped.add(id)
	check(near(capped.stat("damage"), relic_table.stat_cap("damage")), "stats stop at their cap (5 × 35%% damage → %.2f)" % capped.stat("damage"))
	var saved: Dictionary = bar.to_save()
	var back: RefCounted = bar_script.new()
	back.from_save(saved)
	check(back.ids == bar.ids, "the bar rides between floors (to_save / from_save)")


# --- Stats ----------------------------------------------------------------------------------------

func _stats() -> void:
	section("Stats on a realistic gun: damage, per floor, fire rate, reload, accuracy, move, stamina, roll, carry, vision, regen")
	await hold_gun("ak_74n", "ammo_545_ps")
	pull()
	var base_damage: float = newest().damage
	var base_cooldown: float = player.weapon._cooldown
	steady(player.weapon)
	var base_spread: float = player.weapon.spread()
	projectiles.clear()
	relics(["lucky_bullet"])
	pull()
	check(near(newest().damage, base_damage * 1.05), "Lucky Bullet: +5%% damage on an AK's round (%.2f → %.2f)" % [base_damage, newest().damage])
	projectiles.clear()
	relics(["crown_of_the_deep"])
	player.relics.set_floors_down(3)
	pull()
	check(near(newest().damage, base_damage * 1.3), "Crown of the Deep 3 floors down: +30%% (%.2f)" % newest().damage)
	player.relics.set_floors_down(0)
	projectiles.clear()
	relics(["gun_oil_rag"])
	pull()
	check(near(player.weapon._cooldown, base_cooldown / 1.06), "Gun Oil Rag: +6%% fire rate (%.4f s → %.4f s a shot)" % [base_cooldown, player.weapon._cooldown])
	relics(["grip_tape"])
	steady(player.weapon)
	check(near(player.weapon.spread(), base_spread * 0.92), "Grip Tape: 8%% less spread (%.3f → %.3f)" % [base_spread, player.weapon.spread()])
	projectiles.clear()
	# Reload: the same reload, with and without Bandolier (+25%).
	var times := []
	for with_relic in [false, true]:
		relics(["bandolier"] if with_relic else [])
		player.weapon.rounds = 0
		player.weapon.is_reloading = false
		player.weapon.reload()
		times.append(await ticks_until(func() -> bool: return not player.weapon.is_reloading, 600))
	check(times[0] > 0 and absf(times[1] - times[0] / 1.25) <= 2.0, "Bandolier: reloads 25%% faster (%d → %d ticks)" % times)
	await hold_gun("ak_74n", "ammo_545_ps")
	# Move speed: walking forward a second, with and without Running Shoes (+8%).
	var speeds := []
	for with_relic in [false, true]:
		relics(["running_shoes"] if with_relic else [])
		player.global_position = Vector3.ZERO
		Input.action_press("move_forward")
		await wait(0.7)
		speeds.append(Vector2(player.velocity.x, player.velocity.z).length())
		Input.action_release("move_forward")
		await wait(0.5)
	check(speeds[0] > 0.0 and near(speeds[1], speeds[0] * 1.08, 0.01), "Running Shoes: 8%% faster (%.2f → %.2f m/s)" % speeds)
	relics(["lead_heart"])
	check(near(player._move_multiplier(), 0.95, 0.01), "Lead Heart's drawback: 5%% slower (×%.2f)" % player._move_multiplier())
	relics([])
	var cap: float = player.stamina_cap()
	var cost: float = player.roll_cost()
	var reach: float = player.status_range_multiplier()
	player.carried_weight_kg = 30.0
	var load_before: float = player.load_weight()
	relics(["energy_gum", "knee_pads", "pocket_mirror", "packing_straps"])
	check(near(player.stamina_cap(), cap + 15.0), "Energy Gum: +15 stamina (%.0f → %.0f)" % [cap, player.stamina_cap()])
	check(near(player.roll_cost(), cost * 0.85), "Knee Pads: rolls cost 15%% less (%.1f → %.1f)" % [cost, player.roll_cost()])
	check(near(player.status_range_multiplier(), reach * 1.1), "Pocket Mirror: a 10%% longer vision cone (×%.2f)" % player.status_range_multiplier())
	check(near(player.load_weight(), load_before - 5.0), "Packing Straps: 5 kg more before weight slows you (%.1f → %.1f kg counted)" % [load_before, player.load_weight()])
	relics([])
	player.carried_weight_kg = 0.0
	# Stamina regen: 1 s from low, with and without Granola Wrapper (+25%).
	var regen := []
	for with_relic in [false, true]:
		relics(["granola_wrapper"] if with_relic else [])
		await wait(2.0)
		player.stamina = 20.0
		await wait(1.0)
		regen.append(player.stamina - 20.0)
	check(regen[0] > 0.0 and near(regen[1], regen[0] * 1.25, 0.05), "Granola Wrapper: stamina back 25%% faster (%.1f → %.1f a second)" % regen)
	# Combat Medic Patch: 1 HP a second after 3 s without shooting.
	relics(["combat_medic_patch"])
	player.health.hp[3] = 20.0
	var hurt: float = hp(player)
	pull()
	await wait(2.5)
	var early: float = hp(player) - hurt
	await wait(2.6)
	var later: float = hp(player) - hurt
	check(is_zero_approx(early) and later >= 1.0 and later <= 3.0, "Combat Medic Patch: nothing for 3 s after a shot, then 1 HP a second (+%.0f after 5 s)" % later)
	# Status damage: Dragon Scale's burns deal 60% more.
	var burns := []
	for with_relic in [false, true]:
		relics(["dragon_scale"] if with_relic else [])
		var target: Node = sponge(Vector3(0, 0, -6))
		await physics_frame
		var before: float = hp(target)
		target.statuses.apply("burn", 2, player)
		await wait(1.6)
		burns.append(before - hp(target))
		target.queue_free()
	check(burns[0] > 0.0 and near(burns[1], burns[0] * 1.6, 0.02), "Dragon Scale: your burns deal 60%% more (%.1f → %.1f)" % burns)
	await reset()


# --- Ammo capacity -----------------------------------------------------------------------------------

func rounds_carried() -> int:
	var total := 0
	for each: RefCounted in player.inventory.all_items():
		if each.data.id.begins_with("ammo_"):  # Loose and in magazines (all_items() lists a magazine's rounds).
			total += each.count
	return total


func _ammo() -> void:
	section("Ammo capacity: a realistic magazine holds more, a special weapon's pool too; taken away, nothing is lost")
	var gun: RefCounted = await hold_gun("ak_74n", "ammo_545_ps", 90)
	var capacity: int = mods.capacity(gun)
	var total := rounds_carried()
	relics(["extra_pouch"])
	await physics_frame
	check(player.weapon.data.magazine_size == capacity + roundi(capacity * 0.2), "Extra Pouch: the AK's %d-round magazine holds %d" % [capacity, player.weapon.data.magazine_size])
	player.weapon.rounds = capacity
	player.try_reload()
	await ticks_until(func() -> bool: return not player.weapon.is_reloading, 600)
	await physics_frame
	check(gun.rounds_loaded() == player.weapon.data.magazine_size and rounds_carried() == total, "a reload fills it to %d (no round made or lost: %d carried)" % [gun.rounds_loaded(), rounds_carried()])
	player.relics.remove_at(0)
	await physics_frame
	check(gun.rounds_loaded() == capacity and rounds_carried() == total and player.weapon.data.magazine_size == capacity,
		"the pouch gone: the magazine back to %d, the rest in the pockets (%d carried)" % [gun.rounds_loaded(), rounds_carried()])
	relics(["extra_pouch"])
	gun.load_rounds(load(ITEM).full_rounds("ammo_545_ps", 6))
	total = rounds_carried()
	player.relics.clear()  # As at the end of a raid (RaidController.end_raid()).
	player.trim_to_capacity()
	check(gun.rounds_loaded() <= capacity and rounds_carried() == total, "the raid ends: trimmed to %d, nothing lost" % gun.rounds_loaded())
	var special: RefCounted = await hold("frost_carbine")
	var most: int = specials.pool_max(special.data)
	relics(["extra_pouch"])
	check(specials.pool_most(special.data, 0.2) == most + roundi(most * 0.2), "a special weapon's pool holds a fifth more too (%d → %d)" % [most, specials.pool_most(special.data, 0.2)])
	special.pool = 0
	specials.refill(special, 1.0, player.relic_stat("ammo"))
	var filled: int = special.pool
	player.relics.clear()
	player.trim_to_capacity()
	check(filled == most + roundi(most * 0.2) - special.loaded and special.pool + special.loaded <= most,
		"a canister fills it past the old full (%d); without the pouch it's cut back to full (%d)" % [filled, special.pool])
	await reset()


# --- Behaviours -------------------------------------------------------------------------------------

func _behaviours() -> void:
	section("Bullet behaviours from relics on a realistic gun: bounce, ghost, statuses, twin, triggers on hit and kill")
	await hold_gun("ak_74n", "ammo_545_ps")
	# Rubber Bullets: a round off a wall once.
	wall(Vector3(0, 0, -4), Vector3(6, 3, 0.5))
	await physics_frame
	relics(["rubber_bullets"])
	pull()
	var shot: RefCounted = newest()
	await ticks_until(func() -> bool: return shot.ended or shot.bounced > 0, 60)
	check(shot.bounced == 1 and not shot.ended and shot.direction.z > 0.0, "Rubber Bullets: an AK round bounces off a wall")
	await reset()
	# Ghost Rounds: through cover, not through walls.
	var behind: Node = sponge(Vector3(0, 0, -7))
	cover(Vector3(0, 0, -3.5), Vector3(4, 2.5, 0.8))
	await physics_frame
	pull()
	shot = newest()
	await ticks_until(func() -> bool: return shot.ended, 60)
	check(shot.hit == null, "without Ghost Rounds concrete cover stops the round")
	relics(["ghost_rounds"])
	pull()
	shot = newest()
	await ticks_until(func() -> bool: return shot.ended, 60)
	check(shot.hit == behind, "Ghost Rounds: through the cover into the enemy behind it")
	await reset()
	behind = sponge(Vector3(0, 0, -7))
	wall(Vector3(0, 0, -3.5), Vector3(4, 3, 0.8))
	await physics_frame
	relics(["ghost_rounds"])
	pull()
	shot = newest()
	await ticks_until(func() -> bool: return shot.ended, 60)
	check(shot.hit == null, "...never through a wall")
	await reset()
	# Hot Lead on a realistic gun: its round carries the burn chance; hits set enemies burning, seeded.
	var target: Node = sponge(Vector3(0, 0, -5))
	await physics_frame
	relics(["hot_lead"])
	pull()
	shot = newest()
	check(is_equal_approx(float(shot.fx.get("status", {}).get("burn", 0.0)), 0.15), "Hot Lead: an AK round carries a 15% burn chance")
	var burned := false
	for i in 40:
		player.weapon.rounds = 30
		pull()
		var each: RefCounted = newest()
		await ticks_until(func() -> bool: return each.ended, 30)
		burned = burned or target.statuses.has("burn")
	check(burned, "...and within 40 hits the enemy burns")
	await reset()
	# Twin Barrel Charm: a second round a shot, 60% of the damage, a little off the first.
	relics(["twin_barrel_charm"])
	pull()
	var pair: Array = projectiles.live()
	check(pair.size() == 2 and near(pair[1].damage, pair[0].damage * 0.6) and pair[0].direction.angle_to(pair[1].direction) > deg_to_rad(2.0),
		"Twin Barrel Charm: one pull, two rounds, the second at 60%% (%.1f, %.1f)" % [pair[0].damage, pair[1].damage if pair.size() > 1 else 0.0])
	await reset()
	# On hit and on kill on a realistic gun.
	relics(["vampire_fang", "rabbit_foot", "blood_bank_card"])
	player.health.hp[3] = 10.0
	var before: float = hp(player)
	sponge(Vector3(0, 0, -5))
	await physics_frame
	pull()
	shot = newest()
	await ticks_until(func() -> bool: return shot.ended, 60)
	check(near(hp(player) - before, 1.0), "Vampire Fang: a hit heals 1 HP")
	await reset()
	relics(["vampire_fang", "rabbit_foot", "blood_bank_card"])
	player.health.hp[3] = 10.0
	before = hp(player)
	gs.roubles = 0
	frail(Vector3(0, 0, -5))
	await physics_frame
	pull()
	shot = newest()
	await ticks_until(func() -> bool: return shot.ended, 60)
	check(shot.hit != null and shot.hit.is_dead and gs.roubles == 150 and near(hp(player) - before, 7.0),
		"a kill: Rabbit's Foot pays RUB 150 (%d), Blood Bank Card heals 6 (and the hit 1: +%.0f)" % [gs.roubles, hp(player) - before])
	gs.roubles = 0
	await reset()


func _synergy_behaviours() -> void:
	section("The pack's synergies on real rounds: Storm Chaser, Wildfire, Absolute Zero, Pinball Wizard, Phantom, Double Trouble, Deadeye, Matrix, Golden Hour, Speed Demon, Spin Doctor")
	# Chains: Thunder Jar's 1 jump on an AK, 2 with Battery Pack; Storm Chaser (the Shock Revolver's 1 + the
	# pack's 1 + the synergy's 2): 4.
	var jumps := []
	for bar: Array in [["thunder_jar"], ["thunder_jar", "battery_pack"]]:
		await hold_gun("ak_74n", "ammo_545_ps")
		relics(bar)
		var line: Array = []
		for i in 6:
			line.append(sponge(Vector3(i * 3.0, 0, -5)))
		await physics_frame
		pull()
		var shot: RefCounted = newest()
		await ticks_until(func() -> bool: return shot.ended, 60)
		await physics_frame
		jumps.append(line.filter(func(actor: Node) -> bool: return hp(actor) < 100000.0 * actor.health.hp.size() - 0.01).size())
		await reset()
	check(jumps[0] == 2 and jumps[1] == 3, "Thunder Jar's chain on an AK reaches 1 more enemy, with Battery Pack 2 more (%s hit)" % [jumps])
	await hold("shock_revolver")
	relics(["battery_pack"])
	check("storm_chaser" in player.relics.active and int(player.weapon.effects.chain.count) == 4, "Storm Chaser: the chain jumps to 4 enemies (count %d)" % int(player.weapon.effects.chain.count))
	var line2: Array = []
	for i in 6:
		line2.append(sponge(Vector3(i * 3.0, 0, -5)))
	await physics_frame
	var storm: RefCounted = shoot(Vector3(0, 0, -1), player.weapon.effects)
	await ticks_until(func() -> bool: return storm.ended, 60)
	await physics_frame
	var struck: int = line2.filter(func(actor: Node) -> bool: return hp(actor) < 100000.0 * actor.health.hp.size() - 0.01).size()
	check(struck == 5, "...on real rounds: the target and 4 more (%d hit)" % struck)
	await reset()
	# Wildfire: the Flare Pistol + Hot Lead: fire spreads 3 m, burns deal 30% more.
	await hold("flare_pistol")
	relics(["hot_lead"])
	check("wildfire" in player.relics.applying() and near(player.relic_stat("burn_damage"), 0.3), "Wildfire applies with the Flare Pistol in hand: +30% fire damage")
	var lit: Node = sponge(Vector3(0, 0, -5))
	var close: Node = sponge(Vector3(2.0, 0, -5))
	var far: Node = sponge(Vector3(6.0, 0, -5))
	await physics_frame
	var flare: RefCounted = shoot(Vector3(0, 0, -1), player.weapon.effects)
	await ticks_until(func() -> bool: return flare.ended, 60)
	check(lit.statuses.has("burn") and close.statuses.has("burn") and not far.statuses.has("burn"), "...a burning hit spreads the fire to an enemy 2 m away, not 6 m")
	await reset()
	# Absolute Zero: a frozen enemy killed shatters, 25 to enemies within 3 m.
	await hold("frost_carbine")
	relics(["ice_pack"])
	var frozen: Node = frail(Vector3(0, 0, -5))
	var beside: Node = sponge(Vector3(2.0, 0, -5))
	var away: Node = sponge(Vector3(5.0, 0, -5))
	await physics_frame
	frozen.statuses.apply("chill", 5, player)
	check(frozen.statuses.has("freeze"), "(5 chill stacks freeze it)")
	var full: float = hp(beside)
	var ice: RefCounted = shoot(Vector3(0, 0, -1), player.weapon.effects)
	await ticks_until(func() -> bool: return ice.ended, 60)
	check(frozen.is_dead and near(full - hp(beside), 25.0) and near(hp(away), full), "Absolute Zero: it shatters, 25 to the enemy 2 m away (−%.0f), none at 5 m" % (full - hp(beside)))
	await reset()
	# Pinball Wizard: bounces are free for its first second of flight, +25% damage each.
	await hold("bouncer_smg")
	relics(["rubber_bullets"])
	wall(Vector3(0, 0, -1.6), Vector3(8, 3, 0.4))
	wall(Vector3(0, 0, 1.6), Vector3(8, 3, 0.4))
	await physics_frame
	var pinball: RefCounted = shoot(Vector3(0, 0, -1), player.weapon.effects)
	var start: float = pinball.damage
	await wait(0.8)
	check("pinball_wizard" in player.relics.applying() and pinball.bounced > 3 and not pinball.ended and near(pinball.damage, start * (1.0 + 0.25 * pinball.bounced), 0.01),
		"Pinball Wizard: %d bounces in its first second of flight (3 without it), each +25%% damage (×%.2f)" % [pinball.bounced, pinball.damage / start])
	await reset()
	# Phantom: the Ricochet Sniper's ricochets go through walls.
	for with_relic in [false, true]:
		await hold("ricochet_sniper")
		relics(["ghost_rounds"] if with_relic else [])
		var first: Node = frail(Vector3(0, 0, -5))
		var hidden: Node = sponge(Vector3(6, 0, -5))
		wall(Vector3(3, 0, -5), Vector3(0.6, 3, 4))
		await physics_frame
		await physics_frame
		var full_hidden: float = hp(hidden)
		var shot: RefCounted = shoot(Vector3(0, 0, -1), player.weapon.effects)
		await ticks_until(func() -> bool: return shot.ended, 90)
		check(first.is_dead and (hp(hidden) < full_hidden) == with_relic,
			"Phantom: %s" % ("with Ghost Rounds the ricochet goes through the wall into the enemy behind it" if with_relic else "(without it the wall stops the ricochet)"))
		await reset()
	# Double Trouble: Twin Barrel Charm + any shotgun: pellets doubled.
	await hold_gun("warden_870", "ammo_12ga_buck")
	pull()
	var single: int = projectiles.live_count()
	projectiles.clear()
	relics(["twin_barrel_charm"])
	pull()
	check("double_trouble" in player.relics.applying() and projectiles.live_count() == single * 2 + 1,
		"Double Trouble: a shotgun's %d pellets doubled (and the charm's twin: %d rounds)" % [single, projectiles.live_count()])
	await reset()
	# Deadeye: the Railgun charges twice as fast and crits for double.
	await hold("railgun_prototype")
	var weapon: Node = player.weapon
	weapon.charge_up(0.6)
	var half: float = weapon.charge_level
	weapon.charge_level = 1.0
	steady(weapon)
	weapon.pull_trigger(player, origin(), origin() + Vector3.FORWARD * 10.0, 0.0)
	var plain: float = newest().damage
	projectiles.clear()
	relics(["scope_polisher"])
	weapon.charge_level = 0.0
	weapon.charge_up(0.6)
	var fast: float = weapon.charge_level
	steady(weapon)
	weapon.charge_level = 1.0
	weapon.pull_trigger(player, origin(), origin() + Vector3.FORWARD * 10.0, 0.0)
	check(near(half, 0.5, 0.02) and near(fast, 1.0) and near(newest().damage, plain * 2.0),
		"Deadeye: charged in 0.6 s, not 1.2 (%.2f, then %.2f), and a crit for double (%.0f → %.0f)" % [half, fast, plain, newest().damage])
	await reset()
	# Matrix: the Time-Slip Pistol's slow-mo lasts twice as long, +25% damage during it.
	await hold("time_slip_pistol")
	relics(["bullet_time_watch"])
	frail(Vector3(0, 0, -5))
	await physics_frame
	var slip: RefCounted = shoot(Vector3(0, 0, -1), player.weapon.effects)
	await ticks_until(func() -> bool: return slip.ended, 60)
	root.get_node("CombatFx").end_hit_stop()
	check(near(projectiles.slow_left, 4.0, 0.05), "Matrix: a kill's slow-mo lasts %.1f s (2 without it)" % projectiles.slow_left)
	pull()
	var slowed: float = newest().damage
	projectiles.slow_left = 0.0
	pull()
	check(near(slowed, newest().damage * 1.25), "...and rounds deal 25%% more during it (%.1f → %.1f)" % [newest().damage, slowed])
	await reset()
	# Golden Hour: the Gold Rush Rifle + Gold Tooth: kill money doubled, +20% damage.
	await hold("gold_rush_rifle")
	pull()
	var gold_base: float = newest().damage
	projectiles.clear()
	relics(["gold_tooth"])
	pull()
	var gold_more: float = newest().damage
	projectiles.clear()
	gs.roubles = 0
	frail(Vector3(0, 0, -5))
	await physics_frame
	var rich: RefCounted = shoot(Vector3(0, 0, -1), player.weapon.effects)
	await ticks_until(func() -> bool: return rich.ended, 60)
	check(gs.roubles == 5000 and near(gold_more, gold_base * 1.2), "Golden Hour: a kill pays RUB 5,000, not 2,500 (%d), +20%% damage" % gs.roubles)
	gs.roubles = 0
	await reset()
	# Speed Demon: two relics, no gun needed.
	await hold_gun("ak_74n", "ammo_545_ps")
	relics(["running_shoes", "coffee_thermos"])
	check("speed_demon" in player.relics.applying() and near(player.relic_stat("move_speed"), 0.28) and near(player.relic_stat("fire_rate"), 0.15),
		"Speed Demon: +20% move (with the shoes' 8%: 28%) and +15% fire rate, any gun in hand")
	await reset()
	# Spin Doctor: the Golden 360 + Roll Master: two rolls make a 360.
	await hold("golden_360")
	relics(["roll_master"])
	player.stamina = player.stamina_cap()
	player.try_roll(Vector3.RIGHT)
	await wait(1.0)
	var after_one: float = player.trick_window_left
	player.stamina = player.stamina_cap()
	player.try_roll(Vector3.LEFT)
	await physics_frame
	check(is_zero_approx(after_one) and player.trick_window_left > 0.0, "Spin Doctor: a roll is half a spin: the second roll opens the TRICK SHOT window")
	await reset()


# --- Triggers --------------------------------------------------------------------------------------

func _triggers() -> void:
	section("Triggers: on roll, on dodge (once a roll), room clear, descend")
	await hold_gun("ak_74n", "ammo_545_ps")
	relics(["roll_master"])
	var near_one: Node = sponge(Vector3(1.5, 0, -1.0))
	var far_one: Node = sponge(Vector3(0, 0, -6.0))
	await physics_frame
	var full: float = hp(near_one)
	player.stamina = player.stamina_cap()
	player.try_roll(Vector3.FORWARD)
	await physics_frame
	check(near(full - hp(near_one), 25.0) and near(hp(far_one), full), "Roll Master: a roll's shockwave deals 25 within 3 m (−%.0f), none at 6 m" % (full - hp(near_one)))
	await wait(1.0)
	await reset()
	# On dodge: two rounds through one roll's i-frames: Second Wind Inhaler gives 30 stamina once, the watch slows time.
	relics(["second_wind_inhaler", "bullet_time_watch"])
	var shooter: Node = dummy(Vector3(0, 0, -6))
	await physics_frame
	player.stamina = 50.0  # Room for the 30 back.
	player.try_roll(Vector3.RIGHT)
	var rolled: float = player.stamina
	for i in 2:  # Fired from just in front (rounds fly at a visible speed: from 6 m they'd come after the i-frames).
		var at: Vector3 = player.chest_point() + Vector3(0.0, 0.0, -0.7 - i * 0.2)
		projectiles.fire(shooter, at, Vector3.BACK, db.get_item("ammo_545_ps"), at, null, 1.0, false)
	await ticks_until(func() -> bool: return projectiles.is_slowed(), 20)
	await physics_frame
	check(projectiles.is_slowed() and player.stamina - rolled >= 29.0 and player.stamina - rolled < 45.0,
		"dodging rounds in a roll: the Bullet Time Watch slows time, Second Wind gives 30 stamina once (+%.0f)" % (player.stamina - rolled))
	await wait(1.0)
	await reset()
	relics(["bandage_roll", "phoenix_feather", "lucky_coin"])
	player.health.hp[3] = 5.0
	player.health.hp[4] = 5.0
	var before: float = hp(player)
	gs.roubles = 0
	player.on_room_cleared()
	check(near(hp(player) - before, 10.0) and gs.roubles == 500, "a room cleared: Bandage Roll heals 10 (+%.0f), Lucky Coin pays RUB 500" % (hp(player) - before))
	before = hp(player)
	player.on_descend()
	check(near(hp(player) - before, 30.0), "going down a floor: Phoenix Feather heals 30 (+%.0f)" % (hp(player) - before))
	gs.roubles = 0
	await reset()


# --- Armor -----------------------------------------------------------------------------------------

func _armor() -> void:
	section("Armor: Steel Plate Insert's free hit, Kevlar Patch's slower wear")
	await hold_gun("ak_74n", "ammo_545_ps")
	var vest: RefCounted = item("paca_armor")
	player.inventory.equip("armor", vest)
	await physics_frame
	var shooter: Node = dummy(Vector3(0, 0, -6))
	await physics_frame
	var losses := []
	for bar: Array in [[], ["steel_plate_insert"], ["kevlar_patch"]]:
		relics(bar)
		player._armor_hits.clear()
		vest.durability = vest.max_durability
		var info := {"penetration": 30.0, "armor_damage": 60.0}
		var first: float = vest.durability
		player.take_hit(20.0, shooter, player.chest_point(), info)
		var one: float = first - vest.durability
		var second: float = vest.durability
		player.take_hit(20.0, shooter, player.chest_point(), info)
		losses.append([one, second - vest.durability])
		player.health.heal_all()
	check(losses[0][0] > 0.0 and is_zero_approx(losses[1][0]) and near(losses[1][1], losses[0][1], 0.02),
		"Steel Plate Insert: the first hit on the vest this floor doesn't wear it, the next does (%.2f, %.2f)" % losses[1])
	check(near(losses[2][0], losses[0][0] * 0.9, 0.02), "Kevlar Patch: 10%% less wear (%.2f → %.2f)" % [losses[0][0], losses[2][0]])
	await reset()


# --- Held, applies, popup, Codex, hover ---------------------------------------------------------------

func _held() -> void:
	section("Held: the weapon slots and the bar; a gun synergy applies with its gun in hand; the popup, the chips, the Codex")
	await hold_gun("ak_74n", "ammo_545_ps")
	var flare: RefCounted = item("flare_pistol")
	player.inventory.add(flare)
	await physics_frame
	var popups: Array = []
	player.synergy_found.connect(func(id: String) -> void: popups.append(id))
	relics(["hot_lead"])
	check(not "wildfire" in player.relics.active and popups.is_empty(), "the Flare Pistol in the backpack isn't held: no Wildfire")
	var hud: Node = load("res://ui/hud.tscn").instantiate()
	hud.player = player
	arena.add_child(hud)
	await physics_frame
	skills.in_raid = false
	player.inventory.holder_of(flare).remove(flare)
	player.inventory.equip("pistol", flare)
	await physics_frame
	check("wildfire" in player.relics.active and popups == ["wildfire"], "in the pistol slot it's held: Wildfire turns active, the popup fires once")
	check(hud.synergy_banner_text() == "SYNERGY!  WILDFIRE", "the HUD shows %s" % hud.synergy_banner_text())
	var view: Node = hud.find_child("RelicBar", true, false)
	await frames(2)
	var chips: Array = view.chips() if view else []
	check(chips.size() == 1 and chips[0].name == "Synergy_wildfire" and chips[0].modulate.a < 1.0, "the HUD's Relic bar shows its chip, dimmed: the AK is in hand")
	check(not "wildfire" in player.relics.applying() and is_zero_approx(player.relic_stat("burn_damage")), "...so its bonus doesn't apply")
	var ak: RefCounted = player.inventory.unequip("primary")  # The gun in hand is the first weapon slot filled.
	player.inventory.changed.emit()
	await frames(3)
	check(ak != null and "wildfire" in player.relics.applying() and near(player.relic_stat("burn_damage"), 0.3), "the Flare Pistol in hand: it applies (+30% burn damage)")
	check(not records.is_found("wildfire"), "outside a raid that counts, the Codex doesn't learn it")
	skills.in_raid = true
	skills.raid_counts = true
	player.relics.clear()
	relics(["hot_lead"])
	check(records.is_found("wildfire") and records.found_count() == 1, "in a raid: Wildfire is in the Codex")
	skills.in_raid = false
	var codex: Node = load("res://scripts/ui/synergy_codex_screen.gd").new()
	root.add_child(codex)
	await frames(2)
	var entries: Array = codex.find_children("Entry_*", "Button", true, false)
	var shown: Array = entries.filter(func(button: Button) -> bool: return button.text != "???")
	codex.show_synergy("wildfire")
	var detail_name: Node = codex.find_child("Name", true, false)
	codex.show_synergy("phantom")
	var hint: Node = codex.find_child("Hint", true, false)
	check(entries.size() == 78 and shown.size() == 1 and shown[0].name == "Entry_wildfire" and codex.find_child("Progress", true, false).text == "1 / 78 found",
		"the Codex: 78 entries, Wildfire in full, the rest ???")
	check(hint != null and hint.text.begins_with("Hint: ") and codex.find_child("Name", true, false).text == "???", "a synergy not found: ??? with its hint (%s)" % (hint.text if hint else "none"))
	codex.queue_free()
	hud.queue_free()
	# The hover highlight's partners.
	var flare_data: Resource = db.get_item("flare_pistol")
	var partners: Array = synergy_table.partners_of_gun(flare_data)
	check(synergy_table.lights_relic("hot_lead", partners) and not synergy_table.lights_gun(flare_data, partners), "hovering the Flare Pistol lights Hot Lead (and not itself)")
	var shotgun_partners: Array = synergy_table.partners_of_relic("twin_barrel_charm")
	check(synergy_table.lights_gun(db.get_item("warden_870"), shotgun_partners) and not synergy_table.lights_gun(db.get_item("ak_74n"), shotgun_partners),
		"hovering the Twin Barrel Charm lights any shotgun, not an AK")
	await reset()


# --- Pick-up ---------------------------------------------------------------------------------------

func _pickup() -> void:
	section("F on a relic: into the bar; with the bar full a swap, nothing lost")
	await hold_gun("ak_74n", "ammo_545_ps")
	var pickup_script: GDScript = load("res://scripts/world/relic_pickup.gd")
	var pickup: Node = pickup_script.drop(arena, "lucky_bullet", Vector3(0.8, 0, 0))
	await wait(0.1)
	check(player.focused_interactable == pickup and pickup.interact_text().contains("Lucky Bullet"), "in reach the HUD offers it: %s" % pickup.interact_text())
	var press := InputEventAction.new()
	press.action = "interact"
	press.pressed = true
	player._unhandled_input(press)
	await physics_frame
	check(player.relics.ids.size() == 1 and player.relics.ids[0] == "lucky_bullet" and not is_instance_valid(pickup), "F takes it into the bar")
	relics(["lucky_bullet", "running_shoes", "extra_pouch", "bandolier", "knee_pads", "grip_tape"])
	pickup = pickup_script.drop(arena, "gold_tooth", Vector3(0.8, 0, 0))
	await wait(0.1)
	player._unhandled_input(press)
	await physics_frame
	var dialog: Node = arena.get_node_or_null("RelicSwapDialog")
	check(dialog != null and paused and dialog.buttons.size() == 6, "a full bar: the swap dialog opens over the paused raid, a button a slot")
	var chosen: bool = dialog.choose(2) if dialog else false
	await physics_frame
	check(chosen and not paused and player.relics.ids[2] == "gold_tooth" and is_instance_valid(pickup) and pickup.relic_id == "extra_pouch",
		"swapped into slot 3: the Extra Pouch lies where the Gold Tooth was")
	pickup.queue_free()
	await reset()


# --- Drops -----------------------------------------------------------------------------------------

func _drops() -> void:
	section("Drops: half of the special drops are relics (relics.json relic_share)")
	var floor_loot: GDScript = load("res://scripts/floors/floor_loot.gd")
	var relics_rolled := 0
	var rarities := {}
	for i in 800:
		var rng := RandomNumberGenerator.new()
		rng.seed = 5000 + i
		var id: String = floor_loot.roll_relic(rng, {"special": {"chance": 1.0, "floor": 10}})
		if id != "":
			relics_rolled += 1
			rarities[relic_table.rarity_of(id)] = true
	check(relics_rolled > 340 and relics_rolled < 460, "of 800 special drops, %d are relics (half: relic_share %.2f)" % [relics_rolled, relic_table.relic_share()])
	check(rarities.size() == 6, "deep down every rarity drops (%s)" % [rarities.keys()])
	var rng2 := RandomNumberGenerator.new()
	rng2.seed = 77
	check(floor_loot.roll_relic(rng2, {}) == "", "no special drop, no relic")


# --- Extraction ------------------------------------------------------------------------------------

func _conversion() -> void:
	section("Extraction: relics to roubles and Drip by rarity, a 5% trophy; death loses them")
	fresh_profile()
	var empty: RefCounted = load(INVENTORY).new()
	var bar := ["lucky_bullet", "gold_tooth", "crown_of_the_deep"]
	var money: int = gs.roubles
	var outcome: RefCounted = outcome_script.settle(outcome_script.Status.SURVIVED, "pmc", empty, 900.0, 0, 0, true, {},
		{"relics": bar, "relic_seed": 1, "floor": 3})
	var expected: int = 5000 + 75000 + 140000
	check(outcome.relic_roubles == expected and gs.roubles - money == expected and int(outcome.drip_parts.relics) == 2 + 25 + 50,
		"extracted with Common, Epic and Legendary relics: RUB %d and %d Drip" % [outcome.relic_roubles, int(outcome.drip_parts.get("relics", 0))])
	check(outcome.drip_text().contains("relics 77"), "the Drip line: %s" % outcome.drip_text())
	var lines: Array = load("res://scripts/ui/raid_result_screen.gd").summary_lines(outcome)
	var relic_rows: Array = lines.filter(func(line: Array) -> bool: return str(line[1]).contains("Lucky Bullet") or str(line[1]).contains("converted"))
	check(relic_rows.size() == 2, "the summary lists each relic and the total (%s)" % [relic_rows.map(func(line: Array) -> String: return line[1])])
	money = gs.roubles
	var dead: RefCounted = outcome_script.settle(outcome_script.Status.KILLED, "pmc", load(INVENTORY).new(), 900.0, 0, 0, true, {}, {"relics": bar, "relic_seed": 1})
	check(dead.relics_lost.size() == 3 and dead.relic_roubles == 0 and gs.roubles == money, "killed: the 3 relics are lost, nothing paid")
	var trophies := 0
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	for i in 2000:
		trophies += conversion.convert_bar(["lucky_bullet"], rng).trophies.size()
	check(trophies > 70 and trophies < 130, "%d trophies in 2,000 extracted relics (5%%)" % trophies)
	var seed_value := 0
	for candidate in 500:
		var trial := RandomNumberGenerator.new()
		trial.seed = candidate
		if not conversion.convert_bar(["ice_pack"], trial).trophies.is_empty():
			seed_value = candidate
			break
	var kept: RefCounted = outcome_script.settle(outcome_script.Status.SURVIVED, "pmc", load(INVENTORY).new(), 900.0, 0, 0, true, {},
		{"relics": ["ice_pack"], "relic_seed": seed_value, "floor": 4})
	var counts: Dictionary = records.trophy_counts()
	check(kept.relic_trophies == ["ice_pack"] and counts.get("ice_pack", 0) == 1 and int(records.trophies()[0].floor) == 4,
		"a trophy roll that hits: an Ice Pack trophy from floor 4 for the Collectors Shelf")


func _gold_tooth() -> void:
	section("Gold Tooth: +25% of container loot found in raid, once, as roubles: no profit to be had")
	fresh_profile()
	var inventory: RefCounted = load(INVENTORY).new()
	var looted: RefCounted = item("wrist_watch")
	looted.fir_pending = true
	looted.from_chest = true
	var off_body: RefCounted = item("wrist_watch")
	off_body.fir_pending = true
	var bought: RefCounted = item("wrist_watch")
	bought.from_chest = true  # Brought in: never found in raid, whatever the mark says.
	bought.brought_in = true
	for each: RefCounted in [looted, off_body, bought]:
		inventory.add(each)
	var selling: GDScript = load("res://scripts/progression/selling.gd")
	var price_before: int = selling.best_resale(looted)
	var money: int = gs.roubles
	var outcome: RefCounted = outcome_script.settle(outcome_script.Status.SURVIVED, "pmc", inventory, 900.0, 0, 0, true, {},
		{"relics": ["gold_tooth"], "chest_value": 0.25, "relic_seed": 3})
	var base: int = looted.data.base_value
	check(outcome.chest_bonus == roundi(base * 0.25) and outcome.chest_loot_value == base, "only the container loot found in raid counts: RUB %d (a quarter of %d)" % [outcome.chest_bonus, base])
	check(gs.roubles - money == outcome.chest_bonus + 75000, "paid with the Gold Tooth's own conversion (RUB %d)" % (gs.roubles - money))
	check(not looted.from_chest and not bought.from_chest and selling.best_resale(looted) == price_before, "the marks are cleared and the watch sells for what it did (RUB %d)" % price_before)
	var again: RefCounted = outcome_script.settle(outcome_script.Status.SURVIVED, "pmc", inventory, 900.0, 0, 0, true, {}, {"relics": [], "chest_value": 0.25})
	check(again.chest_bonus == 0, "the same loot never pays twice")
	var copy: RefCounted = load(ITEM).from_dict(looted.to_dict())
	looted.from_chest = true
	var marked: RefCounted = load(ITEM).from_dict(looted.to_dict())
	check(not copy.from_chest and marked.from_chest, "the mark is saved with the item while the raid goes on")
	var dying: RefCounted = load(INVENTORY).new()
	var lost: RefCounted = item("wrist_watch")
	lost.fir_pending = true
	lost.from_chest = true
	dying.add(lost)
	var killed: RefCounted = outcome_script.settle(outcome_script.Status.KILLED, "pmc", dying, 900.0, 0, 0, true, {}, {"relics": ["gold_tooth"], "chest_value": 0.25})
	check(killed.chest_bonus == 0, "killed: nothing")


# --- Save ------------------------------------------------------------------------------------------

func _save() -> void:
	section("The save: version 27, the Codex and the trophies; a version 26 save loads unchanged")
	check(sm.SAVE_VERSION == 27, "SAVE_VERSION is 27")
	fresh_profile()
	records.discover("deadeye")
	records.discover("matrix")
	records.add_trophy("hot_lead", 2)
	sm.save_game()
	gs.relics = records.blank()
	sm.load_game()
	check(records.is_found("deadeye") and records.is_found("matrix") and records.trophy_counts().get("hot_lead", 0) == 1, "saved and loaded: 2 synergies found, a Hot Lead trophy")
	var old: Dictionary = gs.to_dict()
	old.version = 26
	old.profile.erase("relics")
	var upgraded: Dictionary = sm.upgrade(old)
	var same: Dictionary = old.duplicate(true)
	same.version = sm.SAVE_VERSION
	check(JSON.stringify(upgraded) == JSON.stringify(same), "a version 26 save loads unchanged (only its version stamped 27)")
	gs.from_dict(upgraded)
	check(records.found_count() == 0 and records.trophies().is_empty(), "...with an empty Codex and no trophies")
	sm.delete_save()


# --- The budget --------------------------------------------------------------------------------------

func _budget() -> void:
	var table: GDScript = load("res://scripts/data/projectile_table.gd")
	section("The budget with relics: 400 rounds carrying relic modules (ghost, bounce, home, chain, statuses) cost at most %.1fx plain rounds"
		% table.effects_ratio())
	await hold_gun("ak_74n", "ammo_545_ps")
	for i in 10:
		var angle := i * TAU / 10.0
		var ring: Node = cover(Vector3(cos(angle), 0.0, sin(angle)) * 9.0, Vector3(5.8, 3.0, 0.6))
		ring.rotation.y = -angle + PI / 2.0
		var outer: Node = wall(Vector3(cos(angle), 0.0, sin(angle)) * 13.0, Vector3(8.6, 3.0, 0.6))
		outer.rotation.y = -angle + PI / 2.0
	for i in 8:
		sponge(Vector3(cos(i * TAU / 8.0 + 0.2), 0.0, sin(i * TAU / 8.0 + 0.2)) * 11.0)
	await physics_frame
	await physics_frame
	var budget: int = table.budget()
	var sets := []
	for bar: Array in [["ghost_rounds", "rubber_bullets", "hot_lead"], ["magnet_charm", "kinetic_coil", "thunder_jar"], ["infinity_loop", "static_sock", "venom_vial"],
			["ghost_rounds", "seeker_feather", "battery_pack", "ice_pack"]]:
		var bar_fx: Array = []
		for id: String in bar:
			bar_fx.append(relic_table.get_relic(id).effects)
		sets.append(modules.for_rounds(modules.combine(bar_fx)))
	# Timed against plain rounds in alternate windows (test_base.steady_ticks(), check_effects_cost()):
	# each window starts from none and fires again as rounds stop, so every tick carries all 400.
	var plain := [modules.for_rounds(modules.combine([]))]
	var with_relics: Array = []
	var bare: Array = []
	var fewest := budget
	for w in BUDGET_WINDOWS * 2:
		var relics_on := w % 2 == 0
		var kind: Array = sets if relics_on else plain
		projectiles.clear()
		var fire := func(fired: int) -> void:  # Fired again as rounds stop, so every tick carries all 400.
			var shot: RefCounted = shoot(Vector3.FORWARD.rotated(Vector3.UP, fired * 2.39996), kind[fired % kind.size()])
			shot.reach = 400.0
		var window: Dictionary = await steady_ticks(projectiles, budget, fire)
		if relics_on:
			with_relics.append(window.ticks)
			fewest = mini(fewest, window.fewest)
		else:
			bare.append(window.ticks)
	check(fewest >= budget / 2, "at least %d relic rounds in flight after every tick timed (of %d, the rest fired again before the next)" % [fewest, budget])
	check_effects_cost(with_relics, bare, table.effects_ratio(), "400 relic rounds")
	await reset()
	for child in arena.get_children():
		if child.name == "Wall":
			child.queue_free()
	await physics_frame



# --- A floor ---------------------------------------------------------------------------------------

func _floor() -> void:
	section("On a floor: the Extraction Compass shows the map, a cleared room fires on_room_clear, containers mark their loot")
	if player and is_instance_valid(player):
		player.queue_free()
	arena.queue_free()
	await physics_frame
	fresh_profile()
	gs.raid = {"seed": 4242, "floor": 2, "floor_side": "pmc"}
	var level: Node = load("res://maps/floor.tscn").instantiate()
	root.add_child(level)
	current_scene = level
	await physics_frame
	await physics_frame
	var floor_player: Node = level.get_tree().get_first_node_in_group("player")
	for bot in level.get_tree().get_nodes_in_group("bots"):
		bot.ai_enabled = false
	var hidden_before: int = level.rooms.filter(func(room: Node) -> bool: return not room.seen and room.type() != "secret").size()
	floor_player.relics.add("extraction_compass")
	var unseen: Array = level.rooms.filter(func(room: Node) -> bool: return not room.seen and room.type() != "secret")
	var secrets: Array = level.rooms.filter(func(room: Node) -> bool: return room.type() == "secret")
	check(hidden_before > 0 and unseen.is_empty() and secrets.all(func(room: Node) -> bool: return not room.seen),
		"the Extraction Compass: %d rooms not seen yet shown on the map (the loot rooms too), the secret ones not" % hidden_before)
	floor_player.relics.add("lucky_coin")
	gs.roubles = 0
	level.rooms[1].cleared_room.emit()
	check(gs.roubles == 500, "a floor room cleared: Lucky Coin pays RUB 500")
	var marked := 0
	var boxed := 0
	for box in level.find_children("Box_*", "Node3D", true, false):
		if box.get("grid") and box.grid:
			for each: RefCounted in box.grid.all_items():
				boxed += 1
				if each.from_chest:
					marked += 1
	check(boxed > 0 and marked == boxed, "every item rolled into a container is marked as from one (%d of %d)" % [marked, boxed])
	level.queue_free()
	await physics_frame
