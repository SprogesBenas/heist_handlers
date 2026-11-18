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
var is_pip := false
var _timer := 0.0
var _main_vp: Viewport

# pip = true: a small picture-in-picture (used on the Eyes screen)
func setup(source: Camera3D, pip := false) -> void:
	source_cam = source
	is_pip = pip
	layer = 1 if pip else 0
	_main_vp = get_viewport()
	_main_vp.disable_3d = true   # the big window only shows the grainy feed
	cam.fov = source.fov
	cam.cull_mask = 3            # hide the Runner's own body from his feed
	sub.add_child(cam)
	add_child(sub)
	cam.current = true
	if pip:
		rect.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		rect.offset_left = -430.0
		rect.offset_right = -10.0
		rect.offset_top = 60.0
		rect.offset_bottom = 296.0
		var tag := Label.new()
		tag.text = "RUNNER CAM"
		tag.add_theme_font_size_override("font_size", 18)
		tag.position = Vector2(6, 2)
		rect.add_child(tag)
	else:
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

# debug: keys 1-4 change the quality level (not on the Eyes screen, where 1-4 select cameras)
func _unhandled_input(event: InputEvent) -> void:
	if is_pip:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_1: set_quality(0)
			KEY_2: set_quality(1)
			KEY_3: set_quality(2)
			KEY_4: set_quality(3)

func _exit_tree() -> void:
	if is_instance_valid(_main_vp):
		_main_vp.disable_3d = false
