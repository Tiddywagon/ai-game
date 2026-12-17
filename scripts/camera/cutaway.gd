class_name Cutaway
extends RefCounted
## The camera's cutaway (DESIGN.md §13.6): a see-through circle round the player in every tall occluder,
## so walls, tall cover, tall props and doors never hide the player (assets/shaders/cutaway.gdshader says
## exactly what is cut). Tall objects draw with a cutaway copy of their StandardMaterial3D (material_for():
## the same colour, grid texture, roughness, metallic and emission; one copy per material, shared); an
## object is tall when its top stands higher than camera.json cutaway tall_from above the floor, so low
## cover is never cut. CoverBox, Door and SecretWall fit their own meshes; prepare() fits the rest of a
## level once it's built (RaidLevel): landmarks, props, trees, lamps. Unshaded and see-through materials
## (signs, rings, effects, a Secret room's lid) and actors are left alone. update() sets the shader's
## globals from the camera every frame (TopDownCamera).

const SHADER := preload("res://assets/shaders/cutaway.gdshader")
## Nodes with this meta (true) are never fitted, nor anything under them.
const SKIP := &"no_cutaway"

## The copies made so far: a source material's instance id → [a WeakRef to it, its cutaway copy]. The
## source is held weakly, so a floor's own materials and their copies go when the floor does (a strong key
## kept every floor's, about 90 materials a floor); one that lives on (a static cache's) keeps its copy.
static var _materials := {}


## The cutaway copy of `source` (a lit, opaque, one-sided StandardMaterial3D), shared by every user of
## `source` while it lives; anything else comes back as it is.
static func material_for(source: Material) -> Material:
	var base := source as BaseMaterial3D
	if base == null or base.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED or base.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED \
			or base.cull_mode != BaseMaterial3D.CULL_BACK:
		return source
	var made: Array = _materials.get(source.get_instance_id(), [])
	if not made.is_empty() and (made[0] as WeakRef).get_ref() == source:
		return made[1]
	var material := ShaderMaterial.new()
	material.shader = SHADER
	material.set_shader_parameter("albedo", base.albedo_color)
	if base.albedo_texture:
		material.set_shader_parameter("texture_albedo", base.albedo_texture)
		material.set_shader_parameter("use_texture", true)
	material.set_shader_parameter("triplanar", base.uv1_triplanar)
	material.set_shader_parameter("uv1_scale", base.uv1_scale)
	material.set_shader_parameter("uv1_offset", base.uv1_offset)
	material.set_shader_parameter("uv1_blend_sharpness", base.uv1_triplanar_sharpness)
	material.set_shader_parameter("roughness", base.roughness)
	material.set_shader_parameter("metallic", base.metallic)
	material.set_shader_parameter("specular", base.metallic_specular)
	if base.emission_enabled:
		material.set_shader_parameter("emission", base.emission)
		material.set_shader_parameter("emission_energy", base.emission_energy_multiplier)
	material.resource_name = "%s (cutaway)" % source.resource_name
	for id: int in _materials.keys():  # Forget the copies of materials that are gone.
		if (_materials[id][0] as WeakRef).get_ref() == null:
			_materials.erase(id)
	_materials[source.get_instance_id()] = [weakref(source), material]
	return material


## How many cutaway copies are kept (tests: it mustn't grow floor after floor).
static func kept() -> int:
	var alive := 0
	for id: int in _materials:
		if (_materials[id][0] as WeakRef).get_ref() != null:
			alive += 1
	return alive


## True if `mesh` reaches higher than tall_from above the floor (y 0).
static func is_tall(mesh: GeometryInstance3D) -> bool:
	return (mesh.global_transform * mesh.get_aabb()).end.y > CameraConfig.number("cutaway", "tall_from", 1.35)


## Gives every surface of `mesh` its cutaway material.
static func fit(mesh: MeshInstance3D) -> void:
	if mesh.material_override:
		mesh.material_override = material_for(mesh.material_override)
		return
	if mesh.mesh == null:
		return
	for surface in mesh.mesh.get_surface_count():
		var active := mesh.get_active_material(surface)
		var cut := material_for(active)
		if cut != active:
			mesh.set_surface_override_material(surface, cut)


## Fits every tall mesh under `root` that isn't an actor's or under a node marked SKIP.
static func prepare(root: Node) -> void:
	_prepare(root)


static func _prepare(node: Node) -> void:
	if node is Actor or node.get_meta(SKIP, false):
		return
	if node is MeshInstance3D and (node as MeshInstance3D).is_inside_tree() and is_tall(node):
		fit(node)
	for child in node.get_children():
		_prepare(child)


## Sets the shader's globals for `camera` following `focus` (the player's feet); null `focus`: no cutaway.
static func update(camera: Camera3D, focus: Node3D) -> void:
	if focus == null or not is_instance_valid(focus):
		RenderingServer.global_shader_parameter_set(&"cutaway_focus", Vector4.ZERO)
		return
	var height := CameraConfig.number("cutaway", "focus_height", 1.0)
	var at := focus.get_global_transform_interpolated().origin + Vector3.UP * height
	RenderingServer.global_shader_parameter_set(&"cutaway_focus", Vector4(at.x, at.y, at.z, 1.0))
	RenderingServer.global_shader_parameter_set(&"cutaway_camera", camera.global_position)


## The circle's shape and depth from camera.json (once a level starts: TopDownCamera).
static func configure() -> void:
	RenderingServer.global_shader_parameter_set(&"cutaway_shape", Vector4(CameraConfig.number("cutaway", "radius", 1.8),
		CameraConfig.number("cutaway", "soft_edge", 0.6), CameraConfig.number("cutaway", "stub_height", 0.5),
		CameraConfig.number("cutaway", "focus_height", 1.0)))
	RenderingServer.global_shader_parameter_set(&"cutaway_depth", Vector2(CameraConfig.number("cutaway", "depth_start", 0.0),
		CameraConfig.number("cutaway", "depth_ramp", 0.3)))


## How much of `point` the cutaway removes from the camera's view, 0-1 (the shader's rule, for tests and
## tools): `focus` is the player's feet.
static func cut_at(camera: Camera3D, focus: Vector3, point: Vector3) -> float:
	var height := CameraConfig.number("cutaway", "focus_height", 1.0)
	var centre := focus + Vector3.UP * height
	var view := camera.global_transform.affine_inverse()
	var focus_view := view * centre
	var point_view := view * point
	var on_plane := Vector2(point_view.x, point_view.y) * (focus_view.z / minf(point_view.z, -0.001)) - Vector2(focus_view.x, focus_view.y)
	var radius := CameraConfig.number("cutaway", "radius", 1.8)
	var radial := 1.0 - smoothstep(radius - CameraConfig.number("cutaway", "soft_edge", 0.6), radius, on_plane.length())
	var forward := Vector2(-camera.global_basis.z.x, -camera.global_basis.z.z)
	forward = forward.normalized() if forward.length() > 0.01 else Vector2(0, -1)
	var toward := (Vector2(point.x, point.z) - Vector2(centre.x, centre.z)).dot(-forward)
	var start := CameraConfig.number("cutaway", "depth_start", 0.0)
	var nearer := smoothstep(start, start + CameraConfig.number("cutaway", "depth_ramp", 0.3), toward)
	var stub := focus.y + CameraConfig.number("cutaway", "stub_height", 0.5)
	var above := smoothstep(stub, stub + 0.05, point.y)
	return radial * nearer * above
