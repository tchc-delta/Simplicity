class_name Player
extends CharacterBody2D
## Player with the full specification moveset:
##   W jump   A/D move   S block (hold; extra fall acceleration in mid-air)
##   Space slash (CD 0.5)   E laser (CD 3, front-lag, 10 px recoil)
##   Shift dash (CD 1, +12.5 u/s for 0.15 s)
## HP 5. UI reads everything it needs through the public vars at the bottom.
##
## Bug fix (Proj_Bugs): gravity is now applied from Constants.GRAVITY and
## crouch falling acceleration from Constants.CROUCH_FALL_ACCEL, so the
## player jumps properly and falls into the void when no tile is under it.
##
## Feedback (Proj_NewFeatures): walk animation from Triangle_Spin.png,
## walking pebbles, block shield + attacker bounce, dash speed lines with
## camera lead, and the slash crescent.
##
## Proj_Changes v1.4:
##   - "S" no longer changes the hitbox or sprite: _quick_fall only adds
##     falling acceleration while S is held in mid-air; on the ground S
##     just blocks
##   - an UNBLOCKABLE enemy hit (boss_circle's roll) goes through the
##     shield: normal damage, a bright red flash and a 2 s "disabled"
##     state (no blocking, half speed), see _on_guard_broken
## Proj_Bugs v1.4: firing the laser knocks the player 10 px backwards
## (apply_recoil).

signal hp_changed(hp: float)
signal cooldown_changed(which: StringName, remaining: float, total: float)
signal died
## fires when a transfer reward flips an ability flag (hud rebuilds the
## double-dash bar split when reward_double_dash turns on)
signal reward_changed(which: StringName)

const _NORMAL_SHAPE := Vector2(48, 48)   # standing box (matches player.tscn)
## Body colour during the invulnerability window after a hit.
const HURT_BLINK_COLOUR := Color(1.0, 1.0, 1.0, 0.5)
const SLASH_SCENE := preload("res://scenes/player/slash.tscn")
const LASER_SCENE := preload("res://scenes/player/laser.tscn")
const LASER_TEXTURE := preload("res://assets/sprites/laser_yellow.png")
const SHIELD_TEXTURE := preload("res://assets/sprites/shield.png")
const CHARGE_FLASH_COLOUR := Color(0.82, 0.463, 1.0, 1.0)   # laser wind-up flash

var facing: int = 1
## menu backdrop mode (bug fix: the menu player used to fall and die in a
## loop) -- walks left-to-right on a straight path, camera off, all damage
## and gameplay input disabled
var menu_walk := false:
	set(v):
		var was_walking := menu_walk
		menu_walk = v
		if v and not was_walking:
			ability_locked = true
			_blocking = false
			_shield.visible = false
		elif not v and was_walking:
			# leaving the backdrop: give the abilities back
			ability_locked = false
## Change (Proj_Changes): while the laser winds up (_ready in laser.gd),
## every ability except Dash (and movement) is locked
var ability_locked := false
var max_hp: float = Constants.PLAYER_MAX_HP:
	set(v):
		# Proj_Additions: each level past 1 adds +1 heart
		max_hp = maxf(1.0, v)

var hp: float = Constants.PLAYER_MAX_HP:
	set(v):
		var was_alive := hp > 0.0
		hp = clampf(v, 0.0, max_hp)
		hp_changed.emit(hp)
		if hp <= 0.0 and was_alive:
			_shatter_on_death()
			died.emit()

var _cd_slash: float = 0.0
var _cd_laser: float = 0.0
var _cd_dash: float = 0.0
var _dash_time: float = 0.0
# Proj_Bugs v1.6 (Double Dash): with the ability, DASH_COOLDOWN grows to
# 1.25 s but is spent in two half-length segments -- the HUD shows two
# half-width bars, each use drops the TOTAL by one half. "1.25 s CD per
# charge, 2 charges" reads as: the first dash is available immediately,
# the next dash 0.5 s later, and the full gauge recharges over 2.5 s.
var _dash_charges: float = 1.0   # 0..2 in half-charge units
var _dash_charge_buildup: float = 0.0
var _dash_gap: float = 0.0   # >= DOUBLEDASH_MIN_GAP between double dashes
var _blocking: bool = false
var _invuln: float = 0.0
var _spawn_point: Vector2
var _pebble_timer: float = 0.0
var _was_dashing: bool = false
var _cam_tween: Tween
# Proj_Changes v1.4: guard break -- while > 0 the player is "disabled":
# no blocking and half speed
var _disabled_time: float = 0.0
# Proj_Bugs v1.4: laser recoil -- a fixed backward velocity for a short
# burst, so the body travels exactly the requested distance
var _recoil_time: float = 0.0
var _recoil_velocity_x: float = 0.0
var _hurt_tween: Tween
var _charge_fx_tween: Tween
var _laser_charging := false   # true while a laser wind-up runs (no blocking)
var level := 1   # game.gd syncs this; +1 damage per level past 1


