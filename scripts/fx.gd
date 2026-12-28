class_name Fx
extends Node
## One-shot visual effects shared by player and minions (Proj_NewFeatures):
## dust puffs, flying shards, death shatter chunks, the 110-degree crescent
## slash trail, the cream slash mark, dash speed lines, walking pebbles and
## the block-attacker bounce. Everything is pure drawing (Line2D / Polygon2D /
## draw-poll nodes) so no extra scenes are needed.
##
## All helpers are static: pass the parent that should own the effect
## (usually the attacker's parent so the effect survives the attacker's
## own death) and they self-destruct after their lifetime.
##
## v1.4: the ballistic helpers (death chunks, shards, pebbles) keep their
## state in Fx.Flight and step in REAL time (GDScript lambdas copy the
## locals they capture, so the old per-callback accumulators never
## moved); death chunks scatter in random directions at 256 px/s under
## gravity for exactly 1 s; the slash crescents come from the 64x64-cell
## strips player_slash_crescent.png / enemy_slash_crescent.png
## (make_crescent builds one for either sheet); dash_lines takes a
## lifetime.

const GRAVITY: float = Constants.GRAVITY

# ---------------------------------------------------------------- crescents
## Slash crescent spritesheets (Proj_Changes / Proj_Additions v1.4):
## horizontal strips of 64x64 cells, the first CRESCENT_FRAMES of which
## hold the 3 frames of a swing. The arc is drawn on the RIGHT of each
## cell and opens toward the attacker, so an unflipped frame suits a
## right-facing body and flip_h mirrors it onto a left-facing one.
const CRESCENT_CELL := 64
const CRESCENT_FRAMES := 3
const CRESCENT_FPS: float = 18.0
const PLAYER_SLASH_CRESCENT_SHEET := preload("res://assets/sprites/spritesheets/player_slash_crescent.png")
const ENEMY_SLASH_CRESCENT_SHEET := preload("res://assets/sprites/spritesheets/enemy_slash_crescent.png")
## The player's crescent cell is centred this far in front of the body
## centre (the Fx trail and the slash scene's own copy both use it, so the
## two coincide).
const SLASH_CRESCENT_FRONT_OFFSET: float = 20.0

# ------------------------------------------------------------ speed lines
## Speed lines fade out over this long at the END of their lifetime (the
## player's dash lines live exactly this long, so they fade from the start).
const DASH_LINE_FADE: float = 0.22

# ------------------------------------------------------------------ dust
static func dust_puffs(parent: Node, at: Vector2, count: int, colour: Color = Color(0.85, 0.8, 0.7, 0.8)) -> void:
	for i in count:
		var puff := _puff_node(colour)
		parent.add_child(puff)
		puff.global_position = at
		var t := randf() * 0.08
		var drift := Vector2(randf_range(-14.0, 14.0), randf_range(-6.0, 2.0))
		var grow := 0.6 + 0.6 * randf()
		var tw := puff.create_tween()
		tw.tween_interval(t)
		tw.parallel().tween_property(puff, "scale", Vector2.ONE * (1.0 + grow), 0.35)
		tw.parallel().tween_property(puff, "modulate:a", 0.0, 0.35)
		tw.tween_property(puff, "global_position", at + drift, 0.35)
		tw.tween_callback(puff.queue_free)


static func _puff_node(colour: Color) -> Node2D:
	var n := Node2D.new()
	n.set_script(null)
	var poly := Polygon2D.new()
	var r := 5.0
	poly.polygon = PackedVector2Array([
		Vector2(-r, 0), Vector2(0, -r * 0.8), Vector2(r, 0), Vector2(0, r * 0.8),
	])
	poly.color = colour
	n.add_child(poly)
	return n


# ---------------------------------------------------------------- shards
## 8 shards flying 60-130 px, bouncing twice before fading (knockback feedback).
static func shards(parent: Node, at: Vector2, colour: Color, dir_sign: int) -> void:
	for i in Constants.MINION_KNOCKBACK_SHARDS:
		var shard := Line2D.new()
		shard.width = 3.0
		shard.default_color = colour
		var ang := randf_range(0.0, TAU)
		var dist := randf_range(Constants.MINION_KNOCKBACK_SHARD_MIN_PX,
				Constants.MINION_KNOCKBACK_SHARD_MAX_PX)
		var vel := Vector2.RIGHT.rotated(ang) * dist / 0.4
		if dir_sign != 0:
			vel.x = absf(vel.x) * dir_sign * 0.6 + vel.x * 0.4
		parent.add_child(shard)
		shard.global_position = at
		shard.add_point(Vector2.ZERO)
		shard.add_point(Vector2(6, -6).rotated(ang))
		_fly_and_bounce(shard, vel, Constants.MINION_KNOCKBACK_SHARD_BOUNCES, 0.5)


