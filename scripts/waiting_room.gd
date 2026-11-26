extends Node3D
# The waiting room (lobby). Everybody lands here after hosting or joining.
#  - you move exactly like the Runner does in a heist (it is the same player.tscn): WASD, mouse, Shift sprint with stamina,
#    C / Ctrl crouch, roll, stumble, and E to hide in a box. The other players are shown as the character model and copy it all.
#  - voice chat already works here, because voice.gd lives under the Net autoload and is always running
#  - two big buttons on pedestals, and ONLY THE HOST can press them (walk up, press E):
#      blue = assign random roles, red = start the game (it assigns roles by itself if nobody did yet)
#  - the host also has a small level picker (top-left); everybody has a Leave button
#  - everybody can pick a shirt colour (top-left: press Esc to free the mouse first). The others see it on your character,
#    and the Handlers see it on the Runner in a heist. net.gd keeps the colours (Net.shirt_colors)
# The room is built in code, so there is nothing to place in the editor. To decorate it later, add nodes to this scene.

const MAIN_MENU := "res://scenes/main_menu.tscn"

const ROOM_W := 14.0                 # x size of the room (metres)
const ROOM_D := 12.0                 # z size of the room
const ROOM_H := 3.6
const PlayerScene := preload("res://scenes/player.tscn")
const PlayerScript := preload("res://scripts/player.gd")
const HidingBoxScript := preload("res://scripts/hiding_box.gd")
const SEND_INTERVAL := 1.0 / 20.0    # how often your position is sent to the others
const NAME_HEIGHT := 1.5             # name tag height above an avatar's feet (the character model is about 1.1 m tall)
const START_POS := Vector3(-1.5, 0.0, -ROOM_D / 2.0 + 1.8)   # the red start pedestal, near the back wall
const ROLES_POS := Vector3(1.5, 0.0, -ROOM_D / 2.0 + 1.8)    # the blue roles pedestal
const PRESS_RANGE := 1.9             # how close you must be to the pedestal to press the button
const AVATAR_LAYER := 2              # physics layer of the other players' bodies (player.gd collides with it: AVATAR_MASK)
const START_DELAY := 0.6             # seconds between the button going down and the game starting
const SHIRT_PRESETS := [
	Color(0.9, 0.1, 0.1), Color(1.0, 0.5, 0.05), Color(1.0, 0.85, 0.1), Color(0.2, 0.75, 0.25), Color(0.1, 0.75, 0.75),
	Color(0.235, 0.015, 0.906), Color(0.55, 0.2, 0.85), Color(1.0, 0.45, 0.7), Color(0.95, 0.95, 0.95), Color(0.5, 0.5, 0.52), Color(0.08, 0.08, 0.1),
]

var me: PlayerScript        # the local player (player.tscn)
var my_stance := 0          # 0 stand, 1 crouch, 2 roll, 3 stumble (player.gd tells us through set_runner_stance)
var my_hidden := false      # in a box (player.gd tells us through set_runner_hidden)

var remote := {}        # peer_id -> {"node": Node3D, "rig": CharacterRig or null, "label": Label3D, "pos": Vector3, "yaw": float, "stance": int, "fresh": bool}
var ready_peers := {}   # peer_id -> true: peers that have this room loaded. Everything goes through the host (clients never message each other)
var send_timer := 0.0
var starting := false
var shirt_picker: ColorPickerButton
var _shirt_sent_at := 0.0

var caps := {}          # "start" / "roles" -> {"node": MeshInstance3D, "y": float}
var has_roster := false   # (clients) the host has told us who is in the room
var prompt: Label
var player_list: Label
var level_pick: OptionButton
var level_label: Label

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_build_environment()
	_build_room()
	_build_button()
	_build_boxes()
	_build_local_player()
	_build_hud()
	Net.players_changed.connect(_on_players_changed)
	Net.event_received.connect(_on_phone_event)
	Net.level_changed.connect(_refresh_hud)
	Net.roles_changed.connect(_refresh_hud)
	Net.shirts_changed.connect(_refresh_shirts)
	Net.server_lost.connect(_on_server_lost)
	multiplayer.peer_disconnected.connect(_on_peer_gone)
	_refresh_hud()
	# a client tells the host it is in the room; the host then introduces everybody (see _hello)
	if Net.is_online() and not multiplayer.is_server():
		_hello.rpc_id(1)

