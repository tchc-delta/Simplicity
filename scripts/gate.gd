extends StaticBody2D
## Boss-arena gate: a solid door that is passable until the player steps
## into the boss room, then seals (add collision) until the boss dies.
## Reuses the grass/dirt tile texture so it reads as part of the terrain.


@onready var _sprite: Sprite2D = $Sprite2D

## v4.1.1: the gate tile lives in tilemap.png (the merged atlas) at atlas
## coordinates (9,2); it is drawn rotated 90 degrees clockwise so it reads
## as a vertical door (the source tile is horizontal).
const GATE_TILE := Rect2(9 * 64, 2 * 64, 64, 64)


func _ready() -> void:
	add_to_group(Constants.GROUP_GATES)
	collision_layer = Constants.LAYER_GATE
	collision_mask = 0
	# two stacked 64px tile textures cover one gate cell
	_sprite.texture = load("res://assets/tiles/tilemap.png")
	_sprite.region_enabled = true
	_sprite.region_rect = GATE_TILE
	_sprite.hframes = 1
	_sprite.rotation = PI / 2.0   # 90 degrees clockwise
	_sprite.scale = Vector2.ONE
	_sprite.position = Vector2.ZERO
	# dim while open, full-bright when sealed
	_sprite.modulate = Color(1, 1, 1, 0.55)


var _sealed := false

func is_sealed() -> bool:
	return _sealed


func seal() -> void:
	# enable the blocking shape (set_disabled on the child CollisionShape2D)
	_sealed = true
	var shape_node := get_node_or_null("CollisionShape2D") as CollisionShape2D
	if shape_node:
		shape_node.set_deferred("disabled", false)
	_sprite.modulate = Color(1, 1, 1, 1.0)


func open() -> void:
	var shape_node := get_node_or_null("CollisionShape2D") as CollisionShape2D
	if shape_node:
		shape_node.set_deferred("disabled", true)
	_sprite.modulate = Color(1, 1, 1, 0.35)
