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
#  - the head wobbles on springs when he speeds up or stops, the hat is stuck to his head, he leans into turns
# The model faces +Z in the file and Godot's forward is -Z, so the model is turned around inside here.

const MODEL_PATH := "res://assets/character_guard.glb"

enum Mode { PATROL, INVESTIGATE, CHASE, ARREST }   # the same numbers as guard.gd's State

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
	if hat != null:
		hat.transform = head.transform * hat_rel   # the hat rides on the head

# one step of a spring: returns [value, velocity]. 'kick' is an instant push of the velocity.
func _spring(st: Vector2, target: float, stiffness: float, damping: float, delta: float, kick := 0.0) -> Vector2:
	st.y += kick
	var a := -stiffness * (st.x - target) - damping * st.y
	st.y += a * delta
	st.x += st.y * delta
	return st
