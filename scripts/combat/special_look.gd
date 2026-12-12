class_name SpecialLook
extends RefCounted
## Special weapons' looks (DESIGN.md §6.9): each one's "look" block, {shape: one of SpecialWeapons.SHAPES,
## body: its colour, accent: its glowing parts' colour, parts: extras from SpecialWeapons.PARTS, length:
## metres (0: the shape's), barrels: how many}, builds its model in hand (build(): simple meshes on the
## gun's Model node in place of the plain box, pointing along -Z with the muzzle at its front) and draws
## its inventory icon (icon(): a side view in the same colours). No two special weapons look the same
## (SpecialWeapons.problems()).

## Each shape's body, [width, height, length] in metres, and what it adds.
const SHAPES := {"pistol": [0.09, 0.12, 0.42], "revolver": [0.09, 0.12, 0.5], "smg": [0.11, 0.14, 0.6], "rifle": [0.11, 0.13, 0.9],
	"carbine": [0.11, 0.13, 0.74], "shotgun": [0.13, 0.12, 0.8], "sniper": [0.09, 0.11, 1.1], "lmg": [0.17, 0.17, 0.96],
	"launcher": [0.16, 0.16, 0.78], "cannon": [0.24, 0.24, 0.82], "beam": [0.1, 0.12, 0.8], "sprayer": [0.12, 0.14, 0.7],
	"blade": [0.04, 0.1, 0.7], "nailer": [0.13, 0.18, 0.5]}
## The muzzle's z in the weapon scene (scenes/weapons/weapon.tscn).
const FRONT := -0.45

static var _materials := {}


## The look block of special weapon `data` (empty for an ordinary gun).
static func of(data: ItemData) -> Dictionary:
	return PmcAi.dict(data.special.get("look")) if SpecialWeapons.is_special(data) else {}


## The model for `look`, its accent lit in `bullet` where it glows.
static func build(look: Dictionary, bullet: Color) -> Node3D:
	var root := Node3D.new()
	root.name = "SpecialLook"
	var shape := str(look.get("shape", "rifle"))
	var dims: Array = SHAPES.get(shape, SHAPES.rifle)
	var length := PmcAi.number(look, "length", 0.0)
	if length <= 0.0:
		length = float(dims[2])
	var width := float(dims[0])
	var height := float(dims[1])
	var body := _material(_color(look, "body", Color(0.25, 0.25, 0.28)), false)
	var accent := _material(_color(look, "accent", bullet), true)
	var back := FRONT + length
	match shape:
		"launcher", "cannon", "beam":
			_cylinder(root, width * 0.5, length, Vector3(0, 0, FRONT + length / 2.0), body)
			_cylinder(root, width * 0.56, 0.05, Vector3(0, 0, FRONT + 0.03), accent)
		"blade":
			_box(root, Vector3(width, height, length), Vector3(0, 0, FRONT + length / 2.0), body)
			_box(root, Vector3(width * 0.6, height * 1.8, length * 0.5), Vector3(0, -height * 0.3, FRONT + length * 0.3), accent)
		_:
			_box(root, Vector3(width, height, length), Vector3(0, 0, FRONT + length / 2.0), body)
	if shape in ["pistol", "revolver", "smg", "nailer", "sprayer"]:
		_box(root, Vector3(width * 0.8, height * 1.3, 0.08), Vector3(0, -height, back - 0.12), body)  # Grip.
	if shape == "revolver":
		_cylinder(root, height * 0.55, 0.12, Vector3(0, 0.0, back - 0.22), accent)
	var barrels := maxi(int(look.get("barrels", 1)), 1)
	for i in barrels:
		var side := (float(i) - (barrels - 1) / 2.0) * width * 0.55
		_cylinder(root, minf(width, height) * 0.22, 0.14, Vector3(side, height * 0.1, FRONT - 0.05), accent if barrels > 1 else body)
	for part: Variant in look.get("parts", []):
		match str(part):
			"scope":
				_cylinder(root, 0.035, length * 0.35, Vector3(0, height * 0.5 + 0.045, FRONT + length * 0.55), body)
				_cylinder(root, 0.04, 0.02, Vector3(0, height * 0.5 + 0.045, FRONT + length * 0.37), accent)
			"drum":
				_cylinder(root, 0.09, 0.06, Vector3(0, -height * 0.5 - 0.07, FRONT + length * 0.55), accent, true)
			"tank":
				_cylinder(root, 0.06, length * 0.45, Vector3(width * 0.5 + 0.06, 0.0, FRONT + length * 0.55), accent)
			"fins":
				for x in [-1.0, 1.0]:
					_box(root, Vector3(0.12, 0.02, 0.14), Vector3(x * (width * 0.5 + 0.05), 0, back - 0.08), accent)
			"orb":
				var orb := MeshInstance3D.new()
				var sphere := SphereMesh.new()
				sphere.radius = maxf(width, height) * 0.55
				sphere.height = sphere.radius * 2.0
				orb.mesh = sphere
				orb.material_override = accent
				orb.position = Vector3(0, 0, FRONT + 0.02)
				root.add_child(orb)
			"coil":
				for k in 3:
					_cylinder(root, maxf(width, height) * 0.62, 0.03, Vector3(0, 0, FRONT + 0.1 + k * 0.09), accent)
			"stock":
				_box(root, Vector3(width * 0.7, height * 1.2, 0.22), Vector3(0, -height * 0.15, back + 0.1), body)
			"blade":
				_box(root, Vector3(0.015, height * 0.9, 0.24), Vector3(0, -height * 0.7, FRONT + 0.12), accent)
			"box":
				_box(root, Vector3(width * 1.1, 0.12, 0.14), Vector3(0, -height * 0.5 - 0.06, FRONT + length * 0.6), accent)
			"rail":
				_box(root, Vector3(0.025, 0.025, length * 0.8), Vector3(0, height * 0.5 + 0.015, FRONT + length * 0.5), accent)
	return root


