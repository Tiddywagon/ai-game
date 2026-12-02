class_name BossSpawn
extends Node3D
## Where a map's boss (DESIGN.md §4.3, data/config/bosses.json: BossTable) may turn up. At raid start
## it rolls the boss's chance (35%; seeded by the raid; GameState.raid "boss": true or false forces it,
## and "guards" the number of guards: what the hideout's Security scouted)
## and if it comes up, the boss stands here with 2-4 guards at its Marker3D children (its haunt, which
## the boss then wanders, the guards staying with it). Boss and guards are a squad (Squad, the guards in
## a ring around the boss): they share targets and push as a group (Bot), and raid events don't pull
## them away from here, nor a fight they hear farther than their profile's haunt_radius from here
## (Bot.near_haunt()). Their roles (Bot.role "boss" and "guard") make them worth 1,000 and 250 XP and
## keep them in the raid; if the boss falls a guard leads the rest. The boss is tougher
## (data/bots/boss.tres; guards: guard.tres), wears class 5-6 armor (guards 4-5) and always carries its
## unique and Epic or Legendary loot (BossTable.add_boss_loot()). Place it before the RaidController,
## so the player's spawn keeps away from the squad. A generated floor's boss room (DESIGN.md §5.3) has
## the boss `always`, `guard_count` guards and health scaled by depth (`health_scale`, on the boss and
## its guards), all from floors.json's scaling row; its rolls seeded by `spawn_seed`.

const BOT_SCENE := preload("res://scenes/actors/bot.tscn")
const BOSS_PROFILE := preload("res://data/bots/boss.tres")
const GUARD_PROFILE := preload("res://data/bots/guard.tres")

## The theme (or a fixed map, for its theme) whose boss this is ("": the raid's theme, else its map).
@export var map_id := ""
## Always there (a floor's boss), whatever the chance.
@export var always := false
## How many guards (-1: rolled from the boss's entry).
@export var guard_count := -1
## Multiplies the boss's and guards' health.
@export var health_scale := 1.0
## Seeds its rolls when not 0 (a floor's: from the run's seed and the floor).
@export var spawn_seed := 0
## Items the boss carries on top of its loot (a floor boss's key drop: FloorLoot.boss_keys()), put in
## first so they always fit; listed last in boss_loot.
@export var extra_loot: PackedStringArray = []

## This raid's boss and guards (null and empty if the boss didn't show), its entry, and the guaranteed
## loot it carries (its unique first).
var boss: Bot
var guards: Array[Bot] = []
var entry := {}
var boss_loot: Array[ItemInstance] = []


func _enter_tree() -> void:
	add_to_group("boss_spawns")


func _ready() -> void:
	entry = BossTable.for_place(boss_map())
	if entry.is_empty():
		return
	var rng := RandomNumberGenerator.new()
	if spawn_seed != 0:
		rng.seed = spawn_seed
	elif GameState.raid.has("seed"):
		rng.seed = hash([int(GameState.raid.seed), "boss", boss_map()])
	else:
		rng.randomize()
	var roll := rng.randf()
	var forced: Variant = GameState.raid.get("boss")
	if always or (forced == null and roll < BossTable.chance(entry)) or (forced != null and bool(forced)):
		spawn(rng)


func boss_map() -> String:
	if map_id != "":
		return map_id
	return str(GameState.raid.get("theme", GameState.raid.get("map", "test_yard")))


## Puts the boss here and its guards at the haunt points (in turn). Returns the squad, boss first.
func spawn(rng: RandomNumberGenerator) -> Array[Bot]:
	var squad: Array[Bot] = []
	boss = _make(BOSS_PROFILE, str(entry.name), BossTable.kit(entry.boss, rng), Vector3.ZERO)
	boss.role = &"boss"
	var extras: Array[ItemInstance] = []
	for id in extra_loot:
		var extra := ItemInstance.create(id)
		if extra and boss.inventory.add(extra):
			extras.append(extra)
	boss_loot = BossTable.add_boss_loot(boss.inventory, entry, rng)
	boss_loot.append_array(extras)
	boss.wander_points = haunt()
	squad.append(boss)
	var spots := haunt().slice(1)
	var count := rng.randi_range(int(entry.guards[0]), int(entry.guards[1]))
	if guard_count >= 0:
		count = guard_count
	elif GameState.raid.has("guards"):  # Scouted by the hideout's Security (Hideout.scout()).
		count = clampi(int(GameState.raid.guards), int(entry.guards[0]), int(entry.guards[1]))
	for i in count:
		var at: Vector3 = to_local(spots[i % spots.size()]) if not spots.is_empty() else Vector3(cos(TAU * i / count), 0, sin(TAU * i / count)) * 2.0
		at += Vector3(rng.randf_range(-0.4, 0.4), 0.0, rng.randf_range(-0.4, 0.4))
		var guard := _make(GUARD_PROFILE, str(entry.guard_name), BossTable.kit(entry.guard, rng), at)
		guard.name = "Guard%d" % (i + 1)
		guard.role = &"guard"
		guards.append(guard)
		squad.append(guard)
	var group := Squad.new(squad)
	group.formation = Squad.Formation.RING
	group.spacing = Bot.BOSS_SPACING
	group.tolerance = Bot.ESCORT_DISTANCE
	group.catch_up = Bot.BOSS_CATCH_UP
	return squad


## Where the boss roams: its Marker3D children (world positions), and here.
func haunt() -> PackedVector3Array:
	var points := PackedVector3Array([global_position])
	for child in get_children():
		if child is Marker3D:
			points.append(child.global_position)
	return points


func _make(profile: BotProfile, title: String, kit: Inventory, at: Vector3) -> Bot:
	var bot: Bot = BOT_SCENE.instantiate()
	bot.name = "Boss"
	if not is_equal_approx(health_scale, 1.0):
		profile = profile.duplicate()
		profile.health_multiplier *= health_scale
	bot.profile = profile
	bot.title = title
	bot.inventory = kit
	bot.boss_spawn = self
	bot.position = at
	add_child(bot)
	return bot
