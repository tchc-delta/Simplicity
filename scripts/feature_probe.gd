extends SceneTree
## Deep feature probe for the updated platformer (runs headless):
##   godot --headless --script res://scripts/feature_probe.gd
## Verifies: hearts HUD frames, walk animations active while moving, pebble
## emission, dash lines + camera lead, crescent trail on slash, the laser
## spawning under the player, minion block bounce, the laser wind-up and
## beam, minion jump at walls, square walking animation.
##
## v1.4 (ABC files), checked on the live objects: the laser beam that
## ignores the hitbox toggle + the 10 px recoil (B1), the Settings HUD
## returning to the screen it came from (B2), the player slash crescent
## strip (C1), the death-chunk tuning (C2), the keybinds list colours (C3),
## _quick_fall (C4), the extending roll hit-range (C5), the guard break
## (C6), the two wind-ups and the attack block types (C7), the enemy slash
## crescent (A1), the keybinds close button (A2) and the roll dash lines
## (A3). The frame-by-frame behaviour of those items is exercised by the
## smoke test (scripts/smoke_test.gd); this probe checks the API, the
## resources and the direct effects of the calls.

const PLAYER_SHEET := "res://assets/sprites/spritesheets/player_slash_crescent.png"
const ENEMY_SHEET := "res://assets/sprites/spritesheets/enemy_slash_crescent.png"

var fails: Array[String] = []
var passes := 0


func check(name: String, ok: bool) -> void:
	if ok:
		passes += 1
		print("PROBE PASS: ", name)
	else:
		fails.append(name)
		print("PROBE FAIL: ", name)


