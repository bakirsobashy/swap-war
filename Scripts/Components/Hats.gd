extends RefCounted

## Fighter hats (roadmap Phase 6.1.2, fighter identity). A fighter's hat is
## the one thing about it that never changes: its colour belongs to the team
## and swaps every 10 s, so the hat is how you follow "the one who just
## betrayed me" through a swap. White ink-outlined art (Assets/PNG/hats/),
## never team-tinted.
##
## Each entry: the texture, its scale on the 64 px fighter body and the
## sprite's y position in VisualBody space (the body sprite is centred, its
## top at -32), tuned so brims sit on the head and helmets wrap it.
## Preload this script where it's needed (no class_name: probes and the HUD
## load it at runtime).

const SCALE := 0.8

const ENTRIES: Array[Dictionary] = [
	{"name": "Hat", "texture": preload("res://Assets/PNG/hats/item_hat.png"), "y": -32.0},
	{"name": "Top Hat", "texture": preload("res://Assets/PNG/hats/item_hatTop.png"), "y": -36.0},
	{"name": "Helmet", "texture": preload("res://Assets/PNG/hats/item_helmet.png"), "y": -27.0},
	{"name": "Modern Helmet", "texture": preload("res://Assets/PNG/hats/item_helmetModern.png"), "y": -26.0},
]

static func count() -> int:
	return ENTRIES.size()

static func is_valid(id: int) -> bool:
	return id >= 0 and id < ENTRIES.size()

static func texture(id: int) -> Texture2D:
	return ENTRIES[id]["texture"] if is_valid(id) else null

static func hat_name(id: int) -> String:
	return ENTRIES[id]["name"] if is_valid(id) else ""

static func y_offset(id: int) -> float:
	return float(ENTRIES[id]["y"]) if is_valid(id) else 0.0

## `n` distinct hat ids in random order (repeats only once every hat is
## taken — more fighters than hats).
static func deal(n: int) -> Array[int]:
	var out: Array[int] = []
	var deck: Array[int] = []
	while out.size() < n:
		if deck.is_empty():
			for i in ENTRIES.size():
				deck.append(i)
			deck.shuffle()
		out.append(deck.pop_back())
	return out
