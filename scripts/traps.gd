extends Node3D
# Lasers and tripwires (the Eyes' infrared scan is what makes the role essential).
#
# They are INVISIBLE to the Runner (and in normal camera pictures): they live on visibility layer 4 (IR_LAYER).
# Only a camera tile that Eyes switched to infrared (key I in eyes_view.gd) draws that layer, so Eyes is the only one
# who can see them and warn the Runner. Walking through one adds an alarm point and sends the nearest guard.
# Crouching (or rolling) goes under a laser and carefully past a tripwire, but it is slow: that is the price of the warning.
#
# Where they go: across corridors (1 to 3 cells wide), picked from the shared heist seed, so every player's copy is identical.
# Level files can set "TRAPS": n to choose the amount (otherwise about one per 8 corridor spots, 2 to 5).

const IR_LAYER := 8          # visibility layer 4 = value 8
const CELL := 2.0
const COOLDOWN := 4.0        # one trap can only go off once in this many seconds
const TRIGGER_HALF := 0.3    # how close to the beam counts as touching it (metres)
const FLASH_TIME := 1.5      # a trap that went off is visible to everybody for this long
const MIN_SPACING := 4       # cells between two traps
const MIN_FROM_START := 5    # cells from the elevator

var building: Node
var traps: Array = []        # {pos, axis, cd, flash, meshes}

func setup(b: Node, count: int) -> void:
	building = b
	var map: Array = b.MAP
	var start := Vector2i(-100, -100)
	for r in map.size():
		var row: String = map[r]
		for c in row.length():
			if row[c] == "P":
				start = Vector2i(c, r)
	# A trap goes across a whole corridor: a stretch of floor 1 to 3 cells wide with a wall at both ends,
	# where the corridor carries on through the cells in front and behind it.
	var candidates: Array = []
	for r in range(1, map.size() - 1):
		var row: String = map[r]
		for c in range(1, row.length() - 1):
			if not _floor(map, c, r) or _floor(map, c - 1, r):
				continue   # only start at the left end of a run
			var c1 := c
			while _floor(map, c1 + 1, r):
				c1 += 1
			var w := c1 - c + 1
			if w <= 3 and _is_wall(map, c - 1, r) and _is_wall(map, c1 + 1, r) and _open_row(map, c, c1, r - 1) and _open_row(map, c, c1, r + 1):
				candidates.append({"cx": c + w / 2.0, "cy": r + 0.5, "axis": 0, "len": w * CELL})   # beam along x
	for c in range(1, map[0].length() - 1):
		for r in range(1, map.size() - 1):
			if not _floor(map, c, r) or _floor(map, c, r - 1):
				continue
			var r1 := r
			while _floor(map, c, r1 + 1):
				r1 += 1
			var h := r1 - r + 1
			if h <= 3 and _is_wall(map, c, r - 1) and _is_wall(map, c, r1 + 1) and _open_col(map, c - 1, r, r1) and _open_col(map, c + 1, r, r1):
				candidates.append({"cx": c + 0.5, "cy": r + h / 2.0, "axis": 1, "len": h * CELL})   # beam along z
	if count < 0:
		count = clampi(candidates.size() / 8, 2, 5)
	var rng := RandomNumberGenerator.new()
	rng.seed = Net.heist_seed + 4242
	for i in range(candidates.size() - 1, 0, -1):   # the same shuffle on every machine
		var j := rng.randi_range(0, i)
		var tmp = candidates[i]
		candidates[i] = candidates[j]
		candidates[j] = tmp
	var chosen: Array = []
	for cand in candidates:
		if chosen.size() >= count:
			break
		if absf(cand["cx"] - start.x - 0.5) + absf(cand["cy"] - start.y - 0.5) < MIN_FROM_START:
			continue
		var too_close := false
		for o in chosen:
			if absf(cand["cx"] - o["cx"]) + absf(cand["cy"] - o["cy"]) < MIN_SPACING:
				too_close = true
		if too_close:
			continue
		chosen.append(cand)
	for i in chosen.size():
		_build_trap(chosen[i], i)

func _is_wall(map: Array, c: int, r: int) -> bool:
	if r < 0 or r >= map.size():
		return false
	var row: String = map[r]
	return c >= 0 and c < row.length() and row[c] == "#"