func _init() -> void:
	await process_frame
	var game: Node = load("res://scenes/game.tscn").instantiate()
	root.add_child(game)
	await process_frame
	# the game boots to the Main Menu: press Start Game to enter level 1
	var ui = game.get_node("UiManager")
	ui._on_start_game()
	await physics_frame
	await physics_frame
	await physics_frame
	var player: Player = get_first_node_in_group("player")
	var settings = root.get_node("GameSettings")

	# --- 1: hearts HUD shows full hearts at full HP
	var hud: CanvasLayer = game.find_child("HUD", true, false)
	var hearts: Array = hud.hp_hearts
	# v1.6: PLAYER_MAX_HP is the user's 15 -> the authored 5 slots grow to
	# ceil(max_hp) clones (cap 12 by design); at full HP every slot is full
	var slots := mini(ceili(Constants.PLAYER_MAX_HP), 12)
	check("HUD grows to %d heart slots" % slots, hearts.size() == slots)
	var full_count := 0
	for h in hearts:
		var tex: AtlasTexture = h.texture
		if tex.region.position.x == 1.0:
			full_count += 1
	check("full HP shows %d full hearts" % slots, full_count == slots)

	# half HP -> first heart half frame, second full
	player.hp = 1.5
	await process_frame
	var tex0: AtlasTexture = hearts[0].texture
	var tex1: AtlasTexture = hearts[1].texture
	check("1.5 HP: heart0 full, heart1 half, heart2 empty",
		tex0.region.position.x == 1.0 and tex1.region.position.x == 18.0)
	player.hp = 1.0
	await process_frame
	tex0 = hearts[0].texture
	tex1 = hearts[1].texture
	check("1.0 HP: heart0 full, heart1 empty",
		tex0.region.position.x == 1.0 and tex1.region.position.x == 35.0)

	# --- 2: walk animation plays while moving
	player.hp = 5.0
	Input.action_press("move_right")
	for i in 30:
		await physics_frame
	Input.action_release("move_right")
	check("player walk animation exists", player._walk_anim != null)
	check("player walk anim has 8 frames",
		player._walk_anim.sprite_frames.get_frame_count(&"walk") == 8)

	# --- 3: pebbles emitted while walking (Polygon2D under game root)
	Input.action_press("move_right")
	var pebbles := 0
	for i in 40:
		await physics_frame
		for c in game.get_children():
			if c is Polygon2D:
				pebbles += 1
	Input.action_release("move_right")
	check("pebbles flicked while walking", pebbles >= 3)

	# --- 4: dash speed lines + camera lead
	var cam: Camera2D = player._cam
	Input.action_press("dash")
	for i in 8:
		await physics_frame
	Input.action_release("dash")
	check("dash camera leads 18 px", absf(absf(cam.offset.x) - 18.0) < 7.0)
	# ease back
	for i in 40:
		await physics_frame
	check("camera eased back to 0", absf(cam.offset.x) < 2.0)

	# --- 5: slash crescent spawned (C1: the 3-frame player_slash_crescent.png
	# strip, in the slash scene's own copy and in the Fx trail)
	var crescents_before := _crescent_count(game)
	var crescent_sheet_ok := false
	Input.action_press("slash")
	for i in 3:
		await physics_frame
		if i == 1:
			var slashes: Array = []
			_collect_script(player, "slash.gd", slashes)
			var in_scene: AnimatedSprite2D = null
			if not slashes.is_empty():
				in_scene = slashes[0].get_node_or_null("CrescentTexture")
			crescent_sheet_ok = _on_sheet(_first_crescent(game), PLAYER_SHEET) \
				and _on_sheet(in_scene, PLAYER_SHEET)
	Input.action_release("slash")
	var crescents_after := _crescent_count(game)
	await physics_frame
	await physics_frame
	check("slash crescent trail drawn", crescents_after > crescents_before)
	check("C1: both player crescents are the 3-frame player_slash_crescent.png strip", crescent_sheet_ok)

	# --- 6: a laser spawns under the player and lives for lag + linger
	var lasers: Array = []
	_collect_script(player, "laser.gd", lasers)
	check("no laser alive before the shot", lasers.is_empty())
	Input.action_press("laser")
	await physics_frame
	Input.action_release("laser")
	await physics_frame
	await physics_frame
	_collect_script(player, "laser.gd", lasers)
	check("laser spawned under player", lasers.size() == 1)
	await create_timer(Constants.LASER_FRONT_LAG + 0.3).timeout

	# --- 7: minion block bounce: press block, put minion adjacent, let it attack
	var squares: Array = []
	var boss: BossCircle = null
	for e in get_nodes_in_group("enemies"):
		if e is MinionSquare:
			squares.append(e)
		elif e is BossCircle:
			boss = e
	if squares.is_empty():
		check("minion block bounce (no squares found)", false)
	else:
		# open ground + hitboxes on: the spawn sits beside the left dirt
		# wall, which would swallow the knockback
		player.global_position = Vector2(400, 800.0)
		player.velocity = Vector2.ZERO
		player._invuln = 0.0
		settings.set_hitbox_visuals_visible(true)
		var m: MinionSquare = squares[0]
		m.global_position = player.global_position + Vector2(-80, 0)
		m.velocity = Vector2.ZERO
		m.facing = 1
		m._knock_time = 0.0
		m._bounce_hold = 0.0
		m._enter_windup()
		var x_before := m.global_position.x
		var min_x := x_before
		var hp_before := player.hp
		var blockable_windup := m.state == MinionBase.State.WINDUP \
			and not m.is_attack_unblockable() \
			and m.attack_block_type == MinionBase.AttackBlockType.ATTACK_BLOCKABLE
		var telegraph_ok := true
		var enemy_crescent_ok := false
		Input.action_press("block")
		await physics_frame
		for i in 60:
			await physics_frame
			min_x = minf(min_x, m.global_position.x)
			var mm: Color = m.sprite.modulate
			if m.state == MinionBase.State.WINDUP and (mm.g < mm.r - 0.01 or (mm.r >= 0.99 and mm.g <= 0.1)):
				telegraph_ok = false
			if not enemy_crescent_ok:
				var crescent: AnimatedSprite2D = _first_crescent(m)
				if crescent != null:
					enemy_crescent_ok = _on_sheet(crescent, ENEMY_SHEET) \
						and crescent.self_modulate.is_equal_approx(m.sprite_colour)
		Input.action_release("block")
		# blocked melee halves damage: 1 dmg -> 0.5
		check("blocked melee halved damage", is_equal_approx(player.hp, hp_before - 0.5))
		check("blocking attacker bounced %.1f px" % (x_before - min_x), x_before - min_x >= 10.0)
		check("C7: the square's wind-up goes through _enter_windup as a BLOCKABLE attack", blockable_windup)
		check("C7: _windupNormal pulses green/white, never red", telegraph_ok)
		check("A1: the slashing square shows its tinted enemy crescent", enemy_crescent_ok)
		player.hp = Constants.PLAYER_MAX_HP

	# --- 8 + B1: the fired beam is art, not a hitbox visual (it stays visible
	# with the hitbox toggle off, while the wind-up rectangle follows it), it
	# extends from the player's front, and the shot bounces the player back
	if not squares.is_empty():
		var far: MinionSquare = squares[0]
		far.global_position = Vector2(1376.0, 804.0)
		far.state = MinionBase.State.PATROL
		far.velocity = Vector2.ZERO
	player.global_position = Vector2(400.0, 168.0)
	player.velocity = Vector2.ZERO
	await physics_frame
	settings.set_hitbox_visuals_visible(false)
	player.facing = 1
	player._cd_laser = 0.0
	var x_before_shot := player.global_position.x
	var near_edge := x_before_shot + Constants.LASER_HITBOX_OFFSET.x - Constants.LASER_SIZE.x * 0.5
	Input.action_press("laser")
	await physics_frame
	Input.action_release("laser")
	await physics_frame
	var charging: Array = []
	_collect_script(player, "laser.gd", charging)
	var windup_hidden := false
	if charging.size() == 1:
		var windup: ColorRect = charging[0]._windup_rect
		windup_hidden = windup != null and windup.size.x > 0.0 and not windup.visible
	await create_timer(Constants.LASER_FRONT_LAG + 0.05).timeout
	var fired: Array = []
	_collect_script(player, "laser.gd", fired)
	var beam_ok := false
	if fired.size() == 1:
		var beam: Sprite2D = fired[0]._fire_sprite
		var beam_width: float = beam.texture.get_width() * beam.scale.x
		beam_ok = beam.visible and not beam.is_in_group("hitbox_visuals") \
			and absf(beam_width - Constants.LASER_SIZE.x) < 0.01 \
			and absf(beam.global_position.x - (player.global_position.x + Constants.LASER_HITBOX_OFFSET.x - Constants.LASER_SIZE.x * 0.5)) < 1.0
	await create_timer(0.15).timeout
	var recoil: float = player.global_position.x - x_before_shot
	settings.set_hitbox_visuals_visible(true)
	check("laser visual extends from source (facing right, %d px wide)" % int(Constants.LASER_SIZE.x), beam_ok)
	check("B1: the wind-up rectangle follows the hitbox toggle (hidden with visuals off)", windup_hidden)
	print("PROBE INFO: laser probe: %d charging, %d fired" % [charging.size(), fired.size()])
	check("B1: the fired beam stays visible with hitbox visuals off", beam_ok)
	check("B1: the shot bounces the player back %.1f px" % recoil, absf(recoil + Constants.LASER_RECOIL_PX) < 0.6)

	await _probe_quick_fall(player)
	await _probe_guard_break_roll(player, boss)
	# the level may have restarted mid-probe (a death frees the old
	# enemies); refresh the captured squares before the crescent checks
	squares = _live_squares()
	await _probe_enemy_crescent(squares)
	await _probe_keybinds_screens(ui)
	await _probe_settings_return(ui)
	_probe_api()

	# --- 9: minion jump at wall while chasing
	squares = _live_squares()
	var m2: MinionSquare = squares[1] if squares.size() > 1 else null
	if m2 == null:
		check("minion jump at wall probe (no second square)", false)
	else:
		# the underground corridor: a solid ceiling-to-floor wall at
		# x = -9 (cells -9,-44..-55) with a flat floor under both sides;
		# the square chases left, hits the wall and must jump
		# the spawn room: the wall column (cell x=-4, rows 0..2) rises
		# from the surface row 3; a square on the surface chases left
		# toward the player standing on the wall top and must jump at it
		# v1.4.1: the wall column at cell x=-4 spans rows 0..3 but the
		# 2D detection (y range 128) cannot see a player 192 px up on the
		# wall top, so stage the chase on the surface with the player
		# BEYOND the wall at the same height: the wall blocks the line of
		# walking, the square chases and must jump. The player is placed on
		# the row-3 surface (x -3..13); the square starts right of it.
		# the wall column at cell x=17 (world 1056..1120) rises from the
		# row-3 surface (which spans world -192..2816): a square right of
		# the wall chases left toward a player beyond it and must jump
		# the level's v1.4.1 geometry has no wall that rises beside a
		# floor within the 2D detection box, so the probe spawns a
		# temporary wall on the surface: the square chasing left must
		# jump at it (the real levels exercise this over their walls)
		var wall := StaticBody2D.new()
		var cs := CollisionShape2D.new()
		var rect := RectangleShape2D.new()
		rect.size = Vector2(64.0, 256.0)
		cs.shape = rect
		wall.add_child(cs)
		game.add_child(wall)
		wall.global_position = Vector2(300.0, 100.0)
		m2._player.global_position = Vector2(200.0, 168.0)
		m2.global_position = Vector2(400.0, 164.0)
		m2.velocity = Vector2.ZERO
		m2.state = MinionBase.State.PATROL
		await physics_frame
		await physics_frame
		m2.state = MinionBase.State.CHASE
		var jumped := false
		for i in 200:
			await physics_frame
			if m2.velocity.y < -100.0:
				jumped = true
				break
		check("chasing minion jumps at wall", jumped)
		wall.queue_free()

	# --- 10: walk anim on square minion while chasing
	if not is_instance_valid(m2):
		# the level was restarted mid-probe (the player died in the roll
		# test and the old enemies were freed): re-find a live square
		m2 = null
		for e in get_nodes_in_group("enemies"):
			if e is MinionSquare:
				m2 = e
				break
	check("square minion has walk anim", m2 != null and is_instance_valid(m2) and m2._walk_anim != null)
	if m2 and is_instance_valid(m2) and m2._walk_anim:
		check("square walk anim has 12 frames",
			m2._walk_anim.sprite_frames.get_frame_count(&"walk") == 12)

	print("PROBE SUMMARY: %d pass, %d fail" % [passes, fails.size()])
	for f in fails:
		print("  FAIL: ", f)
	quit(0 if fails.is_empty() else 1)


