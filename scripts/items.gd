extends RefCounted
# Things bought in the shop, picked up in the waiting room (3 per player) and used up in a heist. All numbers are here.
# "who" = the only role that can use it.

const BAG_SIZE := 3              # slots per player
const EXTRA_TIME := 60.0         # seconds the Extra Minutes add
const ENERGY_TIME := 20.0     # seconds of endless stamina
const SMOKE_TIME := 6.0       # seconds the guards can't see him
const LOZENGE_TIME := 30.0    # seconds his voice doesn't alert guards
const CHICKEN_DELAY := 4.0    # seconds until the chicken squeaks and a guard comes to it
const LIST := [
	{"id": "energy", "who": "Runner", "name": "Energy Drink", "price": 100, "info": "Endless stamina for 20 s."},
	{"id": "smoke", "who": "Runner", "name": "Smoke Bomb", "price": 180, "info": "Guards can't see you for 6 s."},
	{"id": "lozenge", "who": "Runner", "name": "Throat Lozenge", "price": 120, "info": "Guards ignore your voice for 30 s."},
	{"id": "chicken", "who": "Runner", "name": "Rubber Chicken", "price": 140, "info": "Drop it and run. It squeaks after 4 s and lures a guard."},
	{"id": "bribe", "who": "Runner", "name": "Hush Money", "price": 220, "info": "Removes 1 alarm point."},
	{"id": "dart", "who": "Runner", "name": "Sleep Dart", "price": 160, "info": "Aim at a guard: he sleeps 14 s."},
	{"id": "fixkit", "who": "Handler", "name": "Fix-it Kit", "price": 150, "info": "Fixes every broken thing in the room."},
	{"id": "skipper", "who": "Handler", "name": "Captcha Skipper", "price": 140, "info": "Charges all Hacker buttons."},
	{"id": "minutes", "who": "Handler", "name": "Extra Minutes", "price": 200, "info": "60 more seconds on the heist clock."},
	{"id": "jammer", "who": "Handler", "name": "Gate Jammer", "price": 120, "info": "Switches off the laser gates for a moment."},
]

static func get_item(id: String) -> Dictionary:
	for it in LIST:
		if it["id"] == id:
			return it
	return {}

