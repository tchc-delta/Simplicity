extends CanvasLayer
## Pause HUD (Proj_NewFeatures): shows when the player presses "M" or
## clicks the circular settings button during gameplay. The game display
## blurs, ALL timers and character movement pause (get_tree().paused),
## and player input is locked (an _input eat-layer consumes the gameplay
## keys while the HUD is open).
##
## Layout (authored in pause_hud.tscn, editable in the 2D Workspace):
##   - grey HUD rectangle
##   - 2 small square toggle buttons side by side at the upper middle:
##       left  = button_audio.png  (enable/disable ALL audio, default ON)
##       right = button_hitbox.png (show/hide the visual hitbox rects,
##               default ON; damage itself always stays active)
##   - 3 lengthy rectangle buttons (same size), middle one placed at the
##     lower middle, stacked above/below one another:
##       upper  = "Resume"      (exit pause, unblur)
##       middle = "Back to Menu" (end level -> Main Menu HUD)
##       lower  = "View Keybinds" (scrollable "{name}\t{key}" rows)
## A toggle shows bright yellow when enabled, dark yellow when disabled,
## with a hover tooltip describing what it does.
##
## Keybinds screen (Proj_Additions v1.4): a small square "X" button in the
## popup's top-right corner closes it and the user is back on this pause
## HUD. The button is a SIBLING of the popup: a PanelContainer stretches
## every child control to its full rect.

signal resume_pressed
signal back_to_menu_pressed

@onready var panel: PanelContainer = $Panel2
@onready var audio_button: Button = $Panel2/VBox/ToggleRow/AudioButton
@onready var hitbox_button: Button = $Panel2/VBox/ToggleRow/HitboxButton
@onready var resume_button: Button = $Panel2/VBox/ResumeButton
@onready var menu_button: Button = $Panel2/VBox/MenuButton
@onready var keybinds_button: Button = $Panel2/VBox/KeybindsButton
@onready var keybinds_popup: PanelContainer = $KeybindsPopup2
@onready var keybinds_list: RichTextLabel = $KeybindsPopup2/Scroll/KeybindsList
@onready var keybinds_close: Button = $KeybindsCloseButton2

var _open := false

## The GameSettings autoload, resolved at runtime (script-tool safe).
func _settings() -> Node:
	return get_node_or_null("/root/GameSettings")


func _ready() -> void:
	layer = 20
	HudTheme.style_button(resume_button)
	HudTheme.style_button(menu_button)
	HudTheme.style_button(keybinds_button)
	HudTheme.style_close_button(keybinds_close)
	_apply_toggle_style(audio_button, _settings().audio_enabled)
	_apply_toggle_style(hitbox_button, _settings().hitbox_visuals_visible)
	audio_button.tooltip_text = "Toggles the audio of the game"
	hitbox_button.tooltip_text = "Toggles the hitbox visuals of all abilities (damage stays active)"
	audio_button.pressed.connect(_toggle_audio)
	hitbox_button.pressed.connect(_toggle_hitboxes)
	resume_button.pressed.connect(func() -> void: resume_pressed.emit())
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


## The "X" button of the keybinds screen: back to the pause HUD.
func _close_keybinds() -> void:
	_set_keybinds_visible(false)


## Show or hide the keybinds screen (the list popup and its close button).
func _set_keybinds_visible(shown: bool) -> void:
	keybinds_popup.visible = shown
	keybinds_close.visible = shown
	if shown:
		keybinds_list.text = _keybinds_text()


## "{keybind_name}\t{keybind_key}" on every row, one row per keybind.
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


## Show the pause HUD: pause every timer/character, dark scrim over the
## game (the UiManager's full-screen scrim layer).
func open_pause() -> void:
	_open = true
	visible = true
	_set_keybinds_visible(false)
	get_tree().paused = true
	_blur_game(true)


## Exit the pause HUD, unblur, resume gameplay.
func close_pause() -> void:
	_open = false
	visible = false
	_set_keybinds_visible(false)
	_blur_game(false)
	get_tree().paused = false


func is_open() -> bool:
	return _open


## The UiManager owns the scrim (full-rect Control inside its own
## CanvasLayer above the game, so it always covers the whole screen —
## bug fix: the old scrim scrolled with the world camera and only covered
## part of the screen).
func _blur_game(on: bool) -> void:
	var ui := get_node_or_null("../../UiManager")
	if ui:
		ui.scrim.visible = on


## While paused, eat gameplay input so nothing reaches the player. The
## "pause_game" (M) events themselves are NEVER eaten — the UiManager's
## _unhandled_input must still receive them to close the HUD, which was
## the M softlock (bug fix: key release events were swallowed here).
func _input(event: InputEvent) -> void:
	if not _open:
		return
	if event.is_action("pause_game"):
		return
	if event is InputEventKey or event is InputEventJoypadButton \
			or event is InputEventJoypadMotion:
		get_viewport().set_input_as_handled()
