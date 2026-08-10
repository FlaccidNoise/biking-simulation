extends SceneTree
## Synthesise the sound set into assets/audio/ as 16-bit mono WAVs.
## Godot --headless --path . --script res://tools/gen_audio.gd
##
## Loops are filtered circularly: the IIR runs several laps over the same buffer,
## so its state at the end of the last lap already matches the state it started
## with and the seam is inaudible without a crossfade. One-shots get an envelope
## that lands on zero instead.

const RATE := 22050
const OUT_DIR := "res://assets/audio/"

var _rng := RandomNumberGenerator.new()


func _noise(n: int) -> PackedFloat32Array:
	var b := PackedFloat32Array()
	b.resize(n)
	for i in n:
		b[i] = _rng.randf_range(-1.0, 1.0)
	return b


## RBJ cookbook biquad. kind: "lp" | "bp" | "hp". laps > 1 wraps the filter over
## the buffer to converge its state — that is what makes a loop seamless.
func _biquad(src: PackedFloat32Array, kind: String, freq: float, q: float, laps := 1) -> PackedFloat32Array:
	var w0 := TAU * freq / RATE
	var cw := cos(w0)
	var alpha := sin(w0) / (2.0 * q)
	var b0 := 0.0
	var b1 := 0.0
	var b2 := 0.0
	match kind:
		"lp":
			b0 = (1.0 - cw) * 0.5
			b1 = 1.0 - cw
			b2 = b0
		"bp":
			b0 = alpha
			b1 = 0.0
			b2 = -alpha
		"hp":
			b0 = (1.0 + cw) * 0.5
			b1 = -(1.0 + cw)
			b2 = b0
	var a0 := 1.0 + alpha
	var a1 := -2.0 * cw
	var a2 := 1.0 - alpha
	var n := src.size()
	var out := PackedFloat32Array()
	out.resize(n)
	var x1 := 0.0
	var x2 := 0.0
	var y1 := 0.0
	var y2 := 0.0
	for _lap in laps:
		for i in n:
			var x := src[i]
			var y := (b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2) / a0
			x2 = x1
			x1 = x
			y2 = y1
			y1 = y
			out[i] = y
	return out


func _add(dst: PackedFloat32Array, src: PackedFloat32Array, gain: float, at := 0) -> void:
	for i in mini(src.size(), dst.size() - at):
		dst[at + i] += src[i] * gain


func _normalize(buf: PackedFloat32Array, peak: float) -> void:
	var m := 0.0
	for v in buf:
		m = maxf(m, absf(v))
	if m > 0.0:
		for i in buf.size():
			buf[i] *= peak / m


## Linear attack into an exponential tail, plus a 3 ms fade so the last sample
## is zero and the one-shot cannot click.
func _env(buf: PackedFloat32Array, attack: float, tau: float) -> void:
	var n := buf.size()
	for i in n:
		var t := float(i) / RATE
		buf[i] *= minf(t / maxf(attack, 1e-6), 1.0) * exp(-t / tau)
	var fade := mini(int(0.003 * RATE), n)
	for i in fade:
		buf[n - 1 - i] *= float(i) / fade


# ---------------- the sounds ----------------

## Road bed: rumble under surface grain, correlated because one noise source is
## split into bands the way a real contact patch is.
func _tire() -> PackedFloat32Array:
	var w := _noise(int(RATE * 1.5))
	var out := _biquad(w, "lp", 240.0, 0.8, 3)
	_add(out, _biquad(w, "bp", 900.0, 0.9, 3), 0.55)
	_add(out, _biquad(w, "bp", 2200.0, 1.4, 3), 0.12)
	_normalize(out, 0.85)
	return out