## C4: _quick_fall replaced _apply_crouch; nothing is resized and on the
## ground S only blocks.
func _probe_quick_fall(player: Player) -> void:
	var box: RectangleShape2D = player.shape.shape as RectangleShape2D
	var size0: Vector2 = box.size
	var sprite_scale0: Vector2 = player.sprite.scale
	Input.action_press("block")
	await physics_frame
	await physics_frame
	var grounded_block: bool = player.is_blocking()
	check("C4: player.gd has _quick_fall and no _apply_crouch",
		player.has_method("_quick_fall") and not player.has_method("_apply_crouch"))
	check("C4: holding S on the ground only blocks (hitbox %s and sprite scale untouched)" % size0,
		grounded_block and box.size == size0 and player.sprite.scale == sprite_scale0)
	Input.action_release("block")
	await physics_frame
	player.velocity = Vector2.ZERO
	player._quick_fall(true, 0.5)
	check("C4: _quick_fall adds %d px/s^2 to the fall while active" % int(Constants.CROUCH_FALL_ACCEL),
		absf(player.velocity.y - Constants.CROUCH_FALL_ACCEL * 0.5) < 0.001)
	player.velocity = Vector2.ZERO


## C5, C6, C7 and A3 on the Circle: attack block types, the hit-range that
## extends from the centre over the wind-up and disappears with the first
## moving frame, the unblockable roll hit on a blocking player (full
## damage, red flash, 2 s without blocking at half speed) and the dash
## lines. The Circle is far from the player here, so the roll itself is
## delivered through take_melee_damage with the real unblockable attacker.
func _probe_guard_break_roll(player: Player, boss: BossCircle) -> void:
	check("C2: the death chunks scatter at 256 px/s for 1 s",
		Constants.MINION_DEATH_CHUNK_SPEED == 256.0 and Constants.MINION_DEATH_CHUNK_TIME == 1.0)
	check("A3: one dash-line set every interval of rolling, each living 1 s",
		Constants.BOSS_DASH_LINE_INTERVAL == 0.25 and Constants.BOSS_DASH_LINE_TIME == 1.0
		and Constants.BOSS_ROLL_DURATION == 2.25)
	check("Proj_Changes: the roll is 1.5x faster and 1.5x longer",
		Constants.BOSS_ROLL_SPEED == 384.0 and Constants.BOSS_ROLL_DURATION == 2.25)
	if boss == null:
		check("boss_circle is in the level", false)
		return
	var count0: int = boss._attack_count
	var state0: int = boss.state
	var pos0: Vector2 = boss.global_position
	boss._attack_count = 0
	check("C7: the Circle's slashes are BLOCKABLE attacks",
		boss._next_attack_block_type() == MinionBase.AttackBlockType.ATTACK_BLOCKABLE)
	boss._attack_count = Constants.BOSS_ROLL_EVERY - 1
	check("C7: every third Circle attack (the roll) is UNBLOCKABLE",
		boss._next_attack_block_type() == MinionBase.AttackBlockType.ATTACK_UNBLOCKABLE)
	# wind the roll up for real: unblockable latch + hit-range telegraph.
	# The roll is staged on the flat surface run (the deep spawn corridor
	# would drop the bodies and restart the level mid-probe).
	boss._attack_count = Constants.BOSS_ROLL_EVERY - 1
	boss.facing = 1
	boss.velocity = Vector2.ZERO
	boss.global_position = Vector2(0.0, 164.0)
	player.global_position = Vector2(-70.0, 168.0)
	# v1.4.2: bosses stay dormant (hidden, physics off) until the gate
	# activates; wake this one so the roll checks exercise the real FSM
	boss.show()
	boss.set_physics_process(true)
	boss.dormant = false
	player.velocity = Vector2.ZERO
	await physics_frame
	boss._enter_windup()
	var rect: ColorRect = boss._roll_hitrange
	var exists: bool = rect != null and rect.is_inside_tree()
	check("C7: _enter_windup latches the roll as unblockable",
		boss.state == MinionBase.State.WINDUP and boss.is_attack_unblockable())
	check("C5: the roll hit-range exists from the first wind-up frame", exists)
	var end_local: float = BossCircle.ROLL_HITRANGE_BODY + Constants.BOSS_ROLL_DURATION * Constants.BOSS_ROLL_SPEED
	var len0: float = rect.size.x if exists else -1.0
	var height0: float = rect.size.y if exists else -1.0
	var anchored: bool = exists and (absf(rect.position.x) < 0.01 or absf(rect.position.x + rect.size.x) < 0.01)

	# C6: the unblockable roll hit lands on a blocking player
	player.hp = Constants.PLAYER_MAX_HP
	player._invuln = 0.0
	player._disabled_time = 0.0
	Input.action_press("block")
	await physics_frame
	var was_blocking: bool = player.is_blocking()
	player.take_melee_damage(BossCircle.ROLL_CONTACT_DAMAGE, 1.0, 1, boss)
	await physics_frame
	# no more mid-probe deaths (a death restarts the level and frees the
	# boss/squares this probe still holds); 1 hp is plenty to survive
	player.hp = maxf(player.hp, 1.0)
	player._invuln = 99.0
	var body: Color = player.sprite.modulate
	var hp_lost: float = Constants.PLAYER_MAX_HP - player.hp
	var speed: float = player._current_speed()
	check("C6: an unblockable hit deals its full damage through a raised shield (%.1f HP lost)" % hp_lost,
		was_blocking and absf(hp_lost - BossCircle.ROLL_CONTACT_DAMAGE) < 0.001)
	check("C6: the guard break keeps the shield down while S is held and disables the player",
		not player.is_blocking() and not player._shield.visible and player.is_disabled())
	check("C6: the disabled player moves at half speed (%d px/s)" % int(speed),
		absf(speed - Constants.PLAYER_SPEED * Constants.UNBLOCKABLE_SPEED_MULTIPLIER) < 0.01)
	check("C6: the player flashes bright red on a guard break (%s)" % body,
		body.r >= 0.99 and body.g <= 0.01 and body.b <= 0.01)

	# C5: half-way through the wind-up the box has grown from the centre
	await create_timer(boss.attack_front_lag * 0.5).timeout
	var winding: bool = boss.state == MinionBase.State.WINDUP and boss._roll_hitrange != null
	var len1: float = boss._roll_hitrange.size.x if winding else -1.0
	var height1: float = boss._roll_hitrange.size.y if winding else -1.0
	check("C5: the hit-range starts at the Circle's centre and extends gradually (%.0f -> %.0f of %.0f local px in half the telegraph)" % [len0, len1, end_local],
		len0 < 0.01 and len1 > end_local * 0.3 and len1 < end_local)
	check("C5: the hit-range keeps its height and its near edge stays at the centre",
		absf(height0 - BossCircle.ROLL_HITRANGE_HEIGHT) < 0.01
		and absf(height1 - BossCircle.ROLL_HITRANGE_HEIGHT) < 0.01 and anchored)
	var waited := 0
	while boss.state == MinionBase.State.WINDUP and waited < 60:
		await physics_frame
		waited += 1
	await physics_frame
	if is_instance_valid(boss):
		check("C5: the hit-range is gone once the Circle starts moving (%d wind-up frames)" % waited,
			boss.state == MinionBase.State.ROLL and boss._roll_hitrange == null and boss.velocity.x != 0.0)
	else:
		check("C5: the hit-range is gone once the Circle starts moving (boss freed)", false)

	# A3 over the whole roll: every dash line's life in physics frames
	var born: Dictionary = {}        # instance id -> frame first seen
	var done: Dictionary = {}        # instance id -> true once it is gone
	var lifetimes: Array[float] = []
	var birth_frames: Array[int] = []
	var dir_flips := 0
	var last_dir: int = boss._roll_dir
	var blocking_back := -1
	for f in 200:
		await physics_frame
		if not is_instance_valid(boss) or not is_instance_valid(player):
			break   # a mid-probe level restart freed the bodies
		if blocking_back < 0 and player.is_blocking():
			blocking_back = f
		if boss._roll_dir != last_dir:
			dir_flips += 1
			last_dir = boss._roll_dir
		var live: Dictionary = {}
		for line in get_nodes_in_group(Constants.GROUP_DASH_LINES):
			var id: int = line.get_instance_id()
			live[id] = true
			if not born.has(id):
				born[id] = f
				birth_frames.append(f)
		for id in born.keys():
			if not live.has(id) and not done.has(id):
				done[id] = true
				lifetimes.append(float(f - int(born[id])))
	var life_ok := not lifetimes.is_empty()
	for life in lifetimes:
		if life < 56.0 or life > 66.0:
			life_ok = false
	var first_set: int = birth_frames[0] if not birth_frames.is_empty() else -1
	var second_set: int = birth_frames[Constants.DASH_SPEED_LINES] if birth_frames.size() > Constants.DASH_SPEED_LINES else -1
	Input.action_release("block")
	print("PROBE INFO: roll dash lines: %d lines born on frames %s, lives %s frames; dir flips %d; blocking back at frame %d" % [
		born.size(), str(birth_frames), str(lifetimes), dir_flips, blocking_back])
	check("A3: the rolling Circle trails a fresh set of %d dash lines every %.2f s" % [Constants.DASH_SPEED_LINES, Constants.BOSS_DASH_LINE_INTERVAL],
		birth_frames.size() >= 2 * Constants.DASH_SPEED_LINES
		and absf(second_set - first_set - roundi(Constants.BOSS_DASH_LINE_INTERVAL * 60.0)) <= 4.0)
	life_ok = not lifetimes.is_empty() and lifetimes.size() >= 14
	for life in lifetimes:
		if life < 56.0 or life > 66.0:
			life_ok = false
	check("A3: every dash-line set disappears after 1 s (lives %s frames)" % str(lifetimes), life_ok)
	# the disable window starts at the guard break, ~16 frames before the
	# measuring loop begins (half-telegraph timer + wind-up wait), so the
	# in-loop frame is offset; allow for it
	check("C6: blocking comes back by itself once the 2 s have passed (frame %d)" % blocking_back,
		blocking_back > 0 and blocking_back >= roundi(Constants.UNBLOCKABLE_DISABLE_TIME * 60.0) - 22)
	check("boss roll bounces off the arena's end wall (direction flips: %d)" % dir_flips, dir_flips >= 1)
	# leave the Circle as it was
	player._invuln = 0.0
	if is_instance_valid(boss):
		boss.state = state0
		boss._attack_count = count0
		boss._state_time = 0.0
		boss.velocity = Vector2.ZERO
		boss.sprite.rotation = 0.0
		boss.global_position = pos0
	player._disabled_time = 0.0
	player.hp = Constants.PLAYER_MAX_HP


