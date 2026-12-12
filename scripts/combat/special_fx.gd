class_name SpecialFx
extends RefCounted
## Effects of special weapons' modules that are nodes for a moment (DESIGN.md §6.9): a blast's flash in
## the round's colour (Projectiles' explode). Like a grenade's: an expanding ball that fades and a brief
## light, drawn over walls; "Reduce flashing effects" keeps the light low. The blast shakes the screen
## near the player like a grenade (CombatConfig.explosion_shake).


## A blast at `at` of `radius` metres, tinted `color`.
static func blast(tree: SceneTree, at: Vector3, radius: float, color: Color) -> void:
	var scene := tree.current_scene
	if scene == null:
		return
	var tint := color.lerp(Color(1.0, 0.75, 0.35), 0.35)
	var reduced: bool = Settings.get_value("accessibility", "reduce_flashing")
	var light := OmniLight3D.new()
	light.light_color = tint
	light.light_energy = 1.5 if reduced else 5.0
	light.omni_range = radius * 1.6
	light.top_level = true
	scene.add_child(light)
	light.global_position = at + Vector3.UP * 0.5
	var ball := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.5
	sphere.height = 1.0
	sphere.radial_segments = 16
	sphere.rings = 8
	ball.mesh = sphere
	ball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(tint, 0.75)
	material.no_depth_test = true  # Over walls: a wall never hides where it went off (DESIGN.md §13.6).
	material.render_priority = CombatFx.OVER_WALLS
	ball.material_override = material
	ball.top_level = true
	scene.add_child(ball)
	ball.global_position = at + Vector3.UP * 0.3
	ball.scale = Vector3.ONE * 0.3
	var tween := scene.create_tween()
	tween.tween_property(ball, "scale", Vector3.ONE * radius * 2.0, 0.22)
	tween.parallel().tween_property(material, "albedo_color:a", 0.0, 0.32)
	tween.parallel().tween_property(light, "light_energy", 0.0, 0.32)
	tween.tween_callback(ball.queue_free)
	tween.tween_callback(light.queue_free)
	var player := tree.get_first_node_in_group("player") as Node3D
	if player:
		var share := 1.0 - player.global_position.distance_to(at) / maxf(CombatFx.config.explosion_shake_range, 0.1)
		if share > 0.0:
			CombatFx.shake(CombatFx.config.explosion_shake * share * clampf(radius / 4.0, 0.3, 1.0))
