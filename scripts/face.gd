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
const HM_STEP := 0.01               # the head's surface is measured on a grid this fine (metres)...
const HM_HALF_X := 0.56             # ...covering x from -this to +this...
const HM_Y0 := -0.06                # ...and y from here...
const HM_Y1 := 1.06                 # ...to here (Head-node space)
const FLAT_Z := 0.5247              # used only if the head mesh is not known: a flat front at the cube's front face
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
var _o := Vector2.ZERO               # origin and scale of the feature being built (for _add)
var _sc := 1.0
var _hm := {}                       # the measured surface of the head (see _heightmap); empty = flat
static var _hm_cache := {}          # mesh id -> heightmap (measured once, shared by every character)

func _init() -> void:
	position = Vector3(0.0, HEAD_CENTER_Y, 0.0)   # (the shapes carry their own z: they follow the surface of the head)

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
	_hm = _heightmap(head_mesh) if head_mesh != null else {}
	for c in get_children():
		remove_child(c)
		c.queue_free()
	_eye_nodes.clear()
	var s := _settings
	# eyes (both are built with the same code, the second one is the mirror image)
	var eyes_root := Node3D.new()
	eyes_root.position = Vector3(0.0, float(s["eye_y"]), 0.0)
	add_child(eyes_root)
	for side in [-1.0, 1.0]:
		var e := Node3D.new()
		e.position = Vector3(side * float(s["eye_gap"]), 0.0, 0.0)
		e.scale = Vector3(float(s["eye_size"]), float(s["eye_size"]), 1.0)
		eyes_root.add_child(e)
		_o = Vector2(side * float(s["eye_gap"]), float(s["eye_y"]))
		_sc = float(s["eye_size"])
		_build_eye(e, int(s["eyes"]), side)
		_eye_nodes.append(e)
	# nose
	var nose := Node3D.new()
	nose.position = Vector3(0.0, float(s["nose_y"]), 0.0)
	nose.scale = Vector3(float(s["nose_size"]), float(s["nose_size"]), 1.0)
	add_child(nose)
	_o = Vector2(0.0, float(s["nose_y"]))
	_sc = float(s["nose_size"])
	_build_nose(nose, int(s["nose"]))
	# mouth (its mesh is redrawn by set_mouth)
	_mouth_root = Node3D.new()
	_mouth_root.position = Vector3(0.0, float(s["mouth_y"]), 0.0)
	_mouth_root.scale = Vector3(float(s["mouth_size"]), float(s["mouth_size"]), 1.0)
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
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var lift := SURFACE_GAP + LAYER_STEP * order
	var work: Array = []
	for i in range(0, tris.size() - 2, 3):
		work.append([tris[i], tris[i + 1], tris[i + 2]])
	while not work.is_empty():
		var t: Array = work.pop_back()
		var a: Vector2 = t[0]
		var b: Vector2 = t[1]
		var c: Vector2 = t[2]
		var longest := maxf(a.distance_to(b), maxf(b.distance_to(c), c.distance_to(a))) * scl
		if longest > max_edge:
			var ab := (a + b) * 0.5
			var bc := (b + c) * 0.5
			var ca := (c + a) * 0.5
			work.append([a, ab, ca])
			work.append([ab, b, bc])
			work.append([ca, bc, c])
			work.append([ab, bc, ca])
			continue
		for v in t:
			var p: Vector2 = origin + (v as Vector2) * scl      # where this corner is on the face
			var hx := p.x
			var hy := p.y + HEAD_CENTER_Y                       # ...in the head's own space
			var nrm := _surface_normal(hx, hy)
			st.set_normal(nrm)
			# (on a steep part of the head the lift is made bigger, so the gap measured straight out from the skin stays the same)
			st.add_vertex(Vector3((v as Vector2).x, (v as Vector2).y, _surface_z(hx, hy) + lift / maxf(nrm.z, 0.45)))
	return st.commit()

