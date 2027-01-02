extends SceneTree

## Music and credits (full-game plan 6.3.8 + 6.4.13).
##
##   A. Nothing plays before a scene asks (no boot track).
##   B. The main menu plays the menu track, looping.
##   C. Every arena has a track that loads, never the menu's, and every match
##      track is used (there are three, so arenas share them).
##   D. A match crossfades to the arena's track: the menu's fades out and is
##      freed, the new one fades in to full; Play Again keeps the same track
##      playing (same player, not restarted).
##   E. The swap jingle ducks the music by MUSIC_DUCK_DB and it comes back to
##      exactly 0 dB; a real timed swap ducks too.
##   F. Music off stops it; back on resumes the current screen's track, also
##      when the screen changed while it was off.
##   G. Credits: the main screen's "credits" link opens the card, which names
##      the developer, Kenney, Eric Matyas / soundimage.org, both fonts and
##      their licence, and carries the Godot licence and its third-party
##      notices; arrow keys scroll it; Esc goes back. Back on the menu, the
##      menu track returns.
##
## `-s` discipline: runtime load() only, untyped game objects, autoloads via
## /root. AudioManager's own setters don't persist (SettingsManager's do).

var _fails := 0
var audio = null
var tm = null
var am = null

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	audio = root.get_node_or_null("/root/AudioManager")
	tm = root.get_node_or_null("/root/TeamManager")
	am = root.get_node_or_null("/root/ArenaManager")
	var settings = root.get_node_or_null("/root/SettingsManager")
	_check(audio != null and tm != null and am != null and settings != null, "autoloads present")
	if audio == null or tm == null or am == null or settings == null:
		quit(1)
		return
	settings.ai_count = 1
	settings.win_mode = 0
	var music_was: bool = audio.music_enabled
	var sfx_was: bool = audio.sfx_enabled
	audio.sfx_enabled = false
	audio.music_enabled = true
	await _probe()
	audio.music_enabled = music_was
	audio.sfx_enabled = sfx_was
	var verdict := "ALL PASS"
	if _fails > 0:
		verdict = "%d FAILURES" % _fails
	print("\n=== music_credits_probe: %s ===" % verdict)
	quit(1 if _fails > 0 else 0)

