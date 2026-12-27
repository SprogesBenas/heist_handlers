class_name GuardRig
extends Node3D
# Loads character_guard.glb and animates it in code (no animations are needed in Blender), like character_rig.gd does for the Runner.
# The guard is the Runner's body, bigger, with a hat. His parts are found by name: Head, Cube (the torso), Hand_L, Hand_R, Foot_L, Foot_R, Hat.
#
# Animations (all made from how he moves and from the mode guard.gd gives him with set_mode):
#  - standing: breathing, and the head slowly looks around
#  - walking (patrolling): heavy, slow steps; the feet swing in arcs, the arms swing, the torso rocks from side to side
#  - going to check something (investigate): quicker steps, arms held ready in front, the head sweeps left and right
#  - chasing: long strides, leaning forward, arms pumping, the head locked on the target; a startle when the chase begins
#  - arresting: at the hiding box he reaches in and pulls (arms forward, torso rocking back and forth)
#  - knocked out (a rock hit him): he collapses: the pieces come off and fall on their own, exactly like the Runner's fall when he hits a wall
#    in a roll (the same small physics simulation), and when he wakes up they fly back together
#  - the head wobbles on springs when he speeds up or stops, the hat is stuck to his head, he leans into turns
# The model faces +Z in the file and Godot's forward is -Z, so the model is turned around inside here.

const MODEL_PATH := "res://assets/character_guard.glb"

enum Mode { PATROL, INVESTIGATE, CHASE, ARREST, KNOCKED }   # the same numbers as guard.gd's State

# --- walking (metres; he is 1.5x the Runner, so everything is 1.5x too) ---
const STRIDE_WALK := 1.9          # distance of one full step cycle (both feet) when strolling
const STRIDE_RUN := 3.4           # ...and when running
const STEP_LENGTH := 0.45         # how far a foot swings forward / back
const STEP_LIFT := 0.2            # how high a foot lifts
const HAND_SWING := 0.33
const BODY_BOB := 0.06            # the body hops up and down with the steps
const SQUASH := 0.03              # squash and stretch of the torso with the steps
const SWAY := 0.035               # radians the torso rocks from side to side when walking
const LEAN_RUN := 0.22            # radians he leans forward at full speed
const RUN_SPEED := 6.0            # the speed at which he counts as running flat out

# --- the head wobble (springs) ---
const HEAD_STIFFNESS := 60.0
const HEAD_DAMPING := 5.0
const HEAD_KICK := 0.45           # how hard a change of speed kicks the head (rad/s per m/s)
const HEAD_RUN_LAG := 0.2         # radians the head hangs back at full speed
const HEAD_MAX := 0.5

var model_scale := 1.0            # 1.0 = the size he has in Blender. Change it to make him smaller or bigger.
var turn: Node3D                  # the 180 degree turn
var model: Node3D
var parts := {}                   # name -> node (feet are wrapped in a pivot)
var rest := {}                    # name -> rest position
var rest_scale := {}              # name -> rest scale (the model's parts are scaled in Blender)
var hat: Node3D
var hat_rel := Transform3D.IDENTITY   # the hat's place relative to the head
var neck := 1.275                 # height of the neck above the torso's origin (taken from the model)
var body_bottom := 0.105          # how far the torso mesh reaches below its origin

var mode := Mode.PATROL
var alert := 0.0                  # 0..1: how tense he is (investigating = 0.5, chasing / arresting = 1)
# --- falling apart (ragdoll): the same simulation as character_rig.gd ---
const RAGDOLL_GRAVITY := 16.0
const RAGDOLL_STEP := 1.0 / 120.0
const THROW_SPEED := 4.0         # m/s a rock throws him back...
const THROW_UP := 3.0            # ...and up
const THROW_SPIN := 5.0          # radians/s he tumbles with
const PIECE_SHRINK := 0.92
const WORLD_MASK := 1
const GETUP_TIME := 0.9
const MASSES := {"Body": 3.0, "Head": 2.0, "Hand_L": 0.3, "Hand_R": 0.3, "Foot_L": 0.5, "Foot_R": 0.5}
const SLACK := {"Body": 0.0, "Head": 0.4, "Hand_L": 0.12, "Hand_R": 0.12, "Foot_L": 0.12, "Foot_R": 0.12}
const GETUP_DELAY := {"Body": 0.0, "Foot_L": 0.1, "Foot_R": 0.1, "Hand_L": 0.15, "Hand_R": 0.15, "Head": 0.22}
var ragdoll := false
var throw_dir := Vector3.ZERO   # world direction the rock throws him (set by guard.gd just before the knockout)
var _held := Transform3D()      # where the rig was when the pieces were last placed (they stay put in the world when the guard's spot moves)
var rb := {}
var getting_up := 0.0
var getup_from := {}
var asleep := false
var _acc := 0.0
var _rest_time := 0.0
var prev_pose := {}
var prev_dt := 1.0 / 60.0
var pull_k := 0.0                 # 0..1: reaching into the box and pulling
var startle := 0.0                # 1 -> 0 after the chase begins
var last_pos := Vector3.ZERO
var last_yaw := 0.0
var vel_s := Vector3.ZERO
var last_fwd := 0.0
var last_side := 0.0
var phase := 0.0
var walk_amount := 0.0
var time := 0.0
var turn_lean := Vector2.ZERO     # spring: leaning into a turn
var pitch := Vector2.ZERO         # springs: [value, velocity]
var roll := Vector2.ZERO
var head_y := Vector2.ZERO
var hand_z := Vector2.ZERO

