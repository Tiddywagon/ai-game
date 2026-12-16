class_name RoomFight
extends Node
## A Combat room's fight (DESIGN.md §5.2, plan E22b; numbers in combat_rooms.json, CombatRooms). Its
## enemies don't wait in it: walking in (FloorRoom LOCK_MARGIN in from its walls) with any to fight, the
## doors slam shut (Door.hold() at the slam's speed: "Locked: clear the room first") with the slam sound and
## a camera shake, a glowing marker shows on the floor where each enemy will appear (SpawnWarning; spread
## over the room's enemy spots, with more on its clear cross where it has fewer than enemies, never within
## keep_away of you: those go to its farther spots, in turn) and
## after markers seconds they appear there (ScavZone.wake()). The doors open when every enemy in it is dead: the cleared sound and a
## ROOM CLEARED banner, the room is cleared (FloorRoom.cleared_room: its teleporter, on_room_clear relics)
## and it may drop a reward at its centre (RoomRewards: rolled from the room's seed; a beaten trial's
## always, with a bonus chest).
## Its trial (the plan's "trial": CombatRooms) shows its rule on the HUD as the doors slam and in the trial
## bar while they're shut: timed (clear it within the seconds, the timer counting down; out of time, no
## reward at all), no reloading (Weapon.reload_lock while the doors are shut; a special weapon's pool is its
## magazine, so it still reloads) or ambush (a second wave of the room's size, the plan's ambush_wave, comes
## gap seconds after the first is dead, with its own markers). Clearing the room beats it.

signal slammed
## Markers are up where wave `number`'s enemies will appear (`points`, world).
signal wave_coming(number: int, points: Array)
signal wave_started(number: int, bots: Array)
signal finished(beaten: bool)

enum Phase { IDLE, WARNING, FIGHTING, BETWEEN, DONE }

const HOLD_REASON := "Locked: clear the room first"
const RELOAD_LOCK := "the no-reloading trial is on"
const TRIAL_COLOR := Color(1.0, 0.62, 0.2)
const FAILED_COLOR := Color(1.0, 0.35, 0.3)
## Metres the bonus chest stands from the reward.
const BONUS_OFFSET := 1.4
## Where _add_spots() looks round each cell's middle, × markers "spread": the middle, along the clear cross,
## then the diagonals.
const SPREAD_STEPS: Array[Vector3] = [Vector3.ZERO, Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1),
	Vector3(1, 0, 1), Vector3(-1, 0, 1), Vector3(1, 0, -1), Vector3(-1, 0, -1)]
## Metres an extra spawn spot keeps from the room's hazards (_add_spots()).
const HAZARD_GAP := 0.6

var level: FloorLevel
var room: FloorRoom
var phase := Phase.IDLE
var wave := 0
var waves := 1
## The room's trial ("" for none, "timed", "no_reload", "ambush") and how it went: "" (not yet), "on",
## "beaten" or "failed" (out of time).
var trial := ""
var trial_state := ""
var time_limit := 0.0
var time_left := 0.0
## The markers glowing now.
var warnings: Array[SpawnWarning] = []
## The reward's roll (RoomRewards.roll(): {} until the room is cleared) and what it dropped.
var reward := {}
var rewards: Array[Node3D] = []

var _timer := 0.0
var _spread := false
var _pending: Array[ScavZone] = []
var _player: Player
var _bar_text := ""


func _ready() -> void:
	trial = str(room.room.get("trial", ""))


## True from the slam until the doors open (markers, enemies, an ambush's wait).
func is_on() -> bool:
	return phase in [Phase.WARNING, Phase.FIGHTING, Phase.BETWEEN]


