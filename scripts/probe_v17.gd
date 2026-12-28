extends SceneTree
## v1.7 feature probe: the Proj_Bugs ABC fixes, the four per-level music
## tracks, the level-tint minions and Boss 3 "HEXAGON" (boss_hexagon.gd).
## Runs headless: godot --headless --script res://scripts/probe_v17.gd
## Covers:
##   - Proj_Additions: level 1's six sign lines are the spec's text1..text6
##     VERBATIM, on the spec's six cells
##   - Proj_Bugs A: the Double Dash gauge drains on the HUD -- the emitted
##     dash (remaining, total) follows _dash_charges, not the never-set
##     _cd_dash
##   - Proj_Bugs B: dying in a level keeps every reward ability and the
##     chosen list (only Start Game from level 1 resets)
##   - Proj_Bugs C: choosing Quick Draw shows its CD row (below the dash
##     row, slash style, 5 s cooldown, inside the HUD box)
##   - Proj_Changes: the quick-draw gun sound stops when the animation ends
##   - Audio: level2_normal/level2_boss/level3_normal/level3_boss resolve
##     and fire on level entry / seal / victory
##   - Tints: level 2 minions PURPLE, level 3 minions TURQUOISE (level 1
##     untouched); boss bar names STAR / HEXAGON
##   - Level 3: level2's map parses, the (8,9) boss marker spawns
##     boss_hexagon, the sealed arena / boss-defeat flow completes
##   - BossHexagon: Shell Slam (telegraph 0.4 s, jump, floor-hugging 6x1
##     shockwave, 1.5 HP + 1 knockback), Hex Wall (3 shields x 2 HP at
##     1/3 HP, absorbs hits, doubled melee rate, boss damageable after),
##     dies in exactly 60 hits
##   - Portal at MAX_LEVELS: "You cleared the game!", no transfer screen

const MUSIC_IDS := ["level2_normal", "level2_boss", "level3_normal", "level3_boss"]
const GUN_SFX := &"player_gun"

var _pass := 0
var _fail := 0
var _dash_emissions: Array = []   # [(remaining, total), ...]


func check(ok: bool, what: String) -> void:
	if ok:
		_pass += 1
		print("PROBE PASS: ", what)
	else:
		_fail += 1
		print("PROBE FAIL: ", what)


