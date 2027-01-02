extends Node3D
# The waiting room (lobby). Everybody lands here after hosting or joining.
#  - you move exactly like the Runner does in a heist (it is the same player.tscn): WASD, mouse, Shift sprint with stamina,
#    C / Ctrl crouch, roll, stumble, and E to hide in a box. The other players are shown as the character model and copy it all.
#  - voice chat already works here, because voice.gd lives under the Net autoload and is always running
#  - two big buttons on pedestals, and ONLY THE HOST can press them (walk up, press E):
#      blue = assign random roles, red = start the game (it assigns roles by itself if nobody did yet)
#  - the host also has a small level picker (top-left); everybody has a Leave button (also in the Esc menu)
#  - ROLES: there is no big legend any more. Everybody has a name tag over the head with his role under the name (coloured, ROLE_COLORS),
#    and a small pill at the top shows YOUR OWN role.
#  - STYLE CORNER (back-right corner): a full-length mirror (scripts/lobby_mirror.gd, a real reflection of the room and of you) and a
#    wardrobe. Walk up to the wardrobe and press E to customise your character (torso colour and face: eyes, nose, mouth). The others see it on
#    your character, and the Handlers see it on the Runner in a heist. net.gd keeps the colours (Net.shirt_colors)
# The room is built in code, so there is nothing to place in the editor. To decorate it later, add nodes to this scene.

const MAIN_MENU := "res://scenes/main_menu.tscn"

