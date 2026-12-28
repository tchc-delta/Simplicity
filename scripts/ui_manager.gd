class_name UiManager
extends Node
## UI flow manager: owns the Main Menu HUD, the Settings HUD, the Pause
## HUD, the in-game settings button and the menu backdrop player.
##
## Flow:
##   - game starts -> Main Menu HUD over a backdrop where the player
##     sprite walks left-to-right in a loop (camera off, gameplay input
##     locked except "M")
##   - "Start Game" -> hide menu, init Level 1 (camera follows again)
##   - "M" / settings button -> Pause HUD (pause + scrim)
##   - "M" again / Resume -> exit pause
##   - "Back to Menu" -> unload the level, show the Main Menu HUD
##
## Bug fixes (Proj_Bugs v1.2):
##   - M softlock: the whole UI tree runs with PROCESS_MODE_ALWAYS so it
##     keeps working while the SceneTree is paused; the pause HUD's input
##     filter no longer eats the "pause_game" (M) events themselves.
##   - The scrim is a full-rect Control inside a dedicated CanvasLayer,
##     so it always covers the whole screen (the old scrim sat in the
##     world canvas and scrolled with the camera).
##   - The settings button now lives at the bottom-centre of the screen
##     inside the UI layer (it used to be placed in world space at the
##     top-left of the map).
##
## Bug fix (Proj_Bugs v1.4):
##   - M on the Settings HUD softlocked when the HUD was opened from the
##     Main Menu (the settings vanished and nothing replaced them). The
##     manager now remembers the screen the settings were opened from
##     (main menu or game) and "M" returns to exactly that screen.

signal game_started

const MAIN_MENU_SCENE := preload("res://scenes/huds/main_menu_hud.tscn")
const SETTINGS_SCENE := preload("res://scenes/huds/settings_hud.tscn")
const PAUSE_SCENE := preload("res://scenes/huds/pause_hud.tscn")

## Screens the Settings HUD can be opened from.
enum Screen { MAIN_MENU, GAME }

var _in_game := false
## Screen the Settings HUD was opened from; "M" returns to it.
var _settings_from: int = Screen.MAIN_MENU
var _menu_walk_dir := 1.0

var main_menu: CanvasLayer
var settings_hud: CanvasLayer
var pause_hud: CanvasLayer
var settings_button: Button
var scrim: ColorRect


func _ready() -> void:
	# the UI must keep working while the SceneTree is paused (M softlock fix)
	process_mode = Node.PROCESS_MODE_ALWAYS

	main_menu = MAIN_MENU_SCENE.instantiate()
	settings_hud = SETTINGS_SCENE.instantiate()
	pause_hud = PAUSE_SCENE.instantiate()
	main_menu.process_mode = Node.PROCESS_MODE_ALWAYS
	settings_hud.process_mode = Node.PROCESS_MODE_ALWAYS
	pause_hud.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(main_menu)
	add_child(settings_hud)
	add_child(pause_hud)

	main_menu.start_game_pressed.connect(_on_start_game)
	main_menu.continue_pressed.connect(_on_continue_game)
	main_menu.settings_pressed.connect(_on_menu_settings)
	pause_hud.resume_pressed.connect(_on_resume)
	pause_hud.back_to_menu_pressed.connect(_on_back_to_menu)
	settings_hud.back_to_menu_pressed.connect(_on_settings_back_to_menu)

	# --- scrim layer: a dedicated CanvasLayer above the game so the dark
	# scrim always covers the whole screen regardless of the camera
	var scrim_layer := CanvasLayer.new()
	scrim_layer.name = "ScrimLayer"
	scrim_layer.layer = 15
	scrim_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(scrim_layer)
	scrim = ColorRect.new()
	scrim.name = "Scrim"
	scrim.color = Color(0.05, 0.05, 0.08, 0.6)
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	scrim.visible = false
	scrim_layer.add_child(scrim)

	# --- in-game settings button, BOTTOM-CENTRE of the screen in the UI
	# layer (bug fix: it used to sit in world space at the map's top-left)
	var button_layer := CanvasLayer.new()
	button_layer.name = "ButtonLayer"
	button_layer.layer = 12
	button_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(button_layer)
	settings_button = Button.new()
	settings_button.name = "SettingsButton"
	var tex := TextureRect.new()
	tex.name = "Icon"
	tex.texture = load("res://assets/sprites/button_settings.png")
	tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tex.anchor_bottom = 0.5
	tex.anchor_top = 0.5
	tex.anchor_left = 0.5
	tex.anchor_right = 0.5
	tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex.custom_minimum_size = Vector2(36, 36)
	tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	settings_button.add_child(tex)
	settings_button.custom_minimum_size = Vector2(52, 52)
	settings_button.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	settings_button.grow_horizontal = Control.GROW_DIRECTION_BOTH
	settings_button.grow_vertical = Control.GROW_DIRECTION_BEGIN
	settings_button.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	settings_button.offset_top -= 12.0
	# white inner, normal grey outline
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color.WHITE
	sb.border_color = Color(0.55, 0.55, 0.55)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(26)
	settings_button.add_theme_stylebox_override("normal", sb)
	var sbh: StyleBoxFlat = sb.duplicate()
	sbh.bg_color = Color(0.95, 0.95, 0.95)
	settings_button.add_theme_stylebox_override("hover", sbh)
	var sbp: StyleBoxFlat = sb.duplicate()
	sbp.bg_color = Color(0.88, 0.88, 0.88)
	settings_button.add_theme_stylebox_override("pressed", sbp)
	settings_button.pressed.connect(_on_in_game_settings)
	settings_button.visible = false
	button_layer.add_child(settings_button)

	_show_menu()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause_game"):
		if settings_hud.visible:
			# Proj_Bugs v1.4: back to the screen the settings came from
			_close_settings()
		elif pause_hud.is_open():
			_on_resume()
		elif _in_game:
			_open_pause()
		get_viewport().set_input_as_handled()


