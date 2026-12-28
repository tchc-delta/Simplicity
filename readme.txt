Group 24 - Tse Cheuk Hei
SID: 1155236272
CSCI4120 Project Simplicity - v1.7 Build
========================================

Godot 4.7 project. Open `project.godot` in the Godot editor and press F5,
or run headless verification:

    godot --headless -- --smoke            # full level flow + combat probes (246 checks)
    godot --headless --script res://scripts/feature_probe.gd   # 63 feature probes
    godot --headless --script res://scripts/probe_v16.gd       # 60 v1.6 probes
    godot --headless --script res://scripts/probe_v17.gd       # 79 v1.7 probes

CONTROLS
--------
W jump | A/D move | S block (hold: melee damage halved, ranged ignored,
   speed halved, no attacks while blocking, faster fall in air)
Space slash (CD 0.5, 1x3 unit^2 hitbox 1 unit in front)
E laser (CD 3, front-lag 0.75 s, 5x3 unit^2 beam extending from the player)
Shift dash (CD 1, +12.5 units/s for 0.15 s)
M pause (open/close the Pause HUD)
See "View Keybinds" in the Pause HUD for the full list.

WHERE TO EDIT THE LEVEL (new in this build)
-------------------------------------------
Open `scenes/levels/level1.tscn` in the Godot editor and use the TileMap
paint tools directly: select the Level1 TileMapLayer, choose the tile from
the Tileset panel (bottom of the editor), and paint cells in the 2D view.
The atlas `assets/tiles/tileset.png` is 6 columns x 9 rows of 64x64 cells:

    atlas row 0 (terrain):
        (0,0) grass-top solid     (1,0) dirt solid     (2,0) one-way platform
    atlas row 8 (spawn markers - painted in the editor, erased at runtime):
        (0,8) player spawn        (1,8) minion_square
        (2,8) minion_pentagon     (3,8) boss_circle
        (4,8) boss-arena gate     (5,8) level goal

The level scene carries the tiles as normal painted tile_map_data; the
LevelBase script (scripts/level_base.gd) reads the marker cells at
runtime, erases them, and emits the spawn positions - game.gd then
instantiates player / minions / boss / gates / goal from that data. Levels
for worlds 2 and 3 drop in as `scenes/levels/level2.tscn` etc. with the
same root script; the old ASCII `grid` export still works as a fallback
if a level scene ships grid rows.

The tileset itself is still built in code (`scripts/tileset_util.gd`) so
terrain collision is always correct; the marker tiles deliberately carry
no collision.

WHAT CHANGED IN THIS UPDATE
---------------------------
Boss (Circle) moveset - from boss_moveset_suggestions.txt:
    Every third attack the boss tucks into a rolling charge: direction
    locked at telegraph time, 4 units/s for 1.5 s, bouncing off arena
    walls, 1 HP on contact (blocking halves it). The telegraph spins the
    circle so the roll is readable. Otherwise the core loop (chase /
    0.6 s telegraph / slash / 1.2 s rest) is unchanged.

Bug fixes - from CSCI4120_Proj_Bugs.txt:
  1. minion_square slash hitbox now disappears the instant the minion is
     defeated mid-slash (the auto-free timer and the death path share one
     cleanup; the hitbox is a signal-connected timer, not an await that
     can die with the minion).
  2. minion_base.take_damage knocks the enemy 60 px in 220 ms purely
     horizontally - in the direction the player faces (away from the
     player), never upwards. Feedback: 6 dust puffs behind it and 8
     shards flying 60-130 px that bounce twice before fading.
  3. Player jump and falling now follow constants.gd / player.gd: gravity
     640 (6 units/s^2), JUMP_VELOCITY -576, crouch fall acceleration 128.
     The player jumps when a tile is under it and falls into the void
     (respawn via the existing fell-out-of-world damage) when it is not.

