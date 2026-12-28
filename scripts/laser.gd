extends Area2D
## Player Laser attack: after the front-lag (wind-up), fires a 5x1 unit^2
## beam. The beam's near edge sits exactly 1 unit in front of the player.
## Deals 3 HP damage and 1 unit knockback.
##
## Changes (Proj_Changes v1.2):
##   - during _ready (the front-lag wind-up) the player can only move and
##     DASH: slash, laser and block are locked (player.ability_locked)
##   - the extending-rectangle animation moved from _fire to _ready: the
##     charge/wind-up now plays the growing rectangle, and _fire shows
##     the static laser_yellow.png beam texture (same layering as the
##     projectile scene: PNG on top of the hitbox)
## The beam only extends its horizontal length in the facing direction
## from the source - no center-scaled growth, so the player is never hit
## by their own beam mirror.
##
## Proj_Bugs v1.4:
##   - the fired beam texture is NOT a hitbox visual: it used to join the
##     "hitbox_visuals" toggle, so with hitbox visuals off there was no sign
##     of the laser at all. Only the wind-up rectangle follows the toggle;
##     the laser_yellow.png beam always shows.
##   - the shot knocks the player LASER_RECOIL_PX backwards
##     (Player.apply_recoil), a bounce in the direction opposite the beam.

const FRONT_LAG := Constants.LASER_FRONT_LAG
const COLOR := Color(1.0, 0.85, 0.3, 0.55)
const CHARGE_COLOR := Color(1.0, 0.6, 0.2, 0.35)
const FIRE_TEXTURE := preload("res://assets/sprites/laser_yellow.png")
const FIRE_LINGER := 0.15

var facing_dir: int = 1

var _windup_rect: ColorRect
var _fire_sprite: Sprite2D
var _fired := false
var _lock_applied := false


func _init() -> void:
	collision_layer = 0
	collision_mask = Constants.LAYER_ENEMY
	monitoring = true


func _exit_tree() -> void:
	# the beam died early (level unloaded): always give the abilities back
	if _lock_applied:
		var player := get_parent() as Node
		if player is Player:
			player.ability_locked = false
			player._laser_charging = false


func _ready() -> void:
	# mirror the whole node for left-facing shots: the hitbox rectangle and
	# the visual both extend away from the player, near edge fixed at the source
	if facing_dir < 0:
		scale = Vector2(-1, 1)

	# --- Change: the player can only move / dash while the laser winds up
	var player := get_parent() as Node
	if player is Player and not player.ability_locked:
		player.ability_locked = true
		player._laser_charging = true
		_lock_applied = true

	# --- wind-up visual: the extending rectangle (moved here from _fire)
	_windup_rect = ColorRect.new()
	_windup_rect.name = "HitboxVisual"
	_windup_rect.color = COLOR
	# near edge anchored at the beam's origin: grows left-to-right in
	# facing space over the front-lag
	_windup_rect.size = Vector2(0, Constants.LASER_SIZE.y)
	_windup_rect.position = Vector2(-160, -Constants.LASER_SIZE.y * 0.5)
	_windup_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_windup_rect)
	_join_hitbox_visual_group(_windup_rect)
	var tw := create_tween()
	tw.tween_method(
		func(w: float) -> void: _windup_rect.size = Vector2(w, Constants.LASER_SIZE.y),
		0.0, Constants.LASER_SIZE.x, FRONT_LAG)

	# Proj_Additions: while charging, the player flashes yellow like the
	# shield's block flash -- 2 pulses 0.1 s apart, each springing the
	# sprite size 125% -> 100%
	if player is Player:
		player.flash_charge()
	await get_tree().create_timer(FRONT_LAG).timeout
	_fire()


func _fire() -> void:
	if _fired:
		return
	_fired = true
	# release the ability lock the moment the beam fires
	var player := get_parent() as Node
	if player is Player:
		if _lock_applied:
			player.ability_locked = false
			player._laser_charging = false
		# Proj_Bugs v1.4: the shot bounces the player backwards, away from
		# the beam
		player.apply_recoil(Constants.LASER_RECOIL_PX, -facing_dir)
	_lock_applied = false
	_windup_rect.visible = false
	# --- Change: the fired beam is the static laser_yellow.png texture
	# (same layering as the projectile: PNG on top of the hitbox).
	# Proj_Bugs v1.4: it is plain art, deliberately NOT in the
	# hitbox_visuals group -- it stays visible when hitbox visuals are off.
	_fire_sprite = Sprite2D.new()
	_fire_sprite.name = "BeamTexture"
	_fire_sprite.texture = FIRE_TEXTURE
	_fire_sprite.centered = false
	_fire_sprite.position = Vector2(-160, -Constants.LASER_SIZE.y * 0.5)
	_fire_sprite.scale = Vector2(Constants.LASER_SIZE.x / FIRE_TEXTURE.get_width(),
			Constants.LASER_SIZE.y / FIRE_TEXTURE.get_height())
	add_child(_fire_sprite)

	# damage everything inside the beam: query after two physics steps so
	# the broadphase has synced (body_entered alone misses bodies that were
	# already overlapping when the beam armed)
	await get_tree().physics_frame
	await get_tree().physics_frame
	for body in get_overlapping_bodies():
		_on_body_entered(body)
	await get_tree().create_timer(FIRE_LINGER).timeout
	queue_free()


func _on_body_entered(body: Node2D) -> void:
	if not _fired:
		return
	if body.has_method("take_damage"):
		var player := get_parent() as Player
		var dmg := Constants.LASER_DAMAGE
		if player:
			dmg = player.attack_damage(dmg)
			# Holy Beam (reward ability): radiant damage -- burn (1 extra
			# damage per second for 3 s, orange outline flashes) and
			# blindness (enemy walks randomly for 3 s, icon overhead)
			if player.reward_holy_beam and body is MinionBase:
				var victim := body as MinionBase
				victim.apply_burn(3.0)
				victim.apply_blindness(3.0)
		body.take_damage(dmg, Constants.LASER_KNOCKBACK, facing_dir)


## Proj_Bugs v1.2: the "Hitbox" toggle only hides/shows VISUAL hitbox
## sprites; damage is unaffected. Visuals join the hitbox_visuals group
## and follow the toggle live.
func _join_hitbox_visual_group(node: CanvasItem) -> void:
	node.add_to_group("hitbox_visuals")
	var gs := get_node_or_null("/root/GameSettings")
	if gs == null:
		return
	node.visible = gs.hitbox_visuals_visible
	gs.hitbox_visibility_changed.connect(_on_hitbox_visibility.bind(node))


func _on_hitbox_visibility(vis: bool, node: CanvasItem) -> void:
	if is_instance_valid(node):
		node.visible = vis