# returns false if the model is missing
func build() -> bool:
	if not ResourceLoader.exists(MODEL_PATH):
		return false
	var scene := load(MODEL_PATH) as PackedScene
	if scene == null:
		return false
	turn = Node3D.new()
	turn.rotation.y = PI
	turn.scale = Vector3.ONE * model_scale
	add_child(turn)
	model = scene.instantiate()
	turn.add_child(model)
	for pair in [["Head", ["Head"]], ["Body", ["Cube", "Body", "Torso"]], ["Hand_L", ["Hand_L"]], ["Hand_R", ["Hand_R"]], ["Hat", ["Hat"]]]:
		for candidate in pair[1]:
			var node := model.find_child(candidate, true, false)
			if node != null:
				parts[pair[0]] = node
				break
	for n in ["Foot_L", "Foot_R"]:
		var foot := model.find_child(n, true, false) as MeshInstance3D
		if foot != null:
			parts[n] = _wrap_with_pivot(foot)
	for n in ["Head", "Body", "Hand_L", "Hand_R", "Foot_L", "Foot_R"]:
		if not parts.has(n):
			push_warning("GuardRig: part %s not found in %s" % [n, MODEL_PATH])
			parts.clear()
			return false
	for n in parts.keys():
		rest[n] = (parts[n] as Node3D).position
		rest_scale[n] = (parts[n] as Node3D).scale
	if parts.has("Hat"):
		hat = parts["Hat"]
		var head := parts["Head"] as Node3D
		hat_rel = head.transform.affine_inverse() * hat.transform   # the hat rides on the head
	# measurements taken from the model, so a changed model still works
	var body := parts["Body"] as MeshInstance3D
	if body != null:
		body_bottom = -body.get_aabb().position.y * (rest_scale["Body"] as Vector3).y
	neck = (rest["Head"] as Vector3).y - (rest["Body"] as Vector3).y
	last_pos = global_position
	last_yaw = global_rotation.y
	return true

# the feet have their origin on the floor at the middle, not at the foot: put a pivot at the middle of the foot so it can tilt
func _wrap_with_pivot(mi: MeshInstance3D) -> Node3D:
	var box := mi.get_aabb()
	var pivot_local := Vector3(box.get_center().x, box.position.y, box.get_center().z)
	var parent := mi.get_parent()
	var p := Node3D.new()
	p.name = mi.name + "_Pivot"
	p.position = mi.transform * pivot_local   # (the foot is scaled in Blender: the pivot's place is in the foot's scaled space)
	parent.add_child(p)
	parent.remove_child(mi)
	p.add_child(mi)
	mi.position = -(mi.basis * pivot_local)
	return p

# guard.gd tells us what he is doing (his State)
func set_mode(m: int) -> void:
	if m == mode:
		return
	if m == Mode.KNOCKED:
		mode = Mode.KNOCKED
		_start_ragdoll()
		_knock_over()
		return
	if mode == Mode.KNOCKED and ragdoll:
		_start_getup()   # he wakes up: the pieces fly back together
	if m == Mode.CHASE and mode != Mode.ARREST:
		startle = 1.0   # he spotted the Runner: a jolt (the head snaps back, the torso straightens)
		pitch.y -= 4.5
	mode = m as Mode

