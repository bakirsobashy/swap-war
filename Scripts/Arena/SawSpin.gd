extends Sprite2D

## Turns a saw blade. Looks only: the HazardArea above it does the damage.

@export var turns_per_second: float = 1.2

func _process(delta: float) -> void:
	rotation = wrapf(rotation + TAU * turns_per_second * delta, 0.0, TAU)
