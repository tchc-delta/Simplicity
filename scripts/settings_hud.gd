extends CanvasLayer
## Settings HUD (Proj_NewFeatures): opens from the "Settings" button in
## the Main Menu HUD or the circular in-game settings button. Identical to
## the Pause HUD except there is no "Resume" button. The node tree lives
## in settings_hud.tscn (editable in the 2D Workspace); this script wires
## the two toggle buttons and the "Back to Menu" / "View Keybinds" rows.
##
## Keybinds screen (v1.4): the list has a dark-grey background with
## light-grey text (Proj_Changes), and a small square "X" button in its
## top-right corner closes it (Proj_Additions) -- the user is back on this
## settings screen. The close button is a SIBLING of the popup, not a
## child: a PanelContainer stretches every child control to its full rect.

signal back_to_menu_pressed

## The GameSettings autoload, resolved at runtime (script-tool safe).
func _settings() -> Node:
	return get_node_or_null("/root/GameSettings")


@onready var audio_button: Button = $Panel/VBox/ToggleRow/AudioButton
@onready var hitbox_button: Button = $Panel/VBox/ToggleRow/HitboxButton
@onready var menu_button: Button = $Panel/VBox/MenuButton
@onready var keybinds_button: Button = $Panel/VBox/KeybindsButton
@onready var keybinds_popup: PanelContainer = $KeybindsPopup
@onready var keybinds_list: RichTextLabel = $KeybindsPopup/Scroll/KeybindsList
@onready var keybinds_close: Button = $KeybindsCloseButton


func _ready() -> void:
	layer = 20
	HudTheme.style_button(menu_button)
	HudTheme.style_button(keybinds_button)
	HudTheme.style_close_button(keybinds_close)
	_apply_toggle_style(audio_button, _settings().audio_enabled)
	_apply_toggle_style(hitbox_button, _settings().hitbox_visuals_visible)
	audio_button.tooltip_text = "Toggles the audio of the game"
	hitbox_button.tooltip_text = "Toggles the hitbox visuals of all abilities (damage stays active)"
	audio_button.pressed.connect(_toggle_audio)
	hitbox_button.pressed.connect(_toggle_hitboxes)
	menu_button.pressed.connect(func() -> void: back_to_menu_pressed.emit())
	keybinds_button.pressed.connect(_toggle_keybinds)
	keybinds_close.pressed.connect(_close_keybinds)
	_set_keybinds_visible(false)
	visible = false


func _apply_toggle_style(btn: Button, enabled: bool) -> void:
	HudTheme.style_toggle(btn, enabled)


func _toggle_audio() -> void:
	_settings().set_audio_enabled(not _settings().audio_enabled)
	_apply_toggle_style(audio_button, _settings().audio_enabled)


func _toggle_hitboxes() -> void:
	_settings().set_hitbox_visuals_visible(not _settings().hitbox_visuals_visible)
	_apply_toggle_style(hitbox_button, _settings().hitbox_visuals_visible)


func _toggle_keybinds() -> void:
	_set_keybinds_visible(not keybinds_popup.visible)


## The "X" button of the keybinds screen: back to the settings screen.
func _close_keybinds() -> void:
	_set_keybinds_visible(false)


## Show or hide the keybinds screen (the list popup and its close button).
func _set_keybinds_visible(shown: bool) -> void:
	keybinds_popup.visible = shown
	keybinds_close.visible = shown
	if shown:
		keybinds_list.text = _keybinds_text()


func _keybinds_text() -> String:
	var lines: Array[String] = []
	for action in ["move_left", "move_right", "jump", "block", "slash",
			"laser", "dash", "pause_game"]:
		var events := InputMap.action_get_events(action)
		var key := ""
		if not events.is_empty():
			var ev := events[0]
			if ev is InputEventKey:
				key = OS.get_keycode_string(ev.keycode)
			else:
				key = ev.as_text()
		var display: String = action.replace("_", " ").capitalize()
		lines.append("%s\t%s" % [display, key])
	# reward abilities with their own keybind (Proj_Additions v1.6): each
	# owned ability appends its key_name and key_description to the list
	var player := get_tree().get_first_node_in_group(Constants.GROUP_PLAYER) as Node
	if player != null:
		if bool(player.get("reward_quick_draw")):
			var ev := InputMap.action_get_events("quick_draw")
			var qk := ""
			if not ev.is_empty() and ev[0] is InputEventKey:
				qk = OS.get_keycode_string((ev[0] as InputEventKey).keycode)
			lines.append("Quick Draw\t%s" % qk)
			lines.append("Quick Draw\tspins a gun and fires 3 aimed shots (5 s cooldown)")
	return "\n".join(lines)


func show_settings() -> void:
	visible = true


func hide_settings() -> void:
	visible = false
	_set_keybinds_visible(false)
