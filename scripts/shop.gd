extends Node3D
# The shop after a heist: everybody walks around, takes things off the shelves, scans them at the self-service till and puts
# them in the bagging area. An unscanned thing put there is spat out. The HOST presses PAY, and leaves through the door.
# Items are carry.gd things (synced); what is scanned is sent with "shop" desk messages. Prices: session.gd and items.gd.

const SessionScript := preload("res://scripts/session.gd")
const Items := preload("res://scripts/items.gd")
const CarryScript := preload("res://scripts/carry.gd")
const Outline := preload("res://scripts/outline.gd")
const Prox := preload("res://scripts/proximity.gd")
const RigScript := preload("res://scripts/character_rig.gd")
const PlayerScript := preload("res://scripts/player.gd")
const PlayerScene := preload("res://scenes/player.tscn")
const KeyPrompts := preload("res://scripts/key_prompts.gd")
const MAIN_MENU := "res://scenes/main_menu.tscn"

const COPIES := 3                  # how many of each bag item stand on the shelf
const REACH := 2.6
const CATCH := 0.4                  # thrown this close to the tray or the plate, a thing drops onto it
const SPIT_SPEED := 3.8            # how hard the till throws an unscanned thing out
const SPAWN := Vector3(-1.0, 0.0, 1.2)
const SCAN_AT := Vector3(2.0, 0.9, 2.2)
const AREA := AABB(Vector3(2.7, 0.85, 1.85), Vector3(1.4, 0.8, 0.7))   # the bagging area

var me: CharacterBody3D
var carry: Node3D
var others := {}                   # id -> {rig, proxy, label, pos, yaw, look, stance, last}
var goods: Array = []              # carry index -> {"id", "gear": bool, "name", "price"}
var scanned := {}                  # carry index -> true
var _in_area := {}                 # carry index -> true (last frame)
var _spat := {}                    # carry index -> when it was thrown out
var _tags := {}                    # gear id -> price tag Label3D
var _screen := Label3D.new()
var _total := Label3D.new()
var _hud_list := Label.new()
var _hud_total := Label.new()
var _prompt := Label.new()
var _outlined: Variant
var _message := ""
var _message_t := 0.0
var _send_t := 0.0
var _sent_stance := 0

func _ready() -> void:
	_build_room()
	_build_till()
	carry = CarryScript.new()
	add_child(carry)
	carry.setup("shop")
	carry.bodies = _bodies
	_stock_shelves()
	var ids: Array = Net.players.keys()
	ids.sort()
	me = PlayerScene.instantiate()
	me.lobby_mode = true
	me.avatar_bumping = true
	me.position = SPAWN + Vector3((ids.find(multiplayer.get_unique_id()) - (ids.size() - 1) / 2.0) * 0.9, 0, 0)
	add_child(me)
	me.camera.make_current()
	me.click_hook = _click
	me.stamina_bar.visible = false
	for id in ids:
		if id != multiplayer.get_unique_id():
			_add_other(id)
	_build_hud()
	Net.handler_pose.connect(_on_pose)
	Net.desk_data.connect(_on_data)
	Net.session_changed.connect(_refresh)
	Net.server_lost.connect(func(): Net.goto_scene(MAIN_MENU))
	var voice := get_node_or_null("/root/Net/Voice")
	if voice != null:
		voice.placer = _voice_at
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_refresh()

# ---------- building the room ----------
func _mat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	return m

# a flat-coloured box; solid = it can be walked into and things rest on it
func _box(at: Vector3, size: Vector3, color: Color, solid := true, meta := "") -> Node3D:
	var node: Node3D = StaticBody3D.new() if solid else Node3D.new()
	node.position = at
	var mesh := MeshInstance3D.new()
	var shape := BoxMesh.new()
	shape.size = size
	mesh.mesh = shape
	mesh.material_override = _mat(color)
	node.add_child(mesh)
	if solid:
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = size
		cs.shape = box
		node.add_child(cs)
	if meta != "":
		node.set_meta(meta, true)
	add_child(node)
	return node

