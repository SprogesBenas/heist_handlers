extends CharacterBody3D

const SPEED := 4.0              # walking speed (the guard's speed is based on this, see guard.gd)
const SPRINT_SPEED := 6.5       # hold Shift while moving
const STAMINA_MAX := 100.0
const SPRINT_DRAIN := 20.0      # stamina per second while sprinting (full bar = 5 s)
const STAMINA_REGEN := 20.0     # per second, only while standing still or hiding in a box
const STAMINA_RESUME := 25.0    # after running out you can't sprint again until you have this much
# crouching and rolling
const CROUCH_SPEED_FACTOR := 0.5   # crouching halves the walking speed, and you can't sprint while crouched
const ROLL_FORWARD_MIN := 0.6      # a roll only starts when he is running (at most ~53 degrees) towards where he is LOOKING: no rolls backwards or sideways
const ROLL_DISTANCE := 5.0         # metres a roll carries him
const ROLL_SPEED := 10.0           # m/s during the roll: a dash, much faster than sprinting (6.5), so a 5 m roll takes half a second. (character_rig.gd ROLL_TIME must equal ROLL_DISTANCE / ROLL_SPEED)
const ROLL_DRAIN_PER_METER := SPRINT_DRAIN / SPRINT_SPEED   # stamina per metre is the same as sprinting, so a 5 m roll costs what 5 m of sprinting costs
const STUMBLE_TIME := 2.0          # seconds on the floor after hitting a wall during a roll
const STUMBLE_HEAD := 0.45         # eye height while lying on the floor
const KO_FOLLOW := 14.0            # per second: while knocked out, his spot follows his head (he gets up where his head is)
const KO_EYE := Vector3(0.0, 0.5, 0.15)   # the camera while knocked out: inside the head cube (middle, a little forward) in the head's own space
const STUMBLE_BOUNCE := 2.0        # m/s he is thrown back off the wall
# --- bumping into other players (in the waiting room) ---
# The other players are shown as 'avatar' bodies (layer 2, see waiting_room.gd) that carry their speed in the meta value "avatar_vel"
# and their position in "avatar_pos". Everybody works out their OWN half of the collision (equal masses, so each takes half of the
# velocity difference): the one who runs into somebody is stopped and bounced back a little, the one who was run into is pushed away.
# They are NOT part of our collision mask: the engine would push us out of them with no regard for walls (that threw people through
# walls). Instead _bump_avatars moves us out of them itself, and only as far as the walls allow.
const AVATAR_MASK := 2
const TOUCH_RANGE := 0.2           # somebody this close counts as touching for pushing (our screens show each other a moment late, so be generous)
const KEEP_GAP := 0.06             # ...but we are only held this far apart
const SEPARATE_MAX := 0.12         # metres we are moved out of somebody per physics step
const SHOVE_BOUNCE := 0.5          # how bouncy a hard bump is (a slow push doesn't bounce)
const SHOVE_DECEL := 9.0           # m/s² a shove fades out by (floor friction)
const SHOVE_MAX := 7.0             # m/s
enum Stance { STAND, CROUCH, ROLL, STUMBLE }
const MOUSE_SENS := 0.0025
signal sab_ended(type: int, failed: bool)   # a sabotage event on the Runner is over (sabotage.gd logs it)
const Sab := preload("res://scripts/sabotage.gd")
const PhoneScript := preload("res://scripts/phone.gd")   # your phone: P to raise it, arrow keys to use it (does nothing yet)
const QTE_TIME := 2.2         # the sneeze: this long to press SPACE...
const QTE_PRESSES := 5        # ...this many times
# --- one body for everybody (the Runner, the lobby, and the Handlers when they stand up all use these) ---
const HEAD_HEIGHT := 1.6
const EYE_OFFSET := -0.25          # the camera sits this far below HEAD_HEIGHT, so the eyes are at 1.35 m everywhere
const FOV := 75.0                  # vertical field of view of every walking camera
const STAND_EYE := HEAD_HEIGHT + EYE_OFFSET   # 1.35 m
# crouching: the head goes down exactly as far as the character's own head does (his torso squashes, see character_rig.gd), so the eye is at about 1.11 m.
# For a lower or higher crouch set a number here instead, e.g. 1.2 (HEAD_HEIGHT - 0.4).
const RigScript := preload("res://scripts/character_rig.gd")
const CROUCH_HEAD := HEAD_HEIGHT - RigScript.TORSO_DROP * (1.0 - RigScript.CROUCH_SCALE)
# the camera wobbles like the character's head (the springs in character_rig.gd): 0 = off, 1 = exactly like the head, more = wilder
const CAM_WOBBLE_TILT := 0.5       # the nodding / sideways tilt of the view
const CAM_WOBBLE_MOVE := 0.5       # the eye moving with the head (bobbing, hanging back, shooting forward)
const SEND_INTERVAL := 1.0 / 30.0

# true = this is just a "ghost" of the Runner shown to Handlers
var is_remote := false
var show_dot := true            # false where the scene draws its own (handler_room.gd)
var aim_check := Callable()     # (collider) -> can it be clicked? (empty = aim_hud.gd decides)
var lobby_mode := false   # true in the waiting room: moves like the Runner, but nothing is sent to the Net's runner_state (waiting_room.gd syncs it)
var input_locked := false:   # no walking, looking or keys (a panel is open); also while the Esc menu is open
	get:
		return input_locked or Net.menu_open
	set(value):
		input_locked = value

@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera3D
@onready var flashlight: SpotLight3D = $Head/Camera3D/Flashlight

var cam_pivot: Node3D            # the camera hangs from this (it carries the head wobble, the camera itself keeps the stance / roll / sabotage tilt)
var interact_ray := RayCast3D.new()
var send_timer := 0.0

