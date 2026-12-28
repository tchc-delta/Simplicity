extends Area2D
## Player Slash attack: instant 1x3 unit^2 hitbox placed 1 unit in front of
## the player, no front-lag. Deals 1 HP damage and 0.5 unit knockback.
##
## Visuals (Proj_Changes v1.2):
##   - the translucent yellow rectangle is the hitbox VISUAL; it joins the
##     "hitbox_visuals" group so the Pause/Settings "Hitbox" button only
##     hides/shows it -- the damage hitbox itself always stays active
##   - the slash crescent art is layered ON TOP of the hitbox rectangle
##     (textures sit above hitbox visuals)
##
## Proj_Changes v1.4: the crescent is the 3-frame spritesheet
## player_slash_crescent.png (64x64 cells), drawn at native scale just in
## front of the player and FLIPPED with the facing like the body sprites:
## facing right shows the art as drawn (arc on the right, ")" opening
## toward the player), facing left mirrors it. Fx.make_crescent is the
## shared builder, so this copy and the fading trail (Fx.slash_crescent)
## show the same frames at the same spot.

const LIFETIME := 0.1
const COLOR := Color(1.0, 0.92, 0.55, 0.75)
const CRESCENT_SHEET := preload("res://assets/sprites/spritesheets/player_slash_crescent.png")

## direction of the swing, set by the player when spawning the hitbox (the
## old sign(position.x) guess flipped when standing exactly at x = 0)
var facing_dir: int = 1

var _hits_done := {}   # node -> true, so one enemy is damaged at most once
var _rect: ColorRect


func _init() -> void:
	collision_layer = 0
	collision_mask = Constants.LAYER_ENEMY
	monitoring = true


func _ready() -> void:
	# --- hitbox visual (toggleable from the Pause HUD, damage unaffected)
	_rect = ColorRect.new()
	_rect.name = "HitboxVisual"
	_rect.color = COLOR
	_rect.size = Constants.SLASH_SIZE
	# the hitbox Area2D itself is positioned by SLASH_HITBOX_OFFSET in
	# player.gd; the visual is centred on it
	_rect.position = -Constants.SLASH_SIZE * 0.5
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_rect)
	_join_hitbox_visual_group(_rect)

	# --- crescent spritesheet layered ON TOP of the hitbox rectangle
	var crescent := Fx.make_crescent(CRESCENT_SHEET, facing_dir)
	crescent.name = "CrescentTexture"
	# the crescent cell is centred SLASH_CRESCENT_FRONT_OFFSET in front of
	# the PLAYER; this scene sits SLASH_HITBOX_OFFSET ahead of the player
	crescent.position = Vector2(
		facing_dir * (Fx.SLASH_CRESCENT_FRONT_OFFSET - Constants.SLASH_HITBOX_OFFSET.x), 0.0)
	add_child(crescent)
	crescent.play(&"swing")

	body_entered.connect(_on_body_entered)
	await get_tree().create_timer(LIFETIME).timeout
	_hits_done.clear()
	queue_free()


func _on_body_entered(body: Node2D) -> void:
	if _hits_done.has(body):
		return
	_hits_done[body] = true
	if body.has_method("take_damage"):
		var player := get_parent() as Player
		var dmg := Constants.SLASH_DAMAGE
		if player:
			dmg = player.attack_damage(dmg)
		body.take_damage(dmg, Constants.SLASH_KNOCKBACK, facing_dir)
		# cream slash mark on the enemy, thinning out in 200 ms
		Fx.slash_mark(get_parent(), body)


## Proj_Bugs v1.2: the "Hitbox" toggle only hides/shows VISUAL hitbox
## sprites; damage is unaffected.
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