const ROOM_W := 14.0                 # x size of the room (metres)
const ROOM_D := 12.0                 # z size of the room
const ROOM_H := 3.6
const PlayerScene := preload("res://scenes/player.tscn")
const PlayerScript := preload("res://scripts/player.gd")
const HidingBoxScript := preload("res://scripts/hiding_box.gd")
const SEND_INTERVAL := 1.0 / 20.0    # how often your position is sent to the others
const KeyPrompts := preload("res://scripts/key_prompts.gd")
const Prox := preload("res://scripts/proximity.gd")
const StashScript := preload("res://scripts/lobby_stash.gd")
var stash: Node3D      # the box with the bought things
const NAME_HEIGHT := 1.5             # name tag height above an avatar's feet (the character model is about 1.1 m tall)
const START_POS := Vector3(-1.5, 0.0, -ROOM_D / 2.0 + 1.8)   # the red start pedestal, near the back wall
const ROLES_POS := Vector3(1.5, 0.0, -ROOM_D / 2.0 + 1.8)    # the blue roles pedestal
const PRESS_RANGE := 1.9             # how close you must be to the pedestal to press the button
const AVATAR_LAYER := 2              # physics layer of the other players' bodies (player.gd collides with it: AVATAR_MASK)
const START_DELAY := 0.6             # seconds between the button going down and the game starting
const TAG_LAYER := 32                # visibility layer 6: name tags and signs. Your camera sees it, the mirror does not (so no mirrored writing)
const MIRROR_POS := Vector3(4.3, 1.35, -ROOM_D / 2.0 + 0.04)   # the middle of the mirror glass (on the back wall, in the back-right corner)
const MIRROR_W := 1.6
const MIRROR_H := 2.2
const WARDROBE_POS := Vector3(6.15, 0.0, -ROOM_D / 2.0 + 0.45)   # the wardrobe against the back wall, right of the mirror (the middle of its base)
const WARDROBE_STAND := Vector3(5.2, 0.0, -4.2)                  # the spot in front of the corner (E works within WARDROBE_RANGE of it)
const WARDROBE_RANGE := 2.0          # how close to that spot you must be to press E
# --- throwing rocks at each other (G). Being hit makes you fall like after hitting a wall in a roll (Player.STUMBLE_TIME) ---
const ROCK_COOLDOWN := 1.5           # seconds before you can throw the next rock
const ROCK_SPEED := 18.0             # m/s
const ROCK_GRAVITY := 5.0            # a little arc
const ROCK_LIFE := 4.0               # seconds a rock flies at most
const ROCK_SIZE := 0.12              # radius of the rock (metres)
const ROCK_BOUNCE := 0.2        # how much speed a rock keeps after bouncing off somebody
const ROCK_HIT_RADIUS := 0.6         # how close to the middle of your body (the head is big) a rock has to pass to hit you
const ROLE_COLORS := {
	"Runner": Color(1.0, 0.55, 0.15), "Handler": Color(0.35, 0.6, 1.0), "Navigator": Color(0.35, 0.6, 1.0), "Eyes": Color(0.3, 0.9, 0.45),
	"Locksmith": Color(1.0, 0.85, 0.2), "Hacker": Color(0.8, 0.45, 1.0),
}
const UITheme := preload("res://scripts/ui_theme.gd")   # the bright look of the menus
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
var role_pill: Label          # "You: RUNNER" at the top (hidden until roles are assigned)
var level_pick: OptionButton
var level_label: Label
var mirror: LobbyMirror
var wardrobe_swatch: StandardMaterial3D   # the patch on the wardrobe door that shows your current torso colour
var wardrobe_panel: PanelContainer
var wardrobe_open := false
var face_style_label := {}   # "eyes" / "nose" / "mouth" -> [Label, names]
var face_sliders := {}       # setting name -> HSlider
var _syncing_face := false
var rocks: Array = []                # the rocks in the air: {"node", "vel", "owner", "life"}
var rock_ready_at := 0.0             # (seconds, Time.get_ticks_msec() / 1000) when you may throw again
var rock_label: Label

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_build_environment()
	_build_room()
	_build_button()
	_build_boxes()
	_build_local_player()
	_build_style_corner()
	_build_hud()
	Net.players_changed.connect(_on_players_changed)
	Net.event_received.connect(_on_phone_event)
	Net.phone_frame.connect(_on_phone_frame)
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
	var first_child := get_child_count()
	var wall := Color(0.82, 0.76, 0.66)
	var t := 0.3   # wall thickness
	_box(Vector3(0, -t / 2.0, 0), Vector3(ROOM_W + 2 * t, t, ROOM_D + 2 * t), Color(0.28, 0.3, 0.38))                 # floor (top surface at y = 0)
	_box(Vector3(0, ROOM_H + t / 2.0, 0), Vector3(ROOM_W + 2 * t, t, ROOM_D + 2 * t), Color(0.9, 0.9, 0.92))          # ceiling
	_box(Vector3(0, ROOM_H / 2.0, -ROOM_D / 2.0 - t / 2.0), Vector3(ROOM_W + 2 * t, ROOM_H, t), wall)                 # back wall
	_box(Vector3(0, ROOM_H / 2.0, ROOM_D / 2.0 + t / 2.0), Vector3(ROOM_W + 2 * t, ROOM_H, t), wall)                  # front wall
	_box(Vector3(-ROOM_W / 2.0 - t / 2.0, ROOM_H / 2.0, 0), Vector3(t, ROOM_H, ROOM_D), wall)                         # left wall
	_box(Vector3(ROOM_W / 2.0 + t / 2.0, ROOM_H / 2.0, 0), Vector3(t, ROOM_H, ROOM_D), wall)                          # right wall
	_box(Vector3(0, 0.12, -ROOM_D / 2.0 + 0.02), Vector3(ROOM_W, 0.24, 0.04), Color(0.45, 0.35, 0.3), false)          # skirting board

	for n in get_children().slice(first_child):
		for m in n.find_children("*", "MeshInstance3D", true, false) + ([n] if n is MeshInstance3D else []):
			(m as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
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
	tag.layers = TAG_LAYER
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
	tag.layers = TAG_LAYER
	add_child(tag)

# proximity voice: the others are heard from where they stand
func _voice_at(id: int) -> Variant:
	if not remote.has(id):
		return null
	return (remote[id]["node"] as Node3D).global_position + Vector3(0, Prox.HEAD_UP, 0)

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
	me.camera.cull_mask |= TAG_LAYER   # (name tags and signs)
	me.camera.make_current()
	stash = StashScript.new()
	add_child(stash)
	stash.setup(self)
	var voice := get_node_or_null("/root/Net/Voice")
	if voice != null:
		voice.placer = _voice_at
	# your own body is hidden from your own eyes (layer 3) and the player switches its animation off: here the mirror needs it
	if me.rig != null:
		me.rig.set_process(true)
		me.rig.set_shirt_color(Net.my_shirt)
		me.rig.set_face_owner(multiplayer.get_unique_id())   # your face: you see it in the mirror, the mouth moves when you talk

func set_runner_sprinting(_s: bool) -> void:
	pass   # the others see it from how fast he moves

func set_runner_stance(st: int) -> void:
	my_stance = st
	if is_instance_valid(me) and me.rig != null:
		me.rig.set_stance(st)   # (for the mirror: crouch, roll, fall)

func set_runner_hidden(h: bool) -> void:
	my_hidden = h

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if wardrobe_open or my_stance == 3 or me == null or me.input_locked or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			return
		if event.button_index == MOUSE_BUTTON_RIGHT:
			if not stash.put_back():
				_try_throw_rock()
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if stash.click():
				pass
			elif _near_wardrobe() and me.hiding_box == null and not starting:
				_open_wardrobe()
			else:
				_try_press_button()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if wardrobe_open:
			if Keys.pressed(event, "interact") or Keys.is_back(event):
				_close_wardrobe()
				get_viewport().set_input_as_handled()
			return
		if Keys.pressed(event, "rock"):
			_try_throw_rock()
		elif Keys.pressed(event, "interact"):
			if my_stance == 3:
				return   # knocked out: no buttons, no wardrobe (a wardrobe that is already open stays open, see above)
			if _near_wardrobe() and me.hiding_box == null and not starting:
				_open_wardrobe()
			else:
				_try_press_button()

func _physics_process(delta: float) -> void:
	# once the game is starting (or the room is leaving the tree) nothing more is sent: a position that arrives
	# after the scene has been swapped is what used to throw "!is_inside_tree()" errors
	if starting or not is_inside_tree() or not is_instance_valid(me) or not me.is_inside_tree():
		return
	_update_proxies(delta)
	_update_rocks(delta)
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
	_update_my_reflection(delta)
	_update_prompt()
	_update_rock_label()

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
	elif wardrobe_open:
		prompt.text = ""
	elif my_stance == 3:
		prompt.text = "You are knocked out!"
	elif near == "" and _near_wardrobe() and me.hiding_box == null:
		prompt.text = "Click to open the wardrobe"
	elif near == "":
		prompt.text = ""
	elif not multiplayer.is_server():
		prompt.text = "Only the host can press this button"
	elif near == "start":
		prompt.text = "Click to start the game"
	else:
		prompt.text = "Click to assign random roles"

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
	a["hidden"] = hidden
	if a["rig"] != null:
		(a["rig"] as CharacterRig).set_boxed(hidden)   # in a box: seen squeezed inside it
	else:
		(a["node"] as Node3D).visible = not hidden
	(a["label"] as Node3D).visible = not hidden          # (no name tag giving him away)
	(a["role"] as Node3D).visible = not hidden
	# two people pressed E at the same moment: the one with the higher number climbs out again
	if hidden and me.hiding_box != null and id < multiplayer.get_unique_id() and p.distance_to(me.hiding_box.global_position) < 0.6:
		me._exit_hiding.call_deferred()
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
	_update_tags()

func _spawn_remote(id: int) -> void:
	var root := Node3D.new()
	root.position = Vector3(0, 0, 0)
	add_child(root)
	var rig := CharacterRig.new()
	root.add_child(rig)
	rig.wall_fit = true   # his head never goes into a wall
	if rig.build():
		rig.set_shirt_color(Net.shirt_of(id))
		rig.set_face_owner(id)   # his face, and his mouth moves with his voice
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
	label.outline_size = 10
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.layers = TAG_LAYER
	label.position = Vector3(0, NAME_HEIGHT, 0)
	root.add_child(label)
	# his role, in colour, above his name (set by _update_tags)
	var role_label := Label3D.new()
	role_label.font_size = 40
	role_label.pixel_size = 0.005
	role_label.outline_size = 10
	role_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	role_label.no_depth_test = true
	role_label.layers = TAG_LAYER
	role_label.visible = false
	role_label.position = Vector3(0, NAME_HEIGHT + 0.2, 0)
	root.add_child(role_label)
	# a solid body for him, so we bump into him (see _update_proxies)
	var proxy := AnimatableBody3D.new()
	proxy.sync_to_physics = false
	proxy.collision_layer = AVATAR_LAYER
	proxy.collision_mask = 0
	proxy.set_meta("avatar_vel", Vector3.ZERO)
	proxy.set_meta("avatar_pos", Vector3.ZERO)
	proxy.add_to_group("kickers")   # (walking into a lying body kicks its pieces, see CharacterRig._kick_check)
	for nm in ["Body", "Head"]:
		var cs := CollisionShape3D.new()
		cs.name = nm
		cs.shape = BoxShape3D.new()
		proxy.add_child(cs)
	add_child(proxy)
	remote[id] = {"node": root, "rig": rig, "label": label, "role": role_label, "proxy": proxy, "last": Vector3.ZERO, "vel_s": Vector3.ZERO, "pos": Vector3.ZERO, "yaw": 0.0, "stance": 0, "fresh": true}

# somebody raised / put away their phone: show it in their avatar's hands
# a picture of somebody's phone screen arrived: his avatar's phone shows it
func _on_phone_frame(id: int, bytes: PackedByteArray) -> void:
	if remote.has(id) and remote[id]["rig"] != null:
		var img := Image.new()
		if img.load_jpg_from_buffer(bytes) == OK:
			(remote[id]["rig"] as CharacterRig).set_phone_screen(img)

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
			cs.disabled = not node.visible or bool(a.get("hidden", false))   # (hidden in a box: nothing there)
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
	_apply_my_shirt(Net.my_shirt)
	for id in remote:
		var rig = remote[id]["rig"]
		if rig != null and is_instance_valid(rig):
			(rig as CharacterRig).set_shirt_color(Net.shirt_of(id))

func _on_shirt_picked(c: Color) -> void:
	# the colour picker fires on every drag: you see it at once, but it is sent at most ~8 times a second (and the final colour when it closes)
	_apply_my_shirt(c)
	var now := Time.get_ticks_msec() / 1000.0
	if now - _shirt_sent_at < 0.12:
		return
	_shirt_sent_at = now
	Net.set_my_shirt(c)

func _on_players_changed() -> void:
	_sync_avatars()
	_refresh_hud()

# ---------- the style corner: mirror + wardrobe ----------
func _build_style_corner() -> void:
	var back_z := -ROOM_D / 2.0
	# a rug in front of the mirror
	_box(Vector3(4.9, 0.011, back_z + 2.6), Vector3(4.0, 0.02, 3.6), Color(0.5, 0.2, 0.3), false)
	_box(Vector3(4.9, 0.013, back_z + 2.6), Vector3(3.4, 0.02, 3.0), Color(0.62, 0.3, 0.4), false)

	# the mirror (scripts/lobby_mirror.gd): it shows everything in the room, including you
	mirror = LobbyMirror.new()
	mirror.viewer = me.camera
	mirror.width = MIRROR_W
	mirror.height = MIRROR_H
	mirror.cull_mask = 1 | 4   # layer 1: the room and the others. Layer 3: your own body (it is hidden from your own eyes, but not from the mirror)
	mirror.position = MIRROR_POS
	add_child(mirror)

	var sign_label := Label3D.new()
	sign_label.text = "STYLE CORNER"
	sign_label.font_size = 64
	sign_label.pixel_size = 0.008
	sign_label.modulate = Color(0.25, 0.22, 0.2)
	sign_label.outline_size = 0
	sign_label.layers = TAG_LAYER
	sign_label.position = Vector3(5.2, 3.0, back_z + 0.05)
	add_child(sign_label)

	# the wardrobe: a solid cupboard on the back wall; the square on its left door shows your current torso colour
	var w := WARDROBE_POS
	_box(w + Vector3(0, 1.0, 0), Vector3(1.3, 2.0, 0.8), Color(0.45, 0.3, 0.18))
	var fz := w.z + 0.42   # just in front of the cupboard's front face
	for sx in [-1.0, 1.0]:
		_box(Vector3(w.x + sx * 0.32, 1.0, fz), Vector3(0.6, 1.8, 0.04), Color(0.62, 0.42, 0.26), false)   # a door
		_box(Vector3(w.x + sx * 0.08, 1.0, fz + 0.04), Vector3(0.05, 0.3, 0.05), Color(0.9, 0.8, 0.3), false)   # its handle
	wardrobe_swatch = _mat(Net.my_shirt)
	var patch := MeshInstance3D.new()
	var pm := BoxMesh.new()
	pm.size = Vector3(0.36, 0.36, 0.03)
	pm.material = wardrobe_swatch
	patch.mesh = pm
	patch.position = Vector3(w.x - 0.32, 1.5, fz + 0.03)
	add_child(patch)
	var tag := Label3D.new()
	Keys.live(tag, func(): return "WARDROBE\n(click)")
	tag.font_size = 48
	tag.pixel_size = 0.006
	tag.modulate = Color(0.2, 0.18, 0.16)
	tag.outline_size = 0
	tag.layers = TAG_LAYER
	tag.position = Vector3(w.x, 2.4, w.z + 0.42)
	add_child(tag)

func _near_wardrobe() -> bool:
	if not is_instance_valid(me):
		return false
	var d := me.global_position - WARDROBE_STAND
	d.y = 0.0
	return d.length() <= WARDROBE_RANGE

# the panel on the right of the screen: tabs for the torso colour and the face. Watch yourself in the mirror while you change things.
func _build_wardrobe_panel(layer: CanvasLayer) -> void:
	wardrobe_panel = PanelContainer.new()
	wardrobe_panel.theme = UITheme.make()
	wardrobe_panel.visible = false
	wardrobe_panel.anchor_left = 1.0
	wardrobe_panel.anchor_right = 1.0
	wardrobe_panel.anchor_top = 0.5
	wardrobe_panel.anchor_bottom = 0.5
	wardrobe_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	wardrobe_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	wardrobe_panel.offset_right = -24.0
	layer.add_child(wardrobe_panel)
	var margin := MarginContainer.new()
	for side in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(side, 14)
	wardrobe_panel.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	margin.add_child(box)

	var title := Label.new()
	title.text = "Wardrobe"
	title.add_theme_font_size_override("font_size", 24)
	box.add_child(title)

	var tabs := TabContainer.new()
	tabs.custom_minimum_size = Vector2(330, 0)
	tabs.focus_mode = Control.FOCUS_NONE
	box.add_child(tabs)

	# --- tab 1: torso colour ---
	var body_tab := VBoxContainer.new()
	body_tab.name = "Torso"
	body_tab.add_theme_constant_override("separation", 10)
	tabs.add_child(body_tab)
	var sub := Label.new()
	sub.text = "Torso colour"
	sub.add_theme_font_size_override("font_size", 16)
	body_tab.add_child(sub)
	var grid := GridContainer.new()
	grid.columns = 6
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	body_tab.add_child(grid)
	for c in SHIRT_PRESETS:
		var sw := Button.new()
		sw.custom_minimum_size = Vector2(38, 38)
		sw.focus_mode = Control.FOCUS_NONE
		var sb := StyleBoxFlat.new()
		sb.bg_color = c
		sb.set_border_width_all(2)
		sb.border_color = Color(0, 0, 0, 0.6)
		for state in ["normal", "hover", "pressed"]:
			sw.add_theme_stylebox_override(state, sb)
		sw.pressed.connect(func(): _pick_shirt(c))
		grid.add_child(sw)
	var custom_row := HBoxContainer.new()
	custom_row.add_theme_constant_override("separation", 8)
	body_tab.add_child(custom_row)
	var custom := Label.new()
	custom.text = "Any colour:"
	custom.add_theme_font_size_override("font_size", 16)
	custom_row.add_child(custom)
	shirt_picker = ColorPickerButton.new()
	shirt_picker.custom_minimum_size = Vector2(70, 30)
	shirt_picker.focus_mode = Control.FOCUS_NONE
	shirt_picker.edit_alpha = false
	shirt_picker.color = Net.my_shirt
	shirt_picker.color_changed.connect(_on_shirt_picked)
	shirt_picker.popup_closed.connect(func(): _pick_shirt(shirt_picker.color))
	custom_row.add_child(shirt_picker)

	# --- tabs 2-4: the face. Each has a style chooser (< name >) and sliders (see FaceDecor.RANGES) ---
	face_style_label.clear()
	face_sliders.clear()
	_add_face_tab(tabs, "Eyes", "eyes", FaceDecor.EYE_NAMES, [["eye_gap", "Spacing"], ["eye_y", "Height"], ["eye_size", "Size"]])
	_add_face_tab(tabs, "Nose", "nose", FaceDecor.NOSE_NAMES, [["nose_y", "Height"], ["nose_size", "Size"]])
	_add_face_tab(tabs, "Mouth", "mouth", FaceDecor.MOUTH_NAMES, [["mouth_y", "Height"], ["mouth_size", "Size"]])

	var face_row := HBoxContainer.new()
	face_row.add_theme_constant_override("separation", 8)
	box.add_child(face_row)
	var rnd := Button.new()
	rnd.text = "Random face"
	rnd.focus_mode = Control.FOCUS_NONE
	rnd.pressed.connect(func(): _set_face(FaceDecor.random_face()))
	face_row.add_child(rnd)
	var reset := Button.new()
	reset.text = "Reset face"
	reset.focus_mode = Control.FOCUS_NONE
	reset.pressed.connect(func(): _set_face(FaceDecor.default_face()))
	face_row.add_child(reset)

	var done := Button.new()
	Keys.live(done, func(): return "Done (%s)" % Keys.label("interact"))
	done.focus_mode = Control.FOCUS_NONE
	done.pressed.connect(_close_wardrobe)
	box.add_child(done)
	_sync_face_controls()

# one face tab: a "< Style >" chooser on top, then one slider per setting. sliders = [[key, label], ...]
func _add_face_tab(tabs: TabContainer, tab_name: String, style_key: String, names: Array, sliders: Array) -> void:
	var tab := VBoxContainer.new()
	tab.name = tab_name
	tab.add_theme_constant_override("separation", 10)
	tabs.add_child(tab)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	tab.add_child(row)
	var prev := Button.new()
	prev.text = "<"
	prev.custom_minimum_size = Vector2(40, 36)
	prev.focus_mode = Control.FOCUS_NONE
	prev.pressed.connect(func(): _step_face_style(style_key, -1, names.size()))
	row.add_child(prev)
	var lbl := Label.new()
	lbl.add_theme_font_size_override("font_size", 18)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(lbl)
	face_style_label[style_key] = [lbl, names]
	var nxt := Button.new()
	nxt.text = ">"
	nxt.custom_minimum_size = Vector2(40, 36)
	nxt.focus_mode = Control.FOCUS_NONE
	nxt.pressed.connect(func(): _step_face_style(style_key, 1, names.size()))
	row.add_child(nxt)
	for pair in sliders:
		var key: String = pair[0]
		var r: Vector2 = FaceDecor.RANGES[key]
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 8)
		tab.add_child(line)
		var name_label := Label.new()
		name_label.text = pair[1]
		name_label.custom_minimum_size = Vector2(80, 0)
		line.add_child(name_label)
		var sl := HSlider.new()
		sl.min_value = r.x
		sl.max_value = r.y
		sl.step = (r.y - r.x) / 200.0
		sl.custom_minimum_size = Vector2(190, 24)
		sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		sl.focus_mode = Control.FOCUS_NONE   # (so E and Esc never move a slider)
		sl.value_changed.connect(func(v: float): _change_face(key, v))
		line.add_child(sl)
		face_sliders[key] = sl

