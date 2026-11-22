extends CharacterBody3D

const SPEED := 4.0              # walking speed (the guard's speed is based on this, see guard.gd)
const SPRINT_SPEED := 6.5       # hold Shift while moving
const STAMINA_MAX := 100.0
const SPRINT_DRAIN := 20.0      # stamina per second while sprinting (full bar = 5 s)
const STAMINA_REGEN := 20.0     # per second, only while standing still or hiding in a box
const STAMINA_RESUME := 25.0    # after running out you can't sprint again until you have this much
const MOUSE_SENS := 0.0025
const SEND_INTERVAL := 1.0 / 30.0

# true = this is just a "ghost" of the Runner shown to Handlers
var is_remote := false
var input_locked := false

@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera3D
@onready var flashlight: SpotLight3D = $Head/Camera3D/Flashlight

var interact_ray := RayCast3D.new()
var send_timer := 0.0

# hiding in a box (see hiding_box.gd)
const HidingBoxScript := preload("res://scripts/hiding_box.gd")
const HEAD_HEIGHT := 1.6
var body_mesh: MeshInstance3D
var hiding_box: Node = null
var stamina := STAMINA_MAX
var exhausted := false
var sprinting := false
var stamina_bar: ProgressBar
var hint_label: Label
var _saved_layer := 0
var _saved_mask := 0

func _ready() -> void:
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

func _unhandled_input(event: InputEvent) -> void:
	if input_locked:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		rotate_y(-event.relative.x * MOUSE_SENS)
		head.rotate_x(-event.relative.y * MOUSE_SENS)
		head.rotation.x = clampf(head.rotation.x, deg_to_rad(-85), deg_to_rad(85))
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_F:
			flashlight.visible = not flashlight.visible
		elif event.physical_keycode == KEY_E:
			if hiding_box != null:
				_exit_hiding()
			else:
				_try_interact()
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
	body_mesh.visible = not h
	head.position.y = HidingBoxScript.PEEK_HEIGHT if h else HEAD_HEIGHT   # the Handlers' feed camera sits low in the box too

func _physics_process(delta: float) -> void:
	if hiding_box != null:
		velocity = Vector3.ZERO   # stay put inside the box, but keep sending the state
		_set_sprinting(false)
		_regen_stamina(delta)
		_send_state(delta)
		return
	if not is_on_floor():
		velocity += get_gravity() * delta

	var input_dir := Vector2.ZERO
	if not input_locked:
		if Input.is_physical_key_pressed(KEY_W): input_dir.y -= 1
		if Input.is_physical_key_pressed(KEY_S): input_dir.y += 1
		if Input.is_physical_key_pressed(KEY_A): input_dir.x -= 1
		if Input.is_physical_key_pressed(KEY_D): input_dir.x += 1

	var direction := (transform.basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()
	var moving := input_dir != Vector2.ZERO
	var want_sprint := moving and not exhausted and stamina > 0.0 and Input.is_physical_key_pressed(KEY_SHIFT)
	_set_sprinting(want_sprint)
	var speed := SPEED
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
	velocity.x = direction.x * speed
	velocity.z = direction.z * speed
	move_and_slide()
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
	if Net.is_online():
		send_timer += delta
		if send_timer >= SEND_INTERVAL:
			send_timer = 0.0
			Net.send_runner_state(global_position, rotation.y, head.rotation.x, flashlight.visible)