# plain floor (a '.' or a ceiling light 'l'): never the elevator, doors, cameras, boxes or the target
func _floor(map: Array, c: int, r: int) -> bool:
	if r < 0 or r >= map.size():
		return false
	var row: String = map[r]
	return c >= 0 and c < row.length() and (row[c] == "." or row[c] == "l")

func _open_row(map: Array, c0: int, c1: int, r: int) -> bool:
	for c in range(c0, c1 + 1):
		if not _floor(map, c, r):
			return false
	return true

func _open_col(map: Array, c: int, r0: int, r1: int) -> bool:
	for r in range(r0, r1 + 1):
		if not _floor(map, c, r):
			return false
	return true

# axis 0 = the beam runs along x (the Runner crosses it walking along z); axis 1 = the beam runs along z
func _build_trap(cand: Dictionary, index: int) -> void:
	var axis: int = cand["axis"]
	var length: float = cand["len"]
	var pos := Vector3(cand["cx"] * CELL, 0.0, cand["cy"] * CELL)
	var laser := index % 2 == 0                      # laser at chest height, or a tripwire at the ankle
	var h := 1.0 if laser else 0.12
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.1, 0.1) if laser else Color(1.0, 0.55, 0.1)
	var meshes: Array = []
	var beam := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(length, 0.04, 0.04) if axis == 0 else Vector3(0.04, 0.04, length)
	bm.material = mat
	beam.mesh = bm
	beam.position = pos + Vector3(0.0, h, 0.0)
	beam.layers = IR_LAYER
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(beam)
	meshes.append(beam)
	for side in [-1.0, 1.0]:   # the little emitters at both walls
		var em := MeshInstance3D.new()
		var em_mesh := BoxMesh.new()
		em_mesh.size = Vector3(0.14, 0.14, 0.14)
		em_mesh.material = mat
		em.mesh = em_mesh
		var off := Vector3(side * (length / 2.0 - 0.07), 0.0, 0.0) if axis == 0 else Vector3(0.0, 0.0, side * (length / 2.0 - 0.07))
		em.position = pos + Vector3(0.0, h, 0.0) + off
		em.layers = IR_LAYER
		em.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(em)
		meshes.append(em)
	traps.append({"pos": pos, "axis": axis, "len": length, "cd": 0.0, "flash": 0.0, "meshes": meshes})

func _physics_process(delta: float) -> void:
	for t in traps:
		t["cd"] = maxf(float(t["cd"]) - delta, 0.0)
		if float(t["flash"]) > 0.0:
			t["flash"] = float(t["flash"]) - delta
			if float(t["flash"]) <= 0.0:
				for m in t["meshes"]:
					(m as MeshInstance3D).layers = IR_LAYER   # invisible again
	# only the host decides (it owns the alarm points and the guards)
	if building == null or not multiplayer.is_server() or building.won or building.runner_hidden:
		return
	var rp: Vector3 = building.runner_pos
	var stance: int = building.runner_stance
	if building.player_node != null:
		stance = int(building.player_node.stance)   # (when the host IS the Runner)
	if stance == 1 or stance == 2:
		return   # crouching or rolling: passes safely
	for i in traps.size():
		var t: Dictionary = traps[i]
		if float(t["cd"]) > 0.0:
			continue
		var d: Vector3 = rp - (t["pos"] as Vector3)
		var across := absf(d.z) if int(t["axis"]) == 0 else absf(d.x)   # distance from the beam
		var along := absf(d.x) if int(t["axis"]) == 0 else absf(d.z)    # position within the corridor cell
		if across < TRIGGER_HALF and along < float(t["len"]) / 2.0:
			t["cd"] = COOLDOWN
			building.add_alarm(1)
			Net.send_event("trap", float(i + 1))
			flash(i)
			var g: Node = building.nearest_guard(rp, false)
			if g != null and not g.is_busy():
				g.rush(rp)

# a trap went off: everybody sees it flash for a moment
func flash(i: int) -> void:
	if i < 0 or i >= traps.size():
		return
	traps[i]["flash"] = FLASH_TIME
	for m in traps[i]["meshes"]:
		(m as MeshInstance3D).layers = 1 | IR_LAYER