# you changed one thing about your face
func _change_face(key: String, value) -> void:
	if _syncing_face:
		return
	var f: Dictionary = Net.my_face.duplicate()
	f[key] = value
	Net.set_my_face(f)
	_sync_face_controls()

func _step_face_style(key: String, step: int, count: int) -> void:
	_change_face(key, posmod(int(Net.my_face.get(key, 0)) + step, count))

func _set_face(f: Dictionary) -> void:
	Net.set_my_face(f)
	_sync_face_controls()

# the labels and sliders show the face you have now
func _sync_face_controls() -> void:
	_syncing_face = true
	for key in face_style_label:
		var pair: Array = face_style_label[key]
		var names: Array = pair[1]
		var i := clampi(int(Net.my_face.get(key, 0)), 0, names.size() - 1)
		(pair[0] as Label).text = "%s  (%d/%d)" % [names[i], i + 1, names.size()]
	for key in face_sliders:
		(face_sliders[key] as HSlider).set_value_no_signal(float(Net.my_face.get(key, 0.0)))
	_syncing_face = false

func _pick_shirt(c: Color) -> void:
	Net.set_my_shirt(c)
	_apply_my_shirt(c)

# your own character (seen in the mirror), the patch on the wardrobe and the picker follow the colour at once
func _apply_my_shirt(c: Color) -> void:
	if is_instance_valid(me) and me.rig != null:
		me.rig.set_shirt_color(c)
	if wardrobe_swatch != null:
		wardrobe_swatch.albedo_color = c
	if shirt_picker != null and shirt_picker.color != c:
		shirt_picker.color = c