# ---------- building the room ----------
func _mat(color: Color, emissive := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 1.0
	if emissive:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = 1.2
	return m

# a flat-coloured box, with collision if wanted. 'pos' is the CENTRE of the box.
func _box(pos: Vector3, size: Vector3, color: Color, solid := true) -> Node3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	bm.material = _mat(color)
	mi.mesh = bm
	if not solid:
		mi.position = pos
		add_child(mi)
		return mi
	var body := StaticBody3D.new()
	body.position = pos
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	body.add_child(mi)
	body.add_child(cs)
	add_child(body)
	return body

func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.1, 0.1, 0.14)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.75, 0.85)
	env.ambient_light_energy = 0.6
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var lamp := OmniLight3D.new()
	lamp.position = Vector3(0, ROOM_H - 0.4, 0)
	lamp.omni_range = 22.0
	lamp.light_energy = 1.3
	lamp.shadow_enabled = true
	add_child(lamp)

func _build_room() -> void:
	var wall := Color(0.82, 0.76, 0.66)
	var t := 0.3   # wall thickness
	_box(Vector3(0, -t / 2.0, 0), Vector3(ROOM_W + 2 * t, t, ROOM_D + 2 * t), Color(0.28, 0.3, 0.38))                 # floor (top surface at y = 0)
	_box(Vector3(0, ROOM_H + t / 2.0, 0), Vector3(ROOM_W + 2 * t, t, ROOM_D + 2 * t), Color(0.9, 0.9, 0.92))          # ceiling
	_box(Vector3(0, ROOM_H / 2.0, -ROOM_D / 2.0 - t / 2.0), Vector3(ROOM_W + 2 * t, ROOM_H, t), wall)                 # back wall
	_box(Vector3(0, ROOM_H / 2.0, ROOM_D / 2.0 + t / 2.0), Vector3(ROOM_W + 2 * t, ROOM_H, t), wall)                  # front wall
	_box(Vector3(-ROOM_W / 2.0 - t / 2.0, ROOM_H / 2.0, 0), Vector3(t, ROOM_H, ROOM_D), wall)                         # left wall
	_box(Vector3(ROOM_W / 2.0 + t / 2.0, ROOM_H / 2.0, 0), Vector3(t, ROOM_H, ROOM_D), wall)                          # right wall
	_box(Vector3(0, 0.12, -ROOM_D / 2.0 + 0.02), Vector3(ROOM_W, 0.24, 0.04), Color(0.45, 0.35, 0.3), false)          # skirting board

	var title := Label3D.new()
	title.text = "WAITING ROOM"
	title.font_size = 96
	title.pixel_size = 0.012
	title.modulate = Color(0.25, 0.22, 0.2)
	title.outline_size = 0
	title.position = Vector3(0, 2.7, -ROOM_D / 2.0 + 0.05)
	add_child(title)

func _build_button() -> void:
	_build_pedestal("start", START_POS, Color(0.9, 0.08, 0.08), "START GAME\n(host only)")
	_build_pedestal("roles", ROLES_POS, Color(0.1, 0.35, 0.95), "RANDOM ROLES\n(host only)")

func _build_pedestal(id: String, pos: Vector3, color: Color, text: String) -> void:
	# pedestal (solid, so you can't walk through it)
	_box(pos + Vector3(0, 0.45, 0), Vector3(0.9, 0.9, 0.9), Color(0.22, 0.22, 0.26))
	# base ring and the button itself
	var ring := MeshInstance3D.new()
	var rm := CylinderMesh.new()
	rm.top_radius = 0.38
	rm.bottom_radius = 0.38
	rm.height = 0.06
	rm.material = _mat(Color(0.95, 0.8, 0.1))
	ring.mesh = rm
	ring.position = pos + Vector3(0, 0.93, 0)
	add_child(ring)
	var cap := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.28
	cm.bottom_radius = 0.3
	cm.height = 0.16
	cm.material = _mat(color, true)
	cap.mesh = cm
	cap.position = pos + Vector3(0, 1.04, 0)
	add_child(cap)
	caps[id] = {"node": cap, "y": cap.position.y}
	var tag := Label3D.new()
	tag.text = text
	tag.font_size = 64
	tag.pixel_size = 0.006
	tag.modulate = Color(0.2, 0.18, 0.16)
	tag.outline_size = 0
	tag.position = pos + Vector3(0, 1.75, 0.0)
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	add_child(tag)

