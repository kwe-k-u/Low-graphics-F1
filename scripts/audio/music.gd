class_name MusicPlayer
extends Node
## Generated music (no asset files): a laid-back lobby track for the menus and a driving one for races. Each track is a
## set of 8-bar sections (intro, groove, arpeggio, break...) rendered on a worker thread at start-up, then played in an
## order that keeps changing so it never sits on one loop. A recording in res://audio/music_<track>.ogg replaces a track.
## Lives under the Game autoload, so the music carries on between menu screens.

const RATE := 22050
const BUS := "Music"

## Track definitions. chords: [semitones above the key root, minor?] per bar. Sections switch voices on and off.
const TRACKS := {
	"lobby": {"bpm": 96.0, "root": 57, "gain": 0.55,           # A minor: Am F C G / F G Am Am
		"progs": [[[0, true], [-4, false], [3, false], [-2, false]], [[-4, false], [-2, false], [0, true], [0, true]]],
		"sections": [
			{"name": "intro", "prog": 0, "pad": 1.0, "hat": 0.5},
			{"name": "groove", "prog": 0, "pad": 0.8, "bass": 1.0, "kick": 1.0, "snare": 0.8, "hat": 0.8},
			{"name": "arp", "prog": 1, "pad": 0.6, "bass": 1.0, "kick": 1.0, "snare": 0.8, "hat": 1.0, "arp": 0.8},
			{"name": "break", "prog": 1, "pad": 1.0, "arp": 0.6},
			{"name": "lead", "prog": 0, "pad": 0.6, "bass": 1.0, "kick": 1.0, "snare": 0.8, "hat": 1.0, "lead": 0.7},
		],
		"order": [0, 1, 2, 1, 3, 4, 2, 1, 3, 4]},
	"race": {"bpm": 124.0, "root": 50, "gain": 0.5,            # D minor: Dm Bb F C / Gm Bb Dm C
		"progs": [[[0, true], [-4, false], [3, false], [-2, false]], [[5, true], [-4, false], [0, true], [-2, false]]],
		"sections": [
			{"name": "drive", "prog": 0, "pad": 0.6, "bass": 1.0, "kick": 1.0, "hat": 1.0, "four": true},
			{"name": "build", "prog": 1, "pad": 0.7, "bass": 1.0, "kick": 1.0, "snare": 0.9, "hat": 1.0, "arp": 0.7, "four": true},
			{"name": "lift", "prog": 0, "pad": 0.5, "bass": 1.0, "kick": 1.0, "snare": 0.9, "hat": 1.0, "lead": 0.6, "four": true},
			{"name": "breathe", "prog": 1, "pad": 1.0, "arp": 0.5, "hat": 0.4},
		],
		"order": [0, 1, 2, 0, 3, 1, 2, 0]},
}

var _player: AudioStreamPlayer
var _track := ""
var _want_db := 0.0
var _sections := {}         # track -> Array of AudioStreamWAV (null until rendered)
var _tasks := {}            # track -> Array of WorkerThreadPool task ids
var _raw := {}              # track -> Array of PackedFloat32Array from the workers
var _order_i := 0
var _fading := 0.0
var _level := 1.0           # 0..1 gain for this context (race music is quieter)
var _mutex := Mutex.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_player = AudioStreamPlayer.new()
	_player.bus = BUS
	_player.volume_db = -80.0
	add_child(_player)
	_player.finished.connect(_next_section)


## Start (or keep playing) a track. "" stops the music. `level` 0..1 sets how loud it sits in the mix.
func play_track(name: String, level := 1.0) -> void:
	_level = level
	_want_db = linear_to_db(maxf(level, 0.0001))
	if name == _track:
		return
	var rec: AudioStream = SoundBank.override("music_" + name, true) if name != "" else null
	if name != "" and rec == null and not TRACKS.has(name):
		return                      # e.g. "race_final" with no recording: keep what is playing
	_track = name
	_order_i = 0
	if name == "":
		_fading = -1.0
		return
	if rec != null:
		_player.stream = rec
		_player.play()
		_fading = 1.0
		return
	_render(name)
	_start_if_ready()


func stop() -> void:
	play_track("")


