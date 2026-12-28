extends Node
## Game manager: loads the current level scene from scenes/levels/, spawns
## everything the level grid declares, runs the boss-gate flow
## (enter arena -> gate seals -> defeat boss -> gate opens + goal activates)
## and handles player death / restart. New levels drop in by adding
## levelN.tscn with a LevelBase root and bumping MAX_LEVELS.

const MAX_LEVELS := 3
const LEVEL_PATH_FMT := "res://scenes/levels/level%d.tscn"

const MINION_SQUARE_SCENE := preload("res://scenes/enemies/minion_square.tscn")
const MINION_PENTAGON_SCENE := preload("res://scenes/enemies/minion_pentagon.tscn")
const GATE_SCENE := preload("res://scenes/gate.tscn")
const PORTAL_SCENE := preload("res://scenes/portal.tscn")
const SIGN_SCENE := preload("res://scenes/sign.tscn")
const FALLING_LEAVES := preload("res://scripts/falling_leaves.gd")
const TRANSFER_SCENE := preload("res://scenes/transfer.tscn")

# Proj_Changes v1.6: every level's boss scene and display name in one
# table -- level 2's boss_star slots in as one more entry
# (MARKER_BOSS_STAR on atlas (7,9) spawns it in a level2 scene).
# v1.7: level 3 adds boss_hexagon (MARKER_BOSS_HEXAGON on atlas (8,9)).
const BOSS_SCENES := {
	1: preload("res://scenes/enemies/boss_circle.tscn"),
	2: preload("res://scenes/enemies/boss_star.tscn"),
	3: preload("res://scenes/enemies/boss_hexagon.tscn"),
}
const BOSS_NAMES := {
	1: "CIRCLE",
	2: "STAR",
	3: "HEXAGON",
}

var level := 1
var _level_node: LevelBase
var _boss: BossBase
var _leaves: Node2D
var _portal: Area2D
var _gates: Array[StaticBody2D] = []
var _arena_sealed := false
var _restarting := false
var _in_menu_backdrop := true

@onready var _player: Player = $Player
@onready var _hud: CanvasLayer = $HUD


func _ready() -> void:
	_player.died.connect(_on_player_died)
	# v4.1.1: the player HUD belongs to the level scenes only; the boot
	# menu hides it (UiManager._show_menu -> enter_menu_backdrop also does)
	_hud.visible = false
	# UI flow: the Main Menu HUD shows at the start; the level loads when
	# the player clicks "Start Game"
	var ui := UiManager.new()
	ui.name = "UiManager"
	add_child(ui)
	ui.game_started.connect(func() -> void:
		level = 1   # "Start Game" always enters at Level 1
		_reset_rewards()
		init_level(level))


# ------------------------------------------------------- menu backdrop
# Bug fix (Proj_Bugs v1.2): in the main menu the player used to fall into
# the void and die in a loop. Now, while the Main Menu is up, the player
# sprite walks left-to-right on a straight path in a loop, teleporting
# back to the left side once it fully leaves the screen; the camera does
# not follow (it follows again in a level), and all gameplay input
# except "M" is locked.
func enter_menu_backdrop() -> void:
	_in_menu_backdrop = true
	# v4.1.1: the player HUD belongs to the level scenes, not the menu
	_hud.visible = false
	_player.menu_walk = true
	_player._cam.enabled = false
	_player.velocity = Vector2.ZERO
	_player.respawn()


func leave_menu_backdrop() -> void:
	if not _in_menu_backdrop:
		return
	_in_menu_backdrop = false
	_hud.visible = true
	_player.menu_walk = false
	_player._cam.enabled = true
	_player.hp = Constants.PLAYER_MAX_HP
	_player._invuln = 0.0