## Proj_Additions: every attack's damage is its base + (level - 1); the
## same helper serves future-added abilities.
func attack_damage(base: float) -> float:
	return base + (level - 1) * Constants.LEVEL_DAMAGE_BONUS
var _dead_fx_done := false   # one shatter per death

# ---- Proj_Additions reward abilities (transfer screen picks; they last
# until the game ends or a Restart Game from the menu)
var reward_double_dash := false:
	set(v):
		if v != reward_double_dash:
			reward_double_dash = v
			if v:
				# choosing the ability tops the gauge up to the full 2
				# charges (Proj_Bugs v1.6)
				_dash_charges = 2.0
				_dash_charge_buildup = 0.0
			reward_changed.emit(&"double_dash")
# Proj_Bugs v1.7 (Quick Draw CD bar): every reward flag now announces
# itself through reward_changed, so the HUD shows the ability's CD row the
# moment the ability is chosen in the transfer (and hides it again when a
# full restart resets the ability). The plain flags carried no signal
# before, so the authored QuickDrawRow never became visible.
var reward_shadow_step := false:
	set(v):
		if v != reward_shadow_step:
			reward_shadow_step = v
			reward_changed.emit(&"shadow_step")
var reward_montante := false:
	set(v):
		if v != reward_montante:
			reward_montante = v
			reward_changed.emit(&"montante")
var reward_quick_draw := false:
	set(v):
		if v != reward_quick_draw:
			reward_quick_draw = v
			reward_changed.emit(&"quick_draw")
var reward_holy_beam := false:
	set(v):
		if v != reward_holy_beam:
			reward_holy_beam = v
			reward_changed.emit(&"holy_beam")

var _shield: Sprite2D
var _walk_anim: AnimatedSprite2D
var _block_fx_tween: Tween

@onready var sprite: Sprite2D = $Sprite2D
@onready var shape: CollisionShape2D = $CollisionShape2D
@onready var _cam: Camera2D = $Camera2D


func _ready() -> void:
	add_to_group(Constants.GROUP_PLAYER)
	_spawn_point = position
	_build_shield()
	_build_walk_anim()
	hp_changed.emit(hp)


# ------------------------------------------------------------------ visuals
func _build_shield() -> void:
	_shield = Sprite2D.new()
	_shield.texture = SHIELD_TEXTURE
	_shield.position = Vector2(facing * 26.0, 0.0)
	_shield.visible = false
	add_child(_shield)


func _build_walk_anim() -> void:
	var frames := SpriteFrames.new()
	frames.add_animation(&"walk")
	frames.set_animation_speed(&"walk", 20.0)
	frames.set_animation_loop(&"walk", true)
	var tex: Texture2D = load("res://assets/sprites/spritesheets/player_walk.png")
	for i in 8:
		var atlas := AtlasTexture.new()
		atlas.atlas = tex
		atlas.region = Rect2(i * 64.0, 0.0, 64.0, 64.0)
		frames.add_frame(&"walk", atlas)
	_walk_anim = AnimatedSprite2D.new()
	_walk_anim.sprite_frames = frames
	_walk_anim.scale = Vector2(0.9, 0.9)
	_walk_anim.visible = false
	add_child(_walk_anim)

