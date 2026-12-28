extends CanvasLayer
## Game HUD. The whole box is authored in scenes/hud.tscn and is editable
## in the 2D Workspace (Proj_NewFeatures "HUDs update"):
##   UIBox/VBox/HPRow/HPLabel + Heart0..4  -> player hearts (player_hearts.png)
##   UIBox/VBox/SlashRow|LaserRow|DashRow  -> "NAME" label + BarBG + BarFG fill
## This script only fills in data: heart frames, bar fills, messages and
## the boss HP bar (code-drawn; it only appears mid-fight).

const HEARTS_TEX := preload("res://assets/sprites/player_hearts.png")
const HEART_FRAME_W := 17.0   # 3 sub-images at x = 1..15, 19..33, 37..51
const BOSS_BAR_W := 300.0

@onready var hp_hearts: Array = [
	$UIBox/VBox/HPRow/Heart0, $UIBox/VBox/HPRow/Heart1,
	$UIBox/VBox/HPRow/Heart2, $UIBox/VBox/HPRow/Heart3,
	$UIBox/VBox/HPRow/Heart4,
]
@onready var _cd_bars := {
	&"slash": $UIBox/VBox/SlashRow/BarBG,
	&"laser": $UIBox/VBox/LaserRow/BarBG,
	&"dash": $UIBox/VBox/DashRow/BarBG,
	&"quick_draw": $UIBox/VBox/QuickDrawRow/BarBG,
}
@onready var _quick_draw_row: Control = $UIBox/VBox/QuickDrawRow

## Double Dash (Proj_Bugs v1.6): the single dash bar becomes TWO
## half-length bars joined horizontally with a 10 px margin; the left bar's
## top-left corner sits where the original bar's did. Each half shows one
## charge: the LEFT half is the second charge, the RIGHT half the first
## (they drain right-to-left as dashes are spent and refill the same way).
const DOUBLE_DASH_MARGIN: float = 10.0
var _dash_halves: Array[ColorRect] = []   # [second charge, first charge]


## Ability cooldown rows appear only once the ability is owned
## (Proj_Additions v1.6: a new keybind also gets a new CD bar).
func _update_ability_rows(player: Node) -> void:
	_quick_draw_row.visible = bool(player.get("reward_quick_draw"))


## Split the authored single dash bar into the two half-length double-dash
## bars. Called when the ability is chosen; idempotent.
func _update_double_dash_bars(player: Node) -> void:
	var want_split := bool(player.get("reward_double_dash"))
	if want_split and _dash_halves.is_empty():
		var bg: ColorRect = _cd_bars[&"dash"]
		var half_w: float = bg.size.x * 0.5 - DOUBLE_DASH_MARGIN * 0.5
		# repurpose the authored bar as the LEFT half and clone it for the
		# right one, keeping the original bar's top-left corner
		bg.custom_minimum_size = Vector2(half_w, 10)
		var right_bg := ColorRect.new()
		right_bg.name = "DashBar2BG"
		right_bg.color = bg.color
		right_bg.custom_minimum_size = Vector2(half_w, 10)
		var right_fg := ColorRect.new()
		right_fg.name = "BarFG"
		right_fg.color = bg.get_node("BarFG").color
		right_bg.add_child(right_fg)
		var row: HBoxContainer = bg.get_parent()
		row.add_child(right_bg)
		row.add_theme_constant_override("separation", 0)
		bg.custom_minimum_size = Vector2(half_w + DOUBLE_DASH_MARGIN, 10)
		_dash_halves = [bg, right_bg]
	elif not want_split and not _dash_halves.is_empty():
		# ability reset (restart): merge back to the single authored bar
		var bg2: ColorRect = _cd_bars[&"dash"]
		bg2.custom_minimum_size = Vector2(90, 10)
		var right: ColorRect = bg2.get_parent().get_node_or_null("DashBar2BG")
		if right:
			right.queue_free()
		_dash_halves.clear()

var _message: Label
var _boss_panel: PanelContainer
var _boss_bar: ColorRect
var _boss_chip: ColorRect
var _chip_shown_frac := 1.0
var _boss_fade_tween: Tween