func _text(at: Vector3, text: String, size: int, yaw := 0.0, color := Color.WHITE) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = size
	l.pixel_size = 0.002
	l.outline_size = 8
	l.modulate = color
	l.position = at
	l.rotation.y = yaw
	add_child(l)
	return l

func _build_room() -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.05, 0.05, 0.08)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(1.0, 0.95, 0.88)
	env.environment.ambient_light_energy = 0.75
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-1.0, 0.5, 0.0)
	sun.light_energy = 0.45
	add_child(sun)
	_box(Vector3(0, -0.1, 0), Vector3(10, 0.2, 8), Color(0.93, 0.89, 0.8))
	_box(Vector3(0, 3.1, 0), Vector3(10, 0.2, 8), Color(0.9, 0.88, 0.84))   # ceiling
	for x in 10:   # checked floor
		for z in 8:
			if (x + z) % 2 == 0:
				_box(Vector3(x - 4.5, 0.002, z - 3.5), Vector3(1, 0.004, 1), Color(0.8, 0.42, 0.2), false)
	for w in [[Vector3(0, 1.5, -4.1), Vector3(10.4, 3, 0.2)], [Vector3(0, 1.5, 4.1), Vector3(10.4, 3, 0.2)], [Vector3(-5.1, 1.5, 0), Vector3(0.2, 3, 8)], [Vector3(5.1, 1.5, 0), Vector3(0.2, 3, 8)]]:
		_box(w[0], w[1], Color(0.98, 0.93, 0.82))
	for i in 20:   # striped awning along the back wall
		_box(Vector3(i * 0.5 - 4.75, 2.55, -3.8), Vector3(0.5, 0.35, 0.4), Color(1.0, 0.48, 0.1) if i % 2 == 0 else Color.WHITE, false)
	_text(Vector3(0, 2.05, -3.97), "THE DODGY CORNER SHOP", 130, 0.0, Color(1.0, 0.6, 0.15))
	var lamp := OmniLight3D.new()
	lamp.position = Vector3(0, 2.7, 0)
	lamp.omni_range = 9.0
	lamp.light_energy = 0.5
	add_child(lamp)
	# the way out
	_box(Vector3(-3.0, 1.1, 3.95), Vector3(1.3, 2.2, 0.12), Color(0.45, 0.26, 0.12), true, "exit")
	_box(Vector3(-2.55, 1.05, 3.87), Vector3(0.08, 0.08, 0.06), Color(1.0, 0.85, 0.2), false)
	_text(Vector3(-3.0, 2.45, 3.85), "EXIT\nback to the waiting room", 56, PI, Color(0.5, 1.0, 0.6))

# a shelf board with side posts; "along" is the direction it runs in
func _shelf(at: Vector3, length: float, along_x: bool) -> void:
	var size := Vector3(length, 0.06, 0.5) if along_x else Vector3(0.5, 0.06, length)
	_box(at, size, Color(0.62, 0.4, 0.2))
	for side in [-1.0, 1.0]:
		var off: Vector3 = (Vector3.RIGHT if along_x else Vector3.BACK) * side * length / 2.0
		_box(Vector3(at.x, at.y / 2.0, at.z) + off, Vector3(0.07, at.y, 0.07), Color(0.35, 0.22, 0.12), false)