## A1: any enemy with the slash skill calls MinionBase.slash_crescent_fx();
## the crescent plays the enemy strip, tinted with the body colour through
## self_modulate, and mirrors with the facing.
func _probe_enemy_crescent(squares: Array) -> void:
	var base: Script = load("res://scripts/minion_base.gd")
	check("A1: MinionBase.slash_crescent_fx() builds crescents off enemy_slash_crescent.png",
		base.has_script_method("slash_crescent_fx") and Fx.ENEMY_SLASH_CRESCENT_SHEET.resource_path == ENEMY_SHEET)
	var callers: Array[String] = _scripts_using("slash_crescent_fx()")
	check("A1: minion_square.gd and boss_circle.gd call the shared crescent (%s)" % str(callers),
		callers.has("minion_square.gd") and callers.has("boss_circle.gd"))
	if squares.is_empty():
		check("A1: a live square shows the tinted, mirrored enemy crescent", false)
		return
	var m: MinionSquare = squares[0]
	var facing0: int = m.facing
	m.facing = 1
	m.slash_crescent_fx()
	var crescent: AnimatedSprite2D = m.get_child(m.get_child_count() - 1) as AnimatedSprite2D
	check("A1: slash_crescent_fx() adds the enemy strip in front of a right-facing body",
		_on_sheet(crescent, ENEMY_SHEET) and crescent.self_modulate.is_equal_approx(m.sprite_colour)
		and not crescent.flip_h and crescent.position.x > 0.0 and crescent.get_parent() == m)
	m.facing = -1
	m.slash_crescent_fx()
	crescent = m.get_child(m.get_child_count() - 1) as AnimatedSprite2D
	check("A1: the enemy crescent mirrors onto a left-facing body",
		_on_sheet(crescent, ENEMY_SHEET) and crescent.flip_h and crescent.position.x < 0.0
		and crescent.self_modulate.is_equal_approx(m.sprite_colour) and crescent.modulate == Color.WHITE)
	m.facing = facing0