# ---------- hiding box to test with ----------
func _build_boxes() -> void:
	var box := HidingBoxScript.new()
	box.position = Vector3(-4.5, 0.0, -2.5)
	add_child(box)
	var tag := Label3D.new()
	tag.text = "Hiding box\n(E to climb in)"
	tag.font_size = 48
	tag.pixel_size = 0.005
	tag.modulate = Color(0.2, 0.18, 0.16)
	tag.outline_size = 0
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.position = box.position + Vector3(0, 1.5, 0)
	add_child(tag)

# ---------- the local player ----------
# player.gd does all the moving. It calls the three set_runner_* functions below on its parent (that's us here, the
# building in a heist), which is how we find out about sprinting, crouching, rolling and hiding.
func _build_local_player() -> void:
	me = PlayerScene.instantiate()
	me.avatar_bumping = true   # we can't walk through the other players, and we can push them (see player.gd _bump_avatars)
	me.lobby_mode = true
	me.position = Vector3(randf_range(-4.5, 4.5), 0.05, randf_range(1.5, 4.5))
	add_child(me)
	me.flashlight.visible = false   # no flashlight in the waiting room (F still turns it on)
	me.camera.make_current()

func set_runner_sprinting(_s: bool) -> void:
	pass   # the others see it from how fast he moves

func set_runner_stance(st: int) -> void:
	my_stance = st

func set_runner_hidden(h: bool) -> void:
	my_hidden = h

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_E:
		_try_press_button()

func _physics_process(delta: float) -> void:
	# once the game is starting (or the room is leaving the tree) nothing more is sent: a position that arrives
	# after the scene has been swapped is what used to throw "!is_inside_tree()" errors
	if starting or not is_inside_tree() or not is_instance_valid(me) or not me.is_inside_tree():
		return
	_update_proxies(delta)
	# last safety: whatever happens, nobody leaves the room (or falls through the floor)
	var half_w := ROOM_W / 2.0 - 0.35
	var half_d := ROOM_D / 2.0 - 0.35
	var gp := me.global_position
	if absf(gp.x) > half_w or absf(gp.z) > half_d or gp.y < -0.5:
		gp.x = clampf(gp.x, -half_w, half_w)
		gp.z = clampf(gp.z, -half_d, half_d)
		if gp.y < -0.5:
			gp.y = 0.05
			me.velocity = Vector3.ZERO
		me.global_position = gp
	send_timer += delta
	if send_timer >= SEND_INTERVAL:
		send_timer = 0.0
		if multiplayer.is_server():
			for id in ready_peers:
				_pos_down.rpc_id(id, 1, me.global_position, me.rotation.y, my_stance, my_hidden, me.head.rotation.x)
		elif has_roster:
			_pos_up.rpc_id(1, me.global_position, me.rotation.y, my_stance, my_hidden, me.head.rotation.x)

func _process(delta: float) -> void:
	if not is_instance_valid(me):
		return
	# the other players glide towards the last position we got, so they don't stutter
	var k := 1.0 - exp(-14.0 * delta)
	for id in remote:
		var a: Dictionary = remote[id]
		var n: Node3D = a["node"]
		if not is_instance_valid(n) or not n.is_inside_tree():
			continue
		n.global_position = n.global_position.lerp(a["pos"], k)
		n.rotation.y = lerp_angle(n.rotation.y, a["yaw"], k)
	_update_prompt()

# ---------- the buttons ----------
# which pedestal is within reach: "start", "roles" or "" (none)
func _near_button() -> String:
	var best := ""
	var best_d := PRESS_RANGE
	for pair in [["start", START_POS], ["roles", ROLES_POS]]:
		var d: Vector3 = me.global_position - pair[1]
		d.y = 0.0
		if d.length() < best_d:
			best_d = d.length()
			best = pair[0]
	return best

