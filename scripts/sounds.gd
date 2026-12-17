class_name Sounds
extends Node
## Every sound is synthesised at start-up, so the game ships no audio files.

const RATE := 22050

var _thump: AudioStreamPlayer
var _splash: AudioStreamPlayer
var _wind: AudioStreamPlayer
var _water: AudioStreamPlayer
var _bird: AudioStreamPlayer
var _bird_timer := 4.0
var _fx := {}                      # name -> stream
var _pool: Array[AudioStreamPlayer] = []
var _next := 0


func _ready() -> void:
	_thump = _player(_noise(0.11, 0.12, 30.0, false), -8.0)
	_splash = _player(_noise(0.6, 0.45, 6.0, false), -9.0)
	_wind = _player(_noise(3.0, 0.03, 0.0, true), -20.0)
	_water = _player(_noise(3.0, 0.012, 0.0, true), -14.0)
	_bird = _player(_chirp(), -16.0)
	_wind.play()
	_fx = {
		"thud": _noise(0.22, 0.07, 15.0, false),      # dull knock on wood
		"crack": _crack(),                            # stone or splitting wood
		"dig": _noise(0.3, 0.16, 9.0, false),         # soil
		"crash": _noise(1.1, 0.05, 2.8, false),       # a tree comes down, a rock bursts
		"pick": _noise(0.07, 0.5, 45.0, false),
		"tick": _noise(0.06, 0.65, 60.0, false),
	}
	for i in 10:
		_pool.append(_player(null, -10.0))


func _player(stream: AudioStream, db: float) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.volume_db = db
	add_child(p)
	return p


static func _wav(data: PackedByteArray, loop: bool) -> AudioStreamWAV:
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = RATE
	s.data = data
	if loop:
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_end = data.size() / 2
	return s


## Low-passed noise; `smooth` near 0 sounds like wind, near 1 like a slap.
static func _noise(seconds: float, smooth: float, decay: float, loop: bool) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(seconds * 1000.0 + smooth * 77.0)
	var n := int(seconds * RATE)
	var data := PackedByteArray()
	data.resize(n * 2)
	var low := 0.0
	var gain := 0.55 / sqrt(smooth)
	for i in n:
		var t := float(i) / RATE
		low += (rng.randf_range(-1.0, 1.0) - low) * smooth
		var env := exp(-t * decay)
		if loop:
			env = 0.75 + 0.25 * sin(TAU * t / seconds)
			env *= minf(1.0, minf(t, seconds - t) * 20.0)
		data.encode_s16(i * 2, int(clampf(low * gain * env, -1.0, 1.0) * 30000.0))
	return _wav(data, loop)


static func _chirp() -> AudioStreamWAV:
	var n := int(0.5 * RATE)
	var data := PackedByteArray()
	data.resize(n * 2)
	var phase := 0.0
	for i in n:
		var t := float(i) / RATE
		var note := fmod(t, 0.17)
		phase += TAU * (2500.0 + 1100.0 * sin(note * 36.0)) / RATE
		var env := maxf(sin(PI * note / 0.11), 0.0) if note < 0.11 else 0.0
		data.encode_s16(i * 2, int(sin(phase) * env * 12000.0))
	return _wav(data, false)


## Short sound effects: `strength` 0..1 is the loudness, `pitch` the speed of playing.
func fx(kind: String, strength := 0.6, pitch := 1.0) -> void:
	var stream: AudioStream = _fx.get(kind)
	if stream == null or _pool.is_empty():
		return
	var p := _pool[_next]
	_next = (_next + 1) % _pool.size()
	p.stream = stream
	p.pitch_scale = pitch
	p.volume_db = -26.0 + 22.0 * clampf(strength, 0.0, 1.0)
	p.play()


static func _crack() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var n := int(0.3 * RATE)
	var data := PackedByteArray()
	data.resize(n * 2)
	var low := 0.0
	for i in n:
		var t := float(i) / RATE
		low += (rng.randf_range(-1.0, 1.0) - low) * 0.55
		var tone := sin(TAU * 190.0 * t) * exp(-t * 26.0)
		var env := exp(-t * 20.0)
		data.encode_s16(i * 2, int(clampf((low * env + tone * 0.6) * 0.8, -1.0, 1.0) * 30000.0))
	return _wav(data, false)


func hand(strength: float) -> void:
	_thump.pitch_scale = randf_range(0.8, 1.25)
	_thump.volume_db = -22.0 + 16.0 * strength
	_thump.play()


func splash() -> void:
	_splash.play()


func update(delta: float, underwater: bool, birds: bool) -> void:
	if underwater != _water.playing:
		if underwater:
			_water.play()
			_wind.stop()
		else:
			_water.stop()
			_wind.play()
	_bird_timer -= delta
	if _bird_timer <= 0.0:
		_bird_timer = randf_range(2.5, 9.0)
		if birds and not underwater:
			_bird.pitch_scale = randf_range(0.75, 1.3)
			_bird.play()