func _physics_process(_delta: float) -> void:
	if _in_menu_backdrop or _boss == null:
		return
	if not _arena_sealed and _portal != null and not _gates.is_empty():
		# Seal the arena once the player crosses the gate line TOWARD THE
		# BOSS while INSIDE the gate doorway.
		# v1.6.1 fix: the v1.6 check compared only the player's x side of
		# the gate line, so a spawn that sits on the boss's side of that
		# line -- level1's tall tower, where the gate is 2 tiles right of
		# the spawn -- sealed the arena the instant the level loaded (boss
		# bar + boss music at entry). The crossing now also requires the
		# player to be inside the doorway: the gates' extent along the
		# perpendicular axis, plus half a unit of margin at each end.
		var gate_sum := Vector2.ZERO
		var perp_lo := INF
		var perp_hi := -INF
		var level_gate_dir = [1, 0, 0]	# 1 = enters right to left, 0 enters left to right
		for gate in _gates:
			gate_sum += gate.global_position
			perp_lo = minf(perp_lo, gate.global_position.y)
			perp_hi = maxf(perp_hi, gate.global_position.y)
		var gate_center := gate_sum / float(_gates.size())
		var to_boss := _boss.global_position - gate_center
		var player_rel := _player.global_position - gate_center
		if absf(to_boss.x) >= absf(to_boss.y):
			# vertical gate wall: crossed along x; the doorway spans the
			# gates' y extent (+ half a unit of margin at each end)
			var crossed
			if level_gate_dir[level - 1]:
				crossed = (player_rel.x + 192) * signf(to_boss.x) > 0.0
			else:
				crossed = (player_rel.x - 192) * signf(to_boss.x) > 0.0
			var in_doorway := _player.global_position.y >= perp_lo - Constants.UNIT * 0.5 \
					and _player.global_position.y <= perp_hi + Constants.UNIT * 0.5
			if crossed and in_doorway:
				_seal_arena()
		else:
			# horizontal gate wall: crossed along y; doorway spans the x
			var lo_x := INF
			var hi_x := -INF
			for gate in _gates:
				lo_x = minf(lo_x, gate.global_position.x)
				hi_x = maxf(hi_x, gate.global_position.x)
			var crossed := player_rel.y * signf(to_boss.y) > 0.0
			var in_doorway := _player.global_position.x >= lo_x - Constants.UNIT * 0.5 \
					and _player.global_position.x <= hi_x + Constants.UNIT * 0.5
			if crossed and in_doorway:
				_seal_arena()
	# Bug fix (Proj_Bugs v1.4.1): the boss bar only appears once the player
	# has passed through the gate (the arena is sealed); before that the
	# bar is never shown
	if _arena_sealed and _boss != null and not _boss.dormant:
		_hud.show_boss_bar(_boss.hp_fraction())


## One place seals the arena: the gates close, the boss wakes, the fight
## music starts (v1.6.1: extracted from the two crossing branches).
## v1.7: every level plays its OWN boss track (level1_boss/level2_boss/
## level3_boss) -- the id is derived from the level number.
func _seal_arena() -> void:
	_arena_sealed = true
	for gate in _gates:
		gate.seal()
	_activate_boss()
	_audio_music(StringName("level%d_boss" % level))
	_hud.show_message("BOSS FIGHT", 1.5)


## A fresh run (Start Game) or a mid-game level restart: the reward
## abilities and the chosen list both reset (Proj_Bugs v1.6).
func _reset_rewards() -> void:
	RewardAbilities.reset_chosen()
	_player.reward_double_dash = false
	_player.reward_shadow_step = false
	_player.reward_montante = false
	_player.reward_quick_draw = false
	_player.reward_holy_beam = false
	_player._dash_charges = 1.0
	_player._dash_charge_buildup = 0.0


