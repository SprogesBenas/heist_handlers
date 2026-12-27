class_name FaceDecor
extends Node3D
# The face on a character's head: two eyes, a nose and a mouth, drawn as flat-coloured shapes on the FRONT of the head cube.
# character_rig.gd creates one (it is a child of the Head node, so it moves, tilts and falls apart with the head) and feeds it:
#   rebuild(settings, skin, layers)  - build all the shapes from a face settings dictionary (see DEFAULTS / RANGES)
#   set_mouth(open)                  - 0 = closed .. 1 = wide open (the mesh of the mouth is redrawn when it changes)
#   set_blink(k)                     - 1 = eyes open .. 0.08 = shut
# A face is a plain Dictionary (so it can be saved, sent over the network and compared). Use clean() on anything that
# comes from outside: it fills in what is missing and clamps every number to its range.
#
# TO ADD A NEW EYE / NOSE / MOUTH: add its name to EYE_NAMES / NOSE_NAMES / MOUTH_NAMES and a case to _build_eye() /
# _build_nose() (or a line to MOUTHS). Everything else (the wardrobe buttons, saving, sending) follows by itself.

const HEAD_CENTER_Y := 0.5          # the middle of the head, in Head-node space (the head runs from about -0.025 to 1.025)
const SURFACE_GAP := 0.008          # the face lies this far (metres) above the real skin of the head, so it doesn't flicker (z-fighting)
const LAYER_STEP := 0.0015          # shapes lying on top of each other (a pupil on an eye) are this much further apart
const MOUTH_STEPS := 12             # the mouth is baked in this many openings (0..1) and the frames are swapped: nothing is rebuilt while you talk
const MOUTH_EDGE := 0.02            # the mouth is a single layer, so it can use bigger triangles (it only has to follow the curve)
const SMOOTH_SLACK := 0.003         # the smoothed surface may lie at most this far under the real one
const MAX_EDGE := 0.02              # triangles are cut up until no edge is longer than this, so the face can bend with the round head (finer = slower to build)
const HEAD_R := 0.53                # the head is almost a ball of this radius: face positions and sizes are measured ALONG its skin
const MAP_STEP := 3.0               # the skin's distance from the middle of the head is measured every this many degrees...
const MAP_YAW := 129.0              # ...from -this to +this left / right...
const MAP_PITCH := 87.0             # ...and from -this to +this down / up
const BLACK := Color(0.06, 0.05, 0.06)
const WHITE := Color(0.97, 0.97, 0.95)
const MOUTH_COLOR := Color(0.14, 0.03, 0.05)
const CLOWN_RED := Color(0.92, 0.2, 0.2)
const CARROT := Color(1.0, 0.55, 0.1)

const EYE_NAMES := ["Dots", "Googly", "Big ovals", "Happy", "Angry", "X eyes"]
const NOSE_NAMES := ["Button", "Triangle", "Clown", "Line", "Nostrils", "Carrot", "None"]
const MOUTH_NAMES := ["Smile", "Flat", "Oval", "Big grin", "Grumpy"]

# The mouth is a strip: its centre line is  c0 + k * x^2  (x from -1 to 1, so k > 0 = a smile, k < 0 = a frown),
# w = half width, th = thickness of the line when it is shut, h0 = extra height when shut (a round "o"),
# H = how much further the lower lip drops when it is fully open, p = how round the ends are (lower = squarer).
const MOUTHS := [
	{"w": 0.17, "k": 0.06, "c0": -0.015, "th": 0.028, "h0": 0.0, "H": 0.11, "p": 0.6},    # Smile
	{"w": 0.13, "k": 0.0, "c0": 0.0, "th": 0.026, "h0": 0.0, "H": 0.10, "p": 0.4},        # Flat
	{"w": 0.065, "k": 0.0, "c0": -0.02, "th": 0.02, "h0": 0.07, "H": 0.09, "p": 0.5},     # Oval
	{"w": 0.24, "k": 0.10, "c0": -0.03, "th": 0.034, "h0": 0.02, "H": 0.15, "p": 0.5},    # Big grin
	{"w": 0.14, "k": -0.06, "c0": 0.015, "th": 0.028, "h0": 0.0, "H": 0.09, "p": 0.6},    # Grumpy
]

