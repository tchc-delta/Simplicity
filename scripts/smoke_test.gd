extends Node
## Automated smoke test (runs headless via `godot --headless -- --smoke`).
## One sequential coroutine: boots the game at the Main Menu, exercises the
## menu -> settings -> keybinds flow, presses Start Game, simulates the
## moveset (move/jump/block/dash/slash/laser), then checks every item of the
## v1.4 ABC files in a live level:
##   B1 laser beam visible with hitbox visuals off + 10 px recoil
##   B2 "M" on the Settings HUD returns to the screen it came from
##   C1 player slash crescent = player_slash_crescent.png, flips with facing
##   C2 death chunks scatter at 256 px/s under gravity for 1 s
##   C3 dark-grey keybinds list with light-grey text (settings_hud)
##   C4 _quick_fall: S on the ground only blocks; in mid-air also adds fall
##      acceleration; no hitbox / sprite change
##   C5 roll hit-range extends from the boss centre over the whole wind-up
##   C6 the roll is unblockable: full damage, red flash, 2 s disabled
##   C7 _windupNormal (green) vs _windupUnblockable (red); only the roll
##   A1 enemy slash crescent (square + boss_circle), tinted sprite_colour
##   A2 close button on both keybinds screens
##   A3 dash lines once a second while the boss rolls, 1 s each
## plus the older regressions (blocked melee, IDLE, projectile direction,
## hitbox toggle is visual-only, boss bar linger, back to menu).
## Prints "SMOKE: ..." lines and quits 0 only if every check passed.

const WATCHDOG_SECONDS := 300.0
const DT := 1.0 / 60.0
const OPEN_GROUND := Vector2(400.0, 168.0)   # flat spawn-surface run (row 3 top y=192)
const CHUNK_SAMPLE_SPACING := 0.03   # process seconds between death-chunk samples


var _failures: Array[String] = []
var _checks := 0
var _finished := false
var _game: Node
var _ui: UiManager
var _game_hud: CanvasLayer
var _player: Player
var _boss: BossCircle
var _proc_time := 0.0


func _ready() -> void:
	# only activate when launched with the --smoke argument
	if not "--smoke" in OS.get_cmdline_user_args():
		return
	# keep ticking while the Pause HUD pauses the tree
	process_mode = Node.PROCESS_MODE_ALWAYS
	# headless starts with a tiny window: give the HUD its authored
	# 1280x720 layout so the close button lands on screen for the click checks
	get_window().size = Vector2i(1280, 720)
	# a runtime error inside the coroutine would abort it silently: the
	# watchdog turns that into a failure instead of a hang
	var watchdog := get_tree().create_timer(WATCHDOG_SECONDS, true, false, true)
	watchdog.timeout.connect(_on_watchdog)
	_run()


## The engine's process delta, accumulated. Tweens step on process frames
## (after the process_frame signal, before this node's _process), so
## tween-driven motion is sampled right after `await process_frame` and
## measured against this clock. Headless runs far fewer or more process
## frames than physics frames depending on load, so per-physics-frame
## samples of a tween are meaningless.
func _process(delta: float) -> void:
	_proc_time += delta


func _run() -> void:
	await _steps(3)
	_game = get_tree().current_scene
	_ui = _game.get_node_or_null("UiManager")
	_game_hud = _game.get_node_or_null("HUD")
	if _ui == null:
		_fail("UiManager not spawned (no Main Menu flow)")
		_finish()
		return
	print("SMOKE: booted (godot %s, display %s)" % [Engine.get_version_info().string, OS.get_name()])

	await _test_menu()
	await _test_menu_settings_flow()      # B2 (menu), C3, A2 (settings)
	await _test_start_game()
	await _test_gate_seal()               # v1.6.1: seal waits for the doorway
	await _test_moveset()
	await _test_pause_flow()              # pause / resume, A2 (pause HUD)
	await _test_in_game_settings()        # B2 (game)
	await _test_hitbox_toggle()
	await _test_quick_fall()              # C4
	await _test_slash_crescent()          # C1
	await _test_laser()                   # B1
	await _test_blocked_melee()
	await _test_idle_state()
	await _test_projectile()
	await _test_death_chunks()            # C2
	await _test_boss()                    # C5, C6, C7, A1, A3 + bar linger
	await _test_back_to_menu()
	_finish()


# ==================================================================== menu
func _test_menu() -> void:
	_player = get_tree().get_first_node_in_group(Constants.GROUP_PLAYER) as Player
	if not _check(_player != null, "player exists in the menu backdrop"):
		_finish()
		return
	_check(_ui.main_menu.visible, "game boots to the Main Menu HUD")
	var x0 := _player.global_position.x
	Input.action_press("move_right")
	await _steps(6)
	Input.action_release("move_right")
	_check(_player.global_position.x - x0 > 10.0, "menu backdrop player walks left-to-right")
	_check(_player.menu_walk, "menu_walk is set on the menu")
	_check(_player.ability_locked, "abilities are locked on the menu")
	_check(_player.hp == Constants.PLAYER_MAX_HP, "menu backdrop player keeps full HP")
	print("SMOKE: -- menu backdrop checked")


## B2 from the Main Menu, C3 (list colours) and A2 (close button) on the
## Settings HUD.
func _test_menu_settings_flow() -> void:
	var sh: CanvasLayer = _ui.settings_hud
	var list: RichTextLabel = sh.keybinds_list
	var close: Button = sh.keybinds_close

	# --- B2: settings from the menu, then the M key
	_ui._on_menu_settings()
	await _steps(2)
	_check(sh.visible and not _ui.main_menu.visible, "Settings HUD opens from the menu and hides the menu")
	await _tap_key(KEY_M)
	_check(not sh.visible, "B2: M closes the Settings HUD opened from the menu")
	_check(_ui.main_menu.visible, "B2: M returns to the Main Menu (no softlock)")
	_check(not get_tree().paused and not _ui.pause_hud.is_open(), "B2: the menu is not paused after closing the settings")

	# --- the settings' own "Back to Menu" button, opened from the menu
	_ui._on_menu_settings()
	await _steps(2)
	_ui._on_settings_back_to_menu()
	await _steps(2)
	_check(_ui.main_menu.visible and not sh.visible, "settings opened from the menu: Back to Menu returns to the menu")

	# --- C3: dark-grey background, light-grey text
	_ui._on_menu_settings()
	await _steps(2)
	var sb := list.get_theme_stylebox("normal")
	if sb is StyleBoxFlat:
		var bg: Color = (sb as StyleBoxFlat).bg_color
		# v1.6: the HUD palette is the user's cyan theme (HudTheme.CYAN_BG
		# 0.098/1.0/0.918) -- the old dark-grey checks were retargeted to
		# the new design instead of reverting it
		_check(absf(bg.r - 0.234) < 0.05 and absf(bg.g - 0.83) < 0.05 and absf(bg.b - 0.945) < 0.05 and bg.a > 0.99,
			"C3: KeybindsList background is the HUD cyan %s" % bg)
		_check(bg.get_luminance() > 0.5, "C3: the list background reads as bright (luminance %.2f)" % bg.get_luminance())
	else:
		_fail("C3: KeybindsList has no StyleBoxFlat background (got %s)" % sb)
	var fg := list.get_theme_color("default_color")
	_check(fg.r < 0.2 and fg.g < 0.2 and fg.b > 0.3 and fg.a > 0.99, "C3: KeybindsList text is dark blue %s" % fg)
	_check(fg.get_luminance() < 0.4, "C3: the list text reads as dark (luminance %.2f)" % fg.get_luminance())

	# --- A2: the close button of the keybinds screen
	_check(not sh.keybinds_popup.visible and not close.visible, "A2: keybinds screen starts hidden")
	sh._toggle_keybinds()
	await _steps(2)
	_check(sh.keybinds_popup.visible, "View Keybinds opens the keybinds screen")
	_check(close.visible, "A2: the close button is shown with the keybinds screen")
	_check(close.text == "X", "A2: the close button is labelled \"X\" (%s)" % close.text)
	var ms := close.custom_minimum_size
	_check(ms.x > 0.0 and ms.x <= 40.0 and absf(ms.x - ms.y) < 0.01, "A2: the close button is small and square %s" % ms)
	var popup: Control = sh.keybinds_popup
	var popup_rect := popup.get_global_rect()
	var close_rect := close.get_global_rect()
	_check(popup_rect.encloses(close_rect), "A2: the close button sits inside the keybinds screen")
	_check(popup_rect.end.x - close_rect.end.x <= 12.0 and close_rect.position.y - popup_rect.position.y <= 12.0,
		"A2: the close button sits in the top-right corner (popup %s, button %s)" % [popup_rect, close_rect])
	_check(absf(close_rect.size.x - close_rect.size.y) < 0.5, "A2: the close button is drawn square %s" % close_rect.size)
	var bsb := close.get_theme_stylebox("normal")
	if _check(bsb is StyleBoxFlat, "A2: close button has a flat style box"):
		var bbg: Color = (bsb as StyleBoxFlat).bg_color
		_check(absf(bbg.r - HudTheme.BUTTON_NORMAL.r) < 0.01 and absf(bbg.g - HudTheme.BUTTON_NORMAL.g) < 0.01
			and absf(bbg.b - HudTheme.BUTTON_NORMAL.b) < 0.01, "A2: close button is normal grey %s" % bbg)
		_check((bsb as StyleBoxFlat).get_corner_radius(CORNER_TOP_LEFT) == 0, "A2: close button has square corners")
	var font_col := close.get_theme_color("font_color")
	_check(font_col.r < 0.05 and font_col.g < 0.05 and font_col.b < 0.05, "A2: the X is black %s" % font_col)
	_check(list.text.contains("Jump") and list.text.contains("Block"), "C3/A2: the list shows the keybinds")
	# a REAL mouse click on the button centre
	await _click(close)
	_check(not sh.keybinds_popup.visible and not close.visible, "A2: clicking X closes the keybinds screen")
	_check(sh.visible and _ui.settings_hud.visible, "A2: the user is back on the Settings screen")
	# toggling again re-shows both; hide_settings drops both
	sh._toggle_keybinds()
	await _steps(1)
	_check(sh.keybinds_popup.visible and close.visible, "A2: View Keybinds re-opens the screen and its button")
	await _tap_key(KEY_M)
	_check(not sh.keybinds_popup.visible and not close.visible, "A2: closing the settings hides the keybinds screen too")
	_check(_ui.main_menu.visible, "B2: M on the settings screen returns to the menu")
	print("SMOKE: -- menu settings flow checked (B2 menu, C3, A2 settings)")