func _update_prompt() -> void:
	var near := _near_button()
	if starting:
		prompt.text = "Starting..."
	elif near == "":
		prompt.text = ""
	elif not multiplayer.is_server():
		prompt.text = "Only the host can press this button"
	elif near == "start":
		prompt.text = "Press E to start the game"
	else:
		prompt.text = "Press E to assign random roles"

func _try_press_button() -> void:
	# the host check is only for show: Net.assign_roles() and Net.start_heist() refuse to do anything on a client
	var near := _near_button()
	if starting or near == "" or not multiplayer.is_server() or me.hiding_box != null:
		return
	if near == "roles":
		Net.assign_roles()
		_press_button.rpc("roles")
		return
	if Net.roles.is_empty():
		Net.assign_roles()   # nobody pressed the blue button yet
	if Net.roles.is_empty():
		return
	_press_button.rpc("start")
	await get_tree().create_timer(START_DELAY).timeout
	if is_inside_tree():
		Net.start_heist()

# the host's button press, shown to everybody
@rpc("authority", "call_local", "reliable")
func _press_button(which: String) -> void:
	if which == "start":
		starting = true
	if not caps.has(which):
		return
	var cap: MeshInstance3D = caps[which]["node"]
	var y: float = caps[which]["y"]
	var tw := create_tween()
	tw.tween_property(cap, "position:y", y - 0.09, 0.12)
	if which == "roles":
		tw.tween_property(cap, "position:y", y, 0.2)

# ---------- other players ----------
# Clients never talk to each other directly (that did not get through): everything goes through the host.
#  - a client that has loaded the room says hello to the host
#  - the host sends it the list of players already here, and tells those players about the newcomer
#  - positions go client -> host (_pos_up), and the host passes them on to everybody else (_pos_down)
@rpc("any_peer", "reliable")
func _hello() -> void:
	if not multiplayer.is_server() or not is_inside_tree():
		return
	var id := multiplayer.get_remote_sender_id()
	var others: Array = [1]
	for other in ready_peers:
		if other != id:
			others.append(other)
			_peer_joined.rpc_id(other, id)
	ready_peers[id] = true
	_roster.rpc_id(id, others)
	_sync_avatars()

@rpc("authority", "reliable")
func _roster(ids: Array) -> void:
	if not is_inside_tree():
		return
	has_roster = true
	for id in ids:
		ready_peers[int(id)] = true
	_sync_avatars()

@rpc("authority", "reliable")
func _peer_joined(id: int) -> void:
	if not is_inside_tree():
		return
	ready_peers[id] = true
	_sync_avatars()

@rpc("any_peer", "unreliable")
func _pos_up(p: Vector3, yaw: float, stance: int, hidden: bool, pitch: float) -> void:
	if not is_inside_tree() or not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	_apply_pos(id, p, yaw, stance, hidden, pitch)
	for other in ready_peers:
		if other != id:
			_pos_down.rpc_id(other, id, p, yaw, stance, hidden, pitch)

@rpc("authority", "unreliable")
func _pos_down(id: int, p: Vector3, yaw: float, stance: int, hidden: bool, pitch: float) -> void:
	if not is_inside_tree():
		return
	_apply_pos(id, p, yaw, stance, hidden, pitch)

func _apply_pos(id: int, p: Vector3, yaw: float, stance: int, hidden: bool, pitch: float) -> void:
	if not remote.has(id):
		return
	var a: Dictionary = remote[id]
	if not is_instance_valid(a["node"]) or not (a["node"] as Node).is_inside_tree():
		return
	a["pos"] = p
	a["yaw"] = yaw
	if a["rig"] != null:
		(a["rig"] as CharacterRig).look_pitch = clampf(pitch, -1.5, 1.5)   # he leans and tilts his head where he looks
	stance = clampi(stance, 0, 3)
	if a["rig"] != null and stance != a["stance"]:
		(a["rig"] as CharacterRig).set_stance(stance)   # crouch, roll, lie on the floor
	a["stance"] = stance
	(a["node"] as Node3D).visible = not hidden          # in a box: gone (and his name tag too)
	if a["fresh"]:   # first position: appear there instead of gliding in from the origin
		a["fresh"] = false
		(a["node"] as Node3D).position = p   # (the avatars are direct children of the room, which sits at the origin)
		(a["node"] as Node3D).rotation.y = yaw