## C3 (settings_hud keybinds list: dark-grey background, light-grey text)
## and A2 (the square grey "X" button on both keybinds screens).
func _probe_keybinds_screens(ui: Node) -> void:
	var sh = ui.settings_hud
	var list: RichTextLabel = sh.keybinds_list
	var sb: StyleBox = list.get_theme_stylebox("normal")
	var bg: Color = (sb as StyleBoxFlat).bg_color
	var fg: Color = list.get_theme_color("default_color")
	# v1.6: retargeted to the user's cyan HUD palette (the old checks
	# demanded the v1.5 grey theme)
	check("C3: the settings KeybindsList has the HUD cyan background (%s)" % bg,
		sb is StyleBoxFlat and absf(bg.r - 0.234) < 0.05 and absf(bg.g - 0.83) < 0.05
		and absf(bg.b - 0.945) < 0.05 and bg.a > 0.99)
	check("C3: the settings KeybindsList has dark-blue text (%s)" % fg,
		fg.r < 0.2 and fg.g < 0.2 and fg.b > 0.3
		and fg.get_luminance() < bg.get_luminance())
	for hud in [sh, ui.pause_hud]:
		var label: String = hud.name
		var close: Button = hud.keybinds_close
		var box: StyleBox = close.get_theme_stylebox("normal")
		var box_bg: Color = (box as StyleBoxFlat).bg_color
		check("A2: %s has a small square normal-grey button with a black X" % label,
			close.text == "X" and close.custom_minimum_size == Vector2(32.0, 32.0)
			and box is StyleBoxFlat and box_bg.is_equal_approx(HudTheme.BUTTON_NORMAL)
			and (box as StyleBoxFlat).get_corner_radius(CORNER_TOP_LEFT) == 0
			and close.get_theme_color("font_color") == Color.BLACK)
		hud._set_keybinds_visible(true)
		var popup_shown: bool = hud.keybinds_popup.visible and close.visible
		close.pressed.emit()
		check("A2: X closes the %s keybinds screen" % label,
			popup_shown and not hud.keybinds_popup.visible and not close.visible)