func _process(delta: float) -> void:
	if turn == null or parts.size() < 6 or not is_visible_in_tree():
		last_pos = global_position
		last_yaw = global_rotation.y
		return
	delta = clampf(delta, 0.0001, 1.0 / 30.0)
	time += delta
	var vel := (global_position - last_pos) / delta
	last_pos = global_position
	if vel.length() > 30.0:
		vel = Vector3.ZERO   # a jump (spawned, or the network moved him), not running
	vel.y = 0.0
	vel_s = vel_s.lerp(vel, 1.0 - exp(-25.0 * delta))
	var local := global_transform.basis.orthonormalized().inverse() * vel_s
	var fwd := -local.z
	var side := -local.x
	var d_fwd := fwd - last_fwd
	var d_side := side - last_side
	last_fwd = fwd
	last_side = side
	var speed := Vector2(local.x, local.z).length()
	var yaw := global_rotation.y
	var yaw_rate := wrapf(yaw - last_yaw, -PI, PI) / delta   # radians per second he is turning
	last_yaw = yaw
	startle = move_toward(startle, 0.0, delta * 2.5)

	# how tense he is, and what he is doing with his arms
	var alert_target := 0.0
	match mode:
		Mode.INVESTIGATE:
			alert_target = 0.5
		Mode.CHASE, Mode.ARREST:
			alert_target = 1.0
	alert = move_toward(alert, alert_target, delta * 3.0)

	# walk cycle: the faster he goes, the longer the stride
	var run := clampf(speed / RUN_SPEED, 0.0, 1.0)
	var stride := lerpf(STRIDE_WALK, STRIDE_RUN, clampf((speed - 1.5) / 4.0, 0.0, 1.0))
	if speed > 0.15:
		phase += speed * delta / stride * TAU
		walk_amount = move_toward(walk_amount, 1.0, delta * 8.0)
	else:
		walk_amount = move_toward(walk_amount, 0.0, delta * 8.0)
	var k := clampf(speed / 2.0, 0.6, 1.5) * walk_amount
	# at the box in an arrest: he reaches in and pulls
	pull_k = move_toward(pull_k, 1.0 if (mode == Mode.ARREST and walk_amount < 0.3) else 0.0, delta * 4.0)
	var tug := sin(time * 6.0)   # the pulling rhythm: -1 = pulled back, +1 = reaching forward

	var body_node := parts["Body"] as Node3D
	var lean := LEAN_RUN * run + 0.08 * alert * walk_amount + 0.1 * startle * -1.0 + pull_k * (0.12 + 0.14 * tug)
	var sway := SWAY * sin(phase) * k
	turn_lean = _spring(turn_lean, 0.0, 50.0, 6.0, delta, clampf(yaw_rate, -6.0, 6.0) * 0.02)
	var roll_body := sway - clampf(turn_lean.x, -0.15, 0.15)
	var body_pivot: Vector3 = rest["Body"]

	# feet: alternating arcs
	for i in 2:
		var n := "Foot_L" if i == 0 else "Foot_R"
		var p := phase + i * PI
		var pos: Vector3 = rest[n] + Vector3(0.0, maxf(0.0, cos(p)) * STEP_LIFT * k, sin(p) * STEP_LENGTH * k)
		(parts[n] as Node3D).position = pos
		(parts[n] as Node3D).rotation = Vector3(-maxf(0.0, cos(p)) * 0.25 * k, 0.0, 0.0)   # toe up while the foot swings forward (never toe down into the floor)

	# hands: swing opposite to the feet; held up and ready when he is tense; reaching and pulling in an arrest
	hand_z = _spring(hand_z, 0.0, 90.0, 6.0, delta, -d_fwd * 0.06)
	for i in 2:
		var n := "Hand_L" if i == 0 else "Hand_R"
		var p := phase + i * PI
		var out := signf((rest[n] as Vector3).x)
		var swing := HAND_SWING * (1.0 + 0.6 * alert)   # (bigger arm swing when running)
		var pos: Vector3 = rest[n] + Vector3(out * 0.04 * k, sin(2.0 * p) * 0.03 * k, -sin(p) * swing * k + hand_z.x)
		pos += Vector3(-out * 0.2, 0.28, 0.32) * alert * (0.4 + 0.6 * walk_amount) * (1.0 - pull_k)   # arms bent up in front of him
		pos += Vector3(-out * 0.28, 0.32, 0.75 + 0.3 * -tug) * pull_k                                  # reaching into the box / pulling out
		pos += Vector3(0.0, 0.18, 0.0) * startle
		# the arms hang from the torso: they follow its lean and rock
		var rel := pos - body_pivot
		rel = Basis(Vector3.RIGHT, lean) * (Basis(Vector3.BACK, roll_body) * rel)
		(parts[n] as Node3D).position = body_pivot + rel
		(parts[n] as Node3D).rotation = Vector3(lean, 0.0, roll_body)

	# torso: hop, squash and stretch, breathing, lean, rocking
	var bob := absf(cos(phase)) * BODY_BOB * k
	var breathe := 0.012 * sin(time * 1.9) * (1.0 - walk_amount)
	var s := SQUASH * cos(2.0 * phase) * k + breathe + 0.05 * startle
	var rs: Vector3 = rest_scale["Body"]
	body_node.position = rest["Body"] + Vector3(0.0, bob, 0.0)
	body_node.rotation = Vector3(lean, 0.0, roll_body)
	body_node.scale = Vector3(rs.x * (1.0 - s * 0.5), rs.y * (1.0 + s), rs.z * (1.0 - s * 0.5))

	# head: springs (the wobble). Looks around when he is standing / searching, stays locked on when chasing.
	var head := parts["Head"] as Node3D
	var nod := sin(2.0 * phase) * 0.05 * k
	pitch = _spring(pitch, -run * HEAD_RUN_LAG + nod - 0.25 * pull_k * (1.0 + tug * 0.3), HEAD_STIFFNESS, HEAD_DAMPING, delta, -d_fwd * HEAD_KICK)
	roll = _spring(roll, 0.0, HEAD_STIFFNESS, HEAD_DAMPING, delta, d_side * HEAD_KICK)
	head_y = _spring(head_y, bob, 120.0, 7.0, delta, 0.0)
	pitch.x = clampf(pitch.x, -HEAD_MAX, HEAD_MAX)
	roll.x = clampf(roll.x, -HEAD_MAX, HEAD_MAX)
	var scan := 0.0   # how far the head sweeps left and right (radians)
	match mode:
		Mode.PATROL:
			scan = lerpf(0.45, 0.2, walk_amount)
		Mode.INVESTIGATE:
			scan = lerpf(0.9, 0.45, walk_amount)
	var scan_speed := 0.8 if mode == Mode.PATROL else 1.7
	var head_yaw := sin(time * scan_speed) * scan
	head.rotation = Vector3(pitch.x + lean * 0.5, head_yaw, roll.x - roll_body * 0.5)
	var lean_shift := Vector3(0.0, neck * (cos(lean) - 1.0), neck * sin(lean))   # the head sits on the leaning torso
	head.position = rest["Head"] + lean_shift + Vector3(roll_body * -neck, head_y.x, 0.0)
	if ragdoll:
		_ragdoll_apply()
	elif getting_up > 0.0:
		_getup_apply(delta)
	if hat != null:
		hat.transform = head.transform * hat_rel   # the hat rides on the head