# hiding in a box (see hiding_box.gd)
const HidingBoxScript := preload("res://scripts/hiding_box.gd")
var body_mesh: Node3D          # the character (CharacterRig) or, if the model is missing, a plain capsule
var rig = null
var hiding_box: Node = null
var stamina := STAMINA_MAX
var boost_left := 0.0            # energy drink: seconds of endless stamina
var click_hook := Callable()     # the heist's items (building.gd use_click): true = it used the click
var exhausted := false
var stance := Stance.STAND
# sabotage events on the Runner
var sab_flicker := 0.0       # flashlight flickers
var flick_user_on := true    # what the flashlight would be without the flicker (F still works)
var flick_phase := 0.0
var sab_invert := 0.0        # migraine: movement and mouse inverted
var qte_active := false      # the sneeze quick-time event
var qte_time := 0.0
var qte_presses := 0
var qte_box: VBoxContainer
var qte_bar: ProgressBar
var phone: Node3D
var phone_announced := false   # what the other players have been told about my phone
var flash_announced := false   # ...and about its flash (waiting room only, in a heist the Handlers get it from the runner state)
var _remote_flash := false     # (on the copy of the Runner that the Handlers see) his flash
var _remote_screen: Image      # ...and the last picture of his phone screen
var phone_ghost: Node3D        # (on the copy of the Runner that the Handlers see) his phone in front of him
var shake := 0.0
var move_dir := Vector3.ZERO     # the way he was last moving (a roll goes this way and can't be steered)
var roll_dir := Vector3.ZERO
var roll_left := 0.0
var stumble_left := 0.0
var avatar_bumping := false      # set by the waiting room: the other players are solid and can be pushed
var _touching := false           # was somebody touching us a moment ago (to tell the moment of impact from a steady push)
var shove := Vector3.ZERO        # velocity from being bumped / pushed by other players (fades out)
var knock := Vector3.ZERO        # the push back off the wall after a roll hit it (fades out)
var _fall_tween: Tween           # the eye dropping to the floor (and bouncing) after a fall
var _visual_tween: Tween         # (Handlers' copy) camera and head movement for the current stance
var ghost_hidden := false
var sprinting := false
var stamina_bar: ProgressBar
var hint_label: Label
var _saved_layer := 0
var _saved_mask := 0

func _ready() -> void:
	if not is_remote:
		var aim_layer := CanvasLayer.new()
		aim_layer.layer = 5
		add_child(aim_layer)
		var aim: Control = load("res://scripts/aim_hud.gd").new()
		aim.me = self
		aim_layer.add_child(aim)
		(func(): if hint_label != null: load("res://scripts/key_prompts.gd").skin(hint_label)).call_deferred()
	cam_pivot = Node3D.new()
	head.add_child(cam_pivot)
	camera.reparent(cam_pivot, false)
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.fov = FOV
	camera.cull_mask = 1048575 & ~8   # visibility layer 4 holds the laser beams: the Runner can never see them
	# the character model (assets/character_teen.glb); if it is missing a plain capsule is used
	var r := CharacterRig.new()
	add_child(r)
	r.phone_light = false   # the phone's light is the player's flashlight (it sits on the phone, see phone.attach_light)
	if r.build():
		rig = r
		rig.owner_moves_node = not is_remote   # this machine moves his spot while he lies knocked out (it follows the head)
		if not is_remote:
			add_to_group("kickers")
		body_mesh = r
		r.process_priority = -10   # the rig works out the head BEFORE the camera reads it (same frame: the camera never lags behind the head)
		r.wall_fit = true   # his head never goes into a wall (others see it; the Runner's own rig also gives the camera its head wobble, he just never sees the body)
	else:
		r.queue_free()
		var mesh := CapsuleMesh.new()
		mesh.radius = 0.35
		mesh.height = 1.8
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.95, 0.5, 0.1)
		mesh.material = mat
		var body := MeshInstance3D.new()
		body.mesh = mesh
		body.position.y = 0.9
		body.layers = 4   # visibility layer 3: cameras see it, the Runner's own view doesn't
		add_child(body)
		body_mesh = body
	if is_remote:
		set_physics_process(false)
		set_process_unhandled_input(false)
		collision_layer = 0
		collision_mask = 0
		return
	camera.cull_mask = 3
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	interact_ray.target_position = Vector3(0, 0, -2.5)
	interact_ray.add_exception(self)
	camera.add_child(interact_ray)

	var hint_layer := CanvasLayer.new()
	add_child(hint_layer)
	hint_label = Label.new()
	Keys.live(hint_label, func(): return "Hiding  -  click to come out")
	hint_label.add_theme_font_size_override("font_size", 26)
	hint_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	hint_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	hint_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	hint_label.offset_top = -80.0
	hint_label.visible = false
	hint_layer.add_child(hint_label)

	# the sneeze quick-time event, bottom of the screen
	qte_box = VBoxContainer.new()
	qte_box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	qte_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	qte_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	qte_box.offset_top = -170.0
	qte_box.offset_bottom = -110.0
	qte_box.visible = false
	var qte_label := Label.new()
	Keys.live(qte_label, func(): return "AAA-AAA... SNEEZE! Mash %s to hold it in!" % Keys.label("sneeze").to_upper())
	qte_label.add_theme_font_size_override("font_size", 34)
	qte_label.add_theme_color_override("font_outline_color", Color.BLACK)
	qte_label.add_theme_constant_override("outline_size", 10)
	qte_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	qte_box.add_child(qte_label)
	qte_bar = ProgressBar.new()
	qte_bar.show_percentage = false
	qte_bar.max_value = float(QTE_PRESSES)
	qte_bar.custom_minimum_size = Vector2(420, 22)
	qte_box.add_child(qte_bar)
	hint_layer.add_child(qte_box)

	phone = PhoneScript.new()
	camera.add_child(phone)
	phone.build()
	phone.attach_light(flashlight, true)   # the flashlight is the flash of the phone: it shines from the back of it

	# stamina bar, bottom-left above the microphone meter
	stamina_bar = ProgressBar.new()
	stamina_bar.show_percentage = false
	stamina_bar.min_value = 0.0
	stamina_bar.max_value = STAMINA_MAX
	stamina_bar.value = STAMINA_MAX
	stamina_bar.custom_minimum_size = Vector2(300, 14)
	stamina_bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	stamina_bar.offset_left = 20.0
	stamina_bar.offset_right = 320.0
	stamina_bar.offset_top = -92.0
	stamina_bar.offset_bottom = -78.0
	stamina_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint_layer.add_child(stamina_bar)