## FloorRoom's check (every FloorRoom.CHECK seconds) with you at `at`.
func check(at: Vector3) -> void:
	match phase:
		Phase.IDLE:
			if not room.contains(at, FloorRoom.LOCK_MARGIN):
				return
			if _dormant().is_empty() and room.enemies_alive(true).is_empty():
				if room.enemies_alive().is_empty():  # Nothing left to fight (they died elsewhere): cleared as you come in.
					_finish(false)
				return
			start()
		Phase.FIGHTING:
			if room.enemies_alive(true).is_empty():
				if wave < waves:
					_between()
				else:
					_finish(true)


## The doors slam and the first wave's markers come up (or, if its enemies are already here, the fight is on).
func start() -> void:
	if phase != Phase.IDLE:
		return
	_player = level.player_node()
	wave = 1
	waves = 2 if trial == "ambush" else 1
	room.lock(PmcAi.number(CombatRooms.slam(), "seconds", 0.12))
	CombatFx.shake(PmcAi.number(CombatRooms.slam(), "shake", 0.45))
	_play(CombatRooms.sound("slam"))
	slammed.emit()
	_start_trial()
	_warn(_dormant())


func _physics_process(delta: float) -> void:
	match phase:
		Phase.WARNING:
			_timer -= delta
			if _timer <= 0.0:
				_appear()
		Phase.BETWEEN:
			_timer -= delta
			if _timer <= 0.0:
				wave += 1
				_warn(_ambush_zones())
	if trial == "timed" and trial_state == "on" and is_on():
		time_left = maxf(time_left - delta, 0.0)
		if time_left <= 0.0:
			trial_state = "failed"
			_announce("TIME'S UP", "No reward from this room", FAILED_COLOR)
	_update_bar()


## The zones of the room that haven't spawned yet.
func _dormant() -> Array[ScavZone]:
	var result: Array[ScavZone] = []
	for zone in room.zones:
		if zone.dormant and zone.count > 0:
			result.append(zone)
	return result


## Markers where `zones`' enemies will appear (none within keep_away of you), for markers seconds.
func _warn(zones: Array[ScavZone]) -> void:
	_pending = zones
	if zones.is_empty():
		phase = Phase.FIGHTING
		wave_started.emit(wave, room.enemies_alive(true))
		return
	var away := _player.global_position if _player and is_instance_valid(_player) else Vector3.INF
	var marks := CombatRooms.markers()
	_add_spots(zones, away, PmcAi.number(marks, "keep_away", 3.0))
	var points: Array[Vector3] = []
	var taken: Array[Vector3] = []
	for zone in zones:
		zone.avoid = away
		zone.avoid_radius = PmcAi.number(marks, "keep_away", 3.0)
		zone.avoid_turn = points.size()
		zone.taken = taken.duplicate()
		var starts := zone.starts()
		taken.append_array(zone.chosen)
		for point in starts:
			var warning := SpawnWarning.new()
			warning.name = "SpawnWarning%d_%d" % [room.id(), warnings.size()]
			warning.seconds = CombatRooms.marker_seconds()
			warning.radius = PmcAi.number(marks, "radius", 0.55)
			warning.color = CombatRooms.marker_color()
			warning.position = point
			room.get_parent().add_child(warning)
			warnings.append(warning)
			points.append(point)
	_timer = CombatRooms.marker_seconds()
	phase = Phase.WARNING
	wave_coming.emit(wave, points)