func _build_till() -> void:
	_box(Vector3(2.75, 0.43, 2.2), Vector3(3.0, 0.86, 0.9), Color(0.25, 0.45, 0.6))
	_box(Vector3(2.75, 0.875, 2.2), Vector3(3.1, 0.05, 1.0), Color(0.85, 0.86, 0.88))
	# scanner plate
	_box(SCAN_AT + Vector3(0, 0.015, 0), Vector3(0.55, 0.03, 0.55), Color(0.1, 0.1, 0.12), true, "scanner")
	_box(SCAN_AT + Vector3(0, 0.033, 0), Vector3(0.45, 0.006, 0.03), Color(1.0, 0.1, 0.1), false)
	_text(Vector3(SCAN_AT.x, 0.8, 1.69), "SCAN HERE", 56, PI)
	# bagging area: a green tray with a low rim
	var c := AREA.get_center()
	_box(Vector3(c.x, 0.905, c.z), Vector3(AREA.size.x, 0.01, AREA.size.z), Color(0.35, 0.75, 0.45))
	for side in [-1.0, 1.0]:
		_box(Vector3(c.x + side * AREA.size.x / 2.0, 0.96, c.z), Vector3(0.05, 0.12, AREA.size.z), Color(0.2, 0.5, 0.3))
		_box(Vector3(c.x, 0.96, c.z + side * AREA.size.z / 2.0), Vector3(AREA.size.x, 0.12, 0.05), Color(0.2, 0.5, 0.3))
	_text(Vector3(c.x, 0.8, 1.69), "BAGGING AREA\nscanned things only", 48, PI)
	# the screen
	_box(Vector3(2.0, 1.2, 2.78), Vector3(0.1, 0.6, 0.04), Color(0.2, 0.2, 0.22), false)
	_box(Vector3(2.0, 1.95, 2.74), Vector3(1.5, 1.1, 0.06), Color(0.05, 0.07, 0.1))
	_screen = _text(Vector3(2.0, 2.05, 2.70), "", 48, PI)
	_total = _text(Vector3(2.0, 1.55, 2.70), "", 72, PI)
	_box(Vector3(1.4, 0.95, 2.05), Vector3(0.3, 0.1, 0.3), Color(0.15, 0.8, 0.25), true, "pay")
	_text(Vector3(1.4, 1.14, 2.05), "PAY", 64, PI, Color(0.6, 1.0, 0.6))

func _add_goods(id: String, gear: Dictionary, name_: String, price: int, at: Vector3, size: Vector3) -> void:
	carry.add_item("goods", Items.visual(id, gear), size, Transform3D(Basis.IDENTITY, at))
	goods.append({"id": id, "gear": not gear.is_empty(), "name": name_, "price": price})

func _stock_shelves() -> void:
	# back wall: things for the Runner's bag
	_shelf(Vector3(0, 0.95, -3.7), 9.4, true)
	_shelf(Vector3(0, 0.4, -3.7), 9.4, true)
	var place := {"Runner": 0, "Handler": 0}
	for it in Items.LIST:   # upper shelf: the Runner's things, lower shelf: the Handlers'
		var upper: bool = it["who"] == "Runner"
		var n: int = place[it["who"]]
		place[it["who"]] = n + 1
		var x := (n - 2.5) * 1.5 if upper else (n - 1.5) * 1.8
		var y := 1.11 if upper else 0.56
		for k in COPIES:
			_add_goods(it["id"], {}, it["name"], it["price"], Vector3(x + (k - 1) * 0.34, y, -3.7), Vector3(0.2, 0.24, 0.2))
		_text(Vector3(x, y - 0.29, -3.43), "%s  $%d\n%s" % [it["name"], it["price"], it["info"]], 26).width = 650.0
	# side walls: equipment
	for side in [-1.0, 1.0]:
		_shelf(Vector3(side * 4.7, 0.95, -1.0), 3.6, false)
		_shelf(Vector3(side * 4.7, 0.4, -1.0), 3.6, false)
	var places := {"bodycam": Vector2(-1, 1.1), "cables": Vector2(-1, 0.55), "mic": Vector2(1, 1.1), "cooling": Vector2(1, 0.55)}
	for it in SessionScript.ITEMS:
		var p: Vector2 = places[it["cat"]]
		var z := -1.0 + (int(it["tier"]) - 2) * 1.1
		_add_goods(it["id"], it, it["name"], it["price"], Vector3(p.x * 4.7, p.y + 0.03, z), Vector3(0.28, 0.24, 0.2))
		_tags[it["id"]] = _text(Vector3(p.x * 4.43, p.y - 0.18, z), "", 30, -p.x * PI / 2.0)

# ---------- the till ----------
func _area_goods() -> Array:
	var out: Array = []
	for it in carry.items:
		if it.holder == 0 and scanned.has(it.index) and AREA.has_point(it.position):
			out.append(it.index)
	return out

