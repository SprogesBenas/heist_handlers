class_name CharacterRig
extends Node3D
# Loads character_teen.glb and animates it in code: no animations are needed in Blender.
#  - walking: the feet step in alternating arcs, the hands swing the opposite way, the body bobs and squashes
#  - the head WOBBLES on springs: when he runs it hangs back, when he stops it shoots forward and bounces back upright
#  - crouching, rolling and lying on the floor (the stances from player.gd)
# The model faces +Z in the file and Godot's forward is -Z, so the model is turned around inside here.
#  - crouching only squashes the TORSO and lowers the head; the feet stay where they are
#  - a roll is a tucked ball: torso squashed, head tucked in, knees and hands pulled in, then it turns over once
#  - looking up and down: the torso leans forward / back and the head tilts the rest of the way (set 'look_pitch' = the player's head pitch)
#  - falling (stumble): the pieces DETACH and get their own physics (each is a box with mass, gravity, bounce and friction on the
#    floor, joined to the torso by loose springs, so arms and legs flop). Standing up, they fly back and reattach.
# It finds the parts by the names you gave them: Head, Body, Hand_L, Hand_R, Foot_L, Foot_R.

const MODEL_PATH := "res://assets/character_teen.glb"
const PhoneScript := preload("res://scripts/phone.gd")
const VISIBLE_LAYER := 4          # visibility layer 3: the cameras see him, the Runner's own view doesn't
const FaceScript := preload("res://scripts/face.gd")

# --- the face (scripts/face.gd). Whose face it is = face_id (a peer id, see set_face_owner) ---
const TALK_FLOOR := 0.04          # voice level (0..1) below which the mouth stays shut
const TALK_FULL := 0.2            # ...and from which it moves fully
const FLAP_SPEED := 20.0          # how fast the mouth flaps (radians per second) when talking quietly...
const FLAP_SPEED_LOUD := 14.0     # ...plus this much more when shouting
const RED_FROM := 0.6             # voice level where the face starts to go red (0.667 = the game's "loud" threshold of -30 dB)
const RED_FULL := 0.95            # ...and where it is as red as it gets
const RED_AMOUNT := 0.5           # how far the skin goes towards red at the most ("slightly red")
const RED_COLOR := Color(0.95, 0.18, 0.15)
const RED_IN := 3.0               # per second: how fast he turns red...
const RED_OUT := 0.8              # ...and how slowly it fades again
const BLINK_TIME := 0.14          # seconds a blink takes
const BLINK_EVERY := Vector2(2.0, 5.0)   # seconds between blinks

# --- walking (metres) ---
const STRIDE_WALK := 1.3          # distance of one full step cycle (both feet) when walking
const STRIDE_SPRINT := 2.2        # ...and when sprinting
const STEP_LENGTH := 0.30         # how far a foot swings forward / back
const STEP_LIFT := 0.14           # how high a foot lifts
const HAND_SWING := 0.22
const BODY_BOB := 0.045           # the body hops up and down with the steps
const SQUASH := 0.04              # squash and stretch of the body with the steps
const LEAN := 0.14                # radians the body leans forward at full sprint

# --- the wobble: springs. Lower damping = bouncier and goofier ---
const HEAD_STIFFNESS := 70.0
const HEAD_DAMPING := 5.0
const HEAD_KICK := 0.6            # how hard a change of speed kicks the head (rad/s per m/s)
const HEAD_RUN_LAG := 0.35        # radians the head hangs back at full sprint speed
const HEAD_MAX := 0.7             # the head never tilts more than this
const HEAD_SLIDE := 0.05          # how far the head also slides back / forward (metres per m/s of speed change)
const SPRINT_SPEED := 6.5
# --- the head may never be inside a wall (wall_fit = true): the head is a big cube, so a box of its size is tested against the world every frame ---
const HEAD_BOX_HALF := Vector3(0.5247, 0.525, 0.5247)   # half size of the head mesh (character_teen.glb)
const HEAD_BOX_CENTER := Vector3(0.0, 0.5, 0.0)         # its middle, in the Head node's space
const HEAD_WALL_GAP := 0.12       # the head is kept this far from walls (more than the 4 cm the lobby mirror glass sits in front of its wall, so the mirror never cuts into the head)
const HEAD_PUSH_MAX := 0.8        # the whole body is never moved further than this (metres) to keep the head out of a wall
const HEAD_PUSH_EASE := 2.0       # m/s: how fast the body slides back to its normal place when the wall is gone
const LEAN_FIT_ALLOW := 0.06      # leaning towards a wall is allowed as long as it needs no more than this much extra push-back (metres)
const LEAN_FIT_DEPTH := 0.03     # the head may still be this deep (metres) inside something, in any direction, after the sideways push (looking down next to a box: the head sinks into it from above)
const TILT_DEPTH := 0.12         # the extra head tilt the others see may poke this deep (metres) into something: the head must turn to where he looks, a little overlap with a box is better than a head that looks the wrong way
const LEAN_FIT_STEPS := 8         # how many amounts of looking down are tried, from all of it downwards, when the full look-down does not fit
const LEAN_FIT_FLOOR_Y := 0.1
const LEAN_FIT_IN := 30.0         # (smoothing speed) per second: how fast the lean is taken back when a wall is in the way (not at once: a jump would show as a twitch)
const LEAN_FIT_OUT := 3.0         # (smoothing speed) per second: how fast the lean comes back when the wall is gone

