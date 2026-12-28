class_name MinionBase
extends CharacterBody2D
## Shared minion/boss AI, a small finite-state machine:
##   PATROL -> CHASE (player inside detection range) -> WINDUP (attack
##   front-lag) -> ATTACK -> COOLDOWN (attack rate) -> CHASE ...
## plus ROLL (boss_circle's rolling charge; harmless no-op for minions).
## Uses the common minion physics from the specification (jump/left/right/
## attack, gravity). Subclasses implement _perform_attack().
##
## Feedback (Proj_NewFeatures): walk animation while moving sideways,
## full-height jump when a chasing minion hits a wall, knockback that
## displaces 60 px in 220 ms with 6 dust puffs and 8 bouncing shards, and
## a death animation (black flash, then shatter into 9 flying chunks).
##
## Proj_Changes v1.4: every attack has a block type. A BLOCKABLE attack
## winds up with the usual colour<->white pulse (_windupNormal); an
## UNBLOCKABLE one winds up bright red<->white (_windupUnblockable) and
## goes through the player's shield (see Player.take_damage). Only
## boss_circle's roll is unblockable; everything else is BLOCKABLE.
##
## Proj_Additions v1.4: slash_crescent_fx() draws the enemy slash
## crescent (enemy_slash_crescent.png) for any enemy with the slash skill.

enum State { PATROL, CHASE, WINDUP, COOLDOWN, ROLL, IDLE, SHELL_SLAM }
enum AttackBlockType { ATTACK_BLOCKABLE, ATTACK_UNBLOCKABLE }

## Wind-up telegraph colour of an unblockable attack (pulsed with white).
const UNBLOCKABLE_FLASH_COLOR := Color(1.0, 0.0, 0.0)

@export var max_hp: float = 2.0
@export var detection_range_x: float = 512.0   # 8 units
@export var detection_range_y: float = 128.0   # 2 units
var dormant := false   # hidden bosses: no detection until the gate activates
@export var attack_front_lag: float = 0.25
@export var attack_rate: float = 0.75
@export var move_speed: float = 64.0         # 1 unit/s
@export var attack_damage: float = 1.0
@export var sprite_colour: Color = Color(0.31, 0.79, 0.31)
@export var attack_type: int = Constants.AttackType.MELEE
## Block type of this enemy's attacks. Subclasses whose moveset mixes
## blockable and unblockable attacks override _next_attack_block_type().
@export var attack_block_type: int = AttackBlockType.ATTACK_BLOCKABLE

var hp: float
var state: int = State.PATROL
var facing: int = 1
var _state_time: float = 0.0
var _patrol_dir: int = 1
var _dying: bool = false

## Public read for game.gd's "boss defeated clears the level" sweep.
func is_dying() -> bool:
	return _dying
# block type of the attack in progress, latched when its wind-up starts
var _attack_unblockable: bool = false
# knockback: linear decay so the body travels exactly
# MINION_KNOCKBACK_PX in MINION_KNOCKBACK_TIME
var _knock_time: float = 0.0
var _knock_decay_rate: float = 0.0
# while bounced by the player's block, the FSM is suspended so the tween
# controls the body exclusively
var _bounce_hold: float = 0.0

var _walk_anim: AnimatedSprite2D

@onready var sprite: Sprite2D = $Sprite2D
@onready var _player: Node2D


func _ready() -> void:
	add_to_group(Constants.GROUP_ENEMIES)
	collision_layer = Constants.LAYER_ENEMY
	collision_mask = Constants.LAYER_WORLD | Constants.LAYER_GATE
	# Proj_Additions: minions never collide with each other or with bosses
	# (mask keeps only terrain + gates; LAYER_ENEMY is deliberately absent)
	hp = max_hp
	_player = get_tree().get_first_node_in_group(Constants.GROUP_PLAYER)
	_apply_visual()


## Hook for subclasses: colour the sprite, size it, etc.
func _apply_visual() -> void:
	sprite.modulate = sprite_colour


## Optional walking animation: builds an AnimatedSprite2D from a strip of
## 64x64 frames. Called by subclasses in _ready (after super()).
func _setup_walk_anim(sheet_path: String, frame_count: int, fps: float, draw_scale: float) -> void:
	var frames := SpriteFrames.new()
	frames.add_animation(&"walk")
	frames.set_animation_speed(&"walk", fps)
	frames.set_animation_loop(&"walk", true)
	var tex: Texture2D = load(sheet_path)
	for i in frame_count:
		var atlas := AtlasTexture.new()
		atlas.atlas = tex
		atlas.region = Rect2(i * 64.0, 0.0, 64.0, 64.0)
		frames.add_frame(&"walk", atlas)
	_walk_anim = AnimatedSprite2D.new()
	_walk_anim.sprite_frames = frames
	_walk_anim.scale = Vector2(draw_scale, draw_scale)
	_walk_anim.self_modulate = sprite_colour
	_walk_anim.visible = false
	add_child(_walk_anim)


