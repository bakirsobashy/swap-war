extends Sword

## Axe (new-weapons plan, Phase A): hits hard and crits often, but wears out
## fast. All behaviour is Sword's slash; stats live in WeaponDatabase.


func _init() -> void:
	super()
	weapon_name = "Axe"