const ROLL_TIME := 0.5            # seconds a roll takes. KEEP EQUAL TO ROLL_DISTANCE / ROLL_SPEED in player.gd
const CROUCH_SCALE := 0.55        # the torso is this tall when crouched (1.0 = standing)
const TUCK_SCALE := 0.5           # ...and when tucked into a roll
const TUMBLE_HEIGHT := 0.65       # he rolls around this height
const ROLL_HOP := 0.12            # the ball hops up this much in the middle of a roll so the big head doesn't scrape the floor
# --- falling apart (ragdoll) ---
const RAGDOLL_GRAVITY := 16.0     # a bit stronger than real, so a cartoon fall feels snappy
const RAGDOLL_STEP := 1.0 / 120.0 # physics step of the pieces
const PIECE_SHRINK := 0.92        # pieces collide with each other as boxes this much smaller than they look (the model's joints overlap a little)
const WORLD_MASK := 1             # the pieces collide with walls and furniture on this physics layer
const GETUP_TIME := 0.7           # seconds the pieces take to fly back and reattach
const MASSES := {"Body": 3.0, "Head": 2.0, "Hand_L": 0.3, "Hand_R": 0.3, "Foot_L": 0.5, "Foot_R": 0.5}
const SLACK := {"Body": 0.0, "Head": 0.2, "Hand_L": 0.12, "Hand_R": 0.12, "Foot_L": 0.1, "Foot_R": 0.1}   # how far a piece may drift from its joint before the spring pulls
# --- the knocked-out body: pieces that can be kicked one by one (they all live in WORLD space) ---
const JOINT_STIFFNESS := 900.0    # spring of the joints (per kg): the pieces stay with the body, but flop (they may drift SLACK from the joint)
const RECENTRE_RATE := 10.0       # per second: on somebody else's machine the pieces are pulled to where his spot (his head) is
const KICK_REACH := 0.42          # a walking player's body radius: a piece this close (plus its own size) gets kicked
const KICK_MIN_SPEED := 0.4       # m/s: walking slower than this towards a piece does not kick it
const KICK_GAIN := 1.25           # the piece gets this much of the speed of whoever walks into it
const KICK_MAX := 4.5             # ...but never more than this (m/s): the pieces fly a little way, not across the room
const KICK_LIFT := 0.5            # a kick also lifts the piece a little (fraction of the kick speed)
const KICK_SPIN := 2.5            # ...and makes it tumble (rad/s per m/s)
const KICK_COOLDOWN := 0.12       # seconds before the same piece can be kicked again
const GETUP_DELAY := {"Body": 0.0, "Foot_L": 0.1, "Foot_R": 0.1, "Hand_L": 0.15, "Hand_R": 0.15, "Head": 0.22}
# measurements of character_teen.glb (metres): the torso mesh runs from -0.075 to 0.6 above the Body node
const BODY_BOTTOM := 0.075
const THROW_SPEED := 4.5          # a thrown rock: m/s he flies back...
const THROW_UP := 3.0             # ...and up
const THROW_SPIN := 6.0           # radians/s he tumbles with
const BOXED_SCALE := 0.75         # in a hiding box he is shrunk so his big head fits inside...
const BOXED_HEAD_Y := 0.57        # ...with the middle of the head this high over the floor (the eyes at the peek holes)
const TORSO_DROP := 0.525         # how far the top of the torso (and so the head) drops when the torso is squashed to zero
const HAND_DROP := 0.2625         # the hands hang at torso height: they drop half as far

var tumble: Node3D                # turns him over (roll, lying down)
var turn: Node3D                  # the 180 degree turn
var model: Node3D
var parts := {}                   # name -> node (feet are wrapped in a pivot)
var rest := {}                    # name -> rest position
var crouch_k := 1.0               # torso height factor: 1 standing, CROUCH_SCALE crouched
var tuck := 0.0                   # 0..1: how far he is curled into a ball (rolling)
var look_pitch := 0.0             # set from outside: the player's head pitch in radians (negative = looking down)
var look_s := 0.0                 # ...smoothed
var look_k := 1.0                 # how much of the looking shows: 0 while rolling or lying
var ragdoll := false              # the pieces are detached and simulated
var getting_up := 0.0             # 0 = not; otherwise 0..1 progress of the pieces flying back
var rb := {}                      # name -> physics state of a piece (see _start_ragdoll)
var getup_from := {}              # name -> Transform3D (rig space) the pieces started flying back from
var prev_pose := {}               # name -> Transform3D (world) last frame, to give the pieces the speed they had
var prev_dt := 1.0 / 60.0
var _acc := 0.0
var _rest_time := 0.0
var asleep := false
var stands_alone := false         # true = this rig IS his spot (handler_room.gd); false = its parent node is
var owner_moves_node := false     # set by Player: THIS machine moves the character's spot (the others only receive it)
var knock_impulse := Vector3.ZERO # set by Player just before a fall: the speed the pieces are thrown with (world space)
var throw_dir := Vector3.ZERO     # a rock hit him: the direction he is thrown (waits here until the fall starts)
var _fly_t := 0.0                 # while > 0 he is flying: the others' copies don't pull the pieces back yet
var boxed := false                # sitting in a hiding box (see set_boxed)
var _unboxed_scale := Vector3.ONE
var _unboxed_pos := Vector3.ZERO
var _box_floor := 0.0
var _floor_y := 0.0               # world height of the floor under him while the pieces are simulated
var _kick_cd := {}                # piece name -> seconds until it can be kicked again
var _extra_s := 0.0               # (smoothed) how much more the head is tilted down for the others than the wall allows the body to lean
var shirt_color := Color(-1, -1, -1)   # r < 0 = not set: keep the colour from the model
var stance := 0                   # 0 stand, 1 crouch, 2 roll, 3 stumble (same numbers as player.gd)
var tween: Tween
# the face
var face: FaceDecor
var face_id := 0                  # peer id of the player whose face this is (0 = the default face, silent)
var face_talk := 0.0              # how loud he talks right now (0..1, smoothed)
var face_red := 0.0               # 0..1: how red his face is
var _skin_mat: StandardMaterial3D
var _skin_base := Color(0.9, 0.75, 0.42)
var _face_hash := 0
var _blink_clock := 2.0
var _blink_t := -1.0

var last_pos := Vector3.ZERO
var vel_s := Vector3.ZERO
var last_fwd := 0.0
var last_side := 0.0
var phase := 0.0
var walk_amount := 0.0
var time := 0.0
# springs: [value, velocity]
var pitch := Vector2.ZERO
var roll := Vector2.ZERO
var head_y := Vector2.ZERO
var head_z := Vector2.ZERO
var hand_z := Vector2.ZERO
# holding up a phone (both hands on it, at arm's length in front of his face)
var phone_layer := 4              # visibility layer of his phone: 4 = the camera tiles see it, the lobby sets 1
var phone_on := false
var phone_k := 0.0                # 0..1: how much of the pose is the phone pose
var phone_node: Node3D
var phone_light := true           # false: the phone gets no light of its own (the Player copy brings it)
var flash_on := false             # the phone's flash
var _screen_img: Image            # the last picture of his phone screen (it is shown on the phone he holds)
var look_lean_now := 0.0
var look_head_now := 0.0
var look_total := 0.0             # how far the head is turned down by looking (torso lean + head tilt), radians; negative = looking up
var wall_fit := false             # true: the head is pushed out of walls and furniture (set for everybody who walks around: player.gd, the lobby avatars)
var head_push := Vector3.ZERO     # how far the WHOLE body is moved back so that the head is out of the wall (world space, horizontal)
var lean_fit := 1.0               # 1 = leans, tilts and wobbles his head fully, 0 = a wall is in the way: stands upright (player.gd uses this for the camera too)
var cam_look_offset := Vector3.ZERO   # (for player.gd) where looking down (torso lean + head tilt, as the rig really does it, with the wall check) puts the eye, model space
var cam_offset := Vector3.ZERO    # (for player.gd) how far the head's wobble moves the eye, in model space (+Z = forward of the model)
var cam_pitch := 0.0              # (for player.gd) the head's wobble tilt, nod forward = positive (the steady lean back of running is left out)
var cam_roll := 0.0               # (for player.gd) the head's sideways wobble tilt
var _head_shape := BoxShape3D.new()
var eye_model := Vector3(0.0, 1.35, 0.0)   # where his eye is right now, in model space (it follows the leaning torso and the tilting head)