# the sliders: [min, max]. Positions are metres from the middle of the head (up = more), sizes are multipliers.
const RANGES := {
	"eye_gap": Vector2(0.10, 0.34),     # distance from the middle of the face to each eye
	"eye_y": Vector2(-0.10, 0.32),
	"eye_size": Vector2(0.6, 1.7),
	"nose_y": Vector2(-0.22, 0.18),
	"nose_size": Vector2(0.6, 1.8),
	"mouth_y": Vector2(-0.44, -0.05),
	"mouth_size": Vector2(0.6, 1.6),
}
# the default face: dot eyes, a button nose and a smile
const DEFAULTS := {
	"eyes": 0, "nose": 0, "mouth": 0,
	"eye_gap": 0.20, "eye_y": 0.12, "eye_size": 1.0,
	"nose_y": -0.04, "nose_size": 1.0,
	"mouth_y": -0.20, "mouth_size": 1.0,
}

var _layers := 1
var _skin := Color(0.9, 0.75, 0.42)
var _settings: Dictionary = {}
var _eye_nodes: Array = []
var _mouth_root: Node3D
var _mouth_mi: MeshInstance3D
var _mouth_open := 0
var _mouth_frames := {}              # opening step -> baked mesh (built the first time it is needed)
var _mats := {}
var _o := Vector2.ZERO               # position on the face and scale of the feature being built (for _add)
var _sc := 1.0
var _hm := {}                       # the measured surface of the head (see _surface_map); empty = a plain ball
const MESH_CACHE_MAX := 800          # finished shapes kept for reuse (other characters, the other slider positions, scene changes)
const PREWARM_AFTER := 0.4           # seconds after a change before the talking mouths are built ahead of time (one per frame)
static var _mesh_cache := {}         # what went into a shape -> the finished mesh
var _prewarm_wait := 0.0
var _prewarm_step := 1
static var _hm_cache := {}          # mesh id -> surface map (measured once, shared by every character)

func _init() -> void:
	position = Vector3(0.0, HEAD_CENTER_Y, 0.0)   # (the middle of the head: every feature is placed on the skin around it)

# ---------- the settings dictionary ----------
static func default_face() -> Dictionary:
	return DEFAULTS.duplicate()

static func _num(v, fallback: float) -> float:
	if typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT:
		var f := float(v)
		return f if is_finite(f) else fallback
	return fallback

# whatever came in (a saved file, the network): a complete, valid face
static func clean(d) -> Dictionary:
	var out := default_face()
	if typeof(d) != TYPE_DICTIONARY:
		return out
	out["eyes"] = clampi(int(_num(d.get("eyes"), 0.0)), 0, EYE_NAMES.size() - 1)
	out["nose"] = clampi(int(_num(d.get("nose"), 0.0)), 0, NOSE_NAMES.size() - 1)
	out["mouth"] = clampi(int(_num(d.get("mouth"), 0.0)), 0, MOUTH_NAMES.size() - 1)
	for key in RANGES:
		var r: Vector2 = RANGES[key]
		out[key] = clampf(_num(d.get(key), float(DEFAULTS[key])), r.x, r.y)
	return out

static func random_face() -> Dictionary:
	var out := default_face()
	out["eyes"] = randi() % EYE_NAMES.size()
	out["nose"] = randi() % NOSE_NAMES.size()
	out["mouth"] = randi() % MOUTH_NAMES.size()
	for key in RANGES:
		var r: Vector2 = RANGES[key]
		var mid := float(DEFAULTS[key])
		out[key] = clampf(mid + randf_range(-0.5, 0.5) * (r.y - r.x) * 0.6, r.x, r.y)   # (not the whole range: most random faces should still be a face)
	return out