# ------------------------------------------------------------------- input
func _physics_process(delta: float) -> void:
	_tick_timers(delta)

	# --- menu backdrop (bug fix: the menu player used to fall and die in
	# a loop): walk left-to-right on a straight path, teleport back to the
	# left once fully off-screen; gameplay input is locked (only "M"
	# still reaches the UI layer), and no damage applies
	if menu_walk:
		velocity.y = 0.0
		velocity.x = Constants.PLAYER_SPEED * 0.6
		facing = 1
		sprite.flip_h = false
		global_position += velocity * delta
		var screen_left := _screen_left_edge()
		var screen_right := screen_left + _screen_width()
		if global_position.x > screen_right + 64.0:
			global_position.x = screen_left - 64.0
		move_and_slide()
		_walk_visual()
		return

	# --- jump: instant upward velocity, only from the floor. Holding W
	# (Proj_Changes) auto-jumps the moment the player lands instead of
	# needing a fresh press: is_action_pressed covers the held key, the
	# floor check gates it to grounded moments only
	if Input.is_action_pressed("jump") and is_on_floor():
		velocity.y = Constants.JUMP_VELOCITY
		_audio_sfx(&"jumping")

	# --- block (hold S). The shield always comes up, except while a guard
	# break has the player disabled (Proj_Changes v1.4), and while the
	# laser is charging (Proj_Changes v1.4.1: no blocking mid-wind-up)
	var was_blocking := _blocking
	_blocking = Input.is_action_pressed("block") and _disabled_time <= 0.0 			and not _laser_charging
	_shield.visible = _blocking
	if _blocking and not was_blocking:
		_audio_sfx(&"shield_equip")
	elif was_blocking and not _blocking:
		_audio_sfx(&"shield_unequip")
	_shield.position = Vector2(facing * 26.0, 0.0)

	# --- gravity, plus the quick-fall acceleration while S is held in
	# mid-air (Proj_Changes v1.4: on the ground S only blocks; in the air it
	# blocks AND increases the falling acceleration -- nothing is resized)
	var airborne := not is_on_floor()
	if airborne:
		velocity.y += Constants.GRAVITY * delta
		_quick_fall(_blocking, delta)

	var dir := Input.get_axis("move_left", "move_right")
	if dir != 0.0:
		facing = 1 if dir > 0.0 else -1
		sprite.flip_h = dir < 0.0
	velocity.x = dir * _current_speed()
	_apply_recoil(delta)

	if Input.is_action_just_pressed("slash") and not ability_locked:
		_try_slash()
	if Input.is_action_just_pressed("laser") and not ability_locked:
		_try_laser()
	# Proj_Additions: Quick Draw on Q (reward ability): slows the player to
	# 75%, spins a light-gray gun full-circle over 0.25 s, fires 3 bullets
	# toward the cursor 0.5 s apart, then reverses the spin and fades out
	if reward_quick_draw and Input.is_action_just_pressed("quick_draw") and not _quick_drawing and _cd_quick_draw <= 0.0:
		_quick_draw()
	if Input.is_action_just_pressed("dash"):
		_try_dash()

	move_and_slide()
	_walk_visual()
	_emit_walk_pebbles(delta)
	if global_position.y > 1400.0:
		take_damage(99.0, 0.0, 0)   # fell out of the world


## Screen-space helpers for the menu walk loop (viewport, not the camera).
func _screen_left_edge() -> float:
	var cam := _cam
	if cam and is_instance_valid(cam) and cam.enabled:
		return cam.get_screen_center_position().x - _screen_width() * 0.5
	return 0.0


func _screen_width() -> float:
	return float(get_viewport_rect().size.x)


## Quick fall (Proj_Changes v1.4, replaces _apply_crouch): holding S in
## mid-air adds CROUCH_FALL_ACCEL to the fall. It changes no hitbox and no
## sprite; on the ground the caller never activates it, so S just blocks.
func _quick_fall(active: bool, delta: float) -> void:
	if active:
		velocity.y += Constants.CROUCH_FALL_ACCEL * delta


## Laser recoil (Proj_Bugs v1.4): while a recoil burst runs, the body
## moves backwards at the burst velocity instead of the input speed. The
## last frame is scaled to the time left, so the body travels exactly the
## distance apply_recoil was given.
func _apply_recoil(delta: float) -> void:
	if _recoil_time <= 0.0:
		return
	velocity.x = _recoil_velocity_x * minf(_recoil_time, delta) / delta
	_recoil_time = maxf(0.0, _recoil_time - delta)


## Push the player `px` px in direction dir (+1 right / -1 left), as a
## short constant-velocity burst (see _apply_recoil). Called by the laser
## the moment it fires.
func apply_recoil(px: float, dir: int) -> void:
	_recoil_time = Constants.LASER_RECOIL_TIME
	_recoil_velocity_x = dir * px / Constants.LASER_RECOIL_TIME


