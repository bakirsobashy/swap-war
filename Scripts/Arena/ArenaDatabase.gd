class_name ArenaDatabase
extends RefCounted

## Static registry of playable arenas. Display names are shown in the MainMenu
## selector; scene paths are loaded when the match starts; "music" is the track
## it plays (AudioManager.play_arena_music; Eric Matyas, soundimage.org — see
## the Credits panel). There are three match tracks, so arenas share them.
## How to add an arena: docs/godot-prompter/plans/new-maps.md.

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
	{
		"id": "showdown",
		"name": "Showdown",
		"path": "res://Scenes/Arenas/ArenaShowdown.tscn",
		"music": "res://Assets/audio/music/Street-Chaos.ogg",
	},
	{
		"id": "bowl",
		"name": "The Bowl",
		"path": "res://Scenes/Arenas/ArenaBowl.tscn",
		"music": "res://Assets/audio/music/Desert-Mayhem.ogg",
	},
	{
		"id": "stepping_stones",
		"name": "Stepping Stones",
		"path": "res://Scenes/Arenas/ArenaSteppingStones.tscn",
		"music": "res://Assets/audio/music/Street-Mayhem_Looping.ogg",
	},
	{
		"id": "ring",
		"name": "The Ring",
		"path": "res://Scenes/Arenas/ArenaRing.tscn",
		"music": "res://Assets/audio/music/Street-Chaos.ogg",
	},
	{
		"id": "treetops",
		"name": "Treetops",
		"path": "res://Scenes/Arenas/ArenaTreetops.tscn",
		"music": "res://Assets/audio/music/Street-Mayhem_Looping.ogg",
	},
	{
		"id": "hot_floor",
		"name": "Hot Floor",
		"path": "res://Scenes/Arenas/ArenaHotFloor.tscn",
		"music": "res://Assets/audio/music/Desert-Mayhem.ogg",
	},
	{
		"id": "sawmill",
		"name": "Sawmill",
		"path": "res://Scenes/Arenas/ArenaSawmill.tscn",
		"music": "res://Assets/audio/music/Desert-Mayhem.ogg",
	},
	{
		"id": "castle_gate",
		"name": "Castle Gate",
		"path": "res://Scenes/Arenas/ArenaCastleGate.tscn",
		"music": "res://Assets/audio/music/Street-Chaos.ogg",
	},
	{
		"id": "ferry",
		"name": "Ferry",
		"path": "res://Scenes/Arenas/ArenaFerry.tscn",
		"music": "res://Assets/audio/music/Street-Mayhem_Looping.ogg",
	},
	{
		"id": "swap_stairs",
		"name": "Swap Stairs",
		"path": "res://Scenes/Arenas/ArenaSwapStairs.tscn",
		"music": "res://Assets/audio/music/Street-Chaos.ogg",
	},
]

## The arena's music track ("" for a scene that isn't a registered arena).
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
