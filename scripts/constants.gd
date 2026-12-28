class_name Constants
## Shared game constants and tuning values.
## Unit convention: 1 game unit = 1 tile = 64 px (see readme.txt, "Design
## assumptions"). Every number from the project specification is expressed
## in units and converted through UNIT so the whole game can be rescaled
## by changing this one value.

enum AttackType { MELEE, RANGED }

# --- world scale -----------------------------------------------------------
const UNIT: float = 64.0

# --- common level physics (project specification) --------------------------
const GRAVITY: float = 2048.0            # 22 units/s^2 downwards
const CROUCH_FALL_ACCEL: float = 128.0  # +2 unit/s^2 while quick-falling in air (hold S mid-air)
const JUMP_VELOCITY: float = -1960.0    # instant 15 units/s upward (-960.0)

# --- player moveset (project specification) --------------------------------
const PLAYER_MAX_HP: float = 15.0

# Proj_Additions: entering level i+1 grants +1 heart (max HP +1) and +1
# damage on every attack (slash, laser, future abilities all add the same
# level bonus: base damage + (level - 1)).
const LEVEL_HP_BONUS: int = 1
const LEVEL_DAMAGE_BONUS: int = 1
const PLAYER_SPEED: float = UNIT * 5                    # 3 units/s (A / D)
const DASH_BONUS: float = PLAYER_SPEED + UNIT * 15      # +5 units/s while dashing
const DASH_DURATION: float = 0.15
const DASH_COOLDOWN: float = 1
const DOUBLE_DASH_CD: float = 1.25        # per half-gauge (Proj_Bugs v1.6)
const DOUBLEDASH_MIN_GAP: float = 0.5     # min seconds between double dashes
const SLASH_COOLDOWN: float = 0.5
const SLASH_SIZE := Vector2(64.0, 128.0)   # 1x3 units^2
const SLASH_POSITION := Vector2(64.0, 128.0)
const SLASH_DAMAGE: float = 111.0	
const SLASH_KNOCKBACK: float = 5.0     # units of displacement
const MONTANTE_SCALE: float = 1.5       # Proj_Bugs v1.6: montante slash scale
const LASER_COOLDOWN: float = 3.0
const LASER_FRONT_LAG: float = 0.75
const LASER_SIZE := Vector2(320.0, 24.0)  # 5x1 units^2
const LASER_DAMAGE: float = 3.0
const LASER_KNOCKBACK: float = 2.0
# Template choice: a brief mercy window after taking a hit so overlapping
# enemies cannot drain 5 HP in a single instant.
const INVULN_TIME: float = 0.5

# --- ability hitbox placement (Proj_NewFeatures: easy to edit) -------------
# One offset per ability, in px, from the player's centre to the CENTRE of
# the hitbox along the facing axis. The values keep the near edge of each
# hitbox flush against the player's 48x48 collision box:
#   slash:  48/2 + 64/2 = 56 ; laser: 48/2 + 320/2 = 184
# Flip the sign for left-facing shots; y is vertical placement (0 = centred).
const SLASH_HITBOX_OFFSET := Vector2(56.0, 0.0)
const LASER_HITBOX_OFFSET := Vector2(184.0, 0.0)

# --- blocked-melee feedback (Proj_Bugs: minion blocked by the shield) ------
# A melee attack blocked by the player's shield knocks the ATTACKER back
# 30 px in 165 ms with 4 dust puffs behind it while 6 shards fly 60-130 px
# and bounce twice before fading.
const BLOCKED_KNOCKBACK_PX: float = 30.0
const BLOCKED_KNOCKBACK_TIME: float = 0.165
const BLOCKED_DUST_PUFFS: int = 4
const BLOCKED_SHARDS: int = 6

# --- minion ranged attack ---------------------------------------------------
# Pentagon projectile flight: horizontal shot toward the player's side.
const PENTAGON_PROJECTILE_SPEED: float = 64.0 * 6  # 4 unit/s

# --- knockback calibration -------------------------------------------------
# Knockback in the spec is a displacement in units. We deliver it as a
# horizontal velocity that decays linearly to zero over KNOCKBACK_TIME;
# v0 = 2 * displacement / KNOCKBACK_TIME integrates to exactly that
# displacement (see MinionBase.take_damage).
const KNOCKBACK_TIME: float = 1

# --- feedback animation tuning (Proj_NewFeatures.txt) ----------------------
# Minion knockback: 60 px over 220 ms, opposite the player's facing.
const MINION_KNOCKBACK_PX: float = 60.0
const MINION_KNOCKBACK_TIME: float = 0.22
const MINION_KNOCKBACK_DUST_PUFFS: int = 6
const MINION_KNOCKBACK_SHARDS: int = 8
const MINION_KNOCKBACK_SHARD_MIN_PX: float = 60.0
const MINION_KNOCKBACK_SHARD_MAX_PX: float = 130.0
const MINION_KNOCKBACK_SHARD_BOUNCES: int = 2

