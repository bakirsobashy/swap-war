extends SceneTree

## Headless probe for AudioManager's gameplay sound library (Kenney CC0 packs).
## Verifies:
##   1. every LIBRARY event resolves to at least one loaded clip
##   2. no gameplay clip runs long (the win jingle is the longest by design)
##   3. every play_* entry point plays without script errors
##   4. hit voices (hit-and-kill-feel phase 3): the player's hit at the hit
##      gain, AI-vs-AI hits quieter, crits from the heavier set, walls their
##      own quieter thud, at most MAX_HIT_VOICES at once (the player's hit
##      steals the oldest), a death layers two sounds
##
## Probe discipline: runtime node-path access to the autoload, untyped vars.

const MAX_SFX_SECONDS := 1.0
const MAX_JINGLE_SECONDS := 2.5

var _fails: int = 0

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var audio = root.get_node_or_null("/root/AudioManager")
	if audio == null:
		_check(false, "AudioManager autoload present")
		quit(1)
		return

	for event in audio.LIBRARY:
		var count: int = audio.get_library_clip_count(event)
		_check(count == audio.LIBRARY[event]["clips"].size(),
				"%s: all %d clip(s) load" % [event, audio.LIBRARY[event]["clips"].size()])
		# The win jingle is long by design; the project's own fire.mp3 (guns —
		# no Kenney equivalent) is padded to 2 s with silence.
		var limit := MAX_JINGLE_SECONDS if event in [&"win", &"ranged"] else MAX_SFX_SECONDS
		for clip in audio._library_clips[event]:
			if clip.get_length() > limit:
				_check(false, "%s: clip %s is %.2fs (> %.1fs)" % [event, clip.resource_path.get_file(), clip.get_length(), limit])

	# The user's settings file may have sound muted: force it on for the
	# voice checks (a property, never the persisting setter), restore after.
	var sfx_was: bool = audio.sfx_enabled
	audio.sfx_enabled = true
	for method in ["play_hit", "play_wall_hit", "play_death", "play_jump", "play_land", "play_melee_attack",
			"play_ranged_fire", "play_team_swap", "play_win", "play_pickup", "play_drop", "play_weapon_break", "play_throw", "play_bow_draw", "play_bow_release", "play_smash"]:
		audio.call(method)
	await process_frame
	_check(true, "every play_* entry point ran")

	# --- phase 3: hit voices (hit-and-kill-feel plan §6) ---
	var lib = audio.LIBRARY
	_clear_voices(audio)
	audio.play_hit(false, true)
	var v = audio.get_hit_voices()
	_check(v.size() == 1 and is_equal_approx(v[0].volume_db, lib[&"hit"]["gain_db"]),
			"the player's hit plays at the hit gain")
	_clear_voices(audio)
	audio.play_hit(false, false)
	v = audio.get_hit_voices()
	_check(v.size() == 1 and is_equal_approx(v[0].volume_db, lib[&"hit"]["gain_db"] + audio.AI_HIT_GAIN_DB),
			"an AI-vs-AI hit plays %.0f dB quieter" % -audio.AI_HIT_GAIN_DB)
	_clear_voices(audio)
	audio.play_hit(true, true)
	v = audio.get_hit_voices()
	_check(v.size() == 1 and audio._library_clips[&"crit"].has(v[0].stream)
			and absf(v[0].pitch_scale - lib[&"crit"]["pitch_base"]) <= lib[&"crit"]["pitch"] + 0.001,
			"a crit plays the heavier crit set, pitched down")
	_clear_voices(audio)
	audio.play_wall_hit(true)
	v = audio.get_hit_voices()
	_check(v.size() == 1 and audio._library_clips[&"wall"].has(v[0].stream)
			and v[0].volume_db < lib[&"hit"]["gain_db"] - 6.0,
			"a wall impact plays its own quieter thud")
	_clear_voices(audio)
	for i in 10:
		audio.play_hit(false, false)
	v = audio.get_hit_voices()
	_check(v.size() == audio.MAX_HIT_VOICES, "10 AI hits at once are capped at %d voices (got %d)" % [audio.MAX_HIT_VOICES, v.size()])
	var oldest = v[0] if v.size() > 0 else null
	audio.play_hit(false, true)
	v = audio.get_hit_voices()
	_check(v.size() == audio.MAX_HIT_VOICES and not v.has(oldest)
			and is_equal_approx(v[v.size() - 1].volume_db, lib[&"hit"]["gain_db"]),
			"at the cap, the player's hit steals the oldest voice")
	_clear_voices(audio)

	var before := _player_count(audio)
	audio.play_death()
	_check(_player_count(audio) == before + 2, "a death layers the punch over the low thump")
	audio.sfx_enabled = sfx_was

	var verdict := "ALL PASS"
	if _fails > 0:
		verdict = "%d FAILURES" % _fails
	print(verdict)
	quit(1 if _fails > 0 else 0)

func _clear_voices(audio) -> void:
	for p in audio.get_hit_voices():
		p.stop()
		p.queue_free()
	audio.get_hit_voices()   # prunes the stopped ones

func _player_count(audio) -> int:
	var n := 0
	for c in audio.get_children():
		# Music players (MusicPlayer, a crossfade's MusicFadingOut) aren't SFX.
		if c is AudioStreamPlayer and not c.is_queued_for_deletion() and not String(c.name).begins_with("Music"):
			n += 1
	return n

func _check(ok: bool, what: String) -> void:
	var verdict := "FAIL"
	if ok:
		verdict = "PASS"
	print("%s: %s" % [verdict, what])
	if not ok:
		_fails += 1