## Draws `data`'s side view into `glyph` (ItemIcons): its body, barrels and parts in its colours.
static func icon(glyph: ItemIcons.Glyph, data: ItemData) -> void:
	var look := of(data)
	var shape := str(look.get("shape", "rifle"))
	var body := _color(look, "body", Color(0.4, 0.4, 0.45)).lightened(0.25)
	var accent := _color(look, "accent", SpecialWeapons.color(data))
	var small := shape in ["pistol", "revolver", "nailer"]
	var left := 0.15 if small else 0.0
	var right := 0.9 if small else 1.0
	match shape:
		"launcher", "cannon", "beam":
			var half := 0.14 if shape == "cannon" else 0.1
			glyph.box(left, 0.42 - half, right, 0.42 + half, body)
			glyph.box(right - 0.06, 0.4 - half, right, 0.44 + half, accent)
		"blade":
			glyph.box(left + 0.05, 0.36, right, 0.46, body)
			glyph.box(left + 0.2, 0.46, right - 0.15, 0.62, accent)
		_:
			glyph.box(left + 0.1, 0.34, right - 0.1, 0.5, body)
			glyph.box(right - 0.1, 0.38, right, 0.45, body)  # Barrel.
	if small or shape in ["smg", "sprayer"]:
		glyph.box(left + 0.15, 0.5, left + 0.3, 0.88, body)  # Grip.
	elif not shape in ["launcher", "cannon", "beam", "blade"]:
		glyph.box(0.36, 0.5, 0.44, 0.76, body)
	var barrels := maxi(int(look.get("barrels", 1)), 1)
	if barrels > 1:
		for i in mini(barrels, 4):
			glyph.box(right - 0.14, 0.33 + i * 0.05, right, 0.35 + i * 0.05, accent)
	for part: Variant in look.get("parts", []):
		match str(part):
			"scope":
				glyph.box(0.35, 0.22, 0.7, 0.3, body)
				glyph.box(0.68, 0.2, 0.72, 0.32, accent)
			"drum":
				glyph.disc(0.55, 0.62, 0.14, false)
				glyph.box(0.5, 0.56, 0.6, 0.68, accent)
			"tank":
				glyph.box(0.45, 0.16, 0.8, 0.3, accent)
			"fins":
				glyph.box(left, 0.24, left + 0.12, 0.34, accent)
				glyph.box(left, 0.5, left + 0.12, 0.6, accent)
			"orb":
				glyph.box(right - 0.18, 0.3, right - 0.02, 0.54, accent)
			"coil":
				for k in 3:
					glyph.box(0.55 + k * 0.1, 0.28, 0.58 + k * 0.1, 0.56, accent)
			"stock":
				glyph.box(0.0, 0.36, 0.14, 0.62, body)
			"blade":
				glyph.box(right - 0.3, 0.5, right - 0.04, 0.56, accent)
			"box":
				glyph.box(0.5, 0.5, 0.66, 0.72, accent)
			"rail":
				glyph.box(0.25, 0.3, 0.85, 0.34, accent)


static func _color(look: Dictionary, key: String, fallback: Color) -> Color:
	return Color.from_string(str(look.get(key, "")), fallback)


static func _material(color: Color, glow: bool) -> StandardMaterial3D:
	var key := "%s|%s" % [color.to_html(), glow]
	if not _materials.has(key):
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.roughness = 0.45
		material.metallic = 0.0 if glow else 0.35
		if glow:
			material.emission_enabled = true
			material.emission = color
			material.emission_energy_multiplier = 0.9
		_materials[key] = material
	return _materials[key]


static func _box(root: Node3D, size: Vector3, at: Vector3, material: Material) -> void:
	var part := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	part.mesh = mesh
	part.material_override = material
	part.position = at
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(part)


## A cylinder along -Z (`across`: along X, a drum seen from the side).
static func _cylinder(root: Node3D, radius: float, length: float, at: Vector3, material: Material, across := false) -> void:
	var part := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = length
	mesh.radial_segments = 12
	mesh.rings = 1
	part.mesh = mesh
	part.material_override = material
	part.position = at
	part.rotation = Vector3(0, 0, PI / 2.0) if across else Vector3(PI / 2.0, 0, 0)
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(part)