# ------------------------------------------------------------------ flow
func _show_menu() -> void:
	_in_game = false
	_audio_music(&"main_menu")
	main_menu.visible = true
	settings_hud.visible = false
	pause_hud.close_pause()
	scrim.visible = false
	settings_button.visible = false
	var game := get_tree().current_scene
	if game and game.has_method("enter_menu_backdrop"):
		game.enter_menu_backdrop()


func _on_continue_game() -> void:
	# Proj_Additions: "Continue Level" resumes the level the player left
	# off at (its initial spawn); the game.gd listens and inits it
	main_menu.visible = false
	settings_button.visible = true
	_in_game = true
	var game := get_tree().current_scene
	if game and game.has_method("leave_menu_backdrop"):
		game.leave_menu_backdrop()
	if game and "level" in game:
		game.level = main_menu.level_reached
	game_started.emit()


func _on_start_game() -> void:
	main_menu.visible = false
	settings_button.visible = true
	_in_game = true
	# game.gd listens to game_started and runs init_level itself
	var game := get_tree().current_scene
	if game and game.has_method("leave_menu_backdrop"):
		game.leave_menu_backdrop()
	game_started.emit()


func _on_menu_settings() -> void:
	_open_settings(Screen.MAIN_MENU)


## Open the Settings HUD and remember where from, so "M" can bring the
## user back (Proj_Bugs v1.4).
func _open_settings(from: int) -> void:
	_settings_from = from
	if from == Screen.MAIN_MENU:
		main_menu.visible = false
	settings_hud.show_settings()
	_audio_music_paused(true)
	if from == Screen.GAME:
		_open_pause_from_settings()


## "M" on the Settings HUD: return to the screen it was opened from.
func _close_settings() -> void:
	settings_hud.hide_settings()
	_audio_music_paused(false)
	if _settings_from == Screen.MAIN_MENU:
		# nothing is paused behind the menu: just show the menu again
		main_menu.visible = true
	else:
		_on_resume()


func _on_settings_back_to_menu() -> void:
	settings_hud.hide_settings()
	if _settings_from == Screen.MAIN_MENU:
		main_menu.visible = true
	else:
		# opened in-game: Back to Menu ends the current level
		_back_to_menu()


func _on_in_game_settings() -> void:
	if pause_hud.is_open():
		return
	_open_settings(Screen.GAME)


func _open_pause_from_settings() -> void:
	pause_hud.open_pause()
	pause_hud.visible = false   # only the settings HUD shows


func _open_pause() -> void:
	pause_hud.open_pause()
	scrim.visible = true
	_audio_music_paused(true)


func _on_resume() -> void:
	pause_hud.close_pause()
	settings_hud.hide_settings()
	scrim.visible = false
	_audio_music_paused(false)


func _on_back_to_menu() -> void:
	_on_resume()
	_back_to_menu()


func _back_to_menu() -> void:
	var game := get_tree().current_scene
	if game and game.has_method("unload_old_level"):
		game.unload_old_level()
	if game and "level" in game:
		main_menu.level_reached = maxf(1, game.level)
	main_menu.returning_from_game = game != null and _in_game
	_show_menu()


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