## Gives the room spots enough for `zones`' enemies, once: where it has fewer Enemy markers beyond
## `keep_away` of you (at `away`) than they are, spots round each of its cells' middles (the middle, and
## markers "spread" metres from it along its clear cross and on the diagonals) that stand on the navigation
## mesh (so never in cover) at floor or deck height inside the room, beyond keep_away of you and at least
## "spread_gap" from its other spots and its teleporter pad, the farthest from the rest first, until there
## are enough or none is left. They join the room's enemy_points (an ambush's second wave uses them too)
## and each zone's markers, so the markers don't stack on a template with one or two Enemy markers. A spot
## in (or within HAZARD_GAP of) one of the room's hazards is never used (DESIGN.md §5.2).
func _add_spots(zones: Array[ScavZone], away: Vector3, keep_away: float) -> void:
	var need := 0
	for zone in zones:
		need += zone.count
	var have := room.enemy_points.filter(func(point: Vector3) -> bool: return away == Vector3.INF or _flat(point - away) >= keep_away).size()
	if _spread or have >= need:
		return
	_spread = true
	var map := level.get_world_3d().navigation_map
	if NavigationServer3D.map_get_iteration_id(map) == 0:
		return
	var marks := CombatRooms.markers()
	var offset := PmcAi.number(marks, "spread", 2.6)
	var gap := PmcAi.number(marks, "spread_gap", 2.0)
	var top := PmcAi.number(FloorConfig.levels(), "max_height", 0.6) + 0.2
	var candidates: Array[Vector3] = []
	for at: Vector2i in room.room.cells:
		var middle := level.plan.cell_centre(at)
		for step: Vector3 in SPREAD_STEPS:
			var spot := middle + step * offset
			var on_mesh := NavigationServer3D.map_get_closest_point(map, spot)
			if _flat(on_mesh - spot) <= 0.4 and on_mesh.y <= top and room.contains(on_mesh, 1.2) \
					and (away == Vector3.INF or _flat(on_mesh - away) >= keep_away) and not room.in_hazard(on_mesh, HAZARD_GAP):
				candidates.append(on_mesh)
	var near: Array[Vector3] = room.enemy_points.duplicate()
	if room.teleporter:
		near.append(room.teleporter.global_position)
	var added: Array[Vector3] = []
	while have + added.size() < need:
		var best := -1
		var best_gap := gap - 0.001
		for i in candidates.size():
			var nearest := INF
			for point in near:
				nearest = minf(nearest, _flat(candidates[i] - point))
			if nearest > best_gap:
				best = i
				best_gap = nearest
		if best < 0:
			break
		added.append(candidates[best])
		near.append(candidates[best])
	room.enemy_points.append_array(added)
	for zone in zones:
		for point in added:
			var marker := Marker3D.new()
			marker.name = "Spread%d" % zone.get_child_count()
			zone.add_child(marker)
			marker.global_position = point


static func _flat(offset: Vector3) -> float:
	return Vector2(offset.x, offset.z).length()


## The markers go and their enemies appear.
func _appear() -> void:
	for warning in warnings:
		if is_instance_valid(warning):
			warning.queue_free()
	warnings.clear()
	var bots: Array[Bot] = []
	for zone in _pending:
		zone.wake()
		bots.append_array(zone.spawned)
	_pending.clear()
	phase = Phase.FIGHTING
	wave_started.emit(wave, bots)


## An ambush's first wave is dead: the second comes after the gap.
func _between() -> void:
	phase = Phase.BETWEEN
	_timer = PmcAi.number(CombatRooms.trial("ambush"), "gap", 1.5)
	_announce("AMBUSH", "Wave %d of %d is coming" % [wave + 1, waves], TRIAL_COLOR)


## The second wave's zones (the plan's ambush_wave, as many enemies and guards as the room's first),
## dormant, at the room's enemy spots.
func _ambush_zones() -> Array[ScavZone]:
	var made: Array[ScavZone] = []
	var entry := room.room
	for part in WaveTable.roster(str(entry.get("ambush_wave", "")), int(entry.get("enemies", 0)), int(entry.get("guards", 0))):
		var label := WaveTable.label_of(part.kind, bool(part.guard))
		var zone := ScavZone.new()
		zone.name = "Room%d_Ambush_%s" % [room.id(), label]
		zone.zone_name = "Ambush %d" % room.id()
		zone.profile = WaveTable.profile_of(part.kind)
		zone.count = int(part.count)
		zone.spawn_seed = level.plan.seed_of(["ambush", label, room.id()])
		zone.dormant = true
		for point in room.enemy_points:
			var marker := Marker3D.new()
			marker.position = point
			zone.add_child(marker)
		room.get_parent().add_child(zone)
		room.zones.append(zone)
		made.append(zone)
	return made