func _open_wardrobe() -> void:
	wardrobe_open = true
	me.input_locked = true            # no walking or looking around while the panel is open
	me.velocity = Vector3.ZERO
	if me.phone != null and me.phone.is_open:
		me.phone.close()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	wardrobe_panel.visible = true
	# turn to face the mirror, so you see yourself change
	var from_yaw: float = me.rotation.y
	var tw := create_tween().set_parallel(true)
	tw.tween_method(func(t: float):
		if is_instance_valid(me):
			me.rotation.y = lerp_angle(from_yaw, 0.0, t), 0.0, 1.0, 0.25)
	tw.tween_property(me.head, "rotation:x", 0.0, 0.25)

func _close_wardrobe() -> void:
	wardrobe_open = false
	wardrobe_panel.visible = false
	if is_instance_valid(me):
		me.input_locked = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _phone_to_my_layer(n: Node) -> void:
	if n is GeometryInstance3D and (n as GeometryInstance3D).layers == 1:
		(n as GeometryInstance3D).layers = 2
	for c in n.get_children():
		_phone_to_my_layer(c)

# the local character as the mirror sees it. The player script already walks, turns and tilts the head of its own rig; what it does
# not do is the phone (held up in the hands) and the lamp of its flash: copied here
func _update_my_reflection(delta: float) -> void:
	var rig = me.rig
	if rig == null:
		return
	var ph = me.phone
	var phone_up: bool = ph != null and ph.is_open
	if rig.phone_on != phone_up:
		rig.set_phone(phone_up)
	if phone_up:
		# The phone in your own hands (first person) is on layer 1, which the mirror draws too: you saw TWO phones, yours and your
		# character's. Move yours to layer 2 (your camera still sees it, the mirror does not); the character's own phone shows in the mirror.
		_phone_to_my_layer(ph)
	var flash: bool = phone_up and me.flashlight.visible
	if rig.flash_on != flash:
		rig.set_flash(flash)
	if phone_up and mirror != null and mirror.active:   # the reflection shows the phone's screen directly (no copy needed)
		var vp = ph.get("_vp")
		if vp != null:
			rig.set_phone_screen_texture((vp as SubViewport).get_texture())

