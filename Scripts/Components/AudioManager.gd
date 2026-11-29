extends Node

@export var sfx_enabled: bool = true
@export var music_enabled: bool = true
@export var sfx_volume_db: float = -6.0
@export var music_volume_db: float = -12.0

# Gameplay sounds
@export var hit_sound: AudioStream
@export var death_sound: AudioStream
@export var jump_sound: AudioStream
@export var land_sound: AudioStream
@export var melee_attack_sound: AudioStream
@export var ranged_attack_sound: AudioStream
@export var team_swap_sound: AudioStream
@export var win_sound: AudioStream
@export var pickup_sound: AudioStream
@export var drop_sound: AudioStream
@export var music_sound: AudioStream

const KENNEY_DIR := "res://Assets/audio/sfx/kenney/"
const DEFAULT_MUSIC_PATH := "res://Assets/audio/music/Street-Chaos.ogg"

## Gameplay sound library — Kenney packs (CC0; Assets/audio/sfx/kenney/License.txt).
## Each event plays a random clip from its list; gain_db evens out the packs'
## loudness (measured RMS), pitch is the random pitch jitter around pitch_base
## (optional, default 1.0). An export set on the autoload overrides the
## library for that event. Gunshots stay on the project's own fire.mp3: the
## Kenney packs have no gun sounds.
const LIBRARY := {
	&"hit": {"clips": ["impactPunch_medium_000", "impactPunch_medium_001", "impactPunch_medium_002",
			"impactPunch_medium_003", "impactPunch_medium_004"], "gain_db": 2.0, "pitch": 0.1},
	# Crit: the heavy punches, pitched down a touch so they read as weightier
	# than a kill's (which layers the thump below).
	&"crit": {"clips": ["impactPunch_heavy_000", "impactPunch_heavy_001", "impactPunch_heavy_002",
			"impactPunch_heavy_003", "impactPunch_heavy_004"], "gain_db": 3.0, "pitch": 0.06, "pitch_base": 0.85},
	# A shot that hits a wall (or a target that can't take it): a quiet thud,
	# so "did I hit?" is never ambiguous.
	&"wall": {"clips": ["impactSoft_medium_000", "impactSoft_medium_001", "impactSoft_medium_002",
			"impactSoft_medium_003", "impactSoft_medium_004"], "gain_db": -9.0, "pitch": 0.1, "pitch_base": 1.2},
	&"death": {"clips": ["impactPunch_heavy_000", "impactPunch_heavy_001", "impactPunch_heavy_002",
			"impactPunch_heavy_003", "impactPunch_heavy_004"], "gain_db": 2.0, "pitch": 0.1},
	# Layered under every death: a low, soft thump (the "splat" body).
	&"death_thump": {"clips": ["impactSoft_medium_000", "impactSoft_medium_001", "impactSoft_medium_002",
			"impactSoft_medium_003", "impactSoft_medium_004"], "gain_db": 2.0, "pitch": 0.05, "pitch_base": 0.6},
	&"jump": {"clips": ["phaseJump1", "phaseJump2"], "gain_db": -6.0, "pitch": 0.05},
	&"land": {"clips": ["impactSoft_medium_000", "impactSoft_medium_001", "impactSoft_medium_002",
			"impactSoft_medium_003", "impactSoft_medium_004"], "gain_db": -8.0, "pitch": 0.1},
	&"melee": {"clips": ["knifeSlice", "knifeSlice2"], "gain_db": 0.0, "pitch": 0.08},
	&"ranged": {"clips": ["res://Assets/audio/vfx/fire.mp3"], "gain_db": 0.0, "pitch": 0.05},
	&"team_swap": {"clips": ["threeTone2"], "gain_db": -4.0, "pitch": 0.0},
	&"win": {"clips": ["jingles_PIZZI02"], "gain_db": 0.0, "pitch": 0.0},
	&"pickup": {"clips": ["drawKnife2", "drawKnife3"], "gain_db": 10.0, "pitch": 0.1},
	&"drop": {"clips": ["impactMetal_light_000", "impactMetal_light_001", "impactMetal_light_002",
			"impactMetal_light_003", "impactMetal_light_004"], "gain_db": -2.0, "pitch": 0.1},
	# Bow (plan B2): the draw is the blade-draw scrape pitched way down (a
	# creaking string); the release is the blade whoosh pitched up (a twang).
	&"bow_draw": {"clips": ["drawKnife2", "drawKnife3"], "gain_db": 4.0, "pitch": 0.04, "pitch_base": 0.6},
	&"bow_release": {"clips": ["knifeSlice", "knifeSlice2"], "gain_db": 2.0, "pitch": 0.06, "pitch_base": 1.4},
	# Hammer smash (plan B4): the heavy punch pitched way down (a ground slam).
	&"smash": {"clips": ["impactPunch_heavy_000", "impactPunch_heavy_001", "impactPunch_heavy_002",
			"impactPunch_heavy_003", "impactPunch_heavy_004"], "gain_db": 4.0, "pitch": 0.05, "pitch_base": 0.55},
	# A throw: the blade whoosh, pitched down (a heavier, slower swish).
	&"throw": {"clips": ["knifeSlice", "knifeSlice2"], "gain_db": 1.0, "pitch": 0.06, "pitch_base": 0.8},
	# A weapon wearing out: the metal clank pitched down and louder than a
	# drop, so it reads as a snap, not a clatter.
	&"weapon_break": {"clips": ["impactMetal_light_000", "impactMetal_light_001", "impactMetal_light_002",
			"impactMetal_light_003", "impactMetal_light_004"], "gain_db": 3.0, "pitch": 0.05, "pitch_base": 0.7},
}

