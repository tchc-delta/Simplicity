extends Node
## AudioManager autoload (Proj_Additions v1.6): one place plays every music
## track and sound effect, so callers never build their own players.
##
## MUSIC (looped; exactly one track at a time -- starting another stops
## the current one; `stop_music` silences everything):
##   play_music("main_menu")            main menu, from the menu's _ready
##   play_music("levelN_normal")        entering level N outside the arena
##                                      (N = 1, 2, 3)
##   play_music("levelN_boss")          level N's boss fight (the gate seals)
##   play_music("victory")             the boss dies (portal becomes usable)
##   play_music("transfer")            the transfer screen shows
##   stop_music()                       back to menu / pause mute? no: pause
##                                      does NOT stop music, the Pause HUD's
##                                      Audio button routes through GameSettings
##                                      (Master bus mute) as before.
## Music tracks are AudioStreamPlayers (looping). The pause HUD's scrim
## scene does not need to pause them: `set_music_paused(true)` pauses every
## music player (pause & settings screens), `false` resumes them.
##
## SFX (one-shot): play_sfx("name") with the triggers listed in the
## Proj_Additions file -- walking, jumping, shield equip/unequip/block/
## break, player laser/slash/dash/projectile, enemy projectile/slash/
## take damage/death, player take damage/death, circle_roll,
## enemy_unblockable_warning, player_gun.
##   stop_sfx("name")                   cuts every player of that sfx: the
##                                      quick-draw gun sound ends the moment
##                                      its animation finishes (Proj_Changes
##                                      v1.7).
##
## Every route goes through the Master bus, so the Pause/Settings "Audio"
## toggle still mutes everything (GameSettings.set_audio_enabled mutes
## Master).

const SOUNDS_DIR := "res://assets/sounds/"
const MUSIC_FADE: float = 0.25

## music id -> looped file name. Levels 1-2 ship their four tracks with
## v1.6.2; v1.7 wires all four per-level tracks (level2_normal/level2_boss/
## level3_normal/level3_boss) and generates the missing level3_normal.mp3.
const MUSIC := {
	&"main_menu": "main_menu.mp3",
	&"level1_normal": "level1_normal.mp3",
	&"level1_boss": "level1_boss.mp3",
	&"level2_normal": "level2_normal.mp3",
	&"level2_boss": "level2_boss.mp3",
	&"level3_normal": "level3_normal.mp3",
	&"level3_boss": "level3_boss.mp3",
	&"victory": "victory_music.mp3",
	&"transfer": "transfer_music.mp3",
}

## sound effect id -> file name (one-shot). The music "victory" track's
## source file is named victory_music.mp3; sfx names match the
## Proj_Additions list one-to-one.
const SFX := {
	&"walking": "walk.ogg",
	&"jumping": "jump.mp3",
	&"shield_equip": "shield_equip.ogg",
	&"shield_unequip": "shield_unequip.mp3",
	&"shield_block": "shield_block.mp3",
	&"shield_break": "shield_break.ogg",
	&"player_laser": "player_laser.mp3",
	&"player_slash": "player_slash.mp3",
	&"player_dash": "player_dash.mp3",
	&"player_take_damage": "player_take_damage.mp3",
	&"enemy_take_damage": "enemy_take_damage.mp3",
	&"player_death": "player_death.mp3",
	&"enemy_death": "enemy_death.mp3",
	&"enemy_projectile": "enemy_projectile.mp3",
	&"player_projectile": "player_projectile.mp3",
	&"enemy_slash": "enemy_slash.mp3",
	&"circle_roll": "circle_roll.mp3",
	&"enemy_unblockable_warning": "enemy_unblockable_warning.mp3",
	&"player_gun": "player_gun.mp3",
}

## streams cached on first use so repeated sfx cost no disk reads
var _streams: Dictionary = {}
var _music_player: AudioStreamPlayer
var _music_id: StringName = &""
var _sfx_players: Array[AudioStreamPlayer] = []
const SFX_MAX_PLAYERS := 12


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_music_player = AudioStreamPlayer.new()
	_music_player.name = "MusicPlayer"
	_music_player.bus = "Master"
	add_child(_music_player)


func _stream(key: StringName) -> AudioStream:
	if _streams.has(key):
		return _streams[key]
	var table: Dictionary = MUSIC if MUSIC.has(key) else SFX
	if not table.has(key):
		return null
	var path := SOUNDS_DIR + String(table[key])
	var stream: AudioStream = load(path)
	if stream == null:
		push_warning("AudioManager: no stream at %s" % path)
		_streams[key] = null
		return null
	# loop the music tracks (mp3 import defaults to no loop)
	if stream is AudioStreamWAV or stream is AudioStreamOggVorbis or stream is AudioStreamMP3:
		if MUSIC.has(key):
			(stream as AudioStream).loop = true
	_streams[key] = stream
	return stream


# ------------------------------------------------------------------ music
func play_music(id: StringName) -> void:
	if id == _music_id and _music_player.playing:
		return
	var stream: AudioStream = _stream(id)
	if stream == null:
		return
	_music_id = id
	_music_player.stream = stream
	_music_player.volume_db = 0.0
	_music_player.play()


## Silence the music (menu -> game transitions handled by play_music).
func stop_music() -> void:
	_music_player.stop()
	_music_id = &""


## Pause HUD / Settings screens pause the level music (Proj_Additions:
## "pauses when in pause & settings scene"); resuming continues it.
func set_music_paused(on: bool) -> void:
	_music_player.stream_paused = on


func music_id() -> StringName:
	return _music_id


# -------------------------------------------------------------------- sfx
func play_sfx(id: StringName) -> void:
	var stream: AudioStream = _stream(id)
	if stream == null:
		return
	var player := _free_sfx_slot()
	player.stream = stream
	player.volume_db = 0.0
	player.play()


## Reuse a finished player or add one (bounded pool, zero per-call allocs
## once warm).
func _free_sfx_slot() -> AudioStreamPlayer:
	for p in _sfx_players:
		if not p.playing:
			return p
	if _sfx_players.size() < SFX_MAX_PLAYERS:
		var p := AudioStreamPlayer.new()
		p.bus = "Master"
		add_child(p)
		_sfx_players.append(p)
		return p
	return _sfx_players[0]


## Cut every pooled player currently playing `id` (Proj_Changes v1.7: the
## quick-draw gun sound ends the moment the gun animation finishes). No-op
## when nothing plays it.
func stop_sfx(id: StringName) -> void:
	var stream: AudioStream = _stream(id)
	if stream == null:
		return
	for p in _sfx_players:
		if p.playing and p.stream == stream:
			p.stop()


## The walking sfx re-triggers every step; callers may want a shorter
## version of the same guard: true while the sfx with `id` is playing.
func sfx_playing(id: StringName) -> bool:
	var stream: AudioStream = _stream(id)
	if stream == null:
		return false
	for p in _sfx_players:
		if p.playing and p.stream == stream:
			return true
	return false