New features - from CSCI4120_Proj_NewFeatures.txt:
    - walking animations: Triangle (player, 8 frames from
      Triangle_Spin.png), Square (12 frames, Square_Spin.png), Pentagon
      (12 frames, Pentagon_Spin.png) - played whenever moving sideways.
    - minions jump with the player's jump velocity when a wall blocks a
      chase.
    - blocking animation: shield.png shown in front of the player; on a
      successful block it flashes white 0.1 s and springs 125% -> 100%;
      non-boss attackers bounce back on a 78 px arc over 0.35 s.
    - dashing animation: 7 speed lines, camera leads 18 px and eases back
      over 0.5 s.
    - minion death animation: black 80 ms, then shatter into 9 flying
      chunks.
    - slashing animation: 110-degree crescent trail behind the blade
      fading in 120 ms; enemies hit get a 210 px cream slash mark that
      thins out in 200 ms.
    - walking pebbles: 6 per second flicked up while walking, arcing down
      with gravity.

Changes - from CSCI4120_Proj_NewFeatures.txt:
    - player HP shows the three hearts from Player_Hearts.png (full =
      1 HP, half = 0.5, empty = 0) instead of the red square pips.
    - while blocking the player cannot attack and moves at half speed.
    - level1 is now painted tile data editable with the TileMap paint
      tools (see the section above).
    - boss HP bar: the red fill drops at once while a pale chip lingers
      0.25 s and then drains over 0.3 s.
    - the laser beam extends its horizontal length from the source
      left-to-right in the facing direction instead of scaling from the
      center (visual grows from the near edge out; the hitbox was already
      offset correctly).

New files: scripts/fx.gd (shared feedback effects), assets/sprites/
player_walk.png, square_walk.png, pentagon_walk.png (frames extracted
from the uploaded *_Spin.png sheets with the gray background removed),
assets/sprites/shield.png, assets/sprites/Player_Hearts.png,
assets/tiles/tileset.png extended to 6x9 cells (row 8 markers).

NEW IN v1.2 (from Proj_Bugs / Proj_NewFeatures, 2026-11-26)
-------------------------------------------------------
Bug fixes:
  1. hud.gd preloaded Player_Hearts.png while the file is player_hearts.png
     (case-sensitive): the HUD script failed to load, which is why the
     cooldown bars never rendered. Fixed + the HUD tree is now authored in
     scenes/hud.tscn (editable in the 2D Workspace) and hud.gd only fills
     in data.
  2. blocked melee: a minion whose attack the player blocks now gets
     knocked back 30 px in 165 ms with 4 dust puffs behind it while 6
     shards fly 60-130 px and bounce twice before fading (it used to
     inch FORWARD instead). The shield also plays the same block FX for
     melee as for projectiles, and a new blocked attack frees the old FX
     and starts the new one immediately.
  3. State.IDLE: when the player is directly above/below a minion
     (dx == 0) but out of vertical reach, the minion now stands still
     instead of flickering between PATROL and CHASE every frame.
  4. minion_pentagon's projectile always flew LEFT regardless of the
     pentagon's facing; it now shoots horizontally toward the player's
     side at 1 unit/s.
  5. Direct-space point queries inside the physics step made minion and
     boss slashes whiff on players standing exactly in range; both now
     use a contact-window check (boss included).
  6. Restarting a level after a death leaked the old enemies (each death
     doubled the enemy count); unload_old_level now frees every enemy and
     projectile from the previous run.