func _ready() -> void:
	layer = 10
	_build_message_and_boss_bar()
	# Double Dash bar: watch the player's reward flag; the bars rebuild the
	# moment the ability is chosen (also covers the transfer choice)
	var p0 := get_tree().get_first_node_in_group(Constants.GROUP_PLAYER) as Node
	if p0 and p0.has_signal("reward_changed"):
		p0.reward_changed.connect(func(which: StringName) -> void:
			_update_double_dash_bars(p0)
			_update_ability_rows(p0))
		_update_double_dash_bars(p0)
		_update_ability_rows(p0)
	var player := get_tree().get_first_node_in_group(Constants.GROUP_PLAYER) as Node
	if player:
		player.hp_changed.connect(_on_hp_changed)
		player.cooldown_changed.connect(_on_cooldown_changed)
		_on_hp_changed(player.hp)


func _heart_frame(fraction: float) -> AtlasTexture:
	# leftmost heart = full (1 HP), middle = half (0.5 HP), rightmost = empty
	var idx := 0
	if is_equal_approx(fraction, 0.5):
		idx = 1
	elif fraction <= 0.0:
		idx = 2
	var atlas := AtlasTexture.new()
	atlas.atlas = HEARTS_TEX
	atlas.region = Rect2(1.0 + idx * HEART_FRAME_W, 0.0, 15.0, 18.0)
	return atlas


## Message label + boss bar are transient overlays (not part of the
## editable box); they are created once here.
func _build_message_and_boss_bar() -> void:
	# centred message label (level intro / boss defeated / game over)
	_message = Label.new()
	_message.name = "MessageLabel"
	_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message.add_theme_font_size_override("font_size", 28)
	_message.add_theme_color_override("font_color", Color.WHITE)
	_message.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_message.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_message.visible = false
	add_child(_message)

	# boss HP bar, hidden until a boss fight starts
	_boss_panel = PanelContainer.new()
	var bsb := StyleBoxFlat.new()
	bsb.bg_color = Color(0.1, 0.1, 0.12, 0.7)
	bsb.set_corner_radius_all(4)
	bsb.content_margin_left = 6
	bsb.content_margin_right = 6
	bsb.content_margin_top = 4
	bsb.content_margin_bottom = 4
	_boss_panel.add_theme_stylebox_override("panel", bsb)
	_boss_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_boss_panel.position = Vector2(-160, 60)
	_boss_panel.size = Vector2(320, 26)
	var boss_label := Label.new()
	boss_label.name = "BossNameLabel"
	boss_label.text = "BOSS"
	boss_label.add_theme_font_size_override("font_size", 12)
	boss_label.add_theme_color_override("font_color", Color(0.9, 0.3, 0.3))
	_boss_panel.add_child(boss_label)
	# pale chip behind the red fill: lingers, then drains
	_boss_chip = ColorRect.new()
	_boss_chip.color = Color(1.0, 0.75, 0.7, 0.85)
	_boss_chip.size = Vector2(1, 6)
	_boss_panel.add_child(_boss_chip)
	_boss_bar = ColorRect.new()
	_boss_bar.color = Color(0.85, 0.2, 0.2)
	_boss_bar.size = Vector2(1, 6)
	_boss_panel.add_child(_boss_bar)
	_boss_panel.visible = false
	add_child(_boss_panel)


const HEART_FLASH_COLOR := Color(0.86, 0.08, 0.24)   # crimson
const FLASH_COUNT := 1
const FLASH_INTERVAL := 0.1   # every 0.1 s, twice (matches the shield flash)

var _last_hp := 0.0


func _on_hp_changed(hp: float) -> void:
	_ensure_heart_slots(hp)
	# hearts tick down in 0.5 steps; a full heart represents 1 HP, the
	# half-heart frame represents the 0.5 HP state, the empty frame 0 HP
	for i in range(hp_hearts.size()):
		var heart_hp := hp - float(i)   # HP owned by this heart slot
		if heart_hp >= 1.0:
			hp_hearts[i].texture = _heart_frame(1.0)
		elif heart_hp >= 0.5:
			hp_hearts[i].texture = _heart_frame(0.5)
		else:
			hp_hearts[i].texture = _heart_frame(0.0)
	# Proj_Changes: every heart flashes crimson when HP is lost, each
	# flash springing 125% -> 100% (like the shield's block flash)
	if hp < _last_hp:
		for heart in hp_hearts:
			_flash_heart(heart as TextureRect)
	_last_hp = hp