# a flat icon in a 48 x 48 square at "o"
static func draw_icon(c: CanvasItem, id: String, o: Vector2) -> void:
	var ink := Color(0.15, 0.1, 0.08)
	match id:
		"dart":
			c.draw_line(o + Vector2(10, 38), o + Vector2(34, 14), Color(0.7, 0.75, 0.8), 6.0)
			c.draw_colored_polygon(PackedVector2Array([o + Vector2(32, 10), o + Vector2(42, 6), o + Vector2(38, 16)]), ink)
			c.draw_colored_polygon(PackedVector2Array([o + Vector2(4, 36), o + Vector2(14, 34), o + Vector2(12, 44)]), Color(0.9, 0.2, 0.2))
		"fixkit":
			c.draw_rect(Rect2(o + Vector2(6, 16), Vector2(36, 26)), Color(0.85, 0.2, 0.2))
			c.draw_rect(Rect2(o + Vector2(17, 9), Vector2(14, 7)), ink, false, 3.0)
			c.draw_rect(Rect2(o + Vector2(21, 21), Vector2(6, 16)), Color.WHITE)
			c.draw_rect(Rect2(o + Vector2(16, 26), Vector2(16, 6)), Color.WHITE)
		"skipper":
			c.draw_rect(Rect2(o + Vector2(8, 8), Vector2(32, 32)), Color(0.26, 0.52, 0.96))
			c.draw_polyline(PackedVector2Array([o + Vector2(14, 25), o + Vector2(22, 33), o + Vector2(35, 15)]), Color.WHITE, 5.0)
		"minutes":
			c.draw_circle(o + Vector2(24, 26), 18, Color(0.95, 0.95, 0.9))
			c.draw_arc(o + Vector2(24, 26), 18, 0, TAU, 32, ink, 3.0)
			c.draw_line(o + Vector2(24, 26), o + Vector2(24, 13), ink, 3.0)
			c.draw_line(o + Vector2(24, 26), o + Vector2(33, 30), ink, 3.0)
		"jammer":
			c.draw_rect(Rect2(o + Vector2(14, 18), Vector2(20, 26)), Color(0.25, 0.27, 0.32))
			c.draw_line(o + Vector2(20, 18), o + Vector2(16, 6), ink, 3.0)
			c.draw_line(o + Vector2(4, 30), o + Vector2(44, 30), Color(1, 0.2, 0.2), 3.0)
		"energy":
			c.draw_rect(Rect2(o + Vector2(13, 8), Vector2(22, 36)), Color(0.15, 0.55, 0.95))
			c.draw_rect(Rect2(o + Vector2(15, 4), Vector2(18, 4)), Color(0.75, 0.78, 0.82))
			c.draw_colored_polygon(PackedVector2Array([o + Vector2(27, 12), o + Vector2(17, 28), o + Vector2(23, 28), o + Vector2(20, 40), o + Vector2(32, 23), o + Vector2(25, 23)]), Color(1, 0.85, 0.1))
		"smoke":
			c.draw_circle(o + Vector2(22, 30), 14, ink)
			c.draw_rect(Rect2(o + Vector2(27, 11), Vector2(9, 9)), ink)
			for p in [Vector3(36, 10, 6), Vector3(41, 19, 5), Vector3(30, 5, 4)]:
				c.draw_circle(o + Vector2(p.x, p.y), p.z, Color(0.6, 0.62, 0.66))
		"lozenge":
			c.draw_circle(o + Vector2(24, 24), 15, Color(0.95, 0.35, 0.5))
			c.draw_arc(o + Vector2(24, 24), 8, 0.5, 4.5, 16, Color.WHITE, 3.0)
			for side in [-1.0, 1.0]:
				c.draw_colored_polygon(PackedVector2Array([o + Vector2(24 + side * 14, 24), o + Vector2(24 + side * 23, 14), o + Vector2(24 + side * 23, 34)]), Color(1, 0.65, 0.75))
		"chicken":
			c.draw_circle(o + Vector2(20, 30), 13, Color(1, 0.85, 0.15))
			c.draw_rect(Rect2(o + Vector2(24, 14), Vector2(8, 18)), Color(1, 0.85, 0.15))
			c.draw_circle(o + Vector2(29, 13), 8, Color(1, 0.85, 0.15))
			c.draw_circle(o + Vector2(28, 5), 4, Color(0.9, 0.2, 0.2))
			c.draw_colored_polygon(PackedVector2Array([o + Vector2(36, 11), o + Vector2(45, 15), o + Vector2(36, 18)]), Color(1, 0.5, 0.1))
			c.draw_circle(o + Vector2(31, 12), 2, ink)
		"bribe":
			c.draw_rect(Rect2(o + Vector2(5, 14), Vector2(38, 22)), Color(0.3, 0.7, 0.4))
			c.draw_circle(o + Vector2(24, 25), 7, Color(0.85, 0.95, 0.85))
			c.draw_rect(Rect2(o + Vector2(5, 14), Vector2(38, 22)), Color(0.15, 0.4, 0.2), false, 2.0)