New HUDs (all editable in the 2D Workspace; .gd scripts only wire data):
  - Main Menu HUD (scenes/main_menu_hud.tscn): two same-sized rectangle
    buttons stacked centrally -- "Start Game" (enters Level 1) and
    "Settings" (opens the Settings HUD). Loads at game start and after
    "Back to Menu".
  - Pause HUD (scenes/pause_hud.tscn): M key or the circular top-left
    settings button; pauses every timer and character, dark-blur scrim
    over the game, input locked while open. Two square toggles (audio,
    default ON; damage hitboxes, default OFF -- bright yellow when
    enabled, dark yellow when disabled, hover tooltips) and three
    rectangle buttons: Resume / Back to Menu / View Keybinds (scrollable
    "{name}    {key}" rows). M again or Resume exits.
  - Settings HUD (scenes/settings_hud.tscn): identical to Pause minus
    the Resume button; opens from the menu or the in-game settings
    button.
  - The GameSettings autoload holds the audio/hitbox toggle state: every
    current and future attack hitbox checks GameSettings.hitboxes_enabled
    before applying damage, and every future audio node routes through
    the Master bus that the audio toggle mutes.

Changes:
  - Spritesheets moved to res://assets/sprites/spritesheets/
    (player_walk, square_walk, pentagon_walk, slash_crescent_frames).
  - Slash/laser hitbox placement is now one constant each
    (SLASH_HITBOX_OFFSET / LASER_HITBOX_OFFSET in constants.gd), keeping
    the hitbox's near edge flush against the player's collision box; the
    player is never hit by their own offensive abilities.
  - Laser visual/hitbox extends left-to-right from the source.
  - Minion death chunks keep the sprite colour inside and gained a
    lighter-tone outline.
  - The slash crescent now uses the Slash_Crescent.png art (extracted to
    a 2-frame sheet), always at the player's front: "(" when facing left,
    mirrored ")" when facing right.
  - boss.gd: knockback halved (was quartered), red flash recovers slower.

NEW IN v1.3 (from Proj_Bugs / Proj_Changes / Proj_Additions, 2026-11-27)
-----------------------------------------------------------------------
See changes.txt for the full changelog. Highlights:
  - M softlock fixed (UI runs PROCESS_MODE_ALWAYS; M events never eaten;
    full-screen scrim in its own CanvasLayer)
  - "Hitbox" button now hides/shows the hitbox VISUALS only; damage is
    always active
  - settings button at the bottom-centre of the screen
  - the main menu shows the player walking left-to-right in a loop
    (camera off, gameplay input locked, invulnerable) instead of falling
    into the void
  - laser: wind-up extends a rectangle and locks abilities except
    Dash/movement; the fired beam is the static laser_yellow.png
  - death chunks scatter in random directions under gravity
  - PNG art layered above hitbox visuals (projectile/slash/laser)
  - tileset.png rebuilt from tilemap.png (green grass; markers kept)
  - boss.gd split into boss_base.gd + boss_circle.gd
  - scenes organized into scenes/enemies, scenes/player, scenes/huds
    (game/gate/goal stay in scenes/)
  - block+crouch merged: crouch only in mid-air, block always available
  - boss bar lingers 1 s after defeat then fades down over 0.5 s
  - circle_walk animation for BossCircle (roll plays it 3x faster)
  - roll hit-range telegraph flashes green/light-green, disappears when
    the roll starts moving
  - roll contact damage buffers non-enemy entities to once per 0.5 s

NEW IN v1.4 (from Proj_Bugs / Proj_Changes / Proj_Additions, 2026-11-28)
-----------------------------------------------------------------------
See changes.txt for the full changelog. Highlights:
  - laser beam stays visible when hitbox visuals are off; the shot bounces
    the player 10 px backwards
  - "M" on the Settings HUD returns to the screen it came from (menu or
    game) instead of softlocking
  - player slash texture is the spritesheet player_slash_crescent.png
    (3 frames, mirrored with the facing)
  - enemies that slash (square, circle) show enemy_slash_crescent.png
    tinted with their body colour (MinionBase.slash_crescent_fx)
  - death chunks scatter at 256 px/s in random directions under gravity
    for 1 s
  - keybinds list in the settings HUD: dark-grey background, light-grey
    text; both keybinds screens have a square "X" close button
  - holding S on the ground only blocks (_quick_fall); in mid-air it also
    speeds up the fall; no sprite/hitbox resizing
  - the circle's roll hit-range extends from its centre over the whole
    telegraph; the roll is UNBLOCKABLE (red wind-up): full damage, the
    player flashes bright red and is disabled for 2 s (no blocking, half
    speed)
  - _windupNormal (blockable, body colour/white) and _windupUnblockable
    (bright red/white) in minion_base.gd
  - dash lines trail the rolling circle every second, each set for 1 s
  - tests: godot --headless -- --smoke (244 checks) and
    godot --headless --script res://scripts/feature_probe.gd (62 checks)