func _physics_process(delta: float) -> void:
	if _dying:
		return
	_tick_status(delta)
	_state_time += delta
	if not is_on_floor():
		velocity += Vector2.DOWN * Constants.GRAVITY * delta

	if _bounce_hold > 0.0 and _knock_time <= 0.0:
		# held by the block FX arc: the tween owns the body exclusively
		_bounce_hold = maxf(0.0, _bounce_hold - delta)
		velocity = Vector2.ZERO
		move_and_slide()
		return

	if _knock_time > 0.0:
		# mid-knockback: no state movement, velocity decays linearly to 0
		# (a blocked-melee knockback sets _bounce_hold AND _knock_time
		# together: the hold only suspends the FSM, the knock moves the body)
		_bounce_hold = maxf(0.0, _bounce_hold - delta)
		_knock_time = maxf(0.0, _knock_time - delta)
		velocity.x = move_toward(velocity.x, 0.0, _knock_decay_rate * delta)
		move_and_slide()
		_update_walk_anim(false)
		return

	match state:
		State.PATROL:
			_patrol(delta)
		State.CHASE:
			_chase(delta)
		State.WINDUP:
			# the block type picked at wind-up start selects the telegraph
			if _attack_unblockable:
				_windup_unblockable(delta)
			else:
				_windup_normal(delta)
		State.COOLDOWN:
			_cooldown(delta)
		State.ROLL:
			_roll(delta)
		State.IDLE:
			_idle(delta)
		State.SHELL_SLAM:
			# boss_hexagon's Shell Slam (v1.7): a jump + landing shockwave.
			# Minions never slam, so the default falls back like _roll does.
			_shell_slam(delta)
	move_and_slide()

	var walking: bool = state == State.PATROL or state == State.CHASE
	_update_walk_anim(walking)


# ----------------------------------------------------------------- states
@warning_ignore("unused_parameter")
func _idle(delta: float) -> void:
	# Proj_Bugs fix: the player is directly above/below (dx == 0) but out of
	# vertical reach -> stand perfectly still (no animation) instead of
	# flickering between PATROL and CHASE every frame.
	velocity.x = 0.0
	facing = 1 if _player.global_position.x >= global_position.x else -1
	if _inside_attack_window():
		_enter_windup()
	elif not _idle_holds():
		state = State.CHASE if _chaseable() else State.PATROL
		_state_time = 0.0


## IDLE holds while the player is horizontally inside the attack range but
## vertically out of reach (spec: dy > _attack_range_units_y() + 0.5 units).
func _idle_holds() -> bool:
	var dx := _player.global_position.x - global_position.x
	var dy := absf(_player.global_position.y - global_position.y)
	return absf(dx) <= _attack_range_units_x() * Constants.UNIT \
		and dy > (_attack_range_units_y() + 0.5) * Constants.UNIT


## True when the player is inside both the horizontal and vertical attack
## window: attack.
func _inside_attack_window() -> bool:
	var dx := absf(_player.global_position.x - global_position.x)
	var dy := absf(_player.global_position.y - global_position.y)
	return dx <= _attack_range_units_x() * Constants.UNIT \
		and dy <= _attack_range_units_y() * Constants.UNIT


## True when the minion should resume chasing (player out of the idle
## window horizontally, still detected, and not inside attack range).
func _chaseable() -> bool:
	var dx := absf(_player.global_position.x - global_position.x)
	return _player_in_range() and dx > _attack_range_units_x() * Constants.UNIT


@warning_ignore("unused_parameter")
func _patrol(delta: float) -> void:
	var dx := _player.global_position.x - global_position.x
	velocity.x = _patrol_dir * move_speed * 0.5
	sprite.flip_h = _patrol_dir < 0
	if is_on_wall():
		_patrol_dir *= -1
	if _player_in_range():
		if _idle_holds():
			# player directly above/below, out of vertical reach: stand
			# still instead of flickering CHASE<->PATROL (Proj_Bugs fix)
			state = State.IDLE
			velocity.x = 0.0
			_state_time = 0.0
		elif _attack_range_units_x() < absf(round(dx)):
			state = State.CHASE