# The camera is the character's eye. When he looks up or down his torso leans (about the hips) and his head tilts (about its base),
# see character_rig.gd: looking down the eye goes forward and down, looking up it goes back (and a little down).
# These numbers are the character's own measurements (the head's base is 0.55 m above the hips, the eye 0.6 m above the head's base),
# so the camera and the character's head always end up in the same place.
const EYE_BODY_LEVER := 0.55       # hips -> base of the head
const EYE_HEAD_LEVER := 0.6        # base of the head -> eye
const CAM_FOLLOW := 12.0           # per second: how fast the camera follows the head's lean and its push-back from walls. The head (what the others see) reacts at once, the camera
								   # a moment later: turning on the spot next to a box swings the big head's corners into the box, and the camera must not lurch with every corner.
const CAM_PUSH_RELEASE := 1.5      # m/s: how fast the camera slides back to where the head wants it once the wall is out of the way
const CAM_PUSH_MAX := 0.7          # a wall never pushes the camera further than this
const EYE_RADIUS := 0.22           # the camera is treated as a ball this big: it stops this far from walls (more than the near plane needs)
var eye_base := Vector3(0.0, EYE_OFFSET, 0.0)   # where the camera sits in the head when he looks straight ahead
var _lean_k := 1.0
var _look_off_s := Vector3.ZERO      # (smoothed, see CAM_FOLLOW)
var _wall_push_s := Vector3.ZERO
var _cam_push := Vector3.ZERO        # how far a wall pushes the camera away from where the head wants it (world space)
var _eye_ball := SphereShape3D.new()

# How far the eye moves from its straight-ahead spot when the head is pitched: x = 0, y = up/down, z = forward (-Z) / back (+Z).
# This is in the BODY's frame (it only turns with the yaw, not with the pitch).
func _eye_lean_offset(pitch: float, fit := 1.0) -> Vector3:   # fit < 1: a wall is in the way, the body leans less (the rig decides, see character_rig.gd lean_fit)
	var down := -pitch * fit
	var lean := clampf(down * 0.5, -0.3, 0.55)               # the same split between torso lean and head tilt as the character
	var tilt := lean + clampf(down - lean, -0.9, 0.9)
	var lean_k := lean
	var fwd := EYE_BODY_LEVER * sin(lean_k) + EYE_HEAD_LEVER * sin(tilt)
	var dy := EYE_BODY_LEVER * (cos(lean_k) - 1.0) + EYE_HEAD_LEVER * (cos(tilt) - 1.0)
	return Vector3(0.0, dy, -fwd)

func _process(delta: float) -> void:
	_eye_ball.radius = EYE_RADIUS
	# the character leans and tilts his head with where he looks (for the Handlers' copy, building.gd sets the head's pitch)
	if rig != null:
		rig.look_pitch = head.rotation.x
	# ...and the camera moves with his head (not while rolling, lying down or hiding: those have their own camera movement)
	# The flashlight is the phone's flash: no phone in your hand, no light.
	if not is_remote:
		if (phone == null or not phone.is_open) and (flashlight.visible or flick_user_on):
			flashlight.visible = false
			flick_user_on = false
		if phone != null:
			phone.set_flash(flashlight.visible)
	_lean_k = move_toward(_lean_k, 1.0 if (stance < Stance.ROLL and hiding_box == null) else 0.0, delta * 6.0)
	eye_base.y = 0.0 if (hiding_box != null or ghost_hidden) else EYE_OFFSET   # (in a box the eyes stay at the peek holes)
	var pitch := head.rotation.x
	var wob := Vector3.ZERO
	var wob_rot := Vector3.ZERO
	var look_off := _eye_lean_offset(pitch, rig.lean_fit if rig != null else 1.0)
	var wall_push := Vector3.ZERO   # the rig moves the whole body back from a wall so its big head is out of it; the camera goes with it
	var wobble_on := GameSettings.camera_wobble
	if rig != null and not rig.ragdoll:
		if hiding_box == null and not ghost_hidden:
			wall_push = Vector3(rig.head_push.x, 0.0, rig.head_push.z) * _lean_k
		if wobble_on:
			# where the character's head REALLY is when he looks down (torso lean + head tilt + the wall check): the camera takes it from the rig
			look_off = Vector3(-rig.cam_look_offset.x, rig.cam_look_offset.y, -rig.cam_look_offset.z)
			# the head's wobble: the eye moves and the view tilts with it (the model faces +Z, the body -Z, so x and z flip)
			wob = Vector3(-rig.cam_offset.x, rig.cam_offset.y, -rig.cam_offset.z) * CAM_WOBBLE_MOVE
			wob_rot = Vector3(-rig.cam_pitch, 0.0, -rig.cam_roll) * CAM_WOBBLE_TILT
		# (wobble off, in the Esc menu: the view only follows where he looks, like before the wobble existed: look_off stays the plain look lean)
	var kf := 1.0 - exp(-delta * CAM_FOLLOW)
	_wall_push_s = _wall_push_s.lerp(wall_push, kf)
	wall_push = _wall_push_s
	if wobble_on:
		_look_off_s = _look_off_s.lerp(look_off, kf)
		look_off = _look_off_s
	else:
		_look_off_s = look_off
	var d := (look_off + wob) * _lean_k
	# The camera is a child of the pitched head, so the eye's spot (given in the body's frame) has to be turned back by the pitch.
	# (Both the straight-ahead spot and the lean: turning only the lean left the eye drifting the wrong way.)
	var to_head := Basis(Vector3.RIGHT, -pitch)
	var local_from := to_head * eye_base
	var local_to := to_head * (eye_base + d)
	# Walls, furniture, the floor: the eye may not go into them. The camera is a ball; where the head wants the eye (lean + wobble) the ball is
	# PUSHED OUT of whatever it is in, by the shortest way. That is continuous: when the wobble swings the eye towards an object the camera
	# slides along it, it never snaps (the old all-or-nothing 'stop on the line' flipped between 0 and 1 with every swing of the wobble).
	# Pushed in at once (never see through), released slowly (CAM_PUSH_RELEASE), so it also does not twitch when the wobble swings back.
	var gt := head.global_transform
	var want_w := gt * local_to + wall_push
	if is_inside_tree() and _lean_k > 0.02 and hiding_box == null and not ghost_hidden:
		_cam_push = _cam_push.move_toward(Vector3.ZERO, delta * CAM_PUSH_RELEASE)
		var space := get_world_3d().direct_space_state
		var qp := PhysicsShapeQueryParameters3D.new()
		qp.shape = _eye_ball
		qp.collision_mask = 1
		qp.exclude = [get_rid()]
		var p := want_w + _cam_push
		for i in 4:
			qp.transform = Transform3D(Basis.IDENTITY, p)
			var res := space.collide_shape(qp, 8)
			var best := Vector3.ZERO
			for k in range(0, res.size() - 1, 2):
				var dd: Vector3 = (res[k + 1] as Vector3) - (res[k] as Vector3)
				if dd.length() > best.length():
					best = dd
			if best == Vector3.ZERO:
				break
			p += best
		# safety against tunnelling (a very thin wall): the line from the straight-ahead eye to the camera may not cross anything
		var rq := PhysicsRayQueryParameters3D.create(gt * local_from, p, 1)
		rq.exclude = [get_rid()]
		var hit := space.intersect_ray(rq)
		if not hit.is_empty():
			p = (hit["position"] as Vector3) + (hit["normal"] as Vector3) * EYE_RADIUS
		_cam_push = (p - want_w).limit_length(CAM_PUSH_MAX)
		local_to = gt.affine_inverse() * (want_w + _cam_push)
	else:
		_cam_push = Vector3.ZERO
	cam_pivot.position = local_to
	cam_pivot.rotation = wob_rot * _lean_k
	camera.position = Vector3.ZERO
	if not is_remote:
		if phone != null and phone.is_open != phone_announced:
			phone_announced = phone.is_open   # the Handlers see him holding it (his feed and the cameras)
			Net.send_event("phone:%d" % multiplayer.get_unique_id(), 1.0 if phone_announced else 0.0)   # (the lobby needs to know whose phone)
		if lobby_mode and flashlight.visible != flash_announced:
			flash_announced = flashlight.visible
			Net.send_event("flash:%d" % multiplayer.get_unique_id(), 1.0 if flash_announced else 0.0)   # (the lobby shows the flash on his avatar's phone)
		_sab_tick(delta)
		if shake > 0.0:
			camera.position += Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), 0.0) * shake * 0.05
	_apply_ko_camera()

