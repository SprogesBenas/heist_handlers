extends CanvasLayer

var canvas := Control.new()

func _ready() -> void:
	layer = 10
	canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.draw.connect(_on_draw)
	add_child(canvas)

func _process(_delta: float) -> void:
	canvas.queue_redraw()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed:
		if Keys.pressed(event, "mic_up"):
			Mic.set_threshold(Mic.threshold_db + 2.0)
		elif Keys.pressed(event, "mic_down"):
			Mic.set_threshold(Mic.threshold_db - 2.0)

func _on_draw() -> void:
	var font := ThemeDB.fallback_font
	var x := 20.0
	var w := 300.0
	var y := canvas.size.y - 50.0
	var h := 18.0
	if not Mic.enabled:
		canvas.draw_string(font, Vector2(x, y + 14), "Microphone off (Project Settings > Audio > Driver > Enable Input)", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(1, 0.6, 0.2))
		return
	canvas.draw_rect(Rect2(x, y, w, h), Color(0, 0, 0, 0.6))
	var lvl := clampf(inverse_lerp(-60.0, 0.0, Mic.level_db), 0.0, 1.0)
	var col := Color(1, 0.2, 0.2) if Mic.is_loud else Color(0.3, 0.9, 0.4)
	canvas.draw_rect(Rect2(x, y, w * lvl, h), col)
	var tx := x + w * clampf(inverse_lerp(-60.0, 0.0, Mic.threshold_db), 0.0, 1.0)
	canvas.draw_rect(Rect2(tx - 1, y - 4, 3, h + 8), Color.WHITE)
	var label := "LOUD! Guards would hear you" if Mic.is_loud else "Mic level (%s move the white line)" % Keys.group(["mic_up", "mic_down"], "Up/Down arrows")
	canvas.draw_string(font, Vector2(x, y - 8), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color.WHITE)
