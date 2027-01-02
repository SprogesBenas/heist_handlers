extends Node3D
# Things you can pick up, carry and throw. Used by the Handlers' room now; the building has one too (empty so far), so
# the Runner can throw props later: call building.carry.add_item(...).
# A thrown thing is simulated by the machine of whoever threw it (real physics: it bounces and settles); the others follow.
# Hands float free, like the characters': no arms.

const RigScript := preload("res://scripts/character_rig.gd")
const ITEM_LAYER := 16
const THROW_SPEED := 9.0
const THROW_LIFT := 1.6
const SEND_EVERY := 0.05
const HIT_SPEED := 3.5        # slower than this it can't knock anybody over
const HIT_DIST := 0.5
const BODY_RADIUS := 0.5      # thrown things bounce off other players this far from their middle
const BOUNCE := 0.15          # how much of the speed comes back off the body
const BOUNCE_KEEP := 0.5      # a body soaks up a hit: share of the speed left afterwards
const REACH_TIME := 0.3       # seconds for a colleague's hand to go to the board, and back

class Item:
	extends RigidBody3D
	var carry: Node
	var index := 0
	var kind := ""
	var data := 0
	var home: Transform3D
	var holder := 0           # peer id, 0 = lying around
	var mine_to_simulate := false
	var thrown_by := 0
	var thrown_at := 0.0
	var speed_v := Vector3.ZERO
	var goal: Transform3D
	var has_goal := false
	var still := 0.0
	var hit_done := false
	func interact(_from: Vector3) -> void:   # (the Runner's use key finds it through this)
		carry.take(index)

var channel := ""
var items: Array = []
var my_point = null           # where my hand should reach (world), e.g. drawing; null = resting
var their_points := {}        # peer id -> world point
var _hand: Node3D
var _hand_pos := Vector3.ZERO
var _send_t := 0.0
var bodies := Callable()      # -> [[peer id, feet (world), lying down]]: the other players things bounce off
var _struck: Array = []       # [velocity, time]: something somebody else threw has just hit me
var _reach := {}              # peer id -> {"w": 0 = hand at his side .. 1 = at the board, "at": point}

func setup(name_of_channel: String) -> void:
	channel = name_of_channel
	Net.desk_data.connect(_on_data)

func me() -> int:
	return multiplayer.get_unique_id()

func add_item(kind: String, visual: Node3D, size: Vector3, at: Transform3D, data := 0) -> int:
	var it := Item.new()
	it.carry = self
	it.index = items.size()
	it.kind = kind
	it.data = data
	it.home = at
	it.transform = at
	it.freeze = true
	it.collision_layer = ITEM_LAYER
	it.collision_mask = 1 | ITEM_LAYER
	it.continuous_cd = true
	it.angular_damp = 1.2
	it.linear_damp = 0.15
	var mat := PhysicsMaterial.new()
	mat.bounce = 0.45
	mat.friction = 0.7
	it.physics_material_override = mat
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size.max(Vector3.ONE * 0.06)
	cs.shape = box
	it.add_child(cs)
	it.add_child(visual)
	add_child(it)
	items.append(it)
	return it.index

func held_by(id: int) -> int:
	for it in items:
		if it.holder == id:
			return it.index
	return -1

func mine() -> int:
	return held_by(me())

func take(i: int) -> void:
	if i < 0 or i >= items.size() or items[i].holder != 0:
		return
	put_back()
	_take(i, me())
	_send(["take", i, me()])
	_hand_pos = Vector3.ZERO

func _take(i: int, who: int) -> void:
	var it: Item = items[i]
	it.holder = who
	it.freeze = true
	it.mine_to_simulate = false
	it.has_goal = false
	it.speed_v = Vector3.ZERO
	it.collision_layer = 0

# lets go without throwing: crayons go back to their place, other things fall where you stand
func put_back() -> void:
	var i := mine()
	if i < 0:
		return
	if items[i].kind == "crayon":
		_go_home(i)
		_send(["home", i])
	else:
		throw_from(items[i].global_position, Vector3.ZERO)
	my_point = null