func _render(name: String) -> void:
	if _sections.has(name):
		return
	var tr: Dictionary = TRACKS[name]
	var n: int = (tr["sections"] as Array).size()
	var arr: Array = []
	arr.resize(n)
	_sections[name] = arr
	var raw: Array = []
	raw.resize(n)
	_raw[name] = raw
	var ids: Array = []
	var mx := _mutex                      # the workers hold their own reference (the player may be freed at quit)
	for i in n:
		var si := i
		ids.append(WorkerThreadPool.add_task(func() -> void:
			var res := MusicPlayer.render_section(tr, si)
			mx.lock()
			raw[si] = res
			mx.unlock()))
	_tasks[name] = ids


func _process(delta: float) -> void:
	# Collect finished sections (streams are built on the main thread).
	for name in _tasks.keys():
		var ids: Array = _tasks[name]
		var left := 0
		for i in ids.size():
			if ids[i] < 0:
				continue
			if WorkerThreadPool.is_task_completed(ids[i]):
				WorkerThreadPool.wait_for_task_completion(ids[i])
				ids[i] = -1
				_mutex.lock()
				var data: PackedFloat32Array = _raw[name][i]
				_raw[name][i] = null
				_mutex.unlock()
				_sections[name][i] = _to_wav(data)
			else:
				left += 1
		if left == 0:
			_tasks.erase(name)
	if _track != "" and not _player.playing and _sections.has(_track):
		_start_if_ready()
	# Fades.
	var target := _want_db if _track != "" else -60.0
	var cur := _player.volume_db
	_player.volume_db = move_toward(cur, target, delta * (24.0 if _track != "" else 30.0))
	if _track == "" and _player.playing and _player.volume_db <= -59.0:
		_player.stop()


func _start_if_ready() -> void:
	if _track == "" or not _sections.has(_track):
		return
	var st: Variant = _section_stream()
	if st == null:
		return
	_player.stream = st
	if _player.volume_db < -50.0:
		_player.volume_db = -40.0
	_player.play()


## The stream for the current place in the running order, skipping sections that are not rendered yet.
func _section_stream() -> Variant:
	var tr: Dictionary = TRACKS[_track]
	var order: Array = tr["order"]
	for k in order.size():
		var idx: int = order[(_order_i + k) % order.size()]
		var st: Variant = _sections[_track][idx]
		if st != null:
			_order_i = (_order_i + k) % order.size()
			return st
	return null


func _next_section() -> void:
	if _track == "" or not _sections.has(_track):
		return
	_order_i += 1
	_start_if_ready()