func _tick_timers(delta: float) -> void:
	_cd_slash = maxf(0.0, _cd_slash - delta)
	_cd_laser = maxf(0.0, _cd_laser - delta)
	_cd_dash = maxf(0.0, _cd_dash - delta)
	_invuln = maxf(0.0, _invuln - delta)
	_dash_gap = maxf(0.0, _dash_gap - delta)
	_cd_quick_draw = maxf(0.0, _cd_quick_draw - delta)
	if reward_double_dash and _dash_charges < 2.0:
		# recharge half a charge every DOUBLE_DASH_CD seconds
		_dash_charge_buildup += delta
		while _dash_charge_buildup >= Constants.DOUBLE_DASH_CD and _dash_charges < 2.0:
			_dash_charge_buildup -= Constants.DOUBLE_DASH_CD
			_dash_charges = minf(2.0, _dash_charges + 0.5)
		if _dash_charges >= 2.0:
			_dash_charge_buildup = 0.0
	_disabled_time = maxf(0.0, _disabled_time - delta)
	if _dash_time > 0.0:
		_dash_time = maxf(0.0, _dash_time - delta)
	# dash camera: lead 18 px while dashing, ease back over 0.5 s at the end
	if _dash_time > 0.0 and not _was_dashing:
		_cam_lead(facing * Constants.DASH_CAMERA_LEAD_PX, 0.05)
		Fx.dash_lines(get_parent(), global_position, facing)
		_was_dashing = true
	elif _dash_time <= 0.0 and _was_dashing:
		_cam_lead(0.0, Constants.DASH_CAMERA_EASE_TIME)
		_was_dashing = false
	# emit each frame; HUD progress bars need continuous values
	cooldown_changed.emit(&"slash", _cd_slash, Constants.SLASH_COOLDOWN)
	cooldown_changed.emit(&"laser", _cd_laser, Constants.LASER_COOLDOWN)
	# Proj_Bugs v1.7 (Double Dash CD bars): with the ability the gauge state
	# lives in _dash_charges -- _cd_dash is never set while the ability owns
	# the gauge, so emitting it kept both half-bars pinned at full no matter
	# how many dashes were spent. The remaining gauge (in half-charge units,
	# scaled to seconds) drains right-to-left in the HUD as dashes are spent.
	if reward_double_dash:
		cooldown_changed.emit(&"dash",
			(2.0 - _dash_charges) * Constants.DOUBLE_DASH_CD, _dash_total_cooldown())
	else:
		cooldown_changed.emit(&"dash", _cd_dash, _dash_total_cooldown())
	cooldown_changed.emit(&"quick_draw", _cd_quick_draw, QUICK_DRAW_COOLDOWN)


func _cam_lead(offset_x: float, time: float) -> void:
	if _cam_tween:
		_cam_tween.kill()
	_cam_tween = create_tween()
	_cam_tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	# offset, not position: position_smoothing_enabled would fight a manual
	# position tween; offset composes with the smoothed follow
	_cam_tween.tween_property(_cam, "offset:x", offset_x, time)


func _current_speed() -> float:
	var base: float = Constants.PLAYER_SPEED
	if _dash_time > 0.0:
		base += Constants.DASH_BONUS
	if _blocking:
		base *= 0.5
	if _disabled_time > 0.0:
		base *= Constants.UNBLOCKABLE_SPEED_MULTIPLIER
	return base * _quick_draw_slow


# ----------------------------------------------------------------- attacks
func _try_slash() -> void:
	if _cd_slash > 0.0 or _blocking:
		return
	_cd_slash = Constants.SLASH_COOLDOWN
	_audio_sfx(&"player_slash")
	var hit: Area2D = SLASH_SCENE.instantiate()
	hit.facing_dir = facing
	# Proj_NewFeatures change: one constant positions the hitbox --
	# SLASH_HITBOX_OFFSET is the centre-to-centre offset, so the near edge
	# stays flush against the 48x48 player box regardless of slash size
	var centre_offset := Constants.SLASH_HITBOX_OFFSET
	add_child(hit)
	hit.position = Vector2(facing * centre_offset.x, centre_offset.y)
	# crescent trail at the front of the swing, fading out in 120 ms
	# (Proj_Changes v1.4: the player_slash_crescent.png strip, same cell
	# centre as the Slash scene's own copy, so the two coincide)
	Fx.slash_crescent(get_parent(),
		global_position + Vector2(facing * Fx.SLASH_CRESCENT_FRONT_OFFSET, 0.0), facing)

	if reward_montante:
		# Proj_Bugs v1.6 (Montante): 1.5x slash hitbox AND animation.
		# CollisionShape2D.scale does not reliably scale physics shapes, so
		# the rectangle's size itself grows (SLASH_SIZE is 1x3 units ->
		# 1.5x4.5). The crescent art scales the same 1.5x.
		var shape_node := hit.get_node_or_null("CollisionShape2D") as CollisionShape2D
		if shape_node and shape_node.shape is RectangleShape2D:
			(shape_node.shape as RectangleShape2D).size = Constants.SLASH_SIZE * Constants.MONTANTE_SCALE
		var rect_visual := hit.get_node_or_null("HitboxVisual") as ColorRect
		if rect_visual:
			rect_visual.size = Constants.SLASH_SIZE * Constants.MONTANTE_SCALE
			rect_visual.position = -Constants.SLASH_SIZE * Constants.MONTANTE_SCALE * 0.5
		var cres := hit.get_node_or_null("CrescentTexture") as Node2D
		if cres:
			cres.scale = Vector2(Constants.MONTANTE_SCALE, Constants.MONTANTE_SCALE)
		# push the hitbox further out so the near edge stays flush with the
		# bigger blade
		hit.position = Vector2(facing * centre_offset.x * Constants.MONTANTE_SCALE, centre_offset.y)
		_reflect_projectiles(hit)