## Mutable flight state of a one-shot node. GDScript lambdas COPY the
## locals they capture (a captured Vector2 resets on every call), so the
## position and velocity live in this shared object instead.
class Flight:
	var vel: Vector2
	var pos: Vector2
	var bounces_left: int
	var floor_y: float
	var last_t := 0.0
	var resting := false


	## p_floor false disables the floor (free fall, no bounce).
	func _init(p_vel: Vector2, p_pos: Vector2, p_bounces: int, p_floor: bool = true) -> void:
		vel = p_vel
		pos = p_pos
		bounces_left = p_bounces
		floor_y = p_pos.y + randf_range(18.0, 26.0) if p_floor else INF


	## Advance the ballistic flight by dt seconds.
	func step(dt: float) -> void:
		if resting:
			return
		vel.y += Constants.GRAVITY * dt
		pos += vel * dt
		if pos.y > floor_y:
			pos.y = floor_y
			if bounces_left > 0:
				vel.y = -absf(vel.y) * 0.45
				vel.x *= 0.7
				bounces_left -= 1
			else:
				resting = true
				vel = Vector2.ZERO


## Ballistic flight of a one-shot node, stepped in REAL time: each
## tween_method callback advances by the time really elapsed since the
## previous one, so the trajectory is frame-rate independent (a chunk
## launched at 256 px/s covers 256 px in its 1 s of flight at any frame
## rate). Below floor_y the node bounces (vy flipped and damped, vx
## damped) while bounces remain; once they are used up it rests there.
static func _fly_and_bounce(node: Node2D, vel: Vector2, bounces: int, lifetime: float, floor: bool = true) -> void:
	var flight := Flight.new(vel, node.global_position, bounces, floor)
	var tw := node.create_tween()
	tw.tween_method(
		func(t: float) -> void:
			var dt := (t - flight.last_t) * lifetime
			flight.last_t = t
			flight.step(dt)
			node.global_position = flight.pos
			node.rotation += flight.vel.x * dt * 0.02,
		0.0, 1.0, lifetime)
	tw.tween_callback(node.queue_free)


# ---------------------------------------------------------------- shatter
## Minion death: shatter into 9 flying chunks (after the black flash).
static func shatter_chunks(parent: Node, at: Vector2, colour: Color, sprite_size: float) -> void:
	for i in Constants.MINION_DEATH_CHUNKS:
		var chunk := Polygon2D.new()
		var s := sprite_size * randf_range(0.18, 0.3)
		chunk.polygon = PackedVector2Array([
			Vector2(-s, -s), Vector2(s, -s * 0.6), Vector2(s * 0.7, s), Vector2(-s * 0.5, s * 0.8),
		])
		# Proj_NewFeatures change: chunks keep the sprite colour inside and
		# gain an outline in a LIGHTER tone of that same colour
		chunk.color = colour
		var outline_colour := (colour + Color.WHITE) * 0.5
		var outline := Line2D.new()
		outline.default_color = outline_colour
		outline.width = 3.0
		var pts := chunk.polygon.duplicate()
		pts.append(chunk.polygon[0])   # close the loop
		outline.points = pts
		chunk.add_child(outline)
		parent.add_child(chunk)
		# Proj_Changes v1.4: every chunk scatters in a RANDOM direction (full
		# 360-degree spread) at exactly MINION_DEATH_CHUNK_SPEED px/s and
		# flies under gravity for MINION_DEATH_CHUNK_TIME, then vanishes.
		# The launch velocity is stored on the node (meta "velocity").
		var ang := randf_range(0.0, TAU)
		var vel := Vector2.RIGHT.rotated(ang) * Constants.MINION_DEATH_CHUNK_SPEED
		chunk.set_meta(&"velocity", vel)
		chunk.global_position = at + Vector2(randf_range(-10.0, 10.0), randf_range(-10.0, 10.0))
		_fly_and_bounce(chunk, vel, Constants.MINION_DEATH_CHUNK_BOUNCES, Constants.MINION_DEATH_CHUNK_TIME)


# ---------------------------------------------------------------- crescent
## SpriteFrames for one of the crescent strips: the animation "swing"
## holds the first CRESCENT_FRAMES 64x64 cells of the row, non-looping.
static func crescent_frames(sheet: Texture2D) -> SpriteFrames:
	var frames := SpriteFrames.new()
	frames.add_animation(&"swing")
	frames.set_animation_speed(&"swing", CRESCENT_FPS)
	frames.set_animation_loop(&"swing", false)
	for i in CRESCENT_FRAMES:
		var atlas := AtlasTexture.new()
		atlas.atlas = sheet
		atlas.region = Rect2(i * CRESCENT_CELL, 0.0, CRESCENT_CELL, CRESCENT_CELL)
		frames.add_frame(&"swing", atlas)
	return frames


## An AnimatedSprite2D (named "SlashCrescent") that plays one swing of a
## crescent strip at native 64x64 scale, centred on its own origin. The
## art is drawn for a RIGHT-facing body (arc on the right of the cell,
## open side toward the attacker); a left-facing user is mirrored with
## flip_h, exactly like the body sprites. Not added to the tree and not
## played: the caller positions, tints and starts it.
const Crescent_SCALE := Vector2(2, 3)   # drawn bigger than the native strip
const Crescent_OFFSET := Vector2(0, -16)

## Crescent scale/offset live here so tests and callers agree on the look
## (v1.4.1: the swing is drawn at 2x3 with a slight upward offset).