func _sync_avatars() -> void:
	if not is_inside_tree():
		return
	var my_id := multiplayer.get_unique_id()
	for id in Net.players:
		if id == my_id or not ready_peers.has(id):
			continue
		if not remote.has(id):
			_spawn_remote(id)
		(remote[id]["label"] as Label3D).text = str(Net.players[id])
	for id in remote.keys():
		if not Net.players.has(id):
			ready_peers.erase(id)
			_remove_remote(id)

func _spawn_remote(id: int) -> void:
	var root := Node3D.new()
	root.position = Vector3(0, 0, 0)
	add_child(root)
	var rig := CharacterRig.new()
	root.add_child(rig)
	if rig.build():
		rig.set_shirt_color(Net.shirt_of(id))
		rig.phone_layer = 1   # (his phone is seen by the lobby camera)
		_to_layer_1(rig)   # the rig puts itself on layer 3, which the player's own camera ignores (so he doesn't see his own body): move the others to layer 1
	else:   # model missing: a plain capsule instead
		rig.queue_free()
		rig = null
		var mi := MeshInstance3D.new()
		var cm := CapsuleMesh.new()
		cm.radius = 0.35
		cm.height = 1.1
		cm.material = _mat(Color(0.2, 0.7, 0.9))
		mi.mesh = cm
		mi.position.y = 0.55
		root.add_child(mi)
	var label := Label3D.new()
	label.font_size = 48
	label.pixel_size = 0.005
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.position = Vector3(0, NAME_HEIGHT, 0)
	root.add_child(label)
	# a solid body for him, so we bump into him (see _update_proxies)
	var proxy := AnimatableBody3D.new()
	proxy.sync_to_physics = false
	proxy.collision_layer = AVATAR_LAYER
	proxy.collision_mask = 0
	proxy.set_meta("avatar_vel", Vector3.ZERO)
	proxy.set_meta("avatar_pos", Vector3.ZERO)
	for nm in ["Body", "Head"]:
		var cs := CollisionShape3D.new()
		cs.name = nm
		cs.shape = BoxShape3D.new()
		proxy.add_child(cs)
	add_child(proxy)
	remote[id] = {"node": root, "rig": rig, "label": label, "proxy": proxy, "last": Vector3.ZERO, "vel_s": Vector3.ZERO, "pos": Vector3.ZERO, "yaw": 0.0, "stance": 0, "fresh": true}

# somebody raised / put away their phone: show it in their avatar's hands
func _on_phone_event(kind: String, value: float) -> void:
	if kind.begins_with("flash:"):   # the flash of his phone: the lamp on the back and the light
		var fid := int(kind.substr(6))
		if remote.has(fid) and remote[fid]["rig"] != null:
			(remote[fid]["rig"] as CharacterRig).set_flash(value > 0.5)
		return
	if not kind.begins_with("phone:"):
		return
	var id := int(kind.substr(6))
	if remote.has(id) and remote[id]["rig"] != null:
		(remote[id]["rig"] as CharacterRig).set_phone(value > 0.5)

func _to_layer_1(n: Node) -> void:
	if n is MeshInstance3D:
		(n as MeshInstance3D).layers = 1
	for c in n.get_children():
		_to_layer_1(c)

func _remove_remote(id: int) -> void:
	if remote.has(id):
		if is_instance_valid(remote[id]["proxy"]):
			(remote[id]["proxy"] as Node).queue_free()
		(remote[id]["node"] as Node).queue_free()
		remote.erase(id)

func _on_peer_gone(id: int) -> void:
	ready_peers.erase(id)
	_remove_remote(id)