# returns false if the model is missing
func build() -> bool:
	if not ResourceLoader.exists(MODEL_PATH):
		return false
	var scene := load(MODEL_PATH) as PackedScene
	if scene == null:
		return false
	tumble = Node3D.new()
	tumble.position = Vector3(0, TUMBLE_HEIGHT, 0)
	add_child(tumble)
	turn = Node3D.new()
	turn.position = Vector3(0, -TUMBLE_HEIGHT, 0)
	turn.rotation.y = PI
	tumble.add_child(turn)
	model = scene.instantiate()
	turn.add_child(model)
	_set_layers(model)
	for n in ["Head", "Body", "Hand_L", "Hand_R"]:
		parts[n] = model.find_child(n, true, false)
	for n in ["Foot_L", "Foot_R"]:
		var foot := model.find_child(n, true, false) as MeshInstance3D
		if foot != null:
			parts[n] = _wrap_with_pivot(foot)
	for n in parts.keys():
		if parts[n] == null:
			push_warning("CharacterRig: part %s not found in %s" % [n, MODEL_PATH])
			parts.erase(n)
	for n in parts.keys():
		rest[n] = (parts[n] as Node3D).position
	last_pos = global_position
	_apply_shirt()
	_build_face()
	return true

# ---------- the face ----------
# The face is a child of the Head node. The head gets its own copy of the skin material, so one face can go red without the others.
func _build_face() -> void:
	var head := parts.get("Head") as MeshInstance3D
	if head == null:
		return
	var base := head.get_active_material(0)
	_skin_mat = (base.duplicate() if base is StandardMaterial3D else StandardMaterial3D.new()) as StandardMaterial3D
	_skin_base = _skin_mat.albedo_color
	head.set_surface_override_material(0, _skin_mat)
	face = FaceScript.new()
	head.add_child(face)
	_face_hash = 0
	_refresh_face()

# Whose face is this? Net keeps every player's face (and how loud he talks), so this is all a character needs to be told:
# the face is then always the one he made in the wardrobe, and it follows his voice.
func set_face_owner(id: int) -> void:
	face_id = id
	if not Net.faces_changed.is_connected(_refresh_face):
		Net.faces_changed.connect(_refresh_face)
	_refresh_face()

func _refresh_face() -> void:
	if face == null or not is_instance_valid(face):
		return
	var settings: Dictionary = Net.face_of(face_id) if face_id != 0 else FaceScript.default_face()
	var head := parts.get("Head") as MeshInstance3D
	var layers := head.layers if head != null else VISIBLE_LAYER
	var h := hash([settings, layers])
	if h == _face_hash:
		return   # nothing changed for this face
	_face_hash = h
	face.rebuild(settings, _skin_base, layers, head.mesh if head != null else null)

# every frame: the mouth follows his voice (louder = wider and faster), the face goes red when he is loud, and he blinks
func _update_face(delta: float) -> void:
	if face == null or not is_instance_valid(face):
		return
	var target := Net.talk_of(face_id) if face_id != 0 else 0.0
	face_talk = lerpf(face_talk, target, clampf(delta * (18.0 if target > face_talk else 8.0), 0.0, 1.0))
	var gate := smoothstep(TALK_FLOOR, TALK_FULL, face_talk)
	var flap := 0.65 * (0.5 + 0.5 * sin(time * (FLAP_SPEED + FLAP_SPEED_LOUD * face_talk))) \
		+ 0.35 * (0.5 + 0.5 * sin(time * 17.3 + 1.7))   # two waves, so it doesn't look like a machine
	var amount := clampf(0.25 + 0.9 * face_talk, 0.0, 1.0)   # the louder, the wider it opens...
	face.set_mouth(gate * amount * (0.4 + 0.6 * flap))        # ...and the more it moves (quiet: 0.4..1 of a small opening, loud: of a big one)
	# red face
	var want_red := smoothstep(RED_FROM, RED_FULL, face_talk)
	var old_red := face_red
	face_red = move_toward(face_red, want_red, delta * (RED_IN if want_red > face_red else RED_OUT))
	if _skin_mat != null and absf(face_red - old_red) > 0.0005:
		_skin_mat.albedo_color = _skin_base.lerp(RED_COLOR, face_red * RED_AMOUNT)
	# blinking
	_blink_clock -= delta
	if _blink_t < 0.0 and _blink_clock <= 0.0:
		_blink_t = 0.0
		_blink_clock = randf_range(BLINK_EVERY.x, BLINK_EVERY.y)
	if _blink_t >= 0.0:
		_blink_t += delta
		var u := _blink_t / BLINK_TIME
		if u >= 1.0:
			_blink_t = -1.0
			face.set_blink(1.0)
		else:
			face.set_blink(1.0 - 0.92 * sin(u * PI))

# ---------- shirt colour ----------
# every character gets its own copy of the shirt material, so changing one shirt doesn't change everybody's
func set_phone(on: bool) -> void:
	phone_on = on
	if on and phone_node == null and model != null:
		phone_node = PhoneScript.new()
		model.add_child(phone_node)   # (in model space: the front of the character is +Z)
		phone_node.build(true, phone_layer, false)   # no hands of its own: his hands are used
		phone_node.show_ghost(true)
		if phone_light:
			phone_node.add_light(false)
		phone_node.set_flash(flash_on)
		if _screen_img != null:
			phone_node.set_screen_image(_screen_img)
	if phone_node != null:
		phone_node.visible = on

# a picture of what is on his phone screen arrived
func set_phone_screen_texture(tex: Texture2D) -> void:
	if phone_node != null:
		phone_node.set_screen_texture(tex)

func set_phone_screen(img: Image) -> void:
	_screen_img = img
	if phone_node != null:
		phone_node.set_screen_image(img)

# the flash of his phone (the lamp on the back of it, and the light when this phone has its own)
func set_flash(on: bool) -> void:
	flash_on = on
	if phone_node != null:
		phone_node.set_flash(on)

# where the phone is, in model space: out in front of his eyes, following where he looks.
# The eye is the real eye of the head (where the head ends up when the torso leans and the head tilts: eye_model, set in _process),
# and the phone turns with the head, so it never ends up inside his body.
func _phone_basis() -> Basis:
	return Basis(Vector3.RIGHT, look_total)

func _phone_center() -> Vector3:
	return eye_model + _phone_basis() * Vector3(0.0, PhoneScript.HELD_POS.y, -PhoneScript.HELD_POS.z)