# ---------- building ----------
# head_mesh: the mesh of the Head node. The face is wrapped onto its real surface, so nothing floats in front of the round head.
func rebuild(settings: Dictionary, skin: Color, layers: int, head_mesh: Mesh = null) -> void:
	_settings = clean(settings)
	_skin = skin
	_layers = layers
	_hm = _surface_map(head_mesh) if head_mesh != null else {}
	_prewarm_wait = PREWARM_AFTER
	_prewarm_step = 1
	set_process(true)
	for c in get_children():
		remove_child(c)
		c.queue_free()
	_eye_nodes.clear()
	var s := _settings
	# eyes (both are built with the same code, the second one is the mirror image)
	for side in [-1.0, 1.0]:
		_o = Vector2(side * float(s["eye_gap"]), float(s["eye_y"]))
		_sc = float(s["eye_size"])
		var e := Node3D.new()
		e.transform = _frame(_o, _sc)
		add_child(e)
		_build_eye(e, int(s["eyes"]), side)
		_eye_nodes.append(e)
	# nose
	_o = Vector2(0.0, float(s["nose_y"]))
	_sc = float(s["nose_size"])
	var nose := Node3D.new()
	nose.transform = _frame(_o, _sc)
	add_child(nose)
	_build_nose(nose, int(s["nose"]))
	# mouth (its mesh is redrawn by set_mouth)
	_mouth_root = Node3D.new()
	_mouth_root.transform = _frame(Vector2(0.0, float(s["mouth_y"])), float(s["mouth_size"]))
	add_child(_mouth_root)
	_mouth_mi = MeshInstance3D.new()
	_mouth_mi.material_override = _mat(MOUTH_COLOR)
	_mouth_mi.layers = _layers
	_mouth_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mouth_root.add_child(_mouth_mi)
	_mouth_frames.clear()
	_mouth_open = 0
	_mouth_mi.mesh = _mouth_frame(0)

func set_blink(k: float) -> void:
	var size := float(_settings.get("eye_size", 1.0))
	for e in _eye_nodes:
		(e as Node3D).scale = Vector3(size, size * clampf(k, 0.08, 1.0), 1.0)

func set_mouth(open: float) -> void:
	if _mouth_mi == null:
		return
	var step := roundi(clampf(open, 0.0, 1.0) * MOUTH_STEPS)
	if step == _mouth_open:
		return
	_mouth_open = step
	_mouth_mi.mesh = _mouth_frame(step)

func _mouth_frame(step: int) -> Mesh:
	if not _mouth_frames.has(step):
		_mouth_frames[step] = _mouth_mesh(int(_settings["mouth"]), float(step) / MOUTH_STEPS)
	return _mouth_frames[step]

func _mat(color: Color) -> StandardMaterial3D:
	if _mats.has(color):
		return _mats[color]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 1.0
	m.cull_mode = BaseMaterial3D.CULL_DISABLED   # (it doesn't matter which way a triangle is wound)
	_mats[color] = m
	return m

# one shape (a list of triangles in the XY plane of its node) in one colour. 'order' puts it in front of shapes with a lower number.
# origin / scl = where the node sits in the face and how big it is (needed to find the head's surface under each point)
func _add(parent: Node3D, tris: PackedVector2Array, color: Color, order: int, origin: Vector2, scl: float) -> void:
	if tris.is_empty():
		return
	var mi := MeshInstance3D.new()
	mi.mesh = _surface_mesh(tris, origin, scl, order)
	mi.material_override = _mat(color)
	mi.layers = _layers
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)

