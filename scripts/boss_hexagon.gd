class_name BossHexagon
extends BossBase
## Boss 3 "HEXAGON" (v1.7): the armored bruiser of level 3, turquoise like
## his minions. Core loop from BossBase (chase / telegraph / attack /
## cooldown) plus the signature moves from boss_moveset_suggestions.txt:
##
##   "Shell Slam" - the Hexagon flashes (0.4 s freeze telegraph, tinted
##   blue) and jumps with the player's own jump constant, drifting toward
##   the player (horizontal reach clamped to 3.5 units). On landing it
##   emits a ground shockwave: a 6x1 unit^2 hitbox centred on the landing
##   point that hugs the floor, deals 1.5 HP and 1 unit of knockback.
##   Counterplay: jump over the wave (it stays 1 unit tall) or block it
##   (blockable, so the shield halves it).
##
##   "Hex Wall" - at 1/3 HP the Hexagon gains 3 orbiting shield nodes
##   (small turquoise hexagons). Each absorbs 2 HP of damage and despawns;
##   while any shield lives the Hexagon takes NO damage (hits that would
##   land on it are absorbed by the nearest shield) and its melee rate
##   DOUBLES. Slash reaches only one shield at a time, so the laser (E,
##   5 units long) is the intended way to strip the wall.
##
## The boss keeps a melee slash (blockable) so it is not helpless between
## slams: attacks alternate SLAM -> SLASH -> SLAM -> SLASH.

const HEXAGON_HEALTH: float = 60.0
const HEXAGON_SPEED: float = 96.0
const HEXAGON_ATTACK_RATE: float = 1.4
## Telegraph durations: the slam freezes 0.4 s before the jump (per the
## suggestion), the plain slash keeps the readable 0.5 s.
const SLAM_WINDUP: float = 0.4
const SLASH_WINDUP: float = 0.5
## Slam damage + knockback (1.5 HP and 1 unit per the suggestion).
const SLAM_DAMAGE: float = 1.5
const SLAM_KNOCKBACK: float = 1.0
## Horizontal reach of the jump arc, clamped so the Hexagon always lands
## near where it took off (it never crosses the whole arena in one hop).
const SLAM_REACH_PX: float = 3.5 * Constants.UNIT
## Ground shockwave: 6 units wide, 1 unit tall, hugging the floor.
const SHOCKWAVE_SIZE := Vector2(6.0 * Constants.UNIT, Constants.UNIT)
const SHOCKWAVE_LIFETIME: float = 0.3
## Telegraph tint of the slam (blue = slam, per the suggestion's colour
## language; the slash keeps the standard body-colour pulse).
const SLAM_TINT := Color(0.45, 0.85, 1.0)
## Hex Wall: 3 shields at 1/3 HP, each absorbing 2 HP, orbiting at 2.2
## rad/s; while any shield lives the melee rate doubles.
const HEX_WALL_COUNT: int = 3
const HEX_WALL_HP: float = 2.0
const HEX_WALL_ORBIT: float = 120.0   # local px (the 1.5x body scales it)
const HEX_WALL_SPEED: float = 2.2     # rad/s
const SHIELD_TINT := Color(0.55, 0.95, 0.9)

## Body colour: turquoise, shared with level 3's minions
## (LevelBase.MINION_TINT_TURQUOISE).
const HEXAGON_COLOUR := Color(0.1, 0.85, 0.78)

var _next_move: StringName = &"slam"
var _slam_dir: int = 1
var _slam_vx: float = 0.0
var _shields: Array[HexShield] = []
var _shield_angle: float = 0.0
var _hex_wall_up := false
var _shockwave: Area2D


func _init() -> void:
	max_hp = HEXAGON_HEALTH
	move_speed = HEXAGON_SPEED
	attack_rate = HEXAGON_ATTACK_RATE
	sprite_colour = HEXAGON_COLOUR


func _ready() -> void:
	super()
	moveset = [&"slam", &"slash"]


# ------------------------------------------------------------------ wind-up
## The move selector: the upcoming attack is decided when the wind-up
## starts (the same place the block type is latched), so its telegraph can
## adapt: 0.4 s freeze + blue pulse for the slam, 0.5 s + colour pulse for
## the slash. Both attacks are BLOCKABLE (the default).
func _on_windup_started() -> void:
	_next_move = moveset[_attack_count % moveset.size()]
	attack_front_lag = SLAM_WINDUP if _next_move == &"slam" else SLASH_WINDUP
	if _next_move == &"slam":
		facing = 1 if _player.global_position.x >= global_position.x else -1
		sprite.flip_h = facing < 0


## Slam telegraph: the body pulses between white and the slam blue (the
## suggestion: "tint it per move so players learn the colour language").
func _windup_normal(delta: float) -> void:
	if _next_move != &"slam":
		super(delta)
		return
	velocity.x = 0.0
	sprite.modulate = SLAM_TINT.lerp(Color.WHITE, 0.5 + 0.5 * sin(_state_time * 25.0))
	if _state_time >= attack_front_lag:
		_finish_windup()