func init_level(level_number: int) -> void:
	_hud.cancel_boss_bar()
	unload_old_level()
	# fall back to level 1 when a level scene does not exist yet (the
	# template ships level 1 only)
	if not FileAccess.file_exists(LEVEL_PATH_FMT % level_number):
		push_warning("level%d.tscn not found, falling back to level 1" % level_number)
		level_number = 1
	_level_node = load(LEVEL_PATH_FMT % level_number).instantiate()
	# connect BEFORE add_child: the level emits level_loaded from _ready(),
	# which fires the moment it enters the tree
	_level_node.level_loaded.connect(_on_level_loaded, CONNECT_ONE_SHOT)
	add_child(_level_node)


func unload_old_level() -> void:
	if _level_node:
		_level_node.queue_free()
	for gate in _gates:
		gate.queue_free()
	_gates.clear()
	if _portal:
		_portal.queue_free()
	_portal = null
	_boss = null
	_arena_sealed = false
	# also clear every enemy and stray projectile from the previous run:
	# without this, restarting the level leaks the old spawns and each
	# death doubles the enemy count
	for e in get_tree().get_nodes_in_group(Constants.GROUP_ENEMIES):
		e.queue_free()
	for p in get_tree().get_nodes_in_group(Constants.GROUP_PROJECTILES):
		p.queue_free()


func _on_level_loaded(spawns: Dictionary) -> void:
	# player at the spawn cell, standing on the tile below it. v4.1.1 fix:
	# respawn() teleports to _spawn_point, so the marker cell must become
	# the spawn point BEFORE respawn() runs (in v1.4 the respawn undid the
	# marker position and the player fell into the void)
	_player.global_position = _level_node.cell_center(spawns["player"]) + Vector2(0, 32)
	_player._spawn_point = _player.global_position
	_player.respawn()

	# minions. v1.7: every minion spawned in a level takes that level's
	# body tint (LevelBase.LEVEL_TINTS) BEFORE add_child -- _ready() applies
	# sprite_colour to the sprite, so the override must land first. Level 1
	# keeps the minions' own green; level 2's minions are purple under the
	# purple star; level 3's share boss_hexagon's turquoise. The bosses own
	# their colours (the purple star, the turquoise hexagon).
	var tint: Color = LevelBase.LEVEL_TINTS.get(level, Color.WHITE)
	for cell in spawns["squares"]:
		var m := MINION_SQUARE_SCENE.instantiate()
		if tint != Color.WHITE:
			m.sprite_colour = tint
		add_child(m)
		m.global_position = _level_node.cell_center(cell) + Vector2(0, 32)
	for cell in spawns["pentagons"]:
		var m := MINION_PENTAGON_SCENE.instantiate()
		if tint != Color.WHITE:
			m.sprite_colour = tint
		add_child(m)
		m.global_position = _level_node.cell_center(cell) + Vector2(0, 32)

	# boss + gates + goal. Proj_Changes: the boss only spawns once the
	# player activates the gate -- it is created hidden and dormant
	# (suspended + invisible, no physics) and enters the fight when the
	# gate seals; until then the boss bar cannot appear either
	_boss = BOSS_SCENES.get(level, BOSS_SCENES[1]).instantiate()
	add_child(_boss)
	_boss.global_position = _level_node.cell_center(spawns["boss"]) + Vector2(0, 32)
	_boss.boss_defeated.connect(_on_boss_defeated)
	_boss.hide()
	_boss.set_physics_process(false)
	_boss.dormant = true
	_boss.collision_layer = 0

	for cell in spawns["gates"]:
		var gate := GATE_SCENE.instantiate()
		add_child(gate)
		gate.global_position = _level_node.cell_center(cell)
		gate.open()
		_gates.append(gate)

	# wooden signs (Proj_Additions): no physics, textbox on touch
	for cell in spawns.get("signs", []):
		var sign := SIGN_SCENE.instantiate()
		add_child(sign)
		sign.global_position = _level_node.cell_center(cell)
		# v1.6.1: every sign shows its own line -- the level's table in
		# level_base.gd is keyed by the sign marker's workspace cell; a
		# cell without an entry keeps the scene's default text
		var table: Dictionary = LevelBase.SIGN_TEXTS.get(level, {})
		if table.has(cell):
			sign.text = String(table[cell])

	_portal = PORTAL_SCENE.instantiate()
	add_child(_portal)
	_portal.global_position = _level_node.cell_center(spawns["goal"])
	_portal.portal_entered.connect(_on_portal_reached)

	_hud.show_message("Level %d" % level, 2.0)
	_hud.set_boss_level(level)
	# v1.7: every level plays its own normal background track
	# (level1_normal / level2_normal / level3_normal)
	_audio_music(StringName("level%d_normal" % level))
	# falling leaves (Proj_Additions): one effect instance spans the
	# level and the main menu; it tracks the player camera
	if _leaves == null:
		_leaves = FALLING_LEAVES.new()
		add_child(_leaves)
	_leaves.track_camera(_player._cam)
	# Proj_Additions: entering level i+1 grants +1 heart and +1 damage on
	# every attack (player.attack_damage); hearts row already renders up
	# to the HUD's 5 slots, further hearts refill those
	_player.level = level
	_player.max_hp = Constants.PLAYER_MAX_HP + float(level - 1) * Constants.LEVEL_HP_BONUS