# the look of one product
static func visual(id: String, gear: Dictionary = {}) -> Node3D:
	var n := Node3D.new()
	var add := func(mesh: Mesh, at: Vector3, color: Color):
		var m := MeshInstance3D.new()
		m.mesh = mesh
		m.position = at
		var mat := StandardMaterial3D.new()
		mat.albedo_color = color
		m.material_override = mat
		n.add_child(m)
	var box := func(size: Vector3) -> BoxMesh:
		var b := BoxMesh.new()
		b.size = size
		return b
	var ball := func(r: float) -> SphereMesh:
		var s := SphereMesh.new()
		s.radius = r
		s.height = r * 2.0
		return s
	var tube := func(r: float, h: float) -> CylinderMesh:
		var c := CylinderMesh.new()
		c.top_radius = r
		c.bottom_radius = r
		c.height = h
		return c
	match id:
		"dart":
			add.call(box.call(Vector3(0.035, 0.035, 0.22)), Vector3.ZERO, Color(0.75, 0.78, 0.84))
			add.call(box.call(Vector3(0.012, 0.012, 0.09)), Vector3(0, 0, -0.15), Color(0.15, 0.15, 0.17))
			add.call(box.call(Vector3(0.11, 0.015, 0.06)), Vector3(0, 0, 0.11), Color(0.9, 0.2, 0.2))
			add.call(box.call(Vector3(0.015, 0.11, 0.06)), Vector3(0, 0, 0.11), Color(0.9, 0.2, 0.2))
		"fixkit":
			add.call(box.call(Vector3(0.26, 0.17, 0.12)), Vector3.ZERO, Color(0.85, 0.2, 0.2))
			add.call(box.call(Vector3(0.035, 0.11, 0.125)), Vector3.ZERO, Color.WHITE)
			add.call(box.call(Vector3(0.11, 0.035, 0.125)), Vector3.ZERO, Color.WHITE)
		"skipper":
			add.call(box.call(Vector3(0.2, 0.2, 0.05)), Vector3.ZERO, Color(0.26, 0.52, 0.96))
			add.call(box.call(Vector3(0.1, 0.1, 0.06)), Vector3.ZERO, Color.WHITE)
		"minutes":
			add.call(tube.call(0.11, 0.05), Vector3.ZERO, Color(0.95, 0.95, 0.9))
			add.call(box.call(Vector3(0.012, 0.055, 0.08)), Vector3(0, 0.02, 0.02), Color(0.15, 0.1, 0.1))
		"jammer":
			add.call(box.call(Vector3(0.13, 0.2, 0.07)), Vector3.ZERO, Color(0.25, 0.27, 0.32))
			add.call(box.call(Vector3(0.015, 0.11, 0.015)), Vector3(-0.04, 0.15, 0), Color(0.1, 0.1, 0.1))
			add.call(ball.call(0.025), Vector3(0.02, 0.05, 0.035), Color(1.0, 0.2, 0.2))
		"energy":
			add.call(tube.call(0.07, 0.22), Vector3.ZERO, Color(0.15, 0.55, 0.95))
			add.call(tube.call(0.06, 0.02), Vector3(0, 0.12, 0), Color(0.8, 0.82, 0.86))
			add.call(tube.call(0.072, 0.05), Vector3.ZERO, Color(1.0, 0.85, 0.1))
		"smoke":
			add.call(ball.call(0.1), Vector3.ZERO, Color(0.12, 0.1, 0.1))
			add.call(tube.call(0.035, 0.05), Vector3(0, 0.11, 0), Color(0.3, 0.3, 0.33))
		"lozenge":
			add.call(tube.call(0.1, 0.09), Vector3.ZERO, Color(0.95, 0.35, 0.5))
			add.call(tube.call(0.05, 0.095), Vector3.ZERO, Color.WHITE)
		"chicken":
			add.call(ball.call(0.085), Vector3(0, -0.02, 0), Color(1.0, 0.85, 0.15))
			add.call(ball.call(0.055), Vector3(0.06, 0.08, 0), Color(1.0, 0.85, 0.15))
			add.call(box.call(Vector3(0.05, 0.025, 0.04)), Vector3(0.12, 0.07, 0), Color(1.0, 0.5, 0.1))
			add.call(box.call(Vector3(0.03, 0.035, 0.02)), Vector3(0.06, 0.14, 0), Color(0.9, 0.2, 0.2))
		"bribe":
			for i in 3:
				add.call(box.call(Vector3(0.24, 0.035, 0.13)), Vector3(0, i * 0.04 - 0.04, 0), Color(0.3, 0.7, 0.4))
			add.call(box.call(Vector3(0.06, 0.125, 0.135)), Vector3.ZERO, Color(0.95, 0.95, 0.85))
		_:   # equipment: a retail box, one colour per category, more stripes = better
			var color: Color = {"bodycam": Color(0.85, 0.3, 0.25), "cables": Color(0.95, 0.65, 0.15), "mic": Color(0.5, 0.35, 0.75), "cooling": Color(0.2, 0.65, 0.8)}[gear["cat"]]
			add.call(box.call(Vector3(0.28, 0.24, 0.2)), Vector3.ZERO, color)
			for i in int(gear["tier"]):
				add.call(box.call(Vector3(0.285, 0.022, 0.205)), Vector3(0, -0.085 + i * 0.045, 0), Color.WHITE)
	return n

# a few balls that disappear again: smoke, or a chicken on the floor
static func puff(parent: Node3D, spot: Vector3, color: Color, radius: float, count: int, seconds: float) -> void:
	var holder := Node3D.new()
	parent.add_child(holder)
	holder.global_position = spot
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if color.a < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	for i in count:
		var ball := MeshInstance3D.new()
		var mesh := SphereMesh.new()
		mesh.radius = radius
		mesh.height = radius * 2.0
		ball.mesh = mesh
		ball.material_override = mat
		ball.position = Vector3(0, radius, 0) if count == 1 else Vector3(randf_range(-0.8, 0.8), randf_range(0.2, 1.7), randf_range(-0.8, 0.8))
		holder.add_child(ball)
	parent.get_tree().create_timer(seconds).timeout.connect(holder.queue_free)
