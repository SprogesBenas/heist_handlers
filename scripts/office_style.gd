extends RefCounted
# The look of the heist buildings, the same as the office of the main menu: warm wooden planks on the floor, cream walls with an orange lower band
# and a light baseboard, a pale ceiling. Flat colours only: the floor and wall pictures are drawn tiny stripes (no files), placed by world
# position, so every wall piece lines up with its neighbour. Colours and sizes are constants here.

const PLANK_A := Color(0.86, 0.62, 0.38)
const PLANK_B := Color(0.80, 0.56, 0.33)
const PLANK_WIDTH := 1.0                       # metres, one plank
const WALL_TOP := Color(0.94, 0.86, 0.68)       # cream
const WALL_BAND := Color(0.95, 0.62, 0.25)     # the painted lower part
const WALL_TRIM := Color(1.0, 0.97, 0.9)       # the baseboard line on top of the band
const BAND_HEIGHT := 1.0                       # metres
const TRIM_HEIGHT := 0.25
const WALL_HEIGHT := 4.0                       # must match building.gd WALL_HEIGHT
const CEILING := Color(0.98, 0.97, 0.94)
const AMBIENT := Color(1.0, 0.96, 0.9)         # warm light

# the floor: stripes of two wood tones (planks run along the z axis)
static func floor_material() -> StandardMaterial3D:
	var img := Image.create(2, 1, false, Image.FORMAT_RGBA8)
	img.set_pixel(0, 0, PLANK_A)
	img.set_pixel(1, 0, PLANK_B)
	img.generate_mipmaps()
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE / (PLANK_WIDTH * 2.0)   # the 2 pixels cover two planks
	m.roughness = 1.0
	return m

# the walls: one picture as tall as the wall, 16 rows (each 25 cm): band, baseboard line, cream
static func wall_material() -> StandardMaterial3D:
	var rows := int(WALL_HEIGHT / TRIM_HEIGHT)
	var img := Image.create(1, rows, false, Image.FORMAT_RGBA8)
	var band_rows := int(BAND_HEIGHT / TRIM_HEIGHT)
	for i in rows:   # i = 0 is the TOP of the picture, the band ends up at the floor
		var from_floor := rows - 1 - i
		var c := WALL_TOP
		if from_floor < band_rows:
			c = WALL_BAND
		elif from_floor == band_rows:
			c = WALL_TRIM
		img.set_pixel(0, i, c)
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	m.texture_repeat = false
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3(1.0, 1.0 / WALL_HEIGHT, 1.0)   # (Godot turns the height over by itself for triplanar: so + scale and - offset)
	m.uv1_offset = Vector3(0.0, -1.0, 0.0)
	m.roughness = 1.0
	return m

static func ceiling_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = CEILING
	m.roughness = 1.0
	return m