# the rock hit him in the face: he goes over backwards (a push on the torso and the head, then the simulation does the rest)
func _knock_over() -> void:
	# thrown like a rag doll: off his feet along the rock's flight, tumbling over backwards (the rig faces -Z: backwards is +Z)
	var d := global_transform.basis.orthonormalized().inverse() * throw_dir
	d.y = 0.0
	d = d.normalized() if d.length() > 0.01 else Vector3(0.0, 0.0, 1.0)
	var spin := Vector3.UP.cross(d)
	throw_dir = Vector3.ZERO
	for n in rb:
		var b: Dictionary = rb[n]
		var v := d * THROW_SPEED + Vector3.UP * THROW_UP
		var w := spin * THROW_SPIN
		if n == "Head":
			v *= 1.15
		elif n != "Body":
			v += Vector3(randf_range(-1.5, 1.5), randf_range(0.0, 2.0), randf_range(-1.5, 1.5))
			w = Vector3(randf_range(-6.0, 6.0), randf_range(-6.0, 6.0), randf_range(-6.0, 6.0))
		b["v"] = v
		b["w"] = w

# keeps the lying pieces where they are in the world although the guard's spot (and so this rig) moves
func _hold_in_world() -> void:
	if not ragdoll or global_transform == _held:
		return
	var shift := global_transform.affine_inverse() * _held
	var turn_by := shift.basis.orthonormalized()
	for n in rb:
		var b: Dictionary = rb[n]
		b["pos"] = shift * (b["pos"] as Vector3)
		b["rot"] = turn_by * (b["rot"] as Basis)
		b["v"] = turn_by * (b["v"] as Vector3)
		b["w"] = turn_by * (b["w"] as Vector3)
	_held = global_transform

# where his body is (world space)
func down_spot() -> Vector3:
	return global_transform * (rb["Body"]["pos"] as Vector3) if rb.has("Body") else global_position