# ============================================================= start game
func _test_start_game() -> void:
	_ui._on_start_game()
	await _steps(4)
	_player = get_tree().get_first_node_in_group(Constants.GROUP_PLAYER) as Player
	if not _check(_player != null and not _player.menu_walk, "Start Game enters the level with gameplay input"):
		_finish()
		return
	_check(not _ui.main_menu.visible, "the Main Menu is hidden in game")
	var enemies := get_tree().get_nodes_in_group(Constants.GROUP_ENEMIES)
	_check(enemies.size() >= 7, "level 1 spawned its enemies (%d)" % enemies.size())
	_check(get_tree().get_nodes_in_group(Constants.GROUP_LEVEL).size() == 1, "exactly one level scene is loaded")
	for e in enemies:
		if e is BossCircle:
			_boss = e
	_check(_boss != null, "boss_circle spawned")
	# any pentagon that can see the open ground the tests use: keep it
	# from shooting into them
	for p0 in get_tree().get_nodes_in_group(Constants.GROUP_ENEMIES):
		if p0 is MinionPentagon and absf(p0.global_position.y - OPEN_GROUND.y) < 600.0:
			p0.detection_range_x = 0.0
	print("SMOKE: -- start game ok, player at ", _player.global_position)


func _test_moveset() -> void:
	# run right for ~1 s
	var x0 := _player.global_position.x
	Input.action_press("move_right")
	await _steps(60)
	Input.action_release("move_right")
	_check(_player.global_position.x > x0 + 100.0, "moved right (%.0f px)" % (_player.global_position.x - x0))
	_check(_player.facing == 1, "facing follows the movement")
	# jump (velocity applies on the frame after the press)
	await _steps(20)
	Input.action_press("jump")
	await _steps(3)
	Input.action_release("jump")
	_check(_player.velocity.y < 0.0, "jumped, v = %.0f" % _player.velocity.y)
	await _steps(50)
	# block (hold S): shield, half speed, attacks disabled
	Input.action_press("block")
	await _steps(8)
	_check(_player.is_blocking(), "block detected")
	_check(_player._shield.visible, "block shield shown")
	_check(absf(_player._current_speed() - Constants.PLAYER_SPEED * 0.5) < 0.5, "block halves the movement speed")
	var cd_before := _player._cd_slash
	Input.action_press("slash")
	await _steps(3)
	Input.action_release("slash")
	_check(_player._cd_slash <= cd_before, "slash unusable while blocking")
	Input.action_release("block")
	await _steps(2)
	# dash
	Input.action_press("dash")
	await _steps(6)
	Input.action_release("dash")
	_check(_player._cd_dash > 0.0, "dashed, dash CD = %.2f" % _player._cd_dash)
	await _steps(10)
	# slash
	Input.action_press("slash")
	await _steps(6)
	Input.action_release("slash")
	_check(_player._cd_slash > 0.0, "slashed, slash CD = %.2f" % _player._cd_slash)
	# let the cooldowns run out so the next laser checks are not masked
	await _steps(40)
	_check(_player._cd_slash == 0.0 and _player._cd_dash == 0.0, "cooldowns ran out before the laser test")
	# laser (front-lag then fires); while the beam winds up only Dash and
	# movement are usable -- pressed while both cooldowns are clear
	Input.action_press("laser")
	await _steps(4)
	Input.action_release("laser")
	_check(_player._cd_laser > 0.0, "laser cooldown started")
	_check(_player.ability_locked, "abilities are locked during the laser wind-up")
	Input.action_press("slash")
	await _steps(3)
	Input.action_release("slash")
	_check(_player._cd_slash == 0.0, "slash refused while locked during the laser wind-up")
	Input.action_press("dash")
	await _steps(3)
	Input.action_release("dash")
	_check(_player._cd_dash > 0.0, "dash stays usable during the laser wind-up")
	await _steps(55)
	_check(_player._cd_laser > 0.0, "laser fired (CD = %.2f)" % _player._cd_laser)
	_check(not _player.ability_locked, "ability lock released after the laser fired")
	print("SMOKE: -- moveset checked")


# ================================================================== pause
## Pause HUD through a REAL M key event, the keybinds close button over it
## (A2), resume through M again.
func _test_pause_flow() -> void:
	await _tap_key(KEY_M)
	_check(_ui.pause_hud.is_open(), "M key opens the Pause HUD")
	_check(get_tree().paused, "game is paused while the Pause HUD is open")
	await _steps(3)
	var pos := _player.global_position
	Input.action_press("move_right")
	await _steps(10)
	Input.action_release("move_right")
	_check(_player.global_position.distance_to(pos) < 0.5, "player does not move while paused")
	# A2 on the pause HUD
	var ph: CanvasLayer = _ui.pause_hud
	ph._toggle_keybinds()
	await _steps(2)
	_check(ph.keybinds_popup.visible and ph.keybinds_close.visible, "A2: pause keybinds screen opens with its close button")
	await _click(ph.keybinds_close)
	_check(not ph.keybinds_popup.visible and not ph.keybinds_close.visible, "A2: X closes the keybinds screen over the Pause HUD")
	_check(ph.is_open() and ph.visible and get_tree().paused, "A2: the user is back on the Pause HUD, still paused")
	await _tap_key(KEY_M)
	_check(not _ui.pause_hud.is_open() and not get_tree().paused, "M key resumes the game")
	await _steps(2)
	_check(not _ui.pause_hud.visible and not _ui.scrim.visible, "pause HUD and scrim are hidden after resume")
	print("SMOKE: -- pause flow checked (A2 pause HUD)")