# ---------- HUD ----------
# Only a slim bar at the top: your role, the level, Leave. (The big legend with the player list, the shirt colours and the
# controls is gone: roles are on the name tags, the colours and the face are in the wardrobe.)
func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)

	var bar := HBoxContainer.new()
	bar.position = Vector2(12, 12)
	bar.add_theme_constant_override("separation", 10)
	layer.add_child(bar)

	role_pill = Label.new()
	role_pill.add_theme_font_size_override("font_size", 20)
	role_pill.visible = false
	bar.add_child(role_pill)

	level_label = Label.new()
	level_label.add_theme_font_size_override("font_size", 18)
	level_label.add_theme_color_override("font_outline_color", Color.BLACK)
	level_label.add_theme_constant_override("outline_size", 6)
	bar.add_child(level_label)
	level_pick = OptionButton.new()
	level_pick.theme = UITheme.make()
	level_pick.focus_mode = Control.FOCUS_NONE   # so Space / Enter never open it by accident
	level_pick.add_theme_font_size_override("font_size", 18)
	for i in Net.LEVEL_FILES.size():
		level_pick.add_item(Net.level_name(i), i)
	level_pick.item_selected.connect(func(idx: int): Net.set_level(idx))
	bar.add_child(level_pick)
	level_pick.visible = multiplayer.is_server()
	level_label.visible = not multiplayer.is_server()

	var leave := Button.new()
	leave.text = "Leave"
	leave.theme = UITheme.make()
	leave.focus_mode = Control.FOCUS_NONE
	leave.pressed.connect(_on_leave)
	bar.add_child(leave)

	if Net.lobby_code != "":   # the short code of a Steam game: click to copy, then send it to your friends
		var code_btn := Button.new()
		code_btn.text = "Code: %s  (click to copy)" % Net.lobby_code
		code_btn.theme = UITheme.make()
		code_btn.focus_mode = Control.FOCUS_NONE
		code_btn.pressed.connect(func():
			DisplayServer.clipboard_set(Net.lobby_code)
			code_btn.text = "Code: %s  (copied!)" % Net.lobby_code)
		bar.add_child(code_btn)

	var esc := Label.new()
	Keys.live(esc, func(): return "%s: menu" % Keys.label("back"))
	esc.add_theme_font_size_override("font_size", 13)
	esc.add_theme_color_override("font_outline_color", Color.BLACK)
	esc.add_theme_constant_override("outline_size", 5)
	esc.modulate = Color(1, 1, 1, 0.55)
	esc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.add_child(esc)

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

	rock_label = Label.new()
	rock_label.add_theme_font_size_override("font_size", 18)
	rock_label.add_theme_color_override("font_outline_color", Color.BLACK)
	rock_label.add_theme_constant_override("outline_size", 6)
	rock_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	rock_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	rock_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	rock_label.offset_right = -20.0
	rock_label.offset_bottom = -20.0
	rock_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(rock_label)
	KeyPrompts.skin(prompt)
	KeyPrompts.skin(rock_label)

	_build_wardrobe_panel(layer)