# The other players' solid bodies follow their characters: the torso and the head, as boxes (the head is a big cube, so heads bump
# into heads). Standing, crouching or rolling they turn with the character; when somebody is lying on the floor they are upright boxes
# around the pieces, at least 1 m tall, so you push the person instead of climbing over him.
func _update_proxies(delta: float) -> void:
	for id in remote:
		var a: Dictionary = remote[id]
		var proxy: AnimatableBody3D = a["proxy"]
		var node: Node3D = a["node"]
		if not is_instance_valid(proxy) or not is_instance_valid(node) or not node.is_inside_tree():
			continue
		var gp := node.global_position
		var vel := (gp - (a["last"] as Vector3)) / maxf(delta, 0.001)
		a["last"] = gp
		a["vel_s"] = (a["vel_s"] as Vector3).lerp(vel, 0.35)
		var vs: Vector3 = a["vel_s"]
		proxy.set_meta("avatar_vel", Vector3(vs.x, 0.0, vs.z))
		proxy.set_meta("avatar_pos", gp)
		var rig = a["rig"]
		for nm in ["Body", "Head"]:
			var cs := proxy.get_node(nm) as CollisionShape3D
			cs.disabled = not node.visible   # (hidden in a box: nothing there)
			if cs.disabled:
				continue
			var shape := cs.shape as BoxShape3D
			if rig == null:   # no model: one plain box
				cs.disabled = nm == "Head"
				shape.size = Vector3(0.8, 1.1, 0.8)
				cs.global_transform = Transform3D(Basis.IDENTITY, gp + Vector3(0, 0.55, 0))
				continue
			var cr := rig as CharacterRig
			var gt: Transform3D = (cr.parts[nm] as Node3D).global_transform
			var box := cr._part_box(nm)
			var half: Vector3 = (box[1] as Vector3) * gt.basis.get_scale().abs()
			var center: Vector3 = gt * (box[0] as Vector3)
			var upright := Basis(Vector3.UP, node.rotation.y)   # (turns with him but never tilts: looking down must not change who can push whom)
			var pad := Vector3(0.25, 0.0, 0.25) if nm == "Head" else Vector3.ZERO   # (our capsule is 0.8 wide, a head 1.05: the heads must meet where the heads are)
			if cr.ragdoll or cr.getting_up > 0.0 or cr.stance == 3:
				var b := gt.basis.orthonormalized()
				var ext := Vector3(
					absf(b.x.x) * half.x + absf(b.y.x) * half.y + absf(b.z.x) * half.z,
					absf(b.x.y) * half.x + absf(b.y.y) * half.y + absf(b.z.y) * half.z,
					absf(b.x.z) * half.x + absf(b.y.z) * half.y + absf(b.z.z) * half.z)
				var bottom := center.y - ext.y
				var height := maxf(ext.y * 2.0, 1.0)
				shape.size = Vector3(ext.x * 2.0 + pad.x, height, ext.z * 2.0 + pad.z)
				cs.global_transform = Transform3D(Basis.IDENTITY, Vector3(center.x, bottom + height * 0.5, center.z))
			else:
				shape.size = half * 2.0 + pad
				# centred over his own axis, not over where the (leaning) piece is: both screens must agree where he is, whichever way he looks
				cs.global_transform = Transform3D(upright, Vector3(gp.x, center.y, gp.z))

func _refresh_shirts() -> void:
	for id in remote:
		var rig = remote[id]["rig"]
		if rig != null and is_instance_valid(rig):
			(rig as CharacterRig).set_shirt_color(Net.shirt_of(id))

func _on_shirt_picked(c: Color) -> void:
	# the colour picker fires on every drag: send at most ~8 times a second, and the final colour when it closes
	var now := Time.get_ticks_msec() / 1000.0
	if now - _shirt_sent_at < 0.12:
		return
	_shirt_sent_at = now
	Net.set_my_shirt(c)

func _on_players_changed() -> void:
	_sync_avatars()
	_refresh_hud()

