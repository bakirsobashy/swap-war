class_name ArenaDatabase
extends RefCounted

## Static registry of playable arenas. Display names are shown in the MainMenu
## selector; scene paths are loaded when the match starts; "music" is the
## arena's own track (AudioManager.play_arena_music; Eric Matyas,
## soundimage.org — see the Credits panel).

const DEFAULT_PATH := "res://Scenes/Arenas/ArenaFlat.tscn"

const ARENAS: Array[Dictionary] = [
	{
		"id": "flat",
		"name": "Flat Arena",
		"path": "res://Scenes/Arenas/ArenaFlat.tscn",
		"music": "res://Assets/audio/music/Street-Chaos.ogg",
	},
	{
		"id": "pit",
		"name": "Pit Arena",
		"path": "res://Scenes/Arenas/ArenaPit.tscn",
		"music": "res://Assets/audio/music/Street-Mayhem_Looping.ogg",
	},
	{
		"id": "hazards",
		"name": "Hazard Arena",
		"path": "res://Scenes/Arenas/ArenaHazards.tscn",
		"music": "res://Assets/audio/music/Desert-Mayhem.ogg",
	},
]

## The arena's own music track ("" for a scene that isn't a registered arena).
static func get_music_for_path(path: String) -> String:
	for entry in ARENAS:
		if entry["path"] == path:
			return entry.get("music", "")
	return ""


static func get_arena_names() -> Array[String]:
	var names: Array[String] = []
	for entry in ARENAS:
		names.append(entry["name"])
	return names

static func get_arena_path_by_index(index: int) -> String:
	if index < 0 or index >= ARENAS.size():
		return DEFAULT_PATH
	return ARENAS[index]["path"]


static func get_default_index() -> int:
	return 0