@warning_ignore("unused_parameter")
func _chase(delta: float) -> void:
	var dx := _player.global_position.x - global_position.x
	if not _player_in_range():
		state = State.PATROL
		return
	if _idle_holds():
		# player directly above/below, out of vertical reach: stop and
		# stand still instead of flickering CHASE<->PATROL (Proj_Bugs fix)
		state = State.IDLE
		velocity.x = 0.0
		_state_time = 0.0
		return
	if _attack_range_units_x() >= absf(round(dx)):
		state = State.PATROL
		return
	facing = 1 if dx > 0 else -1
	sprite.flip_h = facing < 0
	velocity.x = facing * move_speed
	# Minion jump: blocked by a wall while chasing -> jump with the same
	# upward velocity as the player (Proj_NewFeatures)
	if is_on_wall() and is_on_floor():
		velocity.y = Constants.JUMP_VELOCITY
	if _inside_attack_window():
		_enter_windup()


## Start the wind-up of the next attack: stands still, latches the
## attack's block type (so the matching telegraph plays and the player
## later knows whether the hit can be blocked) and tells the subclass.
func _enter_windup() -> void:
	state = State.WINDUP
	_state_time = 0.0
	velocity.x = 0.0
	_attack_unblockable = _next_attack_block_type() == AttackBlockType.ATTACK_UNBLOCKABLE
	if _attack_unblockable:
		# Proj_Additions: the warning sfx plays at the START of every
		# unblockable enemy move
		_audio_sfx(&"enemy_unblockable_warning")
	_on_windup_started()


## Block type of the attack that is about to be wound up. Default: the
## body's attack_block_type (BLOCKABLE). Override for mixed movesets --
## boss_circle returns UNBLOCKABLE for its roll, BLOCKABLE for its slash.
func _next_attack_block_type() -> int:
	return attack_block_type


## True while the current attack cannot be blocked (unblockable wind-up,
## strike, and for a roll the whole charge). Read by Player.take_damage.
func is_attack_unblockable() -> bool:
	return _attack_unblockable


## Hook: the wind-up just started (_attack_unblockable is already set).
## Used by boss_circle to lock the roll direction and telegraph its reach.
func _on_windup_started() -> void:
	pass


## Wind-up of a BLOCKABLE attack: stands still, pulses the body between
## its own colour and white for attack_front_lag, then attacks.
@warning_ignore("unused_parameter")
func _windup_normal(delta: float) -> void:
	velocity.x = 0.0
	# telegraph: pulse white while charging the attack
	sprite.modulate = sprite_colour.lerp(Color.WHITE, 0.5 + 0.5 * sin(_state_time * 25.0))
	if _state_time >= attack_front_lag:
		_finish_windup()


## Wind-up of an UNBLOCKABLE attack (Proj_Changes v1.4): same timing as
## _windupNormal, but the telegraph pulses BRIGHT RED <-> white instead of
## the body colour <-> white, so the red flash reads as "guard break".
## Subclasses add their own motion on top (boss_circle spins).
@warning_ignore("unused_parameter")
func _windup_unblockable(delta: float) -> void:
	velocity.x = 0.0
	sprite.modulate = UNBLOCKABLE_FLASH_COLOR.lerp(Color.WHITE, 0.5 + 0.5 * sin(_state_time * 25.0))
	if _state_time >= attack_front_lag:
		_finish_windup()


## End of a wind-up (either block type): restore the body colour and
## perform the attack. An attack that switches to a state of its own
## (the roll) keeps it; anything else goes to COOLDOWN.
func _finish_windup() -> void:
	sprite.modulate = sprite_colour
	_perform_attack()
	if state == State.WINDUP:
		state = State.COOLDOWN
		_state_time = 0.0


@warning_ignore("unused_parameter")
func _cooldown(delta: float) -> void:
	velocity.x = 0.0
	if _state_time >= attack_rate:
		state = State.CHASE if _player_in_range() else State.PATROL
		_state_time = 0.0


## Rolling charge (boss_circle "Roll"). Default: minions never roll, so
## fall straight back to COOLDOWN. Boss overrides this.
@warning_ignore("unused_parameter")
func _roll(delta: float) -> void:
	state = State.COOLDOWN
	_state_time = 0.0


## Shell Slam (boss_hexagon, v1.7): the jump-and-shockwave state. Default:
## minions never slam, so fall straight back to COOLDOWN. Boss overrides.
@warning_ignore("unused_parameter")
func _shell_slam(delta: float) -> void:
	state = State.COOLDOWN
	_state_time = 0.0