func _perform_attack() -> void:
	_attack_count += 1
	if _next_move == &"slam":
		_start_slam()
	else:
		_slash()


# -------------------------------------------------------------- shell slam
## The jump: same vertical velocity as the player's jump (Constants
## .JUMP_VELOCITY), horizontal drift toward where the player stood at the
## end of the telegraph, clamped to SLAM_REACH_PX so the arc always lands
## near the boss. The landing shockwave spawns in _shell_slam.
func _start_slam() -> void:
	state = State.SHELL_SLAM
	_state_time = 0.0
	_slam_dir = facing
	var airtime := 2.0 * absf(Constants.JUMP_VELOCITY) / Constants.GRAVITY
	var dx := 0.0
	if _player != null and is_instance_valid(_player):
		dx = clampf(_player.global_position.x - global_position.x,
				-SLAM_REACH_PX, SLAM_REACH_PX)
	_slam_vx = dx / airtime
	velocity.y = Constants.JUMP_VELOCITY
	velocity.x = _slam_vx
	_audio_sfx(&"jumping")
	Fx.dust_puffs(get_parent(), global_position + Vector2(0.0, 40.0), 5)


## Mid-flight: hold the arc's horizontal speed (gravity comes from
## MinionBase). The 0.15 s guard keeps the take-off frame from counting as
## a landing.
func _shell_slam(delta: float) -> void:
	velocity.x = _slam_vx
	if _state_time > 0.15 and is_on_floor():
		_land_slam()


func _land_slam() -> void:
	velocity.x = 0.0
	_spawn_shockwave()
	Fx.dust_puffs(get_parent(), global_position + Vector2(0.0, 44.0), 8)
	_audio_sfx(&"circle_roll")
	state = State.COOLDOWN
	_state_time = 0.0


## The landing shockwave: a 6x1 unit^2 area centred on the landing point,
## its bottom flush with the boss's feet so it hugs the floor (a jumped
## player clears it). One hit per player: the damage lands once and the
## mercy window swallows the rest of the wave.
func _spawn_shockwave() -> void:
	_free_shockwave()
	var area := Area2D.new()
	area.name = "ShellShockwave"
	area.collision_layer = 0
	area.collision_mask = Constants.LAYER_PLAYER
	var cs := CollisionShape2D.new()
	cs.name = "CollisionShape2D"
	var shape := RectangleShape2D.new()
	shape.size = SHOCKWAVE_SIZE
	cs.shape = shape
	area.add_child(cs)
	var vis := ColorRect.new()
	vis.name = "HitboxVisual"
	vis.color = Color(HEXAGON_COLOUR.r, HEXAGON_COLOUR.g, HEXAGON_COLOUR.b, 0.55)
	vis.size = SHOCKWAVE_SIZE
	vis.position = -SHOCKWAVE_SIZE * 0.5
	vis.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vis.add_to_group("hitbox_visuals")
	var gs := get_tree().get_root().get_node_or_null("GameSettings") if get_tree() else null
	if gs:
		vis.visible = gs.hitbox_visuals_visible
	area.add_child(vis)
	area.body_entered.connect(_on_shockwave_hit)
	var feet_y := global_position.y + 48.0   # bottom of the 1.5x 64px box
	get_parent().add_child(area)
	area.global_position = Vector2(global_position.x, feet_y - SHOCKWAVE_SIZE.y * 0.5)
	_shockwave = area
	get_tree().create_timer(SHOCKWAVE_LIFETIME).timeout.connect(_free_shockwave)


func _on_shockwave_hit(body: Node2D) -> void:
	if not (body is Player):
		return
	var away := 1 if body.global_position.x >= global_position.x else -1
	if body.has_method("take_melee_damage"):
		body.take_melee_damage(SLAM_DAMAGE, SLAM_KNOCKBACK, away, self)


func _free_shockwave() -> void:
	if _shockwave != null and is_instance_valid(_shockwave):
		_shockwave.queue_free()
	_shockwave = null


# ------------------------------------------------------------------- slash
func _slash() -> void:
	velocity.x = facing * 160.0
	slash_crescent_fx()
	_audio_sfx(&"enemy_slash")
	if _player != null and is_instance_valid(_player):
		var to_player := (_player.global_position - global_position).abs()
		var reach := Vector2((Constants.UNIT * 0.5 + 48.0) + 24.0, 48.0)
		if to_player.x <= reach.x and to_player.y <= reach.y:
			if _player.has_method("take_melee_damage"):
				_player.take_melee_damage(attack_damage, 1.0, facing, self)