## Every enemy is dead: the doors open, the cleared sound and banner (`fought`: there was a fight), the
## trial's result and the reward.
func _finish(fought: bool) -> void:
	phase = Phase.DONE
	_end_trial()
	if room.is_locked:
		room.unlock()
	elif not room.cleared:
		room.cleared = true
		room.cleared_room.emit()
	_drop_reward()
	if fought:
		_play(CombatRooms.sound("cleared"))
		var hud := level.get_node_or_null("HUD")
		if hud and hud.has_method("show_room_banner"):
			hud.show_room_banner("ROOM CLEARED", _cleared_detail(), UiTheme.GOOD)
	finished.emit(trial_state == "beaten")


func _cleared_detail() -> String:
	var parts: Array[String] = []
	if trial_state == "beaten":
		parts.append("%s BEATEN" % CombatRooms.trial_name(trial).to_upper())
	elif trial_state == "failed":
		parts.append("TOO SLOW: NO REWARD")
	if not rewards.is_empty():
		parts.append("A reward in the middle of the room")
	return "  ·  ".join(parts)


# --- Trials --------------------------------------------------------------------------------------------

func _start_trial() -> void:
	if trial == "" or not trial in CombatRooms.TRIALS:
		trial = ""
		return
	trial_state = "on"
	if trial == "timed":
		time_limit = CombatRooms.timed_seconds(_enemy_count())
		time_left = time_limit
	if trial == "no_reload" and _player and is_instance_valid(_player):
		_player.weapon.reload_lock = RELOAD_LOCK
	_announce(CombatRooms.trial_name(trial).to_upper(), CombatRooms.trial_rule(trial, time_limit), TRIAL_COLOR)


func _end_trial() -> void:
	if trial == "no_reload" and _player and is_instance_valid(_player) and _player.weapon.reload_lock == RELOAD_LOCK:
		_player.weapon.reload_lock = ""
	if trial_state == "on":
		trial_state = "beaten"
	_update_bar()


## How many enemies the room's first wave has (spawned or still to come).
func _enemy_count() -> int:
	var count := room.enemies_alive().size()
	for zone in _dormant():
		count += zone.count
	return count


## The trial bar's line now ("" for none): "TIMED TRIAL  ·  0:27", "NO RELOADING", "AMBUSH  ·  WAVE 1 OF 2".
func bar_text() -> String:
	if trial == "" or not is_on():
		return ""
	if trial_state == "failed":
		return "TIME'S UP  ·  NO REWARD"
	var title := CombatRooms.trial_name(trial).to_upper()
	match trial:
		"timed":
			return "%s  ·  %s" % [title, CombatRooms.clock(time_left)]
		"ambush":
			return "%s  ·  WAVE %d OF %d" % [title, wave, waves]
	return title


func _update_bar() -> void:
	var text := bar_text()
	if text == _bar_text:
		return
	_bar_text = text
	var hud := level.get_node_or_null("HUD") if level else null
	if hud and hud.has_method("show_trial"):
		var warn := trial == "timed" and (trial_state == "failed" or time_left <= PmcAi.number(CombatRooms.trial("timed"), "warn", 5.0))
		hud.show_trial(text, FAILED_COLOR if warn else TRIAL_COLOR)


# --- The reward ----------------------------------------------------------------------------------------

## The room's reward (RoomRewards.roll()) at its centre, and a beaten trial's bonus chest beside it; nothing
## after a timed trial ran out.
func _drop_reward() -> void:
	reward = RoomRewards.roll(level.plan, room.id(), trial_state == "beaten")
	if trial_state == "failed":
		reward.kind = ""
		reward.bonus = ""
		return
	var at := reward_spot()
	if str(reward.kind) != "":
		_drop(str(reward.kind), at, 0, str(reward.chest))
	if str(reward.bonus) != "":
		_drop("chest", at + Vector3(BONUS_OFFSET, 0.0, 0.0), 1, str(reward.bonus))


