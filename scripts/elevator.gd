extends Node3D
# The elevator the Runner starts in. It is a little room (one cell of the building) with a wall panelling, a handrail, a ceiling
# lamp and a pair of sliding doors. The doors are CLOSED during the preparation time (building.gd, PREP_TIME): the Handlers study
# their maps, cameras and documents while the Runner waits inside. When the time is up the doors slide open.
#
# Built in a local frame where the doorway is on the -Z side; the node is turned so that side faces the open side of the cell.

const OPEN_TIME := 1.6
const DOOR_Z := -0.9            # the doors stand this far from the middle of the cell (inside the cabin, so they slide into the walls)
const DOOR_HEIGHT := 3.0

var _panels: Array = []         # the two door panels (StaticBody3D, so the Runner cannot walk through them)
var _countdown: Label3D
var _indicator: MeshInstance3D
var is_open := false

func setup(center: Vector3, open_dir: Vector3, cell: float, height: float) -> void:
	position = Vector3(center.x, 0.0, center.z)
	rotation.y = atan2(-open_dir.x, -open_dir.z)
	var half := cell / 2.0
	var metal := _mat(Color(0.72, 0.74, 0.78))
	var panelling := _mat(Color(0.55, 0.6, 0.68))
	var dark := _mat(Color(0.12, 0.13, 0.16))
	# the walls inside the cabin: panelling on three sides, a handrail on the back wall, a button panel on the right
	_box(Vector3(0.04, 2.6, cell * 0.8), Vector3(-half + 0.03, 1.3, 0.1), panelling)
	_box(Vector3(0.04, 2.6, cell * 0.8), Vector3(half - 0.03, 1.3, 0.1), panelling)
	_box(Vector3(cell * 0.8, 2.6, 0.04), Vector3(0.0, 1.3, half - 0.03), panelling)
	_box(Vector3(cell * 0.75, 0.06, 0.07), Vector3(0.0, 1.0, half - 0.09), metal)
	for x in [-0.7, 0.7]:
		_box(Vector3(0.05, 0.05, 0.1), Vector3(x, 1.0, half - 0.06), dark)
	_box(Vector3(0.06, 0.45, 0.2), Vector3(half - 0.07, 1.25, 0.45), dark)
	for y in [1.15, 1.35]:
		_box(Vector3(0.03, 0.07, 0.07), Vector3(half - 0.1, y, 0.45), _emissive(Color(1.0, 0.55, 0.1)))
	# a ceiling lamp, and a real light so the cabin is bright even when the building is dark
	_box(Vector3(0.9, 0.04, 0.35), Vector3(0.0, height - 0.06, 0.1), _emissive(Color(1.0, 0.97, 0.85)))
	var lamp := OmniLight3D.new()
	lamp.position = Vector3(0.0, height - 0.6, 0.1)
	lamp.light_energy = 0.9
	lamp.omni_range = 4.5
	add_child(lamp)
	# the doorway: a lintel above the doors with a little indicator that turns green when they open
	_box(Vector3(cell, height - DOOR_HEIGHT, 0.3), Vector3(0.0, (height + DOOR_HEIGHT) / 2.0, DOOR_Z), dark)
	_indicator = _box(Vector3(0.7, 0.12, 0.05), Vector3(0.0, DOOR_HEIGHT + 0.25, DOOR_Z - 0.16), _emissive(Color(1.0, 0.15, 0.1)))
	# the doors
	for side in [-1.0, 1.0]:
		var body := StaticBody3D.new()
		body.position = Vector3(side * cell / 4.0, DOOR_HEIGHT / 2.0, DOOR_Z)
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(cell / 2.0 - 0.02, DOOR_HEIGHT, 0.12)
		bm.material = metal
		mi.mesh = bm
		body.add_child(mi)
		var seam := MeshInstance3D.new()
		var sm := BoxMesh.new()
		sm.size = Vector3(0.05, DOOR_HEIGHT, 0.14)
		sm.material = dark
		seam.mesh = sm
		seam.position = Vector3(-side * (cell / 4.0 - 0.04), 0.0, 0.0)
		body.add_child(seam)
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = bm.size
		cs.shape = bs
		body.add_child(cs)
		add_child(body)
		_panels.append(body)
	# the number above the doors, seen from inside: the seconds until they open
	_countdown = Label3D.new()
	_countdown.text = ""
	_countdown.font_size = 96
	_countdown.pixel_size = 0.006
	_countdown.modulate = Color(1.0, 0.55, 0.1)
	_countdown.outline_size = 8
	_countdown.position = Vector3(0.0, DOOR_HEIGHT + 0.5, DOOR_Z + 0.18)
	add_child(_countdown)
	# a sign above the doorway, seen from the hallway
	var sign_l := Label3D.new()
	sign_l.text = "ELEVATOR"
	sign_l.font_size = 72
	sign_l.pixel_size = 0.006
	sign_l.modulate = Color(1.0, 0.85, 0.5)
	sign_l.rotation.y = PI
	sign_l.position = Vector3(0.0, DOOR_HEIGHT + 0.6, DOOR_Z - 0.2)
	add_child(sign_l)

func set_countdown(seconds_left: float) -> void:
	if _countdown != null and not is_open:
		_countdown.text = "DOORS OPEN IN %d" % ceili(maxf(seconds_left, 0.0))

func open_doors() -> void:
	if is_open:
		return
	is_open = true
	_countdown.text = "GO!"
	_countdown.modulate = Color(0.4, 1.0, 0.4)
	((_indicator.mesh as BoxMesh).material as StandardMaterial3D).albedo_color = Color(0.2, 1.0, 0.3)
	((_indicator.mesh as BoxMesh).material as StandardMaterial3D).emission = Color(0.2, 1.0, 0.3)
	var tw := create_tween().set_parallel(true)
	for p in _panels:
		var side := signf(p.position.x)
		tw.tween_property(p, "position:x", side * (1.5), OPEN_TIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)

func _mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	return m

func _emissive(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = c
	return m

func _box(size: Vector3, pos: Vector3, mat: StandardMaterial3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	bm.material = mat
	mi.mesh = bm
	mi.position = pos
	add_child(mi)
	return mi
