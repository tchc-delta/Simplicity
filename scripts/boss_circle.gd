class_name BossCircle
extends BossBase
## Boss 1 "Circle" (Proj_Changes v1.2: split from the old boss.gd --
## circle-specific code lives here, everything boss-generic is in
## boss_base.gd). Circle stats: HP, speed and its own moveset.
##
## Moveset: every third attack the Circle tucks into a rolling charge -
## direction locked when the telegraph starts, 4 units/s for 1.5 s,
## bouncing off arena walls, 1 HP on contact.
##
## Proj_Additions v1.2:
##   - circle_walk.png plays while the Circle moves left/right; the roll
##     plays the same animation at 3x speed
##   - a hit-range telegraph for the rolling attack, gone the moment the
##     Circle starts moving
##   - the roll's contact damage buffers NON-ENEMY entities: each takes
##     damage at most once every 0.5 s while inside the roll range
##     (enemy-type entities are unaffected by the buffer).
##
## Proj_Changes v1.4:
##   - the roll is UNBLOCKABLE: it winds up with the red telegraph
##     (_windupUnblockable) and a blocking player still takes the full
##     damage, on top of Player's 2 s "disabled" guard-break state
##   - the roll hit-range no longer pops in whole and flashes: over the
##     whole wind-up it extends from the Circle's centre to the far end of
##     the hit-range box, on one side only, like the player's laser wind-up
##   - the two slashes wind up with the normal (blockable) telegraph
##
## Proj_Additions v1.4:
##   - the slash draws the enemy slash crescent (enemy_slash_crescent.png)
##   - dash lines trail the rolling Circle once every second of the roll;
##     each set lives 1 s

const CIRCLE_HEALTH: float = 30.0
const CIRCLE_SPEED: float = 160.0
const ROLL_CONTACT_DAMAGE: float = 1.0
## Non-enemy entities take roll damage at most once per this window.
const ROLL_CONTACT_BUFFER: float = 0.5
## Roll hit-range telegraph (local px, it scales with the body like the
## rest of the Circle's art): the box is ROLL_HITRANGE_HEIGHT tall and
## extends from the Circle's centre to the roll's travel (speed x duration)
## plus ROLL_HITRANGE_BODY, the leading half of the body.
const ROLL_HITRANGE_HEIGHT: float = 192.0
const ROLL_HITRANGE_BODY: float = 32.0
## Translucent red: the unblockable-attack colour (was green in v1.3).
const ROLL_HITRANGE_COLOR := Color(1.0, 0.0, 0.0, 0.5)

var _roll_dir: int = 1
var _roll_hitrange: ColorRect
var _contact_last_hit := {}   # entity -> msec of its last roll hit
# counts down (in seconds of movement) to the next set of dash lines
var _roll_line_timer: float = 0.0


func _init() -> void:
	max_hp = CIRCLE_HEALTH
	move_speed = CIRCLE_SPEED
	sprite_colour = Color(0.66, 0.87, 0.63)


func _ready() -> void:
	super()
	# circle moveset (boss_base holds the empty set; this boss registers
	# its own moves)
	moveset = [&"slash", &"slash", &"roll"]
	_build_walk_anim()


func _build_walk_anim() -> void:
	# circle_walk.png strip: 12 frames of 64x64 via the shared helper
	_setup_walk_anim("res://assets/sprites/spritesheets/circle_walk.png", 12, 16.0, 1)


func _process(_delta: float) -> void:
	pass   # the walk visual is driven from _physics_process below


## Proj_Additions: circle_walk plays while the Circle moves left/right;
## the rolling attack runs the same animation 3x faster.
func _update_walk_anim(_walking: bool) -> void:
	if _walk_anim == null or _dying:
		return
	var moving := absf(velocity.x) > 1.0 and is_on_floor()
	var rolling := state == State.ROLL
	if moving or rolling:
		if not _walk_anim.is_playing():
			_walk_anim.play(&"walk")
		# the roll plays the walk sheet 3x faster
		_walk_anim.speed_scale = 3.0 if rolling else 1.0
		_walk_anim.visible = true
		sprite.visible = false
		_walk_anim.flip_h = sprite.flip_h
	else:
		if _walk_anim.is_playing():
			_walk_anim.stop()
			_walk_anim.speed_scale = 1.0
		_walk_anim.visible = false
		sprite.visible = true


# ---------------------------------------------------------------- wind-up
## Block type per move (Proj_Changes v1.4): every third attack is the
## roll and is UNBLOCKABLE; the slashes are BLOCKABLE.
func _next_attack_block_type() -> int:
	if (_attack_count + 1) % Constants.BOSS_ROLL_EVERY == 0:
		return AttackBlockType.ATTACK_UNBLOCKABLE
	return AttackBlockType.ATTACK_BLOCKABLE


## Roll wind-up: lock the charge direction and start the hit-range
## telegraph, which then extends over the whole wind-up.
func _on_windup_started() -> void:
	if not _attack_unblockable:
		return
	_roll_dir = facing
	_show_roll_hitrange()


## Roll wind-up: the Circle spins up on top of the red <-> white flash.
func _windup_unblockable(delta: float) -> void:
	sprite.rotation += _roll_dir * 16.0 * delta
	super(delta)


func _perform_attack() -> void:
	_attack_count += 1
	if _attack_count % Constants.BOSS_ROLL_EVERY == 0:
		_start_roll()
	else:
		_slash()


