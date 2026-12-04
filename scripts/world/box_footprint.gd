class_name BoxFootprint
extends RefCounted
## Flat (x, z) geometry of a box that only turns around Y: its footprint on the map.


## The four ground corners of a box of `size` centred at `transform`, in order around it.
static func corners(transform: Transform3D, size: Vector3) -> PackedVector2Array:
	var result := PackedVector2Array()
	for local: Vector3 in [Vector3(-1, 0, -1), Vector3(1, 0, -1), Vector3(1, 0, 1), Vector3(-1, 0, 1)]:
		var point := transform * (local * size / 2.0)
		result.append(Vector2(point.x, point.z))
	return result
