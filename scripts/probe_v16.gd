extends SceneTree
## v1.6 feature probe: the ABC-file fixes and the boss_star addition.
## Checks run headless:
##   godot --headless --script res://scripts/probe_v16.gd
## Covers:
##   - BossStar: Star Volley 5-projectile fan, angles, phase 2 at half HP
##     (2 fans, shorter front-lag), the boss-name bar (STAR for level 2)
##   - Double Dash: 2 charges, 1.25 s per half, 0.5 s gap, HUD split bars
##   - Quick Draw: 5 s cooldown, gun aims at the cursor per shot
##   - Shadow Step: projectiles pass through a dashing player
##   - Montante: 1.5x slash hitbox + reflects enemy projectiles
##   - Gate: sealed gate blocks the player (mask includes LAYER_GATE)
##   - Transfer: chosen abilities never re-offer; restart resets them
##   - Audio: every listed sfx/music id resolves to a real stream, the
##     music triggers fire on menu/level/boss/victory/transfer
##   - Level: the level1 markers parse (player/boss/goal/gates) and the
##     4 editor-rotated tiles keep their flip alternative ids

const SFX_IDS := ["walking", "jumping", "shield_equip", "shield_unequip",
	"shield_block", "shield_break", "player_laser", "player_slash",
	"player_dash", "player_take_damage", "enemy_take_damage",
	"player_death", "enemy_death", "enemy_projectile", "player_projectile",
	"enemy_slash", "circle_roll", "enemy_unblockable_warning", "player_gun"]
const MUSIC_IDS := ["main_menu", "level1_normal", "level1_boss", "victory",
	"transfer"]

var _pass := 0
var _fail := 0


func check(ok: bool, what: String) -> void:
	if ok:
		_pass += 1
		print("PROBE PASS: ", what)
	else:
		_fail += 1
		print("PROBE FAIL: ", what)


