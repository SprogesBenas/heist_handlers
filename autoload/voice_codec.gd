extends RefCounted
# Tiny voice codec used by voice.gd (no Steam needed).
# Mic (any sample rate) -> mono 16 kHz -> IMA ADPCM, 4 bits per sample (~8 KB/s per speaker).
# Every packet carries its own starting state, so a lost packet only causes a tiny glitch.

const RATE := 16000            # sample rate of the voice on the wire
const PACKET_SAMPLES := 640    # 40 ms per packet (must be even)

const STEP = [
	7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45, 50, 55, 60, 66,
	73, 80, 88, 97, 107, 118, 130, 143, 157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408,
	449, 494, 544, 598, 658, 724, 796, 876, 963, 1060, 1166, 1282, 1411, 1552, 1707, 1878, 2066,
	2272, 2499, 2749, 3024, 3327, 3660, 4026, 4428, 4871, 5358, 5894, 6484, 7132, 7845, 8630,
	9493, 10442, 11487, 12635, 13899, 15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794,
	32767]
const INDEX = [-1, -1, -1, -1, 2, 4, 6, 8]

# encoder state
var _pred := 0
var _index := 0
# downsampler state
var _phase := 0.0
var _sum := 0.0
var _count := 0

# ---------- mic side ----------
# stereo frames at in_rate -> mono samples at RATE (simple averaging)
func downsample(frames: PackedVector2Array, in_rate: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var step := in_rate / float(RATE)
	for f in frames:
		_sum += (f.x + f.y) * 0.5
		_count += 1
		_phase += 1.0
		if _phase >= step:
			_phase -= step
			out.append(_sum / float(_count))
			_sum = 0.0
			_count = 0
	return out

func reset_downsampler() -> void:
	_phase = 0.0
	_sum = 0.0
	_count = 0

# samples.size() must be even
func encode(samples: PackedFloat32Array) -> PackedByteArray:
	var n := samples.size() & ~1
	var out := PackedByteArray()
	out.resize(3 + (n >> 1))
	out[0] = _pred & 0xFF
	out[1] = (_pred >> 8) & 0xFF
	out[2] = _index
	for i in range(0, n, 2):
		var lo := _encode_nibble(clampi(int(samples[i] * 32767.0), -32768, 32767))
		var hi := _encode_nibble(clampi(int(samples[i + 1] * 32767.0), -32768, 32767))
		out[3 + (i >> 1)] = lo | (hi << 4)
	return out

func _encode_nibble(sample: int) -> int:
	var step: int = STEP[_index]
	var diff := sample - _pred
	var nib := 0
	if diff < 0:
		nib = 8
		diff = -diff
	var vpdiff := step >> 3
	if diff >= step:
		nib |= 4
		diff -= step
		vpdiff += step
	step >>= 1
	if diff >= step:
		nib |= 2
		diff -= step
		vpdiff += step
	step >>= 1
	if diff >= step:
		nib |= 1
		vpdiff += step
	if nib & 8:
		_pred -= vpdiff
	else:
		_pred += vpdiff
	_pred = clampi(_pred, -32768, 32767)
	_index = clampi(_index + INDEX[nib & 7], 0, 88)
	return nib

# ---------- speaker side ----------
static func decode(data: PackedByteArray) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if data.size() < 4:
		return out
	var pred: int = data[0] | (data[1] << 8)
	if pred >= 32768:
		pred -= 65536
	var index := clampi(data[2], 0, 88)
	var n := (data.size() - 3) * 2
	out.resize(n)
	for i in n:
		var b: int = data[3 + (i >> 1)]
		var nib: int = (b >> 4) if (i & 1) else (b & 15)
		var step: int = STEP[index]
		var vpdiff := step >> 3
		if nib & 4:
			vpdiff += step
		if nib & 2:
			vpdiff += step >> 1
		if nib & 1:
			vpdiff += step >> 2
		if nib & 8:
			pred -= vpdiff
		else:
			pred += vpdiff
		pred = clampi(pred, -32768, 32767)
		index = clampi(index + INDEX[nib & 7], 0, 88)
		out[i] = pred / 32768.0
	return out

# mono samples at RATE -> stereo frames at out_rate (linear interpolation)
static func to_output(samples: PackedFloat32Array, out_rate: float, gain: float) -> PackedVector2Array:
	var n_in := samples.size()
	var ratio := float(RATE) / out_rate   # input samples per output sample
	var n_out := int(float(n_in) / ratio)
	var frames := PackedVector2Array()
	frames.resize(n_out)
	for j in n_out:
		var p := float(j) * ratio
		var i := int(p)
		var a := samples[i]
		var b := samples[mini(i + 1, n_in - 1)]
		var s := (a + (b - a) * (p - float(i))) * gain
		frames[j] = Vector2(s, s)
	return frames