func _refresh_hud() -> void:
	if level_pick == null:
		return
	var my_role := str(Net.roles.get(multiplayer.get_unique_id(), ""))
	role_pill.visible = my_role != ""
	if my_role != "":
		var c: Color = ROLE_COLORS.get(my_role, Color.WHITE)
		role_pill.text = "You: " + my_role.to_upper()
		role_pill.add_theme_color_override("font_color", Color.BLACK if c.get_luminance() > 0.5 else Color.WHITE)
		var sb := StyleBoxFlat.new()
		sb.bg_color = c
		sb.set_corner_radius_all(12)
		sb.content_margin_left = 14.0
		sb.content_margin_right = 14.0
		sb.content_margin_top = 4.0
		sb.content_margin_bottom = 4.0
		role_pill.add_theme_stylebox_override("normal", sb)
	level_pick.select(Net.level_index)
	level_label.text = "Level: %s (chosen by the host)" % Net.level_name(Net.level_index)
	_update_tags()

# the role (in colour) above each other player's name
func _update_tags() -> void:
	for id in remote:
		var a: Dictionary = remote[id]
		var rl: Label3D = a.get("role")
		if rl == null or not is_instance_valid(rl):
			continue
		var r := str(Net.roles.get(id, ""))
		rl.visible = r != ""
		if r != "":
			rl.text = r.to_upper()
			rl.modulate = ROLE_COLORS.get(r, Color.WHITE)