func _init() -> void:
	await process_frame
	var game: Node = load("res://scenes/game.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	await process_frame
	await process_frame
	var player: Player = get_first_node_in_group("player")
	var ui = game.get_node("UiManager")
	var am := root.get_node_or_null("AudioManager")

	# --- audio: the four per-level tracks resolve
	for id in MUSIC_IDS:
		var s: AudioStream = am._stream(StringName(id))
		check(s != null, "audio music '%s' resolves to a stream" % id)

	# --- Start Game: level 1 normal music
	ui._on_start_game()
	await physics_frame
	await physics_frame
	await physics_frame
	check(am.music_id() == &"level1_normal", "audio: level1_normal on level 1 entry")

	# --- Proj_Additions: the six spec lines, VERBATIM on the spec cells
	var spec := {
		Vector2i(4, 2): LevelBase.TEXT_1,
		Vector2i(19, -1): LevelBase.TEXT_2,
		Vector2i(41, -2): LevelBase.TEXT_3,
		Vector2i(36, -14): LevelBase.TEXT_4,
		Vector2i(0, -30): LevelBase.TEXT_5,
		Vector2i(18, -52): LevelBase.TEXT_6,
	}
	var signs: Array = []
	for c in game.get_children():
		var sc := c.get_script() as Script
		if sc != null and sc.resource_path.ends_with("sign.gd"):
			signs.append(c)
	check(signs.size() == 6, "signs: level 1 spawns 6 signs (%d)" % signs.size())
	var verbatim := 0
	for sg in signs:
		var cell: Vector2i = Vector2i((sg.global_position - Vector2(32, 32)) / 64.0)
		if spec.has(cell) and String(sg.text) == String(spec[cell]):
			verbatim += 1
	check(verbatim == 6, "signs: every sign shows its spec text1..text6 VERBATIM (%d/6)" % verbatim)
	var all_match := true
	for sg in signs:
		var cell2: Vector2i = Vector2i((sg.global_position - Vector2(32, 32)) / 64.0)
		if not (spec.has(cell2) and String(sg.text) == String(spec[cell2])):
			all_match = false
			print("PROBE INFO: sign at %s shows: %s" % [cell2, sg.text])
	check(all_match, "signs: the strings carry the spec's quoting exactly")

	# --- Proj_Bugs C: choosing Quick Draw shows its CD row
	var hud: CanvasLayer = game.find_child("HUD", true, false)
	var qd_row: Control = hud.get_node("UIBox/VBox/QuickDrawRow")
	var dash_row: Control = hud.get_node("UIBox/VBox/DashRow")
	check(not qd_row.visible, "quick draw: the CD row starts hidden")
	player.reward_quick_draw = true
	await physics_frame
	check(qd_row.visible, "quick draw: choosing the ability shows the CD row")
	check(qd_row.get_index() > dash_row.get_index(),
		"quick draw: the CD row sits BELOW the dash row")
	var qd_bg: ColorRect = hud._cd_bars[&"quick_draw"]
	var slash_bg: ColorRect = hud._cd_bars[&"slash"]
	var qd_fg: ColorRect = qd_bg.get_node("BarFG")
	var slash_fg: ColorRect = slash_bg.get_node("BarFG")
	check(qd_fg.color.is_equal_approx(slash_fg.color),
		"quick draw: the CD bar style matches the slash bar (%s)" % qd_fg.color)
	check(qd_bg.custom_minimum_size == slash_bg.custom_minimum_size,
		"quick draw: the bar is sized like the slash bar %s" % qd_bg.custom_minimum_size)
	var box: Control = hud.get_node("UIBox")
	await physics_frame
	check(box.get_global_rect().encloses(qd_row.get_global_rect()),
		"quick draw: the HUD Box fits the Quick Draw row completely")
	# 5 s cooldown, emitted on cooldown_changed
	var qd_emissions: Array = []
	var cd_handler := func(which: StringName, remaining: float, total: float) -> void:
		if which == &"quick_draw":
			qd_emissions.append([remaining, total])
	player.cooldown_changed.connect(cd_handler)
	player._cd_quick_draw = 0.0
	player._quick_draw()
	await physics_frame
	await physics_frame
	check(qd_emissions.size() >= 1 and qd_emissions[0][0] > 4.9
		and absf(qd_emissions[0][1] - 5.0) < 0.01,
		"quick draw: the CD bar ticks a 5 s cooldown (%s)" % str(qd_emissions[0]))

	# --- Proj_Changes: the gun sound ends when the animation finishes
	check(am.has_method("stop_sfx"), "quick draw audio: AudioManager.stop_sfx exists")
	check(am.sfx_playing(GUN_SFX), "quick draw audio: the gun sound plays during the animation")
	var guard := 0
	while player._quick_drawing and guard < 200:
		await physics_frame
		guard += 1
	check(not player._quick_drawing, "quick draw audio: the gun animation finished (%d frames)" % guard)
	check(not am.sfx_playing(GUN_SFX),
		"quick draw audio: the 15.7 s gun sound STOPPED once the animation finished")

	# --- Proj_Bugs A: the Double Dash gauge drains on the HUD
	var dash_handler := func(which: StringName, remaining: float, total: float) -> void:
		if which == &"dash":
			_dash_emissions.append([remaining, total])
	player.cooldown_changed.connect(dash_handler)
	player._quick_drawing = false   # the gun tween is done; no interference
	player.reward_double_dash = true
	await physics_frame
	await physics_frame
	var full: Array = _dash_emissions[-1]
	check(absf(full[0] - 0.0) < 0.01 and absf(full[1] - 2.5) < 0.01,
		"double dash bar: full gauge emits (0.0, 2.5), got %s" % str(full))
	player._dash_gap = 0.0
	player._try_dash()
	await physics_frame
	var one: Array = _dash_emissions[-1]
	check(absf(one[0] - 0.625) < 0.01 and absf(one[1] - 2.5) < 0.01,
		"double dash bar: after one dash the gauge drains to 0.625/2.5, got %s" % str(one))
	player._dash_gap = 0.0
	player._try_dash()
	await physics_frame
	var two: Array = _dash_emissions[-1]
	check(absf(two[0] - 1.25) < 0.01 and absf(two[1] - 2.5) < 0.01,
		"double dash bar: after the second dash the gauge drains to 1.25/2.5, got %s" % str(two))
	for i in 160:   # 2.5 s at 60 Hz: the full gauge refills
		player._tick_timers(1.0 / 60.0)
	await physics_frame
	var re: Array = _dash_emissions[-1]
	check(absf(re[0] - 0.0) < 0.01, "double dash bar: the gauge refills to (0.0, 2.5), got %s" % str(re))
	player.cooldown_changed.disconnect(dash_handler)
	player.reward_double_dash = false
	player.reward_quick_draw = false
	await physics_frame
	check(not qd_row.visible, "quick draw: the CD row hides again when the ability resets")

	# --- Proj_Bugs B: dying keeps every ability and the chosen list
	player.reward_quick_draw = true
	RewardAbilities.apply(&"double_dash", player, game)
	check(RewardAbilities._chosen.has(&"double_dash"), "death: the chosen list holds the ability")
	player._invuln = 0.0
	player.hp = 1.0
	player.take_damage(99.0, 0.0, 1)
	check(player.hp <= 0.0, "death: the player died for the restart test")
	await create_timer(2.6).timeout
	await physics_frame
	check(player.reward_quick_draw, "death: Quick Draw SURVIVES the death restart")
	check(player.reward_double_dash, "death: Double Dash SURVIVES the death restart")
	check(RewardAbilities._chosen.has(&"double_dash"), "death: the chosen list survives the death restart")
	check(qd_row.visible, "death: the Quick Draw CD row is still shown after the restart")
	check(am.music_id() == &"level1_normal", "death: the restarted level plays level1_normal again")
	player.reward_quick_draw = false
	player.reward_double_dash = false
	RewardAbilities.reset_chosen()

	# ------------------------------------------------------------- level 2
	game.level = 2
	game.init_level(2)
	await physics_frame
	await physics_frame
	await physics_frame
	check(am.music_id() == &"level2_normal", "audio: level2_normal on level 2 entry")
	var purple := true
	var minion_count := 0
	for e in get_nodes_in_group(Constants.GROUP_ENEMIES):
		if e is MinionSquare or e is MinionPentagon:
			minion_count += 1
			if not (e as MinionBase).sprite_colour.is_equal_approx(LevelBase.MINION_TINT_PURPLE):
				purple = false
	check(minion_count >= 5, "level2: minions spawned (%d)" % minion_count)
	check(purple, "level2: EVERY minion's body colour is the level tint PURPLE")
	var star: BossStar = game._boss as BossStar
	check(star is BossStar, "level2: the (3,9) boss cell spawns boss_star")
	check(star.sprite_colour.is_equal_approx(Color(0.91, 0.005, 0.958, 1.0)),
		"level2: the star keeps its own purple")
	hud.set_boss_level(2)
	var boss_label: Label = hud._boss_panel.get_node_or_null("BossNameLabel")
	check(boss_label != null and boss_label.text == "STAR", "level2: the boss bar reads STAR")
	check(game._gates.size() == 13, "level2: the 13-cell gate wall parsed (%d)" % game._gates.size())
	# seal: level 2's boss sits RIGHT of the gate wall, so the shipped
	# one-unit threshold counts a 32 px-into-the-doorway crossing
	var g2: StaticBody2D = game._gates[0]
	player.global_position = g2.global_position + Vector2(-32.0, 0.0)
	player.velocity = Vector2.ZERO
	player._invuln = 99.0
	await physics_frame
	await physics_frame
	await physics_frame
	check(game._arena_sealed, "level2: crossing the doorway seals the arena")
	check(am.music_id() == &"level2_boss", "audio: level2_boss starts with the level 2 seal")
	check(not star.dormant, "level2: the star wakes with the seal")
	star.take_damage(9999.0, 0.0, 1)
	await physics_frame
	await physics_frame
	check(star._dying, "level2: the star dies")
	check(am.music_id() == &"victory", "audio: victory music after the level 2 boss")
	var portal2 := get_first_node_in_group(Constants.GROUP_GOAL)
	check(portal2 != null and portal2.monitoring, "level2: the portal activates after the boss")

	# ------------------------------------------------------------- level 3
	game.level = 3
	game.init_level(3)
	await physics_frame
	await physics_frame
	await physics_frame
	check(am.music_id() == &"level3_normal", "audio: level3_normal on level 3 entry")
	var turquoise := true
	var l3_minions := 0
	for e in get_nodes_in_group(Constants.GROUP_ENEMIES):
		if e is MinionSquare or e is MinionPentagon:
			l3_minions += 1
			if not (e as MinionBase).sprite_colour.is_equal_approx(LevelBase.MINION_TINT_TURQUOISE):
				turquoise = false
	check(l3_minions >= 5, "level3: minions spawned (%d)" % l3_minions)
	check(turquoise, "level3: EVERY minion's body colour is the level tint TURQUOISE")
	var hex: BossHexagon = game._boss as BossHexagon
	check(hex is BossHexagon, "level3: the (8,9) boss cell spawns boss_hexagon")
	check(hex.sprite_colour.is_equal_approx(BossHexagon.HEXAGON_COLOUR),
		"level3: the hexagon is turquoise")
	hud.set_boss_level(3)
	check(boss_label.text == "HEXAGON", "level3: the boss bar reads HEXAGON")
	check(game._gates.size() == 13, "level3: the same map parses (13 gate cells)")
	check(game._boss.dormant, "level3: the hexagon waits dormant for the seal")
	var g3: StaticBody2D = game._gates[0]
	player.global_position = g3.global_position + Vector2(-32.0, 0.0)
	player.velocity = Vector2.ZERO
	await physics_frame
	await physics_frame
	await physics_frame
	check(game._arena_sealed, "level3: crossing the doorway seals the arena")
	check(am.music_id() == &"level3_boss", "audio: level3_boss starts with the level 3 seal")
	check(not hex.dormant, "level3: the hexagon wakes with the seal")
	hex.take_damage(9999.0, 0.0, 1)
	await physics_frame
	await physics_frame
	check(hex._dying, "level3: the hexagon dies")
	check(am.music_id() == &"victory", "audio: victory music after the level 3 boss")

	# --- portal at MAX_LEVELS: the game ends, no transfer screen
	game.level = 3
	game._on_portal_reached()
	await physics_frame
	var transfers: Array = []
	for c in game.get_children():
		var sc2 := c.get_script() as Script
		if sc2 != null and sc2.resource_path.ends_with("transfer.gd"):
			transfers.append(c)
	check(transfers.is_empty(), "level3 portal: no transfer screen at MAX_LEVELS")
	check(hud._message.visible and hud._message.text == "You cleared the game!",
		"level3 portal: the HUD shows \"You cleared the game!\"")

	# ------------------------------------------------- BossHexagon probes
	var hex2: BossHexagon = load("res://scenes/enemies/boss_hexagon.tscn").instantiate()
	game.add_child(hex2)
	# stand both on the arena floor near the goal cell (147, -17)
	var floor_pos: Vector2 = game._level_node.cell_center(Vector2i(143, -17))
	hex2.global_position = floor_pos + Vector2(360, 0)
	hex2.dormant = false
	player.global_position = floor_pos
	player.velocity = Vector2.ZERO
	player.hp = Constants.PLAYER_MAX_HP
	player._invuln = 99.0
	await physics_frame
	await physics_frame
	check(hex2.is_on_floor(), "hexagon: stands on the level 3 arena floor")
	check(hex2.moveset.size() == 2 and hex2.moveset[0] == &"slam" and hex2.moveset[1] == &"slash",
		"hexagon: the moveset alternates slam/slash")

	# --- Shell Slam: telegraph, jump, shockwave
	hex2._attack_count = 0
	hex2._next_move = &"slam"
	hex2.attack_front_lag = BossHexagon.SLAM_WINDUP
	hex2.facing = -1
	hex2.sprite.flip_h = true
	hex2._enter_windup()
	await physics_frame
	check(hex2.state == MinionBase.State.WINDUP and hex2._next_move == &"slam",
		"hexagon: the wind-up selects the Shell Slam")
	check(absf(hex2.attack_front_lag - 0.4) < 0.01,
		"hexagon: the slam telegraph is a 0.4 s freeze (%.2f)" % hex2.attack_front_lag)
	var blue_seen := false
	for i in 24:
		await physics_frame
		var mm: Color = hex2.sprite.modulate
		if mm.b > mm.r + 0.15:
			blue_seen = true
	check(blue_seen, "hexagon: the slam telegraph pulses toward the slam BLUE")
	var waves: Array = []
	var slam_frames := 0
	while slam_frames < 120:
		await physics_frame
		slam_frames += 1
		waves = []
		_collect_name(game, "ShellShockwave", waves)
		if hex2.state != MinionBase.State.SHELL_SLAM and not waves.is_empty():
			break
	check(hex2.state == MinionBase.State.SHELL_SLAM or not waves.is_empty(),
		"hexagon: the slam jumps into its own state")
	check(not waves.is_empty(), "hexagon: the landing emits a ground shockwave (%d frames)" % slam_frames)
	if not waves.is_empty():
		var wave: Area2D = waves[0]
		var cs_node: CollisionShape2D = null
		for c in wave.get_children():
			if c is CollisionShape2D:
				cs_node = c
		var shape: RectangleShape2D = cs_node.shape
		check(absf(shape.size.x - 6.0 * Constants.UNIT) < 0.01 and absf(shape.size.y - Constants.UNIT) < 0.01,
			"hexagon: the shockwave is 6x1 units (%s)" % shape.size)
		var feet_y: float = hex2.global_position.y + 48.0
		check(absf(wave.global_position.y + SHOCK_BOTTOM - feet_y) < 1.0,
			"hexagon: the shockwave hugs the floor (bottom at the boss's feet)")
		# a grounded player inside the wave takes 1.5 HP. The player may
		# already be inside the wave's span when it spawns (the slam lands
		# toward them), so step OUT first -- body_entered only fires on a
		# fresh overlap
		player._invuln = 0.0
		player.hp = Constants.PLAYER_MAX_HP
		player.global_position = Vector2(wave.global_position.x + 420.0, wave.global_position.y + 8.0)
		player.velocity = Vector2.ZERO
		await physics_frame
		await physics_frame
		player.global_position = Vector2(wave.global_position.x + 60.0, wave.global_position.y + 8.0)
		player.velocity = Vector2.ZERO
		await physics_frame
		await physics_frame
		await physics_frame
		check(absf(player.hp - (Constants.PLAYER_MAX_HP - BossHexagon.SLAM_DAMAGE)) < 0.01,
			"hexagon: the shockwave deals %.1f HP to a grounded player (hp %.1f)" % [BossHexagon.SLAM_DAMAGE, player.hp])
		player._invuln = 99.0
	for w in waves:
		w.queue_free()
	hex2._free_shockwave()

	# --- Hex Wall: 3 shields x 2 HP at 1/3 HP, doubled melee rate
	# 23 HP: a 3-damage hit lands at 20 = max_hp/3, crossing the mark
	hex2.hp = 23.0
	hex2.take_damage(3.0, 0.0, 1)
	await physics_frame
	check(hex2._hex_wall_up, "hexagon: the Hex Wall rises at 1/3 HP")
	var shields := get_nodes_in_group("hex_shields")
	check(shields.size() == BossHexagon.HEX_WALL_COUNT,
		"hexagon: 3 shield nodes orbit the boss (%d)" % shields.size())
	check(absf(hex2.attack_rate - BossHexagon.HEXAGON_ATTACK_RATE * 0.5) < 0.01,
		"hexagon: the melee rate doubles while the wall lives (%.2f)" % hex2.attack_rate)
	var hp_before: float = hex2.hp
	hex2.take_damage(3.0, 0.0, 1)
	await physics_frame
	check(absf(hex2.hp - hp_before) < 0.01, "hexagon: a hit on the boss is ABSORBED while the wall lives")
	var alive := get_nodes_in_group("hex_shields")
	check(alive.size() == BossHexagon.HEX_WALL_COUNT - 1,
		"hexagon: the nearest shield took the hit and popped (2 HP pool < 3 damage, %d left)" % alive.size())
	if not alive.is_empty():
		(alive[0] as BossHexagon.HexShield).take_damage(BossHexagon.HEX_WALL_HP, 0.0, 1)
		await physics_frame
	check(get_nodes_in_group("hex_shields").size() == 1,
		"hexagon: a laser-length hit strips another shield (1 left)")
	hex2.take_damage(BossHexagon.HEX_WALL_HP, 0.0, 1)
	await physics_frame
	await physics_frame   # the pop's queue_free lands after the frame cleanup
	check(get_nodes_in_group("hex_shields").is_empty(), "hexagon: the wall is stripped completely")
	check(absf(hex2.attack_rate - BossHexagon.HEXAGON_ATTACK_RATE) < 0.01,
		"hexagon: the melee rate is back to normal once the wall is gone")
	var hp_before2: float = hex2.hp
	hex2.take_damage(3.0, 0.0, 1)
	await physics_frame
	check(absf(hp_before2 - hex2.hp - 3.0) < 0.01, "hexagon: the boss takes damage again once the wall is down")

	# --- beatable: dies in exactly its HP worth of 1-damage hits
	hex2.hp = hex2.max_hp
	var hits := 0
	while hex2.hp > 0.0 and hits < 120:
		hex2.take_damage(1.0, 0.0, 1)
		hits += 1
	check(hits == 60, "hexagon: dies in exactly 60 slash hits (%d)" % hits)
	hex2.queue_free()

	print("PROBE SUMMARY: %d pass, %d fail" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)


func _collect_name(node: Node, name_part: String, out: Array) -> void:
	if node == null:
		return
	for c in node.get_children():
		if String(c.name).contains(name_part):
			out.append(c)
		_collect_name(c, name_part, out)


## The shockwave box's half height: its centre sits this far above the
## boss's feet so the BOTTOM lands exactly on the floor line.
const SHOCK_BOTTOM := BossHexagon.SHOCKWAVE_SIZE.y * 0.5
