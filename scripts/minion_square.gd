class_name MinionSquare
extends MinionBase
## Close-range minion: after front-lag, a close-ranged slash (1x1 unit^2,
## 1 HP damage). Green square sprite, Level 1 stats, walking animation
## from Square_Spin.png while moving sideways.

const LIFETIME := 0.1

var _active_slash: Area2D = null


func _init() -> void:
	max_hp = 3.0
	detection_range_x = 8.0 * Constants.UNIT
	attack_front_lag = 0.25
	attack_rate = 0.75
	attack_damage = 1.0
	move_speed = 64.0
	attack_type = Constants.AttackType.MELEE
	sprite_colour = Color(0.31, 0.79, 0.31)


func _ready() -> void:
	super()
	_setup_walk_anim("res://assets/sprites/spritesheets/square_walk.png", 12, 12.0, 0.92)
	# v1.5.1 fix: ONE connection per body for the hitbox-visual toggle.
	# The old per-slash lambda captured a rect that is freed when the
	# slash expires ("Lambda capture ... was freed"); binding the rect as
	# an argument instead left dead callables that failed argument
	# conversion on every later toggle. The handler resolves the CURRENT
	# slash visual at emit time, so nothing stale is ever captured.
	var gs := get_tree().get_root().get_node_or_null("GameSettings") if get_tree() else null
	if gs and not gs.hitbox_visibility_changed.is_connected(_on_hitbox_visibility):
		gs.hitbox_visibility_changed.connect(_on_hitbox_visibility)


func _attack_range_units_x() -> float:
	return 1.0   # 1x1 unit^2 close-range contact


func _perform_attack() -> void:
	# short lunge forward, then a 1x1 unit hitbox check in front
	velocity.x = facing * 192.0
	_audio_sfx(&"enemy_slash")
	# Proj_Additions v1.4: the enemy slash crescent (tinted sprite_colour)
	slash_crescent_fx()
	var hit_area: Area2D = _slash_area()
	get_parent().add_child(hit_area)
	hit_area.global_position = global_position + Vector2(facing * (Constants.UNIT * 0.5 + 32.0), 0)
	_active_slash = hit_area
	# auto-expire the hitbox through a signal so the coroutine cannot die
	# with a freed minion (bug 1 companion fix)
	get_tree().create_timer(LIFETIME).timeout.connect(_free_slash)
	# damage the player if inside the hitbox (contact check, not a physics
	# point query: direct-space queries inside the physics step can miss
	# bodies that are exactly in range, which made the slash whiff)
	if _player != null and is_instance_valid(_player):
		var to_player := (_player.global_position - global_position).abs()
		var reach := Vector2((Constants.UNIT * 0.5 + 32.0) + 24.0, 48.0)
		if to_player.x <= reach.x and to_player.y <= reach.y:
			if _player.has_method("take_melee_damage"):
				_player.take_melee_damage(attack_damage, 0.5, facing, self)


## Bug fix (Proj_Bugs): the slash hitbox must vanish the instant this
## minion is defeated mid-slash, not after the full LIFETIME.
func _free_slash() -> void:
	if is_instance_valid(_active_slash):
		_active_slash.queue_free()
	_active_slash = null


func _cancel_attack() -> void:
	_free_slash()


func _slash_area() -> Area2D:
	# visual-only slash telegraph matching the 1x1 unit hitbox; joins the
	# hitbox_visuals group so the Pause HUD "Hitbox" toggle hides/shows it
	# (visual only - damage is unaffected)
	var area := Area2D.new()
	var rect := ColorRect.new()
	rect.name = "HitboxVisual"
	rect.color = Color(0.4, 1.0, 0.4, 0.6)
	rect.size = Vector2(64, 64)
	rect.position = Vector2(-32, -32)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	area.add_child(rect)
	area.collision_layer = 0
	area.collision_mask = 0
	rect.add_to_group("hitbox_visuals")
	var gs := get_tree().get_root().get_node_or_null("GameSettings") if get_tree() else null
	if gs:
		rect.visible = gs.hitbox_visuals_visible
	return area


func _on_hitbox_visibility(vis: bool) -> void:
	if _active_slash != null and is_instance_valid(_active_slash):
		var rect := _active_slash.get_node_or_null("HitboxVisual")
		if rect:
			rect.visible = vis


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