EMERGENCY FIX v4.1.1 (from Proj_Bugs.txt, 2026-11-28)
---------------------------------------------------
See changes.txt for the full changelog. Highlights:
  - the game loads the editor-painted level1 correctly again: the scene's
    own TileSet (collisions and one-way platforms painted in the 2D
    workspace) is used as-is, the marker tiles were merged into
    tilemap.png (renamed from tilemap_packed_enlarged.png, row 9), and
    the out-of-atlas tile declarations were removed -- the player spawns
    at the marker, lands and stands (no more void death loop)
  - the spawn marker cell is applied BEFORE respawn() so it is not undone
    by the menu spawn point
  - tileset_util.gd and tileset.png are gone; future tilemaps are made in
    the 2D workspace against tilemap.png
  - the gate uses the tile at atlas (9,2) of tilemap.png flipped 90
    degrees clockwise
  - the player HUD only shows during level scenes (hidden in the main
    menu, shown on Start Game, hidden again on Back to Menu)
  - tests: godot --headless -- --smoke (244 checks) and
    godot --headless --script res://scripts/feature_probe.gd (62 checks)

v1.4.2 UPDATE (from Proj_Additions / Proj_Bugs / Proj_Changes)
--------------------------------------------------------------
See changes.txt for the full list. Highlights: the boss bar now waits
for the gate; the roll is 1.5x faster/longer; the background and menu
are editable TileMapLayers; physics-less tiles sit behind the player;
W held auto-jumps; hearts and cooldown bars flash; no blocking while
the laser charges (with a yellow charge flash); the player shatters on
death; the boss' defeat clears the level's enemies; Restart/Continue
menu buttons; +1 heart and +1 damage per level; signs show textboxes;
falling leaves; the goal is now the portal (portal.png); transfer.tscn
offers 1 of 3 reward abilities (Double Dash, Shadow Step, Montante,
Quick Draw, Holy Beam) between levels.
Tests: godot --headless -- --smoke (188 checks) and
godot --headless --script res://scripts/feature_probe.gd (63 checks).