# ---------- falling apart: a small physics simulation ----------
# Every piece is a box (taken from its mesh) with a mass. The simulation runs in the rig's own space (y up, the floor at y = 0), so
# it doesn't matter how the character is turned or where he is. Pieces collide with the floor (all 8 corners, with bounce and friction)
# and are tied to the torso by springs at the joints, with some slack, so they flop but can't wander off.

# the box of a piece in the piece's own space: [centre, half size]
func _part_box(n: String) -> Array:
	var node := parts[n] as Node3D
	var mi: MeshInstance3D = node as MeshInstance3D
	var off := Vector3.ZERO
	if mi == null:   # a foot: the pivot wraps the mesh
		mi = node.get_child(0) as MeshInstance3D
		off = mi.position
	var box := mi.get_aabb()
	return [off + box.get_center(), box.size * 0.5]

func _start_ragdoll() -> void:
	rb.clear()
	getting_up = 0.0
	asleep = false
	_acc = 0.0
	_rest_time = 0.0
	var inv := global_transform.affine_inverse()
	for n in parts.keys():
		if n == "Hat":
			continue   # (the hat rides on the head)
		var node := parts[n] as Node3D
		var xf: Transform3D = inv * node.global_transform
		var box := _part_box(n)
		var sc := xf.basis.get_scale().abs()
		var rot := xf.basis.orthonormalized()
		var c: Vector3 = box[0]
		var h: Vector3 = box[1]
		var m: float = MASSES[n]
		var b := {"rot": rot, "scale": sc, "c": c, "h": h, "m": m, "n": n}
		b["pos"] = xf.origin + rot * (c * sc)
		# the speed it had a moment ago (so a tumbling roll carries on tumbling as he falls)
		var v := Vector3.ZERO
		var w := Vector3.ZERO
		if prev_pose.has(n):
			var pxf: Transform3D = prev_pose[n]
			var psc := pxf.basis.get_scale().abs()
			var prot := pxf.basis.orthonormalized()
			var ppos := pxf.origin + prot * (c * psc)
			v = (b["pos"] - ppos) / prev_dt
			var q := (rot * prot.inverse()).get_rotation_quaternion()
			var ang := q.get_angle()
			if ang > PI:
				ang -= TAU
			if absf(ang) > 1e-4:
				w = q.get_axis() * ang / prev_dt
		b["v"] = v.limit_length(10.0)
		b["w"] = w.limit_length(14.0)
		rb[n] = b
	_held = global_transform
	ragdoll = true

func _inv_inertia(b: Dictionary) -> Basis:
	var h: Vector3 = b["h"] * b["scale"]
	var m: float = b["m"]
	var inertia := Vector3(h.y * h.y + h.z * h.z, h.x * h.x + h.z * h.z, h.x * h.x + h.y * h.y) * (m / 3.0)
	var rot: Basis = b["rot"]
	return rot * Basis.from_scale(Vector3(1.0 / inertia.x, 1.0 / inertia.y, 1.0 / inertia.z)) * rot.transposed()

# offset from the piece's centre of mass to a point given in the piece's own space
func _rel(b: Dictionary, local_point: Vector3) -> Vector3:
	var rot: Basis = b["rot"]
	return rot * ((local_point - b["c"]) * b["scale"])

func _push(b: Dictionary, impulse: Vector3, r: Vector3, iinv: Basis) -> void:
	b["v"] += impulse / b["m"]
	b["w"] += iinv * r.cross(impulse)