func _go_home(i: int) -> void:
	var it: Item = items[i]
	it.holder = 0
	it.freeze = true
	it.mine_to_simulate = false
	it.has_goal = false
	it.transform = it.home
	it.collision_layer = ITEM_LAYER

# throws what I hold from "from" (world) with this velocity
func throw_from(from: Vector3, velocity: Vector3) -> void:
	var i := mine()
	if i < 0:
		return
	var spin := Vector3(randf_range(-7.0, 7.0), randf_range(-7.0, 7.0), randf_range(-7.0, 7.0)) if velocity != Vector3.ZERO else Vector3.ZERO
	var local := to_local(from)
	_launch(i, me(), local, velocity)
	var it: Item = items[i]
	it.mine_to_simulate = true
	it.freeze = false
	it.linear_velocity = velocity
	it.angular_velocity = spin
	my_point = null
	_send(["throw", i, me(), local, velocity])

func throw(camera: Camera3D) -> void:
	var ahead := -camera.global_transform.basis.z
	var from := camera.global_position + ahead * 0.35
	# (never start on the far side of a wall or a desk)
	var q := PhysicsRayQueryParameters3D.create(camera.global_position, from + ahead * 0.15, 1)
	if not get_world_3d().direct_space_state.intersect_ray(q).is_empty():
		from = camera.global_position
	throw_from(from, ahead * THROW_SPEED + Vector3.UP * THROW_LIFT)

# sends a thing that lies around flying (the shop's till does this); call it on one machine only
func kick(i: int, velocity: Vector3) -> void:
	var it: Item = items[i]
	var local := it.position + Vector3(0, 0.2, 0)
	_launch(i, me(), local, velocity)
	it.mine_to_simulate = true
	it.freeze = false
	it.linear_velocity = velocity
	_send(["throw", i, me(), local, velocity])

# puts a thing exactly there, upright and still (the shop's counter)
func set_down(i: int, at: Vector3) -> void:
	_set_down(i, me(), at)
	my_point = null
	_send(["set", i, me(), at])

func _set_down(i: int, who: int, at: Vector3) -> void:
	var it: Item = items[i]
	it.holder = 0
	it.freeze = true
	it.mine_to_simulate = false
	it.has_goal = false
	it.speed_v = Vector3.ZERO
	it.thrown_by = who
	it.transform = Transform3D(Basis.IDENTITY, at)
	it.collision_layer = ITEM_LAYER

func _launch(i: int, who: int, local: Vector3, velocity: Vector3) -> void:
	var it: Item = items[i]
	it.holder = 0
	it.position = local
	it.collision_layer = ITEM_LAYER
	it.thrown_by = who
	it.thrown_at = Time.get_ticks_msec() / 1000.0
	it.speed_v = velocity
	it.still = 0.0
	it.hit_done = false
	it.has_goal = false

func _physics_process(delta: float) -> void:
	_send_t += delta
	var send := _send_t >= SEND_EVERY
	if send:
		_send_t = 0.0
	for it: Item in items:
		if it.mine_to_simulate and not it.freeze:
			_bounce_off_players(it)
			it.speed_v = it.linear_velocity
			if it.position.y < -5.0:   # fell out of the world
				_go_home(it.index)
				_send(["home", it.index])
				continue
			it.still = it.still + delta if it.linear_velocity.length() < 0.08 and it.angular_velocity.length() < 0.5 else 0.0
			if it.still > 0.4:
				it.freeze = true
				it.mine_to_simulate = false
				it.speed_v = Vector3.ZERO
				_send(["at", it.index, it.position, it.quaternion])
			elif send:
				_send(["at", it.index, it.position, it.quaternion])
		elif it.has_goal:
			var before := it.position
			it.transform = it.transform.interpolate_with(it.goal, minf(delta * 20.0, 1.0))
			it.speed_v = (it.position - before) / maxf(delta, 0.001)
			if it.position.distance_to(it.goal.origin) < 0.005:
				it.transform = it.goal
				it.has_goal = false
				it.speed_v = Vector3.ZERO

