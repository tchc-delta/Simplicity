extends Area2D
## Projectile fired by ranged (pentagon) minions and bosses.
## Speed 1 unit/s horizontally TOWARD THE PLAYER'S SIDE (Proj_Bugs fix:
## it used to always fly left). Colour inherited from the shooter's main
## colour (via modulate). Non-hostile: only hits the player; blocked by
## terrain.


const SPEED: float = Constants.PENTAGON_PROJECTILE_SPEED   # 1 unit/s
const DAMAGE := 0.5
const LIFETIME := 8.0
const SIZE := Vector2(48, 24)   # "small rectangular projectile"

## direction of flight (+1 right / -1 left), set by the shooter
var dir: int = 1
## true 2D flight direction for fan volleys (boss_star); when set, it
## overrides the horizontal dir (boss_moveset_suggestions.txt: projectile.gd
## gains an optional direction argument, default keeps horizontal flight)
var flight_vec: Vector2 = Vector2.ZERO


func _init() -> void:
	collision_layer = 0
	collision_mask = Constants.LAYER_PLAYER | Constants.LAYER_WORLD


func setup(flight_dir: int, colour: Color) -> void:
	dir = flight_dir
	modulate = colour


## Optional direction (level 2 boss_star's Star Volley): a unit vector in
## any direction; horizontal callers never call this.
func setup_direction(direction: Vector2) -> void:
	flight_vec = direction.normalized()


func _ready() -> void:
	if has_meta("player_owned") and get_meta("player_owned"):
		# reflected montante shot: flies away from the player, hurts
		# enemies only, never joins the enemy group
		set_collision_layer(0)
		set_collision_mask(Constants.LAYER_ENEMY)
		add_to_group("player_projectile")
		await get_tree().create_timer(LIFETIME).timeout
		if is_inside_tree():
			queue_free()
		return
	# enemy shot: flagged for the montante reflection scan
	add_to_group("enemy_projectile")
	add_to_group(Constants.GROUP_PROJECTILES)
	set_meta("speed", SPEED)
	set_meta("damage", DAMAGE)
	# Proj_Changes v1.2: the projectile.png SPRITE (authored in
	# projectile.tscn, above the collision shape) is the visual -- the
	# code-drawn rectangle duplicate is gone; PNG textures layer on top of
	# hitbox visuals. Flip the sprite to face the flight direction.
	var sprite := get_node_or_null("Sprite2D")
	if sprite:
		sprite.flip_h = dir < 0
	body_entered.connect(_on_body_entered)
	await get_tree().create_timer(LIFETIME).timeout
	if is_inside_tree():
		queue_free()


func _physics_process(delta: float) -> void:
	# horizontal flight in the shooter's facing direction (Proj_Bugs fix:
	# previously `position.x += SPEED * delta * (-SIZE[0] * 0.5)` always
	# moved the projectile LEFT regardless of the pentagon's facing)
	if flight_vec != Vector2.ZERO:
		position += flight_vec * SPEED * delta
	else:
		position.x += SPEED * dir * delta
	# terrain hit -> despawn (mask includes LAYER_WORLD; walls stop bullets)
	for collider in get_overlapping_bodies():
		if collider is TileMapLayer:
			queue_free()
			return


func _on_body_entered(body: Node2D) -> void:
	if has_meta("player_owned") and get_meta("player_owned"):
		# a reflected shot: damage any enemy it touches, then despawn
		if body is MinionBase and body.has_method("take_damage"):
			var dmg: float = get_meta("damage", DAMAGE)
			body.take_damage(dmg, 0.5, dir)
			queue_free()
		return
	if body is Player:
		# Proj_Bugs v1.6 (Shadow Step): a dashing Shadow Step player PASSES
		# THROUGH ranged attacks -- the projectile keeps flying (it is not
		# consumed) and deals no damage. Melee attacks still hit normally.
		var p := body as Player
		if p.reward_shadow_step and p.is_shadow_stepping():
			return
		if body.has_method("take_damage"):
			body.take_damage(DAMAGE, 0.0, dir)
		queue_free()
