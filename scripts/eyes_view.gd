extends CanvasLayer

const CamSystem := preload("res://scripts/cam_system.gd")
const TILE_SIZE := Vector2i(320, 180)
const TILE_FPS := 6.0

var cs: Node
var tiles: Array = []
var recorded: Array = []   # the pre-heist recording of each camera
var frozen: Array = []     # the frame captured when a camera was frozen
var selected := 0
var ir_cam := -1      # the one camera that is in infrared (shows lasers and tripwires), or -1
var aim_timer := 0.0
const AIM_REPEAT := 0.15   # while an arrow key is held, one step this often
var hint := Label.new()
var _main_vp: Viewport

func setup(cam_system: Node) -> void:
	cs = cam_system
	layer = 0
	_main_vp = get_viewport()
	_main_vp.disable_3d = true

	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.04, 0.03)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var n: int = cs.mounts.size()
	var grid := GridContainer.new()
	grid.columns = 2 if n <= 4 else 3
	grid.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	grid.offset_bottom = -40.0
	grid.offset_right = -440.0
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	add_child(grid)

	var shader: Shader = preload("res://shaders/feed.gdshader")
	for i in n:
		var sub := SubViewport.new()
		sub.size = TILE_SIZE
		sub.render_target_update_mode = SubViewport.UPDATE_DISABLED
		add_child(sub)
		var cam := Camera3D.new()
		cam.keep_aspect = Camera3D.KEEP_WIDTH
		cam.fov = 80.0
		cam.cull_mask = 5   # layers 1 and 3: the world and the Runner, not the camera hardware
		sub.add_child(cam)
		cam.global_transform = cs.mounts[i].global_transform
		cam.current = true

		var rect := TextureRect.new()
		rect.texture = sub.get_texture()
		rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		rect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rect.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var mat := ShaderMaterial.new()
		mat.shader = shader
		mat.set_shader_parameter("grain", 0.25)
		rect.material = mat
		rect.mouse_filter = Control.MOUSE_FILTER_STOP   # click a camera to select it
		rect.gui_input.connect(_on_tile_input.bind(i))
		grid.add_child(rect)

		var label := Label.new()
		label.text = "CAM %d" % (i + 1)
		label.add_theme_font_size_override("font_size", 26)
		label.position = Vector2(8, 4)
		rect.add_child(label)
		var status := Label.new()
		status.add_theme_font_size_override("font_size", 18)
		status.modulate = Color(1, 1, 1, 0.7)
		rect.add_child(status)
		var bar := ColorRect.new()
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE   # so a click on the bar still selects the camera
		rect.add_child(bar)
		var frame := ReferenceRect.new()                 # yellow border around the selected camera
		frame.editor_only = false
		frame.border_color = Color(1, 1, 0.3)
		frame.border_width = 4.0
		frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
		frame.visible = false
		rect.add_child(frame)
		var flash := ColorRect.new()
		flash.color = Color(1, 0, 0, 0.4)
		flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
		flash.visible = false
		rect.add_child(flash)
		var flash_label := Label.new()
		flash_label.text = "SPOTTED!"
		flash_label.add_theme_font_size_override("font_size", 40)
		flash_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		flash_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		flash_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		flash.add_child(flash_label)

		recorded.append(null)
		frozen.append(null)
		var aim_label := Label.new()
		aim_label.add_theme_font_size_override("font_size", 18)
		aim_label.modulate = Color(1, 1, 1, 0.7)
		rect.add_child(aim_label)
		tiles.append({"sub": sub, "cam": cam, "aim": aim_label, "frame": frame, "rect": rect, "mat": mat, "label": label, "status": status,
				"bar": bar, "flash": flash, "timer": float(i) / n / TILE_FPS})

	Keys.live(hint, func():
		var pick := Keys.group(range(1, n + 1).map(func(i): return "cam%d" % i), "1-%d" % n)
		return "click or %s: select camera     %s: aim     %s: freeze     %s: swap to recorded feed     %s: infrared scan (lasers, tripwires)" % [pick, Keys.group(["aim_left", "aim_right", "aim_up", "aim_down"], "arrows"), Keys.label("freeze"), Keys.label("swap"), Keys.label("infrared")])
	hint.add_theme_font_size_override("font_size", 22)
	hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	hint.offset_top = -36.0
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(hint)

	cs.mode_changed.connect(_on_mode_changed)
	_capture_recordings()

# "the camera guy recorded every camera before the heist": one snapshot per camera
# with the guard and the Runner hidden
func _capture_recordings() -> void:
	var b: Node = cs.building
	var hidden: Array = []
	for g in b.guards:
		hidden.append(g)
	if b.ghost != null:
		hidden.append(b.ghost)
	for node in hidden:
		node.visible = false
	for t in tiles:
		(t["sub"] as SubViewport).render_target_update_mode = SubViewport.UPDATE_ONCE
	for k in 3:
		await get_tree().process_frame
	if not is_inside_tree():
		return
	for i in tiles.size():
		var img: Image = (tiles[i]["sub"] as SubViewport).get_texture().get_image()
		recorded[i] = ImageTexture.create_from_image(img)
	for node in hidden:
		if is_instance_valid(node):
			node.visible = true