## B2: the Settings HUD remembers the screen it was opened from.
func _probe_settings_return(ui: Node) -> void:
	check("B2: UiManager records the screen the settings were opened from",
		"_settings_from" in ui and ui.has_method("_close_settings"))
	ui._on_in_game_settings()
	await process_frame
	var opened_from: int = ui._settings_from
	var settings_shown: bool = ui.settings_hud.visible
	_tap_key(KEY_M)
	await process_frame
	await process_frame
	check("B2: M on the in-game Settings HUD returns to the game, unpaused",
		opened_from == UiManager.Screen.GAME and settings_shown and not ui.settings_hud.visible
		and not ui.pause_hud.is_open() and not paused and ui.settings_button.visible)
	ui._on_menu_settings()
	await process_frame
	var menu_hidden: bool = not ui.main_menu.visible
	ui._close_settings()
	await process_frame
	check("B2: closing settings opened from the menu shows the menu again (no softlock)",
		menu_hidden and ui.main_menu.visible and not ui.settings_hud.visible and not paused)
	ui.main_menu.visible = false


## Script-level checks: the C7 wind-up split, C1's retired sheet, A2's
## theme helper.
func _probe_api() -> void:
	var base: Script = load("res://scripts/minion_base.gd")
	check("C7: minion_base has _windup_normal and _windup_unblockable, no plain _windup",
		base.has_script_method("_windup_normal") and base.has_script_method("_windup_unblockable")
		and not base.has_script_method("_windup"))
	check("C7: the unblockable telegraph colour is bright red",
		MinionBase.UNBLOCKABLE_FLASH_COLOR == Color(1.0, 0.0, 0.0))
	var old_sheet_users: Array[String] = _scripts_using("slash_crescent_frames.png")
	old_sheet_users.erase("feature_probe.gd")   # this check names the file itself
	check("C1: no script still references slash_crescent_frames.png", old_sheet_users.is_empty())
	var theme: Script = load("res://scripts/hud_theme.gd")
	check("A2: HudTheme styles the close button", theme.has_script_method("style_close_button"))