func _ragdoll_step(dt: float) -> void:
	var torso: Dictionary = rb["Body"]
	for n in rb:
		var b: Dictionary = rb[n]
		b["v"] += Vector3(0.0, -RAGDOLL_GRAVITY * dt, 0.0)
	# joints: springs between the torso and every other piece (they only pull once the piece is further than its slack away)
	var ti := _inv_inertia(torso)
	for n in rb:
		if n == "Body":
			continue
		var b: Dictionary = rb[n]
		var bi := _inv_inertia(b)
		var rt := _rel(torso, rest[n] - rest["Body"])
		var rl := _rel(b, Vector3.ZERO)
		var delta: Vector3 = (b["pos"] + rl) - (torso["pos"] + rt)
		var dist := delta.length()
		var slack: float = SLACK[n] * 1.5   # (he is 1.5x the Runner)
		if dist > slack and dist > 0.0001:
			var dir := delta / dist
			var m: float = b["m"]
			var k := 600.0 * m
			var cdamp := 2.0 * sqrt(k * m) * 0.5
			var va: Vector3 = b["v"] + (b["w"] as Vector3).cross(rl)
			var vt: Vector3 = torso["v"] + (torso["w"] as Vector3).cross(rt)
			var f := -dir * (k * (dist - slack) + cdamp * (va - vt).dot(dir))
			_push(b, f * dt, rl, bi)
			_push(torso, -f * dt, rt, ti)
	# the pieces bump into each other instead of passing through (the head is a big cube: nothing may end up inside it)
	var names := rb.keys()
	for i in names.size():
		for j in range(i + 1, names.size()):
			_piece_collide(rb[names[i]], rb[names[j]])
	# move, and collide with the floor
	for n in rb:
		var b: Dictionary = rb[n]
		var w: Vector3 = b["w"]
		var rot: Basis = b["rot"]
		b["pos"] += b["v"] * dt
		if w.length() > 1e-6:
			rot = (Basis(w.normalized(), w.length() * dt) * rot).orthonormalized()
			b["rot"] = rot
		b["w"] = w * maxf(0.0, 1.0 - 2.5 * dt)   # a little air resistance on the spinning
		var h: Vector3 = b["h"] * b["scale"]
		var iinv := _inv_inertia(b)
		var deepest := 0.0
		for pass_i in 2:
			for sx in [-1.0, 1.0]:
				for sy in [-1.0, 1.0]:
					for sz in [-1.0, 1.0]:
						var r: Vector3 = rot * Vector3(sx * h.x, sy * h.y, sz * h.z)
						var py: float = b["pos"].y + r.y
						if pass_i == 0:
							deepest = maxf(deepest, -py)
						if py >= 0.0:
							continue
						var vc: Vector3 = b["v"] + (b["w"] as Vector3).cross(r)
						if vc.y >= 0.0:
							continue
						var e := 0.3 if vc.y < -2.0 else 0.0   # only real impacts bounce
						var rxn := r.cross(Vector3.UP)
						var mass: float = b["m"]
						var kn: float = 1.0 / mass + (iinv * rxn).cross(r).y
						var j: float = -(1.0 + e) * vc.y / kn
						_push(b, Vector3.UP * j, r, iinv)
						# friction along the floor
						vc = b["v"] + (b["w"] as Vector3).cross(r)
						var vt := Vector3(vc.x, 0.0, vc.z)
						if vt.length() > 1e-4:
							var tdir := vt.normalized()
							var rxt := r.cross(tdir)
							var kt: float = 1.0 / mass + (iinv * rxt).cross(r).dot(tdir)
							var jt := minf(vt.length() / kt, 0.8 * j)
							_push(b, -tdir * jt, r, iinv)
		if deepest > 0.0:
			b["pos"].y += deepest   # lift out of the floor
		_collide_world(b, iinv)

# two boxes (separating-axis test): returns {} when apart, otherwise {n: normal from a to b, depth, points: where they touch}
func _box_overlap(a: Dictionary, b: Dictionary) -> Dictionary:
	var ha: Vector3 = (a["h"] as Vector3) * (a["scale"] as Vector3) * PIECE_SHRINK
	var hb: Vector3 = (b["h"] as Vector3) * (b["scale"] as Vector3) * PIECE_SHRINK
	var rot_a: Basis = a["rot"]
	var rot_b: Basis = b["rot"]
	var pa: Vector3 = a["pos"]
	var pb: Vector3 = b["pos"]
	var t := pb - pa
	if t.length() > ha.length() + hb.length():
		return {}
	var ax := [rot_a.x, rot_a.y, rot_a.z]
	var bx := [rot_b.x, rot_b.y, rot_b.z]
	var best := INF
	var best_n := Vector3.UP
	var best_depth := 0.0
	var candidates: Array = []
	for i in 3:
		candidates.append([ax[i], false])
		candidates.append([bx[i], false])
	for i in 3:
		for j in 3:
			var c: Vector3 = (ax[i] as Vector3).cross(bx[j])
			if c.length() > 0.001:
				candidates.append([c.normalized(), true])
	for cand in candidates:
		var l: Vector3 = cand[0]
		var ra := absf((ax[0] as Vector3).dot(l)) * ha.x + absf((ax[1] as Vector3).dot(l)) * ha.y + absf((ax[2] as Vector3).dot(l)) * ha.z
		var rb := absf((bx[0] as Vector3).dot(l)) * hb.x + absf((bx[1] as Vector3).dot(l)) * hb.y + absf((bx[2] as Vector3).dot(l)) * hb.z
		var dist := t.dot(l)
		var overlap := ra + rb - absf(dist)
		if overlap <= 0.0:
			return {}   # a gap along this axis: they don't touch
		var score := overlap * (1.15 if cand[1] else 1.0) + (0.01 if cand[1] else 0.0)   # (face axes win ties over edge axes)
		if score < best:
			best = score
			best_depth = overlap
			best_n = l if dist >= 0.0 else -l
	# contact points: the corners of one box that are inside the other
	var points: Array = []
	for pass_i in 2:
		var me_h := hb if pass_i == 0 else ha
		var me_rot := rot_b if pass_i == 0 else rot_a
		var me_pos := pb if pass_i == 0 else pa
		var other_h := ha if pass_i == 0 else hb
		var other_rot := rot_a if pass_i == 0 else rot_b
		var other_pos := pa if pass_i == 0 else pb
		for sx in [-1.0, 1.0]:
			for sy in [-1.0, 1.0]:
				for sz in [-1.0, 1.0]:
					var corner: Vector3 = me_pos + me_rot * Vector3(sx * me_h.x, sy * me_h.y, sz * me_h.z)
					var local: Vector3 = other_rot.transposed() * (corner - other_pos)
					if absf(local.x) <= other_h.x and absf(local.y) <= other_h.y and absf(local.z) <= other_h.z:
						points.append(corner)
	if points.is_empty():   # edge against edge: no corner is inside, use the middle of the overlap
		points.append(pa + t * 0.5)
	return {"n": best_n, "depth": best_depth, "points": points}

