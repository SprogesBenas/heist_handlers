extends Node3D
# The waiting room's box of bought things. Click it: they burst out around it. Take up to three (they go into the heist),
# try them as often as you like, put them back. The host's session holds what is where (session.gd "stash" / "hands").

const SessionScript := preload("res://scripts/session.gd")
const Items := preload("res://scripts/items.gd")
const HeldScript := preload("res://scripts/held.gd")
const CarryScript := preload("res://scripts/carry.gd")
const InventoryHud := preload("res://scripts/inventory_hud.gd")
const Outline := preload("res://scripts/outline.gd")

const BOX_AT := Vector3(-5.3, 0.0, 4.3)    # where the box stands (front left corner)
const REACH := 2.8

var room: Node3D
var opened := false
var box := StaticBody3D.new()
var label := Label3D.new()
var lying := {}            # "item#n" -> node on the floor
var hud: Control
var carry: Node3D          # only used to make my floating hand
var my_held: Node3D
var their := {}            # peer id -> {"item", "node"}
var _sent := ""
var _outlined: Variant
var _t := 0.0
var _said := ""
var _said_t := 0.0

func setup(r: Node3D) -> void:
	room = r
	process_priority = 10
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.72, 0.5, 0.26)
	for part in [[Vector3(0, 0.25, 0), Vector3(0.8, 0.5, 0.6), mat.albedo_color], [Vector3(0, 0.52, 0), Vector3(0.86, 0.06, 0.66), Color(0.55, 0.36, 0.18)], [Vector3(0, 0.3, 0), Vector3(0.82, 0.08, 0.62), Color(1.0, 0.55, 0.15)]]:
		var m := MeshInstance3D.new()
		var b := BoxMesh.new()
		b.size = part[1]
		m.mesh = b
		var pm := StandardMaterial3D.new()
		pm.albedo_color = part[2]
		m.material_override = pm
		m.position = part[0]
		box.add_child(m)
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.86, 0.56, 0.66)
	cs.shape = shape
	cs.position.y = 0.28
	box.add_child(cs)
	box.position = BOX_AT
	box.set_meta("usable", true)
	add_child(box)
	label.font_size = 48
	label.pixel_size = 0.003
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position = BOX_AT + Vector3(0, 0.95, 0)
	add_child(label)
	carry = CarryScript.new()
	add_child(carry)
	my_held = HeldScript.new()
	add_child(my_held)
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = InventoryHud.new()
	layer.add_child(hud)
	Net.session_changed.connect(_rebuild)
	Net.desk_data.connect(_on_data)
	_rebuild()

func _my_hands() -> Array:
	return SessionScript.hands(Net.session, multiplayer.get_unique_id())

# the box is there while the team owns something
func _owned() -> int:
	var n := SessionScript.stash(Net.session).size()
	for h in (Net.session.get("hands", {}) as Dictionary).values():
		n += 3 - (h as Array).count("")
	return n

# each kind has its own direction from the box, so nothing jumps around when one is taken
func _spot(kind: int, n: int) -> Vector3:
	var a := kind * TAU / Items.LIST.size() + (n / 4) * 0.25
	var d := 0.75 + (n % 4) * 0.27
	return BOX_AT + Vector3(cos(a) * d, 0.14, sin(a) * d)

