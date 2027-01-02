extends Node3D
# Laser gates: a wall of red beams across a corridor, at the spots a level lists in GATES. Everybody sees them.
# Walking through a live gate adds an alarm point and sends the nearest guard. Crouching doesn't help.
# Eyes switches a gate off for a few seconds (on a camera that shows it). A guard passing through switches it off too,
# so the Runner can slip through right behind him. The host decides; the others only copy what he says.

enum State { ON, OFF_EYES, OFF_GUARD }

const CELL := 2.0
const OFF_TIME := 7.0          # how long Eyes holds a gate off...
const RECHARGE := 8.0          # ...and how long after that before Eyes can do it again
const GUARD_NEAR := 2.6        # a guard this close switches it off...
const GUARD_HOLD := 3.0        # ...and it stays off this long after he has gone
const WARN := 2.0              # the posts blink this long before Eyes' time runs out
const TRIGGER_HALF := 0.3
const COOLDOWN := 4.0
const VIEW_RANGE := 30.0       # how far away a camera can still work a gate
const VIEW_COS := 0.72         # ...and how far from the middle of its picture

var building: Node
var gates: Array = []

func setup(b: Node) -> void:
	building = b
	var post := BoxMesh.new()
	post.size = Vector3(0.14, 2.4, 0.14)
	for info in b.level.get("GATES", []):
		var p: Vector2 = info["pos"]
		var axis: int = info["axis"]
		var length: float = info["len"]
		var pos := Vector3(p.x * CELL, 0.0, p.y * CELL)
		var along := Vector3(1, 0, 0) if axis == 0 else Vector3(0, 0, 1)
		var beam_mat := StandardMaterial3D.new()
		beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		beam_mat.albedo_color = Color(1.0, 0.08, 0.08)
		var lamp_mat := beam_mat.duplicate() as StandardMaterial3D
		var beam_mesh := BoxMesh.new()
		beam_mesh.size = Vector3(length, 0.035, 0.035) if axis == 0 else Vector3(0.035, 0.035, length)
		var beams := Node3D.new()
		add_child(beams)
		for h in [0.25, 0.65, 1.05, 1.45, 1.85]:
			_mesh(beams, beam_mesh, beam_mat, pos + Vector3(0, h, 0))
		for side in [-1.0, 1.0]:
			var end: Vector3 = pos + along * side * (length / 2.0 - 0.08)
			_mesh(self, post, null, end + Vector3(0, 1.2, 0))
			var lamp := BoxMesh.new()
			lamp.size = Vector3(0.2, 0.12, 0.2)
			_mesh(self, lamp, lamp_mat, end + Vector3(0, 2.46, 0))
		gates.append({"pos": pos, "axis": axis, "len": length, "state": State.ON, "t": 0.0, "wait": 0.0, "cd": 0.0, "side": 0.0,
			"beams": beams, "lamp": lamp_mat})

func _mesh(parent: Node, mesh: Mesh, mat: Material, at: Vector3) -> void:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.material_override = mat
	m.position = at
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(m)

# ---------- Eyes ----------
# the gates a camera can work (in its picture, with no wall in the way)
func seen_by(cam: Node3D) -> Array:
	var out: Array = []
	var space := get_world_3d().direct_space_state
	for i in gates.size():
		var target: Vector3 = (gates[i]["pos"] as Vector3) + Vector3(0, 1.2, 0)
		var to := target - cam.global_position
		var d := to.length()
		if d > VIEW_RANGE or d < 0.5 or (-cam.global_transform.basis.z).dot(to / d) < VIEW_COS:
			continue
		var q := PhysicsRayQueryParameters3D.create(cam.global_position, target - to / d * 0.5)
		if space.intersect_ray(q).is_empty():
			out.append(i)
	return out

func status_text(i: int) -> String:
	var g: Dictionary = gates[i]
	match int(g["state"]):
		State.OFF_EYES: return "GATE OFF %ds" % ceili(g["t"])
		State.OFF_GUARD: return "GATE OFF (guard)"
	return "gate recharging %ds" % ceili(g["wait"]) if float(g["wait"]) > 0.0 else "GATE ON"

func request_off(i: int) -> void:
	if multiplayer.is_server():
		handle_request(i)
	else:
		Net.send_event("gatereq", float(i))