func _wind() -> PackedFloat32Array:
	var n := int(RATE * 2.0)
	var w := _noise(n)
	var out := _biquad(w, "lp", 420.0, 0.6, 3)
	_add(out, _biquad(w, "bp", 160.0, 0.7, 3), 0.8)
	for i in n:  # gusts: whole cycles per loop, so the envelope wraps too
		var u := TAU * i / n
		out[i] *= 1.0 + 0.28 * sin(u) + 0.16 * sin(3.0 * u + 1.1)
	_normalize(out, 0.8)
	return out


func _skid() -> PackedFloat32Array:
	var n := RATE
	var w := _noise(n)
	var out := _biquad(w, "bp", 1500.0, 2.5, 3)
	_add(out, _biquad(w, "bp", 2800.0, 7.0, 3), 0.9)  # screech formant
	_add(out, _biquad(w, "lp", 300.0, 0.7, 3), 0.5)   # carcass thump
	for i in n:
		out[i] *= 1.0 + 0.35 * sin(TAU * 9.0 * i / n)  # chatter
	_normalize(out, 0.9)
	return out


func _freewheel() -> PackedFloat32Array:
	var n := int(RATE * 0.008)
	var out := _biquad(_noise(n), "bp", 3200.0, 1.6)
	for i in n:
		out[i] += sin(TAU * 2400.0 * i / RATE) * 0.5  # pawl ping
	_env(out, 0.0002, 0.0012)
	_normalize(out, 0.9)
	return out


## Danger telegraph: a rising squeal, deliberately not a sound the bike makes on
## its own, so it reads as a warning rather than as texture.
func _chirp() -> PackedFloat32Array:
	var n := int(RATE * 0.12)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase := 0.0
	for i in n:
		phase += TAU * lerpf(760.0, 2050.0, float(i) / n) / RATE
		out[i] = sin(phase) + 0.35 * sin(phase * 2.0)
	_add(out, _biquad(_noise(n), "bp", 1800.0, 1.2), 0.25)
	_env(out, 0.012, 0.075)
	_normalize(out, 0.8)
	return out


func _thud() -> PackedFloat32Array:
	var n := int(RATE * 0.35)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase := 0.0
	for i in n:
		phase += TAU * lerpf(95.0, 45.0, minf(float(i) / RATE / 0.12, 1.0)) / RATE
		out[i] = sin(phase)
	_env(out, 0.002, 0.10)
	var hit := _biquad(_noise(int(RATE * 0.06)), "lp", 1300.0, 0.8)
	_env(hit, 0.0004, 0.014)
	_add(out, hit, 0.55)
	_normalize(out, 0.95)
	return out


## Frame hitting tarmac, then parts settling: scattered resonant bursts over the
## same body impact the landing uses.
func _crash() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(int(RATE * 0.9))
	_add(out, _thud(), 0.6)
	for k in 9:
		var burst := _biquad(_noise(int(RATE * 0.12)), "bp",
			_rng.randf_range(700.0, 4200.0), _rng.randf_range(2.0, 8.0))
		_env(burst, 0.0005, _rng.randf_range(0.02, 0.09))
		_add(out, burst, _rng.randf_range(0.4, 1.0), 0 if k == 0 else int(RATE * _rng.randf_range(0.02, 0.55)))
	_normalize(out, 0.95)
	return out


## Car pass-by: one noise source read through two bands, crossfaded high to low
## across the sample. The Doppler drop is baked in that way, so the runtime only
## has to play the file and jitter its pitch.
func _passby() -> PackedFloat32Array:
	var n := int(RATE * 0.5)
	var w := _noise(n)
	var hi := _biquad(w, "bp", 1500.0, 1.1)
	var lo := _biquad(w, "bp", 600.0, 0.9)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		out[i] = lerpf(hi[i], lo[i], clampf(float(i) / n * 1.8 - 0.35, 0.0, 1.0))
	_env(out, 0.10, 0.13)  # swells over the approach, tails off behind you
	_normalize(out, 0.85)
	return out