## Proj_Bugs v1.6 (Montante reflection): every enemy projectile whose body
## overlaps the (scaled) slash hitbox is deleted and replaced with a
## player projectile at the SAME position, same speed, opposite
## direction, same damage -- flying away from the player (back at the
## enemies). Reflected shots do not count as "player_projectile" sfx.
func _reflect_projectiles(slash_hitbox: Area2D) -> void:
	for proj in get_tree().get_nodes_in_group("enemy_projectile"):
		if not (proj is Area2D):
			continue
		var enemy_shot := proj as Area2D
		# partially inside counts: AABB overlap between the projectile's
		# shape and the slash hitbox rect
		var aabb1 := slash_hitbox.global_transform * Rect2(
			-Constants.SLASH_SIZE * Constants.MONTANTE_SCALE * 0.5,
			Constants.SLASH_SIZE * Constants.MONTANTE_SCALE)
		var aabb2 := Rect2(
			enemy_shot.global_position - Vector2(24, 12), Vector2(48, 24))
		if not aabb1.intersects(aabb2):
			continue
		var speed: float = enemy_shot.get_meta("speed", Constants.PENTAGON_PROJECTILE_SPEED)
		var damage: float = enemy_shot.get_meta("damage", 0.5)
		var origin := enemy_shot.global_position
		var away := -1 if enemy_shot.global_position.x < global_position.x else 1
		enemy_shot.queue_free()
		var reflected := preload("res://scenes/enemies/projectile.tscn").instantiate()
		get_parent().add_child(reflected)
		reflected.global_position = origin
		reflected.setup(away, Color(1.0, 0.9, 0.4))
		reflected.set_meta("player_owned", true)
		reflected.set_meta("speed", speed)
		reflected.set_meta("damage", damage)
		# reflected shots hurt enemies, not the player
		reflected.collision_mask = Constants.LAYER_ENEMY
		reflected.add_to_group("player_projectile")


func _try_laser() -> void:
	if _cd_laser > 0.0 or _blocking:
		return
	_cd_laser = Constants.LASER_COOLDOWN
	_audio_sfx(&"player_laser")
	var beam: Area2D = LASER_SCENE.instantiate()
	beam.facing_dir = facing
	# Proj_NewFeatures change: same one-constant rule -- LASER_HITBOX_OFFSET
	# keeps the beam's near edge exactly 1 unit in front of the player
	var laser_offset := Constants.LASER_HITBOX_OFFSET
	add_child(beam)
	beam.position = Vector2(facing * laser_offset.x, laser_offset.y)


## Total cooldown of the dash gauge (seconds): 2 charges of DOUBLE_DASH_CD
## when the ability is owned, one plain DASH_COOLDOWN otherwise. The HUD
## fills this over the whole gauge (2 half-bars).
func _dash_total_cooldown() -> float:
	return Constants.DOUBLE_DASH_CD * 2.0 if reward_double_dash else Constants.DASH_COOLDOWN


func _try_dash() -> void:
	if reward_double_dash:
		# Double Dash (Proj_Bugs v1.6): 2 charges. A dash is available
		# while any charge is stored (_dash_charges >= 0.5). Spending one
		# halves the gauge; each half recharges in DOUBLE_DASH_CD (1.25 s),
		# so the full 2-charge gauge refills in 2.5 s and the NEXT dash can
		# fire 0.5 s after the first ONLY when a full second charge is
		# banked; the 0.5 s floor between dashes is DOUBLEDASH_MIN_GAP.
		if _dash_charges < 0.5 or _dash_gap > 0.0:
			return
		_dash_charges -= 0.5
		_dash_gap = Constants.DOUBLEDASH_MIN_GAP
		_dash_time = Constants.DASH_DURATION
		_audio_sfx(&"player_dash")
		if reward_shadow_step:
			_invuln = maxf(_invuln, Constants.DASH_DURATION)
		return
	if _cd_dash > 0.0:
		return
	_cd_dash = Constants.DASH_COOLDOWN
	_dash_time = Constants.DASH_DURATION
	_audio_sfx(&"player_dash")
	if reward_shadow_step:
		# Shadow Step: invincible for the whole dash
		_invuln = maxf(_invuln, Constants.DASH_DURATION)


# ----------------------------------------------------------------- damage

## Proj_Additions: the player's death shatters the sprite into flying
## fragments exactly like the enemies' death (black flash, chunks, then
## the body hides until the level restarts and respawn() restores it).
func _shatter_on_death() -> void:
	if _dead_fx_done:
		return
	_dead_fx_done = true
	_audio_sfx(&"player_death")
	var parent := get_parent()
	var at := global_position
	var tw := create_tween()
	tw.tween_property(sprite, "modulate", Color.BLACK, Constants.MINION_DEATH_BLACK_TIME)
	tw.tween_callback(func() -> void:
		sprite.visible = false
		if _walk_anim:
			_walk_anim.visible = false
		if _shield:
			_shield.visible = false
		Fx.shatter_chunks(parent, at, Color(0.99, 0.83, 0.22), 46.0))

