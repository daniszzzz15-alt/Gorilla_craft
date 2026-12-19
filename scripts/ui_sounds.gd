class_name UiSounds
extends Node
## Menu sounds, synthesised at start-up like the rest of the game: soft ticks, clicks and a slow ambient pad.

const RATE := 22050
static var _cache := {}

var _pool: Array[AudioStreamPlayer] = []
var _next := 0
var _pad: AudioStreamPlayer
var _pad_task := -1
var _pad_wanted := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)
	for i in 6:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_pool.append(p)


## kind: tick (hover), click, back, confirm, whoosh, error
func play(kind: String, volume := 0.7) -> void:
	var s := _stream(kind)
	if s == null or _pool.is_empty():
		return
	var p := _pool[_next]
	_next = (_next + 1) % _pool.size()
	p.stream = s
	p.volume_db = -24.0 + 18.0 * clampf(volume, 0.0, 1.0)
	p.play()


## A slow, warm chord that loops; plays under the menu only. It is synthesised on a worker thread the
## first time, so that the splash screen does not stutter.
func start_pad() -> void:
	_pad_wanted = true
	if _pad != null or _pad_task >= 0:
		return
	if _cache.has("pad"):
		_play_pad()
	else:
		_pad_task = WorkerThreadPool.add_task(func() -> void: _pad_result = _pad_stream())
		set_process(true)


func stop_pad() -> void:
	_pad_wanted = false
	if _pad != null:
		_pad.stop()
		_pad.queue_free()
		_pad = null


var _pad_result: AudioStreamWAV


func _process(_delta: float) -> void:
	if _pad_task >= 0 and WorkerThreadPool.is_task_completed(_pad_task):
		WorkerThreadPool.wait_for_task_completion(_pad_task)
		_pad_task = -1
		_cache["pad"] = _pad_result
		set_process(false)
		if _pad_wanted:
			_play_pad()


func _exit_tree() -> void:
	if _pad_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_pad_task)
		_pad_task = -1


func _play_pad() -> void:
	if _pad != null:
		return
	_pad = AudioStreamPlayer.new()
	_pad.stream = _cache["pad"]
	_pad.volume_db = -22.0
	add_child(_pad)
	_pad.play()


static func _stream(kind: String) -> AudioStreamWAV:
	if _cache.has(kind):
		return _cache[kind]
	var s: AudioStreamWAV
	match kind:
		"tick":
			s = _tone([1900.0], 0.035, 90.0, 0.35)
		"click":
			s = _tone([620.0, 930.0], 0.09, 38.0, 0.5)
		"back":
			s = _tone([520.0, 390.0], 0.11, 30.0, 0.45)
		"confirm":
			s = _tone([523.0, 659.0, 784.0], 0.34, 9.0, 0.4)
		"whoosh":
			s = _whoosh()
		"error":
			s = _tone([190.0, 160.0], 0.18, 18.0, 0.5)
	_cache[kind] = s
	return s


static func _wav(data: PackedByteArray, loop := false, rate := RATE) -> AudioStreamWAV:
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = rate
	s.data = data
	if loop:
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_end = data.size() / 2
	return s


## A few sine partials with a fast decay (a bell-like blip).
static func _tone(freqs: Array, seconds: float, decay: float, gain: float) -> AudioStreamWAV:
	var n := int(seconds * RATE)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var t := float(i) / RATE
		var v := 0.0
		for k in freqs.size():
			var delay := k * seconds * 0.18 if freqs.size() > 2 else 0.0
			if t >= delay:
				v += sin(TAU * float(freqs[k]) * (t - delay)) * exp(-(t - delay) * decay)
		v *= gain / maxf(1.0, sqrt(freqs.size()))
		v *= minf(1.0, t * 400.0)
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 28000.0))
	return _wav(data)


static func _whoosh() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var n := int(0.5 * RATE)
	var data := PackedByteArray()
	data.resize(n * 2)
	var low := 0.0
	for i in n:
		var t := float(i) / RATE
		var k := 0.04 + 0.5 * sin(PI * t / 0.5)
		low += (rng.randf_range(-1.0, 1.0) - low) * clampf(k, 0.02, 0.5)
		var env := sin(PI * t / 0.5)
		data.encode_s16(i * 2, int(clampf(low * env * 1.8, -1.0, 1.0) * 14000.0))
	return _wav(data)


## 8 seconds of slow chords (A minor 9) with a gentle swell; the loop is seamless because every
## partial completes whole cycles in the length of the loop. Low sample rate: it is a soft pad.
static func _pad_stream() -> AudioStreamWAV:
	const PAD_RATE := 11025
	const SECONDS := 8.0
	var n := int(SECONDS * PAD_RATE)
	var data := PackedByteArray()
	data.resize(n * 2)
	var base := [110.0, 164.81, 220.0, 261.63, 329.63, 493.88]
	var cycles := []
	for f in base:
		cycles.append(roundf(f * SECONDS) / SECONDS)
	for i in n:
		var t := float(i) / PAD_RATE
		var v := 0.0
		for k in cycles.size():
			var f: float = cycles[k]
			var swell := 0.55 + 0.45 * sin(TAU * (t / SECONDS * (1.0 + k % 3) + k * 0.31))
			v += sin(TAU * f * t) * 0.5 * swell + sin(TAU * f * 2.0 * t) * 0.12 * swell
		v *= 0.11
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 26000.0))
	return _wav(data, true, PAD_RATE)