v1.5.1 UPDATE (crash fix)
-------------------------
Pressing Start Game in v1.4.2 crashed: TileMapLayer has no
collision_layer/collision_mask properties, and assigning them in
level_base.gd killed the level load. Fixed, along with three more
runtime errors the crash had been masking (stale detection_range reads
in the boss test, a freed-capture lambda in minion_square.gd, and the
same invalid collision properties in game.tscn's background node).
Tests are now verified with a stricter procedure: smoke 238/238 and
probe 63/63 with ZERO error lines in the whole log (v1.4.2's suite
reported green while 50 checks never ran). See changes_v1.5.txt.

v1.6 UPDATE
----------
The ABC files landed: every Proj_Bugs item is fixed (sealed gates block
the player, gate coordinates, editor tile rotations surviving the
load, the Double Dash two-charge gauge with split CD bars, Quick Draw
aiming + 5 s cooldown, Shadow Step passing through projectiles, the
150% Montante with projectile reflection, transfer choices never
repeating, the broken HUD node paths). The full audio set (5 looped
music tracks + 19 sound effects) plays through the AudioManager
autoload. The boss health bar shows the boss's name (CIRCLE / STAR).
Boss 2 STAR (boss_star.gd) is implemented and wired: placing its
marker tile (atlas 7,9) in a future level2.tscn spawns the Star with
the Star Volley fan and its phase-2 Burning Star; no level2 template
is included. See changes_v1.6.txt.

v1.6.1 UPDATE
------------
Fixed: the boss bar and the boss music no longer appear at level entry
(the v1.6 seal logic sealed the arena the moment the level loaded in
level1's tower; it now requires the player to cross the gate INSIDE its
doorway). New: every wooden sign shows its own text -- edit the
SIGN_TEXTS table in scripts/level_base.gd (keyed by level number, then
by the sign marker's workspace cell). See changes_v1.6.1.txt.

v1.6.2 UPDATE (base for v1.7)
-----------------------------
Shipped with this release's base: the level 2 map (scenes/levels/level2.tscn,
purple tileset sheet_purple.png, 81 minions, a 13-cell gate wall and the
purple star boss at 50 HP), the balance pass (boss_circle 30 HP, star
volley damage 1) and three new background tracks (level2_normal,
level2_boss, level3_boss). Its gate-crossing threshold grew by one unit
(game.gd compares player_rel.x + 64), which the v1.7 test placements
follow.

v1.7 UPDATE (from Proj_Bugs / Proj_Additions / Proj_Changes + Boss 3)
---------------------------------------------------------------------
See changes_v1.7.txt for the full changelog. Highlights:
  - Proj_Bugs A: the Double Dash CD bars drain again -- the HUD gauge
    follows _dash_charges (the v1.6 emission read a _cd_dash that the
    ability never sets, so both half-bars stayed pinned at full)
  - Proj_Bugs B: dying in a level no longer resets the reward abilities
    or the chosen list; ONLY "Start Game" (a full restart from level 1)
    resets them
  - Proj_Bugs C: the Quick Draw CD bar now appears the moment the ability
    is chosen -- every reward flag announces itself through
    reward_changed, the authored QuickDrawRow sits below the Dash row with
    the slash bar's style and a 5 s cooldown, and the HUD Box fits it
  - Proj_Changes: the quick-draw gun sound stops the moment the gun
    animation finishes (AudioManager.stop_sfx; the raw file runs 15.7 s)
  - Proj_Additions: level 1's six sign lines are the spec's text1..text6
    VERBATIM, mapped to the spec's six cells (SIGN_TEXTS in level_base.gd)
  - the four per-level background tracks are wired: entering level N
    plays levelN_normal, the sealed arena plays levelN_boss (N = 1..3);
    the missing level3_normal.mp3 is generated (19.2 s seamless loop)
  - Boss 3 HEXAGON (boss_hexagon.gd + scenes/enemies/boss_hexagon.tscn)
    rules level 3, which uses the level 2 map (boss marker (8,9)): the
    Shell Slam (0.4 s blue telegraph, jump on the player's jump constant,
    a floor-hugging 6x1 unit shockwave dealing 1.5 HP + 1 knockback --
    jump over it or block it) and the Hex Wall (at 1/3 HP three orbiting
    shields each absorb 2 HP, hits on the boss are absorbed while any
    shield lives and the melee rate doubles; the laser strips them)
  - level colours: level 2's minions are PURPLE (LevelBase.LEVEL_TINTS)
    under the purple star; level 3's minions share the hexagon's
    TURQUOISE; level 1 keeps the green
  - the atlas legend gains (8,9) = boss_hexagon spawn
  - tests: smoke 246 checks, feature_probe 63, probe_v16 60 (star HP
    retargeted to v1.6.2's 50), probe_v17 79 (new) -- all green

KNOWN SIMPLIFICATIONS
---------------------
- shield.png is generated art (no shield texture was uploaded).
- The walk sheets are used as horizontal strips: Triangle 8x 64x64,
  Square/Pentagon 12x 64x64.
- level3_normal.mp3 is synthesized in-repo (no upload for it existed);
  regenerate with scripts/gen_level3_music.py outside the project.
- sorry i resubmit late despite my first few attempts are on time. I just couldn't convince myself to present a worse version of my game when i know i only need a bit more time to improve it.