# (on the thrower's machine, which simulates the thing; the one who was hit is told)
func _bounce_off_players(it: Item) -> void:
	if not bodies.is_valid():
		return
	for b in bodies.call():
		var feet: Vector3 = b[1]
		var p := it.global_position
		var near := Vector3(feet.x, clampf(p.y, feet.y + 0.25, feet.y + (0.4 if b[2] else 1.45)), feet.z)
		var away := p - near
		var dist := away.length()
		if dist >= BODY_RADIUS or dist < 0.001:
			continue
		var n := away / dist
		var v := it.linear_velocity
		var into := v.dot(n)
		if into >= 0.0:
			continue
		if not it.hit_done and not b[2] and v.length() >= HIT_SPEED:
			it.hit_done = true
			_send(["hit", it.index, b[0], v])
		it.linear_velocity = (v - n * into * (1.0 + BOUNCE)) * BOUNCE_KEEP
		it.global_position = near + n * BODY_RADIUS

# a flying thing hitting somebody who stands at "feet" (world): its velocity, or zero. Each throw hits him once.
func hit_on(feet: Vector3, who: int) -> Vector3:
	var now := Time.get_ticks_msec() / 1000.0
	if who != 0 and not _struck.is_empty():
		var struck := _struck
		_struck = []
		if now - float(struck[1]) < 0.4:
			return struck[0]
	for it: Item in items:
		if (who != 0 and it.thrown_by != who) or it.holder != 0 or it.hit_done or it.speed_v.length() < HIT_SPEED or (it.thrown_by == who and now - it.thrown_at < 0.6):
			continue
		var p := it.global_position
		var nearest := Vector3(feet.x, clampf(p.y, feet.y + 0.3, feet.y + 1.5), feet.z)
		if p.distance_to(nearest) < HIT_DIST:
			it.hit_done = true
			return it.speed_v
	return Vector3.ZERO

# ---------- hands ----------
# a copy of the model's hand, centred on its own middle, so that turning the node turns the hand on the spot
func _model_hand() -> Node3D:
	var rig := RigScript.new()
	add_child(rig)
	var hand := Node3D.new()
	if rig.build():
		rig.set_shirt_color(Net.shirt_of(me()))
		var part := rig.parts["Hand_R"] as Node3D
		var basis_in_rig := (rig.global_transform.affine_inverse() * part.global_transform).basis
		var copy := part.duplicate() as Node3D
		var meshes: Array = copy.find_children("*", "MeshInstance3D", true, false)
		var middle := Vector3.ZERO
		if copy is MeshInstance3D:
			middle = (copy as MeshInstance3D).mesh.get_aabb().get_center()
		elif not meshes.is_empty():
			var m := meshes[0] as MeshInstance3D
			middle = m.transform * m.mesh.get_aabb().get_center()
		copy.transform = Transform3D(basis_in_rig, -(basis_in_rig * middle))
		hand.add_child(copy)
	rig.queue_free()
	_show(hand)
	return hand

# (the model's parts are on the layer your own camera skips; this hand is the one you do want to see)
func _show(n: Node) -> void:
	if n is MeshInstance3D:
		(n as MeshInstance3D).layers = 1
	for child in n.get_children():
		_show(child)

# holds a thing in a hand; long things point towards "dir"
# "face" = the holder's view: the front of the thing stays turned to him
func _hold(it: Item, hand: Vector3, dir: Vector3, face: Basis) -> void:
	if it.kind == "crayon":
		var y := dir.normalized()
		var x := y.cross(Vector3.UP if absf(y.y) < 0.95 else Vector3.RIGHT).normalized()
		it.global_transform = Transform3D(Basis(x, y, x.cross(y)), hand + y * 0.04)
	else:
		it.global_transform = Transform3D(face, hand + face.y * 0.1)