func _piece_collide(a: Dictionary, b: Dictionary) -> void:
	var hit := _box_overlap(a, b)
	if hit.is_empty():
		return
	var n: Vector3 = hit["n"]
	var depth: float = hit["depth"]
	var points: Array = hit["points"]
	var ma: float = a["m"]
	var mb: float = b["m"]
	var ia := _inv_inertia(a)
	var ib := _inv_inertia(b)
	var share := 1.0 / points.size()
	for point in points:
		var ra: Vector3 = point - (a["pos"] as Vector3)
		var rb: Vector3 = point - (b["pos"] as Vector3)
		var vrel: Vector3 = (b["v"] + (b["w"] as Vector3).cross(rb)) - (a["v"] + (a["w"] as Vector3).cross(ra))
		var vn := vrel.dot(n)
		if vn >= 0.0:
			continue   # already moving apart
		var e := 0.25 if vn < -2.0 else 0.0
		var kn: float = 1.0 / ma + 1.0 / mb + (ia * ra.cross(n)).cross(ra).dot(n) + (ib * rb.cross(n)).cross(rb).dot(n)
		var j: float = -(1.0 + e) * vn / kn * share
		_push(b, n * j, rb, ib)
		_push(a, -n * j, ra, ia)
		# friction
		vrel = (b["v"] + (b["w"] as Vector3).cross(rb)) - (a["v"] + (a["w"] as Vector3).cross(ra))
		var vt := vrel - n * vrel.dot(n)
		if vt.length() > 1e-4:
			var tdir := vt.normalized()
			var kt: float = 1.0 / ma + 1.0 / mb + (ia * ra.cross(tdir)).cross(ra).dot(tdir) + (ib * rb.cross(tdir)).cross(rb).dot(tdir)
			var jt := minf(vt.length() / kt * share, 0.5 * j)
			_push(b, -tdir * jt, rb, ib)
			_push(a, tdir * jt, ra, ia)
	# slowly move them apart (a piece that starts inside another, like the tucked-in head, eases out instead of popping)
	if depth > 0.002:
		var d := minf(0.02, depth * 0.3)
		a["pos"] -= n * d * mb / (ma + mb)
		b["pos"] += n * d * ma / (ma + mb)

