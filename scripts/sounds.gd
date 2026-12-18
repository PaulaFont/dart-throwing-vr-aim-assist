# scripts/sounds.gd  (Autoload "Sounds")
# Background music and dart sounds, driven by the Events signals, so every scene gets them
# without changes:
#   - music: a 5 min piece of the lofi bar track, looped with a crossfade so the seam
#     isn't heard;
#   - release: a soft whoosh from the dart, sped up or slowed down to last about as long
#     as the flight;
#   - board hit: one of 5 recorded hits, never the same one twice in a row, slightly
#     varied pitch;
#   - bullseye (inner ring): a short chime on top of the hit;
#   - miss (floor / wall): the hit sound lower and quieter, like a dull thud;
#   - easter egg: a dart that sticks in the PosterPeyman poster (Paintings/PosterPeyman, found in
#     any scene that has it) makes Peyman say ouch instead of the thud.
# Volumes are in dB, set below; Config.sound_on / Config.music_on switch them off.
extends Node

const MUSIC := preload("res://audio/music_lofi_bar.mp3")
const FLYING := preload("res://audio/dart_flying.mp3")
const BULLSEYE := preload("res://audio/bullseye.wav")
const HURT := preload("res://audio/peyman_hurt.mp3")
const HITS := [
	preload("res://audio/dart_hit_1.mp3"),
	preload("res://audio/dart_hit_2.mp3"),
	preload("res://audio/dart_hit_3.mp3"),
	preload("res://audio/dart_hit_4.mp3"),
	preload("res://audio/dart_hit_5.mp3"),
]

const MUSIC_DB := -16.0
const FLYING_DB := -20.0       # "very low"
const HIT_DB := 0.0
const BULLSEYE_DB := -8.0
const MISS_DB := -8.0
const HURT_DB := 0.0
const POSTER_BOX := Vector3(0.55, 0.9, 0.2)   # m, picture 0.45 x 0.8 plus frame, and the wall just behind
const CROSSFADE := 4.0         # s, music loop crossfade

var _music: Array[AudioStreamPlayer] = []
var _current := 0
var _fading := false
var _last_hit := -1
var _posters: Array[Node3D] = []


func _ready() -> void:
	for i in 2:
		var p := AudioStreamPlayer.new()
		p.stream = MUSIC
		p.volume_db = MUSIC_DB
		add_child(p)
		_music.append(p)
	Events.dart_released.connect(_on_released)
	Events.target_hit.connect(_on_hit)
	Events.dart_missed.connect(_on_missed)
	get_tree().node_added.connect(_on_node_added)
	for poster in get_tree().root.find_children("PosterPeyman", "Node3D", true, false):
		_on_node_added(poster)   # a scene that was already loaded (tests)
	if Config.music_on:
		_music[0].play()


func _process(_delta: float) -> void:
	var on := Config.music_on
	var now := _music[_current]
	if not on:
		for p in _music:
			p.stop()
		return
	if not now.playing and not _fading:
		now.play()
	# crossfade into the other player near the end of the piece
	var left := MUSIC.get_length() - now.get_playback_position()
	if not _fading and now.playing and left < CROSSFADE:
		_fading = true
		var next := _music[1 - _current]
		next.volume_db = -60.0
		next.play()
		var tw := create_tween().set_parallel()
		tw.tween_property(now, "volume_db", -60.0, CROSSFADE)
		tw.tween_property(next, "volume_db", MUSIC_DB, CROSSFADE)
		tw.chain().tween_callback(func():
			now.stop()
			now.volume_db = MUSIC_DB
			_current = 1 - _current
			_fading = false)


func _on_released(p0: Vector3, _v_raw: Vector3, v: Vector3, _p_pred, _p_assisted, _assisted) -> void:
	if not Config.sound_on or v.length() < 1.0:
		return   # a drop, not a throw
	# roughly how long the dart will fly: distance to the board plane / speed towards it
	var xf := Config.target_xform
	var normal := xf.basis.z.normalized()
	var towards := -v.dot(normal)
	var flight := 0.3
	if towards > 0.5:
		flight = clampf((p0 - xf.origin).dot(normal) / towards, 0.15, 1.0)
	var pitch := clampf(FLYING.get_length() / flight, 0.6, 1.6)
	_play_at(FLYING, p0, FLYING_DB, pitch)


func _on_hit(hit_pos: Vector3, _r: float, zone: int, _points: int) -> void:
	if not Config.sound_on:
		return
	_play_at(_next_hit(), hit_pos, HIT_DB, randf_range(0.95, 1.05))
	if zone == 0:
		_play_at(BULLSEYE, hit_pos, BULLSEYE_DB, 1.0)


func _on_missed(pos: Vector3, _reason: String) -> void:
	if not Config.sound_on:
		return
	if _on_poster(pos):
		_play_at(HURT, pos, HURT_DB, 1.0)   # stuck in PosterPeyman: Peyman says ouch
		return
	_play_at(_next_hit(), pos, MISS_DB, randf_range(0.6, 0.7))


func _on_node_added(node: Node) -> void:
	if node.name == "PosterPeyman" and node.get_parent() and node.get_parent().name == "Paintings":
		_posters.append(node)


## Is this point on the PosterPeyman poster (picture + frame, a little in front and behind)?
func _on_poster(pos: Vector3) -> bool:
	for poster in _posters:
		if is_instance_valid(poster):
			var local: Vector3 = poster.global_transform.affine_inverse() * pos
			if absf(local.x) <= POSTER_BOX.x / 2 and absf(local.y) <= POSTER_BOX.y / 2 and absf(local.z) <= POSTER_BOX.z / 2:
				return true
	return false


## A different hit sound each time (random, but never the same one twice in a row).
func _next_hit() -> AudioStream:
	var i := randi() % HITS.size()
	if i == _last_hit:
		i = (i + 1) % HITS.size()
	_last_hit = i
	return HITS[i]


func _play_at(stream: AudioStream, where: Vector3, db: float, pitch: float) -> void:
	var p := AudioStreamPlayer3D.new()
	p.stream = stream
	p.volume_db = db
	p.pitch_scale = pitch
	p.unit_size = 3.0   # still clearly heard at the throwing line (2.4 m)
	add_child(p)
	p.global_position = where
	p.finished.connect(p.queue_free)
	p.play()