func _init() -> void:
	await process_frame
	_am_probe()
	var game: Node = load("res://scenes/game.tscn").instantiate()
	root.add_child(game)
	current_scene = game   # the real boot flow: leave_menu_backdrop runs
	await process_frame
	await process_frame

	var player: Player = get_first_node_in_group("player")
	var ui = game.get_node("UiManager")

	# --- Start Game: level 1 music + boss bar name CIRCLE
	ui._on_start_game()
	await physics_frame
	await physics_frame
	var am := root.get_node_or_null("AudioManager")
	check(am != null and am.music_id() == &"level1_normal",
		"audio: level1_normal music starts on level entry")

	# --- v1.6.1 regression: the arena must NOT seal at level entry (the
	# v1.6 logic compared only the gate's x side, which the tower's spawn
	# satisfies) and the per-sign texts must be wired
	check(not game._arena_sealed, "gate seal: the arena is open at level entry")
	check(am.music_id() == &"level1_normal", "gate seal: boss music waits for the seal")
	var hud0: CanvasLayer = game.find_child("HUD", true, false)
	check(not hud0._boss_panel.visible, "gate seal: boss bar waits for the seal")
	check(game._boss.dormant, "gate seal: the boss stays dormant at entry")
	# per-sign text: every spawned sign shows its own line from
	# LevelBase.SIGN_TEXTS, and all of level1's lines are distinct
	var signs: Array = []
	for c in game.get_children():
		if c.get_script() != null and c.get_script().resource_path.ends_with("sign.gd"):
			signs.append(c)
	check(signs.size() == 6, "signs: level1 spawns 6 wooden signs (%d)" % signs.size())
	var texts: Array = []
	var matched := 0
	var table: Dictionary = LevelBase.SIGN_TEXTS.get(1, {})
	for sg in signs:
		texts.append(sg.text)
		var cell: Vector2i = Vector2i((sg.global_position - Vector2(32, 32)) / 64.0)
		if table.has(cell) and String(table[cell]) == sg.text:
			matched += 1
	check(matched == 6, "signs: every sign shows its cell's text from the table (%d/6)" % matched)
	var distinct := {}
	for t in texts:
		distinct[t] = true
	check(distinct.size() == 6, "signs: all 6 texts are distinct (%d)" % distinct.size())
	# crossing the gate doorway seals the arena and starts the fight music
	# (v1.7: v1.6.2's one-unit crossing threshold needs 96 px past the
	# line; the old 32 px placement no longer counts as crossed)
	var gate0: StaticBody2D = game._gates[0]
	player.global_position = gate0.global_position + Vector2(-96.0, 0.0)
	player.velocity = Vector2.ZERO
	await physics_frame
	await physics_frame
	await physics_frame
	check(game._arena_sealed, "gate seal: crossing the doorway seals the arena")
	check(am.music_id() == &"level1_boss", "gate seal: boss music starts with the seal")
	check(not game._boss.dormant, "gate seal: the boss wakes with the seal")

	var hud: CanvasLayer = game.find_child("HUD", true, false)
	hud.set_boss_level(1)
	var boss_label: Label = hud._boss_panel.get_node_or_null("BossNameLabel")
	check(boss_label != null and boss_label.text == "CIRCLE", "boss bar shows the level-1 boss name CIRCLE")
	hud.set_boss_level(2)
	check(boss_label.text == "STAR", "boss bar switches to STAR for level 2")
	hud.set_boss_level(1)

	# --- gate: the player's mask includes the gate layer
	check((player.collision_mask & Constants.LAYER_GATE) != 0,
		"gate: player collision mask includes LAYER_GATE")

	# --- Double Dash: charges + HUD split
	player.reward_double_dash = true
	await physics_frame
	var dashes: Array = await probe_double_dash(player, hud)
	for d in dashes:
		check(bool(d[0]), String(d[1]))

	# --- Shadow Step: a projectile passes through the dashing player
	var pass_ok: bool = await probe_shadow_step(game, player)
	check(pass_ok, "shadow step: enemy projectile passes through the dashing player")

	# --- Montante: 1.5x hitbox + reflection
	var mont: Array = await probe_montante(game, player)
	for m in mont:
		check(bool(m[0]), String(m[1]))

	# --- Quick Draw: 5 s cooldown
	player.reward_quick_draw = true
	player._cd_quick_draw = 0.0
	player._quick_draw()
	check(absf(player._cd_quick_draw - 5.0) < 0.01, "quick draw: cooldown is 5 s")

	# --- BossStar: fan volley + phase 2
	var star: Array = await probe_boss_star(game, player)
	for st in star:
		check(bool(st[0]), String(st[1]))

	# --- Transfer dedup
	player.reward_double_dash = false
	RewardAbilities.reset_chosen()
	RewardAbilities.apply(&"shadow_step", player, game)
	var offers := RewardAbilities.pick_random(3)
	var ids := []
	for o in offers:
		ids.append(o["id"])
	check(not ids.has(&"shadow_step"), "transfer: a chosen ability is never re-offered")
	RewardAbilities.reset_chosen()
	offers = RewardAbilities.pick_random(3)
	var ids2 := []
	for o in offers:
		ids2.append(o["id"])
	check(ids2.size() == 3, "transfer: reset brings abilities back")

	# --- level1 parse sanity: player/boss/goal/gates cells present
	var level: LevelBase = game._level_node
	check(game._gates.size() == 3, "level1: gates parsed (3 gate cells)")
	check(game._boss != null, "level1: boss cell parsed")
	check(count_flipped_cells(level) == 4,
		"level1: the 4 rotated tiles keep their flips")

	print("PROBE SUMMARY: %d pass, %d fail" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)


func count_flipped_cells(level: LevelBase) -> int:
	var n := 0
	var ph: TileMapLayer = level.get_node_or_null("PhysicslessTiles")
	for layer in [level, ph]:
		if layer == null:
			continue
		for cell in layer.get_used_cells():
			if layer.get_cell_alternative_tile(cell) != 0:
				n += 1
	return n


