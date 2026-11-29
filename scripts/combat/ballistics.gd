class_name Ballistics
extends RefCounted
## Bullet rules shared by the projectiles (DESIGN.md §13.4, §6.4; the rounds themselves fly in the
## Projectiles autoload): what a surface is made of (material_of(): concrete and metal stop rounds, wood
## lets rounds with enough penetration through), the damage a round keeps over its range
## (damage_kept()), the under-fire warning to everyone near a shot's line (warn_nearby(): tracer rounds
## give the shooter away from further off) and the glow of a hostile round through the fog where it
## passes the player (show_incoming(), PlayerVision).

const MAX_RANGE := 150.0
## Actors this close to a bullet's path are told they're under fire.
const NEAR_MISS_DISTANCE := 2.0
## A round whose line passes this close to an actor's chest is coming at it (warn_nearby()).
const INCOMING_DISTANCE := 1.0
## Tracer rounds' colours (their trails), by their "tracer" stat.
const TRACER_COLORS := {"red": Color(1.0, 0.25, 0.18), "green": Color(0.35, 1.0, 0.35)}


## Cover material of whatever a bullet hit: a CoverBox's, a "cover_material" meta (solid loot
## containers), or concrete for anything else.
static func material_of(collider: Object) -> CoverBox.CoverMaterial:
	if collider is CoverBox:
		return collider.cover_material
	if collider.has_meta("cover_material"):
		return collider.get_meta("cover_material")
	return CoverBox.CoverMaterial.CONCRETE


## Share of its damage a round keeps after `distance` metres of its `reach`: all of it up to the
## falloff start, then less in a straight line down to range_damage_kept at the end of its range.
static func damage_kept(config: CombatConfig, distance: float, reach: float) -> float:
	var start := reach * config.falloff_start
	if distance <= start:
		return 1.0
	return lerpf(1.0, config.range_damage_kept, clampf((distance - start) / maxf(reach - start, 0.01), 0.0, 1.0))


## Everyone whose chest is within `distance` of the line from `from` to `to` is under fire
## (Actor.on_bullet_near()); those within INCOMING_DISTANCE are told the round `shot` is coming at them
## (Actor.on_round_incoming(): enemy dodge rolls look only at those, so nobody scans every round).
static func warn_nearby(shooter: Actor, from: Vector3, to: Vector3, distance: float, shot: RefCounted = null) -> void:
	for node in shooter.get_tree().get_nodes_in_group("actors"):
		var actor := node as Actor
		if actor == shooter or actor.is_dead:
			continue
		var chest := actor.chest_point()
		var miss := chest.distance_to(Geometry3D.get_closest_point_to_segment(chest, from, to))
		if miss <= distance:
			actor.on_bullet_near(shooter)
		if shot and miss <= INCOMING_DISTANCE:
			actor.on_round_incoming(shot)


## A round from someone hostile to the player that hit them or passed within
## VisionConfig.incoming_glow_distance of them: the player's vision shows it glowing through the dark,
## from the muzzle to where it passed them.
static func show_incoming(shooter: Actor, from: Vector3, to: Vector3, hit: Actor) -> void:
	var player := shooter.get_tree().get_first_node_in_group("player") as Actor
	if player == null or player == shooter or player.is_dead or not shooter.is_hostile(player):
		return
	var chest := player.chest_point()
	var closest := Geometry3D.get_closest_point_to_segment(chest, from, to)
	if hit != player and chest.distance_to(closest) > VisionSystem.config.incoming_glow_distance:
		return
	# Up to where it passes (or hits) the player: where it came from is what matters.
	shooter.get_tree().call_group("player_vision", "show_incoming", from, to if hit == player else closest)
