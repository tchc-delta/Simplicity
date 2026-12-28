class_name BossStar
extends BossBase
## Boss 2 "STAR" (Proj_Changes v1.6): the ranged duellist of level 2.
## Core loop from BossBase (chase / telegraph / attack / cooldown) plus
## the signature move from boss_moveset_suggestions.txt:
##
##   "Star Volley" - after the usual melee telegraph the Star fires FIVE
##   projectiles in a fan (angles -60/-30/0/30/60 degrees from the
##   facing direction), one per star point, coloured to the Star's main
##   colour, pentagon-projectile speed (1 unit/s per the suggestion;
##   delivered at PENTAGON_PROJECTILE_SPEED).
##
##   Phase 2 at half HP ("Burning Star"): the volley becomes TWO quick
##   fans 0.4 s apart and the melee front-lag drops 0.6 -> 0.4 s. The
##   flip happens in take_damage (hp <= max_hp * 0.5 -> _phase2).
##
## Counterplay: blocking (S) ignores ranged damage outright, so the phase
## 2 pressure teaches block timing; dashing closes distance during the
## reload.
##
## The Star keeps a melee slash (blockable) so it is not helpless at
## point-blank range: attacks alternate VOLLEY -> SLASH -> VOLLEY (the
## square's lunge, one contact hit).

const STAR_HEALTH: float = 50.0
const STAR_SPEED: float = 112.0
## Star Volley fan angles, degrees from the facing direction (five points
## of a 5-point star).
const VOLLEY_ANGLES := [-60.0, -30.0, 0.0, 30.0, 60.0]
## Phase 2 ("Burning Star"): two fans this far apart, melee front-lag
## drops from 0.6 to this.
const PHASE2_FRONT_LAG: float = 0.4
const PHASE2_SECOND_FAN_DELAY: float = 0.4
## Damage of one volley projectile (matches the pentagon's 0.5).
const VOLLEY_PROJECTILE_DAMAGE: float = 1

const PROJECTILE_SCENE := preload("res://scenes/enemies/projectile.tscn")

var _phase2 := false
var _second_fan_pending := false


func _init() -> void:
	max_hp = STAR_HEALTH
	move_speed = STAR_SPEED
	sprite_colour = Color(0.91, 0.005, 0.958, 1.0)   # purple star


func _ready() -> void:
	super()
	moveset = [&"volley", &"slash", &"volley", &"slash"]


## Phase 2 flip (Burning Star): at half HP the volley doubles and the
## telegraph shortens.
func take_damage(amount: float, knockback_units: float, from_dir: int) -> void:
	super(amount, knockback_units, from_dir)
	if not _phase2 and hp > 0.0 and hp <= max_hp * 0.5:
		_phase2 = true
		attack_front_lag = PHASE2_FRONT_LAG
		# one flash so the phase change reads on screen
		var tw := create_tween()
		tw.tween_property(sprite, "modulate", Color(1.0, 0.4, 0.1), 0.1)
		tw.tween_property(sprite, "modulate", sprite_colour, 0.3)


func _perform_attack() -> void:
	_attack_count += 1
	if _attack_count % 2 == 0:
		_slash()
	else:
		_star_volley()


# ------------------------------------------------------------------ volley
## Star Volley: five projectiles fanned from the facing direction, one per
## star point. Phase 2 adds a second fan 0.4 s later. The projectiles use
## the pentagon projectile scene with a DIRECTION vector (projectile.gd's
## setup takes flight_dir; the fan needs true 2D directions, so the volley
## passes the direction through the projectile's velocity meta -- see
## projectile.gd setup_direction).
func _star_volley() -> void:
	_fire_fan()
	if _phase2 and not _second_fan_pending:
		_second_fan_pending = true
		get_tree().create_timer(PHASE2_SECOND_FAN_DELAY).timeout.connect(func() -> void:
			_second_fan_pending = false
			if not _dying and state != State.WINDUP:
				_fire_fan())


func _fire_fan() -> void:
	for angle in VOLLEY_ANGLES:
		var dir := Vector2(facing, 0).rotated(deg_to_rad(angle))
		var proj := PROJECTILE_SCENE.instantiate()
		get_parent().add_child(proj)
		proj.global_position = global_position + dir * 56.0
		proj.setup(facing, sprite_colour)
		proj.setup_direction(dir)
	_audio_sfx(&"enemy_projectile")


# ------------------------------------------------------------------ slash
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