# cut the triangles up (so they can bend), then lay every corner on the head's surface, SURFACE_GAP above it
func _surface_mesh(tris: PackedVector2Array, origin: Vector2, scl: float, order: int, max_edge := MAX_EDGE) -> Mesh:
	# the same shape in the same place gives the same mesh: build it once. (Meshes are never changed afterwards, so they can be shared.)
	var key := hash([tris, origin, scl, order, max_edge, _hm.get("id", 0)])
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var lift := SURFACE_GAP + LAYER_STEP * order
	var frame := _frame(origin, scl)          # the node this mesh hangs on
	var to_local := frame.affine_inverse()
	var normal_basis := frame.basis.transposed()
	var mid := _direction(origin)
	var right := Vector3.UP.cross(mid).normalized()
	var up := mid.cross(right)
	# Neighbouring triangles share their corners: each spot is laid on the skin once and then only referred to by its number.
	var seen := {}
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	var work := PackedVector2Array(tris.slice(0, tris.size() - tris.size() % 3))
	var limit := (max_edge / scl) * (max_edge / scl)
	while not work.is_empty():
		var n := work.size()
		var a := work[n - 3]
		var b := work[n - 2]
		var c := work[n - 1]
		work.resize(n - 3)
		# too big? Halve the LONGEST edge only (both neighbours halve a shared edge at the same spot, so no cracks open). Cutting
		# all three edges made thousands of tiny slivers out of the long thin triangles of a mouth or a brow.
		var ab := a.distance_squared_to(b)
		var bc := b.distance_squared_to(c)
		var ca := c.distance_squared_to(a)
		if maxf(ab, maxf(bc, ca)) > limit:
			if ab >= bc and ab >= ca:
				var m := (a + b) * 0.5
				work.append_array([a, m, c, m, b, c])
			elif bc >= ca:
				var m := (b + c) * 0.5
				work.append_array([b, m, a, m, c, a])
			else:
				var m := (c + a) * 0.5
				work.append_array([c, m, b, m, a, b])
			continue
		for v: Vector2 in [a, b, c]:
			var at: int = seen.get(v, -1)
			if at < 0:
				# Walk from the feature's middle along the skin, as far and in the direction the flat drawing says. So a shape
				# keeps its size and form wherever it sits, also far to the side or high up.
				var off := v * scl
				var dir := mid
				var dist := off.length()
				if dist > 0.00001:
					var ang := dist / HEAD_R
					dir = mid * cos(ang) + (right * off.x + up * off.y) / dist * sin(ang)
				at = verts.size()
				seen[v] = at
				normals.append((normal_basis * dir).normalized())
				verts.append(to_local * (dir * (_surface_r(dir) + lift)))
			indices.append(at)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	if _mesh_cache.size() >= MESH_CACHE_MAX:
		_mesh_cache.clear()
	_mesh_cache[key] = mesh
	return mesh

# The mouth has a dozen opening steps. They are built ahead of time, one per frame, so the first word doesn't stutter.
func _process(delta: float) -> void:
	if _prewarm_wait > 0.0:
		_prewarm_wait -= delta
		return
	if _mouth_root == null or _prewarm_step > MOUTH_STEPS:
		set_process(false)
		return
	_mouth_frame(_prewarm_step)
	_prewarm_step += 1

# ---------- the head's surface ----------
# which way from the middle of the head a spot on the face lies (p = metres along the skin right / up of the face's middle)
static func _direction(p: Vector2) -> Vector3:
	var d := p.length()
	if d < 0.00001:
		return Vector3(0.0, 0.0, 1.0)
	var ang := d / HEAD_R
	return Vector3(p.x / d * sin(ang), p.y / d * sin(ang), cos(ang))

# where a feature's node sits: on the skin, facing straight out of it, upright
func _frame(p: Vector2, scl: float) -> Transform3D:
	var out := _direction(p)
	var right := Vector3.UP.cross(out).normalized()
	var up := out.cross(right)
	return Transform3D(Basis(right * scl, up * scl, out), out * _surface_r(out))

# The head is a low-poly rounded shape. It is measured once: in every direction from its middle, how far away is the skin?
static func _surface_map(mesh: Mesh) -> Dictionary:
	var key := mesh.get_instance_id()
	if _hm_cache.has(key):
		return _hm_cache[key]
	var w := int(round(2.0 * MAP_YAW / MAP_STEP)) + 1
	var h := int(round(2.0 * MAP_PITCH / MAP_STEP)) + 1
	var r := PackedFloat32Array()
	r.resize(w * h)
	var f := mesh.get_faces()
	var centre := Vector3(0.0, HEAD_CENTER_Y, 0.0)
	for iy in h:
		var pitch := deg_to_rad(-MAP_PITCH + iy * MAP_STEP)
		for ix in w:
			var yaw := deg_to_rad(-MAP_YAW + ix * MAP_STEP)
			var dir := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
			var far := 0.0
			for i in range(0, f.size() - 2, 3):
				var hit = Geometry3D.ray_intersects_triangle(centre, dir, f[i], f[i + 1], f[i + 2])
				if hit != null:
					far = maxf(far, centre.distance_to(hit))
			r[iy * w + ix] = far if far > 0.0 else HEAD_R
	# The low-poly head has creases between its flat sides. Layers lying on top of each other (a pupil on an eye) would be cut
	# differently by them and flicker, so the measured surface is smoothed, but never to more than 3 mm under the real skin.
	var raw := r.duplicate()
	for _pass in 2:
		var out := r.duplicate()
		for iy in range(1, h - 1):
			for ix in range(1, w - 1):
				var sum := 0.0
				for dy in range(-1, 2):
					for dx in range(-1, 2):
						sum += r[(iy + dy) * w + ix + dx]
				out[iy * w + ix] = sum / 9.0
		r = out
	for i in r.size():
		r[i] = maxf(r[i], raw[i] - SMOOTH_SLACK)
	var hm := {"w": w, "h": h, "r": r, "id": key}
	_hm_cache[key] = hm
	return hm