## B2 in game: settings opened from the in-game settings button.
func _test_in_game_settings() -> void:
	_ui._on_in_game_settings()
	await _steps(2)
	_check(_ui.settings_hud.visible and get_tree().paused, "in-game settings show over a paused game")
	_check(_ui.pause_hud.is_open() and not _ui.pause_hud.visible, "the Pause HUD is open but hidden behind the settings")
	await _tap_key(KEY_M)
	_check(not _ui.settings_hud.visible, "B2: M closes the in-game Settings HUD")
	_check(not get_tree().paused and not _ui.pause_hud.is_open(), "B2: M returns to the game (unpaused)")
	_check(not _ui.main_menu.visible, "B2: the Main Menu is NOT shown when returning to the game")
	_check(not _ui.scrim.visible and _ui.settings_button.visible, "B2: in-game UI is back to the playing state")
	await _steps(2)
	var px := _player.global_position.x
	Input.action_press("move_right")
	await _steps(6)
	Input.action_release("move_right")
	_check(_player.global_position.x > px + 5.0, "the player moves again after the settings round-trip")
	print("SMOKE: -- in-game settings checked (B2 game)")


# ======================================================= hitbox toggle
func _test_hitbox_toggle() -> void:
	var m := _square_near(1376.0)
	if not _check(m != null, "a minion_square exists for the hitbox-toggle probe"):
		return
	var settings := get_node("/root/GameSettings")
	var hp0 := m.hp
	m.take_damage(1.0, 0.0, 1)
	_check(absf(hp0 - m.hp - 1.0) < 0.001, "damage applies with hitbox visuals enabled")
	settings.set_hitbox_visuals_visible(false)
	m.take_damage(1.0, 0.0, 1)
	_check(absf(hp0 - m.hp - 2.0) < 0.001, "damage applies with hitbox visuals disabled (toggle is visual-only)")
	_check(not settings.hitbox_visuals_visible, "hitbox visuals are off")
	settings.set_hitbox_visuals_visible(true)
	_check(settings.hitbox_visuals_visible, "hitbox visuals are back on")
	m.hp = m.max_hp
	m.global_position = Vector2(1376.0, 164.0)
	m.state = MinionBase.State.PATROL
	m._knock_time = 0.0
	m.velocity = Vector2.ZERO
	print("SMOKE: -- hitbox toggle checked")


# ==================================================================== C4
func _test_quick_fall() -> void:
	_check(_player.has_method("_quick_fall"), "C4: player.gd has _quick_fall")
	_check(not _player.has_method("_apply_crouch"), "C4: _apply_crouch is gone")
	var rect := _player.shape.shape as RectangleShape2D
	var sprite_scale := _player.sprite.scale
	var walk_scale := _player._walk_anim.scale
	# --- on the ground: S only blocks, nothing is resized
	_player.global_position = OPEN_GROUND
	_player.velocity = Vector2.ZERO
	_player._invuln = 99.0
	await _steps(8)
	_check(_player.is_on_floor(), "C4: player stands on the ground for the ground check")
	var shape0: Vector2 = rect.size
	var pos0: Vector2 = _player.shape.position
	Input.action_press("block")
	await _steps(10)
	_check(_player.is_blocking(), "C4: holding S on the ground blocks")
	_check(_player._shield.visible, "C4: the shield is up on the ground")
	_check(rect.size == shape0 and shape0 == Vector2(48.0, 48.0), "C4: hitbox stays %s while blocking on the ground" % rect.size)
	_check(_player.shape.position == pos0, "C4: hitbox offset unchanged while blocking on the ground")
	_check(_player.sprite.scale == sprite_scale and _player._walk_anim.scale == walk_scale, "C4: sprite size unchanged while blocking on the ground")
	_check(absf(_player._current_speed() - Constants.PLAYER_SPEED * 0.5) < 0.5, "C4: blocking on the ground halves the speed")
	Input.action_release("block")
	await _steps(2)
	_check(not _player.is_blocking() and rect.size == Vector2(48.0, 48.0), "C4: releasing S restores the block state, hitbox still 48x48")
	# --- mid-air: extra fall acceleration only while S is held
	var g := Constants.GRAVITY
	var extra := Constants.CROUCH_FALL_ACCEL
	var free_gain := await _fall_gain(6, false)
	_check(absf(free_gain - g * DT) < 0.6, "C4: free fall gains %.3f px/frame (gravity %.3f)" % [free_gain, g * DT])
	var held_gain := await _fall_gain(6, true)
	_check(absf(held_gain - (g + extra) * DT) < 0.6, "C4: holding S mid-air adds the fall acceleration: %.3f px/frame (expected %.3f)" % [held_gain, (g + extra) * DT])
	_check(held_gain > free_gain + extra * DT * 0.5, "C4: S mid-air falls visibly faster than free fall")
	_check(rect.size == Vector2(48.0, 48.0) and _player.shape.position == pos0, "C4: hitbox untouched after the mid-air quick fall")
	_check(_player.sprite.scale == sprite_scale and _player._walk_anim.scale == walk_scale, "C4: sprite size untouched after the mid-air quick fall")
	_check(not _player.is_blocking(), "C4: S released, block down")
	await _steps(55)
	_check(_player.is_on_floor(), "C4: player landed back on the ground")
	print("SMOKE: -- quick fall checked (C4)")


## Drops the player from the air and returns the mean per-frame increase of
## velocity.y over `frames` frames, holding S or not.
func _fall_gain(frames: int, hold: bool) -> float:
	if hold:
		Input.action_press("block")
	_player.global_position = Vector2(OPEN_GROUND.x, 0.0)
	_player.velocity = Vector2.ZERO
	await _steps(2)
	var v0 := _player.velocity.y
	await _steps(frames)
	var v1 := _player.velocity.y
	if hold:
		Input.action_release("block")
	await _steps(2)
	return (v1 - v0) / float(frames)


# ==================================================================== C1
func _test_slash_crescent() -> void:
	_player.global_position = OPEN_GROUND
	_player.velocity = Vector2.ZERO
	_player._cd_slash = 0.0
	_player._invuln = 99.0
	Input.action_press("move_right")
	await _steps(2)
	Input.action_release("move_right")
	await _steps(2)
	_check(_player.facing == 1, "C1: the player faces right for the first slash")
	Input.action_press("slash")
	await _steps(2)
	Input.action_release("slash")
	_check_crescents(1)
	await _steps(25)
	_check(_first_by_script(_player, "slash.gd") == null and _trail_crescents().is_empty(),
		"C1: the slash and its crescents are gone after the swing")
	Input.action_press("move_left")
	await _steps(2)
	Input.action_release("move_left")
	_player._cd_slash = 0.0
	await _steps(2)
	_check(_player.facing == -1, "C1: the player faces left for the second slash")
	Input.action_press("slash")
	await _steps(2)
	Input.action_release("slash")
	_check_crescents(-1)
	await _steps(25)
	_check(_first_by_script(_player, "slash.gd") == null and _trail_crescents().is_empty(),
		"C1: the left-facing crescents are gone after the swing")
	# face right again for the laser test
	Input.action_press("move_right")
	await _steps(2)
	Input.action_release("move_right")
	await _steps(2)
	print("SMOKE: -- slash crescent checked (C1)")