func _phone_hand(out: float) -> Vector3:
	return _phone_center() + _phone_basis() * Vector3(out * PhoneScript.HAND_X, PhoneScript.HAND_Y, -PhoneScript.HAND_Z)

func set_shirt_color(c: Color) -> void:
	shirt_color = c
	_apply_shirt()

func _apply_shirt() -> void:
	if shirt_color.r < 0.0 or not parts.has("Body"):
		return
	var mi := parts["Body"] as MeshInstance3D
	if mi == null:
		return
	var base := mi.get_active_material(0)
	var m: StandardMaterial3D = (base.duplicate() if base is StandardMaterial3D else StandardMaterial3D.new())
	m.albedo_color = shirt_color
	mi.set_surface_override_material(0, m)

func _set_layers(n: Node) -> void:
	if n is MeshInstance3D:
		(n as MeshInstance3D).layers = VISIBLE_LAYER
	for c in n.get_children():
		_set_layers(c)

# the feet have their origin on the floor at the middle, not at the foot: put a pivot at the middle of the foot so it can tilt
func _wrap_with_pivot(mi: MeshInstance3D) -> Node3D:
	var box := mi.get_aabb()
	var pivot_local := Vector3(box.get_center().x, box.position.y, box.get_center().z)
	var parent := mi.get_parent()
	var p := Node3D.new()
	p.name = mi.name + "_Pivot"
	p.position = mi.position + pivot_local
	parent.add_child(p)
	parent.remove_child(mi)
	p.add_child(mi)
	mi.position = -pivot_local
	return p

# ---------- stances ----------
func set_stance(st: int) -> void:
	if st == stance or tumble == null:
		return
	var was := stance
	stance = st
	if tween != null:
		tween.kill()
	tween = create_tween().set_parallel(true)
	if was == 3 and st != 3:
		_start_getup()   # the pieces fly back to the body and reattach
	match st:
		0, 1:
			tumble.rotation.x = 0.0   # (a finished roll is a whole turn: the same as upright)
			tween.tween_property(self, "crouch_k", 1.0 if st == 0 else CROUCH_SCALE, 0.15)
			tween.tween_property(self, "tuck", 0.0, 0.15)
			tween.tween_property(tumble, "position:y", TUMBLE_HEIGHT, 0.15)
		2:   # a tucked forward roll: curl up, then turn over once (forward is -Z here, so the top turns towards -Z: negative rotation about X)
			tumble.rotation.x = 0.0
			tween.tween_property(self, "tuck", 1.0, 0.12)
			tween.tween_property(tumble, "rotation:x", -TAU, ROLL_TIME).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
			tween.tween_method(func(v: float): tumble.position.y = TUMBLE_HEIGHT + sin(v * PI) * ROLL_HOP, 0.0, 1.0, ROLL_TIME)
		3:   # fall: the pieces come off and fall on their own
			_start_ragdoll()
			tumble.rotation.x = 0.0
			tumble.position.y = TUMBLE_HEIGHT
			tween.tween_property(self, "crouch_k", 1.0, 0.15)
			tween.tween_property(self, "tuck", 0.0, 0.15)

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
	_kick_cd.clear()
	_floor_y = global_position.y
	for n in parts.keys():
		var node := parts[n] as Node3D
		var xf: Transform3D = node.global_transform   # (the pieces are simulated in world space)
		var box := _part_box(n)
		var sc := xf.basis.get_scale().abs()
		var rot := xf.basis.orthonormalized()
		var c: Vector3 = box[0]
		var h: Vector3 = box[1]
		var m: float = MASSES[n]
		var b := {"rot": rot, "scale": sc, "c": c, "h": h, "m": m, "n": n}
		b["pos"] = xf.origin + rot * (c * sc)
		# the speed it had a moment ago (so a tumbling roll carries on tumbling as he falls), plus the throw
		var v := knock_impulse
		var w := Vector3.ZERO
		if prev_pose.has(n):
			var pxf: Transform3D = prev_pose[n]
			var psc := pxf.basis.get_scale().abs()
			var prot := pxf.basis.orthonormalized()
			var ppos := pxf.origin + prot * (c * psc)
			v += (b["pos"] - ppos) / prev_dt
			var q := (rot * prot.inverse()).get_rotation_quaternion()
			var ang := q.get_angle()
			if ang > PI:
				ang -= TAU
			if absf(ang) > 1e-4:
				w = q.get_axis() * ang / prev_dt
		b["v"] = v.limit_length(10.0)
		b["w"] = w.limit_length(14.0)
		rb[n] = b
	knock_impulse = Vector3.ZERO
	ragdoll = true
	_apply_throw()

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
	# the torso unfolds from the tuck while it falls
	torso["scale"] = (torso["scale"] as Vector3).lerp(Vector3.ONE, minf(dt * 10.0, 1.0))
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
		var slack: float = SLACK[n]
		if dist > slack and dist > 0.0001:
			var dir := delta / dist
			var m: float = b["m"]
			var k := JOINT_STIFFNESS * m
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
						var py: float = b["pos"].y + r.y - _floor_y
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
	params.transform = Transform3D(rot, b["pos"])
	params.collision_mask = WORLD_MASK
	params.margin = 0.0
	params.exclude = _not_walls()
	var res := space.collide_shape(params, 24)
	if res.size() < 2:
		return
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
		var n: Vector3 = d / depth   # the way to move the piece to get out
		if n.y > 0.85:
			continue
		if depth > deepest:
			deepest = depth
			push = n * depth
		var r: Vector3 = pa - (b["pos"] as Vector3)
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
	if not ragdoll or tumble == null:
		return
	for k in _kick_cd.keys():
		_kick_cd[k] = (_kick_cd[k] as float) - delta
		if _kick_cd[k] <= 0.0:
			_kick_cd.erase(k)
	_kick_check()
	_fly_t -= delta
	if not owner_moves_node and _fly_t <= 0.0:
		# somebody else's body: his spot (his head) comes from the network, the pieces are pulled over to it
		var off := head_offset_world()
		if off.length() > 0.01:
			var shift := off * minf(1.0, RECENTRE_RATE * delta)
			for n in rb:
				(rb[n] as Dictionary)["pos"] -= shift
			asleep = false
			_rest_time = 0.0
	if asleep:
		return
	var n := maxi(1, roundi(delta / RAGDOLL_STEP))
	for i in n:
		_ragdoll_step(delta / n)
	for k in rb:   # walls and furniture: asked once per frame (not per step), it is the expensive part
		_collide_world(rb[k], _inv_inertia(rb[k]))
	var still := true
	for k in rb:
		if (rb[k]["v"] as Vector3).length() > 0.3 or (rb[k]["w"] as Vector3).length() > 1.2:
			still = false
	_rest_time = _rest_time + delta if still else 0.0
	if _rest_time > 0.4:
		asleep = true   # lying still: stop calculating