# ---------- HUD ----------
func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)

	var panel := PanelContainer.new()
	panel.position = Vector2(12, 12)
	layer.add_child(panel)
	var margin := MarginContainer.new()
	for side in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(side, 10)
	panel.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	margin.add_child(box)

	var title := Label.new()
	title.text = "Waiting room"
	title.add_theme_font_size_override("font_size", 22)
	box.add_child(title)
	player_list = Label.new()
	player_list.add_theme_font_size_override("font_size", 18)
	box.add_child(player_list)

	var shirt_title := Label.new()
	shirt_title.text = "Shirt colour (Esc frees the mouse)"
	shirt_title.add_theme_font_size_override("font_size", 16)
	box.add_child(shirt_title)
	var shirt_row := HBoxContainer.new()
	shirt_row.add_theme_constant_override("separation", 4)
	box.add_child(shirt_row)
	for c in SHIRT_PRESETS:
		var sw := Button.new()
		sw.custom_minimum_size = Vector2(26, 26)
		sw.focus_mode = Control.FOCUS_NONE
		var sb := StyleBoxFlat.new()
		sb.bg_color = c
		sb.set_border_width_all(2)
		sb.border_color = Color(0, 0, 0, 0.6)
		for state in ["normal", "hover", "pressed"]:
			sw.add_theme_stylebox_override(state, sb)
		sw.pressed.connect(func():
			Net.set_my_shirt(c)
			shirt_picker.color = c)
		shirt_row.add_child(sw)
	shirt_picker = ColorPickerButton.new()
	shirt_picker.custom_minimum_size = Vector2(44, 26)
	shirt_picker.focus_mode = Control.FOCUS_NONE
	shirt_picker.edit_alpha = false
	shirt_picker.color = Net.my_shirt
	shirt_picker.color_changed.connect(_on_shirt_picked)
	shirt_picker.popup_closed.connect(func(): Net.set_my_shirt(shirt_picker.color))
	shirt_row.add_child(shirt_picker)

	level_label = Label.new()
	level_label.add_theme_font_size_override("font_size", 18)
	box.add_child(level_label)
	level_pick = OptionButton.new()
	level_pick.focus_mode = Control.FOCUS_NONE   # so Space / Enter never open it by accident
	level_pick.add_theme_font_size_override("font_size", 18)
	for i in Net.LEVEL_FILES.size():
		level_pick.add_item(Net.level_name(i), i)
	level_pick.item_selected.connect(func(idx: int): Net.set_level(idx))
	box.add_child(level_pick)
	level_pick.visible = multiplayer.is_server()
	level_label.visible = not multiplayer.is_server()

	var leave := Button.new()
	leave.text = "Leave"
	leave.focus_mode = Control.FOCUS_NONE
	leave.pressed.connect(_on_leave)
	box.add_child(leave)

	var hint := Label.new()
	hint.text = "E button / hide  |  WASD move  |  Shift sprint  |  C crouch (roll while sprinting)  |  Esc frees the mouse for the menu  |  click to go back"
	hint.add_theme_font_size_override("font_size", 14)
	hint.modulate = Color(1, 1, 1, 0.7)
	box.add_child(hint)

	prompt = Label.new()
	prompt.add_theme_font_size_override("font_size", 28)
	prompt.add_theme_color_override("font_outline_color", Color.BLACK)
	prompt.add_theme_constant_override("outline_size", 8)
	prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	prompt.grow_horizontal = Control.GROW_DIRECTION_BOTH
	prompt.grow_vertical = Control.GROW_DIRECTION_BEGIN
	prompt.offset_top = -110.0
	prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(prompt)

func _refresh_hud() -> void:
	if player_list == null:
		return
	var lines := PackedStringArray()
	var my_id := multiplayer.get_unique_id()
	for id in Net.players:
		var line: String = Net.players[id]
		if id == my_id:
			line += " (you)"
		if id == 1:
			line += " [host]"
		if Net.roles.has(id):
			line += "  -  " + str(Net.roles[id])
		lines.append(line)
	player_list.text = "\n".join(lines)
	level_pick.select(Net.level_index)
	level_label.text = "Level: %s (chosen by the host)" % Net.level_name(Net.level_index)

# ---------- leaving ----------
func _on_leave() -> void:
	Net.leave()
	get_tree().change_scene_to_file(MAIN_MENU)

func _on_server_lost() -> void:
	Net.menu_message = "Lost connection to the host."
	get_tree().change_scene_to_file(MAIN_MENU)