# ---------------------------------------------------------------- hex wall
## Damage routing: while the Hex Wall is up every hit on the Hexagon is
## absorbed by the nearest shield (each absorbs 2 HP then despawns); once
## the wall is down the boss takes damage normally and flips the wall up
## for good the moment its HP crosses the 1/3 mark.
func take_damage(amount: float, knockback_units: float, from_dir: int) -> void:
	if _dying:
		return
	var shield := _nearest_shield()
	if shield != null:
		shield.take_damage(amount, knockback_units, from_dir)
		return
	super(amount, knockback_units, from_dir)
	if hp > 0.0:
		_maybe_hex_wall()
		_update_melee_rate()


func _maybe_hex_wall() -> void:
	if _hex_wall_up or hp > max_hp / 3.0:
		return
	_hex_wall_up = true
	for i in HEX_WALL_COUNT:
		var shield := HexShield.new()
		add_child(shield)
		shield.position = Vector2.from_angle(TAU * float(i) / float(HEX_WALL_COUNT)) * HEX_WALL_ORBIT
		_shields.append(shield)
	# one flash so the phase change reads on screen
	var tw := create_tween()
	tw.tween_property(sprite, "modulate", SHIELD_TINT, 0.1)
	tw.tween_property(sprite, "modulate", sprite_colour, 0.3)
	_update_melee_rate()


## While any shield lives the melee rate doubles (the suggestion's
## "while any shield lives the Hexagon's melee rate doubles").
func _update_melee_rate() -> void:
	attack_rate = HEXAGON_ATTACK_RATE * (0.5 if _nearest_shield() != null else 1.0)


func _nearest_shield() -> HexShield:
	# prune freed shields first (they pop themselves out of the tree);
	# filter() returns an untyped Array, so the typed copy is built by hand
	var kept: Array[HexShield] = []
	for s in _shields:
		if is_instance_valid(s) and s.is_inside_tree():
			kept.append(s)
	_shields = kept
	var best: HexShield = null
	var best_d := INF
	for s in _shields:
		var d := global_position.distance_squared_to(s.global_position)
		if d < best_d:
			best_d = d
			best = s
	return best


func _physics_process(delta: float) -> void:
	super(delta)
	# the shield orbit: only spins while the fight runs (the boss's physics
	# is suspended while dormant)
	if _shields.is_empty():
		return
	var kept: Array[HexShield] = []
	for s in _shields:
		if is_instance_valid(s) and s.is_inside_tree():
			kept.append(s)
	_shields = kept
	if _hex_wall_up:
		# a shield may have just popped (its absorb path returns before the
		# rate update): refresh the melee rate every frame while the wall
		# mechanic is live
		_update_melee_rate()
	if _shields.is_empty():
		return
	_shield_angle += HEX_WALL_SPEED * delta
	for i in _shields.size():
		_shields[i].position = Vector2.from_angle(
			_shield_angle + TAU * float(i) / float(_shields.size())) * HEX_WALL_ORBIT


## Hook from _die: nothing of the slam outlives the boss (the shields are
## children, they go with the body).
func _cancel_attack() -> void:
	_free_shockwave()


## One orbiting shield node: a small turquoise hexagon that absorbs 2 HP
## of damage and pops. A CharacterBody2D so the player's attacks (slash,
## laser, quick-draw bullets -- all mask LAYER_ENEMY, all call
## take_damage) reach it through body detection.
class HexShield extends CharacterBody2D:
	var hp := BossHexagon.HEX_WALL_HP
	var _sprite: Sprite2D

	func _init() -> void:
		collision_layer = Constants.LAYER_ENEMY
		collision_mask = 0

	func _ready() -> void:
		add_to_group("hex_shields")
		var cs := CollisionShape2D.new()
		var shape := CircleShape2D.new()
		shape.radius = 26.0
		cs.shape = shape
		add_child(cs)
		_sprite = Sprite2D.new()
		_sprite.texture = load("res://assets/sprites/boss_hexagon.png")
		_sprite.scale = Vector2(0.24, 0.24)
		_sprite.modulate = BossHexagon.SHIELD_TINT
		add_child(_sprite)

	func take_damage(amount: float, knockback_units: float, from_dir: int) -> void:
		hp -= amount
		if _sprite != null:
			var tw := create_tween()
			tw.tween_property(_sprite, "modulate", Color.WHITE, 0.05)
			tw.tween_property(_sprite, "modulate", BossHexagon.SHIELD_TINT, 0.15)
		Fx.shards(get_parent().get_parent(), global_position, BossHexagon.SHIELD_TINT, from_dir)
		if hp <= 0.0:
			_pop()

	func _pop() -> void:
		# shatter like everything else in the tower, then despawn
		var owner_boss := get_parent()
		var at := global_position
		Fx.shatter_chunks(owner_boss.get_parent(), at, BossHexagon.SHIELD_TINT, 30.0)
		queue_free()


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