## The GameSettings autoload, resolved at runtime (tool-run safe).
func _settings() -> Node:
	return get_node_or_null("/root/GameSettings")


func take_damage(amount: float, knockback_units: float, from_dir: int, attacker: Node2D = null) -> void:
	# the menu backdrop player cannot be hurt (no enemies exist there, but
	# the void-fall guard below must not loop-kill it either)
	if menu_walk:
		return
	if _invuln > 0.0:
		return
	# Proj_Changes v1.4: an unblockable attack goes through the shield
	var unblockable := _is_unblockable(attacker)
	if _blocking and not unblockable:
		# ranged damage is ignored outright (spec: block ignores ranged);
		# still counts as a successful block for the shield feedback
		_play_block_fx(attacker)
		_block_sfx_buffered()
		return
	if _blocking:
		# blocking against an unblockable hit: the guard breaks, the hit
		# lands in full and the player is disabled for 2 s
		_on_guard_broken()
	var kb := knockback_units * Constants.UNIT
	velocity.x += from_dir * kb * 6.0
	_invuln = Constants.INVULN_TIME
	hp -= amount
	# take-damage sfx unless this hit kills (0.5 s buffer handled by the
	# player pool: one-shot sounds cannot overlap from one source)
	if hp > 0.0:
		_audio_sfx(&"player_take_damage")
	_hurt_feedback(unblockable)


## Melee attackers call this: block halves close-range damage (spec), and
## non-boss attackers bounce back off the shield. An UNBLOCKABLE attack
## (Proj_Changes v1.4) gets none of that: it goes through take_damage in
## full and breaks the guard.
func take_melee_damage(amount: float, knockback_units: float, from_dir: int, attacker: Node2D = null) -> void:
	if _invuln > 0.0:
		return
	if _blocking and not _is_unblockable(attacker):
		hp -= amount * 0.5
		_play_block_fx(attacker, true)
		_block_sfx_buffered()
		return
	take_damage(amount, knockback_units, from_dir, attacker)


## True while attacker's current attack cannot be blocked
## (MinionBase.is_attack_unblockable -- in v1.4 only boss_circle's roll).
func _is_unblockable(attacker: Node2D) -> bool:
	return attacker is MinionBase and (attacker as MinionBase).is_attack_unblockable()


## Guard break (Proj_Changes v1.4): an unblockable attack hit a blocking
## player. The shield drops and cannot be raised again, and the movement
## speed is halved, for UNBLOCKABLE_DISABLE_TIME seconds; attacks stay
## available. Blocking comes back by itself once the timer runs out (the
## block input is re-read every physics frame).
func _on_guard_broken() -> void:
	_disabled_time = Constants.UNBLOCKABLE_DISABLE_TIME
	_blocking = false
	_shield.visible = false
	_audio_sfx(&"shield_break")


## Body colour while invulnerable after a hit. A normal hit keeps the body
## at half alpha for the mercy window. A guard break first flashes it BRIGHT
## RED for UNBLOCKABLE_FLASH_TIME, then dims as usual, so the player sees
## that the shield did not stop the attack. The colour goes on both the
## idle sprite and the walk animation (whichever is visible).
func _hurt_feedback(guard_broken: bool) -> void:
	if _hurt_tween:
		_hurt_tween.kill()
	var tw := create_tween()
	_hurt_tween = tw
	if guard_broken:
		_set_body_modulate(Constants.UNBLOCKABLE_FLASH_COLOR)
		tw.tween_interval(Constants.UNBLOCKABLE_FLASH_TIME)
		_tween_body_modulate(tw, HURT_BLINK_COLOUR, 0.05)
		tw.tween_interval(Constants.INVULN_TIME - Constants.UNBLOCKABLE_FLASH_TIME - 0.05)
	else:
		_set_body_modulate(HURT_BLINK_COLOUR)
		tw.tween_interval(Constants.INVULN_TIME)
	# end of the mercy window: back to normal
	_tween_body_modulate(tw, Color.WHITE, 0.05)


func _set_body_modulate(colour: Color) -> void:
	sprite.modulate = colour
	_walk_anim.modulate = colour


## Add a step tweening the idle sprite to `colour`, with the walk
## animation tweened in parallel to it.
func _tween_body_modulate(tw: Tween, colour: Color, duration: float) -> void:
	tw.tween_property(sprite, "modulate", colour, duration)
	tw.parallel().tween_property(_walk_anim, "modulate", colour, duration)