func handle_request(i: int) -> void:
	if not multiplayer.is_server() or i < 0 or i >= gates.size() or building.won:
		return
	var g: Dictionary = gates[i]
	if int(g["state"]) == State.ON and float(g["wait"]) <= 0.0:
		g["t"] = OFF_TIME
		g["wait"] = OFF_TIME + RECHARGE
		_change(i, State.OFF_EYES)

func _change(i: int, state: int) -> void:
	_show_state(i, state)
	Net.send_event("gate", float(i) + state / 10.0)

func apply_state(value: float) -> void:
	if multiplayer.is_server():
		return
	var i := int(value)
	if i < 0 or i >= gates.size():
		return
	var state := roundi((value - i) * 10.0)
	if state == State.OFF_EYES:
		gates[i]["t"] = OFF_TIME
		gates[i]["wait"] = OFF_TIME + RECHARGE
	_show_state(i, state)

func _show_state(i: int, state: int) -> void:
	gates[i]["state"] = state
	(gates[i]["beams"] as Node3D).visible = state == State.ON
	(gates[i]["lamp"] as StandardMaterial3D).albedo_color = Color(1.0, 0.08, 0.08) if state == State.ON else Color(0.1, 0.95, 0.25)

func _physics_process(delta: float) -> void:
	for i in gates.size():
		var g: Dictionary = gates[i]
		g["t"] = maxf(float(g["t"]) - delta, 0.0)
		g["wait"] = maxf(float(g["wait"]) - delta, 0.0)
		g["cd"] = maxf(float(g["cd"]) - delta, 0.0)
		if int(g["state"]) == State.OFF_EYES and float(g["t"]) > 0.0 and float(g["t"]) < WARN:   # about to come back
			(g["lamp"] as StandardMaterial3D).albedo_color = Color(1.0, 0.75, 0.1) if fmod(g["t"], 0.4) < 0.2 else Color(0.1, 0.95, 0.25)
	if building == null or not multiplayer.is_server() or building.won:
		return
	var rp: Vector3 = building.runner_pos
	for i in gates.size():
		var g: Dictionary = gates[i]
		var guard_here := false
		for guard in building.guards:
			if _distance(g, guard.global_position) < GUARD_NEAR:
				guard_here = true
		if guard_here:
			g["hold"] = GUARD_HOLD
		elif float(g.get("hold", 0.0)) > 0.0:
			g["hold"] = float(g["hold"]) - delta
		var state: int = g["state"]
		if guard_here and state == State.ON:
			_change(i, State.OFF_GUARD)
		elif state == State.OFF_GUARD and float(g.get("hold", 0.0)) <= 0.0:
			_change(i, State.ON)
		elif state == State.OFF_EYES and float(g["t"]) <= 0.0:
			_change(i, State.OFF_GUARD if float(g.get("hold", 0.0)) > 0.0 else State.ON)
		# did the Runner cross it? (from one side of the beams to the other, so a fast sprint can't slip between two checks)
		var d: Vector3 = rp - (g["pos"] as Vector3)
		var across: float = d.z if int(g["axis"]) == 0 else d.x
		var along: float = absf(d.x if int(g["axis"]) == 0 else d.z)
		var inside := along < float(g["len"]) / 2.0
		var side := signf(across)
		var crossed: bool = inside and (absf(across) < TRIGGER_HALF or (float(g["side"]) * side < 0.0 and absf(across) < 1.5))
		g["side"] = side if inside else 0.0
		if crossed and int(g["state"]) == State.ON and float(g["cd"]) <= 0.0 and not building.runner_hidden:
			g["cd"] = COOLDOWN
			building.add_alarm(1)
			building.alert_noise(g["pos"], "gatehit")
			var near: Node = building.nearest_guard(rp, false)
			if near != null and not near.is_busy():
				near.rush(rp)

# distance from a point to the beams (a flat line)
func _distance(g: Dictionary, p: Vector3) -> float:
	var d: Vector3 = p - (g["pos"] as Vector3)
	var half := float(g["len"]) / 2.0
	var along := d.x if int(g["axis"]) == 0 else d.z
	var across := d.z if int(g["axis"]) == 0 else d.x
	return Vector2(maxf(absf(along) - half, 0.0), across).length()
