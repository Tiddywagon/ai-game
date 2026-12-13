class_name RelicLook
extends RefCounted
## How a relic looks (DESIGN.md §6.10): placeholder art from its data's "look" {shape, color}
## (RelicTable.SHAPES). On screen a RelicIcon draws a tile in its rarity's colour with the shape in its own
## colour and its initials; in the world (RelicPickup, the Collectors Shelf's trophy board) model() builds
## a small glowing charm: the shape as a flat gem on a rarity-coloured ring.

## Synergy gold: the SYNERGY! popup, the HUD's synergy icons and the hover highlight.
const SYNERGY_COLOR := Color(1.0, 0.78, 0.22)  # art: synergy gold


## Relic `id`'s own colour.
static func color(id: String) -> Color:
	return Color.from_string(str(PmcAi.dict(RelicTable.get_relic(id).get("look")).get("color", "#cccccc")), Color(0.8, 0.8, 0.8))  # art: a relic's own colour


static func shape(id: String) -> String:
	return str(PmcAi.dict(RelicTable.get_relic(id).get("look")).get("shape", "circle"))


## Its initials, e.g. "LB" for Lucky Bullet ("Pickpocket's Glove": "PG").
static func initials(id: String) -> String:
	var words := RelicTable.name_of(id).replace("'s", "").split(" ", false)
	var result := ""
	for word in words:
		if word.length() > 0 and word[0] == word[0].to_upper() and result.length() < 2:
			result += word[0]
	return result


## The outline of `kind` as points within a unit circle (y down, for a Control's _draw()).
static func outline(kind: String) -> PackedVector2Array:
	var points := PackedVector2Array()
	match kind:
		"square":
			points = PackedVector2Array([Vector2(-0.72, -0.72), Vector2(0.72, -0.72), Vector2(0.72, 0.72), Vector2(-0.72, 0.72)])
		"diamond":
			points = PackedVector2Array([Vector2(0, -0.95), Vector2(0.75, 0), Vector2(0, 0.95), Vector2(-0.75, 0)])
		"triangle":
			points = PackedVector2Array([Vector2(0, -0.92), Vector2(0.88, 0.7), Vector2(-0.88, 0.7)])
		"hex":
			for i in 6:
				points.append(Vector2.from_angle(TAU * i / 6.0 + PI / 6.0) * 0.9)
		"star":
			for i in 10:
				points.append(Vector2.from_angle(TAU * i / 10.0 - PI / 2.0) * (0.95 if i % 2 == 0 else 0.42))
		"cross":
			points = PackedVector2Array([Vector2(-0.28, -0.9), Vector2(0.28, -0.9), Vector2(0.28, -0.28), Vector2(0.9, -0.28), Vector2(0.9, 0.28),
				Vector2(0.28, 0.28), Vector2(0.28, 0.9), Vector2(-0.28, 0.9), Vector2(-0.28, 0.28), Vector2(-0.9, 0.28), Vector2(-0.9, -0.28),
				Vector2(-0.28, -0.28)])
		"shield":
			points = PackedVector2Array([Vector2(-0.78, -0.82), Vector2(0.78, -0.82), Vector2(0.78, 0.0), Vector2(0.45, 0.55), Vector2(0, 0.92),
				Vector2(-0.45, 0.55), Vector2(-0.78, 0.0)])
		"heart":
			for i in 13:
				points.append(Vector2(-0.44, -0.25) + Vector2.from_angle(PI + PI * i / 12.0) * 0.44)
			for i in range(1, 13):
				points.append(Vector2(0.44, -0.25) + Vector2.from_angle(PI + PI * i / 12.0) * 0.44)
			points.append(Vector2(0, 0.92))
		"drop":
			points.append(Vector2(0, -0.95))
			for i in 17:
				points.append(Vector2(0, 0.25) + Vector2.from_angle(-PI / 6.0 + (PI + PI / 3.0) * i / 16.0) * 0.62)
		"bolt":
			points = PackedVector2Array([Vector2(0.2, -0.95), Vector2(0.55, -0.95), Vector2(0.15, -0.1), Vector2(0.6, -0.1), Vector2(-0.3, 0.95),
				Vector2(-0.05, 0.15), Vector2(-0.5, 0.15)])
		_:  # circle and ring
			for i in 24:
				points.append(Vector2.from_angle(TAU * i / 24.0) * 0.85)
	return points


## A small glowing charm for the world: relic `id`'s shape as a flat gem in its colour on a ring in its
## rarity's colour, lit from within.
static func model(id: String) -> Node3D:
	var root := Node3D.new()
	root.name = "RelicModel"
	var tint := color(id)
	var rim := Palette.rarity_color(RelicTable.rarity_of(id))
	var ring := MeshInstance3D.new()
	ring.name = "Ring"
	var torus := TorusMesh.new()
	torus.inner_radius = 0.17
	torus.outer_radius = 0.21
	ring.mesh = torus
	var ring_material := StandardMaterial3D.new()
	ring_material.albedo_color = rim
	ring_material.emission_enabled = true
	ring_material.emission = rim * 0.6
	ring_material.metallic = 0.6
	ring.material_override = ring_material
	ring.rotation_degrees.x = 90.0
	root.add_child(ring)
	var gem := MeshInstance3D.new()
	gem.name = "Gem"
	gem.mesh = _gem_mesh(shape(id))
	var gem_material := StandardMaterial3D.new()
	gem_material.albedo_color = tint
	gem_material.emission_enabled = true
	gem_material.emission = tint * 0.55
	gem_material.roughness = 0.3
	gem_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	gem.material_override = gem_material
	root.add_child(gem)
	return root


## The shape as a thin prism (0.3 m across, 0.06 m deep) facing +z.
static func _gem_mesh(kind: String) -> ArrayMesh:
	var points := outline(kind)
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var scale := 0.15
	var depth := 0.03
	var triangles := Geometry2D.triangulate_polygon(points)
	for face: float in [depth, -depth]:
		var normal := Vector3(0, 0, signf(face))
		for i in range(0, triangles.size() - 2, 3):
			var corners := [points[triangles[i]], points[triangles[i + 1]], points[triangles[i + 2]]]
			if face < 0.0:
				corners.reverse()
			for corner: Vector2 in corners:
				tool.set_normal(normal)
				tool.add_vertex(Vector3(corner.x * scale, -corner.y * scale, face))
	for i in points.size():
		var a := points[i]
		var b := points[(i + 1) % points.size()]
		var side := Vector3(b.y - a.y, b.x - a.x, 0.0).normalized()
		for corner in [Vector3(a.x, -a.y, depth), Vector3(b.x, -b.y, depth), Vector3(b.x, -b.y, -depth), Vector3(a.x, -a.y, depth),
				Vector3(b.x, -b.y, -depth), Vector3(a.x, -a.y, -depth)]:
			tool.set_normal(side)
			var vertex: Vector3 = corner
			tool.add_vertex(Vector3(vertex.x * scale, vertex.y * scale, vertex.z))
	return tool.commit()
