extends Sword

## Throwing Axe (new-weapons plan B1): built to be thrown — a weak swing but
## a strong, fast throw (WeaponData.prefers_throw / throw_damage /
## throw_speed_mult). The AI throws it from range (AIController.throw_ready).
## Any weapon can be thrown (Drop_Weapon); this one is made for it.


func _init() -> void:
	super()
	weapon_name = "Throwing Axe"