# ---------- sabotage events (phase 9, started by sabotage.gd) ----------
func sab_start(type: int) -> void:
	match type:
		Sab.FLICKER:
			if sab_flicker <= 0.0:
				if not flashlight.visible:   # only a flashlight that is in use can start to flicker
					sab_ended.emit.call_deferred(Sab.FLICKER, false)
					return
				flick_user_on = true
				sab_flicker = 8.0
		Sab.NAUSEA:
			sab_invert = NAUSEA_TIME
		Sab.SNEEZE:
			phone.close()   # the phone goes away, the sneeze is coming
			qte_active = true
			qte_time = QTE_TIME
			qte_presses = 0
			qte_bar.value = 0.0
			qte_box.visible = true

func sab_clear_all() -> void:
	if sab_flicker > 0.0:
		flashlight.visible = flick_user_on
	sab_flicker = 0.0
	sab_invert = 0.0
	_nausea_overlay(0.0)
	qte_active = false
	qte_box.visible = false
	AudioServer.set_bus_volume_db(0, 0.0)
	camera.rotation.z = 0.0

const NAUSEA_TIME := 7.0
var _nausea: ColorRect

# swirls the picture around the middle of the screen (0 = gone)
func _nausea_overlay(strength: float) -> void:
	if strength <= 0.0:
		if _nausea != null:
			_nausea.get_parent().visible = false
		return
	if _nausea == null:
		var layer := CanvasLayer.new()
		layer.layer = 2
		add_child(layer)
		_nausea = ColorRect.new()
		_nausea.set_anchors_preset(Control.PRESET_FULL_RECT)
		_nausea.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var shader := Shader.new()
		shader.code = """shader_type canvas_item;
uniform sampler2D screen : hint_screen_texture, filter_linear;
uniform float strength = 0.0;
void fragment() {
	vec2 d = SCREEN_UV - vec2(0.5);
	float r = length(d);
	float a = strength * sin(TIME * 1.7) * 1.1 * max(0.0, 0.7 - r);
	vec2 q = vec2(d.x * cos(a) - d.y * sin(a), d.x * sin(a) + d.y * cos(a)) + vec2(0.5);
	vec2 ghost = vec2(cos(TIME * 2.3), sin(TIME * 2.3)) * 0.012 * strength;
	COLOR = mix(texture(screen, q), texture(screen, q + ghost), 0.4);
}"""
		var mat := ShaderMaterial.new()
		mat.shader = shader
		_nausea.material = mat
		layer.add_child(_nausea)
	_nausea.get_parent().visible = true
	(_nausea.material as ShaderMaterial).set_shader_parameter("strength", strength)

func _sab_tick(delta: float) -> void:
	shake = maxf(shake - delta * 2.0, 0.0)
	if sab_flicker > 0.0 and not flick_user_on:   # switched off / put away: nothing left to flicker
		sab_flicker = 0.001
	if sab_flicker > 0.0:
		sab_flicker -= delta
		flick_phase -= delta
		if flick_phase <= 0.0:
			flick_phase = randf_range(0.04, 0.28)
			flashlight.visible = flick_user_on and randf() > 0.45
		if sab_flicker <= 0.0:
			flashlight.visible = flick_user_on
			sab_ended.emit(Sab.FLICKER, false)
	if sab_invert > 0.0:   # nausea: the picture swirls and sways (the controls stay as they are)
		sab_invert -= delta
		var strength := clampf(minf(sab_invert, NAUSEA_TIME - sab_invert), 0.0, 1.0)   # fades in and out
		camera.rotation.z = sin(Time.get_ticks_msec() / 420.0) * 0.16 * strength
		_nausea_overlay(strength)
		if sab_invert <= 0.0:
			camera.rotation.z = 0.0
			_nausea_overlay(0.0)
			sab_ended.emit(Sab.NAUSEA, false)
	if qte_active:
		qte_time -= delta
		if qte_time <= 0.0:
			_qte_end(false)