## Proj_Additions: the hearts row grows with the player's level (+1
## heart per level past 1): clones heart slots as long as the current HP
## needs more than the authored five.
func _ensure_heart_slots(hp: float) -> void:
	var row: HBoxContainer = hp_hearts[0].get_parent()
	while hp_hearts.size() < ceili(hp) and hp_hearts.size() < 12:
		var heart := TextureRect.new()
		heart.name = "Heart%d" % hp_hearts.size()
		heart.texture = _heart_frame(1.0)
		heart.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		row.add_child(heart)
		hp_hearts.append(heart)
	_sync_heart_row()


func _sync_heart_row() -> void:
	for i in range(hp_hearts.size()):
		pass


## One heart's crimson flash: 2 pulses 0.1 s apart, each springing the
## scale 125% -> 100%.
func _flash_heart(heart: TextureRect) -> void:
	var tw := create_tween()
	for i in range(FLASH_COUNT):
		tw.tween_interval(FLASH_INTERVAL)
		tw.tween_property(heart, "modulate", HEART_FLASH_COLOR, 0.02)
		tw.tween_property(heart, "scale", Vector2(1.25, 1.25), 0.05)
		tw.parallel().tween_property(heart, "modulate", Color.WHITE, 0.08)
		tw.tween_property(heart, "scale", Vector2.ONE, 0.05)


const CD_FLASH_COLOR := Color(1.0, 0.595, 0.0, 1.0)   # light yellow

var _cd_done: Dictionary = {}   # which -> true while its bar is full


func _on_cooldown_changed(which: StringName, remaining: float, total: float) -> void:
	# the fill is the BarFG child of the authored BarBG node
	if not _cd_bars.has(which):
		return
	var bg: ColorRect = _cd_bars[which]
	var fg: ColorRect = bg.get_node("BarFG")
	var frac := 1.0 - remaining / total if total > 0.0 else 1.0
	if which == &"dash" and not _dash_halves.is_empty():
		# Double Dash gauge: two half bars. The TOTAL gauge spans both; the
		# right half shows the first charge, the left half the second --
		# spending a dash empties the right bar first, the gauge refills
		# left half last. frac covers the whole 2-charge pool.
		for i in range(_dash_halves.size()):
			var half: ColorRect = _dash_halves[i]
			var half_fg: ColorRect = half.get_node("BarFG")
			# left half (i=0) fills over the second charge's fraction only
			var half_frac := clampf(frac * 2.0 - float(i), 0.0, 1.0)
			half_fg.size = Vector2(maxf(1.0, (half.size.x - DOUBLE_DASH_MARGIN) * half_frac), half.size.y)
			half_fg.visible = half_frac > 0.001
			# completion flash on the half that just filled
			var done_half := half_frac >= 1.0
			if done_half and not _cd_done.get(&"dash_half%d" % i, false):
				_flash_cd_bar(half)
			_cd_done[&"dash_half%d" % i] = done_half
		_cd_done[&"dash"] = frac >= 1.0
		return
	# fill inside the authored background: bg is laid out by the row's
	# HBoxContainer to its minimum size (90x10), so bg.size is real
	fg.size = Vector2(maxf(1.0, bg.size.x * frac), bg.size.y)
	fg.visible = frac > 0.001
	# Proj_Changes: the moment a charge completes (bar just filled) the
	# whole bar flashes light-yellow and springs 125% -> 100%. Works for
	# every current and future cooldown row that registers itself in
	# _cd_bars (hud.tscn rows + future-added rows)
	var done := remaining <= 0.0
	if done and not _cd_done.get(which, false):
		_flash_cd_bar(bg)
	_cd_done[which] = done


## One cooldown bar's light-yellow completion flash: 2 pulses 0.1 s
## apart, each springing the scale 125% -> 100%.
func _flash_cd_bar(bg: ColorRect) -> void:
	var tw := create_tween()
	for i in range(FLASH_COUNT):
		tw.tween_interval(FLASH_INTERVAL)
		tw.tween_property(bg, "modulate", CD_FLASH_COLOR, 0.02)
		tw.tween_property(bg, "scale", Vector2(1.25, 1), 0.05)
		tw.parallel().tween_property(bg, "modulate", Color.WHITE, 0.08)
		tw.tween_property(bg, "scale", Vector2.ONE, 0.05)