## Shield feedback (Proj_NewFeatures / Proj_Bugs): flash white for 0.1 s,
## spring from 125% back to 100%, and bounce a non-boss attacker back on a
## 78 px arc over 0.35 s. Blocked MELEE now shows the same fx as blocked
## projectiles; a new blocked attack frees the running fx and starts a
## fresh one immediately (Proj_Bugs fix).
## Proj_Additions: charge flash (laser wind-up): the player sprite
## flashes yellow every 0.1 s twice, each flash springing 125% -> 100%
## (mirrors the shield's block-flash cadence).
func flash_charge() -> void:
	if _charge_fx_tween:
		_charge_fx_tween.kill()
	var tw := create_tween()
	_charge_fx_tween = tw
	for i in range(4):
		tw.tween_interval(0.1)
		#can ltr add shaders
		tw.tween_property(sprite, "modulate", CHARGE_FLASH_COLOUR, 0.05).from(Color.WHITE)
		tw.parallel().tween_property(sprite, "scale", Vector2(0.08, 0.08), 0.05).from(Vector2(0.03, 0.03))
		#can ltr add shaders
		tw.parallel().tween_property(sprite, "modulate", Color.WHITE, 0.05).from(CHARGE_FLASH_COLOUR)
		tw.tween_property(sprite, "scale", Vector2(0.03, 0.03), 0.05).from(Vector2(0.08, 0.08))

## shield_block sfx with the 0.5 s buffer (Proj_Additions: "every time
## when the shield blocked incoming damage (0.5 seconds of buffer time)").
var _last_block_sfx_msec := 0


func _block_sfx_buffered() -> void:
	var now := Time.get_ticks_msec()
	if now - _last_block_sfx_msec < 500:
		return
	_last_block_sfx_msec = now
	_audio_sfx(&"shield_block")


func _play_block_fx(attacker: Node2D, melee: bool = false) -> void:
	if _block_fx_tween:
		_block_fx_tween.kill()
	_shield.modulate = Color.WHITE * 1.6
	_shield.scale = Vector2(Constants.BLOCK_SPRING_FROM, Constants.BLOCK_SPRING_FROM)
	var tw := create_tween()
	_block_fx_tween = tw
	tw.tween_property(_shield, "modulate", Color.WHITE, Constants.BLOCK_FLASH_TIME)
	tw.parallel().tween_property(_shield, "scale", Vector2.ONE, Constants.BLOCK_FLASH_TIME)
	if attacker != null and attacker is MinionBase and not (attacker is BossBase):
		attacker.on_attack_blocked(self)
		if not melee:
			Fx.bounce_arc(attacker, -1 if attacker.global_position.x < global_position.x else 1)


# ------------------------------------------------------------------ walking
func _walk_visual() -> void:
	var walking := is_on_floor() and absf(velocity.x) > 1.0
	if walking:
		if not _walk_anim.is_playing():
			_walk_anim.play(&"walk")
		_walk_anim.visible = true
		sprite.visible = false
		_walk_anim.flip_h = sprite.flip_h
	else:
		if _walk_anim.is_playing():
			_walk_anim.stop()
		_walk_anim.visible = false
		sprite.visible = true


## Flick 6 pebbles per second while walking; they arc down with gravity.
func _emit_walk_pebbles(delta: float) -> void:
	if not (is_on_floor() and absf(velocity.x) > 1.0):
		_pebble_timer = 0.0
		return
	_pebble_timer -= delta
	if _pebble_timer <= 0.0:
		_pebble_timer = 1.0 / Constants.PEBBLES_PER_SECOND
		Fx.pebble(get_parent(), global_position + Vector2(0.0, 20.0), facing)
		_audio_sfx(&"walking")


func _shape_bottom() -> float:
	return _NORMAL_SHAPE.y * 0.5   # bottom of the standing box


func is_blocking() -> bool:
	return _blocking


## True while a Shadow Step dash is running (projectiles pass through).
func is_shadow_stepping() -> bool:
	return reward_shadow_step and _dash_time > 0.0


## True while a guard break has the player disabled (Proj_Changes v1.4:
## no blocking, half speed).
func is_disabled() -> bool:
	return _disabled_time > 0.0


func respawn() -> void:
	hp = Constants.PLAYER_MAX_HP
	velocity = Vector2.ZERO
	position = _spawn_point
	_invuln = 1.0
	_disabled_time = 0.0
	_recoil_time = 0.0
	# a death mid-quick-draw must not leave the gun sound running past the
	# respawn (Proj_Changes v1.7: the audio ends with the animation)
	_audio_stop_sfx(&"player_gun")
	# undo the death shatter: the body is whole again
	_dead_fx_done = false
	sprite.visible = true
	sprite.modulate = Color.WHITE
	_walk_anim.visible = true


