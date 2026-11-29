extends RangedWeapon

## Staff (new-weapons plan B3): a magic orb instead of a bullet — slow,
## big, short-ranged and hard-shoving. The gun path does the rest; the orb's
## art, size, tint and slowness come from WeaponData (projectile_texture,
## projectile_radius, projectile_tint_team, projectile_speed). The AI fights
## with it like a gun (straight lane), from closer in (its short range).


func _init() -> void:
	weapon_name = "Staff"