## event -> Array[AudioStream] (the library clips, loaded once).
var _library_clips: Dictionary = {}

## Hit-type impacts (hit / crit / wall) sounding at once. An 8-actor brawl
## used to stack a new player per hit; past the cap an AI-only hit is
## skipped and a player-involved one steals the oldest voice.
const MAX_HIT_VOICES := 4
## AI-vs-AI impacts play this much quieter than the player's own fights.
const AI_HIT_GAIN_DB := -6.0
var _hit_voices: Array[AudioStreamPlayer] = []

# UI sounds
@export var ui_click_sound: AudioStream
@export var ui_hover_sound: AudioStream
@export var ui_toggle_sound: AudioStream
@export var ui_touch_sound: AudioStream

var _sfx_bus: int = 0
var _music_bus: int = 0

func _ready() -> void:
	_load_default_ui_sounds()
	_load_default_gameplay_sounds()
	_setup_audio_buses()
	_start_default_music()

func _load_default_ui_sounds() -> void:
	if not ui_click_sound:
		ui_click_sound = load("res://Assets/ui/Sounds/click-a.ogg")
	if not ui_hover_sound:
		ui_hover_sound = load("res://Assets/ui/Sounds/click-b.ogg")
	if not ui_toggle_sound:
		ui_toggle_sound = load("res://Assets/ui/Sounds/switch-a.ogg")
	if not ui_touch_sound:
		ui_touch_sound = load("res://Assets/ui/Sounds/tap-a.ogg")

## Load every library clip once. A clip name without a path lives in KENNEY_DIR.
func _load_default_gameplay_sounds() -> void:
	for event in LIBRARY:
		var clips: Array[AudioStream] = []
		for clip_name: String in LIBRARY[event]["clips"]:
			var path := clip_name if clip_name.begins_with("res://") else KENNEY_DIR + clip_name + ".ogg"
			var clip := load(path) as AudioStream
			if clip:
				clips.append(clip)
			else:
				push_warning("AudioManager: missing sound '%s'" % path)
		_library_clips[event] = clips

## One gameplay event: the export override if set, else a random library clip
## with the event's gain and pitch jitter. extra_db stacks on the gain.
## Returns the player (null when muted or the event has no clip).
func _play_event(event: StringName, override: AudioStream, extra_db: float = 0.0) -> AudioStreamPlayer:
	var entry: Dictionary = LIBRARY[event]
	var pitch_base: float = entry.get("pitch_base", 1.0)
	if override:
		return play_sfx(override, entry["pitch"], extra_db, pitch_base)
	var clips: Array = _library_clips.get(event, [])
	if clips.is_empty():
		return null
	return play_sfx(clips[randi() % clips.size()], entry["pitch"], entry["gain_db"] + extra_db, pitch_base)

## For probes: every library event resolved to at least one clip.
func get_library_clip_count(event: StringName) -> int:
	return (_library_clips.get(event, []) as Array).size()

func play_sfx(stream: AudioStream, pitch_random: float = 0.0, volume_db: float = 0.0,
		pitch_base: float = 1.0) -> AudioStreamPlayer:
	if not sfx_enabled or not stream:
		return null

	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.volume_db = volume_db
	player.bus = AudioServer.get_bus_name(_sfx_bus)
	player.pitch_scale = pitch_base
	if pitch_random > 0.0:
		player.pitch_scale = pitch_base + randf_range(-pitch_random, pitch_random)
	player.finished.connect(func() -> void: player.queue_free())
	add_child(player)
	player.play()
	return player

## A hit-type impact through the voice cap (see MAX_HIT_VOICES).
func _play_hit_voice(event: StringName, override: AudioStream, involves_player: bool) -> AudioStreamPlayer:
	_prune_hit_voices()
	if _hit_voices.size() >= MAX_HIT_VOICES:
		if not involves_player:
			return null
		var oldest: AudioStreamPlayer = _hit_voices.pop_front()
		oldest.stop()
		oldest.queue_free()
	var player := _play_event(event, override, 0.0 if involves_player else AI_HIT_GAIN_DB)
	if player:
		_hit_voices.append(player)
	return player

func _prune_hit_voices() -> void:
	for i in range(_hit_voices.size() - 1, -1, -1):
		var p = _hit_voices[i]
		if not is_instance_valid(p) or p.is_queued_for_deletion() or not p.playing:
			_hit_voices.remove_at(i)