## Where the reward lands: the room's middle where it's on the clear cross through one of its cells (a
## template keeps it clear), else the middle of the cell nearest it; on the floor or deck there.
func reward_spot() -> Vector3:
	var plan := level.plan
	var middle := plan.room_centre(room.id())
	var spot := Vector3.INF
	for at: Vector2i in room.room.cells:
		var centre := plan.cell_centre(at)
		var dx := absf(middle.x - centre.x)
		var dz := absf(middle.z - centre.z)
		if (dx <= 1.0 and dz <= plan.cell / 2.0) or (dz <= 1.0 and dx <= plan.cell / 2.0):
			spot = middle
			break
		if spot == Vector3.INF or centre.distance_to(middle) < spot.distance_to(middle) - 0.001:
			spot = centre
	if room.teleporter and Vector2(room.teleporter.global_position.x - spot.x, room.teleporter.global_position.z - spot.z).length() < 1.6:
		spot += Vector3(0.0, 0.0, 1.8)
	return Vector3(spot.x, _ground(spot), spot.z)


## The height of the floor or deck under `at`.
func _ground(at: Vector3) -> float:
	var space := room.get_world_3d().direct_space_state if room.is_inside_tree() else null
	if space == null:
		return 0.0
	var query := PhysicsRayQueryParameters3D.create(Vector3(at.x, 3.0, at.z), Vector3(at.x, -1.0, at.z), 1)
	var hit := space.intersect_ray(query)
	return clampf(float(hit.position.y), 0.0, 1.0) if not hit.is_empty() else 0.0


## Reward `kind` at `at` (index 0: the room's own, 1: a trial's bonus chest).
func _drop(kind: String, at: Vector3, index: int, tier := "wooden") -> void:
	var plan := level.plan
	var node: Node3D = null
	match kind:
		"health_small", "health_big":
			var health := RewardPickup.new()
			health.kind = kind
			health.amount = RoomRewards.health_hp(kind)
			node = health
		"roubles":
			node = _roubles()
		"ammo":
			var ammo := RoomRewards.ammo_for(_player if _player else level.player_node())
			if ammo.has("canister"):
				node = SpecialAmmoPickup.new()
			elif ammo.has("item"):
				node = _loose(ammo.item)
			else:
				node = _roubles()  # No gun on you: its worth in roubles.
		"key":
			node = _loose(RoomRewards.key(plan.floor_number))
		"ticket":
			node = _loose(RoomRewards.ticket(plan, room.id()))
		"chest":
			var chest := RewardChest.new()
			chest.tier_id = tier
			chest.items = RoomRewards.chest_items(plan, room.id(), tier, int(reward.get("items", 1)), index)
			node = chest
	if node == null:
		return
	node.name = "Reward%d_%d" % [room.id(), index]
	room.get_parent().add_child(node)
	node.global_position = at
	rewards.append(node)


func _roubles() -> RewardPickup:
	var money := RewardPickup.new()
	money.kind = "roubles"
	money.amount = float(reward.get("roubles", 1000))
	return money


## A loose item reward on its gold ring (null if there's no item).
func _loose(item: ItemInstance) -> LootPickup:
	if item == null:
		return null
	var loose := LootPickup.new()
	loose.item = item
	loose.set_meta("bots_skip", true)
	loose.add_child(RewardPickup.ring(RewardPickup.RING_COLOR))
	return loose


func _announce(title: String, detail: String, color: Color) -> void:
	var hud := level.get_node_or_null("HUD")
	if hud and hud.has_method("announce"):
		hud.announce(title, detail, color)


func _play(stream: AudioStream) -> void:
	var player := level.player_node()
	if player:
		ChestLook.play(player, stream)