## C1: the Slash scene's own crescent and the trail copy in front of the
## player both use player_slash_crescent.png (3 frames) and mirror with the
## facing.
func _check_crescents(facing: int) -> void:
	var slash := _first_by_script(_player, "slash.gd")
	if not _check(slash != null, "C1: the Slash hitbox spawned (facing %d)" % facing):
		return
	_check(slash.facing_dir == facing, "C1: the slash uses the player's facing")
	var scene_crescent := slash.get_node_or_null("CrescentTexture") as AnimatedSprite2D
	_check(scene_crescent != null, "C1: the Slash scene shows a crescent AnimatedSprite2D (facing %d)" % facing)
	var trail: AnimatedSprite2D = null
	var trails := _trail_crescents()
	if not trails.is_empty():
		trail = trails[0]
	_check(trail != null, "C1: the crescent trail spawned in front of the player (facing %d)" % facing)
	var anims: Array = [scene_crescent, trail]
	for anim in anims:
		if anim == null:
			continue
		var frames: SpriteFrames = anim.sprite_frames
		_check(frames.get_frame_count(&"swing") == 3, "C1: the crescent strip has 3 frames (facing %d)" % facing)
		var tex := frames.get_frame_texture(&"swing", 0) as AtlasTexture
		_check(tex != null and tex.atlas.resource_path.ends_with("player_slash_crescent.png"),
			"C1: the crescent texture is player_slash_crescent.png (facing %d)" % facing)
		_check(anim.flip_h == (facing < 0), "C1: the crescent mirrors with the facing (facing %d -> flip_h %s)" % [facing, anim.flip_h])
		_check(anim.is_playing() and anim.animation == &"swing", "C1: the crescent plays its swing (facing %d)" % facing)
		_check(anim.scale == Fx.Crescent_SCALE and anim.offset == Fx.Crescent_OFFSET,
			"C1: the crescent is drawn at the fx crescent scale/offset (facing %d)" % facing)
	if scene_crescent != null and trail != null:
		_check(scene_crescent.global_position.distance_to(trail.global_position) < 0.01,
			"C1: the scene crescent and the trail coincide (facing %d)" % facing)
		var want := _player.global_position + Vector2(facing * Fx.SLASH_CRESCENT_FRONT_OFFSET, 0.0)
		_check(trail.global_position.distance_to(want) < 0.01,
			"C1: the crescent sits %d px in front of the player (facing %d)" % [int(Fx.SLASH_CRESCENT_FRONT_OFFSET), facing])


# ==================================================================== B1
func _test_laser() -> void:
	var settings := get_node("/root/GameSettings")
	_player.global_position = OPEN_GROUND
	_player.velocity = Vector2.ZERO
	_player._cd_laser = 0.0
	_player._invuln = 99.0
	await _steps(3)
	_check(_player.facing == 1, "B1: the player faces right for the laser")
	settings.set_hitbox_visuals_visible(false)
	var x0 := _player.global_position.x
	Input.action_press("laser")
	await _steps(2)
	Input.action_release("laser")
	var laser := _first_by_script(_player, "laser.gd")
	if not _check(laser != null, "B1: the laser winds up with hitbox visuals off"):
		settings.set_hitbox_visuals_visible(true)
		return
	await _steps(10)
	_check(_player.ability_locked, "B1: the laser winds up (abilities locked)")
	_check(laser._windup_rect != null and not laser._windup_rect.visible,
		"B1: the wind-up hitbox rectangle is hidden while the toggle is off")
	_check(laser._windup_rect.is_in_group("hitbox_visuals"), "B1: only the wind-up rectangle follows the hitbox toggle")
	var frames := 0
	while _player.ability_locked and frames < 80:
		await _steps(1)
		frames += 1
	_check(not _player.ability_locked, "B1: the laser fired after its wind-up (%d frames)" % frames)
	var beam: Sprite2D = laser._fire_sprite
	_check(beam != null and is_instance_valid(beam) and beam.visible,
		"B1: the laser beam texture is shown with hitbox visuals off")
	if beam != null and is_instance_valid(beam):
		_check(not beam.is_in_group("hitbox_visuals"), "B1: the beam texture is not tied to the hitbox toggle")
		_check(beam.texture != null and beam.texture.resource_path.ends_with("laser_yellow.png"),
			"B1: the beam uses the laser texture")
		_check(beam.is_visible_in_tree(), "B1: the beam is visible in the tree")
		_check(laser.monitoring, "B1: the laser hitbox stays active")
	await _steps(10)
	var dx := _player.global_position.x - x0
	_check(absf(dx + Constants.LASER_RECOIL_PX) < 1.5, "B1: the player bounced back %.1f px after the shot" % dx)
	settings.set_hitbox_visuals_visible(true)
	# with the toggle on again, the wind-up rectangle shows like before
	_player._cd_laser = 0.0
	Input.action_press("laser")
	await _steps(2)
	Input.action_release("laser")
	var laser2 := _first_by_script(_player, "laser.gd")
	await _steps(8)
	var rect: ColorRect = laser2._windup_rect if laser2 != null else null
	_check(rect != null and rect.visible, "B1: the wind-up rectangle is back with hitbox visuals on")
	var w0: float = rect.size.x if rect != null else -1.0
	await _steps(10)
	var w1: float = rect.size.x if rect != null and is_instance_valid(rect) else -1.0
	_check(w0 >= 0.0 and w1 > w0, "B1: the wind-up rectangle still extends during the wind-up (%.0f -> %.0f)" % [w0, w1])
	frames = 0
	while _player.ability_locked and frames < 80:
		await _steps(1)
		frames += 1
	_check(not _player.ability_locked, "B1: the second laser fired and released the ability lock")
	print("SMOKE: -- laser checked (B1)")


# ======================================================= blocked melee
## A square slashes a blocking player: the hit is halved, the attacker
## bounces back, the telegraph is the blockable (non-red) one and the enemy
## slash crescent shows (C7 blockable side, A1).
func _test_blocked_melee() -> void:
	var m := _square_near(1376.0)
	if not _check(m != null, "a minion_square exists for the blocked-melee check"):
		return
	_player.global_position = OPEN_GROUND
	_player.velocity = Vector2.ZERO
	_player.hp = Constants.PLAYER_MAX_HP
	_player._invuln = 0.0
	_player._disabled_time = 0.0
	await _steps(3)
	m.global_position = OPEN_GROUND + Vector2(-80.0, -4.0)
	m.velocity = Vector2.ZERO
	m.facing = 1
	m.hp = m.max_hp
	m.state = MinionBase.State.PATROL
	m._knock_time = 0.0
	m._bounce_hold = 0.0
	Input.action_press("block")
	await _steps(3)
	_check(_player.is_blocking(), "the player blocks before the melee")
	m._enter_windup()
	await _steps(2)
	_check(m.state == MinionBase.State.WINDUP, "minion_square winds up through _enter_windup()")
	_check(not m.is_attack_unblockable(), "C7: minion_square's slash is a BLOCKABLE attack")
	var mod: Color = m.sprite.modulate
	_check(mod.g >= mod.r - 0.01 and not (mod.r >= 0.99 and mod.g <= 0.1),
		"C7: _windupNormal pulses between the body colour and white (%s)" % mod)
	var start_x := m.global_position.x
	var min_x := start_x
	var hp0 := _player.hp
	var crescent_seen := false
	var telegraph_ok := true
	for i in 40:
		await _steps(1)
		min_x = minf(min_x, m.global_position.x)
		var mm: Color = m.sprite.modulate
		if m.state == MinionBase.State.WINDUP and (mm.g < mm.r - 0.01 or (mm.r >= 0.99 and mm.g <= 0.1)):
			telegraph_ok = false
		# the crescent frees itself once its swing is over (a freed node then
		# reads as null), so it is inspected the moment it appears
		if not crescent_seen:
			var crescent: AnimatedSprite2D = m.get_node_or_null("SlashCrescent") as AnimatedSprite2D
			if crescent != null:
				crescent_seen = true
				_check_enemy_crescent(crescent, m, 1, "A1 (minion_square)")
	_check(telegraph_ok, "C7: the blockable telegraph never flashes red")
	_check(crescent_seen, "A1: minion_square shows the enemy slash crescent when it slashes")
	_check(m.get_node_or_null("SlashCrescent") == null, "A1: the square's crescent is gone once the swing is over")
	_check(absf(hp0 - _player.hp - 0.5) < 0.001, "a blocked melee hit halves the damage (hp %.1f -> %.1f)" % [hp0, _player.hp])
	_check(start_x - min_x >= 10.0, "a blocked melee knocks the attacker back %.1f px" % (start_x - min_x))
	_check(_player.is_blocking() and _player._shield.visible, "the shield is still up after the block")
	_check(not _player.is_disabled(), "a blocked hit does not disable the player")
	Input.action_release("block")
	m.global_position = Vector2(1376.0, 164.0)
	m.state = MinionBase.State.PATROL
	m._knock_time = 0.0
	m._bounce_hold = 0.0
	m.velocity = Vector2.ZERO
	await _steps(2)
	print("SMOKE: -- blocked melee checked (C7 blockable, A1 square)")


