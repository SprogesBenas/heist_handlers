extends RefCounted
# White outline around the thing you are aiming at and can pick up.
# Each mesh gets a slightly bigger white copy that only shows its inside faces, so it reads as a rim.

const THICKNESS := 0.012      # metres
const COLOR := Color.WHITE
const TAG := "pickup_outline"

# moves the outline from "old" to "new" (either may be null); returns what is outlined now
static func move(old: Variant, new: Variant) -> Variant:
	if is_instance_valid(old):
		if is_instance_valid(new) and old == new:
			return old
		for n in (old as Node).find_children("*", "MeshInstance3D", true, false):
			if n.has_meta(TAG):
				n.queue_free()
	if not is_instance_valid(new):
		return null
	var mat := StandardMaterial3D.new()
	mat.albedo_color = COLOR
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_FRONT
	for n in (new as Node).find_children("*", "MeshInstance3D", true, false):
		var src := n as MeshInstance3D
		if src.mesh == null or src.has_meta(TAG):
			continue
		var box := src.mesh.get_aabb()
		var world := box.size * src.global_transform.basis.get_scale().abs()
		var grow := Vector3.ONE + Vector3.ONE * (THICKNESS * 2.0) / world.max(Vector3.ONE * 0.005)
		var copy := MeshInstance3D.new()
		copy.mesh = src.mesh
		copy.material_override = mat
		copy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		copy.layers = src.layers
		copy.transform = Transform3D(Basis.from_scale(grow), box.get_center() * (Vector3.ONE - grow))
		copy.set_meta(TAG, true)
		src.add_child(copy)
	return new