## Jump pop: the high band peaks first and the low band later, which reads as a
## downward swoop without a time-varying filter.
func _pop() -> PackedFloat32Array:
	var n := int(RATE * 0.22)
	var w := _noise(n)
	var hi := _biquad(w, "bp", 1700.0, 1.4)
	_env(hi, 0.010, 0.045)
	var lo := _biquad(w, "bp", 620.0, 1.1)
	_env(lo, 0.030, 0.090)
	var out := PackedFloat32Array()
	out.resize(n)
	_add(out, hi, 0.7)
	_add(out, lo, 1.0)
	_normalize(out, 0.7)
	return out


# ---------------- file io ----------------

## 16-bit mono RIFF. AudioStreamWAV.save_to_wav drops loop points, so the smpl
## chunk is written here — the WAV importer reads it under its default
## "Detect From WAV" loop mode, which keeps the loop a property of the asset.
func _write(file_name: String, buf: PackedFloat32Array, loop: bool) -> void:
	var n := buf.size()
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	for i in n:
		pcm.encode_s16(i * 2, int(clampf(buf[i], -1.0, 1.0) * 32767.0))

	var f := FileAccess.open(OUT_DIR + file_name, FileAccess.WRITE)
	f.store_buffer("RIFF".to_ascii_buffer())
	f.store_32(36 + pcm.size() + (68 if loop else 0))
	f.store_buffer("WAVEfmt ".to_ascii_buffer())
	f.store_32(16)
	f.store_16(1)          # PCM
	f.store_16(1)          # mono
	f.store_32(RATE)
	f.store_32(RATE * 2)   # byte rate
	f.store_16(2)          # block align
	f.store_16(16)         # bits per sample
	if loop:
		f.store_buffer("smpl".to_ascii_buffer())
		f.store_32(60)
		for v in [0, 0, int(1e9 / RATE), 60, 0, 0, 0, 1, 0]:  # sampler header
			f.store_32(v)
		for v in [0, 0, 0, n - 1, 0, 0]:  # one forward loop over the whole sample
			f.store_32(v)
	f.store_buffer("data".to_ascii_buffer())
	f.store_32(pcm.size())
	f.store_buffer(pcm)
	f.close()

	print("wrote %-14s %7d bytes  %5.3f s  %s" % [file_name,
		FileAccess.get_file_as_bytes(OUT_DIR + file_name).size(), float(n) / RATE,
		"loop" if loop else "one-shot"])


## Re-read what we just wrote and report what the engine sees, plus how big the
## wrap discontinuity is next to the average step inside a loop.
func _verify(file_name: String) -> void:
	var s := AudioStreamWAV.load_from_file(OUT_DIR + file_name)
	var n := s.data.size() / 2
	var step := 0.0
	for i in n - 1:
		step += absf(s.data.decode_s16((i + 1) * 2) - s.data.decode_s16(i * 2))
	step /= maxf(n - 1, 1)
	var wrap: float = absf(s.data.decode_s16(0) - s.data.decode_s16((n - 1) * 2))
	print("  %-14s format=%d rate=%d loop=%d begin=%d end=%d len=%5.3f  wrap/step=%5.2f"
		% [file_name, s.format, s.mix_rate, s.loop_mode, s.loop_begin, s.loop_end,
		s.get_length(), wrap / maxf(step, 0.001)])


func _init() -> void:
	_rng.seed = 20260810
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var files := {
		"tire_loop.wav": [_tire(), true],
		"wind_loop.wav": [_wind(), true],
		"skid_loop.wav": [_skid(), true],
		"freewheel.wav": [_freewheel(), false],
		"chirp.wav": [_chirp(), false],
		"thud.wav": [_thud(), false],
		"crash.wav": [_crash(), false],
		"pop.wav": [_pop(), false],
		"passby.wav": [_passby(), false],  # last: the shared rng stream is what keeps the others byte-identical
	}
	for name: String in files:
		_write(name, files[name][0], files[name][1])
	print("--- reload check ---")
	for name: String in files:
		_verify(name)
	quit()