# ----------------------------------------------------------------- combat
func _player_in_range() -> bool:
	if dormant:
		return false
	return _player != null and absf(_player.global_position.x - global_position.x) <= detection_range_x and absf(_player.global_position.y - global_position.y) <= detection_range_y

func _attack_range_units_x() -> float:
	return 1.0   # square: 1x1 unit^2 contact range; pentagon overrides

func _attack_range_units_y() -> float:
	return 1.0   # square: 1x1 unit^2 contact range

## Subclass hook: melee lunge or ranged shot happens here.
func _perform_attack() -> void:
	pass


## Enemy slash crescent (Proj_Additions v1.4): the 3-frame strip
## enemy_slash_crescent.png (near-white art) plays just in front of the
## body, mirrored to the facing like the body sprites and tinted with this
## enemy's sprite_colour through self_modulate. Any enemy with the slash
## skill calls it from _perform_attack(); it fades with the slash trail.
func slash_crescent_fx() -> void:
	var anim := Fx.make_crescent(Fx.ENEMY_SLASH_CRESCENT_SHEET, facing)
	anim.self_modulate = sprite_colour
	# the arc is drawn 5..28 px right of its cell centre: centre the cell
	# (body half-width - 4 px) ahead so the arc hugs the leading edge
	anim.position = Vector2(facing * (_body_half_width() - 4.0), 0.0)
	add_child(anim)
	anim.play(&"swing")
	Fx.fade_out(anim, Constants.SLASH_TRAIL_TIME + 0.05)


func slash_crescent_circle_fx() -> void:
	var anim := Fx.make_crescent(Fx.ENEMY_SLASH_CRESCENT_SHEET, facing)
	anim.self_modulate = sprite_colour
	anim.scale = Vector2(9, 6)
	# the arc is drawn 5..28 px right of its cell centre: centre the cell
	# (body half-width - 4 px) ahead so the arc hugs the leading edge
	anim.position = Vector2(facing * (_body_half_width() - 4.0), 0.0)
	add_child(anim)
	anim.play(&"swing")
	Fx.fade_out(anim, Constants.SLASH_TRAIL_TIME + 0.05)


## Half the width of the body's collision box, in local px (24 for a
## player-sized box when the shape is not a rectangle).
func _body_half_width() -> float:
	var shape_node := get_node_or_null("CollisionShape2D") as CollisionShape2D
	if shape_node != null and shape_node.shape is RectangleShape2D:
		return (shape_node.shape as RectangleShape2D).size.x * 0.5
	return 24.0


# ----------------------------------------------------------------- damage
@warning_ignore("unused_parameter")

## The GameSettings autoload, resolved at runtime (tool-run safe).
func _settings() -> Node:
	return get_node_or_null("/root/GameSettings")


## enemy_take_damage / enemy_death sfx buffers: one sound per 0.5 s window
## per victim (Proj_Additions: "0.5s buffer for every enemy").
var _last_hurt_sfx_msec := 0


func take_damage(amount: float, knockback_units: float, from_dir: int) -> void:
	if _dying:
		return
	hp -= amount
	if hp > 0.0:
		var now := Time.get_ticks_msec()
		if now - _last_hurt_sfx_msec >= 500:
			_last_hurt_sfx_msec = now
			_audio_sfx(&"enemy_take_damage")
	# Bug fix (Proj_Bugs): knock the enemy back 60 px over 220 ms purely
	# horizontally (no upwards displacement) in the direction the player
	# faces, i.e. away from the player. v0 = 2*d/t integrates to d with a
	# linear velocity decay at rate v0/t.
	var v0 := 2.0 * Constants.MINION_KNOCKBACK_PX / Constants.MINION_KNOCKBACK_TIME
	_knock_time = Constants.MINION_KNOCKBACK_TIME
	_knock_decay_rate = v0 / Constants.MINION_KNOCKBACK_TIME
	velocity.x = from_dir * v0
	velocity.y = 0.0
	# feedback: 6 dust puffs behind the minion, 8 shards flying 60-130 px
	# bouncing twice before fading
	var parent := get_parent()
	Fx.dust_puffs(parent, global_position - Vector2(from_dir * 18.0, 0.0),
		Constants.MINION_KNOCKBACK_DUST_PUFFS)
	Fx.shards(parent, global_position, sprite_colour, from_dir)
	sprite.modulate = Color(1, 0.6, 0.6)
	if hp <= 0.0:
		_die()
	else:
		var tw := create_tween()
		tw.tween_property(sprite, "modulate", sprite_colour, 0.2)