# ================================================================== IDLE
func _test_idle_state() -> void:
	var m := _square_near(1376.0)
	if m == null:
		return
	# the square sits on the surface next to the player with dx == 0 but
	# far above it (out of vertical reach) -> the square must stand still.
	# The player drops onto the flat surface run first.
	m.global_position = Vector2(OPEN_GROUND.x, OPEN_GROUND.y - 112.0)
	m.velocity = Vector2.ZERO
	m.state = MinionBase.State.PATROL
	m._knock_time = 0.0
	m._bounce_hold = 0.0
	_player.global_position = OPEN_GROUND
	_player.velocity = Vector2.ZERO
	for i in 12:
		m.velocity = Vector2.ZERO
		m.global_position.y = OPEN_GROUND.y - 112.0
		await get_tree().physics_frame
	_check(_player.is_on_floor(), "the player stands on the flat surface (y %.0f)" % _player.global_position.y)
	var stable := true
	var hover_y := m.global_position.y
	for i in 20:
		# re-pin BEFORE the physics step so gravity cannot sink the square
		# out of the idle window mid-check
		m.velocity = Vector2.ZERO
		m.global_position.y = hover_y
		await get_tree().physics_frame
		if m.state != MinionBase.State.IDLE or absf(m.velocity.x) > 0.01:
			stable = false
	_check(stable, "IDLE holds while the player is directly above the square (state %d, dy %.0f)" % [m.state, _player.global_position.y - m.global_position.y])
	print("SMOKE: -- IDLE state checked")


# ============================================================== projectile
func _test_projectile() -> void:
	var p := _pentagon_near(1696.0)
	if not _check(p != null, "a minion_pentagon exists for the projectile check"):
		return
	_player.global_position = Vector2(p.global_position.x + 300.0, 164.0)
	_player.velocity = Vector2.ZERO
	_player._invuln = 99.0
	p.velocity = Vector2.ZERO
	p.facing = 1
	await _steps(2)
	p._enter_windup()
	await _steps(2)
	_check(p.state == MinionBase.State.WINDUP, "minion_pentagon winds up through _enter_windup()")
	_check(not p.is_attack_unblockable(), "C7: minion_pentagon's projectile is a BLOCKABLE attack")
	var dirs: Array[int] = []
	var seen := {}
	for i in 45:
		await _steps(1)
		for pr in _projectiles():
			if not seen.has(pr):
				seen[pr] = true
				dirs.append(pr.dir)
	_check(dirs.size() >= 1, "the pentagon fired %d projectile(s)" % dirs.size())
	var all_right := not dirs.is_empty()
	for d in dirs:
		if d != 1:
			all_right = false
	_check(all_right, "projectiles fly toward the pentagon's facing (dirs %s)" % [dirs])
	for pr in _projectiles():
		pr.queue_free()
	print("SMOKE: -- projectile checked (C7 blockable)")


# ==================================================================== C2
func _test_death_chunks() -> void:
	var m := _square_near(2272.0)
	if not _check(m != null, "a minion_square exists for the death-chunk check"):
		return
	_player.global_position = OPEN_GROUND
	_player.velocity = Vector2.ZERO
	m.global_position = OPEN_GROUND + Vector2(-120.0, 0.0)
	m.velocity = Vector2.ZERO
	m.state = MinionBase.State.PATROL
	m._knock_time = 0.0
	m._bounce_hold = 0.0
	await _steps(2)
	var x0 := m.global_position.x
	m.take_damage(1.0, 0.5, 1)
	await _steps(2)
	_check(m.global_position.x - x0 >= 10.0, "a hit knocks the minion back %.1f px" % (m.global_position.x - x0))
	seed(4120)   # deterministic scatter for the direction checks
	m.take_damage(99.0, 0.0, 1)
	_check(m._dying, "the minion dies")
	var chunks: Array = []
	var frames := 0
	while chunks.is_empty() and frames < 20:
		await _steps(1)
		frames += 1
		chunks = _chunks()
	if not _check(chunks.size() == Constants.MINION_DEATH_CHUNKS,
			"C2: the minion shatters into %d chunks after %d frames" % [chunks.size(), frames]):
		return
	var speed_ok := true
	var quads := {}
	var upward: Array = []
	for c in chunks:
		var v: Vector2 = c.get_meta(&"velocity")
		if absf(v.length() - Constants.MINION_DEATH_CHUNK_SPEED) > 0.01:
			speed_ok = false
		quads[int(signf(v.x)) * 3 + int(signf(v.y))] = true
		if v.y <= 0.0:
			upward.append(c)
	_check(speed_ok, "C2: every chunk launches at %d px/s" % int(Constants.MINION_DEATH_CHUNK_SPEED))
	_check(quads.size() >= 2, "C2: the chunks scatter in %d different directions (quadrants)" % quads.size())
	_check(upward.size() >= 3, "C2: %d chunks fly up or sideways (used for the gravity check)" % upward.size())
	# The chunks are moved by a tween (see _process): the motion is sampled
	# right after each process_frame signal, at least CHUNK_SAMPLE_SPACING of
	# process time apart, and divided by the engine's own process delta. The
	# floor sits 18-26 px below the launch point (with damped bounces), so an
	# interval only counts while the chunk is still above launch + 12 px.
	var samples: Array = []   # [process time, {chunk: position}]
	var launch_y: Dictionary = {}
	for c in chunks:
		launch_y[c] = (c as Node2D).global_position.y
	while true:
		await get_tree().process_frame
		if not samples.is_empty() and _proc_time - samples.back()[0] < CHUNK_SAMPLE_SPACING:
			continue
		samples.append([_proc_time, _positions(chunks)])
		if samples.size() >= 4:
			break
	var vx_ok := true
	var gravity_ok := true
	var moved := true
	var vx_checks := 0
	var vx_error := 0.0
	var gravity_checks := 0
	var airborne := 99   # fewest clear samples among the up/sideways chunks
	for c in chunks:
		var v: Vector2 = c.get_meta(&"velocity")
		var clear: Array[int] = []
		for k in samples.size():
			if samples[k][1].has(c) and samples[k][1][c].y <= launch_y[c] + 12.0:
				clear.append(k)
		if v.y <= 0.0:
			airborne = mini(airborne, clear.size())
		if not samples[0][1].has(c) or not samples.back()[1].has(c):
			continue
		if samples.back()[1][c].distance_to(samples[0][1][c]) < 3.0:
			moved = false
		for k in range(1, clear.size()):
			var a: int = clear[k - 1]
			var b: int = clear[k]
			var dt: float = samples[b][0] - samples[a][0]
			var dx: float = samples[b][1][c].x - samples[a][1][c].x
			vx_checks += 1
			vx_error = maxf(vx_error, absf(dx / dt - v.x))
			if absf(dx / dt - v.x) > 4.0:
				vx_ok = false
			# vertical speed after step b minus the one after step a; with
			# semi-implicit Euler that difference is GRAVITY * dt exactly
			if k >= 2:
				var p: int = clear[k - 2]
				var dt0: float = samples[a][0] - samples[p][0]
				var vy0: float = (samples[a][1][c].y - samples[p][1][c].y) / dt0
				var vy1: float = (samples[b][1][c].y - samples[a][1][c].y) / dt
				gravity_checks += 1
				if absf((vy1 - vy0) / dt - Constants.GRAVITY) > 0.02 * Constants.GRAVITY:
					gravity_ok = false
	_check(vx_checks >= 9 and vx_ok,
		"C2: the chunks fly at their launch speed (horizontal speed = launch speed, %d intervals, max error %.3f px/s)" % [vx_checks, vx_error])
	_check(moved, "C2: the chunks really move away from the body")
	_check(gravity_checks >= 3 and gravity_ok,
		"C2: gravity bends every upward or sideways chunk's path (vy grows by %d px/s each second, %d intervals)" % [int(Constants.GRAVITY), gravity_checks])
	_check(airborne == samples.size(),
		"C2: the up/sideways chunks stay airborne for the whole sampling window (%d of %d samples)" % [airborne, samples.size()])
	await _steps(50)
	_check(_chunks().size() == Constants.MINION_DEATH_CHUNKS, "C2: the chunks are still flying ~0.9 s after the shatter (%d left)" % _chunks().size())
	await _steps(16)
	_check(_chunks().is_empty(), "C2: the chunks vanish after 1 s under gravity (%d left)" % _chunks().size())
	print("SMOKE: -- death chunks checked (C2)")


