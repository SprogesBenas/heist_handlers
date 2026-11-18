extends CanvasLayer

# quality level 0 (worst) to 3 (best); the bodycam upgrade will raise this
const SIZES := [Vector2i(160, 90), Vector2i(240, 135), Vector2i(320, 180), Vector2i(480, 270)]
const GRAIN := [0.40, 0.28, 0.18, 0.10]
const FPS := [10.0, 12.0, 15.0, 20.0]

var source_cam: Camera3D
var sub := SubViewport.new()
var cam := Camera3D.new()
var rect := TextureRect.new()
var mat := ShaderMaterial.new()
var level := 1
var _timer := 0.0
var _main_vp: Viewport

func setup(source: Camera3D) -> void:
	source_cam = source
	layer = 0
	_main_vp = get_viewport()
	_main_vp.disable_3d = true   # the big window only shows the grainy feed
	cam.fov = source.fov
	cam.cull_mask = 3
	sub.add_child(cam)
	add_child(sub)
	cam.current = true
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_SCALE
	rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mat.shader = preload("res://shaders/feed.gdshader")
	rect.material = mat
	rect.texture = sub.get_texture()
	add_child(rect)
	set_quality(level)

func set_quality(l: int) -> void:
	level = clampi(l, 0, SIZES.size() - 1)
	sub.size = SIZES[level]
	mat.set_shader_parameter("grain", GRAIN[level])

func _process(delta: float) -> void:
	if source_cam == null or not is_instance_valid(source_cam):
		return
	cam.global_transform = source_cam.global_transform
	_timer += delta
	if _timer >= 1.0 / FPS[level]:
		_timer = 0.0
		sub.render_target_update_mode = SubViewport.UPDATE_ONCE

# debug: keys 1-4 change the quality level
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_1: set_quality(0)
			KEY_2: set_quality(1)
			KEY_3: set_quality(2)
			KEY_4: set_quality(3)

func _exit_tree() -> void:
	# important: otherwise the next heist as Runner would render nothing
	if is_instance_valid(_main_vp):
		_main_vp.disable_3d = false
