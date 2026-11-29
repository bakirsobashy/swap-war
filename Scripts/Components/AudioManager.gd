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

## Music (full-game plan 6.3.8): Eric Matyas, www.soundimage.org (credited on
## the Credits panel). The menus have their own track and every arena names
## its own in ArenaDatabase ("music"); play_track crossfades between them and
## never restarts the track already playing (Play Again keeps the music).
const MENU_MUSIC_PATH := "res://Assets/audio/music/Pixel-City-Cruising.ogg"
## An arena with no track of its own plays this one.
const DEFAULT_MUSIC_PATH := "res://Assets/audio/music/Street-Chaos.ogg"
const MUSIC_FADE_SECONDS := 0.8
## Where a fade starts / ends (effectively silent).
const MUSIC_SILENT_DB := -40.0
## The swap jingle ducks the music (plan 5.6): down by MUSIC_DUCK_DB at once,
## held for MUSIC_DUCK_HOLD, then eased back over MUSIC_DUCK_RELEASE. Applied
## by an Amplify effect on the Music bus, so it never fights the player's
## volume setting (the bus volume) or a crossfade (the player volume).
const MUSIC_DUCK_DB := -9.0
const MUSIC_DUCK_HOLD := 0.35
const MUSIC_DUCK_RELEASE := 0.6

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

## The track the current screen wants (kept while music is off, so turning it
## back on resumes the right one), the player sounding it, and the duck.
var _track_path: String = ""
var _music_player: AudioStreamPlayer = null
var _duck: AudioEffectAmplify = null
var _duck_tween: Tween = null

func _ready() -> void:
	_load_default_ui_sounds()
	_load_default_gameplay_sounds()
	_setup_audio_buses()
	# No music here: the main menu asks for its track, and ArenaManager for
	# the arena's, as each scene starts.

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

## Play `stream` as the music now (no fade). Prefer play_track for the game's
## own tracks; this stays for one-off streams (and the music_sound export).
func play_music(stream: AudioStream) -> void:
	if not music_enabled or not stream:
		return
	_stop_music()
	_music_player = _new_music_player(stream, 0.0)

## The menus' track (MainMenu calls this on open).
func play_menu_music() -> void:
	play_track(MENU_MUSIC_PATH)

## The arena's own track from ArenaDatabase (ArenaManager calls this at every
## match start; Play Again asks for the same track and keeps it going).
func play_arena_music(arena_path: String) -> void:
	var path := ArenaDatabase.get_music_for_path(arena_path)
	play_track(path if not path.is_empty() else DEFAULT_MUSIC_PATH)

## Crossfade to the track at `path`: the old one fades out while the new one
## fades in. Asking for the track already playing does nothing. With music off
## it only remembers the track, so turning music on starts the right one.
func play_track(path: String) -> void:
	if music_sound:
		path = music_sound.resource_path    # an export override wins
	if path == _track_path and is_instance_valid(_music_player) and _music_player.playing:
		return
	_track_path = path
	if not music_enabled:
		return
	var stream := _load_looping(path)
	if stream == null:
		return
	_fade_out_music()
	_music_player = _new_music_player(stream, MUSIC_SILENT_DB)
	_fade(_music_player, 0.0, false)

## For probes: the track the current screen wants, and the player sounding it.
func get_track_path() -> String:
	return _track_path

func get_music_player() -> AudioStreamPlayer:
	return _music_player if is_instance_valid(_music_player) else null

## For probes: the swap duck's current gain on the Music bus (0 = none).
func get_music_duck_db() -> float:
	return _duck.volume_db if _duck else 0.0

## Dip the music under the swap jingle, then ease it back.
func duck_music() -> void:
	if _duck == null:
		return
	if _duck_tween and _duck_tween.is_valid():
		_duck_tween.kill()
	_duck.volume_db = MUSIC_DUCK_DB
	_duck_tween = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_duck_tween.tween_interval(MUSIC_DUCK_HOLD)
	_duck_tween.tween_property(_duck, "volume_db", 0.0, MUSIC_DUCK_RELEASE) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)

func stop_music() -> void:
	_stop_music()

func _new_music_player(stream: AudioStream, volume_db: float) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.name = "MusicPlayer"
	player.stream = stream
	player.volume_db = volume_db
	player.bus = AudioServer.get_bus_name(_music_bus)
	# Safety net: if the stream cannot loop internally, keep it playing anyway.
	player.finished.connect(player.play)
	add_child(player, true)
	player.play()
	return player

static func _load_looping(path: String) -> AudioStream:
	var stream := load(path) as AudioStream
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	return stream

## Fade `player` to `to_db` over MUSIC_FADE_SECONDS (on the real clock, also
## while paused); `free_after` frees it at the end.
func _fade(player: AudioStreamPlayer, to_db: float, free_after: bool) -> void:
	var t := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	t.tween_property(player, "volume_db", to_db, MUSIC_FADE_SECONDS) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT if not free_after else Tween.EASE_IN)
	if free_after:
		t.tween_callback(player.queue_free)

func _fade_out_music() -> void:
	if is_instance_valid(_music_player):
		var old := _music_player
		old.name = "MusicFadingOut"
		_fade(old, MUSIC_SILENT_DB, true)
	_music_player = null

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

## The swap jingle, with the music ducked under it.
func play_team_swap() -> void:
	_play_event(&"team_swap", team_swap_sound)
	duck_music()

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
	for child in get_children():
		if child is AudioStreamPlayer and String(child.name).begins_with("Music"):
			child.stop()
			child.queue_free()
	_music_player = null

func set_sfx_volume_db(value_db: float) -> void:
	sfx_volume_db = value_db
	AudioServer.set_bus_volume_db(_sfx_bus, value_db)

func set_music_volume_db(value_db: float) -> void:
	music_volume_db = value_db
	AudioServer.set_bus_volume_db(_music_bus, value_db)

func set_sfx_enabled(enabled: bool) -> void:
	sfx_enabled = enabled

## Off stops the music; back on starts the track the current screen wants.
func set_music_enabled(enabled: bool) -> void:
	music_enabled = enabled
	if not enabled:
		_stop_music()
	elif not is_instance_valid(_music_player) and not _track_path.is_empty():
		var path := _track_path
		_track_path = ""
		play_track(path)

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
	# The swap duck (duck_music) lives on the Music bus as its own gain stage.
	for i in AudioServer.get_bus_effect_count(_music_bus):
		var fx := AudioServer.get_bus_effect(_music_bus, i)
		if fx is AudioEffectAmplify:
			_duck = fx
	if _duck == null:
		_duck = AudioEffectAmplify.new()
		AudioServer.add_bus_effect(_music_bus, _duck)
