extends Area2D
## End-of-level portal: reached only after the boss is defeated (game.gd
## enables it then). Visual: a bright portal rectangle.


signal portal_entered

@onready var _rect: ColorRect = $ColorRect
@onready var _sprite: Sprite2D = $PortalSprite

const PORTAL_TEXTURE := preload("res://assets/sprites/portal.png")


func _ready() -> void:
	add_to_group(Constants.GROUP_GOAL)
	collision_layer = 0
	collision_mask = Constants.LAYER_PLAYER
	monitoring = false   # dormant until the boss dies
	_rect.color = Color(0.6, 0.6, 0.7, 0.45)
	# Proj_Additions: the portal art (portal.png), scaled to one 64px cell
	if _sprite:
		_sprite.texture = PORTAL_TEXTURE
		_sprite.scale = Vector2(64.0 / PORTAL_TEXTURE.get_width(), 64.0 / PORTAL_TEXTURE.get_height())
	body_entered.connect(_on_body_entered)


func activate() -> void:
	monitoring = true
	_rect.color = Color(0.4, 1.0, 0.7, 0.85)


func _on_body_entered(body: Node2D) -> void:
	if body is Player:
		portal_entered.emit()
		_rect.color = Color(1, 1, 1, 0.9)