# Kicking: players walking into a piece give THAT piece their speed (the joints then drag the rest along).
# The walkers are the nodes of the group "kickers": the local player (Player.kick_state) and the other players' bodies of the waiting
# room (they carry their position and speed as meta values "avatar_pos" / "avatar_vel").
func _kick_check() -> void:
	if not is_inside_tree():
		return
	var par := get_parent()
	var my_pos := _spot()
	for k in get_tree().get_nodes_in_group("kickers"):
		if k == par or not (k is Node3D) or not (k as Node3D).is_inside_tree():
			continue
		var kp: Vector3
		var kv: Vector3
		if k.has_method("kick_state"):
			var st: Array = k.kick_state()
			kp = st[0]
			kv = st[1]
		elif k.has_meta("avatar_vel"):
			kp = k.get_meta("avatar_pos", Vector3.ZERO)
			kv = k.get_meta("avatar_vel", Vector3.ZERO)
		else:
			continue
		if Vector2(kp.x - my_pos.x, kp.z - my_pos.z).length() < 0.3:
			continue   # his own solid body (it sits where his spot is)
		kv.y = 0.0
		if kv.length() < KICK_MIN_SPEED:
			continue
		for n in rb:
			if _kick_cd.has(n):
				continue
			var b: Dictionary = rb[n]
			var pp: Vector3 = b["pos"]
			if pp.y - _floor_y > 1.7:
				continue
			var hs: Vector3 = (b["h"] as Vector3) * (b["scale"] as Vector3)
			var reach := KICK_REACH + Vector2(hs.x, hs.z).length() * 0.7
			var d := Vector3(pp.x - kp.x, 0.0, pp.z - kp.z)
			var dist := d.length()
			if dist > reach or dist < 0.001:
				continue
			var dir := d / dist
			var approach := kv.dot(dir)
			if approach < KICK_MIN_SPEED:
				continue
			kick_piece(n, dir * minf(approach * KICK_GAIN, KICK_MAX), approach)
			_kick_cd[n] = KICK_COOLDOWN

# gives one piece a kick: it takes this speed (not more than it has already along that direction), jumps a little and tumbles
func kick_piece(n: String, velocity: Vector3, strength: float) -> void:
	if not rb.has(n):
		return
	var b: Dictionary = rb[n]
	var dir := velocity.normalized()
	var cur := (b["v"] as Vector3).dot(dir)
	var want := velocity.length()
	if cur < want:
		b["v"] += dir * (want - cur)
	b["v"] += Vector3.UP * (strength * KICK_LIFT)
	b["w"] = ((b["w"] as Vector3) + Vector3.UP.cross(dir) * (strength * KICK_SPIN)).limit_length(12.0)
	asleep = false
	_rest_time = 0.0

# the character's spot in the world
func _spot() -> Vector3:
	if not stands_alone and get_parent() is Node3D:
		return (get_parent() as Node3D).global_position
	return global_position

# where the head is, sideways, compared to the character's spot (world space)
func head_offset_world() -> Vector3:
	if not ragdoll or not rb.has("Head"):
		return Vector3.ZERO
	var h: Vector3 = rb["Head"]["pos"]
	var gp := _spot()
	return Vector3(h.x - gp.x, 0.0, h.z - gp.z)

func _ragdoll_apply() -> void:
	for n in rb:
		var b: Dictionary = rb[n]
		var rot: Basis = b["rot"]
		var origin: Vector3 = b["pos"] - rot * (b["c"] * b["scale"])
		(parts[n] as Node3D).global_transform = Transform3D(rot * Basis.from_scale(b["scale"]), origin)

func _start_getup() -> void:
	getup_from.clear()
	var inv := global_transform.affine_inverse()   # (the pieces were in world space, the fly-back is in rig space)
	for n in rb:
		var b: Dictionary = rb[n]
		var rot: Basis = b["rot"]
		getup_from[n] = inv * Transform3D(rot * Basis.from_scale(b["scale"]), b["pos"] - rot * (b["c"] * b["scale"]))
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

# ---------- thrown by a rock ----------
func throw(dir: Vector3) -> void:
	throw_dir = dir
	if ragdoll:
		_apply_throw()

func _apply_throw() -> void:
	var d := Vector3(throw_dir.x, 0.0, throw_dir.z)
	throw_dir = Vector3.ZERO
	if d.length() < 0.01:
		return
	d = d.normalized()
	for n in rb:
		var b: Dictionary = rb[n]
		var v := d * THROW_SPEED + Vector3.UP * THROW_UP
		var w := Vector3.UP.cross(d) * THROW_SPIN
		if n == "Head":
			v *= 1.15
		elif n != "Body":
			v += Vector3(randf_range(-1.5, 1.5), randf_range(0.0, 2.0), randf_range(-1.5, 1.5))
			w = Vector3(randf_range(-7.0, 7.0), randf_range(-7.0, 7.0), randf_range(-7.0, 7.0))
		b["v"] = v
		b["w"] = w
	_fly_t = 0.8
	asleep = false
	_rest_time = 0.0

# ---------- in a hiding box ----------
# Others see him squeezed into the box: only the head (and the torso under it), looking where the player looks, blinking and talking.
func set_boxed(on: bool) -> void:
	if on == boxed or parts.size() < 6:
		return
	boxed = on
	if on:
		_unboxed_scale = scale
		_unboxed_pos = position
		scale = Vector3.ONE * BOXED_SCALE
		_box_floor = (get_parent() as Node3D).global_position.y if get_parent() is Node3D else 0.0
		tumble.rotation = Vector3.ZERO
	else:
		scale = _unboxed_scale
		position = _unboxed_pos
	for n in ["Hand_L", "Hand_R", "Foot_L", "Foot_R", "Hat"]:
		if parts.has(n):
			(parts[n] as Node3D).visible = not on

func _pose_boxed(delta: float) -> void:
	for n in rest:
		var node := parts[n] as Node3D
		node.position = rest[n]
		if n == "Head" or n == "Body":
			node.rotation = Vector3.ZERO
	look_s = lerpf(look_s, clampf(look_pitch, -0.7, 0.7), 1.0 - exp(-12.0 * delta))
	var head := parts["Head"] as Node3D
	# nod and peek about the MIDDLE of the head, so it never leaves the box
	var turn_by := Basis.from_euler(Vector3(-look_s, sin(time * 0.9) * 0.12, sin(time * 0.6) * 0.04))
	var mid := Vector3(0.0, 0.5, 0.0)
	head.transform = Transform3D(turn_by, (rest["Head"] as Vector3) + mid - turn_by * mid)
	# sink the whole body until the middle of the head is at the right height (the legs are under the floor, inside the box)
	var centre := head.global_transform * mid
	global_position.y += _box_floor + BOXED_HEAD_Y - centre.y

