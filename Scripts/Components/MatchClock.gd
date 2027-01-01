extends Node

## Game time: milliseconds of unpaused play. Gameplay deadlines (a throw's
## window, the pickup delay, kill credit, the AI's weapon blacklist) read this
## instead of Time.get_ticks_msec(), which keeps running behind the pause
## menu: pausing mid-throw made the throw harmless, and pausing between a hit
## and the fall it caused lost the point.
## Input recency (Actor-Movement, TouchControls) and hit-stop stay on the real
## clock on purpose.

var _msec: float = 0.0

func _ready() -> void:
	# Explicit, because standing still with the tree is this node's whole job.
	process_mode = Node.PROCESS_MODE_PAUSABLE
	# Tick first, so every reader in the same physics frame sees the same time.
	process_physics_priority = -100

func _physics_process(delta: float) -> void:
	_msec += delta * 1000.0

func now_msec() -> int:
	return int(_msec)
