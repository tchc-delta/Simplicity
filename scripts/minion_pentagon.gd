class_name MinionPentagon
extends MinionBase
## Long-range minion: after front-lag, shoots a small rectangular projectile
## (speed 1 unit/s) whose colour matches the minion's main colour. Walking
## animation from Pentagon_Spin.png while moving sideways.


const PROJECTILE_SCENE := preload("res://scenes/enemies/projectile.tscn")


func _init() -> void:
	max_hp = 1.0
	detection_range_x = 10.0 * Constants.UNIT
	attack_front_lag = 0.5
	attack_rate = 1.5
	attack_damage = 0.5
	move_speed = 48.0
	attack_type = Constants.AttackType.RANGED
	sprite_colour = Color(0.31, 0.79, 0.31)


func _ready() -> void:
	super()
	_setup_walk_anim("res://assets/sprites/spritesheets/pentagon_walk.png", 12, 12.0, 0.9)


func _attack_range_units_x() -> float:
	# attack range 1x4 unit^2: engage when the player is ~4 units away
	return 4.0


func _perform_attack() -> void:
	var proj := PROJECTILE_SCENE.instantiate()
	get_parent().add_child(proj)
	proj.global_position = global_position + Vector2(facing * 50.0, 0)
	proj.setup(facing, sprite_colour)
	_audio_sfx(&"enemy_projectile")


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