# ---------- leaving ----------
func _on_leave() -> void:
	Net.leave()
	Net.goto_scene(MAIN_MENU)

func _on_server_lost() -> void:
	Net.menu_message = "Lost connection to the host."
	Net.goto_scene(MAIN_MENU)

# ---------- throwing rocks (G) ----------
# Everybody simulates every rock (same start and direction), and every machine decides for ITSELF whether a rock hit its own player:
# so you can really dodge, and what you see is what hits you. Nothing else is sent except the throw itself.
func _update_rock_label() -> void:
	if rock_label == null:
		return
	var left := rock_ready_at - Time.get_ticks_msec() / 1000.0
	rock_label.text = "Right click: throw a rock" if left <= 0.0 else "Rock ready in %.1f s" % left
	rock_label.modulate = Color(1, 1, 1, 0.7 if left <= 0.0 else 0.45)

func _try_throw_rock() -> void:
	if starting or wardrobe_open or my_stance == 3 or my_hidden or me.hiding_box != null or me.input_locked:
		return   # (knocked out, in the wardrobe, in a box...)
	var now := Time.get_ticks_msec() / 1000.0
	if now < rock_ready_at:
		return   # cooldown
	rock_ready_at = now + ROCK_COOLDOWN
	var dir := -me.camera.global_transform.basis.z
	var origin := me.camera.global_position + dir * 0.5
	_spawn_rock(multiplayer.get_unique_id(), origin, dir)
	if Net.is_online():
		if multiplayer.is_server():
			for id in ready_peers:
				_rock_down.rpc_id(id, 1, origin, dir)
		elif has_roster:
			_rock_up.rpc_id(1, origin, dir)

@rpc("any_peer", "reliable")
func _rock_up(origin: Vector3, dir: Vector3) -> void:
	if not is_inside_tree() or not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	_spawn_rock(id, origin, dir)
	for other in ready_peers:
		if other != id:
			_rock_down.rpc_id(other, id, origin, dir)

