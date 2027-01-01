extends SceneTree

## Headless probe for the weapon drop / pickup VFX
## (docs/godot-prompter/plans/weapon-fx.md). ArenaHazards with the AI off,
## the swap timer stopped, the spawner's own waves off and stray weapons
## purged; weapons are spawned through the real WeaponSpawner.spawn_weapon.
##
##   A. A sky drop poofs where it appears and its sprite grows in from small
##      back to exactly its rest scale.
##   B. It lands with a dust puff at the contact point; a weapon set down
##      gently (barely falling) lands with none.
##   C. A pickup flashes the weapon's Visuals bright and back to exactly
##      white, and pops a ring in the picker's colour that rides with the
##      weapon.
##   D. A free, resting, pickable weapon glints within the glint interval; a
##      held weapon and one still in its fresh-drop pickup cooldown never do.
##   E. HitFeel's master switch silences all of it.
##   F. A held weapon wearing out shatters: its own texture cut into shards
##      that tile it, start where the weapon was, fly apart and free; a
##      flash-star + puff where it broke; the camera kicks for the player's
##      weapon only; the weapon is gone and the fighter unarmed; with the
##      master switch off it still breaks, silently.
##
## `-s` discipline: runtime load() only, untyped vars, no game-class
## annotations, autoloads via guarded /root paths.

var _fails: int = 0
var hf = null
var dust_color: Color = Color.WHITE

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	hf = root.get_node_or_null("/root/HitFeel")
	var tm = root.get_node_or_null("/root/TeamManager")
	_check(hf != null and tm != null, "HitFeel + TeamManager autoloads present")
	if hf == null or tm == null:
		quit(1)
		return
	tm._swap_timer.stop()
	var audio = root.get_node_or_null("/root/AudioManager")
	if audio:
		audio.sfx_enabled = false
	dust_color = load("res://Scripts/FX/ImpactFX.gd").DUST_COLOR
	await _probe(tm)
	hf.enabled = true
	var verdict := "ALL PASS"
	if _fails > 0:
		verdict = "%d FAILURES" % _fails
	print("\n=== weapon_fx_probe: %s ===" % verdict)
	quit(1 if _fails > 0 else 0)

