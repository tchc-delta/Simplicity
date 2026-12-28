extends CanvasLayer
## Main Menu HUD (Proj_NewFeatures): loads at the start of the game, or
## when the player clicks "Back To Menu" in the Settings HUD. Two
## same-sized rectangle buttons (length longer than width), one above the
## other, centred in the middle of the screen: "Start Game" (enter Level 1)
## and "Settings" (open the Settings HUD).
##
## The node tree is authored in main_menu_hud.tscn so it is editable in
## the 2D Workspace; this script only wires signals.

signal start_game_pressed     # "Start Game" / "Restart Game"
signal continue_pressed       # "Continue Level"
signal settings_pressed

@onready var start_button: Button = $Panel/VBox/StartButton
@onready var continue_button: Button = $Panel/VBox/ContinueButton
@onready var settings_button: Button = $Panel/VBox/SettingsButton

## Proj_Additions: after the player pauses and returns to the main menu,
## the start button reads "Restart Game" (restart from Level 1 with all
## abilities reset) and a "Continue Level" button appears under it,
## resuming the level the player left (hidden while at Level 1).
var returning_from_game := false:
	set(v):
		returning_from_game = v
		_refresh_buttons()

@export var level_reached: int = 1   # level the Continue button resumes


func _ready() -> void:
	# Proj_Additions v1.6: the main-menu music loops from the menu's first
	# frame (game.gd's level entries swap it for the level tracks)
	_audio_music(&"main_menu")
	HudTheme.style_button(start_button)
	HudTheme.style_button(continue_button)
	HudTheme.style_button(settings_button)
	start_button.pressed.connect(func() -> void: start_game_pressed.emit())
	continue_button.pressed.connect(func() -> void: continue_pressed.emit())
	settings_button.pressed.connect(func() -> void: settings_pressed.emit())
	_refresh_buttons()


func _refresh_buttons() -> void:
	# Level 1 with nothing in progress reads "Start Game" and hides the
	# Continue button; anything further is "Restart Game" + "Continue"
	var in_progress := returning_from_game or level_reached > 1
	start_button.text = "Restart Game" if in_progress else "Start Game"
	continue_button.visible = in_progress


## Runtime-safe audio shims (the --script tools run without autoloads).
func _audio_sfx(id: StringName) -> void:
	var am := get_node_or_null("/root/AudioManager")
	if am:
		am.play_sfx(id)

func _audio_music(id: StringName) -> void:
	var am := get_node_or_null("/root/AudioManager")
	if am:
		am.play_music(id)

func _audio_stop_music() -> void:
	var am := get_node_or_null("/root/AudioManager")
	if am:
		am.stop_music()

func _audio_music_paused(on: bool) -> void:
	var am := get_node_or_null("/root/AudioManager")
	if am:
		am.set_music_paused(on)