func _qte_press() -> void:
	qte_presses += 1
	qte_bar.value = float(qte_presses)
	if qte_presses >= QTE_PRESSES:
		_qte_end(true)

func _qte_end(held_it: bool) -> void:
	qte_active = false
	qte_box.visible = false
	_deafen(0.45)   # holding a sneeze in or letting it out: you can't hear a thing for a moment
	if held_it:
		sab_ended.emit(Sab.SNEEZE, false)
		return
	shake = 0.6   # ACHOO: the camera jerks and every guard nearby hears it
	head.rotation.x = clampf(head.rotation.x + 0.2, deg_to_rad(-85), deg_to_rad(85))
	var b := get_parent()
	if b != null and b.has_method("_on_loud"):
		b._on_loud()
	sab_ended.emit(Sab.SNEEZE, true)

# everything goes quiet for a moment, then comes back
func _deafen(secs: float) -> void:
	AudioServer.set_bus_volume_db(0, -60.0)
	var t := create_tween()
	t.tween_interval(secs)
	t.tween_method(func(db: float): AudioServer.set_bus_volume_db(0, db), -60.0, 0.0, 0.25)

func _exit_tree() -> void:
	AudioServer.set_bus_volume_db(0, 0.0)

# the Handlers' copy of the Runner: show / hide the phone he is holding up
func set_phone_visible(on: bool) -> void:
	if phone_ghost == null:
		phone_ghost = PhoneScript.new()
		camera.add_child(phone_ghost)
		phone_ghost.build(true, 2, true)   # layer 2: only the Runner's feed (the first-person view) sees this one
		phone_ghost.attach_light(flashlight, true)   # his flashlight shines from the back of his phone
		if _remote_screen != null:
			phone_ghost.set_screen_image(_remote_screen)
	phone_ghost.show_ghost(on)
	if rig != null:
		rig.set_phone(on)   # ...and the character holds one in his hands for the camera tiles
	_apply_remote_flash()

# the Handlers' copy of the Runner: a picture of his phone screen arrived (on his phone in the feed and in the hands of his character)
func set_phone_screen(img: Image) -> void:
	_remote_screen = img
	if phone_ghost != null:
		phone_ghost.set_screen_image(img)
	if rig != null:
		rig.set_phone_screen(img)

# the Handlers' copy of the Runner: his phone's flash is on / off (the lit area, and the lamp on the back of the phone)
func set_flash_visible(on: bool) -> void:
	_remote_flash = on
	_apply_remote_flash()

func _apply_remote_flash() -> void:
	var on := _remote_flash and phone_ghost != null   # (the light sits on the phone: no phone, no flash)
	flashlight.visible = on
	if phone_ghost != null:
		phone_ghost.set_flash(on)
	if rig != null:
		rig.set_flash(on)

# the phone gets its keys first (before the mic threshold arrows and everything else)
func _input(event: InputEvent) -> void:
	if is_remote or input_locked or phone == null:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if phone.is_open and phone.handle_key(event):   # arrows, typing in the chat, the games, Esc
			get_viewport().set_input_as_handled()
		elif Keys.pressed(event, "phone") and stance != Stance.STUMBLE:
			phone.toggle()   # raise / put away the phone
			get_viewport().set_input_as_handled()

func _unhandled_input(event: InputEvent) -> void:
	if input_locked:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		if stance == Stance.STUMBLE:
			return   # lying on the floor: he can't look around
		rotate_y(-event.relative.x * MOUSE_SENS)
		head.rotate_x(-event.relative.y * MOUSE_SENS)
		head.rotation.x = clampf(head.rotation.x, deg_to_rad(-85), deg_to_rad(85))
	elif event is InputEventKey and event.pressed and not event.echo:
		if qte_active and Keys.pressed(event, "sneeze"):
			_qte_press()
			get_viewport().set_input_as_handled()
			return
		if stance == Stance.STUMBLE and not Keys.is_back(event):
			return   # nothing but Esc works while he's down
		if Keys.pressed(event, "flash"):
			if phone == null or not phone.is_open:
				pass   # the flash is the phone's: take the phone out first (P)
			elif sab_flicker > 0.0:
				flick_user_on = not flick_user_on
			else:
				flashlight.visible = not flashlight.visible
		elif Keys.pressed(event, "interact"):
			if hiding_box != null:
				_exit_hiding()
			else:
				_try_interact()
		elif Keys.pressed(event, "crouch"):
			_try_roll()   # crouch while sprinting = roll
	elif event is InputEventMouseButton and event.pressed:
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED   # (this click only takes the mouse back)
		elif event.button_index == MOUSE_BUTTON_LEFT and stance != Stance.STUMBLE:
			if hiding_box != null:
				_exit_hiding()
			elif not (click_hook.is_valid() and click_hook.call()):
				_try_interact(true)

func _try_interact(clicked := false) -> void:
	# the boxes are low, so the eye-level ray can pass over them: check for a box in front of him first
	var box := null if clicked else _box_in_front()   # (a click must be ON the box)
	if box != null:
		_enter_hiding(box)
		return
	interact_ray.force_raycast_update()
	if interact_ray.is_colliding():
		var target := interact_ray.get_collider()
		if target != null and target.is_in_group("hiding_box"):
			_enter_hiding(target)
		elif target != null and target.has_method("interact"):
			target.interact(global_position)

# ---------- hiding ----------
func _box_in_front() -> Node:
	var fwd := -global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var best: Node = null
	var best_d := 2.2
	for b in get_tree().get_nodes_in_group("hiding_box"):
		var to: Vector3 = (b as Node3D).global_position - global_position
		to.y = 0.0
		var d := to.length()
		if d < best_d and (d < 0.6 or fwd.dot(to / d) > 0.5):
			best = b
			best_d = d
	return best