# ------------------------------------------------------------ quick draw
const GUN_TEXTURE_COLOR := Color(0.914, 0.341, 0.0, 1.0)

var _quick_drawing := false
var _gun: Polygon2D
var _quick_draw_slow := 1.0


const QUICK_DRAW_COOLDOWN: float = 5.0   # Proj_Bugs v1.6: 5 s between quick draws
var _cd_quick_draw: float = 0.0


func _quick_draw() -> void:
	_quick_drawing = true
	_quick_draw_slow = 0.75
	_cd_quick_draw = QUICK_DRAW_COOLDOWN
	# simple light-gray gun: a long rectangle + short grip polygon
	_gun = Polygon2D.new()
	_gun.polygon = PackedVector2Array([
		Vector2(0, -4), Vector2(44, -4), Vector2(44, 4), Vector2(0, 4),
		Vector2(0, 12), Vector2(-10, 12), Vector2(-10, 0),
	])
	_gun.color = GUN_TEXTURE_COLOR
	add_child(_gun)
	_gun.position = Vector2(facing * 36.0, -16.0)
	_gun.modulate.a = 0.0
	_audio_sfx(&"player_gun")
	# spin 360 degrees in 0.25 s (clockwise facing right, anticlockwise
	# facing left), fading in
	var tw := create_tween()
	tw.tween_property(_gun, "modulate:a", 1.0, 0.25)
	tw.parallel().tween_property(_gun, "rotation", TAU * facing, 0.25)
	# three shots at 0.25/0.75/1.25 s toward the cursor
	var shots := [0.25, 0.75, 1.25]
	for delay in shots:
		tw.tween_callback(_fire_quick_shot.bind(delay - 0.25))
		tw.tween_interval(0.5)
	# reverse spin + fade out in 0.25 s, restore speed
	tw.parallel().tween_property(_gun, "rotation", 0.0, 0.25)
	tw.tween_property(_gun, "modulate:a", 0.0, 0.25)
	tw.tween_callback(func() -> void:
		_quick_drawing = false
		_quick_draw_slow = 1.0
		# Proj_Changes v1.7: the gun sound ends once the animation finished
		# playing (the one-shot sfx used to keep running past the gun's
		# fade-out)
		_audio_stop_sfx(&"player_gun")
		if _gun:
			_gun.queue_free()
			_gun = null)


func _fire_quick_shot(_previously_waited: float) -> void:
	if not _gun:
		return
	# fire a small projectile toward the cursor using the mouse position
	var to_mouse := get_global_mouse_position() - global_position
	# Proj_Bugs v1.6 (quick draw aim): rotate the whole gun model about the
	# PLAYER CENTRE so its muzzle (forward direction) points at the cursor.
	# Re-aimed per shot only; the model does not track the cursor between
	# shots. The gun sits 36 px ahead on the facing axis; rotating the
	# player-sized offset keeps the muzzle on the circle around the player.
	var aim := to_mouse.angle()
	_gun.rotation = aim - (PI / 2.0) * facing   # model's forward is +x rotated
	_gun.position = Vector2.from_angle(aim) * 36.0
	var bullet := Area2D.new()
	var rect := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(16, 6)
	rect.shape = shape
	bullet.add_child(rect)
	var draw := ColorRect.new()
	draw.color = Color(1.0, 0.9, 0.3)
	draw.size = Vector2(16, 6)
	draw.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bullet.add_child(draw)
	bullet.collision_layer = 0
	bullet.collision_mask = Constants.LAYER_ENEMY
	get_parent().add_child(bullet)
	bullet.global_position = _gun.global_position
	bullet.rotation = to_mouse.angle()
	# move it manually: store velocity as meta for _physics_process-free
	# flight via a tween
	var dir := to_mouse.normalized()
	var dist := 900.0
	_audio_sfx(&"player_projectile")
	var fly := bullet.create_tween()
	fly.tween_property(bullet, "global_position", bullet.global_position + dir * dist, 0.7)
	fly.tween_callback(bullet.queue_free)
	bullet.body_entered.connect(func(body: Node2D) -> void:
		if body.has_method("take_damage"):
			body.take_damage(attack_damage(1.0), 0.5, 1)
			bullet.queue_free())


## Runtime-safe audio shims (the --script tools run without autoloads).
func _audio_sfx(id: StringName) -> void:
	var am := get_node_or_null("/root/AudioManager")
	if am:
		am.play_sfx(id)

func _audio_stop_sfx(id: StringName) -> void:
	var am := get_node_or_null("/root/AudioManager")
	if am:
		am.stop_sfx(id)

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