# =================================================================== boss
## C5 (extending roll telegraph), C6 (unblockable roll), C7 (wind-up
## colours / block types), A1 (enemy crescent), A3 (dash lines) and the
## boss-bar linger, with the player standing ~90 px left of the Circle.
## v1.6.1 regression: the arena seals only when the player crosses the
## gate INSIDE its doorway. The v1.6 seal logic compared only the player's
## x side of the gate line, and level1's tall tower spawns the player on
## the boss's side of it -- so the boss bar and the boss music appeared
## the instant the level loaded.
func _test_gate_seal() -> void:
	var am := get_tree().root.get_node_or_null("AudioManager")
	_check(not _game._arena_sealed, "the arena is still open at level entry")
	_check(not _game_hud._boss_panel.visible, "the boss bar waits for the arena seal")
	_check(am == null or am.music_id() != &"level1_boss", "the boss music waits for the arena seal")
	_check(_game._boss.dormant, "the boss stays dormant until the arena seals")
	# cross the gate doorway: the gates sit at x=160, y centres
	# -3424..-3296 in level1's tower; step past the line on the boss's
	# side, inside the doorway's y span. v1.7: v1.6.2 grew the crossing
	# threshold to a full unit (game.gd compares player_rel.x + 64), so
	# the crossing point moved with it -- 96 px past the line instead of
	# the old 32 px.
	var gate: StaticBody2D = _game._gates[0]
	_player.global_position = gate.global_position + Vector2(-96.0, 0.0)
	_player.velocity = Vector2.ZERO
	await _steps(3)
	_check(_game._arena_sealed, "crossing the gate doorway seals the arena")
	_check(am == null or am.music_id() == &"level1_boss", "the boss music starts with the seal")
	_check(_game_hud._boss_panel.visible, "the boss bar shows once the arena seals")
	_check(not _game._boss.dormant, "the boss wakes with the seal")
	# park the boss and put the player back on the tests' flat ground: the
	# moveset checks run from OPEN_GROUND, and _test_boss re-runs the whole
	# wake-up flow itself
	_game._boss.dormant = true
	_game._boss.global_position = _game._boss.global_position
	_player.global_position = OPEN_GROUND
	_player.velocity = Vector2.ZERO
	await _steps(4)
	print("SMOKE: -- gate seal checked (v1.6.1 doorway crossing)")