func _enter_hiding(box: Node) -> void:
	var room := get_parent()
	if room != null and room.has_method("box_taken") and room.box_taken(box):
		return   # one player per box
	roll_left = 0.0
	camera.rotation.x = 0.0
	_set_stance(Stance.STAND)
	hiding_box = box
	global_position = box.global_position + Vector3(0, 0.05, 0)
	velocity = Vector3.ZERO
	_saved_layer = collision_layer
	_saved_mask = collision_mask
	collision_layer = 0   # nothing bumps into the Runner (or him into the box) while he's inside
	collision_mask = 0
	head.position.y = HidingBoxScript.PEEK_HEIGHT   # eye level = the height of the box's peek holes
	head.rotation.x = 0.0
	# turn to the peek hole he was already facing most
	var side: Vector3 = box.global_transform.basis.x
	var fwd := -global_transform.basis.z
	var d := side if fwd.dot(side) >= 0.0 else -side
	rotation.y = atan2(-d.x, -d.z)
	body_mesh.visible = false
	hint_label.visible = true
	var b := get_parent()
	if b != null and b.has_method("set_runner_hidden"):
		b.set_runner_hidden(true)

func _exit_hiding() -> void:
	var box := hiding_box
	hiding_box = null
	global_position = box.exit_position(-global_transform.basis.z)
	collision_layer = _saved_layer
	collision_mask = _saved_mask
	head.position.y = HEAD_HEIGHT
	body_mesh.visible = true
	hint_label.visible = false
	var b := get_parent()
	if b != null and b.has_method("set_runner_hidden"):
		b.set_runner_hidden(false)

# for the Handlers' copy of the Runner (the real Runner does this himself above)
func set_hidden_visual(h: bool) -> void:
	ghost_hidden = h
	if rig == null:
		body_mesh.scale = Vector3.ONE
		body_mesh.position.y = 0.9
	if rig != null:
		rig.set_boxed(h)   # the others see him squeezed into the box, looking around
		body_mesh.visible = true
	else:
		body_mesh.visible = not h
	head.position.y = HidingBoxScript.PEEK_HEIGHT if h else HEAD_HEIGHT   # the Handlers' feed camera sits low in the box too

# for the Handlers' copy: crouching, rolling and lying on the floor lower the feed camera and the body
func set_stance_visual(st: int) -> void:
	if ghost_hidden:
		return
	if _visual_tween != null:
		_visual_tween.kill()   # (a roll's camera turn must not carry on into the fall that interrupted it)
	var h: float = [HEAD_HEIGHT, CROUCH_HEAD, 0.5, STUMBLE_HEAD][st]
	if rig != null:
		rig.set_stance(st)   # the character crouches, tucks into a roll, and flops onto the floor by himself
	else:
		var k := clampf(h / HEAD_HEIGHT, 0.4, 1.0)
		body_mesh.scale = Vector3(1.0, k, 1.0)
		body_mesh.position.y = 0.9 * k
	_visual_tween = create_tween().set_parallel(true)
	match st:
		Stance.ROLL:
			_visual_tween.tween_property(head, "position:y", h, 0.12)
			camera.rotation.x = 0.0
			_visual_tween.tween_property(camera, "rotation:x", -TAU, ROLL_DISTANCE / ROLL_SPEED).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
			_visual_tween.chain().tween_callback(func(): camera.rotation.x = 0.0)
		Stance.STUMBLE:
			camera.rotation.x = wrapf(camera.rotation.x, -PI, PI)
			_visual_tween.tween_property(head, "position:y", h, 0.5).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
			_visual_tween.tween_property(camera, "rotation:x", -0.5, 0.4)
		_:
			_visual_tween.tween_property(head, "position:y", h, 0.15)
			_visual_tween.tween_property(camera, "rotation:x", 0.0, 0.2)

# ---------- crouching and rolling ----------
func _set_stance(st: Stance) -> void:
	if st == stance:
		return
	stance = st
	var b := get_parent()
	if b != null and b.has_method("set_runner_stance"):
		b.set_runner_stance(int(st))
	if rig != null and not is_remote and (st == Stance.STUMBLE or rig.stance == 3):
		rig.set_stance(3 if st == Stance.STUMBLE else 0)   # (his own body falls too: the head camera and getting up at the head need it. In the waiting room this was done already)

# crouch while sprinting FORWARD: roll forward. Needs the stamina for the whole roll, otherwise nothing happens (he just crouches).
# He can only roll the way he is looking: running backwards or sideways (S, or A / D alone) and pressing crouch does not roll.
func _try_roll() -> void:
	if input_locked or hiding_box != null or stance != Stance.STAND or not sprinting or exhausted or move_dir == Vector3.ZERO:
		return
	var facing := -global_transform.basis.z
	facing.y = 0.0
	facing = facing.normalized()
	if move_dir.dot(facing) < ROLL_FORWARD_MIN:
		return   # not running forward
	if stamina < ROLL_DISTANCE * ROLL_DRAIN_PER_METER:
		return
	roll_dir = facing
	roll_left = ROLL_DISTANCE
	_set_stance(Stance.ROLL)

