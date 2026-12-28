extends Node2D
## Falling leaves (Proj_Additions): small orange/green leaf sprites
## drifting down with sway and rotation over a screen-wide band. One
## instance serves both the level scenes and the main menu backdrop; the
## spawner lives on a CanvasLayer-independent Node2D added by game.gd so
## it renders above the background but below the UI.

const LEAF_COLORS: Array[Color] = [
	Color(0.95, 0.6, 0.2), Color(0.85, 0.45, 0.15), Color(0.55, 0.75, 0.3),
	Color(0.9, 0.7, 0.3),
]

@export var count := 14              # leaves alive at once
@export var band_height := 640.0      # vertical spawn band above the view

var _leaves: Array = []
var _rng := RandomNumberGenerator.new()
var _cam: Camera2D


func _ready() -> void:
	_rng.randomize()
	_build_leaves()


func _build_leaves() -> void:
	for i in count:
		var leaf := _make_leaf()
		_leaves.append(leaf)
		add_child(leaf)


func _make_leaf() -> Polygon2D:
	var leaf := Polygon2D.new()
	var s := _rng.randf_range(7.0, 12.0)
	leaf.polygon = PackedVector2Array([
		Vector2(-s, 0), Vector2(0, -s * 0.62), Vector2(s, 0), Vector2(0, s * 0.62),
	])
	leaf.color = LEAF_COLORS[_rng.randi_range(0, LEAF_COLORS.size() - 1)]
	leaf.rotation = _rng.randf_range(0.0, TAU)
	return leaf


func _process(delta: float) -> void:
	# follow the camera so the effect covers the visible band
	var origin := Vector2.ZERO
	if _cam and is_instance_valid(_cam):
		origin = _cam.get_screen_center_position()
	for leaf in _leaves:
		if not leaf is Node2D:
			continue
		var l: Node2D = leaf
		if not l.visible:
			continue
		var sway := sin(Time.get_ticks_msec() * 0.001 + l.rotation * 3.0) * 34.0
		l.position += Vector2(sway * delta, 86.0 * delta)
		l.rotation += delta * 1.1
		if l.position.y > origin.y + 420.0:
			l.position = Vector2(
				origin.x + _rng.randf_range(-560.0, 560.0),
				origin.y - _rng.randf_range(120.0, band_height))
		if absf(l.position.x - origin.x) > 640.0:
			l.position.x = origin.x + _rng.randf_range(-560.0, 560.0)
	return


## The level/menu tells the effect which camera to track (may be null for
## a static view: leaves then fall around the origin).
func track_camera(cam: Camera2D) -> void:
	_cam = cam