func _on_mode_changed(i: int, m: int) -> void:
	if m == CamSystem.Mode.FROZEN and i < tiles.size():
		var img: Image = (tiles[i]["sub"] as SubViewport).get_texture().get_image()
		frozen[i] = ImageTexture.create_from_image(img)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		for n in 6:
			if Keys.pressed(event, "cam%d" % (n + 1)):
				selected = n
		if Keys.pressed(event, "freeze"):
			cs.request_tool(selected, 1)
		elif Keys.pressed(event, "swap"):
			cs.request_tool(selected, 2)
		elif Keys.pressed(event, "infrared"):
			ir_cam = -1 if ir_cam == selected else selected
		selected = clampi(selected, 0, tiles.size() - 1)

func _process(delta: float) -> void:
	_aim_input(delta)
	for i in tiles.size():
		var t: Dictionary = tiles[i]
		var sub: SubViewport = t["sub"]
		t["timer"] = float(t["timer"]) - delta
		if float(t["timer"]) <= 0.0:
			t["timer"] = float(t["timer"]) + 1.0 / TILE_FPS
			sub.render_target_update_mode = SubViewport.UPDATE_ONCE

		(t["cam"] as Camera3D).global_transform = cs.mounts[i].global_transform   # follows the real aim
		var m: int = cs.mode[i]
		var tex: Texture2D = sub.get_texture()
		var degrade := 0.0
		var text := ""
		if m == CamSystem.Mode.SWAPPED and recorded[i] != null:
			tex = recorded[i]
			degrade = 0.6
			text = "OVERRIDE"
		elif m == CamSystem.Mode.FROZEN and frozen[i] != null:
			tex = frozen[i]
			text = "FROZEN %ds" % ceili(cs.mode_t[i])
		elif m == CamSystem.Mode.RECHARGE:
			text = "recharge %ds" % ceili(cs.mode_t[i])
		elif cs.swap_cd > 0.0:
			text = "swap ready in %ds" % ceili(cs.swap_cd)
		elif cs.mode.has(CamSystem.Mode.SWAPPED):
			text = "swap busy"

		var rect: TextureRect = t["rect"]
		var ir := i == ir_cam and m == CamSystem.Mode.LIVE
		(t["cam"] as Camera3D).cull_mask = 13 if ir else 5   # 13 = also draw layer 4: the lasers
		rect.modulate = Color(0.55, 1.0, 0.65) if ir else Color.WHITE
		if ir and text == "":
			text = "INFRARED"
		rect.texture = tex
		(t["mat"] as ShaderMaterial).set_shader_parameter("degrade", degrade)
		var status: Label = t["status"]
		status.text = text
		status.position = Vector2(rect.size.x - 170.0, rect.size.y - 34.0)
		(t["label"] as Label).add_theme_color_override("font_color", Color(1, 1, 0.3) if i == selected else Color.WHITE)
		(t["frame"] as ReferenceRect).visible = i == selected

		var aim_label: Label = t["aim"]
		var ap: int = cs.aim_pan[i]
		var at: int = cs.aim_tilt[i]
		aim_label.text = "" if ap == 0 and at == 0 else "aim %+d / %+d" % [ap * int(cs.AIM_STEP), at * int(cs.AIM_STEP)]
		aim_label.position = Vector2(rect.size.x - 120.0, 4.0)

		var s: float = cs.suspicion[i]
		var bar: ColorRect = t["bar"]
		bar.size = Vector2(rect.size.x * s, 10.0)
		bar.position = Vector2(0.0, rect.size.y - 10.0)
		bar.color = Color(s, 1.0 - 0.8 * s, 0.2)
		(t["flash"] as ColorRect).visible = cs.flash_t[i] > 0.0

func _on_tile_input(event: InputEvent, index: int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		selected = index

# arrow keys turn the selected camera: left/right = sideways, up/down = tilt
func _aim_input(delta: float) -> void:
	var dp := int(Keys.down("aim_right")) - int(Keys.down("aim_left"))
	var dt := int(Keys.down("aim_up")) - int(Keys.down("aim_down"))
	if dp == 0 and dt == 0:
		aim_timer = 0.0
		return
	aim_timer -= delta
	if aim_timer <= 0.0:
		aim_timer = AIM_REPEAT
		cs.request_aim(selected, dp, dt)

func _exit_tree() -> void:
	if is_instance_valid(_main_vp):
		_main_vp.disable_3d = false