# Is somebody touching us? Called after every move with 'input_vel', the velocity we were trying to move with (without any shove).
# We take our half of the collision:
#  - whoever is pushed gets the speed of whoever pushes: 'shove' (fades out like sliding on the floor). A slow push doesn't bounce, a hard bump does.
#  - whoever runs into somebody is just stopped by his body, and gets a small bounce back at a hard impact (the moment the bodies meet).
# Returns true when we are walking / rolling into somebody.
func _bump_avatars(input_vel: Vector3) -> bool:
	if not avatar_bumping or not is_inside_tree():
		_touching = false
		return false
	var space := get_world_3d().direct_space_state
	var cs := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if space == null or cs == null:
		return false
	var params := PhysicsShapeQueryParameters3D.new()
	params.shape = cs.shape
	params.transform = cs.global_transform
	params.collision_mask = AVATAR_MASK
	params.margin = TOUCH_RANGE
	var hits := space.intersect_shape(params, 6)
	# the nearest avatar tells us how fast the other one is going
	var other_v := Vector3.ZERO
	var other_pos := global_position
	var best := INF
	for h in hits:
		var c = h["collider"]
		if c is Object and (c as Object).has_meta("avatar_vel"):
			var apos: Vector3 = (c as Object).get_meta("avatar_pos", global_position)
			var dist := apos.distance_to(global_position)
			if dist < best:
				best = dist
				other_pos = apos
				other_v = (c as Object).get_meta("avatar_vel")
	if best == INF:
		_touching = false
		return false
	# the direction of every push is from his middle to ours, however his head is tilted
	var n := Vector3(global_position.x - other_pos.x, 0.0, global_position.z - other_pos.z)
	if n.length() < 0.001:
		n = Vector3(-input_vel.x, 0.0, -input_vel.z)
	if n.length() < 0.001:
		n = Vector3.BACK
	n = n.normalized()
	# step out of him (as far as the walls allow, so nobody gets squeezed through a wall)
	var depth := 0.0
	var contacts := space.collide_shape(params, 12)
	for i in range(0, contacts.size() - 1, 2):
		depth = maxf(depth, (contacts[i + 1] as Vector3).distance_to(contacts[i] as Vector3))
	depth = minf(maxf(depth - (TOUCH_RANGE - KEEP_GAP), 0.0), SEPARATE_MAX)
	if depth > 0.001:
		move_and_collide(n * depth)
	# being pushed
	var push_vn := (Vector3(shove.x, 0.0, shove.z) - other_v).dot(n)   # negative = he is coming at us
	if push_vn < -0.05:
		var e := SHOVE_BOUNCE if push_vn < -3.0 else 0.0
		shove += n * (-(1.0 + e) * 0.5 * push_vn)
	# running into him: a small bounce at the moment of a hard impact
	var run_vn := (Vector3(input_vel.x, 0.0, input_vel.z) - other_v).dot(n)
	if not _touching and run_vn < -3.0:
		shove += n * (-SHOVE_BOUNCE * 0.5 * run_vn)
	shove = shove.limit_length(SHOVE_MAX)
	_touching = true
	return run_vn < -0.5

func _roll_step(delta: float) -> void:
	var step := minf(ROLL_SPEED * delta, roll_left)
	var spd := step / delta
	velocity.x = roll_dir.x * spd
	velocity.z = roll_dir.z * spd
	var before := global_position
	move_and_slide()
	var moved := Vector2(global_position.x - before.x, global_position.z - before.z).length()
	roll_left -= moved
	stamina = maxf(stamina - moved * ROLL_DRAIN_PER_METER, 0.0)   # the same stamina per metre as running
	if stamina <= 0.0:
		exhausted = true
	_update_stamina_bar()
	# somebody in the way: the roll stops there and he gets shoved (see _bump_avatars)
	if _bump_avatars(Vector3(roll_dir.x * ROLL_SPEED, 0.0, roll_dir.z * ROLL_SPEED)) and roll_left > 0.05:
		roll_left = 0.0
		camera.rotation.x = 0.0
		_set_stance(Stance.STAND)
		return
	# a wall in the way: any wall that is (mostly) facing us stops the roll, whatever the angle we came in at
	for i in get_slide_collision_count():
		var n := get_slide_collision(i).get_normal()
		if absf(n.y) < 0.5 and n.dot(roll_dir) < -0.3 and roll_left > 0.05:
			_start_stumble(n)
			return
	if roll_left <= 0.05:
		camera.rotation.x = 0.0
		_set_stance(Stance.STAND)

# hit a wall in the middle of the roll: thrown back a little, then down on the floor
func _start_stumble(wall_normal: Vector3) -> void:
	_set_sprinting(false)
	roll_left = 0.0
	stumble_left = STUMBLE_TIME
	var away := Vector3(wall_normal.x, 0.0, wall_normal.z).normalized()
	knock = away * STUMBLE_BOUNCE
	camera.rotation.x = wrapf(camera.rotation.x, -PI, PI)   # (he may be upside down in the middle of the turn: go to the nearest upright, don't spin back)
	if rig != null:
		rig.knock_impulse = knock   # the pieces are thrown away from the wall
	_set_stance(Stance.STUMBLE)
	# the eye drops to the floor and bounces there; looking is locked, so the camera just tips towards the ground
	if _fall_tween != null:
		_fall_tween.kill()
	_fall_tween = create_tween().set_parallel(true)
	_fall_tween.tween_property(head, "position:y", STUMBLE_HEAD, 0.5).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	_fall_tween.tween_property(camera, "rotation:x", -0.5, 0.4)

# Hit by a thrown rock (the waiting room calls this on the machine of the player who was hit). He falls exactly like after hitting a wall
# in a roll (STUMBLE_TIME seconds on the floor, thrown a little way along the rock's direction). Returns false when nothing happened:
# he is already down (hits do NOT stack: the timer is never extended) or he is hiding in a box.
func rock_hit(rock_dir: Vector3) -> bool:
	if is_remote or hiding_box != null or stance == Stance.STUMBLE:
		return false
	roll_left = 0.0   # (a roll in progress is over)
	var away := Vector3(rock_dir.x, 0.0, rock_dir.z)
	if away.length() < 0.01:
		away = -global_transform.basis.z
	_start_stumble(away.normalized())
	if rig != null:
		knock = Vector3.ZERO   # his spot follows the flying body instead of being pushed separately
		rig.throw(away)
	return true

# Knocked out: his spot (what he will stand up on) follows his HEAD, so he gets up where his head is. (The pieces are simulated in world space:
# they don't care where the spot is. Other players kicking the pieces is handled by the rig, see CharacterRig._kick_check.)
func _follow_head(delta: float) -> void:
	if rig == null or not rig.ragdoll:
		return
	var want: Vector3 = rig.head_offset_world() * minf(1.0, KO_FOLLOW * delta)
	if want.length() > 0.001:
		move_and_collide(want)