# ---------- the walk and the wobble ----------
func _process(delta: float) -> void:
	if tumble == null or parts.size() < 6 or not is_visible_in_tree():
		last_pos = global_position
		return
	delta = clampf(delta, 0.0001, 1.0 / 30.0)
	time += delta
	_update_face(delta)
	if boxed:
		_pose_boxed(delta)
		last_pos = global_position
		return
	var vel := (global_position - last_pos) / delta
	last_pos = global_position
	if vel.length() > 30.0:
		vel = Vector3.ZERO   # a jump (he climbed into a box, or just spawned), not running
	vel.y = 0.0
	vel_s = vel_s.lerp(vel, 1.0 - exp(-25.0 * delta))
	var local := global_transform.basis.orthonormalized().inverse() * vel_s
	var fwd := -local.z            # positive = moving the way he faces
	var side := -local.x           # positive = towards the character's own +X side
	var d_fwd := fwd - last_fwd
	var d_side := side - last_side
	last_fwd = fwd
	last_side = side
	var speed := Vector2(local.x, local.z).length()

	# walk cycle
	var stride := lerpf(STRIDE_WALK, STRIDE_SPRINT, clampf((speed - 2.0) / 4.5, 0.0, 1.0))
	if speed > 0.15 and stance < 2:
		phase += speed * delta / stride * TAU
		walk_amount = move_toward(walk_amount, 1.0, delta * 8.0)
	else:
		walk_amount = move_toward(walk_amount, 0.0, delta * 8.0)
	var k := clampf(speed / 4.0, 0.5, 1.3) * walk_amount
	scale = Vector3.ONE   # crouching doesn't squash the whole character any more, only the torso (below)
	var tk := lerpf(crouch_k, TUCK_SCALE, tuck)   # how tall the torso is right now (1 = standing)
	var squish := 1.0 - tk

	# looking up / down: the torso leans (forward = looking down, back = looking up) and the head tilts the rest of the way
	look_s = lerpf(look_s, look_pitch, 1.0 - exp(-14.0 * delta))
	look_k = move_toward(look_k, 1.0 if stance < 2 else 0.0, delta * 6.0)
	var look_down_full := -look_s * look_k   # the model faces +Z, so "nod forward" is a positive turn about X here

	# the head springs (the wobble) are updated first, because the wall check below needs to know where the head is going
	var bob := absf(cos(phase)) * BODY_BOB * k
	var lean := LEAN * clampf(fwd / SPRINT_SPEED, -0.3, 1.0)
	var run := clampf(fwd / SPRINT_SPEED, -0.5, 1.0)
	var nod := sin(2.0 * phase) * 0.06 * k
	# speeding up throws the head back, stopping throws it forward, then it bounces back upright
	pitch = _spring(pitch, -run * HEAD_RUN_LAG + nod, HEAD_STIFFNESS, HEAD_DAMPING, delta, -d_fwd * HEAD_KICK)
	roll = _spring(roll, 0.0, HEAD_STIFFNESS, HEAD_DAMPING, delta, d_side * HEAD_KICK)
	head_y = _spring(head_y, bob, 120.0, 7.0, delta, 0.0)           # the head bounces a little behind the body
	head_z = _spring(head_z, 0.0, 80.0, 5.0, delta, -d_fwd * HEAD_SLIDE * 8.0)
	pitch.x = clampf(pitch.x, -HEAD_MAX, HEAD_MAX)
	roll.x = clampf(roll.x, -HEAD_MAX, HEAD_MAX)
	var hz := clampf(head_z.x, -0.15, 0.15)
	# a wall in front of him: the torso leans less (and the head with it), so head and body stay together
	_update_lean_fit(delta, lean, look_down_full, squish, hz)
	# how far he really looks down: all of it, or less when a wall is in the way (the torso leans less AND the head tilts less)
	var look_down := look_down_full * lean_fit
	var lean_s := lean * lean_fit                                       # (the sprint lean, the head's forward slide and its forward nod are held back by the wall the same way)
	var hz_s := hz * lean_fit
	var pit_s := pitch.x if pitch.x < 0.0 else pitch.x * lean_fit
	var look_lean := clampf(look_down * 0.5, -0.3, 0.55)
	var look_head := clampf(look_down - look_lean, -0.9, 0.9)
	var look_cam := look_lean + look_head                              # how far the head is down for the CAMERA (reduced by a wall, as before)
	# what the OTHERS see: the head always turns all the way to where he looks, a wall only holds back the lean and the slide of the head
	var full_lean := clampf(look_down_full * 0.5, -0.3, 0.55)
	look_total = full_lean + clampf(look_down_full - full_lean, -0.9, 0.9)
	look_lean_now = look_lean
	look_head_now = look_head
	var body_pivot: Vector3 = rest["Body"] + Vector3(0.0, BODY_BOTTOM * squish, 0.0)

	# feet: alternating arcs (they stay on the floor when crouching); when rolling the knees are pulled up
	for i in 2:
		var n := "Foot_L" if i == 0 else "Foot_R"
		if not parts.has(n):
			continue
		var p := phase + i * PI
		var out := signf(rest[n].x)
		var pos: Vector3 = rest[n] + Vector3(0.0, maxf(0.0, cos(p)) * STEP_LIFT * k, sin(p) * STEP_LENGTH * k)
		var rot_x := -cos(p) * 0.35 * k
		var rot_z := 0.0
		pos += Vector3(-out * 0.06, 0.32, 0.14) * tuck
		rot_x += 0.5 * tuck
		(parts[n] as Node3D).position = pos
		(parts[n] as Node3D).rotation = Vector3(rot_x, 0.0, rot_z)

	# hands: swing opposite to the feet, trail behind when he speeds up; they drop with the torso, and hug the knees when rolling
	hand_z = _spring(hand_z, 0.0, 90.0, 6.0, delta, -d_fwd * 0.05)
	for i in 2:
		var n := "Hand_L" if i == 0 else "Hand_R"
		if not parts.has(n):
			continue
		var p := phase + i * PI
		var out := signf(rest[n].x)
		var pos: Vector3 = rest[n] + Vector3(out * 0.03 * k, sin(2.0 * p) * 0.02 * k, -sin(p) * HAND_SWING * k + hand_z.x)
		pos.y -= HAND_DROP * squish
		pos += Vector3(-out * 0.12, -0.08, 0.26) * tuck
		pos = body_pivot + Basis(Vector3.RIGHT, look_lean) * (pos - body_pivot)   # the arms hang from the leaning torso
		if phone_k > 0.001:
			pos = pos.lerp(_phone_hand(out), phone_k)   # both hands on the phone
		(parts[n] as Node3D).rotation = Vector3.ZERO   # (they must come back out of the fall's rotation)
		(parts[n] as Node3D).position = pos

	# the phone itself (not while he is rolling or lying on the floor)
	var phone_wanted := phone_on and stance < 2 and not ragdoll
	phone_k = move_toward(phone_k, 1.0 if phone_wanted else 0.0, delta * 6.0)
	if phone_node != null:
		phone_node.visible = phone_wanted
		if phone_wanted:
			phone_node.transform = Transform3D(_phone_basis() * Basis(Vector3.UP, PI), _phone_center())

	# body: hop, squash and stretch, lean, breathing. Crouching / tucking squashes ONLY this (the torso), keeping its bottom where it was.
	var s := SQUASH * cos(2.0 * phase) * k + 0.015 * sin(time * 2.2) * (1.0 - walk_amount)
	var wide := 1.0 + squish * 0.2   # a squashed torso gets a bit wider
	(parts["Body"] as Node3D).position = rest["Body"] + Vector3(0.0, bob + BODY_BOTTOM * squish, 0.0)
	var lean_all := lean_s + look_lean
	(parts["Body"] as Node3D).rotation = Vector3(lean_all, 0.0, 0.0)   # the whole rotation, so the torso comes back upright after a fall
	(parts["Body"] as Node3D).scale = Vector3((1.0 - s * 0.5) * wide, tk * (1.0 + s), (1.0 - s * 0.5) * wide)

	# head: springs (the wobble). It sits lower on the squashed torso; tucked, it is pushed down and the chin goes to the chest.
	var head := parts["Head"] as Node3D
	head.rotation = Vector3(pit_s + 0.5 * tuck + look_cam, 0.0, roll.x)   # (the body, the push-back from walls and the camera all use this one; the extra tilt the others see comes after)
	head.position = rest["Head"] + Vector3(0.0, head_y.x - TORSO_DROP * squish - 0.12 * tuck + 0.55 * (cos(lean_all) - 1.0), sin(lean_all) * 0.55 + hz_s + 0.1 * tuck)
	# what the wobble does to the eye (player.gd moves the first-person camera by this): the eye with the wobble minus the eye without it
	var dyn_pitch := pit_s + run * HEAD_RUN_LAG
	var eye_rest := _eye_at(0.0, 0.0, 0.0, 0.0, squish, 0.0, 0.0)
	var eye_look := _eye_at(0.0, 0.0, 0.0, 0.0, squish, look_lean, look_cam)
	cam_look_offset = eye_look - eye_rest
	cam_offset = _eye_at(dyn_pitch, roll.x, head_y.x, hz_s, squish, lean_s + look_lean, look_cam) - eye_look
	cam_pitch = dyn_pitch
	cam_roll = roll.x
	_apply_wall_push(delta)
	_apply_extra_tilt(delta, look_total - look_cam)
	# his eye: 0.6 m above the base of the head, turned with the head (the phone and the hands hold on to this)
	eye_model = head.position + Basis(Vector3.RIGHT, look_total) * Vector3(0.0, 0.6, 0.0)

	# the pieces have come off: the simulation (see _physics_process) decides where they are
	if ragdoll:
		_ragdoll_apply()
		return
	if getting_up > 0.0:
		_getup_apply(delta)
	# remember where everything is, to give the pieces this speed if he falls next frame
	for n in parts.keys():
		prev_pose[n] = (parts[n] as Node3D).global_transform
	prev_dt = delta

