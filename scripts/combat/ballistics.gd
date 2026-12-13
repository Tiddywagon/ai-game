class_name Ballistics
extends RefCounted
## Bullet rules shared by the projectiles (DESIGN.md §13.4, §6.4; the rounds themselves fly in the
## Projectiles autoload): what a surface is made of (material_of(): concrete and metal stop rounds, wood
## lets rounds with enough penetration through), the damage a round keeps over its range
## (damage_kept()) and the under-fire warning to everyone near a shot's line (warn_nearby(): tracer
## rounds give the shooter away from further off).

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


## True for cover a Ghost Round passes through (DESIGN.md §6.10): a cover box, flippable cover, a
## container or a floor's prop, anything with a cover material but a door. Walls never are.
static func is_cover(collider: Object) -> bool:
	if collider is CoverBox:
		return true
	if not collider.has_meta("cover_material") or collider.has_meta(SecretWall.META):
		return false
	var node := collider as Node
	return node == null or node.get_parent() == null or not node.get_parent().get_parent() is Door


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