func _tap_key(keycode: Key) -> void:
	for pressed in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = keycode
		ev.physical_keycode = keycode
		ev.pressed = pressed
		Input.parse_input_event(ev)


## True when the animated sprite plays a 3-frame swing off the given sheet.
func _on_sheet(anim: AnimatedSprite2D, sheet: String) -> bool:
	if anim == null:
		return false
	var frames: SpriteFrames = anim.sprite_frames
	if frames.get_frame_count(&"swing") != 3:
		return false
	var tex := frames.get_frame_texture(&"swing", 0) as AtlasTexture
	return tex != null and tex.atlas.resource_path == sheet


func _crescent_count(node: Node) -> int:
	var n := 0
	for c in node.get_children():
		if c is AnimatedSprite2D and String(c.name).begins_with("SlashCrescent"):
			n += 1
		n += _crescent_count(c)
	return n


func _first_crescent(node: Node) -> AnimatedSprite2D:
	for c in node.get_children():
		if c is AnimatedSprite2D and String(c.name).begins_with("SlashCrescent"):
			return c
		var deeper := _first_crescent(c)
		if deeper != null:
			return deeper
	return null


## Names of the scripts under res://scripts whose source contains `text`.
func _scripts_using(text: String) -> Array[String]:
	var hits: Array[String] = []
	for file in DirAccess.get_files_at("res://scripts"):
		if not file.ends_with(".gd"):
			continue
		for line in FileAccess.get_file_as_string("res://scripts/" + file).split("\n"):
			if not line.strip_edges().begins_with("#") and line.contains(text):
				hits.append(file)
				break
	return hits


func _collect_script(node: Node, script_file: String, out: Array) -> void:
	for c in node.get_children():
		var s: Script = c.get_script()
		if s != null and s.resource_path.ends_with(script_file):
			out.append(c)
		_collect_script(c, script_file, out)

## Live minion_squares in the tree right now (after any level restart).
func _live_squares() -> Array:
	var out: Array = []
	for e in get_nodes_in_group("enemies"):
		if is_instance_valid(e) and e is MinionSquare:
			out.append(e)
	return out
