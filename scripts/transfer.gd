extends CanvasLayer
## Transfer scene (Proj_Additions): a fully black screen shown between the
## player entering the portal and being teleported to the next level.
## Three large light-gray square buttons, one per randomly chosen reward
## ability; a label "Choose 1 ability out of 3" sits above them. The
## player is stationary (menu-walk lock) and every HUD element is hidden
## until the next level starts.

signal ability_chosen(ability: Dictionary)

var _chosen: Dictionary = {}


func _ready() -> void:
	layer = 40
	var bg := ColorRect.new()
	bg.name = "BlackBackground"
	bg.color = Color.BLACK
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)

	var title := Label.new()
	title.name = "PromptLabel"
	title.text = "Choose 1 ability out of 3"
	title.add_theme_font_size_override("font_size", 40)
	title.add_theme_color_override("font_color", Color.WHITE)
	title.set_anchors_preset(Control.PRESET_CENTER_TOP)
	title.position = Vector2(-300, 75)
	title.custom_minimum_size = Vector2(600, 60)
	add_child(title)

	var row := HBoxContainer.new()
	row.name = "ButtonRow"
	row.set_anchors_preset(Control.PRESET_CENTER)
	row.position = Vector2(-330, -140)
	row.add_theme_constant_override("separation", 30)
	add_child(row)


## Shows `choices` (3 ability dicts) as buttons with descriptions under
## each; pressing one emits ability_chosen.
func offer(choices: Array) -> void:
	var row: HBoxContainer = $ButtonRow
	for child in row.get_children():
		child.queue_free()
	for ability in choices:
		var box := VBoxContainer.new()
		var button := Button.new()
		button.text = ability["name"]
		button.custom_minimum_size = Vector2(200, 200)
		HudTheme.style_button(button)
		# Proj_Additions v1.6: every ability button carries its icon
		# (button_<id>.png), anchored at the button's centre (anchor
		# left/right/top/bottom all 0.5 so the icon centres exactly)
		var icon := TextureRect.new()
		icon.name = "Icon"
		icon.texture = load("res://assets/sprites/button_%s.png" % ability["id"])
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.anchor_left = 0.5
		icon.anchor_right = 0.5
		icon.anchor_top = 0.5
		icon.anchor_bottom = 0.5
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.custom_minimum_size = Vector2(36, 36)
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		button.add_child(icon)
		var desc := Label.new()
		desc.text = ability["desc"]
		desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.custom_minimum_size = Vector2(200, 0)
		desc.add_theme_color_override("font_color", Color.WHITE)
		box.add_child(button)
		box.add_child(desc)
		row.add_child(box)
		var chosen: Dictionary = ability
		button.pressed.connect(func() -> void:
			_chosen = chosen
			ability_chosen.emit(chosen))