# where the eye is (model space) for given wobble values; look_lean / look_head (the player's own looking) are the same for both calls
func _eye_at(p: float, r: float, hy: float, hz: float, squish: float, lean_all: float, look: float) -> Vector3:
	var base: Vector3 = rest["Head"] + Vector3(0.0, hy - TORSO_DROP * squish - 0.12 * tuck + 0.55 * (cos(lean_all) - 1.0), sin(lean_all) * 0.55 + hz + 0.1 * tuck)
	var rot := Basis(Vector3.RIGHT, p + 0.5 * tuck + look) * Basis(Vector3.BACK, r)
	return base + rot * Vector3(0.0, 0.6, 0.0)

# ---------- the head and walls ----------
# The head is a big cube (wider than the body). Two things keep it out of walls and furniture, and keep it attached to the body:
#  1. _update_lean_fit: when looking down would swing the head into a wall, the torso leans less and the head tilts less (lean_fit goes towards 0);
#  2. _apply_wall_push: what is still in the wall afterwards (the head alone is wider than the body) is solved by moving the WHOLE
#     character back from the wall (the 'turn' node), so the head never separates from the body. The real position (the capsule) is not changed.
# Floors, ceilings and table tops are ignored.
func _model_xf_noshift() -> Transform3D:
	return global_transform * tumble.transform * Transform3D(turn.basis, Vector3(0.0, -TUMBLE_HEIGHT, 0.0)) * model.transform

# where the head would be (model space position, rotation) if he looked down 'down_full' radians, scaled by kk (1 = all of it)
func _head_pose(kk: float, lean: float, down_full: float, squish: float, hz: float) -> Array:
	var dk := down_full * kk
	var ll := clampf(dk * 0.5, -0.3, 0.55)
	var lh := clampf(dk - ll, -0.9, 0.9)
	var la := lean * kk + ll
	var pit := pitch.x if pitch.x < 0.0 else pitch.x * kk
	var pos: Vector3 = rest["Head"] + Vector3(0.0, head_y.x - TORSO_DROP * squish - 0.12 * tuck + 0.55 * (cos(la) - 1.0), sin(la) * 0.55 + hz * kk + 0.1 * tuck)
	return [pos, Basis.from_euler(Vector3(pit + 0.5 * tuck + ll + lh, 0.0, roll.x))]

func _wall_fit_active() -> bool:
	return wall_fit and is_inside_tree() and stance < 2 and not ragdoll and getting_up <= 0.0 and model != null

# How far the body has to move (world space, horizontal) for the head (at local_pos / rot in model space) to be out of every wall.
func _solve_push(local_pos: Vector3, rot: Basis, start: Vector3) -> Vector3:
	var space := get_world_3d().direct_space_state
	if space == null:
		return start
	_head_shape.size = HEAD_BOX_HALF * 2.0 + Vector3.ONE * (HEAD_WALL_GAP * 2.0)
	var params := PhysicsShapeQueryParameters3D.new()
	params.shape = _head_shape
	params.collision_mask = WORLD_MASK
	params.margin = 0.0
	params.exclude = _not_walls()
	var mx := _model_xf_noshift()
	var mb := mx.basis.orthonormalized()
	var hb := mb * rot
	var push := start
	for i in 5:
		var centre := mx.origin + mb * local_pos + push + hb * HEAD_BOX_CENTER
		params.transform = Transform3D(hb, centre)
		var res := space.collide_shape(params, 16)
		var best := Vector3.ZERO
		for k in range(0, res.size() - 1, 2):
			var d: Vector3 = (res[k + 1] as Vector3) - (res[k] as Vector3)
			var depth := d.length()
			if depth < 0.001 or absf(d.y / depth) > 0.85:
				continue
			d.y = 0.0
			if d.length() > best.length():
				best = d
		if best == Vector3.ZERO:
			break
		push += best
		if push.length() >= HEAD_PUSH_MAX:
			return push.limit_length(HEAD_PUSH_MAX)
	return push