func _scan(i: int) -> void:
	if scanned.has(i):
		return
	scanned[i] = true
	_beep(1200.0)
	_say("Beep! %s - $%d. Now pack it in the green tray." % [goods[i]["name"], goods[i]["price"]])

# {"text": lines like "Smoke Bomb x2  $360", "total": int, "problem": why it can't be bought ("" = fine)}
func _bill() -> Dictionary:
	var count := {}
	var total := 0
	var problem := ""
	var cats := {}
	for i in _area_goods():
		var g: Dictionary = goods[i]
		count[g["id"]] = int(count.get(g["id"], 0)) + 1
		total += int(g["price"])
		if g["gear"]:
			var it := SessionScript.item(g["id"])
			if cats.has(it["cat"]):
				problem = "Only one %s at a time" % SessionScript.CATEGORIES[it["cat"]]["name"].to_lower()
			cats[it["cat"]] = true
			if SessionScript.gear_tier(Net.session, it["cat"]) >= int(it["tier"]):
				problem = "You already have that (or better)"
	var lines: Array = []
	for i in _area_goods():
		var g: Dictionary = goods[i]
		if count.has(g["id"]):
			lines.append("%s x%d   $%d" % [g["name"], count[g["id"]], int(g["price"]) * int(count[g["id"]])])
			count.erase(g["id"])
	return {"text": "\n".join(PackedStringArray(lines)) if not lines.is_empty() else "Nothing scanned yet", "total": total, "problem": problem}

func _update_till() -> void:
	var bill := _bill()
	var money := int(Net.session.get("money", 0))
	var colour := Color(0.3, 1.0, 0.4) if bill["total"] <= money else Color(1.0, 0.25, 0.2)
	var text: String = bill["text"] + ("" if bill["problem"] == "" else "\n" + bill["problem"])
	_screen.text = text
	_total.text = "TOTAL $%d\nyou have $%d" % [bill["total"], money]
	_total.modulate = colour
	_total.font_size = 56
	_hud_list.text = "TILL\n" + text
	_hud_total.text = "TOTAL  $%d    (team money $%d)" % [bill["total"], money]
	_hud_total.add_theme_color_override("font_color", colour)

func _pay() -> void:
	if not multiplayer.is_server():
		_say("Only the host can pay.")
		return
	var bill := _bill()
	var basket := _area_goods()
	if basket.is_empty():
		_say("Scan something and put it in the bagging area first.")
	elif bill["problem"] != "":
		_say(bill["problem"] + ".")
	elif bill["total"] > int(Net.session.get("money", 0)):
		_say("Not enough money!")
		_beep(220.0)
	else:
		for i in basket:
			if goods[i]["gear"]:
				Net.session_buy(goods[i]["id"])
			else:
				Net.session_buy_item(goods[i]["id"])
		_paid(basket)
		Net.send_desk_data("shop", ["paid", basket])

# the bought things leave the counter (the shelf is stocked again)
func _paid(basket: Array) -> void:
	for i in basket:
		scanned.erase(int(i))
		_in_area.erase(int(i))
		carry._go_home(int(i))
	_beep(1600.0)
	_say("Paid! Thank you for shopping with us.")

func _beep(hz: float) -> void:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_8_BITS
	wav.mix_rate = 11025
	var data := PackedByteArray()
	data.resize(1100)
	for i in data.size():
		data[i] = int(sin(TAU * hz * i / 11025.0) * 40.0) & 255
	wav.data = data
	var p := AudioStreamPlayer3D.new()
	p.stream = wav
	p.position = SCAN_AT
	add_child(p)
	p.finished.connect(p.queue_free)
	p.play()

# a free spot in the tray (rows of five; on top of each other when full)
func _tray_spot(skip: int) -> Vector3:
	for layer in 4:
		for n in 10:
			var p := Vector3(AREA.position.x + 0.16 + (n % 5) * 0.27, 1.03 + layer * 0.25, AREA.position.z + 0.18 + (n / 5) * 0.33)
			var taken := false
			for it in carry.items:
				taken = taken or (it.index != skip and it.holder == 0 and it.position.distance_to(p) < 0.15)
			if not taken:
				return p
	return AREA.get_center()

