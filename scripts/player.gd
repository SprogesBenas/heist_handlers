extends CharacterBody3D

const SPEED := 4.0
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
			_try_interact()
		elif event.physical_keycode == KEY_ESCAPE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseButton and event.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _try_interact() -> void:
	interact_ray.force_raycast_update()
	if interact_ray.is_colliding():
		var target := interact_ray.get_collider()
		if target != null and target.has_method("interact"):
			target.interact(global_position)

func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity += get_gravity() * delta

	var input_dir := Vector2.ZERO
	if not input_locked:
		if Input.is_physical_key_pressed(KEY_W): input_dir.y -= 1
		if Input.is_physical_key_pressed(KEY_S): input_dir.y += 1
		if Input.is_physical_key_pressed(KEY_A): input_dir.x -= 1
		if Input.is_physical_key_pressed(KEY_D): input_dir.x += 1

	var direction := (transform.basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()
	velocity.x = direction.x * SPEED
	velocity.z = direction.z * SPEED
	move_and_slide()

	if Net.is_online():
		send_timer += delta
		if send_timer >= SEND_INTERVAL:
			send_timer = 0.0
			Net.send_runner_state(global_position, rotation.y, head.rotation.x, flashlight.visible)