# players are not walls: a colleague's head must not slide away from somebody standing against him
func _not_walls() -> Array[RID]:
	var out: Array[RID] = []
	for k in [get_parent()] + get_tree().get_nodes_in_group("kickers"):
		if k is CollisionObject3D:
			out.append((k as CollisionObject3D).get_rid())
	return out

# how deep the head (at local_pos / rot in model space, with the body moved by 'push') is still inside something, in ANY direction.
# _solve_push only moves the body sideways, so a head that sinks DOWN into a box (looking down next to it) is not seen by it: this is.
func _leftover(local_pos: Vector3, rot: Basis, push: Vector3) -> float:
	var space := get_world_3d().direct_space_state
	if space == null:
		return 0.0
	_head_shape.size = HEAD_BOX_HALF * 2.0 + Vector3.ONE * (HEAD_WALL_GAP * 2.0)
	var params := PhysicsShapeQueryParameters3D.new()
	params.shape = _head_shape
	params.collision_mask = WORLD_MASK
	params.margin = 0.0
	params.exclude = _not_walls()
	var mx := _model_xf_noshift()
	var mb := mx.basis.orthonormalized()
	var hb := mb * rot
	params.transform = Transform3D(hb, mx.origin + mb * local_pos + push + hb * HEAD_BOX_CENTER)
	var res := space.collide_shape(params, 16)
	var worst := 0.0
	for k in range(0, res.size() - 1, 2):
		var other: Vector3 = res[k + 1]
		if other.y < LEAN_FIT_FLOOR_Y:
			continue   # the floor is not a wall
		worst = maxf(worst, ((res[k + 1] as Vector3) - (res[k] as Vector3)).length())
	return worst

# Is this look-down pose fine? kk = how much of the look-down is used (1 = all). Fine = the body is not pushed back more than standing upright
# needs (+ LEAN_FIT_ALLOW) AND the head, after that push, is not in anything (LEAN_FIT_DEPTH).
func _pose_ok(kk: float, lean: float, down_full: float, squish: float, hz: float, allowed: float) -> bool:
	var pose := _head_pose(kk, lean, down_full, squish, hz)
	var push := _solve_push(pose[0], pose[1], Vector3.ZERO)
	if push.length() > allowed:
		return false
	return _leftover(pose[0], pose[1], push) <= LEAN_FIT_DEPTH

func _push_for(kk: float, lean: float, down_full: float, squish: float, hz: float) -> float:
	var pose := _head_pose(kk, lean, down_full, squish, hz)
	return _solve_push(pose[0], pose[1], Vector3.ZERO).length()

func _update_lean_fit(delta: float, lean: float, down_full: float, squish: float, hz: float) -> void:
	var target := 1.0
	if _wall_fit_active():
		var allowed := _push_for(0.0, lean, down_full, squish, hz) + LEAN_FIT_ALLOW
		if not _pose_ok(1.0, lean, down_full, squish, hz, allowed):
			# Looking down all the way puts the head in a wall or in a box. Looking down is not a steady thing (the head can swing
			# round the corner of a box and be fine at 100% and in the box at 50%), so go down from 100% in steps and take the first
			# amount that is fine, then refine it by halving.
			target = 0.0
			var hi := 1.0
			for i in range(1, LEAN_FIT_STEPS + 1):
				var kk := 1.0 - float(i) / float(LEAN_FIT_STEPS)
				if _pose_ok(kk, lean, down_full, squish, hz, allowed):
					var lo := kk
					for j in 3:
						var mid := (lo + hi) * 0.5
						if _pose_ok(mid, lean, down_full, squish, hz, allowed):
							lo = mid
						else:
							hi = mid
					target = lo
					break
				hi = kk
	lean_fit = lerpf(lean_fit, target, 1.0 - exp(-delta * (LEAN_FIT_IN if target < lean_fit else LEAN_FIT_OUT)))   # (smooth: no stepping when the target jumps about)   # (what is still in the wall meanwhile is pushed out by _apply_wall_push)

# What the OTHERS see: his head always turns all the way down to where he looks. A wall only holds back the lean and the slide of the head (and with them
# the camera): so the extra tilt is turned about the MIDDLE of the head (it stays where it is), and made smaller if its corners would go into something.
func _apply_extra_tilt(delta: float, extra: float) -> void:
	var head := parts["Head"] as Node3D
	var target := extra
	var base_basis := Basis.from_euler(head.rotation)
	var base_pos := head.position
	var c := HEAD_BOX_CENTER
	if absf(extra) > 0.01 and _wall_fit_active():
		target = 0.0
		for f in [1.0, 0.8, 0.6, 0.4, 0.2]:
			var rot := Basis(Vector3.RIGHT, extra * f) * base_basis
			if _leftover(base_pos + base_basis * c - rot * c, rot, head_push) <= TILT_DEPTH:
				target = extra * f
				break
	_extra_s = lerpf(_extra_s, target, 1.0 - exp(-delta * (40.0 if absf(target) < absf(_extra_s) else 8.0)))
	if absf(_extra_s) < 0.002:
		_extra_s = 0.0
		return
	var sc := head.scale
	var nb := Basis(Vector3.RIGHT, _extra_s) * base_basis
	head.position = base_pos + base_basis * c - nb * c
	head.basis = nb * Basis.from_scale(sc)

func _apply_wall_push(delta: float) -> void:
	var head := parts["Head"] as Node3D
	var start := head_push.move_toward(Vector3.ZERO, delta * HEAD_PUSH_EASE)   # (pushed out again below if the wall is still there)
	if _wall_fit_active():
		head_push = _solve_push(head.position, Basis.from_euler(head.rotation), start)
	elif stance >= 2 or ragdoll:
		head_push = Vector3.ZERO
	else:
		head_push = start
	var local := global_transform.basis.orthonormalized().inverse() * Vector3(head_push.x, 0.0, head_push.z)
	turn.position = Vector3(local.x, -TUMBLE_HEIGHT, local.z)

# one step of a spring: returns [value, velocity]. 'kick' is an instant push of the velocity (a change of speed).
func _spring(st: Vector2, target: float, stiffness: float, damping: float, delta: float, kick := 0.0) -> Vector2:
	st.y += kick
	var a := -stiffness * (st.x - target) - damping * st.y
	st.y += a * delta
	st.x += st.y * delta
	return st