# walls and furniture: ask the physics world where this piece's box overlaps something, and push it out (with a bounce and friction).
# Floors are left to the floor plane above, so a piece resting on the floor doesn't get handled twice.
func _collide_world(b: Dictionary, iinv: Basis) -> void:
	if not is_inside_tree():
		return
	var space := get_world_3d().direct_space_state
	if space == null:
		return
	if not b.has("shape"):
		b["shape"] = BoxShape3D.new()
	var shape: BoxShape3D = b["shape"]
	var rot: Basis = b["rot"]
	shape.size = (b["h"] as Vector3) * (b["scale"] as Vector3) * 2.0
	var params := PhysicsShapeQueryParameters3D.new()
	params.shape = shape
	params.transform = global_transform * Transform3D(rot, b["pos"])
	params.collision_mask = WORLD_MASK
	params.margin = 0.0
	var par := get_parent()
	if par is CollisionObject3D:
		params.exclude = [(par as CollisionObject3D).get_rid()]
	var res := space.collide_shape(params, 24)
	if res.size() < 2:
		return
	var to_rig := global_transform.affine_inverse()
	var mass: float = b["m"]
	var push := Vector3.ZERO
	var deepest := 0.0
	for i in range(0, res.size() - 1, 2):
		var pa: Vector3 = res[i]        # the deepest point of this piece inside the other thing
		var pb: Vector3 = res[i + 1]    # the matching point on the other thing's surface
		var d := pb - pa
		var depth := d.length()
		if depth < 0.0005:
			continue
		var n: Vector3 = (global_transform.basis.inverse() * (d / depth)).normalized()   # the way to move the piece to get out
		if n.y > 0.85:
			continue
		if depth > deepest:
			deepest = depth
			push = n * depth
		var r: Vector3 = (to_rig * pa) - (b["pos"] as Vector3)
		var vc: Vector3 = b["v"] + (b["w"] as Vector3).cross(r)
		var vn := vc.dot(n)
		if vn >= 0.0:
			continue
		var e := 0.25 if vn < -2.0 else 0.0
		var kn: float = 1.0 / mass + (iinv * r.cross(n)).cross(r).dot(n)
		var j: float = -(1.0 + e) * vn / kn
		_push(b, n * j, r, iinv)
		vc = b["v"] + (b["w"] as Vector3).cross(r)
		var vt := vc - n * vc.dot(n)
		if vt.length() > 1e-4:
			var tdir := vt.normalized()
			var kt: float = 1.0 / mass + (iinv * r.cross(tdir)).cross(r).dot(tdir)
			var jt := minf(vt.length() / kt, 0.6 * j)
			_push(b, -tdir * jt, r, iinv)
	if deepest > 0.0:
		b["pos"] += push.limit_length(0.1)   # out of the wall (a bit at a time, so it doesn't pop)

# the simulation runs in the physics step, because it asks the physics world about walls
func _physics_process(delta: float) -> void:
	if not ragdoll or turn == null:
		return
	_hold_in_world()
	if asleep:
		return
	var n := maxi(1, roundi(delta / RAGDOLL_STEP))
	for i in n:
		_ragdoll_step(delta / n)
	var still := true
	for k in rb:
		if (rb[k]["v"] as Vector3).length() > 0.3 or (rb[k]["w"] as Vector3).length() > 1.2:
			still = false
	_rest_time = _rest_time + delta if still else 0.0
	if _rest_time > 0.4:
		asleep = true   # lying still: stop calculating

func _ragdoll_apply() -> void:
	_hold_in_world()
	for n in rb:
		var b: Dictionary = rb[n]
		var rot: Basis = b["rot"]
		var origin: Vector3 = b["pos"] - rot * (b["c"] * b["scale"])
		(parts[n] as Node3D).global_transform = global_transform * Transform3D(rot * Basis.from_scale(b["scale"]), origin)

func _start_getup() -> void:
	getup_from.clear()
	for n in rb:
		var b: Dictionary = rb[n]
		var rot: Basis = b["rot"]
		getup_from[n] = Transform3D(rot * Basis.from_scale(b["scale"]), b["pos"] - rot * (b["c"] * b["scale"]))
	ragdoll = false
	getting_up = 0.0001

# the pieces fly back to where the normal animation wants them, torso first and head last
func _getup_apply(delta: float) -> void:
	getting_up += delta / GETUP_TIME
	var inv := global_transform.affine_inverse()
	for n in getup_from:
		var from: Transform3D = getup_from[n]
		var node := parts[n] as Node3D
		var target: Transform3D = inv * node.global_transform   # (the normal pose, as set a moment ago)
		var d: float = GETUP_DELAY[n]
		var e := smoothstep(0.0, 1.0, clampf((getting_up - d) / (1.0 - 0.25), 0.0, 1.0))
		var q := from.basis.orthonormalized().get_rotation_quaternion().slerp(target.basis.orthonormalized().get_rotation_quaternion(), e)
		var sc := from.basis.get_scale().lerp(target.basis.get_scale(), e)
		var origin := from.origin.lerp(target.origin, e) + Vector3.UP * sin(e * PI) * 0.25
		node.global_transform = global_transform * Transform3D(Basis(q) * Basis.from_scale(sc), origin)
	if getting_up >= 1.25:
		getting_up = 0.0
		getup_from.clear()


# one step of a spring: returns [value, velocity]. 'kick' is an instant push of the velocity.
func _spring(st: Vector2, target: float, stiffness: float, damping: float, delta: float, kick := 0.0) -> Vector2:
	st.y += kick
	var a := -stiffness * (st.x - target) - damping * st.y
	st.y += a * delta
	st.x += st.y * delta
	return st