func _rebuild(burst := false) -> void:
	var there := _owned() > 0
	box.visible = there and not opened   # (once opened it is gone)
	label.visible = box.visible
	box.collision_layer = 1 if box.visible else 0
	if not there:
		opened = false
	label.text = "YOUR STUFF (%d)" % SessionScript.stash(Net.session).size()
	var want := {}
	if opened:
		for k in Items.LIST.size():
			var id: String = Items.LIST[k]["id"]
			for n in SessionScript.stash(Net.session).count(id):
				want["%s#%d" % [id, n]] = [id, _spot(k, n)]
	for key in lying.keys():
		if not want.has(key):
			lying[key].queue_free()
			lying.erase(key)
	for key in want:
		if lying.has(key):
			continue
		var body := StaticBody3D.new()
		body.collision_layer = CarryScript.ITEM_LAYER   # (can be aimed at, does not block walking)
		body.collision_mask = 0
		body.set_meta("item", want[key][0])
		body.add_child(Items.visual(want[key][0]))
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = Vector3(0.28, 0.28, 0.28)
		cs.shape = shape
		body.add_child(cs)
		add_child(body)
		lying[key] = body
		var end: Vector3 = want[key][1]
		if burst:   # a soft pop: a low arc out of the box
			body.position = BOX_AT + Vector3(0, 0.55, 0)
			var from := body.position
			var arc := func(t: float):
				if is_instance_valid(body):
					body.position = from.lerp(end, t) + Vector3(0, sin(t * PI) * 0.6, 0)
			create_tween().tween_method(arc, 0.0, 1.0, randf_range(0.35, 0.6))
		else:
			body.position = end

func _open() -> void:
	if opened:
		return
	opened = true
	_rebuild(true)
	_poof()

# the box vanishes: a cloud that swells and fades, confetti, a word and a soft "pff"
func _poof() -> void:
	var at := BOX_AT + Vector3(0, 0.35, 0)
	var ball := SphereMesh.new()
	ball.radius = 0.2
	ball.height = 0.4
	for i in 14:
		var puff := _bit(ball, at, Color(0.95, 0.95, 0.98, 0.9))
		var away := Vector3(randf_range(-1, 1), randf_range(-0.3, 1), randf_range(-1, 1)).normalized() * randf_range(0.35, 0.75)
		var t := create_tween().set_parallel()
		t.tween_property(puff, "position", at + away, 0.7).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
		t.tween_property(puff, "scale", Vector3.ONE * randf_range(1.3, 2.2), 0.7)
		t.tween_property(puff.material_override, "albedo_color:a", 0.0, 0.7)
		t.chain().tween_callback(puff.queue_free)
	var flake := BoxMesh.new()
	flake.size = Vector3(0.07, 0.012, 0.045)
	for i in 45:
		var bit := _bit(flake, at, Color.from_hsv(randf(), 0.75, 1.0))
		var out := Vector3(randf_range(-1.1, 1.1), 0, randf_range(-1.1, 1.1))
		var high := randf_range(0.7, 1.7)
		var fly := func(k: float):
			if is_instance_valid(bit):
				bit.position = at + out * k + Vector3(0, high * 4.0 * k * (1.0 - k) - 0.34 * k, 0)
				bit.rotation = Vector3(k * 11.0, k * 7.0, k * 5.0) if k < 1.0 else Vector3.ZERO
		var t := create_tween()
		t.tween_method(fly, 0.0, 1.0, randf_range(0.8, 1.4))
		t.tween_interval(1.5)
		t.tween_callback(bit.queue_free)
	var word := Label3D.new()
	word.text = "POOF!"
	word.font_size = 120
	word.pixel_size = 0.004
	word.outline_size = 24
	word.modulate = Color(1.0, 0.8, 0.2)
	word.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	word.position = at
	add_child(word)
	var t := create_tween()
	t.tween_property(word, "position:y", at.y + 1.1, 0.8).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	t.tween_callback(word.queue_free)
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_8_BITS
	wav.mix_rate = 11025
	var data := PackedByteArray()
	data.resize(3800)
	var low := 0.0
	for i in data.size():   # soft noise that dies away
		low = lerpf(low, randf_range(-1.0, 1.0), 0.25)
		data[i] = int(low * 90.0 * pow(1.0 - float(i) / data.size(), 2.0)) & 255
	wav.data = data
	var sound := AudioStreamPlayer3D.new()
	sound.stream = wav
	sound.position = at
	add_child(sound)
	sound.finished.connect(sound.queue_free)
	sound.play()

func _bit(mesh: Mesh, at: Vector3, color: Color) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if color.a < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.material_override = mat
	m.position = at
	add_child(m)
	return m