func _plate_taken(skip: int) -> bool:
	for it in carry.items:
		if it.index != skip and it.holder == 0 and it.position.distance_to(SCAN_AT + Vector3(0, 0.15, 0)) < 0.2:
			return true
	return false

# scanning whatever lies on the plate, catching throws, spitting out unscanned things, forgetting things taken back out
func _watch_counter() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	var tray := AREA.grow(CATCH)
	for it in carry.items:
		var i: int = it.index
		var free: bool = it.holder == 0
		# a flying thing coming down near the tray or the plate is helped onto it (by the machine that threw it)
		if free and it.mine_to_simulate and not it.freeze and it.linear_velocity.y <= 0.5:
			if scanned.has(i) and tray.has_point(it.position):
				carry.set_down(i, _tray_spot(i))
			elif Vector2(it.position.x - SCAN_AT.x, it.position.z - SCAN_AT.z).length() < CATCH and it.position.y > 0.85 and it.position.y < 1.7 and not _plate_taken(i):
				carry.set_down(i, SCAN_AT + Vector3(0, 0.15, 0))
		if free and Vector2(it.position.x - SCAN_AT.x, it.position.z - SCAN_AT.z).length() < 0.3 and absf(it.position.y - SCAN_AT.y - 0.15) < 0.25:
			_scan(i)
		var inside: bool = free and AREA.has_point(it.position)
		if inside and scanned.has(i):
			_in_area[i] = true
		elif inside and it.thrown_by == multiplayer.get_unique_id() and now - float(_spat.get(i, 0.0)) > 0.6:
			_spat[i] = now
			carry.kick(i, Vector3(randf_range(-0.5, 0.5), 0.75, -1.0).normalized() * SPIT_SPEED)   # out towards the shop floor
			_beep(180.0)
			_say("UNEXPECTED ITEM IN THE BAGGING AREA! Scan it first.")
		elif not inside and _in_area.has(i):
			_in_area.erase(i)
			scanned.erase(i)   # taken back out: it has to be scanned again