func _die() -> void:
	if _dying:
		return
	_dying = true
	_audio_sfx(&"enemy_death")
	_cancel_attack()
	# stop interacting with the world: no more player hits, no terrain
	collision_layer = 0
	collision_mask = 0
	remove_from_group(Constants.GROUP_ENEMIES)
	# death animation (Proj_NewFeatures): black for 80 ms, then shatter
	# into 9 flying chunks, then despawn
	var parent := get_parent()
	var at := global_position
	var colour := sprite_colour
	var tw := create_tween()
	tw.tween_property(sprite, "modulate", Color.BLACK, Constants.MINION_DEATH_BLACK_TIME)
	tw.tween_callback(func() -> void:
		sprite.visible = false
		if _walk_anim:
			_walk_anim.visible = false
		Fx.shatter_chunks(parent, at, colour, 46.0))
	tw.tween_interval(0.3)
	tw.tween_callback(queue_free)


## Hook: subclasses with live attack areas free them here so nothing
## outlives the minion (bug 1 in Proj_Bugs).
func _cancel_attack() -> void:
	pass


## Called by the player's block FX: suspends the FSM for the bounce arc.
func hold_for_bounce(duration: float) -> void:
	_bounce_hold = duration


## Proj_Bugs fix: a melee attack blocked by the player's shield knocks the
## attacker back 30 px in 165 ms (no inching forward), with 4 dust puffs
## behind it and 6 shards flying 60-130 px bouncing twice before fading.
func on_attack_blocked(by_player: Node2D) -> void:
	var away := 1 if global_position.x >= by_player.global_position.x else -1
	_bounce_hold = Constants.BLOCKED_KNOCKBACK_TIME
	var v0 := 2.0 * Constants.BLOCKED_KNOCKBACK_PX / Constants.BLOCKED_KNOCKBACK_TIME
	_knock_time = Constants.BLOCKED_KNOCKBACK_TIME
	_knock_decay_rate = v0 / Constants.BLOCKED_KNOCKBACK_TIME
	velocity.x = away * v0
	velocity.y = 0.0
	var parent := get_parent()
	Fx.dust_puffs(parent, global_position - Vector2(away * 14.0, 0.0),
		Constants.BLOCKED_DUST_PUFFS)
	Fx.shards(parent, global_position, sprite_colour, away)


func _update_walk_anim(walking: bool) -> void:
	var dx := _player.global_position.x - global_position.x
	if _walk_anim == null:
		return
	if _dying:
		walking = false
	if walking and absf(velocity.x) > 1.0 and (dx != 0):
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


# ------------------------------------------------------- status effects
## Holy Beam burn: 1 extra damage per second for `duration` seconds; the
## sprite flashes a bright-orange outline on every tick.
var _burn_left := 0.0
var _burn_tick := 0.0
var _blind_left := 0.0
var _blind_icon: Sprite2D


func apply_burn(duration: float) -> void:
	_burn_left = maxf(_burn_left, duration)
	_burn_tick = 0.0


func apply_blindness(duration: float) -> void:
	_blind_left = maxf(_blind_left, duration)
	if _blind_icon == null:
		var tex := load("res://assets/sprites/blindness.jpg")
		_blind_icon = Sprite2D.new()
		_blind_icon.texture = tex
		_blind_icon.scale = Vector2(0.08, 0.08)
		_blind_icon.position = Vector2(0, -46)
		add_child(_blind_icon)
	if _player:
		state = State.PATROL


func _tick_status(delta: float) -> void:
	if _burn_left > 0.0 and not _dying:
		_burn_left -= delta
		_burn_tick -= delta
		if _burn_tick <= 0.0:
			_burn_tick = 1.0
			hp -= 1.0
			var tw := create_tween()
			tw.tween_property(sprite, "modulate", Color(1.0, 0.55, 0.1), 0.06)
			tw.tween_property(sprite, "modulate", Color.WHITE, 0.1)
			if hp <= 0.0:
				take_damage(0.1, 0.0, 1)
	if _blind_left > 0.0:
		_blind_left -= delta
		if _blind_icon:
			_blind_icon.visible = _blind_left > 0.0
		# blind: no detection, random patrol direction only
		if _blind_icon and not _blind_icon.visible:
			_blind_icon = null
	else:
		if _blind_icon:
			_blind_icon.queue_free()
			_blind_icon = null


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