func _check(ok: bool, what: String) -> void:
	print("  %s: %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		_fails += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _real(seconds: float) -> void:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < end:
		await process_frame

func _music_children() -> Array:
	var out: Array = []
	for c in audio.get_children():
		if c is AudioStreamPlayer and String(c.name).begins_with("Music") and not c.is_queued_for_deletion():
			out.append(c)
	return out

func _key(code: int) -> void:
	for pressed in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.pressed = pressed
		Input.parse_input_event(e)

func _probe() -> void:
	print("\n=== A/B: menu music ===")
	_check(audio.get_track_path() == "" and _music_children().is_empty(), "A: nothing plays before a scene asks")
	change_scene_to_file("res://Scenes/UI/MainMenu.tscn")
	await _frames(4)
	var menu_player = audio.get_music_player()
	_check(audio.get_track_path() == audio.MENU_MUSIC_PATH and menu_player != null and menu_player.playing,
			"B: the main menu plays the menu track (%s)" % audio.get_track_path())
	_check(menu_player != null and menu_player.stream is AudioStreamOggVorbis and menu_player.stream.loop,
			"B: and it loops")

	print("\n=== C: arena tracks ===")
	var arenas = load("res://Scripts/Arena/ArenaDatabase.gd")
	var seen := {}
	var all_ok := true
	for entry in arenas.ARENAS:
		var path: String = arenas.get_music_for_path(entry["path"])
		all_ok = all_ok and not path.is_empty() and load(path) is AudioStream and path != audio.MENU_MUSIC_PATH
		seen[path] = true
	_check(all_ok, "C: every arena has a track that loads, none the menu's")
	var unused: Array = []
	for file in DirAccess.get_files_at("res://Assets/audio/music"):
		var track: String = "res://Assets/audio/music/" + file.trim_suffix(".import")
		if track.get_extension() == "ogg" and track != audio.MENU_MUSIC_PATH and not seen.has(track):
			unused.append(track.get_file())
	_check(unused.is_empty(), "C: every match track is used (%d of them) %s" % [seen.size(), unused])

	print("\n=== D: crossfade into a match ===")
	change_scene_to_file("res://Scenes/Arenas/ArenaPit.tscn")
	await _frames(6)
	tm._swap_timer.stop()
	var pit_track: String = arenas.get_music_for_path("res://Scenes/Arenas/ArenaPit.tscn")
	var match_player = audio.get_music_player()
	var fading_out: bool = is_instance_valid(menu_player) and String(menu_player.name) == "MusicFadingOut"
	_check(audio.get_track_path() == pit_track and match_player != null and match_player != menu_player,
			"D: the match plays its arena's track (%s)" % audio.get_track_path().get_file())
	_check(fading_out and match_player.volume_db < -1.0, "D: the menu track fades out while the new one fades in")
	await _real(audio.MUSIC_FADE_SECONDS + 0.4)
	_check(not is_instance_valid(menu_player) and is_equal_approx(match_player.volume_db, 0.0)
			and _music_children().size() == 1,
			"D: after the fade only the arena track is left, at full volume")
	am.restart_match()
	await _frames(6)
	tm._swap_timer.stop()
	_check(audio.get_music_player() == match_player and match_player.playing and is_equal_approx(match_player.volume_db, 0.0),
			"D: Play Again keeps the same track playing (no restart)")

	print("\n=== E: swap duck ===")
	audio.play_team_swap()
	var ducked: float = audio.get_music_duck_db()
	_check(is_equal_approx(ducked, audio.MUSIC_DUCK_DB), "E: the swap jingle ducks the music (%.1f dB)" % ducked)
	await _real(audio.MUSIC_DUCK_HOLD + audio.MUSIC_DUCK_RELEASE + 0.3)
	_check(audio.get_music_duck_db() == 0.0, "E: and it comes back to exactly 0 dB (%.2f)" % audio.get_music_duck_db())
	tm._on_swap_timeout()
	_check(audio.get_music_duck_db() < -1.0, "E: a real timed swap ducks too")
	await _real(audio.MUSIC_DUCK_HOLD + audio.MUSIC_DUCK_RELEASE + 0.3)
	tm._swap_timer.stop()

	print("\n=== F: music off / on ===")
	audio.set_music_enabled(false)
	await _frames(2)
	_check(_music_children().is_empty() and audio.get_music_player() == null, "F: music off stops it")
	audio.set_music_enabled(true)
	await _frames(2)
	var resumed = audio.get_music_player()
	_check(resumed != null and resumed.playing and audio.get_track_path() == pit_track,
			"F: back on resumes the arena's track")
	audio.set_music_enabled(false)
	audio.play_menu_music()           # the screen changes while music is off
	await _frames(2)
	var silent: bool = _music_children().is_empty()
	audio.set_music_enabled(true)
	await _frames(2)
	_check(silent and audio.get_track_path() == audio.MENU_MUSIC_PATH and audio.get_music_player() != null,
			"F: a track asked for while off starts when music comes back on")

	print("\n=== G: credits ===")
	change_scene_to_file("res://Scenes/UI/MainMenu.tscn")
	await _frames(4)
	var menu = current_scene
	_check(audio.get_track_path() == audio.MENU_MUSIC_PATH, "G: back on the menu, the menu track returns")
	var link = menu.get_node_or_null("%CreditsBtn")
	_check(link != null and link.is_visible_in_tree(), "G: the main screen has a credits link")
	if link:
		link.pressed.emit()
	await _frames(3)
	var panel = menu.credits_panel
	_check(panel.visible and not menu.main_panel.visible, "G: it opens the credits card")
	var text: String = panel.get_text()
	var missing: Array = []
	for want in ["bakirsobashy", "Kenney (kenney.nl)", "Eric Matyas", "soundimage.org", "Patrick Hand",
			"Cabin Sketch", "SIL Open Font License", "Godot Engine"]:
		if text.find(want) < 0:
			missing.append(want)
	_check(missing.is_empty(), "G: it credits the developer, Kenney, the music, the fonts and Godot %s" % [missing])
	var license_line: String = Engine.get_license_text().split("\n")[0]
	var components: Array = Engine.get_copyright_info()
	var third_party: String = components[1].get("name", "") if components.size() > 1 else ""
	_check(text.find(license_line) >= 0 and not third_party.is_empty() and text.find(third_party) >= 0,
			"G: it carries the Godot licence and its third-party notices (%s)" % third_party)
	await _frames(3)
	var scroll = panel.get_scroll()
	var before: int = scroll.scroll_vertical
	_key(KEY_DOWN)
	await _frames(2)
	_check(scroll.scroll_vertical > before, "G: the arrow keys scroll it (%d -> %d)" % [before, scroll.scroll_vertical])
	_key(KEY_ESCAPE)
	await _frames(2)
	_check(menu.main_panel.visible and not panel.visible, "G: Esc goes back to the main screen")