# ------------------------------------------------------------------ audio
func _am_probe() -> void:
	# every id must resolve to a real stream file (the autoload exists in
	# a project run; --script runs have it too once the game boots, so
	# this probe reads the tables directly)
	var am := root.get_node_or_null("AudioManager")
	if am == null:
		# not booted yet: read the tables from the script source instead
		check(false, "audio: AudioManager autoload exists once the game boots")
		return
	for id in SFX_IDS:
		var s: AudioStream = am._stream(StringName(id))
		check(s != null, "audio sfx '%s' resolves" % id)
	for id in MUSIC_IDS:
		var s: AudioStream = am._stream(StringName(id))
		check(s != null, "audio music '%s' resolves" % id)


# ------------------------------------------------------------ double dash
func probe_double_dash(player: Player, hud: CanvasLayer) -> Array:
	var out := []
	# two charges from full
	out.append([player._dash_charges >= 2.0 - 0.01, "double dash: full gauge holds 2 charges"])
	# spend one: charges drop to 1.5
	Input.action_press("dash")
	player._try_dash()
	Input.action_release("dash")
	out.append([absf(player._dash_charges - 1.5) < 0.01, "double dash: a dash spends half a charge (%.2f)" % player._dash_charges])
	# the gap blocks the immediate second dash
	var blocked := player._dash_charges
	player._try_dash()
	out.append([absf(player._dash_charges - blocked) < 0.01, "double dash: the 0.5 s gap blocks an instant second dash"])
	# gap expiry (simulated by clearing it) allows the second dash
	player._dash_gap = 0.0
	player._try_dash()
	out.append([absf(player._dash_charges - 1.0) < 0.01, "double dash: the second dash works after the gap (%.2f)" % player._dash_charges])
	# recharge rate: half a charge per 1.25 s
	player._dash_charges = 0.0
	player._dash_charge_buildup = 0.0
	for i in range(75):   # 1.25 s at 60 Hz
		player._tick_timers(1.0 / 60.0)
	out.append([player._dash_charges > 0.49, "double dash: half a charge refills in 1.25 s (%.2f)" % player._dash_charges])
	# HUD: the authored bar split into two halves (passed in from _init)
	out.append([hud != null and hud._dash_halves.size() == 2,
		"double dash: the HUD splits the dash bar in two"])
	return out


# ---------------------------------------------------------- shadow step
func probe_shadow_step(game: Node, player: Player) -> bool:
	player.reward_shadow_step = true
	player.reward_double_dash = false
	player._invuln = 0.0
	# dash FIRST: the state must be live before the overlap fires (the
	# physics broadphase reports the overlap on the next sync)
	player._dash_time = Constants.DASH_DURATION
	var proj: Area2D = load("res://scenes/enemies/projectile.tscn").instantiate()
	game.add_child(proj)
	proj.global_position = player.global_position + Vector2(2, 0)
	proj.setup(1, Color.WHITE)
	await physics_frame
	await physics_frame
	await physics_frame
	var survived := is_instance_valid(proj) and proj.is_inside_tree()
	player.reward_shadow_step = false
	if proj and is_instance_valid(proj):
		proj.queue_free()
	return survived


# ------------------------------------------------------------- montante
func probe_montante(game: Node, player: Player) -> Array:
	var out := []
	player.reward_montante = true
	player._cd_slash = 0.0
	Input.action_press("slash")
	player._try_slash()
	Input.action_release("slash")
	await physics_frame
	# the live slash hitbox: find the Area2D child of the player
	var slash: Area2D = null
	for c in player.get_children():
		if c is Area2D and c.name == "Slash":
			slash = c
			break
	if slash == null:
		# the hitbox lives as a child named after the scene root; scan all
		for c in player.get_children():
			if c is Area2D:
				slash = c
				break
	if slash:
		var shape_node: CollisionShape2D = slash.get_node_or_null("CollisionShape2D")
		var rect := shape_node.shape as RectangleShape2D
		out.append([absf(rect.size.x - Constants.SLASH_SIZE.x * 1.5) < 1.0,
			"montante: the slash hitbox is 1.5x (%.0f x %.0f)" % [rect.size.x, rect.size.y]])
		# reflection: put an enemy projectile inside the hitbox and slash
		var proj := preload("res://scenes/enemies/projectile.tscn").instantiate()
		game.add_child(proj)
		proj.global_position = player.global_position + Vector2(120, 0)
		proj.setup(1, Color.WHITE)
		await physics_frame
		player._cd_slash = 0.0
		Input.action_press("slash")
		player._try_slash()
		Input.action_release("slash")
		await physics_frame
		var gone := not is_instance_valid(proj) or not proj.is_inside_tree()
		var reflected: Array = []
		out.append([gone, "montante: the enemy projectile inside the slash is consumed"])
		for p in game.get_children():
			if p.is_in_group("player_projectile"):
				reflected.append(p)
		out.append([reflected.size() >= 1, "montante: a player-owned projectile replaces it (%d found)" % reflected.size()])
		for p in reflected:
			p.queue_free()
	else:
		out.append([false, "montante: no slash hitbox spawned"])
	player.reward_montante = false
	return out