# the walking players are kickers for lying bodies (see CharacterRig._kick_check)
func kick_state() -> Array:
	var v := get_real_velocity()
	return [global_position, Vector3(v.x, 0.0, v.z)]

# Knocked out: the camera is INSIDE the head, exactly where the head is and looking where it looks (so being kicked around is felt).
# Getting up: the view eases back to the normal one while the pieces fly back.
func _apply_ko_camera() -> void:
	if rig == null or not rig.parts.has("Head"):
		return
	var w := 0.0
	if stance == Stance.STUMBLE and rig.ragdoll:
		w = 1.0
	elif rig.getting_up > 0.0:
		w = 1.0 - smoothstep(0.0, 1.0, rig.getting_up)
	if w <= 0.001:
		return
	var hx: Transform3D = (rig.parts["Head"] as Node3D).global_transform
	var ko := Transform3D(hx.basis.orthonormalized() * Basis(Vector3.UP, PI), hx * KO_EYE)   # (the face looks along the head's +Z, a camera looks along -Z)
	# Move the PIVOT, never the camera itself: the pivot is set fresh every frame, so nothing of the fallen view is left behind
	# when he is up again (written onto the camera, the sideways tilt stayed there for good).
	var view := cam_pivot.global_transform * camera.transform
	cam_pivot.global_transform = view.interpolate_with(ko, w) * camera.transform.affine_inverse()

func _update_stance_visual(delta: float) -> void:
	if stance == Stance.STUMBLE:
		return   # the fall tween (above) moves the eye
	var h := HEAD_HEIGHT
	match stance:
		Stance.CROUCH:
			h = CROUCH_HEAD
		Stance.ROLL:
			h = 0.5
	head.position.y = lerpf(head.position.y, h, minf(delta * 12.0, 1.0))
	if stance == Stance.ROLL:
		var p := clampf(1.0 - roll_left / ROLL_DISTANCE, 0.0, 1.0)
		camera.rotation.x = -smoothstep(0.0, 1.0, p) * TAU   # turns over once, slow at the start and the end
	else:
		camera.rotation.x = lerpf(camera.rotation.x, 0.0, minf(delta * 10.0, 1.0))

func _physics_process(delta: float) -> void:
	if hiding_box != null:
		velocity = Vector3.ZERO   # stay put inside the box, but keep sending the state
		_set_sprinting(false)
		_regen_stamina(delta)
		_send_state(delta)
		return
	if not is_on_floor():
		velocity += get_gravity() * delta

	if stance == Stance.ROLL:
		_roll_step(delta)
		_update_stance_visual(delta)
		_send_state(delta)
		return
	if stance == Stance.STUMBLE:
		# on the floor: no stamina comes back and he can't look around. The pieces were thrown when he fell (see _start_stumble); now the
		# spot he will stand up on just follows his head.
		velocity.x = 0.0
		velocity.z = 0.0
		move_and_slide()
		_follow_head(delta)
		stumble_left -= delta
		if stumble_left <= 0.0:
			if _fall_tween != null:
				_fall_tween.kill()
			knock = Vector3.ZERO
			_set_stance(Stance.STAND)
		_update_stance_visual(delta)
		_send_state(delta)
		return

	var input_dir := Vector2.ZERO
	if not input_locked:
		if Keys.down("forward"): input_dir.y -= 1
		if Keys.down("back_move"): input_dir.y += 1
		if Keys.down("left"): input_dir.x -= 1
		if Keys.down("right"): input_dir.x += 1

	if phone != null and phone.captures_keys():
		input_dir = Vector2.ZERO   # typing in the chat / playing a game
	var direction := (transform.basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()
	if sab_invert > 0.0:   # nausea: he can't quite walk a straight line
		direction = direction.rotated(Vector3.UP, sin(Time.get_ticks_msec() / 330.0) * 0.28)
	var moving := input_dir != Vector2.ZERO
	if moving:
		move_dir = direction
	var crouch_held := not input_locked and Keys.down("crouch")
	_set_stance(Stance.CROUCH if crouch_held else Stance.STAND)
	if boost_left > 0.0:
		boost_left -= delta
		stamina = STAMINA_MAX
		exhausted = false
	var want_sprint := moving and not exhausted and stamina > 0.0 and not crouch_held and Keys.down("sprint")
	_set_sprinting(want_sprint)
	var speed := SPEED * (CROUCH_SPEED_FACTOR if crouch_held else 1.0)
	if sprinting:
		speed = SPRINT_SPEED
		stamina = maxf(stamina - SPRINT_DRAIN * delta, 0.0)
		if stamina <= 0.0:
			exhausted = true
	elif not moving:
		_regen_stamina(delta)
	if exhausted and stamina >= STAMINA_RESUME:
		exhausted = false
	_update_stamina_bar()
	_update_stance_visual(delta)
	shove = shove.move_toward(Vector3.ZERO, SHOVE_DECEL * delta)
	velocity.x = direction.x * speed + shove.x
	velocity.z = direction.z * speed + shove.z
	move_and_slide()
	_bump_avatars(direction * speed)
	_send_state(delta)

func _regen_stamina(delta: float) -> void:
	stamina = minf(stamina + STAMINA_REGEN * delta, STAMINA_MAX)
	if exhausted and stamina >= STAMINA_RESUME:
		exhausted = false
	_update_stamina_bar()

func _update_stamina_bar() -> void:
	if stamina_bar == null:
		return
	stamina_bar.value = stamina
	stamina_bar.modulate = Color(1.0, 0.4, 0.3) if exhausted else Color(0.5, 1.0, 0.6)

# tell the building (and through it the guard and everybody else) when he starts / stops running
func _set_sprinting(s: bool) -> void:
	if s == sprinting:
		return
	sprinting = s
	var b := get_parent()
	if b != null and b.has_method("set_runner_sprinting"):
		b.set_runner_sprinting(s)

func _send_state(delta: float) -> void:
	if Net.is_online() and not lobby_mode:
		send_timer += delta
		if send_timer >= SEND_INTERVAL:
			send_timer = 0.0
			Net.send_runner_state(global_position, rotation.y, head.rotation.x, flashlight.visible)