func _test_boss() -> void:
	var boss := _boss
	if not _check(boss != null and is_instance_valid(boss), "boss_circle is alive for the boss checks"):
		return
	print("SMOKE: boss stats: front_lag=%.2f s, attack_rate=%.2f s, detection=%.0f px, max_hp=%.0f, scale=%s" % [boss.attack_front_lag, boss.attack_rate, boss.detection_range_x, boss.max_hp, boss.scale])
	boss.global_position = Vector2(OPEN_GROUND.x + 300.0, OPEN_GROUND.y)
	boss.velocity = Vector2.ZERO
	boss.facing = -1
	boss.state = MinionBase.State.PATROL
	boss._knock_time = 0.0
	boss._bounce_hold = 0.0
	boss.hp = boss.max_hp
	_player.global_position = Vector2(OPEN_GROUND.x + 210.0, OPEN_GROUND.y)
	_player.velocity = Vector2.ZERO
	_player.hp = Constants.PLAYER_MAX_HP
	_player._invuln = 99.0
	_player._disabled_time = 0.0
	await _steps(4)
	_check(boss.is_on_floor() and absf(boss.global_position.x - (OPEN_GROUND.x + 300.0)) < 8.0, "boss_circle stands in its arena (%s)" % boss.global_position)
	_check(_game_hud._boss_panel.visible, "the boss bar shows inside the arena")
	var dist := boss.global_position.distance_to(_player.global_position)
	_check(absf(dist - 90.0) < 16.0, "the player stands ~90 px left of the boss (%.0f px)" % dist)

	# --- cycle 1: a slash (blockable)
	boss._attack_count = 0
	boss.global_position = Vector2(OPEN_GROUND.x + 300.0, OPEN_GROUND.y)
	boss.velocity = Vector2.ZERO
	boss.facing = -1
	boss._enter_windup()
	await _steps(2)
	_check(boss.state == MinionBase.State.WINDUP, "boss_circle winds up through _enter_windup()")
	_check(not boss.is_attack_unblockable(), "C7: boss_circle's slash wind-up is BLOCKABLE")
	_check(boss._roll_hitrange == null, "C5: no roll hit-range during a slash wind-up")
	var green_ok := true
	for i in 20:
		await _steps(1)
		var mm: Color = boss.sprite.modulate
		if mm.g < mm.r - 0.01 or (mm.r >= 0.99 and mm.g <= 0.1):
			green_ok = false
	_check(green_ok, "C7: the slash wind-up pulses between the body colour and white, never red (%s)" % boss.sprite.modulate)
	var crescent: AnimatedSprite2D = null
	var frames := 0
	while crescent == null and frames < 40:
		await _steps(1)
		frames += 1
		crescent = boss.get_node_or_null("SlashCrescent") as AnimatedSprite2D
	_check(crescent != null, "A1: boss_circle shows the enemy slash crescent when it slashes (%d frames into the wind-up)" % (frames + 22))
	if crescent != null:
		_check_enemy_crescent(crescent, boss, -1, "A1 (boss_circle)")
	_check(boss.state != MinionBase.State.WINDUP and boss._attack_count == 1, "the slash was performed (count %d, state %d)" % [boss._attack_count, boss.state])
	_check(boss._roll_hitrange == null, "C5: still no roll hit-range after the slash")
	_check(_player.hp == Constants.PLAYER_MAX_HP, "the player (invulnerable) took no damage in cycle 1")

	# --- cycle 2: the roll (unblockable) against a blocking player
	boss._attack_count = Constants.BOSS_ROLL_EVERY - 1   # next attack is the roll
	boss.global_position = Vector2(OPEN_GROUND.x + 300.0, OPEN_GROUND.y)
	boss.velocity = Vector2.ZERO
	boss.facing = -1
	_player.global_position = Vector2(OPEN_GROUND.x + 210.0, OPEN_GROUND.y)
	_player.velocity = Vector2.ZERO
	_player.hp = Constants.PLAYER_MAX_HP
	_player._invuln = 0.0
	_player._disabled_time = 0.0
	Input.action_press("block")
	await _steps(2)
	_check(_player.is_blocking(), "the player blocks before the roll")
	boss._enter_windup()
	await _steps(1)
	_check(boss.state == MinionBase.State.WINDUP and boss.is_attack_unblockable(), "C7: the roll wind-up is UNBLOCKABLE")
	var rect: Variant = boss._roll_hitrange
	_check(rect != null and is_instance_valid(rect), "C5: the roll hit-range exists during the wind-up")
	var full_len := (BossCircle.ROLL_HITRANGE_BODY + Constants.BOSS_ROLL_DURATION * Constants.BOSS_ROLL_SPEED) * boss.scale.x
	# sample the telegraph every frame until the Circle moves
	var lengths: Array[float] = []
	var near_edge_ok := true
	var height_ok := true
	var monotonic := true
	var red_ok := true
	var white_seen := false
	var roll_start := -1
	frames = 0
	while frames < 90 and roll_start < 0:
		await _steps(1)
		frames += 1
		if boss.state == MinionBase.State.ROLL:
			roll_start = frames
			break
		if rect == null or not is_instance_valid(rect):
			near_edge_ok = false
			break
		var tl: Vector2 = boss.to_global(rect.position)
		var size_px: Vector2 = rect.size * boss.global_scale
		if not lengths.is_empty() and size_px.x < lengths.back() - 0.001:
			monotonic = false
		lengths.append(size_px.x)
		height_ok = height_ok and absf(size_px.y - BossCircle.ROLL_HITRANGE_HEIGHT * boss.scale.x) < 0.01
		near_edge_ok = near_edge_ok and absf(tl.x + size_px.x - boss.global_position.x) < 0.5
		var mm: Color = boss.sprite.modulate
		red_ok = red_ok and mm.r >= 0.99
		if mm.g > 0.95:
			white_seen = true
	_check(roll_start > 0, "C5: the roll starts after the wind-up (%d frames)" % roll_start)
	_check(height_ok, "C5: the hit-range keeps its height (%d px)" % int(BossCircle.ROLL_HITRANGE_HEIGHT * boss.scale.x))
	_check(near_edge_ok, "C5: the hit-range stays anchored at the boss's centre and extends on one side only")
	var lag: float = boss.attack_front_lag
	var lag_frames := int(round(lag * 60.0))
	# the growth is tween-driven (process frames): on a machine slower than
	# 60 FPS several physics frames can share one process frame
	_check(monotonic and lengths.size() >= lag_frames / 2,
		"C5: the hit-range length never shrinks while it grows (%d samples over the %d frames of the %.2f s telegraph)" % [lengths.size(), lag_frames, lag])
	_check(lengths.front() <= 0.25 * full_len and lengths.back() >= 0.85 * full_len,
		"C5: the hit-range extends from the centre (%.0f px) to the far end (%.0f of %.0f px)" % [lengths.front(), lengths.back(), full_len])
	_check(absf(roll_start - 1 - lag_frames) <= 2.0,
		"C5: the extension lasts the whole telegraph (the roll starts at frame %d of %d)" % [roll_start - 1, lag_frames])
	_check(red_ok and white_seen, "C7: _windupUnblockable pulses between bright red and white (%s)" % boss.sprite.modulate)
	await _steps(1)
	_check(boss._roll_hitrange == null, "C5: the hit-range disappears once the boss starts moving")
	_check(boss.velocity.x != 0.0, "the boss rolls")
	# follow the roll: guard break (C6) and dash lines (A3)
	var seen := {}          # dash line id -> [first frame seen, last frame seen]
	var roll_end := -1
	var hit_frame := -1
	var regain_frame := -1
	var blocked_too_early := false
	var hp0 := _player.hp
	frames = roll_start
	var roll_frames_total := roundi(Constants.BOSS_ROLL_DURATION * 60.0)
	var line_interval := roundi(Constants.BOSS_DASH_LINE_INTERVAL * 60.0)
	var watch_until := roll_frames_total + 45   # whole roll + linger margin
	while roll_end < 0 or frames < roll_start + watch_until:
		await _steps(1)
		frames += 1
		for line in _dash_lines():
			var id: int = line.get_instance_id()
			if seen.has(id):
				seen[id][1] = frames
			else:
				seen[id] = [frames, frames]
		if roll_end < 0 and boss.state != MinionBase.State.ROLL:
			roll_end = frames
		if hit_frame < 0 and _player.hp < hp0:
			hit_frame = frames
			_check(absf(hp0 - _player.hp - BossCircle.ROLL_CONTACT_DAMAGE) < 0.001,
				"C6: the unblockable roll deals its full damage to a blocking player (hp %.1f -> %.1f)" % [hp0, _player.hp])
			var pm: Color = _player.sprite.modulate
			_check(pm.r >= 0.99 and pm.g <= 0.05 and pm.b <= 0.05, "C6: the player flashes bright red (%s)" % pm)
			_check(_player.is_disabled(), "C6: the player is disabled after the guard break (%.2f s)" % _player._disabled_time)
			_check(not _player.is_blocking() and not _player._shield.visible, "C6: the shield stays down while S is held")
			_check(absf(_player._current_speed() - Constants.PLAYER_SPEED * Constants.UNBLOCKABLE_SPEED_MULTIPLIER) < 0.5,
				"C6: the player moves at %.1fx speed while disabled (%.0f px/s)" % [Constants.UNBLOCKABLE_SPEED_MULTIPLIER, _player._current_speed()])
			_check(not _player.ability_locked, "C6: attacks stay available while disabled")
			_player._invuln = 99.0   # no further roll hits during the rest of the test
		elif hit_frame > 0 and regain_frame < 0:
			if _player.is_blocking():
				regain_frame = frames
				if frames < hit_frame + 115:
					blocked_too_early = true
	Input.action_release("block")
	_check(hit_frame > 0, "C6: the roll hit the blocking player")
	_check(not blocked_too_early, "C6: blocking stays unavailable for the whole 2 s")
	_check(regain_frame > 0 and regain_frame - hit_frame >= 117 and regain_frame - hit_frame <= 125,
		"C6: blocking comes back after ~2 s (%d frames)" % (regain_frame - hit_frame))
	_check(not _player.is_disabled(), "C6: the player is no longer disabled afterwards")
	var ids := seen.keys()
	ids.sort_custom(func(a: int, b: int) -> bool:
		return seen[a][0] < seen[b][0])
	var sets_expected := roundi(Constants.BOSS_ROLL_DURATION / Constants.BOSS_DASH_LINE_INTERVAL)
	_check(ids.size() % Constants.DASH_SPEED_LINES == 0 and ids.size() >= sets_expected * Constants.DASH_SPEED_LINES,
		"A3: the roll leaves %d dash lines in complete sets of %d (>= %d sets over the %.2f s roll)" % [ids.size(), Constants.DASH_SPEED_LINES, sets_expected, Constants.BOSS_ROLL_DURATION])
	var roll_frames := roundi(Constants.BOSS_ROLL_DURATION * 60.0)
	_check(roll_end - roll_start >= roll_frames - 4 and roll_end - roll_start <= roll_frames + 4,
		"the roll lasts %.2f s (%d frames)" % [Constants.BOSS_ROLL_DURATION, roll_end - roll_start])
	if ids.size() == 2 * Constants.DASH_SPEED_LINES:
		var n := Constants.DASH_SPEED_LINES
		var set1_start: int = seen[ids[0]][0]
		var set1_end: int = seen[ids[0]][1]
		var set2_start: int = seen[ids[n]][0]
		var set2_end: int = seen[ids[n]][1]
		for i in n:
			set1_end = maxf(set1_end, seen[ids[i]][1])
			set2_start = minf(set2_start, seen[ids[n + i]][0])
			set2_end = maxf(set2_end, seen[ids[n + i]][1])
		_check(set1_start <= roll_start + 2, "A3: the first dash lines appear as the roll starts (frame %d, roll frame %d)" % [set1_start, roll_start])
		_check(absf(set2_start - set1_start - float(line_interval)) <= 3.0, "A3: a second set appears %.2f s into the roll (%d frames later)" % [Constants.BOSS_DASH_LINE_INTERVAL, set2_start - set1_start])
		_check(set1_end - set1_start >= 57 and set1_end - set1_start <= 62, "A3: the first set stays for ~1 s (%d frames)" % (set1_end - set1_start))
		_check(set2_end - set2_start >= 57 and set2_end - set2_start <= 62, "A3: the second set stays for ~1 s (%d frames)" % (set2_end - set2_start))
		_check(set2_end > roll_end - 5, "A3: the second set outlives the roll (roll ends at frame %d, lines until %d)" % [roll_end, set2_end])
		_check(_dash_lines().is_empty(), "A3: every dash line is gone 0.75 s after the roll")

	# --- C5: the telegraph goes away if the boss dies mid-wind-up
	boss._attack_count = Constants.BOSS_ROLL_EVERY - 1
	boss.velocity = Vector2.ZERO
	boss.facing = -1
	boss._enter_windup()
	await _steps(10)
	_check(boss._roll_hitrange != null, "the roll telegraph runs again")
	_check(absf(boss.sprite.rotation) > 0.01, "the Circle spins up during the roll wind-up")
	boss.take_damage(999.0, 0.0, 1)
	await _steps(2)
	_check(boss._dying and boss._roll_hitrange == null, "C5: the hit-range is removed when the boss dies mid-wind-up")
	_check(absf(boss.sprite.rotation) < 0.001, "the spin resets when the roll is cancelled")
	var goal := get_tree().get_first_node_in_group(Constants.GROUP_GOAL)
	_check(goal != null and goal.monitoring, "the goal is active once the boss is defeated")
	_check(not boss.is_in_group(Constants.GROUP_ENEMIES), "the defeated boss leaves the enemies group")
	await _steps(58)
	_check(_game_hud._boss_panel.visible, "the boss bar lingers about 1 s after the defeat")
	await _steps(58)
	_check(not _game_hud._boss_panel.visible, "the boss bar is gone afterwards")
	print("SMOKE: -- boss checked (C5, C6, C7 unblockable, A1 boss, A3)")