static func _to_wav(d: PackedFloat32Array) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(d.size() * 2)
	for i in d.size():
		bytes.encode_s16(i * 2, int(clampf(d[i], -1.0, 1.0) * 30000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = bytes
	return w


static func _hz(midi: float) -> float:
	return 440.0 * pow(2.0, (midi - 69.0) / 12.0)


## Render one 8-bar section to samples (runs on a worker thread: pure maths, no nodes).
static func render_section(tr: Dictionary, si: int) -> PackedFloat32Array:
	var sec: Dictionary = tr["sections"][si]
	var bpm := float(tr["bpm"])
	var beat := 60.0 / bpm
	var bar := beat * 4.0
	var bars := 8
	var n := int(bar * bars * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var prog: Array = tr["progs"][int(sec.get("prog", 0))]
	var root := float(tr["root"])
	var rng := RandomNumberGenerator.new()
	rng.seed = 977 + si * 31 + int(bpm)
	var step := beat / 4.0                                     # 16th note
	var steps_per_bar := 16
	# --- drums: render one-shots once, then add them at their positions.
	var kick := _kick()
	var snare := _snare(rng)
	var hat := _hat(rng)
	var four: bool = sec.get("four", false)
	for b in bars:
		for s in steps_per_bar:
			var t0 := int((b * bar + s * step) * RATE)
			if sec.has("kick"):
				var k_on := (s % 4 == 0) if four else (s == 0 or s == 8 or (s == 10 and b % 2 == 1))
				if k_on:
					_add(out, kick, t0, float(sec["kick"]) * 0.9)
			if sec.has("snare") and (s == 4 or s == 12):
				_add(out, snare, t0, float(sec["snare"]) * 0.5)
			if sec.has("hat") and s % 2 == 0:
				_add(out, hat, t0, float(sec["hat"]) * (0.22 if s % 4 == 2 else 0.12))
	# --- tonal voices, sample by sample per bar.
	var arp_pat := [0, 2, 1, 2, 0, 3, 1, 2, 0, 2, 1, 3, 2, 1, 0, 2]
	var lead_notes := [7, 5, 3, 5, 7, 10, 7, 3]
	var lp_bass := 0.0
	var lp_pad := 0.0
	for b in bars:
		var ch: Array = prog[b % prog.size()]
		var r := root + float(ch[0])
		var minor: bool = ch[1]
		var tones := [0.0, 3.0 if minor else 4.0, 7.0, 10.0 if minor else 11.0]
		var b0 := int(b * bar * RATE)
		var b1 := mini(int((b + 1) * bar * RATE), n)
		var pad_f: Array = []
		for tn in tones:
			pad_f.append(_hz(r + 12.0 + float(tn)))
		var bass_f := _hz(r - 12.0)
		for i in range(b0, b1):
			var t := float(i - b0) / RATE
			var tg := float(i) / RATE
			var v := 0.0
			if sec.has("pad"):
				var env := minf(t / 0.6, 1.0) * minf((bar - t) / 0.25, 1.0)
				var p := 0.0
				for f in pad_f:
					p += sin(TAU * float(f) * tg) + 0.5 * sin(TAU * float(f) * 1.004 * tg) + 0.18 * sin(TAU * float(f) * 2.0 * tg)
				lp_pad = lp_pad * 0.8 + p * 0.2
				v += lp_pad * 0.095 * env * float(sec["pad"])
			if sec.has("bass"):
				var st := fmod(t, beat / 2.0)                      # 8th notes
				var benv := exp(-st * 5.0) * minf(st / 0.01, 1.0)
				var bs := sin(TAU * bass_f * tg) + 0.5 * sin(TAU * bass_f * 2.0 * tg) + 0.25 * sin(TAU * bass_f * 3.0 * tg)
				lp_bass = lp_bass * 0.6 + bs * 0.4
				v += lp_bass * 0.22 * benv * float(sec["bass"])
			if sec.has("arp"):
				var ai := int(t / step) % 16
				var at := fmod(t, step)
				var af := _hz(r + 24.0 + float(tones[arp_pat[ai]]))
				var sq := sin(TAU * af * tg) + 0.33 * sin(TAU * af * 3.0 * tg) + 0.2 * sin(TAU * af * 5.0 * tg)
				v += sq * 0.06 * exp(-at * 14.0) * float(sec["arp"])
			if sec.has("lead"):
				var li := int(t / beat) % 4 + (b % 2) * 4
				var lt := fmod(t, beat)
				var lf := _hz(root + 24.0 + float(lead_notes[li]))
				var vib := 1.0 + 0.004 * sin(TAU * 5.5 * tg)
				var ld := sin(TAU * lf * vib * tg) + 0.3 * sin(TAU * lf * 2.0 * vib * tg)
				v += ld * 0.07 * minf(lt / 0.03, 1.0) * exp(-lt * 2.2) * float(sec["lead"])
			out[i] += v
	# --- master: soft clip, gentle fade at the edges so sections join without clicks.
	var g := float(tr.get("gain", 0.5))
	var edge := int(0.01 * RATE)
	for i in n:
		var e := 1.0
		if i < edge:
			e = float(i) / edge
		elif i > n - edge:
			e = float(n - i) / edge
		out[i] = tanh(out[i] * 1.2) * g * e
	return out


static func _add(out: PackedFloat32Array, src: PackedFloat32Array, at: int, gain: float) -> void:
	var m := mini(src.size(), out.size() - at)
	for i in m:
		out[at + i] += src[i] * gain


static func _kick() -> PackedFloat32Array:
	var n := int(0.32 * RATE)
	var d := PackedFloat32Array()
	d.resize(n)
	var ph := 0.0
	for i in n:
		var t := float(i) / RATE
		var f := 48.0 + 70.0 * exp(-t * 28.0)
		ph += TAU * f / RATE
		d[i] = sin(ph) * exp(-t * 9.0)
	return d


static func _snare(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var n := int(0.2 * RATE)
	var d := PackedFloat32Array()
	d.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		var x := rng.randf_range(-1.0, 1.0)
		lp = lp * 0.55 + x * 0.45
		d[i] = (x - lp) * exp(-t * 18.0) + 0.5 * sin(TAU * 190.0 * t) * exp(-t * 25.0)
	return d


static func _hat(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var n := int(0.05 * RATE)
	var d := PackedFloat32Array()
	d.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		var x := rng.randf_range(-1.0, 1.0)
		lp = lp * 0.3 + x * 0.7
		d[i] = (x - lp) * exp(-t * 70.0)
	return d