## The player crossed the gate: the boss spawns in (wakes from its
## dormant, hidden state) with infinite detection for the rest of the
## level (Proj_Changes: "if the player activated the gate, all bosses
## have infinite detection range until the level ends").
func _activate_boss() -> void:
	if _boss == null:
		return
	_boss.show()
	_boss.set_physics_process(true)
	_boss.dormant = false
	_boss.collision_layer = Constants.LAYER_ENEMY
	_boss.detection_range_x = INF
	_boss.detection_range_y = INF


func _on_boss_defeated() -> void:
	for gate in _gates:
		gate.open()
	# Proj_Additions: once the level's boss is defeated, every enemy in
	# that level dies too (their own shatter animations play)
	for e in get_tree().get_nodes_in_group(Constants.GROUP_ENEMIES):
		if e is MinionBase and not e.is_dying():
			e.take_damage(9999.0, 0.0, 1)
	# Addition (Proj_Additions): the boss health bar lingers for 1 second
	# (or until a new level starts), then fades downwards for 0.5 s with
	# visibility shrinking from 100% to 0%
	_hud.hide_boss_bar()
	_hud.show_message("Boss defeated! Head to the portal", 2.5)
	_audio_music(&"victory")
	if _portal:
		_portal.activate()


func _on_player_died() -> void:
	if _restarting:
		return
	_restarting = true
	_hud.show_message("Game over -- restarting level", 2.0)
	await get_tree().create_timer(2.0).timeout
	_restarting = false
	# Proj_Bugs v1.7: dying in a level must NOT reset the reward abilities
	# or the chosen list any more -- every ability the player picked in the
	# transfer survives the death and the level restart. The only time all
	# abilities reset to their initial form is a complete restart of the
	# game from level 1 (Start Game, which calls _reset_rewards itself).
	init_level(level)


func _on_portal_reached() -> void:
	# Proj_Additions: the transfer screen sits between the portal and the
	# next level; the player is stationary, every HUD is hidden, and the
	# chosen reward ability carries into the next level
	if level >= MAX_LEVELS:
		_hud.show_message("You cleared the game!", 0.0)
		return
	_hud.visible = false
	_player.menu_walk = true
	_player._cam.enabled = false
	var transfer: CanvasLayer = TRANSFER_SCENE.instantiate()
	add_child(transfer)
	_audio_music(&"transfer")
	transfer.offer(RewardAbilities.pick_random(3))
	transfer.ability_chosen.connect(func(ability: Dictionary) -> void:
		RewardAbilities.apply(ability["id"], _player, self)
		transfer.queue_free()
		_audio_stop_music()
		level += 1
		_hud.visible = true
		_player.menu_walk = false
		_player._cam.enabled = true
		init_level(level))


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
