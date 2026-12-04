extends Node
## Autoload "VisionSystem": the vision rules the AI sees by (DESIGN.md §13.6, §4.1). The player's screen
## has no fog of war (the camera keeps what matters in view: CameraConfig); these rules decide what the
## AI sees and a few things that need a clear line (the player's aim assist, the extracts' Unknown mark).
## - Sight lines: occluders (CoverBox, VisionOccluder, a door's panel) sit on the "vision" physics layer,
##   so sight lines are rays against that layer at eye height: standing eyes pass over low cover,
##   crouched eyes don't.
## - Light: time of day (set by the level's RaidEnvironment) and DarkZones; darkness shortens vision.
## - Weather: fog and rain shorten vision.
## - view_for(actor) describes what an actor sees right now; can_see() tests one target against it.

## Time of day or weather changed.
signal conditions_changed

## Physics layer 4, named "vision" in Project Settings.
const VISION_MASK := 8

var config: VisionConfig = preload("res://data/config/vision.tres")
var time_of_day := VisionConfig.TimeOfDay.DAY
var weather := VisionConfig.Weather.CLEAR

var _dark_zones: Array[Node3D] = []
var _query := PhysicsRayQueryParameters3D.new()


func _ready() -> void:
	_query.collision_mask = VISION_MASK
	_query.collide_with_areas = false


# --- Dark rooms -------------------------------------------------------------------------------

func register_dark_zone(zone: Node3D) -> void:
	if zone not in _dark_zones:
		_dark_zones.append(zone)


func unregister_dark_zone(zone: Node3D) -> void:
	_dark_zones.erase(zone)


# --- Conditions -------------------------------------------------------------------------------

func set_conditions(new_time: VisionConfig.TimeOfDay, new_weather: VisionConfig.Weather) -> void:
	time_of_day = new_time
	weather = new_weather
	conditions_changed.emit()


## Light level at `position` (0 = pitch dark, 1 = daylight): the time of day, or a dark room's.
func light_at(position: Vector3) -> float:
	var light: float = config.time_light[time_of_day]
	for zone in _dark_zones:
		if zone.contains(position):
			light = minf(light, zone.light_level())
	return light


func weather_multiplier() -> float:
	return config.weather_range[weather]


static func time_name(time: VisionConfig.TimeOfDay) -> String:
	return ["Day", "Dusk", "Night"][time]


static func weather_name(kind: VisionConfig.Weather) -> String:
	return ["Clear", "Fog", "Rain"][kind]


# --- Seeing -----------------------------------------------------------------------------------

## What `actor` sees right now: its cones (status effects and optics applied by the actor, weather
## here), awareness circle and posture. Blind actors keep only the awareness circle.
func view_for(actor: Actor) -> VisionView:
	var view := VisionView.new()
	view.origin = actor.global_position
	view.facing = actor.vision_facing()
	view.low = actor.is_low_profile()
	view.awareness = actor.awareness_radius()
	view.space = actor.get_world_3d().direct_space_state
	if not actor.is_blind():
		var multiplier := weather_multiplier()
		for cone in actor.vision_cones():
			view.cones.append(Vector3(cone.x, cone.y * multiplier, cone.z))
	return view


## True if `view` sees `target`: close enough in that direction (for the light where the target is,
## or in the viewer's flashlight beam), with a clear sight line to its centre or either side. A target
## with its flashlight on is easier to spot. `ignore_cones`: any direction counts as in view.
func can_see(view: VisionView, target: Actor, ignore_cones := false) -> bool:
	var origin := Vector2(view.origin.x, view.origin.z)
	var centre := Vector2(target.global_position.x, target.global_position.z)
	var to := centre - origin
	var distance := to.length()
	var direction := to / distance if distance > 0.001 else view.facing
	var light := 1.0 if target.has_light_on() or view.lit_toward(direction) else light_at(target.global_position)
	var reach := view.range_toward(direction, light, config, ignore_cones)
	if target.has_light_on():
		reach *= config.flashlight_conspicuity
	if distance > reach + Actor.BODY_RADIUS:
		return false
	var low := view.low or target.is_low_profile()
	var side := Vector2(-direction.y, direction.x) * Actor.BODY_RADIUS * 0.8
	for point in [centre, centre + side, centre - side]:
		if line_clear(view.space, view.origin, Vector3(point.x, target.global_position.y, point.y), low):
			return true
	return false


## True if nothing on the vision layer is between `from` and `to` (feet positions) at eye height:
## crouched eye height if `low` (either end crouched), so low cover counts, standing otherwise.
func line_clear(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3, low: bool) -> bool:
	var height := config.crouched_eye_height if low else config.standing_eye_height
	_query.from = from + Vector3.UP * height
	_query.to = to + Vector3.UP * height
	return space.intersect_ray(_query).is_empty()