# ------------------------------------------------------------- boss star
func probe_boss_star(game: Node, player: Player) -> Array:
	var out := []
	var star: BossStar = load("res://scenes/enemies/boss_star.tscn").instantiate()
	game.add_child(star)
	star.global_position = player.global_position + Vector2(320, 0)
	star.dormant = false
	await physics_frame

	# --- volley: 5 projectiles in a fan
	var before := game.get_tree().get_nodes_in_group("enemy_projectile").size()
	star._perform_attack()
	await physics_frame
	var projs: Array = game.get_tree().get_nodes_in_group("enemy_projectile")
	var new_count := projs.size() - before
	out.append([new_count == 5, "star volley: five projectiles fired (%d)" % new_count])
	# fan angles: distinct directions at -60/-30/0/30/60 degrees
	var angles := []
	for p in projs:
		if p.flight_vec != Vector2.ZERO and absf((p.global_position - star.global_position).x - 56.0) < 200.0:
			angles.append(rad_to_deg(atan2(p.flight_vec.y, p.flight_vec.x)))
	angles.sort()
	var expected := [-60.0, -30.0, 0.0, 30.0, 60.0]
	var angle_ok := angles.size() >= 5
	for i in range(mini(5, angles.size())):
		if absf(angles[i] - expected[i]) > 2.0:
			angle_ok = false
	out.append([angle_ok, "star volley: the fan spans -60..+60 degrees (%s)" % str(angles.slice(0, 5))])
	for p in projs:
		p.queue_free()
	# let the frees land so the next count starts from zero
	await physics_frame
	await physics_frame

	# --- phase 2 at half HP
	star.hp = star.max_hp
	star.take_damage(star.max_hp * 0.5 + 0.1, 0.0, 1)
	out.append([star._phase2, "star: phase 2 flips at half HP"])
	out.append([absf(star.attack_front_lag - 0.4) < 0.01, "star: phase 2 front-lag drops to 0.4 s (%.2f)" % star.attack_front_lag])

	# --- phase 2 double fan: the second fan fires 0.4 s after the first.
	# Count FIRED projectiles (spawned ones), not live ones: the downward
	# fan angles hit the floor and despawn, which would make a live-count
	# flaky. Sampling the group size each frame catches every spawn.
	var fired := 0
	var prev := game.get_tree().get_nodes_in_group("enemy_projectile").size()
	star._attack_count = 0   # make this attack the volley (odd count)
	star._perform_attack()
	# sample over the 0.45 s window; each fan adds 5 members at spawn time
	for i in range(28):
		await physics_frame
		var now := game.get_tree().get_nodes_in_group("enemy_projectile").size()
		if now > prev:
			fired += now - prev
		prev = now
	out.append([fired >= 9, "star: phase 2 fires two fans ~0.4 s apart (%d spawned)" % fired])
	for p in game.get_tree().get_nodes_in_group("enemy_projectile"):
		p.queue_free()

	# --- 50 slash hits kill it (v1.6.2 raised the star to 50 HP)
	star.hp = star.max_hp
	var hits := 0
	while star.hp > 0.0 and hits < 100:
		star.take_damage(1.0, 0.0, 1)
		hits += 1
	out.append([hits == 50, "star: dies in exactly 50 slash hits (%d)" % hits])
	star.queue_free()
	return out