func _check(ok: bool, what: String) -> void:
	print("  %s: %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		_fails += 1

func _physics(n: int) -> void:
	for i in n:
		await physics_frame

func _real(seconds: float) -> void:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < end:
		await process_frame

func _palette(team: int) -> Color:
	return load("res://Scripts/Components/TeamPalette.gd").color(team)

## Effects children not in the `before` snapshot (by identity).
func _new(effects, before: Array) -> Array:
	var out: Array = []
	for c in effects.get_children():
		if not before.has(c) and not c.is_queued_for_deletion():
			out.append(c)
	return out

func _dust(nodes: Array) -> Array:
	var out: Array = []
	for c in nodes:
		if c is CPUParticles2D and c.color.is_equal_approx(dust_color) and not is_equal_approx(c.spread, 180.0):
			out.append(c)
	return out

func _poofs(nodes: Array) -> Array:
	var out: Array = []
	for c in nodes:
		if c is CPUParticles2D and c.color.is_equal_approx(dust_color) and is_equal_approx(c.spread, 180.0):
			out.append(c)
	return out

## Glint stars: a Polygon2D + Line2D pair with 8 outline points (4 spikes).
func _glints(nodes: Array) -> Array:
	var out: Array = []
	for c in nodes:
		if c.get_child_count() == 2 and c.get_child(0) is Polygon2D and c.get_child(0).polygon.size() == 8:
			out.append(c)
	return out

func _rings(nodes: Array) -> Array:
	var out: Array = []
	for c in nodes:
		if c.has_method("get_target"):
			out.append(c)
	return out

func _probe(tm) -> void:
	var inst = load("res://Scenes/Arenas/ArenaHazards.tscn").instantiate()
	var spawner = inst.get_node_or_null("WeaponSpawner")
	if spawner:
		spawner.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(inst)
	current_scene = inst
	await _physics(2)
	tm._swap_timer.stop()
	for w in get_nodes_in_group("weapons"):
		w.queue_free()
	await _physics(2)
	var effects = inst.get_node("Effects")
	_check(spawner != null, "the arena has a WeaponSpawner")
	if spawner == null:
		return

	print("\n=== A: sky drop ===")
	var before: Array = effects.get_children()
	var drop_pos := Vector2(-450.0, -250.0)
	var weapon = spawner.spawn_weapon(drop_pos)
	await process_frame
	await process_frame
	_check(weapon != null and weapon.is_inside_tree(), "A: the spawner drops a weapon")
	if weapon == null:
		return
	var sprite = weapon.get_node("Visuals/Sprite2D")
	var rest_scale := Vector2.ONE   # every weapon sprite rests at scale 1
	var poofs := _poofs(_new(effects, before))
	_check(poofs.size() == 1 and poofs[0].global_position.distance_to(drop_pos) < 30.0,
			"A: it poofs where it appears (the spawner ran the hook)")
	# Headless frame deltas outrun the wall clock, so by the next frame the
	# grow-in can already be overshooting: read the start scale synchronously.
	await _real(0.5)
	hf.on_weapon_spawned(weapon)
	_check(sprite.scale.x < 0.3, "A: its sprite starts small (%.2f)" % sprite.scale.x)
	await _real(0.5)
	_check(sprite.scale.is_equal_approx(rest_scale), "A: and grows in to exactly its rest scale (%s)" % sprite.scale)

	print("\n=== B: landing ===")
	var landed := false
	var landing_dust: Array = []
	for i in 240:
		await physics_frame
		landing_dust = _dust(_new(effects, before))
		if not landing_dust.is_empty():
			landed = true
			break
	_check(landed and landing_dust.size() == 2, "B: the sky drop lands with a dust puff (%d emitters)" % landing_dust.size())
	if landed:
		var floor_y := 128.0
		_check(absf(landing_dust[0].global_position.y - floor_y) < 30.0,
				"B: at the contact point on the floor (y %.0f)" % landing_dust[0].global_position.y)
	await _real(0.6)

	# Set it down gently: a couple of px above where it rests.
	before = effects.get_children()
	weapon.global_position += Vector2(0.0, -3.0)
	weapon.linear_velocity = Vector2.ZERO
	await _physics(40)
	_check(_dust(_new(effects, before)).is_empty(), "B: a gentle set-down lands with no dust")

	print("\n=== D: glint ===")
	weapon.linear_velocity = Vector2.ZERO
	weapon._pickup_allowed_at_msec = 0
	weapon._glint_timer = 0.05
	before = effects.get_children()
	await _real(0.3)
	var glints := _glints(_new(effects, before))
	_check(glints.size() >= 1, "D: a free, resting, pickable weapon glints")
	if glints.size() >= 1:
		var sp = weapon.get_node("Visuals/Sprite2D")
		var local: Vector2 = sp.global_transform.affine_inverse() * glints[0].global_position
		_check(sp.get_rect().grow(2.0).has_point(local), "D: the glint sits on the weapon's sprite")
	# Fresh-drop cooldown: no glint while it can't be picked up.
	weapon._pickup_allowed_at_msec = root.get_node("/root/MatchClock").now_msec() + 60000
	weapon._glint_timer = 0.05
	before = effects.get_children()
	await _real(0.4)
	_check(_glints(_new(effects, before)).is_empty(), "D: no glint during the pickup cooldown")
	weapon._pickup_allowed_at_msec = 0

	print("\n=== C: pickup ===")
	var actor = load("res://Scenes/actor.tscn").instantiate()
	actor.get_node("AIController").is_ai = false
	# Pickup off BEFORE it enters the tree: spawned on top of the weapon, it
	# used to auto-grab it first, and the rig's drop then started the
	# fresh-drop cooldown — the pickup below was silently refused and the
	# weapon stayed loose (moving ring, glinting "held" weapon).
	actor.get_node("PickupArea").monitoring = false
	actor.position = weapon.global_position + Vector2(0.0, -40.0)
	inst.get_node("Actors").add_child(actor)
	actor.get_node("Components/TeamMember").team_id = 3
	await _physics(2)
	weapon._pickup_allowed_at_msec = 0
	before = effects.get_children()
	actor.get_node("WeaponHolder")._equip_weapon(weapon)
	_check(weapon.is_held(), "C: setup — the fighter really holds the weapon")
	var visuals = weapon.get_node("Visuals")
	_check(visuals.modulate.r > 1.5, "C: the pickup flashes the weapon bright (%.2f)" % visuals.modulate.r)
	var rings := _rings(_new(effects, before))
	_check(rings.size() == 1 and rings[0].color.is_equal_approx(_palette(3)) and rings[0].get_target() == weapon,
			"C: a ring in the picker's colour pops around the weapon")
	await _physics(4)
	if rings.size() == 1 and is_instance_valid(rings[0]):
		_check(rings[0].global_position.distance_to(weapon.global_position) < 1.0, "C: the ring rides along with the weapon")
	await _real(0.5)
	_check(visuals.modulate == Color.WHITE, "C: the flash fades back to exactly white")
	_check(_rings(_new(effects, before)).is_empty(), "C: the ring frees itself")

	# Held: never glints.
	weapon._glint_timer = 0.05
	before = effects.get_children()
	await _real(0.4)
	_check(_glints(_new(effects, before)).is_empty(), "D: a held weapon never glints")

	print("\n=== E: master switch ===")
	actor.get_node("WeaponHolder").drop_weapon(false)
	await _physics(5)
	hf.enabled = false
	before = effects.get_children()
	var w2 = spawner.spawn_weapon(Vector2(-350.0, -250.0))
	await process_frame
	await process_frame
	var w2_sprite_scale: Vector2 = w2.get_node("Visuals/Sprite2D").scale if w2 else Vector2.ZERO
	for i in 120:
		await physics_frame
	weapon._pickup_allowed_at_msec = 0
	weapon._glint_timer = 0.05
	await _real(0.3)
	actor.get_node("WeaponHolder")._equip_weapon(w2)
	var any_fx := _new(effects, before)
	_check(any_fx.is_empty() and w2_sprite_scale.is_equal_approx(Vector2.ONE) and visuals.modulate == Color.WHITE,
			"E: master switch off -> no poof, grow-in, dust, glint, flash or ring (%d effects)" % any_fx.size())
	hf.enabled = true

	await _break_checks(inst, effects, actor, w2)

	inst.queue_free()
	await physics_frame

func _shatters(nodes: Array) -> Array:
	var out: Array = []
	for c in nodes:
		if c.has_method("get_shards"):
			out.append(c)
	return out

## 7-point impact stars (Polygon2D, 14 outline points).
func _impact_stars(nodes: Array) -> Array:
	var out: Array = []
	for c in nodes:
		if c.get_child_count() == 2 and c.get_child(0) is Polygon2D and c.get_child(0).polygon.size() == 14:
			out.append(c)
	return out

## F: a held weapon wearing out shatters into shards of its own art.
func _break_checks(inst, effects, actor, held) -> void:
	print("\n=== F: break shatter ===")
	var holder = actor.get_node("WeaponHolder")
	_check(holder.current_weapon == held, "F: the fighter holds the weapon that will break")
	var settings = root.get_node_or_null("/root/SettingsManager")
	var shake_was = settings.screen_shake_enabled if settings else true
	if settings:
		settings.screen_shake_enabled = true
	var cam = inst.get_node("Camera2D")
	actor.is_player = true
	await _physics(3)
	var sprite = held.get_node("Visuals/Sprite2D")
	var tex = sprite.texture
	var tex_size: Vector2 = tex.get_size()
	var rect_global := Rect2(sprite.global_transform * sprite.get_rect().position, Vector2.ZERO)
	for corner in [sprite.get_rect().position, Vector2(sprite.get_rect().end.x, sprite.get_rect().position.y),
			sprite.get_rect().end, Vector2(sprite.get_rect().position.x, sprite.get_rect().end.y)]:
		rect_global = rect_global.expand(sprite.global_transform * corner)
	var center: Vector2 = sprite.global_transform * sprite.get_rect().get_center()
	cam.trauma = 0.0
	var before: Array = effects.get_children()
	held._lose_durability(held.current_durability)   # the last use wears it out
	var fresh := _new(effects, before)
	# The short-lived parts first, before any frame passes.
	var stars := _impact_stars(fresh)
	_check(not stars.is_empty() and stars[0].global_position.distance_to(center) < 2.0,
			"F: a flash-star marks where it broke")
	_check(not _poofs(fresh).is_empty(), "F: with a puff")
	_check(float(cam.trauma) > 0.0, "F: the player's weapon breaking kicks the camera (%.2f)" % float(cam.trauma))
	var shatters := _shatters(fresh)
	_check(shatters.size() == 1, "F: breaking spawns one shatter")
	if shatters.size() == 1:
		var shards: Array = shatters[0].get_shards()
		_check(shards.size() == int(hf.TUNING["break_shards"]), "F: cut into %d shards" % shards.size())
		var same_art := true
		var inside := true
		var covered := 0.0
		var long_x: bool = sprite.get_rect().size.x >= sprite.get_rect().size.y
		for s in shards:
			same_art = same_art and s.texture == tex and s.region_enabled
			inside = inside and rect_global.grow(1.0).has_point(s.global_position)
			covered += s.region_rect.size.x if long_x else s.region_rect.size.y
		_check(same_art, "F: every shard is a slice of the weapon's own texture")
		_check(is_equal_approx(covered, tex_size.x if long_x else tex_size.y),
				"F: the slices tile the whole texture (%.0f px)" % covered)
		_check(inside, "F: the shards start where the weapon was")
		var spread0 := 0.0
		for s in shards:
			spread0 += s.global_position.distance_to(center)
		await _physics(12)
		var spread1 := 0.0
		for s in shards:
			spread1 += s.global_position.distance_to(center)
		_check(spread1 > spread0 + 20.0, "F: the shards fly apart (%.0f -> %.0f px total)" % [spread0, spread1])
		var shatter_ref = weakref(shatters[0])
		await _physics(60)
		_check(shatter_ref.get_ref() == null, "F: the shatter frees itself")
	_check(holder.current_weapon == null and (not is_instance_valid(held) or held.is_queued_for_deletion()),
			"F: the weapon is gone and the fighter unarmed")

	# An AI's weapon: the shatter plays, the camera stays still.
	actor.is_player = false
	var sword = load("res://Scenes/Weapons/Sword.tscn").instantiate()
	inst.add_child(sword)
	sword.global_position = actor.global_position + Vector2(0, -300)
	await _physics(3)
	holder._equip_weapon(sword)
	await _physics(3)
	cam.trauma = 0.0
	before = effects.get_children()
	sword._lose_durability(sword.current_durability)
	_check(_shatters(_new(effects, before)).size() == 1 and float(cam.trauma) == 0.0,
			"F: an AI's weapon shatters without a camera kick")

	# Master switch.
	var sword2 = load("res://Scenes/Weapons/Sword.tscn").instantiate()
	inst.add_child(sword2)
	sword2.global_position = actor.global_position + Vector2(0, -300)
	await _physics(3)
	holder._equip_weapon(sword2)
	await _physics(3)
	hf.enabled = false
	before = effects.get_children()
	sword2._lose_durability(sword2.current_durability)
	_check(_new(effects, before).is_empty() and holder.current_weapon == null,
			"F: master switch off -> it still breaks, with no shatter")
	hf.enabled = true
	if settings:
		settings.screen_shake_enabled = shake_was