static func make_crescent(sheet: Texture2D, facing: int) -> AnimatedSprite2D:
	var anim := AnimatedSprite2D.new()
	anim.name = "SlashCrescent"
	anim.sprite_frames = crescent_frames(sheet)
	anim.flip_h = facing <= 0
	anim.scale = Crescent_SCALE
	anim.offset = Crescent_OFFSET
	return anim


## Fade a one-shot effect out over `time` seconds, then free it.
static func fade_out(node: CanvasItem, time: float) -> void:
	var tw := node.create_tween()
	tw.tween_property(node, "modulate:a", 0.0, time)
	tw.tween_callback(node.queue_free)


## Player slash crescent trail (Proj_Changes v1.4: the 3-frame strip
## player_slash_crescent.png). It is placed at `at` -- the caller puts that
## SLASH_CRESCENT_FRONT_OFFSET px in front of the body -- and mirrored
## when the player faces left. Fades out with the slash trail time.
static func slash_crescent(parent: Node, at: Vector2, facing: int, colour: Color = Color(1.0, 1.0, 1.0)) -> void:
	var anim := make_crescent(PLAYER_SLASH_CRESCENT_SHEET, facing)
	anim.modulate = colour
	parent.add_child(anim)
	anim.global_position = at
	anim.play(&"swing")
	fade_out(anim, Constants.SLASH_TRAIL_TIME + 0.05)


## Cream slash mark drawn ON the enemy: 210 px long, thins out in 200 ms.
static func slash_mark(parent: Node, on_enemy: Node2D, colour: Color = Color(1.0, 0.97, 0.85)) -> void:
	var line := Line2D.new()
	line.width = 9.0
	line.default_color = colour
	line.add_point(Vector2(-Constants.SLASH_MARK_PX * 0.5, -14))
	line.add_point(Vector2(Constants.SLASH_MARK_PX * 0.5, 14))
	on_enemy.add_child(line)
	line.rotation = randf_range(-0.2, 0.2)
	var tw := line.create_tween()
	tw.tween_method(
		func(w: float) -> void: line.width = w,
		9.0, 0.5, Constants.SLASH_MARK_TIME)
	tw.parallel().tween_property(line, "modulate:a", 0.0, Constants.SLASH_MARK_TIME)
	tw.tween_callback(line.queue_free)


# ------------------------------------------------------------ speed lines
## Speed lines trailing behind a moving body (the player's dash, the
## Circle's roll). `lifetime` is how long the set stays on screen: it is
## held, then fades over DASH_LINE_FADE at the end (a lifetime of
## DASH_LINE_FADE or less is a pure fade). `size` scales the spread and
## the length of the lines to the body (1.0 = the 48 px player).
static func dash_lines(parent: Node, at: Vector2, facing: int, lifetime: float = DASH_LINE_FADE, size: float = 1.0) -> void:
	for i in Constants.DASH_SPEED_LINES:
		var line := Line2D.new()
		line.name = "DashLine"
		# siblings with one name get auto-renamed, so the set is tagged
		line.add_to_group(Constants.GROUP_DASH_LINES)
		line.width = 2.0 * size
		line.default_color = Color(1, 1, 1, 0.55)
		var y := (-24.0 + 8.0 * i) * size
		var len := randf_range(24.0, 96.0) * size
		line.add_point(Vector2(0, y))
		line.add_point(Vector2(-facing * len, y))
		parent.add_child(line)
		line.global_position = at
		var tw := line.create_tween()
		if lifetime > DASH_LINE_FADE:
			tw.tween_interval(lifetime - DASH_LINE_FADE)
		tw.tween_property(line, "modulate:a", 0.0, DASH_LINE_FADE)
		tw.tween_callback(line.queue_free)


# ---------------------------------------------------------------- pebbles
## One walking pebble: flicked up, arcs down with gravity.
static func pebble(parent: Node, at: Vector2, facing: int) -> void:
	var rect := Polygon2D.new()
	var s := 3.0
	rect.polygon = PackedVector2Array([
		Vector2(-s, s), Vector2(-s, -s * 0.4), Vector2(s * 0.8, -s), Vector2(s, s * 0.6),
	])
	rect.color = Color(0.55, 0.45, 0.35)
	parent.add_child(rect)
	rect.global_position = at
	var v := Vector2(-facing * randf_range(30.0, 70.0), -randf_range(60.0, 120.0))
	# free arc (no floor): flicked up, falls back under gravity for 0.8 s
	_fly_and_bounce(rect, v, 0, 0.8, false)


## Attacker bounce on a successful block: 78 px arc over 0.35 s.
static func bounce_arc(target: Node2D, from_dir: int) -> void:
	var start := target.global_position
	var tw := target.create_tween()
	tw.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	var dx := from_dir * Constants.BLOCK_BOUNCE_PX
	tw.tween_method(
		func(t: float) -> void:
			var h := sin(PI * t) * 36.0
			target.global_position = start + Vector2(dx * t, -h),
		0.0, 1.0, Constants.BLOCK_BOUNCE_TIME)