# Minion death: black flash then shatter into 9 flying chunks.
const MINION_DEATH_BLACK_TIME: float = 0.08
const MINION_DEATH_CHUNKS: int = 9
# Proj_Changes v1.4: the chunks scatter in random directions at this
# speed, under gravity, for this long. Floor bounces are damped (45% of
# the vertical speed, 70% of the horizontal per bounce), so this many
# bounces let a chunk settle on the ground instead of sinking through it.
const MINION_DEATH_CHUNK_SPEED: float = 256.0
const MINION_DEATH_CHUNK_TIME: float = 1.0
const MINION_DEATH_CHUNK_BOUNCES: int = 8

# Blocking: attacker bounces back along a 78 px arc over 0.35 s.
const BLOCK_FLASH_TIME: float = 0.1
const BLOCK_SPRING_FROM: float = 1.25
const BLOCK_BOUNCE_PX: float = 78.0
const BLOCK_BOUNCE_TIME: float = 0.35

# Dash feedback: 7 speed lines, camera leads 18 px then eases back 0.5 s.
const DASH_SPEED_LINES: int = 7
const DASH_CAMERA_LEAD_PX: float = 18.0
const DASH_CAMERA_EASE_TIME: float = 0.5

# Slash feedback: 110-degree crescent trail fading in 120 ms; cream slash
# mark 210 px long thinning out in 200 ms.
const SLASH_TRAIL_DEGREES: float = 110.0
const SLASH_TRAIL_TIME: float = 0.12
const SLASH_MARK_PX: float = 210.0
const SLASH_MARK_TIME: float = 0.2

# Walking pebbles: 6 flicked up per second, arcing down with gravity.
const PEBBLES_PER_SECOND: float = 6.0

# Boss HP bar: instant drop + pale chip that lingers 0.25 s, drains 0.3 s.
const BOSS_BAR_CHIP_LINGER: float = 0.25
const BOSS_BAR_CHIP_DRAIN: float = 0.3
# Proj_Additions: on defeat the boss bar lingers 1 s (or until a new level
# starts), then fades downwards over 0.5 s with alpha 1 -> 0.
const BOSS_BAR_LINGER: float = 1.0
const BOSS_BAR_FADE_TIME: float = 0.5

# Boss "Roll": every third attack is a rolling charge (see
# boss_moveset_suggestions.txt, Boss 1 - Circle optional flourish).
const BOSS_ROLL_EVERY: int = 3
const BOSS_ROLL_SPEED: float = 384.0   # 6 units/s (Proj_Changes: 1.5x faster)
const BOSS_ROLL_DURATION: float = 2.25  # Proj_Changes: 1.5x longer distance
# Proj_Additions v1.4: a set of dash lines trails the rolling boss at the
# start of every 0.25th second of the roll; each set lives exactly 1 s.
const BOSS_DASH_LINE_INTERVAL: float = 0.25
const BOSS_DASH_LINE_TIME: float = 1.0

# --- laser recoil (Proj_Bugs v1.4) ------------------------------------------
# Firing the laser pushes the player backwards by LASER_RECOIL_PX,
# delivered as a constant-velocity burst lasting LASER_RECOIL_TIME.
const LASER_RECOIL_PX: float = 10.0
const LASER_RECOIL_TIME: float = 0.1

# --- unblockable enemy attacks (Proj_Changes v1.4) ---------------------------
# An UNBLOCKABLE hit that lands on a blocking player deals its normal
# damage and "disables" the player: no blocking and this fraction of the
# normal speed, both for UNBLOCKABLE_DISABLE_TIME seconds. The player
# flashes this bright red colour when the block is broken.
const UNBLOCKABLE_DISABLE_TIME: float = 2.0
const UNBLOCKABLE_SPEED_MULTIPLIER: float = 0.5
const UNBLOCKABLE_FLASH_TIME: float = 0.2
const UNBLOCKABLE_FLASH_COLOR := Color(1.0, 0.0, 0.0)

# --- collision layers (bit masks) ------------------------------------------
const LAYER_WORLD: int = 1   # terrain tiles
const LAYER_PLAYER: int = 2
const LAYER_ENEMY: int = 4
const LAYER_GATE: int = 16   # arena gate: blocks minions, and the player once sealed

# --- tile flip alternative ids (Proj_Bugs v1.6: editor tile rotations) -------
# A tile flipped/rotated in the editor stores these flags in its alternative
# id; level_base registers them on every atlas tile so the flips survive
# the scene load (the "rotation reset in-game" bug).
const TILE_FLIP_H: int = 4096 + 8192          # 0x3000: flipped horizontally
const TILE_FLIP_V: int = 8192 + 16384         # 0x6000: flipped vertically
const TILE_FLIP_HV: int = 4096 + 8192 + 16384 # 0xF000: both
const TILE_TRANSPOSE: int = 65536             # transposed
const TILE_TRANS_FLIP_H: int = 65536 + 4096
const TILE_TRANS_FLIP_V: int = 65536 + 8192
const TILE_TRANS_FLIP_HV: int = 65536 + 12288

# --- group names ------------------------------------------------------------
const GROUP_PLAYER := "player"
const GROUP_ENEMIES := "enemies"
const GROUP_LEVEL := "level"
const GROUP_GATES := "gates"
const GROUP_GOAL := "goal"
const GROUP_PROJECTILES := "projectiles"
const GROUP_DASH_LINES := "dash_lines"   # speed lines (player dash, boss roll)
