class_name SpecialSounds
extends RefCounted
## Special weapons' shot sounds (DESIGN.md §6.9), synthesized in code as short 16-bit clips like the slot
## machine's (SlotSounds): each weapon's "sound" block, {wave: one of WAVES, pitch: Hz, end: the pitch it
## slides to (× pitch: under 1 falls, over 1 rises), length: seconds, noise: share of noise 0-1}. No two
## special weapons sound the same (SpecialWeapons.problems()). Made once per block and kept.

const RATE := 22050
const WAVES: Array[String] = ["sine", "square", "saw", "triangle", "noise", "fm"]
## How loud the clips are made (the Effects bus does the rest).
const VOLUME := 0.55

static var _cache := {}


## The clip for the sound block `sound` (made once).
static func clip(sound: Dictionary) -> AudioStreamWAV:
	var key := JSON.stringify(sound)
	if not _cache.has(key):
		_cache[key] = _stream(_make(sound))
	return _cache[key]


## The samples of sound block `sound` (for a clip made of several blocks: ChestLook.sound()).
static func samples(sound: Dictionary) -> PackedFloat32Array:
	return _make(sound)


## A clip of `samples` (16-bit, RATE).
static func wav(samples_in: PackedFloat32Array) -> AudioStreamWAV:
	return _stream(samples_in)


static func _make(sound: Dictionary) -> PackedFloat32Array:
	var seconds := clampf(PmcAi.number(sound, "length", 0.12), 0.02, 1.5)
	var pitch := clampf(PmcAi.number(sound, "pitch", 400.0), 20.0, 8000.0)
	var slide := clampf(PmcAi.number(sound, "end", 0.5), 0.05, 8.0)
	var noise := clampf(PmcAi.number(sound, "noise", 0.2), 0.0, 1.0)
	var wave := str(sound.get("wave", "square"))
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(JSON.stringify(sound))
	var out := PackedFloat32Array()
	var count := int(seconds * RATE)
	var phase := 0.0
	for i in count:
		var t := float(i) / RATE
		var share := t / seconds
		phase += pitch * pow(slide, share) / RATE
		var cycle := phase - floorf(phase)
		var tone := 0.0
		match wave:
			"sine":
				tone = sin(TAU * phase)
			"square":
				tone = 1.0 if cycle < 0.5 else -1.0
			"saw":
				tone = 2.0 * cycle - 1.0
			"triangle":
				tone = 1.0 - 4.0 * absf(cycle - 0.5)
			"fm":
				tone = sin(TAU * phase + 2.4 * sin(TAU * phase * 1.5))
			_:
				tone = rng.randf_range(-1.0, 1.0)
		var attack := minf(t / 0.004, 1.0)
		var decay := exp(-share * 4.5)
		out.append((tone * (1.0 - noise) + rng.randf_range(-1.0, 1.0) * noise) * attack * decay * VOLUME)
	return out


static func _stream(samples: PackedFloat32Array) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		bytes.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32000.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.stereo = false
	stream.data = bytes
	return stream
