class_name BossBase
extends MinionBase
## Boss base: everything shared by boss-type enemies (Proj_Changes v1.2
## split of the old boss.gd):
##   - heavy knockback resistance (25% of the displacement a minion takes)
##   - `moveset`: a set storing the boss's moves, initialized empty;
##     subclasses add their moves (e.g. BossCircle registers "slash" and
##     "roll")
##   - health-bar support: hp_fraction() drives the HUD boss bar, and the
##     boss_defeated signal triggers the bar's linger/fade
## Subclasses implement their own stats and attack behaviours
## (BossCircle: chase / telegraph / slash + the rolling charge).

signal boss_defeated

## The boss's moveset, initialized empty; subclasses register their moves
## here (e.g. BossCircle: "slash", "roll").
## `dormant` is inherited from MinionBase: while true the boss is hidden,
## physics-suspended and blind (Proj_Changes: bosses spawn only after the
## player activates the gate).
var moveset: Array[StringName] = []

var _attack_count := 0


func _init() -> void:
	max_hp = 20.0
	detection_range_x = 16.0 * Constants.UNIT
	attack_front_lag = 0.6     # readable telegraph before each slash
	attack_rate = 1.2           # one slash attempt every 1.2 s
	attack_damage = 1.0
	move_speed = 80.0
	attack_type = Constants.AttackType.MELEE
	sprite_colour = Color(0.66, 0.87, 0.63)


func _ready() -> void:
	super()
	# 1.5x player size: scale the whole body (art is 96 px vs the player's 64)
	scale = Vector2(1.5, 1.5)
	collision_layer = Constants.LAYER_ENEMY
	# bosses collide with nothing but terrain and gates (Proj_Additions:
	# no boss-minion collision either; the mask from MinionBase stands)
	moveset.clear()   # initialized empty; the subclass fills it


## Bosses resist knockback: only 50% of a minion's displacement.
const KNOCKBACK_RESIST := 0.5


func _attack_range_units() -> float:
	return 1.5


## Subclasses count their attacks here (roll cadence etc.).
func _perform_attack() -> void:
	_attack_count += 1


## The GameSettings autoload, resolved at runtime (tool-run safe).
func _settings() -> Node:
	return get_node_or_null("/root/GameSettings")


func take_damage(amount: float, knockback_units: float, from_dir: int) -> void:
	if _dying:
		return
	hp -= amount
	# bosses are heavy: 25% knockback resistance
	var v0 := 2.0 * knockback_units * KNOCKBACK_RESIST * Constants.UNIT / Constants.KNOCKBACK_TIME
	velocity.x = from_dir * v0
	sprite.modulate = Color(1, 0.6, 0.6)
	if hp <= 0.0:
		_die()
	else:
		var tw := create_tween()
		tw.tween_property(sprite, "modulate", sprite_colour, 1)


func _die() -> void:
	if _dying:
		return
	_dying = true
	boss_defeated.emit()
	_cancel_attack()
	collision_layer = 0
	collision_mask = 0
	remove_from_group(Constants.GROUP_ENEMIES)
	# same death language as the minions: black flash, shatter, despawn
	# (chunks scatter in random directions under gravity)
	var parent := get_parent()
	var at := global_position
	var colour := sprite_colour
	var tw := create_tween()
	tw.tween_property(sprite, "modulate", Color.BLACK, Constants.MINION_DEATH_BLACK_TIME)
	tw.tween_callback(func() -> void:
		sprite.visible = false
		Fx.shatter_chunks(parent, at, colour, 70.0))
	tw.tween_interval(0.3)
	tw.tween_callback(queue_free)


## HUD support: current hp fraction of the boss bar.
func hp_fraction() -> float:
	return hp / max_hp if max_hp > 0.0 else 0.0
