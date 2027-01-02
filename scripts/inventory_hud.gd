extends Control
# The Runner's three item slots at the bottom of the screen.

const Items := preload("res://scripts/items.gd")
const KeyPrompts := preload("res://scripts/key_prompts.gd")
const SLOT := Vector2(110, 92)

var bag: Array = ["", "", ""]
var selected := -1
var status := ""          # line above the slots (what is in the hand / what is working)

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	var w := SLOT.x * 3 + 16.0
	offset_left = -w / 2.0
	offset_right = w / 2.0
	offset_top = -SLOT.y - 56.0
	offset_bottom = -56.0

func _process(_delta: float) -> void:
	queue_redraw()

func _draw() -> void:
	var font := ThemeDB.fallback_font
	for i in Items.BAG_SIZE:
		var p := Vector2(i * (SLOT.x + 8.0), 0)
		var on := i == selected
		draw_rect(Rect2(p, SLOT), Color(0.28, 0.2, 0.1, 0.9) if on else Color(0.05, 0.05, 0.07, 0.7))
		draw_rect(Rect2(p, SLOT), Color(1, 0.75, 0.2) if on else Color(0.6, 0.6, 0.65, 0.8), false, 4.0 if on else 2.0)
		draw_string(font, p + Vector2(8, 22), Keys.label("item%d" % (i + 1)), HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color.WHITE)
		var id: String = bag[i]
		if id == "":
			draw_string(font, p + Vector2(0, 54), "empty", HORIZONTAL_ALIGNMENT_CENTER, SLOT.x, 15, Color(1, 1, 1, 0.35))
			continue
		Items.draw_icon(self, id, p + Vector2(31, 14))
		draw_string(font, p + Vector2(0, 82), Items.get_item(id)["name"], HORIZONTAL_ALIGNMENT_CENTER, SLOT.x, 13, Color.WHITE)
	if status != "":
		KeyPrompts.draw_line_of(self, status, Vector2((size.x - KeyPrompts.width_of(status)) / 2.0, -40.0))