# ------------------------------------------------------------------ roll
func _start_roll() -> void:
	# direction was locked when the telegraph started (_on_windup_started)
	_audio_sfx(&"circle_roll")
	state = State.ROLL
	_state_time = 0.0
	velocity.x = 0.0
	Fx.dust_puffs(get_parent(), global_position - Vector2(_roll_dir * 24.0, 16.0), 4)
	# the first set of dash lines goes out on the first frame of movement
	_roll_line_timer = 0.0


## The rolling hit-range telegraph (Proj_Changes v1.4): a box as tall as
## the roll range, anchored at the Circle's centre. Its LENGTH grows
## linearly from 0 to the far end of the hit-range box over the whole
## wind-up, extending on the roll's side only -- the same idea as the
## player's laser wind-up (one dimension fixed, the other extends on one
## side). No flashing: a plain translucent red box, freed by _roll the
## moment the Circle starts moving.
func _show_roll_hitrange() -> void:
	_free_roll_hitrange()
	var rect := ColorRect.new()
	rect.name = "RollHitRange"
	rect.color = ROLL_HITRANGE_COLOR
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_set_roll_hitrange_extent(0.0, rect)
	add_child(rect)
	_roll_hitrange = rect
	var end := ROLL_HITRANGE_BODY + Constants.BOSS_ROLL_DURATION * Constants.BOSS_ROLL_SPEED
	var tw := rect.create_tween()
	tw.tween_method(_set_roll_hitrange_extent.bind(rect), 0.0, end, attack_front_lag)


## Sets the telegraph box's length: it starts at the Circle's centre and
## covers [0, length] in the roll direction; its height never changes.
func _set_roll_hitrange_extent(length: float, rect: ColorRect) -> void:
	rect.size = Vector2(length, ROLL_HITRANGE_HEIGHT)
	rect.position = Vector2(0.0 if _roll_dir > 0 else -length, -ROLL_HITRANGE_HEIGHT * 0.5)


func _free_roll_hitrange() -> void:
	if _roll_hitrange != null and is_instance_valid(_roll_hitrange):
		_roll_hitrange.queue_free()
	_roll_hitrange = null


func _roll(delta: float) -> void:
	# the hit-range disappears completely once the Circle starts moving
	_free_roll_hitrange()
	velocity.x = _roll_dir * Constants.BOSS_ROLL_SPEED
	if is_on_wall():
		# bounce off arena walls
		_roll_dir *= -1
		Fx.dust_puffs(get_parent(), global_position + Vector2(_roll_dir * 30.0, 0.0), 3)
	_roll_contact_damage()
	_roll_dash_lines(delta)
	if _state_time >= Constants.BOSS_ROLL_DURATION:
		# leave the state on a 1.5 s timer
		velocity.x = 0.0
		sprite.rotation = 0.0
		state = State.COOLDOWN
		_state_time = 0.0


## Proj_Additions v1.4: a set of dash lines trails the rolling Circle once
## every BOSS_DASH_LINE_INTERVAL of movement (at the start of the roll and
## at the start of its second second); each set fades out after
## BOSS_DASH_LINE_TIME. The lines are owned by the level, so they stay
## where the Circle was and read as a trail.
func _roll_dash_lines(delta: float) -> void:
	_roll_line_timer -= delta
	if _roll_line_timer > 0.0:
		return
	_roll_line_timer += Constants.BOSS_DASH_LINE_INTERVAL
	Fx.dash_lines(get_parent(), global_position, _roll_dir,
		Constants.BOSS_DASH_LINE_TIME, scale.x)


## Hook from _die: nothing of the roll outlives the boss.
func _cancel_attack() -> void:
	_free_roll_hitrange()
	sprite.rotation = 0.0


## Proj_Additions: roll contact damage BUFFERS non-enemy entities (the
## player and any future non-minion/non-boss body): each takes damage at
## most once every 0.5 s while inside the rolling range. Enemy-type
## entities ignore the buffer entirely.
func _roll_contact_damage() -> void:
	var space_state := get_tree().get_nodes_in_group(Constants.GROUP_PLAYER)
	for player in space_state:
		if not (player is Node2D):
			continue
		var entity := player as Node2D
		if global_position.distance_to(entity.global_position) > 84.0:
			continue
		var now := Time.get_ticks_msec()
		if _contact_last_hit.has(entity):
			if now - float(_contact_last_hit[entity]) < ROLL_CONTACT_BUFFER * 1000.0:
				continue
		_contact_last_hit[entity] = now
		if entity.has_method("take_melee_damage"):
			# 1 HP on contact. The roll is unblockable: the player's shield
			# does not halve it (Player.take_melee_damage checks
			# is_attack_unblockable()) and a guard break disables the player.
			entity.take_melee_damage(ROLL_CONTACT_DAMAGE, 1.0, _roll_dir, self)


# ----------------------------------------------------------------- slash
func _slash() -> void:
	velocity.x = facing * 160.0
	_audio_sfx(&"enemy_slash")
	# Proj_Additions v1.4: the enemy slash crescent, tinted sprite_colour
	slash_crescent_fx()
	# contact check (see minion_square._perform_attack: direct-space point
	# queries inside the physics step whiff on bodies in range)
	if _player != null and is_instance_valid(_player):
		var to_player := (_player.global_position - global_position).abs()
		var reach := Vector2((Constants.UNIT * 0.5 + 48.0) + 24.0, 48.0)
		if to_player.x <= reach.x and to_player.y <= reach.y:
			if _player.has_method("take_melee_damage"):
				_player.take_melee_damage(attack_damage, 1.0, facing, self)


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