# ---------- the head's surface ----------
# The head is a rounded shape, so a flat face in front of it would float. The mesh is measured once: for every point of a fine
# grid, how far forward (+Z) is the skin? (Every triangle is rasterised and the furthest one wins.)
static func _heightmap(mesh: Mesh) -> Dictionary:
	var key := mesh.get_instance_id()
	if _hm_cache.has(key):
		return _hm_cache[key]
	var w := int(ceil(2.0 * HM_HALF_X / HM_STEP)) + 1
	var h := int(ceil((HM_Y1 - HM_Y0) / HM_STEP)) + 1
	var z := PackedFloat32Array()
	z.resize(w * h)
	z.fill(-1000.0)
	var f := mesh.get_faces()
	for i in range(0, f.size() - 2, 3):
		var a := f[i]
		var b := f[i + 1]
		var c := f[i + 2]
		var det := (b.x - a.x) * (c.y - a.y) - (c.x - a.x) * (b.y - a.y)
		if absf(det) < 1e-9:
			continue   # edge-on: nothing to measure
		var x0 := maxi(0, int(floor((minf(a.x, minf(b.x, c.x)) + HM_HALF_X) / HM_STEP)))
		var x1 := mini(w - 1, int(ceil((maxf(a.x, maxf(b.x, c.x)) + HM_HALF_X) / HM_STEP)))
		var y0 := maxi(0, int(floor((minf(a.y, minf(b.y, c.y)) - HM_Y0) / HM_STEP)))
		var y1 := mini(h - 1, int(ceil((maxf(a.y, maxf(b.y, c.y)) - HM_Y0) / HM_STEP)))
		for gy in range(y0, y1 + 1):
			var py := HM_Y0 + gy * HM_STEP
			for gx in range(x0, x1 + 1):
				var px := -HM_HALF_X + gx * HM_STEP
				var l1 := ((px - a.x) * (c.y - a.y) - (c.x - a.x) * (py - a.y)) / det
				var l2 := ((b.x - a.x) * (py - a.y) - (px - a.x) * (b.y - a.y)) / det
				var l0 := 1.0 - l1 - l2
				if l0 < -0.0001 or l1 < -0.0001 or l2 < -0.0001:
					continue
				var zz := l0 * a.z + l1 * b.z + l2 * c.z
				if zz > z[gy * w + gx]:
					z[gy * w + gx] = zz
	# The low-poly head has creases between its flat sides. Layers lying on top of each other (a pupil on an eye) would be cut
	# differently by them and flicker, so the measured surface is smoothed (a blur that only looks at cells that have skin).
	var raw := z.duplicate()
	for _pass in 2:
		for horizontal in [true, false]:
			var out := PackedFloat32Array()
			out.resize(w * h)
			out.fill(-1000.0)
			for gy in h:
				for gx in w:
					var i := gy * w + gx
					if z[i] < -500.0:
						continue
					var sum := 0.0
					var cnt := 0
					for d in range(-2, 3):
						var j := (gy * w + gx + d) if horizontal else ((gy + d) * w + gx)
						var inside := (gx + d >= 0 and gx + d < w) if horizontal else (gy + d >= 0 and gy + d < h)
						if inside and z[j] > -500.0:
							sum += z[j]
							cnt += 1
					out[i] = sum / cnt
			z = out
	for i in z.size():   # ...but never more than 3 mm under the real skin (a ridge of the head must not poke through the face)
		if z[i] > -500.0:
			z[i] = maxf(z[i], raw[i] - SMOOTH_SLACK)
	var hm := {"w": w, "h": h, "z": z}
	_hm_cache[key] = hm
	return hm

# how far forward the skin is at (x, y) in the head's space (smooth between the grid points; points without skin are ignored)
func _surface_z(x: float, y: float) -> float:
	if _hm.is_empty():
		return FLAT_Z
	var w: int = _hm["w"]
	var h: int = _hm["h"]
	var z: PackedFloat32Array = _hm["z"]
	var fx := (x + HM_HALF_X) / HM_STEP
	var fy := (y - HM_Y0) / HM_STEP
	var ix := int(floor(fx))
	var iy := int(floor(fy))
	var tx := fx - ix
	var ty := fy - iy
	var sum := 0.0
	var wsum := 0.0
	for dy in 2:
		for dx in 2:
			var gx := ix + dx
			var gy := iy + dy
			if gx < 0 or gy < 0 or gx >= w or gy >= h:
				continue
			var v := z[gy * w + gx]
			if v < -500.0:
				continue
			var wt := (tx if dx == 1 else 1.0 - tx) * (ty if dy == 1 else 1.0 - ty)
			sum += v * wt
			wsum += wt
	if wsum < 0.0001:
		return 0.0   # no skin here (past the edge of the head): the shape sinks into the head and is not seen
	return sum / wsum

# the way the skin faces at (x, y), so the shapes are lit like the head around them (read straight from the grid: cheap)
func _surface_normal(x: float, y: float) -> Vector3:
	if _hm.is_empty():
		return Vector3(0.0, 0.0, 1.0)
	var w: int = _hm["w"]
	var h: int = _hm["h"]
	var z: PackedFloat32Array = _hm["z"]
	var gx := clampi(roundi((x + HM_HALF_X) / HM_STEP), 2, w - 3)
	var gy := clampi(roundi((y - HM_Y0) / HM_STEP), 2, h - 3)
	var zl := z[gy * w + gx - 2]
	var zr := z[gy * w + gx + 2]
	var zd := z[(gy - 2) * w + gx]
	var zu := z[(gy + 2) * w + gx]
	if zl < -500.0 or zr < -500.0 or zd < -500.0 or zu < -500.0:
		return Vector3(0.0, 0.0, 1.0)
	var d := 4.0 * HM_STEP
	return Vector3(-(zr - zl) / d, -(zu - zd) / d, 1.0).normalized()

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