func show_message(text: String, duration: float = 2.0) -> void:
	_message.text = text
	_message.visible = true
	if duration > 0.0:
		await get_tree().create_timer(duration).timeout
		_message.visible = false


## Boss bar: the red fill drops at once; the pale chip lingers then
## drains to the new fraction. `boss_name` (Proj_Changes v1.6) replaces
## the generic "BOSS" word with the current boss's display name; one
## array drives every future boss.
const BOSS_NAMES := ["CIRCLE", "STAR", "HEXAGON"]
var _boss_name_index := 0


## The boss bar header for the boss of `level` (1-based level number).
func set_boss_level(level_number: int) -> void:
	_boss_name_index = clampi(level_number - 1, 0, BOSS_NAMES.size() - 1)
	var label: Label = _boss_panel.get_node_or_null("BossNameLabel")
	if label:
		label.text = BOSS_NAMES[_boss_name_index]


func show_boss_bar(fraction: float) -> void:
	if not _boss_panel.visible:
		_boss_panel.modulate.a = 1.0
		_boss_panel.set_meta("linger_started", false)
		if _boss_fade_tween:
			_boss_fade_tween.kill()
	_boss_panel.visible = true
	var frac := clampf(fraction, 0.0, 1.0)
	_boss_bar.size = Vector2(maxf(1.0, BOSS_BAR_W * frac), 6)
	if frac < _chip_shown_frac:
		# took damage: chip holds the old value, lingers, then drains to
		# the new one
		_boss_chip.size = Vector2(maxf(1.0, BOSS_BAR_W * _chip_shown_frac), 6)
		_boss_chip.visible = true
		var tw := create_tween()
		tw.tween_interval(Constants.BOSS_BAR_CHIP_LINGER)
		tw.tween_method(
			func(f: float) -> void: _boss_chip.size = Vector2(maxf(1.0, BOSS_BAR_W * f), 6),
			_chip_shown_frac, frac, Constants.BOSS_BAR_CHIP_DRAIN)
	else:
		_boss_chip.size = Vector2(maxf(1.0, BOSS_BAR_W * frac), 6)
		_boss_chip.visible = true
	_chip_shown_frac = frac


## Addition (Proj_Additions): the boss health bar lingers for 1 second
## (or until a new level starts), then fades DOWNWARDS for 0.5 seconds
## while its visibility/alpha shrinks from 100% to 0%. `hide_boss_bar`
## starts the linger; `cancel_boss_bar` forces the fade at once when a
## new level loads.
func hide_boss_bar() -> void:
	if not _boss_panel.visible:
		_chip_shown_frac = 1.0
		return
	if _boss_panel.get_meta("linger_started", false):
		return
	_boss_panel.set_meta("linger_started", true)
	var tw := create_tween()
	tw.tween_interval(Constants.BOSS_BAR_LINGER)
	tw.tween_callback(_fade_boss_bar)
	_boss_fade_tween = tw


## A new level started: skip the remaining linger and fade at once.
func cancel_boss_bar() -> void:
	if _boss_panel.visible and not _boss_panel.get_meta("linger_started", false):
		_fade_boss_bar()
		return
	if _boss_panel.visible:
		_fade_boss_bar()


func _fade_boss_bar() -> void:
	if _boss_fade_tween:
		_boss_fade_tween.kill()
	var base := _boss_panel.position.y
	var tw := create_tween()
	_boss_fade_tween = tw
	# fade: modulate alpha 1 -> 0 while drifting downwards
	tw.set_parallel(true)
	tw.tween_property(_boss_panel, "modulate:a", 0.0, Constants.BOSS_BAR_FADE_TIME)
	tw.tween_property(_boss_panel, "position:y", base + 30.0, Constants.BOSS_BAR_FADE_TIME)
	tw.chain().tween_callback(func() -> void:
		_boss_panel.visible = false
		_boss_panel.modulate.a = 1.0
		_boss_panel.position.y = base
		_boss_panel.set_meta("linger_started", false)
		_chip_shown_frac = 1.0)
