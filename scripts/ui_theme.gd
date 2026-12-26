extends RefCounted
# The bright look of the menus (main menu, Esc menu, the wardrobe and the buttons of the waiting room): a warm sunny orange with white-ish cream
# panels and dark brown text (no black). Use:  const UITheme := preload("res://scripts/ui_theme.gd")   control.theme = UITheme.make()
# All the colours are here: change them once and every menu follows.

const SUN := Color(1.0, 0.70, 0.22)           # background (top)
const SUN_DEEP := Color(1.0, 0.50, 0.18)      # background (bottom)
const CREAM := Color(1.0, 0.98, 0.92)         # panels
const SKY := Color(0.72, 0.87, 1.0)           # the box the character stands in
const INK := Color(0.24, 0.13, 0.05)          # text (dark brown instead of black)
const INK_DIM := Color(0.24, 0.13, 0.05, 0.65)
const ORANGE := Color(1.0, 0.55, 0.10)        # main buttons, selected tabs, sliders
const ORANGE_DARK := Color(0.88, 0.38, 0.0)   # headings, pressed
const BUTTER := Color(1.0, 0.90, 0.66)        # normal buttons
const BUTTER_HOVER := Color(1.0, 0.82, 0.50)
const BUTTER_DOWN := Color(0.97, 0.72, 0.38)
const FIELD := Color(1.0, 1.0, 1.0)           # text fields

static func box(color: Color, radius := 10, pad := 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(radius)
	if pad > 0:
		sb.set_content_margin_all(pad)
	return sb

static func make() -> Theme:
	var t := Theme.new()
	t.default_font_size = 20
	t.set_color("font_color", "Label", INK)
	# buttons (also OptionButton, CheckBox...)
	for state in ["normal", "hover", "pressed", "disabled"]:
		var col := BUTTER
		var pc := ORANGE
		match state:
			"hover": col = BUTTER_HOVER; pc = Color(1.0, 0.68, 0.28)
			"pressed": col = BUTTER_DOWN; pc = ORANGE_DARK
			"disabled": col = Color(0.93, 0.89, 0.8); pc = Color(0.88, 0.75, 0.6)
		var sb := box(col, 10, 8)
		sb.set_border_width_all(2)
		sb.border_color = Color(ORANGE_DARK, 0.35)
		t.set_stylebox(state, "Button", sb)
		t.set_stylebox(state, "OptionButton", sb)
		t.set_stylebox(state, "PrimaryButton", box(pc, 10, 8))
	var focus := box(Color(0, 0, 0, 0), 10, 8)
	focus.set_border_width_all(3)
	focus.border_color = ORANGE_DARK
	t.set_stylebox("focus", "Button", focus)
	t.set_stylebox("focus", "OptionButton", focus)
	t.set_stylebox("focus", "PrimaryButton", focus)
	t.set_type_variation("PrimaryButton", "Button")
	for type in ["Button", "OptionButton", "CheckBox", "PrimaryButton", "ColorPickerButton"]:
		t.set_color("font_color", type, INK)
		t.set_color("font_hover_color", type, INK)
		t.set_color("font_pressed_color", type, INK)
		t.set_color("font_focus_color", type, INK)
		t.set_color("font_hover_pressed_color", type, INK)
		t.set_color("font_disabled_color", type, Color(INK, 0.4))
	t.set_font_size("font_size", "PrimaryButton", 24)
	# text fields
	var le := box(FIELD, 10, 10)
	le.set_border_width_all(2)
	le.border_color = Color(ORANGE_DARK, 0.45)
	var le_focus := le.duplicate()
	le_focus.border_color = ORANGE
	le_focus.set_border_width_all(3)
	t.set_stylebox("normal", "LineEdit", le)
	t.set_stylebox("focus", "LineEdit", le_focus)
	t.set_stylebox("read_only", "LineEdit", le)
	t.set_color("font_color", "LineEdit", INK)
	t.set_color("font_placeholder_color", "LineEdit", Color(INK, 0.4))
	t.set_color("font_uneditable_color", "LineEdit", Color(INK, 0.5))
	t.set_color("caret_color", "LineEdit", ORANGE_DARK)
	# panels, tabs
	var panel := box(CREAM, 16, 0)
	panel.set_border_width_all(3)
	panel.border_color = ORANGE
	t.set_stylebox("panel", "PanelContainer", panel)
	t.set_stylebox("panel", "TabContainer", box(Color(1.0, 0.95, 0.82), 10, 12))
	t.set_stylebox("tab_selected", "TabContainer", box(ORANGE, 8, 8))
	t.set_stylebox("tab_unselected", "TabContainer", box(BUTTER, 8, 8))
	t.set_stylebox("tab_hovered", "TabContainer", box(BUTTER_HOVER, 8, 8))
	t.set_color("font_selected_color", "TabContainer", INK)
	t.set_color("font_unselected_color", "TabContainer", INK)
	t.set_color("font_hovered_color", "TabContainer", INK)
	# sliders and bars
	var groove := box(Color(0.93, 0.82, 0.62), 5, 0)
	groove.content_margin_top = 5
	groove.content_margin_bottom = 5
	var fill := box(ORANGE, 5, 0)
	fill.content_margin_top = 5
	fill.content_margin_bottom = 5
	var fill_hi := box(ORANGE_DARK, 5, 0)
	fill_hi.content_margin_top = 5
	fill_hi.content_margin_bottom = 5
	t.set_stylebox("slider", "HSlider", groove)
	t.set_stylebox("grabber_area", "HSlider", fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", fill_hi)
	t.set_icon("grabber", "HSlider", _dot(ORANGE))
	t.set_icon("grabber_highlight", "HSlider", _dot(ORANGE_DARK))
	t.set_icon("grabber_disabled", "HSlider", _dot(Color(0.8, 0.7, 0.55)))
	# check boxes sit directly on the panel (no button box around them)
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		var flat := StyleBoxEmpty.new()
		flat.set_content_margin_all(4)
		t.set_stylebox(state, "CheckBox", flat)
	t.set_stylebox("background", "ProgressBar", box(Color(0.93, 0.82, 0.62), 6, 0))
	t.set_stylebox("fill", "ProgressBar", box(ORANGE, 6, 0))
	t.set_color("font_color", "ProgressBar", INK)
	# the drop-down lists of the option buttons
	var pop := box(CREAM, 8, 6)
	pop.set_border_width_all(2)
	pop.border_color = ORANGE
	t.set_stylebox("panel", "PopupMenu", pop)
	t.set_stylebox("hover", "PopupMenu", box(BUTTER_HOVER, 6, 0))
	t.set_color("font_color", "PopupMenu", INK)
	t.set_color("font_hover_color", "PopupMenu", INK)
	t.set_color("font_accelerator_color", "PopupMenu", INK_DIM)
	return t

# a round slider knob (a drawn picture, so the menus need no files)
static func _dot(color: Color) -> ImageTexture:
	var size := 26
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var c := Vector2(size, size) * 0.5
	for x in size:
		for y in size:
			var d := Vector2(x + 0.5, y + 0.5).distance_to(c)
			if d <= 12.0:
				img.set_pixel(x, y, INK if d > 9.5 else color)
	return ImageTexture.create_from_image(img)