## For probes: the hit-type voices sounding now.
func get_hit_voices() -> Array[AudioStreamPlayer]:
	_prune_hit_voices()
	return _hit_voices

func play_music(stream: AudioStream) -> void:
	if not music_enabled or not stream:
		return

	_stop_music()
	var player := AudioStreamPlayer.new()
	player.name = "MusicPlayer"
	player.stream = stream
	player.bus = AudioServer.get_bus_name(_music_bus)
	player.autoplay = true
	# Safety net: if the stream cannot loop internally, keep it playing anyway.
	player.finished.connect(player.play)
	add_child(player)

## Play the default background music everywhere (menu + arena).
func _start_default_music() -> void:
	if music_sound == null:
		music_sound = load(DEFAULT_MUSIC_PATH)
		if music_sound is AudioStreamOggVorbis and "loop" in music_sound:
			music_sound.loop = true
	play_music(music_sound)

func stop_music() -> void:
	_stop_music()

## A landed hit (HitFeel.on_hit). A crit plays the heavier crit set; an
## AI-vs-AI hit plays AI_HIT_GAIN_DB quieter. Capped at MAX_HIT_VOICES.
func play_hit(is_critical: bool = false, involves_player: bool = true) -> void:
	if is_critical:
		_play_hit_voice(&"crit", null, involves_player)
	else:
		_play_hit_voice(&"hit", hit_sound, involves_player)

## A shot that struck a wall, or a target that couldn't take damage.
func play_wall_hit(involves_player: bool = true) -> void:
	_play_hit_voice(&"wall", null, involves_player)

## A death: the heavy punch over a low thump.
func play_death() -> void:
	_play_event(&"death", death_sound)
	if death_sound == null:
		_play_event(&"death_thump", null)

func play_jump() -> void:
	_play_event(&"jump", jump_sound)

func play_land() -> void:
	_play_event(&"land", land_sound)

func play_melee_attack() -> void:
	_play_event(&"melee", melee_attack_sound)

func play_ranged_fire() -> void:
	_play_event(&"ranged", ranged_attack_sound)

func play_team_swap() -> void:
	_play_event(&"team_swap", team_swap_sound)

func play_win() -> void:
	_play_event(&"win", win_sound)

func play_pickup() -> void:
	_play_event(&"pickup", pickup_sound)

func play_drop() -> void:
	_play_event(&"drop", drop_sound)

## The Hammer's smash hits the ground.
func play_smash() -> void:
	_play_event(&"smash", null)

## The Bow starts a draw / looses an arrow.
func play_bow_draw() -> void:
	_play_event(&"bow_draw", null)

func play_bow_release() -> void:
	_play_event(&"bow_release", null)

## A weapon thrown (Drop_Weapon).
func play_throw() -> void:
	_play_event(&"throw", null)

## A weapon wore out and shattered. AI-only breaks play AI_HIT_GAIN_DB quieter.
func play_weapon_break(involves_player: bool = true) -> void:
	_play_event(&"weapon_break", null, 0.0 if involves_player else AI_HIT_GAIN_DB)

func play_ui_click() -> void:
	play_sfx(ui_click_sound, 0.0)

func play_ui_hover() -> void:
	play_sfx(ui_hover_sound, 0.0)

func play_ui_toggle() -> void:
	play_sfx(ui_toggle_sound, 0.0)

func play_ui_touch() -> void:
	play_sfx(ui_touch_sound, 0.0)

func _stop_music() -> void:
	var existing := get_node_or_null("MusicPlayer") as AudioStreamPlayer
	if existing:
		existing.stop()
		existing.queue_free()

func set_sfx_volume_db(value_db: float) -> void:
	sfx_volume_db = value_db
	AudioServer.set_bus_volume_db(_sfx_bus, value_db)

func set_music_volume_db(value_db: float) -> void:
	music_volume_db = value_db
	AudioServer.set_bus_volume_db(_music_bus, value_db)

func set_sfx_enabled(enabled: bool) -> void:
	sfx_enabled = enabled

func set_music_enabled(enabled: bool) -> void:
	music_enabled = enabled
	if not enabled:
		_stop_music()
	elif get_node_or_null("MusicPlayer") == null:
		_start_default_music()

func _setup_audio_buses() -> void:
	var master_name := AudioServer.get_bus_name(0)

	_sfx_bus = AudioServer.get_bus_index("SFX")
	if _sfx_bus < 0:
		AudioServer.add_bus()
		_sfx_bus = AudioServer.bus_count - 1
		AudioServer.set_bus_name(_sfx_bus, "SFX")
	AudioServer.set_bus_volume_db(_sfx_bus, sfx_volume_db)
	AudioServer.set_bus_send(_sfx_bus, master_name)

	_music_bus = AudioServer.get_bus_index("Music")
	if _music_bus < 0:
		AudioServer.add_bus()
		_music_bus = AudioServer.bus_count - 1
		AudioServer.set_bus_name(_music_bus, "Music")
	AudioServer.set_bus_volume_db(_music_bus, music_volume_db)
	AudioServer.set_bus_send(_music_bus, master_name)