# how far the skin is from the middle of the head in this direction (smooth between the measured points)
func _surface_r(dir: Vector3) -> float:
	if _hm.is_empty():
		return HEAD_R
	var w: int = _hm["w"]
	var h: int = _hm["h"]
	var r: PackedFloat32Array = _hm["r"]
	var fx := clampf((rad_to_deg(atan2(dir.x, dir.z)) + MAP_YAW) / MAP_STEP, 0.0, w - 1.001)
	var fy := clampf((rad_to_deg(asin(clampf(dir.y, -1.0, 1.0))) + MAP_PITCH) / MAP_STEP, 0.0, h - 1.001)
	var ix := int(fx)
	var iy := int(fy)
	var tx := fx - ix
	var low := lerpf(r[iy * w + ix], r[iy * w + ix + 1], tx)
	var high := lerpf(r[(iy + 1) * w + ix], r[(iy + 1) * w + ix + 1], tx)
	return lerpf(low, high, fy - iy)

# ---------- shapes ----------
static func _ellipse(cx: float, cy: float, rx: float, ry: float, segs := 16) -> PackedVector2Array:
	var t := PackedVector2Array()
	var c := Vector2(cx, cy)
	for i in segs:
		var a0 := TAU * i / segs
		var a1 := TAU * (i + 1) / segs
		t.append(c)
		t.append(c + Vector2(cos(a0) * rx, sin(a0) * ry))
		t.append(c + Vector2(cos(a1) * rx, sin(a1) * ry))
	return t

static func _bar(cx: float, cy: float, w: float, h: float, ang: float) -> PackedVector2Array:
	var c := Vector2(cx, cy)
	var p0 := c + Vector2(-w * 0.5, -h * 0.5).rotated(ang)
	var p1 := c + Vector2(w * 0.5, -h * 0.5).rotated(ang)
	var p2 := c + Vector2(w * 0.5, h * 0.5).rotated(ang)
	var p3 := c + Vector2(-w * 0.5, h * 0.5).rotated(ang)
	return PackedVector2Array([p0, p1, p2, p0, p2, p3])

static func _tri(a: Vector2, b: Vector2, c: Vector2) -> PackedVector2Array:
	return PackedVector2Array([a, b, c])

# a thick curved line along a circle, from angle a0 to a1 (radians, 0 = to the right, PI/2 = up)
static func _arc(cx: float, cy: float, r: float, thick: float, a0: float, a1: float, segs := 10) -> PackedVector2Array:
	var t := PackedVector2Array()
	var c := Vector2(cx, cy)
	for i in segs:
		var u0 := lerpf(a0, a1, float(i) / segs)
		var u1 := lerpf(a0, a1, float(i + 1) / segs)
		var in0 := c + Vector2(cos(u0), sin(u0)) * (r - thick * 0.5)
		var out0 := c + Vector2(cos(u0), sin(u0)) * (r + thick * 0.5)
		var in1 := c + Vector2(cos(u1), sin(u1)) * (r - thick * 0.5)
		var out1 := c + Vector2(cos(u1), sin(u1)) * (r + thick * 0.5)
		t.append_array([in0, out0, out1, in0, out1, in1])
	return t

