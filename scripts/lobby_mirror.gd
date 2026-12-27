class_name LobbyMirror
extends Node3D
# A real mirror for the waiting room (not a picture of a copy: it shows the room, the other players and YOU as you move).
#
# How it works: a second camera (in a SubViewport that shares the room's world) stands where your eye would be if it was
# reflected through the glass. Its view frustum is cut to the glass rectangle (an "off-axis" frustum), so what it sees is
# exactly what you would see through a window where the mirror is. The picture is then flipped left-right on the glass.
# Its near plane sits ON the glass, so the wall behind the mirror never gets in the way.
#
# Place this node at the CENTRE of the glass. Its local +Z axis is the way the glass faces (into the room), +Y is up.
# The frame is drawn behind the glass (local -Z). Set 'viewer' (the player's camera) and 'cull_mask' before add_child().
# The picture is only rendered while you are looking roughly towards the mirror and are within MAX_DIST of it.

const PX_HEIGHT := 704         # height of the picture in pixels (the width follows the glass shape). Lower = faster
const FAR := 40.0              # how far the mirror sees into the room
const MAX_DIST := 18.0         # drawn only when the glass is on your screen and closer than this (metres)
const FRAME := 0.12            # frame width (metres)
const FRAME_COLOR := Color(0.55, 0.36, 0.2)
const GLASS_TINT := Color(0.93, 0.96, 1.0)   # the glass is a little bluish

var width := 1.6               # size of the glass (metres)
var height := 2.2
var viewer: Camera3D           # the camera that looks into the mirror (the local player's eye)
var cull_mask := 1 | 4         # layers drawn in the mirror: 1 = the room and the other players, 4 = YOUR OWN body (hidden from your own eyes)

var vp: SubViewport
var cam: Camera3D
var active := false            # true while the mirror is being drawn (the waiting room uses it to save work)

func _ready() -> void:
	vp = SubViewport.new()
	vp.size = Vector2i(roundi(PX_HEIGHT * width / height), PX_HEIGHT)
	vp.msaa_3d = Viewport.MSAA_2X
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(vp)
	cam = Camera3D.new()
	cam.keep_aspect = Camera3D.KEEP_HEIGHT
	cam.cull_mask = cull_mask
	vp.add_child(cam)
	cam.current = true

	# the glass: a quad showing the viewport, flipped left-right
	var glass := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(width, height)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_texture = vp.get_texture()
	m.albedo_color = GLASS_TINT
	m.uv1_scale = Vector3(-1.0, 1.0, 1.0)
	m.uv1_offset = Vector3(1.0, 0.0, 0.0)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	q.material = m
	glass.mesh = q
	glass.layers = 1
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(glass)

	# the frame (flat boxes behind the glass edge)
	_frame_piece(Vector3(0, height / 2.0 + FRAME / 2.0, -0.03), Vector3(width + 2.0 * FRAME, FRAME, 0.06))
	_frame_piece(Vector3(0, -height / 2.0 - FRAME / 2.0, -0.03), Vector3(width + 2.0 * FRAME, FRAME, 0.06))
	_frame_piece(Vector3(-width / 2.0 - FRAME / 2.0, 0, -0.03), Vector3(FRAME, height, 0.06))
	_frame_piece(Vector3(width / 2.0 + FRAME / 2.0, 0, -0.03), Vector3(FRAME, height, 0.06))

func _frame_piece(pos: Vector3, size: Vector3) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	var m := StandardMaterial3D.new()
	m.albedo_color = FRAME_COLOR
	m.roughness = 1.0
	bm.material = m
	mi.mesh = bm
	mi.position = pos
	add_child(mi)

# is any of the glass inside what the viewer's camera shows? (not when all four corners are beyond the same edge of the view)
func _on_screen(gt: Transform3D) -> bool:
	var corners: Array[Vector3] = []
	for x in [-0.5, 0.5]:
		for y in [-0.5, 0.5]:
			corners.append(gt * Vector3(x * width, y * height, 0.0))
	for plane: Plane in viewer.get_frustum():
		if corners.all(func(c: Vector3): return plane.is_point_over(c)):
			return false
	return true

func _process(_delta: float) -> void:
	if vp == null or viewer == null or not is_instance_valid(viewer) or not viewer.is_inside_tree() or not is_inside_tree():
		return
	var gt := global_transform
	var n := gt.basis.z.normalized()    # the way the glass faces
	var up := gt.basis.y.normalized()
	var m0 := gt.origin                 # the middle of the glass
	var eye := viewer.global_position
	var dist := (eye - m0).dot(n)       # how far in front of the glass the eye is (negative = behind it)
	var want := dist > 0.1 and dist < MAX_DIST and _on_screen(gt)
	active = want
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if want else SubViewport.UPDATE_DISABLED
	if not want:
		return
	# the eye, reflected through the glass
	var eye2 := eye - 2.0 * dist * n
	# the virtual camera looks the way the glass faces (from behind it), upright
	var z_axis := -n
	var x_axis := up.cross(z_axis).normalized()
	var y_axis := z_axis.cross(x_axis).normalized()
	cam.global_transform = Transform3D(Basis(x_axis, y_axis, z_axis), eye2)
	# the glass rectangle as seen from the virtual camera: its middle is (rel.x, rel.y) off the camera's axis, 'dist' away.
	# With the near plane ON the glass the frustum window is simply the glass itself.
	var rel := m0 - eye2
	cam.set_frustum(height, Vector2(rel.dot(x_axis), rel.dot(y_axis)), maxf(dist, 0.05), FAR)