# my own hand in my view (camera = the one I look through)
func show_mine(delta: float, camera: Camera3D) -> void:
	var i := mine()
	if _hand == null:
		_hand = _model_hand()
		add_child(_hand)
	_hand.visible = i >= 0 and camera != null
	if not _hand.visible:
		return
	var view := camera.global_transform.orthonormalized()
	var to_view := view.affine_inverse()
	var rest := Vector3(0.3, -0.26, -0.6)     # (all of this is measured in my view, so it turns with me)
	var want: Vector3 = rest if my_point == null else to_view * (my_point as Vector3)
	_hand_pos = rest if _hand_pos == Vector3.ZERO else _hand_pos.lerp(want, 1.0 - exp(-30.0 * delta))
	if my_point == null and _hand_pos.distance_to(rest) < 0.15:
		_hand_pos = rest
	var at: Vector3 = view * _hand_pos
	var forward: Vector3 = view.basis * Vector3(-0.2, 0.5, -0.8)
	if my_point != null:
		forward = (my_point as Vector3) - at + view.basis * Vector3(0, 0, -0.05)
	_hand.global_transform = Transform3D(view.basis, at)
	_hold(items[i], at, forward, view.basis)

# somebody else's: his floating hand holds it, and glides to where he draws and back
func show_theirs(id: int, rig: Node3D, delta: float) -> void:
	var i := held_by(id)
	var point = their_points.get(id)
	var s: Dictionary = _reach.get(id, {"w": 0.0, "at": Vector3.ZERO})
	_reach[id] = s
	if point != null:
		s["at"] = point if s["w"] <= 0.0 else (s["at"] as Vector3).lerp(point, 1.0 - exp(-20.0 * delta))
	s["w"] = move_toward(s["w"], 1.0 if point != null else 0.0, delta / REACH_TIME)
	var hand: Node3D = rig.parts["Hand_R"]
	var rest := hand.global_position   # (where his own animation has just put it)
	var w := smoothstep(0.0, 1.0, s["w"])
	var now := rest.lerp(s["at"], w * 0.92) if w > 0.0 else rest
	if w > 0.0:
		hand.global_position = now
	if i < 0:
		return
	var dir: Vector3 = (rig.global_transform.basis * Vector3(0, 0.5, -0.9)).normalized()
	if w > 0.0:
		dir = dir.lerp(((s["at"] as Vector3) - rest).normalized(), w)
	_hold(items[i], now, dir, rig.global_transform.basis.orthonormalized())

func forget(id: int) -> void:   # somebody left
	var i := held_by(id)
	if i >= 0:
		_go_home(i)
	their_points.erase(id)
	_reach.erase(id)

# ---------- network ----------
func _send(msg: Array) -> void:
	Net.send_desk_data("carry_" + channel, msg)

func _on_data(kind: String, msg: Variant) -> void:
	if kind != "carry_" + channel or not (msg is Array) or msg.size() < 2 or int(msg[1]) < 0 or int(msg[1]) >= items.size():
		return
	var i := int(msg[1])
	match str(msg[0]):
		"hit":
			if int(msg[2]) == me():
				_struck = [msg[3], Time.get_ticks_msec() / 1000.0]
		"take":
			# two hands on it at once: the lower number wins
			if items[i].holder == 0 or int(msg[2]) < items[i].holder:
				_take(i, int(msg[2]))
		"set":
			_set_down(i, int(msg[2]), msg[3])
		"home":
			_go_home(i)
		"throw":
			_launch(i, int(msg[2]), msg[3], msg[4])
			items[i].freeze = true
			items[i].mine_to_simulate = false
		"at":
			var it: Item = items[i]
			if it.holder == 0:
				it.goal = Transform3D(Basis(msg[3] as Quaternion), msg[2])
				it.has_goal = true
