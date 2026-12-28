extends Area2D
## Wooden sign (Proj_Additions): a marker with NO physics layer that
## shows a textbox above it when the player touches it.
##   - light-gray background, black text
##   - the text is authored per scene via the `text` export
##   - spawns from level markers or placed by hand in the 2D workspace;
##     the level's sign tiles carry no physics so they never collide.

signal read_started
signal read_ended

@export var text := "Move: A / D. Jump: W. Block: S (hold). Slash: Spacebar. Laser: E. Dash: Shift."

var _box: PanelContainer
var _label: Label
var _player_inside := false


func _ready() -> void:
	# no collision with the world: pure sensor the player walks through
	collision_layer = 0
	collision_mask = Constants.LAYER_PLAYER
	monitoring = true
	_build_textbox()
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)


func _build_textbox() -> void:
	_box = PanelContainer.new()
	_box.name = "SignTextbox"
	# light-gray background, black text (Proj_Additions)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.83, 0.83, 0.83, 0.96)
	style.border_color = Color(0.2, 0.2, 0.2)
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	_box.add_theme_stylebox_override("panel", style)

	_label = Label.new()
	_label.add_theme_color_override("font_color", Color.BLACK)
	_label.add_theme_font_size_override("font_size", 18)
	_label.text = text
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.custom_minimum_size = Vector2(360, 0)
	_box.add_child(_label)

	add_child(_box)
	# above the sign, following the player's reading position
	_box.z_index = 50
	_box.visible = false
	set_deferred("_reposition_box", true)


func _reposition_box() -> void:
	if _box == null:
		return
	_box.position = Vector2(-_box.get_minimum_size().x * 0.5, -120.0)


func _on_body_entered(body: Node2D) -> void:
	if body is Player and not _player_inside:
		_player_inside = true
		_box.visible = true
		read_started.emit()


func _on_body_exited(body: Node2D) -> void:
	if body is Player and _player_inside:
		_player_inside = false
		_box.visible = false
		read_ended.emit()