# ========================================================= back to menu
func _test_back_to_menu() -> void:
	_ui._on_in_game_settings()
	await _steps(2)
	_check(_ui.settings_hud.visible and get_tree().paused, "the in-game settings open again")
	_ui._on_settings_back_to_menu()
	await _steps(4)
	_check(_ui.main_menu.visible and not _ui.settings_hud.visible, "Back to Menu returns from the in-game settings to the Main Menu")
	_check(not get_tree().paused and not _ui.pause_hud.is_open(), "the game is unpaused on the menu")
	_check(get_tree().get_nodes_in_group(Constants.GROUP_LEVEL).is_empty(), "the level was unloaded")
	_check(not _ui.settings_button.visible and not _ui.scrim.visible, "the in-game UI is hidden on the menu")
	var menu_player := get_tree().get_first_node_in_group(Constants.GROUP_PLAYER) as Player
	_check(menu_player != null and menu_player.menu_walk, "the menu backdrop player walks again")
	print("SMOKE: -- back to menu checked")


# ================================================================ helpers
func _steps(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _check(cond: bool, msg: String) -> bool:
	_checks += 1
	if cond:
		print("SMOKE: ok - ", msg)
	else:
		_fail(msg)
	return cond


func _fail(msg: String) -> void:
	_failures.append(msg)
	print("SMOKE FAIL: ", msg)


func _finish() -> void:
	if _finished:
		return
	_finished = true
	for action in ["move_left", "move_right", "jump", "block", "slash", "laser", "dash"]:
		Input.action_release(action)
	if _failures.is_empty():
		print("SMOKE: ALL CHECKS PASSED (%d checks)" % _checks)
		get_tree().quit(0)
	else:
		print("SMOKE FAIL: %d of %d checks failed" % [_failures.size(), _checks])
		get_tree().quit(1)


func _on_watchdog() -> void:
	if _finished:
		return
	_fail("watchdog: the suite did not finish in %d s (a check crashed?)" % int(WATCHDOG_SECONDS))
	_finish()


## A REAL key press/release through the input pipeline (both keycode and
## physical keycode, so it matches however the action is mapped).
func _tap_key(keycode: Key) -> void:
	var press := InputEventKey.new()
	press.keycode = keycode
	press.physical_keycode = keycode
	press.pressed = true
	Input.parse_input_event(press)
	await _steps(2)
	var release := InputEventKey.new()
	release.keycode = keycode
	release.physical_keycode = keycode
	release.pressed = false
	Input.parse_input_event(release)
	await _steps(2)


## A REAL mouse click on the centre of a control: the GUI tracks the
## viewport mouse position, so a motion event goes there first.
func _click(control: Control) -> void:
	var pos := control.get_global_rect().get_center()
	var move := InputEventMouseMotion.new()
	move.position = pos
	move.global_position = pos
	Input.parse_input_event(move)
	await _steps(1)
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		ev.position = pos
		ev.global_position = pos
		Input.parse_input_event(ev)
		await _steps(1)
	await _steps(1)


func _first_by_script(node: Node, file: String) -> Node:
	if node == null:
		return null
	for c in node.get_children():
		var s := c.get_script() as Script
		if s != null and s.resource_path.ends_with(file):
			return c
	return null


func _collect(node: Node, pred: Callable, out: Array) -> void:
	if node == null:
		return
	for c in node.get_children():
		if pred.call(c):
			out.append(c)
		_collect(c, pred, out)


## The crescent trail copies the player leaves in the level.
func _trail_crescents() -> Array:
	var out: Array = []
	_collect(_game, func(c: Node) -> bool:
		return c is AnimatedSprite2D and c.name == "SlashCrescent", out)
	return out


func _dash_lines() -> Array:
	return get_tree().get_nodes_in_group(Constants.GROUP_DASH_LINES)


func _chunks() -> Array:
	var out: Array = []
	_collect(_game, func(c: Node) -> bool:
		return c is Polygon2D and c.has_meta(&"velocity"), out)
	return out


func _projectiles() -> Array:
	var out: Array = []
	_collect(_game, func(c: Node) -> bool:
		var s := c.get_script() as Script
		return s != null and s.resource_path.ends_with("projectile.gd"), out)
	return out


func _positions(nodes: Array) -> Dictionary:
	var out := {}
	for c in nodes:
		if is_instance_valid(c):
			out[c] = c.global_position
	return out


func _square_near(x: float) -> MinionSquare:
	var best: MinionSquare = null
	for e in get_tree().get_nodes_in_group(Constants.GROUP_ENEMIES):
		var m := e as MinionSquare
		if m == null:
			continue
		if best == null or absf(m.global_position.x - x) + absf(m.global_position.y - OPEN_GROUND.y) 				< absf(best.global_position.x - x) + absf(best.global_position.y - OPEN_GROUND.y):
			best = m
	return best


func _pentagon_near(x: float) -> MinionPentagon:
	var best: MinionPentagon = null
	for e in get_tree().get_nodes_in_group(Constants.GROUP_ENEMIES):
		var m := e as MinionPentagon
		if m == null:
			continue
		if best == null or absf(m.global_position.x - x) + absf(m.global_position.y - OPEN_GROUND.y) 				< absf(best.global_position.x - x) + absf(best.global_position.y - OPEN_GROUND.y):
			best = m
	return best


## A1: an enemy's slash crescent uses enemy_slash_crescent.png, is tinted
## with the enemy's sprite_colour and mirrors to its facing.
func _check_enemy_crescent(crescent: AnimatedSprite2D, enemy: MinionBase, facing: int, label: String) -> void:
	var frames: SpriteFrames = crescent.sprite_frames
	_check(frames.get_frame_count(&"swing") == 3, "%s: the enemy crescent strip has 3 frames" % label)
	var tex := frames.get_frame_texture(&"swing", 0) as AtlasTexture
	_check(tex != null and tex.atlas.resource_path.ends_with("enemy_slash_crescent.png"),
		"%s: the texture is enemy_slash_crescent.png" % label)
	_check(crescent.self_modulate.is_equal_approx(enemy.sprite_colour),
		"%s: self_modulate is the enemy's sprite_colour (%s)" % [label, crescent.self_modulate])
	_check(crescent.flip_h == (facing < 0), "%s: the crescent mirrors with the facing (flip_h %s)" % [label, crescent.flip_h])
	_check(signf(crescent.global_position.x - enemy.global_position.x) == float(facing),
		"%s: the crescent is drawn on the attacking side" % label)
	_check(crescent.get_parent() == enemy and crescent.is_playing(), "%s: the crescent hangs on the body and plays" % label)
	_check(crescent.modulate != enemy.sprite_colour, "%s: the tint goes through self_modulate, not modulate" % label)