@rpc("authority", "reliable")
func _rock_down(id: int, origin: Vector3, dir: Vector3) -> void:
	if is_inside_tree():
		_spawn_rock(id, origin, dir)

func _spawn_rock(owner_id: int, origin: Vector3, dir: Vector3) -> void:
	if not is_inside_tree() or dir.length() < 0.01:
		return
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = ROCK_SIZE
	sm.height = ROCK_SIZE * 2.0
	sm.radial_segments = 7
	sm.rings = 4
	sm.material = _mat(Color(0.45, 0.43, 0.42))
	mi.mesh = sm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	mi.global_position = origin
	rocks.append({"node": mi, "vel": dir.normalized() * ROCK_SPEED, "owner": owner_id, "life": ROCK_LIFE})

func _update_rocks(delta: float) -> void:
	var my_id := multiplayer.get_unique_id()
	var space := get_world_3d().direct_space_state
	for i in range(rocks.size() - 1, -1, -1):
		var r: Dictionary = rocks[i]
		var node: Node3D = r["node"]
		if not is_instance_valid(node):
			rocks.remove_at(i)
			continue
		r["life"] = float(r["life"]) - delta
		var vel: Vector3 = r["vel"]
		vel.y -= ROCK_GRAVITY * delta
		r["vel"] = vel
		var from := node.global_position
		var to := from + vel * delta
		var dead: bool = float(r["life"]) <= 0.0
		# did it hit ME? (only my own machine decides that; a rock never hits whoever threw it)
		var bounced := false
		r["skip"] = float(r.get("skip", 0.0)) - delta   # (just bounced off somebody: leave him alone for a moment)
		if not dead and r["skip"] <= 0.0 and int(r["owner"]) != my_id and not my_hidden and _rock_passes_me(from, to):
			if me.rock_hit(vel):   # (false if I am already down: the fall time is not extended)
				_tell_thrown(vel)   # so the others see me fly the same way
			var away := from - Vector3(me.global_position.x, from.y, me.global_position.z)
			r["vel"] = vel.bounce(away.normalized()) * ROCK_BOUNCE if away.length() > 0.001 else -vel * ROCK_BOUNCE
			r["skip"] = 0.3
			to = from
			bounced = true
		# walls, furniture and the other players' bodies stop it
		if not dead and not bounced and space != null:
			var q := PhysicsRayQueryParameters3D.create(from, to, 1 | (1 << (AVATAR_LAYER - 1)))
			var ex: Array[RID] = [me.get_rid()]
			if remote.has(int(r["owner"])) and is_instance_valid(remote[int(r["owner"])]["proxy"]):
				ex.append((remote[int(r["owner"])]["proxy"] as CollisionObject3D).get_rid())
			q.exclude = ex
			var hit := space.intersect_ray(q)
			if not hit.is_empty():
				to = hit["position"]
				if (hit["collider"] as CollisionObject3D).collision_layer == AVATAR_LAYER:   # off a player
					var n: Vector3 = hit["normal"]
					r["vel"] = vel.bounce(n.normalized()) * ROCK_BOUNCE
					to += n * ROCK_SIZE
				else:
					dead = true
		node.global_position = to
		if dead:
			node.queue_free()
			rocks.remove_at(i)

# does the rock's path this frame pass close enough to the middle of my body (a vertical line, the big head included)?
func box_taken(box: Node) -> bool:
	for id in remote:
		var a: Dictionary = remote[id]
		if bool(a.get("hidden", false)) and (a["pos"] as Vector3).distance_to((box as Node3D).global_position) < 0.6:
			return true
	return false

# I was hit: tell everybody which way I am being thrown
func _tell_thrown(dir: Vector3) -> void:
	if not Net.is_online():
		return
	if multiplayer.is_server():
		for id in ready_peers:
			_thrown_down.rpc_id(id, 1, dir)
	elif has_roster:
		_thrown_up.rpc_id(1, dir)

@rpc("any_peer", "reliable")
func _thrown_up(dir: Vector3) -> void:
	if not is_inside_tree() or not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	_show_thrown(id, dir)
	for other in ready_peers:
		if other != id:
			_thrown_down.rpc_id(other, id, dir)

@rpc("authority", "reliable")
func _thrown_down(id: int, dir: Vector3) -> void:
	if is_inside_tree():
		_show_thrown(id, dir)

func _show_thrown(id: int, dir: Vector3) -> void:
	if remote.has(id) and remote[id]["rig"] != null:
		(remote[id]["rig"] as CharacterRig).throw(dir)

func _rock_passes_me(from: Vector3, to: Vector3) -> bool:
	var g := me.global_position
	var a := Vector3(g.x, g.y + 0.3, g.z)
	var b := Vector3(g.x, g.y + 1.5, g.z)
	var pts := Geometry3D.get_closest_points_between_segments(from, to, a, b)
	return pts[0].distance_to(pts[1]) <= ROCK_HIT_RADIUS + ROCK_SIZE
