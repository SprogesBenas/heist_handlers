extends CharacterBody3D

const SPEED := 4.0              # walking speed (the guard's speed is based on this, see guard.gd)
const SPRINT_SPEED := 6.5       # hold Shift while moving
const STAMINA_MAX := 100.0
const SPRINT_DRAIN := 20.0      # stamina per second while sprinting (full bar = 5 s)
const STAMINA_REGEN := 20.0     # per second, only while standing still or hiding in a box
const STAMINA_RESUME := 25.0    # after running out you can't sprint again until you have this much
# crouching and rolling
const CROUCH_SPEED_FACTOR := 0.5   # crouching halves the walking speed, and you can't sprint while crouched
const CROUCH_HEAD := 1.0           # eye height while crouched
const ROLL_DISTANCE := 5.0         # metres a roll carries him
const ROLL_SPEED := 5.0            # m/s during the roll: slower than sprinting (6.5), so a 5 m roll takes a full second. (character_rig.gd ROLL_TIME must equal ROLL_DISTANCE / ROLL_SPEED)
const ROLL_DRAIN_PER_METER := SPRINT_DRAIN / SPRINT_SPEED   # stamina per metre is the same as sprinting, so a 5 m roll costs what 5 m of sprinting costs
const STUMBLE_TIME := 2.0          # seconds on the floor after hitting a wall during a roll
const STUMBLE_HEAD := 0.45         # eye height while lying on the floor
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
const SEND_INTERVAL := 1.0 / 30.0

# true = this is just a "ghost" of the Runner shown to Handlers
var is_remote := false
var lobby_mode := false   # true in the waiting room: moves like the Runner, but nothing is sent to the Net's runner_state (waiting_room.gd syncs it)
var input_locked := false

@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera3D
@onready var flashlight: SpotLight3D = $Head/Camera3D/Flashlight

var interact_ray := RayCast3D.new()
var send_timer := 0.0

# hiding in a box (see hiding_box.gd)
const HidingBoxScript := preload("res://scripts/hiding_box.gd")
const HEAD_HEIGHT := 1.6
var body_mesh: Node3D          # the character (CharacterRig) or, if the model is missing, a plain capsule
var rig = null
var hiding_box: Node = null
var stamina := STAMINA_MAX
var exhausted := false
var stance := Stance.STAND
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
	# the character model (assets/character_teen.glb); if it is missing a plain capsule is used
	var r := CharacterRig.new()
	add_child(r)
	if r.build():
		rig = r
		body_mesh = r
		if not is_remote:
			r.set_process(false)   # the Runner never sees his own body, only the Handlers' copy of him walks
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
	hint_label.text = "Hiding  -  press E to come out"
	hint_label.add_theme_font_size_override("font_size", 26)
	hint_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	hint_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	hint_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	hint_label.offset_top = -80.0
	hint_label.visible = false
	hint_layer.add_child(hint_label)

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

const CAM_LEAN_SCALE := 0.4        # how much of the character's head movement the camera copies (all of it would put the camera through the wall in front of him)
var eye_base := Vector3.ZERO      # where the camera sits in the head when he looks straight ahead (the waiting room lowers it a bit)
var _lean_k := 1.0

# Where the eye ends up when he looks up or down. The character's torso leans and his head tilts about its base (see character_rig.gd);
# this is the same movement for the eye, shrunk by CAM_LEAN_SCALE. Looking down: forward and down. Looking up: back and a little down.
func _eye_lean_offset(pitch: float) -> Vector3:
	var down := -pitch
	var lean := clampf(down * 0.5, -0.3, 0.55)
	var tilt := lean + clampf(down - lean, -0.9, 0.9)
	var fwd := 0.55 * sin(lean) + 0.85 * sin(tilt)
	var dy := 0.55 * (cos(lean) - 1.0) + 0.85 * (cos(tilt) - 1.0)
	return Vector3(0.0, dy * CAM_LEAN_SCALE, -clampf(fwd * CAM_LEAN_SCALE, -0.45, 0.38))   # (forward is -Z)

func _process(delta: float) -> void:
	# the character leans and tilts his head with where he looks (for the Handlers' copy, building.gd sets the head's pitch)
	if rig != null:
		rig.look_pitch = head.rotation.x
	# ...and the camera moves with his head (not while rolling, lying down or hiding: those have their own camera movement)
	_lean_k = move_toward(_lean_k, 1.0 if (stance < Stance.ROLL and hiding_box == null) else 0.0, delta * 6.0)
	var pitch := head.rotation.x
	var off := Basis(Vector3.RIGHT, -pitch) * (_eye_lean_offset(pitch) * _lean_k)   # (the camera is a child of the tilted head)
	camera.position = eye_base + off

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
		if stance == Stance.STUMBLE and event.physical_keycode != KEY_ESCAPE:
			return   # nothing but Esc works while he's down
		if event.physical_keycode == KEY_F:
			flashlight.visible = not flashlight.visible
		elif event.physical_keycode == KEY_E:
			if hiding_box != null:
				_exit_hiding()
			else:
				_try_interact()
		elif event.physical_keycode == KEY_C or event.physical_keycode == KEY_CTRL:
			_try_roll()   # crouch while sprinting = roll
		elif event.physical_keycode == KEY_ESCAPE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseButton and event.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _try_interact() -> void:
	# the boxes are low, so the eye-level ray can pass over them: check for a box in front of him first
	var box := _box_in_front()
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

# crouch while sprinting: roll forward. Needs the stamina for the whole roll, otherwise nothing happens (he just crouches)
func _try_roll() -> void:
	if input_locked or hiding_box != null or stance != Stance.STAND or not sprinting or exhausted or move_dir == Vector3.ZERO:
		return
	if stamina < ROLL_DISTANCE * ROLL_DRAIN_PER_METER:
		return
	roll_dir = move_dir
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
	_set_stance(Stance.STUMBLE)
	# the eye drops to the floor and bounces there; looking is locked, so the camera just tips towards the ground
	if _fall_tween != null:
		_fall_tween.kill()
	_fall_tween = create_tween().set_parallel(true)
	_fall_tween.tween_property(head, "position:y", STUMBLE_HEAD, 0.5).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	_fall_tween.tween_property(camera, "rotation:x", -0.5, 0.4)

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
		# on the floor: thrown back a little (fading out), no stamina comes back and he can't look around
		knock = knock.move_toward(Vector3.ZERO, STUMBLE_BOUNCE * 5.0 * delta)
		shove = shove.move_toward(Vector3.ZERO, SHOVE_DECEL * delta)
		velocity.x = knock.x + shove.x   # (people can still push him around while he's down)
		velocity.z = knock.z + shove.z
		move_and_slide()
		_bump_avatars(knock)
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
		if Input.is_physical_key_pressed(KEY_W): input_dir.y -= 1
		if Input.is_physical_key_pressed(KEY_S): input_dir.y += 1
		if Input.is_physical_key_pressed(KEY_A): input_dir.x -= 1
		if Input.is_physical_key_pressed(KEY_D): input_dir.x += 1

	var direction := (transform.basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()
	var moving := input_dir != Vector2.ZERO
	if moving:
		move_dir = direction
	var crouch_held := not input_locked and (Input.is_physical_key_pressed(KEY_C) or Input.is_physical_key_pressed(KEY_CTRL))
	_set_stance(Stance.CROUCH if crouch_held else Stance.STAND)
	var want_sprint := moving and not exhausted and stamina > 0.0 and not crouch_held and Input.is_physical_key_pressed(KEY_SHIFT)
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