# ---------- the features ----------
# 'side' is -1 for the eye on the left of the picture, +1 for the one on the right
func _build_eye(p: Node3D, style: int, side: float) -> void:
	match style:
		0:   # Dots
			_add(p, _ellipse(0.0, 0.0, 0.045, 0.062), BLACK, 0, _o, _sc)
			_add(p, _ellipse(0.015, 0.022, 0.014, 0.016, 10), WHITE, 1, _o, _sc)
		1:   # Googly
			_add(p, _ellipse(0.0, 0.0, 0.105, 0.105, 20), BLACK, 0, _o, _sc)
			_add(p, _ellipse(0.0, 0.0, 0.088, 0.088, 20), WHITE, 1, _o, _sc)
			_add(p, _ellipse(0.0, -0.02, 0.045, 0.045), BLACK, 2, _o, _sc)
			_add(p, _ellipse(0.012, -0.006, 0.013, 0.013, 10), WHITE, 3, _o, _sc)
		2:   # Big ovals
			_add(p, _ellipse(0.0, 0.0, 0.06, 0.115, 18), BLACK, 0, _o, _sc)
			_add(p, _ellipse(0.02, 0.045, 0.02, 0.026, 10), WHITE, 1, _o, _sc)
		3:   # Happy (a ^ shaped arc)
			_add(p, _arc(0.0, -0.035, 0.075, 0.03, deg_to_rad(15.0), deg_to_rad(165.0)), BLACK, 0, _o, _sc)
		4:   # Angry (a dot under a slanted eyebrow: the inner end is lower)
			_add(p, _ellipse(0.0, -0.01, 0.05, 0.056), BLACK, 0, _o, _sc)
			_add(p, _ellipse(0.015, 0.012, 0.013, 0.014, 10), WHITE, 1, _o, _sc)
			_add(p, _bar(0.0, 0.085, 0.17, 0.034, side * 0.45), BLACK, 0, _o, _sc)
		5:   # X eyes
			var x := _bar(0.0, 0.0, 0.15, 0.03, PI / 4.0)
			x.append_array(_bar(0.0, 0.0, 0.15, 0.03, -PI / 4.0))
			_add(p, x, BLACK, 0, _o, _sc)

func _build_nose(p: Node3D, style: int) -> void:
	var dark := _skin.darkened(0.3)
	match style:
		0:   # Button
			_add(p, _ellipse(0.0, 0.0, 0.05, 0.042), _skin.darkened(0.2), 0, _o, _sc)
		1:   # Triangle
			_add(p, _tri(Vector2(-0.05, -0.035), Vector2(0.05, -0.035), Vector2(0.0, 0.06)), dark, 0, _o, _sc)
		2:   # Clown
			_add(p, _ellipse(0.0, 0.0, 0.08, 0.08, 20), CLOWN_RED, 0, _o, _sc)
			_add(p, _ellipse(0.025, 0.03, 0.02, 0.016, 10), WHITE, 1, _o, _sc)
		3:   # Line (an L)
			var l := _bar(0.0, 0.005, 0.024, 0.1, 0.0)
			l.append_array(_bar(0.03, -0.04, 0.08, 0.024, 0.0))
			_add(p, l, dark, 0, _o, _sc)
		4:   # Nostrils
			var n := _ellipse(-0.032, 0.0, 0.017, 0.024, 10)
			n.append_array(_ellipse(0.032, 0.0, 0.017, 0.024, 10))
			_add(p, n, dark, 0, _o, _sc)
		5:   # Carrot
			_add(p, _tri(Vector2(-0.045, 0.05), Vector2(0.045, 0.05), Vector2(0.0, -0.085)), CARROT, 0, _o, _sc)

# the mouth as one mesh for the given openness (see MOUTHS for what the numbers mean)
func _mouth_mesh(style: int, open: float) -> Mesh:
	var m: Dictionary = MOUTHS[clampi(style, 0, MOUTHS.size() - 1)]
	var w: float = m["w"]
	var n := 16
	var top := PackedVector2Array()
	var bottom := PackedVector2Array()
	for i in n + 1:
		var x := -1.0 + 2.0 * i / n
		var prof := pow(maxf(0.0, 1.0 - x * x), float(m["p"]))
		var c: float = float(m["c0"]) + float(m["k"]) * x * x
		var th: float = m["th"]
		var h0: float = m["h0"]
		top.append(Vector2(x * w, c + th * 0.5 + h0 * 0.5 * prof))
		bottom.append(Vector2(x * w, c - th * 0.5 - (h0 * 0.5 + open * float(m["H"])) * prof))
	var tris := PackedVector2Array()
	for i in n:
		tris.append_array([top[i], bottom[i], top[i + 1], top[i + 1], bottom[i], bottom[i + 1]])
	return _surface_mesh(tris, Vector2(0.0, float(_settings["mouth_y"])), float(_settings["mouth_size"]), 0, MOUTH_EDGE)