func _aim() -> Object:
	var cam: Camera3D = room.me.camera
	var q := PhysicsRayQueryParameters3D.create(cam.global_position, cam.global_position - cam.global_transform.basis.z * REACH, 1 | CarryScript.ITEM_LAYER)
	q.exclude = [room.me.get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(q).get("collider")

func _say(text: String) -> void:
	_said = text
	_said_t = 2.5

# left click; true = it was about the box or the things
func click() -> bool:
	var thing := _aim()
	if thing == box and box.visible:
		if not opened:
			_open()
			Net.send_desk_data("box_open", true)
		return true
	if thing != null and thing.has_meta("item"):
		if not _my_hands().has(""):
			_say("Your three slots are full")
		else:
			Net.session_take(thing.get_meta("item"))
		return true
	var at: Vector3 = room.me.global_position
	if hud.selected >= 0 and at.distance_to(room.START_POS) > 2.5 and at.distance_to(room.ROLES_POS) > 2.5:   # (the buttons still work)
		_try_out(_my_hands()[hud.selected])
		return true
	return false

# right click: what is selected goes back into the box
func put_back() -> bool:
	if hud.selected < 0:
		return false
	opened = true
	Net.session_give(hud.selected)
	hud.selected = -1
	return true

# testing is free: nothing is used up here
func _try_out(id: String) -> void:
	var me = room.me
	var ahead: Vector3 = me.global_position - me.global_transform.basis.z * 1.2
	match id:
		"energy":
			me.boost_left = Items.ENERGY_TIME
		"smoke":
			Items.puff(self, me.global_position, Color(0.7, 0.72, 0.75, 0.55), 0.7, 9, Items.SMOKE_TIME)
		"chicken":
			Items.puff(self, ahead, Color(1.0, 0.85, 0.15), 0.14, 1, Items.CHICKEN_DELAY)
		"dart":
			var dart := Items.visual("dart")
			add_child(dart)
			var cam: Camera3D = me.camera
			dart.global_transform = Transform3D(cam.global_basis, cam.global_position - cam.global_basis.z * 0.6)
			var t := create_tween()
			t.tween_property(dart, "position", dart.position - cam.global_basis.z * 9.0, 0.45)
			t.tween_callback(dart.queue_free)
	_say("%s: %s" % [Items.get_item(id)["name"], Items.get_item(id)["info"]])

func _unhandled_key_input(event: InputEvent) -> void:
	if not event.pressed or event.echo or Net.menu_open or room.me.input_locked:
		return
	for i in Items.BAG_SIZE:
		if Keys.pressed(event, "item%d" % (i + 1)) and _my_hands()[i] != "":
			hud.selected = -1 if hud.selected == i else i
			get_viewport().set_input_as_handled()

func _on_data(kind: String, data: Variant) -> void:
	if kind == "box_open":
		_open()
	elif kind == "held" and data is Array and data.size() == 2:
		if not their.has(int(data[0])):
			their[int(data[0])] = {"item": "", "node": HeldScript.new()}
			add_child(their[int(data[0])]["node"])
		their[int(data[0])]["item"] = str(data[1])

func _process(delta: float) -> void:
	if room == null or room.me == null:
		return
	var aimed := _aim()
	_outlined = Outline.move(_outlined, aimed if aimed != null and aimed.has_meta("item") else null)
	var mine := _my_hands()
	if hud.selected >= 0 and mine[hud.selected] == "":
		hud.selected = -1
	hud.bag = mine
	hud.visible = _owned() > 0
	_said_t -= delta
	var item: String = mine[hud.selected] if hud.selected >= 0 else ""
	hud.status = _said if _said_t > 0.0 else ("" if item == "" else "Click: try it   |   Right click: put it back")
	my_held.show_mine(item, room.me.camera, carry)
	_t += delta
	if item != _sent or _t > 1.0:
		_t = 0.0
		_sent = item
		Net.send_desk_data("held", [multiplayer.get_unique_id(), item])
	_show_theirs.call_deferred()

func _show_theirs() -> void:
	for id in their:
		if room.remote.has(id):
			their[id]["node"].show_theirs(their[id]["item"], room.remote[id]["rig"])
		else:
			their[id]["node"].show_theirs("", null)