# ---------- using things ----------
func _aim() -> Dictionary:
	var cam: Camera3D = me.camera
	var q := PhysicsRayQueryParameters3D.create(cam.global_position, cam.global_position - cam.global_transform.basis.z * REACH, 1 | CarryScript.ITEM_LAYER)
	q.exclude = [me.get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(q)

# left click (player.gd calls this)
func _click() -> bool:
	var hit := _aim()
	var thing = hit.get("collider")
	var held: int = carry.mine()
	var at: Vector3 = hit.get("position", Vector3.ZERO)
	if held >= 0 and not hit.is_empty() and _over_tray(at):
		carry.set_down(held, _tray_spot(held))
	elif held >= 0 and not hit.is_empty() and _over_plate(thing, at):
		if _plate_taken(held):
			_say("Take the other thing off the scanner first.")
		else:
			carry.set_down(held, SCAN_AT + Vector3(0, 0.15, 0))
	elif thing is CarryScript.Item:
		carry.take(thing.index)
	elif thing != null and thing.has_meta("pay"):
		_pay()
	elif thing != null and thing.has_meta("exit"):
		if multiplayer.is_server():
			Net.leave_shop()
		else:
			_say("The host opens the door.")
	elif held >= 0:
		if thing != null and (hit["normal"] as Vector3).y > 0.7:
			carry.throw_from(at + Vector3(0, 0.16, 0), Vector3.ZERO)   # set it down there
		else:
			carry.put_back()
	return true

func _over_tray(at: Vector3) -> bool:
	return AREA.grow(0.1).has_point(at)

func _over_plate(thing: Object, at: Vector3) -> bool:
	return (thing != null and thing.has_meta("scanner")) or (Vector2(at.x - SCAN_AT.x, at.z - SCAN_AT.z).length() < 0.35 and at.y > 0.85 and at.y < 1.4)

func _unhandled_input(event: InputEvent) -> void:
	if me == null or me.input_locked or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED or me.stance == PlayerScript.Stance.STUMBLE:
		return
	var throw: bool = (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT) or (event is InputEventKey and event.pressed and not event.echo and Keys.pressed(event, "rock"))
	if throw and carry.mine() >= 0:
		carry.throw(me.camera)
	elif event is InputEventKey and event.pressed and not event.echo and Keys.pressed(event, "interact"):
		_click()

func _say(text: String) -> void:
	_message = text
	_message_t = 3.0

func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var panel := PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	panel.offset_left = -370.0
	panel.offset_right = -12.0
	panel.offset_top = 12.0
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(panel)
	var v := VBoxContainer.new()
	panel.add_child(v)
	v.add_child(_hud_list)
	v.add_child(_hud_total)
	_hud_total.add_theme_font_size_override("font_size", 20)
	_prompt.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_prompt.offset_top = -44.0
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt.add_theme_font_size_override("font_size", 20)
	_prompt.add_theme_color_override("font_outline_color", Color.BLACK)
	_prompt.add_theme_constant_override("outline_size", 6)
	layer.add_child(_prompt)
	KeyPrompts.skin(_prompt)

func _update_prompt() -> void:
	var hit := _aim()
	var thing = hit.get("collider")
	var at: Vector3 = hit.get("position", Vector3.ZERO)
	var held: int = carry.mine()
	_outlined = Outline.move(_outlined, thing if thing is CarryScript.Item else null)
	if _message_t > 0.0:
		_prompt.text = _message
	elif held >= 0 and not hit.is_empty() and _over_tray(at):
		_prompt.text = "Click: pack it" if scanned.has(held) else "Not scanned yet! Put it on the scanner first."
	elif held >= 0 and not hit.is_empty() and _over_plate(thing, at):
		_prompt.text = "Click: put %s on the scanner" % goods[held]["name"]
	elif thing is CarryScript.Item:
		_prompt.text = "Click: pick up %s  ($%d)" % [goods[thing.index]["name"], goods[thing.index]["price"]]
	elif thing != null and thing.has_meta("pay"):
		_prompt.text = "Click: pay" if multiplayer.is_server() else "The host pays"
	elif thing != null and thing.has_meta("exit"):
		_prompt.text = "Click: back to the waiting room" if multiplayer.is_server() else "The host opens the door"
	elif held >= 0:
		_prompt.text = "Holding %s%s   |   Click: put it down   |   Right click: throw" % [goods[held]["name"], " (scanned)" if scanned.has(held) else ""]
	else:
		_prompt.text = "Take things off the shelves, put them on the scanner, then pack them in the green tray"

func _refresh() -> void:
	for it in SessionScript.ITEMS:
		var owned := SessionScript.gear_tier(Net.session, it["cat"])
		var note := "$%d" % it["price"]
		if owned == int(it["tier"]):
			note = "YOU HAVE THIS"
		elif owned > int(it["tier"]):
			note = "you have better"
		(_tags[it["id"]] as Label3D).text = "%s\n%s" % [it["name"], note]

# ---------- the other players ----------
func _add_other(id: int) -> void:
	var rig := RigScript.new()
	rig.stands_alone = true
	rig.process_priority = -10   # (animates before the room puts things in its hand)
	add_child(rig)
	if not rig.build():
		rig.queue_free()
		return
	_show_to_walkers(rig)
	rig.set_shirt_color(Net.shirt_of(id))
	rig.set_face_owner(id)
	rig.position = SPAWN
	var label := _text(SPAWN, str(Net.players.get(id, "?")), 48)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	var proxy := AnimatableBody3D.new()
	proxy.sync_to_physics = false
	proxy.collision_layer = PlayerScript.AVATAR_MASK
	proxy.collision_mask = 0
	proxy.set_meta("avatar_vel", Vector3.ZERO)
	proxy.set_meta("avatar_pos", SPAWN)
	proxy.add_to_group("kickers")
	var cs := CollisionShape3D.new()
	cs.shape = BoxShape3D.new()
	proxy.add_child(cs)
	add_child(proxy)
	others[id] = {"rig": rig, "label": label, "proxy": proxy, "pos": SPAWN, "last": SPAWN, "yaw": 0.0, "look": 0.0, "crouch": false, "stance": 0, "vel": Vector3.ZERO}

func _show_to_walkers(n: Node) -> void:
	if n is MeshInstance3D:
		(n as MeshInstance3D).layers = 1
	for c in n.get_children():
		_show_to_walkers(c)

func _on_pose(id: int, pos: Vector3, yaw: float, pitch: float, _mode: int, crouch: bool, _desk: int) -> void:
	if others.has(id):
		var o: Dictionary = others[id]
		o["pos"] = Vector3(pos.x, 0.0, pos.z)
		o["yaw"] = yaw
		o["look"] = pitch
		o["crouch"] = crouch

func _update_others(delta: float) -> void:
	var k := 1.0 - exp(-14.0 * delta)
	for id in others.keys():
		var o: Dictionary = others[id]
		var rig = o["rig"]
		if not Net.players.has(id):
			carry.forget(id)
			for part in ["rig", "label", "proxy"]:
				(o[part] as Node).queue_free()
			others.erase(id)
			continue
		rig.position = (rig.position as Vector3).lerp(o["pos"], k)
		rig.rotation.y = lerp_angle(rig.rotation.y, o["yaw"], k)
		rig.look_pitch = o["look"]
		rig.set_stance(o["stance"])
		rig.wall_fit = true
		(o["label"] as Node3D).position = (rig.position as Vector3) + Vector3(0, 2.05, 0)
		var gp: Vector3 = rig.global_position
		var vel := (gp - (o["last"] as Vector3)) / maxf(delta, 0.001)
		o["last"] = gp
		o["vel"] = (o["vel"] as Vector3).lerp(Vector3(vel.x, 0, vel.z), 0.35)
		var proxy: AnimatableBody3D = o["proxy"]
		proxy.set_meta("avatar_vel", o["vel"])
		proxy.set_meta("avatar_pos", gp)
		var cs := proxy.get_child(0) as CollisionShape3D
		cs.disabled = o["stance"] == PlayerScript.Stance.STUMBLE
		var tall := 1.1 if o["crouch"] else 1.8
		(cs.shape as BoxShape3D).size = Vector3(1.25, tall, 1.25)
		cs.global_position = gp + Vector3(0, tall / 2.0, 0)
		carry.show_theirs(id, rig, delta)

func _bodies() -> Array:
	var out: Array = []
	for id in others:
		out.append([id, (others[id]["rig"] as Node3D).global_position, others[id]["stance"] == PlayerScript.Stance.STUMBLE])
	return out

func _voice_at(id: int) -> Variant:
	if not others.has(id):
		return null
	return (others[id]["rig"] as Node3D).global_position + Vector3(0, Prox.HEAD_UP, 0)

func _on_data(kind: String, data: Variant) -> void:
	if kind == "stance" and data is Array and data.size() == 3 and others.has(int(data[0])):
		others[int(data[0])]["stance"] = int(data[1])
		if data[2] != Vector3.ZERO:
			others[int(data[0])]["rig"].throw(data[2])
	elif kind == "shop" and data is Array and data.size() == 2:
		if data[0] == "paid" and data[1] is Array:
			_paid(data[1])

func _process(delta: float) -> void:
	_message_t = maxf(0.0, _message_t - delta)
	_update_others(delta)
	var v: Vector3 = carry.hit_on(me.global_position, multiplayer.get_unique_id())
	var down := Vector3.ZERO
	if v != Vector3.ZERO and me.rock_hit(v):
		carry.put_back()
		down = v
	if me.stance != _sent_stance:
		_sent_stance = me.stance
		Net.send_desk_data("stance", [multiplayer.get_unique_id(), me.stance, down])
	_send_t += delta
	if _send_t >= 0.066:
		_send_t = 0.0
		Net.send_handler_pose(me.position, me.rotation.y, me.head.rotation.x, 0, me.stance == PlayerScript.Stance.CROUCH, 0)
	carry.show_mine(delta, me.camera)
	_watch_counter()
	_update_till()
	_update_prompt()
